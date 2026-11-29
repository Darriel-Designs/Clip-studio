# The engine's leftovers (Mac finish plan, piece M4, 11-29): what the join and J2 left in the files no other piece owns.
#   1. Get-ClaudeCli finds the Claude tool by this machine's own separator and tool name (a Mac: claude, no .exe), the same file on Windows as the old glob
#   2. Reaction-Picture.ps1 (the real cover's copy) and Reaction-Layers.ps1 (a library sound) use the work and sounds folders through their seams
#   3. a FAILED finding-clips line is said as a plain sentence in the activity list: the exception's text, which can hold a full path, stays in the log
#   4. Routes\home.ps1 no longer rewrites FeedbackDir (the server sets CLIP_FEEDBACK_DIR); Common.ps1 reads it
#   5. the words: Common.ps1's check marks and CapCut sentences (no "Nobody has listened", no "only knows the Windows folder yet")
#   6. Extend-FoundClip.ps1 asks the engine's Test-ClipStop; Settings-Model.ps1 has no Set-/Clear-SmEnvKey
#   7. Find-Highlights.ps1 writes its percentage in its progress file at its real steps, and removes the file when it ends (a made-up recording)
# Everything here is made up in a temp folder; nothing of the owner's is read or written, no AI, no window, no real key store, Recycle Bin, browser or post.
# A Mac's branch is tested with the per-test seam only (CLIP_PLATFORM_TEST=1 with CLIP_PLATFORM=mac), in a child process, with stand-in files on a made-up home.
# Run by Tests\Run-Tests.ps1 (which dot-sources this file: it uses that file's Check, Equal, Skip and $root), or on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Engine-Leftovers-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Engine-Leftovers-Tests.ps1
# ASCII-only source.
$elAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($elAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The engine's leftovers (PowerShell $($PSVersionTable.PSVersion)):"

$elTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-engine-leftovers-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $elTmp)
$elEnv = @{}; foreach ($k in 'LOCALAPPDATA', 'CLIP_CLAUDE_EXE', 'CLIP_WORK_DIR', 'CLIP_SOUNDS_DIR', 'CLIP_JOBS_DIR', 'CLIP_PLATFORM', 'CLIP_PLATFORM_TEST', 'CLIPSTUDIO_RECORDINGS') { $elEnv[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
function Reset-ElEnv { foreach ($k in $elEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $elEnv[$k], 'Process') } }
. (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Jobs.ps1'); . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Home-Model.ps1')
. (Join-Path $root 'Reaction-Layers.ps1'); . (Join-Path $root 'Reaction-Picture.ps1')
$elHost = Get-ClipHostExe
function Read-ElFile([string]$Name) { return [IO.File]::ReadAllText((Join-Path $root $Name)) }
function Get-ElFunctions([string]$Name) {
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root $Name), [ref]$null, [ref]$null)
    return @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name })
}
# A child PowerShell of the same edition with exactly the given environment on top of ours (a Mac's home, the per-test seam): its output lines.
function Invoke-ElChild([string]$Code, [hashtable]$Env = @{}) {
    $f = Join-Path $elTmp ('child-' + [Guid]::NewGuid().ToString('N') + '.ps1'); [IO.File]::WriteAllText($f, $Code, (New-Object Text.UTF8Encoding($false)))
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $elHost; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $f + '"'
    foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
    $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(120000)) { try { $p.Kill() } catch { }; throw 'the child did not end in 120 s' }
    $p.WaitForExit(); $out = $o.Result; $err = $e.Result
    if ($p.ExitCode -ne 0) { throw "the child ended with $($p.ExitCode): $err $out" }
    return @(($out -split "\r?\n") | Where-Object { $_ })
}

