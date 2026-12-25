"""A pretend Spotify app on D-Bus (MPRIS), with invented songs. Prints each button it receives."""
import ctypes as C, sys, time

g, P = C.CDLL("libgio-2.0.so.0"), C.c_void_p
for name, result, args in [
    ("g_bus_get_sync", P, [C.c_int, P, P]), ("g_dbus_connection_add_filter", C.c_uint, [P, P, P, P]),
    ("g_dbus_message_get_member", C.c_char_p, [P]), ("g_dbus_message_get_message_type", C.c_int, [P]), ("g_dbus_message_get_path", C.c_char_p, [P]),
    ("g_dbus_message_new_method_reply", P, [P]), ("g_dbus_message_set_body", None, [P, P]),
    ("g_dbus_connection_send_message", C.c_int, [P, P, C.c_int, P, P]), ("g_variant_new_parsed", P, None),
    ("g_dbus_connection_call_sync", P, [P] + [C.c_char_p] * 4 + [P, P, C.c_int, C.c_int, P, P])]:
    f = getattr(g, name); f.restype = result
    if args: f.argtypes = args

songs = [("Mangoes", "Band"), ("Typed", "Band"), ("Real <b>& co", "Net Band")]
index, position, since, playing = 0, 0.0, time.time(), True

def now(): return position + (time.time() - since if playing else 0)

def on_message(connection, m, incoming, _):
    global index, position, since, playing
    if not incoming or g.g_dbus_message_get_message_type(m) != 1 or g.g_dbus_message_get_path(m) != b"/org/mpris/MediaPlayer2": return m
    member, reply = g.g_dbus_message_get_member(m).decode(), g.g_dbus_message_new_method_reply(m)
    if member == "GetAll":
        title, artist = songs[index]
        body = "({'PlaybackStatus':<'%s'>,'Position':<int64 %d>,'Metadata':<{'xesam:title':<%r>,'xesam:artist':<[%r]>,'mpris:length':<uint64 60000000>}>},)" % (
            "Playing" if playing else "Paused", now() * 1e6, title, artist)
        g.g_dbus_message_set_body(reply, g.g_variant_new_parsed(C.c_char_p(body.encode())))
    else:
        print(member, flush=True)
        if member == "PlayPause": position, since, playing = now(), time.time(), not playing
        if member in ("Next", "Previous"): index, position, since = (index + (1 if member == "Next" else -1)) % 3, 0.0, time.time()
    g.g_dbus_connection_send_message(connection, reply, 0, None, None)
    return None

callback = C.CFUNCTYPE(P, P, P, C.c_int, P)(on_message)
bus = g.g_bus_get_sync(2, None, None)
g.g_dbus_connection_add_filter(bus, C.cast(callback, P), None, None)
name = g.g_variant_new_parsed(C.c_char_p(b"('org.mpris.MediaPlayer2.spotify', uint32 0)"))
g.g_dbus_connection_call_sync(bus, b"org.freedesktop.DBus", b"/org/freedesktop/DBus", b"org.freedesktop.DBus", b"RequestName", name, None, 0, -1, None, None)
time.sleep(float(sys.argv[1]))
