# The Brand page as a local web page (the Mac build, 11-28): Routes\brand.ps1 and Web\pages\brand, run for real against the fresh test recordings (read only).
# The frame (Invoke-WsRaw, Start-WsServer, Get-WsSession, Invoke-WsPost) is copied from Tests\Web-Shell-Tests.ps1, the headless Edge driver is Tests\Web-Cdp.ps1.
# SAFETY: every server here gets -Seam "BrandFile=<scratch brand.json>;UploadDir=<temp folder>" (the server sets the engine's own seam from BrandFile), so a save never
# reaches the app's brand.json and an upload never reaches the app's uploads folder; the app's brand.json is hashed before and after and put back if it changed. Nothing here posts or runs an AI.
# Runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Brand-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Brand page as a local web page (PowerShell $($PSVersionTable.PSVersion)):"

$wsRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-brand-tests-' + [Guid]::NewGuid().ToString('N'))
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

# ---------- the Brand page (Routes\brand.ps1, Web\pages\brand) ----------
$brAppFile = Join-Path $root 'brand.json'
$brAppBytes = $(if (Test-Path -LiteralPath $brAppFile) { [IO.File]::ReadAllBytes($brAppFile) } else { $null })
$brEnv = @{}; foreach ($k in 'CLIPSTUDIO_RECORDINGS') { $brEnv[$k] = [Environment]::GetEnvironmentVariable($k) }
$brFile = Join-Path $wsTmp 'brand.json'
$brUp = Join-Path $wsTmp 'uploads'; $brLogoDir = Join-Path $brUp 'uploads-logo'      # the UploadDir seam, and the folder the logo upload action then stores into
$brSeam = "BrandFile=$brFile;UploadDir=$brUp"
$brPng = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==')      # a 1 x 1 png
# The fixture: a saved brand with a number on record for one headline and one cover drawn, so a save can be seen keeping the file's own record.
$brFixture = [ordered]@{ version = 2; kit = ''; preset = 'clean'; shape = 'blocks'; block = '#FFFFFF'; text = '#0B0B0D'; highlight = '#FFE600'; highlightText = '#0B0B0D'; font = 'Anton'; size = 'L'; round = 0; tilt = 0; caps = $true; shadow = $true
    emoji = 'sticker'; position = 'upper'; firstFrame = $true; camPlace = 'left'; camSize = 'M'; captionSize = 'M'; name = ''; handle = ''; logo = ''; markOn = $false; sign = $false
    accent = '#FFE600'; ink = '#0B0B0D'; paper = '#FFFFFF'; pair = 'poster'; template = 'marquee'; treat = 'auto'; series = ''; seriesOn = $false; numbering = 'off'; nextNumber = 3
    numbers = [ordered]@{ 'asleep talking' = 2 }; recent = @([ordered]@{ title = 'asleep talking'; look = 'marquee|poster|#ffe600|#0b0b0d|#ffffff|true|auto'; number = 2; at = '2026-11-27' }) }
