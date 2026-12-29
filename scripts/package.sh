#!/bin/bash
# Makes the release files in dist/release. Usage: scripts/package.sh [mac|linux|windows|sums]...   (default: all)
set -euo pipefail
cd "$(dirname "$0")/.."
export COPYFILE_DISABLE=1 # No "._" files in the archives.
out="$PWD/dist/release"; mkdir -p "$out"
[ $# -gt 0 ] || set -- mac linux windows sums
for part; do case "$part" in
    mac)
        scripts/build-mac.sh
        t=$(mktemp -d); ditto "dist/Lyric Captions.app" "$t/Lyric Captions.app"; cp -R extension "$t/extension"
        rm -f "$out/lyric-captions-mac.zip"; ditto -c -k --norsrc "$t" "$out/lyric-captions-mac.zip"; rm -rf "$t" ;;
    linux)
        # Leave the name of whoever builds it out of the archive.
        if tar --version | grep -q bsdtar; then plain=(--uid 0 --gid 0 --uname root --gname root); else plain=(--owner=root:0 --group=root:0); fi
        t=$(mktemp -d); cp linux/lyric-captions linux/lyric-captions.svg LICENSE "$t/"; cp linux/README.md "$t/"; cp -R extension "$t/extension"
        tar "${plain[@]}" -czf "$out/lyric-captions-linux.tar.gz" -C "$t" lyric-captions lyric-captions.svg LICENSE README.md extension; rm -rf "$t" ;;
    windows) python3 scripts/package-windows.py ;;
    sums)
        cd "$out"; if command -v sha256sum >/dev/null; then sha256sum lyric-captions-*; else shasum -a 256 lyric-captions-*; fi > SHA256SUMS; cat SHA256SUMS ;;
esac; done
