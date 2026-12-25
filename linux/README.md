# Lyric Captions for Linux

One line of lyrics over every window, with English translation and shortcuts. For personal use. Not made or approved by Spotify.

## Install
```sh
curl -fsSL https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.sh | sh
```

* **Spotify's Linux app:** just play a song. Nothing else is needed.
* **Spotify in Chrome or Chromium:** open `chrome://extensions`, switch on **Developer mode**, click **Load unpacked** and choose `lyric-captions-extension` in your home folder. Reload the player.

You can also run `./lyric-captions` from this folder without installing anything.

To start it with your computer, add `~/.local/bin/lyric-captions` (as a full path) to your desktop's startup applications.

## Shortcuts
| Keys | What |
|---|---|
| Ctrl+Alt+N | Next song |
| Ctrl+Alt+B | Previous song |
| Ctrl+Alt+P | Play or pause |
| Ctrl+Alt+T | Translation on or off |
| Ctrl+Alt+L | Lyrics on or off |

On **Wayland** (Ubuntu and Fedora use it by default) an app may not listen for keys. Run `lyric-captions setup-keys` once: on GNOME it adds the shortcuts for you, elsewhere it prints what to add in your keyboard settings. Change one with, for example, `lyric-captions set next ctrl+alt+Right`.

## Look and position
Changes show at once:

    lyric-captions set size 50
    lyric-captions set y 0.1            # 0 is the top, 1 is the bottom
    lyric-captions set highlight "#00E5FF"
    lyric-captions settings             # everything you can change

## Translation
Linux has no built-in translator. Install [Ollama](https://ollama.com) and one model; the app finds it. It runs on your computer. Without it, lyrics still work.

## If something is wrong
* `lyric-captions status` says what the app sees.
* **Black strip behind the words:** switch on desktop effects (compositing).
* **"Missing system library":** run the installer; it prints the command for your distribution.
* `lyric-captions quit` stops it, and `lyric-captions remove-keys` takes the GNOME shortcuts away.
* Your own lyrics go in `~/.local/share/lyric-captions/lyrics` as `Artist - Title.lrc`.

Song title, artist and length go to lrclib.net to find lyrics (`set online off` stops that). Nothing else leaves the computer.
