# Clip Studio's own checks. Run this after any change:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1
# It changes none of your files. It makes one short clip from a made-up recording, in the temp folder, and removes it
# afterwards (that part says SKIPPED when ffmpeg is not on the PC). Exit code 0 = everything passed.
# ASCII-only source.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
# CLIP_PLATFORM is a PER-TEST seam (Platform.ps1): a check sets it, with stand-in tools, and clears it. Set for the whole run it sends every engine call down
# another machine's branch on this one (Mac tool names, python3, the Keychain), so the run would count the seam, not the app: the suite refuses to start.
# The whole-suite pretend Mac is pwsh 7 with CLIP_CAN_NOT=ReadText,FindFaces only (J2, 11-29).
if ($env:CLIP_PLATFORM) { Write-Output "REFUSED: CLIP_PLATFORM=$($env:CLIP_PLATFORM) is set for the whole run; it is a per-test seam. Clear it (the pretend Mac is CLIP_CAN_NOT=ReadText,FindFaces under pwsh 7) and run again. Nothing was run."; exit 2 }
# JOIN 3, a REAL Mac (not the pretend one): the suite was written on Windows, and a few checks would reach this machine's own Keychain, Finder and Trash, "open",
# the developer tools' install window, a browser or the Claude tool. So off Windows the suite runs only when asked (CLIP_TESTS_REAL_MAC=1), and then with
# these stand-ins for the whole run (every child inherits them; CLIP_TESTS_NO_REAL_TOOLS is cleared by no test): Platform.ps1 Test-ClipNoRealTools and
# Get-ClipMacTool, Common.ps1 Get-ClaudeCli. This guards Tests\Run-Tests.ps1 only: the app itself (Start-ClipStudioWeb.command, the Mac app) never reads these.
# CLIP_TESTS_GUARD_TEST=1 (a check in Platform-Tests.ps1) takes this host as not Windows for this guard only and stops right after it.
if (-not $env:TEMP) { $env:TEMP = ([IO.Path]::GetTempPath()).TrimEnd([char[]]@('/', '\')) }      # a Mac has no TEMP (JUNIPER 11-29: the next line died); the system's own, as Platform.ps1 Get-ClipTempDir answers
$env:CLIP_UNDER_TESTS = '1'      # R16 ruling 4 (M20): this whole run is a test run; every child (each test server) inherits it, and Platform.ps1's key store guard and the other real-thing guards read it
if (($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) -or [string]$env:CLIP_TESTS_GUARD_TEST -eq '1') {
    if ([string]$env:CLIP_TESTS_REAL_MAC -ne '1') { Write-Output 'REFUSED: this is not Windows. Here the suite runs only with CLIP_TESTS_REAL_MAC=1, and then with stand-ins for the Keychain, the Finder and its Trash, open, xcode-select, the browser and the Claude tool. Nothing was run.'; exit 2 }
    $rmSt = Join-Path $env:TEMP ('clipstudio-realmac-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $rmSt)
    $env:CLIP_TESTS_NO_REAL_TOOLS = '1'; $env:CLIP_FILEOPS_STUB = Join-Path $rmSt 'fileops.log'; $env:CLIP_TRASH_DIR = Join-Path $rmSt 'Trash'
    $env:CLIP_CLAUDE_EXE = Join-Path $rmSt 'no-claude-here'; $env:CLIP_BROWSER_EXE = Join-Path $rmSt 'no-browser-here'
    if (-not $env:CLIPSTUDIO_RECORDINGS) { $env:CLIPSTUDIO_RECORDINGS = Join-Path $rmSt 'recordings' }      # never ~/Movies/Clip Studio (M19)
    Write-Output "STAND-INS (CLIP_TESTS_REAL_MAC=1): security, osascript, open and xcode-select only as a test's <name>.ps1 stand-in (CLIP_TESTS_NO_REAL_TOOLS=1); the bin and Show file recorded in $env:CLIP_FILEOPS_STUB; the Trash is $env:CLIP_TRASH_DIR; no Claude tool and no browser (CLIP_CLAUDE_EXE, CLIP_BROWSER_EXE: missing files in $rmSt); the recordings folder is $env:CLIPSTUDIO_RECORDINGS."
    if ([string]$env:CLIP_TESTS_GUARD_TEST -eq '1') { Write-Output 'GUARD TEST: stopped after the guard. Nothing was run.'; exit 3 }
}
# JOIN 3: a file that throws OUTSIDE its checks (JUNIPER 11-29, a Mac: Web-Post-Tests.ps1 "no drive D" ended the whole run) is counted as ONE failure, said with
# its file and line, and the run goes on: `continue` in a trap resumes at the statement after the one that threw, here the next line of this file.
trap { $script:fail++; $tw = $_.InvocationInfo; Write-Output "  FAIL  a test file stopped outside its checks: $($_.Exception.Message) ($(if ($tw.ScriptName) { Split-Path $tw.ScriptName -Leaf }):$($tw.ScriptLineNumber))"; continue }
$env:CLIP_SEATS_FILE = Join-Path $env:TEMP ('clip-tests-seats-' + $PID + '.json')      # the tests never read or change your own seats (Feedback\seats.json)
$script:pass = 0; $script:fail = 0
function Check([string]$name, [scriptblock]$test) {
    $skBefore = @($script:skipNotes).Count      # a Skip inside a check is said and counted as SKIPPED, never as a pass (its output used to be swallowed into `$r)
    try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; if (@($script:skipNotes).Count -gt $skBefore) { foreach ($sn in @($script:skipNotes)[$skBefore..(@($script:skipNotes).Count - 1)]) { Write-Output "  SKIPPED  $name ($sn)" } } else { $script:pass++; Write-Output "  ok    $name" } }
    catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" }
}
function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }

$live = @(Get-ChildItem $root -Filter *.ps1 -File) + @(Get-ChildItem (Join-Path $root 'Tests') -Filter *.ps1 -File)
Write-Output "Every script ($($live.Count)):"
foreach ($f in $live) {
    Check "$($f.Name) has no syntax errors" { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$e); if ($e.Count) { throw "line $($e[0].Extent.StartLineNumber): $($e[0].Message)" } }
    Check "$($f.Name) is plain ASCII (Windows PowerShell misreads anything else)" { $n = 0; foreach ($line in [IO.File]::ReadAllLines($f.FullName)) { $n++; if ($line -match '[^\x00-\x7F]') { throw "line $n" } } }
}
# M25 (11-29): no tracked source file holds a control byte (0x00-0x08, 0x0B, 0x0C, 0x0E-0x1F, 0x7F; tab, LF and CR are allowed). Stages.ps1:644 once held two
# backspace bytes where the regex \b was meant (a "\b" in a processed string had become the control character), so its match could never be true. The files are
# git's own list (git ls-files; without git, the tree but .git and node_modules); fonts and pictures are not read. Static only: this reads bytes and runs nothing.
# The pattern is built from the codes, so this file holds no such byte itself.
$ccPat = '[' + ((@(0..8) + @(11, 12) + @(14..31) + @(127) | ForEach-Object { '\x{0:X2}' -f $_ }) -join '') + ']'
$ccAllow = @{ }      # exact path (as git lists it) = why the byte is still there. EMPTY, so the check is strict: the one entry (Tests/Web-Stages-Tests.ps1, its hex colour pattern) left when Team A's fix of that byte was merged (N2, 11-29)
Check 'no tracked source file holds a control byte (0x00-0x08, 0x0B, 0x0C, 0x0E-0x1F, 0x7F); each one found is named as file:line (M25)' {
    if (-not (('a' + [char]8 + 'AI' + [char]8) -match $ccPat)) { throw 'the pattern misses a backspace' }; if (('\bAI\b' + [char]9 + [char]13 + [char]10) -match $ccPat) { throw 'the pattern finds tab, CR, LF or the text \b' }
    $ccExt = '.ps1', '.psm1', '.js', '.css', '.html', '.py', '.command', '.swift', '.md', '.json', '.txt', '.cmd', '.bat', '.vbs', '.sh'
    $ccFiles = @(); try { $ccFiles = @(& git -C $root -c core.quotepath=off ls-files 2>$null); if ($LASTEXITCODE -ne 0) { $ccFiles = @() } } catch { $ccFiles = @() }
    if (-not $ccFiles.Count) { $ccFiles = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.FullName -notmatch '[\\/](\.git|node_modules)[\\/]' } | ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/' }) }
    $latin = [Text.Encoding]::GetEncoding(28591); $n = 0; $hits = @()      # one character per byte, so a line number is the file's own
    foreach ($f in $ccFiles) {
        if ($ccExt -notcontains [IO.Path]::GetExtension([string]$f).ToLower() -or $ccAllow.ContainsKey([string]$f)) { continue }
        $p = Join-Path $root $f; if (-not [IO.File]::Exists($p)) { continue }
        $n++; $i = 0
        foreach ($l in ($latin.GetString([IO.File]::ReadAllBytes($p)) -split "`n")) { $i++; if ($l -match $ccPat) { $hits += "${f}:$i" } }
    }
    if ($n -lt 100) { throw "only $n source files were read: the list missed the tree" }
    if ($hits.Count) { throw "$($hits.Count) line(s) hold a control byte: $($hits -join ', ')" }
}

. (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Caption-Styles.ps1'); . (Join-Path $root 'Hook-Cover.ps1')

Write-Output 'Saving files:'
$tmp = Join-Path (Get-ClipTempDir) ("clipstudio-test-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $tmp | Out-Null
Check 'a new file is written' { Save-TextSafe (Join-Path $tmp 'a.json') '{"n":1}'; Equal ([IO.File]::ReadAllText((Join-Path $tmp 'a.json'))) '{"n":1}' }
Check 'an existing file is replaced' { Save-TextSafe (Join-Path $tmp 'a.json') '{"n":2}'; Equal ([IO.File]::ReadAllText((Join-Path $tmp 'a.json'))) '{"n":2}' }
Check 'no side files are left behind' { Equal (@(Get-ChildItem $tmp -Filter *.tmp).Count) 0 }
Check 'the file has no byte-order mark' { Equal ([IO.File]::ReadAllBytes((Join-Path $tmp 'a.json'))[0]) 123 }
# M28 (11-30): a recording's clips.json is read whole while it is being replaced. The web server read it with Get-Content -Raw while a job swapped it
# (Save-TextSafe), and errors.log got "being used by another process" (Home-Model.ps1:124); Read-TextShared opens it so the swap can go on and tries again.
Check 'M28 (a): Read-TextShared gives back exactly the text written: UTF-8 without and with a byte-order mark (the mark is not part of the text), letters past ASCII, and nothing for an empty file, as Get-Content -Raw gives' {
    $s = 'clip ' + [string][char]0x00E9 + [string][char]0x2019 + [char]::ConvertFromUtf32(0x1F480) + " end`r`nline two"
    $p = Join-Path $tmp 'm28a.json'
    [IO.File]::WriteAllText($p, $s, (New-Object Text.UTF8Encoding($false))); Equal (Read-TextShared $p) $s
    [IO.File]::WriteAllText($p, $s, (New-Object Text.UTF8Encoding($true))); if ([IO.File]::ReadAllBytes($p)[0] -ne 0xEF) { throw 'no byte-order mark was written' }; Equal (Read-TextShared $p) $s
    [IO.File]::WriteAllBytes($p, [byte[]]@()); Equal (@(Read-TextShared $p).Count) (@(Get-Content -LiteralPath $p -Raw -Encoding UTF8).Count); Equal (@(Read-TextShared $p).Count) 0
}
Check 'M28 (b): while another thread replaces a file with Save-TextSafe for 3 s, Read-TextShared never throws and always reads one whole text, and the writer never fails (the old Get-Content -Raw is measured beside it, not judged)' {
    $p = Join-Path $tmp 'm28b.json'; $ta = '[{"clip":"a","t":"' + ('a' * 3000) + [string][char]0x00E9 + '"}]'; $tb = '[{"clip":"b","t":"' + ('b' * 9000) + [string][char]0x2019 + '"}]'; Save-TextSafe $p $ta
    $wText = 'param($body, $p, $ta, $tb, $st) Set-Item -Path function:Save-TextSafe -Value ([scriptblock]::Create($body)); $i = 0; $bad = 0; $why = ''''; $until = [DateTime]::UtcNow.AddSeconds(3); while ([DateTime]::UtcNow -lt $until) { $i++; try { Save-TextSafe $p $(if ($i % 2) { $tb } else { $ta }) } catch { $bad++; $why = $_.Exception.Message } }; $st.Writes = $i; $st.WriteBad = $bad; $st.WriteWhy = $why; $st.Done = $true'
    $run = { param([scriptblock]$Read)
        $st = [hashtable]::Synchronized(@{ Done = $false; Writes = 0; WriteBad = 0; WriteWhy = '' })
        $w = [PowerShell]::Create(); [void]$w.AddScript($wText).AddArgument([string]${function:Save-TextSafe}).AddArgument($p).AddArgument($ta).AddArgument($tb).AddArgument($st); $wh = $w.BeginInvoke()
        $n = 0; $bad = 0; $part = 0; $why = ''; $until = [DateTime]::UtcNow.AddSeconds(30)
        try { while (-not $st.Done -and [DateTime]::UtcNow -lt $until) { try { $t = & $Read; $n++; if ($t -cne $ta -and $t -cne $tb) { $part++ } } catch { $bad++; $why = $_.Exception.Message } } } finally { [void]$w.EndInvoke($wh); $w.Dispose() }
        return [pscustomobject]@{ Reads = $n; Bad = $bad; Partial = $part; Why = $why; Writes = $st.Writes; WriteBad = $st.WriteBad; WriteWhy = $st.WriteWhy }
    }
    $new = & $run { Read-TextShared $p }
    $old = & $run { Get-Content -LiteralPath $p -Raw -Encoding UTF8 }      # the old way, measured only: whether 3 s shows the fault on this machine
    Write-Host "    M28 (b) measured (PowerShell $($PSVersionTable.PSVersion)): Read-TextShared $($new.Reads) reads, $($new.Bad) threw, $($new.Partial) not whole, beside $($new.Writes) writes ($($new.WriteBad) failed); the old Get-Content -Raw threw $($old.Bad) times in $($old.Reads + $old.Bad) tries ($($old.Partial) not whole), beside $($old.Writes) writes ($($old.WriteBad) failed)"
    if ($new.Bad) { throw "Read-TextShared threw $($new.Bad) times ($($new.Why))" }
    if ($new.Partial) { throw "Read-TextShared read $($new.Partial) texts that were not one whole text" }
    if ($new.WriteBad) { throw "Save-TextSafe failed $($new.WriteBad) times while Read-TextShared read ($($new.WriteWhy))" }
    if ($new.Reads -lt 50 -or $new.Writes -lt 50) { throw "too little was done to show anything: $($new.Reads) reads, $($new.Writes) writes" }
}
Check 'M28 (c): a file held shut (FileShare None) for longer than the tries makes Read-TextShared throw, so a real lock is still said (judged on real Windows only: elsewhere that share mode is advisory); one held about 100 ms and then let go is read' {
    $p = Join-Path $tmp 'm28c.json'; Save-TextSafe $p '{"n":3}'
    $m28RealWin = -not ($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows)      # the real system, asked as the guard at the top of this file asks it (never the CLIP_PLATFORM seam)
    if ($m28RealWin) {
        $h = [IO.File]::Open($p, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $threw = ''
        try { [void](Read-TextShared $p) } catch { $threw = $_.Exception.Message } finally { $h.Dispose() }
        if (-not $threw) { throw 'a file held shut was read' }
    }
    $h = [IO.File]::Open($p, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    $rel = [PowerShell]::Create(); [void]$rel.AddScript('param($h) Start-Sleep -Milliseconds 100; $h.Dispose()').AddArgument($h); $rh = $rel.BeginInvoke()
    try { Equal (Read-TextShared $p) '{"n":3}' } finally { [void]$rel.EndInvoke($rh); $rel.Dispose(); $h.Dispose() }
}
Check 'M28b (d): Test-FileSteady never says no for a file Save-TextSafe replaces for 3 s (the plain Test-Path is measured beside it, not judged); it says no at once for a missing folder and for a missing file in a folder nobody changed for an hour' {
    $p = Join-Path $tmp 'm28d.json'; Save-TextSafe $p 'aaaa'
    $wText = 'param($body, $p, $st) Set-Item -Path function:Save-TextSafe -Value ([scriptblock]::Create($body)); $i = 0; $until = [DateTime]::UtcNow.AddSeconds(3); while ([DateTime]::UtcNow -lt $until) { $i++; try { Save-TextSafe $p $(if ($i % 2) { ''bbbbbbbb'' } else { ''aaaa'' }) } catch { $st.WriteBad++ } }; $st.Writes = $i; $st.Done = $true'
    $st = [hashtable]::Synchronized(@{ Done = $false; Writes = 0; WriteBad = 0 })
    $w = [PowerShell]::Create(); [void]$w.AddScript($wText).AddArgument([string]${function:Save-TextSafe}).AddArgument($p).AddArgument($st); $wh = $w.BeginInvoke()
    $n = 0; $no = 0; $tpNo = 0; $until = [DateTime]::UtcNow.AddSeconds(30)
    try { while (-not $st.Done -and [DateTime]::UtcNow -lt $until) { $n++; if (-not (Test-FileSteady $p)) { $no++ }; if (-not (Test-Path -LiteralPath $p)) { $tpNo++ } } } finally { [void]$w.EndInvoke($wh); $w.Dispose() }
    Write-Host "    M28b (d) measured (PowerShell $($PSVersionTable.PSVersion)): Test-FileSteady said no $no times in $n asks; the plain Test-Path said no $tpNo times in as many; beside $($st.Writes) writes ($($st.WriteBad) failed)"
    if ($no) { throw "Test-FileSteady said no $no times for a file that was always there but for the swap" }
    if ($n -lt 50 -or $st.Writes -lt 50) { throw "too little was done to show anything: $n asks, $($st.Writes) writes" }
    $sw = [Diagnostics.Stopwatch]::StartNew(); if (Test-FileSteady (Join-Path (Join-Path $tmp 'm28-no-folder') 'clips.json')) { throw 'a file in a missing folder was found' }
    if ($sw.ElapsedMilliseconds -gt 100) { throw "a missing folder took $($sw.ElapsedMilliseconds) ms (it must not look again)" }
    $od = Join-Path $tmp 'm28-old'; [void](New-Item -ItemType Directory -Force $od); [IO.Directory]::SetLastWriteTimeUtc($od, [DateTime]::UtcNow.AddHours(-1))
    $sw.Restart(); if (Test-FileSteady (Join-Path $od 'clips.json')) { throw 'a missing file was found' }
    if ($sw.ElapsedMilliseconds -gt 100) { throw "a missing file in a folder unchanged for an hour took $($sw.ElapsedMilliseconds) ms (it must not look again)" }
}
Write-Output 'Captions:'
Check 'subtitle time is written to the hundredth' { Equal (ConvertTo-AssTime 75.239) '0:01:15.24' }
Check 'subtitle time never goes below zero' { Equal (ConvertTo-AssTime -3) '0:00:00.00' }
Check 'braces cannot break out of a caption' { Equal (ConvertTo-AssText 'a {b} c') 'a (b) c' }
Check 'a subtitle file is read into timed lines' {
    $srt = Join-Path $tmp 't.srt'; [IO.File]::WriteAllText($srt, "1`n00:00:01,000 --> 00:00:02,500`nHello there`n`n2`n00:00:03,000 --> 00:00:04,000`nSecond line`n")
    $c = Read-Srt $srt; Equal $c.Count 2; Equal $c[0].Text 'Hello there'; Equal $c[0].End 2.5 }
Check 'a subtitle file is produced with the headline and a caption' {
    $ass = Join-Path $tmp 't.ass'; New-AssFile -OutPath $ass -Cues @([pscustomobject]@{ Start = 1; End = 2; Text = 'hi' }) -W 1080 -H 1920 -Hook 'Title'
    $t = [IO.File]::ReadAllText($ass); if ($t -notmatch 'Dialogue: 1,.*Title' -or $t -notmatch 'Dialogue: 0,.*hi') { throw 'lines missing' } }

Write-Output 'Hook cover:'
Check 'CAPITALS become the punch words' { if ((ConvertTo-HookHtml 'sold it for SIX BANDS') -notmatch '<b>SIX BANDS</b>') { throw 'not highlighted' } }
Check 'names like GTA are not treated as punch words' { if ((ConvertTo-HookHtml 'scooter in GTA 6') -match '<b>') { throw 'GTA was highlighted' } }
Check '*stars* mark a punch phrase' { if ((ConvertTo-HookHtml 'took *her scooter* away') -notmatch '<b>her scooter</b>') { throw 'not highlighted' } }
Check 'a title cannot inject markup' { if ((ConvertTo-HookHtml 'a <script> b') -match '<script>') { throw 'markup got through' } }
Check 'emoji are wrapped for sticker drawing' { $sk = [char]::ConvertFromUtf32(0x1F480); if ((ConvertTo-HookHtml "dead $sk") -notmatch '<span class="e">') { throw 'emoji not wrapped' } }
Check 'long headlines step down in size' { $b = Get-BrandDefaults; if ((Get-HookFontSize ('x' * 80) $b) -ge (Get-HookFontSize 'short' $b)) { throw 'no step down' } }
Check 'the default position survives the profile-page crop' { $b = Get-BrandDefaults; $m = Get-HookCoverMargin 1920 $b; if ($m -lt 240) { throw "starts at $m, the crop removes the top 240" } }
Check 'brand colours that are not colours fall back to the defaults' {
    $bf = Join-Path $tmp 'brand.json'; [IO.File]::WriteAllText($bf, '{"block":"red; }","size":"ENORMOUS"}'); $old = $script:BrandFile; $script:BrandFile = $bf
    try { $b = Get-Brand; Equal $b.block '#FFFFFF'; Equal $b.size 'L' } finally { $script:BrandFile = $old } }
Check 'the cover is added to a finished graph exactly once' { $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 300 1920 0 3 8 326 -OnFirstFrame; if (([regex]::Matches($g, '\[v\]')).Count -ne 1 -or $g -notmatch 'overlay') { throw $g } }
Check 'a graph with no finished picture is left alone' { Equal (Add-HookCoverToGraph '[0:v]scale=2:2[x]' 'work/x.png' 300 1920 0 3 8 326) '[0:v]scale=2:2[x]' }

Write-Output 'Socials:'
Check 'two platforms with one handle share it on the tag' {
    $o = @{ show = 'end'; seconds = 4; position = 'bottom'; lead = 'Follow'; other = ''; handles = @{ TikTok = 'A'; Instagram = ''; YouTube = 'B21'; Twitch = 'B21'; Kick = ''; X = '' } }
    $tag = Get-SocialTagAss $o; if (([regex]::Matches($tag, 'B21')).Count -ne 1) { throw 'handle repeated' } }
Check 'the tag is forced onto one line' { $o = @{ show = 'end'; lead = 'Follow'; other = ''; handles = @{ TikTok = 'A'; Instagram = ''; YouTube = ''; Twitch = ''; Kick = ''; X = '' } }; if ((Get-SocialTagAss $o) -notmatch '\\q2') { throw 'can wrap' } }

Write-Output 'AI free hand (editing commands an AI wrote are checked before they run):'
Check 'an ordinary edit is allowed' { $r = Test-FfmpegStepSafe @('-i', 'source.mp4', '-vf', 'crop=608:1080:656:0,scale=1080:1920,drawtext=fontfile=fonts/arialbd.ttf:text=HELLO:fontsize=80', '-c:v', 'libx264', '-crf', '19', '-c:a', 'aac', 'final.mp4'); if ($r) { throw $r } }
Check 'mixing in a sound is allowed' { $r = Test-FfmpegStepSafe @('-i', 'source.mp4', '-i', 'sounds/boom.mp3', '-filter_complex', '[0:a][1:a]amix=inputs=2[a]', '-map', '0:v', '-map', '[a]', 'part1.mp4'); if ($r) { throw $r } }
Check 'a made-up background is allowed' { $r = Test-FfmpegStepSafe @('-f', 'lavfi', '-i', 'color=c=black:s=1080x1920:d=2', '-i', 'part1.mp4', '-filter_complex', '[0:v][1:v]overlay', '-shortest', 'final.mp4'); if ($r) { throw $r } }
foreach ($case in @(
    @('sending the video to an address', @('-i', 'source.mp4', '-f', 'mp4', 'rtmps://example.invalid/live')),
    @('an address with an unusual scheme', @('-i', 'source.mp4', 'tls://192.0.2.1:443')),
    @('reading a file elsewhere on the PC', @('-i', 'C:\Users\x\secret.txt', 'out.mp4')),
    @('pulling a file in through on-screen text', @('-i', 'source.mp4', '-vf', 'drawtext=textfile=../../secret.txt', 'out.mp4')),
    @('a filter that talks to the network', @('-i', 'source.mp4', '-vf', 'zmq,scale=2:2', 'out.mp4')),
    @('a format that copies the output elsewhere', @('-i', 'source.mp4', '-f', 'tee', 'out.mp4')),
    @('an option that is not on the list', @('-i', 'source.mp4', '-attach', 'x', 'out.mp4')),
    @('an input that chains other files', @('-i', 'concat:source.mp4|other', 'out.mp4')),
    @('writing outside the work folder', @('-i', 'source.mp4', '..\out.mp4')),
    @('a font from outside the fonts folder', @('-i', 'source.mp4', '-vf', 'drawtext=fontfile=/Windows/Fonts/arial.ttf:text=x', 'out.mp4')),
    @('writing a program instead of a video', @('-i', 'source.mp4', 'out.exe')))) {
    Check "refused: $($case[0])" { if (-not (Test-FfmpegStepSafe $case[1])) { throw 'it was allowed' } }
}

Write-Output 'Camera cut-out:'
Check 'the cut-out removes the green and sits at the bottom left by default' { $c = Get-CamCutout '1:v' @(, @(2.0, 12.0)) '0x1ECE38' 1080 1920 'left' 'M'; if ($c.Chain -notmatch 'chromakey=0x1ECE38' -or $c.Chain -notmatch '\[camk\]$') { throw $c.Chain }; if ($c.Y + [int]([regex]::Match($c.Chain, 'scale=\d+:(\d+)').Groups[1].Value) -ne 1920) { throw 'not on the bottom edge' }; if ($c.X -ge 540 - 700) { } }
Check 'right is to the right of left, and large is larger than small' { $l = Get-CamCutout '1:v' @(, @(0.0, 5.0)) '0x00FF00' 1080 1920 'left' 'S'; $r = Get-CamCutout '1:v' @(, @(0.0, 5.0)) '0x00FF00' 1080 1920 'right' 'L'; if ($r.X + 0 -le $l.X -and $r.Y -ge $l.Y) { throw 'placement did not change' }; if ($r.Y -ge $l.Y) { throw 'large is not taller' } }
Check 'a piece that starts later in the clip is shifted to its place' { $c = Get-CamCutout '1:v' @(, @(8.0, 20.0)) '0x00FF00' 1080 1920 'centre' 'M' 2.2; if ($c.Chain -notmatch 'setpts=PTS\+2\.2/TB') { throw $c.Chain } }
Check 'no camera file means no cut-out, not an error' { if ($null -ne (Find-CamTake 1000.0)) { throw 'found a camera file from 1970' } }
Check 'a clip that is not from a recording gets no cut-out' { $f = Join-Path $tmp 'Replay 2026.mp4'; [IO.File]::WriteAllText($f, 'x'); if ($null -ne (Get-ClipCam (Get-Item $f) $null)) { throw 'returned something' } }
Check 'brand placement only accepts real places' { $bf = Join-Path $tmp 'brand2.json'; [IO.File]::WriteAllText($bf, '{"camPlace":"outside","camSize":"XXL"}'); $old = $script:BrandFile; $script:BrandFile = $bf; try { $b = Get-Brand; Equal $b.camPlace 'left'; Equal $b.camSize 'M' } finally { $script:BrandFile = $old } }
Write-Output 'Clip notes:'
Check 'one field is changed and the rest are kept' { $mf = Join-Path $tmp 'clips.json'; [IO.File]::WriteAllText($mf, '[{"clip":"a","title":"T","story":"S"},{"clip":"b","title":"B"}]'); Update-ClipMeta $mf 'a' @{ title = 'New' }; $r = Get-Content $mf -Raw | ConvertFrom-Json; Equal $r[0].title 'New'; Equal $r[0].story 'S'; Equal $r[1].title 'B' }
Check 'a clip with no notes yet gets an entry' { $mf = Join-Path $tmp 'clips.json'; Update-ClipMeta $mf 'c' @{ title = 'C' }; Equal @((Get-Content $mf -Raw | ConvertFrom-Json) | Where-Object { $_.clip -eq 'c' }).Count 1 }
Check 'an empty value removes the field' { $mf = Join-Path $tmp 'clips.json'; Update-ClipMeta $mf 'a' @{ story = $null }; if (((Get-Content $mf -Raw | ConvertFrom-Json) | Where-Object { $_.clip -eq 'a' }).PSObject.Properties['story']) { throw 'still there' } }
Check 'the language setting only accepts a language' { $old = $script:SettingsFile; $script:SettingsFile = Join-Path $tmp 'lang.json'; try { [IO.File]::WriteAllText($script:SettingsFile, '{"language":"es"}'); Equal (Get-SpeechLang) 'es'; [IO.File]::WriteAllText($script:SettingsFile, '{"language":"en:evil=1"}'); Equal (Get-SpeechLang) 'en' } finally { $script:SettingsFile = $old } }
Write-Output 'AI seats (against a stand-in AI server on this PC; nothing leaves the machine):'
$port = 18700 + (Get-Random -Maximum 200); $srvPs = $null
try {
    $srvPs = [powershell]::Create()
    [void]$srvPs.AddScript({ param($port)
        $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://localhost:$port/"); $l.Start()
        while ($l.IsListening) {
            $ctx = $l.GetContext(); $path = $ctx.Request.Url.AbsolutePath
            $body = (New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8)).ReadToEnd()
            if ($path -eq '/stop') { $ctx.Response.Close(); $l.Stop(); break }
            $j = $null; try { $j = $body | ConvertFrom-Json } catch { }
            $answer = switch -Wildcard ($path) { '/pilot/*' { '{"x":1}' } '/co/*' { '{"x":2}' } '/garbage/*' { 'not json at all' } '/echo/*' { [string]($j.messages | Where-Object { $_.role -eq 'system' } | Select-Object -First 1).content } '/count/*' { [string]@($j.messages).Count } default { $null } }
            if ($null -eq $answer) { $ctx.Response.StatusCode = 500; $ctx.Response.Close(); continue }
            $out = [Text.Encoding]::UTF8.GetBytes((@{ choices = @(@{ message = @{ role = 'assistant'; content = $answer } }) } | ConvertTo-Json -Depth 6))
            $ctx.Response.ContentType = 'application/json'; $ctx.Response.OutputStream.Write($out, 0, $out.Length); $ctx.Response.Close()
        } }).AddArgument($port)
    $srvHandle = $srvPs.BeginInvoke(); Start-Sleep -Milliseconds 700
    $realSettings = $script:SettingsFile; $script:SettingsFile = Join-Path $tmp 'ai-settings.json'
    $base = "http://localhost:$port"
    function Set-Seats($pilotPath, $coPath, $role) { $ai = @{ pilot = @{ kind = 'other'; base = "$base/$pilotPath"; model = 'test-pilot' } }; if ($coPath) { $ai.copilot = @{ kind = 'other'; base = "$base/$coPath"; model = 'test-copilot' }; $ai.copilotRole = $role }; [IO.File]::WriteAllText($script:SettingsFile, (@{ ai = $ai } | ConvertTo-Json -Depth 6)) }
    $req = @{ system = 'Be brief.'; messages = @(@{ role = 'user'; content = @(@{ type = 'text'; text = 'hello' }) }) } | ConvertTo-Json -Depth 8
    Check 'with no seats chosen the app behaves as before' { [IO.File]::WriteAllText($script:SettingsFile, '{}'); if (Get-AiSeats) { throw 'seats appeared from nothing' } }
    Check 'a pilot from another AI service answers' { Set-Seats 'pilot' $null $null; Equal (Get-AnthropicKey) 'gateway'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'a Claude-login pilot with no co-pilot keeps the original route' { [IO.File]::WriteAllText($script:SettingsFile, '{"ai":{"pilot":{"kind":"claude-login"}}}'); if ($null -ne (Get-AnthropicKey)) { throw 'should be empty' } }
    Check 'the co-pilot steps in when the pilot fails' { Set-Seats 'fail' 'co' 'backup'; $r = Invoke-AiMessages $req 20; Equal $r.content[0].text '{"x":2}'; if ($r.model -notmatch 'standing in') { throw 'not reported as a stand-in' } }
    Check 'as backup, the co-pilot is not asked when the pilot answers' { Set-Seats 'pilot' 'fail' 'backup'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'as checker, the co-pilot can correct the pilot' { Set-Seats 'pilot' 'co' 'check'; $r = Invoke-AiMessages $req 20; Equal $r.content[0].text '{"x":2}'; if ($r.model -notmatch 'checked by') { throw 'not reported as checked' } }
    Check 'a check that breaks the format is thrown away' { Set-Seats 'pilot' 'garbage' 'check'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'a checker that is down does not lose the pilot''s answer' { Set-Seats 'pilot' 'fail' 'check'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'the checker sees the request and the pilot''s answer' { Set-Seats 'pilot' 'count' 'check'; $script:lastCount = (Invoke-AiMessages (@{ system = 's'; messages = @(@{ role = 'user'; content = 'plain words' }) } | ConvertTo-Json -Depth 6) 20).content[0].text; Equal $script:lastCount '4' }
    Check 'both seats failing is reported plainly' { Set-Seats 'fail' 'fail' 'backup'; $msg = ''; try { [void](Invoke-AiMessages $req 20) } catch { $msg = $_.Exception.Message }; if ($msg -notmatch 'Neither AI') { throw "said: $msg" } }
    Check 'a required answer shape is passed on in words' { Set-Seats 'echo' $null $null; $r = Invoke-AiMessages (@{ system = 'S'; output_config = @{ format = @{ type = 'json_schema'; schema = @{ type = 'object' } } }; messages = @(@{ role = 'user'; content = 'q' }) } | ConvertTo-Json -Depth 8) 20; if ($r.content[0].text -notmatch 'JSON schema') { throw 'schema not passed on' } }
    Check 'pictures are passed on in the other services'' format' { $m = ConvertTo-ChatMessages 'S' @([pscustomobject]@{ role = 'user'; content = @([pscustomobject]@{ type = 'image'; source = [pscustomobject]@{ media_type = 'image/jpeg'; data = 'QUJD' } }, [pscustomobject]@{ type = 'text'; text = 'look' }) }); Equal $m[1].content[0].image_url.url 'data:image/jpeg;base64,QUJD'; Equal $m[1].content[1].text 'look' }
    Check 'settings with seats survive being saved' { Set-Seats 'pilot' 'co' 'check'; $o = [ordered]@{}; foreach ($pr in (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).PSObject.Properties) { $o[$pr.Name] = $pr.Value }; Save-ClipSettings $o; Equal (Get-AiSeats).copilot.model 'test-copilot' }
    $script:SettingsFile = $realSettings
} finally {
    try { [void](Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:$port/stop" -Method Post -TimeoutSec 3) } catch { }
    if ($srvPs) { try { $srvPs.Stop(); $srvPs.Dispose() } catch { } }
}
# Step 1 of the clip plan: one answer to where clips are, finding again never deletes, a render is swapped in only when it worked.
# Everything here happens in a made-up recordings folder under the temp folder. The creator's own clips are never read or written.
$recs = Join-Path $tmp 'recs'; $hl = Join-Path $recs 'Highlights'; $recName = '2026-01-02 03-04-05'; $recDir = Join-Path $hl $recName
New-Item -ItemType Directory -Force $recs | Out-Null
$oldRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $recs
function Put([string]$path, [string]$text) { New-Item -ItemType Directory -Force (Split-Path $path -Parent) | Out-Null; [IO.File]::WriteAllText($path, $text) }
function Names([string]$dir) { return ((Get-ChildItem -LiteralPath $dir -Recurse -File | ForEach-Object { $_.Name + '=' + [IO.File]::ReadAllText($_.FullName) } | Sort-Object) -join ';') }
try {
    Write-Output 'Where clips are kept:'
    Check 'the recordings folder is asked for in one place' { Equal (Get-RecordingFolder) $recs }
    Check 'a recording''s clips are beside it, under Highlights' { Equal (Get-RecordingClipsFolder (Join-Path $recs "$recName.mp4")) $recDir; Equal (Get-HighlightsRoot (Join-Path $recs "$recName.mp4")) (Get-HighlightsRoot) }
    Check 'a PC with nothing saved to post yet has none, and no error' { if (Test-Path (Get-PostedFolder)) { throw 'the folder should not be there yet' }; Equal (@(Get-PostedClips).Count) 0; if (Test-Path (Get-PostedFolder)) { throw 'asking made the folder' } }
    Check 'a PC with no clips at all has none, and no error' { Equal (@(Get-FoundClipFiles).Count) 0; Equal (@(Get-MadeClipFiles).Count) 0 }
    Put (Join-Path $recDir "$recName highlight 01 at 1-00.mp4") 'found one'; Put (Join-Path $recDir "$recName highlight 02 at 2-00.mp4") 'found two'
    Put (Join-Path $recDir "Formatted\$recName highlight 01 at 1-00 fill 1080x1920.mp4") 'made one'
    Put (Join-Path $recDir "CapCut\$recName highlight 01 at 1-00\game.mp4") 'kit'
    Put (Join-Path $recDir 'clips.json') '[{"clip":"x","title":"My headline"}]'; Put (Join-Path $recDir 'highlights.txt') 'notes'
    Put (Join-Path $recDir "AI cuts\Formatted\$recName highlight 01 at 1-00 mix 1080x1920.mp4") 'ai cut'
    Put (Join-Path $hl 'Posted\My headline (Full screen).mp4') 'posted'
    Check 'found clips, made clips and clips ready to post are read from the same place' { Equal (@(Get-FoundClipFiles).Count) 2; Equal (@(Get-MadeClipFiles).Count) 2; Equal (@(Get-PostedClips).Count) 1; Equal ((Get-PostedClips)[0].DirectoryName) (Join-Path $hl 'Posted') }
    Check 'no page or worker works out the clips folder on its own' {
        # ClipHotkeys.ps1 (the background part) does not load Common.ps1 and still keeps its own copy: known, and listed as left to do.
        foreach ($f in (Get-ChildItem $root -Filter *.ps1 -File | Where-Object { 'Common.ps1', 'ClipHotkeys.ps1' -notcontains $_.Name })) {
            $t = [IO.File]::ReadAllText($f.FullName); if ($t -match "GetFolderPath\('MyVideos'\)" -or $t -match "'Highlights'\)") { throw "$($f.Name) looks for the folder itself" } }
    }

    Write-Output 'Finding highlights again:'
    $was = Names $recDir; $script:aside = $null
    Check 'earlier clips are set aside, not deleted' {
        $script:aside = Move-ClipsAside $recDir $recName
        if (-not $script:aside -or (Split-Path (Split-Path $script:aside -Parent) -Leaf) -ne 'Earlier') { throw "went to '$script:aside'" }
        Equal (Names $recDir) $was
        foreach ($n in "$recName highlight 01 at 1-00.mp4", "$recName highlight 02 at 2-00.mp4", 'clips.json', 'highlights.txt', "Formatted\$recName highlight 01 at 1-00 fill 1080x1920.mp4", "CapCut\$recName highlight 01 at 1-00\game.mp4") { if (-not (Test-Path -LiteralPath (Join-Path $script:aside $n))) { throw "missing after the move: $n" } }
        Equal ([IO.File]::ReadAllText((Join-Path $script:aside 'clips.json'))) '[{"clip":"x","title":"My headline"}]' }
    Check 'the recording''s folder is clear for the new search' { Equal (@(Get-ChildItem -LiteralPath $recDir -File).Count) 0; if (Test-Path (Join-Path $recDir 'Formatted')) { throw 'finished clips were left in the way' } }
    Check 'clips set aside are not offered as found clips again' { Equal (@(Get-FoundClipFiles).Count) 0 }
    Check 'finished clips set aside are still under Made clips' { Equal (@(Get-MadeClipFiles).Count) 2 }
    Check 'clips saved to post are not touched' { Equal (@(Get-PostedClips).Count) 1 }
    Check 'with nothing to set aside, nothing is made or moved' { if ($null -ne (Move-ClipsAside $recDir $recName)) { throw 'something was moved' }; Equal (@(Get-ChildItem -LiteralPath (Join-Path $recDir 'Earlier') -Directory).Count) 1; if ($null -ne (Move-ClipsAside (Join-Path $hl 'no such recording') 'x')) { throw 'a missing folder was not left alone' } }
    Check 'a second search in the same second gets its own folder' {
        $d = Join-Path $hl 'twice'; Put (Join-Path $d 'twice highlight 01 at 0-10.mp4') 'a'; $a1 = Move-ClipsAside $d 'twice'
        Put (Join-Path $d 'twice highlight 01 at 0-10.mp4') 'b'; $a2 = Move-ClipsAside $d 'twice'
        if ($a1 -eq $a2) { throw 'the same folder was used twice' }; Equal ([IO.File]::ReadAllText((Join-Path $a1 'twice highlight 01 at 0-10.mp4'))) 'a'; Equal ([IO.File]::ReadAllText((Join-Path $a2 'twice highlight 01 at 0-10.mp4'))) 'b' }
    Check 'a clip that is open stops it before anything is moved' {
        $d = Join-Path $hl 'open'; Put (Join-Path $d 'open highlight 01 at 0-10.mp4') 'a'; Put (Join-Path $d 'Formatted\open highlight 01 at 0-10 fill 1080x1920.mp4') 'b'; $wasOpen = Names $d
        $h = [IO.File]::Open((Join-Path $d 'Formatted\open highlight 01 at 0-10 fill 1080x1920.mp4'), 'Open', 'Read', 'Read'); $said = ''
        try { try { [void](Move-ClipsAside $d 'open') } catch { $said = $_.Exception.Message } } finally { $h.Dispose() }
        if ($said -notmatch 'open in another window') { throw "said: '$said'" }
        if (Test-Path (Join-Path $d 'Earlier')) { throw 'part of the set was moved' }; Equal (Names $d) $wasOpen; if (-not (Test-Path -LiteralPath (Join-Path $d 'open highlight 01 at 0-10.mp4'))) { throw 'the found clip moved' } }
    Check 'the finder sets clips aside and no longer removes any' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($t -notmatch 'Move-ClipsAside \$outDir') { throw 'it does not set clips aside' }
        foreach ($line in ($t -split "`n")) { if ($line -match 'Remove-Item' -and $line -notmatch 'Remove-Item \$raw\w* -Force') { throw "still removes: $($line.Trim())" } } }

    Write-Output 'Swapping a render in:'
    $fin = Join-Path $recDir 'Formatted\clip fill 1080x1920.mp4'
    Check 'a render is made beside the finished clip, under a name no page lists' { $t = Get-RenderTempPath $fin; Equal (Split-Path $t -Parent) (Split-Path $fin -Parent); if ([IO.Path]::GetFileName($t) -notmatch '^~render [0-9a-f]{32}\.mp4$') { throw $t }; Put $t 'x'; try { Equal (@(Get-MadeClipFiles | Where-Object { $_.Name -like '~render*' }).Count) 0 } finally { Remove-Item -LiteralPath $t -Force } }
    Check 'a first render is put in place' { $t = Get-RenderTempPath $fin; Put $t 'first'; Equal (Complete-ClipRender $t $fin 0) 'True'; Equal ([IO.File]::ReadAllText($fin)) 'first'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'a render that worked takes the place of the last one' { $t = Get-RenderTempPath $fin; Put $t 'second'; Equal (Complete-ClipRender $t $fin 0) 'True'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'a render that failed leaves the last good clip' { $t = Get-RenderTempPath $fin; Put $t 'half a clip'; Equal (Complete-ClipRender $t $fin 1) 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'an empty render leaves the last good clip' { $t = Get-RenderTempPath $fin; Put $t ''; Equal (Complete-ClipRender $t $fin 0) 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'a render that made no file leaves the last good clip' { $t = Get-RenderTempPath $fin; Equal (Complete-ClipRender $t $fin 0) 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second' }
    Check 'a finished clip that is open is kept, and the side file is cleared' { if (-not (Test-ClipIsWindows)) { $script:skipNotes += 'an open clip kept: on this machine an open file CAN be replaced (the reader keeps its old copy), so the Windows rule does not apply'; return }
        $t = Get-RenderTempPath $fin; Put $t 'third'; $h = [IO.File]::Open($fin, 'Open', 'Read', 'Read'); $ok = $null
        try { $ok = Complete-ClipRender $t $fin 0 } finally { $h.Dispose() }
        Equal $ok 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'the clip maker renders to the side file in both places and never removes a finished clip' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
        Equal (([regex]::Matches($t, 'Get-RenderTempPath \$out')).Count) 2; Equal (([regex]::Matches($t, 'Complete-ClipRender \$outTmp \$out \$r\.ExitCode')).Count) 2
        if ($t -match 'Remove-Item \$out\b') { throw 'a finished clip can still be removed' }; if ($t -match '''\+faststart'', \$out\)' -or $t -match '\+ @\(\$out\)') { throw 'a render still writes straight onto the finished clip' } }
} finally { $env:CLIPSTUDIO_RECORDINGS = $oldRecs }

# Steps 2 and 3 of the clip plan: a made-up recording goes through the real clip making, and the finished clip is measured.
# The recording is a test picture with a quiet hiss and one loud stretch, made in the temp folder. AI and speech are switched
# off by a settings file of the test's own, so nothing leaves the PC. The creator's settings, look, handles and clips are not read.
# Not covered here: the Hook cut and the mixed clip (they need a headline and working files in the tools folder), captions, AI.
Write-Output 'Making a clip (a made-up recording goes through the real finder and clip maker; allow half a minute):'
$script:skipped = $false
$ffT = Get-ClipFfmpeg; $probeT = $null; if ($ffT) { $probeT = Join-Path (Split-Path $ffT) 'ffprobe.exe' }
if (-not $ffT -or -not (Test-Path $probeT)) {
    $script:skipped = $true
    Write-Output '  SKIPPED  no clip was made and no sound was measured: ffmpeg and ffprobe were not found on this PC (Install.ps1 fetches them).'
} else {
    $invT = [Globalization.CultureInfo]::InvariantCulture
    $mk = Join-Path $tmp 'make'; $mkRecs = Join-Path $mk 'recs'; $mkName = '2031-03-04 05-06-07'; $mkRec = Join-Path $mkRecs "$mkName.mp4"; $mkSet = Join-Path $mk 'settings.json'
    New-Item -ItemType Directory -Force $mkRecs | Out-Null
    [IO.File]::WriteAllText($mkSet, '{"captions":false,"hook":false,"aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":true,"layoutFit":false,"layoutGameplay":false,"layoutStory":false,"layoutHook":false,"layoutMix":false,"highlightCount":1,"highlightSeconds":12,"autoBrighten":false,"faceCentre":false}')
    [IO.File]::WriteAllText((Join-Path $mk 'brand.json'), '{"camPlace":"band"}'); [IO.File]::WriteAllText((Join-Path $mk 'socials.json'), '{"show":"off"}')
    function Num($v) { return [double]::Parse(([string]$v).Trim(), $invT) }
    function Run-Ff([string[]]$a) { $r = Invoke-ClipFfmpeg $ffT (@('-hide_banner', '-loglevel', 'error', '-y') + $a) 'Normal'; if ($r.ExitCode -ne 0) { throw "ffmpeg said: $(([string]$r.Error).Trim())" } }
    # A small made-up clip: a test picture of $seconds with the given sound (an ffmpeg sound source, or '' for no sound track at all).
    function New-TestClip([string]$path, [double]$seconds, [string]$sound) {
        $d = $seconds.ToString('0.###', $invT); $a = @('-f', 'lavfi', '-i', "testsrc=s=320x180:r=30:d=$d")
        if ($sound) { $a += @('-f', 'lavfi', '-i', $sound, '-shortest', '-c:a', 'aac', '-b:a', '160k', '-ac', '2') }
        Run-Ff ($a + @('-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', $path)) }
    function Get-Streams([string]$file) { return @(& $probeT -v error -show_entries stream=codec_type,width,height,duration,start_time -of json $file | Out-String | ConvertFrom-Json).streams }
    function Get-Length([string]$file) { return (Num (& $probeT -v error -show_entries format=duration -of csv=p=0 $file | Select-Object -First 1)) }
    # The picture, packet for packet, as one fingerprint: the same before and after means not one frame was touched.
    function Get-PictureMark([string]$file) { $o = & $ffT -hide_banner -loglevel error -i $file -map 0:v:0 -c copy -f md5 -; if ("$o" -notmatch '^MD5=[0-9a-f]{32}$') { throw "no fingerprint for $file" }; return "$o" }
    # How loud a file is: ffmpeg's ebur128 meter (the broadcast standard one), run and read by the test itself. The levelling is done by another tool, loudnorm.
    function Get-Measured([string]$file) {
        $r = Invoke-ClipFfmpeg $ffT @('-hide_banner', '-nostats', '-i', $file, '-map', '0:a:0', '-vn', '-af', 'ebur128=peak=true', '-f', 'null', '-') 'Normal'
        $i = [regex]::Matches($r.Error, '\bI:\s+(-?[\d.]+|-inf) LUFS'); $p = [regex]::Matches($r.Error, '\bPeak:\s+(-?[\d.]+|-inf) dBFS'); if (-not $i.Count -or -not $p.Count) { throw "no loudness reading for $file" }
        $iv = $i[$i.Count - 1].Groups[1].Value; $pv = $p[$p.Count - 1].Groups[1].Value
        return [pscustomobject]@{ I = $(if ($iv -eq '-inf') { -99.0 } else { Num $iv }); TP = $(if ($pv -eq '-inf') { -99.0 } else { Num $pv }) } }
    # How far the sound of $after has moved against the sound of $before, in seconds (0 = still in step). The loudness of each,
    # a hundred times a second, is slid one against the other; the middle of $before is looked for in $after.
    function Get-SoundShift([string]$before, [string]$after) {
        $env2 = @{}
        foreach ($f in $before, $after) { $raw = Join-Path $mk ([Guid]::NewGuid().ToString('N') + '.raw'); Run-Ff @('-i', $f, '-map', '0:a:0', '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw); $env2[$f] = [ClipStudio.Lag]::Envelope([IO.File]::ReadAllBytes($raw), 80); Remove-Item $raw -Force }
        $whole = [double[]]$env2[$before]; $mid = New-Object double[] ($whole.Length - 200); [Array]::Copy($whole, 100, $mid, 0, $mid.Length)
        $r = [ClipStudio.Lag]::Best($mid, [double[]]$env2[$after]); if ($r[1] -lt 0.6) { throw "the two sounds are not alike enough to compare (likeness $([Math]::Round($r[1], 2)))" }
        return ($r[0] - 100) / 100.0 }
    function Run-Script([string]$name, [string[]]$more) { $o = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root $name) @more; if ($LASTEXITCODE -ne 0) { throw "$name ended with an error (see ClipHotkeys.log): $(@($o) -join ' ')" }; return (@($o) -join "`n") }
    $oldEnv = @{}; foreach ($n in 'CLIPSTUDIO_RECORDINGS', 'CLIP_BRAND_FILE', 'CLIP_SOCIALS_FILE') { $oldEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
    $env:CLIPSTUDIO_RECORDINGS = $mkRecs; $env:CLIP_BRAND_FILE = Join-Path $mk 'brand.json'; $env:CLIP_SOCIALS_FILE = Join-Path $mk 'socials.json'
    try {
        # 130 seconds (the finder needs two minutes): a hiss throughout, 23 times louder from 1:02 to 1:08.
        Check 'a made-up recording is made in the temp folder' { Run-Ff @('-f', 'lavfi', '-i', 'testsrc=s=1280x720:r=30:d=130', '-f', 'lavfi', '-i', "anoisesrc=c=pink:r=48000:a=0.02:d=130:seed=7,volume='if(between(t,62,68),14,1)':eval=frame", '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '30', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $mkRec); if ((Get-Item $mkRec).Length -lt 100000) { throw 'the recording is too small to be real' } }
        $script:said = ''
        Check 'the finder and the clip maker run on it from start to end without an error' { $script:said = Run-Script 'Find-Highlights.ps1' @('-Path', $mkRec, '-SettingsOverride', $mkSet); if ($script:said -notmatch 'Done: 1 highlights') { throw "it said: $script:said" } }
        $found = @(Get-FoundClipFiles); $made = @(Get-MadeClipFiles); $foundClip = $null; $fin = $null; if ($found.Count -eq 1) { $foundClip = $found[0].FullName }; if ($made.Count -eq 1) { $fin = $made[0].FullName }
        Check 'one moment is found, by loudness alone (no AI, no speech)' { Equal $found.Count 1; $notes = [IO.File]::ReadAllText((Join-Path (Split-Path $foundClip -Parent) 'highlights.txt')); if ($notes -notmatch 'Picked by: loudness\s*\n' -or $notes -match 'Claude Opus') { throw 'the notes do not say loudness alone' } }
        Check 'the found clip opens before the loud stretch (1:02 of the recording) and holds its start' { if ($found[0].BaseName -notmatch ' highlight 01 at 0-00-(\d\d)$') { throw "named $($found[0].Name)" }; $at = [int]$Matches[1]; if ($at -gt 60 -or $at + 12 -lt 64) { throw "it starts at 0:$at and is 12 seconds long" } }
        Check 'one finished clip is made, where Made clips looks for it, and it is not empty' { Equal $made.Count 1; Equal $made[0].Name "$($found[0].BaseName) fill 9x16.mp4"; Equal $made[0].DirectoryName (Join-Path $found[0].DirectoryName 'Formatted'); if ($made[0].Length -lt 100000) { throw "only $($made[0].Length) bytes" } }
        $st = @(); if ($fin) { $st = @(Get-Streams $fin) }; $vS = $st | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1; $aS = $st | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1
        Check 'the finished clip is upright: 1080 wide, 1920 tall' { Equal "$($vS.width)x$($vS.height)" '1080x1920' }
        Check 'it has a picture and a sound track' { if (-not $vS) { throw 'no picture' }; if (-not $aS) { throw 'no sound track' }; Equal (@($st | Where-Object { $_.codec_type -eq 'audio' }).Count) 1 }
        Check 'it is as long as the found clip: 12 seconds' { $len = Get-Length $fin; if ([Math]::Abs($len - 12) -gt 0.25) { throw "it is $len seconds long" }; if ([Math]::Abs((Num $vS.duration) - (Num $aS.duration)) -gt 0.1) { throw "picture $($vS.duration) s, sound $($aS.duration) s" } }
        Check 'the picture is a picture (not black, not one flat colour)' { $raw = Join-Path $mk 'frame.raw'; Run-Ff @('-ss', '6', '-i', $fin, '-frames:v', '1', '-vf', 'scale=54:96,format=gray', '-f', 'rawvideo', $raw); $px = [IO.File]::ReadAllBytes($raw); Equal $px.Length 5184; $avg = ($px | Measure-Object -Average).Average; $dark = @($px | Where-Object { $_ -lt 60 }).Count; $light = @($px | Where-Object { $_ -gt 160 }).Count; if ($avg -lt 40 -or $dark -lt 100 -or $light -lt 100) { throw "average brightness $([int]$avg) of 255, $dark dark and $light light points of 5184" } }
        Check 'no half-made files are left beside it' { Equal (@(Get-ChildItem -LiteralPath (Split-Path $fin -Parent) -File | Where-Object { $_.Name -ne $made[0].Name }).Count) 0 }

        Write-Output 'Sound level (measured on the clip just made):'
        $script:was = $null; $script:now = $null
        Check 'the found clip was not at the level to begin with (so the levelling has work to do)' { $script:was = Get-Measured $foundClip; if ([Math]::Abs($script:was.I + 14) -lt 3) { throw "it was already $($script:was.I) LUFS" } }
        Check 'the finished clip is at -14 LUFS, give or take 1' { $script:now = Get-Measured $fin; if ([Math]::Abs($script:now.I + 14) -gt 1.0) { throw "measured $($script:now.I) LUFS (the found clip was $($script:was.I))" } }
        Check 'its loudest instant is at or under -1.0 dBTP' { if ($script:now.TP -gt -1.0) { throw "measured $($script:now.TP) dBTP" } }
        Check 'the sound is in step with the picture: it sits where it sat in the found clip' { $by = Get-SoundShift $foundClip $fin; if ([Math]::Abs($by) -gt 0.03) { throw "the sound moved by $by seconds" } }
        Check 'the clip maker levels the sound in both places, on the side file, before the swap' {
            $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
            Equal (([regex]::Matches($t, '(?m)^\s*if \(\$r\.ExitCode -eq 0\) \{ Write-Log "[^\r\n]*\(Set-StageLevel \$outTmp \(Set-ClipLoudness \$outTmp\)\)\.Said\)" \}\r?\n\s*if \(Complete-ClipRender \$outTmp \$out \$r\.ExitCode\)')).Count) 2
            Equal (([regex]::Matches($t, 'Add-WastedEnding \$out \}\r?\n[^\r\n]*\r?\n?[^\r\n]*\(Set-StageLevel \$out \(Set-ClipLoudness \$out\)\)\.Said')).Count) 2 }

        Write-Output 'Levelling on its own (small made-up clips):'
        $lv = Join-Path $mk 'level'; New-Item -ItemType Directory -Force $lv | Out-Null
        $before = Join-Path $lv 'before.mp4'; $after = Join-Path $lv 'after.mp4'; $script:res = $null
        Check 'a quiet clip is brought up to the level' { Copy-Item -LiteralPath $foundClip $before; Copy-Item -LiteralPath $foundClip $after; $script:res = Set-ClipLoudness $after; if (-not $script:res.Changed) { throw "it said: $($script:res.Said)" }; $m = Get-Measured $after; if ([Math]::Abs($m.I + 14) -gt 1.0 -or $m.TP -gt -1.0) { throw "measured $($m.I) LUFS, $($m.TP) dBTP" }; if ($script:res.Said -notmatch '^sound levelled: measured -1\d\.\d LUFS \(it was -\d+\.\d\)') { throw "it said: $($script:res.Said)" } }
        Check 'levelling does not touch the picture: every frame is the same, byte for byte' { Equal (Get-PictureMark $after) (Get-PictureMark $before) }
        Check 'levelling does not change the length, or where picture and sound start' {
            $x = @(Get-Streams $before); $y = @(Get-Streams $after); Equal $y.Count $x.Count
            for ($k = 0; $k -lt $x.Count; $k++) { Equal $y[$k].codec_type $x[$k].codec_type; if ([Math]::Abs((Num $y[$k].start_time) - (Num $x[$k].start_time)) -gt 0.001) { throw "$($x[$k].codec_type) started at $($x[$k].start_time), now $($y[$k].start_time)" }; if ([Math]::Abs((Num $y[$k].duration) - (Num $x[$k].duration)) -gt 0.03) { throw "$($x[$k].codec_type) was $($x[$k].duration) s long, now $($y[$k].duration)" } }
            if ([Math]::Abs((Get-Length $after) - (Get-Length $before)) -gt 0.03) { throw "was $(Get-Length $before) s, now $(Get-Length $after) s" } }
        Check 'levelling keeps the sound in step with the picture' { $by = Get-SoundShift $before $after; if ([Math]::Abs($by) -gt 0.02) { throw "the sound moved by $by seconds" } }
        Check 'no side file is left behind' { Equal (@(Get-ChildItem -LiteralPath $lv -File | Where-Object { $_.Name -like '~*' }).Count) 0 }
        $tone = Join-Path $lv 'tone.mp4'
        Check 'a clip whose peaks allow it gets one steady change, and lands on the level' { New-TestClip $tone 6 'sine=f=300:r=48000:d=6'; $r = Set-ClipLoudness $tone; Equal $r.Mode 'steady'; $m = Get-Measured $tone; if ([Math]::Abs($m.I + 14) -gt 0.5 -or $m.TP -gt -1.5) { throw "measured $($m.I) LUFS, $($m.TP) dBTP" } }
        Check 'a clip already at the level is not written again' { $h = (Get-FileHash -LiteralPath $tone).Hash; $r = Set-ClipLoudness $tone; Equal $r.Changed 'False'; if ($r.Said -notmatch 'already at the level') { throw "it said: $($r.Said)" }; Equal (Get-FileHash -LiteralPath $tone).Hash $h }
        Check 'a clip that is too loud is brought down' { $f = Join-Path $lv 'loud.mp4'; New-TestClip $f 6 'sine=f=300:r=48000:d=6,volume=7'; $w = Get-Measured $f; if ($w.I -lt -10) { throw "the made-up clip was only $($w.I) LUFS" }; $r = Set-ClipLoudness $f; $m = Get-Measured $f; if (-not $r.Changed -or [Math]::Abs($m.I + 14) -gt 0.5 -or $m.TP -gt -1.5) { throw "was $($w.I) LUFS, now $($m.I) LUFS, $($m.TP) dBTP: $($r.Said)" } }
        $pk = Join-Path $lv 'peaks.mp4'; $pk0 = Join-Path $lv 'peaks before.mp4'
        Check 'a clip whose loud parts would go over the limit is still levelled, with the peaks held under it' { New-TestClip $pk0 9.33 "anoisesrc=c=pink:r=48000:a=0.3:d=9.33:seed=5,volume='if(lt(t,3.21),0.05,1)*(0.1+0.9*pow(abs(sin(2*PI*t*0.9)),4))':eval=frame"; Copy-Item -LiteralPath $pk0 $pk; $w = Get-Measured $pk; $r = Set-ClipLoudness $pk; Equal $r.Mode 'follows'; $m = Get-Measured $pk; if ([Math]::Abs($m.I + 14) -gt 1.0 -or $m.TP -gt -1.0) { throw "was $($w.I) LUFS, $($w.TP) dBTP; now $($m.I) LUFS, $($m.TP) dBTP: $($r.Said)" } }
        Check 'that kind of levelling also keeps the picture, the length and the timing' { Equal (Get-PictureMark $pk) (Get-PictureMark $pk0); $x = @(Get-Streams $pk0); $y = @(Get-Streams $pk); for ($k = 0; $k -lt $x.Count; $k++) { if ([Math]::Abs((Num $y[$k].duration) - (Num $x[$k].duration)) -gt 0.03 -or [Math]::Abs((Num $y[$k].start_time) - (Num $x[$k].start_time)) -gt 0.001) { throw "$($x[$k].codec_type) was $($x[$k].duration) s long from $($x[$k].start_time), now $($y[$k].duration) s from $($y[$k].start_time)" } }; $by = Get-SoundShift $pk0 $pk; if ([Math]::Abs($by) -gt 0.02) { throw "the sound moved by $by seconds" } }
        foreach ($case in @(@('a silent clip is left alone, and the reason is given in plain words', 'silent.mp4', 4.0, 'anullsrc=r=48000:cl=stereo', 'silent or too short to measure'),
                            @('a clip too short to measure is left alone', 'short.mp4', 0.3, 'sine=f=300:r=48000:d=0.3', 'silent or too short to measure'),
                            @('a clip that is only hiss is not turned up', 'hiss.mp4', 4.0, 'anoisesrc=c=white:r=48000:a=0.0008:d=4:seed=2', 'almost silent'),
                            @('a clip with no sound track is left alone', 'mute.mp4', 2.0, '', 'has no sound'))) {
            Check $case[0] { $f = Join-Path $lv $case[1]; New-TestClip $f $case[2] $case[3]; $h = (Get-FileHash -LiteralPath $f).Hash; $r = Set-ClipLoudness $f; Equal $r.Changed 'False'; if ($r.Said -notmatch $case[4]) { throw "it said: $($r.Said)" }; Equal (Get-FileHash -LiteralPath $f).Hash $h; Equal (@(Get-ChildItem -LiteralPath $lv -File | Where-Object { $_.Name -like '~*' }).Count) 0 }
        }
        Check 'when the levelled clip cannot be put in place, the clip is left as it was' {
            $f = Join-Path $lv 'open.mp4'; New-TestClip $f 4 'sine=f=300:r=48000:d=4'; $h = (Get-FileHash -LiteralPath $f).Hash; $hold = [IO.File]::Open($f, 'Open', 'Read', 'Read'); $r = $null
            try { $r = Set-ClipLoudness $f } finally { $hold.Dispose() }
            Equal $r.Changed 'False'; if ($r.Said -notmatch 'could not be levelled') { throw "it said: $($r.Said)" }; Equal (Get-FileHash -LiteralPath $f).Hash $h; Equal (@(Get-ChildItem -LiteralPath $lv -File | Where-Object { $_.Name -like '~*' }).Count) 0 }
        Check 'a silent recording still becomes a finished clip' {
            $d = Join-Path (Get-HighlightsRoot) 'quiet one'; New-Item -ItemType Directory -Force $d | Out-Null; $c = Join-Path $d 'quiet one highlight 01 at 0-00-10.mp4'
            Run-Ff @('-f', 'lavfi', '-i', 'testsrc=s=1280x720:r=30:d=4', '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', $c)
            [IO.File]::WriteAllText((Join-Path $d 'clips.json'), '[{"clip":"quiet one highlight 01 at 0-00-10"}]'); . (Join-Path $root 'Clip-Record.ps1'); [void](New-ClipRecord (Join-Path $d 'clips.json') 'quiet one highlight 01 at 0-00-10')      # the clip machine: no record, no make
            [void](Run-Script 'Convert-Clip.ps1' @('-Path', $c, '-Quiet', '-SettingsOverride', $mkSet))
            $o = Join-Path $d 'Formatted\quiet one highlight 01 at 0-00-10 fill 9x16.mp4'; if (-not (Test-Path -LiteralPath $o)) { throw 'no finished clip was made' }
            $s2 = @(Get-Streams $o); Equal "$(($s2 | Where-Object { $_.codec_type -eq 'video' }).width)" '1080'; if (-not ($s2 | Where-Object { $_.codec_type -eq 'audio' })) { throw 'the sound track is gone' }; if ((Get-Measured $o).I -gt -60) { throw 'the silence was turned up' } }
    } finally { foreach ($n in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($n, $oldEnv[$n]) } }
}

# Step 4 of the clip plan: the whole recording is understood before any clip is nominated (Understand-Recording.ps1).
# First the reasoning on made-up readings (no tools needed), then a made-up reaction recording in the temp folder: talk,
# a "song" with a drawn player, talk. AI is off, nothing is listened to for words and nothing is sent anywhere.
# Not covered here: hearing words (a made-up recording has no speech), naming a song by its sound (needs the internet
# and a real song), counting real faces (a made-up picture has none). Those were tried by hand on a real recording.
. (Join-Path $root 'Understand-Recording.ps1'); . (Join-Path $root 'Claude-Picker.ps1'); . (Join-Path $root 'Reaction-Layers.ps1')
$script:skipNotes = @()
function Skip([string]$what) { $script:skipNotes += $what; Write-Output "  SKIPPED  $what" }
function Line([string]$text, [double]$x, [double]$y, [double]$w = 0.06, [double]$h = 0.02) { return [pscustomobject]@{ Text = $text; X = $x; Y = $y; W = $w; H = $h } }
function Clock([int]$sec) { return ('{0}:{1:00}' -f [int][Math]::Floor($sec / 60), ($sec % 60)) }
Write-Output 'Understanding a recording (made-up readings):'
# A player read every 10 seconds for 150: "Old Song" stands at 1:00, then "Test Song" starts at 35 s, is stopped at 75 s (0:40 on
# its clock), started again at 95 s and stopped for good at 113 s (0:58). A clock on the wall is on screen throughout.
$looksU = @(); $posU = @{ 0 = 60; 10 = 60; 20 = 60; 30 = 0; 40 = 5; 50 = 15; 60 = 25; 70 = 35; 80 = 40; 90 = 40; 100 = 45; 110 = 55; 120 = 58; 130 = 58; 140 = 58 }
foreach ($t in ($posU.Keys | Sort-Object)) {
    $ls = @((Line $(if ($t -lt 60) { '12:34' } else { '12:35' }) 0.10 0.10 0.03 0.02), (Line $(if ($t -eq 30) { 'o:oo' } else { Clock $posU[$t] }) 0.57 0.87 0.02 0.013), (Line 'Some Artist - The Album' 0.58 0.81 0.07 0.018))
    if ($t -ne 60) { $ls += (Line $(if ($t -lt 30) { 'Old Song' } else { 'Test Song' }) 0.59 0.78 0.05 0.018) }      # at 60 s the title was not read
    if ($t -ge 40 -and $t -le 110) { $ls += (Line $(if ($t -lt 80) { 'la la love is here' } else { 'another line of the song' }) 0.75 0.45 0.15 0.045) }
    $looksU += [pscustomobject]@{ T = [double]$t; Lines = $ls; Faces = @([pscustomobject]@{ X = 0.10 + 0.001 * ($t % 30); Y = 0.30; W = 0.07; H = 0.3 }, [pscustomobject]@{ X = 0.37 + 0.002 * ($t % 20); Y = 0.33; W = 0.07; H = 0.3 }, [pscustomobject]@{ X = 0.60; Y = 0.40; W = 0.05; H = 0.2 }) }
}
$script:clockU = $null; $script:partsU = @()
Check 'a zero read as the letter o still counts, and words are not a clock' { Equal (ConvertFrom-ClockText '1:25') 85; Equal (ConvertFrom-ClockText 'o:oo') 0; if ($null -ne (ConvertFrom-ClockText 'hello')) { throw 'a word was read as a clock' }; if ($null -ne (ConvertFrom-ClockText '12:345')) { throw 'a long number was read as a clock' } }
Check 'the player''s clock is found, and the clock on the wall is not taken for it' { $script:clockU = Find-PlayerClock $looksU; if (-not $script:clockU) { throw 'no clock found' }; if ([Math]::Abs($script:clockU.X - 0.58) -gt 0.02) { throw "it took the text at x $($script:clockU.X)" } }
Check 'a clock that never moves is not a player' { $still = @($looksU | ForEach-Object { [pscustomobject]@{ T = $_.T; Lines = @(Line '3:14' 0.57 0.87 0.02 0.013); Faces = @() } }); if ($null -ne (Find-PlayerClock $still)) { throw 'a standing clock was taken for a playing one' } }
Check 'the stretches the song played are worked out from the clock: started, stopped, started again' {
    $script:partsU = @(Get-PlayedParts $script:clockU.Looks); Equal $script:partsU.Count 2
    foreach ($w in @(@(0, 35, 75, 0, 40), @(1, 95, 113, 40, 58))) { $p = $script:partsU[$w[0]]; if ([Math]::Abs($p.Start - $w[1]) -gt 2.5 -or [Math]::Abs($p.End - $w[2]) -gt 2.5) { throw "part $($w[0]) is $($p.Start) to $($p.End), wanted $($w[1]) to $($w[2])" }; if ([Math]::Abs($p.From - $w[3]) -gt 2.5 -or [Math]::Abs($p.To - $w[4]) -gt 2.5) { throw "part $($w[0]) runs from $($p.From) to $($p.To) on the song's clock" } } }
Check 'a song that only stood still is not said to have played' { if (@($script:partsU | Where-Object { $_.Title -eq 'Old Song' }).Count) { throw 'Old Song was given a stretch' } }
Check 'a look where the title was not read does not turn the artist line into a title' { foreach ($p in $script:partsU) { Equal $p.Title 'Test Song'; Equal $p.ArtistLine 'Some Artist - The Album' }; if (@($script:clockU.Looks | Where-Object { $_.Title -match 'Artist' }).Count) { throw 'the artist line was read as a title' } }
Check 'two people on camera are counted, and a face that never moves is taken for a picture' { $p = Get-PeopleOnCamera $looksU; Equal $p.count 2; Equal $p.how 'measured'; if ($p.note -notmatch 'never moved') { throw "the note says: $($p.note)" } }
function New-TestSong { return [pscustomobject]@{ id = 1; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = 'Test Song'; artistLine = 'Some Artist - The Album' }; bySound = [pscustomobject]@{ title = ''; artist = ''; note = '' }
    parts = @([pscustomobject]@{ start = 35.0; end = 75.0; from = 0; to = 40; how = 'read' }, [pscustomobject]@{ start = 95.0; end = 113.0; from = 40; to = 58; how = 'read' }); soundAgrees = 1; player = $null; lyrics = $null; lyricsSeen = @([pscustomobject]@{ at = 50; lines = @('la la love is here') }) } }
function New-TestWords([string]$track = 'mixed') { $ws = @(); foreach ($g in @(@(10.0, 'hello there friends'), @(50.0, 'la la love is'), @(60.0, 'this part is so good'), @(80.0, 'that was good'), @(120.0, 'what a great song.'))) { $at = $g[0]; foreach ($x in ($g[1] -split ' ')) { $ws += [pscustomobject]@{ s = $at; e = $at + 0.3; w = $x; song = 0 }; $at += 0.35 } }
    return [pscustomobject]@{ how = 'measured'; ear = 'made up'; track = $track; wordTimes = $true; words = $ws; phrases = @(); note = '' } }
$script:songU = New-TestSong; $script:trU = $null; $script:talkU = @()
Check 'words heard while the song plays are marked with it and not trusted as the creator''s own' {
    $script:trU = Add-SongMarks (New-TestWords) @($script:songU); $ph = @($script:trU.phrases); Equal $ph.Count 5
    Equal (@($script:trU.words | Where-Object { $_.song -eq 1 }).Count) 9
    Equal "$($ph[0].song) $($ph[0].trusted)" '0 True'; Equal "$($ph[1].song) $($ph[1].trusted)" '1 False'; Equal "$($ph[2].song) $($ph[2].trusted)" '1 False'; Equal "$($ph[3].song) $($ph[3].trusted)" '0 True'; Equal "$($ph[4].song) $($ph[4].trusted)" '0 True' }
Check 'a line the screen showed as a lyric is marked as one; talk over the song is not' { $ph = @($script:trU.phrases); Equal $ph[1].lyricOnScreen 'True'; Equal $ph[2].lyricOnScreen 'False' }
Check 'words from the microphone''s own track are the creator''s even while the song plays' { $t = Add-SongMarks (New-TestWords 'mic') @($script:songU); Equal @($t.phrases)[2].song 1; Equal @($t.phrases)[2].trusted 'True' }
Check 'timed phrases (no single words) are marked the same way' { $t = New-TestWords; $t.words = @(); $t.phrases = @([pscustomobject]@{ start = 9.0; end = 12.0; text = 'hello there'; song = 0; trusted = $true; lyricOnScreen = $false }, [pscustomobject]@{ start = 60.0; end = 64.0; text = 'so good'; song = 0; trusted = $true; lyricOnScreen = $false }); $t = Add-SongMarks $t @($script:songU); Equal "$(@($t.phrases)[0].song) $(@($t.phrases)[1].song) $(@($t.phrases)[1].trusted)" '0 1 False' }
Check 'the talk between is tied to the song it is about: before it, a pause inside it, after it' {
    $script:talkU = @(Get-TalkSpans @($script:songU) 150 $script:trU); Equal $script:talkU.Count 3
    Equal "$($script:talkU[0].kind) $($script:talkU[0].start)-$($script:talkU[0].end) about '$($script:talkU[0].about)' leads $($script:talkU[0].leadsInto)" "before 0-35 about '' leads 1"
    Equal "$($script:talkU[1].kind) $($script:talkU[1].start)-$($script:talkU[1].end) about $($script:talkU[1].about)" 'pause 75-95 about 1'; Equal "$($script:talkU[2].kind) $($script:talkU[2].start)-$($script:talkU[2].end) about $($script:talkU[2].about)" 'after 113-150 about 1'
    Equal $script:talkU[1].aboutHow 'guessed'; Equal "$($script:talkU[0].words) $($script:talkU[1].words) $($script:talkU[2].words)" '3 3 4' }
Check 'a title read on screen is kept as read, with the artist and album from the line under it' { $s = New-TestSong; Set-SongNames @($s); Equal $s.title 'Test Song'; Equal $s.titleHow 'read'; Equal $s.artist 'Some Artist'; Equal $s.album 'The Album' }
Check 'a title the sound and the screen agree on is kept as measured' { $s = New-TestSong; $s.bySound.title = 'Test Song (Remastered)'; $s.bySound.artist = 'Some Artist'; Set-SongNames @($s); Equal $s.title 'Test Song (Remastered)'; Equal $s.titleHow 'measured'; Equal $s.titleDoubt '' }
Check 'when the sound and the screen disagree the title is left empty, and both are kept' { $s = New-TestSong; $s.bySound.title = 'Another Tune'; $s.bySound.artist = 'Someone Else'; Set-SongNames @($s); Equal $s.title ''; Equal $s.artist ''; if ($s.titleDoubt -notmatch 'Test Song' -or $s.titleDoubt -notmatch 'Another Tune') { throw "the doubt says: $($s.titleDoubt)" } }
Check 'a song nobody could name has no title: one is never made up' { $s = New-TestSong; $s.onScreen.titleLine = ''; $s.onScreen.artistLine = ''; Set-SongNames @($s); Equal $s.title ''; Equal $s.artist ''; if ($s.titleBy -notmatch 'not established') { throw $s.titleBy }; Equal (Get-SongLabel $s) 'a song the tool could not name' }
$script:uU = $null
Check 'the file keeps its shape when written and read back (a list of one stays a list)' {
    $s = New-TestSong; Set-SongNames @($s); $f = Join-Path $tmp 'und\understanding.json'
    Write-UnderstandingFile $f ([ordered]@{ version = 1; recording = [pscustomobject]@{ name = 'x.mp4' }; songs = @($s); talk = @($script:talkU); transcript = $script:trU; notes = @('one note') })
    Equal ([IO.File]::ReadAllBytes($f)[0]) 123; $script:uU = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
    Equal @(Get-UnderstoodSongs $script:uU).Count 1; Equal @($script:uU.songs[0].parts).Count 2; Equal @($script:uU.notes).Count 1; Equal @($script:uU.transcript.words).Count 19; Equal $script:uU.songs[0].title 'Test Song' }
$script:candU = @()
Check 'a Reactions candidate comes from a song stopping, and carries the song that caused it' {
    $script:candU = @(Get-ReactionCandidates $script:uU $null 150); Equal $script:candU.Count 2
    Equal "$($script:candU[0].Why) $($script:candU[0].Kind) song $($script:candU[0].SongId) $($script:candU[0].SongStart)-$($script:candU[0].SongEnd) at $($script:candU[0].PeakSec)" 'reaction pause song 1 35-75 at 78'
    Equal "$($script:candU[1].Why) $($script:candU[1].Kind) song $($script:candU[1].SongId) $($script:candU[1].SongStart)-$($script:candU[1].SongEnd) at $($script:candU[1].PeakSec)" 'reaction after song 1 95-113 at 116'
    Equal "$($script:candU[1].WinStart) $($script:candU[1].WinLen)" '68 82' }
Check 'a loud moment over the music is a candidate too, inside its song' { $lv = New-Object double[] 150; for ($i = 0; $i -lt 150; $i++) { $lv[$i] = -30.0 }; $lv[55] = -18.0; $c = @(Get-ReactionCandidates $script:uU $lv 150 | Where-Object { $_.Kind -eq 'during' }); Equal $c.Count 1; Equal "$($c[0].PeakSec) $($c[0].SongId)" '55 1' }
Check 'a clip knows which song it belongs to, and where the song plays inside it' { $n = Get-SongForMoment $script:uU 108 12; Equal "$($n.id) $($n.title) $($n.inClipFrom)-$($n.inClipTo) $($n.relation)" '1 Test Song 0-5 plays in the clip'; Equal "$($n.start)-$($n.end)" '95-113' }
Check 'a clip of the talk after a song still knows the song, and says the song is not in it' { $n = Get-SongForMoment $script:uU 130 10; Equal $n.id 1; if ($n.relation -notmatch '^stopped 17 seconds before') { throw $n.relation }; if ($null -ne $n.inClipFrom) { throw 'it says the song plays in the clip' } }
Check 'a clip nowhere near a song belongs to none' { $u2 = [pscustomobject]@{ songs = @([pscustomobject]@{ id = 1; title = 'T'; artist = ''; album = ''; titleHow = 'read'; parts = @([pscustomobject]@{ start = 10.0; end = 40.0 }) }) }; if ($null -ne (Get-SongForMoment $u2 400 20)) { throw 'it was given a song' } }
Check 'the judge is given the lines with the song marked on them' { $l = @(Get-UnderstoodLines $script:uU 45 40); Equal $l.Count 3; if ($l[0].Text -notmatch '^\(song playing; the screen shows these words as a lyric\) la la') { throw $l[0].Text }; if ($l[1].Text -notmatch '^\(song playing: may be the song''s own words\) this part') { throw $l[1].Text }; Equal $l[2].Text 'that was good' }

Write-Output 'The AI judge''s brief:'
$realSet = $script:SettingsFile; $script:SettingsFile = Join-Path $tmp 'kind.json'
try {
    [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction","topic":""}'); $script:briefR = Get-PickerBrief; $script:briefROwn = Convert-BriefForContent $script:PickerBriefReactions      # the second leaves out the creator's own house rules
    [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"gameplay"}'); $script:briefG = Get-PickerBrief
} finally { $script:SettingsFile = $realSet }
Check 'for Reactions the judge is not told to reject music' { if ($script:briefR -match 'loudness is just music' -or $script:briefROwn -match '(?i)reject[^.\n]*\bmusic') { throw 'it still tells the judge to reject music' }; if ($script:briefROwn -match 'GTA|gameplay around it|chase, crash') { throw 'it still reads as the gameplay brief' } }
Check 'for Reactions the judge is told the music is the subject and the clip must show what is reacted to' { if ($script:briefR -notmatch 'must show what is being reacted to') { throw 'the rule is missing' }; if ($script:briefR -notmatch 'Music playing is the subject') { throw 'music as the subject is missing' }; if ($script:briefR -notmatch 'Never treat a lyric as something the creator said') { throw 'the lyric warning is missing' } }
Check 'for gameplay the brief is as it was' { if ($script:briefG -notmatch 'You are the short-form editor for a GTA 6 streamer') { throw 'the opening changed' }; if ($script:briefG -notmatch 'moments where the loudness is just music, sirens or engine noise') { throw 'the gameplay rule about music is gone' }; if ($script:briefG -cmatch 'REACTION videos' -or $script:briefG -match 'must show what is being reacted to') { throw 'it reads as a reactions brief' } }
Check 'both routes to the AI (the Claude login and the API) are given that one brief' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Claude-Picker.ps1'))
    Equal (([regex]::Matches($t, '\$system = Get-PickerBrief')).Count) 1; if ($t -match '\$system = @''') { throw 'a brief is still typed into the judge itself' }
    if ($t -notmatch "'brief\.md'\), \`$system, \`$utf8\)") { throw 'the Claude-login route does not write that brief' }; if ($t -notmatch '(?m)^\s*system = \$system\r?$') { throw 'the API route does not send that brief' } }

# Steps 5 to 8 of the clip plan, for clips from a Reactions recording: captions from the creator's own words only, the
# music player bar (lyric lines as read off the screen, the song's name, its clock), and a headline that was written.
# Made-up understandings first (no tools needed). The clip maker itself was run by hand on a real recording; here a
# frame of the made-up reaction clip is drawn with the bar on it, further down.
function Copy-TestU { return ($script:uU | ConvertTo-Json -Depth 9 | ConvertFrom-Json) }
function New-TestRx([double]$start, [double]$len, $u = $script:uU) { return [pscustomobject]@{ U = $u; Start = $start; Length = $len; Song = @($u.songs)[0]; Meta = $null; Songs = @($u.songs) } }
function New-SungWords([double]$at, [string]$text) { $o = @(); foreach ($x in ($text -split ' ')) { $o += [pscustomobject]@{ s = $at; e = $at + 0.3; w = $x; song = 1 }; $at += 0.35 }; return $o }
$noLyrics = [pscustomobject]@{ lines = @(); words = @(); how = ''; note = 'none were read' }
Write-Output 'Reactions clips, step 5: captions from the creator''s own words only:'
Check 'captions take only the words said while no song plays' { $w = @(Get-CreatorWords $script:uU 0 150); Equal $w.Count 10; Equal (@($w | ForEach-Object { $_.w }) -join ' ') 'hello there friends that was good what a great song.'; Equal (@($w | Where-Object { $_.how -ne 'measured' }).Count) 0 }
Check 'a clip with none of the creator''s own words gets NO captions, never the song''s words' { $r = Get-ReactionCaptions (New-TestRx 45 25) $noLyrics 12; Equal @($r.Cues).Count 0; if ($r.Said -notmatch 'never shown as captions') { throw $r.Said } }
Check 'from the microphone''s own track every word is the creator''s, song or no song' { $u = Copy-TestU; $u.transcript.track = 'mic'; $w = @(Get-CreatorWords $u 45 75); Equal $w.Count 9; Equal (@($w | Where-Object { $_.how -ne 'measured' }).Count) 0 }
$bagT = @('la', 'love', 'is', 'here', 'forever', 'tonight', 'heart', 'you', 'and', 'mine')
$script:overU = Copy-TestU; $script:overU.transcript.words = @(New-SungWords 40.0 'forever harts tonight okay bright') + @(New-SungWords 50.0 'wow that sounds completely different honestly') + @(New-SungWords 60.0 'la la forevr shines alone bright')
Check 'talk over the song is captioned only when the lyric lines on screen show it is not the song (and it is marked as a guess)' { $w = @(Get-CreatorWords $script:overU 35 75 $bagT); Equal (@($w | ForEach-Object { $_.w }) -join ' ') 'wow that sounds completely different honestly'; Equal (@($w | Where-Object { $_.how -ne 'guessed' }).Count) 0 }
Check 'a breath with one word of the song in it is left out whole, however many other words were misheard' { $w = @(Get-CreatorWords $script:overU 35 49 $bagT); Equal $w.Count 0 }
Check 'a word heard nearly right (forevr for forever) still counts as the song''s' { $w = @(Get-CreatorWords $script:overU 59 75 $bagT); Equal $w.Count 0; Equal (Get-EditDistance 'lavin' 'living') 2 }
Check 'with no lyric lines read off the screen, nothing said over the song is captioned' { Equal @(Get-CreatorWords $script:overU 35 75 @()).Count 0; Equal @(Get-CreatorWords $script:overU 35 75 $bagT $false).Count 0 }
Check 'timed phrases with no single words: only the trusted ones are used, never one heard under the song' { $u = Copy-TestU; $u.transcript.words = @(); $w = @(Get-CreatorWords $u 0 150); Equal (@($w | ForEach-Object { $_.w }) -join ' ') 'hello there friends that was good what a great song.'; Equal $w[0].how 'estimated' }
Check 'the understanding heard no words at all: the clip is listened to afresh and only lines said while no song plays are kept' {
    $u = Copy-TestU; $u.transcript.words = @(); $u.transcript.phrases = @(); $heard = { @([pscustomobject]@{ Start = 2.0; End = 4.0; Text = 'a lyric of the song' }, [pscustomobject]@{ Start = 16.0; End = 18.0; Text = 'that was good' }) }
    $r = Get-ReactionCaptions (New-TestRx 60 30 $u) $noLyrics 12 $heard; Equal @($r.Cues).Count 1; Equal $r.Cues[0].Text 'that was good'; if ($r.Said -notmatch '1 heard under the song were left out') { throw $r.Said }
    $r2 = Get-ReactionCaptions (New-TestRx 60 30 $u) $noLyrics 12; Equal @($r2.Cues).Count 0 }
Check 'caption lines are short, break at a pause or the end of a sentence, and keep each word''s own time' {
    $ws = @(@(10.0, 'Wow.'), @(10.4, 'That'), @(10.7, 'was'), @(11.0, 'outstanding'), @(13.0, 'yes') | ForEach-Object { [pscustomobject]@{ s = $_[0]; e = $_[0] + 0.3; w = $_[1]; how = 'measured' } })
    $c = @(ConvertTo-CaptionCues $ws 8 20 11); Equal $c.Count 3; Equal "$($c[0].Text)|$($c[1].Text)|$($c[2].Text)" 'Wow.|That was outstanding|yes'
    Equal ([Math]::Round($c[1].Start, 2)) 2.4; Equal @($c[1].Words).Count 3; Equal ([Math]::Round($c[1].Words[2].S, 2)) 3; if ($c[1].End -gt $c[2].Start + 0.001) { throw 'a line runs into the next' }; if ($c[1].End -lt 3.3) { throw 'a line ends before its last word does' } }
Check 'on a tall clip nothing may sit in the top 250, the bottom 400 or under the right-hand rail from 940 across' { $z = Get-ClipSafeZone 1080 1920; Equal "$($z.Top) $($z.Bottom) $(1080 - $z.Right)" '250 400 940' }
Check 'captions are about 80 pixels tall unless Small or Large is chosen, kept with the brand look or the settings' {
    $oldB = $script:BrandFile; $oldS = $script:SettingsFile
    try {
        $script:BrandFile = Join-Path $tmp 'no-brand.json'; $script:SettingsFile = Join-Path $tmp 'no-settings.json'; Equal (Get-CaptionSizeName) 'M'; Equal (Get-CaptionLetterHeight 1920) 80
        [IO.File]::WriteAllText($script:SettingsFile, '{"captionSize":"S"}'); Equal (Get-CaptionLetterHeight 1920) 64
        [IO.File]::WriteAllText($script:BrandFile, '{"captionSize":"Large"}'); Equal (Get-CaptionSizeName) 'L'; Equal (Get-CaptionLetterHeight 1920) 96; Equal (Get-CaptionLetterHeight 1080) 54
    } finally { $script:BrandFile = $oldB; $script:SettingsFile = $oldS }
    $fs = Get-CapFontSize 'Arial Black' 80; if ($fs -lt 135 -or $fs -gt 180) { throw "a font size of $fs for 80 pixel letters" }; if ((Get-CaptionLineChars 1080 1920 80) -lt 9) { throw 'too few letters fit on a line' } }
Check 'a caption file made the old way (gameplay) is written as it always was' {
    $ass = Join-Path $tmp 'old.ass'; New-AssFile -OutPath $ass -Cues @([pscustomobject]@{ Start = 1; End = 2; Text = 'hi there' }) -W 1080 -H 1920 -MarginV 441; $t = [IO.File]::ReadAllText($ass)
    if ($t -notmatch '(?m)^Style: Cap,[^,]+,64,&H00FFFFFF,.*,1,8,0,2,70,70,441,1\r?$') { throw 'the caption style changed' }; if ($t -match 'Style: (Note|Bar)') { throw 'a style that does not belong is in it' }; if ($t -notmatch '(?m)^Dialogue: 0,0:00:01.00,0:00:02.00,Cap,,0,0,0,,hi there\r?$') { throw 'the caption line changed' } }
Check 'a Reactions caption file has the bigger letters and stays clear of the rail' {
    $ass = Join-Path $tmp 'rx.ass'; New-AssFile -OutPath $ass -Cues @([pscustomobject]@{ Start = 1; End = 2; Text = 'hi' }) -W 1080 -H 1920 -MarginV 441 -CapSize 157 -MarginL 70 -MarginR 140; $t = [IO.File]::ReadAllText($ass)
    if ($t -notmatch '(?m)^Style: Cap,[^,]+,157,.*,1,20,0,2,70,140,441,1\r?$') { throw 'size, edge or margins are not as asked' } }
Check 'the Word look lights each word when it is really said' {
    $ass = Join-Path $tmp 'w.ass'; $cue = [pscustomobject]@{ Start = 0.0; End = 2.0; Text = 'one two'; Words = @([pscustomobject]@{ S = 0.0; E = 0.3; W = 'one' }, [pscustomobject]@{ S = 1.5; E = 1.9; W = 'two' }) }
    New-AssFile -OutPath $ass -Cues @($cue) -Style 'word' -W 1080 -H 1920; $t = [IO.File]::ReadAllText($ass)
    if ($t -notmatch 'Dialogue: 0,0:00:00.00,0:00:01.50,Cap' -or $t -notmatch 'Dialogue: 0,0:00:01.50,0:00:02.00,Cap') { throw 'the words are not lit at their own times' }
    $cue.Words = $null; New-AssFile -OutPath $ass -Cues @($cue) -Style 'word' -W 1080 -H 1920; if ([IO.File]::ReadAllText($ass) -notmatch 'Dialogue: 0,0:00:00.00,0:00:01.00,Cap') { throw 'without word times the share by length is gone' } }

Write-Output 'Reactions clips, steps 6 and 7: the music player bar (lyric lines, the song''s name, its clock):'
$script:barU = Copy-TestU; $script:barU.songs[0] | Add-Member -NotePropertyName length -NotePropertyValue 60 -Force
$lyT = [pscustomobject]@{ lines = @([pscustomobject]@{ s = 2.0; e = 6.0; text = 'la la love is here'; next = 'and you are too' }, [pscustomobject]@{ s = 20.0; e = 24.0; text = 'never sung now'; next = '' }); words = @('la', 'love'); how = 'read'; note = '' }
$segT = @(@{ Out = 0.0; Src = 0.0; Len = 30.0 }); $script:barT = $null
Check 'the song''s clock in a clip: running while it plays, standing where it stopped after' {
    $sp = @(Get-SongSpansInClip @($script:barU.songs)[0] 100 30); Equal $sp.Count 2; Equal "$($sp[0].Playing) $($sp[0].A)-$($sp[0].B) $($sp[0].PosA)-$($sp[0].PosB)" 'True 0-13 45-58'; Equal "$($sp[1].Playing) $($sp[1].A)-$($sp[1].B) $($sp[1].PosA)-$($sp[1].PosB)" 'False 13-30 58-58'
    $sp = @(Get-SongSpansInClip @($script:barU.songs)[0] 20 30); Equal "$($sp[0].Playing) $($sp[0].B) $($sp[0].PosA)" 'False 15 0'; Equal "$($sp[1].Playing) $($sp[1].PosB)" 'True 15'; Equal (Format-SongClock 133.9) '2:13' }
Check 'the card names the song and the artist for the whole clip' {
    $script:barT = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT; $t = $script:barT.Events -join "`n"
    if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:30.00,BarTitle,.*Test Song$') { throw 'the title is not on for the whole clip' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:30.00,BarArtist,.*Some Artist . The Album$') { throw 'the artist line is not on for the whole clip' } }
Check 'the progress line follows the song''s own clock, and stands still, marked as paused, once the song stops' {
    $t = $script:barT.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:01.00,BarClock,.*\}0:45$' -or $t -notmatch '(?m)^Dialogue: 5,0:00:12.00,0:00:13.00,BarClock,.*\}0:57$') { throw 'the clock does not run with the song' }
    if ($t -notmatch '(?m)^Dialogue: 5,0:00:13.00,0:00:30.00,BarClock,.*\}0:58$') { throw 'the clock does not stand at 0:58 after the song stops' }
    if (@($script:barT.Events | Where-Object { $_ -match '^Dialogue: 5,0:00:00.00,0:00:13.00,BarShape.*\\t\(\\clip' }).Count -ne 1) { throw 'the line does not grow while the song plays' }
    if (@($script:barT.Events | Where-Object { $_ -match '^Dialogue: 5,0:00:13.00,0:00:30.00,BarShape.*\\clip' -and $_ -notmatch '\\t\(' }).Count -ne 1) { throw 'the line does not stand still after it' } }
Check 'a lyric line shows only while the song plays, with the next line dim, and only lines that were read' {
    $t = $script:barT.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:02.00,0:00:06.00,BarLyric,.*la la love is here$') { throw 'the line read off the screen is not shown at its time' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:02.00,0:00:06.00,BarNext,.*and you are too$') { throw 'the next line is not under it' }
    if ($t -match 'never sung now') { throw 'a lyric line is shown while the song is not playing' }; Equal $script:barT.LyricEvents 1; if (($script:barT.Styles -join "`n") -notmatch 'Style: BarLyric,[^,]+,\d+,[^,]+,[^,]+,[^,]+,[^,]+,0,-1,') { throw 'lyrics are not in their own italic style' }; if ($t -match ',Cap,') { throw 'a lyric is written in the caption style' } }
Check 'with no lyric lines read, the bar still shows the title, the artist and the progress, and no lyric' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $noLyrics 1080 1920 $segT; $t = $b.Events -join "`n"; Equal $b.LyricEvents 0; if ($t -match 'BarLyric|BarNext') { throw 'a lyric row is drawn' }; if ($t -notmatch 'BarTitle,.*Test Song' -or $t -notmatch 'BarClock') { throw 'the name or the clock is gone' }; if ($b.Said -notmatch 'no lyric line is shown') { throw $b.Said }; if ($b.Box.H -ge $script:barT.Box.H) { throw 'the bar keeps room for lyric rows it does not have' } }
Check 'a clip of the talk after the song still carries the song''s name, paused where it stopped' { $b = New-SongBar (New-TestRx 130 10 $script:barU) $lyT 1080 1920 @(@{ Out = 0.0; Src = 0.0; Len = 10.0 }); $t = $b.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:10.00,BarTitle,.*Test Song$') { throw 'the name is gone' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:10.00,BarClock,.*\}0:58$') { throw 'it is not paused at 0:58' }; if ($t -match 'BarLyric') { throw 'a lyric is shown with no song playing' } }
Check 'a song the understanding could not name gets no card at all: a name is never guessed' { $u = Copy-TestU; $u.songs[0].title = ''; if ($null -ne (New-SongBar (New-TestRx 100 30 $u) $lyT 1080 1920 $segT)) { throw 'a card was drawn' }; $rxN = New-TestRx 100 30; $rxN.Song = $null; if ($null -ne (New-SongBar $rxN $lyT 1080 1920 $segT)) { throw 'a card was drawn with no song' } }
Check 'without the song''s length there is a clock but no made-up progress line' { $b = New-SongBar (New-TestRx 100 30) $noLyrics 1080 1920 $segT; if (($b.Events -join "`n") -match '\\t\(\\clip') { throw 'a progress line was drawn' }; if ($b.Said -notmatch 'no progress line') { throw $b.Said } }
Check 'the bar sits inside the safe areas, and the captions go above it' { $x = $script:barT.Box; if ($x.Y -lt 250 -or $x.Y + $x.H -gt 1520 -or $x.X + $x.W -gt 940 -or $x.X -lt 40) { throw "the bar is at $($x.X),$($x.Y) and $($x.W) by $($x.H)" }; if ((Get-SongBarBlend $script:barT) -notmatch '^,split=3\[sbb1\]\[sbb2\]\[sbb4\];\[sbb2\]crop=\d+:\d+:\d+:\d+,gblur.*enable=''between\(t,2\.000,6\.000\)''$') { throw 'the picture behind it is not softened' }; Equal (Get-SongBarBlend $null) '' }
Check 'the bar is as tall as the name and the progress line need, and opens for the lyric rows only while a line is showing' {
    $p = @($script:barT.Events | Where-Object { $_ -match '^Dialogue: 3,' }); Equal $p.Count 3; if ($p[0] -notmatch '^Dialogue: 3,0:00:00.00,0:00:02.00,' -or $p[1] -notmatch '^Dialogue: 3,0:00:02.00,0:00:06.00,' -or $p[2] -notmatch '^Dialogue: 3,0:00:06.00,0:00:30.00,') { throw 'the pane does not open and close with the lyric line' }
    if ($p[0] -ne ($p[2] -replace '0:00:06.00,0:00:30.00', '0:00:00.00,0:00:02.00') -or $p[1].Length -le 10 -or $p[1] -eq ($p[0] -replace '0:00:00.00,0:00:02.00', '0:00:02.00,0:00:06.00')) { throw 'the open pane is the same as the closed one' } }
