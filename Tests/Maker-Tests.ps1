# The clip maker on any machine (engine build plan, piece P3; Jobs.ps1 and the scripts that make or change a clip): the work, sounds
# and chat folders through seams, the free cut's font files, the encoder, the one-at-a-time lock, Cancel through a stop file, the
# progress file per run, and "is this clip free to replace?". A made-up recording is made into a clip with the work folder on a temp
# folder, a make is cancelled through its stop file, and a make waits while another holds the lock.
# Everything is made up, in the temp folder, and removed at the end: no recording of his, no AI, nothing leaves the PC. The makes
# say SKIPPED when ffmpeg is not on the PC.
# Run by Tests\Run-Tests.ps1, which dot-sources this file (its Check, Equal, Skip and $root); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Maker-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$mkAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($mkAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
    . (Join-Path $root 'Common.ps1')
}
. (Join-Path $root 'Clip-Record.ps1')
. (Join-Path $root 'Jobs.ps1')
Write-Output "The clip maker on any machine (Jobs.ps1; PowerShell $($PSVersionTable.PSVersion)$(if ($env:CLIP_CAN_NOT) { "; switched off here: $($env:CLIP_CAN_NOT)" })):"
$mkInv = [Globalization.CultureInfo]::InvariantCulture
$mkT = Join-Path (Get-ClipTempDir) ('clipstudio-maker-tests-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $mkT)
$mkEnvNames = 'CLIP_WORK_DIR', 'CLIP_SOUNDS_DIR', 'CLIP_CHAT_DIR', 'CLIPSTUDIO_RECORDINGS', 'CLIP_BRAND_FILE', 'CLIP_SOCIALS_FILE'
$mkOldEnv = @{}; foreach ($n in $mkEnvNames) { $mkOldEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
foreach ($n in 'CLIP_WORK_DIR', 'CLIP_SOUNDS_DIR', 'CLIP_CHAT_DIR') { [Environment]::SetEnvironmentVariable($n, $null) }
$mkFf = Get-ClipFfmpeg; $mkHaveFf = [bool]$mkFf
$mkHost = Get-ClipHostExe
$mkMakers = 'Convert-Clip.ps1', 'Convert-Vertical.ps1', 'Make-Story.ps1', 'Make-AiCut.ps1', 'Make-FreeCut.ps1', 'Change-Clip.ps1', 'Chat-Clip.ps1', 'Get-ClipCues.ps1'
function Get-MkText([string]$f) { return [IO.File]::ReadAllText((Join-Path $root $f)) }
# a found clip of $Seconds (a test picture and a tone) under <recs>\Highlights\<rec>\, with its notes and a record, as the finder leaves one
function New-MkFoundClip([string]$Name, [double]$Seconds = 8) {
    $recs = Join-Path $mkT "$Name\recs"; $rec = '2026-11-28 12-00-00'; $cd = Join-Path (Join-Path $recs 'Highlights') $rec; [void](New-Item -ItemType Directory -Force $cd)
    $base = "$rec highlight 01 at 0-00-05"; $clip = Join-Path $cd "$base.mp4"
    $r = Invoke-ClipFfmpeg $mkFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', "testsrc2=s=1280x720:r=30:d=$($Seconds.ToString('0.###', $mkInv))", '-f', 'lavfi', '-i', 'sine=f=330:r=48000', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $clip) 'Normal'
    if ($r.ExitCode -ne 0) { throw "ffmpeg could not make the found clip: $($r.Error)" }
    Save-TextSafe (Join-Path $cd 'clips.json') (ConvertTo-Json -InputObject @([pscustomobject]@{ clip = $base; title = 'He never saw the bus coming'; payoff = 4.0; why = 'loud' }) -Depth 6)
    [void](New-ClipRecord (Join-Path $cd 'clips.json') $base 'new')
    $set = Join-Path $mkT "$Name\settings.json"
    [IO.File]::WriteAllText($set, '{"captions":false,"hook":true,"hookText":"","aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":true,"layoutFit":false,"layoutGameplay":false,"layoutStory":false,"layoutHook":false,"layoutMix":false,"blur":false,"crop":false,"captionStyle":"word","fitCrop":"original","cam":{"x":960,"y":0,"w":320,"h":180},"contentKind":"gameplay"}')
    [IO.File]::WriteAllText((Join-Path $mkT "$Name\brand.json"), '{"camPlace":"band"}'); [IO.File]::WriteAllText((Join-Path $mkT "$Name\socials.json"), '{"show":"off"}')
    $env:CLIP_BRAND_FILE = Join-Path $mkT "$Name\brand.json"; $env:CLIP_SOCIALS_FILE = Join-Path $mkT "$Name\socials.json"; $env:CLIPSTUDIO_RECORDINGS = $recs
    return [pscustomobject]@{ Clip = $clip; Dir = $cd; Base = $base; Settings = $set; Out = (Join-Path (Join-Path $cd 'Formatted') "$base fill 9x16.mp4") }
}
# a child of this same PowerShell running one of the app's scripts with no window; returns the process (its output is not read)
function Start-MkScript([string]$Script, [string[]]$More) {
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $mkHost; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.Arguments = ((@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root $Script)) + $More) | ForEach-Object { if ($_ -match '[\s"]') { '"' + $_ + '"' } else { $_ } }) -join ' '
    return [Diagnostics.Process]::Start($psi)
}
# the ffmpeg processes on this machine whose command line names $Text (the made-up clip's folder), whoever started them
function Get-MkFfmpegFor([string]$Text) {
    if (Test-ClipIsWindows) { return @(Get-CimInstance Win32_Process -Filter "Name='ffmpeg.exe'" -ErrorAction SilentlyContinue | Where-Object { [string]$_.CommandLine -like "*$Text*" }) }
    return @(& ps -A -o 'pid=,args=' 2>$null | Where-Object { $_ -match 'ffmpeg' -and $_ -like "*$Text*" })
}
# the progress file a run keeps, read until $Until is true of it (or $Ms pass); $null when it never was
function Wait-MkJobFile([int]$ProcId, [scriptblock]$Until, [int]$Ms = 60000) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $Ms) {
        $j = @(Get-ClipJobs | Where-Object { $_.pid -eq $ProcId }) | Select-Object -First 1
        if ($j -and (& $Until $j)) { return $j }
        Start-Sleep -Milliseconds 100
    }
    return $null
}

