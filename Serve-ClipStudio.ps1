# Clip Studio's screens as a local web page, served by the PowerShell engine (the Mac proof, route 3, 11-28). Nothing is installed: the page is plain HTML, CSS and JavaScript
# in Web\, its two typefaces come from Fonts\, and every number it shows is read from the engine (Preview-Model.ps1) through /api/preview.
#   /                 the shell page (the folding glass menu and the Preview monitor)
#   /static/...       Web\ (css, js) and /static/fonts/... (Fonts\)
#   /api/preview      JSON: the finished clips in order, and for one clip (?clip=n, 0-based) exactly what Get-PreviewModel gives, with its timeline laid out by the same functions
#   /media/clip       ?path=<a finished clip, relative to the recordings folder>: the file, with HTTP Range (206) so a <video> can seek
#   /media/still      ?path=<the same>: one decoded frame of that clip (Get-PreviewPoster), for the picture under the video and the blurred sides
# Safety: it listens on 127.0.0.1 only, on a free port; a new random token each start is required on every request (the first page load carries it in ?t=, which sets a cookie;
# a script may send it as the X-Clip-Token header); the Host header must name this server; no CORS header is ever sent; files are served only from Web\, Fonts\ and the finished
# clips under the recordings folder, and a path that leaves its root is refused. Nothing here writes to a record, a clip or a setting.
# It runs under Windows PowerShell 5.1 and PowerShell 7 and makes no Windows-only call of its own (no window toolkit, no system DLL calls; paths by Join-Path, temp by GetTempPath).
#   Serve-ClipStudio.ps1 [-Port 0] [-Recordings <folder>] [-PrintUrl] [-Once <n>] [-TestHooks]
#     -PrintUrl   prints one line "URL <address with the token>" first (a script reads it; nothing opens a browser)
#     -Once n     serves n requests, then stops (the tests)
#     -TestHooks  also serves Web\test\probe.js on a page asked for with ?probe=1, and accepts its report at /api/probe-report (the measurements; never in normal use)
# ASCII-only source.
param([int]$Port = 0, [string]$Recordings = '', [switch]$PrintUrl, [int]$Once = 0, [switch]$TestHooks)

$ErrorActionPreference = 'Stop'
if ($Recordings) { $env:CLIPSTUDIO_RECORDINGS = $Recordings }
if (-not $env:TEMP) { $env:TEMP = [IO.Path]::GetTempPath() }      # the engine's caches name $env:TEMP, which a Mac does not set
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Clip-Record.ps1')
. (Join-Path $PSScriptRoot 'Preview-Model.ps1')

$script:WebRoot = Join-Path $PSScriptRoot 'Web'
$script:FontRoot = Join-Path $PSScriptRoot 'Fonts'
$script:Win = ([IO.Path]::DirectorySeparatorChar -eq '\')
$script:PathCmp = $(if ($script:Win) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal })
$script:TimelineW = 1292.0      # the timeline's width on today's page (Preview-Monitor.ps1 $TlW), so the blocks, ruler and bars are the same pixels
$script:WaveH = 100.0
$script:ChunkMax = 4MB          # the most one ranged answer carries; an open range is answered in parts so one video never holds the server

# ---------- the token, the port ----------
function New-ClipToken { $b = New-Object byte[] 32; $r = [Security.Cryptography.RandomNumberGenerator]::Create(); try { $r.GetBytes($b) } finally { $r.Dispose() }; return (($b | ForEach-Object { $_.ToString('x2') }) -join '') }
function Test-SameText([string]$a, [string]$b) {      # the same length and the same characters, compared in time that does not depend on where they differ
    if ($null -eq $a -or $null -eq $b -or $a.Length -ne $b.Length) { return $false }
    $d = 0; for ($i = 0; $i -lt $a.Length; $i++) { $d = $d -bor ([int]$a[$i] -bxor [int]$b[$i]) }
    return ($d -eq 0)
}
function Get-FreePort { $t = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $t.Start(); try { return ([Net.IPEndPoint]$t.LocalEndpoint).Port } finally { $t.Stop() } }

