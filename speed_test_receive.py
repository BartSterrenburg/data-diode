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
    args = ap.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 * 1024 * 1024)
    sock.bind((args.bind, args.port))

    print(f"listening udp://{args.bind}:{args.port} source={args.source_ip}:{args.source_port}")
    print(f"warmup={args.warmup}s duration={args.duration}s")

    warm_end = time.perf_counter() + args.warmup
    while time.perf_counter() < warm_end:
        sock.settimeout(0.5)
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
