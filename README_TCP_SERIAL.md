# Starting point: upload a file to the ARM and print it on the serial monitor

This README is the **first implementation milestone** for the file-transfer
feature. Start here. It gives you a working path from laptop 1 to the ARM
processor, with the received file printed on the serial monitor.

Use this as the base you extend later. Once this works, the same upload framing,
DDR buffer, and hashing code are reused for the PL/UDP transfer described in
`README_FILE_TRANSFER.md`.

---

## 1. What you are building

A small, complete feature:

```
laptop 1 --TCP 5003--> PS ETH 192.168.2.2 / ARM lwIP
ARM --DDR buffer--> CRC32 + SHA-256
ARM --PS UART0--> serial monitor on laptop 1
```

You send a `.txt` file from laptop 1, the ARM receives and stores the exact
bytes, and the serial monitor shows:

- file name and size,
- CRC32 and SHA-256,
- the file contents (escaped, bounded),
- a final `result=MATCH` line.

There is no FPGA/PL work in this milestone. The PL Ethernet path, UDP framing,
and laptop 2 are intentionally left for the next milestone.

---

## 2. Scope

### In scope

- A binary-safe TCP upload server on the ARM (new port 5003).
- A bounded file buffer in DDR.
- CRC32 and SHA-256 computation on the ARM.
- A readable UART report on PS UART0.
- A laptop 1 client that sends a file and compares hashes.
- Clean handling of empty, large, malformed, and aborted uploads.

### Out of scope

- PL bulk FIFO, `file_source`, `tx_arbiter`.
- UDP file messages and laptop 2.
- Bitstream, constraints, or receiver changes.
- Encryption, authentication, or guaranteed delivery.
- Replacing the existing LED command server on port 5001.

---

## 3. Why start here

The existing TCP server is line-oriented ASCII:

- maximum line length 64 bytes (`software/tcp_server.c:8`),
- bytes outside `32..126` are rejected (`software/tcp_server.c:34`).

A file is binary data, so it cannot use that path. Building the ARM upload first
gives you a clean, testable foundation before touching the FPGA:

- If the hash matches here, the upload/storage/hash logic is correct.
- Any later PL failure is then isolated to the FPGA path.
- You can develop and debug with only `run.ps1 software`, a serial terminal, and
  the client.

---

## 4. Architecture

```
laptop 1
  file_client.py
      |  TCP 5003, DIOF binary framing
      v
PS ETH 192.168.2.2 / ARM lwIP
  file_server.c
      |  validate header
      |  store bytes in DDR buffer
      |  compute CRC32 + SHA-256
      v
  uart_report.c
      |  xil_printf() on PS UART0
      v
USB-UART on the Z7-Nano
      |
      v
serial monitor on laptop 1
```

The UART is a **bench/debug output on laptop 1's side**. It is not connected to
laptop 2 and is not part of the diode boundary.

---

## 5. Prerequisites

- Z7-Nano board with the existing LED firmware.
- USB-JTAG and the board's USB-UART connected to laptop 1.
- Vivado/Vitis 2026.1 at `C:\AMDDesignTools\2026.1` (as used by `run.ps1`).
- Python 3 on laptop 1.
- PS Ethernet configured as `192.168.2.1/24`; board is `192.168.2.2`.
- A serial terminal (PuTTY, Tera Term, or PowerShell).
- The existing build already enables PS UART0 on MIO 14–15
  (`scripts/build.tcl:21-22`), and `init_platform()` initializes the platform.

---

## 6. Files to add or change

| File | Action | Purpose |
|---|---|---|
| `software/file_server.c` | add | TCP 5003 listener, header parsing, DDR buffer |
| `software/file_server.h` | add | File server interface |
| `software/file_hash.c` | add | CRC32 and SHA-256 helpers |
| `software/file_hash.h` | add | Hash interface |
| `software/uart_report.c` | add | Bounded, escaped UART dump |
| `software/uart_report.h` | add | UART report interface |
| `software/main.c` | modify | Initialize and poll the file server |
| `scripts/build_software.py` | modify | Add the new `.c` files to `USER_COMPILE_SOURCES` (line 36) |
| `file_client.py` | add | Laptop 1 uploader and hash comparison |

Notes:

- `scripts/build_software.py:31-32` already copies every `software/*.c` and
  `*.h` into the Vitis source directory, so only the explicit source list at
  line 36 needs the new `.c` files.
- Keep `software/tcp_server.c` unchanged; the LED commands on port 5001 must
  keep working exactly as before.

---

## 7. Upload protocol

Use a small binary header followed by the raw file bytes. This same header is
reused later for the PL transfer, so define it once.

### 7.1 Header (network byte order)

| Offset | Bytes | Field |
|---|---:|---|
| 0 | 4 | magic `DIOF` |
| 4 | 1 | version `1` |
| 5 | 1 | flags (reserved, 0) |
| 6 | 2 | header length |
| 8 | 8 | file size |
| 16 | 4 | chunk size (≤ 1400; reserved for the PL milestone) |
| 20 | 32 | SHA-256 of the file |
| 52 | 2 | filename length |
| 54 | ... | UTF-8 filename |
| ... | ... | raw file bytes |

