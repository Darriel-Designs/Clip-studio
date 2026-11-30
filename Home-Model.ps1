# The Recordings page's model (the menu's "Recordings", today the Home page of Clip-Home.ps1): what that window works out about the recordings, the After stream
# settings, Your AI and Getting better, as plain engine functions with no window, so the web route (Routes\home.ps1), the WPF window and the scripts it starts
# (After-Stream.ps1) ask ONE place. Each function moved out of the route file says which part of Clip-Home.ps1 it was copied from; the route only registers the
# page's addresses and the server's own jobs. Also here: a recording's RUN FILE (which process is working on it, and how far it is: any process can read it, on any
# host), the stop file a long run checks, the recording's small picture, and signing the Claude tool in. Loaded by Common.ps1's callers after Common.ps1 (it uses
# Get-RecordingFolder, Get-ClipTempDir, Save-TextSafe). Host-neutral: every Windows-only call is behind Test-ClipIsWindows. ASCII-only source.

$script:HomeRecPattern = '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$'
# M23: the ONE answer to "is this file in the recordings folder a recording here" (the list, Find-HomeRecording, the menu's count in Routes\shell.ps1). On Windows only
# the Streamlabs date name, exactly as before. Off Windows a film of the four kinds whatever its name, except a hidden or dot file, an empty one (still being copied),
# and one named like a found clip ("... highlight 01 at ..."). Partial downloads (.part, .crdownload, .download) are not of the four kinds. Only names are read.
function Test-HomeRecordingFile($File) {
    if ($File.Name -match $script:HomeRecPattern) { return $true }
    if (Test-ClipIsWindows) { return $false }
    return ($script:HomeFilmExt -contains $File.Extension.ToLowerInvariant() -and -not (Test-HomeHiddenFile $File) -and $File.Length -gt 0 -and $File.Name -notlike '* highlight ?? at *')
}
function Test-HomeHiddenFile($File) { return ($File.Name.StartsWith('.') -or [bool]($File.Attributes -band [IO.FileAttributes]::Hidden)) }

