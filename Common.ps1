# Shared helpers for the clip scripts: settings, tool paths, running ffmpeg.

$script:ClipRoot = $PSScriptRoot
. (Join-Path $PSScriptRoot 'Platform.ps1')      # what this machine is: the PowerShell running, temp, program names, data folders, hidden children, JSON dates
. (Join-Path $PSScriptRoot 'Image.ps1')      # pictures without System.Drawing (PowerShell 7 and a Mac); under 5.1 only Test-ClipDrawingRoute is asked
. (Join-Path $PSScriptRoot 'Text.ps1')      # measuring and drawing lettering from the font files (PowerShell 7 and a Mac); under 5.1 nothing in it runs unless asked
. (Join-Path $PSScriptRoot 'Vision.ps1')      # the text reader and face finder, one door each (Read-ClipFrameText, Find-ClipFaces): Windows' own, a 5.1 child under 7, a helper on a Mac
$script:ToolsDir = Join-Path $PSScriptRoot 'tools'
$script:SettingsFile = Join-Path $PSScriptRoot 'settings.json'; if ($env:CLIPSTUDIO_SETTINGS_FILE) { $script:SettingsFile = $env:CLIPSTUDIO_SETTINGS_FILE }      # the web server hands its own settings file to every child it starts (tests point it at a copy); unset, the app's own
$script:WhisperModelRel = 'models/ggml-small.en.bin'

