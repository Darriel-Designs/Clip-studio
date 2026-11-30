# The Settings page as a web page (Routes\settings.ps1, Web\pages\settings, and its two views that are windows of their own today: Who does what and Your AI), run for real.
# Every server here runs with -TestHooks and its own temp settings.json, seen-clips.json and log; the seats file (the server's -Seam SeatsFile), the logins' state (CLIP_LOGINS_STATE)
# and the folder the sign-ins are looked for in (CLIP_LOGINS_HOME) are temp files too. The recordings are a scratch folder holding one tiny made-up clip (made here with
# ffmpeg's test pattern), so the preview job draws its stills from that and nothing else; its settings have no hook cover and no captions, so nothing is written into the
# tools folder. CLIP_CLAUDE_EXE points at a file that does not exist (the app's own dry setting): no AI is asked. The app's own settings.json is compared before and after.
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Settings-Tests.ps1      (or the same with pwsh 7)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Settings page as a web page (PowerShell $($PSVersionTable.PSVersion)):"

$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-settings-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $wsTmp)
$wsNotes = New-Object Collections.ArrayList

# ---------- the frame, as Tests\Web-Shell-Tests.ps1 has it ----------
function Invoke-WsRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [int]$TimeoutMs = 60000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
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
function Start-WsServer([string]$Recs, [string]$SettingsJson, [switch]$NoTools) {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $wsTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, $SettingsJson, (New-Object Text.UTF8Encoding($false)))
    $seen = Join-Path $wsTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $wsTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wsServer, '-PrintUrl', '-TestHooks', '-Recordings', $Recs, '-Instance', "sxtest-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log, '-Seam', "SeatsFile=$sxSeatsFile")
    if ($NoTools) {      # a pretend Mac that finds no ffmpeg, so the shell draws its missing-tool line: as Tests\Web-Menu-Fit-Tests.ps1 Start-MfServer -NoTools does it (the per-test seam, this child's alone; a PATH with no ffmpeg; its own temp, cache, work and trash folders)
        $argv[-1] = "SeatsFile=$sxSeatsFile;Platform=mac"
        $d = Join-Path $wsTmp "notools-$tag"; foreach ($sub in 'temp', 'home', 'cache', 'jobs', 'work', 'feedback', 'trash') { [void](New-Item -ItemType Directory -Force (Join-Path $d $sub)) }
        $sys = [string]$env:SystemRoot; if (-not $sys) { $sys = 'C:\Windows' }
        $e = $psi.EnvironmentVariables
        foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_PLATFORM', 'CLIP_PLATFORM_TEST', 'ANTHROPIC_API_KEY') { if ($e.ContainsKey($k)) { $e.Remove($k) } }
        $e['PATH'] = "$sys\System32;$sys;$sys\System32\WindowsPowerShell\v1.0"
        $e['TEMP'] = Join-Path $d 'temp'; $e['TMP'] = Join-Path $d 'temp'; $e['TMPDIR'] = Join-Path $d 'temp'; $e['HOME'] = Join-Path $d 'home'
        $e['CLIP_CACHE_DIR'] = Join-Path $d 'cache'; $e['CLIP_JOBS_DIR'] = Join-Path $d 'jobs'; $e['CLIP_WORK_DIR'] = Join-Path $d 'work'; $e['CLIP_FEEDBACK_DIR'] = Join-Path $d 'feedback'
        $e['CLIP_TRASH_DIR'] = Join-Path $d 'trash'; $e['CLIP_FILEOPS_STUB'] = Join-Path $d 'fileops.log'; $e['CLIP_CLAUDE_EXE'] = Join-Path $d 'no-claude-here.exe'
    }
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Settings = $set; Seen = $seen; Log = $log }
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
function Get-SxJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function Wait-SxJob($s, [string]$Id, [int]$Sec = 120) { $until = (Get-Date).AddSeconds($Sec); do { Start-Sleep -Milliseconds 300; $v = Get-SxJson $s "/api/jobs/status?id=$Id" } while ($v.State -eq 'running' -and (Get-Date) -lt $until); return $v }
function Get-SxBytes([string]$f) { if (Test-Path -LiteralPath $f) { return [Convert]::ToBase64String([IO.File]::ReadAllBytes($f)) }; return '' }

# ---------- the page driven in headless Edge: the one shared driver, Tests\Web-Cdp.ps1 (thin wrappers only; the browser of this file is $script:sxE) ----------
. (Join-Path $PSScriptRoot 'Web-Cdp.ps1')
$sxEdge = $script:WebEdgeExe; $script:sxE = $null
function Start-SxEdge([string]$Url) { $script:sxE = Start-WebEdge $Url 1448 889 $wsTmp; [void](Invoke-WebCdp $script:sxE 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 889; deviceScaleFactor = 1; mobile = $false }); return $script:sxE }      # the viewport itself is 1448 x 889, as the window is
function Invoke-SxJs([string]$Js) { return (Invoke-WebJs $script:sxE $Js) }
function Send-SxKey([string]$Key) { Send-WebKey $script:sxE $Key -AfterMs 150 }
function Stop-SxEdge($e) { Stop-WebEdge $e; $script:sxE = $null }

