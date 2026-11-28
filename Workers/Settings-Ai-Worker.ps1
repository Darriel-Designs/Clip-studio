# The two checks of the Your AI view (Web\pages\settings), run as jobs by Routes\settings.ps1 through Start-ClipChild. Not a route file: it lives in Workers\ (a page's own child scripts),
# which Serve-Core.ps1 never loads. The engine has no script for these two; today they run inside the window (Clip-Ai.ps1 Test-Seat, and its Check sign-in button).
#   -Do test    -SeatFile <json: kind, base, model, keyEnv, name>   asks that AI one short question (Invoke-AiSeat, 90 s), as Test-Seat does
#   -Do signin  -Folder <the login's folder, '' = the usual>        asks the Claude tool whether that login is signed in (Test-ClaudeLoginSignIn)
# Writes { Ok, Said } (and LoggedIn for signin) to -ResultFile. -SettingsFile points the engine at the same settings.json the server uses.
# ASCII-only source.
param([string]$Do = '', [string]$SeatFile = '', [string]$Folder = '', [string]$Name = '', [string]$ResultFile = '', [string]$SettingsFile = '', [string]$LogFile = '')
$ErrorActionPreference = 'Stop'
$app = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $app 'Common.ps1')
if ($SettingsFile) { $script:SettingsFile = $SettingsFile }
if (-not $env:TEMP) { $env:TEMP = [IO.Path]::GetTempPath() }
function Write-SxResult($o) { [IO.File]::WriteAllText($ResultFile, ($o | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false))) }
function Write-SxLog([string]$t) { if (-not $LogFile) { return }; try { [IO.File]::AppendAllText($LogFile, ('{0}  [web] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $t) + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false))) } catch { } }

if ($Do -eq 'test') {
    # COPIED FROM Clip-Ai.ps1:192-202 (Test-Seat)
    $seat = Get-Content -LiteralPath $SeatFile -Raw | ConvertFrom-Json
    Remove-Item -LiteralPath $SeatFile -ErrorAction SilentlyContinue
    try {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $a = Invoke-AiSeat $seat 'You are a connection test. Reply with the single word READY.' @(@{ role = 'user'; content = 'Are you there?' }) 90
        $t = (([string]$a) -replace '\s+', ' ').Trim()
        Write-SxResult ([ordered]@{ Ok = $true; Said = "It answered in $([Math]::Round($sw.Elapsed.TotalSeconds, 1)) s: `"$($t.Substring(0, [Math]::Min(40, $t.Length)))`"" })
    } catch { Write-SxResult ([ordered]@{ Ok = $false; Said = "No answer: $((([string]$_.Exception.Message) -replace '\s+', ' '))" }) }
    exit 0
}
if ($Do -eq 'signin') {
    # COPIED FROM Clip-Ai.ps1:278-283 (the Check sign-in button)
    $res = Test-ClaudeLoginSignIn $Folder
    Write-SxLog "settings.logins-check : Claude logins: Check sign-in for ${Name}: $(if ($res.LoggedIn) { 'signed in' } else { 'not signed in' })"
    Write-SxResult ([ordered]@{ Ok = [bool]$res.LoggedIn; LoggedIn = [bool]$res.LoggedIn; Said = [string]$res.Said })
    exit 0
}
exit 2