# ---------- the app's own working folders (each one a seam a test can point elsewhere) ----------
# Unset, every answer is exactly the folder the app always used. Set, the app writes nothing into tools\ or %TEMP% for it.
#   CLIP_WORK_DIR   the work folder (subtitle and picture files a make writes and removes)   tools\work
#   CLIP_CACHE_DIR  the picture caches                                                       per kind, see Get-ClipCacheDir
#   CLIP_CHAT_DIR   the chats about a clip                                                   <temp>\clip-chat
# The work folder. Made when it is not there.
function Get-ClipWorkDir {
    $d = [string]$env:CLIP_WORK_DIR; if (-not $d) { $d = Join-Path $script:ToolsDir 'work' }
    if (-not [IO.Directory]::Exists($d)) { New-Item -ItemType Directory -Force $d | Out-Null }
    return $d
}
# True when the work folder is the app's own tools\work (CLIP_WORK_DIR unset, or naming that same folder).
function Test-ClipWorkDirUsual {
    $d = [string]$env:CLIP_WORK_DIR; if (-not $d) { return $true }
    $u = Join-Path $script:ToolsDir 'work'
    try { return ([IO.Path]::GetFullPath($d).TrimEnd('\', '/') -ieq [IO.Path]::GetFullPath($u).TrimEnd('\', '/')) } catch { return $false }
}
# A new file name in the work folder: Path (the file itself) and Rel (what is handed to ffmpeg, run in the tools folder).
# In tools\work both are what the app always wrote: Rel 'work/<id><ext>', Path the tools folder joined with it. Elsewhere Rel is
# the full path: hand it to ffmpeg through ConvertTo-ClipFilterPath, and back to a file through Resolve-ClipWorkPath.
function New-ClipWorkFile([string]$Ext = '') {
    $name = [Guid]::NewGuid().ToString('N') + $Ext
    if (Test-ClipWorkDirUsual) { [void](Get-ClipWorkDir); $rel = "work/$name"; return [pscustomobject]@{ Path = (Join-Path $script:ToolsDir $rel); Rel = $rel } }
    $p = Join-Path (Get-ClipWorkDir) $name
    return [pscustomobject]@{ Path = $p; Rel = $p }
}
# The file a work name stands for: a name relative to the tools folder (as the app always had them), or a full path as it is.
function Resolve-ClipWorkPath([string]$Rel) { if ([IO.Path]::IsPathRooted($Rel)) { return $Rel }; return (Join-Path $script:ToolsDir $Rel) }
# A file name written into an ffmpeg filter option (whisper's destination, subtitles' f). A name relative to the tools folder is
# left exactly as it is. A full path gets forward slashes, its colons escaped and single quotes round it (and a quote inside it
# escaped for both of ffmpeg's levels), so a drive letter, a space or an apostrophe in the folder cannot break the filter.
function ConvertTo-ClipFilterPath([string]$Rel) {
    if (-not [IO.Path]::IsPathRooted($Rel)) { return $Rel }
    $p = ($Rel -replace '\\', '/') -replace ':', '\:'
    return ("'" + (($p -split "'") -join "'\\\''") + "'")
}
# A picture cache folder, made when it is not there. With CLIP_CACHE_DIR: that folder (and <kind> under it). Unset, where each
# cache always was: brandframes and recthumbs in tools\, anything else under <temp>\clip-review (facebox, preview, thumbs...).
function Get-ClipCacheDir([string]$Kind = '') {
    $base = [string]$env:CLIP_CACHE_DIR
    if ($base) { $d = $(if ($Kind) { Join-Path $base $Kind } else { $base }) }
    elseif ($Kind -in 'brandframes', 'recthumbs') { $d = Join-Path $script:ToolsDir $Kind }
    else { $d = Join-Path (Get-ClipTempDir) 'clip-review'; if ($Kind) { $d = Join-Path $d $Kind } }
    if (-not [IO.Directory]::Exists($d)) { New-Item -ItemType Directory -Force $d | Out-Null }
    return $d
}
# The folder the chats about each clip are kept in (one <clip>.json each). Not made here: the chat that writes makes it.
function Get-ClipChatDir { $d = [string]$env:CLIP_CHAT_DIR; if ($d) { return $d }; return (Join-Path (Get-ClipTempDir) 'clip-chat') }
# The user's own videos folder: Windows' Videos (as the app always asked), a Mac's Movies, elsewhere what .NET says or ~/Videos.
function Get-ClipVideosDir {
    if (Test-ClipIsWindows) { return [Environment]::GetFolderPath('MyVideos') }
    $h = Get-ClipDataDir 'Home'
    if (Test-ClipIsMac) { return (Join-Path $h 'Movies') }
    $v = [Environment]::GetFolderPath('MyVideos'); if ($v) { return $v }
    return (Join-Path $h 'Videos')
}
# Clip Studio's OWN recordings folder off Windows: <videos>/Clip Studio (a Mac: ~/Movies/Clip Studio). The bare Movies folder holds the owner's
# own films, so it is never taken as the recordings folder. Only the name is given here; Get-RecordingFolder makes it when it is asked for.
function Get-ClipOwnRecordingsDir { return (Join-Path (Get-ClipVideosDir) 'Clip Studio') }

# ---------- the clip notes lock ----------
# One writer at a time on any clips.json, across every process of the app (the web server's runspaces, the jobs, the hotkeys,
# the windows): the clip notes' lock ClipStudioClipNotes, through THE LOCK's one door (Platform.ps1 Use-ClipFileLock): on Windows the
# named mutex the app always took, then the lock file; elsewhere the lock file. The door is re-entrant per runspace, so a call made while
# it is held (a record write that saves through Update-ClipMeta, a stage save around it) just runs. Every ClipStudioClipNotes site calls
# this function (Update-ClipMeta, Clip-Record.ps1, Stages.ps1 Invoke-StageLocked), never the door or a mutex itself.
# -TimeoutMs: how long to wait. Busy after that: -RunIfBusy runs the script anyway (what Update-ClipMeta always did), otherwise
# it throws the old busy words and nothing is changed. Returns what the script returns.
function Use-ClipNotesLock([Parameter(Mandatory = $true)][scriptblock]$Script, [int]$TimeoutMs = 15000, [switch]$RunIfBusy) {
    $cnlBody = $Script; $cnlBusy = 'The clip notes are busy with something else. Nothing was changed; try again in a moment.'
    $cnlState = @{ Ran = $false }
    try { return (Use-ClipFileLock -Name 'ClipStudioClipNotes' -TimeoutMs $TimeoutMs -Script { $cnlState.Ran = $true; & $cnlBody }) }
    catch {
        if ($cnlState.Ran) { throw }      # the script itself failed: its own error
        if (-not $RunIfBusy) { throw $cnlBusy }
        return (& $cnlBody)
    }
}

function Get-ClipSettings {
    # blur / crop are the old names for the Fit / Fill layouts; kept so older scripts keep working.
    $s = [ordered]@{ blur = $true; crop = $true; captions = $true; highlightCount = 8; highlightSeconds = 45
                     smartPicks = $true; aiPicks = $true; editKit = $true; ratio = '9:16'; layoutFill = $null; layoutFit = $null; layoutGameplay = $false; layoutStory = $false; fitCrop = 'original'
                     focus = ''; captionStyle = 'classic'; hook = $true; hookText = ''   # moments to favour; caption look (Caption-Styles.ps1); headline on formatted clips
                     cam = [pscustomobject]@{ x = 0; y = 0; w = 0; h = 0 } }
    if (Test-Path $script:SettingsFile) {
        try {
            $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-ClipJson
            foreach ($k in @($s.Keys)) { if ($null -ne $j.$k) { $s[$k] = $j.$k } }
        } catch {}
    }
    if ($null -eq $s.layoutFill) { $s.layoutFill = [bool]$s.crop }
    if ($null -eq $s.layoutFit) { $s.layoutFit = [bool]$s.blur }
    return [pscustomobject]$s
}

# Asks Streamlabs where the facecam sits in the current scene. Returns x/y/w/h in a 1920x1080 picture, or $null.
function Get-FacecamFromStreamlabs {
    function Invoke-SlobsCall([string]$resource, [string]$method, [string]$argsJson = '[]') {
        $pipe = New-Object IO.Pipes.NamedPipeClientStream('.', 'slobs', [IO.Pipes.PipeDirection]::InOut, [IO.Pipes.PipeOptions]::Asynchronous)
        try {
            $pipe.Connect(2000); $w = New-Object IO.StreamWriter($pipe); $r = New-Object IO.StreamReader($pipe)
            $w.WriteLine('{"jsonrpc":"2.0","id":1,"method":"' + $method + '","params":{"resource":"' + $resource + '","args":' + $argsJson + '}}'); $w.Flush()
            $t = $r.ReadLineAsync(); if ($t.Wait(8000)) { return ($t.Result | ConvertFrom-Json).result }
        } finally { $pipe.Dispose() }
    }
    try {
        $scene = Invoke-SlobsCall 'ScenesService' 'activeScene'
        $canvasW = 1920.0; $canvasH = 1080.0
        $best = $null; $bestArea = 0
        foreach ($n in $scene.nodes) {
            if (-not $n.visible -or $n.display -eq 'vertical') { continue }
            $src = Invoke-SlobsCall 'SourcesService' 'getSource' ("[`"$($n.sourceId)`"]")
            if (-not $src -or $src.width -le 0 -or $src.type -notin 'dshow_input', 'browser_source', 'ffmpeg_source', 'ndi_source') { continue }
            $c = $n.transform.crop
            $w = ($src.width - $c.left - $c.right) * $n.transform.scale.x; $h = ($src.height - $c.top - $c.bottom) * $n.transform.scale.y
            $x = [Math]::Max(0, $n.transform.position.x); $y = [Math]::Max(0, $n.transform.position.y)
            $w = [Math]::Min($w, $canvasW - $x); $h = [Math]::Min($h, $canvasH - $y)
            $area = $w * $h
            # The facecam is the biggest video source that is clearly smaller than the whole picture.
            if ($area -gt $bestArea -and $area -lt 0.5 * $canvasW * $canvasH -and $w -gt 40 -and $h -gt 40) { $bestArea = $area; $best = [pscustomobject]@{ x = [int]$x; y = [int]$y; w = [int]$w; h = [int]$h } }
        }
        return $best
    } catch { return $null }
}

# Saves a text file so that it is never left half-written: the new text goes to a side file first and is swapped in
# as one step. If another part of the app has the file open for a moment, it tries again a few times.
function Save-TextSafe([string]$Path, [string]$Text) {
    $enc = New-Object Text.UTF8Encoding($false); $tmp = "$Path.$PID.tmp"; $last = $null
    for ($i = 0; $i -lt 8; $i++) {
        try {
            [IO.File]::WriteAllText($tmp, $Text, $enc)
            if ([IO.File]::Exists($Path)) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) } else { [IO.File]::Move($tmp, $Path) }
            return
        } catch { $last = $_; Start-Sleep -Milliseconds (40 * ($i + 1)) }
    }
    try { [IO.File]::Delete($tmp) } catch { }
    throw "Could not save $(Split-Path $Path -Leaf): $($last.Exception.Message)"
}
# Reads a whole text file as UTF-8 (a byte-order mark is not part of the text) while another part of the app may be replacing it
# (Save-TextSafe swaps a side file in; M28): the file is opened so that the writer can still replace or remove it, and a moment's
# "being used by another process", or the instant inside the swap when it cannot be opened, is tried again: six tries, about half a
# second in all. After the last try that error is thrown as it came, so a caller's catch sees a real lock as before. An empty file
# gives nothing, as Get-Content -Raw does. A caller still asks Test-Path first: a file that is not there is an error here.
function Read-TextShared([string]$Path) {
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path); $last = $null
    for ($i = 0; $i -lt 6; $i++) {
        if ($i) { Start-Sleep -Milliseconds (30 * $i) }
        $fs = $null; $sr = $null; $text = $null
        try {
            $fs = [IO.File]::Open($full, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
            $sr = New-Object IO.StreamReader($fs, (New-Object Text.UTF8Encoding($false)), $true)
            $text = $sr.ReadToEnd()
        } catch [IO.IOException], [UnauthorizedAccessException] { $last = $_; continue }
        finally { if ($sr) { $sr.Dispose() } elseif ($fs) { $fs.Dispose() } }
        if ($text.Length) { return $text }
        return
    }
    throw $last
}
# True when the file is there, and a file that is being replaced is not taken for missing (M28b): on Windows File.Replace leaves an
# instant in which Test-Path and File.Exists answer no. So when the file's folder is there and was changed in the last 2 s (a replace
# changes it), it looks again every 10 ms or so for 120 ms (two looks at 40 and 120 ms still missed it 1 time in 150 against a writer
# swapping a small file 350 times a second). No folder (a recording never clipped), or a folder nobody changed for 2 s (a find that found
# nothing, a run waiting at Story), answers at once.
function Test-FileSteady([string]$Path) {
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if ([IO.File]::Exists($full)) { return $true }
    $dir = [IO.Path]::GetDirectoryName($full)
    if (-not $dir -or -not [IO.Directory]::Exists($dir)) { return $false }
    try { if (([DateTime]::UtcNow - [IO.Directory]::GetLastWriteTimeUtc($dir)).TotalSeconds -gt 2) { return $false } } catch { return $false }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt 120) { Start-Sleep -Milliseconds 10; if ([IO.File]::Exists($full)) { return $true } }
    return $false
}
# ---------- the camera recorded on its own ----------
# Streamlabs bakes the camera into the stream picture, so in a clip it can only be moved as a box. When
# "camRecord" is on, Clip Studio records the camera itself (Cam-Record.ps1) next to the Streamlabs recording:
# the creator on their green screen, full frame, no game. The clip maker then removes the green and can put the
# creator anywhere at any size. Camera files live in Videos\Camera and carry real clock times, so they can be
# lined up with the recording; the fine alignment is done by matching the sound of the creator's voice.
$script:CamDir = $(if (Test-ClipIsWindows) { Join-Path (Get-ClipVideosDir) 'Camera' } else { Join-Path (Get-ClipOwnRecordingsDir) 'Camera' })      # Videos\Camera on Windows as always; off Windows Movies/Clip Studio/Camera, never the bare Movies folder (only the name: nothing is made at load)
# One call to Streamlabs Desktop over its control channel. Returns the answer, or $null when Streamlabs is not running.
function Invoke-SlobsCall([string]$resource, [string]$method, $callArgs = @()) {
    $pipe = New-Object IO.Pipes.NamedPipeClientStream('.', 'slobs', [IO.Pipes.PipeDirection]::InOut, [IO.Pipes.PipeOptions]::Asynchronous)
    try {
        $pipe.Connect(2500); $w = New-Object IO.StreamWriter($pipe); $r = New-Object IO.StreamReader($pipe)
        $w.WriteLine((@{ jsonrpc = '2.0'; id = 1; method = $method; params = @{ resource = $resource; args = @($callArgs) } } | ConvertTo-Json -Compress -Depth 8)); $w.Flush()
        $task = $r.ReadLineAsync(); if (-not $task.Wait(8000)) { return $null }
        return ($task.Result | ConvertFrom-Json)
    } catch { return $null } finally { $pipe.Dispose() }
}
function Get-CamDevices {
    $ff = Get-FullFfmpeg; if (-not $ff) { return @() }
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $ff; $psi.Arguments = '-hide_banner -list_devices true -f dshow -i dummy'
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi); $err = $p.StandardError.ReadToEnd(); [void]$p.WaitForExit(8000)
    $video = @(); $audio = @()
    foreach ($m in [regex]::Matches($err, '"([^"]+)"\s+\((video|audio)\)')) { if ($m.Groups[2].Value -eq 'video') { $video += $m.Groups[1].Value } else { $audio += $m.Groups[1].Value } }
    return [pscustomobject]@{ Video = @($video | Where-Object { $_ -notmatch 'Virtual' -or $_ -match 'Streamlabs' }); Audio = $audio }
}
function Get-CamSettings {
    $j = $null; try { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } catch { }
    return [pscustomobject]@{ On = [bool]($j -and $j.camRecord -eq $true); Device = ([string]$j.camDevice).Trim() }
}
# The first-frame clock time and length of a camera file, in seconds since 1970 (the files keep real clock times).
function Get-CamFileTimes([string]$file) {
    $ff = Get-FullFfmpeg; if (-not $ff) { return $null }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    try {
        $o = & (Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=start_time,duration -of csv=p=0 $file | Select-Object -First 1
        $a = [double]::Parse(($o -split ',')[0], $inv); $b = [double]::Parse(($o -split ',')[1], $inv)
        return [pscustomobject]@{ Start = $a; End = $(if ($b -gt $a) { $b } else { $a + $b }) }      # with clock times kept, "duration" is the end time
    } catch { return $null }
}
# The camera file that was running at a given clock time, and how far into it that time is.
# $clock is seconds since 1970.
function Find-CamTake([double]$clock) {
    if (-not (Test-Path $script:CamDir)) { return $null }
    foreach ($f in (Get-ChildItem $script:CamDir -File -Filter 'cam *.mkv' | Sort-Object LastWriteTime -Descending | Select-Object -First 40)) {
        $t = Get-CamFileTimes $f.FullName; if (-not $t) { continue }
        if ($t.Start -le $clock -and $t.End -ge $clock + 3) { return [pscustomobject]@{ File = $f.FullName; At = ($clock - $t.Start); Length = ($t.End - $t.Start) } }
    }
    return $null
}
# When a recording started, as a clock time. The file's creation time is exact; the name is to the second.
function Get-RecordingStart([string]$recBase) {
    $folder = Get-RecordingFolder
    foreach ($ext in 'mp4', 'mkv', 'mov') { $p = Join-Path $folder "$recBase.$ext"; if (Test-Path $p) { return ([DateTimeOffset](Get-Item $p).CreationTimeUtc).ToUnixTimeMilliseconds() / 1000.0 } }
    try { $d = [DateTime]::ParseExact($recBase, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture); return ([DateTimeOffset]$d).ToUnixTimeMilliseconds() / 1000.0 } catch { return $null }
}
# How far two sounds are apart. Both are reduced to loudness 100 times a second and slid against each other.
# Returns the seconds to ADD to $startB so that B lines up with A, or $null when they do not clearly match.
if (-not ('ClipStudio.Lag' -as [type])) {
    Add-Type -TypeDefinition @"
namespace ClipStudio { public static class Lag {
  public static double[] Envelope(byte[] raw, int step) { int n = raw.Length / 2 / step; double[] e = new double[n]; for (int i = 0; i < n; i++) { double s = 0; for (int k = 0; k < step; k++) { int o = (i * step + k) * 2; short v = (short)(raw[o] | (raw[o + 1] << 8)); s += v < 0 ? -v : v; } e[i] = s / step; } double m = 0; for (int i = 0; i < n; i++) m += e[i]; m /= (n > 0 ? n : 1); for (int i = 0; i < n; i++) e[i] -= m; return e; }
  public static double[] Best(double[] a, double[] b) { int span = b.Length - a.Length; if (span < 1 || a.Length < 50) return new double[] { 0, 0 }; double na = 0; for (int i = 0; i < a.Length; i++) na += a[i] * a[i]; double best = -2, second = -2; int bestK = 0;
    for (int k = 0; k <= span; k++) { double c = 0, nb = 0; for (int i = 0; i < a.Length; i++) { double y = b[i + k]; c += a[i] * y; nb += y * y; } double r = (na > 0 && nb > 0) ? c / System.Math.Sqrt(na * nb) : 0; if (r > best) { if (System.Math.Abs(k - bestK) > 15) second = best; best = r; bestK = k; } else if (r > second && System.Math.Abs(k - bestK) > 15) second = r; }
    return new double[] { bestK, best, second }; } } }
"@
}
function Find-AudioLag([string]$fileA, [double]$startA, [string]$mapA, [string]$fileB, [double]$startB, [double]$length, [double]$maxLag = 2.5) {
    $ff = Get-FullFfmpeg; if (-not $ff) { return $null }
    $inv = [Globalization.CultureInfo]::InvariantCulture; $f = { param([double]$x) $x.ToString('0.###', $inv) }
    $ra = Join-Path (Get-ClipTempDir) ("clip-lag-" + [Guid]::NewGuid().ToString('N') + '-a.raw'); $rb = $ra -replace '-a\.raw$', '-b.raw'
    try {
        $bFrom = [Math]::Max(0.0, $startB - $maxLag); $lead = $startB - $bFrom
        [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', (& $f $startA), '-t', (& $f $length), '-i', $fileA, '-map', $mapA, '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', $ra) 'BelowNormal')
        [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', (& $f $bFrom), '-t', (& $f ($length + $lead + $maxLag)), '-i', $fileB, '-map', '0:a:0', '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', $rb) 'BelowNormal')
        if (-not (Test-Path $ra) -or -not (Test-Path $rb)) { return $null }
        $ea = [ClipStudio.Lag]::Envelope([IO.File]::ReadAllBytes($ra), 80); $eb = [ClipStudio.Lag]::Envelope([IO.File]::ReadAllBytes($rb), 80)
        $r = [ClipStudio.Lag]::Best($ea, $eb)
        if ($r[1] -lt 0.35 -or ($r[1] - $r[2]) -lt 0.05) { return $null }      # no clear single match (silence, or the camera mic heard something else)
        return [Math]::Round($r[0] / 100.0 - $lead, 2)
    } catch { return $null } finally { Remove-Item $ra, $rb -Force -ErrorAction SilentlyContinue }
}
# The green of the green screen in a camera file: the average of the clearly green pixels of one frame.
# Returns @{ Colour = '0xRRGGBB'; Share = part of the picture that is green }, or $null when there is too little green to cut round.
function Get-CamKey([string]$camFile, [double]$at = 5) {
    $ff = Get-FullFfmpeg; if (-not $ff) { return $null }
    $raw = Join-Path (Get-ClipTempDir) ("clip-key-" + [Guid]::NewGuid().ToString('N') + '.raw')
    try {
        [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([string][int]$at), '-i', $camFile, '-frames:v', '1', '-vf', 'scale=96:54', '-pix_fmt', 'rgb24', '-f', 'rawvideo', $raw) 'BelowNormal')
        if (-not (Test-Path $raw)) { return $null }
        $b = [IO.File]::ReadAllBytes($raw); $n = 0; $sr = 0; $sg = 0; $sb = 0; $px = [int]($b.Length / 3)
        for ($i = 0; $i -lt $px; $i++) { $r = $b[$i * 3]; $g = $b[$i * 3 + 1]; $bl = $b[$i * 3 + 2]; if ($g -gt 70 -and $g -gt $r * 1.35 -and $g -gt $bl * 1.35) { $n++; $sr += $r; $sg += $g; $sb += $bl } }
        if ($px -eq 0 -or $n / $px -lt 0.2) { return $null }
        return [pscustomobject]@{ Colour = ('0x{0:X2}{1:X2}{2:X2}' -f [int]($sr / $n), [int]($sg / $n), [int]($sb / $n)); Share = [Math]::Round($n / $px, 2) }
    } catch { return $null } finally { Remove-Item $raw -Force -ErrorAction SilentlyContinue }
}
# Everything the clip maker needs to put the cut-out camera on one clip: the camera file, the second in it
# where this clip starts, and the green to remove. $null when there is no camera file for it, or no green screen.
# The result is kept with the clip's notes so the sound matching is done once.
function Get-ClipCam([IO.FileInfo]$clip, $meta) {
    if ($clip.BaseName -notmatch '^(?<rec>\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}) highlight \d+ at (?<h>\d+)-(?<m>\d{2})-(?<s>\d{2})$') { return $null }
    $lead = 0.0; if ($meta -and $meta.leadAdded) { $lead = [double]$meta.leadAdded }
    $c = $null; if ($meta) { $c = $meta.camSync }
    if ($c -and [string]$c.file -and (Test-Path ([string]$c.file)) -and [Math]::Abs([double]$c.lead - $lead) -lt 0.05) { return [pscustomobject]@{ File = [string]$c.file; At = [double]$c.at; Key = [string]$c.key; Matched = [bool]$c.matched } }
    $recStart = Get-RecordingStart $Matches['rec']; if ($null -eq $recStart) { return $null }
    $clipAt = [int]$Matches['h'] * 3600 + [int]$Matches['m'] * 60 + [int]$Matches['s'] - $lead
    $take = Find-CamTake ($recStart + $clipAt); if (-not $take) { return $null }
    $at = $take.At
    $key = Get-CamKey $take.File ([Math]::Max(1, $at + 2)); if (-not $key) { return $null }
    $map = if ((Get-AudioTrackCount $clip.FullName) -ge 3) { '0:a:1' } else { '0:a:0' }      # the mic track when there is one
    $lag = Find-AudioLag $clip.FullName 0 $map $take.File $at 25 2.5
    if ($null -ne $lag) { $at += $lag }
    $out = [pscustomobject]@{ File = $take.File; At = [Math]::Round($at, 2); Key = $key.Colour; Matched = ($null -ne $lag) }
    try { Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ camSync = [pscustomobject]@{ file = $out.File; at = $out.At; key = $out.Key; matched = $out.Matched; lead = $lead } } } catch { Add-SilentError $_ }
    return $out
}
# The part of a filter graph that makes the cut-out: takes input $in (the camera file), keeps the listed pieces
# (each @(from, to) in camera seconds, played one after another), removes the green and sizes it.
# $place: left, centre or right. $size: S, M or L. Returns @{ Chain = '...[camk]'; X; Y } to overlay at.
function Get-CamCutout([string]$in, $pieces, [string]$key, [int]$W, [int]$H, [string]$place, [string]$size, [double]$shift = 0, $crop = $null) {
    $inv = [Globalization.CultureInfo]::InvariantCulture; $f = { param([double]$x) $x.ToString('0.###', $inv) }
    # $crop (l, t, r, b in pixels of a 1920x1080 camera picture) trims the room beside the green screen first.
    $cl = 0; $ct = 0; $cr = 0; $cb = 0; if ($crop) { $cl = [Math]::Max(0, [int]$crop.l); $ct = [Math]::Max(0, [int]$crop.t); $cr = [Math]::Max(0, [int]$crop.r); $cb = [Math]::Max(0, [int]$crop.b) }
    if ($cl + $cr -gt 0) { $in4 = [int]((1920 - $cl - $cr) * 0.07); $cl += $in4; $cr += $in4 }      # a little extra off each side: the very edge of a green screen is its frame, which is not green
    $srcW = [Math]::Max(200, 1920 - $cl - $cr); $srcH = [Math]::Max(200, 1080 - $ct - $cb)
    $hC = [int]([Math]::Floor($H * $(switch ($size) { 'S' { 0.34 } 'L' { 0.58 } default { 0.45 } }) / 2) * 2); $wC = [int]([Math]::Floor($hC * $srcW / $srcH / 2) * 2)
    $cx = $W * $(switch ($place) { 'right' { 0.73 } 'centre' { 0.5 } default { 0.27 } })
    $pieces = @($pieces); $chain = ''
    if ($pieces.Count -eq 1) { $chain = "[$in]trim=start=$(& $f $pieces[0][0]):end=$(& $f $pieces[0][1]),setpts=PTS-STARTPTS" }
    else {
        $chain = "[$in]split=$($pieces.Count)" + ((0..($pieces.Count - 1) | ForEach-Object { "[cs$_]" }) -join '') + ';'
        for ($i = 0; $i -lt $pieces.Count; $i++) { $chain += "[cs$i]trim=start=$(& $f $pieces[$i][0]):end=$(& $f $pieces[$i][1]),setpts=PTS-STARTPTS[ct$i];" }
        $chain += ((0..($pieces.Count - 1) | ForEach-Object { "[ct$_]" }) -join '') + "concat=n=$($pieces.Count):v=1:a=0"
    }
    if ($shift -gt 0) { $chain += ",setpts=PTS+$(& $f $shift)/TB" }      # the piece starts this many seconds into the finished clip
    if ($cl + $ct + $cr + $cb -gt 0) { $chain += ",scale=1920:1080,crop=$($srcW):$($srcH):$($cl):$($ct)" }
    $chain += ",scale=$($wC):$($hC):flags=bicubic,format=yuva420p,chromakey=$($key):0.16:0.07,despill=type=green[camk]"
    return [pscustomobject]@{ Chain = $chain; X = [int]($cx - $wC / 2); Y = ($H - $hC) }
}
# ---------- the notes kept with each found clip (clips.json) ----------
# Several parts of the app change these notes at the same moment (the window, the clip maker, the AI editors).
# Every change goes through here: one at a time, the newest version is read first, and only the named fields are
# changed. So nobody can overwrite what someone else just saved. A value of $null removes the field.
# -Replace: the clip's notes are started afresh with only these fields (the AI's own cut plans a clip from nothing,
# so what an earlier plan left must not linger).
function Update-ClipMeta([string]$MetaFile, [string]$ClipBase, [hashtable]$Values, [switch]$OnlyIfExists, [switch]$Replace) {
    # the lock (Use-ClipNotesLock) waits up to 15 s as it always did, and then writes anyway; the script reads only $cumArgs, so no
    # variable of the lock's own can stand in for one of these
    $cumArgs = @{ MetaFile = $MetaFile; ClipBase = $ClipBase; Values = $Values; OnlyIfExists = [bool]$OnlyIfExists; Replace = [bool]$Replace }
    [void](Use-ClipNotesLock -TimeoutMs 15000 -RunIfBusy -Script {
        $all = @(); if ([IO.File]::Exists($cumArgs.MetaFile)) { try { $all = @((Get-Content -LiteralPath $cumArgs.MetaFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { $all = @() } }
        $e = $all | Where-Object { $_.clip -eq $cumArgs.ClipBase } | Select-Object -First 1
        if (-not $e) { if ($cumArgs.OnlyIfExists) { return }; $e = [pscustomobject]@{ clip = $cumArgs.ClipBase }; $all += $e }
        if ($cumArgs.Replace) { foreach ($old in @($e.PSObject.Properties | ForEach-Object { $_.Name } | Where-Object { $_ -ne 'clip' })) { $e.PSObject.Properties.Remove($old) } }
        foreach ($k in @($cumArgs.Values.Keys)) { if ($null -eq $cumArgs.Values[$k]) { $e.PSObject.Properties.Remove([string]$k) } else { $e | Add-Member -NotePropertyName ([string]$k) -NotePropertyValue $cumArgs.Values[$k] -Force } }
        Save-TextSafe $cumArgs.MetaFile (ConvertTo-Json @($all) -Depth 8)
    })
}

# ---------- errors that used to vanish ----------
# Many steps are allowed to fail quietly (a missing thumbnail must not stop a clip). They are still written down,
# in errors.log next to the scripts, so a problem can be traced. Each different error is noted once per run.
$script:SilentSeen = @{}
function Add-SilentError($err) {
    try {
        $inv = $err.InvocationInfo; $key = "$($inv.ScriptName)|$($inv.ScriptLineNumber)|$($err.Exception.Message)"
        if ($script:SilentSeen.ContainsKey($key) -or $script:SilentSeen.Count -ge 60) { return }
        $script:SilentSeen[$key] = 1
        $log = Join-Path $PSScriptRoot 'errors.log'
        if ((Test-Path $log) -and (Get-Item $log).Length -gt 1MB) { Move-Item $log ($log + '.old') -Force }
        Add-Content -Path $log -Encoding utf8 -Value ("{0}  {1}:{2}  {3}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $(if ($inv.ScriptName) { Split-Path $inv.ScriptName -Leaf } else { '?' }), $inv.ScriptLineNumber, (([string]$err.Exception.Message) -replace '\s+', ' '))
    } catch { }
}

# ---------- the language spoken ----------
# "language" in settings.json: en (the default), another two-letter code such as es or fr, or auto.
# Anything but English needs the all-languages speech model (tools\models\ggml-small.bin) next to the English one.
function Get-SpeechLang { $l = ''; try { $l = ([string](Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).language).Trim().ToLower() } catch { }; if ($l -notmatch '^([a-z]{2,3}|auto)$') { $l = 'en' }; return $l }
function Get-SpeechModelRel { if ((Get-SpeechLang) -ne 'en' -and (Test-Path (Join-Path $script:ToolsDir 'models/ggml-small.bin'))) { return 'models/ggml-small.bin' }; return $script:WhisperModelRel }

# ---------- what the creator makes ----------
# Set on the Home tab. "kind" is gameplay, reaction, talk or other; "topic" is the game, show or subject (for example GTA 6).
# The briefs given to Claude were first written for a GTA 6 streamer; these two settings retarget them.
function Get-ContentKind { $k = ''; try { $k = [string](Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).contentKind } catch { }; if ('gameplay', 'reaction', 'talk', 'other' -notcontains $k) { $k = 'gameplay' }; return $k }
function Get-ContentTopic { $t = $null; try { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json; if ($j.PSObject.Properties['topic']) { $t = ([string]$j.topic).Trim() } } catch { }; if ($null -eq $t) { $t = 'GTA 6' }; return $t }
function Get-ContentTag { $t = ((Get-ContentTopic) -replace '[^A-Za-z0-9]', '').ToLower(); if ($t) { return "#$t" } else { return '' } }
function Convert-BriefForContent([string]$brief) {
    $kind = Get-ContentKind; $topic = Get-ContentTopic
    if ($topic -and $topic -ne 'GTA 6') { $brief = $brief -replace 'GTA 6', $topic -replace '#gta6', (Get-ContentTag) }
    elseif (-not $topic) { $brief = $brief -replace 'a GTA 6 streamer', 'a creator' -replace 'GTA 6 ', '' }
    $about = switch ($kind) {
        'reaction' { "IMPORTANT, this overrides anything below that assumes gameplay: this creator makes REACTION videos. They watch a video, clip, show or stream and react on camera. A good moment is a strong, readable reaction (shock, laughter, disbelief, a sharp take) together with the thing being reacted to. The creator's face and words carry the clip; what is on screen is the setup. When the thing reacted to is a song, the music playing is the subject of the clip and never a reason to throw a moment out, and a clip must let the viewer hear or see what is being reacted to. Do not judge moments by game events, and do not write headlines as if the creator did the thing on screen: they are reacting to it." }
        'talk'     { "IMPORTANT, this overrides anything below that assumes gameplay: this creator mostly TALKS to camera (stories, opinions, answering viewers). A good moment is one complete thought: a hook, a short build and a punchline, a strong claim or an honest admission. What is said matters far more than what is on screen. Do not judge moments by game events." }
        'other'    { "IMPORTANT: this creator's videos vary and may not be gameplay at all. Judge each moment on its own: does something happen that a stranger would understand and care about within a few seconds? Ignore any guidance below that only makes sense for a game." }
        default      { '' }
    }
    if ($about) { $brief = $about + "`n`n" + $brief }
    return $brief
}
# Where a one-click run waits for you ("runWaits" in settings.json, chosen in Settings):
#   story   after Story: the moments are picked and written down, nothing is cut. "Do the rest for me" on the Stages
#           tab carries on from Cut.
#   post    before Post (what it is when nothing was chosen): clips are made and checked, and wait for you to save them.
#   never   clips that passed their check are put in the post queue by the run. Posting is still yours to press.
# Whatever is chosen, a clip that fails a stage's rule stops there.
function Get-RunWaits { $w = ''; try { $w = ([string](Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).runWaits).Trim().ToLower() } catch { $w = '' }; if ('story', 'post', 'never' -notcontains $w) { $w = 'post' }; return $w }
function Save-ClipSettings($settings) {
    $json = $settings | ConvertTo-Json -Depth 6
    Save-TextSafe $script:SettingsFile $json
}

# The ffmpeg under tools\ffmpeg (the installer's full build), found exactly as it always was; $null when there is none.
function Get-ClipToolsFfmpeg {
    $ff = Get-ChildItem (Join-Path $script:ToolsDir 'ffmpeg') -Recurse -Filter (Get-ClipToolName 'ffmpeg') -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ff) { return $ff.FullName }
    return $null
}
# Whether this ffmpeg has the named filter (subtitles, whisper ...). The list (`-hide_banner -filters`) is asked ONCE per ffmpeg per
# process, with no window, and kept; an ffmpeg that cannot be run counts as having no filters (the reason goes to errors.log).
$script:ClipFfmpegFilters = @{}
function Test-ClipFfmpegFilter([string]$Exe, [string]$Name) {
    if (-not $Exe) { return $false }
    if (-not $script:ClipFfmpegFilters.ContainsKey($Exe)) {
        $names = @{}
        try {
            $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $Exe; $psi.Arguments = '-hide_banner -filters'
            $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync(); $out = $p.StandardOutput.ReadToEnd()
            if (-not $p.WaitForExit(20000)) { try { $p.Kill() } catch { } }
            foreach ($l in ($out -split "`n")) { if ($l -match '^\s*[A-Z.|]{2,3}\s+(\S+)\s+\S*->\S*') { $names[$Matches[1]] = $true } }
        } catch { Add-SilentError $_ }
        $script:ClipFfmpegFilters[$Exe] = $names
    }
    return [bool]$script:ClipFfmpegFilters[$Exe].ContainsKey($Name)
}
# The ffmpeg that can DRAW TEXT on a clip (the headline and captions are burned in with the subtitles filter): the one under
# tools\ffmpeg if there is one, returned as always and never asked; otherwise the first other ffmpeg that has the subtitles filter:
# the PATH's, then (not on Windows) Homebrew's two folders and its ffmpeg-full in the two opt folders (an ffmpeg that cannot does not stop
# the search). $null when none can. Streamlabs' copy is never one of them (it cannot). ffprobe is then looked for beside the one returned.
function Get-FullFfmpeg {
    $tf = Get-ClipToolsFfmpeg
    if ($tf) { return $tf }
    $cands = @()
    $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($cmd) { $cands += @($cmd)[0].Source }
    if (-not (Test-ClipIsWindows)) { foreach ($d in '/opt/homebrew/bin', '/usr/local/bin', '/opt/homebrew/opt/ffmpeg-full/bin', '/usr/local/opt/ffmpeg-full/bin') { $p = Join-Path $d 'ffmpeg'; if (Test-Path -LiteralPath $p) { $cands += $p } } }      # Homebrew's ffmpeg-full is not linked into bin; a missing folder is skipped
    foreach ($c in ($cands | Select-Object -Unique)) { if (Test-ClipFfmpegFilter $c 'subtitles') { return $c } }
    return $null
}
function Get-ClipFfmpeg {
    $full = Get-FullFfmpeg
    if ($full) { return $full }
    $bundled = 'C:\Program Files\Streamlabs OBS\resources\app.asar.unpacked\node_modules\obs-studio-node\ffmpeg.exe'
    if ((Test-ClipIsWindows) -and (Test-Path $bundled)) { return $bundled }      # Streamlabs is a Windows program: never asked on a Mac
    $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    if (-not (Test-ClipIsWindows)) { foreach ($d in '/opt/homebrew/bin', '/usr/local/bin') { $p = Join-Path $d 'ffmpeg'; if (Test-Path -LiteralPath $p) { return $p } } }      # a Mac: Homebrew's folders, for a pwsh started without them on its PATH (ffprobe is looked for beside it)
    return $null
}
function Get-BundledFfmpeg {
    $bundled = 'C:\Program Files\Streamlabs OBS\resources\app.asar.unpacked\node_modules\obs-studio-node\ffmpeg.exe'
    if ((Test-ClipIsWindows) -and (Test-Path $bundled)) { return $bundled }      # Streamlabs is a Windows program: never asked on a Mac
    return $null
}
# Whether this ffmpeg can use the graphics card's encoder with the installed NVIDIA driver.
function Test-Nvenc([string]$exe) {
    $r = Invoke-ClipFfmpeg $exe @('-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=s=256x256:r=30:d=0.2', '-c:v', 'h264_nvenc', '-f', 'null', '-')
    return ($r.ExitCode -eq 0)
}
# Captions and words heard: the speech model, and an ffmpeg that draws text (Get-FullFfmpeg) and hears speech (the whisper filter).
# The one under tools\ffmpeg is trusted as always and not asked; any other must list whisper, since Get-SpeechSegments, Get-SpeechText
# and New-ClipCaptions run their whisper filter on Get-FullFfmpeg after this says yes.
function Test-CaptionSupport {
    if (-not (Test-Path (Join-Path $script:ToolsDir $script:WhisperModelRel))) { return $false }
    if (Get-ClipToolsFfmpeg) { return $true }
    $full = Get-FullFfmpeg
    return [bool]($full -and (Test-ClipFfmpegFilter $full 'whisper'))
}
# Check setup's line on drawing text (Check-Setup.ps1): Ok when the ffmpeg found can draw the headline and captions on a clip.
function Get-ClipDrawTextSetup {
    $fix = $(if (Test-ClipIsWindows) { 'Run Install.ps1 again and let it download the video tool.' } else { 'SETUP-MAC.md, What the Mac needs, says how to check an ffmpeg and what to do.' })
    return [pscustomobject]@{ Ok = [bool](Get-FullFfmpeg); Good = 'Yes: the ffmpeg found can draw text on a clip.'
        Bad = "No: the ffmpeg found cannot draw text, so clips are made with no headline, no captions and no Opening cut. $fix" }
}

function Invoke-ClipFfmpeg([string]$exe, [string[]]$ffArgs, [string]$priority = 'BelowNormal', [string]$workDir = $null) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = ($ffArgs | ForEach-Object { if ($_ -match '[\s;\[\]&]') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true
    if ($workDir) { $psi.WorkingDirectory = $workDir }
    $p = [Diagnostics.Process]::Start($psi)
    try { $p.PriorityClass = $priority } catch {}
    $err = $p.StandardError.ReadToEnd(); $p.WaitForExit()
    return [pscustomobject]@{ ExitCode = $p.ExitCode; Error = $err }
}

# Returns what Whisper hears in one stretch of a recording as timed pieces: Start / End (seconds into the
# recording) and Text. Sound descriptions like [MUSIC] are dropped.
# Recordings made with separate audio tracks carry: 1 = everything (what the stream heard), 2 = your mic, 3 = the game, 4 = alerts.
# Clips cut from them keep all the tracks. Older recordings have just the one mixed track.
function Get-AudioTrackCount([string]$file) {
    try { $ff = Get-ClipFfmpeg; if (-not $ff) { return 0 }; return @(& (Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe')) -v error -select_streams a -show_entries stream=index -of csv=p=0 $file).Count } catch { return 0 }
}
# Which audio stream to listen to for "me", "game" or "both". Falls back to the mix when the file has no separate tracks.
function Get-AudioTrackIndex([string]$file, [string]$who) {
    $want = switch (([string]$who).ToLower()) { 'me' { 1 } 'game' { 2 } default { 0 } }
    if ($want -eq 0) { return 0 }
    if ((Get-AudioTrackCount $file) -gt $want) { return $want }
    return 0
}
function Get-SpeechSegments([string]$file, [int]$startSec, [int]$lengthSec, [string]$who = 'both') {
    if (-not (Test-CaptionSupport)) { return @() }
    $trk = Get-AudioTrackIndex $file $who
    $wf = New-ClipWorkFile '.srt'; $path = $wf.Path      # tools\work as always, or CLIP_WORK_DIR
    $af = "aresample=16000,whisper=model=$(Get-SpeechModelRel):language=$(Get-SpeechLang):queue=10:destination=$(ConvertTo-ClipFilterPath $wf.Rel):format=srt:use_gpu=false"
    $r = Invoke-ClipFfmpeg (Get-FullFfmpeg) @('-hide_banner', '-loglevel', 'error', '-y', '-ss', "$startSec", '-t', "$lengthSec", '-i', $file, '-map', "0:a:$trk", '-vn', '-af', $af, '-f', 'null', '-') 'BelowNormal' $script:ToolsDir
    try {
        if ($r.ExitCode -ne 0 -or -not (Test-Path $path)) { return @() }
        $segs = @()
        foreach ($b in (([IO.File]::ReadAllText($path) -replace "`r", '') -split "`n\s*`n")) {
            $lines = @($b.Trim() -split "`n")
            $ti = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '-->') { $ti = $i; break } }
            if ($ti -lt 0) { continue }
            if ($lines[$ti] -notmatch '(\d+):(\d+):(\d+)[,.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,.](\d+)') { continue }
            $a = [int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3] + [int]$Matches[4] / 1000.0
            $e = [int]$Matches[5] * 3600 + [int]$Matches[6] * 60 + [int]$Matches[7] + [int]$Matches[8] / 1000.0
            $text = ((($lines[($ti + 1)..($lines.Count)] | Where-Object { $_ }) -join ' ') -replace '\[[^\]]*\]', ' ' -replace '\([^)]*\)', ' ' -replace '\*[^*]*\*', ' ' -replace '\s+', ' ').Trim()
            if (-not $text -or $text -notmatch '[A-Za-z0-9]') { continue }
            $segs += [pscustomobject]@{ Start = $startSec + $a; End = $startSec + $e; Text = $text }
        }
        return $segs
    } finally { Remove-Item $path -Force -ErrorAction SilentlyContinue }
}

# Returns the words Whisper hears in one stretch of a recording (sound descriptions removed).
function Get-SpeechText([string]$file, [int]$startSec, [int]$lengthSec) {
    if (-not (Test-CaptionSupport)) { return '' }
    $wf = New-ClipWorkFile '.txt'; $path = $wf.Path      # tools\work as always, or CLIP_WORK_DIR
    $af = "aresample=16000,whisper=model=$(Get-SpeechModelRel):language=$(Get-SpeechLang):queue=10:destination=$(ConvertTo-ClipFilterPath $wf.Rel):format=text:use_gpu=false"
    $r = Invoke-ClipFfmpeg (Get-FullFfmpeg) @('-hide_banner', '-loglevel', 'error', '-y', '-ss', "$startSec", '-t', "$lengthSec", '-i', $file, '-vn', '-af', $af, '-f', 'null', '-') 'BelowNormal' $script:ToolsDir
    try {
        if ($r.ExitCode -ne 0 -or -not (Test-Path $path)) { return '' }
        $text = [IO.File]::ReadAllText($path)
        return (($text -replace '\[[^\]]*\]', ' ' -replace '\([^)]*\)', ' ' -replace '\*[^*]*\*', ' ' -replace '\s+', ' ').Trim())
    } finally { Remove-Item $path -Force -ErrorAction SilentlyContinue }
}

# Transcribes a clip with Whisper and returns the name of a cleaned subtitle file, or $null if nothing was said. In tools\work
# (CLIP_WORK_DIR unset) that is the path relative to the tools folder, as it always was ('work/<id>.srt'); with CLIP_WORK_DIR it
# is the file's full path. Either way: Resolve-ClipWorkPath gives the file, ConvertTo-ClipFilterPath the name for a filter.
function New-ClipCaptions([string]$clipPath, [string]$who = 'both') {
    if (-not (Test-CaptionSupport)) { return $null }
    $trk = Get-AudioTrackIndex $clipPath $who
    $raw = New-ClipWorkFile '.raw.srt'; $rawPath = $raw.Path
    $cleanRel = $raw.Rel -replace '\.raw\.srt$', '.srt'
    $af = "aresample=16000,whisper=model=$(Get-SpeechModelRel):language=$(Get-SpeechLang):queue=6:destination=$(ConvertTo-ClipFilterPath $raw.Rel):format=srt:max_len=22:use_gpu=false"
    $r = Invoke-ClipFfmpeg (Get-FullFfmpeg) @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clipPath, '-map', "0:a:$trk", '-vn', '-af', $af, '-f', 'null', '-') 'Idle' $script:ToolsDir
    if ($r.ExitCode -ne 0 -or -not (Test-Path $rawPath)) { return $null }
    try {
        $blocks = ([IO.File]::ReadAllText($rawPath) -replace "`r", '') -split "`n\s*`n"
        $out = New-Object Collections.Generic.List[string]; $n = 0
        foreach ($b in $blocks) {
            $lines = @($b.Trim() -split "`n")
            $ti = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '-->') { $ti = $i; break } }
            if ($ti -lt 0) { continue }
            $text = (($lines[($ti + 1)..($lines.Count)] | Where-Object { $_ }) -join ' ').Trim()
            # Drop sound descriptions like [MUSIC] or (radio chatter): only real words become captions.
            $text = ($text -replace '\[[^\]]*\]', '' -replace '\([^)]*\)', '' -replace '\*[^*]*\*', '').Trim()
            if (-not $text -or $text -notmatch '[A-Za-z0-9]') { continue }
            $n++; $out.Add("$n"); $out.Add($lines[$ti]); $out.Add($text); $out.Add('')
        }
        if ($n -eq 0) { return $null }
        [IO.File]::WriteAllText((Resolve-ClipWorkPath $cleanRel), ($out -join "`n"))
        return $cleanRel
    } finally { Remove-Item $rawPath -Force -ErrorAction SilentlyContinue }
}

# ---------- Claude without an API key ----------
# The Claude Code command-line tool ships inside the Claude desktop app. Signed in once with your Claude account
# ("claude auth login"), scripts can ask Claude things through your subscription instead of a paid API key.
function Get-ClaudeCli {
    if ($env:CLIP_CLAUDE_EXE) { if (Test-Path -LiteralPath $env:CLIP_CLAUDE_EXE -PathType Leaf) { return [string]$env:CLIP_CLAUDE_EXE }; return $null }      # a stand-in the tests point the app at
    if ([string]$env:CLIP_TESTS_NO_REAL_TOOLS -eq '1') { return $null }      # a whole test run on a real Mac (Tests\Run-Tests.ps1, JOIN 3): never this machine's own Claude tool
    # Claude-Data\<id>\claude-code\<version>\<build>\claude.exe, joined with this machine's own separator and tool name (a Mac: claude, no .exe); on Windows the same pattern as always
    $cliTail = @('Claude-Data', '*', 'claude-code', '*', '*', (Get-ClipToolName 'claude')); $cliGlob = Get-ClipDataDir 'Local'; foreach ($seg in $cliTail) { $cliGlob = Join-Path $cliGlob $seg }
    $found =@(Get-Item $cliGlob -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($found) { return $found[0].FullName }
    $p = Join-Path (Join-Path (Join-Path (Get-ClipDataDir 'Home') '.local') 'bin') (Get-ClipToolName 'claude'); if (Test-Path $p) { return $p }
    $g = Get-Command claude -ErrorAction SilentlyContinue; if ($g) { return $g.Source }
    return $null
}
# ---------- Claude logins: more than one sign-in, the next one used when one is out of usage ----------
# settings.json "claudeLogins": a list of { name, folder, on }. The name is the creator's own ("Team A"). The folder is
# where that sign-in is kept (the Claude tool's CLAUDE_CONFIG_DIR); the usual sign-in is the entry with no folder. The
# order is the order they are asked in. With no list there is one login: the usual sign-in, as before.
# Which login is out of usage, until when, and when each was last used is kept in Feedback\claude-logins.json.
# Nothing here reads a sign-in file: a folder is offered when its sign-in file is there, and that is all that is looked at.
$script:ClaudeLoginsStateFile = ''
$script:ClaudeLoginLast = $null
$script:ClaudeUsualName = 'Your Claude login'
function Get-ClaudeLoginsStateFile { if ($script:ClaudeLoginsStateFile) { return [string]$script:ClaudeLoginsStateFile }; if ($env:CLIP_LOGINS_STATE) { return [string]$env:CLIP_LOGINS_STATE }; return (Join-Path $script:FeedbackDir 'claude-logins.json') }
function Get-ClaudeLoginKey([string]$folder) { $f = ([string]$folder).Trim().TrimEnd('\', '/'); if (-not $f) { return '(usual)' }; return $f.ToLowerInvariant() }
function Get-ClaudeLoginName([string]$name, [string]$folder) {
    $n = (([string]$name) -replace '[\x00-\x1F]', ' ' -replace '\s+', ' ').Trim(); if ($n.Length -gt 40) { $n = $n.Substring(0, 40).Trim() }
    if ($n) { return $n }; if ($folder) { return (Split-Path $folder -Leaf) }; return $script:ClaudeUsualName
}
# The logins, in the order they are asked. Each: name, folder ('' = the usual sign-in), on, key.
function Get-ClaudeLogins {
    $raw = $null; try { if (Test-Path -LiteralPath $script:SettingsFile) { $raw = (Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json).claudeLogins } } catch { Add-SilentError $_ }
    return @(ConvertTo-ClaudeLoginList $raw)
}
function ConvertTo-ClaudeLoginList($raw) {
    $out = @(); $seen = @{}
    foreach ($e in @($raw | ForEach-Object { $_ } | Where-Object { $null -ne $_ })) {
        $folder = ([string]$e.folder).Trim().TrimEnd('\', '/'); $key = Get-ClaudeLoginKey $folder
        if ($seen.ContainsKey($key)) { continue }; $seen[$key] = $true
        $on = $true; if ($e.PSObject.Properties['on'] -and $null -ne $e.on) { $on = [bool]$e.on } elseif ($e -is [hashtable] -and $e.ContainsKey('on')) { $on = [bool]$e['on'] }
        $out += [pscustomobject][ordered]@{ name = (Get-ClaudeLoginName ([string]$e.name) $folder); folder = $folder; on = $on; key = $key }
    }
    if (-not $out.Count) { $out = @([pscustomobject][ordered]@{ name = $script:ClaudeUsualName; folder = ''; on = $true; key = '(usual)' }) }
    return $out
}
# Saves the list into settings.json, keeping every other setting. Throws with a plain reason when it cannot be kept.
function Save-ClaudeLogins($list) {
    $clean = @(); $names = @{}
    foreach ($l in @(ConvertTo-ClaudeLoginList $list)) {
        $k = $l.name.ToLowerInvariant(); if ($names.ContainsKey($k)) { throw "Two logins are called $($l.name). Give each its own name." }; $names[$k] = $true
        $clean += [ordered]@{ name = $l.name; folder = $l.folder; on = [bool]$l.on }
    }
    $o = [ordered]@{}; if (Test-Path -LiteralPath $script:SettingsFile) { $j = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-ClipJson; if ($j) { foreach ($pr in $j.PSObject.Properties) { $o[$pr.Name] = $pr.Value } } }
    $o['claudeLogins'] = $clean
    Save-ClipSettings $o
}
# The folders under the user's own folder that hold a Claude sign-in (named .claude something, with the sign-in file in
# them). Only whether the file is there is looked at; it is never opened.
function Find-ClaudeSignInFolders([string]$root = '') {
    if (-not $root) { $root = [string]$env:CLIP_LOGINS_HOME }; if (-not $root) { $root = [string](Get-ClipDataDir 'Home') }
    if (-not $root -or -not (Test-Path -LiteralPath $root -PathType Container)) { return @() }
    return @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '.claude*' -and (Test-Path -LiteralPath (Join-Path $_.FullName '.credentials.json') -PathType Leaf) } | Sort-Object Name |
        ForEach-Object { [pscustomobject]@{ Folder = $_.FullName; Name = $_.Name; Usual = ($_.Name -eq '.claude') } })
}
# ----- what is remembered about each login -----
function Read-ClaudeLoginState {
    $h = @{}; $f = Get-ClaudeLoginsStateFile
    if ([IO.File]::Exists($f)) { try { $o = [IO.File]::ReadAllText($f) | ConvertFrom-ClipJson; if ($o -and $o.logins) { foreach ($p in $o.logins.PSObject.Properties) { $h[$p.Name] = $p.Value } } } catch { Add-SilentError $_ } }
    return $h
}
function Set-ClaudeLoginState([string]$key, [hashtable]$fields) {
    $h = Read-ClaudeLoginState; $cur = [ordered]@{}
    if ($h.ContainsKey($key) -and $h[$key]) { foreach ($p in $h[$key].PSObject.Properties) { $cur[$p.Name] = $p.Value } }
    foreach ($k in $fields.Keys) { $cur[$k] = $fields[$k] }
    $h[$key] = [pscustomobject]$cur
    $o = [ordered]@{ version = 1; about = 'Which Claude login is out of usage and until when, and when each was last used. Written by Clip Studio; safe to delete.'; logins = [ordered]@{} }
    foreach ($k in ($h.Keys | Sort-Object)) { $o.logins[$k] = $h[$k] }
    $f = Get-ClaudeLoginsStateFile; $dir = Split-Path $f -Parent; if ($dir -and -not [IO.Directory]::Exists($dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    Save-TextSafe $f (ConvertTo-Json $o -Depth 5)
}
function ConvertFrom-ClaudeStamp($v) { if (-not $v) { return $null }; try { return [datetime]::ParseExact([string]$v, 's', [Globalization.CultureInfo]::InvariantCulture) } catch { return $null } }
# A time said the way the pages say it: "Tue 5 pm", "Tue 5:30 pm"; further than six days off, "25 Nov 5 pm".
function Format-ClaudeLoginWhen([datetime]$t, $now = $null) {
    if ($null -eq $now) { $now = Get-Date }; $inv = [Globalization.CultureInfo]::InvariantCulture
    $clock = $(if ($t.Minute) { $t.ToString('h:mm', $inv) } else { $t.ToString('%h', $inv) }) + ' ' + $t.ToString('tt', $inv).ToLowerInvariant()
    $d = ($t.Date - ([datetime]$now).Date).TotalDays
    if ($d -ge -6 -and $d -le 6) { return $t.ToString('ddd', $inv) + ' ' + $clock }
    return $t.ToString('d MMM', $inv) + ' ' + $clock
}
# Each login with how it stands now: State 'ready', 'out' or 'off', OutUntil, LastUsed, and Said in plain words.
# Reads settings and the state file only: it never asks the Claude tool anything. $list: a list being edited, else the saved one.
function Get-ClaudeLoginStates($list = $null, $now = $null) {
    if ($null -eq $now) { $now = Get-Date }
    $logins = if ($null -ne $list) { @(ConvertTo-ClaudeLoginList $list) } else { @(Get-ClaudeLogins) }
    $st = Read-ClaudeLoginState
    return @(foreach ($l in $logins) {
        $s = $null; if ($st.ContainsKey($l.key)) { $s = $st[$l.key] }
        $until = $null; $used = $null; $outSaid = ''
        if ($s) { $until = ConvertFrom-ClaudeStamp $s.outUntil; $used = ConvertFrom-ClaudeStamp $s.lastUsed; $outSaid = [string]$s.outSaid }
        $state = if (-not $l.on) { 'off' } elseif ($l.folder -and -not (Test-Path -LiteralPath $l.folder -PathType Container)) { 'missing' } elseif ($until -and $until -gt $now) { 'out' } else { 'ready' }
        $said = switch ($state) { 'off' { 'Switched off' } 'missing' { 'Folder not found' } 'out' { "Out until $(Format-ClaudeLoginWhen $until $now)" } default { 'Ready' } }
        [pscustomobject]@{ Name = $l.name; Folder = $l.folder; On = $l.on; Key = $l.key; State = $state; OutUntil = $(if ($state -eq 'out') { $until } else { $null }); OutSaid = $outSaid; LastUsed = $used
            Said = $said; UsedSaid = $(if ($used) { "Last used $(Format-ClaudeLoginWhen $used $now)" } else { 'Not used yet' }); Where = $(if ($l.folder) { $l.folder } else { 'the usual sign-in' }) }
    })
}
# ----- reading the Claude tool's answer: is this login out of usage? -----
# The wording comes from the Claude tool's own text (version 2.1.330, read from its program file, never run):
#   "You've hit your <name> limit . resets Nov 25, 5pm"  (the dot is a middle dot; also "It resets <time>.")
#   "You've reached your ...", "You're out of usage credits", "You're out of extra usage", "Your org is out of usage ..."
#   "<model> requires usage credits.", "usage limit reached", and older tools' "Claude AI usage limit reached|<seconds>"
#   and in its JSON answer: api_error_status 429, api_error_code "usage_limit_reached", error "rate_limit",
#   api_error_params.rate_limit_info.resetsAt (seconds since 1970).
# Returns $null for anything else (an answer, a bad answer, a timeout): only a login that is out is ever passed over.
function Get-ClaudeLimitHit($r, $now = $null) {
    if ($null -eq $now) { $now = Get-Date }
    if (-not $r -or $r.TimedOut) { return $null }
    $out = [string]$r.Out; $err = [string]$r.Err
    $j = $null; try { if ($out.Trim().StartsWith('{')) { $j = $out | ConvertFrom-Json } } catch { $j = $null }
    if ($j -and $j.PSObject.Properties['is_error'] -and -not [bool]$j.is_error) { return $null }      # an answer
    if ($j -and -not $j.PSObject.Properties['is_error'] -and [int]$r.ExitCode -eq 0) { return $null }
    $said = ''; if ($j -and $j.PSObject.Properties['result']) { $said = [string]$j.result }
    $text = (@($said, $err, $out) | Where-Object { $_ }) -join "`n"
    $hit = $false; $short = $false
    if ($j) {
        if ([string]$j.api_error_status -eq '429') { $hit = $true; $short = $true }
        foreach ($f in 'api_error_code', 'error', 'api_error_type', 'subtype') { if ($j.PSObject.Properties[$f] -and [string]$j.$f -match '^(usage_limit_reached|rate_limit|rate_limit_error|rate_limited)$') { $hit = $true; if ([string]$j.$f -match '^usage') { $short = $false } } }
    }
    $usage = "(?i)you(?:'|\u2019)?ve (?:hit|reached) your\b[^\r\n]{0,80}?\blimit|you(?:'|\u2019)?ve hit your\b|\busage limit (?:reached|hit)\b|claude(?: ai)? usage limit reached|\blimit reached\b[^\r\n]{0,24}\bresets\b|you(?:'|\u2019)?re out of (?:extra )?usage|your org(?:anization)? is out of usage|\b(?:Fable|Haiku|Mythos|Opus|Sonnet)\b[^\r\n\u00B7]{0,40} requires usage credits"
    $rate = '(?i)\b429\b[^\r\n]{0,120}?(?:rate.?limit|too many requests|usage|limit)|(?:rate_limit_error|too many requests)[^\r\n]{0,120}?\b429\b|"type"\s*:\s*"rate_limit_error"'
    if ($text -match $usage) { $hit = $true; $short = $false } elseif ($text -match $rate) { $hit = $true; if (-not $j) { $short = $true } }
    if (-not $hit) { return $null }
    $until = $null; $epoch = [datetime]::new(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
    try { if ($j -and $j.api_error_params -and $j.api_error_params.rate_limit_info -and $j.api_error_params.rate_limit_info.resetsAt) { $until = $epoch.AddSeconds([double]$j.api_error_params.rate_limit_info.resetsAt).ToLocalTime() } } catch { $until = $null }
    if (-not $until -and $text -match '(?i)"resets_?at"\s*:\s*(\d{9,10})\b') { $until = $epoch.AddSeconds([double]$Matches[1]).ToLocalTime() }
    if (-not $until -and $text -match '(?i)usage limit reached\|(\d{9,10})\b') { $until = $epoch.AddSeconds([double]$Matches[1]).ToLocalTime() }
    if (-not $until) {
        foreach ($t in @($said, $err, $out)) {
            if (-not $t) { continue }
            $m = [regex]::Match($t, '(?i)\bresets\s+(?:at\s+|on\s+)?(.+?)(?=\s*(?:\u00B7|\.(?:\s|$)|\(|\)|"|\\|,?\s+(?:or|to|so|and)\s|\r|\n|$))')
            if ($m.Success) { $until = ConvertFrom-ClaudeResetText $m.Groups[1].Value $now; if ($until) { break } }
        }
    }
    $known = [bool]$until
    if (-not $until) { $until = ([datetime]$now).AddMinutes($(if ($short) { 10 } else { 60 })) }
    if ($until -le $now) { $until = ([datetime]$now).AddMinutes(5) }
    if ($until -gt ([datetime]$now).AddDays(31)) { $until = ([datetime]$now).AddDays(31) }
    $first = (@(($said, $err, $out) | Where-Object { ([string]$_).Trim() }) | Select-Object -First 1)
    $first = (([string]$first) -replace '\s+', ' ').Trim(); if ($first.Length -gt 200) { $first = $first.Substring(0, 200) }
    return [pscustomobject]@{ Said = $first; Until = $until; UntilKnown = $known }
}
# A reset time as the Claude tool writes it, as a local time: "Nov 25, 5pm", "5pm", "5:30 PM", "Tue 5pm", "25 Nov",
# "in 3h 20m", "2026-11-25 17:00". A time zone in brackets is left out (the tool writes the PC's own time). $null when unread.
function ConvertFrom-ClaudeResetText([string]$t, $now = $null) {
    if ($null -eq $now) { $now = Get-Date }; $now = [datetime]$now
    $s = (([string]$t) -replace '\([^)]*\)', ' ' -replace '\s+', ' ').Trim().TrimEnd('.', ',', ';').Trim()
    if (-not $s) { return $null }
    if ($s -match '(?i)^in\s+(?:(\d+)\s*d(?:ays?)?)?\s*(?:(\d+)\s*h(?:ours?|rs?)?)?\s*(?:(\d+)\s*m(?:in(?:ute)?s?)?)?\s*(?:(\d+)\s*s(?:ec(?:ond)?s?)?)?$' -and ($Matches[1] -or $Matches[2] -or $Matches[3] -or $Matches[4])) {
        return $now.AddDays([int]('0' + $Matches[1])).AddHours([int]('0' + $Matches[2])).AddMinutes([int]('0' + $Matches[3])).AddSeconds([int]('0' + $Matches[4]))
    }
    $months = @('jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'); $mon = '(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?'
    $wd = -1; if ($s -match '(?i)^(sun|mon|tue|wed|thu|fri|sat)[a-z]*\.?,?\s*(.*)$') { $wd = [array]::IndexOf(@('sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'), $Matches[1].ToLowerInvariant()); $s = $Matches[2].Trim() }
    $y = 0; $mo = 0; $d = 0; $rest = $s
    if ($s -match "(?i)^$mon\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?(?:(?:,\s*|\s+)(?:at\s+)?(.*))?$") { $mo = [array]::IndexOf($months, $Matches[1].ToLowerInvariant()) + 1; $d = [int]$Matches[2]; if ($Matches[3]) { $y = [int]$Matches[3] }; $rest = [string]$Matches[4] }
    elseif ($s -match "(?i)^(\d{1,2})(?:st|nd|rd|th)?\s+$mon(?:,?\s+(\d{4}))?(?:(?:,\s*|\s+)(?:at\s+)?(.*))?$") { $d = [int]$Matches[1]; $mo = [array]::IndexOf($months, $Matches[2].ToLowerInvariant()) + 1; if ($Matches[3]) { $y = [int]$Matches[3] }; $rest = [string]$Matches[4] }
    elseif ($s -match '^(\d{4})-(\d{2})-(\d{2})(?:[T ](.*))?$') { $y = [int]$Matches[1]; $mo = [int]$Matches[2]; $d = [int]$Matches[3]; $rest = [string]$Matches[4] }
    $rest = ([string]$rest).Trim() -replace '^(?i)at\s+', ''
    $h = -1; $mi = 0
    if ($rest -match '(?i)^(\d{1,2})(?::(\d{2}))?\s*([ap])\.?\s*m\.?$') { $h = [int]$Matches[1] % 12; if ($Matches[3].ToLowerInvariant() -eq 'p') { $h += 12 }; if ($Matches[2]) { $mi = [int]$Matches[2] } }
    elseif ($rest -match '^(\d{1,2}):(\d{2})(?::\d{2})?$') { $h = [int]$Matches[1]; $mi = [int]$Matches[2] }
    elseif ($rest) { return $null }
    if ($h -gt 23 -or $mi -gt 59) { return $null }
    try {
        if ($mo -gt 0) {
            $yy = $(if ($y) { $y } else { $now.Year }); $at = [datetime]::new($yy, $mo, $d, [Math]::Max(0, $h), $mi, 0)
            if (-not $y -and $at -lt $now.AddDays(-1)) { $at = $at.AddYears(1) }
            return $at
        }
        if ($h -lt 0 -and $wd -lt 0) { return $null }
        $at = $now.Date.AddHours([Math]::Max(0, $h)).AddMinutes($mi)
        if ($wd -ge 0) { while ([int]$at.DayOfWeek -ne $wd -or $at -le $now) { $at = $at.AddDays(1) }; return $at }
        if ($at -le $now) { $at = $at.AddDays(1) }
        return $at
    } catch { return $null }
}
# Runs the tool hidden, with a clean set of Claude settings so it uses its own sign-in, and returns what it printed.
# Every call the app makes goes through here, so every call goes through the logins in turn: the first login that is
# on and not out is asked; when its answer says it is out of usage, that login is marked out until it is back and the
# same call is made through the next one. Any other failure (a bad answer, a timeout) is returned as it is and never
# made again through another login: that would spend twice. With every login out it fails, as before, in plain words.
function Invoke-ClaudeCli([string]$exe, [string[]]$cliArgs, [string]$workDir = $null, [int]$timeoutSec = 600) {
    $now = Get-Date; $logins = @(Get-ClaudeLogins | Where-Object { $_.on }); $state = Read-ClaudeLoginState
    $isOut = { param($l) $s = $null; if ($state.ContainsKey($l.key)) { $s = $state[$l.key] }; $u = $null; if ($s) { $u = ConvertFrom-ClaudeStamp $s.outUntil }; if ($u -and $u -gt $now) { return $u }; return $null }
    if (@($cliArgs).Count -and [string]$cliArgs[0] -eq 'auth') {      # a sign-in check is not a call: it is asked of the first login in use
        $first = @($logins | Where-Object { -not (& $isOut $_) }) + @($logins) | Select-Object -First 1
        return (Invoke-ClaudeCliRun $exe $cliArgs $workDir $timeoutSec $(if ($first) { [string]$first.folder } else { '' }))
    }
    $passed = @(); $missing = @()
    foreach ($lg in $logins) {
        if ($lg.folder -and -not (Test-Path -LiteralPath $lg.folder -PathType Container)) { $missing += $lg.name; Write-AiLog "Claude: $($lg.name) was passed over: its folder is not on this PC ($($lg.folder))"; continue }
        $u = & $isOut $lg
        if ($u) { $passed += [pscustomobject]@{ Name = $lg.name; Until = $u }; continue }
        $r = Invoke-ClaudeCliRun $exe $cliArgs $workDir $timeoutSec ([string]$lg.folder)
        $hit = Get-ClaudeLimitHit $r (Get-Date)
        if ($hit) {
            try { Set-ClaudeLoginState $lg.key @{ name = $lg.name; outUntil = $hit.Until.ToString('s'); outKnown = [bool]$hit.UntilKnown; outSaid = $hit.Said; outAt = (Get-Date).ToString('s') } } catch { Add-SilentError $_ }
            Write-AiLog "Claude: $($lg.name) is out of usage until $(Format-ClaudeLoginWhen $hit.Until)$(if (-not $hit.UntilKnown) { ' (the Claude tool gave no time, so that is a guess)' }). The Claude tool said: $($hit.Said)"
            $passed += [pscustomobject]@{ Name = $lg.name; Until = $hit.Until }; continue
        }
        try { Set-ClaudeLoginState $lg.key @{ name = $lg.name; lastUsed = (Get-Date).ToString('s') } } catch { Add-SilentError $_ }
        $switch = ''; if ($passed.Count) { $switch = ((@($passed | ForEach-Object { "$($_.Name) was out until $(Format-ClaudeLoginWhen $_.Until $now)" })) -join ', and ') + ", so $($lg.name) was used." }
        if ($switch) { Write-AiLog "Claude: $switch" }
        $script:ClaudeLoginLast = [pscustomobject]@{ Name = $lg.name; Switch = $switch; AllOut = '' }
        $r | Add-Member -NotePropertyName Login -NotePropertyValue $lg.name -Force; $r | Add-Member -NotePropertyName Switch -NotePropertyValue $switch -Force; $r | Add-Member -NotePropertyName AllOut -NotePropertyValue $false -Force
        return $r
    }
    $msg = if (-not $logins.Count) { 'No Claude login is switched on. Switch one on under Claude logins, on the Your AI page.' }
           elseif (-not $passed.Count) { "No Claude login could be used: the folder of $($missing -join ' and ') is not on this PC." }
           else { 'Every Claude login is out of usage: ' + ((@($passed | ForEach-Object { "$($_.Name) is back $(Format-ClaudeLoginWhen $_.Until $now)" })) -join '; ') + '.' + $(if ($missing.Count) { " The folder of $($missing -join ' and ') is not on this PC." } else { '' }) }
    Write-AiLog "Claude: $msg"
    $script:ClaudeLoginLast = [pscustomobject]@{ Name = ''; Switch = ''; AllOut = $msg }
    $json = [ordered]@{ type = 'result'; subtype = 'error'; is_error = $true; result = $msg } | ConvertTo-Json -Compress
    return [pscustomobject]@{ ExitCode = 1; Out = $json; Err = $msg; TimedOut = $false; Login = ''; Switch = ''; AllOut = $true }
}
# One run of the tool through one login ($configDir '' = the usual sign-in). Every other CLAUDE* and ANTHROPIC* setting is removed.
function Invoke-ClaudeCliRun([string]$exe, [string[]]$cliArgs, [string]$workDir = $null, [int]$timeoutSec = 600, [string]$configDir = '') {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = ($cliArgs | ForEach-Object { if ($_ -match '[\s"]' -or $_ -eq '') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    try { $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [Text.Encoding]::UTF8 } catch {}
    if ($workDir) { $psi.WorkingDirectory = $workDir }
    foreach ($k in @($psi.EnvironmentVariables.Keys)) { if ($k -match '^(CLAUDE|ANTHROPIC)') { $psi.EnvironmentVariables.Remove($k) } }
    if ($configDir) { $psi.EnvironmentVariables['CLAUDE_CONFIG_DIR'] = $configDir }      # this login's own sign-in
    $p = [Diagnostics.Process]::Start($psi)
    try {
        $p.StandardInput.Close()
        $outTask = $p.StandardOutput.ReadToEndAsync(); $errTask = $p.StandardError.ReadToEndAsync()
        $timedOut = -not $p.WaitForExit($timeoutSec * 1000)
        if ($timedOut) { try { $p.Kill() } catch {} }
        [void]$outTask.Wait(5000); [void]$errTask.Wait(5000)
        return [pscustomobject]@{ ExitCode = $(if ($timedOut) { -1 } else { $p.ExitCode }); Out = [string]$outTask.Result; Err = [string]$errTask.Result; TimedOut = $timedOut }
    } finally { $p.Dispose() }
}
function Get-ClaudeCliStatus {
    $exe = Get-ClaudeCli
    if (-not $exe) { return [pscustomobject]@{ Installed = $false; LoggedIn = $false; Exe = $null; Method = 'none' } }
    $loggedIn = $false; $method = 'none'
    try { $r = Invoke-ClaudeCli $exe @('auth', 'status') $null 30; $j = $r.Out | ConvertFrom-Json; $loggedIn = [bool]$j.loggedIn; $method = [string]$j.authMethod } catch {}
    return [pscustomobject]@{ Installed = $true; LoggedIn = $loggedIn; Exe = $exe; Method = $method }
}
# How to sign a login in: the creator's own act, in a terminal. The app never signs in for anyone.
function Get-ClaudeSignInHowTo([string]$folder) {
    if ($folder) { return "To sign in: open a terminal and run: set CLAUDE_CONFIG_DIR=$folder then claude, then /login" }
    return 'To sign in: open a terminal and run: claude, then /login'
}
# "Check sign-in" for ONE login: asks the Claude tool "auth status" with that login's folder. Only ever run when the
# creator presses the button; never when a page opens, never when a page is drawn. Returns LoggedIn, Method and Said.
function Test-ClaudeLoginSignIn([string]$folder) {
    $exe = Get-ClaudeCli
    if (-not $exe) { return [pscustomobject]@{ LoggedIn = $false; Method = 'none'; Said = "The Claude tool was not found on this $(if (Test-ClipIsMac) { 'Mac' } else { 'PC' })." } }
    $j = $null; $r = $null
    try { $r = Invoke-ClaudeCliRun $exe @('auth', 'status') $null 30 $folder; $j = $r.Out | ConvertFrom-Json } catch { $j = $null }
    if ($j -and [bool]$j.loggedIn) { return [pscustomobject]@{ LoggedIn = $true; Method = [string]$j.authMethod; Said = "Signed in$(if ([string]$j.authMethod) { " ($([string]$j.authMethod))" })." } }
    $why = if ($r -and $r.TimedOut) { 'The Claude tool did not answer.' } else { 'Not signed in.' }
    return [pscustomobject]@{ LoggedIn = $false; Method = 'none'; Said = "$why $(Get-ClaudeSignInHowTo $folder)" }
}
# For the setup check: the logins by name and folder, and the sign-in folders found on this PC. Nothing else.
function Get-ClaudeLoginSetupText {
    $l = @(Get-ClaudeLogins); $f = @(Find-ClaudeSignInFolders)
    $t = 'In this order: ' + ((@($l | ForEach-Object { "$($_.name) ($(if ($_.folder) { $_.folder } else { 'the usual sign-in' })$(if (-not $_.on) { ', switched off' }))" })) -join '; ') + '.'
    $t += ' Sign-in folders found on this PC: ' + $(if ($f.Count) { (@($f | ForEach-Object { $_.Folder })) -join '; ' } else { 'none' }) + '.'
    return $t
}

# ---------- running editing commands an AI wrote (AI free hand) ----------
# The AI gives argument lists for the video tool. Before one is run it must pass this check, which works from
# what is ALLOWED, not from a list of bad words: only known options, only plain file names inside the work
# folder, no addresses of any kind, and no filter that loads a plug-in, talks to the network or writes its own files.
# Returns $null when the step is safe to run, otherwise the reason in plain words.
$script:FfOptValue = @('-i', '-ss', '-sseof', '-t', '-to', '-vf', '-af', '-filter_complex', '-filter:v', '-filter:a', '-map', '-c', '-c:v', '-c:a', '-codec', '-codec:v', '-codec:a', '-vcodec', '-acodec',
    '-preset', '-crf', '-cq', '-qp', '-b:v', '-b:a', '-maxrate', '-bufsize', '-pix_fmt', '-r', '-s', '-ar', '-ac', '-frames:v', '-vframes', '-movflags', '-loop', '-f', '-update', '-q:v', '-q:a', '-qscale:v', '-g',
    '-tune', '-profile:v', '-level', '-rc', '-fps_mode', '-vsync', '-async', '-itsoffset', '-stream_loop', '-avoid_negative_ts', '-threads', '-filter_threads', '-bf', '-aspect', '-sws_flags',
    '-max_muxing_queue_size', '-fflags', '-start_number', '-framerate', '-video_size', '-pixel_format', '-shortest_buf_duration', '-af_threads', '-ab', '-vb', '-rc-lookahead', '-spatial-aq', '-temporal-aq', '-color_range', '-colorspace', '-color_primaries', '-color_trc')
$script:FfOptFlag = @('-y', '-n', '-hide_banner', '-nostdin', '-shortest', '-an', '-vn', '-sn', '-dn', '-copyts', '-start_at_zero', '-accurate_seek', '-noaccurate_seek', '-nostats')
$script:FfFormats = @('lavfi', 'mp4', 'mov', 'matroska', 'image2', 'wav', 'mp3', 'srt', 'ass', 'concat')
function Test-FfmpegFileName([string]$name) { return ($name -match '^[A-Za-z0-9_][A-Za-z0-9_ ./-]*\.(mp4|mov|mkv|png|jpg|jpeg|wav|m4a|mp3|aac|ogg|srt|ass|txt)$' -and $name -notmatch '\.\.' -and $name -notmatch '//' ) }
function Test-FfmpegFilterText([string]$f) {
    if ($f -match '://' -or $f -match '(?i)(^|[=:,''\s\[;])[a-z]:[\\/]' -or $f -match '\\\\' -and $f -match '(^|=)\\\\[^\\]' -or $f -match '\.\.[\\/]') { return 'it names something outside the work folder' }
    if ($f -match '(?i)(^|[,;\]\s])(zmq|azmq|frei0r|frei0r_src|ladspa|lv2|ocv|sendcmd|asendcmd|dnn_[a-z]+|sr|derain|libplacebo|openclsrc|vidstabdetect|vidstabtransform|acrossfade_file|tee)\s*(=|,|;|\[|$)') { return "it uses a filter that is not allowed ($($Matches[2]))" }
    if ($f -match '(?i)\b(textfile|stats_file|logfile|file_name|commands_file)\s*=') { return "it uses a filter setting that reads or writes its own file ($($Matches[1]))" }
    foreach ($m in [regex]::Matches($f, '(?i)\bfontfile\s*=\s*''?([^:,''\]]+)')) { if ($m.Groups[1].Value -notmatch '^fonts/[A-Za-z0-9_ .-]+\.(ttf|otf)$') { return "a font must come from the fonts folder (fontfile=fonts/NAME), not $($m.Groups[1].Value)" } }
    foreach ($m in [regex]::Matches($f, '(?i)(^|[,;\]])\s*(movie|amovie|subtitles|ass|lut3d)\s*=\s*(?:filename=|f=)?''?([^:,''\]\[;]+)')) { if (-not (Test-FfmpegFileName $m.Groups[3].Value.Trim())) { return "the $($m.Groups[2].Value) filter must name a plain file in the work folder, not $($m.Groups[3].Value)" } }
    return $null
}
function Test-FfmpegStepSafe([string[]]$a) {
    $lavfi = $false
    for ($i = 0; $i -lt $a.Count; $i++) {
        $x = [string]$a[$i]
        if ($x.StartsWith('-') -and $x -notmatch '^-\d') {
            $opt = $x -replace ':(\d+|[vas]:\d+)$', ''      # -c:v:0 and -filter:a:1 count as -c:v and -filter:a
            if ($script:FfOptFlag -contains $opt) { continue }
            if ($script:FfOptValue -notcontains $opt) { return "the option $x is not on the allowed list" }
            if ($i + 1 -ge $a.Count) { return "the option $x has no value" }
            $v = [string]$a[++$i]
            switch -Regex ($opt) {
                '^-f$' { if ($script:FfFormats -notcontains $v) { return "the format $v is not on the allowed list" }; $lavfi = ($v -eq 'lavfi') }
                '^-i$' { if ($lavfi) { $why = Test-FfmpegFilterText $v; if ($why) { return "an input was refused: $why" }; $lavfi = $false } elseif (-not (Test-FfmpegFileName $v)) { return "an input must be a plain file name in the work folder, not $v" } }
                '^(-vf|-af|-filter_complex|-filter:v|-filter:a)$' { $why = Test-FfmpegFilterText $v; if ($why) { return "a filter was refused: $why" } }
                default { if ($v -match '://' -or $v -match '[\\]' -or $v -match '^[A-Za-z]:' -or $v -match '\.\.') { return "the value of $x is not allowed: $v" } }
            }
            continue
        }
        if (-not (Test-FfmpegFileName $x)) { return "an output must be a plain file name in the work folder, not $x" }      # anything that is not an option is a file to write
    }
    return $null
}
# ---------- the AI seats: a pilot and an optional co-pilot ----------
# Any AI can drive Clip Studio. Settings hold two seats (settings.json, "ai"):
#   pilot    does the work: judges moments, plans the edit, writes, chats.
#   copilot  a second, different AI. Its role is "backup" (steps in when the pilot fails) or "check"
#            (reads the pilot's answer against the same material and corrects it if it is clearly wrong).
# A seat is one of:
#   claude-login  the Claude tool signed in on this PC (no key)
#   anthropic     Claude with an API key (ANTHROPIC_API_KEY)
#   other         any service that speaks the common "chat completions" format: OpenAI, Google Gemini,
#                 OpenRouter, or a free model running on this PC (Ollama, LM Studio). Needs an address and a model name.
# Keys are kept in the Windows user settings, typed on the AI page; they are never written to a file here.
# With no "ai" in settings the app behaves as it always did: an Anthropic key if one is saved, else the Claude login.
function Get-AiSeats {
    $ai = $null; try { $ai = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).ai } catch { }
    if (-not $ai -or -not $ai.pilot -or -not [string]$ai.pilot.kind) { return $null }
    $norm = { param($s, [string]$envName)
        $k = [string]$s.kind; if ('claude-login', 'anthropic', 'other' -notcontains $k) { return $null }
        $label = switch ($k) { 'claude-login' { 'Claude (your login)' } 'anthropic' { 'Claude (API key)' } default { $m = [string]$s.model; if ($m) { $m } else { 'another AI' } } }
        [pscustomobject]@{ kind = $k; base = ([string]$s.base).Trim().TrimEnd('/'); model = ([string]$s.model).Trim(); keyEnv = $envName; name = $label } }
    $pilot = & $norm $ai.pilot 'CLIPSTUDIO_PILOT_KEY'; if (-not $pilot) { return $null }
    $co = $null; if ($ai.copilot) { $co = & $norm $ai.copilot 'CLIPSTUDIO_COPILOT_KEY' }
    return [pscustomobject]@{ pilot = $pilot; copilot = $co; role = $(if ([string]$ai.copilotRole -eq 'check') { 'check' } else { 'backup' }) }
}
function Get-AiSeatKey($seat) {
    $name = if ($seat.kind -eq 'anthropic') { 'ANTHROPIC_API_KEY' } else { [string]$seat.keyEnv }
    if (-not $name) { return $null }
    return (Get-AiKey -Name $name)      # Platform.ps1, the one key store: Windows this process, the user, the machine (as before); a Mac also the Keychain
}
# Asked first by every AI feature. A real key means "call Claude directly"; 'gateway' means "send it through
# Invoke-AiMessages"; nothing means "use the Claude login on this PC".
function Get-AnthropicKey {
    $seats = Get-AiSeats
    if (-not $seats) { return (Get-AiKey -Name 'ANTHROPIC_API_KEY') }      # Platform.ps1, the one key store
    if ($seats.copilot) { return 'gateway' }
    switch ($seats.pilot.kind) { 'claude-login' { return $null } 'anthropic' { $k = Get-AiSeatKey $seats.pilot; if ($k) { return $k } else { return $null } } default { return 'gateway' } }
}
function Write-AiLog([string]$m) { try { if (Get-Command Write-Log -ErrorAction SilentlyContinue) { Write-Log $m } } catch { } }
# The text of one message, whatever shape its content has.
function Get-AiText($content) { if ($content -is [string]) { return $content }; return ((@($content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { [string]$_.text }) -join "`n") }
# The same conversation in the "chat completions" shape the other services use.
function ConvertTo-ChatMessages([string]$system, $messages) {
    $out = @(); if ($system) { $out += @{ role = 'system'; content = $system } }
    foreach ($m in @($messages)) {
        if ($m.content -is [string]) { $out += @{ role = [string]$m.role; content = [string]$m.content }; continue }
        $parts = @(foreach ($b in @($m.content)) {
            if ($b.type -eq 'text') { @{ type = 'text'; text = [string]$b.text } }
            elseif ($b.type -eq 'image' -and $b.source.data) { @{ type = 'image_url'; image_url = @{ url = "data:$([string]$b.source.media_type);base64,$([string]$b.source.data)" } } }
        })
        $out += @{ role = [string]$m.role; content = $parts }
    }
    return $out
}
# Asks one seat. Returns the answer as text, or throws with a plain reason.
function Invoke-AiSeat($seat, [string]$system, $messages, [int]$timeoutSec = 240) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    switch ($seat.kind) {
        'other' {
            if (-not $seat.base -or -not $seat.model) { throw "$($seat.name) has no address or model name set (AI page)" }
            $headers = @{}; $k = Get-AiSeatKey $seat; if ($k) { $headers['Authorization'] = "Bearer $k" }
            $body = @{ model = $seat.model; messages = @(ConvertTo-ChatMessages $system $messages) } | ConvertTo-Json -Depth 20 -Compress
            $r = Invoke-RestMethod -Method Post -Uri "$($seat.base)/chat/completions" -Headers $headers -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec $timeoutSec
            $c = $r.choices[0].message.content
            $text = if ($c -is [string]) { $c } else { (@($c) | ForEach-Object { [string]$_.text }) -join '' }
            if (-not ([string]$text).Trim()) { throw "$($seat.name) gave an empty answer" }
            return [string]$text
        }
        'anthropic' {
            $k = Get-AiSeatKey $seat; if (-not $k) { throw 'no Claude API key is saved' }
            $body = @{ model = $(if ($seat.model) { $seat.model } else { $script:ClaudeModel }); max_tokens = 16000; system = $system; messages = @($messages) } | ConvertTo-Json -Depth 20 -Compress
            $r = Invoke-RestMethod -Method Post -Uri 'https://api.anthropic.com/v1/messages' -Headers @{ 'x-api-key' = $k; 'anthropic-version' = '2023-06-01' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec $timeoutSec
            if ([string]$r.stop_reason -eq 'refusal') { throw 'Claude declined this request' }
            return (Get-AiText $r.content)
        }
        default {      # claude-login: the request goes into a folder as files, and the Claude tool reads them
            $st = Get-ClaudeCliStatus; if (-not $st.LoggedIn) { throw 'the Claude tool is not signed in on this PC' }
            $work = Join-Path (Get-ClipTempDir) ("clip-ai-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $work | Out-Null
            try {
                $utf8 = New-Object Text.UTF8Encoding($false); $sb = New-Object Text.StringBuilder; $imgs = @()
                foreach ($m in @($messages)) {
                    if (@($messages).Count -gt 1) { [void]$sb.AppendLine("## $(if ([string]$m.role -eq 'assistant') { 'The first editor answered' } else { 'Request' })") }
                    [void]$sb.AppendLine((Get-AiText $m.content)); [void]$sb.AppendLine('')
                    if ($m.content -isnot [string]) { foreach ($b in @($m.content)) { if ($b.type -eq 'image' -and $b.source.data) { $f = "image$($imgs.Count + 1).jpg"; [IO.File]::WriteAllBytes((Join-Path $work $f), [Convert]::FromBase64String([string]$b.source.data)); $imgs += $f } } }
                }
                [IO.File]::WriteAllText((Join-Path $work 'request.md'), $sb.ToString(), $utf8); [IO.File]::WriteAllText((Join-Path $work 'brief.md'), $system, $utf8)
                $prompt = "Read request.md$(if ($imgs) { ' and ' + ($imgs -join ', ') }) in the current folder with the Read tool, then answer exactly as your instructions say."
                $common = @('--output-format', 'json', '--system-prompt-file', (Join-Path $work 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
                $r = Invoke-ClaudeCli $st.Exe (@('-p', $prompt, '--model', 'opus') + $common) $work $timeoutSec
                $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { }
                if (-not $j -or $j.is_error) { $r = Invoke-ClaudeCli $st.Exe (@('-p', $prompt) + $common) $work $timeoutSec; $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { } }
                if (-not $j -or $j.is_error) { throw "the Claude tool did not answer ($(([string]$r.Err).Trim()))" }
                return [string]$j.result
            } finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}
function Test-AiJson([string]$t) { $t = $t.Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''; try { [void]($t | ConvertFrom-Json); return $true } catch { return $false } }
# The one door every AI feature goes through when seats are set. Takes the request the way the features
# already build it for Claude, and returns an answer in the shape they already read (content[0].text).
function Invoke-AiMessages([string]$bodyJson, [int]$timeoutSec = 240) {
    $seats = Get-AiSeats; if (-not $seats) { throw 'No AI is chosen. Choose one on the AI page.' }
    $b = $bodyJson | ConvertFrom-Json
    $system = [string]$b.system; $messages = @($b.messages)
    $schema = $null; try { $schema = $b.output_config.format.schema } catch { }
    if ($schema) { $system += "`n`nAnswer with JSON only, no other words, matching this JSON schema exactly:`n" + ($schema | ConvertTo-Json -Depth 30 -Compress) }
    $text = $null; $by = $seats.pilot.name
    try { $text = Invoke-AiSeat $seats.pilot $system $messages $timeoutSec }
    catch {
        if (-not $seats.copilot) { throw "$($seats.pilot.name) could not do it: $($_.Exception.Message)" }
        Write-AiLog "the pilot ($($seats.pilot.name)) could not do it ($($_.Exception.Message)); the co-pilot ($($seats.copilot.name)) is taking over"
        try { $text = Invoke-AiSeat $seats.copilot $system $messages $timeoutSec; $by = "$($seats.copilot.name), standing in for the pilot" }
        catch { throw "Neither AI could do it. Pilot and co-pilot both failed; the co-pilot said: $($_.Exception.Message)" }
        return [pscustomobject]@{ content = @([pscustomobject]@{ type = 'text'; text = [string]$text }); stop_reason = 'end_turn'; model = $by }
    }
    if ($seats.copilot -and $seats.role -eq 'check') {
        try {
            $ask = 'You are the second editor. Above is the request and the first editor''s answer. Check the answer against the instructions and the material. If it is right, repeat it exactly. If something is clearly wrong (a wrong time, a claim the material does not support, a broken format, a rule ignored), give the corrected answer in exactly the same format. Do not change things that are only a matter of taste. Reply with the final answer only.'
            $second = Invoke-AiSeat $seats.copilot $system (@($messages) + @(@{ role = 'assistant'; content = [string]$text }, @{ role = 'user'; content = $ask })) $timeoutSec
            $ok = ([string]$second).Trim() -and (-not (Test-AiJson $text) -or (Test-AiJson $second))
            if ($ok) { $changed = (([string]$second).Trim() -ne ([string]$text).Trim()); Write-AiLog "the co-pilot ($($seats.copilot.name)) checked the pilot's answer: $(if ($changed) { 'corrected it' } else { 'agreed' })"; $text = $second; $by = "$($seats.pilot.name), checked by $($seats.copilot.name)" }
            else { Write-AiLog "the co-pilot's check could not be used, so the pilot's answer stands" }
        } catch { Write-AiLog "the co-pilot could not check it ($($_.Exception.Message)), so the pilot's answer stands" }
    }
    return [pscustomobject]@{ content = @([pscustomobject]@{ type = 'text'; text = [string]$text }); stop_reason = 'end_turn'; model = $by }
}
# Makes a project that was just written into CapCut's project folder show up in CapCut.
# CapCut only reads its project list when it starts, so: start it, or if it is already open, close it
# the normal way (it saves on its own) and start it again. Returns a line to show the user.
# Off Windows nothing is started or closed for you (how CapCut is restarted on a Mac is not known): it says what to do.
function Show-InCapCut {
    if (-not (Test-ClipIsWindows)) {
        if ((Test-ClipIsMac) -and [IO.Directory]::Exists('/Applications/CapCut.app')) { return 'Open CapCut (close it first if it is open): the project is first in the list.' }
        return 'CapCut is not installed, so only the separate pieces were saved.'
    }
    $exe = Join-Path $env:LOCALAPPDATA 'CapCut\Apps\CapCut.exe'
    if (-not (Test-Path $exe)) { return 'CapCut is not installed, so only the separate pieces were saved.' }
    $running = @(Get-Process CapCut -ErrorAction SilentlyContinue)
    if ($running) {
        foreach ($p in $running) { try { if ($p.MainWindowHandle -ne [IntPtr]::Zero) { [void]$p.CloseMainWindow() } } catch { } }
        $until = (Get-Date).AddSeconds(12)
        while ((Get-Date) -lt $until -and @(Get-Process CapCut -ErrorAction SilentlyContinue).Count) { Start-Sleep -Milliseconds 400 }
        if (@(Get-Process CapCut -ErrorAction SilentlyContinue).Count) { return 'The project is ready, but CapCut is busy and did not close. Close CapCut and open it again; the project is first in the list.' }
    }
    try { Start-Process $exe } catch { return "The project is ready, but CapCut could not be started: $($_.Exception.Message)" }
    return 'CapCut is opening. The project is first in the list: click it to edit.'
}

# ---------- learning: the streamer's standing rules, and ideas for the app itself ----------
# house-rules.txt: one rule per line, in plain words. Every Claude step (picking clips, chat, ask for changes) is told to follow them.
# app-ideas.txt: things the app could not do or should do better, noted as they come up. Read when the app is next worked on.
$script:FeedbackDir = Join-Path $PSScriptRoot 'Feedback'; if ($env:CLIP_FEEDBACK_DIR) { $script:FeedbackDir = [string]$env:CLIP_FEEDBACK_DIR }      # a test points every script (Review-App, Send-Feedback, the setup check) at its own copy
$script:RulesFile = Join-Path $script:FeedbackDir 'house-rules.txt'
$script:IdeasFile = Join-Path $script:FeedbackDir 'app-ideas.txt'
function Initialize-Feedback {
    New-Item -ItemType Directory -Force $script:FeedbackDir | Out-Null
    if (-not (Test-Path $script:RulesFile)) { [IO.File]::WriteAllText($script:RulesFile, "# Your standing rules for clips. One rule per line, in plain words. Lines starting with # are ignored.`r`n# Claude follows these when it picks clips, chats about a clip and makes changes. Edit or delete lines freely.`r`n", (New-Object Text.UTF8Encoding($false))) }
    if (-not (Test-Path $script:IdeasFile)) { [IO.File]::WriteAllText($script:IdeasFile, "# Ideas for making Clip Studio better, noted as they come up (date, where it came from, the idea).`r`n", (New-Object Text.UTF8Encoding($false))) }
}
function Get-HouseRules {
    if (-not (Test-Path $script:RulesFile)) { return @() }
    return @(Get-Content $script:RulesFile -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' })
}
function Get-HouseRulesText {
    $r = @(Get-HouseRules); if (-not $r) { return '' }
    return "The streamer's standing rules. They wrote or approved these, so follow them unless they say otherwise right now:`n" + (($r | ForEach-Object { "- $_" }) -join "`n")
}
function Add-HouseRule([string]$rule) {
    $rule = (($rule -replace '\s+', ' ').Trim()).Trim('"'); if (-not $rule -or $rule.Length -gt 300) { return $false }
    Initialize-Feedback
    if (@(Get-HouseRules | Where-Object { $_ -ieq $rule })) { return $false }
    Add-Content -Path $script:RulesFile -Value $rule -Encoding UTF8; return $true
}
function Get-AppIdeas { if (-not (Test-Path $script:IdeasFile)) { return @() }; return @(Get-Content $script:IdeasFile -Encoding UTF8 | Where-Object { $_.Trim() -and $_ -notmatch '^#' }) }
function Add-AppIdea([string]$idea, [string]$source = 'app') {
    $idea = ($idea -replace '\s+', ' ').Trim(); if (-not $idea) { return $false }
    Initialize-Feedback
    $short = $idea.Substring(0, [Math]::Min(500, $idea.Length))
    if (@(Get-AppIdeas | Where-Object { $_.EndsWith($short) })) { return $false }
    Add-Content -Path $script:IdeasFile -Value ("{0}  [{1}]  {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $source, $short) -Encoding UTF8; return $true
}

# ---------- your socials: handles kept in one place, shown as a tag on made clips ----------
$script:SocialsFile = Join-Path $PSScriptRoot 'socials.json'
if ($env:CLIP_SOCIALS_FILE) { $script:SocialsFile = $env:CLIP_SOCIALS_FILE }   # lets a test use its own file
$script:SocialPlatforms = 'TikTok', 'Instagram', 'YouTube', 'Twitch', 'Kick', 'X'
function Get-Socials {
    $o = [ordered]@{ show = 'end'; seconds = 4; position = 'bottom'; lead = 'Follow'; other = ''; handles = [ordered]@{} }
    foreach ($p in $script:SocialPlatforms) { $o.handles[$p] = '' }
    if (Test-Path $script:SocialsFile) {
        try {
            $j = Get-Content $script:SocialsFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson
            foreach ($k in 'show', 'position', 'lead', 'other') { if ($j.PSObject.Properties[$k]) { $o[$k] = [string]$j.$k } }
            if ($j.PSObject.Properties['seconds']) { $o.seconds = [Math]::Min(15, [Math]::Max(2, [int]$j.seconds)) }
            if ($j.handles) { foreach ($p in $script:SocialPlatforms) { if ($j.handles.PSObject.Properties[$p]) { $o.handles[$p] = [string]$j.handles.$p } } }
        } catch { }
    }
    return $o
}
function Save-Socials($o) { Save-TextSafe $script:SocialsFile ($o | ConvertTo-Json -Depth 4) }
# The line burned onto a clip, or '' when the tag is off or nothing is filled in.
function Get-SocialTag($o, [switch]$EvenIfOff) {
    if (-not $o) { $o = Get-Socials }
    if (-not $EvenIfOff -and [string]$o.show -eq 'off') { return '' }
    $bits = @(); foreach ($p in $script:SocialPlatforms) { $h = ([string]$o.handles[$p]).Trim(); if ($h) { $bits += "$p $h" } }
    $other = ([string]$o.other).Trim(); if ($other) { $bits += $other }
    if (-not $bits) { return '' }
    $lead = ([string]$o.lead).Trim()
    return $(if ($lead) { "${lead}:  " } else { '' }) + ($bits -join ('  ' + [char]0x2022 + '  '))
}

# ---------- socials: the logos ----------
# Each logo is a simple one-colour drawing in a 100 x 100 box, written as subtitle drawing commands
# (m = move, l = line, b = curve). Holes are drawn the other way round. These are hand-made likenesses, not official artwork.
function Get-LogoRound([double]$x0, [double]$y0, [double]$x1, [double]$y1, [double]$r, [switch]$Hole) {
    $k = 0.5523 * $r; $f = { param($v) [string][int][Math]::Round($v) }
    if (-not $Hole) {
        return "m $(& $f ($x0+$r)) $(& $f $y0) l $(& $f ($x1-$r)) $(& $f $y0) b $(& $f ($x1-$r+$k)) $(& $f $y0) $(& $f $x1) $(& $f ($y0+$r-$k)) $(& $f $x1) $(& $f ($y0+$r)) l $(& $f $x1) $(& $f ($y1-$r)) b $(& $f $x1) $(& $f ($y1-$r+$k)) $(& $f ($x1-$r+$k)) $(& $f $y1) $(& $f ($x1-$r)) $(& $f $y1) l $(& $f ($x0+$r)) $(& $f $y1) b $(& $f ($x0+$r-$k)) $(& $f $y1) $(& $f $x0) $(& $f ($y1-$r+$k)) $(& $f $x0) $(& $f ($y1-$r)) l $(& $f $x0) $(& $f ($y0+$r)) b $(& $f $x0) $(& $f ($y0+$r-$k)) $(& $f ($x0+$r-$k)) $(& $f $y0) $(& $f ($x0+$r)) $(& $f $y0)"
    }
    return "m $(& $f ($x0+$r)) $(& $f $y0) b $(& $f ($x0+$r-$k)) $(& $f $y0) $(& $f $x0) $(& $f ($y0+$r-$k)) $(& $f $x0) $(& $f ($y0+$r)) l $(& $f $x0) $(& $f ($y1-$r)) b $(& $f $x0) $(& $f ($y1-$r+$k)) $(& $f ($x0+$r-$k)) $(& $f $y1) $(& $f ($x0+$r)) $(& $f $y1) l $(& $f ($x1-$r)) $(& $f $y1) b $(& $f ($x1-$r+$k)) $(& $f $y1) $(& $f $x1) $(& $f ($y1-$r+$k)) $(& $f $x1) $(& $f ($y1-$r)) l $(& $f $x1) $(& $f ($y0+$r)) b $(& $f $x1) $(& $f ($y0+$r-$k)) $(& $f ($x1-$r+$k)) $(& $f $y0) $(& $f ($x1-$r)) $(& $f $y0) l $(& $f ($x0+$r)) $(& $f $y0)"
}
function Get-LogoDisc([double]$cx, [double]$cy, [double]$r, [switch]$Hole) { return Get-LogoRound ($cx - $r) ($cy - $r) ($cx + $r) ($cy + $r) $r -Hole:$Hole }
function Get-LogoPoly([int[]]$pts, [switch]$Hole) {
    $pairs = @(); for ($i = 0; $i -lt $pts.Count; $i += 2) { $pairs += , @($pts[$i], $pts[$i + 1]) }
    if ($Hole) { [array]::Reverse($pairs) }
    return "m $($pairs[0][0]) $($pairs[0][1]) l " + ((@($pairs | Select-Object -Skip 1) + , $pairs[0] | ForEach-Object { "$($_[0]) $($_[1])" }) -join ' ')
}
function Get-SocialLogo([string]$platform) {
    switch ($platform) {
        'YouTube'   { return (Get-LogoRound 0 15 100 85 22) + ' ' + (Get-LogoPoly @(40, 33, 68, 50, 40, 67) -Hole) }
        'Twitch'    { return (Get-LogoPoly @(12, 6, 94, 6, 94, 58, 70, 82, 52, 82, 36, 96, 36, 82, 12, 82)) + ' ' + (Get-LogoPoly @(44, 24, 54, 24, 54, 50, 44, 50) -Hole) + ' ' + (Get-LogoPoly @(66, 24, 76, 24, 76, 50, 66, 50) -Hole) }
        'X'         { return (Get-LogoPoly @(8, 8, 32, 8, 92, 92, 68, 92)) + ' ' + (Get-LogoPoly @(80, 8, 92, 8, 58, 48, 52, 40)) + ' ' + (Get-LogoPoly @(42, 52, 48, 60, 20, 92, 8, 92)) }
        'Kick'      { return Get-LogoPoly @(10, 5, 40, 5, 40, 30, 50, 30, 50, 18, 60, 18, 60, 5, 92, 5, 92, 32, 80, 32, 80, 42, 68, 42, 68, 58, 80, 58, 80, 68, 92, 68, 92, 95, 60, 95, 60, 82, 50, 82, 50, 70, 40, 70, 40, 95, 10, 95) }
        'Instagram' { return (Get-LogoRound 5 5 95 95 26) + ' ' + (Get-LogoRound 15 15 85 85 18 -Hole) + ' ' + (Get-LogoDisc 50 50 24) + ' ' + (Get-LogoDisc 50 50 14 -Hole) + ' ' + (Get-LogoDisc 73 27 6) }
        'TikTok'    { return (Get-LogoDisc 36 70 24) + ' ' + (Get-LogoDisc 36 70 11 -Hole) + ' ' + (Get-LogoPoly @(47, 6, 60, 6, 60, 70, 47, 70)) + ' ' + (Get-LogoPoly @(60, 6, 65, 6, 71, 22, 90, 30, 90, 45, 73, 41, 60, 30)) }
    }
    return ''
}
# The filled-in socials, in order: Platform, Handle, Logo (drawing commands, '' if there is none).
function Get-SocialParts($o) {
    if (-not $o) { $o = Get-Socials }
    $list = @(); foreach ($p in $script:SocialPlatforms) { $h = ([string]$o.handles[$p]).Trim(); if ($h) { $list += [pscustomobject]@{ Platform = $p; Handle = $h; Logo = (Get-SocialLogo $p) } } }
    return $list
}
# The tag as one ready-made subtitle line: lead words, then logo + handle for each, then the extra line.
function Get-SocialTagAss($o) {
    if (-not $o) { $o = Get-Socials }
    if ([string]$o.show -eq 'off') { return '' }
    $clean = { param($t) ((([string]$t) -replace '[{}\\]', '') -replace '\s+', ' ').Trim() }
    # Platforms that share one handle are shown as their logos side by side with the handle once, and the text is
    # sized so the whole tag stays on ONE line: two lines ran into the captions and the game's own subtitles.
    $groups = @(); foreach ($x in @(Get-SocialParts $o)) { $h = & $clean $x.Handle; $g = $groups | Where-Object { $_.Handle -ieq $h } | Select-Object -First 1; if ($g) { $g.Logos += $x.Logo } else { $groups += [pscustomobject]@{ Handle = $h; Logos = @($x.Logo) } } }
    $other = & $clean $o.other; $lead = & $clean $o.lead
    if (-not $groups -and -not $other) { return '' }
    $chars = $(if ($lead) { $lead.Length + 2 } else { 0 }) + $(if ($other) { $other.Length + 3 } else { 0 })
    foreach ($g in $groups) { $chars += $g.Handle.Length + 1.6 * $g.Logos.Count + 3 }
    $fs = [int][Math]::Max(26, [Math]::Min(44, [Math]::Floor(900 / ([Math]::Max(1, $chars) * 0.44)))); $ls = [int]($fs * 1.1)
    $bits = @(); foreach ($g in $groups) { $bits += (($g.Logos | ForEach-Object { "{\fscx$ls\fscy$ls\p1}$($_){\p0\fscx100\fscy100}" }) -join '\h') + "\h\h$($g.Handle)" }
    if ($other) { $bits += $other }
    return "{\q2\fs$fs}" + $(if ($lead) { "$lead\h\h" } else { '' }) + ($bits -join '\h\h\h')
}

# CapCut's own project folder, or $null when it is not there. CLIP_CAPCUT_DIR first (a test's folder); then Windows:
# %LOCALAPPDATA%\CapCut\User Data\Projects\com.lveditor.draft, as the app always looked; a Mac:
# ~/Movies/CapCut/User Data/Projects/com.lveditor.draft (where CapCut for Mac is said to keep it: NOT looked up on a Mac yet).
function Get-CapCutDraftsDir {
    $d = [string]$env:CLIP_CAPCUT_DIR
    if (-not $d) {
        if (Test-ClipIsWindows) { $l = Get-ClipDataDir 'Local'; if (-not $l) { return $null }; $d = Join-Path $l 'CapCut\User Data\Projects\com.lveditor.draft' }
        elseif (Test-ClipIsMac) { $d = Join-Path (Join-Path (Join-Path (Join-Path (Get-ClipVideosDir) 'CapCut') 'User Data') 'Projects') 'com.lveditor.draft' }
        else { return $null }
    }
    $d = $d.TrimEnd('\', '/'); if ([IO.Directory]::Exists($d)) { return $d }
    return $null
}
# Puts one finished clip into CapCut exactly as it was made, and returns a line to show the user (-AsResult: @{ ok; said }).
# The project is written by New-CapCutDraft.ps1, which takes the CapCut folder to write into (-DraftsRoot: this machine's own, or CLIP_CAPCUT_DIR).
# A copy of the writer without that parameter is run only for the Windows folder: never for CLIP_CAPCUT_DIR (a test must not write into the real CapCut) and never on a Mac, which says so.
function Send-ClipToCapCut([string]$file, [string]$name, [switch]$AsResult) {
    $ok = $false
    $dir = Get-CapCutDraftsDir
    if (-not $dir) { $said = $(if (Test-ClipIsWindows) { 'CapCut is not installed on this PC, so nothing was sent.' } else { 'CapCut is not installed on this computer, so nothing was sent.' }) }
    else {
        $writer = Join-Path $PSScriptRoot 'New-CapCutDraft.ps1'
        $takesRoot = $false; try { $takesRoot = [bool](Get-Command $writer -ErrorAction Stop).Parameters.ContainsKey('DraftsRoot') } catch { }
        $usual = (Test-ClipIsWindows) -and -not $env:CLIP_CAPCUT_DIR
        if (-not $takesRoot -and -not $usual) { $said = 'Not available on this machine: sending to CapCut (this copy of the project writer only knows the Windows CapCut folder).' }
        else {
            try {
                if ($takesRoot) { $out = & $writer -ClipFile $file -Name $name -DraftsRoot $dir } else { $out = & $writer -ClipFile $file -Name $name }
                $ok = $true; $said = "Sent to CapCut as it is, with everything on it. " + (Show-InCapCut)
            } catch { if (-not $AsResult) { throw }; $said = "CapCut could not take it: $($_.Exception.Message)" }
        }
    }
    if ($AsResult) { return [pscustomobject]@{ ok = $ok; said = $said } }
    return $said
}

# ---------- where recordings and clips are kept ----------
# The one answer to "where are this recording's clips". Every page and every worker asks here, so no two of
# them can look in different places:
#   recordings          the folder Streamlabs records into; the Windows Videos folder when that is not known
#   a recording's clips Highlights\<recording name>, beside the recording
#   ready to post       Highlights\Posted
# The environment variable CLIPSTUDIO_RECORDINGS points all of it at another folder (the tests use this, so they
# never read or write the creator's own clips).
# Off Windows there is no Streamlabs Desktop of his to ask: the folder is CLIPSTUDIO_RECORDINGS, else Clip Studio's own folder
# (Get-ClipOwnRecordingsDir: a Mac's Movies/Clip Studio), made empty the first time it is asked for. Never the bare Movies folder,
# where the owner's own films are. Windows is exactly as it always was.
function Get-RecordingFolder {
    if ($env:CLIPSTUDIO_RECORDINGS) { return [string]$env:CLIPSTUDIO_RECORDINGS }
    if (Test-ClipIsWindows) {
        $ini = Join-Path $env:APPDATA 'slobs-client\basic.ini'
        if (Test-Path $ini) {
            $line = Get-Content $ini | Where-Object { $_ -match '^FilePath=' } | Select-Object -First 1
            if ($line) { $p = ($line -replace '^FilePath=', '') -replace '\\\\', '\' -replace '/', '\'; if (Test-Path $p) { return $p } }
        }
        return (Get-ClipVideosDir)
    }
    $own = Get-ClipOwnRecordingsDir
    if (-not [IO.Directory]::Exists($own) -and (Test-ClipMayMakeOwnFolder)) { try { [void][IO.Directory]::CreateDirectory($own) } catch { Add-SilentError $_ } }
    return $own
}
# Whether Get-RecordingFolder may make Clip Studio's own folder. Always, on a real Mac. The one exception is the tests' pretend Mac
# (Platform.ps1's CLIP_PLATFORM seam) on a PC whose home is still the PC's real profile: there it never makes a folder in the real
# profile; a check that wants it made stands in a made-up home.
function Test-ClipMayMakeOwnFolder {
    if (-not (Get-ClipPretendPlatform) -and [string]$env:CLIP_TESTS_NO_REAL_TOOLS -ne '1' -and [string]$env:CLIP_UNDER_TESTS -ne '1') { return $true }      # a whole test run on a real Mac (JOIN 3), or any whole test run (CLIP_UNDER_TESTS, M20), is held like the pretend Mac: never in the real home
    $real = [Environment]::GetFolderPath('UserProfile'); $h = [string](Get-ClipDataDir 'Home')
    if (-not $real -or -not $h) { return $false }
    try { return -not ([IO.Path]::GetFullPath($h).TrimEnd('\', '/') -ieq [IO.Path]::GetFullPath($real).TrimEnd('\', '/')) } catch { return $false }
}
# The Highlights folder: the one beside the given recording, or with no recording the one in the recordings folder.
function Get-HighlightsRoot([string]$Recording = '') {
    $dir = if ($Recording) { Split-Path $Recording -Parent } else { Get-RecordingFolder }
    return (Join-Path $dir 'Highlights')
}
function Get-RecordingClipsFolder([string]$Recording) { return (Join-Path (Get-HighlightsRoot $Recording) ([IO.Path]::GetFileNameWithoutExtension($Recording))) }
function Get-PostedFolder { return (Join-Path (Get-HighlightsRoot) 'Posted') }
# Clips saved as ready to post, oldest first. A PC that has not saved one yet has no Posted folder: that is "none", not an error.
function Get-PostedClips {
    $p = Get-PostedFolder
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    return @(Get-ChildItem -LiteralPath $p -File -Filter '*.mp4' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
}
# THE one meaning of "ready to post", for every page and every count: a clip he SAVED with Ready to post (the Library, under Finished, or a run
# set to wait never), waiting in Highlights\Posted until it goes up. A clip that passed Check and has not been saved is "ready to watch", never
# "ready to post". With -Dir, only the saved clips that came from that recording's clips folder (posted-from.json, kept by Post-Rule.ps1).
function Get-ReadyToPostClips([string]$Dir = '') {
    $all = @(Get-PostedClips)
    if (-not $Dir -or -not $all.Count) { return $all }
    $map = $null; try { $mf = Join-Path (Get-PostedFolder) 'posted-from.json'; if (Test-Path -LiteralPath $mf) { $map = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-ClipJson } } catch { Add-SilentError $_ }
    if (-not $map) { return @() }
    $want = [IO.Path]::GetFullPath($Dir).TrimEnd([char]92, [char]47)
    return @($all | Where-Object { $p = $map.PSObject.Properties[$_.Name]; $p -and $p.Value -and [string]$p.Value.dir -and ([IO.Path]::GetFullPath([string]$p.Value.dir).TrimEnd([char]92, [char]47) -ieq $want) })
}
# What a clip is called where its name is shown and it has no headline (W-0591: no filler text; the AI-tells audit, ruling 7): its written headline,
# else the song's name from its record, else its place in the recording ("At 9:47 in the recording"). Never "No headline yet". -WithTime adds the
# place to a song's name ("Let Me Love U Better, at 9:47"), so that clips of one song can be told apart in a list. '' when the record says nothing.
function Get-ClipRecPlace($Entry, [string]$ClipBase = '') {
    if (-not $ClipBase -and $Entry -and $Entry.PSObject.Properties['clip']) { $ClipBase = [string]$Entry.clip }
    $s = -1
    if ($ClipBase -match ' at (\d+)-(\d\d)-(\d\d)$') { $s = [int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3] }
    elseif ($Entry -and $Entry.PSObject.Properties['recStart'] -and "$($Entry.recStart)" -match '^\d+(\.\d+)?$') { $s = [int][Math]::Floor([double]$Entry.recStart) }
    if ($s -lt 0) { return '' }
    if ($s -ge 3600) { return ('{0}:{1:00}:{2:00}' -f [int][Math]::Floor($s / 3600), [int][Math]::Floor(($s % 3600) / 60), ($s % 60)) }
    return ('{0}:{1:00}' -f [int][Math]::Floor($s / 60), ($s % 60))
}
function Get-ClipShownName($Entry, [string]$ClipBase = '', [switch]$WithTime) {
    $t = ''; if ($Entry -and $Entry.PSObject.Properties['title']) { $t = ([string]$Entry.title).Trim() }
    if ($Entry -and $Entry.PSObject.Properties['needsHeadline'] -and $Entry.needsHeadline -eq $true) { $t = '' }
    if ($t -and $t -ne 'not written') { return $t }
    $song = ''
    foreach ($o in @($(if ($Entry -and $Entry.PSObject.Properties['moment'] -and $Entry.moment -and $Entry.moment.PSObject.Properties['song']) { $Entry.moment.song }), $(if ($Entry -and $Entry.PSObject.Properties['song']) { $Entry.song }))) {
        if ($song -or -not $o) { continue }
        if ($o -is [string]) { $song = $o.Trim() } elseif ($o.PSObject.Properties['title']) { $song = ([string]$o.title).Trim() }
    }
    $at = Get-ClipRecPlace $Entry $ClipBase
    if ($song) { if ($WithTime -and $at) { return "$song, at $at" }; return $song }
    if ($at) { return "At $at in the recording" }
    return ''
}
# Control room: a long record note or stage line said short (the AI-tells audit's L1, L5, L6, L10, L11; W-0560, short sentences). The page shows the
# short text and keeps the whole sentence as the tooltip of the same line. $null when the text is not one of them (then it is shown as it is).
function Get-RoomShortLine([string]$Text) {
    if (-not $Text) { return $null }
    if ($Text -match '^No headline on .+?: one is only ever written, never made up\. Type one in Found clips, then make the clip again\.$') { return 'No headline. Type one in Found clips, then make the clip again.' }
    if ($Text -match '^Not written: the tool knows which song this is about and what is said after it, not what the claim is\. (Give it a headline in Review|Write one on the Edit tab of Found clips)\.$') { return 'No headline: the finder knows the song and what is said after it, not the point. Write one on the Edit tab.' }
    if ($Text -match '^(?<pre>.*?)The song part ends and their words follow, (?<at>\d+:\d\d) into the found clip\. It ends on a sentence end \(a full stop heard after .* at (?<t>\d+:\d\d(?::\d\d)?)\)\.$') { return "$($Matches['pre'])Song ends at $($Matches['at']), then their words. Ends on a full stop at $($Matches['t'])." }
    if ($Text -match '^Nobody has listened: the checks measure, they cannot hear a bad join\.') { return 'Measured only: a check cannot hear a bad join.' }
    if ($Text -match '^The run put it in the post queue: runs are set to wait never, and it passed its check\.') { return 'Put in the post queue by the run (it passed its check).' }
    return $null
}
# The found clips of every recording. Finished versions, saved copies and clips set aside by an earlier search are not found clips.
function Get-FoundClipFiles {
    return @(Get-ChildItem (Get-HighlightsRoot) -Recurse -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '[\\/](Formatted|Vertical|CapCut|Posted|AI cuts|Earlier)[\\/]' } | Sort-Object FullName)
}
# M24d: the one order rule for the lists of recordings off Windows (Home-Model.ps1 Get-HomeNewestFirst, Review-Model.ps1 Get-RvRecs, Stages-Model.ps1
# Get-StRecordings; each keeps Windows on its own code, as before): newest first by a time (compared in UTC), the same time by name (ordinal, Z to A).
# $TimeOf and $NameOf are each given one item.
function Get-ClipNewestFirst($Items, [scriptblock]$TimeOf, [scriptblock]$NameOf) {
    $cnfList = New-Object 'System.Collections.Generic.List[object]'
    foreach ($cnfIt in @($Items)) { if ($null -ne $cnfIt) { $cnfList.Add([pscustomobject]@{ T = ([DateTime](& $TimeOf $cnfIt)).ToUniversalTime(); N = [string](& $NameOf $cnfIt); O = $cnfIt }) } }
    $cnfList.Sort([Comparison[object]] { param($x, $y) $c = $y.T.CompareTo($x.T); if ($c -ne 0) { return $c }; return [string]::CompareOrdinal($y.N, $x.N) })
    return @($cnfList | ForEach-Object { $_.O })
}
# M24d: each recording's own time by its name (the base name of a film of the four kinds in the recordings folder: the time the Recordings list shows, in
# UTC; of two films with one base name, the newer). Ordinal names. Only names and times are read.
function Get-ClipRecFileTimes {
    $d = New-Object 'System.Collections.Generic.Dictionary[string,datetime]' ([StringComparer]::Ordinal)
    foreach ($f in @(Get-ChildItem -LiteralPath (Get-RecordingFolder) -File -ErrorAction SilentlyContinue)) {
        if (@('.mp4', '.mov', '.mkv', '.m4v') -notcontains $f.Extension.ToLowerInvariant()) { continue }
        $was = [DateTime]::MinValue; if (-not $d.TryGetValue($f.BaseName, [ref]$was) -or $f.LastWriteTimeUtc -gt $was) { $d[$f.BaseName] = $f.LastWriteTimeUtc }
    }
    return , $d
}

# ---------- finding highlights again never deletes ----------
# Before a recording is searched again, what was found and made for it is moved, whole, into
# Earlier\<date and time> inside that recording's clips folder: the found clips, their notes, and every finished
# version. Finished clips stay in the Library under Finished (their notes travel with them); the old found clips leave the
# Found clips page, where the new search takes their place. Nothing is removed from the disk.
# Returns the folder they went to, or $null when there was nothing to set aside. If a clip is open somewhere,
# nothing is moved and the reason is thrown in plain words.
function Move-ClipsAside([string]$ClipsDir, [string]$RecBase) {
    if (-not (Test-Path -LiteralPath $ClipsDir)) { return $null }
    $items = @(Get-ChildItem -LiteralPath $ClipsDir -File -Filter "$RecBase highlight *.mp4" -ErrorAction SilentlyContinue)
    foreach ($n in 'Formatted', 'Vertical', 'CapCut', 'clips.json', 'highlights.txt', 'moments.json') { $p = Join-Path $ClipsDir $n; if (Test-Path -LiteralPath $p) { $items += Get-Item -LiteralPath $p } }
    if (-not $items) { return $null }
    # A file that is playing cannot be moved. Check all of them first, so the set never ends up half moved.
    foreach ($f in @($items | ForEach-Object { if ($_.PSIsContainer) { Get-ChildItem -LiteralPath $_.FullName -Recurse -File } else { $_ } })) {
        try { $h = [IO.File]::Open($f.FullName, 'Open', 'ReadWrite', 'None'); $h.Dispose() }
        catch { throw "The earlier clip `"$($f.Name)`" is open in another window, so the earlier clips could not be set aside. Close it and find highlights again. Nothing was changed." }
    }
    $stamp = Get-Date -Format 'yyyy-MM-dd HH-mm-ss'; $earlier = Join-Path $ClipsDir 'Earlier'; $aside = Join-Path $earlier $stamp; $k = 1
    while (Test-Path -LiteralPath $aside) { $k++; $aside = Join-Path $earlier "$stamp ($k)" }
    New-Item -ItemType Directory -Force $aside | Out-Null
    foreach ($it in $items) { Move-Item -LiteralPath $it.FullName -Destination (Join-Path $aside $it.Name) -ErrorAction Stop }
    return $aside
}

# ---------- a render is swapped in only when it worked ----------
# A clip is rendered to a side file in the same folder (the name starts with "~render", which no page lists).
# Complete-ClipRender puts it in place of the finished clip only when the render said it worked AND the file is
# there AND it is not empty. Otherwise the side file is removed and the last good clip is left exactly as it was.
function Get-RenderTempPath([string]$Final) { return [IO.Path]::Combine((Split-Path $Final -Parent), ('~render ' + [Guid]::NewGuid().ToString('N') + '.mp4')) }
function Complete-ClipRender([string]$Temp, [string]$Final, [int]$ExitCode = 0) {
    $good = $false
    try { $good = ($ExitCode -eq 0 -and (Test-Path -LiteralPath $Temp) -and (Get-Item -LiteralPath $Temp).Length -gt 0) } catch { Add-SilentError $_ }
    if ($good) { try { Move-Item -LiteralPath $Temp -Destination $Final -Force -ErrorAction Stop; return $true } catch { Add-SilentError $_ } }
    if (Test-Path -LiteralPath $Temp) { Remove-Item -LiteralPath $Temp -Force -ErrorAction SilentlyContinue }
    return $false
}

# ---------- sound levelled to -14 LUFS ----------
# Every finished clip is brought to the loudness the short-video apps play at: -14 LUFS over the whole clip, with
# the loudest instant (the true peak) at or under -1.5 dBTP. ffmpeg's loudnorm does it, in runs over the sound only:
#   1. measure the clip as it is;
#   2. a rehearsal with those numbers, writing nothing, to see what would come out;
#   3. the real run, with one small steady correction from the rehearsal so it lands on the level;
#   4. measure what was made, before it takes the finished clip's place. That measurement is what the log reports.
# When one steady gain for the whole clip reaches the level without the loud parts going over the limit, that is
# all that happens: nothing about the sound changes but its volume. When it would go over, the gain follows the
# sound instead and holds the peaks down, which also evens the clip out a little.
# Only the sound is written again. The picture is copied as it is, so it cannot change, and neither can the
# length or the timing. The levelled clip is made beside the finished one and swapped in only when it worked
# (Complete-ClipRender); if anything goes wrong the clip is left exactly as it was.
# A clip with no sound, a silent one, or one too short to measure is left alone. The answer says so in plain words.
# Every figure that is reported or decided on comes from ffmpeg's ebur128 meter (the broadcast standard one), not from
# loudnorm's own readings: on sound that swings a lot the two were seen to differ by half a unit.
$script:LoudTarget = -14.0      # LUFS, over the whole clip
$script:LoudPeak = -1.5         # dBTP, the most the finished file may reach
$script:LoudPeakWork = -2.0     # what the levelling aims at: saving the sound as AAC lifts the peaks (measured: 0.2 to 1.1 dB)
$script:LoudFloor = -50.0       # under this a clip is as good as silent, and lifting it would only bring up hiss
$script:LoudMeter = 'ebur128=peak=true:framelog=verbose'
# What loudnorm printed at the end of a run, as numbers. $null where it said "-inf" (silence) or printed nothing.
function Read-LoudnessReport([string]$Text) {
    $all = [regex]::Matches([string]$Text, '\{[^{}]*"input_i"[^{}]*\}'); if ($all.Count -eq 0) { return $null }
    $j = $null; try { $j = $all[$all.Count - 1].Value | ConvertFrom-Json } catch { return $null }
    $num = { param($v) $d = 0.0; if ([double]::TryParse([string]$v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -and -not [double]::IsInfinity($d) -and -not [double]::IsNaN($d)) { $d } else { $null } }
    return [pscustomobject]@{ I = (& $num $j.input_i); TP = (& $num $j.input_tp); LRA = (& $num $j.input_lra); Thresh = (& $num $j.input_thresh); Offset = (& $num $j.target_offset); Type = [string]$j.normalization_type }
}
# What the meter printed at the end of a run: I (LUFS over the whole clip), TP (the loudest instant, dBTP) and
# LRA (how far the level ranges, LU). I and TP are $null for silence.
function Read-MeterReport([string]$Text) {
    $at = ([string]$Text).LastIndexOf('Summary:'); if ($at -lt 0) { return $null }
    $t = ([string]$Text).Substring($at)
    $num = { param([string]$pattern) $d = 0.0; $hit = [regex]::Match($t, $pattern); if ($hit.Success -and [double]::TryParse($hit.Groups[1].Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $d } else { $null } }
    $i = & $num '\bI:\s+(-?\d+(?:\.\d+)?) LUFS'; if ($null -ne $i -and $i -le -70.0) { $i = $null }
    return [pscustomobject]@{ I = $i; TP = (& $num '\bPeak:\s+(-?\d+(?:\.\d+)?) dBFS'); LRA = (& $num '\bLRA:\s+(-?\d+(?:\.\d+)?) LU') }
}
# One run over a clip's sound only, through the filters given. Nothing is written. Returns what the meter (Meter)
# and loudnorm (Norm) printed, or $null when the sound could not be read.
function Invoke-LoudnessPass([string]$File, [string]$Filters) {
    $ff = Get-ClipFfmpeg; if (-not $ff) { return $null }
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-nostats', '-i', $File, '-map', '0:a:0', '-vn', '-af', $Filters, '-f', 'null', '-') 'Idle'
    if ($r.ExitCode -ne 0) { return $null }
    return [pscustomobject]@{ Meter = (Read-MeterReport $r.Error); Norm = (Read-LoudnessReport $r.Error) }
}
# How loud a clip is: I, TP and LRA as above. $null when it has no sound or could not be read.
function Get-ClipLoudness([string]$File) { $p = Invoke-LoudnessPass $File $script:LoudMeter; if ($p) { return $p.Meter }; return $null }
# The fade put on the first instants of a levelled sound, as an ffmpeg filter (why: see step 3 in Set-ClipLoudness).
$script:LoudStartFade = 0.03      # seconds: one and a half AAC frames; 0.02 was the shortest that worked, 0.01 did not
function Get-LoudStartFade { return ('afade=t=in:st=0:d=' + $script:LoudStartFade.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)) }
# What the leveller does after measuring a go: $i and $tp are what the meter read on the clip just written, $lift and
# $cap what it was written with, $hold whether a limiter was in use, $lastTP and $lastDrop the loudest instant of the go
# before and how far the limit was lowered for this one (0 when it was not). Returns Do: 'stop' (it is good, or nothing
# more can be done), 'again' (with Lift, Cap, Hold, and Drop: how far the limit went down) or 'stuck' (the loudest
# instant fell by less than half of what the limit was lowered by, so it does not follow the sound's level and is not
# chased). It never asks for the whole sound to be turned down for the sake of one instant. Nudge: with no limiter in
# use, how far the one steady change is to be moved when saving the sound left it more than 0.3 off the level (seen on
# a made-up clip: the rehearsal read -13.9, the saved clip -15.0), never so far up that the loudest instant passes the limit.
function Get-LoudNextGo([double]$i, [double]$tp, [double]$lift, [double]$cap, [bool]$hold, $lastTP = $null, [double]$lastDrop = 0.0) {
    $o = [pscustomobject]@{ Do = 'stop'; Lift = $lift; Cap = $cap; Hold = $hold; Drop = 0.0; Nudge = 0.0 }
    if ($tp -gt $script:LoudPeak) {
        if ($lastDrop -gt 0.0 -and $null -ne $lastTP -and ([double]$lastTP - $tp) -lt 0.5 * $lastDrop) { $o.Do = 'stuck'; return $o }
        $o.Drop = ($tp - $script:LoudPeak) + 0.2; $o.Cap = $cap - $o.Drop; $o.Hold = $true; $o.Do = 'again'; return $o
    }
    if ($hold -and ($script:LoudTarget - $i) -gt 0.3 -and $lift -lt 6.0) { $o.Lift = [Math]::Min(6.0, $lift + ($script:LoudTarget - $i)); $o.Do = 'again'; return $o }
    if (-not $hold -and [Math]::Abs($script:LoudTarget - $i) -gt 0.3) { $n = [Math]::Min($script:LoudTarget - $i, $script:LoudPeakWork - $tp); if ([Math]::Abs($n) -ge 0.2) { $o.Nudge = $n; $o.Do = 'again'; return $o } }
    return $o
}
# Levels one finished clip in place. Returns Changed (was the sound written again), Said (what happened, in plain
# words, for the log), Before and After (what the meter read) and Mode: 'steady', 'follows' or 'left'.
function Set-ClipLoudness([string]$File) {
    $res = [pscustomobject]@{ Changed = $false; Said = ''; Before = $null; After = $null; Mode = 'left' }
    $inv = [Globalization.CultureInfo]::InvariantCulture; $n1 = { param([double]$x) $x.ToString('0.0', $inv) }; $n2 = { param([double]$x) $x.ToString('0.00', $inv) }
    try {
        if (-not (Test-Path -LiteralPath $File) -or (Get-Item -LiteralPath $File).Length -le 0) { $res.Said = 'there was no clip to level'; return $res }
        $ff = Get-ClipFfmpeg; if (-not $ff) { $res.Said = 'the sound was not levelled: ffmpeg was not found'; return $res }
        $long = "$(& (Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe')) -v error -select_streams a:0 -show_entries stream=duration -of csv=p=0 $File | Select-Object -First 1)".Trim()
        if (-not $long) { $res.Said = 'the clip has no sound, so there was nothing to level'; return $res }
        # When its gain follows the sound, loudnorm pads the end of the sound out to a whole tenth of a second (seen: 20.003 s became 20.1 s).
        # The sound is cut back to the length it had, so the clip stays exactly as long as it was.
        $keep = ''; $secs = 0.0; if ([double]::TryParse($long, [Globalization.NumberStyles]::Float, $inv, [ref]$secs) -and $secs -gt 0) { $keep = ",atrim=duration=$($secs.ToString('0.######', $inv))" }
        # 1. the clip as it is: the meter's reading (what is decided on and reported) and loudnorm's own (what loudnorm needs handed back)
        $p = Invoke-LoudnessPass $File "$($script:LoudMeter),loudnorm=I=$(& $n1 $script:LoudTarget):TP=$(& $n1 $script:LoudPeakWork):print_format=json"
        $was = $null; $m = $null; if ($p) { $was = $p.Meter; $m = $p.Norm }; $res.Before = $was
        if (-not $was -or -not $m -or $null -eq $was.I -or $null -eq $was.TP -or $null -eq $m.I -or $null -eq $m.TP -or $null -eq $m.Thresh) { $res.Said = 'the clip is silent or too short to measure, so its sound level was left alone'; return $res }
        if ($was.I -lt $script:LoudFloor) { $res.Said = "the clip is almost silent ($(& $n1 $was.I) LUFS), so its sound level was left alone"; return $res }
        if ([Math]::Abs($script:LoudTarget - $was.I) -le 0.5 -and $was.TP -le $script:LoudPeak) { $res.Said = "the sound was already at the level ($(& $n1 $was.I) LUFS, loudest instant $(& $n1 $was.TP) dBTP), so it was left as it was"; return $res }
        # The range aimed for is never tighter than the clip's own, so a steady gain is used whenever the peaks allow it.
        # (loudnorm reads a measured range of exactly 0 as "not given" and then will not use a steady gain, so 0 is passed as 0.1.)
        $range = [Math]::Min(50, [Math]::Max(11, [Math]::Ceiling([double]$m.LRA) + 1))
        $norm = "loudnorm=I=$(& $n1 $script:LoudTarget):TP=$(& $n1 $script:LoudPeakWork):LRA=$($range):measured_I=$(& $n2 $m.I):measured_TP=$(& $n2 $m.TP):measured_LRA=$(& $n2 ([Math]::Max(0.1, [double]$m.LRA))):measured_thresh=$(& $n2 $m.Thresh):offset=$(& $n2 $(if ($null -ne $m.Offset) { $m.Offset } else { 0.0 })):linear=true:print_format=json"
        # When its gain follows the sound, loudnorm can also DROP the last part of a tenth of a second (seen: a clip of 59.07 s came
        # out with 59.00 s of sound, so the picture ran on two frames with none). A quarter second of silence is put after the sound
        # first; the cut back to the length it had (above) then takes it off again, and nothing of the real sound is lost.
        $norm = "apad=pad_dur=0.25,$norm"
        # 2. the rehearsal
        $p = Invoke-LoudnessPass $File "$norm,aresample=48000$keep,$($script:LoudMeter)"
        $o = $null; $kind = ''; if ($p) { $o = $p.Meter; if ($p.Norm) { $kind = $p.Norm.Type } }
        if (-not $o -or $null -eq $o.I -or $null -eq $o.TP) { $res.Said = 'the sound could not be levelled (the rehearsal gave no reading), so the clip was left at its own level'; return $res }
        # The correction: up or down to the level, but never so far up that the loudest instant goes over the limit.
        $short = $script:LoudTarget - $o.I
        $fix = [Math]::Min($short, $script:LoudPeakWork - $o.TP); if ([Math]::Abs($fix) -lt 0.05) { $fix = 0.0 }
        # When the gain follows the sound, loudnorm's own limiter leaves the peaks AT the limit, so the correction above has no
        # room and was always nothing: whatever loudnorm fell short by stayed (seen on clips that go from a song to talk: -14.7,
        # -15.0, -15.6 LUFS). The rest of the way is now made up with a plain lift and a limiter that holds the loudest instants
        # at the limit. Only the very tops of the loudest instants are touched; the rest of the sound is only made louder.
        $lift = 0.0; if (($short - $fix) -gt 0.2) { $lift = [Math]::Min(4.0, $short - $fix) }
        $cap = $script:LoudPeakWork; $hold = ($lift -gt 0.0); $held = $false; $stuck = $false
        # 3. the real run, to a side file
        # The sound is faded in over its first 0.03 s (Get-LoudStartFade). A sound that starts at full level makes the AAC
        # encoder overshoot inside its first frame: measured on a Hook cut that opens in the middle of a song, saving it put
        # one instant in the first 13 thousandths of a second 1.5 to 3 dB over everything else, at -0.2 dBTP, and that
        # instant did NOT come down when the whole sound was turned down (-0.2, -1.6, -1.7 dBTP at 0.3, 0.8 and 1.3 dB
        # lower). With the fade it is not made at all (-2.4 dBTP, the sound's own peak).
        $side = Get-RenderTempPath $File
        $write = { param([double]$by, [double]$more, [double]$top, [bool]$limit)
            $af = $norm + $(if ($by -ne 0.0) { ",volume=$(& $n2 $by)dB" } else { '' })
            if ($more -gt 0.0) { $af += ",volume=$(& $n2 $more)dB" }
            if ($limit) { $af += ",alimiter=limit=$(([Math]::Pow(10.0, $top / 20.0)).ToString('0.####', $inv)):attack=5:release=50:level=false:latency=true" }
            Invoke-ClipFfmpeg $ff @('-hide_banner', '-nostats', '-loglevel', 'error', '-y', '-i', $File, '-map', '0:v:0?', '-c:v', 'copy', '-map', '0:a:0', '-af', ($af + ',' + (Get-LoudStartFade) + ',aresample=48000' + $keep), '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', $side) 'Idle' }
        $r = & $write $fix $lift $cap $hold
        # 4. the levelled clip is measured before it takes the finished clip's place. If saving it lifted the loudest instant
        # over the limit (how much it lifts differs from sound to sound), it is made again with a limiter holding the
        # loudest instants that much lower; if the limiter took it under the level, with that much more lift: four more
        # goes at most. The WHOLE sound is never turned down for the sake of one instant: that was the fault that left a
        # Hook cut at -15.6 LUFS (four goes, 2.3 dB in all, against an instant that turning down did not lower).
        # An instant that does not come down when it is held lower is not the sound's own level, so it is not chased:
        # the go that landed on the level is made again and the answer says so (Get-LoudNextGo decides each go).
        $now = $null; if ($r.ExitCode -eq 0) { $now = Get-ClipLoudness $side }
        $first = @{ fix = $fix; lift = $lift; cap = $cap; hold = $hold }; $lastTP = $null; $lastDrop = 0.0
        for ($go = 0; $go -lt 4 -and $now -and $null -ne $now.TP -and $null -ne $now.I; $go++) {
            $next = Get-LoudNextGo $now.I $now.TP $lift $cap $hold $lastTP $lastDrop
            if ($next.Do -eq 'stop') { break }
            if ($next.Do -eq 'stuck') { $stuck = $true; $fix = $first.fix; $lift = $first.lift; $cap = $first.cap; $hold = $first.hold }
            else { if ($next.Hold -and -not $hold) { $held = $true }; $lastTP = $now.TP; $lastDrop = $next.Drop; $lift = $next.Lift; $cap = $next.Cap; $hold = $next.Hold; $fix = $fix + $next.Nudge }
            $r = & $write $fix $lift $cap $hold; $now = $null; if ($r.ExitCode -eq 0) { $now = Get-ClipLoudness $side }
            if ($stuck) { break }
        }
        if ($r.ExitCode -eq 0 -and (-not $now -or $null -eq $now.I -or $null -eq $now.TP)) { Remove-Item -LiteralPath $side -Force -ErrorAction SilentlyContinue; $res.Said = 'the sound could not be levelled (the levelled clip could not be measured), so the clip was left at its own level'; return $res }
        $why = if ($r.ExitCode -ne 0) { (([string]$r.Error).Trim() -split '\r?\n')[-1] } else { 'the levelled clip could not take its place; the clip may be open in another window' }
        if (-not (Complete-ClipRender $side $File $r.ExitCode)) { $res.Said = "the sound could not be levelled ($why), so the clip was left at its own level"; return $res }
        $res.Changed = $true; $res.After = $now; $res.Mode = $(if ($kind -eq 'linear') { 'steady' } else { 'follows' })
        $how = if ($res.Mode -eq 'steady') { "one steady change of $(if ($now.I -ge $was.I) { '+' })$(& $n1 ($now.I - $was.I)) dB for the whole clip" } else { 'a steady change would have pushed the loud parts over the limit, so the volume follows the sound and the peaks are held down' }
        if ($lift -gt 0.0) { $how += ". That alone fell $(& $n1 ($short - $fix)) short of the level, so the sound was lifted $(& $n1 $lift) dB more with a limiter holding the loudest instants at the limit" }
        elseif ($held -and $hold) { $how += ". Saving the sound lifted its loudest instants over the limit, so a limiter holds them under it; the rest of the sound is as it was" }
        $res.Said = "sound levelled: measured $(& $n1 $now.I) LUFS (it was $(& $n1 $was.I)), loudest instant $(& $n1 $now.TP) dBTP (it was $(& $n1 $was.TP)): $how"
        if ([Math]::Abs($now.I - $script:LoudTarget) -gt 1.0) { $res.Said += ". That is not within 1 of $(& $n1 $script:LoudTarget): any louder and the loud parts would have gone over the limit" }
        if ($stuck) { $res.Said += ". The loudest instant did not come down when it was held lower, so it is not the sound's own level and the whole sound was NOT turned down for it" }
        if ($now.TP -gt $script:LoudPeak) { $res.Said += ". The loudest instant is still over the limit of $(& $n1 $script:LoudPeak) dBTP$(if (-not $stuck) { ' after four goes' })" }
    } catch { Add-SilentError $_; $res.Said = "the sound could not be levelled ($($_.Exception.Message)), so the clip was left at its own level" }
    return $res
}

# Round 3 (08 ended at -0.4 dBTP: -1.6 on the levelled file, before the swear mute). Measured cause: the mute is the last step and writes the sound
# again as AAC, and saving a sound as AAC lifts its loudest instants (the same 0.2 to 1.1 dB, up to 1.2 here, that the levelling's own goes meet:
# $script:LoudPeakWork is 0.5 under the limit for that reason); the mute (and any step after the final levelling) did not measure again. This puts the
# peak back: the file is measured, and when its loudest instant is over $script:LoudPeak a limiter is put on the sound, its ceiling taken down by
# what was over plus 0.3 dB, up to four goes, each measured. Only the loudest instants are held; the rest of the sound is not touched, so -14 LUFS
# stays (a limiter holding a few instants moves it by hundredths). Returns Changed, Said, After.
function Set-ClipPeakGuard([string]$File) {
    $res = [pscustomobject]@{ Changed = $false; Said = ''; After = $null }
    $inv = [Globalization.CultureInfo]::InvariantCulture; $n1 = { param([double]$x) $x.ToString('0.0', $inv) }
    try {
        $ff = Get-ClipFfmpeg; if (-not $ff -or -not (Test-Path -LiteralPath $File)) { $res.Said = 'the peak was not looked at: there was no clip or no ffmpeg'; return $res }
        $m = Get-ClipLoudness $File; if (-not $m -or $null -eq $m.TP) { $res.Said = 'the peak could not be measured, so it was left as it was'; return $res }
        $res.After = $m
        if ([double]$m.TP -le $script:LoudPeak) { $res.Said = "the loudest instant is $(& $n1 $m.TP) dBTP, at or under $(& $n1 $script:LoudPeak): nothing to hold"; return $res }
        $first = [double]$m.TP; $ceil = $script:LoudPeakWork
        for ($go = 0; $go -lt 4 -and [double]$m.TP -gt $script:LoudPeak; $go++) {
            $ceil = $ceil - (([double]$m.TP - $script:LoudPeak) + 0.3)
            $side = Get-RenderTempPath $File
            $af = "alimiter=limit=$(([Math]::Pow(10.0, $ceil / 20.0)).ToString('0.####', $inv)):attack=5:release=50:level=false:latency=true,aresample=48000"
            $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-nostats', '-loglevel', 'error', '-y', '-i', $File, '-map', '0:v:0?', '-c:v', 'copy', '-map', '0:a:0', '-af', $af, '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', $side)
            if ($r.ExitCode -ne 0 -or -not (Complete-ClipRender $side $File $r.ExitCode)) { $res.Said = "the loudest instant is $(& $n1 $first) dBTP, over $(& $n1 $script:LoudPeak), and it could not be held ($(([string]$r.Error).Trim()))"; return $res }
            $res.Changed = $true; $m = Get-ClipLoudness $File; if (-not $m) { $res.Said = 'the peak could not be measured again'; return $res }
        }
        $res.After = $m
        $res.Said = "the loudest instant was $(& $n1 $first) dBTP after the last step, over $(& $n1 $script:LoudPeak): a limiter now holds it, measured $(& $n1 $m.TP) dBTP and $(& $n1 $m.I) LUFS"
        if ([double]$m.TP -gt $script:LoudPeak) { $res.Said += ". STILL over the limit after four goes" }
    } catch { Add-SilentError $_; $res.Said = "the peak could not be held ($($_.Exception.Message))" }
    return $res
}

# ---------- the mix of a Reactions clip: the song stays loud and his voice comes up to meet it (round 3) ----------
# His words (11-25): W-0474 "song stays loud unless its peaking ... the listener [should] have a full listening experience of the
# music": the song keeps its level, his voice comes up to meet it, and the song is never ducked under him. W-0482: music under talk is an
# OPTION per clip (off unless turned on: W-0535), the reacted song with a heavy high pass, or a bed from his library.
# What is done, with the numbers:
#   - WHERE: his talk over the song (Get-TalkSpansBySong): the stretches of his own caption words that fall while the song plays, joined
#     when under 0.5 s apart, each 0.12 s wider each side, none under 0.4 s. Words are the creator's own only (Get-CreatorWords).
#   - 'track' (the recording kept the microphone on its own sound track, which the found clip keeps as its second sound): the microphone
#     is added to the mix in those stretches at 0.585 of its level, which is +4.0 dB on his voice and nothing on the song. It comes in
#     and goes out over 0.06 s. This takes the microphone track to be at the level his voice has in the mix: that is NOT measured.
#   - 'presence' (one mixed sound track: his voice and the song cannot be parted, so the voice cannot be lifted alone): the stretches get a
#     wide +3.0 dB lift at 2500 Hz (where speech is understood). The song's own middle lifts with it: say so, never call it a separation.
#   - a limiter at -1.0 dBFS holds the peaks of what was lifted; the -14 LUFS and -1.5 dBTP of Set-ClipLoudness are made after, unchanged.
$script:VoiceLiftDb = 4.0          # dB his voice is brought up over the song when the microphone has its own track
$script:VoiceLiftMax = 8.0
$script:PresenceLiftDb = 3.0       # dB, on a mixed track
$script:PresenceHz = 2500
$script:MixRamp = 0.06             # seconds a lift takes to come in and to go out
$script:MixGuardLimit = 0.891      # -1.0 dBFS: the peak guard on what was lifted
$script:SpanPad = 0.12; $script:SpanJoin = 0.5; $script:SpanMin = 0.4
$script:BedHighpassHz = 1200       # the reacted song as a bed: two high passes in a row (a heavy one) at this frequency
$script:BedDb = -14.0              # the song bed under talk, against the clip's own sound
$script:LibraryBedDb = -20.0       # a bed from his own folder of sounds
$script:BedMaxSeconds = 20.0
# Joins and tidies stretches: [a, b] pairs, any order. Each is widened by $pad, those closer than $join are one, those under $min go.
function Join-MixSpans($spans, [double]$pad = -1.0, [double]$join = -1.0, [double]$min = -1.0) {
    if ($pad -lt 0) { $pad = $script:SpanPad }; if ($join -lt 0) { $join = $script:SpanJoin }; if ($min -lt 0) { $min = $script:SpanMin }
    $in = @(@($spans | Where-Object { $_ }) | ForEach-Object { , @([Math]::Max(0.0, [double]$_[0] - $pad), ([double]$_[1] + $pad)) } | Sort-Object { $_[0] }); $out = @()
    foreach ($s in $in) { if ($out.Count -and $s[0] - $out[-1][1] -lt $join) { if ($s[1] -gt $out[-1][1]) { $out[-1][1] = $s[1] } } else { $out += , @($s[0], $s[1]) } }
    return @($out | Where-Object { ($_[1] - $_[0]) -ge $min })
}
# The stretches of his own words (caption cues of the clip, in found-clip seconds; each has Start, End and, when it has them, Words with S and E)
# that fall while the song plays ('over') or while it does not ('only'). $songSpans: Get-SongSpansInClip's A, B, Playing.
function Get-TalkSpansBySong($cues, $songSpans, [string]$kind) {
    $words = @(); foreach ($c in @($cues | Where-Object { $_ })) {
        $ws = @(); if ($c.PSObject.Properties['Words'] -and $c.Words) { $ws = @($c.Words | ForEach-Object { $_ } | Where-Object { $_ }) }
        if ($ws.Count) { foreach ($w in $ws) { $words += , @([double]$w.S, [double]$w.E) } } else { $words += , @([double]$c.Start, [double]$c.End) }
    }
    $play = @($songSpans | Where-Object { $_ -and $_.Playing } | ForEach-Object { , @([double]$_.A, [double]$_.B) }); $pieces = @()
    foreach ($w in $words) {
        if ($kind -eq 'over') { foreach ($p in $play) { $a = [Math]::Max($w[0], $p[0]); $b = [Math]::Min($w[1], $p[1]); if ($b -gt $a) { $pieces += , @($a, $b) } } }
        else {
            $left = @(, @($w[0], $w[1]))
            foreach ($p in $play) { $next = @(); foreach ($l in $left) { if ($p[1] -le $l[0] -or $p[0] -ge $l[1]) { $next += , $l; continue }; if ($p[0] -gt $l[0]) { $next += , @($l[0], $p[0]) }; if ($p[1] -lt $l[1]) { $next += , @($p[1], $l[1]) } }; $left = $next }
            foreach ($l in $left) { if ($l[1] -gt $l[0]) { $pieces += , @($l[0], $l[1]) } }
        }
    }
    return @(Join-MixSpans $pieces)
}
# A gain envelope as an ffmpeg expression: 0 outside the stretches, 1 inside, ramping over $ramp seconds at each end. The stretches are moved earlier by $shift.
function Get-MixEnvelope($spans, [double]$shift = 0.0, [double]$ramp = -1.0) {
    if ($ramp -le 0) { $ramp = $script:MixRamp }; $inv = [Globalization.CultureInfo]::InvariantCulture; $t = @()
    foreach ($s in @($spans | Where-Object { $_ })) { $a = [Math]::Max(0.0, [double]$s[0] - $shift); $b = [double]$s[1] - $shift; if ($b - $a -lt 0.05) { continue }; $t += "max(0,min((t-$($a.ToString('0.###', $inv)))/$($ramp.ToString('0.###', $inv)),($($b.ToString('0.###', $inv))-t)/$($ramp.ToString('0.###', $inv))))" }
    if (-not $t) { return '0' }; return "min(1,$($t -join '+'))"
}
# The audio part of a Reactions clip's graph. $In: the clip's mixed sound (a stream such as 0:a:0, or a label); $MicIn: the microphone's own
# track (0:a:1) or ''; $Trim: what is done to each input first (atrim and asetpts, no trailing comma); $Shift: how much earlier the
# stretches fall on the graph's clock than in the found clip (the start of the part shown, when $Trim cuts it out; else 0).
# $OverSpans / $OnlySpans: his talk over the song / his talk with no song (found-clip seconds). $Bed: '' (the default: OFF), 'song' (with
# $BedRange: the stretch of the found clip where the song plays) or 'library' (with $BedFile, a path relative to the tools folder, which is
# the working directory of the render). Returns Graph ('' when nothing is to be changed), Mode ('none', 'track' or 'presence'), LiftDb, Bed, Said.
function Get-ClipMixGraph([string]$In = '0:a:0', [string]$MicIn = '', [string]$Trim = '', [string]$Out = 'a', $OverSpans = @(), $OnlySpans = @(), [double]$Shift = 0.0, [double]$LiftDb = -1.0, [string]$Bed = '', $BedRange = $null, [string]$BedFile = '') {
    $inv = [Globalization.CultureInfo]::InvariantCulture; $n = { param([double]$x) $x.ToString('0.###', $inv) }
    $over = @($OverSpans | Where-Object { $_ }); $only = @($OnlySpans | Where-Object { $_ })
    $res = [pscustomobject]@{ Graph = ''; Mode = 'none'; LiftDb = 0.0; Bed = 'off'; Said = ''; Over = $over; Only = $only }
    $said = @()
    if ($LiftDb -lt 0) { $LiftDb = $script:VoiceLiftDb }; $LiftDb = [Math]::Min($script:VoiceLiftMax, $LiftDb)
    $useBed = $false
    if ($Bed -eq 'song') { if ($BedRange -and ([double]$BedRange[1] - [double]$BedRange[0]) -ge 1.0 -and $only.Count) { $useBed = $true } else { $said += 'the song bed under talk was asked for, but ' + $(if (-not $only.Count) { 'there is no stretch of his talk with no song to put it under' } else { 'no stretch of the song of a second or more was found in the clip to take it from' }) + ', so there is none' } }
    elseif ($Bed -eq 'library') { if ($BedFile -and $only.Count) { $useBed = $true } else { $said += 'the bed from his sounds was asked for, but ' + $(if (-not $only.Count) { 'there is no stretch of his talk with no song to put it under' } else { 'no sound was named' }) + ', so there is none' } }
    elseif ($Bed) { $said += "the bed under talk named '$Bed' is not one the app knows ('song' or 'library'), so there is none" }
    $lift = ($over.Count -gt 0)
    if (-not $lift -and -not $useBed) { $res.Said = $(if ($said) { $said -join '. ' } else { 'no talk over the song was found, so the sound is as it was (the song is never turned down under him)' }); return $res }
    $pre = ''; if ($Trim) { $pre = "$Trim," }; $fmt = 'aresample=48000,aformat=channel_layouts=stereo'
    $g = ''; $src = "[$In]"
    if ($useBed -and $Bed -eq 'song') { $g += "[$In]asplit=2[mi][bi];"; $src = '[mi]' }
    $g += "$src$pre$fmt[mx];"; $cur = 'mx'
    if ($lift) {
        $tot = 0.0; foreach ($s in $over) { $tot += [double]$s[1] - [double]$s[0] }
        if ($MicIn) {
            $gainLin = [Math]::Pow(10.0, $LiftDb / 20.0) - 1.0
            $g += "[$MicIn]$pre$fmt,volume='$(& $n $gainLin)*$(Get-MixEnvelope $over $Shift)':eval=frame[mv];[mx][mv]amix=inputs=2:duration=first:normalize=0[m1];"
            $res.Mode = 'track'; $res.LiftDb = [Math]::Round($LiftDb, 1)
            $said += "his voice is lifted $(& $n $LiftDb) dB over $($over.Count) stretch(es) of talk over the song ($(& $n ([Math]::Round($tot, 1))) s in all): the microphone's own sound track is added at $(& $n ([Math]::Round($gainLin, 3))) of its level for those stretches (in and out over $(& $n $script:MixRamp) s), and the song is not touched. That takes the microphone track to be as loud as his voice is in the mix, which was not measured"
        } else {
            $en = (@($over | ForEach-Object { "between(t,$(& $n ([Math]::Max(0.0, [double]$_[0] - $Shift))),$(& $n ([double]$_[1] - $Shift)))" }) -join '+')
            $g += "[mx]equalizer=f=$($script:PresenceHz):t=q:w=0.7:g=$(& $n $script:PresenceLiftDb):enable='$en'[m1];"
            $res.Mode = 'presence'; $res.LiftDb = [Math]::Round($script:PresenceLiftDb, 1)
            $said += "this recording has ONE mixed sound track, so his voice cannot be lifted alone: over $($over.Count) stretch(es) of talk over the song ($(& $n ([Math]::Round($tot, 1))) s in all) a wide $(& $n $script:PresenceLiftDb) dB lift at $($script:PresenceHz) Hz, where speech is understood, is put on the mix. The song's own middle range comes up with it, and the song is not turned down"
        }
        $cur = 'm1'
    }
    if ($useBed) {
        $env = Get-MixEnvelope $only $Shift
        if ($Bed -eq 'song') {
            $a = [double]$BedRange[0]; $b = [Math]::Min([double]$BedRange[1], $a + $script:BedMaxSeconds); $size = [int][Math]::Round(($b - $a) * 48000)
            $lin = [Math]::Pow(10.0, $script:BedDb / 20.0)
            $g += "[bi]atrim=start=$(& $n $a):end=$(& $n $b),asetpts=PTS-STARTPTS,$fmt,highpass=f=$($script:BedHighpassHz),highpass=f=$($script:BedHighpassHz),aloop=loop=-1:size=$($size):start=0,volume='$(& $n ([Math]::Round($lin, 4)))*$env':eval=frame[bd];"
            $said += "the reacted song is under his talk with no song ($($only.Count) stretch(es)): the stretch of it from $(& $n $a) s to $(& $n $b) s of the found clip, two high passes at $($script:BedHighpassHz) Hz, $(& $n $script:BedDb) dB, looped, in and out over $(& $n $script:MixRamp) s"
        } else {
            $lin = [Math]::Pow(10.0, $script:LibraryBedDb / 20.0)
            $g += "amovie=$($BedFile):loop=0,$fmt,volume='$(& $n ([Math]::Round($lin, 4)))*$env':eval=frame[bd];"
            $said += "a bed from his sounds ($BedFile) is under his talk with no song ($($only.Count) stretch(es)), $(& $n $script:LibraryBedDb) dB, in and out over $(& $n $script:MixRamp) s"
        }
        $g += "[$cur][bd]amix=inputs=2:duration=first:normalize=0[m2];"; $cur = 'm2'; $res.Bed = $Bed
    }
    $g += "[$cur]alimiter=limit=$($script:MixGuardLimit.ToString('0.###', $inv)):attack=5:release=50:level=false:latency=true[$Out]"
    $res.Graph = $g; $res.Said = ($said -join '. ') + ". A limiter at -1.0 dBFS holds the peaks of what was lifted; the levelling to -14 LUFS and -1.5 dBTP comes after, as before"
    return $res
}

# ---------- a clip made by one of the other makers is finished the same way ----------
# The clip maker (Convert-Clip.ps1) levels every clip and checks it before it is shown as made. The other makers
# (the vertical versions, the AI's free hand) hand their render to this, so their clips get the same:
#   1. the render ($Temp, a side file) is levelled to -14 LUFS (Set-ClipLoudness);
#   2. it takes the finished clip's place only when it is good (Complete-ClipRender);
#   3. what was put on the picture ($Drawn) and what part of the found clip it shows ($Map) are noted with the clip;
#   4. the finished check is run on it (Test-FinishedClip in Check-Clip.ps1, which the caller has loaded). When the
#      check cannot be run, the clip is marked "needs a look": it is never passed as clean.
# Returns Ok (the clip is in place), Level (what the leveller said), Check (the check's result, or $null) and
# NeedsLook. Notes are only written for a clip that has an entry in $MetaFile, or when -AddEntry is given.
function Complete-MadeClip([string]$Temp, [string]$Final, [string]$MetaFile, [string]$ClipBase, [string]$Layout, $Drawn = $null, $Map = $null, [switch]$AddEntry) {
    $o = [pscustomobject]@{ Ok = $false; Level = ''; Check = $null; NeedsLook = $true }
    if (-not (Test-Path -LiteralPath $Temp) -or (Get-Item -LiteralPath $Temp).Length -le 0) { if (Test-Path -LiteralPath $Temp) { Remove-Item -LiteralPath $Temp -Force -ErrorAction SilentlyContinue }; return $o }
    $o.Level = [string](Set-ClipLoudness $Temp).Said
    if (-not (Complete-ClipRender $Temp $Final 0)) { return $o }
    $o.Ok = $true
    try {
        $notes = @{}; if ($null -ne $Drawn) { $notes["drawn_$Layout"] = $Drawn }; if ($null -ne $Map) { $notes["map_$Layout"] = $Map }
        if ($notes.Count -and $MetaFile) { Update-ClipMeta $MetaFile $ClipBase $notes -OnlyIfExists:(-not $AddEntry) }
        if (-not (Get-Command Test-FinishedClip -ErrorAction SilentlyContinue)) { throw 'the check is not loaded' }
        $o.Check = Test-FinishedClip $Final
        if (-not $o.Check) { throw 'the check does not know this kind of clip' }
        $o.NeedsLook = ([string]$o.Check.result -ne 'passed')
    } catch {
        $why = $_.Exception.Message
        if ($MetaFile) { try { Update-ClipMeta $MetaFile $ClipBase @{ "check_$Layout" = ([pscustomobject]@{ result = 'needs a look'; said = "The check could not be run ($why)."; reasons = @('the check itself failed to run'); checks = @(); listened = $false }) } -OnlyIfExists:(-not $AddEntry) } catch { Add-SilentError $_ } }
    }
    return $o
}

# ---------- what the check said about a finished clip ----------
# Every finished clip is checked before it is shown as made (Check-Clip.ps1), and the result is kept with it in
# clips.json as "check_<layout>". This is what the Library shows for one finished clip. $meta: the clip's entry in clips.json.
# Mark: '' when it passed (or was made before there was a check), else 'Needs a look'. Tip and Said: the reasons.
function Get-ClipCheckMark($meta, [string]$layout) {
    $o = [pscustomobject]@{ Mark = ''; Tip = ''; Said = '' }
    if (-not $meta -or -not $meta.PSObject.Properties["check_$layout"] -or -not $meta."check_$layout") { return $o }
    $c = $meta."check_$layout"
    if ([string]$c.result -eq 'passed') { $o.Tip = 'Passed every check.'; $o.Said = "Check: passed all $(@($c.checks).Count) checks on the finished file."; return $o }
    $why = @($c.reasons | ForEach-Object { [string]$_ } | Where-Object { $_ })
    $o.Mark = 'Needs a look'; $o.Tip = ('Needs a look. ' + ((@($why | Select-Object -First 3)) -join ' | ')).TrimEnd()
    $o.Said = "Check: NEEDS A LOOK before posting.`n" + ((@($why | ForEach-Object { "- $_" })) -join "`n")
    return $o
}

# ---------- which made clips you have watched ----------
# A made clip counts as watched once you press Play on it in Clip Studio. Making it again makes it new again.
$script:SeenFile = Join-Path $PSScriptRoot 'seen-clips.json'; if ($env:CLIP_SEEN_FILE) { $script:SeenFile = [string]$env:CLIP_SEEN_FILE }      # the server's -SeenFile, for a child script too
function Get-MadeClipFiles {
    return @(Get-ChildItem (Get-HighlightsRoot) -Recurse -File -Filter '*.mp4' -ErrorAction SilentlyContinue |
        Where-Object { $_.DirectoryName -match '[\\/]Formatted$' -and $_.BaseName -match ' (hook|gameplay|story|fill|fit|mix|alt|captioned) \d+x\d+( v\d+)?$' })
}
function Get-SeenMap {
    $map = @{}
    if (Test-Path $script:SeenFile) { try { $j = Get-Content $script:SeenFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson; foreach ($p in $j.PSObject.Properties) { $map[$p.Name] = [string]$p.Value } } catch { } }
    else {
        # first time: everything made before this feature existed counts as already watched, so only new clips light up
        foreach ($f in (Get-MadeClipFiles)) { $map[$f.FullName.ToLower()] = [string]$f.LastWriteTimeUtc.Ticks }
        Save-SeenMap $map
    }
    return $map
}
function Save-SeenMap($map) { try { [IO.File]::WriteAllText($script:SeenFile, ($map | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))) } catch { } }
function Test-ClipSeen($file, $map = $null) { if (-not $map) { $map = Get-SeenMap }; return ([string]$map[$file.FullName.ToLower()] -eq [string]$file.LastWriteTimeUtc.Ticks) }
function Set-ClipSeen($file) { $map = Get-SeenMap; $k = $file.FullName.ToLower(); $v = [string]$file.LastWriteTimeUtc.Ticks; if ([string]$map[$k] -ne $v) { $map[$k] = $v; Save-SeenMap $map } }
function Get-UnseenMadeCount { $map = Get-SeenMap; return @(Get-MadeClipFiles | Where-Object { -not (Test-ClipSeen $_ $map) }).Count }

# ---------- keep the streamer in the middle of the camera picture ----------
# The camera is cut from the stream picture with a box saved in Settings. Where the streamer sits changes from
# stream to stream, so for each clip the box is moved to sit around their face. This only FINDS a face (the
# detector built into Windows); it does not recognise who it is, and nothing leaves this PC.
# The face finder itself is Vision.ps1's Find-ClipFaces (the detector built into Windows; moved there unchanged).
# Returns the camera box (x, y, w, h on a 1920x1080 picture) moved so the face sits in the middle, or $null
# when no face was found often enough (then the saved box is used as it is). The answer is remembered per clip.
function Get-FaceCentredCam([string]$clipFile, $cam) {
    try {
        if (-not $cam -or [int]$cam.w -le 20 -or [int]$cam.h -le 20) { return $null }
        $item = Get-Item -LiteralPath $clipFile
        $cacheDir = Get-ClipCacheDir 'facebox'      # <temp>\clip-review\facebox as always, or CLIP_CACHE_DIR\facebox
        $cache = Join-Path $cacheDir ("{0}-{1}-{2}_{3}_{4}_{5}.json" -f ($item.BaseName -replace '[^\w\- ]', '_'), $item.LastWriteTimeUtc.Ticks, [int]$cam.x, [int]$cam.y, [int]$cam.w, [int]$cam.h)
        if (Test-Path $cache) { $j = Get-Content $cache -Raw | ConvertFrom-ClipJson; if ($j.found) { return [pscustomobject]@{ x = [int]$j.x; y = [int]$j.y; w = [int]$j.w; h = [int]$j.h } }; return $null }
        if (-not (Test-ClipCan 'FindFaces')) { return $null }      # no face finder on this machine (Vision.ps1): the saved box is used as it is, no frames cut for nothing
        $ff = Get-ClipFfmpeg; $inv = [Globalization.CultureInfo]::InvariantCulture
        $dur = 0.0; try { $dur = [double]::Parse((& (Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clipFile | Select-Object -First 1), $inv) } catch { }
        if ($dur -le 1) { return $null }
        # look in a zone around the saved box, blown up three times: faces this small are missed at normal size, and it keeps game characters out
        $zx = [Math]::Max(0, [int]$cam.x - [int]$cam.w); $zy = [Math]::Max(0, [int]$cam.y - [int]($cam.h * 0.6))
        $zw = [Math]::Min(1920 - $zx, [int]$cam.w * 3); $zh = [Math]::Min(1080 - $zy, [int]($cam.h * 2.2))
        $bx = $cam.x + $cam.w / 2.0; $by = $cam.y + $cam.h / 2.0; $xs = @(); $ys = @()
        $shot = Join-Path $cacheDir ("frame-" + [Guid]::NewGuid().ToString('N') + '.jpg')
        try {
            foreach ($frac in 0.1, 0.3, 0.5, 0.7, 0.9) {
                [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ($dur * $frac).ToString('0.##', $inv), '-i', $clipFile, '-frames:v', '1', '-update', '1', '-vf', "scale=1920:1080,crop=$($zw):$($zh):$($zx):$($zy),scale=iw*3:ih*3:flags=lanczos", '-q:v', '2', $shot) 'Normal')
                if (-not (Test-Path $shot)) { continue }
                $best = $null; $bestD = [double]::MaxValue
                foreach ($f in @(Find-ClipFaces $shot)) { $fx = $zx + ($f.X + $f.Width / 2.0) / 3.0; $fy = $zy + ($f.Y + $f.Height / 2.0) / 3.0; $dd = [Math]::Abs($fx - $bx) + [Math]::Abs($fy - $by); if ($dd -lt $bestD -and [Math]::Abs($fx - $bx) -le $cam.w * 1.3 -and [Math]::Abs($fy - $by) -le $cam.h * 1.1) { $bestD = $dd; $best = @($fx, $fy) } }
                if ($best) { $xs += $best[0]; $ys += $best[1] }
                Remove-Item $shot -Force -ErrorAction SilentlyContinue
            }
        } finally { Remove-Item $shot -Force -ErrorAction SilentlyContinue }
        if ($xs.Count -lt 2) { [IO.File]::WriteAllText($cache, '{"found":false}'); return $null }
        $mx = ($xs | Sort-Object)[[int][Math]::Floor($xs.Count / 2)]; $my = ($ys | Sort-Object)[[int][Math]::Floor($ys.Count / 2)]
        $nx = [int][Math]::Max(0, [Math]::Min(1920 - $cam.w, $mx - $cam.w / 2.0)); $ny = [int][Math]::Max(0, [Math]::Min(1080 - $cam.h, $my - $cam.h * 0.42))      # face a little above the middle, for headroom
        # Only move when the face is clearly off. When the camera is a framed box on the stream, a small move would just show a sliver of the game at one edge.
        if ([Math]::Abs($nx - $cam.x) -lt $cam.w * 0.10) { $nx = [int]$cam.x }
        if ([Math]::Abs($ny - $cam.y) -lt $cam.h * 0.18) { $ny = [int]$cam.y }
        [IO.File]::WriteAllText($cache, (@{ found = $true; x = $nx; y = $ny; w = [int]$cam.w; h = [int]$cam.h; frames = $xs.Count } | ConvertTo-Json -Compress))
        return [pscustomobject]@{ x = $nx; y = $ny; w = [int]$cam.w; h = [int]$cam.h }
    } catch { return $null }
}
