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
# (it passed its check) and clip 02 copied in with no record of where it came from (refused: "Not checked"), as on today's picture. The app's postqueue.json,
# postdrafts.json and posted-log.csv (beside the app, where Draft-Post.ps1 and the autopilot read them) are put back as they were at the end.
# SAFETY: every server here runs with -TestHooks, so the autopilot and the TikTok window are Tests\Web-Post-Standin.ps1 (it records the call and posts nothing), the
# hand-post step records the call and gives the page no address to open, and CLIP_CLAUDE_EXE points at a file that does not exist (the app's own dry setting): a draft
# writes the plain caption and asks no AI.
$poRec = '2026-10-17 22-19-16'
$poFiles = @{}; foreach ($f in 'postqueue.json', 'postdrafts.json', 'posted-log.csv') { $p = Join-Path $root $f; $poFiles[$f] = $(if (Test-Path -LiteralPath $p) { [IO.File]::ReadAllBytes($p) } else { $null }) }
$poEnv = @{}; foreach ($k in 'CLIP_CLAUDE_EXE', 'CLIPSTUDIO_WEB_POST_RECORD', 'CLIPSTUDIO_WEB_POST_STANDIN_SECONDS', 'CLIPSTUDIO_WEB_POST_STANDIN_FAIL', 'CLIPSTUDIO_RECORDINGS') { $poEnv[$k] = [Environment]::GetEnvironmentVariable($k) }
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
    [IO.File]::WriteAllText((Join-Path $root 'postdrafts.json'), ($poDrafts | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText((Join-Path $root 'postqueue.json'), ([ordered]@{ always = '#reaction #music'; autoOpen = $true; sound = $true; soundDb = -40; autoPost = $false } | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    Remove-Item -LiteralPath (Join-Path $root 'posted-log.csv') -ErrorAction SilentlyContinue
}
function Get-PoJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function Wait-PoJob($s, [string]$Id, [int]$Sec = 60) { $until = (Get-Date).AddSeconds($Sec); do { Start-Sleep -Milliseconds 300; $v = Get-PoJson $s "/api/jobs/status?id=$Id" } while ($v.State -eq 'running' -and (Get-Date) -lt $until); return $v }
function Get-PoRecord { $f = $env:CLIPSTUDIO_WEB_POST_RECORD; if (-not (Test-Path -LiteralPath $f)) { return @() }; return @(Get-Content -LiteralPath $f -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) }

# ---------- the page driven in headless Edge over the DevTools protocol (no window; its own temporary profile) ----------
$poEdge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
$script:poWs = $null; $script:poId = 0
function Start-PoEdge([string]$Url) {
    $prof = Join-Path $wsTmp ('edge-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $prof | Out-Null
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $poEdge; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardOutput = $true
    $psi.Arguments = "--headless=new --disable-gpu --mute-audio --no-first-run --user-data-dir=`"$prof`" --window-size=1448,889 --remote-debugging-port=0 about:blank"
    $p = [Diagnostics.Process]::Start($psi); [void]$p.StandardError.ReadToEndAsync(); [void]$p.StandardOutput.ReadToEndAsync()      # Edge's own console lines are read and dropped
    $portFile = Join-Path $prof 'DevToolsActivePort'; $until = (Get-Date).AddSeconds(30)
    while (-not (Test-Path -LiteralPath $portFile) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 200 }
    $port = [int](@(Get-Content -LiteralPath $portFile)[0])
    $t = $null; for ($i = 0; $i -lt 50 -and -not $t; $i++) { try { $t = @(Invoke-RestMethod "http://127.0.0.1:$port/json/list" -TimeoutSec 5 | ForEach-Object { $_ } | Where-Object { $_.type -eq 'page' })[0] } catch { Start-Sleep -Milliseconds 200 } }
    $script:poWs = New-Object Net.WebSockets.ClientWebSocket
    [void]$script:poWs.ConnectAsync([Uri]$t.webSocketDebuggerUrl, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
    [void](Invoke-PoCdp 'Page.enable' @{})
    [void](Invoke-PoCdp 'Page.navigate' @{ url = $Url })
    return [pscustomobject]@{ Process = $p; Profile = $prof; Port = $port }
}
function Invoke-PoCdp([string]$Method, $Params = @{}, [int]$TimeoutMs = 30000) {
    $script:poId++; $id = $script:poId
    $b = [Text.Encoding]::UTF8.GetBytes((@{ id = $id; method = $Method; params = $Params } | ConvertTo-Json -Depth 20 -Compress))
    [void]$script:poWs.SendAsync((New-Object ArraySegment[byte] -ArgumentList @(, $b)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
    $buf = New-Object byte[] 262144; $until = (Get-Date).AddMilliseconds($TimeoutMs)
    while ((Get-Date) -lt $until) {
        $ms = New-Object IO.MemoryStream
        do { $r = $script:poWs.ReceiveAsync((New-Object ArraySegment[byte] -ArgumentList @(, $buf)), [Threading.CancellationToken]::None).GetAwaiter().GetResult(); $ms.Write($buf, 0, $r.Count) } while (-not $r.EndOfMessage)
        $m = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
        if ($m.id -eq $id) { if ($m.error) { throw "$Method failed: $($m.error.message)" }; return $m.result }
    }
    throw "$Method timed out"
}
function Invoke-PoJs([string]$Js) { $r = Invoke-PoCdp 'Runtime.evaluate' @{ expression = $Js; returnByValue = $true; awaitPromise = $true } 60000; if ($r.exceptionDetails) { throw "page script failed: $($r.exceptionDetails.exception.description)" }; return $r.result.value }
# A real key press (the browser's own Tab moves focus; Enter and Space press the focused button)
function Send-PoKey([string]$Key) {
    $k = @{ Tab = @('Tab', 'Tab', 9, ''); Enter = @('Enter', 'Enter', 13, "`r"); Space = @(' ', 'Space', 32, ' '); Down = @('ArrowDown', 'ArrowDown', 40, '') }[$Key]
    $down = @{ type = 'keyDown'; key = $k[0]; code = $k[1]; windowsVirtualKeyCode = $k[2]; nativeVirtualKeyCode = $k[2] }; if ($k[3]) { $down.text = $k[3] }      # one keyDown with its text: the browser makes the key press itself (a separate 'char' would press twice)
    [void](Invoke-PoCdp 'Input.dispatchKeyEvent' $down)
    [void](Invoke-PoCdp 'Input.dispatchKeyEvent' @{ type = 'keyUp'; key = $k[0]; code = $k[1]; windowsVirtualKeyCode = $k[2]; nativeVirtualKeyCode = $k[2] })
    Start-Sleep -Milliseconds 120
}
function Stop-PoEdge($e) {
    try { if ($script:poWs) { $script:poWs.Dispose() } } catch { }; $script:poWs = $null
    try { if (-not $e.Process.HasExited) { $e.Process.Kill() } } catch { }
    try { Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like "*$($e.Profile)*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } } catch { }
    Start-Sleep -Milliseconds 500; Remove-Item -LiteralPath $e.Profile -Recurse -Force -ErrorAction SilentlyContinue
}
$poActive = 'document.activeElement ? ((document.activeElement.id || document.activeElement.getAttribute(''role'') || document.activeElement.tagName) + '':'' + (document.activeElement.textContent || document.activeElement.value || '''').trim().slice(0, 30)) : '''''
$poStatus = 'document.getElementById(''po-status'').textContent'

try {
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Hook-Cover.ps1'); . (Join-Path $root 'Stages.ps1')      # the engine, to build the scratch queue and to compare against
    $env:CLIP_CLAUDE_EXE = Join-Path $wsTmp 'no-such-claude.exe'
    $env:CLIPSTUDIO_WEB_POST_RECORD = Join-Path $wsTmp 'post-standin.log'
    $env:CLIPSTUDIO_WEB_POST_STANDIN_SECONDS = '2'; $env:CLIPSTUDIO_WEB_POST_STANDIN_FAIL = ''
    Check 'the Post page''s files are there and are ASCII, its script builds no HTML from text, its route file makes no Windows-only call and runs nothing but the app''s own scripts' {
        foreach ($f in 'Routes\post.ps1', 'Web\pages\post\page.js', 'Web\pages\post\page.css', 'Tests\Web-Post-Standin.ps1') { $p = Join-Path $root $f; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }; foreach ($x in [IO.File]::ReadAllBytes($p)) { if ($x -gt 127) { throw "$f has a byte over 127" } } }
        $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\post\page.js')); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
        $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\post.ps1')); foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'Get-CimInstance', 'WindowStyle', 'System.Windows', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type', 'Clipboard', 'explorer') { if ($rt.Contains($bad)) { throw "Routes\post.ps1 uses $bad" } }
        if ($rt -notmatch 'TestHooks\) \{ \$script:PostStandin \} else \{ ''TikTok-Autopilot\.ps1'' \}') { throw 'the autopilot is not replaced by the stand-in under -TestHooks' }
    }
    $poRecs = New-PoFixture 'post-recs'; Set-PoAppFiles
    $wp = $null
    try {
        $env:CLIPSTUDIO_RECORDINGS = $poRecs
        $wsRecsWas = $wsRecs; $wsRecs = $poRecs
        try { $wp = Start-WsServer @('-TestHooks') -Instance ('test-post-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)) } finally { $wsRecs = $wsRecsWas }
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
            $pq = Get-Content -LiteralPath (Join-Path $root 'postqueue.json') -Raw | ConvertFrom-Json
            foreach ($k in 'always', 'autoOpen', 'sound', 'soundDb', 'autoPost') { Test-WsSame $d.Prefs.$k $pq.$k "Prefs.$k" }
            $dr = $d.Queue[1].Draft; $raw = (Get-Content -LiteralPath (Join-Path $root 'postdrafts.json') -Raw -Encoding UTF8 | ConvertFrom-Json).$poName02
            Test-WsSame $dr.Ready $true 'Ready'; Test-WsSame $dr.Caption $raw.caption 'Caption'; Test-WsSame $dr.Note 'Caption ready.' 'Note'; Test-WsSame $dr.Ask $true 'Ask'
            Test-WsSame (@($dr.Questions) -join '|') (@($raw.questions) -join '|') 'Questions'
            Test-WsSame $dr.Why 'Searches it should rank for: song reaction, first time hearing.  Best cover: the frame at 0:03.  A pause makes people stay.' 'Why'
            Test-WsSame $d.Queue[0].Draft.Ready $false 'clip 04 has no draft'; Test-WsSame $d.Queue[0].Draft.Note '' 'its note'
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
            $before = [IO.File]::ReadAllText((Join-Path $root 'postqueue.json'))
            foreach ($a in 'prefs', 'copy', 'anyway', 'manual', 'markposted', 'autopilot', 'draft', 'window') {
                $body = (@{ name = $poName02; caption = 'x'; always = '#changed'; autoPost = $true } | ConvertTo-Json -Compress)
                $r = Invoke-WsPost $wp $sp "/api/post/$a" $body -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "$a without the form token answered $($r.Status)" }
                $r = Invoke-WsPost $wp $sp "/api/post/$a" $body -Drop @('Origin'); if ($r.Status -ne 403) { throw "$a without Origin answered $($r.Status)" }
                if ((Invoke-WsRaw $wp.Port "/api/post/$a" @{ 'X-Clip-Token' = $wp.Token }).Status -ne 404) { throw "$a answers a GET" }
            }
            Test-WsSame ([IO.File]::ReadAllText((Join-Path $root 'postqueue.json'))) $before 'postqueue.json'
            if (@(Get-PoRecord).Count) { throw 'the stand-in was called' }
            if (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) 'posted-from.json')) { $m = Get-Content -LiteralPath (Join-Path (Get-PostedFolder) 'posted-from.json') -Raw | ConvertFrom-Json; if ($m.$poName02) { throw 'Post it anyway was recorded' } }
        }
        Check 'Save preferences writes postqueue.json as today''s Save-Prefs does (soundDb kept) and logs what changed; a wrong type or too long a text is 400 and the file is unchanged' {
            $r = Invoke-WsPost $wp $sp '/api/post/prefs' '{"always":"#reaction #gta6","autoOpen":false}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $pq = Get-Content -LiteralPath (Join-Path $root 'postqueue.json') -Raw | ConvertFrom-Json
            Test-WsSame $pq.always '#reaction #gta6' 'always'; Test-WsSame $pq.autoOpen $false 'autoOpen'; Test-WsSame $pq.soundDb -40 'soundDb'; Test-WsSame $pq.sound $true 'sound'
            if ((Get-Content $wp.Log -Raw) -notmatch 'post\.prefs : post preferences: always ''#reaction #music'' -> ''#reaction #gta6'', autoOpen ''True'' -> ''False''') { throw 'the change is not in the log' }
            $before = [IO.File]::ReadAllText((Join-Path $root 'postqueue.json'))
            foreach ($bad in '{"autoPost":"yes"}', '{"sound":1}', ('{"always":"' + ('#a' * 300) + '"}'), '{"always":5}') { $r = Invoke-WsPost $wp $sp '/api/post/prefs' $bad; if ($r.Status -ne 400) { throw "$bad answered $($r.Status)" } }
            Test-WsSame ([IO.File]::ReadAllText((Join-Path $root 'postqueue.json'))) $before 'postqueue.json after the refusals'
        }
        Check 'Copy caption answers the caption with every always-tag it lacks added (Get-CaptionText), saves the hashtags, and refuses a clip not in the queue (404)' {
            $r = Invoke-WsPost $wp $sp '/api/post/copy' (@{ name = $poName02; caption = "Hook line`n`n#reaction"; always = '#reaction #gta6 #Reaction' } | ConvertTo-Json -Compress)
            if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame ($r.Text | ConvertFrom-Json).data.Caption "Hook line`n`n#reaction #gta6" 'the caption'
            Test-WsSame (Get-Content -LiteralPath (Join-Path $root 'postqueue.json') -Raw | ConvertFrom-Json).always '#reaction #gta6 #Reaction' 'always saved'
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
        Check 'a draft is a job: Draft-Post.ps1 under the app''s dry setting writes the plain caption (no AI asked); the same clip twice at once is 409; a refused clip without force is 409' {
            $r = Invoke-WsPost $wp $sp '/api/post/draft' (@{ name = $poName04; force = $true } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId
            $r2 = Invoke-WsPost $wp $sp '/api/post/draft' (@{ name = $poName04; force = $true } | ConvertTo-Json -Compress)
            $v = Get-PoJson $wp "/api/jobs/status?id=$id"
            if ($v.State -eq 'running' -and $r2.Status -ne 409) { throw "a second draft of the same clip answered $($r2.Status)" }
            $v = Wait-PoJob $wp $id 120; Test-WsSame $v.State 'done' 'State'
            $dr = (Get-Content -LiteralPath (Join-Path $root 'postdrafts.json') -Raw -Encoding UTF8 | ConvertFrom-Json).$poName04
            Test-WsSame $dr.status 'fallback' 'status'; Test-WsSame $dr.note 'Claude is not available on this PC, so this is a plain caption.' 'note (the dry setting: no Claude)'
            $q = (Get-PoJson $wp '/api/post').Queue[0]; Test-WsSame $q.Draft.Ready $true 'Ready'; Test-WsSame $q.Draft.Caption $dr.caption 'the page''s caption'
            $fx = New-PoFixture 'post-recs-x'; $env:CLIPSTUDIO_RECORDINGS = $poRecs      # a second copy only to have a refused clip again
            $wsRecsWas = $wsRecs; $wsRecs = $fx; $wx = $null
            try {
                $wx = Start-WsServer @('-TestHooks'); $sx = Get-WsSession $wx
                $r = Invoke-WsPost $wx $sx '/api/post/draft' (@{ name = $poName02 } | ConvertTo-Json -Compress); Test-WsSame $r.Status 409 'a refused clip'
            } finally { Stop-WsServer $wx; $wsRecs = $wsRecsWas }
        }
        Check 'test mode refuses a draft without the app''s dry setting (no CLIP_CLAUDE_EXE): no AI can be asked from a test' {
            $was = $env:CLIP_CLAUDE_EXE; $env:CLIP_CLAUDE_EXE = ''; $wsRecsWas = $wsRecs; $wsRecs = $poRecs; $wx = $null
            try { $wx = Start-WsServer @('-TestHooks') } finally { $env:CLIP_CLAUDE_EXE = $was; $wsRecs = $wsRecsWas }
            try {
                $r = Invoke-WsPost $wx (Get-WsSession $wx) '/api/post/draft' (@{ name = $poName04; force = $true } | ConvertTo-Json -Compress)
                Test-WsSame $r.Status 409 'status'; if ($r.Text -notmatch 'dry setting') { throw $r.Text }
            } finally { Stop-WsServer $wx }
        }
        Check 'Post for me (the autopilot) is a job run by the STAND-IN in test mode: refused while Post for me is off; started, it records -JobFile -MarkPosted -ResultFile with the clip and caption; one at a time (409); its result is read back; nothing is moved' {
            Remove-Item -LiteralPath $env:CLIPSTUDIO_WEB_POST_RECORD -ErrorAction SilentlyContinue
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
            if (-not (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) $poName04))) { throw 'the clip was moved' }
            $r = Invoke-WsPost $wp $sp '/api/post/window' '{}'; if ($r.Status -ne 200) { throw "the TikTok window answered $($r.Status)" }
            [void](Wait-PoJob $wp (($r.Text | ConvertFrom-Json).data.JobId) 30); $rec = @(Get-PoRecord); Test-WsSame $rec[-1].step 'open-window' 'the window: the stand-in, nothing opened'
            [void](Invoke-WsPost $wp $sp '/api/post/prefs' '{"autoPost":false}')
        }
        Check 'Mark posted moves the file to Posted\TikTok and appends posted-log.csv with the caption (today''s format), logs it, and the summary counts it; a name not in the queue is 404' {
            $r = Invoke-WsPost $wp $sp '/api/post/markposted' (@{ name = $poName04; caption = "Line one`nsaid ""hi"""; always = '#reaction' } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            if (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) $poName04)) { throw 'still in Posted' }
            if (-not (Test-Path -LiteralPath (Join-Path (Get-PostedFolder) "TikTok\$poName04"))) { throw 'not in Posted\TikTok' }
            $csv = @(Get-Content -LiteralPath (Join-Path $root 'posted-log.csv') -Encoding UTF8); Test-WsSame $csv[0] 'posted,file,caption' 'header'
            if ($csv[1] -notmatch ('^"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d","' + [regex]::Escape($poName04) + '","Line one said ''hi'' #reaction"$')) { throw "the line: $($csv[1])" }
            $d2 = Get-PoJson $wp '/api/post'; Test-WsSame $d2.Summary.Text '1 waiting. 1 posted so far.' 'Summary'
            if ((Get-Content $wp.Log -Raw) -notmatch [regex]::Escape("post.markposted : marked posted to TikTok: $poName04")) { throw 'not in the log' }
            $r = Invoke-WsPost $wp $sp '/api/post/markposted' (@{ name = $poName04 } | ConvertTo-Json -Compress); Test-WsSame $r.Status 404 'the same clip again'
        }
    } finally { Stop-WsServer $wp }

    # ---------- the page itself, in headless Edge ----------
    if (-not $poEdge) { Skip 'the Post page in headless Edge: Microsoft Edge is not on this PC' }
    else {
        Remove-Item -LiteralPath $env:CLIPSTUDIO_WEB_POST_RECORD -ErrorAction SilentlyContinue
        $poRecs2 = New-PoFixture 'post-recs-page'; Set-PoAppFiles
        $wsRecsWas = $wsRecs; $wsRecs = $poRecs2; $wq = $null; $edge = $null
        try {
            $wq = Start-WsServer @('-TestHooks'); $wsRecs = $wsRecsWas
            $edge = Start-PoEdge ($wq.Url + '&page=post&menu=folded')
            Invoke-PoJs 'new Promise(function (r) { var n = 0; (function w() { if ((document.documentElement.getAttribute(''data-ready'') === ''1'' && document.querySelectorAll(''#po-list .po-row'').length) || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
            Invoke-PoJs 'window.__opened = []; window.open = function (u) { window.__opened.push(String(u)); return null; }; 1' | Out-Null
            Check 'the page loads in headless Edge: the queue''s two rows with their lines, the first clip chosen, its video and still from /api/post, POST TO TIKTOK on, the More fold shut (the chosen clip passed)' {
                $o = Invoke-PoJs '(function () { var rows = Array.prototype.map.call(document.querySelectorAll(''#po-list .po-row''), function (r) { return r.textContent; }); return { rows: rows, sel: document.querySelector(''#po-list .po-row[aria-selected="true"]'').textContent, src: document.getElementById(''po-video'').getAttribute(''src''), post: document.getElementById(''po-post'').textContent, dis: document.getElementById(''po-post'').disabled, more: document.getElementById(''po-more-btn'').getAttribute(''aria-expanded''), summary: document.getElementById(''po-summary'').textContent, gate: document.getElementById(''po-gatenote'').textContent }; })()'
                Test-WsSame @($o.rows).Count 2 'rows'; if ($o.rows[1] -notmatch 'Not checked: where it came from is not on record') { throw "row 2: $($o.rows[1])" }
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
                $o = Invoke-PoJs '({ t: document.getElementById(''po-anyway'').textContent, armed: document.getElementById(''po-anyway'').classList.contains(''ui-armed'') })'
                Test-WsSame $o.armed $true 'armed after one press'; if ((Get-PostedGate (Join-Path (Get-PostedFolder) $poName02)).Ok) { throw 'one press already recorded it' }
                Send-PoKey 'Space'; Start-Sleep -Milliseconds 2000
                Test-WsSame (Get-PostedGate (Join-Path (Get-PostedFolder) $poName02)).Ok $true 'passes after the second press'
                Test-WsSame (Invoke-PoJs $poStatus) 'Recorded as your call. Nothing is posted yet.' 'status'
            }
            Check 'POST TO TIKTOK on a passed clip: Claude''s open question is asked first; then the first press only arms it (red, press again) and posts nothing; the second goes through the stand-in, the caption is copied, and no posting site is opened' {
                Invoke-PoJs 'document.getElementById(''po-post'').focus(); 1' | Out-Null; Send-PoKey 'Enter'
                Test-WsSame (Invoke-PoJs $poStatus) 'Claude has a question. Answer it, or press Post again.' 'the question first'
                Send-PoKey 'Enter'
                $o = Invoke-PoJs '({ t: document.getElementById(''po-post'').textContent, armed: document.getElementById(''po-post'').classList.contains(''po-armed''), s: document.getElementById(''po-status'').textContent })'
                Test-WsSame $o.armed $true 'armed'; Test-WsSame $o.t 'Post to TikTok: press again' 'its words'; if (@(Get-PoRecord).Count) { throw 'one press posted' }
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
        } finally { if ($edge) { Stop-PoEdge $edge }; Stop-WsServer $wq; $wsRecs = $wsRecsWas }
    }
} finally {
    foreach ($f in $poFiles.Keys) { $p = Join-Path $root $f; if ($null -eq $poFiles[$f]) { Remove-Item -LiteralPath $p -ErrorAction SilentlyContinue } else { [IO.File]::WriteAllBytes($p, $poFiles[$f]) } }
    foreach ($k in $poEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $poEnv[$k]) }
}

foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
