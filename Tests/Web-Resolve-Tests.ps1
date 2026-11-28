# The Resolve page as a local web page, a STATUS page (Routes\resolve.ps1, Web\pages\resolve): whether DaVinci Resolve is open, the one line of guidance, and the Resolve
# timelines on record with their notes, each checked against the engine's own reading of the records; that the page writes nothing and has no action; and a headless probe.
# NO RESOLVE IS EVER STARTED, ASKED OR LOOKED FOR BY NAME HERE except by Get-ResolveInfo's own process list. Whether Resolve "is open" is said by the repo's stand-in
# (CLIPSTUDIO_RESOLVE_STUB, as Clip-Library.ps1:390 loads it; the server loads it only with -TestHooks), which reads a mode file this test writes.
# The records with timelines are a copy of the fresh test recordings' clips.json in a temp folder, given timelines and notes through Resolve-Build.ps1's own functions
# (Add-ClipRecordTimeline, Set-ClipRecordTimelineImported, Add-ClipTimelineNote): the fresh recordings themselves are only read.
# The probe drives headless Microsoft Edge through its DevTools port, with its own temporary profile; no window is shown.
# Runs on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Resolve-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Resolve-Tests.ps1
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "Resolve (a status page) as a local web page (PowerShell $($PSVersionTable.PSVersion)):"

$rvFresh = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$rvRecs = $rvFresh
$rvServer = Join-Path $root 'Serve-ClipStudio.ps1'
$rvTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-resolve-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $rvTmp)
$rvNotes = New-Object Collections.ArrayList

