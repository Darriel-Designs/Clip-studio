# The clip maker's shared pieces (engine build plan, piece P3): what Convert-Clip.ps1, Convert-Vertical.ps1, Make-Story.ps1,
# Make-AiCut.ps1, Make-FreeCut.ps1, Change-Clip.ps1, Chat-Clip.ps1 and Get-ClipCues.ps1 need to run the same on Windows and a Mac:
#   - a stop file a long script checks (Cancel), and a watcher that ends its ffmpeg / Claude children the moment it appears
#   - a progress file per run that any process can read (Get-ClipJobs), instead of a Windows process list
#   - one cross-process lock file in place of the named mutex StreamClipVerticalQueue
#   - the work, sounds and chat folders and the free cut's font files through seams, never tools\work or %WINDIR% by hand
#   - "is this file free to replace?" answered the way the replace itself will go (Test-ClipFileFree)
#   - the encoder: the graphics card's (NVENC) only where there can be one, a software one everywhere
# Dot-sourced AFTER Common.ps1 (it needs Platform.ps1's answers and $script:ToolsDir). Plain functions, no window.
# On Windows PowerShell 5.1, with no seam set and no -StopFile given, every answer is exactly what the scripts did before.
# ASCII-only source.

# ---------- stand-ins until P1 (Platform.ps1) and P2 (Common.ps1) land ----------
# Each is defined ONLY when the real one is not loaded, with the contract the engine build plan gives it, so the
# makers call the plan's names today and P1 / P2's own functions take over the moment they are merged (then these
# can be deleted). None of them changes a Windows answer.
if (-not (Get-Command Get-ClipWorkDir -ErrorAction SilentlyContinue)) {
    # P2: the folder the makers' temporary files go to. CLIP_WORK_DIR, else tools\work (as always).
    function Get-ClipWorkDir { $d = [string]$env:CLIP_WORK_DIR; if ($d) { return $d }; return (Join-Path $script:ToolsDir 'work') }
}
if (-not (Get-Command Get-ClipSoundsDir -ErrorAction SilentlyContinue)) {
    # item 14: the sound library. CLIP_SOUNDS_DIR, else tools\sounds (as always).
    function Get-ClipSoundsDir { $d = [string]$env:CLIP_SOUNDS_DIR; if ($d) { return $d }; return (Join-Path $script:ToolsDir 'sounds') }
}
if (-not (Get-Command Get-ClipChatDir -ErrorAction SilentlyContinue)) {
    # P2: the clip chat's folder. CLIP_CHAT_DIR, else <temp>\clip-chat (as always).
    function Get-ClipChatDir { $d = [string]$env:CLIP_CHAT_DIR; if ($d) { return $d }; return (Join-Path (Get-ClipTempDir) 'clip-chat') }
}
if (-not (Get-Command Get-ClipFontFile -ErrorAction SilentlyContinue)) {
    # P1: one of the three faces the free cut hands the AI (arialbd, impact, seguisb), or $null when this machine has
    # none. Windows: <Windows>\Fonts\<name>.ttf, the one place it was always taken from. A Mac: the same face under its
    # Mac file name in the Mac's font folders (Arial Bold and Impact ship with macOS; Segoe UI is Microsoft's and does not).
    function Get-ClipFontFile([ValidateSet('arialbd', 'impact', 'seguisb')][string]$Name) {
        if (Test-ClipIsWindows) { $p = Join-Path (@(Get-ClipFontDirs)[0]) "$Name.ttf"; if (Test-Path -LiteralPath $p) { return $p }; return $null }
        $mac = @{ arialbd = @('Arial Bold.ttf'); impact = @('Impact.ttf'); seguisb = @() }[$Name]
        foreach ($d in @(Get-ClipFontDirs)) { foreach ($n in @($mac) + @("$Name.ttf")) { $p = Join-Path $d $n; if (Test-Path -LiteralPath $p) { return $p } } }
        return $null
    }
}