### 7.2 Server behavior

1. Read and validate the header before reading the body.
2. Reject if:
   - magic/version is wrong,
   - `size > FILE_MAX_BYTES`,
   - filename length is out of range,
   - a second upload is already active.
3. Store the body in the DDR buffer and update CRC32 + SHA-256 as bytes arrive.
4. Compare the declared SHA-256 with the computed one.
5. Print the UART report.
6. Send a short TCP status line to laptop 1.

### 7.3 TCP replies

```
OK FILE name=notes.txt size=1234 crc32=89abcdef sha256=<hex>
ERR FILE reason=TOO_LARGE max=2097152
ERR FILE reason=HASH_MISMATCH expected=<hex> computed=<hex>
ERR FILE reason=ABORTED received=512 expected=1234
```

These replies go only to laptop 1. They never cross the PL diode.

---

## 8. ARM implementation

### 8.1 Suggested state machine

```
IDLE
  -> HEADER       read and validate DIOF header
  -> BODY         store bytes, update CRC32/SHA-256
  -> VERIFY       compare declared SHA-256
  -> REPORT       print UART dump, send TCP reply
  -> IDLE
        \
         -> ERROR  clear buffer, send TCP error, return to IDLE
```

Rules:

- One upload at a time.
- On disconnect or timeout, clear the buffer and return to `IDLE`.
- Never call `tcp_recved` for bytes that were not stored; this gives TCP
  backpressure to laptop 1.
- Keep every wait bounded.

### 8.2 DDR buffer and limits

- Define `FILE_MAX_BYTES` in one place. Start with **2 MB**.
- Reject oversize files before receiving the body.
- Verify the linker script has room for the buffer; if not, reduce the limit.
- Zero-byte files are valid.
- Reuse the buffer between uploads; clear the state, not necessarily the whole
  buffer.

### 8.3 Hashing

- Compute CRC32 and SHA-256 incrementally while receiving, or from the DDR
  buffer after the body is complete.
- Verify the implementation against known test vectors before relying on it.
- Compare the declared SHA-256 with the computed value before reporting success.

### 8.4 UART reporting

- Use `xil_printf` with `\r\n` line endings.
- Print after the body is received, not during the TCP hot path.
- Bound the printed body with a cap (default 4096 bytes).
- Always print full-file hashes, even when the body is capped.

### 8.5 Main loop integration

The existing main loop is in `software/main.c:50-55`. Add a non-blocking
`file_server_poll()` call next to the lwIP timer and input calls. Keep the
existing timer/input order so the LED server stays responsive.

If a push/poll loop must wait, keep servicing:

- `tcp_fasttmr()`
- `tcp_slowtmr()`
- `xemacif_input(echo_netif)`

Use the existing bounded-polling style from `software/fpga.c:8-25`.

### 8.6 Build integration

Add the new `.c` files to the list in `scripts/build_software.py:36`:

```
fpga.c, command.c, tcp_server.c, file_server.c, file_hash.c,
uart_report.c, vendor_xemacpsif_physpeed.c
```

Headers are copied automatically by `build_software.py:31-32`.

---

## 9. Serial output format

Use a stable, greppable format. Escape bytes so the terminal stays readable.

```
[FILE] begin name=notes.txt size=1234
[FILE] crc32=89abcdef sha256=<64 hex chars>
[FILE] ---- BEGIN BODY ----
[FILE] 0001: Hello, this is line one.
[FILE] 0002: Tweede regel met UTF-8: ...
[FILE] 0003: control bytes shown as \x00\x01\x02
[FILE] ---- END BODY ----
[FILE] body shown=1234 of 1234 bytes
[FILE] verify size=1234 crc32=89abcdef sha256=<64 hex chars> result=MATCH
```

Rules:

- Print bytes `0x20..0x7E` as-is.
- Convert line endings to `\r\n` for the serial line.
- Escape all other bytes as `\xNN`.
- Optional line numbers (`0001: `) can be toggled.
- Cap each printed line (for example 120 characters).
- Always end with one `[FILE] verify ... result=MATCH` line.
- If the body is capped, print `body omitted` and still print the hashes.

### UART throughput

| Baud | Approximate payload rate | 1 KB | 100 KB | 1 MB |
|---:|---:|---:|---:|---:|
| 115200 | ~11.5 KB/s | ~0.09 s | ~9 s | ~90 s |
| 921600 | ~92 KB/s | ~0.01 s | ~1.1 s | ~11 s |

Do not print a large file synchronously. Default to a 4096-byte body cap and
always print the hashes.

---

## 10. Laptop 1 client (`file_client.py`)

Implement:

- Read the file as bytes.
- Compute CRC32 and SHA-256 locally.
- Connect to `192.168.2.2:5003`.
- Send the DIOF header and the body in bounded blocks.
- Read the TCP reply.
- Print a side-by-side comparison:

