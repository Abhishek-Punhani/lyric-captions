"""Lyric Captions for Windows. The engine (lyrics, translation, settings window, Chrome link) is the same file
as on Linux, core.py. This file adds what Windows does differently: windows, drawing (GDI+), shortcuts, the tray
icon, and following Spotify's own app through Windows' media controls. It uses only what Windows and Python bring."""
import ctypes as C, importlib.machinery, importlib.util, json, math, os, secrets, socket, struct, sys, threading, time, uuid, webbrowser
from ctypes import byref, c_float, c_int, c_uint, c_uint32, c_void_p, wintypes as W

HERE = os.path.dirname(os.path.abspath(__file__))
LOCAL = os.environ["LOCALAPPDATA"]
os.environ.update(XDG_CONFIG_HOME=os.environ["APPDATA"], XDG_DATA_HOME=LOCAL, XDG_CACHE_HOME=os.path.join(LOCAL, "lyric-captions", "cache"))
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_loader("core", importlib.machinery.SourceFileLoader("core", os.path.join(HERE, "core.py")))
core = importlib.util.module_from_spec(spec); spec.loader.exec_module(core)
core.ME = os.path.abspath(__file__)
user, gdi, shell, plus = C.WinDLL("user32", use_last_error=True), C.WinDLL("gdi32"), C.WinDLL("shell32"), C.WinDLL("gdiplus")

# ---------------------------------------------------------------- talking to the running app

CONTROL = os.path.join(core.CACHE, "control.json")  # In the user's own profile, which other users cannot read.

def control_listen():
    c, secret = socket.create_server(("127.0.0.1", 0)), secrets.token_urlsafe(24) + " "
    core.write_file(CONTROL, json.dumps({"port": c.getsockname()[1], "secret": secret}))
    return c, secret

def control_connect():
    try:
        with open(CONTROL, encoding="utf-8") as f: v = json.load(f)
        return socket.create_connection(("127.0.0.1", v["port"]), 2), v["secret"]
    except (ValueError, KeyError, TypeError) as e: raise OSError(str(e))

def complain(message):
    if sys.stderr is None or "open" in sys.argv: user.MessageBoxW(None, message, "Lyric Captions", 0x10)
    sys.exit(message)

def browsers():
    for name in ("Google\\Chrome\\Application\\chrome.exe", "Microsoft\\Edge\\Application\\msedge.exe", "BraveSoftware\\Brave-Browser\\Application\\brave.exe"):
        for root in ("PROGRAMFILES", "PROGRAMFILES(X86)", "LOCALAPPDATA"):
            p = os.path.join(os.environ.get(root, ""), name)
            if os.path.isabs(p) and os.path.isfile(p): yield p

core.CONTROL, core.control_listen, core.control_connect, core.complain = CONTROL, control_listen, control_connect, complain
core.BROWSERS = ([os.environ["CAPTIONS_BROWSER"]] if "CAPTIONS_BROWSER" in os.environ else []) + list(browsers())
core.setup_keys = lambda s: print("Windows needs no setup for shortcuts.")
core.remove_keys = core.setup_keys
core.PAGE = core.PAGE.replace("To clear your desktop's top bar", "0 is the very top").replace("Ctrl, Alt or Super", "Ctrl, Alt or the Windows key").replace("from your app menu", "from the Start menu").replace('accept=".ttf,.otf,.ttc"', 'accept=".ttf,.ttc"')

# ---------------------------------------------------------------- GDI+

class Start(C.Structure): _fields_ = [("version", c_uint32), ("callback", c_void_p), ("no_thread", c_int), ("no_codecs", c_int)]
class RectF(C.Structure): _fields_ = [("x", c_float), ("y", c_float), ("w", c_float), ("h", c_float)]
class PropertyItem(C.Structure): _fields_ = [("id", c_uint32), ("length", c_uint32), ("type", C.c_ushort), ("value", c_void_p)]

def G(name, *args):
    """Calls GDI+. Python's own numbers become the 32-bit ones that it wants."""
    r = getattr(plus, "Gdip" + name)(*[c_float(a) if isinstance(a, float) else c_int(a) if isinstance(a, int) else C.c_wchar_p(a) if isinstance(a, str) else a for a in args])
    if r: raise OSError(f"GDI+ {name} failed ({r})")
def made(name, *args): p = c_void_p(); G(name, *args, byref(p)); return p

token = C.c_size_t(); plus.GdiplusStartup(byref(token), byref(Start(1, None, 0, 0)), None)
PNG = (C.c_ubyte * 16).from_buffer_copy(uuid.UUID("557cf406-1a04-11d3-9a73-0000f81ef32e").bytes_le)
argb = lambda r, g, b, a: c_uint32(round(a * 255) << 24 | round(r * 255) << 16 | round(g * 255) << 8 | round(b * 255))

