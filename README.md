<p align="center"><a href="https://abhishek-punhani.github.io/lyric-captions/"><img src="docs/preview.jpg" alt="Lyric Captions: your music, captioned" width="860"></a></p>

<h1 align="center">Lyric Captions</h1>

<p align="center">Live lyrics for the song playing in Spotify, as one animated line over your other apps.<br>No window in the way. Free and open source, for <b>macOS</b>, <b>Windows</b> and <b>Linux</b>.</p>

<p align="center">
<a href="https://github.com/Abhishek-Punhani/lyric-captions/actions/workflows/ci.yml"><img src="https://github.com/Abhishek-Punhani/lyric-captions/actions/workflows/ci.yml/badge.svg" alt="Tests"></a>
<a href="https://github.com/Abhishek-Punhani/lyric-captions/releases/latest"><img src="https://img.shields.io/github/v/release/Abhishek-Punhani/lyric-captions" alt="Latest release"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License"></a>
</p>

<p align="center"><a href="https://abhishek-punhani.github.io/lyric-captions/">Website</a> · <a href="#install">Install</a> · <a href="#shortcuts">Shortcuts</a> · <a href="#if-something-is-wrong">Help</a> · <a href="#how-it-works">How it works</a></p>

<p align="center"><img src="docs/captions.gif" alt="Lyrics filling with colour word by word, with the English meaning underneath" width="720"><br><sub>Drawn by the Mac app. The song is made up.</sub></p>

<p align="center"><img src="docs/island.gif" alt="The island around a Mac's notch: moving bars, the time, the song name, and small lyrics with their English meaning" width="720"><br><sub>Or as an island around the notch, on a Mac.</sub></p>

<p align="center"><img src="docs/island-linux.gif" alt="The same island on Linux, hanging from the top edge of the screen" width="720"><br><sub>And on Linux, from the top edge of the screen. The islands are drawn by the apps; the desktops behind them are illustrations.</sub></p>

## What it does

- **One line, in time.** Each line appears as it is sung and fills with colour from word to word.
- **Out of the way.** It floats over your other apps, and clicks go through it.
- **English translation** in smaller letters below, made on your own computer.
- **English letters for Hindi.** होना था shows as "hona tha".
- **Change the song from any app** with a keyboard shortcut, or point at the lyrics to get previous, pause and next buttons.
- **Island at the top.** Small lyrics in a black island, with moving bars, the song and its time. Optional. It wraps around the notch on a Mac, and hangs from the top edge on Windows, Linux and displays without a notch. Point at it and it turns see-through. The song title and the buttons can be switched off.
- **Your look.** Size, colours, outline, animation, position and timing. Add your own font file. Put a colour or your own picture behind the words, with a border if you like.
- **Out of sight when paused.** The line goes away 10 seconds after you pause.
- **Private.** No account, no Spotify login, no statistics.

## Install