```
local  size=1234 crc32=89abcdef sha256=<hex>
remote size=1234 crc32=89abcdef sha256=<hex>
result=MATCH
```

- Exit non-zero on error or hash mismatch.
- Never modify the input file.

Useful flags:

- `--uart-check` (send and compare)
- `--uart-print-limit N`
- `--uart-no-body`
- `--timeout S`

Keep this separate from the existing `client.py`, which stays dedicated to the
LED commands.

---

## 11. Build and run

1. Build the software:

   ```powershell
   .\scripts\run.ps1 software
   ```

2. Program the board (full restart; the bitstream is unchanged):

   ```powershell
   .\scripts\run.ps1 program
   ```

3. Find the serial port:

   ```powershell
   [System.IO.Ports.SerialPort]::GetPortNames()
   Get-CimInstance Win32_SerialPort | Select-Object DeviceID,Description
   ```

4. Open the serial monitor at **115200 8N1, no flow control**. In PowerShell:

   ```powershell
   $port = New-Object System.IO.Ports.SerialPort COM3,115200,None,8,one
   $port.Open()
   $port.ReadExisting()
   ```

5. Confirm the existing firmware is alive:

   ```powershell
   python .\client.py STATUS
   python .\client.py TXSTATUS
   ```

   `STATUS` should show version `00020000`.

6. Send a small file:

   ```powershell
   python .\file_client.py .\sample.txt --uart-check
   ```

7. Check the serial monitor and the client output for the same size, CRC32,
   SHA-256, and `result=MATCH`.

---

## 12. Definition of done

- [ ] A file uploads from laptop 1 to `192.168.2.2:5003`.
- [ ] The ARM reports the same size, CRC32, and SHA-256 as laptop 1.
- [ ] The serial monitor shows the escaped body (up to the cap) and a
      `result=MATCH` line.
- [ ] Empty, CRLF, UTF-8, and non-printable inputs are handled correctly.
- [ ] Oversize, hash mismatch, and mid-upload disconnect produce explicit errors.
- [ ] Existing `LED`, `STATUS`, `TXSTATUS`, and `client.py --test` still work.
- [ ] UART printing is bounded and does not stall a 100 KB upload.
- [ ] No RTL, bitstream, constraints, or receiver changes are required.

---

## 13. Test cases to run

| Case | Input | Expected |
|---|---|---|
| Empty file | 0 bytes | `size=0`, zero body, MATCH |
| Single byte | `A` | size 1, body shown, MATCH |
| Small ASCII | ~1 KB `.txt` | body shown, MATCH |
| LF and CRLF | mixed endings | bytes preserved, display normalized |
| UTF-8 / BOM | non-ASCII text | safe display, hash MATCH |
| Non-printable | `0x00`, `0x01`, `0xFF` | escaped as `\xNN`, MATCH |
| Medium file | 100 KB | body capped, hashes MATCH, no TCP stall |
| Oversize | `FILE_MAX_BYTES + 1` | `ERR TOO_LARGE`, body not stored |
| Wrong hash | bad SHA in header | `ERR HASH_MISMATCH` |
| Disconnect | close socket early | `ERR ABORTED`, next upload works |
| Concurrent | two TCP 5003 clients | second rejected cleanly |
| Repeated | same file twice | both MATCH |
| UART cap | `--uart-print-limit 64` | first 64 bytes shown, full hashes |
| UART no body | `--uart-no-body` | begin/verify only, MATCH |
| LED regression | `client.py --test` | existing tests pass |

---

## 14. Pitfalls

| Pitfall | Effect | Avoid by |
|---|---|---|
| Blocking UART dump | TCP stalls or times out | Print after receive, cap the body |
| Wrong baud rate | Garbage or no output | 115200 8N1 on both BSP and terminal |
| Printing raw binary | Unreadable terminal | Escape as `\xNN` |
| No buffer limit | Memory corruption or rejection | Explicit `FILE_MAX_BYTES` |
| Acknowledging unstored bytes | Data loss under load | `tcp_recved` only after storing |
| Sharing the port 5001 parser | LED commands break | Use a separate listener on 5003 |
| Hash bug | False success/failure | Known test vectors |
| Two serial readers | No output | One terminal per COM port |
| Long waits without lwIP service | TCP timeouts | Service timers/input while polling |

---

## 15. Next step

When this milestone works, continue with `README_FILE_TRANSFER.md`. The upload
framing, DDR buffer, and hashing code you built here are reused directly; the
next milestone adds:

1. metadata registers in `led_registers.vhd`,
2. the PS→PL bulk FIFO and `BULK_DATA` writes,
3. `file_source.vhd` and `tx_arbiter.vhd`,
4. DIOD v2 file messages over UDP 5002,
5. the laptop 2 file assembler.

Starting with this ARM/UART path keeps the first milestone small, testable, and
independent of the FPGA datapath.
