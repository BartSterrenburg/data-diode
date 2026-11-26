"""Explicit test tool only. The normal receiver never transmits."""
import socket
import time

def main():
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
        sock.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
        sock.bind(('192.168.3.1',0))
        for i in range(1000):
            sock.sendto(b'LED 1\nLED 0\nRETURN_TEST'+i.to_bytes(4,'big'),('192.168.3.255',5002))
            time.sleep(.005)
    print('1000 UDP-pakketten aangeboden. Controleer op laptop 1: LED en SEQ onveranderd, TCP bruikbaar.')

if __name__=='__main__':main()