Check 'in a cut that opens on a later moment, the bar follows what is on screen' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 @(@{ Out = 0.0; Src = 10.0; Len = 2.0 }, @{ Out = 2.0; Src = 0.0; Len = 13.0 }); $t = $b.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:04.00,0:00:08.00,BarLyric,.*la la love is here$') { throw 'the lyric did not move with the cut' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:01.00,BarClock,.*\}0:55$') { throw 'the opening does not show the clock of the moment it shows' } }
Check 'which line is being sung is told by its brightness, and a long line on two rows is read as one' {
    function LL([string]$t, [double]$y, [double]$light) { return [pscustomobject]@{ Text = $t; X = 0.1; Y = $y; W = 0.5; H = 0.05; Light = $light } }
    $k = Read-LyricLook @((LL 'Life is worth living again' 0.30 240), (LL 'Relationship on a ski slope' 0.40 150), (LL 'Avalanche coming down' 0.50 110), (LL 'slow' 0.565 110)); Equal $k.Current 'Life is worth living again'; Equal $k.Next 'Relationship on a ski slope'
    $k = Read-LyricLook @((LL 'Oh, show your grace' 0.20 231), (LL 'Had a couple dollars and a' 0.30 232), (LL 'quarter tank of gas' 0.365 232), (LL 'With a long journey ahead' 0.47 134)); Equal $k.Current 'Had a couple dollars and a quarter tank of gas'; Equal $k.Next 'With a long journey ahead'
    $k = Read-LyricLook @((LL 'one line' 0.30 200), (LL 'another line' 0.40 200), (LL 'a third line' 0.50 198)); Equal $k.Current ''
    $k = Read-LyricLook @((LL 'Written By: Some Body, Some One' 0.30 240)); Equal $k.Current ''; Equal (Read-LyricLook @((LL 'the only line' 0.30 180))).Current 'the only line' }