# ---------- the seams answer exactly what the scripts used before, when nothing is set ----------
Check 'Jobs.ps1 gives the makers every name the plan asks for (its stand-ins only where P1 / P2 have not landed yet)' {
    foreach ($fn in 'Get-ClipWorkDir', 'Get-ClipSoundsDir', 'Get-ClipChatDir', 'Get-ClipFontFile', 'Get-ClipWorkRel', 'Get-ClipWorkFull', 'ConvertTo-ClipFilterPath', 'Get-ClipSoundRel', 'Test-ClipNvenc', 'Get-ClipSoftEncoder',
                 'Enter-ClipFileLock', 'Exit-ClipFileLock', 'Test-ClipStop', 'Start-ClipStopWatch', 'Set-ClipJobFile', 'Remove-ClipJobFile', 'Get-ClipJobs', 'Test-ClipFileFree') {
        if (-not (Get-Command $fn -CommandType Function -ErrorAction SilentlyContinue)) { throw "$fn is not loaded" } } }
Check 'with no seam set: the work folder is tools\work, the sounds tools\sounds, the chat <temp>\clip-chat (as the scripts always had them)' {
    Equal (Get-ClipWorkDir) (Join-Path $script:ToolsDir 'work'); Equal (Get-ClipSoundsDir) (Join-Path $script:ToolsDir 'sounds'); Equal (Get-ClipChatDir) (Join-Path (Get-ClipTempDir) 'clip-chat')
    Equal (Test-ClipWorkIsTools) $true; Equal (Get-ClipWorkRel 'x.ass') 'work/x.ass'; Equal (Get-ClipWorkFull 'work/x.ass') (Join-Path $script:ToolsDir 'work/x.ass'); Equal (Get-ClipSoundRel 'hit.mp3') 'sounds/hit.mp3' }
Check 'each seam moves its folder: CLIP_WORK_DIR, CLIP_SOUNDS_DIR, CLIP_CHAT_DIR' {
    try {
        $env:CLIP_WORK_DIR = Join-Path $mkT 'w'; $env:CLIP_SOUNDS_DIR = Join-Path $mkT 's'; $env:CLIP_CHAT_DIR = Join-Path $mkT 'c'
        Equal (Get-ClipWorkDir) (Join-Path $mkT 'w'); Equal (Get-ClipSoundsDir) (Join-Path $mkT 's'); Equal (Get-ClipChatDir) (Join-Path $mkT 'c'); Equal (Test-ClipWorkIsTools) $false
        $rel = Get-ClipWorkRel 'x.ass'; if ($rel -eq 'work/x.ass' -or $rel -match '\\(?![\\:'',;\[\]])') { throw "the name for a moved work folder is $rel" }
        Equal (Get-ClipWorkFull $rel) (Join-Path (Join-Path $mkT 'w') 'x.ass'); if (-not (Test-Path -LiteralPath (Join-Path $mkT 'w'))) { throw 'the work folder was not made' }
        Equal (Get-ClipWorkFull 'work/other.srt') (Join-Path $script:ToolsDir 'work/other.srt')      # a name another file made (Common.ps1's captions) still finds its file
    } finally { foreach ($n in 'CLIP_WORK_DIR', 'CLIP_SOUNDS_DIR', 'CLIP_CHAT_DIR') { [Environment]::SetEnvironmentVariable($n, $null) } } }
Check 'a full path is written for a filter graph: forward slashes, colon and quote escaped for the option and the graph, comma, semicolon and brackets for the graph' {
    Equal (ConvertTo-ClipFilterPath 'C:\a b\x.ass') 'C\\:/a b/x.ass'
    Equal (ConvertTo-ClipFilterPath "/var/folders/T/it's,a;b[1].png") "/var/folders/T/it\\\'s\,a\;b\[1\].png"
    Equal (ConvertTo-ClipFilterPath 'work/x.ass') 'work/x.ass' }
