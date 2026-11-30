# M22 (the fresh review of 11-29, findings 1, 6, 7, 9 one line, 10): what the engine's answers now carry, against the REAL server (Serve-ClipStudio.ps1 -TestHooks)
# started as a child of this host, once as a pretend Mac (the per-test seam -Seam Platform=mac, the child's alone) and once as this PC (Windows). Each child has its own
# temp folder, settings, log, cache, a made-up recordings folder with tiny made-up files, and the file-actions stand-in (CLIP_FILEOPS_STUB), so nothing opens a window,
# nothing of the app's own is touched and no real tool runs. Run on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-M22-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-M22-Tests.ps1
# ASCII-only source.
$mzAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($mzAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "M22: the engine's answers for the doors, the missing tools, the version and the quit (PowerShell $($PSVersionTable.PSVersion)):"
if ($env:CLIP_PLATFORM -or $env:CLIP_PLATFORM_TEST) { throw 'CLIP_PLATFORM is set in this process: the Mac seam is the server child''s only, never a whole run''s' }

$mzServerFile = Join-Path $root 'Serve-ClipStudio.ps1'
$mzTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-m22-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $mzTmp)
$mzExe = (Get-Process -Id $PID).Path
$mzSys = [string]$env:SystemRoot; if (-not $mzSys) { $mzSys = 'C:\Windows' }
$mzNoToolsPath = "$mzSys\System32;$mzSys;$mzSys\System32\WindowsPowerShell\v1.0"      # no ffmpeg on it (the PC's own is on the user's PATH)

