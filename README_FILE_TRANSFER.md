# Plan: full `.txt` file transfer through the data diode

Status: **planning document only.** No source code in this repository was changed.
This document describes how to extend the existing LED/event prototype so it can
send a complete text file from laptop 1 to laptop 2 over the existing one-way
PL Ethernet path.

Related documents: `README.md`, `ARCHITECTURE.md`, `PROTOCOL.md`,
`LAPTOP2_HANDLEIDING.md`, `VALIDATION.md`.

---

## 1. Goal

Send an arbitrary `.txt` file from laptop 1 to laptop 2 through the board and
reconstruct it byte-for-byte on laptop 2.

Success means:

1. The received file has the same SHA-256 as the sent file.
2. The receiver knows when the file is complete and where it was written.
3. Existing `LED` / `STATUS` / `TXSTATUS` behavior keeps working.
4. The PL Ethernet path stays transmit-only: no RX pins, no MDIO reads, no TCP
   on the PL side.
5. Transfer failures are explicit, never silent truncation.

A `.txt` file is treated as **binary bytes** (encoding, CR/LF, BOM, NUL and
non-ASCII bytes are preserved). It must not pass through the existing
line-oriented ASCII command parser.

---

## 2. What exists today

Current end-to-end path:

```
laptop 1 --TCP 5001--> PS ETH (192.168.2.2) --lwIP--> ARM
ARM --AXI4-Lite writes--> led_registers @ 0x40000000
led_registers --1-bit event FIFO--> message_source
message_source --33-byte DIOD v1 datagram--> udp_tx
udp_tx --Ethernet/IPv4/UDP broadcast--> rgmii_tx --PL ETH--> laptop 2
laptop 2 --UDP 5002--> receiver.py / protocol.py
```

Relevant facts:

| Item | Current behavior | Source |
|---|---|---|
| TCP command server | Port 5001, newline-delimited printable ASCII, 64-byte line cap | `software/tcp_server.c:5-8`, `software/tcp_server.c:34` |
| AXI window | 6-bit address port, registers `0x00`–`0x30` | `rtl/led_registers.vhd:13`, `rtl/led_registers.vhd:119-133` |
| Event payload | Fixed 33-byte DIOD v1 message, 1-byte value | `rtl/message_source.vhd:31-45`, `PROTOCOL.md:25-37` |
| UDP payload | Generic store-and-forward, max 1472 bytes | `rtl/udp_tx.vhd:8-9`, `rtl/udp_tx.vhd:67` |
| Receiver | Validates DIOD v1, only `kind` 1 and 2, payload length 1 | `receiver/protocol.py:6`, `receiver/protocol.py:25` |
| Network | Laptop 1 `192.168.2.1` ↔ PS `192.168.2.2`; PL source `192.168.3.2` → broadcast `192.168.3.255:5002` | `PROTOCOL.md:5-17` |
| Return path | None on PL Ethernet. No ACK, no NACK, no ARP/ICMP on PL | `ARCHITECTURE.md:51-60` |
| Clock | Single 125 MHz PS FCLK for AXI and PL TX | `ARCHITECTURE.md:28-30` |
| Build flow | `scripts/run.ps1 hardware`, `software`, `program` | `README.md:22-30` |
| Software source list | Hard-coded in `build_software.py` | `scripts/build_software.py:36` |

Important consequences:

- The existing TCP line parser cannot carry a file. It rejects bytes outside
  `32..126` (except `\r`) and caps a line at 64 bytes.
- The existing event FIFO carries only one bit per entry. It is not a bulk path.
- The PL path has no feedback, so a TCP-style reliable transfer cannot be built
  end-to-end. Reliability must come from redundancy and verification, not from
  acknowledgements.
- The PL transmitter accepts up to 1472 payload bytes per datagram, so a file
  must be split into chunks.

---

## 3. Constraints and design principles

1. **Treat the file as opaque bytes.** Do not reuse the ASCII line parser.
2. **Keep the diode direction.** Do not add PL RX pins, RX clock, MDIO reads, or
   any application return channel on the PL Ethernet.
3. **Bounded resources.** Fixed DDR buffer, fixed PL FIFO, no unbounded heap or
   queue growth.
4. **Backward compatibility.** DIOD v1 LED/status messages and the existing
   receiver tests must keep working.
5. **Explicit flow control.** TCP backpressure on the laptop-1 side and FIFO
   level polling on the PS→PL side. Never overwrite unread data.
6. **Explicit completion.** The receiver only declares success after all chunks
   are present and the whole-file hash matches.
7. **No silent loss.** Missing chunks, CRC errors, oversize files, and aborted
   transfers must be reported.
8. **One-way loss tolerance by repetition.** Because laptop 2 cannot ask for a
   retransmit, the default strategy is repeated passes (carousel) plus per-chunk
   CRCs.

---

## 4. Recommended architecture

