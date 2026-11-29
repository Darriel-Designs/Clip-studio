# The remote viewer (M8, 11-29; made safe to switch on by M15, 11-29): what another device on the home network (his Mac's Safari) may do with the PC's Clip Studio page, when the server was started with -Lan.
# Loaded by Serve-Core.ps1 into every worker. OFF BY DEFAULT: without -Lan the server listens on 127.0.0.1 only, as it always did, and nothing here changes an answer.
#   Test-ClipRequestRemote $req        LOCAL ($false) or REMOTE ($true), from the connection's own remote address (loopback = local), never from a header the client sends.
#                                      TEST ONLY: -TestHooks with -Seam RemoteFrom=127.x.y.z[,127.x.y.z] marks a connection from those loopback addresses as remote, so the tests
#                                      need no network (the seam is refused without -TestHooks, and Get-ClipSeam answers '' without it).
#   Get-ClipRemoteRefusal M Path R B   '' = allowed; else the plain sentence a refused remote request is answered with (501, the framework's answer for a withdrawn thing).
#                                      FAIL CLOSED: a REMOTE request is served only when its route is on the allow-list below; a route added later is refused until listed.
#   Get-ClipRemoteView $R              { Remote; Can } for the pages: whether this request came from another device, and what such a device may do (Needed: Routes\shell.ps1).
#   Get-ClipRemoteCode [-New]          the pass code another device presents ONCE (kept between starts; never logged, never sent to a page, never a cookie). See "the store".
# THE SESSION (M15 item 1): a device presents the pass code once, as ?t=<code> on the page's address. The server answers a redirect to the same address WITHOUT the t, and
# sets a RANDOM session token (cs_token: HttpOnly, SameSite=Strict, 12 hours) that lives in the server's memory only. From then on the session token, never the code, is what
# a remote request carries. A new code (-NewRemoteCode at the start) and any restart drop every session.
# THE STORE (item 2): on Windows the code is kept in a file under the user's own data folder, sealed with DPAPI (CurrentUser), and the old User environment variable
# (which every later program inherits) is removed when the new store is first written; a Mac keeps it in the login Keychain (Platform.ps1's one key store).
# NEVER point a proxy (Tailscale serve, a tunnel) at this port: a proxy reaches this port from this PC itself, so every device behind it would look like the PC (LOCAL) and
# skip the pass code and the limits here.
# ASCII-only source.

$script:ClipRemoteCodeName = 'CLIPSTUDIO_REMOTE_CODE'      # the key store's name for it on a Mac (Save-AiKey / Get-AiKey), and the name of the OLD Windows User variable
$script:ClipRemoteRefused = 'Not available from another device: this works only on the PC itself.'
$script:ClipRemoteSessionSeconds = 12 * 3600      # how long one device's session lasts: THE constant (a test seam, RemoteSessionSec, shortens it under -TestHooks only)
$script:ClipRemoteSessionMax = 64                  # sessions kept at once: the oldest go first
$script:ClipRemoteWrongMax = 10                    # wrong tries from one address, then that address waits
$script:ClipRemoteLockSeconds = 60                 # how long it waits (a test seam, RemoteLockSec)
$script:ClipRemoteWrongWindow = 600                # wrong tries older than this many seconds are forgotten
$script:ClipRemoteStillCacheMax = 60               # stills kept in the remote cache, at most (item 4)
$script:ClipRemoteEntropy = 'ClipStudio remote pass code v1'      # DPAPI's extra secret: this app's file is not a blob any other program can ask for by accident
$script:ClipRemoteDeniedEvery = 60                 # one line in the app's log per this many seconds, however many unauthorised requests came

