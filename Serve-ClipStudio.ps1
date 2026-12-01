# Clip Studio's screens as a local web page, served by the PowerShell engine (the Mac build; route 3, proof 11-28, framework 11-28). Nothing is installed: the page is plain
# HTML, CSS and JavaScript in Web\, its two typefaces come from Fonts\, and every number it shows is read from the engine through a page's route file in Routes\.
#   /                    the shell page (the folding glass menu; each page's own files are loaded on its first visit from /static/pages/<name>/)
#   /static/...          Web\ (css, js), Web\img (.jpg) and /static/fonts/... (Fonts\)
#   /api/<page>[/...]    what Routes\<page>.ps1 registers (GET reads; POST is an action, guarded: see Serve-Core.ps1 Test-ClipWriteGuard)
#   /media/clip, /media/still   ?path=<a finished clip under the recordings folder>: the file with HTTP Range (206), and one decoded frame
# This file is only the server's body: the listener, a small pool of worker runspaces (so a video being read never holds up a status poll), one running copy per instance
# name, and a clean stop. Everything a request goes through is in Serve-Core.ps1, which each worker loads once.
# Safety: it listens on 127.0.0.1 only (unless started with -Lan, below), on a free port; a new random token each start is required on every request (the first page load carries it in ?t=, which sets an
# HttpOnly SameSite=Strict cookie); the Host header must name this server; no CORS header is ever sent; files are served only from Web\, Fonts\ and the finished clips.
# It runs under Windows PowerShell 5.1 and PowerShell 7 and makes no Windows-only call of its own (no window toolkit, no system DLL calls; paths by Join-Path, temp by GetTempPath).
#   Serve-ClipStudio.ps1 [-Port 0] [-Recordings <folder>] [-PrintUrl] [-Once <n>] [-TestHooks] [-Workers 6] [-Instance main] [-SettingsFile f] [-SeenFile f] [-LogFile f]
#     -PrintUrl   prints one line "URL <address with the token>" first (a script reads it; nothing opens a browser). A second start of the same instance prints
#                 "RUNNING <the first one's address>" and ends at once, starting nothing.
#                 Then, once, only if ffmpeg or ffprobe is not found where the engine looks (Common.ps1 Get-ClipFfmpeg; ffprobe beside it): one line "Missing tool: ..." in plain
#                 words, naming where it looked (Serve-Core.ps1 Get-ClipToolsMissingLine). Nothing is printed when both are there and an ffmpeg found can draw text (M32).
#     -Once n     serves n requests, then stops (the tests)
#     -TestHooks  also serves Web\test\ and the demo page, loads Routes\test.ps1, and accepts the probe's report at /api/probe-report (the measurements; never in normal use)
#     -Workers n  how many requests are answered at the same time (1 = one at a time, as the proof did)
#     -Instance   the name of the one-running-copy check (the tests give each server its own); its address is kept in <temp>\clipstudio-web-<name>.json while it runs
#     -SettingsFile / -SeenFile / -LogFile   point the engine's settings.json, seen-clips.json and the app's log elsewhere (the tests; normal use leaves them as the app has them)
#     -Seam Name=Value[;Name=Value...]   TEST ONLY (refused without -TestHooks): the one place a test points a route at its own files (Get-ClipSeam in Serve-Core.ps1).
#                 Names: FeedbackDir, BrandFile, SeatsFile, SocialsFile, PostQueueFile, PostDraftsFile, PostedLogFile, SoundsDir, UploadDir, ChatDir, ResolveStub, and
#                 StandIn=<Script.ps1>><Tests/Stand-In.ps1> (any number: the stand-in runs in that script's place). BrandFile, SeatsFile and SocialsFile also set the
#                 engine's own seams (CLIP_BRAND_FILE, CLIP_SEATS_FILE, CLIP_SOCIALS_FILE) before it loads, so the engine and every child read the same file.
#                 FileOpsStub=<log file> sets CLIP_FILEOPS_STUB (Platform.ps1: bin / show / open folder are recorded, never done) and Platform=mac|windows sets
#                 CLIP_PLATFORM_TEST=1 and CLIP_PLATFORM (Platform.ps1's pretend machine), both before the engine loads, so every child inherits them.
#                 FeedbackDir, ChatDir, SoundsDir, PostQueueFile, PostDraftsFile, PostedLogFile (and -SeenFile) set the engine's CLIP_FEEDBACK_DIR, CLIP_CHAT_DIR,
#                 CLIP_SOUNDS_DIR, CLIP_POST*_FILE (and CLIP_SEEN_FILE) the same way. CLIP_WORK_DIR, CLIP_CACHE_DIR, CLIP_JOBS_DIR have no seam: a test sets them itself and the server and its children inherit them.
#                 RemoteFrom=127.x.y.z[,127.x.y.z] (loopback addresses other than 127.0.0.1): a connection from one of them counts as another device (Remote-View.ps1), so the
#                 remote viewer is tested with no network. RemoteSessionSec=n and RemoteLockSec=n shorten a session's life and the wait after 10 wrong tries.
#   THE REMOTE VIEWER, OFF unless -Lan is given (M8, 11-29). Without -Lan nothing below applies: 127.0.0.1 only, a free port and a new token each start, as above.
#     -Lan -LanAddress <this PC's IPv4 address on the home network> [-LanHosts <the PC's network names>] [-Port n] [-ShowRemoteLink]
#                 also listens on that address, on a FIXED port (-Port, else 8642), and accepts the listed names and the address in the Host and Origin checks (still an
#                 allow-list). Another device (a request whose connection does not come from this PC itself) must present the PASS CODE (made once, kept between starts
#                 in the engine's key store, Platform.ps1 Save-AiKey / Get-AiKey, name CLIPSTUDIO_REMOTE_CODE) the way the PC's browser presents the token: ?t=<code> once,
#                 then the cookie. It may only list, read, play, mark watched and Ready to post (Remote-View.ps1's allow-list); everything else answers 501 "Not available
#                 from another device". One line says where it can be reached from; the code is never printed (unless -ShowRemoteLink), logged or sent to a page.
#                 On Windows a non-loopback address needs a one-time URL reservation and a firewall rule made by an administrator: nothing here makes either.
#     -ShowRemoteLink  also prints the other devices' link WITH the pass code, once, on this console only (never in the log): for him to open it on his Mac once.
#     -NewRemoteCode   makes a NEW pass code now (the old one stops working; every session ends with this restart). With -Lan only.
#                 The pass code is exchanged once, at ?t=<code> on the page's address, for a random session (a cookie, HttpOnly, SameSite=Strict, 12 hours, kept in the server's
#                 memory only); the code is never a cookie. 10 wrong tries from one address make that address wait 60 seconds. On Windows the code is kept in a file only this
#                 user can open (DPAPI, under %LOCALAPPDATA%\ClipStudio), never in an environment variable; a Mac keeps it in the Keychain. -LanAddress must be on the home network:
#                 10.x.x.x, 172.16-31.x.x, 192.168.x.x or 100.64-127.x.x; anything else stops the start.
#                 The pass code and the session travel UNENCRYPTED over plain http on the Wi-Fi, so anyone on that Wi-Fi who watches the traffic can see them: use it only on a trusted home network.
#                 NEVER point a proxy (Tailscale serve, a tunnel, a reverse proxy) at this port: a proxy reaches this port from this PC itself, so every device behind it would
#                 look like the PC and skip the pass code and every limit the remote viewer has.
# ASCII-only source.
param([int]$Port = 0, [string]$Recordings = '', [switch]$PrintUrl, [int]$Once = 0, [switch]$TestHooks, [int]$Workers = 6, [string]$Instance = 'main',
      [string]$SettingsFile = '', [string]$SeenFile = '', [string]$LogFile = '', [string[]]$Seam = @(),
      [switch]$Lan, [string]$LanAddress = '', [string[]]$LanHosts = @(), [switch]$ShowRemoteLink, [switch]$NewRemoteCode)

