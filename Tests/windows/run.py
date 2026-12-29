"""Installs Lyric Captions on Windows the way a user does, then drives the real app: a pretend Chrome link, real keys,
a real pointer, the settings window, and Windows' media controls. Only for a test machine: it installs into this account."""
import base64, ctypes as C, functools, glob, http.client, http.server, json, os, re, shutil, socket, struct, subprocess, sys, threading, time, traceback, zlib
from ctypes import wintypes as W
REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")); OUT = os.path.join(REPO, "dist", "windows-test"); os.makedirs(OUT, exist_ok=True)
APP = os.path.expandvars(r"%LOCALAPPDATA%\Programs\Lyric Captions"); PY, MAIN = APP + r"\runtime\python.exe", APP + r"\app.pyw"
CONFIG = os.path.expandvars(r"%APPDATA%\lyric-captions\config.json"); OWN = os.path.expandvars(r"%LOCALAPPDATA%\lyric-captions\lyrics"); LINK = os.path.expandvars(r"%APPDATA%\Microsoft\Windows\Start Menu\Programs\Lyric Captions.lnk")
user = C.WinDLL("user32"); user.FindWindowW.restype = W.HWND; user.FindWindowW.argtypes = [W.LPCWSTR, W.LPCWSTR]; user.WindowFromPoint.restype = W.HWND; user.WindowFromPoint.argtypes = [W.POINT]
user.IsWindowVisible.argtypes = [W.HWND]; user.GetWindowRect.argtypes = [W.HWND, C.c_void_p]; user.GetWindowLongW.argtypes = [W.HWND, C.c_int]; user.SetProcessDpiAwarenessContext.argtypes = [C.c_void_p]; user.SetProcessDpiAwarenessContext(C.c_void_p(-4))
bad = 0
def check(what, ok, more=""):
    global bad
    print(("PASS " if ok else "FAIL ") + what + ("" if ok else f": {more}"), flush=True); bad |= not ok
def wait(ok, most=6.0):
    end = time.time() + most
    while time.time() < end:
        if ok(): return True
        time.sleep(0.05)
    return bool(ok())
env = {**os.environ, "CAPTIONS_LRCLIB": "http://127.0.0.1:8081", "CAPTIONS_OLLAMA_PORT": "8082", "LYRIC_CAPTIONS_URL": "http://127.0.0.1:8090", "LYRIC_CAPTIONS_NO_START": "1", "CAPTIONS_PLAYER": "powershell", "PYTHONIOENCODING": "utf-8"}
def app(*a): r = subprocess.run([PY, MAIN, *a], capture_output=True, text=True, encoding="utf-8", env=env, timeout=40); return r.returncode, (r.stdout + r.stderr).strip()
def saved(): return json.load(open(CONFIG, encoding="utf-8"))
def install(**more): return subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", f"Get-Content -Raw '{REPO}\\install.ps1' | iex"], env={**env, **more}, capture_output=True, text=True, timeout=120)
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
def serve(port, folder): s = http.server.ThreadingHTTPServer(("127.0.0.1", port), functools.partial(Quiet, directory=folder)); threading.Thread(target=s.serve_forever, daemon=True).start()
def start(**more): return subprocess.Popen([APP + r"\runtime\python.exe", MAIN, "run"], env={**env, **more}, stdout=open(OUT + r"\app.log", "a"), stderr=subprocess.STDOUT)

def window(name="Lyric Captions"):
    h = user.FindWindowW("LyricCaptions", name)
    if not h or not user.IsWindowVisible(h): return None
    r = W.RECT(); user.GetWindowRect(h, C.byref(r)); return h, r.left, r.top, r.right - r.left, r.bottom - r.top
buttons = lambda: window("Lyric Captions buttons")
def keys(*codes):
    for c in codes: user.keybd_event(c, 0, 0, 0)
    for c in reversed(codes): user.keybd_event(c, 0, 2, 0)
def click(x, y): user.SetCursorPos(int(x), int(y)); time.sleep(0.1); user.mouse_event(2, 0, 0, 0, 0); user.mouse_event(4, 0, 0, 0, 0)