# What another device may read: the pages' own GETs that list, read and play. Not here (so refused): /api/home/ai, /api/settings/ai and /api/library/askhint (they ask the
# Claude tool on the PC and show the key and sign-in state), every GET a route file adds later, and, since M15 (old -> new): the chats (/api/review/chat, /api/library/chat),
# the text documents (/api/home/doc), every job's status (/api/jobs, /api/jobs/status) and the seat layout (/api/settings/seats). /api/home is answered without its
# Folder (the recordings' absolute path), Activity (the log's tail), Jobs and Seats: see $script:ClipRemoteReplyHide.
$script:ClipRemoteGets = @(
    '/api/shell', '/api/shell/looks', '/api/preview',
    '/api/home', '/api/home/rec', '/api/home/thumb',
    '/api/review', '/api/review/thumb', '/api/review/clip', '/api/review/format',
    '/api/library/finished', '/api/library/rows',
    '/api/post', '/api/post/clip', '/api/post/still',
    '/api/stages', '/api/stages/sig', '/api/stages/clip',
    '/api/resolve', '/api/resolve/running',
    '/api/socials', '/api/socials/tag',
    '/api/brand', '/api/brand/look', '/api/brand/frame', '/api/brand/logo',
    '/api/editor', '/api/editor/sounds', '/api/editor/sound', '/api/editor/strip',
    '/api/settings', '/api/settings/preview-image'
)
# What is taken out of an allowed GET's answer for another device (the top-level names of its JSON).
$script:ClipRemoteReplyHide = @{ '/api/home' = @('Folder', 'Activity', 'Jobs', 'Seats') }
# The allowed GETs that run ffmpeg to make a picture the first time: for another device they run one at a time (item 4).
$script:ClipRemoteFfmpegGets = @('/api/home/thumb', '/api/review/thumb', '/api/editor/strip', '/api/post/still', '/api/settings/preview-image')
# What another device may change: marking a clip watched, and Ready to post (a gated copy into Highlights\Posted plus its line in posted-from.json, on the PC, starting
# nothing; Found clips' Ready also saves the form's headline and notes into the clip's record). Library's Ready "anyway" (overruling the clip's check) is NOT for another
# device: that yes is written in the clip's history as his, so it needs his own hand on the PC. Everything else that changes anything is refused, uploads included.
$script:ClipRemotePosts = @{
    '/api/library/seen' = $null; '/api/preview/heard' = $null; '/api/review/ready' = $null
    '/api/library/ready' = { param($Body) -not ($Body -and $Body.PSObject.Properties['anyway'] -and $Body.anyway -eq $true) }
}

function Test-ClipRequestRemote($Req) {
    $ep = $null; try { $ep = $Req.RemoteEndPoint } catch { $ep = $null }
    if (-not $ep -or -not $ep.Address) { return $true }      # not known: treated as another device (fail closed)
    $a = $ep.Address
    if ($a.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetworkV6 -and $a.IsIPv4MappedToIPv6) { $a = $a.MapToIPv4() }
    $seam = Get-ClipSeam 'RemoteFrom'
    if ($seam) { foreach ($one in $seam.Split(',')) { if ($a.ToString() -eq $one.Trim()) { return $true } } }
    return (-not [Net.IPAddress]::IsLoopback($a))
}
# The connection's own address as text (an IPv4-mapped one unwrapped), the key the wrong-code count is kept under.
function Get-ClipRemoteAddress($Req) {
    try { $a = $Req.RemoteEndPoint.Address; if ($a.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetworkV6 -and $a.IsIPv4MappedToIPv6) { $a = $a.MapToIPv4() }; return $a.ToString() } catch { return 'unknown' }
}

# $Method GET|HEAD|POST, $Path the decoded path, $Remote the mark, $Body the parsed JSON of a POST ($null for a GET). '' when allowed.
function Get-ClipRemoteRefusal([string]$Method, [string]$Path, [bool]$Remote, $Body = $null) {
    if (-not $Remote) { return '' }
    if ($Method -eq 'GET' -or $Method -eq 'HEAD') {
        if ($Path -eq '/' -or $Path.StartsWith('/static/') -or $Path -eq '/media/clip' -or $Path -eq '/media/still') { return '' }
        if ($script:ClipRemoteGets -ccontains $Path) { return '' }
        return $script:ClipRemoteRefused
    }
    if ($Method -eq 'POST' -and $script:ClipRemotePosts.ContainsKey($Path)) {
        $cond = $script:ClipRemotePosts[$Path]
        if (-not $cond) { return '' }
        if (& $cond $Body) { return '' }
    }
    return $script:ClipRemoteRefused
}

