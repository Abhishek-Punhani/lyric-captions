"""Plays the part of the Chrome extension: pause, drop the link, connect again. Hidden lyrics must stay hidden."""
import json, os, socket, struct, subprocess, sys, time
HERE, bad = os.path.dirname(os.path.abspath(__file__)), 0
def check(what, ok):
    global bad
    print(("PASS " if ok else "FAIL ") + what); bad |= not ok
def connect():
    s = socket.create_connection(("127.0.0.1", 47823), 3)
    s.sendall(b"GET / HTTP/1.1\r\nHost: x\r\nOrigin: chrome-extension://ppdddeadfpmgjnomdgeblgpmemjjlink\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n")
    assert b"101" in s.recv(1000); return s
def send(s, m):
    d = json.dumps(m).encode(); s.sendall(bytes([0x81]) + (bytes([0x80 | len(d)]) if len(d) < 126 else bytes([0xFE]) + struct.pack(">H", len(d))) + bytes(4) + d)
def state(second, playing): return {"type": "state", "title": "Mangoes", "artist": "Band", "duration": 60, "second": second, "playing": playing, "at": time.time() * 1000}
shown = lambda: bool(subprocess.run([sys.executable, HERE + "/window.py", "shown"], capture_output=True, text=True).stdout.strip())
def ever(seconds, s=None, second=0):
    end, seen = time.time() + seconds, False
    while time.time() < end: seen |= shown(); s and send(s, state(second, False)); time.sleep(0.1)
    return seen

s = connect(); send(s, state(6, False)); check("a song that was already paused shows nothing", not ever(2.5, s, 6))
for i in range(6, 9): send(s, state(i, True)); time.sleep(1)
check("the lyrics show while it plays", shown())
send(s, state(9, False)); time.sleep(5); s.close(); time.sleep(0.5); s = connect(); send(s, state(9, False))
time.sleep(5.5); check("a new link does not restart the 10 seconds", not ever(1, s, 9))
for _ in range(2):
    s.close(); time.sleep(0.5); s = connect()
    check("hidden lyrics stay hidden when Chrome connects again", not ever(3, s, 9))
send(s, state(9, True)); time.sleep(1.5); check("and come back when the music does", shown())
sys.exit(bad)