# ---------- 1. Get-ClaudeCli ----------
Check 'Get-ClaudeCli on Windows: the newest claude.exe under Claude-Data\<id>\claude-code\<version>\<build>, the same file the old backslash glob gave, and never a tool with no .exe' {
    if (-not (Test-ClipIsWindows)) { Skip 'Get-ClaudeCli, the Windows answer: this machine is not Windows'; return }
    if ($env:CLIP_PLATFORM -or $env:CLIP_PLATFORM_TEST) { throw 'the pretend-platform seam is set for this whole run' }
    $loc = Join-Path $elTmp 'win-local'; $old = $null
    foreach ($v in @(@('id1', '1.0.0', 'x64', 'claude.exe', 10), @('id1', '1.2.0', 'x64', 'claude.exe', 5), @('id2', '2.0.0', 'x64', 'claude', 0))) {
        $d = Join-Path $loc ('Claude-Data\{0}\claude-code\{1}\{2}' -f $v[0], $v[1], $v[2]); [void](New-Item -ItemType Directory -Force $d)
        $f = Join-Path $d $v[3]; [IO.File]::WriteAllText($f, 'x'); (Get-Item -LiteralPath $f).LastWriteTime = (Get-Date).AddMinutes(-$v[4])
    }
    $env:CLIP_CLAUDE_EXE = $null; $env:LOCALAPPDATA = $loc
    try {
        $got = Get-ClaudeCli
        $want = @(Get-Item (Join-Path (Get-ClipDataDir 'Local') 'Claude-Data\*\claude-code\*\*\claude.exe') | Sort-Object LastWriteTime -Descending)[0].FullName      # the glob as it was written before
        Equal $got $want; Equal $got (Join-Path $loc 'Claude-Data\id1\claude-code\1.2.0\x64\claude.exe')
    } finally { Reset-ElEnv }
}
Check 'Get-ClaudeCli on a Mac (the per-test seam, a made-up home): the glob finds claude with no .exe, newest first, and does not take a claude.exe' {
    $home1 = Join-Path $elTmp 'mac-home'; $app = Join-Path $home1 'Library\Application Support'
    foreach ($v in @(@('id1', '1.0.0', 'arm64', 'claude', 10), @('id1', '1.2.0', 'arm64', 'claude', 5), @('id2', '9.9.9', 'arm64', 'claude.exe', 0))) {
        $d = Join-Path $app ('Claude-Data\{0}\claude-code\{1}\{2}' -f $v[0], $v[1], $v[2]); [void](New-Item -ItemType Directory -Force $d)
        $f = Join-Path $d $v[3]; [IO.File]::WriteAllText($f, 'x'); (Get-Item -LiteralPath $f).LastWriteTime = (Get-Date).AddMinutes(-$v[4])
    }
    # $HOME is read-only in a running PowerShell: a child whose user-profile folder is the made-up home gets it as its own
    $code = ". '$((Join-Path $root 'Common.ps1'))'; `"data=`$(Get-ClipDataDir 'Local')`"; `"cli=`$(Get-ClaudeCli)`""
    $o = @(Invoke-ElChild $code @{ CLIP_PLATFORM_TEST = '1'; CLIP_PLATFORM = 'mac'; USERPROFILE = $home1; HOME = $home1; CLIP_CLAUDE_EXE = '' })
    $data = ($o | Where-Object { $_ -like 'data=*' } | Select-Object -First 1) -replace '^data=', ''; $cli = ($o | Where-Object { $_ -like 'cli=*' } | Select-Object -First 1) -replace '^cli=', ''
    Equal $data $app      # the seam is really on and the made-up home is the child's home, or this check proves nothing
    Equal $cli (Join-Path $app 'Claude-Data\id1\claude-code\1.2.0\arm64\claude')
}

Check 'Get-ClipFfmpeg and Get-BundledFfmpeg ask for Streamlabs'' ffmpeg only on Windows: through the per-test Mac seam neither finds it, though this PC has it' {
    $b = 'C:\Program Files\Streamlabs OBS\resources\app.asar.unpacked\node_modules\obs-studio-node\ffmpeg.exe'
    if (-not (Test-ClipIsWindows)) { Skip 'Streamlabs ffmpeg: not a Windows machine'; return }
    if (-not (Test-Path -LiteralPath $b)) { Skip 'Streamlabs ffmpeg: not installed on this PC, so the seam proves nothing here'; return }
    Equal (Get-BundledFfmpeg) $b
    $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'
    try { Equal (Test-ClipIsMac) 'True'; Equal ([string](Get-BundledFfmpeg)) ''; if ((Get-ClipFfmpeg) -eq $b) { throw 'a pretend Mac found the Streamlabs ffmpeg' } } finally { Reset-ElEnv }
}