# ---------- the work folder, and the names ffmpeg is given for the files in it ----------
# ffmpeg runs with tools as its working folder, and the makers hand it their own files as names relative to it
# ("work/<id>.ass") so a Windows drive colon never lands inside a filter graph. With the work folder where it always was
# the name stays exactly "work/<file>"; with CLIP_WORK_DIR somewhere else it is that file's full path, written the way
# a filter graph needs it (forward slashes; the colon and quote escaped for the filter's option and again for the graph,
# the comma, semicolon and brackets for the graph). Get-ClipWorkFull turns any such name back into the file's real path.
$script:ClipWorkFulls = @{}
function Get-ClipWorkFolder {
    $d = Get-ClipWorkDir
    if (-not [IO.Directory]::Exists($d)) { [void][IO.Directory]::CreateDirectory($d) }
    return $d
}
function Test-ClipWorkIsTools {
    $a = [IO.Path]::GetFullPath((Get-ClipWorkDir)).TrimEnd([char[]]'\/')
    $b = [IO.Path]::GetFullPath((Join-Path $script:ToolsDir 'work')).TrimEnd([char[]]'\/')
    $cmp = $(if (Test-ClipIsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal })
    return [string]::Equals($a, $b, $cmp)
}
# A full path written for a filter graph option (movie=..., subtitles=f=...), unquoted.
function ConvertTo-ClipFilterPath([string]$Path) {
    if (-not [IO.Path]::IsPathRooted($Path)) { return $Path }      # a name relative to tools is used as it always was
    $p = $Path -replace '\\', '/'
    $sb = New-Object Text.StringBuilder
    # the option level escapes : and ' with a backslash; the graph level then escapes that backslash, the quote again, and , ; [ ]
    foreach ($ch in $p.ToCharArray()) {
        if ($ch -eq [char]':') { [void]$sb.Append('\\:') } elseif ($ch -eq [char]"'") { [void]$sb.Append("\\\'") }
        elseif (',;[]'.IndexOf($ch) -ge 0) { [void]$sb.Append('\'); [void]$sb.Append($ch) } else { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}
# The name ffmpeg is given for a new file called $Leaf in the work folder (the folder is made if it is missing).
function Get-ClipWorkRel([string]$Leaf) {
    $dir = Get-ClipWorkFolder
    if (Test-ClipWorkIsTools) { return "work/$Leaf" }
    $full = Join-Path $dir $Leaf; $rel = ConvertTo-ClipFilterPath $full
    $script:ClipWorkFulls[$rel] = $full
    return $rel
}
# The real path of a name from Get-ClipWorkRel, or of any other name relative to tools (Common.ps1's caption files,
# Reaction-Picture.ps1's card pictures), or a full path given as it is.
function Get-ClipWorkFull([string]$Rel) {
    if (-not $Rel) { return $Rel }
    if ($script:ClipWorkFulls.ContainsKey($Rel)) { return $script:ClipWorkFulls[$Rel] }
    if ([IO.Path]::IsPathRooted($Rel)) { return $Rel }
    return (Join-Path $script:ToolsDir $Rel)
}
# The same for a file in the sound library, for a filter graph ('sounds/<file>' as always, or the seam's file).
function Get-ClipSoundRel([string]$File) {
    $d = Get-ClipSoundsDir
    $a = [IO.Path]::GetFullPath($d).TrimEnd([char[]]'\/'); $b = [IO.Path]::GetFullPath((Join-Path $script:ToolsDir 'sounds')).TrimEnd([char[]]'\/')
    if ([string]::Equals($a, $b, [StringComparison]::OrdinalIgnoreCase)) { return "sounds/$File" }
    return (ConvertTo-ClipFilterPath (Join-Path $d $File))
}

# ---------- the encoder ----------
# NVENC is NVIDIA's encoder: only Windows is ever asked (a Mac has no NVIDIA card, and asking costs an ffmpeg run).
function Test-ClipNvenc([string]$Exe) { if (-not (Test-ClipIsWindows)) { return $false }; return (Test-Nvenc $Exe) }
# The software encoder: libx264 exactly as always. Off Windows, when this ffmpeg was built without libx264 (an LGPL
# build), the Mac's own hardware encoder (VideoToolbox, in every macOS build of ffmpeg) at a bit rate near libx264's
# crf 20 for a 1080x1920 clip, so a make still runs; said once in the log by the caller's Write-Log if it is passed.
function Get-ClipSoftEncoder([string]$Exe) {
    $x264 = @('-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p')
    if (Test-ClipIsWindows) { return $x264 }
    $list = ''; try { $list = (& $Exe -hide_banner -encoders 2>$null) -join "`n" } catch { $list = '' }
    if ($list -match '\blibx264\b' -or $list -notmatch '\bh264_videotoolbox\b') { return $x264 }
    return @('-c:v', 'h264_videotoolbox', '-b:v', '12M', '-maxrate', '20M', '-bufsize', '40M', '-pix_fmt', 'yuv420p')
}

# ---------- the lock that keeps clip makes one at a time ----------
# A lock file under <temp>\clipstudio-locks, held open with no sharing for as long as the make runs: the next maker
# (any process, either PowerShell, either machine) waits until it is let go. Ending the holder in any way (even
# taskkill) lets it go, where an abandoned named mutex made the next WaitOne throw. The file itself is left in place:
# on a Mac a lock is tied to the file, and deleting it while another maker waits on it would let a third one in.
# Enter / Exit and not a script block on purpose: the clip maker's body is a thousand lines of script-scope code, and
# run inside another function's script block every local of that function (a stopwatch $sw, say) would shadow the
# body's own variable of the same name ($sw is the source width there).
# With P1's Platform.ps1 loaded (Get-ClipLockFile, Open-ClipLockStream) this is P1's own lock, file and opening alike, only
# without the script block, so it excludes Use-ClipFileLock of the same name; without it, the same file path opened the same way.
function Enter-ClipFileLock([Parameter(Mandatory = $true)][string]$Name, [int]$TimeoutMs = -1, [int]$PollMs = 250) {
    $p1 = [bool]((Get-Command Get-ClipLockFile -ErrorAction SilentlyContinue) -and (Get-Command Open-ClipLockStream -ErrorAction SilentlyContinue))
    if ($p1) { $path = Get-ClipLockFile $Name } else { $path = Join-Path (Join-Path (Get-ClipTempDir) 'clipstudio-locks') (($Name -replace '[^A-Za-z0-9_.-]', '_') + '.lock') }
    $dir = Split-Path $path -Parent; if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        if ($p1) { $h = Open-ClipLockStream $path; if ($h) { return $h } }
        else {
            try { return [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
            catch [IO.IOException] { } catch [UnauthorizedAccessException] { }      # held; or (Windows) being deleted by a holder that opened it DeleteOnClose
        }
        if (Test-ClipStop) { return $null }
        if ($TimeoutMs -ge 0 -and $clock.ElapsedMilliseconds -ge $TimeoutMs) { throw "the lock $Name is still held by another make after $TimeoutMs ms" }
        Start-Sleep -Milliseconds $PollMs
    }
}
function Exit-ClipFileLock($Handle) { if ($Handle) { try { $Handle.Dispose() } catch { Add-SilentError $_ } } }

# ---------- Cancel: the stop file ----------
# A page's Cancel writes the file named by the script's -StopFile. The script checks it between its steps
# (Test-ClipStop) and ends "cancelled" with exit code 3. While its ffmpeg or Claude is running the script is waiting
# on that child, so a watcher on its own thread ends the script's children (the whole tree: an ffmpeg a child
# PowerShell started too) as soon as the file is there, and keeps ending any new one; if the script has still not
# ended 15 seconds later the watcher ends it. With no -StopFile nothing here runs.
$script:ClipStopFile = ''; $script:ClipStopWatch = $null
$script:ClipCancelledCode = 3
# With -StopFile it asks that file (a caller with its own, as Home-Model's Test-RecordingStop); without, this script's own.
function Test-ClipStop([string]$StopFile = '') { $f = $(if ($StopFile) { $StopFile } else { $script:ClipStopFile }); return [bool]($f -and [IO.File]::Exists($f)) }
function Start-ClipStopWatch([string]$StopFile, [int]$GraceMs = 15000) {
    if (-not $StopFile) { return }
    $script:ClipStopFile = [IO.Path]::GetFullPath($StopFile)
    $watch = {
        param([string]$Stop, [int]$Me, [bool]$IsWin, [int]$Grace, [int]$Code)
        function Stop-Kids {
            $kids = @()
            # never the script's own console host: with it gone, the next program this process starts (taskkill) cannot start (measured 11-28)
            if ($IsWin) { $kids = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$Me AND Name<>'conhost.exe'" -ErrorAction SilentlyContinue | ForEach-Object { [int]$_.ProcessId }) }
            else { foreach ($l in @(& ps -A -o 'pid=,ppid=' 2>$null)) { if ([string]$l -match '^\s*(\d+)\s+(\d+)\s*$' -and [int]$Matches[2] -eq $Me) { $kids += [int]$Matches[1] } } }
            foreach ($k in $kids) {
                try { if ($IsWin) { & taskkill.exe /F /T /PID $k 2>$null | Out-Null } else { ([Diagnostics.Process]::GetProcessById($k)).Kill($true) } } catch { }
            }
        }
        while (-not [IO.File]::Exists($Stop)) { Start-Sleep -Milliseconds 250 }
        $until = [DateTime]::UtcNow.AddMilliseconds($Grace)
        while ([DateTime]::UtcNow -lt $until) { Stop-Kids; Start-Sleep -Milliseconds 400 }
        [Environment]::Exit($Code)
    }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($watch.ToString()).AddArgument($script:ClipStopFile).AddArgument([int]$PID).AddArgument([bool](Test-ClipIsWindows)).AddArgument($GraceMs).AddArgument($script:ClipCancelledCode)
    $script:ClipStopWatch = @{ PS = $ps; Handle = $ps.BeginInvoke() }
}
# The words a cancelled make ends with, the same everywhere.
function Get-ClipCancelledSaid([string]$What) { return "Cancelled: $What stopped. Nothing new was put in place; the clip as it was before is kept." }
# The arguments a maker passes on to the Convert-Clip.ps1 it starts, so a Cancel reaches that one too ('' with no stop file).
function Get-ClipStopArg { if ($script:ClipStopFile) { return " -StopFile `"$($script:ClipStopFile)`"" }; return '' }

# ---------- the progress file each run keeps ----------
# <temp>\clipstudio-jobs\<kind>-<key>.json = { pid; kind; recording; clip; stage; pct; said; started }, rewritten at each
# step and removed when the run ends. Any process can list the running makes with Get-ClipJobs: the web server, the
# hotkeys, the Windows app, whichever started them. key = the clip's file name (letters, digits, - and _) and the
# process id, so two runs never share a file. recording = the recording's file name ("<name>.mkv") when it is beside the
# Highlights folder, else the name of the folder the clip lives under in Highlights.
$script:ClipJobFile = ''; $script:ClipJobInfo = $null
# CLIP_JOBS_DIR moves it (P4's seam, Home-Model.ps1 Get-HomeJobsDir); After-Stream's after-stream-<key>.json files live there too and are listed.
function Get-ClipJobsDir { $d = [string]$env:CLIP_JOBS_DIR; if ($d) { return $d }; return (Join-Path (Get-ClipTempDir) 'clipstudio-jobs') }
function Get-ClipRecordingName([string]$ClipPath) {
    $d = Split-Path $ClipPath -Parent
    while ($d -and (Split-Path $d -Leaf) -in @('Formatted', 'AI cuts', 'Previous', 'Vertical', 'Posted', 'CapCut')) { $d = Split-Path $d -Parent }
    if (-not $d) { return '' }
    $rec = Split-Path $d -Leaf
    # the recording's own file name when it is there (Highlights sits beside the recordings): what Home-Model's Test-RecordingBusy compares
    $hl = Split-Path $d -Parent
    if ($hl -and (Split-Path $hl -Leaf) -eq 'Highlights') {
        $f = @(Get-ChildItem -LiteralPath (Split-Path $hl -Parent) -File -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -eq $rec -and $_.Extension -match '^\.(mp4|mkv|flv|mov)$' }) | Select-Object -First 1
        if ($f) { return $f.Name }
    }
    return $rec
}
function Set-ClipJobFile([string]$Stage, [int]$Pct = -1, [string]$Said = '', [string]$Kind = '', [string]$ClipPath = '') {
    try {
        if (-not $script:ClipJobInfo) {
            if (-not $Kind -or -not $ClipPath) { return }
            $dir = Get-ClipJobsDir; if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
            $key = (([IO.Path]::GetFileNameWithoutExtension($ClipPath)) -replace '[^\w\-]', '_') + '-' + $PID
            $script:ClipJobFile = Join-Path $dir "$Kind-$key.json"
            $script:ClipJobInfo = [ordered]@{ pid = [int]$PID; kind = $Kind; recording = (Get-ClipRecordingName $ClipPath); clip = [IO.Path]::GetFileName($ClipPath)
                stage = ''; pct = -1; said = ''; started = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss') }
        }
        $script:ClipJobInfo.stage = $Stage; $script:ClipJobInfo.pct = $Pct; $script:ClipJobInfo.said = $Said
        $tmp = $script:ClipJobFile + '.tmp'
        [IO.File]::WriteAllText($tmp, (ConvertTo-Json ([pscustomobject]$script:ClipJobInfo) -Compress), (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($script:ClipJobFile)) { [IO.File]::Delete($script:ClipJobFile) }
        [IO.File]::Move($tmp, $script:ClipJobFile)
    } catch { Add-SilentError $_ }
}
# A layout's name in plain words, as the Library shows it (Change-Clip.ps1's names), for the progress line.
function Get-ClipLayoutWords([string]$Layout) {
    $w = @{ hook = 'the Hook cut'; gameplay = 'Camera on top'; story = 'the Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'the mixed version'; alt = 'the other version'; captioned = 'the captioned version' }[$Layout]
    if ($w) { return $w }; return $Layout
}
function Remove-ClipJobFile { if ($script:ClipJobFile) { try { [IO.File]::Delete($script:ClipJobFile) } catch { Add-SilentError $_ } } }
# Every make running on this machine now, newest first: kind, pid, recording, clip, stage, pct (-1 = not known), said,
# started. A file whose process is gone (a make that was ended hard) is not listed and is removed.
function Get-ClipJobs {
    $dir = Get-ClipJobsDir; if (-not [IO.Directory]::Exists($dir)) { return @() }
    $out = New-Object Collections.ArrayList
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        $j = $null; try { $j = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-ClipJson } catch { continue }
        if (-not $j -or -not $j.pid) { continue }
        $alive = $false
        try {
            $p = [Diagnostics.Process]::GetProcessById([int]$j.pid)
            $alive = -not $p.HasExited
            if ($alive) { try { $st = [datetime]::Parse(([string]$j.started).Substring(0, 19), [Globalization.CultureInfo]::InvariantCulture); if ($p.StartTime -gt $st.AddSeconds(5)) { $alive = $false } } catch { } }
        } catch { $alive = $false }
        if (-not $alive) { try { [IO.File]::Delete($f.FullName) } catch { }; continue }
        $kind = [string]$j.kind; if (-not $kind) { $kind = ($f.BaseName -replace '-[^-]*$', '') }      # After-Stream's files name no kind: after-stream
        $pct = -1; if ($null -ne $j.pct -and [string]$j.pct -ne '') { $pct = [int]$j.pct }
        [void]$out.Add([pscustomobject][ordered]@{ kind = $kind; pid = [int]$j.pid; recording = [string]$j.recording; clip = [string]$j.clip; stage = [string]$j.stage; pct = $pct; said = [string]$j.said; started = [string]$j.started })
    }
    return @($out | Sort-Object started -Descending)
}

# ---------- is a made clip free to be replaced? ----------
# The makers replace a finished clip by moving the new file over it. On Windows that only works when every program
# that has it open allows it to be deleted (measured 11-28 on both PowerShells: a reader that shares Read/Write but not
# Delete blocks the move; one that also shares Delete does not); on a Mac it always works. The old test (open it with
# no sharing at all) also refused a reader that would not have blocked anything. This renames the file to a side name
# and straight back, which needs exactly what the move needs.
function Test-ClipFileFree([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { return $true }
    $side = $Path + '.free-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    try { [IO.File]::Move($Path, $side) } catch { return $false }
    for ($i = 0; $i -lt 20; $i++) { try { [IO.File]::Move($side, $Path); return $true } catch { Start-Sleep -Milliseconds 50 } }
    throw "the clip was moved to $side to test it and could not be moved back"
}
