# Home-Model.ps1 (the Recordings page's model) and the scripts of piece P4 (After-Stream.ps1 -NoDialog, the run file and the stop file, the splitter without its windows,
# Check-Setup.ps1, the strings Find-Highlights.ps1 writes), each against what Clip-Home.ps1 itself does today, in this process: Clip-Home.ps1 is a window, so the functions it
# alone has are read out of it by the PowerShell parser and defined here as they are written there. A Mac's branches are checked by shadowing Test-ClipIsWindows /
# Test-ClipIsMac in a child scope. Nothing of the app's own is touched: made-up recordings, pictures and run files in a temp folder; the fresh test recordings are only read;
# no window is opened (the sign-in is only ever asked with -DryRun or with no Claude tool). Run on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Home-Model-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Home-Model-Tests.ps1
# ASCII-only source.
$hmAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($hmAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Recordings model and After-Stream without its windows (PowerShell $($PSVersionTable.PSVersion)):"

$hmRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$hmTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-home-model-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $hmTmp)
$hmEnvWas = @{}; foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_CACHE_DIR', 'CLIP_JOBS_DIR', 'CLIP_CLAUDE_EXE') { $hmEnvWas[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
$env:CLIPSTUDIO_RECORDINGS = $hmRecs; $env:CLIP_CACHE_DIR = Join-Path $hmTmp 'cache'; $env:CLIP_JOBS_DIR = Join-Path $hmTmp 'jobs'; $env:CLIP_CLAUDE_EXE = Join-Path $hmTmp 'no-claude-here.exe'
. (Join-Path $root 'Common.ps1')
. (Join-Path $root 'Home-Model.ps1')
$hmHomeAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Clip-Home.ps1'), [ref]$null, [ref]$null)
function Get-HmWpfFunction([string]$Name) {
    $f = $hmHomeAst.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $Name }, $true) | Select-Object -First 1
    if (-not $f) { throw "Clip-Home.ps1 has no function $Name" }
    return $f.Extent.Text
}
$folder = Get-RecordingFolder      # Clip-Home.ps1's Get-Recordings reads $folder
foreach ($n in 'Get-Recordings', 'Get-RecWhen', 'ConvertTo-ActivityLine', 'Remove-RepeatedActivity', 'Test-KeySaved') { . ([scriptblock]::Create((Get-HmWpfFunction $n))) }
function Test-HmSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
$hmExe = Get-ClipHostExe
function Invoke-HmChild([string[]]$Argv, [int]$TimeoutMs = 120000) {
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $hmExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.Arguments = (@('-NoProfile', '-ExecutionPolicy', 'Bypass') + $Argv | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutMs)) { try { $p.Kill() } catch { }; throw "the child did not end in $($TimeoutMs / 1000) s" }
    [void]$o.Wait(5000); [void]$e.Wait(5000)
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $o.Result; Err = $e.Result }
}
$hmFf = $null; try { $hmFf = Get-ClipFfmpeg } catch { $hmFf = $null }
$hmNotes = New-Object Collections.ArrayList