# ---------- 2. the work and sounds folders ----------
Check 'Reaction-Picture.ps1 Add-RealCoverToGraph copies the real cover into the work folder through the seam: CLIP_WORK_DIR, or tools\work as always, and the graph names it the way the clip maker names a work file' {
    $png = Join-Path $elTmp 'cover.png'; [IO.File]::WriteAllBytes($png, [byte[]](137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 0))
    $plan = [pscustomobject]@{ Ok = $true; X = 10; Y = 20 }; $g0 = '[0:v]null[v]'
    $toolsWas = $script:ToolsDir; $wd = Join-Path $elTmp 'moved work'
    try {
        # seam set: the file is in the moved folder, nothing is made in tools\work
        $script:ToolsDir = Join-Path $elTmp 'tools-a'; [void](New-Item -ItemType Directory -Force $script:ToolsDir); $env:CLIP_WORK_DIR = $wd
        $g = Add-RealCoverToGraph $g0 $png $plan 0.0 2.0
        $files = @(Get-ChildItem -LiteralPath $wd -File); Equal $files.Count 1; Equal $files[0].Extension '.png'
        if (Test-Path -LiteralPath (Join-Path $script:ToolsDir 'work')) { throw 'tools\work was made though CLIP_WORK_DIR was set' }
        if ($g -notmatch [regex]::Escape((ConvertTo-ClipFilterPath (Join-Path $wd $files[0].Name)))) { throw "the graph does not name the file in the moved folder: $g" }
        # seam unset: tools\work, as always, and the name is relative to tools
        $env:CLIP_WORK_DIR = $null
        $g = Add-RealCoverToGraph $g0 $png $plan 0.0 2.0
        $files = @(Get-ChildItem -LiteralPath (Join-Path $script:ToolsDir 'work') -File); Equal $files.Count 1
        if ($g -notmatch ('movie=work/' + [regex]::Escape($files[0].Name))) { throw "the graph does not name work/<file>: $g" }
    } finally { $script:ToolsDir = $toolsWas; Reset-ElEnv }
}
Check 'Reaction-Layers.ps1 Set-ClipMusicUnderTalk looks for a library sound where the maker does: CLIP_SOUNDS_DIR, not only tools\sounds' {
    $sd = Join-Path $elTmp 'moved sounds'; [void](New-Item -ItemType Directory -Force $sd); [IO.File]::WriteAllText((Join-Path $sd 'bed.wav'), 'x')
    $mf = Join-Path $elTmp 'clips.json'; Save-TextSafe $mf (ConvertTo-Json -InputObject @([pscustomobject]@{ clip = 'c1'; title = 'A made-up headline' }) -Depth 8); [void](New-ClipRecord $mf 'c1' 'new')
    $env:CLIP_SOUNDS_DIR = $sd
    try {
        Set-ClipMusicUnderTalk $mf 'c1' 'library' 'bed.wav'; $o = Get-ClipMusicUnderTalk (Get-ClipEntry $mf 'c1'); Equal $o.Mode 'library'; Equal $o.File 'bed.wav'
        $threw = $false; try { Set-ClipMusicUnderTalk $mf 'c1' 'library' 'not-there.wav' } catch { $threw = $true }; if (-not $threw) { throw 'a sound that is not in the moved folder was taken' }
        Set-ClipMusicUnderTalk $mf 'c1' 'off'
    } finally { Reset-ElEnv }
}