The same line works on macOS and Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.sh | sh
```

On Windows 10 or 11, open **PowerShell** and paste this instead:

```powershell
irm https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.ps1 | iex
```

It downloads the [latest release](https://github.com/Abhishek-Punhani/lyric-captions/releases/latest), compares its checksum, installs for your user only and starts the app. It never asks for a password. It needs no administrator rights. You can read the script first: [macOS and Linux](install.sh), [Windows](install.ps1).

### Then connect Chrome (once)

Skip this if you use Spotify's own app on Windows or Linux.

1. Open `chrome://extensions` and switch on **Developer mode** (top right).
2. Click **Load unpacked** and choose the `lyric-captions-extension` folder in your home folder. Leave that folder where it is.
3. Open or reload [open.spotify.com](https://open.spotify.com) and play a song.

### What works where

| | macOS 14 or later | Windows 10 or 11 | Linux |
|---|---|---|---|
| Spotify in Chrome | Yes, with the extension | Yes, with the extension | Yes, with the extension |
| Spotify's own app | No | Yes, nothing else needed | Yes, nothing else needed |
| Shortcuts | Yes | Yes | X11: yes. Wayland: run `lyric-captions setup-keys` once |
| Translation | macOS 26 or later | With [Ollama](https://ollama.com) and one model | With Ollama and one model |

Linux needs Python 3.9 or later and X11 or XWayland. If a system library is missing, the installer names it and prints the command for your distribution. More in the [Linux guide](linux/README.md) and the [Windows guide](windows/README.md).

### Make it yours

<p align="center"><img src="docs/looks.jpg" alt="Three looks: a blue panel with a gold border, a sunset picture with a white border, and an added font with a thin border" width="640"></p>

| | macOS: speech bubble > **Settings** | Linux: click the app's icon, or in a terminal |
|---|---|---|
| Island at the top | **Position** > In an island at the top, or **Island at the Top** in the menu | `lyric-captions set island on`, and `island_size` |
| Your own font (.ttf, .otf) | **Look** > Add Font… | `lyric-captions font FILE` |
| Colour behind the words | **Background and border** > Colour | `lyric-captions background "#1B2A6B"` |
| Your own picture | **Background and border** > Picture | `lyric-captions background FILE` |
| Border and round corners | **Background and border** | `lyric-captions set border 4`, `border_colour`, `corners` |

**On Windows** all of this is in the settings window: click **Lyric Captions** in the Start menu, or its icon near the clock. Added fonts must be `.ttf` there.

A picture is never stretched. If it is bigger than the panel, the rest is cut off: drag the frame in the settings to choose what shows. Fonts and pictures are copied into the app's own folder and stay on your computer.

The island always stays black, so the background and border are for the floating line. Its bars move while music plays, but do not follow the sound. On Linux it covers the middle of a top bar, such as GNOME's clock; `lyric-captions set island_top 34` moves it below.

### Update or remove

Run the install line again to update, then click the reload arrow on the extension in `chrome://extensions`. To remove it:

```sh
curl -fsSL https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.sh | sh -s uninstall
```

On Windows:

```powershell
$env:LYRIC_CAPTIONS_UNINSTALL=1; irm https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.ps1 | iex
```

Then remove **Lyric Captions Link** in `chrome://extensions`. Your settings and your own lyrics files stay; the script says where they are.

## Shortcuts

| Mac | Windows, Linux | What |
|---|---|---|
| ⌃⌥N | Ctrl+Alt+N | Next song |
| ⌃⌥B | Ctrl+Alt+B | Previous song |
| ⌃⌥P | Ctrl+Alt+P | Play or pause |
| ⌃⌥T | Ctrl+Alt+T | Translation on or off |
| ⌃⌥L | Ctrl+Alt+L | Lyrics on or off |

You can change all of them: on a Mac in **Settings**, on Windows and Linux in the settings window.

## Make it yours

**Mac:** click the speech bubble in the menu bar. **Settings** has the look, timing and shortcuts. **Move Captions** lets you drag the line anywhere.

<p align="center"><img src="docs/settings-linux.png" alt="The settings window on Linux: the song that is playing, a small screen on which you drag the lyrics, and the letters' font, size and colours" width="420"></p>

**Linux:** click **Lyric Captions** in your app menu to open the settings window. Changes show at once. You can also use commands:

```sh
lyric-captions set size 50
lyric-captions set y 0.1                 # 0 is the top of the screen, 1 is the bottom
lyric-captions set highlight "#00E5FF"
lyric-captions settings                  # everything you can change
```

**Your own lyrics:** a file named `Artist - Title.lrc` wins over the internet. On a Mac, use **Open My Lyrics Folder** in the menu. On Linux, use `~/.local/share/lyric-captions/lyrics`. On Windows, use `%LOCALAPPDATA%\lyric-captions\lyrics`.

## If something is wrong

| Problem | Try |
|---|---|
| No lyrics at all | Reload the Spotify tab. Then look at the menu bar menu (Mac) or run `lyric-captions status` (Linux): it says what the app sees. On Windows, the settings window says it at the top |
| No lyrics for one song | [LRCLIB](https://lrclib.net) may not have it. You can add it there, or use your own file |
| Lyrics early or late | Change the timing in Settings, on the Mac and on Linux |
| Clicking the icon on Linux shows nothing | Update to 0.3.0 or later: the icon opens the settings window |
| No translation on a Mac | It needs macOS 26, and Apple Intelligence or the language downloaded in System Settings > General > Language & Region > Translation Languages |
| Shortcuts do nothing | Another app may use the same keys. On Wayland, run `lyric-captions setup-keys` |
| Black strip behind the words on Linux | Switch on desktop effects (compositing) |
| `lyric-captions: command not found` | Use `~/.local/bin/lyric-captions`, or add that folder to your `PATH` |
| Nothing shows over a game on Windows | Use borderless full screen. Exclusive full screen hides every other window |
| Chrome refuses the extension | A work or school computer may block it |

Still stuck? [Open an issue](https://github.com/Abhishek-Punhani/lyric-captions/issues) with your system and what the status says.

## How it works

```mermaid
flowchart LR
  P["Spotify in Chrome"] -->|song, clock, play state| E["Chrome extension"]
  E <-->|this computer only| A["Lyric Captions"]
  D["Spotify's Linux app"] <-->|MPRIS| A
  W["Spotify's Windows app"] <-->|media controls| A
  A -->|title, artist, length| L["LRCLIB"]
  L -->|timed lyrics| A
  A --> S["One line on your screen"]
```

1. **What is playing?** The extension reads the song name, the clock and the play button on `open.spotify.com`. Spotify's Linux app reports the same through MPRIS, the standard way Linux players do, and its Windows app through Windows' own media controls.
2. **Find the words.** The app asks LRCLIB for timed lyrics and checks title, artist and length, so that you do not get another song's words. If there are several versions, one in English letters wins, then one in Hindi script that it can convert.
3. **Keep time.** Spotify's page shows whole seconds only. The app watches when the number changes and works out the position in between.
4. **Draw.** A clear window shows the line and lets clicks through. Lyrics only carry a time for each line, so the word-by-word colour is an estimate.
5. **Press buttons.** For next, previous and pause, the extension presses Spotify's own buttons.

### Privacy

- The extension runs on `open.spotify.com` only. It does not read your account, cookies, playlists or Spotify's lyrics.
- The link between extension and app stays on your computer (`127.0.0.1:47823`) and refuses every web page and every other extension.
- Title, artist and length go to lrclib.net. You can switch this off and use your own files.
- Translation runs on your computer. There are no statistics.

## Build it yourself

The Mac app needs Xcode or the Command Line Tools with a recent Swift 6. The Linux app is one Python file with nothing to build.

```sh
git clone https://github.com/Abhishek-Punhani/lyric-captions && cd lyric-captions
scripts/test.sh              # Mac tests
scripts/build-mac.sh         # dist/Lyric Captions.app
./linux/lyric-captions       # run on Linux
scripts/package.sh linux sums && Tests/linux/run.sh   # Linux tests, on a virtual screen
```

| Folder | What is in it |
|---|---|
| `Sources/LyricsCore` | Finding, choosing, timing and spelling lyrics |
| `Sources/CaptionsKit` | The Mac window, settings, translation and the link to Chrome |
| `linux/` | The Linux app. Its core also runs on Windows |
| `windows/` | The Windows window, shortcuts and tray icon |
| `extension/` | The Chrome extension |
| `docs/` | The website |

### What is tested

Every change runs the Mac tests, and installs and drives the Linux app on a virtual screen in Ubuntu, Debian, Fedora, Arch and openSUSE. The Windows app is installed and driven on GitHub's Windows Server 2022 and 2025 machines. All songs in the tests are invented.

**Not tested yet:** a home PC with Windows 10 or 11 and Spotify's own app, real Linux desktops (GNOME and KDE on Wayland in particular) and real Ollama models. Reports are welcome.

The Mac app is not notarized by Apple. The install line works without a warning; if you download the zip in a browser instead, macOS will ask you to approve the app in System Settings > Privacy & Security.

## Good to know

This is an independent hobby project for personal use. It is **not made, approved or sponsored by Spotify**, and a change to Spotify's web page can break it. Spotify is a trademark of Spotify AB. Song titles and lyrics belong to their owners; this repository contains none.

Thanks to [LRCLIB](https://lrclib.net) and everyone who adds lyrics to it.

[MIT License](LICENSE)