Check 'the lines come out in the order they were sung, each with its time; a reading seen once is dropped' {
    $looks = @(@(0.0, 'A line here'), @(0.5, 'A line here'), @(1.0, 'A line hene'), @(1.5, 'Another line now'), @(2.0, 'Another line now'), @(2.5, 'blip') | ForEach-Object { [pscustomobject]@{ T = $_[0]; Current = $_[1]; Next = 'what comes next' } })
    $l = @(ConvertTo-LyricLines $looks 0.5); Equal $l.Count 2; Equal "$($l[0].text) $($l[0].s)-$($l[0].e)" 'A line here 0-1.25'; Equal "$($l[1].text) $($l[1].s)-$($l[1].e) $($l[1].next)" 'Another line now 1.25-2.25 what comes next' }
Check 'where a found clip sits in the recording is kept with it, or read from its name; a clip with no understanding beside it is not a Reactions clip' {
    Equal (Get-ClipRecStart ([pscustomobject]@{ recStart = 63.0 }) 'x highlight 01 at 0-04-08') 63; Equal (Get-ClipRecStart $null '2026-09-02 15-21-53 highlight 01 at 0-04-08') 248; Equal (Get-ClipRecStart $null '2026-09-02 15-21-53 highlight 01 at 1-00-05') 3605; if ($null -ne (Get-ClipRecStart $null 'my own clip')) { throw 'a start was made up' }
    $d = Join-Path $tmp 'plain'; New-Item -ItemType Directory -Force $d | Out-Null; $f = Join-Path $d 'r highlight 01 at 0-01-00.mp4'; [IO.File]::WriteAllText($f, 'x'); if ($null -ne (Get-ReactionContext (Get-Item $f) 30)) { throw 'a gameplay clip was taken for a Reactions clip' } }

Write-Output 'Reactions clips, step 8: a written headline, always:'
Check 'the title written for the clip comes first, then the text the creator typed' { Equal (Select-ClipHeadline 'The final chorus got him' 'typed text').Text 'The final chorus got him'; $h = Select-ClipHeadline '' 'My own words here'; Equal $h.Text 'My own words here'; if ($h.Why -notmatch 'you typed') { throw $h.Why } }
Check 'with neither there is NO headline: one is never made from what was heard' { $h = Select-ClipHeadline '' ''; Equal $h.Text ''; if ($h.Why -notmatch 'no title was written') { throw $h.Why }
    foreach ($f in 'Convert-Clip.ps1', 'Caption-Styles.ps1', 'Reaction-Layers.ps1') { if ([IO.File]::ReadAllText((Join-Path $root $f)) -match 'Get-SpokenHook') { throw "$f still knows the headline made from what was said" } } }
Check 'a headline cut off with dots is refused' { foreach ($t in 'I did not expect that type of...', 'So this is what he meant..', ('He said' + [char]0x2026)) { if (-not (Get-HeadlineProblem $t)) { throw "accepted: $t" } }; Equal (Select-ClipHeadline 'Okay I was I did not expect...' '').Text ''; Equal (Get-HeadlineProblem 'Mr. Dough got him') '' }
Check 'a line of the song, or the song''s own title, is refused as a headline; a claim about it is not' {
    $ly = @('Life is worth living again', 'Said it ain''t ever over'); if ((Get-HeadlineProblem 'LIFE IS WORTH LIVING AGAIN!' $ly) -notmatch 'line of the song') { throw 'a lyric passed' }; if ((Get-HeadlineProblem 'Life Is Worth Living' @() 'Life Is Worth Living') -notmatch 'line of the song') { throw 'the song title passed' }
    Equal (Get-HeadlineProblem 'The final chorus got him' $ly 'Life Is Worth Living') ''; Equal (Select-ClipHeadline 'Said it aint ever over' 'Bieber caught them off guard' $ly).Text 'Bieber caught them off guard' }
