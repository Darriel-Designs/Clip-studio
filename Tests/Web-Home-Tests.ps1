# The Recordings page as a web page (Routes\home.ps1, Web\pages\home): its data against the engine, its actions on scratch copies, its long jobs through a stand-in, and a
# headless probe of the page (it loads, its controls answer, the keyboard). Run on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Home-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Home-Tests.ps1
# Nothing of the app's own is touched: every server has its own settings.json, seen-clips.json and log in a temp folder, the Feedback folder is a temp copy
# (the server's -Seam FeedbackDir, read only with -TestHooks), the recordings that are written to are tiny made-up files in a temp folder, the fresh test recordings are only read,
# no job runs the app's own script (one -Seam StandIn per script the page starts, all pointing at Tests\Web-Home-Job.ps1), the Claude tool is a path that does not exist, and the API
# key actions are only ever sent bad keys (Remove is only sent without its guards). The recordings' pictures and the run files go to temp folders (CLIP_CACHE_DIR, CLIP_JOBS_DIR).
# One server runs the REAL After-Stream.ps1 -NoDialog (and the real finder, set to wait after Story: it listens, picks, cuts nothing) on a made-up 150 s recording
# (the finder refuses anything under 120 s). ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone -and $PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) { $env:CLIP_TESTS_NO_REAL_TOOLS = '1' }      # JOIN 3: run alone on a real Mac, the real-tools guard is on (Platform.ps1 Test-ClipNoRealTools), as Tests\Run-Tests.ps1 turns it on there
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Recordings page as a web page (PowerShell $($PSVersionTable.PSVersion)):"

$wsRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-home-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $wsTmp)
$wsNotes = New-Object Collections.ArrayList

# ---------- the frame of Tests\Web-Shell-Tests.ps1 (copied: Invoke-WsRaw, Start-WsServer, Get-WsSession, Invoke-WsPost) ----------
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
function Start-WsServer([string[]]$More = @(), [string]$Recs = $wsRecs, [string]$SettingsJson = '{}') {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $wsTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, $SettingsJson)
    $seen = Join-Path $wsTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $wsTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wsServer, '-PrintUrl', '-Recordings', $Recs, '-Instance', "test-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Settings = $set; Seen = $seen; Log = $log; Recs = $Recs }
}
function Stop-WsServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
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
function Wait-WsJob($s, [string]$Id, [int]$Seconds = 60) {
    $until = (Get-Date).AddSeconds($Seconds)
    do { $v = Get-WsJson $s "/api/jobs/status?id=$Id"; if ($v.State -ne 'running') { return $v }; Start-Sleep -Milliseconds 250 } while ((Get-Date) -lt $until)
    throw "job $Id still running after $Seconds s"
}
function Get-Settings($s) { return (Get-Content -LiteralPath $s.Settings -Raw | ConvertFrom-Json) }

# ---------- the engine, in this process, for the field-by-field checks ----------
# Clip-Home.ps1 is a window (it cannot be loaded here), so the functions it alone has are read out of it by the PowerShell parser and defined here as they are written there.
$clipHome = Join-Path $root 'Clip-Home.ps1'
$homeAst = [Management.Automation.Language.Parser]::ParseFile($clipHome, [ref]$null, [ref]$null)
function Get-WpfFunctionText([string]$Name) {
    $f = $homeAst.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $Name }, $true) | Select-Object -First 1
    if (-not $f) { throw "Clip-Home.ps1 has no function $Name" }
    return $f.Extent.Text
}
$wasRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $wsRecs
. (Join-Path $root 'Common.ps1')
. (Join-Path $root 'Home-Model.ps1')
$folder = Get-RecordingFolder
foreach ($n in 'Get-Recordings', 'Get-RecWhen', 'Get-RecTitlesText', 'ConvertTo-ActivityLine', 'Remove-RepeatedActivity', 'Test-KeySaved') { . ([scriptblock]::Create((Get-WpfFunctionText $n))) }

# ---------- the test seams every server here shares ----------
$fbDir = Join-Path $wsTmp 'Feedback'; [void](New-Item -ItemType Directory -Force $fbDir)
[IO.File]::WriteAllText((Join-Path $fbDir 'house-rules.txt'), "# rules`r`nNo clip under 15 seconds`r`nAlways keep the chorus`r`n", (New-Object Text.UTF8Encoding($false)))
[IO.File]::WriteAllText((Join-Path $fbDir 'app-ideas.txt'), "# ideas`r`n2026-11-01 10:00  [app]  A bigger play button`r`n", (New-Object Text.UTF8Encoding($false)))
. (Join-Path $root 'Tests\Web-Cdp.ps1')
$envWas = @{}; foreach ($k in 'CLIPSTUDIO_WEB_HOME_STANDIN_CTRL', 'CLIPSTUDIO_WEB_HOME_STANDIN_LOG', 'CLIP_CLAUDE_EXE', 'CLIP_CACHE_DIR', 'CLIP_JOBS_DIR') { $envWas[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
# the seams: the Feedback copy, and one stand-in per script the page starts (the route starts the app's real script every time; the server runs the stand-in in its place)
# and the file-ops stand-in (Platform.ps1 CLIP_FILEOPS_STUB through the server's FileOpsStub seam): a Delete is recorded and the file moved into <log>.bin, never to the real Recycle Bin
$hoFileOps = Join-Path $wsTmp 'fileops.log'
function Restore-HoBinned([string]$Path) {
    $b = @(Get-ChildItem -LiteralPath ($hoFileOps + '.bin') -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like ('*-' + [IO.Path]::GetFileName($Path)) })
    if ($b.Count -ne 1) { throw "the stand-in bin holds $($b.Count) copies of $([IO.Path]::GetFileName($Path))" }
    [IO.File]::Move($b[0].FullName, $Path)
}
$homeSeam = 'FileOpsStub=' + $hoFileOps + ';FeedbackDir=' + $fbDir + ';' + ((@('After-Stream.ps1', 'Cam-Setup.ps1', 'Review-App.ps1', 'Check-Setup.ps1', 'Send-Feedback.ps1', 'Update-App.ps1', 'New-Gallery.ps1') | ForEach-Object { "StandIn=$_>Tests/Web-Home-Job.ps1" }) -join ';')
$homeMore = @('-TestHooks', '-Seam', $homeSeam)
# the stand-in's own (test-side) controls: how long it waits and how it ends; and a log of every call it got (After-Stream.ps1 and New-Gallery.ps1 have no result file)
$ctrlFile = Join-Path $wsTmp 'standin.json'; $env:CLIPSTUDIO_WEB_HOME_STANDIN_CTRL = $ctrlFile
$standLog = Join-Path $wsTmp 'standin.log'; $env:CLIPSTUDIO_WEB_HOME_STANDIN_LOG = $standLog
function Get-StandInCall([string]$Script) { $l = @(); if (Test-Path -LiteralPath $standLog) { $l = @(Get-Content -LiteralPath $standLog | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.script -eq $Script }) }; if (-not $l.Count) { throw "the stand-in was never started for $Script" }; return $l[-1] }
function Set-StandIn([double]$Seconds = 0, [int]$Exit = 0) { [IO.File]::WriteAllText($ctrlFile, (ConvertTo-Json -Compress @{ seconds = $Seconds; exit = $Exit })) }
Set-StandIn
$env:CLIP_CLAUDE_EXE = Join-Path $wsTmp 'no-claude-here.exe'
# the recordings' pictures and the run files: temp folders every server here inherits (never tools\recthumbs, never the machine's own clipstudio-jobs)
$env:CLIP_CACHE_DIR = Join-Path $wsTmp 'cache'; $env:CLIP_JOBS_DIR = Join-Path $wsTmp 'jobs'
$settingsA = '{"skin":"controlroom","contentKind":"reaction","topic":"Elden Ring","splitAfterStream":"always","autoHighlights":false,"camRecord":false,"camDevice":"Cam Link 4K","highlightCount":8}'
# the scratch recordings: tiny made-up files with the names Streamlabs gives (never a real recording)
$scr = Join-Path $wsTmp 'recs'; [void](New-Item -ItemType Directory -Force $scr)
$tinyA = Join-Path $scr '2026-11-01 10-00-00.mp4'; [IO.File]::WriteAllBytes($tinyA, [byte[]](1..200 | ForEach-Object { $_ % 256 }))
$tinyB = Join-Path $scr '2026-11-02 21-30-15.mkv'; [IO.File]::WriteAllBytes($tinyB, [byte[]](1..100 | ForEach-Object { $_ % 256 }))
[IO.File]::WriteAllText((Join-Path $scr 'not a recording.mp4'), 'x')
$hlB = Join-Path $scr 'Highlights\2026-11-02 21-30-15'; [void](New-Item -ItemType Directory -Force $hlB)
foreach ($c in '2026-11-02 21-30-15 highlight 02 at 1-02-03', '2026-11-02 21-30-15 highlight 01 at 0-00-41') { [IO.File]::WriteAllText((Join-Path $hlB "$c.mp4"), 'clip') }
[IO.File]::WriteAllText((Join-Path $hlB 'clips.json'), '[{"clip":"2026-11-02 21-30-15 highlight 02 at 1-02-03","title":"The wall jump"},{"clip":"2026-11-02 21-30-15 highlight 01 at 0-00-41","title":"","moment":{"song":{"title":"Paper Planes"}}},{"clip":"gone","title":"x"}]')

