#!/bin/sh
# Lyric Captions installer for macOS and Linux. Needs no administrator password.
#
#   curl -fsSL https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.sh | sh -s uninstall
#
# Options, as environment variables:
#   LYRIC_CAPTIONS_VERSION=v0.1.0   a certain release instead of the latest
#   LYRIC_CAPTIONS_NO_START=1       install without starting the app
set -eu

REPO="Abhishek-Punhani/lyric-captions"
EXTENSION="$HOME/lyric-captions-extension"

say()  { printf '%s\n' "$*"; }
fail() { printf 'Lyric Captions: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

if [ -n "${LYRIC_CAPTIONS_URL:-}" ]; then BASE="$LYRIC_CAPTIONS_URL"
elif [ -n "${LYRIC_CAPTIONS_VERSION:-}" ]; then BASE="https://github.com/$REPO/releases/download/$LYRIC_CAPTIONS_VERSION"
else BASE="https://github.com/$REPO/releases/latest/download"; fi

fetch() { # name of the release file
    say "Downloading $1"
    curl -fsSL --retry 2 -o "$TMP/$1" "$BASE/$1" || fail "could not download $BASE/$1"
    curl -fsSL --retry 2 -o "$TMP/SHA256SUMS" "$BASE/SHA256SUMS" || fail "could not download the checksums"
    wanted=$(awk -v f="$1" '$2 == f { print $1 }' "$TMP/SHA256SUMS")
    if have sha256sum; then got=$(sha256sum "$TMP/$1"); else got=$(shasum -a 256 "$TMP/$1"); fi
    [ -n "$wanted" ] && [ "$wanted" = "${got%% *}" ] || fail "the download is damaged (checksum does not match). Nothing was installed."
}

put_extension() { # folder that holds the new copy
    # Only replace a folder that is ours. Files are replaced in place, because Chrome loads them from here.
    if [ -e "$EXTENSION" ] && ! grep -q '"Lyric Captions Link"' "$EXTENSION/manifest.json" 2>/dev/null; then
        fail "$EXTENSION exists and is something else. Move it away and try again."
    fi
    mkdir -p "$EXTENSION"
    cp "$1/manifest.json" "$1/background.js" "$1/player.js" "$EXTENSION/"
}

drop_extension() {
    if grep -q '"Lyric Captions Link"' "$EXTENSION/manifest.json" 2>/dev/null; then
        rm -f "$EXTENSION/manifest.json" "$EXTENSION/background.js" "$EXTENSION/player.js"
        rmdir "$EXTENSION" 2>/dev/null || true
    fi
}

chrome_steps() {
    say ""
    say "Connect Chrome (once):"
    say "  1. Open chrome://extensions and switch on Developer mode (top right)."
    say "  2. Click Load unpacked and choose: $EXTENSION"
    say "  3. Open or reload https://open.spotify.com and play a song."
}

# ---------------------------------------------------------------- macOS

mac_folder() {
    if [ -n "${LYRIC_CAPTIONS_APPS:-}" ]; then APPS="$LYRIC_CAPTIONS_APPS"
    elif [ -w /Applications ]; then APPS=/Applications
    else APPS="$HOME/Applications"; fi
    APP="$APPS/Lyric Captions.app"
}

mac_quit() { # Ends only the copy that is being replaced.
    pids=$(ps -axo pid=,comm= | awk -v p="$APP/Contents/MacOS/LyricCaptions" '{ i = $1; sub(/^ *[0-9]+ /, ""); if ($0 == p) print i }')
    [ -z "$pids" ] || { kill $pids 2>/dev/null || true; sleep 1; }
}

mac_install() {
    major=$(sw_vers -productVersion | cut -d. -f1)
    [ "$major" -ge 14 ] || fail "needs macOS 14 or later."
    mac_folder
    fetch lyric-captions-mac.zip
    ditto -x -k "$TMP/lyric-captions-mac.zip" "$TMP/new"
    codesign --verify --strict --deep "$TMP/new/Lyric Captions.app" 2>/dev/null || fail "the app is damaged. Nothing was installed."
    put_extension "$TMP/new/extension"
    mkdir -p "$APPS"
    mac_quit
    rm -rf "$APP"
    ditto "$TMP/new/Lyric Captions.app" "$APP"
    say "Installed $APP"
    chrome_steps
    [ -n "${LYRIC_CAPTIONS_NO_START:-}" ] || { open "$APP"; say ""; say "It is running: look for the speech bubble in the menu bar."; }
}

mac_uninstall() {
    mac_folder; mac_quit
    rm -rf "$APP"; drop_extension
    say "Removed Lyric Captions. Also remove \"Lyric Captions Link\" in chrome://extensions."
    say "Your settings and saved lyrics are still in ~/Library/Containers/io.github.abhishek-punhani.lyric-captions"
}

# ---------------------------------------------------------------- Linux

BIN="$HOME/.local/bin/lyric-captions"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"

linux_packages() { # The command that installs what is missing, for this kind of Linux.
    if have apt-get; then echo "sudo apt install python3 libx11-6 libxfixes3 libxrandr2 libcairo2 libpangocairo-1.0-0 libglib2.0-0"
    elif have dnf; then echo "sudo dnf install python3 libX11 libXfixes libXrandr cairo pango glib2"
    elif have pacman; then echo "sudo pacman -S --needed python libx11 libxfixes libxrandr cairo pango glib2"
    elif have zypper; then echo "sudo zypper install python3 libX11-6 libXfixes3 libXrandr2 libcairo2 libpango-1_0-0 libgio-2_0-0"
    else echo "your package manager: Python 3.9+, libX11, libXfixes, libXrandr, Cairo, Pango and GLib"; fi
}

linux_install() {
    have python3 || fail "needs Python. Run: $(linux_packages)"
    python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' || fail "needs Python 3.9 or later."
    missing=$(python3 - <<'PY'
import ctypes
for n in ("libX11.so.6", "libXfixes.so.3", "libXrandr.so.2", "libcairo.so.2", "libpango-1.0.so.0", "libpangocairo-1.0.so.0", "libgobject-2.0.so.0", "libgio-2.0.so.0"):
    try: ctypes.CDLL(n)
    except OSError: print(n, end=" ")
PY
)
    [ -z "$missing" ] || fail "these system libraries are missing: $missing
Install them, then run this installer again:
  $(linux_packages)"
    fetch lyric-captions-linux.tar.gz
    mkdir "$TMP/new"; tar -xzf "$TMP/lyric-captions-linux.tar.gz" -C "$TMP/new"
    put_extension "$TMP/new/extension"
    mkdir -p "$(dirname "$BIN")" "$DATA/applications" "$DATA/icons/hicolor/scalable/apps"
    was_running=; [ -x "$BIN" ] && "$BIN" quit >/dev/null 2>&1 && was_running=1 && sleep 1
    cp "$TMP/new/lyric-captions" "$BIN.new"; chmod 755 "$BIN.new"; mv "$BIN.new" "$BIN"
    if grep -q '"open"' "$BIN"; then open=" open"; else open=; fi # Older releases have no settings window.
    cp "$TMP/new/lyric-captions.svg" "$DATA/icons/hicolor/scalable/apps/lyric-captions.svg"
    cat > "$DATA/applications/lyric-captions.desktop" <<D
[Desktop Entry]
Type=Application
Name=Lyric Captions
Comment=Lyrics of the playing song, over every window
Exec="$BIN"$open
Icon=lyric-captions
Terminal=false
Categories=AudioVideo;Audio;
D
    say "Installed $BIN"
    case ":$PATH:" in *":$HOME/.local/bin:"*) run=lyric-captions ;; *) run="$BIN" ;; esac
    say ""
    say "Spotify's Linux app: just play a song. Nothing else is needed."
    say "Spotify in Chrome or Chromium: follow the steps below."
    chrome_steps
    if [ "${XDG_SESSION_TYPE:-}" = wayland ]; then say ""; say "You use Wayland. For the keyboard shortcuts, run once:  $run setup-keys"; fi
    say ""
    if [ -n "${LYRIC_CAPTIONS_NO_START:-}" ] || [ -z "${DISPLAY:-}" ]; then
        say "Start it from your app menu, or with:  $run"
    else
        # The first time, show the settings window, so that there is something to see.
        if [ -n "$was_running" ]; then nohup "$BIN" >/dev/null 2>&1 & else nohup "$BIN"$open >/dev/null 2>&1 & fi
        say "It is running. Click Lyric Captions in your app menu for the settings."
    fi
}

linux_uninstall() {
    if [ -x "$BIN" ]; then "$BIN" quit >/dev/null 2>&1 || true; "$BIN" remove-keys >/dev/null 2>&1 || true; fi
    rm -f "$BIN" "$DATA/applications/lyric-captions.desktop" "$DATA/icons/hicolor/scalable/apps/lyric-captions.svg"
    drop_extension
    say "Removed Lyric Captions. Also remove \"Lyric Captions Link\" in Chrome if you added it."
    say "Your settings are still in ~/.config/lyric-captions and your lyrics in $DATA/lyric-captions"
}

main() {
    [ "$(id -u)" != 0 ] || [ -n "${LYRIC_CAPTIONS_ALLOW_ROOT:-}" ] || fail "run this as yourself, not with sudo."
    have curl || fail "needs curl."
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
    case "$(uname -s)" in Darwin) os=mac ;; Linux) os=linux ;; *) fail "runs on macOS and Linux only." ;; esac
    case "${1:-install}" in install) "${os}_install" ;; uninstall) "${os}_uninstall" ;; *) fail "unknown command: $1" ;; esac
}
main "$@" # Last line, so that a download cut short does nothing.
