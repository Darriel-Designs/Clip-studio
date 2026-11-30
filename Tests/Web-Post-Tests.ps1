# The Post page as a local web page (the Mac build, 11-28): Routes\post.ps1 and Web\pages\post, run for real against a scratch copy of the fresh test recordings.
# The frame (Invoke-WsRaw, Start-WsServer, Get-WsSession, Invoke-WsPost) is copied from Tests\Web-Shell-Tests.ps1. Nothing posts, uploads or opens a posting site: see SAFETY below.
# Runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Post-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Post page as a local web page (PowerShell $($PSVersionTable.PSVersion)):"

$wsRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-post-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $wsTmp)
$wsNotes = New-Object Collections.ArrayList      # measured numbers, printed at the end

# One HTTP request over a bare socket. Returns Status, Headers (name -> list of values, lower-case names), Body (bytes) and Text.
#   -SendBody  sent with Content-Length (unless -Chunked: sent as one chunk with Transfer-Encoding: chunked)
function Invoke-WsRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [switch]$Chunked, [int]$TimeoutMs = 60000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream()
        $h = $(if ($HostHeader) { $HostHeader } else { "127.0.0.1:$Port" })
        $lines = @("$Method $Path HTTP/1.1", "Host: $h", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        $bb = $(if ($null -ne $SendBody) { [Text.Encoding]::UTF8.GetBytes($SendBody) } else { New-Object byte[] 0 })
        if ($Chunked) { $lines += 'Transfer-Encoding: chunked' } elseif ($Method -notin 'GET', 'HEAD', 'OPTIONS' -or $bb.Length) { $lines += "Content-Length: $($bb.Length)" }
        $req = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $s.Write($req, 0, $req.Length)
        if ($Chunked) { $ch = [Text.Encoding]::ASCII.GetBytes(('{0:x}' -f $bb.Length) + "`r`n"); $s.Write($ch, 0, $ch.Length); $s.Write($bb, 0, $bb.Length); $end = [Text.Encoding]::ASCII.GetBytes("`r`n0`r`n`r`n"); $s.Write($end, 0, $end.Length) }
        elseif ($bb.Length) { $s.Write($bb, 0, $bb.Length) }
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 65536
        while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
        $all = $ms.ToArray()
    } finally { $c.Close() }
    $sep = -1; for ($i = 0; $i -lt $all.Length - 3; $i++) { if ($all[$i] -eq 13 -and $all[$i + 1] -eq 10 -and $all[$i + 2] -eq 13 -and $all[$i + 3] -eq 10) { $sep = $i; break } }
    if ($sep -lt 0) { throw 'no HTTP answer came back' }
    $head = [Text.Encoding]::ASCII.GetString($all, 0, $sep) -split "`r`n"
    $status = [int](($head[0] -split ' ')[1]); $hd = @{}
    foreach ($l in $head[1..($head.Count - 1)]) { $ix = $l.IndexOf(':'); if ($ix -gt 0) { $k = $l.Substring(0, $ix).Trim().ToLower(); if (-not $hd.ContainsKey($k)) { $hd[$k] = @() }; $hd[$k] += $l.Substring($ix + 1).Trim() } }
    $body = New-Object byte[] ($all.Length - $sep - 4); [Array]::Copy($all, $sep + 4, $body, 0, $body.Length)
    if ($hd.ContainsKey('transfer-encoding') -and ($hd['transfer-encoding'] -join '') -match 'chunked') {      # HttpListener chunks an answer of unknown length
        $out = New-Object IO.MemoryStream; $p = 0
        while ($p -lt $body.Length) {
            $e = $p; while ($e -lt $body.Length - 1 -and -not ($body[$e] -eq 13 -and $body[$e + 1] -eq 10)) { $e++ }
            $size = [Convert]::ToInt32(([Text.Encoding]::ASCII.GetString($body, $p, $e - $p) -split ';')[0].Trim(), 16); if ($size -eq 0) { break }
            $out.Write($body, $e + 2, $size); $p = $e + 2 + $size + 2
        }
        $body = $out.ToArray()
    }
    return [pscustomobject]@{ Status = $status; Headers = $hd; Body = $body; Text = [Text.Encoding]::UTF8.GetString($body) }
}
# Starts the server under this same PowerShell and reads the address it prints. Returns the process, the port, the token and its own temp files.
function Start-WsServer([string[]]$More = @(), [string]$Instance = '', [switch]$NoWait) {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    if (-not $Instance) { $Instance = "test-$tag" }
    $set = Join-Path $wsTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $wsTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')      # an empty map: a missing file would count every clip as heard (Get-SeenMap's first run)
    $log = Join-Path $wsTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wsServer, '-PrintUrl', '-Recordings', $wsRecs, '-Instance', $Instance, '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if ($first.StartsWith('RUNNING ')) { return [pscustomobject]@{ Process = $p; Running = $first.Substring(8); Instance = $Instance } }
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); HostName = $u.Host; Settings = $set; Seen = $seen; Log = $log; Instance = $Instance }
}
function Stop-WsServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-WsNear($a, $b, [string]$what) {
    if ($null -eq $a -and $null -eq $b) { return }
    if ($null -eq $a -or $null -eq $b) { throw "$what : got '$a', wanted '$b'" }
    if ([Math]::Abs([double]$a - [double]$b) -gt 1e-6) { throw "$what : got $a, wanted $b" }
}
function Test-WsSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
# Loads the page as the browser does the first time: returns the session cookie header and this load's anti-forgery token.
function Get-WsSession($s) {
    $r = Invoke-WsRaw $s.Port ('/?t=' + $s.Token)
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
# A POST as the page sends it: the cookie, the Origin, the form token, JSON. Any of them can be left out or replaced to test one guard.
function Invoke-WsPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}, [string[]]$Drop = @(), [switch]$Chunked) {
    $h = [ordered]@{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    foreach ($k in $Drop) { $h.Remove($k) }
    $ht = @{}; foreach ($k in $h.Keys) { $ht[$k] = $h[$k] }
    return (Invoke-WsRaw $s.Port $Path $ht 'POST' '' $Json -Chunked:$Chunked)
}
function Get-WsFiles([string]$Dir, [string[]]$Ext) { return @(Get-ChildItem -LiteralPath $Dir -Recurse -File | Where-Object { $Ext -contains $_.Extension.ToLower() }) }

# ---------- the Post page (Routes\post.ps1, Web\pages\post) ----------
# Its data is a scratch copy of the fresh test recordings, made in the temp folder: two clips in Highlights\Posted, clip 04 saved through the engine's Save-ClipToPost
# (it passed its check) and clip 02 copied in with no record of where it came from (refused: "Not checked"), as on today's picture. The queue, drafts and log files are scratch ones passed with -Seam; the app's postqueue.json,
# postdrafts.json and posted-log.csv (beside the app, where Draft-Post.ps1 and the autopilot read them) are put back as they were at the end.
# SAFETY: every server here runs with -TestHooks, so the autopilot and the TikTok window are Tests\Web-Post-Standin.ps1 (it records the call and posts nothing), the
# hand-post step and Show file record the call and open nothing, CLIP_CLAUDE_EXE points at a file that does not exist (the app's own dry setting): a draft
# writes the plain caption and asks no AI, and CLIP_BROWSER_EXE names a plain text file, so no browser could be started even if the stand-in were not there.
$poRec = '2026-10-17 22-19-16'
# The route, and every child it starts (Draft-Post.ps1, the autopilot), read and write postqueue.json, postdrafts.json and posted-log.csv in a scratch folder (-Seam
# PostQueueFile, PostDraftsFile, PostedLogFile, which the route hands on as the engine's CLIP_POSTQUEUE_FILE, CLIP_POSTDRAFTS_FILE, CLIP_POSTEDLOG_FILE): the app's own
# are never touched, which the checks measure (their bytes before and after).
$poSeamDir = Join-Path $wsTmp 'seam'; [void](New-Item -ItemType Directory -Force $poSeamDir)
$poQueueFile = Join-Path $poSeamDir 'postqueue.json'; $poDraftsFile = Join-Path $poSeamDir 'postdrafts.json'; $poLogFile = Join-Path $poSeamDir 'posted-log.csv'; $poManualFile = Join-Path $poSeamDir 'post-manual.log'
$poSeam = "PostQueueFile=$poQueueFile;PostDraftsFile=$poDraftsFile;PostedLogFile=$poLogFile;StandIn=TikTok-Autopilot.ps1>Tests/Web-Post-Standin.ps1"
# The app's own three files, as they are now: read only, to show at the end that nothing here changed them
function Get-PoAppBytes { $o = @{}; foreach ($n in 'postqueue.json', 'postdrafts.json', 'posted-log.csv') { $f = Join-Path $root $n; $o[$n] = $(if (Test-Path -LiteralPath $f) { [Convert]::ToBase64String([IO.File]::ReadAllBytes($f)) } else { '(none)' }) }; return $o }
$poAppWas = Get-PoAppBytes
$poBrowserStub = Join-Path $wsTmp 'not-a-browser.txt'; [IO.File]::WriteAllText($poBrowserStub, 'a plain text file: CLIP_BROWSER_EXE names it, so the Post page counts a browser as there; nothing can start it')
$poServerArgs = @('-TestHooks', '-Seam', $poSeam)
$poEnv = @{}; foreach ($k in 'CLIP_CLAUDE_EXE', 'CLIPSTUDIO_WEB_POST_RECORD', 'CLIPSTUDIO_WEB_POST_STANDIN_SECONDS', 'CLIPSTUDIO_WEB_POST_STANDIN_FAIL', 'CLIPSTUDIO_RECORDINGS', 'CLIP_BROWSER_EXE', 'CLIP_BROWSER_PROFILE', 'CLIP_POSTQUEUE_FILE', 'CLIP_POSTDRAFTS_FILE', 'CLIP_POSTEDLOG_FILE', 'TEMP') { $poEnv[$k] = [Environment]::GetEnvironmentVariable($k) }
$poName02 = "$poRec highlight 02 at 0-08-02 mix 9x16.mp4"; $poName04 = "$poRec highlight 04 at 0-05-27 mix 9x16.mp4"
$poDrafts = [ordered]@{ $poName02 = [ordered]@{ status = 'ready'; caption = "I had to pause it after THAT line`nReacting to this song for the first time.`n`n#musicreaction #reaction"; hook = 'I had to pause it after THAT line'; description = 'Reacting to this song for the first time.'
    hashtags = @('#musicreaction', '#reaction'); keywords = @('song reaction', 'first time hearing'); cover = 3.4; note = 'A pause makes people stay.'; made = '2026-11-21T21:52:00'
    questions = @('What song and artist are you reacting to?', 'Is this your first time hearing it?'); answers = '' } }

# A scratch recordings folder with the Post queue described above. Returns its path.
function New-PoFixture([string]$Name) {
    $out = Join-Path $wsTmp $Name; $hd = Join-Path $out "Highlights\$poRec"; New-Item -ItemType Directory -Force (Join-Path $hd 'Formatted') | Out-Null
    foreach ($f in 'clips.json', 'moments.json', 'understanding.json', 'highlights.txt', 'seats.json') { Copy-Item -LiteralPath (Join-Path $wsRecs "Highlights\$poRec\$f") -Destination $hd }
    foreach ($n in '02 at 0-08-13', '04 at 0-05-27') { Copy-Item -LiteralPath (Join-Path $wsRecs "Highlights\$poRec\Formatted\$poRec highlight $n mix 9x16.mp4") -Destination (Join-Path $hd 'Formatted') }
    $posted = Join-Path $out 'Highlights\Posted'; New-Item -ItemType Directory -Force $posted | Out-Null
    $env:CLIPSTUDIO_RECORDINGS = $out
    $r = Save-ClipToPost (Join-Path $hd "Formatted\$poName04") $posted $poName04 (Join-Path $hd 'clips.json') "$poRec highlight 04 at 0-05-27" 'mix'
    if (-not $r.Ok) { throw "the fixture: Save-ClipToPost refused clip 04: $($r.Said)" }
    $f2 = Join-Path $posted $poName02; Copy-Item -LiteralPath (Join-Path $hd "Formatted\$poRec highlight 02 at 0-08-13 mix 9x16.mp4") -Destination $f2
    (Get-Item -LiteralPath (Join-Path $posted $poName04)).LastWriteTime = [DateTime]'2026-11-21T21:00:00'; (Get-Item -LiteralPath $f2).LastWriteTime = [DateTime]'2026-11-21T21:52:00'
    return $out
}
function Set-PoAppFiles {
    [IO.File]::WriteAllText($poDraftsFile, ($poDrafts | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText($poQueueFile, ([ordered]@{ always = '#reaction #music'; autoOpen = $true; sound = $true; soundDb = -40; autoPost = $false } | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    Remove-Item -LiteralPath $poLogFile, $poManualFile -ErrorAction SilentlyContinue
}
function Get-PoJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function Wait-PoJob($s, [string]$Id, [int]$Sec = 60) { $until = (Get-Date).AddSeconds($Sec); do { Start-Sleep -Milliseconds 300; $v = Get-PoJson $s "/api/jobs/status?id=$Id" } while ($v.State -eq 'running' -and (Get-Date) -lt $until); return $v }
# What the stand-in recorded (its own file, CLIPSTUDIO_WEB_POST_RECORD, a setting of the stand-in script) and what the hand-post step recorded (beside the queue seam)
function Get-PoRecord { $all = @(); foreach ($f in $env:CLIPSTUDIO_WEB_POST_RECORD, $poManualFile) { if ($f -and (Test-Path -LiteralPath $f)) { $all += @(Get-Content -LiteralPath $f -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) } }; return $all }
function Clear-PoRecord { Remove-Item -LiteralPath $env:CLIPSTUDIO_WEB_POST_RECORD, $poManualFile -ErrorAction SilentlyContinue }

# ---------- the page driven in headless Edge through the one shared driver (Tests\Web-Cdp.ps1: no window, its own temporary profile) ----------
. (Join-Path $root 'Tests\Web-Cdp.ps1')
$poEdge = $script:WebEdgeExe
$script:poE = $null
function Invoke-PoJs([string]$Js) { return (Invoke-WebJs $script:poE $Js) }
function Send-PoKey([string]$Key) { Send-WebKey $script:poE $Key }
$poActive = 'document.activeElement ? ((document.activeElement.id || document.activeElement.getAttribute(''role'') || document.activeElement.tagName) + '':'' + (document.activeElement.textContent || document.activeElement.value || '''').trim().slice(0, 30)) : '''''
$poStatus = 'document.getElementById(''po-status'').textContent'

try {
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Hook-Cover.ps1'); . (Join-Path $root 'Stages.ps1'); . (Join-Path $root 'Post-Queue-Model.ps1')      # the engine, to build the scratch queue and to compare against
    foreach ($k in 'CLIP_BROWSER_PROFILE', 'CLIP_POSTQUEUE_FILE', 'CLIP_POSTDRAFTS_FILE', 'CLIP_POSTEDLOG_FILE') { [Environment]::SetEnvironmentVariable($k, $null) }
    $env:CLIP_BROWSER_EXE = $poBrowserStub
    $env:CLIP_CLAUDE_EXE = Join-Path $wsTmp 'no-such-claude.exe'
    $env:CLIPSTUDIO_WEB_POST_RECORD = Join-Path $wsTmp 'post-standin.log'
    $env:CLIPSTUDIO_WEB_POST_STANDIN_SECONDS = '2'; $env:CLIPSTUDIO_WEB_POST_STANDIN_FAIL = ''
    Check 'the Post page''s files are there and are ASCII, its script builds no HTML from text, its route file makes no Windows-only call and runs nothing but the app''s own scripts' {
        foreach ($f in 'Routes\post.ps1', 'Post-Queue-Model.ps1', 'Web\pages\post\page.js', 'Web\pages\post\page.css', 'Tests\Web-Post-Standin.ps1') { $p = Join-Path $root $f; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }; foreach ($x in [IO.File]::ReadAllBytes($p)) { if ($x -gt 127) { throw "$f has a byte over 127" } } }
        $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\post\page.js')); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
        $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\post.ps1')); foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'Get-CimInstance', 'WindowStyle', 'System.Windows', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type', 'Clipboard', 'explorer') { if ($rt.Contains($bad)) { throw "Routes\post.ps1 uses $bad" } }
        if ([regex]::Matches($rt, 'Start-ClipJobChild ''TikTok-Autopilot\.ps1''').Count -ne 2) { throw 'without the StandIn seam the route does not name TikTok-Autopilot.ps1 for both the post and the window' }
        if ($rt -match 'PostStandin' -or $rt -match '\$env:CLIPSTUDIO_WEB') { throw 'the route chooses a stand-in or reads a test environment variable of its own' }
        foreach ($seamName in 'PostQueueFile', 'PostDraftsFile', 'PostedLogFile') { if (-not $rt.Contains("Get-ClipSeam '$seamName'")) { throw "the route does not read $seamName through Get-ClipSeam" } }
    }
    Check 'the Post engine is host-neutral: no copied block is left in the route; Post-Queue-Model.ps1, Draft-Post.ps1 and TikTok-Autopilot.ps1 name no Windows folder variable, drive, Program Files or Edge path, start nothing with Start-Process, and take no named mutex of their own: the post locks go through THE LOCK (Platform.ps1 Use-ClipFileLock, -RunAnyway as today)' {
        if ([IO.File]::ReadAllText((Join-Path $root 'Routes\post.ps1')).Contains('COPIED FROM')) { throw 'Routes\post.ps1 still holds a copied block' }
        foreach ($f in 'Post-Queue-Model.ps1', 'Draft-Post.ps1', 'TikTok-Autopilot.ps1') {
            $x = [IO.File]::ReadAllText((Join-Path $root $f))
            foreach ($bad in '$env:APPDATA', '$env:LOCALAPPDATA', '$env:WINDIR', '$env:ProgramFiles', '${env:ProgramFiles', 'msedge.exe', 'Start-Process', 'WindowStyle', 'explorer') { if ($x.Contains($bad)) { throw "$f uses $bad" } }
            if ($x -match "'[A-Za-z]:\\") { throw "a drive path is written into $f" }
            foreach ($b in [IO.File]::ReadAllBytes((Join-Path $root $f))) { if ($b -gt 127) { throw "$f has a byte over 127" } }
        }
        foreach ($f in 'Draft-Post.ps1', 'TikTok-Autopilot.ps1') { if ([IO.File]::ReadAllText((Join-Path $root $f)).Contains('Threading.Mutex')) { throw "$f takes a mutex of its own" } }
        $m = [IO.File]::ReadAllText((Join-Path $root 'Post-Queue-Model.ps1'))
        if ($m.Contains('Threading.Mutex') -or $m -notmatch 'return \(Use-ClipFileLock -Name \$Name -TimeoutMs \$TimeoutMs -RunAnyway -Script \$Script\)') { throw 'Invoke-PostLocked does not go through THE LOCK (Use-ClipFileLock -RunAnyway) alone' }
        if ($m -notmatch 'ProcessStartInfo') { throw 'Start-PostBrowser does not start the browser through ProcessStartInfo' }
    }
    Check 'the three Post files: each seam (CLIP_POSTQUEUE_FILE, CLIP_POSTDRAFTS_FILE, CLIP_POSTEDLOG_FILE) moves exactly its own file; unset, each is the file beside the app, as Post-Queue.ps1 names it' {
        foreach ($p in @(@('postqueue.json', 'CLIP_POSTQUEUE_FILE'), @('postdrafts.json', 'CLIP_POSTDRAFTS_FILE'), @('posted-log.csv', 'CLIP_POSTEDLOG_FILE'))) {
            Test-WsSame (Get-PostFile $p[0]) (Join-Path $root $p[0]) "$($p[0]) unset"
            [Environment]::SetEnvironmentVariable($p[1], (Join-Path $wsTmp "x-$($p[0])"))
            try { Test-WsSame (Get-PostFile $p[0]) (Join-Path $wsTmp "x-$($p[0])") "$($p[0]) set"; foreach ($o in 'postqueue.json', 'postdrafts.json', 'posted-log.csv') { if ($o -ne $p[0]) { Test-WsSame (Get-PostFile $o) (Join-Path $root $o) "$o while $($p[1]) is set" } } }
            finally { [Environment]::SetEnvironmentVariable($p[1], $null) }
        }
    }
    Check 'the browser of Post for me on Windows is today''s: the first of the two Edge paths that is there and the profile LOCALAPPDATA\ClipStudio\EdgeProfile, started with exactly today''s arguments; CLIP_BROWSER_EXE naming a missing file withdraws it in plain words, and nothing is started then' {
        if (-not (Test-ClipIsWindows)) {      # M20 (the lead's ruling, M17 item 3): off Windows Post for me is withdrawn, a browser named or not, and nothing is started
            $was = $env:CLIP_BROWSER_EXE; $wasP = $env:CLIP_BROWSER_PROFILE
            try { $env:CLIP_BROWSER_EXE = $poBrowserStub; $env:CLIP_BROWSER_PROFILE = Join-Path $wsTmp 'never-made-profile-mac'; $b = Get-PostBrowser
                Test-WsSame $b.Can $false 'Can off Windows'; Test-WsSame $b.Said 'Posting for you runs on the PC. Post still copies the caption and opens TikTok for you to finish.' 'Said off Windows'
                $threw = ''; try { [void](Start-PostBrowser 9333 'about:blank') } catch { $threw = $_.Exception.Message }; Test-WsSame $threw $b.Said 'Start-PostBrowser off Windows'
                if (Test-Path -LiteralPath $env:CLIP_BROWSER_PROFILE) { throw 'a profile folder was made' } } finally { $env:CLIP_BROWSER_EXE = $was; $env:CLIP_BROWSER_PROFILE = $wasP }
            return }
        $was = $env:CLIP_BROWSER_EXE; $env:CLIP_BROWSER_EXE = ''
        try {
            $b = Get-PostBrowser
            $today = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
            Test-WsSame $b.Exe $today 'the browser'; Test-WsSame $b.Profile (Join-Path $env:LOCALAPPDATA 'ClipStudio\EdgeProfile') 'the profile'; Test-WsSame $b.Can ([bool]$today) 'Can'
            if ($today) { Test-WsSame $b.Said '' 'no sentence when it can' }
            $want = @("--remote-debugging-port=9333", "--remote-allow-origins=http://127.0.0.1:9333", "--user-data-dir=`"$($b.Profile)`"", '--no-first-run', '--no-default-browser-check', '--window-size=1500,1000', '--new-window', 'https://www.tiktok.com/tiktokstudio/upload')
            Test-WsSame ((Get-PostBrowserArgs 9333 $b.Profile 'https://www.tiktok.com/tiktokstudio/upload') -join ' ') ($want -join ' ') 'the arguments'
            $env:CLIP_BROWSER_EXE = Join-Path $wsTmp 'no-such-browser.exe'
            $b = Get-PostBrowser; Test-WsSame $b.Can $false 'Can with a missing browser'
            Test-WsSame $b.Said "Not available on this machine: Post for me. The browser CLIP_BROWSER_EXE names is not there ($env:CLIP_BROWSER_EXE). Post still copies the caption and opens TikTok for you to finish." 'Said'
            $env:CLIP_BROWSER_PROFILE = Join-Path $wsTmp 'never-made-profile'
            $threw = ''; try { [void](Start-PostBrowser 9333 'about:blank') } catch { $threw = $_.Exception.Message }
            Test-WsSame $threw $b.Said 'Start-PostBrowser says why and starts nothing'; if (Test-Path -LiteralPath $env:CLIP_BROWSER_PROFILE) { throw 'a profile folder was made' }
            $c = Get-PostCapability; Test-WsSame $c.PostForMe $false 'PostForMe'; Test-WsSame $c.PostForMeSaid $b.Said 'PostForMeSaid'
            Test-WsSame $c.CopyKey 'Ctrl+C' 'CopyKey on Windows (M10)'; Test-WsSame $c.OpenEarly $false 'OpenEarly on Windows: the window opens after the answer, as always (M14)'
            $pcPl = @($env:CLIP_PLATFORM_TEST, $env:CLIP_PLATFORM); try { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $c = Get-PostCapability; Test-WsSame $c.CopyKey 'Cmd+C' 'CopyKey on a Mac (the per-test seam)'; Test-WsSame $c.OpenEarly $true 'OpenEarly on a Mac'
                $env:CLIP_BROWSER_EXE = $poBrowserStub; $c = Get-PostCapability; Test-WsSame $c.PostForMe $false 'PostForMe on a Mac with a browser named (M20)'; Test-WsSame $c.PostForMeSaid 'Posting for you runs on the PC. Post still copies the caption and opens TikTok for you to finish.' 'PostForMeSaid on a Mac' } finally { $env:CLIP_PLATFORM_TEST = $pcPl[0]; $env:CLIP_PLATFORM = $pcPl[1] }
        } finally { $env:CLIP_BROWSER_EXE = $was; $env:CLIP_BROWSER_PROFILE = $null }
    }
    Check 'on a Mac (Test-ClipIsWindows false, Test-ClipIsMac true, in this check only) Post for me is withdrawn with or without Chrome or Edge: posting for you runs on the PC (the lead''s ruling, M20); the profile is ~/Library/Application Support/ClipStudio/BrowserProfile' {
        $was = $env:CLIP_BROWSER_EXE; $env:CLIP_BROWSER_EXE = ''
        $poAppsWas = @($env:CLIP_PLATFORM_TEST, $env:CLIP_BROWSER_APPS_DIR); $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_BROWSER_APPS_DIR = Join-Path $wsTmp 'no-browser-apps'      # JOIN 3: an empty stand-in Applications folder, never this machine's own (a real Mac has Chrome)
        $poIsWin = (Get-Command Test-ClipIsWindows -CommandType Function).ScriptBlock; $poIsMac = (Get-Command Test-ClipIsMac -CommandType Function).ScriptBlock
        try {
            function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }
            $b = Get-PostBrowser
            Test-WsSame $b.Can $false 'Can'; Test-WsSame $b.Exe $null 'Exe'
            Test-WsSame $b.Said 'Posting for you runs on the PC. Post still copies the caption and opens TikTok for you to finish.' 'Said'
            $h = [string]$HOME; if (-not $h) { $h = [Environment]::GetFolderPath('UserProfile') }
            Test-WsSame $b.Profile (Join-Path (Join-Path (Join-Path (Join-Path $h 'Library') 'Application Support') 'ClipStudio') 'BrowserProfile') 'Profile'
            $env:CLIP_BROWSER_EXE = $poBrowserStub; $b = Get-PostBrowser; Test-WsSame $b.Can $false 'with Chrome named (CLIP_BROWSER_EXE): still withdrawn'; Test-WsSame $b.Said 'Posting for you runs on the PC. Post still copies the caption and opens TikTok for you to finish.' 'the same sentence then'
        } finally { $env:CLIP_BROWSER_EXE = $was; $env:CLIP_PLATFORM_TEST = $poAppsWas[0]; $env:CLIP_BROWSER_APPS_DIR = $poAppsWas[1]; Set-Item -Path function:Test-ClipIsWindows -Value $poIsWin; Set-Item -Path function:Test-ClipIsMac -Value $poIsMac }
        Test-WsSame (Test-ClipIsWindows) (& $poIsWin) 'Test-ClipIsWindows is itself again after the check'
    }
    Check 'Mark posted in the engine (Move-PostToPosted, used by the page and by the autopilot after a post): the clip goes into the TikTok folder beside it (a second of the same name gets the time added) and the line goes into CLIP_POSTEDLOG_FILE; the app''s posted-log.csv is untouched' {
        $d0 = Join-Path $wsTmp 'mark'; $pd = Join-Path $d0 'Posted'; [void](New-Item -ItemType Directory -Force (Join-Path $pd 'TikTok'))
        $clipA = Join-Path $pd 'A clip (mix).mp4'; [IO.File]::WriteAllText($clipA, 'x'); [IO.File]::WriteAllText((Join-Path $pd 'TikTok\A clip (mix).mp4'), 'older')
        $env:CLIP_POSTEDLOG_FILE = Join-Path $d0 'log.csv'
        try {
            $m = Move-PostToPosted $clipA "Line one`nsaid ""hi"" #tag"
            Test-WsSame $m.Ok $true 'Ok'; if ($m.Dest -notmatch 'TikTok[\\/]A clip \(mix\) \d{8}-\d{6}\.mp4$') { throw "Dest $($m.Dest)" }
            if (Test-Path -LiteralPath $clipA) { throw 'still in Posted' }
            $csv = @(Get-Content -LiteralPath $env:CLIP_POSTEDLOG_FILE -Encoding UTF8); Test-WsSame $csv[0] 'posted,file,caption' 'header'
            if ($csv[1] -notmatch ('^"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d","' + [regex]::Escape([IO.Path]::GetFileName($m.Dest)) + '","Line one said ''hi'' #tag"$')) { throw "the line: $($csv[1])" }
            $m2 = Move-PostToPosted (Join-Path $pd 'gone.mp4') 'x'; Test-WsSame $m2.Ok $false 'a file that is not there'; if ($m2.Said -notmatch "^Couldn't move the file") { throw $m2.Said }
        } finally { $env:CLIP_POSTEDLOG_FILE = $null }
    }
    Check 'the autopilot loads without Common.ps1 (Platform.ps1 and Post-Queue-Model.ps1 only), runs nothing when given nothing, and reads its sound settings from CLIP_POSTQUEUE_FILE' {
        $pq = Join-Path $wsTmp 'ap-queue.json'; [IO.File]::WriteAllText($pq, '{"sound":false,"soundDb":-33}')
        $out = Join-Path $wsTmp 'ap-out.txt'
        $cmd = "`$env:CLIP_POSTQUEUE_FILE = '$pq'; . '$(Join-Path $root 'TikTok-Autopilot.ps1')'; `$p = Get-SoundPrefs; [IO.File]::WriteAllText('$out', ('' + `$p.sound + ' ' + `$p.soundDb + ' ' + [bool](Get-Command Get-ClipSettings -ErrorAction SilentlyContinue)))"
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = (Get-Process -Id $PID).Path; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardOutput = $true
        $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -Command "' + ($cmd -replace '"', '\"') + '"'
        $pr = [Diagnostics.Process]::Start($psi); $er = $pr.StandardError.ReadToEndAsync(); [void]$pr.StandardOutput.ReadToEnd(); if (-not $pr.WaitForExit(60000)) { $pr.Kill(); throw 'it did not end' }
        if (-not (Test-Path -LiteralPath $out)) { throw "no answer: $($er.Result)" }
        Test-WsSame ([IO.File]::ReadAllText($out)) 'False -33 False' 'sound, soundDb, and Common.ps1 not loaded'
    }
    Check 'Remove-PostJobFiles: the job file (and the result file when named) goes, and clip-post-* pairs older than a day in the temp folder go; a fresh pair and other files stay' {
        $tmpWas = $env:TEMP; $t = Join-Path $wsTmp 'tempdir'; [void](New-Item -ItemType Directory -Force $t); $env:TEMP = $t
        try {
            $jf = New-PostJobFile 'x.mp4' 'cap'; if (-not (Test-Path -LiteralPath $jf.JobFile) -or -not $jf.JobFile.StartsWith($t)) { throw "the job file: $($jf.JobFile)" }
            Test-WsSame ((Get-Content -LiteralPath $jf.JobFile -Raw | ConvertFrom-Json).caption) 'cap' 'its caption'
            $old = Join-Path $t ('clip-post-' + ('a' * 32) + '.json'); [IO.File]::WriteAllText($old, '{}'); (Get-Item -LiteralPath $old).LastWriteTime = (Get-Date).AddDays(-2)
            $oldJob = $old -replace '\.json$', '.job'; [IO.File]::WriteAllText($oldJob, '{}'); (Get-Item -LiteralPath $oldJob).LastWriteTime = (Get-Date).AddDays(-2)
            $other = Join-Path $t 'clip-post-notes.txt'; [IO.File]::WriteAllText($other, 'x'); (Get-Item -LiteralPath $other).LastWriteTime = (Get-Date).AddDays(-2)
            [IO.File]::WriteAllText($jf.ResultFile, '{}')
            $n = Remove-PostJobFiles -JobFile $jf.JobFile
            Test-WsSame $n 3 'how many went'; foreach ($f in $jf.JobFile, $old, $oldJob) { if (Test-Path -LiteralPath $f) { throw "$f is still there" } }
            foreach ($f in $jf.ResultFile, $other) { if (-not (Test-Path -LiteralPath $f)) { throw "$f went" } }
        } finally { $env:TEMP = $tmpWas }
    }
    Check 'pre-drafting picks the oldest clip the rule lets go on that has no caption and is not being drafted (a draft said "drafting" six minutes ago or more counts as stopped)' {
        $mk = { param($n, $ok) [pscustomobject]@{ Name = $n; Path = $n; Gate = [pscustomobject]@{ Ok = $ok } } }
        $q = @((& $mk 'a.mp4' $false), (& $mk 'b.mp4' $true), (& $mk 'c.mp4' $true), (& $mk 'd.mp4' $true))
        $env:CLIP_POSTDRAFTS_FILE = Join-Path $wsTmp 'pre-drafts.json'
        try {
            [IO.File]::WriteAllText($env:CLIP_POSTDRAFTS_FILE, ([ordered]@{ 'b.mp4' = @{ status = 'ready'; caption = 'x' }; 'c.mp4' = @{ status = 'drafting'; started = (Get-Date).AddMinutes(-2).ToString('s') } } | ConvertTo-Json))
            Test-WsSame (Get-PostPredraftNext $q).Name 'd.mp4' 'b has a caption, c is being drafted'
            [IO.File]::WriteAllText($env:CLIP_POSTDRAFTS_FILE, ([ordered]@{ 'b.mp4' = @{ status = 'ready'; caption = 'x' }; 'c.mp4' = @{ status = 'drafting'; started = (Get-Date).AddMinutes(-7).ToString('s') } } | ConvertTo-Json))
            Test-WsSame (Get-PostPredraftNext $q).Name 'c.mp4' 'a stopped draft'
            Test-WsSame (Get-PostPredraftNext @($q[0], $q[1])) $null 'nothing left'
        } finally { $env:CLIP_POSTDRAFTS_FILE = $null }
    }
    if (-not (Test-Path -LiteralPath $wsRecs)) { Skip "the Post page's live checks (the test recordings folder $wsRecs is not on this machine)" } else {      # JOIN 3: on a Mac the fixture's Join-Path on D:\ threw and ended the run
    $poRecs = New-PoFixture 'post-recs'; Set-PoAppFiles
    $wp = $null
    try {
        $env:CLIPSTUDIO_RECORDINGS = $poRecs
        $wsRecsWas = $wsRecs; $wsRecs = $poRecs
        try { $wp = Start-WsServer $poServerArgs -Instance ('test-post-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)) } finally { $wsRecs = $wsRecsWas }
        $sp = Get-WsSession $wp
        $d = Get-PoJson $wp '/api/post'

        Check 'GET /api/post: the queue is the files of Highlights\Posted oldest first, each with exactly what Get-PostedGate says (state, line, reason), its title and layout as today''s Get-Title makes them, and when it was saved' {
            $files = @(Get-ChildItem -LiteralPath (Get-PostedFolder) -File -Filter *.mp4 | Sort-Object LastWriteTime)
            Test-WsSame @($d.Queue).Count $files.Count 'how many'; Test-WsSame $d.Queue[0].Name $poName04 'the first (oldest)'
            for ($i = 0; $i -lt $files.Count; $i++) {
                $q = $d.Queue[$i]; $g = Get-PostedGate $files[$i].FullName
                Test-WsSame $q.Name $files[$i].Name "name $i"; Test-WsSame $q.Gate.Ok ([bool]$g.Ok) "Ok $i"; Test-WsSame $q.Gate.Line $g.Line "Line $i"; Test-WsSame $q.Gate.Why $g.Why "Why $i"; Test-WsSame $q.Gate.Kind $g.Kind "Kind $i"; Test-WsSame $q.Gate.Anyway ([bool]$g.Anyway) "Anyway $i"
                Test-WsSame $q.Title (($files[$i].BaseName -replace '\s*\([^)]*\)\s*$', '').Trim()) "Title $i"
                Test-WsSame $q.SavedText $files[$i].LastWriteTime.ToString('MMM d, h:mm tt', [Globalization.CultureInfo]::InvariantCulture) "SavedText $i"
            }
            Test-WsSame $d.Queue[1].Gate.Line 'Not checked: where it came from is not on record' 'the refused clip''s line'
            Test-WsSame $d.Queue[0].Gate.Ok $true 'the saved clip passed'
        }
        Check 'GET /api/post: the summary (today''s words), the preferences (postqueue.json), and each clip''s draft (postdrafts.json: caption, Claude''s questions, the Why? text) are what the files hold' {
            Test-WsSame $d.Summary.Text '2 waiting, 1 cannot be posted. 0 posted so far.' 'Summary'; Test-WsSame $d.Summary.Posted 0 'Posted'
            $pq = Get-Content -LiteralPath $poQueueFile -Raw | ConvertFrom-Json
            foreach ($k in 'always', 'autoOpen', 'sound', 'soundDb', 'autoPost') { Test-WsSame $d.Prefs.$k $pq.$k "Prefs.$k" }
            $dr = $d.Queue[1].Draft; $raw = (Get-Content -LiteralPath $poDraftsFile -Raw -Encoding UTF8 | ConvertFrom-Json).$poName02
            Test-WsSame $dr.Ready $true 'Ready'; Test-WsSame $dr.Caption $raw.caption 'Caption'; Test-WsSame $dr.Note 'Caption ready.' 'Note'; Test-WsSame $dr.Ask $true 'Ask'
            Test-WsSame (@($dr.Questions) -join '|') (@($raw.questions) -join '|') 'Questions'
            Test-WsSame $dr.Why 'Searches it should rank for: song reaction, first time hearing.  Best cover: the frame at 0:03.  A pause makes people stay.' 'Why'
            Test-WsSame $d.Queue[0].Draft.Ready $false 'clip 04 has no draft'; Test-WsSame $d.Queue[0].Draft.Note '' 'its note'
            Test-WsSame $d.Can.PostForMe $true 'Can.PostForMe (a browser is named)'; Test-WsSame $d.Can.PostForMeSaid '' 'Can.PostForMeSaid'
            Test-WsSame $d.Can.CopyKey 'Ctrl+C' 'Can.CopyKey (M10)'; Test-WsSame $d.Can.OpenEarly $false 'Can.OpenEarly (M14: Edge as always)'
        }
        Check 'the clip and its still are served only for a file the queue lists (Range answers 206); any other name, a path or ".." is 404' {
            $len = (Get-Item -LiteralPath (Join-Path (Get-PostedFolder) $poName04)).Length
            $r = Invoke-WsRaw $wp.Port ('/api/post/clip?name=' + [Uri]::EscapeDataString($poName04)) @{ 'X-Clip-Token' = $wp.Token; Range = 'bytes=0-99' }
            Test-WsSame $r.Status 206 'status'; Test-WsSame $r.Body.Length 100 'bytes'; if (($r.Headers['content-range'] -join '') -ne "bytes 0-99/$len") { throw "Content-Range $($r.Headers['content-range'])" }
            $s = Invoke-WsRaw $wp.Port ('/api/post/still?name=' + [Uri]::EscapeDataString($poName04)) @{ 'X-Clip-Token' = $wp.Token }
            if ($s.Status -ne 200 -or $s.Body[0] -ne 0xFF -or $s.Body[1] -ne 0xD8) { throw "the still answered $($s.Status), not a JPEG" }
            foreach ($bad in 'nope.mp4', '..', ('..%2F' + [Uri]::EscapeDataString($poRec) + '%2Fclips.json'), ([Uri]::EscapeDataString("$poRec/Formatted/$poName04")), '..%5Cclips.json', ([Uri]::EscapeDataString((Join-Path (Get-PostedFolder) $poName04)))) { $r = Invoke-WsRaw $wp.Port "/api/post/clip?name=$bad" @{ 'X-Clip-Token' = $wp.Token }; if ($r.Status -ne 404) { throw "name '$bad' answered $($r.Status)" } }
            if ((Invoke-WsRaw $wp.Port ('/api/post/clip?name=' + [Uri]::EscapeDataString($poName04))).Status -ne 403) { throw 'the clip is served without the token' }
        }
        Check 'every Post action is a guarded POST: each is refused without the form token (403) and without Origin (403), and changes nothing' {
            $before = [IO.File]::ReadAllText($poQueueFile)
            foreach ($a in 'prefs', 'copy', 'anyway', 'manual', 'markposted', 'show', 'autopilot', 'draft', 'predraft', 'window') {
                $body = (@{ name = $poName02; caption = 'x'; always = '#changed'; autoPost = $true } | ConvertTo-Json -Compress)
                $r = Invoke-WsPost $wp $sp "/api/post/$a" $body -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "$a without the form token answered $($r.Status)" }
                $r = Invoke-WsPost $wp $sp "/api/post/$a" $body -Drop @('Origin'); if ($r.Status -ne 403) { throw "$a without Origin answered $($r.Status)" }
                if ((Invoke-WsRaw $wp.Port "/api/post/$a" @{ 'X-Clip-Token' = $wp.Token }).Status -ne 404) { throw "$a answers a GET" }
            }
            Test-WsSame ([IO.File]::ReadAllText($poQueueFile)) $before 'postqueue.json'
            if (@(Get-PoRecord).Count) { throw 'the stand-in was called' }
            if (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) 'posted-from.json')) { $m = Get-Content -LiteralPath (Join-Path (Get-PostedFolder) 'posted-from.json') -Raw | ConvertFrom-Json; if ($m.$poName02) { throw 'Post it anyway was recorded' } }
        }
        Check 'Save preferences writes postqueue.json as today''s Save-Prefs does (soundDb kept) and logs what changed; a wrong type or too long a text is 400 and the file is unchanged' {
            $r = Invoke-WsPost $wp $sp '/api/post/prefs' '{"always":"#reaction #gta6","autoOpen":false}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $pq = Get-Content -LiteralPath $poQueueFile -Raw | ConvertFrom-Json
            Test-WsSame $pq.always '#reaction #gta6' 'always'; Test-WsSame $pq.autoOpen $false 'autoOpen'; Test-WsSame $pq.soundDb -40 'soundDb'; Test-WsSame $pq.sound $true 'sound'
            if ((Get-Content $wp.Log -Raw) -notmatch 'post\.prefs : post preferences: always ''#reaction #music'' -> ''#reaction #gta6'', autoOpen ''True'' -> ''False''') { throw 'the change is not in the log' }
            $before = [IO.File]::ReadAllText($poQueueFile)
            foreach ($bad in '{"autoPost":"yes"}', '{"sound":1}', ('{"always":"' + ('#a' * 300) + '"}'), '{"always":5}') { $r = Invoke-WsPost $wp $sp '/api/post/prefs' $bad; if ($r.Status -ne 400) { throw "$bad answered $($r.Status)" } }
            Test-WsSame ([IO.File]::ReadAllText($poQueueFile)) $before 'postqueue.json after the refusals'
        }
        Check 'Copy caption answers the caption with every always-tag it lacks added (Get-CaptionText), saves the hashtags, and refuses a clip not in the queue (404)' {
            $r = Invoke-WsPost $wp $sp '/api/post/copy' (@{ name = $poName02; caption = "Hook line`n`n#reaction"; always = '#reaction #gta6 #Reaction' } | ConvertTo-Json -Compress)
            if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame ($r.Text | ConvertFrom-Json).data.Caption "Hook line`n`n#reaction #gta6" 'the caption'
            Test-WsSame (Get-Content -LiteralPath $poQueueFile -Raw | ConvertFrom-Json).always '#reaction #gta6 #Reaction' 'always saved'
            $r = Invoke-WsPost $wp $sp '/api/post/copy' '{"name":"..\\clips.json","caption":"x"}'; if ($r.Status -ne 404) { throw "a bad name answered $($r.Status)" }
            $r = Invoke-WsPost $wp $sp '/api/post/copy' (@{ name = $poName02; caption = 5 } | ConvertTo-Json -Compress); if ($r.Status -ne 400) { throw "a caption that is a number answered $($r.Status)" }
        }
        Check 'Post to TikTok by hand (Post for me off) asks the rule first: a refused clip is 409 with today''s words and nothing is recorded; a passed clip gives the caption and NO address in test mode, and the stand-in record says what a real press would open' {
            $r = Invoke-WsPost $wp $sp '/api/post/manual' (@{ name = $poName02; caption = 'x'; always = '' } | ConvertTo-Json -Compress)
            Test-WsSame $r.Status 409 'refused'; Test-WsSame $r.Text 'Not posted. Not checked: where it came from is not on record. Post it anyway is under More.' 'the words'
            if (@(Get-PoRecord).Count) { throw 'a refused post was recorded' }
            $r = Invoke-WsPost $wp $sp '/api/post/manual' (@{ name = $poName04; caption = 'My caption'; always = '#reaction' } | ConvertTo-Json -Compress)
            if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $x = ($r.Text | ConvertFrom-Json).data; Test-WsSame $x.Caption 'My caption #reaction' 'Caption'; Test-WsSame $x.UploadUrl '' 'UploadUrl (test mode opens nothing)'
            $rec = @(Get-PoRecord); Test-WsSame $rec.Count 1 'records'; Test-WsSame $rec[0].step 'manual' 'step'; Test-WsSame $rec[0].wouldOpen 'https://www.tiktok.com/tiktokstudio/upload' 'what a real press opens'
            if (-not (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) $poName04))) { throw 'the clip was moved' }
        }
        Check 'Post it anyway is Set-PostedAnyway: the clip passes afterwards, marked as your call in posted-from.json, and it is logged; a clip that already passes changes nothing' {
            $r = Invoke-WsPost $wp $sp '/api/post/anyway' (@{ name = $poName02 } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame ($r.Text | ConvertFrom-Json).data.Said 'Recorded as your call. Nothing is posted yet.' 'Said'
            $g = Get-PostedGate (Join-Path (Get-PostedFolder) $poName02); Test-WsSame $g.Ok $true 'Ok'; Test-WsSame $g.Anyway $true 'Anyway'
            $m = (Get-Content -LiteralPath (Join-Path (Get-PostedFolder) 'posted-from.json') -Raw | ConvertFrom-Json).$poName02; Test-WsSame $m.anyway.by 'you' 'by'
            Test-WsSame (Get-PoJson $wp '/api/post').Queue[1].Gate.Line $g.Line 'the page''s line'
            if ((Get-Content $wp.Log -Raw) -notmatch [regex]::Escape("post.anyway : post it anyway, by you: $poName02")) { throw 'not in the log' }
            $r = Invoke-WsPost $wp $sp '/api/post/anyway' (@{ name = $poName04 } | ConvertTo-Json -Compress); Test-WsSame $r.Status 200 'a passed clip'
            $r = Invoke-WsPost $wp $sp '/api/post/anyway' '{"name":"nope.mp4"}'; Test-WsSame $r.Status 404 'an unknown clip'
        }
        Check 'M29 Post it anyway for a clip on record whose folder cannot be found answers the ruled sentence in Said (the page shows it as it is), records nothing, and the queue''s line says so' {
            $pd = Get-PostedFolder; $gn = 'Folder gone (Hook cut).mp4'; $gf = Join-Path $pd $gn; $gone = Join-Path $wsTmp 'a-folder-that-is-gone'
            $mapFile = Join-Path $pd 'posted-from.json'; $mapWas = $(if (Test-Path -LiteralPath $mapFile) { [IO.File]::ReadAllBytes($mapFile) } else { $null })
            try {
                Copy-Item -LiteralPath (Join-Path $pd $poName04) -Destination $gf
                $map = Read-PostedMap $pd; $map[$gn] = [pscustomobject][ordered]@{ dir = $gone; clip = 'Gone highlight 09 at 0-09-00'; layout = 'hook'; saved = '2031-01-02T05:00:00'; checked = '2031-01-02T04:00:00' }; Save-PostedMap $pd $map
                $mapSet = [IO.File]::ReadAllText($mapFile)
                $r = Invoke-WsPost $wp $sp '/api/post/anyway' (@{ name = $gn } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
                $x = ($r.Text | ConvertFrom-Json).data; Test-WsSame $x.Ok $false 'Ok'; Test-WsSame $x.Said 'Not recorded. This clip''s folder cannot be found on this computer.' 'Said'
                Test-WsSame ([IO.File]::ReadAllText($mapFile)) $mapSet 'posted-from.json is untouched'
                $q = @((Get-PoJson $wp '/api/post').Queue | Where-Object { $_.Name -eq $gn })[0]; Test-WsSame $q.Gate.Line 'Not checked: this clip''s folder cannot be found on this computer' 'the queue''s line'
                if ([string]$q.Gate.Why -match 'Nothing is on record') { throw "the reason: $($q.Gate.Why)" }
            } finally { Remove-Item -LiteralPath $gf -Force -ErrorAction SilentlyContinue; if ($null -ne $mapWas) { [IO.File]::WriteAllBytes($mapFile, $mapWas) } else { Remove-Item -LiteralPath $mapFile -Force -ErrorAction SilentlyContinue } }
        }
        Check 'a draft is a job: Draft-Post.ps1 under the app''s dry setting writes the plain caption (no AI asked); the same clip twice at once is 409; a refused clip without force is 409' {
            $r = Invoke-WsPost $wp $sp '/api/post/draft' (@{ name = $poName04; force = $true } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId
            $r2 = Invoke-WsPost $wp $sp '/api/post/draft' (@{ name = $poName04; force = $true } | ConvertTo-Json -Compress)
            $v = Get-PoJson $wp "/api/jobs/status?id=$id"
            if ($v.State -eq 'running' -and $r2.Status -ne 409) { throw "a second draft of the same clip answered $($r2.Status)" }
            $v = Wait-PoJob $wp $id 120; Test-WsSame $v.State 'done' 'State'
            $dr = (Get-Content -LiteralPath $poDraftsFile -Raw -Encoding UTF8 | ConvertFrom-Json).$poName04      # the child wrote the seam's file (CLIP_POSTDRAFTS_FILE), not the app's
            Test-WsSame $dr.status 'fallback' 'status'; Test-WsSame $dr.note 'Claude is not available on this PC, so this is a plain caption.' 'note (the dry setting: no Claude)'
            Test-WsSame ((Get-PoAppBytes)['postdrafts.json']) $poAppWas['postdrafts.json'] 'the app''s own postdrafts.json'
            $q = (Get-PoJson $wp '/api/post').Queue[0]; Test-WsSame $q.Draft.Ready $true 'Ready'; Test-WsSame $q.Draft.Caption $dr.caption 'the page''s caption'
            $fx = New-PoFixture 'post-recs-x'; $env:CLIPSTUDIO_RECORDINGS = $poRecs      # a second copy only to have a refused clip again
            $wsRecsWas = $wsRecs; $wsRecs = $fx; $wx = $null
            try {
                $wx = Start-WsServer $poServerArgs; $sx = Get-WsSession $wx
                $r = Invoke-WsPost $wx $sx '/api/post/draft' (@{ name = $poName02 } | ConvertTo-Json -Compress); Test-WsSame $r.Status 409 'a refused clip'
            } finally { Stop-WsServer $wx; $wsRecs = $wsRecsWas }
        }
        Check 'pre-drafting is one job (Draft-Post.ps1 -Predraft): it drafts the clip that may go on and has no caption (clip 04) into the seam''s postdrafts.json, leaves the drafted one alone; a second start has nothing to do and says so; refused in test mode without the dry setting' {
            $before = (Get-Content -LiteralPath $poDraftsFile -Raw -Encoding UTF8 | ConvertFrom-Json)
            $start = [ordered]@{ $poName02 = $before.$poName02 }      # clip 04 without a draft (the draft check before this one made it one)
            [IO.File]::WriteAllText($poDraftsFile, ($start | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
            $r = Invoke-WsPost $wp $sp '/api/post/predraft' '{}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId; if (-not $id) { throw "no job: $($r.Text)" }
            $v = Wait-PoJob $wp $id 180; Test-WsSame $v.State 'done' 'State'
            $after = (Get-Content -LiteralPath $poDraftsFile -Raw -Encoding UTF8 | ConvertFrom-Json)
            Test-WsSame $after.$poName04.status 'fallback' 'clip 04 drafted (the dry setting: the plain caption)'
            Test-WsSame $after.$poName02.caption $before.$poName02.caption 'clip 02 kept its caption'
            $r = Invoke-WsPost $wp $sp '/api/post/predraft' '{}'; Test-WsSame $r.Status 200 'the second start'
            $x = ($r.Text | ConvertFrom-Json).data; Test-WsSame $x.JobId $null 'no job'; Test-WsSame $x.Said 'Every clip that may be posted has a caption.' 'Said'
            Test-WsSame ((Get-PoAppBytes)['postdrafts.json']) $poAppWas['postdrafts.json'] 'the app''s own postdrafts.json'
            # put the drafts back as they were
            [IO.File]::WriteAllText($poDraftsFile, ($before | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
        }
        Check 'Show file is a guarded POST that, in test mode, records the call and opens nothing; a name not in the queue is 404' {
            Clear-PoRecord
            $r = Invoke-WsPost $wp $sp '/api/post/show' (@{ name = $poName04 } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame ($r.Text | ConvertFrom-Json).data.Said 'Test mode: nothing was opened.' 'Said'
            $rec = @(Get-PoRecord); Test-WsSame $rec.Count 1 'records'; Test-WsSame $rec[0].step 'show' 'step'; Test-WsSame $rec[0].path (Join-Path (Get-PostedFolder) $poName04) 'path'
            $r = Invoke-WsPost $wp $sp '/api/post/show' '{"name":"nope.mp4"}'; Test-WsSame $r.Status 404 'an unknown clip'
            Clear-PoRecord
        }
        Check 'test mode refuses a draft without the app''s dry setting (no CLIP_CLAUDE_EXE): no AI can be asked from a test' {
            $was = $env:CLIP_CLAUDE_EXE; $env:CLIP_CLAUDE_EXE = ''; $wsRecsWas = $wsRecs; $wsRecs = $poRecs; $wx = $null
            try { $wx = Start-WsServer $poServerArgs } finally { $env:CLIP_CLAUDE_EXE = $was; $wsRecs = $wsRecsWas }
            try {
                $r = Invoke-WsPost $wx (Get-WsSession $wx) '/api/post/draft' (@{ name = $poName04; force = $true } | ConvertTo-Json -Compress)
                Test-WsSame $r.Status 409 'status'; if ($r.Text -notmatch 'dry setting') { throw $r.Text }
            } finally { Stop-WsServer $wx }
        }
        Check 'Post for me (the autopilot) is a job run by the STAND-IN in test mode: refused while Post for me is off; started, it records -JobFile -MarkPosted -ResultFile with the clip and caption; one at a time (409); its result is read back; nothing is moved' {
            Clear-PoRecord
            $body = (@{ name = $poName04; caption = 'Auto caption'; always = '#reaction' } | ConvertTo-Json -Compress)
            $r = Invoke-WsPost $wp $sp '/api/post/autopilot' $body; Test-WsSame $r.Status 409 'with Post for me off'
            [void](Invoke-WsPost $wp $sp '/api/post/prefs' '{"autoPost":true}')
            $r = Invoke-WsPost $wp $sp '/api/post/autopilot' $body; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId
            $r2 = Invoke-WsPost $wp $sp '/api/post/autopilot' $body; Test-WsSame $r2.Status 409 'a second post while one runs'
            Test-WsSame (Get-PoJson $wp '/api/post').Posting.JobId $id 'GET /api/post names the running post'
            $v = Wait-PoJob $wp $id 60; Test-WsSame $v.State 'done' 'State'; Test-WsSame $v.Result.ok $true 'Result.ok'; Test-WsSame $v.Result.message 'Stand-in: nothing was posted.' 'Result.message'
            $rec = @(Get-PoRecord); Test-WsSame $rec.Count 1 'records'; Test-WsSame $rec[0].step 'autopilot' 'step'; Test-WsSame $rec[0].markPosted $true 'MarkPosted'
            Test-WsSame $rec[0].caption 'Auto caption #reaction' 'caption'; Test-WsSame $rec[0].path (Join-Path (Get-PostedFolder) $poName04) 'path'
            if (-not $rec[0].jobFile -or -not $rec[0].resultFile) { throw 'no job file or result file' }
            if (Test-Path -LiteralPath $rec[0].jobFile) { throw 'the job file is still there after the post (Remove-PostJobFiles)' }
            if (-not (Test-Path -LiteralPath $rec[0].resultFile)) { throw 'the result file went before the page could read it' }
            if (-not (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) $poName04))) { throw 'the clip was moved' }
            $r = Invoke-WsPost $wp $sp '/api/post/window' '{}'; if ($r.Status -ne 200) { throw "the TikTok window answered $($r.Status)" }
            [void](Wait-PoJob $wp (($r.Text | ConvertFrom-Json).data.JobId) 30); $rec = @(Get-PoRecord); Test-WsSame $rec[-1].step 'open-window' 'the window: the stand-in, nothing opened'
            [void](Invoke-WsPost $wp $sp '/api/post/prefs' '{"autoPost":false}')
        }
        Check 'Mark posted moves the file to Posted\TikTok and appends posted-log.csv with the caption (today''s format), logs it, and the summary counts it; a name not in the queue is 404' {
            $r = Invoke-WsPost $wp $sp '/api/post/markposted' (@{ name = $poName04; caption = "Line one`nsaid ""hi"""; always = '#reaction' } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            if (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) $poName04)) { throw 'still in Posted' }
            if (-not (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) "TikTok\$poName04"))) { throw 'not in Posted\TikTok' }
            $csv = @(Get-Content -LiteralPath $poLogFile -Encoding UTF8); Test-WsSame $csv[0] 'posted,file,caption' 'header'
            if ($csv[1] -notmatch ('^"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d","' + [regex]::Escape($poName04) + '","Line one said ''hi'' #reaction"$')) { throw "the line: $($csv[1])" }
            $d2 = Get-PoJson $wp '/api/post'; Test-WsSame $d2.Summary.Text '1 waiting. 1 posted so far.' 'Summary'
            if ((Get-Content $wp.Log -Raw) -notmatch [regex]::Escape("post.markposted : marked posted to TikTok: $poName04")) { throw 'not in the log' }
            $r = Invoke-WsPost $wp $sp '/api/post/markposted' (@{ name = $poName04 } | ConvertTo-Json -Compress); Test-WsSame $r.Status 404 'the same clip again'
        }
        Check 'where no browser can be driven (CLIP_BROWSER_EXE names a missing file), Post for me is withdrawn: GET says so in plain words, turning it on is refused (409) and the file unchanged, the autopilot and the TikTok window are refused (501) with the same words, nothing is recorded; Post by hand still works' {
            Clear-PoRecord
            $fx = New-PoFixture 'post-recs-nob'; $env:CLIPSTUDIO_RECORDINGS = $poRecs; Set-PoAppFiles
            $wasB = $env:CLIP_BROWSER_EXE; $env:CLIP_BROWSER_EXE = Join-Path $wsTmp 'no-such-browser.exe'; $wsRecsWas = $wsRecs; $wsRecs = $fx; $wx = $null
            try { $wx = Start-WsServer $poServerArgs } finally { $env:CLIP_BROWSER_EXE = $wasB; $wsRecs = $wsRecsWas }
            try {
                $sx = Get-WsSession $wx; $said = "Not available on this machine: Post for me. The browser CLIP_BROWSER_EXE names is not there ($(Join-Path $wsTmp 'no-such-browser.exe')). Post still copies the caption and opens TikTok for you to finish."
                $g = Get-PoJson $wx '/api/post'; Test-WsSame $g.Can.PostForMe $false 'Can.PostForMe'; Test-WsSame $g.Can.PostForMeSaid $said 'Can.PostForMeSaid'
                $before = [IO.File]::ReadAllText($poQueueFile)
                $r = Invoke-WsPost $wx $sx '/api/post/prefs' '{"autoPost":true}'; Test-WsSame $r.Status 409 'turning it on'; Test-WsSame $r.Text $said 'its words'
                Test-WsSame ([IO.File]::ReadAllText($poQueueFile)) $before 'postqueue.json'
                $r = Invoke-WsPost $wx $sx '/api/post/prefs' '{"autoPost":false,"sound":false}'; Test-WsSame $r.Status 200 'turning it off and other switches still save'
                $body = (@{ name = $poName04; caption = 'c'; always = '' } | ConvertTo-Json -Compress)
                $r = Invoke-WsPost $wx $sx '/api/post/autopilot' $body; Test-WsSame $r.Status 501 'the autopilot'; Test-WsSame $r.Text $said 'its words'
                $r = Invoke-WsPost $wx $sx '/api/post/window' '{}'; Test-WsSame $r.Status 501 'the TikTok window'; Test-WsSame $r.Text $said 'its words'
                if (@(Get-PoRecord).Count) { throw 'something was recorded' }
                $r = Invoke-WsPost $wx $sx '/api/post/manual' $body; Test-WsSame $r.Status 200 'Post by hand'
            } finally { Stop-WsServer $wx; Clear-PoRecord }
        }
    } finally { Stop-WsServer $wp }

    # ---------- the page itself, in headless Edge ----------
    if (-not $poEdge) { Skip 'the Post page in headless Edge: Microsoft Edge is not on this PC' }
    else {
        Clear-PoRecord
        $poRecs2 = New-PoFixture 'post-recs-page'; Set-PoAppFiles
        $wsRecsWas = $wsRecs; $wsRecs = $poRecs2; $wq = $null; $edge = $null
        try {
            $wq = Start-WsServer $poServerArgs; $wsRecs = $wsRecsWas
            $edge = Start-WebEdge ($wq.Url + '&page=post&menu=folded') -TmpDir $wsTmp; $script:poE = $edge
            Invoke-PoJs 'new Promise(function (r) { var n = 0; (function w() { if ((document.documentElement.getAttribute(''data-ready'') === ''1'' && document.querySelectorAll(''#po-list .po-row'').length) || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
            Invoke-PoJs 'window.__opened = []; window.open = function (u) { window.__opened.push(String(u)); return null; }; 1' | Out-Null
            Check 'the page loads in headless Edge: the queue''s two rows with their lines, the first clip chosen, its video and still from /api/post, POST TO TIKTOK on, the More fold shut (the chosen clip passed)' {
                $o = Invoke-PoJs '(function () { var rows = Array.prototype.map.call(document.querySelectorAll(''#po-list .po-row''), function (r) { return r.textContent; }); return { rows: rows, sel: document.querySelector(''#po-list .po-row[aria-selected="true"]'').textContent, src: document.getElementById(''po-video'').getAttribute(''src''), post: document.getElementById(''po-post'').textContent, dis: document.getElementById(''po-post'').disabled, more: document.getElementById(''po-more-btn'').getAttribute(''aria-expanded''), summary: document.getElementById(''po-summary'').textContent, gate: document.getElementById(''po-gatenote'').textContent }; })()'
                Test-WsSame @($o.rows).Count 2 'rows'; if ($o.rows[1] -notmatch 'Not checked: where it came from is not on record') { throw "row 2: $($o.rows[1])" }
                if ($o.rows[0] -match 'Passed [0-9]+ of [0-9]+ checks') { throw "the passed clip's row repeats the checks line (it is said once, under the monitor): $($o.rows[0])" }
                if ($o.sel -notmatch [regex]::Escape(($poName04 -replace '\.mp4$', ''))) { throw "chosen: $($o.sel)" }
                Test-WsSame $o.src ('/api/post/clip?name=' + [Uri]::EscapeDataString($poName04)) 'video src'; Test-WsSame $o.post 'Post to TikTok' 'the main button'; Test-WsSame $o.dis $false 'disabled'
                Test-WsSame $o.more 'false' 'More'; Test-WsSame $o.summary '2 waiting, 1 cannot be posted. 0 posted so far.' 'summary'; Test-WsSame $o.gate 'Passed 14 of 14 checks' 'the gate line (no slogan)'
            }
            Check 'keyboard: Tab goes list, POST TO TIKTOK, More, the tabs, the caption, hashtags, Redraft, Copy caption, in that order, each with a visible focus ring; Down on the list chooses the next clip' {
                Invoke-PoJs 'document.activeElement && document.activeElement.blur(); document.body.focus(); 1' | Out-Null
                $seen = @(); $rings = @()
                for ($i = 0; $i -lt 14; $i++) { Send-PoKey 'Tab'; $seen += (Invoke-PoJs $poActive); $rings += (Invoke-PoJs 'getComputedStyle(document.activeElement).outlineStyle + '' '' + getComputedStyle(document.activeElement).outlineWidth') }
                $ids = @($seen | ForEach-Object { ($_ -split ':')[0] })
                $want = @('option', 'po-post', 'po-more-btn', 'tab', 'po-caption', 'po-tags', 'po-redraft', 'po-copy')
                $at = -1; foreach ($w in $want) { $k = [Array]::IndexOf($ids, $w, $at + 1); if ($k -lt 0) { throw "Tab never reached $w after position ${at}: $($seen -join ' | ')" }; $at = $k }
                for ($i = 0; $i -lt $ids.Count; $i++) { if ($ids[$i] -in $want -and $rings[$i] -match '^none') { throw "no focus ring on $($seen[$i]): $($rings[$i])" } }
                [void]$wsNotes.Add("Post page Tab order: $($seen -join ' > ')")
                Invoke-PoJs 'document.querySelector(''#po-list .po-row'').focus(); 1' | Out-Null; Send-PoKey 'Down'; Start-Sleep -Milliseconds 800
                $o = Invoke-PoJs '({ sel: document.querySelector(''#po-list .po-row[aria-selected="true"]'').textContent, more: document.getElementById(''po-more-btn'').getAttribute(''aria-expanded''), ask: !document.getElementById(''po-askblock'').hidden, cap: document.getElementById(''po-caption'').value, any: !document.getElementById(''po-anyway-wrap'').hidden, redraft: !document.getElementById(''po-redraft'').hidden })'
                if ($o.sel -notmatch 'highlight 02') { throw "Down chose $($o.sel)" }
                Test-WsSame $o.more 'true' 'More opens for a refused clip'; Test-WsSame $o.ask $true 'Claude''s question shows'; Test-WsSame $o.any $true 'Post it anyway shows'; Test-WsSame $o.redraft $false 'Redraft makes room'
                if ($o.cap -notmatch 'I had to pause it after THAT line') { throw "the caption: $($o.cap)" }
            }
            Check 'POST TO TIKTOK on a refused clip (Enter) says it is not posted and why, records nothing; Post it anyway takes two presses (the confirm step) and then the clip passes' {
                Invoke-PoJs 'document.getElementById(''po-post'').focus(); 1' | Out-Null; Send-PoKey 'Enter'
                Test-WsSame (Invoke-PoJs $poStatus) 'Not posted. Post it anyway is under More.' 'status'
                if (@(Get-PoRecord).Count) { throw 'a refused clip was recorded' }
                Invoke-PoJs 'document.getElementById(''po-anyway'').focus(); 1' | Out-Null; Send-PoKey 'Space'; Start-Sleep -Milliseconds 600
                $o = Invoke-PoJs '({ t: document.getElementById(''po-anyway'').textContent, armed: document.getElementById(''po-anyway'').classList.contains(''ui-armed''), red: document.getElementById(''po-anyway'').classList.contains(''ui-stop'') })'
                Test-WsSame $o.armed $true 'armed after one press'; Test-WsSame $o.red $false 'Post it anyway is not red';if ((Get-PostedGate (Join-Path (Get-PostedFolder) $poName02)).Ok) { throw 'one press already recorded it' }
                Send-PoKey 'Space'; Start-Sleep -Milliseconds 2000
                Test-WsSame (Get-PostedGate (Join-Path (Get-PostedFolder) $poName02)).Ok $true 'passes after the second press'
                Test-WsSame (Invoke-PoJs $poStatus) 'Recorded as your call. Nothing is posted yet.' 'status'
            }
            Check 'POST TO TIKTOK on a passed clip: Claude''s open question is asked first; then the first press only arms it (outlined gold, not red, press again) and posts nothing; the second goes through the stand-in, the caption is copied, and no posting site is opened' {
                Invoke-PoJs 'document.getElementById(''po-post'').focus(); 1' | Out-Null; Send-PoKey 'Enter'
                Test-WsSame (Invoke-PoJs $poStatus) 'Claude has a question. Answer it, or press Post again.' 'the question first'
                Send-PoKey 'Enter'
                $o = Invoke-PoJs '({ t: document.getElementById(''po-post'').textContent, armed: document.getElementById(''po-post'').classList.contains(''ui-armed''), red: getComputedStyle(document.getElementById(''po-post'')).color === ''rgb(255, 59, 48)'' || document.getElementById(''po-post'').classList.contains(''ui-stop''), ask: document.getElementById(''po-post'').nextElementSibling.textContent })'
                Test-WsSame $o.armed $true 'armed'; Test-WsSame $o.red $false 'not red'; Test-WsSame $o.ask 'Press again: the caption is copied and TikTok opens.' 'the line under the button'; Test-WsSame $o.t 'Post to TikTok: press again' 'its words'; if (@(Get-PoRecord).Count) { throw 'one press posted' }
                Send-PoKey 'Enter'; Start-Sleep -Milliseconds 2500
                $rec = @(Get-PoRecord); Test-WsSame $rec.Count 1 'records'; Test-WsSame $rec[0].step 'manual' 'step'; Test-WsSame $rec[0].path (Join-Path (Get-PostedFolder) $poName02) 'path'
                if ($rec[0].caption -notmatch '#reaction' -or $rec[0].caption -notmatch '#music') { throw "the always-tags are not in the caption: $($rec[0].caption)" }
                $o = Invoke-PoJs '({ s: document.getElementById(''po-status'').textContent, opened: window.__opened.length, how: window.ClipPostPage.state.lastCopyHow, copied: window.ClipPostPage.state.lastCopy })'
                Test-WsSame $o.opened 0 'windows opened'; if ($o.s -notmatch 'Drag the file in, paste, post\.$') { throw "status: $($o.s)" }
                Test-WsSame $o.copied $rec[0].caption 'what was copied'; [void]$wsNotes.Add("Post page copy path in headless Edge: $($o.how)")
            }
            Check 'Copy caption (Space) copies through the browser''s clipboard or its plain fallback and says so; the Settings tab (Enter) shows the three switches and TikTok window, which is off while Post for me is off' {
                Invoke-PoJs 'document.getElementById(''po-copy'').focus(); 1' | Out-Null; Send-PoKey 'Space'; Start-Sleep -Milliseconds 1500
                $s = Invoke-PoJs $poStatus; if ($s -ne 'Caption copied.' -and $s -notmatch '^Not copied') { throw "status: $s" }
                Invoke-PoJs 'document.querySelector(''#po-tabs [data-value="settings"]'').focus(); 1' | Out-Null; Send-PoKey 'Enter'
                $o = Invoke-PoJs '({ set: !document.getElementById(''po-tab-settings'').hidden, cap: !document.getElementById(''po-tab-caption'').hidden, sw: Array.prototype.map.call(document.querySelectorAll(''#po-tab-settings [role=switch]''), function (b) { return b.getAttribute(''aria-label'') + ''='' + b.getAttribute(''aria-checked''); }), win: document.getElementById(''po-window'').disabled })'
                Test-WsSame $o.set $true 'settings shown'; Test-WsSame $o.cap $false 'caption hidden'
                Test-WsSame ($o.sw -join '|') 'Post for me=false|Open when a clip is ready to post=true|Trending sound, turned down=true' 'the switches'; Test-WsSame $o.win $true 'TikTok window off'
            }
            Check 'every click target of the page is at least 44 px tall, and gold is on one button only' {
                $o = Invoke-PoJs '(function () { var small = []; Array.prototype.forEach.call(document.querySelectorAll(''#page-post button, #page-post input, #page-post textarea''), function (b) { var r = b.getBoundingClientRect(); if (r.width && r.height < 43.5) { small.push((b.id || b.textContent.trim().slice(0, 20)) + '' '' + r.height); } }); var gold = Array.prototype.filter.call(document.querySelectorAll(''#page-post *''), function (e) { var c = getComputedStyle(e).backgroundColor; return c === ''rgb(255, 176, 0)''; }).map(function (e) { return e.id || e.className; }); return { small: small, gold: gold }; })()'
                if (@($o.small).Count) { throw "under 44 px: $($o.small -join ', ')" }
                Test-WsSame (@($o.gold) -join ',') 'po-post' "gold (the main button's colour: $(Invoke-PoJs 'getComputedStyle(document.getElementById(''po-post'')).backgroundColor + '' '' + document.getElementById(''po-post'').className'))"
            }
            Check 'pre-drafting from the page (Post-Queue.ps1''s 3 s timer): while the page is open, clips that may go on and have no caption make it start ONE background job (POST /api/post/predraft), which drafts them (the dry setting: the plain caption) into the seam''s postdrafts.json; never two at once' {
                $before = [IO.File]::ReadAllText($poDraftsFile); $lg0 = ([regex]::Matches((Get-Content -LiteralPath $wq.Log -Raw), 'started job post\.predraft')).Count
                try {
                    $q = @((Get-PoJson $wq '/api/post').Queue | Where-Object { $_.Gate.Ok }); if (-not $q.Count) { throw 'the fixture has no clip that may go on' }
                    [IO.File]::WriteAllText($poDraftsFile, '{}', (New-Object Text.UTF8Encoding($false)))      # no caption for any clip
                    $until = (Get-Date).AddSeconds(30); $most = 0
                    do {
                        Start-Sleep -Milliseconds 500
                        $run = @((Get-PoJson $wq '/api/jobs') | Where-Object { $_.Kind -eq 'post.predraft' -and $_.State -eq 'running' }).Count; if ($run -gt $most) { $most = $run }
                        $d = Get-Content -LiteralPath $poDraftsFile -Raw -Encoding UTF8 | ConvertFrom-Json
                        $done = @($q | Where-Object { $d.PSObject.Properties[$_.Name] -and [string]$d.($_.Name).caption }).Count
                    } while ($done -lt $q.Count -and (Get-Date) -lt $until)
                    Test-WsSame $done $q.Count 'every clip that may go on has a caption'
                    $lg1 = ([regex]::Matches((Get-Content -LiteralPath $wq.Log -Raw), 'started job post\.predraft')).Count; if ($lg1 -le $lg0) { throw 'the page started no predraft job' }
                    if ($most -gt 1) { throw "$most predraft jobs ran at once" }
                    foreach ($c in $q) { if ([string]$d.($c.Name).status -notin 'fallback', 'ready') { throw "$($c.Name): $($d.($c.Name) | ConvertTo-Json -Compress)" } }
                } finally { [IO.File]::WriteAllText($poDraftsFile, $before, (New-Object Text.UTF8Encoding($false))) }
            }
        } finally { if ($edge) { Stop-WebEdge $edge; $script:poE = $null }; Stop-WsServer $wq; $wsRecs = $wsRecsWas }
    }
    }      # the folder check above (JOIN 3)
} finally {
    foreach ($k in $poEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $poEnv[$k]) }
}
Check 'nothing here changed the app''s own postqueue.json, postdrafts.json or posted-log.csv (their bytes before and after; nothing was backed up or put back)' {
    $now = Get-PoAppBytes; foreach ($n in $poAppWas.Keys) { if ($now[$n] -ne $poAppWas[$n]) { throw "$n changed" } }
}

foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