$ErrorActionPreference = 'Stop'
if ($Recordings) { $env:CLIPSTUDIO_RECORDINGS = $Recordings }
if (-not $env:TEMP) { $env:TEMP = [IO.Path]::GetTempPath() }
if ($Instance -cnotmatch '^[A-Za-z0-9-]{1,48}$') { throw "-Instance '$Instance': letters, digits and dashes only" }
$Workers = [Math]::Max(1, [Math]::Min(16, $Workers))
# The test seams: Name=Value, split on ';' (a command line gives one string), each name on the allow-list, and only with -TestHooks.
$seams = @{}
$seamNames = 'FeedbackDir', 'BrandFile', 'SeatsFile', 'SocialsFile', 'PostQueueFile', 'PostDraftsFile', 'PostedLogFile', 'SoundsDir', 'UploadDir', 'ChatDir', 'ResolveStub', 'FinishDir', 'StandIn', 'FileOpsStub', 'Platform', 'RemoteFrom', 'RemoteSessionSec', 'RemoteLockSec'
foreach ($one in @($Seam | ForEach-Object { ([string]$_).Split(';') } | Where-Object { $_.Trim() })) {
    if (-not $TestHooks) { throw '-Seam is for the tests and needs -TestHooks' }
    $ix = $one.IndexOf('='); if ($ix -lt 1) { throw "-Seam '$one': Name=Value" }
    $nm = $one.Substring(0, $ix).Trim(); $val = $one.Substring($ix + 1).Trim()
    if ($nm -notin $seamNames) { throw "-Seam: '$nm' is not a seam ($($seamNames -join ', '))" }
    if ($nm -eq 'StandIn') { $gt = $val.IndexOf('>'); if ($gt -lt 1) { throw "-Seam StandIn=<Script.ps1>><Tests/Stand-In.ps1>" }; $seams['StandIn:' + ($val.Substring(0, $gt).Trim() -replace '\\', '/').ToLower()] = $val.Substring($gt + 1).Trim() }
    else { $seams[$nm] = $val }
}
if ($seams['BrandFile']) { $env:CLIP_BRAND_FILE = $seams['BrandFile'] }
if ($seams['SeatsFile']) { $env:CLIP_SEATS_FILE = $seams['SeatsFile'] }
if ($seams['SocialsFile']) { $env:CLIP_SOCIALS_FILE = $seams['SocialsFile'] }
if ($seams['FileOpsStub']) { $env:CLIP_FILEOPS_STUB = $seams['FileOpsStub'] }
# the engine's own file seams, so every child the server starts reads the test's files too (P2, P8, P11 asked): -SeenFile, and the seams of the same meaning
if ($SeenFile) { $env:CLIP_SEEN_FILE = $SeenFile }
if ($seams['FeedbackDir']) { $env:CLIP_FEEDBACK_DIR = $seams['FeedbackDir'] }
if ($seams['ChatDir']) { $env:CLIP_CHAT_DIR = $seams['ChatDir'] }
if ($seams['SoundsDir']) { $env:CLIP_SOUNDS_DIR = $seams['SoundsDir'] }
if ($seams['PostQueueFile']) { $env:CLIP_POSTQUEUE_FILE = $seams['PostQueueFile'] }
if ($seams['PostDraftsFile']) { $env:CLIP_POSTDRAFTS_FILE = $seams['PostDraftsFile'] }
if ($seams['PostedLogFile']) { $env:CLIP_POSTEDLOG_FILE = $seams['PostedLogFile'] }
if ($seams['Platform']) { if ($seams['Platform'] -cnotin 'mac', 'windows') { throw "-Seam Platform=mac|windows" }; $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = $seams['Platform'] }
if ($seams['RemoteFrom']) { foreach ($one in $seams['RemoteFrom'].Split(',')) { $one = $one.Trim(); if ($one -cnotmatch '^127\.(25[0-5]|2[0-4]\d|1?\d?\d)\.(25[0-5]|2[0-4]\d|1?\d?\d)\.(25[0-5]|2[0-4]\d|1?\d?\d)$' -or $one -eq '127.0.0.1') { throw '-Seam RemoteFrom=127.x.y.z[,127.x.y.z] (loopback addresses other than 127.0.0.1)' } } }
foreach ($sn in 'RemoteSessionSec', 'RemoteLockSec') { if ($seams[$sn] -and $seams[$sn] -cnotmatch '^[1-9]\d{0,6}$') { throw "-Seam ${sn}=<whole seconds>" } }

