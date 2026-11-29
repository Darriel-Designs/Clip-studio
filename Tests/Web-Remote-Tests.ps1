# The remote viewer (M8, 11-29): Serve-ClipStudio.ps1 -Lan, Serve-Core.ps1 and Remote-View.ps1, run for real ON THIS PC ONLY. Every server here listens on 127.0.0.1;
# none binds 0.0.0.0 or a network address, nothing runs netsh, touches the firewall or makes a URL reservation. "Another device" is made without a network: the test seam
# -TestHooks -Seam RemoteFrom=127.0.0.2 marks a connection from 127.0.0.2 as remote, and the requests below are sent from a socket bound to 127.0.0.2. The pass code is
# kept in a STAND-IN key store (Platform.ps1's test mode: CLIP_PLATFORM_TEST=1 with CLIP_KEYCHAIN_EXE naming a stand-in this file writes into its own temp folder), set
# in each server child's environment only; this process's environment, the real user environment and any real keychain are never written (asserted).
# Files, deletes and shows go to the file-ops stand-in (-Seam FileOpsStub). The recordings are a temp copy of one finished clip of the fresh test recordings.
# Run by Tests\Run-Tests.ps1 (dot-sourced: its Check, Skip and $root), or alone:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Remote-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wrAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wrAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The remote viewer, -Lan (PowerShell $($PSVersionTable.PSVersion)):"
if (-not (Get-Command Get-ClipHostProcess -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Platform.ps1') }

$wrSrc = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wrServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wrTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-remote-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $wrTmp)
$wrFrom = '127.0.0.2'                      # "another device": the seam's loopback address
$wrLanName = 'clip-pc.test'                # a made-up network name for this PC (never resolved, never bound: only the Host and Origin checks see it)
$wrSaw = New-Object Collections.ArrayList  # every answer of the run (headers and body), searched for the pass code at the end
$wrCodeName = 'CLIPSTUDIO_REMOTE_CODE'
$wrNotes = New-Object Collections.ArrayList      # measured, printed at the end

# One HTTP request over a bare socket, from 127.0.0.1 or (-From) another loopback address. Returns Status, Headers (lower-case name -> values), Body, Text.
function Invoke-WrRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [string]$From = '', [int]$TimeoutMs = 60000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
    if ($From) { $c.Client.Bind((New-Object Net.IPEndPoint ([Net.IPAddress]::Parse($From)), 0)) }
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
    $headText = [Text.Encoding]::ASCII.GetString($all, 0, $sep); $head = $headText -split "`r`n"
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
    $text = [Text.Encoding]::UTF8.GetString($body)
    $cookie = $(if ($hd.ContainsKey('set-cookie')) { $hd['set-cookie'] -join ' | ' } else { '' })
    [void]$wrSaw.Add([pscustomobject]@{ Path = $Path; Head = ($head | Where-Object { $_ -notmatch '^(?i)set-cookie:' }) -join "`n"; Cookie = $cookie; Text = $(if ($body.Length -le 2MB) { [Text.Encoding]::ASCII.GetString($body) } else { '' }) })
    return [pscustomobject]@{ Status = $status; Headers = $hd; Body = $body; Text = $text }
}
function Get-WrFreePort { $t = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $t.Start(); try { return ([Net.IPEndPoint]$t.LocalEndpoint).Port } finally { $t.Stop() } }
# Starts the server under this same PowerShell; $Env goes into the child's environment only. Reads the address line and, with -MoreLines n, n more lines.
function Start-WrServer([string[]]$More = @(), [hashtable]$Env = @{}, [int]$MoreLines = 0, [string]$Recs = '') {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $wrTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $wrTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $wrTmp "log-$tag.log"
    if (-not $Recs) { $Recs = $script:wrRecs }
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wrServer, '-PrintUrl', '-Recordings', $Recs, '-Instance', "wr-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(5000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $lines = @(); for ($i = 0; $i -lt $MoreLines; $i++) { $t2 = $p.StandardOutput.ReadLineAsync(); if ($t2.Wait(20000)) { $lines += [string]$t2.Result } else { $lines += '(no line)'; break } }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Lines = $lines; Settings = $set; Seen = $seen; Log = $log; Out = $p.StandardOutput; Err = $errTask }
}
function Stop-WrServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
# What a server says when it refuses to start (the parameter checks): its error text.
function Get-WrStartRefusal([string[]]$More) {
    $exe = (Get-Process -Id $PID).Path
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wrServer, '-PrintUrl', '-Recordings', $script:wrRecs, '-Instance', ('wr-no-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(60000)) { try { $p.Kill() } catch { }; throw 'it did not end' }
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $o.Result; Err = $e.Result }
}
# Loads the page as a browser does: the cookie it sets and this load's form token.
function Get-WrSession($s, [string]$Secret, [string]$From = '', [string]$HostName = '127.0.0.1') {
    $r = Invoke-WrRaw $s.Port ('/?t=' + $Secret) @{} 'GET' "${HostName}:$($s.Port)" $null $From
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$Secret"; Form = $m.Groups[1].Value; Origin = "http://${HostName}:$($s.Port)"; Host = "${HostName}:$($s.Port)"; From = $From; SetCookie = (($r.Headers['set-cookie']) -join ' | ') }
}
function Invoke-WrPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}) {
    $h = @{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    return (Invoke-WrRaw $s.Port $Path $h 'POST' $sess.Host $Json $sess.From)
}
function Invoke-WrGet($s, $sess, [string]$Path, [hashtable]$More = @{}) { $h = @{ Cookie = $sess.Cookie }; foreach ($k in $More.Keys) { $h[$k] = $More[$k] }; return (Invoke-WrRaw $s.Port $Path $h 'GET' $sess.Host $null $sess.From) }
function Get-WrHash([string]$File) { if (-not (Test-Path -LiteralPath $File)) { return 'none' }; $sh = [Security.Cryptography.SHA256]::Create(); try { return (($sh.ComputeHash([IO.File]::ReadAllBytes($File)) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sh.Dispose() } }
# This worktree's own child scripts that are running (the jobs a route would start), the way the other tests count them (Platform.ps1 Get-ClipHostProcess).
function Get-WrChildCount { return @(Get-ClipHostProcess | Where-Object { [string]$_.CommandLine -like "*$root*" -and [string]$_.CommandLine -notlike '*Serve-ClipStudio.ps1*' -and [string]$_.CommandLine -notlike "*$wrTmp*" }).Count }

# The STAND-IN key store: Platform.ps1 calls it as it would call macOS's security (Invoke-ClipKeychain). Unlike Tests\Stand-In-Security.ps1 (which keeps only a hash) it
# keeps the made-up pass code as text in its temp state file, so find-generic-password -w can give it back (Get-AiKey) and this test can act as the other device.
# Its log has the command lines, with any -w value written as its length only.
$wrStandIn = Join-Path $wrTmp 'stand-in-keystore.ps1'
[IO.File]::WriteAllText($wrStandIn, @'
$ErrorActionPreference = 'Stop'
$state = [string]$env:CLIP_KEYCHAIN_STATE; $log = [string]$env:CLIP_KEYCHAIN_LOG
if (-not $state) { exit 1 }
function Write-KsLog([string]$t) { if ($log) { [IO.File]::AppendAllText($log, $t + "`n") } }
function Read-KsItems { $o = @{}; if (Test-Path -LiteralPath $state) { $j = [IO.File]::ReadAllText($state) | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = [string]$p.Value } }; return $o }
function Save-KsItems($o) { $x = [ordered]@{}; foreach ($k in ($o.Keys | Sort-Object)) { $x[$k] = $o[$k] }; [IO.File]::WriteAllText($state, (([pscustomobject]$x) | ConvertTo-Json)) }
function Split-KsLine([string]$l) {
    $out = New-Object Collections.ArrayList; $cur = New-Object Text.StringBuilder; $inq = $false; $has = $false
    foreach ($ch in $l.ToCharArray()) {
        if ($ch -eq '"') { $inq = -not $inq; $has = $true; continue }
        if (-not $inq -and [char]::IsWhiteSpace($ch)) { if ($has) { [void]$out.Add($cur.ToString()); [void]$cur.Clear(); $has = $false }; continue }
        [void]$cur.Append($ch); $has = $true
    }
    if ($has) { [void]$out.Add($cur.ToString()) }
    return , @($out)
}
function Get-KsOpt($a, [string]$f) { for ($i = 0; $i -lt $a.Count - 1; $i++) { if ($a[$i] -ceq $f) { return [string]$a[$i + 1] } }; return $null }
function Show-KsArgs($a) { $s = @(); for ($i = 0; $i -lt $a.Count; $i++) { if ($i -gt 0 -and $a[$i - 1] -ceq '-w' -and $a[0] -ceq 'add-generic-password') { $s += "<$($a[$i].Length) letters>" } else { $s += $a[$i] } }; return ($s -join ' ') }
function Invoke-KsCommand($a) {
    if (-not $a.Count) { return 0 }
    $items = Read-KsItems; $key = "$(Get-KsOpt $a '-s')|$(Get-KsOpt $a '-a')"
    switch -CaseSensitive ($a[0]) {
        'add-generic-password' { $w = Get-KsOpt $a '-w'; if ($null -eq $w) { return 1 }; if ($items.ContainsKey($key) -and $a -notcontains '-U') { return 45 }; $items[$key] = $w; Save-KsItems $items; return 0 }
        'find-generic-password' { if (-not $items.ContainsKey($key)) { return 44 }; if ($a -ccontains '-w') { [Console]::Out.Write($items[$key] + "`n") }; return 0 }
        'delete-generic-password' { if ($items.ContainsKey($key)) { $items.Remove($key); Save-KsItems $items; return 0 }; return 44 }
    }
    return 2
}
if ($args.Count -eq 1 -and $args[0] -ceq '-i') {
    Write-KsLog 'ARGV -i'; $code = 0
    while ($null -ne ($l = [Console]::In.ReadLine())) { $a = Split-KsLine $l; Write-KsLog ('STDIN ' + (Show-KsArgs $a)); $code = Invoke-KsCommand $a }
    exit $code
}
Write-KsLog ('ARGV ' + (Show-KsArgs @($args)))
exit (Invoke-KsCommand @($args))
'@)
$wrKsState = Join-Path $wrTmp 'keystore-state.json'; $wrKsLog = Join-Path $wrTmp 'keystore.log'
$wrFileOps = Join-Path $wrTmp 'fileops.log'
$wrKsEnv = @{ CLIP_PLATFORM_TEST = '1'; CLIP_KEYCHAIN_EXE = $wrStandIn; CLIP_KEYCHAIN_STATE = $wrKsState; CLIP_KEYCHAIN_LOG = $wrKsLog }
function Get-WrStoredCode { if (-not (Test-Path -LiteralPath $wrKsState)) { return '' }; $j = [IO.File]::ReadAllText($wrKsState) | ConvertFrom-Json; return [string]$j."ClipStudio|$wrCodeName" }
$wrUserCodeBefore = [Environment]::GetEnvironmentVariable($wrCodeName, 'User')      # read only: the test asserts it is the same at the end

# ---------- without a server ----------
Check 'Remote-View.ps1: a LOCAL request is never refused; a REMOTE one only on the allow-list; a route nobody listed (made up here) is refused for REMOTE, GET and POST (fail closed)' {
    $x = [IO.File]::ReadAllText((Join-Path $root 'Remote-View.ps1'))
    foreach ($b in [IO.File]::ReadAllBytes((Join-Path $root 'Remote-View.ps1'))) { if ($b -gt 127) { throw 'Remote-View.ps1 has a byte over 127' } }
    foreach ($bad in 'Start-Process', 'Invoke-Expression', 'Get-CimInstance', 'WindowStyle', 'Threading.Mutex', 'X-Forwarded', 'Headers[') { if ($x.Contains($bad)) { throw "Remote-View.ps1 uses $bad" } }
    $probe = Join-Path $wrTmp 'refusal-probe.ps1'
    [IO.File]::WriteAllText($probe, @"
`$ClipShared = @{ TestHooks = `$false; Lan = `$true }
function Get-ClipSeam([string]`$n) { return '' }
. '$(Join-Path $root 'Remote-View.ps1')'
`$o = @()
foreach (`$c in @(@('GET', '/api/made-up/route'), @('POST', '/api/made-up/do'), @('HEAD', '/api/made-up/route'), @('GET', '/api/shell'), @('GET', '/'), @('GET', '/static/app.js'), @('GET', '/media/clip'), @('POST', '/api/library/seen'), @('POST', '/api/shell/quit'), @('GET', '/api/home/ai'))) {
    `$o += ('L:' + [string]([bool](Get-ClipRemoteRefusal `$c[0] `$c[1] `$false)) + ' R:' + [string]([bool](Get-ClipRemoteRefusal `$c[0] `$c[1] `$true)))
}
`$o += 'anyway:' + [string]([bool](Get-ClipRemoteRefusal 'POST' '/api/library/ready' `$true ([pscustomobject]@{ path = 'x'; anyway = `$true }))) + ',' + [string]([bool](Get-ClipRemoteRefusal 'POST' '/api/library/ready' `$true ([pscustomobject]@{ path = 'x' })))
`$o -join '|'
"@)
    $o = [string](& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $probe 2>&1 | Select-Object -Last 1)
    $want = 'L:False R:True|L:False R:True|L:False R:True|L:False R:False|L:False R:False|L:False R:False|L:False R:False|L:False R:False|L:False R:True|L:False R:True|anyway:True,False'
    if ($o -ne $want) { throw "got $o" }
}
Check 'the pass code is 24 letters and digits from a cryptographic source, never the same twice, and the start token is untouched by it' {
    $probe = Join-Path $wrTmp 'code-probe.ps1'
    [IO.File]::WriteAllText($probe, @"
`$ClipShared = @{}
function Get-ClipSeam([string]`$n) { return '' }
. '$(Join-Path $root 'Remote-View.ps1')'
`$a = @(1..50 | ForEach-Object { New-ClipRemoteCode })
'' + @(`$a | Where-Object { Test-ClipRemoteCodeShape `$_ }).Count + ' ' + @(`$a | Sort-Object -Unique).Count
"@)
    $o = [string](& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $probe 2>&1 | Select-Object -Last 1)
    if ($o -ne '50 50') { throw "got $o" }
    if ([IO.File]::ReadAllText((Join-Path $root 'Remote-View.ps1')) -notmatch 'RandomNumberGenerator') { throw 'the code is not made from the cryptographic source' }
}
Check '-Lan is all or nothing: -LanAddress, -LanHosts or -ShowRemoteLink without -Lan, -Lan without an address, 0.0.0.0, a wildcard name or a seam without -TestHooks stop the start' {
    $script:wrRecs = $wrSrc
    foreach ($bad in @(@('-LanAddress', '127.0.0.1'), @('-LanHosts', 'x'), @('-ShowRemoteLink'), @('-Lan'), @('-Lan', '-LanAddress', '0.0.0.0'), @('-Lan', '-LanAddress', 'pc.local'), @('-Lan', '-LanAddress', '127.0.0.1', '-LanHosts', '*.local'), @('-Seam', 'RemoteFrom=127.0.0.2'), @('-TestHooks', '-Seam', 'RemoteFrom=10.0.0.5'), @('-TestHooks', '-Seam', 'RemoteFrom=127.0.0.1'))) {
        $r = Get-WrStartRefusal $bad
        if ($r.Out -match '^URL ') { throw "it started with $($bad -join ' ')" }
        if ($r.Code -eq 0) { throw "it ended 0 with $($bad -join ' ')" }
    }
}

if (-not (Test-Path -LiteralPath $wrSrc)) { Skip "the remote viewer's live checks (the test recordings folder $wrSrc is not on this machine)" }
else {
    # one finished clip and its records, copied (the fresh recordings stay read only; Ready to post writes Highlights\Posted)
    $wrRecName = '2026-10-17 22-19-16'; $wrClipName = '2026-10-17 22-19-16 highlight 04 at 0-05-27 mix 9x16.mp4'
    $script:wrRecs = Join-Path $wrTmp 'recs'
    $wrHl = Join-Path (Join-Path $script:wrRecs 'Highlights') $wrRecName; [void](New-Item -ItemType Directory -Force (Join-Path $wrHl 'Formatted'))
    foreach ($f in 'clips.json', 'moments.json', 'understanding.json', 'seats.json', 'highlights.txt') { $sf = Join-Path (Join-Path (Join-Path $wrSrc 'Highlights') $wrRecName) $f; if (Test-Path -LiteralPath $sf) { Copy-Item -LiteralPath $sf -Destination $wrHl } }
    Copy-Item -LiteralPath (Join-Path (Join-Path (Join-Path (Join-Path $wrSrc 'Highlights') $wrRecName) 'Formatted') $wrClipName) -Destination (Join-Path $wrHl 'Formatted')
    $wrRel = "Highlights/$wrRecName/Formatted/$wrClipName"; $wrRelQ = [Uri]::EscapeDataString($wrRel)
    $wrPosted = Join-Path (Join-Path $script:wrRecs 'Highlights') 'Posted'

    # ---------- OFF: no -Lan ----------
    $off = $null
    try {
        $off = Start-WrServer
        Check 'OFF (no -Lan): 127.0.0.1 only, a free port and a 64-hex token, one line printed (the address), the log says nothing of other devices' {
            if (([Uri]$off.Url).Host -ne '127.0.0.1') { throw "it printed $($off.Url)" }
            if ($off.Token -notmatch '^[0-9a-f]{64}$') { throw 'the token is not 64 hex' }
            $t = $off.Out.ReadLineAsync(); if ($t.Wait(2500)) { throw "a second line was printed: $($t.Result)" }
            $other = @([Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' -and -not [Net.IPAddress]::IsLoopback($_) })
            foreach ($ip in $other) {
                $c = New-Object Net.Sockets.TcpClient; $ok = $false
                try { $ar = $c.BeginConnect($ip, $off.Port, $null, $null); if ($ar.AsyncWaitHandle.WaitOne(1500)) { try { $c.EndConnect($ar); $ok = $true } catch { $ok = $false } } } finally { $c.Close() }
                if ($ok) { throw "it answered on $ip" }
            }
            $lg = [IO.File]::ReadAllText($off.Log); if ($lg -match 'other devices') { throw 'the log speaks of other devices' }
        }
        Check 'OFF: the token checks are as today: none or a wrong one is refused (403), the page sets the HttpOnly SameSite=Strict cookie, which opens the data' {
            foreach ($p in '/', '/api/shell', '/static/app.js', "/media/clip?path=$wrRelQ") { $r = Invoke-WrRaw $off.Port $p; if ($r.Status -ne 403) { throw "$p answered $($r.Status)" } }
            $r = Invoke-WrRaw $off.Port '/api/shell' @{ 'X-Clip-Token' = ('0' * 64) }; if ($r.Status -ne 403) { throw "a wrong token answered $($r.Status)" }
            $sess = Get-WrSession $off $off.Token
            if ($sess.SetCookie -notmatch "cs_token=$($off.Token)" -or $sess.SetCookie -notmatch 'HttpOnly' -or $sess.SetCookie -notmatch 'SameSite=Strict') { throw "cookie: $($sess.SetCookie)" }
            $r = Invoke-WrGet $off $sess '/api/shell'; if ($r.Status -ne 200) { throw "the cookie did not open the data ($($r.Status))" }
        }
        Check 'OFF: /api/shell tells the page it is not another device and the server is not open to one (Remote: Remote false, Lan false; Routes\shell.ps1, JOIN 2)' {
            $j = (Invoke-WrGet $off (Get-WrSession $off $off.Token) '/api/shell').Text | ConvertFrom-Json
            if (-not $j.PSObject.Properties['Remote']) { throw '/api/shell has no Remote' }
            if ($j.Remote.Remote -ne $false -or $j.Remote.Lan -ne $false) { throw "Remote: $($j.Remote | ConvertTo-Json -Compress -Depth 4)" }
        }
        Check 'OFF: a Host that is not 127.0.0.1 or localhost on this port is refused (421) even with the right token: another name for this PC too, and the Origin of one' {
            foreach ($hh in "evil.example:$($off.Port)", "${wrLanName}:$($off.Port)", "127.0.0.2:$($off.Port)", "127.0.0.1:$($off.Port + 1)") {
                $r = Invoke-WrRaw $off.Port '/api/shell' @{ 'X-Clip-Token' = $off.Token } 'GET' $hh; if ($r.Status -ne 421) { throw "Host '$hh' answered $($r.Status)" }
            }
            foreach ($hh in "127.0.0.1:$($off.Port)", "localhost:$($off.Port)") { $r = Invoke-WrRaw $off.Port '/api/shell' @{ 'X-Clip-Token' = $off.Token } 'GET' $hh; if ($r.Status -ne 200) { throw "Host '$hh' answered $($r.Status)" } }
            $sess = Get-WrSession $off $off.Token
            $r = Invoke-WrPost $off $sess '/api/shell/page' '{"page":"post"}' @{ Origin = "http://${wrLanName}:$($off.Port)" }; if ($r.Status -ne 403) { throw "another name's Origin answered $($r.Status)" }
            $r = Invoke-WrPost $off $sess '/api/shell/page' '{"page":"post"}'; if ($r.Status -ne 200) { throw "its own Origin answered $($r.Status)" }
        }
    } finally { Stop-WrServer $off }

    $offr = $null
    try {
        $offr = Start-WrServer @('-TestHooks', '-Seam', "RemoteFrom=$wrFrom")
        Check 'OFF with the remote mark (test seam): another device gets the same 403 with the start token as with none; the PC itself is answered as today' {
            $a = Invoke-WrRaw $offr.Port '/api/shell' @{ 'X-Clip-Token' = $offr.Token } 'GET' '' $null $wrFrom
            $b = Invoke-WrRaw $offr.Port '/api/shell' @{} 'GET' '' $null $wrFrom
            $c = Invoke-WrRaw $offr.Port ('/?t=' + $offr.Token) @{} 'GET' '' $null $wrFrom
            foreach ($x in $a, $b, $c) { if ($x.Status -ne 403) { throw "answered $($x.Status)" } }
            if ($a.Text -cne $b.Text -or $c.Text -cne $b.Text) { throw 'the refusals differ' }
            if ($c.Headers.ContainsKey('set-cookie')) { throw 'a cookie was set for another device' }
            $l = Invoke-WrRaw $offr.Port '/api/shell' @{ 'X-Clip-Token' = $offr.Token }; if ($l.Status -ne 200) { throw "the PC itself answered $($l.Status)" }
            $script:wrOffRefusal = $b.Text
        }
    } finally { Stop-WrServer $offr }

    # ---------- ON: -Lan on 127.0.0.1, a made-up name, the stand-in key store ----------
    Check 'the stand-in key store is what the servers below use: Platform.ps1 is in its test mode in a child with that environment, and nothing is in it yet' {
        $probe = Join-Path $wrTmp 'ks-probe.ps1'
        [IO.File]::WriteAllText($probe, ". '$(Join-Path $root 'Platform.ps1')'`n'' + (Test-ClipKeychainTestMode) + ' ' + (Test-ClipKeyEnvWay) + ' ' + (Get-ClipKeychainTool)")
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = (Get-Process -Id $PID).Path; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true
        foreach ($k in $wrKsEnv.Keys) { $psi.EnvironmentVariables[$k] = [string]$wrKsEnv[$k] }
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$probe`""
        $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEnd().Trim(); [void]$p.WaitForExit(30000)
        if ($o -ne "True False $wrStandIn") { throw "got: $o" }
        if (Test-Path -LiteralPath $wrKsState) { throw 'the stand-in store is not empty' }
        if ($env:CLIP_KEYCHAIN_EXE -or ([string]$env:CLIP_PLATFORM_TEST) -eq '1') { throw 'this process has the key store seam set' }
    }
    $wrPort = Get-WrFreePort
    $wrLanArgs = @('-TestHooks', '-Seam', "RemoteFrom=$wrFrom;FileOpsStub=$wrFileOps", '-Lan', '-LanAddress', '127.0.0.1', '-LanHosts', $wrLanName, '-Port', [string]$wrPort)
    $on = $null; $code = ''
    try {
        $on = Start-WrServer $wrLanArgs $wrKsEnv 1
        $code = Get-WrStoredCode
        Check 'ON: the pass code was made through the stand-in store (its log shows the server asking it), it has the shape, and the real user environment is not touched' {
            if (-not (Test-Path -LiteralPath $wrKsLog)) { throw 'the stand-in was never asked' }
            $kl = [IO.File]::ReadAllText($wrKsLog)
            if ($kl -notmatch "find-generic-password -s ClipStudio -a $wrCodeName" -or $kl -notmatch 'STDIN add-generic-password') { throw "the stand-in log: $kl" }
            if ($kl.Contains($code)) { throw 'the stand-in log holds the code' }
            if ($code -cnotmatch '^[a-hj-km-np-z2-9]{24}$') { throw "the stored code has the wrong shape ($($code.Length) letters)" }
            if ([Environment]::GetEnvironmentVariable($wrCodeName, 'User') -ne $wrUserCodeBefore) { throw 'the real user environment changed' }
        }
        Check 'ON: one plain line after the address says other devices can reach it and from which names, and the log has the same; the port is the fixed one asked for' {
            if ($on.Port -ne $wrPort) { throw "port $($on.Port), asked $wrPort" }
            $l = [string]$on.Lines[0]
            if ($l -notmatch '^Other devices on this network can reach Clip Studio at ' -or $l -notmatch [regex]::Escape("http://127.0.0.1:$wrPort/") -or $l -notmatch [regex]::Escape("http://${wrLanName}:$wrPort/")) { throw "the line: $l" }
            if (-not [IO.File]::ReadAllText($on.Log).Contains($l)) { throw 'the log lacks the line' }
        }
        $loc = Get-WrSession $on $on.Token
        Check 'ON + LOCAL: as today: the start token opens the page and the data, a write goes through, the remote mark is false, the pass code is not accepted from the PC' {
            $r = Invoke-WrGet $on $loc '/api/shell'; if ($r.Status -ne 200) { throw "shell $($r.Status)" }
            $r = Invoke-WrPost $on $loc '/api/shell/page' '{"page":"library"}'; if ($r.Status -ne 200) { throw "a local write answered $($r.Status)" }
            $r = Invoke-WrPost $on $loc '/api/test/echo' '{"text":"hi"}'; if ($r.Status -ne 200) { throw "echo answered $($r.Status)" }
            $r = Invoke-WrRaw $on.Port ('/?t=' + $code); if ($r.Status -ne 403) { throw "the pass code opened the page for the PC ($($r.Status))" }
        }
        Check 'ON + REMOTE without the code, with a wrong code, or with the start token: refused (403) exactly as with no code at all and as with the switch off: nothing says whether a code exists' {
            $wrong = 'abcdefghjkmnpqrstuvwxyz2'
            $all = @(
                (Invoke-WrRaw $on.Port '/api/shell' @{} 'GET' '' $null $wrFrom),
                (Invoke-WrRaw $on.Port ('/?t=' + $wrong) @{} 'GET' '' $null $wrFrom),
                (Invoke-WrRaw $on.Port '/api/shell' @{ 'X-Clip-Token' = $on.Token } 'GET' '' $null $wrFrom),
                (Invoke-WrRaw $on.Port ('/?t=' + $on.Token) @{} 'GET' '' $null $wrFrom),
                (Invoke-WrRaw $on.Port "/media/clip?path=$wrRelQ" @{ Cookie = "cs_token=$wrong" } 'GET' '' $null $wrFrom))
            foreach ($x in $all) { if ($x.Status -ne 403) { throw "answered $($x.Status)" }; if ($x.Text -cne $script:wrOffRefusal) { throw "the words differ: $($x.Text)" }; if ($x.Headers.ContainsKey('set-cookie')) { throw 'a cookie was set' } }
            $w = Invoke-WrRaw $on.Port '/api/library/seen' @{ Cookie = "cs_token=$($on.Token)"; Origin = "http://127.0.0.1:$wrPort"; 'X-Clip-Form' = $loc.Form; 'Content-Type' = 'application/json' } 'POST' '' ('{"path":"' + $wrRel + '"}') $wrFrom
            if ($w.Status -ne 403) { throw "a write with the start token from another device answered $($w.Status)" }
            if ([IO.File]::ReadAllText($on.Seen).Trim() -ne '{}') { throw 'the seen file changed' }
        }
        $rem = Get-WrSession $on $code $wrFrom $wrLanName
        Check 'ON + REMOTE + the code (under the PC''s network name): the page sets the code as the same HttpOnly SameSite=Strict cookie, and the pages, the scripts, the fonts and the lists answer' {
            if ($rem.SetCookie -notmatch 'HttpOnly' -or $rem.SetCookie -notmatch 'SameSite=Strict' -or $rem.SetCookie -notmatch ('cs_token=' + $code)) { throw "cookie: $($rem.SetCookie)" }
            foreach ($p in '/api/shell', '/static/app.js', '/static/ui/ui.js', '/static/pages/library/page.js', '/static/fonts/BarlowCondensed-Regular.ttf', '/api/library/finished', '/api/preview', '/api/post', '/api/home', '/api/stages', '/api/jobs') {
                $r = Invoke-WrGet $on $rem $p; if ($r.Status -ne 200) { throw "$p answered $($r.Status): $($r.Text)" }
            }
            $r = Invoke-WrRaw $on.Port '/api/shell' @{ 'X-Clip-Token' = $code } 'GET' "127.0.0.1:$wrPort" $null $wrFrom; if ($r.Status -ne 200) { throw "the header way answered $($r.Status)" }
        }
        Check 'ON: /api/shell tells the page which device asked (Remote.Remote false for the PC, true for another device, Lan true) and what another device may do (Can: the allow-list itself)' {
            $l = (Invoke-WrGet $on $loc '/api/shell').Text | ConvertFrom-Json; if ($l.Remote.Remote -ne $false -or $l.Remote.Lan -ne $true) { throw "the PC: $($l.Remote | ConvertTo-Json -Compress -Depth 4)" }
            $m = (Invoke-WrGet $on $rem '/api/shell').Text | ConvertFrom-Json; if ($m.Remote.Remote -ne $true -or $m.Remote.Lan -ne $true) { throw "another device: $($m.Remote | ConvertTo-Json -Compress -Depth 4)" }
            if (@($m.Remote.Can.Gets) -notcontains '/api/shell' -or @($m.Remote.Can.Gets) -contains '/api/home/ai') { throw "Can.Gets: $(@($m.Remote.Can.Gets) -join ', ')" }
            if (@($m.Remote.Can.Posts) -notcontains '/api/library/seen' -or @($m.Remote.Can.Posts) -contains '/api/shell/quit') { throw "Can.Posts: $(@($m.Remote.Can.Posts) -join ', ')" }
        }
        Check 'ON + REMOTE + code: a clip streams with a Range request (206, Content-Range, the asked bytes), and its still answers' {
            $r = Invoke-WrGet $on $rem "/media/clip?path=$wrRelQ" @{ Range = 'bytes=0-1023' }
            if ($r.Status -ne 206) { throw "clip answered $($r.Status)" }
            $len = (Get-Item -LiteralPath (Join-Path (Join-Path $wrHl 'Formatted') $wrClipName)).Length
            if (($r.Headers['content-range'] -join '') -ne "bytes 0-1023/$len" -or $r.Body.Length -ne 1024) { throw "range: $($r.Headers['content-range']) $($r.Body.Length)" }
            $r = Invoke-WrGet $on $rem "/media/clip?path=$wrRelQ" @{ Range = 'bytes=1000000-' }; if ($r.Status -ne 206) { throw "a later range answered $($r.Status)" }
            $r = Invoke-WrGet $on $rem "/media/still?path=$wrRelQ&at=1"; if ($r.Status -notin 200, 404) { throw "still answered $($r.Status)" }
            [void]$wrNotes.Add("a still from another device answered $($r.Status)")
        }
        Check 'ON + REMOTE + code: marking watched goes through (seen file written) with the network name''s Origin; another name''s Origin is refused (403)' {
            $r = Invoke-WrPost $on $rem '/api/library/seen' ('{"path":"' + $wrRel + '"}') @{ Origin = "http://other-pc.test:$wrPort" }; if ($r.Status -ne 403) { throw "another Origin answered $($r.Status)" }
            $r = Invoke-WrPost $on $rem '/api/library/seen' ('{"path":"' + $wrRel + '"}'); if ($r.Status -ne 200) { throw "seen answered $($r.Status): $($r.Text)" }
            if ([IO.File]::ReadAllText($on.Seen) -notmatch 'highlight 04') { throw 'the seen file was not written' }
            $r = Invoke-WrPost $on $rem '/api/preview/heard' ('{"path":"' + $wrRel + '"}'); if ($r.Status -ne 200) { throw "heard answered $($r.Status)" }
        }
        Check 'ON + REMOTE + code: Ready to post reaches its route (Library: saved or refused by the clip''s own check; Found clips: its own 404 for no such clip); Ready "anyway" is refused (501) and copies nothing' {
            $r = Invoke-WrPost $on $rem '/api/library/ready' ('{"path":"' + $wrRel + '"}'); [void]$wrNotes.Add("Library Ready to post from another device answered $($r.Status)")
            if ($r.Status -eq 200) { if (-not (Test-Path -LiteralPath $wrPosted) -or -not @(Get-ChildItem -LiteralPath $wrPosted -Filter *.mp4).Count) { throw 'answered 200 and saved nothing' } }
            elseif ($r.Status -ne 409 -or $r.Text -notmatch 'Refused') { throw "ready answered $($r.Status): $($r.Text)" }
            $before = $(if (Test-Path -LiteralPath $wrPosted) { @(Get-ChildItem -LiteralPath $wrPosted -File).Count } else { 0 })
            $r = Invoke-WrPost $on $rem '/api/library/ready' ('{"path":"' + $wrRel + '","anyway":true}'); if ($r.Status -ne 501) { throw "anyway answered $($r.Status)" }
            $after = $(if (Test-Path -LiteralPath $wrPosted) { @(Get-ChildItem -LiteralPath $wrPosted -File).Count } else { 0 }); if ($after -ne $before) { throw 'anyway copied a file' }
            $r = Invoke-WrPost $on $rem '/api/review/ready' '{"path":"Highlights/none/none.mp4"}'; if ($r.Status -ne 404) { throw "review ready answered $($r.Status): $($r.Text)" }
        }
        Check 'ON + REMOTE + code: every refused class answers 501 "Not available from another device" and does NOT act: no file op, the key store and settings unchanged, no child started, the server still up' {
            $stub = (Invoke-WrGet $on $loc '/api/test/fileops'); if ($stub.Status -ne 200 -or [string]($stub.Text | ConvertFrom-Json).Stub -ne $wrFileOps) { throw "the file-ops stand-in is not active: $($stub.Text)" }
            $ksBefore = Get-WrHash $wrKsState; $setBefore = Get-WrHash $on.Settings; $kslBefore = Get-WrHash $wrKsLog; $kids = Get-WrChildCount
            $clipFull = Join-Path (Join-Path $wrHl 'Formatted') $wrClipName
            $p = '{"path":"' + $wrRel + '"}'
            $posts = [ordered]@{
                '/api/shell/quit' = '{}'; '/api/home/key-save' = '{"key":"sk-ant-made-up-key-0000"}'; '/api/home/key-remove' = '{}'; '/api/settings/key-save' = '{"which":"anthropic","key":"sk-ant-made-up-key-0000"}'; '/api/settings/key-remove' = '{"which":"anthropic"}'
                '/api/settings/save' = '{"settings":{}}'; '/api/shell/look' = '{"look":"controlroom"}'; '/api/shell/page' = '{"page":"post"}'; '/api/shell/fold' = '{"state":"open"}'; '/api/post/prefs' = '{"autoPost":false}'; '/api/settings/seats-save' = '{}'
                '/api/library/delete' = $p; '/api/review/delete' = $p; '/api/home/delete' = ('{"name":"' + $wrRecName + '"}')
                '/api/library/show' = $p; '/api/post/show' = '{"name":"x.mp4"}'; '/api/stages/open-folder' = ('{"rec":"' + $wrRecName + '"}')
                '/api/home/connect' = '{}'; '/api/settings/logins-add' = '{}'; '/api/settings/logins-change' = '{}'; '/api/home/gallery' = '{}'
                '/api/library/resolve' = $p; '/api/library/finish' = $p; '/api/library/capcut' = $p; '/api/review/capcut' = $p
                '/api/post/autopilot' = '{}'; '/api/post/window' = '{}'; '/api/post/manual' = '{}'; '/api/post/markposted' = '{}'
                '/api/review/make' = $p; '/api/library/change' = $p; '/api/home/process' = ('{"name":"' + $wrRecName + '"}'); '/api/stages/send-back' = '{}'; '/api/jobs/cancel' = '{"id":"x"}'
                '/api/test/sleep' = '{"seconds":30,"key":"remote"}'; '/api/test/echo' = '{"text":"made-up route"}'; '/api/library/sync' = '{}'
            }
            foreach ($k in $posts.Keys) {
                $r = Invoke-WrPost $on $rem $k $posts[$k]
                if ($r.Status -ne 501 -or $r.Text -ne 'Not available from another device: this works only on the PC itself.') { throw "$k answered $($r.Status): $($r.Text)" }
            }
            foreach ($up in '/api/brand/logo', '/api/editor/addsound', '/api/test/upload') {
                $png = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52)
                $c = New-Object Net.Sockets.TcpClient; $c.Client.Bind((New-Object Net.IPEndPoint ([Net.IPAddress]::Parse($wrFrom)), 0)); $c.Connect([Net.IPAddress]::Loopback, $on.Port)
                try {
                    $st = $c.GetStream(); $hdr = "POST $up HTTP/1.1`r`nHost: $($rem.Host)`r`nConnection: close`r`nContent-Length: $($png.Length)`r`nCookie: $($rem.Cookie)`r`nOrigin: $($rem.Origin)`r`nX-Clip-Form: $($rem.Form)`r`nContent-Type: application/octet-stream`r`nX-Clip-Name: made-up.png`r`n`r`n"
                    $hb = [Text.Encoding]::ASCII.GetBytes($hdr); $st.Write($hb, 0, $hb.Length); $st.Write($png, 0, $png.Length)
                    $rd = New-Object IO.StreamReader($st); $ans = $rd.ReadToEnd()
                } finally { $c.Close() }
                if ($ans -notmatch '^HTTP/1\.1 501' -or $ans -notmatch 'Not available from another device') { throw "$up answered: $(($ans -split "`r`n")[0])" }
            }
            foreach ($g in '/api/home/ai', '/api/settings/ai', '/api/library/askhint', '/api/test/slow?ms=1', '/api/test/fileops', '/api/made-up/route') {
                $r = Invoke-WrGet $on $rem $g; if ($r.Status -ne 501) { throw "GET $g answered $($r.Status)" }
            }
            Start-Sleep -Milliseconds 800
            if (Test-Path -LiteralPath $wrFileOps) { throw "the file-ops stand-in saw: $([IO.File]::ReadAllText($wrFileOps))" }
            if (-not (Test-Path -LiteralPath $clipFull)) { throw 'the clip is gone' }
            if ((Get-WrHash $wrKsState) -ne $ksBefore -or (Get-WrHash $wrKsLog) -ne $kslBefore) { throw 'the key store was asked or changed' }
            if ((Get-WrHash $on.Settings) -ne $setBefore) { throw 'settings.json changed' }
            $k2 = Get-WrChildCount; if ($k2 -ne $kids) { throw "children: $kids before, $k2 after" }
            if ($on.Process.HasExited) { throw 'the server stopped' }
            $r = Invoke-WrGet $on $loc '/api/shell'; if ($r.Status -ne 200) { throw "the server does not answer the PC ($($r.Status))" }
            if ([Environment]::GetEnvironmentVariable($wrCodeName, 'User') -ne $wrUserCodeBefore) { throw 'the real user environment changed' }
            $lg = [IO.File]::ReadAllText($on.Log); if ($lg -notmatch 'POST /api/shell/quit refused \(501\): from another device') { throw 'the refusals are not logged' }
        }
        Check 'ON: the PC''s own requests are still answered as today after all that (the same route that was refused remotely runs locally: echo)' {
            $r = Invoke-WrPost $on $loc '/api/test/echo' '{"text":"local"}'; if ($r.Status -ne 200) { throw "echo answered $($r.Status)" }
        }
        Check 'ON: a Host that is not on the list is refused (421) even with the right code; DNS rebinding stays closed' {
            foreach ($hh in "evil.example:$wrPort", "other-pc.test:$wrPort", "${wrLanName}:$($wrPort + 1)", "${wrLanName}.evil.example:$wrPort") {
                $r = Invoke-WrRaw $on.Port '/api/shell' @{ Cookie = $rem.Cookie } 'GET' $hh $null $wrFrom; if ($r.Status -ne 421) { throw "Host '$hh' answered $($r.Status)" }
                $r = Invoke-WrRaw $on.Port '/api/library/seen' @{ Cookie = $rem.Cookie; Origin = $rem.Origin; 'X-Clip-Form' = $rem.Form; 'Content-Type' = 'application/json' } 'POST' $hh ('{"path":"' + $wrRel + '"}') $wrFrom; if ($r.Status -ne 421) { throw "a write with Host '$hh' answered $($r.Status)" }
            }
        }
    } finally { Stop-WrServer $on }

    $on2 = $null
    try {
        $on2 = Start-WrServer ($wrLanArgs + @('-ShowRemoteLink')) $wrKsEnv 2
        Check 'the pass code lasts between starts (a second start reads the same code back and makes none), and only -ShowRemoteLink prints it, on the console, never in the log' {
            if (-not $code -or (Get-WrStoredCode) -cne $code) { throw 'the stored code changed' }
            $adds = @([IO.File]::ReadAllLines($wrKsLog) | Where-Object { $_ -match 'add-generic-password' }).Count; if ($adds -ne 1) { throw "$adds codes were saved" }
            $link = [string]$on2.Lines[1]; if ($link -cne "The link for another device (keep it private): http://${wrLanName}:$wrPort/?t=$code") { throw "the link line: $link" }
            $r = Invoke-WrRaw $on2.Port '/api/shell' @{ Cookie = "cs_token=$code" } 'GET' "${wrLanName}:$wrPort" $null $wrFrom; if ($r.Status -ne 200) { throw "the kept code answered $($r.Status)" }
        }
    } finally { Stop-WrServer $on2 }

    Check 'the pass code never appeared in an answer''s body or headers (only in the Set-Cookie the page load sets), nor in a log, nor on a console line but -ShowRemoteLink''s' {
        if (-not $code) { throw 'no code to look for' }
        foreach ($x in $wrSaw) {
            if ($x.Text.Contains($code)) { throw "the body of $($x.Path) holds the code" }
            if ($x.Head.Contains($code)) { throw "a header of $($x.Path) holds the code" }
            if ($x.Cookie.Contains($code) -and -not $x.Path.StartsWith('/?t=')) { throw "a cookie set by $($x.Path) holds the code" }
        }
        foreach ($f in @(Get-ChildItem -LiteralPath $wrTmp -Filter 'log-*.log' -File) + @(Get-Item -LiteralPath (Join-Path $root 'errors.log') -ErrorAction SilentlyContinue) + @(Get-Item -LiteralPath $wrKsLog)) {
            if ($f -and [IO.File]::ReadAllText($f.FullName).Contains($code)) { throw "$($f.Name) holds the code" }
        }
        if ([string]$on.Lines[0] -match [regex]::Escape($code)) { throw 'the start line holds the code' }
    }
}
Check 'the real user environment variable of the pass code is as it was before the run (read only, never written by a test)' {
    if ([Environment]::GetEnvironmentVariable($wrCodeName, 'User') -ne $wrUserCodeBefore) { throw 'it changed' }
}
foreach ($n in $wrNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wrTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wrAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