```
laptop 1
  file_client.py
      |  TCP 5003, binary upload framing
      v
PS ETH 192.168.2.2 / ARM lwIP
  file_server.c
      |  validate header, store in DDR buffer, hash file
      v
  AXI4-Lite register writes
      |  metadata registers + 32-bit bulk data writes
      v
PL @ 0x40000000
  led_registers (extended)
      |  bulk FIFO (PS -> PL), free/level status
      v
  file_source.vhd
      |  file_begin / file_chunk / file_end, per-chunk CRC32
      v
  tx_arbiter.vhd  <-->  message_source.vhd (existing LED events/status)
      |
      v
  udp_tx.vhd (existing)
      |
      v
  rgmii_tx.vhd (existing) -- PL ETH --> laptop 2
      |
      v
  receiver.py + protocol.py + file_assembler.py
      |  dedupe by offset, CRC check, write .part, SHA-256 check, rename
      v
  received .txt file
```

Why this shape:

- A separate TCP port (5003) for binary upload avoids breaking the existing
  line protocol on port 5001.
- The ARM stores the file in DDR so it can compute a whole-file hash and repeat
  passes without re-reading from laptop 1.
- A small PL FIFO decouples ARM write bursts from UDP transmission and gives
  clean backpressure.
- A new `file_source` keeps the existing `message_source` untouched and avoids
  special-casing 1-bit events.
- A new arbiter lets LED events/status keep flowing while a file is transferred.
- The existing `udp_tx` and `rgmii_tx` are reused unchanged.

### Transport choice: AXI4-Lite first, DMA later

Phase 1 uses 32-bit AXI4-Lite writes into a PL FIFO because it needs no new IP,
no DMA driver, and matches the current design. It is fast enough for small and
medium text files (rough estimate: hundreds of kB/s to several MB/s depending on
ARM/lwIP overhead).

Phase 0 must measure the real PS→PL write rate. If the target file size or
desired transfer time makes AXI4-Lite too slow, switch the PS→PL path to an AXI
DMA (S2MM) in a later phase. Do not assume gigabit throughput until measured.

---

## 5. Design decisions

| Decision | Choice | Rationale / alternative |
|---|---|---|
| Upload transport | New TCP listener on port 5003, binary framing | Keeps `tcp_server.c` ASCII behavior intact |
| File storage | Bounded static DDR buffer in ARM | Allows hashing and repeated passes; simple |
| PS→PL transport | AXI4-Lite bulk FIFO (Phase 1) | No new IP; measure before choosing DMA |
| PL staging | Bulk FIFO + one-chunk buffer in `file_source` | Enough to compute CRC before sending header |
| File framing | New DIOD v2 message kinds | v1 stays untouched; receiver can support both |
| Chunk size | 1400 data bytes | Fits 1472-byte UDP payload after headers |
| Per-chunk integrity | CRC32 | Cheap in PL and Python |
| Whole-file integrity | SHA-256 | Strong end-to-end check; computed on ARM and laptop 2 |
| Loss tolerance | Repeated full passes (carousel) | No return path; operator/ARM can repeat |
| Retransmission | Not possible on PL | Data-diode constraint |
| Arbitration | Event/status priority at datagram boundaries, file fills the rest | Keeps heartbeat/events timely |
| Receiver output | Write `.part`, verify, then rename | Never publish an incomplete file as complete |
| Port / addressing | Keep UDP 5002 broadcast `192.168.3.255` | No firewall/address changes on laptop 2 |

---

## 6. Wire protocol: DIOD v2 file messages

DIOD v1 remains exactly as documented in `PROTOCOL.md`. Add DIOD v2 messages on
the same UDP port 5002. The receiver decodes by version.

### 6.1 Common header (32 bytes, network byte order)

| Offset | Bytes | Field | Notes |
|---|---:|---|---|
| 0 | 4 | magic | ASCII `DIOD` |
| 4 | 1 | version | `2` for file messages |
| 5 | 1 | kind | `3` begin, `4` chunk, `5` end |
| 6 | 2 | payload_len | Bytes after the 32-byte header |
| 8 | 8 | session | Non-zero session from JTAG programming |
| 16 | 4 | packet_seq | File-stream sequence, starts at 0, modulo 2^32 |
| 20 | 8 | ticks | PL tick counter, 125 MHz |
| 28 | 4 | aux | `file_id` for file messages |

The file stream has its own `packet_seq` space; it does not share the v1
event/status sequence. The receiver tracks v1 and v2 separately.

### 6.2 `file_begin` payload (kind 3)

| Offset | Bytes | Field |
|---|---:|---|
| 0 | 8 | total_size |
| 8 | 4 | total_chunks |
| 12 | 2 | chunk_size |
| 14 | 1 | name_len |
| 15 | 1 | flags (reserved, 0) |
| 16 | 4 | file_crc32 |
| 20 | 32 | sha256 |
| 52 | up to 64 | UTF-8 filename, no path separators |

### 6.3 `file_chunk` payload (kind 4)

| Offset | Bytes | Field |
|---|---:|---|
| 0 | 8 | offset |
| 8 | 2 | chunk_len |
| 10 | 2 | pass |
| 12 | 4 | chunk_crc32 |
| 16 | 0..1400 | data |

### 6.4 `file_end` payload (kind 5)