try {
    # ---------- the files ----------
    Check 'the page''s files are there; its script builds no HTML from text and uses no browser dialog; they and the route file are ASCII only' {
        foreach ($f in 'Routes\home.ps1', 'Web\pages\home\page.js', 'Web\pages\home\page.css', 'Tests\Web-Home-Job.ps1') { $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }; foreach ($x in [IO.File]::ReadAllBytes($p)) { if ($x -gt 127) { throw "$f has a byte over 127" } } }
        $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\home\page.js'))
        foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
        $css = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\home\page.css'))
        foreach ($l in ($css -split "`n")) { if ($l -match '^[^/\s*].*\{' -and $l -notmatch '^#page-home') { throw "a rule not scoped under #page-home: $l" }; if ($l -match '#[0-9A-Fa-f]{3,8}\b' -and $l -notmatch '^#page-home') { throw "a colour of its own: $l" } }
        if ($css -match ':\s*#[0-9A-Fa-f]{3,8}\b') { throw 'page.css types a colour of its own' }
    }
    Check 'the route file makes no Windows-only call and no generic "run this" (the words the framework''s own test refuses), and reads its test seams only with -TestHooks' {
        $x = [IO.File]::ReadAllText((Join-Path $root 'Routes\home.ps1'))
        foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'iex ', 'ScriptBlock]::Create', 'Add-Type', 'Microsoft.VisualBasic', 'notepad') { if ($x.Contains($bad)) { throw "home.ps1 uses $bad" } }
        if ($x -match "'[A-Za-z]:\\") { throw 'a drive path is written into home.ps1' }
        foreach ($m in [regex]::Matches($x, 'env:CLIPSTUDIO_WEB_[A-Z_]+')) { $ln = ($x.Substring(0, $m.Index) -split "`n").Count; $line = ($x -split "`n")[$ln - 1]; if ($line -notmatch 'TestHooks') { throw "line $ln reads $($m.Value) without -TestHooks" } }
    }

    # ---------- reading: the data, field by field, against the engine (the fresh recordings, read only) ----------
    $wa = $null
    try {
        $wa = Start-WsServer $homeMore -SettingsJson $settingsA
        $script:SettingsFile = $wa.Settings; $script:FeedbackDir = $fbDir; $script:RulesFile = Join-Path $fbDir 'house-rules.txt'; $script:IdeasFile = Join-Path $fbDir 'app-ideas.txt'
        $sa = Get-WsSession $wa
        $d = Get-WsJson $wa '/api/home'
        Check 'GET /api/home: the recordings are Clip-Home.ps1''s own Get-Recordings, row by row (name, size in bytes and as shown, the date and time as shown, clips found, parts, chips, a picture)' {
            $want = @(Get-Recordings)
            Test-WsSame @($d.Recordings).Count $want.Count 'how many'; Test-WsSame $d.Count $want.Count 'Count'
            for ($i = 0; $i -lt $want.Count; $i++) {
                $g = @($d.Recordings)[$i]; $w = $want[$i]
                Test-WsSame $g.Name $w.File.Name "row $i Name"; Test-WsSame $g.Bytes $w.File.Length "row $i Bytes"; Test-WsSame $g.Highlights $w.Highlights "row $i Highlights"; Test-WsSame $g.Parts $w.Parts "row $i Parts"
                Test-WsSame $g.When (Get-RecWhen $w.File) "row $i When"
                Test-WsSame $g.Size $(if ($w.File.Length -ge 1e9) { '{0:N1} GB' -f ($w.File.Length / 1e9) } else { '{0:N0} MB' -f ($w.File.Length / 1e6) }) "row $i Size"
                Test-WsSame (@($g.Chips | ForEach-Object { $_.Text }) -join '|') ((@($(if ($w.Highlights) { "$($w.Highlights) clip$(if ($w.Highlights -ne 1) { 's' })" } else { 'no clips yet' })) + @($(if ($w.Parts) { "$($w.Parts) part$(if ($w.Parts -ne 1) { 's' })" } elseif ($w.File.Length -gt 1e9) { 'not split' }))) -join '|') "row $i chips"
                Test-WsSame $g.HasThumb (Test-HomeThumbMakeable $w.File) "row $i HasThumb (there, or it can be made now)"
                Test-WsSame $g.Splittable ($w.File.Length -gt 1e9 -and $w.Parts -eq 0) "row $i Splittable"
            }
            [void]$wsNotes.Add("recordings read: $($want.Count), first '$(@($d.Recordings)[0].When)' $(@($d.Recordings)[0].Size)")
        }
        Check 'GET /api/home: the counts line, the After stream settings, Getting better, the AI seats and the folder are the engine''s (Get-PostedClips, Get-CamSettings, Get-ContentTopic, settings.json, Get-HouseRules, Get-AppIdeas, Get-AiSeats)' {
            $hl = [int]((@(Get-Recordings) | Measure-Object Highlights -Sum).Sum); $po = @(Get-PostedClips).Count
            Test-WsSame $d.Found $hl 'Found'; Test-WsSame $d.Posted $po 'Posted'; Test-WsSame $d.Summary "All recordings: $hl found, $po ready to post." 'Summary'
            Test-WsSame $d.Folder (Get-RecordingFolder) 'Folder'
            $raw = Get-Content -LiteralPath $wa.Settings -Raw | ConvertFrom-Json; $cs = Get-CamSettings
            Test-WsSame $d.After.AutoHighlights $false 'AutoHighlights'; Test-WsSame $d.After.ContentKind $raw.contentKind 'ContentKind'; Test-WsSame $d.After.Topic (Get-ContentTopic) 'Topic'
            Test-WsSame $d.After.SplitMode $raw.splitAfterStream 'SplitMode'; Test-WsSame $d.After.CamOn $cs.On 'CamOn'; Test-WsSame $d.After.CamDevice $cs.Device 'CamDevice'; Test-WsSame $d.After.CamNote "Camera: $($cs.Device)" 'CamNote'
            $r = @(Get-HouseRules).Count; $i = @(Get-AppIdeas).Count; if ($r -ne 2 -or $i -ne 1) { throw "the seeded Feedback copy reads $r rules, $i ideas" }
            Test-WsSame $d.Learning.Text "$r rules, $i idea. No review yet." 'Learning'
            Test-WsSame $d.Seats 'Pilot: Claude. Co-pilot: nobody.' 'Seats (no "ai" in settings: Get-AiSeats gives nothing)'
            Test-WsSame $d.Machine.CamRecording ([IO.Path]::DirectorySeparatorChar -eq '\') 'camera recording offered only on Windows'
        }
        Check 'GET /api/home/rec: the found clips are those Clip-Home.ps1''s Get-RecTitlesText lists, in its order, each by its time in the recording and its headline or song (ruling 7); the count and split lines are today''s' {
            foreach ($w in @(Get-Recordings)) {
                $g = Get-WsJson $wa ('/api/home/rec?name=' + [Uri]::EscapeDataString($w.File.Name))
                $lines = @((Get-RecTitlesText $w) -split "`n" | Where-Object { $_ -match '^\d+ ' })
                Test-WsSame @($g.Clips).Count $lines.Count "$($w.File.Name): how many listed"
                $dir = Get-RecordingClipsFolder $w.File.FullName; $rows = @((Get-Content -LiteralPath (Join-Path $dir 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })
                for ($k = 0; $k -lt $lines.Count; $k++) {
                    $rank = [int](($lines[$k] -split ' ')[0]); $row = $rows | Where-Object { [string]$_.clip -match "highlight 0?$rank at" } | Select-Object -First 1
                    $m = [regex]::Match([string]$row.clip, ' at (\d+)-(\d{2})-(\d{2})$'); $h = [int]$m.Groups[1].Value
                    $at = $(if ($h) { "${h}:$($m.Groups[2].Value):$($m.Groups[3].Value)" } else { "$([int]$m.Groups[2].Value):$($m.Groups[3].Value)" })
                    Test-WsSame @($g.Clips)[$k].At $at "clip $k At"; Test-WsSame @($g.Clips)[$k].Title ([string]$row.title).Trim() "clip $k Title"
                    $song = $(if ($row.moment -and $row.moment.song -and $row.moment.song.title) { $row.moment.song.title } elseif ($row.song -and $row.song.title) { $row.song.title } else { '' })
                    Test-WsSame @($g.Clips)[$k].Song $song "clip $k Song"
                }
                Test-WsSame $g.CountText $(if ($w.Highlights) { "$($w.Highlights) clip$(if ($w.Highlights -ne 1) { 's' }) found" } else { 'No clips found yet' }) 'CountText'
                Test-WsSame $g.SplitText $(if ($w.Parts) { "Split into $($w.Parts) part$(if ($w.Parts -ne 1) { 's' })" } elseif ($w.File.Length -gt 1e9) { 'Not split yet' } else { 'Under 1 GB: no need to split' }) 'SplitText'
            }
            foreach ($bad in 'nothing.mkv', '..\Common.ps1', '../2026-10-17 22-19-16.mkv', '') { $r = Invoke-WsRaw $wa.Port ('/api/home/rec?name=' + [Uri]::EscapeDataString($bad)) @{ 'X-Clip-Token' = $wa.Token }; if ($r.Status -ne 404) { throw "'$bad' answered $($r.Status)" } }
        }
        Check 'GET /api/home/thumb: the recording''s picture, made once by New-RecordingThumb (ffmpeg, no window) into the cache folder and served byte for byte as a JPEG; nothing for a name the list does not have' {
            $w = @(Get-Recordings)[0]; $p = Get-HomeThumbPath $w.File
            if ($p -notlike "$($env:CLIP_CACHE_DIR)*") { throw "the picture would go to $p, not the test's cache folder" }
            $r = Invoke-WsRaw $wa.Port ('/api/home/thumb?name=' + [Uri]::EscapeDataString($w.File.Name)) @{ 'X-Clip-Token' = $wa.Token }
            if (Test-HomeThumbMakeable $w.File) {
                if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }; if (($r.Headers['content-type'] -join '') -notmatch 'image/jpeg') { throw 'not a jpeg' }
                if (-not (Test-Path -LiteralPath $p)) { throw 'no picture was kept in the cache folder' }
                if ([Convert]::ToBase64String($r.Body) -ne [Convert]::ToBase64String([IO.File]::ReadAllBytes($p))) { throw 'not the same bytes' }
                if ($r.Body.Length -lt 500 -or $r.Body[0] -ne 0xFF -or $r.Body[1] -ne 0xD8) { throw "not a JPEG picture ($($r.Body.Length) bytes)" }
                $again = Invoke-WsRaw $wa.Port ('/api/home/thumb?name=' + [Uri]::EscapeDataString($w.File.Name)) @{ 'X-Clip-Token' = $wa.Token }; if ($again.Status -ne 200 -or $again.Body.Length -ne $r.Body.Length) { throw 'the second ask did not give the same picture' }
                [void]$wsNotes.Add("recording picture made: $($r.Body.Length) bytes")
            } else { if ($r.Status -ne 404) { throw "no picture can be made, but answered $($r.Status)" }; Skip 'no ffmpeg, or the test recording is too new: only the 404 was checked' }
            foreach ($bad in '..\..\settings.json', 'recthumbs/x.jpg', '2026-10-17 22-19-16.jpg') { $r = Invoke-WsRaw $wa.Port ('/api/home/thumb?name=' + [Uri]::EscapeDataString($bad)) @{ 'X-Clip-Token' = $wa.Token }; if ($r.Status -ne 404) { throw "'$bad' answered $($r.Status)" } }
            if ((Invoke-WsRaw $wa.Port ('/api/home/thumb?name=' + [Uri]::EscapeDataString($w.File.Name))).Status -ne 403) { throw 'the picture was served without the token' }
        }
        Check 'GET /api/home/ai: a test server never reads the real key store, so the key is not saved whatever Clip-Home.ps1''s Test-KeySaved finds on this PC (R16 ruling 3, M20; the key itself is never sent), the Claude tool as Get-ClaudeCliStatus finds it, today''s sentence' {
            $a = Get-WsJson $wa '/api/home/ai'
            Test-WsSame $a.KeySaved $false 'KeySaved'      # M20: was (Test-KeySaved), this PC's real user or machine settings
            $cli = Get-ClaudeCliStatus; Test-WsSame $a.Installed $cli.Installed 'Installed'; Test-WsSame $a.LoggedIn $cli.LoggedIn 'LoggedIn'
            $want = $(if ($a.KeySaved) { 'Using your API key. Claude picks are on.' } elseif ($cli.LoggedIn) { 'Connected with your Claude login.' } elseif (-not $cli.Installed) { 'Claude is not installed here. Use an API key.' } else { 'Not connected. Clips are picked by loudness and speech.' })
            Test-WsSame $a.Status $want 'Status'
            $txt = (Invoke-WsRaw $wa.Port '/api/home/ai' @{ 'X-Clip-Token' = $wa.Token }).Text; if ($txt -match 'sk-ant-') { throw 'a key was sent to the page' }
        }
        Check 'GET /api/home/doc: My rules and App ideas are the Feedback files'' text; anything else is refused' {
            $g = Get-WsJson $wa '/api/home/doc?which=rules'; Test-WsSame $g.Text ([IO.File]::ReadAllText((Join-Path $fbDir 'house-rules.txt'))) 'rules text'; Test-WsSame $g.Editable $true 'Editable'
            $g = Get-WsJson $wa '/api/home/doc?which=ideas'; Test-WsSame $g.File 'app-ideas.txt' 'ideas file (no review yet)'
            $g = Get-WsJson $wa '/api/home/doc?which=setup'; Test-WsSame $g.Editable $false 'setup is read only'
            foreach ($bad in 'settings', '..\settings', '') { $r = Invoke-WsRaw $wa.Port "/api/home/doc?which=$bad" @{ 'X-Clip-Token' = $wa.Token }; if ($r.Status -ne 400) { throw "'$bad' answered $($r.Status)" } }
        }
        Check 'Activity is Clip-Home.ps1''s own ConvertTo-ActivityLine and Remove-RepeatedActivity over the log (the last five), and this server''s own lines say only that a job started' {
            $lines = @('2026-11-28 09:01:02  [stream] 2026-10-17 22-19-16.mkv: finished (7.3 GB)', '2026-11-28 09:01:03  [stream] 2026-10-17 22-19-16.mkv: finding highlights',
                '2026-11-28 09:30:00  [format] x highlight 03 at 0-11-10.mp4 -> C:\v\Formatted\x highlight 03 at 0-11-10 mix 9x16.mp4', '2026-11-28 09:31:00  [check] highlight 03 at 0-11-10 CHECK: passed all',
                '2026-11-28 09:31:30  [check] highlight 03 at 0-11-10 CHECK: passed all', '2026-11-28 13:15:00  [resolve] fitted to the window', '2026-11-28 13:16:00  [home] something only the window needs',
                '2026-11-28 14:02:00  [stream] 2026-10-17 22-19-16.mkv: done - 5 highlights found, 5 edited versions made.')
            $log = Get-Content -LiteralPath $wa.Log -Raw
            [IO.File]::AppendAllText($wa.Log, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding($false)))
            $want = @(Remove-RepeatedActivity @(@(Get-Content -LiteralPath $wa.Log -Tail 60 -Encoding UTF8 | Where-Object { $_ -notmatch '\[web\]' } | ForEach-Object { ConvertTo-ActivityLine $_ } | Where-Object { $_ })) | Select-Object -Last 5)
            $g = Get-WsJson $wa '/api/home'
            Test-WsSame (@($g.Activity) -join ' / ') ($want -join ' / ') 'Activity'
            if (@($g.Activity).Count -ne 5) { throw "five lines wanted, $(@($g.Activity).Count) given" }
            if ((@($g.Activity) -join ' ') -match '\[web\]|home\.|shell\.') { throw 'a server line is shown' }
        }

        # ---------- changing: the After stream settings and the in-page editor, on the server's own settings.json and the Feedback copy ----------
        Check 'POST /api/home/after writes each After stream setting into settings.json (every other key kept) and logs it; bad values are refused (400) and change nothing' {
            foreach ($c in @(@('autoHighlights', $true), @('contentKind', 'talk'), @('splitAfterStream', 'never'), @('topic', '  GTA 6  '))) {
                $r = Invoke-WsPost $wa $sa '/api/home/after' (ConvertTo-Json -Compress @{ key = $c[0]; value = $c[1] }); if ($r.Status -ne 200) { throw "$($c[0]) answered $($r.Status): $($r.Text)" }
            }
            $s = Get-Settings $wa
            Test-WsSame $s.autoHighlights $true 'autoHighlights'; Test-WsSame $s.contentKind 'talk' 'contentKind'; Test-WsSame $s.splitAfterStream 'never' 'splitAfterStream'; Test-WsSame $s.topic 'GTA 6' 'topic trimmed'
            Test-WsSame $s.skin 'controlroom' 'skin kept'; Test-WsSame $s.highlightCount 8 'highlightCount kept'; Test-WsSame $s.camDevice 'Cam Link 4K' 'camDevice kept'
            $g = Get-WsJson $wa '/api/home'; Test-WsSame $g.After.ContentKind 'talk' 'read back'; Test-WsSame $g.After.Topic 'GTA 6' 'Topic read back'
            $log = Get-Content -LiteralPath $wa.Log -Raw; if ($log -notmatch "\[web\] home\.after : After stream: contentKind 'reaction' -> 'talk' \(settings\.json\)") { throw 'the change is not in the log' }
            $before = [IO.File]::ReadAllText($wa.Settings)
            foreach ($bad in '{"key":"contentKind","value":"cooking"}', '{"key":"contentKind","value":3}', '{"key":"autoHighlights","value":"yes"}', '{"key":"splitAfterStream","value":"sometimes"}',
                ('{"key":"topic","value":"' + ('x' * 41) + '"}'), '{"key":"topic","value":"a\nb"}', '{"key":"skin","value":"violet"}', '{"key":"highlightCount","value":30}', '{"value":true}', '{"key":"autoHighlights"}') {
                $r = Invoke-WsPost $wa $sa '/api/home/after' $bad; if ($r.Status -ne 400) { throw "$bad answered $($r.Status)" }
            }
            Test-WsSame ([IO.File]::ReadAllText($wa.Settings)) $before 'settings.json after the refusals'
        }
        Check 'camera recording: on Windows it turns on only when a camera is set up (409 with today''s words otherwise) and off at any time; on any other computer it is refused (501)' {
            if ([IO.Path]::DirectorySeparatorChar -ne '\') { $r = Invoke-WsPost $wa $sa '/api/home/after' '{"key":"camRecord","value":true}'; if ($r.Status -ne 501) { throw "answered $($r.Status)" }; return }
            $r = Invoke-WsPost $wa $sa '/api/home/after' '{"key":"camRecord","value":true}'; if ($r.Status -ne 200) { throw "with a camera: $($r.Status) $($r.Text)" }; Test-WsSame (Get-Settings $wa).camRecord $true 'camRecord on'
            $r = Invoke-WsPost $wa $sa '/api/home/after' '{"key":"camRecord","value":false}'; if ($r.Status -ne 200) { throw "off: $($r.Status)" }; Test-WsSame (Get-Settings $wa).camRecord $false 'camRecord off'
            $o = Get-Settings $wa; $o.camDevice = ''; [IO.File]::WriteAllText($wa.Settings, ($o | ConvertTo-Json -Depth 6))
            $r = Invoke-WsPost $wa $sa '/api/home/after' '{"key":"camRecord","value":true}'; if ($r.Status -ne 409 -or $r.Text -ne 'Set it up first, with the button below') { throw "no camera: $($r.Status) $($r.Text)" }
            Test-WsSame (Get-Settings $wa).camRecord $false 'camRecord still off'
        }
        Check 'POST /api/home/doc-save writes My rules and App ideas (the in-page editor for Notepad), logs it, and refuses anything else' {
            $t = "# rules`nNo clip under 20 seconds`n"
            $r = Invoke-WsPost $wa $sa '/api/home/doc-save' (ConvertTo-Json -Compress @{ which = 'rules'; text = $t }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame ([IO.File]::ReadAllText((Join-Path $fbDir 'house-rules.txt'))) $t 'house-rules.txt'
            Test-WsSame (($r.Text | ConvertFrom-Json).data.Learning.Text) '1 rule, 1 idea. No review yet.' 'the Getting better line after'
            if ((Get-Content -LiteralPath $wa.Log -Raw) -notmatch 'home\.doc-save : saved house-rules\.txt from the page \(1 line in use\)') { throw 'not in the log' }
            $r = Invoke-WsPost $wa $sa '/api/home/doc-save' (ConvertTo-Json -Compress @{ which = 'ideas'; text = "# ideas`nOne idea`nTwo ideas`n" }); if ($r.Status -ne 200) { throw "ideas answered $($r.Status)" }
            Test-WsSame (@(Get-AppIdeas).Count) 2 'ideas read back by the engine'
            foreach ($bad in '{"which":"setup","text":"x"}', '{"which":"settings","text":"x"}', '{"which":"rules","text":5}', '{"which":"rules"}') { $r = Invoke-WsPost $wa $sa '/api/home/doc-save' $bad; if ($r.Status -ne 400) { throw "$bad answered $($r.Status)" } }
            Test-WsSame ([IO.File]::ReadAllText((Join-Path $fbDir 'house-rules.txt'))) $t 'house-rules.txt after the refusals'
        }
        Check 'the API key: a missing or malformed key is refused with today''s words before anything is saved or sent; "Connect" answers how to sign in (501); a key never comes back' {
            $r = Invoke-WsPost $wa $sa '/api/home/key-save' '{"key":""}'; if ($r.Status -ne 400 -or $r.Text -ne 'Paste your key in the box first.') { throw "empty: $($r.Status) $($r.Text)" }
            $r = Invoke-WsPost $wa $sa '/api/home/key-save' '{"key":"not-a-key"}'; if ($r.Status -ne 400 -or $r.Text -ne 'That does not look like a key (sk-ant-).') { throw "bad: $($r.Status) $($r.Text)" }
            $r = Invoke-WsPost $wa $sa '/api/home/key-test' '{"key":"sk-ant-<script>"}'; if ($r.Status -ne 400) { throw "test of a bad key: $($r.Status)" }
            $r = Invoke-WsPost $wa $sa '/api/home/connect' '{}'; if ($r.Status -ne 409 -or $r.Text -ne 'The Claude tool was not found on this PC.') { throw "connect with no Claude tool: $($r.Status) $($r.Text)" }      # Start-ClaudeSignIn opens no window then
        }
        Check 'every action of the page is a guarded POST: refused without the form token and without Origin (403), as a GET (404), and does nothing' {
            $before = [IO.File]::ReadAllText($wa.Settings)
            foreach ($a in 'after', 'delete', 'doc-save', 'key-save', 'key-test', 'key-remove', 'connect', 'process', 'cam-setup', 'review', 'setup', 'feedback', 'update', 'gallery') {
                $r = Invoke-WsPost $wa $sa "/api/home/$a" '{"key":"contentKind","value":"other"}' -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "$a without the form token answered $($r.Status)" }
                $r = Invoke-WsPost $wa $sa "/api/home/$a" '{"key":"contentKind","value":"other"}' -Drop @('Origin'); if ($r.Status -ne 403) { throw "$a without Origin answered $($r.Status)" }
                $r = Invoke-WsRaw $wa.Port "/api/home/$a" @{ 'X-Clip-Token' = $wa.Token }; if ($r.Status -ne 404) { throw "GET $a answered $($r.Status)" }
            }
            Test-WsSame ([IO.File]::ReadAllText($wa.Settings)) $before 'settings.json'
            $j = Get-WsJson $wa '/api/jobs'; if (@($j).Count) { throw 'a refused start left a job' }
        }
        Check 'Process stream on a recording over 1 GB that is not split asks After-Stream.ps1 for clips and parts (the stand-in, which only writes back what it was given)' {
            $w = @(Get-Recordings) | Where-Object { $_.File.Length -gt 1e9 -and $_.Parts -eq 0 } | Select-Object -First 1
            if (-not $w) { Skip 'no recording over 1 GB in the fresh recordings'; return }
            $r = Invoke-WsPost $wa $sa '/api/home/process' (ConvertTo-Json -Compress @{ name = $w.File.Name; what = 'process' }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $v = Wait-WsJob $wa (($r.Text | ConvertFrom-Json).data.JobId)
            Test-WsSame $v.State 'done' 'State'; $call = Get-StandInCall 'After-Stream.ps1'
            $want = '^-Path\|' + [regex]::Escape($w.File.FullName) + '\|-Do\|highlights,split\|-NoDialog\|-ResultFile\|[^|]+\.json\|-StopFile\|[^|]+\.stop$'
            if ((@($call.args) -join '|') -notmatch $want) { throw "arguments: $(@($call.args) -join '|')" }
            if (-not (Test-Path -LiteralPath $w.File.FullName)) { throw 'the recording is gone' }
        }
    } finally { Stop-WsServer $wa }

    # ---------- the long jobs and the delete, on the scratch recordings ----------
    $wb = $null
    try {
        $wb = Start-WsServer $homeMore -Recs $scr -SettingsJson '{"camDevice":"Cam Link 4K"}'
        $sb = Get-WsSession $wb
        Check 'the scratch recordings are listed newest first, a file that is not a recording is not; the made-up clips are read from their own clips.json (headline, or the song, in rank order; a row with no file left out)' {
            $d = Get-WsJson $wb '/api/home'
            Test-WsSame (@($d.Recordings | ForEach-Object { $_.Name }) -join '|') '2026-11-02 21-30-15.mkv|2026-11-01 10-00-00.mp4' 'names'
            Test-WsSame @($d.Recordings)[0].Highlights 2 'clips'; Test-WsSame @($d.Recordings)[1].Highlights 0 'none'; Test-WsSame (@(@($d.Recordings)[1].Chips | ForEach-Object { $_.Text }) -join '|') 'no clips yet' 'chips'
            $g = Get-WsJson $wb ('/api/home/rec?name=' + [Uri]::EscapeDataString('2026-11-02 21-30-15.mkv'))
            Test-WsSame (@($g.Clips | ForEach-Object { "$($_.At)=$($_.Title)=$($_.Song)" }) -join '|') '0:41==Paper Planes|1:02:03=The wall jump=' 'clips'
            Test-WsSame $g.CountText '2 clips found' 'CountText'; Test-WsSame $g.SplitText 'Under 1 GB: no need to split' 'SplitText'
            $g = Get-WsJson $wb ('/api/home/rec?name=' + [Uri]::EscapeDataString('2026-11-01 10-00-00.mp4')); Test-WsSame $g.NoRecord $true 'NoRecord'; Test-WsSame $g.CountText 'No clips found yet' 'none found'
        }
        Check 'a long job: Find clips starts After-Stream.ps1 -Do highlights (the stand-in), shows as running with its progress, on the page''s data, and in Activity; the same recording is refused (409) while it runs, even by another of the three buttons; it is cancelled and its process ends' {
            Set-StandIn 30
            try {
                $r = Invoke-WsPost $wb $sb '/api/home/process' (ConvertTo-Json -Compress @{ name = '2026-11-01 10-00-00.mp4'; what = 'find' }); if ($r.Status -ne 200) { throw "start answered $($r.Status): $($r.Text)" }
                $id = ($r.Text | ConvertFrom-Json).data.JobId
                $v = Get-WsJson $wb "/api/jobs/status?id=$id"; Test-WsSame $v.State 'running' 'State'; if ($v.Progress -notmatch '^Finding clips, \d+ s$') { throw "Progress '$($v.Progress)'" }
                foreach ($what in 'find', 'process') { $r = Invoke-WsPost $wb $sb '/api/home/process' (ConvertTo-Json -Compress @{ name = '2026-11-01 10-00-00.mp4'; what = $what }); if ($r.Status -ne 409) { throw "a second $what answered $($r.Status)" } }
                $d = Get-WsJson $wb '/api/home'; Test-WsSame (@($d.Recordings) | Where-Object { $_.Name -eq '2026-11-01 10-00-00.mp4' }).JobId $id 'the row''s JobId'; Test-WsSame (@($d.Jobs)[0].Id) $id 'Jobs'
                Test-WsSame (Get-WsJson $wb ('/api/home/rec?name=' + [Uri]::EscapeDataString('2026-11-01 10-00-00.mp4'))).JobId $id 'the detail''s JobId'
                if ((@($d.Activity) -join ' ') -notmatch 'Finding clips started') { throw "Activity: $(@($d.Activity) -join ' / ')" }
                $r = Invoke-WsPost $wb $sb '/api/home/delete' '{"name":"2026-11-01 10-00-00.mp4"}'; if ($r.Status -ne 409 -or $r.Text -ne 'Not deleted. Clip Studio is still working on it.') { throw "delete while working: $($r.Status) $($r.Text)" }
                $r = Invoke-WsPost $wb $sb '/api/jobs/cancel' (ConvertTo-Json -Compress @{ id = $id }); if ($r.Status -ne 200) { throw "cancel answered $($r.Status)" }
                $v = Get-WsJson $wb "/api/jobs/status?id=$id"; Test-WsSame $v.State 'cancelled' 'State after cancel'
                if (Get-Process -Id $v.Pid -ErrorAction SilentlyContinue) { throw "its process $($v.Pid) is still running" }
                Test-WsSame $v.Result.stopped $true 'it stopped by its stop file (the result says so), not by being ended'
                if ($v.Seconds -gt 20) { throw "the cancel took until $($v.Seconds) s" }
                $log = Get-Content -LiteralPath $wb.Log -Raw; if ($log -notmatch 'home\.process : started job home\.process \(highlights for 2026-11-01 10-00-00\.mp4') { throw 'the start is not in the log' }
            } finally { Set-StandIn }
        }
        Check 'a job that ends well is done with its result read back (After-Stream.ps1 -Path <the recording> -Do highlights for Process stream under 1 GB); one that fails is failed with its exit code' {
            $r = Invoke-WsPost $wb $sb '/api/home/process' (ConvertTo-Json -Compress @{ name = '2026-11-02 21-30-15.mkv'; what = 'process' }); $v = Wait-WsJob $wb (($r.Text | ConvertFrom-Json).data.JobId)
            Test-WsSame $v.State 'done' 'State'
            $a = @((Get-StandInCall 'After-Stream.ps1').args) -join '|'; if ($a -notmatch ('^-Path\|' + [regex]::Escape($tinyB) + '\|-Do\|highlights\|-NoDialog\|-ResultFile\|[^|]+\|-StopFile\|[^|]+$')) { throw "arguments: $a" }
            Test-WsSame $v.Result.script 'After-Stream.ps1' 'the result file named by -ResultFile is read back'
            Set-StandIn 0 3
            try { $r = Invoke-WsPost $wb $sb '/api/home/process' (ConvertTo-Json -Compress @{ name = '2026-11-02 21-30-15.mkv'; what = 'find' }); $v = Wait-WsJob $wb (($r.Text | ConvertFrom-Json).data.JobId) } finally { Set-StandIn }
            Test-WsSame $v.State 'failed' 'State of the failing job'; Test-WsSame $v.ExitCode 3 'ExitCode'
        }
        Check 'Split into parts is refused under 1 GB (400, today''s words); a bad choice (400) or a name that is not a recording (404) starts nothing' {
            $r = Invoke-WsPost $wb $sb '/api/home/process' '{"name":"2026-11-02 21-30-15.mkv","what":"split"}'; if ($r.Status -ne 400 -or $r.Text -ne 'Under 1 GB: no need to split.') { throw "split: $($r.Status) $($r.Text)" }
            $r = Invoke-WsPost $wb $sb '/api/home/process' '{"name":"2026-11-02 21-30-15.mkv","what":"render"}'; if ($r.Status -ne 400) { throw "what=render: $($r.Status)" }
            foreach ($n in 'not a recording.mp4', '..\..\Common.ps1', '2026-11-02 21-30-15.mkv:x', 5) { $r = Invoke-WsPost $wb $sb '/api/home/process' (ConvertTo-Json -Compress @{ name = $n; what = 'find' }); if ($r.Status -ne 404) { throw "name '$n' answered $($r.Status)" } }
        }
        Check 'the other jobs start the app''s own scripts with today''s arguments (the stand-in writes them back): camera set-up, Claude''s review, Check setup, Send feedback (the text through a file), Check for updates and Install update, Gallery' {
            $cases = @(@('cam-setup', '{}', 'Cam-Setup.ps1', '^-ResultFile\|'), @('review', '{}', 'Review-App.ps1', '^-ResultFile\|'), @('setup', '{}', 'Check-Setup.ps1', '^-ResultFile\|'),
                @('update', '{}', 'Update-App.ps1', '^-ResultFile\|'), @('update', '{"apply":true}', 'Update-App.ps1', '^-Apply\|-ResultFile\|'), @('gallery', '{}', 'New-Gallery.ps1', '^-Open$'),
                @('feedback', '{"text":"  The list is too small  "}', 'Send-Feedback.ps1', '^-TextFile\|.*\.txt\|-ResultFile\|'))
            if ([IO.Path]::DirectorySeparatorChar -ne '\') { $cases = @($cases | Where-Object { $_[0] -ne 'cam-setup' }) }
            foreach ($c in $cases) {
                $r = Invoke-WsPost $wb $sb "/api/home/$($c[0])" $c[1]; if ($r.Status -ne 200) { throw "$($c[0]) answered $($r.Status): $($r.Text)" }
                $v = Wait-WsJob $wb (($r.Text | ConvertFrom-Json).data.JobId)
                Test-WsSame $v.State 'done' "$($c[0]) State"; $call = Get-StandInCall $c[2]
                if ((@($call.args) -join '|') -notmatch $c[3]) { throw "$($c[0]) arguments: $(@($call.args) -join '|')" }
                if ($c[3] -match 'ResultFile') {      # the stand-in found the result file from the real script's own -ResultFile, and the job read it back
                    $ri = [Array]::IndexOf(@($call.args), '-ResultFile'); if ($ri -lt 0 -or $ri + 1 -ge @($call.args).Count -or -not (Test-Path -LiteralPath @($call.args)[$ri + 1])) { throw "$($c[0]): no result file named by -ResultFile" }
                    Test-WsSame $v.Result.script $c[2] "$($c[0]) result"
                }
                if ($c[0] -eq 'feedback') { Test-WsSame $call.text 'The list is too small' 'the feedback text, trimmed'; Test-WsSame $v.Result.text 'The list is too small' 'the feedback text in the result' }
            }
            $r = Invoke-WsPost $wb $sb '/api/home/feedback' '{"text":"   "}'; if ($r.Status -ne 400 -or $r.Text -ne 'Type what is wrong or missing in the box first.') { throw "empty feedback: $($r.Status) $($r.Text)" }
            $r = Invoke-WsPost $wb $sb '/api/home/feedback' (ConvertTo-Json -Compress @{ text = 'x' * 601 }); if ($r.Status -ne 400) { throw "601 letters: $($r.Status)" }
            $r = Invoke-WsPost $wb $sb '/api/home/update' '{"apply":"yes"}'; if ($r.Status -ne 400) { throw "apply=yes: $($r.Status)" }
        }
        Check 'Delete recording: a recording in use is refused (409, today''s words); otherwise it goes to the bin through Platform.ps1 Remove-ClipFileToBin (the file-ops stand-in: recorded as the Windows Recycle Bin call, the file gone from its place, never the real bin) and says so; without Remove-ClipFileToBin, plainly not available (501)' {
            $fs = [IO.File]::Open($tinyA, 'Open', 'Read', 'Read')
            try { $r = Invoke-WsPost $wb $sb '/api/home/delete' '{"name":"2026-11-01 10-00-00.mp4"}'; if ($r.Status -ne 409 -or $r.Text -ne 'Not deleted. It is in use right now.') { throw "in use: $($r.Status) $($r.Text)" } } finally { $fs.Dispose() }
            if (Get-Command Remove-ClipFileToBin -ErrorAction SilentlyContinue) {
                $r = Invoke-WsPost $wb $sb '/api/home/delete' '{"name":"2026-11-01 10-00-00.mp4"}'
                try {
                    if ($r.Status -ne 200) { throw "delete: $($r.Status) $($r.Text)" }
                    Test-WsSame ($r.Text | ConvertFrom-Json).data.Said 'Sent to the Recycle Bin.' 'the answer'
                    if (Test-Path -LiteralPath $tinyA) { throw 'the file is still in its place' }
                    $op = @(Get-Content -LiteralPath $hoFileOps | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.path -eq $tinyA }) | Select-Object -Last 1
                    if (-not $op) { throw 'the stand-in recorded no delete for the recording' }
                    Test-WsSame $op.op 'bin' 'the action'; Test-WsSame $op.exe 'Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile' 'the Windows call'; Test-WsSame (@($op.args) -join '|') "$tinyA|OnlyErrorDialogs|SendToRecycleBin|ThrowException" 'its arguments (no dialog from the server)'
                } finally { if (-not (Test-Path -LiteralPath $tinyA)) { Restore-HoBinned $tinyA } }
            } else {
                $r = Invoke-WsPost $wb $sb '/api/home/delete' '{"name":"2026-11-01 10-00-00.mp4"}'; if ($r.Status -ne 501 -or $r.Text -notmatch 'Recycle Bin is not available here yet') { throw "delete: $($r.Status) $($r.Text)" }
                if (-not (Test-Path -LiteralPath $tinyA)) { throw 'the file is gone' }
            }
            $r = Invoke-WsPost $wb $sb '/api/home/delete' '{"name":"not a recording.mp4"}'; if ($r.Status -ne 404) { throw "not a recording: $($r.Status)" }
        }
        Check 'a run started elsewhere (the WPF window, the hotkeys: its run file and the lock it holds, Home-Model.ps1 Enter-RecordingRun) makes Process stream refuse (409) and Delete refuse with today''s words; once it ends, neither is refused for that' {
            $run = Enter-RecordingRun $tinyA
            try {
                if (-not $run) { throw 'the run file could not be taken' }
                if (Enter-RecordingRun $tinyA) { throw 'a second run on the same recording got the lock' }
                Test-WsSame (Get-RecordingRun $tinyA).stage 'starting' 'the run file is readable while it is held'
                $r = Invoke-WsPost $wb $sb '/api/home/process' '{"name":"2026-11-01 10-00-00.mp4","what":"find"}'; if ($r.Status -ne 409 -or $r.Text -ne 'Already working on this.') { throw "process: $($r.Status) $($r.Text)" }
                $r = Invoke-WsPost $wb $sb '/api/home/delete' '{"name":"2026-11-01 10-00-00.mp4"}'; if ($r.Status -ne 409 -or $r.Text -ne 'Not deleted. Clip Studio is still working on it.') { throw "delete: $($r.Status) $($r.Text)" }
            } finally { Exit-RecordingRun $run }
            if (Get-RecordingRun $tinyA) { throw 'the run is still there after it ended' }
            if (@(Get-ChildItem -LiteralPath $env:CLIP_JOBS_DIR -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*2026-11-01_10-00-00*' }).Count) { throw 'its run file or lock file was left behind' }
            $r = Invoke-WsPost $wb $sb '/api/home/delete' '{"name":"2026-11-01 10-00-00.mp4"}'; if ($r.Status -eq 409) { throw "still refused after the run ended: $($r.Text)" }
            if ($r.Status -eq 200) { Restore-HoBinned $tinyA }      # it went to the stand-in's bin: put the scratch recording back for the page checks below
        }

        $hoE = $null
        if (-not $script:WebEdgeExe) { Skip 'Microsoft Edge is not installed: the headless probe of the page was not run' }
        else {
            try {
                $hoE = Start-WebEdge ($wb.Url + '&page=home&menu=folded') -TmpDir $wsTmp
                $until = (Get-Date).AddSeconds(30); do { Start-Sleep -Milliseconds 300; $ready = $null; try { $ready = Invoke-WebJs $hoE "document.documentElement.getAttribute('data-ready') === '1' && !!document.querySelector('#rc-recs .rc-rec') && document.getElementById('rc-fig').textContent !== ''" } catch { $ready = $null } } while (-not $ready -and (Get-Date) -lt $until)
                Check 'the probe: the page loads in a headless browser with its two recordings, the newest chosen, its count, its found clips and its one gold button' {
                    $o = Invoke-WebJs $hoE "(function(){ var q=function(s){return document.querySelector(s);}; return { rows: document.querySelectorAll('#rc-recs .rc-rec').length, chosen: q('#rc-recs [aria-selected=true]').dataset.name, fig: q('#rc-fig').textContent, words: q('#rc-fig-words').textContent, found: Array.prototype.map.call(document.querySelectorAll('#rc-found .rc-clip'), function(e){return e.textContent;}).join('|'), main: q('#rc-main').textContent, gold: Array.prototype.filter.call(document.querySelectorAll('#page-home *'), function(e){ var c=getComputedStyle(e).backgroundColor; return e.offsetParent && c==='rgb(255, 176, 0)'; }).length, head: q('#rc-rec-head').textContent, summary: q('#rc-summary').textContent }; })()"
                    Test-WsSame $o.rows 2 'rows'; Test-WsSame $o.chosen '2026-11-02 21-30-15.mkv' 'the newest is chosen'; Test-WsSame "$($o.fig) $($o.words)" '2 clips found' 'the count'
                    Test-WsSame $o.found '0:41Paper Planes|1:02:03The wall jump' 'the found clips'; Test-WsSame $o.main 'See found clips' 'the gold button'; Test-WsSame $o.gold 1 'gold things on the page'
                    Test-WsSame $o.head 'Your recordings [2]' 'the heading'; Test-WsSame $o.summary 'All recordings: 2 found, 0 ready to post.' 'the summary'
                }
                Check 'the probe: the gold button sits high in the middle column (top within 370 px of the window, today 330; it was 441), found-clip rows are 24 px information rows, and no empty status line takes room' {
                    $o = Invoke-WebJs $hoE "(function(){ var q=function(s){return document.querySelector(s);}; var r=Array.prototype.map.call(document.querySelectorAll('#rc-found .rc-clip'), function(e){return Math.round(e.getBoundingClientRect().height);}); var vis=function(s){ var e=q(s); return !!e && e.offsetParent !== null; }; return { top: Math.round(q('#rc-main').getBoundingClientRect().top), rows: r, note: !!q('#rc-found-note'), recNote: vis('#rc-rec-note'), camLine: vis('#rc-cam-line'), afterLine: vis('#rc-after-line') }; })()"
                    [void]$wsNotes.Add("gold button top: $($o.top) px (today in WPF about 330, the first web build 441)")
                    if ([int]$o.top -gt 370) { throw "the gold button top is $($o.top) px, over 370" }
                    foreach ($h in @($o.rows)) { if ([int]$h -gt 24) { throw "a found-clip row is $h px tall" } }
                    if ($o.note) { throw 'the extra note line under the found clips is back' }
                    if ($o.recNote -or $o.camLine -or $o.afterLine) { throw "an empty status line shows: rec $($o.recNote), cam $($o.camLine), after $($o.afterLine)" }
                }
                Check 'the probe: choosing the older recording (a click) shows what came out of it, and its gold button becomes Process stream' {
                    $o = Invoke-WebJs $hoE "(function(){ document.querySelectorAll('#rc-recs .rc-rec')[1].click(); return new Promise(function(res){ setTimeout(function(){ res({ main: document.getElementById('rc-main').textContent, words: document.getElementById('rc-fig-words').textContent, head: document.getElementById('rc-out-head').textContent }); }, 1500); }); })()"
                    Test-WsSame $o.main 'Process stream' 'the gold button'; Test-WsSame $o.words 'No clips found yet' 'the count'; Test-WsSame $o.head 'From Sun 1 Nov, 10:00 AM' 'the heading'
                }
                Check 'the probe: every control on the page, on every tab and under More, is at least 44 px tall (ruling 10); the list of them is the inventory' {
                    $o = Invoke-WebJs $hoE "(async function(){ var H=window.ClipStudioHome, out=[], seen=new Set(); var more=document.querySelector('#rc-more > button'); if(more.getAttribute('aria-expanded')!=='true'){more.click();} H.state.keyOpen=true;
                        var sel='#page-home button, #page-home input, #page-home textarea, #page-home [role=switch], #page-home [role=tab], #page-home [role=radio]';
                        for (var t of ['stream','ai','better','activity']) { H.showTab(t); await new Promise(function(r){setTimeout(r,400);}); document.querySelectorAll(sel).forEach(function(e){ if(seen.has(e)||!e.offsetParent){return;} seen.add(e); var b=e.getBoundingClientRect(); out.push({ tab:t, tag:e.tagName.toLowerCase(), role:e.getAttribute('role')||'', id:e.id, text:(e.getAttribute('aria-label')||e.textContent||'').trim().replace(/\s+/g,' ').slice(0,60), h:Math.round(b.height), w:Math.round(b.width) }); }); }
                        H.showTab('stream'); return out; })()"
                    $small = @($o | Where-Object { $_.h -lt 44 }); if ($small.Count) { throw "under 44 px: $(@($small | ForEach-Object { "$($_.text) ($($_.h))" }) -join ', ')" }
                    $script:homeInventory = @($o)
                    [IO.File]::WriteAllText((Join-Path $wsTmp 'inventory.json'), (ConvertTo-Json -Depth 4 @($o)))
                    [void]$wsNotes.Add("controls listed by the probe: $(@($o).Count)")
                }
                Check 'the probe: the keyboard reaches the page in reading order (the recordings, the gold button, More, the tabs, the After stream controls), with a visible focus ring' {
                    [void](Invoke-WebJs $hoE "document.activeElement && document.activeElement.blur(); window.scrollTo(0,0); document.body.focus(); true")
                    $seq = @()
                    for ($i = 0; $i -lt 40; $i++) {
                        Send-WebKey $hoE 'Tab'
                        $seq += Invoke-WebJs $hoE "(function(){ var e=document.activeElement; if(!e||e===document.body){return {id:'',text:'',ring:false,page:false};} var cs=getComputedStyle(e); return { id:e.id||'', text:(e.getAttribute('aria-label')||e.textContent||'').trim().slice(0,30), ring:(cs.outlineStyle!=='none'&&parseFloat(cs.outlineWidth)>0)||cs.boxShadow!=='none'||e.matches('.ui-input:focus'), page:!!e.closest('#page-home') }; })()"
                    }
                    $page = @($seq | Where-Object { $_.page })
                    $order = @(); foreach ($p in $page) { $k = $(if ($p.text -match '^(Sun|Mon|Tue|Wed|Thu|Fri|Sat) ') { 'rec' } elseif ($p.id -eq 'rc-main') { 'main' } elseif ($p.text -eq 'More') { 'more' } elseif ($p.text -in 'After stream', 'Your AI', 'Getting better', 'Activity') { 'tabs' } elseif ($p.text -eq 'Find clips automatically') { 'auto' } else { '' }); if ($k -and $order[-1] -ne $k) { $order += $k } }
                    $want = @('rec', 'main', 'more', 'tabs', 'auto')
                    $got = @($order | Where-Object { $want -contains $_ }); if (($got -join ',') -notlike 'rec,main,more*tabs,auto*') { throw "order: $($order -join ',')" }
                    $noRing = @($page | Where-Object { -not $_.ring }); if ($noRing.Count) { throw "no visible focus: $(@($noRing | ForEach-Object { $_.text }) -join ', ')" }
                    [void]$wsNotes.Add("Tab order on the page: $(@($page | ForEach-Object { if ($_.id) { $_.id } else { $_.text } }) -join ' > ')")
                }
                Check 'the probe: Enter opens the Your AI tab, Space flips the Find clips automatically switch (saved in settings.json), an arrow key picks the next What you make (saved), Enter on More folds it' {
                    [void](Invoke-WebJs $hoE "(function(){ var b=document.querySelector('#rc-tabs [data-value=ai]'); b.focus(); return true; })()"); Send-WebKey $hoE 'Enter'
                    $o = Invoke-WebJs $hoE "!document.getElementById('rc-pane-ai').hidden && document.getElementById('rc-pane-stream').hidden"; if (-not $o) { throw 'Enter on Your AI did not open it' }
                    [void](Invoke-WebJs $hoE "(function(){ window.ClipStudioHome.showTab('stream'); document.querySelector('#rc-auto .ui-switch').focus(); return true; })()")
                    $was = Invoke-WebJs $hoE "document.querySelector('#rc-auto .ui-switch').getAttribute('aria-checked')"; Send-WebKey $hoE 'Space'; Start-Sleep -Milliseconds 1200
                    $now = Invoke-WebJs $hoE "document.querySelector('#rc-auto .ui-switch').getAttribute('aria-checked')"; if ($now -eq $was) { throw 'Space did not flip the switch' }
                    Test-WsSame (Get-Settings $wb).autoHighlights ($now -eq 'true') 'autoHighlights saved'
                    [void](Invoke-WebJs $hoE "(function(){ window.__keys=[]; document.addEventListener('keydown', function(e){ window.__keys.push(e.key+':'+e.defaultPrevented); }, true); document.querySelector('#rc-kind [aria-checked=true]').focus(); return true; })()"); foreach ($ty in 'keyDown', 'keyUp') { [void](Invoke-WebCdp $hoE 'Input.dispatchKeyEvent' @{ type = $ty; key = 'ArrowRight'; code = 'ArrowRight'; windowsVirtualKeyCode = 39; nativeVirtualKeyCode = 39 }) }; Start-Sleep -Milliseconds 1200; $dk = Invoke-WebJs $hoE "window.__keys.join(',')" 
                    $k = Invoke-WebJs $hoE "document.querySelector('#rc-kind [aria-checked=true]').dataset.value"; $dbg = Invoke-WebJs $hoE "(document.activeElement.id||'') + '/' + document.activeElement.textContent + '/' + document.activeElement.getAttribute('aria-checked')"; Test-WsSame $k 'reaction' "the next kind after Gameplay (focus $dbg keys $dk)"; Test-WsSame (Get-Settings $wb).contentKind 'reaction' 'contentKind saved'
                    [void](Invoke-WebJs $hoE "(function(){ document.querySelector('#rc-more > button').focus(); return true; })()"); $was = Invoke-WebJs $hoE "document.querySelector('#rc-more > button').getAttribute('aria-expanded')"; Send-WebKey $hoE 'Enter'
                    $now = Invoke-WebJs $hoE "document.querySelector('#rc-more > button').getAttribute('aria-expanded')"; if ($now -eq $was) { throw 'Enter did not fold or open More' }
                }
                Check 'the probe: My rules opens the in-page editor with the file''s text, and its Save writes the file; Find clips (under More) starts the job and its Stop ends it' {
                    $t = Invoke-WebJs $hoE "(function(){ window.ClipStudioHome.showTab('better'); document.getElementById('rc-rules').click(); return new Promise(function(res){ setTimeout(function(){ res(document.getElementById('rc-doc-text').value); }, 1200); }); })()"
                    Test-WsSame $t ([IO.File]::ReadAllText((Join-Path $fbDir 'house-rules.txt'))) 'the editor''s text'
                    [void](Invoke-WebJs $hoE "(function(){ var x=document.getElementById('rc-doc-text'); x.value = x.value + 'Typed in the page\n'; document.getElementById('rc-doc-save').click(); return new Promise(function(res){ setTimeout(function(){ res(true); }, 1200); }); })()")
                    if ([IO.File]::ReadAllText((Join-Path $fbDir 'house-rules.txt')) -notmatch 'Typed in the page') { throw 'Save did not write the file' }
                    Set-StandIn 30
                    try {
                        $o = Invoke-WebJs $hoE "(function(){ document.querySelectorAll('#rc-recs .rc-rec')[0].click(); return new Promise(function(res){ setTimeout(function(){ var m=document.querySelector('#rc-more > button'); if(m.getAttribute('aria-expanded')!=='true'){m.click();} document.getElementById('rc-find').click(); setTimeout(function(){ res({ stop: !document.getElementById('rc-stop').hidden, line: document.getElementById('rc-rec-note').textContent }); }, 2500); }, 1200); }); })()"
                        if (-not $o.stop) { throw "no Stop while it runs (line: $($o.line))" }
                        $j = Get-WsJson $wb '/api/jobs'; $run = @($j | Where-Object { $_.State -eq 'running' -and $_.Kind -eq 'home.process' }); if ($run.Count -ne 1) { throw "running jobs: $($run.Count)" }
                        $o = Invoke-WebJs $hoE "(function(){ document.getElementById('rc-stop').click(); return new Promise(function(res){ setTimeout(function(){ res({ stop: !document.getElementById('rc-stop').hidden, line: document.getElementById('rc-rec-note').textContent }); }, 3000); }); })()"
                        $v = Get-WsJson $wb "/api/jobs/status?id=$($run[0].Id)"; Test-WsSame $v.State 'cancelled' 'the job after Stop'; Test-WsSame $o.line 'Stopped.' 'the line'
                    } finally { Set-StandIn }
                }
                Check 'the probe: See found clips opens review with { rec: the base name }, Finished opens library { view: ''finished'' }, Settings opens settings, Choose the pilot and co-pilot opens settings { view: ''ai'' }' {
                    $o = Invoke-WebJs $hoE "(function(){ window.__nav = []; ['review','library','settings'].forEach(function(k){ ClipStudio.registerPage(k, { mount: function(){}, enter: function(p){ window.__nav.push(k + ' ' + JSON.stringify(p || {})); }, leave: function(){} }); }); return true; })()"
                    # each press is made from the Recordings page, so the menu row brings it back first
                    $steps = @(
                        @{ press = "document.querySelectorAll('#rc-recs .rc-rec')[0].click(); document.getElementById('rc-main').click();"; want = 'review {"rec":"2026-11-02 21-30-15"}' },
                        @{ press = "document.getElementById('rc-more').querySelector('button').getAttribute('aria-expanded')==='true' || document.getElementById('rc-more').querySelector('button').click(); document.getElementById('rc-made').click();"; want = 'library {"view":"finished"}' },
                        @{ press = "document.getElementById('rc-settings').click();"; want = 'settings {}' },
                        @{ press = "window.ClipStudioHome.showTab('ai'); document.getElementById('rc-seatsbtn').click();"; want = 'settings {"view":"ai"}' })
                    foreach ($st in $steps) {
                        [void](Invoke-WebJs $hoE "(function(){ var b=Array.prototype.filter.call(document.querySelectorAll('#side-menu button'), function(x){ return /Recordings/.test(x.getAttribute('aria-label') || x.textContent); })[0]; if (b) { b.click(); } return true; })()")
                        Start-Sleep -Milliseconds 700
                        [void](Invoke-WebJs $hoE "window.__nav = []; true")
                        [void](Invoke-WebJs $hoE "(function(){ $($st.press); return true; })()")
                        Start-Sleep -Milliseconds 700
                        $got = (@(Invoke-WebJs $hoE "window.__nav") -join '|')
                        Test-WsSame $got $st.want 'the page it opened'
                    }
                }
            } finally { Stop-WebEdge $hoE }
        }
    } finally { Stop-WsServer $wb }

    # ---------- the first screen (R3, 11-29): its words are the server's, and the folder door shows only where the machine can open the folder and nothing is recorded ----------
    # Three servers with nothing made: this PC with an empty recordings folder (on Windows the door is closed), a pretend Mac with the same empty folder, and the pretend
    # Mac with one made-up recording and no clip. The pretend Mac is the per-test seam (-Seam Platform=mac, the server child's alone, as Tests\Web-M22-Tests.ps1 starts
    # it), with this file's own stand-ins, so no file window can open. Each is drawn by headless Edge at its address with no ?page=, where the shell shows its first
    # screen, and what is drawn is held against what THAT server's /api/home says, letter for letter. The page has no platform check of its own (Tests\Web-Words-Tests.ps1).
    if (-not $script:WebEdgeExe) { Skip 'Microsoft Edge is not installed: the first screen was not drawn' }
    elseif ($env:CLIP_PLATFORM -or $env:CLIP_PLATFORM_TEST) { Skip 'the first screen: CLIP_PLATFORM is set in this process; the Mac seam is the server child''s only' }
    else {
        $fsNone = Join-Path $wsTmp 'recs-none'; [void](New-Item -ItemType Directory -Force $fsNone)
        $fsOne = Join-Path $wsTmp 'recs-one'; [void](New-Item -ItemType Directory -Force $fsOne); [IO.File]::WriteAllBytes((Join-Path $fsOne '2026-11-04 09-00-00.mp4'), [byte[]](1, 2, 3))
        $fsMac = @('-TestHooks', '-Seam', ($homeSeam + ';Platform=mac'))
        $fsOnPc = ($PSVersionTable.PSEdition -ne 'Core' -or $IsWindows)      # run alone on a real Mac, 'this machine' is a Mac too: only the two Mac cases are drawn there
        $fsCases = @(
            @{ What = 'a pretend Mac, no recordings'; More = $fsMac; Recs = $fsNone; Can = $true; Have = 0 },
            @{ What = 'a pretend Mac, one recording and no clip'; More = $fsMac; Recs = $fsOne; Can = $true; Have = 1 })
        if ($fsOnPc) { $fsCases = @(@{ What = 'this PC, no recordings'; More = $homeMore; Recs = $fsNone; Can = $false; Have = 0 }) + $fsCases }
        $fsGeneral = 'Nothing is made yet. Open Recordings to start.'      # the line before /api/home has answered
        $fsJs = @'
var q = function (id) { return document.getElementById(id); };
var shown = function (e) { return !!e && !e.hidden && e.getClientRects().length > 0; };
var fs = q('first-screen'), line = fs ? fs.querySelector('.first-line') : null;
if (!fs || !line || !q('first-main') || !q('first-where') || !q('first-second')) { return { built: false, saw: (document.body ? document.body.innerText : '').replace(/\s+/g, ' ').substring(0, 160) }; }
return { built: true, screen: shown(fs), line: line.textContent, where: q('first-where').textContent, whereShown: shown(q('first-where')),
  buttons: Array.prototype.filter.call(fs.querySelectorAll('button'), shown).map(function (b) { return b.textContent; }).join('|'),
  page: (window.ClipStudio && ClipStudio.menu.page) || '' };
'@
        $fsServers = New-Object Collections.ArrayList; $fsSeen = New-Object Collections.ArrayList; $fsE = $null
        try {
            foreach ($c in $fsCases) {
                $s = Start-WsServer $c.More -Recs $c.Recs; [void]$fsServers.Add($s)
                $h = Get-WsJson $s '/api/home'
                # A browser of its own for each server. A browser keeps the session cookie by host name, not by port, so one browser sent on to a second server would
                # carry the first server's cookie, and a server reads the cookie BEFORE the ?t= of its link (Serve-Core.ps1, "3. reading"): it would refuse the page (403).
                $fsE = Start-WebEdge ($s.Url + '&menu=folded') -TmpDir $wsTmp
                $drawn = Wait-WebJs $fsE "document.documentElement.getAttribute('data-ready') === '1' && location.port === '$($s.Port)' && !!document.getElementById('first-main') && document.querySelector('#first-screen .first-line').textContent !== '$fsGeneral'" 30000
                $o = Invoke-WebJsBody $fsE $fsJs
                [void]$fsSeen.Add([pscustomobject]@{ Case = $c; Home = $h; Drawn = $drawn; Page = $o })
                Stop-WebEdge $fsE; $fsE = $null
                Stop-WsServer $s
            }
            Check 'the first screen shows the server''s EmptyHint letter for letter, and the folder line and Open the folder show ONLY when CanOpenFolder is true and there is no recording (this PC: no door; a pretend Mac: the door; a pretend Mac with a recording: no door)' {
                Test-WsSame $fsSeen.Count $fsCases.Count 'servers drawn'
                foreach ($x in $fsSeen) {
                    $n = $x.Case.What; $h = $x.Home; $o = $x.Page
                    # the made-up world is the one this check needs: otherwise it would pass without seeing both sides
                    Test-WsSame ([bool]$h.CanOpenFolder) $x.Case.Can "${n}: CanOpenFolder from /api/home"; Test-WsSame ([int]$h.Count) $x.Case.Have "${n}: Count from /api/home"
                    if (-not ([string]$h.EmptyHint).Trim()) { throw "${n}: /api/home sent no EmptyHint" }
                    if (-not $x.Drawn -or -not $o.built) { throw "${n}: the first screen was not drawn with the server's words in 30 s (line: '$($o.line)'$(if (-not $o.built) { "; the window shows: '$($o.saw)'" }))" }
                    if (-not $o.screen -or $o.page) { throw "${n}: the first screen is not what shows (page '$($o.page)')" }
                    if ([int]$h.Count -eq 0) { Test-WsSame $o.line ([string]$h.EmptyHint) "${n}: the line (the server's EmptyHint)" }
                    else { Test-WsSame $o.line 'No clips are made yet. Open Recordings and pick one to find its clips.' "${n}: the line" }
                    if ([bool]$h.CanOpenFolder -and [int]$h.Count -eq 0) {
                        if (-not $o.whereShown) { throw "${n}: the folder line does not show" }
                        Test-WsSame $o.where ('Your recordings folder is ' + [string]$h.Folder + '.') "${n}: the folder line"
                        Test-WsSame $o.buttons 'Open the folder|Open Recordings' "${n}: the buttons"
                    } else {
                        if ($o.whereShown) { throw "${n}: the folder line shows ('$($o.where)')" }
                        Test-WsSame $o.buttons 'Open Recordings' "${n}: the buttons"
                    }
                }
                # the two machines say different things, so a page that wrote its own sentence could not match both
                if ($fsOnPc -and [string]$fsSeen[0].Home.EmptyHint -ceq [string]$fsSeen[1].Home.EmptyHint) { throw 'this PC and the pretend Mac sent the same EmptyHint: the Mac seam did not take' }
            }
        } catch { $script:fail++; Write-Output "  FAIL  the first screen could not be drawn  ->  $($_.Exception.Message)" }
        finally { if ($fsE) { Stop-WebEdge $fsE }; foreach ($s in $fsServers) { Stop-WsServer $s } }
    }

    # ---------- the REAL After-Stream.ps1 -NoDialog (no stand-in for it) on a made-up recording ----------
    $wc = $null
    $ffT = $null; try { $ffT = Get-ClipFfmpeg } catch { $ffT = $null }
    if (-not $ffT) { Skip 'ffmpeg is not on this computer: the real Process stream run was not tried' }
    else {
        try {
            $real = Join-Path $wsTmp 'real'; [void](New-Item -ItemType Directory -Force $real)
            $mk = Join-Path $real '2026-11-03 20-00-00.mp4'
            $null = Invoke-ClipFfmpeg $ffT @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=320x180:r=10:d=150', '-f', 'lavfi', '-i', 'sine=f=330:d=150', '-af', "volume='if(between(t,70,76),1.0,0.02)':eval=frame", '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', $mk)
            if (-not (Test-Path -LiteralPath $mk)) { throw 'the made-up recording could not be made' }
            (Get-Item -LiteralPath $mk).LastWriteTime = (Get-Date).AddMinutes(-10)
            $seamC = 'FeedbackDir=' + $fbDir + ';' + ((@('Cam-Setup.ps1', 'Review-App.ps1', 'Check-Setup.ps1', 'Send-Feedback.ps1', 'Update-App.ps1', 'New-Gallery.ps1') | ForEach-Object { "StandIn=$_>Tests/Web-Home-Job.ps1" }) -join ';')
            # the finder waits after Story (it listens to the recording and picks, cuts and makes nothing); no AI, no speech; gameplay (no understanding first)
            $wc = Start-WsServer @('-TestHooks', '-Seam', $seamC) -Recs $real -SettingsJson '{"runWaits":"story","smartPicks":false,"aiPicks":false,"contentKind":"gameplay","autoHighlights":true,"splitAfterStream":"ask","highlightCount":2}'
            $sc = Get-WsSession $wc
            Check 'the real After-Stream.ps1 -NoDialog: Find clips on a made-up recording runs the real finder with no window, ends done, and its result (from -ResultFile) says what came out; no run file is left' {
                $t0 = Get-Date
                $r = Invoke-WsPost $wc $sc '/api/home/process' '{"name":"2026-11-03 20-00-00.mp4","what":"find"}'; if ($r.Status -ne 200) { throw "start: $($r.Status) $($r.Text)" }
                $v = Wait-WsJob $wc (($r.Text | ConvertFrom-Json).data.JobId) 180
                $secs = [Math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
                if ($v.State -ne 'done') { throw "State $($v.State), exit $($v.ExitCode), result: $($v.Result | ConvertTo-Json -Compress)" }
                if (-not $v.Result) { throw 'no result was written' }
                Test-WsSame $v.Result.ok $true 'ok'; Test-WsSame $v.Result.stopped $false 'stopped'; Test-WsSame $v.Result.recording '2026-11-03 20-00-00.mp4' 'recording'
                if (-not ([string]$v.Result.said).Trim()) { throw 'the result says nothing' }
                if (@(Get-ChildItem -LiteralPath $env:CLIP_JOBS_DIR -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'after-stream-2026-11-03_20-00-00*' }).Count) { throw 'its run file was left behind' }
                if (@(Get-ChildItem -LiteralPath (Join-Path $real 'Highlights') -Recurse -File -Filter '*.mp4' -ErrorAction SilentlyContinue).Count) { throw 'a clip was cut, though the run waits after Story' }
                # the made-up recording is quiet but for one loud stretch at 1:10: the finder picks it and, waiting after Story, writes it down and cuts nothing
                if (-not [string]$v.Result.story) { Skip "the finder picked no moment in the made-up recording (it said: $($v.Result.said)): the Story path was not reached" }
                elseif ([string]$v.Result.said -notmatch '^\d+ moments? picked, nothing cut yet\. They wait for you on Stages\.$') { throw "said: $($v.Result.said)" }
                [void]$wsNotes.Add("real After-Stream -NoDialog (find): $secs s, said: $($v.Result.said)")
            }
        } catch { $script:fail++; Write-Output "  FAIL  the real After-Stream.ps1 run could not be set up  ->  $($_.Exception.Message)" }
        finally { Stop-WsServer $wc }
    }
} finally {
    foreach ($k in $envWas.Keys) { [Environment]::SetEnvironmentVariable($k, $envWas[$k], 'Process') }
    $env:CLIPSTUDIO_RECORDINGS = $wasRecs
}
foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
if ($env:CLIPSTUDIO_WEB_HOME_KEEP_INVENTORY -and (Test-Path (Join-Path $wsTmp 'inventory.json'))) { Copy-Item (Join-Path $wsTmp 'inventory.json') $env:CLIPSTUDIO_WEB_HOME_KEEP_INVENTORY -Force }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
