"""Presses real keys through the X server: keys.py Control_L Alt_L n"""
import ctypes as C, sys
x, t = C.CDLL("libX11.so.6"), C.CDLL("libXtst.so.6")
x.XOpenDisplay.restype = C.c_void_p; x.XStringToKeysym.restype = C.c_ulong
d = C.c_void_p(x.XOpenDisplay(None))
codes = [x.XKeysymToKeycode(d, C.c_ulong(x.XStringToKeysym(n.encode()))) for n in sys.argv[1:]]
for c in codes: t.XTestFakeKeyEvent(d, c, 1, 0)
for c in codes[::-1]: t.XTestFakeKeyEvent(d, c, 0, 0)
x.XSync(d, 0)