# For the pages (Routes\shell.ps1 is to add it to /api/shell): Remote = this request came from another device; Can = what such a device may do, so a page can hide the rest.
function Get-ClipRemoteView($R) {
    $remote = $false; try { $remote = [bool]$R.Remote } catch { $remote = $false }
    return [ordered]@{ Remote = $remote; Lan = [bool]$ClipShared.Lan; Can = [ordered]@{ Gets = @($script:ClipRemoteGets); Posts = @($script:ClipRemotePosts.Keys | Sort-Object) } }
}
# An allowed GET's answer for another device, without the names in $script:ClipRemoteReplyHide for its path (the PC's absolute recordings path, the log's tail, the jobs, the seats).
function Select-ClipRemoteReply([string]$Path, $Reply) {
    $hide = $script:ClipRemoteReplyHide[$Path]
    if (-not $hide -or -not ($Reply -is [hashtable]) -or $Reply.ClipReply -ne 'json') { return $Reply }
    $d = $Reply.Data
    if ($d -is [Collections.IDictionary]) { foreach ($k in $hide) { if ($d.Contains($k)) { $d.Remove($k) } } }
    elseif ($d -is [Management.Automation.PSCustomObject]) { foreach ($k in $hide) { if ($d.PSObject.Properties[$k]) { $d.PSObject.Properties.Remove($k) } } }
    return $Reply
}

# ---------- the state a server keeps in memory (Serve-ClipStudio.ps1 makes it; a probe that has none gets it here) ----------
function Use-ClipRemoteLock([scriptblock]$Do) {
    if (-not $ClipShared.RemoteLock) { $ClipShared.RemoteLock = New-Object Object }
    [Threading.Monitor]::Enter($ClipShared.RemoteLock); try { return (& $Do) } finally { [Threading.Monitor]::Exit($ClipShared.RemoteLock) }
}
function Get-ClipRemoteSeconds([string]$Seam, [int]$Default) { $n = 0; $v = Get-ClipSeam $Seam; if ($v -and [int]::TryParse($v, [ref]$n) -and $n -gt 0) { return $n }; return $Default }
function New-ClipRemoteSessionToken { $b = New-Object byte[] 32; $r = [Security.Cryptography.RandomNumberGenerator]::Create(); try { $r.GetBytes($b) } finally { $r.Dispose() }; return (($b | ForEach-Object { $_.ToString('x2') }) -join '') }

# A new session for a device that presented the right code: a random token, valid for the session lifetime, kept in memory only.
function New-ClipRemoteSession {
    $tok = New-ClipRemoteSessionToken
    $until = [DateTime]::UtcNow.AddSeconds((Get-ClipRemoteSeconds 'RemoteSessionSec' $script:ClipRemoteSessionSeconds)).Ticks
    Use-ClipRemoteLock {
        if (-not $ClipShared.Sessions) { $ClipShared.Sessions = @{} }
        $ClipShared.Sessions[$tok] = $until
        if ($ClipShared.Sessions.Count -gt $script:ClipRemoteSessionMax) {
            $old = @($ClipShared.Sessions.GetEnumerator() | Sort-Object Value | Select-Object -First ($ClipShared.Sessions.Count - $script:ClipRemoteSessionMax)); foreach ($o in $old) { $ClipShared.Sessions.Remove($o.Key) }
        }
    }
    return $tok
}
function Test-ClipRemoteSession([string]$Token) {
    if (-not $Token -or $Token.Length -ne 64) { return $false }
    return [bool](Use-ClipRemoteLock {
        $now = [DateTime]::UtcNow.Ticks; $ok = $false
        if ($ClipShared.Sessions) {
            foreach ($k in @($ClipShared.Sessions.Keys)) {
                if ([long]$ClipShared.Sessions[$k] -le $now) { $ClipShared.Sessions.Remove($k); continue }
                if (Test-SameText $Token $k) { $ok = $true }
            }
        }
        $ok
    })
}
# A new pass code drops every session at once (and a restart does too: they are in memory only).
function Clear-ClipRemoteSessions { Use-ClipRemoteLock { if ($ClipShared.Sessions) { $ClipShared.Sessions.Clear() } } }

