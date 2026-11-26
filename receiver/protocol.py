"""DIOD v1 decoding and bounded receive statistics; no networking or UI."""
from dataclasses import dataclass
import struct
import time

HEADER = struct.Struct('!4sBBHQIQI')
CLOCK_HZ = 125_000_000
MASK = 0xFFFFFFFF

@dataclass(frozen=True)
class Message:
    kind: int
    session: int
    sequence: int
    ticks: int
    event_sequence: int
    value: int

def decode(data: bytes) -> Message:
    if len(data) < HEADER.size:
        raise ValueError('te kort')
    magic, version, kind, length, session, seq, ticks, event = HEADER.unpack_from(data)
    if magic != b'DIOD' or version != 1 or kind not in (1, 2):
        raise ValueError('onbekend protocol of berichttype')
    if length != 1 or len(data) != HEADER.size + length or data[-1] not in (0, 1) or session == 0:
        raise ValueError('ongeldige lengte, sessie of waarde')
    return Message(kind, session, seq, ticks, event, data[-1])

class Tracker:
    def __init__(self):
        self.received = self.invalid = self.duplicates = self.old = self.missing = self.restarts = 0
        self.events = self.heartbeats = 0
        self.session = self.sequence = self.event_sequence = self.value = None
        self.ticks = 0
        self.last_time = self.last_wall = None
        self.retired = []  # bounded protection against delayed previous-session packets
        self.seen = set()
        self.seen_order = []

    def accept(self, data, now=None):
        msg = decode(data)
        now = time.monotonic() if now is None else now
        self.received += 1
        if msg.session != self.session:
            if msg.session in self.retired:
                self.old += 1
                return msg, False
            if self.session is not None:
                self.retired.append(self.session)
                self.retired = self.retired[-16:]
                self.restarts += 1
            self.session = msg.session
            self.sequence = self.event_sequence = None
            self.seen.clear()
            self.seen_order.clear()
        if msg.sequence in self.seen:
            self.duplicates += 1
            return msg, False
        self.seen.add(msg.sequence)
        self.seen_order.append(msg.sequence)
        if len(self.seen_order) > 4096:
            self.seen.discard(self.seen_order.pop(0))
        if self.sequence is not None:
            distance = (msg.sequence - self.sequence) & MASK
            if distance >= 0x80000000:
                self.old += 1
                return msg, False
            self.missing += max(0, distance - 1)
        self.sequence = msg.sequence
        self.ticks = msg.ticks
        self.events += msg.kind == 1
        self.heartbeats += msg.kind == 2
        # A priority heartbeat can describe state newer than a queued event.
        if self.event_sequence is None or ((msg.event_sequence - self.event_sequence) & MASK) < 0x80000000:
            self.event_sequence, self.value = msg.event_sequence, msg.value
        self.last_time, self.last_wall = now, time.time()
        return msg, True

    def stale(self, now=None, threshold=3.0):
        now = time.monotonic() if now is None else now
        return self.last_time is None or now - self.last_time > threshold
