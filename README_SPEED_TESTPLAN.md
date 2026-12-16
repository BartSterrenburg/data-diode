# Speed Test Plan (>= 100 Mb/s)

Doel: aantonen dat de **zend-/upload-snelheid** (laptop 1 -> board) en de **ontvangstsnelheid** (board/PL -> laptop 2) minimaal **100 Mb/s** halen.

> **Eenheid:** 100 Mb/s = 100 megabit per seconde = 12,5 MB/s. In de rapportage altijd zowel Mb/s als MB/s noteren.

## 1. Scope

| Pad | Richting | Wat wordt gemeten | Huidige implementatie |
|---|---|---|---|
| PS-ingress (TCP upload) | laptop 1 -> ARM (`192.168.2.2:5003`) | netto payload-doorvoer van DIOF-upload | Beschikbaar (`file_server.c`, max 2 MB per upload) |
| PL-egress (UDP data-diode) | FPGA PL (`192.168.3.2`) -> laptop 2 (`192.168.3.255:5002`) | ontvangen UDP-payload-doorvoer op laptop 2 | Alleen DIOD v1 event/status (33 B) ingebouwd; voor 100 Mb/s is bulk/file-transfer testmodus nodig (zie README_FILE_TRANSFER.md) |

Beide metingen zijn nodig voor een volledige claim. Een meting alleen op TCP of alleen op UDP is onvoldoende.

## 2. Pass/fail criteria

- **PASS:** gemiddelde netto doorvoer >= 100 Mb/s over een meetvenster van minimaal 10 seconden, in 3 herhalingen.
- **PASS-stabiliteit:** geen run onder 95 Mb/s; packet loss/gaten worden gerapporteerd (voor UDP is verlies verwacht zonder retourkanaal, maar doorvoer wordt op ontvangen bytes berekend).
- **FAIL:** gemiddelde < 100 Mb/s, of meting niet reproduceerbaar.
- **Rapporteer altijd:** payload bytes, elapsed time, Mb/s, MB/s, CPU-belasting indicatie, packet/transfer count, fouten/crc-mismatches.

## 3. Voorwaarden / setup

### Hardware/netwerk
- Laptop 1 direct op PS ETH (`192.168.2.1/24`), board `192.168.2.2`.
- Laptop 2 direct op PL ETH (`192.168.3.1/24`), board zendt vanuit `192.168.3.2` naar `192.168.3.255:5002`.
- 1 Gbit/s link aan beide kanten (vereist; 100 Mbit link maakt 100 Mb/s onmogelijk). Controleer met:
  ```powershell
  Get-NetAdapter | Select-Object Name, LinkSpeed, Status
  ```
- Windows firewall: sta inbound UDP 5002 toe op laptop 2 testprofiel (of tijdelijk testprofiel).
- Geen andere zware netwerktraffic op testadapters.

### Software
- Python 3 op laptop 1 en laptop 2.
- Board geprogrammeerd met ` .\scripts\run.ps1 program` (schone sessie).
- Voor PL-egress 100 Mb/s: firmware/build die continu datagrammen kan zenden (bulk/file testmodus). Met alleen huidige LED/status-events is de throughput laag en dient Test B als **negatieve/baseline** meting te worden vastgelegd.

### Klok/meetnauwkeurigheid
- Gebruik `time.perf_counter()` (monotone hoge resolutie).
- Meet minimaal 10 s of minimaal 256 MB totaal volume (wat het grootst is).
- Warm-up run van 2 s niet meetellen.

## 4. Test A - PS-ingress upload-snelheid (laptop 1 -> board)

**Doel:** meet netto payload-doorvoer van de DIOF file-upload naar `file_server` (TCP 5003).

**Methode:** stuur herhaald een payload van maximale grootte (default 2 MB, conform `FS_MAX_BYTES` in `software/file_server.c`) over een TCP-verbinding per upload. Meet tijd van eerste payload-byte tot `OK FILE` reply. Elke upload wordt door de ARM gehasht (SHA-256/CRC32); een `result=MATCH` is verplicht.

