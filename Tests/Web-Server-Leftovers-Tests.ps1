# The web server's leftovers (Mac finish plan M3, 11-29): four small things the server had left open.
#   1. The add-sound upload stores into CLIP_SOUNDS_DIR when it is set, outside the tests too (Serve-Core.ps1 Get-ClipUploadDir; it stored into tools/sounds whatever the variable said).
#   2. $ClipShared.JobStops (a job's stop-file name, kept per process id) is cleared when the job ends by itself, and a stop file nobody consumed is deleted (Serve-Core.ps1
#      Clear-ClipJobStop, run by Update-ClipJobState; Routes\jobs.ps1 also removes a stale one before it starts a job of the same name).
#   3. (a reading, no check: the report lists every $env:TEMP use in the files the server loads.)
#   4. On start, ONE plain line when ffmpeg or ffprobe is not where the engine looks (Serve-Core.ps1 Get-ClipToolsMissingLine, printed by Serve-ClipStudio.ps1 after the address).
# Items 1, 2 and 4 are checked in a CHILD PowerShell that loads Serve-Core.ps1 the way the server's main thread does, so nothing set here (the pretend Mac, the empty PATH, the
# folder variable) can reach this run or any later test. Item 4 runs the engine's own Mac lookup through the PER-TEST seam (CLIP_PLATFORM=mac with CLIP_PLATFORM_TEST=1, set in
# the child only) with an EMPTY test PATH and the app's tools folder pointed at an empty folder; "a Mac has no Streamlabs OBS folder" is a stand-in too (Get-ClipFfmpeg looks for
# the Windows path on every machine, and this PC has Streamlabs). Item 1 is also proved end to end: a real server (no -TestHooks, no seam), started with CLIP_SOUNDS_DIR in its
# environment, takes one upload and the bytes arrive in that folder. Everything is made up in a temp folder; no AI, no window, no real post, nothing the owner would see.
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Server-Leftovers-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The web server's leftovers (PowerShell $($PSVersionTable.PSVersion)):"
$slTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-leftovers-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $slTmp)
$slExe = (Get-Process -Id $PID).Path
$slServer = Join-Path $root 'Serve-ClipStudio.ps1'

