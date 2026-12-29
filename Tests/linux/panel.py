"""Adds a font and pictures with the real commands, lets the real app draw, and checks the pixels."""
import glob, importlib.machinery, importlib.util, os, struct, subprocess, sys, zlib
APP, bad = sys.argv[1], 0
def check(what, ok, more=""):
    global bad
    print(("PASS " if ok else "FAIL ") + what + ("" if ok else f": {more}")); bad |= not ok
def run(*a): return subprocess.run([APP, *a], capture_output=True, text=True)

def write_png(path, w, h, at):
    rows = b"".join(b"\0" + b"".join(bytes(at(x, y)) for x in range(w)) for y in range(h))
    part = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    with open(path, "wb") as f: f.write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(rows)) + part(b"IEND", b""))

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
            p = a + b - e; pa, pb, pc = abs(p - a), abs(p - b), abs(p - e)
            line[x] = (line[x] + (0, a, b, (a + b) // 2, a if pa <= pb and pa <= pc else b if pb <= pc else e)[f]) & 255
        out.append(line); old = line
    return w, h, lambda x, y: (*out[y][x * c:x * c + c], *([255] if c == 3 else []))

# A font under a name that no computer has.
for f in sorted(glob.glob("/usr/share/fonts/**/*.[to]tf", recursive=True)):
    d = open(f, "rb").read(); name = next((n for n in ("Noto Sans", "DejaVu Sans", "Liberation Sans") if n.encode("utf-16-be") in d), None)
    if name: break
new = "Q" + name[1:]
open("mine.ttf", "wb").write(d.replace(name.encode("utf-16-be"), new.encode("utf-16-be")).replace(name.encode(), new.encode()))
r = run("font", "mine.ttf"); check("adds a font file", r.returncode == 0 and new in r.stdout, r); os.unlink("mine.ttf")
open("fake.png", "w").write("no picture"); check("refuses a file that is no picture or font", run("background", "fake.png").returncode and run("font", "fake.png").returncode)

# Red says how far right a pixel was, green how far down.
write_png("tall.png", 400, 400, lambda x, y: (x * 255 // 399, y * 255 // 399, 40))
r = run("background", "tall.png"); check("adds a picture", r.returncode == 0, r); os.unlink("tall.png")
for k, v in (("border", "4"), ("border_colour", "#0000FF"), ("corners", "0"), ("outline_width", "0"), ("panel_width", "0.5"), ("y", "0.5"), ("translate", "off")): run("set", k, v)

spec = importlib.util.spec_from_loader("app", importlib.machinery.SourceFileLoader("app", APP)); app = importlib.util.module_from_spec(spec); spec.loader.exec_module(app)
app.write_file = lambda *a: None  # From here on nothing is saved.
s, screen = app.Settings(), app.Screen(); screen.dump = lambda: b"shot.png"
sw, sh = screen.monitor()[2:]
def shot(words=("i",), meaning=None, **change):
    s.v = app.clean_settings({**s.v, **change}); screen.draw(s, list(words), 0, meaning, 1.0, bool(meaning)); return read_png("shot.png")
def panel(w, h, at):
    xs = [x for x in range(w) if at(x, h // 2)[3]]; ys = [y for y in range(h) if at(xs[0], y)[3]]
    return xs[0], ys[0], xs[-1] + 1, ys[-1] + 1
near = lambda a, b, d=6: abs(a - b) <= d

w, h, at = shot(); x0, y0, x1, y1 = panel(w, h, at); blue, my = (0, 0, 255, 255), y0 + 8
check("the panel is half of the screen, in the middle", (x0, x1) == (sw // 4, sw // 4 * 3), (x0, x1))
check("the border is exactly 4 pixels on every side", all(at(x0 + i, my) == at(x1 - 1 - i, my) == at(x0 + 300, y0 + i) == at(x0 + 300, y1 - 1 - i) == blue for i in range(4)) and not any(p == blue for p in (at(x0 + 4, my), at(x1 - 5, my), at(x0 + 300, y0 + 4), at(x0 + 300, y1 - 5))))
check("the picture reaches the border on both sides", near(at(x0 + 4, my)[0], 0) and near(at(x1 - 5, my)[0], 255), (at(x0 + 4, my), at(x1 - 5, my)))
share = (y1 - y0 - 8) / (x1 - x0 - 8) * 255
for f in (0, 0.5, 1):
    w, h, at = shot(picture_y=f); a, b = at(x0 + 10, y0 + 5)[1], at(x0 + 10, y1 - 6)[1]
    check(f"cuts the picture in the right place ({f})", near(a, (255 - share) * f) and near(b, (255 - share) * f + share), (a, b, share))
size = panel(*shot(["i"])); check("stays the same size from line to line", panel(*shot("a much longer line of words that somebody made up for this".split())) == size)
w, h, at = shot(corners=20, background_picture="", background=1, background_colour="#00FF00"); check("round corners are see-through", at(x0, y0)[3] == 0 and at(x0 + 60, y0 + 8) == (0, 255, 0, 255), at(x0 + 60, y0 + 8))
check("nothing is drawn behind the words by default", not shot(border=0, background=0)[2](x0 + 60, y0 + 8)[3])
fc = app.lib("libfontconfig.so.1", {"FcNameParse": (app.P, [app.c_char_p]), "FcConfigSubstitute": (app.I, [app.P, app.P, app.I]), "FcDefaultSubstitute": (None, [app.P]), "FcFontMatch": (app.P, [app.P, app.P, app.P]), "FcPatternGetString": (app.I, [app.P, app.c_char_p, app.I, app.P])})
q, res, got = fc.FcNameParse(new.encode()), app.I(), app.c_char_p(); fc.FcConfigSubstitute(None, q, 0); fc.FcDefaultSubstitute(q); fc.FcPatternGetString(fc.FcFontMatch(None, q, app.byref(res)), b"family", 0, app.byref(got))
check("the app finds the added font", got.value.decode().startswith(new), got.value)
s.v = app.clean_settings({**s.v, "font": new, "bold": False}); cr = screen.c.cairo_create(screen.surface); lay = screen.layout(cr, s, ["Ag"], 40, 500)[0]
pango = app.lib("libpango-1.0.so.0", {"pango_layout_get_context": (app.P, [app.P]), "pango_layout_get_font_description": (app.P, [app.P]), "pango_context_load_font": (app.P, [app.P, app.P]), "pango_font_describe": (app.P, [app.P]), "pango_font_description_get_family": (app.c_char_p, [app.P])})
used = pango.pango_font_description_get_family(pango.pango_font_describe(pango.pango_context_load_font(pango.pango_layout_get_context(lay), pango.pango_layout_get_font_description(lay)))).decode()
check("and draws with it", used.startswith(new), used)
for size in (16, 160):
    for y in (0.02, 0.98):
        s.v = app.clean_settings({**s.v, "size": size, "y": y, "border": 20}); screen.draw(s, ["Ag"], 0, "a meaning", 1.0, True); _, top, _, tall = screen.box
        check(f"stays on the screen (size {size}, y {y})", top >= 0 and top + tall <= sh, screen.box)

song = {"title": "Paper Boats", "artist": "Band", "duration": 215}
s.v = app.clean_settings({**app.DEFAULTS, "island": True})
def island(words=("hello", "there"), meaning="what it means", beat=1.0, second=83, title=None, **change):
    s.v = app.clean_settings({**s.v, **change}); screen.draw_island(s, {**song, "title": title or song["title"]}, second, words and list(words), 1, meaning, True, beat); return read_png("shot.png")
black = (0, 0, 0, 255)
w, h, at = island(); check("the island hangs from the top, in the middle", screen.box == ((sw - w) // 2, 0, w, h) and at(0, 0) == at(w - 1, 0) == black and at(0, h - 1)[3] == at(w - 1, h - 1)[3] == 0, screen.box)
ink = lambda at, x0, x1, y0, y1: {at(x, y) for x in range(x0, x1) for y in range(y0, y1)} - {black}
check("it holds bars, song, time, words and meaning", all(ink(at, *r) for r in ((16, 34, 4, 26), (110, w - 110, 4, 26), (w - 100, w - 14, 4, 26), (40, w - 40, 32, 52), (40, w - 40, 54, h - 4))) and not ink(at, 0, 14, 0, 40))
bars = lambda b: [[at(x, y) for x in range(16, 34) for y in range(4, 26)] for at in [island(beat=b)[2]]][0]
check("the bars move with the music and rest without it", bars(1.0) != bars(1.3) and bars(None) == bars(None))
one = island(["i"])[:2]; check("the island stays the same size from line to line", one == island("a much longer line of words that somebody made up for this".split())[:2] == island([])[:2])
check("it is smaller without lyrics", island(None)[1] == 30)
_, _, at = island(None, title="A very long title " * 9); check("a long title keeps clear of the bars and the time", not ink(at, 36, 102, 0, 30) and not ink(at, w - 103, w - 98, 0, 30))
_, _, at = island(island_title=False); check("the song title can be switched off", not ink(at, 40, w - 103, 0, 30) and ink(at, w - 100, w - 14, 4, 26) and ink(at, 40, w - 40, 32, 52)); s.v["island_title"] = True
w, h, at = island(island_top=32); check("it can hang lower, with four round corners", screen.box[1] == 32 and at(0, 0)[3] == 0)
check("times are written like a player writes them", [app.clock_text(*a) for a in ((83.9, 215), (400, 215), (3725, 7200), (-1, 0))] == ["1:23 / 3:35", "3:35 / 3:35", "1:02:05", "0:00"])
film = os.environ.get("CAPTIONS_FILM")
for n in range(68 if film else 0):
    a, b = (("kaagaz ki naav chali", "the paper boat set off"), ("dheere dheere nadi paar", "slowly, slowly across the river"))[n // 34]
    s.v = app.clean_settings({**app.DEFAULTS, "island_size": 34}); screen.dump = lambda: f"{film}/f{n:03}.png".encode()
    screen.draw_island(s, {**song, "artist": "The Invented Band"}, 83 + n / 12, a.split(), min(4, 1 + n % 34 // 7), b, True, n / 12)
screen.hide(); os.unlink("shot.png")
run("background", "none"); check("the picture is removed again", not os.listdir(app.PICTURES))
sys.exit(bad)
