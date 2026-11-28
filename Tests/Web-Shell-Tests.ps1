# The screens as a local web page (the Mac proof, 11-28): Serve-ClipStudio.ps1 and Web\, run for real.
# A real server is started as a child of this same PowerShell (5.1 or 7) and asked over a plain TCP socket, so a forged Host header or a raw "..", which a
# browser or a web client would tidy away, reaches the server as written. Its data is the fresh test recordings (read only; nothing is written there).
# Run by Tests\Run-Tests.ps1, which dot-sources this file (its Check, Skip and $root); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Shell-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The screens as a local web page (PowerShell $($PSVersionTable.PSVersion)):"

$wsRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'

# One HTTP request over a bare socket. Returns Status, Headers (name -> list of values, lower-case names) and Body (bytes).
function Invoke-WsRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '') {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = 60000; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream()
        $h = $(if ($HostHeader) { $HostHeader } else { "127.0.0.1:$Port" })
        $lines = @("$Method $Path HTTP/1.1", "Host: $h", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        if ($Method -notin 'GET', 'HEAD', 'OPTIONS') { $lines += 'Content-Length: 0' }
        $req = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $s.Write($req, 0, $req.Length)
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
# Starts the server under this same PowerShell and reads the address it prints. Returns the process, the port and the token.
function Start-WsServer([string[]]$More = @()) {
    $exe = (Get-Process -Id $PID).Path
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wsServer, '-PrintUrl', '-Recordings', $wsRecs) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result -or -not $t.Result.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $u = [Uri]$t.Result.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $t.Result.Substring(4); HostName = $u.Host }
}
function Stop-WsServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-WsNear($a, $b, [string]$what) {
    if ($null -eq $a -and $null -eq $b) { return }
    if ($null -eq $a -or $null -eq $b) { throw "$what : got '$a', wanted '$b'" }
    if ([Math]::Abs([double]$a - [double]$b) -gt 1e-6) { throw "$what : got $a, wanted $b" }
}
function Test-WsSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }

Check 'the server and the page files are there, the page script never builds HTML from text (no innerHTML, insertAdjacentHTML, outerHTML, document.write)' {
    foreach ($f in 'Serve-ClipStudio.ps1', 'Web\index.html', 'Web\app.css', 'Web\app.js', 'Web\test\probe.js') { $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" } }
    foreach ($f in 'app.js', 'test\probe.js') { $p = Join-Path (Join-Path $root 'Web') $f; $x = [IO.File]::ReadAllText($p); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function') { if ($x.Contains($bad)) { throw "$f uses $bad" } } }
}
Check 'the page loads nothing from outside: no http(s) address, no CDN, no web font service, in the page, its style or its script' {
    foreach ($f in 'index.html', 'app.css', 'app.js') { $x = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'Web') $f)); if ($x -match 'https?://(?!www\.w3\.org/2000/svg)') { throw "$f names an outside address: $($Matches[0])" }; if ($x -match '(?i)googleapis|cdnjs|jsdelivr|unpkg') { throw "$f names a CDN" } }
}
Check 'the server makes no Windows-only call of its own (no WPF, no Windows Forms, no user32, no registry, no Windows process query, no hidden-window switch)' {
    $x = [IO.File]::ReadAllText($wsServer)
    foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process') { if ($x.Contains($bad)) { throw "Serve-ClipStudio.ps1 uses $bad" } }
    if ($x -match "'[A-Za-z]:\\") { throw 'a drive path is written into the server' }
}

