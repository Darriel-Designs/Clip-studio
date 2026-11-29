# The Resolve page as a local web page, a STATUS page (Routes\resolve.ps1, Web\pages\resolve): whether DaVinci Resolve is open, the one line of guidance, and the Resolve
# timelines on record with their notes, each checked against the engine's own reading of the records; that the page writes nothing and has no action; and a headless probe.
# NO RESOLVE IS EVER STARTED, ASKED OR LOOKED FOR BY NAME HERE except by Get-ResolveInfo's own process list. Whether Resolve "is open" is said by the repo's stand-in
# (passed to the server as -Seam ResolveStub=<file>, as Clip-Library.ps1:390 loads it; the route reads it through Get-ClipSeam, which answers only under -TestHooks), which reads a mode file this test writes.
# The records with timelines are a copy of the fresh test recordings' clips.json in a temp folder, given timelines and notes through Resolve-Build.ps1's own functions
# (Add-ClipRecordTimeline, Set-ClipRecordTimelineImported, Add-ClipTimelineNote): the fresh recordings themselves are only read.
# The probe drives headless Microsoft Edge through its DevTools port, with its own temporary profile; no window is shown.
# Runs on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Resolve-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Resolve-Tests.ps1
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone -and $PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) { $env:CLIP_TESTS_NO_REAL_TOOLS = '1' }      # JOIN 3: run alone on a real Mac, the real-tools guard is on (Platform.ps1 Test-ClipNoRealTools), as Tests\Run-Tests.ps1 turns it on there
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "Resolve (a status page) as a local web page (PowerShell $($PSVersionTable.PSVersion)):"

$rvFresh = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$rvRecs = $rvFresh
$rvServer = Join-Path $root 'Serve-ClipStudio.ps1'
$rvTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-resolve-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $rvTmp)
$rvNotes = New-Object Collections.ArrayList

