# The screens as a local web page (the Mac build: proof 11-28, framework 11-28): Serve-ClipStudio.ps1, Serve-Core.ps1, Routes\ and Web\, run for real.
# A real server is started as a child of this same PowerShell (5.1 or 7) and asked over a plain TCP socket, so a forged Host header, a raw "..", a missing Origin or a
# chunked body, which a browser or a web client would tidy away, reaches the server as written. Its data is the fresh test recordings (read only; nothing is written there).
# Every server these tests start has its own instance name and its own settings.json, seen-clips.json and log in a temp folder: nothing of the app's own is touched.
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
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-tests-' + [Guid]::NewGuid().ToString('N'))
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

# ---------- the files ----------
Check 'the server, the framework, the shell, the components and the Preview page are there; no page script builds HTML from text (no innerHTML, insertAdjacentHTML, outerHTML, document.write, eval)' {
    foreach ($f in 'Serve-ClipStudio.ps1', 'Serve-Core.ps1', 'Routes\shell.ps1', 'Routes\jobs.ps1', 'Routes\preview.ps1', 'Routes\test.ps1', 'Web\index.html', 'Web\app.css', 'Web\app.js', 'Web\ui\ui.css', 'Web\ui\ui.js',
        'Web\pages\preview\page.js', 'Web\pages\preview\page.css', 'Web\pages\demo\page.js', 'Web\test\probe.js', 'Tests\Web-Test-Job.ps1') { $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" } }
    foreach ($f in (Get-WsFiles (Join-Path $root 'Web') @('.js'))) { $x = [IO.File]::ReadAllText($f.FullName); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'window.confirm', 'window.alert', 'alert(', 'confirm(') { if ($x.Contains($bad)) { throw "$($f.Name) uses $bad" } } }
}
Check 'the web files and the server files are ASCII only' {
    $files = @(Get-WsFiles (Join-Path $root 'Web') @('.js', '.css', '.html')) + @(Get-WsFiles (Join-Path $root 'Routes') @('.ps1')) + @(Get-WsFiles (Join-Path $root 'Workers') @('.ps1')) + @(Get-Item (Join-Path $root 'Serve-ClipStudio.ps1'), (Join-Path $root 'Serve-Core.ps1'), (Join-Path $root 'Tests\Web-Test-Job.ps1'))
    foreach ($f in $files) { $b = [IO.File]::ReadAllBytes($f.FullName); foreach ($x in $b) { if ($x -gt 127) { throw "$($f.Name) has a byte over 127" } } }
}
Check 'the page loads nothing from outside: no http(s) address, no CDN, no web font service, in any page, style or script' {
    foreach ($f in (Get-WsFiles (Join-Path $root 'Web') @('.js', '.css', '.html'))) { $x = [IO.File]::ReadAllText($f.FullName); if ($x -match 'https?://(?!www\.w3\.org/2000/svg)') { throw "$($f.Name) names an outside address: $($Matches[0])" }; if ($x -match '(?i)googleapis|cdnjs|jsdelivr|unpkg') { throw "$($f.Name) names a CDN" } }
}
Check 'the server makes no Windows-only call of its own (no WPF, no Windows Forms, no user32, no registry, no Windows process query, no hidden-window switch), in the server, the framework or a route file' {
    foreach ($f in @((Get-Item $wsServer), (Get-Item (Join-Path $root 'Serve-Core.ps1'))) + @(Get-WsFiles (Join-Path $root 'Routes') @('.ps1')) + @(Get-WsFiles (Join-Path $root 'Workers') @('.ps1'))) {
        $x = [IO.File]::ReadAllText($f.FullName)
        foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex') { if ($x.Contains($bad)) { throw "$($f.Name) uses $bad" } }
        if ($x -match "'[A-Za-z]:\\") { throw "a drive path is written into $($f.Name)" }
    }
}
Check 'a route file has no generic "run this": no Invoke-Expression, no script block made from text, no Start-Process (a job starts one of the app''s scripts through Start-ClipJobChild)' {
    foreach ($f in (Get-WsFiles (Join-Path $root 'Routes') @('.ps1'))) { $x = [IO.File]::ReadAllText($f.FullName); foreach ($bad in 'Invoke-Expression', 'iex ', 'ScriptBlock]::Create', 'Start-Process', 'Add-Type') { if ($x.Contains($bad)) { throw "$($f.Name) uses $bad" } } }
}
Check 'Register-ClipRoute refuses a path outside the page''s own /api/<page>/, a POST that is not one named action, a bad page name, and the same path twice (the server does not start)' {
    $probe = Join-Path $wsTmp 'register-probe.ps1'
    [IO.File]::WriteAllText($probe, @"
`$ClipShared = [hashtable]::Synchronized(@{ TestHooks = `$false; Lock = (New-Object Object); LogFile = '$(Join-Path $wsTmp 'reg.log')'; SettingsFile = '$(Join-Path $wsTmp 'reg-settings.json')'; SeenFile = '$(Join-Path $wsTmp 'reg-seen.json')'; Forms = @{}; Jobs = @{} })
`$env:CLIPSTUDIO_RECORDINGS = '$wsRecs'
. '$(Join-Path $root 'Serve-Core.ps1')'
`$h = { param(`$R) 1 }
`$out = @()
foreach (`$c in @(@('GET', 'probe-x', '/api/socials/x'), @('GET', 'probe-x', '/static/x'), @('POST', 'probe-x', '/api/probe-x'), @('POST', 'probe-x', '/api/probe-x/a/b/c'), @('POST', 'Probe-X', '/api/Probe-X/save'), @('GET', 'preview', '/api/preview'), @('POST', 'probe-x', '/api/probe-x/save;rm'))) {
    try { Register-ClipRoute -Method `$c[0] -Page `$c[1] -Path `$c[2] -Handler `$h; `$out += "TAKEN `$(`$c -join ' ')" } catch { `$out += 'refused' }
}
try { Register-ClipRoute -Method POST -Page probe-x -Path '/api/probe-x/save' -Handler `$h; `$out += 'first ok' } catch { `$out += "first refused `$(`$_.Exception.Message)" }
try { Register-ClipRoute -Method POST -Page probe-x -Path '/api/probe-x/save' -Handler `$h; `$out += 'TAKEN twice' } catch { `$out += 'refused twice' }
`$out -join '|'
"@)
    $o = & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $probe 2>&1 | Select-Object -Last 1
    if ([string]$o -ne 'refused|refused|refused|refused|refused|refused|refused|first ok|refused twice') { throw "got: $o" }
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
        Check 'a second start (another instance) has a different token' {
            $ws2 = Start-WsServer; try { if ($ws2.Token -eq $ws.Token) { throw 'the same token twice' } } finally { Stop-WsServer $ws2 }
        }
        Check 'with no token every route is refused (403): the page, the data, the shell, the jobs, the script, a component, a page module, a font, a clip, a still' {
            foreach ($p in '/', '/api/preview', '/api/shell', '/api/jobs', '/static/app.js', '/static/ui/ui.js', '/static/pages/preview/page.js', '/static/fonts/BarlowCondensed-Regular.ttf', '/media/clip?path=x', '/media/still?path=x') { $r = Invoke-WsRaw $ws.Port $p; if ($r.Status -ne 403) { throw "$p answered $($r.Status)" } }
        }
        Check 'a wrong token, and the right token in the address of anything but the page, are refused' {
            $r = Invoke-WsRaw $ws.Port '/api/preview' @{ 'X-Clip-Token' = ('0' * 64) }; if ($r.Status -ne 403) { throw "a wrong header token answered $($r.Status)" }
            $r = Invoke-WsRaw $ws.Port ('/?t=' + ('f' * 64)); if ($r.Status -ne 403) { throw "a wrong page token answered $($r.Status)" }
            $r = Invoke-WsRaw $ws.Port ('/api/preview?t=' + $ws.Token); if ($r.Status -ne 403) { throw "the token in the data address answered $($r.Status)" }
            $r = Invoke-WsRaw $ws.Port '/api/preview' @{ Cookie = 'cs_token=' + ('a' * 64) }; if ($r.Status -ne 403) { throw "a wrong cookie answered $($r.Status)" }
        }
        Check 'the page asked for with its token answers 200, sets the token as an HttpOnly, SameSite=Strict cookie which then opens the data, and carries a new anti-forgery token on every load' {
            $r = Invoke-WsRaw $ws.Port ('/?t=' + $ws.Token)
            if ($r.Status -ne 200) { throw "page answered $($r.Status)" }
            $ck = ($r.Headers['set-cookie'] -join ' | '); if ($ck -notmatch "cs_token=$($ws.Token)" -or $ck -notmatch 'HttpOnly' -or $ck -notmatch 'SameSite=Strict') { throw "cookie: $ck" }
            if ($r.Text -notmatch '/static/app\.js' -or $r.Text -notmatch '/static/ui/ui\.js') { throw 'the page does not load its scripts' }
            if ($r.Text -match 'probe\.js') { throw 'the test probe is on the page without -TestHooks' }
            $a = (Get-WsSession $ws).Form; $b = (Get-WsSession $ws).Form; if ($a -eq $b -or $a -eq $ws.Token) { throw 'the anti-forgery token is not new on each load' }
            $r2 = Invoke-WsRaw $ws.Port '/api/preview' @{ Cookie = "cs_token=$($ws.Token)" }; if ($r2.Status -ne 200) { throw "the cookie did not open the data ($($r2.Status))" }
        }
        Check 'M26: the right link opens the page and replaces a stale cookie (an older start''s); a wrong link is still refused, a right cookie still opens it, and the link opens nothing but the page' {
            $old = 'cs_token=' + ('e' * 64); $right = "cs_token=$($ws.Token)"; $no = 'This address needs the link Clip Studio printed when it started.'
            $r = Invoke-WsRaw $ws.Port ('/?t=' + $ws.Token) @{ Cookie = $old }; if ($r.Status -ne 200) { throw "(a) the right link with a stale cookie answered $($r.Status)" }
            $ck = ($r.Headers['set-cookie'] -join ' | '); if ($ck -notmatch "cs_token=$($ws.Token)" -or $ck -notmatch 'HttpOnly' -or $ck -notmatch 'SameSite=Strict') { throw "(a) cookie: $ck" }
            $r = Invoke-WsRaw $ws.Port ('/?t=' + ('f' * 64)) @{ Cookie = $old }; if ($r.Status -ne 403 -or $r.Text -cne $no) { throw "(b) a wrong link with a wrong cookie answered $($r.Status): $($r.Text)" }
            $r = Invoke-WsRaw $ws.Port ('/?t=' + ('f' * 64)) @{ Cookie = $right }; if ($r.Status -ne 200) { throw "(c) a wrong link with the right cookie answered $($r.Status)" }
            if ($r.Headers.ContainsKey('set-cookie')) { throw "(c) the cookie was set again: $($r.Headers['set-cookie'] -join ' | ')" }
            $r = Invoke-WsRaw $ws.Port '/' @{ Cookie = $old }; if ($r.Status -ne 403 -or $r.Text -cne $no) { throw "(d) no link with a wrong cookie answered $($r.Status): $($r.Text)" }
            $r = Invoke-WsRaw $ws.Port ('/api/shell?t=' + $ws.Token) @{ Cookie = $old }; if ($r.Status -ne 403) { throw "(e) the right link on /api/shell with a wrong cookie answered $($r.Status)" }
        }
        Check 'a Host header that is not this server is refused, even with the right token (DNS rebinding)' {
            foreach ($hh in "evil.example:$($ws.Port)", 'evil.example', "127.0.0.1:$($ws.Port + 1)", "127.0.0.1.evil.example:$($ws.Port)") {
                $r = Invoke-WsRaw $ws.Port '/api/preview' $tokH 'GET' $hh; if ($r.Status -eq 200) { throw "Host '$hh' was answered" }
            }
            $r = Invoke-WsRaw $ws.Port '/api/preview' $tokH 'GET' "127.0.0.1:$($ws.Port)"; if ($r.Status -ne 200) { throw "its own Host was refused ($($r.Status))" }
        }
        Check 'no answer carries a CORS header, even to a request from another origin; every answer carries nosniff and a self-only Content-Security-Policy' {
            foreach ($p in '/', '/api/preview', '/api/shell', '/static/app.js', '/nothing-here') {
                $h = @{ 'X-Clip-Token' = $ws.Token; Origin = 'http://evil.example' }
                $r = Invoke-WsRaw $ws.Port $p $h
                foreach ($k in $r.Headers.Keys) { if ($k -like 'access-control-*') { throw "$p sent $k" } }
                if (($r.Headers['x-content-type-options'] -join '') -ne 'nosniff') { throw "$p has no nosniff" }
                if (($r.Headers['content-security-policy'] -join '') -notmatch "default-src 'self'") { throw "$p has no self-only policy" }
            }
            $r = Invoke-WsRaw $ws.Port '/api/preview' @{ 'X-Clip-Token' = $ws.Token; Origin = 'http://evil.example'; 'Access-Control-Request-Method' = 'POST' } 'OPTIONS'
            if ($r.Status -eq 200 -or @($r.Headers.Keys | Where-Object { $_ -like 'access-control-*' }).Count) { throw "a preflight was answered ($($r.Status))" }
        }
        Check 'PUT, DELETE and OPTIONS are refused (405); the probe report is not taken without -TestHooks' {
            foreach ($m in 'PUT', 'DELETE', 'OPTIONS') { $r = Invoke-WsRaw $ws.Port '/api/preview' $tokH $m; if ($r.Status -ne 405) { throw "$m answered $($r.Status)" } }
            $r = Invoke-WsRaw $ws.Port '/api/probe-report' @{ Cookie = "cs_token=$($ws.Token)" } 'POST' '' '{}'; if ($r.Status -eq 200) { throw 'the probe report was taken without -TestHooks' }
        }
        Check 'a path that leaves its root is refused, raw or encoded, in /static, /static/fonts and /media; files outside the allow-list (and the demo page and test files without -TestHooks) are not served' {
            $paths = @('/static/../Serve-ClipStudio.ps1', '/static/%2e%2e/Serve-ClipStudio.ps1', '/static/..%2fCommon.ps1', '/static/fonts/../../Common.ps1', '/static/fonts/..%2f..%2fCommon.ps1',
                '/static/fonts/OFL.txt', '/static/index.html', '/static/test/probe.js', '/static/pages/demo/page.js', '/static/pages/preview/../../../Serve-Core.ps1', '/static/%5c..%5cCommon.ps1', '/static/C:/Windows/win.ini', '/static//etc/passwd',
                '/media/clip?path=..%2f..%2fWindows%2fwin.ini', '/media/clip?path=..%2fclip-studio-mac-ui%2fCommon.ps1', ('/media/clip?path=' + [Uri]::EscapeDataString((Join-Path $wsRecs '2026-10-17 22-19-16.mkv'))),
                ('/media/clip?path=' + [Uri]::EscapeDataString('Highlights/2026-10-17 22-19-16/clips.json')), ('/media/clip?path=' + [Uri]::EscapeDataString('Highlights/2026-10-17 22-19-16/2026-10-17 22-19-16 highlight 05 at 0-09-32.mp4')),
                ('/media/clip?path=' + [Uri]::EscapeDataString('Highlights/2026-10-17 22-19-16/Formatted/../clips.json')), '/media/still?path=..%2f..%2fCommon.ps1', '/Common.ps1', '/settings.json', '/Routes/preview.ps1', '/static/../Routes/test.ps1',
                '/static/img/..%2f..%2fCommon.ps1', '/static/img/../../Common.ps1', '/static/img/x.png', '/static/img/x.css', '/static/pages/x.jpg', '/static/img/', '/static/img')
            foreach ($p in $paths) { $r = Invoke-WsRaw $ws.Port $p $tokH; if ($r.Status -eq 200 -or $r.Status -eq 206) { throw "$p was served ($($r.Status))" } }
            foreach ($p in '/static/app.js', '/static/ui/ui.js', '/static/ui/ui.css', '/static/pages/preview/page.js', '/static/pages/preview/page.css') { $r = Invoke-WsRaw $ws.Port $p $tokH; if ($r.Status -ne 200) { throw "$p answered $($r.Status)" } }
            $r = Invoke-WsRaw $ws.Port '/static/fonts/BarlowCondensed-Bold.ttf' $tokH; if ($r.Status -ne 200 -or ($r.Headers['content-type'] -join '') -ne 'font/ttf') { throw "a font answered $($r.Status)" }
        }
        Check 'E1: a .jpg in Web\img is served (/static/img/<name>.jpg: 200, image/jpeg, the exact bytes); a .png beside it, the same name under /static/IMG/ and under /static/pages/, and a raw .. out of img are not' {
            # No picture is in the repo yet and the server's Web root is its own folder, so this writes one made-up file (and a .png sibling) into Web\img and removes only what it made.
            $imgDir = Join-Path (Join-Path $root 'Web') 'img'; $madeDir = -not (Test-Path -LiteralPath $imgDir); $made = @()
            try {
                if ($madeDir) { [void](New-Item -ItemType Directory -Force $imgDir) }
                $nm = 'test-' + [Guid]::NewGuid().ToString('N')
                $jpg = [byte[]](0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x13, 0x37, 0x42, 0xFF, 0xD9)
                $fj = Join-Path $imgDir "$nm.jpg"; $made += $fj; [IO.File]::WriteAllBytes($fj, $jpg)
                $fp = Join-Path $imgDir "$nm.png"; $made += $fp; [IO.File]::WriteAllBytes($fp, $jpg)
                $r = Invoke-WsRaw $ws.Port "/static/img/$nm.jpg" $tokH
                if ($r.Status -ne 200) { throw "/static/img/$nm.jpg answered $($r.Status)" }
                Test-WsSame ($r.Headers['content-type'] -join '') 'image/jpeg' 'Content-Type'
                Test-WsSame $r.Body.Length $jpg.Length 'length'; for ($i = 0; $i -lt $jpg.Length; $i++) { if ($r.Body[$i] -ne $jpg[$i]) { throw "byte $i differs" } }
                if (($r.Headers['x-content-type-options'] -join '') -ne 'nosniff') { throw 'the picture has no nosniff' }
                $r = Invoke-WsRaw $ws.Port "/static/img/$nm.jpg"; if ($r.Status -ne 403) { throw "the picture with no token answered $($r.Status)" }
                if (($r.Headers['cache-control'] -join '') -ne 'no-store') { throw "the picture's 403 carries Cache-Control '$($r.Headers['cache-control'] -join '')'" }
                # E1b (11-30 9:56 pm): only a picture found in Web\img may be kept by the window; its address carries its own ?v= (page.js), which is not part of the file's name
                foreach ($p in "/static/img/$nm.jpg", "/static/img/$nm.jpg?v=1") {
                    $r = Invoke-WsRaw $ws.Port $p $tokH; if ($r.Status -ne 200 -or $r.Body.Length -ne $jpg.Length) { throw "$p answered $($r.Status), $($r.Body.Length) bytes" }
                    Test-WsSame ($r.Headers['cache-control'] -join '|') 'private, max-age=31536000, immutable' "Cache-Control of $p"
                    if (($r.Headers['x-content-type-options'] -join '') -ne 'nosniff' -or ($r.Headers['content-security-policy'] -join '') -notmatch "default-src 'self'") { throw "$p lost nosniff or the policy" }
                }
                foreach ($p in '/static/app.js', '/static/ui/ui.css', '/api/shell', "/static/img/$nm.png", '/static/img/nothing-here.jpg', '/static/img/nothing-here.jpg?v=1') {
                    $r = Invoke-WsRaw $ws.Port $p $tokH; Test-WsSame ($r.Headers['cache-control'] -join '|') 'no-store' "Cache-Control of $p ($($r.Status))"
                }
                foreach ($p in "/static/img/$nm.png", "/static/IMG/$nm.jpg", "/static/pages/$nm.jpg", "/static/$nm.jpg", '/static/img/..%2f..%2fServe-Core.ps1', '/static/img/../../Serve-Core.ps1') { $r = Invoke-WsRaw $ws.Port $p $tokH; if ($r.Status -eq 200 -or $r.Status -eq 206) { throw "$p was served ($($r.Status))" } }
                # The listener tidies a "..", raw or encoded as %2f, before the server sees the path (measured 11-30: /static/img/..%2fapp.js answered 200 as
                # /static/app.js). So a ".." inside /static/ only ever lands on another /static/ path, and is held to that path's own rule: never a picture from elsewhere.
                foreach ($p in '/static/img/../app.js', '/static/img/..%2fapp.js') {
                    $r = Invoke-WsRaw $ws.Port $p $tokH; [void]$wsNotes.Add("$p answered $($r.Status) ($($r.Headers['content-type'] -join ''))")
                    if ($r.Status -eq 200) { $want = [IO.File]::ReadAllBytes((Join-Path (Join-Path $root 'Web') 'app.js')); if ($r.Body.Length -ne $want.Length -or ($r.Headers['content-type'] -join '') -notmatch '^text/javascript') { throw "$p was served as something other than Web\app.js ($($r.Body.Length) bytes)" } }
                }
                foreach ($p in "/static/img/x/..%2f$nm.jpg", "/static/img/x/../$nm.jpg") {      # tidied to /static/img/<name>.jpg: the same picture, nothing else
                    $r = Invoke-WsRaw $ws.Port $p $tokH; [void]$wsNotes.Add("$($p -replace $nm, '<name>') answered $($r.Status)")
                    if ($r.Status -eq 200 -and $r.Body.Length -ne $jpg.Length) { throw "$p was served as $($r.Body.Length) bytes" }
                }
            } finally {
                foreach ($f in $made) { try { [IO.File]::Delete($f) } catch { } }
                if ($madeDir -and (Test-Path -LiteralPath $imgDir) -and -not @(Get-ChildItem -LiteralPath $imgDir -Force).Count) { try { Remove-Item -LiteralPath $imgDir -Force } catch { } }
            }
        }

        # ---------- the shell: the pages that exist, the fold and the last page in settings.json ----------
        Check '/api/shell lists the pages that exist (preview; never the demo without -TestHooks), the counts, the fold and the opening page' {
            $j = (Invoke-WsRaw $ws.Port '/api/shell' $tokH).Text | ConvertFrom-Json
            if (@($j.Pages) -notcontains 'preview') { throw "pages: $(@($j.Pages) -join ',')" }
            if (@($j.Pages) -contains 'demo') { throw 'the demo page is listed without -TestHooks' }
            Test-WsSame $j.Fold 'folded' 'Fold'; Test-WsSame $j.FoldSaved $false 'FoldSaved (a menu nobody set)'; Test-WsSame $j.Opening 'stages' 'Opening (E4: Stages where the rule says Preview and Stages has a recording)'; Test-WsSame $j.LastPage '' 'LastPage'
        }

        # ---------- E4 (SABLE 12-01 5:57 am): the app opens on Stages where the rule said Preview; its holds, each with a test ----------
        # Routes\shell.ps1 tells the pages 'stages' where Get-OpeningPage says 'preview' and Stages has a recording to show (Stages-Model.ps1 Get-StRecordings), else what the
        # rule says; Web\app.js opens 'stages' as it opened 'preview'. In a headless Edge of the test's own (Tests\Web-Cdp.ps1: its own temp profile, no window), on servers of
        # the test's own: the fresh recordings (finished clips and a Stages recording), a copy with no finished clip, an empty folder, and a folder whose only finished clip
        # stands in a recording Stages does not list (no clips.json, moments.json or story.json beside it).
        . (Join-Path $root 'Tests\Web-Cdp.ps1')
        if (-not $script:WebEdgeExe) { Skip 'E4''s holds in a browser (no Microsoft Edge on this machine)' }
        else {
            function Get-E4First($srv, [string]$Extra) {
                $e = Start-WebEdge ($srv.Url + $Extra) -TmpDir $wsTmp
                try {
                    [void](Wait-WebJs $e "document.documentElement.getAttribute('data-ready') === '1'" 60000); Start-Sleep -Milliseconds 800
                    $o = Invoke-WebJsBody $e 'var shown = Array.prototype.filter.call(document.querySelectorAll("section.page"), function (x) { return !x.hidden; }).map(function (x) { return x.id; }); var f = document.getElementById("first-screen"); return { pages: shown.join(","), first: !!(f && !f.hidden), text: (document.getElementById("content") || document.body).innerText.trim().length };'
                    return [pscustomobject]@{ Edge = $e; Pages = [string]$o.pages; First = [bool]$o.first; Text = [int]$o.text }
                } catch { Stop-WebEdge $e; throw }
            }
            function Use-E4Recs([string]$Recs) { $was = $script:wsRecs; $script:wsRecs = $Recs; try { return (Start-WsServer) } finally { $script:wsRecs = $was } }
            $script:e4 = $null
            try {
                Check 'E4: on the fresh recordings (finished clips, a Stages recording) the app opens on Stages; the address (?page=preview) still wins; Preview stays in the strip, one press away' {
                    $script:e4 = Get-E4First $ws '&menu=folded'
                    Test-WsSame $script:e4.Pages 'page-stages' 'the opening page with no page in the address'
                    if ($script:e4.First) { throw 'the first screen is shown over Stages' }
                    $b = Invoke-WebJsBody $script:e4.Edge 'var b = document.querySelector("#strip-rows [data-strip=preview]"), r = b.getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2, shown: r.width > 0 && getComputedStyle(b).visibility === "visible" };'
                    if (-not $b.shown) { throw 'Preview is not in the strip' }
                    foreach ($t in 'mousePressed', 'mouseReleased') { [void](Invoke-WebCdp $script:e4.Edge 'Input.dispatchMouseEvent' @{ type = $t; x = $b.x; y = $b.y; button = 'left'; clickCount = 1 }) }
                    if (-not (Wait-WebJs $script:e4.Edge "!!document.getElementById('page-preview') && !document.getElementById('page-preview').hidden" 20000)) { throw 'one press on Preview in the strip did not open Preview' }
                    Stop-WebEdge $script:e4.Edge; $script:e4 = $null
                    $script:e4 = Get-E4First $ws '&page=preview&menu=folded'; Test-WsSame $script:e4.Pages 'page-preview' 'the address (?page=preview) wins'; Stop-WebEdge $script:e4.Edge; $script:e4 = $null
                    $script:e4 = Get-E4First $ws '&page=home&menu=folded'; Test-WsSame $script:e4.Pages 'page-home' 'the address (?page=home) wins'; Stop-WebEdge $script:e4.Edge; $script:e4 = $null
                    [void]$wsNotes.Add('E4: the fresh recordings open on Stages; ?page=preview and ?page=home win; Preview is one press away in the strip')
                }
            } finally { if ($script:e4) { Stop-WebEdge $script:e4.Edge; $script:e4 = $null } }
            # with no finished clip the first screen is as today (Opening 'home': the first screen, one line): a copy of the fresh recording's notes with no Formatted folder,
            # and an empty recordings folder
            foreach ($case in 'notes, no finished clip', 'no recording') {
                $wx = $null; $ex = $null
                try {
                    $dir = Join-Path $wsTmp ('recs-e4-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)); [void](New-Item -ItemType Directory -Force (Join-Path $dir 'Highlights'))
                    if ($case -eq 'notes, no finished clip') {
                        $src = Get-ChildItem -LiteralPath (Join-Path $wsRecs 'Highlights') -Directory | Where-Object { $_.Name -ne 'Posted' } | Select-Object -First 1
                        $to = Join-Path (Join-Path $dir 'Highlights') $src.Name; [void](New-Item -ItemType Directory -Force $to)
                        Get-ChildItem -LiteralPath $src.FullName -File -Filter '*.json' | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $to }
                    }
                    $wx = Use-E4Recs $dir
                    $jx = (Invoke-WsRaw $wx.Port '/api/shell' @{ 'X-Clip-Token' = $wx.Token }).Text | ConvertFrom-Json
                    $ex = Get-E4First $wx '&menu=folded'
                    Check "E4: with no finished clip ($case) the first screen is as today: Opening home, the first screen shown, no page behind it" {
                        Test-WsSame $jx.Opening 'home' 'Opening'
                        if (-not $ex.First -or $ex.Pages) { throw "the first screen $($ex.First), pages shown '$($ex.Pages)'" }
                    }
                } catch { $script:fail++; Write-Output "  FAIL  E4: with no finished clip ($case): could not be set up  ->  $($_.Exception.Message)" }
                finally { if ($ex) { Stop-WebEdge $ex.Edge }; if ($wx) { Stop-WsServer $wx } }
            }
            # finished clips but no recording Stages can show: the one finished clip in a folder with no notes (so Get-StRecordings lists nothing): the opening falls back to
            # Preview, never an empty page
            $wy = $null; $ey = $null
            try {
                $dir = Join-Path $wsTmp ('recs-e4-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)); $fmt = Join-Path (Join-Path (Join-Path $dir 'Highlights') '2026-10-17 22-19-16') 'Formatted'; [void](New-Item -ItemType Directory -Force $fmt)
                $one = Get-ChildItem -LiteralPath (Join-Path (Join-Path (Join-Path $wsRecs 'Highlights') '2026-10-17 22-19-16') 'Formatted') -File -Filter '*.mp4' | Sort-Object Length | Select-Object -First 1
                Copy-Item -LiteralPath $one.FullName -Destination $fmt
                $wy = Use-E4Recs $dir
                $jy = (Invoke-WsRaw $wy.Port '/api/shell' @{ 'X-Clip-Token' = $wy.Token }).Text | ConvertFrom-Json
                $ey = Get-E4First $wy '&menu=folded'
                Check 'E4: finished clips but no recording Stages can show: the opening falls back to Preview (Opening preview, the Preview page shown, words on it), never an empty page' {
                    Test-WsSame $jy.Opening 'preview' 'Opening'
                    Test-WsSame $ey.Pages 'page-preview' 'the page shown'; if ($ey.First) { throw 'the first screen is shown' }; if ($ey.Text -lt 1) { throw 'the page is empty' }
                    [void]$wsNotes.Add("E4: a finished clip with no Stages recording opens on Preview ($($ey.Text) characters of words on it)")
                }
            } catch { $script:fail++; Write-Output "  FAIL  E4: finished clips but no Stages recording: could not be set up  ->  $($_.Exception.Message)" }
            finally { if ($ey) { Stop-WebEdge $ey.Edge }; if ($wy) { Stop-WsServer $wy } }
        }

        # ---------- writes: every guard ----------
        $sess = Get-WsSession $ws
        Check 'a write that passes every guard does what it says and writes one line to the app''s log: the menu''s fold (Save-MenuFold) and the last page, in settings.json, kept as the app keeps them' {
            [IO.File]::WriteAllText($ws.Settings, '{"skin":"controlroom","highlightCount":8}')
            $j0 = (Invoke-WsRaw $ws.Port '/api/shell' $tokH).Text | ConvertFrom-Json; Test-WsSame $j0.FoldSaved $false 'FoldSaved before the write'
            $r = Invoke-WsPost $ws $sess '/api/shell/fold' '{"state":"open"}'; if ($r.Status -ne 200) { throw "fold answered $($r.Status): $($r.Text)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"brand"}'; if ($r.Status -ne 200) { throw "page answered $($r.Status): $($r.Text)" }
            foreach ($np in 'nosuchpage', 'brandx') { $r = Invoke-WsPost $ws $sess '/api/shell/page' ('{"page":"' + $np + '"}'); if ($r.Status -ne 400 -or $r.Text -ne 'Not a page.') { throw "a page the shell does not have ($np) answered $($r.Status): $($r.Text)" } }      # JOIN 3: only the shell's own pages are saved
            $s = Get-Content $ws.Settings -Raw | ConvertFrom-Json
            Test-WsSame $s.menu 'open' 'menu'; Test-WsSame $s.webPage 'brand' 'webPage'; Test-WsSame $s.skin 'controlroom' 'skin kept'; Test-WsSame $s.highlightCount 8 'highlightCount kept'
            $j = (Invoke-WsRaw $ws.Port '/api/shell' $tokH).Text | ConvertFrom-Json; Test-WsSame $j.Fold 'open' 'Fold read back'; Test-WsSame $j.FoldSaved $true 'FoldSaved read back'; Test-WsSame $j.LastPage 'brand' 'LastPage read back'
            $log = Get-Content $ws.Log -Raw
            if ($log -notmatch '\[web\] shell\.fold : the menu: folded -> open') { throw "the fold is not in the log: $log" }
            if ($log -notmatch '\[web\] shell\.page : the last page') { throw 'the page is not in the log' }
            $r = Invoke-WsPost $ws $sess '/api/shell/fold' '{"state":"sideways"}'; if ($r.Status -ne 400) { throw "a bad fold answered $($r.Status)" }
        }
        Check 'a write without the session cookie (the header token alone), or with a wrong one, is refused (403) and does nothing' {
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Drop @('Cookie') -Change @{ 'X-Clip-Token' = $ws.Token }; if ($r.Status -ne 403) { throw "header token only answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Change @{ Cookie = 'cs_token=' + ('b' * 64) }; if ($r.Status -ne 403) { throw "a wrong cookie answered $($r.Status)" }
            Test-WsSame (Get-Content $ws.Settings -Raw | ConvertFrom-Json).webPage 'brand' 'webPage unchanged'
        }
        Check 'a write with no Origin, another site''s Origin, this host on another port, or Sec-Fetch-Site cross-site is refused (403)' {
            $r = Invoke-WsPost $ws $sess '/api/test/echo' '{}' -Drop @('Origin'); if ($r.Status -ne 403) { throw "no Origin answered $($r.Status)" }
            foreach ($o in 'http://evil.example', "http://127.0.0.1:$($ws.Port + 1)", "https://127.0.0.1:$($ws.Port)", 'null') { $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Change @{ Origin = $o }; if ($r.Status -ne 403) { throw "Origin $o answered $($r.Status)" } }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Change @{ 'Sec-Fetch-Site' = 'cross-site' }; if ($r.Status -ne 403) { throw "cross-site answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Change @{ Origin = "http://localhost:$($ws.Port)" }; if ($r.Status -ne 200) { throw "localhost on this port answered $($r.Status)" }
        }
        Check 'a write with no anti-forgery token, a made-up one, or the session token in its place is refused (403); every page load''s token works' {
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "no form token answered $($r.Status)" }
            foreach ($f in ('c' * 64), $ws.Token, '') { $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Change @{ 'X-Clip-Form' = $f }; if ($r.Status -ne 403) { throw "form token '$f' answered $($r.Status)" } }
            $s2 = Get-WsSession $ws; $r = Invoke-WsPost $ws $s2 '/api/shell/page' '{"page":"home"}'; if ($r.Status -ne 200) { throw "a second load's token answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"home"}'; if ($r.Status -ne 200) { throw "the first load's token stopped working ($($r.Status))" }
        }
        Check 'only an action a route file registered can be posted: a GET route, an unknown action and a path outside /api are refused (404)' {
            foreach ($p in '/api/preview', '/api/shell/run', '/api/nobody/save', '/', '/static/app.js', '/media/clip') { $r = Invoke-WsPost $ws $sess $p '{}'; if ($r.Status -ne 404) { throw "$p answered $($r.Status)" } }
        }
        Check 'a write must be JSON (415 otherwise), state its length (411 for a chunked body), be no longer than its action allows (413), and parse (400)' {
            $r = Invoke-WsPost $ws $sess '/api/shell/page' 'page=post' -Change @{ 'Content-Type' = 'application/x-www-form-urlencoded' }; if ($r.Status -ne 415) { throw "a form body answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Change @{ 'Content-Type' = 'text/plain' }; if ($r.Status -ne 415) { throw "text/plain answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":"post"}' -Chunked; if ($r.Status -ne 411) { throw "a chunked body answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' ('{"page":"' + ('x' * 400) + '"}'); if ($r.Status -ne 413) { throw "a body over the action's 256 bytes answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/shell/page' '{"page":'; if ($r.Status -ne 400) { throw "broken JSON answered $($r.Status)" }
            Test-WsSame (Get-Content $ws.Settings -Raw | ConvertFrom-Json).webPage 'home' 'webPage unchanged by the refused writes'
        }
        Check 'a refused write is written to the app''s log with its reason' {
            $log = Get-Content $ws.Log -Raw
            foreach ($w in 'POST /api/shell/page refused \(403\)', 'POST /api/shell/page refused \(415\)', 'POST /api/shell/page refused \(413\)', 'POST /api/shell/page refused \(400\)') { if ($log -notmatch $w) { throw "not in the log: $w" } }
        }
        Check 'a write with a foreign Host is refused before anything else (421), even with every other guard right' {
            $h = @{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
            $r = Invoke-WsRaw $ws.Port '/api/shell/page' $h 'POST' "evil.example:$($ws.Port)" '{"page":"post"}'; if ($r.Status -eq 200) { throw 'a foreign Host was let write' }
        }

        # ---------- the data: field by field against Preview-Model.ps1 ----------
        $wsWasRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $wsRecs
        try {
            if (-not (Get-Command Get-PreviewModel -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Preview-Model.ps1') }
            $wsSeenWas = $script:SeenFile; $script:SeenFile = Join-Path $wsTmp 'seen-reference.json'; [IO.File]::WriteAllText($script:SeenFile, '{}')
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
                Check "/api/preview?clip=$k equals Get-PreviewModel field by field, and its song name is the record's: $($row.File.Name)" {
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
                    $e = Get-ClipEntry (Join-Path (Split-Path $row.File.DirectoryName -Parent) 'clips.json') $m.Base
                    $want = ''; if ($e -and $e.PSObject.Properties['moment'] -and $e.moment -and $e.moment.PSObject.Properties['song'] -and $e.moment.song.title) { $want = ([string]$e.moment.song.title).Trim() } elseif ($e -and $e.PSObject.Properties['song'] -and $e.song -and $e.song.title) { $want = ([string]$e.song.title).Trim() }
                    Test-WsSame $j.SongTitle $want 'SongTitle'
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
                Check 'playing a clip marks it heard (POST /api/preview/heard, Set-ClipSeen into the server''s seen-clips.json); a path that is not a finished clip is refused (404)' {
                    $r = Invoke-WsPost $ws $sess '/api/preview/heard' (ConvertTo-Json -Compress @{ path = $wsRel }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
                    $map = Get-Content $ws.Seen -Raw | ConvertFrom-Json; if (-not $map.PSObject.Properties[$wsClip.FullName.ToLower()]) { throw 'the clip is not in the seen file' }
                    $j = (Invoke-WsRaw $ws.Port '/api/preview' $tokH).Text | ConvertFrom-Json; Test-WsSame $j.Unseen ($wsRows.Count - 1) 'Unseen after'
                    if ((Get-Content $ws.Log -Raw) -notmatch [regex]::Escape("preview.heard : marked heard: $($wsClip.Name)")) { throw 'not in the log' }
                    foreach ($bad in 'Highlights/2026-10-17 22-19-16/clips.json', '../Common.ps1', '') { $r = Invoke-WsPost $ws $sess '/api/preview/heard' (ConvertTo-Json -Compress @{ path = $bad }); if ($r.Status -ne 404) { throw "'$bad' answered $($r.Status)" } }
                }

                # ---------- more than one request at a time ----------
                Check 'a video being read does not hold up a status poll: with a clip''s answer held open (the reader not reading), five polls of /api/shell each answer in under 2 s' {
                    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveBufferSize = 1024; $c.Connect([Net.IPAddress]::Loopback, $ws.Port)
                    try {
                        $st = $c.GetStream(); $q = [Text.Encoding]::ASCII.GetBytes("GET /media/clip$wsQ HTTP/1.1`r`nHost: 127.0.0.1:$($ws.Port)`r`nX-Clip-Token: $($ws.Token)`r`nRange: bytes=0-`r`nConnection: close`r`n`r`n"); $st.Write($q, 0, $q.Length)
                        $b1 = New-Object byte[] 1024; [void]$st.Read($b1, 0, 1024)      # the answer has begun; the rest is not read
                        Start-Sleep -Milliseconds 300
                        $times = @(); foreach ($i in 1..5) { $sw = [Diagnostics.Stopwatch]::StartNew(); $r = Invoke-WsRaw $ws.Port '/api/shell' $tokH -TimeoutMs 20000; $sw.Stop(); if ($r.Status -ne 200) { throw "a poll answered $($r.Status)" }; $times += $sw.ElapsedMilliseconds }
                        [void]$wsNotes.Add("polls while a clip's answer was held open (PowerShell $($PSVersionTable.PSVersion)): $($times -join ', ') ms")
                        if (($times | Measure-Object -Maximum).Maximum -ge 2000) { throw "polls took $($times -join ', ') ms" }
                    } finally { $c.Close() }
                }
                Check 'two slow requests run side by side: a 3 s request and polls at the same time; the polls answer in under 1 s, the slow one in about 3 s' {
                    $wt = Start-WsServer @('-TestHooks')
                    try {
                        $slow = [PowerShell]::Create(); [void]$slow.AddScript("param(`$p, `$t) `$c = New-Object Net.Sockets.TcpClient; `$c.Connect([Net.IPAddress]::Loopback, `$p); `$s = `$c.GetStream(); `$q = [Text.Encoding]::ASCII.GetBytes(""GET /api/test/slow?ms=3000 HTTP/1.1``r``nHost: 127.0.0.1:`$p``r``nX-Clip-Token: `$t``r``nConnection: close``r``n``r``n""); `$sw = [Diagnostics.Stopwatch]::StartNew(); `$s.Write(`$q, 0, `$q.Length); `$b = New-Object byte[] 4096; while (`$s.Read(`$b, 0, 4096) -gt 0) { }; `$c.Close(); `$sw.ElapsedMilliseconds").AddArgument($wt.Port).AddArgument($wt.Token)
                        $h = $slow.BeginInvoke(); Start-Sleep -Milliseconds 400
                        $times = @(); foreach ($i in 1..4) { $sw = [Diagnostics.Stopwatch]::StartNew(); [void](Invoke-WsRaw $wt.Port '/api/jobs' @{ 'X-Clip-Token' = $wt.Token }); $sw.Stop(); $times += $sw.ElapsedMilliseconds }
                        $slowMs = $slow.EndInvoke($h)[0]; $slow.Dispose()
                        [void]$wsNotes.Add("polls during a 3 s request, 6 workers (PowerShell $($PSVersionTable.PSVersion)): $($times -join ', ') ms; the slow request $slowMs ms")
                        if (($times | Measure-Object -Maximum).Maximum -ge 1000) { throw "polls took $($times -join ', ') ms" }
                        if ($slowMs -lt 2900) { throw "the slow request took only $slowMs ms" }
                    } finally { Stop-WsServer $wt }
                    $w1 = Start-WsServer @('-TestHooks', '-Workers', '1')
                    try {      # the same with one worker (as the proof served): the poll waits for the slow request, which shows the test above can fail
                        $slow = [PowerShell]::Create(); [void]$slow.AddScript("param(`$p, `$t) `$c = New-Object Net.Sockets.TcpClient; `$c.Connect([Net.IPAddress]::Loopback, `$p); `$s = `$c.GetStream(); `$q = [Text.Encoding]::ASCII.GetBytes(""GET /api/test/slow?ms=3000 HTTP/1.1``r``nHost: 127.0.0.1:`$p``r``nX-Clip-Token: `$t``r``nConnection: close``r``n``r``n""); `$s.Write(`$q, 0, `$q.Length); `$b = New-Object byte[] 4096; while (`$s.Read(`$b, 0, 4096) -gt 0) { }; `$c.Close()").AddArgument($w1.Port).AddArgument($w1.Token)
                        $h = $slow.BeginInvoke(); Start-Sleep -Milliseconds 400
                        $sw = [Diagnostics.Stopwatch]::StartNew(); [void](Invoke-WsRaw $w1.Port '/api/jobs' @{ 'X-Clip-Token' = $w1.Token }); $sw.Stop()
                        [void]$slow.EndInvoke($h); $slow.Dispose()
                        [void]$wsNotes.Add("the same poll with -Workers 1: $($sw.ElapsedMilliseconds) ms")
                        $c = New-Object Net.Sockets.TcpClient; $c.ReceiveBufferSize = 1024; $c.Connect([Net.IPAddress]::Loopback, $w1.Port)      # and a clip held open with one worker (measured, not asserted: http.sys may buffer it)
                        try {
                            $st = $c.GetStream(); $q = [Text.Encoding]::ASCII.GetBytes("GET /media/clip$wsQ HTTP/1.1`r`nHost: 127.0.0.1:$($w1.Port)`r`nX-Clip-Token: $($w1.Token)`r`nRange: bytes=0-`r`nConnection: close`r`n`r`n"); $st.Write($q, 0, $q.Length)
                            $b1 = New-Object byte[] 1024; [void]$st.Read($b1, 0, 1024); Start-Sleep -Milliseconds 300
                            $sw = [Diagnostics.Stopwatch]::StartNew(); $ok = $true; try { [void](Invoke-WsRaw $w1.Port '/api/jobs' @{ 'X-Clip-Token' = $w1.Token } -TimeoutMs 8000) } catch { $ok = $false }; $sw.Stop()
                            [void]$wsNotes.Add("with -Workers 1, a poll while a clip's answer is held open: $(if ($ok) { "$($sw.ElapsedMilliseconds) ms" } else { "no answer in $($sw.ElapsedMilliseconds) ms" })")
                        } finally { $c.Close() }
                        if ($sw.ElapsedMilliseconds -lt 2000) { throw "with one worker the poll still took only $($sw.ElapsedMilliseconds) ms: the test does not show what it claims" }
                    } finally { Stop-WsServer $w1 }
                }
            }
        } finally { $env:CLIPSTUDIO_RECORDINGS = $wsWasRecs; $script:SeenFile = $wsSeenWas }
    } finally { Stop-WsServer $ws }

    # ---------- long jobs: start, status, cancel ----------
    $wj = $null
    try {
        $wsUp = Join-Path $wsTmp 'uploads'
        $wj = Start-WsServer @('-TestHooks', '-Seam', "UploadDir=$wsUp")
        $sj = Get-WsSession $wj; $tj = @{ 'X-Clip-Token' = $wj.Token }
        Check 'a long job is started by a guarded POST, watched by GET /api/jobs/status, and stopped by POST /api/jobs/cancel; its process really ends; it is logged' {
            $r = Invoke-WsPost $wj $sj '/api/test/sleep' '{"seconds":30,"key":"a"}'; if ($r.Status -ne 200) { throw "start answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId; if (-not $id) { throw 'no JobId' }
            $v = (Invoke-WsRaw $wj.Port "/api/jobs/status?id=$id" $tj).Text | ConvertFrom-Json
            Test-WsSame $v.State 'running' 'State'; if ($v.Progress -notmatch '^running for') { throw "Progress '$($v.Progress)'" }
            $r = Invoke-WsPost $wj $sj '/api/test/sleep' '{"seconds":30,"key":"a"}'; if ($r.Status -ne 409) { throw "a second job with the same key answered $($r.Status)" }
            $jobs = (Invoke-WsRaw $wj.Port '/api/jobs' $tj).Text | ConvertFrom-Json; if (@($jobs).Count -ne 1) { throw "/api/jobs lists $(@($jobs).Count)" }
            $r = Invoke-WsPost $wj $sj '/api/jobs/cancel' (ConvertTo-Json -Compress @{ id = $id }); if ($r.Status -ne 200) { throw "cancel answered $($r.Status): $($r.Text)" }
            $v = (Invoke-WsRaw $wj.Port "/api/jobs/status?id=$id" $tj).Text | ConvertFrom-Json; Test-WsSame $v.State 'cancelled' 'State after cancel'
            if (-not $v.Pid) { throw 'no process id' }; if (Get-Process -Id $v.Pid -ErrorAction SilentlyContinue) { throw "its process $($v.Pid) is still running" }
            $log = Get-Content $wj.Log -Raw; if ($log -notmatch 'test\.sleep : started job test\.sleep' -or $log -notmatch 'jobs\.cancel : cancelled job test\.sleep') { throw 'start and cancel are not in the log' }
            $r = Invoke-WsPost $wj $sj '/api/test/sleep' '{"seconds":30,"key":"a"}'; if ($r.Status -ne 200) { throw "after the cancel the same key answered $($r.Status)" }
            $id2 = ($r.Text | ConvertFrom-Json).data.JobId; [void](Invoke-WsPost $wj $sj '/api/jobs/cancel' (ConvertTo-Json -Compress @{ id = $id2 }))
        }
        Check 'a job that ends well is done with its result file read back; one that ends badly is failed with its exit code; an unknown job is 404; a job cannot be started or cancelled without the guards' {
            $id = ((Invoke-WsPost $wj $sj '/api/test/sleep' '{"seconds":0.3}').Text | ConvertFrom-Json).data.JobId
            $id3 = ((Invoke-WsPost $wj $sj '/api/test/sleep' '{"seconds":0.3,"exit":3}').Text | ConvertFrom-Json).data.JobId
            $until = (Get-Date).AddSeconds(30); do { Start-Sleep -Milliseconds 300; $v = (Invoke-WsRaw $wj.Port "/api/jobs/status?id=$id" $tj).Text | ConvertFrom-Json; $v3 = (Invoke-WsRaw $wj.Port "/api/jobs/status?id=$id3" $tj).Text | ConvertFrom-Json } while (($v.State -eq 'running' -or $v3.State -eq 'running') -and (Get-Date) -lt $until)
            Test-WsSame $v.State 'done' 'State'; Test-WsSame $v.ExitCode 0 'ExitCode'; if (-not $v.Result -or $v.Result.ok -ne $true) { throw 'the result file was not read back' }
            Test-WsSame $v3.State 'failed' 'State of the failing job'; Test-WsSame $v3.ExitCode 3 'its ExitCode'
            $r = Invoke-WsRaw $wj.Port '/api/jobs/status?id=nothing' $tj; if ($r.Status -ne 404) { throw "an unknown job answered $($r.Status)" }
            $r = Invoke-WsPost $wj $sj '/api/test/sleep' '{"seconds":30}' -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "a start without the form token answered $($r.Status)" }
            $r = Invoke-WsPost $wj $sj '/api/jobs/cancel' (ConvertTo-Json -Compress @{ id = $id }) -Drop @('Origin'); if ($r.Status -ne 403) { throw "a cancel without Origin answered $($r.Status)" }
        }
        Check 'a job''s end step (Register-ClipJob -OnEnd) runs once when the job ends, is logged, and a child is given the server''s own settings file (CLIPSTUDIO_SETTINGS_FILE)' {
            $before = ([regex]::Matches((Get-Content $wj.Log -Raw), 'test\.sleep ended \(done\): wrote ')).Count
            $id = ((Invoke-WsPost $wj $sj '/api/test/sleep' '{"seconds":0.3}').Text | ConvertFrom-Json).data.JobId
            $until = (Get-Date).AddSeconds(30); do { Start-Sleep -Milliseconds 300; $v = (Invoke-WsRaw $wj.Port "/api/jobs/status?id=$id" $tj).Text | ConvertFrom-Json } while ($v.State -eq 'running' -and (Get-Date) -lt $until)
            Test-WsSame $v.State 'done' 'State'
            Test-WsSame $v.Result.settings $wj.Settings 'the settings file the child was given'
            Test-WsSame $v.Result.standinFor '' 'no stand-in without the seam'
            foreach ($i in 1..3) { [void](Invoke-WsRaw $wj.Port "/api/jobs/status?id=$id" $tj); [void](Invoke-WsRaw $wj.Port '/api/shell' $tj) }
            $log = Get-Content $wj.Log -Raw
            $n = ([regex]::Matches($log, 'test\.sleep ended \(done\): wrote ')).Count - $before; if ($n -ne 1) { throw "the end step ran $n times" }
            $f = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'clipstudio-web-testjob-*.json.ended' | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
            if (-not $f.Count -or ([IO.File]::ReadAllText($f[0].FullName)) -notmatch '^done slept 0\.3 s') { throw 'the end step did not write its file' }
        }
        Check 'a guarded upload (Register-ClipUpload) stores the bytes under its folder by a clean new name, reads the kind from the bytes (not the name), and refuses a wrong kind (415), a body over its cap (413), JSON (415), an empty body (400) and a missing form token (403), leaving no file' {
            $png = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A) + (New-Object byte[] 64)
            function Send-WsUp([byte[]]$Bytes, [string]$Name, [hashtable]$More = @{}, [string[]]$Drop = @()) {
                $h = @{ Cookie = $sj.Cookie; Origin = $sj.Origin; 'X-Clip-Form' = $sj.Form; 'Content-Type' = 'application/octet-stream'; 'X-Clip-Name' = [Uri]::EscapeDataString($Name) }
                foreach ($k in $More.Keys) { $h[$k] = $More[$k] }; foreach ($k in $Drop) { $h.Remove($k) }
                $c = New-Object Net.Sockets.TcpClient; $c.Connect([Net.IPAddress]::Loopback, $wj.Port)
                try {
                    $st = $c.GetStream(); $lines = @("POST /api/test/upload HTTP/1.1", "Host: 127.0.0.1:$($wj.Port)", 'Connection: close', "Content-Length: $($Bytes.Length)"); foreach ($k in $h.Keys) { $lines += "${k}: $($h[$k])" }
                    $q = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $st.Write($q, 0, $q.Length); if ($Bytes.Length) { $st.Write($Bytes, 0, $Bytes.Length) }
                    $sr = New-Object IO.StreamReader($st); $t = $sr.ReadToEnd()
                } finally { $c.Close() }
                return [pscustomobject]@{ Status = [int](($t -split ' ')[1]); Text = ($t -split "`r`n`r`n", 2)[1] }
            }
            $dir = Join-Path $wsUp 'uploads-test'
            $r = Send-WsUp $png '..\..\evil name?.txt'; if ($r.Status -ne 200) { throw "a png answered $($r.Status): $($r.Text)" }
            $d = ($r.Text | ConvertFrom-Json).data; Test-WsSame $d.Kind 'png' 'Kind'; Test-WsSame $d.Name 'evil name.png' 'stored name'
            if (-not [IO.File]::Exists((Join-Path $dir 'evil name.png'))) { throw 'the file is not in the upload folder' }
            $r = Send-WsUp $png 'evil name.png'; Test-WsSame (($r.Text | ConvertFrom-Json).data.Name) 'evil name (2).png' 'a second file of the same name'
            $r = Send-WsUp ([Text.Encoding]::ASCII.GetBytes('<script>alert(1)</script> not a picture at all')) 'fake.png'; if ($r.Status -ne 415) { throw "text named .png answered $($r.Status)" }
            $r = Send-WsUp ([byte[]](0x47, 0x49, 0x46, 0x38, 0x39, 0x61) + (New-Object byte[] 20)) 'a.gif'; if ($r.Status -ne 415) { throw "a gif (not on this action's list) answered $($r.Status)" }
            $r = Send-WsUp ($png + (New-Object byte[] 70000)) 'big.png'; if ($r.Status -ne 413) { throw "a body over the cap answered $($r.Status)" }
            $r = Send-WsUp (New-Object byte[] 0) 'empty.png'; if ($r.Status -ne 400) { throw "an empty body answered $($r.Status)" }
            $r = Send-WsUp $png 'x.png' -More @{ 'Content-Type' = 'application/json' }; if ($r.Status -ne 415) { throw "a JSON content type answered $($r.Status)" }
            $r = Send-WsUp $png 'x.png' -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "no form token answered $($r.Status)" }
            $r = Send-WsUp $png 'refuse.png'; if ($r.Status -ne 400) { throw "the handler's refusal answered $($r.Status)" }
            $names = @(Get-ChildItem -LiteralPath $dir -File | ForEach-Object { $_.Name } | Sort-Object); if (($names -join '|') -ne 'evil name (2).png|evil name.png') { throw "the folder holds: $($names -join '|')" }
            if ((Get-Content $wj.Log -Raw) -notmatch 'test\.upload : stored evil name\.png \(png, 72 bytes\)') { throw 'the upload is not in the log' }
        }
        Check 'the shell''s loader takes ?probe=<page> (Web\test\<page>-probe.js, only when it exists, only with -TestHooks); the server''s content types include webp, bmp and the sound kinds' {
            $files = @(Get-ChildItem -LiteralPath (Join-Path $root 'Web\test') -Filter '*-probe.js' -File)
            foreach ($f in $files) { $pg = $f.Name -replace '-probe\.js$', ''; $b = Invoke-WsRaw $wj.Port ('/?t=' + $wj.Token + '&probe=' + $pg); if ($b.Text -notmatch [regex]::Escape("/static/test/$($f.Name)")) { throw "?probe=$pg does not load $($f.Name)" } }
            $b = Invoke-WsRaw $wj.Port ('/?t=' + $wj.Token + '&probe=nosuchpage'); if ($b.Text -match 'probe\.js') { throw 'a probe that does not exist was put on the page' }
            $b = Invoke-WsRaw $wj.Port ('/?t=' + $wj.Token + '&probe=..%2fapp'); if ($b.Text -match '<script src="/static/test/') { throw 'a bad probe name was taken' }
            $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Serve-Core.ps1'), [ref]$null, [ref]$null)
            $fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-ContentType' }, $true); . ([scriptblock]::Create($fn.Extent.Text))
            foreach ($pair in @(@('a.webp', 'image/webp'), @('a.bmp', 'image/bmp'), @('a.gif', 'image/gif'), @('a.wav', 'audio/wav'), @('a.mp3', 'audio/mpeg'), @('a.m4a', 'audio/mp4'), @('a.png', 'image/png'), @('a.exe', 'application/octet-stream'))) { Test-WsSame (Get-ContentType $pair[0]) $pair[1] $pair[0] }
        }
        Check 'with -TestHooks the probe is put on the page only when asked for (?probe=1), and the demo page is listed and served' {
            $a = Invoke-WsRaw $wj.Port ('/?t=' + $wj.Token); $b = Invoke-WsRaw $wj.Port ('/?t=' + $wj.Token + '&probe=1')
            if ($a.Text -match 'probe\.js') { throw 'the probe is on the plain page' }
            if ($b.Text -notmatch '/static/test/probe\.js') { throw 'the probe is not on the asked-for page' }
            $j = (Invoke-WsRaw $wj.Port '/api/shell' $tj).Text | ConvertFrom-Json; if (@($j.Pages) -notcontains 'demo') { throw 'the demo page is not listed' }
            if ((Invoke-WsRaw $wj.Port '/static/pages/demo/page.js' $tj).Status -ne 200) { throw 'the demo page is not served' }
        }
    } finally { Stop-WsServer $wj }

    # ---------- one running copy; a clean stop ----------
    Check 'a second start of the same instance prints the first one''s address and ends at once; the first keeps running' {
        $name = 'test-one-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
        $a = Start-WsServer -Instance $name
        try {
            $sw = [Diagnostics.Stopwatch]::StartNew(); $b = Start-WsServer -Instance $name
            if (-not $b.Running) { Stop-WsServer $b; throw 'a second server started' }
            Test-WsSame $b.Running $a.Url 'the address it printed'
            if (-not $b.Process.WaitForExit(15000)) { throw 'the second start did not end' }; $sw.Stop()
            [void]$wsNotes.Add("a second start of a running instance ended in $($sw.ElapsedMilliseconds) ms (printing RUNNING and the first one's address)")
            if ($a.Process.HasExited) { throw 'the first one stopped' }
            if ((Invoke-WsRaw $a.Port '/api/shell' @{ 'X-Clip-Token' = $a.Token }).Status -ne 200) { throw 'the first one no longer answers' }
        } finally { Stop-WsServer $a }
    }
    Check 'POST /api/shell/quit stops the server cleanly: it answers, ends within 15 s, removes its instance files, and the same instance then starts again' {
        $name = 'test-quit-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
        $a = Start-WsServer -Instance $name
        try {
            $info = Join-Path ([IO.Path]::GetTempPath()) "clipstudio-web-$name.json"; if (-not (Test-Path $info)) { throw 'no instance file while running' }
            $r = Invoke-WsPost $a (Get-WsSession $a) '/api/shell/quit' '{}'; if ($r.Status -ne 200) { throw "quit answered $($r.Status)" }
            if (-not $a.Process.WaitForExit(15000)) { throw 'still running 15 s after quit' }
            if (Test-Path $info) { throw 'the instance file is left behind' }
            if ((Get-Content $a.Log -Raw) -notmatch 'stopped') { throw 'the stop is not in the log' }
            $b = Start-WsServer -Instance $name; try { if ($b.Running -or -not $b.Port) { throw 'the same instance did not start again' } } finally { Stop-WsServer $b }
        } finally { Stop-WsServer $a }
    }
    Check 'the test seams are one switch (-Seam Name=Value), refused without -TestHooks and for a name not on the list; a StandIn seam runs the stand-in in the script''s place and tells it which' {
        $ok = $false; try { $x = Start-WsServer @('-Seam', 'UploadDir=nowhere'); Stop-WsServer $x } catch { $ok = $_.Exception.Message -match 'needs -TestHooks' }; if (-not $ok) { throw 'a seam was taken without -TestHooks' }
        $ok = $false; try { $x = Start-WsServer @('-TestHooks', '-Seam', 'Evil=1'); Stop-WsServer $x } catch { $ok = $_.Exception.Message -match 'is not a seam' }; if (-not $ok) { throw 'a seam not on the list was taken' }
        $wsi = Start-WsServer @('-TestHooks', '-Seam', 'StandIn=Tests/Web-Test-Job.ps1>Tests/Web-Test-Job.ps1')
        try {
            $si = Get-WsSession $wsi; $id = ((Invoke-WsPost $wsi $si '/api/test/sleep' '{"seconds":0.2}').Text | ConvertFrom-Json).data.JobId
            $until = (Get-Date).AddSeconds(30); do { Start-Sleep -Milliseconds 300; $v = (Invoke-WsRaw $wsi.Port "/api/jobs/status?id=$id" @{ 'X-Clip-Token' = $wsi.Token }).Text | ConvertFrom-Json } while ($v.State -eq 'running' -and (Get-Date) -lt $until)
            Test-WsSame $v.Result.standinFor 'Tests/Web-Test-Job.ps1' 'the stand-in was told what it stands in for'
            if ((Get-Content $wsi.Log -Raw) -notmatch 'test seams: StandIn:tests/web-test-job\.ps1') { throw 'the start line does not name the seams' }
        } finally { Stop-WsServer $wsi }
    }
    Check 'with -Once 3 the server answers three requests and stops' {
        $w3 = Start-WsServer @('-Once', '3')
        try {
            foreach ($i in 1..3) { [void](Invoke-WsRaw $w3.Port '/nothing' @{ 'X-Clip-Token' = $w3.Token }) }
            if (-not $w3.Process.WaitForExit(15000)) { throw 'still running 15 s after its third request' }
        } finally { Stop-WsServer $w3 }
    }
}
Check 'a file the server streams can be replaced while it is open (Serve-Core.ps1 Send-File shares ReadWrite and Delete): Make again, Undo and +15 s put a new clip in place while the page plays the old one' {
    $sf = [IO.File]::ReadAllText((Join-Path $root 'Serve-Core.ps1'))
    if ($sf -notmatch "function Send-File[\s\S]{0,200}\[IO\.FileShare\]'ReadWrite, Delete'") { throw 'Send-File does not open the file with ReadWrite and Delete sharing' }
    $wsRep = Join-Path $wsTmp ('replace-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $wsRep)
    $old = Join-Path $wsRep 'clip.mp4'; $new = Join-Path $wsRep 'clip.new.mp4'
    [IO.File]::WriteAllText($old, 'old'); [IO.File]::WriteAllText($new, 'new')
    $held = [IO.File]::Open($old, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    try { Move-Item -LiteralPath $new -Destination $old -Force } finally { $held.Dispose() }
    Equal ([IO.File]::ReadAllText($old)) 'new' }
foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