if (-not (Test-Path -LiteralPath $wsRecs)) { Skip "the web page's live checks (the test recordings folder $wsRecs is not on this machine)" }
else {
    $ws = $null
    try {
        $ws = Start-WsServer
        $tokH = @{ 'X-Clip-Token' = $ws.Token }
        Check 'it listens on 127.0.0.1 only, on a free port it picked, with a long random token' {
            if ($ws.HostName -ne '127.0.0.1') { throw "it printed $($ws.HostName)" }
            if ($ws.Port -lt 1024) { throw "port $($ws.Port)" }
            if ($ws.Token -notmatch '^[0-9a-f]{64}$') { throw 'the token is not 64 hex characters' }
            $other = @([Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' -and -not [Net.IPAddress]::IsLoopback($_) })
            foreach ($ip in $other) {
                $c = New-Object Net.Sockets.TcpClient; $ok = $false
                try { $ar = $c.BeginConnect($ip, $ws.Port, $null, $null); if ($ar.AsyncWaitHandle.WaitOne(1500)) { try { $c.EndConnect($ar); $ok = $true } catch { $ok = $false } } } finally { $c.Close() }
                if ($ok) { throw "it answered on $ip, not only on 127.0.0.1" }
            }
        }
        Check 'a second start has a different token' {
            $ws2 = Start-WsServer; try { if ($ws2.Token -eq $ws.Token) { throw 'the same token twice' } } finally { Stop-WsServer $ws2 }
        }
        Check 'with no token every route is refused (403): the page, the data, the script, a font, a clip, a still' {
            foreach ($p in '/', '/api/preview', '/static/app.js', '/static/fonts/BarlowCondensed-Regular.ttf', '/media/clip?path=x', '/media/still?path=x') { $r = Invoke-WsRaw $ws.Port $p; if ($r.Status -ne 403) { throw "$p answered $($r.Status)" } }
        }
        Check 'a wrong token, and the right token in the address of anything but the page, are refused' {
            $r = Invoke-WsRaw $ws.Port '/api/preview' @{ 'X-Clip-Token' = ('0' * 64) }; if ($r.Status -ne 403) { throw "a wrong header token answered $($r.Status)" }
            $r = Invoke-WsRaw $ws.Port ('/?t=' + ('f' * 64)); if ($r.Status -ne 403) { throw "a wrong page token answered $($r.Status)" }
            $r = Invoke-WsRaw $ws.Port ('/api/preview?t=' + $ws.Token); if ($r.Status -ne 403) { throw "the token in the data address answered $($r.Status)" }
            $r = Invoke-WsRaw $ws.Port '/api/preview' @{ Cookie = 'cs_token=' + ('a' * 64) }; if ($r.Status -ne 403) { throw "a wrong cookie answered $($r.Status)" }
        }
        Check 'the page asked for with its token answers 200 and sets the token as an HttpOnly, SameSite=Strict cookie, which then opens the data' {
            $r = Invoke-WsRaw $ws.Port ('/?t=' + $ws.Token)
            if ($r.Status -ne 200) { throw "page answered $($r.Status)" }
            $ck = ($r.Headers['set-cookie'] -join ' | '); if ($ck -notmatch "cs_token=$($ws.Token)" -or $ck -notmatch 'HttpOnly' -or $ck -notmatch 'SameSite=Strict') { throw "cookie: $ck" }
            if ($r.Text -notmatch '/static/app\.js') { throw 'the page does not load its script' }
            if ($r.Text -match 'probe\.js') { throw 'the test probe is on the page without -TestHooks' }
            $r2 = Invoke-WsRaw $ws.Port '/api/preview' @{ Cookie = "cs_token=$($ws.Token)" }; if ($r2.Status -ne 200) { throw "the cookie did not open the data ($($r2.Status))" }
        }
        Check 'a Host header that is not this server is refused, even with the right token (DNS rebinding)' {
            foreach ($hh in "evil.example:$($ws.Port)", 'evil.example', "127.0.0.1:$($ws.Port + 1)", "127.0.0.1.evil.example:$($ws.Port)") {
                $r = Invoke-WsRaw $ws.Port '/api/preview' $tokH 'GET' $hh; if ($r.Status -eq 200) { throw "Host '$hh' was answered" }
            }
            $r = Invoke-WsRaw $ws.Port '/api/preview' $tokH 'GET' "127.0.0.1:$($ws.Port)"; if ($r.Status -ne 200) { throw "its own Host was refused ($($r.Status))" }
        }
        Check 'no answer carries a CORS header, even to a request from another origin; every answer carries nosniff and a self-only Content-Security-Policy' {
            foreach ($p in '/', '/api/preview', '/static/app.js', '/nothing-here') {
                $h = @{ 'X-Clip-Token' = $ws.Token; Origin = 'http://evil.example' }
                $r = Invoke-WsRaw $ws.Port $p $h
                foreach ($k in $r.Headers.Keys) { if ($k -like 'access-control-*') { throw "$p sent $k" } }
                if (($r.Headers['x-content-type-options'] -join '') -ne 'nosniff') { throw "$p has no nosniff" }
                if (($r.Headers['content-security-policy'] -join '') -notmatch "default-src 'self'") { throw "$p has no self-only policy" }
            }
            $r = Invoke-WsRaw $ws.Port '/api/preview' @{ 'X-Clip-Token' = $ws.Token; Origin = 'http://evil.example'; 'Access-Control-Request-Method' = 'GET' } 'OPTIONS'
            if ($r.Status -eq 200 -or @($r.Headers.Keys | Where-Object { $_ -like 'access-control-*' }).Count) { throw "a preflight was answered ($($r.Status))" }
        }
        Check 'only reading is allowed: POST, PUT and DELETE are refused (405)' {
            foreach ($m in 'POST', 'PUT', 'DELETE') { $r = Invoke-WsRaw $ws.Port '/api/preview' $tokH $m; if ($r.Status -ne 405) { throw "$m answered $($r.Status)" } }
            $r = Invoke-WsRaw $ws.Port '/api/probe-report' $tokH 'POST'; if ($r.Status -ne 405) { throw "the probe report was taken without -TestHooks ($($r.Status))" }
        }
        Check 'a path that leaves its root is refused, raw or encoded, in /static, /static/fonts and /media; files outside the allow-list are not served' {
            $paths = @('/static/../Serve-ClipStudio.ps1', '/static/%2e%2e/Serve-ClipStudio.ps1', '/static/..%2fCommon.ps1', '/static/fonts/../../Common.ps1', '/static/fonts/..%2f..%2fCommon.ps1',
                '/static/fonts/OFL.txt', '/static/index.html', '/static/test/probe.js', '/static/%5c..%5cCommon.ps1', '/static/C:/Windows/win.ini', '/static//etc/passwd',
                '/media/clip?path=..%2f..%2fWindows%2fwin.ini', '/media/clip?path=..%2fclip-studio-mac-ui%2fCommon.ps1', ('/media/clip?path=' + [Uri]::EscapeDataString((Join-Path $wsRecs '2026-10-17 22-19-16.mkv'))),
                ('/media/clip?path=' + [Uri]::EscapeDataString('Highlights/2026-10-17 22-19-16/clips.json')), ('/media/clip?path=' + [Uri]::EscapeDataString('Highlights/2026-10-17 22-19-16/2026-10-17 22-19-16 highlight 05 at 0-09-32.mp4')),
                ('/media/clip?path=' + [Uri]::EscapeDataString('Highlights/2026-10-17 22-19-16/Formatted/../clips.json')), '/media/still?path=..%2f..%2fCommon.ps1', '/Common.ps1', '/settings.json')
            foreach ($p in $paths) { $r = Invoke-WsRaw $ws.Port $p $tokH; if ($r.Status -eq 200 -or $r.Status -eq 206) { throw "$p was served ($($r.Status))" } }
            $r = Invoke-WsRaw $ws.Port '/static/app.js' $tokH; if ($r.Status -ne 200) { throw "app.js itself answered $($r.Status)" }
            $r = Invoke-WsRaw $ws.Port '/static/fonts/BarlowCondensed-Bold.ttf' $tokH; if ($r.Status -ne 200 -or ($r.Headers['content-type'] -join '') -ne 'font/ttf') { throw "a font answered $($r.Status)" }
        }

        # ---------- the data: field by field against Preview-Model.ps1 ----------
        $wsWasRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $wsRecs
        try {
            if (-not (Get-Command Get-PreviewModel -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Preview-Model.ps1') }
            $wsRows = @(Get-PreviewClipFiles)
            Check "/api/preview lists the finished clips in Get-PreviewClipFiles' order, with the menu's counts ($($wsRows.Count) clips)" {
                $j = (Invoke-WsRaw $ws.Port '/api/preview' $tokH).Text | ConvertFrom-Json
                Test-WsSame $j.Count $wsRows.Count 'Count'
                if ($wsRows.Count -lt 1) { throw 'the test recordings have no finished clip' }
                Test-WsSame $j.Unseen (@($wsRows | Where-Object { -not $_.Seen }).Count) 'Unseen'
                Test-WsSame $j.Posted (@(Get-PostedClips).Count) 'Posted'
                for ($k = 0; $k -lt $wsRows.Count; $k++) { Test-WsSame $j.Clips[$k].Seen $wsRows[$k].Seen "clip $k Seen" }
            }
            for ($k = 0; $k -lt $wsRows.Count; $k++) {
                $row = $wsRows[$k]
                Check "/api/preview?clip=$k equals Get-PreviewModel field by field: $($row.File.Name)" {
                    $j = ((Invoke-WsRaw $ws.Port "/api/preview?clip=$k" $tokH).Text | ConvertFrom-Json).Clip
                    $m = Get-PreviewModel $row.File (Get-PreviewFacts $row.File) ([bool]$row.Seen)
                    Test-WsSame $j.Index $k 'Index'
                    Test-WsSame ($j.Rel -replace '/', [IO.Path]::DirectorySeparatorChar) ($row.File.FullName.Substring(([IO.Path]::GetFullPath($wsRecs).TrimEnd('\', '/')).Length + 1)) 'Rel'
                    foreach ($f in 'Base', 'Layout', 'Seen', 'HasRecord', 'Title', 'RecClock', 'Opening', 'ChecksPassed', 'ChecksTotal') { Test-WsSame $j.$f $m.$f $f }
                    foreach ($f in 'Length', 'Fps', 'Width', 'Height', 'SongPct') { Test-WsNear $j.$f $m.$f $f }
                    Test-WsSame (@($j.Missing) -join ' | ') (@($m.Missing) -join ' | ') 'Missing'
                    Test-WsSame @($j.Checks).Count @($m.Checks).Count 'Checks count'
                    for ($i = 0; $i -lt @($m.Checks).Count; $i++) { foreach ($f in 'Name', 'Result', 'Value', 'Said') { Test-WsSame @($j.Checks)[$i].$f @($m.Checks)[$i].$f "check $i $f" } }
                    Test-WsSame @($j.Blocks).Count @($m.Blocks).Count 'Blocks count'
                    for ($i = 0; $i -lt @($m.Blocks).Count; $i++) { $a = @($j.Blocks)[$i]; $b = @($m.Blocks)[$i]; Test-WsSame $a.Kind $b.Kind "block $i Kind"; Test-WsSame $a.Label $b.Label "block $i Label"; Test-WsNear $a.A $b.A "block $i A"; Test-WsNear $a.B $b.B "block $i B" }
                    Test-WsSame @($j.Markers).Count @($m.Markers).Count 'Markers count'
                    for ($i = 0; $i -lt @($m.Markers).Count; $i++) { Test-WsNear @($j.Markers)[$i].T @($m.Markers)[$i].T "marker $i T"; Test-WsSame @($j.Markers)[$i].Text @($m.Markers)[$i].Text "marker $i Text" }
                    Test-WsSame $j.LengthText $(if ($null -ne $m.Length) { Format-PreviewLength ([double]$m.Length) } else { '' }) 'LengthText'
                    if ($null -ne $m.Length) {
                        $len = [double]$m.Length; $pk = Get-PreviewPeaks $row.File
                        Test-WsSame @($j.Peaks).Count @($pk).Count 'Peaks count'; for ($i = 0; $i -lt @($pk).Count; $i++) { Test-WsNear @($j.Peaks)[$i] @($pk)[$i] "peak $i" }
                        $tk = @(Get-PreviewRulerTicks $len 1292); Test-WsSame @($j.Timeline.Ticks).Count $tk.Count 'ticks'
                        for ($i = 0; $i -lt $tk.Count; $i++) { Test-WsSame @($j.Timeline.Ticks)[$i].Label $tk[$i].Label "tick $i"; Test-WsSame @($j.Timeline.Ticks)[$i].X $tk[$i].X "tick $i X" }
                        $rc = @(Get-PreviewBlockRects $m.Blocks $len 1292); Test-WsSame @($j.Timeline.Rects).Count $rc.Count 'rects'
                        for ($i = 0; $i -lt $rc.Count; $i++) { Test-WsSame @($j.Timeline.Rects)[$i].X $rc[$i].X "rect $i X"; Test-WsSame @($j.Timeline.Rects)[$i].Width $rc[$i].Width "rect $i Width" }
                        $bs = @(Get-PreviewWaveBars $pk $len 1292 100 $m.Blocks 4.0); Test-WsSame @($j.Timeline.Bars).Count $bs.Count 'bars'
                        for ($i = 0; $i -lt $bs.Count; $i++) { $a = @($j.Timeline.Bars)[$i]; Test-WsSame $a.X $bs[$i].X "bar $i X"; Test-WsNear $a.H $bs[$i].H "bar $i H"; Test-WsSame $a.Kind $bs[$i].Kind "bar $i Kind" }
                    }
                }
            }
            if ($wsRows.Count) {
                $wsClip = $wsRows[0].File; $wsRel = $wsClip.FullName.Substring(([IO.Path]::GetFullPath($wsRecs).TrimEnd('\', '/')).Length + 1) -replace '\\', '/'
                $wsQ = '?path=' + [Uri]::EscapeDataString($wsRel)
                Check 'a clip asked for by range answers 206 with exactly those bytes and the right Content-Range' {
                    $want = New-Object byte[] 100; $fs = [IO.File]::OpenRead($wsClip.FullName); try { [void]$fs.Seek(100, 'Begin'); [void]$fs.Read($want, 0, 100) } finally { $fs.Dispose() }
                    $r = Invoke-WsRaw $ws.Port ('/media/clip' + $wsQ) @{ 'X-Clip-Token' = $ws.Token; Range = 'bytes=100-199' }
                    if ($r.Status -ne 206) { throw "answered $($r.Status)" }
                    Test-WsSame ($r.Headers['content-range'] -join '') "bytes 100-199/$($wsClip.Length)" 'Content-Range'
                    Test-WsSame ($r.Headers['content-type'] -join '') 'video/mp4' 'Content-Type'
                    Test-WsSame $r.Body.Length 100 'length'; for ($i = 0; $i -lt 100; $i++) { if ($r.Body[$i] -ne $want[$i]) { throw "byte $i differs" } }
                }
                Check 'an open range (bytes=0-, as a video asks) answers 206 with a first part of at most 4 MB; a suffix range gives the last bytes; a range past the end is 416' {
                    $r = Invoke-WsRaw $ws.Port ('/media/clip' + $wsQ) @{ 'X-Clip-Token' = $ws.Token; Range = 'bytes=0-' }
                    if ($r.Status -ne 206) { throw "open range answered $($r.Status)" }
                    $cr = ($r.Headers['content-range'] -join ''); if ($cr -notmatch "^bytes 0-(\d+)/$($wsClip.Length)$") { throw "Content-Range $cr" }
                    if ($r.Body.Length -ne [int]$Matches[1] + 1 -or $r.Body.Length -gt 4MB) { throw "a part of $($r.Body.Length) bytes" }
                    $r = Invoke-WsRaw $ws.Port ('/media/clip' + $wsQ) @{ 'X-Clip-Token' = $ws.Token; Range = 'bytes=-50' }
                    Test-WsSame ($r.Headers['content-range'] -join '') "bytes $($wsClip.Length - 50)-$($wsClip.Length - 1)/$($wsClip.Length)" 'suffix Content-Range'
                    $r = Invoke-WsRaw $ws.Port ('/media/clip' + $wsQ) @{ 'X-Clip-Token' = $ws.Token; Range = "bytes=$($wsClip.Length)-" }
                    if ($r.Status -ne 416) { throw "past the end answered $($r.Status)" }
                }
                Check 'the still of a clip is a JPEG decoded from that clip' {
                    $r = Invoke-WsRaw $ws.Port ('/media/still' + $wsQ + '&at=0.5') $tokH
                    if ($r.Status -ne 200 -or $r.Body.Length -lt 1000 -or $r.Body[0] -ne 0xFF -or $r.Body[1] -ne 0xD8) { throw "answered $($r.Status), $($r.Body.Length) bytes" }
                }
            }
        } finally { $env:CLIPSTUDIO_RECORDINGS = $wsWasRecs }
    } finally { Stop-WsServer $ws }

    Check 'with -Once 3 the server answers three requests and stops' {
        $w3 = Start-WsServer @('-Once', '3')
        try {
            foreach ($i in 1..3) { [void](Invoke-WsRaw $w3.Port '/nothing' @{ 'X-Clip-Token' = $w3.Token }) }
            if (-not $w3.Process.WaitForExit(15000)) { throw 'still running 15 s after its third request' }
        } finally { Stop-WsServer $w3 }
    }
    Check 'with -TestHooks the probe is put on the page only when asked for (?probe=1)' {
        $w4 = Start-WsServer @('-TestHooks')
        try {
            $a = Invoke-WsRaw $w4.Port ('/?t=' + $w4.Token); $b = Invoke-WsRaw $w4.Port ('/?t=' + $w4.Token + '&probe=1')
            if ($a.Text -match 'probe\.js') { throw 'the probe is on the plain page' }
            if ($b.Text -notmatch '/static/test/probe\.js') { throw 'the probe is not on the asked-for page' }
        } finally { Stop-WsServer $w4 }
    }
}

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