# ---------- 3. a FAILED line in the activity list ----------
Check 'a FAILED finding-clips line is said as one plain sentence, with no path in it, whatever the exception said (the log keeps the detail)' {
    foreach ($why in "Cannot find path 'D:\Clips\_long\.scratch\x\react\recs\2032-04-05 06-07-08.mp4' because it does not exist.", 'Recording is too short to analyse.', 'ffmpeg not found', "/Users/him/Movies/x.mkv could not be read") {
        $l = "2026-11-29 02:00:00  [highlights] FAILED finding highlights in 2032-04-05 06-07-08.mp4: $why"
        $s = ConvertTo-HomeActivityLine $l
        Equal $s '2:00 am  Finding clips failed. The reason is in the log.'
        if ($s -match '[A-Za-z]:\\|/Users|\.mp4|\.mkv|Cannot find') { throw "the sentence carries the exception: $s" }
    }
    # the other lines are as they were
    Equal (ConvertTo-HomeActivityLine '2026-11-29 02:00:00  [highlights] 2032-04-05 06-07-08.mp4: highlights done') '2:00 am  Finished finding clips'
}
Check 'the old window (Clip-Home.ps1:472) still shows the exception: listed for its owner, not changed here' {
    $t = Read-ElFile 'Clip-Home.ps1'; if ($t -notmatch 'Finding clips failed: \$why') { throw 'Clip-Home.ps1 changed: this check says it was not to be' }
}

# ---------- 4. FeedbackDir ----------
Check 'Routes\home.ps1 sets no Feedback folder of its own; the server turns the FeedbackDir seam into CLIP_FEEDBACK_DIR, and the engine reads that (a child, a made-up folder)' {
    $r = Read-ElFile 'Routes\home.ps1'
    if ($r -match '\$script:(FeedbackDir|RulesFile|IdeasFile)\s*=' -or $r -match 'Get-ClipSeam ''FeedbackDir''') { throw 'Routes\home.ps1 still rewrites the Feedback folder' }
    $s = Read-ElFile 'Serve-ClipStudio.ps1'; if ($s -notmatch [regex]::Escape('if ($seams[''FeedbackDir'']) { $env:CLIP_FEEDBACK_DIR = $seams[''FeedbackDir''] }')) { throw 'the server no longer sets CLIP_FEEDBACK_DIR from the seam' }
    $fb = Join-Path $elTmp 'fb'; [void](New-Item -ItemType Directory -Force $fb)
    $o = @(Invoke-ElChild (". '$((Join-Path $root 'Common.ps1'))'; `"dir=`$script:FeedbackDir`"; `"rules=`$script:RulesFile`"; `"ideas=`$script:IdeasFile`"") @{ CLIP_FEEDBACK_DIR = $fb })
    Equal ($o -join '|') ("dir=$fb|rules=$(Join-Path $fb 'house-rules.txt')|ideas=$(Join-Path $fb 'app-ideas.txt')")
}

# ---------- 5. the words ----------
Check 'the check marks say what was measured and nothing about who has listened; a clip with no record of a check says nothing' {
    $ok = [pscustomobject]@{ check_fill = [pscustomobject]@{ result = 'passed'; reasons = @(); checks = @(1, 2, 3) } }
    $c = Get-ClipCheckMark $ok 'fill'; Equal $c.Mark ''; Equal $c.Tip 'Passed every check.'; Equal $c.Said 'Check: passed all 3 checks on the finished file.'
    $bad = [pscustomobject]@{ check_fill = [pscustomobject]@{ result = 'needs a look'; reasons = @('Loudness: The sound level is off.', 'The headline: not checked (x)'); checks = @(1, 2, 3) } }
    $c = Get-ClipCheckMark $bad 'fill'; Equal $c.Mark 'Needs a look'
    Equal $c.Tip 'Needs a look. Loudness: The sound level is off. | The headline: not checked (x)'
    Equal $c.Said "Check: NEEDS A LOOK before posting.`n- Loudness: The sound level is off.`n- The headline: not checked (x)"
    $none = [pscustomobject]@{ check_fill = [pscustomobject]@{ result = 'needs a look'; reasons = @(); checks = @() } }; Equal (Get-ClipCheckMark $none 'fill').Tip 'Needs a look.'
    Equal (Get-ClipCheckMark ([pscustomobject]@{ clip = 'x' }) 'fill').Mark ''
    $t = Read-ElFile 'Common.ps1'; $n = [regex]::Matches($t, 'Nobody has listened'); if ($n.Count -ne 1) { throw "Common.ps1 says 'Nobody has listened' $($n.Count) times; only Get-RoomShortLine's pattern for old stored lines may" }
    if ($t -notmatch "\^Nobody has listened: the checks measure") { throw 'the one that is left is not Get-RoomShortLine''s old-note pattern' }
}
Check 'Get-RoomShortLine still shortens the old notes already stored in clips.json (they keep their old words on disk)' {
    Equal (Get-RoomShortLine 'Nobody has listened: the checks measure, they cannot hear a bad join. More.') 'Measured only: a check cannot hear a bad join.'
    Equal (Get-RoomShortLine 'No headline on Mixed: one is only ever written, never made up. Type one in Found clips, then make the clip again.') 'No headline. Type one in Found clips, then make the clip again.'
    Equal (Get-RoomShortLine 'Some other line.') ''
}
Check 'the CapCut words are true: the writer takes -DraftsRoot, and a copy that does not is the only case that says it knows the Windows folder alone' {
    $w = (Get-Command (Join-Path $root 'New-CapCutDraft.ps1')).Parameters.ContainsKey('DraftsRoot'); if (-not $w) { throw 'New-CapCutDraft.ps1 takes no -DraftsRoot, so the comment is untrue again' }
    $t = Read-ElFile 'Common.ps1'
    if ($t -match 'only knows the Windows CapCut folder yet|While that script only knows') { throw 'a stale CapCut sentence is left' }
    if ($t -notmatch 'Not available on this machine: sending to CapCut \(this copy of the project writer only knows the Windows CapCut folder\)\.') { throw 'the message for a writer without -DraftsRoot is not the new one' }
}