def open_image(path):
    """Reads through memory, because GDI+ would otherwise keep the file locked."""
    with open(path, "rb") as f: data = f.read()
    make = C.WinDLL("shlwapi").SHCreateMemStream; make.restype, make.argtypes = c_void_p, [C.c_char_p, c_uint]
    stream = c_void_p(make(data, len(data)))
    if not stream: raise OSError("out of memory")
    image = made("CreateBitmapFromStream", stream); image.stream = stream; return image
def image_size(image):
    w, h = c_uint(), c_uint(); G("GetImageWidth", image, byref(w)); G("GetImageHeight", image, byref(h)); return w.value, h.value

class Fonts:
    """Installed fonts, and the ones that the user added for this app only."""
    def __init__(self): self.own, self.cache = None, {}
    def load(self):
        self.cache = {}; self.own = made("NewPrivateFontCollection")
        for f in sorted(os.listdir(core.FONTS)) if os.path.isdir(core.FONTS) else []:
            try: G("PrivateAddFontFile", self.own, os.path.join(core.FONTS, f))
            except OSError: pass
    @staticmethod
    def names(collection):
        n = c_int(); G("GetFontCollectionFamilyCount", collection, byref(n))
        if not n.value: return []
        found, out = (c_void_p * n.value)(), []
        G("GetFontCollectionFamilyList", collection, n.value, found, byref(n))
        for f in found[:n.value]: b = C.create_unicode_buffer(32); G("GetFamilyName", c_void_p(f), b, C.c_ushort(0)); out.append(b.value)
        return out
    USUAL = {"Sans": "Segoe UI", "Serif": "Georgia", "Monospace": "Consolas"}
    def family(self, name, text):
        if name in self.USUAL or name == "Segoe UI":
            # The usual fonts do not hold every alphabet.
            name = next((f for lo, hi, f in ((0x900, 0xDFF, "Nirmala UI"), (0x3040, 0x30FF, "Yu Gothic UI"), (0xAC00, 0xD7AF, "Malgun Gothic"), (0x4E00, 0x9FFF, "Microsoft YaHei UI"), (0xE00, 0xE7F, "Leelawadee UI")) if any(lo <= ord(ch) <= hi for ch in text)), self.USUAL.get(name, name))
        if name not in self.cache:
            for where, n in ((self.own, name), (None, name), (None, "Segoe UI"), (None, "Arial")):
                try: self.cache[name] = made("CreateFontFamilyFromName", n, where); break
                except OSError: pass
        return self.cache[name]
fonts = Fonts()

def font_names():
    installed = c_void_p(); G("NewInstalledFontCollection", byref(installed))
    return ["Sans", "Serif", "Monospace"] + sorted({n for n in Fonts.names(installed) + Fonts.names(fonts.own) if n and n[0] != "@"}, key=str.casefold)

def add_font(s, path):
    if os.path.getsize(path) > 60_000_000: sys.exit("This file is too big.")
    with open(path, "rb") as f: data = f.read()
    trial = made("NewPrivateFontCollection")
    try: G("PrivateAddMemoryFont", trial, C.c_char_p(data), len(data)); names = Fonts.names(trial)
    except OSError: names = []
    if not names: sys.exit("This file is not a font that this app can use on Windows. Use a TrueType font (.ttf).")
    os.makedirs(core.FONTS, exist_ok=True)
    copy = os.path.join(core.FONTS, f"{core.hashlib.sha256(data).hexdigest()[:12]}.ttf")  # A font in use cannot be overwritten, so its content names it.
    if not os.path.exists(copy):
        with open(copy, "wb") as f: f.write(data)
    s.save(font="Sans"); s.save(font=names[0])
    return s.font