# Wrong tries: after $ClipRemoteWrongMax wrong codes (or session tokens) from one address, that address is refused for $ClipRemoteLockSeconds, a right code included. In memory.
function Get-ClipRemoteLockLeft([string]$Addr) {
    return [int](Use-ClipRemoteLock {
        $left = 0
        if ($ClipShared.RemoteWrong) { $e = $ClipShared.RemoteWrong[$Addr]; if ($e -and [long]$e.Until -gt [DateTime]::UtcNow.Ticks) { $left = [int][Math]::Ceiling(([long]$e.Until - [DateTime]::UtcNow.Ticks) / 1e7) } }
        $left
    })
}
function Add-ClipRemoteWrong([string]$Addr) {
    Use-ClipRemoteLock {
        if (-not $ClipShared.RemoteWrong) { $ClipShared.RemoteWrong = @{} }
        $t = $ClipShared.RemoteWrong; $now = [DateTime]::UtcNow.Ticks
        if ($t.Count -gt 256) { foreach ($k in @($t.Keys)) { if ([long]$t[$k].Until -le $now -and $now - [long]$t[$k].Last -gt $script:ClipRemoteWrongWindow * 1e7) { $t.Remove($k) } } }
        $e = $t[$Addr]
        $forgotten = ($e -and [long]$e.Until -le $now -and ($now - [long]$e.Last) -gt ($script:ClipRemoteWrongWindow * 1e7))
        $waitedOut = ($e -and [long]$e.Until -gt 0 -and [long]$e.Until -le $now)
        if (-not $e -or $forgotten -or $waitedOut) { $e = @{ N = 0; Last = $now; Until = 0L } }
        $e.N = [int]$e.N + 1; $e.Last = $now
        if ($e.N -ge $script:ClipRemoteWrongMax) { $e.Until = [DateTime]::UtcNow.AddSeconds((Get-ClipRemoteSeconds 'RemoteLockSec' $script:ClipRemoteLockSeconds)).Ticks; $e.N = 0 }
        $t[$Addr] = $e
    }
}
function Clear-ClipRemoteWrong([string]$Addr) { Use-ClipRemoteLock { if ($ClipShared.RemoteWrong) { $ClipShared.RemoteWrong.Remove($Addr) } } }

# A refused remote request that had no valid session is COUNTED, never logged by its path or anything else it sent (it could write what it likes into the app's log, whose
# tail shows on Home): one line for the first, then at most one per minute, with the number and no request text.
$script:ClipRemoteDeniedTotal = 0
function Add-ClipRemoteDenied {
    $say = Use-ClipRemoteLock {
        if (-not $ClipShared.RemoteDenied) { $ClipShared.RemoteDenied = @{ Count = 0; Total = 0; Last = [DateTime]::MinValue } }
        $d = $ClipShared.RemoteDenied; $d.Count = [int]$d.Count + 1; $d.Total = [int]$d.Total + 1
        $n = 0; if (([DateTime]::UtcNow - [DateTime]$d.Last).TotalSeconds -ge $script:ClipRemoteDeniedEvery) { $n = [int]$d.Count; $d.Count = 0; $d.Last = [DateTime]::UtcNow }
        $n
    }
    if ($say -gt 0) { try { Write-ClipLog "another device was refused $say time(s) for lack of the pass code (counted, not listed)" } catch { } }
}
function Get-ClipRemoteDeniedTotal { return [int](Use-ClipRemoteLock { if ($ClipShared.RemoteDenied) { [int]$ClipShared.RemoteDenied.Total } else { 0 } }) }