class Chrome:
    """Plays the part of the extension."""
    def __init__(self):
        s = self.s = socket.create_connection(("127.0.0.1", 47823), 3); self.pressed, self.now = [], None
        s.sendall(b"GET / HTTP/1.1\r\nHost: x\r\nOrigin: chrome-extension://ppdddeadfpmgjnomdgeblgpmemjjlink\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n")
        assert b"101" in s.recv(1000); s.settimeout(None)
        threading.Thread(target=self.read, daemon=True).start(); threading.Thread(target=self.tick, daemon=True).start()
    def read(self):
        try:
            while True:
                h = self.s.recv(2)
                if len(h) < 2: return
                d = json.loads(self.s.recv(h[1] & 127)); self.pressed.append(d.get("press"))
        except (OSError, ValueError): pass
    def play(self, title, second, playing=True): self.now = [title, second, playing, time.time()]; self.send()
    def send(self):
        title, second, playing, since = self.now; n = int(second + (time.time() - since if playing else 0))
        d = json.dumps({"type": "state", "title": title, "artist": "Band", "duration": 215, "second": n, "playing": playing, "at": time.time() * 1000}).encode()
        self.s.sendall(bytes([0x81]) + (bytes([0x80 | len(d)]) if len(d) < 126 else bytes([0xFE]) + struct.pack(">H", len(d))) + bytes(4) + d)
    def tick(self):
        try:
            while True:
                time.sleep(0.25)
                if self.now: self.send()
        except OSError: pass

def screenshot(name):
    own = glob.glob(OUT + r"\1*.png")
    if own: shutil.copyfile(max(own, key=os.path.getmtime), f"{OUT}\\app-{name}.png")
    subprocess.run(["powershell", "-NoProfile", "-Command", "Add-Type -A System.Windows.Forms,System.Drawing; Add-Type '[System.Runtime.InteropServices.DllImport(\"user32.dll\")] public static extern bool SetProcessDPIAware();' -Name D -Namespace N; [N.D]::SetProcessDPIAware(); $b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object Drawing.Bitmap $b.Width,$b.Height,([Drawing.Imaging.PixelFormat]::Format24bppRgb); $g=[Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0,0,0,0,$i.Size); $i.Save('%s\\%s.png')" % (OUT, name)], capture_output=True, timeout=40)

def installer():
    serve(8090, os.path.join(REPO, "dist", "release"))
    r = install(); check("installs", r.returncode == 0 and "Installed" in r.stdout, r.stdout + r.stderr)
    check("makes a Start menu entry", os.path.isfile(LINK)); check("puts the extension in place", len(os.listdir(os.path.expanduser("~/lyric-captions-extension"))) == 3)
    broken = os.path.join(OUT, "broken"); os.makedirs(broken, exist_ok=True); open(broken + r"\lyric-captions-windows.zip", "w").write("x"); open(broken + r"\SHA256SUMS", "w").write("0" * 64 + "  lyric-captions-windows.zip\n")
    serve(8091, broken); r = install(LYRIC_CAPTIONS_URL="http://127.0.0.1:8091"); check("refuses a damaged download and keeps the app", "damaged" in r.stdout + r.stderr and os.path.isfile(MAIN), r.stdout + r.stderr)
    code, out = app("help"); check("the bundled Python runs the app", "Lyric Captions 0." in out, out)