# ---------- 6. Extend-FoundClip.ps1 and Settings-Model.ps1 ----------
Check 'Extend-FoundClip.ps1 asks the engine''s Test-ClipStop (Jobs.ps1) with its own -StopFile and keeps no copy of the test' {
    $fns = Get-ElFunctions 'Extend-FoundClip.ps1'; if ($fns -contains 'Test-ExtendStop') { throw 'Test-ExtendStop is still defined' }
    $t = Read-ElFile 'Extend-FoundClip.ps1'; if ($t -match 'Test-ExtendStop') { throw 'Test-ExtendStop is still named' }
    if ($t -notmatch [regex]::Escape("'Jobs.ps1'")) { throw 'it does not load Jobs.ps1' }; if ([regex]::Matches($t, 'Test-ClipStop \$StopFile').Count -ne 2) { throw 'both asks do not go through Test-ClipStop $StopFile' }
    $sf = Join-Path $elTmp 'stop.me'; Equal (Test-ClipStop $sf) 'False'; Equal (Test-ClipStop '') 'False'; [IO.File]::WriteAllText($sf, ''); Equal (Test-ClipStop $sf) 'True'      # what it is asked
}
Check 'Settings-Model.ps1 keeps no Set-SmEnvKey or Clear-SmEnvKey (the one key store is Platform.ps1''s), and nothing in the tests or the app names them' {
    $fns = Get-ElFunctions 'Settings-Model.ps1'; foreach ($n in 'Set-SmEnvKey', 'Clear-SmEnvKey') { if ($fns -contains $n) { throw "$n is still defined" } }
    if ($fns -notcontains 'Test-SmEnvKey') { throw 'Test-SmEnvKey (asking only) went too' }
    $elAll = @(foreach ($d in $root, (Join-Path $root 'Tests'), (Join-Path $root 'Routes')) { Get-ChildItem -LiteralPath $d -Filter '*.ps1' -File -ErrorAction SilentlyContinue })
    foreach ($f in @($elAll | Where-Object { $_.Name -ne 'Engine-Leftovers-Tests.ps1' })) {
        if ([IO.File]::ReadAllText($f.FullName) -match 'Set-SmEnvKey|Clear-SmEnvKey') { throw "$($f.Name) still names one" }
    }
}

