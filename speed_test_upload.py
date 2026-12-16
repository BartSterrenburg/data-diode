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