**Beperkingen:** huidige server accepteert 1 upload tegelijk en max 2 MB. Dit meet de ingest+hash+ACK-pad; niet de PL-diode. Kleine buffer betekent meer TCP-handshake/ACK overhead per 2 MB; rapporteer dit.

### Testcode (opslaan als `scripts/speed_test_upload.py`)

```python
#!/usr/bin/env python3
"""Measure DIOF upload throughput to the ARM file server (TCP 5003).

Sends repeated uploads of a fixed payload and reports net payload throughput.
No external dependencies.
"""
import argparse
import hashlib
import os
import socket
import struct
import sys
import time

HEADER = struct.Struct("!4sBBHQI32sH")
MAGIC = b"DIOF"
VERSION = 1
CHUNK_SIZE = 1400
NAME = b"speed.bin"


def build_header(data):
    sha = hashlib.sha256(data).digest()
    header_len = 54 + len(NAME)
    hdr = HEADER.pack(MAGIC, VERSION, 0, header_len, len(data), CHUNK_SIZE, sha, len(NAME))
    return hdr, sha


def recv_reply(sock):
    buf = b""
    while b"\n" not in buf:
        chunk = sock.recv(4096)
        if not chunk:
            break
        buf += chunk
    return buf.decode("ascii", "replace").strip()


def one_upload(host, port, timeout, payload, header, sha_hex):
    t0 = time.perf_counter()
    with socket.create_connection((host, port), timeout=timeout) as sock:
        sock.settimeout(timeout)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        sock.sendall(header)
        sock.sendall(NAME)
        t_send_start = time.perf_counter()
        sock.sendall(payload)
        # shutdown write side so server sees clean EOF after full body
        try:
            sock.shutdown(socket.SHUT_WR)
        except OSError:
            pass
        reply = recv_reply(sock)
    t1 = time.perf_counter()
    ok = ("OK FILE" in reply) and (f"size={len(payload)}" in reply) and (sha_hex in reply)
    return ok, reply, (t1 - t0), (t1 - t_send_start)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="192.168.2.2")
    ap.add_argument("--port", type=int, default=5003)
    ap.add_argument("--size", type=int, default=2 * 1024 * 1024, help="payload bytes per upload (<= FS_MAX_BYTES)")
    ap.add_argument("--duration", type=float, default=10.0, help="minimum measured seconds")
    ap.add_argument("--warmup", type=float, default=2.0, help="warmup seconds (not counted)")
    ap.add_argument("--timeout", type=float, default=15.0)
    ap.add_argument("--pattern", choices=["zero", "random", "seq"], default="seq")
    args = ap.parse_args()

    if args.pattern == "zero":
        payload = bytes(args.size)
    elif args.pattern == "random":
        payload = os.urandom(args.size)
    else:
        payload = bytes((i & 0xFF) for i in range(args.size))

    header, sha = build_header(payload)
    sha_hex = sha.hex()
    total_bytes = 0
    runs = 0
    errors = 0
    t_start = time.perf_counter()
    warming = True
    warm_end = t_start + args.warmup
    measure_end = warm_end + args.duration
    samples = []

    print(f"target=tcp://{args.host}:{args.port} size={args.size} duration={args.duration}s warmup={args.warmup}s")
    while True:
        now = time.perf_counter()
        if warming and now >= warm_end:
            warming = False
            t_start = time.perf_counter()
            total_bytes = 0
            runs = 0
            errors = 0
            samples = []
            print("warmup_done: measuring")
        if (not warming) and now >= measure_end:
            break
        ok, reply, elapsed, send_elapsed = one_upload(args.host, args.port, args.timeout, payload, header, sha_hex)
        if not ok:
            errors += 1
            print(f"ERROR run={runs} elapsed={elapsed:.4f}s reply={reply}")
            if warming:
                continue
            else:
                break
        if not warming:
            total_bytes += args.size
            runs += 1
            mbps = (args.size * 8) / send_elapsed / 1_000_000
            samples.append(mbps)
            print(f"ok run={runs} bytes={args.size} total_s={elapsed:.4f} send_s={send_elapsed:.4f} inst={mbps:.2f} Mb/s")

    elapsed = time.perf_counter() - t_start
    if runs == 0:
        print("FAIL: no successful measured runs")
        return 2
    avg_mbps = (total_bytes * 8) / elapsed / 1_000_000
    avg_MBps = total_bytes / elapsed / 1_000_000
    min_mbps = min(samples)
    max_mbps = max(samples)
    print("---")
    print(f"runs={runs} errors={errors} payload_bytes={args.size} total_payload={total_bytes} elapsed={elapsed:.3f}s")
    print(f"avg={avg_mbps:.2f} Mb/s ({avg_MBps:.2f} MB/s) min={min_mbps:.2f} max={max_mbps:.2f} Mb/s")
    passed = errors == 0 and avg_mbps >= 100.0 and min_mbps >= 95.0
    print("result=" + ("PASS" if passed else "FAIL"))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
```