try {
    # ---------- the moved blocks, against Clip-Home.ps1's own functions ----------
    Check 'Get-HomeRecordings is Clip-Home.ps1''s Get-Recordings on the fresh recordings (names, clips found, parts, in order); the when and size lines are its own' {
        $want = @(Get-Recordings); $got = @(Get-HomeRecordings)
        if (-not $want.Count) { throw 'the fresh recordings folder lists no recording' }
        Test-HmSame $got.Count $want.Count 'how many'
        for ($i = 0; $i -lt $want.Count; $i++) {
            Test-HmSame $got[$i].File.FullName $want[$i].File.FullName "row $i"; Test-HmSame $got[$i].Highlights $want[$i].Highlights "row $i clips"; Test-HmSame $got[$i].Parts $want[$i].Parts "row $i parts"
            Test-HmSame (Get-HomeRecWhen $got[$i].File) (Get-RecWhen $want[$i].File) "row $i when"
            Test-HmSame (Get-HomeRecSize $got[$i].File) $(if ($want[$i].File.Length -ge 1e9) { '{0:N1} GB' -f ($want[$i].File.Length / 1e9) } else { '{0:N0} MB' -f ($want[$i].File.Length / 1e6) }) "row $i size"
        }
        if (Find-HomeRecording '..\Common.ps1') { throw 'a path that is not a recording was found' }
        Test-HmSame (Find-HomeRecording $want[0].File.Name).File.FullName $want[0].File.FullName 'Find-HomeRecording'
        [void]$hmNotes.Add("fresh recordings: $($want.Count)")
    }
    Check 'ConvertTo-HomeActivityLine and Remove-HomeRepeatedActivity say each log line as Clip-Home.ps1 does (every rule, and the fallback that strips paths and numbers)' {
        $lines = @('2026-11-28 09:01:02  [stream] 2026-10-17 22-19-16.mkv: finished (7.3 GB)', '2026-11-28 09:01:03  [stream] 2026-10-17 22-19-16.mkv: finding highlights',
            '2026-11-28 09:30:00  [format] x highlight 03 at 0-11-10.mp4 -> C:\v\Formatted\x highlight 03 at 0-11-10 mix 9x16.mp4', '2026-11-28 09:31:00  [check] highlight 03 at 0-11-10 CHECK: passed all',
            '2026-11-28 09:31:30  [check] highlight 03 at 0-11-10 CHECK: passed all', '2026-11-28 13:15:00  [resolve] fitted to the window', '2026-11-28 13:16:00  [home] something only the window needs',
            '2026-11-28 14:02:00  [stream] 2026-10-17 22-19-16.mkv: done - 5 highlights found, 5 edited versions made.',      # the FAILED line is not here: the model no longer shows the exception's text (Engine-Leftovers-Tests.ps1)
            '2026-11-28 14:04:00  [highlights] a.mkv: the run waits after Story, as Settings asks: 3 moment(s) picked and written down', '2026-11-28 14:05:00  [seats] clip sent back to the Editor by you, with the note "tighter"',
            '2026-11-28 14:06:00  [highlights] something new happened to 4 clips in C:\x\y.mp4 at 12:30', '2026-11-28 23:59:00  Saved last 2 minutes', 'not a log line')
        foreach ($l in $lines) { Test-HmSame (ConvertTo-HomeActivityLine $l) (ConvertTo-ActivityLine $l) $l }
        $said = @($lines | ForEach-Object { ConvertTo-ActivityLine $_ } | Where-Object { $_ })
        Test-HmSame ((Remove-HomeRepeatedActivity $said) -join ' / ') ((Remove-RepeatedActivity $said) -join ' / ') 'repeats removed'
        $log = Join-Path $hmTmp 'activity.log'; [IO.File]::WriteAllText($log, (($lines -join "`r`n") + "`r`n"))
        Test-HmSame ((Get-HomeActivity $log) -join ' / ') ((@(Remove-RepeatedActivity $said) | Select-Object -Last 5) -join ' / ') 'the last five'
    }
    Check 'the found clips of a recording (time, headline or song, rank order, at most six then "and N more"), the chips and the count lines, on made-up clips' {
        $rd = Join-Path $hmTmp 'recs'; $hd = Join-Path $rd 'Highlights\2026-11-02 21-30-15'; [void](New-Item -ItemType Directory -Force $hd)
        $f = Join-Path $rd '2026-11-02 21-30-15.mkv'; [IO.File]::WriteAllBytes($f, [byte[]](1..100))
        $rows = @(); foreach ($k in 1..8) { $c = "2026-11-02 21-30-15 highlight {0:00} at 0-{1:00}-10" -f $k, $k; [IO.File]::WriteAllText((Join-Path $hd "$c.mp4"), 'x'); $rows += [ordered]@{ clip = $c; title = $(if ($k -eq 2) { '' } else { "Clip $k" }); moment = @{ song = @{ title = "Song $k" } } } }
        [IO.File]::WriteAllText((Join-Path $hd 'clips.json'), (ConvertTo-Json @($rows) -Depth 5))
        $l = Get-HomeFoundList (Get-Item -LiteralPath $f)
        Test-HmSame @($l.Clips).Count 6 'six listed'; Test-HmSame $l.More 2 'and 2 more'; Test-HmSame (@($l.Clips)[1].At) '2:10' 'At'; Test-HmSame (@($l.Clips)[1].Title) '' 'no headline'; Test-HmSame (@($l.Clips)[1].Song) 'Song 2' 'the song instead'
        $r = [pscustomobject]@{ File = (Get-Item -LiteralPath $f); Highlights = 8; Parts = 0 }
        Test-HmSame ((Get-HomeRecChips $r | ForEach-Object { $_.Text }) -join '|') '8 clips' 'chips'
        $c = Get-HomeRecCounts $r; Test-HmSame $c.CountText '8 clips found' 'CountText'; Test-HmSame $c.SplitText 'Under 1 GB: no need to split' 'SplitText'; Test-HmSame $c.Splittable $false 'Splittable'
        $big = [pscustomobject]@{ File = [pscustomobject]@{ Length = 2e9 }; Highlights = 1; Parts = 0 }
        Test-HmSame ((Get-HomeRecChips $big | ForEach-Object { $_.Text }) -join '|') '1 clip|not split' 'chips over 1 GB (M24b: was 1 clips)'; Test-HmSame (Get-HomeRecCounts $big).SplitText 'Not split yet' 'SplitText over 1 GB'
        Test-HmSame (Get-HomeSummary 5 2) 'All recordings: 5 found, 2 ready to post.' 'Summary'
    }
    Check 'M28: Get-HomeFoundList says Unreadable for a clips.json that is not JSON, and reads a good one whole, never Unreadable and never "no record" (M28b), while another thread replaces it again and again for 2 s (Save-TextSafe)' {
        $rd = Join-Path $hmTmp 'm28recs'; $hd = Join-Path $rd 'Highlights\2026-11-01 10-00-00'; [void](New-Item -ItemType Directory -Force $hd)
        $f = Join-Path $rd '2026-11-01 10-00-00.mkv'; [IO.File]::WriteAllBytes($f, [byte[]](1..100)); $fi = Get-Item -LiteralPath $f; $mf = Join-Path $hd 'clips.json'
        $sil = @{ n = 0 }; function Add-SilentError { param($e) $sil.n++ }      # shadowed here: nothing is written to the tree's errors.log
        $ra = @(); $rb = @()
        foreach ($k in 1..3) { $c = "2026-11-01 10-00-00 highlight {0:00} at 0-{1:00}-10" -f $k, $k; [IO.File]::WriteAllText((Join-Path $hd "$c.mp4"), 'x'); $ra += [ordered]@{ clip = $c; title = "A $k " + ('a' * 2000) }; $rb += [ordered]@{ clip = $c; title = "B $k " + ('b' * 6000) } }
        $ta = ConvertTo-Json @($ra) -Depth 5; $tb = ConvertTo-Json @($rb) -Depth 5
        [IO.File]::WriteAllText($mf, '[{"clip": "2026-11-01 10-00-00 highlight 01 at 0-01-10", "title": ')
        $l = Get-HomeFoundList $fi; Test-HmSame $l.Unreadable $true 'Unreadable, broken JSON'; Test-HmSame $sil.n 1 'the error noted'
        Save-TextSafe $mf $ta; $l = Get-HomeFoundList $fi; Test-HmSame $l.Unreadable $false 'Unreadable, good JSON'; Test-HmSame @($l.Clips).Count 3 'clips, good JSON'
        $wText = 'param($body, $p, $ta, $tb, $st) Set-Item -Path function:Save-TextSafe -Value ([scriptblock]::Create($body)); $i = 0; $bad = 0; $until = [DateTime]::UtcNow.AddSeconds(2); while ([DateTime]::UtcNow -lt $until) { $i++; try { Save-TextSafe $p $(if ($i % 2) { $tb } else { $ta }) } catch { $bad++ } }; $st.Writes = $i; $st.WriteBad = $bad; $st.Done = $true'
        $st = [hashtable]::Synchronized(@{ Done = $false; Writes = 0; WriteBad = 0 })
        $w = [PowerShell]::Create(); [void]$w.AddScript($wText).AddArgument([string]${function:Save-TextSafe}).AddArgument($mf).AddArgument($ta).AddArgument($tb).AddArgument($st); $wh = $w.BeginInvoke()
        $n = 0; $unread = 0; $noRec = 0; $short = 0; $mixed = 0; $until = [DateTime]::UtcNow.AddSeconds(30)
        try {
            while (-not $st.Done -and [DateTime]::UtcNow -lt $until) {
                $l = Get-HomeFoundList $fi; $n++
                if ($l.Unreadable) { $unread++; continue }
                if ($l.NoRecord) { $noRec++; continue }      # M28b: Test-FileSteady before the read, so a file being replaced is never taken for missing
                if (@($l.Clips).Count -ne 3) { $short++; continue }
                if (@($l.Clips | ForEach-Object { ([string]$_.Title).Substring(0, 1) } | Select-Object -Unique).Count -ne 1) { $mixed++ }
            }
        } finally { [void]$w.EndInvoke($wh); $w.Dispose() }
        [void]$hmNotes.Add("M28: $n reads of the found list beside $($st.Writes) replacements ($($st.WriteBad) failed); $noRec said no clips.json")
        Test-HmSame $unread 0 "reads that were Unreadable (of $n; $($sil.n - 1) error(s) noted)"; Test-HmSame $noRec 0 'reads that said no clips.json (M28b)'; Test-HmSame $short 0 'reads with clips missing'; Test-HmSame $mixed 0 'reads that mixed two versions'; Test-HmSame $st.WriteBad 0 'replacements that failed'
        if ($n -lt 20 -or $st.Writes -lt 20) { throw "too little was done to show anything: $n reads, $($st.Writes) replacements" }
    }
    Check 'M24b: one found clip or one part reads in the singular (1 clip, 1 part), 2 in the plural, and 0 keeps its own words (no clips yet, No clips found yet, no part chip)' {
        $f = [pscustomobject]@{ Length = 100 }
        foreach ($t in @(@(0, 'no clips yet', 'No clips found yet'), @(1, '1 clip', '1 clip found'), @(2, '2 clips', '2 clips found'))) {
            $r = [pscustomobject]@{ File = $f; Highlights = $t[0]; Parts = 0 }
            Test-HmSame ((Get-HomeRecChips $r | ForEach-Object { $_.Text }) -join '|') $t[1] "chips, $($t[0]) found"; Test-HmSame (Get-HomeRecCounts $r).CountText $t[2] "CountText, $($t[0]) found"
        }
        foreach ($t in @(@(0, 'no clips yet', 'Under 1 GB: no need to split'), @(1, 'no clips yet|1 part', 'Split into 1 part'), @(2, 'no clips yet|2 parts', 'Split into 2 parts'))) {
            $r = [pscustomobject]@{ File = $f; Highlights = 0; Parts = $t[0] }
            Test-HmSame ((Get-HomeRecChips $r | ForEach-Object { $_.Text }) -join '|') $t[1] "chips, $($t[0]) parts"; Test-HmSame (Get-HomeRecCounts $r).SplitText $t[2] "SplitText, $($t[0]) parts"
        }
    }
    Check 'what each of the three buttons asks After-Stream.ps1 for is Clip-Home.ps1''s (Process stream: clips, and parts when over 1 GB and not split; Find clips; Split into parts only when it needs it)' {
        $small = [pscustomobject]@{ File = [pscustomobject]@{ Length = 5e8 }; Parts = 0 }; $big = [pscustomobject]@{ File = [pscustomobject]@{ Length = 2e9 }; Parts = 0 }; $split = [pscustomobject]@{ File = [pscustomobject]@{ Length = 2e9 }; Parts = 3 }
        Test-HmSame (Get-HomeProcessDo $big 'process').Do 'highlights,split' 'process, big'; Test-HmSame (Get-HomeProcessDo $small 'process').Do 'highlights' 'process, small'; Test-HmSame (Get-HomeProcessDo $split 'process').Do 'highlights' 'process, split already'
        Test-HmSame (Get-HomeProcessDo $big 'find').Do 'highlights' 'find'; Test-HmSame (Get-HomeProcessDo $big 'split').Do 'split' 'split'
        Test-HmSame (Get-HomeProcessDo $small 'split').Error 'Under 1 GB: no need to split.' 'split, small'; Test-HmSame (Get-HomeProcessDo $split 'split').Error 'Already split into parts.' 'split, split already'
        Test-HmSame (Get-HomeProcessDo $big 'render').Error 'Process stream, Find clips or Split into parts.' 'a bad choice'
    }
    Check 'the API key on Windows is exactly today''s (Clip-Home.ps1 Test-KeySaved: the user''s or the machine''s environment); the key store is there' {
        if (-not (Test-ClipIsWindows)) { Skip 'not Windows: the Windows key store answer was not compared'; return }
        if (Get-Command Test-AiKeyThere -ErrorAction SilentlyContinue) { Skip 'this build has Platform.ps1 Test-AiKeyThere: the answer is its own'; return }
        Test-HmSame (Test-HomeKeySaved) (Test-KeySaved) 'Test-HomeKeySaved'; Test-HmSame (Test-HomeKeyStore) $true 'Test-HomeKeyStore'
        Test-HmSame (Get-HomeMachine).CamRecording $true 'camera recording offered on Windows'
    }
    Check 'a Mac (Test-ClipIsWindows shadowed): no key store until Platform.ps1 has one, camera recording withdrawn, the sign-in is a Terminal window' {
        & {
            function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }
            if (Get-Command Save-AiKey -ErrorAction SilentlyContinue) { Skip 'this build has Platform.ps1''s key store: its own Mac branch is P1''s to check'; return }
            Test-HmSame (Test-HomeKeyStore) $false 'Test-HomeKeyStore'; Test-HmSame (Test-HomeKeySaved) $false 'Test-HomeKeySaved'
            $m = Get-HomeMachine; Test-HmSame $m.CamRecording $false 'CamRecording'; Test-HmSame $m.KeyStore $false 'KeyStore'; Test-HmSame $m.Windows $false 'Windows'
            $fake = Join-Path $hmTmp "it's claude"; [IO.File]::WriteAllText($fake, ''); $env:CLIP_CLAUDE_EXE = $fake
            try { $c = Start-ClaudeSignIn -DryRun } finally { $env:CLIP_CLAUDE_EXE = Join-Path $hmTmp 'no-claude-here.exe' }
            Test-HmSame $c.ok $true 'sign-in ok'
            if ($c.command -notmatch '^osascript -e tell application \\"Terminal\\" to do script \\"' -and $c.command -notmatch '^osascript -e tell application "Terminal" to do script "') { throw "the command: $($c.command)" }
            if ($c.command -notmatch [regex]::Escape("auth login --claudeai")) { throw "no sign-in in: $($c.command)" }
            if ($c.command -notmatch [regex]::Escape("'\\''")) { throw "the quote in the tool's path is not escaped for the shell: $($c.command)" }
        }
        if (-not (Test-ClipIsWindows) -and -not (Test-ClipIsMac)) { return }
        Test-HmSame (Test-ClipIsWindows) ([IO.Path]::DirectorySeparatorChar -eq '\') 'the shadow ended with its scope'
    }
    Check 'Connect with my Claude login: no Claude tool, no window, today''s words; with one, Windows opens a PowerShell window running "claude auth login --claudeai" (asked with -DryRun only: nothing is opened)' {
        $s = Start-ClaudeSignIn; Test-HmSame $s.ok $false 'ok without the tool'; Test-HmSame $s.said "The Claude tool was not found on this $(if (Test-ClipIsMac) { 'Mac' } else { 'PC' })." 'said'
        $fake = Join-Path $hmTmp 'claude.exe'; [IO.File]::WriteAllText($fake, ''); $env:CLIP_CLAUDE_EXE = $fake
        try { $c = Start-ClaudeSignIn -DryRun -Platform windows } finally { $env:CLIP_CLAUDE_EXE = Join-Path $hmTmp 'no-claude-here.exe' }
        if (-not $c.command.StartsWith((Get-ClipHostExe) + ' -NoProfile -ExecutionPolicy Bypass -Command ')) { throw "the command: $($c.command)" }
        if ($c.command -notmatch [regex]::Escape("& '$fake' auth login --claudeai")) { throw "no sign-in in: $($c.command)" }
        if ($c.command -notmatch [regex]::Escape("Where-Object { `$_.Name -match '^(CLAUDE|ANTHROPIC)' }")) { throw 'this app''s Claude settings are not cleared first, as today' }
        Test-HmSame $c.said 'Finish signing in, in the browser.' 'said'
    }
    Check 'no Claude tool: the words name this machine, "this Mac" on a Mac and "this PC" on Windows (the per-test seam; M7''s words, JOIN 3)' {
        $hmPl = @($env:CLIP_PLATFORM_TEST, $env:CLIP_PLATFORM)
        try { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; Test-HmSame (Start-ClaudeSignIn).said 'The Claude tool was not found on this Mac.' 'a Mac'
              $env:CLIP_PLATFORM = 'windows'; Test-HmSame (Start-ClaudeSignIn).said 'The Claude tool was not found on this PC.' 'Windows' }
        finally { $env:CLIP_PLATFORM_TEST = $hmPl[0]; $env:CLIP_PLATFORM = $hmPl[1] } }
    Check 'the camera note (After.CamNote) is said only where the camera''s switch and its set-up button are offered: on Windows today''s words; on a Mac (the per-test seam) none (M17 item 4, M20)' {
        $hmPl = @($env:CLIP_PLATFORM_TEST, $env:CLIP_PLATFORM); $hmSf = $script:SettingsFile
        try {
            $script:SettingsFile = Join-Path $hmTmp 'cam-settings.json'; [IO.File]::WriteAllText($script:SettingsFile, '{}')
            $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'windows'
            Test-HmSame (Test-HomeCamRecording) $true 'offered on Windows'; Test-HmSame (Get-HomeAfterStream).CamNote 'Not set up yet: press the button below' 'Windows, no camera'
            [IO.File]::WriteAllText($script:SettingsFile, '{"camDevice":"Cam Link 4K"}'); Test-HmSame (Get-HomeAfterStream).CamNote 'Camera: Cam Link 4K' 'Windows, a camera'
            $env:CLIP_PLATFORM = 'mac'
            Test-HmSame (Test-HomeCamRecording) $false 'offered on a Mac'; Test-HmSame (Get-HomeMachine).CamRecording $false 'Get-HomeMachine on a Mac'; Test-HmSame (Get-HomeAfterStream).CamNote '' 'a Mac, a camera named'
            [IO.File]::WriteAllText($script:SettingsFile, '{}'); Test-HmSame (Get-HomeAfterStream).CamNote '' 'a Mac, no camera'
        } finally { $env:CLIP_PLATFORM_TEST = $hmPl[0]; $env:CLIP_PLATFORM = $hmPl[1]; $script:SettingsFile = $hmSf } }

    # ---------- the run file and the stop file ----------
    # a made-up recording's run lock is MACHINE-WIDE (Home-Model.ps1 Get-RecordingLockName: a named mutex, then a lock file in the shared temp folder), so each run of
    # this file names its recordings with a tag of its own: two copies of the suite on one PC never take each other's lock (JOIN 2's red after M4; JOIN 3)
    $hmRunTag = [Guid]::NewGuid().ToString('N').Substring(0, 8)
    Check 'a recording''s run file: one run per recording (a second Enter gets nothing), readable while held, gone at the end; a lock held by ANOTHER process is seen as busy, and not once it ends' {
        $rf = Join-Path $hmTmp "run 2026-11-04 10-00-00 $hmRunTag.mp4"
        $a = Enter-RecordingRun $rf; try {
            if (-not $a) { throw 'the first run got no lock' }
            if (Enter-RecordingRun $rf) { throw 'a second run got the lock' }
            Set-RecordingRunStage $a 'highlights' 'Finding clips' 42
            $g = Get-RecordingRun $rf; Test-HmSame $g.stage 'highlights' 'stage'; Test-HmSame $g.said 'Finding clips' 'said'; Test-HmSame $g.pct 42 'pct'; Test-HmSame $g.pid $PID 'pid'; Test-HmSame $g.recording $rf 'recording'
            Test-HmSame ([IO.Path]::GetFileName($a.File)) ('after-stream-' + (Get-RecordingRunKey $rf) + '.json') 'the run file''s name'
        } finally { Exit-RecordingRun $a }
        if (Get-RecordingRun $rf) { throw 'still a run after Exit' }
        if (@(Get-ChildItem -LiteralPath $env:CLIP_JOBS_DIR -File).Count) { throw "left behind: $(@(Get-ChildItem -LiteralPath $env:CLIP_JOBS_DIR -File | ForEach-Object Name) -join ', ')" }
        # another process holds it: a child of this PowerShell, which takes the run and waits
        $ready = Join-Path $hmTmp 'child-ready'
        $code = ". '$((Join-Path $root 'Common.ps1') -replace "'", "''")'; . '$((Join-Path $root 'Home-Model.ps1') -replace "'", "''")'; `$r = Enter-RecordingRun '$($rf -replace "'", "''")'; [IO.File]::WriteAllText('$($ready -replace "'", "''")', [string][bool]`$r); Start-Sleep -Seconds 8; Exit-RecordingRun `$r"
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $hmExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -Command `"$($code -replace '"', '\"')`""
        $psi.EnvironmentVariables['CLIP_JOBS_DIR'] = $env:CLIP_JOBS_DIR
        $p = [Diagnostics.Process]::Start($psi)
        try {
            $until = (Get-Date).AddSeconds(40); while (-not (Test-Path -LiteralPath $ready) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 200 }
            Test-HmSame ([IO.File]::ReadAllText($ready)) 'True' 'the child took the run'
            $g = Get-RecordingRun $rf; if (-not $g) { throw 'the other process''s run is not seen' }; Test-HmSame $g.pid $p.Id 'its pid'
            if (Enter-RecordingRun $rf) { throw 'this process got the lock the other one holds' }
            if (-not $p.WaitForExit(30000)) { throw 'the child did not end' }
            if (Get-RecordingRun $rf) { throw 'still a run after the other process ended' }
        } finally { if (-not $p.HasExited) { try { $p.Kill() } catch { } } }
        $s = Join-Path $hmTmp 'a.stop'; Test-HmSame (Test-RecordingStop $s) $false 'no stop file'; Test-HmSame (Test-RecordingStop '') $false 'none named'
        [IO.File]::WriteAllText($s, 'stop'); Test-HmSame (Test-RecordingStop $s) $true 'stop file there'
    }
    Check 'Test-RecordingBusy: a recording opened by another program is "in use", one with a run is "still working on it", otherwise nothing (Clip-Home.ps1:650-656''s words)' {
        $rf = Join-Path $hmTmp "2026-11-05 10-00-00 $hmRunTag.mp4"; [IO.File]::WriteAllBytes($rf, [byte[]](1..10)); $fi = Get-Item -LiteralPath $rf
        Test-HmSame (Test-RecordingBusy $fi) '' 'free'
        $fs = [IO.File]::Open($rf, 'Open', 'Read', 'Read'); try { Test-HmSame (Test-RecordingBusy $fi) 'It is in use right now.' 'open elsewhere' } finally { $fs.Dispose() }
        $a = Enter-RecordingRun $rf; try { Test-HmSame (Test-RecordingBusy $fi) 'Clip Studio is still working on it.' 'a run' } finally { Exit-RecordingRun $a }
    }

    Check 'Test-RecordingBusy: an app process is matched by the app folder as a whole path element and the recording as a whole file name, so <app>-other naming the same recording is not busy (stand-in process list, no real process read)' {
        $rf = Join-Path $hmTmp '2026-11-05 10-30-00.mp4'; [IO.File]::WriteAllBytes($rf, [byte[]](1..10)); $fi = Get-Item -LiteralPath $rf
        $app = $root.TrimEnd('\', '/'); $fwd = $app -replace '\\', '/'; $rfFwd = $rf -replace '\\', '/'
        $script:hmProcs = @()
        function Get-ClipHostProcess { return @($script:hmProcs) }
        $busyWord = 'Clip Studio is still working on it.'
        function Set-HmProc([string]$Line, [int]$ProcessId = 424242) { $script:hmProcs = @([pscustomobject]@{ ProcessId = $ProcessId; Name = 'pwsh'; CommandLine = $Line }) }
        Test-HmSame (Test-RecordingBusy $fi) '' 'no process at all'
        Set-HmProc ('pwsh -File "' + $app + '-other' + '\' + 'After-Stream.ps1" -Recording "' + $rf + '"'); Test-HmSame (Test-RecordingBusy $fi) '' 'a neighbour folder <app>-other naming the same recording'
        Set-HmProc ('pwsh -File "' + $app + 'x' + '\' + 'After-Stream.ps1" -Recording "' + $rf + '"'); Test-HmSame (Test-RecordingBusy $fi) '' 'a neighbour folder <app>x'
        Set-HmProc ('pwsh -File "/old/copy/' + $fwd + '/After-Stream.ps1" -Recording "' + $rf + '"'); Test-HmSame (Test-RecordingBusy $fi) '' 'the app path as the tail of a longer path'
        Set-HmProc ('pwsh -File "' + $app + '\' + 'After-Stream.ps1" -Recording "' + $rf + '"'); Test-HmSame (Test-RecordingBusy $fi) $busyWord 'the app folder, the recording'
        Set-HmProc ('pwsh -File "' + $fwd + '/After-Stream.ps1" -Recording "' + $rfFwd + '"'); Test-HmSame (Test-RecordingBusy $fi) $busyWord 'the same, forward slashes'
        Set-HmProc ('pwsh -WorkingDirectory "' + $app + '" -Recording "' + $rf + '"'); Test-HmSame (Test-RecordingBusy $fi) $busyWord 'the app folder at the end of a quoted argument'
        Set-HmProc ('pwsh -File ' + $app + '\' + 'After-Stream.ps1 -Recording ' + '\' + 'x' + '\' + '2026-11-05 10-30-00.mp4'); Test-HmSame (Test-RecordingBusy $fi) $busyWord 'unquoted arguments'
        Set-HmProc ('pwsh -File "' + $app + '\' + 'After-Stream.ps1" -Recording "' + $rf + '"') $PID; Test-HmSame (Test-RecordingBusy $fi) '' 'this process itself is never the answer'
        Set-HmProc ('pwsh -File "' + $app + '\' + 'After-Stream.ps1" -Recording "' + (Join-Path $hmTmp '2026-11-05 10-30-00-extra.mp4') + '"'); Test-HmSame (Test-RecordingBusy $fi) '' 'a recording whose name only begins with this one'
        Set-HmProc ('pwsh -File "' + $app + '\' + 'After-Stream.ps1" -Recording "' + (Join-Path $hmTmp 'x2026-11-05 10-30-00.mp4') + '"'); Test-HmSame (Test-RecordingBusy $fi) '' 'a recording whose name only ends with this one'
        Set-HmProc ('pwsh -File "' + $app + '\' + 'After-Stream.ps1" -Recording "' + (Join-Path $hmTmp '2026-11-05 10-30-01.mp4') + '"'); Test-HmSame (Test-RecordingBusy $fi) '' 'another recording, same folder'
        Set-HmProc ('pwsh -File "' + $app + '\' + 'After-Stream.ps1" -Recording "' + $rf + '"'); Test-HmSame (Test-RecordingBusy $fi) $busyWord 'and the first positive case again'
        # the text test alone: characters the pattern language reads as its own are matched as themselves
        $m = [pscustomobject]@{ BaseName = 'a.b (1)' }
        Test-HmSame (Test-RecordingCommandLine ('x "C:' + '\' + 'p' + '\' + 'app(1)' + '\' + 'f.ps1" "D:' + '\' + 'a.b (1).mp4"') $m ('C:' + '\' + 'p' + '\' + 'app(1)')) $true 'special characters, the real names'
        Test-HmSame (Test-RecordingCommandLine ('x "C:' + '\' + 'p' + '\' + 'app1' + '\' + 'f.ps1" "D:' + '\' + 'a.b (1).mp4"') $m ('C:' + '\' + 'p' + '\' + 'app(1)')) $false 'a parenthesis is not a group'
        Test-HmSame (Test-RecordingCommandLine ('x "C:' + '\' + 'p' + '\' + 'app(1)' + '\' + 'f.ps1" "D:' + '\' + 'aXb (1).mp4"') $m ('C:' + '\' + 'p' + '\' + 'app(1)')) $false 'a dot is not any character'
    }

    # ---------- After-Stream.ps1 without its windows ----------
    Check 'After-Stream.ps1 loads the WPF dialog library only when a window is wanted (never with -NoDialog), and every Windows-only call in it, Check-Setup.ps1 and Home-Model.ps1 is behind a Windows test' {
        $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'After-Stream.ps1'), [ref]$null, [ref]$null)
        $ui = @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.CommandAst] -and $a.InvocationOperator -eq 'Dot' -and $a.Extent.Text -match 'ClipSplitter\.UI\.ps1' }, $true))
        if ($ui.Count -ne 1) { throw "the dialog library is loaded $($ui.Count) times" }
        $par = $ui[0].Parent; while ($par -and $par -isnot [Management.Automation.Language.IfStatementAst]) { $par = $par.Parent }
        if (-not $par -or $par.Clauses[0].Item1.Extent.Text -ne '$UseDialog') { throw 'the dialog library is not loaded inside if ($UseDialog)' }
        $bad = '\$env:(APPDATA|LOCALAPPDATA|WINDIR|ProgramFiles)\b|Get-CimInstance|Threading\.Mutex|explorer\.exe|HKLM:|HKCU:|Get-PSDrive|Start-Process'
        foreach ($f in 'After-Stream.ps1', 'Check-Setup.ps1', 'Home-Model.ps1', 'Splitter\ClipSplitter.ps1') {
            $fa = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root $f), [ref]$null, [ref]$null)
            $hits = @($fa.FindAll({ param($a) ($a -is [Management.Automation.Language.CommandAst] -or $a -is [Management.Automation.Language.VariableExpressionAst] -or $a -is [Management.Automation.Language.TypeExpressionAst] -or $a -is [Management.Automation.Language.StringConstantExpressionAst] -or $a -is [Management.Automation.Language.ExpandableStringExpressionAst]) -and $a.Extent.Text -match $bad }, $true))
            $hits = @($hits | Where-Object { $o = $_; -not @($hits | Where-Object { $_ -ne $o -and $_.Extent.StartOffset -ge $o.Extent.StartOffset -and $_.Extent.EndOffset -le $o.Extent.EndOffset }).Count })      # the innermost only
            foreach ($h in $hits) {
                if ($f -like 'Splitter*' -and $h.Extent.StartLineNumber -gt 250) { continue }      # the splitter's own watcher (its main loop): the Windows bot, never run by a page or on a Mac
                $p = $h.Parent; $ok = $false
                while ($p) {
                    if ($p -is [Management.Automation.Language.IfStatementAst]) { foreach ($cl in $p.Clauses) { if ($cl.Item1.Extent.Text -match '^\(?Test-ClipIsWindows\)?$|^\$win$' -and $h.Extent.StartOffset -ge $cl.Item2.Extent.StartOffset -and $h.Extent.EndOffset -le $cl.Item2.Extent.EndOffset) { $ok = $true } } }
                    if ($p -is [Management.Automation.Language.SubExpressionAst] -and $p.Extent.Text -match '^\$\(if \(Test-ClipIsWindows\)') { $ok = $true }
                    $p = $p.Parent
                }
                if (-not $ok) { throw "$f line $($h.Extent.StartLineNumber): '$($h.Extent.Text)' is not behind a Windows test" }
            }
        }
    }
    Check 'After-Stream.ps1 -NoDialog with its stop file already there: starts nothing, writes { ok false, stopped true, said "Stopped." } to -ResultFile, leaves no run file, ends 0' {
        $rf = Join-Path $hmTmp '2026-11-06 10-00-00.mp4'; [IO.File]::WriteAllBytes($rf, [byte[]](1..100))
        $res = Join-Path $hmTmp 'as-stop.json'; $stop = Join-Path $hmTmp 'as.stop'; [IO.File]::WriteAllText($stop, 'stop')
        $c = Invoke-HmChild @('-File', (Join-Path $root 'After-Stream.ps1'), '-Path', $rf, '-Do', 'highlights', '-NoDialog', '-ResultFile', $res, '-StopFile', $stop)
        if (-not (Test-Path -LiteralPath $res)) { throw "no result (exit $($c.Code)): $($c.Err)" }
        $o = [IO.File]::ReadAllText($res) | ConvertFrom-Json
        Test-HmSame $o.ok $false 'ok'; Test-HmSame $o.stopped $true 'stopped'; Test-HmSame $o.said 'Stopped.' 'said'; Test-HmSame $o.recording '2026-11-06 10-00-00.mp4' 'recording'; Test-HmSame $c.Code 0 'exit code'
        if (@(Get-ChildItem -LiteralPath $env:CLIP_JOBS_DIR -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*2026-11-06*' }).Count) { throw 'a run file was left behind' }
        if (Test-Path -LiteralPath (Join-Path $hmTmp 'Highlights')) { throw 'the finder was started' }
    }
    Check 'After-Stream.ps1 -NoDialog on a recording another run holds: says "Already working on this recording." in its result and ends 1, touching nothing' {
        $rf = Join-Path $hmTmp "2026-11-07 10-00-00 $hmRunTag.mp4"; [IO.File]::WriteAllBytes($rf, [byte[]](1..100))
        $res = Join-Path $hmTmp 'as-busy.json'
        $a = Enter-RecordingRun $rf
        try { $c = Invoke-HmChild @('-File', (Join-Path $root 'After-Stream.ps1'), '-Path', $rf, '-Do', 'highlights', '-NoDialog', '-ResultFile', $res) } finally { Exit-RecordingRun $a }
        $o = [IO.File]::ReadAllText($res) | ConvertFrom-Json
        Test-HmSame $o.ok $false 'ok'; Test-HmSame $o.said 'Already working on this recording.' 'said'; Test-HmSame $c.Code 1 'exit code'
    }
    Check 'the splitter without its windows (-SplitFile, no -ShowProgress): never loads the dialog library, and its stop file ends it at its first step with nothing left behind' {
        if (-not $hmFf) { Skip 'no ffmpeg: the splitter was not run'; return }
        $sd = Join-Path $hmTmp 'split'; [void](New-Item -ItemType Directory -Force $sd); $mk = Join-Path $sd '2026-11-08 10-00-00.mp4'
        $null = Invoke-ClipFfmpeg $hmFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=160x90:r=10:d=3', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', $mk)
        $stop = Join-Path $hmTmp 'split.stop'; [IO.File]::WriteAllText($stop, 'stop')
        $out = Join-Path $sd 'parts'
        $c = Invoke-HmChild @('-Command', ". '$((Join-Path $root 'Splitter\ClipSplitter.ps1') -replace "'", "''")' -SplitFile '$($mk -replace "'", "''")' -OutDir '$($out -replace "'", "''")' -NoDoneDialog -StopFile '$($stop -replace "'", "''")'; 'WPF:' + [bool](Get-Command New-GlassWindow -ErrorAction SilentlyContinue)")      # dot-sourced: had the dialog library been loaded, its functions would be here
        if ($c.Out -notmatch 'Cancelled by user') { throw "the splitter did not stop: $($c.Out) $($c.Err)" }
        if ($c.Out -notmatch 'WPF:False') { throw "the dialog library was loaded: $($c.Out)" }
        if (@(Get-ChildItem -LiteralPath $out -File -ErrorAction SilentlyContinue).Count) { throw 'part-made clips were left' }
    }
    Check 'Find-Highlights.ps1 writes its notes short at source (the audit''s L5, L6), no "Nobody has listened", no "quiet point" and no page that no longer exists ("in Review") in what it writes; it takes -StopFile' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1'))
        $code = @($t -split "`r?`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
        foreach ($bad in 'Nobody has listened', 'quiet point', 'in Review.', 'The song part ends') { if ($code.Contains($bad)) { throw "it still writes '$bad'" } }
        foreach ($good in 'No headline: the finder knows the song and what is said after it, not the point. Write one on the Edit tab.', 'then their words. Ends on', 'Measured only: these clips were chosen') { if (-not $code.Contains($good)) { throw "it does not write '$good'" } }
        $fa = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Find-Highlights.ps1'), [ref]$null, [ref]$null)
        if (-not @($fa.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'StopFile' }).Count) { throw 'no -StopFile' }
        # L6: a sentence end said short, the way Common.ps1 Get-RoomShortLine says it
        $ends = 'a sentence end (a full stop heard after "this." at 10:41)'; if ($ends -match '^a sentence end \(a full stop heard after .* at (\d+:\d\d(?::\d\d)?)\)$') { $ends = "a full stop at $($Matches[1])" }
        Test-HmSame "Song ends at 0:41, then their words. Ends on $ends." (Get-RoomShortLine 'The song part ends and their words follow, 0:41 into the found clip. It ends on a sentence end (a full stop heard after "this." at 10:41).') 'L6 at source equals the page''s short line'
    }

    # ---------- the recording's picture ----------
    Check 'New-RecordingThumb: a picture of a made-up recording, made once into the cache folder (a JPEG, 192 wide); a recording ffmpeg cannot read is marked and not tried again; one still being written is not tried' {
        if (-not $hmFf) { Skip 'no ffmpeg: no picture was made'; return }
        $td = Join-Path $hmTmp 'thumbs'; [void](New-Item -ItemType Directory -Force $td); $mk = Join-Path $td '2026-11-09 10-00-00.mp4'
        $null = Invoke-ClipFfmpeg $hmFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=640x360:r=10:d=8', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', $mk)
        Test-HmSame (New-RecordingThumb $mk) '' 'a recording written a moment ago is not tried yet'
        (Get-Item -LiteralPath $mk).LastWriteTime = (Get-Date).AddMinutes(-10)
        $p = New-RecordingThumb $mk
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { throw 'no picture' }
        if ($p -notlike "$($env:CLIP_CACHE_DIR)*recthumbs*") { throw "the picture is not in the cache folder: $p" }
        $b = [IO.File]::ReadAllBytes($p); if ($b[0] -ne 0xFF -or $b[1] -ne 0xD8) { throw 'not a JPEG' }
        $w = 0; for ($i = 2; $i -lt $b.Length - 9; $i++) { if ($b[$i] -eq 0xFF -and ($b[$i + 1] -eq 0xC0 -or $b[$i + 1] -eq 0xC2)) { $w = $b[$i + 7] * 256 + $b[$i + 8]; break } }
        Test-HmSame $w 192 'its width'
        $t1 = (Get-Item -LiteralPath $p).LastWriteTimeUtc; Start-Sleep -Milliseconds 50; Test-HmSame (New-RecordingThumb $mk) $p 'asked again'; Test-HmSame (Get-Item -LiteralPath $p).LastWriteTimeUtc $t1 'not made again'
        Test-HmSame (Test-HomeThumbMakeable (Get-Item -LiteralPath $mk)) $true 'makeable'
        $junk = Join-Path $td '2026-11-10 10-00-00.mp4'; [IO.File]::WriteAllText($junk, 'not a video'); (Get-Item -LiteralPath $junk).LastWriteTime = (Get-Date).AddMinutes(-10)
        Test-HmSame (New-RecordingThumb $junk) '' 'an unreadable recording'; if (-not (Test-Path -LiteralPath ((Get-HomeThumbPath (Get-Item -LiteralPath $junk)) + '.none'))) { throw 'no .none mark' }
        Test-HmSame (Test-HomeThumbMakeable (Get-Item -LiteralPath $junk)) $false 'not tried again'
    }

    # ---------- Check setup ----------
    Check 'Check-Setup.ps1 runs to its end and writes its summary (-ResultFile); the Windows-only lines are there on Windows and absent elsewhere' {
        $res = Join-Path $hmTmp 'setup.json'
        $c = Invoke-HmChild @('-File', (Join-Path $root 'Check-Setup.ps1'), '-ResultFile', $res) 180000
        if (-not (Test-Path -LiteralPath $res)) { throw "no result (exit $($c.Code)): $($c.Err)" }
        $o = [IO.File]::ReadAllText($res) | ConvertFrom-Json
        if ([string]$o.summary -notmatch '^Setup check: ') { throw "summary: $($o.summary)" }
        if ([int]$o.total -lt 8) { throw "only $($o.total) items" }
        $txt = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'Feedback') 'setup-check.txt'))
        foreach ($l in 'Streamlabs Desktop', 'Separate sound tracks', 'Background part') { if ((Test-ClipIsWindows) -ne $txt.Contains($l)) { throw "'$l' on this machine: $($txt.Contains($l))" } }
        [void]$hmNotes.Add("setup check: $($o.summary)")
    }
} finally {
    foreach ($k in $hmEnvWas.Keys) { [Environment]::SetEnvironmentVariable($k, $hmEnvWas[$k], 'Process') }
}
foreach ($n in $hmNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $hmTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($hmAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