# ---------- the frame (copied from Tests\Web-Shell-Tests.ps1, with this file's own names) ----------
function Invoke-RvRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [int]$TimeoutMs = 60000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream()
        $h = $(if ($HostHeader) { $HostHeader } else { "127.0.0.1:$Port" })
        $lines = @("$Method $Path HTTP/1.1", "Host: $h", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        $bb = $(if ($null -ne $SendBody) { [Text.Encoding]::UTF8.GetBytes($SendBody) } else { New-Object byte[] 0 })
        if ($Method -notin 'GET', 'HEAD' -or $bb.Length) { $lines += "Content-Length: $($bb.Length)" }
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
function Start-RvServer([string[]]$More = @()) {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $rvTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $rvTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $rvTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $rvServer, '-PrintUrl', '-Recordings', $rvRecs, '-Instance', "test-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Settings = $set; Seen = $seen; Log = $log }
}
function Stop-RvServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-RvSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-RvSession($s) {
    $r = Invoke-RvRaw $s.Port ('/?t=' + $s.Token)
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-RvPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}, [string[]]$Drop = @()) {
    $h = [ordered]@{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    foreach ($k in $Drop) { $h.Remove($k) }
    $ht = @{}; foreach ($k in $h.Keys) { $ht[$k] = $h[$k] }
    return (Invoke-RvRaw $s.Port $Path $ht 'POST' '' $Json)
}

# ---------- headless Edge through its DevTools port (the probe) ----------
# DevTools' own HTTP answers keep the connection open, so they are read with a plain web client (no proxy), not the raw socket above
function Get-RvDevTools([int]$Port, [string]$Path) { $wc = New-Object Net.WebClient; $wc.Proxy = $null; try { return ($wc.DownloadString("http://127.0.0.1:$Port$Path") | ConvertFrom-Json) } finally { $wc.Dispose() } }
$rvEdgeExe = @('C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe', 'C:\Program Files\Microsoft\Edge\Application\msedge.exe') | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
function Start-RvEdge([string]$Url, [int]$W = 1448, [int]$H = 889) {
    $prof = Join-Path $rvTmp ('edge-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $prof)
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $rvEdgeExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.Arguments = "--headless=new --disable-gpu --mute-audio --no-first-run --no-default-browser-check --user-data-dir=`"$prof`" --window-size=$W,$H --remote-debugging-port=0 about:blank"
    $p = [Diagnostics.Process]::Start($psi); [void]$p.StandardOutput.ReadToEndAsync(); [void]$p.StandardError.ReadToEndAsync()      # Edge's own chatter is not this test's output
    $e = [pscustomobject]@{ Proc = $p; Ws = $null; Prof = $prof; Port = 0; Id = 0 }
    try {
    $portFile = Join-Path $prof 'DevToolsActivePort'; $until = (Get-Date).AddSeconds(30)
    while (-not (Test-Path -LiteralPath $portFile) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 100 }
    $port = 0; while ((Get-Date) -lt $until) { try { $port = [int]((Get-Content -LiteralPath $portFile -ErrorAction Stop)[0]); if ($port) { break } } catch { }; Start-Sleep -Milliseconds 100 }
    if (-not $port) { throw 'headless Edge did not open its DevTools port' }
    $list = $null; while ((Get-Date) -lt $until) { try { $list = @(Get-RvDevTools $port '/json/list' | ForEach-Object { $_ }); if (@($list | Where-Object { $_.type -eq 'page' -and $_.url -eq 'about:blank' }).Count) { break } } catch { }; Start-Sleep -Milliseconds 100 }
    $pg = @($list | Where-Object { $_.type -eq 'page' -and $_.url -eq 'about:blank' })[0]; if (-not $pg) { throw 'headless Edge has no blank page to drive' }
    $ws = New-Object Net.WebSockets.ClientWebSocket; $ws.ConnectAsync([Uri]$pg.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
    $e.Ws = $ws; $e.Port = $port
    [void](Invoke-RvCdp $e 'Page.navigate' @{ url = $Url })
    } catch { Stop-RvEdge $e; throw }      # an Edge that did not come up is not left running
    return $e
}
function Invoke-RvCdp($e, [string]$Method, $Params = @{}, [int]$TimeoutMs = 30000) {
    $e.Id++; $id = $e.Id
    $msg = ConvertTo-Json -Compress -Depth 8 -InputObject ([ordered]@{ id = $id; method = $Method; params = $Params })
    $b = [Text.Encoding]::UTF8.GetBytes($msg)
    $e.Ws.SendAsync((New-Object 'ArraySegment[byte]' (, $b)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait()
    $until = (Get-Date).AddMilliseconds($TimeoutMs); $buf = New-Object byte[] 262144
    while ((Get-Date) -lt $until) {
        $ms = New-Object IO.MemoryStream
        do {
            $t = $e.Ws.ReceiveAsync((New-Object 'ArraySegment[byte]' (, $buf)), [Threading.CancellationToken]::None)
            if (-not $t.Wait([int][Math]::Max(1, ($until - (Get-Date)).TotalMilliseconds))) { throw "DevTools did not answer $Method" }
            $ms.Write($buf, 0, $t.Result.Count)
        } while (-not $t.Result.EndOfMessage)
        $o = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
        if ($o.PSObject.Properties['id'] -and [int]$o.id -eq $id) { if ($o.PSObject.Properties['error'] -and $o.error) { throw "$Method : $($o.error.message)" }; return $o.result }
    }
    throw "DevTools did not answer $Method"
}
# Runs JavaScript in the page (an async function body may be awaited) and returns its value, made plain by JSON.
function Invoke-RvJs($e, [string]$Js, [int]$TimeoutMs = 30000) {
    $r = Invoke-RvCdp $e 'Runtime.evaluate' @{ expression = "(async function () { $Js })().then(function (v) { return JSON.stringify(v === undefined ? null : v); })"; awaitPromise = $true; returnByValue = $true } $TimeoutMs
    if ($r.PSObject.Properties['exceptionDetails'] -and $r.exceptionDetails) { throw "the page threw: $($r.exceptionDetails.exception.description)" }
    return ([string]$r.result.value | ConvertFrom-Json)
}
# A real key press, as the keyboard sends it (keyDown with its text, then keyUp)
function Send-RvKey($e, [string]$Key, [switch]$Shift) {
    $map = @{ Tab = @('Tab', 9, ''); Enter = @('Enter', 13, "`r"); Space = @(' ', 32, ' '); ArrowRight = @('ArrowRight', 39, ''); ArrowLeft = @('ArrowLeft', 37, '') }
    $k = $map[$Key]; $code = $(if ($Key -eq 'Space') { 'Space' } else { $Key }); $mod = $(if ($Shift) { 8 } else { 0 })
    $down = @{ type = $(if ($k[2]) { 'keyDown' } else { 'rawKeyDown' }); key = $k[0]; code = $code; windowsVirtualKeyCode = $k[1]; nativeVirtualKeyCode = $k[1]; modifiers = $mod }; if ($k[2]) { $down.text = $k[2] }
    [void](Invoke-RvCdp $e 'Input.dispatchKeyEvent' $down)
    [void](Invoke-RvCdp $e 'Input.dispatchKeyEvent' @{ type = 'keyUp'; key = $k[0]; code = $code; windowsVirtualKeyCode = $k[1]; nativeVirtualKeyCode = $k[1]; modifiers = $mod })
}
function Stop-RvEdge($e) {
    if (-not $e) { return }
    if ($e.Port) { try { $v = Get-RvDevTools $e.Port '/json/version'; $bw = New-Object Net.WebSockets.ClientWebSocket; $bw.ConnectAsync([Uri]$v.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait(); $b = [Text.Encoding]::UTF8.GetBytes('{"id":1,"method":"Browser.close"}'); $bw.SendAsync((New-Object 'ArraySegment[byte]' (, $b)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait(); Start-Sleep -Milliseconds 500 } catch { } }
    try { if ($e.Port) { [void]$e.Proc.WaitForExit(5000) } } catch { }
    try { if (-not $e.Proc.HasExited) { $e.Proc.Kill() } } catch { }
    if (Get-Command Get-CimInstance -ErrorAction SilentlyContinue) { try { Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($e.Prof) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } } catch { } }
    try { if ($e.Ws) { $e.Ws.Dispose() } } catch { }
    for ($i = 0; $i -lt 20; $i++) { try { Remove-Item -LiteralPath $e.Prof -Recurse -Force -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 250 } }
}
function Wait-RvReady($e, [string]$Page) {
    $until = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $until) { try { if (Invoke-RvJs $e "return document.documentElement.getAttribute('data-ready') === '1' && !!document.getElementById('page-$Page') && !document.getElementById('page-$Page').hidden;") { return } } catch { }; Start-Sleep -Milliseconds 200 }
    throw "the $Page page did not get ready"
}

# ---------- the engine, in this process, for the field-by-field checks ----------
if (-not (Get-Command Get-ClipEntry -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Clip-Record.ps1') }
if (-not (Get-Command Get-ResolveInfo -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Resolve-Timeline.ps1') }
$rvRealInfo = Get-ResolveInfo      # the engine's own answer on this machine (read before any stand-in is named)
# The three record writers of Resolve-Build.ps1, taken out of that file by the PowerShell parser and defined here as they are written there. The whole file is not loaded:
# it loads the face finder (Reaction-Picture.ps1), whose code against System.Drawing does not compile under PowerShell 7.
if (-not (Get-Command Add-ClipRecordTimeline -ErrorAction SilentlyContinue)) {
    $rvAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Resolve-Build.ps1'), [ref]$null, [ref]$null)
    foreach ($fd in @($rvAst.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Add-ClipRecordTimeline', 'Set-ClipRecordTimelineImported', 'Add-ClipTimelineNote' }, $false))) { . ([scriptblock]::Create($fd.Extent.Text)) }
    if (-not (Get-Command Add-ClipTimelineNote -ErrorAction SilentlyContinue)) { throw 'the record writers were not found in Resolve-Build.ps1' }
}

# The stand-in: Get-ResolveInfo, open or not as the mode file says (the shape of Tests\Resolve-Ui-Tests.ps1's stand-in)
$rvMode = Join-Path $rvTmp 'resolve-mode.txt'; [IO.File]::WriteAllText($rvMode, 'closed')
$rvStub = Join-Path $rvTmp 'resolve-stub.ps1'
[IO.File]::WriteAllText($rvStub, @'
function Get-ResolveInfo {
    $m = ''; try { $m = ([IO.File]::ReadAllText($env:CLIPSTUDIO_STUB_MODE_FILE)).Trim() } catch { }
    return [pscustomobject]@{ Installed = $true; Exe = ''; Api = $true; Python = 'stand-in'; Running = ($m -eq 'open'); Edition = $(if ($m -eq 'open') { 'Studio' } else { 'not known' }); Title = '' }
}
'@)
$rvWasStub = $env:CLIPSTUDIO_RESOLVE_STUB; $rvWasMode = $env:CLIPSTUDIO_STUB_MODE_FILE
$env:CLIPSTUDIO_RESOLVE_STUB = $rvStub; $env:CLIPSTUDIO_STUB_MODE_FILE = $rvMode

# What the page must show: every timeline on record, read here straight from the records (Get-ClipMetaFiles, Read-ClipRecordEntries), newest first
function Get-RvExpected([string]$Recs) {
    $out = @()
    foreach ($mf in @(Get-ClipMetaFiles $Recs)) {
        foreach ($e in @(Read-ClipRecordEntries $mf)) {
            if (-not (Get-ClipHasRecord $e) -or -not $e.record.PSObject.Properties['timelines']) { continue }
            foreach ($t in @($e.record.timelines | ForEach-Object { $_ } | Where-Object { $_ })) { $out += [pscustomobject]@{ E = $e; T = $t; Mf = $mf } }
        }
    }
    return @($out | Sort-Object @{ Expression = { [string]$_.T.made }; Descending = $true }, @{ Expression = { [string]$_.T.name } })
}

Check 'the page''s files are there, ASCII only, with LF line ends; the page builds no HTML from text; the route file makes no Windows-only call and registers no action (no POST)' {
    foreach ($f in 'Routes\resolve.ps1', 'Web\pages\resolve\page.js', 'Web\pages\resolve\page.css') {
        $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }
        $b = [IO.File]::ReadAllBytes($p); foreach ($x in $b) { if ($x -gt 127) { throw "$f has a byte over 127" } }; if ([Array]::IndexOf($b, [byte]13) -ge 0) { throw "$f has a CR" }
    }
    $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\resolve\page.js')); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(', 'postJson') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
    $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\resolve.ps1')); foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type', 'Invoke-ClipResolveHelper', 'Read-ClipTimelineNotes $', 'New-ClipTimelineBuild $') { if ($rt.Contains($bad)) { throw "the route uses $bad" } }
    if ($rt -match '-Method POST') { throw 'the route registers an action' }
    if ($rt -match '\.\s*\(Join-Path[^)]*''Resolve-(Build|Window)\.ps1''\)') { throw 'the route loads Resolve-Build.ps1 or Resolve-Window.ps1' }
    $css = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\resolve\page.css')); foreach ($l in ($css -split "`n")) { if ($l -match '^\s*[^/\s].*\{' -and $l -notmatch '^\s*#page-resolve') { throw "a rule not scoped under #page-resolve: $l" } }; if ($css -match '#[0-9a-fA-F]{3,6}\b') { throw 'page.css types a colour of its own' }
}

if (-not (Test-Path -LiteralPath $rvFresh)) { Skip "the Resolve page's live checks (the test recordings folder $rvFresh is not on this machine)" }
else {
    # ---------- the fresh recordings: no timeline on record; the stand-in is not loaded without -TestHooks ----------
    $rs = $null
    try {
        $rvRecs = $rvFresh; $rs = Start-RvServer; $tokH = @{ 'X-Clip-Token' = $rs.Token }
        Check 'on the fresh recordings: no timeline on record (Count 0), and Resolve''s state is the engine''s own Get-ResolveInfo: the stand-in named in the environment is NOT loaded without -TestHooks' {
            [IO.File]::WriteAllText($rvMode, 'open')
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json
            Test-RvSame $j.Count 0 'Count'; Test-RvSame @($j.Timelines).Count 0 'Timelines'; Test-RvSame @(Get-RvExpected $rvFresh).Count 0 'records with timelines'
            Test-RvSame $j.State.Running ([bool]$rvRealInfo.Running) 'Running (the engine''s, not the stand-in''s)'; Test-RvSame $j.State.Installed ([bool]$rvRealInfo.Installed) 'Installed'
            Test-RvSame $j.State.Said $(if ($rvRealInfo.Running) { 'DaVinci Resolve is open.' } else { 'DaVinci Resolve is not open.' }) 'Said'
            [void]$rvNotes.Add("on this machine Get-ResolveInfo says Running $($rvRealInfo.Running), Installed $($rvRealInfo.Installed), Edition '$($rvRealInfo.Edition)'")
            [IO.File]::WriteAllText($rvMode, 'closed')
        }
        Check 'the one line of guidance is the engine''s own (Resolve-Timeline.ps1 $script:ResolveByHand) in 12 words or fewer, the whole sentence beside it; what does not go across is the engine''s $script:ResolveNotAcross' {
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json
            Test-RvSame $j.GuideFull $script:ResolveByHand 'GuideFull'; Test-RvSame $j.NotAcross $script:ResolveNotAcross 'NotAcross'
            if (@($j.Guide -split '\s+').Count -gt 12) { throw "the shown line is $(@($j.Guide -split '\s+').Count) words" }
            if (-not $script:ResolveByHand.Contains('File > Import > Timeline')) { throw 'the engine''s line no longer says File > Import > Timeline: the short line must follow it' }
        }
        Check 'the page has no action: a POST under /api/resolve is refused (404) even with every guard right' {
            $sess = Get-RvSession $rs
            foreach ($p in '/api/resolve', '/api/resolve/open', '/api/resolve/notes', '/api/resolve/running') { $r = Invoke-RvPost $rs $sess $p '{}'; if ($r.Status -ne 404) { throw "$p answered $($r.Status)" } }
        }
        if ($rvEdgeExe) {
            $ed = $null
            try {
                $ed = Start-RvEdge ($rs.Url + '&page=resolve&menu=folded'); Wait-RvReady $ed 'resolve'
                Check 'probe, no timelines: one grey line at the top left where the list would be (not centred), and the state line first, as today' {
                    $m = Invoke-RvJs $ed "var e = document.getElementById('rv-empty'), l = document.getElementById('rv-list'), s = document.getElementById('rv-state'); return { empty: e && e.textContent, tip: e && e.title, align: getComputedStyle(e).textAlign, dx: e.getBoundingClientRect().left - l.getBoundingClientRect().left, dy: e.getBoundingClientRect().top - l.getBoundingClientRect().top, state: s.textContent, stateTop: s.getBoundingClientRect().top - document.getElementById('page-resolve').getBoundingClientRect().top };"
                    Test-RvSame $m.empty 'No Resolve timelines yet. Open in Resolve is under Library, Finished.' 'empty line'
                    if ($m.align -eq 'center' -or $m.dx -gt 2 -or $m.dy -gt 8) { throw "the empty line is $($m.dx), $($m.dy) px in, aligned $($m.align)" }
                    if (@($m.empty -split '\s+').Count -gt 12) { throw 'the empty line is over 12 words' }
                    Test-RvSame $m.state $(if ($rvRealInfo.Running) { 'DaVinci Resolve is open.' } else { 'DaVinci Resolve is not open.' }) 'state line'; if ($m.stateTop -gt 6) { throw "the state line is $($m.stateTop) px down" }
                }
            } finally { Stop-RvEdge $ed }
        }
    } finally { Stop-RvServer $rs }

    # ---------- a copy of the records with timelines on them, and the stand-in Resolve ----------
    $rvRecs = Join-Path $rvTmp 'recs'; $rec = '2026-10-17 22-19-16'; $hl = Join-Path $rvRecs "Highlights\$rec"
    [void](New-Item -ItemType Directory -Force (Join-Path $hl 'Formatted'))
    foreach ($f in 'clips.json', 'moments.json', 'seats.json', 'understanding.json') { $s = Join-Path (Join-Path $rvFresh "Highlights\$rec") $f; if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination $hl } }
    $mf = Join-Path $hl 'clips.json'; $b1 = "$rec highlight 01 at 0-09-47"; $b3 = "$rec highlight 03 at 0-11-10"
    $wasRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $rvRecs
    try {
        [void](Add-ClipRecordTimeline $mf $b1 ([pscustomobject]@{ Timeline = "$b1 v1"; Version = 1; Layout = 'mix'; Project = $rec }) 'script' '' '' $true)
        [void](Set-ClipRecordTimelineImported $mf $b1 "$b1 v1" "$b1 v1 (2)")
        [void](Add-ClipTimelineNote $mf $b1 "$b1 v1" '[Resolve v1, frame 45, 1.5 s] Cut: start on the laugh' 45 1.5 'you')
        [void](Add-ClipTimelineNote $mf $b1 "$b1 v1" '[Resolve v1, frame 120, 4.0 s] Caption: the line is too long here, and this note runs on well past twelve words so it is cut' 120 4.0 'you')
        Start-Sleep -Milliseconds 1100      # the record's clock is to the second: the next timeline is newer
        $rd = Join-Path $hl 'Resolve'; [void](New-Item -ItemType Directory -Force $rd); [IO.File]::WriteAllText((Join-Path $rd "$b1 v2.fcpxml"), '<fcpxml version="1.9"/>')
        [void](Add-ClipRecordTimeline $mf $b1 ([pscustomobject]@{ Timeline = "$b1 v2"; Version = 2; Layout = 'mix'; Project = $rec }) 'fcpxml' (Join-Path $rd "$b1 v2.fcpxml") '' $false)
        [void](Add-ClipRecordTimeline $mf $b3 ([pscustomobject]@{ Timeline = "$b3 v1"; Version = 1; Layout = 'hook'; Project = $rec }) 'fcpxml' (Join-Path $rd "$b3 v1.fcpxml") '' $false)
    } finally { $env:CLIPSTUDIO_RECORDINGS = $wasRecs }
    $want = @(Get-RvExpected $rvRecs)

    $rs = $null
    try {
        [IO.File]::WriteAllText($rvMode, 'closed')
        $rs = Start-RvServer @('-TestHooks'); $tokH = @{ 'X-Clip-Token' = $rs.Token }
        $metaHash = (Get-FileHash -LiteralPath $mf -Algorithm SHA256).Hash; $filesBefore = @(Get-ChildItem -LiteralPath $rvRecs -Recurse -File | ForEach-Object { $_.FullName + '|' + $_.Length + '|' + $_.LastWriteTimeUtc.Ticks })
        Check "GET /api/resolve lists every timeline on record ($($want.Count)), newest first, field by field as Add-ClipRecordTimeline, Set-ClipRecordTimelineImported and Add-ClipTimelineNote wrote them" {
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json
            Test-RvSame $j.Count $want.Count 'Count'; if ($want.Count -ne 3) { throw "the copy has $($want.Count) timelines, not 3" }
            for ($i = 0; $i -lt $want.Count; $i++) {
                $a = @($j.Timelines)[$i]; $t = $want[$i].T; $e = $want[$i].E
                Test-RvSame $a.Name $t.name "$i Name"; Test-RvSame $a.Version $t.version "$i Version"; Test-RvSame $a.Layout $t.layout "$i Layout"; Test-RvSame $a.Made $t.made "$i Made"
                Test-RvSame $a.Project $t.project "$i Project"; Test-RvSame $a.Via $t.via "$i Via"; Test-RvSame $a.Imported ([bool]$t.imported) "$i Imported"
                Test-RvSame $a.ResolveName $(if ($t.PSObject.Properties['resolveName']) { $t.resolveName } else { '' }) "$i ResolveName"; Test-RvSame $a.File $t.fcpxml "$i File"
                Test-RvSame $a.FileThere ([bool]($t.fcpxml -and (Test-Path -LiteralPath (Join-Path (Join-Path (Split-Path $want[$i].Mf -Parent) 'Resolve') $t.fcpxml)))) "$i FileThere"
                Test-RvSame $a.Clip $e.clip "$i Clip"; Test-RvSame $a.Headline ([string]$e.title).Trim() "$i Headline"; Test-RvSame $a.Recording $rec "$i Recording"
                $song = ''; if ($e.moment -and $e.moment.song -and $e.moment.song.title) { $song = ([string]$e.moment.song.title).Trim() } elseif ($e.song -and $e.song.title) { $song = ([string]$e.song.title).Trim() }; Test-RvSame $a.Song $song "$i Song"
                $notes = @($t.notes | ForEach-Object { $_ } | Where-Object { $_ }); Test-RvSame @($a.Notes).Count $notes.Count "$i notes"
                for ($k = 0; $k -lt $notes.Count; $k++) { $n = @($a.Notes)[$k]; Test-RvSame $n.Text $notes[$k].text "$i note $k Text"; Test-RvSame $n.When $notes[$k].when "$i note $k When"; Test-RvSame $n.By $notes[$k].by "$i note $k By"; Test-RvSame $n.Frame $notes[$k].frame "$i note $k Frame" }
            }
            Test-RvSame (@($j.Timelines | ForEach-Object { "$($_.Name)=$($_.Clock)" }) -join ',') (@($want | ForEach-Object { "$($_.T.name)=$(if ($_.E.clip -like '* at 0-09-47') { '9:47' } else { '11:10' })" }) -join ',') 'Clock (the time in the recording, from the clip''s name)'
            Test-RvSame (@($j.Timelines | Where-Object { $_.FileThere } | ForEach-Object { $_.Name }) -join ',') "$b1 v2" 'FileThere (only the file that was written)'
        }
        Check 'Resolve''s state is the stand-in''s (loaded with -TestHooks): closed, then open with its edition in the tooltip; /api/resolve/running says the same' {
            $s = (Invoke-RvRaw $rs.Port '/api/resolve/running' $tokH).Text | ConvertFrom-Json; Test-RvSame $s.Running $false 'Running closed'; Test-RvSame $s.Said 'DaVinci Resolve is not open.' 'Said closed'
            [IO.File]::WriteAllText($rvMode, 'open')
            $s = (Invoke-RvRaw $rs.Port '/api/resolve/running' $tokH).Text | ConvertFrom-Json; Test-RvSame $s.Running $true 'Running open'; Test-RvSame $s.Said 'DaVinci Resolve is open.' 'Said open'; if ($s.SaidFull -notmatch 'Studio') { throw "SaidFull: $($s.SaidFull)" }
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json; Test-RvSame $j.State.Running $true 'State.Running'
            [IO.File]::WriteAllText($rvMode, 'closed')
        }
        if ($rvEdgeExe) {
            $ed = $null
            try {
                $ed = Start-RvEdge ($rs.Url + '&page=resolve&menu=folded'); Wait-RvReady $ed 'resolve'
                Check 'probe: every timeline is a row with its name, what the clip is (the song, not a filler, when no headline is written), when it was built, where it is, and its notes; none is cut short of its tooltip' {
                    $m = Invoke-RvJs $ed "var rows = []; document.querySelectorAll('#rv-list .rv-row').forEach(function (r) { rows.push({ name: r.querySelector('.rv-name').textContent, what: r.querySelector('.rv-what').textContent, facts: r.querySelector('.rv-facts').textContent, notes: Array.prototype.map.call(r.querySelectorAll('.rv-note-text'), function (n) { return n.textContent + '|' + n.title; }), none: !!r.querySelector('.rv-nonotes') }); }); return { head: document.getElementById('rv-head').textContent, rows: rows };"
                    Test-RvSame $m.head 'Timelines built from your clips [3]' 'heading'
                    Test-RvSame @($m.rows).Count 3 'rows'
                    Test-RvSame (@($m.rows | ForEach-Object { $_.name }) -join ' | ') (@($want | ForEach-Object { $_.T.name }) -join ' | ') 'names in order'
                    $by = @{}; foreach ($r in $m.rows) { $by[$r.name] = $r }
                    $v2 = $by["$b1 v2"]; $v1 = $by["$b1 v1"]; $h3 = $by["$b3 v1"]
                    Test-RvSame $v2.what "Let Me Love U Better, 9:47 in the recording, $rec" 'what the clip is'
                    if ($v2.facts -notmatch '^Built \w{3} \d{1,2} \w{3}, \d{1,2}:\d\d (AM|PM), file written: .+ v2\.fcpxml, mix$') { throw "facts of v2: $($v2.facts)" }
                    if ($h3.facts -notmatch 'file gone: .+, hook$') { throw "facts of the hook: $($h3.facts)" }
                    if ($v1.facts -notmatch ', in Resolve as .+ v1 \(2\), mix$') { throw "facts of v1: $($v1.facts)" }
                    Test-RvSame @($v1.notes).Count 2 'notes on v1'; foreach ($n in $v1.notes) { $p = $n -split '\|', 2; Test-RvSame $p[0] $p[1] 'a note and its tooltip' }
                    if (-not $v2.none -or -not $h3.none -or $v1.none) { throw 'a timeline with no notes does not say so (or one with notes does)' }
                }
                Check 'probe: the page has no control of its own (today''s tab has none); Tab never stops inside it; nothing on it carries an inline handler' {
                    $c = Invoke-RvJs $ed "return document.querySelectorAll('#page-resolve button, #page-resolve input, #page-resolve textarea, #page-resolve select, #page-resolve a[href], #page-resolve [tabindex]').length;"
                    Test-RvSame $c 0 'controls'
                    [void](Invoke-RvJs $ed "document.body.focus(); return 1;")
                    $inside = 0; for ($i = 0; $i -lt 16; $i++) { Send-RvKey $ed 'Tab'; if (Invoke-RvJs $ed "return !!(document.activeElement && document.activeElement.closest && document.activeElement.closest('#page-resolve'));") { $inside++ } }
                    Test-RvSame $inside 0 'Tab stops inside the page'
                    $bad = Invoke-RvJs $ed "var bad = []; document.querySelectorAll('#page-resolve *').forEach(function (n) { if (n.tagName === 'SCRIPT') { bad.push('script'); } for (var i = 0; i < n.attributes.length; i++) { if (/^on/i.test(n.attributes[i].name)) { bad.push(n.tagName + ' ' + n.attributes[i].name); } } }); return bad;"
                    if (@($bad).Count) { throw "found: $(@($bad) -join ', ')" }
                }
                Check 'probe: while the page is shown it looks again (Resolve opened: the line says so within 5 s); after leaving it stops looking' {
                    [IO.File]::WriteAllText($rvMode, 'open')
                    $m = Invoke-RvJs $ed "var t0 = performance.now(); while (performance.now() - t0 < 6000 && document.getElementById('rv-state').textContent !== 'DaVinci Resolve is open.') { await new Promise(function (r) { setTimeout(r, 100); }); } return { text: document.getElementById('rv-state').textContent, ms: Math.round(performance.now() - t0), tip: document.getElementById('rv-state').title };" 15000
                    Test-RvSame $m.text 'DaVinci Resolve is open.' 'state after Resolve opened'; [void]$rvNotes.Add("the page saw Resolve open after $($m.ms) ms (it looks every 2 s)")
                    if ($m.tip -notmatch 'cannot show its window inside this page') { throw "tooltip: $($m.tip)" }
                    [IO.File]::WriteAllText($rvMode, 'closed')
                    $m = Invoke-RvJs $ed "document.querySelector('.menu-row[data-page=socials]').click(); await new Promise(function (r) { setTimeout(r, 3000); }); return { shown: window.ClipResolvePage.state.shown, text: document.getElementById('rv-state').textContent };" 15000
                    Test-RvSame $m.shown $false 'still looking after leaving'; Test-RvSame $m.text 'DaVinci Resolve is open.' 'the hidden page was not redrawn after leaving'
                    $m = Invoke-RvJs $ed "document.querySelector('.menu-row[data-page=resolve]').click(); await new Promise(function (r) { setTimeout(r, 1500); }); return document.getElementById('rv-state').textContent;" 15000
                    Test-RvSame $m 'DaVinci Resolve is not open.' 'coming back reads again'
                }
            } finally { Stop-RvEdge $ed }
        } else { Skip 'the Resolve page probe (Microsoft Edge is not on this machine)' }
        Check 'the page wrote nothing: the copy of the records and every file beside them are as they were (clips.json byte for byte)' {
            Test-RvSame (Get-FileHash -LiteralPath $mf -Algorithm SHA256).Hash $metaHash 'clips.json'
            $after = @(Get-ChildItem -LiteralPath $rvRecs -Recurse -File | ForEach-Object { $_.FullName + '|' + $_.Length + '|' + $_.LastWriteTimeUtc.Ticks })
            Test-RvSame ($after -join "`n") ($filesBefore -join "`n") 'the files'
        }
    } finally { Stop-RvServer $rs }
}
$env:CLIPSTUDIO_RESOLVE_STUB = $rvWasStub; $env:CLIPSTUDIO_STUB_MODE_FILE = $rvWasMode
foreach ($n in $rvNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $rvTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