function Set-BrFixture($Changes = @{}) {
    $f = [ordered]@{}; foreach ($k in $brFixture.Keys) { $f[$k] = $brFixture[$k] }; foreach ($k in $Changes.Keys) { $f[$k] = $Changes[$k] }
    [IO.File]::WriteAllText($brFile, ($f | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
}
function Get-BrHash { $h = [Security.Cryptography.SHA256]::Create(); try { return [BitConverter]::ToString($h.ComputeHash([IO.File]::ReadAllBytes($brFile))) } finally { $h.Dispose() } }
function Get-BrJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function Get-BrLookUrl($Brand, [string]$Op = '', [string]$Key = '', [string]$Value = '', [string]$Sample = '') {
    $q = '/api/brand/look?op=' + [Uri]::EscapeDataString($Op) + '&key=' + [Uri]::EscapeDataString($Key) + '&value=' + [Uri]::EscapeDataString($Value) + '&sample=' + [Uri]::EscapeDataString($Sample)
    if ($null -ne $Brand) { $q += '&brand=' + [Uri]::EscapeDataString($(if ($Brand -is [string]) { $Brand } else { ConvertTo-Json -InputObject $Brand -Compress -Depth 5 })) }
    return $q
}
# The fields the page edits (Routes\brand.ps1 $script:BrFields), each compared with the engine's own brand.
$brFields = @('accent', 'ink', 'paper', 'block', 'text', 'highlight', 'highlightText', 'shape', 'size', 'position', 'camPlace', 'camSize', 'captionSize', 'treat', 'numbering', 'emoji',
    'caps', 'firstFrame', 'markOn', 'sign', 'seriesOn', 'shadow', 'name', 'handle', 'series', 'template', 'pair', 'kit', 'font', 'preset', 'round', 'tilt', 'nextNumber', 'logo')
function Test-BrSameBrand($got, $want, [string]$what) { foreach ($k in $brFields) { Test-WsSame $got.$k $want[$k] "$what $k" } }
# A tile as the page got it against Get-CoverTile called here: every style in the same order (the layout's numbers), the same words, the same rules.
function Test-BrTile($tile, [string]$Title, $Brand, [string]$Scope, [int]$W, [bool]$Crop, [string]$Bg, $Num, [string]$what) {
    $e = Get-CoverTile $Title $Brand $Scope $W $Crop $Bg $Num
    $styles = @([regex]::Matches($e.Html, 'style="([^"]*)"') | ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value) })
    $got = @(@($tile.Nodes) | Where-Object { $_.PSObject.Properties['s'] } | ForEach-Object { [string]$_.s })
    Test-WsSame $got.Count $styles.Count "$what styles"
    for ($i = 0; $i -lt $styles.Count; $i++) { Test-WsSame $got[$i] $styles[$i] "$what style $i" }
    Test-WsSame (@(@($tile.Nodes) | Where-Object { $_.PSObject.Properties['x'] } | ForEach-Object { [string]$_.x }) -join '') ([Net.WebUtility]::HtmlDecode(($e.Html -replace '<[^>]+>', ''))) "$what words"
    $rules = @([regex]::Matches($e.Css, '([^{}]+)\{([^{}]*)\}')); Test-WsSame @($tile.Rules).Count $rules.Count "$what rules"
    for ($i = 0; $i -lt $rules.Count; $i++) { Test-WsSame @($tile.Rules)[$i].Css $rules[$i].Groups[2].Value "$what rule $i" }
}
# His clips as the samples, read here without the route: each clips.json entry with its file, newest clips.json first, the headline or else the song.
function Get-BrExpectSamples {
    $out = @()
    foreach ($tf in (Get-ChildItem -LiteralPath (Get-HighlightsRoot) -Recurse -Filter clips.json -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
        foreach ($m in @((Get-Content -LiteralPath $tf.FullName -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })) {
            if ($out.Count -ge 9) { break }
            if (-not $m.clip -or -not (Test-Path -LiteralPath (Join-Path $tf.DirectoryName "$($m.clip).mp4"))) { continue }
            $song = ''; if ($m.moment -and $m.moment.song -and $m.moment.song.title) { $song = ([string]$m.moment.song.title).Trim() } elseif ($m.song -and $m.song.title) { $song = ([string]$m.song.title).Trim() }
            $t = ([string]$m.title).Trim(); $out += [pscustomobject]@{ Title = $(if ($t) { $t } else { $song }); HasTitle = [bool]$t; Song = $song }
        }
    }
    return $out
}

# ---------- the page driven in headless Edge over the DevTools protocol (no window; its own temporary profile) ----------
# The headless Edge driver is Tests\Web-Cdp.ps1 (one for every page's tests); these only forward to it, on this file's one browser ($script:brE).
. (Join-Path $root 'Tests\Web-Cdp.ps1')
$brEdge = $script:WebEdgeExe
$script:brE = $null
function Invoke-BrCdp([string]$Method, $Params = @{}, [int]$TimeoutMs = 30000) { return (Invoke-WebCdp $script:brE $Method $Params $TimeoutMs) }
function Invoke-BrJs([string]$Js) { return (Invoke-WebJs $script:brE $Js) }
function Send-BrKey([string]$Key) { Send-WebKey $script:brE $Key }
function Wait-BrJs([string]$Cond, [int]$Ms = 10000) { return (Wait-WebJs $script:brE $Cond $Ms) }
$brIdle = '(function () { var s = ClipStudio.shell.defs.brand._state; return !s.busy && !s.pending.length; })()'
function Wait-BrIdle { Start-Sleep -Milliseconds 450; if (-not (Wait-BrJs $brIdle)) { throw 'the page did not settle' } }
$brActive = 'document.activeElement ? ((document.activeElement.id || document.activeElement.getAttribute(''role'') || document.activeElement.tagName) + '':'' + (document.activeElement.getAttribute(''aria-label'') || document.activeElement.textContent || document.activeElement.value || '''').trim().slice(0, 30)) : '''''
$brFocusRing = '(function () { var e = document.activeElement; var c = getComputedStyle(e); return c.outlineStyle !== ''none'' && parseFloat(c.outlineWidth) >= 1; })()'

try {
    $env:CLIPSTUDIO_RECORDINGS = $wsRecs; Set-BrFixture
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Hook-Cover.ps1'); . (Join-Path $root 'Caption-Styles.ps1'); $brBfWas = $script:BrandFile; $script:BrandFile = $brFile      # the engine, to compare against (its brand file is the scratch file, as the server's BrandFile seam makes it there)
    $script:StarSwears = $true
    $script:SettingsFile = Join-Path $wsTmp 'settings-reference.json'; [IO.File]::WriteAllText($script:SettingsFile, '{}')

    Check 'the Brand page''s files are there, ASCII with one kind of line end (the repository keeps CRLF); its script builds no HTML from text; its route makes no Windows-only call, runs nothing and reads the brand file only through the engine' {
        foreach ($f in 'Routes\brand.ps1', 'Web\pages\brand\page.js', 'Web\pages\brand\page.css', 'Tests\Web-Brand-Tests.ps1') {
            $p = Join-Path $root $f; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }
            $bytes = [IO.File]::ReadAllBytes($p); foreach ($x in $bytes) { if ($x -gt 127) { throw "$f has a byte over 127" } }; $cr = @($bytes | Where-Object { $_ -eq 13 }).Count; $lf = @($bytes | Where-Object { $_ -eq 10 }).Count; if ($cr -ne 0 -and $cr -ne $lf) { throw "$f mixes CRLF and LF line ends" }
        }
        $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\brand\page.js')); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(', 'setAttribute(''style''', 'DOMParser', 'createContextualFragment') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
        $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\brand.ps1')); if ($rt.Contains('# COPIED FROM')) { throw 'a copied block is back in the route (its home is Brand-Model.ps1 / Hook-Cover.ps1)' }
        foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'Get-CimInstance', 'WindowStyle', 'System.Windows', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type', 'OpenFileDialog', 'Invoke-EdgeShot', 'New-BrandPreview', 'msedge') { if ($rt.Contains($bad)) { throw "Routes\brand.ps1 uses $bad" } }
        if ($rt -match "'[A-Za-z]:\\") { throw 'a drive path in the route' }
        $css = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\brand\page.css')); foreach ($line in ($css -split "`n")) { if ($line -match '(:\s*|\s|,)#[0-9A-Fa-f]{3,8}(?![-\w])') { throw "page.css types a colour: $line" } }
    }

    $wb = $null
    try {
        $wb = Start-WsServer @('-TestHooks', '-Seam', $brSeam) -Instance ('test-brand-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        $sb = Get-WsSession $wb
        $d = Get-BrJson $wb '/api/brand'
        $eb = Get-Brand

        Check 'GET /api/brand: the brand is Get-Brand field by field (the scratch brand.json), the first tab is Cover (a brand is saved), and nothing the file keeps for itself (numbers, recent) is sent' {
            Test-BrSameBrand $d.Look.Brand $eb 'brand'
            foreach ($k in 'numbers', 'recent', 'version', 'ledgerMine') { if ($d.Look.Brand.PSObject.Properties[$k]) { throw "the brand carries $k" } }
            Test-WsSame $d.FirstTab 'cover' 'FirstTab'
        }
        Check 'the kits, cover templates and type pairs are the engine''s ($script:BrandKits, CoverTemplates, BrandTypePairs), in order; a pair is offered when Get-BrandPairNames says this PC has its face' {
            $keys = @($script:BrandKits.Keys); Test-WsSame (@($d.Kits | ForEach-Object { $_.Key }) -join ',') ($keys -join ',') 'kits'
            foreach ($k in $d.Kits) { $x = $script:BrandKits[$k.Key]; Test-WsSame $k.Label $x.label "kit $($k.Key)"; Test-WsSame $k.Accent $x.accent "accent $($k.Key)"; Test-WsSame $k.Ink $x.ink "ink $($k.Key)"; Test-WsSame $k.Paper $x.paper "paper $($k.Key)"; if (-not $k.SaysFull.Contains($x.says)) { throw "kit $($k.Key) says '$($k.SaysFull)'" } }
            Test-WsSame (@($d.Templates | ForEach-Object { $_.Key }) -join ',') (@($script:CoverTemplates.Keys) -join ',') 'templates'
            foreach ($t in $d.Templates) { Test-WsSame $t.Label $script:CoverTemplates[$t.Key].label "template $($t.Key)"; Test-WsSame $t.Says $script:CoverTemplates[$t.Key].says "says $($t.Key)" }
            $on = @(Get-BrandPairNames); Test-WsSame (@($d.Pairs | ForEach-Object { $_.Key }) -join ',') (@($script:BrandTypePairs.Keys) -join ',') 'pairs'
            foreach ($p in $d.Pairs) { $x = $script:BrandTypePairs[$p.Key]; Test-WsSame $p.Label $x.label "pair $($p.Key)"; Test-WsSame $p.Stack $x.stack "stack $($p.Key)"; Test-WsSame $p.OnPc ($on -contains $p.Key) "on this PC $($p.Key)" }
            [void]$wsNotes.Add("type pairs this PC can draw: $($on -join ', ')")
        }
        $samples = @(Get-BrExpectSamples)
        Check "the samples are his own clips with a file, with or without a headline, the song's name standing in ($($samples.Count) clips; ruling 8: none is skipped for having no headline)" {
            if ($samples.Count -lt 1) { throw 'the test recordings have no clip' }
            Test-WsSame @($d.Samples).Count $samples.Count 'how many'
            for ($i = 0; $i -lt $samples.Count; $i++) { Test-WsSame $d.Samples[$i].Title $samples[$i].Title "title $i"; Test-WsSame $d.Samples[$i].HasTitle $samples[$i].HasTitle "has a headline $i"; Test-WsSame $d.Samples[$i].Song $samples[$i].Song "song $i" }
            if (@($samples | Where-Object { -not $_.HasTitle }).Count -lt 1) { throw 'no untitled clip in the test recordings: the ruling is not exercised' }
        }
        Check 'the preview: one tile per clip (up to nine), each cover exactly what Get-CoverTile lays out for that headline on that clip''s frame (every style, word and rule); the phone is the newest clip''s cover, whole; no view count anywhere' {
            $p = $d.Look.Preview; Test-WsSame $p.Mine $true 'his own'; Test-WsSame @($p.Tiles).Count ([Math]::Min(9, $samples.Count)) 'tiles'
            for ($i = 0; $i -lt @($p.Tiles).Count; $i++) {
                $t = $p.Tiles[$i]; Test-WsSame $t.Title $samples[$i].Title "tile $i title"; Test-WsSame $t.Frame "/api/brand/frame?i=$i" "tile $i frame"
                Test-BrTile $t.Cover $samples[$i].Title $eb "g$i" 132 $true "background:url('/api/brand/frame?i=$i') center/cover" $null "tile $i"
            }
            Test-BrTile $p.Phone.Cover $samples[0].Title $eb 'ph' 222 $false "background:url('/api/brand/frame?i=0') center/cover" $null 'phone'
            $all = (Invoke-WsRaw $wb.Port '/api/brand' @{ 'X-Clip-Token' = $wb.Token }).Text
            if ($all -match '\\u25b7|&#9655;|\d+\.\dK\b') { throw 'a view count is in the data' }
            if ($all -match 'hsl\(') { throw 'a stock gradient tile is in the data' }
            Test-WsSame $p.Who.Name 'Your page' 'who'; Test-WsSame $p.Sheet.Says "$($script:BrandTypePairs[$eb.pair].label) type, $($script:CoverTemplates[$eb.template].label) cover" 'the sheet (no middle dot)'
        }
        Check 'the page check is Test-BrandCohesion on the tiles'' headlines and the brand''s record, what needs fixing first; the colour checks are Test-BrandPalette; a shown line is the sentence''s first clause, the whole sentence its tooltip' {
            $titles = @($d.Look.Preview.Tiles | ForEach-Object { $_.Title })
            $all = @(Test-BrandCohesion $eb $titles $eb.recent); $want = @(@($all | Where-Object { -not $_.Ok }) + @($all | Where-Object { $_.Ok }))
            Test-WsSame @($d.Look.Checks.Items).Count $want.Count 'checks'
            for ($i = 0; $i -lt $want.Count; $i++) {
                $g = $d.Look.Checks.Items[$i]; $s = $(if ($want[$i].Ok) { $want[$i].Good } else { $want[$i].Bad })
                Test-WsSame $g.Ok $want[$i].Ok "check $i Ok"; Test-WsSame $g.Key $want[$i].Key "check $i Key"
                if (-not $s.StartsWith($g.Short)) { throw "check $i shows '$($g.Short)' for '$s'" }; if ($g.Full -and $g.Full -ne $s) { throw "check $i tooltip '$($g.Full)'" }
                Test-WsSame $g.Short $want[$i].Short "check $i is the engine's own shown line (Cover-Design.ps1 Add-BrandCheckLine)"; Test-WsSame $g.Full $want[$i].Full "check $i is the engine's own tooltip"
                if (@($g.Short -split '\s+').Count -gt 12) { throw "check $i shows $(@($g.Short -split '\s+').Count) words" }
            }
            Test-WsSame $d.Look.Checks.Count $(if (@($all | Where-Object { -not $_.Ok }).Count) { "$(@($all | Where-Object { -not $_.Ok }).Count) to fix" } else { "All $($all.Count) pass" }) 'the count'
            $pal = @(Test-BrandPalette $eb); for ($i = 0; $i -lt $pal.Count; $i++) { Test-WsSame $d.Look.Palette[$i].Ok $pal[$i].Ok "palette $i"; $s = $(if ($pal[$i].Ok) { $pal[$i].Good } else { $pal[$i].Bad }); if (-not $s.StartsWith($d.Look.Palette[$i].Short)) { throw "palette $i" }; Test-WsSame $d.Look.Palette[$i].Short $pal[$i].Short "palette $i shown line" }
        }

        # ---------- one change, the engine's way ----------
        $base = $d.Look.Brand
        Check 'a change is made by the engine''s own function: a kit (Set-BrandKit), a pair (Set-BrandPair), a colour typed without # (Set-BrandPaletteColour), a template (Sync-BrandLegacy); the covers follow' {
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'kit' 'courtside'); Test-BrSameBrand $l.Brand (Set-BrandKit (Get-Brand) 'courtside') 'kit'
            Test-BrTile $l.Preview.Tiles[0].Cover $samples[0].Title (Set-BrandKit (Get-Brand) 'courtside') 'g0' 132 $true "background:url('/api/brand/frame?i=0') center/cover" $null 'kit tile 0'
            Test-WsSame $l.KitSays.Short "$($script:BrandKits.courtside.label). $($script:BrandKits.courtside.says)" 'the kit line'
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'pair' 'swiss'); Test-BrSameBrand $l.Brand (Set-BrandPair (Get-Brand) 'swiss') 'pair'
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'colour' 'accent' 'e8336d'); Test-BrSameBrand $l.Brand (Set-BrandPaletteColour (Get-Brand) 'accent' '#E8336D') 'colour'
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'template' 'classic'); $w = Get-Brand; $w.template = 'classic'; $w.kit = ''; $w = Sync-BrandLegacy $w; Test-BrSameBrand $l.Brand $w 'classic'; Test-WsSame $l.Classic $true 'Classic'
            Test-BrTile $l.Preview.Tiles[1].Cover $samples[1].Title $w 'g1' 132 $true "background:url('/api/brand/frame?i=1') center/cover" $null 'classic tile 1'
            $l2 = Get-BrJson $wb (Get-BrLookUrl $l.Brand 'seg' 'shape' 'outline'); Test-WsSame $l2.Brand.shape 'outline' 'shape'; Test-WsSame $l2.Brand.highlightText $l2.Brand.highlight 'outline letters take the highlight (Clip-Brand.ps1:362)'
        }
        Check 'the other changes: a handle typed with @ (kept without it, the monogram made from it), the next number (and nextNumberSet), a switch, a corner choice (the kit is let go), the logo taken off; the form shows the nearest choice' {
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'text' 'handle' '@darriel'); Test-WsSame $l.Brand.handle 'darriel' 'handle'; Test-WsSame $l.Preview.Who.Handle '@darriel' 'shown'; Test-WsSame $l.Mark.Mono (Get-BrandMonogram '' 'darriel') 'monogram'
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'next' '' '7'); Test-WsSame $l.Brand.nextNumber 7 'next'; Test-WsSame $l.Brand.nextNumberSet $true 'nextNumberSet'
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'switch' 'seriesOn' 'yes'); Test-WsSame $l.Brand.seriesOn $true 'seriesOn'
            $k = $base.PSObject.Copy(); $k.kit = 'nightshift'; $l = Get-BrJson $wb (Get-BrLookUrl $k 'seg' 'round' '26'); Test-WsSame $l.Brand.round 26 'round'; Test-WsSame $l.Brand.kit '' 'the kit let go'; Test-WsSame $l.Form.round '26' 'form'
            $k = $base.PSObject.Copy(); $k.round = 30; $k.tilt = -2; $l = Get-BrJson $wb (Get-BrLookUrl $k); Test-WsSame $l.Form.round '26' 'nearest corner'; Test-WsSame $l.Form.tilt '-3' 'nearest tilt'
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'logo-clear'); Test-WsSame $l.Brand.logo '' 'logo'
        }
        Check 'Count up numbers each cover the engine''s way (Get-CoverNumber): a headline on record keeps its number, the others get the next numbers, one per headline, oldest tile first' {
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'seg' 'numbering' 'auto')
            $w = Get-Brand; $w.numbering = 'auto'
            $keys = @(); for ($i = @($l.Preview.Tiles).Count - 1; $i -ge 0; $i--) { $k = Get-CoverTitleKey $l.Preview.Tiles[$i].Title; if ($keys -notcontains $k) { $keys += $k } }
            $next = [int]$w.nextNumber; $given = @{}; foreach ($k in $keys) { if ($w.numbers.ContainsKey($k)) { $given[$k] = [int]$w.numbers[$k] } else { $given[$k] = $next; $next++ } }
            for ($i = 0; $i -lt @($l.Preview.Tiles).Count; $i++) { $t = $l.Preview.Tiles[$i]; Test-BrTile $t.Cover $t.Title $w "g$i" 132 $true "background:url('/api/brand/frame?i=$i') center/cover" $given[(Get-CoverTitleKey $t.Title)] "numbered tile $i" }
            if (-not ((@($l.Preview.Tiles[0].Cover.Nodes | Where-Object { $_.PSObject.Properties['x'] } | ForEach-Object { $_.x }) -join '|') -match '(^|\|)02(\||$)')) { throw 'the headline on record does not show its number 02' }
        }
        Check 'Try a headline: the newest tile and the phone carry it, starred the clip maker''s way (Convert-Clip.ps1 stars a swear), and it is checked for length (110)' {
            $l = Get-BrJson $wb (Get-BrLookUrl $base '' '' '' 'the FINAL *chorus* shit')
            Test-WsSame $l.Preview.Tiles[0].Title 'the FINAL *chorus* shit' 'tile 0'; Test-WsSame $l.Preview.Phone.Title 'the FINAL *chorus* shit' 'phone'
            Test-BrTile $l.Preview.Phone.Cover 'the FINAL *chorus* shit' $eb 'ph' 222 $false "background:url('/api/brand/frame?i=0') center/cover" $null 'phone'
            if (((@($l.Preview.Phone.Cover.Nodes | Where-Object { $_.PSObject.Properties['x'] } | ForEach-Object { $_.x })) -join '') -notmatch 'sh\*t') { throw 'the swear is not starred' }
            $r = Invoke-WsRaw $wb.Port (Get-BrLookUrl $base '' '' '' ('x' * 111)) @{ 'X-Clip-Token' = $wb.Token }; Test-WsSame $r.Status 400 'a headline of 111'
        }
        Check 'a change or a brand the engine would not make is refused (400): an unknown change, a choice not offered, a colour that is not one, a kit, a field the file keeps, a wrong type, a long name, a logo path outside the logo folder, not JSON' {
            $bad = @(
                @((Get-BrLookUrl $base 'nope')), @((Get-BrLookUrl $base 'seg' 'shape' 'triangle')), @((Get-BrLookUrl $base 'colour' 'accent' 'red')), @((Get-BrLookUrl $base 'colour' 'shadow' '#FFFFFF')), @((Get-BrLookUrl $base 'kit' 'nope')),
                @((Get-BrLookUrl $base 'switch' 'shadow' 'yes')), @((Get-BrLookUrl $base 'next' '' '0')), @((Get-BrLookUrl '{"numbers":{}}')), @((Get-BrLookUrl '{"ledgerMine":true}')), @((Get-BrLookUrl '{"round":"0"}')),
                @((Get-BrLookUrl ('{"name":"' + ('n' * 41) + '"}'))), @((Get-BrLookUrl '{"logo":"C:\\Windows\\win.ini"}')), @((Get-BrLookUrl '{"accent":"#FFF"}')), @((Get-BrLookUrl '{"template":"poster"}')), @((Get-BrLookUrl 'x{')))
            foreach ($u in $bad) { $r = Invoke-WsRaw $wb.Port $u[0] @{ 'X-Clip-Token' = $wb.Token }; if ($r.Status -ne 400) { throw "$($u[0]) answered $($r.Status)" } }
            $r = Invoke-WsRaw $wb.Port (Get-BrLookUrl $base) @{}; Test-WsSame $r.Status 403 'without the token'
        }

        # ---------- the frames and the logo ----------
        Check 'a sample''s frame is a JPEG cut from that clip; a frame that is not a sample is 404; nothing is served without the token' {
            $r = Invoke-WsRaw $wb.Port '/api/brand/frame?i=0' @{ 'X-Clip-Token' = $wb.Token }
            if ($r.Status -ne 200 -or $r.Body.Length -lt 1000 -or $r.Body[0] -ne 0xFF -or $r.Body[1] -ne 0xD8) { throw "answered $($r.Status), $($r.Body.Length) bytes" }
            foreach ($q in "i=$($samples.Count)", 'i=-1', 'i=x', 'i=', 'i=0%2e5') { $r = Invoke-WsRaw $wb.Port "/api/brand/frame?$q" @{ 'X-Clip-Token' = $wb.Token }; if ($r.Status -ne 404) { throw "$q answered $($r.Status)" } }
            $r = Invoke-WsRaw $wb.Port '/api/brand/frame?i=0'; Test-WsSame $r.Status 403 'without the token'
        }
        Check 'the logo: none saved is 404; a saved .png is served as it is and shown as the mark; a saved logo that is not a .png or .jpg is not served' {
            $r = Invoke-WsRaw $wb.Port '/api/brand/logo' @{ 'X-Clip-Token' = $wb.Token }; Test-WsSame $r.Status 404 'no logo'
            $png = Join-Path $wsTmp 'logo.png'; [IO.File]::WriteAllBytes($png, [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='))
            Set-BrFixture @{ logo = $png }
            $r = Invoke-WsRaw $wb.Port '/api/brand/logo' @{ 'X-Clip-Token' = $wb.Token }; Test-WsSame $r.Status 200 'a png'; Test-WsSame ($r.Headers['content-type'] -join '') 'image/png' 'its type'; Test-WsSame $r.Body.Length (Get-Item -LiteralPath $png).Length 'its bytes'
            $l = Get-BrJson $wb '/api/brand/look'; Test-WsSame $l.Mark.Logo '/api/brand/logo' 'the mark'; Test-WsSame $l.Preview.Who.Logo '/api/brand/logo' 'the avatar'; Test-WsSame $l.Mark.HasLogoFile $true 'Use letters is offered'
            $txt = Join-Path $wsTmp 'logo.txt'; [IO.File]::WriteAllText($txt, 'not a picture'); Set-BrFixture @{ logo = $txt }
            $r = Invoke-WsRaw $wb.Port '/api/brand/logo' @{ 'X-Clip-Token' = $wb.Token }; Test-WsSame $r.Status 404 'a .txt logo'
            Set-BrFixture
        }

        function Send-BrUp([byte[]]$Bytes, [string]$Name, [hashtable]$More = @{}) {
            $h = @{ Cookie = $sb.Cookie; Origin = $sb.Origin; 'X-Clip-Form' = $sb.Form; 'Content-Type' = 'application/octet-stream'; 'X-Clip-Name' = [Uri]::EscapeDataString($Name) }
            foreach ($k in $More.Keys) { $h[$k] = $More[$k] }
            $c = New-Object Net.Sockets.TcpClient; $c.Connect([Net.IPAddress]::Loopback, $wb.Port)
            try {
                $st = $c.GetStream(); $lines = @('POST /api/brand/logo HTTP/1.1', "Host: 127.0.0.1:$($wb.Port)", 'Connection: close', "Content-Length: $($Bytes.Length)"); foreach ($k in $h.Keys) { $lines += "${k}: $($h[$k])" }
                $q = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $st.Write($q, 0, $q.Length); if ($Bytes.Length) { $st.Write($Bytes, 0, $Bytes.Length) }
                $sr = New-Object IO.StreamReader($st); $t = $sr.ReadToEnd()
            } finally { $c.Close() }
            return [pscustomobject]@{ Status = [int](($t -split ' ')[1]); Text = ($t -split "`r`n`r`n", 2)[1] }
        }
        Check 'Choose a logo: a png is stored in the logo upload folder (the UploadDir seam) and its full path comes back; a fake one is refused (415) and leaves no file; nothing is written to brand.json; the look shows it as the mark and it is served' {
            Set-BrFixture; $h0 = Get-BrHash
            $r = Send-BrUp $brPng 'My Logo.png'; if ($r.Status -ne 200) { throw "a png answered $($r.Status): $($r.Text)" }
            $d = ($r.Text | ConvertFrom-Json).data; Test-WsSame $d.Full (Join-Path $brLogoDir 'My Logo.png') 'the stored path'
            if (-not [IO.File]::Exists($d.Full)) { throw 'the file is not in the logo folder' }
            $fake = Send-BrUp ([Text.Encoding]::ASCII.GetBytes('<script>alert(1)</script> not a picture at all')) 'fake.png'; Test-WsSame $fake.Status 415 'a fake png'
            if ([IO.File]::Exists((Join-Path $brLogoDir 'fake.png'))) { throw 'the fake file was kept' }
            Test-WsSame (Get-BrHash) $h0 'brand.json after the upload'
            if ((Get-Content $wb.Log -Raw) -notmatch 'brand\.logo : logo chosen: My Logo\.png \(png, \d+ bytes\)') { throw 'the upload is not in the log' }
            $b2 = $base.PSObject.Copy(); $b2.logo = $d.Full
            $l = Get-BrJson $wb (Get-BrLookUrl $b2); Test-WsSame $l.Mark.Logo '/api/brand/logo?f=My%20Logo.png' 'the mark'; Test-WsSame $l.Preview.Who.Logo '/api/brand/logo?f=My%20Logo.png' 'the avatar'; Test-WsSame $l.Mark.HasLogoFile $true 'Use letters offered'
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'logo-set' '' $d.Full); Test-WsSame $l.Brand.logo $d.Full 'logo-set'; Test-WsSame $l.Mark.Logo '/api/brand/logo?f=My%20Logo.png' 'the mark by logo-set'
            $r = Invoke-WsRaw $wb.Port '/api/brand/logo?f=My%20Logo.png' @{ 'X-Clip-Token' = $wb.Token }; Test-WsSame $r.Status 200 'served'; Test-WsSame ($r.Headers['content-type'] -join '') 'image/png' 'its type'; Test-WsSame $r.Body.Length $brPng.Length 'its bytes'
            Test-WsSame (Get-BrHash) $h0 'brand.json after the look'
        }
        Check 'a logo picture may be .png .jpg .jpeg .webp or .bmp in the logo folder, and only there: a name outside it, a path in it that is not a file, or an extension not offered is 404' {
            $riff = [Text.Encoding]::ASCII.GetBytes('RIFF') + [byte[]](4, 0, 0, 0) + [Text.Encoding]::ASCII.GetBytes('WEBPVP8 ') + (New-Object byte[] 8)
            [IO.File]::WriteAllBytes((Join-Path $brLogoDir 'a.webp'), $riff); [IO.File]::WriteAllBytes((Join-Path $brLogoDir 'b.bmp'), (New-Object byte[] 30)); [IO.File]::WriteAllBytes((Join-Path $brLogoDir 'c.jpeg'), [byte[]](0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0)); [IO.File]::WriteAllText((Join-Path $brLogoDir 'd.txt'), 'x')
            foreach ($x in @(@('a.webp', 'image/webp'), @('b.bmp', 'image/bmp'), @('c.jpeg', 'image/jpeg'))) { $r = Invoke-WsRaw $wb.Port "/api/brand/logo?f=$($x[0])" @{ 'X-Clip-Token' = $wb.Token }; Test-WsSame $r.Status 200 $x[0]; Test-WsSame ($r.Headers['content-type'] -join '') $x[1] "$($x[0]) type" }
            foreach ($q in 'f=d.txt', 'f=nothing.png', 'f=..%5C..%5Cbrand.json', 'f=..%2Fbrand.json', 'f=%2e%2e', 'f=C%3A%5CWindows%5Cwin.ini') { $r = Invoke-WsRaw $wb.Port "/api/brand/logo?$q" @{ 'X-Clip-Token' = $wb.Token }; if ($r.Status -ne 404) { throw "$q answered $($r.Status)" } }
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'logo-set' '' (Join-Path $brLogoDir 'a.webp')); Test-WsSame $l.Mark.Logo '/api/brand/logo?f=a.webp' 'a webp is the mark'
        }
        Check 'Save brand writes a chosen logo (brand.logo = the stored path); a logo path outside the logo folder, a missing file in it, a relative path or a .txt is refused (400, in the look and in Save) and brand.json is not changed; "" (Use letters) is kept' {
            Set-BrFixture; $full = Join-Path $brLogoDir 'My Logo.png'; $h0 = Get-BrHash
            $b2 = $base.PSObject.Copy(); $b2.logo = $full
            $r = Invoke-WsPost $wb $sb '/api/brand/save' (ConvertTo-Json -Compress -Depth 5 @{ brand = $b2 }); if ($r.Status -ne 200) { throw "save answered $($r.Status): $($r.Text)" }
            Test-WsSame (Get-Brand).logo $full 'brand.logo in the scratch brand.json'
            Test-WsSame (($r.Text | ConvertFrom-Json).data.Brand.logo) $full 'the answer'
            if ((Get-Content $wb.Log -Raw) -notmatch 'brand\.save : brand saved') { throw 'the save is not in the log' }
            $h1 = Get-BrHash
            $outside = Join-Path $wsTmp 'outside.png'; [IO.File]::WriteAllBytes($outside, $brPng)
            $sub = Join-Path $brLogoDir 'sub'; [void](New-Item -ItemType Directory -Force $sub); [IO.File]::WriteAllBytes((Join-Path $sub 'deep.png'), $brPng)
            foreach ($bad in $outside, (Join-Path $brLogoDir 'missing.png'), (Join-Path $brLogoDir 'd.txt'), (Join-Path $sub 'deep.png'), ($brLogoDir + '\..\..\outside.png'), 'My Logo.png', 'uploads-logo\My Logo.png') {
                $j = ConvertTo-Json -Compress -Depth 5 @{ brand = @{ logo = $bad } }
                $r = Invoke-WsPost $wb $sb '/api/brand/save' $j; if ($r.Status -ne 400) { throw "save of '$bad' answered $($r.Status)" }
                $r = Invoke-WsRaw $wb.Port (Get-BrLookUrl (ConvertTo-Json -Compress @{ logo = $bad })) @{ 'X-Clip-Token' = $wb.Token }; if ($r.Status -ne 400) { throw "look of '$bad' answered $($r.Status)" }
                $r = Invoke-WsRaw $wb.Port (Get-BrLookUrl $base 'logo-set' '' $bad) @{ 'X-Clip-Token' = $wb.Token }; if ($r.Status -ne 400) { throw "logo-set of '$bad' answered $($r.Status)" }
            }
            Test-WsSame (Get-BrHash) $h1 'brand.json after the refusals'
            $b3 = $base.PSObject.Copy(); $b3.logo = ''; $r = Invoke-WsPost $wb $sb '/api/brand/save' (ConvertTo-Json -Compress -Depth 5 @{ brand = $b3 }); Test-WsSame $r.Status 200 'Use letters'; Test-WsSame (Get-Brand).logo '' 'logo taken off'
            Set-BrFixture
        }

        # ---------- Save brand ----------
        Check 'SAVE BRAND writes the brand through Save-Brand into the scratch brand.json (the numbers and covers on record kept from the file, the next number only when he set it) and writes its line to the log' {
            $l = Get-BrJson $wb (Get-BrLookUrl $base 'kit' 'courtside')
            $r = Invoke-WsPost $wb $sb '/api/brand/save' (ConvertTo-Json -Compress -Depth 5 @{ brand = $l.Brand }); if ($r.Status -ne 200) { throw "save answered $($r.Status): $($r.Text)" }
            $s = Get-Brand; Test-BrSameBrand $s (Set-BrandKit (Get-Brand) 'courtside') 'saved'
            Test-WsSame $s.template $script:BrandKits.courtside.template 'template'; Test-WsSame $s.numbers['asleep talking'] 2 'the number on record kept'; Test-WsSame @($s.recent).Count 1 'the cover on record kept'; Test-WsSame $s.nextNumber 3 'next number kept'
            $log = Get-Content $wb.Log -Raw; if ($log -notmatch [regex]::Escape("brand.save : brand saved ($($s.template) cover, $($s.pair) type, accent $($s.accent), on frame one) (brand.json)")) { throw "not in the log: $log" }
            $l2 = Get-BrJson $wb (Get-BrLookUrl $l.Brand 'next' '' '12'); $r = Invoke-WsPost $wb $sb '/api/brand/save' (ConvertTo-Json -Compress -Depth 5 @{ brand = $l2.Brand }); Test-WsSame $r.Status 200 'save 2'; Test-WsSame (Get-Brand).nextNumber 12 'the next number he set'
            Test-WsSame ((($r.Text | ConvertFrom-Json).data.Brand).nextNumberSet) $false 'the answer is the saved brand'
            Set-BrFixture
        }
        Check 'SAVE BRAND is a guarded action: refused without the form token or the Origin (403), as a GET (404), too long (413), and with a brand the engine would not keep (400); the file is unchanged each time' {
            $h = Get-BrHash; $ok = ConvertTo-Json -Compress -Depth 5 @{ brand = $base }
            $r = Invoke-WsPost $wb $sb '/api/brand/save' $ok -Drop @('X-Clip-Form'); Test-WsSame $r.Status 403 'no form token'
            $r = Invoke-WsPost $wb $sb '/api/brand/save' $ok -Drop @('Origin'); Test-WsSame $r.Status 403 'no Origin'
            $r = Invoke-WsRaw $wb.Port '/api/brand/save' @{ 'X-Clip-Token' = $wb.Token }; Test-WsSame $r.Status 404 'a GET'
            $r = Invoke-WsPost $wb $sb '/api/brand/save' ('{"brand":{"name":"' + ('n' * 9000) + '"}}'); Test-WsSame $r.Status 413 'too long'
            foreach ($j in '{}', '{"brand":"x"}', '{"brand":{"numbers":{"a":1}}}', '{"brand":{"ledgerMine":true}}', '{"brand":{"accent":"yellow"}}', '{"brand":{"caps":"yes"}}', '{"brand":{"template":"nope"}}', '{"brand":{"logo":"C:\\x.png"}}', '{"brand":{"nextNumber":0}}', '{"brand":{"handle":"a\nb"}}') {
                $r = Invoke-WsPost $wb $sb '/api/brand/save' $j; if ($r.Status -ne 400) { throw "$j answered $($r.Status)" }
            }
            Test-WsSame (Get-BrHash) $h 'the file'
            if ((Get-Content $wb.Log -Raw) -notmatch 'brand.save refused \(400\)') { throw 'a refusal is not in the log' }
        }
    } finally { Stop-WsServer $wb }

    Check 'with no clips at all the samples are the engine''s stock headlines for what he makes, on plain tiles with no frame, no count and no gradient; with no brand saved the first tab is Kits' {
        $none = Join-Path $wsTmp 'no-recs'; New-Item -ItemType Directory -Force (Join-Path $none 'Highlights') | Out-Null
        Remove-Item -LiteralPath $brFile -ErrorAction SilentlyContinue
        $wsRecsWas = $wsRecs; $wsRecs = $none; $wn = $null
        try {
            $wn = Start-WsServer @('-TestHooks', '-Seam', $brSeam); $wsRecs = $wsRecsWas
            [IO.File]::WriteAllText($wn.Settings, '{"contentKind":"reaction"}')
            $x = Get-BrJson $wn '/api/brand'
            Test-WsSame $x.FirstTab 'kits' 'first tab'; Test-WsSame $x.Look.Preview.Mine $false 'mine'; Test-WsSame @($x.Samples).Count 0 'samples'
            Test-WsSame @($x.Look.Preview.Tiles).Count 9 'tiles'
            Test-WsSame $x.Look.Preview.Tiles[0].Title 'the FINAL CHORUS got him' 'the reaction stock'
            foreach ($t in $x.Look.Preview.Tiles) { Test-WsSame $t.Frame '' 'frame'; if ($t.Cover.Nodes[0].s -notmatch 'background:var\(--stage\)$') { throw "tile background: $($t.Cover.Nodes[0].s)" } }
            if ((Invoke-WsRaw $wn.Port '/api/brand' @{ 'X-Clip-Token' = $wn.Token }).Text -match 'hsl\(|\d+\.\dK\b|\\u25b7') { throw 'a stock gradient or a count' }
            if (Test-Path -LiteralPath $brFile) { throw 'reading made a brand file' }
        } finally { Stop-WsServer $wn; $wsRecs = $wsRecsWas; Set-BrFixture }
    }

    # ---------- the page itself, in headless Edge ----------
    if (-not $brEdge) { Skip 'the Brand page in headless Edge: Microsoft Edge is not on this PC' }
    else {
        $wq = $null; $edge = $null
        try {
            Set-BrFixture
            $wq = Start-WsServer @('-TestHooks', '-Seam', $brSeam)
            $edge = Start-WebEdge ($wq.Url + '&page=brand&menu=folded') -TmpDir $wsTmp; $script:brE = $edge
            $n = [Math]::Min(9, $samples.Count)
            if (-not (Wait-BrJs "document.documentElement.getAttribute('data-ready') === '1' && document.querySelectorAll('#br-grid .br-cover').length === $n" 30000)) { throw 'the page did not load its covers' }
            Wait-BrIdle
            Check "the page loads in headless Edge: $n covers in nine places, the newest in the phone, the headlines fitted inside their boxes, no view count, the page's own words not in Inter, frames from /api/brand/frame" {
                $o = Invoke-BrJs '(function () { var hd = Array.prototype.map.call(document.querySelectorAll(''#br-grid .br-tile''), function (t) { var h = t.querySelector(''.hd''); return h ? h.textContent : ''''; }); var over = Array.prototype.filter.call(document.querySelectorAll(''#br-pv .hd''), function (e) { return e.scrollWidth > e.clientWidth + 1 || e.offsetHeight > +e.dataset.maxh; }).length; var res = performance.getEntriesByType(''resource'').filter(function (r) { return r.name.indexOf(''/api/brand/frame?i='') >= 0; }).length; return { slots: document.querySelectorAll(''#br-grid .br-tile'').length, hd: hd, phone: (document.querySelector(''#br-phone .hd'') || {}).textContent, over: over, text: document.getElementById(''br-pv'').textContent, font: getComputedStyle(document.getElementById(''br-name-shown'')).fontFamily + ''|'' + getComputedStyle(document.getElementById(''br-says'')).fontFamily, frames: res, says: document.getElementById(''br-says'').textContent, tab: document.querySelector(''#br-tabs [aria-selected="true"]'').textContent }; })()'
                Test-WsSame $o.slots 9 'slots'
                for ($i = 0; $i -lt $n; $i++) { Test-WsSame $o.hd[$i] $samples[$i].Title "tile $i" }
                Test-WsSame $o.phone $samples[0].Title 'phone'; Test-WsSame $o.over 0 'headlines outside their box'
                if ($o.text -match '\d+(\.\d)?K\b' -or $o.text.Contains([string][char]0x25B7) -or $o.text.Contains([string][char]0xB7)) { throw "a count or a middle dot: $($o.text)" }
                if ($o.font -match 'Inter') { throw "the page's own words are in $($o.font)" }
                if ($o.frames -lt 1) { throw 'no frame was asked for' }
                Test-WsSame $o.tab 'Cover' 'the first tab'; Test-WsSame $o.says 'Poster type, Marquee cover' 'the sheet'
            }
            Check 'Tab order: Undo changes, SAVE BRAND, Try a headline, the Cover tab, the chosen template, then the cover''s rows; each with a visible focus ring' {
                Invoke-BrJs 'document.activeElement && document.activeElement.blur(); window.focus(); document.body.tabIndex = -1; document.body.focus(); 1' | Out-Null
                $seq = @(); $rings = @()
                foreach ($i in 1..7) { Send-BrKey 'Tab'; $seq += (Invoke-BrJs $brActive); $rings += (Invoke-BrJs $brFocusRing) }
                $want = @('br-undo:Undo changes', 'br-save:Save brand', 'br-sample:', 'tab:Cover', 'radio:Marquee cover', 'br-serieson:Series on every cover', 'radio:Off')
                for ($i = 0; $i -lt $want.Count; $i++) { if ($seq[$i] -notlike "$($want[$i])*") { throw "Tab $($i + 1) went to '$($seq[$i])' (wanted $($want[$i])); all: $($seq -join ' > ')" } }
                if (@($rings | Where-Object { -not $_ }).Count) { throw "no focus ring at: $($seq -join ' > ') / $($rings -join ',')" }
                [void]$wsNotes.Add("Brand page Tab order: $($seq -join ' > ')")
            }
            Check 'the arrow keys choose a template (the engine makes the change, the preview follows, Not saved yet.); Enter on Undo changes puts back the saved brand' {
                Invoke-BrJs 'document.querySelector(''#br-tpls [aria-checked="true"]'').focus(); 1' | Out-Null
                Send-BrKey 'Right'; Wait-BrIdle
                $o = Invoke-BrJs '({ t: ClipStudio.shell.defs.brand._state.brand.template, says: document.getElementById(''br-says'').textContent, st: document.getElementById(''br-status'').textContent, f: document.activeElement.getAttribute(''aria-label'') })'
                Test-WsSame $o.t 'masthead' 'template'; Test-WsSame $o.says 'Poster type, Masthead cover' 'the sheet'; Test-WsSame $o.st 'Not saved yet.' 'status'; Test-WsSame $o.f 'Masthead cover' 'focus moved'
                Invoke-BrJs 'document.getElementById(''br-undo'').focus(); 1' | Out-Null; Send-BrKey 'Enter'; Wait-BrIdle; [void](Wait-WebJs $script:brE "document.getElementById('br-status').textContent === 'Back to the saved brand.'" 10000)      # the reload can take longer than the idle wait under the full suite's load
                $o = Invoke-BrJs '({ t: ClipStudio.shell.defs.brand._state.brand.template, st: document.getElementById(''br-status'').textContent, d: ClipStudio.shell.defs.brand._state.dirty })'
                Test-WsSame $o.t 'marquee' 'back'; Test-WsSame $o.st 'Back to the saved brand.' 'status'; Test-WsSame $o.d $false 'dirty'
            }
            Check 'Kits: Space on a kit puts it on (Set-BrandKit through the route) and its line shows; Space on SAVE BRAND saves it to the scratch brand.json with its log line' {
                Invoke-BrJs '(function () { document.querySelector(''#br-tabs [data-value="kits"]'').click(); return 1; })()' | Out-Null
                Invoke-BrJs 'document.querySelector(''#br-kits [data-value="gallery"]'').focus(); 1' | Out-Null; Send-BrKey 'Space'; Wait-BrIdle
                $o = Invoke-BrJs '({ k: ClipStudio.shell.defs.brand._state.brand.kit, says: document.getElementById(''br-kitsays'').textContent, panel: !document.getElementById(''br-tab-kits'').hidden })'
                Test-WsSame $o.k 'gallery' 'kit'; Test-WsSame $o.panel $true 'the Kits panel'; if (-not $o.says.StartsWith($script:BrandKits.gallery.label)) { throw "the line says '$($o.says)'" }
                Invoke-BrJs 'document.getElementById(''br-save'').focus(); 1' | Out-Null; Send-BrKey 'Space'
                if (-not (Wait-BrJs 'document.getElementById(''br-status'').textContent.indexOf(''Saved.'') === 0')) { throw "status: $(Invoke-BrJs 'document.getElementById(''br-status'').textContent')" }
                Test-WsSame (Get-Brand).kit 'gallery' 'saved kit'; Test-WsSame (Get-Brand).template 'keyline' 'saved template'
                if ((Get-Content $wq.Log -Raw) -notmatch 'brand.save : brand saved \(keyline cover') { throw 'not in the log' }
                Test-WsSame (Invoke-BrJs 'document.getElementById(''br-status'').title') 'Saved. Every clip made from now on gets this brand. To put it on a clip you already made, make that clip again.' 'the whole sentence in the tooltip'
            }
            Check 'Try a headline: typed words go on the newest tile and the phone, the punch words in the accent; the swear starred' {
                Invoke-BrJs 'document.getElementById(''br-sample'').focus(); 1' | Out-Null
                [void](Invoke-BrCdp 'Input.insertText' @{ text = 'the FINAL *chorus* hit' }); Wait-BrIdle
                $o = Invoke-BrJs '(function () { var h = document.querySelector(''#br-grid .br-tile .hd''), p = document.querySelector(''#br-phone .hd''); var b = h.querySelector(''b''); return { t: h.textContent, p: p.textContent, b: h.querySelectorAll(''b'').length, col: b ? getComputedStyle(b).color : '''', acc: ClipStudio.shell.defs.brand._state.brand.accent, d: ClipStudio.shell.defs.brand._state.dirty }; })()'
                Test-WsSame $o.t 'the FINAL chorus hit' 'tile 0'; Test-WsSame $o.p 'the FINAL chorus hit' 'phone'; if ($o.b -lt 1) { throw 'no punch words' }; Test-WsSame $o.d $false 'a sample is not a change'
                $hex = $o.acc; $want = "rgb($([Convert]::ToInt32($hex.Substring(1, 2), 16)), $([Convert]::ToInt32($hex.Substring(3, 2), 16)), $([Convert]::ToInt32($hex.Substring(5, 2), 16)))"
                Test-WsSame $o.col $want 'the punch colour'
                Invoke-BrJs '(function () { var i = document.getElementById(''br-sample''); i.value = ''''; i.dispatchEvent(new Event(''input'')); return 1; })()' | Out-Null; Wait-BrIdle
            }
            Check 'Identity: a typed name signs the page (the monogram on the accent); Choose a logo is there to press; the two switches work by keyboard' {
                Invoke-BrJs '(function () { document.querySelector(''#br-tabs [data-value="identity"]'').click(); document.getElementById(''br-name'').focus(); return 1; })()' | Out-Null
                [void](Invoke-BrCdp 'Input.insertText' @{ text = 'Darriel Live' }); Wait-BrIdle
                $o = Invoke-BrJs '({ n: document.getElementById(''br-name-shown'').textContent, av: document.getElementById(''br-avatar'').textContent, disc: document.getElementById(''br-disc'').textContent, logo: document.getElementById(''br-logo'').disabled, file: document.getElementById(''br-logofile'').accept, letters: document.getElementById(''br-letters'').hidden })'
                Test-WsSame $o.n 'Darriel Live' 'name shown'; Test-WsSame $o.av 'DL' 'avatar'; Test-WsSame $o.disc 'DL' 'the mark'; Test-WsSame $o.logo $false 'Choose a logo on'; Test-WsSame $o.letters $true 'Use letters hidden (no logo)'
                Test-WsSame $o.file 'image/png,image/jpeg,image/webp,image/bmp' 'the picture kinds the file box takes'
                Invoke-BrJs 'document.getElementById(''br-markon'').focus(); 1' | Out-Null; Send-BrKey 'Space'; Wait-BrIdle
                Test-WsSame (Invoke-BrJs 'ClipStudio.shell.defs.brand._state.brand.markOn') $true 'markOn by Space'
                Invoke-BrJs 'document.getElementById(''br-sign'').focus(); 1' | Out-Null; Send-BrKey 'Enter'; Wait-BrIdle
                Test-WsSame (Invoke-BrJs 'ClipStudio.shell.defs.brand._state.brand.sign') $true 'sign by Enter'
            }
            Check 'Choose a logo in the page: a picture sent through the file box is stored in the logo folder and becomes the mark and the avatar (Not saved yet.); brand.json is untouched until SAVE BRAND writes it; Use letters takes it off' {
                $b64 = [Convert]::ToBase64String($brPng); $h0 = Get-BrHash; $was = @(Get-ChildItem -LiteralPath $brLogoDir -File).Count
                Invoke-BrJs "(function () { var s = atob('$b64'), a = new Uint8Array(s.length); for (var i = 0; i < s.length; i++) { a[i] = s.charCodeAt(i); } var dt = new DataTransfer(); dt.items.add(new File([a], 'page logo.png', { type: 'image/png' })); var f = document.getElementById('br-logofile'); f.files = dt.files; f.dispatchEvent(new Event('change')); return 1; })()" | Out-Null
                if (-not (Wait-BrJs "ClipStudio.shell.defs.brand._state.brand.logo && document.querySelector('#br-disc img') && document.querySelector('#br-avatar img')" 15000)) { throw 'the logo did not become the mark' }
                Wait-BrIdle
                $o = Invoke-BrJs '({ logo: ClipStudio.shell.defs.brand._state.brand.logo, st: document.getElementById(''br-status'').textContent, disc: document.querySelector(''#br-disc img'').getAttribute(''src''), av: document.querySelector(''#br-avatar img'').getAttribute(''src''), ok: document.querySelector(''#br-disc img'').naturalWidth, letters: document.getElementById(''br-letters'').hidden })'
                Test-WsSame $o.logo (Join-Path $brLogoDir 'page logo.png') 'the logo in the brand being edited'; Test-WsSame $o.st 'Not saved yet.' 'status'; Test-WsSame $o.disc '/api/brand/logo?f=page%20logo.png' 'the mark picture'; Test-WsSame $o.av $o.disc 'the avatar picture'; Test-WsSame $o.ok 1 'the picture loaded'; Test-WsSame $o.letters $false 'Use letters offered'
                Test-WsSame (Get-BrHash) $h0 'brand.json before Save'
                Invoke-BrJs 'document.getElementById(''br-save'').focus(); 1' | Out-Null; Send-BrKey 'Space'
                if (-not (Wait-BrJs 'document.getElementById(''br-status'').textContent.indexOf(''Saved.'') === 0' 15000)) { throw 'not saved' }
                Test-WsSame (Get-Brand).logo (Join-Path $brLogoDir 'page logo.png') 'brand.logo saved'
                Invoke-BrJs 'document.getElementById(''br-letters'').click(); 1' | Out-Null; Wait-BrIdle
                Test-WsSame (Invoke-BrJs 'ClipStudio.shell.defs.brand._state.brand.logo') '' 'Use letters'; Test-WsSame (Get-Brand).logo (Join-Path $brLogoDir 'page logo.png') 'still saved until Save'
                Invoke-BrJs 'document.getElementById(''br-save'').focus(); 1' | Out-Null; Send-BrKey 'Space'; Start-Sleep -Milliseconds 600
                Test-WsSame (Get-Brand).logo '' 'logo taken off and saved'
            }
            Check 'no tab body needs a scroll in the 1448 x 889 window (every tab), and Undo changes is 15 px like the page''s other main words' {
                $o = Invoke-BrJs '(function () { var out = [], b = document.getElementById(''br-body''); [''kits'', ''identity'', ''colour'', ''type'', ''cover'', ''more''].forEach(function (t) { document.querySelector(''#br-tabs [data-value="'' + t + ''"]'').click(); out.push(t + '':'' + b.scrollHeight + ''/'' + b.clientHeight); }); return { out: out, vw: innerWidth, vh: innerHeight, undo: getComputedStyle(document.getElementById(''br-undo'')).fontSize }; })()'
                foreach ($x in @($o.out)) { $p = $x -split '[:/]'; if ([int]$p[1] -gt [int]$p[2]) { throw "the $($p[0]) tab scrolls: $x" } }
                Test-WsSame $o.undo '15px' 'Undo changes'
                [void]$wsNotes.Add("Brand tab bodies in a $($o.vw) x $($o.vh) viewport (scrollHeight/clientHeight): $(@($o.out) -join ' ')")
            }
            Check 'Colour: a swatch chosen with the keyboard and a code typed into the field both change the colour (Set-BrandPaletteColour), the field and the sheet follow' {
                Invoke-BrJs '(function () { document.querySelector(''#br-tabs [data-value="colour"]'').click(); document.querySelector(''#br-sw-accent [data-value="#E8336D"]'').focus(); return 1; })()' | Out-Null
                Send-BrKey 'Enter'; Wait-BrIdle
                $o = Invoke-BrJs '({ a: ClipStudio.shell.defs.brand._state.brand.accent, hex: document.getElementById(''br-hex-accent'').value, sheet: getComputedStyle(document.querySelector(''#br-sheet .sw p'')).backgroundColor })'
                Test-WsSame $o.a '#E8336D' 'accent'; Test-WsSame $o.hex '#E8336D' 'field'; Test-WsSame $o.sheet 'rgb(232, 51, 109)' 'sheet'
                Invoke-BrJs '(function () { var i = document.getElementById(''br-hex-ink''); i.focus(); i.select(); return 1; })()' | Out-Null
                [void](Invoke-BrCdp 'Input.insertText' @{ text = '10231C' }); Wait-BrIdle
                Test-WsSame (Invoke-BrJs 'ClipStudio.shell.defs.brand._state.brand.ink') '#10231C' 'ink typed'
            }
            Check 'Type and Cover: only the pairs this PC can draw are offered; a pair changes the sheet; Classic shows its own rows (Shape, Sits, Tilt) in place of Series, Number and Picture' {
                $on = @(Get-BrandPairNames)
                $o = Invoke-BrJs '(function () { document.querySelector(''#br-tabs [data-value="type"]'').click(); return Array.prototype.map.call(document.querySelectorAll(''#br-pairs .ui-dial-opt''), function (b) { return b.dataset.value; }); })()'
                Test-WsSame (@($o) -join ',') ($on -join ',') 'pairs offered'
                Invoke-BrJs 'document.querySelector(''#br-pairs [data-value="swiss"]'').click(); 1' | Out-Null; Wait-BrIdle
                Test-WsSame (Invoke-BrJs 'document.getElementById(''br-says'').textContent') "Swiss type, $($script:CoverTemplates[(Invoke-BrJs 'ClipStudio.shell.defs.brand._state.brand.template')].label) cover" 'sheet'
                Invoke-BrJs '(function () { document.querySelector(''#br-tabs [data-value="cover"]'').click(); document.querySelector(''#br-tpls [data-value="classic"]'').click(); return 1; })()' | Out-Null; Wait-BrIdle
                $o = Invoke-BrJs '({ c: !document.getElementById(''br-classicopts'').hidden, t: document.getElementById(''br-tplopts'').hidden, rows: Array.prototype.map.call(document.querySelectorAll(''#br-classicopts .br-rowlabel''), function (e) { return e.textContent; }).join(''|''), cover: !!document.querySelector(''#br-grid .br-tile .box'') })'
                Test-WsSame $o.c $true 'classic rows'; Test-WsSame $o.t $true 'template rows hidden'; Test-WsSame $o.rows 'Shape|Sits|Tilt' 'rows'; Test-WsSame $o.cover $true 'the covers are Classic blocks'
            }
            Check 'every click target is at least 44 px; gold is on SAVE BRAND only (the brand''s own colours in the preview aside)' {
                $o = Invoke-BrJs '(function () { var small = []; Array.prototype.forEach.call(document.querySelectorAll(''#page-brand button, #page-brand input''), function (b) { var r = b.getBoundingClientRect(); if (r.width && r.height && (r.height < 43.5 || r.width < 43.5)) { small.push((b.id || b.getAttribute(''aria-label'') || b.textContent.trim().slice(0, 20)) + '' '' + r.width + ''x'' + r.height); } }); var gold = Array.prototype.filter.call(document.querySelectorAll(''#page-brand *''), function (e) { if (e.closest(''#br-pv'') || e.classList.contains(''br-sw'')) { return false; } var c = getComputedStyle(e); return c.backgroundColor === ''rgb(255, 176, 0)'' || c.color === ''rgb(255, 176, 0)''; }).map(function (e) { return e.id || e.className; }); return { small: small, gold: gold }; })()'
                if (@($o.small).Count) { throw "under 44 px: $($o.small -join ', ')" }
                Test-WsSame (@($o.gold) -join ',') 'br-save' 'gold'
            }
            Check 'leaving the page with changes keeps them (Clip-Brand.ps1:437 saves on leaving): the scratch brand.json has the Classic template after going to another page' {
                Invoke-BrJs 'ClipStudio.showPage(''socials''); 1' | Out-Null
                $until = (Get-Date).AddSeconds(10); while ((Get-Date) -lt $until -and (Get-Brand).template -ne 'classic') { Start-Sleep -Milliseconds 200 }
                Test-WsSame (Get-Brand).template 'classic' 'saved on leaving'; Test-WsSame (Get-Brand).ink '#10231C' 'the typed ink too'
            }
        } finally { if ($edge) { Stop-WebEdge $edge; $script:brE = $null }; Stop-WsServer $wq }
    }
} finally {
    if ($brBfWas) { $script:BrandFile = $brBfWas }
    foreach ($k in $brEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $brEnv[$k]) }
    $now = $(if (Test-Path -LiteralPath $brAppFile) { [IO.File]::ReadAllBytes($brAppFile) } else { $null })
    $same = ($null -eq $now -and $null -eq $brAppBytes) -or ($null -ne $now -and $null -ne $brAppBytes -and [Convert]::ToBase64String($now) -eq [Convert]::ToBase64String($brAppBytes))
    Check 'the app''s own brand.json is exactly as it was before the run' { if (-not $same) { if ($null -eq $brAppBytes) { Remove-Item -LiteralPath $brAppFile } else { [IO.File]::WriteAllBytes($brAppFile, $brAppBytes) }; throw 'it changed (put back)' } }
}

foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
