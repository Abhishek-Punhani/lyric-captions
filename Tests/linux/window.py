"""Asks the X server about the caption window: is it shown, is it on top, and do clicks go through it?"""
import ctypes as C, sys
U, I = C.c_ulong, C.c_int
x = C.CDLL("libX11.so.6"); x.XOpenDisplay.restype = C.c_void_p; x.XDefaultRootWindow.restype = U
d = C.c_void_p(x.XOpenDisplay(None)); root = U(x.XDefaultRootWindow(d))
a, b, kids, n = U(), U(), C.POINTER(U)(), C.c_uint()
x.XQueryTree(d, root, C.byref(a), C.byref(b), C.byref(kids), C.byref(n))
for i in range(n.value):
    w, name = U(kids[i]), C.c_char_p(); x.XFetchName(d, w, C.byref(name))
    if name.value != b"Lyric Captions": continue
    if "shown" in sys.argv:
        info = (C.c_int * 64)(); x.XGetWindowAttributes(d, w, info)
        if info[23] == 0: continue  # map_state
    g = [I(), I(), C.c_uint(), C.c_uint(), C.c_uint(), C.c_uint()]
    x.XGetGeometry(d, w, C.byref(a), *[C.byref(v) for v in g])
    left, top, width, height = [v.value for v in g[:4]]
    x.XWarpPointer(d, 0, root, 0, 0, 0, 0, left + width // 2, top + height // 2); x.XSync(d, 0)
    under, p, mask = U(), [I() for _ in range(4)], C.c_uint()
    x.XQueryPointer(d, root, C.byref(a), C.byref(under), *[C.byref(v) for v in p], C.byref(mask))
    print("top" if i == n.value - 1 else "covered", "click-through" if under.value != w.value else "blocks-clicks", f"y={top}")
