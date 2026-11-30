# The Found clips page as a web page (Routes\review.ps1, Web\pages\review): run for real, under Windows PowerShell 5.1 and PowerShell 7.
# Two servers: one on the fresh test recordings (READ ONLY: only GETs and the format stills job, which writes to the temp folder), and one on a scratch copy built here
# from a tiny made-up recording (two streams, three clips), where every action and job is run and read back. Every server has its own instance name and its own
# settings.json, seen-clips.json and log. Claude is never called: the servers run with the app's own stand-in seam (CLIP_CLAUDE_EXE pointing at no file, CLIP_CLAUDE_DRYRUN
# set) and a settings.json whose AI is "your Claude login", so Chat-Clip.ps1 and Make-AiCut.ps1 find no Claude and say so. CapCut is never opened: LOCALAPPDATA points at
# an empty temp folder, so the engine's Send-ClipToCapCut finds no CapCut. A clip is made (Convert-Clip.ps1) only from the made-up recording.
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Review-Tests.ps1      (or the same with pwsh)
#     $env:CLIPSTUDIO_REVIEW_SCRATCH  where the made-up recordings are built (default: a new temp folder)      -NoMake skips the make-clip job (it encodes)
# ASCII-only source.
param([switch]$NoMake, [switch]$NoProbe)
$rvAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($rvAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Found clips page as a web page (PowerShell $($PSVersionTable.PSVersion)):"

$rvFresh = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$rvServer = Join-Path $root 'Serve-ClipStudio.ps1'
$rvTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-review-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $rvTmp)
$rvScratch = $(if ($env:CLIPSTUDIO_REVIEW_SCRATCH) { $env:CLIPSTUDIO_REVIEW_SCRATCH } else { Join-Path $rvTmp 'recs' })
$rvNotes = New-Object Collections.ArrayList
$rvInv = [Globalization.CultureInfo]::InvariantCulture
# Does Convert-Clip.ps1 (the format stills and Make clip) load under this PowerShell? Under 5.1 it always has. Under 7 it has since branch mac's Image.ps1 (22523b1,
# merged into one): before that Reaction-Picture.ps1 compiled C# against System.Drawing, which .NET moved out (error CS1069). The flag is MEASURED, not assumed: the
# picture code is loaded in a child of this PowerShell, as Convert-Clip.ps1 loads it. A host where it does not load keeps the honest failed-job checks.
$rvConvertRuns = ($PSVersionTable.PSVersion.Major -lt 6)
if (-not $rvConvertRuns) { $rvLoad = @(& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -Command "`$ErrorActionPreference = 'Stop'; . '$(Join-Path $root 'Common.ps1')'; . '$(Join-Path $root 'Reaction-Picture.ps1')'; 'picture code loaded'" 2>&1); $rvConvertRuns = ((@($rvLoad) -join ' ') -match 'picture code loaded') }