# What a REMOTE request must show before anything else: a live session ($Tok: the token it carried). $null = it has one. Otherwise the answer to give, as a hashtable { Status; Text; SetCookie; Location; RetryAfter }:
#   the right code in ?t= on the page's address -> 302 to the same address without t, with a new session's cookie (the one-time exchange)
#   an address that waited out too many wrong tries -> 429, whatever it sends
#   anything else -> the same 403 and the same words as with the switch off, counted (Add-ClipRemoteDenied) and not logged by path
function Get-ClipRemoteGate($Req, [string]$Method, [string]$Path, [string]$Tok) {
    $addr = Get-ClipRemoteAddress $Req
    $left = Get-ClipRemoteLockLeft $addr
    if ($left -gt 0) { Add-ClipRemoteDenied; return @{ Status = 429; Text = 'Too many wrong tries from this device: wait a minute, then try again.'; RetryAfter = $left } }
    $write = ($Method -eq 'POST'); $tok = $Tok      # the token the request carried (Serve-Core.ps1 reads it: a header or the cookie for a read, the cookie for a write); this file reads no header
    if (Test-ClipRemoteSession $tok) { return $null }
    $q = $null; if (-not $write -and $Path -eq '/') { $q = Get-QueryValue $Req 't' }
    if ($q) {
        if (Test-SameText $q ([string]$ClipShared.RemoteCode)) {
            $s = New-ClipRemoteSession; Clear-ClipRemoteWrong $addr
            $secs = Get-ClipRemoteSeconds 'RemoteSessionSec' $script:ClipRemoteSessionSeconds
            $rest = @(); $qs = $Req.QueryString; if ($qs) { foreach ($k in @($qs.AllKeys)) { if ($k -and $k -ne 't') { $rest += ([Uri]::EscapeDataString($k) + '=' + [Uri]::EscapeDataString([string]$qs[$k])) } } }
            try { Write-ClipLog 'another device opened a session with the pass code' } catch { }
            return @{ Status = 302; Text = ''; SetCookie = "cs_token=$s; Path=/; HttpOnly; SameSite=Strict; Max-Age=$secs"; Location = ('/' + $(if ($rest.Count) { '?' + ($rest -join '&') } else { '' })) }
        }
        Add-ClipRemoteWrong $addr
    }      # a stale or unknown cookie alone is only a 403: it is not a wrong try (after a restart the Mac would lock itself out)
    Add-ClipRemoteDenied
    return @{ Status = 403; Text = $(if ($write) { 'Changing anything needs the page Clip Studio opened.' } else { 'This address needs the link Clip Studio printed when it started.' }) }
}
function Send-ClipRemoteGate($Res, $G) {
    if ($G.SetCookie) { $Res.Headers.Add('Set-Cookie', $G.SetCookie) }
    if ($G.Location) { $Res.RedirectLocation = $G.Location }
    if ($G.RetryAfter) { $Res.AddHeader('Retry-After', [string]$G.RetryAfter) }
    Send-Text $Res $G.Status $G.Text
}

