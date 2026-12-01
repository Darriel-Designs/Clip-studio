# The pretend-Mac page walk (M2, 11-29): the nearest thing to a Mac run the PC can give. The real server (Serve-ClipStudio.ps1) is started as a child of PowerShell 7 with the
# PER-TEST Mac seam set in that child's environment ONLY (-TestHooks -Seam Platform=mac: CLIP_PLATFORM_TEST=1 and CLIP_PLATFORM=mac), a made-up recordings folder (one recording, one found
# clip, one spare clip), a scratch HOME / TEMP / APPDATA, a scrubbed environment (no key, no token, no login of the owner's) and stand-in tools first on its PATH under their Mac names
# (Tests\Web-MacWalk-Standins: ffmpeg, ffprobe, security, open, osascript, xcode-select, python3, a browser). Headless Edge (Tests\Web-Cdp.ps1) then loads each of the eleven pages,
# collects every script error and every answer the page's own requests got, and presses every control that is safe (see $mwDeny), so a page's Mac behaviour is SEEN, not read.
#
# What it FINDS is the output; it fixes no route. Every observation is classed:
#   (a) a real fault: an answer of 500 or more, an exception's words or a Windows-only place in a body, a script error, a missing file;
#   (b) a correct withdrawal: 501 / "Not available on this machine" in plain words, or a plain refusal (400 ... 499) with no leak;
#   (c) could not be judged on a PC: said in words (the tool lookups behind Common.ps1:369, the camera, Resolve, a real browser, Finder, a real Keychain).
# Each (a) must be an EXPECTED-FAULT entry in $mwExpected, by name, with its file:line and the file's owner: the test stays green on a known fault and FAILS on a new one, and the
# list printed at the end (and written to <scratch>\macwalk-findings.json) is what Tests\..\data\ops\forge\pieces\m2-faults.md is made from. When a fault is fixed, its entry is
# deleted and the test says "FIXED" for it.
#
# Nothing here posts, installs, signs in, deletes anything but its own scratch copies, starts a job (a control that starts one is listed, not pressed; one that started anyway is
# cancelled and reported), or opens a window (headless Edge only). The server and Edge are stopped at the end and the test says whether any child is left.
# Runs on its own under both hosts (the server child is always PowerShell 7, D:\Tools\pwsh7\7.7.0\pwsh.exe when this host is 5.1):
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-MacWalk-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-MacWalk-Tests.ps1
# Run-Tests.ps1 refuses CLIP_PLATFORM for a whole run, and so does this file (the seam is the CHILD's, never this process's).
# ASCII-only source.
$mwAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($mwAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The pretend-Mac page walk (PowerShell $($PSVersionTable.PSVersion)):"
. (Join-Path $PSScriptRoot 'Web-Cdp.ps1')

$mwPages = 'home', 'review', 'stages', 'library', 'post', 'brand', 'socials', 'resolve', 'settings', 'editor', 'preview'
$mwStandIns = Join-Path $PSScriptRoot 'Web-MacWalk-Standins'
$mwServerFile = Join-Path $root 'Serve-ClipStudio.ps1'
$mwHooks = ([string]$env:MACWALK_HOOKS -eq '1')      # MACWALK_HOOKS=1: the server runs with -TestHooks and the -Seam list (the routes' test-mode branches); the default runs it as a user does, the Mac seam and the file seams in its environment only
$mwPress = ([string]$env:MACWALK_PRESS -ne '0')           # MACWALK_PRESS=0: list the controls, press none (the first look at a new page)
$mwOnly = @(([string]$env:MACWALK_PAGES -split ',') | Where-Object { $_ })       # MACWALK_PAGES=home,post: only these pages
$mwShots = [string]$env:MACWALK_SHOTS                      # a folder: one picture per page is saved there
$mwPids = New-Object Collections.ArrayList                  # every process this file started (the server, Edge's main one): printed at the end
$mwFound = New-Object Collections.ArrayList                 # every observation: Page, Control, Status, Words, Route, Class, Kind
$mwMem = @{ Peak = 0.0 }

# ---- the faults the walk already knows, by name. Class (a) only. Each: Page(s) | what | file:line | owner of that file. A fault found that is not here FAILS the test. ----
# Page / Route / Kind are regexes on the finding's page, route and kind; Words is a regex on "<status> <words>". Where = file:line of the cause; Owner = who holds that file today (read from the build plan and the M-pieces).
$mwExpected = [ordered]@{
    # empty since JOIN 2 (11-29): 'ffmpeg-lookup-takes-a-windows-path-first' (Common.ps1:369-370, fixed by M4: the Streamlabs path is asked on Windows only) and
    # 'show-file-answers-500-when-this-machine-has-no-open' (Library-Model.ps1 Show-MadeClip, fixed in the join's stitch: 501) are now checks of their own below
    # Found by the JOIN 2 runs (11-29), each in one run of four on a loaded PC, both in the engine's own errors.log (class (a) by this file's rule), neither made by the join:
    'clip-stream-write-after-the-browser-hung-up' = @{ Page = '^(bare Mac: )?all$'; Route = '^errors\.log$'; Kind = 'silent-error'; Words = 'Serve-Core\.ps1:\d+ .*network name is no longer available'
        Where = 'Serve-Core.ps1:376 (the clip stream writes on after the browser closed its video request, and the engine logs that as an error)'; Owner = 'FORGE (Serve-Core.ps1: M3 / M8)' }
    'seats-file-read-while-another-writes-it' = @{ Page = '^(bare Mac: )?all$'; Route = '^errors\.log$'; Kind = 'silent-error'; Words = 'Seats\.ps1:\d+ .*seats\.json.*being used by another process'
        Where = 'Seats.ps1:248 (Read-CrewFile reads seats.json with no lock while another request or job writes it: a sharing violation, caught and logged)'; Owner = 'P5 (Seats.ps1)' }
}

# ---- controls never pressed (they start a job, post, or reach outside); matched on the control's own words ----
$mwDeny = '(?i)^(find |make |cut |extend|process|gallery|post |publish|send |upload|install|connect|record|do the rest|go on|rebuild|set up|detect|ask |regenerate|redraft|test$|check sign-in|test the |add a file|quit|stop clip studio|close clip studio)'

function Get-MwFreeGb { return [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1) }
function Get-MwMemMb($ids) { $t = 0.0; foreach ($i in $ids) { try { $t += (Get-Process -Id $i -ErrorAction Stop).WorkingSet64 } catch { } }; return [math]::Round($t / 1MB, 0) }
function Add-MwNote([string]$What, [double]$Mb) { if ($Mb -gt $mwMem.Peak) { $mwMem.Peak = $Mb }; Write-Output ("    memory: {0} = {1} MB (this machine has {2} GB free)" -f $What, $Mb, (Get-MwFreeGb)) }

# One HTTP request over a bare socket (as Web-Shell-Tests does): Status, Headers, Body (bytes), Text.
function Invoke-MwRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$SendBody = $null, [int]$TimeoutMs = 60000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream(); $lines = @("$Method $Path HTTP/1.1", "Host: 127.0.0.1:$Port", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        $bb = $(if ($null -ne $SendBody) { [Text.Encoding]::UTF8.GetBytes($SendBody) } else { New-Object byte[] 0 })
        if ($Method -notin 'GET', 'HEAD' -or $bb.Length) { $lines += "Content-Length: $($bb.Length)" }
        $req = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $s.Write($req, 0, $req.Length); if ($bb.Length) { $s.Write($bb, 0, $bb.Length) }
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 65536
        while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
        $all = $ms.ToArray()
    } finally { $c.Close() }
    $sep = -1; for ($i = 0; $i -lt $all.Length - 3; $i++) { if ($all[$i] -eq 13 -and $all[$i + 1] -eq 10 -and $all[$i + 2] -eq 13 -and $all[$i + 3] -eq 10) { $sep = $i; break } }
    if ($sep -lt 0) { throw 'no HTTP answer came back' }
    $head = [Text.Encoding]::ASCII.GetString($all, 0, $sep) -split "`r`n"; $status = [int](($head[0] -split ' ')[1]); $hd = @{}
    foreach ($l in $head[1..($head.Count - 1)]) { $ix = $l.IndexOf(':'); if ($ix -gt 0) { $k = $l.Substring(0, $ix).Trim().ToLower(); if (-not $hd.ContainsKey($k)) { $hd[$k] = @() }; $hd[$k] += $l.Substring($ix + 1).Trim() } }
    $body = New-Object byte[] ($all.Length - $sep - 4); [Array]::Copy($all, $sep + 4, $body, 0, $body.Length)
    if ($hd.ContainsKey('transfer-encoding') -and ($hd['transfer-encoding'] -join '') -match 'chunked') {
        $out = New-Object IO.MemoryStream; $p = 0
        while ($p -lt $body.Length) { $e = $p; while ($e -lt $body.Length - 1 -and -not ($body[$e] -eq 13 -and $body[$e + 1] -eq 10)) { $e++ }
            $size = [Convert]::ToInt32(([Text.Encoding]::ASCII.GetString($body, $p, $e - $p) -split ';')[0].Trim(), 16); if ($size -eq 0) { break }; $out.Write($body, $e + 2, $size); $p = $e + 2 + $size + 2 }
        $body = $out.ToArray()
    }
    return [pscustomobject]@{ Status = $status; Headers = $hd; Body = $body; Text = [Text.Encoding]::UTF8.GetString($body) }
}
function Get-MwSession($s) {
    $r = Invoke-MwRaw $s.Port ('/?t=' + $s.Token); if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-MwGet($s, $sess, [string]$Path) { return (Invoke-MwRaw $s.Port $Path @{ Cookie = $sess.Cookie }) }
function Invoke-MwPost($s, $sess, [string]$Path, [string]$Json = '{}') {
    return (Invoke-MwRaw $s.Port $Path @{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' } 'POST' $Json)
}

# ---- what a body must not hold on a Mac ----
$mwOwnRoots = New-Object Collections.ArrayList
function Find-MwLeak([string]$Text) {
    if (-not $Text) { return '' }
    $m = [regex]::Match($Text, '(?i)(at <ScriptBlock>|At line:\d+|CategoryInfo|FullyQualifiedErrorId|\b[A-Za-z.]+Exception\b|is not recognized as|Cannot (bind|index|find|convert|call)|null-valued expression|You cannot call a method|Object reference not set|Index was outside|The term ''[^'']+'' is not|Missing (an )?argument|Unexpected token)')
    if ($m.Success) { return "an exception's words: '$($m.Value)'" }
    foreach ($p in [regex]::Matches($Text, '(?i)(?<![A-Za-z0-9])[A-Z]:\\{1,2}[^\s"''<>|*?,;]+')) {
        $v = $p.Value -replace '\\\\', '\'; $own = $false
        foreach ($r in $mwOwnRoots) { if ($v.StartsWith($r, [StringComparison]::OrdinalIgnoreCase) -or ($v -replace '/', '\').StartsWith($r, [StringComparison]::OrdinalIgnoreCase)) { $own = $true; break } }
        if (-not $own) { return "a Windows place: '$($p.Value)'" }
    }
    if ($Text -match '(?i)\b(powershell|ffmpeg|ffprobe|msedge|explorer|taskkill)\.exe\b') { return "a Windows program name: '$($Matches[0])'" }
    return ''
}
function Add-MwFinding([string]$Page, [string]$Control, $Status, [string]$Words, [string]$Route, [string]$Kind) {
    $Page = "$($script:mwPrefix)$Page"; $leak = Find-MwLeak ([string]$Words)      # on the whole body, before it is cut for the list
    $w = ([string]$Words -replace '\s+', ' ').Trim(); if ($w.Length -gt 300) { $w = $w.Substring(0, 300) }
    $class = 'ok'; $why = ''
    if ($Kind -eq 'script-error') { $class = 'a'; $why = 'a script error' }
    elseif ($Kind -eq 'not-found-file') { $class = 'a'; $why = 'a file the page asked for is not there' }
    elseif ($Kind -eq 'silent-error') { $class = 'a'; $why = 'an error the engine caught and wrote to errors.log without telling the page' }
    elseif ($Kind -eq 'not-judged') { $class = 'c' }
    elseif ($Kind -eq 'not-pressed') { $class = 'c' }
    else {
        $st = [int]$Status
        if ($leak) { $class = 'a'; $why = "leaks $leak" }
        elseif ($st -eq 501) { $class = 'b'; $why = 'withdrawn in plain words (501)' }
        elseif ($st -ge 500 -and $w -match '(?i)not available on this (machine|computer)') { $class = 'a'; $why = "a thing this machine cannot do answered $st, not 501 (the words are plain, the status is a failure)" }
        elseif ($st -ge 500) { $class = 'a'; $why = "an answer of $st" }
        elseif ($w -match '(?i)not available on this (machine|computer)') { $class = 'b'; $why = 'withdrawn in plain words' }
        elseif ($st -ge 400) { $class = 'b'; $why = "a plain refusal ($st)" }
        elseif ($st -eq 0) { $class = 'a'; $why = 'no answer at all' }
    }
    $key = "$Page|$Route|$Kind|$Status|$($w.Substring(0, [Math]::Min(60, $w.Length)))"
    foreach ($f in $mwFound) { if ($f.Key -eq $key) { return $f } }
    $o = [pscustomobject]@{ Key = $key; Page = $Page; Control = $Control; Status = $Status; Words = $w; Route = $Route; Class = $class; Kind = $Kind; Why = $why; Name = '' }
    [void]$mwFound.Add($o); return $o
}

# =====================================================================================================================================================================
# set-up: the made-up world
# =====================================================================================================================================================================
$mwReady = $true
$mwTag = [Guid]::NewGuid().ToString('N').Substring(0, 10)
$mwRoot = Join-Path ([IO.Path]::GetTempPath()) ("clipstudio-macwalk-$mwTag")
$mwPwsh = $null
if ($PSVersionTable.PSEdition -eq 'Core') { $mwPwsh = (Get-Process -Id $PID).Path } elseif (Test-Path -LiteralPath 'D:\Tools\pwsh7\7.7.0\pwsh.exe') { $mwPwsh = 'D:\Tools\pwsh7\7.7.0\pwsh.exe' }
$mwGen = $null
foreach ($c in @(Get-Command ffprobe.exe -ErrorAction SilentlyContinue | ForEach-Object { Join-Path (Split-Path $_.Source -Parent) 'ffmpeg.exe' }) + @((Join-Path $root 'tools\ffmpeg'), 'C:\Program Files\Streamlabs OBS\resources\app.asar.unpacked\node_modules\obs-studio-node\ffmpeg.exe')) {
    if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) { $mwGen = $c; break }
}
if ($env:CLIP_PLATFORM) { Skip 'the pretend-Mac walk: CLIP_PLATFORM is set in this process; the Mac seam is the server child''s only, never a whole run''s'; $mwReady = $false }
elseif (-not $mwPwsh) { Skip 'the pretend-Mac walk: PowerShell 7 (the server child) is not here'; $mwReady = $false }
elseif (-not $script:WebEdgeExe) { Skip 'the pretend-Mac walk: Microsoft Edge is not here (headless Edge drives the pages)'; $mwReady = $false }
elseif (-not $mwGen) { Skip 'the pretend-Mac walk: no ffmpeg to make the two tiny test videos with'; $mwReady = $false }
elseif ((Get-MwFreeGb) -lt 8) { Skip "the pretend-Mac walk: only $(Get-MwFreeGb) GB of memory free, the floor is 8"; $mwReady = $false }
elseif (-not $IsWindows -and $PSVersionTable.PSEdition -eq 'Core') { Skip 'the pretend-Mac walk is the PC''s stand-in for a Mac: on a real Mac run the app itself'; $mwReady = $false }

$mwServer = $null; $mwEdge = $null; $mwSess = $null
$mwErrFile = Join-Path $root 'errors.log'; $mwErrFrom = 0; if (Test-Path -LiteralPath $mwErrFile) { $mwErrFrom = (Get-Item -LiteralPath $mwErrFile).Length }      # the engine's own silent-error log (Add-SilentError): what the walk adds to it is read at the end
if ($mwReady) {
    foreach ($d in 'recs', 'home', 'temp', 'appdata', 'localappdata', 'work', 'cache', 'jobs', 'trash', 'files', 'sounds', 'upload', 'chat', 'feedback', 'logs', 'edge', 'shots') { [void](New-Item -ItemType Directory -Force (Join-Path $mwRoot $d)) }
    foreach ($r in @($mwRoot, $root, $PSScriptRoot)) { [void]$mwOwnRoots.Add(($r.TrimEnd('\') + '\')) ; [void]$mwOwnRoots.Add($r.TrimEnd('\')) }
    $mwRecs = Join-Path $mwRoot 'recs'; $mwLog = Join-Path $mwRoot 'logs\standins.log'; $mwPng = Join-Path $mwRoot 'files\one.png'
    [IO.File]::WriteAllBytes($mwPng, [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='))
    # the recording, one found clip and one spare clip (the spare is the one the delete is tried on), named as the app names them (spaces, ' at 0-00-03')
    $mwStem = '2026-11-01 10-00-00'; $mwClipDir = Join-Path $mwRecs "Highlights\$mwStem"; [void](New-Item -ItemType Directory -Force $mwClipDir)
    $mwClip1 = "$mwStem highlight 01 at 0-00-03"; $mwClip2 = "$mwStem highlight 02 at 0-00-04"
    $mwOk = $true
    foreach ($job in @(@((Join-Path $mwRecs "$mwStem.mkv"), '6', 'mkv'), @((Join-Path $mwClipDir "$mwClip1.mp4"), '3', 'mp4'), @((Join-Path $mwClipDir "$mwClip2.mp4"), '2', 'mp4'))) {
        $a = @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', "testsrc=size=320x240:rate=15:duration=$($job[1])", '-f', 'lavfi', '-i', "sine=frequency=440:duration=$($job[1])", '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest')
        if ($job[2] -eq 'mp4') { $a += @('-movflags', '+faststart') }
        $a += $job[0]
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $mwGen; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true
        $psi.Arguments = ($a | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
        $p = [Diagnostics.Process]::Start($psi); $errT = $p.StandardError.ReadToEndAsync(); [void]$p.WaitForExit(60000)
        if (-not (Test-Path -LiteralPath $job[0])) { $mwOk = $false }
    }
    $mwFmt = Join-Path $mwClipDir 'Formatted'; [void](New-Item -ItemType Directory -Force $mwFmt)      # the finished clips (the Preview and the Library list these)
    foreach ($n in $mwClip1, $mwClip2) { if (Test-Path -LiteralPath (Join-Path $mwClipDir "$n.mp4")) { Copy-Item -LiteralPath (Join-Path $mwClipDir "$n.mp4") -Destination (Join-Path $mwFmt "$n mix 9x16.mp4") } }
    if (-not $mwOk) { Skip "the pretend-Mac walk: $mwGen could not make the test videos"; $mwReady = $false }
}
if ($mwReady) {
    $mkEntry = { param($n, $at, $score) [ordered]@{ clip = $n; title = ''; reason = ''; score = $score; why = 'A made-up clip for the pretend-Mac walk.'; hookNote = ''; payoffNote = ''; payoff = 0; source = 'bot'; loud = -14.0; recStart = $at; recLength = 3; needsHeadline = $true
        stage = 'look'; stages = [ordered]@{ understand = [ordered]@{ state = 'done'; line = 'Made up.'; by = 'the test' } } } }
    $clips = @((& $mkEntry $mwClip1 3 900), (& $mkEntry $mwClip2 4 800))
    [IO.File]::WriteAllText((Join-Path $mwClipDir 'clips.json'), (ConvertTo-Json -InputObject $clips -Depth 8), (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText((Join-Path $mwClipDir 'highlights.txt'), "Highlights from $mwStem.mkv`r`nMade up for the pretend-Mac walk.`r`n", (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText((Join-Path $mwRoot 'files\resolve.json'), '{"installed": false, "running": false}')      # Resolve is never looked for: the stand-in says it is not there (Read-ClipResolveStub)
    foreach ($f in 'settings.json', 'seen.json', 'brand.json', 'seats.json', 'socials.json', 'postqueue.json', 'postdrafts.json') { [IO.File]::WriteAllText((Join-Path $mwRoot "files\$f"), '{}') }
    [IO.File]::WriteAllText((Join-Path $mwRoot 'files\postqueue.json'), '[]'); [IO.File]::WriteAllText((Join-Path $mwRoot 'files\postdrafts.json'), '[]')
    Check 'the stand-ins are there, and the test is running as a PC pretending: this process holds no CLIP_PLATFORM (the Mac seam is the server child''s alone)' {
        foreach ($f in 'ffmpeg.cmd', 'ffprobe.cmd', 'security.ps1', 'open.ps1', 'osascript.ps1', 'xcode-select.ps1', 'python3.ps1', 'browser-standin.cmd') { if (-not (Test-Path -LiteralPath (Join-Path $mwStandIns $f))) { throw "missing stand-in $f" } }
        if ($env:CLIP_PLATFORM -or $env:CLIP_PLATFORM_TEST) { throw 'the seam is set in this process' }
    }
}

# =====================================================================================================================================================================
# the server child: PowerShell 7, the Mac seam, a scrubbed environment
# =====================================================================================================================================================================
function Start-MwServer([switch]$Bare) {
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $mwPwsh; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $env0 = $psi.EnvironmentVariables; $env0.Clear()
    $sysroot = [string]$env:SystemRoot; if (-not $sysroot) { $sysroot = 'C:\Windows' }
    $set = @{ SystemRoot = $sysroot; windir = $sysroot; ComSpec = "$sysroot\System32\cmd.exe"; PATHEXT = '.COM;.EXE;.BAT;.CMD'; OS = 'Windows_NT'; PROCESSOR_ARCHITECTURE = 'AMD64'; NUMBER_OF_PROCESSORS = [string]$env:NUMBER_OF_PROCESSORS
        COMPUTERNAME = 'MACWALK'; USERNAME = 'macwalk'; ProgramData = [string]$env:ProgramData
        PATH = $(if ($Bare) { "$sysroot\System32;$sysroot" } else { $mwStandIns + ';' + "$sysroot\System32;$sysroot" })      # no ffmpeg, no python, no claude, no Edge but the stand-ins (a bare Mac: not even those)
        HOME = (Join-Path $mwRoot 'home'); USERPROFILE = (Join-Path $mwRoot 'home'); TEMP = (Join-Path $mwRoot 'temp'); TMP = (Join-Path $mwRoot 'temp'); TMPDIR = (Join-Path $mwRoot 'temp')
        APPDATA = (Join-Path $mwRoot 'appdata'); LOCALAPPDATA = (Join-Path $mwRoot 'localappdata')
        CLIP_WORK_DIR = (Join-Path $mwRoot 'work'); CLIP_CACHE_DIR = (Join-Path $mwRoot 'cache'); CLIP_JOBS_DIR = (Join-Path $mwRoot 'jobs'); CLIP_TRASH_DIR = (Join-Path $mwRoot 'trash')
        CLIP_BROWSER_EXE = $(if ($Bare) { Join-Path $mwRoot 'no-browser-here' } else { Join-Path $mwStandIns 'browser-standin.cmd' }); CLIPWALK_LOG = $mwLog; CLIPWALK_PNG = $mwPng
        CLIP_RESOLVE_STUB = (Join-Path $mwRoot 'files\resolve.json'); CLIP_KEYCHAIN_EXE = $(if ($Bare -or -not $mwHooks) { $null } else { Join-Path $PSScriptRoot 'Stand-In-Security.ps1' }); CLIP_KEYCHAIN_STATE = (Join-Path $mwRoot 'files\keychain.json'); CLIP_KEYCHAIN_LOG = (Join-Path $mwRoot 'logs\keychain.log') }
    $set['CLIP_PLATFORM_TEST'] = '1'; $set['CLIP_PLATFORM'] = 'mac'      # the per-test Mac seam: this child's environment, nobody else's
    $set['CLIP_BRAND_FILE'] = "$mwRoot\files\brand.json"; $set['CLIP_SEATS_FILE'] = "$mwRoot\files\seats.json"; $set['CLIP_SOCIALS_FILE'] = "$mwRoot\files\socials.json"; $set['CLIP_POSTQUEUE_FILE'] = "$mwRoot\files\postqueue.json"
    $set['CLIP_POSTDRAFTS_FILE'] = "$mwRoot\files\postdrafts.json"; $set['CLIP_POSTEDLOG_FILE'] = "$mwRoot\files\posted.csv"; $set['CLIP_SOUNDS_DIR'] = "$mwRoot\sounds"; $set['CLIP_CHAT_DIR'] = "$mwRoot\chat"; $set['CLIP_FEEDBACK_DIR'] = "$mwRoot\feedback"; $set['CLIP_SEEN_FILE'] = "$mwRoot\files\seen.json"
    foreach ($k in $set.Keys) { if ($null -ne $set[$k]) { $env0[$k] = [string]$set[$k] } }
    $seam = @("Platform=mac", "BrandFile=$mwRoot\files\brand.json", "SeatsFile=$mwRoot\files\seats.json", "SocialsFile=$mwRoot\files\socials.json", "PostQueueFile=$mwRoot\files\postqueue.json", "PostDraftsFile=$mwRoot\files\postdrafts.json",
        "PostedLogFile=$mwRoot\files\posted.csv", "SoundsDir=$mwRoot\sounds", "UploadDir=$mwRoot\upload", "ChatDir=$mwRoot\chat", "FeedbackDir=$mwRoot\feedback") -join ';'
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $mwServerFile, '-PrintUrl') + $(if ($mwHooks) { @('-TestHooks') } else { @() }) + @('-Recordings', $mwRecs, '-Instance', "macwalk-$(if ($Bare) { 'bare-' })$mwTag", '-SettingsFile', (Join-Path $mwRoot 'files\settings.json'),
        '-SeenFile', (Join-Path $mwRoot 'files\seen.json'), '-LogFile', (Join-Path $mwRoot 'logs\server.log')) + $(if ($mwHooks) { @('-Seam', $seam) } else { @() })
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); [void]$mwPids.Add($p.Id)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result; if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4)
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = ($u.Query -replace '^\?t=', ''); Url = $first.Substring(4) }
}
function Stop-MwEverything {
    if ($mwEdge) { try { Stop-WebEdge $mwEdge } catch { } ; $script:mwEdge = $null }
    if ($mwServer -and $mwServer.Process -and -not $mwServer.Process.HasExited) {
        # the server AND every process under it (a job it started). Process.Kill($true) is .NET Core's: under Windows PowerShell 5.1 it throws, and Kill() alone left a
        # job child running a few seconds after (JOIN 2, 11-29: 'left: pwsh.exe' twice under 5.1, never under 7), so there the tree is walked by parent id, deepest first
        $mwTree = $true; try { $mwServer.Process.Kill($true) } catch { $mwTree = $false }
        if (-not $mwTree) { foreach ($k in @(Get-MwDescendants $mwServer.Process)) { try { Stop-Process -Id $k -Force -ErrorAction Stop } catch { } }; try { $mwServer.Process.Kill() } catch { } }
        try { [void]$mwServer.Process.WaitForExit(8000) } catch { } }
}
# The processes under $Top (children, their children ...), deepest first: only ones started after $Top itself, so a reused process id is never taken for a child.
function Get-MwDescendants($Top) {
    $all = @(); try { $all = @(Get-CimInstance Win32_Process -ErrorAction Stop) } catch { return @() }
    $since = $Top.StartTime; $out = New-Object Collections.ArrayList; $q = @([int]$Top.Id)
    while ($q.Count) {
        $next = @()
        foreach ($p in $q) { foreach ($c in @($all | Where-Object { $_.ParentProcessId -eq $p -and $_.CreationDate -ge $since })) { if (-not $out.Contains([int]$c.ProcessId)) { [void]$out.Add([int]$c.ProcessId); $next += [int]$c.ProcessId } } }
        $q = $next
    }
    $out.Reverse(); return @($out)
}
function Get-MwLeftovers {
    $o = @(); try { $o = @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($mwTag) } | ForEach-Object { "$($_.Name) $($_.ProcessId)" }) } catch { }
    return $o
}

try {
if ($mwReady) {
    Add-MwNote 'before the server' (Get-MwMemMb @())
    $mwServer = Start-MwServer
    $mwSess = Get-MwSession $mwServer
    Add-MwNote 'the server child (pwsh 7)' (Get-MwMemMb @($mwServer.Process.Id))
    Write-Output "    started: server pid $($mwServer.Process.Id) on port $($mwServer.Port)"
}

# ---------- the pretend Mac is really in force in the server child, before anything is pressed ----------
if ($mwReady) {
    Check 'the server child is a pretend Mac (looks: not available here; the test seam is on; the Mac name of ffmpeg is not .exe) and a made-up world: one recording, one clip, no real recordings folder' {
        $l = Invoke-MwGet $mwServer $mwSess '/api/shell/looks'; if ($l.Status -ne 200) { throw "looks answered $($l.Status)" }
        $j = $l.Text | ConvertFrom-Json; if ($j.Applies -ne 'none') { throw "the server is not a Mac: Applies = $($j.Applies)" }
        if ($mwHooks) { $f = Invoke-MwGet $mwServer $mwSess '/api/test/fileops'; if ($f.Status -ne 200) { throw "the test hooks are not on ($($f.Status))" } }
        $sh = Invoke-MwGet $mwServer $mwSess '/api/shell'; if ($sh.Status -ne 200) { throw "shell answered $($sh.Status)" }
        $d = $sh.Text | ConvertFrom-Json; if (@($d.Pages).Count -lt 10) { throw "the shell lists $(@($d.Pages).Count) pages" }
        if ($mwRecs -notlike "$mwRoot*") { throw 'the recordings folder is not the made-up one' }
    }
}

# =====================================================================================================================================================================
# the tool lookups on the pretend Mac: how the stand-ins are found, and what cannot be proved on a PC
# =====================================================================================================================================================================
# The whole-suite pretend Mac died on these lookups and J2 made the suite refuse that run instead of fixing it (11-29, Team A's look), so no suite row covers them. Standins\Probe-Lookups.ps1 is run
# in a PowerShell 7 child of its own (Common.ps1 loaded, the per-test seam set in THAT child only, the stand-ins first on its PATH) and says, from the engine's own functions, which ffmpeg Get-ClipFfmpeg
# gives, which python3, security, open, osascript and browser. A stand-in is found as the Mac finds a program, by its Mac name on the PATH (as ffmpeg.cmd / python3.ps1: Get-Command adds the extension):
# Process.Start runs ffmpeg.cmd when it is given the full name WITH .cmd, `& dir\ffprobe` finds ffprobe.cmd, but Test-Path 'dir\ffprobe' and Process.Start 'dir\ffprobe' (the Mac name beside the
# ffmpeg that was found) find nothing; and a stand-in with NO extension cannot be run by the engine's own `& (Join-Path ... 'ffprobe')` on Windows at all: Windows opens its "Open with" window for a
# file with no extension (measured 11-29 2:32 am, two windows, closed). So a stand-in is a .cmd (ffmpeg, ffprobe) or a .ps1.
if ($mwReady) {
    [IO.File]::WriteAllText((Join-Path $mwRoot 'in.mp4'), 'not a real video: the stand-ins never read it'); [void](New-Item -ItemType Directory -Force (Join-Path $mwRoot 'home'))
    $mwLogLookup = Join-Path $mwRoot 'logs\lookup.log'
    $pi = New-Object Diagnostics.ProcessStartInfo; $pi.FileName = $mwPwsh; $pi.UseShellExecute = $false; $pi.CreateNoWindow = $true; $pi.RedirectStandardOutput = $true; $pi.RedirectStandardError = $true
    $pi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $mwStandIns 'Probe-Lookups.ps1')`" -Root `"$root`" -StandIns `"$mwStandIns`" -Work `"$mwRoot`" -Log `"$mwLogLookup`""
    $pp = [Diagnostics.Process]::Start($pi); [void]$mwPids.Add($pp.Id); $ppErr = $pp.StandardError.ReadToEndAsync(); $ppOut = $pp.StandardOutput.ReadToEndAsync()
    if (-not $pp.WaitForExit(120000)) { try { $pp.Kill($true) } catch { } }
    $mwLook = $null; try { $mwLook = ([string]$ppOut.Result).Trim().Split("`n")[-1] | ConvertFrom-Json } catch { $mwLook = $null }
    $mwStLog = ''; if (Test-Path -LiteralPath $mwLogLookup) { $mwStLog = [IO.File]::ReadAllText($mwLogLookup) }
    Check 'the Mac names are the Mac names: Get-ClipToolName gives ffmpeg and ffprobe with no .exe, and the probe child is a pretend Mac' {
        if (-not $mwLook) { throw "the probe gave nothing: $($ppErr.Result)" }
        if (-not $mwLook.isMac -or $mwLook.toolName -ne 'ffmpeg' -or $mwLook.probeName -ne 'ffprobe') { throw "isMac=$($mwLook.isMac) toolName=$($mwLook.toolName) probeName=$($mwLook.probeName)" }
    }
    Check 'the Mac branch finds python3, security, open and osascript by their Mac names on the PATH (the stand-ins), and the browser by CLIP_BROWSER_EXE' {
        foreach ($p in @(@('python', 'python3.ps1'), @('security', 'security.ps1'), @('open', 'open.ps1'), @('osascript', 'osascript.ps1'), @('browser', 'browser-standin.cmd'))) {
            $got = [string]$mwLook.($p[0]); if (-not $got.EndsWith($p[1], [StringComparison]::OrdinalIgnoreCase) -or -not $got.StartsWith($mwStandIns, [StringComparison]::OrdinalIgnoreCase)) { throw "$($p[0]): '$got' is not the stand-in $($p[1])" } }
    }
    Check 'a stand-in ffmpeg and ffprobe run through the engine''s own callers (Invoke-ClipFfmpeg: a still comes back; `& dir\ffprobe`: a length comes back), each call recorded by the stand-in' {
        if ($mwLook.stillExit -ne 0 -or -not $mwLook.stillMade) { throw "no still through the stand-in (exit $($mwLook.stillExit), made $($mwLook.stillMade))" }
        if ([string]$mwLook.length -ne '5.000000') { throw "the length through the stand-in is '$($mwLook.length)'" }
        if ($mwStLog -notmatch '(?m)^ffmpeg .*-frames:v 1' -or $mwStLog -notmatch '(?m)^ffprobe .*format=duration') { throw "the stand-in log lacks the calls: $mwStLog" }
    }
    $o1 = Add-MwFinding 'all' 'the tool lookup' 200 "Get-ClipFfmpeg answers '$($mwLook.ffmpeg)' and Get-FullFfmpeg '$($mwLook.fullFfmpeg)'" 'Get-ClipFfmpeg' 'tool-lookup'
    if ([string]$mwLook.ffmpeg -like '*Streamlabs*') {      # judged by the ANSWER (it was: whether this PC has Streamlabs at all, which stayed true after the fix)
        $o1.Class = 'a'; $o1.Why = 'a Windows place before the Mac branch'
        $o1.Words = "On a Mac-pretending PC that has Streamlabs, Get-ClipFfmpeg answers the Streamlabs ffmpeg.exe (Common.ps1:369-370 is tried on every machine, before the Mac branch at :371-373), so the stand-in under its Mac name is never reached, and ffprobe is then looked for beside it by its Mac name with no extension (a PC finds that through `&` only, not through Test-Path or Process.Start): '$($mwLook.ffmpeg)'"
    } elseif ([string]$mwLook.ffmpeg -like '*ffmpeg.cmd') { $o1.Class = 'ok'; $o1.Why = 'the stand-in was found by the Mac branch (Common.ps1:371)' }
    else { $o1.Class = 'a'; $o1.Why = 'ffmpeg was not found the way the Mac finds it'; $o1.Words = "Get-ClipFfmpeg answered '$($mwLook.ffmpeg)'" }
    Check 'the tool lookup on the pretend Mac reaches the stand-in ffmpeg through the Mac branch (Common.ps1:371), not a Windows place, on a PC that has Streamlabs too (was EXPECTED-FAULT ffmpeg-lookup-takes-a-windows-path-first)' {
        if ([string]$mwLook.ffmpeg -notlike "$mwStandIns*ffmpeg.cmd") { throw "Get-ClipFfmpeg answered '$($mwLook.ffmpeg)' (Streamlabs on this PC: $($mwLook.streamlabs))" } }
    $o2 = Add-MwFinding 'all' 'the tool lookup' 200 'Get-FullFfmpeg' 'Get-FullFfmpeg' 'not-judged'
    $o2.Words = "Common.ps1:362 looks in tools\ffmpeg for a file named exactly 'ffmpeg' (answered '$($mwLook.fullFfmpeg)'). On a PC a program has .exe, so it finds none, and a stand-in with the exact name cannot be run by the engine's own `& dir\ffprobe` calls (Common.ps1:184, :407, :1294, :1595, Change-Clip, Convert-Clip ...): Windows opens its 'Open with' window. Not exercisable on a PC; first item for a real Mac."
}

# =====================================================================================================================================================================
# the walk: headless Edge, every page
# =====================================================================================================================================================================
$mwHook = @'
(function () {
  var W = window; if (W.__mw) { return; }
  var mw = W.__mw = { errs: [], reqs: [] };
  W.addEventListener('error', function (e) {
    if (e.target && e.target !== W && e.target.tagName) {
      var src = e.target.src || e.target.href || '';
      if (src.indexOf(location.origin + '/api/') === 0 || src.indexOf(location.origin + '/media/') === 0) {      // a picture or clip the server's own route did not give: ask the route again for its status and words, so it is judged as an answer
        f2(src, { credentials: 'same-origin' }).then(function (r) { return r.text().then(function (t) { mw.reqs.push({ m: 'GET', u: src, s: r.status, b: String(t).substring(0, 300) }); }); }, function (err) { mw.reqs.push({ m: 'GET', u: src, s: 0, b: String(err) }); });
      } else { mw.errs.push('resource: ' + e.target.tagName + ' ' + src); }
      return;
    }
    mw.errs.push('error: ' + (e.message || '') + ' ' + (e.filename || '') + ':' + (e.lineno || ''));
  }, true);
  W.addEventListener('unhandledrejection', function (e) { mw.errs.push('rejection: ' + String((e.reason && e.reason.message) || e.reason)); });
  var ce = console.error; console.error = function () { try { mw.errs.push('console.error: ' + Array.prototype.join.call(arguments, ' ')); } catch (x) { } return ce.apply(console, arguments); };
  var f = W.fetch, f2 = W.fetch.bind(W);
  W.fetch = function (u, o) {
    var url = String((u && u.url) || u), m = (o && o.method) || 'GET';
    return f.apply(this, arguments).then(function (r) {
      var c = r.clone(); c.text().then(function (t) { mw.reqs.push({ m: m, u: url, s: r.status, b: String(t).substring(0, 600) }); }, function () { mw.reqs.push({ m: m, u: url, s: r.status, b: '' }); });
      return r;
    }, function (err) { mw.reqs.push({ m: m, u: url, s: 0, b: String(err) }); throw err; });
  };
  mw.list = function () {
    var out = [], nodes = document.querySelectorAll('button, [role=button], [role=tab], [role=switch], a[href], input:not([type=hidden]), select, textarea, summary');
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]; if (n.closest && n.closest('#side-menu')) { continue; }
      var r = n.getClientRects(), vis = !!(r.length && r[0].width > 0 && r[0].height > 0) && getComputedStyle(n).visibility !== 'hidden';
      var name = (n.getAttribute('aria-label') || n.textContent || n.title || n.placeholder || n.value || '').replace(/\s+/g, ' ').trim().substring(0, 80);
      n.setAttribute('data-mw', String(i));
      out.push({ i: i, tag: n.tagName.toLowerCase(), type: n.type || '', role: n.getAttribute('role') || '', name: name, disabled: !!n.disabled || n.getAttribute('aria-disabled') === 'true', vis: vis, href: n.getAttribute('href') || '' });
    }
    return out;
  };
  // an svg shape (the Stages floor's sections, role button) has no click(): it is pressed with the same click event a hand's press sends
  mw.press = function (i) { var n = document.querySelector('[data-mw="' + i + '"]'); if (!n) { return false; } if (typeof n.click === 'function') { n.click(); } else { n.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true })); } return true; };
  mw.toasts = function () { var b = document.getElementById('ui-toasts'); return b ? b.textContent : ''; };
  mw.text = function () { var t = []; var h = document.getElementById('host'); return h ? h.innerText : document.body.innerText; };
})();
'@
$mwPrimary = @{ home = '/api/home'; review = '/api/review'; stages = '/api/stages'; library = '/api/library/rows'; post = '/api/post'; brand = '/api/brand'; socials = '/api/socials'; resolve = '/api/resolve'; settings = '/api/settings'; editor = '/api/editor'; preview = '/api/preview' }
$mwPrefix = ''; $mwClipRel = ''; $mwHookChecked = $false; $mwHookOk = $false; $mwJobsSeen = @{}; $mwControls = @{}        # page -> list of "name (tag)" seen
$mwPressed = @{}         # page -> count pressed
$mwWords = '(?i)(Recycle Bin|Streamlabs|AppData|Windows account|Windows user|File Explorer|Explorer\b|\.exe\b|PowerShell|Microsoft Edge|Task Manager|Start menu)'

$mwCheapJobs = 'review.formats', 'settings.preview'      # the two still-makers a page starts by itself (one frame of the tiny clip): left to finish, because a cancelled one leaves a picture the page then cannot load
function Stop-MwJobs {
    $n = 0
    try {
        $until = (Get-Date).AddSeconds(25)
        while ((Get-Date) -lt $until) { $jr = Invoke-MwGet $mwServer $mwSess '/api/jobs'; $run = @($jr.Text | ConvertFrom-Json | Where-Object { $_ -and [string]$_.State -eq 'running' -and $mwCheapJobs -contains [string]$_.Kind }); if (-not $run.Count) { break }; Start-Sleep -Milliseconds 400 }
        $jr = Invoke-MwGet $mwServer $mwSess '/api/jobs'
        if ($jr.Status -eq 200) { foreach ($jb in @($jr.Text | ConvertFrom-Json)) { if ($jb -and [string]$jb.State -eq 'running') { [void](Invoke-MwPost $mwServer $mwSess '/api/jobs/cancel' (ConvertTo-Json -Compress @{ id = [string]$jb.Id })); $n++ } } }
    } catch { }
    return $n
}function Get-MwPageText([string]$Key) { try { return [string](Invoke-WebJs $mwEdge 'window.__mw ? window.__mw.text() : ""') } catch { return '' } }
function Invoke-MwPageWalk([string]$Key, $Edge) {
    $url = $mwServer.Url + '&page=' + $Key + '&menu=folded'
    if ($mwClipRel) { $url += '&clip=' + [uri]::EscapeDataString($mwClipRel) }
    [void](Invoke-WebCdp $Edge 'Page.navigate' @{ url = $url })
    $ready = $true; try { Wait-WebReady $Edge $Key 40 } catch { $ready = $false }
    $own = Invoke-WebJs $Edge 'JSON.stringify({errs: (window.__mw ? window.__mw.errs : ["no hook"]), reqs: (window.__mw ? window.__mw.reqs : [])})'
    if (-not $ready) { [void](Add-MwFinding $Key '(opening the page)' 0 'the page did not get ready in 40 s' "page-$Key" 'script-error') }
    Start-Sleep -Milliseconds 900
    $sum = [pscustomobject]@{ Page = $Key; Ready = $ready; Controls = 0; Pressed = 0; Requests = 0 }
    $seenErr = 0; $seenReq = 0
    $take = {
        param($ctl)
        $st = Invoke-WebJs $Edge 'JSON.stringify({errs: window.__mw.errs, reqs: window.__mw.reqs, toast: window.__mw.toasts()})' | ConvertFrom-Json
        $e = @($st.errs); $r = @($st.reqs)
        for ($i = $script:mwSeenErr; $i -lt $e.Count; $i++) { $kind = 'script-error'; if ([string]$e[$i] -like 'resource:*') { $kind = 'not-found-file' }; [void](Add-MwFinding $Key $ctl 0 ([string]$e[$i]) "page-$Key" $kind) }
        for ($i = $script:mwSeenReq; $i -lt $r.Count; $i++) {
            $q = $r[$i]; $path = ([string]$q.u -replace '^https?://[^/]+', '' -replace '\?.*$', ''); $sum.Requests++
            if ([int]$q.s -ge 400 -or [int]$q.s -eq 0 -or ([string]$q.b -match '(?i)not available on this') -or (Find-MwLeak ([string]$q.b))) { [void](Add-MwFinding $Key $ctl $q.s ([string]$q.b) "$($q.m) $path" 'request') }
        }
        $script:mwSeenErr = $e.Count; $script:mwSeenReq = $r.Count
        if ($st.toast) { $lk = Find-MwLeak ([string]$st.toast); if ($lk) { [void](Add-MwFinding $Key $ctl 200 ([string]$st.toast) "toast on $Key" 'toast') } }
    }
    $script:mwSeenErr = 0; $script:mwSeenReq = 0
    & $take '(opening the page)'
    $jr0 = Invoke-MwGet $mwServer $mwSess '/api/jobs'; if ($jr0.Status -eq 200) { foreach ($jb in @($jr0.Text | ConvertFrom-Json)) { if ($jb) { $script:mwJobsSeen[[string]$jb.Id] = $true } } }      # what the page started by itself is not a press's doing
    if (-not $script:mwHookChecked) {      # the collector itself is proved once: a console.error and a 404 reach it, or "no script error" would mean nothing
        $script:mwHookChecked = $true
        [void](Invoke-WebJs $Edge 'console.error("MW-SELF-TEST"); fetch("/api/mw-self-test-404").then(function () { return 1; }); 1'); Start-Sleep -Milliseconds 700
        $st0 = Invoke-WebJs $Edge 'JSON.stringify({errs: window.__mw.errs, reqs: window.__mw.reqs})' | ConvertFrom-Json
        $script:mwHookOk = ((@($st0.errs) -join ' ') -match 'MW-SELF-TEST') -and (@($st0.reqs | Where-Object { [string]$_.u -like '*mw-self-test-404*' -and [int]$_.s -eq 404 }).Count -eq 1)
        [void](Invoke-WebJs $Edge 'window.__mw.errs.length = 0; window.__mw.reqs.length = 0; 1'); $script:mwSeenErr = 0; $script:mwSeenReq = 0
    }    # the words on the page itself
    $txt = Get-MwPageText $Key
    $lk = Find-MwLeak $txt; if ($lk) { [void](Add-MwFinding $Key '(the page as shown)' 200 $lk "page-$Key" 'page-text') }
    foreach ($m in [regex]::Matches($txt, $mwWords)) { $ctx = $txt.Substring([Math]::Max(0, $m.Index - 50), [Math]::Min(120, $txt.Length - [Math]::Max(0, $m.Index - 50))) -replace '\s+', ' '; if ($ctx -notmatch '(?i)not available|only the windows|windows app|needs windows|windows only') { [void](Add-MwFinding $Key '(the page as shown)' 200 "Windows words: ...$ctx..." "page-$Key" 'windows-words') } }
    if ($mwShots) { try { Save-WebShot $Edge (Join-Path $mwShots "$Key.png") } catch { } }
    # the controls: a queue of every control seen (the ones a press brings on screen join it); each is pressed once, while it is on show. When nothing queued is on show the page is opened again (3 times at most).
    $queue = New-Object Collections.ArrayList; $known = @{}; $done = @{}; $guard = 0; $reloads = 0
    while ($guard -lt 220 -and $sum.Pressed -lt 80) {
        $guard++
        $list = @(Invoke-WebJsBody $Edge 'return window.__mw.list();')
        $count = @{}; $onShow = @{}
        foreach ($c in $list) {
            $k0 = "$($c.tag)|$($c.name)"; if (-not $count.ContainsKey($k0)) { $count[$k0] = 0 }; $count[$k0]++; $k = "$k0|$($count[$k0])"
            if (-not $c.vis) { continue }
            $onShow[$k] = $c
            if ($known.ContainsKey($k)) { continue }
            $known[$k] = $true; $sum.Controls++
            $label = "$($c.name) [$($c.tag)$(if ($c.type) { ' ' + $c.type })]"
            if (-not $mwControls.ContainsKey($Key)) { $mwControls[$Key] = New-Object Collections.ArrayList }; [void]$mwControls[$Key].Add($label)
            $pressable = ($c.tag -eq 'button' -or $c.role -in 'button', 'tab', 'switch' -or ($c.tag -eq 'input' -and $c.type -in 'checkbox', 'radio') -or $c.tag -eq 'summary')
            if (-not $pressable -or $c.disabled -or $c.name -match '(?i)again|are you sure' -or -not $mwPress) { $done[$k] = $true; continue }
            if ($c.name -match $mwDeny) { $done[$k] = $true; [void](Add-MwFinding $Key $label 0 'listed, not pressed: it starts a job, posts or reaches outside' "control $Key" 'not-pressed'); continue }
            [void]$queue.Add($k)
        }
        $nextKey = $null; foreach ($k in $queue) { if (-not $done.ContainsKey($k) -and $onShow.ContainsKey($k)) { $nextKey = $k; break } }
        if (-not $nextKey) {
            $left = @($queue | Where-Object { -not $done.ContainsKey($_) })
            if ($left.Count -and $reloads -lt 3) {
                $reloads++; [void](Invoke-WebCdp $Edge 'Page.navigate' @{ url = $url }); try { Wait-WebReady $Edge $Key 40 } catch { }; Start-Sleep -Milliseconds 700
                $script:mwSeenErr = 0; $script:mwSeenReq = 0; & $take '(opening the page again)'; continue
            }
            break
        }
        $next = $onShow[$nextKey]; $done[$nextKey] = $true
        $label = "$($next.name) [$($next.tag)$(if ($next.type) { ' ' + $next.type })]"
        [void](Invoke-WebJs $Edge "window.__mw.press($($next.i))")
        $sum.Pressed++; Start-Sleep -Milliseconds 450
        & $take $label
        # a job it started anyway: cancel it, say so
        $jr = Invoke-MwGet $mwServer $mwSess '/api/jobs'
        if ($jr.Status -eq 200) { foreach ($jb in @($jr.Text | ConvertFrom-Json)) { if ($jb -and [string]$jb.State -eq 'running' -and -not $script:mwJobsSeen.ContainsKey([string]$jb.Id)) { $script:mwJobsSeen[[string]$jb.Id] = $true
            if ($mwCheapJobs -contains [string]$jb.Kind) { [void](Add-MwFinding $Key $label 0 "it started a job ($($jb.Kind), one still of the tiny clip); left to finish" "control $Key" 'not-pressed') }
            else { [void](Invoke-MwPost $mwServer $mwSess '/api/jobs/cancel' (ConvertTo-Json -Compress @{ id = [string]$jb.Id })); [void](Add-MwFinding $Key $label 0 "it started a job ($($jb.Kind)); cancelled by the walk" "control $Key" 'not-pressed') } } } }
        $now = [string](Invoke-WebJs $Edge 'ClipStudio.menu.page'); if ($now -and $now -ne $Key) { [void](Invoke-WebJs $Edge "ClipStudio.showPage('$Key').then(function(){return 1;})"); Start-Sleep -Milliseconds 400 }
    }    [void](Stop-MwJobs)      # whatever the page started by itself is ended before the next page
    $txt2 = Get-MwPageText $Key
    $lk = Find-MwLeak $txt2; if ($lk) { [void](Add-MwFinding $Key '(the page after its controls were pressed)' 200 $lk "page-$Key" 'page-text') }
    return $sum
}

if ($mwReady) {
    $mwSums = New-Object Collections.ArrayList
    # the pages' own files and primary GET
    foreach ($key in $mwPages) {
        if ($mwOnly.Count -and $mwOnly -notcontains $key) { continue }
        foreach ($f in "/static/pages/$key/page.js", "/static/pages/$key/page.css") { $r = Invoke-MwGet $mwServer $mwSess $f; if ($r.Status -ne 200) { [void](Add-MwFinding $key '(the page files)' $r.Status $r.Text $f 'request') } }
        $r = Invoke-MwGet $mwServer $mwSess $mwPrimary[$key]
        if ($r.Status -ne 200 -or (Find-MwLeak $r.Text)) { [void](Add-MwFinding $key '(the page opens)' $r.Status $r.Text "GET $($mwPrimary[$key])" 'request') }
    }
    $fin0 = Invoke-MwGet $mwServer $mwSess '/api/library/finished'; $mwPrefix = ''; $mwClipRel = ''; try { $mwClipRel = [string](@(($fin0.Text | ConvertFrom-Json).Clips) | Where-Object { [string]$_.Rel -like '*highlight 01*' } | Select-Object -First 1).Rel } catch { }
    $mwEdge = Start-WebEdge $null -TmpDir (Join-Path $mwRoot 'edge')
    [void]$mwPids.Add($mwEdge.Process.Id)
    [void](Invoke-WebCdp $mwEdge 'Page.addScriptToEvaluateOnNewDocument' @{ source = $mwHook })
    Add-MwNote 'headless Edge, blank (main process)' (Get-MwMemMb @($mwEdge.Process.Id))
    foreach ($key in $mwPages) {
        if ($mwOnly.Count -and $mwOnly -notcontains $key) { continue }
        $t0 = Get-Date
        $sum = Invoke-MwPageWalk $key $mwEdge
        [void]$mwSums.Add($sum)
        $edgeIds = @(); try { $edgeIds = @(Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($mwEdge.Prof) } | ForEach-Object { [int]$_.ProcessId }) } catch { }
        Add-MwNote "after the $key page (server + all of Edge's processes), $([math]::Round(((Get-Date) - $t0).TotalSeconds, 1)) s" (Get-MwMemMb (@($mwServer.Process.Id) + $edgeIds))
    }
    Check 'the page walk''s own collector works: a console.error and a 404 made on a page reach it (so no script error and no 404 found means none)' { if (-not $mwHookOk) { throw 'the collector did not see its own test error and 404' } }
    foreach ($key in $mwPages) {
        if ($mwOnly.Count -and $mwOnly -notcontains $key) { continue }
        $s = $mwSums | Where-Object { $_.Page -eq $key }
        Check "the $key page: it opens in headless Edge on the pretend Mac and shows its controls (controls seen: $($s.Controls), pressed: $($s.Pressed), requests watched: $($s.Requests))" { if (-not $s.Ready) { throw 'the page did not get ready' }; if ($mwPress -and $s.Controls -lt 1 -and $key -ne 'resolve') { throw 'the page shows no control at all' } }
    }
    if ($env:MACWALK_LISTCONTROLS) { foreach ($k in $mwControls.Keys) { Write-Output "    controls of ${k}: $($mwControls[$k] -join ' | ')" } }
}

# =====================================================================================================================================================================
# the Mac's own actions, one by one, through the stand-ins (each asserts the stand-in is the one that answered before it counts)
# =====================================================================================================================================================================
function Read-MwLog([string]$File) { if (Test-Path -LiteralPath $File) { return [IO.File]::ReadAllText($File) }; return '' }
# One action: the scriptblock throws when the Mac behaviour is wrong; that is a class (a) finding (named in $mwExpected when known), never a red test by itself.
function Test-MwAction([string]$Page, [string]$What, [string]$Route, [scriptblock]$Body) {
    $msg = ''; try { & $Body } catch { $msg = $_.Exception.Message }
    if ($msg) { $f = Add-MwFinding $Page $What 200 $msg $Route 'action'; $f.Class = 'a'; $f.Why = 'the Mac action did not do what it says'; Write-Output "    action: $What -> FAULT: $msg" }
    else { [void](Add-MwFinding $Page $What 200 'done through the stand-in' $Route 'action-ok'); Write-Output "    action: $What -> done through the stand-in" }
}
if ($mwReady) {
    $kcLog = Join-Path $mwRoot 'logs\keychain.log'; $kcState = Join-Path $mwRoot 'files\keychain.json'
    $fin = Invoke-MwGet $mwServer $mwSess '/api/library/finished'
    $cards = @(); try { $cards = @(($fin.Text | ConvertFrom-Json).Clips) } catch { }
    $rel1 = [string](@($cards | Where-Object { [string]$_.Rel -like '*highlight 01*' }) | Select-Object -First 1).Rel; $rel2 = [string](@($cards | Where-Object { [string]$_.Rel -like '*highlight 02*' }) | Select-Object -First 1).Rel
    Check 'the Library lists the two made-up finished clips on the pretend Mac (so the actions below have something to act on)' { if ($fin.Status -ne 200 -or -not $rel1 -or -not $rel2) { throw "library/finished answered $($fin.Status) with $($cards.Count) clips" } }
    if ($rel1 -and $rel2) {
        Test-MwAction 'library' 'Delete clip (the Trash through osascript)' 'POST /api/library/delete' {
            $before = Read-MwLog $mwLog; $file = Join-Path $mwClipDir ('Formatted\' + [IO.Path]::GetFileName($rel2)); if (-not (Test-Path -LiteralPath $file)) { throw "the spare clip is not where the test put it: $file" }
            $r = Invoke-MwPost $mwServer $mwSess '/api/library/delete' (ConvertTo-Json -Compress @{ path = $rel2 })
            if ($r.Status -ne 200) { throw "delete answered $($r.Status): $($r.Text)" }
            $after = Read-MwLog $mwLog; if ($after.Length -le $before.Length -or $after.Substring($before.Length) -notmatch 'osascript .*delete POSIX file') { throw 'the osascript stand-in was not called with a Finder delete' }
            if (Test-Path -LiteralPath $file) { throw 'the clip is still in its folder' }
            if (-not (Test-Path -LiteralPath (Join-Path $mwRoot ('trash\' + [IO.Path]::GetFileName($rel2))))) { throw 'the clip is not in the (scratch) Trash the stand-in Finder uses' }
            $rg = Find-MwLeak $r.Text; if ($rg) { throw "the answer leaks $rg" }
        }
        Test-MwAction 'library' 'Show file (open -R)' 'POST /api/library/show' {
            $before = Read-MwLog $mwLog
            $r = Invoke-MwPost $mwServer $mwSess '/api/library/show' (ConvertTo-Json -Compress @{ path = $rel1 })
            if ($r.Status -ne 200) { throw "show answered $($r.Status): $($r.Text)" }
            $after = Read-MwLog $mwLog; if ($after.Length -le $before.Length -or $after.Substring($before.Length) -notmatch 'open -R ') { throw 'the open stand-in was not called with -R <the clip>' }
        }
    }
    Test-MwAction 'settings' 'Save key, then Remove (the login keychain through security)' 'POST /api/settings/key-save, key-remove' {
        $name = 'CLIPSTUDIO_PILOT_KEY'; $key = 'sk-ant-macwalk-0123456789'
        $r = Invoke-MwPost $mwServer $mwSess '/api/settings/key-save' (ConvertTo-Json -Compress @{ name = $name; key = $key })
        if ($r.Status -ne 200) { throw "key-save answered $($r.Status): $($r.Text)" }
        $log = Read-MwLog $kcLog; if ($log -notmatch 'STDIN add-generic-password') { throw 'security -i was not given add-generic-password on its standard input' }
        if ($log.Contains($key)) { throw 'the key itself is in the stand-in security log (it travelled in the clear)' }
        if ((Read-MwLog $kcState).Contains($key)) { throw 'the stand-in keychain holds the key as text' }
        if ($r.Text.Contains($key)) { throw 'the answer carries the key back' }
        $r2 = Invoke-MwPost $mwServer $mwSess '/api/settings/key-remove' (ConvertTo-Json -Compress @{ name = $name })
        if ($r2.Status -ne 200) { throw "key-remove answered $($r2.Status): $($r2.Text)" }
        if ((Read-MwLog $kcState) -match $name) { throw 'the key is still in the stand-in keychain after Remove' }
    }
    Test-MwAction 'home' 'Save key, then Remove (Home''s own key box, through security)' 'POST /api/home/key-save, key-remove' {
        $key = 'sk-ant-macwalk-abcdefghij'
        $r = Invoke-MwPost $mwServer $mwSess '/api/home/key-save' (ConvertTo-Json -Compress @{ key = $key })
        if ($r.Status -ne 200) { throw "key-save answered $($r.Status): $($r.Text)" }
        if ((Read-MwLog $kcLog).Contains($key)) { throw 'the key itself is in the stand-in security log' }
        $r2 = Invoke-MwPost $mwServer $mwSess '/api/home/key-remove' '{}'
        if ($r2.Status -ne 200) { throw "key-remove answered $($r2.Status): $($r2.Text)" }
    }
    Test-MwAction 'library' 'a clip PLAYS: /media/clip with Range answers 206 with the bytes asked for' 'GET /media/clip' {
        $r = Invoke-MwRaw $mwServer.Port ('/media/clip?path=' + [uri]::EscapeDataString($rel1)) @{ Cookie = $mwSess.Cookie; Range = 'bytes=0-99' }
        if ($r.Status -ne 206 -or $r.Body.Length -ne 100) { throw "Range answered $($r.Status) with $($r.Body.Length) bytes" }
    }
    # a route that cannot work on a Mac answers in plain words (501), never a 500, never a path
    foreach ($w in @(@('home', '/api/home/cam-setup', '{}'), @('settings', '/api/settings/detect', '{}'), @('library', '/api/library/capcut', (ConvertTo-Json -Compress @{ path = $rel1 })), @('review', '/api/review/capcut', (ConvertTo-Json -Compress @{ name = $mwClip1 })))) {
        $r = Invoke-MwPost $mwServer $mwSess $w[1] $w[2]
        [void](Add-MwFinding $w[0] "the route $($w[1])" $r.Status $r.Text "POST $($w[1])" 'request')
    }
    Test-MwAction 'home' 'Delete recording (the Trash through osascript)' 'POST /api/home/delete' {
        $before = Read-MwLog $mwLog; $file = Join-Path $mwRecs "$mwStem.mkv"; if (-not (Test-Path -LiteralPath $file)) { throw "the recording is not where the test put it: $file" }
        $r = Invoke-MwPost $mwServer $mwSess '/api/home/delete' (ConvertTo-Json -Compress @{ name = "$mwStem.mkv" })
        if ($r.Status -ne 200) { throw "delete recording answered $($r.Status): $($r.Text)" }
        $after = Read-MwLog $mwLog; if ($after.Length -le $before.Length -or $after.Substring($before.Length) -notmatch 'osascript .*delete POSIX file') { throw 'the osascript stand-in was not called with a Finder delete' }
        if (Test-Path -LiteralPath $file) { throw 'the recording is still in its folder' }
        if (-not (Test-Path -LiteralPath (Join-Path $mwRoot "trash\$mwStem.mkv"))) { throw 'the recording is not in the (scratch) Trash' }
    }
    $r = Invoke-MwPost $mwServer $mwSess '/api/library/capcut' (ConvertTo-Json -Compress @{ path = $rel1 }); [void](Add-MwFinding 'library' 'the route /api/library/capcut with a real clip' $r.Status $r.Text 'POST /api/library/capcut' 'request')
    # every route, asked with nothing and with nonsense: never a 500, never an exception's words, never a Windows place. Job starters, the quit, the sign-in and the key test are not asked (a job route
    # with no arguments can still start work: the app's update, the AI review of the app, a post), the test hooks' own routes neither.
    $mwRouteLines = @(); foreach ($rf in @(Get-ChildItem -LiteralPath (Join-Path $root 'Routes') -Filter '*.ps1' | Where-Object { $_.Name -notin 'test.ps1' })) { $mwRouteLines += @(Select-String -LiteralPath $rf.FullName -Pattern 'Register-ClipRoute -Method (GET|POST) -Page (\S+) -Path ''([^'']+)''|Register-ClipJob -Page (\S+) -Name (\S+)' | ForEach-Object { $m = $_.Matches[0]; [pscustomobject]@{ File = $rf.Name; Line = $_.LineNumber; Method = $m.Groups[1].Value; Path = $m.Groups[3].Value; JobPage = $m.Groups[4].Value; JobName = $m.Groups[5].Value } }) }
    $mwJobPaths = @($mwRouteLines | Where-Object { $_.JobPage } | ForEach-Object { "/api/$($_.JobPage)/$($_.JobName)" })
    $mwNoAsk = @('/api/shell/quit', '/api/home/connect', '/api/home/key-test') + $mwJobPaths
    $mwAsked = 0
    foreach ($rt in @($mwRouteLines | Where-Object { $_.Method })) {
        if ($mwNoAsk -contains $rt.Path -or $rt.Path -like '/api/test/*') { continue }
        $bodies = $(if ($rt.Method -eq 'GET') { @('') } else { @('{}', '{"path":"Z:\\nope\\x.mp4","name":"nope","clip":"nope","rec":"nope","clipName":"nope","page":"nope","which":"nope","key":"nope"}') })
        foreach ($bd in $bodies) {
            $r = $(if ($rt.Method -eq 'GET') { Invoke-MwGet $mwServer $mwSess $rt.Path } else { Invoke-MwPost $mwServer $mwSess $rt.Path $bd }); $mwAsked++
            $w = [string]$r.Text; if ($r.Headers.ContainsKey('content-type') -and ($r.Headers['content-type'] -join '') -match 'image|video|octet') { $w = '' }
            $fnd = Add-MwFinding ($rt.Path -split '/')[2] "$($rt.Method) $($rt.Path) asked with $(if ($bd -eq '') { 'nothing' } elseif ($bd -eq '{}') { 'an empty body' } else { 'nonsense' })" $r.Status $w "$($rt.Method) $($rt.Path)  ($($rt.File):$($rt.Line))" 'sweep'
        }
    }
    [void](Stop-MwJobs)
    Write-Output "    route sweep: $mwAsked requests over $(@($mwRouteLines | Where-Object { $_.Method }).Count) routes ($($mwNoAsk.Count) not asked: $($mwNoAsk -join ' '))"
    # ---- the same Mac with nothing installed: no ffmpeg of its own, no python3, no Chrome or Edge, no security / open / osascript on its PATH (what a fresh Mac has before Homebrew). ----
    if ($mwEdge) { try { Stop-WebEdge $mwEdge } catch { }; $script:mwEdge = $null }
    Stop-MwEverything
    $script:mwServer = Start-MwServer -Bare; $script:mwSess = Get-MwSession $mwServer; $script:mwPrefix = 'bare Mac: '
    Write-Output "    started: bare server pid $($mwServer.Process.Id) on port $($mwServer.Port)"
    Check 'the bare server is a pretend Mac with nothing on its PATH (looks: not available here; no browser, no key store tool)' {
        $l = Invoke-MwGet $mwServer $mwSess '/api/shell/looks'; if ($l.Status -ne 200 -or ($l.Text | ConvertFrom-Json).Applies -ne 'none') { throw 'it is not a pretend Mac' }
        $p = Invoke-MwGet $mwServer $mwSess '/api/post'; $pj = $p.Text | ConvertFrom-Json; if ($p.Status -ne 200) { throw "post answered $($p.Status)" }
        if ($pj.Can.PostForMe) { throw 'Post for me is offered with no browser on this machine' }
    }
    $fin2 = Invoke-MwGet $mwServer $mwSess '/api/library/finished'; $bare1 = ''; try { $bare1 = [string](@(($fin2.Text | ConvertFrom-Json).Clips) | Where-Object { [string]$_.Rel -like '*highlight 01*' } | Select-Object -First 1).Rel } catch { }
    foreach ($w in @(@('home', '/api/home/key-save', '{"key":"sk-ant-macwalk-abcdefghij"}'), @('library', '/api/library/show', (ConvertTo-Json -Compress @{ path = $bare1 })), @('settings', '/api/settings/key-save', '{"name":"CLIPSTUDIO_PILOT_KEY","key":"sk-ant-macwalk-0123456789"}'), @('post', '/api/post/show', (ConvertTo-Json -Compress @{ name = $mwClip1 })))) {
        $r = Invoke-MwPost $mwServer $mwSess $w[1] $w[2]; [void](Add-MwFinding $w[0] "the route $($w[1])" $r.Status $r.Text "POST $($w[1])" 'request')
        if ($w[1] -eq '/api/library/show') { $script:mwBareShow = $r }
    }
    Check 'Show file on a Mac with no "open" answers the framework''s 501 with its not-available words, not 500 (Library-Model.ps1 Show-MadeClip; was EXPECTED-FAULT show-file-answers-500-when-this-machine-has-no-open)' {
        if (-not $script:mwBareShow) { throw 'Show file was not asked' }
        if ($script:mwBareShow.Status -ne 501) { throw "it answered $($script:mwBareShow.Status): $($script:mwBareShow.Text)" }
        if ($script:mwBareShow.Text -notmatch 'Not available on this machine: showing a file in its folder') { throw "the words: $($script:mwBareShow.Text)" } }
    foreach ($w in @(@('post', '/api/post'), @('home', '/api/home'), @('settings', '/api/settings'))) { $r = Invoke-MwGet $mwServer $mwSess $w[1]; [void](Add-MwFinding $w[0] "GET $($w[1])" $r.Status $r.Text "GET $($w[1])" 'request') }
    Test-MwAction 'library' 'Delete clip with no osascript: the Trash folder instead' 'POST /api/library/delete' {
        $file = Join-Path $mwClipDir ('Formatted\' + [IO.Path]::GetFileName($bare1)); if (-not (Test-Path -LiteralPath $file)) { throw "the clip is not where the test put it: $file" }
        $r = Invoke-MwPost $mwServer $mwSess '/api/library/delete' (ConvertTo-Json -Compress @{ path = $bare1 }); if ($r.Status -ne 200) { throw "delete answered $($r.Status): $($r.Text)" }
        if (Test-Path -LiteralPath $file) { throw 'the clip is still in its folder' }
    }
    $mwEdge = Start-WebEdge $null -TmpDir (Join-Path $mwRoot 'edge'); [void]$mwPids.Add($mwEdge.Process.Id)
    [void](Invoke-WebCdp $mwEdge 'Page.addScriptToEvaluateOnNewDocument' @{ source = $mwHook })
    $mwClipRel = ''
    foreach ($key in 'home', 'post', 'brand', 'settings', 'review') {
        if ($mwOnly.Count -and $mwOnly -notcontains $key) { continue }
        $sum = Invoke-MwPageWalk $key $mwEdge; $sum.Page = "bare $key"; [void]$mwSums.Add($sum)
        Check "the $key page on the bare Mac: it opens and shows its controls (controls seen: $($sum.Controls), pressed: $($sum.Pressed), requests watched: $($sum.Requests))" { if (-not $sum.Ready) { throw 'the page did not get ready' } }
    }
    [void](Stop-MwJobs); $script:mwPrefix = ''
    # the walk must not have written anywhere a Mac would not keep things: a Windows-style data folder under the scratch APPDATA / LOCALAPPDATA, or the real ones
    $mwStray = @(Get-ChildItem -LiteralPath (Join-Path $mwRoot 'appdata'), (Join-Path $mwRoot 'localappdata') -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\Microsoft\\(Windows|PowerShell)\\|\\PowerShell\\|\\Temp\\' })
    if ($mwStray.Count) { $sf = Add-MwFinding 'all' 'the pretend Mac wrote into a Windows data folder' 200 ("files under APPDATA / LOCALAPPDATA: " + ((@($mwStray | Select-Object -First 6 | ForEach-Object { $_.FullName.Substring($mwRoot.Length) })) -join ', ')) 'APPDATA' 'action'; $sf.Class = 'a'; $sf.Why = 'a Windows-only place was written on a Mac' }
}

# what a PC cannot say about a Mac, said once, with where it would be proved (class c)
if ($mwReady) {
    $mwNotes = @(
        @('the ffmpeg, ffprobe and python3 lookups', 'Common.ps1:362, :366-375 and Platform.ps1:543-553 are answered above through the stand-ins, but the ones the pages use are answered by Streamlabs'' ffmpeg.exe on a PC that has it (see the (a) entry). On a real Mac: a still, a length and a waveform must come back through the Mac names (real-Mac list 3).'),
        @('Finder and Keychain prompts', 'macOS asks, the first time, whether Terminal may control Finder (Platform.ps1:342 waits 15 s, then moves the file into ~/.Trash itself) and whether the login keychain may be used; a stand-in never asks. Real-Mac list 5 and 6.'),
        @('a cover drawn through a real Chrome or Edge', 'the browser stand-in only records its arguments and exits 1; Hook-Cover.ps1 drawing through headless Chrome / Edge on a Mac is not seen (real-Mac list 7).'),
        @('Safari', 'every page ran in headless Edge; Safari was never tried (m6-webkit.md reads the files; real-Mac list 2).'),
        @('making a clip, reading the screen, finding clips', 'Make clip, Process stream, Make the clip again, Gallery kit and the AI chat were listed, not pressed (they start the clip maker, Whisper, an AI or a post): W-0662 puts making clips on the Mac last. The text reader and face finder are Kind none on a Mac (Vision.ps1:112-113).'),
        @('Resolve, CapCut, the camera, the TikTok window, the AI', 'Resolve is a stand-in that says not installed (CLIP_RESOLVE_STUB), CapCut has no folder in the scratch HOME, the camera and Streamlabs are withdrawn, no claude program is on the PATH and no key is in the environment: none of them was reached.'),
        @('file names and the disk', 'a Mac''s default disk ignores case but keeps it and a share may not (real-Mac list 9); every name here has spaces and '' at 0-00-03'' but only the PC''s case rules were met.'),
        @('the Windows seams that stay on', "this walk's server holds CLIP_PLATFORM_TEST in its environment (the per-test seam), so Platform.ps1 answers 'mac' for the whole run; PowerShell's own `$IsMacOS is still false, so any code that asks it directly (and not Test-ClipIsMac) is still on the PC's branch: not seen.")
    )
    foreach ($n in $mwNotes) { $x = Add-MwFinding 'all' $n[0] 200 $n[1] 'not-judged' 'not-judged' }
}

# the errors the engine caught and wrote down without telling a page (errors.log, beside the engine): only what this walk added
if ($mwReady) {
    $mwSilent = @(); try {
        if (Test-Path -LiteralPath $mwErrFile) { $fs = New-Object IO.FileStream($mwErrFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite); try { if ($fs.Length -gt $mwErrFrom) { [void]$fs.Seek($mwErrFrom, [IO.SeekOrigin]::Begin); $sr = New-Object IO.StreamReader($fs); $mwSilent = @(($sr.ReadToEnd() -split "`r?`n") | Where-Object { $_.Trim() }) } } finally { $fs.Dispose() } }
    } catch { }
    foreach ($ln in @($mwSilent | Select-Object -Unique)) {
        $msg = ($ln -replace '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\s+', '')
        if ($msg -match "Platform\.ps1:\d+\s+A parameter cannot be found that matches parameter name 'Ao'") { [void](Add-MwFinding 'all' 'the engine''s own error log' 200 "$msg   (Get-ClipHostProcess's Mac branch runs ``ps -Ao`` and on a PC ``ps`` is Get-Process: PC only, a PowerShell on a Mac has no ps alias [INFERRED]; the answer is an empty list)" 'errors.log' 'not-judged') }
        else { [void](Add-MwFinding 'all' 'the engine''s own error log' 200 $msg 'errors.log' 'silent-error') }
    }
}

# =====================================================================================================================================================================
# what it found
# =====================================================================================================================================================================
if ($mwReady) {
    # name each class (a) finding that an expected entry covers: Page (regex), Route (regex), Kind, Words (regex)
    foreach ($f in @($mwFound | Where-Object { $_.Class -eq 'a' })) {
        foreach ($n in $mwExpected.Keys) { $x = $mwExpected[$n]
            if ($f.Page -match $x.Page -and $f.Route -match $x.Route -and $f.Kind -match $x.Kind -and "$($f.Status) $($f.Words)" -match $x.Words) { $f.Name = $n; break } }
    }
    $mwNew = @($mwFound | Where-Object { $_.Class -eq 'a' -and -not $_.Name })
    $mwKnown = @($mwFound | Where-Object { $_.Class -eq 'a' -and $_.Name })
    Write-Output ''
    Write-Output "  What the walk found: class (a) $(@($mwFound | Where-Object { $_.Class -eq 'a' }).Count) (known $($mwKnown.Count), new $($mwNew.Count)), class (b) $(@($mwFound | Where-Object { $_.Class -eq 'b' }).Count), class (c) $(@($mwFound | Where-Object { $_.Class -eq 'c' }).Count)"
    $mwSweepB = @($mwFound | Where-Object { $_.Class -eq 'b' -and $_.Kind -eq 'sweep' }).Count
    Write-Output "    ($mwSweepB of the class (b) answers are the route sweep's plain refusals and withdrawals; they are listed with MACWALK_LISTB=1, the rest below)"
    foreach ($f in @($mwFound | Sort-Object Class, Page, Route)) {
        if ($f.Class -eq 'ok') { continue }
        if ($f.Class -eq 'b' -and $f.Kind -eq 'sweep' -and -not $env:MACWALK_LISTB) { continue }
        $tag = $(if ($f.Class -eq 'a' -and $f.Name) { "EXPECTED-FAULT $($f.Name)" } elseif ($f.Class -eq 'a') { 'NEW FAULT' } else { "class ($($f.Class))" })
        Write-Output "    [$tag] page=$($f.Page) control='$($f.Control)' route=$($f.Route) status=$($f.Status) kind=$($f.Kind) why='$($f.Why)' words='$($f.Words)'"
    }
    try { if ($env:MACWALK_OUT) { [IO.File]::WriteAllText($env:MACWALK_OUT, (ConvertTo-Json -InputObject @($mwFound | Select-Object Class, Name, Page, Control, Route, Status, Kind, Why, Words) -Depth 4)) }; [IO.File]::WriteAllText((Join-Path $mwRoot 'macwalk-findings.json'), (ConvertTo-Json -InputObject @($mwFound | Select-Object Class, Name, Page, Control, Route, Status, Kind, Why, Words) -Depth 4)); Write-Output "    findings written: $(Join-Path $mwRoot 'macwalk-findings.json')" } catch { }
    foreach ($n in $mwExpected.Keys) { if (-not @($mwFound | Where-Object { $_.Name -eq $n }).Count -and -not $mwOnly.Count -and $mwPress) { Write-Output "    FIXED? the expected fault '$n' did not show up in this walk" } }
    Check "every class (a) finding is an EXPECTED-FAULT entry by name: $(@($mwNew).Count) new (a new one is a fault nobody has listed yet)" { if ($mwNew.Count) { throw "new faults: $(($mwNew | ForEach-Object { "$($_.Page) $($_.Route) $($_.Status) '$($_.Words)'" }) -join ' || ')" } }
}
} finally {
    Stop-MwEverything
    if ($mwReady) {
        $left = Get-MwLeftovers
        Check "no child of this walk is left running (started: $(@($mwPids) -join ', '))" { if ($left.Count) { throw "left: $($left -join '; ')" } }
        if ($env:MACWALK_KEEP) { Write-Output "    scratch folder (kept, MACWALK_KEEP is set): $mwRoot" }
        else {      # the walk's own scratch folder only: named for this run, inside the temp folder, and with no link in it (a link is never followed by a delete)
            $own = $mwRoot.StartsWith([IO.Path]::GetTempPath(), [StringComparison]::OrdinalIgnoreCase) -and ([IO.Path]::GetFileName($mwRoot) -like 'clipstudio-macwalk-*')
            $links = @(Get-ChildItem -LiteralPath $mwRoot -Recurse -Force -Attributes ReparsePoint -ErrorAction SilentlyContinue)
            if ($own -and -not $links.Count) { try { Remove-Item -LiteralPath $mwRoot -Recurse -Force -ErrorAction Stop; Write-Output '    scratch folder removed' } catch { Write-Output "    scratch folder not removed: $mwRoot" } }
            else { Write-Output "    scratch folder left: $mwRoot" }
        }
    }
}
if ($mwAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