| Offset | Bytes | Field |
|---|---:|---|
| 0 | 8 | total_size |
| 8 | 4 | total_chunks |
| 12 | 2 | chunk_size |
| 14 | 2 | pass |
| 16 | 4 | file_crc32 |
| 20 | 32 | sha256 |

### 6.5 Sizing and rules

- Maximum UDP payload is 1472 bytes (`rtl/udp_tx.vhd:9`).
- v2 header 32 + chunk header 16 = 48 bytes, so max data per chunk is 1424.
- Use **1400 data bytes** per chunk for margin.
- `total_chunks = ceil(total_size / chunk_size)`; a zero-byte file has zero
  chunks and only begin/end messages.
- `offset` must be a multiple of `chunk_size` except for the final chunk.
- `offset + chunk_len <= total_size`.
- `pass` increments for each repeated full transmission.
- `file_id` is assigned by the ARM and must not be zero.
- The receiver deduplicates by `offset`; duplicates and later passes are safe.
- The receiver must ignore chunks whose `file_id` does not match the active
  transfer, and must bound the set of remembered IDs.

---

## 7. Register map additions

Extend the existing AXI4-Lite register slave. Existing offsets `0x00`–`0x30`
keep their meaning. New registers start at `0x40`.

| Offset | Name | Access | Behavior |
|---|---|---|---|
| 0x40 | BULK_CTRL | W | bit0 start pass, bit1 abort/clear, bit2 clear counters |
| 0x44 | BULK_STATUS | R | bit0 fifo ready, bit1 busy, bit2 done, bit3 error, bit4 metadata valid |
| 0x48 | BULK_DATA | W | Write one 32-bit word into the PS→PL FIFO; `WSTRB=1111` required |
| 0x4C | BULK_LEVEL | R | Words currently used in the PL FIFO |
| 0x50 | BULK_FREE | R | Words free in the PL FIFO |
| 0x54 | FILE_ID | R/W | Active file identifier |
| 0x58 | TOTAL_SIZE_LO | R/W | File size, low 32 bits |
| 0x5C | TOTAL_SIZE_HI | R/W | File size, high 32 bits |
| 0x60 | CHUNK_SIZE | R/W | Data bytes per chunk (default 1400) |
| 0x64 | TOTAL_CHUNKS | R/W | Number of chunks |
| 0x68 | PASS_NUMBER | R/W | Current pass number |
| 0x6C | SENT_CHUNKS | R | Chunks handed to `udp_tx` in this pass |
| 0x70 | BULK_ERRORS | R | FIFO underflow/overrun/protocol errors |
| 0x74 | FILE_CRC32 | R/W | Whole-file CRC32 (optional secondary check) |
| 0x78–0x94 | SHA256_0..7 | R/W | Whole-file SHA-256, 8 × 32-bit words |
| 0x98 | BULK_SENT_FRAMES | R | Datagrams completed this pass |

Notes:

- The current `s_axi_awaddr`/`s_axi_araddr` are only 6 bits
  (`rtl/led_registers.vhd:13`, `rtl/led_registers.vhd:24`). Widen them to at
  least 8 bits (recommend 12 bits) and update the block design connection.
  The address segment is already 64 KB (`scripts/build.tcl:36-38`).
- `BULK_DATA` writes are 32-bit little-endian words: `wd[7:0]` is the first
  file byte, then `wd[15:8]`, `wd[23:16]`, `wd[31:24]`. Partial `WSTRB` writes
  must be rejected or ignored, never partially pushed.
- Metadata registers must only be writable when `BULK_STATUS.busy = 0`.
- `BULK_CTRL.start` latches metadata and resets the pass offset/chunk counter.
- `BULK_CTRL.abort` clears the FIFO and returns to idle.
- `BULK_STATUS.done` is set after the last chunk of the pass has been accepted
  by `udp_tx`; it is not proof of arrival on laptop 2.
- The existing 10 ms polling convention in `software/fpga.c:8-25` can be reused
  for new status waits.

---

## 8. RTL changes

### 8.1 `rtl/bulk_fifo.vhd` (new)

- 32-bit write side from AXI4-Lite; 8-bit read side to `file_source`.
- Depth: start with 4096 words = 16 KB (about 11 chunks of 1400 bytes).
- Outputs `level` and `free` in words.
- Synchronous single clock (125 MHz), same clock domain as AXI and TX.
- Full/empty flags, no overwrite, no underflow read.
- Byte order: little-endian as described in section 7.
- Reset clears pointers and flags.

### 8.2 `rtl/file_source.vhd` (new)

- Reads metadata from the extended register block.
- Reads exactly `chunk_size` bytes per chunk (last chunk shorter) from
  `bulk_fifo` into a 1400-byte chunk buffer.
- Computes CRC32 over the chunk before transmitting the chunk header.
- Emits DIOD v2 `file_begin`, then each `file_chunk`, then `file_end`.
- Uses the existing `valid`/`last` byte-stream contract expected by `udp_tx`
  (`rtl/udp_tx.vhd:5-14`).
