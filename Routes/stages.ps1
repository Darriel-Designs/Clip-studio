# Routes for the Stages page (Web\pages\stages): one recording, the seven jobs every clip goes through (Understand, Story, Cut, Look, Sound, Check, Post), its clips,
# what needs you, the chosen job's desk, and one clip's history. Every word and number is the engine's: Stages.ps1 (Get-RecordingStages and the stage record),
# Seats.ps1 (the seats, their desks and send-backs) and Run-Wait.ps1 (a run that waits after Story), loaded below. Where today's WPF screen (Clip-Stages.ps1,
# Seat-Desk.ps1) worked a line out itself, that logic is copied here, each copy marked "# COPIED FROM <file>:<lines>", and changed only where the audit rules
# (data/ops/amber/ai-tells-audit-control-room-2026-11-28.md: rulings 3, 6, 7, 13, 14, 15, 16, 17), each change marked "AUDIT <ruling>".
#   GET  /api/stages?rec=<folder>&stage=<id>&desk=<clip>   the recording (newest when rec is empty), its rail, clips, needs, and the desk of one stage
#   GET  /api/stages/clip?rec=<folder>&clip=<clip>         one clip: how it was made, where it is now, the send-back card
#   GET  /api/stages/sig?rec=<folder>                       the recording's notes' signature (today's 3 s timer: Clip-Stages.ps1 Get-DirSig), so the page reloads when a clip changes
#   POST /api/stages/story-choice   { rec, clip, choice: held|kept }        Set-ClipStoryChoice (clips.json)
#   POST /api/stages/wait-choice    { rec, rank, choice: held|kept }        Set-StoryWaitingChoice (story.json, a run waiting after Story)
#   POST /api/stages/held-keep      { rec, at, keep }                       Set-StoryHeldKeep (story.json); keeping one after a run is the job keep-held
#   POST /api/stages/headline       { rec, clip, text }                     Set-CrewHeadline (clips.json)
#   POST /api/stages/wait-headline  { rec, rank, text }                     Set-StoryWaitingTitle (story.json)
#   POST /api/stages/move           { rec, clip, by: -1|1 }                 Move-CrewRank (clips.json 'rank')
#   POST /api/stages/wait-move      { rec, rank, by: -1|1 }                 Move-StoryWaiting (story.json)
#   POST /api/stages/cut            { rec, clip, act, index, from, to }     Edit-CrewCut (clips.json moment)
#   POST /api/stages/top            { rec, top: left|right }                Set-CrewTop (settings.json 'reactionTop', and the clips made the other way round)
#   POST /api/stages/seat-who       { seat, who: ai|rules|you }             Set-CrewSeatWho (the seats file)
#   POST /api/stages/rule-add       { seat, text }                          Add-CrewSeatRule (the seats file)
#   POST /api/stages/rule-remove    { seat, rule }                          Remove-CrewSeatRule (the seats file; the page asks twice)
#   POST /api/stages/keep-note      { rec, clip, seat, text, rule }         Set-CrewSeatNote (clips.json) and, with rule, Add-CrewSeatRule
#   POST /api/stages/pass-anyway    { rec, clip }                           Set-ClipPostAnyway for each version the rule refuses (the page asks twice)
#   Long jobs (Register-ClipJob: start, GET /api/jobs/status, POST /api/jobs/cancel):
#   POST /api/stages/rest           { rec }                                 Find-Highlights.ps1 -Path <recording> -FromCut      (today's "Hand on to the Editor")
#   POST /api/stages/keep-held      { rec, at }                             Find-Highlights.ps1 -Path <recording> -KeepHeld <at>
#   POST /api/stages/hand-on        { rec }                                 Seat-Run.ps1 -HandOn -Dir <clips folder>
#   POST /api/stages/send-back      { rec, clip, seat, note, rule }         Seat-Run.ps1 -SendBack -MetaFile -Clip -Seat -NoteFile -ResultFile [-MakeRule]
# TEST ONLY: with -TestHooks and CLIPSTUDIO_WEB_STAGES_STANDIN=1 the four jobs run Tests\Web-Test-Job.ps1 instead (a stand-in that sleeps and writes a result), and
# their Note carries the arguments the real script would have been given, so a test proves the arguments without cutting or making anything.
# ASCII-only source.
. (Join-Path $script:CoreRoot 'Stages.ps1')      # Stages.ps1 loads Run-Wait.ps1, Post-Rule.ps1 and Seats.ps1

$script:StInv = [Globalization.CultureInfo]::InvariantCulture
$script:StDot = [string][char]0xB7
$script:StSeatsBack = @('story', 'editor', 'designer', 'sound', 'gate')
# COPIED FROM Clip-Stages.ps1:90 (the five seats a clip can be sent back to, and the hint beside each)
$script:StSendHints = [ordered]@{ story = 'a different clip, the headline'; editor = 'start, end, what is out'; designer = 'headline, captions, cover'; sound = 'level it again'; gate = 'check it again' }
$script:StWhoWord = @{ 'measured' = 'Measured'; 'the rules' = 'The rules'; 'the AI' = 'The AI'; 'you' = 'You' }

# ---------- the engine's words, as the audit has them shown ----------
# AUDIT 6 (no middle dots), 14 (no slogans), 15 (ready to post / ready to watch), 16 (no "quiet", no "real"), 17 (L1, L8, L10, L11): the engine's own strings are
# changed by the engine worker; until then they are turned into these words here, on the way to the page, and nowhere else.
$script:StSwap = @(
    @('Ready for you: watch it, then press Ready to post. You post, not the app.', 'Watch it, then press Ready to post.'),
    @('The run put it in the post queue: runs are set to wait never, and it passed its check. You post, not the app.', 'Put in the post queue by the run (it passed its check).'),
    @('Queues the clip to post. You post, not the app.', 'Queues the clip to post.'),
    @("Nobody has listened: the checks measure, they cannot hear a bad join. The check's own read (does a stranger get it, is the opening the strongest thing) is not built: only the measured checks decide.", 'Measured only: a check cannot hear a bad join.'),
    @('Cuts are moved to a quiet point of the real sound.', 'Cuts are moved to a pause in the sound.'), @('moved to a quiet point of the real sound.', 'moved to a pause in the sound.'),
    @('could not be moved to a quiet point.', 'could not be moved to a pause.'),
    @('not on a quiet point', 'not on a pause'),
    @('The rules did this job. Nobody judged it.', 'The rules did this job.'), @("he rules did this seat's job: nobody judged it", 'he rules did this job'),
    @(' Nobody judged it.', ''), @(' Nobody has listened.', ''), @('Nobody has listened. ', ''), @('Nobody has listened: ', 'Measured only: '), @('Never "passed" without "nobody has listened".', 'Never "passed" without "measured only".'), @('. You post, not the app.', '.'), @('a quiet point', 'a pause'), @('the real sound', 'the sound')
)
function ConvertTo-StWords([string]$s) {
    if (-not $s) { return '' }
    $s = $s.Replace("  $($script:StDot)  ", ', ').Replace(" $($script:StDot) ", ', ').Replace($script:StDot, ',')
    foreach ($p in $script:StSwap) { $s = $s.Replace($p[0], $p[1]) }
    $s = [regex]::Replace($s, '(?i):\s*nobody judged it', '')
    $s = [regex]::Replace($s, 'No headline on [^:."]+: one is only ever written, never made up\. Type one in Found clips, then make the clip again\.', 'No headline. Type one in Found clips, then make the clip again.')
    return $s.Trim()
}
function W([string]$s) { return (ConvertTo-StWords $s) }

# ---------- which recording ----------
# COPIED FROM Clip-Stages.ps1:447-451 (the recordings that have clips or moments on record, newest first)
function Get-StRecordings {
    $root = Get-HighlightsRoot
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    return @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'Posted' -and ((Test-Path -LiteralPath (Join-Path $_.FullName 'clips.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'moments.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'story.json'))) } | Sort-Object Name -Descending | ForEach-Object { $_.FullName })
}
# A recording named by the page: only a folder name that Get-StRecordings lists (never a path the browser sent). '' takes the newest.
function Resolve-StRec([string]$Name) {
    $all = @(Get-StRecordings); if (-not $all.Count) { return $null }
    if (-not $Name) { return [pscustomobject]@{ Dir = $all[0]; Index = 0; All = $all } }
    for ($i = 0; $i -lt $all.Count; $i++) { if ([string]::Equals((Split-Path $all[$i] -Leaf), $Name, $script:PathCmp)) { return [pscustomobject]@{ Dir = $all[$i]; Index = $i; All = $all } } }
    return $null
}
function Get-StClip($d, [string]$Base) { if (-not $Base) { return $null }; return ($d.Clips | Where-Object { [string]$_.Clip -ceq $Base } | Select-Object -First 1) }
function Get-StFile($clip) { return ($clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1) }