def add_picture(s, path):
    os.makedirs(core.PICTURES, exist_ok=True)
    try:
        image = open_image(path); w, h = image_size(image)
        if w * h > 250_000_000: sys.exit("This picture is too big.")
        try:  # Phones store how the camera was held.
            size = c_uint(); G("GetPropertyItemSize", image, 0x112, byref(size)); b = C.create_string_buffer(size.value); G("GetPropertyItem", image, 0x112, size.value, b)
            turn = {2: 4, 3: 2, 4: 6, 5: 5, 6: 1, 7: 7, 8: 3}.get(C.cast(PropertyItem.from_buffer(b).value, C.POINTER(C.c_ushort))[0])
            if turn: G("ImageRotateFlip", image, turn); w, h = image_size(image)
        except OSError: pass
        k = min(1, 3000 / max(w, h)); nw, nh = max(1, round(w * k)), max(1, round(h * k))
        small = made("CreateBitmapFromScan0", nw, nh, 0, 0x26200A, None); g = made("GetImageGraphicsContext", small)
        G("SetInterpolationMode", g, 7); G("SetPixelOffsetMode", g, 4); G("SetCompositingMode", g, 1); G("DrawImageRectI", g, image, 0, 0, nw, nh); G("DeleteGraphics", g)
        name = f"{time.time_ns()}.png"; G("SaveImageToFile", small, os.path.join(core.PICTURES, name), PNG, None)
        G("DisposeImage", small); G("DisposeImage", image)
    except OSError: sys.exit("This picture could not be opened. Use a PNG or JPEG file.")
    s.save(background_picture=name)
    core.drop_pictures(name)
core.font_names, core.add_font, core.add_picture = font_names, add_font, add_picture

# ---------------------------------------------------------------- windows

LRESULT = C.c_ssize_t
WNDPROC = C.WINFUNCTYPE(LRESULT, W.HWND, c_uint, C.c_size_t, C.c_ssize_t)
class WndClass(C.Structure):
    _fields_ = [("style", c_uint), ("proc", WNDPROC), ("cls", c_int), ("wnd", c_int), ("instance", c_void_p), ("icon", c_void_p), ("cursor", c_void_p), ("brush", c_void_p), ("menu", W.LPCWSTR), ("name", W.LPCWSTR)]
class Blend(C.Structure): _fields_ = [("op", C.c_ubyte), ("flags", C.c_ubyte), ("alpha", C.c_ubyte), ("format", C.c_ubyte)]
class Bitmap(C.Structure):
    _fields_ = [("size", c_uint32), ("w", c_int), ("h", c_int), ("planes", C.c_ushort), ("bits", C.c_ushort), ("compression", c_uint32), ("rest", c_uint32 * 6)]
class Notify(C.Structure):
    _fields_ = [("size", c_uint32), ("window", W.HWND), ("id", c_uint), ("flags", c_uint), ("message", c_uint), ("icon", c_void_p), ("tip", C.c_wchar * 128), ("state", c_uint32), ("mask", c_uint32),
                ("info", C.c_wchar * 256), ("version", c_uint), ("title", C.c_wchar * 64), ("info_flags", c_uint32), ("guid", C.c_ubyte * 16), ("balloon", c_void_p)]
for f, r, a in ((user.DefWindowProcW, LRESULT, [W.HWND, c_uint, C.c_size_t, C.c_ssize_t]), (user.CreateWindowExW, W.HWND, [c_uint32, W.LPCWSTR, W.LPCWSTR, c_uint32, c_int, c_int, c_int, c_int, W.HWND, c_void_p, c_void_p, c_void_p]),
                (user.SetWindowPos, c_int, [W.HWND, c_void_p, c_int, c_int, c_int, c_int, c_uint]), (user.ShowWindow, c_int, [W.HWND, c_int]), (user.LoadCursorW, c_void_p, [c_void_p, c_void_p]), (user.LoadImageW, c_void_p, [c_void_p, W.LPCWSTR, c_uint, c_int, c_int, c_uint]),
                (user.UpdateLayeredWindow, c_int, [W.HWND, c_void_p, c_void_p, c_void_p, c_void_p, c_void_p, c_uint32, c_void_p, c_uint32]), (user.RegisterHotKey, c_int, [W.HWND, c_int, c_uint, c_uint]), (user.UnregisterHotKey, c_int, [W.HWND, c_int]),
                (user.PeekMessageW, c_int, [c_void_p, W.HWND, c_uint, c_uint, c_uint]), (user.DispatchMessageW, LRESULT, [c_void_p]), (user.CreatePopupMenu, c_void_p, []), (user.AppendMenuW, c_int, [c_void_p, c_uint, C.c_size_t, W.LPCWSTR]),
                (user.TrackPopupMenu, c_int, [c_void_p, c_uint, c_int, c_int, c_int, W.HWND, c_void_p]), (user.DestroyMenu, c_int, [c_void_p]), (user.SetForegroundWindow, c_int, [W.HWND]), (user.SetProcessDpiAwarenessContext, c_int, [c_void_p]),
                (gdi.CreateCompatibleDC, c_void_p, [c_void_p]), (gdi.CreateDIBSection, c_void_p, [c_void_p, c_void_p, c_uint, c_void_p, c_void_p, c_uint32]), (gdi.SelectObject, c_void_p, [c_void_p, c_void_p]), (gdi.DeleteObject, c_int, [c_void_p]), (gdi.DeleteDC, c_int, [c_void_p])):
    f.restype, f.argtypes = r, a