Check 'the clip maker asks for the headline that way, and marks a clip that has none' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'Select-ClipHeadline \$hookText') { throw 'the headline is not chosen by Select-ClipHeadline' }; if ($t -notmatch 'needsHeadline = \$\(if \(\$hookText\) \{ \$null \} else \{ \$true \}\)') { throw 'a clip with no headline is not marked' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($t -notmatch 'NotePropertyName needsHeadline') { throw 'a found clip is not marked when it has no title' }; if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Review.ps1')) -notmatch 'NEEDS A HEADLINE') { throw 'Found clips does not say so' } }
Check 'no "Wait for it..." is filled in anywhere any more, and the small note style is gone' { foreach ($f in 'Clip-Review.ps1', 'Change-Clip.ps1', 'Chat-Clip.ps1', 'Clip-Settings.glass.ps1') { if ([IO.File]::ReadAllText((Join-Path $root $f)) -match '''Wait for it') { throw "$f still fills it in" } }; if ([IO.File]::ReadAllText((Join-Path $root 'Caption-Styles.ps1')) -match 'Style: Note|''Note''') { throw 'the Note style is still there' } }
Check 'the Reactions judge is told how to write the headline: three to six words, a claim, never a lyric, never cut off' {
    foreach ($w in 'three to six words', 'one specific claim a viewer could argue with', 'never a line of the song', 'never ends in dots', 'leave the title empty') { if ($script:briefROwn -notmatch [regex]::Escape($w)) { throw "missing: $w" } }
    if ($script:briefROwn -match 'written like a TikTok caption') { throw 'the old instruction is still there' }; if ($script:briefG -notmatch 'title: a short hook for the clip, under 60 characters') { throw 'the gameplay brief changed' } }

Write-Output 'Naming a song by its sound (it sends a piece of the song to Shazam) is off unless it is turned on:'
$realSetS = $script:SettingsFile
try {
    $script:SettingsFile = Join-Path $tmp 'shazam.json'; [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction"}')
    Check 'with nothing said in the settings it is OFF' { Equal (Get-UnderstandSettings).songBySound 'False' }
    Check 'switched off, nothing is asked of Shazam, and the understanding says so and what turning it on would send' { $s = New-TestSong; $said = Add-SongNamesBySound 'no-such-file.mp4' @($s) (Get-UnderstandSettings) $null; if ($said -notmatch 'switched off' -or $said -notmatch 'nothing was sent off this PC' -or $said -notmatch 'sends a 15 second piece of each song to Shazam') { throw $said }; Equal $s.bySound.title ''; if ($s.bySound.note -notmatch 'switched off') { throw $s.bySound.note }
        Set-SongNames @($s); Equal $s.title 'Test Song'; Equal $s.titleHow 'read' }
    Check 'the setup check and the log say in plain words that it is off and what turning it on sends' { $t = Get-SongBySoundText $false; if ($t -notmatch 'is OFF' -or $t -notmatch 'nothing is sent off this PC' -or $t -notmatch '"songBySound": true' -or $t -notmatch '15 second piece of each song to Shazam') { throw $t }
        $src = [IO.File]::ReadAllText((Join-Path $root 'Understand-Recording.ps1')); if ($src -notmatch 'Good = \$good' -or $src -notmatch '\$good = "Ready:[^\r\n]*\$shazam"' -or $src -notmatch 'Bad = "Works in part[^\r\n]*\$shazam"') { throw 'the setup check line does not carry it' }; if ($src -notmatch 'Write-UnderstandLog "[^\r\n]*Get-SongBySoundText') { throw 'the log line does not carry it' }
        if ([IO.File]::ReadAllText((Join-Path $root 'Check-Setup.ps1')) -notmatch 'Add-Item ''Understanding a recording[^\r\n]*\$und\.Good \$und\.Bad') { throw 'the setup check does not show that line' } }
    [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction","songBySound":true}')
    Check 'it stays a setting: turned on, it is on, and the words say what is sent' { Equal (Get-UnderstandSettings).songBySound 'True'; $t = Get-SongBySoundText $true; if ($t -notmatch 'is ON' -or $t -notmatch 'sent to Shazam') { throw $t } }
} finally { $script:SettingsFile = $realSetS }

Write-Output 'Step 8, the two removals:'
Check 'the opening tease no longer carries the "a few seconds earlier" stamp' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -match '(?i)a few seconds earlier') { throw 'the stamp is still written' }; if ($t -match "Style = 'Note'") { throw 'a small note is still put on the clip' } }
Check 'Settings no longer fills in "Wait for it..." as the line before the payoff' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1')); if ($t -match '(?i)wait for it') { throw 'the stock line is still offered' }; if ($t -notmatch "\(N 'RehookText'\)\.Text = \[string\]\`$s\.rehookText\r?\n") { throw 'the box is not filled from the saved line alone' } }

Write-Output 'Understanding a made-up reaction recording (talk, a song with a drawn player, talk; allow a quarter of a minute):'
Check 'the helper that hears words and names songs is plain ASCII' { $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'helpers\understand.py'))) { $n++; if ($line -match '[^\x00-\x7F]') { throw "line $n" } } }
if (Get-UnderstandPython) { Check 'the helper says what this PC has, without fetching anything' { $c = Invoke-UnderstandHelper @('check') 60; if ($c.PSObject.Properties['error'] -and $c.error) { throw "it said: $($c.error)" }; foreach ($k in 'python', 'whisper', 'parakeet', 'songBySound') { if (-not $c.PSObject.Properties[$k]) { throw "no answer for $k" } } } }
else { Skip 'asking the Python helper what this PC has: Python was not found, so words get no time each and songs are not named by sound' }
Skip 'hearing the words and naming a song by its sound: a made-up recording has no speech and no real song (both were tried by hand on a real recording)'
if (-not $ffT -or -not (Test-Path $probeT)) { Skip 'understanding a made-up recording, and finding a reaction in it: ffmpeg and ffprobe were not found on this PC' }
else {
    $ur = Join-Path $tmp 'react'; $urRecs = Join-Path $ur 'recs'; $urName = '2032-04-05 06-07-08'; $urRec = Join-Path $urRecs "$urName.mp4"; New-Item -ItemType Directory -Force $urRecs | Out-Null
    $urBase = '"contentKind":"reaction","captions":false,"hook":false,"aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":true,"layoutFit":false,"layoutGameplay":false,"layoutStory":false,"layoutHook":false,"layoutMix":false,"highlightCount":1,"highlightSeconds":12,"autoBrighten":false,"faceCentre":false,"understandWords":"off","songBySound":false'
    $urSet = Join-Path $ur 'settings.json'; [IO.File]::WriteAllText($urSet, "{$urBase}"); $urSetBlind = Join-Path $ur 'settings-blind.json'; [IO.File]::WriteAllText($urSetBlind, "{$urBase,`"understandScreen`":false}"); $urSetOff = Join-Path $ur 'settings-off.json'; [IO.File]::WriteAllText($urSetOff, "{$urBase,`"understand`":`"off`"}")
    $oldRecsU = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $urRecs; $realSet = $script:SettingsFile
    try {
        # 150 seconds: talk-like bursts of noise to 0:45, two steady tones (the "song") to 1:40, bursts again. On the picture a player:
        # a title, an artist line, a clock that runs only while the song plays, and a lyric line that changes half-way.
        Check 'a made-up reaction recording is made in the temp folder' {
            $font = "fontfile=$(ConvertTo-ClipFilterPath (Get-ClipFontFile arialbd))"      # P14 (J2): the machine's own Arial Bold (Platform.ps1), C:/Windows/Fonts on Windows as before
            $draw = "drawtext=$($font):text='Test Song':x=700:y=520:fontsize=28:fontcolor=white,drawtext=$($font):text='Some Artist - The Album':x=700:y=560:fontsize=24:fontcolor=white," +
                    "drawtext=$($font):text='%{eif\:floor(clip(t-45\,0\,55)/60)\:d}\:%{eif\:mod(floor(clip(t-45\,0\,55))\,60)\:d\:2}':x=640:y=612:fontsize=24:fontcolor=white," +
                    "drawtext=$($font):text='-%{eif\:floor((55-clip(t-45\,0\,55))/60)\:d}\:%{eif\:mod(floor(55-clip(t-45\,0\,55))\,60)\:d\:2}':x=1000:y=612:fontsize=24:fontcolor=white," +
                    "drawtext=$($font):text='the first line we sing':x=640:y=300:fontsize=44:fontcolor=white:enable='between(t,45,72)',drawtext=$($font):text='then another line comes':x=640:y=300:fontsize=44:fontcolor=white:enable='between(t,72,100)'"
            $sound = "aevalsrc='if(between(t,45,100),0.2*sin(2*PI*220*t)+0.2*sin(2*PI*330*t)+0.1*sin(2*PI*110*t),(random(0)*2-1)*0.3*if(lt(mod(t,0.6),0.35),1,0.02))':s=48000:d=150"
            Run-Ff @('-f', 'lavfi', '-i', 'color=c=0x202428:s=1280x720:r=10:d=150', '-f', 'lavfi', '-i', $sound, '-vf', $draw, '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '10', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $urRec); if ((Get-Item $urRec).Length -lt 100000) { throw 'the recording is too small to be real' } }
        $undFile = Join-Path (Get-RecordingClipsFolder $urRec) 'understanding.json'; $script:u1 = $null; $script:u2 = $null
        $script:SettingsFile = $urSetBlind
        Check 'the whole recording is understood into one file beside its clips, before any clip exists' { $script:u1 = Get-RecordingUnderstanding $urRec; if (-not (Test-Path -LiteralPath $undFile)) { throw 'no file was written' }; Equal $script:u1.version 1; Equal $script:u1.recording.name "$urName.mp4"; Equal (@(Get-FoundClipFiles).Count) 0 }
        Check 'the song is found by its sound, between the two stretches of talk (0:45 to 1:40)' { $m = @($script:u1.musicBySound); Equal $m.Count 1; if ([Math]::Abs($m[0].start - 45) -gt 3 -or [Math]::Abs($m[0].end - 100) -gt 3) { throw "music heard from $($m[0].start) to $($m[0].end)" }; Equal $m[0].how 'measured' }
        Check 'with the screen not read, the song is still there, measured by sound, and its title is left empty' { $s = @(Get-UnderstoodSongs $script:u1); Equal $s.Count 1; Equal @($s[0].parts)[0].how 'measured'; Equal $s[0].title ''; Equal $s[0].artist ''; if ($s[0].titleBy -notmatch 'not established') { throw $s[0].titleBy } }
        Check 'the talk before and after is tied to that song' { $t = @($script:u1.talk); Equal $t.Count 2; Equal "$($t[0].kind) leads $($t[0].leadsInto)" 'before leads 1'; Equal "$($t[1].kind) about $($t[1].about)" 'after about 1'; if ([Math]::Abs($t[1].start - 100) -gt 3 -or [Math]::Abs($t[1].end - 150) -gt 1) { throw "the talk after runs $($t[1].start) to $($t[1].end)" } }
        Check 'what was not done is said in plain words, and nobody is named as a speaker' { if ($script:u1.tools.words -notmatch 'switched off') { throw "words: $($script:u1.tools.words)" }; if ($script:u1.tools.songBySound -notmatch 'switched off') { throw "song by sound: $($script:u1.tools.songBySound)" }; if ($script:u1.tools.screen -notmatch 'switched off') { throw "screen: $($script:u1.tools.screen)" }; Equal $script:u1.speakers.told 'False'; Equal @($script:u1.transcript.words).Count 0 }
        Check 'the file is used again, not made again, while the recording is unchanged' { $again = Get-RecordingUnderstanding $urRec; Equal $again.made $script:u1.made }
        $script:SettingsFile = $urSet
        if (-not (Test-ClipCan 'ReadText')) { Skip "reading the player off the screen (its clock, title, artist and lyric lines): $(Get-ClipVisionWhy 'ReadText')" }
        else {
            Check 'the player on screen is read: the song''s title, artist and album' { $script:u2 = Get-RecordingUnderstanding $urRec -Again; $s = @(Get-UnderstoodSongs $script:u2); Equal $s.Count 1; Equal $s[0].onScreen.titleLine 'Test Song'; Equal $s[0].title 'Test Song'; Equal $s[0].titleHow 'read'; Equal $s[0].artist 'Some Artist'; Equal $s[0].album 'The Album' }
            Check 'when it plays is read from the player''s clock, and the sound agrees' { $s = @(Get-UnderstoodSongs $script:u2)[0]; $p = @($s.parts); Equal $p.Count 1; Equal $p[0].how 'read'; if ([Math]::Abs($p[0].start - 45) -gt 3 -or [Math]::Abs($p[0].end - 100) -gt 3) { throw "the clock says $($p[0].start) to $($p[0].end)" }; if ([Math]::Abs($p[0].to - 55) -gt 2) { throw "the song's clock ends at $($p[0].to)" }; if ($s.soundAgrees -lt 0.85) { throw "the sound agrees for only $($s.soundAgrees) of it" } }
            Check 'where the player and the lyric lines sit in the frame is kept, with the lines that were read' { $s = @(Get-UnderstoodSongs $script:u2)[0]; if (-not $s.player -or $s.player.x -lt 0.4 -or $s.player.y -lt 0.6) { throw "player: $($s.player | ConvertTo-Json -Compress)" }; if (-not $s.lyrics -or [Math]::Abs($s.lyrics.y - 0.42) -gt 0.08) { throw "lyrics: $($s.lyrics | ConvertTo-Json -Compress)" }; $all = (@($s.lyricsSeen | ForEach-Object { $_.lines }) -join ' | '); if ($all -notmatch 'first line we sing' -or $all -notmatch 'another line comes') { throw "lyric lines read: $all" } }
            Check 'no people are counted in a picture with nobody in it' { Equal $script:u2.people.count 0; if ($script:u2.people.looked -lt 10) { throw "only $($script:u2.people.looked) pictures were looked at" } }
        }
        $script:saidU = ''
        Check 'on a Reactions recording the finder nominates from the understanding, not from loudness alone' { $script:saidU = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $urSet, '-NoFormat'); if ($script:saidU -notmatch 'Done: 1 highlights') { throw "it said: $script:saidU" }; $notes = [IO.File]::ReadAllText((Join-Path (Split-Path $undFile -Parent) 'highlights.txt')); if ($notes -notmatch 'Picked by: what was understood of the recording \(the reactions to 1 song') { throw 'the notes do not say it came from the understanding' } }
        $foundU = @(Get-FoundClipFiles)
        Check 'the found clip opens while the song still plays and runs on into the reaction (the song stops at 1:40)' { Equal $foundU.Count 1; if ($foundU[0].BaseName -notmatch ' highlight 01 at 0-01-(\d\d)$') { throw "named $($foundU[0].Name)" }; $at = 60 + [int]$Matches[1]; if ($at -gt 98 -or $at -lt 88 -or $at + 12 -lt 102) { throw "it starts at $at s and is 12 seconds long" } }
        Check 'the found clip records which song it belongs to, and when the song plays in it' { $e = @((Get-Content (Join-Path $foundU[0].DirectoryName 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; if (-not $e.PSObject.Properties['song'] -or -not $e.song) { throw 'no song is recorded' }; Equal $e.song.id 1; Equal $e.song.relation 'plays in the clip'; Equal $e.song.inClipFrom 0; if ($e.song.inClipTo -lt 2 -or $e.song.inClipTo -gt 10) { throw "the song is said to play until $($e.song.inClipTo) s of the clip" }; if ([Math]::Abs($e.song.end - 100) -gt 3) { throw "the song is said to stop at $($e.song.end)" }; if ($e.why -notmatch 'understood first') { throw "why: $($e.why)" } }
        Check 'the found clip says where it sits in the recording, and that it still needs a headline (no AI wrote one)' { $e = @((Get-Content (Join-Path $foundU[0].DirectoryName 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; if ($foundU[0].BaseName -notmatch ' at 0-01-(\d\d)$') { throw 'no time in the name' }; Equal $e.recStart (60 + [int]$Matches[1]); Equal $e.recLength 12; Equal $e.needsHeadline 'True' }
        if (-not (Test-ClipCan 'ReadText') -or -not (Get-FullFfmpeg)) { Skip "reading the lyric line off the made-up reaction clip and drawing the player bar onto a frame of it: that needs a text reader (this machine: $(if (Test-ClipCan 'ReadText') { 'has one' } else { Get-ClipVisionWhy 'ReadText' })) and the full video tool" }
        else {
            $script:rxU = $null; $script:lyU = $null
            Check 'the song''s whole length is read from the player (its clock plus the time left)' { $s = @(Get-UnderstoodSongs $script:u2)[0]; if ($null -eq $s.length -or [Math]::Abs($s.length - 55) -gt 1) { throw "length read: $($s.length)" } }
            Check 'an understanding made before the song''s length was kept is put right: the length is read from the player and saved' {
                $raw = Get-Content -LiteralPath $undFile -Raw -Encoding UTF8 | ConvertFrom-Json; $raw.songs[0].length = $null; $o = [ordered]@{}; foreach ($pr in $raw.PSObject.Properties) { $o[$pr.Name] = $pr.Value }; Write-UnderstandingFile $undFile $o
                if ($null -ne (Get-Content -LiteralPath $undFile -Raw -Encoding UTF8 | ConvertFrom-Json).songs[0].length) { throw 'the made-up old file still has a length' }
                $again = Get-RecordingUnderstanding $urRec; if ($null -eq $again.songs[0].length -or [Math]::Abs($again.songs[0].length - 55) -gt 1) { throw "length after: $($again.songs[0].length)" }; Equal $again.made $script:u2.made
                $kept = Get-Content -LiteralPath $undFile -Raw -Encoding UTF8 | ConvertFrom-Json; Equal $kept.songs[0].length $again.songs[0].length; Equal $kept.songs[0].title 'Test Song'; Equal @($kept.songs[0].parts).Count 1 }
            Check 'the clip maker knows a Reactions clip by the understanding beside it, and which song it is about' { $len = [double]::Parse((& $probeT -v error -show_entries format=duration -of csv=p=0 $foundU[0].FullName | Select-Object -First 1), [Globalization.CultureInfo]::InvariantCulture); $script:rxU = Get-ReactionContext $foundU[0] $len; if (-not $script:rxU) { throw 'it was not taken for a Reactions clip' }; Equal $script:rxU.Song.title 'Test Song'; if ($script:rxU.Start -lt 88 -or $script:rxU.Start -gt 98) { throw "it is said to start at $($script:rxU.Start)" } }
            Check 'the lyric line is read off the clip''s own picture, only for as long as the song plays, and kept with the clip' {
                $script:lyU = Get-ClipLyrics $script:rxU $foundU[0]; $l = @($script:lyU.lines); Equal $l.Count 1; Equal $l[0].text 'then another line comes'; $stop = 100 - $script:rxU.Start
                if ($l[0].s -gt 0.6 -or [Math]::Abs($l[0].e - $stop) -gt 2.5) { throw "the line is said to show from $($l[0].s) to $($l[0].e); the song stops $stop seconds into the clip" }
                $e = @((Get-Content (Join-Path $foundU[0].DirectoryName 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; Equal @($e.lyrics.lines)[0].text 'then another line comes'; Equal $e.lyrics.how 'read' }
            Check 'nothing of the creator''s own was heard in it, so it gets no captions (the song is never captioned)' { $r = Get-ReactionCaptions $script:rxU $script:lyU 12; Equal @($r.Cues).Count 0 }
            Check 'the player bar is burned onto a frame of that clip, inside its box and nowhere else' {
                $bar = New-SongBar $script:rxU $script:lyU 1080 1920 @(@{ Out = 0.0; Src = 0.0; Len = $script:rxU.Length }); if (-not $bar) { throw 'no bar was made' }; if ($bar.Said -notmatch 'with a progress line on the song''s own clock; 1 lyric line') { throw $bar.Said }
                New-AssFile -OutPath (Join-Path $ur 'bar.ass') -Cues @() -W 1080 -H 1920 -RawStyles $bar.Styles -RawEvents $bar.Events
                foreach ($pair in @(@('plain.png', 'scale=1080:1920'), @('bar.png', "scale=1080:1920$(Get-SongBarBlend $bar),subtitles=f=bar.ass"))) { $r = Invoke-ClipFfmpeg (Get-FullFfmpeg) @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '1', '-i', $foundU[0].FullName, '-frames:v', '1', '-vf', $pair[1], $pair[0]) 'Normal' $ur; if ($r.ExitCode -ne 0) { throw "the frame could not be drawn: $(([string]$r.Error).Trim())" } }
                Add-Type -AssemblyName System.Drawing; $a = New-Object Drawing.Bitmap (Join-Path $ur 'plain.png'); $b = New-Object Drawing.Bitmap (Join-Path $ur 'bar.png')
                try { $in = 0; $inAll = 0; $out = 0; $x = $bar.Box
                    for ($py = 4; $py -lt 1920; $py += 8) { for ($px = 4; $px -lt 1080; $px += 8) { $ca = $a.GetPixel($px, $py); $cb = $b.GetPixel($px, $py); $d = [Math]::Abs([int]$ca.R - $cb.R) + [Math]::Abs([int]$ca.G - $cb.G) + [Math]::Abs([int]$ca.B - $cb.B)
                        $inside = ($px -ge $x.X - 4 -and $px -le $x.X + $x.W + 4 -and $py -ge $x.Y - 4 -and $py -le $x.Y + $x.H + 4); if ($inside) { $inAll++; if ($d -gt 24) { $in++ } } elseif ($d -gt 24) { $out++ } } }
                    if ($in -lt 0.03 * $inAll) { throw "only $in of $inAll places inside the bar's box changed: the bar is not on the frame" }; if ($out -gt 0) { throw "$out places outside the bar's box changed" }
                } finally { $a.Dispose(); $b.Dispose() } }
        }
        Check 'when the understanding is switched off the finder falls back to loudness, and the log says so plainly' {
            $o = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $urSetOff, '-NoFormat'); if ($o -notmatch 'Done: 1 highlights') { throw "it said: $o" }
            $notes = [IO.File]::ReadAllText((Join-Path (Split-Path $undFile -Parent) 'highlights.txt')); if ($notes -notmatch 'Picked by: loudness\s*\n') { throw 'the notes do not say loudness' }
            $e = @((Get-Content (Join-Path (Split-Path $undFile -Parent) 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; if ($e.PSObject.Properties['song']) { throw 'a song was recorded without the understanding' }
            $log = (Get-Content (Join-Path $root 'ClipHotkeys.log') -Tail 12) -join "`n"; if ($log -notmatch [regex]::Escape("$urName.mp4: NOT understood first. Moments are being found by loudness alone")) { throw 'the log does not say so' } }
        Check 'finding again kept the understanding, and set the earlier clip aside' { if (-not (Test-Path -LiteralPath $undFile)) { throw 'the understanding was moved or removed' }; Equal (@(Get-ChildItem -LiteralPath (Join-Path (Split-Path $undFile -Parent) 'Earlier') -Directory).Count) 1 }
        Check 'a gameplay recording is not put through the understanding at all' { if (Test-Path -LiteralPath (Join-Path (Get-RecordingClipsFolder $mkRec) 'understanding.json')) { throw 'the made-up gameplay recording was understood' } }
        # The request the judge would be sent on the API route, written to a file and not sent (a made-up key; nothing leaves the PC).
        Check 'on the API route too, the judge gets the reactions brief, the song and the marked lines' {
            $req = Join-Path $ur 'request.json'; $oldKey = $env:ANTHROPIC_API_KEY; $oldDry = $env:CLIP_CLAUDE_DRYRUN; $env:ANTHROPIC_API_KEY = 'made-up-key-for-the-test'; $env:CLIP_CLAUDE_DRYRUN = $req
            try { $r = Invoke-ClaudePicker $urRec $script:candU 150 (Join-Path $ur 'judge.log') $script:uU; if ($null -ne $r) { throw 'something came back from a request that was never sent' } } finally { $env:ANTHROPIC_API_KEY = $oldKey; $env:CLIP_CLAUDE_DRYRUN = $oldDry }
            $j = Get-Content $req -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.system -notmatch 'must show what is being reacted to' -or $j.system -match 'loudness is just music') { throw 'the brief sent is not the reactions brief' }
            $said = (@($j.messages[0].content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n")
            if ($said -notmatch 'What is being reacted to: the song "Test Song" by Some Artist\. It plays from') { throw 'the candidate does not say which song' }; if ($said -notmatch '\(song playing') { throw 'the lines heard under the song are not marked' }; if ($said -notmatch 'a song stops here and the reaction to it follows') { throw 'the candidate does not say why it was nominated' } }
        # Steps 9 and 11 through the real finder and clip maker. A made-up recording has no speech, so words are written
        # into what was understood of it (as if they had been heard after the song stops at about 1:40): a verdict, a line
        # that points back at earlier talk, a pause, and a last sentence. No AI, no captions, no headline, no song title
        # (so nothing is drawn onto the clip and no working file is needed). The finished clip is then measured.
        Write-Output 'Steps 9 and 11 through the real finder and clip maker (made-up words written into the understanding; allow half a minute):'
        . (Join-Path $root 'Reaction-Moments.ps1'); . (Join-Path $root 'Check-Clip.ps1')
        $script:saidM = ''; $script:eM = $null; $script:finM = $null; $script:endS = 100.0
        Check 'with words understood, the finder makes ONE moment from pieces of the recording, and says what it held back' {
            $raw = Get-Content -LiteralPath $undFile -Raw -Encoding UTF8 | ConvertFrom-Json; $script:endS = [double]@($raw.songs[0].parts)[0].end; $E = $script:endS
            $ws = @(); foreach ($g in @(@(0.4, 'Wow that was amazing honestly.'), @(2.3, 'I did not expect that at all like you said the drums were crazy um and the ending really got me.'), @(60.0, 'So what is next on the list.'))) { $at = $E + $g[0]; foreach ($x in ($g[1] -split ' ')) { $ws += [pscustomobject]@{ s = [Math]::Round($at, 2); e = [Math]::Round($at + 0.3, 2); w = $x; song = 0 }; $at += 0.35 } }
            $raw.songs[0].title = ''; $raw.songs[0].artist = ''; $raw.songs[0].onScreen.titleLine = ''
            $raw.transcript = Add-SongMarks ([pscustomobject]@{ how = 'measured'; ear = 'made up for the test'; track = 'mixed'; wordTimes = $true; words = $ws; phrases = @(); note = '' }) @($raw.songs)
            $raw.talk = @(Get-TalkSpans @($raw.songs) ([double]$raw.recording.seconds) $raw.transcript)
            $o = [ordered]@{}; foreach ($pr in $raw.PSObject.Properties) { $o[$pr.Name] = $pr.Value }; Write-UnderstandingFile $undFile $o
            $setM = $(if ([string]$raw.asked -match 'screen=True') { $urSet } else { $urSetBlind })
            $oldB = $env:CLIP_BRAND_FILE; $oldS = $env:CLIP_SOCIALS_FILE; $env:CLIP_BRAND_FILE = Join-Path $mk 'brand.json'; $env:CLIP_SOCIALS_FILE = Join-Path $mk 'socials.json'      # the creator's own look and handles are not read
            try { $script:saidM = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $setM) } finally { $env:CLIP_BRAND_FILE = $oldB; $env:CLIP_SOCIALS_FILE = $oldS }
            if ($script:saidM -notmatch 'Done: 1 highlights') { throw "it said: $script:saidM" }
            $dir = Split-Path $undFile -Parent; $script:eM = @((Get-Content (Join-Path $dir 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; if (-not $script:eM.moment) { throw 'the found clip has no moment' }
            $m = $script:eM.moment; Equal $m.decidedBy 'measured'; Equal $m.wordsKnown 'True'; if ([Math]::Abs($m.songSpan.end - $E) -gt 0.01) { throw "the song part ends at $($m.songSpan.end); the song stops at $E" }; if ($m.songSpan.seconds -lt 3 -or $m.songShare -lt 0.6 -or $m.songShare -gt 0.85) { throw "$($m.songSeconds) s of song in $($m.length) s: not about 75 percent" }
            Equal @($m.pieces).Count 2; if (@($m.cuts | Where-Object { $_.why -match 'never saw' -and $_.words -eq 'like you said the drums were crazy um' }).Count -ne 1) { throw 'the line that points back was not cut' }; Equal $m.after.endsOnSentence 'True'; Equal $m.headline ''; Equal $m.headlineBy 'not written' }
        Check 'the found clip runs from the first piece to the last, and clips.json says where it sits' { $m = $script:eM.moment; if ($script:eM.recStart -gt @($m.pieces)[0].start -or $script:eM.recStart + $script:eM.recLength -lt @($m.pieces)[-1].end) { throw "the found clip is $($script:eM.recStart) + $($script:eM.recLength); the pieces run $(@($m.pieces)[0].start) to $(@($m.pieces)[-1].end)" }; if ($script:eM.recStart + $script:eM.recLength - @($m.pieces)[-1].end -gt 1.5) { throw "the found clip is $($script:eM.recLength) s long: it runs well past the last piece" }; Equal $script:eM.needsHeadline 'True' }
        Check 'the list of moments is kept beside the clips, with what was held back and why, and that nobody listened' {
            $dir = Split-Path $undFile -Parent; $j = Get-Content (Join-Path $dir 'moments.json') -Raw -Encoding UTF8 | ConvertFrom-Json; Equal @($j.made).Count 1; Equal $j.made[0].clip $script:eM.clip; Equal $j.decidedBy 'the plain rules'; if ($j.about -notmatch 'Nobody has listened') { throw $j.about }
            $notes = [IO.File]::ReadAllText((Join-Path $dir 'highlights.txt')); foreach ($need in 'Pieces: ', 'Cut:    ', 'Ends:   on a sentence end', 'Held back \(not made into clips\)', 'Measured only: ') { if ($notes -notmatch $need) { throw "highlights.txt does not say: $need" } } }
        $madeM = @(Get-MadeClipFiles | Where-Object { $_.BaseName -like "$($script:eM.clip) *" }); if ($madeM.Count -eq 1) { $script:finM = $madeM[0].FullName }
        Check 'the finished clip is the pieces only: as long as they are together, with the cut-out stretch gone' {
            if (-not $script:finM) { throw "$($madeM.Count) finished clips were made" }; $len = Get-Length $script:finM; $m = $script:eM.moment; if ([Math]::Abs($len - $m.length) -gt 0.35) { throw "the finished clip is $len s; the pieces add up to $($m.length) s" }
            $e2 = @((Get-Content (Join-Path (Split-Path $undFile -Parent) 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; $mp = $e2.map_fill; Equal @($mp.cuts).Count 1
            if ([Math]::Abs(($mp.cuts[0].from + $e2.recStart) - @($m.cuts)[0].start) -gt 0.02 -or [Math]::Abs(($mp.cuts[0].to + $e2.recStart) - @($m.cuts)[0].end) -gt 0.02) { throw "the map says $($mp.cuts[0].from) to $($mp.cuts[0].to) of the found clip was cut" }; if ([Math]::Abs(($mp.s0 + $e2.recStart) - @($m.pieces)[0].start) -gt 0.02) { throw "it opens at $($mp.s0) of the found clip, not on the first piece" } }
        Check 'the picture and the sound of the cut clip are the same length, within a frame and a half (the made-up recording has ten frames a second)' { $s = @(Get-Streams $script:finM); $v = $s | Where-Object { $_.codec_type -eq 'video' }; $a = $s | Where-Object { $_.codec_type -eq 'audio' }; if ([Math]::Abs((Num $v.duration) - (Num $a.duration)) -gt 0.15) { throw "picture $($v.duration) s, sound $($a.duration) s" } }
        Check 'the song is in the finished clip: its opening seconds are the steady tones, and the talk-like sound follows' {
            $raw = Join-Path $ur 'm.raw'; Run-Ff @('-i', $script:finM, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw); $lv = [ClipStudio.SongFinder]::Levels($raw, 8000); $song = [int][Math]::Floor($script:eM.moment.songSpan.seconds)
            if (($lv[2][2] - $lv[0][2]) -ge 20) { throw 'the opening seconds do not sound like the song' }; $late = [Math]::Min($lv[0].Length - 3, $song + 5); if (($lv[2][$late] - $lv[0][$late]) -lt 20) { throw "second $late still sounds like the song" } }
        Check 'the finished clip was CHECKED before it was shown as made, and the result is with it' {
            $e2 = @((Get-Content (Join-Path (Split-Path $undFile -Parent) 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; $c = $e2.check_fill; if (-not $c) { throw 'no check was written' }; Equal @($c.checks).Count 14; Equal $c.listened 'False'
            foreach ($pair in @(@('song-heard', 'pass'), @('picture-sound', 'pass'), @('loudness', 'pass'), @('sentence-end', 'pass'))) { $one = @($c.checks | Where-Object { $_.id -eq $pair[0] })[0]; if ($one.result -ne $pair[1]) { throw "$($pair[0]): $($one.result): $($one.value) $($one.said)" } }
            $log = (Get-Content (Join-Path $root 'ClipHotkeys.log') -Tail 30) -join "`n"; if ($log -notmatch 'fill 9x16\.mp4: CHECK: ') { throw 'the log does not say what the check found' } }
        Check 'nobody is in the made-up picture, so the clip is marked "needs a look", with the frame that failed beside it' {
            $e2 = @((Get-Content (Join-Path (Split-Path $undFile -Parent) 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; $c = $e2.check_fill; $ff1 = @($c.checks | Where-Object { $_.id -eq 'first-frame' })[0]
            if ($ff1.result -eq 'pass') { throw 'a first frame with nobody on it passed' }; Equal $c.result 'needs a look'; Equal (Get-ClipCheckMark $e2 'fill').Mark 'Needs a look'
            if ($ff1.result -eq 'fail') { $jpg = Join-Path (Split-Path $script:finM -Parent) $ff1.frame; if (-not $ff1.frame -or -not (Test-Path -LiteralPath $jpg)) { throw 'the frame that failed was not saved beside the clip' } }
            Equal (@(Get-MadeClipFiles | Where-Object { $_.FullName -eq $script:finM }).Count) 1 }
    } finally { $env:CLIPSTUDIO_RECORDINGS = $oldRecsU; $script:SettingsFile = $realSet }
}

# The brand system and the cover designer (Cover-Design.ps1). Pure logic only: nothing here draws a picture or
# touches the creator's own brand.json (every check that saves does it in the temp folder).
function With-BrandFile([string]$json, [scriptblock]$do) {
    $bf = Join-Path $tmp ("brand-" + [Guid]::NewGuid().ToString('N') + '.json'); if ($json) { [IO.File]::WriteAllText($bf, $json) }
    $old = $script:BrandFile; $script:BrandFile = $bf; try { & $do } finally { $script:BrandFile = $old }
}
$stockTitles = 'the FINAL CHORUS got him', 'he was NOT ready for that verse', 'this beat switch is CRAZY', 'first time hearing the whole album', 'why did nobody tell me about her', 'that bridge changed EVERYTHING', 'verse of the YEAR', 'I had to pause it', 'the outro broke him'
$realTemplates = @($script:CoverTemplates.Keys | Where-Object { $_ -ne 'classic' })
Write-Output 'Brand: saving and older files:'
Check 'a brand from before templates keeps the look it had' { With-BrandFile '{"shape":"card","block":"#FF2D2D","text":"#FFFFFF","highlight":"#FFFFFF","highlightText":"#D40F0F","font":"Impact","round":26,"position":"upper"}' {
    $b = Get-Brand; Equal $b.template 'classic'; Equal $b.font 'Impact'; Equal $b.shape 'card'; Equal $b.block '#FF2D2D'; Equal $b.text '#FFFFFF'; Equal $b.highlightText '#D40F0F'; Equal $b.round 26
    Equal (Get-HookCoverMargin 1920 $b) 326; Equal (Get-BrandPair $b).key 'custom'; if ((Get-HookCoverCss $b 80) -notmatch "font-family:'Impact'" -or (Get-HookCoverCss $b 80) -notmatch 'font-weight:900') { throw 'the lettering changed' } } }
Check 'an older brand gets a palette from the colours it already used' { With-BrandFile '{"block":"#0B0B0D","text":"#FFFFFF","highlight":"#19E3FF"}' { $b = Get-Brand; Equal $b.ink '#0B0B0D'; Equal $b.paper '#FFFFFF'; Equal $b.accent '#19E3FF' } }
Check 'a brand with no file starts on a template, inside the profile crop' { With-BrandFile '' { $b = Get-Brand; if ($b.template -eq 'classic') { throw 'classic' }; Equal (Get-HookCoverMargin 1920 $b) 240; Equal $b.version 2 } }
Check 'a saved brand comes back as it was saved' { With-BrandFile '' {
    $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $b.name = 'North Room'; $b.handle = 'northroom'; $b.series = 'Reacts'; $b.seriesOn = $true; $b.numbering = 'auto'; $b.nextNumber = 7; Save-Brand $b
    Equal ([IO.File]::ReadAllBytes($script:BrandFile)[0]) 123; $r = Get-Brand
    foreach ($k in 'kit', 'template', 'pair', 'accent', 'ink', 'paper', 'name', 'handle', 'series', 'seriesOn', 'numbering', 'nextNumber', 'caps', 'round') { Equal $r[$k] $b[$k] }
    Equal $r.version 2; Equal $r.block $r.paper; Equal $r.highlight $r.accent } }
Check 'values that are not real choices fall back' { With-BrandFile '{"version":2,"template":"hologram","pair":"comic","treat":"blur","numbering":"maybe","nextNumber":"lots","accent":"red","name":"   A name   "}' {
    $b = Get-Brand; Equal $b.template 'marquee'; Equal $b.pair ''; Equal $b.treat 'auto'; Equal $b.numbering 'off'; Equal $b.nextNumber 1; Equal $b.accent '#FFE600'; Equal $b.name 'A name' } }
Check 'a kit sets the look and leaves the identity alone' { $b = Get-BrandDefaults; $b.name = 'Mine'; $b.handle = 'me'; $b.series = 'Late'; $b.seriesOn = $true; $b = Set-BrandKit $b 'broadsheet'
    Equal $b.template 'card'; Equal $b.accent '#C8201A'; Equal $b.kit 'broadsheet'; Equal $b.name 'Mine'; Equal $b.handle 'me'; Equal $b.series 'Late'; Equal $b.seriesOn 'True' }
Check 'changing one colour restyles a classic cover too' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.block = '#0B0B0D'; $b.text = '#FFFFFF'; $b = Set-BrandPaletteColour $b 'accent' '#ff5a1f'; Equal $b.highlight '#FF5A1F'; Equal $b.kit ''
    $b = Set-BrandPaletteColour $b 'ink' '#0A1A2F'; Equal $b.block '#0A1A2F'; Equal $b.text $b.paper; Equal (Set-BrandPaletteColour $b 'ink' 'navy').ink '#0A1A2F' }

Write-Output 'Brand: colour and type:'
Check 'contrast is measured the standard way' { Equal ([Math]::Round((Get-ColourContrast '#000000' '#FFFFFF'), 1)) 21; Equal (Get-ColourContrast '#3366CC' '#3366CC') 1; Equal (Get-ReadableOn '#FFD400' '#0B0B0F' '#FFFFFF') '#0B0B0F'; Equal (Get-ReadableOn '#1A0B2E' '#0B0B0F' '#FFFFFF') '#FFFFFF' }
Check 'every kit passes its own colour checks' { foreach ($k in $script:BrandKits.Keys) { $b = Set-BrandKit (Get-BrandDefaults) $k; $bad = @(Test-BrandPalette $b | Where-Object { -not $_.Ok }); if ($bad.Count) { throw "$k : $($bad[0].Bad)" } } }
Check 'every kit gives a page that passes the page check' { foreach ($k in $script:BrandKits.Keys) { $b = Set-BrandKit (Get-BrandDefaults) $k; $bad = @(Test-BrandCohesion $b $stockTitles @() | Where-Object { -not $_.Ok }); if ($bad.Count) { throw "$k : $($bad[0].Bad)" } } }
Check 'ink and paper that are too close are flagged' { $b = Get-BrandDefaults; $b.ink = '#555555'; $b.paper = '#999999'; if ((Test-BrandPalette $b)[0].Ok) { throw 'passed' } }
Check 'an accent that neither ink nor paper reads on is flagged' { $b = Get-BrandDefaults; $b.ink = '#222222'; $b.paper = '#DDDDDD'; $b.accent = '#777777'; if ((Test-BrandPalette $b)[1].Ok) { throw 'passed' } }
Check 'an accent too pale for the card is flagged, and its punch words are boxed' { $b = Set-BrandKit (Get-BrandDefaults) 'broadsheet'; $b.accent = '#E9DFC9'; if ((Test-BrandPalette $b)[2].Ok) { throw 'passed' }
    $css = (Get-CoverLayer 'a BIG word' $b 1080 1920).Css; if ($css -notmatch 'b\{[^}]*background:linear-gradient') { throw 'not boxed' }; $b.accent = '#C8201A'; if ((Get-CoverLayer 'a BIG word' $b 1080 1920).Css -notmatch 'b\{font-weight:inherit;color:#C8201A\}') { throw 'not coloured' } }
Check 'only type pairs this PC can draw are offered' { $n = @(Get-BrandPairNames); if ($n -notcontains 'swiss') { throw 'the pair that needs nothing is missing' }; foreach ($k in $n) { if (-not (Test-BrandFont $script:BrandTypePairs[$k].need)) { throw $k } }; if (Test-BrandFont 'No Such Typeface 123') { throw 'a made-up face was found' } }
Check 'a kit whose lettering is missing still gets a real pair' { $old = $script:InstalledFontNames; $script:InstalledFontNames = @('Arial'); try { $b = Set-BrandKit (Get-BrandDefaults) 'nightshift'; Equal $b.pair 'swiss'; Equal $b.template 'marquee' } finally { $script:InstalledFontNames = $old } }
Check 'a pair sets the lettering of the captions too' { $b = Set-BrandPair (Get-BrandDefaults) 'bold'; Equal $b.font 'Archivo Black'; Equal $b.caps 'False'; $b = Set-BrandPair $b 'swiss'; Equal $b.font 'Segoe UI Semibold'; Equal (Set-BrandPair $b 'nonsense').pair 'swiss' }
Check 'the monogram comes from the name, or the handle' { Equal (Get-BrandMonogram 'North Room' '') 'NR'; Equal (Get-BrandMonogram 'daylight' '') 'DA'; Equal (Get-BrandMonogram '' '@late_show') 'LS'; Equal (Get-BrandMonogram '' '') '' }

Write-Output 'Cover templates: layout:'
Check 'the safe box is the middle 3:4 of an upright clip' { $s = Get-CoverSafeBox 1080 1920; Equal $s.U 1; Equal $s.X 0; Equal $s.Y 240; Equal $s.CanvasW 1080; Equal $s.CanvasH 1920 }
Check 'the safe box follows the other clip shapes' { $s = Get-CoverSafeBox 1080 1080; Equal $s.U 0.75; Equal $s.CanvasW 1440; Equal $s.X 180; Equal $s.Y 0
    $s = Get-CoverSafeBox 1920 1080; Equal $s.CanvasW 2560; Equal $s.CanvasH 1440; Equal $s.X 740; $s = Get-CoverSafeBox 1080 1350; Equal $s.CanvasH 1440; Equal $s.X 36; Equal $s.Y 0 }
Check 'every template keeps the headline inside the profile crop, in every shape' { $b = Get-BrandDefaults
    foreach ($t in $realTemplates) { foreach ($sh in @(@(1080, 1920), @(1920, 1080), @(1080, 1080), @(1080, 1350), @(720, 1280))) { $r = Get-CoverTextRect $b $sh[0] $sh[1] $t; if (-not $r.Inside) { throw "$t at $($sh[0])x$($sh[1])" }; if ($r.X -lt 0 -or $r.Y -lt 0 -or $r.X + $r.W -gt $sh[0] -or $r.Y + $r.H -gt $sh[1]) { throw "$t leaves the picture at $($sh[0])x$($sh[1])" } } } }
Check 'every template keeps clear of the view count and the feed buttons' { foreach ($t in $realTemplates) { $x = $script:CoverTemplates[$t].box; if ($x.Y + $x.H -gt 1300) { throw "$t runs into the view count" }; if ($x.X + $x.W -gt 945) { throw "$t runs under the feed buttons" }; if ($x.X -lt 56) { throw "$t touches the left edge" } } }
Check 'the classic cover placed at Top is outside the crop, at Upper inside' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.position = 'top'; if ((Get-CoverTextRect $b 1080 1920).Inside) { throw 'top passed' }; $b.position = 'upper'; if (-not (Get-CoverTextRect $b 1080 1920).Inside) { throw 'upper failed' } }
Check 'lines are counted the way words wrap' { Equal (Get-CoverLineCount 'aaa bbb ccc' 7) 2; Equal (Get-CoverLineCount 'aaa bbb ccc' 3) 3; Equal (Get-CoverLineCount 'aaa bbb ccc' 40) 1; Equal (Get-CoverLineCount 'abcdefghijkl' 5) 3; Equal (Get-CoverLineCount '' 10) 0 }
Check 'a short headline gets the biggest letters and a longer one steps down' { $b = Get-BrandDefaults; foreach ($t in $realTemplates) { $s = Get-CoverFit 'I had to pause it' $b $t; $l = Get-CoverFit 'nobody told me the second verse was going to do this to me today' $b $t
    if (-not $s.Fits) { throw "$t does not fit a short headline" }; Equal $s.FontSize $s.MaxFs; if ($l.FontSize -ge $s.FontSize) { throw "$t did not step down" }; if ($l.Fits -and $l.Lines -gt $script:CoverTemplates[$t].lines) { throw "$t took too many lines" } } }
Check 'a headline too long for the cover is reported, never shrunk below reading size' { $b = Get-BrandDefaults; foreach ($t in $realTemplates) { $f = Get-CoverFit ('word ' * 60) $b $t; if ($f.Fits) { throw "$t says 300 letters fit" }; Equal $f.FontSize $script:CoverMinFs } }
Check 'a word is never broken to make a headline fit' { $b = Set-BrandKit (Get-BrandDefaults) 'afterglow'; $f = Get-CoverFit 'that bridge changed EVERYTHING' $b 'wash'; $p = Get-BrandPair $b; if (-not $f.Fits) { throw 'does not fit' }; if (10 * $p.wideCaps * $f.FontSize -gt $script:CoverTemplates.wash.box.W) { throw "EVERYTHING is wider than the line at $($f.FontSize)" }
    $m = Measure-CoverLines 'a supercalifragilistic word' 0.6 0.7 $false 8; Equal $m.Broken 'True'; Equal (Measure-CoverLines 'two words' 0.6 0.7 $false 8).Broken 'False'; Equal (Measure-CoverLines 'two words' 0.6 0.7 $false 8).Lines 1; Equal (Measure-CoverLines 'TWO WORDS' 0.6 0.7 $false 5).Lines 2 }
Check 'the size setting scales the letters' { $b = Get-BrandDefaults; $b.size = 'M'; $m = (Get-CoverFit 'short one' $b 'marquee').FontSize; $b.size = 'XL'; $x = (Get-CoverFit 'short one' $b 'marquee').FontSize; if ($x -le $m) { throw "M $m, XL $x" } }
Check 'narrow lettering fits more letters than wide lettering' { $b = Get-BrandDefaults; $b.caps = $false; $b.pair = 'signal'; $n = Get-CoverMaxLetters $b 'marquee'; $b.pair = 'bold'; $w = Get-CoverMaxLetters $b 'marquee'; if ($n -le $w) { throw "narrow $n, wide $w" } }
Check 'punch marks and emoji do not count as letters' { $sk = [char]::ConvertFromUtf32(0x1F480); Equal (Get-CoverPlainText "[Reacts] #4 the *final* chorus $sk") 'the final chorus' }

Write-Output 'Cover templates: series:'
Check 'a headline can carry its own series and number' { $s = Split-CoverTitle '[Late Night] #12 the *final* chorus'; Equal $s.Label 'Late Night'; Equal $s.Number 12; Equal $s.Text 'the *final* chorus'; $s = Split-CoverTitle 'plain #5 inside'; Equal $s.Label ''; if ($null -ne $s.Number) { throw 'a number in the middle was taken' }; Equal $s.Text 'plain #5 inside' }
Check 'the label is the series, else the handle when the brand signs its covers' { $b = Get-BrandDefaults; $b.handle = '@northroom'; Equal (Get-CoverTag 'x' $b $null).Label ''; $b.sign = $true; Equal (Get-CoverTag 'x' $b $null).Label '@northroom'
    $b.series = 'Reacts'; $b.seriesOn = $true; $t = Get-CoverTag 'x' $b 7; Equal $t.Label 'Reacts'; Equal $t.NumberText '07'; Equal (Get-CoverTag '[Other] #120 x' $b 7).Label 'Other'; Equal (Get-CoverTag '[Other] #120 x' $b 7).NumberText '120' }
Check 'numbers count up, and a headline keeps its number when its clip is made again' { With-BrandFile '' {
    $b = Get-BrandDefaults; $b.numbering = 'auto'; $b.nextNumber = 4; Save-Brand $b
    $b = Get-Brand; $n = Get-CoverNumber 'The first one' $b; Equal $n.Number 4; Equal $n.New 'True'; Register-CoverDrawn 'The first one' $b $n.Number
    $b = Get-Brand; Equal $b.nextNumber 5; Equal (Get-CoverNumber 'the FIRST one!' $b).Number 4; Equal (Get-CoverNumber 'the FIRST one!' $b).New 'False'
    $n = Get-CoverNumber 'A second one' $b; Equal $n.Number 5; Register-CoverDrawn 'A second one' $b $n.Number; Equal (Get-Brand).nextNumber 6; Equal (Get-CoverNumber '#40 its own' (Get-Brand)).Number 40; Equal @((Get-Brand).recent).Count 2 } }
Check 'with numbering off no number is given or kept' { With-BrandFile '' { $b = Get-BrandDefaults; Save-Brand $b; $b = Get-Brand; if ($null -ne (Get-CoverNumber 'x y' $b).Number) { throw 'a number was given' }; Register-CoverDrawn 'x y' $b $null; Equal (Get-Brand).numbers.Count 0; Equal (Get-Brand).nextNumber 1 } }
Check 'saving the brand from an open page does not lose numbers handed out meanwhile' { With-BrandFile '' {
    $b = Get-BrandDefaults; $b.numbering = 'auto'; Save-Brand $b; $page = Get-Brand      # the page opens
    Register-CoverDrawn 'made while the page was open' (Get-Brand) 1                       # a clip is made
    $page.accent = '#FF5A1F'; Save-Brand $page; $r = Get-Brand                             # the page saves its older copy
    Equal $r.accent '#FF5A1F'; Equal $r.nextNumber 2; Equal $r.numbers['made while the page was open'] 1; Equal @($r.recent).Count 1
    $page = Get-Brand; $page.nextNumber = 50; $page.nextNumberSet = $true; Save-Brand $page; Equal (Get-Brand).nextNumber 50; if ((Get-Content $script:BrandFile -Raw) -match 'nextNumberSet|ledgerMine') { throw 'a working flag was saved' } } }

Write-Output 'Cover templates: the page check:'
Check 'a page with covers in more than one look is flagged' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $mine = Get-BrandLookKey $b; $other = Get-BrandLookKey (Set-BrandKit (Get-BrandDefaults) 'gallery')
    $same = @(1..6 | ForEach-Object { @{ title = "t$_"; look = $mine } }); $mixed = $same + @(@{ title = 'a'; look = $other }, @{ title = 'b'; look = $other })
    if (-not (Test-BrandCohesion $b $stockTitles $same | Where-Object { $_.Key -eq 'mix' }).Ok) { throw 'one look was flagged' }
    $m = Test-BrandCohesion $b $stockTitles $mixed | Where-Object { $_.Key -eq 'mix' }; if ($m.Ok) { throw 'mixed looks passed' }; if ($m.Bad -notmatch '^2 of your last 8') { throw $m.Bad } }
Check 'only the last nine covers are judged, as a profile shows them' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $mine = Get-BrandLookKey $b; $rec = @(@{ title = 'old'; look = 'something else' }) + @(1..9 | ForEach-Object { @{ title = "t$_"; look = $mine } }); if (-not (Test-BrandCohesion $b $stockTitles $rec | Where-Object { $_.Key -eq 'mix' }).Ok) { throw 'a cover that scrolled off was counted' } }
Check 'a change of colour, lettering or template is a different look' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $k = Get-BrandLookKey $b; $b.accent = '#00AA00'; if ((Get-BrandLookKey $b) -eq $k) { throw 'colour' }; $b = Set-BrandKit $b 'courtside'; $b.template = 'spine'; if ((Get-BrandLookKey $b) -eq $k) { throw 'template' }; $b = Set-BrandKit $b 'courtside'; $b.name = 'Other'; $b.series = 'S'; Equal (Get-BrandLookKey $b) $k }
Check 'headlines too long for the cover are counted, with a length to aim for' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $t = @($stockTitles) + @(('far too long ' * 12), ('also far too long ' * 9))
    $c = Test-BrandCohesion $b $t @() | Where-Object { $_.Key -eq 'length' }; if ($c.Ok) { throw 'passed' }; if ($c.Bad -notmatch '^2 of 11 headlines are too long' -or $c.Bad -notmatch 'under about \d+ letters') { throw $c.Bad } }
Check 'a cover cropped off the page, a late cover and a nameless series are each flagged' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.position = 'top'; $b.firstFrame = $false; $b.seriesOn = $true; $b.series = ' '
    $c = Test-BrandCohesion $b $stockTitles @(); foreach ($k in 'safe', 'frame', 'series') { if (($c | Where-Object { $_.Key -eq $k }).Ok) { throw "$k passed" } } }
Check 'low contrast is flagged on the page check' { $b = Set-BrandKit (Get-BrandDefaults) 'gallery'; $b.paper = '#3A3A3A'; if ((Test-BrandCohesion $b $stockTitles @() | Where-Object { $_.Key -eq 'contrast' }).Ok) { throw 'passed' } }
Check 'lettering that is not on the PC is flagged' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.pair = ''; $b.font = 'No Such Typeface 123'; if (-not (Test-BrandCohesion $b $stockTitles @() | Where-Object { $_.Key -eq 'font' })) { throw 'not flagged' } }

Write-Output 'Cover templates: drawing:'
Check 'every template takes its colours and lettering from the brand' { foreach ($t in $realTemplates) { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $b.template = $t; $b.series = 'Reacts'; $b.seriesOn = $true
    $l = Get-CoverLayer 'the FINAL chorus' $b 1080 1920 'c0' 12; $all = $l.Html + $l.Css
    if ($all -notmatch '#FF5A1F') { throw "$t does not use the accent" }; if ($all -notmatch 'Archivo Black') { throw "$t does not use the headline face" }; if ($l.Html -notmatch 'Reacts' -or $l.Html -notmatch '>12<') { throw "$t has no series label or number" }; if ($l.Html -notmatch '<b>FINAL</b>') { throw "$t lost the punch word" }
    $b.accent = '#00C2A8'; $b.pair = 'swiss'; $l2 = Get-CoverLayer 'the FINAL chorus' $b 1080 1920 'c0' 12; if (($l2.Html + $l2.Css) -match '#FF5A1F|Archivo') { throw "$t kept the old brand" } } }
Check 'a cover layer is the size of the picture' { $l = Get-CoverLayer 'x' (Get-BrandDefaults) 1080 1920; Equal $l.CanvasW 1080; Equal $l.CanvasH 1920; $p = Get-CoverPageHtml 'x' (Get-BrandDefaults) 720 1280 $null; if ($p -notmatch 'width:720px;height:1280px' -or $p -notmatch 'scale\(0\.66667\)') { throw 'not scaled to the picture' } }
Check 'a series name cannot inject markup' { $b = Get-BrandDefaults; $b.series = '<img src=x>'; $b.seriesOn = $true; if ((Get-CoverLayer '[<i>] a <script> b' $b 1080 1920).Html -match '<img|<script|<i>') { throw 'markup got through' } }
Check 'the picture treatment can be overridden' { $b = Get-BrandDefaults; $b.template = 'marquee'; $b.treat = 'none'; if ((Get-CoverLayer 'x' $b 1080 1920).Html -match 'linear-gradient') { throw 'clean still shades' }; $b.treat = 'tint'; if ((Get-CoverLayer 'x' $b 1080 1920).Html -notmatch 'rgba\(255,230,0,') { throw 'tint is not the accent' } }
Check 'a template cover is the whole picture, so it is laid from the top' { $b = Get-BrandDefaults; $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 8 (Get-HookCoverMargin 1920 $b) -OnFirstFrame; if ($g -notmatch 'overlay=x=\(W-w\)/2:y=0:') { throw $g }
    $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 2 400 -OnFirstFrame; if ($g -notmatch ':y=0:') { throw $g }; $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 300 1920 0 3 8 326 -OnFirstFrame; if ($g -notmatch ':y=326:') { throw $g } }
Check 'the height of the clip is taken from the clip maker when it is a real shape' { $had = Get-Variable -Name H -Scope Script -ErrorAction SilentlyContinue; try { $script:H = 1350; Equal (Get-CoverPictureHeight 1080) 1350; $script:H = 77; Equal (Get-CoverPictureHeight 1080) 1920; $script:H = 'tall'; Equal (Get-CoverPictureHeight 720) 1280 } finally { if ($had) { $script:H = $had.Value } else { Remove-Variable -Name H -Scope Script -ErrorAction SilentlyContinue } } }
Check 'the Brand page draws its templates and kits from the same lists' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); foreach ($need in '\$script:BrandKits\.Keys', '\$script:CoverTemplates\.Keys', 'Get-BrandPairNames', 'Test-BrandCohesion', 'Test-BrandPalette') { if ($t -notmatch $need) { throw "the page no longer uses $need" } }; if ($t -match 'BrandFonts') { throw 'the stock Windows font list is back' } }
Check 'the Brand page types no colour of its own outside the brand swatches' { $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'Clip-Brand.ps1'))) { $n++; if ($line -match '^\s+(accent|ink|paper)\s+= ''#') { continue }; if ($line -match '#[0-9A-Fa-f]{6,8}\b' -and $line -notmatch 'ToolTip=|-match|-notmatch') { throw "line $n" } } }

Write-Output 'Cover templates: real footage, shapes and the page (second pass):'
Check 'the shade behind a headline is strong enough over a pure white picture' { foreach ($k in $script:BrandKits.Keys) { $kit = $script:BrandKits[$k]; $a = Get-CoverShadeAlpha $kit.ink $kit.paper $kit.accent
    if ($a -lt 0.72 -or $a -gt 0.92) { throw "$k shade $a" }; $mix = Get-ColourOver $kit.ink '#FFFFFF' $a; if ((Get-ColourContrast $mix $kit.paper) -lt 4.5) { throw "$k headline does not read over white" } }
    Equal (Get-ColourOver '#000000' '#FFFFFF' 0.5) '#808080'; if ((Get-CoverShadeAlpha '#555555' '#FFFFFF' '#FFD400') -le (Get-CoverShadeAlpha '#0B0B0F' '#FFFFFF' '#FFD400')) { throw 'a paler ink did not get a stronger shade' } }
Check 'the shade starts where the headline starts: higher for a long headline, and at full strength under every line' { $b = Set-BrandKit (Get-BrandDefaults) 'nightshift'
    $first = { param($t) $l = Get-CoverLayer $t $b 1080 1920; if ($l.Html -notmatch 'linear-gradient\(to bottom,rgba\(\d+,\d+,\d+,0\) (\d+)px') { throw 'no shade' }; [int]$Matches[1] }
    $s = & $first 'I had to pause it'; $l = & $first 'nobody told me the second verse was going to do THIS to me'; if ($l -ge $s) { throw "long $l, short $s" }
    $sa = (Get-CoverShadeAlpha $b.ink $b.paper $b.accent).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture); if ((Get-CoverLayer 'I had to pause it' $b 1080 1920).Html -notmatch [regex]::Escape(",$sa) ")) { throw 'the full shade is not reached' } }
Check 'the tint leaves the face lighter than the words' { $b = Set-BrandKit (Get-BrandDefaults) 'afterglow'; $h = (Get-CoverLayer 'the FINAL chorus' $b 1080 1920).Html
    if ($h -notmatch 'rgba\(232,51,109,0\.2\) 0,') { throw 'the top of the picture is not a light veil' }; if ($h -notmatch 'rgba\(232,51,109,0\.86\)') { throw 'the words are not on the full colour' } }
Check 'a kit can carry its own letter size' { Equal (Set-BrandKit (Get-BrandDefaults) 'courtside').size 'XL'; Equal (Set-BrandKit (Get-BrandDefaults) 'nightshift').size 'L'
    $c = Set-BrandKit (Get-BrandDefaults) 'courtside'; $x = (Get-CoverFit 'I had to pause it' $c 'masthead').FontSize; $c.size = 'L'; if ($x -le (Get-CoverFit 'I had to pause it' $c 'masthead').FontSize) { throw 'XL is not bigger' } }
Check 'a series label is big enough to read on a tile, and a long name steps down instead of running off' { foreach ($t in $realTemplates) { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $b.template = $t; $b.seriesOn = $true
    $size = { param($name) $b.series = $name; $h = (Get-CoverLayer 'x' $b 1080 1920 'c0' 7).Html; $i = $h.IndexOf(">$name"); if ($i -lt 0) { throw "$t has no label" }; $pre = $h.Substring(0, $i); $m = [regex]::Matches($pre, 'font-size:(\d+)px'); [int]$m[$m.Count - 1].Groups[1].Value }
    $short = & $size 'Reacts'; $long = & $size 'Late Night Listening Club'; if ($short -lt 44) { throw "$t label is $short" }; if ($long -ge $short) { throw "$t long name stayed at $long" }; if ($long -lt 26) { throw "$t long name is $long" } } }
Check 'in the whole picture the masthead strip is closed in above, so it does not hang in mid air' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'
    if ((Get-CoverLayer 'x' $b 1080 1920).Html -notmatch 'top:-240px;width:1080px;height:241px') { throw 'no header above the strip' }; if ((Get-CoverLayer 'x' $b 1920 1080).Html -match 'top:-0px') { throw 'a header where there is nothing above' } }
Check 'in a wide or square picture a cover set from the left starts at the left edge; a centred one stays centred' { $b = Set-BrandKit (Get-BrandDefaults) 'fieldnotes'
    if ((Get-CoverLayer 'x' $b 1920 1080).Html -notmatch 'left:0px;top:0px;width:1080px;height:1440px') { throw 'the spine is not at the left edge' }
    $g = Set-BrandKit (Get-BrandDefaults) 'gallery'; if ((Get-CoverLayer 'x' $g 1920 1080).Html -notmatch 'left:740px;top:0px;width:1080px;height:1440px') { throw 'the keyline moved' }
    if ((Get-CoverLayer 'x' $b 1080 1920).Html -notmatch 'left:0px;top:240px;width:1080px;height:1440px') { throw 'upright changed' }
    $m = Set-BrandKit (Get-BrandDefaults) 'courtside'; $m.seriesOn = $true; $m.series = 'R'; if ((Get-CoverLayer 'x' $m 1920 1080 'c0' 5).Html -notmatch 'right:-1408px') { throw 'the number is not at the right edge of the picture' } }
Check 'a cover that fills the picture fades in where it is; a small one still drops in' { $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 8 240
    if ($g -match '26\*max') { throw $g }; if ($g -notmatch 'fade=t=in') { throw 'no fade' }; $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 300 1920 0 3 8 326; if ($g -notmatch '26\*max') { throw 'the small cover lost its drop' } }
Check 'a cover that drops in leaves the profile grid bare in the preview' { function Get-EdgePath { return $null }
    $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $s = @(1..9 | ForEach-Object { @{ Title = "headline $_"; Frame = $null } }); $png = Join-Path $tmp 'pv-drop.png'
    $r = New-BrandPreview $b $png $s '' -NoWait; $on = [IO.File]::ReadAllText($r.Html); $b.firstFrame = $false; $r = New-BrandPreview $b $png $s '' -NoWait; $off = [IO.File]::ReadAllText($r.Html)
    if (([regex]::Matches($on, 'class="cv g\d')).Count -ne 9) { throw 'the grid has no covers' }; if ($off -match 'class="cv g\d') { throw 'the grid still shows covers' }; if ($off -notmatch 'class="cv ph') { throw 'the feed lost its cover' } }
Check 'one headline too long is said in the singular' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $c = Test-BrandCohesion $b (@($stockTitles) + @('far too long ' * 12)) @() | Where-Object { $_.Key -eq 'length' }
    if ($c.Bad -notmatch '^1 of 10 headlines is too long for this cover\. Keep it under') { throw $c.Bad } }
Check 'without its own face a kit keeps its character: tall capitals stay tall, the rest get Inter' { $old = $script:InstalledFontNames; $script:InstalledFontNames = @('Arial', 'Bahnschrift'); try {
    $b = Set-BrandKit (Get-BrandDefaults) 'nightshift'; Equal $b.pair 'signal'; Equal $b.caps 'True'; Equal (Set-BrandKit (Get-BrandDefaults) 'courtside').pair 'swiss'; Equal (Set-BrandKit (Get-BrandDefaults) 'fieldnotes').pair 'signal'
    foreach ($k in $script:BrandKits.Keys) { $b = Set-BrandKit (Get-BrandDefaults) $k; if (Test-BrandCohesion $b $stockTitles @() | Where-Object { -not $_.Ok }) { throw "$k fails the page check on a PC with no extra faces" } } } finally { $script:InstalledFontNames = $old } }
Check 'a test can name the faces a PC has' { $old = $script:InstalledFontNames; $had = $env:CLIP_BRAND_FONTS; try { $script:InstalledFontNames = $null; $env:CLIP_BRAND_FONTS = 'Arial, Bahnschrift'; if (Test-BrandFont 'Anton') { throw 'Anton counted' }; if (-not (Test-BrandFont 'Bahnschrift')) { throw 'Bahnschrift missing' }; if (-not (Test-BrandFont '')) { throw 'nothing needed failed' } } finally { $env:CLIP_BRAND_FONTS = $had; $script:InstalledFontNames = $old } }
Check 'the Brand page answers to a choice being made, however it is made (mouse, keyboard, screen reader)' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1'))
    foreach ($bad in '"(Kit|Tpl|Pair|TabBtn)_[^\r\n]{0,24}\.Add_Click', '\$r\.Add_Click', "'(SeriesOn|MarkOn|SignOn)'\)\.Add_Click", 'Add_MouseLeftButtonUp') { if ($t -match $bad) { throw "still wired to a click only: $bad" } }
    foreach ($need in '\$sw\.Add_Checked', "'SeriesOn'\)\.Add_Unchecked", 'New-Object Windows\.Controls\.RadioButton') { if ($t -notmatch $need) { throw "missing $need" } } }
Check 'every picture choice on the Brand page has a name a screen reader can say' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); foreach ($n in 'Kit_', 'Tpl_', 'Pair_') { if ($t -notmatch "x:Name=```"$n[^\r\n]*?AutomationProperties\.Name") { throw "$n choices have no name" } }
    if ($t -notmatch 'x:Name="SeriesOn"[^\r\n]*AutomationProperties\.Name') { throw 'the series switch has no name' }; if ($t -notmatch 'AutomationProperties\]::SetName\(\$sw') { throw 'the swatches have no name' } }
Check 'the page check keeps its place on the page and puts what needs fixing first' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); if ($t -notmatch '<Border Style="\{StaticResource Group\}"[^\r\n]*Height="\d+"><ScrollViewer[^\r\n]*x:Name="Checks"') { throw 'the list can push the page taller' }; if ($t -notmatch 'x:Name="CheckCount"') { throw 'no count' }; if ($t -notmatch '\$fix \+ @\(\$all') { throw 'failures are not first' } }
Check 'the theme has the colour dot the Brand page picks colours with' { $x = [IO.File]::ReadAllText((Join-Path $root 'Theme.ps1')); if ($x -notmatch '<Style x:Key="Dot" TargetType="RadioButton">') { throw 'no Dot style' } }
Check 'type pairs this PC cannot draw are named on the Brand page with the typeface they need' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); if ($t -notmatch '\$pairMissing' -or $t -notmatch 'Not on this PC: ' -or $t -notmatch '\$pairCards\$pairNote') { throw 'missing pairs are left out without a word' } }

# Step 10 and what was left after the two branches met: the caption size kept with the brand, no cover without a
# headline, the headline's own band, the player bar in the brand's look with the song's real cover, and the picture of
# a Reactions clip (Reaction-Picture.ps1). Pure logic only: nothing here draws a picture or reads the creator's files.
. (Join-Path $root 'Reaction-Picture.ps1')
Write-Output 'Caption size, kept with the brand:'
Check 'a new brand has the caption size, Medium' { Equal (Get-BrandDefaults).captionSize 'M' }
Check 'the saved brand keeps the caption size, and the words Small, Medium, Large are read too' { With-BrandFile '{"version":2,"captionSize":"Large"}' { Equal (Get-Brand).captionSize 'L'; $b = Get-Brand; $b.captionSize = 'S'; Save-Brand $b; Equal (Get-Brand).captionSize 'S'; Equal (Get-CaptionSizeName) 'S'; Equal (Get-CaptionLetterHeight 1920) 64 }; With-BrandFile '{"version":2,"captionSize":"enormous"}' { Equal (Get-Brand).captionSize 'M' } }
Check 'a brand saved before the size was kept there takes the size settings.json asks for' { $sf = Join-Path $tmp 'cap-set.json'; [IO.File]::WriteAllText($sf, '{"captionSize":"L"}'); $old = $script:SettingsFile; $script:SettingsFile = $sf
    try { With-BrandFile '{"version":2,"accent":"#FFD400"}' { Equal (Get-Brand).captionSize 'L' }; With-BrandFile '{"version":2,"captionSize":"S"}' { Equal (Get-Brand).captionSize 'S' } } finally { $script:SettingsFile = $old } }
Check 'the Brand page has the caption size as a choice of its own, drawn the way its other choices are' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); if ($t -notmatch "Get-SegRow 'Captions' 'captionSize' @\('S=Small', 'M=Medium', 'L=Large'\)") { throw 'no control' }; if ($t -notmatch "\`$segGroups = [^\r\n]*'captionSize'") { throw 'the choice is not wired' }; if ($t -notmatch "foreach \(\`$g in [^\r\n]*'captionSize'[^\r\n]*Set-Value") { throw 'the saved size is not shown' } }
Write-Output 'No headline, no cover:'
Check 'a text with no headline in it is not a headline' { foreach ($x in '', '   ', '[Reacts]', '[Reacts] #12', '#4', '***') { if (Test-CoverHasHeadline $x) { throw "'$x' counted" } }; foreach ($x in 'the FINAL chorus', '[Reacts] #12 he was not ready', '7') { if (-not (Test-CoverHasHeadline $x)) { throw "'$x' did not count" } } }
Check 'no cover is drawn for it: no empty card, no series strip over nothing' { $b = Get-BrandDefaults; $b.seriesOn = $true; $b.series = 'Reacts'; foreach ($tp in $realTemplates + 'classic') { $b.template = $tp; foreach ($x in '', '[Reacts] #12') { if ($null -ne (New-HookCover $x 1080 $tmp $b 1920 -NoRecord)) { throw "$tp drew a cover for '$x'" } } } }
Check 'the clip maker draws a cover only when a headline was chosen' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch '\$cover = \$null; if \(\$hookText -and -not \$PreviewDir\)') { throw 'the cover no longer waits for a headline' } }
Write-Output 'The headline in a band of its own:'
$slotT = @{ Top = 590; Bottom = 850 }
Check 'every template sets the headline inside the band it is given, in letters that can still be read' { $b = Get-BrandDefaults; $b.seriesOn = $true; $b.series = 'Reacts'; $b.numbering = 'auto'
    foreach ($tp in $realTemplates) { $b.template = $tp; foreach ($ttl in $stockTitles) { $L = Get-CoverLayer $ttl $b 1080 1920 'c0' 4 $slotT; $p = Get-BrandPair $b
        if (-not $L.Fit.Fits) { throw "$tp : '$ttl' does not fit the band" }; if ($L.Fit.FontSize -lt $script:CoverMinFs) { throw "$tp : letters of $($L.Fit.FontSize)" }
        if ($L.Fit.Lines * $L.Fit.FontSize * [double]$p.lh -gt 260) { throw "$tp : '$ttl' is $($L.Fit.Lines) lines of $($L.Fit.FontSize), taller than the band" } } } }