# ---------- the remote viewer: off unless -Lan ----------
$lanNames = @()
if (-not $Lan -and ($LanAddress -or @($LanHosts).Count -or $ShowRemoteLink -or $NewRemoteCode)) { throw '-LanAddress, -LanHosts, -ShowRemoteLink and -NewRemoteCode are parts of -Lan, which was not given' }
if ($Lan) {
    . (Join-Path $PSScriptRoot 'Remote-View.ps1')      # only its functions and constants are used here (the address check); Serve-Core.ps1 loads it again for the server
    if ($LanAddress -eq '0.0.0.0' -or $LanAddress -eq '255.255.255.255') { throw "-LanAddress $LanAddress is every address or none: name this PC's own address" }
    if ($TestHooks -and -not (Test-ClipRemoteTestStoreActive)) { throw '-Lan with -TestHooks needs a stand-in pass-code store (CLIP_PLATFORM_TEST=1 with CLIP_REMOTE_STORE_DIR or CLIP_KEYCHAIN_EXE): a test server never uses the real user environment.' }
    $lanWhy = Test-ClipLanAddress $LanAddress ([bool]$TestHooks)      # home-network ranges only; 127.0.0.1 only for the tests (-TestHooks)
    if ($lanWhy) { throw $lanWhy }
    $lanNames = @($LanAddress)
    foreach ($h in @($LanHosts | ForEach-Object { ([string]$_).Split(',') } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })) {
        if ($h.Length -gt 253 -or $h -cnotmatch '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$') { throw "-LanHosts: '$h' is not a network name (letters, digits, dashes and dots; no wildcard)" }
        if ($lanNames -notcontains $h) { $lanNames += $h }
    }
    if ($Port -le 0) { $Port = 8642 }      # a fixed port, so the address his Mac keeps stays the same
}

