"""Loopback integration test, separate from the receive-only application."""
from pathlib import Path
import json
import socket
import subprocess
import sys
import time
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'receiver'))
from protocol import HEADER
log=root/'reports/receiver_loopback.jsonl'
if log.exists(): log.unlink()
port=55002
with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sender:
    sender.bind(('127.0.0.2',port))
    command=[sys.executable,str(root/'receiver/receiver.py'),'--console','--bind','127.0.0.1',
             '--source','127.0.0.2','--port',str(port),'--duration','2','--log',str(log)]
    process=subprocess.Popen(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,
                             encoding='utf-8',creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    try:
        time.sleep(.5)
        for session,seq,event,value in [(1,0,1,1),(1,1,2,0),(1,1,2,0),(2,0,1,1)]:
            data=HEADER.pack(b'DIOD',1,1,1,session,seq,100,event)+bytes([value])
            sender.sendto(data,('127.0.0.1',port))
        sender.sendto(b'invalid',('127.0.0.1',port))
        sender.settimeout(.3)
        try:
            sender.recvfrom(4096)
        except socket.timeout:
            pass
        else:
            raise AssertionError('receiver unexpectedly replied')
        output,_=process.communicate(timeout=5)
        assert process.returncode==0,output
        entries=[json.loads(s) for s in log.read_text().splitlines()]
        assert len(entries)==4 and sum(e['accepted'] for e in entries)==3,entries
        assert 'Ongeldig/verkeerde bron: 1' in output and 'Herstarts: 1' in output,output
        (root/'reports/receiver_socket.log').write_text(output+'\nSOCKET_TEST_PASS\n',encoding='utf-8')
        print('SOCKET_TEST_PASS: Windows UDP receive, duplicate, restart, invalid payload, no reply')
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=5)