Check 'in a band the shade ends with the band, the strip sits on the headline and the frame goes round the band' { $b = Get-BrandDefaults; $b.seriesOn = $true; $b.series = 'Reacts'
    $b.template = 'marquee'; $h = (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' 4 $slotT).Html; if ($h -match 'linear-gradient\([^)]*\) 100%\)') { throw 'the shade still runs to the bottom of the picture' }
    $b.template = 'masthead'; $h = (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' 4 $slotT).Html; if ($h -match 'position:absolute;left:-0px;top:0;width:1080px;height:136px') { throw 'the strip is still across the top, where a face is' }; if ($h -notmatch 'position:relative;margin-left:-72px;width:1080px;height:88px') { throw 'no strip on the headline' }
    $b.template = 'keyline'; $h = (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' 4 $slotT).Html; if ($h -match 'top:42px;width:996px;height:1356px') { throw 'the frame is still round the whole picture' } }
Check 'without a band a cover is laid out exactly as before' { $b = Get-BrandDefaults; foreach ($tp in $realTemplates) { $b.template = $tp; Equal (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' $null).Html (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' $null $null).Html; Equal (Get-CoverFit 'the FINAL CHORUS got him' $b $tp).FontSize (Get-CoverFit 'the FINAL CHORUS got him' $b $tp $null).FontSize } }
Check 'a trimmed cover taller than its band is made smaller; one that fits, and a whole-picture layer, are left alone' { $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 400 1920 0 3 2 1070 -OnFirstFrame -MaxH 250; if ($g -notmatch 'scale=-2:250') { throw $g }; if ($g -notmatch ':y=600:') { throw "it does not stand on the band's foot: $g" }
    foreach ($g2 in (Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 200 1920 0 3 2 1070 -MaxH 250), (Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 2 1070 -MaxH 250)) { if ($g2 -match 'scale=-2') { throw $g2 } } }
Write-Output 'The player bar belongs to the brand:'
$brandBar = @{ accent = '#FF5A1F'; ink = '#0A1A2F'; paper = '#FFFFFF'; highlight = '#FF5A1F'; font = 'Archivo Black'; pair = 'bold'; caps = $false }
Check 'its glass is the ink, its lettering the paper in the brand''s own face, its tile edge the accent' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $brandBar; $st = $b.Styles -join "`n"; $t = $b.Events -join "`n"
    if ($st -notmatch 'Style: BarTitle,Archivo Black,\d+,&H00FFFFFF,') { throw 'the title is not in the brand''s face and paper' }; if ($t -notmatch 'Dialogue: 3,[^\r\n]*\\1c&H2F1A0A&') { throw 'the pane is not the ink' }; if ($t -notmatch 'Dialogue: 4,[^\r\n]*\\1c&H1F5AFF&') { throw 'the tile is not the accent' }
    Equal $b.Look.Ink '#0A1A2F'; Equal (Get-SongBarLook $null).Head 'Segoe UI Semibold' }
Check 'a brand whose ink and paper cannot be read on each other still gets a bar that reads' { $l = Get-SongBarLook @{ accent = '#FF5A1F'; ink = '#777777'; paper = '#888888'; font = 'Anton'; pair = 'poster'; caps = $true }; if ((Get-ColourContrast $l.Ink $l.Paper) -lt 4.5) { throw "$($l.Ink) on $($l.Paper)" }; Equal $l.Caps 'True' }
Check 'with the song''s real cover the note is not drawn and the picture is laid on the tile; without one the note stays' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null $null @() 'work/art.png'; $t = $b.Events -join "`n"
    if ($t -match 'm 14 40 b') { throw 'the note is drawn under the cover' }; Equal (Get-SongBarArt $b) "[sba0];movie=work/art.png[sba1];[sba0][sba1]overlay=$($b.TileX):$($b.TileY)"; Equal $b.TileSize 86; if ($b.Said -notmatch 'real cover') { throw $b.Said }
    if (($script:barT.Events -join "`n") -notmatch 'm 14 40 b') { throw 'no note without a cover' }; Equal (Get-SongBarArt $script:barT) ''; if ($script:barT.Said -notmatch 'drawn note') { throw $script:barT.Said } }
Check 'a layout can put the bar where it wants, with the lyric rows opening upward' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true }
    Equal $b.PaneC.Y 864; Equal $b.PaneC.H 160; Equal $b.PaneT.Y 756; Equal $b.PaneT.H 268; Equal $b.Box.Y 756
    if (($b.Events -join "`n") -notmatch 'BarLyric,,0,0,0,,\{\\an7\\pos\(84,770\)') { throw 'the lyric line is not above the title row' }; if (($b.Events -join "`n") -notmatch 'BarTitle,,0,0,0,,\{\\an7\\pos\(194,880\)') { throw 'the title row moved' }
    if ((Get-SongBarBlend $b) -notmatch 'crop=842:142:69:873' -or (Get-SongBarBlend $b) -notmatch 'crop=842:250:69:765') { throw (Get-SongBarBlend $b) } }
Check 'the lyric line gives way while a spoken caption (or the headline) is up' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true } @(, @(0.0, 30.0)); Equal $b.LyricEvents 0; Equal $b.TallSpans.Count 0
    $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true } @(, @(3.0, 4.0)); Equal $b.LyricEvents 2; if (($b.Events -join "`n") -notmatch 'Dialogue: 5,0:00:02.00,0:00:02.90,BarLyric' -or ($b.Events -join "`n") -notmatch 'Dialogue: 5,0:00:04.10,0:00:06.00,BarLyric') { throw 'the line is not parted round the caption' } }
Write-Output 'The picture of a Reactions clip (the faces fill the frame):'
$uPic = [pscustomobject]@{ people = [pscustomobject]@{ count = 2; seats = @([pscustomobject]@{ x = 0.0796; y = 0.3323; w = 0.0685; h = 0.3056; seenIn = 1 }, [pscustomobject]@{ x = 0.3716; y = 0.3422; w = 0.0703; h = 0.312; seenIn = 0.97 }, [pscustomobject]@{ x = 0.2; y = 0.3; w = 0.07; h = 0.3; seenIn = 0.1 }) } }
$seatsT = @(Get-SeatBoxes $uPic 3840 1080); $regT = [pscustomobject]@{ X = 0; Y = 0; W = 1920; H = 1080 }
Check 'the seats come from the understanding, left to right, without somebody who only passed through' { Equal $seatsT.Count 2; if ($seatsT[0].X -gt $seatsT[1].X) { throw 'not left to right' }; Equal ([int]$seatsT[0].W) 263; Equal ([int]$seatsT[1].Cy) 538; Equal @(Get-SeatBoxes ([pscustomobject]@{ songs = @() }) 3840 1080).Count 0 }
Check 'a straight edge that stays put ends the camera picture, on whichever side it is' { $r = Get-CameraRegion 3840 1080 $seatsT @(1920) @(); Equal "$($r.X) $($r.Y) $($r.W) $($r.H) $($r.How)" '0 0 1920 1080 measured'
    $right = @($seatsT | ForEach-Object { [pscustomobject]@{ X = $_.X + 1920; Y = $_.Y; W = $_.W; H = $_.H; Cx = $_.Cx + 1920; Cy = $_.Cy } }); $r = Get-CameraRegion 3840 1080 $right @(1919) @(); Equal "$($r.X) $($r.W)" '1920 1920'
    $box = @([pscustomobject]@{ X = 300.0; Y = 120.0; W = 100.0; H = 130.0; Cx = 350.0; Cy = 185.0 }); $r = Get-CameraRegion 1920 1080 $box @(39, 520) @(59, 340); Equal "$($r.X) $($r.Y) $($r.W) $($r.H)" '40 60 480 280' }
Check 'with no edge found the camera stops short of the player on screen, and that side is called a guess; with nothing known it is the whole picture' { $r = Get-CameraRegion 3840 1080 $seatsT @() @() @([pscustomobject]@{ X = 2187.0; Y = 826.0; W = 356.0; H = 129.0 }); Equal "$($r.X) $($r.W) $($r.How)" '0 2187 guessed'
    $r = Get-CameraRegion 3840 1080 $seatsT; Equal "$($r.X) $($r.Y) $($r.W) $($r.H) $($r.How)" '0 0 3840 1080 measured'; if ($null -ne (Get-CameraRegion 3840 1080 @())) { throw 'a region with nobody in it' } }
Check 'an edge has to show on most rows of every picture; neighbours count once' { $s = New-Object double[] 40; $s[10] = 0.7; $s[11] = 0.9; $s[12] = 0.65; $s[30] = 0.55; $s[20] = 0.95; Equal ((ConvertTo-SeamList $s) -join ',') '12,21'
    $raw = New-Object byte[] (40 * 8 * 2); for ($f = 0; $f -lt 2; $f++) { for ($y = 0; $y -lt 8; $y++) { for ($x = 0; $x -lt 40; $x++) { $raw[$f * 320 + $y * 40 + $x] = $(if ($x -le 19) { 200 } else { 40 }) } } }; for ($x = 0; $x -lt 40; $x++) { $raw[320 + 40 + $x] = 90 }
    $c = [ClipStudio.PictureMath]::ColumnSeams($raw, 40, 8, 2); Equal $c[19] 0.875; Equal $c[18] 0; Equal ((ConvertTo-SeamList $c) -join ',') '20' }
