# TEST ONLY: run by Tests\Web-MacWalk-Tests.ps1 in a PowerShell 7 child of its own. It sets the per-test Mac seam in THIS process only, puts the stand-ins first on the PATH, loads Common.ps1
# and says, as one JSON line, what the engine's own lookups answer on a pretend Mac: which ffmpeg, python3, security, open, osascript and browser, and whether a stand-in ffmpeg and ffprobe run
# through the engine's own callers (Invoke-ClipFfmpeg for a still; `& (Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe'))` for a length). Nothing is installed, deleted or opened. ASCII only.
param([string]$Root, [string]$StandIns, [string]$Work, [string]$Log)
$ErrorActionPreference = 'Continue'
$env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'
$env:PATH = $StandIns + ';' + $env:SystemRoot + '\System32;' + $env:SystemRoot
$env:CLIPWALK_LOG = $Log; $env:CLIPWALK_PNG = (Join-Path $Work 'files\one.png'); $env:CLIP_TRASH_DIR = (Join-Path $Work 'trash'); $env:CLIP_BROWSER_EXE = (Join-Path $StandIns 'browser-standin.cmd')
$env:HOME = (Join-Path $Work 'home'); $env:USERPROFILE = $env:HOME
. (Join-Path $Root 'Common.ps1')
$o = [ordered]@{}
$o.isMac = [bool](Test-ClipIsMac); $o.toolName = (Get-ClipToolName 'ffmpeg'); $o.probeName = (Get-ClipToolName 'ffprobe')
$o.ffmpeg = [string](Get-ClipFfmpeg); $o.fullFfmpeg = [string](Get-FullFfmpeg); $o.python = [string](Find-ClipPython)
$o.security = [string](Get-ClipMacTool 'security'); $o.open = [string](Get-ClipMacTool 'open'); $o.osascript = [string](Get-ClipMacTool 'osascript'); $o.browser = [string](Get-ClipBrowserExe)
$o.streamlabs = [bool](Test-Path 'C:\Program Files\Streamlabs OBS\resources\app.asar.unpacked\node_modules\obs-studio-node\ffmpeg.exe')
$sff = [string](Get-Command ffmpeg -ErrorAction SilentlyContinue | Select-Object -First 1).Source; $o.standinFfmpeg = $sff
$out = Join-Path $Work 'logs\probe-still.png'; if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -ErrorAction SilentlyContinue }
$r = Invoke-ClipFfmpeg $sff @('-hide_banner', '-ss', '1', '-i', (Join-Path $Work 'in.mp4'), '-frames:v', '1', $out); $o.stillExit = $r.ExitCode; $o.stillMade = [bool](Test-Path -LiteralPath $out)
$len = ''; try { $len = [string](& (Join-Path (Split-Path $sff) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 (Join-Path $Work 'in.mp4') | Select-Object -First 1) } catch { $len = 'ERR ' + $_.Exception.Message }
$o.length = $len.Trim()
$o.testPathProbe = [bool](Test-Path -LiteralPath (Join-Path (Split-Path $sff) (Get-ClipToolName 'ffprobe')))      # false on a PC: Test-Path adds no .cmd (Image.ps1:368 and Resolve-Timeline.ps1:117 ask it this way)
$o | ConvertTo-Json -Compress