# ---------- small words ----------
function Format-StLen([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }      # COPIED FROM Clip-Stages.ps1:387 (Fmt)
function Get-StTimeWord([string]$at, [switch]$Day) {      # COPIED FROM Clip-Stages.ps1:388-391
    if (-not $at) { return '' }
    try { $d = [DateTime]::Parse($at, $script:StInv); return $(if ($Day) { $d.ToString('ddd d MMM, ', $script:StInv) } else { '' }) + $d.ToString('h:mm tt', $script:StInv).ToLower() } catch { return '' }
}
# The clip's time in the recording as m:ss (AUDIT 20): its name carries 0-09-47, the engine writes "0:09:47".
function Get-StAt([string]$at) { if ($at -match '^0*(\d+):(\d\d):(\d\d)$') { $h = [int]$Matches[1]; if ($h -gt 0) { return "${h}:$($Matches[2]):$($Matches[3])" }; return "$([int]$Matches[2]):$($Matches[3])" }; return $at }
function Get-StSongTitle($clip) { if ($clip.Song -and [string]$clip.Song.title) { return ([string]$clip.Song.title).Trim() }; return '' }
# AUDIT 7 (no filler where a name belongs): today's "Clip 3 (no headline yet)" (Clip-Stages.ps1:412) becomes the song's name and the time in the recording;
# the missing headline is said once, in the grey line under it (NoHeadline).
function Get-StClipName($clip) {
    if ($clip.Title) { return [string]$clip.Title }
    $song = Get-StSongTitle $clip; $at = Get-StAt ([string]$clip.At)
    if ($song -and $at) { return "$song, at $at" }; if ($song) { return $song }; if ($at) { return "A clip at $at" }
    return "Clip $($clip.Rank)"
}
# COPIED FROM Clip-Stages.ps1:413-417 (the grey line under a clip: length, song, artist), with commas for the dots (AUDIT 6)
function Get-StSubLine($clip) {
    $bits = @(); if ($clip.Length -gt 0) { $bits += (Format-StLen $clip.Length) }
    if ($clip.Song -and [string]$clip.Song.title) { $bits += [string]$clip.Song.title; if ([string]$clip.Song.artist) { $bits += [string]$clip.Song.artist } } elseif ($clip.At) { $bits += "at $(Get-StAt $clip.At) of the recording" }
    return ($bits -join ', ')
}
# COPIED FROM Clip-Stages.ps1:393 (Post waits for your yes: drawn as ready, not as a fault)
function Get-StDraw([string]$id, [string]$state) { if ($id -eq 'post' -and $state -eq 'needs you') { return 'ready' }; return $state }
# COPIED FROM Clip-Stages.ps1:35-45 (the word of each state)
function Get-StStateWord([string]$state) {
    switch ($state) { 'done' { 'Done' } 'needs you' { 'Needs you' } 'ready' { 'Ready' } 'held' { 'Held' } 'to do again' { 'To do again' } 'not used' { 'Not used' } default { 'Not done yet' } }
}
function Get-StWho([string]$who) { if ($script:StWhoWord.ContainsKey($who)) { return [string]$script:StWhoWord[$who] }; return $who }

# AUDIT 15: "ready to post" means only what he saved with Ready to post. ONE engine function says it: Get-PostedClips (Common.ps1, the folder of clips saved as
# ready to post, the same function Home's "N ready to post" and the menu's Post count read). For one recording, its files are matched to the recording by
# Post-Rule.ps1's map (posted-from.json, which Save-ClipToPost writes as it saves). A clip that only passed Check is "ready to watch", and one whose Look stage
# needs him is not counted (ruling 15).
function Get-StReadyToPost([string]$Dir) {
    $files = @(Get-PostedClips); if (-not $files.Count) { return 0 }
    $map = Read-PostedMap (Get-PostedFolder); $n = 0
    foreach ($f in $files) { $e = $map[$f.Name]; if ($e -and [string]$e.dir -and [string]::Equals(([string]$e.dir).TrimEnd('\', '/'), $Dir.TrimEnd('\', '/'), $script:PathCmp)) { $n++ } }
    return $n
}
function Get-StReadyToWatch($d) { return @($d.Clips | Where-Object { [string]$_.Stages.post.state -eq 'needs you' -and [string]$_.Stages.look.state -ne 'needs you' }) }

# ---------- where a clip is now ----------
# COPIED FROM Clip-Stages.ps1:419-427 (Get-ClipWhere) and 508 (who has it now, Seats.ps1 Get-CrewNow), with AUDIT 15 (ready to watch) and AUDIT 3 (the list's
# states are grey: red is only the rail's stopped stage and the Needs you count, so no Kind here makes the page red).
function Get-StWhere($clip) {
    if ($clip.Now) { $h = [string]$clip.Now.Head; $h = $h.Replace('Ready for you, at Post', 'Ready to watch, at Post'); return [pscustomobject]@{ Head = (W $h); Sub = (W ([string]$clip.Now.Sub)); Needs = ([string]$clip.Now.Kind -in 'bad', 'wait') } }
    $id = [string]$clip.Stage; $stg = $clip.Stages.$id; $state = [string]$stg.state; $title = Get-StageTitle $id
    if ($id -eq 'post' -and $state -eq 'done') { return [pscustomobject]@{ Head = 'Saved to post'; Sub = 'It is on the Post page.'; Needs = $false } }
    if ($id -eq 'post' -and $state -eq 'needs you') { return [pscustomobject]@{ Head = 'Ready to watch'; Sub = (W ([string]$clip.Stages.check.line)); Needs = $false } }
    if ($state -eq 'needs you') { return [pscustomobject]@{ Head = $(if ($id -eq 'check') { 'Stopped at Check' } else { "Needs you at $title" }); Sub = (W ([string]$stg.line)); Needs = $true } }
    if ($state -eq 'to do again') { return [pscustomobject]@{ Head = "Sent back to $title"; Sub = (W ([string]$stg.line)); Needs = $false } }
    if ($state -eq 'held') { return [pscustomobject]@{ Head = "Held at $title"; Sub = (W ([string]$stg.line)); Needs = $false } }
    return [pscustomobject]@{ Head = "Waiting for $title"; Sub = (W ([string]$stg.line)); Needs = $false }
}
# COPIED FROM Clip-Stages.ps1:474-478
function Get-StChecksLine($clip) {
    $s = Get-ClipChecksSummary $clip
    if (-not $s.Total) { return [pscustomobject]@{ Text = 'Not checked yet'; Pass = 0; Total = 0 } }
    return [pscustomobject]@{ Text = "$($s.Pass) of $($s.Total) checks passed"; Pass = $s.Pass; Total = $s.Total }
}
function Get-StDotIds { return @('story', 'cut', 'look', 'sound', 'check', 'post') }      # COPIED FROM Clip-Stages.ps1:92

# COPIED FROM Clip-Stages.ps1:480-505 (what opens under a clip's line: each stage's seat and line, and each finished version's checks)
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
# COPIED FROM Clip-Stages.ps1:532-535 and 549
function Get-StHeldTitle($h) {
    $kind = switch ([string]$h.kind) { 'during' { 'while the song plays' } 'after' { 'after the song' } 'pause' { 'where the song was stopped' } 'talk' { 'talk on its own' } default { [string]$h.kind } }
    return "A possible clip at $([string]$h.clock)$(if ($kind) { ", $kind" })"
}
function Get-StWaitTitle($w) { if ($w.Title) { return [string]$w.Title }; if ($w.Song -and [string]$w.Song.title) { return "The reaction to `"$([string]$w.Song.title)`", at $($w.Clock)" }; return "A clip at $($w.Clock)" }

# ---------- the rail ----------
# COPIED FROM Clip-Stages.ps1:460-472 and Seat-Desk.ps1:28-41 (each stage: its seat, who sat there, its two lines), with AUDIT 14 and 15 on the Check and Post lines.
function Get-StRail($d, [int]$readyPost, [int]$readyWatch) {
    $out = @()
    foreach ($s in @(Get-StageList)) {
        $id = [string]$s.id; $r = $d.Rail.$id; $seat = Get-CrewSeatOfStage $id
        $head = [string]$r.head; $sub = [string]$r.sub; $state = [string]$r.state
        if ($id -eq 'check') { $sub = $sub.Replace('nobody has listened', 'measured only') }
        if ($id -eq 'post') {
            $need = @($d.Clips | Where-Object { [string]$_.Stages.post.state -eq 'needs you' }).Count
            if ($need) { $head = $(if ($readyWatch) { "$readyWatch ready to watch" } else { 'None ready to watch' }) }
            $sub = $sub.Replace('you post, not the app', "$readyPost ready to post")
            if ($sub -notmatch 'ready to post') { $sub = "$sub, $readyPost ready to post" }
        }
        $who = @($d.Clips | ForEach-Object { if ($_.Seats) { [string]$_.Seats.$seat.by } } | Where-Object { $_ } | Select-Object -Unique)
        if (-not $who.Count) { $who = @((Get-CrewSeatWorker $seat).By) }
        if ($seat -eq 'story' -and $d.IsWaiting) { $who = @($(if ($d.DecidedBy -cmatch 'AI') { 'the AI' } else { 'the rules' })) }
        $chips = @(foreach ($x in ($script:StageWhos | Where-Object { $who -contains $_ })) { Get-StWho $x })
        $set = Get-CrewSeat $seat; $extra = ''
        if ($set.who -eq 'you' -and $who -notcontains 'you') { $extra = 'Yours next run' } elseif ($set.wait -and $seat -ne 'poster') { $extra = 'Waits for you' }
        $out += [ordered]@{ Id = $id; Number = [int]$s.number; Title = [string]$s.title; Seat = $seat; SeatName = (Get-CrewSeatName $seat); State = (Get-StDraw $id $state)
            Head = (W $head); Sub = (W $sub); Does = (W ([string]$s.does)); Whos = @($chips); Extra = $extra }
    }
    return $out
}

# ---------- what needs you ----------
# COPIED FROM Clip-Stages.ps1:582-597 (one short line per thing, and the whole reason under it)
function Get-StNeedShort($n, $d) {
    $cl = Get-StClip $d ([string]$n.Clip)
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'check' -and $cl) { $s = Get-ClipStoppedShort $cl; if ($s) { return $s } }
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'look') { return 'Needs a headline' }
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'sound') { return 'Not at the level' }
    if ($n.Kind -eq 'stopped') { return 'The check stopped it' }
    return ([string]$n.Head).TrimEnd('.')
}
function Get-StNeedReason($n, $d) {
    $tx = [string]$n.Text; $cl0 = Get-StClip $d ([string]$n.Clip)
    if ($cl0 -and -not $cl0.Title) { $tx = $tx.Replace("In `"Clip $($cl0.Rank)`":", "In `"$(Get-StClipName $cl0)`":") }      # AUDIT 7: the clip's name, not "Clip 3" (Stages.ps1:646)
    $bits = @((W $tx))
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'check') { $cl = Get-StClip $d ([string]$n.Clip); if ($cl) { foreach ($k in @(Get-ClipStoppedChecks $cl)) { $bits += "$($k.Name): $(if ($k.Said) { W $k.Said } else { 'could not be checked' })" } } }
    return (@($bits | Select-Object -Unique) -join "`n")
}
# COPIED FROM Clip-Stages.ps1:598-637 (Show-Needs), with AUDIT 3: a stopped clip gets ONE button, "Open clip", where today's "Send it back" and "See how it was made"
# both called Show-ClipByName (Clip-Stages.ps1:631-632); and AUDIT 15: the ready item counts only clips ready to watch.
function Get-StNeeds($d, $readyWatch) {
    $items = @()
    foreach ($n in @($d.Needs)) {
        $cl = Get-StClip $d ([string]$n.Clip)
        if ($n.Kind -eq 'ready') {
            if (-not @($readyWatch).Count) { continue }
            $first = @($readyWatch)[0]; $f = Get-StFile $first
            $items += [ordered]@{ Key = "ready||post"; Kind = 'ready'; Short = "$(Get-StagePlural @($readyWatch).Count 'clip') ready to watch"; Clip = ''; Reason = 'Watch it in the Library, under Finished, then press Ready to post, or leave it.'
                Button = [ordered]@{ Text = 'Watch in the Library'; Do = 'made'; Clip = [string]$first.Clip; Rel = $(if ($f) { Get-RelPath $f.FullName } else { '' }); Tip = 'Opens the Library on Finished, with this clip first.' } }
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
# COPIED FROM Clip-Stages.ps1:917-928 (the next thing to do), with "ready" as ready to watch (AUDIT 15). Do: rest | handon | clip | made | review | home.
function Get-StMain($d, $readyWatch) {
    $stopped = @($d.Needs | Where-Object { $_.Kind -eq 'stopped' }) | Select-Object -First 1
    $cw = $d.CrewWait
    if ($d.IsWaiting) { return [ordered]@{ Text = 'Hand on to the Editor'; Do = 'rest'; Tip = 'You are done at the Story writer''s desk: the clips are cut in your order, with your headlines, and go on down the line.' } }
    if ($cw.Seat -or $cw.Dirty.Count) { $to = $(if ($cw.Seat) { Get-CrewNextSeat $cw.Seat } else { 'designer' }); return [ordered]@{ Text = "Hand on to $(Get-CrewThe $to)"; Do = 'handon'; Tip = 'You are done at this desk: the clips move on down the line. A clip that passes the Designer is made, which takes a few minutes.' } }
    if ($stopped) { return [ordered]@{ Text = 'See what needs you'; Do = 'clip'; Clip = [string]$stopped.Clip; Tip = 'Opens the first clip that needs you.' } }
    if (@($readyWatch).Count) { $f = Get-StFile @($readyWatch)[0]; return [ordered]@{ Text = 'Watch in the Library'; Do = 'made'; Clip = [string]@($readyWatch)[0].Clip; Rel = $(if ($f) { Get-RelPath $f.FullName } else { '' }); Tip = 'Opens the Library on Finished, with this clip first.' } }
    if ($d.Clips.Count) { return [ordered]@{ Text = 'Open Found clips'; Do = 'review'; Tip = 'The clips found in this recording.' } }
    return [ordered]@{ Text = 'Go to Recordings'; Do = 'home'; Tip = 'Your recordings, where Find clips is pressed.' }
}

# ---------- the clips list ----------
# COPIED FROM Clip-Stages.ps1:506-574 (the waiting moments, the clips, the held-back moments), with AUDIT 7 (names), 13 (no chevrons: the page draws a caret on the
# open row only) and 3 (the states in grey).
function Get-StRows($d) {
    $rows = @()
    foreach ($w in @($d.Waiting)) {
        $rows += [ordered]@{ Kind = 'wait'; Key = "wait:$($w.Rank)"; Name = (Get-StWaitTitle $w); Where = $(if ($w.HeldByYou) { 'Held back by you' } else { 'Waiting for you, at the Story writer' })
            Tip = "$(Format-StLen $w.Length), picked and not cut yet. $(if ($w.HeldByYou) { 'It will not be cut.' } else { 'It is cut when you say so.' })" }
    }
    foreach ($cl in @($d.Clips)) {
        $w = Get-StWhere $cl; $ck = Get-StChecksLine $cl; $f = Get-StFile $cl
        $rows += [ordered]@{ Kind = 'clip'; Key = [string]$cl.Clip; Name = (Get-StClipName $cl); NoHeadline = (-not $cl.Title); Sub = (Get-StSubLine $cl); Where = $w.Head; WhereTip = $w.Sub; Checks = $ck.Text
            Still = $(if ($f) { Get-RelPath $f.FullName } else { '' }); Detail = (Get-StRowDetail $cl $w) }
    }
    foreach ($h in @($d.Held)) {
        $keptYou = [bool]($h.PSObject.Properties['keep'] -and $h.keep)
        $rows += [ordered]@{ Kind = 'held'; Key = "held:$([string]$h.at)"; Name = (Get-StHeldTitle $h); Where = $(if ($keptYou) { 'Kept by you: to be cut' } else { "Held back by $(if ((Get-StageWho ([string]$h.decidedBy) -Choice) -eq 'you') { 'you' } else { 'the Story writer' })" })
            Tip = (W "$([string]$h.why) Not made into a clip, nominated by $([string]$h.nominatedBy).") }
    }
    return @($rows)
}

# ---------- a seat's desk ----------
function New-StAct([string]$Text, [string]$Tip = '', [hashtable]$More = @{}) { $o = [ordered]@{ Text = $Text; Tip = $Tip }; foreach ($k in $More.Keys) { $o[$k] = $More[$k] }; return $o }
function New-StRow([string]$Label, [string]$Text, [string]$Who = '', [bool]$Dim = $false) { return [ordered]@{ Label = $Label; Text = (W $Text); Who = $(if ($Who) { Get-StWho $Who } else { '' }); Dim = $Dim } }
# COPIED FROM Seat-Desk.ps1:82-88 (which clip a per-clip desk shows: the asked one, else the first)
function Get-StDeskClip($d, [string]$Want) { if (-not $d.Clips.Count) { return $null }; $cl = Get-StClip $d $Want; if (-not $cl) { $cl = $d.Clips[0] }; return $cl }
# COPIED FROM Seat-Desk.ps1:19-24 (a recording clock typed by hand: "4:12", "4:12.5" or plain seconds)
function Read-StClock([string]$t) {
    $t = ([string]$t).Trim() -replace ',', '.'; $v = 0.0
    if ($t -match '^(\d+):(\d{1,2}(?:\.\d+)?)$') { return ([double]$Matches[1] * 60 + [double]::Parse($Matches[2], $script:StInv)) }
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, $script:StInv, [ref]$v)) { return $v }
    return $null
}
function Get-StClockTenth([double]$s) { $m = [int][Math]::Floor($s / 60); return ('{0}:{1}' -f $m, ($s - 60 * $m).ToString('00.0', $script:StInv)) }      # COPIED FROM Seat-Desk.ps1:25

# COPIED FROM Clip-Stages.ps1:651-671 (Add-ClipBlock: one clip's part in a stage, as one line that opens to each thing the stage did, with who decided)
function Get-StBlock($clip, [string]$id) {
    $stg = $clip.Stages.$id; $draw = Get-StDraw $id ([string]$stg.state)
    $lines = @(foreach ($h in @($clip.History | Where-Object { [string]$_.stage -eq $id })) {
        $chips = @((Get-StWho ([string]$h.who))); if ([string]$h.layout) { $chips += (Get-StageLayoutLabel ([string]$h.layout)) }; if ([int]$h.try -gt 1) { $chips += "try $([int]$h.try)" }
        [ordered]@{ Chips = @($chips); What = (W (Get-StLineWhat $h)); Why = (W ([string]$h.why)) } })
    return [ordered]@{ T = 'block'; Key = "$id|$($clip.Clip)"; Title = (Get-StClipName $clip); Line = (W ([string]$stg.line)); State = $draw; Lines = @($lines) }
}
# COPIED FROM Clip-Stages.ps1:437-441 (a history line's words, without the version's name when a chip names it)
function Get-StLineWhat($h) {
    $what = [string]$h.what
    if ([string]$h.layout) { $lab = (Get-StageLayoutLabel ([string]$h.layout)) + ': '; if ($what.StartsWith($lab)) { $what = $what.Substring($lab.Length); if ($what) { $what = $what.Substring(0, 1).ToUpper() + $what.Substring(1) } } }
    return $what
}
function Get-StDirtyLine($cl, [string]$what) { if ($cl.Meta.PSObject.Properties['seatDirty'] -and $cl.Meta.seatDirty) { return [ordered]@{ T = 'line'; Text = "Changed by you, not made again yet. Press Hand on, at the top of the page, to make $what. The version there is now is set aside first, never deleted." } }; return $null }

# COPIED FROM Seat-Desk.ps1:113-171 (Add-StoryDesk) with Clip-Stages.ps1:760-781 (Add-StoryBody -HeldOnly: the held-back moments and the notes)
function Get-StStoryBody($d, $rec, [string]$deskWant) {
    $b = @(); $name = Split-Path $d.Dir -Leaf
    if ($d.IsWaiting) {
        $b += [ordered]@{ T = 'label'; Text = "Picked, waiting for you [$($d.Waiting.Count)]: nothing is cut yet" }
        foreach ($w in @($d.Waiting)) {
            $mo = $w.Moment; $rows = @()
            if ($mo) {
                $rows += New-StRow 'Song' "$(Get-StageSongLabel $mo.song), $(Get-StageClock ([double]$mo.songSpan.start)) to $(Get-StageClock ([double]$mo.songSpan.end)) of the recording." 'measured'
                if ($mo.after -and [string]$mo.after.words) { $rows += New-StRow 'After' ('"' + (Get-StageShort ([string]$mo.after.words) 130) + '"') 'measured' }
                $rows += New-StRow 'Why' ([string]$mo.standsAlone)
            }
            $r = [int]$w.Rank
            $b += [ordered]@{ T = 'card'; Num = $r; Dim = [bool]$w.HeldByYou; Rows = @($rows); Sub = "$(Format-StLen $w.Length), $(if ($w.HeldByYou) { 'held back by you: it will not be cut' } else { 'picked, not cut yet' })"
                Edit = [ordered]@{ Value = [string]$w.Title; Max = 60; Label = "Headline of clip $r"; Tip = 'The headline. Three to six words, never a line of the song. Leave it empty and none is put on.'; Post = '/api/stages/wait-headline'; Body = [ordered]@{ rec = $name; rank = $r } }
                Actions = @(
                    (New-StAct 'Save the headline' 'Written down as yours. The clip is cut with it.' @{ Save = $true }),
                    (New-StAct 'Up' 'Moves it up the order. The clips are cut in your order.' @{ Post = '/api/stages/wait-move'; Body = [ordered]@{ rec = $name; rank = $r; by = -1 } }),
                    (New-StAct 'Down' 'Moves it down the order.' @{ Post = '/api/stages/wait-move'; Body = [ordered]@{ rec = $name; rank = $r; by = 1 } }),
                    $(if ($w.HeldByYou) { New-StAct 'Keep it again' 'Takes the hold off: it is cut with the rest.' @{ Post = '/api/stages/wait-choice'; Body = [ordered]@{ rec = $name; rank = $r; choice = 'kept' } } }
                      else { New-StAct 'Hold it back' 'Your call: this clip is not cut. It is listed as held back by you.' @{ Post = '/api/stages/wait-choice'; Body = [ordered]@{ rec = $name; rank = $r; choice = 'held' } } })) }
        }
    }
    if ($d.Clips.Count) { $b += [ordered]@{ T = 'label'; Text = "Made into clips [$($d.Clips.Count)]$(if ($d.IsWaiting) { ', in an earlier search' })" } }
    elseif (-not $d.IsWaiting) { $b += [ordered]@{ T = 'line'; Text = 'No clip was kept from this recording.' } }
    $open = Get-StDeskClip $d $deskWant; $n = 0
    foreach ($cl in @($d.Clips)) {
        $n++; $mo = $cl.Meta.moment; $who = [string]$cl.Stages.story.by; $held = ([string]$cl.Stages.story.state -eq 'held'); $isOpen = ($open -and $cl.Clip -eq $open.Clip); $base = [string]$cl.Clip
        $own = $null; if ($cl.Meta.PSObject.Properties['seatOwn'] -and $cl.Meta.seatOwn -and $cl.Meta.seatOwn.PSObject.Properties['headline']) { $own = $cl.Meta.seatOwn.headline }
        $headBy = if ($own -or ($cl.Meta.PSObject.Properties['titleBy'] -and [string]$cl.Meta.titleBy -eq 'you')) { 'you' } elseif ($cl.Title -and $mo -and (Get-StageWho ([string]$mo.headlineBy)) -eq 'the AI') { 'the AI' } elseif ($cl.Title) { 'you' } else { '' }
        $rows = @()
        if ($isOpen) {
            if ($mo) {
                $rows += New-StRow 'Song' "$(Get-StageSongLabel $mo.song), $(Get-StageClock ([double]$mo.songSpan.start)) to $(Get-StageClock ([double]$mo.songSpan.end)) of the recording. $([int][Math]::Round([double]$mo.songSeconds)) seconds of it are in the clip." 'measured'
                if ($mo.reaction -and [string]$mo.reaction.what -and [string]$mo.reaction.what -ne 'not written') { $rows += New-StRow 'During' ([string]$mo.reaction.what) $who } else { $rows += New-StRow 'During' 'Not written: the plain rules know when it happens, not what it is.' '' $true }
                if ($mo.after -and [string]$mo.after.words) { $rows += New-StRow 'After' ('"' + (Get-StageShort ([string]$mo.after.words) 150) + '"') 'measured' }
                if ($mo.firstThreeSeconds) { $rows += New-StRow 'First 3 s' ((@([string]$mo.firstThreeSeconds.sees, [string]$mo.firstThreeSeconds.hears) | Where-Object { $_ }) -join ' ') $who }
                $rows += New-StRow 'Why' ([string]$mo.standsAlone) $who
            } else { $rows += New-StRow 'Why' $(if ([string]$cl.Meta.why) { [string]$cl.Meta.why } else { 'Not on record.' }) $who }
        }
        $acts = @(
            (New-StAct 'Save the headline' 'Written in the history as yours, with the job''s own line kept beside it. It is put on the clip when the clip is made again.' @{ Save = $true }),
            (New-StAct 'Up' 'Moves it up the order: the order the clips are listed in, and which are the top ones that get worked on.' @{ Post = '/api/stages/move'; Body = [ordered]@{ rec = $name; clip = $base; by = -1 } }),
            (New-StAct 'Down' 'Moves it down the order.' @{ Post = '/api/stages/move'; Body = [ordered]@{ rec = $name; clip = $base; by = 1 } }))
        if ($mo) { $acts += New-StAct 'Move the times' 'Opens this clip at the Editor''s desk, where the start, the end and what is taken out are changed.' @{ Desk = [ordered]@{ Stage = 'cut'; Clip = $base } } }
        if ($held) { $acts += New-StAct 'Keep it again' 'Takes the hold off. It goes on from where it was.' @{ Post = '/api/stages/story-choice'; Body = [ordered]@{ rec = $name; clip = $base; choice = 'kept' } } }
        else { $acts += New-StAct 'Hold it back' 'Your call: this clip is held at Post and marked as held back. It is kept, and you can keep it again.' @{ Post = '/api/stages/story-choice'; Body = [ordered]@{ rec = $name; clip = $base; choice = 'held' } } }
        if (-not $isOpen) { $acts += New-StAct 'Open it' 'Shows the four things this clip is written as, and its note to the Editor.' @{ Desk = [ordered]@{ Stage = 'story'; Clip = $base } } }
        $b += [ordered]@{ T = 'card'; Num = $n; Open = [bool]$isOpen; Dim = $held; Chip = $(if ($headBy) { Get-StWho $headBy } else { 'No headline' })
            Sub = ((Get-StSubLine $cl) + $(if ($held) { ', held back by you' } else { '' }))
            Strike = $(if ($own) { [ordered]@{ Lead = "$((Get-CrewSentence ([string]$own.by)).TrimEnd('.')) wrote: "; Text = $(if ([string]$own.text) { [string]$own.text } else { 'no headline' }) } } else { $null })
            Rows = @($rows); Edit = [ordered]@{ Value = [string]$cl.Title; Max = 60; Label = "Headline of clip $n"; Placeholder = (Get-StClipName $cl); Tip = 'The headline. Three to six words, never a line of the song. What you write here is held to the same test as any other.'; Post = '/api/stages/headline'; Body = [ordered]@{ rec = $name; clip = $base } }
            Actions = @($acts) }
    }
    # the held-back moments (Clip-Stages.ps1:760-781)
    $b += [ordered]@{ T = 'label'; Text = "Held back [$(@($d.Held).Count)]" }
    if (-not @($d.Held).Count) { $b += [ordered]@{ T = 'line'; Text = $(if ($d.Understood) { 'Nothing was held back.' } else { 'Holding a clip back with its reason is done for recordings that were understood first.' }) } }
    foreach ($h in @($d.Held)) {
        $kept = [bool]($h.PSObject.Properties['keep'] -and $h.keep)
        $rows = @((New-StRow 'Why not' ([string]$h.why)), (New-StRow 'Nominated by' ([string]$h.nominatedBy)))
        if ($null -ne $h.attachedTo -and [string]$h.attachedTo) { $rows += New-StRow 'Where it went' "Kept as the close of the clip about song $([string]$h.attachedTo)." }
        $acts = @()
        if ([string]$h.decidedBy -ne 'you' -and ($d.IsWaiting -or $d.RecordingFile)) {
            $whole = [bool]($h.PSObject.Properties['moment'] -and $h.moment); $at = [double]$h.at
            if ($kept) { $acts += New-StAct 'Leave it held back after all' '' @{ Post = '/api/stages/held-keep'; Body = [ordered]@{ rec = $name; at = $at; keep = $false } } }
            elseif ($d.IsWaiting) { $acts += New-StAct 'Keep it: cut it with the rest' "You overrule the rules for this clip. $(if ($whole) { 'It is cut as the rules had built it.' } else { 'The rules built no clip for it, so it is cut the plain way: a stretch around this point.' }) Its history says it was you." @{ Post = '/api/stages/held-keep'; Body = [ordered]@{ rec = $name; at = $at; keep = $true } } }
            else { $acts += New-StAct 'Keep it: cut and make it now' "You overrule the rules for this clip. $(if ($whole) { 'It is cut as the rules had built it.' } else { 'The rules built no clip for it, so it is cut the plain way: a stretch around this point.' }) Its history says it was you. Cutting and making it takes a few minutes." @{ Job = '/api/stages/keep-held'; Body = [ordered]@{ rec = $name; at = $at } } }
        }
        $b += [ordered]@{ T = 'card'; Title = (Get-StHeldTitle $h); Dim = $true; Chips = @($(if ($kept) { 'Kept by you: it will be cut' } else { 'Held back' }), (Get-StWho (Get-StageWho ([string]$h.decidedBy) -Choice))); Rows = @($rows); Actions = @($acts) }
    }
    foreach ($nt in @($d.Notes)) { $b += [ordered]@{ T = 'line'; Text = (W $nt) } }
    return $b
}
# COPIED FROM Seat-Desk.ps1:175-221 (Add-EditorDesk: one clip's cut list, open for your hands)
function Get-StEditorBody($d, [string]$deskWant) {
    $b = @(); $name = Split-Path $d.Dir -Leaf
    if (-not $d.Clips.Count) { return @([ordered]@{ T = 'line'; Text = $(if ($d.IsWaiting) { 'Nothing is cut yet: the run is waiting at the Story writer''s desk.' } else { 'No clip has reached this job.' }) }) }
    $cl = Get-StDeskClip $d $deskWant; $mo = $cl.Meta.moment; $base = [string]$cl.Clip
    if (-not $mo) { return @([ordered]@{ T = 'line'; Text = (W "`"$(Get-StClipName $cl)`" was found by loudness, so it is one stretch with no cut list: $([string]$cl.Stages.cut.line) To change it, use the editor (open it from the Library, under Finished), or send it back to the Editor with a note such as `"end earlier by 4 seconds`".") }) }
    $who = [string]$cl.Stages.cut.by; if ($mo.PSObject.Properties['cutBy'] -and [string]$mo.cutBy -eq 'you') { $who = 'you' }
    $own = $null; if ($cl.Meta.PSObject.Properties['seatOwn'] -and $cl.Meta.seatOwn -and $cl.Meta.seatOwn.PSObject.Properties['cut']) { $own = $cl.Meta.seatOwn.cut }
    $pieces = @(Get-StageList2 $mo.pieces | Sort-Object { [double]$_.start }); $cuts = @(Get-StageList2 $mo.cuts | Sort-Object { [double]$_.start })
    $lines = @("$(Get-StagePlural $pieces.Count 'piece'), $([int][Math]::Round([double]$mo.length)) s. $([int][Math]::Round([double]$mo.songSeconds)) s of it is the song. $(if ($cuts.Count) { "$(Get-StagePlural $cuts.Count 'stretch' 'stretches') taken out." } else { 'Nothing taken out.' })")
    if ($own) { $lines += "$((Get-CrewSentence ([string]$own.by)).TrimEnd('.')) had cut it to $([string]$own.line). That cut is kept beside yours." }
    $b += [ordered]@{ T = 'card'; Title = (Get-StClipName $cl); Chips = @((Get-StWho $who)); Lines = @($lines | ForEach-Object { W $_ }) }
    $b += [ordered]@{ T = 'label'; Text = 'The cut list, by the recording''s clock' }
    $all = @(); foreach ($p in $pieces) { $all += [pscustomobject]@{ At = [double]$p.start; Kind = 'piece'; It = $p; N = 0 } }; $k = 0; foreach ($x in $cuts) { $k++; $all += [pscustomobject]@{ At = [double]$x.start; Kind = 'cut'; It = $x; N = $k } }
    foreach ($r in ($all | Sort-Object At, Kind)) {
        $it = $r.It; $span = "$(Get-StClockTenth ([double]$it.start)) to $(Get-StClockTenth ([double]$it.end))"
        if ($r.Kind -eq 'piece') { $b += [ordered]@{ T = 'cutrow'; Kind = 'piece'; Span = $span; Text = (W "Kept: $([string]$it.what)"); Right = ((([double]$it.end - [double]$it.start)).ToString('0.0', $script:StInv) + ' s') } }
        else {
            $said = ''; if ([string]$it.words) { $said = '  Said there: "' + (Get-StageShort ([string]$it.words) 70) + '"' }
            $b += [ordered]@{ T = 'cutrow'; Kind = 'cut'; Span = $span; Text = (W "Out, $(([double]$it.seconds).ToString('0.0', $script:StInv)) s: $([string]$it.why).$said"); Who = (Get-StWho (Get-StageWho ([string]$it.by) -Choice))
                Action = (New-StAct 'Put it back' 'This stretch goes back into the clip. Held to the same rules as any cut.' @{ Post = '/api/stages/cut'; Body = [ordered]@{ rec = $name; clip = $base; act = 'putBack'; index = [int]$r.N } }) }
        }
    }
    $b += [ordered]@{ T = 'label'; Text = 'Move the start or the end' }
    $b += [ordered]@{ T = 'buttons'; Actions = @(foreach ($pair in @(@('Start 1 s earlier', 'startEarlier'), @('Start 1 s later', 'startLater'), @('End 1 s earlier', 'endEarlier'), @('End 1 s later', 'endLater'))) {
        New-StAct $pair[0] 'Held to the same rules as any cut. Nothing outside the found clip can be shown.' @{ Post = '/api/stages/cut'; Body = [ordered]@{ rec = $name; clip = $base; act = $pair[1] } } }) }
    $b += [ordered]@{ T = 'label'; Text = 'Take a stretch out' }
    $b += [ordered]@{ T = 'takeout'; Tip = 'A time on the recording''s clock, as in the list above: 4:12 or 4:12.5'; Action = (New-StAct 'Take it out' 'The stretch comes out of the clip, as yours. It must lie inside one kept piece.' @{ Post = '/api/stages/cut'; Body = [ordered]@{ rec = $name; clip = $base; act = 'takeOut' } }) }
    $dl = Get-StDirtyLine $cl 'the clip with your cut'; if ($dl) { $b += $dl }
    $b += [ordered]@{ T = 'line'; Text = 'Times are word times. Your cuts stay where you put them.' }      # AUDIT 17, L9 (Seat-Desk.ps1:220)
    return $b
}
# COPIED FROM Seat-Desk.ps1:225-262 (Add-DesignerDesk), with AUDIT 17 (L2, L3) and AUDIT 3 (the clips' rows under it in grey: no red rows at the foot of the desk)
function Get-StDesignerBody($d, [string]$deskWant) {
    $b = @(); $name = Split-Path $d.Dir -Leaf
    if (-not $d.Clips.Count) { return @([ordered]@{ T = 'line'; Text = 'No clip has reached this stage.' }) }
    $cl = Get-StDeskClip $d $deskWant; $pic = Get-CrewPicture $cl.Meta; $top = Get-CrewTop
    $b += [ordered]@{ T = 'label'; Text = 'Who is on top' }
    $b += [ordered]@{ T = 'seg'; Label = 'Who is on top'; Value = $top; Tip = 'Equal panels; each face zoomed to the same size.'; Post = '/api/stages/top'; Body = [ordered]@{ rec = $name }
        Items = @([ordered]@{ Value = 'left'; Text = 'The person on the left of the camera' }, [ordered]@{ Value = 'right'; Text = 'The person on the right of the camera' }) }
    $b += [ordered]@{ T = 'line'; Text = 'Who is on top when two faces are stacked. Same as in Settings.'; Tip = 'When two close-ups are stacked. It is your choice, and the same one as in Settings. The panels are equal while nobody speaks, and each close-up has its own zoom so that both faces come out the same size.' }
    $b += [ordered]@{ T = 'label'; Text = "The two faces in `"$(Get-StageShort (Get-StClipName $cl) 40)`"" }
    if (-not $pic.Stacked) { $b += [ordered]@{ T = 'line'; Text = 'Not a stacked clip: no two faces to compare.' } }
    else {
        $rows = @((New-StRow 'Made with on top' $(if ($pic.Top) { "The person on the $($pic.Top) of the camera." } else { 'Not on record: it was made before this was kept. The person on the left, unless Settings said otherwise then.' })))
        $bars = @()
        if ($pic.Faces) {
            $ic = @(Get-StageList2 $pic.Faces.inClip)
            if ($ic.Count -ge 2) { $mx = [Math]::Max(1.0, [Math]::Max([double]$ic[0], [double]$ic[1])); foreach ($pr in @(@('Top face', [double]$ic[0]), @('Lower face', [double]$ic[1]))) { $bars += [ordered]@{ Label = $pr[0]; Share = [Math]::Round($pr[1] / $mx, 4); Text = "$([int][Math]::Round($pr[1])) px, eye to chin" } } }
            $rows += New-StRow 'How far apart' "$([double]$pic.Faces.apart)%. $(if ($pic.Faces.even) { 'The same size, within 5 percent.' } else { 'Not the same size.' })"
            if ($pic.Line) { $rows += New-StRow 'How' $pic.Line }
            if ([string]$pic.Faces.said -match ':\s*([^:]+)$') { $rows += New-StRow 'What was done' (Get-CrewSentence $Matches[1]) }
            if ($pic.Split) { $rows += New-StRow 'The panels' (Get-CrewSentence $pic.Split) }
            $rows += New-StRow 'Measured' 'When the clip was made, from the face boxes followed through it. The check measures both faces again on the finished file.'
        } else { $rows += New-StRow 'The two faces' 'Not measured: this clip was made before the faces were matched. Make it again and the sizes are kept here.' '' $true }
        $ck = $null; foreach ($v in @($cl.Meta.PSObject.Properties | Where-Object { $_.Name -like 'check_*' })) { $cm = $v.Value; if ($cm) { $x = @(Get-StageList2 $cm.checks | Where-Object { [string]$_.id -eq 'faces-even' }) | Select-Object -First 1; if ($x) { $ck = $x; break } } }
        if ($ck) { $rows += New-StRow 'On the finished file' (Get-CrewSentence ([string]$ck.value)) }
        $b += [ordered]@{ T = 'pairs'; Rows = @($rows); Bars = @($bars) }
    }
    $dl = Get-StDirtyLine $cl 'the clip again'; if ($dl) { $b += $dl }
    $b += [ordered]@{ T = 'rule' }
    foreach ($x in @($d.Clips)) { $b += Get-StBlock $x 'look' }
    return $b
}
# COPIED FROM Clip-Stages.ps1:783-803 (Add-UnderstandBody: the songs found, what ran on this PC)
function Get-StUnderstandBody($d) {
    $b = @(); $u = $d.Understood
    if (-not $u) { return @([ordered]@{ T = 'line'; Text = 'Not used for this recording: it was not understood first, so there are no songs, people or words on record for it.' }) }
    $b += [ordered]@{ T = 'label'; Text = "Songs found [$($u.SongCount)]" }
    foreach ($s in @($u.Songs)) {
        $parts = @(Get-StageList2 $s.parts); $named = [bool][string]$s.title
        $when = if ($parts.Count) { (@($parts | ForEach-Object { "$(Get-StageClock ([double]$_.start)) to $(Get-StageClock ([double]$_.end))" }) -join ', ') } else { 'not on record' }
        $rows = @((New-StRow 'Plays' "$when of the recording"), (New-StRow 'How the name is known' $(if ($named) { [string]$s.titleBy } else { 'No name could be read off the player on screen. A name is never guessed.' }) '' (-not $named)))
        if ([string]$s.titleDoubt) { $rows += New-StRow 'In doubt' ([string]$s.titleDoubt) '' $true }
        $b += [ordered]@{ T = 'card'; Title = $(if ($named) { [string]$s.title } else { 'A song the app could not name' }); Right = [string]$s.artist; Chips = @($(if ([string]$s.titleHow) { [string]$s.titleHow })); Rows = @($rows) }
    }
    $b += [ordered]@{ T = 'label'; Text = 'What ran on this PC' }
    $tools = (Read-StageJson (Join-Path $d.Dir 'understanding.json')).tools; $rows = @()
    if ($tools) { foreach ($pair in @(@('Sound', 'sound'), @('The screen', 'screen'), @('Faces', 'faces'), @('Words', 'words'), @('Naming a song by its sound', 'songBySound'))) { if ([string]$tools.($pair[1])) { $rows += New-StRow $pair[0] (([string]$tools.($pair[1])) -replace '\s*Turning it on .*$', '') } } }
    if (-not $u.SpeakersTold -and $u.SpeakersWhy) { $rows += New-StRow 'Who is speaking when' $u.SpeakersWhy '' $true }
    $b += [ordered]@{ T = 'pairs'; Rows = @($rows) }
    return $b
}
# COPIED FROM Clip-Stages.ps1:807-872 (Add-CheckBody: each clip's checks as one line that opens to each version; the door to send it back)
function Get-StCheckBody($d) {
    $b = @(); $cols = @()
    foreach ($cl in @($d.Clips)) { $lays = @(@($cl.Made) + @(Get-StageLayouts $cl.Meta) | Select-Object -Unique | Where-Object { $cl.Meta."check_$_" }); if ($lays.Count) { $cols += , @($cl, $lays) } }
    if (-not $cols.Count) { $b += [ordered]@{ T = 'line'; Text = 'No finished clip of this recording has been checked yet. A clip is checked as soon as it is made.' } }
    foreach ($pair in $cols) {
        $cl = $pair[0]; $lays = @($pair[1])
        $all = @(); foreach ($lay in $lays) { $all += @(Get-StageList2 $cl.Meta."check_$lay".checks) }
        $pass = @($all | Where-Object { [string]$_.result -eq 'pass' }).Count; $fail = @($all | Where-Object { [string]$_.result -eq 'fail' }).Count; $not = @($all | Where-Object { [string]$_.result -notin 'pass', 'fail' }).Count
        $chips = @(); if ($fail) { $chips += "$fail failed" }; if ($not) { $chips += "$not not checked" }; $chips += $(if ($all.Count) { "$pass of $($all.Count) passed" } else { 'Not checked' })
        $vers = @(foreach ($lay in $lays) {
            $ck = $cl.Meta."check_$lay"; $list = @(Get-StageList2 $ck.checks)
            $bad = @(@($list | Where-Object { [string]$_.result -eq 'fail' }) + @($list | Where-Object { [string]$_.result -notin 'pass', 'fail' }))
            [ordered]@{ Head = ((Get-StageLayoutLabel $lay) + $(if ([string]$ck.checked) { ", checked $(Get-StTimeWord ([string]$ck.checked) -Day)" } else { '' })); Said = $(if (-not $list.Count) { W ([string]$ck.said) } else { '' })
                Bad = @(foreach ($f in $bad) { [ordered]@{ Name = [string]$f.name; Said = (W ([string]$f.said)); Value = [string]$f.value; Failed = ([string]$f.result -eq 'fail') } })
                All = @(foreach ($k in $list) { $r = [string]$k.result; [ordered]@{ Name = [string]$k.name; Value = $(if ($r -eq 'pass' -or $r -eq 'fail') { [string]$k.value } else { 'not checked' }); Result = $r; Tip = (W ([string]$k.said + $(if ([string]$k.value) { ' Measured: ' + [string]$k.value } else { '' }))) } }) } })
        $act = $null
        $stopped = @($lays | Where-Object { [string]$cl.Meta."check_$_".result -ne 'passed' } | Select-Object -First 1)
        if ($stopped.Count) { $sg = Get-SendBackSuggestion $cl.Meta."check_$($stopped[0])"; $act = New-StAct 'Open clip' "$($sg.Why) Send it back to $(Get-CrewThe (Get-CrewSeatOfStage $sg.Stage)) with a note, or pass it anyway, on the clip's page." @{ Open = [string]$cl.Clip } }
        $b += [ordered]@{ T = 'check'; Key = "check|$($cl.Clip)"; Title = (Get-StClipName $cl); Chips = @($chips); Versions = @($vers); Action = $act }
    }
    $unchecked = @($d.Clips | Where-Object { [string]$_.Stages.check.state -eq 'not done yet' })
    if ($unchecked.Count -and $cols.Count) { $b += [ordered]@{ T = 'line'; Text = ('Not checked yet: ' + ((@($unchecked | ForEach-Object { Get-StClipName $_ })) -join ', ') + '.') } }
    $b += [ordered]@{ T = 'line'; Text = 'Measured only: a check cannot hear a bad join.'; Tip = 'The checks measure the finished file: levels, lengths, frames and word times. They cannot hear a bad join or judge whether the clip is a good one.' }      # AUDIT 14, 17 (L10)
    return $b
}
# COPIED FROM Seat-Desk.ps1:274-301 (Show-DeskGiven: what a seat was given, read from the record)
function Get-StGiven([string]$seat, $d, $cl) {
    $u = $d.Understood; $rows = @()
    $prev = { param([string]$id) if ($cl -and $cl.Seats -and [string]$cl.Seats.$id.note.did) { return [string]$cl.Seats.$id.note.did }; return 'Nothing yet.' }
    switch ($seat) {
        'labeller' { $rows += New-StRow 'The recording' $(if ($u -and $u.Seconds -gt 0) { "$([int][Math]::Max(1, [Math]::Round($u.Seconds / 60.0))) minutes of it. Nothing else: this job reads no other job's work." } else { 'Nothing is on record: this recording was not understood first.' }) }
        'story' {
            $rows += New-StRow 'From the Labeller' $(if ($u) { "$(Get-StagePlural $u.SongCount 'song'), $($u.Named) named. $(if ($u.WordCount) { "$($u.WordCount) words $($u.Words)." } else { "Words $($u.Words)." }) $(if ($null -ne $u.People) { "$(Get-StagePlural $u.People 'person' 'people') on camera." })" } else { 'Nothing: this recording was not understood first, so its clips were found by loudness.' })
            $rows += New-StRow 'From the rules' "$(Get-StagePlural ($d.Clips.Count + @($d.Waiting).Count) 'clip') found, $(@($d.Held).Count) held back."
            $focus = ''; try { $focus = ([string](Get-ClipSettings).focus).Trim() } catch { Add-SilentError $_ }
            $rows += New-StRow 'From you' $(if ($focus) { '"' + (Get-StageShort $focus 110) + '"' } else { 'Nothing typed under "Clips to include" in Settings.' })
            if ($cl -and $cl.Seats -and [string]$cl.Seats.labeller.note.unsure) { $rows += New-StRow 'The Labeller''s note' ([string]$cl.Seats.labeller.note.unsure) '' $true }
        }
        'editor' {
            $rows += New-StRow 'From the Story writer' (& $prev 'story')
            if ($cl -and $cl.Seats -and [string]$cl.Seats.story.note.keep) { $rows += New-StRow 'It must keep' ([string]$cl.Seats.story.note.keep) }
            if ($cl -and $cl.Seats -and [string]$cl.Seats.story.note.unsure) { $rows += New-StRow 'It was unsure of' ([string]$cl.Seats.story.note.unsure) '' $true }
            $rows += New-StRow 'From the Labeller' $(if ($u) { "The words in and around the clip, $($u.Words), and where the song plays." } else { 'No words: this recording was not understood first.' })
        }
        'designer' { $rows += New-StRow 'From the Editor' (& $prev 'editor'); if ($cl -and $cl.Seats -and [string]$cl.Seats.editor.note.keep) { $rows += New-StRow 'It must keep' ([string]$cl.Seats.editor.note.keep) }; $rows += New-StRow 'From you' 'Your Brand: the caption look, the kit and the cover template.' }
        'sound' { $rows += New-StRow 'From the Designer' (& $prev 'designer'); $rows += New-StRow 'The finished file' 'Measured with the broadcast loudness meter, before and after.' }
        'gate' { $rows += New-StRow 'From Sound' (& $prev 'sound'); $rows += New-StRow 'From the Designer' (& $prev 'designer'); $rows += New-StRow 'The finished file' 'Its frames, its sound and the word times: measured, not heard.' }
        'poster' { $rows += New-StRow 'From the check' (& $prev 'gate') }
    }
    return @($rows)
}
# COPIED FROM Seat-Desk.ps1:303-318 (Show-DeskNote: the note a seat left the next one, and your own note of what to keep)
function Get-StNote([string]$seat, $cl) {
    $next = Get-CrewNextSeat $seat; $s = $null; if ($cl -and $cl.Seats) { $s = $cl.Seats.$seat }
    $rows = @(); if ($s) { foreach ($pair in @(@('Did', 'did'), @('Why', 'why'), @('Keep', 'keep'), @('Unsure', 'unsure'))) { $t = ([string]$s.note.($pair[1])) -replace "this seat's job", 'this job'; if ($t) { $rows += New-StRow $pair[0] (Get-StageShort $t 300) '' ($pair[1] -eq 'unsure') } } }
    $own = ''; if ($cl -and $cl.Meta.PSObject.Properties['seatNotes'] -and $cl.Meta.seatNotes -and $cl.Meta.seatNotes.PSObject.Properties[$seat]) { $own = [string]$cl.Meta.seatNotes.$seat.keep }
    return [ordered]@{ Title = $(if ($next) { "Its note to $(Get-CrewThe $next)" } else { 'Its note to you' }); For = $(if ($cl) { "For `"$(Get-StageShort (Get-StClipName $cl) 40)`". It goes with the clip." } else { 'There is no clip yet, so there is no note.' })
        Rows = @($rows); None = 'Nothing yet: this job has not worked on this clip.'; Keep = [ordered]@{ Show = [bool]($cl -and $next); Head = $(if ($next) { "What $(Get-CrewThe $next) must keep, in your words" } else { '' }); Value = $own; Rule = "Also make it a rule for $(Get-CrewThe $seat)"; Clip = $(if ($cl) { [string]$cl.Clip } else { '' }) } }
}
# COPIED FROM Seat-Desk.ps1:59-79 (Show-ThisRun: what the seats sent, read from the run's ledger)
function Get-StThisRun($d) {
    $rows = @(); $lines = @(); $l = Get-CrewRunLedger $d.Dir; $u = $d.Understood
    if ($l.Known) {
        $rows += New-StRow 'Calls to the AI' "$($l.Calls) of $($l.Limit)"
        if ($l.Calls) { $rows += New-StRow 'On' $l.On; $rows += New-StRow 'Sent off this PC' "the words heard, once ($($l.Lines) lines of text); $(Get-StagePlural $l.Stills 'still picture')" }
        else { $rows += New-StRow 'Sent off this PC' 'nothing'; if ($l.NotAsked) { $lines += (W $l.NotAsked) } }
        if ($l.Stayed.Count) { $rows += New-StRow 'Stayed on this PC' ($l.Stayed -join ', ') }
        if ($l.Login) { $rows += New-StRow 'Claude login used' $l.Login }
        foreach ($sw in @($l.Switches)) { $lines += (W $sw) }
    } else { $lines += 'This recording was made before the app kept a count for the jobs, so no call is on record for it. The next run writes one.' }
    if ($u) { $rows += New-StRow 'Naming a song by its sound' $(if ($u.SongBySound -match '^switched off') { 'off: nothing sent' } elseif ($u.SongBySound) { 'on: a piece of each song was sent' } else { 'not on record' }) }
    $lgs = @(); try { $lgs = @(Get-ClaudeLoginStates) } catch { Add-SilentError $_ }
    if ($lgs.Count -gt 1 -or @($lgs | Where-Object { $_.State -ne 'ready' }).Count) { foreach ($lg in $lgs) { $rows += New-StRow "Claude login: $($lg.Name)" "$($lg.Said). $($lg.UsedSaid)." } }
    $waits = switch (Get-RunWaits) { 'story' { 'A run waits for you after Story.' } 'never' { 'A run does not wait: clips that pass their check go into the post queue.' } default { 'A run waits for you before Post.' } }
    $ws = @(Get-CrewWaitSeats | ForEach-Object { Get-CrewSeatName $_ }); if ($ws.Count) { $waits += " It also stops at: $($ws -join ', ')." }
    $lines += "No video and no sound is ever sent by a job. $waits Nothing is posted without your yes."
    return [ordered]@{ Rows = @($rows); Lines = @($lines) }
}
# COPIED FROM Seat-Desk.ps1:44-56 (Show-NotesPassed)
function Get-StNotesPassed($d) {
    $named = @($d.Clips | ForEach-Object { $c = $_; [pscustomobject]@{ Clip = $c.Clip; Title = (Get-StClipName $c); Rank = $c.Rank; Meta = $c.Meta; Seats = $c.Seats } })      # AUDIT 7: the clip's name, not "Clip 3"
    return @(Get-CrewNotesPassed $named 4 | ForEach-Object { [ordered]@{ Head = "$($_.From) to $($_.To), $(Get-StageShort $_.Clip 34)"; Text = (W (Get-StageShort $_.Text 210)) } })
}

# The desk of the stage picked on the rail: COPIED FROM Clip-Stages.ps1:873-896 (Show-Stage) and Seat-Desk.ps1:350-364 (Show-Desk), 264-272 (the clip picker),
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
    $pick = @(); if ($id -notin 'understand', 'story', 'check' -and $d.Clips.Count -ge 2) { $pick = @(foreach ($c in @($d.Clips)) { [ordered]@{ Clip = [string]$c.Clip; Text = (Get-StageShort (Get-StClipName $c) 26); Full = (Get-StClipName $c); On = [bool]($cl -and $c.Clip -eq $cl.Clip) } }) }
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
    $rw = @(Get-StReadyToWatch $d); $rp = Get-StReadyToPost $r.Dir
    # COPIED FROM Clip-Stages.ps1:911-916 (the title, the crumb and the short line; AUDIT 6 and 13: "Stages: your newest recording", commas for dots)
    $whenText = if ($d.When) { $d.When.ToString('dddd d MMMM, ', $script:StInv) + $d.When.ToString('h:mm tt', $script:StInv).ToLower() } else { 'A recording' }
    $mins = 0; if ($d.Understood -and $d.Understood.Seconds -gt 0) { $mins = [int][Math]::Max(1, [Math]::Round($d.Understood.Seconds / 60.0)) }
    $subShort = (@($(if ($mins) { "$mins minute recording" }), $d.Kind, 'the same jobs for every clip') | Where-Object { $_ }) -join ', '
    $subFull = ((@($(if ($mins) { "$mins minute recording" }), $d.Kind, 'every clip goes down the same line of jobs, and each job leaves a note for the next') | Where-Object { $_ }) -join ', ') + '.'
    # COPIED FROM Clip-Stages.ps1:931 (which stage is shown first: the one waiting for you, else the first that needs you, else Story)
    $want = $Stage
    if ($script:StageOrder -notcontains $want) { $want = ''; if ($d.IsWaiting) { $want = 'story' } elseif ($d.CrewWait.Seat) { $want = Get-CrewStageOfSeat $d.CrewWait.Seat }; foreach ($id in 'check', 'sound', 'look') { if (-not $want -and [string]$d.Rail.$id.state -eq 'needs you') { $want = $id } }; if (-not $want) { $want = 'story' } }
    $needs = @(Get-StNeeds $d $rw)
    $act = @($needs | Where-Object { $_.Kind -ne 'ready' }).Count
    # COPIED FROM Clip-Stages.ps1:572-573 (the clips' heading, and the empty line)
    $head = "$(if ($d.IsWaiting) { "$(@($d.Waiting).Count) to cut, " })$(if ($d.IsWaiting) { Get-StagePlural $d.Clips.Count 'earlier clip' } else { Get-StagePlural $d.Clips.Count 'clip' })$(if (@($d.Held).Count) { ", $(@($d.Held).Count) held back" })"
    return [ordered]@{
        Empty = $false; Count = $r.All.Count; Index = $r.Index
        Recs = @($r.All | ForEach-Object { Split-Path $_ -Leaf })
        Rec = [ordered]@{ Name = $name; Title = $whenText; Crumb = $(if ($r.Index -eq 0) { 'Stages: your newest recording' } else { 'Stages: an earlier recording' }); Sub = $subShort; SubTip = $subFull; Folder = $d.Dir; IsWaiting = [bool]$d.IsWaiting; HasRecording = [bool]$d.RecordingFile }
        Main = (Get-StMain $d $rw)
        Rail = @(Get-StRail $d $rp $rw.Count); Stage = $want
        ClipsHead = $head; Rows = @(Get-StRows $d)
        ClipsEmpty = 'No clips from this recording yet.'; ClipsEmptyTip = 'Nothing was kept at Story. The reasons are under Story, below.'
        Needs = [ordered]@{ Count = $needs.Count; Act = $act; Items = @($needs); None = 'Nothing is waiting for you on this recording.' }
        ReadyToWatch = $rw.Count; ReadyToPost = $rp
        Desk = (Get-StDesk $d $want $DeskClip)
    }
}

# ---------- one clip: how it was made ----------
# COPIED FROM Clip-Stages.ps1:947-1009 (Show-Clip), 1036-1060 (Show-SendCard), 1017-1026 (the send-back seats) and Seat-Desk.ps1:385-406 (the rounds, the send-back card),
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
                if ([string]$sb.said) { $rows += New-StRow 'What happened' (Get-StageShort ([string]$sb.said) 320) '' $true }
                $back = [ordered]@{ Head = "Sent back to $(Get-CrewThe ([string]$sb.seat))"; Round = $(if ([int]$sb.round -gt 0) { "round $([int]$sb.round) of $([int]$sb.of)" } else { 'by you' }); Rows = @($rows) }
            }
        }
        [ordered]@{ Stage = $id; Title = $title; Chips = @($chips); Mark = $mark; Time = $(if ([string]$h.at) { Get-StTimeWord ([string]$h.at) } else { 'time not kept' }); TimeTip = (Get-StTimeWord ([string]$h.at) -Day); What = (W (Get-StLineWhat $h)); Why = (W ([string]$h.why)); Back = $back } })
    $now = @(foreach ($s in @(Get-StageList)) { $stg = $clip.Stages.($s.id); $draw = Get-StDraw $s.id ([string]$stg.state); [ordered]@{ Seat = (Get-CrewSeatName (Get-CrewSeatOfStage $s.id)); Word = (Get-StStateWord $draw).ToLower(); State = $draw; Line = (W ([string]$stg.line)) } })
    # the send-back card
    $stopped = ([string]$clip.Stages.check.state -eq 'needs you'); $t = Get-CrewSendBackTarget $meta
    $sb = $null; if ($meta.PSObject.Properties['sendBack']) { $sb = $meta.sendBack }
    $wantSeat = 'editor'; if ($stopped -and $t.Seat -and $script:StSeatsBack -contains [string]$t.Seat) { $wantSeat = [string]$t.Seat }
    $hint = if ($stopped -and $t.Kind -ne 'none') { W "The check stopped this clip ($(Get-StageLayoutLabel $t.Layout)). $(Get-StageShort ([string]$t.Reason) 170) $($t.Why) Send it back with a note, or pass it anyway: your call, written in its history." } else { 'Pick who should do its part again, and say what to change. The version there is now is set aside, never deleted. The AI is not called.' }
    $refused = @($clip.Made | Where-Object { -not (Get-ClipPostGate $meta $_).Ok })
    $last = ''; $lastBad = $false
    if ($sb -and [string]$sb.state -eq 'running') { $last = "Sent back to $(Get-CrewThe (Get-CrewSeatOfStage ([string]$sb.stage))) at $(Get-StTimeWord ([string]$sb.at)): being done again now, or it was stopped part-way. Send it back again if nothing changes." }
    elseif ($sb) { $with = ''; if ([string]$sb.note) { $with = ' with "' + (Get-StageShort ([string]$sb.note) 60) + '"' }; $last = "Last time ($(Get-CrewTryWord ([int]$sb.try)), $(Get-StTimeWord ([string]$sb.at) -Day)): sent back to $(Get-CrewThe (Get-CrewSeatOfStage ([string]$sb.stage)))$with. " + (Get-StageShort ([string]$sb.said) 260); $lastBad = ([string]$sb.state -eq 'failed') }
    $seats = @(foreach ($k in $script:StSendHints.Keys) {
        $the = Get-CrewThe $k
        $help = if ($k -eq 'story') { 'The rules cannot pick a different clip or write a headline, and a send-back never calls the AI. Your note is kept for the Story writer and written in the history; nothing is made again. To change the headline or hold the clip back, use the Story writer''s desk.' } else { Get-SendBackHelp (Get-CrewStageOfSeat $k) }
        [ordered]@{ Id = $k; Name = (Get-CrewSeatName $k); Hint = [string]$script:StSendHints[$k]; Help = (W $help); NoteHead = "Your note to $the"; Rule = "Make this a rule for $the"; RuleNote = "Every clip's $(Get-CrewSeatName $k) gets it from now on. You can delete it on $the's desk."; Button = "Send back to $the" } })
    return [ordered]@{
        Rec = $name; RecTitle = $whenText; Clip = [string]$clip.Clip; Name = (Get-StClipName $clip); NoHeadline = (-not $clip.Title); Sub = (Get-StSubLine $clip)
        Where = "$(if ($clip.Length -gt 0) { (Format-StLen $clip.Length) + ', ' })$($w.Head)"; WhereTip = $w.Sub
        Mini = @($mini); Still = $(if ($f) { Get-RelPath $f.FullName } else { '' }); Folder = $(if ($f) { $f.FullName } else { $d.Dir }); Versions = @($vers); VersionNote = $vnote
        Rounds = [ordered]@{ Limit = [int]$rd.Limit; ByApp = [int]$rd.ByApp; Text = (W $rtext); Stopped = [bool]$rd.Stopped }
        Legend = @($legend); Timeline = @($tl); TimelineNone = 'Nothing is on record for this clip.'
        TimelineNote = $(if (-not $clip.Kept -and $hist.Count) { 'This clip was made before the app kept a history, so these lines were worked out from its notes just now. Times are shown only where the notes kept one.' } else { '' })
        Now = @($now)
        Next = $(if (@($clip.Files).Count) { [ordered]@{ Text = 'Watch it in the Library'; Do = 'made'; Rel = $(if ($f) { Get-RelPath $f.FullName } else { '' }) } } else { [ordered]@{ Text = 'Open Found clips'; Do = 'review' } })
        Send = [ordered]@{ Hint = $hint; Stopped = [bool]($stopped -and $t.Kind -ne 'none'); Seats = @($seats); Want = $wantSeat; Pass = [bool]($refused.Count -and [string]$clip.Stages.story.state -ne 'held' -and -not ($meta.PSObject.Properties['seatWait'] -and $meta.seatWait)); Last = $last; LastBad = $lastBad }
    }
}

# COPIED FROM Clip-Stages.ps1:452-457 (Get-DirSig: what changes when a clip is made, checked or saved)
function Get-StDirSig([string]$dir) {
    $bits = @()
    foreach ($n in 'clips.json', 'moments.json', 'understanding.json', 'story.json') { $p = Join-Path $dir $n; if ([IO.File]::Exists($p)) { $bits += "$n=$([IO.File]::GetLastWriteTimeUtc($p).Ticks)" } }
    $f = Join-Path $dir 'Formatted'; if ([IO.Directory]::Exists($f)) { $bits += (@(Get-ChildItem -LiteralPath $f -File -Filter '*.mp4' -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name)=$($_.LastWriteTimeUtc.Ticks)" }) -join ',') }
    return ($bits -join ';')
}

# ---------- reading ----------
Register-ClipRoute -Method GET -Page stages -Path '/api/stages/sig' -Handler {
    param($R)
    $all = @(Get-StRecordings); $r = Resolve-StRec (Get-ClipQuery $R 'rec')
    $sig = ''; if ($r) { $sig = Get-StDirSig $r.Dir }
    try { $sig += '|seats=' + $(if ([IO.File]::Exists((Get-CrewSeatsFile))) { [IO.File]::GetLastWriteTimeUtc((Get-CrewSeatsFile)).Ticks } else { 0 }) } catch { Add-SilentError $_ }
    Out-ClipJson ([ordered]@{ Count = $all.Count; Sig = $sig })
}
Register-ClipRoute -Method GET -Page stages -Path '/api/stages' -Handler {
    param($R)
    $p = Get-StPage (Get-ClipQuery $R 'rec') (Get-ClipQuery $R 'stage') (Get-ClipQuery $R 'desk')
    if (-not $p) { return (Out-ClipError 404 'Not a recording with stages.') }
    Out-ClipJson $p
}
Register-ClipRoute -Method GET -Page stages -Path '/api/stages/clip' -Handler {
    param($R)
    $p = Get-StClipPage (Get-ClipQuery $R 'rec') (Get-ClipQuery $R 'clip')
    if (-not $p) { return (Out-ClipError 404 'Not a clip of this recording.') }
    Out-ClipJson $p
}

# ---------- what every write checks first ----------
# The recording must be one Get-StRecordings lists, and a clip one its clips.json lists. Returns @{ Dir; Data; Clip; Meta } or an Out-ClipError.
function Get-StTarget($Body, [switch]$NeedClip) {
    $name = [string]$Body.rec; if (-not $name -or $name.Length -gt 80) { return (Out-ClipError 400 'Which recording?') }
    $r = Resolve-StRec $name; if (-not $r) { return (Out-ClipError 404 'Not a recording with stages.') }
    $d = Get-RecordingStages $r.Dir; $o = @{ Dir = $r.Dir; Name = (Split-Path $r.Dir -Leaf); Data = $d; Clip = $null; Meta = (Join-Path $r.Dir 'clips.json') }
    if ($NeedClip) { $base = [string]$Body.clip; if (-not $base -or $base.Length -gt 200) { return (Out-ClipError 400 'Which clip?') }; $o.Clip = Get-StClip $d $base; if (-not $o.Clip) { return (Out-ClipError 404 'Not a clip of this recording.') } }
    return $o
}
function Test-StRefused($t) { return ($t -is [hashtable] -and $t.ClipReply) }
function Get-StInt($v, [int]$Min, [int]$Max) { $n = 0; if ($null -eq $v -or -not [int]::TryParse([string]$v, [ref]$n) -or $n -lt $Min -or $n -gt $Max) { return $null }; return $n }
function Get-StText($v, [int]$Max) { if ($null -ne $v -and -not ($v -is [string])) { return $null }; $s = [string]$v; if ($s.Length -gt $Max) { return $null }; return $s }
function Get-StSaid($res, [string]$what) { $ok = [bool]$res.Ok; return @{ Ok = $ok; Said = (W ([string]$res.Said)); Log = "${what}: $([string]$res.Said)" } }

# ---------- writing: your own calls, each recorded as yours ----------
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/story-choice' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $ch = [string]$R.Body.choice; if ($ch -notin 'held', 'kept') { return (Out-ClipError 400 'The choice is held or kept.') }
    $ok = Use-ClipLock { [bool](Set-ClipStoryChoice $t.Meta ([string]$t.Clip.Clip) $ch) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'It already was.' }) }
    Out-ClipDone "$($t.Clip.Clip): $(if ($ch -eq 'held') { 'held back at Story by you' } else { 'kept again at Story by you' }) (clips.json storyChoice)" @{ Ok = $true; Said = $(if ($ch -eq 'held') { 'Held back, by you.' } else { 'Kept again, by you.' }) }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/wait-choice' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    $rank = Get-StInt $R.Body.rank 1 999; if ($null -eq $rank) { return (Out-ClipError 400 'Which clip, by its number?') }
    $ch = [string]$R.Body.choice; if ($ch -notin 'held', 'kept') { return (Out-ClipError 400 'The choice is held or kept.') }
    $ok = Use-ClipLock { [bool](Set-StoryWaitingChoice $t.Dir $rank $ch) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Nothing changed.' }) }
    Out-ClipDone "$($t.Name): moment $rank $(if ($ch -eq 'held') { 'held back at Story by you, before it was cut' } else { 'kept again at Story by you' }) (story.json)" @{ Ok = $true; Said = $(if ($ch -eq 'held') { 'Held back, by you.' } else { 'Kept again, by you.' }) }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/held-keep' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    $at = 0.0; if (-not [double]::TryParse([string]$R.Body.at, [Globalization.NumberStyles]::Float, $script:StInv, [ref]$at) -or $at -lt 0 -or $at -gt 86400) { return (Out-ClipError 400 'Where in the recording?') }
    if (-not ($R.Body.keep -is [bool])) { return (Out-ClipError 400 'Keep it, true or false.') }
    $keep = [bool]$R.Body.keep
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story: keeping a held-back moment now cuts and makes it (Keep it: cut and make it now).') }
    $ok = Use-ClipLock { [bool](Set-StoryHeldKeep $t.Dir $at $keep) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Nothing changed.' }) }
    Out-ClipDone "$($t.Name): the held-back moment at $at s $(if ($keep) { 'will be cut with the rest: kept by you over the rules' } else { 'is left held back again' }) (story.json)" @{ Ok = $true; Said = $(if ($keep) { 'Kept, by you: it is cut with the rest.' } else { 'Left held back.' }) }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/headline' -MaxBody 2048 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $text = Get-StText $R.Body.text 60; if ($null -eq $text) { return (Out-ClipError 400 'A headline is text, 60 letters at most.') }
    $res = Use-ClipLock { Set-CrewHeadline $t.Meta ([string]$t.Clip.Clip) $text }
    $s = Get-StSaid $res "$($t.Clip.Clip): headline by you"
    Out-ClipDone $(if ($s.Ok) { "$($s.Log) (clips.json title)" } else { '' }) @{ Ok = $s.Ok; Said = $s.Said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/wait-headline' -MaxBody 2048 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    $rank = Get-StInt $R.Body.rank 1 999; if ($null -eq $rank) { return (Out-ClipError 400 'Which clip, by its number?') }
    $text = Get-StText $R.Body.text 60; if ($null -eq $text) { return (Out-ClipError 400 'A headline is text, 60 letters at most.') }
    $res = Use-ClipLock { Set-StoryWaitingTitle $t.Dir $rank $text }
    $s = Get-StSaid $res "moment ${rank}: headline by you"
    Out-ClipDone $(if ($s.Ok) { "$($s.Log) (story.json)" } else { '' }) @{ Ok = $s.Ok; Said = $s.Said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/move' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $by = Get-StInt $R.Body.by -1 1; if ($null -eq $by -or $by -eq 0) { return (Out-ClipError 400 'Up (-1) or down (1).') }
    $ok = Use-ClipLock { [bool](Move-CrewRank $t.Dir ([string]$t.Clip.Clip) $by) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = $(if ($by -lt 0) { 'It is already first.' } else { 'It is already last.' }) }) }
    Out-ClipDone "$($t.Clip.Clip): moved $(if ($by -lt 0) { 'up' } else { 'down' }) by you (clips.json rank)" @{ Ok = $true; Said = "Moved $(if ($by -lt 0) { 'up' } else { 'down' }). The order is yours now." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/wait-move' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    $rank = Get-StInt $R.Body.rank 1 999; if ($null -eq $rank) { return (Out-ClipError 400 'Which clip, by its number?') }
    $by = Get-StInt $R.Body.by -1 1; if ($null -eq $by -or $by -eq 0) { return (Out-ClipError 400 'Up (-1) or down (1).') }
    $ok = Use-ClipLock { [bool](Move-StoryWaiting $t.Dir $rank $by) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'It cannot move that way.' }) }
    Out-ClipDone "moment ${rank}: moved $(if ($by -lt 0) { 'up' } else { 'down' }) by you (story.json)" @{ Ok = $true; Said = "Moved number $rank $(if ($by -lt 0) { 'up' } else { 'down' }). The clips are cut in your order." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/cut' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $act = [string]$R.Body.act
    if ($act -cnotin 'putBack', 'takeOut', 'startEarlier', 'startLater', 'endEarlier', 'endLater') { return (Out-ClipError 400 'Not a change to a cut.') }
    $index = 0; $from = 0.0; $to = 0.0
    if ($act -eq 'putBack') { $index = Get-StInt $R.Body.index 1 999; if ($null -eq $index) { return (Out-ClipError 400 'Which stretch, by its number?') } }
    if ($act -eq 'takeOut') {
        $a = Read-StClock (Get-StText $R.Body.from 12); $b = Read-StClock (Get-StText $R.Body.to 12)
        if ($null -eq $a -or $null -eq $b) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Type both times as they stand in the cut list, such as 4:12 and 4:15.5.' }) }
        $from = [double]$a; $to = [double]$b
    }
    $res = Use-ClipLock { Edit-CrewCut $t.Meta ([string]$t.Clip.Clip) $act $index $from $to 1 }
    $s = Get-StSaid $res "$($t.Clip.Clip): $act by you"
    Out-ClipDone $(if ($s.Ok) { "$($s.Log) (clips.json moment)" } else { '' }) @{ Ok = $s.Ok; Said = $s.Said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/top' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    $top = [string]$R.Body.top; if ($top -cnotin 'left', 'right') { return (Out-ClipError 400 'Left or right.') }
    $res = Use-ClipLock { Set-CrewTop $t.Dir $top }
    $s = Get-StSaid $res "who is on top: the person on the $top, chosen by you"
    Out-ClipDone "$($s.Log) (settings.json reactionTop)" @{ Ok = $s.Ok; Said = $s.Said }
}
function Test-StSeat([string]$seat) { return ($script:CrewOrder -ccontains $seat) }
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/seat-who' -MaxBody 512 -Handler {
    param($R)
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat)) { return (Out-ClipError 400 'Not a job.') }
    $who = [string]$R.Body.who; if ($who -cnotin 'ai', 'rules', 'you') { return (Out-ClipError 400 'The AI, the rules or you.') }
    try { Use-ClipLock { Set-CrewSeatWho $seat $who } } catch { return (Out-ClipError 400 (W $_.Exception.Message)) }
    Out-ClipDone "seats: $seat is now worked by $who, set by you (the seats file)" @{ Ok = $true; Said = "$(Get-CrewSeatName $seat) is now worked by $(([string]$script:CrewWhoWord[$who]).ToLower()), from the next run on. What is already made stays as it is." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/rule-add' -MaxBody 2048 -Handler {
    param($R)
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat) -or $seat -eq 'ops') { return (Out-ClipError 400 'Not a job that takes rules.') }
    $text = Get-StText $R.Body.text 300; if ($null -eq $text -or -not $text.Trim()) { return (Out-ClipError 400 'A rule is text, 300 letters at most.') }
    $ok = Use-ClipLock { [bool](Add-CrewSeatRule $seat $text.Trim()) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'That rule is already there.' }) }
    Out-ClipDone "a rule for $(Get-CrewThe $seat) by you: $($text.Trim()) (the seats file)" @{ Ok = $true; Said = "That is now a rule for $(Get-CrewThe $seat), and for no other job." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/rule-remove' -MaxBody 2048 -Handler {
    param($R)
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat)) { return (Out-ClipError 400 'Not a job.') }
    $rule = Get-StText $R.Body.rule 300; if ($null -eq $rule -or -not $rule) { return (Out-ClipError 400 'Which rule?') }
    if (@((Get-CrewSeat $seat).rules) -cnotcontains $rule) { return (Out-ClipError 404 'Not a rule of this job.') }
    $ok = Use-ClipLock { [bool](Remove-CrewSeatRule $seat $rule) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Nothing changed.' }) }
    Out-ClipDone "a rule of $(Get-CrewThe $seat) deleted by you: $rule (the seats file)" @{ Ok = $true; Said = 'The rule was deleted.' }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/keep-note' -MaxBody 2048 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat) -or $seat -eq 'ops' -or -not (Get-CrewNextSeat $seat)) { return (Out-ClipError 400 'Not a job with a next job.') }
    $text = Get-StText $R.Body.text 300; if ($null -eq $text) { return (Out-ClipError 400 'A note is text, 300 letters at most.') }
    $rule = $false; if ($null -ne $R.Body.rule) { if (-not ($R.Body.rule -is [bool])) { return (Out-ClipError 400 'Make it a rule, true or false.') }; $rule = [bool]$R.Body.rule }
    $base = [string]$t.Clip.Clip; $text = $text.Trim()
    $res = Use-ClipLock { $ok = [bool](Set-CrewSeatNote $t.Meta $base $seat $text); $r2 = $false; if ($rule -and $text) { $r2 = [bool](Add-CrewSeatRule $seat $text) }; @{ Ok = $ok; Rule = $r2 } }
    $said = $(if ($res.Ok) { 'Your note is written down, as yours, and goes with the clip.' } else { 'That is the note it already has.' }) + $(if ($res.Rule) { " It is now a rule for $(Get-CrewThe $seat), and for no other job." } else { '' })
    if (-not $res.Ok -and -not $res.Rule) { return (Out-ClipDone '' @{ Ok = $false; Said = $said }) }
    Out-ClipDone "${base}: note at $(Get-CrewThe $seat) by you: $text$(if ($res.Rule) { ' (also a rule)' }) (clips.json seatNotes)" @{ Ok = $true; Said = $said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/pass-anyway' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $base = [string]$t.Clip.Clip
    # COPIED FROM Clip-Stages.ps1:1082-1088 (Set-PassAnyway: each version the rule refuses gets your yes)
    $n = Use-ClipLock { $k = 0; foreach ($lay in @($t.Clip.Made)) { if (-not (Get-ClipPostGate (Read-StageMeta $t.Meta $base) $lay).Ok) { [void](Set-ClipPostAnyway $t.Meta $base $lay); $k++ } }; $k }
    if (-not $n) { return (Out-ClipDone '' @{ Ok = $false; Said = 'No version of it is refused, so there is nothing to pass.' }) }
    Out-ClipDone "${base}: passed for posting anyway by you ($n version(s)) (clips.json postAnyway)" @{ Ok = $true; Said = 'Passed anyway, by you. It is written in the history. Save it as ready to post in the Library, under Finished.' }
}

# ---------- the long jobs ----------
# Today's page starts these as hidden child processes of Windows PowerShell (Clip-Stages.ps1:689, 699, 1067; Seat-Desk.ps1:377) and watches them exit on a 3 s
# timer. Here each is a registered job: Start-ClipChild runs the same script with the same arguments under the server's own PowerShell, no window.
function Start-StJob([string]$Script, [string[]]$Arguments, [string]$Note, [string]$ResultFile = '') {
    if ($ClipShared.TestHooks -and $env:CLIPSTUDIO_WEB_STAGES_STANDIN -eq '1') {
        $res = $ResultFile; if (-not $res) { $res = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-stages-standin-' + [Guid]::NewGuid().ToString('N') + '.json') }
        $sec = '2'; if ($env:CLIPSTUDIO_WEB_STAGES_STANDIN_SECONDS) { $sec = [string]$env:CLIPSTUDIO_WEB_STAGES_STANDIN_SECONDS }
        $r = Start-ClipChild 'Tests/Web-Test-Job.ps1' @('-Seconds', $sec, '-ExitCode', '0', '-ResultFile', $res)
        $r.ResultFile = $res; $r.Note = "STANDIN $Script $(@($Arguments | ForEach-Object { ConvertTo-ClipArg ([string]$_) }) -join ' ') | $Note"; return $r
    }
    $r = Start-ClipChild $Script $Arguments; $r.ResultFile = $ResultFile; $r.Note = $Note; return $r
}
Register-ClipJob -Page stages -Name rest -Key { param($Body) 'rec:' + [string]$Body.rec } -Start {
    param($Body)
    $t = Get-StTarget $Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    if (-not $t.Data.RecordingFile -or -not [IO.File]::Exists($t.Data.RecordingFile)) { return (Out-ClipError 404 'The recording is no longer where it was, so the rest cannot be done. Nothing was changed.') }
    Start-StJob 'Find-Highlights.ps1' @('-Path', $t.Data.RecordingFile, '-FromCut') "$($t.Name): Hand on to the Editor, pressed by you: carrying on from Cut"
}
Register-ClipJob -Page stages -Name keep-held -Key { param($Body) 'rec:' + [string]$Body.rec } -Start {
    param($Body)
    $t = Get-StTarget $Body; if (Test-StRefused $t) { return $t }
    $at = 0.0; if (-not [double]::TryParse([string]$Body.at, [Globalization.NumberStyles]::Float, $script:StInv, [ref]$at) -or $at -lt 0 -or $at -gt 86400) { return (Out-ClipError 400 'Where in the recording?') }
    if ($t.Data.IsWaiting) { return (Out-ClipError 409 'A run is waiting after Story: keep it there, and it is cut with the rest.') }
    $h = @($t.Data.Held | Where-Object { [Math]::Abs([double]$_.at - $at) -lt 0.26 }) | Select-Object -First 1
    if (-not $h) { return (Out-ClipError 404 'Not a held-back moment of this recording.') }
    if (-not $t.Data.RecordingFile -or -not [IO.File]::Exists($t.Data.RecordingFile)) { return (Out-ClipError 404 'The recording is no longer where it was, so it cannot be cut.') }
    Start-StJob 'Find-Highlights.ps1' @('-Path', $t.Data.RecordingFile, '-KeepHeld', $at.ToString('0.0', $script:StInv)) "$($t.Name): keeping the held-back moment at $at s, by you: it is being cut and made now"
}
Register-ClipJob -Page stages -Name hand-on -Key { param($Body) 'rec:' + [string]$Body.rec } -Start {
    param($Body)
    $t = Get-StTarget $Body; if (Test-StRefused $t) { return $t }
    $cw = $t.Data.CrewWait; if (-not ($cw.Seat -or $cw.Dirty.Count)) { return (Out-ClipError 409 'Nothing is waiting at a desk, and nothing you changed is waiting to be made.') }
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clip-handon-' + [Guid]::NewGuid().ToString('N') + '.json')
    Start-StJob 'Seat-Run.ps1' @('-HandOn', '-Dir', $t.Dir, '-ResultFile', $res) "$($t.Name): Hand on, pressed by you" $res
}
Register-ClipJob -Page stages -Name send-back -Key { param($Body) 'clip:' + [string]$Body.rec + '|' + [string]$Body.clip } -Start {
    param($Body)
    $t = Get-StTarget $Body -NeedClip; if (Test-StRefused $t) { return $t }
    $seat = [string]$Body.seat; if ($script:StSeatsBack -cnotcontains $seat) { return (Out-ClipError 400 'Send it back to the Story writer, the Editor, the Designer, Sound or the check.') }
    $note = Get-StText $Body.note 600; if ($null -eq $note) { return (Out-ClipError 400 'A note is text, 600 letters at most.') }
    $rule = $false; if ($null -ne $Body.rule) { if (-not ($Body.rule -is [bool])) { return (Out-ClipError 400 'Make it a rule, true or false.') }; $rule = [bool]$Body.rule }
    $note = $note.Trim(); $rule = ($rule -and [bool]$note)
    # COPIED FROM Clip-Stages.ps1:1061-1072 (Start-SendBack: the note goes in a file, the answer comes back in a result file)
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clip-sendback-' + [Guid]::NewGuid().ToString('N') + '.json'); $nf = $res -replace '\.json$', '.txt'
    [IO.File]::WriteAllText($nf, $note, (New-Object Text.UTF8Encoding($false)))
    $a = @('-SendBack', '-MetaFile', $t.Meta, '-Clip', [string]$t.Clip.Clip, '-Seat', $seat, '-NoteFile', $nf, '-ResultFile', $res); if ($rule) { $a += '-MakeRule' }
    Start-StJob 'Seat-Run.ps1' $a "$($t.Clip.Clip): sent back to $(Get-CrewThe $seat) by you, with the note `"$note`"$(if ($rule) { ', which is also made a rule for that seat' })" $res
}