$layT = Get-FaceLayout 1080 1920 3840 1080 $seatsT $regT
Check 'two people: two close-ups stacked, each cut from the recording around where that person sits' { Equal $layT.Ok 'True'; Equal $layT.People 2; Equal $layT.Panels.Count 2
    foreach ($p in $layT.Panels) { foreach ($c in $p.Wide, $p.Tight) { if ($c.X -lt -0.01 -or $c.Y -lt -0.01 -or $c.X + $c.W -gt 1920.01 -or $c.Y + $c.H -gt 1080.01) { throw "a close-up reaches outside the camera picture: $($c.X),$($c.Y) $($c.W)x$($c.H)" } }
        if ($p.Tight.X -lt $p.Wide.X - 0.01 -or $p.Tight.Y -lt $p.Wide.Y - 0.01 -or $p.Tight.X + $p.Tight.W -gt $p.Wide.X + $p.Wide.W + 0.01 -or $p.Tight.Y + $p.Tight.H -gt $p.Wide.Y + $p.Wide.H + 0.01) { throw 'the tight crop is not inside the wide one' }
        if ($p.Seat.Cx -lt $p.Tight.X -or $p.Seat.Cx -gt $p.Tight.X + $p.Tight.W -or $p.Seat.Cy -lt $p.Tight.Y -or $p.Seat.Cy -gt $p.Tight.Y + $p.Tight.H) { throw 'the face is not in its own close-up' } }
    Equal $layT.Panels[0].OutY 0; if ($layT.Panels[1].OutY + $layT.Panels[1].OutH -ne 1920) { throw 'the lower close-up does not reach the bottom' }; if ($layT.Panels[0].OutH -le $layT.Panels[1].OutY) { throw 'the two do not overlap for the soft seam' } }
Check 'no close-up is blown up past 1.25 times, however small the face' { foreach ($p in $layT.Panels) { if ($p.SMax -gt 1.2501 -or $p.SBase -gt $p.SMax) { throw "scale $($p.SBase) to $($p.SMax)" }; if ([Math]::Abs($p.Wide.W * $p.SBase - 1080) -gt 0.5 -or [Math]::Abs($p.Tight.W * $p.SMax - 1080) -gt 0.5) { throw 'the crop does not match its scale' } }
    $small = @($seatsT | ForEach-Object { [pscustomobject]@{ X = $_.Cx - 40; Y = $_.Cy - 50; W = 80.0; H = 100.0; Cx = $_.Cx; Cy = $_.Cy } }); foreach ($p in (Get-FaceLayout 1080 1920 3840 1080 $small $regT).Panels) { Equal ([Math]::Round($p.SMax, 3)) 1.25 }
    $big = @($seatsT | ForEach-Object { [pscustomobject]@{ X = $_.Cx - 250; Y = $_.Cy - 300; W = 500.0; H = 600.0; Cx = $_.Cx; Cy = $_.Cy } }); foreach ($p in (Get-FaceLayout 1080 1920 3840 1080 $big $regT).Panels) { if ($p.SMax -gt 1.0) { throw 'a face already big was blown up' } } }
Check 'the faces keep clear of the words, the bar and the app''s own buttons' { $t = $layT.Panels[0].Face; $b = $layT.Panels[1].Face
    if ($t.Y + $t.H -gt 549) { throw "the upper chin is at $($t.Y + $t.H)" }; if ($b.Y -lt 1024) { throw "the lower face starts at $($b.Y), under the bar" }; if ($b.Y + $b.H -gt 1520) { throw "the lower chin is at $($b.Y + $b.H), where the app writes its caption" }
    $bar = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = $layT.BarY; LyricsAbove = $layT.LyricsAbove }
    foreach ($pn in $bar.PaneC, $bar.PaneT) { if ($pn.Y -lt 250 -or $pn.Y + $pn.H -gt 1520) { throw "the bar is at $($pn.Y)" }; if ($pn.Y -lt $t.Y + $t.H -or $pn.Y + $pn.H -gt $b.Y) { throw "the bar at $($pn.Y) to $($pn.Y + $pn.H) is on a face" } }
    if ($bar.Box.X -lt 40 -or $bar.Box.X + $bar.Box.W -gt 940) { throw 'the bar is under the right-hand buttons' }
    if ($layT.Slot.Top -lt $t.Y + $t.H -or $layT.Slot.Bottom -gt $b.Y -or $layT.Slot.Top -lt 250 -or $layT.Slot.Bottom - $layT.Slot.Top -lt 220) { throw "the headline's band is $($layT.Slot.Top) to $($layT.Slot.Bottom): it must lie between the upper chin ($($t.Y + $t.H)) and the lower face ($($b.Y))" }; Equal $layT.WordsBottom ($layT.BarY - 14) }
$oneT = Get-FaceLayout 1080 1920 3840 1080 @($seatsT[1]) $regT
Check 'one person: one close-up with room for a slow push, a face clear of the top, the bar where it always was' { Equal $oneT.Ok 'True'; Equal $oneT.People 1; Equal $oneT.Panels.Count 1; $p = $oneT.Panels[0]; if ($p.SMax -gt 1.2501) { throw $p.SMax }; if ($p.Zoom -lt 1.03 -or $p.Zoom -gt 1.07) { throw "push of $($p.Zoom)" }
    if ($p.Face.Y -lt 250) { throw "the face starts at $($p.Face.Y)" }; if ($p.OutH -lt 960 -or $p.OutH -gt 1920) { throw "the close-up is $($p.OutH) tall" }; Equal $oneT.Fill ($p.OutH -lt 1920); Equal $oneT.LyricsAbove 'False'
    if ($oneT.Slot.Top -lt $p.Face.Y + $p.Face.H -or $oneT.Slot.Bottom -gt (Get-SongBarBox 1080 1920 $true).Y) { throw "the headline's band is $($oneT.Slot.Top) to $($oneT.Slot.Bottom)" } }
$seatSolo = [pscustomobject]@{ X = 1777.0; Y = 837.0; W = 570.0; H = 758.0; Cx = 2062.0; Cy = 1216.0 }; $regSolo = [pscustomobject]@{ X = 1089; Y = 0; W = 2751; H = 2160 }
$oneFull = Get-FaceLayout 1080 1920 3840 2160 @($seatSolo) $regSolo
Check 'one person on a 3840x2160 recording: the close-up fills the WHOLE frame, edge to edge, with no soft copy of itself behind it' { Equal $oneFull.Ok 'True'; Equal $oneFull.People 1; Equal $oneFull.Fill 'False'; Equal $oneFull.OwnBand 'True'; $p = $oneFull.Panels[0]; Equal $p.OutH 1920; Equal $p.OutW 1080
    foreach ($c in $p.Wide, $p.Tight) { if ($c.X -lt 1088.99 -or $c.Y -lt -0.01 -or $c.X + $c.W -gt 3840.01 -or $c.Y + $c.H -gt 2160.01) { throw "the close-up reaches outside the camera picture: $($c.X),$($c.Y) $($c.W)x$($c.H)" } }
    if ([Math]::Abs($p.Tight.H * $p.SMax - 1920) -gt 0.5 -or [Math]::Abs($p.Tight.W * $p.SMax - 1080) -gt 0.5) { throw 'the crop does not fill a 1080x1920 frame at its scale' }; if ($p.SMax -gt 1.2501) { throw "blown up $($p.SMax) times" }
    $chain = Get-FacesChain '0:v' '' $oneFull 1080 1920; if ($chain -match 'gblur|pad=|color=|vstack') { throw "the picture still has a filler behind it: $chain" } }
Check 'one person: the eyes are about a third to two fifths of the way down, the face is clear of the top, and the room under the chin is the headline''s band, above the platform''s own caption' { $p = $oneFull.Panels[0]; $eyes = (([double]$seatSolo.Cy - 0.12 * [double]$seatSolo.H) - $p.Tight.Y) * $p.SMax / 1920.0
    if ($eyes -lt 0.30 -or $eyes -gt 0.45) { throw "the eyes are $([int](100 * $eyes)) percent down" }; if ($p.Face.Y -lt 250) { throw "the face starts at $($p.Face.Y)" }
    if ($oneFull.Slot.Top -lt $p.Face.Y + $p.Face.H -or $oneFull.Slot.Bottom -gt 1520 -or $oneFull.Slot.Bottom - $oneFull.Slot.Top -lt 150) { throw "the headline's band is $($oneFull.Slot.Top) to $($oneFull.Slot.Bottom), the chin is at $($p.Face.Y + $p.Face.H)" }
    if ($oneFull.WordsBottom -ne $oneFull.BarY + 160 -or $oneFull.BarY + 160 -gt 1520) { throw "the words end at $($oneFull.WordsBottom), the card stands at $($oneFull.BarY) to $($oneFull.BarY + 160): the words take the card's own box" }
    if ($oneFull.LyricsAbove) { throw 'one person has lyric rows opening upward over the chin' } }
Check 'a camera that cannot give a whole 9:16 frame within the enlargement limit keeps the picture it had, which claims no band of its own' { $r = [pscustomobject]@{ X = 0; Y = 0; W = 1920; H = 1080 }; $l = Get-FaceLayout 1080 1920 3840 1080 @($seatsT[1]) $r; Equal $l.Ok 'True'; if ($l.OwnBand) { throw 'the old picture has a band of its own' }; if ($l.PSObject.Properties['Pan']) { throw 'the old picture has a pan' } }
Check 'one person that is followed: the close-up keeps the face in, whatever way the head leans, and the words'' band starts under the lowest chin' {
    $lay = Get-FaceLayout 1080 1920 3840 2160 @($seatSolo) $regSolo; $n = 60; $tt = New-Object double[] $n; $ex = New-Object double[] $n; $ey = New-Object double[] $n; $fh = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $tt[$i] = $i * 0.2; $ex[$i] = 1900.0 + 500.0 * $i / ($n - 1); $ey[$i] = 1050.0 + 270.0 * $i / ($n - 1); $fh[$i] = 650.0 }
    $trk = [pscustomobject]@{ T = $tt; Ex = $ex; Ey = $ey; Fh = $fh; Seen = 1.0 }; $r = Set-OnePersonPan $lay $trk $regSolo 1080 1920; Equal $r.Ok 'True'
    $pan = $lay.Pan; if ($pan.Cw -gt 1215 -or $pan.Cw * 16 / 9 - $pan.Ch -gt 2.5 -or $pan.Ch -gt 2160) { throw "the crop is $($pan.Cw) by $($pan.Ch)" }; if ($pan.S -gt 1.2501) { throw "blown up $($pan.S) times" }
    $c = Get-PanChain '0:v' '' $pan 1080 1920; if ($c -notmatch "^\[0:v\]crop=$($pan.Cw):$($pan.Ch):x='[^']*\bt\b[^']*':y='[^']*\bt\b[^']*',scale=1080:1920" -or $c -match 'TT') { throw $c }
    $c5 = Get-PanChain 'vot' 'op' $pan 1080 1920 5.0; if ($c5 -notmatch '\(t\+5\)') { throw "a chain on a later clock does not say so: $c5" }
    $chin = Get-PanChinMax $pan 0 12; if ($chin -le 0 -or $chin -gt 1900) { throw "the lowest chin is $chin" }; if ($lay.Slot.Top -lt (Get-PanChinMax $pan 0 12) - 1 -and $lay.Slot.Top -lt $lay.Slot.Bottom - 150) { throw "the band starts at $($lay.Slot.Top), above the chin at $chin" }
    if ((Get-PanChinMax $pan 0 2) -ge (Get-PanChinMax $pan 9 12)) { throw 'the chin of a head that leans forward is not lower later' }
    $still = [pscustomobject]@{ T = [double[]]@(0.0); Ex = [double[]]@(2000.0); Ey = [double[]]@(1100.0); Fh = [double[]]@(650.0); Seen = 0.0 }; $lay2 = Get-FaceLayout 1080 1920 3840 2160 @($seatSolo) $regSolo; Equal (Set-OnePersonPan $lay2 $still $regSolo 1080 1920).Ok 'False'; if ($lay2.PSObject.Properties['Pan']) { throw 'a picture that could not follow the face still has a pan' } }
Check 'the headline in a band is set in capitals at least 80 px tall, as near the brand''s own size as the room allows; a band too short for that says so' { $b = Get-BrandDefaults; $b.template = 'marquee'
    $one = Get-CoverLayer 'The vocal placement won him over' $b 1080 1920 'c0' $null ([pscustomobject]@{ Top = 1305; Bottom = 1520 })
    if (-not $one.InSlot -or -not $one.Fit.Fits) { throw 'the headline does not fit the one-person band of 215 px' }; if ($one.CapPx -lt $script:CoverSlotMinCaps) { throw "capitals of $($one.CapPx) px in a band of $($one.Room) px (level: $($one.Level))" }; if ($one.Fit.FontSize -gt $one.Designed) { throw 'bigger than the brand sets it' }
    $two = Get-CoverLayer 'He did not expect that song' $b 1080 1920 'c0' $null ([pscustomobject]@{ Top = 636; Bottom = 1026 })
    if ($two.CapPx -lt 95 -or $two.Level) { throw "a band of $($two.Room) px gave capitals of $($two.CapPx) px (level: $($two.Level)): nothing should be given up when there is room" }; if ($two.Fit.FontSize -le $one.Fit.FontSize) { throw 'more room did not give bigger letters' }
    $short = Get-CoverLayer 'The vocal placement won him over' $b 1080 1920 'c0' $null ([pscustomobject]@{ Top = 1360; Bottom = 1520 }); if ($short.CapPx -ge $script:CoverSlotMinCaps) { throw 'a band of 160 px held 80 px capitals' }; Equal $short.Level 'no rule'
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'THE HEADLINE IS SMALLER THAN IT SHOULD BE' -or $t -notmatch '\$cv\.CapPx -lt \[int\]\$script:CoverSlotMinCaps') { throw 'a headline smaller than 80 px capitals is not said in the log' } }
Check 'the headline band of one followed face starts under the chin AS SEEN while the headline is up, not under the lowest the chin ever gets' {
    $lay = Get-FaceLayout 1080 1920 3840 2160 @($seatSolo) $regSolo; $n = 60; $tt = New-Object double[] $n; $ex = New-Object double[] $n; $ey = New-Object double[] $n; $fh = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $tt[$i] = $i * 0.2; $ex[$i] = 2060.0; $ey[$i] = $(if ($tt[$i] -lt 6.0) { 1100.0 } else { 1300.0 }); $fh[$i] = 650.0 }
    $r = Set-OnePersonPan $lay ([pscustomobject]@{ T = $tt; Ex = $ex; Ey = $ey; Fh = $fh; Seen = 1.0 }) $regSolo 1080 1920; Equal $r.Ok 'True'; $pan = $lay.Pan
    $early = Get-PanChinMax $pan 0 3.2; $whole = Get-PanChinMax $pan 0 12; if ($early -le 0 -or $early -ge $whole - 40) { throw "the chin while the headline is up ($early) is not told from the lowest it ever gets ($whole)" }
    $y0 = [Math]::Max(0.0, [Math]::Min(2160.0 - $pan.Ch, 1100.0 - 0.35 * $pan.Ch)); $want = (1100.0 - $y0 + ([double]$script:PicEyeUp + [double]$script:PicChinSeen) * 650.0) * $pan.S; if ([Math]::Abs((Get-PanChinMax $pan 0 0.05) - $want) -gt 6) { throw "the chin is at $(Get-PanChinMax $pan 0 0.05), the foot of the face box is at $want" }
    if ($script:PicChinSeen -ge $script:PicChinDown) { throw 'the chin as seen is not above the framing margin' } }
Check 'the headline band of two followed faces starts under the top chin AS SEEN while the headline is up' { $seats2 = @([pscustomobject]@{ X = 306.0; Y = 359.0; W = 263.0; H = 330.0; Cx = 437.5; Cy = 524.0 }, [pscustomobject]@{ X = 1427.0; Y = 370.0; W = 270.0; H = 337.0; Cx = 1562.0; Cy = 538.5 }); $reg2 = [pscustomobject]@{ X = 0; Y = 0; W = 1920; H = 1080 }
    $mkTr = { param([double]$x, [double]$y, [double]$h, [double]$lean) $m = 201; $t = New-Object double[] $m; $xs = New-Object double[] $m; $ys = New-Object double[] $m; $hs = New-Object double[] $m; for ($i = 0; $i -lt $m; $i++) { $t[$i] = $i * 0.2; $xs[$i] = $x; $ys[$i] = $y + $(if ($t[$i] -ge 10) { $lean } else { 0.0 }); $hs[$i] = $h }; [pscustomobject]@{ T = $t; Ex = $xs; Ey = $ys; Fh = $hs; Seen = 1.0 } }
    $lay2 = Get-FaceLayout 1080 1920 3840 1080 $seats2 $reg2; $plan = Get-FollowPlan $lay2 @((& $mkTr 438 480 350 110), (& $mkTr 1562 500 350 0)) @() 40 $reg2 1080 1920 $false; Equal $plan.Ok 'True'
    $early = Get-FollowChinMax $plan 0 3.2; $whole = Get-FollowChinMax $plan 0 40; if ($early -le 0 -or $early -ge $whole - 40) { throw "the top chin while the headline is up ($early) is not told from the lowest it ever gets ($whole)" }
    foreach ($row in @($plan.Samples)) { $d = $row.Chin0 - $row.ChinSeen0; if ($d -lt 1 -or $d -gt 0.1 * 350 * $row.S0) { throw "at $($row.T) the chin as seen is $d px above the framing margin" } }
    Equal (Get-FollowChinMax $null 0 3) 0 }
Check 'the cover art is found BESIDE the title, to its left, when the player keeps it there (the lyric view''s proportions), and never lyric text, a wide banner or a bare window' { if (-not (Test-ClipIsWindows)) { Skip 'finding the cover art beside the title: the made-up player pictures are drawn with System.Drawing, which a Mac does not have (P14)'; return }; Add-Type -AssemblyName System.Drawing
    $mk = { param([string]$name, [int]$aw, [int]$ah, [bool]$text) $bmp = New-Object Drawing.Bitmap 1920, 1080; $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(36, 34, 40)); $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAlias; $rnd = New-Object Random 5
        for ($i = 0; $i -lt $(if ($aw -gt 6) { 700 } else { 0 }); $i++) { $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($rnd.Next(40, 255), $rnd.Next(40, 255), $rnd.Next(40, 255))); $g.FillRectangle($br, 28 + $rnd.Next(0, $aw - 6), 26 + $rnd.Next(0, $ah - 6), 6, 6); $br.Dispose() }
        if ($text) { $f1 = New-Object Drawing.Font 'Segoe UI', 17, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel); $f2 = New-Object Drawing.Font 'Segoe UI', 15, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel); $f3 = New-Object Drawing.Font 'Segoe UI', 34, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel)
            $lt = [Drawing.Brushes]::WhiteSmoke; $g.DrawString('Asleep Talking', $f1, $lt, 212, 50); $g.DrawString('Magnus Ferrell - Asleep', $f2, $lt, 158, 98); $g.DrawString('Where did you go? We were falling', $f3, $lt, 48, 215); $f1.Dispose(); $f2.Dispose(); $f3.Dispose() }
        $g.Dispose(); $f = Join-Path $tmp $name; $bmp.Save($f, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); $f }
    $a = & $mk 'artb-a.png' 100 100 $true; $box = [ClipStudio.PictureMath]::ArtBoxBeside($a, 44, 52, 394, 933); if (-not $box) { throw 'the cover beside the title was not found' }
    if ([Math]::Abs($box[0] - 28) -gt 8 -or [Math]::Abs($box[1] - 26) -gt 8 -or [Math]::Abs($box[2] - 100) -gt 10 -or $box[2] -ne $box[3]) { throw "found at $($box -join ',')" }
    $lyricsOnly = & $mk 'artb-l.png' 4 4 $true; if ($null -ne [ClipStudio.PictureMath]::ArtBoxBeside($lyricsOnly, 44, 52, 394, 933)) { throw 'lyric text or the title was taken for a cover' }
    $banner = & $mk 'artb-w.png' 190 56 $true; if ($null -ne [ClipStudio.PictureMath]::ArtBoxBeside($banner, 44, 52, 394, 933)) { throw 'a wide banner was taken for a cover' }
    $alone = & $mk 'artb-n.png' 100 100 $false; if ($null -ne [ClipStudio.PictureMath]::ArtBoxBeside($alone, 44, 52, 394, 933)) { throw 'a picture with nothing written beside it was taken for a cover' }
    $bare = New-Object Drawing.Bitmap 1920, 1080; $g = [Drawing.Graphics]::FromImage($bare); $g.Clear([Drawing.Color]::FromArgb(40, 40, 44)); $g.Dispose(); $bf = Join-Path $tmp 'artb-b.png'; $bare.Save($bf, [Drawing.Imaging.ImageFormat]::Png); $bare.Dispose(); if ($null -ne [ClipStudio.PictureMath]::ArtBoxBeside($bf, 44, 52, 394, 933)) { throw 'a cover was found on a bare window' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Reaction-Picture.ps1')); if ($t -notmatch '(?s)ArtBox\(\$a, \$px, \$py, \$pw, \$ph\).*ArtBoxBeside\(\$a') { throw 'the art above the title is no longer tried first' } }
Check 'the shade behind a headline in a band stays inside the band: it never dims the upper chin or the lower face' { $b = Get-BrandDefaults; $b.template = 'marquee'
    foreach ($tr in 'scrim', 'tint') { $b.treat = $tr; $l = Get-CoverLayer 'He did not expect that song' $b 1080 1920 'c0' $null ([pscustomobject]@{ Top = 800; Bottom = 1026 }); $m = [regex]::Match($l.Html, 'background:(linear-gradient\(.*?\))"'); if (-not $m.Success) { throw "$tr has no shade" }
        $px = @([regex]::Matches($m.Groups[1].Value, '(\d+)px') | ForEach-Object { [int]$_.Groups[1].Value }); if (-not $px.Count) { throw "$tr has no stops" }
        if (($px | Measure-Object -Minimum).Minimum -lt 800) { throw "$tr shade starts at $(($px | Measure-Object -Minimum).Minimum), above the band (800)" }; if (($px | Measure-Object -Maximum).Maximum -gt 1026 + 12) { throw "$tr shade runs to $(($px | Measure-Object -Maximum).Maximum), past the band's foot (1026)" } } }
Check 'while the headline is up over the bar the bar waits: its lines are invisible until then and come back in their own look, nothing re-timed' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true } @() '' 3.0; Equal $b.HideUntil 3
    $plain = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true }; if (@($b.Events).Count -gt @($plain.Events).Count) { throw 'hiding made events' }
    $early = @($b.Events | Where-Object { $_ -match '^Dialogue: \d+,0:00:00\.00,' }); if (-not $early.Count) { throw 'no line is up on the first frame' }; foreach ($e in $early) { if ($e -notmatch '\\1a&HFF&' -or $e -notmatch '\\t\(3000,3020,\\1a&H[0-9A-F]{2}&') { throw "a line is not hidden until 3 s: $e" } }
    $panes = @($early | Where-Object { $_ -match 'Dialogue: 3,' }); foreach ($e in $panes) { if ($e -notmatch '\\3a&HFF&' -or $e -notmatch '\\t\(3000,3020,\\1a&H74&\\3a&HC8&\)') { throw "the pane does not come back in its own look: $e" } }
    foreach ($e in @($b.Events)) { if ($e -match '^Dialogue: \d+,0:00:0([0-9])\.\d\d,0:00:0([0-2])\.\d\d,') { throw "a line that ends before 3 s was kept: $e" } }
    $bn = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true } @() 'work/art.png' 3.0; Equal (Get-SongBarArt $bn) "[sba0];movie=work/art.png[sba1];[sba0][sba1]overlay=$($bn.TileX):$($bn.TileY):enable='gte(t,3)'" }
Check 'one person: the card gives way to a caption (they stand in the same place), and comes back, in its own look, when the caption is gone' {
    $g = @(Get-CardGoneSpans @(@(5.0, 6.0), @(6.3, 7.0), @(12.0, 13.0)) 0.1 0.7); Equal $g.Count 2; if ([Math]::Abs($g[0][0] - 4.9) -gt 0.001 -or [Math]::Abs($g[0][1] - 7.1) -gt 0.001) { throw "two captions 0.3 s apart are not one stretch: $($g[0] -join ' ')" }
    $b = New-SongBar (New-TestRx 100 30 $script:barU) $noLyrics 1080 1920 $segT $null @{ Y = 1348; LyricsAbove = $false } @() '' 0.0 @(, @(5.0, 8.0)); Equal @($b.CardGone).Count 1; Equal $b.Box.Y 1348; Equal $b.Box.H 160
    if ($b.Said -notmatch 'gives way while a spoken caption is up') { throw $b.Said }
    $all = @($b.Events | Where-Object { $_ -match '^Dialogue: \d+,0:00:00\.00,0:00:30\.00,' }); if (-not $all.Count) { throw 'no line runs the whole clip' }
    foreach ($e in $all) { if ($e -notmatch '\\t\(5000,5020,\\1a&HFF&' -or $e -notmatch '\\t\(8000,8020,\\1a&H[0-9A-F]{2}&') { throw "a line of the card does not step aside from 5 s to 8 s: $e" } }
    $in = @($b.Events | Where-Object { $_ -match '^Dialogue: \d+,0:00:0[5-7]\.\d\d,0:00:0[5-8]\.\d\d,' }); foreach ($e in $in) { throw "a line lying wholly inside the stretch is still there: $e" }
    $x = Get-SongBarShownExpr $b; Equal $x 'not(between(t,5,8))'; if ((Get-SongBarBlend $b) -notmatch "enable='not\(between\(t,5,8\)\)'") { throw 'the glass stays when the card goes' }
    $bn = New-SongBar (New-TestRx 100 30 $script:barU) $noLyrics 1080 1920 $segT $null @{ Y = 1348; LyricsAbove = $false } @() 'work/art.png' 3.0 @(, @(5.0, 8.0)); Equal (Get-SongBarArt $bn) "[sba0];movie=work/art.png[sba1];[sba0][sba1]overlay=$([int]$bn.TileX):$([int]$bn.TileY):enable='not(between(t,0,3)+between(t,5,8))'"
    $ev = @('Dialogue: 5,0:00:02.00,0:00:04.00,BarClock,,0,0,0,,{\an9\pos(5,5)}0:01', 'Dialogue: 5,0:00:09.00,0:00:10.00,BarClock,,0,0,0,,{\an9\pos(5,5)}0:08'); $o = @(Hide-SongBarSpans $ev @(, @(1.0, 5.0))); Equal $o.Count 1; if ($o[0] -notmatch ',0:00:09\.00,') { throw 'the wrong line was dropped' } }
Check 'one person: no lyric rows on the card, and the captions stand in the card''s own box' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'LyricsAbove = \(-not \$one\)' -or $t -notmatch 'one person fills the frame, so the card has no lyric rows') { throw 'the clip maker still gives one person lyric rows' } }
Check 'one person that is followed: the face keeps 40 px from each side, the crop never slides faster than the limit, and never across the frame in half a second' {
    $lay = Get-FaceLayout 1080 1920 3840 2160 @($seatSolo) $regSolo; $n = 150; $tt = New-Object double[] $n; $ex = New-Object double[] $n; $ey = New-Object double[] $n; $fh = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $tt[$i] = $i * 0.2; $ex[$i] = 2060.0 + 260.0 * [Math]::Sin($i / 9.0) + $(if ($i -ge 70 -and $i -lt 74) { 45.0 * ($i - 69) } else { 0.0 }); $ey[$i] = 1100.0 + 90.0 * [Math]::Sin($i / 13.0); $fh[$i] = 700.0 + 30.0 * [Math]::Sin($i / 7.0) }
    $r = Set-OnePersonPan $lay ([pscustomobject]@{ T = $tt; Ex = $ex; Ey = $ey; Fh = $fh; Seen = 1.0 }) $regSolo 1080 1920; Equal $r.Ok 'True'; $pan = $lay.Pan
    $least = ($pan.Side | Measure-Object -Minimum).Minimum; if ($least -lt 40) { throw "the face gets to $least px from a side (40 is the least)" }
    if ($pan.Speed -gt $script:PanSpeedMax + 1) { throw "the crop slides at $($pan.Speed) px a second, the limit is $($script:PanSpeedMax)" }
    if ($pan.Speed * 0.5 -gt 0.2 * 1080) { throw "the crop slides $($pan.Speed * 0.5) px in half a second" }
    if ($pan.S -gt 1.2501) { throw "blown up $($pan.S) times" }; if ($r.Said -notmatch 'slides at \d+ px a second at the fastest \(limit 360\)') { throw $r.Said }
    # the old way, a hard follow with a dead zone, let a face that moves this way reach a side: the face here is at least 40 px clear even at its quickest swing
    $quick = 0.0; for ($i = 1; $i -lt $n; $i++) { $quick = [Math]::Max($quick, [Math]::Abs($ex[$i] - $ex[$i - 1]) / 0.2) }; if ($quick -lt 180) { throw "the made-up head is too slow ($quick px a second) to prove anything" } }
Check 'one person that is followed: a crop looser than the tightest is taken when that keeps the chin above the foot band, and the tightest when nothing does' {
    $lay = Get-FaceLayout 1080 1920 3840 2160 @($seatSolo) $regSolo; $n = 60; $tt = New-Object double[] $n; $ex = New-Object double[] $n; $ey = New-Object double[] $n; $fh = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $tt[$i] = $i * 0.2; $ex[$i] = 2060.0; $ey[$i] = 1000.0; $fh[$i] = 600.0 }
    $r = Set-OnePersonPan $lay ([pscustomobject]@{ T = $tt; Ex = $ex; Ey = $ey; Fh = $fh; Seen = 1.0 }) $regSolo 1080 1920; Equal $r.Ok 'True'
    $c = ($lay.Pan.Chin | Measure-Object -Maximum).Maximum; if ($c -gt 1348 - 10 + 0.5) { throw "the chin is at $c, in the foot band" }; if ($lay.Pan.S -ge 1.2) { throw "a head sitting back was given the tightest crop ($($lay.Pan.S))" }
    $lay3 = Get-FaceLayout 1080 1920 3840 2160 @($seatSolo) $regSolo; for ($i = 0; $i -lt $n; $i++) { $ey[$i] = 1450.0; $fh[$i] = 800.0 }
    $r3 = Set-OnePersonPan $lay3 ([pscustomobject]@{ T = $tt; Ex = $ex; Ey = $ey; Fh = $fh; Seen = 1.0 }) $regSolo 1080 1920; if ($r3.Said -notmatch 'NOTE: no crop within the limit lifts the chin clear') { throw $r3.Said }; if ($lay3.Pan.S -gt 1.2501) { throw "past the limit: $($lay3.Pan.S)" } }
Check 'when the faces picture cannot be made honestly it says why, and the camera-on-top picture is used' { foreach ($pr in @(@(@(), $regT, 'nobody on camera'), @(@($seatsT[0], $seatsT[1], $seatsT[0]), $regT, '3 people'), @($seatsT, $null, 'could not be found'))) { $l = Get-FaceLayout 1080 1920 3840 1080 $pr[0] $pr[1]; Equal $l.Ok 'False'; if ($l.Why -notmatch $pr[2]) { throw $l.Why } }
    $tiny = @([pscustomobject]@{ X = 1500.0; Y = 100.0; W = 60.0; H = 80.0; Cx = 1530.0; Cy = 140.0 }); $l = Get-FaceLayout 1080 1920 1920 1080 $tiny ([pscustomobject]@{ X = 1400; Y = 40; W = 480; H = 270 }); Equal $l.Ok 'False'; if ($l.Why -notmatch 'too small') { throw $l.Why }
    $l = Get-FaceLayout 1080 1080 3840 1080 $seatsT $regT; Equal $l.Ok 'False'; if ($l.Why -notmatch 'tall clips') { throw $l.Why } }
Check 'the old camera-on-top picture stays a choice' { $sf = Join-Path $tmp 'pic-set.json'; $old = $script:SettingsFile; $script:SettingsFile = $sf
    try { [IO.File]::WriteAllText($sf, '{}'); Equal (Get-ReactionPictureChoice) 'faces'; [IO.File]::WriteAllText($sf, '{"reactionPicture":"camera"}'); Equal (Get-ReactionPictureChoice) 'camera'; [IO.File]::WriteAllText($sf, '{"reactionPicture":"faces"}'); Equal (Get-ReactionPictureChoice) 'faces' } finally { $script:SettingsFile = $old } }
$moT = { param([double[]]$a, [double[]]$b) $mk = { param($v) $m = New-Object double[] 100; $u = New-Object double[] 100; for ($i = 0; $i -lt 100; $i++) { $m[$i] = $(if ($i -lt 50) { $v[0] } else { $v[2] }); $u[$i] = $(if ($i -lt 50) { $v[1] } else { $v[3] }) }; [pscustomobject]@{ Fps = 10.0; Mouth = $m; Upper = $u } }; @((& $mk $a), (& $mk $b)) }
$cuesT = @([pscustomobject]@{ Start = 1.0; End = 2.4 }, [pscustomobject]@{ Start = 2.5; End = 4.0 }, [pscustomobject]@{ Start = 6.0; End = 8.0 })
Check 'a line goes to the person whose mouth clearly moved while the other''s did not' { $r = Get-SpeakerTurns $cuesT (& $moT @(10, 6, 2, 2) @(2, 2, 11, 5)); Equal $r.Breaths 3; Equal $r.Told 3; Equal $r.Turns.Count 2; Equal "$($r.Turns[0].Seat) $($r.Turns[1].Seat)" '0 1'
    if ($r.Turns[0].A -gt 1.0 -or $r.Turns[0].B -lt 4.0 -or $r.Turns[0].B -gt $r.Turns[1].A) { throw "the first turn is $($r.Turns[0].A) to $($r.Turns[0].B)" } }
Check 'when it cannot be told, nobody is named: both mouths moving, a whole head moving, hardly any movement, one person' { foreach ($m in (& $moT @(10, 6, 10, 6) @(8, 5, 8, 5)), (& $moT @(10, 20, 10, 20) @(2, 2, 2, 2)), (& $moT @(4, 2, 4, 2) @(1, 1, 1, 1))) { $r = Get-SpeakerTurns $cuesT $m; Equal $r.Told 0; Equal @($r.Turns).Count 0 }
    Equal (Get-SpeakerTurns $cuesT @((& $moT @(10, 6, 10, 6) @(1, 1, 1, 1))[0])).Told 0; Equal (Get-SpeakerTurns @() (& $moT @(10, 6, 2, 2) @(2, 2, 11, 5))).Told 0 }
Check 'with nobody known to be talking both close-ups are on a slow push, cut again every 8 to 14 seconds, on a sung line when one is near' { $sh = Get-PictureShots 40.0 $layT.Panels @() @(9.5, 21.0, 30.0); Equal $sh.Count 2
    foreach ($list in $sh) { Equal $list[0].A 0; Equal $list[-1].B 40; Equal ($list | ForEach-Object { $_.A }) (($sh[0] | ForEach-Object { $_.A })); foreach ($s in $list) { if ($s.B - $s.A -gt 14.01) { throw "a shot of $($s.B - $s.A) s" }; Equal $s.Z0 1; if ($s.Z1 -le 1.0 -or $s.Z1 -gt 1.0 + ($layT.Panels[0].Zoom - 1) / 2 + 0.0001) { throw "a push to $($s.Z1)" } } }
    Equal (($sh[0] | ForEach-Object { $_.A }) -join ',') '0,9.5,21,30' }
Check 'a known talker''s close-up cuts to the tight crop for the line; the other close-up carries on' { $sh = Get-PictureShots 20.0 $layT.Panels @([pscustomobject]@{ A = 3.0; B = 6.0; Seat = 1 }); $hit = @($sh[1] | Where-Object { $_.A -eq 3 -and $_.B -eq 6 }); Equal $hit.Count 1; Equal $hit[0].Z0 $layT.Panels[1].Zoom; Equal $hit[0].Z1 $layT.Panels[1].Zoom
    if (@($sh[0] | Where-Object { $_.Z0 -eq $layT.Panels[0].Zoom }).Count) { throw 'the listener was punched in on too' }; if ((Get-ZoomExpression $sh[1]) -notmatch 'gte\(t,3\)\*lt\(t,6\)\*0\.12') { throw (Get-ZoomExpression $sh[1]) }
    Equal (Get-ZoomExpression @()) '1'; if ((Get-ZoomExpression $sh[1] 2.0 2.0 20.0) -notmatch 'gte\(t,1\)\*lt\(t,4\)\*0\.12') { throw 'the shots are not moved onto a later clock' } }