# ---------- the fixture ----------
$sxAppSettings = Join-Path $root 'settings.json'; $sxAppBefore = Get-SxBytes $sxAppSettings
$sxAppSeats = Join-Path $root 'Feedback\seats.json'; $sxSeatsBefore = Get-SxBytes $sxAppSeats
$sxEnv = @{}; foreach ($k in 'CLIP_LOGINS_STATE', 'CLIP_LOGINS_HOME', 'CLIP_CLAUDE_EXE', 'CLIPSTUDIO_RECORDINGS', 'CLIP_PLATFORM_TEST', 'CLIP_KEYCHAIN_EXE', 'CLIP_KEYCHAIN_STATE', 'CLIP_KEYCHAIN_LOG') { $sxEnv[$k] = [Environment]::GetEnvironmentVariable($k) }
$sxSeatsFile = Join-Path $wsTmp 'seats.json'; $sxSeatsWas = $script:CrewSeatsFile; $script:CrewSeatsFile = $sxSeatsFile      # the engine in this process reads the same file the server is given with -Seam SeatsFile
$env:CLIP_LOGINS_STATE = Join-Path $wsTmp 'claude-logins.json'
$env:CLIP_LOGINS_HOME = Join-Path $wsTmp 'home'; New-Item -ItemType Directory -Force (Join-Path $env:CLIP_LOGINS_HOME '.claude-team') | Out-Null; [IO.File]::WriteAllText((Join-Path $env:CLIP_LOGINS_HOME '.claude-team\.credentials.json'), 'stand-in')
$env:CLIP_CLAUDE_EXE = Join-Path $wsTmp 'no-such-claude.exe'
# The key store's test mode: the Mac way (the login keychain through `security`) taken through Tests\Stand-In-Security.ps1 and a scratch file, on any machine. No check
# writes the real user environment or a real keychain, or reads a real key: the only key anywhere here is this made-up one.
$sxKcState = Join-Path $wsTmp 'keychain.json'; $sxKcLog = Join-Path $wsTmp 'keychain.log'; $sxKcExe = Join-Path $root 'Tests\Stand-In-Security.ps1'
$sxFakeKey = 'sk-test-' + [Guid]::NewGuid().ToString('N') + '-madeup'
function Set-SxKeyTestMode([bool]$on) { if ($on) { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_KEYCHAIN_EXE = $sxKcExe; $env:CLIP_KEYCHAIN_STATE = $sxKcState; $env:CLIP_KEYCHAIN_LOG = $sxKcLog } else { foreach ($k in 'CLIP_PLATFORM_TEST', 'CLIP_KEYCHAIN_EXE', 'CLIP_KEYCHAIN_STATE', 'CLIP_KEYCHAIN_LOG') { [Environment]::SetEnvironmentVariable($k, $null) } } }
function Get-SxSha([string]$t) { $sh = [Security.Cryptography.SHA256]::Create(); try { return (($sh.ComputeHash([Text.Encoding]::UTF8.GetBytes($t)) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sh.Dispose() } }
# The scratch recordings: one tiny made-up clip (4 s of ffmpeg's test pattern), where Find-PreviewClip looks for the newest found clip.
$sxRecs = Join-Path $wsTmp 'recs'; $sxRec = '2026-11-28 10-00-00'; $sxClipDir = Join-Path $sxRecs "Highlights\$sxRec"; New-Item -ItemType Directory -Force $sxClipDir | Out-Null
$sxClip = Join-Path $sxClipDir "$sxRec highlight 01 at 0-00-05.mp4"
# Settings as he might have them, with no hook cover and no captions (the preview then writes nothing into the tools folder), and keys this page does not show.
$sxStart = [ordered]@{ blur = $false; crop = $false; captions = $false; highlightCount = 8; highlightSeconds = 45; smartPicks = $true; aiPicks = $true; editKit = $false; ratio = '9:16'; layoutFill = $false; layoutFit = $true
    layoutGameplay = $true; layoutStory = $true; fitCrop = '4:3'; focus = 'police chases'; captionStyle = 'pop'; hook = $false; hookText = 'Big line'; cam = [ordered]@{ x = 0; y = 0; w = 0; h = 0 }; layoutHook = $true; rehookText = 'Wait for it'
    splitAfterStream = 'ask'; contentKind = 'reaction'; topic = ''; reactionPicture = 'faces'; reactionTop = 'right'; lowChinWords = 'below'; runWaits = 'story'; skin = 'controlroom' }
$sxStartJson = $sxStart | ConvertTo-Json -Depth 5
$sxGood = [ordered]@{ ratio = '1:1'; runWaits = 'never'; layoutHook = $false; layoutFill = $true; layoutFit = $false; layoutGameplay = $true; layoutStory = $false; fitCrop = '1:1'; reactionPicture = 'camera'; reactionTop = 'left'
    lowChinWords = 'above'; cam = [ordered]@{ x = 10; y = 20; w = 300; h = 200 }; captions = $false; captionStyle = 'glow'; hook = $false; hookText = 'A headline'; rehookText = 'Then'; focus = "  crashes   and`n yelling "
    highlightCount = 12; highlightSeconds = 60; aiPicks = $false; smartPicks = $true; editKit = $true }
function New-SxBody($over) { $o = [ordered]@{}; foreach ($k in $sxGood.Keys) { $o[$k] = $sxGood[$k] }; foreach ($k in $over.Keys) { $o[$k] = $over[$k] }; return (@{ settings = $o } | ConvertTo-Json -Depth 5 -Compress) }

try {
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Theme.ps1'); . (Join-Path $root 'Skin-Picker.ps1'); . (Join-Path $root 'Stages.ps1')      # the engine, to compare against
    . (Join-Path $root 'Settings-Model.ps1')
    $ff = Get-ClipFfmpeg
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=1280x720:rate=30:duration=4', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', $sxClip)
    if ($r.ExitCode -ne 0) { throw "the tiny clip could not be made: $($r.Error)" }
    # Whether Convert-Clip.ps1 can run its preview under this PowerShell at all (under PowerShell 7 its Reaction-Picture.ps1 does not compile: an engine item). The
    # preview checks then hold the page to the honest answer: the job fails and the page says the preview could not be made.
    $pvTry = Join-Path $wsTmp 'pv-try'; $pvSet = Join-Path $wsTmp 'pv-try.json'; [IO.File]::WriteAllText($pvSet, $sxStartJson)
    & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Convert-Clip.ps1') -Path $sxClip -PreviewDir $pvTry -PreviewAt 1 -SettingsOverride $pvSet -Quiet *> $null
    $sxPvWorks = Test-Path -LiteralPath (Join-Path $pvTry 'preview.json')
    [void]$wsNotes.Add("Convert-Clip.ps1 -PreviewDir runs under this PowerShell: $sxPvWorks")

    Check 'the Settings page''s files are there and ASCII; its scripts build no HTML from text; its route file and its worker make no Windows-only call and run nothing but the app''s own scripts' {
        foreach ($f in 'Routes\settings.ps1', 'Settings-Model.ps1', 'Ai-Check.ps1', 'Tests\Stand-In-Security.ps1', 'Web\pages\settings\page.js', 'Web\pages\settings\page.css') { $p = Join-Path $root $f; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }; foreach ($x in [IO.File]::ReadAllBytes($p)) { if ($x -gt 127) { throw "$f has a byte over 127" } } }
        foreach ($f in 'Web\pages\settings\page.js') { $js = [IO.File]::ReadAllText((Join-Path $root $f)); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(') { if ($js.Contains($bad)) { throw "$f uses $bad" } } }
        foreach ($f in 'Routes\settings.ps1', 'Ai-Check.ps1') { $rt = [IO.File]::ReadAllText((Join-Path $root $f)); foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'Get-CimInstance', 'WindowStyle', 'System.Windows', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type', 'HKCU:', 'SetEnvironmentVariable') { if ($rt.Contains($bad)) { throw "$f uses $bad" } } }
        $css = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\settings\page.css')); foreach ($l in ($css -split "`n")) { if ($l -match '^\s*[.#a-z]' -and $l -match '\{' -and $l -notmatch '^#page-settings') { throw "a style not scoped under #page-settings: $l" } }; if ($css -match '#[0-9A-Fa-f]{3,6}\b(?![^{]*\{)' -and $css -match ':\s*#[0-9A-Fa-f]{3,6}') { throw 'a colour of its own' }
    }

    # ---------- the Settings model (Settings-Model.ps1), Ai-Check.ps1 and the key store, in this process ----------
    Check 'the copied blocks have a home: none is left in Routes\settings.ps1, the page''s own worker is gone, the route calls Settings-Model.ps1 and runs Ai-Check.ps1; the model''s one Windows-only call is the key store''s, behind Get-SmKeyStore' {
        $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\settings.ps1'))
        if ($rt.Contains('COPIED FROM')) { throw 'a copied block is still in the route' }
        if (Test-Path -LiteralPath (Join-Path $root 'Workers\Settings-Ai-Worker.ps1')) { throw 'the copied worker is still there' }
        if ($rt -notmatch "SxWorker = 'Ai-Check\.ps1'") { throw 'the jobs do not run Ai-Check.ps1' }
        foreach ($fn in 'Get-SmChoices', 'Find-SmPreviewClip', 'Get-SmSettingsToSave', 'Get-SmSeatsView', 'Save-SmSeatChoices', 'Get-SmAiView', 'Save-SmAiSeats', 'Get-SmLoginEdit', 'Get-SmLoginNewName', 'Save-SmAiKey', 'Remove-SmAiKey', 'Get-SmCan') { if (-not $rt.Contains($fn)) { throw "the route does not call $fn" } }
        $m = [IO.File]::ReadAllText((Join-Path $root 'Settings-Model.ps1'))
        foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'Get-CimInstance', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type', 'HKCU:', 'APPDATA', 'WINDIR', 'C:\') { if ($m.Contains($bad)) { throw "Settings-Model.ps1 uses $bad" } }
        $sxEnvLines = @($m -split "`n" | Where-Object { $_ -match 'SetEnvironmentVariable' }); if ($sxEnvLines.Count) { throw "SetEnvironmentVariable in the model (the one key store is Platform.ps1's): $($sxEnvLines -join ' | ')" }
        foreach ($f in 'Clip-Ai.ps1', 'Clip-Seats.ps1', 'Clip-Settings.glass.ps1') { if (-not ([IO.File]::ReadAllText((Join-Path $root $f))).Contains("'Settings-Model.ps1'")) { throw "$f does not share the model" } }
        $ai = [IO.File]::ReadAllText((Join-Path $root 'Clip-Ai.ps1')); if ($ai.Contains('SetEnvironmentVariable')) { throw 'Clip-Ai.ps1 still writes the key itself' }; foreach ($fn in 'Save-SmAiKey', 'Remove-SmAiKey', 'Invoke-SmAiTest', 'SmPresets') { if (-not $ai.Contains($fn)) { throw "Clip-Ai.ps1 does not call $fn" } }
    }
    Check 'the key store: on Windows (not in test mode) it is the user environment, as Clip-Ai.ps1 always wrote it; the env way finds, and stops finding, a made-up name in this process only' {
        Set-SxKeyTestMode $false
        $ks = Get-SmKeyStore
        if (Test-ClipIsWindows) { Test-WsSame $ks.Kind 'env' 'the store'; Test-WsSame ($script:SmKeyWriteScopes -join ',') 'User,Process' 'what Save key wrote'; Test-WsSame ($script:SmKeyReadScopes -join ',') 'Process,User,Machine' 'what Get-AiSeatKey reads' }
        elseif (Test-ClipIsMac) { Test-WsSame $ks.Kind 'keychain' 'the store'; Test-WsSame $ks.Exe '/usr/bin/security' 'the tool' } else { Test-WsSame $ks.Kind 'none' 'the store' }
        $n = 'CLIPSTUDIO_P10_TEST_' + [Guid]::NewGuid().ToString('N')
        try {
            Test-WsSame (Test-SmEnvKey $n @('Process')) $false 'not there at first'
            [Environment]::SetEnvironmentVariable($n, 'made-up-value', 'Process'); Test-WsSame (Test-SmEnvKey $n @('Process')) $true 'set'
            [Environment]::SetEnvironmentVariable($n, $null, 'Process'); Test-WsSame (Test-SmEnvKey $n @('Process')) $false 'cleared'
        } finally { [Environment]::SetEnvironmentVariable($n, $null) }
    }
    Check 'the key store refuses a name it does not keep and a paste that is not a key, and never says the key back' {
        foreach ($k in '', 'short', 'has space inside it', ('x' * 401), 'quote"inside1234', "new`nline12345", 'semi;colon12345') { $r = Save-SmAiKey 'CLIPSTUDIO_PILOT_KEY' $k; Test-WsSame $r.Ok $false "refused: $($k.Length) letters"; if ($k -and $r.Said.Contains($k)) { throw 'the key was said back' } }
        $r = Save-SmAiKey 'PATH' $sxFakeKey; Test-WsSame $r.Ok $false 'a name it does not keep'; Test-WsSame $r.Said 'Not a key this app keeps.' 'its words'
        $r = Remove-SmAiKey 'PATH'; Test-WsSame $r.Ok $false 'remove: a name it does not keep'
        Test-WsSame (Test-SmAiKeySaved 'PATH') $false 'a name it does not keep is never saved'
        Test-WsSame (Test-SmKeyText "  $sxFakeKey  ") $true 'a pasted key with spaces around it'
    }
    Check 'the Mac way (the login keychain through security, on the stand-in): Save key gives the key on standard input only, the item is found, Remove deletes it, a second Remove says none was saved; it all goes through Platform.ps1''s one key store (Save-AiKey), in test mode too' {
        Remove-Item -LiteralPath $sxKcState, $sxKcLog -ErrorAction SilentlyContinue
        Set-SxKeyTestMode $true
        try {
            $ks = Get-SmKeyStore; Test-WsSame $ks.Kind 'keychain' 'the store'; Test-WsSame (Get-SmCan).SaveKey $true 'Can.SaveKey'
            Test-WsSame (Test-SmAiKeySaved 'CLIPSTUDIO_COPILOT_KEY') $false 'none at first'
            $r = Save-SmAiKey 'CLIPSTUDIO_COPILOT_KEY' "  $sxFakeKey  "; Test-WsSame $r.Ok $true "saved: $($r.Said)"; Test-WsSame $r.Said 'Key saved. Press Test this AI to check it.' 'the words'
            Test-WsSame (Test-SmAiKeySaved 'CLIPSTUDIO_COPILOT_KEY') $true 'found'; Test-WsSame (Test-SmAiKeySaved 'CLIPSTUDIO_PILOT_KEY') $false 'another is not'
            $it = (Get-Content -LiteralPath $sxKcState -Raw | ConvertFrom-Json).'ClipStudio|CLIPSTUDIO_COPILOT_KEY'
            Test-WsSame $it.sha256 (Get-SxSha $sxFakeKey) 'the key the keychain got (trimmed), compared by its hash'; Test-WsSame $it.label 'Clip Studio CLIPSTUDIO_COPILOT_KEY' 'its label'
            $lg = [IO.File]::ReadAllText($sxKcLog)
            if ($lg.Contains($sxFakeKey)) { throw 'the key is in the stand-in''s log: it went on a command line or was echoed' }
            foreach ($l in @($lg -split "`n" | Where-Object { $_ -like 'ARGV *' })) { if ($l -match '-w') { throw "a command line carries -w: $l" } }
            if ($lg -notmatch "STDIN add-generic-password -U -s ClipStudio -a CLIPSTUDIO_COPILOT_KEY -l Clip Studio CLIPSTUDIO_COPILOT_KEY -w <$($sxFakeKey.Length) letters>") { throw "the -i line: $lg" }
            if ($lg -notmatch 'ARGV find-generic-password -s ClipStudio -a CLIPSTUDIO_COPILOT_KEY') { throw 'not looked up without -w' }
            $r = Save-SmAiKey 'CLIPSTUDIO_COPILOT_KEY' ($sxFakeKey + 'b'); Test-WsSame $r.Ok $true 'saved over (-U)'; Test-WsSame ((Get-Content -LiteralPath $sxKcState -Raw | ConvertFrom-Json).'ClipStudio|CLIPSTUDIO_COPILOT_KEY'.sha256) (Get-SxSha ($sxFakeKey + 'b')) 'the new one'
            $r = Remove-SmAiKey 'CLIPSTUDIO_COPILOT_KEY'; Test-WsSame $r.Ok $true 'removed'; Test-WsSame $r.Said 'Key removed.' 'the words'; Test-WsSame (Test-SmAiKeySaved 'CLIPSTUDIO_COPILOT_KEY') $false 'gone'
            $r = Remove-SmAiKey 'CLIPSTUDIO_COPILOT_KEY'; Test-WsSame $r.Ok $false 'again'; Test-WsSame $r.Said 'No key was saved.' 'its words'
            $script:sxAskedP1 = @(); function Save-AiKey([string]$Name, [string]$Key) { $script:sxAskedP1 += $Name; return @{ ok = $true; said = 'recorded' } }
            try { Test-WsSame (Save-SmAiKey 'CLIPSTUDIO_PILOT_KEY' $sxFakeKey).Ok $true 'saved through the one store'; Test-WsSame ($script:sxAskedP1 -join ',') 'CLIPSTUDIO_PILOT_KEY' 'Platform.ps1 Save-AiKey asked' } finally { Remove-Item Function:\Save-AiKey -ErrorAction SilentlyContinue }
        } finally { Set-SxKeyTestMode $false }
    }
    Check 'the two checks through Settings-Model.ps1 and Ai-Check.ps1 on the app''s dry stand-in Claude (no AI is asked): the window''s words; Ai-Check.ps1 writes { Ok, Said } and refuses a -Do it does not know' {
        $a = Invoke-SmAiTest ([pscustomobject]@{ kind = 'claude-login'; base = ''; model = ''; keyEnv = 'CLIPSTUDIO_PILOT_KEY'; name = 'Claude' }); Test-WsSame $a.Ok $false 'no answer'; if ($a.Said -notmatch '^No answer: ') { throw "said: $($a.Said)" }
        $b = Invoke-SmSignInCheck ''; Test-WsSame $b.LoggedIn $false 'not signed in'; Test-WsSame $b.Said 'The Claude tool was not found on this PC.' 'its words'
        $res = Join-Path $wsTmp 'ai-check.json'; $lf = Join-Path $wsTmp 'ai-check.log'
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Ai-Check.ps1') -Do signin -Name 'Usual' -ResultFile $res -LogFile $lf *> $null
        Test-WsSame $LASTEXITCODE 0 'exit'; $j = Get-Content -LiteralPath $res -Raw | ConvertFrom-Json; Test-WsSame $j.Ok $false 'Ok'; Test-WsSame $j.Said 'The Claude tool was not found on this PC.' 'Said'
        if ((Get-Content -LiteralPath $lf -Raw) -notmatch 'Check sign-in for Usual: not signed in') { throw 'not logged' }
        $sf = Join-Path $wsTmp 'ai-check-seat.json'; [IO.File]::WriteAllText($sf, '{"kind":"claude-login","base":"","model":"","keyEnv":"CLIPSTUDIO_PILOT_KEY","name":"Claude"}')
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Ai-Check.ps1') -Do test -SeatFile $sf -ResultFile $res *> $null
        $j = Get-Content -LiteralPath $res -Raw | ConvertFrom-Json; Test-WsSame $j.Ok $false 'test Ok'; if ($j.Said -notmatch '^No answer: ') { throw "said: $($j.Said)" }; if (Test-Path -LiteralPath $sf) { throw 'the seat file was left' }
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Ai-Check.ps1') -Do nothing *> $null; Test-WsSame $LASTEXITCODE 2 'a -Do it does not know'
    }
    Check 'the window''s pieces now asked of the model give its old answers: what leaves this PC for every seat and way (Clip-Seats.ps1 Show-Leaves), the presets (Clip-Ai.ps1:20)' {
        foreach ($id in $script:CrewOrder) { $s = Get-CrewSeat $id; foreach ($who in $(if (@($s.may).Count) { @($s.may) } else { @('') })) { foreach ($st in $false, $true) {
            $t = $s.PSObject.Copy(); if ($who) { $t.who = $who }; if (@($s.may).Count) { $t.stays = $st }; $w = Get-CrewSeatWorker $id $t
            # the window's own lines, as they were before they moved
            $bold = 'Nothing.'; $rest = ''
            if ($w.Sends) { $bold = [string]$t.leaves; $rest = 'No video and no sound.' } elseif (-not $t.may.Count) { $rest = [string]$t.leaves } elseif ($t.who -eq 'you') { $rest = $(if ($id -eq 'poster') { 'You write the captions. Nothing is ever posted without your yes.' } else { 'You do this job, at its desk.' }) } elseif ($t.who -eq 'rules') { $rest = 'The rules do this job.' } elseif ($t.stays) { $rest = 'It stays on this PC: the rules do this job.' } elseif ($w.NotBuilt) { $rest = $(if ($id -eq 'poster') { 'Not built yet: captions are drafted on the Post page, as before.' } else { 'Not built yet: the rules do this job. The AI has no call for this job.' }) } else { $rest = '"Let the AI pick and trim" is off in Settings, so no AI is asked.' }
            $lv = Get-SmLeaves $id $t $w; Test-WsSame "$($lv.Bold)|$($lv.Rest)" "$bold|$rest" "$id $who $st" } } }
        Test-WsSame (@($script:SmPresets.Keys) -join ',') 'openai,gemini,local,custom' 'the presets'; Test-WsSame $script:SmPresets.gemini.base 'https://generativelanguage.googleapis.com/v1beta/openai' 'Gemini''s address'
    }
    Check 'Claude-Picker.ps1''s stamped stills: on Windows the filter is exactly the line it always was; elsewhere the font comes from the machine''s font folders, or the still goes without a stamp' {
        . (Join-Path $root 'Claude-Picker.ps1')
        $f = Get-PickerStampFilter '12 s'
        if (Test-ClipIsWindows) { Test-WsSame $f "scale=640:-2,drawtext=fontfile='C\:/Windows/Fonts/arialbd.ttf':text='12 s':x=12:y=10:fontsize=34:fontcolor=white:box=1:boxcolor=black@0.65:boxborderw=8" 'Windows' }
        elseif ($f -ne 'scale=640:-2' -and $f -notmatch "^scale=640:-2,drawtext=fontfile='/[^']+\.ttf':text='12 s':") { throw "the filter: $f" }
        $src = [IO.File]::ReadAllText((Join-Path $root 'Claude-Picker.ps1')); if (([regex]::Matches($src, 'Windows/Fonts')).Count -ne 1) { throw 'a Windows font path outside Get-PickerStampFont' }
    }

    $w = $null
    try {
        Remove-Item -LiteralPath $sxKcState, $sxKcLog -ErrorAction SilentlyContinue; Set-SxKeyTestMode $true      # this server keeps keys on the stand-in keychain
        try { $w = Start-WsServer $sxRecs $sxStartJson } finally { Set-SxKeyTestMode $false }
        $sess = Get-WsSession $w
        $script:SettingsFile = $w.Settings      # the engine in this process reads the server's own copy
        Check 'GET /api/settings equals the engine, field by field (Get-ClipSettings, the keys only the file has, Get-RunWaits, Test-CaptionSupport, Get-SkinAsk, the newest found clip)' {
            $d = Get-SxJson $w '/api/settings'; $s = Get-ClipSettings; $c = $d.Choices
            Test-WsSame $c.ratio $s.ratio 'ratio'; Test-WsSame $c.fitCrop '4:3' 'fitCrop'; Test-WsSame $c.captionStyle $s.captionStyle 'captionStyle'; Test-WsSame $c.runWaits (Get-RunWaits) 'runWaits'
            foreach ($k in 'layoutFill', 'layoutFit', 'layoutGameplay', 'layoutStory', 'captions', 'hook', 'aiPicks', 'smartPicks', 'editKit') { Test-WsSame $c.$k ([bool]$s.$k) $k }
            foreach ($k in 'hookText', 'focus') { Test-WsSame $c.$k $s.$k $k }; Test-WsSame $c.highlightCount $s.highlightCount 'count'; Test-WsSame $c.highlightSeconds $s.highlightSeconds 'seconds'
            Test-WsSame $c.layoutHook $true 'layoutHook (file only)'; Test-WsSame $c.rehookText 'Wait for it' 'rehookText (file only)'; Test-WsSame $c.reactionTop 'right' 'reactionTop'; Test-WsSame $c.lowChinWords 'below' 'lowChinWords'; Test-WsSame $c.reactionPicture 'faces' 'reactionPicture'
            foreach ($k in 'x', 'y', 'w', 'h') { Test-WsSame $c.cam.$k ([int]$s.cam.$k) "cam.$k" }
            Test-WsSame $d.CaptionSupport ([bool](Test-CaptionSupport)) 'CaptionSupport'; Test-WsSame $d.AskLook ([bool](Get-SkinAsk)) 'AskLook'; Test-WsSame $d.HasAi $true 'HasAi'
            Test-WsSame $d.PreviewClip (Split-Path $sxClip -Leaf) 'the preview clip'; Test-WsSame $d.Look 'Control room' 'the one look'
            Test-WsSame $d.Can.Detect ([IO.Path]::DirectorySeparatorChar -eq '\') 'Detect only where Streamlabs can be read'; Test-WsSame $d.Can.CapCut (([IO.Path]::DirectorySeparatorChar -eq '\') -or [bool](Get-CapCutDraftsDir)) 'the CapCut kit on Windows; elsewhere only where CapCut''s drafts folder is there (Platform.ps1 Get-ClipCapabilities, M17 item 1, M20)'
        }
        Check 'Save writes every choice into settings.json, keeps every other key, mirrors blur and crop, tidies the focus text, and writes what changed to the app''s log' {
            $r = Invoke-WsPost $w $sess '/api/settings/save' (New-SxBody @{}); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $j = Get-Content -LiteralPath $w.Settings -Raw | ConvertFrom-Json
            foreach ($k in 'ratio', 'runWaits', 'fitCrop', 'reactionPicture', 'reactionTop', 'lowChinWords', 'captionStyle', 'hookText', 'rehookText', 'highlightCount', 'highlightSeconds') { Test-WsSame $j.$k $sxGood[$k] $k }
            foreach ($k in 'layoutHook', 'layoutFill', 'layoutFit', 'layoutGameplay', 'layoutStory', 'captions', 'hook', 'aiPicks', 'smartPicks', 'editKit') { Test-WsSame $j.$k $sxGood[$k] $k }
            Test-WsSame $j.focus 'crashes and yelling' 'focus'; Test-WsSame $j.blur $false 'blur = Whole picture'; Test-WsSame $j.crop $true 'crop = Full screen'
            Test-WsSame "$($j.cam.x),$($j.cam.y),$($j.cam.w),$($j.cam.h)" '10,20,300,200' 'cam'
            Test-WsSame $j.contentKind 'reaction' 'a key the page does not show'; Test-WsSame $j.splitAfterStream 'ask' 'another'; Test-WsSame $j.skin 'controlroom' 'the look'
            $log = Get-Content -LiteralPath $w.Log -Raw; if ($log -notmatch 'settings\.save : saved the settings \(settings\.json\): .*ratio ''9:16'' -> ''1:1''') { throw "the log line: $log" }
            $r = Invoke-WsPost $w $sess '/api/settings/save' (New-SxBody @{}); if ((Get-Content -LiteralPath $w.Log -Raw) -notmatch 'nothing was changed') { throw 'a second save with nothing changed should say so' }
        }
        Check 'Save refuses a wrong value (400) and leaves the file as it was: a shape not offered, a number out of range or not whole, text too long, a switch that is not on or off, no facecam area' {
            $before = Get-SxBytes $w.Settings
            $bad = @(@{ ratio = '2:1' }, @{ highlightCount = 31 }, @{ highlightSeconds = 14 }, @{ highlightCount = 7.5 }, @{ hookText = ('x' * 61) }, @{ rehookText = ('x' * 41) }, @{ focus = ('x' * 301) }, @{ layoutFill = 'yes' }, @{ captionStyle = 'Pop' }, @{ runWaits = 'always' },
                @{ cam = @{ x = -1; y = 0; w = 0; h = 0 } }, @{ cam = @{ x = 0; y = 2161; w = 0; h = 0 } }, @{ cam = $null }, @{ aiPicks = 1 })
            foreach ($b in $bad) { $r = Invoke-WsPost $w $sess '/api/settings/save' (New-SxBody $b); if ($r.Status -ne 400) { throw "$(($b | ConvertTo-Json -Compress)) answered $($r.Status)" } }
            $r = Invoke-WsPost $w $sess '/api/settings/save' '{}'; Test-WsSame $r.Status 400 'no settings'
            Test-WsSame (Get-SxBytes $w.Settings) $before 'the file'
        }
        Check 'House finish in Resolve (R4): GET gives the choice as Get-ClipFinishGlobal reads it (absent: Every clip) and the pack''s line as Clip-Settings.glass.ps1 says it; Save writes resolveFinish; a word not offered is refused; a save without it keeps it' {
            . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Resolve-Finish.ps1')
            $was = [IO.File]::ReadAllText($w.Settings)
            try {
                $sj = $was | ConvertFrom-Json; if ($sj.PSObject.Properties['resolveFinish']) { $sj.PSObject.Properties.Remove('resolveFinish') }; [IO.File]::WriteAllText($w.Settings, ($sj | ConvertTo-Json -Depth 8))
                $d = Get-SxJson $w '/api/settings'; Test-WsSame $d.Choices.resolveFinish 'all' 'absent is Every clip'; Test-WsSame $d.Choices.resolveFinish (Get-ClipFinishGlobal) 'Get-ClipFinishGlobal'
                $fp = Get-ClipFinishPack; Test-WsSame $d.FinishPack.Ok ([bool]$fp.Ok) 'the pack'
                if ($fp.Ok) { if ($d.FinishPack.Line -notmatch '^Ready: ') { throw "the line: $($d.FinishPack.Line)" } }
                else { $w0 = [string]$fp.Why; $first = ($w0 -split '(?<=\.)\s', 2)[0]; Test-WsSame $d.FinishPack.Line ('To come: ' + $first.Substring(0, 1).ToUpper() + $first.Substring(1)) 'the line'; Test-WsSame $d.FinishPack.Tip ($w0.Substring(0, 1).ToUpper() + $w0.Substring(1)) 'its tooltip' }
                $r = Invoke-WsPost $w $sess '/api/settings/save' (New-SxBody @{ resolveFinish = 'clips' }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
                Test-WsSame (Get-Content -LiteralPath $w.Settings -Raw | ConvertFrom-Json).resolveFinish 'clips' 'written'; Test-WsSame (Get-ClipFinishGlobal) 'clips' 'read back'
                $r = Invoke-WsPost $w $sess '/api/settings/save' (New-SxBody @{ resolveFinish = 'some' }); Test-WsSame $r.Status 400 'a word not offered'
                $r = Invoke-WsPost $w $sess '/api/settings/save' (New-SxBody @{}); Test-WsSame $r.Status 200 'a save without it'; Test-WsSame (Get-ClipFinishGlobal) 'clips' 'kept'
                if ((Get-Content -LiteralPath $w.Log -Raw) -notmatch "resolveFinish '?\w*'? -> 'clips'") { throw 'the change is not in the log' }
            } finally { [IO.File]::WriteAllText($w.Settings, $was) }
        }
        Check 'every action is a guarded POST: refused without the form token and without Origin (403), and none answers a GET; nothing is changed' {
            $before = Get-SxBytes $w.Settings
            foreach ($a in 'save', 'detect', 'ask-look', 'clips-more', 'preview', 'seats-save', 'seats-rule-add', 'seats-rule-remove', 'ai-save', 'logins-change', 'logins-add', 'ai-test', 'logins-check', 'key-save', 'key-remove') {
                $p = "/api/settings/$a"
                $r = Invoke-WsPost $w $sess $p (New-SxBody @{}) -Drop @('X-Clip-Form'); Test-WsSame $r.Status 403 "$a without the form token"
                $r = Invoke-WsPost $w $sess $p (New-SxBody @{}) -Drop @('Origin'); Test-WsSame $r.Status 403 "$a without Origin"
                $r = Invoke-WsRaw $w.Port $p @{ 'X-Clip-Token' = $w.Token }; Test-WsSame $r.Status 404 "$a as a GET"
            }
            Test-WsSame (Get-SxBytes $w.Settings) $before 'the file'; if (Test-Path -LiteralPath $sxSeatsFile) { throw 'the seats file was written' }
        }
        Check 'Don''t ask me when opening writes askSkin through Save-SkinChoice (and back); a value that is not on or off is refused' {
            $r = Invoke-WsPost $w $sess '/api/settings/ask-look' '{"ask":false}'; Test-WsSame $r.Status 200 'status'; Test-WsSame (Get-SkinAsk) $false 'askSkin'
            Test-WsSame ((Get-Content -LiteralPath $w.Settings -Raw | ConvertFrom-Json).ratio) '1:1' 'the other keys kept'
            $r = Invoke-WsPost $w $sess '/api/settings/ask-look' '{"ask":true}'; Test-WsSame (Get-SkinAsk) $true 'askSkin back'
            $r = Invoke-WsPost $w $sess '/api/settings/ask-look' '{"ask":"no"}'; Test-WsSame $r.Status 400 'a word'
        }
        Check 'the Clips view''s More fold is kept by the server (settings.json clipsMore), as the menu''s fold is: nothing saved is folded; open and folded are written, read back by GET /api/settings and logged; every other key is kept; a word that is neither is refused' {
            $was = [IO.File]::ReadAllText($w.Settings)
            try {
                Test-WsSame (Get-SxJson $w '/api/settings').ClipsMore 'folded' 'nothing saved yet'
                $r = Invoke-WsPost $w $sess '/api/settings/clips-more' '{"state":"open"}'; Test-WsSame $r.Status 200 'status'
                $j = Get-Content -LiteralPath $w.Settings -Raw | ConvertFrom-Json; Test-WsSame $j.clipsMore 'open' 'written'; Test-WsSame $j.ratio '1:1' 'the other keys kept'
                Test-WsSame (Get-SxJson $w '/api/settings').ClipsMore 'open' 'read back'
                $r = Invoke-WsPost $w $sess '/api/settings/clips-more' '{"state":"folded"}'; Test-WsSame $r.Status 200 'folded'; Test-WsSame (Get-SxJson $w '/api/settings').ClipsMore 'folded' 'read back folded'
                foreach ($bad in '{"state":"wide"}', '{"state":"OPEN"}', '{"state":true}', '{}') { $r = Invoke-WsPost $w $sess '/api/settings/clips-more' $bad; Test-WsSame $r.Status 400 "refused: $bad" }
                Test-WsSame (Get-Content -LiteralPath $w.Settings -Raw | ConvertFrom-Json).clipsMore 'folded' 'a refused word changes nothing'
                if ((Get-Content -LiteralPath $w.Log -Raw) -notmatch "the Clips view's More fold: folded -> open \(settings\.json 'clipsMore'\)") { throw 'the change is not in the log' }
            } finally { [IO.File]::WriteAllText($w.Settings, $was) }
        }
        Check 'Detect from Streamlabs answers what it found or why not, and saves nothing (on a computer that cannot read Streamlabs it is 501, and the page hides it)' {
            $before = Get-SxBytes $w.Settings
            $r = Invoke-WsPost $w $sess '/api/settings/detect' '{}'
            if ([IO.Path]::DirectorySeparatorChar -eq '\') { Test-WsSame $r.Status 200 'status'; $d = ($r.Text | ConvertFrom-Json).data; if ($d.Found) { if ($d.Said -notmatch '^Found it: \d+ x \d+ at \d+, \d+\.$') { throw $d.Said } } else { Test-WsSame $d.Said 'Could not find a camera. Is Streamlabs open with your camera visible?' 'not found' }; [void]$wsNotes.Add("Detect from Streamlabs on this PC: $($d.Said)") }
            else { Test-WsSame $r.Status 501 'status' }
            Test-WsSame (Get-SxBytes $w.Settings) $before 'the file'
        }
        Check 'the preview job: Convert-Clip.ps1 -PreviewDir on the tiny clip, running then done with preview.json as its result; a second start while it runs is 409; its stills are served by name only' {
            $r = Invoke-WsPost $w $sess '/api/settings/preview' (New-SxBody @{ ratio = '9:16'; captions = $false; hook = $false }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId
            $v = Get-SxJson $w "/api/jobs/status?id=$id"; Test-WsSame $v.State 'running' 'at first'; Test-WsSame $v.Kind 'settings.preview' 'kind'
            $r2 = Invoke-WsPost $w $sess '/api/settings/preview' (New-SxBody @{}); Test-WsSame $r2.Status 409 'a second start while it runs'
            $v = Wait-SxJob $w $id
            if (-not $sxPvWorks) { Test-WsSame $v.State 'failed' 'the end, where Convert-Clip cannot run'; Test-WsSame $v.Result $null 'no answer passes for one'; $x = Invoke-WsRaw $w.Port '/api/settings/preview-image?name=fill' @{ 'X-Clip-Token' = $w.Token }; Test-WsSame $x.Status 404 'no still'; return }
            Test-WsSame $v.State 'done' "the end (exit $($v.ExitCode))"
            Test-WsSame $v.Result.clip (Split-Path $sxClip -Leaf) 'the clip'; Test-WsSame $v.Result.ratio '9:16' 'the shape'
            foreach ($n in 'source', 'fill', 'fit') { if (@($v.Result.images) -notcontains $n) { throw "no $n still: $(@($v.Result.images) -join ',')" } }
            $img = Invoke-WsRaw $w.Port '/api/settings/preview-image?name=fill' @{ 'X-Clip-Token' = $w.Token }; Test-WsSame $img.Status 200 'the fill still'; Test-WsSame ($img.Headers['content-type'] -join '') 'image/png' 'its type'
            if ($img.Body[1] -ne 0x50 -or $img.Body[2] -ne 0x4E) { throw 'not a PNG' }
            foreach ($n in @(@('hook', 'gameplay', 'story', 'captioned') | Where-Object { @($v.Result.images) -notcontains $_ }) + @('..%2Fsettings', 'preview', 'settings', 'Fill')) { $x = Invoke-WsRaw $w.Port "/api/settings/preview-image?name=$n" @{ 'X-Clip-Token' = $w.Token }; Test-WsSame $x.Status 404 $n }
            $x = Invoke-WsRaw $w.Port '/api/settings/preview-image?name=fill'; Test-WsSame $x.Status 403 'no token'
            [void]$wsNotes.Add("preview job on the tiny clip: $($v.Seconds) s, stills $(@($v.Result.images) -join ', ')")
        }
        Check 'the preview job: another frame (at) is drawn from that second; a bad second is refused; cancel ends a running one (cancelled)' {
            $r = Invoke-WsPost $w $sess '/api/settings/preview' ((@{ settings = (New-SxBody @{} | ConvertFrom-Json).settings; at = 2.5 }) | ConvertTo-Json -Depth 5 -Compress); $id = ($r.Text | ConvertFrom-Json).data.JobId
            $v = Wait-SxJob $w $id; if ($sxPvWorks) { Test-WsSame $v.State 'done' 'done'; Test-WsSame $v.Result.at 2.5 'the second' } else { Test-WsSame $v.State 'failed' 'failed' }
            foreach ($a in '-1', '"2"', 'true', '99999') { $r = Invoke-WsPost $w $sess '/api/settings/preview' ('{"settings":' + ((New-SxBody @{} | ConvertFrom-Json).settings | ConvertTo-Json -Depth 5 -Compress) + ',"at":' + $a + '}'); Test-WsSame $r.Status 400 "at $a" }
            $r = Invoke-WsPost $w $sess '/api/settings/preview' (New-SxBody @{}); $id = ($r.Text | ConvertFrom-Json).data.JobId
            $c = Invoke-WsPost $w $sess '/api/jobs/cancel' (@{ id = $id } | ConvertTo-Json -Compress); Test-WsSame $c.Status 200 'cancel'
            Test-WsSame (Get-SxJson $w "/api/jobs/status?id=$id").State 'cancelled' 'after cancel'
        }

        # ---------- Who does what ----------
        Check 'GET /api/settings/seats equals the engine for every seat (Get-CrewSeat, Get-CrewSeatWorker for each way it can be set, Get-CrewBriefUse), the limits and the house rules' {
            $d = Get-SxJson $w '/api/settings/seats'
            Test-WsSame (@($d.Seats | ForEach-Object { $_.Id }) -join ',') ($script:CrewOrder -join ',') 'the seats in order'
            foreach ($x in $d.Seats) {
                $s = Get-CrewSeat $x.Id
                Test-WsSame $x.Name $s.name "$($x.Id) name"; Test-WsSame $x.Who $s.who "$($x.Id) who"; Test-WsSame $x.Stays ([bool]$s.stays) "$($x.Id) stays"; Test-WsSame $x.CanWait ([bool]$s.canWait) "$($x.Id) canWait"
                Test-WsSame $x.Brief $s.brief "$($x.Id) brief"; Test-WsSame $x.BriefApp $s.briefApp "$($x.Id) app brief"; Test-WsSame $x.BriefUse (Get-CrewBriefUse $x.Id $s) "$($x.Id) brief use"; Test-WsSame (@($x.Holds) -join '|') (@($s.holds) -join '|') "$($x.Id) holds"
                Test-WsSame (@($x.May | ForEach-Object { $_.Value }) -join ',') (@($s.may) -join ',') "$($x.Id) may"
                Test-WsSame $x.Stage $(if ($s.stage) { Get-StageTitle $s.stage } else { 'Keeps track' }) "$($x.Id) stage"
                foreach ($who in $(if (@($s.may).Count) { @($s.may) } else { @('') })) { foreach ($st in 0, 1) {
                    $t = $s.PSObject.Copy(); if ($who) { $t.who = $who }; if (@($s.may).Count) { $t.stays = [bool]$st }; $wk = Get-CrewSeatWorker $x.Id $t; $got = $x.Ways."$who|$st"
                    Test-WsSame $got.By $wk.By "$($x.Id) $who|$st By"; Test-WsSame $got.Sends $wk.Sends "$($x.Id) $who|$st Sends"; Test-WsSame $got.NotBuilt $wk.NotBuilt "$($x.Id) $who|$st NotBuilt" } }
            }
            $l = Get-CrewLimits; Test-WsSame "$($d.Limits.clips),$($d.Limits.sendBacks),$($d.Limits.calls)" "$($l.clips),$($l.sendBacks),$($l.calls)" 'limits'
            Test-WsSame $d.HouseRules @(Get-HouseRules).Count 'house rules'
        }
        Check 'seats-save writes who, the two switches, a plan and the limits to the seats file (read back through Get-CrewSeat), a seat that is yours always waits, and the log says what changed' {
            $body = @{ seats = @{ story = @{ who = 'rules'; stays = $false; wait = $true }; editor = @{ who = 'you'; stays = $false; wait = $false }; designer = @{ who = 'ai'; stays = $true; wait = $false } }; briefs = @{ gate = 'Check every clip twice.' }; limits = @{ clips = 7; sendBacks = 1; calls = 50 } }
            $r = Invoke-WsPost $w $sess '/api/settings/seats-save' ($body | ConvertTo-Json -Depth 5 -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $s = Get-CrewSeat 'story'; Test-WsSame $s.who 'rules' 'story who'; Test-WsSame $s.whoSet $true 'story set by you'; Test-WsSame $s.wait $true 'story waits'
            $s = Get-CrewSeat 'editor'; Test-WsSame $s.who 'you' 'editor who'; Test-WsSame (Test-CrewWaitAt 'editor') $true 'a seat that is yours waits'
            $s = Get-CrewSeat 'designer'; Test-WsSame $s.who 'ai' 'designer who'; Test-WsSame $s.stays $true 'designer stays'
            $s = Get-CrewSeat 'gate'; Test-WsSame $s.brief 'Check every clip twice.' 'the plan'; Test-WsSame $s.briefIs 'yours' 'whose'
            $l = Get-CrewLimits; Test-WsSame "$($l.clips),$($l.sendBacks),$($l.calls)" '7,1,50' 'limits'
            $ch = ($r.Text | ConvertFrom-Json).data.Changed -join '; '; foreach ($w2 in 'Story writer waits for you', 'Editor: You', 'Designer: The AI', 'Designer stays on this PC', 'Check''s plan is yours now', 'the limits') { if ($ch -notmatch [regex]::Escape($w2)) { throw "Changed: $ch" } }
            if ((Get-Content -LiteralPath $w.Log -Raw) -notmatch 'settings\.seats-save : seats saved by you \(seats\.json\): .*the limits') { throw 'not in the log' }
            $r = Invoke-WsPost $w $sess '/api/settings/seats-save' ((@{ briefs = @{ gate = (Get-CrewSeat 'gate').briefApp } }) | ConvertTo-Json -Depth 5 -Compress); Test-WsSame (Get-CrewSeat 'gate').briefIs 'app' 'the app''s plan put back'
        }
        Check 'seats-save refuses a seat that does not exist, a worker a seat cannot have, a switch that is not on or off, limits out of range, a plan too long (400); the file is unchanged' {
            $before = Get-SxBytes $sxSeatsFile
            foreach ($b in @(@{ seats = @{ nobody = @{ who = 'ai' } } }, @{ seats = @{ poster = @{ who = 'rules' } } }, @{ seats = @{ story = @{ who = 'AI' } } }, @{ seats = @{ story = @{ stays = 'yes' } } }, @{ limits = @{ clips = 31; sendBacks = 1; calls = 5 } }, @{ limits = @{ clips = 3; sendBacks = 6; calls = 5 } }, @{ briefs = @{ story = ('x' * 12001) } }, @{ briefs = @{ nobody = 'x' } })) {
                $r = Invoke-WsPost $w $sess '/api/settings/seats-save' ($b | ConvertTo-Json -Depth 5 -Compress); if ($r.Status -ne 400) { throw "$(($b | ConvertTo-Json -Compress -Depth 5).Substring(0, 60)) answered $($r.Status)" }
            }
            Test-WsSame (Get-SxBytes $sxSeatsFile) $before 'the seats file'
        }
        Check 'a seat''s own rule: added (Add-CrewSeatRule), the same again 409, deleted (Remove-CrewSeatRule), deleted again 404; the app (ops) takes no rules; both are logged' {
            $r = Invoke-WsPost $w $sess '/api/settings/seats-rule-add' '{"seat":"editor","rule":"Never cut mid-word."}'; Test-WsSame $r.Status 200 'add'
            if (@((Get-CrewSeat 'editor').rules) -notcontains 'Never cut mid-word.') { throw 'not added' }
            $r = Invoke-WsPost $w $sess '/api/settings/seats-rule-add' '{"seat":"editor","rule":"never cut mid-word."}'; Test-WsSame $r.Status 409 'the same rule'
            $r = Invoke-WsPost $w $sess '/api/settings/seats-rule-add' '{"seat":"ops","rule":"x"}'; Test-WsSame $r.Status 400 'ops'
            $r = Invoke-WsPost $w $sess '/api/settings/seats-rule-add' ('{"seat":"editor","rule":"' + ('x' * 301) + '"}'); Test-WsSame $r.Status 400 'too long'
            $r = Invoke-WsPost $w $sess '/api/settings/seats-rule-remove' '{"seat":"editor","rule":"Never cut mid-word."}'; Test-WsSame $r.Status 200 'remove'
            if (@((Get-CrewSeat 'editor').rules).Count) { throw 'not removed' }
            $r = Invoke-WsPost $w $sess '/api/settings/seats-rule-remove' '{"seat":"editor","rule":"Never cut mid-word."}'; Test-WsSame $r.Status 404 'again'
            $log = Get-Content -LiteralPath $w.Log -Raw; if ($log -notmatch 'a rule for the Editor added by you: Never cut mid-word\.' -or $log -notmatch 'a rule of the Editor deleted by you: Never cut mid-word\.') { throw 'the log' }
        }

        Check 'Save key and Remove key (POST /api/settings/key-save, key-remove) keep the key where this machine keeps keys (here the stand-in keychain): never sent back, never in the log; a bad name or paste is 400, removing none is 404' {
            $d = Get-SxJson $w '/api/settings/ai'; Test-WsSame $d.KeyStore.Can $true 'KeyStore.Can'; Test-WsSame $d.KeySaved.CLIPSTUDIO_PILOT_KEY $false 'none at first'
            $r = Invoke-WsPost $w $sess '/api/settings/key-save' (@{ name = 'CLIPSTUDIO_PILOT_KEY'; key = $sxFakeKey } | ConvertTo-Json -Compress); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame (($r.Text | ConvertFrom-Json).data.Said) 'Key saved. Press Test this AI to check it.' 'the words'
            if ($r.Text.Contains($sxFakeKey)) { throw 'the key came back' }
            $d = Get-SxJson $w '/api/settings/ai'; Test-WsSame $d.KeySaved.CLIPSTUDIO_PILOT_KEY $true 'saved'; Test-WsSame $d.KeySaved.ANTHROPIC_API_KEY $false 'another is not'
            if ((Get-SxJson $w '/api/settings/ai' | ConvertTo-Json -Depth 6).Contains($sxFakeKey) -or (Get-SxJson $w '/api/settings' | ConvertTo-Json -Depth 6).Contains($sxFakeKey)) { throw 'the key went to the page' }
            Test-WsSame ((Get-Content -LiteralPath $sxKcState -Raw | ConvertFrom-Json).'ClipStudio|CLIPSTUDIO_PILOT_KEY'.sha256) (Get-SxSha $sxFakeKey) 'the keychain got it'
            $bad = @(@{ name = 'PATH'; key = $sxFakeKey }, @{ name = 'CLIPSTUDIO_PILOT_KEY'; key = 'short' }, @{ name = 'CLIPSTUDIO_PILOT_KEY'; key = 'with spaces in it ok' }, @{ name = 'CLIPSTUDIO_PILOT_KEY'; key = 12345678 }, @{ name = 'CLIPSTUDIO_PILOT_KEY' }, @{ key = $sxFakeKey })
            foreach ($b in $bad) { $r = Invoke-WsPost $w $sess '/api/settings/key-save' ($b | ConvertTo-Json -Compress); Test-WsSame $r.Status 400 "refused: $(@($b.Keys) -join ',')" }
            $r = Invoke-WsPost $w $sess '/api/settings/key-remove' '{"name":"CLIPSTUDIO_PILOT_KEY"}'; Test-WsSame $r.Status 200 'removed'; Test-WsSame (Get-SxJson $w '/api/settings/ai').KeySaved.CLIPSTUDIO_PILOT_KEY $false 'gone'
            $r = Invoke-WsPost $w $sess '/api/settings/key-remove' '{"name":"CLIPSTUDIO_PILOT_KEY"}'; Test-WsSame $r.Status 404 'none to remove'; Test-WsSame $r.Text 'No key was saved.' 'its words'
            $r = Invoke-WsPost $w $sess '/api/settings/key-remove' '{"name":"HOME"}'; Test-WsSame $r.Status 400 'a name it does not keep'
            $log = Get-Content -LiteralPath $w.Log -Raw
            if ($log.Contains($sxFakeKey)) { throw 'the key is in the app''s log' }
            if ($log -notmatch 'settings\.key-save : a key saved for CLIPSTUDIO_PILOT_KEY \(the login keychain \(test stand-in\)\)' -or $log -notmatch 'settings\.key-remove : the key for CLIPSTUDIO_PILOT_KEY removed') { throw "the log: $log" }
            if ([IO.File]::ReadAllText($sxKcLog).Contains($sxFakeKey)) { throw 'the key was on a command line' }
        }

        # ---------- Your AI ----------
        Check 'GET /api/settings/ai equals the engine: the pilot and co-pilot as saved (nothing chosen: the Claude login), no key itself, the logins (Get-ClaudeLoginStates) and the sign-ins found (Find-ClaudeSignInFolders)' {
            $d = Get-SxJson $w '/api/settings/ai'
            Test-WsSame $d.Pilot.Kind 'claude-login' 'pilot'; Test-WsSame $d.Copilot.Kind 'none' 'co-pilot'; Test-WsSame $d.Role 'backup' 'role'
            $st = @(Get-ClaudeLoginStates); Test-WsSame (@($d.Logins | ForEach-Object { "$($_.Name)/$($_.State)/$($_.Said)/$($_.Where)" }) -join '|') (@($st | ForEach-Object { "$($_.Name)/$($_.State)/$($_.Said)/$($_.Where)" }) -join '|') 'logins'
            Test-WsSame (@($d.Found | ForEach-Object { $_.Folder }) -join '|') (Join-Path $env:CLIP_LOGINS_HOME '.claude-team') 'found'
            foreach ($k in 'ANTHROPIC_API_KEY', 'CLIPSTUDIO_PILOT_KEY', 'CLIPSTUDIO_COPILOT_KEY') { if ($d.KeySaved.$k -isnot [bool]) { throw "KeySaved.$k is not a yes or no" } }
            if ((Get-SxJson $w '/api/settings/ai' | ConvertTo-Json -Depth 6) -match 'sk-ant') { throw 'a key went to the page' }
        }
        Check 'ai-save writes settings.json "ai" (Get-AiSeats reads it back) and keeps every other key; another AI with no model, the same AI twice, a kind not offered, an address that is not http are refused' {
            $r = Invoke-WsPost $w $sess '/api/settings/ai-save' '{"pilot":{"kind":"claude-login","base":"","model":""},"copilot":{"kind":"other","base":"http://localhost:11434/v1/","model":"llava"},"role":"check"}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $a = Get-AiSeats; Test-WsSame $a.pilot.kind 'claude-login' 'pilot'; Test-WsSame $a.copilot.base 'http://localhost:11434/v1' 'co-pilot address'; Test-WsSame $a.role 'check' 'role'
            Test-WsSame ((Get-Content -LiteralPath $w.Settings -Raw | ConvertFrom-Json).ratio) '1:1' 'the other keys kept'
            Test-WsSame (($r.Text | ConvertFrom-Json).data.Said) 'Saved. Main AI: Claude (your login). Second AI: llava, which checks the main AI''s work.' 'the line'
            $before = Get-SxBytes $w.Settings
            foreach ($b in '{"pilot":{"kind":"other","base":"http://localhost:1/v1","model":""},"copilot":{"kind":"none","base":"","model":""},"role":"backup"}', '{"pilot":{"kind":"anthropic","base":"","model":""},"copilot":{"kind":"anthropic","base":"","model":""},"role":"backup"}',
                '{"pilot":{"kind":"none","base":"","model":""},"copilot":{"kind":"none","base":"","model":""},"role":"backup"}', '{"pilot":{"kind":"other","base":"ftp://x","model":"m"},"copilot":{"kind":"none","base":"","model":""},"role":"backup"}', '{"pilot":{"kind":"claude-login","base":"","model":""},"copilot":{"kind":"none","base":"","model":""},"role":"both"}') {
                $r = Invoke-WsPost $w $sess '/api/settings/ai-save' $b; Test-WsSame $r.Status 400 $b.Substring(0, 50)
            }
            Test-WsSame (Get-SxBytes $w.Settings) $before 'the file'
        }
        Check 'the Claude logins: a sign-in found is added, renamed, moved, switched off and taken off the list (Save-ClaudeLogins, read back with Get-ClaudeLogins); a folder that is not there is 404; the same twice 409' {
            $f = Join-Path $env:CLIP_LOGINS_HOME '.claude-team'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-add' (@{ folder = $f } | ConvertTo-Json -Compress); Test-WsSame $r.Status 200 'add'
            $l = @(Get-ClaudeLogins); Test-WsSame $l.Count 2 'two'; Test-WsSame $l[1].name 'Login TEAM' 'its name'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-add' (@{ folder = $f } | ConvertTo-Json -Compress); Test-WsSame $r.Status 409 'twice'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-add' (@{ folder = (Join-Path $wsTmp 'nowhere') } | ConvertTo-Json -Compress); Test-WsSame $r.Status 404 'not there'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-add' '{"folder":"relative\\path"}'; Test-WsSame $r.Status 404 'a relative path'
            $key = $l[1].key
            $r = Invoke-WsPost $w $sess '/api/settings/logins-change' (@{ key = $key; op = 'name'; name = 'Team A' } | ConvertTo-Json -Compress); Test-WsSame (@(Get-ClaudeLogins))[1].name 'Team A' 'renamed'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-change' (@{ key = $key; op = 'move'; by = -1 } | ConvertTo-Json -Compress); Test-WsSame (@(Get-ClaudeLogins))[0].name 'Team A' 'moved first'
            Test-WsSame (($r.Text | ConvertFrom-Json).data.Said) 'Team A is now asked first.' 'said'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-change' (@{ key = $key; op = 'move'; by = -1 } | ConvertTo-Json -Compress); Test-WsSame $r.Status 400 'cannot move past the top'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-change' (@{ key = $key; op = 'on'; on = $false } | ConvertTo-Json -Compress); Test-WsSame (@(Get-ClaudeLogins))[0].on $false 'off'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-change' (@{ key = $key; op = 'fly' } | ConvertTo-Json -Compress); Test-WsSame $r.Status 400 'an op not offered'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-change' (@{ key = 'nobody'; op = 'remove' } | ConvertTo-Json -Compress); Test-WsSame $r.Status 404 'not on the list'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-change' (@{ key = $key; op = 'remove' } | ConvertTo-Json -Compress); Test-WsSame @(Get-ClaudeLogins).Count 1 'removed'
            if (-not (Test-Path -LiteralPath (Join-Path $f '.credentials.json'))) { throw 'the sign-in itself was touched' }
            if ((Get-Content -LiteralPath $w.Log -Raw) -notmatch 'settings\.logins-change : Claude logins: Team A is off the list') { throw 'the log' }
        }
        Check 'Test this AI and Check sign-in run as jobs on the app''s dry stand-in (no AI is asked): they end with the engine''s own words; a Claude key or an outside address is not asked under test' {
            $r = Invoke-WsPost $w $sess '/api/settings/ai-test' '{"which":"P","seat":{"kind":"claude-login","base":"","model":""}}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $v = Wait-SxJob $w (($r.Text | ConvertFrom-Json).data.JobId) 120; Test-WsSame $v.State 'done' 'the test'; Test-WsSame $v.Result.Ok $false 'no answer'
            if ($v.Result.Said -notmatch '^No answer: ') { throw "said: $($v.Result.Said)" }
            foreach ($b in '{"which":"P","seat":{"kind":"anthropic","base":"","model":""}}', '{"which":"C","seat":{"kind":"other","base":"https://api.openai.com/v1","model":"gpt"}}') { $r = Invoke-WsPost $w $sess '/api/settings/ai-test' $b; Test-WsSame $r.Status 403 'not asked under test' }
            $r = Invoke-WsPost $w $sess '/api/settings/ai-test' '{"which":"X","seat":{"kind":"claude-login","base":"","model":""}}'; Test-WsSame $r.Status 400 'which'
            $r = Invoke-WsPost $w $sess '/api/settings/logins-check' '{"key":"(usual)"}'; $v = Wait-SxJob $w (($r.Text | ConvertFrom-Json).data.JobId) 60
            Test-WsSame $v.State 'done' 'the check'; Test-WsSame $v.Result.Said 'The Claude tool was not found on this PC.' 'its words'
            if ((Get-Content -LiteralPath $w.Log -Raw) -notmatch 'Check sign-in for Your Claude login: not signed in') { throw 'not logged' }
            $r = Invoke-WsPost $w $sess '/api/settings/logins-check' '{"key":"nobody"}'; Test-WsSame $r.Status 404 'not on the list'
        }
    } finally { Stop-WsServer $w; Set-SxKeyTestMode $false }

    $wk = $null
    try {
        $wk = Start-WsServer $sxRecs $sxStartJson; $sk = Get-WsSession $wk; $script:SettingsFile = $wk.Settings      # no key test mode: the real store (on Windows the user environment)
        Check 'a test server (-TestHooks) without the key store''s test mode never writes the real store: Save key and Remove key are 403 (or 501 where there is no store), and say why' {
            $want = $(if ((Get-SmKeyStore).Kind -eq 'none') { 501 } else { 403 })
            $r = Invoke-WsPost $wk $sk '/api/settings/key-save' (@{ name = 'CLIPSTUDIO_COPILOT_KEY'; key = $sxFakeKey } | ConvertTo-Json -Compress); Test-WsSame $r.Status $want 'save'
            if ($want -eq 403) { Test-WsSame $r.Text 'Not saved: test mode never writes the real key store.' 'its words' }
            $r = Invoke-WsPost $wk $sk '/api/settings/key-remove' '{"name":"CLIPSTUDIO_COPILOT_KEY"}'; Test-WsSame $r.Status $want 'remove'
            if ((Get-Content -LiteralPath $wk.Log -Raw).Contains($sxFakeKey)) { throw 'the key is in the log' }
        }
    } finally { Stop-WsServer $wk }

    # ---------- the page itself, in headless Edge ----------
    if (-not $sxEdge) { Skip 'the Settings page in headless Edge: Microsoft Edge is not on this PC' }
    else {
        Remove-Item -LiteralPath $sxSeatsFile -ErrorAction SilentlyContinue
        $wq = $null; $edge = $null
        try {
            Set-SxKeyTestMode $true; try { $wq = Start-WsServer $sxRecs $sxStartJson } finally { Set-SxKeyTestMode $false }; $script:SettingsFile = $wq.Settings      # keys on the stand-in: the page never asks the real store
            $edge = Start-SxEdge ($wq.Url + '&page=settings&menu=folded')
            Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { var s = window.ClipSettingsPage && window.ClipSettingsPage.state; if ((document.documentElement.getAttribute(''data-ready'') === ''1'' && s && s.st && s.pv && !s.pv.running && s.pv.tried) || n++ > 600) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
            $v = 'function (id) { return document.getElementById(id); }'
            Check 'the page loads: six views behind one tab strip, Clips shown with the Preview beside it, every control showing the saved value, and the first preview drawn from the tiny clip' {
                $o = Invoke-SxJs '(function () { var g = function (id) { return document.getElementById(id); }; var on = function (id) { var b = g(id).querySelector(''[aria-checked="true"]''); return b ? b.textContent : ""; }; var sw = function (id) { return g(id).querySelector(''[role=switch]'').getAttribute(''aria-checked''); };
                    return { tabs: Array.prototype.map.call(document.querySelectorAll(''#sx-tabs [role=tab]''), function (b) { return b.textContent; }).join(''|''), sel: document.querySelector(''#sx-tabs [aria-selected="true"]'').textContent, clips: !g(''sx-view-clips'').hidden, words: !g(''sx-view-words'').hidden, pv: !g(''sx-preview'').hidden,
                      ratio: on(''sx-ratio''), fit: on(''sx-fit''), rxtop: on(''sx-rxtop''), low: on(''sx-low''), waits: on(''sx-waits''), style: on(''sx-style''), hook: sw(''sx-l-hook''), fill: sw(''sx-l-fill''), camx: g(''sx-camx'').value, focus: g(''sx-focus'').value, hooktext: g(''sx-hooktext'').value, count: g(''sx-count'').querySelector(''input'').value,
                      pvwhich: on(''sx-pv-which''), pvstatus: g(''sx-pv-status'').textContent, from: g(''sx-pv-from'').textContent, detect: !g(''sx-detect'').closest(''.sx-detect'').hidden, look: ''dials: '' + [''sx-list-look'', ''sx-list-fonts'', ''sx-list-accent''].map(function (id) { var d = g(id); var o = d && d.querySelector(''[aria-checked="true"] .text''); return o ? o.textContent.replace(/^Font set /, '''') : ''none''; }).join(''|''), main: Array.prototype.filter.call(document.querySelectorAll(''#page-settings .ui-main''), function (b) { return b.offsetParent; }).length }; })()'
                Test-WsSame $o.tabs 'Clips|Words|Finding|Look|Who does what|Your AI' 'the tabs'; Test-WsSame $o.sel 'Clips' 'on view'; Test-WsSame $o.clips $true 'Clips shown'; Test-WsSame $o.words $false 'Words hidden'; Test-WsSame $o.pv $true 'the Preview'
                Test-WsSame $o.ratio '9:16' 'shape'; Test-WsSame $o.fit '4:3' 'whole picture'; Test-WsSame $o.rxtop 'Right person' 'who is on top'; Test-WsSame $o.low 'Under your chin' 'words'; Test-WsSame $o.waits 'After Story' 'waits'; Test-WsSame $o.style 'Pop' 'caption style'
                Test-WsSame $o.hook 'true' 'Opening cut'; Test-WsSame $o.fill 'false' 'Full screen'; Test-WsSame $o.camx '0' 'cam'; Test-WsSame $o.focus 'police chases' 'focus'; Test-WsSame $o.hooktext 'Big line' 'headline'; Test-WsSame $o.count '8' 'clips per recording'
                if ($sxPvWorks) { $pw = Invoke-SxJs '(function () { var p = window.ClipSettingsPage.state.pv, imgs = p.info ? [].concat(p.info.images) : []; var first = ["hook", "gameplay", "story", "fill", "fit", "source"].filter(function (k) { return imgs.indexOf(k) >= 0; })[0]; return { which: p.which, first: first, shown: !document.getElementById("sx-pv-img").hidden, status: document.getElementById("sx-pv-status").textContent }; })()'; Test-WsSame $pw.which $pw.first 'the preview opens on the first layout that IS made with these settings'; Test-WsSame $pw.shown $true 'a picture, not the not-made line'; Test-WsSame $pw.status '' 'no not-made line' }
                if ($sxPvWorks) { if ($o.from -notmatch [regex]::Escape("From $(Split-Path $sxClip -Leaf) at 0:0")) { throw "from: $($o.from)" } }
                else { Test-WsSame $o.pvstatus 'The preview could not be made. See Activity on Recordings.' 'where Convert-Clip cannot run'; Test-WsSame $o.from '' 'no clip line' }
                Test-WsSame $o.detect ([IO.Path]::DirectorySeparatorChar -eq '\') 'Detect shown only where it works'; Test-WsSame $o.look 'dials: Control room|Control room type|The look''s own' 'the three lists show the saved look, type and accent'; Test-WsSame $o.main 1 'one main button'
            }
            Check 'AMBER 8:31 pm: the format has ONE name, Opening cut: the layout switch and the preview choice say it, no text or tooltip of the Settings page and no line of its script says the old name, and what the page keeps and posts is still the key (layoutHook, hook)' {
                $old = 'Hook' + ' cut'      # the old name, built here so this file does not pin it as a word of its own
                $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\settings\page.js')); if ($js.Contains($old)) { throw "page.js still holds '$old'" }
                $o = Invoke-SxJs '(function () { var p = document.getElementById(''page-settings''); var tips = Array.prototype.map.call(p.querySelectorAll(''[title]''), function (e) { return e.getAttribute(''title''); }).join('' | '');
                    var pv = document.querySelector(''#sx-pv-which [data-value="hook"]''), st = window.ClipSettingsPage.state.st;
                    return { sw: document.querySelector(''#sx-l-hook .text'').textContent, pv: pv ? pv.textContent : ''none'', text: p.textContent, tips: tips, key: typeof st.layoutHook, which: window.ClipSettingsPage.state.pv.which }; })()'
                Test-WsSame $o.sw 'Opening cut' 'the layout switch'; Test-WsSame $o.pv 'Opening cut' 'the preview choice'
                if (([string]$o.text).Contains($old)) { throw "the page still shows '$old'" }; if (([string]$o.tips).Contains($old)) { throw "a tooltip still says '$old'" }
                Test-WsSame $o.key 'boolean' 'the choice is still kept as layoutHook'; if (@('hook', 'gameplay', 'story', 'fill', 'fit', 'source') -cnotcontains [string]$o.which) { throw "the preview's own key is '$($o.which)'" }
            }
            Check 'the Preview: Whole picture shows its still, served from the job''s answer; Another frame draws again 6 s on' {
                if (-not $sxPvWorks) { Invoke-SxJs 'document.querySelector(''#sx-pv-which [data-value="fit"]'').click(); 1' | Out-Null; Test-WsSame (Invoke-SxJs 'document.getElementById(''sx-pv-img'').hidden') $true 'no still where Convert-Clip cannot run'; return }
                Invoke-SxJs 'document.querySelector(''#sx-pv-which [data-value="fit"]'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
                $o = Invoke-SxJs '({ src: document.getElementById(''sx-pv-img'').getAttribute(''src''), shown: !document.getElementById(''sx-pv-img'').hidden, w: document.getElementById(''sx-pv-img'').naturalWidth, at: window.ClipSettingsPage.state.pv.at })'
                if ($o.src -notmatch '^/api/settings/preview-image\?name=fit&v=\d+$') { throw "src: $($o.src)" }; Test-WsSame $o.shown $true 'shown'; if ($o.w -lt 100) { throw "the still is $($o.w) wide" }
                $at0 = [double]$o.at
                Invoke-SxJs 'document.getElementById(''sx-pv-next'').click(); 1' | Out-Null
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { var p = window.ClipSettingsPage.state.pv; if ((!p.running && n > 3) || n++ > 600) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                $at1 = [double](Invoke-SxJs 'window.ClipSettingsPage.state.pv.at'); $want = ($at0 + 6) % 3      # Convert-Clip wraps a second past the clip: at mod (length - 1)
                if ([Math]::Abs($at1 - [Math]::Round($want, 1)) -gt 0.11) { throw "another frame: $at0 then $at1, wanted $want" }
            }
            Check 'keyboard: Tab goes tabs, the Shape choice, the layout switches, ... SAVE, each with a visible focus ring; Right on the tabs opens Words; Space flips a switch; Enter on SAVE saves it to the file' {
                Invoke-SxJs '(function () { var b = document.querySelector(''#sx-clips-more > button''); if (b && b.getAttribute(''aria-expanded'') !== ''true'') { b.click(); } return 1; })()' | Out-Null; Start-Sleep -Milliseconds 300
                Invoke-SxJs 'document.activeElement && document.activeElement.blur(); document.body.focus(); 1' | Out-Null
                $seen = @(); $rings = @()
                for ($i = 0; $i -lt 50; $i++) { Send-SxKey 'Tab'; $seen += (Invoke-SxJs '(function (a) { return a ? ((a.id || (a.closest(''[id]'') ? a.closest(''[id]'').id : a.tagName)) + '':'' + (a.getAttribute(''role'') || a.tagName) + '':'' + (a.textContent || a.value || '''').trim().slice(0, 18)) : ''''; })(document.activeElement)'); $rings += (Invoke-SxJs 'getComputedStyle(document.activeElement).outlineStyle') }
                $ids = @($seen | ForEach-Object { ($_ -split ':')[0] })
                # AMBER 12:53 pm: the CapCut kit (only where CapCut can be done) and House finish are stops inside More now, after the facecam fields; Quit is the bottom bar's first stop, before the help switch and SAVE
                $kitShown = [bool](Invoke-SxJs '!document.getElementById(''sx-kit'').hidden')
                $want = @('sx-tabs', 'sx-ratio', 'sx-l-hook', 'sx-fit', 'sx-l-story', 'sx-rxpic', 'sx-camx'); if ($kitShown) { $want += 'sx-kit' }; $want += @('sx-finish', 'sx-pv-which', 'sx-pv-refresh', 'sx-quit', 'sx-help', 'sx-save')
                $at = -1; foreach ($x in $want) { $k = [Array]::IndexOf($ids, $x, $at + 1); if ($k -lt 0) { throw "Tab never reached $x after position ${at}: $($seen -join ' | ')" }; $at = $k }
                for ($i = 0; $i -lt $ids.Count; $i++) { if ($rings[$i] -match '^none' -and $ids[$i] -ne 'BODY') { throw "no focus ring on $($seen[$i])" } }
                [void](Invoke-WebCdp $script:sxE 'Page.bringToFront' @{})      # the last Tab leaves the page for the browser's own bar; hand the keys back
                [void]$wsNotes.Add("Settings page Tab order: $(($seen | Select-Object -First 26) -join ' > ')")
                Invoke-SxJs 'document.querySelector(''#sx-tabs [aria-selected="true"]'').focus(); 1' | Out-Null; Send-SxKey 'Right'
                Test-WsSame (Invoke-SxJs '!document.getElementById(''sx-view-words'').hidden') $true 'Words after Right'
                Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="clips"]'').click(); document.querySelector(''#sx-l-fill [role=switch]'').focus(); 1' | Out-Null; Send-SxKey 'Space'
                Test-WsSame (Invoke-SxJs 'document.querySelector(''#sx-l-fill [role=switch]'').getAttribute(''aria-checked'')') 'true' 'Space flips Full screen'
                Invoke-SxJs 'document.getElementById(''sx-save'').focus(); 1' | Out-Null; Send-SxKey 'Enter'; Start-Sleep -Milliseconds 1500
                $j = Get-Content -LiteralPath $wq.Settings -Raw | ConvertFrom-Json; Test-WsSame $j.layoutFill $true 'saved'; Test-WsSame $j.crop $true 'crop'; Test-WsSame $j.contentKind 'reaction' 'other keys kept'
                $s = Invoke-SxJs 'document.getElementById(''sx-status'').textContent'; if ($s -notmatch '^Settings saved at .+\. They apply to the next clips made\.$') { throw "status: $s" }
                Test-WsSame (Invoke-SxJs 'document.getElementById(''sx-save'').textContent') 'Saved' 'the button says Saved'
            }
            Check 'Show what each choice means opens the longer lines (each 12 words or fewer, the full sentence in its tooltip); every shown line of the page is 12 words or fewer' {
                Invoke-SxJs '(function () { var b = document.querySelector(''#sx-clips-more > button''); if (b && b.getAttribute(''aria-expanded'') !== ''true'') { b.click(); } return 1; })()' | Out-Null; Start-Sleep -Milliseconds 300
                Invoke-SxJs 'document.querySelector(''#sx-help [role=switch]'').click(); 1' | Out-Null
                $o = Invoke-SxJs '(function () { var vis = Array.prototype.filter.call(document.querySelectorAll(''#sx-view-clips .sx-help''), function (e) { return e.offsetParent; }); var long = []; Array.prototype.forEach.call(document.querySelectorAll(''#page-settings p, #page-settings .ui-sub, #page-settings .ui-label, #page-settings .ui-status''), function (e) { var n = e.textContent.split(/\s+/).filter(function (x) { return x; }).length; if (e.offsetParent && n > 12) { long.push(e.textContent); } }); return { n: vis.length, long: long }; })()'
                if ($o.n -lt 5) { throw "only $($o.n) help lines show" }
                if (@($o.long).Count) { throw "over 12 words: $($o.long -join ' | ')" }
            }
            Check 'Who does what: the eight seats as the engine has them; choosing You for the Editor makes it wait; SAVE writes it; Delete on a rule takes two presses' {
                Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="seats"]'').click(); 1' | Out-Null
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { if (document.querySelectorAll(''#sx-seats .sx-tr[data-seat]'').length === 8 || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                $o = Invoke-SxJs '({ rows: Array.prototype.map.call(document.querySelectorAll(''#sx-seats .sx-tr[data-seat]''), function (r) { return r.dataset.seat; }).join('',''), pv: document.getElementById(''sx-preview'').hidden, title: document.getElementById(''sx-brief-title'').textContent, chip: document.getElementById(''sx-brief-chip'').textContent })'
                Test-WsSame $o.rows ($script:CrewOrder -join ',') 'the rows'; Test-WsSame $o.pv $true 'no Preview here'; Test-WsSame $o.title 'Story writer''s plan' 'the plan open'; Test-WsSame $o.chip 'The app''s plan' 'its chip'
                Invoke-SxJs 'document.querySelector(''#sx-who-editor [data-value="you"]'').click(); 1' | Out-Null
                $o = Invoke-SxJs '({ wait: document.getElementById(''sx-wait-editor'').getAttribute(''aria-checked''), dis: document.getElementById(''sx-wait-editor'').disabled })'
                Test-WsSame $o.wait 'true' 'yours waits'; Test-WsSame $o.dis $true 'and the switch follows'
                Invoke-SxJs 'document.getElementById(''sx-save'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 2000
                Test-WsSame (Get-CrewSeat 'editor').who 'you' 'saved'
                Invoke-SxJs 'document.querySelector(''#sx-seats [data-seat="editor"] .sx-pick'').click(); document.querySelector(''#sx-rule-new input, #sx-rule-new'').value = ''Keep the breath.''; document.getElementById(''sx-rule-add'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 1500
                if (@((Get-CrewSeat 'editor').rules) -notcontains 'Keep the breath.') { throw 'the rule was not added' }
                Invoke-SxJs 'document.querySelector(''#sx-rules .ui-stop'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
                if (@((Get-CrewSeat 'editor').rules) -notcontains 'Keep the breath.') { throw 'one press deleted it' }
                Invoke-SxJs 'document.querySelector(''#sx-rules .ui-stop'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 1500
                if (@((Get-CrewSeat 'editor').rules).Count) { throw 'two presses did not delete it' }
            }
            Check 'Your AI (reached with ClipStudio.showPage of ai, as the shell maps it): the pilot as saved; Save key keeps a pasted key in the key store (the stand-in keychain here) and the page empties its field, the key never comes back to the page or into the log; Remove takes two presses; Test this AI asks the dry stand-in and shows its words' {
                Invoke-SxJs 'ClipStudio.showPage(''ai''); 1' | Out-Null
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { if ((document.getElementById(''sx-kind-P'') && !document.getElementById(''sx-view-ai'').hidden) || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                $o = Invoke-SxJs '({ sel: document.querySelector(''#sx-tabs [aria-selected="true"]'').textContent, kind: document.querySelector(''#sx-kind-P [aria-checked="true"]'').textContent, co: document.querySelector(''#sx-kind-C [aria-checked="true"]'').textContent, rows: document.querySelectorAll(''#sx-login-rows .sx-login'').length, found: document.getElementById(''sx-login-found'').textContent })'
                Test-WsSame $o.sel 'Your AI' 'the view'; Test-WsSame $o.kind 'Claude login' 'pilot'; Test-WsSame $o.co 'Nobody' 'co-pilot'; Test-WsSame $o.rows 1 'one login'; if ($o.found -notmatch 'Add \.claude-team') { throw "found: $($o.found)" }
                Invoke-SxJs 'document.querySelector(''#sx-kind-P [data-value="anthropic"]'').click(); 1' | Out-Null
                $o = Invoke-SxJs '({ dis: document.getElementById(''sx-keysave-P'').disabled, inp: document.getElementById(''sx-key-P'').disabled, rm: document.getElementById(''sx-keyremove-P'').disabled, type: document.getElementById(''sx-key-P'').type, said: document.getElementById(''sx-keysaid-P'').textContent })'
                Test-WsSame $o.dis $false 'Save key on'; Test-WsSame $o.inp $false 'the key field on'; Test-WsSame $o.rm $true 'Remove off while none is saved'; Test-WsSame $o.type 'password' 'the field hides what is typed'; Test-WsSame $o.said '' 'nothing said yet'
                if ((Get-SxJson $wq '/api/settings/ai').KeySaved.ANTHROPIC_API_KEY) { throw 'a Claude key is saved before the check' }
                Invoke-SxJs "document.getElementById('sx-key-P').value = '$sxFakeKey'; document.getElementById('sx-keysave-P').click(); 1" | Out-Null
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { if (document.getElementById(''sx-keysaid-P'').textContent || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                $o = Invoke-SxJs '({ said: document.getElementById(''sx-keysaid-P'').textContent, val: document.getElementById(''sx-key-P'').value, label: document.querySelector(''#sx-ai-P .sx-keypanel .ui-sub'').textContent, rm: document.getElementById(''sx-keyremove-P'').disabled, html: document.documentElement.outerHTML, vals: Array.prototype.map.call(document.querySelectorAll(''input, textarea''), function (e) { return e.value; }).join(''|''), st: JSON.stringify(window.ClipSettingsPage.state.ai || {}) })'
                Test-WsSame $o.said 'Key saved. Press Test this AI to check it.' 'the words'; Test-WsSame $o.val '' 'the field emptied'; Test-WsSame $o.label 'Anthropic API key (one is saved)' 'the label'; Test-WsSame $o.rm $false 'Remove on'
                Test-WsSame (Get-SxJson $wq '/api/settings/ai').KeySaved.ANTHROPIC_API_KEY $true 'kept by the key store (stand-in keychain)'
                foreach ($k in 'html', 'vals', 'st') { if ([string]$o.$k -and ([string]$o.$k).Contains($sxFakeKey)) { throw "the key is still on the page ($k)" } }
                if ((Get-SxJson $wq '/api/settings/ai' | ConvertTo-Json -Depth 6).Contains($sxFakeKey)) { throw 'the key came back from the server' }
                Invoke-SxJs 'document.getElementById(''sx-keyremove-P'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
                Test-WsSame (Get-SxJson $wq '/api/settings/ai').KeySaved.ANTHROPIC_API_KEY $true 'one press removed nothing'
                Invoke-SxJs 'document.getElementById(''sx-keyremove-P'').click(); 1' | Out-Null
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { if (/none saved/.test(document.querySelector(''#sx-ai-P .sx-keypanel .ui-sub'').textContent) || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                Test-WsSame (Get-SxJson $wq '/api/settings/ai').KeySaved.ANTHROPIC_API_KEY $false 'two presses removed it'
                Test-WsSame (Invoke-SxJs 'document.querySelector(''#sx-ai-P .sx-keypanel .ui-sub'').textContent') 'Anthropic API key (none saved yet)' 'the label after Remove'
                $lg = Get-Content -LiteralPath $wq.Log -Raw; if ($lg.Contains($sxFakeKey)) { throw 'the key is in the app''s log' }
                if ($lg -notmatch 'settings\.key-save : a key saved for ANTHROPIC_API_KEY' -or $lg -notmatch 'settings\.key-remove : the key for ANTHROPIC_API_KEY removed') { throw "the log has no line of the save and the remove: $lg" }
                Invoke-SxJs 'document.querySelector(''#sx-kind-P [data-value="claude-login"]'').click(); document.getElementById(''sx-test-P'').click(); 1' | Out-Null
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { if (/^No answer/.test(document.getElementById(''sx-aistatus-P'').textContent) || n++ > 1200) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                $t = Invoke-SxJs 'document.getElementById(''sx-aistatus-P'').textContent'; if ($t -notmatch '^No answer') { throw "the test said: $t" }
            }
            Check 'the preview box is 450 px tall and the whole Clips view fits the 1448 x 889 window with no page scroll; the empty line is the one grey line' {
                Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="clips"]'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 300
                $o = Invoke-SxJs '({ page: Math.round(document.getElementById(''page-settings'').getBoundingClientRect().height), box: Math.round(document.getElementById(''sx-pv-box'').getBoundingClientRect().height), docH: document.documentElement.scrollHeight, winH: window.innerHeight, bodyH: document.body.scrollHeight, foot: Math.round(document.getElementById(''sx-save'').getBoundingClientRect().bottom), col: [document.getElementById(''sx-preview'').scrollHeight, document.getElementById(''sx-preview'').clientHeight], btns: [Math.round(document.getElementById(''sx-pv-refresh'').getBoundingClientRect().bottom), Math.round(document.getElementById(''sx-pv-next'').getBoundingClientRect().bottom)], empty: getComputedStyle(document.getElementById(''sx-pv-status'')).color === getComputedStyle(document.querySelector(''.ui-sub'')).color })'
                [void]$wsNotes.Add("Settings Clips view at 1448 x 889: preview box $($o.box) px, document $($o.docH) px of $($o.winH), SAVE bottom at $($o.foot)")
                # the page is never taller than the room the shell gives it (W1, 11-30). This window gives it a pixel or two less than its 790 (the window's own rim), and the picture's box
                # may give up exactly that and no more: with the full 790 px it is 450 px, to the pixel
                $short = [Math]::Max(0, 790 - [int]$o.page)
                if ($short -gt 2) { throw "the page is $($o.page) px high in this window, $short px short of its 790" }
                if ([int]$o.box -gt 450 -or [int]$o.box -lt 450 - $short) { throw "the preview box is $($o.box) px tall: it is 450 px, less at most the $short px the page is short of its 790" }
                if ($o.docH -gt $o.winH -or $o.bodyH -gt $o.winH) { throw "the page scrolls: document $($o.docH), body $($o.bodyH), window $($o.winH)" }
                if ([int]$o.col[0] -gt [int]$o.col[1]) { throw "the Preview column scrolls: scrollHeight $($o.col[0]) > clientHeight $($o.col[1])" }
                if ([int]$o.btns[0] -gt $o.winH -or [int]$o.btns[1] -gt $o.winH) { throw "Refresh / Another frame are below the viewport: $($o.btns -join ', ') of $($o.winH)" }
                if ($o.foot -gt $o.winH) { throw "SAVE is below the window: $($o.foot)" }
            }
            Check 'AMBER 1:23 pm (1): a worded button carries no icon: Refresh and Detect from Streamlabs are words alone' {
                $o = Invoke-SxJs '(function () { var has = function (id) { var b = document.getElementById(id); return b ? (b.querySelector(''svg'') ? ''an icon'' : ''words alone: '' + b.textContent.trim()) : ''not on the page''; }; return { refresh: has(''sx-pv-refresh''), detect: has(''sx-detect'') }; })()'
                Test-WsSame $o.refresh 'words alone: Refresh' 'Refresh'; Test-WsSame $o.detect 'words alone: Detect from Streamlabs' 'Detect from Streamlabs'
            }
            Check 'a tab whose part is changed and not saved carries the changed mark (markChanged); Save clears it; the other tabs are not marked' {
                Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="words"]'').click(); document.querySelector(''#sx-view-words [role=switch]'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 300
                $m = Invoke-SxJs 'Array.prototype.filter.call(document.querySelectorAll(''#sx-tabs [role=tab]''), function (b) { return b.classList.contains(''changed''); }).map(function (b) { return b.dataset.value; }).join('','')'
                if (@($m -split ',') -notcontains 'words') { throw "Words is not marked: '$m'" }; if (@($m -split ',' | Where-Object { $_ -in 'clips', 'finding', 'look', 'seats' }).Count) { throw "a tab nothing was changed on is marked: '$m'" }      # (Your AI may still carry the mark of the pilot the Your AI check left changed)
                Invoke-SxJs 'document.getElementById(''sx-save'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 1500
                Test-WsSame (Invoke-SxJs 'document.querySelectorAll(''#sx-tabs .changed'').length') 0 'no mark after Save (it saves every changed part)'
            }
            Check 'AMBER 1:23 pm (1): no worded button of the Settings page carries an icon, on any of the six views (a fold keeps its chevron by her ruling; the bin on a red two-press delete is her open call and is not judged here)' {
                $with = @()
                foreach ($vw in 'clips', 'words', 'finding', 'look', 'seats', 'ai') {
                    Invoke-SxJs "document.querySelector('#page-settings #sx-tabs [data-value=$vw]').click(); 1" | Out-Null; Start-Sleep -Milliseconds 300
                    $o = Invoke-SxJs '(function () { return Array.prototype.filter.call(document.querySelectorAll(''#page-settings button''), function (b) { return b.offsetParent && b.querySelector(''svg'') && b.textContent.trim() && !b.classList.contains(''ui-stop'') && !(b.parentElement && b.parentElement.classList.contains(''ui-fold'')); }).map(function (b) { return b.id || b.textContent.trim().slice(0, 24); }); })()'
                    $with += @($o | Where-Object { $_ } | ForEach-Object { "$vw/$_" })
                }
                if (@($with).Count) { throw "a worded button with an icon: $($with -join ', ')" }
                Invoke-SxJs "document.querySelector('#page-settings #sx-tabs [data-value=clips]').click(); 1" | Out-Null; Start-Sleep -Milliseconds 300
            }
            Check 'the shell''s hand-over: showPage(seats, { seat }) opens Who does what with that seat chosen; showPage(settings, { view }) opens that view' {
                Invoke-SxJs 'ClipStudio.showPage(''seats'', { seat: ''gate'' }); 1' | Out-Null
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { var s = window.ClipSettingsPage.state; if ((s.sp && s.sp.open === ''gate'' && !document.getElementById(''sx-view-seats'').hidden) || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                $o = Invoke-SxJs '({ view: window.ClipSettingsPage.state.view, open: window.ClipSettingsPage.state.sp.open, row: !!document.querySelector(''#sx-seats [data-seat="gate"].sx-open''), title: document.getElementById(''sx-brief-title'').textContent, name: window.ClipSettingsPage.state.seats.Seats.filter(function (x) { return x.Id === ''gate''; })[0].Name })'
                Test-WsSame $o.view 'seats' 'the view'; Test-WsSame $o.open 'gate' 'the seat'; Test-WsSame $o.row $true 'its row is marked open'
                Test-WsSame $o.title "$($o.name)'s plan" 'the plan shown is the chosen seat''s'
                Invoke-SxJs 'ClipStudio.showPage(''settings'', { view: ''words'' }); 1' | Out-Null
                # waits for the view to arrive (10 s at most, as the seat wait above), not a fixed 600 ms: the check below still fails if it never does (JOIN 2)
                Invoke-SxJs 'new Promise(function (r) { var n = 0; (function w() { if (window.ClipSettingsPage.state.view === ''words'' || n++ > 100) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
                Test-WsSame (Invoke-SxJs 'window.ClipSettingsPage.state.view') 'words' 'settings { view: words }'
            }
            Check 'AMBER 12:53 pm: the Look view holds only Look, Type, Accent and the opening switch, its rows divided by hairlines with only the chosen row filled; the CapCut kit and House finish are on Clips, inside More, under the one label Editing, and are saved from there as before; How much to show labels the Whole picture choice' {
                Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="clips"]'').click(); (function () { var b = document.querySelector(''#sx-clips-more > button''); if (b && b.getAttribute(''aria-expanded'') !== ''true'') { b.click(); } return 1; })()' | Out-Null; Start-Sleep -Milliseconds 300
                $o = Invoke-SxJs '(function () { var g = function (id) { return document.getElementById(id); }; var inside = function (id, box) { return !!(g(id) && g(box) && g(box).contains(g(id))); }; var texts = function (sel) { return Array.prototype.map.call(document.querySelectorAll(sel), function (e) { return e.textContent; }).join(''|''); };
                    var rows = Array.prototype.slice.call(document.querySelectorAll(''#sx-view-look .ui-pick'')); var boxed = rows.filter(function (r) { var c = getComputedStyle(r); return c.borderTopWidth !== ''0px'' || c.borderLeftWidth !== ''0px'' || c.borderRightWidth !== ''0px''; }).length;
                    var filled = rows.filter(function (r) { return getComputedStyle(r).backgroundColor !== ''rgba(0, 0, 0, 0)''; }).map(function (r) { return r.getAttribute(''aria-checked''); }).join('','');
                    var lab = g(''sx-fit'') ? g(''sx-fit'').previousElementSibling : null;
                    return { lookIds: Array.prototype.map.call(g(''sx-view-look'').querySelectorAll(''[id]''), function (e) { return e.id; }).join('',''), lookLabels: texts(''#sx-view-look .ui-label''), rows: rows.length, boxed: boxed, filled: filled,
                      edIn: inside(''sx-editing'', ''sx-clips-more''), kitIn: inside(''sx-kit'', ''sx-editing''), finIn: inside(''sx-finish'', ''sx-editing''), lineIn: inside(''sx-finish-line'', ''sx-editing''), edLabels: texts(''#sx-editing .ui-label''), finShown: !!(g(''sx-finish'') && g(''sx-finish'').offsetParent),
                      fitLabel: lab ? lab.textContent : ''none'', fitShown: !!(lab && lab.offsetParent) }; })()'
                Test-WsSame $o.lookIds 'sx-looks,sx-list-look,sx-list-fonts,sx-list-accent,sx-asklook' 'what the Look view holds, and nothing else'; Test-WsSame $o.lookLabels 'Look|Type|Accent' 'its three labels'
                if ([int]$o.rows -lt 3) { throw "the Look view has only $($o.rows) rows" }
                Test-WsSame $o.boxed 0 'Look rows with a line at the top or a side (an outlined box)'; Test-WsSame $o.filled 'true,true,true' 'the filled rows are the three chosen ones'
                Test-WsSame $o.edIn $true 'Editing is inside More'; Test-WsSame $o.kitIn $true 'the kit is under Editing'; Test-WsSame $o.finIn $true 'House finish is under Editing'; Test-WsSame $o.lineIn $true 'the finish pack''s line is with it'
                Test-WsSame $o.edLabels 'Editing' 'one small label over both'; Test-WsSame $o.finShown $true 'House finish shows on Clips with More open'
                Test-WsSame $o.fitLabel 'How much to show' 'the label over Original, 4:3, 1:1'; Test-WsSame $o.fitShown $true 'and it shows while Whole picture is on'
                # they behave as they did on Look: a press changes the choice and marks the tab it is on now; SAVE writes both to the file
                $b = Invoke-SxJs '(function () { var s = window.ClipSettingsPage.state, kit = document.getElementById(''sx-kit''), kitShown = !kit.hidden, kit0 = !!s.st.editKit; if (kitShown) { kit.querySelector(''[role=switch]'').click(); } document.querySelector(''#sx-finish [data-value="clips"]'').click();
                    return { kitShown: kitShown, kit0: kit0, kit1: !!s.st.editKit, fin: s.st.resolveFinish, mark: document.querySelector(''#sx-tabs [data-value="clips"]'').classList.contains(''changed''), lookMark: document.querySelector(''#sx-tabs [data-value="look"]'').classList.contains(''changed'') }; })()'
                if ($b.kitShown) { Test-WsSame $b.kit1 (-not $b.kit0) 'the kit switch flips the choice' }
                Test-WsSame $b.fin 'clips' 'House finish: Only clips I turn on'; Test-WsSame $b.mark $true 'the Clips tab carries the changed mark'; Test-WsSame $b.lookMark $false 'the Look tab does not'
                Invoke-SxJs 'document.getElementById(''sx-save'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 1500
                $j = Get-Content -LiteralPath $wq.Settings -Raw | ConvertFrom-Json; Test-WsSame $j.resolveFinish 'clips' 'House finish saved'
                if ($b.kitShown) { Test-WsSame ([bool]$j.editKit) $b.kit1 'the kit saved' }
            }
            Check 'AMBER 12:53 pm: Quit Clip Studio is at the left end of the bottom bar on every view, left of the help switch and SAVE; one press only asks, and the line it asks with names unsaved changes while there are some' {
                $q = @()
                foreach ($vw in 'clips', 'words', 'finding', 'look', 'seats', 'ai') {
                    Invoke-SxJs "document.querySelector('#sx-tabs [data-value=`"$vw`"]').click(); 1" | Out-Null; Start-Sleep -Milliseconds 300
                    $r = Invoke-SxJs '(function () { var q = document.getElementById(''sx-quit''), f = document.querySelector(''#page-settings .sx-foot''), s = document.getElementById(''sx-save''), h = document.getElementById(''sx-help''); if (!q || !q.offsetParent) { return ''is not shown''; } if (!f || !f.contains(q)) { return ''is not in the bottom bar''; }
                        var qr = q.getBoundingClientRect(), fr = f.getBoundingClientRect(); if (qr.left - fr.left > 2) { return ''is '' + Math.round(qr.left - fr.left) + '' px in from the left end of the bar''; } if (qr.right > h.getBoundingClientRect().left || qr.right > s.getBoundingClientRect().left) { return ''is not left of the help switch and SAVE''; } return ''ok''; })()'
                    if ("$r" -ne 'ok') { $q += "on $vw it $r" }
                }
                if (@($q).Count) { throw "Quit Clip Studio: $($q -join '; ')" }
                Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="clips"]'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 300
                # one script, nothing between its steps: Quit is never pressed twice while it is armed (the wrap's own disarm puts it down in between), so nothing here can stop the server
                $a = Invoke-SxJs '(function () { var q = document.getElementById(''sx-quit''), w = q.parentElement, s = window.ClipSettingsPage.state, sw = document.querySelector(''#sx-l-story [role=switch]''), out = {}; out.dirty0 = !!(s.dirty.settings || s.dirty.seats || s.dirty.ai);
                    q.click(); out.clean = w.querySelector(''.ask'').textContent; w.disarm(); sw.click(); out.dirty1 = !!s.dirty.settings; q.click(); out.unsaved = w.querySelector(''.ask'').textContent; out.armed = q.classList.contains(''ui-armed''); w.disarm(); out.left = q.classList.contains(''ui-armed''); sw.click(); return out; })()'
                Test-WsSame $a.dirty0 $false 'nothing unsaved before the first press'; Test-WsSame $a.clean 'Press again to stop Clip Studio.' 'the line with nothing unsaved'
                Test-WsSame $a.dirty1 $true 'a switch flipped is a change not saved'; Test-WsSame $a.unsaved 'You have unsaved changes. Press again to quit without saving.' 'the line with a change not saved'
                Test-WsSame $a.armed $true 'one press arms it'; Test-WsSame $a.left $false 'and it is put down again'
                Test-WsSame (Invoke-WsRaw $wq.Port '/api/shell' @{ 'X-Clip-Token' = $wq.Token }).Status 200 'the server still answers'
            }
            Check 'AMBER 11:15 am: mono is never under 12 px: no shown text in a mono face is smaller on any of the six views (the chips The app''s plan and a login''s state were 11 px)' {
                $small = @(); $seen = 0
                foreach ($vw in 'clips', 'words', 'finding', 'look', 'seats', 'ai') {
                    Invoke-SxJs "document.querySelector('#page-settings #sx-tabs [data-value=$vw]').click(); 1" | Out-Null; Start-Sleep -Milliseconds 300
                    $o = Invoke-SxJs '(function () { var bad = [], seen = 0, all = document.querySelectorAll(''#page-settings *'');
                        for (var i = 0; i < all.length; i++) { var e = all[i]; if (!e.offsetParent) { continue; } var own = (e.tagName === ''INPUT'' || e.tagName === ''TEXTAREA'');
                          for (var k = 0; k < e.childNodes.length && !own; k++) { if (e.childNodes[k].nodeType === 3 && e.childNodes[k].nodeValue.trim()) { own = true; } } if (!own) { continue; }
                          var cs = getComputedStyle(e), first = cs.fontFamily.split('','')[0].replace(/["'']/g, '''').trim(); if (!/mono/i.test(first)) { continue; } seen++;
                          if (parseFloat(cs.fontSize) < 12) { bad.push((e.id || (typeof e.className === ''string'' && e.className) || e.tagName) + '' ['' + String(e.textContent || e.value || '''').trim().slice(0, 24) + ''] '' + cs.fontSize + '' '' + first); } }
                        return { bad: bad, seen: seen }; })()'
                    $seen += [int]$o.seen; $small += @($o.bad | Where-Object { $_ } | ForEach-Object { "$vw/$_" })
                }
                if ($seen -lt 10) { throw "only $seen pieces of mono text were found on the six views: the check did not see the page's labels" }
                if (@($small).Count) { throw "mono under 12 px: $($small -join '; ')" }
            }
            Check 'every click target of the page is at least 44 px tall in every view, gold is on SAVE only, and Quit takes two presses (one press stops nothing)' {
                $small = @(); $gold = @()
                foreach ($vw in 'clips', 'words', 'finding', 'look', 'seats', 'ai') {
                    Invoke-SxJs "document.querySelector('#sx-tabs [data-value=`"$vw`"]').click(); 1" | Out-Null; Start-Sleep -Milliseconds 300
                    $o = Invoke-SxJs '(function () { var small = []; Array.prototype.forEach.call(document.querySelectorAll(''#page-settings button, #page-settings input, #page-settings textarea''), function (b) { var r = b.getBoundingClientRect(); if (r.width && r.height && r.height < 43.5 && b.offsetParent) { small.push((b.id || b.getAttribute(''aria-label'') || b.textContent.trim().slice(0, 20)) + '' '' + Math.round(r.height)); } }); var gold = Array.prototype.filter.call(document.querySelectorAll(''#page-settings *''), function (e) { return e.offsetParent && getComputedStyle(e).backgroundColor === ''rgb(255, 176, 0)''; }).map(function (e) { return e.id || e.className; }); return { small: small, gold: gold }; })()'
                    $small += @($o.small | ForEach-Object { "$vw/$_" }); $gold += @($o.gold | ForEach-Object { "$vw/$_" })
                }
                if (@($small).Count) { throw "under 44 px: $($small -join ', ')" }
                if (@($gold | Where-Object { $_ -notmatch '/(sx-save|sx-sw)$' }).Count) { throw "gold: $($gold -join ', ')" }
                Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="look"]'').click(); document.getElementById(''sx-quit'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 600
                Test-WsSame (Invoke-SxJs 'document.getElementById(''sx-quit'').classList.contains(''ui-armed'')') $true 'armed'
                Test-WsSame (Invoke-SxJs 'document.getElementById(''sx-quit'').classList.contains(''ui-stop'')') $false 'Quit is not red (a plain two-press step)'
                Test-WsSame (Invoke-SxJs 'document.querySelector(''#sx-tabs [data-value="seats"]'').click() || 1; 1') 1 'x' | Out-Null
                Test-WsSame (Invoke-WsRaw $wq.Port '/api/shell' @{ 'X-Clip-Token' = $wq.Token }).Status 200 'the server still answers after one press'
            }
            Check 'AMBER 12:06 pm: the More fold remembers, by the server and not by the browser (whose own store is per address, and the address changes at each start): a press writes clipsMore, and a fresh load of the page shows the fold as it was left, folded and then open' {
                foreach ($f in 'Web\pages\settings\page.js', 'Web\pages\brand\page.js') { $js = [IO.File]::ReadAllText((Join-Path $root $f)); foreach ($bad in 'localStorage', 'sessionStorage', 'indexedDB') { if ($js.Contains($bad)) { throw "$f keeps something in the browser's own store ($bad), which a new start forgets" } } }
                foreach ($want in 'folded', 'open') {
                    Invoke-SxJs "(function () { document.querySelector('#sx-tabs [data-value=clips]').click(); var b = document.querySelector('#sx-clips-more > button'); if ((b.getAttribute('aria-expanded') === 'true') !== ('$want' === 'open')) { b.click(); } return 1; })()" | Out-Null
                    $ok = $false; for ($i = 0; $i -lt 50 -and -not $ok; $i++) { Start-Sleep -Milliseconds 100; try { $ok = ([string](Get-Content -LiteralPath $wq.Settings -Raw | ConvertFrom-Json).clipsMore -eq $want) } catch { $ok = $false } }
                    if (-not $ok) { throw "after the press, settings.json does not say clipsMore = $want" }
                    Invoke-SxJs 'window.sxBeforeLoad = 1; 1' | Out-Null      # a mark on the page as it is now: the fresh page has none, so what is read below cannot be the old page
                    [void](Invoke-WebCdp $script:sxE 'Page.navigate' @{ url = ($wq.Url + '&page=settings&menu=folded') }); Start-Sleep -Milliseconds 300; Wait-WebReady $script:sxE 'settings' 60
                    if (-not (Wait-WebJs $script:sxE '!window.sxBeforeLoad && window.ClipSettingsPage && window.ClipSettingsPage.state && window.ClipSettingsPage.state.st' 20000)) { throw 'the settings did not load on a fresh page' }
                    Test-WsSame (Invoke-SxJs 'document.querySelector(''#sx-clips-more > button'').getAttribute(''aria-expanded'')') $(if ($want -eq 'open') { 'true' } else { 'false' }) "the fold after a fresh load, left $want"
                    Test-WsSame (Invoke-SxJs '!document.querySelector(''#sx-clips-more > .body'').hidden') ($want -eq 'open') "its body after a fresh load, left $want"
                }
            }
        } finally { if ($edge) { Stop-SxEdge $edge }; Stop-WsServer $wq }
        # ---------- the smallest window on a Mac with a tool missing (W1 of the look review of 11-30) ----------
        # The check above ('the whole Clips view fits the 1448 x 889 window') could not see this, for two reasons: its window is 889 tall, 29 px more than the smallest the app allows,
        # and its server finds ffmpeg, so the shell draws no missing-tool line. With that line (19 px and its 12 px margin, Web\app.css #tool-note) the page is pushed down 31 px, and at
        # 1448 x 860 the bottom bar ends below the window: SAVE by 13 px, Quit by 1 px, the help switch by 5 px (measured in the pictures of 11-30). Two fixes meet here. This page's:
        # its root is never taller than the room it is given (page.css), which by itself brings SAVE, Quit and the help switch back inside. The SHELL's (branch one-n3, d09b0c5): the
        # line lies in the page area's own top padding, so the room the page is given ends where the page area ends; until then the page still starts 31 px low and the bar's status
        # line ends about 10 px below the window. THIS CHECK IS RED UNTIL THE SHELL'S FIX IS MERGED INTO THIS BRANCH: it judges the whole bar, its status line too.
        if (-not ($PSVersionTable.PSEdition -ne 'Core' -or $IsWindows)) { Skip 'Settings at 1448 x 860 with a tool missing: the server with no tools is a PC pretending (a Windows PATH); on a real Mac run the app itself' }
        else {
            $wn = $null; $edN = $null
            try {
                $wn = Start-WsServer $sxRecs $sxStartJson -NoTools
                $edN = Start-WebEdge ($wn.Url + '&page=settings&menu=open') 1448 860 $wsTmp      # a browser of its own: its own address, its own cookie
                [void](Invoke-WebCdp $edN 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 860; deviceScaleFactor = 1; mobile = $false })
                Wait-WebReady $edN 'settings' 60
                [void](Wait-WebJs $edN 'window.ClipSettingsPage && window.ClipSettingsPage.state && window.ClipSettingsPage.state.st' 20000)
                $sxToolLine = [string](Invoke-WebJs $edN '(function () { var n = document.getElementById(''tool-note''); return n ? n.textContent : ''''; })()')
                if (-not $sxToolLine) { Skip 'Settings at 1448 x 860 with a tool missing: this server found its tools and drew no missing-tool line, so there is nothing to judge' }
                else {
                    Check 'Settings at the smallest window (1448 x 860) on a Mac with a tool missing: the whole bottom bar (Quit, the help switch, SAVE and the status line under it) ends inside the window, on Clips and on Look (W1; RED until the shell''s fix for the missing-tool line, one-n3 d09b0c5, is merged)' {
                        $late = @(); $nm = @{ save = 'SAVE'; quit = 'Quit'; help = 'the help switch'; bar = 'the bar with its status line' }
                        foreach ($vw in 'clips', 'look') {
                            Invoke-WebJs $edN "document.querySelector('#page-settings #sx-tabs [data-value=$vw]').click(); 1" | Out-Null; Start-Sleep -Milliseconds 400
                            $o = Invoke-WebJs $edN '(function () { var b = function (sel) { var e = document.querySelector(sel); return (e && e.offsetParent) ? Math.round(e.getBoundingClientRect().bottom) : -1; }; return { winW: window.innerWidth, winH: window.innerHeight, save: b(''#sx-save''), quit: b(''#sx-quit''), help: b(''#sx-help [role=switch]''), bar: b(''#page-settings .sx-foot''), note: b(''#tool-note'') }; })()'
                            Test-WsSame $o.winW 1448 'the window is 1448 wide'; Test-WsSame $o.winH 860 'the window is 860 tall'
                            foreach ($k in 'save', 'quit', 'help', 'bar') {
                                if ([int]$o.$k -lt 0) { $late += "on $vw $($nm[$k]) is not shown" }
                                elseif ([int]$o.$k -gt [int]$o.winH) { $late += "on $vw $($nm[$k]) ends $([int]$o.$k - [int]$o.winH) px below the window ($($o.$k) of $($o.winH))" }
                            }
                            [void]$wsNotes.Add("Settings $vw at 1448 x 860, a tool missing: the tool line ends at $($o.note), SAVE at $($o.save), Quit at $($o.quit), the help switch at $($o.help), the bar with its status line at $($o.bar), of $($o.winH)")
                        }
                        if (@($late).Count) { throw "the bottom bar is cut off: $($late -join '; ')" }
                    }
                }
            } catch { $script:fail++; Write-Output "  FAIL  Settings at the smallest window with a tool missing: the check could not be set up  ->  $($_.Exception.Message)" }
            finally { if ($edN) { Stop-WebEdge $edN }; Stop-WsServer $wn }
        }
    }
} finally {
    foreach ($k in $sxEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $sxEnv[$k]) }
    $script:CrewSeatsFile = $sxSeatsWas
}
Check 'the app''s own settings.json and seats file are as they were before the run (every test wrote to temp copies)' {
    Test-WsSame (Get-SxBytes $sxAppSettings) $sxAppBefore 'settings.json'; Test-WsSame (Get-SxBytes $sxAppSeats) $sxSeatsBefore 'Feedback\seats.json'
}

foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