# ---------- the frame (copied from Tests\Web-Shell-Tests.ps1, with this file's own names) ----------
function Invoke-RvRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [int]$TimeoutMs = 60000) {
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
function Start-RvServer([string[]]$More = @()) {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $rvTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $rvTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $rvTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $rvServer, '-PrintUrl', '-Recordings', $rvRecs, '-Instance', "test-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Settings = $set; Seen = $seen; Log = $log }
}
function Stop-RvServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-RvSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-RvSession($s) {
    $r = Invoke-RvRaw $s.Port ('/?t=' + $s.Token)
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-RvPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}, [string[]]$Drop = @()) {
    $h = [ordered]@{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    foreach ($k in $Drop) { $h.Remove($k) }
    $ht = @{}; foreach ($k in $h.Keys) { $ht[$k] = $h[$k] }
    return (Invoke-RvRaw $s.Port $Path $ht 'POST' '' $Json)
}

# ---------- headless Edge: the one shared driver (Tests\Web-Cdp.ps1) ----------
. (Join-Path $PSScriptRoot 'Web-Cdp.ps1')
$RvEdgeExe = $script:WebEdgeExe
function Start-RvEdge([string]$Url) { return (Start-WebEdge $Url -TmpDir $RvTmp) }
function Invoke-RvJs($e, [string]$Js, [int]$TimeoutMs = 30000) { return (Invoke-WebJsBody $e $Js $TimeoutMs) }
function Send-RvKey($e, [string]$Key, [switch]$Shift) { Send-WebKey $e $Key -Shift:$Shift -AfterMs 0 }
function Stop-RvEdge($e) { Stop-WebEdge $e }
function Wait-RvReady($e, [string]$Page) { Wait-WebReady $e $Page }

# ---------- the engine, in this process, for the field-by-field checks ----------
if (-not (Get-Command Get-ClipEntry -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Clip-Record.ps1') }
if (-not (Get-Command Get-ResolveInfo -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Resolve-Timeline.ps1') }
$rvRealInfo = Get-ResolveInfo      # the engine's own answer on this machine (read before any stand-in is named)
# The three record writers of Resolve-Build.ps1, taken out of that file by the PowerShell parser and defined here as they are written there. The whole file is not loaded:
# it loads the face finder (Reaction-Picture.ps1), whose code against System.Drawing does not compile under PowerShell 7.
if (-not (Get-Command Add-ClipRecordTimeline -ErrorAction SilentlyContinue)) {
    $rvAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Resolve-Build.ps1'), [ref]$null, [ref]$null)
    foreach ($fd in @($rvAst.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Add-ClipRecordTimeline', 'Set-ClipRecordTimelineImported', 'Add-ClipTimelineNote' }, $false))) { . ([scriptblock]::Create($fd.Extent.Text)) }
    if (-not (Get-Command Add-ClipTimelineNote -ErrorAction SilentlyContinue)) { throw 'the record writers were not found in Resolve-Build.ps1' }
}

# The stand-in: Get-ResolveInfo, open or not as the mode file says (the shape of Tests\Resolve-Ui-Tests.ps1's stand-in)
$rvMode = Join-Path $rvTmp 'resolve-mode.txt'; [IO.File]::WriteAllText($rvMode, 'closed')
$rvStub = Join-Path $rvTmp 'resolve-stub.ps1'
[IO.File]::WriteAllText($rvStub, @'
function Get-ResolveInfo {
    $m = ''; try { $m = ([IO.File]::ReadAllText($env:CLIPSTUDIO_STUB_MODE_FILE)).Trim() } catch { }
    return [pscustomobject]@{ Installed = $true; Exe = ''; Api = $true; Python = 'stand-in'; Running = ($m -eq 'open'); Edition = $(if ($m -eq 'open') { 'Studio' } else { 'not known' }); Title = '' }
}
'@)
$rvWasMode = $env:CLIPSTUDIO_STUB_MODE_FILE      # the stand-in's own mode file (the servers started below inherit it); the stand-in itself goes to the server as -Seam ResolveStub
$env:CLIPSTUDIO_STUB_MODE_FILE = $rvMode

# What the page must show: every timeline on record, read here straight from the records (Get-ClipMetaFiles, Read-ClipRecordEntries), newest first
function Get-RvExpected([string]$Recs) {
    $out = @()
    foreach ($mf in @(Get-ClipMetaFiles $Recs)) {
        foreach ($e in @(Read-ClipRecordEntries $mf)) {
            if (-not (Get-ClipHasRecord $e) -or -not $e.record.PSObject.Properties['timelines']) { continue }
            foreach ($t in @($e.record.timelines | ForEach-Object { $_ } | Where-Object { $_ })) { $out += [pscustomobject]@{ E = $e; T = $t; Mf = $mf } }
        }
    }
    return @($out | Sort-Object @{ Expression = { [string]$_.T.made }; Descending = $true }, @{ Expression = { [string]$_.T.name } })
}

Check 'the page''s files are there, ASCII only; the page builds no HTML from text; the route file makes no Windows-only call and registers no action (no POST)' {
    foreach ($f in 'Routes\resolve.ps1', 'Web\pages\resolve\page.js', 'Web\pages\resolve\page.css') {
        $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }
        $b = [IO.File]::ReadAllBytes($p); foreach ($x in $b) { if ($x -gt 127) { throw "$f has a byte over 127" } }
    }
    $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\resolve\page.js')); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(', 'postJson') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
    $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\resolve.ps1')); foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type', 'Invoke-ClipResolveHelper', 'Read-ClipTimelineNotes $', 'New-ClipTimelineBuild $') { if ($rt.Contains($bad)) { throw "the route uses $bad" } }
    if ($rt -match '-Method POST') { throw 'the route registers an action' }
    if ($rt -match '\.\s*\(Join-Path[^)]*''Resolve-(Build|Window)\.ps1''\)') { throw 'the route loads Resolve-Build.ps1 or Resolve-Window.ps1' }
    $css = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\resolve\page.css')); foreach ($l in ($css -split "`n")) { if ($l -match '^\s*[^/\s].*\{' -and $l -notmatch '^\s*#page-resolve') { throw "a rule not scoped under #page-resolve: $l" } }; if ($css -match '#[0-9a-fA-F]{3,6}\b') { throw 'page.css types a colour of its own' }
}

# ---------- the engine's Resolve answers (build plan P6, engine list item 21): this machine's paths, Windows and a Mac, the stand-in seam, the Python ----------
# NOTHING HERE LOOKS AT OR ASKS A REAL RESOLVE. Get-ResolveInfo is asked only with CLIP_RESOLVE_STUB set (it then reads that file and no program), or with Get-Process
# replaced by a stand-in inside the check (the Mac branch); the worker below runs with CLIP_RESOLVE_STUB AND CLIP_RESOLVE_FAKE, so its Python helper talks to the
# stand-in Resolve in helpers\resolve_import.py and never loads Resolve's own scripting part.
$rvStubWas = $env:CLIP_RESOLVE_STUB; $rvFakeWas = $env:CLIP_RESOLVE_FAKE
Check 'Get-ClipResolvePaths: on Windows exactly the folders the app always used; on a Mac the paths of Blackmagic''s own Scripting README (macOS lines), every one a Mac path with no backslash' {
    $w = Get-ClipResolvePaths -For windows; $pd = $(if ($env:PROGRAMDATA) { $env:PROGRAMDATA } else { 'C:\ProgramData' })
    Test-RvSame $w.Dir 'C:\Program Files\Blackmagic Design\DaVinci Resolve' 'Dir'; Test-RvSame $w.Exe 'C:\Program Files\Blackmagic Design\DaVinci Resolve\Resolve.exe' 'Exe'
    Test-RvSame $w.Python 'C:\Program Files\Blackmagic Design\DaVinci Resolve\ResolvePython\ResolvePython.exe' 'Python'; Test-RvSame $w.Lib 'C:\Program Files\Blackmagic Design\DaVinci Resolve\fusionscript.dll' 'Lib'
    Test-RvSame $w.Api (Join-Path $pd 'Blackmagic Design\DaVinci Resolve\Support\Developer\Scripting') 'Api'; Test-RvSame $w.ApiModule (Join-Path $pd 'Blackmagic Design\DaVinci Resolve\Support\Developer\Scripting\Modules\DaVinciResolveScript.py') 'ApiModule'
    $m = Get-ClipResolvePaths -For mac
    Test-RvSame $m.Api '/Library/Application Support/Blackmagic Design/DaVinci Resolve/Developer/Scripting' 'mac Api (RESOLVE_SCRIPT_API)'
    Test-RvSame $m.Lib '/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Libraries/Fusion/fusionscript.so' 'mac Lib (RESOLVE_SCRIPT_LIB)'
    Test-RvSame $m.Python '/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Applications/ResolvePython' 'mac Python (ResolvePython)'
    Test-RvSame $m.Exe '/Applications/DaVinci Resolve/DaVinci Resolve.app' 'mac Exe'
    foreach ($p in $m.Dir, $m.Exe, $m.Python, $m.Api, $m.ApiModule, $m.Lib) { if ($p.Contains('\') -or -not $p.StartsWith('/')) { throw "not a Mac path: $p" } }
    Test-RvSame (Get-ClipResolvePaths).For 'windows' 'this machine'
}
Check 'Get-ResolveInfo with CLIP_RESOLVE_STUB answers from that file alone (open, Studio, its Python) and looks at no program; a file that is not there says not installed, not open' {
    $f = Join-Path $rvTmp 'stub-info.json'; [IO.File]::WriteAllText($f, '{"installed":true,"running":true,"edition":"Studio","api":true,"python":"C:\\stand-in\\python.exe"}')
    $script:rvLooked = $false
    try {
        $env:CLIP_RESOLVE_STUB = $f
        $i = & { function Get-Process { [CmdletBinding()] param([string]$Name) $script:rvLooked = $true }; Get-ResolveInfo }
        Test-RvSame $i.Running $true 'Running'; Test-RvSame $i.Installed $true 'Installed'; Test-RvSame $i.Edition 'Studio' 'Edition'; Test-RvSame $i.Python 'C:\stand-in\python.exe' 'Python'; Test-RvSame $i.Stub $true 'Stub'
        $env:CLIP_RESOLVE_STUB = Join-Path $rvTmp 'no-such-stub.json'
        $i = & { function Get-Process { [CmdletBinding()] param([string]$Name) $script:rvLooked = $true }; Get-ResolveInfo }
        Test-RvSame $i.Running $false 'Running (no file)'; Test-RvSame $i.Installed $false 'Installed (no file)'
    } finally { $env:CLIP_RESOLVE_STUB = $rvStubWas }
    if ($script:rvLooked) { throw 'a program was looked for' }
}
Check 'Get-ResolveInfo on a Mac (Test-ClipIsMac answered yes, Get-Process a stand-in): it asks for the program "Resolve", looks at the Mac paths, and with no window title says the edition is not known' {
    $script:rvAsked = ''
    try {
        $env:CLIP_RESOLVE_STUB = ''
        $i = & { function Test-ClipIsMac { $true }; function Get-Process { [CmdletBinding()] param([string]$Name) $script:rvAsked = $Name; return [pscustomobject]@{ MainWindowTitle = '' } }; Get-ResolveInfo }
    } finally { $env:CLIP_RESOLVE_STUB = $rvStubWas }
    Test-RvSame $script:rvAsked 'Resolve' 'the program asked for'; Test-RvSame $i.Running $true 'Running'; Test-RvSame $i.Edition 'not known' 'Edition'
    Test-RvSame $i.Exe '/Applications/DaVinci Resolve/DaVinci Resolve.app' 'Exe'; Test-RvSame $i.Installed $false 'Installed (no /Applications on this PC)'; Test-RvSame $i.Python '' 'Python (not on this PC)'
}
Check 'the Python for the Resolve helpers: on Windows the same lookup as always (python.exe, never the Store stand-in under WindowsApps); on a Mac python3 on the PATH first, then Homebrew''s and Apple''s' {
    $was = ''; try { $c = Get-Command 'python.exe' -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c -and $c.Source -notmatch '\\WindowsApps\\') { $was = [string]$c.Source } } catch { }
    Test-RvSame (Find-ClipResolvePython -For windows) $was 'Windows (the old lookup)'
    Test-RvSame ((@(Get-ClipPythonCandidates -For mac) | ForEach-Object { if ($_.Path) { $_.Path } else { 'PATH:' + $_.Name } }) -join ' | ') 'PATH:python3 | /opt/homebrew/bin/python3 | /usr/local/bin/python3 | /usr/bin/python3' 'the Mac order'
    $got = & { function Get-Command { [CmdletBinding()] param([string]$Name, [string]$CommandType) if ($Name -eq 'python3') { return [pscustomobject]@{ Source = '/usr/local/bin/python3' } } }; Find-ClipResolvePython -For mac }
    Test-RvSame $got '/usr/local/bin/python3' 'a Mac python3 on the PATH'
    $got = & { function Get-Command { [CmdletBinding()] param([string]$Name, [string]$CommandType) if ($Name -eq 'python3') { return [pscustomobject]@{ Source = 'C:\Users\x\AppData\Local\Microsoft\WindowsApps\python3.exe' } } }; Find-ClipResolvePython -For mac }
    Test-RvSame $got '' 'none (only a Store stand-in, and no Homebrew or Apple python3 on this PC)'
}
Check 'Get-ClipStartClock gives what the page''s own copy gave (the clock in a clip''s name); Get-ClipResolveDir is the Resolve folder beside clips.json' {
    foreach ($n in 'x highlight 01 at 0-09-32', 'x highlight 02 at 1-02-03', 'x highlight 03 at 0-00-05', 'no clock here', 'x at 12-00-00') {
        $old = ''; if ($n -match ' at (\d+)-(\d\d)-(\d\d)$') { $old = $(if ([int]$Matches[1] -gt 0) { "$([int]$Matches[1]):$($Matches[2]):$($Matches[3])" } else { "$([int]$Matches[2]):$($Matches[3])" }) }
        Test-RvSame (Get-ClipStartClock $n) $old $n
    }
    Test-RvSame (Get-ClipResolveDir (Join-Path (Join-Path $rvTmp 'a') 'clips.json')) (Join-Path (Join-Path $rvTmp 'a') 'Resolve') 'Get-ClipResolveDir'
}

# ----- Resolve-Worker.ps1 and the helper's guard, against the stand-in Resolve, on a made-up recording -----
$rvFf = Get-ClipFfmpeg; $rvPy = Find-ClipResolvePython
if (-not $rvFf -or -not $rvPy) { Skip "the Resolve worker against the stand-in Resolve (needs ffmpeg and Python: ffmpeg '$rvFf', Python '$rvPy')" }
else {
    $rvW = Join-Path $rvTmp 'worker'; $rvRec = '2030-01-01 10-00-00'; $rvCd = Join-Path (Join-Path $rvW 'Highlights') $rvRec; [void](New-Item -ItemType Directory -Force (Join-Path $rvCd 'Formatted'))
    $rvBase = "$rvRec highlight 01 at 0-00-02"
    foreach ($o in @(@((Join-Path $rvW "$rvRec.mkv"), 12), @((Join-Path $rvCd "$rvBase.mp4"), 8))) {
        $r = Invoke-ClipFfmpeg $rvFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', "testsrc=s=1920x1080:r=30:d=$($o[1])", '-f', 'lavfi', '-i', "sine=f=300:r=48000:d=$($o[1])", '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '64k', $o[0]) 'Normal'
        if ($r.ExitCode -ne 0) { throw "ffmpeg said: $($r.Error)" }
    }
    $rvMf = Join-Path $rvCd 'clips.json'
    $rvEntry = [pscustomobject]@{ clip = $rvBase; title = 'A made up title'; recStart = 2; recLength = 8
        moment = [pscustomobject]@{ pieces = @([pscustomobject]@{ start = 2.0; end = 4.0; what = 'the song'; why = 'the song part' }, [pscustomobject]@{ start = 5.0; end = 8.0; what = 'your words'; why = 'what is said after' }); cuts = @([pscustomobject]@{ start = 4.0; end = 5.0; why = 'a pause'; words = '' }) }
        map_mix = [pscustomobject]@{ s0 = 0.0; e = 6.0; T0 = 0; cuts = @([pscustomobject]@{ from = 2.0; to = 3.0 }); open = $null } }
    Save-TextSafe $rvMf (ConvertTo-Json -InputObject @($rvEntry) -Depth 10); [void](New-ClipRecord $rvMf $rvBase 'from disk')
    $rvWStub = Join-Path $rvTmp 'worker-stub.json'; $rvState = Join-Path $rvTmp 'worker-state.json'; $rvCalls = "$rvState.calls.json"
    function Invoke-RvWorker([string]$Kind, [string]$Stub, $State) {
        [IO.File]::WriteAllText($rvWStub, $Stub)
        if ($null -ne $State) { [IO.File]::WriteAllText($rvState, $State) } else { Remove-Item -LiteralPath $rvState -Force -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $rvCalls -Force -ErrorAction SilentlyContinue
        $res = Join-Path $rvTmp ('worker-' + [Guid]::NewGuid().ToString('N') + '.json')
        $env:CLIP_RESOLVE_STUB = $rvWStub; $env:CLIP_RESOLVE_FAKE = $rvState
        try { & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Resolve-Worker.ps1') -Kind $Kind -MetaFile $rvMf -Base $rvBase -Layout 'mix' -ResultFile $res 2>&1 | Out-Null }
        finally { $env:CLIP_RESOLVE_STUB = $rvStubWas; $env:CLIP_RESOLVE_FAKE = $rvFakeWas }
        if (-not (Test-Path -LiteralPath $res)) { throw 'the worker wrote no answer' }
        $a = Get-Content -LiteralPath $res -Raw | ConvertFrom-Json
        $calls = $null; if (Test-Path -LiteralPath $rvCalls) { $calls = Get-Content -LiteralPath $rvCalls -Raw | ConvertFrom-Json }
        return [pscustomobject]@{ Answer = $a; Calls = $calls }
    }
    function Get-RvCallNames($c) { if (-not $c) { return @() }; return @($c.calls | ForEach-Object { [string]$_[1] }) }
    $rvOpen = '{"installed":true,"running":true,"api":true,"edition":"Studio"}'
    Check 'the GUARD: Open in Resolve with another of his projects open in Resolve switches nothing: "Resolve is busy with <that project>", no project loaded or made, no timeline made; the timeline file is written instead' {
        $w = Invoke-RvWorker 'open' $rvOpen '{"current":"His other project","projects":["His other project"],"timelines":[]}'
        if ([string]$w.Answer.said -notmatch '^Resolve is busy with His other project, so nothing was added to it and no project was switched\.') { throw "it said: $($w.Answer.said)" }
        if (-not $w.Calls) { throw 'the stand-in Resolve was not the one asked' }
        $names = Get-RvCallNames $w.Calls; foreach ($bad in 'LoadProject', 'CreateProject', 'CreateEmptyTimeline', 'ImportMedia', 'AppendToTimeline') { if ($names -contains $bad) { throw "it called $bad" } }
        Test-RvSame $w.Calls.current 'His other project' 'the project open after'
        if (-not [string]$w.Answer.show -or -not (Test-Path -LiteralPath ([string]$w.Answer.show))) { throw "no timeline file to show: '$($w.Answer.show)'" }
        $t = @((Get-ClipEntry $rvMf $rvBase).record.timelines)[-1]; Test-RvSame $t.imported $false 'recorded as not brought into Resolve'
    }
    Check 'Open in Resolve with no project open in the stand-in: the recording''s project is made and the timeline built in it ("It is in Resolve as ...")' {
        $w = Invoke-RvWorker 'open' $rvOpen '{"current":null,"projects":[],"timelines":[]}'
        if ([string]$w.Answer.said -notmatch '^It is in Resolve as "A made up title v\d+"\.$' -or $w.Answer.ok -ne $true) { throw "it said: $($w.Answer.said)" }
        $names = Get-RvCallNames $w.Calls; if ($names -notcontains 'CreateProject' -or $names -notcontains 'CreateEmptyTimeline') { throw "calls: $($names -join ',')" }
        $cp = @($w.Calls.calls | Where-Object { $_[1] -eq 'CreateProject' })[0]; Test-RvSame $cp[2][0] $rvRec 'the project made'
    }
    Check 'Open in Resolve with the clip''s own project already open: built there, no project switched or made' {
        $w = Invoke-RvWorker 'open' $rvOpen ('{"current":"' + $rvRec + '","projects":["' + $rvRec + '"],"timelines":[]}')
        if ($w.Answer.ok -ne $true -or [string]$w.Answer.said -notmatch '^It is in Resolve as ') { throw "it said: $($w.Answer.said)" }
        $names = Get-RvCallNames $w.Calls; foreach ($bad in 'LoadProject', 'CreateProject') { if ($names -contains $bad) { throw "it called $bad" } }
    }
    Check 'Bring my notes in, the stand-in open on the clip''s project with one marker of his on the newest timeline: "1 note came in from Resolve." and the note is on the record' {
        $tl = [string](@((Get-ClipEntry $rvMf $rvBase).record.timelines | Sort-Object { [int]$_.version })[-1].name)
        $st = ConvertTo-Json -Compress -Depth 6 ([ordered]@{ current = $rvRec; project = $rvRec; timelines = @($tl); fps = 30; markers = [ordered]@{ '45' = [ordered]@{ name = 'tighter'; note = 'cut the pause'; color = 'Green'; customData = '' }; '10' = [ordered]@{ name = '01 the song'; note = 'plan'; color = 'Blue'; customData = 'clipstudio:plan' } } })
        $w = Invoke-RvWorker 'notes' $rvOpen $st
        Test-RvSame $w.Answer.said '1 note came in from Resolve.' 'said'
        $t = @((Get-ClipEntry $rvMf $rvBase).record.timelines | Where-Object { $_.name -eq $tl })[0]; $n = @($t.notes | Where-Object { $_ }); Test-RvSame $n.Count 1 'notes on the record'
        if ([string]$n[0].text -notmatch 'tighter: cut the pause$') { throw "the note: $($n[0].text)" }
        $w = Invoke-RvWorker 'notes' $rvOpen $st; Test-RvSame $w.Answer.said 'Those notes are already in. None are new.' 'the second time'
    }
    Check 'Resolve not open (the stub): Open writes the timeline file and asks no Resolve; Notes says "DaVinci Resolve is not open."' {
        $w = Invoke-RvWorker 'open' '{"installed":true,"running":false,"api":true}' '{"current":null}'
        Test-RvSame $w.Answer.said 'DaVinci Resolve is not open. The timeline file is written: in Resolve, File > Import > Timeline.' 'open'; if ($w.Calls) { throw 'the stand-in Resolve was asked' }
        $w = Invoke-RvWorker 'notes' '{"installed":true,"running":false,"api":true}' '{"current":null}'; Test-RvSame $w.Answer.said 'DaVinci Resolve is not open.' 'notes'; Test-RvSame $w.Answer.ok $false 'ok'
    }
    Check 'fail closed: with the stand-in''s state file missing the helper refuses in plain words and never loads Resolve''s own scripting part' {
        $w = Invoke-RvWorker 'open' $rvOpen $null
        if ([string]$w.Answer.said -notmatch 'the stand-in Resolve''s state file is not there') { throw "it said: $($w.Answer.said)" }
    }
}

if (-not (Test-Path -LiteralPath $rvFresh)) { Skip "the Resolve page's live checks (the test recordings folder $rvFresh is not on this machine)" }
else {
    # ---------- the fresh recordings: no timeline on record; the stand-in is not loaded without -TestHooks ----------
    $rs = $null
    try {
        $rvRecs = $rvFresh; $rs = Start-RvServer; $tokH = @{ 'X-Clip-Token' = $rs.Token }
        Check 'on the fresh recordings: no timeline on record (Count 0), and Resolve''s state is the engine''s own Get-ResolveInfo: the stand-in is NOT loaded without -TestHooks (and -Seam ResolveStub is refused without it)' {
            [IO.File]::WriteAllText($rvMode, 'open')
            $refused = $false; try { $x = Start-RvServer @('-Seam', "ResolveStub=$rvStub"); Stop-RvServer $x } catch { $refused = $true }; if (-not $refused) { throw '-Seam was accepted without -TestHooks' }
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json
            Test-RvSame $j.Count 0 'Count'; Test-RvSame @($j.Timelines).Count 0 'Timelines'; Test-RvSame @(Get-RvExpected $rvFresh).Count 0 'records with timelines'
            Test-RvSame $j.State.Running ([bool]$rvRealInfo.Running) 'Running (the engine''s, not the stand-in''s)'; Test-RvSame $j.State.Installed ([bool]$rvRealInfo.Installed) 'Installed'
            Test-RvSame $j.State.Said $(if ($rvRealInfo.Running) { 'DaVinci Resolve is open.' } else { 'DaVinci Resolve is not open.' }) 'Said'
            [void]$rvNotes.Add("on this machine Get-ResolveInfo says Running $($rvRealInfo.Running), Installed $($rvRealInfo.Installed), Edition '$($rvRealInfo.Edition)'")
            [IO.File]::WriteAllText($rvMode, 'closed')
        }
        Check 'the one line of guidance is the engine''s own (Resolve-Timeline.ps1 $script:ResolveByHand) in 12 words or fewer, the whole sentence beside it; what does not go across is the engine''s $script:ResolveNotAcross' {
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json
            Test-RvSame $j.GuideFull $script:ResolveByHand 'GuideFull'; Test-RvSame $j.NotAcross $script:ResolveNotAcross 'NotAcross'
            if (@($j.Guide -split '\s+').Count -gt 12) { throw "the shown line is $(@($j.Guide -split '\s+').Count) words" }
            if (-not $script:ResolveByHand.Contains('File > Import > Timeline')) { throw 'the engine''s line no longer says File > Import > Timeline: the short line must follow it' }
        }
        Check 'the page has no action: a POST under /api/resolve is refused (404) even with every guard right' {
            $sess = Get-RvSession $rs
            foreach ($p in '/api/resolve', '/api/resolve/open', '/api/resolve/notes', '/api/resolve/running') { $r = Invoke-RvPost $rs $sess $p '{}'; if ($r.Status -ne 404) { throw "$p answered $($r.Status)" } }
        }
        if ($rvEdgeExe) {
            $ed = $null
            try {
                $ed = Start-RvEdge ($rs.Url + '&page=resolve&menu=folded'); Wait-RvReady $ed 'resolve'
                Check 'probe, no timelines: one grey line at the top left where the list would be (not centred), and the state line first, as today' {
                    $m = Invoke-RvJs $ed "var e = document.getElementById('rv-empty'), l = document.getElementById('rv-list'), s = document.getElementById('rv-state'); return { empty: e && e.textContent, tip: e && e.title, align: getComputedStyle(e).textAlign, dx: e.getBoundingClientRect().left - l.getBoundingClientRect().left, dy: e.getBoundingClientRect().top - l.getBoundingClientRect().top, state: s.textContent, stateTop: s.getBoundingClientRect().top - document.getElementById('page-resolve').getBoundingClientRect().top };"
                    Test-RvSame $m.empty 'No Resolve timelines yet. Open in Resolve is under Library, Finished.' 'empty line'
                    if ($m.align -eq 'center' -or $m.dx -gt 2 -or $m.dy -gt 8) { throw "the empty line is $($m.dx), $($m.dy) px in, aligned $($m.align)" }
                    if (@($m.empty -split '\s+').Count -gt 12) { throw 'the empty line is over 12 words' }
                    Test-RvSame $m.state $(if ($rvRealInfo.Running) { 'DaVinci Resolve is open.' } else { 'DaVinci Resolve is not open.' }) 'state line'; if ($m.stateTop -gt 6) { throw "the state line is $($m.stateTop) px down" }
                }
            } finally { Stop-RvEdge $ed }
        }
    } finally { Stop-RvServer $rs }

    # ---------- a copy of the records with timelines on them, and the stand-in Resolve ----------
    $rvRecs = Join-Path $rvTmp 'recs'; $rec = '2026-10-17 22-19-16'; $hl = Join-Path $rvRecs "Highlights\$rec"
    [void](New-Item -ItemType Directory -Force (Join-Path $hl 'Formatted'))
    foreach ($f in 'clips.json', 'moments.json', 'seats.json', 'understanding.json') { $s = Join-Path (Join-Path $rvFresh "Highlights\$rec") $f; if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination $hl } }
    $mf = Join-Path $hl 'clips.json'; $b1 = "$rec highlight 01 at 0-09-47"; $b3 = "$rec highlight 03 at 0-11-10"
    $wasRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $rvRecs
    try {
        [void](Add-ClipRecordTimeline $mf $b1 ([pscustomobject]@{ Timeline = "$b1 v1"; Version = 1; Layout = 'mix'; Project = $rec }) 'script' '' '' $true)
        [void](Set-ClipRecordTimelineImported $mf $b1 "$b1 v1" "$b1 v1 (2)")
        [void](Add-ClipTimelineNote $mf $b1 "$b1 v1" '[Resolve v1, frame 45, 1.5 s] Cut: start on the laugh' 45 1.5 'you')
        [void](Add-ClipTimelineNote $mf $b1 "$b1 v1" '[Resolve v1, frame 120, 4.0 s] Caption: the line is too long here, and this note runs on well past twelve words so it is cut' 120 4.0 'you')
        [void](Add-ClipTimelineNote $mf $b1 "$b1 v1" ('[Resolve v1, frame 300, 10.0 s] Sound: ' + ((1..30 | ForEach-Object { 'the music comes in far too loud under the line' }) -join ', and ') + ' (a long note, kept whole)') 300 10.0 'you')
        Start-Sleep -Milliseconds 1100      # the record's clock is to the second: the next timeline is newer
        $rd = Join-Path $hl 'Resolve'; [void](New-Item -ItemType Directory -Force $rd); [IO.File]::WriteAllText((Join-Path $rd "$b1 v2.fcpxml"), '<fcpxml version="1.9"/>')
        [void](Add-ClipRecordTimeline $mf $b1 ([pscustomobject]@{ Timeline = "$b1 v2"; Version = 2; Layout = 'mix'; Project = $rec }) 'fcpxml' (Join-Path $rd "$b1 v2.fcpxml") '' $false)
        [void](Add-ClipRecordTimeline $mf $b3 ([pscustomobject]@{ Timeline = "$b3 v1"; Version = 1; Layout = 'hook'; Project = $rec }) 'fcpxml' (Join-Path $rd "$b3 v1.fcpxml") '' $false)
    } finally { $env:CLIPSTUDIO_RECORDINGS = $wasRecs }
    $want = @(Get-RvExpected $rvRecs)

    $rs = $null
    try {
        [IO.File]::WriteAllText($rvMode, 'closed')
        $rs = Start-RvServer @('-TestHooks', '-Seam', "ResolveStub=$rvStub"); $tokH = @{ 'X-Clip-Token' = $rs.Token }
        $metaHash = (Get-FileHash -LiteralPath $mf -Algorithm SHA256).Hash; $filesBefore = @(Get-ChildItem -LiteralPath $rvRecs -Recurse -File | ForEach-Object { $_.FullName + '|' + $_.Length + '|' + $_.LastWriteTimeUtc.Ticks })
        Check "GET /api/resolve lists every timeline on record ($($want.Count)), newest first, field by field as Add-ClipRecordTimeline, Set-ClipRecordTimelineImported and Add-ClipTimelineNote wrote them" {
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json
            Test-RvSame $j.Count $want.Count 'Count'; if ($want.Count -ne 3) { throw "the copy has $($want.Count) timelines, not 3" }
            for ($i = 0; $i -lt $want.Count; $i++) {
                $a = @($j.Timelines)[$i]; $t = $want[$i].T; $e = $want[$i].E
                Test-RvSame $a.Name $t.name "$i Name"; Test-RvSame $a.Version $t.version "$i Version"; Test-RvSame $a.Layout $t.layout "$i Layout"; Test-RvSame $a.Made $t.made "$i Made"
                Test-RvSame $a.Project $t.project "$i Project"; Test-RvSame $a.Via $t.via "$i Via"; Test-RvSame $a.Imported ([bool]$t.imported) "$i Imported"
                Test-RvSame $a.ResolveName $(if ($t.PSObject.Properties['resolveName']) { $t.resolveName } else { '' }) "$i ResolveName"; Test-RvSame $a.File $t.fcpxml "$i File"
                Test-RvSame $a.FileThere ([bool]($t.fcpxml -and (Test-Path -LiteralPath (Join-Path (Join-Path (Split-Path $want[$i].Mf -Parent) 'Resolve') $t.fcpxml)))) "$i FileThere"
                Test-RvSame $a.Clip $e.clip "$i Clip"; Test-RvSame $a.Headline ([string]$e.title).Trim() "$i Headline"; Test-RvSame $a.Recording $rec "$i Recording"
                $song = ''; if ($e.moment -and $e.moment.song -and $e.moment.song.title) { $song = ([string]$e.moment.song.title).Trim() } elseif ($e.song -and $e.song.title) { $song = ([string]$e.song.title).Trim() }; Test-RvSame $a.Song $song "$i Song"
                $notes = @($t.notes | ForEach-Object { $_ } | Where-Object { $_ }); Test-RvSame @($a.Notes).Count $notes.Count "$i notes"
                for ($k = 0; $k -lt $notes.Count; $k++) { $n = @($a.Notes)[$k]; Test-RvSame $n.Text $notes[$k].text "$i note $k Text"; Test-RvSame $n.When $notes[$k].when "$i note $k When"; Test-RvSame $n.By $notes[$k].by "$i note $k By"; Test-RvSame $n.Frame $notes[$k].frame "$i note $k Frame" }
            }
            Test-RvSame (@($j.Timelines | ForEach-Object { "$($_.Name)=$($_.Clock)" }) -join ',') (@($want | ForEach-Object { "$($_.T.name)=$(if ($_.E.clip -like '* at 0-09-47') { '9:47' } else { '11:10' })" }) -join ',') 'Clock (the time in the recording, from the clip''s name)'
            Test-RvSame (@($j.Timelines | Where-Object { $_.FileThere } | ForEach-Object { $_.Name }) -join ',') "$b1 v2" 'FileThere (only the file that was written)'
        }
        Check 'Resolve''s state is the stand-in''s (loaded with -TestHooks): closed, then open with its edition in the tooltip; /api/resolve/running says the same' {
            $s = (Invoke-RvRaw $rs.Port '/api/resolve/running' $tokH).Text | ConvertFrom-Json; Test-RvSame $s.Running $false 'Running closed'; Test-RvSame $s.Said 'DaVinci Resolve is not open.' 'Said closed'
            [IO.File]::WriteAllText($rvMode, 'open')
            $s = (Invoke-RvRaw $rs.Port '/api/resolve/running' $tokH).Text | ConvertFrom-Json; Test-RvSame $s.Running $true 'Running open'; Test-RvSame $s.Said 'DaVinci Resolve is open.' 'Said open'; if ($s.SaidFull -notmatch 'Studio') { throw "SaidFull: $($s.SaidFull)" }
            $j = (Invoke-RvRaw $rs.Port '/api/resolve' $tokH).Text | ConvertFrom-Json; Test-RvSame $j.State.Running $true 'State.Running'
            [IO.File]::WriteAllText($rvMode, 'closed')
        }
        if ($rvEdgeExe) {
            $ed = $null
            try {
                $ed = Start-RvEdge ($rs.Url + '&page=resolve&menu=folded'); Wait-RvReady $ed 'resolve'
                Check 'probe: every timeline is a row with its name, what the clip is (the song, not a filler, when no headline is written), when it was built, where it is, and its notes; none is cut short' {
                    $m = Invoke-RvJs $ed "var rows = []; document.querySelectorAll('#rv-list .rv-row').forEach(function (r) { rows.push({ name: r.querySelector('.rv-name').textContent, what: r.querySelector('.rv-what').textContent, facts: r.querySelector('.rv-facts').textContent, notes: Array.prototype.map.call(r.querySelectorAll('.rv-note-text'), function (n) { return { text: n.textContent, h: n.getBoundingClientRect().height, ov: getComputedStyle(n).textOverflow, ws: getComputedStyle(n).whiteSpace, tip: n.title }; }), none: !!r.querySelector('.rv-nonotes') }); }); return { head: document.getElementById('rv-head').textContent, rows: rows };"
                    Test-RvSame $m.head 'Timelines built from your clips [3]' 'heading'
                    Test-RvSame @($m.rows).Count 3 'rows'
                    Test-RvSame (@($m.rows | ForEach-Object { $_.name }) -join ' | ') (@($want | ForEach-Object { $_.T.name }) -join ' | ') 'names in order'
                    $by = @{}; foreach ($r in $m.rows) { $by[$r.name] = $r }
                    $v2 = $by["$b1 v2"]; $v1 = $by["$b1 v1"]; $h3 = $by["$b3 v1"]
                    Test-RvSame $v2.what "Let Me Love U Better, 9:47 in the recording, $rec" 'what the clip is'
                    if ($v2.facts -notmatch '^Built \w{3} \d{1,2} \w{3}, \d{1,2}:\d\d (AM|PM), file written: .+ v2\.fcpxml, mix$') { throw "facts of v2: $($v2.facts)" }
                    if ($h3.facts -notmatch 'file gone: .+, hook$') { throw "facts of the hook: $($h3.facts)" }
                    if ($v1.facts -notmatch ', in Resolve as .+ v1 \(2\), mix$') { throw "facts of v1: $($v1.facts)" }
                    Test-RvSame @($v1.notes).Count 3 'notes on v1'; foreach ($n in $v1.notes) { if ($n.ov -eq 'ellipsis' -or $n.ws -eq 'nowrap' -or $n.text -match '\.\.\.') { throw "a note is cut: $($n.ov) $($n.ws) $($n.text)" } }
                    $long = @($v1.notes | Where-Object { $_.text -match 'a long note, kept whole' })[0]; $short = @($v1.notes | Where-Object { $_.text -match 'start on the laugh' })[0]; if (-not $long -or -not $short) { throw 'the two notes are not shown whole' }; if ($long.text -notmatch 'kept whole\)$') { throw 'the long note is cut at its end' }; if ($long.h -le $short.h * 2) { throw "the long note did not wrap: $($long.h) px against $($short.h)" }
                    if (-not $v2.none -or -not $h3.none -or $v1.none) { throw 'a timeline with no notes does not say so (or one with notes does)' }
                }
                Check 'probe: the page has no control of its own (today''s tab has none); Tab never stops inside it; nothing on it carries an inline handler' {
                    $c = Invoke-RvJs $ed "return document.querySelectorAll('#page-resolve button, #page-resolve input, #page-resolve textarea, #page-resolve select, #page-resolve a[href], #page-resolve [tabindex]').length;"
                    Test-RvSame $c 0 'controls'
                    [void](Invoke-RvJs $ed "document.body.focus(); return 1;")
                    $inside = 0; for ($i = 0; $i -lt 16; $i++) { Send-RvKey $ed 'Tab'; if (Invoke-RvJs $ed "return !!(document.activeElement && document.activeElement.closest && document.activeElement.closest('#page-resolve'));") { $inside++ } }
                    Test-RvSame $inside 0 'Tab stops inside the page'
                    $bad = Invoke-RvJs $ed "var bad = []; document.querySelectorAll('#page-resolve *').forEach(function (n) { if (n.tagName === 'SCRIPT') { bad.push('script'); } for (var i = 0; i < n.attributes.length; i++) { if (/^on/i.test(n.attributes[i].name)) { bad.push(n.tagName + ' ' + n.attributes[i].name); } } }); return bad;"
                    if (@($bad).Count) { throw "found: $(@($bad) -join ', ')" }
                }
                Check 'probe: while the page is shown it looks again (Resolve opened: the line says so within 5 s); after leaving it stops looking' {
                    [IO.File]::WriteAllText($rvMode, 'open')
                    $m = Invoke-RvJs $ed "var t0 = performance.now(); while (performance.now() - t0 < 6000 && document.getElementById('rv-state').textContent !== 'DaVinci Resolve is open.') { await new Promise(function (r) { setTimeout(r, 100); }); } return { text: document.getElementById('rv-state').textContent, ms: Math.round(performance.now() - t0), tip: document.getElementById('rv-state').title };" 15000
                    Test-RvSame $m.text 'DaVinci Resolve is open.' 'state after Resolve opened'; [void]$rvNotes.Add("the page saw Resolve open after $($m.ms) ms (it looks every 2 s)")
                    if ($m.tip -notmatch 'cannot show its window inside this page') { throw "tooltip: $($m.tip)" }
                    [IO.File]::WriteAllText($rvMode, 'closed')
                    $m = Invoke-RvJs $ed "document.querySelector('.menu-row[data-page=socials]').click(); await new Promise(function (r) { setTimeout(r, 3000); }); return { shown: window.ClipResolvePage.state.shown, text: document.getElementById('rv-state').textContent };" 15000
                    Test-RvSame $m.shown $false 'still looking after leaving'; Test-RvSame $m.text 'DaVinci Resolve is open.' 'the hidden page was not redrawn after leaving'
                    $m = Invoke-RvJs $ed "document.querySelector('.menu-row[data-page=resolve]').click(); await new Promise(function (r) { setTimeout(r, 1500); }); return document.getElementById('rv-state').textContent;" 15000
                    Test-RvSame $m 'DaVinci Resolve is not open.' 'coming back reads again'
                }
            } finally { Stop-RvEdge $ed }
        } else { Skip 'the Resolve page probe (Microsoft Edge is not on this machine)' }
        Check 'the page wrote nothing: the copy of the records and every file beside them are as they were (clips.json byte for byte)' {
            Test-RvSame (Get-FileHash -LiteralPath $mf -Algorithm SHA256).Hash $metaHash 'clips.json'
            $after = @(Get-ChildItem -LiteralPath $rvRecs -Recurse -File | ForEach-Object { $_.FullName + '|' + $_.Length + '|' + $_.LastWriteTimeUtc.Ticks })
            Test-RvSame ($after -join "`n") ($filesBefore -join "`n") 'the files'
        }
    } finally { Stop-RvServer $rs }
}
$env:CLIPSTUDIO_STUB_MODE_FILE = $rvWasMode
foreach ($n in $rvNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $rvTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
