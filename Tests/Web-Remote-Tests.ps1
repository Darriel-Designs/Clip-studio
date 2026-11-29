# The remote viewer (M8, 11-29): Serve-ClipStudio.ps1 -Lan, Serve-Core.ps1 and Remote-View.ps1, run for real ON THIS PC ONLY. Every server here listens on 127.0.0.1;
# none binds 0.0.0.0 or a network address, nothing runs netsh, touches the firewall or makes a URL reservation. "Another device" is made without a network: the test seam
# -TestHooks -Seam RemoteFrom=127.0.0.2 marks a connection from 127.0.0.2 as remote, and the requests below are sent from a socket bound to 127.0.0.2. The pass code is
# kept in a STAND-IN key store (Platform.ps1's test mode: CLIP_PLATFORM_TEST=1 with CLIP_KEYCHAIN_EXE naming a stand-in this file writes into its own temp folder), set
# in each server child's environment only; this process's environment, the real user environment and any real keychain are never written (asserted).
# Files, deletes and shows go to the file-ops stand-in (-Seam FileOpsStub). The recordings are a temp copy of one finished clip of the fresh test recordings.
# M15 (11-29) makes it safe to switch on, and this file holds a test for each of its 8 items. NO test here reads or writes the real user environment: the pass code's store is a
# folder of this run's own (CLIP_REMOTE_STORE_DIR, with the old User variable a stand-in file in it), asserted active in a child before anything acts.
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
function Get-WrStartRefusal([string[]]$More, [switch]$NoStore) {
    $exe = (Get-Process -Id $PID).Path
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    if (-not $NoStore) { foreach ($k in $wrFileEnv.Keys) { $psi.EnvironmentVariables[$k] = [string]$wrFileEnv[$k] } }      # the stand-in stores, whatever the server does with them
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
# M15: the servers below keep the pass code the way a Windows PC does, in a DPAPI-sealed file, but in THIS folder; the old User variable is a stand-in file in it too
# (legacy-user-env.json); TEMP and TMP are this run's own, so the remote still cache can be looked at. The keychain stand-in is set as well, so that whatever a build
# of the server does, nothing here reaches the real user environment or a real keychain. This test never reads or writes the real user environment.
$wrWin = [bool](Test-ClipIsWindows)
$wrStoreDir = Join-Path $wrTmp 'remote-store'; $wrTempDir = Join-Path $wrTmp 'temp'; [void](New-Item -ItemType Directory -Force $wrStoreDir, $wrTempDir)
$wrStoreFile = Join-Path $wrStoreDir 'remote-code.dat'; $wrLegacyFile = Join-Path $wrStoreDir 'legacy-user-env.json'
$wrKsEnv = @{ CLIP_PLATFORM_TEST = '1'; CLIP_KEYCHAIN_EXE = $wrStandIn; CLIP_KEYCHAIN_STATE = $wrKsState; CLIP_KEYCHAIN_LOG = $wrKsLog }
$wrFileEnv = @{ CLIP_PLATFORM_TEST = '1'; CLIP_KEYCHAIN_EXE = $wrStandIn; CLIP_KEYCHAIN_STATE = $wrKsState; CLIP_KEYCHAIN_LOG = $wrKsLog; CLIP_REMOTE_STORE_DIR = $wrStoreDir; TEMP = $wrTempDir; TMP = $wrTempDir }
$wrMainEnv = $(if ($wrWin) { $wrFileEnv } else { $wrKsEnv })      # a Windows PC: the sealed file; a Mac: the keychain
# READ ONLY, never written: the real User variable of the old store, to show at the end that the run left it as it was (R15 asked for this back)
$wrUserCodeBefore = [Environment]::GetEnvironmentVariable($wrCodeName, 'User')
$wrCodes = New-Object Collections.ArrayList      # every pass code this run saw: none may appear in an answer or a log
$wrEntropy = [Text.Encoding]::UTF8.GetBytes('ClipStudio remote pass code v1')
function Get-WrKeychainCode { if (-not (Test-Path -LiteralPath $wrKsState)) { return '' }; $j = [IO.File]::ReadAllText($wrKsState) | ConvertFrom-Json; return [string]$j."ClipStudio|$wrCodeName" }
function Get-WrSealedCode {
    if (-not (Test-Path -LiteralPath $wrStoreFile)) { return '' }
    Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
    try { return [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($wrStoreFile), $wrEntropy, [Security.Cryptography.DataProtectionScope]::CurrentUser)) } catch { return '' }
}
function Get-WrStoredCode { $c = $(if ($wrWin) { Get-WrSealedCode } else { '' }); if (-not $c) { $c = Get-WrKeychainCode }; if ($c -and -not $wrCodes.Contains($c)) { [void]$wrCodes.Add($c) }; return $c }
# a made-up OLD code in the stand-in for the User variable (with another name beside it, which must be left alone)
function Set-WrLegacy { [IO.File]::WriteAllText($wrLegacyFile, '{"CLIPSTUDIO_REMOTE_CODE":"abcdefghjkmnpqrstuvwxyz2","SOME_OTHER_VARIABLE":"kept"}') }
# Another device's session: the pass code is sent once (?t=), the answer is a redirect with a session cookie; then the page is loaded with it, as a browser does.
function Get-WrRemoteSession($s, [string]$Code, [string]$From, [string]$HostName = '127.0.0.1') {
    $h = "${HostName}:$($s.Port)"
    $r = Invoke-WrRaw $s.Port ('/?t=' + $Code) @{} 'GET' $h $null $From
    if ($r.Status -eq 200) {      # a server that has no sessions (the M8 build): the code is the cookie; this lets the checks that are about something else still run there (the exchange's own check fails)
        $f0 = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); return [pscustomobject]@{ Cookie = "cs_token=$Code"; Token = $Code; Form = $f0.Groups[1].Value; Origin = "http://$h"; Host = $h; From = $From; SetCookie = (($r.Headers['set-cookie']) -join ' | '); Location = '' }
    }
    if ($r.Status -ne 302) { throw "the exchange answered $($r.Status)" }
    $ck = ($r.Headers['set-cookie'] -join ' | '); $m = [regex]::Match($ck, 'cs_token=([0-9a-f]{64})'); if (-not $m.Success) { throw "no session cookie: $ck" }
    $tok = $m.Groups[1].Value
    $p = Invoke-WrRaw $s.Port '/' @{ Cookie = "cs_token=$tok" } 'GET' $h $null $From
    if ($p.Status -ne 200) { throw "the page answered $($p.Status) with the session" }
    $f = [regex]::Match($p.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $f.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$tok"; Token = $tok; Form = $f.Groups[1].Value; Origin = "http://$h"; Host = $h; From = $From; SetCookie = $ck; Location = (($r.Headers['location']) -join '') }
}
# The server's arguments for -Lan on 127.0.0.1 under the test seams; $Seam adds seams, $More adds arguments.
function Get-WrLanArgs([string]$Seam = '', [string[]]$More = @(), [string]$From = '127.0.0.2') {
    return @('-TestHooks', '-Seam', "RemoteFrom=$From;FileOpsStub=$wrFileOps$(if ($Seam) { ';' + $Seam })", '-Lan', '-LanAddress', '127.0.0.1', '-LanHosts', $wrLanName, '-Port', [string](Get-WrFreePort)) + $More
}
# A short-lived child PowerShell (this host) that runs a probe script made of $Prelude and $Body; $Env goes into its environment only. Returns its output lines.
function Invoke-WrProbe([string]$Body, [hashtable]$Env = @{}, [string]$Prelude = '') {
    $f = Join-Path $wrTmp ('probe-' + [Guid]::NewGuid().ToString('N').Substring(0, 8) + '.ps1')
    $text = $wrPrelude + "`n" + $Prelude + "`n" + $Body
    [IO.File]::WriteAllText($f, $text.Replace('@@RV@@', (Join-Path $root 'Remote-View.ps1')).Replace('@@PLATFORM@@', (Join-Path $root 'Platform.ps1')))
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = (Get-Process -Id $PID).Path; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$f`""
    $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(120000)) { try { $p.Kill() } catch { }; throw 'the probe did not end' }
    [void]$o.Wait(5000); [void]$e.Wait(5000)
    return ,@(([string]$o.Result + [string]$e.Result) -split "`r?`n" | Where-Object { $_ })
}
$wrPrelude = @'
$ErrorActionPreference = 'Stop'
$ClipShared = [hashtable]::Synchronized(@{ TestHooks = $true; Lan = $true; RemoteLock = (New-Object Object); RemoteFfLock = (New-Object Object); Seams = @{}; RemoteCode = 'abcdefghjkmnpqrstuvwxyz2' })
function Get-ClipSeam([string]$n) { $v = $ClipShared.Seams[$n]; if ($v) { return [string]$v }; return '' }
function Test-SameText([string]$a, [string]$b) { return ($a -ceq $b) }
$script:Logged = New-Object Collections.ArrayList
function Write-ClipLog([string]$t) { [void]$script:Logged.Add($t) }
function Add-SilentError($e) { }
. '@@RV@@'
'@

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

# A PowerShell 7 reads a $null (or an empty string) handed to a .NET string parameter as "" and so leaves an EMPTY environment variable instead of deleting it; [NullString]::Value is the
# one value that deletes on both hosts. Read with the language parser (no server, no environment touched): any [Environment]::SetEnvironmentVariable call whose value is $null or '' fails.
Check 'R16 fault 2: no [Environment]::SetEnvironmentVariable in Remote-View.ps1 is given $null or an empty string as its value (use [NullString]::Value, which deletes under PowerShell 7 too)' {
    $errs = $null; $toks = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Remote-View.ps1'), [ref]$toks, [ref]$errs)
    if ($errs -and $errs.Count) { throw "Remote-View.ps1 does not parse: $($errs[0].Message)" }
    $calls = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Static -and ([string]$n.Member.Value) -ieq 'SetEnvironmentVariable' -and ([string]$n.Expression.TypeName.Name) -ieq 'Environment' }, $true))
    if ($calls.Count -lt 1) { throw "expected to find the SetEnvironmentVariable calls, found $($calls.Count)" }      # M20: the User-scope removal (Remove-ClipRemoteLegacy) is Platform.ps1's Remove-ClipUserKey now (asserted next); the Process-scope one stays here
    $leg = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Remove-ClipRemoteLegacy' }, $true))[0]
    if (-not $leg -or $leg.Body.Extent.Text -notmatch '\bRemove-ClipUserKey \$n\b') { throw 'Remove-ClipRemoteLegacy does not remove the old User variable through Platform.ps1 Remove-ClipUserKey' }
    $bad = @()
    foreach ($c in $calls) {
        $a = @($c.Arguments); if ($a.Count -lt 2) { continue }
        $v = $a[1]; if ($v -is [Management.Automation.Language.ParenExpressionAst]) { $v = $v.Pipeline.PipelineElements[0].Expression }
        $isNull = ($v -is [Management.Automation.Language.VariableExpressionAst] -and ([string]$v.VariablePath.UserPath) -ieq 'null')
        $isEmpty = (($v -is [Management.Automation.Language.StringConstantExpressionAst] -or $v -is [Management.Automation.Language.ExpandableStringExpressionAst]) -and [string]$v.Value -eq '')
        if ($isNull -or $isEmpty) { $bad += "line $($c.Extent.StartLineNumber): $($c.Extent.Text)" }
    }
    if ($bad.Count) { throw ($bad -join ' | ') }
}

# ---------- M15: what is safe to say without a server (each of these fails on the M8 code, 49b95f9: the function or the rule is not there) ----------
Check 'M15 item 7: -LanAddress is accepted only in 10/8, 172.16/12, 192.168/16 and 100.64/10 (loopback only for the tests); anything else is refused with one plain line' {
    $o = Invoke-WrProbe @'
$yes = '10.0.0.5', '10.255.255.255', '172.16.0.1', '172.31.255.1', '192.168.1.20', '100.64.0.1', '100.127.255.254'
$no = '8.8.8.8', '11.0.0.1', '9.255.255.255', '172.15.255.1', '172.32.0.1', '192.169.1.1', '192.167.1.1', '100.63.255.1', '100.128.0.1', '169.254.1.1', '0.0.0.0', '255.255.255.255', '127.0.0.1', '127.0.0.2', '1.2.3', '192.168.1.20 ', '::1', 'pc.local', '010.0.0.1', ''
$bad = @()
foreach ($a in $yes) { if (Test-ClipLanAddress $a $false) { $bad += "refused $a" } }
foreach ($a in $no) { $w = Test-ClipLanAddress $a $false; if (-not $w) { $bad += "accepted [$a]" } elseif ($w -match '[\r\n]') { $bad += "two lines for [$a]" } }
if (Test-ClipLanAddress '127.0.0.1' $true) { $bad += 'loopback refused for the tests' }
if (-not (Test-ClipLanAddress '127.0.0.2' $true)) { $bad += '127.0.0.2 accepted' }
if ((Test-ClipLanAddress '8.8.8.8' $true) -notmatch 'not a home-network address') { $bad += 'the line does not say why' }
if ($bad.Count) { 'BAD ' + ($bad -join '; ') } else { 'ALL' }
'@
    if ($o[-1] -ne 'ALL') { throw ($o -join ' | ') }
}
Check 'M15 item 7: a server asked to listen on an address outside the home ranges (or on 127.0.0.1 without -TestHooks) does not start, and says why in one line' {
    foreach ($a in '8.8.8.8', '11.0.0.1', '172.32.0.1', '192.169.1.1', '100.128.0.1', '169.254.1.1', '127.0.0.1') {
        $r = Get-WrStartRefusal @('-Lan', '-LanAddress', $a)
        if ($r.Out -match '^URL ' -or $r.Code -eq 0) { throw "it started with $a" }
        if ($r.Err -notmatch 'home-network address') { throw "no plain line for ${a}: $($r.Err)" }
    }
}
Check 'M15 item 8: the -Lan help and the code say never to point a proxy (Tailscale serve, a tunnel) at this port, and why in one sentence' {
    $h = [IO.File]::ReadAllText((Join-Path $root 'Serve-ClipStudio.ps1'))
    if ($h -notmatch 'NEVER point a proxy \(Tailscale serve, a tunnel' -or $h -notmatch 'reaches this port from this PC itself, so every device behind it would\s+#\s+look like the PC and skip the pass code') { throw 'Serve-ClipStudio.ps1 does not say it' }
    $r = [IO.File]::ReadAllText((Join-Path $root 'Remote-View.ps1')); if ($r -notmatch 'NEVER point a proxy') { throw 'Remote-View.ps1 does not say it' }
}
Check 'M15 item 4: another device''s still time is rounded to a whole second and kept inside the clip (1.2 and 1.4 are 1, 1.6 is 2, past the end is the middle)' {
    $o = Invoke-WrProbe @'
$bad = @()
foreach ($c in @(@(1.2, $null, 1), @(1.4, $null, 1), @(1.6, $null, 2), @(0.2, $null, 0), @(2.5, $null, 3), @(0.5, $null, 1), @(5.2, 5.3, 5), @(99.0, 10.0, 5), @(9.95, 10.0, 5), @(999999.0, $null, 36000), @(36000.4, $null, 36000), @(5.0, $null, 5))) {
    $got = Get-ClipRemoteStillAt ([double]$c[0]) $c[1]; if ([double]$got -ne [double]$c[2]) { $bad += "at $($c[0]) length $($c[1]) -> $got, wanted $($c[2])" }
}
if ($bad.Count) { 'BAD ' + ($bad -join '; ') } else { 'ALL' }
'@
    if ($o[-1] -ne 'ALL') { throw ($o -join ' | ') }
}
Check 'M15 item 4: the remote still cache never keeps more than the number asked (60): the oldest pictures go first, other files are left alone' {
    $d = Join-Path $wrTmp ('cache-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)); [void](New-Item -ItemType Directory -Force $d)
    for ($i = 1; $i -le 70; $i++) { $f = Join-Path $d ('poster-{0:00}.jpg' -f $i); [IO.File]::WriteAllText($f, 'x'); (Get-Item -LiteralPath $f).LastWriteTimeUtc = [DateTime]::UtcNow.AddMinutes(-100 + $i) }
    [IO.File]::WriteAllText((Join-Path $d 'notes.txt'), 'keep')
    $o = Invoke-WrProbe ('Limit-ClipRemoteStillCache ''' + $d + ''' 59; ''LEFT '' + @(Get-ChildItem -LiteralPath ''' + $d + ''' -File -Filter *.jpg).Count; ''CAP '' + $script:ClipRemoteStillCacheMax')
    if ($o[-2] -ne 'LEFT 59' -or $o[-1] -ne 'CAP 60') { throw ($o -join ' | ') }
    if (Test-Path -LiteralPath (Join-Path $d 'poster-01.jpg')) { throw 'the oldest picture is still there' }
    if (-not (Test-Path -LiteralPath (Join-Path $d 'poster-70.jpg')) -or -not (Test-Path -LiteralPath (Join-Path $d 'notes.txt'))) { throw 'a newer picture or another file was removed' }
}
Check 'M15 item 4: another device''s ffmpeg runs one at a time (three at once never overlap; three plain runs do overlap, so the check can see it), and a turn that does not come answers nothing' {
    $o = Invoke-WrProbe @'
$rv = '@@RV@@'
$iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
$iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry 'ClipShared', $ClipShared, ''))
$pool = [Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, 6, $iss, $Host); $pool.Open()
function Measure-Overlap([bool]$Gated) {
    $st = [hashtable]::Synchronized(@{ Now = 0; Max = 0 })
    $sb = { param($rv, $st, $gated)
        $work = { [Threading.Monitor]::Enter($st.SyncRoot); $st.Now++; if ($st.Now -gt $st.Max) { $st.Max = $st.Now }; [Threading.Monitor]::Exit($st.SyncRoot); Start-Sleep -Milliseconds 300; [Threading.Monitor]::Enter($st.SyncRoot); $st.Now--; [Threading.Monitor]::Exit($st.SyncRoot) }
        if ($gated) { function Add-SilentError($e) { }; . $rv; [void](Invoke-ClipRemoteFfmpeg $work) } else { & $work }
    }
    $h = @(); foreach ($i in 1..3) { $ps = [PowerShell]::Create(); $ps.RunspacePool = $pool; [void]$ps.AddScript($sb).AddArgument($rv).AddArgument($st).AddArgument($Gated); $h += [pscustomobject]@{ PS = $ps; H = $ps.BeginInvoke() } }
    foreach ($x in $h) { [void]$x.PS.EndInvoke($x.H); $x.PS.Dispose() }
    return $st.Max
}
'GATED ' + (Measure-Overlap $true)
'PLAIN ' + (Measure-Overlap $false)
$holder = [PowerShell]::Create(); $holder.RunspacePool = $pool
[void]$holder.AddScript({ param($lk) [Threading.Monitor]::Enter($lk); Start-Sleep -Milliseconds 1500; [Threading.Monitor]::Exit($lk) }).AddArgument($ClipShared.RemoteFfLock); $hh = $holder.BeginInvoke()
Start-Sleep -Milliseconds 300
'TURN ' + $(if ($null -eq (Invoke-ClipRemoteFfmpeg { 'ran' } 300)) { 'none' } else { 'ran' })
[void]$holder.EndInvoke($hh)
'AFTER ' + $(if ($null -eq (Invoke-ClipRemoteFfmpeg { 'ran' } 300)) { 'none' } else { 'ran' })
'@
    $t = $o -join '|'
    if ($t -notmatch 'GATED 1' -or $t -notmatch 'PLAIN [23]' -or $t -notmatch 'TURN none' -or $t -notmatch 'AFTER ran') { throw $t }
}
Check 'M15 item 3: a refused request without a session is only COUNTED: 200 of them write one line in the log with a number and no request text, the next minute one more, and a request with a session is not counted' {
    $o = Invoke-WrProbe @'
for ($i = 0; $i -lt 200; $i++) { Add-ClipRemoteDenied }
'LINES1 ' + $script:Logged.Count + ' TOTAL ' + (Get-ClipRemoteDeniedTotal)
$ClipShared.RemoteDenied.Last = [DateTime]::UtcNow.AddSeconds(-61)
Add-ClipRemoteDenied
'LINES2 ' + $script:Logged.Count
$script:Logged -join ' || '
'@
    $t = $o -join ' | '
    if ($t -notmatch 'LINES1 1 TOTAL 200' -or $t -notmatch 'LINES2 2') { throw $t }
    if ($t -match '/api|POST|GET|cs_token') { throw "a line holds request text: $t" }
    if ($t -notmatch '201 time' -and $t -notmatch '200 time') { throw "no number in the second line: $t" }
}
Check 'M15 item 5: 10 wrong tries from one address make that address wait (a right one too), another address is free, a right code clears the count, and the wait ends' {
    $o = Invoke-WrProbe @'
$ClipShared.Seams['RemoteLockSec'] = '2'
$bad = @()
for ($i = 1; $i -le 9; $i++) { Add-ClipRemoteWrong '10.0.0.7' }
if ((Get-ClipRemoteLockLeft '10.0.0.7') -ne 0) { $bad += 'locked after 9' }
Clear-ClipRemoteWrong '10.0.0.7'
for ($i = 1; $i -le 9; $i++) { Add-ClipRemoteWrong '10.0.0.7' }
if ((Get-ClipRemoteLockLeft '10.0.0.7') -ne 0) { $bad += 'locked after 9 more (the count was not cleared)' }
Add-ClipRemoteWrong '10.0.0.7'
$l = Get-ClipRemoteLockLeft '10.0.0.7'; if ($l -lt 1 -or $l -gt 2) { $bad += "wait after 10: $l" }
if ((Get-ClipRemoteLockLeft '10.0.0.8') -ne 0) { $bad += 'another address waits' }
Start-Sleep -Milliseconds 2300
if ((Get-ClipRemoteLockLeft '10.0.0.7') -ne 0) { $bad += 'still waiting after the time' }
for ($i = 1; $i -le 9; $i++) { Add-ClipRemoteWrong '10.0.0.7' }
if ((Get-ClipRemoteLockLeft '10.0.0.7') -ne 0) { $bad += 'the count did not start again after the wait' }
if ($script:ClipRemoteWrongMax -ne 10 -or $script:ClipRemoteLockSeconds -ne 60) { $bad += 'the constants are not 10 and 60' }
if ($bad.Count) { 'BAD ' + ($bad -join '; ') } else { 'ALL' }
'@
    if ($o[-1] -ne 'ALL') { throw ($o -join ' | ') }
}
Check 'M15 item 1: a session is a random 64-hex token that lives 12 hours (one constant), only in memory; it ends at its time, 70 sessions keep the newest 64, and a new code (Clear) ends them all' {
    $o = Invoke-WrProbe @'
$bad = @()
if ($script:ClipRemoteSessionSeconds -ne 43200) { $bad += "lifetime $($script:ClipRemoteSessionSeconds)" }
$a = New-ClipRemoteSession; $b = New-ClipRemoteSession
if ($a -cnotmatch '^[0-9a-f]{64}$' -or $a -ceq $b) { $bad += 'not random 64 hex' }
if ($a -ceq $ClipShared.RemoteCode) { $bad += 'the session is the code' }
if (-not (Test-ClipRemoteSession $a) -or -not (Test-ClipRemoteSession $b)) { $bad += 'a new session is not valid' }
if (Test-ClipRemoteSession ('0' * 64)) { $bad += 'a made-up session is valid' }
if (Test-ClipRemoteSession $ClipShared.RemoteCode) { $bad += 'the pass code is valid as a session' }
$ClipShared.Seams['RemoteSessionSec'] = '1'; $c = New-ClipRemoteSession; Start-Sleep -Milliseconds 1300
if (Test-ClipRemoteSession $c) { $bad += 'a session did not end' }
$ClipShared.Seams.Remove('RemoteSessionSec')
$all = @(1..70 | ForEach-Object { New-ClipRemoteSession })
if ($ClipShared.Sessions.Count -gt 64) { $bad += "$($ClipShared.Sessions.Count) sessions kept" }
if (-not (Test-ClipRemoteSession $all[-1])) { $bad += 'the newest was dropped' }
Clear-ClipRemoteSessions
if ((Test-ClipRemoteSession $all[-1]) -or (Test-ClipRemoteSession $a)) { $bad += 'a session survived Clear' }
if ($bad.Count) { 'BAD ' + ($bad -join '; ') } else { 'ALL' }
'@
    if ($o[-1] -ne 'ALL') { throw ($o -join ' | ') }
}
Check 'M15 item 6: the remote allow-list no longer reads the chats, the documents, the jobs'' status or the seat layout (each answers the 501 sentence for another device, as before for the PC), what stays is still allowed, and Home''s list loses the path, the log tail, the jobs and the seats' {
    $o = Invoke-WrProbe @'
$bad = @()
foreach ($p in '/api/review/chat', '/api/library/chat', '/api/home/doc', '/api/jobs', '/api/jobs/status', '/api/settings/seats', '/api/home/ai', '/api/settings/ai', '/api/library/askhint') {
    if (-not (Get-ClipRemoteRefusal 'GET' $p $true)) { $bad += "$p is allowed for another device" }
    if (Get-ClipRemoteRefusal 'GET' $p $false) { $bad += "$p is refused for the PC" }
}
foreach ($p in '/api/shell', '/api/home', '/api/home/rec', '/api/home/thumb', '/api/review', '/api/library/finished', '/api/library/rows', '/api/post', '/api/stages', '/api/preview', '/api/settings', '/media/clip', '/media/still', '/static/app.js') {
    if (Get-ClipRemoteRefusal 'GET' $p $true) { $bad += "$p is refused for another device" }
}
$d = [ordered]@{ Folder = 'C:\Users\x\Videos'; Count = 3; Recordings = @(1, 2); Activity = @('a line'); Jobs = @(); Seats = 'one'; Found = 4 }
$r = Select-ClipRemoteReply '/api/home' @{ ClipReply = 'json'; Status = 200; Data = $d }
$k = @($r.Data.Keys) -join ','; if ($k -ne 'Count,Recordings,Found') { $bad += "home keys: $k" }
$r2 = Select-ClipRemoteReply '/api/review' @{ ClipReply = 'json'; Status = 200; Data = [ordered]@{ Folder = 'kept' } }; if ((@($r2.Data.Keys) -join ',') -ne 'Folder') { $bad += 'another page lost a key' }
if ($bad.Count) { 'BAD ' + ($bad -join '; ') } else { 'ALL' }
'@
    if ($o[-1] -ne 'ALL') { throw ($o -join ' | ') }
}
Check 'M15 item 2: (stand-in asserted active first) the pass code is kept in a DPAPI-sealed file, not in the environment: written, read back, sealed (not the text), this user only; the OLD variable, a stand-in file, is emptied of it when the new store is first written and its neighbour is left; a new code replaces the code' {
    if (-not $wrWin) { return }
    $sd = Join-Path $wrTmp 'store-probe'; [void](New-Item -ItemType Directory -Force $sd)
    $env1 = @{ CLIP_PLATFORM_TEST = '1'; CLIP_REMOTE_STORE_DIR = $sd; CLIP_KEYCHAIN_EXE = $wrStandIn; CLIP_KEYCHAIN_STATE = (Join-Path $sd 'ks.json'); CLIP_KEYCHAIN_LOG = (Join-Path $sd 'ks.log') }
    [IO.File]::WriteAllText((Join-Path $sd 'legacy-user-env.json'), '{"CLIPSTUDIO_REMOTE_CODE":"abcdefghjkmnpqrstuvwxyz2","SOME_OTHER_VARIABLE":"kept"}')
    $o = Invoke-WrProbe @'
. '@@PLATFORM@@'
'ACTIVE ' + (Test-ClipRemoteStandIn) + ' ' + (Test-ClipRemoteFileWay) + ' ' + (Test-ClipKeyEnvWay)
if (-not (Test-ClipRemoteStandIn)) { 'STOP the stand-in is not active'; exit 3 }
$f = Get-ClipRemoteStoreFile; 'FILE ' + $f + ' LEGACY ' + (Get-ClipRemoteLegacyFile)
'LEGACYBEFORE ' + (Get-ClipRemoteLegacy)
$c1 = Get-ClipRemoteCode
'SHAPE ' + (Test-ClipRemoteCodeShape $c1)
$raw = [IO.File]::ReadAllBytes($f); 'PLAIN ' + ([Text.Encoding]::ASCII.GetString($raw).Contains($c1))
'SAME ' + ((Get-ClipRemoteCode) -ceq $c1) + ' ' + ((Read-ClipRemoteSealed) -ceq $c1)
'LEGACYAFTER [' + (Get-ClipRemoteLegacy) + '] NEIGHBOUR ' + ([IO.File]::ReadAllText((Get-ClipRemoteLegacyFile)).Contains('SOME_OTHER_VARIABLE'))
$acl = Get-Acl -LiteralPath $f; 'ACL ' + @($acl.Access).Count + ' ' + $acl.AreAccessRulesProtected + ' ' + (@($acl.Access)[0].IdentityReference.Value -ieq [Security.Principal.WindowsIdentity]::GetCurrent().Name)
$c2 = Get-ClipRemoteCode -New; 'NEW ' + ($c2 -cne $c1) + ' ' + (Test-ClipRemoteCodeShape $c2) + ' ' + ((Read-ClipRemoteSealed) -ceq $c2)
'KS ' + (Test-Path -LiteralPath $env:CLIP_KEYCHAIN_LOG)
'PROCENV [' + [Environment]::GetEnvironmentVariable('CLIPSTUDIO_REMOTE_CODE', 'Process') + ']'
'@ $env1
    $t = $o -join ' | '
    foreach ($want in 'ACTIVE True True False', 'LEGACYBEFORE abcdefghjkmnpqrstuvwxyz2', 'SHAPE True', 'PLAIN False', 'SAME True True', 'LEGACYAFTER \[\] NEIGHBOUR True', 'ACL 1 True True', 'NEW True True True', 'KS False', 'PROCENV \[\]') { if ($t -notmatch $want) { throw "missing '$want' in: $t" } }
    if ($t -notmatch [regex]::Escape((Join-Path $sd 'remote-code.dat'))) { throw "the file is not in the stand-in folder: $t" }
}

# ---------- R15's fixes (each fails on 2ef9585) ----------
Check 'R15 fix 2: a server run for the tests may not reach the real user environment or the real code file: Remove-ClipRemoteLegacy refuses, the sealed file is not written, and a -Lan -TestHooks start without a stand-in store stops with one line' {
    $o = Invoke-WrProbe @'
if (-not (Get-Command Test-ClipRemoteRealForbidden -ErrorAction SilentlyContinue)) { 'MISSING'; exit 4 }
'FORBIDDEN ' + (Test-ClipRemoteRealForbidden)
'REMOVE ' + (Remove-ClipRemoteLegacy)
'LEGACY [' + (Get-ClipRemoteLegacy) + ']'
$w = 'none'; try { Write-ClipRemoteSealed 'abcdefghjkmnpqrstuvwxyz2' } catch { $w = 'threw' }; 'WRITE ' + $w
'ACTIVE ' + (Test-ClipRemoteTestStoreActive)
'@
    $t = $o -join ' | '
    if ($t -notmatch 'FORBIDDEN True' -or $t -notmatch 'REMOVE False' -or $t -notmatch 'LEGACY \[\]' -or $t -notmatch 'WRITE threw' -or $t -notmatch 'ACTIVE False') { throw $t }
    $r = Get-WrStartRefusal @('-TestHooks', '-Lan', '-LanAddress', '127.0.0.1') -NoStore
    if ($r.Out -match '^URL ' -or $r.Code -eq 0) { throw 'a test server started with no stand-in store' }
    if ($r.Err -notmatch 'stand-in pass-code store') { throw "no plain line: $($r.Err)" }
}
Check 'R15 fix 5: when a clip''s length is not known, another device''s still time is kept to 0..36000 seconds' {
    $o = Invoke-WrProbe @'
'AT ' + (Get-ClipRemoteStillAt 999999.0 $null) + ' ' + (Get-ClipRemoteStillAt 12.3 $null)
'@
    if (($o -join ' ') -notmatch 'AT 36000 12') { throw ($o -join ' | ') }
}
Check 'R15 fix 6: the -Lan help says the pass code and the session travel unencrypted over plain http on the Wi-Fi, so use it only on a trusted home network' {
    $h = [IO.File]::ReadAllText((Join-Path $root 'Serve-ClipStudio.ps1'))
    if ($h -notmatch 'UNENCRYPTED over plain http on the Wi-Fi' -or $h -notmatch 'trusted home network') { throw 'not said' }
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
    Check 'the keychain stand-in is what a Mac-way server below uses: Platform.ps1 is in its test mode in a child with that environment, and nothing is in it yet' {
        $probe = Join-Path $wrTmp 'ks-probe.ps1'
        [IO.File]::WriteAllText($probe, ". '$(Join-Path $root 'Platform.ps1')'`n'' + (Test-ClipKeychainTestMode) + ' ' + (Test-ClipKeyEnvWay) + ' ' + (Get-ClipKeychainTool)")
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = (Get-Process -Id $PID).Path; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true
        foreach ($k in $wrKsEnv.Keys) { $psi.EnvironmentVariables[$k] = [string]$wrKsEnv[$k] }
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$probe`""
        $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEnd().Trim(); [void]$p.WaitForExit(30000)
        if ($o -ne "True False $wrStandIn") { throw "got: $o" }
        if (Test-Path -LiteralPath $wrKsState) { throw 'the stand-in store is not empty' }
        if ($env:CLIP_KEYCHAIN_EXE -or $env:CLIP_REMOTE_STORE_DIR -or ([string]$env:CLIP_PLATFORM_TEST) -eq '1') { throw 'this process has a key store seam set' }
    }
    Check 'the servers below keep the pass code in the stand-in FILE store of this run (asserted in a child with their environment: the stand-in is active, it is the sealed-file way, the old variable is a stand-in file, the real environment way is off), and nothing is in it yet' {
        if (-not $wrWin) { return }
        $o = Invoke-WrProbe @'
. '@@PLATFORM@@'
'ACTIVE ' + (Test-ClipRemoteStandIn) + ' ' + (Test-ClipRemoteFileWay) + ' ' + (Test-ClipKeyEnvWay)
'FILE ' + (Get-ClipRemoteStoreFile) + ' LEGACY ' + (Get-ClipRemoteLegacyFile)
'@ $wrFileEnv
        $t = $o -join ' | '
        if ($t -notmatch 'ACTIVE True True False' -or $t -notmatch [regex]::Escape("FILE $wrStoreFile LEGACY $wrLegacyFile")) { throw "got: $t" }
        if (Test-Path -LiteralPath $wrStoreFile) { throw 'the stand-in store is not empty' }
    }
    if ($wrWin) { Set-WrLegacy }
    $wrPort = Get-WrFreePort
    $wrLanArgs = @('-TestHooks', '-Seam', "RemoteFrom=$wrFrom;FileOpsStub=$wrFileOps", '-Lan', '-LanAddress', '127.0.0.1', '-LanHosts', $wrLanName, '-Port', [string]$wrPort)
    $on = $null; $code = ''
    try {
        $on = Start-WrServer $wrLanArgs $wrMainEnv 1
        $code = Get-WrStoredCode
        Check 'ON: the pass code was kept the way this machine keeps it (a Windows PC: a DPAPI-sealed file for this user only, never the keychain stand-in or the environment; a Mac: the Keychain), has the shape, is not in the file as text, and the old variable''s stand-in was emptied of it and its neighbour left' {
            if ($code -cnotmatch '^[a-hj-km-np-z2-9]{24}$') { throw "the stored code has the wrong shape ($($code.Length) letters)" }
            if ($wrWin) {
                if (-not (Test-Path -LiteralPath $wrStoreFile)) { throw 'there is no sealed file' }
                if (Test-Path -LiteralPath $wrKsLog) { throw 'the keychain stand-in was asked: the code is not in the sealed file way' }
                if ([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($wrStoreFile)).Contains($code)) { throw 'the file holds the code as text' }
                $lg = [IO.File]::ReadAllText($wrLegacyFile); if ($lg.Contains('abcdefghjkmnpqrstuvwxyz2') -or $lg.Contains($wrCodeName)) { throw "the old variable was not removed: $lg" }
                if (-not $lg.Contains('SOME_OTHER_VARIABLE')) { throw 'its neighbour was removed too' }
                $acl = Get-Acl -LiteralPath $wrStoreFile; if (@($acl.Access).Count -ne 1 -or -not $acl.AreAccessRulesProtected) { throw "the file is not for this user only ($(@($acl.Access).Count) rights)" }
            } else {
                if (-not (Test-Path -LiteralPath $wrKsLog)) { throw 'the stand-in was never asked' }
                $kl = [IO.File]::ReadAllText($wrKsLog)
                if ($kl -notmatch "find-generic-password -s ClipStudio -a $wrCodeName" -or $kl -notmatch 'STDIN add-generic-password') { throw "the stand-in log: $kl" }
                if ($kl.Contains($code)) { throw 'the stand-in log holds the code' }
            }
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
        $rem = Get-WrRemoteSession $on $code $wrFrom $wrLanName
        Check 'ON + REMOTE + the code (under the PC''s network name): the page answers a redirect and sets a SESSION as the HttpOnly SameSite=Strict cookie (12 hours), and the pages, the scripts, the fonts and the lists answer with it' {
            if ($rem.SetCookie -notmatch 'HttpOnly' -or $rem.SetCookie -notmatch 'SameSite=Strict' -or $rem.SetCookie -cnotmatch 'cs_token=[0-9a-f]{64}' -or $rem.SetCookie -notmatch 'Max-Age=43200') { throw "cookie: $($rem.SetCookie)" }
            if ($rem.SetCookie.Contains($code)) { throw 'the cookie holds the pass code' }
            foreach ($p in '/api/shell', '/static/app.js', '/static/ui/ui.js', '/static/pages/library/page.js', '/static/fonts/BarlowCondensed-Regular.ttf', '/api/library/finished', '/api/preview', '/api/post', '/api/home', '/api/stages') {
                $r = Invoke-WrGet $on $rem $p; if ($r.Status -ne 200) { throw "$p answered $($r.Status): $($r.Text)" }
            }
            $r = Invoke-WrRaw $on.Port '/api/shell' @{ 'X-Clip-Token' = $rem.Token } 'GET' "127.0.0.1:$wrPort" $null $wrFrom; if ($r.Status -ne 200) { throw "the header way answered $($r.Status)" }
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
            $ksBefore = Get-WrHash $wrStoreFile; $setBefore = Get-WrHash $on.Settings; $kslBefore = Get-WrHash $wrLegacyFile; $kids = Get-WrChildCount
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
            if ((Get-WrHash $wrStoreFile) -ne $ksBefore -or (Get-WrHash $wrLegacyFile) -ne $kslBefore) { throw 'the key store was asked or changed' }
            if ((Get-WrHash $on.Settings) -ne $setBefore) { throw 'settings.json changed' }
            $k2 = Get-WrChildCount; if ($k2 -ne $kids) { throw "children: $kids before, $k2 after" }
            if ($on.Process.HasExited) { throw 'the server stopped' }
            $r = Invoke-WrGet $on $loc '/api/shell'; if ($r.Status -ne 200) { throw "the server does not answer the PC ($($r.Status))" }
            $lg = [IO.File]::ReadAllText($on.Log); if ($lg -notmatch 'POST refused \(501\): from another device') { throw 'the refusals are not logged' }
            if ($lg -match '/api/shell/quit|/api/home/key-save') { throw 'a refused request''s path is in the log' }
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
        Check 'M15 item 3 (live): a device without a session cannot write into the app''s log: 40 refused reads and writes with made-up paths leave no trace of those paths and at most two lines, while the PC''s own refusals are logged by path as before' {
            $mark = 'zzmarkerpath' + [Guid]::NewGuid().ToString('N').Substring(0, 6)
            $before = [IO.File]::ReadAllText($on.Log)
            for ($i = 0; $i -lt 20; $i++) {
                $r = Invoke-WrRaw $on.Port "/api/$mark/$i" @{} 'GET' '' $null $wrFrom; if ($r.Status -ne 403) { throw "a read answered $($r.Status)" }
                $r = Invoke-WrRaw $on.Port "/api/$mark/$i" @{ Origin = "http://127.0.0.1:$wrPort"; 'Content-Type' = 'application/json' } 'POST' '' '{}' $wrFrom; if ($r.Status -ne 403) { throw "a write answered $($r.Status)" }
            }
            $r = Invoke-WrRaw $on.Port "/api/$mark/local" @{ Origin = "http://127.0.0.1:$wrPort"; 'Content-Type' = 'application/json' } 'POST' '' '{}'      # the PC itself, no cookie
            $new = [IO.File]::ReadAllText($on.Log).Substring($before.Length)
            $theirs = @($new -split "`n" | Where-Object { $_ -match 'another device was refused' })
            if ($theirs.Count -gt 2) { throw "$($theirs.Count) lines about them" }
            if ($new -match "/api/$mark/\d") { throw "their paths are in the log: $new" }
            if ($new -notmatch "POST /api/$mark/local refused \(403\)") { throw "the PC's own refusal is no longer logged by path: $new" }
        }
        Check 'M15 item 4 (live): another device''s still at 2.2 and at 2.4 is the same picture (a whole second), 2.6 is another, and they are made in the remote cache folder, not the preview cache' {
            $dir = Join-Path $wrTempDir 'clip-review\preview\remote'; $local = Join-Path $wrTempDir 'clip-review\preview'
            $n0 = $(if (Test-Path -LiteralPath $dir) { @(Get-ChildItem -LiteralPath $dir -Filter *.jpg).Count } else { 0 })
            $l0 = $(if (Test-Path -LiteralPath $local) { @(Get-ChildItem -LiteralPath $local -Filter 'poster-*.jpg').Count } else { 0 })
            foreach ($at in '2.2', '2.4') { $r = Invoke-WrGet $on $rem "/media/still?path=$wrRelQ&at=$at"; if ($r.Status -ne 200) { throw "at $at answered $($r.Status)" } }
            $n1 = @(Get-ChildItem -LiteralPath $dir -Filter *.jpg).Count; if ($n1 -ne $n0 + 1) { throw "2.2 and 2.4 made $($n1 - $n0) pictures, not 1" }
            $r = Invoke-WrGet $on $rem "/media/still?path=$wrRelQ&at=2.6"; if ($r.Status -ne 200) { throw "at 2.6 answered $($r.Status)" }
            $n2 = @(Get-ChildItem -LiteralPath $dir -Filter *.jpg).Count; if ($n2 -ne $n1 + 1) { throw "2.6 made $($n2 - $n1) pictures, not 1" }
            $l1 = @(Get-ChildItem -LiteralPath $local -Filter 'poster-*.jpg').Count; if ($l1 -ne $l0) { throw 'a picture went into the preview cache' }
            $r = Invoke-WrGet $on $loc "/media/still?path=$wrRelQ&at=2.2"; if ($r.Status -ne 200) { throw "the PC's still answered $($r.Status)" }
            if (@(Get-ChildItem -LiteralPath $local -Filter 'poster-*.jpg').Count -ne $l0 + 1) { throw 'the PC''s own still (at 2.2, not rounded) is not made as before' }
        }
        Check 'M15 item 6 (live): another device with a session gets the 501 sentence for the chats, the documents, every job''s status and the seat layout; Home''s list comes without the recordings path, the log tail, the jobs and the seats' {
            foreach ($g in '/api/review/chat?path=x', '/api/library/chat?path=x', '/api/home/doc?which=rules', '/api/jobs', '/api/jobs/status?id=x', '/api/settings/seats') {
                $r = Invoke-WrGet $on $rem $g; if ($r.Status -ne 501 -or $r.Text -ne 'Not available from another device: this works only on the PC itself.') { throw "$g answered $($r.Status): $($r.Text)" }
            }
            $h = Invoke-WrGet $on $rem '/api/home'; if ($h.Status -ne 200) { throw "home answered $($h.Status)" }
            $j = $h.Text | ConvertFrom-Json; $names = @($j.PSObject.Properties.Name)
            foreach ($n in 'Folder', 'Activity', 'Jobs', 'Seats') { if ($names -contains $n) { throw "home still has $n" } }
            if ($names -notcontains 'Recordings' -or $names -notcontains 'Count') { throw "home lost what it should keep: $($names -join ',')" }
            if ($h.Text.Contains($script:wrRecs) -or $h.Text.Contains($script:wrRecs.Replace('\', '\\'))) { throw 'the recordings path is in the answer' }
            $own = Invoke-WrGet $on $loc '/api/home'; $oj = $own.Text | ConvertFrom-Json; foreach ($n in 'Folder', 'Activity', 'Jobs', 'Seats') { if (@($oj.PSObject.Properties.Name) -notcontains $n) { throw "the PC's own Home lost $n" } }
            foreach ($g in '/api/jobs', '/api/home/doc?which=rules') { $r = Invoke-WrGet $on $loc $g; if ($r.Status -ne 200) { throw "the PC's own $g answered $($r.Status)" } }
        }
        Check 'R15 fix 3 (live): a device WITH a session that is refused leaves no request path in the log: a 501 and a 403 are logged as "from another device" and nothing else' {
            $mark = 'zzsess' + [Guid]::NewGuid().ToString('N').Substring(0, 6)
            $b = [IO.File]::ReadAllText($on.Log)
            $r = Invoke-WrGet $on $rem "/api/$mark"; if ($r.Status -ne 501) { throw "a read answered $($r.Status)" }
            $r = Invoke-WrPost $on $rem '/api/shell/quit' '{}'; if ($r.Status -ne 501) { throw "a write answered $($r.Status)" }
            $r = Invoke-WrPost $on $rem '/api/library/seen' '{}' @{ Origin = 'http://other-pc.test' }; if ($r.Status -ne 403) { throw "a bad Origin answered $($r.Status)" }
            $new = [IO.File]::ReadAllText($on.Log).Substring($b.Length)
            if ($new -match $mark -or $new -match '/api/library/seen' -or $new -match '/api/shell/quit') { throw "a path is in the log: $new" }
            if ($new -notmatch 'GET refused \(501\): from another device' -or $new -notmatch 'POST refused \(501\): from another device' -or $new -notmatch 'POST refused \(403\): from another device') { throw "the lines: $new" }
        }
    } finally { Stop-WrServer $on }

    $on2 = $null
    try {
        $sealedBefore = Get-WrHash $wrStoreFile; if ($wrWin) { Set-WrLegacy }
        $on2 = Start-WrServer ($wrLanArgs + @('-ShowRemoteLink')) $wrMainEnv 2
        Check 'the pass code lasts between starts (a second start reads the same code back and makes none; a session of the first start is no longer valid: sessions are in memory only; an old variable that appears again is removed again), and only -ShowRemoteLink prints it, on the console, never in the log' {
            if (-not $code -or (Get-WrStoredCode) -cne $code) { throw 'the stored code changed' }
            if ($wrWin) {
                if ((Get-WrHash $wrStoreFile) -ne $sealedBefore) { throw 'the sealed file was written again' }
                $lg = [IO.File]::ReadAllText($wrLegacyFile); if ($lg.Contains($wrCodeName)) { throw "the old variable came back and stayed: $lg" }
            } else { $adds = @([IO.File]::ReadAllLines($wrKsLog) | Where-Object { $_ -match 'add-generic-password' }).Count; if ($adds -ne 1) { throw "$adds codes were saved" } }
            $link = [string]$on2.Lines[1]; if ($link -cne "The link for another device (keep it private): http://${wrLanName}:$wrPort/?t=$code") { throw "the link line: $link" }
            $r = Invoke-WrRaw $on2.Port '/api/shell' @{ Cookie = $rem.Cookie } 'GET' "${wrLanName}:$wrPort" $null $wrFrom; if ($r.Status -ne 403) { throw "the first start's session answered $($r.Status)" }
            $s2 = Get-WrRemoteSession $on2 $code $wrFrom $wrLanName; $r = Invoke-WrGet $on2 $s2 '/api/shell'; if ($r.Status -ne 200) { throw "the kept code answered $($r.Status)" }
        }
    } finally { Stop-WrServer $on2 }

    # ---------- M15: the sessions, the wrong tries and the new code, on servers of their own ----------
    $sh = $null
    try {
        $shErr = ''; try { $sh = Start-WrServer (Get-WrLanArgs 'RemoteSessionSec=3;RemoteLockSec=3' @() "$wrFrom,127.0.0.3") $wrMainEnv 1 } catch { $shErr = $_.Exception.Message }      # a build without these seams cannot start: its checks below then fail, they do not vanish
        $shCode = Get-WrStoredCode
        $shHost = $(if ($sh) { "${wrLanName}:$($sh.Port)" } else { '' })
        Check 'M15 item 1 (live): the pass code is exchanged ONCE: ?t=<code> answers a redirect to the same address without t and sets a random session cookie (HttpOnly, SameSite=Strict, the session''s life), never the code; the code is no cookie and no header; the session is' {
            if (-not $sh) { throw "the server did not start with the test seams: $shErr" }
            $a = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null $wrFrom
            if ($a.Status -ne 302) { throw "the exchange answered $($a.Status), not 302" }
            if (($a.Headers['location'] -join '') -ne '/') { throw "it redirected to '$($a.Headers['location'] -join '')'" }
            $ck = ($a.Headers['set-cookie'] -join ' | ')
            if ($ck -cnotmatch '^cs_token=[0-9a-f]{64}; Path=/; HttpOnly; SameSite=Strict; Max-Age=3$') { throw "the cookie: $ck" }
            if ($ck.Contains($shCode)) { throw 'the code is in the cookie' }
            $b = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null $wrFrom
            if (($b.Headers['set-cookie'] -join '') -eq $ck) { throw 'two exchanges gave the same session' }
            $tok = [regex]::Match($ck, 'cs_token=([0-9a-f]{64})').Groups[1].Value
            $r = Invoke-WrRaw $sh.Port '/api/shell' @{ Cookie = "cs_token=$tok" } 'GET' $shHost $null $wrFrom; if ($r.Status -ne 200) { throw "the session cookie answered $($r.Status)" }
            $r = Invoke-WrRaw $sh.Port '/api/shell' @{ 'X-Clip-Token' = $tok } 'GET' $shHost $null $wrFrom; if ($r.Status -ne 200) { throw "the session as a header answered $($r.Status)" }
            $r = Invoke-WrRaw $sh.Port '/api/shell' @{ Cookie = "cs_token=$shCode" } 'GET' $shHost $null $wrFrom; if ($r.Status -ne 403) { throw "the CODE as a cookie answered $($r.Status)" }
            $r = Invoke-WrRaw $sh.Port '/api/shell' @{ 'X-Clip-Token' = $shCode } 'GET' $shHost $null $wrFrom; if ($r.Status -ne 403) { throw "the CODE as a header answered $($r.Status)" }
            $r = Invoke-WrRaw $sh.Port '/' @{ Cookie = "cs_token=$tok" } 'GET' $shHost $null $wrFrom; if ($r.Status -ne 200 -or $r.Headers.ContainsKey('set-cookie')) { throw "the page with a session answered $($r.Status) / set a cookie" }
            $r = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null ''; if ($r.Status -ne 403) { throw "the pass code opened the page for the PC ($($r.Status))" }
        }
        Check 'M15 item 5 (live): after 10 wrong codes from one address that address is answered 429 (with Retry-After) even with the right code, another address is not, and when the wait ends the right code works' {
            if (-not $sh) { throw "the server did not start with the test seams: $shErr" }
            $w = '?t=abcdefghjkmnpqrstuvwxyz3'
            for ($i = 1; $i -le 10; $i++) { $r = Invoke-WrRaw $sh.Port "/$w" @{} 'GET' $shHost $null '127.0.0.3'; if ($r.Status -ne 403) { throw "wrong try $i answered $($r.Status)" } }
            $r = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null '127.0.0.3'
            if ($r.Status -ne 429) { throw "the right code after 10 wrong ones answered $($r.Status)" }
            if ($r.Headers.ContainsKey('set-cookie')) { throw 'a cookie was set while it waited' }
            if (-not $r.Headers.ContainsKey('retry-after') -or [int]($r.Headers['retry-after'] -join '') -gt 3) { throw "retry-after: $($r.Headers['retry-after'])" }
            $o = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null $wrFrom; if ($o.Status -ne 302) { throw "another address answered $($o.Status)" }
            $l = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' ($shHost) $null ''; if ($l.Status -ne 403) { throw "the PC answered $($l.Status)" }
            Start-Sleep -Milliseconds 3600
            $r = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null '127.0.0.3'; if ($r.Status -ne 302) { throw "after the wait the right code answered $($r.Status)" }
            for ($k = 1; $k -le 2; $k++) { for ($i = 1; $i -le 9; $i++) { [void](Invoke-WrRaw $sh.Port "/$w" @{} 'GET' $shHost $null '127.0.0.3') }; $r = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null '127.0.0.3'; if ($r.Status -ne 302) { throw "9 wrong and the right code (round $k) answered $($r.Status): the right code did not clear the count" } }
        }
        Check 'M15 item 1 (live): a session ends at its time (3 s here, 12 h without the test seam): the cookie then gets the same 403 as none' {
            if (-not $sh) { throw "the server did not start with the test seams: $shErr" }
            $a = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{} 'GET' $shHost $null $wrFrom
            $tok = [regex]::Match(($a.Headers['set-cookie'] -join ' '), 'cs_token=([0-9a-f]{64})').Groups[1].Value
            $r = Invoke-WrRaw $sh.Port '/api/shell' @{ Cookie = "cs_token=$tok" } 'GET' $shHost $null $wrFrom; if ($r.Status -ne 200) { throw "at once: $($r.Status)" }
            Start-Sleep -Milliseconds 3600
            $r = Invoke-WrRaw $sh.Port '/api/shell' @{ Cookie = "cs_token=$tok" } 'GET' $shHost $null $wrFrom; if ($r.Status -ne 403 -or $r.Text -cne $script:wrOffRefusal) { throw "after its time: $($r.Status) $($r.Text)" }
        }
        Check 'R15 fix 4 (live): a stale or unknown session cookie alone is only a 403 and is NOT counted as a wrong try: 12 of them do not lock the address, and the right code still works' {
            if (-not $sh) { throw "the server did not start with the test seams: $shErr" }
            for ($i = 1; $i -le 12; $i++) { $r = Invoke-WrRaw $sh.Port '/api/shell' @{ Cookie = ('cs_token=' + ('ab' * 32)) } 'GET' $shHost $null '127.0.0.3'; if ($r.Status -ne 403) { throw "stale cookie $i answered $($r.Status)" } }
            $r = Invoke-WrRaw $sh.Port ('/?t=' + $shCode) @{ Cookie = ('cs_token=' + ('ab' * 32)) } 'GET' $shHost $null '127.0.0.3'; if ($r.Status -ne 302) { throw "the right code after 12 stale cookies answered $($r.Status)" }
        }
    } finally { Stop-WrServer $sh }

    $nc = $null
    try {
        $codeBefore = Get-WrStoredCode
        $ncErr = ''; try { $nc = Start-WrServer (Get-WrLanArgs '' @('-NewRemoteCode')) $wrMainEnv 1 } catch { $ncErr = $_.Exception.Message }
        $codeNow = Get-WrStoredCode
        Check 'M15 item 1: -NewRemoteCode makes a new pass code: the old one no longer opens anything, the new one does (and a restart has already ended every session: they are in memory only)' {
            if (-not $nc) { throw "the server did not start with -NewRemoteCode: $ncErr" }
            if (-not $codeBefore -or -not $codeNow -or $codeNow -ceq $codeBefore) { throw 'the code did not change' }
            $r = Invoke-WrRaw $nc.Port ('/?t=' + $codeBefore) @{} 'GET' "${wrLanName}:$($nc.Port)" $null $wrFrom; if ($r.Status -ne 403) { throw "the old code answered $($r.Status)" }
            $r = Invoke-WrRaw $nc.Port '/api/shell' @{ Cookie = $rem.Cookie } 'GET' "${wrLanName}:$($nc.Port)" $null $wrFrom; if ($r.Status -ne 403) { throw "an old session answered $($r.Status)" }
            $s = Get-WrRemoteSession $nc $codeNow $wrFrom $wrLanName; $r = Invoke-WrGet $nc $s '/api/shell'; if ($r.Status -ne 200) { throw "the new code answered $($r.Status)" }
        }
    } finally { Stop-WrServer $nc }

    $mac = $null
    try {
        $hashBefore = Get-WrHash $wrStoreFile; $ksLogBefore = $(if (Test-Path -LiteralPath $wrKsLog) { [IO.File]::ReadAllText($wrKsLog) } else { '' })
        $mac = Start-WrServer (Get-WrLanArgs) $wrKsEnv 1
        $macCode = Get-WrKeychainCode; if ($macCode -and -not $wrCodes.Contains($macCode)) { [void]$wrCodes.Add($macCode) }
        Check 'M15 item 2: the Mac way is as it was: with only the keychain stand-in the code is kept through it (its log shows the server asking, and the text of the code is not in the log), a session opens with it, and the sealed file is not touched' {
            if (-not (Test-Path -LiteralPath $wrKsLog)) { throw 'the stand-in was never asked' }
            $kl = [IO.File]::ReadAllText($wrKsLog); if ($kl -notmatch "find-generic-password -s ClipStudio -a $wrCodeName" -or $kl -notmatch 'STDIN add-generic-password') { throw "the stand-in log: $kl" }
            if ($macCode -cnotmatch '^[a-hj-km-np-z2-9]{24}$' -or $kl.Contains($macCode)) { throw 'the code has the wrong shape or is in the log' }
            $s = Get-WrRemoteSession $mac $macCode $wrFrom $wrLanName; $r = Invoke-WrGet $mac $s '/api/shell'; if ($r.Status -ne 200) { throw "a session answered $($r.Status)" }
            if ((Get-WrHash $wrStoreFile) -ne $hashBefore) { throw 'the sealed file changed' }
        }
    } finally { Stop-WrServer $mac }

    Check 'the pass code never appeared in an answer''s body or headers (the Set-Cookie of the exchange included: it holds a session, never the code), nor in a log, nor in the sealed file, nor on a console line but -ShowRemoteLink''s' {
        if (-not $code) { throw 'no code to look for' }
        [void](Get-WrStoredCode); if ($macCode -and -not $wrCodes.Contains($macCode)) { [void]$wrCodes.Add($macCode) }
        foreach ($c in $wrCodes) {
            foreach ($x in $wrSaw) {
                if ($x.Text.Contains($c)) { throw "the body of $($x.Path) holds a code" }
                if ($x.Head.Contains($c)) { throw "a header of $($x.Path) holds a code" }
                if ($x.Cookie.Contains($c)) { throw "a cookie set by $($x.Path) holds a code" }
            }
            foreach ($f in @(Get-ChildItem -LiteralPath $wrTmp -Filter 'log-*.log' -File) + @(Get-Item -LiteralPath (Join-Path $root 'errors.log') -ErrorAction SilentlyContinue) + @(Get-Item -LiteralPath $wrKsLog -ErrorAction SilentlyContinue)) {
                if ($f -and [IO.File]::ReadAllText($f.FullName).Contains($c)) { throw "$($f.Name) holds a code" }
            }
            if ((Test-Path -LiteralPath $wrStoreFile) -and [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($wrStoreFile)).Contains($c)) { throw 'the sealed file holds a code as text' }
        }
        if ([string]$on.Lines[0] -match [regex]::Escape($code)) { throw 'the start line holds the code' }
    }
}
Check 'the real user variable of the old pass-code store is exactly as it was before the run (READ only here, never written by a test)' {
    if ([Environment]::GetEnvironmentVariable($wrCodeName, 'User') -ne $wrUserCodeBefore) { throw 'it changed' }
}
foreach ($n in $wrNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wrTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wrAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