class Surface:
    """The picture of one see-through window. Drawing stays out of sight until flush() hands it to Windows."""
    def __init__(self, window, w, h): self.window, self.at, self.alpha, self.dc, self.waiting = window, (0, 0), 1.0, None, False; self.resize(w, h)
    def resize(self, w, h):
        self.free(); self.w, self.h = max(1, int(w)), max(1, int(h))
        self.dc, bits = gdi.CreateCompatibleDC(None), c_void_p()
        self.dib = gdi.CreateDIBSection(None, byref(Bitmap(40, self.w, -self.h, 1, 32, 0)), 0, byref(bits), None, 0)
        if not self.dib: raise OSError("no memory for the lyrics window")
        self.old = gdi.SelectObject(self.dc, self.dib)
        self.image = made("CreateBitmapFromScan0", self.w, self.h, self.w * 4, 0xE200B, bits); self.g = made("GetImageGraphicsContext", self.image)
        G("SetSmoothingMode", self.g, 4); G("SetPixelOffsetMode", self.g, 4); G("SetInterpolationMode", self.g, 7); G("SetTextRenderingHint", self.g, 4)
    def free(self):
        if self.dc: G("DeleteGraphics", self.g); G("DisposeImage", self.image); gdi.SelectObject(self.dc, self.old); gdi.DeleteObject(self.dib); gdi.DeleteDC(self.dc); self.dc = None
    def flush(self):
        G("Flush", self.g, 1)
        user.UpdateLayeredWindow(self.window, None, byref(W.POINT(*self.at)), byref(W.SIZE(self.w, self.h)), self.dc, byref(W.POINT(0, 0)), 0, byref(Blend(0, 0, round(min(max(self.alpha, 0), 1) * 255), 1)), 2)
        if self.waiting: self.waiting = False; self.top()
    def top(self): user.SetWindowPos(self.window, c_void_p(-1), 0, 0, 0, 0, 0x53)  # No size, no move, no focus; show

class Pen:
    """What is being drawn: the path, the colour or picture, and the place."""
    def __init__(self, surface): self.on, self.path, self.now, self.state, self.saved, self.done = surface, made("CreatePath", 1), (0.0, 0.0), {"x": 0.0, "y": 0.0, "k": 1.0, "source": argb(0, 0, 0, 1), "clip": None, "rule": 1}, [], False
    def fresh(self): G("ResetPath", self.path); G("SetPathFillMode", self.path, self.state["rule"])

