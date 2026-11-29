# The engine's shared seams and helpers (Common.ps1, Clip-Record.ps1; piece P2 of the engine build plan, 11-28):
#   the work folder (CLIP_WORK_DIR), the picture caches (CLIP_CACHE_DIR), the chats (CLIP_CHAT_DIR), the Feedback folder
#   (CLIP_FEEDBACK_DIR), the watched-clips file (CLIP_SEEN_FILE), the recordings folder and the Videos folder on a Mac,
#   CapCut's project folder (CLIP_CAPCUT_DIR), and the one clip notes lock (Use-ClipNotesLock).
# Each seam unset gives exactly the folder the app always used; set, nothing is written where the app keeps its own.
# A Mac is pretended by shadowing Test-ClipIsWindows / Test-ClipIsMac inside a check. Nothing here starts a window, posts,
# or writes into tools\ (checked: tools\work is listed before and after). The only real program run is ffmpeg, on a made-up
# picture, to prove a full path survives a filter option. ASCII-only source.
# Run by Tests\Run-Tests.ps1 (dot-sourced: its Check, Equal, Skip and $root); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Common-Seams-Tests.ps1      (or the same with pwsh)
$csAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($csAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) {
        $sk = @($script:skipNotes).Count
        try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; if (@($script:skipNotes).Count -gt $sk) { Write-Output "  SKIPPED  $name" } else { $script:pass++; Write-Output "  ok    $name" } }
        catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" }
    }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
    . (Join-Path $root 'Common.ps1')
}
. (Join-Path $root 'Clip-Record.ps1')
Write-Output "The engine's shared seams (Common.ps1, Clip-Record.ps1; PowerShell $($PSVersionTable.PSVersion)):"