- Increments `SENT_CHUNKS` and `BULK_SENT_FRAMES` when `udp_tx` completes a
  datagram (`tx_done`).
- On FIFO underflow, missing metadata, or bad size, sets `BULK_ERRORS` and
  stops the pass.
- Does **not** loop by itself. The ARM starts each pass and re-feeds the file.

CRC32 implementation note: a byte-wide CRC at 125 MHz matches 1 Gb/s only
roughly; use a 32-bit-parallel CRC (4 bytes/clock) or a smaller chunk size if
timing/throughput matters. Verify with known CRC32 test vectors in simulation.

### 8.3 `rtl/tx_arbiter.vhd` (new)

- Accepts a byte stream from `message_source` (v1) and `file_source` (v2).
- Forwards exactly one complete datagram to `udp_tx`, from first byte to `last`.
- Latches the selected source; never interleaves bytes from two sources.
- Priority: serve `message_source` at datagram boundaries so LED events and the
  once-per-second status heartbeat are not delayed by a long file.
- File source gets all remaining capacity.
- If a source has no data, the other source proceeds.
- On reset, returns to idle.

### 8.4 `rtl/led_registers.vhd` (modify)

- Widen address ports to 8–12 bits.
- Instantiate `bulk_fifo`, `file_source`, and `tx_arbiter`.
- Route the arbiter output into the existing `udp_tx` instance.
- Add the new register decode and readback cases.
- Keep existing register behavior and `led_n` unchanged.
- Keep `tx_done`/`tx_error` counters for both sources; add file-specific
  counters at the new offsets.
- Guard metadata writes with `busy = 0`.
- Keep the existing explicit `OBUFT` MDIO and no RX ports.

### 8.5 Build/constraints

- `scripts/build.tcl` adds all `rtl/*.vhd` automatically
  (`scripts/build.tcl:4`), so new modules are picked up.
- If the AXI address width changes, update the block design connection and
  re-run `validate_bd_design`.
- No new top-level pins. `constraints.xdc` should not gain RX pins.
- Re-run timing, DRC, and the isolation audit. Resource estimate: roughly
  4–6 BRAM tiles for a 16 KB FIFO plus chunk buffer, and a few hundred to
  ~2k LUTs for CRC/arbiter/control. Current usage is 4818 LUTs, 9774 registers,
  0 BRAM (`VALIDATION.md:39`), so the ZC7Z020 has room.

### 8.6 Simulation

Add testbenches:

- `sim/tb_bulk_fifo.vhd`: fill/drain, full/empty, byte order, reset.
- `sim/tb_file_source.vhd`: known pattern, begin/chunk/end headers, offsets,
  last short chunk, CRC, zero-byte file, abort, underflow.
- `sim/tb_tx_arbiter.vhd`: no byte interleaving, event priority, file
  throughput, backpressure.
- Extend `sim/tb_led_registers.vhd` for the new registers, partial writes,
  metadata locking, start/done/abort.

Update `scripts/simulate.tcl:6-15` with the new top levels and PASS markers.
Update `scripts/check_frames.py` to capture file frames and reassemble them
with the Python receiver, then compare the SHA-256.

---

## 9. ARM software changes

### 9.1 New binary upload server (`software/file_server.c`, `software/file_server.h`)

- Separate lwIP TCP listener on **port 5003**.
- Binary framing; never uses `command_execute`.
- One upload at a time; reject a second concurrent connection.
- Uses a bounded static DDR buffer (start with 2 MB; measure and adjust).
- Only calls `tcp_recved` after bytes are safely stored or pushed, so laptop 1
  is throttled by real capacity.
- Supports clean abort on disconnect, timeout, oversize, or bad header.

Suggested TCP upload framing (laptop 1 → PS):

| Offset | Bytes | Field |
|---|---:|---|
| 0 | 4 | magic `DIOF` |
| 4 | 1 | version 1 |
| 5 | 1 | flags (reserved) |
| 6 | 2 | header length |
| 8 | 8 | file size |
| 16 | 4 | chunk size (must be ≤ 1400) |
| 20 | 32 | SHA-256 of the file |
| 52 | 2 | filename length |
| 54 | ... | filename |
| ... | ... | raw file bytes |

The server replies on TCP (allowed: this is the PS side, not the PL diode) with
a small ASCII/binary status: accepted, rejected reason, pass count, bytes
queued, or done. This reply is only for laptop 1 and never reaches laptop 2.

### 9.2 File transfer state machine

Recommended states:

```
IDLE -> RECEIVE_HEADER -> RECEIVE_BODY -> READY -> PASS_ACTIVE -> PASS_DONE
                 |              |           |          |
                 +-> ERROR <----+-----------+----------+
```

- `RECEIVE_HEADER`: validate magic, version, size, chunk size, filename.
- `RECEIVE_BODY`: store bytes in DDR; update running hash.
- `READY`: verify declared SHA-256 against computed hash; write metadata
  registers; report readiness to laptop 1.
- `PASS_ACTIVE`: write `FILE_ID`, sizes, chunk size, pass number, SHA words;
  set `BULK_CTRL.start`; push words while `BULK_FREE > 0`; poll `BULK_STATUS`.