# ---------- paths: inside an allowed root, or nothing ----------
# A relative path from a request, made safe: no empty, no "..", no drive or stream colon, no backslash, no leading slash, no NUL. Then the full path must still lie under the root.
function Resolve-InsideRoot([string]$RootDir, [string]$Rel) {
    if (-not $Rel -or -not $RootDir) { return $null }
    if ($Rel.IndexOf([char]0) -ge 0 -or $Rel.Contains(':') -or $Rel.Contains('\') -or $Rel.StartsWith('/')) { return $null }
    foreach ($seg in $Rel.Split('/')) { if ($seg -eq '' -or $seg -eq '.' -or $seg -eq '..') { return $null } }
    $rootFull = [IO.Path]::GetFullPath($RootDir).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $p = $rootFull; foreach ($seg in $Rel.Split('/')) { $p = Join-Path $p $seg }
    $full = [IO.Path]::GetFullPath($p)
    if (-not $full.StartsWith($rootFull, $script:PathCmp)) { return $null }
    if (-not [IO.File]::Exists($full)) { return $null }
    return $full
}
# A finished clip named by its path under the recordings folder: only an .mp4 that Get-MadeClipFiles lists (the same files the page shows).
function Resolve-ClipFile([string]$Rel) {
    $full = Resolve-InsideRoot (Get-RecordingFolder) $Rel
    if (-not $full -or [IO.Path]::GetExtension($full).ToLower() -ne '.mp4') { return $null }
    foreach ($f in @(Get-MadeClipFiles)) { if ([string]::Equals($f.FullName, $full, $script:PathCmp)) { return $f } }
    return $null
}
function Get-RelPath([string]$Full) {
    $rootFull = [IO.Path]::GetFullPath((Get-RecordingFolder)).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $Full.StartsWith($rootFull, $script:PathCmp)) { return $null }
    return ($Full.Substring($rootFull.Length) -replace '\\', '/')
}
function Get-ContentType([string]$Path) {
    switch ([IO.Path]::GetExtension($Path).ToLower()) {
        '.html' { 'text/html; charset=utf-8' } '.css' { 'text/css; charset=utf-8' } '.js' { 'text/javascript; charset=utf-8' } '.ttf' { 'font/ttf' }
        '.mp4' { 'video/mp4' } '.jpg' { 'image/jpeg' } '.png' { 'image/png' } '.json' { 'application/json; charset=utf-8' } default { 'application/octet-stream' }
    }
}

# ---------- the data ----------
# The finished clips in the order the page goes through them (Get-PreviewClipFiles: not yet heard first, then newest first), the menu's counts, and the window's one status word.
function Get-ShellFacts {
    $rows = @(Get-PreviewClipFiles)
    $unseen = @($rows | Where-Object { -not $_.Seen }).Count
    $posted = @(Get-PostedClips).Count
    $folder = Get-RecordingFolder; $found = 0
    foreach ($r in @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$' })) {
        $found += @(Get-ChildItem -LiteralPath (Get-RecordingClipsFolder $r.FullName) -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue).Count
    }
    # Today's status word (Clip-Home.ps1 Refresh-Status) without its first and last parts, which read Windows processes: what is running now, and whether the background part is on.
    $word = $(if ($unseen -gt 0) { "$unseen clip$(if ($unseen -ne 1) { 's' }) to watch" } elseif ($posted -gt 0) { "$posted clip$(if ($posted -ne 1) { 's' }) ready to post" } else { '' })
    return [pscustomobject]@{ Rows = $rows; Unseen = $unseen; Posted = $posted; Found = $found; Status = $word }
}
# One clip, as Get-PreviewModel gives it, plus what the timeline is drawn with (Get-PreviewRulerTicks, Get-PreviewBlockRects, Get-PreviewWaveBars at today's width) and its sound's peaks.
function Get-ClipJson($Row, [int]$Index) {
    $f = $Row.File; $facts = Get-PreviewFacts $f; $m = Get-PreviewModel $f $facts ([bool]$Row.Seen)
    $o = [ordered]@{
        Index = $Index; Rel = (Get-RelPath $f.FullName); Base = $m.Base; Layout = $m.Layout; Seen = [bool]$m.Seen; Missing = @($m.Missing | ForEach-Object { [string]$_ })
        Length = $m.Length; Fps = $m.Fps; Width = $m.Width; Height = $m.Height; HasRecord = [bool]$m.HasRecord
        Title = [string]$m.Title; RecClock = [string]$m.RecClock; Opening = [string]$m.Opening; SongPct = $m.SongPct
        Checks = @($m.Checks | ForEach-Object { [ordered]@{ Name = $_.Name; Result = $_.Result; Value = $_.Value; Said = $_.Said } })
        ChecksPassed = [int]$m.ChecksPassed; ChecksTotal = [int]$m.ChecksTotal
        Blocks = @($m.Blocks | ForEach-Object { [ordered]@{ Kind = [string]$_.Kind; A = [double]$_.A; B = [double]$_.B; Label = [string]$_.Label } })
        Markers = @($m.Markers | ForEach-Object { [ordered]@{ T = [double]$_.T; Text = [string]$_.Text } })
        LengthText = $(if ($null -ne $m.Length) { Format-PreviewLength ([double]$m.Length) } else { '' })
        Peaks = $null; Timeline = $null
    }
    if ($null -ne $m.Length -and [double]$m.Length -gt 0) {
        $len = [double]$m.Length; $peaks = Get-PreviewPeaks $f
        $o.Peaks = $(if ($null -eq $peaks) { $null } else { @($peaks | ForEach-Object { [double]$_ }) })
        $o.Timeline = [ordered]@{
            Width = $script:TimelineW
            Ticks = @(Get-PreviewRulerTicks $len $script:TimelineW | ForEach-Object { [ordered]@{ T = [double]$_.T; X = [int]$_.X; Label = [string]$_.Label } })
            Rects = @(Get-PreviewBlockRects $m.Blocks $len $script:TimelineW | ForEach-Object { [ordered]@{ Kind = $_.Kind; Label = $_.Label; X = [int]$_.X; Width = [int]$_.Width } })
            Bars = @(Get-PreviewWaveBars $peaks $len $script:TimelineW $script:WaveH $m.Blocks 4.0 | ForEach-Object { [ordered]@{ X = [int]$_.X; H = [double]$_.H; Kind = [string]$_.Kind } })
            Markers = @($m.Markers | ForEach-Object { [ordered]@{ X = [double](ConvertTo-PreviewX ([double]$_.T) $script:TimelineW $len); Text = [string]$_.Text } })
        }
    }
    return $o
}
function Get-PreviewJson([string]$ClipArg) {
    $s = Get-ShellFacts; $n = @($s.Rows).Count
    $i = 0; $d = 0; if ($ClipArg -and [int]::TryParse($ClipArg, [ref]$d)) { $i = $d }
    $clip = $null; if ($n -gt 0 -and $i -ge 0 -and $i -lt $n) { $clip = Get-ClipJson $s.Rows[$i] $i }
    $o = [ordered]@{
        Count = $n; Unseen = $s.Unseen; Found = $s.Found; Posted = $s.Posted; Status = $s.Status
        Clips = @(for ($k = 0; $k -lt $n; $k++) { [ordered]@{ Index = $k; Seen = [bool]$s.Rows[$k].Seen } })
        Clip = $clip
    }
    return ($o | ConvertTo-Json -Depth 8 -Compress)
}

# ---------- answering ----------
function Set-SafeHeaders($res) {
    $res.Headers['X-Content-Type-Options'] = 'nosniff'
    $res.Headers['Referrer-Policy'] = 'no-referrer'
    $res.Headers['X-Frame-Options'] = 'DENY'
    $res.Headers['Cache-Control'] = 'no-store'
    $res.Headers['Content-Security-Policy'] = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self'; media-src 'self'; font-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
}
function Send-Text($res, [int]$Code, [string]$Text, [string]$Type = 'text/plain; charset=utf-8') {
    $b = [Text.Encoding]::UTF8.GetBytes($Text); $res.StatusCode = $Code; $res.ContentType = $Type; $res.ContentLength64 = $b.Length
    $res.OutputStream.Write($b, 0, $b.Length)
}
# A file, whole (200) or the asked part (206). One range only; an open or very long range is answered with its first $ChunkMax bytes, which a <video> simply asks past.
function Send-File($req, $res, [string]$Path) {
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        $total = $fs.Length; $res.ContentType = Get-ContentType $Path; $res.Headers['Accept-Ranges'] = 'bytes'
        $range = [string]$req.Headers['Range']; $a = 0L; $b = $total - 1
        if ($range) {
            $mm = [regex]::Match($range, '^\s*bytes\s*=\s*(\d*)\s*-\s*(\d*)\s*(,.*)?$')
            $ok = $mm.Success -and ($mm.Groups[1].Value -ne '' -or $mm.Groups[2].Value -ne '')
            if ($ok) {
                if ($mm.Groups[1].Value -eq '') { $sfx = [long]$mm.Groups[2].Value; $a = [Math]::Max(0L, $total - $sfx); $b = $total - 1 }
                else { $a = [long]$mm.Groups[1].Value; $b = $(if ($mm.Groups[2].Value -ne '') { [Math]::Min([long]$mm.Groups[2].Value, $total - 1) } else { $total - 1 }) }
                if ($a -ge $total -or $a -gt $b) { $ok = $false }
            }
            if (-not $ok) { $res.StatusCode = 416; $res.Headers['Content-Range'] = "bytes */$total"; $res.ContentLength64 = 0; return }
            if ($b - $a + 1 -gt $script:ChunkMax) { $b = $a + $script:ChunkMax - 1 }
            $res.StatusCode = 206; $res.Headers['Content-Range'] = "bytes $a-$b/$total"
        } else { $res.StatusCode = 200 }
        $len = $b - $a + 1; $res.ContentLength64 = $len
        if ($req.HttpMethod -eq 'HEAD') { return }
        [void]$fs.Seek($a, [IO.SeekOrigin]::Begin); $buf = New-Object byte[] 65536; $left = $len
        while ($left -gt 0) { $n = $fs.Read($buf, 0, [int][Math]::Min([long]$buf.Length, $left)); if ($n -le 0) { break }; $res.OutputStream.Write($buf, 0, $n); $left -= $n }
    } finally { $fs.Dispose() }
}
function Get-CookieToken($req) {
    $h = [string]$req.Headers['Cookie']; if (-not $h) { return $null }
    foreach ($part in $h.Split(';')) { $kv = $part.Trim(); if ($kv.StartsWith('cs_token=')) { return $kv.Substring(9) } }
    return $null
}
function Get-QueryValue($req, [string]$Name) { $q = $req.QueryString; if ($q) { return [string]$q[$Name] }; return $null }