Check 'the filter cuts two close-ups out of the camera picture and joins them softly: no strip, no music app' { $g = Get-FacesChain '0:v' '' $layT 1080 1920; if ($g -match 'vstack') { throw 'a hard stack' }; if ($g -notmatch 'alphamerge' -or $g -notmatch 'pad=1080:1920:0:\d+:black' -or -not $g.EndsWith('setsar=1')) { throw $g }
    $crops = [regex]::Matches($g, 'crop=(\d+):(\d+):(\d+):(\d+)'); Equal $crops.Count 2; foreach ($c in $crops) { if ([int]$c.Groups[3].Value + [int]$c.Groups[1].Value -gt 1920) { throw "a crop reaches into the player: $($c.Value)" }; if (1080 / [double]$c.Groups[1].Value -gt 1.2501) { throw "blown up $((1080 / [double]$c.Groups[1].Value))" } }
    Equal ([regex]::Matches($g, '\[0:v\]')).Count 1; $z = Get-FacesChain 's1' 'x' $layT 1080 1920 @('1+gte(t,3)*lt(t,6)*0.12', '1'); if ($z -notmatch "eval=frame" -or ([regex]::Matches($z, 'eval=frame')).Count -ne 1) { throw 'only the close-up that zooms is scaled frame by frame' }
    $o = Get-FacesChain '0:v' '' $oneT 1080 1920; if ($o -notmatch 'gblur' -or $o -notmatch 'alphamerge' -or ([regex]::Matches($o, '\[0:v\]')).Count -ne 1) { throw $o } }
Check 'only a Reactions clip gets the faces: every other clip is laid out as before' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    if ($t -notmatch '(?m)^\$rxPic = \$null\r?\nif \(\$rx -and \$ratio -eq ''9:16''\) \{') { throw 'the faces picture is not kept to Reactions clips' }; if ($t -notmatch 'if \(\$rxPic\) \{ return \(Get-FacesChain \$in \$x \$rxPic\.Layout \$W \$H \$script:rxChainZooms\) \}') { throw 'the camera-on-top chain is not left alone for other clips' }
    if ($t -notmatch 'if \(\$rxPic -and \(\$s\.layoutGameplay -or \$s\.layoutStory\)\) \{' -or $t -notmatch '(?m)^    elseif \(\$s\.layoutGameplay\) \{') { throw 'the camera-on-top layout is not kept for other clips' }
    Equal (([regex]::Matches($t, 'Get-RenderTempPath \$out')).Count) 2 }
Check 'the song''s cover is looked for above the player''s title, and only a still, nearly square picture counts' { if (-not (Test-ClipIsWindows)) { Skip 'finding the song''s cover above the title: the made-up player pictures are drawn with System.Drawing, which a Mac does not have (P14)'; return }; Add-Type -AssemblyName System.Drawing; $mk = { param([string]$name, [int]$aw, [int]$ah, [int]$seed)
        $bmp = New-Object Drawing.Bitmap 800, 450; $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(40, 40, 44)); $rnd = New-Object Random $seed
        for ($i = 0; $i -lt 900; $i++) { $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($rnd.Next(60, 255), $rnd.Next(60, 255), $rnd.Next(60, 255))); $g.FillRectangle($br, 300 + $rnd.Next(0, $aw - 8), 60 + $rnd.Next(0, $ah - 8), 8, 8); $br.Dispose() }
        $g.Dispose(); $f = Join-Path $tmp $name; $bmp.Save($f, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); $f }
    $a = & $mk 'art-a.png' 200 200 1; $box = [ClipStudio.PictureMath]::ArtBox($a, 340, 290, 120, 40); if (-not $box) { throw 'the cover was not found' }
    if ([Math]::Abs($box[0] - 300) -gt 10 -or [Math]::Abs($box[1] - 60) -gt 10 -or [Math]::Abs($box[2] - 200) -gt 14 -or $box[2] -ne $box[3]) { throw "found at $($box -join ',')" }
    if ([ClipStudio.PictureMath]::BoxChange($a, $a, $box[0], $box[1], $box[2], $box[3]) -gt 0.01) { throw 'a still picture was said to move' }; $b = & $mk 'art-b.png' 200 200 2; if ([ClipStudio.PictureMath]::BoxChange($a, $b, $box[0], $box[1], $box[2], $box[3]) -lt 6) { throw 'a moving picture was said to be still' }
    $wide = & $mk 'art-w.png' 380 120 3; if ($null -ne [ClipStudio.PictureMath]::ArtBox($wide, 340, 290, 120, 40)) { throw 'a wide banner was taken for a cover' }
    $bmp = New-Object Drawing.Bitmap 800, 450; $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(40, 40, 44)); $g.Dispose(); $plain = Join-Path $tmp 'art-n.png'; $bmp.Save($plain, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); if ($null -ne [ClipStudio.PictureMath]::ArtBox($plain, 340, 290, 120, 40)) { throw 'a cover was found on a bare window' } }

# Step 9 of the clip plan: a clip of a Reactions recording is a MOMENT (Reaction-Moments.ps1): the part of the song that
# causes the reaction, the reaction while it plays, and what is said after, made of pieces of the recording with the
# dead talk cut out. Made-up understandings; the AI is off. The judge's answer is tried with made-up answers, and the
# request it would be sent is written to a file and not sent.
. (Join-Path $root 'Reaction-Moments.ps1'); . (Join-Path $root 'Check-Clip.ps1')
Write-Output 'Step 9: moments chosen for meaning, length to fit (made-up understandings; the AI is off):'
function New-MomentWords([double]$at, [string]$text, [double]$step = 0.35) { $o = @(); foreach ($x in ($text -split ' ')) { $o += [pscustomobject]@{ s = [Math]::Round($at, 2); e = [Math]::Round($at + $step - 0.05, 2); w = $x; song = 0 }; $at += $step }; return $o }
# One song from 0:30 to 1:40 of a 200-second recording, with talk before and after. $after: the words said after it stops.
function New-MomentU($after, $sung = $null, [string]$track = 'mixed', $over = @()) {
    $song = [pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Some Artist'; album = ''; titleHow = 'read'; length = 200; parts = @([pscustomobject]@{ start = 30.0; end = 100.0; from = 0; to = 70; how = 'read' }); player = $null; lyrics = $null; lyricsSeen = @([pscustomobject]@{ at = 65; lines = @('la la love is here tonight') }) }
    if ($null -eq $sung) { $sung = @(New-MomentWords 62.0 'la la love is here tonight') + @(New-MomentWords 70.0 'forever in my heart again') + @(New-MomentWords 80.0 'take me higher than before') + @(New-MomentWords 94.0 'one more time for the road') }
    $tr = [pscustomobject]@{ how = 'measured'; ear = 'made up'; track = $track; wordTimes = $true; words = @(@(New-MomentWords 10.0 'hello there friends') + @($sung) + @($over) + @($after) | Sort-Object { $_.s }); phrases = @(); note = '' }
    $tr = Add-SongMarks $tr @($song)
    return [pscustomobject]@{ version = 1; songs = @($song); talk = @(Get-TalkSpans @($song) 200 $tr); people = [pscustomobject]@{ count = 2; seats = @() }; transcript = $tr }
}
$afterM = @(New-MomentWords 100.4 'Wow that was amazing honestly.') + @(New-MomentWords 102.3 'I did not expect that at all like you said the drums were crazy um and the ending really got me.') + @(New-MomentWords 111.5 'Best song on the album.') + @(New-MomentWords 140.0 'So what is next on the list.') + @(New-MomentWords 180.0 'Okay let us keep going.')
$script:uM = New-MomentU $afterM; $script:bM = $null; $script:m1 = $null
Check 'a moment is three parts: the song part, the reaction while it plays, and what is said after' {
    $script:bM = Get-ReactionMoments $script:uM $null 200 45; Equal @($script:bM.Moments).Count 1; $script:m1 = @($script:bM.Moments)[0]
    Equal $script:m1.song.title 'Test Song'; if ($script:m1.songSpan.start -lt 30 -or $script:m1.songSpan.end -ne 100) { throw "the song part is $($script:m1.songSpan.start) to $($script:m1.songSpan.end)" }
    Equal "$($script:m1.reaction.start) $($script:m1.reaction.end)" "$($script:m1.songSpan.start) $($script:m1.songSpan.end)"; if ($script:m1.after.start -lt 100 -or $script:m1.after.end -le $script:m1.after.start) { throw "after runs $($script:m1.after.start) to $($script:m1.after.end)" }
    Equal @($script:m1.pieces)[0].start $script:m1.songSpan.start; Equal $script:m1.decidedBy 'measured' }
Check 'the clip opens on the song part, where a sung line begins (no lead-in)' { Equal $script:m1.songSpan.start 79.9; if ($script:m1.songSpan.why -notmatch 'opened where a sung line begins') { throw $script:m1.songSpan.why }; if ($script:m1.firstThreeSeconds.hears -notmatch 'the song \("Test Song" by Some Artist\) from the first frame: "take me higher') { throw $script:m1.firstThreeSeconds.hears } }
Check 'the song part is about three times the talk: the clip is about 75 percent song (it used to be never the bigger part)' { if ([Math]::Abs($script:m1.songShare - 0.75) -gt 0.04) { throw "share $($script:m1.songShare): $($script:m1.songSeconds) s of song in $($script:m1.length) s" } }
Check 'the clip ends where a sentence ends, from the word times: not on a timer, and not into the next sentence' {
    Equal $script:m1.after.endsOnSentence 'True'; if ($script:m1.after.endsOn -notmatch 'a full stop heard after "me\."') { throw $script:m1.after.endsOn }; if ($script:m1.after.words -notmatch 'really got me\.$') { throw $script:m1.after.words }
    $end = @($script:m1.pieces)[-1].end; if ($end -lt 109.6 -or $end -gt 110.0) { throw "it ends at $end; the last word ends at 109.6 and the next sentence starts at 111.5" }; $m12 = @((Get-ReactionMoments $script:uM $null 200 12).Moments)[0]; if ($m12.length -ne $script:m1.length) { throw "the length setting changed the clip: $($m12.length) s against $($script:m1.length) s" } }
Check 'a line that points at talk the viewer never saw is cut, with the reason and the words' {
    $c = @($script:m1.cuts | Where-Object { $_.why -match 'never saw' }); Equal $c.Count 1; Equal $c[0].words 'like you said the drums were crazy um'; if ($c[0].why -notmatch '"like you said"') { throw $c[0].why }; Equal $c[0].by 'measured'
    if ($script:m1.after.words -match 'like you said|drums') { throw "still in the words kept: $($script:m1.after.words)" }; if ($script:m1.after.words -notmatch 'at all and the ending') { throw "what is either side was not kept: $($script:m1.after.words)" }; if ($script:m1.standsAlone -notmatch '1 such line') { throw $script:m1.standsAlone } }
Check 'the clip is a list of pieces in order, and each cut is exactly the stretch between two pieces' {
    $p = @($script:m1.pieces); $c = @($script:m1.cuts); Equal $p.Count 2; Equal $c.Count 1; Equal $p[0].what 'the song, then your words'; Equal $p[1].what 'your words'
    Equal $c[0].start $p[0].end; Equal $c[0].end $p[1].start; if ($p[1].start -le $p[0].end) { throw 'the pieces overlap' }; Equal $script:m1.length ([Math]::Round(($p | ForEach-Object { $_.end - $_.start } | Measure-Object -Sum).Sum, 2)) }
Check 'a pause of 0.9 seconds or more with nothing said is cut; a shorter one is kept' {
    $a1 = @(New-MomentWords 100.4 'Wow that was amazing honestly.') + @(New-MomentWords 102.3 'I did not expect that at all') + @(New-MomentWords 106.2 'and the ending really got me.')
    $m = @((Get-ReactionMoments (New-MomentU $a1) $null 200 45).Moments)[0]; $c = @($m.cuts); Equal $c.Count 1; Equal $c[0].kind 'pause'; if ($c[0].why -notmatch '^a pause of 1\.5 s with nothing said') { throw $c[0].why }; if ($c[0].start -lt 104.7 -or $c[0].end -gt 106.2) { throw "the cut runs $($c[0].start) to $($c[0].end), into the words" }
    $a2 = @(New-MomentWords 100.4 'Wow that was amazing honestly.') + @(New-MomentWords 102.3 'I did not expect that at all') + @(New-MomentWords 105.4 'and the ending really got me.')
    Equal @(@((Get-ReactionMoments (New-MomentU $a2) $null 200 45).Moments)[0].cuts).Count 0 }
Check 'when the only thing said points back at earlier talk, the moment is held back with the reason' {
    $b = Get-ReactionMoments (New-MomentU @(New-MomentWords 100.4 'Like you said earlier.')) $null 200 45; Equal @($b.Moments).Count 0; Equal @($b.Held).Count 1; if ($b.Held[0].why -notmatch 'cannot stand on its own' -or $b.Held[0].why -notmatch 'never saw') { throw $b.Held[0].why } }
Check 'talk with no song in it is HELD BACK, never a clip of its own (the AI is off)' {
    $b = Get-ReactionMoments $script:uM $null 200 45 @([pscustomobject]@{ PeakSec = 10; Why = 'loud' }); Equal @($b.Moments).Count 1; $h = @($b.Held | Where-Object { $_.kind -eq 'talk' }); Equal $h.Count 1
    if ($h[0].why -notmatch 'no song plays in it' -or $h[0].why -notmatch 'before the first song') { throw $h[0].why }; if ($null -ne $h[0].attachedTo) { throw 'it was attached to a clip' } }
Check 'talk nominated on its own soon after a song becomes the CLOSE of that song''s clip, and the talk between is cut' {
    $b = Get-ReactionMoments $script:uM $null 200 45 @([pscustomobject]@{ PeakSec = 112; Why = 'talk' }); Equal @($b.Moments).Count 1; $m = @($b.Moments)[0]; $h = @($b.Held); Equal $h.Count 1; Equal $h[0].attachedTo 1
    if ($h[0].why -notmatch 'not a clip of its own' -or $h[0].why -notmatch 'kept as the close') { throw $h[0].why }; Equal $m.close.words 'Best song on the album.'; Equal @($m.pieces).Count 3; Equal @($m.pieces)[-1].what 'your words (the close)'
    if (@($m.cuts | Where-Object { $_.kind -eq 'between' }).Count -ne 1) { throw 'the talk between was not cut' }; if ($m.after.endsOn -notmatch 'the close, "album\."') { throw $m.after.endsOn }; Equal @($m.attached).Count 1 }
Check 'talk long after the song is held back and NOT attached: saying it is about that song would be a guess' { $b = Get-ReactionMoments $script:uM $null 200 45 @([pscustomobject]@{ PeakSec = 181; Why = 'talk' }); $h = @($b.Held); Equal $h.Count 1; if ($h[0].why -notmatch 'too long after') { throw $h[0].why }; if ($null -ne $h[0].attachedTo) { throw 'it was attached' }; Equal @(@($b.Moments)[0].pieces).Count 2 }
Check 'a loud moment over the song is held back when what follows cannot be told from the song (one mixed sound track)' {
    $lv = New-Object double[] 200; for ($i = 0; $i -lt 200; $i++) { $lv[$i] = -30.0 }; $lv[50] = -18.0
    $b = Get-ReactionMoments $script:uM $lv 200 45; Equal @($b.Moments).Count 1; $h = @($b.Held); Equal $h.Count 1; Equal $h[0].kind 'during'; if ($h[0].why -notmatch 'one mixed sound track' -or $h[0].why -notmatch 'not a clip of its own') { throw $h[0].why }
    if (-not @($b.Notes | Where-Object { $_ -match 'whether it is loud or quiet' }).Count) { throw 'the notes do not say quiet moments are nominated too' } }
Check 'a loud moment that is already inside a clip is noted on that clip, not held back' { $b = Get-ReactionMoments $script:uM $null 200 45 @([pscustomobject]@{ PeakSec = 96; Why = 'loud' }); Equal @($b.Held).Count 0; if (-not @(@($b.Moments)[0].notes | Where-Object { $_ -match 'already inside this clip' }).Count) { throw 'no note' } }
Check 'with the microphone on its own track, words said over the song nominate a moment, loud or not' {
    $over = @(New-MomentWords 50.0 'that guitar is so good right there I love how it builds up slowly and then drops.'); $u = New-MomentU $afterM @() 'mic' $over
    $b = Get-ReactionMoments $u $null 200 45; $d = @($b.Moments | Where-Object { $_.kind -eq 'during' }); Equal $d.Count 1; if ($d[0].nominatedBy -notmatch 'loud or not') { throw $d[0].nominatedBy }
    Equal $d[0].songSpan.end 50; if ($d[0].after.words -notmatch '^that guitar' -or $d[0].after.words -notmatch 'drops\.$') { throw $d[0].after.words }; Equal @($b.Moments | Where-Object { $_.kind -eq 'after' }).Count 1 }
Check 'a moment with too little said after it is held back: the song would be the bigger part' { $b = Get-ReactionMoments (New-MomentU @(New-MomentWords 100.4 'Wow so good.')) $null 200 45; Equal @($b.Moments).Count 0; if ($b.Held[0].why -notmatch 'too little is said') { throw $b.Held[0].why } }
Check 'what the plain rules cannot know is left "not written", never made up' { Equal $script:m1.reaction.what 'not written'; Equal $script:m1.headline ''; Equal $script:m1.headlineBy 'not written'; Equal $script:m1.standsAloneBy 'measured'; Equal $script:m1.firstThreeSeconds.by 'measured' }
Check 'when the words were not heard the moment says so: a set length, and no sentence end is claimed' {
    $u = New-MomentU @(); $u.transcript.words = @(); $u.transcript.phrases = @(); $b = Get-ReactionMoments $u $null 200 45; $m = @($b.Moments)[0]; Equal $m.wordsKnown 'False'; Equal $m.after.endsOnSentence 'False'
    if ($m.after.endsOn -notmatch 'a set length \(45 s\)') { throw $m.after.endsOn }; Equal "$((Get-MomentEnvelope $m).start) $((Get-MomentEnvelope $m).length)" '66 45'; Equal $m.standsAlone 'not written'; if (-not @($m.notes | Where-Object { $_ -match 'not heard' }).Count) { throw 'no note says why' } }
function New-TestLevels($m, [double]$from, [double]$to, [double]$talk = -20.0, [double]$gap = -60.0) { $n = [int](($to - $from) / 0.01); $lv = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $lv[$i] = $gap }; foreach ($w in @($m.talkWords)) { for ($i = [int](($w.s - $from) / 0.01); $i -le [int](($w.e - $from) / 0.01) -and $i -lt $n; $i++) { $lv[$i] = $talk } }; return , $lv }
Check 'every cut is put on a quiet point, as the sound says, and the result says so' {
    $m = @((Get-ReactionMoments $script:uM $null 200 45).Moments)[0]; $lv = New-TestLevels $m 90 115; [void](Set-MomentCutPoints $m $lv 90)
    Equal $m.cutsOnSound 0; Equal @($m.cuts)[0].quiet 'True'; Equal @($m.pieces).Count 2; Equal @($m.cuts)[0].start @($m.pieces)[0].end; Equal @($m.cuts)[0].end @($m.pieces)[1].start; Equal $m.after.endQuiet 'True' }
Check 'a cut that cannot be put on a quiet point is counted and said: the join needs a listen' {
    $m = @((Get-ReactionMoments $script:uM $null 200 45).Moments)[0]; $lv = New-TestLevels $m 90 115 -20.0 -21.0; [void](Set-MomentCutPoints $m $lv 90)
    if ($m.cutsOnSound -lt 1) { throw 'no cut was said to land on sound' }; if (-not @($m.notes | Where-Object { $_ -match 'Listen to' }).Count) { throw 'the notes do not say to listen' } }
Check 'a pause with a sound in it (a laugh, a breath) is NOT cut: it may be the reaction' {
    $a1 = @(New-MomentWords 100.4 'Wow that was amazing honestly.') + @(New-MomentWords 102.3 'I did not expect that at all') + @(New-MomentWords 106.2 'and the ending really got me.')
    $m = @((Get-ReactionMoments (New-MomentU $a1) $null 200 45).Moments)[0]; Equal @($m.cuts).Count 1; $lv = New-TestLevels $m 90 115; for ($i = [int]((104.8 - 90) / 0.01); $i -lt [int]((106.1 - 90) / 0.01); $i++) { $lv[$i] = -24.0 }
    [void](Set-MomentCutPoints $m $lv 90); Equal @($m.cuts).Count 0; Equal @($m.pieces).Count 1; if (-not @($m.notes | Where-Object { $_ -match 'was NOT cut: something is heard in it' }).Count) { throw 'the notes do not say why' } }
Check 'the moment is written into clips.json in plain fields, with who decided and that nobody listened' {
    $j = (ConvertTo-MomentNote $script:m1) | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    foreach ($k in 'songSpan', 'reaction', 'after', 'standsAlone', 'firstThreeSeconds', 'headline', 'headlineBy', 'pieces', 'cuts', 'attached', 'decidedBy', 'length', 'songShare', 'nobodyListened') { if (-not $j.PSObject.Properties[$k]) { throw "no $k" } }
    foreach ($k in 'edges', 'talkWords', 'envelope') { if ($j.PSObject.Properties[$k]) { throw "working data ($k) was written" } }; Equal @($j.pieces).Count 2; if ($j.nobodyListened -notmatch 'Nobody has listened') { throw $j.nobodyListened } }
Check 'the found clip runs from the first piece to the last, and the clip maker gets the pieces on that clip''s own clock' {
    $en = Get-MomentEnvelope $script:m1; Equal $en.start 79; if ($en.start + $en.length -lt @($script:m1.pieces)[-1].end) { throw 'the last piece is outside the found clip' }
    $pc = @(Get-MomentPiecesInClip ([pscustomobject]@{ moment = (ConvertTo-MomentNote $script:m1) }) 79 $en.length); Equal $pc.Count 2; Equal ([Math]::Round($pc[0].A, 2)) 0.9; Equal ([Math]::Round($pc[1].A, 2)) ([Math]::Round(@($script:m1.pieces)[1].start - 79, 2)) }
Check 'the finder makes moments, holds the rest back, and writes both down (and the clip maker cuts to the pieces)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); foreach ($need in 'Get-ReactionMoments \$und \$db', 'Set-MomentCutPoints \$mo', 'NotePropertyName moment ', 'NotePropertyName heldBack ', 'Save-MomentsFile \$outDir', 'Invoke-MomentJudge \$rec\.FullName') { if ($t -notmatch $need) { throw "Find-Highlights.ps1 no longer has: $need" } }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); foreach ($need in 'Get-MomentPiecesInClip \$rx\.Meta', '\$script:mCuts \+= ', 'afade=t=in', 'afade=t=out', 'concat=n=') { if ($t -notmatch $need) { throw "Convert-Clip.ps1 no longer has: $need" } } }

