"""Moves a real pointer onto the lyrics, presses the buttons that appear, and moves away again."""
import ctypes as C, sys, time
LOG, LABEL = sys.argv[1:3]; bad = 0
def check(what, ok, more=""):
    global bad
    print(("PASS " if ok else "FAIL ") + f"{LABEL}: {what}" + ("" if ok else f" ({more})")); bad |= not ok
U, I = C.c_ulong, C.c_int
x, t = C.CDLL("libX11.so.6"), C.CDLL("libXtst.so.6"); x.XOpenDisplay.restype = C.c_void_p; x.XDefaultRootWindow.restype = U
d = C.c_void_p(x.XOpenDisplay(None)); root = U(x.XDefaultRootWindow(d))
def find(want):
    a, b, kids, n = U(), U(), C.POINTER(U)(), C.c_uint(); x.XQueryTree(d, root, C.byref(a), C.byref(b), C.byref(kids), C.byref(n))
    for i in range(n.value):
        name = C.c_char_p(); x.XFetchName(d, U(kids[i]), C.byref(name))
        if name.value == want:
            info = (I * 64)(); x.XGetWindowAttributes(d, U(kids[i]), info)
            return (kids[i], *info[:4]) if info[23] == 2 else None
def move(px, py): t.XTestFakeMotionEvent(d, -1, int(px), int(py), U(0)); x.XSync(d, 0)
def click():
    for down in (1, 0): t.XTestFakeButtonEvent(d, 1, down, U(0)); x.XSync(d, 0); time.sleep(0.05)
def under():
    a, w, v, m = U(), U(), [I() for _ in range(4)], C.c_uint(); x.XQueryPointer(d, root, C.byref(a), C.byref(w), *map(C.byref, v), C.byref(m)); return w.value
buttons = lambda: find(b"Lyric Captions buttons")
def wait(ok, most=3.0):
    end = time.time() + most
    while time.time() < end:
        if ok(): return True
        time.sleep(0.02)
    return False
log = lambda: open(LOG).read().split()

move(3, 600); wait(lambda: not buttons(), 3); check("no buttons at first", not buttons())
line = None
def on_line():
    global line
    line = find(b"Lyric Captions")
    if line: move(line[1] + line[3] // 2 + 3 * (int(time.time() * 20) % 2), line[2] + line[4] // 2)
    return line and buttons()
check("pointing at the lyrics shows the buttons", wait(on_line, 15), line)
x.XGetImage.restype = C.c_void_p; x.XGetPixel.restype = U; x.XGetPixel.argtypes = [C.c_void_p, I, I]
def solid():  # How solid the top of the island is, 0 to 255.
    w = find(b"Lyric Captions"); return x.XGetPixel(x.XGetImage(d, U(w[0]), w[3] // 2, 1, 1, 1, U(0xFFFFFFFF), 2), 0, 0) >> 24 if w else -1
if LABEL == "the island": time.sleep(0.4); check("it is see-through under the pointer", 20 <= solid() <= 45, solid())
time.sleep(0.1); passed = [under() != line[0] for _ in range(60) if not time.sleep(0.02)]
check("clicks on the words still go through", sum(passed) >= 0.85 * len(passed), f"{sum(passed)} of {len(passed)}")
b = buttons()
if b:
    check("they are on the screen and beside the words", b[1] >= 0 and b[2] >= 0 and b[1] + b[3] <= x.XDisplayWidth(d, 0) and b[2] + b[4] <= x.XDisplayHeight(d, 0), b)
    # Next and Previous at once after each other: the buttons must not vanish while a song loads.
    for third, name in ((1, "PlayPause"), (1, "PlayPause"), (2, "Next"), (0, "Previous")):
        before = log().count(name); move(b[1] + b[3] * (third + 0.5) / 3, b[2] + b[4] / 2); time.sleep(0.1); click()
        check(f"the {('left', 'middle', 'right')[third]} button is {name}", wait(lambda: log().count(name) == before + 1), log())
        time.sleep(0.4)
move(3, 600); check("they go away again", wait(lambda: not buttons(), 3))
if LABEL == "the island": check("and it is solid again", wait(lambda: solid() == 255, 6), solid())
sys.exit(bad)
