"""Independent Python/zlib reference checks of actual VHDL simulation output."""
from pathlib import Path
import struct
import sys
import zlib
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'receiver'))
from protocol import decode
root = Path(__file__).resolve().parents[1]
sim = root / 'build/sim/sim_diode.sim/sim_1/behav/xsim'

def checksum(b):
    if len(b) % 2:
        b += b'\0'
    s = sum(struct.unpack('!' + 'H' * (len(b)//2), b))
    while s >> 16:
        s = (s & 65535) + (s >> 16)
    return (~s) & 65535

def frames(name):
    result = []
    for line in (sim / name).read_text().splitlines():
        raw = bytes.fromhex(line)
        assert raw[:8] == b'\x55' * 7 + b'\xd5', 'preamble/SFD'
        f = raw[8:]
        assert len(f) >= 64, 'minimum frame size'
        assert zlib.crc32(f[:-4]) == int.from_bytes(f[-4:], 'little'), 'FCS'
        assert f[:6] == b'\xff' * 6 and f[6:12] == bytes.fromhex('025a37030002')
        assert f[12:14] == b'\x08\x00'
        ip = f[14:34]
        assert checksum(ip) == 0, 'IPv4 checksum'
        assert ip[0] == 0x45 and ip[6:8] == b'\x40\x00' and ip[9] == 17
        assert ip[12:] == bytes([192,168,3,2,192,168,3,255])
        total = int.from_bytes(ip[2:4], 'big')
        udp = f[34:14+total]
        src,dst,length,c = struct.unpack('!HHHH',udp[:8])
        assert (src,dst,length) == (5002,5002,len(udp)) and c != 0
        assert checksum(ip[12:20] + b'\0\x11' + struct.pack('!H',length) + udp) == 0, 'UDP checksum'
        assert total == len(udp)+20
        assert f[14+total:-4] == b'\0'*max(0,60-(14+total)), 'padding'
        result.append(udp[8:])
    return result

payloads = frames('udp_frames.hex')
assert [len(p) for p in payloads] == [1,33,1472,2,17]
for p in payloads:
    assert p == bytes(i % 256 for i in range(len(p)))
source = [decode(bytes.fromhex(l)) for l in (sim/'source_messages.hex').read_text().splitlines()]
events = [m for m in source if m.kind == 1]
assert [(m.value,m.event_sequence) for m in events] == [(1,1),(1,2),(0,3)]
assert all(m.value == 0 and m.event_sequence == 3 for m in source if m.kind==2)
assert [m.sequence for m in source] == list(range(len(source)))
wire = [decode(p) for p in frames('rgmii_frames.hex')]
events = [m for m in wire if m.kind==1]
assert [(m.value,m.event_sequence) for m in events] == [(1,1),(0,2)] + [(i%2,i+2) for i in range(1,21)]
assert any(m.kind==2 for m in wire)
assert all(m.session == 0x100003039 for m in wire)
assert [m.sequence for m in wire] == list(range(len(wire)))
print(f'FRAME_CHECK_PASS: 5 general UDP frames, {len(source)} source messages, {len(wire)} complete RGMII frames; checksums, padding, events, heartbeat and ordering')

mdio=[int(l,16) for l in (sim/'mdio_writes.hex').read_text().splitlines()]
expected=[(31,0),(4,1),(9,0x200),(13,7),(14,0x3c),(13,0x4007),(14,0),(0,0x1200)]
assert len(mdio)==len(expected)
for frame,(reg,value) in zip(mdio,expected):
    assert frame>>32 == 0xffffffff
    assert (frame>>28)&15 == 5  # start 01, op 01 = WRITE (never READ)
    assert (frame>>23)&31 == 1 and (frame>>18)&31 == reg
    assert (frame>>16)&3 == 2 and frame&65535 == value
print('MDIO_CHECK_PASS: eight write-only PHY configuration frames')