# ---------- 7. Find-Highlights.ps1's progress ----------
Check 'Find-Highlights.ps1 writes a percentage at its steps (listening 5, understanding 30, picking 55, cutting 65 to 80, writing 82, making 84 to 98, finishing 99) and takes its file away at every end' {
    $t = Read-ElFile 'Find-Highlights.ps1'
    foreach ($p in "Set-HlProgress 2 'starting'", "Set-HlProgress 5 'listening'", "Set-HlProgress 30 'understanding'", "Set-HlProgress 55 'picking'", "'cutting'", "Set-HlProgress 82 'recording'", "'making'", "Set-HlProgress 99 'finishing'") { if (-not $t.Contains($p)) { throw "no step: $p" } }
    $ends = [regex]::Matches($t, 'Remove-ClipJobFile').Count; if ($ends -lt 7) { throw "only $ends places take the progress file away (the trap, Stop-IfAsked, the three early returns, the end)" }
    $fns = Get-ElFunctions 'Find-Highlights.ps1'; if ($fns -notcontains 'Set-HlProgress') { throw 'no Set-HlProgress' }
}
# ---------- the taste ledger's stored paths (B1 point 4, JOIN 2) ----------
Check 'the taste ledger reads a stored clip path with either slash: entries the PC wrote (\) and a Mac wrote (/) both find their clip, one whose clip is gone is marked deleted, an old entry with no label still reads, and nothing stored is rewritten' {
    $fhAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Find-Highlights.ps1'), [ref]$null, [ref]$null)
    $fhDefs = @($fhAst.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and @('ConvertTo-HlLedgerRel', 'Read-Ledger', 'Write-Ledger', 'Update-Taste') -contains $a.Name }, $true))
    if ($fhDefs.Count -ne 4) { throw "Find-Highlights.ps1 has $($fhDefs.Count) of the four ledger functions" }
    & {
        foreach ($d in $fhDefs) { . ([scriptblock]::Create($d.Extent.Text)) }      # the finder's own four functions, in this block only (the script itself is not run)
        Equal (ConvertTo-HlLedgerRel 'rec A\clip 01.mp4' '/') 'rec A/clip 01.mp4'      # what a Mac makes of a PC entry (the Mac's separator is passed in: a PC cannot be a Mac here)
        Equal (ConvertTo-HlLedgerRel 'rec A/clip 01.mp4' '\') 'rec A\clip 01.mp4'      # and the PC of a Mac entry
        Equal (ConvertTo-HlLedgerRel 'rec A\clip 01.mp4') ('rec A' + [IO.Path]::DirectorySeparatorChar + 'clip 01.mp4')
        $hlRoot = Join-Path $elTmp 'ledger\Highlights'; $ledgerFile = Join-Path $hlRoot 'ledger.json'; $tasteFile = Join-Path $hlRoot 'taste.json'; $recDir = Join-Path $hlRoot 'rec A'; [void](New-Item -ItemType Directory -Force $recDir)
        foreach ($n in 'clip 01 at 0-00-03.mp4', 'clip 02 at 0-01-00.mp4') { [IO.File]::WriteAllText((Join-Path $recDir $n), 'x') }
        [IO.File]::WriteAllText($ledgerFile, '[{"clip":"rec A\\clip 01 at 0-00-03.mp4","recording":"rec A.mp4","label":null},{"clip":"rec A/clip 02 at 0-01-00.mp4","recording":"rec A.mp4","label":null},{"clip":"rec A\\clip 03 at 0-02-00.mp4","recording":"rec A.mp4"}]')
        $t = Update-Taste; Equal $t.kept 0; Equal $t.deleted 1; if (-not [IO.File]::Exists($tasteFile)) { throw 'the taste was not written where this check put it' }
        $after = @(([IO.File]::ReadAllText($ledgerFile) | ConvertFrom-Json) | ForEach-Object { $_ })
        Equal (@($after | ForEach-Object { [string]$_.clip }) -join '|') 'rec A\clip 01 at 0-00-03.mp4|rec A/clip 02 at 0-01-00.mp4|rec A\clip 03 at 0-02-00.mp4'
        Equal (@($after | ForEach-Object { if ($_.label) { [string]$_.label } else { '-' } }) -join ',') '-,-,deleted'
    }
}
$elFf = $null; try { $elFf = Get-ClipFfmpeg } catch { $elFf = $null }
if (-not $elFf) { Skip 'Find-Highlights.ps1 on a made-up recording: its progress file in a run and after a stop (no ffmpeg on this machine)' }
else {
    # a made-up recording: 150 s of a tone and a test picture, in a folder of its own, so the run reads and writes nothing of his
    $elRecs = Join-Path $elTmp 'recs'; [void](New-Item -ItemType Directory -Force $elRecs); $elRec = Join-Path $elRecs '2026-11-29 02-00-00.mp4'
    [void](Invoke-ClipFfmpeg $elFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=160x90:rate=5:duration=150', '-f', 'lavfi', '-i', 'sine=frequency=300:duration=150', '-t', '150', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', $elRec))
    $elJobs = Join-Path $elTmp 'jobs'; [void](New-Item -ItemType Directory -Force $elJobs)
    $elSet = Join-Path $elTmp 'settings.json'; Copy-Item -LiteralPath (Join-Path $root 'settings.example.json') $elSet
    function Invoke-ElFinder([string[]]$More) {
        # runs the finder as its own process with the jobs folder moved, and watches that folder while it runs
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $elHost; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.Arguments = (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Find-Highlights.ps1'), '-Path', $elRec, '-SettingsOverride', $elSet) + $More | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
        $psi.EnvironmentVariables['CLIP_JOBS_DIR'] = $elJobs; $psi.EnvironmentVariables['CLIPSTUDIO_RECORDINGS'] = $elRecs; $psi.EnvironmentVariables['CLIP_CLAUDE_EXE'] = (Join-Path $elTmp 'no-claude-here.exe')
        $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
        $seen = New-Object Collections.ArrayList; $sw = [Diagnostics.Stopwatch]::StartNew()
        while (-not $p.HasExited -and $sw.Elapsed.TotalSeconds -lt 150) {
            foreach ($f in @(Get-ChildItem -LiteralPath $elJobs -Filter 'highlights-*.json' -File -ErrorAction SilentlyContinue)) {
                try { $j = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json; $key = "$($j.stage)/$($j.pct)"; if (-not $seen.Contains($key)) { [void]$seen.Add($key); $script:elLast = $j } } catch { }
            }
            Start-Sleep -Milliseconds 15
        }
        if (-not $p.HasExited) { try { $p.Kill() } catch { }; throw 'the finder did not end in 150 s' }
        $p.WaitForExit()
        return [pscustomobject]@{ Exit = $p.ExitCode; Out = $o.Result; Err = $e.Result; Seen = @($seen); Left = @(Get-ChildItem -LiteralPath $elJobs -Filter 'highlights-*.json' -File -ErrorAction SilentlyContinue).Count }
    }
    Check 'a finder run on a made-up recording keeps a progress file with a percentage that only goes up, names the recording by its file name, and leaves none behind' {
        $script:elLast = $null; $r = Invoke-ElFinder @('-AnalyzeOnly')
        if ($r.Exit -ne 0) { throw "the finder ended with $($r.Exit): $($r.Err) $($r.Out)" }
        if ($r.Seen.Count -lt 1) { throw 'no progress file was seen while it ran' }
        $pcts = @($r.Seen | ForEach-Object { [int](($_ -split '/')[1]) }); for ($i = 1; $i -lt $pcts.Count; $i++) { if ($pcts[$i] -lt $pcts[$i - 1]) { throw "the percentage went down: $($r.Seen -join ', ')" } }
        foreach ($p in $pcts) { if ($p -lt 0 -or $p -gt 100) { throw "a percentage of $p" } }
        Equal $script:elLast.kind 'highlights'; Equal $script:elLast.recording ([IO.Path]::GetFileName($elRec)); Equal $script:elLast.clip ([IO.Path]::GetFileName($elRec))
        Equal $r.Left 0
    }
    Check 'a finder run that is stopped takes its progress file away and says where it stopped' {
        $stop = Join-Path $elTmp 'stop-finder.txt'; [IO.File]::WriteAllText($stop, '')
        $r = Invoke-ElFinder @('-StopFile', $stop)
        if ($r.Exit -ne 0) { throw "the finder ended with $($r.Exit): $($r.Err) $($r.Out)" }
        if ($r.Out -notmatch 'Stopped after listening to the recording\.') { throw "it said: $($r.Out)" }
        Equal $r.Left 0
    }
}

Reset-ElEnv
try { Remove-Item -LiteralPath $elTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
if ($elAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