# ---------- talking to a server (the frame of Tests\Web-Home-Tests.ps1, cut down) ----------
function Invoke-MzRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$SendBody = $null) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = 60000; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream()
        $lines = @("$Method $Path HTTP/1.1", "Host: 127.0.0.1:$Port", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        $bb = $(if ($null -ne $SendBody) { [Text.Encoding]::UTF8.GetBytes($SendBody) } else { New-Object byte[] 0 })
        if ($Method -ne 'GET' -or $bb.Length) { $lines += "Content-Length: $($bb.Length)" }
        $req = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $s.Write($req, 0, $req.Length)
        if ($bb.Length) { $s.Write($bb, 0, $bb.Length) }
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 65536
        while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
        $all = $ms.ToArray()
    } finally { $c.Close() }
    $sep = -1; for ($i = 0; $i -lt $all.Length - 3; $i++) { if ($all[$i] -eq 13 -and $all[$i + 1] -eq 10 -and $all[$i + 2] -eq 13 -and $all[$i + 3] -eq 10) { $sep = $i; break } }
    if ($sep -lt 0) { throw 'no HTTP answer came back' }
    $head = [Text.Encoding]::ASCII.GetString($all, 0, $sep) -split "`r`n"
    $status = [int](($head[0] -split ' ')[1]); $hd = @{}
    foreach ($l in $head[1..($head.Count - 1)]) { $ix = $l.IndexOf(':'); if ($ix -gt 0) { $hd[$l.Substring(0, $ix).Trim().ToLower()] = $l.Substring($ix + 1).Trim() } }
    $body = New-Object byte[] ($all.Length - $sep - 4); [Array]::Copy($all, $sep + 4, $body, 0, $body.Length)
    return [pscustomobject]@{ Status = $status; Headers = $hd; Body = $body; Text = [Text.Encoding]::UTF8.GetString($body) }
}
# A server child. -Mac: the per-test Mac seam (-Seam Platform=mac). Its environment is this process's with its own temp, home, cache and the file-actions stand-in;
# -NoTools: a PATH with no ffmpeg on it (on the pretend Mac nothing else is asked: the app's tools folder is not in this worktree, Streamlabs' copy is Windows-only).
function Start-MzServer([switch]$Mac, [switch]$NoTools, [string]$Recs, [string]$Tag) {
    $d = Join-Path $mzTmp $Tag; foreach ($sub in 'temp', 'home', 'cache', 'jobs', 'work', 'feedback', 'trash') { [void](New-Item -ItemType Directory -Force (Join-Path $d $sub)) }
    $set = Join-Path $d 'settings.json'; [IO.File]::WriteAllText($set, '{}'); $seen = Join-Path $d 'seen.json'; [IO.File]::WriteAllText($seen, '{}')
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $mzExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $e = $psi.EnvironmentVariables
    foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_PLATFORM', 'CLIP_PLATFORM_TEST', 'ANTHROPIC_API_KEY') { if ($e.ContainsKey($k)) { $e.Remove($k) } }
    $e['TEMP'] = Join-Path $d 'temp'; $e['TMP'] = Join-Path $d 'temp'; $e['TMPDIR'] = Join-Path $d 'temp'
    $e['HOME'] = Join-Path $d 'home'; $e['CLIP_CACHE_DIR'] = Join-Path $d 'cache'; $e['CLIP_JOBS_DIR'] = Join-Path $d 'jobs'; $e['CLIP_WORK_DIR'] = Join-Path $d 'work'
    $e['CLIP_FEEDBACK_DIR'] = Join-Path $d 'feedback'; $e['CLIP_TRASH_DIR'] = Join-Path $d 'trash'; $e['CLIP_FILEOPS_STUB'] = Join-Path $d 'fileops.log'
    $e['CLIP_CLAUDE_EXE'] = Join-Path $d 'no-claude-here.exe'
    if ($NoTools) { $e['PATH'] = $mzNoToolsPath }
    $inst = "m22-$Tag-" + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $mzServerFile, '-PrintUrl', '-TestHooks', '-Recordings', $Recs, '-Instance', $inst,
        '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', (Join-Path $d 'server.log'))
    if ($Mac) { $argv += @('-Seam', 'Platform=mac') }
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result; if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4)
    $s = [pscustomobject]@{ Process = $p; Port = $u.Port; Token = ($u.Query -replace '^\?t=', ''); Dir = $d; Instance = $inst; Stub = (Join-Path $d 'fileops.log'); Recs = $Recs; Cookie = ''; Form = '' }
    $pg = Invoke-MzRaw $s.Port ('/?t=' + $s.Token); $m = [regex]::Match($pg.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    $s.Cookie = "cs_token=$($s.Token)"; $s.Form = $m.Groups[1].Value
    return $s
}
function Stop-MzServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(8000) } catch { } } }
function Get-MzJson($s, [string]$Path) { $r = Invoke-MzRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function Invoke-MzPost($s, [string]$Path, [string]$Json = '{}') { return (Invoke-MzRaw $s.Port $Path @{ Cookie = $s.Cookie; Origin = "http://127.0.0.1:$($s.Port)"; 'X-Clip-Form' = $s.Form; 'Content-Type' = 'application/json' } 'POST' $Json) }
function Test-MzSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-MzStubLines($s) { if (-not (Test-Path -LiteralPath $s.Stub)) { return @() }; return @([IO.File]::ReadAllLines($s.Stub) | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) }

# ---------- the made-up recordings folder: one recording, three films not named like one, a Mac ._ file, a picture ----------
$mzRecs = Join-Path $mzTmp 'recs'; [void](New-Item -ItemType Directory -Force $mzRecs)
foreach ($n in '2026-10-17 22-19-16.mkv', 'Grammys review.mov', 'IMG_1234.MOV', 'holiday.m4v', '._Grammys review.mov', 'cover.png', 'x highlight 01 at 0-10.mp4', 'half.mov.part') { [IO.File]::WriteAllBytes((Join-Path $mzRecs $n), [byte[]](1, 2, 3)) }
$mzGrammysTime = New-Object DateTime 2026, 3, 4, 17, 6, 7; [IO.File]::SetLastWriteTime((Join-Path $mzRecs 'Grammys review.mov'), $mzGrammysTime)      # M23: its row's time is the file's own
$mzGd = Join-Path (Join-Path $mzRecs 'Highlights') 'Grammys review'; [void](New-Item -ItemType Directory -Force $mzGd); [IO.File]::WriteAllBytes((Join-Path $mzGd 'Grammys review highlight 01 at 0-05.mp4'), [byte[]](1, 2, 3))      # M23: one found clip, for the menu's count
# and one made clip of that recording (3 bytes: no picture can be made of it by anyone), for the stills of C
$mzMade = Join-Path (Join-Path (Join-Path $mzRecs 'Highlights') '2026-10-17 22-19-16') 'Formatted'; [void](New-Item -ItemType Directory -Force $mzMade)
[IO.File]::WriteAllBytes((Join-Path $mzMade '2026-10-17 22-19-16 highlight 01 at 0-05 hook 1080x1920.mp4'), [byte[]](1, 2, 3))
$mzMadeRel = 'Highlights/2026-10-17 22-19-16/Formatted/2026-10-17 22-19-16 highlight 01 at 0-05 hook 1080x1920.mp4'
$mzBefore = @(Get-ChildItem -LiteralPath $mzRecs -File -Recurse | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$($_.Length)" }) -join ';'
$mzMac = $null; $mzWin = $null

try {
    $mzMac = Start-MzServer -Mac -NoTools -Recs $mzRecs -Tag 'mac'
    $mzWin = Start-MzServer -Recs $mzRecs -Tag 'win'

    # ---------- A1: the door to the recordings folder (finding 1) ----------
    Check 'A1 a Mac: /api/home carries the folder, that it can be opened, the films not named like a recording (count and names), the name it expects, and the hint for no recordings' {
        $h = Get-MzJson $mzMac '/api/home'
        Test-MzSame $h.Folder $mzRecs 'Folder'; Test-MzSame $h.Count 4 'Count (M23: every film of any name)'
        $mzRows = [string[]]@($h.Recordings | ForEach-Object { $_.Name }); [Array]::Sort($mzRows, [StringComparer]::Ordinal)      # M24: their order is Home-AnyName-Tests' check
        Test-MzSame ($mzRows -join '|') '2026-10-17 22-19-16.mkv|Grammys review.mov|IMG_1234.MOV|holiday.m4v' 'the rows (M23)'
        $g = @($h.Recordings | Where-Object { $_.Name -eq 'Grammys review.mov' })[0]; Test-MzSame $g.When $mzGrammysTime.ToString('ddd d MMM, h:mm tt') 'its time is the file''s own (M23)'; Test-MzSame $g.Highlights 1 'its found clip'
        Test-MzSame $h.CanOpenFolder $true 'CanOpenFolder'; Test-MzSame $h.Skipped 2 'Skipped (M23: only the found-clip look-alike and the partial; the ._ file and the picture are not counted)'
        Test-MzSame (@($h.SkippedNames) -join '|') 'half.mov.part|x highlight 01 at 0-10.mp4' 'SkippedNames'
        Test-MzSame $h.ExpectedName 'A film still being copied, or named like a found clip (with "highlight 01 at" in it), is not listed' 'ExpectedName'
        Test-MzSame (Get-MzJson $mzMac '/api/shell').Found 1 'the menu''s found count reads the same rule (M23)'
        Test-MzSame (Invoke-MzRaw $mzMac.Port ('/api/home/rec?name=' + [Uri]::EscapeDataString('Grammys review.mov')) @{ 'X-Clip-Token' = $mzMac.Token }).Status 200 'one recording of any name (M23)'
        Test-MzSame $h.EmptyHint 'No recordings yet. Put a recording in the folder to see it here.' 'EmptyHint'
        if ($h.EmptyHint -match 'Streamlabs') { throw 'the Mac hint names Streamlabs' }
    }
    Check 'A1 a Mac: at most 20 names are sent, the count is all of them' {
        $many = Join-Path $mzTmp 'recs-many'; [void](New-Item -ItemType Directory -Force $many)
        for ($i = 1; $i -le 23; $i++) { [IO.File]::WriteAllBytes((Join-Path $many ('film {0:D2} highlight 01 at 0-10.mp4' -f $i)), [byte[]](1)) }      # M23: names a Mac still skips
        $s2 = Start-MzServer -Mac -NoTools -Recs $many -Tag 'mac-many'
        try { $h = Get-MzJson $s2 '/api/home'; Test-MzSame $h.Skipped 23 'Skipped'; Test-MzSame @($h.SkippedNames).Count 20 'names sent'; Test-MzSame @($h.SkippedNames)[0] 'film 01 highlight 01 at 0-10.mp4' 'first name' }
        finally { Stop-MzServer $s2 }
    }
    Check 'A1 a Mac: POST /api/home/open-folder opens the recordings folder with the Mac''s own call (open <folder>), through the stand-in; it takes no path from the page' {
        if (@(Get-MzStubLines $mzMac).Count) { throw 'the stand-in log had lines before the press' }
        $r = Invoke-MzPost $mzMac '/api/home/open-folder' '{"path":"C:\\Windows"}'
        Test-MzSame $r.Status 200 "the answer ($($r.Text))"
        Test-MzSame ($r.Text | ConvertFrom-Json).data.Said 'Opened the folder.' 'Said'
        $l = @(Get-MzStubLines $mzMac); Test-MzSame $l.Count 1 'stand-in lines'
        Test-MzSame $l[0].op 'folder' 'op'; Test-MzSame $l[0].path $mzRecs 'path'; Test-MzSame $l[0].exe 'open' 'exe'; Test-MzSame (@($l[0].args) -join '|') $mzRecs 'args'; Test-MzSame $l[0].mac $true 'mac'
    }
    Check 'A1 this PC (Windows): /api/home keeps today''s words (EmptyHint is today''s sentence exactly), the door is closed and nothing is counted' {
        $h = Get-MzJson $mzWin '/api/home'
        Test-MzSame $h.Folder $mzRecs 'Folder'; Test-MzSame $h.Count 1 'Count'
        Test-MzSame $h.EmptyHint 'No recordings yet. They appear when Streamlabs finishes one.' 'EmptyHint'
        Test-MzSame $h.CanOpenFolder $false 'CanOpenFolder'; Test-MzSame $h.Skipped 0 'Skipped'; Test-MzSame @($h.SkippedNames).Count 0 'SkippedNames'; Test-MzSame $h.ExpectedName '' 'ExpectedName'
        Test-MzSame $h.Machine.Bin 'the Recycle Bin' 'the bin word on Windows'
        Test-MzSame (@($h.Recordings | ForEach-Object { $_.Name }) -join '|') '2026-10-17 22-19-16.mkv' 'only the date-named one (M23: Windows as today)'
        Test-MzSame (Get-MzJson $mzWin '/api/shell').Found 0 'the menu''s count on Windows: the any-name film''s clip is not counted (M23)'
        Test-MzSame (Invoke-MzRaw $mzWin.Port ('/api/home/rec?name=' + [Uri]::EscapeDataString('Grammys review.mov')) @{ 'X-Clip-Token' = $mzWin.Token }).Status 404 'no recording of any name on Windows (M23)'
    }
    Check 'B the bin word on a Mac is the Trash (M7''s field, read at this head)' { Test-MzSame (Get-MzJson $mzMac '/api/home').Machine.Bin 'the Trash' 'Machine.Bin' }
    Check 'A1 the films in the folder were only read: same names, same sizes, nothing added, moved or removed' {
        Test-MzSame (@(Get-ChildItem -LiteralPath $mzRecs -File -Recurse | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$($_.Length)" }) -join ';') $mzBefore 'the folder'
        Test-MzSame (@(Get-ChildItem -LiteralPath $mzRecs -Directory | ForEach-Object { $_.Name }) -join '|') 'Highlights' 'the folders in the recordings folder'
    }

    # ---------- C: a missing tool reaches the page, and a still that cannot be made for want of ffmpeg is a plain dark picture (finding 6) ----------
    Check 'C a Mac with no ffmpeg: /api/shell carries Missing, the start''s own "Missing tool" sentence, the same words the server wrote in its log' {
        $sh = Get-MzJson $mzMac '/api/shell'
        if ([string]$sh.Missing -notmatch '^Missing tool: ffmpeg and ffprobe were not found on this machine, so no still, length or clip can be made\. ') { throw "Missing: '$($sh.Missing)'" }
        $log = [IO.File]::ReadAllText((Join-Path $mzMac.Dir 'server.log')); if ($log.IndexOf([string]$sh.Missing) -lt 0) { throw 'the log does not hold the same sentence' }
    }
    Check 'C this PC: Missing is exactly what the start found ('''' when nothing is missing, else the sentence in its log)' {
        $sh = Get-MzJson $mzWin '/api/shell'
        if ($null -eq $sh.PSObject.Properties['Missing']) { throw 'there is no Missing field' }
        $log = [IO.File]::ReadAllText((Join-Path $mzWin.Dir 'server.log')); $m = [regex]::Match($log, '\[web\] (Missing tool: [^\r\n]*)')
        Test-MzSame ([string]$sh.Missing) $(if ($m.Success) { $m.Groups[1].Value } else { '' }) 'Missing'
    }
    Check 'C the other picture routes answer the same way for want of ffmpeg (read in the route files: /api/review/thumb, /api/review/format, /api/post/still, /api/brand/frame, /api/home/thumb)' {
        foreach ($w in @(@('review.ps1', "Out-ClipStillMissing 'No still could be made of this clip.'"), @('review.ps1', "Out-ClipStillMissing 'No still of this format yet.'"),
                         @('post.ps1', "Out-ClipStillMissing 'No still could be made of this clip.'"), @('brand.ps1', "Out-ClipStillMissing 'No frame could be made of this clip.'"),
                         @('home.ps1', "Out-ClipStillMissing 'No picture of this recording yet.'"))) {
            if ([IO.File]::ReadAllText((Join-Path (Join-Path $root 'Routes') $w[0])).IndexOf($w[1]) -lt 0) { throw "Routes\$($w[0]) does not answer: $($w[1])" } }
    }
    $mzPng = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAABAAAAAJCAIAAAC0SDtlAAAAEUlEQVR42mPgIREwjGoYFBoAc9gUQWBGa44AAAAASUVORK5CYII=')
    foreach ($u in @("/api/home/thumb?name=$([Uri]::EscapeDataString('2026-10-17 22-19-16.mkv'))", "/media/still?path=$([Uri]::EscapeDataString($mzMadeRel))&at=1")) {
        $uName = ($u -split '\?')[0]
        Check "C a Mac with no ffmpeg: $uName answers 200 with the plain dark PNG (16 x 9), X-Clip-Still no-ffmpeg and Cache-Control no-store, not an error" {
            $r = Invoke-MzRaw $mzMac.Port $u @{ 'X-Clip-Token' = $mzMac.Token }
            Test-MzSame $r.Status 200 "the answer ($($r.Text))"; Test-MzSame $r.Headers['content-type'] 'image/png' 'Content-Type'
            Test-MzSame $r.Headers['x-clip-still'] 'no-ffmpeg' 'X-Clip-Still'; Test-MzSame $r.Headers['cache-control'] 'no-store' 'Cache-Control'
            Test-MzSame ([Convert]::ToBase64String($r.Body)) ([Convert]::ToBase64String($mzPng)) 'the picture'
        }
        Check "C this PC: $uName still answers 404 in words when no picture can be made and ffmpeg is there (no dark tile)" {
            $r = Invoke-MzRaw $mzWin.Port $u @{ 'X-Clip-Token' = $mzWin.Token }
            if ([string](Get-MzJson $mzWin '/api/shell').Missing -match '^Missing tool: ffmpeg') { Skip 'this PC has no ffmpeg the engine finds: the tool-there branch is not seen here'; return }
            Test-MzSame $r.Status 404 "the answer ($($r.Text))"; if ($r.Headers.ContainsKey('x-clip-still')) { throw 'a dark tile was sent though ffmpeg is there' }
        }
    }

    # ---------- E: the engine's version, in /api/shell and in the one-copy file (finding 7b) ----------
    $mzGit = @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    foreach ($srv in @(@('a Mac', $mzMac), @('this PC', $mzWin))) {
        $who = $srv[0]; $sv = $srv[1]
        Check "E $($who): /api/shell carries Version, VERSION's text and the commit git names for this checkout (read by the server from the .git files), and the one-copy file names the same" {
            $want = ([IO.File]::ReadAllText((Join-Path $root 'VERSION'))) -replace '\s', ''
            if ($mzGit) { $ea = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; $h = [string](& $mzGit -C $root rev-parse --short=7 HEAD 2>$null); $ok = $LASTEXITCODE -eq 0; $ErrorActionPreference = $ea; if ($ok -and $h.Trim()) { $want = "$want ($($h.Trim()))" } }
            else { Skip 'no git on this PC to name the commit: only VERSION is compared' }
            $sh = Get-MzJson $sv '/api/shell'
            Test-MzSame $sh.Version $want 'Version'
            if ($want -notmatch '^\S+ \([0-9a-f]{7}\)$') { throw "this checkout gave no commit to compare: '$want'" }
            $info = Join-Path (Join-Path $sv.Dir 'temp') "clipstudio-web-$($sv.Instance).json"
            Test-MzSame ([IO.File]::ReadAllText($info) | ConvertFrom-Json).Version $want 'the one-copy file''s Version'
        }
    }

    # ---------- H: the jobs the pages start by themselves are marked Background, the start file's reading tells them apart, and a clean stop ends them (finding 10) ----------
    $mzQ = $null
    try {
        $mzQ = Start-MzServer -Recs $mzRecs -Tag 'quit'
        $his = Invoke-MzPost $mzQ '/api/test/sleep' '{"seconds":60,"key":"his"}'; $bg = Invoke-MzPost $mzQ '/api/test/sleep-bg' '{"seconds":60,"key":"bg"}'
        $hisId = [string]($his.Text | ConvertFrom-Json).data.JobId; $bgId = [string]($bg.Text | ConvertFrom-Json).data.JobId
        Check 'H GET /api/jobs marks a job the pages start by themselves Background (true) and one he started not (false), right after State, in the order the start file reads' {
            if (-not $hisId -or -not $bgId) { throw "the jobs did not start: $($his.Status) $($his.Text) / $($bg.Status) $($bg.Text)" }
            $raw = (Invoke-MzRaw $mzQ.Port '/api/jobs' @{ 'X-Clip-Token' = $mzQ.Token }).Text
            foreach ($p in @(@($hisId, 'test.sleep', 'false'), @($bgId, 'test.sleep-bg', 'true'))) {
                if ($raw.IndexOf('{"Id":"' + $p[0] + '","Kind":"' + $p[1] + '","Page":"test","State":"running","Background":' + $p[2] + ',"Pid":') -lt 0) { throw "the job $($p[1]) is not written Id, Kind, Page, State, Background=$($p[2]): $raw" } }
            # the start file's own pattern (its re='...' line; zsh's =~ is an extended regular expression, the same as .NET's for this one), over the server's own answer
            $m = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'Start-ClipStudioWeb.command')), "(?m)^\s*re='([^']+)'"); if (-not $m.Success) { throw 'the start file has no re= line' }
            $lines = @([regex]::Matches($raw, $m.Groups[1].Value) | ForEach-Object { $(if ($_.Groups[4].Value -eq 'true') { 'BACKGROUND' } else { 'JOB' }) + ' ' + $_.Groups[2].Value + ' ' + $_.Groups[1].Value } | Sort-Object)
            Test-MzSame ($lines -join '|') (@("BACKGROUND test.sleep-bg $bgId", "JOB test.sleep $hisId") -join '|') 'the start file''s lines'
        }
        Check 'H the four kinds the pages start by themselves are registered Background (review.formats, settings.preview, post.predraft, editor.cues), and no kind started by a press is' {
            $bgKinds = @(Get-ChildItem -LiteralPath (Join-Path $root 'Routes') -Filter *.ps1 | ForEach-Object { [regex]::Matches([IO.File]::ReadAllText($_.FullName), 'Register-ClipJob -Page (\S+) -Name (\S+) -Background ') | ForEach-Object { $_.Groups[1].Value + '.' + $_.Groups[2].Value } } | Sort-Object)
            Test-MzSame ($bgKinds -join '|') 'editor.cues|post.predraft|review.formats|settings.preview|test.sleep-bg' 'the Background kinds'
        }
        Check 'H a clean stop (POST /api/shell/quit) ends the Background job with the engine and leaves his job running, as before' {
            $vj = (Invoke-MzRaw $mzQ.Port '/api/jobs' @{ 'X-Clip-Token' = $mzQ.Token }).Text | ConvertFrom-Json; $view = @($vj | ForEach-Object { $_ })      # 5.1 hands a JSON array over as one object
            $hisPid = [int](@($view | Where-Object { $_.Id -eq $hisId })[0].Pid); $bgPid = [int](@($view | Where-Object { $_.Id -eq $bgId })[0].Pid)
            $q = Invoke-MzPost $mzQ '/api/shell/quit' '{}'; Test-MzSame $q.Status 200 'the quit'
            if (-not $mzQ.Process.WaitForExit(30000)) { throw 'the server did not stop in 30 s' }
            $until = (Get-Date).AddSeconds(10); while ((Get-Process -Id $bgPid -ErrorAction SilentlyContinue) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 200 }
            $bgLeft = [bool](Get-Process -Id $bgPid -ErrorAction SilentlyContinue); $hisLeft = [bool](Get-Process -Id $hisPid -ErrorAction SilentlyContinue)
            try { Stop-Process -Id $hisPid -Force -ErrorAction SilentlyContinue } catch { }      # his test job: ended here, by the test
            if ($bgLeft) { try { Stop-Process -Id $bgPid -Force -ErrorAction SilentlyContinue } catch { }; throw "the Background job (pid $bgPid) was still running after the stop" }
            if (-not $hisLeft) { throw "his job (pid $hisPid) was ended by the stop: a stop must leave his work alone" }
        }
    } finally {
        if ($mzQ -and $mzQ.Process -and -not $mzQ.Process.HasExited) { foreach ($id in @($hisId, $bgId)) { if ($id) { try { [void](Invoke-MzPost $mzQ '/api/jobs/cancel' ('{"id":"' + $id + '"}')) } catch { } } } }
        Stop-MzServer $mzQ
    }
} finally {
    Stop-MzServer $mzMac; Stop-MzServer $mzWin
}
try { Remove-Item -LiteralPath $mzTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($mzAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