# ---------- the frame of Tests\Web-Shell-Tests.ps1: a raw HTTP request, a server, a session, a guarded POST ----------
function Invoke-WsRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [int]$TimeoutMs = 120000) {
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
# The server, with the stand-ins in its environment (no Claude, no CapCut) and a settings.json whose AI is "your Claude login".
# The make job's last word is { Said, Tip, Made } as JSON (Routes\review.ps1 Get-RvEndWord); plain words are read as Said
function Get-RvEndSaid($v) { $p = [string]$v.Progress; if ($p.StartsWith('{')) { return ($p | ConvertFrom-Json) }; return [pscustomobject]@{ Said = $p; Tip = ''; Made = '' } }
function Get-LbRelRv([string]$full) { return ($full.Substring(([IO.Path]::GetFullPath($rvScratch).TrimEnd('\', '/')).Length + 1) -replace '\\', '/') }
function Start-RvServer([string]$Recs, [string[]]$More = @()) {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $rvTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{"ai":{"pilot":{"kind":"claude-login"}}}')
    $seen = Join-Path $rvTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $rvTmp "log-$tag.log"
    $lad = Join-Path $rvTmp 'localappdata'; [void](New-Item -ItemType Directory -Force $lad)
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['CLIP_FILEOPS_STUB'] = (Join-Path $rvTmp 'fileops.log'); $psi.EnvironmentVariables['CLIP_CLAUDE_EXE'] = (Join-Path $rvTmp 'no-claude-here.exe'); $psi.EnvironmentVariables['CLIP_CLAUDE_DRYRUN'] = (Join-Path $rvTmp 'claude-dry.json'); $psi.EnvironmentVariables['LOCALAPPDATA'] = $lad
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $rvServer, '-PrintUrl', '-Recordings', $Recs, '-Instance', "rvtest-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result; if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Settings = $set; Seen = $seen; Log = $log; Recs = $Recs }
}
function Stop-RvServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Get-RvSession($s) {
    $r = Invoke-WsRaw $s.Port ('/?t=' + $s.Token)
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-RvPost($s, $sess, [string]$Path, $Body, [string[]]$Drop = @(), [string]$Raw = $null) {
    $h = @{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Drop) { $h.Remove($k) }
    $json = $(if ($PSBoundParameters.ContainsKey('Raw')) { $Raw } else { ConvertTo-Json -InputObject $Body -Compress -Depth 6 })
    return (Invoke-WsRaw $s.Port $Path $h 'POST' '' $json)
}
function Get-RvJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }
function Wait-RvJob($s, [string]$Id, [int]$Seconds = 600) {
    $until = (Get-Date).AddSeconds($Seconds)
    do { $v = Get-RvJson $s "/api/jobs/status?id=$Id"; if ($v.State -ne 'running') { return $v }; Start-Sleep -Milliseconds 700 } while ((Get-Date) -lt $until)
    throw "job $Id still running after $Seconds s"
}
function Test-RvSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Read-RvRecord([string]$Dir, [string]$Base) { $f = Join-Path $Dir 'clips.json'; if (-not (Test-Path -LiteralPath $f)) { return $null }; return (@((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $Base } | Select-Object -First 1) }
function Get-RvFiles([string]$Dir, [string[]]$Ext) { return @(Get-ChildItem -LiteralPath $Dir -Recurse -File | Where-Object { $Ext -contains $_.Extension.ToLower() }) }
function Get-RvProbeDur([string]$File) { $ff = Get-ClipFfmpeg; $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-i', $File) 'Normal'; $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)'); if ($m.Success) { return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, $rvInv) }; return 0.0 }

# The engine, in this test process, to say what the route must give (Common.ps1's Get-FoundClipFiles, Get-ClipSettings, Get-AudioTrackCount, Get-ClipFfmpeg ...).
$rvWasRecs = $env:CLIPSTUDIO_RECORDINGS
. (Join-Path $root 'Common.ps1')

# ---------- the files ----------
$rvFiles = @('Routes\review.ps1', 'Review-Model.ps1', 'Extend-FoundClip.ps1', 'Web\pages\review\page.js', 'Web\pages\review\page.css', 'Web\test\review-probe.js', 'Tests\Web-Review-Tests.ps1')
Check 'the page''s files are there, ASCII only, with LF line endings in what is committed; no script builds HTML from text; no outside address' {
    foreach ($f in $rvFiles) {
        $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }
        $b = [IO.File]::ReadAllBytes($p); foreach ($x in $b) { if ($x -gt 127) { throw "$f has a byte over 127" } }
        if ([Array]::IndexOf($b, [byte]13) -ge 0) { throw "$f has a CR (its line endings are LF)" }
        $x = [IO.File]::ReadAllText($p)
        if ($f.EndsWith('.js')) { foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(') { if ($x.Contains($bad)) { throw "$f uses $bad" } } }
        if ($f -notlike 'Tests*' -and $x -match 'https?://(?!www\.w3\.org/2000/svg)') { throw "$f names an outside address" }
    }
}
Check 'the route file, the Found clips model and the +15 s script make no Windows-only call and have no generic "run this" (the shell test''s word lists), and every rule in page.css is scoped under #page-review' {
    foreach ($rf in 'Routes\review.ps1', 'Review-Model.ps1', 'Extend-FoundClip.ps1') {
        $x = [IO.File]::ReadAllText((Join-Path $root $rf))
        foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'iex ', 'ScriptBlock]::Create', 'Add-Type', 'VisualBasic', '$env:APPDATA', '$env:LOCALAPPDATA', '$env:WINDIR', 'explorer.exe', 'ffmpeg.exe', 'ffprobe.exe') { if ($x.Contains($bad)) { throw "$rf uses $bad" } }
        if ($x -match "'[A-Za-z]:\\") { throw "a drive path is written into $rf" }
    }
    $css = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\review\page.css')) -replace '/\*[\s\S]*?\*/', ''
    foreach ($m in [regex]::Matches($css, '(?m)^([^{}@]+)\{')) { foreach ($sel in $m.Groups[1].Value.Split(',')) { $t = $sel.Trim(); if ($t -and $t -notmatch '^#(page-review|rv-)') { throw "page.css rule '$t' is not scoped to the page" } } }
    if ($css -match '#[0-9A-Fa-f]{3,8}\b(?![\w-]*\s*\{)' -and $css -match ':\s*#[0-9A-Fa-f]{3,8}') { throw 'page.css types a colour of its own' }
}
Check 'a fresh copy has no settings.json: the Found clips model reads the settings without an error line (errors.log is the engine''s, and a missing settings file is the normal first start: M17 item 5, M20); a broken one is still said' {
    $rvNs = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-rv-nosettings-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $rvNs)
    try {
        $code = "`$ErrorActionPreference = 'Stop'; . '$((Join-Path $root 'Common.ps1') -replace "'", "''")'; . '$((Join-Path $root 'Review-Model.ps1') -replace "'", "''")'; `$script:rvN = 0; function Add-SilentError(`$e) { `$script:rvN++ }; " +
            "`$script:SettingsFile = '$((Join-Path $rvNs 'settings.json') -replace "'", "''")'; `$s = Get-RvSettings; 'MISSING ' + `$script:rvN + ' ' + [bool](`$s.PSObject.Properties['layoutHook']) + ' ' + (`$null -eq `$s.layoutHook); " +
            "[IO.File]::WriteAllText(`$script:SettingsFile, '{ not json'); [void](Get-RvSettings); 'BROKEN ' + `$script:rvN"
        $o = (@(& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -Command $code 2>&1) | ForEach-Object { [string]$_ }) -join ' | '
        if ($o -notmatch 'MISSING 0 True True') { throw "no settings file: $o" }
        if ($o -notmatch 'BROKEN [1-9]') { throw "a broken settings file is no longer said: $o" }
    } finally { Remove-Item -LiteralPath $rvNs -Recurse -Force -ErrorAction SilentlyContinue } }
Check 'every block the route had COPIED FROM Clip-Review.ps1 has its home in the engine: none is left in the route, each is a Review-Model.ps1 function the route calls, +15 s is Extend-FoundClip.ps1' {
    $x = [IO.File]::ReadAllText((Join-Path $root 'Routes\review.ps1')); $m = [IO.File]::ReadAllText((Join-Path $root 'Review-Model.ps1'))
    if ($x.Contains('COPIED FROM')) { throw 'a copied block is still in the route' }
    $moved = 'Read-RvMeta', 'Get-RvMadeFiles', 'Format-RvTime', 'Get-RvRecLabel', 'Get-RvPayoffText', 'Get-RvSeconds', 'Save-RvFields', 'Get-RvThumb', 'Get-RvChatItems', 'New-RvSoloCopy',
        'Send-RvToPost', 'Send-RvToCapCut', 'Remove-RvFoundClip', 'Add-RvChatNote', 'Set-RvFormFromChat', 'Get-RvMakePlan', 'Complete-RvMake', 'Get-RvFormatArgs', 'New-RvChatRequest', 'Get-RvPage', 'Test-RvExtend'
    foreach ($fn in $moved) { if ($m -notmatch "(?m)^function $fn\b") { throw "Review-Model.ps1 has no $fn" }; if ($x -match "(?m)^\s*function $fn\b") { throw "the route still defines $fn" } }
    foreach ($fn in 'Get-RvPage', 'Get-RvThumb', 'New-RvSoloCopy', 'Send-RvToPost', 'Send-RvToCapCut', 'Remove-RvFoundClip', 'Add-RvChatNote', 'Set-RvFormFromChat', 'Get-RvMakePlan', 'Complete-RvMake', 'Get-RvFormatArgs', 'New-RvChatRequest', 'Test-RvExtend') { if (-not $x.Contains($fn)) { throw "the route does not call $fn" } }
    if (-not $x.Contains("Start-ClipJobChild 'Extend-FoundClip.ps1'")) { throw 'the route does not run Extend-FoundClip.ps1' }
}
Check 'one copy of the chat: Found clips reads, keeps and adds to the chat through Chat-Model.ps1 (Get-ClipChatFile, Read-ClipChat, Add-ClipChatNote), the Library''s own; Review-Model.ps1 has no chat file rule or reader of its own' {
    $m = [IO.File]::ReadAllText((Join-Path $root 'Review-Model.ps1'))
    foreach ($fn in 'Get-ClipChatFile', 'Read-ClipChat', 'Add-ClipChatNote') { if (-not $m.Contains($fn)) { throw "Review-Model.ps1 does not call $fn" } }
    if ($m -match "(?m)^function Read-RvChat\b") { throw 'Review-Model.ps1 still has its own reader (Read-RvChat)' }
    if ($m.Contains("'clip-chat'")) { throw 'Review-Model.ps1 still names the chat folder itself' }
    & { . (Join-Path $root 'Review-Model.ps1'); $rc = [pscustomobject]@{ Base = '2026-11-01 10-00-00 highlight 01 at 0-00-20' }; Test-RvSame (Get-RvChatFile $rc) (Get-ClipChatFile $rc.Base) 'the chat file' }
}
Check 'M30: he reads "Key moment", never "Payoff"; the saved name stays payoff (the form''s field and the clip''s record keep the key, or every clip he made stops reading)' {
    & { . (Join-Path $root 'Review-Model.ps1')
        Test-RvSame (Get-RvPayoffText 12.34) 'Key moment at 0:12. Opening cut: about 20 s' 'the line beside the button'; Test-RvSame (Get-RvPayoffText 7) 'Key moment at 0:07: too early, no room for a build-up' 'the line, too early'
        $f = Get-RvFields ([pscustomobject]@{ title = 'x'; story = ''; rehook = ''; payoff = 12.34; formats = @('fit') }); Test-RvSame (@($f.Keys | Where-Object { $_ -eq 'payoff' }).Count) 1 'the field is still called payoff'; Test-RvSame $f.payoff 12.3 'payoff' }
    $m = [IO.File]::ReadAllText((Join-Path $root 'Review-Model.ps1')); if (-not $m.Contains('payoff = $Fields.payoff;')) { throw 'Save-RvFields no longer writes the record''s payoff' }; if ($m -cmatch '"Payoff (at|set|is)|with Payoff is here') { throw 'a sentence he reads still says Payoff' }
}

# ---------- the fresh recordings: read only ----------
if (-not (Test-Path -LiteralPath $rvFresh)) { Skip "the reading checks (the test recordings folder $rvFresh is not on this machine)" }
else {
    $fs = $null
    try {
        $fs = Start-RvServer $rvFresh
        $env:CLIPSTUDIO_RECORDINGS = $rvFresh; $script:SettingsFile = $fs.Settings
        $found = @(Get-FoundClipFiles); $set = Get-ClipSettings
        $d = Get-RvJson $fs '/api/review'
        Check 'GET /api/review is the engine''s Get-RvPage (Review-Model.ps1, called in this test process): the same head line, rows and chosen clip' {
            . (Join-Path $root 'Review-Model.ps1')
            $e = Get-RvPage '' '' ''
            Test-RvSame $d.Head $e.Head 'Head'; Test-RvSame @($d.Rows).Count @($e.Rows).Count 'rows'
            for ($i = 0; $i -lt @($e.Rows).Count; $i++) { foreach ($k in 'Rel', 'Title', 'Sub', 'Status', 'StatusLabel') { Test-RvSame $d.Rows[$i].$k $e.Rows[$i].$k "row $i $k" } }
            foreach ($k in 'Rel', 'Title', 'Story', 'Rehook', 'Payoff', 'PayoffText', 'Info', 'Why', 'HookNote', 'PayoffNote', 'MadeCount', 'HasTracks') { Test-RvSame $d.Clip.$k $e.Clip.$k "Clip.$k" }
            Test-RvSame (@($d.Clip.Versions | ForEach-Object { $_.Rel }) -join '|') (@($e.Clip.Versions | ForEach-Object { $_.Rel }) -join '|') 'versions'
        }
        Check "GET /api/review lists exactly Get-FoundClipFiles' clips, each with its record's headline (else the song's name), its rank, where it was found and its state; the head line and the stream's date" {
            Test-RvSame @($d.Rows).Count $found.Count 'rows'
            $recs = @($found | ForEach-Object { ([regex]::Match($_.BaseName, '^(.+) highlight')).Groups[1].Value } | Sort-Object -Unique -Descending)
            Test-RvSame $d.Head "Found clips [$($found.Count)], stream 1 of $($recs.Count)" 'Head'
            Test-RvSame $d.RecLabel ([DateTime]::ParseExact($recs[0], 'yyyy-MM-dd HH-mm-ss', $rvInv).ToString('ddd d MMM, h:mm tt', $rvInv)) 'RecLabel'
            for ($i = 0; $i -lt $found.Count; $i++) {
                $f = $found[$i]; $row = $d.Rows[$i]; $m = Read-RvRecord $f.DirectoryName $f.BaseName
                Test-RvSame $row.Base $f.BaseName "row $i Base"
                Test-RvSame $row.Rank ([int]([regex]::Match($f.BaseName, ' highlight (\d+) at ')).Groups[1].Value) "row $i Rank"
                $song = ''; foreach ($sg in @($m.moment.song, $m.song)) { if ($sg -and ([string]$sg.title).Trim() -and -not $song) { $song = ([string]$sg.title).Trim() } }
                $want = $(if (([string]$m.title).Trim()) { ([string]$m.title).Trim() } elseif ($song) { $song } else { "Clip $($row.Rank)" })
                Test-RvSame $row.Title $want "row $i Title"; Test-RvSame $row.Status ([string]$m.status) "row $i Status"
                if ($row.Sub -notmatch "^Clip $($row.Rank): \w{3} \d{1,2} \w{3} stream, at \d+:\d\d$") { throw "row $i Sub '$($row.Sub)'" }
                if (([string]$row.Sub + $row.Title + $d.Head) -match [char]0xB7) { throw 'a middle dot is shown' }
            }
        }
        Check 'the chosen clip, for every clip: headline, story (else the reason), re-hook (else the settings'' line), payoff, formats (else the settings'' layouts), separate tracks, versions made, and the Info, Why and note lines with their whole sentences as tooltips' {
            foreach ($f in $found) {
                $rel = 'Highlights/' + (Split-Path $f.DirectoryName -Leaf) + '/' + $f.Name
                $c = (Get-RvJson $fs ('/api/review?clip=' + [Uri]::EscapeDataString($rel))).Clip; $m = Read-RvRecord $f.DirectoryName $f.BaseName
                Test-RvSame $c.Rel $rel 'Rel'; Test-RvSame $c.Title ([string]$m.title) 'Title'
                Test-RvSame $c.Story $(if ($m.story) { [string]$m.story } elseif ($m.reason) { [string]$m.reason } else { '' }) 'Story'
                Test-RvSame $c.Rehook $(if ($m.rehook) { [string]$m.rehook } elseif ($set.PSObject.Properties['rehookText'] -and $set.rehookText) { [string]$set.rehookText } else { '' }) 'Rehook'
                if ($null -ne $m.payoff) { Test-RvSame $c.Payoff ([Math]::Round([double]$m.payoff, 1)) "Payoff of $($f.Name)" }
                $wantF = $(if ($m.formats) { @($m.formats) } else { @('gameplay', 'fill', 'fit', 'hook', 'story' | Where-Object { [bool]$set.(@{ hook = 'layoutHook'; gameplay = 'layoutGameplay'; story = 'layoutStory'; fill = 'layoutFill'; fit = 'layoutFit' }[$_]) }) })
                Test-RvSame (@($c.Formats) -join ',') ($wantF -join ',') 'Formats'
                Test-RvSame $c.HasTracks ((Get-AudioTrackCount $f.FullName) -ge 3) 'HasTracks'
                $made = @(Get-MadeClipFiles | Where-Object { $_.BaseName.StartsWith($f.BaseName + ' ') -and $_.DirectoryName -eq (Join-Path $f.DirectoryName 'Formatted') })
                Test-RvSame (@($c.Versions).Count) ($made.Count + 1) 'versions (raw + made)'; Test-RvSame $c.Versions[0].Name "Before it's made" 'first version'
                Test-RvSame $c.MadeCount $made.Count 'MadeCount'
                Test-RvSame $c.NeedsHeadline ([bool]($m.needsHeadline -and -not ([string]$m.title).Trim())) 'NeedsHeadline'
                if ($m.hookNote) { Test-RvSame $c.HookNote ([string]$m.hookNote).Trim() 'HookNote (whole, a record)' }; if ($m.payoffNote) { Test-RvSame $c.PayoffNote ([string]$m.payoffNote).Trim() 'PayoffNote (whole, a record)' }
                foreach ($t in $c.Info, $c.NeedsText) { if (@(([string]$t -split '\s+') | Where-Object { $_ }).Count -gt 12) { throw "shown text over 12 words: $t" } }
                if ($c.Info -notmatch "^\w{3} \d{1,2} \w{3} stream, at \d+:\d\d\. Ranked $($c.Rank)\.$") { throw "Info '$($c.Info)'" }
            }
        }
        Check 'every stream at once (rec=all) and a recording with no clips (want=) are said in the head line and the status note; the stepper says what it can do' {
            $a = Get-RvJson $fs '/api/review?rec=all'; if ($a.Head -notmatch '^Found clips \[\d+\], \d+ streams?$') { throw "Head '$($a.Head)'" }; Test-RvSame $a.RecLabel 'All streams' 'label'; Test-RvSame $a.CanAll $false 'CanAll'; Test-RvSame $a.CanOlder $true 'CanOlder'
            $w = Get-RvJson $fs '/api/review?want=2020-01-01%2010-00-00'; if ($w.Note -notmatch '^No clips yet for Wed 1 Jan, 10:00 AM') { throw "Note '$($w.Note)'" }; if (-not $w.NoteTip) { throw 'no tooltip' }
        }
        $rel1 = $d.Clip.Rel
        Check 'a found clip is served with Range (206), its list still is a JPEG, and a path that is not a found clip is refused on every reading route (404)' {
            $r = Invoke-WsRaw $fs.Port ('/api/review/clip?path=' + [Uri]::EscapeDataString($rel1)) @{ 'X-Clip-Token' = $fs.Token; Range = 'bytes=0-99' }
            Test-RvSame $r.Status 206 'clip range'; Test-RvSame $r.Body.Length 100 'bytes'
            $r = Invoke-WsRaw $fs.Port ('/api/review/thumb?path=' + [Uri]::EscapeDataString($rel1)) @{ 'X-Clip-Token' = $fs.Token }
            Test-RvSame $r.Status 200 'thumb'; if ($r.Body[0] -ne 0xFF -or $r.Body[1] -ne 0xD8) { throw 'the still is not a JPEG' }
            $made = @($d.Clip.Versions | Where-Object { $_.Made })[0]
            foreach ($bad in @('Highlights/../2026-10-17 22-19-16.mkv', '../x.mp4', $(if ($made) { $made.Rel } else { 'Highlights/x.mp4' }), 'C:/Windows/win.ini', '')) {
                foreach ($route in '/api/review/clip', '/api/review/thumb', '/api/review/chat') { $r = Invoke-WsRaw $fs.Port ($route + '?path=' + [Uri]::EscapeDataString($bad)) @{ 'X-Clip-Token' = $fs.Token }; if ($r.Status -ne 404) { throw "$route '$bad' answered $($r.Status)" } }
            }
            $r = Invoke-WsRaw $fs.Port ('/api/review/clip?path=' + [Uri]::EscapeDataString($rel1)); if ($r.Status -ne 403) { throw "no token answered $($r.Status)" }
        }
        Check 'the format stills job (Convert-Clip.ps1 -PreviewDir) runs on a found clip and its stills are served; a second start replaces the first (as today)' {
            $sess = Get-RvSession $fs
            $r = Invoke-RvPost $fs $sess '/api/review/formats' @{ path = $rel1; at = 20 }; Test-RvSame $r.Status 200 "start: $($r.Text)"; $id = ($r.Text | ConvertFrom-Json).data.JobId
            Start-Sleep -Milliseconds 800
            $r = Invoke-RvPost $fs $sess '/api/review/formats' @{ path = $rel1; at = 21 }; Test-RvSame $r.Status 200 "second start: $($r.Text)"; $id2 = ($r.Text | ConvertFrom-Json).data.JobId
            $v1 = Get-RvJson $fs "/api/jobs/status?id=$id"; Test-RvSame $v1.State 'cancelled' 'the first after the second started'
            $v = Wait-RvJob $fs $id2 240
            $got = @('gameplay', 'fill', 'fit', 'hook', 'story' | Where-Object { (Invoke-WsRaw $fs.Port ("/api/review/format?path=$([Uri]::EscapeDataString($rel1))&layout=$_") @{ 'X-Clip-Token' = $fs.Token }).Status -eq 200 })
            if ($rvConvertRuns) {
                Test-RvSame $v.State 'done' 'the second'; if (-not $got.Count) { throw 'no format still is served' }
                [void]$rvNotes.Add("format stills made on the fresh clip: $($got -join ', ') in $($v.Seconds) s")
            } else {
                Test-RvSame $v.State 'failed' 'the second, under PowerShell 7 (Convert-Clip.ps1 does not load)'; Test-RvSame $v.ExitCode 1 'its exit code'
                [void]$rvNotes.Add("format stills under PowerShell 7: the job failed (exit $($v.ExitCode)) as Convert-Clip.ps1 does not load; the tiles stay plain")
            }
            $r = Invoke-WsRaw $fs.Port ("/api/review/format?path=$([Uri]::EscapeDataString($rel1))&layout=../x") @{ 'X-Clip-Token' = $fs.Token }; Test-RvSame $r.Status 404 'a bad layout'
            if (Test-Path -LiteralPath (Join-Path $rvFresh 'Highlights\2026-10-17 22-19-16\clips.json.tmp')) { throw 'something was written beside the fresh recordings' }
        }
    } finally { Stop-RvServer $fs; $env:CLIPSTUDIO_RECORDINGS = $rvWasRecs }
}

# ---------- the scratch copy: a made-up recording, where everything is changed ----------
$ff = Get-ClipFfmpeg
if (-not $ff) { Skip 'the changing checks (no ffmpeg to make the made-up recording)' }
else {
    # Two streams: A (60 s, picture and THREE sound tracks: the mix, a mic, the game) with two found clips cut from it; B (newer, 30 s, one sound track) with one.
    $recA = '2026-11-01 10-00-00'; $recB = '2026-11-02 09-00-00'
    if (Test-Path -LiteralPath $rvScratch) { Remove-Item -LiteralPath $rvScratch -Recurse -Force }
    $hA = Join-Path (Join-Path $rvScratch 'Highlights') $recA; $hB = Join-Path (Join-Path $rvScratch 'Highlights') $recB
    [void](New-Item -ItemType Directory -Force $hA); [void](New-Item -ItemType Directory -Force $hB)
    $mkA = Join-Path $rvScratch "$recA.mkv"; $mkB = Join-Path $rvScratch "$recB.mkv"
    [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=640x360:r=30:d=60', '-f', 'lavfi', '-i', 'sine=f=330:d=60', '-f', 'lavfi', '-i', 'sine=f=550:d=60', '-f', 'lavfi', '-i', 'sine=f=880:d=60',
        '-map', '0:v', '-map', '1:a', '-map', '2:a', '-map', '3:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '30', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '64k', $mkA) 'Normal')
    [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=640x360:r=30:d=30', '-f', 'lavfi', '-i', 'sine=f=440:d=30', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '30', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '64k', $mkB) 'Normal')
    $c1 = Join-Path $hA "$recA highlight 01 at 0-00-20.mp4"; $c2 = Join-Path $hA "$recA highlight 02 at 0-00-40.mp4"; $c3 = Join-Path $hB "$recB highlight 01 at 0-00-05.mp4"
    [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '20', '-i', $mkA, '-t', '20', '-map', '0', '-c', 'copy', '-movflags', '+faststart', $c1) 'Normal')
    [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '40', '-i', $mkA, '-t', '12', '-map', '0', '-c', 'copy', '-movflags', '+faststart', $c2) 'Normal')
    [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '5', '-i', $mkB, '-t', '15', '-map', '0', '-c', 'copy', '-movflags', '+faststart', $c3) 'Normal')
    $b1 = [IO.Path]::GetFileNameWithoutExtension($c1); $b2 = [IO.Path]::GetFileNameWithoutExtension($c2); $b3 = [IO.Path]::GetFileNameWithoutExtension($c3)
    [IO.File]::WriteAllText((Join-Path $hA 'clips.json'), (ConvertTo-Json -Depth 6 @(
        [ordered]@{ clip = $b1; title = ''; why = 'A made-up moment for the tests: the tone changes and talk follows, said in more than twelve words on purpose.'; hookNote = 'Not written.'; payoffNote = 'The tone ends at 0:10.'; payoff = 10; needsHeadline = $true; song = [ordered]@{ title = 'Test Tone' } },
        [ordered]@{ clip = $b2; title = 'Second clip headline'; payoff = 6; formats = @('fit') })))
    # a found clip is made only when it has a record (Clip-Record.ps1 Test-ClipMakeAllowed); the finder gives one, here the engine's own New-ClipRecord does
    . (Join-Path $root 'Clip-Record.ps1')
    $env:CLIPSTUDIO_RECORDINGS = $rvScratch
    foreach ($b in $b1, $b2) { [void](New-ClipRecord (Join-Path $hA 'clips.json') $b 'new' $recA) }
    $env:CLIPSTUDIO_RECORDINGS = $rvWasRecs
    $rA1 = "Highlights/$recA/$b1.mp4"; $rA2 = "Highlights/$recA/$b2.mp4"; $rB1 = "Highlights/$recB/$b3.mp4"
    [void]$rvNotes.Add("made-up recordings in $rvScratch")
    $ss = $null
    try {
        $ss = Start-RvServer $rvScratch @('-TestHooks')
        $env:CLIPSTUDIO_RECORDINGS = $rvScratch; $script:SettingsFile = $ss.Settings
        $sess = Get-RvSession $ss
        # Claude must be unreachable for the chat and AI jobs: no key in any scope, and the app's own settings (which a child script reads) not naming a keyed AI
        $rvKey = @('Process', 'User', 'Machine' | Where-Object { [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', $_) -or [Environment]::GetEnvironmentVariable('CLIPSTUDIO_PILOT_KEY', $_) })
        $rvAppAi = $null; try { $rvAppAi = (Get-Content (Join-Path $root 'settings.json') -Raw | ConvertFrom-Json).ai } catch { }
        $rvNoClaude = (-not $rvKey.Count) -and (-not $rvAppAi -or -not $rvAppAi.pilot -or [string]$rvAppAi.pilot.kind -eq 'claude-login')
        function Get-Fields([string]$Rel, [hashtable]$Change = @{}) { $o = @{ path = $Rel; title = ''; story = ''; rehook = ''; payoff = 10; formats = @('fit') }; foreach ($k in $Change.Keys) { $o[$k] = $Change[$k] }; return $o }
        function Get-LogText { if (Test-Path -LiteralPath $ss.Log) { return [IO.File]::ReadAllText($ss.Log) }; return '' }

        Check 'the stream shown first is the newest with a clip not yet dealt with; the stepper goes to the older one and to All' {
            $d = Get-RvJson $ss '/api/review'; Test-RvSame $d.Rec $recB 'first stream'; Test-RvSame $d.Head 'Found clips [1], stream 1 of 2' 'Head'; Test-RvSame $d.CanNewer $false 'CanNewer'; Test-RvSame $d.CanOlder $true 'CanOlder'
            $o = Get-RvJson $ss ('/api/review?rec=' + [Uri]::EscapeDataString($recA)); Test-RvSame $o.Head 'Found clips [2], stream 2 of 2' 'older'; Test-RvSame $o.CanNewer $true 'CanNewer'
            $a = Get-RvJson $ss '/api/review?rec=all'; Test-RvSame $a.Head 'Found clips [3], 2 streams' 'all'
            Test-RvSame $o.Rows[0].Title 'Test Tone' 'the song name stands for a missing headline'; Test-RvSame $o.Rows[1].Title 'Second clip headline' 'a written headline'
            Test-RvSame $o.Clip.HasTracks $true 'three tracks'; Test-RvSame (Get-RvJson $ss ('/api/review?clip=' + [Uri]::EscapeDataString($rB1))).Clip.HasTracks $false 'one track'
            if ($o.Clip.Why -notlike 'A made-up moment*twelve words on purpose.' -or $o.Clip.WhyTip) { throw "Why '$($o.Clip.Why)' / '$($o.Clip.WhyTip)'" }
        }
        Check 'every action is a guarded POST: refused without the form token and without Origin (403), the record unchanged' {
            $before = [IO.File]::ReadAllText((Join-Path $hA 'clips.json'))
            foreach ($a in 'save', 'payoff', 'caption-from', 'hear', 'skip', 'delete', 'ready', 'capcut', 'earlier', 'later', 'chat-clear', 'chat-plan', 'chat-note', 'make', 'formats', 'chat') {
                $b = Get-Fields $rA1 @{ at = 5; who = 'me'; text = 'x'; plan = '{}'; version = '' }
                $r = Invoke-RvPost $ss $sess "/api/review/$a" $b -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "$a without the form token answered $($r.Status)" }
                $r = Invoke-RvPost $ss $sess "/api/review/$a" $b -Drop @('Origin'); if ($r.Status -ne 403) { throw "$a without Origin answered $($r.Status)" }
                $r = Invoke-WsRaw $ss.Port "/api/review/$a" @{ 'X-Clip-Token' = $ss.Token }; if ($r.Status -ne 404) { throw "GET $a answered $($r.Status)" }
            }
            if ([IO.File]::ReadAllText((Join-Path $hA 'clips.json')) -ne $before) { throw 'the record changed' }
        }
        Check 'every action refuses what is not a found clip (404) and bad fields (400): a made-up path, a folder escape, a wrong type, too long a headline, a payoff out of range, a format that does not exist' {
            $before = [IO.File]::ReadAllText((Join-Path $hA 'clips.json'))
            foreach ($p in @('Highlights/x.mp4', "Highlights/$recA/../../$recA.mkv", "$recA.mkv")) { $r = Invoke-RvPost $ss $sess '/api/review/save' (Get-Fields $p); if ($r.Status -ne 404) { throw "path '$p' answered $($r.Status)" } }
            $r = Invoke-RvPost $ss $sess '/api/review/save' $null -Raw '{"path":5}'; Test-RvSame $r.Status 400 'a number as path'
            foreach ($bad in @(@{ title = ('x' * 61) }, @{ payoff = -1 }, @{ payoff = 'ten' }, @{ formats = @('nope') }, @{ formats = 'fit' }, @{ story = 5 }, @{ rehook = ('y' * 41) })) {
                $r = Invoke-RvPost $ss $sess '/api/review/save' (Get-Fields $rA1 $bad); if ($r.Status -ne 400) { throw "$(($bad.Keys) -join ',') answered $($r.Status)" }
            }
            $r = Invoke-RvPost $ss $sess '/api/review/caption-from' @{ path = $rA1; who = 'everyone' }; Test-RvSame $r.Status 400 'caption-from everyone'
            $r = Invoke-RvPost $ss $sess '/api/review/hear' @{ path = $rA1; who = 3 }; Test-RvSame $r.Status 400 'hear 3'
            $r = Invoke-RvPost $ss $sess '/api/review/make' (Get-Fields $rA1 @{ who = 'robot' }); Test-RvSame $r.Status 400 'who robot'
            $r = Invoke-RvPost $ss $sess '/api/review/payoff' (Get-Fields $rA1 @{ at = 99999 }); Test-RvSame $r.Status 400 'payoff at 99999'
            if ([IO.File]::ReadAllText((Join-Path $hA 'clips.json')) -ne $before) { throw 'the record changed' }
            if ((Get-LogText) -notmatch 'review\.save refused \(400\)') { throw 'the refusals are not in the log' }
        }
        Check 'Save: the form goes into the clip''s record (Update-ClipMeta: title, story, rehook, payoff, formats, reviewed), and the log says so' {
            $r = Invoke-RvPost $ss $sess '/api/review/save' (Get-Fields $rA1 @{ title = 'A tone that changes'; story = 'It starts low.'; rehook = 'wait for it'; payoff = 12.34; formats = @('hook', 'fit', 'fit') }); Test-RvSame $r.Status 200 $r.Text
            $m = Read-RvRecord $hA $b1; Test-RvSame $m.title 'A tone that changes' 'title'; Test-RvSame $m.story 'It starts low.' 'story'; Test-RvSame $m.rehook 'wait for it' 'rehook'; Test-RvSame $m.payoff 12.3 'payoff'
            Test-RvSame (@($m.formats) -join ',') 'fit,hook' 'formats (in the page''s order, once each)'; if (-not $m.reviewed) { throw 'no reviewed time' }; Test-RvSame $m.why 'A made-up moment for the tests: the tone changes and talk follows, said in more than twelve words on purpose.' 'the rest of the record kept'
            if ((Get-LogText) -notmatch "review\.save : saved the form of $([regex]::Escape($b1))") { throw 'not in the log' }
            Test-RvSame (($r.Text | ConvertFrom-Json).data.PayoffText) 'Key moment at 0:12. Opening cut: about 20 s' 'PayoffText'
        }
        Check 'Payoff is here: the payoff at that second, saved with the form; the payoff line follows' {
            $r = Invoke-RvPost $ss $sess '/api/review/payoff' (Get-Fields $rA1 @{ at = 7.26; title = 'A tone that changes'; formats = @('fit') }); Test-RvSame $r.Status 200 $r.Text
            $a = ($r.Text | ConvertFrom-Json).data; Test-RvSame $a.Payoff 7.3 'Payoff'; Test-RvSame $a.PayoffText 'Key moment at 0:07: too early, no room for a build-up' 'PayoffText'
            Test-RvSame (Read-RvRecord $hA $b1).payoff 7.3 'record'
        }
        Check 'Subtitle from me on a clip with separate tracks is kept (captionFrom); on a clip with one mixed track it is refused (409) and nothing changes' {
            $r = Invoke-RvPost $ss $sess '/api/review/caption-from' @{ path = $rA1; who = 'me' }; Test-RvSame $r.Status 200 $r.Text; Test-RvSame (Read-RvRecord $hA $b1).captionFrom 'me' 'captionFrom'
            $r = Invoke-RvPost $ss $sess '/api/review/caption-from' @{ path = $rB1; who = 'game' }; Test-RvSame $r.Status 409 'one track'; if (Read-RvRecord $hB $b3) { throw 'a record was made for the one-track clip' }
            Test-RvSame (Get-RvJson $ss ('/api/review?clip=' + [Uri]::EscapeDataString($rA1))).Clip.CaptionFrom 'me' 'read back'
        }
        Check 'Hear me and Hear game make a copy with that one sound track (ffmpeg, no re-encode) that is then served; one mixed track is refused (409)' {
            foreach ($w in 'me', 'game') {
                $r = Invoke-RvPost $ss $sess '/api/review/hear' @{ path = $rA1; who = $w }; Test-RvSame $r.Status 200 $r.Text
                $src = ($r.Text | ConvertFrom-Json).data.Src; if ($src -notmatch "&hear=$w$") { throw "Src '$src'" }
                $g = Invoke-WsRaw $ss.Port $src @{ 'X-Clip-Token' = $ss.Token; Range = 'bytes=0-' }; if ($g.Status -ne 206 -or $g.Body.Length -lt 1000) { throw "the copy answered $($g.Status)" }
            }
            $solo = Join-Path ([IO.Path]::GetTempPath()) ('clip-review\solo-me-' + ($b1 -replace ' ', '_') + '.mp4'); Test-RvSame (Get-AudioTrackCount $solo) 1 'tracks in the copy'
            $r = Invoke-RvPost $ss $sess '/api/review/hear' @{ path = $rB1; who = 'me' }; Test-RvSame $r.Status 409 'one track'
            $r = Invoke-RvPost $ss $sess '/api/review/hear' @{ path = $rA1; who = 'both' }; Test-RvSame $r.Status 200 'both'
        }
        Check 'Not a clip: status skipped in the record, the chip says Not a clip, nothing deleted' {
            $r = Invoke-RvPost $ss $sess '/api/review/skip' (Get-Fields $rA2 @{ title = 'Second clip headline'; payoff = 6 }); Test-RvSame $r.Status 200 $r.Text
            Test-RvSame (Read-RvRecord $hA $b2).status 'skipped' 'status'; if (-not (Test-Path -LiteralPath $c2)) { throw 'the clip is gone' }
            $row = @((Get-RvJson $ss ('/api/review?rec=' + [Uri]::EscapeDataString($recA))).Rows | Where-Object { $_.Base -eq $b2 })[0]; Test-RvSame $row.StatusLabel 'Not a clip' 'chip'
        }
        # Delete goes through Platform.ps1's Remove-ClipFileToBin (piece P1). Until this engine has it, the route says so and deletes nothing; with it, the test does not
        # send a file to the bin of this PC here (that is P1's own test's, with its stand-ins): it checks only that the route no longer answers "not available".
        $rvHasBin = [bool](Get-Command Remove-ClipFileToBin -ErrorAction SilentlyContinue)
        Check "Delete clip: $(if ($rvHasBin) { 'the engine has Remove-ClipFileToBin, so the route sends the found clip to the bin THROUGH THE FILE-OPS STAND-IN (the server is asked first that it runs with it: never this PC''s Recycle Bin): gone from its place, said, recorded as the bin call' } else { 'this engine has no Remove-ClipFileToBin yet, so it says plainly it is not available on this machine (501) and deletes nothing' })" {
            if ($rvHasBin) {
                $stub = Join-Path $rvTmp 'fileops.log'
                $s = (Invoke-WsRaw $ss.Port '/api/test/fileops' @{ 'X-Clip-Token' = $ss.Token }).Text | ConvertFrom-Json
                if (-not [string]$s.Stub -or [string]$s.Stub -cne $stub) { throw "the server does not run with the file-ops stand-in ('$($s.Stub)'): the delete was NOT sent" }
                $r = Invoke-RvPost $ss $sess '/api/review/delete' @{ path = $rA2 }; Test-RvSame $r.Status 200 $r.Text
                Test-RvSame (($r.Text | ConvertFrom-Json).data.Said) 'Sent to the bin. Versions made from it stay in the Library, under Finished.' 'the answer'
                if (Test-Path -LiteralPath $c2) { throw 'the clip is still in its place' }
                $op = @(Get-Content -LiteralPath $stub | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.path -eq $c2 }) | Select-Object -Last 1
                if (-not $op) { throw 'the stand-in has no line for the delete' }; Test-RvSame $op.op 'bin' 'the action'
                if (Test-ClipIsWindows) { Test-RvSame $op.exe 'Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile' 'the Windows call' }
                $b = @(Get-ChildItem -LiteralPath ($stub + '.bin') -File | Where-Object { $_.Name -like ('*-' + [IO.Path]::GetFileName($c2)) }); Test-RvSame $b.Count 1 'in the stand-in bin'
                [IO.File]::Move($b[0].FullName, $c2)      # put back: the checks after this one make it
                return
            }
            $r = Invoke-RvPost $ss $sess '/api/review/delete' @{ path = $rA2 }; Test-RvSame $r.Status 501 $r.Text
            if ($r.Text -notmatch '^Not available on this machine yet: sending a clip to the bin\. Nothing was deleted\.$') { throw "said '$($r.Text)'" }; if (-not (Test-Path -LiteralPath $c2)) { throw 'the clip is gone' }
        }
        Check 'Ready to post and Send to CapCut before anything is made are refused (409) with what to do' {
            $r = Invoke-RvPost $ss $sess '/api/review/ready' (Get-Fields $rB1); Test-RvSame $r.Status 409 'ready'; Test-RvSame $r.Text 'Make the clip first, then press Ready to post.' 'words'
            $r = Invoke-RvPost $ss $sess '/api/review/capcut' ((Get-Fields $rB1) + @{ version = '' }); Test-RvSame $r.Status 409 'capcut'
        }
        # +15 s start / end are jobs (Extend-FoundClip.ps1): started by the POST, watched, their answer the job's Result
        function Invoke-RvExtendJob([string]$Which, $Body) {
            $r = Invoke-RvPost $ss $sess "/api/review/$Which" $Body; if ($r.Status -ne 200) { return [pscustomobject]@{ Status = $r.Status; Text = $r.Text; View = $null } }
            $v = Wait-RvJob $ss (($r.Text | ConvertFrom-Json).data.JobId) 120; return [pscustomobject]@{ Status = 200; Text = $r.Text; View = $v }
        }
        Check '+15 s start is a job (Extend-FoundClip.ps1) that pulls 15 s of the full recording onto the start (the clip is replaced; leadAdded and the payoff move with it); +15 s end the same at the end; the stream''s start and end are said' {
            $d0 = Get-RvProbeDur $c1; $p0 = [double](Read-RvRecord $hA $b1).payoff
            $x = Invoke-RvExtendJob 'earlier' (Get-Fields $rA1 @{ payoff = $p0; title = 'A tone that changes' }); Test-RvSame $x.Status 200 $x.Text; Test-RvSame $x.View.State 'done' "State ($($x.View.Result | ConvertTo-Json -Compress))"
            $d1 = Get-RvProbeDur $c1; if ([Math]::Abs(($d1 - $d0) - 15) -gt 1.2) { throw "the clip went from $d0 to $d1 s" }
            $m = Read-RvRecord $hA $b1; if ([Math]::Abs([double]$m.leadAdded - 15) -gt 1.2) { throw "leadAdded $($m.leadAdded)" }; if ([Math]::Abs([double]$m.payoff - ($p0 + ($d1 - $d0))) -gt 0.2) { throw "payoff $($m.payoff)" }
            Test-RvSame $x.View.Result.said 'Added 15 seconds to the start. Press again for more.' 'said'; Test-RvSame $x.View.Result.ok $true 'ok'; Test-RvSame $x.View.Result.at 0 'at'
            $x = Invoke-RvExtendJob 'earlier' (Get-Fields $rA1 @{ payoff = [double]$m.payoff }); Test-RvSame $x.View.State 'done' 'again: the last 5 s'
            $x = Invoke-RvExtendJob 'earlier' (Get-Fields $rA1 @{ payoff = 10 }); Test-RvSame $x.Status 409 'at the start of the recording'; Test-RvSame $x.Text 'This clip already starts at the start of the recording.' 'words'
            $d2 = Get-RvProbeDur $c1
            $x = Invoke-RvExtendJob 'later' (Get-Fields $rA1 @{ payoff = 10 }); Test-RvSame $x.View.State 'done' $x.Text
            $d3 = Get-RvProbeDur $c1; if ([Math]::Abs(($d3 - $d2) - 15) -gt 1.2) { throw "the end went from $d2 to $d3 s" }; if (-not (Read-RvRecord $hA $b1).tailAdded) { throw 'no tailAdded' }
            $x = Invoke-RvExtendJob 'later' (Get-Fields $rA1 @{ payoff = 10 }); Test-RvSame $x.View.State 'done' 'to the end of the recording'
            $d4 = Get-RvProbeDur $c1
            $x = Invoke-RvExtendJob 'later' (Get-Fields $rA1 @{ payoff = 10 }); Test-RvSame $x.View.State 'failed' 'the recording ends here'; Test-RvSame $x.View.ExitCode 2 'exit 2: nothing to add'
            Test-RvSame $x.View.Result.said 'The recording ends here: no later footage to add.' 'said'; if ([Math]::Abs((Get-RvProbeDur $c1) - $d4) -gt 0.05) { throw 'the clip changed' }
            if ((Get-LogText) -notmatch 'review\.later ended \(failed\): \+15 s end of .*The recording ends here') { throw 'the end is not in the log' }
            [void]$rvNotes.Add("+15 s: $([Math]::Round($d0,2)) -> $([Math]::Round($d1,2)) -> $([Math]::Round($d2,2)) (start) -> $([Math]::Round($d3,2)) -> $([Math]::Round($d4,2)) s (end)")
        }
        Check '+15 s can be stopped: the stop file ends Extend-FoundClip.ps1 with "cancelled" and the clip unchanged (run alone), and POST /api/jobs/cancel on the job writes it (state cancelled, clip, record and process as before)' {
            $d0 = Get-RvProbeDur $c2; $before = [IO.File]::ReadAllText((Join-Path $hA 'clips.json'))
            $res = Join-Path $rvTmp 'extend-alone.json'; $stop = "$res.stop"; [IO.File]::WriteAllText($stop, 'stop')
            $env:CLIPSTUDIO_RECORDINGS = $rvScratch
            $out = @(& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Extend-FoundClip.ps1') -Path $c2 -Side start -ResultFile $res -StopFile $stop 2>&1); $code = $LASTEXITCODE
            Test-RvSame $code 3 "exit code ($($out -join ' '))"; $a = Get-Content -LiteralPath $res -Raw | ConvertFrom-Json
            Test-RvSame $a.cancelled $true 'cancelled'; Test-RvSame $a.ok $false 'ok'; Test-RvSame $a.said 'Stopped. The clip is unchanged.' 'said'
            if ([Math]::Abs((Get-RvProbeDur $c2) - $d0) -gt 0.05) { throw 'the clip changed' }; if ([IO.File]::ReadAllText((Join-Path $hA 'clips.json')) -ne $before) { throw 'the record changed' }
            $r = Invoke-RvPost $ss $sess '/api/review/earlier' (Get-Fields $rA2 @{ title = 'Second clip headline'; payoff = 6 }); Test-RvSame $r.Status 200 $r.Text; $id = ($r.Text | ConvertFrom-Json).data.JobId
            $v0 = Get-RvJson $ss "/api/jobs/status?id=$id"; if ($v0.State -eq 'running' -and $v0.Progress -notmatch '^Adding earlier footage, \d+ s so far\.$') { throw "Progress '$($v0.Progress)'" }
            $r2 = Invoke-RvPost $ss $sess '/api/review/later' (Get-Fields $rA2 @{ title = 'Second clip headline'; payoff = 6 }); if ($v0.State -eq 'running' -and $r2.Status -ne 409) { throw "the other side while it runs answered $($r2.Status)" }
            $before = [IO.File]::ReadAllText((Join-Path $hA 'clips.json'))      # the form is saved when the job starts, as today: what must not change is what the job itself writes
            $r = Invoke-RvPost $ss $sess '/api/jobs/cancel' @{ id = $id }; Test-RvSame $r.Status 200 $r.Text
            $v = Get-RvJson $ss "/api/jobs/status?id=$id"; Test-RvSame $v.State 'cancelled' 'State'; if (Get-Process -Id $v.Pid -ErrorAction SilentlyContinue) { throw "process $($v.Pid) still runs" }
            if ($v.Result) { Test-RvSame $v.Result.cancelled $true "Result ($($v.Result | ConvertTo-Json -Compress))"; Test-RvSame $v.Result.said 'Stopped. The clip is unchanged.' 'said' } else { [void]$rvNotes.Add('+15 s cancel: the process was ended before it wrote its answer') }
            if ([Math]::Abs((Get-RvProbeDur $c2) - $d0) -gt 0.05) { throw 'the clip changed' }; if ((Read-RvRecord $hA $b2).leadAdded) { throw 'leadAdded was written' }
            if ([IO.File]::ReadAllText((Join-Path $hA 'clips.json')) -ne $before) { throw 'the record changed after the start' }
            if (@(Get-ChildItem -LiteralPath (Join-Path ([IO.Path]::GetTempPath()) 'clip-review') -Filter 'start-*.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddMinutes(-2) }).Count) { throw 'a part-made file was left in the temp folder' }
            [void]$rvNotes.Add("+15 s cancel: the job was $($v0.State) when asked, ended $($v.State) in $($v.Seconds) s, result $(if ($v.Result) { $v.Result | ConvertTo-Json -Compress } else { 'none' })")
        }
        Check 'the chat: a note is kept, read back, the plan of a chat is put into the form and the record (Set-FormFromChat), and Clear forgets it' {
            $r = Invoke-RvPost $ss $sess '/api/review/chat-note' @{ path = $rB1; text = 'A test note.' }; Test-RvSame $r.Status 200 $r.Text
            $c = Get-RvJson $ss ('/api/review/chat?path=' + [Uri]::EscapeDataString($rB1)); Test-RvSame @($c.Items).Count 1 'items'; Test-RvSame $c.Items[0].Who 'note' 'who'; Test-RvSame $c.Items[0].Text 'A test note.' 'text'
            $plan = '{"headline":"Planned headline","payoff":4.5,"formats":["fit","nope"],"caption_from":"me","ending":"wasted","zooms":[{"at":2,"seconds":20,"amount":9,"target":"x"}]}'
            $r = Invoke-RvPost $ss $sess '/api/review/chat-plan' ((Get-Fields $rB1 @{ payoff = 3 }) + @{ plan = $plan }); Test-RvSame $r.Status 200 $r.Text
            $a = ($r.Text | ConvertFrom-Json).data; Test-RvSame $a.Did 'headline, key moment at 0:04, formats, WASTED ending, 1 zoom' 'Did (captions from me refused: one track)'
            $m = Read-RvRecord $hB $b3; Test-RvSame $m.title 'Planned headline' 'title'; Test-RvSame $m.payoff 4.5 'payoff'; Test-RvSame (@($m.formats) -join ',') 'fit' 'formats'; Test-RvSame $m.ending 'wasted' 'ending'
            Test-RvSame $m.zooms[0].seconds 8 'zoom seconds held to 8'; Test-RvSame $m.zooms[0].amount 2.5 'zoom amount held to 2.5'; Test-RvSame $m.zooms[0].target 'game' 'zoom target'
            $r = Invoke-RvPost $ss $sess '/api/review/chat-plan' ((Get-Fields $rB1) + @{ plan = 'not json' }); Test-RvSame (($r.Text | ConvertFrom-Json).data.Said) 'Nothing in that plan could be used, so nothing was made.' 'a plan that is not one'
            $r = Invoke-RvPost $ss $sess '/api/review/chat-clear' @{ path = $rB1 }; Test-RvSame $r.Status 200 $r.Text
            Test-RvSame (Get-RvJson $ss ('/api/review/chat?path=' + [Uri]::EscapeDataString($rB1))).Empty $true 'cleared'
        }
        if (-not $rvNoClaude) { Skip 'the chat and AI-cut jobs: a Claude key or a keyed AI is set on this machine, so they could reach a paid service' } else {
        Check 'a chat message is a job (Chat-Clip.ps1) and, with no Claude (the stand-in seam), it ends with Claude''s own "not connected" words; no request is sent anywhere' {
            $r = Invoke-RvPost $ss $sess '/api/review/chat' (Get-Fields $rB1 @{ text = 'Is this worth making?'; title = 'Planned headline'; payoff = 4.5 }); Test-RvSame $r.Status 200 $r.Text
            $id = ($r.Text | ConvertFrom-Json).data.JobId
            $r2 = Invoke-RvPost $ss $sess '/api/review/chat' (Get-Fields $rB1 @{ text = 'again' }); $v = Wait-RvJob $ss $id 300
            if ($r2.Status -ne 409 -and $r2.Status -ne 200) { throw "a second message answered $($r2.Status)" }
            Test-RvSame $v.State 'failed' 'State'; Test-RvSame $v.Result.ok $false 'ok'; if ([string]$v.Result.error -notmatch 'not connected') { throw "error '$($v.Result.error)'" }
            if (Test-Path -LiteralPath (Join-Path $rvTmp 'claude-dry.json')) { throw 'a request was written for sending' }
            [void]$rvNotes.Add("chat with no Claude: '$($v.Result.error)' in $($v.Seconds) s")
            $r = Invoke-RvPost $ss $sess '/api/review/chat' (Get-Fields $rB1 @{ text = '' }); Test-RvSame $r.Status 400 'an empty message'
        }
        Check 'AI decides is a job (Make-AiCut.ps1) on the AI''s own key: with no Claude it ends failed and says why, short, with the whole sentence kept' {
            $r = Invoke-RvPost $ss $sess '/api/review/make' (Get-Fields $rB1 @{ who = 'ai' }); Test-RvSame $r.Status 200 $r.Text
            $v = Wait-RvJob $ss (($r.Text | ConvertFrom-Json).data.JobId) 300
            Test-RvSame $v.State 'failed' 'State'; if ([string]$v.Result.summary -notmatch 'needs Claude') { throw "summary '$($v.Result.summary)'" }; if ([string]$v.Progress -notmatch 'needs Claude') { throw "Progress '$($v.Progress)'" }
        }
        }
        Check 'Make clip refuses what today refuses: no format, a Hook cut with no headline, a Hook cut with the payoff under 8 s (400), and changes nothing' {
            $r = Invoke-RvPost $ss $sess '/api/review/make' (Get-Fields $rB1 @{ who = 'me'; formats = @() }); Test-RvSame $r.Status 400 'no format'; Test-RvSame $r.Text 'Tick at least one format first.' 'words'
            $r = Invoke-RvPost $ss $sess '/api/review/make' (Get-Fields $rB1 @{ who = 'me'; formats = @('hook'); payoff = 9 }); Test-RvSame $r.Status 400 'no headline'
            $r = Invoke-RvPost $ss $sess '/api/review/make' (Get-Fields $rB1 @{ who = 'me'; formats = @('hook'); payoff = 5; title = 'x' }); Test-RvSame $r.Status 400 'payoff too early'
        }
        if ($NoMake) { Skip 'the make-clip job (-NoMake)' }
        else {
            Check 'Make clip (one format) is a job: Convert-Clip.ps1 makes the version in Formatted, the record says made, the line says what was made; a second make while it runs is refused (409); then Ready to post and Send to CapCut work on it' {
                $f = Get-Fields $rA1 @{ who = 'me'; formats = @('fit'); payoff = 10; title = '' }
                $r = Invoke-RvPost $ss $sess '/api/review/make' $f; Test-RvSame $r.Status 200 $r.Text; $id = ($r.Text | ConvertFrom-Json).data.JobId
                $v0 = Get-RvJson $ss "/api/jobs/status?id=$id"; Test-RvSame $v0.State 'running' 'running'; if ($v0.Progress -notmatch '^Making the Whole picture, \d+ s so far\.$') { throw "Progress '$($v0.Progress)'" }
                $r = Invoke-RvPost $ss $sess '/api/review/make' (Get-Fields $rB1 @{ who = 'me' }); Test-RvSame $r.Status 409 'a second make'
                $r = Invoke-RvPost $ss $sess '/api/review/earlier' (Get-Fields $rA1); Test-RvSame $r.Status 409 '+15 s while making'
                $r = Invoke-RvPost $ss $sess '/api/review/delete' @{ path = $rA1 }; Test-RvSame $r.Status 409 'delete while making'
                $v = Wait-RvJob $ss $id 900
                if (-not $rvConvertRuns) {
                    Test-RvSame $v.State 'failed' 'State under PowerShell 7 (Convert-Clip.ps1 does not load)'; Test-RvSame (Get-RvEndSaid $v).Said 'Nothing was made. The details are in the activity list.' 'what is said'
                    if ([string](Read-RvRecord $hA $b1).status -eq 'made') { throw 'the record says something was made' }
                    [void]$rvNotes.Add('make clip under PowerShell 7: the job failed as Convert-Clip.ps1 does not load; nothing made, said plainly'); return
                }
                Test-RvSame $v.State 'done' "State (exit $($v.ExitCode))"
                $tag = '9x16'; $out = Join-Path (Join-Path $hA 'Formatted') "$b1 fit $tag.mp4"; if (-not (Test-Path -LiteralPath $out)) { throw 'no made file' }
                $ew = Get-RvEndSaid $v; Test-RvSame $ew.Said 'Made: Whole picture. It is in the Library, under Finished.' 'what is said'; Test-RvSame $ew.Made (Get-LbRelRv $out) 'the made clip the page goes on to (Made)'
                Test-RvSame (Read-RvRecord $hA $b1).status 'made' 'status'
                $c = (Get-RvJson $ss ('/api/review?clip=' + [Uri]::EscapeDataString($rA1))).Clip; Test-RvSame $c.MadeCount 1 'MadeCount'; Test-RvSame $c.Versions[1].Name 'Whole picture' 'version'
                $g = Invoke-WsRaw $ss.Port ('/media/clip?path=' + [Uri]::EscapeDataString($c.Versions[1].Rel)) @{ 'X-Clip-Token' = $ss.Token; Range = 'bytes=0-9' }; Test-RvSame $g.Status 206 'the made version is served by /media/clip'
                [void]$rvNotes.Add("make clip (Whole picture, Convert-Clip.ps1) on the made-up clip: $($v.Seconds) s")
                $r = Invoke-RvPost $ss $sess '/api/review/ready' (Get-Fields $rA1 @{ title = 'Ready test' }); Test-RvSame $r.Status 200 $r.Text
                $a = ($r.Text | ConvertFrom-Json).data; $posted = Join-Path (Join-Path $rvScratch 'Highlights') 'Posted'
                $n = @(Get-ChildItem -LiteralPath $posted -Filter '*.mp4' -ErrorAction SilentlyContinue).Count; Test-RvSame $n $a.Saved 'files in Posted = Saved'
                Test-RvSame ($a.Saved + @($a.Refused).Count) 1 'one version, saved or refused'
                if (@($a.Refused) -match 'could not be saved') { throw "the Post rule was not asked: $($a.Refused -join '; ')" }
                if ($a.Saved) { Test-RvSame (Read-RvRecord $hA $b1).status 'saved' 'status saved' } else { if ($a.Tip -notmatch '^Not sent\.') { throw "Tip '$($a.Tip)'" } }
                [void]$rvNotes.Add("ready to post after make: $($a.Said) $($a.Tip)")
                $r = Invoke-RvPost $ss $sess '/api/review/capcut' ((Get-Fields $rA1) + @{ version = $c.Versions[1].Rel }); Test-RvSame $r.Status 200 $r.Text
                Test-RvSame (($r.Text | ConvertFrom-Json).data.Said) 'CapCut is not on this computer: nothing was sent.' 'CapCut (none in the stand-in folder)'
                $r = Invoke-RvPost $ss $sess '/api/review/capcut' ((Get-Fields $rA1) + @{ version = $rA1 }); Test-RvSame $r.Status 409 'the found clip itself is not a made version'
            }
            Check 'a make job is cancelled by POST /api/jobs/cancel: its process ends, the state is cancelled, and the line says nothing was made' {
                if (-not $rvConvertRuns) { Skip 'cancelling a make job under PowerShell 7 (Convert-Clip.ps1 ends at once there; the cancel is proved on 5.1)'; return }
                $r = Invoke-RvPost $ss $sess '/api/review/make' (Get-Fields $rA2 @{ who = 'me'; formats = @('fit'); payoff = 6; title = 'Second clip headline' }); Test-RvSame $r.Status 200 $r.Text; $id = ($r.Text | ConvertFrom-Json).data.JobId
                Start-Sleep -Milliseconds 1500; Test-RvSame (Get-RvJson $ss "/api/jobs/status?id=$id").State 'running' 'running before the cancel'
                $r = Invoke-RvPost $ss $sess '/api/jobs/cancel' @{ id = $id }; Test-RvSame $r.Status 200 $r.Text
                $v = Get-RvJson $ss "/api/jobs/status?id=$id"; Test-RvSame $v.State 'cancelled' 'State'; if (Get-Process -Id $v.Pid -ErrorAction SilentlyContinue) { throw "process $($v.Pid) still runs" }
                Test-RvSame (Get-RvEndSaid $v).Said 'Stopped. Nothing was made.' 'what is said'
            }
        }
        if ($NoProbe) { Skip 'the headless page probe (-NoProbe)' }
        else {
            if (-not (Get-Command Start-WebEdge -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Web-Cdp.ps1') }
            if (-not $script:WebEdgeExe) { Skip 'the headless page probe (no Edge here)' }
            else {
                $probe = $null; $edgeP = $null
                $u = $ss.Url + '&page=review&menu=folded&probe=review&clip=' + [Uri]::EscapeDataString($rA1)
                # the page opens on the newest stream; the probe goes to the older one (the three-track clip) itself through the stepper only after its first checks
                try {
                    $edgeP = Start-WebEdge '' -TmpDir $rvTmp; [void](Invoke-WebCdp $edgeP 'Emulation.setFocusEmulationEnabled' @{ enabled = $true }); [void](Invoke-WebCdp $edgeP 'Page.navigate' @{ url = $u })      # the page counts as focused, so :focus-visible answers as it does for him
                    $until = (Get-Date).AddSeconds(150)
                    while ((Get-Date) -lt $until -and -not $probe) { $t = $ss.Process.StandardOutput.ReadLineAsync(); if ($t.Wait(150000) -and $t.Result -and $t.Result.StartsWith('PROBE ')) { $probe = $t.Result.Substring(6) | ConvertFrom-Json } }
                } finally { if ($edgeP) { Stop-WebEdge $edgeP } }
                [IO.File]::WriteAllText((Join-Path $rvTmp 'probe.json'), ($probe | ConvertTo-Json -Depth 8))
                if ($env:CLIPSTUDIO_REVIEW_PROBE_OUT) { [IO.File]::WriteAllText($env:CLIPSTUDIO_REVIEW_PROBE_OUT, ($probe | ConvertTo-Json -Depth 8)) }
                Check 'the page in headless Edge: it loads the clips, its video plays and seeks, Payoff is here sets the payoff at the paused second' {
                    if (-not $probe) { throw 'no probe report came back' }; if ($probe.error) { throw "the probe failed: $($probe.error)" }
                    if (-not $probe.playingAfterPlay -or $probe.advanced -lt 0.5 -or -not $probe.pausedAfterSecondPress) { throw "play: $($probe.playingAfterPlay) advanced $($probe.advanced) paused $($probe.pausedAfterSecondPress)" }
                    if ([Math]::Abs($probe.currentTimeAfterSeek - 12) -gt 0.5) { throw "seek to 12 gave $($probe.currentTimeAfterSeek)" }
                    if ($probe.statusAfterPayoff -notmatch '^Key moment set at 0:1[01]\.') { throw "status '$($probe.statusAfterPayoff)'" }
                    [void]$rvNotes.Add("probe: duration $($probe.duration) (route $($probe.apiDuration)); payoff line '$($probe.payoffTextAfter)'")
                }
                Check 'the page in headless Edge: the tabs show one pane each (and the arrow keys move along them), the format tick toggles, Hear me plays the one-track copy, a made version plays in a tall picture' {
                    foreach ($p in 'info', 'edit', 'formats', 'chat') { $want = (@('info', 'edit', 'formats', 'chat') | ForEach-Object { if ($_ -eq $p) { '1' } else { '0' } }) -join ''; Test-RvSame $probe.tabsShown.$p $want "pane for $p" }
                    Test-RvSame $probe.afterArrowRight.selected 'edit' 'ArrowRight selects Edit'; Test-RvSame $probe.afterArrowRight.focused 'edit' 'and focuses it'
                    if ($probe.hookTick[0] -eq $probe.hookTick[1]) { throw 'the Hook cut tick did not change' }
                    if ($probe.hearMe.src -notmatch 'hear=me' -or $probe.hearMe.chosen -ne 'me') { throw "hear me: $($probe.hearMe | ConvertTo-Json -Compress)" }
                    if (@($probe.versions).Count -gt 1) { if ($probe.madeVersion.src -notmatch '^/media/clip' -or $probe.madeVersion.pictureWidth -ne '196px') { throw "made version: $($probe.madeVersion | ConvertTo-Json -Compress)" }; Test-RvSame $probe.backToRaw "Watch: Before it's made" 'back' }
                }
                Check 'the page in headless Edge: Down in the list draws the next clip; All lists every stream; the stepper moves from All to a stream' {
                    if (-not $probe.afterDown -or $probe.afterDown.chosenRow -ne 1 -or -not $probe.afterDown.focusedIsRow2) { throw "after Down: $($probe.afterDown | ConvertTo-Json -Compress)" }
                    Test-RvSame $probe.afterAll.head 'Found clips [3], 2 streams' 'All'; Test-RvSame $probe.afterAll.rows 3 'rows'; Test-RvSame $probe.afterAll.allDisabled $true 'All off when shown'
                    if ($probe.afterOlderFromAll -notmatch '^Found clips \[\d\], stream 1 of 2$') { throw "after the stepper: '$($probe.afterOlderFromAll)'" }
                }
                Check 'the page in headless Edge: keyboard and look: every control a native button or field, no positive tabindex, focus goes left to right by column, the focus ring shows; every shown target 44 px or more; gold only on the menu''s page, Make clip and the app''s own mark in the header (the Dock mark: not a control); no middle dot; nothing made from HTML' {
                    Test-RvSame $probe.positiveTabindex 0 'tabindex > 0'; Test-RvSame $probe.nonButtonClickables 0 'clickables that are not buttons'
                    Test-RvSame $probe.focusColumns 'LMR' 'the focus order by column'
                    if (-not $probe.focusRingOnMake.focusVisible -or $probe.focusRingOnMake.outline -notmatch '^solid 2px') { throw "Make clip's ring: $($probe.focusRingOnMake | ConvertTo-Json -Compress)" }
                    if (@($probe.under44).Count) { throw "under 44 px: $($probe.under44 -join '; ')" }
                    # this sweep is over the whole window (#win), so it also meets the header's tile: the app's mark, drawn as its Dock icon since round 3 (e), whose clip is the look's
                    # gold (app.css .logo-phone). It is the mark, not a control, and is exempt by its own name; what counts as gold is unchanged.
                    $g = @($probe.goldThings | Where-Object { $_ -notmatch '^(menu-row|name|cnt|ico|rv-make|words|ui-main|logo-phone)$' }); if ($g.Count) { throw "gold on: $($g -join ', ')" }
                    if (@($probe.middleDots).Count) { throw "middle dots: $($probe.middleDots -join '; ')" }; if (@($probe.inlineHandlersOrScripts).Count) { throw 'inline handlers' }
                    $n = 0; foreach ($t in 'info', 'edit', 'formats', 'chat') { $n += @($probe.inventory.$t).Count }; [void]$rvNotes.Add("probe inventory: $n controls listed over the four tabs (More open)")
                }
                Check 'the page in headless Edge: the line beside Key moment is here leaves no word alone on its last line: its last two words (a number and its unit) are one piece, as drawn and when the line is made so narrow that it must wrap; the server''s words are unchanged' {
                    $pl = $probe.payLine; if (-not $pl) { throw 'the probe did not measure the line' }; if ($pl.failed) { throw "the probe could not measure the line: $($pl.failed)" }
                    Test-RvSame $pl.text $probe.payoffTextAfter 'the line''s words (the server''s, whole)'
                    $ws = @(([string]$pl.text) -split ' ' | Where-Object { $_ }); if ($ws.Count -lt 3) { throw "the line has only $($ws.Count) words: '$($pl.text)'" }
                    Test-RvSame $pl.keep (($ws[-2], $ws[-1]) -join ' ') 'the piece that is kept together (the last two words)'
                    Test-RvSame $pl.keepDisplay 'inline-block' 'how that piece is laid out'
                    if ([int]$pl.asDrawn.lines -gt 1 -and [int]$pl.asDrawn.onLast -lt 2) { throw "as drawn the line is $($pl.asDrawn.lines) lines and its last holds one word alone: '$($pl.text)'" }
                    if ([int]$pl.narrow.lines -lt 2) { throw "made 120 px wide the line did not wrap ($($pl.narrow.lines) line): the narrow case proves nothing" }
                    if ([int]$pl.narrow.onLast -lt 2) { throw "made 120 px wide the line's last line holds one word alone: '$($pl.text)'" }
                    [void]$rvNotes.Add("key-moment line '$($pl.text)': $($pl.asDrawn.lines) line(s) as drawn; 120 px wide $($pl.narrow.lines) lines with $($pl.narrow.onLast) words on the last")
                }
                # The format tiles' stills come from a job that takes seconds: until they are there each tile says "Making the still..." (never an empty frame), and they fill in.
                # Two pictures of the Formats tab in headless Edge: while the job runs, and after the stills have arrived (kept when CLIPSTUDIO_REVIEW_SHOT_DIR is set).
                Check 'the page in headless Edge: the format tiles say "Making the still..." while their stills are made, then each fills in, or says No still where the job made none (a picture of each state)' {
                    $shotDir = $(if ($env:CLIPSTUDIO_REVIEW_SHOT_DIR) { $env:CLIPSTUDIO_REVIEW_SHOT_DIR } else { $rvTmp }); [void](New-Item -ItemType Directory -Force $shotDir)
                    $e2 = $null
                    try {
                        $e2 = Start-WebEdge ($ss.Url + '&page=review&menu=folded&rvtab=formats&clip=' + [Uri]::EscapeDataString($rB1)) -TmpDir $rvTmp
                        Wait-WebReady $e2 'review'
                        # The page says it is ready only after its first read of the found clips has ended (app.js sets data-ready after the page's enter), so there is nothing left to wait
                        # for here but the page's own drawing. A first read that failed draws no tiles and says why in the page's status line: that line is what a failure prints. The stills
                        # pass is read from the tiles' own box (data-pass and data-pass-state, set in the same step as the five 'Making the still...' lines), and the tiles' states and words
                        # are read in the SAME look, so a look that comes a moment late cannot miss the pass or read the words of another state.
                        $rvLook = @'
function look() {
  var box = document.getElementById('rv-tiles'), t = document.querySelectorAll('#rv-tiles .ui-tile'), s = document.getElementById('rv-status');
  return { tiles: t.length, pass: box ? (box.getAttribute('data-pass') || '') : '', state: box ? (box.getAttribute('data-pass-state') || '') : '',
    stills: Array.prototype.map.call(t, function (x) { return x.getAttribute('data-still'); }).join(','),
    words: Array.prototype.map.call(document.querySelectorAll('#rv-tiles .rv-still-note'), function (n) { return n.hidden ? '' : n.textContent; }).join('|'),
    status: s ? s.textContent : '' };
}
var t0 = Date.now(), v = look();
while ((v.tiles !== 5 || !v.pass) && Date.now() - t0 < 20000) { await new Promise(function (r) { setTimeout(r, 80); }); v = look(); }
return v;
'@
                        $mk = Invoke-WebJsBody $e2 $rvLook 50000
                        if ([int]$mk.tiles -ne 5) { throw "the five format tiles were not drawn ($($mk.tiles) there): the page's first read of the found clips did not draw. Its status line: '$($mk.status)'" }
                        if (-not $mk.pass) { throw "no stills pass was started for the chosen clip (tiles: $($mk.stills)). The page's status line: '$($mk.status)'" }
                        if ($mk.state -eq 'none') { throw "the stills job could not be started, or ended at once with no still (pass $($mk.pass), tiles: $($mk.stills)). The page's status line: '$($mk.status)'" }
                        if ($mk.state -eq 'making') {
                            Test-RvSame $mk.stills 'making,making,making,making,making' 'the tiles'' states while the pass is making'
                            Test-RvSame $mk.words (@(1..5 | ForEach-Object { 'Making the still...' }) -join '|') 'the tiles'' words while making'
                        } else { [void]$rvNotes.Add("format tiles: the stills pass had already ended ('$($mk.state)') at the first look, so the making words were not read in this run") }
                        $f1 = Join-Path $shotDir 'review-formats-making.png'; Save-WebShot $e2 $f1
                        $t0 = Get-Date
                        # every tile leaves "making": a still the job made is shown, a format it made none of says No still (Convert-Clip.ps1 -PreviewDir makes what it can)
                        if (-not (Wait-WebJs $e2 "document.querySelectorAll('#rv-tiles [data-still=making]').length === 0" 240000)) { $end = Invoke-WebJsBody $e2 $rvLook 50000; throw "the tiles stayed on making for 240 s (the stills pass says '$($end.state)', tiles: $($end.stills); the page's status line: '$($end.status)')" }
                        $sec = [Math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
                        $states = @((Invoke-WebJs $e2 "Array.prototype.map.call(document.querySelectorAll('#rv-tiles .ui-tile'), function (t) { return t.getAttribute('data-still'); }).join(',')") -split ',')
                        $keys = @('gameplay', 'fill', 'fit', 'hook', 'story'); $served = @($keys | ForEach-Object { (Invoke-WsRaw $ss.Port ("/api/review/format?path=$([Uri]::EscapeDataString($rB1))&layout=$_") @{ 'X-Clip-Token' = $ss.Token }).Status -eq 200 })
                        for ($i = 0; $i -lt 5; $i++) { Test-RvSame $states[$i] $(if ($served[$i]) { 'shown' } else { 'none' }) "tile $($keys[$i]) (still served: $($served[$i]))" }
                        if (-not ($served -contains $true)) { $end = Invoke-WebJsBody $e2 $rvLook 50000; throw "no still was made at all (the stills pass ended '$($end.state)', tiles: $($end.stills); the page's status line: '$($end.status)')" }
                        $px = Invoke-WebJs $e2 "Array.prototype.map.call(document.querySelectorAll('#rv-tiles .ui-tile'), function (t) { var i = t.querySelector('.pic img'), n = t.querySelector('.rv-still-note'); return t.getAttribute('data-still') + ' ' + (i.hidden ? 'no picture' : i.naturalWidth + 'x' + i.naturalHeight) + ' ' + (n.hidden ? '' : n.textContent); }).join('|')"
                        foreach ($t in ($px -split '\|')) { if ($t -match '^shown' -and $t -notmatch '^shown \d+x\d+ $') { throw "a shown tile has no picture or still has words: $t" }; if ($t -match '^none' -and $t -notmatch '^none no picture No still$') { throw "a tile with no still does not say so: $t" } }
                        $f2 = Join-Path $shotDir 'review-formats-stills.png'; Save-WebShot $e2 $f2
                        [void]$rvNotes.Add("format tiles: 'Making the still...' on all five, then about $sec s later: $px; pictures $f1 and $f2")
                    } finally { if ($e2) { Stop-WebEdge $e2 } }
                }
            }
        }
    } finally { Stop-RvServer $ss; $env:CLIPSTUDIO_RECORDINGS = $rvWasRecs }
    foreach ($b in $b1, $b2, $b3) { Remove-Item -LiteralPath (Join-Path (Join-Path (Get-ClipTempDir) 'clip-chat') (($b -replace '[^\w\- ]', '_') + '.json')) -Force -ErrorAction SilentlyContinue }
    Get-ChildItem -LiteralPath (Join-Path ([IO.Path]::GetTempPath()) 'clip-review') -Filter 'solo-*2026-11-0*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
}
foreach ($n in $rvNotes) { Write-Output "  measured: $n" }
if (-not $env:CLIPSTUDIO_REVIEW_KEEP) { try { Remove-Item -LiteralPath $rvTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { } }

if ($rvAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
