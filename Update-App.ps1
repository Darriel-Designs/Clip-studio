# Looks for a newer Clip Studio in the shared project (project.json: "repo": "owner/name" on GitHub) and installs it.
#   no switch   only checks, and says whether a newer version exists
#   -Apply      installs it. A snapshot of the current scripts is taken first, so it can be rolled back.
# Kept as they are: your clips, settings, socials, brand look, rules, logs and the tools folder.
# If this folder is a git checkout (you are the one making changes), the update is a plain "git pull" and is
# refused while you have unsaved changes of your own.
# Whoever can publish to the shared project decides what code this installs. Only connect to a project you trust.
# ASCII-only source.
param([switch]$Apply, [string]$ResultFile, [string]$ZipPath)     # -ZipPath: install from this zip instead of downloading (for testing)

. (Join-Path $PSScriptRoot 'Common.ps1')
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [update] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Done([bool]$available, [bool]$applied, [string]$message) {
    $r = @{ available = $available; applied = $applied; message = $message }
    if ($ResultFile) { Save-TextSafe $ResultFile ($r | ConvertTo-Json) } else { Write-Output $message }
    exit 0
}
# Never replaced by an update: what belongs to this user and this PC.
$keep = 'settings.json', 'socials.json', 'brand.json', 'project.json', 'postdrafts.json', 'postqueue.json', 'seen-clips.json', 'taste.json', 'picks.csv', 'posted-log.csv'
$keepDirs = 'tools', '_old', 'Feedback', '.git'

$proj = $null; try { $proj = Get-Content (Join-Path $PSScriptRoot 'project.json') -Raw | ConvertFrom-Json } catch { }
$repo = ([string]$proj.repo).Trim(); $branch = if ($proj.branch) { [string]$proj.branch } else { 'main' }
if (-not $ZipPath -and $repo -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { Done $false $false 'This copy of Clip Studio is not connected to a shared project yet, so there is nowhere to get updates from.' }
$local = ''; try { $local = ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'VERSION'))).Trim() } catch { }
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# ----- a git checkout: the maker's own copy -----
$git = @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1; if (-not $git -and -not (Test-ClipIsWindows)) { $git = [string](Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
if (-not $ZipPath -and $git -and (Test-Path (Join-Path $PSScriptRoot '.git')) -and (& $git -C $PSScriptRoot remote 2>$null)) {
    # M22: the branch this copy is ON (git rev-parse --abbrev-ref HEAD), so a copy on another branch than project.json's is compared with its own branch;
    # project.json's branch when the copy is detached (HEAD), git does not answer, or the shared project has no such branch.
    $here = ''; try { $here = ([string](& $git -C $PSScriptRoot rev-parse --abbrev-ref HEAD 2>$null)).Trim(); if ($LASTEXITCODE -ne 0) { $here = '' } } catch { $here = '' }
    if ($here -and $here -ne 'HEAD' -and $here -match '^[A-Za-z0-9._/-]+$' -and $here -ne $branch) {
        & $git -C $PSScriptRoot fetch --quiet origin $here 2>$null
        if ($LASTEXITCODE -eq 0) { $branch = $here }
    }
    & $git -C $PSScriptRoot fetch --quiet origin $branch 2>$null
    if ($LASTEXITCODE -ne 0) { Done $false $false 'Could not reach the shared project to check. It may be offline, or this PC is not signed in to GitHub.' }
    $behind = 0; try { $behind = [int](& $git -C $PSScriptRoot rev-list --count "HEAD..origin/$branch" 2>$null) } catch { }
    if ($behind -le 0) { Done $false $false "You are up to date (version $local)." }
    if (-not $Apply) { Done $true $false "A newer version is available ($behind change$(if ($behind -ne 1) { 's' }) behind). Press Install update to get it." }
    if (& $git -C $PSScriptRoot status --porcelain 2>$null) { Done $true $false 'There are changes on this PC that have not been saved to the project (committed). Save or undo them first, then update.' }
    & $git -C $PSScriptRoot pull --ff-only --quiet origin $branch 2>$null
    if ($LASTEXITCODE -ne 0) { Done $true $false 'The update could not be merged with the changes on this PC. Nothing was changed.' }
    Write-Log "updated by git pull ($behind changes)"
    Done $false $true 'Updated. Close and reopen Clip Studio to use the new version.'
}

# ----- a plain copy: everyone else -----
if (-not $ZipPath) {
    $remote = ''
    try { $remote = ([string](Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri "https://raw.githubusercontent.com/$repo/$branch/VERSION").Content).Trim() } catch { Done $false $false 'Could not reach the shared project to check. Try again when you are online.' }
    if (-not $remote -or $remote -le $local) { Done $false $false "You are up to date (version $local)." }
    if (-not $Apply) { Done $true $false "Version $remote is available (you have $local). Press Install update to get it." }
}
$work = Join-Path (Get-ClipTempDir) ("clipstudio-update-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $work | Out-Null
try {
    $zip = $ZipPath
    if (-not $zip) { $zip = Join-Path $work 'update.zip'; Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Uri "https://github.com/$repo/archive/refs/heads/$branch.zip" -OutFile $zip }
    $out = Join-Path $work 'x'; Expand-Archive -LiteralPath $zip -DestinationPath $out -Force
    # GitHub zips hold one top folder; a plain zip may not
    $src = $out; $tops = @(Get-ChildItem $out); if ($tops.Count -eq 1 -and $tops[0].PSIsContainer) { $src = $tops[0].FullName }
    if (-not (Test-Path (Join-Path $src 'Clip-Home.ps1'))) { Done $true $false 'The download did not look like Clip Studio, so nothing was changed.' }
    # every script in the update must at least be readable as a script before anything is replaced
    foreach ($f in (Get-ChildItem $src -Recurse -Filter *.ps1)) { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$e); if ($e.Count) { Done $true $false "The update has a broken script ($($f.Name)), so nothing was changed. Tell whoever published it." } }
    try { & (Join-Path $PSScriptRoot 'Save-Snapshot.ps1') -Note 'before update' | Out-Null } catch { Add-SilentError $_ }
    $n = 0
    foreach ($f in (Get-ChildItem $src -Recurse -File)) {
        $rel = $f.FullName.Substring($src.Length).TrimStart('\', '/'); $top = ($rel -split '[\\/]')[0]
        if ($keepDirs -contains $top -or ($rel -notmatch '[\\/]' -and $keep -contains $rel)) { continue }
        $dest = Join-Path $PSScriptRoot $rel; New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
        Copy-Item -LiteralPath $f.FullName -Destination $dest -Force; $n++
    }
    $new = ''; try { $new = ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'VERSION'))).Trim() } catch { }
    Write-Log "updated from $local to $new ($n files)"
    Done $false $true "Updated to version $new. Close and reopen Clip Studio to use it. The version before is saved under _old\snapshots if you want to go back."
} catch { Done $true $false "The update did not finish: $($_.Exception.Message). Nothing you made was touched." }
finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