$csT = Join-Path ([IO.Path]::GetTempPath()) ("clipstudio-seams-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $csT | Out-Null
$csTools = Join-Path $root 'tools'; $csWork = Join-Path $csTools 'work'
function Get-CsWorkList { if (-not [IO.Directory]::Exists($csWork)) { return '' }; return ((@([IO.Directory]::GetFileSystemEntries($csWork)) | Sort-Object) -join '|') }
$csWorkBefore = Get-CsWorkList
$script:csNotes = New-Object Collections.ArrayList      # measured numbers, printed at the end
$csSeams = 'CLIP_WORK_DIR', 'CLIP_CACHE_DIR', 'CLIP_CHAT_DIR', 'CLIP_FEEDBACK_DIR', 'CLIP_SEEN_FILE', 'CLIP_CAPCUT_DIR', 'CLIPSTUDIO_RECORDINGS', 'APPDATA'
$csWas = @{}; foreach ($n in $csSeams) { $csWas[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
function Reset-CsEnv { foreach ($n in $csSeams) { if ($n -ne 'APPDATA' -and $n -ne 'CLIPSTUDIO_RECORDINGS') { [Environment]::SetEnvironmentVariable($n, $null, 'Process') } else { [Environment]::SetEnvironmentVariable($n, $csWas[$n], 'Process') } } }
# A child of this same PowerShell that loads Common.ps1 with the given variables set and prints what the script asks of it.
function Invoke-CsChild([hashtable]$Env, [string]$Script) {
    $f = Join-Path $csT ('child-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    [IO.File]::WriteAllText($f, "`$ErrorActionPreference = 'Stop'`r`n. '$((Join-Path $root 'Common.ps1') -replace "'", "''")'`r`n. '$((Join-Path $root 'Clip-Record.ps1') -replace "'", "''")'`r`n$Script`r`n")
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = (Get-ClipHostExe); $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$f`""
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
    foreach ($k in 'CLIP_WORK_DIR', 'CLIP_CACHE_DIR', 'CLIP_CHAT_DIR', 'CLIP_FEEDBACK_DIR', 'CLIP_SEEN_FILE', 'CLIP_CAPCUT_DIR') { if (-not $Env.ContainsKey($k) -and $psi.EnvironmentVariables.ContainsKey($k)) { $psi.EnvironmentVariables.Remove($k) } }
    return [Diagnostics.Process]::Start($psi)
}
function Read-CsChild($p, [int]$Ms = 60000) { $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync(); if (-not $p.WaitForExit($Ms)) { try { $p.Kill() } catch { }; throw 'the child did not end' }; $p.WaitForExit(); if ($p.ExitCode) { throw "the child failed: $($e.Result.Trim())" }; return $o.Result.Trim() }

try {
# ---------- unset: exactly the app's own folders ----------
Reset-CsEnv
Check 'unset, the work folder is tools\work and a work file is "work/<id>" relative to tools, as the app always wrote' {
    Equal (Get-ClipWorkDir) (Join-Path $script:ToolsDir 'work'); Equal (Test-ClipWorkDirUsual) $true
    $w = New-ClipWorkFile '.srt'; if ($w.Rel -notmatch '^work/[0-9a-f]{32}\.srt$') { throw "Rel '$($w.Rel)'" }
    Equal $w.Path (Join-Path $script:ToolsDir $w.Rel); Equal (Resolve-ClipWorkPath $w.Rel) $w.Path
    Equal (ConvertTo-ClipFilterPath $w.Rel) $w.Rel      # a relative name goes into a filter untouched, as before
    if ([IO.File]::Exists($w.Path)) { throw 'a name was asked for and a file was made' } }
Check 'unset, the caches are where each always was: <temp>\clip-review\<kind>, tools\brandframes, tools\recthumbs' {
    Equal (Get-ClipCacheDir 'facebox') (Join-Path (Join-Path (Get-ClipTempDir) 'clip-review') 'facebox')
    Equal (Get-ClipCacheDir) (Join-Path (Get-ClipTempDir) 'clip-review')
    Equal (Get-ClipCacheDir 'brandframes') (Join-Path $script:ToolsDir 'brandframes'); Equal (Get-ClipCacheDir 'recthumbs') (Join-Path $script:ToolsDir 'recthumbs') }
Check 'unset, the chats are <temp>\clip-chat' { Equal (Get-ClipChatDir) (Join-Path (Get-ClipTempDir) 'clip-chat') }
Check 'unset, Feedback, the rules, the ideas and seen-clips.json are the app''s own (a child that loads Common.ps1)' {
    $o = Read-CsChild (Invoke-CsChild @{} '"$script:FeedbackDir|$script:RulesFile|$script:IdeasFile|$script:SeenFile"')
    $fb = Join-Path $root 'Feedback'
    Equal $o ("$fb|$(Join-Path $fb 'house-rules.txt')|$(Join-Path $fb 'app-ideas.txt')|$(Join-Path $root 'seen-clips.json')") }
Check 'on Windows the Videos folder, the camera folder and the recordings folder are the ones the app always asked for' {
    Equal (Get-ClipVideosDir) ([Environment]::GetFolderPath('MyVideos')); Equal $script:CamDir (Join-Path ([Environment]::GetFolderPath('MyVideos')) 'Camera')
    $was = $env:CLIPSTUDIO_RECORDINGS
    try {
        $env:CLIPSTUDIO_RECORDINGS = $null
        # the old answer, line for line: the Streamlabs .ini, else Videos
        $want = [Environment]::GetFolderPath('MyVideos'); $ini = Join-Path $env:APPDATA 'slobs-client\basic.ini'
        if (Test-Path $ini) { $line = Get-Content $ini | Where-Object { $_ -match '^FilePath=' } | Select-Object -First 1; if ($line) { $p = ($line -replace '^FilePath=', '') -replace '\\\\', '\' -replace '/', '\'; if (Test-Path $p) { $want = $p } } }
        Equal (Get-RecordingFolder) $want
        $env:CLIPSTUDIO_RECORDINGS = $csT; Equal (Get-RecordingFolder) $csT
    } finally { $env:CLIPSTUDIO_RECORDINGS = $was } }
Check 'on Windows CapCut''s project folder is %LOCALAPPDATA%\CapCut\User Data\Projects\com.lveditor.draft when it is there, else none' {
    $p = Join-Path $env:LOCALAPPDATA 'CapCut\User Data\Projects\com.lveditor.draft'
    Equal (Get-CapCutDraftsDir) $(if (Test-Path $p) { $p } else { '' }) }

# ---------- set: the test's own folders ----------
Check 'CLIP_WORK_DIR: the work folder is made there, a work file is its full path, and tools\work spelled out still counts as the usual one' {
    $wd = Join-Path $csT 'work here'; $env:CLIP_WORK_DIR = $wd
    try {
        Equal (Get-ClipWorkDir) $wd; if (-not [IO.Directory]::Exists($wd)) { throw 'not made' }; Equal (Test-ClipWorkDirUsual) $false
        $w = New-ClipWorkFile '.raw.srt'; Equal $w.Rel $w.Path; Equal (Split-Path $w.Path -Parent) $wd; if ($w.Path -notmatch '[0-9a-f]{32}\.raw\.srt$') { throw $w.Path }
        Equal (Resolve-ClipWorkPath $w.Rel) $w.Path; Equal (Resolve-ClipWorkPath 'work/x.srt') (Join-Path $script:ToolsDir 'work/x.srt')
        $env:CLIP_WORK_DIR = (Join-Path $script:ToolsDir 'work') + '\'; Equal (Test-ClipWorkDirUsual) $true
    } finally { $env:CLIP_WORK_DIR = $null } }
Check 'a full path in a filter option: forward slashes, the drive colon escaped, quoted; an apostrophe escaped for both of ffmpeg''s levels' {
    Equal (ConvertTo-ClipFilterPath 'C:\a b\x.srt') "'C\:/a b/x.srt'"
    Equal (ConvertTo-ClipFilterPath "C:\it's\x.srt") "'C\:/it'\\\''s/x.srt'"
    Equal (ConvertTo-ClipFilterPath '/Users/me/x.srt') "'/Users/me/x.srt'" }
Check 'ffmpeg itself reads a subtitle file through that name (a full path with a drive, a space and an apostrophe, run from the tools folder)' {
    $ff = Get-FullFfmpeg; if (-not $ff) { Skip 'the full ffmpeg build (tools/ffmpeg, the one that makes captions) is not on this PC'; return }
    if (-not (@(& $ff -hide_banner -filters 2>$null) -match '\ssubtitles\s')) { Skip 'this ffmpeg has no subtitles filter'; return }
    $d = Join-Path $csT "it's a folder"; New-Item -ItemType Directory -Force $d | Out-Null; $srt = Join-Path $d 'cap.srt'
    [IO.File]::WriteAllText($srt, "1`n00:00:00,000 --> 00:00:00,400`nHello`n")
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=c=black:s=160x90:d=0.5', '-vf', "subtitles=f=$(ConvertTo-ClipFilterPath $srt)", '-f', 'null', '-') 'Normal' $script:ToolsDir
    if ($r.ExitCode -ne 0) { throw "ffmpeg said: $($r.Error.Trim())" }
    $r2 = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=c=black:s=160x90:d=0.5', '-vf', "subtitles=f=$(Join-Path $csT 'missing.srt')", '-f', 'null', '-') 'Normal' $script:ToolsDir
    if ($r2.ExitCode -eq 0) { throw 'a missing subtitle file was not noticed, so the first run proves nothing' } }

# The three listeners with a stand-in for ffmpeg (no whisper model is needed): the stand-in reads the destination out of the
# filter as ffmpeg would and writes a subtitle file there.
function Invoke-CsListeners {
    $script:csCalls = New-Object Collections.ArrayList
    function Test-CaptionSupport { $true }
    function Get-FullFfmpeg { 'ffmpeg-stand-in' }
    function Get-AudioTrackIndex { 0 }
    function Invoke-ClipFfmpeg([string]$exe, [string[]]$ffArgs, [string]$priority = 'BelowNormal', [string]$workDir = $null) {
        $af = $ffArgs[[array]::IndexOf($ffArgs, '-af') + 1]
        if ($af -notmatch "destination=('(?:[^']|'\\\\\\'')*'|[^:]+):format=(\w+)") { throw "no destination in $af" }
        $dest = $Matches[1]; $fmt = $Matches[2]
        if ($dest.StartsWith("'")) { $dest = $dest.Substring(1, $dest.Length - 2).Replace("'\\\''", "'").Replace('\:', ':') } else { $dest = Join-Path $workDir $dest }
        [void]$script:csCalls.Add([pscustomobject]@{ Dest = $dest; Dir = $workDir; Af = $af })
        if ($script:csWrite) { [IO.File]::WriteAllText($dest, $(if ($fmt -eq 'text') { 'hello [MUSIC] there' } else { "1`n00:00:01,000 --> 00:00:02,000`nhello there`n" })) }
        return [pscustomobject]@{ ExitCode = 0; Error = '' }
    }
    $segs = @(Get-SpeechSegments 'a.mp4' 10 5); $text = Get-SpeechText 'a.mp4' 10 5; $cap = New-ClipCaptions 'a.mp4'
    return [pscustomobject]@{ Segs = $segs; Text = $text; Cap = $cap; Calls = @($script:csCalls) }
}
Check 'CLIP_WORK_DIR: Get-SpeechSegments, Get-SpeechText and New-ClipCaptions write there, ffmpeg still runs in tools\, and they read back what was heard' {
    $wd = Join-Path $csT "it's work"; $env:CLIP_WORK_DIR = $wd; $script:csWrite = $true
    try {
        $o = Invoke-CsListeners
        Equal $o.Calls.Count 3; foreach ($c in $o.Calls) { Equal ([IO.Path]::GetFullPath((Split-Path $c.Dest -Parent))) ([IO.Path]::GetFullPath($wd)); Equal $c.Dir $script:ToolsDir; if ($c.Af -notmatch 'model=models/') { throw "the model is no longer found from tools\: $($c.Af)" } }
        Equal $o.Segs.Count 1; Equal $o.Segs[0].Text 'hello there'; Equal $o.Segs[0].Start 11; Equal $o.Text 'hello there'
        if (-not [IO.Path]::IsPathRooted([string]$o.Cap)) { throw "captions: '$($o.Cap)' is not a full path" }
        Equal (Split-Path $o.Cap -Parent) $wd; Equal (Resolve-ClipWorkPath $o.Cap) $o.Cap
        if ([IO.File]::ReadAllText($o.Cap) -notmatch 'hello there') { throw 'the cleaned captions are not there' }
        Remove-Item -LiteralPath $o.Cap -Force
        Equal (@(Get-ChildItem -LiteralPath $wd -File).Count) 0      # the raw file and the two listening files were removed
    } finally { $env:CLIP_WORK_DIR = $null; $script:csWrite = $false } }
Check 'unset, the three listeners hand ffmpeg the same "work/<id>" names as before (nothing written: the stand-in only reads them)' {
    $script:csWrite = $false
    $o = Invoke-CsListeners
    Equal $o.Calls.Count 3
    foreach ($c in $o.Calls) { if ($c.Af -notmatch 'destination=work/[0-9a-f]{32}\.(srt|txt|raw\.srt):format=') { throw $c.Af }; Equal $c.Dir $script:ToolsDir }
    Equal $o.Segs.Count 0; Equal $o.Text ''; Equal ([string]$o.Cap) '' }
Check 'CLIP_CACHE_DIR: every cache kind goes under it' {
    $env:CLIP_CACHE_DIR = Join-Path $csT 'cache'
    try { Equal (Get-ClipCacheDir 'facebox') (Join-Path $env:CLIP_CACHE_DIR 'facebox'); Equal (Get-ClipCacheDir 'brandframes') (Join-Path $env:CLIP_CACHE_DIR 'brandframes'); Equal (Get-ClipCacheDir) $env:CLIP_CACHE_DIR
        if (-not [IO.Directory]::Exists((Join-Path $env:CLIP_CACHE_DIR 'facebox'))) { throw 'not made' } } finally { $env:CLIP_CACHE_DIR = $null } }
Check 'CLIP_CHAT_DIR: the chats folder is that one' { $env:CLIP_CHAT_DIR = Join-Path $csT 'chat'; try { Equal (Get-ClipChatDir) (Join-Path $csT 'chat') } finally { $env:CLIP_CHAT_DIR = $null } }
Check 'CLIP_FEEDBACK_DIR and CLIP_SEEN_FILE: a child script reads its rules, ideas and watched clips there' {
    $fb = Join-Path $csT 'feedback'; $seen = Join-Path $csT 'seen.json'
    $o = Read-CsChild (Invoke-CsChild @{ CLIP_FEEDBACK_DIR = $fb; CLIP_SEEN_FILE = $seen } 'Initialize-Feedback; "$script:FeedbackDir|$script:RulesFile|$script:IdeasFile|$script:SeenFile"')
    Equal $o "$fb|$(Join-Path $fb 'house-rules.txt')|$(Join-Path $fb 'app-ideas.txt')|$seen"
    if (-not (Test-Path (Join-Path $fb 'house-rules.txt'))) { throw 'the rules file was not made in the test folder' } }
Check 'CLIP_CAPCUT_DIR: the folder is found there, and nothing is sent into it while the project writer only knows the Windows folder' {
    $cc = Join-Path $csT 'capcut drafts'; $env:CLIP_CAPCUT_DIR = $cc
    try {
        Equal ([string](Get-CapCutDraftsDir)) ''      # not there yet: none
        $r = Send-ClipToCapCut (Join-Path $csT 'x.mp4') 'x' -AsResult; Equal $r.ok $false; Equal $r.said 'CapCut is not installed on this PC, so nothing was sent.'
        New-Item -ItemType Directory -Force $cc | Out-Null; Equal (Get-CapCutDraftsDir) $cc
        $takes = (Get-Command (Join-Path $root 'New-CapCutDraft.ps1')).Parameters.ContainsKey('DraftsRoot')
        if ($takes) { Skip 'New-CapCutDraft.ps1 now takes -DraftsRoot: a real send into the test folder is not checked here yet'; return }
        $r = Send-ClipToCapCut (Join-Path $csT 'x.mp4') 'x' -AsResult; Equal $r.ok $false; if ($r.said -notmatch '^Not available on this machine: sending to CapCut') { throw $r.said }
        Equal (Send-ClipToCapCut (Join-Path $csT 'x.mp4') 'x') $r.said
        Equal (@(Get-ChildItem -LiteralPath $cc -Force).Count) 0
    } finally { $env:CLIP_CAPCUT_DIR = $null } }

# ---------- a pretend Mac ----------
# The per-test Mac seam (Platform.ps1: CLIP_PLATFORM_TEST=1 with CLIP_PLATFORM=mac), set for one check and cleared, with a made-up home folder
# (Get-ClipDataDir stood in by $h, under this file's own temp folder): never the real profile.
function Invoke-CsAsMac([string]$HomeDir, [scriptblock]$Body) {
    $had = @($env:CLIP_PLATFORM, $env:CLIP_PLATFORM_TEST, $env:APPDATA, $env:CLIPSTUDIO_RECORDINGS)
    try {
        $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $env:APPDATA = $null; $env:CLIPSTUDIO_RECORDINGS = $null
        if (-not (Test-ClipIsMac) -or (Test-ClipIsWindows)) { throw 'the Mac seam is not active' }
        & { function Get-ClipDataDir { $HomeDir }; & $Body }
    } finally { $env:CLIP_PLATFORM = $had[0]; $env:CLIP_PLATFORM_TEST = $had[1]; $env:APPDATA = $had[2]; $env:CLIPSTUDIO_RECORDINGS = $had[3] }
}
Check 'a Mac: the Videos folder is ~/Movies, but the recordings folder is Clip Studio''s own ~/Movies/Clip Studio, made empty when it is not there (no APPDATA, no Streamlabs .ini asked)' {
    $h = Join-Path $csT 'home'; New-Item -ItemType Directory -Force (Join-Path $h 'Movies') | Out-Null
    Invoke-CsAsMac $h {
        $own = Join-Path (Join-Path $h 'Movies') 'Clip Studio'
        Equal (Get-ClipVideosDir) (Join-Path $h 'Movies'); Equal (Get-ClipOwnRecordingsDir) $own
        if ([IO.Directory]::Exists($own)) { throw 'the folder was there before it was asked for' }
        Equal (Get-RecordingFolder) $own
        if (-not [IO.Directory]::Exists($own)) { throw 'Clip Studio''s own folder was not made' }
        Equal (@(Get-ChildItem -LiteralPath $own -Force).Count) 0      # made empty: nothing written into it
        Equal (Get-RecordingFolder) $own      # asked again: the same folder, no error
        Equal (Get-HighlightsRoot) (Join-Path $own 'Highlights'); Equal (Get-PostedFolder) (Join-Path (Join-Path $own 'Highlights') 'Posted')
        Equal (@(Get-ChildItem -LiteralPath (Join-Path $h 'Movies') -Force | ForEach-Object { $_.Name }) -join '|') 'Clip Studio' } }
Check 'a Mac: a film directly in Movies is NOT listed as a recording (Home-Model.ps1 Get-HomeRecordings); one in Movies/Clip Studio is' {
    $h = Join-Path $csT 'home-films'; $mov = Join-Path $h 'Movies'; New-Item -ItemType Directory -Force $mov | Out-Null
    $film = Join-Path $mov '2026-01-02 03-04-05.mp4'; [IO.File]::WriteAllText($film, 'not a real film')      # named the way a recording is, so only the folder keeps it out
    . (Join-Path $root 'Home-Model.ps1')
    Invoke-CsAsMac $h {
        Equal (@(Get-HomeRecordings).Count) 0
        $rec = Join-Path (Get-RecordingFolder) '2026-02-03 04-05-06.mp4'; [IO.File]::WriteAllText($rec, 'a stand-in recording')
        Equal (@(Get-HomeRecordings | ForEach-Object { $_.File.FullName }) -join '|') $rec
        Equal (Find-HomeRecording '2026-01-02 03-04-05.mp4') $null }
    Equal ([IO.File]::ReadAllText($film)) 'not a real film'      # the film in Movies is untouched
    Equal (@(Get-ChildItem -LiteralPath $mov -Force | ForEach-Object { $_.Name } | Sort-Object) -join '|') '2026-01-02 03-04-05.mp4|Clip Studio' }
Check 'a Mac: CLIPSTUDIO_RECORDINGS still wins, and then Clip Studio''s own folder is not made' {
    $h = Join-Path $csT 'home-env'; New-Item -ItemType Directory -Force (Join-Path $h 'Movies') | Out-Null
    Invoke-CsAsMac $h {
        $env:CLIPSTUDIO_RECORDINGS = $csT; Equal (Get-RecordingFolder) $csT
        if ([IO.Directory]::Exists((Join-Path (Join-Path $h 'Movies') 'Clip Studio'))) { throw 'the own folder was made although CLIPSTUDIO_RECORDINGS names another' } } }
Check 'the pretend Mac never makes a folder in this PC''s real profile: with the real home it says no (Test-ClipMayMakeOwnFolder); a real Mac (no seam) always may' {
    $had = @($env:CLIP_PLATFORM, $env:CLIP_PLATFORM_TEST, $env:CLIP_UNDER_TESTS)
    try {
        $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'
        & { function Get-ClipDataDir { [Environment]::GetFolderPath('UserProfile') }; Equal (Test-ClipMayMakeOwnFolder) $false }
        $env:CLIP_PLATFORM_TEST = $null; $env:CLIP_PLATFORM = $null; $env:CLIP_UNDER_TESTS = $null; Equal (Test-ClipMayMakeOwnFolder) $true      # the real Mac, outside a test run (M20: the run's CLIP_UNDER_TESTS off in here)
    } finally { $env:CLIP_PLATFORM = $had[0]; $env:CLIP_PLATFORM_TEST = $had[1]; $env:CLIP_UNDER_TESTS = $had[2] } }
Check 'a Mac: the camera folder is Movies/Clip Studio/Camera, never Movies/Camera (a child that loads Common.ps1 under the Mac seam with a made-up home; nothing is made at load)' {
    $h = Join-Path $csT 'home-cam'; New-Item -ItemType Directory -Force $h | Out-Null
    $o = Read-CsChild (Invoke-CsChild @{ CLIP_PLATFORM_TEST = '1'; CLIP_PLATFORM = 'mac'; USERPROFILE = $h; HOME = $h; CLIPSTUDIO_RECORDINGS = '' } '"$script:CamDir|$(Get-ClipOwnRecordingsDir)"')
    $own = Join-Path (Join-Path $h 'Movies') 'Clip Studio'
    Equal $o "$(Join-Path $own 'Camera')|$own"
    $made = @(Get-ChildItem -LiteralPath $h -Force | ForEach-Object { $_.Name })      # PowerShell itself may keep its own folders in a home it is given (AppData): only Movies is this file's business
    if ($made -contains 'Movies') { throw "loading Common.ps1 made a Movies folder (the home holds: $($made -join ', '))" }
    [void]$script:csNotes.Add("a child given a made-up home left in it: $(if ($made.Count) { $made -join ', ' } else { 'nothing' }) (no Movies folder)") }
Check 'a Mac: CapCut''s folder is ~/Movies/CapCut/User Data/Projects/com.lveditor.draft when there; a send goes to the writer with that folder (-DraftsRoot), and with no clip file it says so and writes nothing' {
    $h = Join-Path $csT 'home2'; New-Item -ItemType Directory -Force $h | Out-Null
    & { function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }; function Get-ClipDataDir { $h }
        Equal ([string](Get-CapCutDraftsDir)) ''
        $r = Send-ClipToCapCut 'x.mp4' 'x' -AsResult; Equal $r.ok $false; Equal $r.said 'CapCut is not installed on this computer, so nothing was sent.'
        $d = Join-Path (Join-Path (Join-Path (Join-Path (Join-Path $h 'Movies') 'CapCut') 'User Data') 'Projects') 'com.lveditor.draft'; New-Item -ItemType Directory -Force $d | Out-Null
        Equal (Get-CapCutDraftsDir) $d
        $r = Send-ClipToCapCut 'x.mp4' 'x' -AsResult; Equal $r.ok $false; if ($r.said -notmatch '^CapCut could not take it: The clip file is gone') { throw $r.said }      # New-CapCutDraft.ps1 takes -DraftsRoot now (the join): the Mac folder is used; a missing clip is refused
        Equal (@(Get-ChildItem -LiteralPath $d -Force).Count) 0
        if (-not [IO.Directory]::Exists('/Applications/CapCut.app')) { Equal (Show-InCapCut) 'CapCut is not installed, so only the separate pieces were saved.' } } }

# ---------- the clip notes lock ----------
Check 'the notes lock: a write inside a held record write just runs (THE LOCK is re-entrant per runspace), and the busy and failing cases' {
    $mf = Join-Path $csT 'nest.json'
    Update-ClipMeta $mf 'a' @{ x = 1 }
    $r = Invoke-ClipRecordLocked { Update-ClipMeta $mf 'a' @{ y = 2 }; Invoke-ClipRecordLocked { 'deep' } }
    Equal $r 'deep'; $e = (Get-Content -LiteralPath $mf -Raw | ConvertFrom-ClipJson)[0]; Equal "$($e.x)$($e.y)" '12'; Equal ([bool]$script:ClipLocksHeld['ClipStudioClipNotes']) $false
    $err = ''; try { Invoke-ClipRecordLocked { throw 'its own fault' } } catch { $err = $_.Exception.Message }; Equal $err 'its own fault'; Equal ([bool]$script:ClipLocksHeld['ClipStudioClipNotes']) $false }
Check 'with Platform.ps1''s lock (a stand-in here): it is asked by name, the nested write asks the door again (the door, not this file, is re-entrant); busy = the old busy words, and Update-ClipMeta still writes' {
    $mf = Join-Path $csT 'filelock.json'; $script:csAsked = New-Object Collections.ArrayList; $script:csLockBusy = $false
    & { function Use-ClipFileLock([string]$Name, [int]$TimeoutMs = 10000, [scriptblock]$Script) { [void]$script:csAsked.Add("$Name/$TimeoutMs"); if ($script:csLockBusy) { throw "the lock $Name is busy" }; return (& $Script) }
        $r = Invoke-ClipRecordLocked { Update-ClipMeta $mf 'a' @{ y = 2 }; 'done' }
        Equal $r 'done'; Equal ($script:csAsked -join ',') 'ClipStudioClipNotes/15000,ClipStudioClipNotes/15000'
        $script:csLockBusy = $true
        $err = ''; try { Invoke-ClipRecordLocked { 'never' } } catch { $err = $_.Exception.Message }
        Equal $err 'The clip notes are busy with something else. Nothing was changed; try again in a moment.'
        Update-ClipMeta $mf 'a' @{ z = 3 }
        $e = (Get-Content -LiteralPath $mf -Raw | ConvertFrom-ClipJson)[0]; Equal "$($e.y)$($e.z)" '23'
        $script:csLockBusy = $false
        $err = ''; try { Invoke-ClipRecordLocked { throw 'its own fault' } } catch { $err = $_.Exception.Message }; Equal $err 'its own fault' }
    Equal ([bool]$script:ClipLocksHeld['ClipStudioClipNotes']) $false }
Check 'two processes: a write waits while another process holds the record lock, and neither change is lost' {
    $mf = Join-Path $csT 'two.json'; $flag = Join-Path $csT 'held.flag'
    Update-ClipMeta $mf 'a' @{ start = 1 }
    $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $p = Invoke-CsChild @{} "Invoke-ClipRecordLocked { [IO.File]::WriteAllText($(& $q $flag), '1'); Start-Sleep -Milliseconds 2500; Update-ClipMeta $(& $q $mf) 'a' @{ child = 1 } }; 'child done'"
    try {
        $until = (Get-Date).AddSeconds(60); while (-not (Test-Path $flag) -and (Get-Date) -lt $until -and -not $p.HasExited) { Start-Sleep -Milliseconds 50 }
        if (-not (Test-Path $flag)) { throw "the child never held the lock: $(Read-CsChild $p)" }
        $sw = [Diagnostics.Stopwatch]::StartNew(); Update-ClipMeta $mf 'a' @{ parent = 1 }; $ms = $sw.ElapsedMilliseconds
        Equal (Read-CsChild $p) 'child done'
        if ($ms -lt 1200) { throw "the write did not wait (it took $ms ms while the child held the lock for 2500 ms)" }
        $e = (Get-Content -LiteralPath $mf -Raw | ConvertFrom-ClipJson)[0]; Equal "$($e.start)$($e.child)$($e.parent)" '111'
        [void]$script:csNotes.Add("the second write waited $ms ms for the other process ($(if (Get-Command Use-ClipFileLock -CommandType Function -ErrorAction SilentlyContinue) { 'the lock file and, on Windows, the mutex' } else { 'the named mutex: Platform.ps1 has no Use-ClipFileLock yet' }))")
    } finally { if (-not $p.HasExited) { try { $p.Kill() } catch { } } } }
Check 'a Mac with the lock file: the named mutex is not taken (a write runs while another process holds the mutex)' {
    $mf = Join-Path $csT 'macmutex.json'; $flag = Join-Path $csT 'mutex.flag'
    $p = Invoke-CsChild @{} "`$m = New-Object Threading.Mutex(`$false, 'ClipStudioClipNotes'); [void]`$m.WaitOne(); [IO.File]::WriteAllText('$($flag -replace "'", "''")', '1'); Start-Sleep -Milliseconds 4000; `$m.ReleaseMutex(); 'released'"
    try {
        $until = (Get-Date).AddSeconds(60); while (-not (Test-Path $flag) -and (Get-Date) -lt $until -and -not $p.HasExited) { Start-Sleep -Milliseconds 50 }
        if (-not (Test-Path $flag)) { throw "the child never held the mutex: $(Read-CsChild $p)" }
        $ms = & { function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }
            function Use-ClipFileLock([string]$Name, [int]$TimeoutMs = 10000, [scriptblock]$Script) { return (& $Script) }
            $sw = [Diagnostics.Stopwatch]::StartNew(); Update-ClipMeta $mf 'a' @{ mac = 1 }; $sw.ElapsedMilliseconds }
        if ($ms -ge 2000) { throw "it waited $ms ms: the mutex was taken" }
        $e = (Get-Content -LiteralPath $mf -Raw | ConvertFrom-ClipJson)[0]; Equal $e.mac 1
        Equal (Read-CsChild $p) 'released'
    } finally { if (-not $p.HasExited) { try { $p.Kill() } catch { } } } }

Check 'nothing in this file wrote into tools\work' { Equal (Get-CsWorkList) $csWorkBefore }
foreach ($n in $script:csNotes) { Write-Output "  measured: $n" }
} finally {
    foreach ($n in $csSeams) { [Environment]::SetEnvironmentVariable($n, $csWas[$n], 'Process') }      # as the run had them
    try { Remove-Item -LiteralPath $csT -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}

if ($csAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
