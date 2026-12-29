# Lyric Captions installer for Windows 10 and 11. Needs no administrator rights.
#
#   irm https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.ps1 | iex
#   $env:LYRIC_CAPTIONS_UNINSTALL=1; irm https://raw.githubusercontent.com/Abhishek-Punhani/lyric-captions/main/install.ps1 | iex
#
# Options, as environment variables: LYRIC_CAPTIONS_VERSION=v0.4.0, LYRIC_CAPTIONS_NO_START=1
& {
    $ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $repo = 'https://github.com/Abhishek-Punhani/lyric-captions/releases'
    $app = Join-Path $env:LOCALAPPDATA 'Programs\Lyric Captions'
    $extension = Join-Path $env:USERPROFILE 'lyric-captions-extension'
    $shortcut = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Lyric Captions.lnk'
    $python = Join-Path $app 'runtime\python.exe'; $quiet = Join-Path $app 'runtime\pythonw.exe'; $main = Join-Path $app 'app.pyw'
    if ($env:LYRIC_CAPTIONS_URL) { $base = $env:LYRIC_CAPTIONS_URL } elseif ($env:LYRIC_CAPTIONS_VERSION) { $base = "$repo/download/$env:LYRIC_CAPTIONS_VERSION" } else { $base = "$repo/latest/download" }

    function OursIs($folder) { $m = Join-Path $folder 'manifest.json'; (Test-Path $m) -and ((Get-Content $m -Raw) -match '"Lyric Captions Link"') }
    function StopApp { # Only the copy in this folder.
        if (-not (Test-Path $python)) { return }
        $ErrorActionPreference = 'SilentlyContinue' # "Not running" is fine here.
        & $python $main quit 2>$null | Out-Null
        foreach ($i in 1..20) {
            $left = Get-Process pythonw, python -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith("$app\", 'OrdinalIgnoreCase') }
            if (-not $left) { return }; Start-Sleep -Milliseconds 250
        }
        $left | Stop-Process -Force
        Start-Sleep -Milliseconds 500
    }

    if ($env:LYRIC_CAPTIONS_UNINSTALL) {
        StopApp
        if (Test-Path $app) { Remove-Item $app -Recurse -Force }
        if (Test-Path $shortcut) { Remove-Item $shortcut }
        if (OursIs $extension) { Remove-Item $extension -Recurse -Force }
        Write-Host 'Removed Lyric Captions. Also remove "Lyric Captions Link" in chrome://extensions if you added it.'
        Write-Host "Your settings are still in $env:APPDATA\lyric-captions and your lyrics in $env:LOCALAPPDATA\lyric-captions"
        return
    }

    if ([Environment]::OSVersion.Version.Build -lt 17763) { throw 'Lyric Captions needs Windows 10 (version 1809) or later.' }
    if ((Test-Path $extension) -and -not (OursIs $extension)) { throw "$extension exists and is something else. Move it away and try again." }
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('lyric-captions-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $temp | Out-Null
    try {
        $name = 'lyric-captions-windows.zip'; $zip = Join-Path $temp $name
        Write-Host "Downloading $name"
        Invoke-WebRequest "$base/$name" -OutFile $zip -UseBasicParsing
        Invoke-WebRequest "$base/SHA256SUMS" -OutFile (Join-Path $temp 'sums') -UseBasicParsing
        $line = Get-Content (Join-Path $temp 'sums') | Where-Object { $_ -match "\s\*?$([regex]::Escape($name))$" }
        if (-not $line -or ($line -split '\s+')[0] -ne (Get-FileHash $zip -Algorithm SHA256).Hash) { throw 'The download is damaged (checksum does not match). Nothing was installed.' }
        $new = Join-Path $temp 'new'; Expand-Archive $zip $new
        $first = -not (Test-Path $app)
        StopApp
        if (Test-Path $app) { Remove-Item $app -Recurse -Force }
        New-Item -ItemType Directory (Split-Path $app) -Force | Out-Null
        New-Item -ItemType Directory $extension -Force | Out-Null
        Copy-Item (Join-Path $new 'extension\*') $extension -Force # Chrome loads it from here.
        Copy-Item $new $app -Recurse
        $s = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
        $s.TargetPath = $quiet; $s.Arguments = "`"$main`" open"; $s.WorkingDirectory = $app; $s.IconLocation = Join-Path $app 'lyric-captions.ico'; $s.Description = 'Lyrics of the playing song, over every window'; $s.Save()
    } finally { Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Host "Installed $app"
    Write-Host ''
    Write-Host "Spotify's Windows app: just play a song. Nothing else is needed."
    Write-Host 'Spotify in Chrome or Edge: open chrome://extensions, switch on Developer mode, click Load unpacked'
    Write-Host "and choose $extension. Then reload https://open.spotify.com."
    if (-not $env:LYRIC_CAPTIONS_NO_START) {
        $what = if ($first) { 'open' } else { 'run' } # The first time, show the settings, so that there is something to see.
        Start-Process $quiet -ArgumentList "`"$main`" $what" -WorkingDirectory $app
        Write-Host ''; Write-Host 'It is running: look for its icon near the clock. The Start menu opens its settings.'
    }
}
