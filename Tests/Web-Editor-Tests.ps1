# The clip editor as a local web page (Routes\editor.ps1, Web\pages\editor): its routes run for real against a COPY of the fresh test recordings (one recording's notes,
# its five finished clips and two of its found clips; never the recording itself), made in a temp folder for each run, so every write lands in that copy and nowhere else.
# The sounds folder is a temp folder with two small WAV files (the SoundsDir seam), and "make" and "ask" run Tests\Web-Editor-Standin.ps1 (the StandIn seam: it records what it was
# asked and changes nothing), so no AI is called and nothing is rendered. "Previous version" (-Undo) runs the real Change-Clip.ps1 through that stand-in: it calls no AI and makes nothing new.
# Frame copied from Tests\Web-Library-Tests.ps1 (Invoke-WsRaw, Start-WsServer, Get-WsSession, Invoke-WsPost).
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Editor-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The clip editor's routes (PowerShell $($PSVersionTable.PSVersion)):"

$edSrc = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$edRecName = '2026-10-17 22-19-16'
$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-editor-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $wsTmp)
$wsNotes = New-Object Collections.ArrayList

# ---------- the frame (COPIED FROM Tests\Web-Library-Tests.ps1) ----------
function Invoke-WsRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [switch]$Chunked, [int]$TimeoutMs = 120000) {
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
function Start-WsServer([string[]]$More = @(), [string]$Instance = '') {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    if (-not $Instance) { $Instance = "test-$tag" }
    $set = Join-Path $wsTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $wsTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $wsTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wsServer, '-PrintUrl', '-Recordings', $script:edRecs, '-Instance', $Instance, '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); HostName = $u.Host; Settings = $set; Seen = $seen; Log = $log; Instance = $Instance }
}
function Stop-WsServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-WsSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-WsSession($s) {
    $r = Invoke-WsRaw $s.Port ('/?t=' + $s.Token)
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-WsPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}, [string[]]$Drop = @()) {
    $h = [ordered]@{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    foreach ($k in $Drop) { $h.Remove($k) }
    $ht = @{}; foreach ($k in $h.Keys) { $ht[$k] = $h[$k] }
    return (Invoke-WsRaw $s.Port $Path $ht 'POST' '' $Json)
}
# ---------- this page's own helpers ----------
# PowerShell 7 turns a text that looks like a time into a date when it reads JSON; the page reads the text, so the test keeps the text as it is
function ConvertFrom-EdJson([string]$t) { if ($PSVersionTable.PSVersion.Major -ge 7) { return ($t | ConvertFrom-Json -DateKind String) }; return ($t | ConvertFrom-Json) }
function Get-EdJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return (ConvertFrom-EdJson $r.Text) }
function Get-EdRaw($s, [string]$Path, [hashtable]$Extra = @{}) { $h = @{ 'X-Clip-Token' = $s.Token }; foreach ($k in $Extra.Keys) { $h[$k] = $Extra[$k] }; return (Invoke-WsRaw $s.Port $Path $h) }
function Wait-EdJob($s, [string]$Id, [int]$Seconds = 120) {
    $until = (Get-Date).AddSeconds($Seconds)
    do { Start-Sleep -Milliseconds 400; $v = Get-EdJson $s "/api/jobs/status?id=$Id" } while ($v.State -eq 'running' -and (Get-Date) -lt $until)
    return $v
}
function Invoke-EdPost($s, $sess, [string]$Path, $Obj, [string[]]$Drop = @()) { return (Invoke-WsPost $s $sess $Path (ConvertTo-Json -InputObject $Obj -Depth 8 -Compress) @{} $Drop) }
# Starts a job and returns its id (the POST answers { ok, changed, data: { JobId } }).
function Start-EdJob($s, $sess, [string]$Path, $Obj) {
    $r = Invoke-EdPost $s $sess $Path $Obj; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }
    return [string](ConvertFrom-EdJson $r.Text).data.JobId
}
function Set-EdEnv([string]$Name, $Value) { [Environment]::SetEnvironmentVariable($Name, $(if ($null -eq $Value) { $null } else { [string]$Value }), 'Process') }
function Get-EdQ([string]$v) { return [Uri]::EscapeDataString($v) }
function Test-EdNear($a, $b, [string]$what, [double]$tol = 0.000001) { if ($null -eq $a -or $null -eq $b -or [Math]::Abs([double]$a - [double]$b) -gt $tol) { throw "$what : got '$a', wanted '$b'" } }
# What the stand-in recorded, one JSON line per run (it is written the moment the stand-in starts).
function Get-EdRecs { if (-not (Test-Path -LiteralPath $script:edRecFile)) { return @() }; return @(Get-Content -LiteralPath $script:edRecFile -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { ConvertFrom-EdJson $_ }) }
function Get-EdRecCount { if (-not (Test-Path -LiteralPath $script:edRecFile)) { return 0 }; return @(Get-Content -LiteralPath $script:edRecFile | Where-Object { $_.Trim() }).Count }
function Get-EdSoundNames { return (@(Get-ChildItem -LiteralPath $script:edSounds -File | Sort-Object Name | ForEach-Object { $_.Name }) -join '|') }
# The length ffmpeg reports, read here and not by the route's own function
function Get-EdFfDur([string]$f) {
    $r = Invoke-ClipFfmpeg (Get-ClipFfmpeg) @('-hide_banner', '-i', $f)
    $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)'); if (-not $m.Success) { throw "ffmpeg reported no Duration for $f" }
    return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, [Globalization.CultureInfo]::InvariantCulture)
}
function New-EdWav([int]$DataBytes, [double]$Freq) {
    $b = New-Object byte[] (44 + $DataBytes); $a = [Text.Encoding]::ASCII
    [Array]::Copy($a.GetBytes('RIFF'), 0, $b, 0, 4); [Array]::Copy([BitConverter]::GetBytes([int](36 + $DataBytes)), 0, $b, 4, 4); [Array]::Copy($a.GetBytes('WAVEfmt '), 0, $b, 8, 8)
    [Array]::Copy([BitConverter]::GetBytes([int]16), 0, $b, 16, 4); [Array]::Copy([BitConverter]::GetBytes([int16]1), 0, $b, 20, 2); [Array]::Copy([BitConverter]::GetBytes([int16]1), 0, $b, 22, 2)
    [Array]::Copy([BitConverter]::GetBytes([int]22050), 0, $b, 24, 4); [Array]::Copy([BitConverter]::GetBytes([int]44100), 0, $b, 28, 4); [Array]::Copy([BitConverter]::GetBytes([int16]2), 0, $b, 32, 2); [Array]::Copy([BitConverter]::GetBytes([int16]16), 0, $b, 34, 2)
    [Array]::Copy($a.GetBytes('data'), 0, $b, 36, 4); [Array]::Copy([BitConverter]::GetBytes([int]$DataBytes), 0, $b, 40, 4)
    for ($i = 0; $i -lt [int]($DataBytes / 2); $i++) { $v = [int16]([Math]::Sin(2 * [Math]::PI * $Freq * $i / 22050) * 8000); [Array]::Copy([BitConverter]::GetBytes($v), 0, $b, 44 + 2 * $i, 2) }
    return , $b
}
# One guarded upload of raw bytes to addsound, the way api.upload sends them: octet-stream, the name in X-Clip-Name.
function Send-EdUp($s, $sess, [byte[]]$Bytes, [string]$Name, [hashtable]$More = @{}, [string[]]$Drop = @()) {
    $h = @{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/octet-stream'; 'X-Clip-Name' = [Uri]::EscapeDataString($Name) }
    foreach ($k in $More.Keys) { $h[$k] = $More[$k] }; foreach ($k in $Drop) { $h.Remove($k) }
    $c = New-Object Net.Sockets.TcpClient; $c.Connect([Net.IPAddress]::Loopback, $s.Port)
    try {
        $st = $c.GetStream(); $lines = @('POST /api/editor/addsound HTTP/1.1', "Host: 127.0.0.1:$($s.Port)", 'Connection: close', "Content-Length: $($Bytes.Length)"); foreach ($k in $h.Keys) { $lines += "${k}: $($h[$k])" }
        $q = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $st.Write($q, 0, $q.Length); if ($Bytes.Length) { $st.Write($Bytes, 0, $Bytes.Length) }
        $sr = New-Object IO.StreamReader($st); $t = $sr.ReadToEnd()
    } finally { $c.Close() }
    return [pscustomobject]@{ Status = [int](($t -split ' ')[1]); Text = ($t -split "`r`n`r`n", 2)[1] }
}
function Format-EdTime([double]$sec) { return ('{0}:{1}' -f [int][Math]::Floor($sec / 60), ($sec % 60).ToString('00.0', [Globalization.CultureInfo]::InvariantCulture)) }
function Get-EdSongOf($e) {
    if ($e.PSObject.Properties['moment'] -and $e.moment -and $e.moment.PSObject.Properties['song'] -and $e.moment.song -and ([string]$e.moment.song.title).Trim()) { return ([string]$e.moment.song.title).Trim() }
    if ($e.PSObject.Properties['song'] -and $e.song -and ([string]$e.song.title).Trim()) { return ([string]$e.song.title).Trim() }
    return ''
}

# ---------- the files ----------
Check 'the page''s files are there; its script builds no HTML from text and never uses the browser''s own dialogs' {
    foreach ($f in 'Routes\editor.ps1', 'Web\pages\editor\page.js', 'Web\pages\editor\page.css', 'Tests\Web-Editor-Standin.ps1') { $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" } }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $root 'Web\pages\editor') -Filter '*.js')) { $x = [IO.File]::ReadAllText($f.FullName); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(', 'prompt(', 'localStorage') { if ($x.Contains($bad)) { throw "$($f.Name) uses $bad" } } }
}
Check 'the page''s files are ASCII only, with LF line endings; its styles are all scoped under #page-editor and type no colour of their own' {
    $files = @(Get-Item -LiteralPath (Join-Path $root 'Routes\editor.ps1'), (Join-Path $root 'Tests\Web-Editor-Standin.ps1'), $PSCommandPath)
    $pd = Join-Path $root 'Web\pages\editor'; if (Test-Path -LiteralPath $pd) { $files += @(Get-ChildItem -LiteralPath $pd -File) }
    foreach ($f in $files) {
        $b = [IO.File]::ReadAllBytes($f.FullName); foreach ($x in $b) { if ($x -gt 127) { throw "$($f.Name) has a byte over 127" } }
        if ($b -contains 13) { throw "$($f.Name) has a carriage return (CRLF line endings)" }
    }
    foreach ($f in @($files | Where-Object { $_.Extension -eq '.css' })) {
        foreach ($rule in ([IO.File]::ReadAllText($f.FullName) -replace '/\*[\s\S]*?\*/', '' -split '\}')) { $sel = ($rule -split '\{')[0].Trim(); if (-not $sel) { continue }; foreach ($one in $sel.Split(',')) { if (-not $one.Trim().StartsWith('#page-editor')) { throw "$($f.Name): '$($one.Trim())' is not under #page-editor" } } }
        if ([IO.File]::ReadAllText($f.FullName) -match '#[0-9a-fA-F]{3,6}\b(?![\w-])(?=[^{]*;)') { throw "$($f.Name) types a colour of its own: $($Matches[0])" }
    }
}
Check 'the route file makes no Windows-only call (no WPF, no hidden window, no Recycle Bin, no named mutex, no Explorer) and has no generic "run this"' {
    $x = [IO.File]::ReadAllText((Join-Path $root 'Routes\editor.ps1'))
    foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'VisualBasic', 'explorer', 'Invoke-Expression', 'ScriptBlock]::Create', 'Add-Type', 'notepad') { if ($x.Contains($bad)) { throw "it uses $bad" } }
    if ($x -match "'[A-Za-z]:\\") { throw 'a drive path is written into it' }
}

# ---------- the engine's own model (Editor-Model.ps1, engine piece P11): its pure parts, with no server and no recordings ----------
if (-not (Get-Command Get-ClipFfmpeg -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1') }
. (Join-Path $root 'Editor-Model.ps1')
Check 'the route keeps no copy of the WPF editor: no COPIED FROM block, and it loads Editor-Model.ps1' {
    $x = [IO.File]::ReadAllText((Join-Path $root 'Routes\editor.ps1'))
    if ($x.Contains('COPIED FROM')) { throw 'a COPIED FROM block is still in Routes\editor.ps1' }
    if (-not $x.Contains(". (Join-Path `$script:CoreRoot 'Editor-Model.ps1')")) { throw 'the route does not load Editor-Model.ps1' }
}
Check 'Editor-Model.ps1 is host-neutral: ASCII, LF, no WPF, no Windows-only call, no Windows folder or program name' {
    $f = Join-Path $root 'Editor-Model.ps1'; $b = [IO.File]::ReadAllBytes($f); foreach ($y in $b) { if ($y -gt 127) { throw 'a byte over 127' } }; if ($b -contains 13) { throw 'a carriage return' }
    $x = [IO.File]::ReadAllText($f)
    foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'VisualBasic', 'explorer', 'Add-Type', '$env:APPDATA', '$env:LOCALAPPDATA', '$env:WINDIR', '$env:TEMP', '.exe') { if ($x.Contains($bad)) { throw "it uses $bad" } }
    if ($x -match "'[A-Za-z]:\\") { throw 'a drive path is written into it' }
}
Check 'the sounds folder: the app''s tools\sounds exactly as today without CLIP_SOUNDS_DIR, that folder when it is set (engine list item 14)' {
    $was = $env:CLIP_SOUNDS_DIR
    try {
        $env:CLIP_SOUNDS_DIR = $null; Test-WsSame (Get-EditorSoundsDir) (Join-Path (Join-Path $root 'tools') 'sounds') 'default'
        $d = Join-Path $wsTmp 'unit-sounds'; [void](New-Item -ItemType Directory -Force $d)
        foreach ($n in 'b.wav', 'a.mp3', 'c.txt', 'd.ogg') { [IO.File]::WriteAllText((Join-Path $d $n), 'x') }
        $env:CLIP_SOUNDS_DIR = $d; Test-WsSame (Get-EditorSoundsDir) $d 'CLIP_SOUNDS_DIR'
        Test-WsSame ((@(Get-EditorSoundList) | ForEach-Object { "$($_.Name)/$($_.Base)" }) -join '|') 'a.mp3/a|b.wav/b|d.ogg/d' 'the list from CLIP_SOUNDS_DIR'
        Test-WsSame ((@(Get-EditorSoundList (Join-Path $wsTmp 'no such folder'))).Count) 0 'a folder that is not there'
    } finally { $env:CLIP_SOUNDS_DIR = $was }
}
Check 'the two clocks and the AI editor''s text: a found-clip second to the finished clip (none inside a cut or outside the clip), the notes in the finished clip''s order' {
    $mdl = [ordered]@{ S0 = 10.0; E0 = 40.0; T0 = 2.0; BaseCuts = @([ordered]@{ from = 20.0; to = 25.0 }) }
    Test-EdNear (ConvertTo-EditorFin $mdl 15) 7 '15 s'; Test-EdNear (ConvertTo-EditorFin $mdl 30) 17 '30 s'
    foreach ($t in 5, 22, 41) { if ($null -ne (ConvertTo-EditorFin $mdl $t)) { throw "$t s is in the clip" } }
    Test-WsSame (Format-EditorTime 75.25) '1:15.3' 'm:ss.s'; Test-WsSame (Format-EditorTime -3) '0:00.0' 'below zero'
    $marks = @([pscustomobject]@{ at = 30.0; atClip = $null; note = ' b ' }, [pscustomobject]@{ at = $null; atClip = 1.0; note = 'a' }, [pscustomobject]@{ at = 22.0; atClip = $null; note = 'c' }, [pscustomobject]@{ at = 12.0; atClip = $null; note = '  ' })
    $want = @('These notes were pinned to exact moments of the clip in the clip editor. Do each one at its moment: "here", "this" or "now" in a note means that moment.',
        '1. In the opening tease, 0:01.0 into the finished clip - a', '2. At second 30.0 of the source highlight (0:17.0 into the finished clip) - b',
        '3. At second 22.0 of the source highlight (a moment the finished clip does not show right now) - c') -join "`n"
    Test-WsSame (Get-EditorAskText $mdl $marks) $want 'the ask text'
}
Check 'Cancel through a stop file: a script is asked only when its param block takes -StopFile; Change-Clip.ps1''s answer is read from the script itself' {
    $d = Join-Path $wsTmp 'unit-stop'; [void](New-Item -ItemType Directory -Force $d)
    $yes = Join-Path $d 'yes.ps1'; [IO.File]::WriteAllText($yes, "param([string]`$File, [string]`$StopFile)`n'x'`n")
    $no = Join-Path $d 'no.ps1'; [IO.File]::WriteAllText($no, "param([string]`$File, [string]`$Stop)`n# StopFile in a comment does not count`n")
    $none = Join-Path $d 'none.ps1'; [IO.File]::WriteAllText($none, "'no param block'`n")
    Test-WsSame (Test-EditorScriptTakesStop $yes) $true 'takes it'; Test-WsSame (Test-EditorScriptTakesStop $no) $false 'another name'
    Test-WsSame (Test-EditorScriptTakesStop $none) $false 'no param block'; Test-WsSame (Test-EditorScriptTakesStop (Join-Path $d 'gone.ps1')) $false 'no file'
    Test-WsSame (Test-EditorScriptTakesStop (Join-Path $root 'Tests\Web-Editor-Standin.ps1')) $true 'the stand-in'
    $cc = Join-Path $root 'Change-Clip.ps1'; $declares = [bool]((Get-Command -Name $cc -CommandType ExternalScript).Parameters.ContainsKey('StopFile'))
    Test-WsSame (Test-EditorScriptTakesStop $cc) $declares "Change-Clip.ps1 (its param block declares -StopFile: $declares)"
    Test-WsSame (Get-EditorStopFile 'C:/t/x.json') 'C:/t/x.json.stop' 'beside the result file'
}
Check 'Stop-EditorJob: a child that watches its stop file ends by itself (true) and the file is removed; one that does not is still running after the wait (false)' {
    $d = Join-Path $wsTmp 'unit-stop'; [void](New-Item -ItemType Directory -Force $d)
    $watch = Join-Path $d 'watch.ps1'; [IO.File]::WriteAllText($watch, "param([string]`$StopFile)`n`$u = [DateTime]::UtcNow.AddSeconds(30); while ([DateTime]::UtcNow -lt `$u) { if ([IO.File]::Exists(`$StopFile)) { exit 3 }; Start-Sleep -Milliseconds 100 }`n")
    $deaf = Join-Path $d 'deaf.ps1'; [IO.File]::WriteAllText($deaf, "param([string]`$StopFile)`nStart-Sleep -Seconds 30`n")
    $exe = (Get-Process -Id $PID).Path; $kids = @()
    try {
        foreach ($k in @(@($watch, 'w'), @($deaf, 'd'))) {
            $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
            $sf = Join-Path $d "$($k[1]).stop"; if ([IO.File]::Exists($sf)) { [IO.File]::Delete($sf) }
            $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$($k[0])`" -StopFile `"$sf`""; $kids += [pscustomobject]@{ P = [Diagnostics.Process]::Start($psi); Stop = $sf }
        }
        Start-Sleep -Milliseconds 2500      # both children are in their loops
        $sw = [Diagnostics.Stopwatch]::StartNew(); $ok = Stop-EditorJob $kids[0].P $kids[0].Stop 8000; $sw.Stop()
        Test-WsSame $ok $true 'the watching child ended'; Test-WsSame $kids[0].P.ExitCode 3 'its own exit'; if ($sw.ElapsedMilliseconds -gt 6000) { throw "it took $($sw.ElapsedMilliseconds) ms" }
        if ([IO.File]::Exists($kids[0].Stop)) { throw 'the stop file was left' }
        $ok = Stop-EditorJob $kids[1].P $kids[1].Stop 1500
        Test-WsSame $ok $false 'the child that ignores it'; if ($kids[1].P.HasExited) { throw 'it ended by itself' }; if ([IO.File]::Exists($kids[1].Stop)) { throw 'the stop file was left' }
        Test-WsSame (Stop-EditorJob $kids[0].P $kids[0].Stop 100) $true 'a process that has already ended'
    } finally { foreach ($k in $kids) { try { if (-not $k.P.HasExited) { $k.P.Kill() } } catch { } } }
}

$edTimes = [Diagnostics.Stopwatch]::StartNew()
if (-not (Test-Path -LiteralPath $edSrc) -or -not (Test-Path -LiteralPath (Join-Path (Join-Path $edSrc 'Highlights') $edRecName))) { Skip "the editor's live checks (the test recordings folder $edSrc has no Highlights\$edRecName on this machine)" }
else {
    # ---------- the copy ----------
    $script:edRecs = Join-Path $wsTmp 'recs'
    $srcDir = Join-Path (Join-Path $edSrc 'Highlights') $edRecName
    $script:edDir = Join-Path (Join-Path $script:edRecs 'Highlights') $edRecName
    [void](New-Item -ItemType Directory -Force (Join-Path $script:edDir 'Formatted'))
    foreach ($f in @(Get-ChildItem -LiteralPath $srcDir -File | Where-Object { $_.Extension -in '.json', '.txt' })) { Copy-Item -LiteralPath $f.FullName -Destination $script:edDir }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $srcDir 'Formatted') -File)) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $script:edDir 'Formatted') }
    foreach ($n in "$edRecName highlight 02 at 0-08-13.mp4", "$edRecName highlight 05 at 0-09-32.mp4") { Copy-Item -LiteralPath (Join-Path $srcDir $n) -Destination $script:edDir }
    $script:edClipsFile = Join-Path $script:edDir 'clips.json'

    # The copy's clips.json gets caption lines for every entry, made from what was heard (so the cues job reads saved lines and never runs Whisper).
    $und = ConvertFrom-EdJson ([IO.File]::ReadAllText((Join-Path $script:edDir 'understanding.json'), [Text.Encoding]::UTF8))
    $words = @($und.transcript.words)
    $entries = @(ConvertFrom-EdJson ([IO.File]::ReadAllText($script:edClipsFile, [Text.Encoding]::UTF8)) | ForEach-Object { $_ })
    foreach ($e in $entries) {
        $lo = [double]$e.recStart; $hi = $lo + [double]$e.recLength; $lines = New-Object Collections.ArrayList; $cur = $null
        foreach ($w in @($words | Where-Object { [double]$_.s -ge $lo -and [double]$_.e -le $hi })) {
            if ($cur -and ($cur.W.Count -ge 5 -or ([double]$w.s - $cur.Last) -gt 0.7)) { [void]$lines.Add($cur); $cur = $null }
            if (-not $cur) { $cur = @{ W = (New-Object Collections.ArrayList); First = [double]$w.s; Last = [double]$w.e } }
            [void]$cur.W.Add([string]$w.w); $cur.Last = [double]$w.e
        }
        if ($cur) { [void]$lines.Add($cur) }
        $cues = [object[]]@($lines | ForEach-Object { [pscustomobject]@{ start = [Math]::Round($_.First - $lo, 2); end = [Math]::Round($_.Last - $lo, 2); text = (@($_.W) -join ' ') } })
        $e | Add-Member -NotePropertyName captionCues -NotePropertyValue $cues -Force
    }
    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($script:edClipsFile, (ConvertTo-Json -InputObject ([object[]]$entries) -Depth 30), $utf8)
    function Read-EdEntries { return @(ConvertFrom-EdJson ([IO.File]::ReadAllText($script:edClipsFile, [Text.Encoding]::UTF8)) | ForEach-Object { $_ }) }

    $script:edSounds = Join-Path $wsTmp 'sounds'; [void](New-Item -ItemType Directory -Force $script:edSounds)
    [IO.File]::WriteAllBytes((Join-Path $script:edSounds 'whoosh.wav'), (New-EdWav 22050 300))
    [IO.File]::WriteAllBytes((Join-Path $script:edSounds 'ding.wav'), (New-EdWav 22050 880))
    $script:edRecFile = Join-Path $wsTmp 'standin.jsonl'
    $edSrvTemp = Join-Path $wsTmp 'server-temp'; [void](New-Item -ItemType Directory -Force $edSrvTemp)

    $script:edSeam = "SoundsDir=$($script:edSounds);StandIn=Change-Clip.ps1>Tests/Web-Editor-Standin.ps1"
    $edWas = @{}; foreach ($n in 'TEMP', 'TMP', 'CLIPSTUDIO_RECORDINGS', 'CLIPSTUDIO_WEB_EDITOR_RECORD', 'CLIPSTUDIO_WEB_EDITOR_SLEEP') { $edWas[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
    $ws = $null; $ws2 = $null
    try {
        Set-EdEnv 'CLIPSTUDIO_RECORDINGS' $script:edRecs; Set-EdEnv 'CLIPSTUDIO_WEB_EDITOR_RECORD' $script:edRecFile; Set-EdEnv 'CLIPSTUDIO_WEB_EDITOR_SLEEP' $null
        Set-EdEnv 'TEMP' $edSrvTemp; Set-EdEnv 'TMP' $edSrvTemp      # the server's own temp files (strips, job results, partial uploads) land in the test's folder
        $ws = Start-WsServer -More @('-TestHooks', '-Seam', $script:edSeam)
        Set-EdEnv 'TEMP' $edWas['TEMP']; Set-EdEnv 'TMP' $edWas['TMP']
        $sess = Get-WsSession $ws
        . (Join-Path $root 'Common.ps1')

        $made = @(Get-ChildItem -LiteralPath (Join-Path $script:edDir 'Formatted') -File -Filter '*.mp4' | Sort-Object Name)
        $rec = [IO.Path]::GetFullPath($script:edRecs).TrimEnd('\', '/')
        function Get-EdRelOf([string]$full) { return ($full.Substring($rec.Length + 1) -replace '\\', '/') }
        $rel = @{}; foreach ($m in $made) { $rel[[regex]::Match($m.Name, 'highlight (\d\d)').Groups[1].Value] = Get-EdRelOf $m.FullName }
        $rel02 = $rel['02']; $rel05 = $rel['05']; $rel01 = $rel['01']
        $foundRel = (Get-EdRelOf (Join-Path $script:edDir "$edRecName highlight 02 at 0-08-13.mp4"))
        $file02 = (Join-Path (Join-Path $script:edDir 'Formatted') "$edRecName highlight 02 at 0-08-13 mix 9x16.mp4")
        $meta = @{}; foreach ($e in (Read-EdEntries)) { $meta[[string]$e.clip] = $e }
        $cuesOf02 = @($meta["$edRecName highlight 02 at 0-08-13"].captionCues)

        # ---------- reading ----------
        Check 'the five finished clips are found, with the 02 and 05 found clips present and the others absent' {
            Test-WsSame $made.Count 5 'finished clips'
            foreach ($n in '01', '03', '04') { if (Test-Path -LiteralPath (Join-Path $script:edDir "$edRecName highlight $n at *.mp4")) { throw "found clip $n is there" } }
            if (@($cuesOf02).Count -lt 1) { throw 'the seeded caption lines of 02 are empty' }
        }
        Check 'GET /api/editor answers each finished clip field by field as clips.json and the files say' {
            foreach ($m in $made) {
                $r = $rel[[regex]::Match($m.Name, 'highlight (\d\d)').Groups[1].Value]; $base = [regex]::Match($m.BaseName, '^(.+) mix 9x16$').Groups[1].Value
                $e = $meta[$base]; if (-not $e) { throw "no clips.json entry for $base" }
                $j = Get-EdJson $ws "/api/editor?clip=$(Get-EdQ $r)"; $c = $j.Clip; $n = $m.Name
                if (-not $c -or -not $j.Found) { throw "$n : no clip came back" }
                Test-WsSame $c.Rel $r "$n Rel"; Test-WsSame $c.Name $m.Name "$n Name"; Test-WsSame $c.Base $base "$n Base"
                Test-EdNear $c.S0 $e.map_mix.s0 "$n S0"; Test-EdNear $c.E0 $e.map_mix.e "$n E0"; Test-EdNear $c.T0 $e.map_mix.T0 "$n T0"; Test-EdNear $c.Payoff $e.payoff "$n Payoff"
                $want = @($e.map_mix.cuts | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.from }); $got = @($c.BaseCuts)
                Test-WsSame $got.Count $want.Count "$n BaseCuts count"; for ($i = 0; $i -lt $want.Count; $i++) { Test-EdNear $got[$i].from $want[$i].from "$n cut $i from"; Test-EdNear $got[$i].to $want[$i].to "$n cut $i to" }
                Test-WsSame $c.Layout 'mix' "$n Layout"; Test-WsSame $c.LayoutName 'Mixed' "$n LayoutName"; Test-WsSame $c.Song (Get-EdSongOf $e) "$n Song"; Test-WsSame $c.Title ([string]$e.title).Trim() "$n Title"
                $am = [regex]::Match($base, ' at (\d+)-(\d+)-(\d+)$'); $at = $(if ([int]$am.Groups[1].Value -eq 0) { "$([int]$am.Groups[2].Value):$($am.Groups[3].Value)" } else { "$($am.Groups[1].Value):$($am.Groups[2].Value):$($am.Groups[3].Value)" })
                Test-WsSame $c.At $at "$n At"; Test-WsSame $c.HasRecord $true "$n HasRecord"; Test-WsSame $c.UndoOk $false "$n UndoOk"
                $srcOk = ($n -match 'highlight 0[25] '); Test-WsSame $c.SrcOk $srcOk "$n SrcOk"
                if (@($c.Sounds).Count -ne 0) { throw "$n has sounds" }; if (@($j.Sounds).Count -ne 2) { throw "$n : the sound list has $(@($j.Sounds).Count) files" }
                $dur = Get-EdFfDur $m.FullName; Test-EdNear $c.Dur $dur "$n Dur" 0.05
                if ($srcOk) { Test-EdNear $c.SrcDur (Get-EdFfDur (Join-Path $script:edDir "$base.mp4")) "$n SrcDur" 0.05 } else { Test-EdNear $c.SrcDur $c.Dur "$n SrcDur (no found clip)" 0.0005 }
            }
        }
        Check 'GET /api/editor answers the engine''s own model: Get-EditorModel (Editor-Model.ps1) called here gives the same Clip, key by key, for each finished clip' {
            foreach ($m in $made) {
                $r = $rel[[regex]::Match($m.Name, 'highlight (\d\d)').Groups[1].Value]
                $got = ConvertTo-Json -InputObject ((Get-EdJson $ws "/api/editor?clip=$(Get-EdQ $r)").Clip) -Depth 10 -Compress
                $want = ConvertTo-Json -InputObject (ConvertFrom-EdJson (ConvertTo-Json -InputObject (Get-EditorModel (Get-Item -LiteralPath $m.FullName) $r) -Depth 10 -Compress)) -Depth 10 -Compress
                Test-WsSame $got $want $m.Name
            }
        }
        Check 'GET /api/editor with no clip, or a bad one, gives Clip null and Found false' {
            $j = Get-EdJson $ws '/api/editor'; if ($null -ne $j.Clip -or $j.Found) { throw 'no clip: a clip came back' }
            foreach ($bad in 'Highlights/../Highlights/x.mp4', 'C:/Windows/notepad.exe', 'D:\Videos\x.mp4', '/etc/passwd', $foundRel, "Highlights/$edRecName/Formatted/does not exist mix 9x16.mp4", 'nonsense') {
                $j = Get-EdJson $ws "/api/editor?clip=$(Get-EdQ $bad)"; if ($null -ne $j.Clip -or $j.Found) { throw "'$bad' gave a clip" }
            }
        }
        Check '/api/editor/sounds and the Sounds field equal the sounds folder, sorted by name' {
            $want = @(Get-ChildItem -LiteralPath $script:edSounds -File | Sort-Object Name | ForEach-Object { "$($_.Name)/$($_.BaseName)" }); Test-WsSame $want.Count 2 'files in the folder'
            $a = @(Get-EdJson $ws '/api/editor/sounds' | ForEach-Object { "$($_.Name)/$($_.Base)" }); Test-WsSame ($a -join '|') ($want -join '|') 'sounds'
            $b = @((Get-EdJson $ws "/api/editor?clip=$(Get-EdQ $rel02)").Sounds | ForEach-Object { "$($_.Name)/$($_.Base)" }); Test-WsSame ($b -join '|') ($want -join '|') 'Sounds field'
        }
        Check '/api/editor/sound gives exactly the file (200), a part for a Range request (206), and 404 for ../, an unknown name or none' {
            $want = [IO.File]::ReadAllBytes((Join-Path $script:edSounds 'ding.wav'))
            $r = Get-EdRaw $ws '/api/editor/sound?name=ding.wav'; Test-WsSame $r.Status 200 'status'; Test-WsSame $r.Body.Length $want.Length 'length'
            for ($i = 0; $i -lt $want.Length; $i++) { if ($r.Body[$i] -ne $want[$i]) { throw "byte $i differs" } }
            $r = Get-EdRaw $ws '/api/editor/sound?name=ding.wav' @{ Range = 'bytes=0-99' }; Test-WsSame $r.Status 206 'range status'; Test-WsSame $r.Body.Length 100 'range length'
            for ($i = 0; $i -lt 100; $i++) { if ($r.Body[$i] -ne $want[$i]) { throw "range byte $i differs" } }
            foreach ($bad in '..%2Fding.wav', '..%5Cding.wav', 'nope.wav', '') { $r = Get-EdRaw $ws "/api/editor/sound?name=$bad"; if ($r.Status -ne 404) { throw "name '$bad' answered $($r.Status)" } }
            $r = Get-EdRaw $ws '/api/editor/sound'; if ($r.Status -ne 404) { throw "no name answered $($r.Status)" }
        }
        Check '/api/editor/strip gives a real JPEG for a finished clip and 404 for a bad one' {
            $r = Get-EdRaw $ws "/api/editor/strip?clip=$(Get-EdQ $rel02)"; Test-WsSame $r.Status 200 'status'
            if (($r.Headers['content-type'] -join '') -notmatch '^image/jpeg') { throw "content type $($r.Headers['content-type'])" }
            if ($r.Body.Length -lt 100 -or $r.Body[0] -ne 0xFF -or $r.Body[1] -ne 0xD8) { throw 'not a JPEG' }
            foreach ($bad in $foundRel, 'nonsense', '', 'Highlights/../x.mp4') { $r = Get-EdRaw $ws "/api/editor/strip?clip=$(Get-EdQ $bad)"; if ($r.Status -ne 404) { throw "clip '$bad' answered $($r.Status)" } }
        }
        Check 'every GET of the editor without the token answers 403' {
            foreach ($g in "/api/editor?clip=$(Get-EdQ $rel02)", '/api/editor', '/api/editor/sounds', '/api/editor/sound?name=ding.wav', "/api/editor/strip?clip=$(Get-EdQ $rel02)") { $r = Invoke-WsRaw $ws.Port $g; if ($r.Status -ne 403) { throw "$g with no token answered $($r.Status)" } }
        }

        # ---------- the cues job ----------
        Check 'the cues job reads the caption lines saved with the clip (no Whisper): ok, edited, the same lines' {
            $id = Start-EdJob $ws $sess '/api/editor/cues' @{ clip = $rel02 }; $v = Wait-EdJob $ws $id
            Test-WsSame $v.State 'done' 'state'; if ($v.Result.ok -ne $true) { throw "Result.ok: $($v.Result | ConvertTo-Json -Compress)" }; if ($v.Result.edited -ne $true) { throw 'Result.edited is not true' }
            $got = @($v.Result.cues); Test-WsSame $got.Count $cuesOf02.Count 'cue count'
            for ($i = 0; $i -lt $got.Count; $i++) { Test-WsSame $got[$i].text $cuesOf02[$i].text "cue $i text"; Test-EdNear $got[$i].start $cuesOf02[$i].start "cue $i start"; Test-EdNear $got[$i].end $cuesOf02[$i].end "cue $i end" }
        }
        Check 'the cues job on a clip whose found clip is gone is refused (409)' {
            $r = Invoke-EdPost $ws $sess '/api/editor/cues' @{ clip = $rel01 }; if ($r.Status -ne 409) { throw "answered $($r.Status): $($r.Text)" }
        }

        # ---------- the make job through the stand-in ----------
        Check 'the make job sends the edits to the script exactly as asked (cuts sorted), with the start and end and the clip''s full path' {
            $before = Get-EdRecCount
            $edits = [ordered]@{ cuts = @(@{ from = 10; to = 11 }, @{ from = 3; to = 3.5 }); captionCues = @(@{ start = 1; end = 2.5; text = 'hello there' }, @{ start = 3; end = 4; text = 'second line' })
                sounds = @(@{ at = 4.0; file = 'ding.wav'; volume = 0.8 }, @{ atClip = 0.5; file = 'whoosh.wav'; volume = 1.3 }) }
            $id = Start-EdJob $ws $sess '/api/editor/make' @{ clip = $rel02; edits = $edits; start = 1.5; end = 18 }; $v = Wait-EdJob $ws $id
            Test-WsSame $v.State 'done' 'state'; if ($v.Result.ok -ne $true) { throw "Result.ok: $($v.Result | ConvertTo-Json -Compress)" }
            Test-WsSame (Get-EdRecCount) ($before + 1) 'records'; $r = @(Get-EdRecs)[-1]
            if ($r.remake -ne $true) { throw 'remake is not true' }; if ($r.undo -eq $true) { throw 'undo is true' }
            if (-not [string]::Equals([string]$r.file, $file02, 'OrdinalIgnoreCase')) { throw "file: $($r.file)" }
            Test-EdNear $r.start 1.5 'start'; Test-EdNear $r.end 18 'end'
            $cu = @($r.edits.cuts); Test-WsSame $cu.Count 2 'cuts'; Test-EdNear $cu[0].from 3 'cut 0 from'; Test-EdNear $cu[0].to 3.5 'cut 0 to'; Test-EdNear $cu[1].from 10 'cut 1 from'; Test-EdNear $cu[1].to 11 'cut 1 to'
            $cc = @($r.edits.captionCues); Test-WsSame $cc.Count 2 'caption lines'; Test-WsSame $cc[0].text 'hello there' 'line 0'; Test-EdNear $cc[0].start 1 'line 0 start'; Test-EdNear $cc[0].end 2.5 'line 0 end'; Test-WsSame $cc[1].text 'second line' 'line 1'
            $ss = @($r.edits.sounds); Test-WsSame $ss.Count 2 'sounds'
            Test-WsSame $ss[0].file 'ding.wav' 'sound 0'; Test-EdNear $ss[0].at 4 'sound 0 at'; Test-EdNear $ss[0].volume 0.8 'sound 0 volume'
            Test-WsSame $ss[1].file 'whoosh.wav' 'sound 1'; Test-EdNear $ss[1].atClip 0.5 'sound 1 atClip'; Test-EdNear $ss[1].volume 1.3 'sound 1 volume'
        }
        Check 'a make without start and end records them as null' {
            $before = Get-EdRecCount
            $id = Start-EdJob $ws $sess '/api/editor/make' @{ clip = $rel05; edits = @{ cuts = @() } }; $v = Wait-EdJob $ws $id
            Test-WsSame $v.State 'done' 'state'; Test-WsSame (Get-EdRecCount) ($before + 1) 'records'; $r = @(Get-EdRecs)[-1]
            if ($r.remake -ne $true) { throw 'remake is not true' }; if ($null -ne $r.start -or $null -ne $r.end) { throw "start $($r.start), end $($r.end)" }; if (@($r.edits.cuts).Count -ne 0) { throw 'cuts are not empty' }
        }

        # ---------- the ask job through the stand-in ----------
        Check 'the ask job tells the AI editor each note at its moment on the finished clip''s clock, sorted, leaving out the empty note' {
            $e = $meta["$edRecName highlight 02 at 0-08-13"]; $s0 = [double]$e.map_mix.s0; $T0 = [double]$e.map_mix.T0
            $gone = 0.0; foreach ($cu in @($e.map_mix.cuts | ForEach-Object { $_ } | Where-Object { $_ })) { if (5.0 -ge [double]$cu.to) { $gone += [double]$cu.to - [double]$cu.from } }
            $fin = $T0 + 5.0 - $s0 - $gone
            $before = Get-EdRecCount
            $id = Start-EdJob $ws $sess '/api/editor/ask' @{ clip = $rel02; marks = @(@{ at = 5.0; note = 'zoom in here' }, @{ at = 2.0; note = '' }, @{ atClip = 0.3; note = 'tease note' }) }; $v = Wait-EdJob $ws $id
            Test-WsSame $v.State 'done' 'state'; if ($v.Result.ok -ne $true) { throw "Result.ok: $($v.Result | ConvertTo-Json -Compress)" }
            Test-WsSame (Get-EdRecCount) ($before + 1) 'records'; $r = @(Get-EdRecs)[-1]; $t = [string]$r.ask
            if (-not $t.StartsWith('These notes were pinned to exact moments')) { throw "the text starts: $($t.Substring(0, [Math]::Min(60, $t.Length)))" }
            if (-not $t.Contains("At second 5.0 of the source highlight ($(Format-EdTime $fin) into the finished clip) - zoom in here")) { throw "no note for second 5.0 at $(Format-EdTime $fin): $t" }
            if (-not $t.Contains('In the opening tease, 0:00.3 into the finished clip - tease note')) { throw "no tease note: $t" }
            if ($t -match 'second 2\.0') { throw 'the empty note was not left out' }
            if (([regex]::Matches($t, '(?m)^\d+\. ')).Count -ne 2) { throw 'not two numbered notes' }
            if ($t.IndexOf('tease note') -gt $t.IndexOf('zoom in here')) { throw 'the notes are not in the order of the finished clip' }
            if ($r.remake -eq $true -or $r.undo -eq $true) { throw 'the ask run was recorded as a remake or an undo' }
            [void]$wsNotes.Add("ask text: " + ($t -replace "`n", ' / '))
        }
        Check 'the ask job refuses marks with no notes, 41 marks and a note over 300 characters (400), and records nothing' {
            $before = Get-EdRecCount
            $r = Invoke-EdPost $ws $sess '/api/editor/ask' @{ clip = $rel02; marks = @(@{ at = 5.0; note = '' }, @{ at = 6.0; note = '   ' }) }; Test-WsSame $r.Status 400 'no notes'
            $r = Invoke-EdPost $ws $sess '/api/editor/ask' @{ clip = $rel02; marks = @() }; Test-WsSame $r.Status 400 'no marks'
            $r = Invoke-EdPost $ws $sess '/api/editor/ask' @{ clip = $rel02; marks = @(1..41 | ForEach-Object { @{ at = 1.0; note = 'n' } }) }; Test-WsSame $r.Status 400 '41 marks'
            $r = Invoke-EdPost $ws $sess '/api/editor/ask' @{ clip = $rel02; marks = @(@{ at = 5.0; note = ('x' * 301) }) }; Test-WsSame $r.Status 400 'a 301 character note'
            $r = Invoke-EdPost $ws $sess '/api/editor/ask' @{ clip = $rel01; marks = @(@{ at = 5.0; note = 'a note' }) }; Test-WsSame $r.Status 409 'the found clip is gone'
            Test-WsSame (Get-EdRecCount) $before 'records'
        }

        # ---------- undo, the real script ----------
        Check 'Previous version on a clip with no earlier version is refused (409)' {
            $r = Invoke-EdPost $ws $sess '/api/editor/make' @{ clip = $rel02; undo = $true }; if ($r.Status -ne 409) { throw "answered $($r.Status): $($r.Text)" }
        }
        Check 'Previous version runs the real Change-Clip.ps1: the earlier file comes back, Undo is spent and the clip''s title is the earlier one' {
            $m05 = @($made | Where-Object { $_.Name -match 'highlight 05' })[0]; $prevDir = Join-Path (Join-Path $script:edDir 'Formatted') 'Previous'; [void](New-Item -ItemType Directory -Force $prevDir)
            Copy-Item -LiteralPath $m05.FullName -Destination (Join-Path $prevDir $m05.Name)
            $all = Read-EdEntries; $e = @($all | Where-Object { $_.clip -eq "$edRecName highlight 05 at 0-09-32" })[0]
            $e | Add-Member -NotePropertyName prev_mix -NotePropertyValue ([pscustomobject]@{ file = $m05.Name; values = [pscustomobject]@{ title = 'before' } }) -Force
            [IO.File]::WriteAllText($script:edClipsFile, (ConvertTo-Json -InputObject ([object[]]$all) -Depth 30), $utf8)
            $j = Get-EdJson $ws "/api/editor?clip=$(Get-EdQ $rel05)"; if ($j.Clip.UndoOk -ne $true) { throw 'UndoOk is not true with a previous version in place' }
            $before = Get-EdRecCount
            $id = Start-EdJob $ws $sess '/api/editor/make' @{ clip = $rel05; undo = $true }; $v = Wait-EdJob $ws $id
            Test-WsSame $v.State 'done' 'state'; if ($v.Result.ok -ne $true) { throw "Result.ok: $($v.Result | ConvertTo-Json -Compress)" }
            Test-WsSame (Get-EdRecCount) $before 'the stand-in must not run for an undo'
            if (Test-Path -LiteralPath (Join-Path $prevDir $m05.Name)) { throw 'the Previous file is still there' }
            $j = Get-EdJson $ws "/api/editor?clip=$(Get-EdQ $rel05)"; if ($j.Clip.UndoOk -ne $false) { throw 'UndoOk is still true' }
            $t = @(Read-EdEntries | Where-Object { $_.clip -eq "$edRecName highlight 05 at 0-09-32" })[0].title; Test-WsSame $t 'before' 'title'
        }

        # ---------- every action refuses bad input and changes nothing ----------
        Check 'make refuses bad input (400, 404, 409) and nothing reaches the script' {
            $before = Get-EdRecCount; $ok = @{ cuts = @() }
            $cases = @(
                @('edits a string', 400, @{ clip = $rel02; edits = 'cut it' }),
                @('a cut with to <= from', 400, @{ clip = $rel02; edits = @{ cuts = @(@{ from = 5; to = 5 }) } }),
                @('a cut backwards', 400, @{ clip = $rel02; edits = @{ cuts = @(@{ from = 6; to = 5 }) } }),
                @('a sound not in the folder', 400, @{ clip = $rel02; edits = @{ cuts = @(); sounds = @(@{ at = 1; file = 'nope.wav'; volume = 1 }) } }),
                @('volume 5', 400, @{ clip = $rel02; edits = @{ cuts = @(); sounds = @(@{ at = 1; file = 'ding.wav'; volume = 5 }) } }),
                @('a caption line of 121 characters', 400, @{ clip = $rel02; edits = @{ cuts = @(); captionCues = @(@{ start = 1; end = 2; text = ('a' * 121) }) } }),
                @('start abc', 400, @{ clip = $rel02; edits = $ok; start = 'abc' }),
                @('end a string', 400, @{ clip = $rel02; edits = $ok; end = 'abc' }),
                @('a found clip, not a finished clip', 404, @{ clip = $foundRel; edits = $ok }),
                @('no clip', 404, @{ edits = $ok }),
                @('the found clip is gone', 409, @{ clip = $rel01; edits = $ok })
            )
            foreach ($c in $cases) { $r = Invoke-EdPost $ws $sess '/api/editor/make' $c[2]; if ($r.Status -ne $c[1]) { throw "$($c[0]) answered $($r.Status), wanted $($c[1]): $($r.Text)" } }
            Test-WsSame (Get-EdRecCount) $before 'records'
        }
        Check 'cues and ask refuse a clip that is not a finished clip, or none (404)' {
            foreach ($p in '/api/editor/cues', '/api/editor/ask') {
                $r = Invoke-EdPost $ws $sess $p @{ clip = $foundRel; marks = @(@{ at = 1; note = 'x' }) }; if ($r.Status -ne 404) { throw "$p with a found clip answered $($r.Status)" }
                $r = Invoke-EdPost $ws $sess $p @{ marks = @(@{ at = 1; note = 'x' }) }; if ($r.Status -ne 404) { throw "$p with no clip answered $($r.Status)" }
            }
        }

        # ---------- adding a sound file ----------
        Check 'addsound takes one upload of a WAV: 200, the same bytes in the sounds folder (the SoundsDir seam, not the real tools\sounds), listed, and the log says so' {
            $b = New-EdWav 6000 520; $r = Send-EdUp $ws $sess $b 'new one.wav'; Test-WsSame $r.Status 200 "status ($($r.Text))"
            $f = Join-Path $script:edSounds 'new one.wav'; if (-not (Test-Path -LiteralPath $f)) { throw 'the file is not in the folder' }
            $got = [IO.File]::ReadAllBytes($f); Test-WsSame $got.Length $b.Length 'length'; for ($i = 0; $i -lt $b.Length; $i++) { if ($got[$i] -ne $b[$i]) { throw "byte $i differs" } }
            $l = @(Get-EdJson $ws '/api/editor/sounds' | Where-Object { $_.Name -eq 'new one.wav' }); if ($l.Count -ne 1 -or $l[0].Base -ne 'new one') { throw 'the sound is not listed' }
            if ((Get-Content -LiteralPath $ws.Log -Raw) -notmatch 'editor\.addsound[^\r\n]*added the sound new one\.wav') { throw 'the log has no addsound line' }
        }
        Check 'addsound takes a 100000-byte WAV in one upload and the same bytes arrive; a second file of the same name never replaces the first' {
            $b = New-EdWav 99956 700; Test-WsSame $b.Length 100000 'test file length'
            $r = Send-EdUp $ws $sess $b 'big.wav'; Test-WsSame $r.Status 200 "upload ($($r.Text))"
            $got = [IO.File]::ReadAllBytes((Join-Path $script:edSounds 'big.wav')); Test-WsSame $got.Length 100000 'length'; for ($i = 0; $i -lt $b.Length; $i++) { if ($got[$i] -ne $b[$i]) { throw "byte $i differs" } }
            $r = Send-EdUp $ws $sess (New-EdWav 2000 333) 'big.wav'; Test-WsSame $r.Status 200 'a second big.wav'
            Test-WsSame (([IO.File]::ReadAllBytes((Join-Path $script:edSounds 'big.wav'))).Length) 100000 'the first big.wav was written over'
            if (-not (Test-Path -LiteralPath (Join-Path $script:edSounds 'big (2).wav'))) { throw 'the second one has no clean new name' }
        }
        Check 'addsound refuses a fake WAV (415), a body over 15 MB (413), JSON (415), an empty body (400) and a missing form token (403), and the sounds folder holds only what was accepted' {
            $names = Get-EdSoundNames
            $r = Send-EdUp $ws $sess ([Text.Encoding]::ASCII.GetBytes(('this is not a sound file at all ' * 4))) 'fake.wav'; Test-WsSame $r.Status 415 'a fake wav'
            $r = Send-EdUp $ws $sess ((New-EdWav 2000 400) + (New-Object byte[] (15MB))) 'huge.wav'; Test-WsSame $r.Status 413 'over the cap'
            $r = Send-EdUp $ws $sess (New-EdWav 2000 400) 'json.wav' @{ 'Content-Type' = 'application/json' }; Test-WsSame $r.Status 415 'JSON'
            $r = Send-EdUp $ws $sess (New-Object byte[] 0) 'empty.wav'; Test-WsSame $r.Status 400 'an empty body'
            $r = Send-EdUp $ws $sess (New-EdWav 2000 400) 'notoken.wav' @{} @('X-Clip-Form'); Test-WsSame $r.Status 403 'no form token'
            $r = Send-EdUp $ws $sess (New-EdWav 2000 400) 'noorigin.wav' @{} @('Origin'); Test-WsSame $r.Status 403 'no Origin'
            Test-WsSame (Get-EdSoundNames) $names 'the sounds folder'
            Test-WsSame $names 'big (2).wav|big.wav|ding.wav|new one.wav|whoosh.wav' 'what was accepted'
        }

        # ---------- the guards ----------
        Check 'every POST action is refused 403 without the X-Clip-Form header and without Origin, and nothing ran' {
            $recs = Get-EdRecCount; $names = Get-EdSoundNames; $w = New-EdWav 2000 410
            $bodies = [ordered]@{
                '/api/editor/cues' = (ConvertTo-Json -Compress -InputObject @{ clip = $rel02 })
                '/api/editor/make' = (ConvertTo-Json -Compress -Depth 6 -InputObject @{ clip = $rel02; edits = @{ cuts = @() } })
                '/api/editor/ask' = (ConvertTo-Json -Compress -Depth 6 -InputObject @{ clip = $rel02; marks = @(@{ at = 5.0; note = 'a note' }) })
            }
            foreach ($p in $bodies.Keys) { foreach ($drop in 'X-Clip-Form', 'Origin') { $r = Invoke-WsPost $ws $sess $p $bodies[$p] @{} @($drop); if ($r.Status -ne 403) { throw "$p without $drop answered $($r.Status)" } } }
            Start-Sleep -Milliseconds 800
            Test-WsSame (Get-EdRecCount) $recs 'records'; Test-WsSame (Get-EdSoundNames) $names 'the sounds folder'
            $r = Invoke-WsPost $ws $sess '/api/editor' '{}'; if ($r.Status -ne 404) { throw "a GET route posted to answered $($r.Status)" }
        }

        # ---------- a slow stand-in: busy clips and cancel ----------
        $script:edSlowId = $null
        try {
            Set-EdEnv 'TEMP' $edSrvTemp; Set-EdEnv 'TMP' $edSrvTemp; Set-EdEnv 'CLIPSTUDIO_WEB_EDITOR_SLEEP' '30'
            $ws2 = Start-WsServer -More @('-TestHooks', '-Seam', $script:edSeam)
        } finally { Set-EdEnv 'TEMP' $edWas['TEMP']; Set-EdEnv 'TMP' $edWas['TMP']; Set-EdEnv 'CLIPSTUDIO_WEB_EDITOR_SLEEP' $null }
        $sess2 = Get-WsSession $ws2
        Check 'a second make on a clip while the first runs is refused (409), and so is an ask on it; another clip is not held' {
            $script:edSlowId = Start-EdJob $ws2 $sess2 '/api/editor/make' @{ clip = $rel02; edits = @{ cuts = @() } }
            $r = Invoke-EdPost $ws2 $sess2 '/api/editor/make' @{ clip = $rel02; edits = @{ cuts = @() } }; Test-WsSame $r.Status 409 'a second make'
            $r = Invoke-EdPost $ws2 $sess2 '/api/editor/ask' @{ clip = $rel02; marks = @(@{ at = 5.0; note = 'a note' }) }; Test-WsSame $r.Status 409 'an ask'
            $v = Get-EdJson $ws2 "/api/jobs/status?id=$($script:edSlowId)"; Test-WsSame $v.State 'running' 'the first job'
        }
        Check 'Cancel stops a running make: its State is cancelled and its process is gone' {
            if (-not $script:edSlowId) { throw 'no slow job was started' }
            $v = Get-EdJson $ws2 "/api/jobs/status?id=$($script:edSlowId)"; $pid2 = [int]$v.Pid; if (-not (Get-Process -Id $pid2 -ErrorAction SilentlyContinue)) { throw 'the job process is not running before the cancel' }
            $r = Invoke-EdPost $ws2 $sess2 '/api/jobs/cancel' @{ id = $script:edSlowId }; Test-WsSame $r.Status 200 "cancel ($($r.Text))"
            $v = Wait-EdJob $ws2 $script:edSlowId 20; Test-WsSame $v.State 'cancelled' 'state'
            $until = (Get-Date).AddSeconds(8); while ((Get-Process -Id $pid2 -ErrorAction SilentlyContinue) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 200 }
            if (Get-Process -Id $pid2 -ErrorAction SilentlyContinue) { throw "process $pid2 is still running" }
        }
        Check 'that Cancel went through the stop file (engine list item 9): the script was given -StopFile beside its result file, it saw the file and ended by itself, and the file is gone' {
            $r = @(Get-EdRecs)[-1]; $sf = [string]$r.stopFile
            if (-not $sf -or -not $sf.EndsWith('.json.stop') -or -not ([IO.Path]::GetFileName($sf)).StartsWith('clipstudio-web-editor-make-')) { throw "the stop file given: '$sf'" }
            $seen = "$($script:edRecFile).stopped"; if (-not (Test-Path -LiteralPath $seen)) { throw 'the stand-in never saw a stop file' }
            if (@(Get-Content -LiteralPath $seen | Where-Object { $_.Trim() -eq $sf }).Count -ne 1) { throw "the stand-in saw another stop file: $(Get-Content -LiteralPath $seen -Raw)" }
            if (Test-Path -LiteralPath $sf) { throw 'the stop file was left behind' }
            $v = Get-EdJson $ws2 "/api/jobs/status?id=$($script:edSlowId)"; if ([string]$v.Result.summary -ne 'Stopped. Nothing more was changed.') { throw "its result: $($v.Result | ConvertTo-Json -Compress)" }
        }

        # ---------- the log ----------
        Check 'the server''s log names each action it started' {
            $lg = Get-Content -LiteralPath $ws.Log -Raw
            foreach ($k in 'started job editor.make', 'started job editor.ask', 'started job editor.cues') { if (-not $lg.Contains($k)) { throw "the log has no '$k'" } }
            if ($lg -match 'error answering (GET|POST) /api') { throw "server errors: $(([regex]::Matches($lg, 'error answering [^\r\n]+') | ForEach-Object { $_.Value }) -join ' | ')" }
        }
    } finally {
        Stop-WsServer $ws; Stop-WsServer $ws2
        foreach ($n in $edWas.Keys) { Set-EdEnv $n $edWas[$n] }
    }
}
$edTimes.Stop(); [void]$wsNotes.Add("live checks took $([Math]::Round($edTimes.Elapsed.TotalSeconds, 1)) s")

# ---------- the page itself, in a headless Edge driven over its debugging port (no window; its own temporary profile) ----------
if (-not (Get-Command Start-WebEdge -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Web-Cdp.ps1') }
$edge = $script:WebEdgeExe
if (-not $script:edRecs -or -not (Test-Path -LiteralPath $script:edRecs)) { Skip 'the headless page checks (no test copy was made)' }
elseif (-not $edge) { Skip 'the headless page checks (Microsoft Edge is not on this machine)' }
else {
    $ws3 = $null; $script:edE = $null
    # thin wrappers on the one shared driver (Tests\Web-Cdp.ps1): the page's script as an async body, and a real key press (-Mod 2 = Ctrl)
    function Invoke-EdPage([string]$Js) { return (Invoke-WebJs $script:edE "(async () => { $Js })()") }
    function Send-EdKey([string]$Key, [int]$Mod = 0) { Send-WebKey $script:edE $Key -Mod $Mod -AfterMs 0 }
    function Get-EdPageState { return ((Invoke-EdPage "await new Promise(r => setTimeout(r, 250)); return JSON.stringify({ time: document.getElementById('ed-time').textContent, status: document.getElementById('ed-status').textContent, head: document.getElementById('ed-prophead').textContent });") | ConvertFrom-Json) }
    function Get-EdSecs([string]$t) { $p = $t.Trim() -split ':'; return [double]$p[0] * 60 + [double]::Parse($p[1], [Globalization.CultureInfo]::InvariantCulture) }
    $edRel02 = "Highlights/$edRecName/Formatted/$edRecName highlight 02 at 0-08-13 mix 9x16.mp4"
    $edWas3 = @{}; foreach ($n in 'TEMP', 'TMP', 'CLIPSTUDIO_RECORDINGS', 'CLIPSTUDIO_WEB_EDITOR_RECORD', 'CLIPSTUDIO_WEB_EDITOR_SLEEP') { $edWas3[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
    try {
        $edSrvTemp3 = Join-Path $wsTmp 'server-temp3'; [void](New-Item -ItemType Directory -Force $edSrvTemp3)
        Set-EdEnv 'CLIPSTUDIO_RECORDINGS' $script:edRecs; Set-EdEnv 'CLIPSTUDIO_WEB_EDITOR_RECORD' $script:edRecFile; Set-EdEnv 'CLIPSTUDIO_WEB_EDITOR_SLEEP' $null
        Set-EdEnv 'TEMP' $edSrvTemp3; Set-EdEnv 'TMP' $edSrvTemp3
        $ws3 = Start-WsServer -More @('-TestHooks', '-Seam', $script:edSeam)
        foreach ($n in $edWas3.Keys) { Set-EdEnv $n $edWas3[$n] }
        $script:edE = Start-WebEdge "$($ws3.Url)&page=editor&menu=folded&clip=$(Get-EdQ $edRel02)" 1448 889 $wsTmp
        Wait-WebReady $script:edE 'editor'
        $ok = $false; $until = (Get-Date).AddSeconds(60)      # loaded, and the caption lines have come back from the cues job
        while (-not $ok -and (Get-Date) -lt $until) { try { $ok = [bool](Invoke-EdPage "return document.documentElement.getAttribute('data-ready') === '1' && document.querySelectorAll('#ed-caps .ui-row').length > 0;") } catch { }; if (-not $ok) { Start-Sleep -Milliseconds 400 } }
        $edM = Get-EdJson $ws3 "/api/editor?clip=$(Get-EdQ $edRel02)"
        $len = [double]$edM.Clip.Dur
        Check 'headless: the page opens the clip the Library hands it: its song as the name (never a filler), the clip and its strip load, the caption lines and timeline blocks come from the cues job, one gold thing, the Library row lit' {
            $o = (Invoke-EdPage @'
for (let i = 0; i < 40 && !(document.getElementById('ed-media').readyState >= 1); i++) { await new Promise(r => setTimeout(r, 250)); }
const strip = document.querySelector('#ed-timeline .ed-strip img');
for (let i = 0; i < 40 && strip && !(strip.complete && strip.naturalWidth); i++) { await new Promise(r => setTimeout(r, 250)); }
return JSON.stringify({ title: document.getElementById('ed-title').textContent, kind: document.getElementById('ed-kind').textContent, src: document.getElementById('ed-media').getAttribute('src'),
  rows: document.querySelectorAll('#ed-caps .ui-row').length, blocks: document.querySelectorAll('#ed-timeline .ed-cap').length, strip: !!(strip && strip.naturalWidth), time: document.getElementById('ed-time').textContent,
  golds: [...document.querySelectorAll('#page-editor *')].filter(e => getComputedStyle(e).backgroundColor === 'rgb(255, 176, 0)').length, lit: (document.querySelector('.menu-row[aria-current=page]') || {}).dataset.page,
  head: document.getElementById('ed-caphead').textContent });
'@) | ConvertFrom-Json
            Test-WsSame $o.title "$($edM.Clip.Song), at $($edM.Clip.At)" 'the name'; if ($o.kind -match 'No headline yet' -or $o.kind -notmatch '^Mixed: edits preview now') { throw "the line under the name: $($o.kind)" }      # L6 11-29: the filler 'No headline yet.' is no longer put in front (W-0591)
            if ($o.src -notlike '/media/clip?path=*') { throw "video src $($o.src)" }; if (-not $o.strip) { throw 'the picture strip did not load' }
            if ($o.rows -lt 1 -or $o.rows -ne $o.blocks) { throw "caption rows $($o.rows), timeline blocks $($o.blocks)" }
            Test-WsSame $o.head "Caption lines [$($o.rows)]" 'the caption head'
            Test-WsSame $o.time "0:00.0 / $(Format-EdTime $len)" 'the clock'; Test-WsSame $o.golds 1 'gold things'; Test-WsSame $o.lit 'library' 'the lit menu row'
            [void]$wsNotes.Add("headless: '$($o.title)', $($o.rows) caption lines, clock $($o.time)")
        }
        Check 'headless: the timeline: a click moves the playhead there; Ctrl+B twice, a click on the piece and Delete take it out (the clip is shorter); Ctrl+Z puts it back, Ctrl+Y takes it out again' {
            [void](Invoke-EdPage @'
window.edClick = (f, y) => { const cv = document.getElementById('ed-timeline'), r = cv.getBoundingClientRect(), x = r.left + r.width * f; cv.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, clientX: x, clientY: r.top + y, pointerId: 1, button: 0, isPrimary: true })); cv.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, clientX: x, clientY: r.top + y, pointerId: 1, button: 0, isPrimary: true })); };
document.getElementById('ed-timeline').focus(); edClick(0.3, 10); return 1;
'@)
            $s = Get-EdPageState; $at = Get-EdSecs (($s.time -split ' / ')[0])
            if ([Math]::Abs($at - $len * 0.3) -gt 0.15) { throw "a click at 30% put the playhead at $($s.time) (the clip is $len s)" }
            Send-EdKey 'b' 2; [void](Invoke-EdPage "edClick(0.5, 10); return 1;"); Send-EdKey 'b' 2
            [void](Invoke-EdPage "edClick(0.4, 100); return 1;"); $s = Get-EdPageState; Test-WsSame $s.head 'Selected piece' 'the right panel after clicking the piece'
            Send-EdKey 'Delete'; $s = Get-EdPageState
            $shown = Get-EdSecs (($s.time -split ' / ')[1])
            if ([Math]::Abs($shown - $len * 0.8) -gt 0.25) { throw "after Delete the clip shows $($s.time); wanted about $([Math]::Round($len * 0.8, 1)) s" }
            if ($s.status -notmatch '^Deleted [\d.]+ seconds') { throw "the status: $($s.status)" }
            Send-EdKey 'z' 2; $s = Get-EdPageState; if ([Math]::Abs((Get-EdSecs (($s.time -split ' / ')[1])) - $len) -gt 0.06) { throw "Ctrl+Z: $($s.time)" }
            Send-EdKey 'y' 2; $s = Get-EdPageState; if ([Math]::Abs((Get-EdSecs (($s.time -split ' / ')[1])) - $shown) -gt 0.06) { throw "Ctrl+Y: $($s.time)" }
        }
        Check 'headless: Make the clip again sends exactly those edits (one new cut, no caption or sound change) to the job, which the test stand-in answers; the page loads the clip again and says Done' {
            $before = Get-EdRecCount
            $o = (Invoke-EdPage @'
document.getElementById('ed-make').click();
for (let i = 0; i < 80 && !/^Done|did not|stand-in/.test(document.getElementById('ed-status').textContent); i++) { await new Promise(r => setTimeout(r, 250)); }
await new Promise(r => setTimeout(r, 800));
return JSON.stringify({ status: document.getElementById('ed-status').textContent, src: document.getElementById('ed-media').getAttribute('src'), undo: document.getElementById('ed-undoedit').disabled });
'@) | ConvertFrom-Json
            if ($o.status -notmatch '^Done') { throw "the status: $($o.status)" }
            if ((Get-EdRecCount) -ne $before + 1) { throw 'the job did not run once' }
            $r = @(Get-EdRecs)[-1]; if (-not $r.remake) { throw 'not -Remake' }
            $cuts = @($r.edits.cuts); $base = @($edM.Clip.BaseCuts); if ($cuts.Count -ne $base.Count + 1) { throw "cuts sent: $(ConvertTo-Json $cuts -Compress)" }
            if ($r.edits.PSObject.Properties['captionCues'] -or $r.edits.PSObject.Properties['sounds']) { throw 'captions or sounds were sent though they were not changed' }
            if (-not $o.src) { throw 'the clip was not loaded again after the make' }; if (-not $o.undo) { throw 'the undo steps survived a make (today they start again)' }
        }
        Check 'headless: M adds a marker and puts the cursor in its note; with a note the AI button says how many; it asks for a second press, and the second sends the note to the ask job' {
            $before = Get-EdRecCount
            [void](Invoke-EdPage "document.getElementById('ed-timeline').focus(); edClick(0.6, 10); return 1;"); Send-EdKey 'm'
            $o = (Invoke-EdPage @'
await new Promise(r => setTimeout(r, 300)); const n = document.activeElement; const id = n && n.id; n.value = 'zoom in on my face here'; n.dispatchEvent(new Event('input')); n.blur();
await new Promise(r => setTimeout(r, 200)); const b = document.querySelector('#ed-ai button'); const t1 = b.textContent; b.click(); const t2 = b.textContent; return JSON.stringify({ id: id, t1: t1, t2: t2, head: document.getElementById('ed-prophead').textContent });
'@) | ConvertFrom-Json
            Test-WsSame $o.id 'ed-note' 'focus after M'; Test-WsSame $o.head 'Marker 1' 'the right panel'; Test-WsSame $o.t1 'Send 1 marker to the AI' 'the AI button'
            if ($o.t2 -notmatch 'press again') { throw "the first press did not arm it: $($o.t2)" }
            if ((Get-EdRecCount) -ne $before) { throw 'one press sent it' }
            $o = (Invoke-EdPage @'
document.querySelector('#ed-ai button').click();
for (let i = 0; i < 80 && !/^Done|did not|stand-in/.test(document.getElementById('ed-status').textContent); i++) { await new Promise(r => setTimeout(r, 250)); }
return document.getElementById('ed-status').textContent;
'@)
            if ($o -notmatch '^Done') { throw "the status: $o" }
            $r = @(Get-EdRecs)[-1]; if ([string]$r.ask -notmatch '1\. At second [\d.]+ of the source highlight \(0:\d\d\.\d into the finished clip\) - zoom in on my face here') { throw "the ask text: $($r.ask)" }
        }
        Check 'headless: Add a file: the chosen file waits for a second press, then goes up as one upload and is one of your sounds' {
            $wav = Join-Path $wsTmp 'up load.wav'; [IO.File]::WriteAllBytes($wav, (New-EdWav 60000 440))
            $doc = Invoke-WebCdp $script:edE 'DOM.getDocument' @{ depth = 0 }; $q = Invoke-WebCdp $script:edE 'DOM.querySelector' @{ nodeId = $doc.root.nodeId; selector = '#ed-file' }
            [void](Invoke-WebCdp $script:edE 'DOM.setFileInputFiles' @{ nodeId = $q.nodeId; files = @($wav) })
            $o = (Invoke-EdPage @'
await new Promise(r => setTimeout(r, 300)); const box = document.getElementById('ed-addconfirm'); const b = box.querySelector('button'); const t = b.textContent; const shown = !box.hidden;
b.click(); const t2 = b.textContent; b.click();
for (let i = 0; i < 80 && !/added to your sounds|not|could/.test(document.getElementById('ed-status').textContent); i++) { await new Promise(r => setTimeout(r, 250)); }
return JSON.stringify({ shown: shown, t: t, t2: t2, status: document.getElementById('ed-status').textContent, rows: [...document.querySelectorAll('#ed-sounds .ui-row')].map(r => r.textContent) });
'@) | ConvertFrom-Json
            if (-not $o.shown -or $o.t -notmatch 'up load\.wav') { throw "the confirm step: $($o.t)" }; if ($o.t2 -notmatch 'press again') { throw 'the first press did not arm it' }
            if ($o.status -notmatch '^1 sound added') { throw "the status: $($o.status)" }
            $got = Join-Path $script:edSounds 'up load.wav'; if (-not (Test-Path -LiteralPath $got)) { throw 'the file is not in the sounds folder' }
            if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($got)) -ne [Convert]::ToBase64String([IO.File]::ReadAllBytes($wav))) { throw 'the bytes differ' }
            if (@($o.rows) -notcontains 'up load') { throw "the list: $(@($o.rows) -join ', ')" }
        }
        Check 'headless: the two-press buttons are the framework''s plain ones (Drop my edits, Send markers, Previous version: outlined, never red), Delete stays red, and the page has no private arm button' {
            $o = (Invoke-EdPage @'
const cls = id => { const w = document.getElementById(id); return w ? [...w.querySelectorAll('button')].map(b => b.className).join(' ') : 'missing ' + id; };
return JSON.stringify({ reset: cls('ed-reset'), ai: cls('ed-ai'), prev: cls('ed-prev'), del: cls('ed-delete-wrap'), arm: document.querySelectorAll('#page-editor .ed-arm, #page-editor .ed-armed').length });
'@) | ConvertFrom-Json
            foreach ($k in 'reset', 'ai', 'prev') { if ($o.$k -notmatch 'ui-plain') { throw "$k is not a plain confirm button: $($o.$k)" }; if ($o.$k -match 'ui-stop') { throw "$k is red: $($o.$k)" } }
            if ($o.del -notmatch 'ui-stop') { throw "Delete is not red: $($o.del)" }; Test-WsSame $o.arm 0 'private arm buttons'
        }
        Check 'headless: the tools row: every icon tool is a 44 px icon with its name as aria-label and tooltip, and the whole row is no wider than today''s (795 px)' {
            $o = (Invoke-EdPage @'
const names = ['ed-undoedit', 'ed-redoedit', 'ed-split', 'ed-starthere', 'ed-endhere', 'ed-mark'];
const icons = names.map(id => { const b = document.getElementById(id); const r = b.getBoundingClientRect(); return { id: id, label: b.getAttribute('aria-label'), tip: b.getAttribute('title') || b.getAttribute('aria-description') || '', svg: !!b.querySelector('svg'), text: b.textContent.trim(), w: Math.round(r.width), h: Math.round(r.height) }; });
const t = document.getElementById('ed-tools'), kids = [...t.querySelectorAll('button')].filter(e => e.offsetParent), l = Math.min(...kids.map(e => e.getBoundingClientRect().left)), r = Math.max(...kids.map(e => e.getBoundingClientRect().right));
return JSON.stringify({ icons: icons, row: Math.round(r - l), same: kids.map(e => Math.round(e.getBoundingClientRect().height)) });
'@) | ConvertFrom-Json
            foreach ($i in $o.icons) { if (-not $i.svg -or $i.text -or -not $i.label -or $i.w -lt 44 -or $i.h -lt 44) { throw "tool $($i.id): $(ConvertTo-Json $i -Compress)" } }
            if ($o.row -gt 795) { throw "the tools row is $($o.row) px wide (today's is 795)" }
            [void]$wsNotes.Add("the tools row is $($o.row) px wide (today's Clip-Editor row is about 795 px)")
        }
        Check 'headless: the keyboard: Tab goes from back to the gold button, the sounds and their buttons, the caption lines, the transport, the tools and the timeline; each focused control shows a ring; Enter on Split splits; Space on Play plays; every control is 44 px tall' {
            [void](Invoke-EdPage "for (let i = 0; i < 80 && !document.querySelectorAll('#ed-caps .ui-row').length; i++) { await new Promise(r => setTimeout(r, 250)); } document.activeElement && document.activeElement.blur(); document.getElementById('ed-back').focus(); return 1;")      # the caption lines come back after the make reloaded the clip
            $seen = @(); $rings = 0; $n = 24
            for ($i = 0; $i -lt $n; $i++) {
                Send-EdKey 'Tab'
                $o = (Invoke-EdPage "const e = document.activeElement; const cs = getComputedStyle(e); return JSON.stringify({ id: e.id || (e.closest('[id]') || {}).id || '', ring: cs.outlineStyle !== 'none' && parseFloat(cs.outlineWidth) > 0 });") | ConvertFrom-Json
                $seen += [string]$o.id; if ($o.ring) { $rings++ }
            }
            $at = 0
            foreach ($want in @('ed-make', 'ed-sounds', 'ed-addfile', 'ed-caps', 'ed-tostart', 'ed-play', 'ed-split', 'ed-mark', 'ed-endlater', 'ed-timeline')) { $ix = -1; for ($k = $at; $k -lt $seen.Count; $k++) { if ($seen[$k] -eq $want) { $ix = $k; break } }; if ($ix -lt 0) { throw "Tab never reached $want after step $at. Order: $($seen -join ' > ')" }; $at = $ix }
            if ($rings -lt $n - 2) { throw "only $rings of $n focused controls showed a focus ring" }
            [void]$wsNotes.Add("Tab order (headless): $($seen -join ' > ')")
            [void](Invoke-EdPage "edClick(0.75, 10); document.getElementById('ed-split').focus(); return 1;"); Send-EdKey 'Enter'
            $s = Get-EdPageState; if ($s.status -notmatch '^Split\.') { throw "Enter on Split: $($s.status)" }
            [void](Invoke-EdPage "edClick(0.1, 10); document.getElementById('ed-play').focus(); return 1;"); Send-EdKey 'Space'
            $o = (Invoke-EdPage "const v = document.getElementById('ed-media'); for (let i = 0; i < 40 && v.paused; i++) { await new Promise(r => setTimeout(r, 100)); } await new Promise(r => setTimeout(r, 1500)); const r = { paused: v.paused, t: v.currentTime, word: document.getElementById('ed-play').textContent.trim() }; document.getElementById('ed-play').click(); return JSON.stringify(r);") | ConvertFrom-Json
            if ($o.paused -or $o.t -le 0) { throw "Space on Play did not play (paused $($o.paused), at $($o.t))" }; Test-WsSame $o.word 'Pause' 'the Play button while playing'
            $small = Invoke-EdPage "return JSON.stringify([...document.querySelectorAll('#page-editor button, #page-editor input:not([type=file]), #page-editor textarea')].filter(e => e.offsetParent && !e.closest('#ed-timeline')).filter(e => e.getBoundingClientRect().height < 43.5).map(e => (e.id || e.textContent.trim().slice(0, 20)) + ' ' + Math.round(e.getBoundingClientRect().height)));"
            if ($small -ne '[]') { throw "controls under 44 px: $small" }
        }
        Check 'headless: Back to the Library asks for Finished with this clip chosen' {
            $o = (Invoke-EdPage @'
window.__nav = null; const orig = window.history.pushState; document.getElementById('ed-back').click(); await new Promise(r => setTimeout(r, 600));
return JSON.stringify({ url: location.href, page: ((document.querySelector('.menu-row[aria-current=page]') || {}).dataset || {}).page });
'@) | ConvertFrom-Json
            if ($o.page -ne 'library') { throw "Back landed on $($o.page) ($($o.url))" }
            [void]$wsNotes.Add("Back from the editor lands on $($o.url)")
        }
        Check 'headless: with no clip the page says so in one grey line at the top left of the picture, the tools are off, and Add a file stays on' {
            [void](Invoke-EdPage "history.replaceState(null, '', location.pathname + '?page=editor&menu=folded'); location.reload(); return 1;")
            Start-Sleep -Milliseconds 800; $until = (Get-Date).AddSeconds(30); $ok = $false
            while (-not $ok -and (Get-Date) -lt $until) { try { $ok = [bool](Invoke-EdPage "return document.documentElement.getAttribute('data-ready') === '1' && !!document.getElementById('ed-media-note');") } catch { }; if (-not $ok) { Start-Sleep -Milliseconds 400 } }
            $o = (Invoke-EdPage @'
await new Promise(r => setTimeout(r, 500)); const n = document.getElementById('ed-media-note'), v = document.getElementById('ed-video').getBoundingClientRect(), nr = n.getBoundingClientRect();
return JSON.stringify({ note: n.textContent, shown: !n.hidden, dx: nr.left - v.left, dy: nr.top - v.top, split: document.getElementById('ed-split').disabled, make: document.getElementById('ed-make').disabled, add: document.getElementById('ed-addfile').disabled,
  props: document.getElementById('ed-props').textContent, align: getComputedStyle(n).textAlign });
'@) | ConvertFrom-Json
            Test-WsSame $o.note 'No clip is open.' 'the note'; if (-not $o.shown) { throw 'the note is hidden' }; if ($o.dx -gt 20 -or $o.dy -gt 24 -or $o.align -eq 'center') { throw "the note is not at the top left ($($o.dx), $($o.dy), $($o.align))" }
            if (-not $o.split -or -not $o.make) { throw 'tools are on with no clip' }; if ($o.add) { throw 'Add a file is off' }
            Test-WsSame $o.props 'Open a clip from the Library, under Finished, with Edit clip.' 'the right panel'
        }
    } finally {
        if ($script:edE) { Stop-WebEdge $script:edE }
        Start-Sleep -Milliseconds 800
        if ($ws3) { $lg = Get-Content $ws3.Log -Raw -ErrorAction SilentlyContinue; if ($lg -match 'error answering (GET|POST) /api') { [void]$wsNotes.Add("server errors in the headless run: $(([regex]::Matches($lg, 'error answering [^\r\n]+') | ForEach-Object { $_.Value }) -join ' | ')") } }
        Stop-WsServer $ws3; foreach ($n in $edWas3.Keys) { Set-EdEnv $n $edWas3[$n] }
    }
}

foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