### Uitvoering
```powershell
# Laptop 1
python .\scripts\speed_test_upload.py --host 192.168.2.2 --port 5003 --size 2097152 --duration 10 --warmup 2
```

### Verwacht bewijs
- Console-output met per-run `result=MATCH`-equivalent (`ok ...`) en eindregel `result=PASS`.
- Log bewaren:
  ```powershell
  python .\scripts\speed_test_upload.py --host 192.168.2.2 --port 5003 --duration 10 *> .\reports\speed_upload.log
  ```

## 5. Test B - PL-egress ontvangstsnelheid (board -> laptop 2)

**Doel:** meet netto ontvangen UDP-payload-doorvoer op laptop 2.

**Methode:** laptop 2 luistert op UDP 5002 en telt alleen payload-bytes van de verwachte bron (`192.168.3.2:5002`). Meting over vast venster; rapporteer bytes, pakketten, Mb/s, gaten/sequence-info indien DIOD v2 file-chunks worden gebruikt.

**Belangrijk:** de huidige DIOD v1 LED/status-implementatie stuurt slechts kleine berichten (33 B payload) op events/heartbeat. Daarmee is 100 Mb/s niet haalbaar; deze test is dan een **baseline**. Voor een geldige 100 Mb/s-claim moet de zender een bulk-testmodus of de file-transfer implementatie (DIOD v2 chunk stream) draaien.

### Testcode (opslaan als `scripts/speed_test_receive.py`)

```python
#!/usr/bin/env python3
"""Measure UDP receive throughput for data-diode traffic on laptop 2.

Counts only UDP payload bytes from the expected source.
No external dependencies.
"""
import argparse
import socket
import sys
import time


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=5002)
    ap.add_argument("--source-ip", default="192.168.3.2")
    ap.add_argument("--source-port", type=int, default=5002)
    ap.add_argument("--duration", type=float, default=10.0, help="measure window seconds")
    ap.add_argument("--warmup", type=float, default=2.0)
    ap.add_argument("--max-packets", type=int, default=0, help="0 = unlimited")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 * 1024 * 1024)
    sock.bind((args.bind, args.port))
    sock.settimeout(0.5)

    print(f"listening udp://{args.bind}:{args.port} source={args.source_ip}:{args.source_port}")
    print(f"warmup={args.warmup}s duration={args.duration}s")

    warm_end = time.perf_counter() + args.warmup
    while time.perf_counter() < warm_end:
        try:
            sock.recvfrom(65535)
        except socket.timeout:
            continue

    start = time.perf_counter()
    end = start + args.duration
    total_bytes = 0
    total_packets = 0
    bad_source = 0
    min_len = None
    max_len = 0
    first = None
    last = None

    while True:
        now = time.perf_counter()
        if now >= end:
            break
        if args.max_packets and total_packets >= args.max_packets:
            break
        remaining = end - now
        sock.settimeout(min(0.5, max(0.01, remaining)))
        try:
            data, peer = sock.recvfrom(65535)
        except socket.timeout:
            continue
        if peer[0] != args.source_ip or peer[1] != args.source_port:
            bad_source += 1
            continue
        now = time.perf_counter()
        if first is None:
            first = now
        last = now
        n = len(data)
        total_bytes += n
        total_packets += 1
        min_len = n if min_len is None else min(min_len, n)
        max_len = max(max_len, n)

    sock.close()
    elapsed = (last - first) if first and last and last > first else args.duration
    mbps = (total_bytes * 8) / elapsed / 1_000_000
    MBps = total_bytes / elapsed / 1_000_000
    pps = total_packets / elapsed if elapsed > 0 else 0.0
    print("---")
    print(f"packets={total_packets} bad_source={bad_source} total_payload_bytes={total_bytes} elapsed={elapsed:.3f}s")
    print(f"payload_len_min={min_len} payload_len_max={max_len} avg_pps={pps:.1f}")
    print(f"throughput={mbps:.2f} Mb/s ({MBps:.2f} MB/s)")
    passed = mbps >= 100.0 and total_packets > 0
    print("result=" + ("PASS" if passed else "FAIL"))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
```

