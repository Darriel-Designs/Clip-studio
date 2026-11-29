# The remote viewer (M8, 11-29): what another device on the home network (his Mac's Safari) may do with the PC's Clip Studio page, when the server was started with -Lan.
# Loaded by Serve-Core.ps1 into every worker. OFF BY DEFAULT: without -Lan the server listens on 127.0.0.1 only, as it always did, and nothing here changes an answer.
#   Test-ClipRequestRemote $req        LOCAL ($false) or REMOTE ($true), from the connection's own remote address (loopback = local), never from a header the client sends.
#                                      TEST ONLY: -TestHooks with -Seam RemoteFrom=127.x.y.z marks a connection from that one loopback address as remote, so the tests
#                                      need no network (the seam is refused without -TestHooks, and Get-ClipSeam answers '' without it).
#   Get-ClipRemoteRefusal M Path R B   '' = allowed; else the plain sentence a refused remote request is answered with (501, the framework's answer for a withdrawn thing).
#                                      FAIL CLOSED: a REMOTE request is served only when its route is on the allow-list below; a route added later is refused until listed.
#   Get-ClipRemoteView $R              { Remote; Can } for the pages: whether this request came from another device, and what such a device may do (Needed: Routes\shell.ps1).
#   Get-ClipRemoteCode                 the pass code another device presents (kept between starts through Platform.ps1's ONE key store; never logged, never sent to a page).
# A remote device presents the pass code exactly as the PC's own browser presents the start token: once in the page's address (?t=<code>), then the HttpOnly SameSite=Strict
# cookie the server sets. A remote request is held to the pass code only, a local one to the start token only. ASCII-only source.

$script:ClipRemoteCodeName = 'CLIPSTUDIO_REMOTE_CODE'      # the key store's name for it (Save-AiKey / Get-AiKey: Windows, a User variable; a Mac, the login Keychain)
$script:ClipRemoteRefused = 'Not available from another device: this works only on the PC itself.'

# What another device may read: the pages' own GETs that list, read and play. Not here (so refused): /api/home/ai, /api/settings/ai and /api/library/askhint (they ask the
# Claude tool on the PC and show the key and sign-in state), and every GET a route file adds later.
$script:ClipRemoteGets = @(
    '/api/shell', '/api/shell/looks', '/api/jobs', '/api/jobs/status', '/api/preview',
    '/api/home', '/api/home/rec', '/api/home/thumb', '/api/home/doc',
    '/api/review', '/api/review/thumb', '/api/review/clip', '/api/review/format', '/api/review/chat',
    '/api/library/finished', '/api/library/rows', '/api/library/chat',
    '/api/post', '/api/post/clip', '/api/post/still',
    '/api/stages', '/api/stages/sig', '/api/stages/clip',
    '/api/resolve', '/api/resolve/running',
    '/api/socials', '/api/socials/tag',
    '/api/brand', '/api/brand/look', '/api/brand/frame', '/api/brand/logo',
    '/api/editor', '/api/editor/sounds', '/api/editor/sound', '/api/editor/strip',
    '/api/settings', '/api/settings/seats', '/api/settings/preview-image'
)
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
    if ($seam -and $a.ToString() -eq $seam) { return $true }
    return (-not [Net.IPAddress]::IsLoopback($a))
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
# The pass code, made once and then kept between starts in the engine's one key store (Platform.ps1). Throws, in plain words, when it cannot be kept or read back:
# a -Lan server never starts with a code that would change at its next start. The code never stays in this process's environment (the jobs it starts inherit that).
function Get-ClipRemoteCode {
    $n = $script:ClipRemoteCodeName
    $code = [string](Get-AiKey $n)
    if (-not (Test-ClipRemoteCodeShape $code)) {
        $s = Save-AiKey -Name $n -Key (New-ClipRemoteCode)
        if (-not $s.ok) { throw "-Lan: the pass code for other devices could not be kept: $($s.said)" }
        $code = [string](Get-AiKey $n)
        if (-not (Test-ClipRemoteCodeShape $code)) { throw '-Lan: the pass code for other devices was saved but could not be read back, so it would change at every start.' }
    }
    try { [Environment]::SetEnvironmentVariable($n, $null, 'Process') } catch { Add-SilentError $_ }
    return $code
}
