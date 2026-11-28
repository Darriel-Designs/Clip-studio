# Sends your changes to the shared project, so everyone gets them through "Check for updates".
#     powershell -NoProfile -ExecutionPolicy Bypass -File Publish-Update.ps1 -Note "what changed, in a few words"
# It runs the checks first and stops if any fail. Then it raises the version number, records the change
# (a git commit) and, if this folder is connected to the shared project, sends it there (a git push).
#   -NoPush   record the change on this PC only
# You need to be signed in to GitHub in git on this PC for the sending step. The script never signs in for you.
# ASCII-only source.
param([Parameter(Mandatory = $true)][string]$Note, [switch]$NoPush)

$root = $PSScriptRoot
. (Join-Path $root 'Platform.ps1')      # what this machine is (the PowerShell running now)
$git = @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1; if (-not $git -and -not (Test-ClipIsWindows)) { $git = [string](Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
if (-not $git) { Write-Output 'Git is not installed on this PC.'; exit 1 }
if (-not (Test-Path (Join-Path $root '.git'))) { Write-Output 'This folder is not under version control yet.'; exit 1 }

Write-Output 'Running the checks...'
$out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path $root 'Tests') 'Run-Tests.ps1')
if ($LASTEXITCODE -ne 0) { $out | Where-Object { $_ -match 'FAIL|passed' } | Write-Output; Write-Output 'Not published: fix the failing checks first.'; exit 1 }

$vf = Join-Path $root 'VERSION'; $old = ''; try { $old = ([IO.File]::ReadAllText($vf)).Trim() } catch { }
$day = Get-Date -Format 'yyyy.MM.dd'; $n = 1; if ($old -match "^$([regex]::Escape($day))\.(\d+)$") { $n = [int]$Matches[1] + 1 }
$new = "$day.$n"; [IO.File]::WriteAllText($vf, "$new`r`n", (New-Object Text.UTF8Encoding($false)))

& $git -C $root add -A
if (-not (& $git -C $root status --porcelain)) { Write-Output 'Nothing has changed since the last publish.'; exit 0 }
& $git -C $root commit -q -m "$Note" -m "Version $new"
if ($LASTEXITCODE -ne 0) { Write-Output 'The change could not be recorded.'; exit 1 }
Write-Output "Recorded as version $new."
if ($NoPush) { exit 0 }
if (-not (& $git -C $root remote)) { Write-Output 'This folder is not connected to a shared project yet, so it was recorded on this PC only.'; exit 0 }
& $git -C $root push -q
if ($LASTEXITCODE -eq 0) { Write-Output "Sent. Everyone gets version $new through Check for updates." } else { Write-Output 'Recorded here, but sending failed. Check that git is signed in to GitHub on this PC, then run: git push'; exit 1 }