Write-Output 'Step 9: the AI judge for moments (made-up answers; the request is written to a file and not sent):'
$realSetM = $script:SettingsFile; $script:SettingsFile = Join-Path $tmp 'kind-m.json'; [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction","topic":""}')
try {
    $script:briefM = Get-MomentBrief
    Check 'the judge''s brief carries the owner''s standard, the three parts and the rules it may not bend' { foreach ($need in 'doesnt even show what were reacting to', 'THE SONG PART', 'THE REACTION WHILE IT PLAYS', 'WHAT IS SAID AFTER IT LANDS', 'A moment with no song part is not a clip', 'points at talk the viewer never saw', 'about 75 percent song', 'Quiet moments count as much as loud ones', 'three to six words', 'Never a line of the song', 'candidate 0') { if ($script:briefM -notmatch [regex]::Escape($need)) { throw "the brief does not say: $need" } } }
    Check 'both routes to the AI (the Claude login and the API) are given that one brief, through one sender' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Claude-Picker.ps1')); Equal (([regex]::Matches($t, '\$system = Get-MomentBrief')).Count) 1; Equal (([regex]::Matches($t, 'function Send-JudgeRequest')).Count) 1
        Equal (([regex]::Matches($t, "\`$answer = Send-JudgeRequest \`$system \`$schema")).Count) 1; Equal (([regex]::Matches($t, "\`$result = Send-JudgeRequest \`$system \`$schema")).Count) 1; Equal (([regex]::Matches($t, 'api\.anthropic\.com')).Count) 1 }
    Check 'the judge is given the whole understanding and the moments the rules found (the API route, not sent)' { if (-not $ffT) { Skip 'the judge''s request: it is built from stills, and ffmpeg is not on this machine'; return }
        $req = Join-Path $tmp 'moment-request.json'; $oldKey = $env:ANTHROPIC_API_KEY; $oldDry = $env:CLIP_CLAUDE_DRYRUN; $env:ANTHROPIC_API_KEY = 'made-up-key-for-the-test'; $env:CLIP_CLAUDE_DRYRUN = $req
        try { $r = Invoke-MomentJudge (Join-Path $tmp 'no-such-recording.mp4') $script:uM $script:bM 200 (Join-Path $tmp 'judge-m.log') 45; if ($null -ne $r) { throw 'something came back from a request that was never sent' } } finally { $env:ANTHROPIC_API_KEY = $oldKey; $env:CLIP_CLAUDE_DRYRUN = $oldDry }
        $j = Get-Content $req -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.system -notmatch 'A moment with no song part is not a clip') { throw 'the brief sent is not the moments brief' }
        $said = (@($j.messages[0].content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n")
        foreach ($need in '== Song 1: "Test Song" by Some Artist ==', 'It plays from 30.0 to 100.0', '(song playing', 'Candidate 1: song 1. Song part 79.9 to 100.0', 'never saw') { if ($said -notmatch [regex]::Escape($need)) { throw "the page does not say: $need" } }
        if (-not $j.output_config.format.schema.properties.moments) { throw 'the answer is not asked for as a list of moments' } }
    $ansA = [pscustomobject]@{ moments = @([pscustomobject]@{ candidate = 1; keep = $true; why_held = ''; song = 1; song_start = 80.0; song_end = 100.0; during = 'They nod along and one of them laughs.'; after_start = 100.4; after_end = 104.0; cuts = @(); stands_alone = 'The chorus plays, then the verdict on it.'; first_three_seconds = 'Both faces as the last chorus starts.'; headline = 'The last chorus got them'; score = 8 }) }
    $script:rA = $null
    Check 'the judge''s answer fills what the rules could not: the reaction, why it stands alone, the first three seconds, a headline' {
        $script:rA = ConvertFrom-MomentAnswer $script:uM (Get-ReactionMoments $script:uM $null 200 45) $ansA 45; Equal @($script:rA.Moments).Count 1; $m = @($script:rA.Moments)[0]; Equal $m.decidedBy 'the AI'
        Equal $m.reaction.what 'They nod along and one of them laughs.'; Equal $m.reaction.by 'the AI'; Equal $m.standsAlone 'The chorus plays, then the verdict on it.'; Equal $m.standsAloneBy 'the AI'; Equal $m.firstThreeSeconds.sees 'Both faces as the last chorus starts.'; Equal $m.headline 'The last chorus got them'; Equal $m.headlineBy 'the AI'; Equal $m.score 8 }
    Check 'and it is held to the same rules: an end inside a sentence moves to the sentence end, the song is cut back, the pointing line still goes' {
        $m = @($script:rA.Moments)[0]; if ($m.after.words -notmatch 'really got me\.$') { throw "it ends on: $($m.after.words)" }; if (-not @($m.notes | Where-Object { $_ -match 'fell inside a sentence' }).Count) { throw 'no note says the end was moved' }
        Equal $m.songSpan.start 80; if (@($m.notes | Where-Object { $_ -match 'never the bigger part' }).Count) { throw 'the old rule cut back the song part the AI asked for' }
        if ($m.after.words -match 'like you said') { throw 'the line that points back was kept because the AI kept it' } }
    Check 'a moment the AI keeps with no song in it is held back all the same' {
        $ans = [pscustomobject]@{ moments = @([pscustomobject]@{ candidate = 0; keep = $true; why_held = ''; song = 1; song_start = 150.0; song_end = 170.0; during = ''; after_start = 171.0; after_end = 180.0; cuts = @(); stands_alone = ''; first_three_seconds = ''; headline = ''; score = 9 }, [pscustomobject]@{ candidate = 0; keep = $true; why_held = ''; song = 0; song_start = $null; song_end = $null; during = ''; after_start = 140.0; after_end = 143.0; cuts = @(); stands_alone = ''; first_three_seconds = ''; headline = ''; score = 9 }) }
        $r = ConvertFrom-MomentAnswer $script:uM (Get-ReactionMoments $script:uM $null 200 45) $ans 45; $h = @($r.Held); Equal $h.Count 2; if ($h[0].why -notmatch 'not a stretch where the song plays') { throw $h[0].why }; if ($h[1].why -notmatch 'no song part') { throw $h[1].why }; Equal @($r.Moments).Count 1 }
    Check 'a quiet moment over the song that the AI names is kept on its word, and the clip says that was a judgement' {
        $u = New-MomentU $afterM $null 'mixed' @(New-MomentWords 50.0 'that guitar is so good right there I love how it builds up slowly and then drops.')
        $ans = [pscustomobject]@{ moments = @([pscustomobject]@{ candidate = 0; keep = $true; why_held = ''; song = 1; song_start = 38.0; song_end = 50.0; during = 'One of them points at the speaker.'; after_start = 50.0; after_end = 56.0; cuts = @(); stands_alone = 'x'; first_three_seconds = 'y'; headline = ''; score = 7 }) }
        $r = ConvertFrom-MomentAnswer $u (Get-ReactionMoments $u $null 200 45) $ans 45; $d = @($r.Moments | Where-Object { $_.decidedBy -eq 'the AI' }); Equal $d.Count 1; if ($d[0].after.words -notmatch '^that guitar' -or $d[0].after.words -notmatch 'drops\.$') { throw $d[0].after.words }
        if ($d[0].songSpan.end -gt 50.01 -or $d[0].songSpan.start -lt 38) { throw "song part $($d[0].songSpan.start) to $($d[0].songSpan.end)" }; if (-not @($d[0].notes | Where-Object { $_ -match 'a judgement, not something measured' }).Count) { throw 'the clip does not say it was taken on the AI''s word' }
        Equal @((Get-ReactionMoments $u $null 200 45).Moments | Where-Object { $_.kind -eq 'during' }).Count 0 }
    Check 'a headline that is a line of the song, or not three to six words, is not used' {
        foreach ($pair in @(@('la la love is here tonight', 'a line of the song'), @('So good', 'three to six'), @('The chorus that changed everything...', 'cut off with dots'))) {
            $ans = $ansA | ConvertTo-Json -Depth 6 | ConvertFrom-Json; $ans.moments[0].headline = $pair[0]; $m = @((ConvertFrom-MomentAnswer $script:uM (Get-ReactionMoments $script:uM $null 200 45) $ans 45).Moments)[0]
            Equal $m.headline ''; Equal $m.headlineBy 'not written'; if (-not @($m.notes | Where-Object { $_ -match $pair[1] }).Count) { throw "no note says why `"$($pair[0])`" was not used" } } }
    Check 'a moment the AI holds back is held back with its reason; one it says nothing about stays as the rules made it' {
        $ans = $ansA | ConvertTo-Json -Depth 6 | ConvertFrom-Json; $ans.moments[0].keep = $false; $ans.moments[0].why_held = 'Flat talk that says nothing about the song.'
        $r = ConvertFrom-MomentAnswer $script:uM (Get-ReactionMoments $script:uM $null 200 45) $ans 45; Equal @($r.Moments).Count 0; Equal $r.Held[0].decidedBy 'the AI'; if ($r.Held[0].why -notmatch 'The AI held it back: Flat talk') { throw $r.Held[0].why }
        $r = ConvertFrom-MomentAnswer $script:uM (Get-ReactionMoments $script:uM $null 200 45) ([pscustomobject]@{ moments = @() }) 45; Equal @($r.Moments).Count 1; Equal @($r.Moments)[0].decidedBy 'measured'; if (-not @(@($r.Moments)[0].notes | Where-Object { $_ -match 'gave no answer' }).Count) { throw 'no note' } }
} finally { $script:SettingsFile = $realSetM }

# Step 11 of the clip plan: a check on every finished clip before it is shown as made (Check-Clip.ps1). Small made-up
# clips in the temp folder, each with one known fault. Nothing here listens: the checks measure the finished file.
Write-Output 'Step 11: a check on every clip (pure parts):'
$mapT = [pscustomobject]@{ s0 = 2.0; e = 30.0; T0 = 3.0; open = 20.0; cuts = @([pscustomobject]@{ from = 10.0; to = 12.0 }, [pscustomobject]@{ from = 20.0; to = 25.0 }) }
Check 'a second of the finished clip is traced back to the found clip, through the opening and every cut' { Equal (ConvertTo-FoundTime $mapT 1.0) 21; Equal (ConvertTo-FoundTime $mapT 3.0) 2; Equal (ConvertTo-FoundTime $mapT 10.0) 9; Equal (ConvertTo-FoundTime $mapT 12.0) 13; Equal (ConvertTo-FoundTime $mapT 20.0) 26; if ($null -ne (ConvertTo-FoundTime $null 1.0)) { throw 'a time was made up with no map' } }
Check 'and the other way: a second that was cut out is nowhere in the finished clip' { Equal (ConvertTo-FinishedTime $mapT 9.0) 10; Equal (ConvertTo-FinishedTime $mapT 13.0) 12; Equal (ConvertTo-FinishedTime $mapT 26.0) 20; if ($null -ne (ConvertTo-FinishedTime $mapT 11.0)) { throw 'a cut second was placed' }; if ($null -ne (ConvertTo-FinishedTime $mapT 31.0)) { throw 'a second after the end was placed' } }
Check 'the stretches a finished clip shows add up to its length' { $s = @(Get-ShownStretches $mapT); Equal $s.Count 4; Equal "$($s[0].A)-$($s[0].B) at $($s[0].At)" '20-23 at 0'; Equal "$($s[1].A)-$($s[1].B) at $($s[1].At)" '2-10 at 3'; Equal "$($s[3].A)-$($s[3].B) at $($s[3].At)" '25-30 at 19'; Equal (($s | ForEach-Object { $_.B - $_.A } | Measure-Object -Sum).Sum) 24 }
Check 'Made clips marks a clip that failed its check "Needs a look" with the reasons, and marks nothing on one that passed' {
    $bad = [pscustomobject]@{ check_fill = [pscustomobject]@{ result = 'needs a look'; reasons = @('Loudness: The sound level is off.', 'The headline: not checked (x)'); checks = @(1, 2, 3) } }; $c = Get-ClipCheckMark $bad 'fill'; Equal $c.Mark 'Needs a look'; if ($c.Tip -notmatch 'Loudness: The sound level is off' -or $c.Tip -match 'Nobody has listened') { throw $c.Tip }; if ($c.Said -notmatch 'NEEDS A LOOK before posting') { throw $c.Said }
    $ok = [pscustomobject]@{ check_fill = [pscustomobject]@{ result = 'passed'; reasons = @(); checks = @(1, 2, 3) } }; $c = Get-ClipCheckMark $ok 'fill'; Equal $c.Mark ''; if ($c.Said -notmatch 'passed all 3 checks' -or $c.Said -match 'Nobody has listened') { throw $c.Said }; Equal (Get-ClipCheckMark ([pscustomobject]@{ clip = 'x' }) 'fill').Mark ''
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Library.ps1')); if ($t -notmatch 'Get-ClipCheckMark \$meta' -or $t -notmatch '\$m\.Check\.Mark' -or $t -notmatch '\$m\.Check\.Said') { throw 'Made clips does not show the mark' } }
Check 'the clip maker checks every finished version after its sound is levelled, and never passes one whose check could not run' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); Equal (([regex]::Matches($t, '(?m)^\s*Invoke-FinishedCheck \$out ')).Count) 2; if ($t -notmatch 'Test-FinishedClip \$file') { throw 'the check is not run' }
    if ($t -notmatch 'the check could not be run \(\$\(\$_\.Exception\.Message\)\), so this clip is NOT passed as clean') { throw 'a check that cannot run is not said' }; if ($t -notmatch "result = 'needs a look'; said = `"The check could not be run") { throw 'a check that cannot run does not mark the clip' } }
if (-not $ffT -or -not (Test-Path $probeT)) { Skip 'checking made-up finished clips (loudness, black and frozen stretches, lengths, the song heard, the sentence end): ffmpeg and ffprobe were not found on this PC' }
else {
    Write-Output 'Step 11: a check on every clip (made-up finished clips, each with a known fault; allow a quarter of a minute):'
    $chk = Join-Path $tmp 'check'
    function New-CheckClip([string]$name, [string]$video, [string]$audio, $meta = $null, $u = $null, [string[]]$more = @()) {
        $d = Join-Path $chk $name; $fm = Join-Path $d 'Formatted'; New-Item -ItemType Directory -Force $fm | Out-Null; $base = "$name highlight 01 at 0-01-40"; $f = Join-Path $fm "$base fill 9x16.mp4"
        $a = @('-f', 'lavfi', '-i', $video); if ($audio) { $a += @('-f', 'lavfi', '-i', $audio) }
        Run-Ff ($a + $more + @('-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p') + $(if ($audio) { @('-c:a', 'aac', '-b:a', '160k', '-ac', '2') } else { @() }) + @($f))
        Set-CheckNotes $f $meta $u; return $f }
    function Set-CheckNotes([string]$f, $meta, $u) {
        $d = Split-Path (Split-Path $f -Parent) -Parent; $base = [IO.Path]::GetFileNameWithoutExtension($f) -replace ' fill 9x16$', ''
        if ($meta) { $m = $meta | ConvertTo-Json -Depth 8 | ConvertFrom-Json; $m | Add-Member -NotePropertyName clip -NotePropertyValue $base -Force; [IO.File]::WriteAllText((Join-Path $d 'clips.json'), (ConvertTo-Json @($m) -Depth 8)) } else { Remove-Item (Join-Path $d 'clips.json') -Force -ErrorAction SilentlyContinue }
        if ($u) { [IO.File]::WriteAllText((Join-Path $d 'understanding.json'), ($u | ConvertTo-Json -Depth 9)) } else { Remove-Item (Join-Path $d 'understanding.json') -Force -ErrorAction SilentlyContinue } }
    function Get-CheckOf($res, [string]$id) { $c = @($res.checks | Where-Object { $_.id -eq $id }); if ($c.Count -ne 1) { throw "the result has $($c.Count) checks called $id" }; return $c[0] }
    $drawnNone = [pscustomobject]@{ captions = @(); captionsFrom = 'none'; headline = $null; bar = $null; ending = ''; faces = $false; people = 0 }
    $plainMeta = [pscustomobject]@{ map_fill = [pscustomobject]@{ s0 = 0; e = 6; T0 = 0; cuts = @(); open = $null }; drawn_fill = $drawnNone }
    $script:okClip = $null; $script:okRes = $null
    Check 'a clean clip passes every check that applies to it, and the result is written with the clip' {
        $script:okClip = New-CheckClip 'clean' 'testsrc=s=270x480:r=30:d=6' 'sine=f=300:r=48000:d=6' $plainMeta; $l = Set-ClipLoudness $script:okClip; if (-not $l.Changed) { throw "the made-up clip could not be levelled: $($l.Said)" }
        $script:okRes = Test-FinishedClip $script:okClip; Equal $script:okRes.result 'passed'; if (@($script:okRes.checks | Where-Object { $_.result -ne 'pass' }).Count) { throw 'a check did not pass' }; Equal @($script:okRes.checks).Count 7
        $e = @((Get-Content (Join-Path $chk 'clean\clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; Equal $e.check_fill.result 'passed'; Equal @($e.check_fill.checks).Count 7; Equal (@(Get-ChildItem (Join-Path $chk 'clean\Formatted') -Filter *.jpg).Count) 0 }
    Check 'the result says plainly that nobody has listened, and which checks were not run on a clip that is not a reaction' { Equal $script:okRes.listened 'False'; if ($script:okRes.nobodyListened -notmatch 'Nobody has listened' -or $script:okRes.nobodyListened -notmatch 'cannot hear a bad join') { throw $script:okRes.nobodyListened }; if ($script:okRes.said -notmatch 'Nobody has listened') { throw $script:okRes.said }; if (@($script:okRes.notRun).Count -ne 1 -or $script:okRes.notRun[0] -notmatch 'for Reactions clips') { throw 'it does not say which checks were not run' } }
    Check 'every check carries the value it measured' { foreach ($pair in @(@('loudness', '^-1[34]\.\d LUFS, loudest instant -\d+\.\d dBTP$'), @('picture-sound', '^picture 6\.\d+ s, sound \d\.\d+ s: 0\.0\d\d s apart'), @('first-frame', '^brightness \d+ of 255$'), @('black-frozen', '^none$'))) { $c = Get-CheckOf $script:okRes $pair[0]; if ($c.value -notmatch $pair[1]) { throw "$($pair[0]) says: $($c.value)" } } }
    Check 'a clip at -15.6 LUFS FAILS the loudness check and is marked "needs a look" (it used to be shown as made)' {
        $f = Join-Path (Join-Path $chk 'quiet\Formatted') 'quiet highlight 01 at 0-01-40 fill 9x16.mp4'; New-Item -ItemType Directory -Force (Split-Path $f -Parent) | Out-Null; Run-Ff @('-i', $script:okClip, '-c:v', 'copy', '-af', 'volume=-1.6dB', '-c:a', 'aac', '-b:a', '160k', $f); Set-CheckNotes $f $plainMeta $null
        $r = Test-FinishedClip $f; Equal $r.result 'needs a look'; $c = Get-CheckOf $r 'loudness'; Equal $c.result 'fail'; if ($c.value -notmatch '^-15\.[4-8] LUFS') { throw $c.value }; if ($c.said -notmatch 'away from -14 LUFS') { throw $c.said }; if (@($r.reasons).Count -ne 1 -or $r.reasons[0] -notmatch '^Loudness: ') { throw ($r.reasons -join ' | ') }
        Equal (Get-ClipCheckMark (@((Get-Content (Join-Path $chk 'quiet\clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]) 'fill').Mark 'Needs a look' }
    Check 'one that is 0.6 under still passes: within 1 of -14 is the rule' { $f = Join-Path (Join-Path $chk 'near\Formatted') 'near highlight 01 at 0-01-40 fill 9x16.mp4'; New-Item -ItemType Directory -Force (Split-Path $f -Parent) | Out-Null; Run-Ff @('-i', $script:okClip, '-c:v', 'copy', '-af', 'volume=-0.6dB', '-c:a', 'aac', '-b:a', '160k', $f); Set-CheckNotes $f $plainMeta $null; Equal (Get-CheckOf (Test-FinishedClip $f -NoSave) 'loudness').result 'pass' }
    $script:badRes = $null; $script:badClip = $null
    Check 'a black first frame fails, and the frame that failed is saved beside the clip' {
        # black for the first second, the picture stands still from 3 s on, clicks push the loudest instant to the top, and the sound stops half a second early
        $script:badClip = New-CheckClip 'faults' 'testsrc=s=270x480:r=30:d=3,tpad=stop_mode=clone:stop_duration=3,drawbox=c=black:t=fill:enable=''lt(t,1)''' "sine=f=300:r=48000:d=5.5,volume='if(lt(mod(t,1),0.004),30,1)':eval=frame" $plainMeta
        $script:badRes = Test-FinishedClip $script:badClip; Equal $script:badRes.result 'needs a look'; $c = Get-CheckOf $script:badRes 'first-frame'; Equal $c.result 'fail'; if ($c.said -notmatch 'black') { throw $c.said }
        Equal $c.frame 'faults highlight 01 at 0-01-40 fill 9x16 check first-frame.jpg'; $jpg = Join-Path (Split-Path $script:badClip -Parent) $c.frame; if (-not (Test-Path -LiteralPath $jpg) -or (Get-Item -LiteralPath $jpg).Length -lt 500) { throw 'the frame was not saved beside the clip' } }
    Check 'a black stretch and a frozen stretch fail, each with where it is' { $c = Get-CheckOf $script:badRes 'black-frozen'; Equal $c.result 'fail'; if ($c.value -notmatch 'black from 0\.0 s to 1\.0 s') { throw $c.value }; if ($c.value -notmatch 'frozen from [23]\.\d s to [56]\.\d s') { throw $c.value }; if (-not $c.frame) { throw 'no frame was saved' } }
    Check 'a loudest instant over -1.0 dBTP fails' { $c = Get-CheckOf $script:badRes 'loudness'; Equal $c.result 'fail'; if ($c.said -notmatch 'loudest instant is over -1\.0 dBTP') { throw "$($c.value): $($c.said)" } }
    Check 'picture and sound of different lengths fail (more than a frame and a half apart)' { $c = Get-CheckOf $script:badRes 'picture-sound'; Equal $c.result 'fail'; if ($c.value -notmatch '0\.[45]\d\d s apart \(a frame and a half is 0\.050 s\)') { throw $c.value } }
    Check 'a made clip that fails is not passed off as ready: its reasons are with it, and the frames are cleared when it is checked again' {
        $e = @((Get-Content (Join-Path $chk 'faults\clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; Equal $e.check_fill.result 'needs a look'; if (@($e.check_fill.reasons).Count -lt 4) { throw "only $(@($e.check_fill.reasons).Count) reasons" }
        $n1 = @(Get-ChildItem (Split-Path $script:badClip -Parent) -Filter *.jpg).Count; [void](Test-FinishedClip $script:badClip); Equal @(Get-ChildItem (Split-Path $script:badClip -Parent) -Filter *.jpg).Count $n1 }
    # A Reactions clip: 26 seconds. A "song" (three steady tones) for the first 12, then talk-like bursts, then silence for the
    # last 0.4. The understanding beside it says the song plays from 100 to 112 of the recording and gives the words after.
    $rxWords = @(New-MomentWords 112.4 'Okay so here is the thing about that song') + @(New-MomentWords 122.0 'Honestly that was truly') + @([pscustomobject]@{ s = 124.3; e = 125.3; w = 'outstanding.'; song = 0 }) + @(New-MomentWords 127.0 'And then we moved on.')
    function New-CheckU([double]$songFrom = 100.0, [double]$songTo = 112.0, $words = $rxWords) {
        $song = [pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Some Artist'; album = ''; titleHow = 'read'; length = 200; parts = @([pscustomobject]@{ start = $songFrom; end = $songTo; from = 0; to = ($songTo - $songFrom); how = 'read' }); player = $null; lyrics = $null; lyricsSeen = @([pscustomobject]@{ at = 105; lines = @('la la love is here tonight') }) }
        $tr = Add-SongMarks ([pscustomobject]@{ how = 'measured'; ear = 'made up'; track = 'mixed'; wordTimes = $true; words = @($words | ForEach-Object { [pscustomobject]@{ s = $_.s; e = $_.e; w = $_.w; song = 0 } }); phrases = @(); note = '' }) @($song)
        return [pscustomobject]@{ version = 1; songs = @($song); talk = @(); people = [pscustomobject]@{ count = 0; seats = @() }; transcript = $tr } }
    function New-CheckMeta([double]$s0 = 0.0, [double]$e = 26.0, $drawn = $drawnNone) { return [pscustomobject]@{ recStart = 100.0; recLength = 26.0; song = [pscustomobject]@{ id = 1 }; map_fill = [pscustomobject]@{ s0 = $s0; e = $e; T0 = 0; cuts = @(); open = $null }; drawn_fill = $drawn } }
    $rxSound = "aevalsrc='if(lt(t,12),0.2*sin(2*PI*220*t)+0.2*sin(2*PI*330*t)+0.1*sin(2*PI*110*t),if(lt(t,25.6),(random(0)*2-1)*0.3*if(lt(mod(t,0.6),0.35),1,0.02),0))':s=48000:d=26"
    $script:rxClip = $null; $script:rxRes = $null
    Check 'a Reactions clip is held to the song: it is in the clip by the recording''s clock AND heard as music in the finished file' {
        $script:rxClip = New-CheckClip 'react' 'testsrc=s=270x480:r=30:d=26' $rxSound (New-CheckMeta) (New-CheckU 100 118); $script:rxRes = Test-FinishedClip $script:rxClip -NoSave; Equal @($script:rxRes.checks).Count 14
        $c = Get-CheckOf $script:rxRes 'song-heard'; Equal $c.result 'pass'; if ($c.value -notmatch '^18\.0 s of the song in a clip of 26\.\d s \(69 ?%\); music heard by sound in \d+ of \d+ seconds looked at') { throw $c.value } }
    Check 'it ends where a sentence ends: after a full stop, with the sound stopped' { $c = Get-CheckOf $script:rxRes 'sentence-end'; Equal $c.result 'pass'; if ($c.value -notmatch 'the last word is "outstanding\.", ending 0\.7 s before the clip does; the last tenth of a second is \d\d dB under the talk') { throw $c.value } }
    Check 'no face while the song plays, and none on the first frame, both FAIL on a Reactions clip (the made-up picture has nobody in it)' { foreach ($id in 'reaction-shown', 'first-frame') { $c = Get-CheckOf $script:rxRes $id; if ($c.result -eq 'pass') { throw "$id passed with nobody in the picture" }; if ($c.result -eq 'fail' -and -not $c.frame) { throw "$id failed and names no frame" } }; Equal $script:rxRes.result 'needs a look' }
    Check 'a clip that stops in the middle of a sentence fails' { Set-CheckNotes $script:rxClip (New-CheckMeta 0 23.0) (New-CheckU); $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'sentence-end'; Equal $c.result 'fail'; if ($c.said -notmatch 'middle of a sentence') { throw "$($c.value): $($c.said)" } }
    Check 'a clip whose end cuts into a word fails' { Set-CheckNotes $script:rxClip (New-CheckMeta 0 24.8) (New-CheckU); $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'sentence-end'; Equal $c.result 'fail'; if ($c.value -notmatch 'inside the word "outstanding\."') { throw "$($c.value): $($c.said)" } }
    Check 'a Reactions clip with no song in it fails: it does not show what is being reacted to' { Set-CheckNotes $script:rxClip (New-CheckMeta 13 26) (New-CheckU); $r = Test-FinishedClip $script:rxClip -NoSave; $c = Get-CheckOf $r 'song-heard'; Equal $c.result 'fail'; if ($c.said -notmatch 'The song is not in this clip') { throw $c.said }; Equal (Get-CheckOf $r 'reaction-shown').result 'fail' }
    Check 'a clip that is nearly all song fails the 75/25 band (it used to fail any clip where the song was the bigger part)' { Set-CheckNotes $script:rxClip (New-CheckMeta) (New-CheckU 100 125); $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'song-heard'; Equal $c.result 'fail'; if ($c.said -notmatch '^Too much song') { throw $c.said } }
    Check 'a "song" that cannot be heard as music in the finished clip fails: the clock alone is not taken on trust' { Set-CheckNotes $script:rxClip (New-CheckMeta) (New-CheckU 107 125 @($rxWords | Where-Object { $_.s -gt 125.5 })); $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'song-heard'; Equal $c.result 'fail'; if ($c.said -notmatch 'could not be heard as music') { throw "$($c.value): $($c.said)" } }
    Check 'a caption that is up where none of the creator''s own words were heard fails; one on their words passes' {
        $d = [pscustomobject]@{ captions = @([pscustomobject]@{ s = 5.0; e = 6.0; text = 'la la love' }); captionsFrom = 'your own words, from what was understood of the recording'; headline = $null; bar = $null; ending = ''; faces = $false; people = 0 }
        Set-CheckNotes $script:rxClip (New-CheckMeta 0 26 $d) (New-CheckU); $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'captions-yours'; Equal $c.result 'fail'; if ($c.said -notmatch 'none of your own words were heard: "la la love"') { throw $c.said }
        $d.captions = @([pscustomobject]@{ s = 12.5; e = 13.5; text = 'Okay so here' }); Set-CheckNotes $script:rxClip (New-CheckMeta 0 26 $d) (New-CheckU); Equal (Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'captions-yours').result 'pass' }
    Check 'a headline that is a line of the song fails' { $d = [pscustomobject]@{ captions = @(); captionsFrom = 'none'; headline = [pscustomobject]@{ text = 'La la love is here tonight'; seconds = 3.5 }; bar = $null; ending = ''; faces = $false; people = 0 }
        Set-CheckNotes $script:rxClip (New-CheckMeta 0 26 $d) (New-CheckU); $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'headline'; Equal $c.result 'fail'; if ($c.said -notmatch 'a line of the song') { throw $c.said } }
    Check 'EVERY CHECK FAILS CLOSED: with its data missing it says "not checked", and the clip is not passed as clean' {
        Set-CheckNotes $script:rxClip ([pscustomobject]@{ recStart = 100.0 }) (New-CheckU); $r = Test-FinishedClip $script:rxClip -NoSave; Equal $r.result 'needs a look'
        foreach ($id in 'song-heard', 'reaction-shown', 'safe-areas', 'words-over-face', 'captions-yours', 'headline', 'sentence-end') { $c = Get-CheckOf $r $id; Equal $c.result 'not checked'; if (-not $c.said) { throw "$id does not say why" } }
        if (@($r.reasons | Where-Object { $_ -match 'not checked' }).Count -lt 7) { throw 'the reasons do not list what was not checked' }
        $mute = New-CheckClip 'mute' 'testsrc=s=270x480:r=30:d=3' '' $plainMeta; $r = Test-FinishedClip $mute -NoSave; Equal $r.result 'needs a look'; Equal (Get-CheckOf $r 'loudness').result 'not checked'; Equal (Get-CheckOf $r 'picture-sound').result 'not checked' }
    if (-not (Test-ClipCan 'ReadText')) { Skip "reading the words on a made-up clip back off its frames (safe areas, a headline cut off): $(Get-ClipVisionWhy 'ReadText')" }
    else {
        $font = "fontfile='C\:/Windows/Fonts/arialbd.ttf'"; $script:txtClip = $null
        $dTop = [pscustomobject]@{ captions = @([pscustomobject]@{ s = 0.0; e = 4.0; text = 'HELLO WORLD' }); captionsFrom = 'everything heard in the clip'; headline = $null; bar = $null; ending = ''; faces = $false; people = 0 }
        Check 'words put in the top 250 px are read back off the frame and FAIL, with the frame saved' {
            $script:txtClip = New-CheckClip 'words' "color=c=0x303840:s=540x960:r=30:d=4,drawtext=$($font):text='HELLO WORLD':x=90:y=40:fontsize=54:fontcolor=white,drawtext=$($font):text='GOOD CLIP':x=110:y=440:fontsize=54:fontcolor=white,drawtext=$($font):text='%{eif\:n\:d}':x=20:y=900:fontsize=20:fontcolor=gray" 'sine=f=300:r=48000:d=4' ([pscustomobject]@{ map_fill = [pscustomobject]@{ s0 = 0; e = 4; T0 = 0; cuts = @(); open = $null }; drawn_fill = $dTop })
            $r = Test-FinishedClip $script:txtClip; $c = Get-CheckOf $r 'safe-areas'; Equal $c.result 'fail'; if ($c.said -notmatch 'the caption "HELLO WORLD"' -or $c.said -notmatch 'top at \d+ px \(nothing above 125\)') { throw $c.said }; if (-not (Test-Path -LiteralPath (Join-Path (Split-Path $script:txtClip -Parent) $c.frame))) { throw 'the frame was not saved' } }
        Check 'the same words in the middle of the frame pass; words that are only in the footage are not held against the clip' { $dTop.captions = @([pscustomobject]@{ s = 0.0; e = 4.0; text = 'GOOD CLIP' }); Set-CheckNotes $script:txtClip ([pscustomobject]@{ map_fill = [pscustomobject]@{ s0 = 0; e = 4; T0 = 0; cuts = @(); open = $null }; drawn_fill = $dTop }) $null; $c = Get-CheckOf (Test-FinishedClip $script:txtClip -NoSave) 'safe-areas'; Equal $c.result 'pass'; if ($c.value -notmatch 'of the caption\), all inside') { throw $c.value } }
        Check 'a headline that reads back whole passes; one of which only part is on the frame fails as cut off' {
            $dH = [pscustomobject]@{ captions = @(); captionsFrom = 'none'; headline = [pscustomobject]@{ text = 'Good clip'; seconds = 3.0 }; bar = $null; ending = ''; faces = $false; people = 0 }; $mp = [pscustomobject]@{ s0 = 0; e = 4; T0 = 0; cuts = @(); open = $null }
            Set-CheckNotes $script:txtClip ([pscustomobject]@{ map_fill = $mp; drawn_fill = $dH }) $null; $c = Get-CheckOf (Test-FinishedClip $script:txtClip -NoSave) 'headline'; Equal $c.result 'pass'; if ($c.value -notmatch '2 of 2 words read back') { throw $c.value }
            $dH.headline.text = 'Good clip nobody expected tonight'; Set-CheckNotes $script:txtClip ([pscustomobject]@{ map_fill = $mp; drawn_fill = $dH }) $null; $c = Get-CheckOf (Test-FinishedClip $script:txtClip -NoSave) 'headline'; Equal $c.result 'fail'; if ($c.said -notmatch 'cut off') { throw $c.said } }
    }
    Write-Output 'The sound level, when the gain has to follow the sound (the -15 clips):'
    Check 'a clip that goes from a loud song to quiet talk now reaches the level: within half a unit of -14, peaks under the limit' {
        $f = Join-Path $chk 'songtalk.mp4'; New-TestClip $f 16.07 "anoisesrc=c=pink:r=48000:a=0.5:d=16.07:seed=9,volume='if(lt(t,8),0.5*(0.35+0.65*pow(abs(sin(2*PI*t*2.1)),3)),0.07*if(lt(mod(t,0.6),0.4),1,0.05))':eval=frame"
        $w = Get-Measured $f; $r = Set-ClipLoudness $f; $m = Get-Measured $f; Equal $r.Mode 'follows'; if ([Math]::Abs($m.I + 14) -gt 0.5 -or $m.TP -gt -1.0) { throw "was $($w.I) LUFS, $($w.TP) dBTP; now $($m.I) LUFS, $($m.TP) dBTP: $($r.Said)" } }
    Check 'that kind of levelling no longer shortens the sound: it is as long as it was, to a hundredth of a second' {
        $f = Join-Path $chk 'songtalk.mp4'; $s = @(Get-Streams $f); $v = $s | Where-Object { $_.codec_type -eq 'video' }; $a = $s | Where-Object { $_.codec_type -eq 'audio' }; if ([Math]::Abs((Num $v.duration) - (Num $a.duration)) -gt 0.035) { throw "picture $($v.duration) s, sound $($a.duration) s" } }
    Check 'the leveller says in plain words when it had to lift the last of the way with a limiter' { $t = [IO.File]::ReadAllText((Join-Path $root 'Common.ps1')); if ($t -notmatch 'alimiter=limit=' -or $t -notmatch 'apad=pad_dur=0\.25') { throw 'the fix is gone' }; if ($t -notmatch 'so the sound was lifted') { throw 'it is not said' } }
}

Write-Output 'Known gaps closed with steps 9 and 11:'
Check 'who is on top when two close-ups are stacked: the person on the left unless Settings says the right' {
    $o = @(Get-SeatOrder $seatsT 'left'); if ($o[0].Cx -ge $o[1].Cx) { throw 'left is not first' }; $o = @(Get-SeatOrder $seatsT 'right'); if ($o[0].Cx -le $o[1].Cx) { throw 'right is not first' }; Equal @(Get-SeatOrder @($seatsT[1]) 'right').Count 1
    $layR = Get-FaceLayout 1080 1920 3840 1080 (Get-SeatOrder $seatsT 'right') $regT; Equal $layR.Ok 'True'; Equal $layR.Panels[0].Seat.Cx ($seatsT | Sort-Object Cx -Descending | Select-Object -First 1).Cx; Equal $layR.Panels[0].OutY 0
    $sf = Join-Path $tmp 'top.json'; $old = $script:SettingsFile; try { $script:SettingsFile = $sf; [IO.File]::WriteAllText($sf, '{}'); Equal (Get-ReactionTopChoice) 'left'; [IO.File]::WriteAllText($sf, '{"reactionTop":"right"}'); Equal (Get-ReactionTopChoice) 'right' } finally { $script:SettingsFile = $old } }
Check 'Settings has the two controls (the Reactions picture, and who is on top) and saves both' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1')); foreach ($need in 'x:Name="RxFaces"', 'x:Name="RxCamera"', 'x:Name="RxTopLeft"', 'x:Name="RxTopRight"', '\$out\.reactionPicture = ', '\$out\.reactionTop = ') { if ($t -notmatch $need) { throw "Settings no longer has: $need" } }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'Get-SeatOrder @\(Get-SeatBoxes \$rx\.U \$sw \$sh\) \$topRx') { throw 'the clip maker does not use the choice' } }
Check 'the Hook cut gets the same first-frame face check as the faces picture, from the frame it really opens on' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch '\$fromH = \$\(if \(\$tease\) \{ \$co0 \} else \{ \$s0 \}\); \$openH = Get-OpeningShift \$clip\.FullName \$rxPic\.Seats \$fromH') { throw 'the Hook cut does not check its first frame' }; if ($t -notmatch '\$co0 \+= \[double\]\$openH\.Shift; \$T0 = \$co1 - \$co0') { throw 'the Hook cut does not open later when the check says so' } }
Check 'the picture is cut again where a stretch was cut out of the clip, so a join is a new shot' { $sh = @(Get-PictureShots 40 $layT.Panels @() @() @(17.5)); foreach ($p in $sh) { if (-not @($p | Where-Object { [Math]::Abs($_.A - 17.5) -lt 0.001 }).Count) { throw 'no shot starts at the join' }; if (@($p | Where-Object { $_.A -gt 14.6 -and $_.A -lt 17.4 }).Count) { throw 'a shot of the usual kind starts just before the join' } }; Equal @(Get-PictureShots 40 $layT.Panels).Count 2 }
Check 'the player bar draws its progress line when the song''s whole length is known, and says so when it is not' {
    $u = Copy-TestU; $u.songs[0].title = 'Test Song'; $u.songs[0] | Add-Member -NotePropertyName length -NotePropertyValue 200 -Force; $rx = New-TestRx 100 20 $u; $bar = New-SongBar $rx $noLyrics 1080 1920 @(@{ Out = 0.0; Src = 0.0; Len = 20.0 }); if ($bar.Said -notmatch 'with a progress line on the song''s own clock') { throw $bar.Said }; if (-not @($bar.Events | Where-Object { $_ -match '\\clip\(' }).Count) { throw 'no progress line is drawn' }
    $u.songs[0].length = $null; $bar = New-SongBar (New-TestRx 100 20 $u) $noLyrics 1080 1920 @(@{ Out = 0.0; Src = 0.0; Len = 20.0 }); if ($bar.Said -notmatch 'no progress line \(the song''s length was not read\)') { throw $bar.Said }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Understand-Recording.ps1')); if ($t -notmatch 'Add-MissingSongLength \$Recording \$old \$file') { throw 'an understanding made without the length is not put right' } }

. (Join-Path $PSScriptRoot 'Run-Tests.Part2.ps1')      # the checks added after step 11 (they use everything set up above)
. (Join-Path $PSScriptRoot 'Stages-Tests.ps1')      # the stages of a clip: the record, how it is worked out, and the Stages page
. (Join-Path $PSScriptRoot 'Speaker-Tests.ps1')      # who is speaking when, and the picture that follows the faces and the speaker
. (Join-Path $PSScriptRoot 'SongCard-Tests.ps1')      # the right lines of a music player are the title and the artist, a title is real words, and the song card is held to the title
. (Join-Path $PSScriptRoot 'Logins-Tests.ps1')      # Claude logins: the next one asked when one is out of usage (a stand-in Claude tool, never the real one)
. (Join-Path $PSScriptRoot 'Round4-Tests.ps1')      # one person, one clip, one place for its words: UNDER or OVER decided once, the fixed slot, the eye line, the slim song line
. (Join-Path $PSScriptRoot 'Round5-Tests.ps1')      # round 5: the shade's foot, the side of the frame, swears starred and muted, the headline check, one slim-line rule, the words setting, the home count
. (Join-Path $PSScriptRoot 'Round3-Cut-Tests.ps1')      # round 3 (11-27), Worker S: a clip opens on the song, about 75 percent song, no length of its own, a pause that makes a point stays, the check and the hold line
. (Join-Path $PSScriptRoot 'Machine-Tests.ps1')      # the clip machine, round 1: one record per clip, the render rule, the Mac page, the 30 s smoke test
. (Join-Path $PSScriptRoot 'Library-Tests.ps1')      # the clip machine, round 1: the Library tab and the Resolve tab (a stand-in window, never Resolve)
. (Join-Path $PSScriptRoot 'Calm-Tests.ps1')      # the calm-down pass (11-27): one colour for what needs him, long explanations folded behind one click (Worker J's pages)
. (Join-Path $PSScriptRoot 'Organize-M-Tests.ps1')      # the organize pass (11-27), Worker M: Library and Found clips as input, output, details
. (Join-Path $PSScriptRoot 'Skins-Tests.ps1')      # the looks beside studio (11-27): violet, violetgold, forest, and the studio default that must not move
. (Join-Path $PSScriptRoot 'Picker-Tests.ps1')      # the look picker (11-27, W-0578): the pick and the question saved under one key each, Esc, Don't ask, and nothing asks under -Preview
. (Join-Path $PSScriptRoot 'Menu-Tests.ps1')      # the folding glass side menu (11-28, round G1): the nine pages one click from it, its fold saved and timed, its colours from the theme, in every look
. (Join-Path $PSScriptRoot 'Menu-Slide-Tests.ps1')      # the sliding mark of the side menu (11-28, round G4b): one gold element that slides to the page picked, Control room only
. (Join-Path $PSScriptRoot 'MicLevels-Tests.ps1')      # the microphone's level is really read off a made-up clip (11-28: the reading had failed on every clip and no test ran it)
. (Join-Path $PSScriptRoot 'ControlRoom-Tests.ps1')      # the Control room look (11-28, round G2): the default look, gold and red used sparingly, square edges, no gradient or glow, its two bundled fonts, every page, and every other look unchanged
. (Join-Path $PSScriptRoot 'ControlRoom-Pages-Tests.ps1')      # Control room on every page (11-28, round G4): one left edge, one gold button, one section label, hairlines for boxes in boxes, a toggle that tells on from off, the open menu above the Preview timeline
. (Join-Path $PSScriptRoot 'Preview-Tests.ps1')      # the Preview monitor (11-28, round G3): the opening page, the 9:16 monitor, the clip's checks, its song and talk timeline, waveform, playhead and markers, all from the record
. (Join-Path $PSScriptRoot 'Preview-Model-Tests.ps1')      # the Preview monitor's engine on any host (M4, 11-29)
. (Join-Path $PSScriptRoot 'Engine-Leftovers-Tests.ps1')      # the engine's leftovers: Get-ClaudeCli, work and sounds seams, plain FAILED line, FeedbackDir, words, stop test, finder progress (M4, 11-29)
. (Join-Path $PSScriptRoot 'Web-Shell-Tests.ps1')      # the screens as a local web page (11-28, the Mac proof): the server's safety rules, /api/preview equal to Preview-Model.ps1, ranged video
. (Join-Path $PSScriptRoot 'Web-Post-Tests.ps1')      # the Post page as a web page (11-28): the post queue, the gate, the two-press post, the stand-in autopilot
. (Join-Path $PSScriptRoot 'Web-Post-Copy-Tests.ps1')      # Copy caption and the hand-post window start inside the click, for Safari; Edge as before (M10, M14, 11-29)
. (Join-Path $PSScriptRoot 'Post-Rule-Anyway-Tests.ps1')      # Post it anyway never blanks where a file came from
. (Join-Path $PSScriptRoot 'Web-Socials-Tests.ps1')      # My socials as a web page (11-28): the handles and the tag, saved through Save-Socials
. (Join-Path $PSScriptRoot 'Web-Theme-Tests.ps1')      # the looks a picker offers and their save (Routes\shell.ps1), and the Preview's song blocks worded from Part (P12)
. (Join-Path $PSScriptRoot 'Web-Resolve-Tests.ps1')      # the Resolve status page (11-28): whether Resolve is open and the timelines on record (a stand-in Resolve)
. (Join-Path $PSScriptRoot 'Web-Library-Tests.ps1')      # the Library as a web page (11-28): All clips and Finished, the numbers, ready to post, the change and chat jobs
. (Join-Path $PSScriptRoot 'Web-Words-Tests.ps1')      # the three pages' words are true on the machine (M7, 11-29)
. (Join-Path $PSScriptRoot 'Web-Home-Tests.ps1')      # Recordings as a web page (11-28): the recordings, the After stream settings, the jobs through a stand-in
. (Join-Path $PSScriptRoot 'Home-Model-Tests.ps1')      # P4: the Recordings model, After-Stream -NoDialog, the run and stop files
. (Join-Path $PSScriptRoot 'Home-AnyName-Tests.ps1')      # M23: a recording of any name on a Mac; the same folder on Windows as today
. (Join-Path $PSScriptRoot 'Web-Stages-Tests.ps1')      # Stages as a web page (11-28): the seven jobs, the rail, what needs you, the desks, the jobs through a stand-in
. (Join-Path $PSScriptRoot 'Web-Brand-Tests.ps1')      # Brand as a web page (11-28): the brand and its covers drawn by the page, the logo upload, Save-Brand
. (Join-Path $PSScriptRoot 'Web-Review-Tests.ps1')      # Found clips as a web page (11-28): the record, the formats, the make job on a made-up recording
. (Join-Path $PSScriptRoot 'Web-Editor-Tests.ps1')      # the clip editor as a web page (11-28): the edit model, the sound upload, make and undo through a stand-in
. (Join-Path $PSScriptRoot 'Web-Settings-Tests.ps1')      # Settings as a web page (11-28): the four views, Who does what, Your AI, the preview job
. (Join-Path $PSScriptRoot 'Web-Cancel-Tests.ps1')      # Cancel through the stop file on the library, Found clips and settings jobs, and the fallback (J2, 11-29)
. (Join-Path $PSScriptRoot 'Web-Server-Leftovers-Tests.ps1')      # the server's leftovers: sounds upload follows CLIP_SOUNDS_DIR, JobStops cleared at a job's end, the missing-tool line (M3, 11-29)
. (Join-Path $PSScriptRoot 'Web-Remote-Tests.ps1')      # the remote viewer: -Lan off is today's server, on is pass code + fail-closed allow-list for another device (M8, 11-29)
. (Join-Path $PSScriptRoot 'Resolve-Build-Tests.ps1')      # the clip machine, round 2 (11-27, W-0568): a clip's record as a Resolve timeline plan, the FCPXML and the script way from one plan, notes back (a stand-in Resolve, never the real one)
. (Join-Path $PSScriptRoot 'Resolve-Ui-Tests.ps1')      # round 2 in the Library, under Finished: Open in Resolve builds the timeline, Bring my notes in (a stand-in Resolve)
. (Join-Path $PSScriptRoot 'Resolve-Finish-Tests.ps1')      # R4: the house finish applied inside Resolve (Resolve-Finish.ps1, helpers/resolve_finish.py): the plan with and without a finish file, the apply against a stand-in graph, the record
. (Join-Path $PSScriptRoot 'ControlRoom-Polish-Tests.ps1')      # Control room polish (11-28, round G5a): depth by lightness, borders at 12 percent alpha, a hit area of 44 x 44 px on everything pressed, no box in a box in the editor, the wide pages use the width
. (Join-Path $PSScriptRoot 'W1-Tests.ps1')      # round W1 (11-28): one meaning of ready to post, the whole time on All clips, a theme hash that ignores line ends, the menu slide read off its own clock, the house finish's switches (R4), and the AI-tells audit's text items in Control room
if (Test-Path (Join-Path $PSScriptRoot 'Org-Home-Tests.ps1')) { . (Join-Path $PSScriptRoot 'Org-Home-Tests.ps1') }      # the organize pass (11-27), Worker L: Home and Post as input, output, details

if (Test-Path (Join-Path $PSScriptRoot 'Round3-Look-Tests.ps1')) { . (Join-Path $PSScriptRoot 'Round3-Look-Tests.ps1') }      # machine round 3 (11-27), Worker T: the artist on top, the voice meeting the song, music under talk (off), swears
. (Join-Path $PSScriptRoot 'Image-Tests.ps1')      # pictures without System.Drawing (Image.ps1): ffmpeg's raw frames, and the old and new picture code compared under 5.1
. (Join-Path $PSScriptRoot 'Text-Tests.ps1')      # lettering from the font files and drawtext (Text.ps1), the reader and finder through one door (Vision.ps1), frames read once
. (Join-Path $PSScriptRoot 'Platform-Tests.ps1')      # what this machine is (Platform.ps1): the PowerShell running, temp, program names, data folders, hidden children, the app's own jobs, JSON dates, address escaping
. (Join-Path $PSScriptRoot 'Key-Store-Tests.ps1')      # M16: no test writes the real environment (no User or Machine scope, no registry Environment key under Tests\), a key test names its stand-in, Platform.ps1's two writes to the user side
. (Join-Path $PSScriptRoot 'Brand-Fonts-Mac-Tests.ps1')      # the type pairs a Mac can draw: folders inside the Mac's font folders read, the Windows list unchanged (Cover-Design.ps1)
. (Join-Path $PSScriptRoot 'Mac-Start-Tests.ps1')      # M1: the Mac start file and setup page
. (Join-Path $PSScriptRoot 'Mac-App-Tests.ps1')      # M18: the Mac app (Make-ClipStudioApp.command, the two window hosts, the start file's app verbs)
. (Join-Path $PSScriptRoot 'Common-Seams-Tests.ps1')      # P2: the engine's shared seams (work, cache, chat, videos, CapCut folders, feedback, seen) and the clip notes lock
. (Join-Path $PSScriptRoot 'Maker-Tests.ps1')      # P3: the clip maker: the seams, the encoder, the make queue lock, Cancel through a stop file, the progress files
. (Join-Path $PSScriptRoot 'Stages-Model-Tests.ps1')      # P5: the Stages page's model, the engine's own words and ready to watch, Invoke-StageLocked, Open its folder
. (Join-Path $PSScriptRoot 'Library-Model-Tests.ps1')      # P6: the Library model, the chat model, Remove-MadeClip and Show-MadeClip through stand-ins, the Resolve worker
. (Join-Path $PSScriptRoot 'Brand-Cover-Tests.ps1')      # P9: the cover browser per machine, the emoji face, ruling 8 for the brand samples and preview, Brand-Model
. (Join-Path $PSScriptRoot 'Web-MacWalk-Tests.ps1')      # M2: the pretend-Mac page walk (11-29): the real server as a pretend Mac in a pwsh 7 child, every page in headless Edge, stand-ins under their Mac names; known faults are EXPECTED-FAULT entries by name
. (Join-Path $PSScriptRoot 'Web-Fit-Tests.ps1')      # M12: below 1448 x 860 the window scrolls to the whole page; every page, 7 sizes, headless Edge (11-29)

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ''
Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipped) { ' SKIPPED: the checks that make a clip and measure its sound did not run (no ffmpeg on this PC).' })$(if ($script:skipNotes) { " SKIPPED on purpose or for want of a tool: $($script:skipNotes.Count) part(s), each on a SKIPPED line above." })"
exit $(if ($script:fail) { 1 } else { 0 })
