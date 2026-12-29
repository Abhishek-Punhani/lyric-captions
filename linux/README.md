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

**Or use the pointer:** hold it over the lyrics or the island, and previous, pause and next buttons appear. `lyric-captions set buttons off` stops that. On Wayland a click made in the very moment the pointer arrives can land on the lyrics instead of the window below.

## Settings window
Click **Lyric Captions** in your app menu, or run `lyric-captions open`. It starts the app if needed. Font, colours, picture, border, position, island, shortcuts: everything is there, and changes show at once.

The window is a page that the app makes for this computer only; it opens in Chrome, Chromium, Brave, Edge or Vivaldi as a window of its own, or else in your browser.

## The same from a terminal

    lyric-captions set size 50
    lyric-captions set y 0.1            # 0 is the top, 1 is the bottom
    lyric-captions set highlight "#00E5FF"
    lyric-captions font MyFont.ttf      # your own font file, only for this app
    lyric-captions background photo.jpg # your own picture; or a colour such as "#1B2A6B", or none
    lyric-captions set picture_y 0.3    # which part of a big picture shows: 0 is the top, 1 the bottom
    lyric-captions set border 4         # pixels; also border_colour and corners
    lyric-captions set panel_width 0.5  # half of the screen; 0 fits the words
    lyric-captions settings             # everything you can change

### Island at the top

    lyric-captions set island on        # small lyrics at the top, with moving bars, the song and its time
    lyric-captions set island_size 18   # 10 to 40
    lyric-captions set island_top 34    # lower, if it covers your desktop's top bar
    lyric-captions set island_title off    # no song title
    lyric-captions set island_buttons off  # no buttons when you point at it
    lyric-captions set island off       # back to the floating line

Point at it and it turns see-through. Clicks go through it. The bars move while music plays, but do not follow the sound. Position, background and border are for the floating line only.

### Pictures and fonts
A picture is cut to fit, never stretched. JPEG needs the gdk-pixbuf library, which most desktops have; PNG always works.

## Translation
Linux has no built-in translator. Install [Ollama](https://ollama.com) and one model; the app finds it. It runs on your computer. Without it, lyrics still work.

## If something is wrong
* `lyric-captions status` says what the app sees.
* **Black strip behind the words:** switch on desktop effects (compositing).
* **"Missing system library":** run the installer; it prints the command for your distribution.
* `lyric-captions quit` stops it, and `lyric-captions remove-keys` takes the GNOME shortcuts away.
* Your own lyrics go in `~/.local/share/lyric-captions/lyrics` as `Artist - Title.lrc`.

Song title, artist and length go to lrclib.net to find lyrics (`set online off` stops that). Nothing else leaves the computer.