- `PASS_DONE`: check `SENT_CHUNKS == TOTAL_CHUNKS` and `BULK_ERRORS == 0`.
  If more passes are requested, increment pass and repeat from `PASS_ACTIVE`.
- `ERROR`: clear FIFO with abort, report reason, return to idle.

### 9.3 Flow control

- Before each `BULK_DATA` write, poll `BULK_FREE`. If zero, service lwIP timers
  and other TCP connections, then poll again.
- Do not busy-wait forever without calling `tcp_fasttmr`, `tcp_slowtmr`, and
  `xemacif_input`.
- Bound every wait with a timeout and an explicit error path.
- The existing main loop in `software/main.c:50-55` should call a new
  `file_server_poll()` (or equivalent) each iteration.

### 9.4 Register access (`software/fpga.c`, `software/fpga.h`)

Add accessors:

- `fpga_bulk_status()`
- `fpga_bulk_free()`
- `fpga_bulk_level()`
- `fpga_bulk_write_word(uint32_t)`
- `fpga_bulk_start()`
- `fpga_bulk_abort()`
- `fpga_set_file_metadata(...)`
- `fpga_bulk_sent_chunks()`
- `fpga_bulk_errors()`

Keep the existing 10 ms bounded polling style. Do not add a register write that
can block forever on a stalled AXI bus.

### 9.5 Hashing

- Compute CRC32 incrementally while receiving (or from DDR after receive).
- Compute SHA-256 over the DDR buffer. Either use a small portable
  implementation in `software/` or a compact library already available in the
  BSP; verify against known test vectors.
- Compare the declared SHA-256 with the computed one before starting any pass.
- Send the SHA-256 to the PL via the SHA registers for inclusion in begin/end
  messages.

### 9.6 Memory and limits

- Define `FILE_MAX_BYTES` in one place (start 2 MB).
- Reject files larger than `FILE_MAX_BYTES` before receiving the body, with a
  clear TCP error.
- Verify the linker script has room for the buffer; if not, reduce the limit
  or move to a streaming design.
- Zero-length files are valid: send begin + end, zero chunks.

### 9.7 Build integration

`scripts/build_software.py:36` hard-codes the application source list. Add
`file_server.c` (and any new `.c` files) there. `build_software.py:31-32` already
copies all `software/*.c` and `*.h` into the Vitis source directory, so new
headers are picked up automatically.

---

## 10. Laptop 1 client (`file_client.py`, new)

- CLI: `python file_client.py <file.txt> [--host 192.168.2.2] [--port 5003] [--passes N]`.
- Read the file as bytes.
- Compute SHA-256 locally.
- Connect to TCP 5003, send the upload header, then stream the file in bounded
  blocks.
- Respect TCP backpressure (`sendall` blocking is fine).
- Print progress: bytes sent, rate, pass number.
- Print the final result: accepted/rejected, computed hash, number of passes.
- Never modify the input file.
- On error, print a clear reason and exit non-zero.

This is separate from `client.py`; keep `client.py` for the existing LED tests.

---

## 11. Laptop 2 receiver changes

### 11.1 `receiver/protocol.py`

- Keep the existing v1 `decode()` and `Tracker` behavior unchanged.
- Add version dispatch:
  - v1 → existing event/status decoding.
  - v2 → `FileBegin`, `FileChunk`, `FileEnd` dataclasses.
- Validate strictly:
  - magic, version, kind, payload length
  - session non-zero
  - `file_id` non-zero
  - `offset + chunk_len <= total_size`
  - `chunk_len <= chunk_size`
  - offset alignment except the final chunk
  - CRC32 matches chunk data
- Do not let malformed v2 messages affect v1 tracker statistics.

### 11.2 `receiver/file_assembler.py` (new)

State per active transfer:

- `file_id`, `session`, `total_size`, `total_chunks`, `chunk_size`
- `sha256`, `file_crc32`, sanitized filename
- received-chunk bitmap or set of offsets
- output file handle and `.part` path
- pass statistics, duplicates, invalid chunks

Behavior:

1. On `file_begin`: validate metadata, create `<out-dir>/<name>.part`, reset
   state. If a different `file_id` is already active, finalize/abandon the old
   one explicitly.
2. On `file_chunk`: verify `file_id`, bounds, alignment, CRC32. If the offset is
   already present, count a duplicate and ignore. Otherwise seek and write the
   data, mark the offset present.
3. On `file_end`: check all chunks present. Read the completed `.part` file,
   compute SHA-256, compare with the manifest. On match, `os.replace` to the
   final name and report success. On mismatch or missing chunks, keep the
   `.part` file and report exactly what is missing.
4. Handle new sessions: reset active state; remember a bounded number of
   completed `file_id`s to ignore late packets from earlier passes.
5. Never trust the filename from the network: use `os.path.basename`, strip
   separators, limit length, and write only inside `--out-dir`.
6. Cap `total_size` and `total_chunks` to configured limits to avoid resource
   exhaustion from malformed traffic.

### 11.3 `receiver/receiver.py`