Check 'ffmpeg (run in tools, as the makers run it) reads a subtitle file and a picture from a work folder elsewhere by those names' {
    if (-not $mkHaveFf) { Skip 'no ffmpeg on this PC'; return }
    $d = Join-Path $mkT "work, it's [here]"; [void](New-Item -ItemType Directory -Force $d)
    [IO.File]::WriteAllText((Join-Path $d 'a.ass'), "[Script Info]`nScriptType: v4.00+`nPlayResX: 320`nPlayResY: 240`n`n[V4+ Styles]`nFormat: Name, Fontname, Fontsize, PrimaryColour, Bold, Alignment, MarginV`nStyle: Default,Arial,40,&H00FFFFFF,1,5,0`n`n[Events]`nFormat: Layer, Start, End, Style, Text`nDialogue: 0,0:00:00.00,0:00:05.00,Default,TEST`n")
    $r0 = Invoke-ClipFfmpeg $mkFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=red:s=64x64:d=1', '-frames:v', '1', (Join-Path $d 'p.png')) 'Normal'; Equal $r0.ExitCode 0
    $g = "[0:v]subtitles=f=$(ConvertTo-ClipFilterPath (Join-Path $d 'a.ass'))[s];movie=$(ConvertTo-ClipFilterPath (Join-Path $d 'p.png'))[p];[s][p]overlay=0:0[v]"
    $out = Join-Path $mkT 'filter-test.png'
    $r = Invoke-ClipFfmpeg $mkFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=black:s=320x240:d=1', '-filter_complex', $g, '-map', '[v]', '-frames:v', '1', $out) 'Normal' $script:ToolsDir
    if ($r.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $out)) { throw "ffmpeg refused the names: $(([string]$r.Error).Trim())" } }

# ---------- the free cut's font files ----------
Check 'the free cut''s three faces on Windows are <Windows>\Fonts\<name>.ttf, where it always took them from' {
    if (-not (Test-ClipIsWindows)) { Skip 'not Windows'; return }
    foreach ($n in 'arialbd', 'impact', 'seguisb') { $want = Join-Path $env:WINDIR "Fonts\$n.ttf"; $got = Get-ClipFontFile $n; if (Test-Path $want) { Equal $got $want } else { Equal $got '' } } }
Check 'on a Mac: Arial Bold and Impact under their Mac names in the Mac''s font folders; Segoe UI is not there and says so ($null)' {
    $fd = Join-Path $mkT 'macfonts'; [void](New-Item -ItemType Directory -Force $fd); foreach ($n in 'Arial Bold.ttf', 'Impact.ttf') { [IO.File]::WriteAllText((Join-Path $fd $n), 'x') }
    & { function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }; function Get-ClipFontDirs { @((Join-Path $mkT 'nofonts'), $fd) }
        Equal (Get-ClipFontFile 'arialbd') (Join-Path $fd 'Arial Bold.ttf'); Equal (Get-ClipFontFile 'impact') (Join-Path $fd 'Impact.ttf'); Equal (Get-ClipFontFile 'seguisb') '' } }
Check 'Make-FreeCut.ps1 takes them through Get-ClipFontFile, under the same names on every machine, and says a missing one in plain words' {
    $t = Get-MkText 'Make-FreeCut.ps1'; if ($t -match 'WINDIR') { throw 'it still joins %WINDIR%' }
    foreach ($need in 'Get-ClipFontFile \$wf', '"\$wf\.ttf"', 'not available on this machine: the font file') { if ($t -notmatch $need) { throw "no $need" } } }

# ---------- the encoder ----------
Check 'the encoder: on Windows NVENC is asked exactly as before and the software one is libx264 as before' {
    if (-not (Test-ClipIsWindows)) { Skip 'not Windows'; return }
    Equal ((Get-ClipSoftEncoder 'ffmpeg') -join ' ') '-c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p'
    if ($mkHaveFf) { Equal (Test-ClipNvenc $mkFf) (Test-Nvenc $mkFf) } }
Check 'off Windows NVENC is never tried; libx264 when this ffmpeg has it, else the Mac''s VideoToolbox' {
    $with = Join-Path $mkT 'ff-with.cmd'; $without = Join-Path $mkT 'ff-without.cmd'
    [IO.File]::WriteAllText($with, "@echo  V....D libx264              libx264 H.264`r`n@echo  V....D h264_videotoolbox    VideoToolbox H.264`r`n"); [IO.File]::WriteAllText($without, "@echo  V....D h264_videotoolbox    VideoToolbox H.264`r`n")
    & { function Test-ClipIsWindows { $false }; function Test-Nvenc { throw 'NVENC was asked' }
        Equal (Test-ClipNvenc $with) $false
        Equal ((Get-ClipSoftEncoder $with) -join ' ') '-c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p'
        Equal ((Get-ClipSoftEncoder $without)[1]) 'h264_videotoolbox' } }
Check 'the clip maker and the vertical versions ask through those two, and there is no other NVENC test in the makers' {
    foreach ($f in 'Convert-Clip.ps1', 'Convert-Vertical.ps1') { $t = Get-MkText $f; if ($t -notmatch 'Test-ClipNvenc \$ffmpeg' -or $t -notmatch 'Get-ClipSoftEncoder \$ffmpeg' -or $t -match 'Test-Nvenc ') { throw $f } } }