def drive():
    os.makedirs(OWN, exist_ok=True)
    open(OWN + r"\Band - Mangoes.lrc", "w", encoding="utf-8").write("".join(f"[00:{t:02}.00]{l}\n" for t, l in ((1, "आज सुबह मैं बाज़ार गया"), (6, "और दो किलो आम लाया"), (12, "phir hum sab ne milkar khaya"), (55, "bas"))))
    open(OWN + r"\Band - Long.lrc", "w", encoding="utf-8").write("[00:01.00]" + "wonderful " * 40 + "\n[00:50.00]end\n")
    user.SetCursorPos(5, 400); p = start(CAPTIONS_TEST_FRAMES=OUT); check("starts", wait(lambda: app("status")[0] == 0, 15), app("status"))
    c = Chrome(); c.play("Mangoes", 1); check("finds the lyrics", wait(lambda: "lyrics found" in app("status")[1]), app("status"))
    check("shows them", wait(window), window()); w = window(); sw, sh = user.GetSystemMetrics(0), user.GetSystemMetrics(1)
    if w:
        style = user.GetWindowLongW(w[0], -20); check("on top, click-through, never takes the keyboard", style & 0x8 and style & 0x20 and style & 0x8000000 and w[1] == 0 and w[3] == sw, (hex(style), w))
        r = W.RECT(); user.SystemParametersInfoW(0x30, 0, C.byref(r), 0); check("above the taskbar", w[2] + w[4] <= r.bottom, (w, r.bottom, sh))
        check("and clicks reach the window below", user.WindowFromPoint(W.POINT(sw // 2, w[2] + w[4] // 2)) != w[0])
        time.sleep(0.4); screenshot("line")
        user.SetCursorPos(sw // 2, w[2] + w[4] // 2); check("pointing at the words shows the buttons", wait(buttons)); b = buttons()
        screenshot("buttons")
        for third, name in ((1, "playpause"), (2, "next"), (0, "previous")) if b else (): n = len(c.pressed); click(b[1] + b[3] * (third + 0.5) / 3, b[2] + b[4] / 2); check(f"the {name} button works", wait(lambda: name in c.pressed[n:]), c.pressed)
        user.SetCursorPos(5, 400); check("the buttons go away", wait(lambda: not buttons(), 3))
    n = len(c.pressed); keys(0x11, 0x12, 0x4E); check("Ctrl+Alt+N is next", wait(lambda: "next" in c.pressed[n:]), c.pressed)
    keys(0x11, 0x12, 0x4C); check("Ctrl+Alt+L hides the lyrics", wait(lambda: not window())); keys(0x11, 0x12, 0x4C); check("and shows them again", wait(window))
    app("set", "island", "on"); wait(lambda: (window() or (0, 9, 9))[1] > 0); w = window(); check("the island hangs from the top, in the middle", w and w[2] == 0 and abs(w[1] * 2 + w[3] - sw) <= 2, w); time.sleep(0.3); screenshot("island")
    user.SetCursorPos(sw // 2, 8); time.sleep(1); screenshot("island-hover"); a = C.c_ubyte(); check("pointing at it shows the buttons below", bool(buttons()) and buttons()[2] > 8)
    app("set", "island_buttons", "off"); check("which can be switched off", wait(lambda: not buttons(), 3)); user.SetCursorPos(5, 400); app("set", "island", "off")
    c.play("Long", 2); wait(lambda: "lyrics found" in app("status")[1]); time.sleep(0.6); screenshot("long")
    c.play("Mangoes", 13, False); time.sleep(12); check("goes away 10 seconds after a pause", not window()); c.s.close(); time.sleep(0.5); c = Chrome(); c.play("Mangoes", 13, False); time.sleep(2.5); check("and stays away when Chrome connects again", not window())
    c.play("Mangoes", 13); check("comes back with the music", wait(window))
    settings(c); c.s.close(); media()
    app("quit"); check("quits", wait(lambda: p.poll() is not None, 8), p.poll())

def png(w, h, at):
    part = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d)); rows = b"".join(b"\0" + b"".join(bytes(at(x, y)) for x in range(w)) for y in range(h))
    return b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(rows)) + part(b"IEND", b"")

def settings(c):
    opened = OUT + r"\opened.txt"; fake = OUT + r"\browser.cmd"; open(fake, "w").write(f'@echo %1 %2>>"{opened}"\n'); env["CAPTIONS_BROWSER"] = fake
    code, out = app("open"); check("opens the settings window", wait(lambda: os.path.isfile(opened)), out); time.sleep(0.5)
    host, once = re.findall(r"http://([\d.:]+)/#([\w-]+)", open(opened).read())[-1]
    def ask(path, body=None, key="", **h): k = http.client.HTTPConnection(host, timeout=20); k.request("GET" if body is None else "POST", path, body, {"X-Key": key, **{a.replace("_", "-"): b for a, b in h.items()}}); r = k.getresponse(); return r.status, r.read()
    key = ask("/start", "", once)[1].decode(); check("which needs its key", ask("/state")[0] == 403 and ask("/state", key=key)[0] == 200)
    fonts = json.loads(ask("/fonts", key=key)[1]); check("lists the fonts", "Segoe UI" in fonts and "Arial" in fonts, fonts[:9])
    status, r = ask("/picture", png(400, 400, lambda x, y: (x * 255 // 399, y * 255 // 399, 40)), key, X_Name="p.png"); check("takes a picture", status == 200, r)
    check("and gives it back", ask("/picture", key=key)[1][:4] == b"\x89PNG"); check("explains a file that is no picture", ask("/picture", b"nothing", key, X_Name="x.png")[0] == 400)
    font = open(r"C:\Windows\Fonts\arial.ttf", "rb").read(); new = "Qrial"
    font = font.replace("Arial".encode("utf-16-be"), new.encode("utf-16-be")).replace(b"Arial", new.encode())
    status, r = ask("/font", font, key, X_Name="mine.ttf"); check("adds a font file", status == 200 and saved()["font"].startswith(new), r)
    check("explains a file that is no font", ask("/font", b"nothing", key, X_Name="x.ttf")[0] == 400)
    ask("/set", json.dumps({"border": 4, "border_colour": "#0000FF", "corners": 0, "translate": False, "y": 0.5}), key); time.sleep(1.2); c.play("Mangoes", 13); time.sleep(1); screenshot("panel")
    f = max(glob.glob(OUT + r"\1*.png"), key=os.path.getmtime); w, h, at = read_png(f); xs = [x for x in range(w) if at(x, h // 2)[3]]; ys = [y for y in range(h) if at(xs[0], y)[3]]; x0, x1, y0, y1 = xs[0], xs[-1] + 1, ys[0], ys[-1] + 1; my = y0 + 8; blue = (0, 0, 255, 255)
    check("the border is exactly 4 pixels on every side", all(at(q, my) == blue for i in range(4) for q in (x0 + i, x1 - 1 - i)) and all(at(x0 + 60, q) == blue for i in range(4) for q in (y0 + i, y1 - 1 - i)) and blue not in (at(x0 + 4, my), at(x1 - 5, my), at(x0 + 60, y0 + 4), at(x0 + 60, y1 - 5)), [at(x0 + i, my) for i in range(6)])
    check("the picture reaches the border on both sides", at(x0 + 4, my)[0] < 8 and at(x1 - 5, my)[0] > 247, (at(x0 + 4, my), at(x1 - 5, my)))
    ask("/reset", "", key); check("reset takes the picture away", saved()["background_picture"] == "" and saved()["font"] == "Sans")
    code, out = app(); check("a second start opens the settings instead", code == 0 and wait(lambda: len(open(opened).read().split("--app")) >= 3), out)

def listed():
    """Whether Windows has a current player (1 or 0), asked without our code."""
    code = r"""Add-Type -AssemblyName System.Runtime.WindowsRuntime
$t=[Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager,Windows.Media.Control,ContentType=WindowsRuntime]
$m=[System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
$k=$m.MakeGenericMethod($t).Invoke($null,@($t::RequestAsync())); if (-not $k.Wait(8000) -or -not $k.Result) { throw 'no answer' }; if ($k.Result.GetCurrentSession()) { 'count 1' } else { 'count 0' }"""
    r = subprocess.run(["powershell", "-NoProfile", "-Command", code], capture_output=True, text=True, timeout=40); m = re.search(r"count (\d+)", r.stdout)
    print("     Windows answers:", m[1] if m else r.stdout + r.stderr, flush=True); return m and m[1]

def players():
    code = "import sys,importlib.machinery as m,importlib.util as u;s=u.spec_from_loader('a',m.SourceFileLoader('a',sys.argv[1]));a=u.module_from_spec(s);s.loader.exec_module(a);p=a.Spotify();p.WANT='?';p.session();l=p.get(p.manager,7);n=p.get(l,7,a.c_uint32).value;print('players:',[p.string(p.get(l,6,a.c_void_p,i),6) for i in range(n)])"
    r = subprocess.run([PY, "-c", code, MAIN], capture_output=True, text=True, timeout=20); return (r.stdout + r.stderr)[-600:]

def media():
    """A pretend player in Windows' media controls."""
    script = r'''
$null=[Windows.Media.Playback.MediaPlayer,Windows.Media.Playback,ContentType=WindowsRuntime]; $p=New-Object Windows.Media.Playback.MediaPlayer; $p.CommandManager.IsEnabled=$false; $c=$p.SystemMediaTransportControls
$c.IsEnabled=$true; $c.IsPlayEnabled=$true; $c.IsPauseEnabled=$true; $c.IsNextEnabled=$true; $c.IsPreviousEnabled=$true
$u=$c.DisplayUpdater; $u.Type='Music'; $u.MusicProperties.Title='Mangoes'; $u.MusicProperties.Artist='Band'; $u.Update(); $c.PlaybackStatus='Playing'
$null=[Windows.Media.SystemMediaTransportControlsTimelineProperties,Windows.Media,ContentType=WindowsRuntime]; $t=New-Object Windows.Media.SystemMediaTransportControlsTimelineProperties; $t.EndTime=[TimeSpan]::FromSeconds(215); $t.Position=[TimeSpan]::FromSeconds(12); $c.UpdateTimelineProperties($t)
Write-Output 'ready'; Start-Sleep 25'''
    p = subprocess.Popen(["powershell", "-NoProfile", "-Command", script], stdout=open(OUT + r"\media.log", "w"), stderr=subprocess.STDOUT)
    try:
        ok = wait(lambda: "Mangoes" in app("status")[1], 14)
        there = listed()
        if ok: check("and so does Windows, asked without our code", there == "1", there)
        if not ok and there == "0": print("SKIP Windows itself lists no player here, so there is none to follow", flush=True); return
        check("follows a player in Windows' media controls", ok, app("status")[1] + " | " + open(OUT + r"\media.log").read()[-900:] + " | " + (("") if ok else players()))
        if ok: check("at the right moment", wait(window, 5), window()); screenshot("media")
    finally: p.kill()
    check("and lets go when it closes", wait(lambda: "Waiting" in app("status")[1], 8), app("status"))

def read_png(path):
    d, i, data = open(path, "rb").read(), 8, b""
    while i < len(d):
        n, k = struct.unpack(">I4s", d[i:i + 8]); body = d[i + 8:i + 8 + n]; i += n + 12
        if k == b"IHDR": w, h, _, kind = struct.unpack(">IIBB", body[:10])
        if k == b"IDAT": data += body
    c = {2: 3, 6: 4}[kind]; raw, n, old, out = zlib.decompress(data), w * c, bytearray(w * c), []
    for y in range(h):
        f, line = raw[y * (n + 1)], bytearray(raw[y * (n + 1) + 1:(y + 1) * (n + 1)])
        for x in range(n):
            a, b, e = line[x - c] if x >= c else 0, old[x], old[x - c] if x >= c else 0
            p = a + b - e; pa, pb, pc = abs(p - a), abs(p - b), abs(p - e); line[x] = (line[x] + (0, a, b, (a + b) // 2, a if pa <= pb and pa <= pc else b if pb <= pc else e)[f]) & 255
        out.append(line); old = line
    return w, h, lambda x, y: (*out[y][x * c:x * c + c], *([255] if c == 3 else []))

fakes = subprocess.Popen([sys.executable, os.path.join(REPO, "Tests", "linux", "services.py"), "400"])
try:
    installer(); drive()
    r = install(LYRIC_CAPTIONS_UNINSTALL="1"); check("uninstalls", r.returncode == 0 and not os.path.exists(APP) and not os.path.exists(LINK) and not os.path.exists(os.path.expanduser("~/lyric-captions-extension")), r.stdout + r.stderr); check("and keeps your lyrics", len(os.listdir(OWN)) == 2)
except Exception: traceback.print_exc(); bad = 1; screenshot("failed")
finally:
    fakes.kill()
    print("--- app said\n" + (open(OUT + r"\app.log").read()[-6000:] if os.path.isfile(OUT + r"\app.log") else ""))
    for f in glob.glob(OUT + r"\1*.png"): os.unlink(f)
sys.exit(bad)
