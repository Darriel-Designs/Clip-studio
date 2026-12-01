# The Stages page's model (piece P5 of the engine build plan, 11-28): everything the Stages page shows for one recording and one clip, worked out from the engine's
# own record (Stages.ps1 Get-RecordingStages, Seats.ps1, Run-Wait.ps1, Post-Rule.ps1). Before 11-28 this logic was copied into Routes\stages.ps1 out of the WPF
# screens (Clip-Stages.ps1, Seat-Desk.ps1); it lives here now, one copy, and the route only calls it. Each function says which WPF lines it came from
# ("FROM <file>:<lines>") and where the audit of 11-28 changed it ("AUDIT <ruling>": data/ops/amber/ai-tells-audit-control-room-2026-11-28.md).
# The desks of the jobs (Story, Editor, Designer, Understand, Check, and what each seat was given and left) are in Desks-Model.ps1, loaded below.
#   Get-StPage <rec> <stage> <deskClip>   the recording, its rail, clips, needs, main button and the desk of one stage ($null: not a recording with stages)
#   Get-StClipPage <rec> <clip>           one clip: how it was made, where it is now, the send-back card ($null: not a clip of it)
#   Get-StDirSig <dir>                    what changes when a clip is made, checked or saved (the page reloads on it)
#   Get-StRecordings / Resolve-StRec      the recordings with stages, and one named by its folder name only (never a path)
#   Set-StPassAnyway <meta> <clip>        each finished version the post rule refuses gets your yes; how many
#   New-StSendBackFiles <note>            the note file and the result file a send-back run is given
# Reads only, except Set-StPassAnyway (clips.json, under the clip notes' lock) and New-StSendBackFiles (two temp files). No window, nothing Windows-only,
# nothing leaves the PC. Dot-source after Common.ps1 (it loads it when that is not done). ASCII-only source.

