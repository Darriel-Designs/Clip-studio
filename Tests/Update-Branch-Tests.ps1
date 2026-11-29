# Update-App.ps1's "Check for updates" on a git checkout (M22, the fresh review's finding 2): it compares the copy with the branch the copy is ON, and falls back to
# project.json's branch when the copy is detached. Everything is made up in a temp folder: a bare repository there is the shared project ("origin"), a seed checkout
# writes to it, and a second checkout is the copy that checks. No network (origin is a folder), no real remote, nothing of the app's own is touched, and only the CHECK
# runs (never -Apply). Run on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Update-Branch-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Update-Branch-Tests.ps1
# ASCII-only source.
$ubAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($ubAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "Check for updates on a git checkout, against the branch it is on (PowerShell $($PSVersionTable.PSVersion)):"

$ubGit = @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1      # where Update-App.ps1 looks on Windows
$ubTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-update-branch-tests-' + [Guid]::NewGuid().ToString('N'))
$ubExe = (Get-Process -Id $PID).Path
function Invoke-UbGit([string]$Dir, [string[]]$GitArgs) {
    $a = @('-c', 'core.autocrlf=false', '-c', 'user.name=Clip Studio test', '-c', 'user.email=test@example.invalid', '-c', 'init.defaultBranch=main', '-c', 'protocol.file.allow=always')
    if ($Dir) { $a += @('-C', $Dir) }
    $ErrorActionPreference = 'Continue'      # git's own notes on stderr are not failures; its exit code is
    $o = & $ubGit @($a + $GitArgs) 2>&1; if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed: $(@($o) -join ' ')" }
    return (@($o) -join "`n")
}
function Invoke-UbCheck([string]$Copy) {
    $res = Join-Path $ubTmp ('result-' + [Guid]::NewGuid().ToString('N') + '.json')
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $ubExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $Copy 'Update-App.ps1') + '" -ResultFile "' + $res + '"'
    $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(120000)) { try { $p.Kill() } catch { }; throw 'Update-App.ps1 did not end in 120 s' }
    if (-not (Test-Path -LiteralPath $res)) { throw "no result file (exit $($p.ExitCode)): $($o.Result) $($e.Result)" }
    return (Get-Content -LiteralPath $res -Raw | ConvertFrom-Json)
}
function Add-UbCommit([string]$Dir, [string]$What) { [IO.File]::AppendAllText((Join-Path $Dir 'change.txt'), "$What`n"); [void](Invoke-UbGit $Dir @('add', 'change.txt')); [void](Invoke-UbGit $Dir @('commit', '-q', '-m', $What)) }

if (-not $ubGit) { Skip 'no git where Update-App.ps1 looks for it on this PC: the check for updates on a checkout cannot be run' }
else {
    try {
        [void](New-Item -ItemType Directory -Force $ubTmp)
        $bare = Join-Path $ubTmp 'shared.git'; $seed = Join-Path $ubTmp 'seed'; $copy = Join-Path $ubTmp 'copy'
        [void](Invoke-UbGit '' @('init', '-q', '--bare', $bare))
        [void](Invoke-UbGit '' @('init', '-q', $seed))
        # the scripts the check needs (Update-App.ps1 and what Common.ps1 loads), project.json naming 'main' as today, VERSION
        foreach ($f in 'Update-App.ps1', 'Common.ps1', 'Platform.ps1', 'Image.ps1', 'Text.ps1', 'Vision.ps1', 'VERSION') { Copy-Item -LiteralPath (Join-Path $root $f) -Destination (Join-Path $seed $f) }
        [IO.File]::WriteAllText((Join-Path $seed 'project.json'), '{ "name": "Clip Studio", "repo": "example/clip-studio-test", "branch": "main" }')
        [IO.File]::WriteAllText((Join-Path $seed '.gitignore'), "*.log`n")
        [void](Invoke-UbGit $seed @('add', '.')); [void](Invoke-UbGit $seed @('commit', '-q', '-m', 'the start'))
        [void](Invoke-UbGit $seed @('remote', 'add', 'origin', $bare)); [void](Invoke-UbGit $seed @('push', '-q', 'origin', 'main'))
        [void](Invoke-UbGit $seed @('checkout', '-q', '-b', 'one')); Add-UbCommit $seed 'one, the first'; [void](Invoke-UbGit $seed @('push', '-q', 'origin', 'one'))
        [void](Invoke-UbGit '' @('clone', '-q', '-b', 'one', $bare, $copy))
        Add-UbCommit $seed 'one, the second'; [void](Invoke-UbGit $seed @('push', '-q', 'origin', 'one'))      # the shared project's 'one' is now 1 ahead of the copy; 'main' is behind it

        Check 'a copy on branch one (project.json says main) is told of the newer one on its own branch, not "up to date" from main' {
            $r = Invoke-UbCheck $copy
            if ($r.available -ne $true) { throw "available $($r.available): $($r.message)" }
            if ($r.applied -ne $false) { throw 'it applied an update on a check' }
            if ([string]$r.message -notmatch '^A newer version is available \(1 change behind\)\.') { throw "message: $($r.message)" }
            if ((Invoke-UbGit $copy @('rev-list', '--count', 'HEAD..origin/one')) -ne '1') { throw 'the copy itself moved: a check must change nothing' }
        }
        Check 'a detached copy falls back to project.json''s branch (main, which it is not behind): up to date' {
            [void](Invoke-UbGit $copy @('checkout', '-q', '--detach'))
            $r = Invoke-UbCheck $copy
            if ($r.available -ne $false -or [string]$r.message -notmatch '^You are up to date') { throw "available $($r.available): $($r.message)" }
        }
        Check 'a copy on a branch the shared project does not have falls back to project.json''s branch' {
            [void](Invoke-UbGit $copy @('checkout', '-q', '-b', 'only-here'))
            $r = Invoke-UbCheck $copy
            if ($r.available -ne $false -or [string]$r.message -notmatch '^You are up to date') { throw "available $($r.available): $($r.message)" }
        }
        Check 'a copy on main (what project.json names) is checked against main as before' {
            [void](Invoke-UbGit $seed @('checkout', '-q', 'main')); Add-UbCommit $seed 'main, newer'; [void](Invoke-UbGit $seed @('push', '-q', 'origin', 'main'))
            [void](Invoke-UbGit $copy @('checkout', '-q', '-B', 'main', 'origin/main'))
            $r = Invoke-UbCheck $copy
            if ($r.available -ne $true -or [string]$r.message -notmatch '^A newer version is available \(1 change behind\)\.') { throw "available $($r.available): $($r.message)" }
        }
    } catch { $script:fail++; Write-Output "  FAIL  the made-up shared project could not be set up  ->  $($_.Exception.Message)" }
    finally { try { Remove-Item -LiteralPath $ubTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
}

if ($ubAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
