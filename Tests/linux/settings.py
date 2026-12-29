"""Plays the settings window: gets the key the way a browser does, changes settings, and tries to get in without it."""
import http.client, json, os, re, struct, subprocess, sys, time, zlib
APP, OPENED = sys.argv[1:3]; bad = 0
def check(what, ok, more=""):
    global bad
    print(("PASS " if ok else "FAIL ") + what + ("" if ok else f": {more}")); bad |= not ok
host, once = re.findall(r"--app=http://([\d.:]+)/#(\S+)", open(OPENED).read())[-1]
def ask(path, body=None, key="", **headers):
    c = http.client.HTTPConnection(host, timeout=20); c.request("GET" if body is None else "POST", path, body, {"X-Key": key, **{k.replace("_", "-"): v for k, v in headers.items()}})
    r = c.getresponse(); return r.status, r.read()
SAVED = os.path.expanduser("~/.config/lyric-captions/config.json"); saved = lambda: json.load(open(SAVED))

status, page = ask("/"); check("serves the page", status == 200 and b"Lyric Captions" in page and once.encode() not in page)
check("a stranger gets nothing", [ask(p)[0] for p in ("/state", "/fonts", "/picture")] == [403] * 3 and ask("/set", '{"size":99}')[0] == ask("/quit", "")[0] == 403)
check("a page under another name gets nothing", ask("/", Host="example.com:80")[0] == 403)
status, key = ask("/start", "", once); key = key.decode(); check("the link gives the key", status == 200 and len(key) > 20)
check("but only once", ask("/start", "", once)[0] == 403)
s = json.loads(ask("/state", key=key)[1]); check("shows the song and the settings", s["song"] == "Mangoes · Band" and s["settings"]["size"] == 40 and s["playing"], s)
ask("/set", '{"size": 9999, "text": "red", "highlight": "#00FF00", "nonsense": 1}', key); check("saves changes and refuses nonsense", (saved()["size"], saved()["text"], saved()["highlight"], "nonsense" in saved()) == (160, "#FFFFFF", "#00FF00", False), saved())
check("refuses a shortcut that would block typing", ask("/set", '{"keys": {"next": "n"}}', key)[0] == 400 and saved()["keys"]["next"] == "ctrl+alt+n")
check("a page cannot name a file as picture", ask("/set", '{"background_picture": "../../x"}', key)[0] == 200 and saved()["background_picture"] == "")
fonts = json.loads(ask("/fonts", key=key)[1]); check("lists the fonts", len(fonts) > 3 and fonts[0] == "Sans", fonts)
part = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
png = b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 40, 30, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress((b"\0" + b"\x20\x60\xa0" * 40) * 30)) + part(b"IEND", b"")
status, r = ask("/picture", png, key, X_Name="../../..%2fmy%20photo.png"); check("takes a picture", status == 200 and saved()["background_picture"].endswith(".png"), r)
check("and gives it back", ask("/picture", key=key)[1][:8] == png[:8])
status, r = ask("/picture", b"no picture", key, X_Name="x.png"); check("explains a file that is no picture", status == 400 and b"could not be opened" in r, r)
status, r = ask("/font", b"no font", key, X_Name="x.ttf"); check("explains a file that is no font", status == 400 and b"not a font" in r, r)
left = [f for f in os.listdir(os.path.expanduser("~/.cache/lyric-captions")) if f.startswith("added-")]; check("leaves no copies behind", not left, left)
ask("/reset", "", key); check("reset takes the picture away", saved()["background_picture"] == "" and saved()["size"] == 40 and not os.listdir(os.path.expanduser("~/.local/share/lyric-captions/pictures")))
time.sleep(3.2); check("the app is fine", "lyrics found" in subprocess.run([APP, "status"], capture_output=True, text=True).stdout)
sys.exit(bad)