# ---------- one running copy per instance ----------
# A lock file held open (no sharing) for the server's whole life, beside it a small JSON with the address. A second start cannot open the lock: it prints the first one's
# address and ends. If the first one died without cleaning up, its lock file is no longer held, so the second simply takes it over.
$tmp = [IO.Path]::GetTempPath()
$lockPath = Join-Path $tmp "clipstudio-web-$Instance.lock"
$infoPath = Join-Path $tmp "clipstudio-web-$Instance.json"
$lock = $null
try { $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch { $lock = $null }
if (-not $lock) {
    $first = $null
    for ($i = 0; $i -lt 100 -and -not $first; $i++) {      # the first one may be starting right now: its address is written once it listens
        try { if (Test-Path -LiteralPath $infoPath) { $first = ([IO.File]::ReadAllText($infoPath) | ConvertFrom-Json).Url } } catch { $first = $null }
        if (-not $first) { Start-Sleep -Milliseconds 100 }
    }
    [Console]::Out.WriteLine("RUNNING $first"); [Console]::Out.Flush()
    exit 0
}
# M17 item 10 (M20): this start holds the lock now. An address file still beside it was left by a server that was killed (it could not clean up): when the process it
# names is not a running Clip Studio server of this name (its command line is read, as Start-ClipStudioWeb.command's is_our_server does), the file is removed first,
# so a second start never reads the dead address while this one boots, and this start goes on. The command line is Platform.ps1's Get-ClipProcessCommandLine (Windows or /bin/ps).
function Test-ClipServeProcessIsOurs([int]$ProcessId, [string]$Name) {
    $c = Get-ClipProcessCommandLine $ProcessId      # Platform.ps1: Win32_Process on Windows, /bin/ps elsewhere (the server makes no Windows-only call of its own)
    if ($c -notmatch '(?i)Serve-ClipStudio\.ps1') { return $false }
    if ($c -match '(?i)-Instance\s+"?([A-Za-z0-9-]+)') { return ($Matches[1] -ceq $Name) }
    return ($Name -ceq 'main')      # no -Instance on its command line: the default name
}
if (Test-Path -LiteralPath $infoPath) {
    if (-not (Get-Command Get-ClipProcessCommandLine -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Platform.ps1') }      # only when there is a file to judge; the engine loads it again later
    $leftPid = 0; try { $leftPid = [int](([IO.File]::ReadAllText($infoPath) | ConvertFrom-Json).Pid) } catch { $leftPid = 0 }
    if (-not (Test-ClipServeProcessIsOurs $leftPid $Instance)) { try { [IO.File]::Delete($infoPath) } catch { } }
}

# ---------- what every worker shares ----------
$ClipShared = [hashtable]::Synchronized(@{
    Root = $PSScriptRoot; Boot = (Join-Path $PSScriptRoot 'Serve-Core.ps1'); TestHooks = [bool]$TestHooks
    Forms = [hashtable]::Synchronized(@{}); Jobs = [hashtable]::Synchronized(@{}); Lock = (New-Object Object); Stop = $false
    LogFile = $(if ($LogFile) { $LogFile } else { Join-Path $PSScriptRoot 'ClipHotkeys.log' })
    SettingsFile = $SettingsFile; SeenFile = $SeenFile; HostExe = (Get-Process -Id $PID).Path; Instance = $Instance; Seams = [hashtable]::Synchronized($seams)
    Lan = [bool]$Lan; RemoteCode = ''
    Sessions = [hashtable]::Synchronized(@{}); RemoteWrong = [hashtable]::Synchronized(@{}); RemoteDenied = [hashtable]::Synchronized(@{ Count = 0; Total = 0; Last = [DateTime]::MinValue })
    RemoteLock = (New-Object Object); RemoteFfLock = (New-Object Object)
})

$listener = $null; $pool = $null; $busy = New-Object Collections.ArrayList
try {
    # The main thread loads the framework and every route file first: a broken route file (or two that claim one path) stops the start here, with its message.
    . $ClipShared.Boot
    $ClipShared.Token = New-ClipToken
    if ($Lan) { $ClipShared.RemoteCode = $(if ($NewRemoteCode) { Get-ClipRemoteCode -New } else { Get-ClipRemoteCode }) }      # Remote-View.ps1: made once, kept (a sealed file on Windows, the Keychain on a Mac); a code that cannot be kept stops the start
    for ($try = 0; $try -lt 5 -and -not $listener; $try++) {
        $p = $(if ($Port -gt 0) { $Port } else { $t = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $t.Start(); try { ([Net.IPEndPoint]$t.LocalEndpoint).Port } finally { $t.Stop() } })
        $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://127.0.0.1:$p/")
        if ($Lan -and $LanAddress -ne '127.0.0.1') { $l.Prefixes.Add("http://${LanAddress}:$p/") }      # -Lan only: this PC's address on the home network (the tests give 127.0.0.1)
        try { $l.Start(); $listener = $l; $Port = $p } catch { $l.Close(); if ($Port -gt 0) { throw } }      # a port he named is used or nothing; a free one is tried again if another program took it first
    }
    if (-not $listener) { throw 'no free port on 127.0.0.1 could be opened' }
    $ClipShared.Port = $Port
    $ClipShared.AllowedHosts = @("127.0.0.1:$Port", "localhost:$Port")
    $ClipShared.AllowedOrigins = @("http://127.0.0.1:$Port", "http://localhost:$Port")
    foreach ($n in $lanNames) { if ($ClipShared.AllowedHosts -notcontains "${n}:$Port") { $ClipShared.AllowedHosts += "${n}:$Port"; $ClipShared.AllowedOrigins += "http://${n}:$Port" } }
    $url = "http://127.0.0.1:$Port/?t=$($ClipShared.Token)"

    # The workers: a runspace pool; each runspace loads Serve-Core.ps1 on its first request and keeps it.
    $iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry 'ClipShared', $ClipShared, 'what the server shares with its workers'))
    $iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry 'ErrorActionPreference', 'Stop', ''))
    $pool = [Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $Workers, $iss, $Host); $pool.Open()
    $work = @'