# ---------- pictures for another device (item 4) ----------
# /media/still?at= made one ffmpeg run and one cached picture for every new value of at. For another device: at is rounded to a whole second (and kept inside the clip),
# the ffmpeg runs one at a time, and the pictures it makes go to their own cache folder that never holds more than $ClipRemoteStillCacheMax files (the oldest go first).
function Get-ClipRemoteStillAt([double]$At, $Length = $null) {
    $r = [Math]::Max(0.0, [Math]::Round($At, 0, [MidpointRounding]::AwayFromZero))
    if ($null -eq $Length) { $r = [Math]::Min($r, 36000.0) }      # the length is not known: no further than ten hours
    if ($null -ne $Length -and $r -gt [double]$Length - 0.1) { $r = [Math]::Max(0.0, [Math]::Round([double]$Length / 2, 0, [MidpointRounding]::AwayFromZero)) }
    return $r
}
function Get-ClipRemoteStillDir { $d = Join-Path (Get-PreviewCacheDir) 'remote'; try { New-Item -ItemType Directory -Force $d | Out-Null } catch { Add-SilentError $_ }; return $d }
function Limit-ClipRemoteStillCache([string]$Dir, [int]$Keep) {
    if (-not (Test-Path -LiteralPath $Dir)) { return }
    $files = @(Get-ChildItem -LiteralPath $Dir -File -Filter '*.jpg' | Sort-Object LastWriteTimeUtc, Name)
    if ($files.Count -gt $Keep) { foreach ($f in @($files | Select-Object -First ($files.Count - $Keep))) { try { [IO.File]::Delete($f.FullName) } catch { Add-SilentError $_ } } }
}
# One ffmpeg at a time for another device. $null when it waited $WaitMs and the turn did not come.
function Invoke-ClipRemoteFfmpeg([scriptblock]$Do, [int]$WaitMs = 30000) {
    if (-not $ClipShared.RemoteFfLock) { $ClipShared.RemoteFfLock = New-Object Object }
    if (-not [Threading.Monitor]::TryEnter($ClipShared.RemoteFfLock, $WaitMs)) { return $null }
    try { return (& $Do) } finally { [Threading.Monitor]::Exit($ClipShared.RemoteFfLock) }
}
function Get-ClipRemoteStill([IO.FileInfo]$File, [double]$At) {
    $dir = Get-ClipRemoteStillDir
    return (Invoke-ClipRemoteFfmpeg { Limit-ClipRemoteStillCache $dir ($script:ClipRemoteStillCacheMax - 1); Get-PreviewPoster $File $At $dir })
}

# ---------- -LanAddress (item 7) ----------
# Only an address on the home network: 10/8, 172.16/12, 192.168/16 or 100.64/10 (Tailscale's). Loopback (127.0.0.1) only when $AllowLoopback (the tests, under -TestHooks).
# Returns '' when it is accepted, else the one plain line the start stops with.
function Test-ClipLanAddress([string]$Address, [bool]$AllowLoopback = $false) {
    $ip = $null
    if (-not $Address -or -not [Net.IPAddress]::TryParse($Address, [ref]$ip) -or $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork -or $ip.ToString() -ne $Address) { return '-Lan needs -LanAddress <this PC''s IPv4 address on the home network, such as 192.168.1.20>' }
    $b = $ip.GetAddressBytes()
    if ($b[0] -eq 10) { return '' }
    if ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) { return '' }
    if ($b[0] -eq 192 -and $b[1] -eq 168) { return '' }
    if ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127) { return '' }
    if ($AllowLoopback -and $Address -eq '127.0.0.1') { return '' }
    return "-LanAddress $Address is not a home-network address: only 10.x.x.x, 172.16-31.x.x, 192.168.x.x or 100.64-127.x.x are accepted, so the viewer is never opened to the internet."
}

# ---------- the pass code ----------
# A new pass code: 24 letters and digits with no look-alikes (31 kinds: about 119 bits), from the system's cryptographic random source, taken without bias.
function New-ClipRemoteCode {
    $abc = 'abcdefghjkmnpqrstuvwxyz23456789'; $sb = New-Object Text.StringBuilder
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $b = New-Object byte[] 64
    try {
        while ($sb.Length -lt 24) { $rng.GetBytes($b); foreach ($x in $b) { if ($x -lt 248 -and $sb.Length -lt 24) { [void]$sb.Append($abc[$x % 31]) } } }
    } finally { $rng.Dispose() }
    return $sb.ToString()
}
function Test-ClipRemoteCodeShape([string]$Code) { return ($Code -cmatch '^[a-hj-km-np-z2-9]{24}$') }

