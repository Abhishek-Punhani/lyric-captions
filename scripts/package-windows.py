"""Makes dist/release/lyric-captions-windows.zip: the app, and Python's own runtime from python.org, unchanged."""
import hashlib, io, os, pathlib, sys, urllib.request, zipfile
URL = "https://www.python.org/ftp/python/3.14.11/python-3.14.11-embed-amd64.zip"
SHA = "52b9775fe08eb7344068fb2ea161482cd78fdccbbe921603271cd60aaaec5964"
root = pathlib.Path(__file__).resolve().parent.parent; out = root / "dist" / "release"; kept = root / "dist" / "python-windows.zip"
out.mkdir(parents=True, exist_ok=True)
if not kept.exists(): kept.write_bytes(urllib.request.urlopen(URL, timeout=60).read())
data = kept.read_bytes()
if hashlib.sha256(data).hexdigest() != SHA: kept.unlink(); sys.exit("Python's runtime is not the one we expect.")
files = {"app.pyw": "windows/app.pyw", "core.py": "linux/lyric-captions", "lyric-captions.ico": "windows/lyric-captions.ico", "lyric-captions.cmd": "windows/lyric-captions.cmd", "README.md": "windows/README.md", "LICENSE": "LICENSE",
         **{"extension/" + f: "extension/" + f for f in ("manifest.json", "background.js", "player.js")}}
with zipfile.ZipFile(out / "lyric-captions-windows.zip", "w", zipfile.ZIP_DEFLATED) as z:
    def put(name, data): i = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0)); i.compress_type = zipfile.ZIP_DEFLATED; z.writestr(i, data)
    for name, source in files.items(): put(name, (root / source).read_bytes())
    with zipfile.ZipFile(io.BytesIO(data)) as p:
        for n in p.namelist(): put("runtime/" + n, p.read(n))
print("made lyric-captions-windows.zip")