# ---------- the source: nothing Windows-only left outside a guard ----------
Check 'the makers keep no named mutex, no %WINDIR%, no tools\work or tools\sounds joined by hand, and no "work/" name typed in' {
    foreach ($f in $mkMakers) { $n = 0
        foreach ($line in [IO.File]::ReadAllLines((Join-Path $root $f))) { $n++
            foreach ($bad in 'Threading\.Mutex', "ToolsDir 'work'", "ToolsDir 'sounds'", "'tools'\) 'sounds'", '"work/', "'work/'", "'sounds/'", "\(Get-ClipTempDir\) 'clip-chat'") { if ($line -match $bad) { throw "$f line $n still has $bad" } }
            foreach ($bad in 'env:WINDIR', 'env:APPDATA', 'env:LOCALAPPDATA') { if ($line -match $bad -and $line -notmatch 'Test-ClipIsWindows') { throw "$f line $n has $bad outside a Windows guard" } } } } }
Check 'the tray balloon is only tried on Windows' {
    foreach ($f in 'Convert-Clip.ps1', 'Convert-Vertical.ps1') { if ((Get-MkText $f) -notmatch 'if \(\$Quiet -or -not \(Test-ClipIsWindows\)\) \{ return \}') { throw $f } } }
Check 'every long maker takes -StopFile and passes it on to the Convert-Clip.ps1 it starts' {
    foreach ($f in 'Convert-Clip.ps1', 'Convert-Vertical.ps1', 'Make-Story.ps1', 'Make-AiCut.ps1', 'Make-FreeCut.ps1', 'Change-Clip.ps1', 'Chat-Clip.ps1', 'Get-ClipCues.ps1') { $t = Get-MkText $f; if ($t -notmatch '\[string\]\$StopFile' -or $t -notmatch 'Start-ClipStopWatch \$StopFile') { throw $f } }
    foreach ($f in 'Make-Story.ps1', 'Make-AiCut.ps1', 'Change-Clip.ps1') { if ((Get-MkText $f) -notmatch '-Quiet\$\(Get-ClipStopArg\)') { throw "$f does not pass the stop file on" } } }
Check 'Change-Clip, the AI''s cut and the free cut ask Test-ClipFileFree, and the chat uses Get-ClipChatDir' {
    foreach ($f in 'Change-Clip.ps1', 'Make-AiCut.ps1', 'Make-FreeCut.ps1') { $t = Get-MkText $f; if ($t -match "'ReadWrite', 'None'" -or $t -notmatch 'Test-ClipFileFree') { throw $f } }
    foreach ($f in 'Change-Clip.ps1', 'Chat-Clip.ps1') { if ((Get-MkText $f) -notmatch 'Get-ClipChatDir') { throw $f } } }
Check 'M30: Change-Clip''s simple rules say "key moment" to him and hear both words: "payoff 2 seconds later" (what he typed before) and "key moment 2 seconds later" (what the hint offers now); the saved setting is still payoff' {
    $t = Get-MkText 'Change-Clip.ps1'
    $rx = [regex]::Match($t, '\$m2 = \[regex\]::Match\(\$a, ''([^'']+)''\)'); if (-not $rx.Success) { throw 'the rule that moves the key moment is not found' }
    foreach ($ask in 'payoff 2 seconds later', 'pay-off 3 s earlier', 'key moment 2 seconds later', 'Key-moment 1.5 sooner', 'move the key moment 4 seconds later') { $m = [regex]::Match($ask, $rx.Groups[1].Value); if (-not $m.Success -or -not $m.Groups[1].Value -or -not $m.Groups[2].Value) { throw "not heard: $ask" } }
    if ([regex]::Match('make the headline bigger', $rx.Groups[1].Value).Success) { throw 'it hears a key moment where none was named' }
    foreach ($need in '"key moment moved to $([int]$p.payoff) seconds', '"key moment 2 seconds later', "'payoff', 'captionStyle'", 'payoff = [double]$new.payoff') { if (-not $t.Contains($need)) { throw "Change-Clip.ps1 does not have: $need" } }
    foreach ($old in '"payoff moved to', 'bridge_seconds) seconds before the payoff','after the payoff''', '`"payoff 2 seconds later') { if ($t.Contains($old)) { throw "a simple-rules sentence still says: $old" } } }

# ---------- is a made clip free to replace? ----------
Check 'Test-ClipFileFree: free -> yes; held by a reader that does not share Delete -> no; by one that does -> yes; the file is unchanged after' {
    $f = Join-Path $mkT 'clip a.mp4'; [IO.File]::WriteAllText($f, 'made')
    Equal (Test-ClipFileFree $f) $true; Equal (Test-ClipFileFree (Join-Path $mkT 'gone.mp4')) $true
    $h = [IO.File]::Open($f, 'Open', 'Read', [IO.FileShare]'ReadWrite'); try { Equal (Test-ClipFileFree $f) $(if (Test-ClipIsWindows) { $false } else { $true }) } finally { $h.Dispose() }
    $h = [IO.File]::Open($f, 'Open', 'Read', [IO.FileShare]'ReadWrite, Delete'); try { Equal (Test-ClipFileFree $f) $true } finally { $h.Dispose() }
    Equal ([IO.File]::ReadAllText($f)) 'made'; Equal (@(Get-ChildItem -LiteralPath $mkT -Filter 'clip a.mp4*').Count) 1 }

