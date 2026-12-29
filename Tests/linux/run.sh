#!/bin/bash
# Installs Lyric Captions the way a user does, then drives it on a virtual screen with a pretend Spotify.
# Runs in two halves that do not need each other: run.sh 1, run.sh 2, or both without a number.
# Needs: bash curl python3 Xvfb dbus-daemon libXtst, and the libraries the app itself uses. Uses no network.
set -u
half="${1:-all}"
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../.." && pwd)"
W="$(mktemp -d)"; cd "$W"; failed=0; started=()
trap 'kill "${started[@]}" 2>/dev/null; rm -rf "$W"' EXIT
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: wanted '$3', got '$2'"; failed=1; fi; }
part() { [ "$half" = all ] || [ "$half" = "$1" ]; }
running() { for p in /proc/[0-9]*; do tr "\0" " " < "$p/cmdline" 2>/dev/null | grep -q "^[^ ]*python3* $app" && echo "${p#/proc/}"; done 2>/dev/null; }
has() { case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: '$3' is not in '$2'"; failed=1 ;; esac; }

export HOME="$W/home" XDG_RUNTIME_DIR="$W/run" DISPLAY=:97 PYTHONDONTWRITEBYTECODE=1 LYRIC_CAPTIONS_ALLOW_ROOT=1 LYRIC_CAPTIONS_NO_START=1
export CAPTIONS_LRCLIB=http://127.0.0.1:8081 CAPTIONS_OLLAMA_PORT=8082 LYRIC_CAPTIONS_URL="file://$repo/dist/release"
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_SESSION_TYPE XDG_CURRENT_DESKTOP
mkdir -p home "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
app="$HOME/.local/bin/lyric-captions"; own="$HOME/.local/share/lyric-captions/lyrics"

echo "--- installer"
sh < "$repo/install.sh" > install.log 2>&1; check "installs" $? 0
check "the app is there" "$([ -x "$app" ] && echo yes)" yes
check "the extension is there" "$(ls "$HOME/lyric-captions-extension" | tr '\n' ' ')" "background.js manifest.json player.js "
sh < "$repo/install.sh" > install.log 2>&1; check "installs again over itself" $? 0
mkdir bad; cp "$repo"/dist/release/* bad/; echo x >> bad/lyric-captions-linux.tar.gz; before=$(cksum < "$app")
LYRIC_CAPTIONS_URL="file://$W/bad" sh < "$repo/install.sh" > bad.log 2>&1; check "refuses a damaged download" $? 1
check "and leaves the app alone" "$(cksum < "$app")" "$before"

echo "--- app"
mkdir -p "$own"
printf '[00:01.00]आज सुबह मैं बाज़ार गया\n[00:04.00]और दो किलो आम लाया\n[00:20.00]बस\n' > "$own/Band - Mangoes.lrc"
printf '[00:00.50]khidki ke paas baith kar chai peeta hoon main\n' > "$own/Band - Typed.lrc"
Xvfb "$DISPLAY" -screen 0 1600x900x24 >/dev/null 2>&1 & started+=($!)
dbus-daemon --session --print-address=1 --nofork > bus 2>/dev/null & started+=($!)
sleep 1.5; export DBUS_SESSION_BUS_ADDRESS="$(head -1 bus)"
python3 "$here/services.py" & started+=($!)
python3 "$here/player.py" 200 > player.log & started+=($!)
sleep 1; "$app" > app.log 2>&1 & pid=$!; started+=($pid); sleep 4
if part 1; then
has "finds the song and its lyrics" "$("$app" status)" "Mangoes · Band: lyrics found"
has "is over every window and lets clicks through" "$(python3 "$here/window.py")" "top click-through"
fi
mkdir browser; printf '#!/bin/sh\necho "$@" >> "%s/opened"\n' "$W" > browser/google-chrome; chmod +x browser/google-chrome; export PATH="$W/browser:$PATH"
if part 1; then
"$app" >/dev/null 2>&1; check "a second start opens the settings window" "$? $(grep -c -- '--app=http://127.0.0.1:' opened)" "0 1"
check "and starts no second app" "$(running | wc -l | tr -d " ")" 1
has "the app icon opens it too" "$(cat "$HOME/.local/share/applications/lyric-captions.desktop")" 'lyric-captions" open'
python3 "$here/settings.py" "$app" "$W/opened" || failed=1
python3 "$here/keys.py" Control_L Alt_L n; sleep 2
has "Ctrl+Alt+N is next" "$(cat player.log)" Next; has "and the lyrics change" "$("$app" status)" "Typed · Band: lyrics found"
python3 "$here/keys.py" Caps_Lock; python3 "$here/keys.py" Control_L Alt_L p; sleep .6; python3 "$here/keys.py" Caps_Lock
has "Ctrl+Alt+P pauses, with Caps Lock on" "$(cat player.log)" PlayPause; "$app" play-pause >/dev/null
python3 "$here/mouse.py" player.log X11 || failed=1
low=$(python3 "$here/window.py"); "$app" set y 0.2 >/dev/null; sleep 1; high=$(python3 "$here/window.py")
check "a changed position shows at once" "$([ "${high##*y=}" -lt "${low##*y=}" ] && echo higher)" higher
"$app" set island on >/dev/null; sleep 1; has "the island opens at the top edge" "$(python3 "$here/window.py" shown)" "top click-through y=0"
"$app" play-pause >/dev/null; sleep 11.5; check "and goes away 10 seconds after a pause" "$(python3 "$here/window.py" shown)" ""
"$app" play-pause >/dev/null; "$app" set island off >/dev/null
"$app" next >/dev/null; sleep 3; has "finds lyrics online" "$("$app" status)" "Real <b>& co · Net Band: lyrics found"
echo '{broken' > "$HOME/.config/lyric-captions/config.json"; sleep 1; has "survives a broken settings file" "$("$app" status)" "lyrics found"
stranger=$(python3 - <<'PY'
import socket
s = socket.create_connection(("127.0.0.1", 47823), 3)
s.sendall(b"GET / HTTP/1.1\r\nHost: x\r\nOrigin: https://example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n")
print(s.recv(100).split(b"\r\n")[0].decode())
PY
); has "a web page cannot connect" "$stranger" 403

python3 "$here/panel.py" "$app" || failed=1

fi
if part 2; then
echo "--- buttons the Wayland way"
"$app" quit > /dev/null; sleep 1
XDG_SESSION_TYPE=wayland "$app" > app2.log 2>&1 & pid=$!; started+=($pid); sleep 4
"$app" set y 0.9 >/dev/null; "$app" next >/dev/null; sleep 3
python3 "$here/mouse.py" player.log Wayland || { failed=1; cat app2.log; }
"$app" set island on >/dev/null; sleep 1; python3 "$here/mouse.py" player.log "the island" || failed=1

echo "--- Chrome drops the link while the song is paused"
"$app" quit >/dev/null; sleep 1
DBUS_SESSION_BUS_ADDRESS=unix:path=/nowhere "$app" > app3.log 2>&1 & pid=$!; started+=($pid); sleep 1.5
python3 "$here/reconnect.py" || { failed=1; cat app3.log; }

echo "--- app icon"
"$app" quit >/dev/null; sleep 1; "$app" open; sleep 1; sleep 3; has "it starts the app" "$("$app" status)" "lyrics found"
check "and opens the window" "$(tail -1 opened | grep -c -- '--app=http')" 1
if [ -n "${CHROME:-}" ]; then W_OPENED="$W/opened" node "$here/browser.mjs" "$app" || failed=1; fi
"$app" quit >/dev/null; sleep 1
DISPLAY=:55 "$app" open 2> fail.log; has "a failed start says why" "$? $(cat fail.log)" "1 Lyric Captions could not start."
"$app" open; sleep 1; pid=$(running | head -1)

else pid=$(running | head -1); fi

echo "--- uninstall"
sh -s uninstall < "$repo/install.sh" > un.log 2>&1; check "uninstalls" $? 0; sleep 1
kill -0 $pid 2>/dev/null; check "the app has stopped" $? 1
check "nothing of ours is left in the app folders" "$(ls "$app" "$HOME/lyric-captions-extension" "$HOME/.local/share/applications/lyric-captions.desktop" 2>/dev/null)" ""
check "your own lyrics are kept" "$(ls "$own" | wc -l | tr -d ' ')" 2
[ $failed = 0 ] || { echo "--- app said"; cat app.log; }
exit $failed