# One request, start to end. Returns nothing; every way out sets a status.
function Invoke-ClipRequest($ctx) {
    $req = $ctx.Request; $res = $ctx.Response
    Set-SafeHeaders $res
    # 1. the Host must be this server (a page on another name that resolves here, DNS rebinding, is refused)
    $hostH = [string]$req.Headers['Host']
    if (-not ($script:AllowedHosts -contains $hostH.ToLower())) { Send-Text $res 421 'This server answers only on its own address.'; return }
    if ($req.HttpMethod -ne 'GET' -and $req.HttpMethod -ne 'HEAD' -and -not ($TestHooks -and $req.HttpMethod -eq 'POST')) { Send-Text $res 405 'Only reading is allowed.'; return }
    $path = [Uri]::UnescapeDataString($req.Url.AbsolutePath)
    # 2. the token: the header, the cookie, or (for the page itself) the query
    $tok = [string]$req.Headers['X-Clip-Token']; if (-not $tok) { $tok = Get-CookieToken $req }
    $viaQuery = $false; if (-not $tok -and $path -eq '/') { $tok = Get-QueryValue $req 't'; $viaQuery = [bool]$tok }
    if (-not (Test-SameText $tok $script:Token)) { Send-Text $res 403 'This address needs the link Clip Studio printed when it started.'; return }
    if ($viaQuery) { $res.Headers.Add('Set-Cookie', "cs_token=$($script:Token); Path=/; HttpOnly; SameSite=Strict") }
    # 3. the routes
    if ($path -eq '/') {
        $html = [IO.File]::ReadAllText((Join-Path $script:WebRoot 'index.html'))
        if ($TestHooks -and (Get-QueryValue $req 'probe') -eq '1') { $html = $html.Replace('<!--probe-->', '<script src="/static/test/probe.js"></script>') }
        Send-Text $res 200 $html 'text/html; charset=utf-8'; return
    }
    if ($path.StartsWith('/static/')) {
        $rel = $path.Substring(8); $full = $null
        if ($rel.StartsWith('fonts/')) { $full = Resolve-InsideRoot $script:FontRoot $rel.Substring(6); if ($full -and [IO.Path]::GetExtension($full).ToLower() -ne '.ttf') { $full = $null } }
        elseif ($rel.StartsWith('test/') -and -not $TestHooks) { $full = $null }
        else { $full = Resolve-InsideRoot $script:WebRoot $rel; if ($full -and [IO.Path]::GetExtension($full).ToLower() -notin '.css', '.js') { $full = $null } }
        if (-not $full) { Send-Text $res 404 'Not here.'; return }
        Send-File $req $res $full; return
    }
    if ($path -eq '/api/preview') { Send-Text $res 200 (Get-PreviewJson (Get-QueryValue $req 'clip')) 'application/json; charset=utf-8'; return }
    if ($path -eq '/media/clip' -or $path -eq '/media/still') {
        $f = Resolve-ClipFile (Get-QueryValue $req 'path')
        if (-not $f) { Send-Text $res 404 'Not a finished clip.'; return }
        if ($path -eq '/media/clip') { Send-File $req $res $f.FullName; return }
        $at = 0.5; $d = 0.0; if ([double]::TryParse([string](Get-QueryValue $req 'at'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -and $d -ge 0) { $at = $d }
        $facts = Get-PreviewFacts $f; if ($null -ne $facts.Length -and $at -gt [double]$facts.Length - 0.1) { $at = [Math]::Max(0.0, [double]$facts.Length / 2) }
        $still = Get-PreviewPoster $f $at
        if (-not $still) { Send-Text $res 404 'No still could be made of this clip.'; return }
        Send-File $req $res $still; return
    }
    if ($TestHooks -and $path -eq '/api/probe-report' -and $req.HttpMethod -eq 'POST') {
        $sr = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8); $body = $sr.ReadToEnd(); $sr.Dispose()
        if ($body.Length -gt 200000) { Send-Text $res 413 'Too long.'; return }
        $script:ProbeReport = $body; [Console]::Out.WriteLine('PROBE ' + ($body -replace '[\r\n]+', ' ')); [Console]::Out.Flush()
        Send-Text $res 200 'ok'; return
    }
    Send-Text $res 404 'Not here.'
}

# ---------- the loop ----------
$script:Token = New-ClipToken
$listener = $null
for ($try = 0; $try -lt 5 -and -not $listener; $try++) {
    $p = $(if ($Port -gt 0) { $Port } else { Get-FreePort })
    $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://127.0.0.1:$p/")
    try { $l.Start(); $listener = $l; $Port = $p } catch { $l.Close(); if ($Port -gt 0) { throw } }      # a port he named is used or nothing; a free one is tried again if another program took it first
}
if (-not $listener) { throw 'no free port on 127.0.0.1 could be opened' }
$script:AllowedHosts = @("127.0.0.1:$Port", "localhost:$Port")
$url = "http://127.0.0.1:$Port/?t=$($script:Token)"
if ($PrintUrl) { [Console]::Out.WriteLine("URL $url"); [Console]::Out.Flush() }
$served = 0
try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        try { Invoke-ClipRequest $ctx } catch {
            Add-SilentError $_
            try { if ($ctx.Response.OutputStream.CanWrite -and $ctx.Response.StatusCode -eq 200) { $ctx.Response.StatusCode = 500 } } catch { }
        } finally { try { $ctx.Response.Close() } catch { } }
        $served++
        if ($Once -gt 0 -and $served -ge $Once) { break }
    }
} finally { try { $listener.Stop(); $listener.Close() } catch { } }