# ---------- the progress file ----------
Check 'a run''s progress file says pid, kind, recording, clip, stage, pct, said and started, and Get-ClipJobs lists it while the run lives' {
    $saveF = $script:ClipJobFile; $saveI = $script:ClipJobInfo; $script:ClipJobFile = ''; $script:ClipJobInfo = $null
    try {
        Set-ClipJobFile 'making' 40 'Making Full screen (1 of 2) from x.' 'convert' (Join-Path $mkT 'Highlights\2026-11-28 12-00-00\Formatted\x fill 9x16.mp4')
        $j = @(Get-ClipJobs | Where-Object { $_.pid -eq $PID -and $_.kind -eq 'convert' }) | Select-Object -First 1; if (-not $j) { throw 'not listed' }
        Equal $j.recording '2026-11-28 12-00-00'; Equal $j.clip 'x fill 9x16.mp4'; Equal $j.stage 'making'; Equal $j.pct 40; Equal $j.said 'Making Full screen (1 of 2) from x.'
        if ($j.started -notmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$') { throw $j.started }
        $raw = [IO.File]::ReadAllText($script:ClipJobFile) | ConvertFrom-Json; foreach ($k in 'pid', 'recording', 'stage', 'pct', 'said', 'started') { if (-not $raw.PSObject.Properties[$k]) { throw "no $k" } }
        $file = $script:ClipJobFile; Remove-ClipJobFile; if (Test-Path -LiteralPath $file) { throw 'not removed at the end' }
    } finally { Remove-ClipJobFile; $script:ClipJobFile = $saveF; $script:ClipJobInfo = $saveI } }
Check 'a progress file whose process is gone (a make ended hard) is not listed, and is cleared' {
    $p = Start-Process $mkHost -ArgumentList '-NoProfile -Command exit' -PassThru -WindowStyle Hidden; $p.WaitForExit()
    $f = Join-Path (Get-ClipJobsDir) "convert-dead-$($p.Id).json"; [void](New-Item -ItemType Directory -Force (Get-ClipJobsDir))
    [IO.File]::WriteAllText($f, (ConvertTo-Json @{ pid = $p.Id; kind = 'convert'; recording = 'r'; clip = 'c'; stage = 'making'; pct = 1; said = ''; started = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss') }))
    if (@(Get-ClipJobs | Where-Object { $_.pid -eq $p.Id }).Count) { throw 'a dead run is listed' }; if (Test-Path -LiteralPath $f) { throw 'its file was left' } }

Check 'CLIP_JOBS_DIR moves the progress files, and After-Stream''s run files there (after-stream-<rec>.json, no kind, pct null) are listed too' {
    $old = $env:CLIP_JOBS_DIR; $env:CLIP_JOBS_DIR = Join-Path $mkT 'jobs'
    try {
        Equal (Get-ClipJobsDir) (Join-Path $mkT 'jobs'); [void](New-Item -ItemType Directory -Force (Get-ClipJobsDir))
        [IO.File]::WriteAllText((Join-Path (Get-ClipJobsDir) 'after-stream-rec_one.json'), (ConvertTo-Json ([ordered]@{ pid = $PID; recording = (Join-Path $mkT 'rec one.mkv'); stage = 'finding'; pct = $null; said = 'Finding clips'; started = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss') })))
        $j = @(Get-ClipJobs | Where-Object { $_.kind -eq 'after-stream' }); Equal $j.Count 1; Equal $j[0].pct -1; Equal $j[0].said 'Finding clips'; Equal ([IO.Path]::GetFileName($j[0].recording)) 'rec one.mkv'
    } finally { if ($old) { $env:CLIP_JOBS_DIR = $old } else { Remove-Item Env:CLIP_JOBS_DIR -ErrorAction SilentlyContinue } } }
Check 'a run''s recording is the recording''s own file name when it sits beside Highlights (what Home-Model''s Test-RecordingBusy compares)' {
    $r = Join-Path $mkT 'recname'; $cd = Join-Path (Join-Path (Join-Path $r 'Highlights') '2026-11-28 12-00-00') 'Formatted'; [void](New-Item -ItemType Directory -Force $cd); [IO.File]::WriteAllText((Join-Path $r '2026-11-28 12-00-00.mkv'), 'x')
    Equal (Get-ClipRecordingName (Join-Path $cd 'c fill 9x16.mp4')) '2026-11-28 12-00-00.mkv' }

# ---------- the lock ----------
Check 'the make lock excludes P1''s Use-ClipFileLock of the same name: a holder that opened the file the P1 way (DeleteOnClose on Windows) keeps Enter-ClipFileLock out, and it gets in once that one lets go' {
    $name = 'MakerP1-' + [Guid]::NewGuid().ToString('N').Substring(0, 8); $file = Join-Path (Join-Path (Get-ClipTempDir) 'clipstudio-locks') "$name.lock"; [void](New-Item -ItemType Directory -Force (Split-Path $file))
    $opt = $(if (Test-ClipIsWindows) { [IO.FileOptions]::DeleteOnClose } else { [IO.FileOptions]::None })
    $p1 = New-Object IO.FileStream($file, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, $opt)
    try { $held = $false; try { $h = Enter-ClipFileLock $name -TimeoutMs 600; Exit-ClipFileLock $h } catch { $held = $true }; Equal $held $true } finally { $p1.Dispose() }
    $h = Enter-ClipFileLock $name -TimeoutMs 3000; Exit-ClipFileLock $h
    if (Get-Command Open-ClipLockStream -ErrorAction SilentlyContinue) { Equal (Get-ClipLockFile $name) $file } }
Check 'the make lock: a second process waits while it is held, gets it once it is let go, and a holder ended hard lets it go' {
    $name = 'MakerTest-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $probe = Join-Path $mkT 'lock-probe.ps1'
    [IO.File]::WriteAllText($probe, "param([string]`$Root, [string]`$Name, [int]`$Ms, [string]`$Out, [int]`$Hold = 0)`r`n. (Join-Path `$Root 'Common.ps1'); . (Join-Path `$Root 'Jobs.ps1')`r`ntry { `$h = Enter-ClipFileLock `$Name -TimeoutMs `$Ms; [IO.File]::WriteAllText(`$Out, 'got'); if (`$Hold) { Start-Sleep -Seconds `$Hold }; Exit-ClipFileLock `$h } catch { [IO.File]::WriteAllText(`$Out, 'held') }`r`n")
    $run = { param([string]$o, [int]$ms, [int]$hold = 0) Start-Process $mkHost -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$probe`" -Root `"$root`" -Name $name -Ms $ms -Out `"$o`" -Hold $hold" -PassThru -WindowStyle Hidden }
    $h = Enter-ClipFileLock $name -TimeoutMs 1000
    try { $p = & $run (Join-Path $mkT 'l1.txt') 800; $p.WaitForExit(); Equal ([IO.File]::ReadAllText((Join-Path $mkT 'l1.txt'))) 'held' } finally { Exit-ClipFileLock $h }
    $p = & $run (Join-Path $mkT 'l2.txt') 5000; $p.WaitForExit(); Equal ([IO.File]::ReadAllText((Join-Path $mkT 'l2.txt'))) 'got'
    $p = & $run (Join-Path $mkT 'l3.txt') 5000 60; $sw = [Diagnostics.Stopwatch]::StartNew(); while (-not (Test-Path (Join-Path $mkT 'l3.txt')) -and $sw.ElapsedMilliseconds -lt 30000) { Start-Sleep -Milliseconds 100 }
    Stop-ClipProcessTree $p; [void]$p.WaitForExit(5000)
    $h2 = Enter-ClipFileLock $name -TimeoutMs 3000; Exit-ClipFileLock $h2 }

# ---------- Cancel ----------
Check 'no stop file: Test-ClipStop says no and nothing watches; with one, yes once the file is there; a caller may name its own file' {
    $own = Join-Path $mkT 'stop-own'; Equal (Test-ClipStop $own) $false; [IO.File]::WriteAllText($own, ''); Equal (Test-ClipStop $own) $true
    $save = $script:ClipStopFile
    try { $script:ClipStopFile = ''; Equal (Test-ClipStop) $false; $script:ClipStopFile = Join-Path $mkT 'stop-x'; Equal (Test-ClipStop) $false; [IO.File]::WriteAllText($script:ClipStopFile, ''); Equal (Test-ClipStop) $true }
    finally { $script:ClipStopFile = $save } }
Check 'the stop watch ends a running ffmpeg the moment the stop file appears, and the script ends "cancelled" (exit 3) with no ffmpeg left' {
    if (-not $mkHaveFf) { Skip 'no ffmpeg on this PC'; return }
    $tag = 'stopwatch-' + [Guid]::NewGuid().ToString('N').Substring(0, 8); $stop = Join-Path $mkT "$tag.stop"; $out = Join-Path $mkT "$tag.mkv"
    $s = Join-Path $mkT "$tag.ps1"
    [IO.File]::WriteAllText($s, "param([string]`$Root, [string]`$Stop, [string]`$Out)`r`n. (Join-Path `$Root 'Common.ps1'); . (Join-Path `$Root 'Jobs.ps1')`r`nStart-ClipStopWatch `$Stop`r`n`$r = Invoke-ClipFfmpeg (Get-ClipFfmpeg) @('-hide_banner', '-loglevel', 'error', '-y', '-re', '-f', 'lavfi', '-i', 'testsrc2=s=320x240:r=30:d=120', '-c:v', 'libx264', '-preset', 'ultrafast', `$Out) 'Normal'`r`nif (Test-ClipStop) { exit `$script:ClipCancelledCode }`r`nexit 0`r`n")
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $mkHost; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$s`" -Root `"$root`" -Stop `"$stop`" -Out `"$out`""
    $p = [Diagnostics.Process]::Start($psi)
    $sw = [Diagnostics.Stopwatch]::StartNew(); while (-not @(Get-MkFfmpegFor $tag).Count -and $sw.ElapsedMilliseconds -lt 30000) { Start-Sleep -Milliseconds 200 }
    if (-not @(Get-MkFfmpegFor $tag).Count) { Stop-ClipProcessTree $p; throw 'its ffmpeg never started' }
    [IO.File]::WriteAllText($stop, ''); $sw.Restart()
    if (-not $p.WaitForExit(10000)) { Stop-ClipProcessTree $p; throw 'the script did not end within 10 s of the stop file' }
    Equal $p.ExitCode 3; Start-Sleep -Milliseconds 300
    $left = @(Get-MkFfmpegFor $tag); if ($left.Count) { foreach ($x in $left) { try { Stop-Process -Id $x.ProcessId -Force } catch { } }; throw "$($left.Count) ffmpeg left running" }
    $script:mkStopMs = $sw.ElapsedMilliseconds }

# ---------- the clip maker itself, on a made-up recording ----------
Check 'the layout stills: with no camera place set, Camera on top, the Story cut and the Hook cut say in plain words why they have no still; Full screen and Whole picture are drawn' {
    if (-not $mkHaveFf) { Skip 'no ffmpeg on this PC'; return }
    $c = New-MkFoundClip 'stills'; $j = Get-Content $c.Settings -Raw | ConvertFrom-Json; $j.cam = [pscustomobject]@{ x = 0; y = 0; w = 0; h = 0 }; [IO.File]::WriteAllText($c.Settings, ($j | ConvertTo-Json -Depth 5))
    $pv = Join-Path (Join-Path $mkT 'stills') 'out'
    $p = Start-MkScript 'Convert-Clip.ps1' @('-Path', $c.Clip, '-Quiet', '-SettingsOverride', $c.Settings, '-PreviewDir', $pv, '-PreviewAt', '4'); if (-not $p.WaitForExit(120000)) { Stop-ClipProcessTree $p; throw 'the stills did not finish' }; Equal $p.ExitCode 0
    $info = [IO.File]::ReadAllText((Join-Path $pv 'preview.json')) | ConvertFrom-Json
    foreach ($l in 'fill', 'fit') { if (@($info.images) -notcontains $l) { throw "no still of $l" } }
    foreach ($l in 'gameplay', 'story', 'hook') { if (@($info.images) -contains $l) { throw "a still of $l with no camera place" }; $w = [string]$info.notMade.$l; if ($w -notmatch '^Not made: .*camera') { throw "$l says '$w'" } }
    if ($info.notMade.PSObject.Properties['fill']) { throw 'fill is said not made' } }
Check 'Get-ClipCues.ps1 stops on its stop file: the result says cancelled, exit 3' {
    $c = Join-Path $mkT 'cues.mp4'; [IO.File]::WriteAllText($c, 'x'); $stop = Join-Path $mkT 'cues.stop'; [IO.File]::WriteAllText($stop, ''); $out = Join-Path $mkT 'cues.json'
    $p = Start-MkScript 'Get-ClipCues.ps1' @('-Path', $c, '-Out', $out, '-Fresh', '-StopFile', $stop); if (-not $p.WaitForExit(60000)) { Stop-ClipProcessTree $p; throw 'it did not end' }
    Equal $p.ExitCode 3; $r = [IO.File]::ReadAllText($out) | ConvertFrom-Json; Equal $r.cancelled $true; Equal $r.ok $false }

$script:mkToolsWork = Join-Path $script:ToolsDir 'work'
Check 'a made-up recording made into a clip with the work folder on a temp folder: made, and nothing left in either work folder' {
    if (-not $mkHaveFf) { Skip 'no ffmpeg on this PC'; return }
    $c = New-MkFoundClip 'make'; $wd = Join-Path $mkT 'make\work'; $env:CLIP_WORK_DIR = $wd
    $beforeTools = @(Get-ChildItem -LiteralPath $script:mkToolsWork -File -ErrorAction SilentlyContinue | ForEach-Object Name)
    $seen = New-Object Collections.ArrayList; [void](New-Item -ItemType Directory -Force $wd)
    $fw = New-Object IO.FileSystemWatcher $wd; $fw.IncludeSubdirectories = $false; $fw.EnableRaisingEvents = $true
    try {
        $p = Start-MkScript 'Convert-Clip.ps1' @('-Path', $c.Clip, '-Quiet', '-SettingsOverride', $c.Settings)
        while (-not $p.HasExited) { $e = $fw.WaitForChanged([IO.WatcherChangeTypes]::Created, 500); if (-not $e.TimedOut) { [void]$seen.Add($e.Name) } }
        Equal $p.ExitCode 0
    } finally { $fw.Dispose(); Remove-Item Env:CLIP_WORK_DIR -ErrorAction SilentlyContinue }
    if (-not (Test-Path -LiteralPath $c.Out)) { throw 'no clip was made' }
    if (-not $seen.Count) { throw 'nothing was written in the moved work folder: the make did not use it' }
    $leftW = @(Get-ChildItem -LiteralPath $wd -File -ErrorAction SilentlyContinue); if ($leftW.Count) { throw "left in the moved work folder: $(($leftW | ForEach-Object Name) -join ', ')" }
    $leftT = @(Get-ChildItem -LiteralPath $script:mkToolsWork -File -ErrorAction SilentlyContinue | Where-Object { $beforeTools -notcontains $_.Name -and $seen -contains $_.Name }); if ($leftT.Count) { throw "written into tools\work: $(($leftT | ForEach-Object Name) -join ', ')" }
    $script:mkMadeSeen = $seen.Count }
Check 'Cancel through the stop file: the make ends "cancelled" (exit 3), its ffmpeg is gone, nothing new is put in place, the lock and its progress file are let go' {
    if (-not $mkHaveFf) { Skip 'no ffmpeg on this PC'; return }
    $c = New-MkFoundClip 'cancel' 30; $stop = Join-Path $mkT 'cancel\stop'
    $p = Start-MkScript 'Convert-Clip.ps1' @('-Path', $c.Clip, '-Quiet', '-SettingsOverride', $c.Settings, '-StopFile', $stop)
    $j = Wait-MkJobFile $p.Id { param($j) $j.stage -eq 'making' } 90000
    if (-not $j) { Stop-ClipProcessTree $p; throw 'the make never said it was making' }
    $sw = [Diagnostics.Stopwatch]::StartNew(); while (-not @(Get-MkFfmpegFor $c.Dir).Count -and $sw.ElapsedMilliseconds -lt 30000 -and -not $p.HasExited) { Start-Sleep -Milliseconds 50 }
    $hadFf = [bool]@(Get-MkFfmpegFor $c.Dir).Count
    [IO.File]::WriteAllText($stop, ''); $sw.Restart()
    if (-not $p.WaitForExit(20000)) { Stop-ClipProcessTree $p; throw 'the make did not end within 20 s of the stop file' }
    Equal $p.ExitCode 3; Start-Sleep -Milliseconds 300
    $left = @(Get-MkFfmpegFor $c.Dir); if ($left.Count) { throw "$($left.Count) ffmpeg left running" }
    if (Test-Path -LiteralPath $c.Out) { throw 'a finished clip was put in place after the stop' }
    $side = @(Get-ChildItem -LiteralPath (Join-Path $c.Dir 'Formatted') -Filter '~render*' -ErrorAction SilentlyContinue); if ($side.Count) { throw "a side file was left: $($side[0].Name)" }
    if (@(Get-ClipJobs | Where-Object { $_.pid -eq $p.Id }).Count -or @(Get-ChildItem -LiteralPath (Get-ClipJobsDir) -Filter "*-$($p.Id).json" -ErrorAction SilentlyContinue).Count) { throw 'its progress file was left' }
    $h = Enter-ClipFileLock 'StreamClipVerticalQueue' -TimeoutMs 15000; Exit-ClipFileLock $h
    if (-not @(Get-Content -LiteralPath (Join-Path $root 'ClipHotkeys.log') -Tail 60 | Where-Object { $_ -match [regex]::Escape("$($c.Base).mp4: cancelled") }).Count) { throw 'the log does not say it was cancelled' }
    $script:mkCancelMs = $sw.ElapsedMilliseconds; $script:mkCancelHadFf = $hadFf }
Check 'two makes at once: the second waits ("waiting", nothing made) while the first holds the lock, and makes its clip once it is let go' {
    if (-not $mkHaveFf) { Skip 'no ffmpeg on this PC'; return }
    $c = New-MkFoundClip 'queue'
    $h = Enter-ClipFileLock 'StreamClipVerticalQueue' -TimeoutMs 120000
    try {
        $p = Start-MkScript 'Convert-Clip.ps1' @('-Path', $c.Clip, '-Quiet', '-SettingsOverride', $c.Settings)
        $j = Wait-MkJobFile $p.Id { param($j) $j.stage -eq 'waiting' } 60000; if (-not $j) { throw 'it never said it was waiting' }
        Start-Sleep -Seconds 3
        $j = @(Get-ClipJobs | Where-Object { $_.pid -eq $p.Id })[0]; Equal $j.stage 'waiting'; if ($p.HasExited) { throw "it ended while the lock was held (exit $($p.ExitCode))" }
        if (Test-Path -LiteralPath $c.Out) { throw 'it made the clip while the lock was held' }
    } finally { Exit-ClipFileLock $h }
    if (-not $p.WaitForExit(180000)) { Stop-ClipProcessTree $p; throw 'it did not finish once the lock was let go' }
    Equal $p.ExitCode 0; if (-not (Test-Path -LiteralPath $c.Out)) { throw 'no clip after the lock was let go' } }

foreach ($n in $mkEnvNames) { [Environment]::SetEnvironmentVariable($n, $mkOldEnv[$n]) }
Remove-Item -LiteralPath $mkT -Recurse -Force -ErrorAction SilentlyContinue
if ($script:mkStopMs) { Write-Output "  measured: the stop watch ended its ffmpeg and the script in $($script:mkStopMs) ms" }
if ($script:mkCancelMs) { Write-Output "  measured: a cancelled make ended $($script:mkCancelMs) ms after its stop file (its ffmpeg was running: $($script:mkCancelHadFf))" }
if ($script:mkMadeSeen) { Write-Output "  measured: the make wrote $($script:mkMadeSeen) file(s) in the moved work folder and left none" }
if ($mkAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