### Uitvoering
```powershell
# Laptop 2
python .\scripts\speed_test_receive.py --bind 0.0.0.0 --port 5002 --source-ip 192.168.3.2 --source-port 5002 --duration 10 --warmup 2
```

Log bewaren:
```powershell
python .\scripts\speed_test_receive.py --duration 10 *> .\reports\speed_receive.log
```

### Verwacht bewijs
- `throughput >= 100.00 Mb/s` en `result=PASS`.
- Screenshot/console-log met pakket-aantallen en elapsed time.
- Bij baseline op huidige DIOD v1-only firmware: lage Mb/s is verwacht; rapporteer als baseline, niet als 100 Mb/s bewijs.

## 6. Test C - End-to-end proof (aanbevolen)

**Doel:** bewijs dat data van laptop 1 werkelijk op laptop 2 aankomt met voldoende snelheid.

**Methode:**
1. Start ontvanger-meting op laptop 2 (Test B).
2. Start zender/upload op laptop 1 (Test A of bulk-testmodus die PL-stream activeert).
3. Vergelijk verzonden payload-bytes en ontvangen payload-bytes/tijdvenster.
4. Voor file-transfer modus: SHA-256 van ontvangen bestand moet gelijk zijn aan bron.

**Pass:** ontvangen netto doorvoer >= 100 Mb/s en integriteit PASS.

## 7. Rapporttemplate

| Datum | Tester | Firmware/commit | Pad | Payload/packet | Duur (s) | Runs/packets | Mb/s | MB/s | Fouten | Resultaat |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---|
|  |  |  | A PS-ingress |  |  |  |  |  |  |  |
|  |  |  | B PL-egress |  |  |  |  |  |  |  |
|  |  |  | C End-to-end |  |  |  |  |  |  |  |

## 8. Troubleshooting

- **< 100 Mb/s maar stabiel rond 90-95 Mb/s:** link staat mogelijk op 100 Mbit of Windows energy saving/autonegotiation issue; controleer `LinkSpeed`.
- **Hoge variantie:** disable VPN/firewall inspectie op testadapters, sluit andere apps, gebruik vaste CPU power plan.
- **Upload errors / TIMEOUT:** check `run.ps1 test`, board IP `192.168.2.2`, poort 5003, `file_server` actief (software build bevat `file_server_start()`), payload <= `FS_MAX_BYTES`.
- **0 UDP packets op laptop 2:** controleer IP `192.168.3.1/24`, firewall UDP 5002 inbound, bron `192.168.3.2`, bind `0.0.0.0`, en dat PL-teststream actief is.
- **Doorvoer hoog maar integrity fail:** stop test, onderzoek packet loss/corruptie; voor diode geldt: geen ACK, dus verlies zichtbaar als gaten/mismatch.

## 9. Bewijsstukken

Lever minimaal:
- `reports/speed_upload.log`
- `reports/speed_receive.log`
- netwerkadapter screenshot/`Get-NetAdapter` output (1 Gbps)
- commit hash / firmware versie (`STATUS`/`VERSION`)
- ingevulde rapporttabel
