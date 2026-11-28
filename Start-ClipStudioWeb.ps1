# Opens Clip Studio's web screens in a window of their own on Windows, installing nothing: starts the web server (Serve-ClipStudio.ps1) with no console window if it is
# not running yet, waits for its address, and opens that address in Microsoft Edge's app mode (--app=<address>: a window with no address bar, no tabs, no browser buttons).
# Edge ships with Windows 10 and 11. Started by Start-ClipStudioWeb.vbs, which runs this file itself with no window (a double-click on a .ps1 opens Notepad or a console).
# UNTESTED LIVE (11-28): written for the Mac build's framework; the owner starts it himself. This file is Windows-only on purpose (Edge's path, its app mode, CreateNoWindow);
# the server it starts is not. On a Mac see the builder's guide (web-page-builders-guide.md, "A window for it").
#   Start-ClipStudioWeb.ps1 [-Page <name>]
# ASCII-only source.
param([string]$Page = '')
$ErrorActionPreference = 'Stop'
$instance = 'main'
$info = Join-Path ([IO.Path]::GetTempPath()) "clipstudio-web-$instance.json"

function Get-RunningUrl {
    try { if (Test-Path -LiteralPath $info) { $j = [IO.File]::ReadAllText($info) | ConvertFrom-Json; if ($j.Url -and (Get-Process -Id ([int]$j.Pid) -ErrorAction SilentlyContinue)) { return [string]$j.Url } } } catch { }
    return $null
}

$url = Get-RunningUrl
if (-not $url) {
    # The server, under the same Windows PowerShell, with no window: its address appears in the instance file once it listens. Its output goes nowhere (it prints nothing more).
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = (Get-Process -Id $PID).Path; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $PSScriptRoot
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $PSScriptRoot 'Serve-ClipStudio.ps1') + '" -Instance ' + $instance
    [void][Diagnostics.Process]::Start($psi)
    $until = (Get-Date).AddSeconds(60)
    while (-not $url -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 250; $url = Get-RunningUrl }
    if (-not $url) { throw 'Clip Studio''s web server did not start within 60 seconds (see errors.log beside it).' }
}
if ($Page -cmatch '^[a-z][a-z0-9-]{0,30}$') { $url = $url + '&page=' + $Page }

# Edge: where Windows puts it (machine-wide, then for this user only). Its own profile folder keeps the app window apart from his browsing (no extensions, no tabs restored).
$edge = $null
foreach ($p in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA)) { if ($p) { $c = Join-Path $p 'Microsoft\Edge\Application\msedge.exe'; if (Test-Path -LiteralPath $c) { $edge = $c; break } } }
if (-not $edge) { throw 'Microsoft Edge was not found. Open this address in any browser instead: ' + $url }
$edgeProfile = Join-Path $env:LOCALAPPDATA 'ClipStudio\web-window'
[void](New-Item -ItemType Directory -Force $edgeProfile)
$psi = New-Object Diagnostics.ProcessStartInfo
$psi.FileName = $edge; $psi.UseShellExecute = $false
$psi.Arguments = '--app="' + $url + '" --user-data-dir="' + $edgeProfile + '" --window-size=1508,948 --no-first-run --no-default-browser-check'
[void][Diagnostics.Process]::Start($psi)