function Test-SlSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
# Runs $Body in a child PowerShell (the same one this test runs under) that has loaded Serve-Core.ps1 as the server's main thread does. Say 'name' 'value' in the body prints
# a line name=value; the answer is a hashtable of them. A child that fails says why.
function Invoke-SlChild([string]$Name, [string]$Body) {
    $set = Join-Path $slTmp "$Name-settings.json"; [IO.File]::WriteAllText($set, '{}'); $seen = Join-Path $slTmp "$Name-seen.json"; [IO.File]::WriteAllText($seen, '{}')
    $pre = @"
`$ErrorActionPreference = 'Stop'
`$root = '$($root -replace "'", "''")'
`$tmp = '$($slTmp -replace "'", "''")'
`$ClipShared = [hashtable]::Synchronized(@{ Root = `$root; Boot = (Join-Path `$root 'Serve-Core.ps1'); TestHooks = `$false; Forms = [hashtable]::Synchronized(@{}); Jobs = [hashtable]::Synchronized(@{})
    Lock = (New-Object Object); Stop = `$false; LogFile = '$((Join-Path $slTmp "$Name.log") -replace "'", "''")'; SettingsFile = '$($set -replace "'", "''")'; SeenFile = '$($seen -replace "'", "''")'
    HostExe = (Get-Process -Id `$PID).Path; Instance = 'sl'; Seams = [hashtable]::Synchronized(@{}) })
. `$ClipShared.Boot
function Say([string]`$k, `$v) { Write-Output ('SL ' + `$k + '=' + [string]`$v) }
"@
    $f = Join-Path $slTmp "$Name.ps1"; [IO.File]::WriteAllText($f, $pre + "`r`n" + $Body, (New-Object Text.UTF8Encoding($false)))
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $slExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    foreach ($n in 'CLIP_PLATFORM', 'CLIP_PLATFORM_TEST', 'CLIP_SOUNDS_DIR') { if ($psi.EnvironmentVariables.ContainsKey($n)) { $psi.EnvironmentVariables.Remove($n) } }      # the child starts as the app does; its body sets what it needs
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $f + '"'
    $p = [Diagnostics.Process]::Start($psi); $e = $p.StandardError.ReadToEndAsync(); $o = $p.StandardOutput.ReadToEndAsync()
    if (-not $p.WaitForExit(240000)) { try { $p.Kill() } catch { }; throw "the child $Name did not finish in 240 s" }
    $out = $o.Result; $h = @{}
    foreach ($l in ($out -split "`r?`n")) { $m = [regex]::Match($l, '^SL ([A-Za-z0-9_]+)=(.*)$'); if ($m.Success) { $h[$m.Groups[1].Value] = $m.Groups[2].Value } }
    if ($p.ExitCode -ne 0) { throw "the child $Name ended with $($p.ExitCode): $($e.Result) $out" }
    return $h
}

# ---------- 1. the add-sound upload follows CLIP_SOUNDS_DIR ----------
Check 'item 1: the sounds upload folder is CLIP_SOUNDS_DIR when it is set, and the app''s own tools/sounds when it is not; other uploads are untouched by the variable' {
    $h = Invoke-SlChild 'i1' @'
$d = Join-Path $tmp 'sounds-from-env'
$app = Join-Path $tmp 'app-i1'; [void](New-Item -ItemType Directory -Force $app); $script:CoreRoot = $app
$route = @{ Seam = 'SoundsDir'; Folder = 'tools/sounds' }; $logo = @{ Seam = ''; Folder = 'uploads/logo' }
$env:CLIP_SOUNDS_DIR = $d
Say withEnv (Get-ClipUploadDir $route); Say madeIt ([IO.Directory]::Exists($d)); Say logoWithEnv (Get-ClipUploadDir $logo)
$env:CLIP_SOUNDS_DIR = $null
Say noEnv (Get-ClipUploadDir $route)
$env:CLIP_SOUNDS_DIR = ''
Say emptyEnv (Get-ClipUploadDir $route)
Say app $app
'@
    $d = Join-Path $slTmp 'sounds-from-env'; $app = Join-Path $slTmp 'app-i1'
    Test-SlSame $h.withEnv ([IO.Path]::GetFullPath($d)) 'with CLIP_SOUNDS_DIR set'
    Test-SlSame $h.madeIt 'True' 'the folder is made'
    Test-SlSame $h.noEnv ([IO.Path]::GetFullPath((Join-Path (Join-Path $app 'tools') 'sounds'))) 'without the variable'
    Test-SlSame $h.emptyEnv $h.noEnv 'an empty variable is the same as none'
    Test-SlSame $h.logoWithEnv ([IO.Path]::GetFullPath((Join-Path (Join-Path $app 'uploads') 'logo'))) 'another upload, with the sounds variable set'
}
Check 'item 1, end to end: a real server (no test hooks, no seam) with CLIP_SOUNDS_DIR in its environment stores one uploaded WAV in that folder, byte for byte, and nothing in the app''s tools/sounds' {
    $sd = Join-Path $slTmp 'e2e-sounds'; $recs = Join-Path $slTmp 'e2e-recs'; [void](New-Item -ItemType Directory -Force $sd, $recs)
    if ($sd -notlike "$([IO.Path]::GetTempPath())*") { throw 'the sounds folder is not under the temp folder' }
    $appSounds = Join-Path (Join-Path $root 'tools') 'sounds'; $before = $(if (Test-Path -LiteralPath $appSounds) { @(Get-ChildItem -LiteralPath $appSounds -File | ForEach-Object { $_.Name }) -join '|' } else { '<none>' })
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12); $set = Join-Path $slTmp "e2e-set-$tag.json"; [IO.File]::WriteAllText($set, '{}'); $seen = Join-Path $slTmp "e2e-seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $slTmp "e2e-log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $slExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['CLIP_SOUNDS_DIR'] = $sd
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $slServer, '-PrintUrl', '-Recordings', $recs, '-Instance', "sl-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log)
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync()
    try {
        $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
        if (-not $t.Result.StartsWith('URL ')) { throw "the server's first line was not its address: $($t.Result)" }
        $u = [Uri]$t.Result.Substring(4); $port = $u.Port; $tok = ($u.Query -replace '^\?t=', '')
        $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = 60000; $c.Connect([Net.IPAddress]::Loopback, $port)
        try { $st = $c.GetStream(); $q = [Text.Encoding]::ASCII.GetBytes("GET /?t=$tok HTTP/1.1`r`nHost: 127.0.0.1:$port`r`nConnection: close`r`n`r`n"); $st.Write($q, 0, $q.Length); $page = (New-Object IO.StreamReader($st)).ReadToEnd() } finally { $c.Close() }
        $m = [regex]::Match($page, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
        $wav = New-Object byte[] 64; $a = [Text.Encoding]::ASCII; [Array]::Copy($a.GetBytes('RIFF'), 0, $wav, 0, 4); [Array]::Copy([BitConverter]::GetBytes([int]56), 0, $wav, 4, 4); [Array]::Copy($a.GetBytes('WAVEfmt '), 0, $wav, 8, 8); for ($i = 20; $i -lt 64; $i++) { $wav[$i] = [byte](($i * 7) % 256) }
        $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = 60000; $c.Connect([Net.IPAddress]::Loopback, $port)
        try {
            $st = $c.GetStream()
            $lines = @('POST /api/editor/addsound HTTP/1.1', "Host: 127.0.0.1:$port", 'Connection: close', "Content-Length: $($wav.Length)", "Cookie: cs_token=$tok", "Origin: http://127.0.0.1:$port", "X-Clip-Form: $($m.Groups[1].Value)", 'Content-Type: application/octet-stream', 'X-Clip-Name: leftover.wav')
            $q = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $st.Write($q, 0, $q.Length); $st.Write($wav, 0, $wav.Length)
            $ans = (New-Object IO.StreamReader($st)).ReadToEnd()
        } finally { $c.Close() }
        $status = [int](($ans -split ' ')[1]); Test-SlSame $status 200 "the upload answered ($ans)"
    } finally { if (-not $p.HasExited) { try { $p.Kill(); [void]$p.WaitForExit(5000) } catch { } } }
    $f = Join-Path $sd 'leftover.wav'; if (-not (Test-Path -LiteralPath $f)) { throw "the file is not in CLIP_SOUNDS_DIR ($(@(Get-ChildItem -LiteralPath $sd -File | ForEach-Object { $_.Name }) -join ', '))" }
    $got = [IO.File]::ReadAllBytes($f); Test-SlSame $got.Length 64 'stored length'; for ($i = 0; $i -lt 64; $i++) { if ($got[$i] -ne $wav[$i]) { throw "byte $i differs" } }
    $after = $(if (Test-Path -LiteralPath $appSounds) { @(Get-ChildItem -LiteralPath $appSounds -File | ForEach-Object { $_.Name }) -join '|' } else { '<none>' })
    Test-SlSame $after $before "the app's own tools/sounds changed"
}

# ---------- 2. .JobStops is cleared when a job ends by itself ----------
Check 'item 2: a job that takes a stop file and ends by itself is cleared from JobStops, a stale stop file is removed before it starts, an unconsumed one after it ends; a job still running keeps its entry' {
    $h = Invoke-SlChild 'i2' @'
$app = Join-Path $tmp 'app-i2'; [void](New-Item -ItemType Directory -Force $app); $script:CoreRoot = $app
[IO.File]::WriteAllText((Join-Path $app 'tiny.ps1'), "param([string]`$StopFile)`nexit 0`n")
[IO.File]::WriteAllText((Join-Path $app 'slow.ps1'), "param([string]`$StopFile)`nStart-Sleep -Seconds 120`n")
function New-Rec($r, [string]$id) { return [hashtable]::Synchronized(@{ Id = $id; Kind = 'test.job'; Key = ''; Page = 'test'; Process = $r.Process; Pid = $r.Process.Id; ResultFile = ''; Note = 't'; Started = [DateTime]::UtcNow; Ended = $null; State = 'running'; ExitCode = $null; Cancelled = $false }) }
# one that ends by itself
$near = Join-Path $tmp 'i2-a.json'; $stale = "$near.stop"; [IO.File]::WriteAllText($stale, 'old')
$r = Start-ClipJobWithStop 'tiny.ps1' @() $near
Say staleGoneAtStart (-not [IO.File]::Exists($stale))
$k = [string]$r.Process.Id; Say registered ((Get-ClipJobStops).ContainsKey($k)); Say registeredName ((Get-ClipJobStops)[$k] -eq $stale)
[void]$r.Process.WaitForExit(60000)
[IO.File]::WriteAllText($stale, 'late')      # a Cancel that came after the job had gone: written, never read
$rec = New-Rec $r 'a'
Update-ClipJobState $rec
Say stateA $rec.State; Say clearedA (-not (Get-ClipJobStops).ContainsKey($k)); Say lateGone (-not [IO.File]::Exists($stale))
Update-ClipJobState $rec; Say stateAAgain $rec.State      # asking again changes nothing and fails nothing
# one still running keeps its entry, then goes the same way once it has ended
$near2 = Join-Path $tmp 'i2-b.json'
$r2 = Start-ClipJobWithStop 'slow.ps1' @() $near2
$k2 = [string]$r2.Process.Id; $rec2 = New-Rec $r2 'b'
Update-ClipJobState $rec2
Say stateB $rec2.State; Say keptB ((Get-ClipJobStops).ContainsKey($k2))
Stop-ClipJobProcess $r2.Process; [void]$r2.Process.WaitForExit(30000)
Update-ClipJobState $rec2
Say stateB2 $rec2.State; Say clearedB (-not (Get-ClipJobStops).ContainsKey($k2))
Say left (@((Get-ClipJobStops).Keys).Count)
'@
    Test-SlSame $h.staleGoneAtStart 'True' 'a stale stop file is removed before the job starts'
    Test-SlSame $h.registered 'True' 'the stop file is registered while the job runs'; Test-SlSame $h.registeredName 'True' 'under the name it was given'
    Test-SlSame $h.stateA 'done' 'the job that ended by itself'; Test-SlSame $h.clearedA 'True' 'its JobStops entry is cleared'; Test-SlSame $h.lateGone 'True' 'the stop file nobody consumed is deleted'
    Test-SlSame $h.stateAAgain 'done' 'asked again'
    Test-SlSame $h.stateB 'running' 'the slow job'; Test-SlSame $h.keptB 'True' 'a running job keeps its entry'
    Test-SlSame $h.clearedB 'True' 'the slow job, once ended, is cleared too'; Test-SlSame $h.left '0' 'entries left'
}
Check 'item 2: the real Cancel still works through the same table (Stop-ClipJobWithStop on a job that takes a stop file: the file is written and read by the script, the entry and the file are gone)' {
    $h = Invoke-SlChild 'i2b' @'
$app = Join-Path $tmp 'app-i2b'; [void](New-Item -ItemType Directory -Force $app); $script:CoreRoot = $app
[IO.File]::WriteAllText((Join-Path $app 'watch.ps1'), "param([string]`$StopFile)`nwhile (-not (Test-Path -LiteralPath `$StopFile)) { Start-Sleep -Milliseconds 100 }`nexit 3`n")
$near = Join-Path $tmp 'i2b.json'
$r = Start-ClipJobWithStop 'watch.ps1' @() $near
$k = [string]$r.Process.Id
$rec = [hashtable]::Synchronized(@{ Id = 'c'; Kind = 'test.job'; Key = ''; Page = 'test'; Process = $r.Process; Pid = $r.Process.Id; ResultFile = ''; Note = 't'; Started = [DateTime]::UtcNow; Ended = $null; State = 'running'; ExitCode = $null; Cancelled = $false })
Start-Sleep -Milliseconds 1500
Stop-ClipJobWithStop $rec 20000
Say ended ($r.Process.HasExited); Say exitCode $r.Process.ExitCode
Update-ClipJobState $rec
Say cleared (-not (Get-ClipJobStops).ContainsKey($k)); Say fileGone (-not [IO.File]::Exists("$near.stop"))
'@
    Test-SlSame $h.ended 'True' 'the job ended'; Test-SlSame $h.exitCode '3' 'by reading its own stop file (the script answers 3)'; Test-SlSame $h.cleared 'True' 'entry cleared'; Test-SlSame $h.fileGone 'True' 'stop file gone'
}

# ---------- 4. the line the server prints when a needed tool is missing ----------
Check 'item 4: on the pretend Mac with an empty PATH and an empty tools folder the line names ffmpeg and ffprobe by their Mac names, says it looked in the tools folder, the PATH and the two Homebrew folders, and is ONE line without a Windows name' {
    $h = Invoke-SlChild 'i4a' @'
$empty = Join-Path $tmp 'i4a-empty'; [void](New-Item -ItemType Directory -Force $empty)
function Test-Path { param([Parameter(Position = 0)]$Path, $LiteralPath, $PathType, $IsValid)      # stand-in: a Mac has no Streamlabs OBS folder (Get-ClipFfmpeg asks for the Windows one on every machine)
    $p = $(if ($PSBoundParameters.ContainsKey('LiteralPath')) { $LiteralPath } else { $Path }); if ([string]$p -like '*Streamlabs OBS*') { return $false }
    $a = @{}; foreach ($k in $PSBoundParameters.Keys) { $a[$k] = $PSBoundParameters[$k] }; Microsoft.PowerShell.Management\Test-Path @a }
$env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $env:PATH = $empty; $script:ToolsDir = $empty
Say isMac (Test-ClipIsMac); Say ffmpegFound ([bool](Get-ClipFfmpeg))
$line = Get-ClipToolsMissingLine
Say line $line; Say lines (@($line -split "`n").Count)
'@
    Test-SlSame $h.isMac 'True' 'the pretend Mac is on in the child'; Test-SlSame $h.ffmpegFound 'False' 'the engine finds no ffmpeg with an empty PATH'
    $l = [string]$h.line; $empty = Join-Path $slTmp 'i4a-empty'
    if ($l -notmatch '^Missing tool: ffmpeg and ffprobe were not found on this machine') { throw "the line says: $l" }
    foreach ($w in (Join-Path $empty 'ffmpeg'), 'the PATH', '/opt/homebrew/bin', '/usr/local/bin') { if (-not $l.Contains($w)) { throw "the line does not name '$w': $l" } }
    foreach ($w in '.exe', 'Streamlabs') { if ($l.Contains($w)) { throw "the Mac's line names '$w': $l" } }
    Test-SlSame $h.lines '1' 'lines'
}
Check 'item 4: ffmpeg found but no ffprobe beside it says so and where ffmpeg is; with ffprobe beside it nothing is said when that ffmpeg can draw text, and only the no-text sentence when it cannot (M32)' {
    $h = Invoke-SlChild 'i4b' @'
$empty = Join-Path $tmp 'i4b-empty'; $bin = Join-Path $tmp 'i4b-bin'; $bin2 = Join-Path $tmp 'i4b-bin2'; [void](New-Item -ItemType Directory -Force $empty, $bin, $bin2)
[IO.File]::WriteAllText((Join-Path $bin 'ffmpeg.cmd'), "@echo off`r`n")      # found by Get-Command ffmpeg through PATHEXT on this PC; on a Mac it is a file named ffmpeg. Lists no filters.
[IO.File]::WriteAllText((Join-Path $bin2 'ffmpeg.cmd'), "@echo off`r`necho  .. subtitles         V-^>V       Render text subtitles onto input video using the libass library.`r`n")      # lists the subtitles filter
function Test-Path { param([Parameter(Position = 0)]$Path, $LiteralPath, $PathType, $IsValid)
    $p = $(if ($PSBoundParameters.ContainsKey('LiteralPath')) { $LiteralPath } else { $Path }); if ([string]$p -like '*Streamlabs OBS*') { return $false }
    $a = @{}; foreach ($k in $PSBoundParameters.Keys) { $a[$k] = $PSBoundParameters[$k] }; Microsoft.PowerShell.Management\Test-Path @a }
$env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $env:PATH = $bin; $script:ToolsDir = $empty
Say found (Get-ClipFfmpeg)
Say noProbe (Get-ClipToolsMissingLine)
[IO.File]::WriteAllText((Join-Path $bin 'ffprobe'), 'x')
Say withProbe (Get-ClipToolsMissingLine)
$env:PATH = $bin2; [IO.File]::WriteAllText((Join-Path $bin2 'ffprobe'), 'x')
Say found2 (Get-ClipFfmpeg)
Say withProbe2 (Get-ClipToolsMissingLine)
'@
    $bin = Join-Path $slTmp 'i4b-bin'; $noText = 'No headline or captions on this computer yet. The video tool (ffmpeg) found here cannot draw text. Check setup says what to do.'
    if (-not [string]::Equals([string]$h.found, (Join-Path $bin 'ffmpeg.cmd'), [StringComparison]::OrdinalIgnoreCase)) { throw "ffmpeg found through the PATH: got '$($h.found)'" }
    $l = [string]$h.noProbe
    if ($l -notmatch '^Missing tool: ffprobe was not found\. ffmpeg is at ') { throw "the line says: $l" }
    if (-not $l.Contains($bin)) { throw "the line does not name the folder: $l" }
    if (-not $l.EndsWith(' and start again.')) { throw "the missing-tool line does not end where it always ended: $l" }
    if ($l.Contains('No headline or captions') -or $l.Contains('cannot draw text')) { throw "the missing-tool line wins, yet the no-text line was added to it: $l" }
    # The page shows the first sentence and the whole line as its tip (Web\app.js): the shown part is exactly the designer's short sentence.
    $cut = [regex]::Match($noText, '^(.*?[.!?])\s+\S'); Test-SlSame $cut.Groups[1].Value 'No headline or captions on this computer yet.' 'the part the page shows'
    Test-SlSame $h.withProbe $noText 'with both there, an ffmpeg that cannot draw text'
    if (-not [string]::Equals([string]$h.found2, (Join-Path (Join-Path $slTmp 'i4b-bin2') 'ffmpeg.cmd'), [StringComparison]::OrdinalIgnoreCase)) { throw "the ffmpeg that can draw text: got '$($h.found2)'" }
    Test-SlSame $h.withProbe2 '' 'with both there, an ffmpeg that can draw text'
}
Check 'item 4: on the pretend Windows machine the line names the .exe files and the Streamlabs copy it looks in, and not the Homebrew folders' {
    $h = Invoke-SlChild 'i4c' @'
$empty = Join-Path $tmp 'i4c-empty'; [void](New-Item -ItemType Directory -Force $empty)
function Test-Path { param([Parameter(Position = 0)]$Path, $LiteralPath, $PathType, $IsValid)
    $p = $(if ($PSBoundParameters.ContainsKey('LiteralPath')) { $LiteralPath } else { $Path }); if ([string]$p -like '*Streamlabs OBS*') { return $false }
    $a = @{}; foreach ($k in $PSBoundParameters.Keys) { $a[$k] = $PSBoundParameters[$k] }; Microsoft.PowerShell.Management\Test-Path @a }
$env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'windows'; $env:PATH = $empty; $script:ToolsDir = $empty
Say line (Get-ClipToolsMissingLine)
'@
    $l = [string]$h.line
    if ($l -notmatch '^Missing tool: ffmpeg\.exe and ffprobe\.exe were not found on this machine') { throw "the line says: $l" }
    foreach ($w in 'Streamlabs OBS', 'the PATH') { if (-not $l.Contains($w)) { throw "the line does not name '$w': $l" } }
    if ($l.Contains('homebrew')) { throw "the Windows line names Homebrew: $l" }
    if ($l.Contains('No headline or captions') -or $l.Contains('cannot draw text')) { throw "the missing-tool line wins, yet the no-text line was added to it: $l" }
}
Check 'item 4: the server prints the line once, after its address (a script reads the first line), and also writes it to its log, and never lets it stop the start' {
    $src = [IO.File]::ReadAllText($slServer)
    # M22: the line is worked out once BEFORE the address (into $ClipShared.ToolsMissing, so /api/shell can send it) and printed once AFTER it
    $u = $src.IndexOf('if ($PrintUrl) { [Console]::Out.WriteLine("URL $url")'); $w = $src.IndexOf("`$toolsLine = ''; try { `$toolsLine = [string](Get-ClipToolsMissingLine) } catch { Add-SilentError `$_ }")
    $p = $src.IndexOf('try { if ($toolsLine) { [Console]::Out.WriteLine($toolsLine); [Console]::Out.Flush(); Write-ClipLog $toolsLine } } catch { Add-SilentError $_ }')
    if ($u -lt 0 -or $w -lt 0 -or $p -lt 0) { throw 'the address print, the tools line''s working out or its print is not in Serve-ClipStudio.ps1' }
    if ($p -lt $u) { throw 'the tools line is printed before the address' }
    Test-SlSame ([regex]::Matches($src, [regex]::Escape('[Console]::Out.WriteLine($toolsLine)')).Count) 1 'places that print it'
    Test-SlSame ([regex]::Matches($src, [regex]::Escape('[string](Get-ClipToolsMissingLine)')).Count) 1 'places that work it out'
}

Check 'item 4, end to end: a real server on the pretend Mac (-TestHooks -Seam Platform=mac, the per-test seam in that server only) prints its address FIRST, then ONE "Missing tool: ..." line, and writes the same line to its log' {
    $recs = Join-Path $slTmp 'i4e-recs'; [void](New-Item -ItemType Directory -Force $recs)
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12); $set = Join-Path $slTmp "i4e-set-$tag.json"; [IO.File]::WriteAllText($set, '{}'); $seen = Join-Path $slTmp "i4e-seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $slTmp "i4e-log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $slExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $slServer, '-PrintUrl', '-TestHooks', '-Seam', 'Platform=mac', '-Recordings', $recs, '-Instance', "sl4-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log)
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync()
    try {
        $t1 = $p.StandardOutput.ReadLineAsync(); if (-not $t1.Wait(90000) -or -not $t1.Result) { throw "the server did not start: $($t1.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
        if (-not $t1.Result.StartsWith('URL ')) { throw "the first line was not the address: $($t1.Result)" }
        $t2 = $p.StandardOutput.ReadLineAsync(); if (-not $t2.Wait(30000)) { throw 'no second line came' }
        $line = [string]$t2.Result
        if ($line -notmatch '^Missing tool: (ffmpeg and ffprobe were not found on this machine|ffprobe was not found\. ffmpeg is at )') { throw "the second line was: $line" }
        $t3 = $p.StandardOutput.ReadLineAsync(); if ($t3.Wait(1500)) { throw "a third line came: $($t3.Result)" }
        $deadline = (Get-Date).AddSeconds(10); $logText = ''
        while ((Get-Date) -lt $deadline) { if (Test-Path -LiteralPath $log) { $logText = [IO.File]::ReadAllText($log); if ($logText.Contains($line)) { break } }; Start-Sleep -Milliseconds 200 }
        if (-not $logText.Contains($line)) { throw 'the log does not hold the line' }
    } finally { if (-not $p.HasExited) { try { $p.Kill(); [void]$p.WaitForExit(5000) } catch { } } }
}

# ---------- M17 item 10 (M20): a killed server's one-copy file ----------
# A start that takes the lock cleans an address file whose process is not a running Clip Studio server of that name, so a second start (which cannot take the lock)
# never reads the dead address while the first boots. Two cases: a process number that runs nothing, and one that runs something else (this test's own process).
function Test-SlLeftOneCopy([int]$LeftPid, [string]$Why, [switch]$Mac) {
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 10); $inst = "m20left-$tag"; $tmpDir = [IO.Path]::GetTempPath()
    $info = Join-Path $tmpDir "clipstudio-web-$inst.json"; $lock = Join-Path $tmpDir "clipstudio-web-$inst.lock"
    $dead = 'http://127.0.0.1:9/?t=dead-' + $tag
    [IO.File]::WriteAllText($info, ([ordered]@{ Url = $dead; Pid = $LeftPid; Port = 9; Started = '2026-11-29T07:50:00' } | ConvertTo-Json -Compress)); [IO.File]::WriteAllText($lock, '')
    $recs = Join-Path $slTmp "left-recs-$tag"; [void](New-Item -ItemType Directory -Force $recs)
    $set = Join-Path $slTmp "left-set-$tag.json"; [IO.File]::WriteAllText($set, '{}'); $seen = Join-Path $slTmp "left-seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $slTmp "left-log-$tag.log"
    function Start-SlOne { $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $slExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $slServer, '-PrintUrl', '-TestHooks', '-Recordings', $recs, '-Instance', $inst, '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log)
        if ($Mac) { $argv += @('-Seam', 'Platform=mac'); $psi.EnvironmentVariables['CLIP_PS_EXE'] = $slPsStandIn; $psi.EnvironmentVariables['CLIP_PS_LOG'] = $slPsLog }      # the per-test Mac seam in the server only; ps is a stand-in
        $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '; return [Diagnostics.Process]::Start($psi) }
    $a = Start-SlOne; $b = $null
    try {
        $held = $false; $until = (Get-Date).AddSeconds(60); Start-Sleep -Milliseconds 1500      # the lock is taken before the engine loads; probed rarely, so the probe itself hardly ever stands in its way
        while (-not $held -and (Get-Date) -lt $until -and -not $a.HasExited) { try { $fs = [IO.File]::Open($lock, 'Open', 'Read', 'ReadWrite'); $fs.Dispose(); Start-Sleep -Milliseconds 300 } catch { $held = $true } }
        if (-not $held) { throw "$Why : the first start never took the lock ($(if ($a.HasExited) { $a.StandardError.ReadToEnd() }))" }
        $b = Start-SlOne; $bl = $b.StandardOutput.ReadLineAsync(); if (-not $bl.Wait(60000)) { throw "$Why : the second start said nothing" }
        if (-not ([string]$bl.Result).StartsWith('RUNNING')) { throw "$Why : the second start did not find the first: $($bl.Result)" }
        if (([string]$bl.Result).Contains($dead)) { throw "$Why : the second start was given the killed server's address ($($bl.Result))" }
        $al = $a.StandardOutput.ReadLineAsync(); if (-not $al.Wait(90000) -or -not ([string]$al.Result).StartsWith('URL ')) { throw "$Why : the first start did not go on to its address: $($al.Result)" }
        $j = [IO.File]::ReadAllText($info) | ConvertFrom-Json; Test-SlSame $j.Pid $a.Id "$Why : the one-copy file names the new server"
        $r = [string]$bl.Result; if ($r -ne 'RUNNING' -and $r -ne 'RUNNING ' -and $r.Substring(8) -ne $al.Result.Substring(4)) { throw "$Why : the second start was given another address: $r" }
    } finally { foreach ($p in @($a, $b)) { if ($p -and -not $p.HasExited) { try { $p.Kill(); [void]$p.WaitForExit(5000) } catch { } } }; Remove-Item -LiteralPath $info, $lock -Force -ErrorAction SilentlyContinue }
}
Check 'M17 item 10 (M20): a one-copy file left by a killed server (its process number runs nothing now) is cleaned by the next start, which goes on; a second start meanwhile never gets the dead address' {
    $gone = 0; for ($n = 999989; $n -gt 900000; $n -= 7) { if (-not (Get-Process -Id $n -ErrorAction SilentlyContinue)) { $gone = $n; break } }
    Test-SlLeftOneCopy $gone 'a process number that runs nothing' }
Check 'M17 item 10 (M20): the same when the process number now belongs to a program that is not a Clip Studio server (this test''s own process): its command line is read, not only whether it runs' {
    Test-SlLeftOneCopy $PID 'a process that is not a server' }
# After the freeze (M20): on a Mac the command line comes from /bin/ps (Platform.ps1 Get-ClipProcessCommandLine), never Get-CimInstance. A pretend-Mac server (the per-test
# seam in the server only) with a stand-in ps that answers "not a server" and records how it was asked.
$slPsStandIn = Join-Path $slTmp 'ps-standin.ps1'; $slPsLog = Join-Path $slTmp 'ps-standin.log'
[IO.File]::WriteAllText($slPsStandIn, "[IO.File]::AppendAllText(`$env:CLIP_PS_LOG, (`$args -join ' ') + [Environment]::NewLine); Write-Output 'pwsh -NoProfile -File /Users/someone/other-script.ps1'; exit 0`r`n")
Check 'after the freeze (M20): on a Mac (the per-test seam, a stand-in ps) a stale one-copy file is cleaned the same way, its command line asked of ps as -o command= -ww -p <pid>' {
    if (Test-Path -LiteralPath $slPsLog) { Remove-Item -LiteralPath $slPsLog -Force }
    Test-SlLeftOneCopy $PID 'a pretend Mac, a process that is not a server' -Mac
    $l = @(Get-Content -LiteralPath $slPsLog -ErrorAction SilentlyContinue | Where-Object { $_ }); if (-not $l.Count) { throw 'ps was never asked' }
    Test-SlSame $l[0] "-o command= -ww -p $PID" 'how ps was asked' }

# ---------- M27 (11-30): the server's concurrency paths ----------
Check 'M27 (a): a job''s -Before runs OUTSIDE the server''s lock: while a 3 s -Before is running another thread takes the lock at once; the -Key check is still made (409) with or without a -Before' {
    $h = Invoke-SlChild 'm27a' @'
$app = Join-Path $tmp 'app-m27a'; [void](New-Item -ItemType Directory -Force $app); $script:CoreRoot = $app
[IO.File]::WriteAllText((Join-Path $app 'slow.ps1'), "Start-Sleep -Seconds 60`n")
$st = [hashtable]::Synchronized(@{ InBefore = $false; Befores = 0; LockMs = -1; ProbeInBefore = $false })
Register-ClipJob -Page m27 -Name slow -Start { param($Body) Start-ClipJobChild 'slow.ps1' @() } -Before { param($Body) $st.Befores++; $st.InBefore = $true; Start-Sleep -Milliseconds 3000; $st.InBefore = $false }
Register-ClipJob -Page m27 -Name keyed -Key { param($Body) 'one' } -Start { param($Body) Start-ClipJobChild 'slow.ps1' @() } -Before { param($Body) $st.Befores++ }
Register-ClipJob -Page m27 -Name plain -Key { param($Body) 'one' } -Start { param($Body) Start-ClipJobChild 'slow.ps1' @() }
# the lock Write-ClipLog, New-ClipFormToken, a job's end and every record save take: taken from another thread while the -Before sleeps
$probe = [PowerShell]::Create()
[void]$probe.AddScript('param($lk, $st) $until = [DateTime]::UtcNow.AddSeconds(60); while (-not $st.InBefore -and [DateTime]::UtcNow -lt $until) { Start-Sleep -Milliseconds 20 }; Start-Sleep -Milliseconds 500; $sw = [Diagnostics.Stopwatch]::StartNew(); [Threading.Monitor]::Enter($lk); $st.LockMs = $sw.ElapsedMilliseconds; [Threading.Monitor]::Exit($lk); $st.ProbeInBefore = $st.InBefore').AddArgument($ClipShared.Lock).AddArgument($st)
$ph = $probe.BeginInvoke()
$a = Start-ClipJob 'm27.slow' @{}
[void]$probe.EndInvoke($ph); $probe.Dispose()
Say aReply $a.ClipReply; Say lockMs $st.LockMs; Say probeInBefore $st.ProbeInBefore
$k1 = Start-ClipJob 'm27.keyed' @{}; $k2 = Start-ClipJob 'm27.keyed' @{}
Say k1 $k1.ClipReply; Say k2 $k2.Status; Say befores $st.Befores
$p1 = Start-ClipJob 'm27.plain' @{}; $p2 = Start-ClipJob 'm27.plain' @{}
Say p1 $p1.ClipReply; Say p2 $p2.Status
foreach ($j in @($ClipShared.Jobs.Values)) { Stop-ClipJobProcess $j.Process }
'@
    Test-SlSame $h.aReply 'done' 'the job with a slow -Before started'
    Test-SlSame $h.probeInBefore 'True' 'the lock was taken while the -Before was still running'
    if ([int]$h.lockMs -lt 0 -or [int]$h.lockMs -ge 1000) { throw "taking the lock during the -Before took $($h.lockMs) ms (under the lock it would be about 2500 ms)" }
    Test-SlSame $h.k1 'done' 'the first keyed start'; Test-SlSame $h.k2 '409' 'a second start with the same key, with a -Before'
    Test-SlSame $h.befores '3' 'the -Before ran once per start, the refused one too (it runs before the key check)'
    Test-SlSame $h.p1 'done' 'the first start with no -Before'; Test-SlSame $h.p2 '409' 'a second start with the same key, no -Before'
}
Check 'M27 (a): the Found clips stills job stops the one before in its -Before (outside the lock), after the same clip and ''at'' checks as its -Start, and keeps its -Start loop and -Background' {
    $src = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'Routes') 'review.ps1'))
    $i = $src.IndexOf('Register-ClipJob -Page review -Name formats -Background -Start {'); if ($i -lt 0) { throw 'the formats job is not registered as before' }
    $j = $src.IndexOf('Register-ClipJob', $i + 20); $block = $src.Substring($i, $j - $i)
    $b = $block.IndexOf('-Before {'); if ($b -lt 0) { throw 'the formats job has no -Before' }
    $before = $block.Substring($b); $start = $block.Substring(0, $b)
    foreach ($w in 'Get-RvPostClip', "Get-RvBodyNumber `$Body 'at' 0 21600", 'Stop-ClipJob $old', 'review: stopped the format stills before') { if (-not $before.Contains($w)) { throw "the -Before does not have '$w'" } }
    if (-not $start.Contains('Stop-ClipJob $old')) { throw 'the -Start loop that stops a job started meanwhile is gone' }
}
Check 'M27 (b): a request that fails is answered 500 and CLOSED before its log line is written (the line''s words unchanged); one that does not fail is closed and logs nothing here' {
    $h = Invoke-SlChild 'm27b' @'
$global:M27Order = New-Object Collections.ArrayList
function Add-SilentError { param($e) }      # stand-ins after the load: nothing is written to the tree's errors.log or a log file
function Write-ClipLog([string]$Text) { [void]$global:M27Order.Add('log:' + $Text) }
function Invoke-ClipRequest($ctx) { if ($ctx.Request.HttpMethod -eq 'GET') { throw 'made to fail' } }
function New-M27Ctx([string]$Method) {
    $res = [pscustomobject]@{ StatusCode = 200 }
    $res | Add-Member -MemberType ScriptMethod -Name Close -Value { [void]$global:M27Order.Add('close:' + $this.StatusCode) }
    return [pscustomobject]@{ Request = [pscustomobject]@{ HttpMethod = $Method; Url = [Uri]'http://127.0.0.1:1/api/m27/fail' }; Response = $res }
}
Invoke-ClipServe (New-M27Ctx 'GET'); Say failOrder ($global:M27Order -join ' | ')
$global:M27Order.Clear()
Invoke-ClipServe (New-M27Ctx 'POST'); Say okOrder ($global:M27Order -join ' | ')
'@
    Test-SlSame $h.failOrder 'close:500 | log:error answering GET /api/m27/fail: made to fail' 'a failing request: what happened, in order'
    Test-SlSame $h.okOrder 'close:200' 'a request that does not fail'
}
# A real server for the M27 checks: -TestHooks, its own empty recordings folder, settings, seen file and log in this test's temp folder. Returns Process, Port, Token, Log, ReadyAt
# (UTC, when its address line was read).
function Start-SlServer([string[]]$More = @()) {
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12); $recs = Join-Path $slTmp "m27-recs-$tag"; [void](New-Item -ItemType Directory -Force $recs)
    $set = Join-Path $slTmp "m27-set-$tag.json"; [IO.File]::WriteAllText($set, '{}'); $seen = Join-Path $slTmp "m27-seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $slTmp "m27-log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $slExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $slServer, '-PrintUrl', '-Recordings', $recs, '-Instance', "m27-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result -or -not $t.Result.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $ready = [DateTime]::UtcNow; $u = [Uri]$t.Result.Substring(4)
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = ($u.Query -replace '^\?t=', ''); Log = $log; ReadyAt = $ready }
}
function Stop-SlServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
# One GET with the reading token over a bare socket: Status, Text, Ms. No answer in $TimeoutMs is a failure that says so.
function Invoke-SlGet($s, [string]$Path, [int]$TimeoutMs = 20000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.Connect([Net.IPAddress]::Loopback, $s.Port); $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $st = $c.GetStream(); $q = [Text.Encoding]::ASCII.GetBytes("GET $Path HTTP/1.1`r`nHost: 127.0.0.1:$($s.Port)`r`nX-Clip-Token: $($s.Token)`r`nConnection: close`r`n`r`n"); $st.Write($q, 0, $q.Length)
        $ans = ''; try { $ans = (New-Object IO.StreamReader($st)).ReadToEnd() } catch { throw "GET $Path : no answer in $($sw.ElapsedMilliseconds) ms" }
    } finally { $c.Close() }
    if ($ans -notmatch '^HTTP/1\.\d (\d{3})') { throw "GET $Path : no HTTP answer ($($ans.Length) characters) in $($sw.ElapsedMilliseconds) ms" }
    return [pscustomobject]@{ Status = [int]$Matches[1]; Text = ($ans -split "`r`n`r`n", 2)[-1]; Ms = $sw.ElapsedMilliseconds }
}
Check 'M27 (c): a request whose worker fails OUTSIDE the handler (a server with one worker whose Invoke-ClipServe a test route replaced by one that throws) is answered 500 and closed, not left open' {
    $s = Start-SlServer @('-TestHooks', '-Workers', '1')
    try {
        $r = Invoke-SlGet $s '/api/test/break-worker'; Test-SlSame $r.Status 200 'the test route that breaks the worker'
        $r = Invoke-SlGet $s '/api/test/slow?ms=0' 20000; Test-SlSame $r.Status 500 'the next request, on the broken worker'
    } finally { Stop-SlServer $s }
}
Check 'M27 (d): the jobs table and the form tokens are copied safely while another thread adds and removes entries: Get-ClipJobList and Test-ClipFormToken never throw in 4 s of hammering each' {
    $h = Invoke-SlChild 'm27d' @'
$writerText = 'param($t, $st) $i = 0; $until = [DateTime]::UtcNow.AddSeconds(4); while ([DateTime]::UtcNow -lt $until) { $i++; $t[[string]$i] = @{ Id = [string]$i; Kind = ''x''; Started = [DateTime]::UtcNow }; if ($i -gt 20) { $t.Remove([string]($i - 20)) } }; $st.Writes = $i; $st.Done = $true'
function Invoke-M27Hammer($Table, [scriptblock]$Read) {
    $st = [hashtable]::Synchronized(@{ Done = $false; Writes = 0 })
    $w = [PowerShell]::Create(); [void]$w.AddScript($writerText).AddArgument($Table).AddArgument($st); $wh = $w.BeginInvoke()
    $n = 0; $bad = 0; $why = ''; $until = [DateTime]::UtcNow.AddSeconds(30)
    while (-not $st.Done -and [DateTime]::UtcNow -lt $until) { try { [void](& $Read); $n++ } catch { $bad++; $why = $_.Exception.Message } }
    [void]$w.EndInvoke($wh); $w.Dispose()
    return [pscustomobject]@{ Reads = $n; Bad = $bad; Why = $why; Writes = $st.Writes }
}
$a = Invoke-M27Hammer $ClipShared.Jobs { @(Get-ClipJobList).Count }
Say jobsReads $a.Reads; Say jobsBad $a.Bad; Say jobsWhy $a.Why; Say jobsWrites $a.Writes
$b = Invoke-M27Hammer $ClipShared.Forms { Test-ClipFormToken ('0' * 64) }
Say formsReads $b.Reads; Say formsBad $b.Bad; Say formsWhy $b.Why
$c = Invoke-M27Hammer $ClipShared.Jobs { @($ClipShared.Jobs.Values).Count }      # the old way, measured only: whether 4 s shows the fault on this machine
Say oldBad $c.Bad; Say oldReads $c.Reads
'@
    Write-Host "    M27 (d) measured (PowerShell $($PSVersionTable.PSVersion)): jobs $($h.jobsReads) copies, $($h.jobsWrites) writes; tokens $($h.formsReads) checks; the old walk threw $($h.oldBad) times in $($h.oldReads) reads"
    Test-SlSame $h.jobsBad '0' "Get-ClipJobList threw ($($h.jobsWhy))"; Test-SlSame $h.formsBad '0' "Test-ClipFormToken threw ($($h.formsWhy))"
    if ([int]$h.jobsReads -lt 50 -or [int]$h.formsReads -lt 50 -or [int]$h.jobsWrites -lt 50) { throw "too little was done to show anything: $($h.jobsReads) and $($h.formsReads) reads, $($h.jobsWrites) writes" }
}

try { Remove-Item -LiteralPath $slTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
if ($wsAlone) { Write-Output "$($script:pass) passed, $($script:fail) failed"; if ($script:fail) { exit 1 } }