- Keep the existing LED GUI and console output.
- Add `--out-dir` (default `received/`).
- Feed v2 messages into the assembler.
- Show file progress: active file name, bytes/chunks received, missing count,
  pass number, last result.
- In console mode, print concise file events and a final summary.
- Keep the source filter and port behavior; file messages use the same
  `192.168.3.2:5002` source.
- Do not send anything from the receiver.

### 11.4 Receiver tests

Add `receiver/test_file_protocol.py`:

- round-trip encode/decode for begin/chunk/end
- chunk boundary and last short chunk
- out-of-order and duplicate chunks
- multiple passes fill gaps
- corrupted chunk CRC rejected
- offset overflow / misalignment rejected
- zero-byte file
- SHA mismatch does not rename
- incomplete transfer keeps `.part` and reports missing ranges
- session restart
- filename sanitization
- malformed/oversized metadata bounded

Extend `receiver/test_protocol.py` only if needed; existing v1 tests must keep
passing unchanged.

---

## 12. End-to-end flow

1. Operator runs `python file_client.py notes.txt` on laptop 1.
2. Client reads the file, computes SHA-256, connects to `192.168.2.2:5003`.
3. ARM `file_server` validates the header and streams the body into the DDR
   buffer, computing the hash.
4. ARM verifies the declared hash, writes file metadata registers, and reports
   `READY` to laptop 1.
5. For pass 1:
   - ARM sets `FILE_ID`, `TOTAL_SIZE`, `CHUNK_SIZE`, `TOTAL_CHUNKS`,
     `PASS_NUMBER`, and SHA registers.
   - ARM writes `BULK_CTRL.start`.
   - ARM pushes 32-bit words into `BULK_DATA` while `BULK_FREE > 0`.
6. PL `file_source` reads bytes from the bulk FIFO, builds chunks, computes
   CRC32, and emits `file_begin` / `file_chunk` / `file_end`.
7. `tx_arbiter` interleaves complete datagrams with LED events/status; `udp_tx`
   adds Ethernet/IPv4/UDP headers, checksums, FCS, and padding; `rgmii_tx`
   transmits on PL ETH.
8. Laptop 2 receiver decodes v2, validates CRC, writes chunks at their offsets,
   and tracks missing chunks.
9. On `file_end`, the receiver verifies all chunks and the SHA-256, then renames
   the `.part` file to the final name.
10. If pass 1 is incomplete on laptop 2, the operator/ARM runs another pass.
    Chunks already present are ignored; missing chunks are filled.
11. When the hash matches, the transfer is complete. Report pass count, byte
    count, and throughput.

---

## 13. Phased implementation plan

### Phase 0 — Baseline and measurement

- Freeze the current working LED build.
- Measure:
  - maximum sustainable PS→PL AXI4-Lite word-write rate
  - maximum sustainable PL→UDP frame rate for 1400-byte chunks
  - available DDR for a static file buffer
- Decide `FILE_MAX_BYTES` and whether Phase 1 AXI4-Lite is sufficient or DMA is
  required.
- Record results in a new validation note.

Exit criteria: documented throughput numbers and a chosen file-size target.

### Phase 1 — Protocol and Python reference

- Finalize the DIOD v2 layout in section 6.
- Implement v2 encode/decode and `file_assembler.py` in Python.
- Implement `file_client.py` (can initially target a local test server).
- Add unit tests for chunking, reordering, duplicates, loss, CRC, SHA, bounds,
  and filename safety.
- Update `PROTOCOL.md` with the v2 specification.

Exit criteria: Python tests pass; a simulated file round-trips through the
protocol and assembler with a matching hash.

### Phase 2 — ARM ingest and DDR buffer

- Add `file_server.c/h` on TCP 5003.
- Add the bounded DDR buffer, header validation, hashing, and state machine.
- Add register accessors in `fpga.c/h` (against a mock/register stub if PL is
  not ready).
- Integrate `file_server_poll()` into `main.c`.
- Update `build_software.py` source list.
- Add error handling and clean abort.

Exit criteria: laptop 1 can upload a file to the ARM, the ARM reports the
computed hash, and the build passes. No PL transfer yet.

### Phase 3 — PL bulk path

- Add `bulk_fifo.vhd`, `file_source.vhd`, and `tx_arbiter.vhd`.
- Extend `led_registers.vhd` with the new registers and instances.
- Widen the AXI address ports and update the block design.
- Add VHDL testbenches.
- Extend `simulate.tcl` and `check_frames.py`.
- Verify v1 LED/status behavior is unchanged.

Exit criteria: simulation produces valid begin/chunk/end frames; Python
reassembles a known pattern with matching SHA-256; v1 simulations still pass.

### Phase 4 — Hardware integration

- Build the bitstream and software, program the board.
- Transfer a small text file end-to-end.
- Verify the received file is byte-identical.
- Check LED/status behavior during and after transfer.
- Measure actual rate and note any gaps.

Exit criteria: small file (e.g. 1 KB) round-trips correctly on real hardware;
existing LED acceptance tests still pass.

### Phase 5 — Reliability and larger files

