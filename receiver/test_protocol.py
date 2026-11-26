import struct
import unittest
from protocol import HEADER, Tracker, decode

def packet(seq=0, event=0, value=0, session=1, kind=1):
    return HEADER.pack(b'DIOD',1,kind,1,session,seq,seq*100,event)+bytes([value])

class ProtocolTests(unittest.TestCase):
    def test_invalid(self):
        for b in [b'',packet()[:-1],packet()+b'0',packet(value=2),packet(session=0),packet(kind=3),b'FAIL'+packet()[4:]]:
            with self.assertRaises(ValueError): decode(b)

    def test_gap_duplicate_old_and_stale(self):
        t=Tracker()
        t.accept(packet(1,1,1),10)
        t.accept(packet(3,3,0),11)
        t.accept(packet(3,3,0),12)
        t.accept(packet(2,2,1),13)
        self.assertEqual((t.missing,t.duplicates,t.old,t.value),(1,1,1,0))
        self.assertTrue(t.stale(15))
        self.assertFalse(t.stale(12))

    def test_restart_delayed_previous_session_and_wrap(self):
        t=Tracker()
        t.accept(packet(0xffffffff,0xffffffff,1),10)
        t.accept(packet(0,0,0),11)
        self.assertEqual((t.missing,t.value),(0,0))
        t.accept(packet(0,0,1,session=2),12)
        t.accept(packet(1,1,0,session=1),13)
        self.assertEqual((t.restarts,t.value,t.session),(1,1,2))

    def test_heartbeat_ahead_of_queue(self):
        t=Tracker()
        t.accept(packet(0,8,0,kind=2),10)
        t.accept(packet(1,7,1),11)
        self.assertEqual((t.value,t.event_sequence),(0,8))
        t.accept(packet(2,9,1),12)
        self.assertEqual(t.value,1)

if __name__=='__main__': unittest.main()