class Cairo:
    """The few Cairo calls that the shared drawing code makes, done with GDI+. So both systems draw the same picture."""
    def cairo_create(self, s): return Pen(s)
    def cairo_destroy(self, p): G("DeletePath", p.path)
    def cairo_push_group(self, p): G("GraphicsClear", p.on.g, argb(0, 0, 0, 0)); p.on.alpha = 1.0
    def cairo_pop_group_to_source(self, p): p.done = True  # The window's own picture is already out of sight.
    def cairo_get_group_target(self, p): return p.on
    def cairo_set_operator(self, p, op): p.clear = op == 0
    def cairo_paint(self, p):
        if p.clear: G("GraphicsClear", p.on.g, argb(0, 0, 0, 0))
    def cairo_paint_with_alpha(self, p, alpha):
        if p.done: p.on.alpha = alpha; return
        image, (w, h), st = p.state["source"], image_size(p.state["source"]), p.state
        look = made("CreateImageAttributes")
        m = (c_float * 25)(*[1.0 if i % 6 == 0 else 0.0 for i in range(25)]); m[18] = alpha
        G("SetImageAttributesColorMatrix", look, 0, 1, m, None, 0); G("SetImageAttributesWrapMode", look, 3, c_uint32(0), 0)
        b = made("CreateTextureIA", image, look, 0.0, 0.0, float(w), float(h))
        G("SetTextureWrapMode", b, 3); G("TranslateTextureTransform", b, st["x"], st["y"], 0); G("ScaleTextureTransform", b, st["k"], st["k"], 0)
        G("FillPath", p.on.g, b, st["clip"]); G("DeleteBrush", b); G("DisposeImageAttributes", look); G("DeletePath", st["clip"]); st["clip"] = None
    def cairo_set_source_rgba(self, p, *c): p.state["source"] = argb(*c)
    def cairo_set_source_surface(self, p, image, x, y): p.state["source"] = image
    def cairo_get_source(self, p): return None
    def cairo_pattern_set_extend(self, *_): pass
    def cairo_set_fill_rule(self, p, rule): p.state["rule"] = 0 if rule else 1; G("SetPathFillMode", p.path, p.state["rule"])
    def cairo_new_path(self, p): p.fresh()
    def cairo_new_sub_path(self, p): G("StartPathFigure", p.path)
    def cairo_close_path(self, p): G("ClosePathFigure", p.path)
    def cairo_move_to(self, p, x, y): G("StartPathFigure", p.path); p.now = float(x), float(y)
    def cairo_line_to(self, p, x, y): G("AddPathLine", p.path, *p.now, float(x), float(y)); p.now = float(x), float(y)
    def cairo_rectangle(self, p, x, y, w, h): G("AddPathRectangle", p.path, float(x), float(y), float(w), float(h))
    def cairo_arc(self, p, x, y, r, a, b): G("AddPathArc", p.path, float(x - r), float(y - r), float(2 * r), float(2 * r), math.degrees(a), math.degrees(b - a))
    def cairo_fill(self, p):
        b = made("CreateSolidFill", p.state["source"]); G("FillPath", p.on.g, b, p.path); G("DeleteBrush", b); p.fresh()
    def cairo_clip(self, p): p.state["clip"] = made("ClonePath", p.path); p.fresh()
    def cairo_save(self, p): p.saved.append(dict(p.state))
    def cairo_restore(self, p): p.state = p.saved.pop(); p.fresh()
    def cairo_translate(self, p, x, y): p.state["x"] += x; p.state["y"] += y
    def cairo_scale(self, p, k, _): p.state["k"] *= k
    def cairo_surface_flush(self, s): s.flush()
    def cairo_surface_write_to_png(self, s, path): G("Flush", s.g, 1); G("SaveImageToFile", s.image, os.fsdecode(path), PNG, None)
    def cairo_xlib_surface_set_size(self, s, w, h): s.resize(w, h)
    def cairo_image_surface_create_from_png(self, path):
        try: return open_image(os.fsdecode(path))
        except OSError: return None
    def cairo_surface_status(self, image): return 0 if image else 1
    def cairo_surface_destroy(self, image):
        if image: G("DisposeImage", image)
    def cairo_image_surface_get_width(self, image): return image_size(image)[0]
    def cairo_image_surface_get_height(self, image): return image_size(image)[1]

class Windows:
    """The few window calls that the shared code makes. `d` is unused; a window goes by its picture."""
    def __init__(self): self.surface = {}
    def XMoveResizeWindow(self, d, w, x, y, *_): self.surface[w].at = int(x), int(y)
    def XMapRaised(self, d, w): self.surface[w].waiting = True  # It appears with its new picture, never with the old one.
    def XRaiseWindow(self, d, w): self.surface[w].top()
    def XUnmapWindow(self, d, w): self.surface[w].waiting = False; user.ShowWindow(w, 0)
    def XFlush(self, d): pass
    def XQueryPointer(self, d, root, *out):
        p = W.POINT(); user.GetCursorPos(byref(p)); out[2]._obj.value, out[3]._obj.value = p.x, p.y; return 1

class Scaled:
    """Sizes are for a normal display. On a sharper one Windows asks for everything to be bigger."""
    KEYS = ("size", "outline_width", "border", "corners", "island_size", "island_top")
    def __init__(self, s, k): self.s, self.k = s, k
    def __getattr__(self, n):
        v = getattr(self.s, n)
        return v if n not in self.KEYS or self.k == 1 else round(v * self.k) if n in ("border", "corners") else v * self.k

class Row:
    """One row of words, measured."""
    def __init__(self, family, style, size, words, ends, w, h): self.family, self.style, self.size, self.words, self.ends, self.w, self.h = family, style, size, words, ends, w, h

KEYS = {"left": 0x25, "up": 0x26, "right": 0x27, "down": 0x28, "space": 0x20, "return": 0x0D, "prior": 0x21, "next": 0x22, "end": 0x23, "home": 0x24, "insert": 0x2D, "delete": 0x2E, **{f"f{i}": 0x6F + i for i in range(1, 25)}}