if (-not (Get-Command Get-HighlightsRoot -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }
if (-not (Get-Command Get-RecordingStages -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Stages.ps1') }      # Stages.ps1 loads Run-Wait.ps1, Post-Rule.ps1 and Seats.ps1
. (Join-Path $PSScriptRoot 'Desks-Model.ps1')

$script:StPathCmp = $(if (Test-ClipIsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal })      # folder names: as the machine's own file system compares them
# A file's path under the recordings folder, with forward slashes (what /media/clip?path= takes); $null when it is not under it. The server's Get-RelPath, kept
# here so the model answers the same outside the server.
function Get-StRelPath([string]$Full) {
    if (-not $Full) { return $null }
    $sep = [IO.Path]::DirectorySeparatorChar
    $rootFull = [IO.Path]::GetFullPath((Get-RecordingFolder)).TrimEnd($sep) + $sep
    if (-not $Full.StartsWith($rootFull, $script:StPathCmp)) { return $null }
    return ($Full.Substring($rootFull.Length) -replace '\\', '/')
}

$script:StInv = [Globalization.CultureInfo]::InvariantCulture
$script:StSeatsBack = @('story', 'editor', 'designer', 'sound', 'gate')
# FROM Clip-Stages.ps1:90 (the five seats a clip can be sent back to, and the hint beside each)
$script:StSendHints = [ordered]@{ story = 'a different clip, the headline'; editor = 'start, end, what is out'; designer = 'headline, captions, cover'; sound = 'level it again'; gate = 'check it again' }
$script:StWhoWord = @{ 'measured' = 'Measured'; 'the rules' = 'The rules'; 'the AI' = 'The AI'; 'you' = 'You' }

# ---------- the words a page shows ----------
# The engine writes today's words itself (Stages.ps1, Seats.ps1, Send-Back.ps1: the audit of 11-28). A line READ from a record an older version wrote still
# carries the old words, and is shown through Stages.ps1's ConvertTo-StageShownWords (no middle dots, no slogans, no "quiet point", L1 L8 L10 L11 short).
function ConvertTo-StWords([string]$s) { return (ConvertTo-StageShownWords $s) }
function W([string]$s) { return (ConvertTo-StWords $s) }

# ---------- which recording ----------
# FROM Clip-Stages.ps1:447-451 (the recordings that have clips or moments on record, newest first)
function Get-StRecordings {
    $root = Get-HighlightsRoot
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    $dirs = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'Posted' -and ((Test-Path -LiteralPath (Join-Path $_.FullName 'clips.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'moments.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'story.json'))) })
    if (Test-ClipIsWindows) { return @($dirs | Sort-Object Name -Descending | ForEach-Object { $_.FullName }) }
    # M24d: off Windows newest first by the recording's own time (Common.ps1 Get-ClipRecFileTimes: its film, by the folder's name), else, when the film is gone,
    # the folder's own time; the same time by name (Get-ClipNewestFirst). Index 0 is still the newest (Resolve-StRec, the crumb).
    $stTimes = Get-ClipRecFileTimes
    return @(Get-ClipNewestFirst $dirs { param($sd) $st = [DateTime]::MinValue; if ($stTimes.TryGetValue($sd.Name, [ref]$st)) { $st } else { $sd.LastWriteTimeUtc } } { param($sd) $sd.Name } | ForEach-Object { $_.FullName })
}
# A recording named by the page: only a folder name that Get-StRecordings lists (never a path the browser sent). '' takes the newest.
function Resolve-StRec([string]$Name) {
    $all = @(Get-StRecordings); if (-not $all.Count) { return $null }
    if (-not $Name) { return [pscustomobject]@{ Dir = $all[0]; Index = 0; All = $all } }
    for ($i = 0; $i -lt $all.Count; $i++) { if ([string]::Equals((Split-Path $all[$i] -Leaf), $Name, $script:StPathCmp)) { return [pscustomobject]@{ Dir = $all[$i]; Index = $i; All = $all } } }
    return $null
}
function Get-StClip($d, [string]$Base) { if (-not $Base) { return $null }; return ($d.Clips | Where-Object { [string]$_.Clip -ceq $Base } | Select-Object -First 1) }
function Get-StFile($clip) { return ($clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1) }

# ---------- small words ----------
function Format-StLen([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }      # FROM Clip-Stages.ps1:387 (Fmt)
function Get-StTimeWord([string]$at, [switch]$Day) {      # FROM Clip-Stages.ps1:388-391
    if (-not $at) { return '' }
    try { $d = [DateTime]::Parse($at, $script:StInv); return $(if ($Day) { $d.ToString('ddd d MMM, ', $script:StInv) } else { '' }) + $d.ToString('h:mm tt', $script:StInv).ToLower() } catch { return '' }
}
# The clip's time in the recording as m:ss (AUDIT 20): its name carries 0-09-47, the engine writes "0:09:47".
function Get-StAt([string]$at) { if ($at -match '^0*(\d+):(\d\d):(\d\d)$') { $h = [int]$Matches[1]; if ($h -gt 0) { return "${h}:$($Matches[2]):$($Matches[3])" }; return "$([int]$Matches[2]):$($Matches[3])" }; return $at }
function Get-StSongTitle($clip) { if ($clip.Song -and [string]$clip.Song.title) { return ([string]$clip.Song.title).Trim() }; return '' }
# AUDIT 7 (no filler where a name belongs): today's "Clip 3 (no headline yet)" (Clip-Stages.ps1:412) becomes the song's name and the time in the recording;
# the missing headline is said once, in the grey line under it (NoHeadline).
function Get-StClipName($clip) {
    $n = Get-ClipShownName $clip ([string]$clip.Clip) -WithTime; if ($n) { return $n }      # the engine's one rule: the headline, else the song and its time, else its place in the recording
    return "Clip $($clip.Rank)"
}
# FROM Clip-Stages.ps1:413-417 (the grey line under a clip: length, song, artist), with commas for the dots (AUDIT 6)
function Get-StSubLine($clip) {
    $bits = @(); if ($clip.Length -gt 0) { $bits += (Format-StLen $clip.Length) }
    if ($clip.Song -and [string]$clip.Song.title) { $bits += [string]$clip.Song.title; if ([string]$clip.Song.artist) { $bits += [string]$clip.Song.artist } } elseif ($clip.At) { $bits += "at $(Get-StAt $clip.At) of the recording" }
    return ($bits -join ', ')
}
# FROM Clip-Stages.ps1:393 (Post waits for your yes: drawn as ready, not as a fault)
function Get-StDraw([string]$id, [string]$state) { if ($id -eq 'post' -and $state -eq 'needs you') { return 'ready' }; return $state }
# FROM Clip-Stages.ps1:35-45 (the word of each state)
function Get-StStateWord([string]$state) {
    switch ($state) { 'done' { 'Done' } 'needs you' { 'Needs you' } 'ready' { 'Ready' } 'held' { 'Held' } 'to do again' { 'To do again' } 'not used' { 'Not used' } default { 'Not done yet' } }
}
function Get-StWho([string]$who) { if ($script:StWhoWord.ContainsKey($who)) { return [string]$script:StWhoWord[$who] }; return $who }

# AUDIT 15 (item 27): "ready to post" (only what he saved with Ready to post: Get-ReadyToPostClips) and "ready to watch" (passed Check, Look not needing him)
# are the engine's own: Get-RecordingStages' ReadyToPost and ReadyToWatch. The page never works them out again.

# ---------- where a clip is now ----------
# FROM Clip-Stages.ps1:419-427 (Get-ClipWhere) and 508 (who has it now, Seats.ps1 Get-CrewNow), with AUDIT 15 (ready to watch) and AUDIT 3 (the list's
# states are grey: red is only the rail's stopped stage and the Needs you count, so no Kind here makes the page red).
function Get-StWhere($clip) {
    if ($clip.Now) { $h = [string]$clip.Now.Head; return [pscustomobject]@{ Head = (W $h); Sub = (W ([string]$clip.Now.Sub)); Needs = ([string]$clip.Now.Kind -in 'bad', 'wait') } }
    $id = [string]$clip.Stage; $stg = $clip.Stages.$id; $state = [string]$stg.state; $title = Get-StageTitle $id
    if ($id -eq 'post' -and $state -eq 'done') { return [pscustomobject]@{ Head = 'Saved to post'; Sub = 'It is on the Post page.'; Needs = $false } }
    if ($id -eq 'post' -and $state -eq 'needs you') { return [pscustomobject]@{ Head = 'Ready to watch'; Sub = (W ([string]$clip.Stages.check.line)); Needs = $false } }
    if ($state -eq 'needs you') { return [pscustomobject]@{ Head = $(if ($id -eq 'check') { 'Stopped at Check' } else { "Needs you at $title" }); Sub = (W ([string]$stg.line)); Needs = $true } }
    if ($state -eq 'to do again') { return [pscustomobject]@{ Head = "Sent back to $title"; Sub = (W ([string]$stg.line)); Needs = $false } }
    if ($state -eq 'held') { return [pscustomobject]@{ Head = "Held at $title"; Sub = (W ([string]$stg.line)); Needs = $false } }
    return [pscustomobject]@{ Head = "Waiting for $title"; Sub = (W ([string]$stg.line)); Needs = $false }
}
# FROM Clip-Stages.ps1:474-478
function Get-StChecksLine($clip) {
    $s = Get-ClipChecksSummary $clip
    if (-not $s.Total) { return [pscustomobject]@{ Text = 'Not checked yet'; Pass = 0; Total = 0 } }
    return [pscustomobject]@{ Text = "$($s.Pass) of $($s.Total) checks passed"; Pass = $s.Pass; Total = $s.Total }
}
function Get-StDotIds { return @('story', 'cut', 'look', 'sound', 'check', 'post') }      # FROM Clip-Stages.ps1:92

# FROM Clip-Stages.ps1:480-505 (what opens under a clip's line: each stage's seat and line, and each finished version's checks)
function Get-StRowDetail($clip, $w) {
    $st = @(foreach ($id in (Get-StDotIds)) { $s = $clip.Stages.$id; [ordered]@{ Id = $id; Seat = (Get-CrewSeatName (Get-CrewSeatOfStage $id)); State = (Get-StDraw $id ([string]$s.state)); Line = (W ([string]$s.line)) } })
    $vers = @()
    foreach ($lay in @(@($clip.Made) + @(Get-StageLayouts $clip.Meta) | Select-Object -Unique)) {
        $ck = $clip.Meta."check_$lay"; if (-not $ck) { continue }
        $all = @(Get-StageList2 $ck.checks); $pass = @($all | Where-Object { [string]$_.result -eq 'pass' }).Count; $bad = @($all | Where-Object { [string]$_.result -ne 'pass' })
        $said = "$pass of $($all.Count) checks passed"; if ($bad.Count) { $said += '. Not passed: ' + ((@($bad | ForEach-Object { [string]$_.name }) -join ', ')) }
        $vers += [ordered]@{ Label = (Get-StageLayoutLabel $lay); Said = $said }
    }
    return [ordered]@{ Sub = $w.Sub; Stages = $st; Versions = @($vers); HasChecks = [bool]((Get-StChecksLine $clip).Total) }
}
# FROM Clip-Stages.ps1:532-535 and 549
function Get-StHeldTitle($h) {
    $kind = switch ([string]$h.kind) { 'during' { 'while the song plays' } 'after' { 'after the song' } 'pause' { 'where the song was stopped' } 'talk' { 'talk on its own' } default { [string]$h.kind } }
    return "A possible clip at $([string]$h.clock)$(if ($kind) { ", $kind" })"
}
function Get-StWaitTitle($w) { if ($w.Title) { return [string]$w.Title }; if ($w.Song -and [string]$w.Song.title) { return "The reaction to `"$([string]$w.Song.title)`", at $($w.Clock)" }; return "A clip at $($w.Clock)" }

# ---------- the rail ----------
# FROM Clip-Stages.ps1:460-472 and Seat-Desk.ps1:28-41 (each stage: its seat, who sat there, its two lines), with AUDIT 14 and 15 on the Check and Post lines.
function Get-StRail($d, [int]$readyPost) {
    $out = @()
    foreach ($s in @(Get-StageList)) {
        $id = [string]$s.id; $r = $d.Rail.$id; $seat = Get-CrewSeatOfStage $id
        $head = [string]$r.head; $sub = [string]$r.sub; $state = [string]$r.state
        if ($id -eq 'post' -and $sub -notmatch 'ready to post') { $sub = "$sub, $readyPost ready to post" }      # the head ("N ready to watch") is the engine's own
        $who = @($d.Clips | ForEach-Object { if ($_.Seats) { [string]$_.Seats.$seat.by } } | Where-Object { $_ } | Select-Object -Unique)
        if (-not $who.Count) { $who = @((Get-CrewSeatWorker $seat).By) }
        if ($seat -eq 'story' -and $d.IsWaiting) { $who = @($(if ($d.DecidedBy -cmatch 'AI') { 'the AI' } else { 'the rules' })) }
        $chips = @(foreach ($x in ($script:StageWhos | Where-Object { $who -contains $_ })) { Get-StWho $x })
        $set = Get-CrewSeat $seat; $extra = ''
        if ($set.who -eq 'you' -and $who -notcontains 'you') { $extra = 'Yours next run' } elseif ($set.wait -and $seat -ne 'poster') { $extra = 'Waits for you' }
        $out += [ordered]@{ Id = $id; Number = [int]$s.number; Title = [string]$s.title; Seat = $seat; SeatName = (Get-CrewSeatName $seat); State = (Get-StDraw $id $state); Word = (Get-StStateWord (Get-StDraw $id $state))
            Head = (W $head); Sub = (W $sub); Does = (W ([string]$s.does)); Whos = @($chips); Extra = $extra }
    }
    return $out
}

# ---------- what needs you ----------
# FROM Clip-Stages.ps1:582-597 (one short line per thing, and the whole reason under it)
function Get-StNeedShort($n, $d) {
    $cl = Get-StClip $d ([string]$n.Clip)
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'check' -and $cl) { $s = Get-ClipStoppedShort $cl; if ($s) { return $s } }
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'look') { return 'Needs a headline' }
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'sound') { return 'Not at the level' }
    if ($n.Kind -eq 'stopped') { return 'The check stopped it' }
    return ([string]$n.Head).TrimEnd('.')
}
function Get-StNeedReason($n, $d) {
    $tx = [string]$n.Text      # the clip is named by the engine (AUDIT 7: the headline, else the song and the time)
    $bits = @((W $tx))
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'check') { $cl = Get-StClip $d ([string]$n.Clip); if ($cl) { foreach ($k in @(Get-ClipStoppedChecks $cl)) { $bits += "$($k.Name): $(if ($k.Said) { W $k.Said } else { 'could not be checked' })" } } }
    return (@($bits | Select-Object -Unique) -join "`n")
}
# FROM Clip-Stages.ps1:598-637 (Show-Needs), with AUDIT 3: a stopped clip gets ONE button, "Open clip", where today's "Send it back" and "See how it was made"
# both called Show-ClipByName (Clip-Stages.ps1:631-632); and AUDIT 15: the ready item counts only clips ready to watch.
function Get-StNeeds($d, $readyWatch) {
    $items = @()
    foreach ($n in @($d.Needs)) {
        $cl = Get-StClip $d ([string]$n.Clip)
        if ($n.Kind -eq 'ready') {
            if (-not @($readyWatch).Count) { continue }
            $first = @($readyWatch)[0]; $f = Get-StFile $first
            $items += [ordered]@{ Key = "ready||post"; Kind = 'ready'; Short = "$(Get-StagePlural @($readyWatch).Count 'clip') ready to watch"; Clip = ''; Reason = 'Watch it in the Library, under Finished, then press Ready to post, or leave it.'
                Button = [ordered]@{ Text = 'Watch in the Library'; Do = 'made'; Clip = [string]$first.Clip; Rel = $(if ($f) { Get-StRelPath $f.FullName } else { '' }); Tip = 'Opens the Library on Finished, with this clip first.' } }
            continue
        }
        $btn = $null
        if ($n.Kind -eq 'story') { $btn = [ordered]@{ Text = 'Open the desk'; Do = 'desk'; Stage = 'story'; Tip = 'Opens the Story writer''s desk below.' } }
        elseif ($n.Kind -eq 'seat') { $btn = [ordered]@{ Text = 'Open the desk'; Do = 'desk'; Stage = [string]$n.Stage; Clip = $(if ($d.CrewWait.Dirty.Count -and -not $d.CrewWait.Seat) { [string]$d.CrewWait.Dirty[0] } else { '' }); Tip = 'Opens this job''s desk below.' } }
        else { $btn = [ordered]@{ Text = 'Open clip'; Do = 'clip'; Clip = [string]$n.Clip; Tip = 'Opens the clip: how it was made, and where to send it back with a note or pass it anyway.' } }
        $items += [ordered]@{ Key = "$($n.Kind)|$($n.Clip)|$($n.Stage)"; Kind = [string]$n.Kind; Short = (Get-StNeedShort $n $d); Clip = $(if ($n.Kind -eq 'stopped' -and $cl) { Get-StClipName $cl } else { '' }); Reason = (Get-StNeedReason $n $d); Button = $btn }
    }
    return @($items)
}

# ---------- the one main button ----------
# FROM Clip-Stages.ps1:917-928 (the next thing to do), with "ready" as ready to watch (AUDIT 15). Do: rest | handon | clip | made | review | home.
function Get-StMain($d, $readyWatch) {
    $stopped = @($d.Needs | Where-Object { $_.Kind -eq 'stopped' }) | Select-Object -First 1
    $cw = $d.CrewWait
    if ($d.IsWaiting) { return [ordered]@{ Text = 'Hand on to the Editor'; Do = 'rest'; Tip = 'You are done at the Story writer''s desk: the clips are cut in your order, with your headlines, and go on down the line.' } }
    if ($cw.Seat -or $cw.Dirty.Count) { $to = $(if ($cw.Seat) { Get-CrewNextSeat $cw.Seat } else { 'designer' }); return [ordered]@{ Text = "Hand on to $(Get-CrewThe $to)"; Do = 'handon'; Tip = 'You are done at this desk: the clips move on down the line. A clip that passes the Designer is made, which takes a few minutes.' } }
    if ($stopped) { return [ordered]@{ Text = 'See what needs you'; Do = 'clip'; Clip = [string]$stopped.Clip; Tip = 'Opens the first clip that needs you.' } }
    if (@($readyWatch).Count) { $f = Get-StFile @($readyWatch)[0]; return [ordered]@{ Text = 'Watch in the Library'; Do = 'made'; Clip = [string]@($readyWatch)[0].Clip; Rel = $(if ($f) { Get-StRelPath $f.FullName } else { '' }); Tip = 'Opens the Library on Finished, with this clip first.' } }
    if ($d.Clips.Count) { return [ordered]@{ Text = 'Open Found clips'; Do = 'review'; Tip = 'The clips found in this recording.' } }
    return [ordered]@{ Text = 'Go to Recordings'; Do = 'home'; Tip = 'Your recordings, where Find clips is pressed.' }
}

# ---------- the clips list ----------
# FROM Clip-Stages.ps1:506-574 (the waiting moments, the clips, the held-back moments), with AUDIT 7 (names), 13 (no chevrons: the page draws a caret on the
# open row only) and 3 (the states in grey).
# E2 (11-30): each row also says the one stage it stands at (Stage, one of the seven) and whether it needs him there (NeedsYou). A waiting moment and a
# held-back moment stand at story; a clip at Get-StClipStation's stage.
function Get-StRows($d) {
    $rows = @()
    foreach ($w in @($d.Waiting)) {
        $rows += [ordered]@{ Kind = 'wait'; Key = "wait:$($w.Rank)"; Name = (Get-StWaitTitle $w); Where = $(if ($w.HeldByYou) { 'Held back by you' } else { 'Waiting for you, at the Story writer' })
            Tip = "$(Format-StLen $w.Length), picked and not cut yet. $(if ($w.HeldByYou) { 'It will not be cut.' } else { 'It is cut when you say so.' })"; Stage = 'story'; NeedsYou = (-not $w.HeldByYou); Counted = (-not $w.HeldByYou); Short = (Get-StRowShort $d "wait:$($w.Rank)" 'story' (-not $w.HeldByYou))
            Reason = (Get-StRowReason $d "wait:$($w.Rank)" 'story' (-not $w.HeldByYou)) }
    }
    foreach ($cl in @($d.Clips)) {
        $w = Get-StWhere $cl; $ck = Get-StChecksLine $cl; $f = Get-StFile $cl
        $rows += [ordered]@{ Kind = 'clip'; Key = [string]$cl.Clip; Name = (Get-StClipName $cl); NoHeadline = (-not $cl.Title); Sub = (Get-StSubLine $cl); Where = $w.Head; WhereTip = $w.Sub; Checks = $ck.Text
            Still = $(if ($f) { Get-StRelPath $f.FullName } else { '' }); Detail = (Get-StRowDetail $cl $w); Stage = (Get-StClipStation $cl); NeedsYou = [bool]$w.Needs
            Counted = ([bool]$w.Needs -or [string]$cl.Stages.post.state -ne 'done'); Short = (Get-StRowShort $d ([string]$cl.Clip) (Get-StClipStation $cl) ([bool]$w.Needs))
            Reason = (Get-StRowReason $d ([string]$cl.Clip) (Get-StClipStation $cl) ([bool]$w.Needs)) }
    }
    foreach ($h in @($d.Held)) {
        $keptYou = [bool]($h.PSObject.Properties['keep'] -and $h.keep)
        $rows += [ordered]@{ Kind = 'held'; Key = "held:$([string]$h.at)"; Name = (Get-StHeldTitle $h); Where = $(if ($keptYou) { 'Kept by you: to be cut' } else { "Held back by $(if ((Get-StageWho ([string]$h.decidedBy) -Choice) -eq 'you') { 'you' } else { 'the Story writer' })" })
            Tip = (W "$([string]$h.why) Not made into a clip, nominated by $([string]$h.nominatedBy)."); Stage = 'story'; NeedsYou = $false; Counted = $false; Short = ''; Reason = '' }
    }
    return @($rows)
}
# The reason a row is in a section's panel (AMBER 12-01 3:16 am): the short line today's Needs-you list shows for it, Get-StNeedShort's own result for the same
# Needs entry. Only a row that needs him has one. The entry is matched (1) by the row's clip and the stage it stands at (a 'stopped' entry: Clip and Stage, Stages.ps1:669),
# so a clip stopped at two stages gives the reason of the stage it stands at (Get-StClipStation: the engine's first, e.g. look before check), never both; else (2) by an
# entry with no clip at that stage (Story waiting, Stages.ps1:665; a desk waiting, :674): a waiting moment, or a clip waiting at a desk. 'ready' is never a reason
# (a ready clip does not need him). No entry: '' (no line).
function Get-StRowNeed($d, [string]$Key, [string]$Stage, [bool]$NeedsYou) {
    if (-not $NeedsYou) { return $null }
    $n = @($d.Needs | Where-Object { [string]$_.Kind -ne 'ready' -and [string]$_.Clip -ceq $Key -and [string]$_.Stage -eq $Stage })[0]
    if (-not $n) { $n = @($d.Needs | Where-Object { [string]$_.Kind -in 'story', 'seat' -and -not [string]$_.Clip -and [string]$_.Stage -eq $Stage })[0] }
    return $n
}
function Get-StRowShort($d, [string]$Key, [string]$Stage, [bool]$NeedsYou) {
    $n = Get-StRowNeed $d $Key $Stage $NeedsYou
    if ($n) { return (Get-StNeedShort $n $d) }
    return ''
}
# The whole reason (AMBER 12-01 5:56 am, ruling 4): the Needs-you list's full reason for the same entry the row's Short comes from (Get-StRowNeed, the one match),
# in Get-StNeedReason's own words (lines joined by a line break, as the list split them). No entry: '' (no reason).
function Get-StRowReason($d, [string]$Key, [string]$Stage, [bool]$NeedsYou) {
    $n = Get-StRowNeed $d $Key $Stage $NeedsYou
    if ($n) { return (Get-StNeedReason $n $d) }
    return ''
}
# E2: the one stage a clip stands at. The engine's own (Stages.ps1 Get-ClipStageRecord: the first stage not done or not used, else post; the desk's stage while
# it waits at a desk), except that a clip whose Post is done (saved to post) or needs you (ready to watch) stands at post: otherwise a ready-to-watch clip
# whose Sound has no level on record would stand at sound. A clip waiting at a desk has Post held, so the desk's stage stands.
# 0c (12-01): a clip that needs him at a desk (the row's own test, Get-StWhere's Needs) stands at that desk's stage (the engine's), saved to post or not: needs him wins.
function Get-StClipStation($cl) {
    if ((Get-StWhere $cl).Needs) { return [string]$cl.Stage }
    if ([string]$cl.Stages.post.state -in 'done', 'needs you') { return 'post' }
    return [string]$cl.Stage
}
# E2: the seven stations, in Get-StageList's order, from the rows (one place per clip, one count): Count = the clips standing there that are not yet saved to
# post, and the waiting moments he has not held back (a held-back moment, waiting or kept by the Story writer, is in no count); Needs = those of them that need
# him. State: not-used | needs-you | waiting | done | empty (no 'working': nothing here reads the running jobs). Look and Number (AMBER 11-30): red with the
# Needs, else lit with the Count, else dark with no number; Understand never carries a number (lit while the recording is not understood yet, else dark).
# E2b (AMBER 11-30 9:55 pm): the floor points where the gold button points. Get-StGoldStation is the station whose desk the gold button hands on from, read in
# Get-StMain's own order: waiting after Story (Do 'rest') -> story; a run stopped at a seat of his (Do 'handon') -> that seat's stage (Seats.ps1:33,236); only
# clips he changed at a desk (Do 'handon', no seat) -> cut, where the engine files them and its desk button opens (Stages.ps1:675, Stages-Model.ps1:187).
# Any other gold action (clip, made, review, home) belongs to no station. That station is Gold, and red even with nothing counted there: then with no number.
function Get-StGoldStation($d) {
    $cw = $d.CrewWait
    if ($d.IsWaiting) { return 'story' }
    if ($cw.Seat) { return (Get-CrewStageOfSeat ([string]$cw.Seat)) }
    if (@($cw.Dirty).Count) { return 'cut' }
    return ''
}
function Get-StStations($d, $rows) {
    $gold = Get-StGoldStation $d
    # the rows counted (Get-StRows' Counted, the one filter: the panel lists the same rows): a clip not saved to post, or one that needs him (0c, 12-01: needs him wins);
    # a waiting moment he has not held back; never a held-back moment
    $in = @($rows | Where-Object { $_.Counted })
    $out = @()
    foreach ($s in @(Get-StageList)) {
        $id = [string]$s.id; $rail = [string]$d.Rail.$id.state
        $here = @($in | Where-Object { $_.Stage -eq $id }); $count = $here.Count; $need = @($here | Where-Object { $_.NeedsYou }).Count
        $state = $(if ($rail -eq 'not used') { 'not-used' } elseif ($need) { 'needs-you' } elseif ($count) { 'waiting' } elseif ($rail -eq 'done') { 'done' } else { 'empty' })
        $look = 'dark'; $num = $null
        if ($id -eq 'understand') { if ($rail -notin 'done', 'not used') { $look = 'lit' } }
        elseif ($need) { $look = 'red'; $num = $need }
        elseif ($count) { $look = 'lit'; $num = $count }
        $isGold = ($id -eq $gold -and $id -ne 'understand')
        if ($isGold -and $look -ne 'red') { $look = 'red'; $num = $(if ($need -gt 0) { $need } else { $null }); $state = 'needs-you' }
        $out += [ordered]@{ Key = $id; Name = (Get-StageTitle $id); Count = $count; Needs = $need; State = $state; Look = $look; Number = $num; Gold = [bool]$isGold }
    }
    return @($out)
}

# FROM Seat-Desk.ps1:82-88 (which clip a per-clip desk shows: the asked one, else the first)
function Get-StDeskClip($d, [string]$Want) { if (-not $d.Clips.Count) { return $null }; $cl = Get-StClip $d $Want; if (-not $cl) { $cl = $d.Clips[0] }; return $cl }
# FROM Seat-Desk.ps1:19-24 (a recording clock typed by hand: "4:12", "4:12.5" or plain seconds)
function Read-StClock([string]$t) {
    $t = ([string]$t).Trim() -replace ',', '.'; $v = 0.0
    if ($t -match '^(\d+):(\d{1,2}(?:\.\d+)?)$') { return ([double]$Matches[1] * 60 + [double]::Parse($Matches[2], $script:StInv)) }
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, $script:StInv, [ref]$v)) { return $v }
    return $null
}
function Get-StClockTenth([double]$s) { $m = [int][Math]::Floor($s / 60); return ('{0}:{1}' -f $m, ($s - 60 * $m).ToString('00.0', $script:StInv)) }      # FROM Seat-Desk.ps1:25

# FROM Clip-Stages.ps1:651-671 (Add-ClipBlock: one clip's part in a stage, as one line that opens to each thing the stage did, with who decided)
function Get-StBlock($clip, [string]$id) {
    $stg = $clip.Stages.$id; $draw = Get-StDraw $id ([string]$stg.state)
    $lines = @(foreach ($h in @($clip.History | Where-Object { [string]$_.stage -eq $id })) {
        $chips = @((Get-StWho ([string]$h.who))); if ([string]$h.layout) { $chips += (Get-StageLayoutLabel ([string]$h.layout)) }; if ([int]$h.try -gt 1) { $chips += "try $([int]$h.try)" }
        [ordered]@{ Chips = @($chips); What = (W (Get-StLineWhat $h)); Why = (W ([string]$h.why)) } })
    return [ordered]@{ T = 'block'; Key = "$id|$($clip.Clip)"; Title = (Get-StClipName $clip); Line = (W ([string]$stg.line)); State = $draw; Lines = @($lines) }
}
# FROM Clip-Stages.ps1:437-441 (a history line's words, without the version's name when a chip names it)
function Get-StLineWhat($h) {
    $what = [string]$h.what
    if ([string]$h.layout) { $lab = (Get-StageLayoutLabel ([string]$h.layout)) + ': '; if ($what.StartsWith($lab)) { $what = $what.Substring($lab.Length); if ($what) { $what = $what.Substring(0, 1).ToUpper() + $what.Substring(1) } } }
    return $what
}

# The desk of the stage picked on the rail: FROM Clip-Stages.ps1:873-896 (Show-Stage) and Seat-Desk.ps1:350-364 (Show-Desk), 264-272 (the clip picker),
# 325-343 (the plan, its rules, what holds). AUDIT 3: no "Needs you" chip by the desk's name; AUDIT 6: commas for dots; AUDIT 19: the picker's "1." numbers go.
function Get-StDesk($d, [string]$id, [string]$deskWant) {
    if ($script:StageOrder -notcontains $id) { $id = 'story' }
    $s = @(Get-StageList) | Where-Object { $_.id -eq $id }; $r = $d.Rail.$id; $seat = Get-CrewSeatOfStage $id; $set = Get-CrewSeat $seat; $wk = Get-CrewSeatWorker $seat $set
    $cl = Get-StDeskClip $d $deskWant
    $says = [string]$wk.Says; $wait = $d.CrewWait
    if ($wait -and $wait.Seat -eq $seat) { $says = "Waiting for you at this desk$(if ($seat -eq 'story') { ': nothing is cut until you hand on' } elseif ($seat -in 'editor', 'designer') { ': the clips are cut and nothing is made until you hand on' } else { ': nothing goes on to Post until you hand on' }). " + $says }
    $sub = [string]$r.sub; if ($sub) { $sub = $sub.Substring(0, 1).ToUpper() + $sub.Substring(1) }
    $body = switch ($id) {
        'understand' { Get-StUnderstandBody $d }
        'story' { Get-StStoryBody $d $null $deskWant }
        'cut' { Get-StEditorBody $d $deskWant }
        'look' { Get-StDesignerBody $d $deskWant }
        'check' { Get-StCheckBody $d }
        default { $x = @(); if (-not $d.Clips.Count) { $x += [ordered]@{ T = 'line'; Text = 'No clip has reached this stage.' } }; foreach ($c in @($d.Clips)) { $x += Get-StBlock $c $id }; $x }
    }
    $pick = @(); if ($id -notin 'understand', 'story', 'check' -and $d.Clips.Count -ge 2) { $pick = @(foreach ($c in @($d.Clips)) { [ordered]@{ Clip = [string]$c.Clip; Text = (Get-StClipName $c); Full = (Get-StClipName $c); On = [bool]($cl -and $c.Clip -eq $cl.Clip) } }) }
    $wrote = switch ($id) { 'story' { "$($d.Clips.Count + @($d.Waiting).Count) kept, $(@($d.Held).Count) held back" } 'understand' { $(if ($d.Understood) { "$($d.Understood.SongCount) song(s)" } else { '' }) } default { Get-StagePlural $d.Clips.Count 'clip' } }
    $sends = $wk.Sends
    return [ordered]@{
        Stage = $id; Seat = $seat; Title = [string]$set.name; Number = [int]$set.number
        Scope = "Job $($set.number) of 7, $(Get-StageTitle $id): $([string]$set.job)"
        Who = [ordered]@{ May = @($set.may); Value = [string]$set.who; Lock = [string]$set.lock }
        Says = (W $says); SaysDim = [bool]$wk.NotBuilt
        Did = (W "$([string]$r.head). $sub."); Wrote = $wrote; Clip = $(if ($cl) { [string]$cl.Clip } else { '' }); Pick = @($pick); Body = @($body)
        How = [ordered]@{
            BriefIs = $(if ($set.briefIs -eq 'yours') { 'Your version' } else { 'The app''s plan' }); BriefUse = (W "$($set.briefWords) words. $(Get-CrewBriefUse $seat $set)"); Brief = [string]$set.brief
            Rules = @($set.rules | ForEach-Object { [string]$_ }); RulesNone = $(if ($seat -eq 'ops') { 'The app takes no rules of yours: its limits are in Settings.' } else { 'None yet. A note you write can be made a rule for this job alone.' }); CanRule = ($seat -ne 'ops')
            Holds = @($set.holds | ForEach-Object { W ([string]$_) })
            Given = @(Get-StGiven $seat $d $cl); Sent = $(if ($sends) { 'Sends off this PC: ' + ((([string]$set.leaves) -replace '\.$', '').ToLower()) } else { 'Nothing leaves this PC' })
            Knows = (W ('How it knows: ' + [string]$r.knows + $(if ($s.scope -eq 'recording') { ' It works on the whole recording.' } else { ' It works on one clip at a time.' })))
            Note = (Get-StNote $seat $cl)
            Does = (W ([string]$s.does)); Refuses = (W ([string]$s.refuses)); NotYet = (W ([string]$s.notYet))
            Passed = @(Get-StNotesPassed $d); PassedNone = 'Nobody has left a note for the next job yet.'; PassedNoneTip = 'A note is only ever what a job really recorded: nothing is written to fill the space.'
            Run = (Get-StThisRun $d)
        }
    }
}

# ---------- the recording, whole ----------
function Get-StPage([string]$RecName, [string]$Stage, [string]$DeskClip) {
    $r = Resolve-StRec $RecName
    if (-not $r) {
        if ($RecName -and @(Get-StRecordings).Count) { return $null }
        return [ordered]@{ Empty = $true; EmptyLine = 'No stages yet. Press Find clips on a recording.'; EmptyTip = 'On Recordings, pick a recording and press Find clips. Its clips then appear here, stage by stage: what each stage did, and what is waiting for you.'; Count = 0 }
    }
    $d = Get-RecordingStages $r.Dir; $name = Split-Path $r.Dir -Leaf
    $rw = @($d.ReadyToWatch); $rp = [int]$d.ReadyToPost
    # FROM Clip-Stages.ps1:911-916 (the title, the crumb and the short line; AUDIT 6 and 13: "Stages: your newest recording", commas for dots)
    $whenText = if ($d.When) { $d.When.ToString('dddd d MMMM, ', $script:StInv) + $d.When.ToString('h:mm tt', $script:StInv).ToLower() } else { 'A recording' }
    $mins = 0; if ($d.Understood -and $d.Understood.Seconds -gt 0) { $mins = [int][Math]::Max(1, [Math]::Round($d.Understood.Seconds / 60.0)) }
    $subShort = (@($(if ($mins) { "$mins minute recording" }), $d.Kind, 'the same jobs for every clip') | Where-Object { $_ }) -join ', '
    $subFull = ((@($(if ($mins) { "$mins minute recording" }), $d.Kind, 'every clip goes down the same line of jobs, and each job leaves a note for the next') | Where-Object { $_ }) -join ', ') + '.'
    # FROM Clip-Stages.ps1:931 (which stage is shown first: the one waiting for you, else the first that needs you, else Story)
    $want = $Stage
    if ($script:StageOrder -notcontains $want) { $want = ''; if ($d.IsWaiting) { $want = 'story' } elseif ($d.CrewWait.Seat) { $want = Get-CrewStageOfSeat $d.CrewWait.Seat }; foreach ($id in 'check', 'sound', 'look') { if (-not $want -and [string]$d.Rail.$id.state -eq 'needs you') { $want = $id } }; if (-not $want) { $want = 'story' } }
    $needs = @(Get-StNeeds $d $rw)
    $act = @($needs | Where-Object { $_.Kind -ne 'ready' }).Count
    # FROM Clip-Stages.ps1:572-573 (the clips' heading, and the empty line)
    $head = "$(if ($d.IsWaiting) { "$(@($d.Waiting).Count) to cut, " })$(if ($d.IsWaiting) { Get-StagePlural $d.Clips.Count 'earlier clip' } else { Get-StagePlural $d.Clips.Count 'clip' })$(if (@($d.Held).Count) { ", $(@($d.Held).Count) held back" })"
    $rows = @(Get-StRows $d)
    return [ordered]@{
        Empty = $false; Count = $r.All.Count; Index = $r.Index
        Recs = @($r.All | ForEach-Object { Split-Path $_ -Leaf })
        Rec = [ordered]@{ Name = $name; Title = $whenText; Crumb = $(if ($r.Index -eq 0) { 'Stages: your newest recording' } else { 'Stages: an earlier recording' }); Sub = $subShort; SubTip = $subFull; Folder = $d.Dir; IsWaiting = [bool]$d.IsWaiting; HasRecording = [bool]$d.RecordingFile }
        Main = (Get-StMain $d $rw)
        Rail = @(Get-StRail $d $rp); Stage = $want
        ClipsHead = $head; Rows = $rows; Stations = @(Get-StStations $d $rows)
        ClipsEmpty = 'No clips from this recording yet.'; ClipsEmptyTip = 'Nothing was kept at Story. The reasons are under Story, below.'
        Needs = [ordered]@{ Count = $needs.Count; Act = $act; Items = @($needs); None = 'Nothing is waiting for you on this recording.' }
        ReadyToWatch = $rw.Count; ReadyToPost = $rp
        Desk = (Get-StDesk $d $want $DeskClip)
    }
}

# ---------- one clip: how it was made ----------
# FROM Clip-Stages.ps1:947-1009 (Show-Clip), 1036-1060 (Show-SendCard), 1017-1026 (the send-back seats) and Seat-Desk.ps1:385-406 (the rounds, the send-back card),
# with AUDIT 6, 7, 13 (no chevrons in the crumb), 14.
function Get-StClipPage([string]$RecName, [string]$Base) {
    $r = Resolve-StRec $RecName; if (-not $r) { return $null }
    $d = Get-RecordingStages $r.Dir; $clip = Get-StClip $d $Base; if (-not $clip) { return $null }
    $name = Split-Path $r.Dir -Leaf; $meta = $clip.Meta
    $whenText = if ($d.When) { $d.When.ToString('dddd d MMMM, ', $script:StInv) + $d.When.ToString('h:mm tt', $script:StInv).ToLower() } else { 'A recording' }
    $w = Get-StWhere $clip; $f = Get-StFile $clip
    $mini = @(foreach ($s in @(Get-StageList)) { $st = [string]$clip.Stages.($s.id).state; [ordered]@{ Id = [string]$s.id; Number = [int]$s.number; Seat = (Get-CrewSeatName (Get-CrewSeatOfStage $s.id)); State = (Get-StDraw $s.id $st); Now = ($s.id -eq $clip.Stage); Line = (W ([string]$clip.Stages.($s.id).line)) } })
    $vers = @(foreach ($lay in @($clip.Made)) { $ck = $meta."check_$lay"; (Get-StageLayoutLabel $lay) + $(if (-not $ck) { ': not checked' } elseif ([string]$ck.result -eq 'passed') { ': passed' } else { ': needs a look' }) })
    $vnote = if (@($clip.Made).Count -gt 1) { "$(@($clip.Made).Count) finished versions of this clip. Each was dressed, levelled and checked on its own." } elseif (@($clip.Made).Count) { 'One finished version.' } else { 'No finished version yet: it has been found and cut, nothing more.' }
    $rd = Get-CrewRounds $meta
    $rtext = if ($rd.Limit -le 0) { 'The app does not send a clip back by itself: the limit is 0, in Settings, under Who does what.' } elseif ($rd.Stopped) { "The app stopped it: $([string]$meta.seatStop.why) Every version is kept." } else { "The app has sent this clip back $($rd.ByApp) of $($rd.Limit) times. After $($rd.Limit) it waits for you." }
    if ($rd.ByYou) { $rtext += " You sent it back $(Get-StagePlural $rd.ByYou 'time')." }
    $said = @{ 'measured' = 'a fact read off the sound or the picture'; 'the rules' = 'a choice made by the plain rules'; 'the AI' = 'a choice the AI made'; 'you' = 'something you chose or wrote' }
    $legend = @(foreach ($who in $script:StageWhos) { $n = @($clip.History | Where-Object { [string]$_.who -eq $who }).Count; [ordered]@{ Who = (Get-StWho $who); N = $n; Text = "${n}: $($said[$who])" } })
    $hist = @($clip.History)
    $tl = @(foreach ($h in $hist) {
        $id = [string]$h.stage; $mark = [string]$h.mark
        $title = (Get-CrewSeatName (Get-CrewSeatOfStage $id)) + $(if ([int]$h.try -gt 1 -and [string]$h.key -notlike 'desk:*') { ', ' + (Get-CrewTryWord ([int]$h.try)) } else { '' })
        $chips = @((Get-StWho ([string]$h.who))); if ([string]$h.layout) { $chips += (Get-StageLayoutLabel ([string]$h.layout)) }
        if ($mark -eq 'stopped') { $chips += 'Stopped it' } elseif ($mark -eq 'sent back') { $chips += 'Sent it back' } elseif ($mark -eq 'passed') { $chips += 'Passed' }
        $back = $null
        if ($mark -eq 'sent back') {
            $n = 0; if ([string]$h.key -match '^ops:back:(\d+)$') { $n = [int]$Matches[1] }
            $sb = Get-CrewSendBacks $meta | Where-Object { [int]$_.n -eq $n } | Select-Object -First 1
            if ($sb) {
                $rows = @((New-StRow 'Sent by' $(switch ([string]$sb.by) { 'you' { 'You.' } 'the AI' { 'The check''s own read, by the AI.' } default { 'The measured check. No AI chose this.' } })))
                if ([string]$sb.reason) { $rows += New-StRow 'The reason' (Get-CrewSentence ([string]$sb.reason)) }
                if ([string]$sb.fix) { $rows += New-StRow 'What would fix it' ([string]$sb.fix) }
                if ([string]$sb.note) { $rows += New-StRow 'Your note' ('"' + [string]$sb.note + '"' + $(if ($sb.rule) { " Now a rule for $(Get-CrewThe ([string]$sb.seat))." } else { '' })) }
                $ag = @(Get-StageList2 $sb.again | ForEach-Object { [string]$_ -replace '^Gate$', 'Check' }); if ($ag.Count) { $rows += New-StRow 'Done again' ("$($ag -join ', '), after $(Get-CrewThe ([string]$sb.seat)).") }
                if ([string]$sb.said) { $rows += New-StRow 'What happened' ([string]$sb.said).Trim() '' $true }
                $back = [ordered]@{ Head = "Sent back to $(Get-CrewThe ([string]$sb.seat))"; Round = $(if ([int]$sb.round -gt 0) { "round $([int]$sb.round) of $([int]$sb.of)" } else { 'by you' }); Rows = @($rows) }
            }
        }
        [ordered]@{ Stage = $id; Title = $title; Chips = @($chips); Mark = $mark; Time = $(if ([string]$h.at) { Get-StTimeWord ([string]$h.at) } else { 'time not kept' }); TimeTip = (Get-StTimeWord ([string]$h.at) -Day); What = (W (Get-StLineWhat $h)); Why = (W ([string]$h.why)); Back = $back } })
    $now = @(foreach ($s in @(Get-StageList)) { $stg = $clip.Stages.($s.id); $draw = Get-StDraw $s.id ([string]$stg.state); [ordered]@{ Seat = (Get-CrewSeatName (Get-CrewSeatOfStage $s.id)); Word = (Get-StStateWord $draw).ToLower(); State = $draw; Line = (W ([string]$stg.line)) } })
    # the send-back card
    $stopped = ([string]$clip.Stages.check.state -eq 'needs you'); $t = Get-CrewSendBackTarget $meta
    $sb = $null; if ($meta.PSObject.Properties['sendBack']) { $sb = $meta.sendBack }
    $wantSeat = 'editor'; if ($stopped -and $t.Seat -and $script:StSeatsBack -contains [string]$t.Seat) { $wantSeat = [string]$t.Seat }
    $hint = if ($stopped -and $t.Kind -ne 'none') { W "The check stopped this clip ($(Get-StageLayoutLabel $t.Layout)). $(([string]$t.Reason).Trim()) $($t.Why) Send it back with a note, or pass it anyway: your call, written in its history." } else { 'Pick who should do its part again, and say what to change. The version there is now is set aside, never deleted. The AI is not called.' }
    $refused = @($clip.Made | Where-Object { -not (Get-ClipPostGate $meta $_).Ok })
    $last = ''; $lastBad = $false
    if ($sb -and [string]$sb.state -eq 'running') { $last = "Sent back to $(Get-CrewThe (Get-CrewSeatOfStage ([string]$sb.stage))) at $(Get-StTimeWord ([string]$sb.at)): being done again now, or it was stopped part-way. Send it back again if nothing changes." }
    elseif ($sb) { $with = ''; if ([string]$sb.note) { $with = ' with "' + ([string]$sb.note).Trim() + '"' }; $last = "Last time ($(Get-CrewTryWord ([int]$sb.try)), $(Get-StTimeWord ([string]$sb.at) -Day)): sent back to $(Get-CrewThe (Get-CrewSeatOfStage ([string]$sb.stage)))$with. " + ([string]$sb.said).Trim(); $lastBad = ([string]$sb.state -eq 'failed') }
    $seats = @(foreach ($k in $script:StSendHints.Keys) {
        $the = Get-CrewThe $k
        $help = if ($k -eq 'story') { 'The rules cannot pick a different clip or write a headline, and a send-back never calls the AI. Your note is kept for the Story writer and written in the history; nothing is made again. To change the headline or hold the clip back, use the Story writer''s desk.' } else { Get-SendBackHelp (Get-CrewStageOfSeat $k) }
        [ordered]@{ Id = $k; Name = (Get-CrewSeatName $k); Hint = [string]$script:StSendHints[$k]; Help = (W $help); NoteHead = "Your note to $the"; Rule = "Make this a rule for $the"; RuleNote = "Every clip's $(Get-CrewSeatName $k) gets it from now on. You can delete it on $the's desk."; Button = "Send back to $the" } })
    return [ordered]@{
        Rec = $name; RecTitle = $whenText; Clip = [string]$clip.Clip; Name = (Get-StClipName $clip); NoHeadline = (-not $clip.Title); Sub = (Get-StSubLine $clip)
        Where = "$(if ($clip.Length -gt 0) { (Format-StLen $clip.Length) + ', ' })$($w.Head)"; WhereTip = $w.Sub
        Mini = @($mini); Still = $(if ($f) { Get-StRelPath $f.FullName } else { '' }); Folder = $(if ($f) { $f.FullName } else { $d.Dir }); Versions = @($vers); VersionNote = $vnote
        Rounds = [ordered]@{ Limit = [int]$rd.Limit; ByApp = [int]$rd.ByApp; Text = (W $rtext); Stopped = [bool]$rd.Stopped }
        Legend = @($legend); Timeline = @($tl); TimelineNone = 'Nothing is on record for this clip.'
        TimelineNote = $(if (-not $clip.Kept -and $hist.Count) { 'This clip was made before the app kept a history, so these lines were worked out from its notes just now. Times are shown only where the notes kept one.' } else { '' })
        Now = @($now)
        Next = $(if (@($clip.Files).Count) { [ordered]@{ Text = 'Watch it in the Library'; Do = 'made'; Rel = $(if ($f) { Get-StRelPath $f.FullName } else { '' }) } } else { [ordered]@{ Text = 'Open Found clips'; Do = 'review' } })
        Send = [ordered]@{ Hint = $hint; Stopped = [bool]($stopped -and $t.Kind -ne 'none'); Seats = @($seats); Want = $wantSeat; Pass = [bool]($refused.Count -and [string]$clip.Stages.story.state -ne 'held' -and -not ($meta.PSObject.Properties['seatWait'] -and $meta.seatWait)); Last = $last; LastBad = $lastBad }
    }
}

# FROM Clip-Stages.ps1:452-457 (Get-DirSig: what changes when a clip is made, checked or saved)
function Get-StDirSig([string]$dir) {
    $bits = @()
    foreach ($n in 'clips.json', 'moments.json', 'understanding.json', 'story.json') { $p = Join-Path $dir $n; if ([IO.File]::Exists($p)) { $bits += "$n=$([IO.File]::GetLastWriteTimeUtc($p).Ticks)" } }
    $f = Join-Path $dir 'Formatted'; if ([IO.Directory]::Exists($f)) { $bits += (@(Get-ChildItem -LiteralPath $f -File -Filter '*.mp4' -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name)=$($_.LastWriteTimeUtc.Ticks)" }) -join ',') }
    return ($bits -join ';')
}

# FROM Clip-Stages.ps1:1106, 1112 (Open its folder: the recording's folder, or the clip's newest finished file shown in its folder). Through Platform.ps1's
# Show-ClipFile (the machine's own file window) when this engine has it; without it, it says so in plain words and names the folder. -DryRun opens nothing
# and says what would be shown (the tests). Returns @{ Ok; Said }.
function Show-StFolder([string]$Path, [bool]$Folder, [switch]$DryRun) {
    $where = $(if ($Folder) { $Path } else { Split-Path $Path -Parent })
    if (-not (Get-Command Show-ClipFile -ErrorAction SilentlyContinue)) { return @{ Ok = $false; Said = "Not available on this machine: opening a folder window. The folder is $where" } }
    if ($DryRun) { return @{ Ok = $true; Said = $(if ($Folder) { "Would open $where" } else { "Would show $(Split-Path $Path -Leaf) in $where" }) } }
    $r = $null; try { $r = $(if ($Folder) { Show-ClipFile -Path $Path -Folder } else { Show-ClipFile -Path $Path }) } catch { return @{ Ok = $false; Said = "The folder could not be opened: $($_.Exception.Message) The folder is $where" } }
    $ok = $false; $said = ''
    if ($r -is [hashtable]) { $ok = [bool]$r['ok']; $said = [string]$r['said'] } elseif ($r) { $ok = [bool]$r.ok; $said = [string]$r.said }
    if (-not $said) { $said = $(if ($ok) { "Opened $where" } else { "The folder could not be opened. The folder is $where" }) }
    return @{ Ok = $ok; Said = $said }
}
# FROM Clip-Stages.ps1:1082-1088 (Set-PassAnyway: each version the rule refuses gets your yes). Returns how many versions were passed.
function Set-StPassAnyway([string]$MetaFile, $Clip) {
    $base = [string]$Clip.Clip; $k = 0
    foreach ($lay in @($Clip.Made)) { if (-not (Get-ClipPostGate (Read-StageMeta $MetaFile $base) $lay).Ok) { [void](Set-ClipPostAnyway $MetaFile $base $lay); $k++ } }
    return $k
}
# FROM Clip-Stages.ps1:1061-1072 (Start-SendBack: the note goes in a file, the answer comes back in a result file). The two files are in the temp folder.
function New-StSendBackFiles([string]$Note) {
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clip-sendback-' + [Guid]::NewGuid().ToString('N') + '.json'); $nf = $res -replace '\.json$', '.txt'
    [IO.File]::WriteAllText($nf, $Note, (New-Object Text.UTF8Encoding($false)))
    return [pscustomobject]@{ Result = $res; NoteFile = $nf }
}
