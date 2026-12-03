# The Stages page as a local web page (the Mac build, 11-28): Routes\stages.ps1 and Web\pages\stages, run for real against a server started by this same PowerShell
# (5.1 or 7). The frame (Invoke-WsRaw, Start-WsServer, Get-WsSession, Invoke-WsPost) is Tests\Web-Shell-Tests.ps1's.
#   - reading: every GET is compared with what the engine functions return when called here, in this process, on the fresh test recordings (read only)
#   - writing: every action on a SCRATCH COPY of those recordings' notes (clips.json, moments.json, understanding.json, seats.json) and finished clips, with empty
#     stand-ins for the recording and the found clips; the seats file and settings.json are temp files; nothing of the app's own, and nothing under the fresh recordings, is written
#   - the long jobs: the route always calls Start-ClipJobChild with the real script and its real arguments; the server is given -Seam "StandIn=<script>><Tests\Web-Stages-Standin.ps1>"
#     and the stand-in records the arguments it was given (and CLIPSTUDIO_STANDIN_FOR) in a file this test reads: start, status, the same key refused, cancel, done with its result
#   - the page: a headless Edge (Tests\Web-Cdp.ps1: its own temp profile, no window): it loads, its controls respond, Tab order, Enter and Space,
#     the focus ring, the 44 px targets, and the list of every control (the inventory)
# Runs on its own:  powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Stages-Tests.ps1   (or the same with pwsh). ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Stages page as a local web page (PowerShell $($PSVersionTable.PSVersion)):"

$wsRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-stages-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $wsTmp)
$wsNotes = New-Object Collections.ArrayList

# ---------- the frame (copied from Tests\Web-Shell-Tests.ps1) ----------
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
        if ($bb.Length) { $s.Write($bb, 0, $bb.Length) }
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
    if ($hd.ContainsKey('transfer-encoding') -and ($hd['transfer-encoding'] -join '') -match 'chunked') {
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
# Starts the server under this same PowerShell with its own temp settings, seen file, log and seats file. -Recs picks the recordings folder; -StandIn the job stand-in.
function Start-WsServer([string[]]$More = @(), [string]$Recs = $wsRecs, [switch]$StandIn, [switch]$NoTools) {      # always under -TestHooks: the seats file is a -Seam
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $wsTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $wsTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $wsTmp "log-$tag.log"; $seats = Join-Path $wsTmp "seats-$tag.json"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $record = Join-Path $wsTmp "standin-$tag.log"
    $seam = "SeatsFile=$seats"
    if ($StandIn) {
        $psi.EnvironmentVariables['CLIPSTUDIO_WEB_STAGES_RECORD'] = $record; $psi.EnvironmentVariables['CLIPSTUDIO_WEB_STAGES_STANDIN_SECONDS'] = '2'
        foreach ($one in 'Find-Highlights.ps1', 'Seat-Run.ps1') { $seam += ";StandIn=$one>Tests/Web-Stages-Standin.ps1" }
    }
    # -NoTools: a server that sends a Missing line, so the shell draws its tool line: Tests\Web-Menu-Fit-Tests.ps1's pretend Mac (the per-test seam Platform=mac, a PATH with no
    # ffmpeg, its own temp, cache, work and trash folders, the file-actions stand-in), so nothing of the app's own is touched and no window can open
    if ($NoTools) {
        $seam += ';Platform=mac'
        $d = Join-Path $wsTmp "notools-$tag"; foreach ($sub in 'temp', 'home', 'cache', 'jobs', 'work', 'feedback', 'trash') { [void](New-Item -ItemType Directory -Force (Join-Path $d $sub)) }
        $sys = [string]$env:SystemRoot; if (-not $sys) { $sys = 'C:\Windows' }
        $ev = $psi.EnvironmentVariables
        foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_PLATFORM', 'CLIP_PLATFORM_TEST', 'ANTHROPIC_API_KEY', 'CLIP_SEATS_FILE') { if ($ev.ContainsKey($k)) { $ev.Remove($k) } }
        $ev['PATH'] = "$sys\System32;$sys;$sys\System32\WindowsPowerShell\v1.0"
        $ev['TEMP'] = Join-Path $d 'temp'; $ev['TMP'] = Join-Path $d 'temp'; $ev['TMPDIR'] = Join-Path $d 'temp'; $ev['HOME'] = Join-Path $d 'home'
        $ev['CLIP_CACHE_DIR'] = Join-Path $d 'cache'; $ev['CLIP_JOBS_DIR'] = Join-Path $d 'jobs'; $ev['CLIP_WORK_DIR'] = Join-Path $d 'work'; $ev['CLIP_FEEDBACK_DIR'] = Join-Path $d 'feedback'
        $ev['CLIP_TRASH_DIR'] = Join-Path $d 'trash'; $ev['CLIP_FILEOPS_STUB'] = Join-Path $d 'fileops.log'; $ev['CLIP_CLAUDE_EXE'] = Join-Path $d 'no-claude-here.exe'
    }
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wsServer, '-PrintUrl', '-Recordings', $Recs, '-Instance', "test-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log, '-TestHooks', '-Seam', $seam) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Settings = $set; Seen = $seen; Log = $log; Seats = $seats; Recs = $Recs; Record = $record }
}
function Stop-WsServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
# what the stand-in recorded: its n-th line (the script it stood for and the arguments it was given), waited for
function Get-StStandin($s, [int]$N, [int]$Seconds = 30) {
    $until = (Get-Date).AddSeconds($Seconds)
    do { $l = @(); if (Test-Path -LiteralPath $s.Record) { $l = @(Get-Content -LiteralPath $s.Record -Encoding UTF8 | Where-Object { $_ }) }; if ($l.Count -ge $N) { return ($l[$N - 1] | ConvertFrom-Json) }; Start-Sleep -Milliseconds 200 } while ((Get-Date) -lt $until)
    throw "the stand-in recorded $($l.Count) call(s), not $N"
}
function Test-WsSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-WsSession($s) {
    $r = Invoke-WsRaw $s.Port ('/?t=' + $s.Token)
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-WsPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}, [string[]]$Drop = @()) {
    $h = [ordered]@{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    foreach ($k in $Drop) { $h.Remove($k) }
    $ht = @{}; foreach ($k in $h.Keys) { $ht[$k] = $h[$k] }
    return (Invoke-WsRaw $s.Port $Path $ht 'POST' '' $Json)
}
function Get-WsJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function ConvertTo-WsBody($o) { return (ConvertTo-Json -Compress -Depth 5 $o) }
function Read-WsMeta([string]$MetaFile, [string]$Clip) { return (@(Get-Content -LiteralPath $MetaFile -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ } | Where-Object { [string]$_.clip -ceq $Clip } | Select-Object -First 1) }
function Wait-WsJob($s, [string]$Id, [int]$Seconds = 40) { $until = (Get-Date).AddSeconds($Seconds); do { Start-Sleep -Milliseconds 300; $v = Get-WsJson $s "/api/jobs/status?id=$Id" } while ($v.State -eq 'running' -and (Get-Date) -lt $until); return $v }
function Get-WsFiles([string]$Dir, [string[]]$Ext) { return @(Get-ChildItem -LiteralPath $Dir -Recurse -File | Where-Object { $Ext -contains $_.Extension.ToLower() }) }

# ---------- the files ----------
$stFiles = @('Routes\stages.ps1', 'Stages-Model.ps1', 'Desks-Model.ps1', 'Web\pages\stages\page.js', 'Web\pages\stages\page.css', 'Tests\Web-Stages-Tests.ps1', 'Tests\Web-Stages-Standin.ps1')
Check 'the page''s files are there, ASCII only; the page never builds HTML from text; every style is scoped under #page-stages and names no colour of its own' {
    foreach ($f in $stFiles) { $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }; foreach ($x in [IO.File]::ReadAllBytes($p)) { if ($x -gt 127) { throw "$f has a byte over 127" } } }
    $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\stages\page.js'))
    foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(', 'localStorage') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
    # a control byte in the page is a mistake: until 11-29 two backspaces stood where '\b' was meant in the Hook cut pattern, so 'Opening cut' was never shown
    foreach ($f in 'Web\pages\stages\page.js', 'Web\pages\stages\page.css') { $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; foreach ($x in [IO.File]::ReadAllBytes($p)) { if ($x -lt 9 -or ($x -gt 13 -and $x -lt 32)) { throw "$f holds a control byte ($x)" } } }
    # no no-break space is written into the page (it comes back from the headless probe as a broken character): words are kept together by the stylesheet (.keep)
    if ($js -match '\\u00[aA]0|\\xa0|&nbsp;') { throw "page.js writes a no-break space: $($Matches[0])" }
    foreach ($l in ([IO.File]::ReadAllText((Join-Path $root 'Web\pages\stages\page.css')) -split "`n")) {
        $t = $l.Trim(); if (-not $t -or $t.StartsWith('/*') -or $t.StartsWith('}') -or -not $t.Contains('{')) { continue }
        if (-not $t.StartsWith('#page-stages')) { throw "a rule not under #page-stages: $t" }
        if ($t -match '\{[^}]*(#[0-9a-fA-F]{3,6}\b|rgba?\()') { throw "a colour typed into page.css: $t" }
    }
}
Check 'the route file and the page''s model (Stages-Model.ps1, Desks-Model.ps1) make no Windows-only call and have no generic "run this"; the WPF logic the route used to copy lives in the model files (each marked FROM <file>:<lines>), none is left in the route' {
    foreach ($f in 'Routes\stages.ps1', 'Stages-Model.ps1', 'Desks-Model.ps1') {
        $p = $root; foreach ($seg in $f.Split('')) { $p = Join-Path $p $seg }; $x = [IO.File]::ReadAllText($p)
        foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'iex ', 'ScriptBlock]::Create', 'Add-Type', 'explorer', '$env:APPDATA', '$env:LOCALAPPDATA', '$env:WINDIR') { if ($x.Contains($bad)) { throw "$f uses $bad" } }
    }
    $rt = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'Routes') 'stages.ps1'))
    if ($rt.Contains('COPIED FROM')) { throw 'a copied block is still in the route' }
    foreach ($bad in 'StSwap', 'function ConvertTo-StWords', 'Get-StReadyToWatch', 'Get-StReadyToPost') { if ($rt.Contains($bad)) { throw "the route still has $bad" } }
    $n = 0; foreach ($f in 'Stages-Model.ps1', 'Desks-Model.ps1') { $n += ([regex]::Matches([IO.File]::ReadAllText((Join-Path $root $f)), 'FROM (Clip-Stages|Seat-Desk)\.ps1:\d')).Count }
    if ($n -lt 30) { throw "fewer than 30 moved blocks marked in the model files ($n)" }
}

if (-not (Test-Path -LiteralPath $wsRecs)) { Skip "the Stages page's live checks (the test recordings folder $wsRecs is not on this machine)" }
else {
    # ---------- the engine, here, on the same recordings: the reference every GET is held to ----------
    $wsWasRecs = $env:CLIPSTUDIO_RECORDINGS; $wsWasSeats = $env:CLIP_SEATS_FILE
    $env:CLIPSTUDIO_RECORDINGS = $wsRecs
    $refSeats = Join-Path $wsTmp 'seats-reference.json'; $env:CLIP_SEATS_FILE = $refSeats
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Stages.ps1')
    $script:SettingsFile = Join-Path $wsTmp 'settings-reference.json'; [IO.File]::WriteAllText($script:SettingsFile, '{}')
    $refDir = @(Get-ChildItem -LiteralPath (Get-HighlightsRoot) -Directory | Where-Object { $_.Name -ne 'Posted' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'clips.json')) } | Sort-Object Name -Descending)[0].FullName
    $refName = Split-Path $refDir -Leaf; $refQ = [Uri]::EscapeDataString($refName)
    $ref = Get-RecordingStages $refDir
    function Get-RefName($c) { if ($c.Title) { return [string]$c.Title }; $song = ''; if ($c.Song -and [string]$c.Song.title) { $song = ([string]$c.Song.title).Trim() }; $at = [string]$c.At; if ($at -match '^0*(\d+):(\d\d):(\d\d)$') { $at = $(if ([int]$Matches[1]) { "$([int]$Matches[1]):$($Matches[2]):$($Matches[3])" } else { "$([int]$Matches[2]):$($Matches[3])" }) }; if ($song -and $at) { return "$song, at $at" }; return $song }

    $ws = $null
    try {
        $ws = Start-WsServer
        # the server's seats file and settings are its own temp files; the reference reads the same (both empty: the app's defaults)
        $j = Get-WsJson $ws '/api/stages'
        Check "GET /api/stages: the newest recording ($refName), its title, its count of recordings, and its clips, waiting and held-back moments in the engine's order" {
            Test-WsSame $j.Empty $false 'Empty'; Test-WsSame $j.Rec.Name $refName 'Rec.Name'; Test-WsSame $j.Count 1 'Count'
            Test-WsSame $j.Rec.Title ($ref.When.ToString('dddd d MMMM, ', [Globalization.CultureInfo]::InvariantCulture) + $ref.When.ToString('h:mm tt', [Globalization.CultureInfo]::InvariantCulture).ToLower()) 'Title'
            Test-WsSame $j.Rec.Folder $refDir 'Folder'
            $want = @(@($ref.Waiting | ForEach-Object { "wait:$($_.Rank)" }) + @($ref.Clips | ForEach-Object { [string]$_.Clip }) + @($ref.Held | ForEach-Object { "held:$([string]$_.at)" }))
            Test-WsSame (@($j.Rows | ForEach-Object { $_.Key }) -join '|') ($want -join '|') 'row keys'
            Test-WsSame $j.ClipsHead "$(Get-StagePlural $ref.Clips.Count 'clip')$(if (@($ref.Held).Count) { ", $(@($ref.Held).Count) held back" })" 'ClipsHead'
        }
        Check 'each clip row: its name (the headline, else the song and the time: ruling 7), "N of M checks passed" from Get-ClipChecksSummary, its still is its newest finished file, its stage lines' {
            foreach ($c in $ref.Clips) {
                $row = @($j.Rows | Where-Object { $_.Key -ceq [string]$c.Clip })[0]
                Test-WsSame $row.Name (Get-RefName $c) "name of $($c.Clip)"; Test-WsSame $row.NoHeadline (-not $c.Title) 'NoHeadline'
                $s = Get-ClipChecksSummary $c; Test-WsSame $row.Checks $(if ($s.Total) { "$($s.Pass) of $($s.Total) checks passed" } else { 'Not checked yet' }) "checks of $($c.Clip)"
                $f = $c.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1; Test-WsSame $row.Still ($f.FullName.Substring($wsRecs.TrimEnd('\').Length + 1) -replace '\\', '/') 'Still'
                $ids = @('story', 'cut', 'look', 'sound', 'check', 'post'); Test-WsSame @($row.Detail.Stages).Count $ids.Count 'stage lines'
                for ($i = 0; $i -lt $ids.Count; $i++) { $st = [string]$c.Stages.($ids[$i]).state; Test-WsSame @($row.Detail.Stages)[$i].State $(if ($ids[$i] -eq 'post' -and $st -eq 'needs you') { 'ready' } else { $st }) "state $($ids[$i])" }
                Test-WsSame $row.Where ([string]$c.Now.Head).Replace('Ready for you, at Post', 'Ready to watch, at Post') 'Where (Get-CrewNow)'
            }
        }
        Check 'E2: every row carries a Stage that is one of the seven keys (a clip: post when its Post is done or needs you, else the engine''s stage; a waiting or held-back moment: story) and NeedsYou; the answer carries seven Stations in order, whose Counts add up to the clips not saved to post and the waiting moments not held back' {
            $keys = @(Get-StageList | ForEach-Object { [string]$_.id })
            foreach ($row in @($j.Rows)) {
                if ($keys -notcontains [string]$row.Stage) { throw "row $($row.Key) stands at '$($row.Stage)'" }
                if ($null -eq $row.NeedsYou -or $row.NeedsYou -isnot [bool]) { throw "row $($row.Key) has no NeedsYou" }
                if ($row.Kind -ne 'clip') { Test-WsSame $row.Stage 'story' "Stage of $($row.Key)" }
                if ($row.Kind -eq 'held') { Test-WsSame $row.NeedsYou $false "NeedsYou of $($row.Key)" }
            }
            foreach ($c in $ref.Clips) {
                $row = @($j.Rows | Where-Object { $_.Key -ceq [string]$c.Clip })[0]
                Test-WsSame $row.Stage $(if ([string]$c.Stages.post.state -in 'done', 'needs you') { 'post' } else { [string]$c.Stage }) "Stage of $($c.Clip)"
                Test-WsSame $row.NeedsYou $(if ($c.Now) { [string]$c.Now.Kind -in 'bad', 'wait' } else { [string]$c.Stages.([string]$c.Stage).state -eq 'needs you' -and [string]$c.Stage -ne 'post' }) "NeedsYou of $($c.Clip)"
            }
            foreach ($w in @($ref.Waiting)) { $row = @($j.Rows | Where-Object { $_.Key -ceq "wait:$($w.Rank)" })[0]; Test-WsSame $row.NeedsYou (-not $w.HeldByYou) "NeedsYou of wait:$($w.Rank)" }
            Test-WsSame @($j.Stations).Count 7 'seven stations'
            Test-WsSame (@($j.Stations | ForEach-Object { $_.Key }) -join ',') ($keys -join ',') 'their order'
            $sum = 0; foreach ($s in @($j.Stations)) {
                $sum += [int]$s.Count
                if ([int]$s.Needs -gt [int]$s.Count) { throw "$($s.Key): Needs $($s.Needs) over Count $($s.Count)" }
                $look = $(if ($s.Key -eq 'understand') { $(if ([string]$ref.Rail.understand.state -notin 'done', 'not used') { 'lit' } else { 'dark' }) } elseif ([int]$s.Needs -or $s.Gold) { 'red' } elseif ([int]$s.Count) { 'lit' } else { 'dark' })
                Test-WsSame $s.Look $look "Look of $($s.Key)"
                Test-WsSame $s.Number $(if ($look -eq 'red' -and [int]$s.Needs) { $s.Needs } elseif ($look -eq 'lit' -and $s.Key -ne 'understand') { $s.Count } else { $null }) "Number of $($s.Key)"
                if ($s.Gold -isnot [bool]) { throw "$($s.Key) has no Gold" }
            }
            # E2b: the floor points where the gold button points: at most one station is Gold, and exactly one when the gold action hands on (rest, handon)
            $golds = @($j.Stations | Where-Object { $_.Gold }).Count
            if ($golds -gt 1) { throw "$golds stations are Gold" }
            if ([string]$j.Main.Do -in 'rest', 'handon') { Test-WsSame $golds 1 "Gold stations for Do $($j.Main.Do)" } else { Test-WsSame $golds 0 "Gold stations for Do $($j.Main.Do)" }
            # 0c (12-01): a clip that needs him counts at its desk even when saved to post; a saved clip that does not need him counts nowhere
            $clipsIn = @($ref.Clips | Where-Object { $c = $_; $rw = @($j.Rows | Where-Object { $_.Key -ceq [string]$c.Clip })[0]; [string]$c.Stages.post.state -ne 'done' -or $rw.NeedsYou }).Count; $waitIn = @($ref.Waiting | Where-Object { -not $_.HeldByYou }).Count
            Test-WsSame $sum ($clipsIn + $waitIn) 'the Counts add up'
            Test-WsSame ((@($j.Stations) | ForEach-Object { [int]$_.Needs } | Measure-Object -Sum).Sum) @($j.Rows | Where-Object { $_.Kind -in 'clip', 'wait' -and $_.NeedsYou }).Count '0c: the stations'' Needs = the clip rows and waiting moments that need him'
            foreach ($s in @($j.Stations)) { Test-WsSame $s.Count @($j.Rows | Where-Object { $_.Counted -and $_.Stage -eq $s.Key }).Count "Count of $($s.Key) = its rows counted (row.Counted)" }
            [void]$wsNotes.Add("E2 stations on $refName : $((@($j.Stations | ForEach-Object { "$($_.Key) $($_.Count)/$($_.Needs) $($_.Look)" })) -join ', ')")
        }
        Check 'the rail: seven jobs in Get-StageList''s order, each state, head and sub the engine''s (Check''s "nobody has listened" is "measured only": ruling 14), each seat''s name from Seats.ps1' {
            $sl = @(Get-StageList); Test-WsSame @($j.Rail).Count 7 'seven'
            for ($i = 0; $i -lt 7; $i++) {
                $a = @($j.Rail)[$i]; $id = [string]$sl[$i].id; $r = $ref.Rail.$id
                Test-WsSame $a.Id $id 'Id'; Test-WsSame $a.Number $sl[$i].number 'Number'; Test-WsSame $a.SeatName (Get-CrewSeatName (Get-CrewSeatOfStage $id)) 'SeatName'
                Test-WsSame $a.State $(if ($id -eq 'post' -and $r.state -eq 'needs you') { 'ready' } else { $r.state }) "state $id"
                if ($id -ne 'post') { Test-WsSame $a.Head ([string]$r.head) "head $id"; Test-WsSame $a.Sub ([string]$r.sub).Replace('nobody has listened', 'measured only') "sub $id" }
            }
        }
        $rwRef = @($ref.Clips | Where-Object { [string]$_.Stages.post.state -eq 'needs you' -and [string]$_.Stages.look.state -ne 'needs you' })
        $rpRef = 0; $pf = @(Get-PostedClips); if ($pf.Count) { $map = Read-PostedMap (Get-PostedFolder); foreach ($f in $pf) { $e = $map[$f.Name]; if ($e -and ([string]$e.dir).TrimEnd('\') -ieq $refDir.TrimEnd('\')) { $rpRef++ } } }
        Check "ready to post comes from Get-PostedClips alone ($rpRef for this recording; the menu's Posted count is the same function), ready to watch is passed Check with Look not needing you ($($rwRef.Count)): ruling 15" {
            Test-WsSame $j.ReadyToPost $rpRef 'ReadyToPost'; Test-WsSame $j.ReadyToWatch $rwRef.Count 'ReadyToWatch'
            $sh = Get-WsJson $ws '/api/shell'; Test-WsSame $sh.Posted (@(Get-PostedClips).Count) 'the shell''s Posted (Get-PostedClips)'
            $post = @($j.Rail | Where-Object { $_.Id -eq 'post' })[0]; if ($post.Sub -notmatch "\b$rpRef ready to post") { throw "the Post rail says '$($post.Sub)'" }
            if (($j | ConvertTo-Json -Depth 12) -match 'ready for you|clips are ready to post|You post, not the app') { throw 'a "ready" word the audit removed is on the page' }
        }
        Check 'Needs you: one item per stopped clip with ONE button, "Open clip", to that clip (ruling 3), the ready item only for clips ready to watch; the count and the count of what needs acting on' {
            $stopped = @($ref.Needs | Where-Object { $_.Kind -eq 'stopped' })
            $items = @($j.Needs.Items | Where-Object { $_.Kind -eq 'stopped' }); Test-WsSame $items.Count $stopped.Count 'stopped items'
            for ($i = 0; $i -lt $stopped.Count; $i++) { Test-WsSame $items[$i].Button.Text 'Open clip' 'button'; Test-WsSame $items[$i].Button.Do 'clip' 'Do'; Test-WsSame $items[$i].Button.Clip $stopped[$i].Clip 'its clip'; if ($items[$i].Button.PSObject.Properties['Text2']) { throw 'two buttons' } }
            Test-WsSame @($j.Needs.Items | Where-Object { $_.Kind -eq 'ready' }).Count $(if ($rwRef.Count) { 1 } else { 0 }) 'ready item'
            Test-WsSame $j.Needs.Count @($j.Needs.Items).Count 'Count'; Test-WsSame $j.Needs.Act @($j.Needs.Items | Where-Object { $_.Kind -ne 'ready' }).Count 'Act'
            if ($stopped.Count) { Test-WsSame $j.Main.Text 'See what needs you' 'the main button'; Test-WsSame $j.Main.Clip $stopped[0].Clip 'the main button''s clip' }
        }
        Check 'the first desk shown is the stage that needs you (as today: Clip-Stages.ps1:931), with its seat''s name, its job, who works it and what it says, from Seats.ps1' {
            $want = 'story'; foreach ($id in 'check', 'sound', 'look') { if ($want -eq 'story' -and [string]$ref.Rail.$id.state -eq 'needs you') { $want = $id } }
            Test-WsSame $j.Stage $want 'Stage'; Test-WsSame $j.Desk.Stage $want 'Desk.Stage'
            $seat = Get-CrewSeatOfStage $want; $s = Get-CrewSeat $seat
            Test-WsSame $j.Desk.Title $s.name 'Title'; Test-WsSame $j.Desk.Who.Value $s.who 'Who'; Test-WsSame (@($j.Desk.Who.May) -join ',') (@($s.may) -join ',') 'May'
            Test-WsSame $j.Desk.Scope "Job $($s.number) of 7, $(Get-StageTitle $want): $($s.job)" 'Scope'
            Test-WsSame $j.Desk.How.Brief ([string]$s.brief) 'the plan'; Test-WsSame @($j.Desk.How.Rules).Count @($s.rules).Count 'rules'
        }
        $c1 = $ref.Clips[0]; $c1q = [Uri]::EscapeDataString([string]$c1.Clip)
        Check 'every desk answers: Story (one card per clip and per held-back moment), Cut (the cut list of the chosen clip: its pieces and cuts), Check (one item per checked clip, its counts), Understand (the songs), Sound and Post (one line per clip)' {
            $d = (Get-WsJson $ws "/api/stages?stage=story").Desk
            Test-WsSame @($d.Body | Where-Object { $_.T -eq 'card' }).Count ($ref.Clips.Count + @($ref.Waiting).Count + @($ref.Held).Count) 'story cards'
            $d = (Get-WsJson $ws "/api/stages?stage=cut&desk=$c1q").Desk; Test-WsSame $d.Clip $c1.Clip 'the desk''s clip'
            $mo = $c1.Meta.moment; if ($mo) { Test-WsSame @($d.Body | Where-Object { $_.T -eq 'cutrow' }).Count (@(Get-StageList2 $mo.pieces).Count + @(Get-StageList2 $mo.cuts).Count) 'cut rows' }
            $d = (Get-WsJson $ws "/api/stages?stage=check").Desk; $ck = @($d.Body | Where-Object { $_.T -eq 'check' })
            Test-WsSame $ck.Count @($ref.Clips | Where-Object { $c = $_; @(@($c.Made) + @(Get-StageLayouts $c.Meta) | Where-Object { $c.Meta."check_$_" }).Count }).Count 'checked clips'
            foreach ($x in $ck) { $c = @($ref.Clips | Where-Object { "check|$($_.Clip)" -ceq $x.Key })[0]; $s = Get-ClipChecksSummary $c; if (@($x.Chips)[-1] -ne "$($s.Pass) of $($s.Total) passed") { throw "chips of $($c.Clip): $(@($x.Chips) -join ', ')" } }
            $d = (Get-WsJson $ws "/api/stages?stage=understand").Desk; if ($ref.Understood) { Test-WsSame @($d.Body | Where-Object { $_.T -eq 'card' }).Count @($ref.Understood.Songs).Count 'songs' }
            foreach ($id in 'sound', 'post') { $d = (Get-WsJson $ws "/api/stages?stage=$id").Desk; Test-WsSame @($d.Body | Where-Object { $_.T -eq 'block' }).Count $ref.Clips.Count "$id lines"; Test-WsSame @($d.Body | Where-Object { $_.T -eq 'block' })[0].State $(if ($id -eq 'post' -and $c1.Stages.post.state -eq 'needs you') { 'ready' } else { [string]$c1.Stages.$id.state }) "$id state" }
        }
        Check 'GET /api/stages/clip: one clip''s history (each line of its record, oldest first), where it is now per stage, its rounds (Get-CrewRounds), who decided what, the send-back card' {
            $c = Get-WsJson $ws "/api/stages/clip?rec=$refQ&clip=$c1q"
            Test-WsSame $c.Clip $c1.Clip 'Clip'; Test-WsSame $c.Name (Get-RefName $c1) 'Name'
            Test-WsSame @($c.Timeline).Count @($c1.History).Count 'history lines'
            for ($i = 0; $i -lt @($c1.History).Count; $i++) { Test-WsSame @($c.Timeline)[$i].Stage ([string]@($c1.History)[$i].stage) "line $i stage" }
            Test-WsSame @($c.Now).Count 7 'stages now'; Test-WsSame @($c.Mini | Where-Object { $_.Now }).Count 1 'one stage now'; Test-WsSame @($c.Mini | Where-Object { $_.Now })[0].Id $c1.Stage 'the stage it is at'
            $rd = Get-CrewRounds $c1.Meta; Test-WsSame $c.Rounds.Limit $rd.Limit 'Limit'; Test-WsSame $c.Rounds.ByApp $rd.ByApp 'ByApp'
            foreach ($g in $c.Legend) { $w = @{ 'Measured' = 'measured'; 'The rules' = 'the rules'; 'The AI' = 'the AI'; 'You' = 'you' }[$g.Who]; Test-WsSame $g.N @($c1.History | Where-Object { [string]$_.who -eq $w }).Count "legend $($g.Who)" }
            Test-WsSame (@($c.Send.Seats | ForEach-Object { $_.Id }) -join ',') 'story,editor,designer,sound,gate' 'send-back seats'
            Test-WsSame $c.Send.Pass ([bool](@($c1.Made | Where-Object { -not (Get-ClipPostGate $c1.Meta $_).Ok }).Count -and [string]$c1.Stages.story.state -ne 'held')) 'Pass it anyway offered'
        }
        Check 'no middle dot, no slogan ("Nobody has listened", "Nobody judged it", "You post, not the app") and no "quiet point" in anything the two GETs send (rulings 6, 14, 16)' {
            $all = (Invoke-WsRaw $ws.Port '/api/stages' @{ 'X-Clip-Token' = $ws.Token }).Text + (Invoke-WsRaw $ws.Port "/api/stages/clip?rec=$refQ&clip=$c1q" @{ 'X-Clip-Token' = $ws.Token }).Text
            foreach ($s in 'cut', 'check', 'story', 'understand', 'sound', 'post') { $all += (Invoke-WsRaw $ws.Port "/api/stages?stage=$s" @{ 'X-Clip-Token' = $ws.Token }).Text }
            if ($all.Contains([string][char]0xB7) -or $all.Contains('\u00b7')) { throw 'a middle dot' }
            foreach ($bad in 'Nobody has listened', 'Nobody judged it', 'You post, not the app', 'quiet point', 'no headline yet)') { if ($all -match [regex]::Escape($bad)) { throw "says '$bad'" } }
        }
        Check 'a recording or clip not on the engine''s own list is 404, a path in its place too; the signature answers' {
            foreach ($p in '/api/stages?rec=nope', '/api/stages?rec=..%2F..%2FWindows', ('/api/stages?rec=' + [Uri]::EscapeDataString($refDir)), "/api/stages/clip?rec=$refQ&clip=nope", "/api/stages/clip?rec=$refQ&clip=..%2Fclips.json", '/api/stages/clip') { $r = Invoke-WsRaw $ws.Port $p @{ 'X-Clip-Token' = $ws.Token }; if ($r.Status -ne 404) { throw "$p answered $($r.Status)" } }
            $s = Get-WsJson $ws "/api/stages/sig?rec=$refQ"; Test-WsSame $s.Count 1 'Count'; if (-not $s.Sig.Contains('clips.json=')) { throw "Sig '$($s.Sig)'" }
            $r = Invoke-WsRaw $ws.Port '/api/stages'; if ($r.Status -ne 403) { throw "no token answered $($r.Status)" }
        }
    } finally { Stop-WsServer $ws }

    # ---------- writing: a scratch copy of the recording's notes ----------
    $scr = Join-Path $wsTmp 'recs'; $scrDir = Join-Path (Join-Path $scr 'Highlights') $refName
    [void](New-Item -ItemType Directory -Force (Join-Path $scrDir 'Formatted'))
    foreach ($f in @(Get-ChildItem -LiteralPath $refDir -File | Where-Object { $_.Extension -in '.json', '.txt' })) { Copy-Item -LiteralPath $f.FullName -Destination $scrDir }
    foreach ($f in @(Get-ChildItem -LiteralPath $refDir -File -Filter '*.mp4')) { [IO.File]::WriteAllBytes((Join-Path $scrDir $f.Name), [byte[]]@()) }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $refDir 'Formatted') -File -Filter '*.mp4')) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $scrDir 'Formatted') }      # the finished clips are copied whole (the page's stills and the shell's counts read them)
    foreach ($f in @(Get-ChildItem -LiteralPath $wsRecs -File | Where-Object { $_.Extension -in '.mkv', '.mp4', '.mov' })) { [IO.File]::WriteAllBytes((Join-Path $scr $f.Name), [byte[]]@()) }      # an empty stand-in: the jobs check the recording is there, nothing reads it
    $mf = Join-Path $scrDir 'clips.json'
    # one clip's check is made to have failed, in the copy only, so "pass it anyway" has something to pass
    $raw = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json; $entries = @($raw | ForEach-Object { $_ })
    $failClip = [string]$entries[-1].clip; $lay = @($entries[-1].PSObject.Properties | Where-Object { $_.Name -like 'check_*' } | ForEach-Object { $_.Name })[0]
    $entries[-1].$lay.result = 'failed'; (@($entries[-1].$lay.checks))[0].result = 'fail'
    [IO.File]::WriteAllText($mf, (ConvertTo-Json -InputObject @($entries) -Depth 30), (New-Object Text.UTF8Encoding($false)))
    $freshBefore = @(Get-ChildItem -LiteralPath $wsRecs -Recurse -File | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n"
    $c1n = [string]$c1.Clip; $c2n = [string]$ref.Clips[1].Clip

    $wv = $null
    try {
        $wv = Start-WsServer -Recs $scr -StandIn
        $sess = Get-WsSession $wv
        function Post($p, $o) { return (Invoke-WsPost $wv $sess $p (ConvertTo-WsBody $o)) }
        function Get-Data($r) { return (($r.Text | ConvertFrom-Json).data) }
        $log = { Get-Content -LiteralPath $wv.Log -Raw }
        Check 'hold it back and keep it again (story-choice): Set-ClipStoryChoice writes storyChoice and a history line as you into clips.json, and its log line; a bad choice is 400, a clip not on the list 404' {
            $r = Post '/api/stages/story-choice' @{ rec = $refName; clip = $c1n; choice = 'held' }; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $m = Read-WsMeta $mf $c1n; Test-WsSame $m.storyChoice.choice 'held' 'storyChoice'; Test-WsSame $m.storyChoice.by 'you' 'by'
            if (@($m.history | Where-Object { [string]$_.who -eq 'you' -and [string]$_.what -eq 'Held this clip back.' }).Count -ne 1) { throw 'no history line' }
            if ((& $log) -notmatch [regex]::Escape("stages.story-choice : $c1n`: held back at Story by you")) { throw 'not in the log' }
            $j2 = Get-WsJson $wv '/api/stages?stage=story'; if (@($j2.Desk.Body | Where-Object { $_.T -eq 'card' -and $_.Num -eq 1 })[0].Actions.Text -notcontains 'Keep it again') { throw 'the desk does not offer Keep it again' }
            $r = Post '/api/stages/story-choice' @{ rec = $refName; clip = $c1n; choice = 'kept' }; Test-WsSame (Read-WsMeta $mf $c1n).storyChoice.choice 'kept' 'kept again'
            $r = Post '/api/stages/story-choice' @{ rec = $refName; clip = $c1n; choice = 'maybe' }; if ($r.Status -ne 400) { throw "a bad choice answered $($r.Status)" }
            $r = Post '/api/stages/story-choice' @{ rec = $refName; clip = 'nope'; choice = 'held' }; if ($r.Status -ne 404) { throw "a clip not on the list answered $($r.Status)" }
            $r = Post '/api/stages/story-choice' @{ rec = '../x'; clip = $c1n; choice = 'held' }; if ($r.Status -ne 404) { throw "a path for a recording answered $($r.Status)" }
        }
        Check 'save the headline (headline): Set-CrewHeadline writes the title as yours and keeps the old one beside it; too long or not text is 400 and nothing changes' {
            $r = Post '/api/stages/headline' @{ rec = $refName; clip = $c1n; text = 'He did not see that coming' }; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $d = Get-Data $r; if (-not $d.Ok) { throw "refused: $($d.Said)" }
            $m = Read-WsMeta $mf $c1n; Test-WsSame $m.title 'He did not see that coming' 'title'; Test-WsSame $m.titleBy 'you' 'titleBy'
            if ((& $log) -notmatch [regex]::Escape("stages.headline : $c1n`: headline by you")) { throw 'not in the log' }
            $r = Post '/api/stages/headline' @{ rec = $refName; clip = $c1n; text = ('x' * 61) }; if ($r.Status -ne 400) { throw "61 letters answered $($r.Status)" }
            $r = Post '/api/stages/headline' @{ rec = $refName; clip = $c1n; text = 5 }; if ($r.Status -ne 400) { throw "a number answered $($r.Status)" }
            Test-WsSame (Read-WsMeta $mf $c1n).title 'He did not see that coming' 'title unchanged'
            $row = @((Get-WsJson $wv '/api/stages').Rows | Where-Object { $_.Key -ceq $c1n })[0]; Test-WsSame $row.Name 'He did not see that coming' 'the row now shows the headline'
        }
        Check 'up and down (move): Move-CrewRank writes the order into clips.json "rank" and the list follows it; anything but -1 or 1 is 400' {
            $r = Post '/api/stages/move' @{ rec = $refName; clip = $c2n; by = -1 }; if ($r.Status -ne 200 -or -not (Get-Data $r).Ok) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame (Read-WsMeta $mf $c2n).rank 1 'rank of the moved clip'; Test-WsSame (Read-WsMeta $mf $c1n).rank 2 'rank of the other'
            $rows = @((Get-WsJson $wv '/api/stages').Rows | Where-Object { $_.Kind -eq 'clip' }); Test-WsSame $rows[0].Key $c2n 'the list''s first clip'
            $r = Post '/api/stages/move' @{ rec = $refName; clip = $c2n; by = 3 }; if ($r.Status -ne 400) { throw "by 3 answered $($r.Status)" }
            $r = Post '/api/stages/move' @{ rec = $refName; clip = $c2n; by = -1 }; if ((Get-Data $r).Ok) { throw 'moved past the first' }
            [void](Post '/api/stages/move' @{ rec = $refName; clip = $c1n; by = -1 })
        }
        Check 'the cut (cut): Edit-CrewCut moves the end 1 s earlier in clips.json''s moment and marks it changed by you; times that do not read are said, not taken; an unknown change is 400' {
            $before = [double](Read-WsMeta $mf $c1n).moment.length
            $r = Post '/api/stages/cut' @{ rec = $refName; clip = $c1n; act = 'endEarlier' }; $d = Get-Data $r; if ($r.Status -ne 200 -or -not $d.Ok) { throw "answered $($r.Status): $($r.Text)" }
            $m = Read-WsMeta $mf $c1n; if ([Math]::Abs(([double]$m.moment.length) - ($before - 1)) -gt 0.25) { throw "length $before -> $($m.moment.length)" }; if (-not $m.seatDirty) { throw 'not marked changed by you' }
            $r = Post '/api/stages/cut' @{ rec = $refName; clip = $c1n; act = 'takeOut'; from = 'soon'; to = '4:12' }; if ($r.Status -ne 200 -or (Get-Data $r).Ok) { throw 'a time that does not read was taken' }
            $r = Post '/api/stages/cut' @{ rec = $refName; clip = $c1n; act = 'delete' }; if ($r.Status -ne 400) { throw "an unknown change answered $($r.Status)" }
            $r = Post '/api/stages/cut' @{ rec = $refName; clip = $c1n; act = 'putBack'; index = 0 }; if ($r.Status -ne 400) { throw "index 0 answered $($r.Status)" }
            $j3 = Get-WsJson $wv '/api/stages'; Test-WsSame $j3.Main.Do 'handon' 'the main button is Hand on once a clip is changed (as today)'
            Test-WsSame (@($j3.Stations | Where-Object { $_.Gold } | ForEach-Object { "$($_.Key) $($_.Look)" }) -join ',') 'cut red' 'E2b: the changed clip''s desk (cut) is the one Gold station, red'
            # 0c on the scratch recording: the stations' Needs = the rows that need him, and each Count = its rows counted
            Test-WsSame ((@($j3.Stations) | ForEach-Object { [int]$_.Needs } | Measure-Object -Sum).Sum) @($j3.Rows | Where-Object { $_.Kind -in 'clip', 'wait' -and $_.NeedsYou }).Count '0c on the scratch recording: the stations'' Needs'
            foreach ($s in @($j3.Stations)) { Test-WsSame $s.Count @($j3.Rows | Where-Object { $_.Counted -and $_.Stage -eq $s.Key }).Count "0c on the scratch recording: Count of $($s.Key)" }
        }
        Check 'who is on top (top): Set-CrewTop writes reactionTop into the server''s settings.json; anything but left or right is 400' {
            $r = Post '/api/stages/top' @{ rec = $refName; top = 'right' }; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame (Get-Content -LiteralPath $wv.Settings -Raw | ConvertFrom-Json).reactionTop 'right' 'reactionTop'
            $r = Post '/api/stages/top' @{ rec = $refName; top = 'middle' }; if ($r.Status -ne 400) { throw "middle answered $($r.Status)" }
            [void](Post '/api/stages/top' @{ rec = $refName; top = 'left' })
        }
        Check 'who works on it (seat-who), a rule added and deleted (rule-add, rule-remove), your note to the next job (keep-note): written to the server''s seats file and clips.json, each logged' {
            $r = Post '/api/stages/seat-who' @{ seat = 'designer'; who = 'you' }; if ($r.Status -ne 200) { throw "seat-who answered $($r.Status): $($r.Text)" }
            Test-WsSame (Get-Content -LiteralPath $wv.Seats -Raw | ConvertFrom-Json).seats.designer.who 'you' 'who'
            foreach ($bad in @(@{ seat = 'designer'; who = 'cat' }, @{ seat = 'nobody'; who = 'you' }, @{ seat = 'labeller'; who = 'you' })) { $r = Post '/api/stages/seat-who' $bad; if ($r.Status -ne 400) { throw "$(ConvertTo-WsBody $bad) answered $($r.Status)" } }
            $r = Post '/api/stages/rule-add' @{ seat = 'designer'; text = 'Never cover a face with words.' }; if ($r.Status -ne 200 -or -not (Get-Data $r).Ok) { throw "rule-add answered $($r.Status): $($r.Text)" }
            if (@((Get-Content -LiteralPath $wv.Seats -Raw | ConvertFrom-Json).seats.designer.rules) -notcontains 'Never cover a face with words.') { throw 'the rule is not in the seats file' }
            $r = Post '/api/stages/rule-remove' @{ seat = 'designer'; rule = 'A rule nobody wrote' }; if ($r.Status -ne 404) { throw "an unknown rule answered $($r.Status)" }
            $r = Post '/api/stages/rule-remove' @{ seat = 'designer'; rule = 'Never cover a face with words.' }; if ($r.Status -ne 200 -or -not (Get-Data $r).Ok) { throw "rule-remove answered $($r.Status)" }
            if (@((Get-Content -LiteralPath $wv.Seats -Raw | ConvertFrom-Json).seats.designer.rules) -contains 'Never cover a face with words.') { throw 'the rule is still there' }
            $r = Post '/api/stages/keep-note' @{ rec = $refName; clip = $c1n; seat = 'designer'; text = 'Keep the song card'; rule = $false }; if ($r.Status -ne 200 -or -not (Get-Data $r).Ok) { throw "keep-note answered $($r.Status): $($r.Text)" }
            Test-WsSame (Read-WsMeta $mf $c1n).seatNotes.designer.keep 'Keep the song card' 'seatNotes'
            $r = Post '/api/stages/keep-note' @{ rec = $refName; clip = $c1n; seat = 'designer'; text = 'x'; rule = 'yes' }; if ($r.Status -ne 400) { throw "rule 'yes' answered $($r.Status)" }
            $l = & $log; foreach ($w in 'stages.seat-who : seats: designer is now worked by you', 'stages.rule-add : a rule for the Designer by you', 'stages.rule-remove : a rule of the Designer deleted by you', 'stages.keep-note : ') { if ($l -notmatch [regex]::Escape($w)) { throw "not in the log: $w" } }
        }
        Check 'pass it anyway (pass-anyway): Set-ClipPostAnyway records your yes for the refused version (postAnyway_<layout>, as you); a clip with nothing refused changes nothing' {
            $r = Post '/api/stages/pass-anyway' @{ rec = $refName; clip = $failClip }; if ($r.Status -ne 200 -or -not (Get-Data $r).Ok) { throw "answered $($r.Status): $($r.Text)" }
            $m = Read-WsMeta $mf $failClip; $pa = $m.($lay -replace '^check_', 'postAnyway_'); if (-not $pa -or [string]$pa.by -ne 'you') { throw 'no yes of yours on record' }
            $r = Post '/api/stages/pass-anyway' @{ rec = $refName; clip = $c2n }; if ((Get-Data $r).Ok) { throw 'a clip with nothing refused was passed' }
        }
        Check 'open its folder (open-folder): the recording''s folder, or the clip''s newest finished file in it; under the tests nothing is opened (the answer says what would be), and on a machine without a folder window it says so in plain words; a recording or clip not on the list is 404' {
            $r = Post '/api/stages/open-folder' @{ rec = $refName }; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $d = Get-Data $r; Test-WsSame $d.Path $scrDir 'the folder'; Test-WsSame $d.Folder $true 'a folder'
            if ($d.Ok) { if ($d.Said -notmatch '^Would open ') { throw "said '$($d.Said)'" } } elseif ($d.Said -notmatch '^Not available on this machine: opening a folder window\. The folder is ') { throw "said '$($d.Said)'" }
            $r = Post '/api/stages/open-folder' @{ rec = $refName; clip = $c1n }; $d = Get-Data $r; if ($r.Status -ne 200) { throw "a clip answered $($r.Status): $($r.Text)" }
            $newest = @(Get-ChildItem -LiteralPath (Join-Path $scrDir 'Formatted') -File -Filter "$c1n *.mp4" | Sort-Object LastWriteTime -Descending)[0]
            Test-WsSame $d.Path $newest.FullName 'the clip''s newest finished file'; Test-WsSame $d.Folder $false 'a file'
            if ($d.Ok -and $d.Said -notmatch '^Would show ') { throw "said '$($d.Said)'" }
            $r = Post '/api/stages/open-folder' @{ rec = 'nope' }; if ($r.Status -ne 404) { throw "a recording not on the list answered $($r.Status)" }
            $r = Post '/api/stages/open-folder' @{ rec = $refName; clip = '..\clips.json' }; if ($r.Status -ne 404) { throw "a path for a clip answered $($r.Status)" }
            $wsNotes.Add("open-folder: Show-ClipFile is $(if (Get-Command Show-ClipFile -ErrorAction SilentlyContinue) { 'there (dry run checked)' } else { 'not in this engine yet (the plain-words answer checked)' })") | Out-Null
        }
        Check 'the calls of a run waiting after Story (wait-choice, wait-headline, wait-move, held-keep) are refused with 409 when no run is waiting, and bad input is 400' {
            foreach ($p in @(@('/api/stages/wait-choice', @{ rec = $refName; rank = 1; choice = 'held' }), @('/api/stages/wait-headline', @{ rec = $refName; rank = 1; text = 'x' }), @('/api/stages/wait-move', @{ rec = $refName; rank = 1; by = 1 }), @('/api/stages/held-keep', @{ rec = $refName; at = 222.0; keep = $true }))) {
                $r = Post $p[0] $p[1]; if ($r.Status -ne 409) { throw "$($p[0]) answered $($r.Status)" } }
            $r = Post '/api/stages/held-keep' @{ rec = $refName; at = 'soon'; keep = $true }; if ($r.Status -ne 400) { throw "a bad time answered $($r.Status)" }
        }
        Check 'every action is a guarded POST: refused without the anti-forgery token, without Origin, and as a GET (404 for a GET path posted, the action unknown to GET), and nothing changes' {
            $before = [IO.File]::ReadAllText($mf)
            foreach ($a in 'story-choice', 'wait-choice', 'held-keep', 'headline', 'wait-headline', 'move', 'wait-move', 'cut', 'top', 'seat-who', 'rule-add', 'rule-remove', 'keep-note', 'pass-anyway', 'open-folder', 'rest', 'keep-held', 'hand-on', 'send-back') {
                $b = ConvertTo-WsBody @{ rec = $refName; clip = $c1n; choice = 'held'; text = 'x'; by = 1; act = 'endEarlier'; top = 'right'; seat = 'designer'; who = 'ai'; rule = 'x'; at = 222.0; keep = $true; note = 'x' }
                $r = Invoke-WsPost $wv $sess "/api/stages/$a" $b -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "$a without the form token answered $($r.Status)" }
                $r = Invoke-WsPost $wv $sess "/api/stages/$a" $b -Drop @('Origin'); if ($r.Status -ne 403) { throw "$a without Origin answered $($r.Status)" }
                $r = Invoke-WsRaw $wv.Port "/api/stages/$a" @{ 'X-Clip-Token' = $wv.Token }; if ($r.Status -eq 200) { throw "$a answered a GET" }
            }
            Test-WsSame ([IO.File]::ReadAllText($mf)) $before 'clips.json'
            $r = Invoke-WsPost $wv $sess '/api/stages/headline' ('{"rec":"' + $refName + '","clip":"' + $c1n + '","text":"' + ('y' * 3000) + '"}'); if ($r.Status -ne 413) { throw "a long body answered $($r.Status)" }
        }
        Check 'send it back (send-back), a long job: started by a guarded POST, the stand-in is given Seat-Run.ps1''s own arguments (the note in a file), watched, the same clip refused while it runs (409), cancelled; started again it ends done with its result' {
            $r = Post '/api/stages/send-back' @{ rec = $refName; clip = $c1n; seat = 'editor'; note = 'end earlier'; rule = $true }; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $id = (Get-Data $r).JobId; $v = Get-WsJson $wv "/api/jobs/status?id=$id"; Test-WsSame $v.State 'running' 'State'
            $c = Get-StStandin $wv 1; Test-WsSame $c.for 'Seat-Run.ps1' 'the script stood in for'; $a = @($c.args)
            Test-WsSame ($a[0..7] -join '|') (@('-SendBack', '-MetaFile', $mf, '-Clip', $c1n, '-Seat', 'editor', '-NoteFile') -join '|') 'the first arguments'
            if ($a[8] -notmatch '\.txt$' -or $a[9] -cne '-ResultFile' -or $a[10] -notmatch '\.json$' -or $a[11] -cne '-MakeRule' -or $a.Count -ne 12) { throw "the last arguments: $($a[8..($a.Count - 1)] -join ' | ')" }
            Test-WsSame ([IO.File]::ReadAllText($a[8])) 'end earlier' 'the note file'
            $r = Post '/api/stages/send-back' @{ rec = $refName; clip = $c1n; seat = 'editor'; note = 'x' }; if ($r.Status -ne 409) { throw "a second start answered $($r.Status)" }
            $r = Post '/api/jobs/cancel' @{ id = $id }; if ($r.Status -ne 200) { throw "cancel answered $($r.Status)" }; Test-WsSame (Get-WsJson $wv "/api/jobs/status?id=$id").State 'cancelled' 'after cancel'
            $r = Post '/api/stages/send-back' @{ rec = $refName; clip = $c1n; seat = 'gate'; note = '' }; $id2 = (Get-Data $r).JobId; $v = Wait-WsJob $wv $id2
            Test-WsSame $v.State 'done' 'State'; if (-not $v.Result -or $v.Result.ok -ne $true) { throw 'no result read back' }
            $a = @((Get-StStandin $wv 2).args); if ($a -contains '-MakeRule') { throw 'a rule with no note' }; Test-WsSame $a[6] 'gate' 'the seat'
            foreach ($bad in @(@{ rec = $refName; clip = $c1n; seat = 'poster'; note = 'x' }, @{ rec = $refName; clip = $c1n; seat = 'editor'; note = ('n' * 601) }, @{ rec = $refName; clip = 'nope'; seat = 'editor'; note = 'x' })) { $r = Post '/api/stages/send-back' $bad; if ($r.Status -notin 400, 404) { throw "$(ConvertTo-WsBody $bad) answered $($r.Status)" } }
            if ((& $log) -notmatch 'stages\.send-back : started job stages\.send-back') { throw 'not in the log' }
        }
        Check 'hand on (hand-on) gives Seat-Run.ps1 -HandOn -Dir <the clips folder> -ResultFile once a clip was changed at a desk; keep a held-back moment (keep-held) gives Find-Highlights.ps1 -Path <recording> -KeepHeld <s>; Hand on to the Editor (rest) is 409 with no run waiting' {
            $r = Post '/api/stages/hand-on' @{ rec = $refName }; if ($r.Status -ne 200) { throw "hand-on answered $($r.Status): $($r.Text)" }
            $v = Wait-WsJob $wv (Get-Data $r).JobId; Test-WsSame $v.State 'done' 'hand-on State'
            $c = Get-StStandin $wv 3; Test-WsSame $c.for 'Seat-Run.ps1' 'hand-on script'; $a = @($c.args)
            if ($a.Count -ne 5 -or $a[0] -cne '-HandOn' -or $a[1] -cne '-Dir' -or $a[2] -cne $scrDir -or $a[3] -cne '-ResultFile' -or $a[4] -notmatch '\.json$') { throw "hand-on arguments: $($a -join ' | ')" }
            $h = @($ref.Held)[0]; $at = [double]$h.at
            $r = Post '/api/stages/keep-held' @{ rec = $refName; at = $at }; if ($r.Status -ne 200) { throw "keep-held answered $($r.Status): $($r.Text)" }
            $v = Wait-WsJob $wv (Get-Data $r).JobId; Test-WsSame $v.State 'done' 'keep-held State'
            $c = Get-StStandin $wv 4; Test-WsSame $c.for 'Find-Highlights.ps1' 'keep-held script'; $a = @($c.args)
            if ($a.Count -ne 4 -or $a[0] -cne '-Path' -or $a[1] -notmatch '\.(mkv|mp4|mov)$' -or $a[2] -cne '-KeepHeld' -or $a[3] -cne $at.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)) { throw "keep-held arguments: $($a -join ' | ')" }
            $r = Post '/api/stages/keep-held' @{ rec = $refName; at = 1.5 }; if ($r.Status -ne 404) { throw "a moment not held back answered $($r.Status)" }
            $r = Post '/api/stages/rest' @{ rec = $refName }; if ($r.Status -ne 409) { throw "rest answered $($r.Status)" }
        }
        Check 'the fresh test recordings were not touched by any of it' {
            $after = @(Get-ChildItem -LiteralPath $wsRecs -Recurse -File | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n"
            Test-WsSame $after $freshBefore 'the fresh recordings'
        }
    } finally { Stop-WsServer $wv }

    # ---------- the page itself, in a headless Edge driven over the DevTools protocol ----------
    . (Join-Path $root 'Tests\Web-Cdp.ps1')
    if (-not $script:WebEdgeExe) { Skip 'the headless page probe (no Microsoft Edge on this machine)' }
    else {
        $wp = $null; $ep = $null
        try {
            # a second clip's check is made to have failed in the copy, so the clip page offers Pass it anyway (the first was passed above)
            $raw = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json; $entries = @($raw | ForEach-Object { $_ }); $failClip = [string]$entries[-2].clip
            $lay2 = @($entries[-2].PSObject.Properties | Where-Object { $_.Name -like 'check_*' } | ForEach-Object { $_.Name })[0]; $entries[-2].$lay2.result = 'failed'; (@($entries[-2].$lay2.checks))[0].result = 'fail'
            [IO.File]::WriteAllText($mf, (ConvertTo-Json -InputObject @($entries) -Depth 30), (New-Object Text.UTF8Encoding($false)))
            $wp = Start-WsServer -Recs $scr -StandIn
            $ep = Start-WebEdge "$($wp.Url)&page=stages&menu=folded" -TmpDir $wsTmp
            function Invoke-StJs([string]$Expr) { return (Invoke-WebJs $ep $Expr) }
            function Send-StKey([string]$Key) { Send-WebKey $ep $Key }
            $wait = 'new Promise(function(res){var n=0;(function t(){var ok=document.documentElement.getAttribute("data-ready")==="1"&&document.querySelectorAll("#st-scene .st-press").length===7&&document.querySelectorAll("#st-dimmask path").length>0;if(ok||n++>300){res(!!ok);}else{setTimeout(t,100);}})();})'
            # slice 3 (12-01): the clips list and the desk left the page below the floor (each clip is in its section's panel, the desk behind About this stage); slice 3b
            # (AMBER 12-01 5:56 am, ruling 8): the rail and the Needs-you list left too, so the page is up when the seven sections are drawn, and no Needs-you item is drawn
            Check 'the page loads in a headless browser: the seven sections, no rail and no Needs-you list (ruling 8); one gold button; red at rest only on a section''s number' {
                if (-not (Invoke-StJs $wait)) { throw "the page did not come up: $(Invoke-StJs 'location.href+'' ready=''+document.documentElement.getAttribute(''data-ready'')+'' note=''+(document.getElementById(''page-note'')||{}).textContent+'' empty=''+((document.getElementById(''st-empty'')||{}).textContent)+'' body=''+document.body.innerText.slice(0,300)')" }
                $o = Invoke-StJs 'JSON.stringify({rows:document.querySelectorAll("#st-scene .st-press").length,needs:document.querySelectorAll("#st-needslist .st-need").length,desk:document.getElementById("st-desktitle")?"in the page":"in no place",gold:Array.prototype.filter.call(document.querySelectorAll("#page-stages *"),function(e){var s=getComputedStyle(e);return e.offsetParent&&(s.backgroundColor==="rgb(255, 176, 0)"||s.color==="rgb(255, 176, 0)");}).map(function(e){return e.id||e.className;}),red:Array.prototype.filter.call(document.querySelectorAll("#page-stages *"),function(e){var s=getComputedStyle(e);return e.offsetParent&&e.childElementCount===0&&(s.color==="rgb(255, 59, 48)"||s.borderTopColor==="rgb(255, 59, 48)"||s.backgroundColor==="rgb(255, 59, 48)");}).map(function(e){return (e.parentNode.className||"")+">"+e.className;})})' | ConvertFrom-Json
                [void]$wsNotes.Add("page: $($o.rows) sections, $($o.needs) needs items, the desk $($o.desk); gold: $(@($o.gold) -join ', '); red marks: $(@($o.red) -join ', ')")
                if ($o.rows -ne 7 -or $o.needs -ne 0) { throw "sections $($o.rows), Needs-you items drawn $($o.needs)" }
                Test-WsSame ([int](Invoke-StJs 'document.querySelectorAll("#st-rail, #st-needslist, .ui-step, .st-need").length')) 0 'the rail and the Needs-you list are gone (ruling 8)'
                Test-WsSame $o.desk 'in no place' 'the desk out of the panel'
                if (@($o.gold).Count -lt 1 -or @($o.gold | Where-Object { $_ -notmatch 'st-main|words' }).Count) { throw "gold on: $(@($o.gold) -join ', ')" }
                # slice 1 (AMBER 11-30): a section that needs him shows ONE red number on the floor (.st-num.red); its red edge and pool are SVG, not counted here
                $kinds = @($o.red | ForEach-Object { if ($_ -match 'node|mark') { 'node' } elseif ($_ -match 'st-needsn') { 'count' } elseif ($_ -match '^st-num st-glass red>') { 'number' } else { $_ } } | Select-Object -Unique)
                if (@($kinds | Where-Object { $_ -ne 'number' }).Count) { throw "red on: $($kinds -join ', ')" }      # the rail's red node and the Needs-you count left with them (ruling 8)
            }
            # ---------- the studio floor (slice 1, 11-30): the first screen ----------
            $flJs = @'
var F = window.ClipStudioStages.floor, sc = document.getElementById('st-scene'), r = sc.getBoundingClientRect(), fl = document.getElementById('st-floor').getBoundingClientRect();
var img = sc.querySelectorAll('image'), pr = Array.prototype.map.call(sc.querySelectorAll('polygon.st-press'), function (p) { var b = p.getBoundingClientRect(); return { key: p.getAttribute('data-key'), fill: p.getAttribute('fill'), tab: p.getAttribute('tabindex'), role: p.getAttribute('role'), name: p.getAttribute('aria-label') || '', w: b.width, h: b.height }; });
var mask = Array.prototype.map.call(document.querySelectorAll('#st-dimmask [data-look]'), function (p) { var g = p.tagName === 'g'; return p.getAttribute('data-key') + ':' + (g ? 'white' : p.getAttribute('fill')) + ':' + (g ? p.getAttribute('opacity') : (p.getAttribute('fill-opacity') || '1')); });
var edges = Array.prototype.map.call(document.querySelectorAll('#st-dimmask [data-edge]'), function (p) { var k = p.getAttribute('data-edge'), o = F.outlines[k], tile = 'M' + o.light[0].map(function (q) { return q[0] + ' ' + q[1]; }).join('L') + 'Z'; return { key: k, inGroup: p.parentNode.tagName === 'g', stroke: p.getAttribute('stroke'), w: +p.getAttribute('stroke-width'), a: +(p.getAttribute('stroke-opacity') || 1), fill: p.getAttribute('fill'), join: p.getAttribute('stroke-linejoin'), tile: p.getAttribute('d').indexOf(tile) >= 0, props: o.light.length - 1 }; });
var tileStroked = Array.prototype.filter.call(document.querySelectorAll('#st-dimmask [data-look]'), function (p) { return p.getAttribute('stroke') || (p.tagName === 'g' && p.firstChild && p.firstChild.getAttribute('stroke')); }).length;
var dims = document.querySelectorAll('#st-scene rect.st-dim'), dim = dims[0];
var chips = Array.prototype.map.call(document.querySelectorAll('#st-floor .st-num'), function (c) { return c.getAttribute('data-key') + '=' + c.textContent + (c.classList.contains('red') ? ' red' : ''); });
var reds = Array.prototype.map.call(document.querySelectorAll('#st-scene .st-redline'), function (p) { return p.getAttribute('data-key'); });
var pools = Array.prototype.map.call(document.querySelectorAll('#st-scene .st-pool'), function (p) { return p.getAttribute('data-key') + ':' + p.getAttribute('clip-path'); });
return { view: sc.getAttribute('viewBox'), images: img.length, href: img.length ? img[0].getAttribute('href') : '', svgs: document.querySelectorAll('#page-stages svg#st-scene').length, masks: sc.querySelectorAll('mask').length,
  box: [r.left, r.top, r.width, r.height], floor: [fl.left, fl.top, fl.width, fl.height], vw: document.getElementById('win').getBoundingClientRect().right, vh: document.getElementById('win').getBoundingClientRect().bottom, fit: F.fit, k: F.place().k, level: F.emptyLevel(),
  plain: Object.keys(F.outlines).map(function (k) { return k + ':' + F.outlines[k].plainDim; }), presses: pr, mask: mask, dims: dims.length, dimMask: dim ? dim.getAttribute('mask') : '', dimEvents: dim ? getComputedStyle(dim).pointerEvents : '',
  dimFill: dim ? getComputedStyle(dim).fill + '|' + getComputedStyle(dim).fillOpacity : '', edges: edges, tileStroked: tileStroked, edge: F.edge, chips: chips, reds: reds, pools: pools, title: document.getElementById('st-floortitle').textContent };
'@
            function Get-StFloor { return (Invoke-WebJsBody $ep $flJs) }
            # what the floor must show for a Stations list (the page derives nothing: Look and Number are the engine's)
            function Test-StFloor($o, $stations, [string]$what) {
                $pdOf = @{}; foreach ($x in @($o.plain)) { $pdOf[($x -split ':')[0]] = [double]($x -split ':')[1] }
                $want = @($stations | Where-Object { $_.Look -in 'red', 'lit' } | ForEach-Object { "$($_.Key):black:1"; if ($_.Look -eq 'lit') { "$($_.Key):white:" + ([Math]::Min([double]1, $pdOf[[string]$_.Key] / [double]$o.level)).ToString('0.0000', [Globalization.CultureInfo]::InvariantCulture) } })
                Test-WsSame (@($o.mask) -join ' ') ($want -join ' ') "$what : the dim mask holds the lit and red stations' light regions (lit at its plainDim)"
                Test-WsSame (@($o.chips) -join ' ') (@($stations | Where-Object { $_.Key -ne 'understand' -and $null -ne $_.Number -and $_.Look -in 'red', 'lit' } | ForEach-Object { "$($_.Key)=$($_.Number)$(if ($_.Look -eq 'red') { ' red' })" }) -join ' ') "$what : the number chips are the Stations' Numbers"
                Test-WsSame (@($o.reds) -join ',') (@($stations | Where-Object { $_.Look -eq 'red' } | ForEach-Object { $_.Key }) -join ',') "$what : a red edge on each red station"
                Test-WsSame (@($o.pools) -join ',') (@($stations | Where-Object { $_.Look -eq 'red' } | ForEach-Object { "$($_.Key):url(#st-clip-$($_.Key))" }) -join ',') "$what : a red pool on each red station, clipped to its tile"
                # part 0b (passed by AMBER 12-01 3:15 am): the props of a lit or red section (light[1..]) carry the soft edge in the mask, the tile (light[0]) never: EDGE.steps black
                # strokes widest first, each at 1 / (n + 2 - m) so they stack to an even ramp, and for a lit section one white stroke of the widest width inside its level's group
                $n = [int]$o.edge.steps; $reach = [double]$o.edge.reach
                foreach ($s in @($stations | Where-Object { $_.Look -in 'red', 'lit' })) {
                    $mine = @($o.edges | Where-Object { $_.key -eq $s.Key })
                    if (-not $mine.Count) { if ($s.Key -notin 'sound', 'post') { throw "$what : no soft edge on $($s.Key)'s props" }; continue }
                    $blk = @($mine | Where-Object { -not $_.inGroup }); $wht = @($mine | Where-Object { $_.inGroup })
                    Test-WsSame $blk.Count $n "$what : $($s.Key)'s ramp strokes"
                    for ($m = 1; $m -le $n; $m++) { $x = $blk[$m - 1]; if ($x.stroke -ne 'black' -or $x.fill -ne 'none' -or $x.join -ne 'round' -or [Math]::Abs($x.w - 2 * $reach * ($n + 1 - $m) / $n) -gt 0.01 -or [Math]::Abs($x.a - 1 / ($n + 2 - $m)) -gt 0.0001) { throw "$what : $($s.Key)'s stroke $m is $($x.stroke) $($x.w) at $($x.a)" } }
                    Test-WsSame $wht.Count $(if ($s.Look -eq 'lit') { 1 } else { 0 }) "$what : $($s.Key)'s level stroke"
                    if (@($mine | Where-Object { $_.tile }).Count) { throw "$what : a stroke of $($s.Key) draws its tile" }
                }
                if (@($o.edges | Where-Object { $k = $_.key; -not @($stations | Where-Object { $_.Key -eq $k -and $_.Look -in 'red', 'lit' }).Count }).Count) { throw "$what : a soft edge on a dark section" }
                Test-WsSame $o.tileStroked 0 "$what : the fills (tile and props) carry no stroke"
            }
            Check 'the studio floor: ONE svg (viewBox 0 0 2688 1520) with the picture inside it as an <image> at its versioned address, served; one dim rect through one mask; 7 presses (fill transparent, focusable, role button, named), the front row last; the floor fills the page beside the strip and under the header' {
                $o = Get-StFloor
                Test-WsSame $o.svgs 1 'one scene svg'; Test-WsSame $o.view '0 0 2688 1520' 'viewBox'; Test-WsSame $o.images 1 'one picture inside it'; Test-WsSame $o.href '/static/img/studio-floor-gold.jpg?v=1' 'its address'
                $pic = Invoke-WsRaw $wp.Port $o.href @{ 'X-Clip-Token' = $wp.Token }; if ($pic.Status -ne 200 -or ($pic.Headers['content-type'] -join '') -ne 'image/jpeg') { throw "the picture answered $($pic.Status)" }
                Test-WsSame $pic.Body.Length ([IO.File]::ReadAllBytes((Join-Path $root 'Web\img\studio-floor-gold.jpg'))).Length 'the picture''s bytes'
                Test-WsSame $o.masks 1 'one mask'; Test-WsSame $o.dims 1 'one dim rect'; Test-WsSame $o.dimMask 'url(#st-dimmask)' 'the dim goes through the mask'; Test-WsSame $o.dimEvents 'none' 'the dim takes no press'
                Test-WsSame $o.dimFill 'rgb(0, 0, 0)|0.6' 'the dim: black at the empty level (theme variables)'
                Test-WsSame (@($o.presses | ForEach-Object { $_.key }) -join ',') 'understand,story,cut,look,sound,check,post' 'the presses, back row then front row'
                $jf = Get-WsJson $wp '/api/stages'
                foreach ($p in @($o.presses)) {
                    Test-WsSame "$($p.fill)|$($p.tab)|$($p.role)" 'transparent|0|button' "press $($p.key)"
                    $s = @($jf.Stations | Where-Object { $_.Key -eq $p.key })[0]; $rw = @($jf.Rail | Where-Object { $_.Id -eq $p.key })[0]
                    Test-WsSame $p.name "$($s.Name): $($rw.Word)" "the name of press $($p.key) (its name and its state in the rail's words)"
                    if ([Math]::Min($p.w, $p.h) -lt 44) { throw "press $($p.key) is $([int]$p.w) x $([int]$p.h)" }
                }
                foreach ($x in @($o.plain)) { if ([double]($x -split ':')[1] -gt [double]$o.level) { throw "a plainDim over the empty level: $x" } }
                if ([Math]::Abs($o.floor[0] - 57) -gt 1 -or [Math]::Abs($o.floor[1] - 1) -gt 1 -or [Math]::Abs($o.floor[0] + $o.floor[2] - ($o.vw - 1)) -gt 1 -or [Math]::Abs($o.floor[1] + $o.floor[3] - ($o.vh - 1)) -gt 1) { throw "the floor is at $($o.floor -join ', ') in $($o.vw) x $($o.vh)" }
                Test-WsSame $o.title $jf.Rec.Title 'the title on the floor'
                Test-StFloor $o @($jf.Stations) 'this recording'
            }
            Check 'the picture is drawn undistorted (svg box 2688:1520 within 1 px) and the floor fits whole, at 1448 x 860 and 1500 x 950' {
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false })
                        [void](Wait-WebJs $ep "innerWidth === $($sz[0]) && innerHeight === $($sz[1])" 5000); Start-Sleep -Milliseconds 300
                        $o = Get-StFloor
                        if ([Math]::Abs($o.box[2] * 1520 / 2688 - $o.box[3]) -gt 1) { throw "at $($sz -join ' x '): the svg box is $($o.box[2]) x $($o.box[3])" }
                        $fx0 = $o.box[0] + $o.fit[0] * $o.k; $fy0 = $o.box[1] + $o.fit[1] * $o.k; $fx1 = $o.box[0] + $o.fit[2] * $o.k; $fy1 = $o.box[1] + $o.fit[3] * $o.k
                        if ($fx0 -lt $o.floor[0] - 1 -or $fy0 -lt $o.floor[1] - 1 -or $fx1 -gt $o.floor[0] + $o.floor[2] + 1 -or $fy1 -gt $o.floor[1] + $o.floor[3] + 1) { throw "at $($sz -join ' x '): the floor $fx0,$fy0 - $fx1,$fy1 is not inside $($o.floor -join ', ')" }
                        [void]$wsNotes.Add("floor at $($sz -join ' x '): svg $([Math]::Round($o.box[0],1)),$([Math]::Round($o.box[1],1)) $([Math]::Round($o.box[2],1)) x $([Math]::Round($o.box[3],1)), k $([Math]::Round($o.k,4))")
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); Start-Sleep -Milliseconds 300 }
            }
            Check 'the first screen at rest holds only the floor, the title, the numbers and the gold button''s words (and the shell''s own header words); the gold button sits at its foot right on a glass chip; nothing is under the floor (slice 3b: the floor is the whole page) and the header''s words show again on the clip view' {
                [void](Invoke-StJs 'document.getElementById("page-stages").scrollTop=0;true'); Start-Sleep -Milliseconds 200
                $o = Invoke-WebJsBody $ep @'
var vw = innerWidth, vh = innerHeight, wr = document.getElementById('win').getBoundingClientRect(), out = [], w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
while (w.nextNode()) { var t = w.currentNode.textContent.trim(); if (!t) { continue; } var pe = w.currentNode.parentElement; if (getComputedStyle(pe).visibility !== 'visible') { continue; }
  var rg = document.createRange(); rg.selectNodeContents(w.currentNode); var r = rg.getBoundingClientRect(); if (!r.width || !r.height || r.right <= 0 || r.bottom <= 0 || r.left >= vw || r.top >= vh) { continue; }
  var hid = false; for (var a = pe; a; a = a.parentElement) { if (a.hidden || getComputedStyle(a).display === 'none') { hid = true; break; } } if (!hid) { out.push(t); } }
var g = document.getElementById('st-goldchip').getBoundingClientRect(), m = document.getElementById('st-main').getBoundingClientRect();
var vis = function (sel) { var e = document.querySelector(sel); return e ? getComputedStyle(e).visibility : 'none'; };
return { words: out, chip: [g.left, g.top, g.width, g.height], main: [m.left, m.top, m.width, m.height], vw: wr.right, vh: wr.bottom, iw: vw, ih: vh, status: document.getElementById('status-line').textContent, below: document.getElementById('st-below').hidden, sh: document.getElementById('page-stages').scrollHeight, ch: document.getElementById('page-stages').clientHeight,
  brand: vis('#header .brand'), wordmark: vis('#header .wordmark'), statusVis: vis('#status-line'), logo: vis('#header .logo'), atFloor: document.getElementById('page-stages').classList.contains('st-atfloor'), scene: document.getElementById('st-scene').getAttribute('aria-label') };
'@
                $jf = Get-WsJson $wp '/api/stages'
                # part 0 of slice 2 (AMBER 11-30): over the floor the header shows the mark alone, so the wordmark's words and the status line are no longer allowed at rest
                $allowed = @($jf.Rec.Title, [string]$jf.Main.Text) + @($jf.Stations | Where-Object { $null -ne $_.Number -and $_.Key -ne 'understand' } | ForEach-Object { [string]$_.Number })
                $extra = @($o.words | Where-Object { $allowed -notcontains $_ }); if ($extra.Count) { throw "words at rest that are not the title, a number or the gold words: $($extra -join ' | ')" }
                if (-not $o.atFloor -or $o.brand -ne 'hidden' -or $o.wordmark -ne 'hidden' -or $o.statusVis -ne 'hidden' -or $o.logo -ne 'visible') { throw "over the floor the header is not the mark alone: at-floor $($o.atFloor), brand $($o.brand), wordmark $($o.wordmark), status $($o.statusVis), mark $($o.logo)" }
                Test-WsSame $o.scene 'Stages of this recording, seven sections' 'the scene''s accessible name'
                [void]$wsNotes.Add("words at rest: $(@($o.words) -join ' | ')")
                if ([Math]::Abs($o.chip[0] + $o.chip[2] - ($o.vw - 1 - 26)) -gt 2 -or [Math]::Abs($o.chip[1] + $o.chip[3] - ($o.vh - 1 - 22)) -gt 2) { throw "the gold chip is at $($o.chip -join ', ')" }
                if ($o.main[3] -lt 44) { throw "the gold button is $($o.main[3]) px tall" }
                # slice 3b (AMBER 12-01 5:56 am, ruling 8): nothing is under the floor: the screen in its place is not drawn at rest, and the page does not scroll
                if (-not $o.below -or [int]$o.sh -gt [int]$o.ch) { throw "at rest something is under the floor: the screen under it drawn $(-not $o.below), the page $($o.sh) px in a box of $($o.ch) px" }
                # on the clip view (a screen of its own, the floor hidden) the wordmark and the status line show as on every other page, and back on the floor they hide again;
                # this server finds its tools: no tool line
                $b = Invoke-WebJsBody $ep ('var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }; var p = document.getElementById("page-stages"), v = function () { return getComputedStyle(document.querySelector("#header .brand")).visibility; }; await window.ClipStudioStages.loadClip(' + (ConvertTo-Json $failClip) + '); await w(300); var on = v(), cls = p.classList.contains("st-atfloor"); document.getElementById("st-back").click(); for (var i = 0; i < 60 && document.getElementById("st-floor").hidden; i++) { await w(100); } await w(300); window.ClipStudioStages.panel.close(); await w(100); return { below: on, cls: cls, back: v(), tool: !!document.getElementById("tool-note") };')
                if ($b.below -ne 'visible' -or $b.cls) { throw "on the clip view the header's words are $($b.below) (at-floor $($b.cls))" }
                Test-WsSame $b.back 'hidden' 'the header''s words back over the floor'; Test-WsSame $b.tool $false 'a tool line on a server that found its tools'
            }
            Check 'glass: the number chips and the gold button''s chip are frosted (blur and saturate), tinted, with a hairline and a top highlight, rounded; no ancestor carries opacity, a filter, a mask, a clip-path, a blend or a transform' {
                $o = Invoke-WebJsBody $ep @'
var out = [];
Array.prototype.forEach.call(document.querySelectorAll('#st-floor .st-num, #st-goldchip'), function (g) {
  var s = getComputedStyle(g), bf = s.backdropFilter || s.webkitBackdropFilter || '', bad = [];
  for (var a = g.parentElement; a; a = a.parentElement) { var c = getComputedStyle(a); if (parseFloat(c.opacity) < 1 || c.filter !== 'none' || (c.maskImage && c.maskImage !== 'none') || (c.webkitMaskImage && c.webkitMaskImage !== 'none') || c.clipPath !== 'none' || c.mixBlendMode !== 'normal' || c.transform !== 'none') { bad.push(a.id || a.className || a.tagName); } }
  out.push({ id: g.id || g.getAttribute('data-key'), bf: bf, edge: s.borderTopWidth + ' ' + s.borderTopStyle, hi: s.boxShadow, radius: s.borderTopLeftRadius, back: s.backgroundColor, bad: bad });
});
return { glass: out, frost: document.getElementById('page-stages').classList.contains('st-frost') };
'@
                if (-not @($o.glass).Count) { throw 'no glass on the floor' }
                foreach ($g in @($o.glass)) {
                    if ($o.frost -and ($g.bf -notmatch 'blur\(18px\)' -or $g.bf -notmatch 'saturate')) { throw "$($g.id): backdrop '$($g.bf)'" }
                    if ($g.edge -ne '1px solid' -or $g.hi -notmatch 'inset' -or $g.radius -eq '0px' -or $g.back -notmatch '^rgba\(') { throw "$($g.id): edge '$($g.edge)', highlight '$($g.hi)', radius $($g.radius), tint $($g.back)" }
                    if (@($g.bad).Count) { throw "$($g.id): an ancestor carries an effect: $(@($g.bad) -join ', ')" }
                }
                [void]$wsNotes.Add("glass: frost $($o.frost); $(@($o.glass | ForEach-Object { "$($_.id) $($_.back)" }) -join '; ')")
            }
            Check 'the drawing function on made-up days: s1x (Cut lit 2, Look red 3, Post lit 1), s1y (six lit, nothing red), and a Gold section red with no number (Story waiting, all held back): mask, numbers, red edges and pools follow the Stations, and a red with no number has no chip' {
                $days = [ordered]@{
                    s1x = '[{"Key":"understand","Name":"Understand","Look":"dark","Number":null},{"Key":"story","Name":"Story","Look":"dark","Number":null},{"Key":"cut","Name":"Cut","Look":"lit","Number":2},{"Key":"look","Name":"Look","Look":"red","Number":3},{"Key":"sound","Name":"Sound","Look":"dark","Number":null},{"Key":"check","Name":"Check","Look":"dark","Number":null},{"Key":"post","Name":"Post","Look":"lit","Number":1}]'
                    s1y = '[{"Key":"understand","Name":"Understand","Look":"dark","Number":null},{"Key":"story","Name":"Story","Look":"lit","Number":1},{"Key":"cut","Name":"Cut","Look":"lit","Number":2},{"Key":"look","Name":"Look","Look":"lit","Number":1},{"Key":"sound","Name":"Sound","Look":"lit","Number":1},{"Key":"check","Name":"Check","Look":"lit","Number":3},{"Key":"post","Name":"Post","Look":"lit","Number":2}]'
                    rednone = '[{"Key":"understand","Name":"Understand","Look":"dark","Number":null},{"Key":"story","Name":"Story","Look":"red","Number":null,"Gold":true},{"Key":"cut","Name":"Cut","Look":"dark","Number":null},{"Key":"look","Name":"Look","Look":"dark","Number":null},{"Key":"sound","Name":"Sound","Look":"dark","Number":null},{"Key":"check","Name":"Check","Look":"dark","Number":null},{"Key":"post","Name":"Post","Look":"dark","Number":null}]'
                }
                try {
                    foreach ($k in $days.Keys) {
                        [void](Invoke-StJs "(function(){window.ClipStudioStages.drawScene($($days[$k]));return true;})()")
                        $arr = $days[$k] | ConvertFrom-Json; Test-StFloor (Get-StFloor) @($arr | ForEach-Object { $_ }) $k
                    }
                    Test-WsSame @((Get-StFloor).chips).Count 0 'no chip for a red with no number'
                } finally { [void](Invoke-StJs 'window.ClipStudioStages.load(true).then(function(){return true;})') }
            }
            # part 0b, MEASURED (AMBER 12-01 3:15 am: no step from the fade above 4 levels): the method of the measure that passed it (edge_measure.py, studio-s2\measure-after2):
            # on the made-up s1x day (Cut lit, Look red), two shots, the dim drawn and the dim hidden; along each line that crosses a traced prop line from the wall side (the
            # same lines, in picture px), walked in page px until it enters a prop, the dim's effect is the undimmed shot minus the dimmed one; its largest change from one pixel to
            # the next, in any channel, is the step. Pixels are read with System.Drawing where the host has it (Windows); elsewhere this is skipped.
            $edgeDraw = $true; try { Add-Type -AssemblyName System.Drawing -ErrorAction Stop } catch { $edgeDraw = $false }
            if (-not $edgeDraw) { Skip 'the soft edge measured (no System.Drawing on this host to read the shots)' }
            else {
                Check 'the props'' soft edge, measured at 1448 x 860 and 1500 x 950 on s1x (Cut lit, Look red): no step of the dim along a line crossing a traced prop line is above 4 levels' {
                    $s1xDay = '[{"Key":"understand","Name":"Understand","Look":"dark","Number":null},{"Key":"story","Name":"Story","Look":"dark","Number":null},{"Key":"cut","Name":"Cut","Look":"lit","Number":2},{"Key":"look","Name":"Look","Look":"red","Number":3},{"Key":"sound","Name":"Sound","Look":"dark","Number":null},{"Key":"check","Name":"Check","Look":"dark","Number":null},{"Key":"post","Name":"Post","Look":"lit","Number":1}]'
                    $lines = @{
                        cut = @(@('cut-top-1450', 1450, 150, 1450, 300), @('cut-top-1520', 1520, 150, 1520, 300), @('cut-top-1700', 1700, 150, 1700, 300), @('cut-top-1760', 1760, 150, 1760, 300), @('cut-left-330', 1300, 330, 1420, 330), @('cut-left-400', 1300, 400, 1420, 400), @('cut-right-330', 1910, 330, 1790, 330), @('cut-right-400', 1910, 400, 1790, 400), @('cut-corner', 1330, 200, 1420, 290))
                        look = @(@('easel-top-2155', 2155, 80, 2155, 220), @('easel-left-300', 1930, 300, 2040, 300), @('easel-left-400', 1930, 400, 2040, 400), @('easel-shoulder', 2060, 180, 2120, 260), @('ring-top', 2344, 130, 2344, 260), @('ring-right', 2520, 308, 2390, 308), @('ring-upright', 2470, 190, 2380, 280), @('ring-left', 2260, 268, 2295, 290), @('stand-right', 2420, 410, 2350, 410), @('easel-right-380', 2310, 380, 2250, 380))
                    }
                    function Test-StInside([double]$x, [double]$y, $poly) { $c = $false; $j = $poly.Count - 1; for ($i = 0; $i -lt $poly.Count; $i++) { $xi = [double]$poly[$i][0]; $yi = [double]$poly[$i][1]; $xj = [double]$poly[$j][0]; $yj = [double]$poly[$j][1]; if ((($yi -gt $y) -ne ($yj -gt $y)) -and ($x -lt ($xj - $xi) * ($y - $yi) / ($yj - $yi) + $xi)) { $c = -not $c }; $j = $i }; return $c }
                    function Get-StShot { $r = Invoke-WebCdp $ep 'Page.captureScreenshot' @{ format = 'png' } 60000; $ms = New-Object IO.MemoryStream (, [Convert]::FromBase64String([string]$r.data)); return (New-Object Drawing.Bitmap $ms) }
                    $worst = 0; $seen = @()
                    try {
                        [void](Invoke-StJs "(function(){window.ClipStudioStages.drawScene($s1xDay);return true;})()")
                        foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                            [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false })
                            [void](Wait-WebJs $ep "innerWidth === $($sz[0]) && innerHeight === $($sz[1])" 5000); Start-Sleep -Milliseconds 400
                            $pl = Invoke-WebJsBody $ep 'var p = window.ClipStudioStages.floor.place(), r = document.getElementById("st-scene").getBoundingClientRect(); Array.prototype.forEach.call(document.querySelectorAll("#st-floortitle, #st-floor .st-chips, #st-goldchip"), function (n) { n.style.visibility = "hidden"; }); return { k: p.k, x: r.left, y: r.top, out: window.ClipStudioStages.floor.outlines };'
                            Start-Sleep -Milliseconds 250; $dimmed = Get-StShot
                            [void](Invoke-StJs '(function(){document.querySelector("#st-scene rect.st-dim").style.display="none";return true;})()'); Start-Sleep -Milliseconds 250; $plain = Get-StShot
                            [void](Invoke-StJs '(function(){document.querySelector("#st-scene rect.st-dim").style.display="";Array.prototype.forEach.call(document.querySelectorAll("#st-floortitle, #st-floor .st-chips, #st-goldchip"),function(n){n.style.visibility="";});return true;})()')
                            try {
                                $k = [double]$pl.k; $ox = [double]$pl.x; $oy = [double]$pl.y
                                foreach ($sec in 'cut', 'look') {
                                    $props = @($pl.out.$sec.light | Select-Object -Skip 1)
                                    foreach ($ln in $lines[$sec]) {
                                        $a0 = $ox + $ln[1] * $k; $b0 = $oy + $ln[2] * $k; $a1 = $ox + $ln[3] * $k; $b1 = $oy + $ln[4] * $k
                                        $n = [int][Math]::Floor([Math]::Max([Math]::Abs($a1 - $a0), [Math]::Abs($b1 - $b0))); $ptsL = New-Object Collections.ArrayList
                                        for ($i = 0; $i -le $n; $i++) {
                                            $x = [int][Math]::Round($a0 + ($a1 - $a0) * $i / $n); $y = [int][Math]::Round($b0 + ($b1 - $b0) * $i / $n)
                                            $picX = ($x - $ox) / $k; $picY = ($y - $oy) / $k
                                            if (@($props | Where-Object { Test-StInside $picX $picY $_ }).Count) { break }
                                            if (-not $ptsL.Count -or $ptsL[$ptsL.Count - 1][0] -ne $x -or $ptsL[$ptsL.Count - 1][1] -ne $y) { [void]$ptsL.Add(@($x, $y)) }
                                        }
                                        $step = 0; $prev = $null
                                        foreach ($q in $ptsL) {
                                            $u = $plain.GetPixel($q[0], $q[1]); $v = $dimmed.GetPixel($q[0], $q[1]); $d = @(($u.R - $v.R), ($u.G - $v.G), ($u.B - $v.B))
                                            if ($prev) { for ($c = 0; $c -lt 3; $c++) { $step = [Math]::Max($step, [Math]::Abs($d[$c] - $prev[$c])) } }; $prev = $d
                                        }
                                        if ($ptsL.Count -lt 10) { throw "at $($sz -join ' x '): the line $($ln[0]) has only $($ptsL.Count) pixels on the wall" }
                                        $worst = [Math]::Max($worst, $step); $seen += "$($sz[0]) $($ln[0]) $step"
                                    }
                                }
                            } finally { $dimmed.Dispose(); $plain.Dispose() }
                        }
                    } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); Start-Sleep -Milliseconds 300; [void](Invoke-StJs 'window.ClipStudioStages.load(true).then(function(){return true;})') }
                    [void]$wsNotes.Add("soft edge measured, s1x, the dim's largest step per line: $($seen -join ', '); worst $worst")
                    if ($worst -gt 4) { throw "a step of $worst levels in the fade: $(@($seen | Where-Object { [int]($_ -split ' ')[-1] -gt 4 }) -join ', ')" }
                }
            }
            # ---------- slice 2 (12-01): a section pressed opens its panel; 'About this stage' its desk; the title its menu ----------
            # what the panel and the title's menu show now, every box in page px
            $pnJs = @'
var P = document.getElementById('st-panel'), M = document.getElementById('st-titlemenu'), W = document.getElementById('win').getBoundingClientRect(), S = window.ClipStudioStages.panel.state();
function box(e) { var r = e.getBoundingClientRect(); return [r.left, r.top, r.right, r.bottom]; }
var ae = document.activeElement, an = '';
if (ae) { an = ae.id || ae.getAttribute('data-key') || (typeof ae.className === 'string' ? ae.className : ''); }
var o = { open: !P.hidden, key: S.key, mode: S.mode, menu: !M.hidden, win: [W.left, W.top, W.right, W.bottom], active: an, activeIn: P.contains(ae), gold: getComputedStyle(document.getElementById('st-goldchip')).visibility };
if (!P.hidden) {
  o.box = box(P); o.label = document.getElementById('st-panlabel').textContent; o.title = document.getElementById('st-pantitle').textContent; o.state = document.getElementById('st-panstate').textContent; o.stateRed = document.getElementById('st-panstate').classList.contains('red');
  o.rows = Array.prototype.map.call(document.querySelectorAll('#st-panlist .st-panrow'), function (b) { var x = b.querySelector('.b'); return { key: b.getAttribute('data-key'), a: b.querySelector('.a').textContent, b: x ? x.textContent : null }; });
  o.right = P.classList.contains('right'); var bk = document.getElementById('st-panback'); o.backChev = bk.querySelectorAll('svg polyline').length; o.backH = bk.hidden ? 0 : bk.getBoundingClientRect().height;
  var L = document.getElementById('st-panlist'); o.listScrolls = L.scrollHeight > L.clientHeight + 1; o.listOverflow = getComputedStyle(L).overflowY;
  var D = document.getElementById('st-pandesk'); o.deskIn = P.contains(document.getElementById('st-desk')); o.deskScrolls = D.scrollHeight > D.clientHeight + 1; o.back = document.getElementById('st-panback').textContent; o.backShown = !document.getElementById('st-panback').hidden;
  var ab = document.getElementById('st-about'); o.about = ab.hidden ? null : { t: ab.textContent, h: ab.getBoundingClientRect().height };
  var words = [], tw = document.createTreeWalker(P, NodeFilter.SHOW_TEXT); while (tw.nextNode()) { var t = tw.currentNode.textContent.trim(); if (!t) { continue; } var hid = false; for (var a = tw.currentNode.parentElement; a && a !== P.parentElement; a = a.parentElement) { if (a.hidden) { hid = true; break; } } if (!hid) { words.push(t); } } o.words = words;
}
if (!M.hidden) { o.mbox = box(M); o.items = Array.prototype.map.call(M.querySelectorAll('button'), function (b) { return { t: b.textContent, dis: b.disabled, h: b.getBoundingClientRect().height }; }); o.path = document.getElementById('st-mpath').hidden ? null : document.getElementById('st-mpath').textContent; }
o.redline = Array.prototype.map.call(document.querySelectorAll('#st-scene .st-redline'), function (l) { return l.getAttribute('data-key') + ':' + getComputedStyle(l).strokeWidth; }).join(',');
return o;
'@
            function Get-StPan { return (Invoke-WebJsBody $ep $pnJs) }
            function Wait-StMs([int]$ms) { Start-Sleep -Milliseconds $ms }
            # a real press at a page point (CDP mouse events, hit-tested by the browser as a hand's press is)
            function Send-StPress([double]$x, [double]$y) { foreach ($t in 'mousePressed', 'mouseReleased') { [void](Invoke-WebCdp $ep 'Input.dispatchMouseEvent' @{ type = $t; x = $x; y = $y; button = 'left'; clickCount = 1 }) }; Wait-StMs 250 }
            # the middle of a section's press on the page
            function Get-StPressPoint([string]$k) { return (Invoke-WebJsBody $ep "var F = window.ClipStudioStages.floor, pl = F.outlines['$k'].press, sc = document.getElementById('st-scene').getBoundingClientRect(), x = 0, y = 0; pl.forEach(function (q) { x += q[0]; y += q[1]; }); return { x: sc.left + x / pl.length * F.place().k, y: sc.top + y / pl.length * F.place().k };") }
            $jp = Get-WsJson $wp '/api/stages'
            # AMBER 12-01 3:16 am: the label is the stage's name alone (no number); the reason a row is there (row.Short) is said only where it differs: one reason for
            # every row is the head's red state line in place of the rail's word, and the rows are names alone; else each row with one carries it; none, no line
            function Get-StWhy($data, [string]$k) { $rs = @($data.Rows | Where-Object { $_.Stage -eq $k -and $_.Counted }); $w = @($rs | ForEach-Object { $x = ''; if ($_.PSObject.Properties['Short'] -and $_.Short) { $x = ([string]$_.Short -replace 'Hook cut', 'Opening cut').Trim() }; $x }); $same = ($rs.Count -gt 0 -and -not @($w | Where-Object { -not $_ -or $_ -cne $w[0] }).Count); return [pscustomobject]@{ Same = $same; Why = $w } }
            function Test-StHead($o, [string]$k, $data, [string]$what) {
                $r = @($data.Rail | Where-Object { $_.Id -eq $k })[0]; $y = Get-StWhy $data $k
                Test-WsSame $o.label $r.Title "$what : the panel's label (the stage's name, no number)"
                Test-WsSame $o.title $r.SeatName "$what : the panel's title (the seat's name)"
                if ($y.Same) { Test-WsSame $o.state $y.Why[0] "$what : the panel's state (every row's one reason, said once)"; Test-WsSame $o.stateRed $true "$what : the one reason is red" }
                else { Test-WsSame $o.state $r.Word "$what : the panel's state (the rail's word)"; Test-WsSame $o.stateRed ([string]$r.State -eq 'needs you') "$what : the state is red only when it needs him" }
                Test-WsSame $o.right ($k -in 'understand', 'story', 'sound') "$what : the panel's place (right for understand, story, sound)"
            }
            Check 'a press on a section opens its panel (click, Enter, Space): the head in the rail''s words, exactly the rows the engine counts there (row.Stage and row.Counted, as many as Station.Count) with their names and where they are now, About this stage, no gold action; a second press closes it; focus goes in and comes back' {
                [void](Invoke-StJs 'document.getElementById("page-stages").scrollTop=0;true'); Wait-StMs 200
                foreach ($s in @($jp.Stations)) {
                    [void](Invoke-StJs "document.querySelector('#st-scene .st-press[data-key=$($s.Key)]').dispatchEvent(new MouseEvent('click', { bubbles: true }));true"); Wait-StMs 200
                    $o = Get-StPan
                    if (-not $o.open -or $o.key -ne $s.Key) { throw "a click on $($s.Key) did not open its panel ($($o.open) $($o.key))" }
                    Test-StHead $o $s.Key $jp "click on $($s.Key)"
                    $want = @($jp.Rows | Where-Object { $_.Stage -eq $s.Key -and $_.Counted })
                    Test-WsSame @($o.rows).Count ([int]$s.Count) "the panel's rows of $($s.Key) = its Station.Count"
                    Test-WsSame (@($o.rows | ForEach-Object { $_.key }) -join '|') (@($want | ForEach-Object { $_.Key }) -join '|') "the rows of $($s.Key)"
                    $y = Get-StWhy $jp $s.Key
                    for ($i = 0; $i -lt $want.Count; $i++) { Test-WsSame @($o.rows)[$i].a (([string]$want[$i].Name) -replace 'Hook cut', 'Opening cut') "row $i name"; Test-WsSame ([string]@($o.rows)[$i].b) $(if ($y.Same -or -not $y.Why[$i]) { '' } else { $y.Why[$i] }) "row $i second line (its reason where reasons differ; none when said once or when it has none; never the where-line)" }
                    if (-not $o.about -or $o.about.t -ne 'About this stage' -or [double]$o.about.h -lt 43.5) { throw "About this stage on $($s.Key): $($o.about | ConvertTo-Json -Compress)" }
                    if (-not $o.activeIn) { throw "focus did not go into the panel of $($s.Key) (it is on $($o.active))" }
                    if ($o.gold -ne 'hidden') { throw 'the gold action shows while a panel is open (s2 shows none)' }
                    if ([int]$s.Count -eq 0) { Test-WsSame (@($o.words) -join '|') (@($o.label, $o.title, $o.state, 'About this stage') -join '|') "an empty station ($($s.Key)): the head and About this stage only" }
                    [void](Invoke-StJs "document.querySelector('#st-scene .st-press[data-key=$($s.Key)]').dispatchEvent(new MouseEvent('click', { bubbles: true }));true"); Wait-StMs 200
                    $o = Get-StPan; if ($o.open) { throw "a second press on $($s.Key) did not close its panel" }
                    Test-WsSame $o.active $s.Key "focus back on the $($s.Key) section after it closed"
                }
                [void]$wsNotes.Add("panel rows per station: $((@($jp.Stations | ForEach-Object { "$($_.Key) $($_.Count)" })) -join ', ')")
                [void](Invoke-StJs 'document.querySelector("#st-scene .st-press[data-key=check]").focus();true'); Send-StKey 'Enter'; Wait-StMs 200
                $o = Get-StPan; if (-not $o.open -or $o.key -ne 'check' -or -not $o.activeIn) { throw "Enter on Check: open $($o.open), $($o.key), focus in $($o.activeIn)" }
                Send-StKey 'Escape'; Wait-StMs 200; $o = Get-StPan; if ($o.open) { throw 'Escape did not close the panel' }; Test-WsSame $o.active 'check' 'focus back on Check after Escape'
                [void](Invoke-StJs 'document.querySelector("#st-scene .st-press[data-key=sound]").focus();true'); Send-StKey 'Space'; Wait-StMs 200
                $o = Get-StPan; if (-not $o.open -or $o.key -ne 'sound') { throw "Space on Sound: open $($o.open), $($o.key)" }
                Send-StKey 'Escape'; Wait-StMs 200
                $f = Invoke-WebJsBody $ep 'var x = document.querySelector("#st-scene .st-press[data-key=look]"); x.focus(); var s = getComputedStyle(x); return { stroke: s.stroke, width: s.strokeWidth, active: document.activeElement === x };'
                if (-not $f.active -or $f.stroke -eq 'none' -or $f.width -eq '0px') { throw "no ring on a focused section: stroke $($f.stroke) $($f.width)" }
            }
            Check 'the panel: a real press on another section switches, on the bare floor closes it; the section under the panel takes no press through it; the open red section''s line is 3 px (s2''s mark), 2 px when not open' {
                $pl = Get-StPressPoint 'look'; $pc = Get-StPressPoint 'cut'
                Send-StPress $pc.x $pc.y; $o = Get-StPan; Test-WsSame "$($o.open)|$($o.key)" 'True|cut' 'a real press on Cut'
                if ($o.redline -notmatch 'look:2px') { throw "the red line when Look is not the one open: $($o.redline)" }
                Send-StPress $pl.x $pl.y; $o = Get-StPan; Test-WsSame "$($o.open)|$($o.key)" 'True|look' 'a press on Look switches'
                if ($o.redline -notmatch 'look:3px') { throw "the open red section's line: $($o.redline)" }
                $cov = Invoke-WebJsBody $ep @'
var P = document.getElementById('st-panel').getBoundingClientRect(), F = window.ClipStudioStages.floor, sc = document.getElementById('st-scene').getBoundingClientRect(), k = F.place().k, pl = F.outlines.sound.press.map(function (q) { return [sc.left + q[0] * k, sc.top + q[1] * k]; });
function inside(x, y, poly) { var c = false; for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) { var xi = poly[i][0], yi = poly[i][1], xj = poly[j][0], yj = poly[j][1]; if (((yi > y) !== (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi) + xi)) { c = !c; } } return c; }
for (var y = P.bottom - 6; y > P.top; y -= 4) { for (var x = P.right - 6; x > P.left; x -= 4) { if (inside(x, y, pl)) { var e = document.elementFromPoint(x, y); return { x: x, y: y, top: e && e.closest('#st-panel') ? 'panel' : 'other' }; } } }
return null;
'@
                if (-not $cov) { throw 'the panel covers no part of the Sound section to test with' }
                Test-WsSame $cov.top 'panel' 'what is on top where the panel covers Sound'
                Send-StPress $cov.x $cov.y; $o = Get-StPan; Test-WsSame "$($o.open)|$($o.key)" 'True|look' 'a press on the panel over Sound'
                $bare = Invoke-WebJsBody $ep 'var W = document.getElementById("win").getBoundingClientRect(), x = W.right - 60, y = W.bottom - 120, e = document.elementFromPoint(x, y); return { x: x, y: y, press: !!(e && e.classList && e.classList.contains("st-press")), gold: !!(e && e.closest && e.closest("#st-goldchip")) };'
                if ($bare.press -or $bare.gold) { throw "the bare-floor point is a section or the gold chip: $($bare | ConvertTo-Json -Compress)" }
                Send-StPress $bare.x $bare.y; $o = Get-StPan; if ($o.open) { throw 'a press on the bare floor did not close the panel' }
                if ($o.gold -ne 'visible') { throw 'the gold action did not come back when the panel closed' }
            }
            Check 'About this stage puts today''s desk in the panel (its own ids, whole): the seat''s title, Who works on it works (a real press writes the seats file), it stays in the window; the crumb button (the stage''s name) goes back to the rows; Escape closes and the desk leaves the page (slice 3: it has no other place)' {
                [void](Invoke-StJs "window.ClipStudioStages.panel.open('look');true"); Wait-StMs 200
                [void](Invoke-StJs 'document.getElementById("st-about").click();true')
                if (-not (Wait-WebJs $ep 'document.getElementById("st-panel").contains(document.getElementById("st-desk")) && !!document.getElementById("st-desktitle") && document.getElementById("st-desktitle").textContent === "Designer"' 15000)) { throw 'the desk did not come into the panel' }
                $o = Get-StPan
                if ($o.mode -ne 'desk' -or -not $o.deskIn -or -not $o.backShown) { throw "desk mode $($o.mode), desk in $($o.deskIn), back $($o.backShown)" }
                $r = @($jp.Rail | Where-Object { $_.Id -eq 'look' })[0]; Test-WsSame $o.back $r.Title 'the way back''s words (the stage''s name, no number)'
                Test-WsSame $o.backChev 1 'the way back has one back chevron'; if ([double]$o.backH -lt 43.5) { throw "the way back is $($o.backH) px tall" }
                Test-WsSame $o.active 'st-panback' 'focus on the way back'
                foreach ($id in 'st-who', 'st-how', 'st-deskbody', 'st-desksaid') { if (-not (Invoke-StJs "!!document.querySelector('#st-panel #$id')")) { throw "#$id is not in the panel's desk" } }
                if ([double]$o.box[3] -gt [double]$o.win[3] - 1 -or [double]$o.box[1] -lt [double]$o.win[1]) { throw "the desk's panel leaves the window: $($o.box -join ',')" }
                [void]$wsNotes.Add("the Look desk in the panel: it $(if ($o.deskScrolls) { 'scrolls inside the panel' } else { 'fits without scrolling' })")
                $you = Invoke-WebJsBody $ep 'var b = Array.prototype.filter.call(document.querySelectorAll("#st-panel #st-who [role=radio]"), function (x) { return x.textContent === "You"; })[0]; if (!b) { return "none"; } b.click(); return "pressed";'
                Test-WsSame $you 'pressed' 'You in Who works on it'
                $until = (Get-Date).AddSeconds(10); $who = ''; do { Wait-StMs 300; try { $who = [string](Get-Content -LiteralPath $wp.Seats -Raw | ConvertFrom-Json).seats.designer.who } catch { } } while ($who -ne 'you' -and (Get-Date) -lt $until)
                Test-WsSame $who 'you' 'the seats file after You was pressed in the panel''s desk'
                if (-not (Wait-WebJs $ep 'document.getElementById("st-panel").contains(document.getElementById("st-desk")) && !document.getElementById("st-panel").hidden' 8000)) { throw 'the desk left the panel after its own act' }
                [void](Invoke-StJs 'var b = Array.prototype.filter.call(document.querySelectorAll("#st-panel #st-who [role=radio]"), function (x) { return x.textContent === "Automatic"; })[0]; if (b) { b.click(); } true'); Wait-StMs 1000
                [void](Invoke-StJs 'document.getElementById("st-panback").click();true'); Wait-StMs 200
                $o = Get-StPan; if ($o.mode -ne 'list' -or $o.deskIn -or -not $o.about) { throw "back: mode $($o.mode), desk in $($o.deskIn)" }; Test-WsSame $o.active 'st-about' 'focus on About this stage after going back'
                if (Invoke-StJs '!!document.getElementById("st-desk")') { throw 'the desk is still on the page out of the panel (slice 3: it has no place below the floor)' }
                [void](Invoke-StJs 'document.getElementById("st-about").click();true'); Wait-StMs 800; Send-StKey 'Escape'; Wait-StMs 200
                $o = Get-StPan; if ($o.open) { throw 'Escape did not close the desk''s panel' }; Test-WsSame $o.active 'look' 'focus back on Look'
                if (Invoke-StJs '!!document.getElementById("st-desk")') { throw 'the desk is still on the page after Escape (slice 3: it has no place below the floor)' }
            }
            Check 'the title is a button with one chevron; its menu: Newer, Older, Open its folder (disabled exactly when today''s are), the folder''s path under it as today''s line says it; Escape and a press outside close it; menu and panel are never open together' {
                [void](Invoke-StJs 'document.getElementById("st-floortitle").click();true'); Wait-StMs 200
                $o = Get-StPan; if (-not $o.menu) { throw 'the title did not open its menu' }
                Test-WsSame (@($o.items | ForEach-Object { $_.t }) -join '|') 'Newer|Older|Open its folder' 'the menu''s items'
                $today = Invoke-WebJsBody $ep 'return { chev: document.querySelectorAll("#st-floortitle svg polyline").length, exp: document.getElementById("st-floortitle").getAttribute("aria-expanded"), old: document.querySelectorAll("#st-newer, #st-older, #st-folder, #st-folderline").length };'
                # slice 3: the old Newer, Older, Open its folder and its line left the page (here they are); the menu's are disabled by the rule the old ones followed (Index, Count)
                Test-WsSame "$(@($o.items)[0].dis)|$(@($o.items)[1].dis)" "$([int]$jp.Index -le 0)|$([int]$jp.Index -ge [int]$jp.Count - 1)" 'Newer and Older disabled as the old ones were (the first and the last recording)'
                Test-WsSame $today.old 0 'the old Newer, Older, Open its folder and its line are gone from below the floor'
                Test-WsSame "$($today.chev)|$($today.exp)" '1|true' 'one chevron, and the title says its menu is open'
                foreach ($it in @($o.items)) { if ([double]$it.h -lt 43.5) { throw "$($it.t) is $($it.h) px tall" } }
                [void](Invoke-StJs 'document.getElementById("st-mfolder").click();true'); Wait-StMs 200
                $o = Get-StPan; Test-WsSame $o.path $jp.Rec.Folder 'the folder''s path in the menu'
                [void](Invoke-StJs 'document.getElementById("st-mfolder").click();true')
                Send-StKey 'Escape'; Wait-StMs 200; $o = Get-StPan; if ($o.menu) { throw 'Escape did not close the menu' }; Test-WsSame $o.active 'st-floortitle' 'focus back on the title'
                [void](Invoke-StJs 'document.getElementById("st-floortitle").click();true'); Wait-StMs 150
                $bare = Invoke-WebJsBody $ep 'var W = document.getElementById("win").getBoundingClientRect(); return { x: W.right - 60, y: W.bottom - 120 };'
                Send-StPress $bare.x $bare.y; if ((Get-StPan).menu) { throw 'a press outside did not close the menu' }
                [void](Invoke-StJs "window.ClipStudioStages.panel.open('look');true"); [void](Invoke-StJs 'document.getElementById("st-floortitle").click();true'); Wait-StMs 200
                $o = Get-StPan; if (-not $o.menu -or $o.open) { throw "the title's menu with the panel: menu $($o.menu), panel $($o.open)" }
                $pl = Get-StPressPoint 'look'; Send-StPress $pl.x $pl.y; $o = Get-StPan; if ($o.menu -or -not $o.open) { throw "a section with the menu open: menu $($o.menu), panel $($o.open)" }
                Send-StKey 'Escape'; Wait-StMs 200
            }
            # slice 3b, ruling 1 (AMBER 12-01 5:56 am): 'Recording N of M' and the short line went from the header under the floor into the title's menu, above Newer, as words
            Check 'slice 3b, ruling 1: the title''s menu says the recording''s count (only when there is more than one, as the header did) and its short line above Newer, as plain words: not focusable, not pressable; the first Tab stop in the menu is still its first item' {
                [void](Invoke-StJs 'window.ClipStudioStages.panel.close();document.getElementById("st-floortitle").click();true'); Wait-StMs 200
                $o = Invoke-WebJsBody $ep 'var M = document.getElementById("st-titlemenu"), c = document.getElementById("st-mcount"), s = document.getElementById("st-msub"), kids = Array.prototype.slice.call(M.children), nw = document.getElementById("st-mnewer"); return { inMenu: M.contains(c) && M.contains(s), before: kids.indexOf(c) < kids.indexOf(nw) && kids.indexOf(s) < kids.indexOf(nw), c: c.textContent, cHidden: c.hidden, s: s.textContent, tags: c.tagName + s.tagName, tab: c.tabIndex + "|" + s.tabIndex, role: (c.getAttribute("role") || "") + (s.getAttribute("role") || ""), active: document.activeElement.id, short: window.ClipStudioStages.shortWords(String(window.ClipStudioStages.state.data.Rec.Sub).replace(/Hook cut/g, "Opening cut")) };'
                if (-not $o.inMenu -or -not $o.before) { throw "the count and the short line: in the menu $($o.inMenu), above Newer $($o.before)" }
                Test-WsSame $o.s $o.short 'the short line, as the header said it'; if (-not $o.s) { throw 'no short line is said' }
                if ([int]$jp.Count -gt 1) { Test-WsSame "$($o.cHidden)|$($o.c)" "False|Recording $([int]$jp.Index + 1) of $([int]$jp.Count)" 'the count' } else { Test-WsSame $o.cHidden $true 'no count with one recording (the header said none)' }
                Test-WsSame "$($o.tags)|$($o.tab)|$($o.role)" 'PP|-1|-1|' 'plain words: paragraphs, out of the Tab order, no role'
                Test-WsSame $o.active $(if ([int]$jp.Index -gt 0) { 'st-mnewer' } elseif ([int]$jp.Index -lt [int]$jp.Count - 1) { 'st-molder' } else { 'st-mfolder' }) 'focus on the menu''s first item that can be pressed'
                [void]$wsNotes.Add("ruling 1, the menu's words: '$(if (-not $o.cHidden) { $o.c })' '$($o.s)'")
                Send-StKey 'Escape'; Wait-StMs 200
            }
            # slice 3b, ruling 3: the rail's two chips ('Yours next run', 'Waits for you': the route's Rail[].Extra) are in that stage's desk, reached from the floor
            Check 'slice 3b, ruling 3: each stage''s rail chip (Yours next run, Waits for you) is in that stage''s desk, opened from the floor (its section pressed, About this stage); a stage with none shows none' {
                $jr = Get-WsJson $wp '/api/stages'; $seen = @()
                foreach ($r in @($jr.Rail)) {
                    $o = Invoke-WebJsBody $ep ('var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }; var S = window.ClipStudioStages; S.panel.close(); await w(100); document.querySelector("#st-scene .st-press[data-key=' + $r.Id + ']").dispatchEvent(new MouseEvent("click", { bubbles: true })); await w(200); document.getElementById("st-about").click();' +
                        ' for (var i = 0; i < 80 && !(document.getElementById("st-panel").contains(document.getElementById("st-desk")) && document.getElementById("st-desktitle") && S.state.data.Desk && S.state.data.Desk.Stage === "' + $r.Id + '"); i++) { await w(100); } await w(300);' +
                        ' var x = document.getElementById("st-deskextra"); var o = { x: x ? x.textContent : "", inDesk: x ? document.getElementById("st-desk").contains(x) : false, desk: document.getElementById("st-desktitle").textContent }; S.panel.close(); return o;')
                    Test-WsSame $o.x ([string]$r.Extra) "the chip in the $($r.Id) desk ($($o.desk))"
                    if ($r.Extra) { if (-not $o.inDesk) { throw "the $($r.Id) chip is not in its desk" }; $seen += "$($r.Id): $($r.Extra)" }
                }
                # the recording has no chip of its own: one is made through the desk's own control (Who works on it -> You, the page's POST to the test's seats file), its
                # chip read in the desk against the route, and the seat put back as it was
                if (-not $seen.Count) {
                    foreach ($r in @($jr.Rail)) {
                        $o = Invoke-WebJsBody $ep ('var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }; var S = window.ClipStudioStages; S.panel.close(); await w(100); document.querySelector("#st-scene .st-press[data-key=' + $r.Id + ']").dispatchEvent(new MouseEvent("click", { bubbles: true })); await w(200); document.getElementById("st-about").click();' +
                            ' for (var i = 0; i < 80 && !(document.getElementById("st-desktitle") && S.state.data.Desk && S.state.data.Desk.Stage === "' + $r.Id + '"); i++) { await w(100); } await w(300);' +
                            ' var seg = document.getElementById("st-who"); if (!seg) { S.panel.close(); return { none: true }; } var radios = Array.prototype.slice.call(seg.querySelectorAll("[role=radio]")), on = radios.filter(function (b) { return b.getAttribute("aria-checked") === "true"; })[0], you = radios.filter(function (b) { return b.textContent === "You"; })[0];' +
                            ' if (!you || you === on) { S.panel.close(); return { none: true }; } var was = on ? on.textContent : ""; you.click(); for (i = 0; i < 80 && !document.getElementById("st-deskextra"); i++) { await w(100); } await w(300);' +
                            ' var x = document.getElementById("st-deskextra"); var got = x ? x.textContent : "", inDesk = x ? document.getElementById("st-desk").contains(x) : false, route = (S.state.data.Rail.filter(function (q) { return q.Id === "' + $r.Id + '"; })[0] || {}).Extra || "";' +
                            ' var back = Array.prototype.filter.call(document.querySelectorAll("#st-who [role=radio]"), function (b) { return b.textContent === was; })[0]; if (back) { back.click(); } for (i = 0; i < 80 && document.getElementById("st-deskextra"); i++) { await w(100); } await w(300); var after = (S.state.data.Rail.filter(function (q) { return q.Id === "' + $r.Id + '"; })[0] || {}).Extra || ""; S.panel.close(); return { got: got, inDesk: inDesk, route: route, was: was, after: after };')
                        if ($o.none) { continue }
                        $jr2 = Get-WsJson $wp '/api/stages'; Test-WsSame ([string]@($jr2.Rail | Where-Object { $_.Id -eq $r.Id })[0].Extra) ([string]$r.Extra) "the $($r.Id) seat put back ($($o.was))"
                        if (-not $o.route) { continue }
                        Test-WsSame $o.got $o.route "the chip in the $($r.Id) desk once the seat is yours"; if (-not $o.inDesk) { throw "the $($r.Id) chip is not in its desk" }
                        $seen += "$($r.Id): '$($o.got)' once Who works on it was set to You (then put back to $($o.was))"; break
                    }
                }
                if (-not $seen.Count) { throw 'no stage''s chip could be shown on this recording, not even by making a seat yours' }
                [void]$wsNotes.Add("ruling 3, the rail's chips in their desks: $(if ($seen.Count) { $seen -join '; ' } else { 'NONE on this recording (each desk shows none, checked)' })")
            }
            # slice 3b, ruling 7: where the held-back moments and each stage's fact lines are reached from the floor (which presses): the stage's section, About this stage, its desk
            Check 'slice 3b, ruling 7: each stage''s fact lines (the rail''s Head and Sub) are in its desk, reached by pressing its section and About this stage; every held-back moment (by its title) is in the Story desk reached the same way' {
                $jr = Get-WsJson $wp '/api/stages'; $where = @(); $miss = @()
                $heldNames = @($jr.Rows | Where-Object { $_.Kind -eq 'held' } | ForEach-Object { ([string]$_.Name -replace 'Hook cut', 'Opening cut') })
                foreach ($r in @($jr.Rail)) {
                    $o = Invoke-WebJsBody $ep ('var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }; var S = window.ClipStudioStages; S.panel.close(); await w(100); document.querySelector("#st-scene .st-press[data-key=' + $r.Id + ']").dispatchEvent(new MouseEvent("click", { bubbles: true })); await w(200);' +
                        ' var pk = S.panel.state().key; document.getElementById("st-about").click();' +
                        ' for (var i = 0; i < 80 && !(document.getElementById("st-panel").contains(document.getElementById("st-desk")) && document.getElementById("st-desktitle") && S.state.data.Desk && S.state.data.Desk.Stage === "' + $r.Id + '"); i++) { await w(100); } await w(300);' +
                        ' var D = document.getElementById("st-desk"), facts = Array.prototype.map.call(D.querySelectorAll(".st-deskfact"), function (p) { return p.textContent; }); var o = { pk: pk, inPanel: document.getElementById("st-panel").contains(D), text: D.textContent, facts: facts }; S.panel.close(); return o;')
                    if ($o.pk -ne $r.Id -or -not $o.inPanel) { throw "$($r.Id): its press opened '$($o.pk)', its desk in the panel $($o.inPanel)" }
                    $low = ([string]$o.text).ToLowerInvariant()
                    foreach ($f in @([string]$r.Head, [string]$r.Sub)) {
                        $fw = ($f -replace 'Hook cut', 'Opening cut').Trim(); if (-not $fw) { continue }
                        if ($low.IndexOf($fw.ToLowerInvariant(), [StringComparison]::Ordinal) -lt 0) { $miss += "$($r.Id): '$fw'" }
                        else { $where += "$($r.Id) '$fw' $(if (@($o.facts) -contains $fw) { 'under the desk''s Did line (said there for this ruling)' } else { 'in the desk''s Did line' })" }
                    }
                    if ($r.Id -eq 'story') { foreach ($h in $heldNames) { if (([string]$o.text).IndexOf($h, [StringComparison]::Ordinal) -lt 0) { $miss += "story: the held-back moment '$h'" } } }
                }
                if ($miss.Count) { throw "reached nowhere from the floor: $($miss -join '; ')" }
                if (-not $heldNames.Count) { throw 'no held-back moment on this recording to prove it with' }
                [void]$wsNotes.Add("ruling 7, held-back moments: $($heldNames.Count), each in the Story desk (press Story, About this stage); fact lines: $($where -join '; ')")
            }
            # slice 3b, ruling 8 (proof before the removal): each kind of Needs-you item's button is reached from the floor. stopped ('Open clip', Do clip): its clip's row in
            # its section's panel, the card, Open clip -> that clip's view. story and seat ('Open the desk', Do desk): the stage's section, About this stage -> that desk (a
            # seat item's clip is one of the desk's picker). ready ('Watch in the Library', Do made): the clip's row at Post, the card, Open clip, the clip view's own
            # 'Watch it in the Library' -> the Library. A kind the recording has no item of is proven on the route with the recording's own rows, and said.
            Check 'slice 3b, ruling 8: every kind of Needs-you item''s button (stopped, story, seat, ready) is reached from the floor, each pressed through to where it leads' {
                $jn = Get-WsJson $wp '/api/stages'; $said = @()
                $goDesk = { param($stage) Invoke-WebJsBody $ep ('var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }; var S = window.ClipStudioStages; S.panel.close(); await w(100); document.querySelector("#st-scene .st-press[data-key=' + $stage + ']").dispatchEvent(new MouseEvent("click", { bubbles: true })); await w(200); document.getElementById("st-about").click();' +
                    ' for (var i = 0; i < 80 && !(document.getElementById("st-panel").contains(document.getElementById("st-desk")) && document.getElementById("st-desktitle") && S.state.data.Desk && S.state.data.Desk.Stage === "' + $stage + '"); i++) { await w(100); } await w(300);' +
                    ' var o = { stage: S.state.data.Desk.Stage, title: document.getElementById("st-desktitle").textContent, inPanel: document.getElementById("st-panel").contains(document.getElementById("st-desk")), pick: Array.prototype.map.call(document.querySelectorAll("#st-desk .st-pick [role=radio]"), function (b) { return b.textContent; }) }; S.panel.close(); return o;') }
                $goClip = { param($key) $kq = ConvertTo-Json -Compress -InputObject ([string]$key); Invoke-WebJsBody $ep ('var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }; var S = window.ClipStudioStages, row = S.state.data.Rows.filter(function (x) { return x.Key === ' + $kq + '; })[0]; if (!row) { return { err: "no row" }; } S.panel.close(); await w(100);' +
                    ' document.querySelector("#st-scene .st-press[data-key=" + row.Stage + "]").dispatchEvent(new MouseEvent("click", { bubbles: true })); await w(200); var b = Array.prototype.filter.call(document.querySelectorAll("#st-panlist .st-panrow"), function (x) { return x.getAttribute("data-key") === ' + $kq + '; })[0]; if (!b) { return { err: "not in the " + row.Stage + " panel" }; } b.click(); await w(200);' +
                    ' document.getElementById("st-cardopen").click(); for (var i = 0; i < 150 && (document.getElementById("st-clip").hidden || !document.getElementById("st-cliptitle")); i++) { await w(100); } await w(300); var n = document.getElementById("st-clipmain");' +
                    ' return { stage: row.Stage, title: (document.getElementById("st-cliptitle") || {}).textContent || "", shown: !document.getElementById("st-clip").hidden, next: n ? n.textContent.trim() : "", view: S.state.view, pan: JSON.stringify(S.panel.state()) };') }
                # the clip view's way back, pressed ONCE (as soon as the view is drawn, while a reload of the clip may still be on its way), then 1.5 s for any late answer to land
                $back = { $bk = Invoke-WebJsBody $ep 'var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages; for (var i = 0; i < 100 && S.state.view === "clip" && document.getElementById("st-clip").hidden; i++) { await w(100); } var pressed = 0; if (!document.getElementById("st-clip").hidden) { pressed = 1; document.getElementById("st-back").click(); for (i = 0; i < 100 && (document.getElementById("st-floor").hidden || S.state.view !== "rec"); i++) { await w(100); } for (i = 0; i < 60 && document.getElementById("st-panel").hidden; i++) { await w(100); } await w(1500); } var o = { view: S.state.view, floor: !document.getElementById("st-floor").hidden, clip: !document.getElementById("st-clip").hidden, pressed: pressed }; S.panel.close(); return o;'; if ($bk.view -ne 'rec' -or -not $bk.floor -or $bk.clip) { throw "not back on the floor after ONE press of the way back (view $($bk.view), floor $($bk.floor), clip view $($bk.clip))" } }
                foreach ($kind in 'stopped', 'story', 'seat', 'ready') {
                    $items = @($jn.Needs.Items | Where-Object { $_.Kind -eq $kind })
                    if ($kind -eq 'stopped') {
                        $keys = @($items | ForEach-Object { [string]$_.Button.Clip }); $how = 'its items'
                        if (-not $keys.Count) { $keys = @(@($jn.Rows | Where-Object { $_.Kind -eq 'clip' -and $_.Counted })[0].Key); $how = 'NO ITEM on this recording: the route on the first clip row' }
                        foreach ($k in $keys) { $cj = Get-WsJson $wp ("/api/stages/clip?rec=$refQ&clip=" + [Uri]::EscapeDataString($k)); $o = & $goClip $k; if ($o.err -or -not $o.shown) { throw "stopped $k : $($o.err) shown $($o.shown) (view $($o.view), panel $($o.pan))" }; Test-WsSame $o.title ([string]$cj.Name) "stopped $k : its clip view"; & $back }
                        $said += "stopped ($how, $($keys.Count)): row in its section's panel, card, Open clip, the clip view"
                    } elseif ($kind -in 'story', 'seat') {
                        $stages = @($items | ForEach-Object { [string]$_.Button.Stage } | Select-Object -Unique); $how = 'its items'
                        if (-not $stages.Count) { $stages = @($(if ($kind -eq 'story') { 'story' } else { @($jn.Rail | ForEach-Object { [string]$_.Id }) })); $how = 'NO ITEM on this recording: the route on ' + $(if ($kind -eq 'story') { 'Story' } else { 'every stage' }) }
                        foreach ($sg in $stages) {
                            $o = & $goDesk $sg; if ($o.stage -ne $sg -or -not $o.inPanel) { throw "$kind $sg : the desk opened is $($o.stage), in the panel $($o.inPanel)" }
                            foreach ($it in @($items | Where-Object { [string]$_.Button.Stage -eq $sg -and $_.Button.Clip })) {
                                $nm = [string]@($jn.Rows | Where-Object { $_.Key -ceq [string]$it.Button.Clip })[0].Name; if (@($o.pick) -notcontains $nm) { throw "$kind $sg : the item's clip '$nm' is not in the desk's picker ($(@($o.pick) -join ' | '))" }
                            }
                        }
                        $said += "$kind ($how): $($stages -join ', '): section, About this stage, the desk"
                    } else {
                        $keys = @($items | ForEach-Object { [string]$_.Button.Clip }); $how = 'its items'
                        if (-not $keys.Count) { $keys = @(@($jn.Rows | Where-Object { $_.Kind -eq 'clip' -and $_.Counted -and $_.Still })[0].Key); $how = 'NO ITEM on this recording: the route on the first clip row with a finished file' }
                        foreach ($k in $keys) {
                            $o = & $goClip $k; if ($o.err -or -not $o.shown) { throw "ready $k : $($o.err) shown $($o.shown)" }
                            Test-WsSame $o.next 'Watch it in the Library' "ready $k : the clip view's own button"
                            [void](Invoke-StJs 'document.getElementById("st-clipmain").click();true')
                            if (-not (Wait-WebJs $ep "!!document.getElementById('page-library') && !document.getElementById('page-library').hidden && document.getElementById('page-stages').hidden" 15000)) { throw "ready $k : the Library did not open" }
                            [void](Invoke-StJs 'ClipStudio.showPage("stages", {}); true'); [void](Wait-WebJs $ep '!document.getElementById("page-stages").hidden' 10000); Wait-StMs 800; & $back
                        }
                        $said += "ready ($how, $($keys.Count)): row at $($o.stage), card, Open clip, Watch it in the Library, the Library"
                    }
                }
                [void]$wsNotes.Add("ruling 8, the Needs-you items' buttons from the floor: $($said -join '; '); the clip view's way back pressed once each time")
            }
            # ---------- an answer that lands after he moved on (12-01): a clip's load never opens the clip view after he chose something else ----------
            # The page's own reads are held in the browser (window.fetch wrapped: an answer whose address starts with the held one waits until it is released), so the order is
            # fixed: he acts while the read is on its way, then the answer lands. S.load(true) is exactly what the 3 s watch calls when the page changed (watch(), page.js):
            # on the clip view it reads the stages, then the clip again.
            $raceJs = @'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages, real = window.fetch, held = [], pat = '';
var byId = function (id) { return document.getElementById(id); };
async function until(f, n) { for (var i = 0; i < (n || 100) && !f(); i++) { await w(100); } return !!f(); }
var row = S.state.data.Rows.filter(function (x) { return x.Kind === 'clip' && x.Counted && S.floor.outlines[x.Stage]; })[0];
if (!row) { return { err: 'no clip row in a section' }; }
var other = Object.keys(S.floor.outlines).filter(function (k) { return k !== row.Stage; })[0];
window.fetch = function (u, o) { var p = real.call(window, u, o); if (pat && String(u).indexOf(pat) === 0) { return new Promise(function (res) { held.push(function () { res(p); }); }); } return p; };
function release() { pat = ''; held.splice(0).forEach(function (f) { f(); }); }
function press(k) { document.querySelector('#st-scene .st-press[data-key=' + k + ']').dispatchEvent(new MouseEvent('click', { bubbles: true })); }
async function toCard() { S.panel.close(); await w(100); press(row.Stage); await w(200); var b = Array.prototype.filter.call(document.querySelectorAll('#st-panlist .st-panrow'), function (x) { return x.getAttribute('data-key') === row.Key; })[0]; b.click(); await w(200); }
async function toClip() { await toCard(); byId('st-cardopen').click(); return until(function () { return S.state.view === 'clip' && !byId('st-clip').hidden && !!byId('st-cliptitle'); }, 150); }
function seen() { var a = document.activeElement, p = S.panel.state(); return { view: S.state.view, floor: !byId('st-floor').hidden, clip: !byId('st-clip').hidden, open: p.open, key: p.key, mode: p.mode, deskIn: byId('st-panel').contains(byId('st-desk')), active: a ? (a.getAttribute('data-key') || a.id || '') : '', inPage: !!(a && byId('page-stages').contains(a)), held: held.length }; }
var out = { row: row.Key, stage: row.Stage, other: other };
try {
/*SCENARIO*/
} finally {
  window.fetch = real; release(); await w(300);
  if (!byId('page-stages') || byId('page-stages').hidden) { ClipStudio.showPage('stages', {}); await until(function () { return !byId('page-stages').hidden; }); await w(800); }
  if (S.state.view === 'clip') { await until(function () { return !byId('st-clip').hidden; }); if (byId('st-back')) { byId('st-back').click(); } await until(function () { return S.state.view === 'rec' && !byId('st-floor').hidden; }); await w(1500); }
  S.panel.close();
}
return out;
'@
            function Invoke-StRace([string]$Scenario) { $o = Invoke-WebJsBody $ep ($raceJs.Replace('/*SCENARIO*/', $Scenario)) 120000; if ($o.err) { throw $o.err }; return $o }
            function Test-StOnFloor($s, [string]$what, [string]$key, [string]$mode, [string]$active) {
                if ($s.view -ne 'rec' -or -not $s.floor -or $s.clip) { throw "$what : view $($s.view), floor shown $($s.floor), clip view shown $($s.clip) (the late answer opened the clip view)" }
                if ($key) { Test-WsSame "$($s.open)|$($s.key)|$($s.mode)" "True|$key|$mode" "$what : the panel" } else { if ($s.open) { throw "$what : a panel is open ($($s.key))" } }
                if ($active) { Test-WsSame $s.active $active "$what : focus" }
            }
            $backJs = 'if (!(await toClip())) { return { err: "the clip view did not open" }; } pat = "/api/stages/clip?"; S.load(true); if (!(await until(function () { return held.length > 0; }))) { return { err: "the reload of the clip was not held" }; }' +
                ' __PRESS__; await until(function () { return S.state.view === "rec" && !byId("st-floor").hidden && S.panel.state().open; }); out.before = seen(); release(); await w(1500); out.after = seen();'
            Check 'a reload of the clip still on its way when the clip view''s way back is pressed (ONE press) never opens the view again: the floor stays, the clip''s section''s panel open, focus on its row' {
                $o = Invoke-StRace $backJs.Replace('__PRESS__', 'byId("st-back").click()')
                Test-WsSame $o.before.held 1 'the clip''s reload held while back was pressed'
                Test-StOnFloor $o.after 'after the late answer' $o.stage 'list' $o.row
            }
            Check 'the same with Escape on the clip view: the late reload never opens it again; the panel open on the clip''s row' {
                $o = Invoke-StRace $backJs.Replace('__PRESS__', 'document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }))')
                Test-WsSame $o.before.held 1 'the clip''s reload held while Escape was pressed'
                Test-StOnFloor $o.after 'after the late answer' $o.stage 'list' $o.row
            }
            Check 'the same with a desk opened from the clip view (a desk act, openDesk) while the reload is on its way: the desk stays in its panel, the clip view does not come back' {
                $o = Invoke-StRace ('if (!(await toClip())) { return { err: "the clip view did not open" }; } pat = "/api/stages/clip?"; S.load(true); if (!(await until(function () { return held.length > 0; }))) { return { err: "the reload of the clip was not held" }; }' +
                    ' S.openDesk(row.Stage); await until(function () { return S.state.view === "rec" && S.panel.state().mode === "desk"; }); await w(800); out.before = seen(); release(); await w(1500); out.after = seen();')
                Test-StOnFloor $o.after 'after the late answer' $o.stage 'desk' ''
                if (-not $o.after.deskIn) { throw 'the desk is not in the panel' }
            }
            Check 'Open clip pressed, then another section pressed before the clip came: the late clip never covers the floor; the section he pressed last stays open' {
                $o = Invoke-StRace ('await toCard(); pat = "/api/stages/clip?"; byId("st-cardopen").click(); if (!(await until(function () { return held.length > 0; }))) { return { err: "the clip was not held" }; }' +
                    ' press(other); await until(function () { return S.panel.state().open; }); out.before = seen(); release(); await w(1500); out.after = seen();')
                Test-StOnFloor $o.after 'after the late answer' $o.other 'list' ''
            }
            Check 'a desk still loading when its panel is closed (About this stage, then the section pressed again): the panel stays closed, the desk out of the page, focus on the section' {
                $o = Invoke-StRace ('S.panel.close(); await w(100); press(row.Stage); await w(200); pat = "/api/stages?"; byId("st-about").click(); if (!(await until(function () { return held.length > 0; }))) { return { err: "the desk''s read was not held" }; }' +
                    ' press(row.Stage); await w(200); out.before = seen(); release(); await w(1500); out.after = seen();')
                Test-StOnFloor $o.after 'after the late answer' '' '' $o.stage
                if ($o.after.deskIn) { throw 'the desk came back into the panel' }
            }
            Check 'a desk still loading when another section is pressed: that section''s rows stay, the desk does not come back' {
                $o = Invoke-StRace ('S.panel.close(); await w(100); press(row.Stage); await w(200); pat = "/api/stages?"; byId("st-about").click(); if (!(await until(function () { return held.length > 0; }))) { return { err: "the desk''s read was not held" }; }' +
                    ' press(other); await w(200); out.before = seen(); release(); await w(1500); out.after = seen();')
                Test-StOnFloor $o.after 'after the late answer' $o.other 'list' ''
                if ($o.after.deskIn) { throw 'the desk came back into the panel' }
            }
            Check 'leaving the page while the way back''s read is on its way: nothing on the hidden page takes the focus; back on Stages the floor with the clip''s section''s panel open (no clip view)' {
                $o = Invoke-StRace ('if (!(await toClip())) { return { err: "the clip view did not open" }; } pat = "/api/stages?"; byId("st-back").click(); if (!(await until(function () { return held.length > 0; }))) { return { err: "the way back''s read was not held" }; }' +
                    ' ClipStudio.showPage("library", {}); await until(function () { var l = byId("page-library"); return !!l && !l.hidden; }, 150); release(); await w(1500); out.away = seen();' +
                    ' ClipStudio.showPage("stages", {}); await until(function () { return !byId("page-stages").hidden; }); await w(2000); out.after = seen();')
                if ($o.away.inPage) { throw "the focus went to '$($o.away.active)' on the hidden Stages page" }
                Test-StOnFloor $o.after 'back on Stages' $o.stage 'list' ''
            }
            Check 'leaving the page while a clip is still opening (Open clip, then the Library): back on Stages the page is one whole screen (the floor, or the clip view he asked for), never both or neither' {
                $o = Invoke-StRace ('await toCard(); pat = "/api/stages/clip?"; byId("st-cardopen").click(); if (!(await until(function () { return held.length > 0; }))) { return { err: "the clip was not held" }; }' +
                    ' ClipStudio.showPage("library", {}); await until(function () { var l = byId("page-library"); return !!l && !l.hidden; }, 150); release(); await w(1500); out.away = seen();' +
                    ' ClipStudio.showPage("stages", {}); await until(function () { return !byId("page-stages").hidden; }); await w(2500); out.after = seen();')
                if ($o.away.inPage) { throw "the focus went to '$($o.away.active)' on the hidden Stages page" }
                $a = $o.after; $one = ($a.view -eq 'clip' -and $a.clip -and -not $a.floor) -or ($a.view -eq 'rec' -and $a.floor -and -not $a.clip)
                if (-not $one) { throw "back on Stages: view $($a.view), floor $($a.floor), clip view $($a.clip)" }
                [void]$wsNotes.Add("a clip still opening when the page was left: back on Stages the $(if ($a.view -eq 'clip') { 'clip view he asked for' } else { 'floor' })")
            }
            # ---------- how a job ended (AMBER 12-01 8:46 am, item 2) ----------
            # The last line stays beside the gold chip once the job ends. A plain line (Done., the engine's result line) goes at his next press on the floor (a section or the bare
            # floor) made while he sees it; an error line or 'could not start' is his red (--bad), a button, and goes only when it is pressed or the job is started again. The
            # test page's jobs (Tests\Web-Stages-Standin.ps1, as the gold actions' check uses them): handon ends done with the stand-in's result line; rest is refused by the
            # route (409 'No run is waiting after Story.': could not start). A job that fails is the job view the server sends for one (State failed, no result), put in place of
            # the job's last answer by the test (window.fetch wrapped). No job runs on real data.
            $jobSetup = @'
if (!window.__stJob) {
  var J = { real: window.fetch, fail: false }, byId = function (id) { return document.getElementById(id); };
  window.fetch = function (u, o) { var p = J.real.call(window, u, o); if (J.fail && String(u).indexOf('/api/jobs/status?') === 0) { return p.then(function (r) { return r.clone().json().then(function (j) { if (j.State === 'running') { return r; } return new Response(JSON.stringify({ Id: j.Id, State: 'failed', Seconds: j.Seconds }), { status: 200, headers: { 'Content-Type': 'application/json' } }); }, function () { return r; }); }); } return p; };
  J.line = function () {
    var s = byId('st-status'), b = s.querySelector('button'), e = b || s, r = e.getBoundingClientRect(), cs = getComputedStyle(e), q = byId('st-goldchip').getBoundingClientRect(), a = document.activeElement, jm = window.ClipStudioStages.state.jobs.main;
    return { there: !s.hidden, shown: !s.hidden && getComputedStyle(byId('st-goldrow')).visibility === 'visible' && r.width > 0, t: s.textContent, bad: s.classList.contains('bad'), color: cs.color, bgRed: getComputedStyle(document.documentElement).getPropertyValue('--bad').trim(),
      press: !!b, h: r.height, w: r.width, name: b ? (b.getAttribute('aria-label') || b.textContent) : '', tab: b ? b.tabIndex : -1, role: s.getAttribute('role'), live: s.getAttribute('aria-live'), left: r.right <= q.left + 0.5, mid: Math.abs((r.top + r.bottom) / 2 - (q.top + q.bottom) / 2),
      lines: Math.round((r.height - parseFloat(cs.paddingTop) - parseFloat(cs.paddingBottom) - parseFloat(cs.borderTopWidth) - parseFloat(cs.borderBottomWidth)) / parseFloat(cs.lineHeight)), cut: e.scrollWidth > e.clientWidth + 1 || cs.textOverflow === 'ellipsis',
      running: !!(jm && jm.running), active: a ? (a.id || a.className || a.tagName) : '', cx: (r.left + r.right) / 2, cy: (r.top + r.bottom) / 2,
      fs: cs.fontSize, lh: cs.lineHeight, fw: cs.fontWeight, ff: cs.fontFamily, ffLine: getComputedStyle(s).fontFamily };
  };
  window.__stJob = J;
}
return 1;
'@
            $stMains = @{ rest = '{"Text":"Hand on to the Editor","Do":"rest","Tip":"x"}'; handon = '{"Text":"Hand on to the Designer","Do":"handon","Tip":"x"}' }
            function Get-StJob { return (Invoke-WebJsBody $ep 'return window.__stJob.line();') }
            function Start-StJob([string]$Do) { [void](Invoke-StJs "(function(){var S=window.ClipStudioStages;S.state.data.Main=$($stMains[$Do]);document.getElementById('st-main').click();return true;})()") }
            function Wait-StJobEnd { if (-not (Wait-WebJs $ep '!(window.ClipStudioStages.state.jobs.main && window.ClipStudioStages.state.jobs.main.running) && !document.getElementById("st-main").disabled && !document.getElementById("st-status").hidden && document.getElementById("st-status").textContent.indexOf("Started.") !== 0' 30000)) { throw "the job did not end: '$((Get-StJob).t)'" }; Wait-StMs 300 }
            function Reset-StFloor { [void](Invoke-StJs 'ClipStudio.showPage("stages", {}); true'); [void](Wait-WebJs $ep '!document.getElementById("page-stages").hidden && !document.getElementById("st-floor").hidden && !document.getElementById("st-main").disabled' 20000); [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 300; [void](Invoke-WebJsBody $ep $jobSetup) }
            function Get-StBare { return (Invoke-WebJsBody $ep 'var W = document.getElementById("win").getBoundingClientRect(), x = W.right - 60, y = W.bottom - 140, e = document.elementFromPoint(x, y); return { x: x, y: y, ok: !!e && document.getElementById("st-floor").contains(e) && !(e.classList && e.classList.contains("st-press")) && !e.closest("#st-goldrow, #st-panel, #st-titlemenu, #st-floortitle") };') }
            function Save-StShot([string]$Name) { if ($env:CLIPSTUDIO_WEB_STAGES_SHOTS) { Save-WebShot $ep (Join-Path $env:CLIPSTUDIO_WEB_STAGES_SHOTS $Name) } }
            $plainText = 'rgb(242, 241, 236)'
            try {
                [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 860; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep 'innerWidth === 1448' 5000); Wait-StMs 300
                Check 'item 2: a job that ends well keeps its last line beside the gold chip (the engine''s words, the text colour, whole, the live region kept) until his next press on the bare floor; another run''s line goes at a press on a section' {
                    Reset-StFloor; $bare = Get-StBare; if (-not $bare.ok) { throw "the bare-floor point is not bare: $($bare | ConvertTo-Json -Compress)" }
                    Start-StJob 'handon'; Wait-StJobEnd; $a = Get-StJob
                    if (-not $a.shown -or $a.bad -or $a.press) { throw "the end line: shown $($a.shown), red $($a.bad), a button $($a.press): '$($a.t)'" }
                    Test-WsSame $a.t 'stand-in: nothing was made' 'the end line (the result line the stand-in job wrote)'
                    Test-WsSame $a.color $plainText 'the plain line in the text colour'
                    Test-WsSame "$($a.role)|$($a.live)" 'status|polite' 'the live region kept'
                    if (-not $a.left -or [double]$a.mid -gt 1 -or $a.cut) { throw "the end line: left of the chip $($a.left), centre off $($a.mid) px, cut $($a.cut)" }
                    Save-StShot 'item2-job-done-1448x860-testpage-standin.png'
                    Send-StPress $bare.x $bare.y; Wait-StMs 300; $b = Get-StJob; if ($b.there) { throw "the plain end line stayed after a press on the bare floor: '$($b.t)'" }
                    Start-StJob 'handon'; Wait-StJobEnd; $pc = Get-StPressPoint 'cut'; Send-StPress $pc.x $pc.y; Wait-StMs 300; $c = Get-StJob
                    if ($c.there) { throw "the plain end line stayed after a press on a section: '$($c.t)'" }
                    [void]$wsNotes.Add("item 2, a job that ended well: '$($a.t)' beside the chip on $($a.lines) line(s), $($a.color), gone at a press on the bare floor and at a press on a section")
                }
                Check 'item 2: a job that fails: its line is his red (--bad), stays through a press on the bare floor, is a button (44 px tall, in the Tab order, its own words its name), and goes when it is pressed (Enter); focus then on the gold button' {
                    Reset-StFloor; $bare = Get-StBare
                    [void](Invoke-StJs 'window.__stJob.fail = true; true')
                    try { Start-StJob 'handon'; Wait-StJobEnd } finally { [void](Invoke-StJs 'window.__stJob.fail = false; true') }
                    $a = Get-StJob
                    if (-not $a.shown -or -not $a.bad -or -not $a.press) { throw "the error line: shown $($a.shown), red $($a.bad), a button $($a.press): '$($a.t)'" }
                    Test-WsSame $a.t 'It stopped with an error. Nothing that was there has been lost.' 'the error line (the page''s own words for a failed job with no result)'
                    Test-WsSame $a.color 'rgb(255, 59, 48)' 'his red'; Test-WsSame ([string]$a.bgRed).ToLowerInvariant() '#ff3b30' 'the theme''s --bad (the red the where-line uses)'
                    if ([double]$a.h -lt 43.5) { throw "the error line is $($a.h) px tall" }
                    Test-WsSame "$($a.name)|$($a.tab)" "$($a.t)|0" 'its name (its own words) and its place in the Tab order'
                    Test-WsSame "$($a.role)|$($a.live)" 'status|polite' 'the live region kept'
                    if (-not $a.left -or $a.cut) { throw "the error line: left of the chip $($a.left), cut $($a.cut)" }
                    Save-StShot 'item2-job-error-1448x860-testpage-failed.png'
                    Send-StPress $bare.x $bare.y; Wait-StMs 300; $b = Get-StJob; if (-not $b.shown) { throw 'the error line went at a press on the bare floor' }
                    [void](Invoke-StJs 'document.querySelector("#st-status button").focus(); true'); Send-StKey 'Enter'; Wait-StMs 300; $c = Get-StJob
                    if ($c.there) { throw "the error line stayed after Enter on it: '$($c.t)'" }
                    Test-WsSame $c.active 'st-main' 'focus on the gold button after the line went'
                    [void]$wsNotes.Add("item 2, a failed job: '$($a.t)' in $($a.color), $([Math]::Round([double]$a.h, 1)) px tall, $($a.lines) line(s); stayed through a floor press, went at Enter on it")
                }
                # (D) AMBER 12-01 12:33 pm, (D2) AMBER 12-01 1:53 pm: his red in the condensed face is the card's red line (.st-cardv.red): 17 on 20, normal weight, read
                # from a card as drawn at each size; its own face (the status line's) kept. His red in the mono face, the panel head's (.st-panstate.red), stays 15 px medium
                Check '(D2): the error line beside the gold chip is drawn as the card''s red line (17 on 20, normal), its own face, at 1448 x 860 and 1500 x 950: one line (never cut), 44 px tall, left of the chip; the panel head''s red line stays 15 px medium' {
                    $pst = Invoke-WebJsBody $ep 'var out = null; Array.prototype.forEach.call(document.styleSheets, function (sh) { var rs; try { rs = sh.cssRules; } catch (e) { return; } Array.prototype.forEach.call(rs || [], function (r) { if (r.selectorText === "#page-stages .st-panstate.red") { out = { fs: r.style.fontSize, lh: r.style.lineHeight, fw: r.style.fontWeight }; } }); }); return out;'
                    if (-not $pst) { throw 'the panel head''s red rule (#page-stages .st-panstate.red) was not found in the page''s style sheets' }
                    Test-WsSame "$($pst.fs)|$($pst.lh)|$($pst.fw)" '15px|19px|500' 'the panel head''s red rule (page.css), unchanged'
                    $seen = @()
                    try {
                        foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                            [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                            # the card's red line as drawn: the first counted clip whose card shows its Where in red
                            $ref = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages, out = null;
var rows = S.state.data.Rows.filter(function (x) { return x.Kind === 'clip' && x.Counted; });
for (var i = 0; i < rows.length && !out; i++) {
  S.panel.close(); await w(50); S.panel.open(rows[i].Stage); S.panel.card(rows[i].Key); await w(150);
  var v = document.querySelector('#st-panel .st-cardv.red'); if (v && v.getBoundingClientRect().height > 0) { var c = getComputedStyle(v); out = { fs: c.fontSize, lh: c.lineHeight, fw: c.fontWeight }; }
}
S.panel.close(); return out;
'@)
                            if (-not $ref) { throw "$($sz[0]): no clip's card drew its red line (.st-cardv.red) to measure the error line by" }
                            Test-WsSame "$($ref.fs)|$($ref.lh)|$($ref.fw)" '17px|20px|400' "$($sz[0]): the card's red line as drawn"
                            Reset-StFloor
                            [void](Invoke-StJs 'window.__stJob.fail = true; true')
                            try { Start-StJob 'handon'; Wait-StJobEnd } finally { [void](Invoke-StJs 'window.__stJob.fail = false; true') }
                            $a = Get-StJob
                            if (-not $a.shown -or -not $a.bad -or -not $a.press) { throw "$($sz[0]): the error line: shown $($a.shown), red $($a.bad), a button $($a.press): '$($a.t)'" }
                            Test-WsSame "$($a.fs)|$($a.lh)|$($a.fw)" "$($ref.fs)|$($ref.lh)|$($ref.fw)" "$($sz[0]): the error line's size, line height and weight (the card's red line, as drawn)"
                            Test-WsSame $a.ff $a.ffLine "$($sz[0]): the error line's face (the status line's own)"
                            if ([double]$a.h -lt 43.5) { throw "$($sz[0]): the error line is $($a.h) px tall" }
                            if (-not $a.left -or $a.cut -or [int]$a.lines -ne 1) { throw "$($sz[0]): the error line: left of the chip $($a.left), cut $($a.cut), $($a.lines) line(s)" }
                            Save-StShot "D2-error-line-$($sz[0])x$($sz[1])-testpage-failed.png"
                            $seen += "$($sz[0]): $($a.fs)/$($a.lh) weight $($a.fw), $([Math]::Round([double]$a.h, 1)) px tall, $($a.lines) line(s), $([Math]::Round([double]$a.w, 1)) px wide"
                            [void](Invoke-StJs 'document.querySelector("#st-status button").click(); true'); Wait-StMs 200
                        }
                    } finally { [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 860; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep 'innerWidth === 1448' 5000); Wait-StMs 300 }
                    [void]$wsNotes.Add("(D2) the error line as the card's red line as drawn ($($ref.fs)/$($ref.lh) weight $($ref.fw)); the panel head's red rule $($pst.fs)/$($pst.lh) weight $($pst.fw), unchanged: $($seen -join '; ')")
                }
                Check 'item 2: could not start (rest, refused by the route): the engine''s words in his red, stay through a press on the bare floor and on a section; go at a real press on the line, at Space on it, and when the job is started again' {
                    Reset-StFloor; $bare = Get-StBare
                    Start-StJob 'rest'; Wait-StJobEnd; $a = Get-StJob
                    if (-not $a.shown -or -not $a.bad -or -not $a.press) { throw "could not start: shown $($a.shown), red $($a.bad), a button $($a.press): '$($a.t)'" }
                    Test-WsSame $a.t 'No run is waiting after Story.' 'could not start (the route''s words)'
                    Test-WsSame $a.color 'rgb(255, 59, 48)' 'his red'
                    Send-StPress $bare.x $bare.y; Wait-StMs 300; if (-not (Get-StJob).shown) { throw 'could not start went at a press on the bare floor' }
                    $pc = Get-StPressPoint 'cut'; Send-StPress $pc.x $pc.y; Wait-StMs 300; Send-StKey 'Escape'; Wait-StMs 300
                    $b = Get-StJob; if (-not $b.shown) { throw "could not start went at a press on a section (there $($b.there))" }
                    Send-StPress $b.cx $b.cy; Wait-StMs 300; if ((Get-StJob).there) { throw 'could not start stayed after a press on it' }
                    Start-StJob 'rest'; Wait-StJobEnd; [void](Invoke-StJs 'document.querySelector("#st-status button").focus(); true'); Send-StKey 'Space'; Wait-StMs 300
                    if ((Get-StJob).there) { throw 'could not start stayed after Space on it' }
                    Start-StJob 'rest'; Wait-StJobEnd; if (-not (Get-StJob).bad) { throw 'could not start was not said the third time' }
                    Start-StJob 'handon'; Wait-StMs 150; $c = Get-StJob
                    if ($c.bad -or $c.t -eq 'No run is waiting after Story.') { throw "could not start stayed when the job was started again: '$($c.t)'" }
                    Wait-StJobEnd; Send-StPress $bare.x $bare.y; Wait-StMs 300
                    [void]$wsNotes.Add("item 2, could not start: '$($a.t)' in $($a.color); stayed through a floor press and a section's press; went at a press on it, at Space, and when started again ('$($c.t)')")
                }
                Check 'item 2: a job that ends, or fails, while a panel is open (the gold row hidden): its end line shows when the panel closes (the closing press does not take it); a plain one then goes at the next press on the floor, an error stays' {
                    Reset-StFloor; $bare = Get-StBare; $ax = @()
                    foreach ($fail in $false, $true) {
                        if ($fail) { [void](Invoke-StJs 'window.__stJob.fail = true; true') }
                        try {
                            Start-StJob 'handon'; $pl = Get-StPressPoint 'look'; Send-StPress $pl.x $pl.y; Wait-StMs 200
                            if (-not [bool](Invoke-StJs 'window.ClipStudioStages.panel.state().open')) { throw 'the panel did not open' }
                            Wait-StJobEnd
                        } finally { [void](Invoke-StJs 'window.__stJob.fail = false; true') }
                        $a = Get-StJob; if (-not $a.there -or $a.shown) { throw "fail $fail : while the panel is open, the line there $($a.there), seen $($a.shown)" }
                        # whether the live region is in the accessibility tree while the row is hidden (Chrome's own tree, read over the DevTools protocol)
                        try {
                            $doc = Invoke-WebCdp $ep 'DOM.getDocument' @{ depth = 0 }; $nid = (Invoke-WebCdp $ep 'DOM.querySelector' @{ nodeId = $doc.root.nodeId; selector = '#st-status' }).nodeId
                            $t = Invoke-WebCdp $ep 'Accessibility.getPartialAXTree' @{ nodeId = $nid; fetchRelatives = $false }; $n0 = @($t.nodes)[0]
                            $ax += "fail $fail : panel open, #st-status ignored $($n0.ignored)$(if ($n0.ignored) { ' (' + (@($n0.ignoredReasons | ForEach-Object { $_.name }) -join ', ') + ')' })"
                        } catch { $ax += "fail $fail : the tree could not be read ($($_.Exception.Message))" }
                        Send-StPress $bare.x $bare.y; Wait-StMs 300; $b = Get-StJob
                        if ([bool](Invoke-StJs 'window.ClipStudioStages.panel.state().open')) { throw "fail $fail : the press on the bare floor did not close the panel" }
                        if (-not $b.shown) { throw "fail $fail : the end line did not show when the panel closed (there $($b.there))" }
                        Test-WsSame $b.bad $fail "fail $fail : red"
                        Send-StPress $bare.x $bare.y; Wait-StMs 300; $c = Get-StJob
                        if ($fail) { if (-not $c.shown) { throw 'the error line went at a press on the floor' }; [void](Invoke-StJs 'document.querySelector("#st-status button").click(); true'); Wait-StMs 200 }
                        elseif ($c.there) { throw "the plain end line stayed after the next press on the floor: '$($c.t)'" }
                    }
                    [void]$wsNotes.Add("item 2, ended while a panel was open: shown when it closed; the live region while the row is hidden: $($ax -join '; ')")
                }
            } finally { [void](Invoke-StJs 'if (window.__stJob) { window.fetch = window.__stJob.real; delete window.__stJob; } window.ClipStudioStages.job.gone(); window.ClipStudioStages.panel.close(); true'); [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); Wait-StMs 300 }
            # ---------- the card's reason without the clip's own name (AMBER 12-01 8:46 am, item 3 (A)) ----------
            # The engine opens a stopped clip's reason with the clip's name: Text = "In `"$t`": ..." (Stages.ps1:669), $t = Get-ClipShownName -WithTime, the same name the row
            # carries (Stages-Model.ps1 Get-StClipName). The card is that clip's own, so it shows the line from the words after it; a line that opens otherwise is whole.
            Check 'item 3: the card''s reason drops "In "<this clip''s name>": " where the line opens with exactly that; a line naming another clip, or with no name, is whole; the row''s Reason is unchanged' {
                $o = Invoke-WebJsBody $ep (@'
var S = window.ClipStudioStages, keep = S.state.data, d = JSON.parse(JSON.stringify(keep)), base = d.Rows.filter(function (r) { return r.Kind === 'clip'; })[0];
function mk(key, name, reason) { var r = JSON.parse(JSON.stringify(base)); r.Key = key; r.Name = name; r.Stage = 'look'; r.Counted = true; r.NeedsYou = true; r.Reason = reason; return r; }
var A = 'Let Me Love U Better, at 11:10', B = 'Asleep Talking, at 5:27', tail = 'No headline. Type one in Found clips, then make the clip again.';
d.Rows = [mk('pre-1', A, 'In "' + A + '": ' + tail + '\nHeadline: could not be checked'), mk('pre-2', B, 'In "' + A + '": ' + tail), mk('pre-3', B, tail)];
var out = {};
try {
  S.state.data = d; S.panel.open('look');
  ['pre-1', 'pre-2', 'pre-3'].forEach(function (k) { S.panel.card(k); out[k] = Array.prototype.map.call(document.querySelectorAll('#st-cardreason p'), function (p) { return p.textContent; }); });
  out.rows = d.Rows.map(function (r) { return r.Reason; });
} finally { S.panel.close(); S.state.data = keep; }
await S.load(true);
return out;
'@)
                $A = 'Let Me Love U Better, at 11:10'; $tail = 'No headline. Type one in Found clips, then make the clip again.'
                Test-WsSame (@($o.'pre-1') -join ' | ') "$tail | Headline: could not be checked" 'the line with this clip''s own name, from the words after it'
                Test-WsSame (@($o.'pre-2') -join ' | ') "In `"$A`": $tail" 'a line that names another clip, whole'
                Test-WsSame (@($o.'pre-3') -join ' | ') $tail 'a line with no name, whole'
                Test-WsSame @($o.rows)[0] "In `"$A`": $tail`nHeadline: could not be checked" 'the row''s Reason, unchanged'
            }
            # ---------- the desk's check rows: the chip on the name's line (AMBER 12-01 8:46 am, item 4 (B)) ----------
            # (B), AMBER 12-01 1:51 pm: the right edge is the panel's text edge, where the head's count ('5 clips', .st-wrote .note, the 'What it wrote' line's right end) ends;
            # with that width back a name as long as the real data's longest ('Let Me Love U Better, at 11:10') is one line in a row with one chip, as every real row has
            Check 'item 4: in the Check desk''s clip list every row''s chip sits on the name''s first line at the right edge (the same right edge in every row); a long name wraps in its own column (1448 x 860 and 1500 x 950, a long and a short name)' {
                $seen = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                        $o = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages;
S.panel.close(); await w(100); document.querySelector('#st-scene .st-press[data-key=check]').dispatchEvent(new MouseEvent('click', { bubbles: true })); await w(200); document.getElementById('st-about').click();
for (var i = 0; i < 80 && !(S.state.data.Desk && S.state.data.Desk.Stage === 'check' && document.querySelector('#st-pandesk .st-itembtn')); i++) { await w(100); }
await S.load(true);      // the page's own newest read: an older one still on its way (About this stage's) is then dropped by the page (st.seq), so the names set below stay drawn
var items = S.state.data.Desk.Body.filter(function (b) { return b.T === 'check'; }); if (items.length < 2) { return { err: 'the Check desk has ' + items.length + ' clip rows' }; }
items[0].Title = 'Let Me Love U Better, at 11:10, a long name that has to wrap in its own column'; items[1].Title = 'Short';
var real = items.filter(function (x, i) { return i > 1 && x.Chips.length === 1; })[0]; if (!real) { return { err: 'the Check desk has no third row with one chip for the real-length name' }; } real.Title = 'Let Me Love U Better, at 11:10';
var b0 = document.querySelector('#st-pandesk .st-itembtn'); b0.click(); await w(100); document.querySelector('#st-pandesk .st-itembtn').click(); await w(300);
var rows = Array.prototype.map.call(document.querySelectorAll('#st-pandesk .st-itembtn'), function (b) {
  // the row's chips, in order; the last is the checks chip ('14 of 14 passed': Stages-Model's check item, its Chips' last): its right edge is the row's chip edge
  var n = b.querySelector('.name'), cs = Array.prototype.slice.call(b.querySelectorAll('.chips .ui-chip')); if (!n || !cs.length) { return null; }
  var nr = n.getBoundingClientRect(), first = cs[0].getBoundingClientRect(), last = cs[cs.length - 1].getBoundingClientRect(), rg = document.createRange(); rg.setStart(n.firstChild, 0); rg.setEnd(n.firstChild, 1); var fl = rg.getBoundingClientRect(), lh = fl.bottom - fl.top;
  var br = b.getBoundingClientRect(), cr = b.querySelector('.st-caret'), kr = cr ? cr.getBoundingClientRect() : null, D = document.getElementById('st-pandesk'), dr = D.getBoundingClientRect();
  return { name: n.textContent, chips: cs.map(function (c) { return c.textContent; }).join(' + '), nChips: cs.length, nTop: fl.top, lh: lh, nLines: Math.round(nr.height / lh), cTop: Math.min.apply(null, cs.map(function (c) { return c.getBoundingClientRect().top; })), cTopMax: Math.max.apply(null, cs.map(function (c) { return c.getBoundingClientRect().top; })), cBottom: Math.max.apply(null, cs.map(function (c) { return c.getBoundingClientRect().bottom; })), cRight: last.right, nRight: nr.right, cLeft: first.left,
    nCut: n.scrollWidth > n.clientWidth + 1 || nr.bottom > br.bottom + 0.5 || nr.left < br.left - 0.5, bRight: br.right, bBottom: br.bottom, clipRight: dr.left + D.clientLeft + D.clientWidth, kTop: kr ? kr.top : null, kRight: kr ? kr.right : null, kBottom: kr ? kr.bottom : null }; }).filter(function (x) { return x; });
var note = document.querySelector('#st-pandesk .st-wrote .note'), edge = note ? { t: note.textContent, right: note.getBoundingClientRect().right } : null;
S.panel.close(); await S.load(true);
return { rows: rows, edge: edge };
'@)
                        if ($o.err) { throw $o.err }
                        $rows = @($o.rows); if ($rows.Count -lt 2) { throw "$($sz[0]): $($rows.Count) rows with a chip" }
                        $right = [double]$rows[0].cRight
                        foreach ($r in $rows) {
                            if ([Math]::Abs([double]$r.cRight - $right) -gt 0.5) { throw "$($sz[0]): '$($r.name)' ($($r.chips)) has its checks chip's right edge at $($r.cRight), the first row's at $right" }
                            if ([double]$r.cTop -lt [double]$r.nTop - 0.5 -or [double]$r.cTopMax -ge [double]$r.nTop + [double]$r.lh) { throw "$($sz[0]): '$($r.name)': its chips' tops ($($r.cTop) to $($r.cTopMax)) are not all within the name's first line ($($r.nTop) to $([double]$r.nTop + [double]$r.lh))" }
                            if ([double]$r.nRight -gt [double]$r.cLeft + 0.5) { throw "$($sz[0]): '$($r.name)' runs under its chip" }
                            # (B): the chip's right edge is the panel's text edge (the head's count's right end) within 1 px; nothing cut: the chip inside its row and the list's
                            # clip, the name whole inside its row; the caret (shown on hover and on the open row) is drawn clear of the chips and inside the row
                            if (-not $o.edge) { throw "$($sz[0]): the desk has no 'What it wrote' count to measure the text edge by" }
                            if ([Math]::Abs([double]$r.cRight - [double]$o.edge.right) -gt 1) { throw "$($sz[0]): '$($r.name)' has its checks chip's right edge at $($r.cRight), the panel's text edge ('$($o.edge.t)' ends) at $($o.edge.right)" }
                            if ([double]$r.cRight -gt [double]$r.bRight + 0.5 -or [double]$r.cRight -gt [double]$r.clipRight + 0.5) { throw "$($sz[0]): '$($r.name)': its chip (right $($r.cRight)) is cut: the row ends at $($r.bRight), the list's clip at $($r.clipRight)" }
                            if ([bool]$r.nCut) { throw "$($sz[0]): '$($r.name)': the name is cut" }
                            if ($null -eq $r.kTop -or [double]$r.kTop -lt [double]$r.cBottom - 0.5 -or [double]$r.kRight -gt [double]$r.bRight + 0.5 -or [double]$r.kBottom -gt [double]$r.bBottom + 0.5) { throw "$($sz[0]): '$($r.name)': the caret (top $($r.kTop), right $($r.kRight), bottom $($r.kBottom)) is not clear under the chips (bottom $($r.cBottom)) inside the row (right $($r.bRight), bottom $($r.bBottom))" }
                        }
                        $long = @($rows | Where-Object { $_.name -like '*long name*' })[0]; if (-not $long -or [int]$long.nLines -lt 2) { throw "$($sz[0]): the long name is on $(if ($long) { $long.nLines } else { 'no' }) line(s): it did not wrap in its column" }
                        $realLen = @($rows | Where-Object { $_.name -ceq 'Let Me Love U Better, at 11:10' -and [int]$_.nChips -eq 1 }); if (-not $realLen.Count) { throw "$($sz[0]): no one-chip row carries the real-length name" }
                        foreach ($r in $realLen) { if ([int]$r.nLines -ne 1) { throw "$($sz[0]): '$($r.name)' (the real data's longest name, one chip) is on $($r.nLines) lines" } }
                        $seen += "$($sz[0]): $($rows.Count) rows, the checks chips' right edge $([Math]::Round($right, 1)), the text edge ('$($o.edge.t)') $([Math]::Round([double]$o.edge.right, 1)), the long name on $($long.nLines) lines, the real-length name on $(@($realLen)[0].nLines); lines per row: $(@($rows | ForEach-Object { "'$($_.name.Substring(0, [Math]::Min(24, $_.name.Length)))' $($_.chips) $($_.nLines)" }) -join '; ')"
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 300 }
                [void]$wsNotes.Add("item 4, the Check desk's rows: $($seen -join '; ')")
            }
            # (B3) AMBER 12-01 3:45 pm: the fold arrow on a Check row. Measured before: under the chip's right end it lay 5 px below the chip's letters (8 px wanted).
            # On hover it is not drawn; on the open row it is under the chip's line, 8 px or more clear of the chip's letters and the name's, inside the row, above what the row
            # opens. With a row open the list scrolls, so its scroll bar takes width: the chip still ends at the list's own text edge (the head's count ends there too).
            Check '(B3): a Check row''s fold arrow: not drawn on hover (a real pointer move); on the open row 8 px or more clear of the chip''s and the name''s letters, inside the row, not over what it opens; with a row open the chip still ends at the list''s text edge on the name''s line (1448 x 860 and 1500 x 950)' {
                $seen = @()
                $boxJs = @'
function tr(el) { var out = [], wk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT); while (wk.nextNode()) { var n = wk.currentNode; if (!n.textContent.trim()) { continue; } var rg = document.createRange(); rg.selectNodeContents(n); Array.prototype.forEach.call(rg.getClientRects(), function (q) { if (q.width && q.height) { out.push(q); } }); } return out; }
function dist(a, q) { var dx = Math.max(0, q.left - a.right, a.left - q.right), dy = Math.max(0, q.top - a.bottom, a.top - q.bottom); return Math.sqrt(dx * dx + dy * dy); }
function on(a, q) { return a.left < q.right && q.left < a.right && a.top < q.bottom && q.top < a.bottom; }
function rowOf(i) {
  var b = document.querySelectorAll('#st-pandesk .st-ckbtn')[i], cr = b.querySelector('.st-caret'), k = cr.getBoundingClientRect(), chip = Array.prototype.slice.call(b.querySelectorAll('.chips .ui-chip')).pop(), cb = chip.getBoundingClientRect(), br = b.getBoundingClientRect();
  var ct = tr(chip), nt = tr(b.querySelector('.name')), next = b.nextElementSibling, nx = next ? next.getBoundingClientRect() : null, D = document.getElementById('st-pandesk'), dr = D.getBoundingClientRect(), note = document.querySelector('#st-pandesk .st-wrote .note');
  var rg = document.createRange(), n = b.querySelector('.name'); rg.setStart(n.firstChild, 0); rg.setEnd(n.firstChild, 1); var fl = rg.getBoundingClientRect();
  return { name: n.textContent, open: b.getAttribute('aria-expanded'), hover: b.matches(':hover'), vis: getComputedStyle(cr).visibility, caret: [k.left, k.top, k.right, k.bottom], chipRight: cb.right, chipTop: cb.top, chipBottom: cb.bottom,
    toChipText: Math.min.apply(null, ct.map(function (q) { return dist(k, q); })), toNameText: Math.min.apply(null, nt.map(function (q) { return dist(k, q); })), onChip: on(k, cb), bTop: br.top, bBottom: br.bottom, bLeft: br.left, bRight: br.right, nextTop: nx ? nx.top : null,
    nTop: fl.top, lh: fl.bottom - fl.top, textEdge: dr.left + D.clientLeft + D.clientWidth, bar: D.offsetWidth - D.clientWidth - D.clientLeft * 2, scrolls: D.scrollHeight > D.clientHeight, noteRight: note ? note.getBoundingClientRect().right : null };
}
'@
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                        $p = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages;
S.panel.close(); await w(100); document.querySelector('#st-scene .st-press[data-key=check]').dispatchEvent(new MouseEvent('click', { bubbles: true })); await w(200); document.getElementById('st-about').click();
for (var i = 0; i < 80 && !(S.state.data.Desk && S.state.data.Desk.Stage === 'check' && document.querySelectorAll('#st-pandesk .st-ckbtn').length > 1); i++) { await w(100); } await w(300);
await S.load(true); await w(300);      // the page's own newest read, as item 4: an older one still on its way is dropped, so the rows measured stay drawn
var D = document.getElementById('st-pandesk'), bs = D.querySelectorAll('.st-ckbtn'), r = bs[0].getBoundingClientRect(), c = D.getBoundingClientRect(); D.scrollTop += Math.round(r.top - c.top - 8); await w(300);
if (document.activeElement) { document.activeElement.blur(); }
bs = D.querySelectorAll('.st-ckbtn'); var n = bs[1].querySelector('.name').getBoundingClientRect(), x = Math.round(n.left + 10), y = Math.round((n.top + Math.min(n.bottom, n.top + 18)) / 2), at = document.elementFromPoint(x, y);
return { x: x, y: y, at: at ? at.tagName + '.' + at.className : 'nothing' };
'@)
                        [void](Invoke-WebCdp $ep 'Input.dispatchMouseEvent' @{ type = 'mouseMoved'; x = [int]$p.x + 40; y = [int]$p.y }); Wait-StMs 100
                        [void](Invoke-WebCdp $ep 'Input.dispatchMouseEvent' @{ type = 'mouseMoved'; x = [int]$p.x; y = [int]$p.y }); Wait-StMs 300
                        $h = Invoke-WebJsBody $ep ($boxJs + 'var o = rowOf(1); o.hovered = Array.prototype.map.call(document.querySelectorAll(":hover"), function (x) { return x.tagName + "." + x.className; }).join(" > "); return o;')
                        if (-not $h.hover) { throw "$($sz[0]): the pointer moved onto '$($h.name)' at $($p.x), $($p.y) (the page there: $($p.at)) but the row is not hovered; hovered: $($h.hovered)" }
                        if ($h.open -ne 'false') { throw "$($sz[0]): the hovered row '$($h.name)' is open" }
                        if ($h.vis -ne 'hidden') { throw "$($sz[0]): the hovered row '$($h.name)' draws its fold arrow (visibility $($h.vis))" }
                        # the pointer off the panel, then the first row opened by a real press on its name
                        $W = Invoke-WebJsBody $ep 'var W = document.getElementById("win").getBoundingClientRect(); return { x: Math.round(W.right - 40), y: Math.round(W.bottom - 40) };'
                        $q = Invoke-WebJsBody $ep 'var n = document.querySelectorAll("#st-pandesk .st-ckbtn")[0].querySelector(".name").getBoundingClientRect(); return { x: Math.round(n.left + 10), y: Math.round(n.top + 8) };'
                        Send-StPress $q.x $q.y; Wait-StMs 300
                        [void](Invoke-WebCdp $ep 'Input.dispatchMouseEvent' @{ type = 'mouseMoved'; x = [int]$W.x; y = [int]$W.y }); Wait-StMs 300
                        $o = Invoke-WebJsBody $ep ($boxJs + 'if (document.activeElement) { document.activeElement.blur(); } return rowOf(0);')
                        if ($o.open -ne 'true') { throw "$($sz[0]): the press did not open '$($o.name)' (aria-expanded $($o.open))" }
                        if ($o.vis -ne 'visible') { throw "$($sz[0]): the open row '$($o.name)' does not draw its fold arrow" }
                        $k = @($o.caret | ForEach-Object { [double]$_ })
                        if ([double]$o.toChipText -lt 8) { throw "$($sz[0]): the open row's fold arrow is $([Math]::Round([double]$o.toChipText, 1)) px from the chip's letters" }
                        if ([double]$o.toNameText -lt 8) { throw "$($sz[0]): the open row's fold arrow is $([Math]::Round([double]$o.toNameText, 1)) px from the name's letters" }
                        if ($o.onChip -or $k[1] -lt [double]$o.chipBottom) { throw "$($sz[0]): the open row's fold arrow (top $($k[1])) is not under the chip's line (its bottom $($o.chipBottom))" }
                        if ($k[0] -lt [double]$o.bLeft - 0.5 -or $k[2] -gt [double]$o.bRight + 0.5 -or $k[1] -lt [double]$o.bTop - 0.5 -or $k[3] -gt [double]$o.bBottom + 0.5) { throw "$($sz[0]): the open row's fold arrow ($($k -join ', ')) is not inside the row ($($o.bLeft), $($o.bTop), $($o.bRight), $($o.bBottom))" }
                        if ($null -eq $o.nextTop -or [double]$o.nextTop -lt $k[3] - 0.5) { throw "$($sz[0]): the open row's fold arrow (bottom $($k[3])) lies over what the row opens (its top $($o.nextTop))" }
                        if ([Math]::Abs([double]$o.chipRight - [double]$o.textEdge) -gt 1) { throw "$($sz[0]): with the row open its chip ends at $($o.chipRight), the list's text edge is $($o.textEdge)" }
                        if ($null -ne $o.noteRight -and [Math]::Abs([double]$o.noteRight - [double]$o.textEdge) -gt 1) { throw "$($sz[0]): with the row open the head's count ends at $($o.noteRight), the list's text edge is $($o.textEdge)" }
                        if ([double]$o.chipTop -lt [double]$o.nTop - 0.5 -or [double]$o.chipTop -ge [double]$o.nTop + [double]$o.lh) { throw "$($sz[0]): with the row open its chip (top $($o.chipTop)) is not on the name's first line ($($o.nTop))" }
                        if ($sz[0] -eq 1448) { Save-StShot 'B3-check-row-open-after-1448x860-testpage.png' }
                        $seen += "$($sz[0]): hovered '$($h.name)' arrow $($h.vis); open '$($o.name)': arrow $([Math]::Round([double]$o.toChipText, 1)) px from the chip's letters, $([Math]::Round([double]$o.toNameText, 1)) from the name's, row $([Math]::Round([double]$o.bTop, 1))-$([Math]::Round([double]$o.bBottom, 1)), arrow $([Math]::Round($k[1], 1))-$([Math]::Round($k[3], 1)); list scrolls $($o.scrolls), its scroll bar $($o.bar) px; chip right $([Math]::Round([double]$o.chipRight, 1)), the list's text edge $([Math]::Round([double]$o.textEdge, 1)), the head's count $(if ($null -ne $o.noteRight) { [Math]::Round([double]$o.noteRight, 1) } else { 'none' })"
                        [void](Invoke-StJs 'var b = document.querySelectorAll("#st-pandesk .st-ckbtn")[0]; if (b.getAttribute("aria-expanded") === "true") { b.click(); } true'); Wait-StMs 200
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 300 }
                [void]$wsNotes.Add("(B3) the Check row's fold arrow: $($seen -join '; ')")
            }
            # (C) the check lines of an open Check row (page.js drawCheck, .st-ck; the Check desk is the only desk that draws them: Desks-Model.ps1 T = 'check'). Measured
            # before on the fresh recordings at 1448 x 860: the grid gave the value's auto column 234 px and the name's column 0 px, so the name stood one word to a line over
            # the value; the same at b6f111a; on the page before the panel (921909c) the desk was 1320 px wide and the name's column 848 px.
            Check '(C): every check line of an open Check row reads in the panel: no two of its text boxes overlap, the name''s column is 120 px or more (or the name is one line), the state mark beside the name, nothing cut, the list scrolls inside the panel (1448 x 860 and 1500 x 950, every row opened)' {
                $seen = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                        $o = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages;
S.panel.close(); await w(100); document.querySelector('#st-scene .st-press[data-key=check]').dispatchEvent(new MouseEvent('click', { bubbles: true })); await w(200); document.getElementById('st-about').click();
for (var i = 0; i < 80 && !(S.state.data.Desk && S.state.data.Desk.Stage === 'check' && document.querySelector('#st-pandesk .st-ckbtn')); i++) { await w(100); } await w(300);
function tr(el) { var out = [], wk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT); while (wk.nextNode()) { var n = wk.currentNode; if (!n.textContent.trim()) { continue; } var rg = document.createRange(); rg.selectNodeContents(n); Array.prototype.forEach.call(rg.getClientRects(), function (q) { if (q.width && q.height) { out.push(q); } }); } return out; }
function hit(a, b) { return a.some(function (p) { return b.some(function (q) { return p.left < q.right - 0.5 && q.left < p.right - 0.5 && p.top < q.bottom - 0.5 && q.top < p.bottom - 0.5; }); }); }
var n0 = document.querySelectorAll('#st-pandesk .st-ckbtn').length, out = { rows: n0, lines: [], bad: [], minCol: null, scrolls: [], panelOk: true };
for (var j = 0; j < n0; j++) {
  var b = document.querySelectorAll('#st-pandesk .st-ckbtn')[j]; if (b.getAttribute('aria-expanded') !== 'true') { b.click(); await w(250); }
  b = document.querySelectorAll('#st-pandesk .st-ckbtn')[j];
  var D = document.getElementById('st-pandesk'), P = document.getElementById('st-panel'), pr = P.getBoundingClientRect(), edge = D.getBoundingClientRect().left + D.clientLeft + D.clientWidth;
  out.scrolls.push(D.scrollHeight > D.clientHeight && getComputedStyle(D).overflowY === 'auto'); if (pr.bottom > innerHeight + 0.5 || pr.top < -0.5) { out.panelOk = false; }
  Array.prototype.forEach.call(b.parentElement.querySelectorAll('.st-ck'), function (l) {
    var m = l.querySelector('.mark'), n = l.querySelector('.name'), v = l.querySelector('.val'), nt = tr(n), vt = tr(v), mr = m.getBoundingClientRect(), nr = n.getBoundingClientRect(), vr = v.getBoundingClientRect(), lr = l.getBoundingClientRect();
    var rg = document.createRange(); rg.setStart(n.firstChild, 0); rg.setEnd(n.firstChild, 1); var fl = rg.getBoundingClientRect(), lines = Math.round(nr.height / (fl.bottom - fl.top));
    var x = { row: j, name: n.textContent, val: v.textContent, col: Math.round(nr.width * 10) / 10, lines: lines, overlap: hit(nt, vt), markOnText: hit([mr], nt.concat(vt)), markBeside: mr.right <= nr.left + 0.5 && (mr.top + mr.bottom) / 2 >= fl.top - 0.5 && (mr.top + mr.bottom) / 2 <= fl.bottom + 0.5,
      cut: n.scrollWidth > n.clientWidth + 1 || v.scrollWidth > v.clientWidth + 1 || lr.right > edge + 0.5 || nt.concat(vt).some(function (q) { return q.right > edge + 0.5 || q.left < lr.left - 0.5; }), valUnder: vr.top >= nr.bottom - 0.5 };
    out.lines.push(x); if (out.minCol === null || x.col < out.minCol) { out.minCol = x.col; }
    if (x.overlap || x.markOnText || !x.markBeside || x.cut || (x.col < 120 && x.lines > 1)) { out.bad.push(x); }
  });
}
D = document.getElementById('st-pandesk'); var first = D.querySelector('.st-ck'); if (first) { var r = first.getBoundingClientRect(), c = D.getBoundingClientRect(); D.scrollTop += Math.round(r.top - c.top - 60); await w(300); }
if (document.activeElement) { document.activeElement.blur(); }
return out;
'@)
                        if ([int]$o.rows -lt 1) { throw "$($sz[0]): the Check desk has no row to open" }
                        $lines = @($o.lines); if (-not $lines.Count) { throw "$($sz[0]): the open rows drew no check line" }
                        foreach ($x in @($o.bad)) { throw "$($sz[0]): row $($x.row), '$($x.name)' / '$($x.val)': overlap $($x.overlap), the mark on words $($x.markOnText), the mark beside the name $($x.markBeside), cut $($x.cut), the name's column $($x.col) px on $($x.lines) line(s)" }
                        if (@($o.scrolls | Where-Object { -not $_ }).Count) { throw "$($sz[0]): with the rows open the list does not scroll inside the panel ($(@($o.scrolls) -join ', '))" }
                        if (-not $o.panelOk) { throw "$($sz[0]): with the rows open the panel leaves the window" }
                        Save-StShot "C-open-row-checks-after-$($sz[0])x$($sz[1])-testpage.png"
                        $seen += "$($sz[0]): $($o.rows) rows opened, $($lines.Count) check lines, the name's column $([Math]::Round([double]$o.minCol, 1)) px at its narrowest, the value under the name in $(@($lines | Where-Object { $_.valUnder }).Count) of them, the longest name on $((@($lines | ForEach-Object { [int]$_.lines }) | Measure-Object -Maximum).Maximum) line(s)"
                        [void](Invoke-StJs 'Array.prototype.forEach.call(document.querySelectorAll("#st-pandesk .st-ckbtn"), function (b) { if (b.getAttribute("aria-expanded") === "true") { b.click(); } }); true'); Wait-StMs 300
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 300 }
                [void]$wsNotes.Add("(C) the open Check rows' check lines: $($seen -join '; ')")
            }
            # ---------- 'Recording N of M' in the title's menu with two recordings (AMBER 12-01 8:46 am, item 5 (C)) ----------
            # page.js drawRec: menuCount says 'Recording ' + (Index + 1) + ' of ' + Count and is hidden unless Count > 1 (the header's own rule). The test recording is one, so
            # the slice 3b ruling 1 check proves the one-recording case; here the page is given a made-up answer of two recordings (the page's own /api/stages answer, with
            # Count 2, Recs and Index set), served to its own read, as the made-up days are given to its drawing.
            Check 'item 5: with two recordings the title''s menu says ''Recording 1 of 2'' (Newer disabled) and ''Recording 2 of 2'' (Older disabled) above Newer, as plain words' {
                $seen = @()
                try {
                    [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 860; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep 'innerWidth === 1448' 5000); Wait-StMs 300
                    foreach ($ix in 0, 1) {
                        $o = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages, real = window.fetch, ix = __IX__;
var d = JSON.parse(JSON.stringify(S.state.data)); d.Recs = [d.Rec.Name, d.Rec.Name + ' (made-up second)']; if (ix === 1) { d.Recs.reverse(); } d.Count = 2; d.Index = ix;
window.fetch = function (u, o) { if (String(u).indexOf('/api/stages?') === 0) { return Promise.resolve(new Response(JSON.stringify(d), { status: 200, headers: { 'Content-Type': 'application/json' } })); } return real.call(window, u, o); };
try { await S.load(true); } finally { window.fetch = real; }
S.panel.close(); document.getElementById('st-floortitle').click(); await w(300);
var M = document.getElementById('st-titlemenu'), c = document.getElementById('st-mcount'), kids = Array.prototype.slice.call(M.children), nw = document.getElementById('st-mnewer');
return { c: c.textContent, shown: !c.hidden && c.getBoundingClientRect().height > 0, above: kids.indexOf(c) < kids.indexOf(nw), newer: nw.disabled, older: document.getElementById('st-molder').disabled, tag: c.tagName, tab: c.tabIndex };
'@.Replace('__IX__', [string]$ix))
                        Test-WsSame "$($o.c)|$($o.shown)|$($o.above)|$($o.tag)|$($o.tab)" "Recording $($ix + 1) of 2|True|True|P|-1" "index $ix : the count in the menu"
                        Test-WsSame "$($o.newer)|$($o.older)" $(if ($ix -eq 0) { 'True|False' } else { 'False|True' }) "index $ix : Newer and Older"
                        if ($ix -eq 0) { Save-StShot 'item5-title-menu-recording-1-of-2-1448x860-madeup.png' }
                        $seen += "'$($o.c)'"
                        [void](Invoke-StJs 'document.getElementById("st-floortitle").click(); true'); Wait-StMs 200
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.load(true).then(function(){return true;})'); Wait-StMs 800 }
                [void]$wsNotes.Add("item 5, two recordings: $($seen -join ', ') above Newer")
            }
            # ---------- pictures owed (AMBER 12-01 8:46 am, item 6 (a)): the Story desk's held-back moments and the Post desk's fact line, at 1448 x 860 ----------
            # The proof is the slice 3b ruling 7 check (each stage's fact lines and every held-back moment in its desk); these are its pictures.
            Check 'item 6: pictures at 1448 x 860: the Story desk with its held-back moments in view, the Post desk with its fact line in view' {
                $seen = @()
                try {
                    [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 860; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep 'innerWidth === 1448' 5000); Wait-StMs 300
                    foreach ($pk in @(@('story', 'held'), @('post', 'fact'))) {
                        $o = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages, k = '__K__', want = '__W__';
S.panel.close(); await w(100); document.querySelector('#st-scene .st-press[data-key=' + k + ']').dispatchEvent(new MouseEvent('click', { bubbles: true })); await w(200); document.getElementById('st-about').click();
for (var i = 0; i < 80 && !(S.state.data.Desk && S.state.data.Desk.Stage === k && document.getElementById('st-panel').contains(document.getElementById('st-desk'))); i++) { await w(100); } await w(500);
var D = document.getElementById('st-pandesk'), el = null;
if (want === 'held') { el = Array.prototype.filter.call(D.querySelectorAll('*'), function (e) { return e.childElementCount === 0 && /^Held back/.test(e.textContent.trim()); })[0]; }
else { el = D.querySelector('.st-deskfact') || Array.prototype.filter.call(D.querySelectorAll('.st-line'), function (e) { return /ready to post|posted|held/i.test(e.textContent); })[0]; }
if (!el) { return { err: k + ': no ' + want + ' line in its desk' }; }
var r = el.getBoundingClientRect(), b = D.getBoundingClientRect(); D.scrollTop += Math.round((r.top + r.bottom) / 2 - (b.top + b.bottom) / 2); await w(300); r = el.getBoundingClientRect(); b = D.getBoundingClientRect();
return { t: el.textContent.trim(), inView: r.top >= b.top - 0.5 && r.bottom <= b.bottom + 0.5 };
'@.Replace('__K__', $pk[0]).Replace('__W__', $pk[1]))
                        if ($o.err) { throw $o.err }; if (-not $o.inView) { throw "$($pk[0]): '$($o.t)' is not in view" }
                        Save-StShot "item6-$($pk[0])-desk-$($pk[1])-1448x860.png"; $seen += "$($pk[0]) desk: '$($o.t)'"
                        [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 200
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 300 }
                [void]$wsNotes.Add("item 6, pictures: $($seen -join '; ')")
            }
            # ---------- (F) a block row's reason under its name (AMBER 12-01 12:33 pm) ----------
            # page.js drawBlock draws a clip's row in Sound's and Post's desks (Stages-Model.ps1 Get-StDesk, its default case) and at the foot of the Designer's (Desks-Model.ps1
            # Get-StDesignerBody): the reason (the row's .v) goes under the name at the row's full width. Words unchanged: the row's words are the engine's Line.
            Check '(F): in the Post, Sound and Designer desks each clip row''s reason starts under its name, at least as wide as the row''s text width, nothing cut, its words the engine''s (1448 x 860 and 1500 x 950)' {
                $seen = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                        foreach ($k in 'post', 'sound', 'look') {
                            $o = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages, k = '__K__';
S.panel.close(); await w(100); document.querySelector('#st-scene .st-press[data-key=' + k + ']').dispatchEvent(new MouseEvent('click', { bubbles: true })); await w(200); document.getElementById('st-about').click();
for (var i = 0; i < 80 && !(S.state.data.Desk && S.state.data.Desk.Stage === k && document.getElementById('st-panel').contains(document.getElementById('st-desk'))); i++) { await w(100); } await w(500);
var lines = S.state.data.Desk.Body.filter(function (b) { return b.T === 'block'; }).map(function (b) { return String(b.Line || '').replace(/Hook cut/g, 'Opening cut'); });      // the page's plain() (page.js), as every desk word
var rows = Array.prototype.map.call(document.querySelectorAll('#st-pandesk .st-blkbtn'), function (b) {
  var n = b.querySelector('.name'), v = b.querySelector('.v'), cs = getComputedStyle(b), nr = n.getBoundingClientRect(), vr = v.getBoundingClientRect(), tw = b.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
  return { name: n.textContent, v: v.textContent, nBottom: nr.bottom, vTop: vr.top, vw: vr.width, tw: tw, cut: v.scrollWidth > v.clientWidth + 1 || n.scrollWidth > n.clientWidth + 1 || b.scrollWidth > b.clientWidth + 1 || getComputedStyle(v).textOverflow === 'ellipsis' };
});
return { lines: lines, rows: rows };
'@.Replace('__K__', $k))
                            $rows = @($o.rows); $lines = @($o.lines)
                            Test-WsSame $rows.Count $lines.Count "$($sz[0]) $k : block rows drawn against the desk's block items"
                            if ($k -eq 'post' -and $rows.Count -lt 1) { throw "$($sz[0]) post: no block row to measure" }
                            for ($i = 0; $i -lt $rows.Count; $i++) {
                                $r = $rows[$i]
                                if (([string]$r.v).Trim() -cne ([string]$lines[$i]).Trim()) { throw "$($sz[0]) $k : row $i's words '$($r.v)' are not the engine's '$($lines[$i])'" }
                                if (-not ([string]$r.v).Trim()) { continue }
                                if ([double]$r.vTop -lt [double]$r.nBottom - 0.5) { throw "$($sz[0]) $k : '$($r.name)': its reason starts at $($r.vTop), above the name's bottom $($r.nBottom)" }
                                if ([double]$r.vw -lt [double]$r.tw - 0.5) { throw "$($sz[0]) $k : '$($r.name)': its reason is $($r.vw) px wide, the row's text width $($r.tw)" }
                                if ($r.cut) { throw "$($sz[0]) $k : '$($r.name)' is cut" }
                            }
                            if ($k -eq 'post' -and $sz[0] -eq 1448) {
                                [void](Invoke-StJs 'var D = document.getElementById("st-pandesk"), bs = D.querySelectorAll(".st-blkbtn"); if (bs.length) { var r = bs[0].getBoundingClientRect(), b = D.getBoundingClientRect(); D.scrollTop += Math.round(r.top - b.top - 40); } true'); Wait-StMs 300
                                Save-StShot 'itemF-post-desk-foot-rows-1448x860-real-freshrecs.png'
                            }
                            $seen += "$($sz[0]) $k : $($rows.Count) row(s)$(if ($rows.Count) { ", text width $([Math]::Round([double]$rows[0].tw, 1)), reason width $([Math]::Round([double]$rows[0].vw, 1))" })"
                            [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 200
                        }
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 300 }
                [void]$wsNotes.Add("(F) block rows, the reason under the name: $($seen -join '; ')")
            }
            # (F2) SABLE-OPS-3 12-01 1:53 pm: the reason under a block row's name is a sentence, so it takes the page's own rule for sentences (page.css, text-wrap: pretty).
            # Measured before on the fresh recordings: the Designer's rows ('No headline. Type one in Found clips, then make the clip again.') left 'again.' alone on the
            # second line at both sizes. Each word's line is read from its own box (a range over the word); the engine's words are not changed.
            Check '(F2): in the Post, Sound and Designer desks a clip row''s reason is set as a sentence (text-wrap: pretty) and one that wraps never leaves one word alone on its last line (1448 x 860 and 1500 x 950)' {
                $seen = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                        $wrapped = 0
                        foreach ($k in 'post', 'sound', 'look') {
                            $o = Invoke-WebJsBody $ep (@'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, S = window.ClipStudioStages, k = '__K__';
S.panel.close(); await w(100); document.querySelector('#st-scene .st-press[data-key=' + k + ']').dispatchEvent(new MouseEvent('click', { bubbles: true })); await w(200); document.getElementById('st-about').click();
for (var i = 0; i < 80 && !(S.state.data.Desk && S.state.data.Desk.Stage === k && document.getElementById('st-panel').contains(document.getElementById('st-desk'))); i++) { await w(100); } await w(500);
var first = null;
var rows = Array.prototype.map.call(document.querySelectorAll('#st-pandesk .st-blkbtn'), function (b) {
  var v = b.querySelector('.v'), cs = getComputedStyle(v), t = v.textContent; if (!v.firstChild || !t.trim()) { return null; }
  var tn = v.firstChild, rg = document.createRange(), words = t.trim().split(/\s+/), pos = 0, tops = [], last = null, lastN = 0;
  for (var j = 0; j < words.length; j++) { var at = t.indexOf(words[j], pos); pos = at + words[j].length; rg.setStart(tn, at); rg.setEnd(tn, pos); var rr = rg.getClientRects()[0]; if (!rr) { continue; } var y = Math.round(rr.top); if (tops.indexOf(y) < 0) { tops.push(y); } if (y !== last) { last = y; lastN = 0; } lastN++; }
  if (tops.length > 1 && lastN < 2 && !first) { first = b; }
  return { name: b.querySelector('.name').textContent, v: t, wrap: cs.textWrap || cs.textWrapStyle, lines: tops.length, lastN: lastN };
}).filter(function (x) { return x; });
if (first) { var D = document.getElementById('st-pandesk'), r = first.getBoundingClientRect(), c = D.getBoundingClientRect(); D.scrollTop += Math.round(r.top - c.top - 8); await w(300); }
return { rows: rows, lone: !!first };
'@.Replace('__K__', $k))
                            if ($o.lone) { Save-StShot "F2-desk-reason-$k-$($sz[0])x$($sz[1])-lone-word.png" }
                            foreach ($r in @($o.rows)) {
                                if ([string]$r.wrap -notmatch 'pretty') { throw "$($sz[0]) $k : '$($r.name)': its reason's text-wrap is '$($r.wrap)', not pretty" }
                                if ([int]$r.lines -gt 1) { $wrapped++; if ([int]$r.lastN -lt 2) { throw "$($sz[0]) $k : '$($r.name)': '$($r.v)' wraps to $($r.lines) lines with $($r.lastN) word alone on its last" } }
                            }
                            if ($k -eq 'look' -and @($o.rows).Count) { Save-StShot "F2-desk-reason-look-$($sz[0])x$($sz[1]).png" }
                            $seen += "$($sz[0]) $k : $(@($o.rows).Count) row(s)$(if (@($o.rows).Count) { ': ' + (@($o.rows | ForEach-Object { "$($_.lines) line(s), $($_.lastN) word(s) on the last" } | Select-Object -Unique) -join ', ') })"
                            [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 200
                        }
                        if (-not $wrapped) { throw "$($sz[0]): no reason wrapped in any desk: nothing measured the last line" }
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); true'); Wait-StMs 300 }
                [void]$wsNotes.Add("(F2) block rows, the reason as a sentence: $($seen -join '; ')")
            }
            Check 'the panel never leaves the window and its long list scrolls inside it (1448 x 860 and 1500 x 950, menu folded and open, a made-up day of 24 at Look; its desk too); on s1x-like and s1y-like made-up days each station''s panel rows equal its Count; every control in the panel, its desk and the menu is 44 px' {
                $mk = @'
(function (list) { var S = window.ClipStudioStages, d = JSON.parse(JSON.stringify(S.state.data)), base = d.Rows.filter(function (r) { return r.Kind === 'clip'; }), rows = [], n = 0;
  list.forEach(function (s) { for (var i = 0; i < s.Count + 1; i++) { var r = JSON.parse(JSON.stringify(base[n++ % base.length])); r.Key = s.Key + '-' + i; r.Stage = s.Key; r.Counted = i < s.Count; r.NeedsYou = i < (s.Needs || 0); rows.push(r); } });
  d.Rows = rows; d.Stations = list; S.state.data = d; S.drawScene(list); return rows.length; })(LIST)
'@
                $days = [ordered]@{
                    s1x = '[{"Key":"understand","Name":"Understand","Count":0,"Look":"dark","Number":null},{"Key":"story","Name":"Story","Count":0,"Look":"dark","Number":null},{"Key":"cut","Name":"Cut","Count":2,"Look":"lit","Number":2},{"Key":"look","Name":"Look","Count":3,"Needs":3,"Look":"red","Number":3},{"Key":"sound","Name":"Sound","Count":0,"Look":"dark","Number":null},{"Key":"check","Name":"Check","Count":0,"Look":"dark","Number":null},{"Key":"post","Name":"Post","Count":1,"Look":"lit","Number":1}]'
                    s1y = '[{"Key":"understand","Name":"Understand","Count":0,"Look":"dark","Number":null},{"Key":"story","Name":"Story","Count":1,"Look":"lit","Number":1},{"Key":"cut","Name":"Cut","Count":2,"Look":"lit","Number":2},{"Key":"look","Name":"Look","Count":1,"Look":"lit","Number":1},{"Key":"sound","Name":"Sound","Count":1,"Look":"lit","Number":1},{"Key":"check","Name":"Check","Count":3,"Look":"lit","Number":3},{"Key":"post","Name":"Post","Count":2,"Look":"lit","Number":2}]'
                    long = '[{"Key":"understand","Name":"Understand","Count":0,"Look":"dark","Number":null},{"Key":"story","Name":"Story","Count":0,"Look":"dark","Number":null},{"Key":"cut","Name":"Cut","Count":0,"Look":"dark","Number":null},{"Key":"look","Name":"Look","Count":24,"Needs":24,"Look":"red","Number":24},{"Key":"sound","Name":"Sound","Count":0,"Look":"dark","Number":null},{"Key":"check","Name":"Check","Count":0,"Look":"dark","Number":null},{"Key":"post","Name":"Post","Count":0,"Look":"dark","Number":null}]'
                }
                $small = @()
                try {
                    foreach ($k in 's1x', 's1y') {
                        [void](Invoke-StJs $mk.Replace('LIST', $days[$k])); $arr = @($days[$k] | ConvertFrom-Json | ForEach-Object { $_ })
                        foreach ($s in $arr) { [void](Invoke-StJs "window.ClipStudioStages.panel.open('$($s.Key)');true"); Wait-StMs 120; $o = Get-StPan; Test-WsSame @($o.rows).Count ([int]$s.Count) "$k : the panel's rows of $($s.Key)" }
                        [void](Invoke-StJs 'window.ClipStudioStages.panel.close();true')
                    }
                    [void](Invoke-StJs $mk.Replace('LIST', $days['long']))
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false })
                        [void](Wait-WebJs $ep "innerWidth === $($sz[0]) && innerHeight === $($sz[1])" 5000); Wait-StMs 300
                        foreach ($mn in 'folded', 'open') {
                            $want = $(if ($mn -eq 'open') { 'true' } else { 'false' })
                            if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -ne $want) { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep "ClipStudio.menu.open === $want" 5000); Wait-StMs 500 }
                            # the long day is drawn again after the menu moves (a fold can bring the page's own answer back in), and once more if a late answer replaced it
                            for ($try = 0; $try -lt 3; $try++) { [void](Invoke-StJs $mk.Replace('LIST', $days['long'])); [void](Invoke-StJs "window.ClipStudioStages.panel.open('look');true"); Wait-StMs 400; if ([int](Invoke-StJs 'document.querySelectorAll("#st-panlist .st-panrow").length') -eq 24) { break }; Wait-StMs 1000 }
                            $o = Get-StPan; $at = "$($sz -join ' x '), menu $mn, a long day"
                            if ([double]$o.box[3] -gt [double]$o.win[3] - 1 -or [double]$o.box[1] -lt [double]$o.win[1] -or [double]$o.box[2] -gt [double]$o.win[2] - 1) { throw "$at : the panel is at $(($o.box | ForEach-Object { [int]$_ }) -join ',') in a window to $($o.win[2]) x $($o.win[3])" }
                            if (-not $o.listScrolls -or $o.listOverflow -ne 'auto') { throw "$at : the long list does not scroll inside the panel" }
                            [void]$wsNotes.Add("panel at $at : $(($o.box | ForEach-Object { [int]$_ }) -join ',')")
                            $small += @(Invoke-WebJsBody $ep 'return Array.prototype.filter.call(document.querySelectorAll("#st-panel button, #st-floortitle"), function (e) { return e.offsetParent && e.getBoundingClientRect().height < 43.5; }).map(function (e) { return (e.id || e.className) + " " + Math.round(e.getBoundingClientRect().height); });')
                            [void](Invoke-StJs 'document.getElementById("st-about").click();true'); Wait-StMs 500
                            $o = Get-StPan; if ([double]$o.box[3] -gt [double]$o.win[3] - 1 -or [double]$o.box[1] -lt [double]$o.win[1]) { throw "$at : the desk's panel is at $(($o.box | ForEach-Object { [int]$_ }) -join ',')" }
                            $small += @(Invoke-WebJsBody $ep 'return Array.prototype.filter.call(document.querySelectorAll("#st-panel button, #st-panel input, #st-panel textarea, #st-panel [role=radio], #st-panel [role=switch]"), function (e) { return e.offsetParent && e.getBoundingClientRect().height < 43.5; }).map(function (e) { return (e.id || e.className) + " " + Math.round(e.getBoundingClientRect().height) + ": " + e.textContent.trim().slice(0, 20); });')
                            [void](Invoke-StJs 'window.ClipStudioStages.panel.close();document.getElementById("st-floortitle").click();true'); Wait-StMs 200
                            $o = Get-StPan; if ([double]$o.mbox[3] -gt [double]$o.win[3] - 1 -or [double]$o.mbox[2] -gt [double]$o.win[2] - 1) { throw "$at : the title's menu leaves the window" }
                            $small += @($o.items | Where-Object { [double]$_.h -lt 43.5 } | ForEach-Object { "menu $($_.t) $($_.h)" })
                            [void](Invoke-StJs 'document.getElementById("st-floortitle").click();true')
                        }
                        if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -eq 'true') { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep 'ClipStudio.menu.open === false' 5000); Wait-StMs 500 }
                    }
                } finally {
                    [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{})
                    if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -eq 'true') { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep 'ClipStudio.menu.open === false' 5000); Wait-StMs 500 }
                    [void](Invoke-StJs 'window.ClipStudioStages.panel.close();window.ClipStudioStages.load(true).then(function(){return true;})'); Wait-StMs 800
                }
                if (@($small).Count) { throw "under 44 px: $(@($small | Select-Object -Unique) -join '; ')" }
            }
            # AMBER 12-01 3:16 am (D): the panel has two fixed places, left for cut, look, check, post, mirrored right for understand, story, sound; it never covers the
            # section it speaks for. Every section's panel, as a list and as its desk, at 1448 x 860 and 1500 x 950, menu folded and open: its box against that
            # section's press outline (any point of the box inside the outline, sampled every 2 px, or any corner of the outline inside the box is an overlap)
            Check 'the panel''s two places: left (26 px in) for cut, look, check, post, right (26 px from the window''s right edge, same top and width) for understand, story, sound; no section''s panel or desk covers that section, at 1448 x 860 and 1500 x 950, menu folded and open' {
                $ovJs = @'
var P = document.getElementById('st-panel'), b = P.getBoundingClientRect(), F = window.ClipStudioStages.floor, fl = document.getElementById('st-floor').getBoundingClientRect(), sc = document.getElementById('st-scene').getBoundingClientRect(), k = F.place().k, key = window.ClipStudioStages.panel.state().key;
var pl = F.outlines[key].press.map(function (q) { return [sc.left + q[0] * k, sc.top + q[1] * k]; });
function inside(x, y, poly) { var c = false; for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) { var xi = poly[i][0], yi = poly[i][1], xj = poly[j][0], yj = poly[j][1]; if (((yi > y) !== (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi) + xi)) { c = !c; } } return c; }
var hit = null;
pl.forEach(function (q) { if (!hit && q[0] >= b.left && q[0] <= b.right && q[1] >= b.top && q[1] <= b.bottom) { hit = q; } });
for (var y = b.top; !hit && y <= b.bottom; y += 2) { for (var x = b.left; x <= b.right; x += 2) { if (inside(x, y, pl)) { hit = [x, y]; break; } } }
var gap = Infinity; pl.forEach(function (q) { var dx = Math.max(b.left - q[0], 0, q[0] - b.right), dy = Math.max(b.top - q[1], 0, q[1] - b.bottom); gap = Math.min(gap, Math.hypot(dx, dy)); });
return { key: key, mode: window.ClipStudioStages.panel.state().mode, right: P.classList.contains('right'), box: [b.left, b.top, b.right, b.bottom], fl: [fl.left, fl.right], hit: hit, gap: gap };
'@
                $seen = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false })
                        [void](Wait-WebJs $ep "innerWidth === $($sz[0]) && innerHeight === $($sz[1])" 5000); Wait-StMs 300
                        foreach ($mn in 'folded', 'open') {
                            $want = $(if ($mn -eq 'open') { 'true' } else { 'false' })
                            if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -ne $want) { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep "ClipStudio.menu.open === $want" 5000); Wait-StMs 600 }
                            foreach ($k in 'understand', 'story', 'cut', 'look', 'sound', 'check', 'post') {
                                foreach ($md in 'list', 'desk') {
                                    [void](Invoke-StJs "window.ClipStudioStages.panel.close();window.ClipStudioStages.panel.open('$k');true"); Wait-StMs 150
                                    if ($md -eq 'desk') { [void](Invoke-StJs 'document.getElementById("st-about").click();true'); [void](Wait-WebJs $ep 'document.getElementById("st-panel").contains(document.getElementById("st-desk")) && !!document.getElementById("st-desktitle")' 8000); Wait-StMs 600 }
                                    $o = Invoke-WebJsBody $ep $ovJs; $at = "$($sz -join ' x '), menu $mn, $k $md"
                                    if ($o.key -ne $k -or $o.mode -ne $md) { throw "$at : the panel shows $($o.key) $($o.mode)" }
                                    Test-WsSame $o.right ($k -in 'understand', 'story', 'sound') "$at : right place"
                                    if ($o.right) { if ([Math]::Abs(([double]$o.fl[1] - [double]$o.box[2]) - 26) -gt 1.5) { throw "$at : the right place is $([double]$o.fl[1] - [double]$o.box[2]) px from the floor's right edge" } }
                                    elseif ([Math]::Abs(([double]$o.box[0] - [double]$o.fl[0]) - 26) -gt 1.5) { throw "$at : the left place is $([double]$o.box[0] - [double]$o.fl[0]) px from the floor's left edge" }
                                    if ($o.hit) { throw "$at : the panel ($(($o.box | ForEach-Object { [int]$_ }) -join ',')) covers its own section at $(($o.hit | ForEach-Object { [int]$_ }) -join ',')" }
                                    $seen += "$at $([Math]::Round([double]$o.gap, 0))"
                                }
                            }
                        }
                        if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -eq 'true') { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep 'ClipStudio.menu.open === false' 5000); Wait-StMs 500 }
                    }
                } finally {
                    [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{})
                    if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -eq 'true') { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep 'ClipStudio.menu.open === false' 5000); Wait-StMs 500 }
                    [void](Invoke-StJs 'window.ClipStudioStages.panel.close();window.ClipStudioStages.load(true).then(function(){return true;})'); Wait-StMs 800
                }
                [void]$wsNotes.Add("panel places, nearest corner of its own section's outline to the panel box (px): $($seen -join '; ')")
            }
            # AMBER 12-01 3:16 am (B): a made-up day: Look's three rows with two different reasons (each row carries its own), Check's two rows with one reason (said once
            # in the head, red, rows names alone), Cut's two plain rows (no reason: names alone, the rail's word in the head)
            Check 'the panel''s second line says only what differs: reasons that differ ride on each row; one reason for every row is said once as the red head line and the rows are names alone; rows with none have no line; never the where-line' {
                $mkWhy = @'
(function () { var S = window.ClipStudioStages, d = JSON.parse(JSON.stringify(S.state.data)), base = d.Rows.filter(function (r) { return r.Kind === 'clip'; }), rows = [], n = 0;
  [['look', ['Needs a headline', 'Not at the level', 'Needs a headline'], true], ['check', ['The check stopped it', 'The check stopped it'], true], ['cut', ['', ''], false]].forEach(function (g) {
    g[1].forEach(function (w, i) { var r = JSON.parse(JSON.stringify(base[n++ % base.length])); r.Key = g[0] + '-' + i; r.Stage = g[0]; r.Counted = true; r.NeedsYou = g[2]; r.Short = w; r.Where = 'WHERE LINE'; rows.push(r); }); });
  d.Rows = rows; S.state.data = d; return rows.length; })()
'@
                try {
                    [void](Invoke-StJs $mkWhy)
                    $rail = @{}; foreach ($r in @($jp.Rail)) { $rail[[string]$r.Id] = $r }
                    [void](Invoke-StJs "window.ClipStudioStages.panel.open('look');true"); Wait-StMs 150; $o = Get-StPan
                    Test-WsSame (@($o.rows | ForEach-Object { [string]$_.b }) -join '|') 'Needs a headline|Not at the level|Needs a headline' 'Look: each row its own reason'
                    Test-WsSame $o.state $rail['look'].Word 'Look: the head keeps the rail''s word'
                    [void](Invoke-StJs "window.ClipStudioStages.panel.open('check');true"); Wait-StMs 150; $o = Get-StPan
                    Test-WsSame (@($o.rows | ForEach-Object { [string]$_.b }) -join '|') '|' 'Check: the rows are names alone'
                    Test-WsSame "$($o.state)|$($o.stateRed)" 'The check stopped it|True' 'Check: the one reason, said once, red, in the head'
                    [void](Invoke-StJs "window.ClipStudioStages.panel.open('cut');true"); Wait-StMs 150; $o = Get-StPan
                    Test-WsSame (@($o.rows | ForEach-Object { [string]$_.b }) -join '|') '|' 'Cut: rows with no reason have no line'
                    Test-WsSame $o.state $rail['cut'].Word 'Cut: the rail''s word'
                    if (@($o.words | Where-Object { $_ -match 'WHERE LINE' }).Count) { throw 'the where-line is in the panel' }
                } finally { [void](Invoke-StJs 'window.ClipStudioStages.panel.close();window.ClipStudioStages.load(true).then(function(){return true;})'); Wait-StMs 800 }
            }
            # ---------- slice 3 (12-01): a clip pressed in a panel opens its card; Open clip opens today's clip view as a screen of its own ----------
            $cdJs = @'
var P = document.getElementById('st-panel'), S = window.ClipStudioStages.panel.state(), C = document.getElementById('st-pancard'), im = document.querySelector('#st-cardstill img'), sb = document.getElementById('st-cardstill');
var ae = document.activeElement, an = ae ? (ae.id || ae.getAttribute('data-key') || '') : '';
var golds = Array.prototype.filter.call(document.querySelectorAll('button.ui-main'), function (b) { var r = b.getBoundingClientRect(); return b.offsetParent && getComputedStyle(b).visibility === 'visible' && r.width > 0 && r.bottom > 0 && r.top < innerHeight; }).map(function (b) { return b.id || b.textContent.trim(); });
var bk = document.getElementById('st-panback'), op = document.getElementById('st-cardopen'), wv = document.getElementById('st-cardwhere');
var ks = Array.prototype.map.call(C.querySelectorAll('.st-cardk'), function (x) { return x.textContent; });
return { open: !P.hidden, key: S.key, mode: S.mode, clip: S.clip, shown: !C.hidden, title: document.getElementById('st-cardtitle').textContent, where: wv.textContent, whereRed: wv.classList.contains('red'), whereColor: getComputedStyle(wv).color,
  ks: ks, checks: document.getElementById('st-cardchecks').textContent, open1: op.textContent.trim(), openH: op.getBoundingClientRect().height, back: bk.textContent, backH: bk.getBoundingClientRect().height, backShown: !bk.hidden, backChev: bk.querySelectorAll('svg polyline').length,
  still: sb.hidden ? null : (im ? { src: im.getAttribute('src'), done: im.complete && im.naturalWidth > 0, nw: im.naturalWidth, nh: im.naturalHeight, w: im.getBoundingClientRect().width, h: im.getBoundingClientRect().height } : 'box'), stillBoxShown: !sb.hidden && sb.getBoundingClientRect().width > 0,
  golds: golds, active: an, activeIn: P.contains(ae), bad: getComputedStyle(document.documentElement).getPropertyValue('--bad').trim(),
  reason: Array.prototype.map.call(document.querySelectorAll('#st-cardreason p'), function (x) { return x.textContent; }), reasonShown: !document.getElementById('st-cardreason').hidden, reasonUnder: wv.parentNode.contains(document.getElementById('st-cardreason')) && !!(wv.compareDocumentPosition(document.getElementById('st-cardreason')) & 4),
  reasonCut: Array.prototype.some.call(document.querySelectorAll('#st-cardreason p'), function (x) { var s = getComputedStyle(x); return x.scrollWidth > x.clientWidth + 1 || s.textOverflow === 'ellipsis' || s.whiteSpace === 'nowrap' || /\.\.\.$/.test(x.textContent); }) };
'@
            function Get-StCard { return (Invoke-WebJsBody $ep $cdJs) }
            Check 'slice 3: a clip row in a section''s panel opens its card in the panel''s place (click, Enter, Space): its name, its still at its own proportions (no picture box without one), Where it is now with the row''s Where (red when it needs him), Checks with the row''s checks line, ONE gold Open clip and no other gold on screen; controls 44 px; focus goes in; the way back (the stage''s name, a back chevron) returns to the rows with focus on that row; Escape closes the panel' {
                [void](Invoke-StJs 'window.ClipStudioStages.panel.close();document.getElementById("page-stages").scrollTop=0;true'); Wait-StMs 200
                $jc = Get-WsJson $wp '/api/stages'; $n = 0; $seen = @()
                foreach ($s in @($jc.Stations)) {
                    $rows = @($jc.Rows | Where-Object { $_.Stage -eq $s.Key -and $_.Counted -and $_.Kind -eq 'clip' })
                    foreach ($row in $rows) {
                        [void](Invoke-StJs "window.ClipStudioStages.panel.open('$($s.Key)');true"); Wait-StMs 150
                        $kq = ConvertTo-Json -Compress -InputObject ([string]$row.Key)
                        $how = @('click', 'Enter', 'Space')[$n % 3]; $n++
                        if ($how -eq 'click') { [void](Invoke-StJs "Array.prototype.filter.call(document.querySelectorAll('#st-panlist .st-panrow'), function (b) { return b.getAttribute('data-key') === $kq; })[0].click();true") }
                        else { [void](Invoke-StJs "Array.prototype.filter.call(document.querySelectorAll('#st-panlist .st-panrow'), function (b) { return b.getAttribute('data-key') === $kq; })[0].focus();true"); Send-StKey $how }
                        [void](Wait-WebJs $ep '(function(){var i=document.querySelector("#st-cardstill img");return !i||(i.complete&&i.naturalWidth>0);})()' 8000); Wait-StMs 150
                        $o = Get-StCard; $at = "$($s.Key) / $($row.Key) ($how)"
                        if (-not $o.open -or $o.mode -ne 'card' -or $o.clip -cne [string]$row.Key -or -not $o.shown) { throw "$at : no card ($($o.open) $($o.mode) $($o.clip))" }
                        Test-WsSame $o.title (([string]$row.Name) -replace 'Hook cut', 'Opening cut') "$at : the card's name (the row's)"
                        Test-WsSame (@($o.ks) -join '|') 'Where it is now|Checks' "$at : the card's two heads (today's column heads)"
                        Test-WsSame $o.where ((([string]$row.Where) -replace 'Hook cut', 'Opening cut').Trim()) "$at : Where it is now (the row's Where)"
                        Test-WsSame $o.whereRed ([bool]$row.NeedsYou) "$at : the Where is red exactly when it needs him"
                        # slice 3b, ruling 4: the whole reason under Where it is now: the row's Reason (the Needs-you list's own), each of its lines, wrapped, never cut
                        # item 3 (AMBER 12-01 8:46 am): a line that opens with this clip's own name as the engine writes it (In "<name>": , Stages.ps1:669) from the words after it
                        $own = 'In "' + ([string]$row.Name -replace 'Hook cut', 'Opening cut') + '": '
                        $rw = @(([string]$row.Reason -replace 'Hook cut', 'Opening cut').Split("`n") | ForEach-Object { $x = $_; if ($x.StartsWith($own, [StringComparison]::Ordinal) -and $x.Length -gt $own.Length) { $x = $x.Substring($own.Length) }; $x.Trim() } | Where-Object { $_ })
                        Test-WsSame (@($o.reason) -join '|') ($rw -join '|') "$at : the whole reason (the row's Reason, line by line, this clip's own name not said again)"
                        Test-WsSame $o.reasonShown ([bool]$rw.Count) "$at : the reason shown exactly when the row has one"
                        if ($rw.Count -and (-not $o.reasonUnder -or $o.reasonCut)) { throw "$at : the reason under Where it is now $($o.reasonUnder), cut $($o.reasonCut)" }
                        if ($rw.Count) { $jn = @($jc.Needs.Items | Where-Object { $_.Reason -ceq [string]$row.Reason }); if (-not $jn.Count) { throw "$at : no Needs-you item has this reason" } }
                        Test-WsSame $o.checks (([string]$row.Checks -replace 'Hook cut', 'Opening cut') -replace ' checks passed$', ' passed') "$at : Checks (the list's own short line)"
                        Test-WsSame $o.open1 'Open clip' "$at : the gold button's words"
                        Test-WsSame (@($o.golds) -join ',') 'st-cardopen' "$at : one gold on screen, Open clip"
                        if ([string]$row.Still) {
                            if (-not $o.still -or $o.still -eq 'box' -or -not $o.still.done) { throw "$at : the still did not load ($($o.still | ConvertTo-Json -Compress))" }
                            Test-WsSame $o.still.src ('/media/still?path=' + [Uri]::EscapeDataString([string]$row.Still) + '&at=1') "$at : the still's address (today's)"
                            $rn = [double]$o.still.nw / [double]$o.still.nh; $rd = [double]$o.still.w / [double]$o.still.h
                            if ([Math]::Abs($rd - $rn) / $rn -gt 0.02 -or [double]$o.still.w -gt 90.5 -or [double]$o.still.h -gt 160.5) { throw "$at : the still is drawn $($o.still.w) x $($o.still.h) from $($o.still.nw) x $($o.still.nh)" }
                            $seen += "$($row.Key): still $([Math]::Round([double]$o.still.w,1)) x $([Math]::Round([double]$o.still.h,1)) of $($o.still.nw) x $($o.still.nh)"
                        } elseif ($o.stillBoxShown -or $o.still) { throw "$at : a picture box with no still" }
                        if ([double]$o.openH -lt 43.5 -or [double]$o.backH -lt 43.5) { throw "$at : Open clip $($o.openH) px, the way back $($o.backH) px" }
                        $r = @($jc.Rail | Where-Object { $_.Id -eq $s.Key })[0]; Test-WsSame "$($o.back)|$($o.backChev)" "$($r.Title)|1" "$at : the way back (the stage's name and a back chevron)"
                        if (-not $o.activeIn) { throw "$at : focus did not go into the card (it is on $($o.active))" }
                        [void](Invoke-StJs 'document.getElementById("st-panback").click();true'); Wait-StMs 150
                        $o = Get-StCard; if ($o.mode -ne 'list') { throw "$at : back left the card in $($o.mode)" }; Test-WsSame $o.active ([string]$row.Key) "$at : focus back on the row"
                        Invoke-StJs "Array.prototype.filter.call(document.querySelectorAll('#st-panlist .st-panrow'), function (b) { return b.getAttribute('data-key') === $kq; })[0].click();true" | Out-Null; Wait-StMs 150
                        Send-StKey 'Escape'; Wait-StMs 200; $o = Get-StCard; if ($o.open) { throw "$at : Escape did not close the card's panel" }; Test-WsSame $o.active $s.Key "$at : focus back on the section after Escape"
                    }
                }
                if (-not $n) { throw 'no clip row in any panel to open a card from' }
                [void]$wsNotes.Add("cards opened: $n; $($seen -join '; ')")
            }
            Check 'slice 3: a waiting moment in Story''s panel does what today''s Needs-you button for it does (Do desk, Story): the Story writer''s desk, in the panel''s place' {
                try {
                    [void](Invoke-StJs '(function () { var S = window.ClipStudioStages, d = JSON.parse(JSON.stringify(S.state.data)); d.Rows = [{ Kind: "wait", Key: "wait:1", Name: "A clip at 1:00", Where: "Waiting for you, at the Story writer", Stage: "story", NeedsYou: true, Counted: true, Short: "Story is waiting for you" }]; S.state.data = d; S.panel.open("story"); document.querySelector("#st-panlist .st-panrow").click(); return true; })()')
                    if (-not (Wait-WebJs $ep 'window.ClipStudioStages.panel.state().mode === "desk" && document.getElementById("st-panel").contains(document.getElementById("st-desk")) && !!document.getElementById("st-desktitle")' 10000)) { throw "the waiting moment did not open the desk: $((Get-StCard) | ConvertTo-Json -Compress)" }
                    $o = Get-StPan; Test-WsSame "$($o.key)|$($o.mode)" 'story|desk' 'the Story writer''s desk in the panel'
                } finally { [void](Invoke-StJs 'window.ClipStudioStages.panel.close();window.ClipStudioStages.load(true).then(function(){return true;})'); Wait-StMs 800 }
            }
            Check 'slice 3: Open clip shows today''s clip view as a screen of its own (the floor not drawn, the header''s words and status line shown, its title the clip''s); its crumb button, All clips and Escape each return to the floor with the same section''s panel open and focus on that clip''s row' {
                $jc = Get-WsJson $wp '/api/stages'; $row = @($jc.Rows | Where-Object { $_.Kind -eq 'clip' -and $_.Counted })[0]; if (-not $row) { throw 'no clip in a panel' }
                $kq = ConvertTo-Json -Compress -InputObject ([string]$row.Key); $cj = Get-WsJson $wp ("/api/stages/clip?rec=$refQ&clip=" + [Uri]::EscapeDataString([string]$row.Key))
                foreach ($way in 'crumb', 'All clips', 'Escape') {
                    [void](Invoke-StJs "window.ClipStudioStages.panel.open('$($row.Stage)');window.ClipStudioStages.panel.card($kq);true"); Wait-StMs 150
                    [void](Invoke-StJs 'document.getElementById("st-cardopen").click();true')
                    if (-not (Wait-WebJs $ep ('!document.getElementById("st-clip").hidden && !!document.getElementById("st-cliptitle") && document.getElementById("st-cliptitle").textContent === ' + (ConvertTo-Json -InputObject ([string]$cj.Name))) 15000)) { throw "$way : the clip view did not open" }
                    Wait-StMs 300
                    $v = Invoke-WebJsBody $ep 'var p = document.getElementById("page-stages"), c = document.getElementById("st-clip").getBoundingClientRect(); return { floor: document.getElementById("st-floor").hidden, rec: !document.getElementById("st-rec"), atFloor: p.classList.contains("st-atfloor"), brand: getComputedStyle(document.querySelector("#header .brand")).visibility, status: getComputedStyle(document.getElementById("status-line")).visibility, top: c.top, scroll: p.scrollTop, panel: !document.getElementById("st-panel").hidden, sendSeats: document.querySelectorAll("#st-sendseat [role=radio]").length };'
                    if (-not $v.floor -or -not $v.rec -or $v.panel) { throw "$way : the floor ($($v.floor)), today's page ($($v.rec)) or the panel ($($v.panel)) is drawn behind the clip view" }
                    if ($v.atFloor -or $v.brand -ne 'visible' -or $v.status -ne 'visible') { throw "$way : the header over the clip view: at-floor $($v.atFloor), words $($v.brand), status $($v.status)" }
                    if ([double]$v.top -gt 200 -or [double]$v.scroll -ne 0) { throw "$way : the clip view starts at $($v.top) (scrolled $($v.scroll))" }
                    Test-WsSame $v.sendSeats 5 "$way : the clip view whole (its five send-back seats)"
                    if ($way -eq 'crumb') { [void](Invoke-StJs 'document.getElementById("st-back").click();true') }
                    elseif ($way -eq 'All clips') { [void](Invoke-StJs 'Array.prototype.filter.call(document.querySelectorAll("#st-clip button"), function (x) { return x.textContent === "All clips"; })[0].click();true') }
                    else { [void](Invoke-StJs 'if (document.activeElement) { document.activeElement.blur(); } true'); Send-StKey 'Escape' }
                    if (-not (Wait-WebJs $ep "!document.getElementById('st-floor').hidden && !document.getElementById('st-panel').hidden && window.ClipStudioStages.panel.state().key === '$($row.Stage)'" 10000)) { throw "$way : not back on the floor with the $($row.Stage) panel open" }
                    Wait-StMs 300
                    $b = Invoke-WebJsBody $ep 'var a = document.activeElement; return { active: a ? (a.getAttribute("data-key") || a.id) : "", clipHidden: document.getElementById("st-clip").hidden, atFloor: document.getElementById("page-stages").classList.contains("st-atfloor"), scroll: document.getElementById("page-stages").scrollTop, mode: window.ClipStudioStages.panel.state().mode };'
                    if (-not $b.clipHidden -or -not $b.atFloor -or [double]$b.scroll -ne 0 -or $b.mode -ne 'list') { throw "$way : back: clip hidden $($b.clipHidden), at floor $($b.atFloor), scroll $($b.scroll), mode $($b.mode)" }
                    Test-WsSame $b.active ([string]$row.Key) "$way : focus on the clip's row"
                    [void](Invoke-StJs 'window.ClipStudioStages.panel.close();true')
                }
            }
            # the engine's gold actions (Stages-Model.ps1 Get-StMain: rest, handon, clip, made, review, home), each pressed on the floor's gold button, end to end
            Check 'slice 3: each of the engine''s gold actions pressed on the floor: rest (Hand on to the Editor) and handon start their jobs (the status line says so; rest is refused with no run waiting), clip opens the first clip''s card in its section''s panel, made opens the Library, review Found clips, home Recordings' {
                $jc = Get-WsJson $wp '/api/stages'; $cl = @($jc.Rows | Where-Object { $_.Kind -eq 'clip' -and $_.Counted -and $_.NeedsYou })[0]; if (-not $cl) { $cl = @($jc.Rows | Where-Object { $_.Kind -eq 'clip' -and $_.Counted })[0] }
                $mains = [ordered]@{
                    rest = @{ Text = 'Hand on to the Editor'; Do = 'rest'; Tip = 'x' }; handon = @{ Text = 'Hand on to the Designer'; Do = 'handon'; Tip = 'x' }; clip = @{ Text = 'See what needs you'; Do = 'clip'; Clip = [string]$cl.Key; Tip = 'x' }
                    made = @{ Text = 'Watch in the Library'; Do = 'made'; Clip = [string]$cl.Key; Rel = [string]$cl.Still; Tip = 'x' }; review = @{ Text = 'Open Found clips'; Do = 'review'; Tip = 'x' }; home = @{ Text = 'Go to Recordings'; Do = 'home'; Tip = 'x' }
                }
                $said = @()
                foreach ($k in $mains.Keys) {
                    [void](Invoke-StJs 'ClipStudio.showPage("stages", {}); true'); [void](Wait-WebJs $ep '!document.getElementById("page-stages").hidden && !document.getElementById("st-floor").hidden' 10000); Wait-StMs 500
                    $mj = ConvertTo-Json -Compress -InputObject $mains[$k]
                    [void](Invoke-StJs "(function(){var S=window.ClipStudioStages;S.state.data.Main=$mj;document.getElementById('st-main').click();return true;})()")
                    if ($k -in 'rest', 'handon') {
                        # the job is started through the stand-in (the page's own POST: /api/stages/rest or /hand-on); the gold button says Handing on... until it ends
                        if (-not (Wait-WebJs $ep 'document.getElementById("st-status").textContent.length > 0' 10000)) { throw "$k : nothing was said on the status line" }
                        $t = Invoke-StJs 'document.getElementById("st-status").textContent'; $g = Invoke-StJs 'document.getElementById("st-main").textContent.trim()'
                        # slice 3b, ruling 2 (AMBER 12-01 5:56 am): while the job runs its words show beside the gold chip, on its left, one line, the live region kept
                        $b = Invoke-WebJsBody $ep 'var s = document.getElementById("st-status"), c = document.getElementById("st-goldchip"), r = s.getBoundingClientRect(), q = c.getBoundingClientRect(), cs = getComputedStyle(s), jb = window.ClipStudioStages.state.jobs.main; return { job: !!(jb && jb.running), shown: !s.hidden && r.width > 0, row: document.getElementById("st-goldrow").contains(s) && document.getElementById("st-floor").contains(s), left: r.right <= q.left, mid: Math.abs((r.top + r.bottom) / 2 - (q.top + q.bottom) / 2), lines: Math.round((r.height - parseFloat(cs.paddingTop) - parseFloat(cs.paddingBottom)) / parseFloat(cs.lineHeight)), role: s.getAttribute("role"), live: s.getAttribute("aria-live"), running: !!(jb && jb.running) };'
                        if ($b.running -and (-not $b.shown -or -not $b.row -or -not $b.left -or [double]$b.mid -gt 1 -or [int]$b.lines -ne 1)) { throw "$k : the progress words while the job runs: shown $($b.shown), beside the chip $($b.row) $($b.left), centre off by $($b.mid) px, $($b.lines) line(s)" }
                        Test-WsSame "$($b.role)|$($b.live)" 'status|polite' "$k : the progress words keep their live region"
                        $ended = Wait-WebJs $ep '!document.getElementById("st-main").disabled' 30000; $t2 = Invoke-StJs 'document.getElementById("st-status").textContent'
                        if (-not $ended) { throw "$k : the job did not end: $t2" }
                        # item 2 (AMBER 12-01 8:46 am): the job's last line stays beside the chip once it ended (how it goes is proven by the item 2 checks)
                        Wait-StMs 200; $t2 = Invoke-StJs 'document.getElementById("st-status").textContent'
                        if ([bool](Invoke-StJs 'document.getElementById("st-status").hidden') -or -not $t2 -or $t2 -like 'Started.*') { throw "$k : the job's last line is not kept after it ended: '$t2'" }
                        $said += "$k -> '$t' beside the chip$(if (-not $b.running) { ' (the job had ended before it was measured)' }) (the gold button: '$g'), then its last line kept: '$t2'"
                        [void](Invoke-StJs 'window.ClipStudioStages.job.gone(); true')
                    } elseif ($k -eq 'clip') {
                        Wait-StMs 300; $o = Get-StCard
                        Test-WsSame "$($o.open)|$($o.key)|$($o.mode)|$($o.clip)" "True|$($cl.Stage)|card|$($cl.Key)" 'clip : the first clip''s card in its section''s panel'
                        [void](Invoke-StJs 'window.ClipStudioStages.panel.close();true')
                    } else {
                        $pg = @{ made = 'library'; review = 'review'; home = 'home' }[$k]
                        if (-not (Wait-WebJs $ep "!!document.getElementById('page-$pg') && !document.getElementById('page-$pg').hidden && document.getElementById('page-stages').hidden" 15000)) { throw "$k : the $pg page did not open" }
                        $said += "$k -> page $pg"
                    }
                }
                [void](Invoke-StJs 'ClipStudio.showPage("stages", {}); true'); [void](Wait-WebJs $ep '!document.getElementById("page-stages").hidden' 10000)
                [void](Wait-WebJs $ep '!document.getElementById("st-main").disabled' 20000); [void](Invoke-StJs 'window.ClipStudioStages.load(true).then(function(){return true;})'); Wait-StMs 800
                [void]$wsNotes.Add("gold actions pressed: $($said -join '; ')")
            }
            # AMBER 12-01 3:43 am: the panel's glass is C (tint 0.26 where the window frosts); the red line stays his red at 15 px, medium. Its longest words: Get-StNeedShort
            # (Stages-Model.ps1:158-165) gives Get-ClipStoppedShort (Stages.ps1:562-567: a check's short name, the longest 'Too much song, too few of your words', and
            # 'and N more'), 'Needs a headline', 'Not at the level', 'The check stopped it', or a Needs head (Stages.ps1:665, :674, :675: 'Story is waiting for you',
            # 'Story writer's desk is waiting for you', 'N clips were changed by you'). The longest, with two figures of more, must sit on one line or two, never cut.
            Check 'the red line in the panel''s head: his red, 15 px, medium; the longest reason the engine can give stays whole on one or two lines at 1448 x 860' {
                try {
                    [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 860; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep 'innerWidth === 1448' 5000); Wait-StMs 300
                    $long = 'Too much song, too few of your words and 12 more'
                    $o = Invoke-WebJsBody $ep ('var S = window.ClipStudioStages, d = JSON.parse(JSON.stringify(S.state.data)), base = d.Rows.filter(function (r) { return r.Kind === "clip"; })[0]; d.Rows = [0, 1].map(function (i) { var r = JSON.parse(JSON.stringify(base)); r.Key = "red-" + i; r.Stage = "look"; r.Counted = true; r.NeedsYou = true; r.Short = ' + (ConvertTo-Json $long) + '; return r; }); S.state.data = d; S.panel.open("look");' +
                        ' var e = document.getElementById("st-panstate"), s = getComputedStyle(e), r = e.getBoundingClientRect(); return { t: e.textContent, red: e.classList.contains("red"), c: s.color, size: s.fontSize, weight: s.fontWeight, face: s.fontFamily, lines: Math.round(r.height / parseFloat(s.lineHeight)), over: e.scrollWidth > e.clientWidth + 1, ellipsis: s.textOverflow, bad: getComputedStyle(document.documentElement).getPropertyValue("--bad").trim() };')
                    Test-WsSame $o.t $long 'the longest reason, whole'; Test-WsSame "$($o.red)|$($o.c)" 'True|rgb(255, 59, 48)' 'his red'
                    Test-WsSame "$($o.size)|$($o.weight)" '15px|500' 'the red line''s size and weight'
                    if ([int]$o.lines -gt 2 -or $o.over -or $o.ellipsis -eq 'ellipsis') { throw "the longest reason: $($o.lines) lines, over $($o.over), $($o.ellipsis)" }
                    [void]$wsNotes.Add("the red line: '$($o.t)' on $($o.lines) line(s), $($o.size) $($o.weight) in $($o.face)")
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); [void](Invoke-StJs 'window.ClipStudioStages.panel.close();window.ClipStudioStages.load(true).then(function(){return true;})'); Wait-StMs 800 }
            }
            Check 'contrast: every word in the panel (its rows, its desk''s first screen, a clip''s card), in the title''s menu and in the job''s progress words beside the gold chip (one line, left of the chip) against what is behind it (the mock''s method: the words made clear, the 2 % worst pixel under each), 7:1 or better and the red line 4.5:1 or better at 1448 x 860 and 1500 x 950, the lowest said' {
                Add-Type -AssemblyName System.Drawing
                # each word's box is cut to every clipping or scrolling box between it and the panel (their inside, borders and scroll bars left out), then
                # to the panel; the pixel box is end-exclusive (a box never takes the row or column past its own edge). A word wholly drawn is measured where it
                # stands; a word partly drawn is measured on its drawn part where it stands AND whole after it is scrolled into view; a word not drawn at all
                # is measured only after it is scrolled into view (AMBER 12-01 6:11 am: every word is measured). A word no scroll shows whole is the page's
                # fault: the check fails on it and names it. Scroll positions are put back after each state.
                $cwJs = @'
var R = document.querySelector(SEL), nodes = [], saved = [];
var clipOf = function (a) { var s = getComputedStyle(a); if (s.display === 'inline' || s.display === 'contents' || (s.overflowX === 'visible' && s.overflowY === 'visible')) { return null; } var b = a.getBoundingClientRect(), l = b.left + a.clientLeft, t = b.top + a.clientTop; return { a: a, k: [l, t, l + a.clientWidth, t + a.clientHeight], scroll: /auto|scroll/.test(s.overflowX + ' ' + s.overflowY) }; };
var walk = function () { nodes = []; var tw = document.createTreeWalker(R, NodeFilter.SHOW_TEXT); while (tw.nextNode()) { var tn = tw.currentNode; if (!tn.textContent.trim()) { continue; } var pe = tn.parentElement; if (getComputedStyle(pe).visibility !== 'visible') { continue; }
  var hid = false; for (var a = pe; a && a !== R.parentElement; a = a.parentElement) { if (a.hidden || getComputedStyle(a).display === 'none') { hid = true; break; } } if (!hid) { nodes.push(tn); } } };
var clips = function (tn) { var out = []; for (var a = tn.parentElement; a; a = a.parentElement) { var k = clipOf(a); if (k) { out.push(k); } if (a === R) { break; } } return out; };
var name = function (a) { return a.id ? '#' + a.id : (typeof a.className === 'string' && a.className ? '.' + a.className.split(' ')[0] : a.tagName); };
var at = function (i) {
  if (!nodes[i] || !nodes[i].isConnected) { walk(); } var tn = nodes[i]; if (!tn) { return { i: i, t: '(gone)', gone: true, size: false, whole: false, seen: false, by: '' }; }
  var rg = document.createRange(); rg.selectNodeContents(tn); var r = rg.getBoundingClientRect(), C = R.getBoundingClientRect(), cs = clips(tn), by = [], e = 0.5;
  var x0 = Math.max(r.left, C.left), y0 = Math.max(r.top, C.top), x1 = Math.min(r.right, C.right), y1 = Math.min(r.bottom, C.bottom);
  cs.forEach(function (k) { x0 = Math.max(x0, k.k[0]); y0 = Math.max(y0, k.k[1]); x1 = Math.min(x1, k.k[2]); y1 = Math.min(y1, k.k[3]); by.push(name(k.a)); });
  var size = r.width > 0 && r.height > 0;
  return { i: i, t: tn.textContent.trim().slice(0, 40), c: getComputedStyle(tn.parentElement).color, size: size, seen: size && x1 > x0 && y1 > y0, whole: size && x0 <= r.left + e && y0 <= r.top + e && x1 >= r.right - e && y1 >= r.bottom - e, box: [Math.floor(x0), Math.floor(y0), Math.ceil(x1), Math.ceil(y1)], by: by.join(' > ') };
};
var scrollIn = function (i) {
  if (!nodes[i] || !nodes[i].isConnected) { walk(); } var tn = nodes[i]; if (!tn) { return at(i); }
  clips(tn).forEach(function (k0) { if (!k0.scroll) { return; } var a = k0.a; if (!saved.some(function (s) { return s.a === a; })) { saved.push({ a: a, top: a.scrollTop, left: a.scrollLeft }); }
    var k = clipOf(a).k, rg = document.createRange(); rg.selectNodeContents(tn); var r = rg.getBoundingClientRect();
    if (r.bottom > k[3]) { a.scrollTop += Math.ceil(r.bottom - k[3]); } r = rg.getBoundingClientRect(); if (r.top < k[1]) { a.scrollTop -= Math.ceil(k[1] - r.top); }
    r = rg.getBoundingClientRect(); if (r.right > k[2]) { a.scrollLeft += Math.ceil(r.right - k[2]); } r = rg.getBoundingClientRect(); if (r.left < k[0]) { a.scrollLeft -= Math.ceil(k[0] - r.left); } });
  return at(i);
};
walk();
window.__stCw = { at: at, scrollIn: scrollIn, all: function () { var o = []; for (var i = 0; i < nodes.length; i++) { o.push(at(i)); } return o; }, restore: function () { saved.forEach(function (s) { s.a.scrollTop = s.top; s.a.scrollLeft = s.left; }); saved = []; } };
return nodes.length;
'@
                function Get-StLum([double]$r, [double]$g, [double]$b) { $f = { param($v) $v = $v / 255; if ($v -le 0.03928) { $v / 12.92 } else { [Math]::Pow(($v + 0.055) / 1.055, 2.4) } }; return 0.2126 * (& $f $r) + 0.7152 * (& $f $g) + 0.0722 * (& $f $b) }
                # the words made clear by one style sheet of the test's own (a redraw of the desk keeps them clear), taken away after the picture
                # (the page's CSP refuses a <style> element; a rule put into the shell's own sheet through the CSSOM is allowed, and taken out after)
                function Save-StClearShot([string]$sel, [string]$png) {
                    [void](Invoke-StJs "(function(){var sh=document.styleSheets[0];window.__stClear=sh.insertRule('$sel, $sel * { color: transparent !important; -webkit-text-fill-color: transparent !important; }', sh.cssRules.length);return 1;})()"); Wait-StMs 300
                    Save-WebShot $ep $png
                    if ($env:CLIPSTUDIO_WEB_STAGES_SHOTS) { Copy-Item -LiteralPath $png -Destination $env:CLIPSTUDIO_WEB_STAGES_SHOTS }
                    [void](Invoke-StJs "(function(){document.styleSheets[0].deleteRule(window.__stClear);return 1;})()")
                }
                # a word's colour against the 2 % worst pixel of its box (end-exclusive: x0 <= x < x1, y0 <= y < y1)
                function Measure-StWord($bmp, $wd) {
                    $cm = [regex]::Match([string]$wd.c, 'rgba?\(([\d.]+),\s*([\d.]+),\s*([\d.]+)'); $lt = Get-StLum ([double]$cm.Groups[1].Value) ([double]$cm.Groups[2].Value) ([double]$cm.Groups[3].Value)
                    $x0 = [Math]::Max(0, [int]$wd.box[0]); $y0 = [Math]::Max(0, [int]$wd.box[1]); $x1 = [Math]::Min($bmp.Width, [int]$wd.box[2]); $y1 = [Math]::Min($bmp.Height, [int]$wd.box[3])
                    $ls = New-Object Collections.Generic.List[double]
                    for ($y = $y0; $y -lt $y1; $y++) { for ($x = $x0; $x -lt $x1; $x++) { $p = $bmp.GetPixel($x, $y); $ls.Add((Get-StLum $p.R $p.G $p.B)) } }
                    if (-not $ls.Count) { return $null }
                    $arr = $ls.ToArray(); [Array]::Sort($arr); $mean = ($arr | Measure-Object -Average).Average
                    $worst = $(if ($lt -gt $mean) { $arr[[int][Math]::Floor(($arr.Length - 1) * 0.98)] } else { $arr[[int][Math]::Floor(($arr.Length - 1) * 0.02)] })
                    $hi = [Math]::Max($lt, $worst); $lo = [Math]::Min($lt, $worst)
                    return [Math]::Round(($hi + 0.05) / ($lo + 0.05), 2)
                }
                $rows = @(); $faults = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                        foreach ($state in 'panel', 'desk', 'menu', 'card', 'job', 'joberr') {
                            [void](Invoke-StJs 'window.ClipStudioStages.panel.close();true')
                            # ruling 2: the job's progress words beside the gold chip, as a Hand on shows them (the kit's line, its first words), measured on the floor at rest
                            if ($state -eq 'job') {
                                [void](Invoke-StJs 'var s = document.getElementById("st-status"); s.textContent = "Started. This takes a few minutes; you can leave this page."; s.hidden = false; true'); Wait-StMs 300
                                $jb = Invoke-WebJsBody $ep 'var s = document.getElementById("st-status"), r = s.getBoundingClientRect(), q = document.getElementById("st-goldchip").getBoundingClientRect(), cs = getComputedStyle(s); return { left: r.right <= q.left, gap: q.left - r.right, mid: Math.abs((r.top + r.bottom) / 2 - (q.top + q.bottom) / 2), lines: Math.round((r.height - parseFloat(cs.paddingTop) - parseFloat(cs.paddingBottom)) / parseFloat(cs.lineHeight)), inWin: r.left >= 0 };'
                                if (-not $jb.left -or [double]$jb.mid -gt 1 -or [int]$jb.lines -ne 1 -or -not $jb.inWin) { $faults += "the progress words at $($sz[0]): left of the chip $($jb.left), centre off $($jb.mid) px, $($jb.lines) line(s), in the window $($jb.inWin)" }
                            }
                            # item 2: a job's error line, as the page draws it when a job fails (his red, a button), measured on the floor at rest (red: 4.5:1)
                            elseif ($state -eq 'joberr') { [void](Invoke-StJs 'window.ClipStudioStages.job.say("It stopped with an error. Nothing that was there has been lost.", "bad"); true'); Wait-StMs 300 }
                            elseif ($state -eq 'menu') { [void](Invoke-StJs 'document.getElementById("st-floortitle").click();document.getElementById("st-mfolder").click();true') } else { [void](Invoke-StJs "window.ClipStudioStages.panel.open('look');true") }
                            if ($state -eq 'card') { [void](Invoke-StJs 'var b = document.querySelector("#st-panlist .st-panrow.clip"); if (b) { b.click(); } true'); [void](Wait-WebJs $ep '(function(){var i=document.querySelector("#st-cardstill img");return window.ClipStudioStages.panel.state().mode==="card"&&(!i||(i.complete&&i.naturalWidth>0));})()' 8000) }
                            if ($state -eq 'desk') { [void](Invoke-StJs 'document.getElementById("st-about").click();true'); [void](Wait-WebJs $ep 'document.getElementById("st-panel").contains(document.getElementById("st-desk"))' 8000); Wait-StMs 1500 }
                            [void](Invoke-StJs 'if (document.activeElement) { document.activeElement.blur(); } true'); Wait-StMs 700
                            $sel = $(if ($state -eq 'menu') { '#st-titlemenu' } elseif ($state -in 'job', 'joberr') { '#st-status' } else { '#st-panel' }); $at = "$state $($sz[0])"; $tag = "$state-$($sz[0])-$($PSVersionTable.PSVersion.Major)"
                            [void](Invoke-WebJsBody $ep $cwJs.Replace('SEL', "'$sel'"))
                            $words = @(Invoke-WebJsBody $ep 'return window.__stCw.all();')
                            $png = Join-Path $wsTmp "contrast-$tag.png"; Save-StClearShot $sel $png
                            $pending = New-Object Collections.ArrayList
                            $bmp = [Drawing.Bitmap]::FromFile($png)
                            try {
                                foreach ($wd in $words) {
                                    if (-not $wd.size) { $faults += "'$($wd.t)' ($at): laid out with no box"; continue }
                                    if ($wd.seen) { $rt = Measure-StWord $bmp $wd; if ($null -ne $rt) { $rows += [pscustomobject]@{ At = $at; Word = [string]$wd.t; Ratio = $rt; Red = ([string]$wd.c -match '^rgba?\(255, 59, 48'); How = $(if ($wd.whole) { 'where it stands' } else { 'its drawn part where it stands' }); By = [string]$wd.by } } }
                                    if (-not $wd.whole) { [void]$pending.Add([int]$wd.i) }
                                }
                            } finally { $bmp.Dispose() }
                            $round = 0
                            while ($pending.Count) {
                                $p0 = [int]$pending[0]; $round++
                                $o = Invoke-WebJsBody $ep "var a = window.__stCw.scrollIn($p0); return { first: a, now: [$(@($pending) -join ',')].map(function (i) { return window.__stCw.at(i); }) };"
                                if (-not $o.first.whole) { $faults += "'$($o.first.t)' ($at): no scroll shows it whole (cut by $($o.first.by))" }
                                $now = @($o.now | Where-Object { $_.whole })
                                if ($now.Count) {
                                    $png2 = Join-Path $wsTmp "contrast-$tag-scrolled-$round.png"; Save-StClearShot $sel $png2
                                    $bmp = [Drawing.Bitmap]::FromFile($png2)
                                    try { foreach ($wd in $now) { $rt = Measure-StWord $bmp $wd; if ($null -eq $rt) { $faults += "'$($wd.t)' ($at): no pixel after scrolling it in"; continue }; $rows += [pscustomobject]@{ At = $at; Word = [string]$wd.t; Ratio = $rt; Red = ([string]$wd.c -match '^rgba?\(255, 59, 48'); How = 'whole after scrolling it in'; By = [string]$wd.by } } } finally { $bmp.Dispose() }
                                }
                                $done = @($now | ForEach-Object { [int]$_.i }) + @($p0)
                                foreach ($d in $done) { $pending.Remove($d) }
                            }
                            [void](Invoke-WebJsBody $ep 'window.__stCw.restore(); return 1;')
                            if ($state -eq 'job') { [void](Invoke-StJs 'var s = document.getElementById("st-status"); s.hidden = true; s.textContent = ""; true') }
                            if ($state -eq 'joberr') { [void](Invoke-StJs 'window.ClipStudioStages.job.gone(); true') }
                        }
                        [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); if (!document.getElementById("st-titlemenu").hidden) { document.getElementById("st-mfolder").click(); document.getElementById("st-floortitle").click(); } true')
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); Wait-StMs 300 }
                if (-not $rows.Count) { throw 'no words were measured' }
                # AMBER 12-01 3:43 am: every word keeps 7:1 at its worst 2 percent; his red line alone (the panel head's red state) has 4.5:1, paid in size (15 px, medium)
                $low = @($rows | Where-Object { -not $_.Red } | Sort-Object Ratio)[0]; $lowRed = @($rows | Where-Object { $_.Red } | Sort-Object Ratio)[0]
                [void]$wsNotes.Add("contrast in the panel, its desk, the menu and a card: $($rows.Count) measures, lowest $($low.Ratio):1 ('$($low.Word)', $($low.At), $($low.How)); the red line lowest $(if ($lowRed) { "$($lowRed.Ratio):1 ('$($lowRed.Word)', $($lowRed.At))" } else { 'not drawn' })")
                [void]$wsNotes.Add("contrast, lowest per state: $(@($rows | Group-Object At | ForEach-Object { $m = @($_.Group | Sort-Object Ratio)[0]; "$($_.Name) $($m.Ratio) ('$($m.Word)'$(if ($m.Red) { ', red' }), $($m.How))" }) -join '; ')")
                $sc = @($rows | Where-Object { $_.How -eq 'whole after scrolling it in' })
                $part = @($rows | Where-Object { $_.How -eq 'its drawn part where it stands' })
                $only = @($sc | Where-Object { $w = $_; -not @($part | Where-Object { $_.At -eq $w.At -and $_.Word -eq $w.Word }).Count })
                [void]$wsNotes.Add("contrast, measured only after scrolling them in: $($only.Count)$(if ($only.Count) { ", lowest $(@($only | Sort-Object Ratio)[0].Ratio): $(@($only | ForEach-Object { "$($_.Word) $($_.Ratio) ($($_.At), in $($_.By))" }) -join '; ')" })")
                [void]$wsNotes.Add("contrast, partly drawn where they stand (drawn part there, whole after scrolling in): $($part.Count)$(if ($part.Count) { ': ' + (@($part | ForEach-Object { $p = $_; $wh = @($sc | Where-Object { $_.At -eq $p.At -and $_.Word -eq $p.Word })[0]; "$($p.Word) $($p.Ratio) there, $(if ($wh) { $wh.Ratio } else { 'NOT MEASURED' }) whole ($($p.At))" }) -join '; ') })")
                $mid = @($rows | Where-Object { $_.Ratio -ge 4.5 -and $_.Ratio -lt 7 }); if ($mid.Count) { [void]$wsNotes.Add("words between 4.5 and 7: $(@($mid | ForEach-Object { "$($_.Word) $($_.Ratio) ($($_.At), $($_.How))$(if ($_.Red) { ' red' })" } | Select-Object -Unique) -join '; ')") }
                $bad = @($rows | Where-Object { ($_.Red -and $_.Ratio -lt 4.5) -or (-not $_.Red -and $_.Ratio -lt 7) })
                if ($bad.Count -or $faults.Count) { throw "$(if ($bad.Count) { "under the floor (7:1, the red line 4.5:1): $(@($bad | Select-Object -First 8 | ForEach-Object { "$($_.Word) $($_.Ratio) ($($_.At), $($_.How))" }) -join '; ')" }) $(if ($faults.Count) { "words the page cannot show: $($faults -join '; ')" })" }
            }
            # slice 3: the clips list left the page below the floor; a clip's name, its checks line and its still (no box without one) are the card's now, checked there
            Check 'no no-break space is written on the Stages page (each section''s panel and a clip''s card opened)' {
                $o = Invoke-WebJsBody $ep 'var S = window.ClipStudioStages, out = false, nb = String.fromCharCode(160); ["understand", "story", "cut", "look", "sound", "check", "post"].forEach(function (k) { S.panel.open(k); if (document.getElementById("page-stages").textContent.indexOf(nb) >= 0) { out = true; } var b = document.querySelector("#st-panlist .st-panrow.clip"); if (b) { b.click(); if (document.getElementById("page-stages").textContent.indexOf(nb) >= 0) { out = true; } } }); S.panel.close(); return out || document.getElementById("page-stages").textContent.indexOf(nb) >= 0;'
                if ($o) { throw 'a no-break space is written on the Stages page' }
            }
            # slice 3b: the same controls, reached through the floor: a section pressed and About this stage open its desk in its panel; a clip's card gives Open clip; All clips comes back to the floor
            Check 'the controls respond: a section pressed and About this stage show its desk (in its section''s panel on the floor); a clip''s card shows Open clip; Open clip shows the clip, and its All clips comes back to the floor; Show how it works opens' {
                $o = Invoke-StJs '(async function(){var w=function(ms){return new Promise(function(r){setTimeout(r,ms);});};var r={};var S=window.ClipStudioStages;document.querySelector("#st-scene .st-press[data-key=cut]").dispatchEvent(new MouseEvent("click",{bubbles:true}));await w(200);document.getElementById("st-about").click();for(var i=0;i<60&&!(document.getElementById("st-desktitle")&&document.getElementById("st-desktitle").textContent==="Editor");i++){await w(100);}r.desk=document.getElementById("st-desktitle").textContent;r.inPanel=document.getElementById("st-panel").contains(document.getElementById("st-desk"));r.top=document.getElementById("page-stages").scrollTop;r.cutrows=document.querySelectorAll("#st-deskbody .st-cut").length;document.querySelector("#st-how > button").click();await w(100);r.how=document.querySelectorAll("#st-how .st-howcols .col").length;var row=S.state.data.Rows.filter(function(x){return x.Kind==="clip"&&x.Counted;})[0];S.panel.open(row.Stage);S.panel.card(row.Key);r.opened=document.getElementById("st-cardopen").textContent.trim();document.getElementById("st-cardopen").click();for(i=0;i<60&&(!document.getElementById("st-cliptitle")||document.getElementById("st-clip").hidden);i++){await w(100);}r.clip=document.getElementById("st-cliptitle").textContent;r.seats=document.querySelectorAll("#st-sendseat [role=radio]").length;Array.prototype.filter.call(document.querySelectorAll("#st-clip button"),function(x){return x.textContent==="All clips";})[0].click();for(i=0;i<60&&document.getElementById("st-floor").hidden;i++){await w(100);}r.back=!document.getElementById("st-floor").hidden;S.panel.close();return JSON.stringify(r);})()' | ConvertFrom-Json
                if ($o.opened -notmatch '(?i)open clip') { throw "opened: $($o.opened)" }
                Test-WsSame $o.desk 'Editor' 'the desk after pressing Cut'; if (-not $o.inPanel -or [double]$o.top -ne 0) { throw "the rail's desk: in the panel $($o.inPanel), page scrolled $($o.top)" }; if ($o.cutrows -lt 1) { throw 'no cut list' }
                if (-not $o.clip) { throw 'the clip did not open' }; Test-WsSame $o.seats 5 'send-back seats'; if (-not $o.back) { throw 'All clips did not come back to the floor' }; Test-WsSame $o.how 3 'how it works columns'
            }
            # slice 3b (ruling 8): the rail left the page; its state words are each section's press's name and the panel head's (checked with the slice 3b list below)
            Check 'records are shown whole: the desk''s "Job N of 7" line, the clip picker''s full names, and a clip''s history lines, wrapped and never cut with "..."' {
                $j4 = Get-WsJson $wp '/api/stages?stage=sound'; $dk = $j4.Desk
                if (@($dk.Pick).Count -lt 2) { throw 'no clip picker to look at' }
                foreach ($p in @($dk.Pick)) { Test-WsSame $p.Text $p.Full 'the picker label is the whole name'; if ($p.Text.EndsWith('...')) { throw "cut: $($p.Text)" } }
                if (-not @($dk.Pick | Where-Object { $_.Full.Length -gt 26 }).Count) { throw 'no clip name longer than the old 26 letters to prove it with' }
                $o = Invoke-WebJsBody $ep 'var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, ok = function () { var D = document.getElementById("st-desk"); return !!(D && D.isConnected && document.querySelector("#st-desk .st-deskhead .st-sub") && window.ClipStudioStages.state.data.Desk.Stage === "sound"); }; await w(1500); for (var n = 0; n < 2 && !ok(); n++) { await window.ClipStudioStages.openDesk("sound", ""); for (var i = 0; i < 60 && !ok(); i++) { await w(100); } } return { scope: document.querySelector("#st-desk .st-deskhead .st-sub").textContent, pick: Array.prototype.map.call(document.querySelectorAll("#st-desk .st-pick [role=radio]"), function (b) { return b.textContent; }), wrap: getComputedStyle(document.querySelector("#st-desk .st-deskhead .st-sub")).whiteSpace };'
                Test-WsSame $o.scope (([string]$dk.Scope) -replace 'Hook cut', 'Opening cut') 'the scope line (the page says Opening cut for the engine''s Hook cut)'; if ($o.scope.EndsWith('...')) { throw 'the scope is cut' }
                Test-WsSame (@($o.pick) -join '|') (@($dk.Pick | ForEach-Object { $_.Full }) -join '|') 'the picker labels on the page'
                $cq = [Uri]::EscapeDataString($failClip); $cj = Get-WsJson $wp "/api/stages/clip?rec=$refQ&clip=$cq"
                $o = Invoke-WebJsBody $ep ('await window.ClipStudioStages.loadClip("' + $failClip + '"); return Array.prototype.map.call(document.querySelectorAll("#st-clip .st-hist .what"), function (e) { return e.textContent; });')
                Test-WsSame @($o).Count @($cj.Timeline).Count 'history lines on the page'
                for ($i = 0; $i -lt @($cj.Timeline).Count; $i++) { Test-WsSame @($o)[$i] (([string]@($cj.Timeline)[$i].What).Trim() -replace 'Hook cut', 'Opening cut') "history line $i"; if (@($o)[$i].EndsWith('...') -and -not ([string]@($cj.Timeline)[$i].What).EndsWith('...')) { throw "history line $i is cut" } }
            }
            Check 'the send-back seats are the framework''s vertical choice; "Pass it anyway" is the plain two-press button (armed it is outlined, never red)' {
                $o = Invoke-WebJsBody $ep ('await window.ClipStudioStages.loadClip("' + $failClip + '"); var seg = document.getElementById("st-sendseat"); var pa = document.querySelector("#st-pass > button"); var r = { vertical: seg.classList.contains("vertical"), old: document.querySelectorAll(".st-seats").length, plain: pa.classList.contains("ui-plain"), stop: pa.classList.contains("ui-stop") }; pa.click(); r.armed = pa.classList.contains("ui-armed"); var s = getComputedStyle(pa); r.red = (s.color === "rgb(255, 59, 48)" || s.borderTopColor === "rgb(255, 59, 48)"); r.text = pa.textContent; return r;')
                if (-not $o.vertical -or $o.old) { throw "the seats: vertical $($o.vertical), old class $($o.old)" }
                if (-not $o.plain -or -not $o.armed) { throw "Pass it anyway: plain $($o.plain), armed $($o.armed)" }; if ($o.red) { throw 'Pass it anyway is red when armed' }
            }
            Check 'navigate parameters: stages { rec, clip } opens that clip (clip as its base or as a finished file''s rel path), stages { rec } opens the recording' {
                $cq = [Uri]::EscapeDataString($failClip); $cj = Get-WsJson $wp "/api/stages/clip?rec=$refQ&clip=$cq"; $j5 = Get-WsJson $wp '/api/stages'
                $rel = [string]@($j5.Rows | Where-Object { $_.Key -ceq $failClip })[0].Still; if (-not $rel) { throw 'no finished file to send' }
                foreach ($arg in @(@{ rec = $refName; clip = $failClip }, @{ clip = $rel }, @{ rec = $refName; clip = $rel })) {
                    $js = 'ClipStudio.showPage("stages", ' + (ConvertTo-Json -Compress -InputObject $arg) + '); return 1;'
                    [void](Invoke-WebJsBody $ep $js)
                    if (-not (Wait-WebJs $ep ('!document.getElementById("st-clip").hidden && !!document.getElementById("st-cliptitle") && document.getElementById("st-cliptitle").textContent === ' + (ConvertTo-Json -InputObject ([string]$cj.Name))) 15000)) { throw "the clip did not open for $(ConvertTo-Json -Compress -InputObject $arg)" }
                }
                [void](Invoke-WebJsBody $ep ('ClipStudio.showPage("stages", { rec: "' + $refName + '" }); return 1;'))
                if (-not (Wait-WebJs $ep '!document.getElementById("st-floor").hidden && document.getElementById("st-clip").hidden' 15000)) { throw 'stages { rec } did not open the recording' }
            }
            # slice 3b: the reading order is the floor's alone (its sections, the title, the gold button): the rail and the Needs-you list left the page (ruling 8)
            Check 'the keyboard: Tab goes sections, title, gold button, and nothing of the page after them (no rail, no Needs-you list); Enter on a section opens its panel; the focused control shows a ring' {
                [void](Invoke-StJs 'window.ClipStudioStages.panel.close();document.activeElement&&document.activeElement.blur();window.scrollTo(0,0);document.getElementById("page-stages").scrollTop=0;true')
                [void](Invoke-StJs 'document.querySelector("#st-scene .st-press").focus();true')
                $seq = @(); for ($i = 0; $i -lt 9; $i++) { Send-StKey 'Tab'; $seq += (Invoke-StJs 'var a=document.activeElement;(document.getElementById("page-stages").contains(a)?"":"OUT ")+(a.id||(typeof a.className==="string"?a.className:"")||a.getAttribute("class")||a.tagName)+":"+(a.getAttribute("data-stage")||a.getAttribute("data-key")||a.textContent.trim().slice(0,24))') }
                [void]$wsNotes.Add("Tab order from the first section: $($seq -join ' | ')")
                $iTitle = [array]::IndexOf(@($seq | ForEach-Object { $_ -match '^st-floortitle' }), $true); $iMain = [array]::IndexOf(@($seq | ForEach-Object { $_ -match '^st-main' }), $true)
                if (-not ($iTitle -ge 0 -and $iMain -gt $iTitle)) { throw "order: $($seq -join ' | ')" }
                $after = @($seq | Select-Object -Skip ($iMain + 1) | Where-Object { $_ -notmatch '^OUT ' }); if ($after.Count) { throw "after the gold button the page still takes Tab stops: $($after -join ' | ')" }
                if (@($seq | Where-Object { $_ -match 'ui-step|st-needbtn' }).Count) { throw "a rail or Needs-you stop: $($seq -join ' | ')" }
                [void](Invoke-StJs 'document.getElementById("st-main").focus();true'); Send-StKey 'Tab'; Send-WebKey $ep 'Tab' -Shift
                $ring = Invoke-StJs 'var a=document.activeElement;var s=getComputedStyle(a);a.id+" "+s.outlineStyle+" "+s.outlineWidth'; if ($ring -notmatch '^st-main solid [1-9]') { throw "no focus ring: $ring" }
                [void](Invoke-StJs 'document.querySelector("#st-scene .st-press[data-key=check]").focus();true'); Send-StKey 'Enter'; Wait-StMs 300
                Test-WsSame (Invoke-StJs 'window.ClipStudioStages.panel.state().key') 'check' 'Enter on the Check section opens its panel'
                [void](Invoke-StJs 'window.ClipStudioStages.panel.close();true')
            }
            # slice 3b (AMBER 12-01 5:56 am, rulings 5, 6 and 8): nothing is below the floor. What was there, item by item, and where it is now: the crumb and 'Nothing is
            # waiting...' dropped (ruling 5); the title's count and short line in its menu (1); the job's words beside the gold chip (2); the rail's chips and fact lines in
            # each stage's desk (3, 7), its state words on each section's press; a clip's whole reason in its card (4); each Needs-you button through a section's panel (8,
            # its own check). The page does not scroll at rest at 1448 x 860 and 1500 x 950, menu folded and open: the floor is the page.
            Check 'slice 3b, rulings 5 and 8: nothing is below the floor (no crumb, title, short line, count, rail, Needs-you list, desk, old list or picker there); each old clip and moment is reachable on the floor; the page does not scroll at rest at 1448 x 860 and 1500 x 950, menu folded and open' {
                $o = Invoke-WebJsBody $ep @'
var S = window.ClipStudioStages, d = S.state.data, B = document.getElementById('st-below');
var gone = ['st-rec', 'st-crumb', 'st-title', 'st-sub', 'st-reccount', 'st-rail', 'st-needslist', 'st-needsn', 'st-newer', 'st-older', 'st-folder', 'st-folderline', 'st-rows', 'st-clipscount'].filter(function (id) { return !!document.getElementById(id); });
var out = { gone: gone, belowDrawn: !B.hidden, belowHolds: Array.prototype.map.call(B.children, function (c) { return c.id || c.className; }).join(','), status: document.getElementById('st-floor').contains(document.getElementById('st-status')), goldOnFloor: document.getElementById('st-floor').contains(document.getElementById('st-main')), deskBelow: !!(document.getElementById('st-desk') && B.contains(document.getElementById('st-desk'))), text: document.getElementById('page-stages').textContent };
// each clip and moment of the old list: where it is now
out.rows = d.Rows.map(function (r) {
  if (r.Counted && r.Kind === 'clip') { S.panel.open(r.Stage); var inP = Array.prototype.some.call(document.querySelectorAll('#st-panlist .st-panrow'), function (b) { return b.getAttribute('data-key') === r.Key; }); S.panel.close(); return r.Key + ': ' + (inP ? 'panel ' + r.Stage + ', its card' : 'NOT IN ITS PANEL'); }
  if (r.Counted && r.Kind === 'wait') { return r.Key + ': panel story'; }
  if (r.Kind === 'clip') { return r.Key + ': ' + (r.Still ? 'the Library (a finished file), and the Story desk' : 'NOT REACHABLE'); }
  return r.Key + ': the Story desk';
});
out.menu = ['st-mnewer', 'st-molder', 'st-mfolder', 'st-mcount', 'st-msub'].filter(function (id) { return !!document.getElementById(id); }).length;
out.press = Array.prototype.map.call(document.querySelectorAll('#st-scene .st-press'), function (p) { return p.getAttribute('data-key') + '=' + p.getAttribute('aria-label'); });
return out;
'@
                $jq = Get-WsJson $wp '/api/stages'
                if (@($o.gone).Count) { throw "still on the page: $(@($o.gone) -join ', ')" }
                if ($o.belowDrawn) { throw "the screen under the floor is drawn at rest (it holds $($o.belowHolds))" }
                Test-WsSame $o.belowHolds 'st-band,st-empty,st-clip' 'under the floor''s place only the band, the empty line and the clip view (shown with the floor hidden)'
                if ($o.deskBelow -or -not $o.goldOnFloor -or -not $o.status) { throw "the desk below $($o.deskBelow), the gold button on the floor $($o.goldOnFloor), the job's words on the floor $($o.status)" }
                foreach ($gw in @([string]$jq.Rec.Crumb, [string]$jq.Needs.None)) { if ($gw -and ([string]$o.text).Contains($gw)) { throw "ruling 5: '$gw' is still said on the page" } }
                Test-WsSame $o.menu 5 'Newer, Older, Open its folder, the count and the short line in the title''s menu'
                # the rail's state word of each stage is said by its section's press (the press's name: the stage's name and the word)
                foreach ($r in @($jq.Rail)) {
                    $ww = @{ 'done' = 'Done'; 'needs you' = 'Needs you'; 'ready' = 'Ready'; 'held' = 'Held'; 'to do again' = 'To do again'; 'not used' = 'Not used' }[[string]$r.State]; if (-not $ww) { $ww = 'Not done yet' }; Test-WsSame $r.Word $ww "route word of stage $($r.Id)"
                    $st0 = @($jq.Stations | Where-Object { $_.Key -eq $r.Id })[0]; Test-WsSame (@($o.press | Where-Object { $_ -like "$($r.Id)=*" })[0]) "$($r.Id)=$($st0.Name): $($r.Word)" "the $($r.Id) press says the rail's word"
                }
                $bad = @($o.rows | Where-Object { $_ -match 'NOT' }); if ($bad.Count) { throw "not reachable: $($bad -join '; ')" }
                [void]$wsNotes.Add("slice 3b, each old row: $(@($o.rows) -join '; ')")
                # the page at rest does not scroll (the test that says so goes green by the removal, AMBER: never by loosening), at both sizes, menu folded and open
                $sc = @(); $scrolls = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                        foreach ($mn in 'folded', 'open') {
                            $want = $(if ($mn -eq 'open') { 'true' } else { 'false' })
                            if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -ne $want) { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep "ClipStudio.menu.open === $want" 5000); Wait-StMs 500 }
                            $m = Invoke-WebJsBody $ep 'var p = document.getElementById("page-stages"); p.scrollTop = 100000; var top = p.scrollTop; p.scrollTop = 0; return { sh: p.scrollHeight, ch: p.clientHeight, fl: document.getElementById("st-floor").offsetHeight, top: top };'
                            $sc += "$($sz -join ' x ') menu $mn : the floor $($m.fl) px, the page $($m.sh) px in a box of $($m.ch) px, scrolled as far as it goes: $($m.top) px"
                            if ([int]$m.fl -ne [int]$m.ch) { throw "$($sz -join ' x ') menu $mn : the floor is $($m.fl) px in a box of $($m.ch) px" }
                            if ([int]$m.sh -gt [int]$m.ch -or [int]$m.top -ne 0) { $scrolls += "$($sz -join ' x ') menu $mn" }
                        }
                        if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -eq 'true') { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep 'ClipStudio.menu.open === false' 5000); Wait-StMs 500 }
                    }
                } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); Wait-StMs 300 }
                [void]$wsNotes.Add("slice 3b, the page at rest: $($sc -join '; ')")
                if ($scrolls.Count) { throw "the page scrolls at rest: $($scrolls -join '; ')" }
            }
            # slice 3b, ruling 9 (AMBER 12-01 6:17 am): where the floor picture is drawn smaller than the window, the page ground meets the picture's edge with no step: across each
            # edge of the drawn picture that lies inside the floor, the mean of each pixel row (top, bottom) or column (left, right) over the edge's length, words and controls
            # left out, changes by no more than 1 level in any channel from one line to the next (which also leaves no one-pixel line). At 1448 x 860 and 1500 x 950, menu
            # folded and open; an edge the floor crops (the picture runs past the floor there) is said, not measured.
            $groundDraw = $true; try { Add-Type -AssemblyName System.Drawing -ErrorAction Stop } catch { $groundDraw = $false }
            if (-not $groundDraw) { Skip 'the ground at the picture''s edge measured (no System.Drawing on this host to read the shots)' }
            else {
                Check 'slice 3b, ruling 9: across each edge of the drawn floor picture inside the window (12 px of ground, the edge, its fade and 2 px more), no step above 1 level between neighbouring pixel lines (mean over the edge''s length, words left out), no one-pixel line; the picture''s own lines past the fade said; 1448 x 860 and 1500 x 950, menu folded and open' {
                    $tab = @(); $over = @()
                    try {
                        foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                            [void](Invoke-WebCdp $ep 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $ep "innerWidth === $($sz[0])" 5000); Wait-StMs 300
                            foreach ($mn in 'folded', 'open') {
                                $want = $(if ($mn -eq 'open') { 'true' } else { 'false' })
                                if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -ne $want) { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep "ClipStudio.menu.open === $want" 5000) }
                                [void](Invoke-StJs 'window.ClipStudioStages.panel.close(); document.getElementById("page-stages").scrollTop = 0; if (document.activeElement) { document.activeElement.blur(); } true'); Wait-StMs 900
                                $bx = Invoke-WebJsBody $ep 'var b = function (e) { var r = e.getBoundingClientRect(); return [r.left, r.top, r.right, r.bottom]; }, ex = []; Array.prototype.forEach.call(document.querySelectorAll("#header .logo, #tool-note, #st-floortitle, #st-floor .st-num, #st-goldrow"), function (e) { var r = e.getBoundingClientRect(); if (r.width > 0 && r.height > 0 && getComputedStyle(e).visibility === "visible") { ex.push([r.left - 2, r.top - 2, r.right + 2, r.bottom + 2]); } }); return { sc: b(document.getElementById("st-scene")), fl: b(document.getElementById("st-floor")), ex: ex, ground: getComputedStyle(document.getElementById("st-floor")).backgroundColor, fade: (function () { var g = window.ClipStudioStages.floor.ground.fade, k = window.ClipStudioStages.floor.place().k; return { top: g.top * k, bottom: g.bottom * k, left: g.left * k, right: g.right * k }; })() };'
                                $png = Join-Path $wsTmp "ground-$mn-$($sz[0])-$($PSVersionTable.PSVersion.Major).png"; Save-WebShot $ep $png
                                if ($env:CLIPSTUDIO_WEB_STAGES_SHOTS) { Copy-Item -LiteralPath $png -Destination $env:CLIPSTUDIO_WEB_STAGES_SHOTS }
                                $bmp = [Drawing.Bitmap]::FromFile($png)
                                try {
                                    $rc = New-Object Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height; $bd = $bmp.LockBits($rc, [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
                                    $px = New-Object byte[] ($bd.Stride * $bmp.Height); [Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $px, 0, $px.Length); $stride = $bd.Stride; $bmp.UnlockBits($bd)
                                    $W = $bmp.Width; $H = $bmp.Height
                                    $fl = @($bx.fl | ForEach-Object { [double]$_ }); $sc = @($bx.sc | ForEach-Object { [double]$_ })
                                    $flx0 = [int][Math]::Ceiling($fl[0]) + 1; $fly0 = [int][Math]::Ceiling($fl[1]) + 1; $flx1 = [int][Math]::Floor($fl[2]) - 1; $fly1 = [int][Math]::Floor($fl[3]) - 1
                                    foreach ($edge in 'top', 'bottom', 'left', 'right') {
                                        $at = "$($sz[0]) menu $mn $edge"
                                        $inside = switch ($edge) { 'top' { $sc[1] -gt $fl[1] + 1 } 'bottom' { $sc[3] -lt $fl[3] - 1 } 'left' { $sc[0] -gt $fl[0] + 1 } 'right' { $sc[2] -lt $fl[2] - 1 } }
                                        if (-not $inside) { $tab += "$at : not drawn inside the floor (the floor crops the picture there)"; continue }
                                        $horiz = $edge -in 'top', 'bottom'
                                        $e0 = switch ($edge) { 'top' { $sc[1] } 'bottom' { $sc[3] } 'left' { $sc[0] } 'right' { $sc[2] } }
                                        $inward = $(if ($edge -in 'top', 'left') { 1 } else { -1 })
                                        # the lines across the edge: 12 px of ground outside, then the picture's fade (page.js GROUND.fade, scaled) and 2 px more; past that the picture's
                                        # own lines (the platform's rim) are its content, not the edge: their largest step is said beside, not held
                                        $fpx = [int][Math]::Ceiling([double]$bx.fade.$edge) + 2
                                        $l0 = [int][Math]::Floor($e0) - 12 * $inward; $l1 = [int][Math]::Floor($e0) + ($fpx + 40) * $inward
                                        $lo = [Math]::Min($l0, $l1); $hi = [Math]::Max($l0, $l1)
                                        if ($horiz) { $lo = [Math]::Max($lo, $fly0); $hi = [Math]::Min($hi, $fly1); $a0 = [int][Math]::Max([Math]::Ceiling($sc[0]), $flx0) + 2; $a1 = [int][Math]::Min([Math]::Floor($sc[2]), $flx1) - 2 }
                                        else { $lo = [Math]::Max($lo, $flx0); $hi = [Math]::Min($hi, $flx1); $a0 = [int][Math]::Max([Math]::Ceiling($sc[1]), $fly0) + 2; $a1 = [int][Math]::Min([Math]::Floor($sc[3]), $fly1) - 2 }
                                        # the positions along the edge, words and controls that cross the band left out
                                        $along = New-Object Collections.Generic.List[int]
                                        for ($a = $a0; $a -le $a1; $a++) {
                                            $hit = $false
                                            foreach ($x in @($bx.ex)) { if ($horiz) { if ($a -ge $x[0] -and $a -le $x[2] -and $hi -ge $x[1] -and $lo -le $x[3]) { $hit = $true; break } } else { if ($a -ge $x[1] -and $a -le $x[3] -and $hi -ge $x[0] -and $lo -le $x[2]) { $hit = $true; break } } }
                                            if (-not $hit) { $along.Add($a) }
                                        }
                                        if ($along.Count -lt 50) { throw "$at : only $($along.Count) px along the edge clear of words" }
                                        $means = @()
                                        for ($l = $lo; $l -le $hi; $l++) {
                                            $s0 = 0.0; $s1 = 0.0; $s2 = 0.0
                                            foreach ($a in $along) { if ($horiz) { $i = $l * $stride + $a * 3 } else { $i = $a * $stride + $l * 3 }; $s2 += $px[$i]; $s1 += $px[$i + 1]; $s0 += $px[$i + 2] }
                                            $n = $along.Count; $means += , @($l, ($s0 / $n), ($s1 / $n), ($s2 / $n))
                                        }
                                        $worst = 0.0; $wAt = ''; $beyond = 0.0; $bAt = ''; $lim = [int][Math]::Floor($e0) + $fpx * $inward
                                        for ($k = 1; $k -lt $means.Count; $k++) { $past = ($inward -gt 0 -and $means[$k][0] -gt $lim) -or ($inward -lt 0 -and $means[$k - 1][0] -lt $lim); for ($c = 1; $c -le 3; $c++) { $dlt = [Math]::Abs($means[$k][$c] - $means[$k - 1][$c]); if ($past) { if ($dlt -gt $beyond) { $beyond = $dlt; $bAt = "$($means[$k - 1][0])->$($means[$k][0])" } } elseif ($dlt -gt $worst) { $worst = $dlt; $wAt = "$($means[$k - 1][0])->$($means[$k][0])" } } }
                                        $gIn = $means | Where-Object { [Math]::Abs($_[0] - [Math]::Floor($e0)) -eq 12 } | Select-Object -First 1; $pIn = $means | Where-Object { $_[0] -eq [int][Math]::Floor($e0) + 3 * $inward } | Select-Object -First 1
                                        $tone = { param($m) if ($m) { '{0:N1},{1:N1},{2:N1}' -f $m[1], $m[2], $m[3] } else { '-' } }
                                        $tab += "$at : edge at $([Math]::Round($e0, 1)), $($along.Count) px along it, largest step $([Math]::Round($worst, 2)) ($wAt) over the edge and its $fpx px fade, the picture's own past it $([Math]::Round($beyond, 2)) ($bAt), ground $(& $tone $gIn), picture 3 px in $(& $tone $pIn)"
                                        if ($worst -gt 1.0) { $over += "$at : a step of $([Math]::Round($worst, 2)) at $wAt" }
                                    }
                                } finally { $bmp.Dispose() }
                            }
                            if ([string](Invoke-StJs 'String(ClipStudio.menu.open)') -eq 'true') { [void](Invoke-StJs 'document.getElementById("menu-toggle").click();true'); [void](Wait-WebJs $ep 'ClipStudio.menu.open === false' 5000); Wait-StMs 500 }
                        }
                    } finally { [void](Invoke-WebCdp $ep 'Emulation.clearDeviceMetricsOverride' @{}); Wait-StMs 300 }
                    [void]$wsNotes.Add("ruling 9, the ground at the picture's edges: $($tab -join '; ')")
                    if ($over.Count) { throw "a step above 1 level: $($over -join '; ')" }
                }
            }
            Check 'every control on the page is at least 44 px tall (ruling 10), measured' {
                $small = Invoke-StJs 'JSON.stringify(Array.prototype.filter.call(document.querySelectorAll("#page-stages button, #page-stages input, #page-stages textarea, #page-stages [role=radio], #page-stages [role=tab], #page-stages [role=switch]"),function(e){return e.offsetParent&&e.getBoundingClientRect().height<43.5;}).map(function(e){return (e.id||e.className)+" "+Math.round(e.getBoundingClientRect().height)+": "+e.textContent.trim().slice(0,20);}))' | ConvertFrom-Json
                if (@($small).Count) { throw "under 44 px: $(@($small) -join '; ')" }
            }
            Check 'the inventory of the page''s controls (every button, field, switch, tab and radio with its words), on the recording with each desk and how it works open, and on a clip' {
                # slice 1: the seven sections on the floor are presses too (svg polygons, role button: an svg shape has no offsetParent, so a drawn box is what shows it is there)
                $js = 'function inv(){return Array.prototype.filter.call(document.querySelectorAll("#page-stages button, #page-stages input, #page-stages textarea, #page-stages [role=switch], #page-stages [role=tab], #page-stages [role=radio], #page-stages [role=button]"),function(e){return e.offsetParent||(e.ownerSVGElement&&e.getBoundingClientRect().width>0);}).map(function(e){return (e.getAttribute("role")||e.tagName.toLowerCase())+": "+(e.getAttribute("aria-label")||e.textContent.trim()||e.placeholder||"").slice(0,60);});}'
                $all = @()
                foreach ($s in 'understand', 'story', 'cut', 'look', 'sound', 'check', 'post') {
                    $all += ((Invoke-StJs "(async function(){$js;await window.ClipStudioStages.openDesk('$s','');var h=document.querySelector('#st-how > button');if(h.getAttribute('aria-expanded')!=='true'){h.click();}Array.prototype.forEach.call(document.querySelectorAll('#st-deskbody .st-itembtn[aria-expanded=false]'),function(b,i){if(i===0){b.click();}});Array.prototype.forEach.call(document.querySelectorAll('#st-rows .st-rowbtn[aria-expanded=false]'),function(b,i){if(i===0){b.click();}});return JSON.stringify(inv());})()") | ConvertFrom-Json) | ForEach-Object { "$s | $_" }
                }
                $all += ((Invoke-StJs "(async function(){$js;await window.ClipStudioStages.loadClip('$failClip');return JSON.stringify(inv());})()") | ConvertFrom-Json) | ForEach-Object { "clip | $_" }
                # slice 2: the floor's own controls behind a press: a section's panel (its rows, About this stage), its desk in the panel (the way back), the title's menu
                $all += ((Invoke-StJs "(async function(){$js;var w=function(ms){return new Promise(function(r){setTimeout(r,ms);});};if(document.getElementById('st-back')&&!document.getElementById('st-clip').hidden){document.getElementById('st-back').click();await w(1500);}await window.ClipStudioStages.load(true);var o=[];window.ClipStudioStages.panel.open('look');await w(200);o=o.concat(inv());document.getElementById('st-about').click();await w(1500);o=o.concat(inv());window.ClipStudioStages.panel.open('look');await w(150);var cb=document.querySelector('#st-panlist .st-panrow.clip');if(cb){cb.click();await w(300);o=o.concat(inv());}window.ClipStudioStages.panel.close();document.getElementById('st-floortitle').click();await w(200);o=o.concat(inv());document.getElementById('st-floortitle').click();return JSON.stringify(o);})()") | ConvertFrom-Json) | ForEach-Object { "floor | $_" }
                $out = Join-Path $wsTmp "inventory-$($PSVersionTable.PSVersion.Major).txt"; [IO.File]::WriteAllLines($out, [string[]]@($all | Select-Object -Unique))
                if ($env:CLIPSTUDIO_WEB_STAGES_INVENTORY) { Copy-Item -LiteralPath $out -Destination $env:CLIPSTUDIO_WEB_STAGES_INVENTORY -Force }
                [void]$wsNotes.Add("inventory: $(@($all | Select-Object -Unique).Count) controls listed")
                foreach ($w in 'radio: Automatic', 'button: Save the headline', 'button: Up', 'button: Down', 'button: Hold it back', 'button: Open it', 'button: Move the times', 'button: Put it back', 'button: Start 1 s earlier', 'button: Take it out', 'Take out from', 'radio: The person on the left of the camera', 'how it works', 'button: Change the plan', 'A new rule for this job', 'button: Add it as a rule for this job', 'What the next job must keep', 'button: Save your note', 'clip | button: Send back to', 'clip | textarea: Your note', 'clip | switch: Make this a rule', 'clip | button: Pass it anyway', 'clip | button: All clips', 'button: Open its folder', 'floor | button: Open clip',
                    'button: Understand: ', 'button: Story: ', 'button: Cut: ', 'button: Look: ', 'button: Sound: ', 'button: Check: ', 'button: Post: ',
                    # slice 2, one line each: the title is a button now (it opens the menu); a section's panel lists its clips, each a button (it opens today's clip view: checked by name in the panel's own check);
                    # 'About this stage' (AMBER's ruled words) puts the desk in the panel; the crumb button with the stage's name (no number since 12-01 3:16 am: 'Look', was
                    # '4 Look') and a back chevron is the way back;
                    # the title's menu holds Newer, Older and Open its folder (today's words and actions)
                    # slice 3, one line each: Open clip is the card's (the clips list's own left with the list); See every check left with the list: the same checks are
                    # the Check section's desk (About this stage), one item per clip, pressed open
                    "floor | button: $($jp.Rec.Title)", 'floor | button: About this stage', 'floor | radio: You',
                    'floor | button: Newer', 'floor | button: Older', 'floor | button: Open its folder') {
                    if (-not @($all | Where-Object { $_ -like "*$w*" }).Count) { throw "not on the page: $w" }
                }
                if ($all -notcontains 'floor | button: Look') { throw 'not on the page, exactly: floor | button: Look (the desk''s way back)' }
            }
        } finally {
            Stop-WebEdge $ep
            Stop-WsServer $wp
        }
        # ---------- F5 (the final look review, 11-29): the format's name is 'Opening cut' wherever Stages draws it ----------
        # A scratch copy of the same recording in which ONE finished clip also exists under the hook cut's file name (Stages.ps1 reads a version from its file's name: the
        # reviewer's way), on a server and a browser of its own, so no check above sees it. The server's own answers must name the format, as 'Hook cut' or (since M24e, where
        # the server itself words it) as 'Opening cut': else this would prove nothing, and it is skipped and says so. Then every clip row is opened in turn, and the clip's own page is opened, and each time everything under #page-stages is read: every word
        # (textContent, shown or folded away) and every tooltip (title, aria-description, aria-label).
        $wh = $null; $eh = $null
        try {
            $hkRecs = Join-Path $wsTmp 'recs-hook'; $hkDir = Join-Path (Join-Path $hkRecs 'Highlights') $refName; [void](New-Item -ItemType Directory -Force (Join-Path $hkRecs 'Highlights'))
            Copy-Item -LiteralPath $scrDir -Destination $hkDir -Recurse
            $hkRx = '^(?<base>.+ highlight \d\d at [\d-]+) (?<lay>gameplay|story|fill|fit|mix|alt) (?<tag>\d+x\d+)$'
            $hkFile = @(Get-ChildItem -LiteralPath (Join-Path $hkDir 'Formatted') -File -Filter '*.mp4' | Where-Object { $_.BaseName -match $hkRx } | Sort-Object Name)[-1]
            if (-not $hkFile) { Skip 'no Hook cut left in what Stages draws: the scratch recording has no finished clip to copy under the hook cut''s name' }
            else {
                $hkM = [regex]::Match($hkFile.BaseName, $hkRx); $hkClip = $hkM.Groups['base'].Value
                Copy-Item -LiteralPath $hkFile.FullName -Destination (Join-Path (Join-Path $hkDir 'Formatted') ("$hkClip hook $($hkM.Groups['tag'].Value).mp4"))
                $wh = Start-WsServer -Recs $hkRecs -StandIn
                $hkSaid = (ConvertTo-Json -InputObject (Get-WsJson $wh '/api/stages') -Depth 30 -Compress) + (ConvertTo-Json -InputObject (Get-WsJson $wh ("/api/stages/clip?rec=$refQ&clip=" + [Uri]::EscapeDataString($hkClip))) -Depth 30 -Compress)
                if ($hkSaid -cnotmatch 'Hook cut|Opening cut') { Skip "no Hook cut left in what Stages draws: the server does not name the format for $hkClip with a hook-named file beside it, so there is nothing to judge" }
                else {
                    $eh = Start-WebEdge "$($wh.Url)&page=stages&menu=folded" -TmpDir $wsTmp
                    $hkJs = @'
function w(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
function read() {
  var root = document.getElementById('page-stages'), out = root ? [root.textContent] : [];
  if (root) { Array.prototype.forEach.call(root.querySelectorAll('[title], [aria-description], [aria-label]'), function (e) { ['title', 'aria-description', 'aria-label'].forEach(function (a) { var v = e.getAttribute(a); if (v) { out.push(v); } }); }); }
  return out.join(' || ');
}
var t0 = Date.now();
while (Date.now() - t0 < 40000 && !(document.documentElement.getAttribute('data-ready') === '1' && window.ClipStudioStages && window.ClipStudioStages.state.data && window.ClipStudioStages.state.data.Rows)) { await w(100); }
var S = window.ClipStudioStages, list = S.state.data.Rows.filter(function (r) { return r.Kind === 'clip' && r.Counted; }), n = list.length, rows = [read()];
for (var i = 0; i < n; i++) {
  S.panel.open(list[i].Stage); rows.push(read()); S.panel.card(list[i].Key); await w(300); rows.push(read());
}
S.panel.close();
await window.ClipStudioStages.loadClip(HKCLIP); await w(500);
var clip = read(), title = (document.getElementById('st-cliptitle') || {}).textContent || '';
return { rowCount: n, rows: rows.join(' ## '), clip: clip, title: title, clipShown: !document.getElementById('st-clip').hidden };
'@
                    $hk = Invoke-WebJsBody $eh ($hkJs.Replace('HKCLIP', (ConvertTo-Json $hkClip))) 120000
                    Check 'no Hook cut is left in what Stages draws for a clip made as the hook cut: the recording''s rows (each opened) and the clip''s own page say Opening cut in every chip, sentence and tooltip' {
                        if ([int]$hk.rowCount -lt 1) { throw 'the recording''s clip rows were not drawn' }
                        if (-not $hk.clipShown) { throw "the clip's own page did not open for $hkClip" }
                        foreach ($part in @(@('the recording''s rows', [string]$hk.rows), @('the clip''s own page', [string]$hk.clip))) {
                            $m = [regex]::Match($part[1], '.{0,60}Hook cut.{0,60}'); if ($m.Success) { throw "$($part[0]) still say Hook cut: ...$($m.Value)..." }
                        }
                        if ([string]$hk.clip -cnotmatch 'Opening cut') { throw "the clip's own page ('$($hk.title)') names the format nowhere: neither Hook cut nor Opening cut is drawn, though the server said Hook cut" }
                        [void]$wsNotes.Add("Opening cut: the clip page of '$($hk.title)' says it $(([regex]::Matches([string]$hk.clip, 'Opening cut')).Count) times; the $($hk.rowCount) rows, each opened, $(if ([string]$hk.rows -cmatch 'Opening cut') { 'say it too' } else { 'do not name the format' })")
                    }
                }
            }
        } catch { $script:fail++; Write-Output "  FAIL  no Hook cut left in what Stages draws: the check could not be set up  ->  $($_.Exception.Message)" }
        finally { if ($eh) { Stop-WebEdge $eh }; if ($wh) { Stop-WsServer $wh } }
        # ---------- slice 3b, ruling 6 (AMBER 12-01 5:56 am): with no recording the empty line stays the page (the floor hidden, as today) ----------
        # A server on an empty recordings folder of the test's own, in a browser of its own: Stages shows the engine's EmptyLine (Stages-Model.ps1 Get-StPage) and nothing else of
        # the page; no floor, no gold button, no title menu.
        $we = $null; $ee = $null
        try {
            $noRecs = Join-Path $wsTmp 'recs-none'; [void](New-Item -ItemType Directory -Force $noRecs)
            $we = Start-WsServer -Recs $noRecs; $ee = Start-WebEdge "$($we.Url)&page=stages&menu=folded" -TmpDir $wsTmp
            $je = Get-WsJson $we '/api/stages'
            [void](Wait-WebJs $ee "document.documentElement.getAttribute('data-ready') === '1' && !!document.getElementById('st-empty') && !document.getElementById('st-empty').hidden" 30000)
            $o = Invoke-WebJsBody $ee 'var e = document.getElementById("st-empty"), r = e.getBoundingClientRect(), vis = function (id) { var x = document.getElementById(id); return !!x && !x.hidden && x.getBoundingClientRect().width > 0 && getComputedStyle(x).visibility === "visible"; }; return { text: e.textContent, shown: vis("st-empty"), inWin: r.top >= 0 && r.bottom <= innerHeight, floor: document.getElementById("st-floor").hidden, below: !document.getElementById("st-below").hidden, main: vis("st-main"), menu: vis("st-titlemenu"), clip: vis("st-clip") };'
            Check 'slice 3b, ruling 6: with no recording the page is the empty line (the engine''s words, in the window), the floor hidden, no gold button, no title menu, no clip view' {
                if (-not $je.Empty) { throw 'the server on an empty folder did not say Empty' }
                Test-WsSame $o.text ([string]$je.EmptyLine) 'the empty line (the engine''s)'
                if (-not $o.shown -or -not $o.inWin -or -not $o.floor -or -not $o.below -or $o.main -or $o.menu -or $o.clip) { throw "the empty page: line shown $($o.shown) in the window $($o.inWin), floor hidden $($o.floor), the screen under it drawn $($o.below), gold $($o.main), menu $($o.menu), clip view $($o.clip)" }
                [void]$wsNotes.Add("ruling 6, the empty page: '$($o.text)'")
            }
        } catch { $script:fail++; Write-Output "  FAIL  slice 3b, ruling 6: the empty page could not be set up  ->  $($_.Exception.Message)" }
        finally { if ($ee) { Stop-WebEdge $ee }; if ($we) { Stop-WsServer $we } }
        # ---------- the title's one place and the missing-tool line beside the mark (AMBER 12:03 to 12:08 am, 12-01) ----------
        # Two servers on the scratch recording, each in a browser of its own: one finds its tools (no line), one sends Missing (-NoTools: the line is drawn). At 1448 x 860 and
        # 1500 x 950, menu folded and open: the title's text box is the same with and without the line (the title never moves); it is at least $stTitleClear px from every prop and
        # tile outline (OUT light regions, scaled to the page) at 1448 x 860 (at 1500 x 950 the figure is said, and only a touch fails); the line sits beside the mark on the mark's
        # row, in the shell's words and colour, no box round it, touching no outline and not the title.
        $stTitleClear = 24
        $wt = $null; $et = $null; $wn = $null; $en = $null
        try {
            $wt = Start-WsServer -Recs $scr -NoTools; $wn = Start-WsServer -Recs $scr
            $et = Start-WebEdge "$($wt.Url)&page=stages&menu=folded" -TmpDir $wsTmp; $en = Start-WebEdge "$($wn.Url)&page=stages&menu=folded" -TmpDir $wsTmp
            $topJs = @'
var t0 = Date.now(); while (Date.now() - t0 < 30000 && !(document.documentElement.getAttribute('data-ready') === '1' && document.querySelectorAll('#st-dimmask path').length && window.ClipStudioStages && window.ClipStudio && ClipStudio.menu.open === __OPEN__ && innerWidth === __W__ && innerHeight === __H__)) { await new Promise(function (r) { setTimeout(r, 100); }); }
await new Promise(function (r) { setTimeout(r, 700); });
var F = window.ClipStudioStages.floor, p = F.place(), sc = document.getElementById('st-scene').getBoundingClientRect(), tt = document.getElementById('st-floortitle');
var tr = document.createRange(); tr.selectNodeContents(tt); var tb = tr.getBoundingClientRect(), lg = document.querySelector('#header .logo').getBoundingClientRect();
function inside(x, y, poly) { var c = false; for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) { var xi = poly[i][0], yi = poly[i][1], xj = poly[j][0], yj = poly[j][1]; if (((yi > y) !== (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi) + xi)) { c = !c; } } return c; }
var polys = []; Object.keys(F.outlines).forEach(function (k) { F.outlines[k].light.forEach(function (pl, i) { polys.push({ n: k + (i ? ' prop ' + i : ' tile'), pg: pl.map(function (q) { return [sc.left + q[0] * p.k, sc.top + q[1] * p.k]; }) }); }); });
// the distance from a box to the nearest outline (0 when they overlap): every outline edge walked at 0.25 px, and the box's own points tested inside each outline
function clear(b) {
  var best = 1e9, who = '';
  polys.forEach(function (o) {
    for (var y = b.top; y <= b.bottom; y += 2) { for (var x = b.left; x <= b.right; x += 2) { if (inside(x, y, o.pg)) { best = 0; who = o.n; return; } } }
    for (var i = 0; i < o.pg.length; i++) { var a = o.pg[i], c = o.pg[(i + 1) % o.pg.length], L = Math.hypot(c[0] - a[0], c[1] - a[1]), n = Math.max(1, Math.ceil(L * 4));
      for (var s = 0; s <= n; s++) { var x = a[0] + (c[0] - a[0]) * s / n, y = a[1] + (c[1] - a[1]) * s / n, dx = Math.max(b.left - x, 0, x - b.right), dy = Math.max(b.top - y, 0, y - b.bottom), d = Math.hypot(dx, dy); if (d < best) { best = d; who = o.n; } } }
  });
  return { d: best, who: who };
}
var tc = clear(tb), n = document.getElementById('tool-note'), out = { open: ClipStudio.menu.open, title: [tb.left, tb.top, tb.right, tb.bottom], titleClear: tc.d, titleNear: tc.who, underMark: tb.top - lg.bottom, logo: getComputedStyle(document.querySelector('#header .logo')).visibility, there: !!n, missing: String((ClipStudio.shell && ClipStudio.shell.facts && ClipStudio.shell.facts.Missing) || '') };
if (n) {
  var r = n.getBoundingClientRect(), s = getComputedStyle(n), wr = document.createRange(); wr.selectNodeContents(n); var wb = wr.getBoundingClientRect(), nc = clear(r);
  out.text = n.textContent; out.box = [r.left, r.top, r.right, r.bottom]; out.words = [wb.left, wb.top, wb.right, wb.bottom]; out.noteClear = nc.d; out.noteNear = nc.who; out.lines = Math.round(wb.height / parseFloat(s.lineHeight));
  out.logoBox = [lg.left, lg.top, lg.right, lg.bottom]; out.color = s.color; out.border = s.borderTopWidth + ' ' + s.borderBottomWidth + ' ' + s.borderLeftWidth; out.back = s.backgroundColor; out.outline = s.outlineStyle; out.shadow = s.boxShadow; out.vis = s.visibility;
}
return out;
'@
            function Get-StTop($e, $u, [int]$W, [int]$H, [string]$Menu) {
                [void](Invoke-WebCdp $e 'Emulation.setDeviceMetricsOverride' @{ width = $W; height = $H; deviceScaleFactor = 1; mobile = $false })
                [void](Invoke-WebCdp $e 'Page.navigate' @{ url = "$u&page=stages&menu=$Menu" })
                return (Invoke-WebJsBody $e $topJs.Replace('__OPEN__', $(if ($Menu -eq 'open') { 'true' } else { 'false' })).Replace('__W__', [string]$W).Replace('__H__', [string]$H) 60000)
            }
            $tops = @()
            foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                foreach ($mn in 'folded', 'open') {
                    $with = Get-StTop $et $wt.Url $sz[0] $sz[1] $mn; if ($env:CLIPSTUDIO_WEB_STAGES_SHOTS) { Save-WebShot $et (Join-Path $env:CLIPSTUDIO_WEB_STAGES_SHOTS "toolline-$($sz[0])x$($sz[1])-menu-$mn.png") }
                    $without = Get-StTop $en $wn.Url $sz[0] $sz[1] $mn; if ($env:CLIPSTUDIO_WEB_STAGES_SHOTS) { Save-WebShot $en (Join-Path $env:CLIPSTUDIO_WEB_STAGES_SHOTS "notool-$($sz[0])x$($sz[1])-menu-$mn.png") }
                    $tops += [pscustomobject]@{ At = "$($sz[0])x$($sz[1]), menu $mn"; Small = ($sz[0] -eq 1448); With = $with; Without = $without }
                }
            }
            foreach ($x in $tops) { [void]$wsNotes.Add("title at $($x.At): box $(($x.Without.title | ForEach-Object { [Math]::Round([double]$_, 1) }) -join ','), $([Math]::Round([double]$x.Without.titleClear, 1)) px from the nearest outline ($($x.Without.titleNear)), $([Math]::Round([double]$x.Without.underMark, 1)) px under the mark; tool line $(if ($x.With.there) { "box $(($x.With.box | ForEach-Object { [Math]::Round([double]$_, 1) }) -join ','), words $(($x.With.words | ForEach-Object { [Math]::Round([double]$_, 1) }) -join ','), $($x.With.lines) line(s), $([Math]::Round([double]$x.With.noteClear, 1)) px from the nearest outline ($($x.With.noteNear))" } else { 'not drawn' })") }
            Check "the title has ONE place: its text box is the same with and without the missing-tool line, at 1448 x 860 and 1500 x 950, menu folded and open; at 1448 x 860 it is at least $stTitleClear px from every outline, at 1500 x 950 it touches none" {
                foreach ($x in $tops) {
                    $a = @($x.With.title | ForEach-Object { [Math]::Round([double]$_, 2) }) -join ','; $b = @($x.Without.title | ForEach-Object { [Math]::Round([double]$_, 2) }) -join ','
                    if ($a -ne $b) { throw "$($x.At): the title is at $a with the line, $b without" }
                    if ($x.Without.there) { throw "$($x.At): a tool line on the server that found its tools" }
                    if ($x.Small -and [double]$x.Without.titleClear -lt $stTitleClear) { throw "$($x.At): the title is $([Math]::Round([double]$x.Without.titleClear, 1)) px from $($x.Without.titleNear), under $stTitleClear" }
                    if ([double]$x.Without.titleClear -le 0) { throw "$($x.At): the title touches $($x.Without.titleNear)" }
                }
            }
            if (-not [string]$tops[0].With.missing) { Skip 'the tool line beside the mark: this server found its tools and sent no Missing line, so no tool line is drawn to judge' }
            else {
                Check 'the missing-tool line over the floor sits beside the mark on the mark''s row (beside the open panel when the menu is open), at 1448 x 860 and 1500 x 950: the shell''s words in the text colour, no box round it, touching no outline and not the title' {
                    foreach ($x in $tops) {
                        $o = $x.With; $at = $x.At
                        if (-not $o.there) { throw "$at : no tool line, though the server sent '$($o.missing)'" }
                        if ([string]$o.text -notmatch '^Missing tool: ' -or $o.vis -ne 'visible') { throw "$at : the tool line reads '$($o.text)', $($o.vis)" }
                        if ([double]$o.noteClear -le 0) { throw "$at : the tool line's box $(($o.box | ForEach-Object { [int]$_ }) -join ',') touches $($o.noteNear)" }
                        if ([double]$o.box[3] -gt [double]$o.title[1]) { throw "$at : the tool line's box ends at $($o.box[3]), under the title's top $($o.title[1])" }
                        if ([double]$o.words[1] -lt [double]$o.logoBox[1] - 0.5 -or [double]$o.words[3] -gt [double]$o.logoBox[3] + 0.5) { throw "$at : the line's words ($($o.words[1]) to $($o.words[3])) are not on the mark's row ($($o.logoBox[1]) to $($o.logoBox[3]))" }
                        if ($o.logo -eq 'visible' -and [double]$o.words[0] -lt [double]$o.logoBox[2]) { throw "$at : the line's words start at $($o.words[0]), over the mark (its right edge $($o.logoBox[2]))" }
                        if ($o.border -ne '0px 0px 0px' -or $o.back -ne 'rgba(0, 0, 0, 0)' -or $o.outline -ne 'none' -or $o.shadow -ne 'none') { throw "$at : a box round the tool line: border $($o.border), fill $($o.back), outline $($o.outline), shadow $($o.shadow)" }
                        if ($o.color -ne 'rgb(242, 241, 236)') { throw "$at : the tool line is $($o.color), not the text colour" }
                    }
                }
            }
            # ---------- (G): the floor's size watcher changes nothing in the frame it is told about ----------
            # MacWalk's bare-Mac pass (12-01) raised 'ResizeObserver loop completed with undelivered notifications' arriving on Stages from Home, Post and Review by the
            # strip's Stages button, the missing-tool line drawn. The same here, on this pretend Mac (-NoTools: the line is drawn): a window 'error' listener is put in the page
            # before any script of it, and is first shown to catch a real loop (a box whose own watcher resizes it); then at 1448 x 860 and 1500 x 950, menu folded and open,
            # Stages is reached three times from each of Home, Post and Review, and the window is resized to the other size and back twice with Stages shown. No such error.
            Check 'the floor''s size watcher: arriving on Stages from Home, Post and Review (the strip''s Stages button) and resizing the window between 1448 x 860 and 1500 x 950, menu folded and open, the missing-tool line drawn, raises no ResizeObserver loop error (the listener is first shown to catch one)' {
                $roHook = '(function () { if (window.__stRo) { return; } var a = window.__stRo = []; window.addEventListener("error", function (e) { if (/ResizeObserver/.test(String(e.message || ""))) { a.push(String(e.message) + " (on " + ((window.ClipStudio && ClipStudio.menu) ? ClipStudio.menu.page : "?") + ")"); } }, true); })();'
                $roLoopJs = 'var d = document.createElement("div"); d.style.cssText = "position:absolute;left:0;top:0;width:10px;height:10px"; document.body.appendChild(d); var n = 0, o = new ResizeObserver(function () { if (n++ < 3) { d.style.width = (10 + n) + "px"; } }); o.observe(d); await new Promise(function (r) { setTimeout(r, 400); }); o.disconnect(); d.parentNode.removeChild(d); return window.__stRo.splice(0);'
                $roArriveJs = @'
var w = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); }, out = [], froms = ['home', 'post', 'review'];
for (var round = 0; round < 3; round++) {
  for (var i = 0; i < froms.length; i++) {
    if (ClipStudio.menu.page !== froms[i]) { await ClipStudio.showPage(froms[i]); }
    await w(400);
    document.querySelector('#menu-strip button[data-strip="stages"]').click();
    var t0 = Date.now(), ps = function () { return document.getElementById('page-stages'); };
    while (Date.now() - t0 < 15000 && !(ClipStudio.menu.page === 'stages' && ps() && !ps().hidden && document.querySelectorAll('#st-dimmask path').length)) { await w(50); }
    await w(400); out.push(froms[i] + '>' + ClipStudio.menu.page);
  }
}
return out;
'@
                $hid = [string](Invoke-WebCdp $et 'Page.addScriptToEvaluateOnNewDocument' @{ source = $roHook }).identifier
                try {
                    $proved = @(); $raised = @(); $arrived = 0; $resized = 0
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        $other = $(if ($sz[0] -eq 1448) { @(1500, 950) } else { @(1448, 860) })
                        foreach ($mn in 'folded', 'open') {
                            $at = "$($sz[0]) x $($sz[1]), menu $mn"
                            [void](Invoke-WebCdp $et 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false })
                            [void](Invoke-WebCdp $et 'Page.navigate' @{ url = "$($wt.Url)&page=home&menu=$mn" }); Wait-WebReady $et 'home' 40
                            if (-not [bool](Invoke-WebJs $et '!!window.__stRo')) { throw "$at : the error listener is not in the page" }
                            if (-not $proved.Count) { $proved = @(Invoke-WebJsBody $et $roLoopJs); if (-not $proved.Count) { throw 'the listener did not catch a real ResizeObserver loop (a box whose own watcher resizes it): the check could see nothing' } }
                            $went = @(Invoke-WebJsBody $et $roArriveJs 180000)
                            $bad = @($went | Where-Object { $_ -notmatch '>stages$' }); if ($went.Count -ne 9 -or $bad.Count) { throw "$at : Stages was not reached every time: $($went -join ', ')" }; $arrived += $went.Count
                            for ($j = 0; $j -lt 2; $j++) {
                                foreach ($s2 in @($other, $sz)) { [void](Invoke-WebCdp $et 'Emulation.setDeviceMetricsOverride' @{ width = $s2[0]; height = $s2[1]; deviceScaleFactor = 1; mobile = $false }); [void](Wait-WebJs $et "innerWidth === $($s2[0]) && innerHeight === $($s2[1])" 5000); Start-Sleep -Milliseconds 400; $resized++ }
                            }
                            $raised += @(Invoke-WebJsBody $et 'return window.__stRo.splice(0);') | ForEach-Object { "$at : $_" }
                        }
                    }
                    [void]$wsNotes.Add("(G) the floor's size watcher: the listener caught a made loop ('$($proved[0])'); arriving on Stages $arrived times and $resized resizes raised $($raised.Count) ResizeObserver error(s)")
                    if ($raised.Count) { throw "raised: $($raised -join ' || ')" }
                } finally {
                    try { [void](Invoke-WebCdp $et 'Page.removeScriptToEvaluateOnNewDocument' @{ identifier = $hid }) } catch { }
                    try { [void](Invoke-WebCdp $et 'Emulation.clearDeviceMetricsOverride' @{}) } catch { }
                }
            }
            # ---------- (H): the floor is placed in the frame its size changes ----------
            # AMBER 12-02 2:21 am: during a resize the picture was painted a frame late, at the old size (up to 8 px off at 12 px a frame). The page's floor watcher
            # places the picture in its own callback. Measured in the page: a ResizeObserver of this check's own on the floor, made AFTER the page's (so its callback
            # runs after the page's in the same delivery, before that frame is painted), reads the picture's box and the number chips against where the floor's client
            # box puts them (the floor's fit, scaled evenly and centred). At 1448 x 860 and 1500 x 950, menu folded and open, the window is stepped to the other size and
            # back, and 12 px wider and back: every delivery 1 px or less off, a delivery seen for every step, and no ResizeObserver error in the page.
            Check 'the floor is placed in the frame its size changes: after a window size step (to the other size and back, 12 px and back) the picture and its number chips are where the new floor box puts them in the very delivery that tells of it (1 px or less), at 1448 x 860 and 1500 x 950, menu folded and open, with no ResizeObserver error' {
                $hSetJs = @'
if (window.__stH) { window.__stH.o.disconnect(); }
var S = window.ClipStudioStages.floor, FIT = S.fit, FW = S.file.w, FH = S.file.h, fl = document.getElementById('st-floor'), sc = document.getElementById('st-scene');
var H = window.__stH = { recs: [], errs: [] };
window.addEventListener('error', function (e) { if (/ResizeObserver/.test(String(e.message || ''))) { H.errs.push(String(e.message)); } }, true);
H.o = new ResizeObserver(function () {
  var bw = fl.clientWidth, bh = fl.clientHeight; if (!bw || !bh) { return; }
  var fw = FIT[2] - FIT[0], fh = FIT[3] - FIT[1], k = Math.min(bw / fw, bh / fh), ox = (bw - fw * k) / 2 - FIT[0] * k, oy = (bh - fh * k) / 2 - FIT[1] * k;
  var fr = fl.getBoundingClientRect(), sr = sc.getBoundingClientRect(), x0 = fr.left + fl.clientLeft, y0 = fr.top + fl.clientTop;
  var g = Math.max(Math.abs(sr.left - x0 - ox), Math.abs(sr.top - y0 - oy), Math.abs(sr.right - x0 - (ox + FW * k)), Math.abs(sr.bottom - y0 - (oy + FH * k))), cg = 0, n = 0;
  Array.prototype.forEach.call(document.querySelectorAll('#st-floor .st-chips .st-num'), function (c) { var f = S.outlines[c.getAttribute('data-key')].press[3], r = c.getBoundingClientRect(); n++;
    cg = Math.max(cg, Math.abs(r.left - x0 - (ox + f[0] * k + 6)), Math.abs(r.top - y0 - (oy + f[1] * k - 50))); });
  H.recs.push({ bw: bw, bh: bh, gap: Math.round(g * 100) / 100, chipGap: Math.round(cg * 100) / 100, chips: n });
});
H.o.observe(fl);
return 'set';
'@
                $hMax = 1.0; $hSeen = 0; $hWorst = 0.0; $hWorstChip = 0.0; $hChips = 0; $bad = @()
                try {
                    foreach ($sz in @(@(1448, 860), @(1500, 950))) {
                        $other = $(if ($sz[0] -eq 1448) { @(1500, 950) } else { @(1448, 860) })
                        foreach ($mn in 'folded', 'open') {
                            $at = "$($sz[0]) x $($sz[1]), menu $mn"
                            [void](Invoke-WebCdp $et 'Emulation.setDeviceMetricsOverride' @{ width = $sz[0]; height = $sz[1]; deviceScaleFactor = 1; mobile = $false })
                            [void](Invoke-WebCdp $et 'Page.navigate' @{ url = "$($wt.Url)&page=stages&menu=$mn" }); Wait-WebReady $et 'stages' 40
                            if (-not (Wait-WebJs $et "document.querySelectorAll('#st-dimmask path').length > 0 && !!document.getElementById('st-scene').style.width" 20000)) { throw "$at : the floor was not drawn" }
                            Start-Sleep -Milliseconds 400
                            [void](Invoke-WebJsBody $et $hSetJs); Start-Sleep -Milliseconds 300
                            foreach ($s2 in @($other, $sz, @(($sz[0] + 12), $sz[1]), $sz)) {
                                [void](Invoke-WebJs $et 'window.__stH.recs.length = 0; 1')
                                [void](Invoke-WebCdp $et 'Emulation.setDeviceMetricsOverride' @{ width = $s2[0]; height = $s2[1]; deviceScaleFactor = 1; mobile = $false })
                                [void](Wait-WebJs $et "innerWidth === $($s2[0]) && innerHeight === $($s2[1])" 5000); Start-Sleep -Milliseconds 400
                                $h = Invoke-WebJsBody $et 'var f = document.getElementById("st-floor"); return { recs: window.__stH.recs.slice(0), errs: window.__stH.errs.slice(0), bw: f.clientWidth, bh: f.clientHeight };'
                                $step = "$at, to $($s2[0]) x $($s2[1])"
                                if (-not @($h.recs | Where-Object { $_.bw -eq $h.bw -and $_.bh -eq $h.bh }).Count) { $bad += "$step : no delivery told of the floor's new box $($h.bw) x $($h.bh)"; continue }
                                foreach ($r in @($h.recs)) {
                                    $hSeen++; if ([double]$r.gap -gt $hWorst) { $hWorst = [double]$r.gap }; if ([double]$r.chipGap -gt $hWorstChip) { $hWorstChip = [double]$r.chipGap }; $hChips = [Math]::Max($hChips, [int]$r.chips)
                                    if ([double]$r.gap -gt $hMax -or [double]$r.chipGap -gt $hMax) { $bad += "$step : in the delivery for floor $($r.bw) x $($r.bh) the picture is $($r.gap) px and a chip $($r.chipGap) px from their place" }
                                }
                                if (@($h.errs).Count) { $bad += "$step : $(@($h.errs) -join ' || ')" }
                            }
                        }
                    }
                } finally { try { [void](Invoke-WebCdp $et 'Emulation.clearDeviceMetricsOverride' @{}) } catch { } }
                [void]$wsNotes.Add("(H) the floor placed in the frame its size changes: $hSeen deliveries read over 16 steps; largest picture gap $hWorst px, largest chip gap $hWorstChip px ($hChips chip(s) drawn); $($bad.Count) fault(s)")
                if (-not $hChips) { throw 'no number chip was drawn, so the chips were not judged' }
                if ($bad.Count) { throw ($bad -join ' || ') }
            }
        } catch { $script:fail++; Write-Output "  FAIL  the title's place and the tool line: the check could not be set up  ->  $($_.Exception.Message)" }
        finally { if ($et) { Stop-WebEdge $et }; if ($en) { Stop-WebEdge $en }; if ($wt) { Stop-WsServer $wt }; if ($wn) { Stop-WsServer $wn } }
    }
    $env:CLIPSTUDIO_RECORDINGS = $wsWasRecs; $env:CLIP_SEATS_FILE = $wsWasSeats
}
foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
if (-not $env:CLIPSTUDIO_WEB_STAGES_KEEP) { try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { } } else { Write-Output "  kept: $wsTmp" }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
