"""Windows/Python standard-library receiver. Never sends application packets."""
import argparse
import datetime
import json
import socket
import time
from protocol import Tracker, CLOCK_HZ

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--bind', default='0.0.0.0', help='wildcard required for subnet broadcast on Windows')
    parser.add_argument('--port', type=int, default=5002)
    parser.add_argument('--source', default='192.168.3.2')
    parser.add_argument('--console', action='store_true')
    parser.add_argument('--log', help='JSONL output file')
    parser.add_argument('--duration', type=float, default=0, help='stop after N seconds, 0 = unlimited')
    args = parser.parse_args()
    tracker = Tracker()
    log = open(args.log, 'a', encoding='utf-8') if args.log else None
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    # A second receiver must not silently share the same port on Windows.
    if hasattr(socket, 'SO_EXCLUSIVEADDRUSE'):
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1024 * 1024)
    sock.bind((args.bind, args.port))
    sock.setblocking(False)
    start = time.monotonic()
    print(f'Luistert op UDP {args.bind}:{args.port}, bron {args.source}. Geen retourberichten.', flush=True)

    def poll():
        # Limit work per tick so flood traffic cannot freeze the display.
        for _ in range(500):
            try:
                data, peer = sock.recvfrom(65535)
            except BlockingIOError:
                break
            if peer != (args.source, args.port):
                tracker.invalid += 1
                continue
            try:
                msg, fresh = tracker.accept(data)
            except ValueError:
                tracker.invalid += 1
                continue
            fields = dict(msg.__dict__, text=msg.text.decode('utf-8', 'replace'))
            record = dict(time=datetime.datetime.now().isoformat(timespec='milliseconds'),
                          **fields, accepted=fresh)
            if log:
                log.write(json.dumps(record) + '\n')
            if args.console:
                print(json.dumps(record), flush=True)
        if log:
            log.flush()

    def summary():
        last = datetime.datetime.fromtimestamp(tracker.last_wall).strftime('%H:%M:%S') if tracker.last_wall else '-'
        return (f'Waarde: {tracker.value if tracker.value is not None else "-"}    Volgnummer: {tracker.sequence}\n'
                f'Laatste ontvangst: {last}    Uptime board: {tracker.ticks / CLOCK_HZ:.1f} s\n'
                f'Ontvangen: {tracker.received}    Events: {tracker.events}    Status: {tracker.heartbeats}\n'
                f'Gaten: {tracker.missing}    Duplicaten: {tracker.duplicates}    Oud: {tracker.old}\n'
                f'Ongeldig/verkeerde bron: {tracker.invalid}    Herstarts: {tracker.restarts}\n'
                f'Tekst: {tracker.texts}    Gaten: {tracker.text_missing}    Oud/dubbel: {tracker.text_old}\n'
                f'Laatste tekst: {tracker.last_text.decode("utf-8", "replace").rstrip() if tracker.last_text else "-"}')

    try:
        if args.console:
            previous_stale = None
            while not args.duration or time.monotonic() - start < args.duration:
                poll()
                stale = tracker.stale()
                if stale != previous_stale:
                    print('VEROUDERD / GEEN DATA' if stale else 'ACTUEEL', flush=True)
                    previous_stale = stale
                time.sleep(.02)
            print(summary())
        else:
            import tkinter as tk
            root = tk.Tk()
            root.title('Data-diode — UDP-ontvanger')
            root.geometry('620x360')
            root.configure(bg='#101827')
            tk.Label(root, text='DATA-DIODE', font=('Segoe UI', 16, 'bold'), bg='#101827', fg='white').pack(pady=12)
            indicator = tk.Label(root, text='WACHT OP DATA', font=('Segoe UI', 30, 'bold'), bg='#101827', fg='#a5adba')
            indicator.pack(pady=12)
            details = tk.Label(root, text='', font=('Segoe UI', 11), justify='left', bg='#101827', fg='#dae1ec')
            details.pack(pady=8)
            tk.Label(root, text='Alleen ontvangst • Gaten zijn indicaties, geen bewezen permanent pakketverlies',
                     bg='#101827', fg='#a5adba', font=('Segoe UI', 9)).pack(side='bottom', pady=10)
            def refresh():
                poll()
                stale = tracker.stale()
                indicator.config(text='GEEN ACTUELE DATA' if stale else ('AAN — 1' if tracker.value else 'UIT — 0'),
                                 fg='#f6b94b' if stale else ('#44d99b' if tracker.value else '#a5adba'))
                details.config(text=summary())
                if args.duration and time.monotonic() - start >= args.duration:
                    root.destroy()
                else:
                    root.after(50, refresh)
            refresh()
            root.mainloop()
    except KeyboardInterrupt:
        print('\nGestopt.\n' + summary())
    finally:
        sock.close()
        if log:
            log.close()

if __name__ == '__main__':
    main()
