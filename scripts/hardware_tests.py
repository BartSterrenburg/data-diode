"""Tests local PS/TCP/FPGA behavior; never claims receipt at laptop 2."""
import json
import re
import socket
import sys
import time
from pathlib import Path
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
from client import Client,check
for _ in range(40):
    try:
        c=Client('192.168.2.2');status=c.command('STATUS');c.close();break
    except (OSError,ConnectionError):time.sleep(.5)
else:raise RuntimeError('TCP server did not start')
assert 'VERSION 00020000' in status,status
results=check('192.168.2.2',5001)
c=Client('192.168.2.2')
def seq():return int(re.search(r'SEQ (\d+)',c.command('STATUS'))[1])
before=seq()
for _ in range(100):assert c.command('LED 1')=='OK LED 1'
assert (seq()-before)&0xffffffff==100
results.append('100 repeated LED 1 commands counted individually')
before=seq();c.send(b'LED 1\nLED 0\n'*1500)
accepted=rejected=0
for i in range(3000):
    response=c.line()
    if response==f'OK LED {1-i%2}':accepted+=1
    elif response=='ERR FPGA_QUEUE_NOT_READY':rejected+=1
    else:raise AssertionError(response)
assert (seq()-before)&0xffffffff==accepted
results.append(f'3000-command burst: accepted={accepted}, explicit rejection={rejected}, exact completion count')
other=Client('192.168.2.2')
try:
    try:
        other.send(b'STATUS\n');assert other.sock.recv(128)==b''
    except (ConnectionResetError,ConnectionAbortedError):pass
finally:other.close()
assert 'OK STATUS' in c.command('STATUS')
results.append('second TCP client rejected, first remains usable')
tx1=c.command('TXSTATUS');time.sleep(1.2);tx2=c.command('TXSTATUS')
assert int(re.search(r'SENT (\d+)',tx2)[1])>int(re.search(r'SENT (\d+)',tx1)[1])
results.append('local transmit counter advances without any receiver acknowledgement')
assert c.command('LED 0')=='OK LED 0'
status=c.command('STATUS');tx=c.command('TXSTATUS')
c.sock.shutdown(socket.SHUT_WR)
assert c.sock.recv(1)==b''
c.close()
print(json.dumps(dict(results=results,status=status,tx=tx,
                     scope='Local PS/TCP/FPGA only; laptop 2 receipt not tested'),indent=2,ensure_ascii=False))
