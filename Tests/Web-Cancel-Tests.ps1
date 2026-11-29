# Cancel through the stop file, on the routes that ended the process tree before (J2, 11-29): the Library's change and chat, Found clips' make, format stills and
# chat, and the Settings preview (Routes\jobs.ps1 Start-ClipJobWithStop / Stop-ClipJobWithStop). Each job's script is replaced by a test stand-in
# (Tests\Web-Cancel-Standin.ps1: the engine's own stop watcher, Jobs.ps1, around ONE real ffmpeg child that writes nothing), so the checks see the real Cancel:
# the stop file is given and written, the script ends by itself ("cancelled", exit 3) before the fallback, and NO ffmpeg or other child of it is left. Then the
# fallback: a script that ignores its stop file is ended with its whole tree after the wait, and a script that takes no stop file is given none and ended at once.
# Everything is made up in a temp folder (a 30 s test-pattern recording, one found clip, one finished file); no AI is called (no Claude, the stand-ins answer);
# the file-ops stand-in is on (nothing can reach the Recycle Bin); no window. Frame copied from Tests\Web-Shell-Tests.ps1 / Tests\Web-Review-Tests.ps1.
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Cancel-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "Cancel through the stop file: library, Found clips, settings (PowerShell $($PSVersionTable.PSVersion)):"
if (-not (Get-Command Get-ClipFfmpeg -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1') }
$cnServer = Join-Path $root 'Serve-ClipStudio.ps1'
$cnTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-cancel-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $cnTmp)
$script:cnTimes = New-Object Collections.ArrayList

function Invoke-CnRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$SendBody = $null, [int]$TimeoutMs = 120000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream()
        $lines = @("$Method $Path HTTP/1.1", "Host: 127.0.0.1:$Port", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        $bb = $(if ($null -ne $SendBody) { [Text.Encoding]::UTF8.GetBytes($SendBody) } else { New-Object byte[] 0 })
        if ($Method -ne 'GET' -or $bb.Length) { $lines += "Content-Length: $($bb.Length)" }
        $req = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $s.Write($req, 0, $req.Length)
        if ($bb.Length) { $s.Write($bb, 0, $bb.Length) }
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 65536
        while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
        $all = $ms.ToArray()
    } finally { $c.Close() }
    $sep = -1; for ($i = 0; $i -lt $all.Length - 3; $i++) { if ($all[$i] -eq 13 -and $all[$i + 1] -eq 10 -and $all[$i + 2] -eq 13 -and $all[$i + 3] -eq 10) { $sep = $i; break } }
    if ($sep -lt 0) { throw 'no HTTP answer came back' }
    $head = [Text.Encoding]::ASCII.GetString($all, 0, $sep) -split "`r`n"
    $status = [int](($head[0] -split ' ')[1]); $chunked = [bool]($head | Where-Object { $_ -match '^Transfer-Encoding:\s*chunked' })
    $body = New-Object byte[] ($all.Length - $sep - 4); [Array]::Copy($all, $sep + 4, $body, 0, $body.Length)
    if ($chunked) {
        $out = New-Object IO.MemoryStream; $p = 0
        while ($p -lt $body.Length) {
            $e = $p; while ($e -lt $body.Length - 1 -and -not ($body[$e] -eq 13 -and $body[$e + 1] -eq 10)) { $e++ }
            $size = [Convert]::ToInt32(([Text.Encoding]::ASCII.GetString($body, $p, $e - $p) -split ';')[0].Trim(), 16); if ($size -eq 0) { break }
            $out.Write($body, $e + 2, $size); $p = $e + 2 + $size + 2
        }
        $body = $out.ToArray()
    }
    return [pscustomobject]@{ Status = $status; Text = [Text.Encoding]::UTF8.GetString($body) }
}
# A test server on the made-up recordings: -TestHooks, the stand-ins as -Seam, the file-ops stand-in, no Claude; $Env goes into its environment (its children inherit it).
function Start-CnServer([string]$Seam, [hashtable]$Env = @{}) {
    $exe = (Get-Process -Id $PID).Path; $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $cnTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{"ai":{"pilot":{"kind":"claude-login"}}}')
    $seen = Join-Path $cnTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $cnTmp "log-$tag.log"
    $lad = Join-Path $cnTmp 'localappdata'; [void](New-Item -ItemType Directory -Force $lad)
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['CLIP_FILEOPS_STUB'] = (Join-Path $cnTmp 'fileops.log'); $psi.EnvironmentVariables['CLIP_CLAUDE_EXE'] = (Join-Path $cnTmp 'no-claude-here.exe')
    $psi.EnvironmentVariables['CLIP_CLAUDE_DRYRUN'] = (Join-Path $cnTmp 'claude-dry.json'); $psi.EnvironmentVariables['LOCALAPPDATA'] = $lad
    foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cnServer, '-PrintUrl', '-TestHooks', '-Recordings', $script:cnRecs, '-Instance', "cntest-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log, '-Seam', $Seam)
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '[\s;>]') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    if (-not $t.Result.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result)" }
    $u = [Uri]$t.Result.Substring(4)
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = ($u.Query -replace '^\?t=', ''); Log = $log }
}
function Stop-CnServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Get-CnSession($s) {
    $r = Invoke-CnRaw $s.Port ('/?t=' + $s.Token); if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-CnPost($s, $sess, [string]$Path, $Body) {
    $h = @{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    return (Invoke-CnRaw $s.Port $Path $h 'POST' (ConvertTo-Json -InputObject $Body -Depth 6 -Compress))
}
function Get-CnJson($s, [string]$Path) { $r = Invoke-CnRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function Test-CnSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Test-CnAlive([int]$Id, [string]$Name) { $p = Get-Process -Id $Id -ErrorAction SilentlyContinue; return [bool]($p -and $p.ProcessName -eq $Name) }
# Every process whose parent is $Id (Windows: the process list; elsewhere: ps).
function Get-CnKids([int]$Id) {
    if (Test-ClipIsWindows) { return @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$Id AND Name<>'conhost.exe'" -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name) $($_.ProcessId)" }) }
    return @(@(& ps -A -o 'pid=,ppid=,comm=' 2>$null) | Where-Object { [string]$_ -match '^\s*(\d+)\s+(\d+)\s+(.*)$' -and [int]$Matches[2] -eq $Id } | ForEach-Object { [string]$_ })
}
# Starts a job, waits until its stand-in is waiting on its ffmpeg; returns @{ Id; Rec; Kids } (the stand-in's record and its children at that moment).
function Start-CnJob($s, $sess, [string]$Path, $Body) {
    $r = Invoke-CnPost $s $sess $Path $Body; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }
    $id = ($r.Text | ConvertFrom-Json).data.JobId; $v = Get-CnJson $s "/api/jobs/status?id=$id"; $jp = [int]$v.Pid
    $until = (Get-Date).AddSeconds(60); $rec = $null
    while ((Get-Date) -lt $until) {
        $f = Join-Path $script:cnRecDir "$jp.json"
        if (Test-Path -LiteralPath $f) { try { $rec = [IO.File]::ReadAllText($f) | ConvertFrom-Json } catch { $rec = $null }; if ($rec -and [int]$rec.ffmpegPid -gt 0) { break } }
        if (-not (Get-Process -Id $jp -ErrorAction SilentlyContinue)) { throw "the job's script ended before its ffmpeg started ($((Get-CnJson $s "/api/jobs/status?id=$id") | ConvertTo-Json -Compress))" }
        Start-Sleep -Milliseconds 200
    }
    if (-not $rec -or -not [int]$rec.ffmpegPid) { throw 'the stand-in never started its ffmpeg' }
    if (-not (Test-CnAlive ([int]$rec.ffmpegPid) 'ffmpeg')) { throw 'its ffmpeg is not running before the cancel' }
    return [pscustomobject]@{ Id = $id; Pid = $jp; Rec = $rec; Kids = @(Get-CnKids $jp) }
}
# Cancels it: @{ View (the job after); Ms (how long the cancel request took) }.
function Stop-CnJob($s, $sess, $j) {
    $sw = [Diagnostics.Stopwatch]::StartNew(); $r = Invoke-CnPost $s $sess '/api/jobs/cancel' @{ id = $j.Id }; $sw.Stop()
    if ($r.Status -ne 200) { throw "cancel answered $($r.Status): $($r.Text)" }
    $until = (Get-Date).AddSeconds(20); do { $v = Get-CnJson $s "/api/jobs/status?id=$($j.Id)"; if ($v.State -ne 'running') { break }; Start-Sleep -Milliseconds 200 } while ((Get-Date) -lt $until)
    return [pscustomobject]@{ View = $v; Ms = [int]$sw.ElapsedMilliseconds }
}
# Nothing of the job is left: the script, its ffmpeg, any child of the script.
function Test-CnNothingLeft($j) {
    $until = (Get-Date).AddSeconds(5)
    while ((Get-Date) -lt $until -and ((Get-Process -Id $j.Pid -ErrorAction SilentlyContinue) -or (Test-CnAlive ([int]$j.Rec.ffmpegPid) 'ffmpeg'))) { Start-Sleep -Milliseconds 200 }
    if (Test-CnAlive ([int]$j.Rec.ffmpegPid) 'ffmpeg') { throw "its ffmpeg (process $($j.Rec.ffmpegPid)) is still running" }
    if (Get-Process -Id $j.Pid -ErrorAction SilentlyContinue) { throw "the job's script (process $($j.Pid)) is still running" }
    $k = @(Get-CnKids $j.Pid); if ($k.Count) { throw "children of the job's script are left: $($k -join ', ')" }
}

