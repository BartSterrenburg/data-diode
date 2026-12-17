#!/usr/bin/env python3
"""Send a file to the ARM file server on TCP 5003 and compare hashes."""
import argparse
import hashlib
import os
import socket
import struct
import sys
import zlib

HEADER = struct.Struct('!4sBBHQI32sH')
MAGIC = b'DIOF'
VERSION = 1
CHUNK_SIZE = 1400
MAX_NAME = 63


def build_header(name, data, flags):
    sha = hashlib.sha256(data).digest()
    header_len = 54 + len(name)
    return HEADER.pack(MAGIC, VERSION, flags, header_len, len(data),
                       CHUNK_SIZE, sha, len(name)), sha


def read_reply(sock):
    buf = b''
    while b'\n' not in buf:
        chunk = sock.recv(4096)
        if not chunk:
            break
        buf += chunk
    return buf.decode('ascii', 'replace').strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('path')
    parser.add_argument('--host', default='192.168.2.2')
    parser.add_argument('--port', type=int, default=5003)
    parser.add_argument('--timeout', type=float, default=10.0)
    parser.add_argument('--max-size', type=int, default=2 * 1024 * 1024)
    parser.add_argument('--uart-check', action='store_true',
                        help='send the file and compare the reported hashes')
    parser.add_argument('--uart-no-body', action='store_true',
                        help='ask the server to skip the serial body dump')
    parser.add_argument('--uart-print-limit', type=int, default=0,
                        help='reserved; the server body cap is compile-time')
    args = parser.parse_args()

    try:
        with open(args.path, 'rb') as handle:
            data = handle.read()
    except OSError as exc:
        print(f'ERROR: {exc}', file=sys.stderr)
        return 1

    if len(data) > args.max_size:
        print(f'ERROR: file is {len(data)} bytes, limit is {args.max_size}',
              file=sys.stderr)
        return 1

    name = os.path.basename(args.path).encode('utf-8')[:MAX_NAME]
    flags = 1 if args.uart_no_body else 0
    header, sha = build_header(name, data, flags)
    crc = zlib.crc32(data) & 0xFFFFFFFF

    if args.uart_print_limit:
        print('note: --uart-print-limit is a server-side compile-time cap',
              file=sys.stderr)

    try:
        sock = socket.create_connection((args.host, args.port),
                                        timeout=args.timeout)
        sock.settimeout(args.timeout)
        try:
            sock.sendall(header)
            sock.sendall(name)
            sock.sendall(data)
            text = read_reply(sock)
        finally:
            sock.close()
    except OSError as exc:
        print(f'ERROR: {exc}', file=sys.stderr)
        return 1

    print(f'local  size={len(data)} crc32={crc:08x} sha256={sha.hex()}')
    print(text if text else 'ERROR: empty reply')

    ok = (text.startswith('OK FILE') and
          f'size={len(data)}' in text and
          f'crc32={crc:08x}' in text and
          sha.hex() in text)
    print('result=' + ('MATCH' if ok else 'MISMATCH'))
    return 0 if ok else 2


if __name__ == '__main__':
    sys.exit(main())
