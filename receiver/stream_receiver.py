"""Write the payload of the diode's stream datagrams to stdout, for a player. Never sends."""
import argparse
import socket
import sys
from protocol import decode, MASK, TEXT


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--bind', default='0.0.0.0')
    parser.add_argument('--port', type=int, default=5002)
    parser.add_argument('--source', default='192.168.3.2')
    args = parser.parse_args()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 * 1024 * 1024)
    sock.bind((args.bind, args.port))
    out = sys.stdout.buffer
    session = last = None
    blocks = missing = 0
    try:
        while True:
            data, peer = sock.recvfrom(65535)
            if peer != (args.source, args.port):
                continue
            try:
                msg = decode(data)
            except ValueError:
                continue
            if msg.kind != TEXT:
                continue
            if msg.session != session:
                session, last = msg.session, None
            if last is not None:
                distance = (msg.sequence - last) & MASK
                if distance == 0 or distance >= 0x80000000:
                    continue
                missing += distance - 1
            last = msg.sequence
            blocks += 1
            out.write(msg.text)
            out.flush()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
    print(f'Blokken: {blocks}    Gaten: {missing}', file=sys.stderr)


if __name__ == '__main__':
    main()