# ---------- the recordings ----------
# Moved from Clip-Home.ps1:339-345 (Get-Recordings): the recordings, newest first, with how many clips were found in each and how many parts it was split into.
# M24: on Windows newest first is the name (Streamlabs names each by its date), exactly as before. Off Windows a recording may have any name (M23), so there newest
# first is the file's own time, the one the row shows (Get-HomeRecWhen: LastWriteTime; compared in UTC), and the same time breaks by name, ordinal, Z to A.
function Get-HomeRecordings {
    $folder = Get-RecordingFolder
    $films = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { Test-HomeRecordingFile $_ })
    $films = @(if (Test-ClipIsWindows) { $films | Sort-Object Name -Descending } else { Get-HomeNewestFirst $films })
    return @($films | ForEach-Object {
        $hl = @(Get-ChildItem -LiteralPath (Get-RecordingClipsFolder $_.FullName) -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue).Count
        $parts = @(Get-ChildItem -LiteralPath (Join-Path $folder "$($_.BaseName) clips") -File -Filter '*.mp4' -ErrorAction SilentlyContinue).Count
        [pscustomobject]@{ File = $_; Highlights = $hl; Parts = $parts }
    })
}
# M24: the films newest first by their own time (LastWriteTimeUtc), the same time by name (ordinal, Z to A). Off Windows only (Get-HomeRecordings).
function Get-HomeNewestFirst($Files) {
    $l = New-Object 'System.Collections.Generic.List[object]'
    foreach ($f in @($Files)) { if ($null -ne $f) { $l.Add($f) } }
    $l.Sort([Comparison[object]] { param($a, $b) $c = $b.LastWriteTimeUtc.CompareTo($a.LastWriteTimeUtc); if ($c -ne 0) { return $c }; return [string]::CompareOrdinal([string]$b.Name, [string]$a.Name) })
    return $l.ToArray()
}
# A recording named by its file name, only when the list has it (never a path the browser made up).
function Find-HomeRecording([string]$Name) {
    if (-not $Name -or (($Name -notmatch $script:HomeRecPattern) -and (Test-ClipIsWindows))) { return $null }      # off Windows any name, but only one the list has (M23)
    $cmp = $(if (Test-ClipIsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal })
    foreach ($r in @(Get-HomeRecordings)) { if ([string]::Equals($r.File.Name, $Name, $cmp)) { return $r } }
    return $null
}
# The door to the recordings folder off Windows (M22, the fresh review's finding 1): whether this machine can open the folder in its own file window (Platform.ps1
# Get-ClipShowFileCall), and the films in it that are NOT listed because their name is not a recording's (a name like 2026-10-17 22-19-16.mov). Only names are read:
# nothing is renamed, moved, copied or opened. A name starting with '.' (the Mac's own ._ files) is not counted. On Windows the page keeps today's words, so there the
# door is closed (CanOpenFolder false, nothing counted) and EmptyHint is today's sentence exactly.
$script:HomeFilmExt = @('.mp4', '.mov', '.mkv', '.m4v')
function Get-HomeEmptyHint { if (Test-ClipIsWindows) { return 'No recordings yet. They appear when Streamlabs finishes one.' }; return 'No recordings yet. Put a recording in the folder to see it here.' }
function Get-HomeSkippedFilms([string]$Folder) {
    if (-not $Folder) { return @() }
    return @(Get-ChildItem -LiteralPath $Folder -File -ErrorAction SilentlyContinue | Where-Object {
        -not (Test-HomeHiddenFile $_) -and ($script:HomeFilmExt -contains $_.Extension.ToLowerInvariant() -or ($script:HomePartExt -contains $_.Extension.ToLowerInvariant() -and $script:HomeFilmExt -contains [IO.Path]::GetExtension($_.BaseName).ToLowerInvariant())) -and
        -not (Test-HomeRecordingFile $_) } | Sort-Object Name | ForEach-Object { $_.Name })      # M23: off Windows only found-clip look-alikes, empty films and partial downloads are left
}
$script:HomePartExt = @('.part', '.download', '.crdownload')
# M24c (AMBER 11-29 8:31 pm): the whole sentence for N skipped films, '' for none. Sent as SkippedLine beside today's Skipped / ExpectedName, which stay as they are.
function Get-HomeSkippedLine([int]$Count) {
    if ($Count -le 0) { return '' }
    if ($Count -eq 1) { return '1 video here is not shown. It is still copying, or its name looks like a found clip.' }
    return "$Count videos here are not shown. Each is still copying, or has a name that looks like a found clip."
}
function Get-HomeFolderDoor {
    if (Test-ClipIsWindows) { return [ordered]@{ CanOpenFolder = $false; Skipped = 0; SkippedNames = @(); ExpectedName = ''; EmptyHint = (Get-HomeEmptyHint); SkippedLine = '' } }
    $folder = [string](Get-RecordingFolder)
    $can = $false
    try { $can = [bool]$folder -and [IO.Directory]::Exists($folder) -and [bool](Get-ClipShowFileCall -Path $folder -Folder) } catch { Add-SilentError $_; $can = $false }
    $skipped = @(Get-HomeSkippedFilms $folder)
    return [ordered]@{
        CanOpenFolder = $can; Skipped = $skipped.Count; SkippedNames = @($skipped | Select-Object -First 20)
        ExpectedName = 'A film still being copied, or named like a found clip (with "highlight 01 at" in it), is not listed'; EmptyHint = (Get-HomeEmptyHint)
        SkippedLine = (Get-HomeSkippedLine $skipped.Count)
    }
}
# Opens the recordings folder in this machine's own file window (Platform.ps1 Show-ClipFile -Folder; the folder is always Get-RecordingFolder, never a path a page
# sent). Under the tests (Test-ClipNoRealTools) it opens nothing unless the file-actions stand-in (CLIP_FILEOPS_STUB) is set, so no test can open a real window.
# -> @{ ok; said }
function Open-HomeRecordingFolder {
    $folder = [string](Get-RecordingFolder)
    if (-not $folder -or -not [IO.Directory]::Exists($folder)) { return @{ ok = $false; said = "The recordings folder is not there: $folder" } }
    if ((Test-ClipNoRealTools) -and -not $env:CLIP_FILEOPS_STUB) { return @{ ok = $false; said = 'Not opened: a test may not open a real file window (no CLIP_FILEOPS_STUB).' } }
    $r = Show-ClipFile -Path $folder -Folder
    if ($r.ok) { return @{ ok = $true; said = 'Opened the folder.' } }
    return @{ ok = $false; said = [string]$r.said }
}
# Moved from Clip-Home.ps1:363 (Get-RecWhen): a recording as the row shows it, its date and time in words, never its file name.
function Get-HomeRecWhen($file) {
    $d = [DateTime]::MinValue      # M23: off Windows a name with no date and time in it: the file's own time (LastWriteTime)
    if (-not (Test-ClipIsWindows) -and -not [DateTime]::TryParseExact([string]$file.BaseName, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $file.LastWriteTime.ToString('ddd d MMM, h:mm tt') }
    try { return [DateTime]::ParseExact($file.BaseName, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture).ToString('ddd d MMM, h:mm tt') } catch { Add-SilentError $_; return 'that day' } }
# Moved from Clip-Home.ps1:366 (New-RecItem): the size as the row shows it.
function Get-HomeRecSize($file) { if ($file.Length -ge 1e9) { return ('{0:N1} GB' -f ($file.Length / 1e9)) } else { return ('{0:N0} MB' -f ($file.Length / 1e6)) } }
# Moved from Clip-Home.ps1:368-369 (New-RecItem): the row's chips.
function Get-HomeRecChips($r) {
    $chips = @()
    $chips += $(if ($r.Highlights) { [ordered]@{ Text = "$($r.Highlights) clip$(if ($r.Highlights -ne 1) { 's' })"; Kind = 'on' } } else { [ordered]@{ Text = 'no clips yet'; Kind = '' } })
    if ($r.Parts) { $chips += [ordered]@{ Text = "$($r.Parts) part$(if ($r.Parts -ne 1) { 's' })"; Kind = '' } } elseif ($r.File.Length -gt 1e9) { $chips += [ordered]@{ Text = 'not split'; Kind = '' } }
    return @($chips)
}
# Moved from Clip-Home.ps1:432-437 (Update-Buttons): the count and split lines of the chosen recording, and whether it can be split.
function Get-HomeRecCounts($r) {
    $f = $r.File
    return [ordered]@{
        CountText = $(if ($r.Highlights) { "$($r.Highlights) clip$(if ($r.Highlights -ne 1) { 's' }) found" } else { 'No clips found yet' })
        SplitText = $(if ($r.Parts) { "Split into $($r.Parts) part$(if ($r.Parts -ne 1) { 's' })" } elseif ($f.Length -gt 1e9) { 'Not split yet' } else { 'Under 1 GB: no need to split' })
        Splittable = [bool]($f.Length -gt 1e9 -and $r.Parts -eq 0)
    }
}
# Moved from Clip-Home.ps1:392: the counts line over every recording.
function Get-HomeSummary([int]$Found, [int]$Posted) { return "All recordings: $Found found, $Posted ready to post." }

# ---------- one recording: its found clips ----------
# The song a clip's record names (clips.json: the moment's song, else the entry's song), or ''.
function Get-HomeSongOf($row) {
    foreach ($s in @($(if ($row.PSObject.Properties['moment'] -and $row.moment -and $row.moment.PSObject.Properties['song']) { $row.moment.song }), $(if ($row.PSObject.Properties['song']) { $row.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
# Moved from Clip-Home.ps1:395-413 (Get-RecTitlesText), changed by the audit's ruling 7: each found clip by its time in the recording and its headline, or its song when
# no headline is written, never "1 No title yet" (and no rank number in front: ruling 19). At most six, then "and N more", in the finder's own order (its rank).
function Get-HomeFoundList($file) {
    $dir = Get-RecordingClipsFolder $file.FullName; $f = Join-Path $dir 'clips.json'
    $out = [ordered]@{ Clips = @(); More = 0; Unreadable = $false; NoRecord = $false }
    if (-not (Test-Path -LiteralPath $f)) { $out.NoRecord = $true; return $out }
    $rows = @(); try { $rows = @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_; $out.Unreadable = $true; return $out }
    $found = @(); $k = 0
    foreach ($row in $rows) {
        if (-not $row -or -not $row.PSObject.Properties['clip'] -or -not $row.clip -or -not (Test-Path -LiteralPath (Join-Path $dir ([string]$row.clip + '.mp4')))) { continue }
        $k++; $rank = $k; if ([string]$row.clip -match 'highlight 0?(\d+) at') { $rank = [int]$Matches[1] }
        $at = ''; if ([string]$row.clip -match ' at (\d+)-(\d{2})-(\d{2})$') { $h = [int]$Matches[1]; $at = $(if ($h) { "${h}:$($Matches[2]):$($Matches[3])" } else { "$([int]$Matches[2]):$($Matches[3])" }) }
        $title = $(if ($row.PSObject.Properties['title']) { ([string]$row.title).Trim() } else { '' })
        $found += [pscustomobject]@{ Rank = $rank; At = $at; Title = $title; Song = (Get-HomeSongOf $row) }
    }
    $out.Clips = @($found | Sort-Object Rank | Select-Object -First 6 | ForEach-Object { [ordered]@{ At = $_.At; Title = $_.Title; Song = $_.Song } })
    if ($found.Count -gt 6) { $out.More = $found.Count - 6 }
    return $out
}

# ---------- Activity ----------
# Moved from Clip-Home.ps1:454-509 (ConvertTo-ActivityLine): one log line as a sentence in his words, or $null for a line that is not shown. Two changes: the web server's
# own lines ([web]) are treated as the window's own ([home]) are, so only the start of a job on a recording is said ("Finding clips started"), with today's words.
function ConvertTo-HomeActivityLine([string]$line) {
    if ($line -notmatch '^\d{4}-\d{2}-\d{2} (\d{2}):(\d{2}):\d{2}\s+(?:\[([a-z ]+)\]\s*)?(.*)$') { return $null }
    $hr = [int]$Matches[1]; $min = [string]$Matches[2]; $tag = [string]$Matches[3]; $msg = ([string]$Matches[4]).Trim()
    $when = '{0}:{1} {2}' -f $(if ($hr % 12) { $hr % 12 } else { 12 }), $min, $(if ($hr -ge 12) { 'pm' } else { 'am' })
    $layout = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; blur = 'Whole picture'; crop = 'Full screen' }
    $of = 'A clip'; if ($msg -match 'highlight 0?(\d+) at') { $of = "Clip $($Matches[1])" }
    $say = $null; $known = $true
    if ($tag -eq 'web') {
        if ($msg -match '^home\.process : started job home\.process \(([a-z,]+) for ') { $d = [string]$Matches[1]; $say = $(if ($d -eq 'split') { 'Splitting the recording into parts' } elseif ($d -match 'split') { 'Finding clips and splitting the recording' } else { 'Finding clips' }) + ' started' }
        if ($say) { return "$when  $say" }; return $null
    }
    if ($msg -match ' -> .*?highlight 0?\d+ at [\d-]+ (\w+) \d+x\d+( v\d+)?\.mp4') {
        $lay = [string]$Matches[1]; $again = [bool]$Matches[2]
        $say = "$of made$(if ($again) { ' again' }) ($(if ($layout.ContainsKey($lay)) { $layout[$lay] } else { $lay }))"
    }
    elseif ($msg -match 'sound levelled') { $say = "${of}: sound levelled" }
    elseif ($msg -match 'sound was already at the level') { $say = "${of}: sound was already right" }
    elseif ($msg -match 'CHECK: passed all') { $say = "$of passed its checks" }
    elseif ($msg -match 'CHECK: NEEDS A LOOK') { $say = "$of needs a look" }
    elseif ($msg -match 'made again on his word, as version (\d+)') { $say = "$of made again (version $($Matches[1]))" }
    elseif ($msg -match 'This clip has no record yet') { $say = "$of was not made: it has no record yet" }
    elseif ($msg -match 'is approved, so it is not made again') { $say = "$of is approved, so it was not made again" }
    elseif ($msg -match 'FAILED finding highlights in .*?\.(mp4|mkv|mov): (.*)$') { $say = 'Finding clips failed. The reason is in the log.' }      # the log line holds the exception's own text, which can name a full path: never shown here
    elseif ($msg -match ': highlights done$') { $say = 'Finished finding clips' }
    elseif ($msg -match 'cut (\d+) highlight clips') { $k = [int]$Matches[1]; $say = "$k clip$(if ($k -ne 1) { 's' }) cut from the recording" }
    elseif ($msg -match 'understood first: (\d+) song') { $k = [int]$Matches[1]; $say = "Listened to the whole recording first: $k song$(if ($k -ne 1) { 's' }) found" }
    elseif ($msg -match 'NOT understood first') { $say = 'Picking clips by how loud the recording is' }
    elseif ($msg -match '(\d+) moment\(s\) to make into clips.*?(\d+) candidate\(s\) held back') { $k = [int]$Matches[1]; $h = [int]$Matches[2]; $say = "$k clip$(if ($k -ne 1) { 's' }) picked$(if ($h) { ", $h held back" })" }
    elseif ($msg -match 'the clips found and made before were kept') { $say = 'Clips from before were kept, set aside' }
    elseif ($msg -match 'the run waits after Story.*?(\d+) moment\(s\) picked') { $k = [int]$Matches[1]; $say = "Waiting for you: $k clip$(if ($k -ne 1) { 's' }) picked, nothing cut yet" }
    elseif ($msg -match 'carrying on from Story: (\d+) moment') { $k = [int]$Matches[1]; $say = "Carrying on: $k clip$(if ($k -ne 1) { 's' }) to cut" }
    elseif ($msg -match 'HELD BACK at (\d+:\d+)') { $say = "A possible clip at $($Matches[1]) was held back" }
    elseif ($msg -match 'moment at (\d+:\d+): held back') { $say = "A possible clip at $($Matches[1]) was held back" }
    elseif ($msg -match 'keeping the moment at (\d+:\d+) that was held back') { $say = "A possible clip at $($Matches[1]) was kept, as you asked" }
    elseif ($msg -match 'judged by Claude') { $say = 'Claude picked the clips' }
    elseif ($tag -eq 'understand' -and $msg -match 'understood in \d+s') { $say = 'Understood the recording' }
    elseif ($tag -eq 'seats' -and $msg -match 'sent back to the (\w+) by you, with the note "([^"]*)"') { $say = "$of sent back to the $(([string]$Matches[1]).ToLower()): $($Matches[2])" }
    elseif ($tag -eq 'seats' -and $msg -match 'handed on by you from the (\w+) to the (\w+)') { $say = 'Handed on to the next step by you' }
    elseif ($msg -match '^ops: .*Sent back to the (\w+)') { $say = "$of sent back to the $(([string]$Matches[1]).ToLower()) by the app" }
    elseif ($tag -eq 'story' -and $msg -match 'shot list') { $say = "${of}: planned its shots" }
    elseif ($tag -eq 'resolve' -and $msg -match 'fitted to|brought in under the tabs') { $say = 'DaVinci Resolve brought in' }
    elseif ($tag -eq 'home' -and $msg -match 'started from home \((.*)\)') { $say = $(if ($Matches[1] -eq 'split') { 'Splitting the recording into parts' } elseif ($Matches[1] -match 'split') { 'Finding clips and splitting the recording' } else { 'Finding clips' }) + ' started' }
    elseif ($tag -eq 'stream' -and $msg -match 'finding highlights') { $say = 'Finding clips in the new recording' }
    elseif ($tag -eq 'stream' -and $msg -match ': done - (.*)$') { $say = "Done: $([string]$Matches[1] -replace 'highlights?', 'clips' -replace 'moments?', 'clips')" }
    elseif ($tag -eq 'stream' -and $msg -match ': finished \(') { $say = 'A recording finished' }
    elseif ($msg -match '^Saved last (\d+) minutes') { $say = "Saved the last $($Matches[1]) minutes of the stream" }
    elseif ($msg -match '^Stream finished: working on') { $say = 'A stream finished: working on the recording' }
    elseif ($msg -match '^Finding highlights in') { $say = 'Finding clips in the new recording' }
    elseif ($msg -match 'new clip in Highlights\\Posted') { $say = 'A new clip is ready in the Post tab' }
    elseif ($msg -match 'Words said OVER a song|candidate \d+ at|camera centred|captions transcribed|captions from|headline "|dark footage|zoom\(s\)|section\(s\) cut|WASTED ending|queued vertical conversion|understanding the recording first is switched off|the whole length of \d+ song|^ops: .*not worked by the seats') { $say = $null }
    else { $known = $false }
    if ($known) { if ($say) { return "$when  $say" }; return $null }
    if ($tag -in 'format', 'story', 'understand', 'vertical', 'home', 'brand', 'socials', 'claude') { return $null }
    $t = $msg -replace '\([^)]*\)', '' -replace '^ops:\s*', '' -replace '\bOps\b', 'The app' -replace '[A-Za-z]:\\\S*', '' -replace '\S*\\\S*', '' -replace '\S+\.(mp4|mkv|mov|json|ps1|png|jpg|log|csv|txt)\b', '' -replace '\d{4}-\d{2}-\d{2}( \d{2}-\d{2}-\d{2})?', ''
    $t = $t -replace '\bhighlights\b', 'clips' -replace '\bhighlight\b', 'clip' -replace '\bmoments\b', 'clips' -replace '\bmoment\b', 'clip'
    $t = $t -replace '[-+]?\d+([.:]\d+)*[A-Za-z%]*', '' -replace '\(\s*\)', '' -replace '\s+', ' ' -replace '\s+([:;,.])', '$1' -replace '^[\s:;,.-]+', ''
    if (($t -replace '[^A-Za-z]', '').Length -lt 10) { return $null }
    return "$when  $($t.Trim())"
}
# Moved from Clip-Home.ps1:512-521 (Remove-RepeatedActivity): the same sentence twice in a row is shown once.
function Remove-HomeRepeatedActivity([string[]]$lines) {
    $out = New-Object Collections.Generic.List[string]; $last = $null
    foreach ($l in @($lines)) {
        if ($null -eq $l) { continue }
        $said = ($l -replace '^\d{1,2}:\d{2} [ap]m\s+', '').Trim()
        if ($said -ceq $last) { continue }
        $last = $said; $out.Add($l)
    }
    return @($out)
}
# Moved from Clip-Home.ps1:547-548 (Refresh-Status): the last five things done, from the app's log (the web server passes its own log file, which the tests point elsewhere).
function Get-HomeActivity([string]$LogFile) {
    $lines = @(Get-Content -LiteralPath $LogFile -Tail 60 -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { ConvertTo-HomeActivityLine $_ } | Where-Object { $_ })
    return @(Remove-HomeRepeatedActivity $lines | Select-Object -Last 5)
}

# ---------- After stream, Your AI, Getting better ----------
# Moved from Clip-Home.ps1:553-556, 578 (the After stream tab's first state): the raw keys as the window reads them, with its defaults; and Clip-Home.ps1:561 (Show-Cam).
function Get-HomeAfterStream {
    $raw = $null; try { $raw = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json } catch { $raw = $null }
    $cs = Get-CamSettings
    return [ordered]@{
        AutoHighlights = -not ($raw -and $raw.PSObject.Properties['autoHighlights'] -and $raw.autoHighlights -eq $false)
        ContentKind = $(if ($raw -and $raw.contentKind) { [string]$raw.contentKind } else { 'gameplay' })
        Topic = [string](Get-ContentTopic)
        SplitMode = $(if ($raw -and $raw.splitAfterStream) { [string]$raw.splitAfterStream } else { 'ask' })
        CamOn = [bool]$cs.On; CamDevice = [string]$cs.Device
        CamNote = $(if (-not (Test-HomeCamRecording)) { '' } elseif ($cs.Device) { "Camera: $($cs.Device)" } else { 'Not set up yet: press the button below' })      # no note where the camera's switch and button are not offered (a Mac, M17 item 4, M20)
    }
}
# Moved from Clip-Home.ps1:566 (the camera switch's guard): '' when camera recording may be turned on, else the sentence the window says.
function Get-HomeCamGuard { if (-not (Get-CamSettings).Device) { return 'Set it up first, with the button below' }; return '' }
# Moved from Clip-Home.ps1:890 (Show-Seats)
function Get-HomeSeatsText {
    $s = $null; try { $s = Get-AiSeats } catch { Add-SilentError $_ }
    if ($s) { return "Pilot: $($s.pilot.name). Co-pilot: $(if ($s.copilot) { "$($s.copilot.name), $(if ($s.role -eq 'check') { 'checking the pilot' } else { 'as backup' })" } else { 'nobody' })." }
    return 'Pilot: Claude. Co-pilot: nobody.'
}
# Moved from Clip-Home.ps1:917-922 (Show-Learning)
function Get-HomeLearning {
    $rules = 0; $ideas = 0; try { $rules = @(Get-HouseRules).Count; $ideas = @(Get-AppIdeas).Count } catch { Add-SilentError $_ }
    $rev = Join-Path $script:FeedbackDir 'app-review.md'
    $last = $(if (Test-Path -LiteralPath $rev) { 'Last review: ' + (Get-Item -LiteralPath $rev).LastWriteTime.ToString('ddd d MMM, h:mm tt') + '.' } else { 'No review yet.' })
    return [ordered]@{ Rules = $rules; Ideas = $ideas; Text = "$rules rule$(if ($rules -ne 1) { 's' }), $ideas idea$(if ($ideas -ne 1) { 's' }). $last" }
}
# Moved from Clip-Home.ps1:948 (and the Getting better tab's buttons): the files the tab shows (today they open in Notepad): My rules, App ideas (Claude's review when
# there is one) and the last setup check.
function Get-HomeDocFile([string]$Which) {
    switch ($Which) {
        'rules' { return $script:RulesFile }
        'ideas' { $rev = Join-Path $script:FeedbackDir 'app-review.md'; if (Test-Path -LiteralPath $rev) { return $rev }; return $script:IdeasFile }
        'setup' { return (Join-Path $script:FeedbackDir 'setup-check.txt') }
    }
    return $null
}

# ---------- the API key (item 20): one key store, whichever machine ----------
# Platform.ps1's key store (Save-AiKey, Remove-AiKey, Test-AiKeyThere: the User environment on Windows, the login Keychain on a Mac) when this build has it; until
# then exactly today's Windows answer (Clip-Home.ps1:47, 624-631, 639-642: the user's environment), and on a machine without a key store, "not available".
function Test-HomeKeyStore { if (Get-Command Save-AiKey -ErrorAction SilentlyContinue) { return $true }; return [bool](Test-ClipIsWindows) }
# Moved from Clip-Home.ps1:47 (Test-KeySaved): a key in the user's (or the machine's) environment.
function Test-HomeKeySaved {
    if (Get-Command Test-AiKeyThere -ErrorAction SilentlyContinue) { return [bool](Test-AiKeyThere -Name 'ANTHROPIC_API_KEY') }
    if (-not (Test-ClipIsWindows)) { return $false }
    return [bool]([Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User') -or [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine'))
}
# Moved from Clip-Home.ps1:624-631 (Save): -> @{ ok; said }. The key is never written to a file and never sent back. Always Platform.ps1's one key store: every
# loader of this file loads Common.ps1 first, which dot-sources Platform.ps1 (Common.ps1:4); the old fallback that wrote the User variable itself is gone (R16 fault 3, M20).
function Save-HomeKey([string]$Key) {
    $r = Save-AiKey -Name 'ANTHROPIC_API_KEY' -Key $Key; if ($r -is [hashtable] -or $r -is [Collections.Specialized.OrderedDictionary]) { return $r }
    return @{ ok = $true; said = 'Saved. Press Test to check it works.' }
}
# Moved from Clip-Home.ps1:639-642 (Remove): -> @{ ok; said; was }. Platform.ps1's key store only (as Save-HomeKey).
function Remove-HomeKey {
    $was = Test-HomeKeySaved; $r = Remove-AiKey -Name 'ANTHROPIC_API_KEY'
    if (($r -is [hashtable] -or $r -is [Collections.Specialized.OrderedDictionary]) -and -not $r.ok) { return @{ ok = $false; was = $was; said = [string]$r.said } }      # refused (a test without the stand-in, M16) or failed: said, never "Removed."
    return @{ ok = $true; was = $was; said = $(if ($was) { 'Removed.' } else { 'No key was saved.' }) }
}
# Moved from Clip-Home.ps1:633-634 (Test, no key typed): the saved key, read only inside this process, or ''.
function Get-HomeSavedKey {
    if ((Get-Command Test-ClipKeyStoreRealForbidden -ErrorAction SilentlyContinue) -and (Test-ClipKeyStoreRealForbidden)) { return '' }      # a test with no key store stand-in never reads the real key (JOIN 3, Platform.ps1 Get-AiKey)
    if (Test-ClipIsWindows) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User'); if (-not $k) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine') }; return [string]$k }
    return [string]$env:ANTHROPIC_API_KEY
}
# Moved from Clip-Home.ps1:611-623 (Test-Key): one read of Anthropic's model list with the key; nothing is paid for. Invoke-WebRequest in place of the window's HttpClient.
function Test-HomeKey([string]$Key) {
    try {
        $null = Invoke-WebRequest -Uri 'https://api.anthropic.com/v1/models?limit=1' -Headers @{ 'x-api-key' = $Key; 'anthropic-version' = '2023-06-01' } -UseBasicParsing -TimeoutSec 20 -Method Get
        return 'The key works.'
    } catch {
        $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch { $code = 0 }
        if ($code -eq 401) { return 'Anthropic rejected this key. Check it was copied in full.' }
        if ($code) { return "Anthropic answered with an error ($code). Try again in a moment." }
        return "Could not reach Anthropic: $($_.Exception.Message)"
    }
}
# Moved from Clip-Home.ps1:584-598 (Show-KeyStatus): the status sentence, the Connect button's words and whether the key box is put away.
function Get-HomeAi {
    $cli = [pscustomobject]@{ Installed = $false; LoggedIn = $false; Method = 'none' }
    try { $cli = Get-ClaudeCliStatus } catch { Add-SilentError $_ }
    $saved = Test-HomeKeySaved
    $t = $(if ($saved) { 'Using your API key. Claude picks are on.' } elseif ($cli.LoggedIn) { 'Connected with your Claude login.' } elseif (-not $cli.Installed) { 'Claude is not installed here. Use an API key.' } else { 'Not connected. Clips are picked by loudness and speech.' })
    return [ordered]@{
        KeySaved = $saved; Installed = [bool]$cli.Installed; LoggedIn = [bool]$cli.LoggedIn; Method = [string]$cli.Method; Status = $t
        ConnectText = $(if ($cli.LoggedIn) { 'Sign in again' } else { 'Connect with my Claude login' })
        KeyTidy = [bool]($cli.LoggedIn -and -not $saved); OpenAiTab = [bool](-not $saved -and -not $cli.LoggedIn)
        KeyStore = [bool](Test-HomeKeyStore); Seats = (Get-HomeSeatsText)
    }
}

# ---------- what this machine can do ----------
# Platform.ps1's Get-ClipCapabilities when this build has it; until then the plain answer: camera recording and its set-up talk to Streamlabs Desktop through a Windows
# pipe and record a DirectShow device, so they are Windows-only.
function Test-HomeCamRecording {
    $cam = [bool](Test-ClipIsWindows)
    if (Get-Command Get-ClipCapabilities -ErrorAction SilentlyContinue) { try { $c = Get-ClipCapabilities; if ($null -ne $c.Camera) { $cam = [bool]$c.Camera -and [bool]$c.Streamlabs } } catch { Add-SilentError $_ } }
    return $cam
}
function Get-HomeMachine {
    $win = [bool](Test-ClipIsWindows); $cam = Test-HomeCamRecording; $store = [bool](Test-HomeKeyStore)
    return [ordered]@{ Windows = $win; CamRecording = $cam; KeyStore = $store; Bin = (Get-ClipBinWord) }      # where a delete goes, the page's word (M7; Platform.ps1)
}

# ---------- Process stream, Find clips, Split into parts ----------
# Moved from Clip-Home.ps1:902-912 (Start-ForSelected and the three buttons): what each asks After-Stream.ps1 to do. -> @{ Do; Error } (Error '' when it may start).
function Get-HomeProcessDo($r, [string]$What) {
    $f = $r.File; $splittable = ($f.Length -gt 1e9 -and $r.Parts -eq 0)
    $do = switch ($What) { 'process' { $(if ($splittable) { 'highlights,split' } else { 'highlights' }) } 'find' { 'highlights' } 'split' { 'split' } default { '' } }
    if (-not $do) { return @{ Do = ''; Error = 'Process stream, Find clips or Split into parts.' } }
    if ($do -eq 'split' -and -not $splittable) { return @{ Do = ''; Error = $(if ($r.Parts) { 'Already split into parts.' } else { 'Under 1 GB: no need to split.' }) } }
    return @{ Do = $do; Error = '' }
}

# ---------- a recording's run file, and the stop file (items 8, 9, 12) ----------
# Any long run on one recording (After-Stream.ps1) holds a LOCK FILE for as long as it runs (opened by it alone: a second run on the same recording cannot open it, on
# Windows or a Mac), and keeps a RUN FILE beside it that any process can read: <temp>/clipstudio-jobs/<kind>-<key>.json = { pid; recording; stage; pct; said; started }
# (the job file of the engine list's item 12). Both are removed at the end. CLIP_JOBS_DIR moves the folder (the tests).
function Get-HomeJobsDir { if ($env:CLIP_JOBS_DIR) { return [string]$env:CLIP_JOBS_DIR }; return (Join-Path (Get-ClipTempDir) 'clipstudio-jobs') }
# The key of a recording, as today's lock names it (After-Stream.ps1's ClipStudioAfterStream-<key>).
function Get-RecordingRunKey([string]$Recording) { return ([IO.Path]::GetFileNameWithoutExtension($Recording) -replace '[^\w]', '_') }
# The lock of a recording's run is THE LOCK (Platform.ps1, the one door): ClipStudioAfterStream-<key>, the name the app always used, so
# on Windows the named mutex the home window (Clip-Home.ps1) and an older copy of the app look for is taken too, then the lock file.
function Get-RecordingLockName([string]$Recording, [string]$Kind = 'after-stream') {
    $key = Get-RecordingRunKey $Recording
    if ($Kind -eq 'after-stream') { return "ClipStudioAfterStream-$key" }
    return "ClipStudio-$Kind-$key"
}
function Enter-RecordingRun([string]$Recording, [string]$Kind = 'after-stream') {
    $dir = Get-HomeJobsDir; [void](New-Item -ItemType Directory -Force $dir)
    $key = Get-RecordingRunKey $Recording; $lockName = Get-RecordingLockName $Recording $Kind
    if (Test-ClipFileLockHeld $lockName) { return $null }      # one run per recording, in this process too (the door itself would let the same runspace in again)
    $tok = $null; try { $tok = Enter-ClipFileLock -Name $lockName -TimeoutMs 0 } catch [TimeoutException] { return $null }
    $run = [pscustomobject]@{ Lock = $tok; LockName = $lockName; File = (Join-Path $dir "$Kind-$key.json"); Kind = $Kind; Recording = $Recording; Started = (Get-Date).ToString('s') }
    Set-RecordingRunStage $run 'starting' 'Starting'
    return $run
}
function Set-RecordingRunStage($Run, [string]$Stage, [string]$Said, $Pct = $null) {
    if (-not $Run) { return }
    $o = [ordered]@{ pid = $PID; recording = [string]$Run.Recording; stage = $Stage; pct = $Pct; said = $Said; started = [string]$Run.Started }
    try { Save-TextSafe $Run.File (ConvertTo-Json $o -Compress) } catch { Add-SilentError $_ }
}
function Exit-RecordingRun($Run) {
    if (-not $Run) { return }
    try { if ([IO.File]::Exists($Run.File)) { [IO.File]::Delete($Run.File) } } catch { Add-SilentError $_ }
    try { Exit-ClipFileLock $Run.Lock } catch { Add-SilentError $_ }
}
# The run working on a recording now (its run file's fields), or $null. A run file whose lock nobody holds is left over from a run that was ended: it is not a run.
function Get-RecordingRun([string]$Recording, [string]$Kind = 'after-stream') {
    $dir = Get-HomeJobsDir; $key = Get-RecordingRunKey $Recording; $file = Join-Path $dir "$Kind-$key.json"
    if (-not (Test-ClipFileLockHeld (Get-RecordingLockName $Recording $Kind))) { return $null }      # nobody holds it
    $o = $null; try { if ([IO.File]::Exists($file)) { $o = [IO.File]::ReadAllText($file) | ConvertFrom-ClipJson } } catch { $o = $null }
    if (-not $o) { $o = [pscustomobject]@{ pid = $null; recording = $Recording; stage = 'working'; pct = $null; said = 'Working'; started = '' } }
    return $o
}
# Whether a process's command line is this app working on this recording: the app folder as a WHOLE path element (the folder, then a separator, a quote or the end; either slash;
# not the front of a neighbour such as <app>-other, nor the tail of a longer path) and the recording's base name as a WHOLE file name (after a separator, quote or space; then its
# extension, a quote, a space or the end; not the front of a longer name). Everything is regex-escaped. Pure text, so a made-up command line proves it.
function Test-RecordingCommandLine([string]$CommandLine, $File, [string]$AppDir) {
    if (-not $CommandLine -or -not $AppDir) { return $false }
    $parts = @($AppDir.TrimEnd('\', '/') -split '[\\/]' | ForEach-Object { [regex]::Escape($_) })
    $app = '(?<![^\s"''=])' + ($parts -join '[\\/]') + '(?=[\\/"'']|$)'
    $base = '(?:^|[\\/"''=\s])' + [regex]::Escape($File.BaseName) + '(?:\.[A-Za-z0-9]{1,5}(?=["'']|\s|$)|(?=["'']|$))'
    return ($CommandLine -match $app -and $CommandLine -match $base)
}
# Moved from Clip-Home.ps1:650-656 (Test-RecordingBusy): $null when the recording may be deleted, else the reason. Today's two tests, host-neutral: the file opened by nobody
# else (still being written by Streamlabs, open in a player), and an app process working on it (today a Windows process query; here the run file any run keeps, and the app's
# PowerShell processes from Platform.ps1's Get-ClipHostProcess, Windows and Mac alike).
function Test-RecordingBusy($File) {
    try { $fs = [IO.File]::Open($File.FullName, 'Open', 'ReadWrite', 'None'); $fs.Close() } catch { return 'It is in use right now.' }
    if (Get-RecordingRun $File.FullName) { return 'Clip Studio is still working on it.' }
    if (Get-Command Get-ClipJobs -ErrorAction SilentlyContinue) { try { foreach ($j in @(Get-ClipJobs)) { if ($j -and [string]$j.recording -and [IO.Path]::GetFileName([string]$j.recording) -eq $File.Name) { return 'Clip Studio is still working on it.' } } } catch { Add-SilentError $_ } }
    $job = $null; try { $job = @(Get-ClipHostProcess) | Where-Object { $_.ProcessId -ne $PID -and (Test-RecordingCommandLine ([string]$_.CommandLine) $File $PSScriptRoot) } | Select-Object -First 1 } catch { Add-SilentError $_ }
    if ($job) { return 'Clip Studio is still working on it.' }
    return $null
}
# Whether a long run has been asked to stop: its stop file is there (the web job's Cancel writes it). P3's Test-ClipStop when this build has it.
function Test-RecordingStop([string]$StopFile) {
    if (-not $StopFile) { return $false }
    if (Get-Command Test-ClipStop -ErrorAction SilentlyContinue) { return [bool](Test-ClipStop $StopFile) }
    return [IO.File]::Exists($StopFile)
}

# ---------- the recording's small picture (item 28) ----------
# Moved from Clip-Home.ps1:346-361 (Get-RecThumb, Step-Thumbs): one picture per recording, made once with ffmpeg (no window), kept in <cache>/recthumbs (the cache is
# Common.ps1's Get-ClipCacheDir when this build has it, or CLIP_CACHE_DIR, else the tools folder: today's tools\recthumbs, which the window reads too). A recording ffmpeg
# cannot read gets a ".none" mark beside where its picture would be, so it is not tried again; one still being written (changed in the last two minutes) is not tried yet.
function Get-HomeThumbDir {
    $c = ''
    if (Get-Command Get-ClipCacheDir -ErrorAction SilentlyContinue) { $c = [string](Get-ClipCacheDir) } elseif ($env:CLIP_CACHE_DIR) { $c = [string]$env:CLIP_CACHE_DIR }
    if (-not $c) { $c = $script:ToolsDir }
    return (Join-Path $c 'recthumbs')
}
function Get-HomeThumbPath($File) { return (Join-Path (Get-HomeThumbDir) ($File.BaseName + '.jpg')) }
# Whether a picture is there, or can be made now.
function Test-HomeThumbMakeable($File, $HaveFfmpeg = $null) {
    $p = Get-HomeThumbPath $File
    if ([IO.File]::Exists($p)) { return $true }
    if ([IO.File]::Exists($p + '.none') -or $File.LastWriteTime -gt (Get-Date).AddMinutes(-2)) { return $false }
    if ($null -ne $HaveFfmpeg) { return [bool]$HaveFfmpeg }
    $ff = $null; try { $ff = Get-ClipFfmpeg } catch { Add-SilentError $_ }
    return [bool]$ff
}
# -> the picture's path, or $null (no ffmpeg, a recording it cannot read, one still being written).
function New-RecordingThumb([string]$Path) {
    $f = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue; if (-not $f) { return $null }
    $out = Get-HomeThumbPath $f
    if ([IO.File]::Exists($out)) { return $out }
    if ([IO.File]::Exists($out + '.none') -or $f.LastWriteTime -gt (Get-Date).AddMinutes(-2)) { return $null }
    $ff = $null; try { $ff = Get-ClipFfmpeg } catch { Add-SilentError $_ }; if (-not $ff) { return $null }
    [void](New-Item -ItemType Directory -Force (Split-Path $out -Parent))
    $at = $(if ($f.Length -gt 3e8) { 120 } else { 5 })
    $tmp = "$out.$PID.tmp.jpg"
    $r = $null; try { $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', "$at", '-i', $f.FullName, '-frames:v', '1', '-vf', 'scale=192:-2', '-q:v', '5', $tmp) } catch { Add-SilentError $_ }
    if (-not [IO.File]::Exists($tmp) -and $at -ne 0) { try { $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $f.FullName, '-frames:v', '1', '-vf', 'scale=192:-2', '-q:v', '5', $tmp) } catch { Add-SilentError $_ } }      # shorter than the seek
    if (-not [IO.File]::Exists($tmp)) { try { [IO.File]::WriteAllText($out + '.none', '') } catch { Add-SilentError $_ }; return $null }
    try { if ([IO.File]::Exists($out)) { [IO.File]::Delete($tmp) } else { [IO.File]::Move($tmp, $out) } } catch { Add-SilentError $_ }
    if ([IO.File]::Exists($out)) { return $out }
    return $null
}

# ---------- Connect with my Claude login (item 33) ----------
# Moved from Clip-Home.ps1:602-610 (the Connect button): opens a window where the Claude tool signs in to his Claude account (a browser page opens from it).
# Windows: a visible PowerShell window, as today (this app's own Claude settings are cleared in it first, so the tool signs in for itself). A Mac: a Terminal window
# running the same command (osascript). -> @{ ok; said; command }. -DryRun says what it would run and opens nothing (the tests); -Platform picks the branch for a test.
function Start-ClaudeSignIn([switch]$DryRun, [ValidateSet('', 'windows', 'mac')][string]$Platform = '') {
    $exe = Get-ClaudeCli
    if (-not $exe) { return @{ ok = $false; said = "The Claude tool was not found on this $(if (Test-ClipIsMac) { 'Mac' } else { 'PC' })."; command = '' } }
    $mac = $(if ($Platform) { $Platform -eq 'mac' } else { [bool](Test-ClipIsMac) })
    $win = $(if ($Platform) { $Platform -eq 'windows' } else { [bool](Test-ClipIsWindows) })
    if ($win) {
        $cmd = "Get-ChildItem env: | Where-Object { `$_.Name -match '^(CLAUDE|ANTHROPIC)' } | ForEach-Object { Remove-Item ('env:' + `$_.Name) }; Write-Host 'Signing the Claude tool in to your Claude account.'; Write-Host 'A browser page will open. Sign in there and approve. Then come back here.'; Write-Host ''; & '$exe' auth login --claudeai; Write-Host ''; Write-Host 'You can close this window.'; Start-Sleep -Seconds 6"
        $line = "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`""
        if ($DryRun) { return @{ ok = $true; said = 'Finish signing in, in the browser.'; command = "$(Get-ClipHostExe) $line" } }
        try { Start-Process (Get-ClipHostExe) -ArgumentList $line | Out-Null } catch { return @{ ok = $false; said = "The sign-in window could not be opened: $($_.Exception.Message)"; command = '' } }
        return @{ ok = $true; said = 'Finish signing in, in the browser.'; command = '' }
    }
    if ($mac) {
        # the shell command: the tool's path in single quotes; the AppleScript string around it escapes \ and "
        $sh = "'" + ($exe -replace "'", "'\''") + "' auth login --claudeai"
        $as = 'tell application "Terminal" to do script "' + ($sh -replace '\\', '\\' -replace '"', '\"') + '"'
        if ($DryRun) { return @{ ok = $true; said = 'Finish signing in, in the browser.'; command = "osascript -e $as -e tell application `"Terminal`" to activate" } }
        try { & osascript -e $as -e 'tell application "Terminal" to activate' 2>$null | Out-Null } catch { return @{ ok = $false; said = "Terminal could not be opened: $($_.Exception.Message)"; command = '' } }
        if ($LASTEXITCODE) { return @{ ok = $false; said = 'Terminal could not be opened. ' + (Get-ClaudeSignInHowTo ''); command = '' } }
        return @{ ok = $true; said = 'Finish signing in, in the browser.'; command = '' }
    }
    return @{ ok = $false; said = 'Not available on this machine: opening a sign-in window. ' + (Get-ClaudeSignInHowTo ''); command = '' }
}