# THE STORE. Windows: a file under the user's own data folder (%LOCALAPPDATA%\ClipStudio\remote-code.dat), sealed with DPAPI for this user only, so no other account and no
# program reading the environment can get the code from it. A Mac: the login Keychain (Platform.ps1 Save-AiKey / Get-AiKey, as before).
# TEST ONLY: with CLIP_PLATFORM_TEST=1 and CLIP_REMOTE_STORE_DIR naming a folder, the sealed file lives in that folder and the OLD User variable is a stand-in file there
# (legacy-user-env.json), so no test ever reads or writes the real user environment (Test-ClipRemoteStandIn is asserted first).
# Under -TestHooks a -Lan server must keep the code in a stand-in (the store folder, or the keychain stand-in); read from the environment only, so Serve-ClipStudio.ps1 can ask before Platform.ps1 is loaded.
function Test-ClipRemoteTestStoreActive { return ([string]$env:CLIP_PLATFORM_TEST -eq '1' -and ([bool]$env:CLIP_REMOTE_STORE_DIR -or [bool]$env:CLIP_KEYCHAIN_EXE)) }
# A server run for the tests (TestHooks) never reaches the REAL user environment or the real data folder: it is a stand-in or it stops.
function Test-ClipRemoteRealForbidden { return (([bool]$ClipShared.TestHooks -or [string]$env:CLIP_UNDER_TESTS -eq '1') -and -not (Test-ClipRemoteStandIn)) }      # or any process of a whole test run (CLIP_UNDER_TESTS: Tests\Run-Tests.ps1, M20)
function Test-ClipRemoteStandIn { return ([string]$env:CLIP_PLATFORM_TEST -eq '1' -and [bool]$env:CLIP_REMOTE_STORE_DIR) }
function Test-ClipRemoteFileWay { return ((Test-ClipRemoteStandIn) -or ((Test-ClipIsWindows) -and -not (Test-ClipKeychainTestMode))) }      # the stand-in folder means the file way; else Windows, unless a keychain stand-in is in play
function Get-ClipRemoteStoreFile {
    if (Test-ClipRemoteStandIn) { return (Join-Path ([string]$env:CLIP_REMOTE_STORE_DIR) 'remote-code.dat') }
    return (Join-Path (Join-Path (Get-ClipDataDir 'Local') 'ClipStudio') 'remote-code.dat')
}
function Get-ClipRemoteLegacyFile { if (Test-ClipRemoteStandIn) { return (Join-Path ([string]$env:CLIP_REMOTE_STORE_DIR) 'legacy-user-env.json') }; return '' }
# The old store (M8): a User environment variable. Read / removed only through these two; with the stand-in active neither touches the real environment.
function Get-ClipRemoteLegacy {
    $n = $script:ClipRemoteCodeName
    if (Test-ClipRemoteRealForbidden) { return '' }
    if (Test-ClipRemoteStandIn) {
        $f = Get-ClipRemoteLegacyFile; if (-not (Test-Path -LiteralPath $f)) { return '' }
        try { $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json; if ($j.PSObject.Properties[$n]) { return [string]$j.$n } } catch { Add-SilentError $_ }
        return ''
    }
    try { return [string][Environment]::GetEnvironmentVariable($n, 'User') } catch { Add-SilentError $_; return '' }
}
function Remove-ClipRemoteLegacy {
    $n = $script:ClipRemoteCodeName
    if (Test-ClipRemoteRealForbidden) { return $false }      # the real User variable is never touched by a test server
    if (-not (Get-ClipRemoteLegacy)) { return $true }
    if (Test-ClipRemoteStandIn) {
        $f = Get-ClipRemoteLegacyFile
        try { $o = [ordered]@{}; $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { if ($p.Name -ne $n) { $o[$p.Name] = $p.Value } }; [IO.File]::WriteAllText($f, (([pscustomobject]$o) | ConvertTo-Json)); return $true }
        catch { Add-SilentError $_; return $false }
    }
    try { Remove-ClipUserKey $n; return $true } catch { Add-SilentError $_; return $false }      # Platform.ps1's one writer of the user side ([NullString]::Value; M20, R16 fault 4)
}
function Get-ClipRemoteEntropy { return [Text.Encoding]::UTF8.GetBytes($script:ClipRemoteEntropy) }
# The code out of the sealed file: '' when there is none or it cannot be opened (another account's, damaged).
function Read-ClipRemoteSealed {
    $f = Get-ClipRemoteStoreFile; if (-not (Test-Path -LiteralPath $f)) { return '' }
    try {
        Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
        $plain = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($f), (Get-ClipRemoteEntropy), [Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [Text.Encoding]::UTF8.GetString($plain)
    } catch { Add-SilentError $_; return '' }
}
# Seals the code and writes it (a new file, then moved into place); the file may be read by this user only. Throws in plain words.
function Write-ClipRemoteSealed([string]$Code) {
    if (Test-ClipRemoteRealForbidden) { throw '-Lan under a test (-TestHooks, or a run of the tests: CLIP_UNDER_TESTS) may not write the real pass-code file: it needs a stand-in store.' }
    $f = Get-ClipRemoteStoreFile
    try {
        Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
        $dir = Split-Path -Parent $f; [void](New-Item -ItemType Directory -Force $dir)
        $blob = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($Code), (Get-ClipRemoteEntropy), [Security.Cryptography.DataProtectionScope]::CurrentUser)
        $tmp = $f + '.new'; [IO.File]::WriteAllBytes($tmp, $blob)
        try {      # best effort beyond the seal: this user only (no inherited rights)
            $acl = Get-Acl -LiteralPath $tmp; $acl.SetAccessRuleProtection($true, $false)
            foreach ($r in @($acl.Access)) { [void]$acl.RemoveAccessRule($r) }
            $me = [Security.Principal.WindowsIdentity]::GetCurrent().User
            $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($me, 'FullControl', 'Allow')))
            Set-Acl -LiteralPath $tmp -AclObject $acl
        } catch { Add-SilentError $_ }
        if (Test-Path -LiteralPath $f) { [IO.File]::Delete($f) }
        [IO.File]::Move($tmp, $f)
    } catch { throw "-Lan: the pass code for other devices could not be kept: $($_.Exception.Message)" }
}
# The pass code, made once and then kept between starts (-New: a new one at once, which with the restart that comes with it drops every session). Throws, in plain words, when it
# cannot be kept or read back: a -Lan server never starts with a code that would change at its next start. The code never stays in this process's environment (jobs inherit that).
function Get-ClipRemoteCode([switch]$New) {
    $n = $script:ClipRemoteCodeName
    if (Test-ClipRemoteFileWay) {
        $code = ''; if (-not $New) { $code = Read-ClipRemoteSealed }
        if (-not (Test-ClipRemoteCodeShape $code)) {
            $code = New-ClipRemoteCode
            Write-ClipRemoteSealed $code
            if ((Read-ClipRemoteSealed) -cne $code) { throw '-Lan: the pass code for other devices was saved but could not be read back, so it would change at every start.' }
        }
        if (-not (Remove-ClipRemoteLegacy)) { try { Write-ClipLog 'the old User variable of the pass code could not be removed' } catch { } }
    } else {
        $code = ''; if (-not $New) { $code = [string](Get-AiKey $n) }
        if (-not (Test-ClipRemoteCodeShape $code)) {
            $s = Save-AiKey -Name $n -Key (New-ClipRemoteCode)
            if (-not $s.ok) { throw "-Lan: the pass code for other devices could not be kept: $($s.said)" }
            $code = [string](Get-AiKey $n)
            if (-not (Test-ClipRemoteCodeShape $code)) { throw '-Lan: the pass code for other devices was saved but could not be read back, so it would change at every start.' }
        }
    }
    try { [Environment]::SetEnvironmentVariable($n, [NullString]::Value, 'Process') } catch { Add-SilentError $_ }
    return $code
}