param($ctx)
if (-not (Get-Command Invoke-ClipServe -ErrorAction SilentlyContinue)) {
    try { . $ClipShared.Boot } catch { try { $ctx.Response.StatusCode = 500; $ctx.Response.Close() } catch { }; throw }
}
Invoke-ClipServe $ctx
'@

    # A tool the app cannot do without is missing here (ffmpeg, ffprobe): worked out once, before the address, so /api/shell can send it to the pages (M22) from the first request
    $toolsLine = ''; try { $toolsLine = [string](Get-ClipToolsMissingLine) } catch { Add-SilentError $_ }
    $ClipShared.ToolsMissing = $toolsLine
    # The code's version (M22): VERSION and the commit, read once now; in the one-copy file and in /api/shell, so a start can tell an engine left from older code
    $ClipShared.Version = ''; try { $ClipShared.Version = [string](Get-ClipCodeVersion $PSScriptRoot) } catch { Add-SilentError $_ }
    try { [IO.File]::WriteAllText($infoPath, ([ordered]@{ Url = $url; Pid = $PID; Port = $Port; Started = (Get-Date).ToString('s'); Version = [string]$ClipShared.Version } | ConvertTo-Json -Compress)) } catch { Add-SilentError $_ }
    if ($PrintUrl) { [Console]::Out.WriteLine("URL $url"); [Console]::Out.Flush() }
    Write-ClipLog "web server started on 127.0.0.1:$Port ($Workers at a time, PowerShell $($PSVersionTable.PSVersion))$(if ($seams.Count) { '; test seams: ' + ((@($seams.Keys) | Sort-Object) -join ', ') })"
    if ($Lan) {      # one plain line (and the same in the log), only with -Lan; the pass code is in neither
        $lanLine = "Other devices on this network can reach Clip Studio at $((@($lanNames) | ForEach-Object { "http://${_}:$Port/" }) -join ', ') with the pass code; they can look, play, mark watched and Ready to post, nothing more."
        [Console]::Out.WriteLine($lanLine); [Console]::Out.Flush(); Write-ClipLog $lanLine
        if ($ShowRemoteLink) { [Console]::Out.WriteLine("The link for another device (keep it private): http://$(@($lanNames)[-1]):$Port/?t=$($ClipShared.RemoteCode)"); [Console]::Out.Flush() }
    }
    # A tool the app cannot do without is missing here (ffmpeg, ffprobe): one plain line, once, after the address (a script reads the first line), and in the log. Never stops the start.
    try { if ($toolsLine) { [Console]::Out.WriteLine($toolsLine); [Console]::Out.Flush(); Write-ClipLog $toolsLine } } catch { Add-SilentError $_ }

    $served = 0; $pending = $null
    while (-not $ClipShared.Stop -and $listener.IsListening) {
        if (-not $pending) { $pending = $listener.BeginGetContext($null, $null) }
        if ($pending.AsyncWaitHandle.WaitOne(200)) {
            $ctx = $null; try { $ctx = $listener.EndGetContext($pending) } catch { $ctx = $null }
            $pending = $null
            if ($ctx) {
                $ps = [PowerShell]::Create(); $ps.RunspacePool = $pool
                [void]$ps.AddScript($work).AddArgument($ctx)
                [void]$busy.Add(@{ PS = $ps; Handle = $ps.BeginInvoke(); Ctx = $ctx })      # M27 (c): the context is kept, so a turn that failed outside the handler can be answered
                $served++
                if ($Once -gt 0 -and $served -ge $Once) { break }
            }
        }
        for ($i = $busy.Count - 1; $i -ge 0; $i--) {      # the finished turns are put away (their errors were logged by the worker)
            $b = $busy[$i]; if ($b.Handle.IsCompleted) { try { [void]$b.PS.EndInvoke($b.Handle) } catch { $turnError = $_; if ($b.Ctx) { try { $b.Ctx.Response.StatusCode = 500 } catch { }; try { $b.Ctx.Response.Close() } catch { } }; Add-SilentError $turnError }; $b.PS.Dispose(); $busy.RemoveAt($i) }
        }
    }
} finally {
    # A clean stop: no new request is taken; the ones being answered get up to 10 seconds; then the workers, the listener and the instance files go. Long jobs that are
    # running are left running (as closing the app's window leaves them today): they are the app's own scripts and end by themselves. Background ones are stopped (M22).
    $until = [DateTime]::UtcNow.AddSeconds(10)
    while ($busy.Count -and [DateTime]::UtcNow -lt $until) {
        for ($i = $busy.Count - 1; $i -ge 0; $i--) { $b = $busy[$i]; if ($b.Handle.IsCompleted) { try { [void]$b.PS.EndInvoke($b.Handle) } catch { }; $b.PS.Dispose(); $busy.RemoveAt($i) } }
        if ($busy.Count) { Start-Sleep -Milliseconds 50 }
    }
    # M22: the jobs the pages started by themselves (Register-ClipJob -Background: a still, a preview, a draft) are stopped with the engine; his own are left as before
    try { foreach ($j in @(Get-ClipJobList)) { try { $jk = $script:ClipJobKinds[$j.Kind]; if ($j.State -eq 'running' -and $jk -and $jk.Background) { [void](Stop-ClipJob $j) } } catch { } } } catch { }
    if ($listener) { try { $listener.Stop(); $listener.Close() } catch { } }
    foreach ($b in @($busy)) { try { $b.PS.Stop(); $b.PS.Dispose() } catch { } }
    if ($pool) { try { $pool.Close(); $pool.Dispose() } catch { } }
    try { if ($ClipShared.Port) { Write-ClipLog "web server on 127.0.0.1:$($ClipShared.Port) stopped" } } catch { }
    try { Remove-Item -LiteralPath $infoPath -Force -ErrorAction SilentlyContinue } catch { }
    if ($lock) { try { $lock.Dispose() } catch { }; try { Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue } catch { } }
}
