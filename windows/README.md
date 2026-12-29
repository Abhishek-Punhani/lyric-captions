# Lyric Captions for Windows

One line of lyrics over every window, with English translation and shortcuts. For Windows 10 and 11. For personal use. Not made or approved by Spotify.

## Install
Open **PowerShell** from the Start menu, paste this line and press Enter:
```powershell
irm https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.ps1 | iex
```
It needs no administrator rights. It brings Python's official runtime along, in its own folder, so nothing else has to be installed. Run the line again to update.

* **Spotify's Windows app:** just play a song. Nothing else is needed.
* **Spotify in Chrome or Edge:** open `chrome://extensions`, switch on **Developer mode**, click **Load unpacked** and choose `lyric-captions-extension` in your user folder. Reload the player.

## Use
* **Settings:** click **Lyric Captions** in the Start menu, or its icon near the clock. Font, colours, picture, border, position, island and shortcuts are all there.
* **Shortcuts:** Ctrl+Alt+N next song, B previous, P play or pause, T translation, L lyrics on or off.
* **Buttons:** point at the lyrics or the island.
* **Island at the top:** point at it and it turns see-through. The song title and the buttons can be switched off.
* **Quit:** right-click the icon near the clock.
* **Start with Windows:** press Win+R, type `shell:startup`, and copy the Start menu shortcut into that folder.

## Good to know
* **Added fonts** must be TrueType (`.ttf`). Windows' drawing library cannot use most `.otf` files.
* **Translation** needs [Ollama](https://ollama.com) with one model. Lyrics work without it.
* **Games** in exclusive full screen hide every other window, this one too. Borderless full screen works.
* **A black box or no lyrics?** Right-click the icon near the clock and open **Settings**: the top says what the app sees.
* Your own lyrics go in `%LOCALAPPDATA%\lyric-captions\lyrics` as `Artist - Title.lrc`.

Song title, artist and length go to lrclib.net to find lyrics (you can switch that off). Nothing else leaves the computer.

## Remove
```powershell
$env:LYRIC_CAPTIONS_UNINSTALL=1; irm https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.ps1 | iex
```