class Screen(core.Screen):
    TRAY = 0x8001
    def __init__(self):
        user.SetProcessDpiAwarenessContext(c_void_p(-4))
        self.x, self.c, self.unref, self.d, self.root, self.wayland = Windows(), Cairo(), lambda layout: None, None, 0, False
        self.format = made("StringFormatGetGenericTypographic"); self.format = made("CloneStringFormat", self.format); G("SetStringFormatFlags", self.format, 0x800 | 0x1000 | 0x4000)  # Trailing spaces, no wrap, no clip
        self.scale = max(1, user.GetDpiForSystem() / 96); self.BUTTONS = round(144 * self.scale), round(44 * self.scale)
        self.found, self.hot, self.keys = [], [], {}
        self.proc, name = WNDPROC(self.message), "LyricCaptions"
        instance = C.WinDLL("kernel32").GetModuleHandleW; instance.restype = c_void_p; instance.argtypes = [W.LPCWSTR]; instance = instance(None)
        user.RegisterClassW(byref(WndClass(0, self.proc, 0, 0, instance, None, user.LoadCursorW(None, c_void_p(32649)), None, None, name)))
        def window(title, style, w, h):
            made_ = user.CreateWindowExW(0x80000 | 0x8 | 0x80 | 0x8000000 | style, name, title, 0x80000000, 0, 0, w, h, None, None, instance, None)  # Layered, on top, not in the task bar, never takes the keyboard
            if not made_: sys.exit("Windows did not let the lyrics window open.")
            self.x.surface[made_] = Surface(made_, w, h); return made_
        self.w, self.bw = window("Lyric Captions", 0x20, 10, 10), window("Lyric Captions buttons", 0, *self.BUTTONS)  # 0x20: clicks go through
        self.surface, self.b_surface = self.x.surface[self.w], self.x.surface[self.bw]
        self.area, self.b_shown, self.b_at, self.b_playing, self.near_at, self.in_buttons, self.arm_at, self.armed = None, False, (0, 0), None, 0, False, 0, None
        self.over_at, self.see, self.see_at, self.panel = -9.0, 1.0, 0.0, None
        self.box, self.shown, self.picture_name, self.picture = None, False, "", None
        self.load_fonts()
        size = user.GetSystemMetrics(49)
        self.tray = Notify(C.sizeof(Notify), self.w, 1, 7, self.TRAY, user.LoadImageW(None, os.path.join(HERE, "lyric-captions.ico"), 1, size, size, 0x10), "Lyric Captions")
        self.tray_again = user.RegisterWindowMessageW("TaskbarCreated"); shell.Shell_NotifyIconW(0, byref(self.tray))

    def close(self): shell.Shell_NotifyIconW(2, byref(self.tray))
    def load_fonts(self): fonts.load()
    def is_see_through(self): return True
    def take_input(self, r): pass
    def monitor(self):  # The main screen without the taskbar.
        r = (C.c_int * 4)()
        if user.SystemParametersInfoW(0x30, 0, C.byref(r), 0) and r[2] > r[0] and r[3] > r[1]: return r[0], r[1], r[2] - r[0], r[3] - r[1]
        return 0, 0, user.GetSystemMetrics(0), user.GetSystemMetrics(1)
    def faded(self, cr, alpha): cr.on.alpha = alpha
    def draw(self, s, *a): super().draw(Scaled(s, self.scale), *a)
    def draw_island(self, s, *a): super().draw_island(Scaled(s, self.scale), *a)

    def message(self, w, m, a, b):
        if m == 0x201 and w == self.bw: self.found.append(self.ACTIONS[min(2, max(0, C.c_short(b & 0xFFFF).value * 3 // self.BUTTONS[0]))])
        elif m == 0x21: return 3  # A click must not take the keyboard away from the other app.
        elif m == 0x312: self.found.append(self.keys.get(a))
        elif m == 0x7E: self.stale = True
        elif m == self.tray_again: shell.Shell_NotifyIconW(0, byref(self.tray))
        elif m == self.TRAY and b & 0xFFFF == 0x202: self.settings()
        elif m == self.TRAY and b & 0xFFFF == 0x205: self.menu()
        elif m in (0x10, 0x16): app.running.clear()  # Windows is shutting down, or the installer asks.
        return user.DefWindowProcW(w, m, a, b)
    tray_again, stale = -1, False
    def settings(self): threading.Thread(target=core.open_settings, daemon=True).start()
    def menu(self):
        m, p = user.CreatePopupMenu(), W.POINT(); user.GetCursorPos(byref(p))
        for i, t in ((1, "Settings"), (2, "Show lyrics"), (3, "Island at the top"), (0, None), (4, "Quit")):
            user.AppendMenuW(m, 0x800 if not i else 8 if {2: app.s.show, 3: app.s.island}.get(i) else 0, i, t)
        user.SetForegroundWindow(self.w); got = user.TrackPopupMenu(m, 0x180, p.x, p.y, 0, self.w, None); user.DestroyMenu(m)
        if got == 1: self.settings()
        if got == 2: app.s.save(show=not app.s.show)
        if got == 3: app.s.save(island=not app.s.island)
        if got == 4: app.running.clear()

    def pressed(self):
        m = W.MSG()
        while user.PeekMessageW(byref(m), None, 0, 0, 1): user.DispatchMessageW(byref(m))
        out, self.found = [a for a in self.found if a], []; return out

    def grab(self, keys):
        for i in self.hot: user.UnregisterHotKey(self.w, i)
        self.hot, self.keys, taken = [], {}, []
        for i, (action, combo) in enumerate(keys.items(), 1):
            got = core.parse_keys(combo)
            if not got: continue
            mods, key = got[0], got[1].lower()
            code = KEYS.get(key) or (ord(key.upper()) if len(key) == 1 and key.isalnum() and key.isascii() else 0)
            if code and user.RegisterHotKey(self.w, i, sum(n for b, n in ((8, 1), (4, 2), (1, 4), (64, 8)) if mods & b) | 0x4000, code): self.hot.append(i); self.keys[i] = action
            else: taken.append(combo)
        return taken

    # Words. Each word has its own place, so that the sung ones can have another colour.
    def measure(self, family, style, size, text):
        font, box = made("CreateFont", family, float(size), style, 2), RectF()
        try: G("MeasureString", self.surface.g, text, len(text), font, byref(RectF(0, 0, 0, 0)), self.format, byref(box), None, None)
        finally: G("DeleteFont", font)
        return box.w

    def layout(self, cr, s, words, size, limit, least=0.45):
        text = " ".join(words) or " "
        family, ok = fonts.family(s.font, text), c_int()
        G("IsStyleAvailable", family, 1, byref(ok)); style = 1 if s.bold and ok.value else 0
        if not style: G("IsStyleAvailable", family, 0, byref(ok)); style = 0 if ok.value else 1
        if core.re.search("[\u0590-\u08ff]", text): words = [text]  # Written from right to left: Windows puts the words in order.
        em, line = C.c_ushort(), C.c_ushort(); G("GetEmHeight", family, style, byref(em)); G("GetLineSpacing", family, style, byref(line))
        def row(words, size):
            ends, so_far = [], ""
            for i, w in enumerate(words): so_far += (" " if i else "") + w; ends.append(self.measure(family, style, size, so_far))
            return Row(family, style, size, list(words), ends, math.ceil(ends[-1]) if ends else 0, math.ceil(size * line.value / em.value))
        got = row(words, size)
        if got.w > limit: got = row(words, size * max(least, limit / got.w * 0.98))
        if got.w > limit:  # As small as it may get: cut it with dots.
            lo, hi, small = 0, len(text), got.size
            while lo < hi:
                mid = (lo + hi + 1) // 2
                if self.measure(family, style, small, text[:mid].rstrip() + "…") <= limit: lo = mid
                else: hi = mid - 1
            got = row((text[:lo].rstrip() + "…").split(" "), small)
        return got, got.w, got.h

    def text(self, cr, s, row, x, top, words, sung, size, colour, edge=None):
        rgb = lambda k: tuple(int(k[i:i + 2], 16) / 255 for i in (1, 3, 5))
        if edge is None: edge = s.outline_width * size / s.size
        if len(row.words) < len(words): sung = 0
        def path(part, down=0.0):
            p = made("CreatePath", 1)
            for i in part:
                w = row.words[i]; at = row.ends[i] - self.measure(row.family, row.style, row.size, w)
                G("AddPathString", p, w, len(w), row.family, row.style, float(row.size), byref(RectF(x + at, top + down, 0, 0)), self.format)
            return p
        everything = range(len(row.words))
        for extra, shade, down in [(6, 0.18, 1.5), (3, 0.3, 1.5), (0, 1, 0.0)] if edge else []:
            pen, p = made("CreatePen1", argb(*(rgb(s.outline) if not extra else (0, 0, 0)), shade), float(edge * 2 + extra), 2), path(everything, down)
            G("SetPenLineJoin", pen, 2); G("DrawPath", cr.on.g, pen, p); G("DeletePen", pen); G("DeletePath", p)
        for part, c in ((everything[:sung], s.highlight), (everything[sung:], colour)):
            if part: b, p = made("CreateSolidFill", argb(*rgb(c), 1)), path(part); G("FillPath", cr.on.g, b, p); G("DeleteBrush", b); G("DeletePath", p)
core.Screen = Screen

# ---------------------------------------------------------------- Spotify's own app

class Spotify:
    """Windows shows what plays in its volume panel, and lets other apps read it and press its buttons.
    Only a player named Spotify is looked at. These are COM calls: each number is a place in an interface's list."""
    WANT = os.environ.get("CAPTIONS_PLAYER", "spotify")
    def __init__(self):
        self.ro = C.WinDLL("combase"); self.manager = None
        for n, r, a in (("RoInitialize", C.c_long, [c_int]), ("RoGetActivationFactory", C.c_long, [c_void_p, c_void_p, c_void_p]), ("WindowsCreateString", C.c_long, [W.LPCWSTR, c_uint32, c_void_p]),
                        ("WindowsGetStringRawBuffer", c_void_p, [c_void_p, c_void_p]), ("WindowsDeleteString", C.c_long, [c_void_p])): f = getattr(self.ro, n); f.restype, f.argtypes = r, a
        self.ro.RoInitialize(1)

    @staticmethod
    def iid(s): return (C.c_ubyte * 16).from_buffer_copy(uuid.UUID(s).bytes_le)
    @staticmethod
    def call(p, place, *args):
        table = C.cast(p, C.POINTER(C.POINTER(c_void_p)))[0]
        r = C.WINFUNCTYPE(C.c_long, c_void_p, *[c_uint32 if isinstance(a, int) else c_void_p for a in args])(table[place])(p, *args)
        if r < 0: raise OSError(f"media controls: {r & 0xFFFFFFFF:08x}")
    def get(self, p, place, kind=c_void_p, *args): v = kind(); self.call(p, place, *args, byref(v)); return v
    def drop(self, *ps):
        for p in ps:
            if p: C.WINFUNCTYPE(c_uint32, c_void_p)(C.cast(p, C.POINTER(C.POINTER(c_void_p)))[0][2])(p)
    def string(self, p, place):
        h = self.get(p, place)
        try: return C.wstring_at(self.ro.WindowsGetStringRawBuffer(h, None)) if h else ""
        finally: self.ro.WindowsDeleteString(h)
    def wait(self, op, kind=c_void_p):
        info = c_void_p()
        try:
            self.call(op, 0, self.iid("00000036-0000-0000-c000-000000000046"), byref(info)); end = time.monotonic() + 0.7
            while self.get(info, 7, c_int).value == 0:
                if time.monotonic() > end: raise OSError("media controls: no answer")
                time.sleep(0.002)
            return self.get(op, 8, kind)
        finally: self.drop(info, op)

    def session(self):
        if not self.manager:
            name, factory, text = c_void_p(), c_void_p(), "Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager"
            self.ro.WindowsCreateString(text, len(text), byref(name))
            r = self.ro.RoGetActivationFactory(name, self.iid("2050c4ee-11a0-57de-aed7-c97c70338245"), byref(factory)); self.ro.WindowsDeleteString(name)
            if r < 0: raise OSError("no media controls")
            try: self.manager = self.wait(self.get(factory, 6))
            finally: self.drop(factory)
        found = self.get(self.manager, 7)
        try:
            for i in range(self.get(found, 7, c_uint32).value):
                s = self.get(found, 6, c_void_p, i)
                if self.WANT in self.string(s, 6).lower(): return s
                self.drop(s)
        finally: self.drop(found)

    def state(self):
        s = song = line = info = None
        try:
            s = self.session()
            if not s: return None
            song, line, info = self.wait(self.get(s, 7)), self.get(s, 8), self.get(s, 9)
            title = core.clean_text(self.string(song, 6), 200) if song else ""
            if not title: return None
            start, end, at, stamp = (self.get(line, n, C.c_int64).value / 1e7 for n in (6, 7, 10, 11)); playing = self.get(info, 7, c_int).value == 4
            age = time.time() + 11644473600 - stamp  # The place was true when Windows last heard from the player.
            return {"title": title, "artist": core.clean_text(self.string(song, 9) or self.string(song, 8), 200), "duration": max(0, end - start), "position": max(0, at - start), "playing": playing,
                    "at": time.monotonic() - (age if playing and 0 < age < 86400 else 0)}
        except OSError: self.drop(self.manager); self.manager = None; return None
        finally: self.drop(song, line, info, s)

    def press(self, what):
        s = None
        try:
            s = self.session()
            return bool(s and self.wait(self.get(s, {"next": 16, "previous": 17, "play-pause": 20}[what]), C.c_ubyte).value)
        except OSError: return False
        finally: self.drop(s)
core.SpotifyApp = Spotify

class App(core.App):
    def __init__(self):
        global app
        app = self; super().__init__()
    def run(self):
        try: super().run()
        finally:
            if hasattr(self, "screen"): self.screen.close()
core.App = App

if __name__ == "__main__":
    if sys.stdout: sys.stdout.reconfigure(errors="replace")
    core.main(sys.argv[1:])
