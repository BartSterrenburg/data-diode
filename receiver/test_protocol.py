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

    def test_text(self):
        def text(seq, body, session=1):
            return HEADER.pack(b'DIOD',1,6,len(body),session,seq,0,0)+body
        for b in [text(0,b''),text(0,b'x'*1025),text(0,b'ab')[:-1],text(0,b'a',session=0)]:
            with self.assertRaises(ValueError): decode(b)
        self.assertEqual(decode(text(0,b'x'*1024)).text,b'x'*1024)
        t=Tracker()
        t.accept(packet(0,1,1),10)
        t.accept(text(0,b'een\n'),11)
        t.accept(text(0,b'een\n'),12)
        t.accept(text(3,b'vier\n'),13)
        t.accept(packet(1,2,0),14)
        self.assertEqual((t.texts,t.text_missing,t.text_old,t.last_text),(2,2,1,b'vier\n'))
        self.assertEqual((t.missing,t.duplicates,t.value),(0,0,0))
        t.accept(text(0,b'nieuw\n',session=2),15)
        self.assertEqual((t.restarts,t.texts,t.text_missing),(1,3,2))

if __name__=='__main__': unittest.main()
