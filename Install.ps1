# Sets Clip Studio up on a new PC. Run it once, from the Clip Studio folder:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Install.ps1
# It asks before each download. Nothing is installed outside this folder except two shortcuts
# (Start menu, and Startup so the hotkeys work after a restart).
#   -Yes         answer yes to every question
#   -NoDownload  skip the downloads (set up shortcuts and settings only)
#   -NoShortcuts add no shortcuts
# ASCII-only source.
param([switch]$Yes, [switch]$NoDownload, [switch]$NoShortcuts)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
function Say([string]$t) { Write-Host $t }
function Ask([string]$q) { if ($Yes) { return $true }; return ((Read-Host "$q (y/n)") -match '^\s*y') }
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

Say 'Clip Studio setup'; Say ''
if ($PSVersionTable.PSVersion.Major -lt 5) { Say 'Windows PowerShell 5.1 is needed (it comes with Windows 10 and 11).'; exit 1 }
foreach ($d in 'tools', 'tools\ffmpeg', 'tools\models', 'tools\fonts', 'tools\sounds', 'tools\work') { New-Item -ItemType Directory -Force (Join-Path $root $d) | Out-Null }

# 1. the video tool, with the speech filter built in
$ff = Get-ChildItem (Join-Path $root 'tools\ffmpeg') -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
if ($ff) { Say "[ready] Video tool: $($ff.FullName)" }
elseif ($NoDownload) { Say '[skip ] Video tool: not downloaded. Clips cannot be made until ffmpeg.exe is somewhere under tools\ffmpeg.' }
elseif (Ask 'Download the video tool (ffmpeg full build, about 260 MB, from the gyan.dev builds on GitHub)?') {
    $zip = Join-Path $env:TEMP 'clipstudio-ffmpeg.zip'
    Say '        downloading...'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/GyanD/codexffmpeg/releases/download/9.0.2/ffmpeg-9.0.2-full_build.zip' -OutFile $zip
    Say '        unpacking...'
    Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $root 'tools\ffmpeg') -Force; Remove-Item $zip -Force
    Say '[ready] Video tool installed. It is under the GPL licence; see its own LICENSE file in tools\ffmpeg.'
} else { Say '[skip ] Video tool: clips cannot be made without it.' }

# 2. the speech model, for captions and for finding moments by what is said
$model = Join-Path $root 'tools\models\ggml-small.en.bin'
if (Test-Path $model) { Say '[ready] Speech model.' }
elseif ($NoDownload) { Say '[skip ] Speech model: not downloaded. Clips are made without captions.' }
elseif (Ask 'Download the speech model (Whisper small, English, about 465 MB, from Hugging Face)?') {
    Say '        downloading...'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en.bin' -OutFile $model
    Say '[ready] Speech model installed.'
} else { Say '[skip ] Speech model: clips are made without captions.' }

# 3. your own settings, never overwritten
if (-not (Test-Path (Join-Path $root 'settings.json'))) { Copy-Item (Join-Path $root 'settings.example.json') (Join-Path $root 'settings.json'); Say '[ready] Settings created from the example.' } else { Say '[ready] Settings: yours are kept.' }

# 4. shortcuts
if ($NoShortcuts) { Say '[skip ] Shortcuts: not added.' }
elseif (Ask 'Add Clip Studio to the Start menu, and start its background part with Windows (needed for the hotkeys)?') {
    $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'; $ico = Join-Path $root 'Splitter\ClipSplitter.ico'
    $sh = New-Object -ComObject WScript.Shell
    foreach ($pair in @(@((Join-Path ([Environment]::GetFolderPath('Programs')) 'Clip Studio.lnk'), 'Clip-Home.ps1'), @((Join-Path ([Environment]::GetFolderPath('Startup')) 'Clip Studio.lnk'), 'ClipHotkeys.ps1'))) {
        $l = $sh.CreateShortcut($pair[0]); $l.TargetPath = $ps; $l.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $root $pair[1])`""
        $l.WorkingDirectory = $root; $l.WindowStyle = 7; if (Test-Path $ico) { $l.IconLocation = "$ico,0" }; $l.Save()
    }
    Say '[ready] Shortcuts added.'
} else { Say '[skip ] Shortcuts: open Clip Studio by running Clip-Home.ps1.' }

Say ''; Say 'What is ready on this PC:'; Say ''
try { & (Join-Path $root 'Check-Setup.ps1') } catch { Say "The setup check could not run: $($_.Exception.Message)" }
Say ''
Say 'Next: open Clip Studio from the Start menu. On Home, choose your AI and what you make, then design your look on the Brand tab.'
Say 'Not included, because their licences do not allow sharing: the GTA-style lettering for the WASTED ending. Put your own font file in tools\fonts if you want that ending.'
