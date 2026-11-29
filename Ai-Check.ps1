# The two checks of Your AI as an engine script (engine list item 38), run as jobs by Routes\settings.ps1 through Start-ClipJobChild. It replaces the page's own
# copied worker (Workers\Settings-Ai-Worker.ps1); the window asks the same two functions itself (Settings-Model.ps1 Invoke-SmAiTest and Invoke-SmSignInCheck).
#   -Do test    -SeatFile <json: kind, base, model, keyEnv, name>   asks that AI one short question (Invoke-AiSeat, 90 s); the seat file is removed once read
#   -Do signin  -Folder <the login's folder, '' = the usual> -Name <its name>   asks the Claude tool whether that login is signed in (Test-ClaudeLoginSignIn)
# Writes { Ok, Said } (and LoggedIn for signin) to -ResultFile; exit 0, or 2 for a -Do it does not know. -SettingsFile (or CLIPSTUDIO_SETTINGS_FILE, which the
# server sets for every child) points the engine at the settings.json the server uses; -LogFile gets the sign-in check's line, as the window logs it.
# Host-neutral: nothing here is Windows-only. Never run by a test against a real AI service: the tests point CLIP_CLAUDE_EXE at a file that is not there.
# ASCII-only source.
param([string]$Do = '', [string]$SeatFile = '', [string]$Folder = '', [string]$Name = '', [string]$ResultFile = '', [string]$SettingsFile = '', [string]$LogFile = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Settings-Model.ps1')
if ($SettingsFile) { $script:SettingsFile = $SettingsFile }
if (-not $env:TEMP) { $env:TEMP = [IO.Path]::GetTempPath() }      # as the server does: the engine's older lines join $env:TEMP
function Write-AcResult($o) { if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, ($o | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false))) } else { $o | ConvertTo-Json -Depth 4 } }
function Write-AcLog([string]$t) { if (-not $LogFile) { return }; try { [IO.File]::AppendAllText($LogFile, ('{0}  [web] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $t) + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false))) } catch { Add-SilentError $_ } }

if ($Do -eq 'test') {
    $seat = $null
    try { $seat = Get-Content -LiteralPath $SeatFile -Raw | ConvertFrom-Json } catch { Write-AcResult ([ordered]@{ Ok = $false; Said = 'No answer: the AI to test was not given.' }); exit 0 }
    finally { if ($SeatFile) { Remove-Item -LiteralPath $SeatFile -ErrorAction SilentlyContinue } }
    Write-AcResult (Invoke-SmAiTest $seat)
    exit 0
}
if ($Do -eq 'signin') {
    $res = Invoke-SmSignInCheck $Folder
    Write-AcLog "settings.logins-check : Claude logins: Check sign-in for ${Name}: $(if ($res.LoggedIn) { 'signed in' } else { 'not signed in' })"
    Write-AcResult $res
    exit 0
}
exit 2