- Add repeated passes (carousel) controlled by the ARM/client.
- Test 100 KB and 1 MB files.
- Test cable pull mid-transfer and recovery on a later pass.
- Add per-chunk CRC failure handling and explicit receiver reports.
- Add a 10-minute soak test with mixed LED events and file traffic.

Exit criteria: target-size file completes with matching SHA-256 after one or
more passes; failures are reported accurately; no regressions.

### Phase 6 — Optional performance and robustness

- Replace AXI4-Lite bulk writes with AXI DMA if measurements require it.
- Add forward error correction (e.g. XOR parity groups or Reed–Solomon) if loss
  rates justify it.
- Add autonomous PL carousel if the ARM should not re-feed passes.
- Add resumable transfers / multiple queued files if needed.

Exit criteria: documented throughput and loss-recovery behavior for the chosen
target.

### Phase 7 — Documentation and validation

- Update `README.md`, `PROTOCOL.md`, `ARCHITECTURE.md`, `VALIDATION.md`.
- Update `LAPTOP2_HANDLEIDING.md` with the file-transfer procedure.
- Update `scripts/package.py` and `laptop2_receiver.zip` so laptop 2 gets the
  new receiver and assembler.
- Record final timing, DRC, isolation, resource usage, and hardware results.

Exit criteria: another person can reproduce the build and transfer using only
the docs.

---

## 14. Test plan

### 14.1 Unit / protocol

- v1 decode and `Tracker` tests unchanged (`receiver/test_protocol.py`).
- v2 encode/decode round-trip.
- Chunk boundary cases: 1 byte, exactly `chunk_size`, `chunk_size + 1`, zero.
- Out-of-order, duplicate, multiple passes.
- Corrupted CRC and corrupted SHA.
- Offset overflow, misalignment, wrong `file_id`, wrong session.
- Filename sanitization and output-directory confinement.
- Incomplete file handling.

### 14.2 RTL simulation

- `tb_bulk_fifo`: fill/drain, full/empty, byte order, reset.
- `tb_file_source`: headers, offsets, last chunk, CRC, zero-byte file, abort,
  underflow, metadata lock.
- `tb_tx_arbiter`: no interleaving, event priority, fairness, backpressure.
- Extended `tb_led_registers`: new registers, partial writes, busy guards.
- `check_frames.py`: parse captured frames, verify Ethernet/IPv4/UDP checksums
  and FCS, reassemble the file, compare SHA-256.

### 14.3 Hardware

- 0-byte, 1 KB, 100 KB, and 1 MB text files.
- LF, CRLF, UTF-8, BOM, and non-ASCII bytes.
- Consecutive transfers.
- LED events and `STATUS` during file transfer.
- Cable pull mid-transfer and recovery on a later pass.
- TCP disconnect mid-upload (ARM aborts cleanly; no PL pass starts).
- Oversized file rejected before body transfer.
- 10+ minute soak with mixed traffic.
- Throughput and gap measurements.

### 14.4 Regression and safety

- `python client.py --test` still passes.
- `python -m unittest discover -s receiver -p test_protocol.py -v` still passes.
- `python scripts/check_frames.py` still passes for v1 frames.
- Timing WNS ≥ 0, DRC clean.
- Isolation audit still shows no PL RX ports and no MDIO input load.
- No new top-level RX pins in `constraints.xdc`.

---

## 15. Risks and mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| No PL return path | Cannot request retransmission | Carousel passes, per-chunk CRC, whole-file SHA, explicit missing-chunk report |
| AXI4-Lite too slow | Large files take too long | Measure in Phase 0; switch to AXI DMA in Phase 6 if needed |
| PL FIFO underflow/overrun | Corrupt or dropped chunks | `BULK_FREE` polling, `BULK_ERRORS`, abort on error, receiver CRC |
| ARM DDR buffer too small | Cannot accept large files | Explicit `FILE_MAX_BYTES`, reject early, document limit |
| lwIP memory pressure | TCP stalls or crashes | Bounded buffers, `tcp_recved` only after storage, measure pbuf pool |
| Binary upload breaks ASCII server | Existing LED tests fail | Separate TCP port 5003; leave `tcp_server.c` semantics unchanged |
| Event starvation during file | LED/status latency | Arbiter gives event/status priority at datagram boundaries |
| Receiver disk/memory abuse | Malformed traffic fills disk | Bounds on size/chunks, sanitized filenames, `--out-dir` confinement |
| CRC/SHA implementation bugs | False success or false failure | Known test vectors in simulation and unit tests |
| Timing/resource regression | Bitstream fails | Re-run timing, DRC, utilization, isolation after every RTL change |
| Session/restart confusion | Late chunks mix files | Session and `file_id` checks; bounded retired-ID set |
| Loss correlated with time | Carousel may not fill a gap | Add FEC (parity/Reed–Solomon) in Phase 6 if measurements show it |

---

## 16. Acceptance criteria

- [ ] A target-size `.txt` file sent from laptop 1 is reconstructed on laptop 2
      with an identical SHA-256.
