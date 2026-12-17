"""Send text lines through the diode over TCP 5004. Each line is one message."""
import argparse
import socket
import sys


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--host', default='192.168.2.2')
    parser.add_argument('--port', type=int, default=5004)
    parser.add_argument('text', nargs='*', help='one message per argument; without arguments lines come from stdin')
    args = parser.parse_args()
    lines = args.text or (line.rstrip('\n') for line in sys.stdin)
    with socket.create_connection((args.host, args.port), timeout=5) as sock:
        for line in lines:
            sock.sendall(line.encode('utf-8') + b'\n')


if __name__ == '__main__':
    main()