$cnFf = Get-ClipFfmpeg
if (-not $cnFf) { Skip 'Cancel through the stop file: no ffmpeg on this machine to make the made-up recording and to stand in for the maker''s child' }
else {
    # ---------- the made-up recordings: a 30 s recording, one found clip with its record, one finished file ----------
    $script:cnRecs = Join-Path $cnTmp 'recs'; $script:cnRecDir = Join-Path $cnTmp 'standin'; [void](New-Item -ItemType Directory -Force $script:cnRecDir)
    $cnRec = '2026-11-03 08-00-00'; $cnHl = Join-Path (Join-Path $script:cnRecs 'Highlights') $cnRec; $cnFmt = Join-Path $cnHl 'Formatted'; [void](New-Item -ItemType Directory -Force $cnFmt)
    $cnMkv = Join-Path $script:cnRecs "$cnRec.mkv"; $cnBase = "$cnRec highlight 01 at 0-00-05"; $cnClip = Join-Path $cnHl "$cnBase.mp4"; $cnMade = Join-Path $cnFmt "$cnBase fit 1080x1920.mp4"
    [void](Invoke-ClipFfmpeg $cnFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=320x180:r=30:d=30', '-f', 'lavfi', '-i', 'sine=f=440:d=30', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '30', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '64k', $cnMkv) 'Normal')
    [void](Invoke-ClipFfmpeg $cnFf @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '5', '-i', $cnMkv, '-t', '15', '-map', '0', '-c', 'copy', '-movflags', '+faststart', $cnClip) 'Normal')
    [void](Invoke-ClipFfmpeg $cnFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=270x480:r=30:d=3', '-f', 'lavfi', '-i', 'sine=f=440:d=3', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $cnMade) 'Normal')
    [IO.File]::WriteAllText((Join-Path $cnHl 'clips.json'), (ConvertTo-Json -Depth 6 @([ordered]@{ clip = $cnBase; title = 'A made-up headline'; payoff = 10; formats = @('fit') })), (New-Object Text.UTF8Encoding($false)))
    . (Join-Path $root 'Clip-Record.ps1')
    $cnWasRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $script:cnRecs
    try { [void](New-ClipRecord (Join-Path $cnHl 'clips.json') $cnBase 'new' $cnRec) } finally { $env:CLIPSTUDIO_RECORDINGS = $cnWasRecs }
    $cnFound = "Highlights/$cnRec/$cnBase.mp4"; $cnFin = "Highlights/$cnRec/Formatted/$cnBase fit 1080x1920.mp4"
    $cnFields = { param([hashtable]$More) $o = @{ path = $cnFound; title = 'A made-up headline'; story = ''; rehook = ''; payoff = 10; formats = @('fit') }; foreach ($k in $More.Keys) { $o[$k] = $More[$k] }; $o }
    $cnSettings = [ordered]@{ ratio = '9:16'; runWaits = 'never'; layoutHook = $false; layoutFill = $false; layoutFit = $true; layoutGameplay = $false; layoutStory = $false; fitCrop = 'original'; reactionPicture = 'faces'; reactionTop = 'left'
        lowChinWords = 'above'; cam = [ordered]@{ x = 0; y = 0; w = 0; h = 0 }; captions = $false; captionStyle = 'pop'; hook = $false; hookText = ''; rehookText = ''; focus = ''; highlightCount = 8; highlightSeconds = 45; aiPicks = $false; smartPicks = $true; editKit = $false }

    $cnStand = 'Tests/Web-Cancel-Standin.ps1'
    $cnS = $null
    try {
        $cnS = Start-CnServer "StandIn=Change-Clip.ps1>$cnStand;StandIn=Chat-Clip.ps1>$cnStand;StandIn=Convert-Clip.ps1>$cnStand" @{ CLIP_CANCEL_STANDIN_RECORD = $script:cnRecDir }
        $cnSess = Get-CnSession $cnS
        $cnJobs = @(
            @{ What = 'the Library''s change (Change-Clip.ps1)'; Path = '/api/library/change'; Body = @{ path = $cnFin; ask = 'make it shorter' }; Script = 'Change-Clip.ps1'; Result = $true },
            @{ What = 'the Library''s chat (Chat-Clip.ps1)'; Path = '/api/library/chat'; Body = @{ path = $cnFin; text = 'is this any good?' }; Script = 'Chat-Clip.ps1'; Result = $true },
            @{ What = 'Found clips'' make (Convert-Clip.ps1)'; Path = '/api/review/make'; Body = (& $cnFields @{ who = 'me' }); Script = 'Convert-Clip.ps1'; Result = $false },
            @{ What = 'Found clips'' format stills (Convert-Clip.ps1 -PreviewDir)'; Path = '/api/review/formats'; Body = @{ path = $cnFound; at = 3 }; Script = 'Convert-Clip.ps1'; Result = $false },
            @{ What = 'Found clips'' chat (Chat-Clip.ps1)'; Path = '/api/review/chat'; Body = (& $cnFields @{ text = 'is this any good?' }); Script = 'Chat-Clip.ps1'; Result = $true },
            @{ What = 'the Settings preview (Convert-Clip.ps1 -PreviewDir)'; Path = '/api/settings/preview'; Body = @{ settings = $cnSettings }; Script = 'Convert-Clip.ps1'; Result = $false }
        )
        foreach ($cj in $cnJobs) {
            Check "Cancel of $($cj.What): the script is given -StopFile, Cancel writes it, the script ends by itself (cancelled, exit 3) before the fallback's wait, the stop file is removed, and no ffmpeg or other child of it is left" {
                $j = Start-CnJob $cnS $cnSess $cj.Path $cj.Body
                Test-CnSame $j.Rec.standInFor $cj.Script 'the script the route started'
                $sf = [string]$j.Rec.stopFile; if (-not $sf -or -not $sf.EndsWith('.stop')) { throw "the stop file given: '$sf'" }
                if ($cj.Result -and $sf -cne "$([string]$j.Rec.resultFile).stop") { throw "the stop file '$sf' is not beside the result file '$($j.Rec.resultFile)'" }
                if (-not @($j.Kids | Where-Object { $_ -match "^ffmpeg(\.exe)? $($j.Rec.ffmpegPid)$" }).Count) { throw "its ffmpeg is not among its children before the cancel: $($j.Kids -join ', ')" }
                $c = Stop-CnJob $cnS $cnSess $j
                Test-CnSame $c.View.State 'cancelled' 'State'; Test-CnSame $c.View.ExitCode 3 'ExitCode (3: the script answered cancelled itself)'
                if ($c.Ms -ge 8000) { throw "the cancel took $($c.Ms) ms: the fallback's wait ran out" }
                if (-not (Test-Path -LiteralPath (Join-Path $script:cnRecDir "$($j.Pid).stopped"))) { throw 'the stand-in never saw its stop file' }
                if (Test-Path -LiteralPath $sf) { throw 'the stop file was left behind' }
                Test-CnNothingLeft $j
                [void]$script:cnTimes.Add("$($cj.Path): $($c.Ms) ms")
            }
        }
        Check 'the server''s log names each cancel and has no error' {
            $lg = [IO.File]::ReadAllText($cnS.Log)
            foreach ($k in 'library.change', 'library.chat', 'review.make', 'review.formats', 'review.chat', 'settings.preview') { if (-not $lg.Contains("cancelled job $k")) { throw "the log has no 'cancelled job $k'" } }
            if ($lg -match 'error answering (GET|POST) /api') { throw "server errors: $(([regex]::Matches($lg, 'error answering [^\r\n]+') | ForEach-Object { $_.Value }) -join ' | ')" }
        }
    } finally { Stop-CnServer $cnS }

    # ---------- the fallback ----------
    $cnS2 = $null
    try {
        $cnS2 = Start-CnServer "StandIn=Change-Clip.ps1>$cnStand;StandIn=Chat-Clip.ps1>Tests/Web-Cancel-Standin-NoStop.ps1" @{ CLIP_CANCEL_STANDIN_RECORD = $script:cnRecDir; CLIP_CANCEL_STANDIN_DEAF = '1' }
        $cnSess2 = Get-CnSession $cnS2
        Check 'a script that does not stop by itself (it ignores its stop file) is given the wait, then its whole process tree is ended: no ffmpeg or other child of it is left' {
            $j = Start-CnJob $cnS2 $cnSess2 '/api/library/change' @{ path = $cnFin; ask = 'make it shorter' }
            if (-not ([string]$j.Rec.stopFile).EndsWith('.stop')) { throw 'it was given no stop file' }
            $c = Stop-CnJob $cnS2 $cnSess2 $j
            Test-CnSame $c.View.State 'cancelled' 'State'; if ($c.View.ExitCode -eq 3) { throw 'it answered cancelled itself: it was meant to ignore the stop file' }
            if ($c.Ms -lt 7500) { throw "the tree was ended after $($c.Ms) ms: before the stop file had its time (8 s)" }
            if (Test-Path -LiteralPath (Join-Path $script:cnRecDir "$($j.Pid).stopped")) { throw 'the deaf stand-in says it stopped itself' }
            if (Test-Path -LiteralPath ([string]$j.Rec.stopFile)) { throw 'the stop file was left behind' }
            Test-CnNothingLeft $j
            [void]$script:cnTimes.Add("fallback after the wait: $($c.Ms) ms")
        }
        Check 'a script that takes no -StopFile is given none, and Cancel ends its whole process tree at once: no ffmpeg or other child of it is left' {
            $j = Start-CnJob $cnS2 $cnSess2 '/api/library/chat' @{ path = $cnFin; text = 'is this any good?' }
            if (@($j.Rec.args) -contains '-StopFile') { throw "it was given -StopFile: $($j.Rec.args -join ' ')" }
            $c = Stop-CnJob $cnS2 $cnSess2 $j
            Test-CnSame $c.View.State 'cancelled' 'State'
            if ($c.Ms -ge 7500) { throw "the cancel took $($c.Ms) ms: it waited for a stop file it never gave" }
            Test-CnNothingLeft $j
            [void]$script:cnTimes.Add("no stop file: $($c.Ms) ms")
        }
    } finally { Stop-CnServer $cnS2 }
    if ($script:cnTimes.Count) { Write-Output "  measured: $($script:cnTimes -join '; ')" }
}
Remove-Item -LiteralPath $cnTmp -Recurse -Force -ErrorAction SilentlyContinue
if ($wsAlone) { Write-Output ''; Write-Output "$($script:pass) passed, $($script:fail) failed$(if ($script:skipNotes.Count) { ". SKIPPED: $($script:skipNotes.Count)" })"; exit $(if ($script:fail) { 1 } else { 0 }) }