- [ ] The receiver reports completion and the final output path.
- [ ] Missing or corrupted chunks are detected and reported, never silently
      written as a complete file.
- [ ] Existing `LED`, `STATUS`, `TXSTATUS`, and `client.py --test` behavior is
      unchanged.
- [ ] Existing v1 receiver and frame-check tests still pass.
- [ ] The PL path remains transmit-only: no RX pins, no MDIO reads, no TCP on PL.
- [ ] Timing WNS ≥ 0, DRC clean, isolation audit passes.
- [ ] Throughput, maximum file size, and pass/repeat behavior are documented.
- [ ] `LAPTOP2_HANDLEIDING.md` explains how to receive and verify the file.

---

## 17. Out of scope (for this plan)

- Guaranteed delivery over a one-way channel.
- Encryption, authentication, signatures, or malware scanning.
- Secure boot, bitstream locking, or debugger restrictions.
- Gigabit line-rate claims.
- Video or streaming media.
- Multi-file queues or resumable transfers (unless added in Phase 6).
- Any change to the PL Ethernet direction or physical isolation claims.

---

## 18. Files to add or change later (not now)

This table is a checklist for the implementation phases. **No code is changed by
this document.**

| File | Action | Purpose |
|---|---|---|
| `rtl/bulk_fifo.vhd` | add | PS→PL 32-bit-in / 8-bit-out FIFO |
| `rtl/file_source.vhd` | add | DIOD v2 begin/chunk/end producer |
| `rtl/tx_arbiter.vhd` | add | Multiplex v1 events and v2 file datagrams |
| `rtl/led_registers.vhd` | modify | New registers, instances, address width |
| `scripts/build.tcl` | maybe modify | AXI address width / BD connection |
| `scripts/simulate.tcl` | modify | New testbench top levels and markers |
| `scripts/check_frames.py` | modify | Validate v2 frames and reassemble |
| `software/file_server.c` | add | TCP 5003 binary upload |
| `software/file_server.h` | add | File server interface |
| `software/fpga.c` | modify | Bulk register accessors |
| `software/fpga.h` | modify | Bulk register declarations |
| `software/main.c` | modify | Initialize/poll file server |
| `software/file_hash.c/.h` | add | CRC32/SHA-256 helpers if needed |
| `scripts/build_software.py` | modify | Add new application sources |
| `file_client.py` | add | Laptop 1 file uploader |
| `receiver/protocol.py` | modify | DIOD v2 decode dispatch |
| `receiver/file_assembler.py` | add | Reassemble and verify files |
| `receiver/receiver.py` | modify | File progress, `--out-dir` |
| `receiver/test_file_protocol.py` | add | v2 and assembler tests |
| `sim/tb_bulk_fifo.vhd` | add | FIFO testbench |
| `sim/tb_file_source.vhd` | add | File source testbench |
| `sim/tb_tx_arbiter.vhd` | add | Arbiter testbench |
| `sim/tb_led_registers.vhd` | modify | New register coverage |
| `PROTOCOL.md` | modify | DIOD v2 specification |
| `ARCHITECTURE.md` | modify | Bulk data path and limits |
| `README.md` | modify | Usage and build notes |
| `LAPTOP2_HANDLEIDING.md` | modify | File receive procedure |
| `VALIDATION.md` | modify | New test results |
| `scripts/package.py` | modify | Ship new receiver files |

---

## 19. Open questions to decide before coding

1. **Maximum file size for Phase 1?** Recommendation: 2 MB with AXI4-Lite;
   raise after measuring.
2. **Is AXI4-Lite fast enough, or should Phase 1 start with AXI DMA?**
   Recommendation: measure in Phase 0, then decide. DMA is the safer choice for
   files above a few MB or when multiple passes must be fast.
3. **How many automatic passes by default?** Recommendation: 3, configurable by
   the client and operator.
4. **Should the receiver keep the original filename?** Recommendation: yes, but
   sanitized and confined to `--out-dir`; default to `received_<file_id>.txt` if
   absent or unsafe.
5. **Should file messages share UDP port 5002?** Recommendation: yes, with new
   DIOD v2 kinds. It avoids firewall and address changes on laptop 2.
6. **Should the heartbeat continue during file transfer?** Recommendation: yes;
   event/status priority in the arbiter.
7. **Is XOR parity/FEC required for the acceptance target?** Recommendation:
   start with carousel + CRC/SHA; add FEC only if measured loss requires it.

---

## 20. Summary

The fastest safe route is:

1. Define and test the DIOD v2 file protocol in Python.
2. Add a binary upload server on the ARM with a bounded DDR buffer.
3. Add a small AXI4-Lite bulk FIFO, a file source, and an arbiter in the PL.
4. Reuse the existing `udp_tx`/`rgmii_tx` and receiver pipeline.
5. Verify every file with per-chunk CRC32 and whole-file SHA-256.
6. Use repeated passes to tolerate loss, because the diode has no return path.
7. Measure throughput early and move to AXI DMA only if needed.

This keeps the existing LED demo working, preserves the transmit-only PL path,
and gives laptop 2 a complete, verifiable text file instead of a best-effort
stream.

