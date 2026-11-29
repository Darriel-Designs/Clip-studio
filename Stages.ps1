# The seven stages every clip goes through, and the record kept of them.
#
#   Understand, Story      work on the whole recording
#   Cut, Look, Sound, Check, Post      work on one clip at a time
#
# Each clip's entry in clips.json carries three things, written ONLY through Update-ClipMeta (Common.ps1):
#   stage      where the clip is now: the first stage that is not done
#   stages     for each of the seven: state ("done", "needs you", "held", "to do again" after the clip was sent back to
#              an earlier stage, "not done yet", or "not used" for a kind of video the stage does not work on), a line in plain words saying what it did, and who decided (by)
#   history    one line each time a stage acted: at (when, or "" when no time was kept), stage, who ("measured",
#              "the rules", "the AI" or "you"), what, why, for a finished version its layout, and for a check its mark
#              ("passed" or "stopped"). The list only grows:
#              when a stage acts again and says something new, a new line is added with try 2, 3 ...
#
# Almost all of it is DERIVED from what the steps already write: understanding.json, the clip's "moment" (its pieces,
# cuts and reasons), "map_<layout>", "drawn_<layout>", "check_<layout>". Nothing here measures or judges anything.
# The one thing the steps did not keep was the sound level before and after, so the clip maker hands each levelling
# result to Set-StageLevel and it is kept as "level_<layout>".
#
# Who writes the record:
#   Find-Highlights.ps1    Save-RecordingStages, once the found clips and their notes are written
#   Convert-Clip.ps1       Save-ClipStageNotes, after each finished version is checked
#   a page                 Set-ClipStoryChoice (hold a moment back, keep it again) and Add-ClipHistory, when you decide
#                          something yourself
#   Send-Back.ps1          a clip sent back to a stage with a note: "sendBack" (the stage, the note, and whether doing it
#                          again has finished) and a history line for that stage with the next try number, as you
# A clip made before this existed has no record. Get-ClipStageRecord works the same answer out without writing it.
#
# Dot-source after Common.ps1. No window, no ffmpeg, nothing leaves the PC. ASCII-only source.

$script:StageOrder = @('understand', 'story', 'cut', 'look', 'sound', 'check', 'post')
$script:StageStates = @('done', 'needs you', 'held', 'to do again', 'not done yet', 'not used')
$script:StageWhos = @('measured', 'the rules', 'the AI', 'you')
$script:StageInv = [Globalization.CultureInfo]::InvariantCulture
$script:StageLayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
$script:StageInfo = @{
    understand = @{ title = 'Understand'; scope = 'recording'
        does = 'Watches and listens to the whole recording before anything is picked.'
        refuses = 'A song it cannot name stays blank. It never guesses a name.'
        notYet = 'Who is speaking is worked out for two people on camera only. A wrong song name cannot be put right here yet.' }
    story = @{ title = 'Story'; scope = 'recording'
        does = 'Picks the clips worth making, and holds back the ones that are not.'
        refuses = 'A clip that never shows what is being reacted to, or that only makes sense with talk the viewer never saw.'
        notYet = 'The Story writer''s own plan and rules are not sent yet: the AI is still sent the app''s one combined plan. Joining two clips and adding a clip yourself are not here yet. A held-back clip you keep is cut as the rules had built it, or the plain way when they had built nothing.' }
    cut = @{ title = 'Cut'; scope = 'clip'
        does = 'Decides exactly what is in the clip: where it opens, what is taken out, where it ends.'
        refuses = 'A clip that does not open on its best part, or that ends in the middle of a sentence.'
        notYet = 'The Editor has no AI call of its own yet. Sent back with a note, the rules act on plain instructions only (shorter, start or end earlier or later, drop the last sentence); anything else needs the AI, which a send back never calls. A set-up from minutes earlier is not brought in yet.' }
    look = @{ title = 'Look'; scope = 'clip'
        does = 'Puts on the headline, captions, lyric line, song card and cover, in your Brand.'
        refuses = 'A headline made from what was heard, captions that are the song''s words, a song card with a guessed name.'
        notYet = 'The Designer has no AI call yet: nobody chooses the headline''s line breaks or the cover frame. A missing headline does not stop the clip yet: it is marked here, and you type one at the Story writer''s desk or in Found clips.' }
    sound = @{ title = 'Sound'; scope = 'clip'
        does = 'Brings the clip to the level other clips play at.'
        refuses = 'A level it could not reach or could not measure is said, never hidden.'
        notYet = 'The song and the talk are not measured apart yet, and how loud the song sits under the talk has no control yet.' }
    check = @{ title = 'Check'; scope = 'clip'
        does = 'Tests the finished clip against a fixed list, before you see it as finished.'
        refuses = 'Any failed check, and any check it could not run. The clip is marked Needs a look.'
        notYet = 'Measured only: a check cannot hear a bad join.' }      # AUDIT L10 (11-28): was 35 words ending "only the measured checks decide"
    post = @{ title = 'Post'; scope = 'clip'
        does = 'Queues the clip to post; you post it from the Post page.'
        refuses = 'A clip whose check failed or was never run, and a clip you held back. Nothing is posted without your yes.'
        notYet = 'The Poster is not a job with a call of its own yet: captions are drafted on the Post page, as before. You can overrule the rule for one clip ("post it anyway"); that is written in its history as yours. TikTok only: Reels and Shorts are not here yet.' }
}

# The seven stages, in order, with what each does in plain words.
function Get-StageList {
    $n = 0
    foreach ($id in $script:StageOrder) {
        $n++; $i = $script:StageInfo[$id]
        [pscustomobject]@{ id = $id; number = $n; title = [string]$i.title; scope = [string]$i.scope; does = [string]$i.does; refuses = [string]$i.refuses; notYet = [string]$i.notYet }
    }
}
function Get-StageTitle([string]$id) { if ($script:StageInfo.ContainsKey($id)) { return [string]$script:StageInfo[$id].title }; return $id }
function Get-StageClock([double]$sec) { $t = [TimeSpan]::FromSeconds([Math]::Max(0.0, $sec)); return ('{0}:{1:00}' -f [int][Math]::Floor($t.TotalMinutes), $t.Seconds) }
function Get-StageNum([double]$x, [string]$fmt = '0.0') { return $x.ToString($fmt, $script:StageInv) }
function Get-StageList2($v) { return @($v | ForEach-Object { $_ } | Where-Object { $null -ne $_ }) }      # a list read from JSON, whatever its length
function Get-StagePlural([int]$n, [string]$one, [string]$many = '') { if (-not $many) { $many = $one + 's' }; if ($n -eq 1) { return "1 $one" }; return "$n $many" }
function Get-StageShort([string]$s, [int]$max = 140) { $s = ([string]$s).Trim(); if ($s.Length -le $max) { return $s }; return ($s.Substring(0, $max).TrimEnd() + '...') }
function Read-StageJson([string]$path) {
    if (-not $path -or -not [IO.File]::Exists($path)) { return $null }
    try { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-ClipJson) } catch { Add-SilentError $_; return $null }
}
# Who decided, in the four words the record uses. What a step wrote as "measured" for a CHOICE (keep this moment, cut
# this pause) is the plain rules at work on a measurement, so a choice is given to "the rules"; a fact stays "measured".
function Get-StageWho([string]$by, [switch]$Choice) {
    $b = ([string]$by).Trim().ToLower()
    if ($b -eq 'you') { return 'you' }
    if ($b -match '^(the )?ai$|^opus$|^claude$') { return 'the AI' }
    if ($b -match 'rule' -or $b -eq 'bot') { return 'the rules' }
    if ($Choice) { return 'the rules' }
    return 'measured'
}
function Get-StageSongLabel($song) {
    if (-not $song) { return '' }
    if ([string]$song.title) { return ('"' + [string]$song.title + '"' + $(if ([string]$song.artist) { " by $([string]$song.artist)" } else { '' })) }
    return 'a song the app could not name'
}
function Get-StageLayoutLabel([string]$layout) { if ($script:StageLayoutName.ContainsKey($layout)) { return [string]$script:StageLayoutName[$layout] }; return $layout }
# The finished versions a clip's notes speak of (hook, gameplay ...), plus any the caller found on disk.
function Get-StageLayouts($meta, [string[]]$Made = @()) {
    $l = @()
    if ($meta) { foreach ($p in $meta.PSObject.Properties) { if ($p.Name -match '^(check|drawn|level)_([a-z]+)$' -and $p.Value) { $l += $Matches[2] } } }
    return @(@($l) + @($Made | Where-Object { $_ }) | Select-Object -Unique)
}
# What a clip's checks came to over all of its finished versions: how many checks passed, of how many, and how many failed.
# Put in one line on the Stages page as "N of M checks passed". A version that was never checked adds nothing.
function Get-ClipChecksSummary($clip) {
    $pass = 0; $total = 0; $fail = 0
    foreach ($lay in @(@($clip.Made) + @(Get-StageLayouts $clip.Meta) | Where-Object { $_ } | Select-Object -Unique)) {
        $ck = $null; if ($clip.Meta -and $clip.Meta.PSObject.Properties["check_$lay"]) { $ck = $clip.Meta."check_$lay" }; if (-not $ck) { continue }
        $all = @(Get-StageList2 $ck.checks); $total += $all.Count; $pass += @($all | Where-Object { [string]$_.result -eq 'pass' }).Count; $fail += @($all | Where-Object { [string]$_.result -eq 'fail' }).Count
    }
    return [pscustomobject]@{ Pass = $pass; Total = $total; Fail = $fail }
}
function New-StageLine([string]$stage, [string]$who, [string]$what, [string]$why = '', [string]$at = '', [string]$key = '', [string]$layout = '', [string]$mark = '', [string]$to = '') {
    return [pscustomobject][ordered]@{ at = $at; stage = $stage; who = $who; what = $what; why = $why; layout = $layout; key = $(if ($key) { $key } else { $stage }); try = 1; mark = $mark; to = $to }
}
function New-StageState([string]$state, [string]$line, [string]$by = '') { return [pscustomobject][ordered]@{ state = $state; line = $line; by = $by } }
# A stage that is yours to act on now (waiting at its seat's desk, or changed by you and not made again): the state and
# the line say so, and what the stage had really done is kept beside them (work, workBy, workState) for the seat's note.
function Set-StageOver($was, [string]$state, [string]$line) {
    return [pscustomobject][ordered]@{ state = $state; line = $line; by = 'you'; work = [string]$was.line; workBy = [string]$was.by; workState = [string]$was.state }
}

# What the understanding of a recording comes to, for the Understand stage. $null when the recording was not understood.
function Get-StageUnderstanding($u) {
    if (-not $u) { return $null }
    $songs = @(Get-StageList2 $u.songs); $named = @($songs | Where-Object { [string]$_.title })
    $wordCount = 0; $phraseCount = 0; $wordTimes = $false; $ear = ''
    if ($u.transcript) { $wordCount = @(Get-StageList2 $u.transcript.words).Count; $phraseCount = @(Get-StageList2 $u.transcript.phrases).Count; $wordTimes = [bool]$u.transcript.wordTimes; $ear = [string]$u.transcript.ear }
    $words = if ($wordCount -and $wordTimes) { 'heard one by one' } elseif ($phraseCount) { 'heard as timed phrases' } else { 'not heard' }
    $people = $null; $peopleBy = ''; if ($u.people -and $null -ne $u.people.count) { $people = [int]$u.people.count; $peopleBy = [string]$u.people.by }
    $told = $false; $speakWhy = ''; if ($u.speakers) { $told = [bool]$u.speakers.told; $speakWhy = [string]$u.speakers.why }
    $spLines = 0; $spTold = 0; $spBy = ''; if ($u.speakers -and $u.speakers.PSObject.Properties['lines']) { $spLines = [int]$u.speakers.lines; $spTold = [int]$u.speakers.linesTold; $spBy = [string]$u.speakers.method }
    $secs = 0.0; if ($u.recording -and $u.recording.seconds) { $secs = [double]$u.recording.seconds }
    $bySound = ''; if ($u.tools) { $bySound = [string]$u.tools.songBySound }
    return [pscustomobject]@{ Songs = $songs; SongCount = $songs.Count; Named = $named.Count; People = $people; PeopleBy = $peopleBy; Words = $words; WordCount = $wordCount; PhraseCount = $phraseCount
                              SpeakersTold = $told; SpeakersWhy = $speakWhy; SpeakersLines = $spLines; SpeakersLinesTold = $spTold; SpeakersBy = $spBy; Seconds = $secs; Made = [string]$u.made; Ear = $ear; SongBySound = $bySound
                              Mixed = [bool]($u.transcript -and [string]$u.transcript.track -eq 'mixed') }
}

# ---------- one clip ----------
# The stages of one clip and the history lines its notes give, worked out from what the steps already wrote.
#   $meta   the clip's entry in clips.json           $u     the recording's understanding.json, or $null
#   $dir    the recording's clips folder (for the time the found clip was cut); may be ''
#   $Made   layouts of finished versions found on disk, for clips made before notes were kept
# Returns stage, stages and lines (the derived history lines). Writes nothing.
function Get-ClipStageRecord($meta, $u, [string]$dir = '', [string[]]$Made = @()) {
    $st = [ordered]@{}; $lines = @()
    $clip = [string]$meta.clip; $mo = $meta.moment; $source = [string]$meta.source
    $layouts = @(Get-StageLayouts $meta $Made)
    $foundAt = ''
    if ($dir -and $clip) { $ff = Join-Path $dir "$clip.mp4"; if ([IO.File]::Exists($ff)) { $foundAt = ([IO.File]::GetLastWriteTime($ff)).ToString('s') } }
    $songNote = $meta.song; $songLabel = Get-StageSongLabel $(if ($mo -and $mo.song) { $mo.song } else { $songNote })

    # 1 Understand
    $uf = Get-StageUnderstanding $u
    if (-not $uf) {
        $st.understand = New-StageState 'not used' 'The recording was not understood first, so this clip was found by loudness.'
    } else {
        $st.understand = New-StageState 'done' ("$(Get-StagePlural $uf.SongCount 'song') found, $($uf.Named) named; " + $(if ($null -ne $uf.People) { "$(Get-StagePlural $uf.People 'person' 'people') on camera; " } else { '' }) + "words $($uf.Words).") 'measured'
        $what = "The whole recording was understood before anything was picked: $(Get-StagePlural $uf.SongCount 'song'), $(if ($null -ne $uf.People) { "$(Get-StagePlural $uf.People 'person' 'people') on camera" } else { 'nobody counted on camera' }), words $($uf.Words)."
        $why = ''
        $sid = 0; if ($mo -and $mo.song) { $sid = [int]$mo.song.id } elseif ($songNote) { $sid = [int]$songNote.id }
        $full = $uf.Songs | Where-Object { [int]$_.id -eq $sid } | Select-Object -First 1
        if ($full) {
            $parts = @(Get-StageList2 $full.parts)
            $what = "$(if ([string]$full.title) { Get-StageSongLabel $full } else { 'A song the app could not name' })$(if ($parts.Count) { " plays from $(Get-StageClock ([double]$parts[0].start)) to $(Get-StageClock ([double]$parts[-1].end)) of the recording" } else { ' plays in the recording' })."
            $why = if ([string]$full.title) { "How the name is known: $([string]$full.titleBy)." } else { 'No name could be read off the player on screen, and a name is never guessed.' }
        }
        $lines += New-StageLine 'understand' 'measured' $what $why $uf.Made 'understand'
    }

    # 2 Story
    $heldByYou = ($meta.PSObject.Properties['storyChoice'] -and [string]$meta.storyChoice.choice -eq 'held')
    $keptYou = [bool]($meta.PSObject.Properties['keptOver'] -and $meta.keptOver)      # the rules had held it back, and you kept it
    # which Claude login the AI's call went through, and a login passed over because it was out of usage (written by the finder)
    $aiLogin = ''; $aiSwitch = ''; $aiFrom = $(if ($mo -and $mo.PSObject.Properties['aiLogin']) { $mo } elseif ($meta.PSObject.Properties['aiLogin']) { $meta } else { $null })
    if ($aiFrom) { $aiLogin = [string]$aiFrom.aiLogin; if ($aiFrom.PSObject.Properties['aiSwitch']) { $aiSwitch = [string]$aiFrom.aiSwitch } }
    if ($mo) {
        $who = Get-StageWho ([string]$mo.decidedBy) -Choice
        $songS = 0; if ($null -ne $mo.songSeconds) { $songS = [int][Math]::Round([double]$mo.songSeconds) }
        $line = "Kept: the reaction to $songLabel. $songS s of the song, then what is said after it."
        $what = "Kept it as a clip: the reaction to $songLabel ($songS s of the song, then the talk after it, $([int][Math]::Round([double]$mo.length)) s in all)."
        $why = (@([string]$mo.standsAlone, $(if ([string]$mo.nominatedBy) { "Nominated because $([string]$mo.nominatedBy)." } else { '' })) | Where-Object { $_ }) -join ' '
        if ($keptYou) { $who = 'you'; $line = 'Kept by you, though the rules had held it back: ' + $line.Substring(6); $why = "The rule had said: $([string]$meta.keptOver.rule) You overruled it." }
        if ($who -eq 'the AI' -and $aiLogin) { $why = (@("Story writer, the AI, through $aiLogin.", $why) | Where-Object { $_ }) -join ' ' }
        $st.story = New-StageState 'done' $line $who
        $lines += New-StageLine 'story' $who $what $why $foundAt 'story'
        if ($who -eq 'the AI' -and $aiSwitch) { $lines += New-StageLine 'story' 'the rules' $aiSwitch 'A Claude login that is out of usage is passed over until it is back.' $foundAt 'story:login' }
    } else {
        $who = if ($source -eq 'you') { 'you' } elseif ($source -eq 'opus') { 'the AI' } else { 'the rules' }
        $at = ''; if ($null -ne $meta.recStart) { $at = " at $(Get-StageClock ([double]$meta.recStart)) of the recording" }
        $line = if ($source -eq 'you') { "Kept: you clipped it live with a hotkey$at." } elseif ($source -eq 'opus') { "Kept: the AI picked this clip$at." } else { "Kept: picked by loudness$at." }
        if ($keptYou) { $who = 'you'; $line = "Kept by you$at, though the rules had held it back." }
        $st.story = New-StageState 'done' $line $who
        $whyP = [string]$meta.why; if ($who -eq 'the AI' -and $aiLogin) { $whyP = (@("Story writer, the AI, through $aiLogin.", $whyP) | Where-Object { $_ }) -join ' ' }
        $lines += New-StageLine 'story' $who "Picked this clip$at." $whyP $foundAt 'story'
        if ($who -eq 'the AI' -and $aiSwitch) { $lines += New-StageLine 'story' 'the rules' $aiSwitch 'A Claude login that is out of usage is passed over until it is back.' $foundAt 'story:login' }
    }
    if ($heldByYou) { $st.story = New-StageState 'held' 'You held this clip back. It is kept, and stays out of the way until you keep it again.' 'you' }

    # 3 Cut
    if ($mo) {
        $pieces = @(Get-StageList2 $mo.pieces); $cuts = @(Get-StageList2 $mo.cuts)
        $who = Get-StageWho ([string]$mo.decidedBy) -Choice
        if ($mo.PSObject.Properties['cutBy'] -and [string]$mo.cutBy) { $who = Get-StageWho ([string]$mo.cutBy) -Choice }      # you worked the cut list at the Editor's desk: the cut is yours, the pick stays the Story writer's
        $len = [int][Math]::Round([double]$mo.length)
        $line = "$(Get-StagePlural $pieces.Count 'piece'), $len s. $(if ($cuts.Count) { "$(Get-StagePlural $cuts.Count 'stretch' 'stretches') taken out." } else { 'Nothing taken out.' })"
        if ([int]$mo.cutsOnSound -gt 0) { $line += " $(Get-StagePlural ([int]$mo.cutsOnSound) 'cut') could not be moved to a pause." }
        $st.cut = New-StageState 'done' $line $who
        $pieceText = (@($pieces | ForEach-Object { "$(Get-StageClock ([double]$_.start)) to $(Get-StageClock ([double]$_.end)) ($([string]$_.what))" })) -join ', '
        $why = (@($(if ($mo.songSpan -and [string]$mo.songSpan.why) { "It opens on the song part: $([string]$mo.songSpan.why)." } else { '' }), $(if ($mo.after -and [string]$mo.after.endsOn) { "It ends on $([string]$mo.after.endsOn)." } else { '' })) | Where-Object { $_ }) -join ' '
        $lines += New-StageLine 'cut' $who "Cut to $(Get-StagePlural $pieces.Count 'piece'), $len s in all: $pieceText." $why $foundAt 'cut'
        $k = 0
        foreach ($cx in $cuts) {
            $k++
            $w2 = "Took out $(Get-StageNum ([double]$cx.seconds)) s at $(Get-StageClock ([double]$cx.start))."
            $y2 = "Because $([string]$cx.why)."; if ([string]$cx.words) { $y2 += " Said there: `"$(Get-StageShort ([string]$cx.words) 90)`"." }
            if ($cx.PSObject.Properties['quiet'] -and -not [bool]$cx.quiet) { $y2 += ' The cut lands on sound, not on a pause.' }
            $lines += New-StageLine 'cut' (Get-StageWho ([string]$cx.by) -Choice) $w2 $y2 $foundAt "cut:out:$k"
        }
        $k = 0; foreach ($nt in (Get-StageList2 $mo.notes)) { $k++; $lines += New-StageLine 'cut' 'the rules' ([string]$nt) '' $foundAt "cut:note:$k" }
    } else {
        $who = if ($source -eq 'you') { 'you' } elseif ($source -eq 'opus') { 'the AI' } else { 'the rules' }
        $len = 0; if ($null -ne $meta.recLength) { $len = [int][Math]::Round([double]$meta.recLength) }
        $line = if ($len) { "One stretch of $len s, as found. Nothing taken out." } else { 'One stretch, as found.' }
        $st.cut = New-StageState 'done' $line $who
        $lines += New-StageLine 'cut' $who $(if ($len) { "Cut as one stretch of $len s$(if ($null -ne $meta.recStart) { ", from $(Get-StageClock ([double]$meta.recStart)) of the recording" })." } else { 'Cut as one stretch.' }) ([string]$meta.payoffNote) $foundAt 'cut'
    }
    # 4 Look, 5 Sound, 6 Check: one answer per finished version, then the worst of them for the clip
    $noTitle = (-not ([string]$meta.title).Trim())
    if (-not $layouts.Count) {
        $st.look = New-StageState 'not done yet' 'No finished version yet. Make the clip from Found clips.'
        $st.sound = New-StageState 'not done yet' 'Waiting for a finished version.'
        $st.check = New-StageState 'not done yet' 'Waiting for a finished version.'
    } else {
        $lookBits = @(); $lookNeeds = @(); $soundBits = @(); $soundBad = @(); $soundNone = @(); $chkPass = @(); $chkBad = @(); $chkNone = @(); $chkN = 0
        foreach ($lay in $layouts) {
            $name = Get-StageLayoutLabel $lay; $dr = $meta."drawn_$lay"; $ck = $meta."check_$lay"; $lv = $meta."level_$lay"
            $ckAt = ''; if ($ck -and [string]$ck.checked) { $ckAt = [string]$ck.checked }
            $mp = $meta."map_$lay"
            if ($mp -and $null -ne $mp.T0 -and [double]$mp.T0 -gt 0.01 -and $null -ne $mp.open) {
                $lines += New-StageLine 'cut' 'the rules' "${name}: opens with $(Get-StageNum ([double]$mp.T0)) s taken from $(Get-StageClock ([double]$mp.open)) of the found clip, then plays the clip from its start." 'The Hook cut shows the big part first.' $ckAt "cut:open:$lay" $lay
            }
            # Look
            if ($dr) {
                $caps = @(Get-StageList2 $dr.captions).Count; $head = ''; if ($dr.headline -and [string]$dr.headline.text) { $head = [string]$dr.headline.text }
                $bits = @()
                $bits += if ($caps) { "$(Get-StagePlural $caps 'caption line')" } else { 'no captions' }
                if ($dr.bar) { $bits += "the player bar for $(Get-StageSongLabel $dr.bar)" }
                $bits += if ($head) { "the headline `"$head`"" } else { 'no headline' }
                if ($meta.picture -and [string]$meta.picture.layout -and [bool]$dr.faces) { $bits += "picture: $([string]$meta.picture.layout)" }
                $why = "Captions: $([string]$dr.captionsFrom)."
                if (-not $head) { $why += ' A headline is only ever written, never made from what was heard.' }
                if ($meta.picture -and [string]$meta.picture.speakerHow -and [bool]$dr.faces) { $why += " Who is talking: $([string]$meta.picture.speakerHow)." }
                $lines += New-StageLine 'look' 'the rules' "${name}: $($bits -join ', ')." $why $ckAt "look:$lay" $lay
                if ($head) {
                    $hw = if ($mo -and [string]$mo.headline -and [string]$mo.headline -eq $head -and (Get-StageWho ([string]$mo.headlineBy)) -eq 'the AI') { 'the AI' } elseif ($source -eq 'opus' -and [string]$meta.title -eq $head -and -not $meta.PSObject.Properties['titleBy']) { 'the AI' } else { 'you' }
                    $lines += New-StageLine 'look' $hw "${name}: the headline is `"$head`"." $(if ($hw -eq 'you') { 'You wrote it (in Found clips, or typed for that run).' } else { 'The AI wrote it when it judged the clip.' }) $ckAt "look:headline:$lay" $lay
                    $lookBits += "${name}: headline `"$head`", $(if ($caps) { Get-StagePlural $caps 'caption line' } else { 'no captions' })"
                } else {
                    $lookBits += "${name}: $(if ($caps) { Get-StagePlural $caps 'caption line' } else { 'no captions' }), no headline"
                    if ($noTitle -and $uf) { $lookNeeds += $name }      # a missing headline needs you on a Reactions clip only: any other kind of clip may go without one
                }
            } else { $lookBits += "${name}: made before the app kept notes on what it puts on the picture" }
            # Sound
            $loud = $null; if ($ck) { $loud = Get-StageList2 $ck.checks | Where-Object { [string]$_.id -eq 'loudness' } | Select-Object -First 1 }
            if ($lv -and $lv.after -and $null -ne $lv.after.lufs) {
                $was = $null; if ($lv.before -and $null -ne $lv.before.lufs) { $was = [double]$lv.before.lufs }
                $now = [double]$lv.after.lufs
                $w2 = if ($null -ne $was -and [bool]$lv.changed) { "${name}: brought from $(Get-StageNum $was) to $(Get-StageNum $now) LUFS." } else { "${name}: already at $(Get-StageNum $now) LUFS, so it was left as it was." }
                $soundBits += $(if ($null -ne $was -and [bool]$lv.changed) { "${name}: $(Get-StageNum $was) to $(Get-StageNum $now) LUFS" } else { "${name}: $(Get-StageNum $now) LUFS, left as it was" })
                $lines += New-StageLine 'sound' 'measured' $w2 ("The level other clips play at is -14. " + $(if ([string]$lv.said) { (([string]$lv.said).Substring(0, 1).ToUpper() + ([string]$lv.said).Substring(1)).TrimEnd('.') + '.' } else { '' })).Trim() ([string]$lv.at) "sound:$lay" $lay
                if ($loud -and [string]$loud.result -ne 'pass') { $soundBad += "${name}: $([string]$loud.value)" }
                elseif (-not $loud -and [Math]::Abs($now + 14.0) -gt 1.0) { $soundBad += "${name}: $(Get-StageNum $now) LUFS is not within 1 of -14" }
            } elseif ($loud -and [string]$loud.value) {
                $soundBits += "${name}: $([string]$loud.value)"
                $lines += New-StageLine 'sound' 'measured' "${name}: measured on the finished file at $([string]$loud.value)." 'The level before it was levelled was not kept for this version.' $ckAt "sound:$lay" $lay
                if ([string]$loud.result -ne 'pass') { $soundBad += "${name}: $([string]$loud.value)" }
            } elseif ($lv -and [string]$lv.said) {
                $soundNone += "${name}: $([string]$lv.said)"
                $lines += New-StageLine 'sound' 'measured' "${name}: the sound was not levelled." ((([string]$lv.said).Substring(0, 1).ToUpper() + ([string]$lv.said).Substring(1)).TrimEnd('.') + '.') ([string]$lv.at) "sound:$lay" $lay
            } else { $soundNone += "${name}: no level is on record" }
            # Check
            if ($ck) {
                $all = @(Get-StageList2 $ck.checks); $chkN = [Math]::Max($chkN, $all.Count)
                if ([string]$ck.result -eq 'passed') {
                    $chkPass += $name
                    $lines += New-StageLine 'check' 'measured' "${name}: passed all $($all.Count) checks." 'Levels, lengths, frames and word times were measured, not heard.' $ckAt "check:$lay" $lay 'passed'
                } else {
                    $why = @(Get-StageList2 $ck.reasons | ForEach-Object { [string]$_ } | Where-Object { $_ })
                    $failed = @($all | Where-Object { [string]$_.result -eq 'fail' }).Count; $notRun = @($all | Where-Object { [string]$_.result -notin 'pass', 'fail' }).Count
                    $chkBad += [pscustomobject]@{ Name = $name; Why = $why; Failed = $failed; NotRun = $notRun }
                    $w2 = "${name}: stopped at Check. " + $(if ($all.Count) { "$failed of $($all.Count) failed$(if ($notRun) { ", $notRun could not be checked" })." } else { 'The check itself could not be run.' })
                    $lines += New-StageLine 'check' 'measured' $w2 (@($why | Select-Object -First 4) -join ' | ') $ckAt "check:$lay" $lay 'stopped'
                }
            } else { $chkNone += $name }
        }
        if ($lookNeeds.Count) { $st.look = New-StageState 'needs you' 'No headline. Type one in Found clips, then make the clip again.' 'the rules' }      # AUDIT L1 (11-28)
        else { $st.look = New-StageState 'done' (($lookBits -join '; ') + '.') 'the rules' }
        if ($soundBad.Count) { $st.sound = New-StageState 'needs you' ("Not at the level: " + ($soundBad -join '; ') + '.') 'measured' }
        elseif ($soundNone.Count -and -not $soundBits.Count) { $st.sound = New-StageState 'not done yet' (($soundNone -join '; ') + '.') 'measured' }
        else { $st.sound = New-StageState 'done' ((@($soundBits) + @($soundNone)) -join '; ' | ForEach-Object { $_ + '.' }) 'measured' }
        if ($chkBad.Count) {
            $first = $chkBad[0]; $r1 = ''; if ($first.Why.Count) { $r1 = Get-StageShort ([string]$first.Why[0]) 150 }
            $st.check = New-StageState 'needs you' ("Needs a look ($($first.Name)): " + $(if ($r1) { $r1 } else { 'the check could not be run' }) + $(if (($first.Why.Count + $chkBad.Count) -gt 2) { ' And more: open the clip.' } else { '' })) 'measured'
        } elseif ($chkPass.Count -and -not $chkNone.Count) { $st.check = New-StageState 'done' "Passed all $chkN checks$(if ($chkPass.Count -gt 1) { " on $($chkPass.Count) versions" }), measured only." 'measured' }
        elseif ($chkPass.Count) { $st.check = New-StageState 'not done yet' "$($chkPass -join ', ') passed. Not checked: $($chkNone -join ', ') (made before there was a check)." 'measured' }
        else { $st.check = New-StageState 'not done yet' 'Not checked: made before there was a check. Make the clip again to have it checked.' }
    }

    # sent back with a note (Send-Back.ps1) and not done again yet: that stage and the ones after it are to do again
    $sb = $null; if ($meta.PSObject.Properties['sendBack']) { $sb = $meta.sendBack }
    $again = [bool]($sb -and [string]$sb.state -ne 'done' -and 'cut', 'look', 'sound', 'check' -contains [string]$sb.stage)
    if ($again) {
        $from = [array]::IndexOf($script:StageOrder, [string]$sb.stage); $sbTitle = Get-StageTitle ([string]$sb.stage)
        $sbNote = ''; if ([string]$sb.note) { $sbNote = ' with the note "' + (Get-StageShort ([string]$sb.note) 80) + '"' }
        $sbLine = if ([string]$sb.state -eq 'failed') { "You sent it back to $sbTitle, and doing it again did not finish: $(Get-StageShort ([string]$sb.said) 160)" } else { "You sent it back to $sbTitle$sbNote. To do again." }
        foreach ($id in 'cut', 'look', 'sound', 'check') { if ([array]::IndexOf($script:StageOrder, $id) -ge $from) { $st[$id] = New-StageState 'to do again' $sbLine 'you' } }
    }

    # you changed a seat's work at its desk (Seats.ps1) and the clip has not been made again yet: from that seat on it is to do again
    $dirty = $null; if ($meta.PSObject.Properties['seatDirty'] -and $meta.seatDirty) { $dirty = $meta.seatDirty }
    if ($dirty -and -not $again -and $layouts.Count) {
        $dStage = Get-CrewStageOfSeat ([string]$dirty.seat); $from = [array]::IndexOf($script:StageOrder, $dStage)
        if ($from -ge 2) { foreach ($id in 'cut', 'look', 'sound', 'check') { if ([array]::IndexOf($script:StageOrder, $id) -ge $from) { $st[$id] = Set-StageOver $st[$id] 'to do again' "You changed this clip at a desk. It is made again from $(Get-CrewThe ([string]$dirty.seat)) on when you hand on." } }; $again = $true; $sb = [pscustomobject]@{ stage = $dStage } }
    }
    # a seat that is yours, or set to wait for you: the clip stops at that seat's desk until you hand on
    $wait = ''; if ($meta.PSObject.Properties['seatWait'] -and $meta.seatWait) { $wait = [string]$meta.seatWait.seat }
    if ($wait -and (Get-CrewStageOfSeat $wait)) { $st[(Get-CrewStageOfSeat $wait)] = Set-StageOver $st[(Get-CrewStageOfSeat $wait)] 'needs you' "Waiting for you at $(Get-CrewThe $wait)'s desk. Hand on when you are done." }

    # 7 Post
    $status = [string]$meta.status
    # a version you passed for posting yourself (Set-ClipPostAnyway) goes on to Post though Check or Story held it
    $yours = @($layouts | Where-Object { (Get-ClipPostGate $meta $_).Anyway })
    if ($wait) { $st.post = New-StageState 'held' "Held: it is waiting for you at $(Get-CrewThe $wait)'s desk." 'you' }
    elseif ($again) { $st.post = New-StageState 'held' "Held: it was sent back to $(Get-StageTitle ([string]$sb.stage)) and has not been done again yet." 'you' }
    elseif ($st.check.state -eq 'needs you' -and -not $yours.Count) { $st.post = New-StageState 'held' 'Held: it has not passed Check. Send it back with a note, or pass it anyway yourself.' 'the rules' }
    elseif ($st.story.state -eq 'held' -and -not $yours.Count) { $st.post = New-StageState 'held' 'Held: you held this clip back at Story.' 'you' }
    elseif ($status -eq 'saved') {
        $st.post = New-StageState 'done' $(if ($yours.Count) { 'You saved it as ready to post, and passed it past the rule yourself. It is on the Post page.' } else { 'You saved it as ready to post. It is on the Post page.' }) 'you'
        if ([string]$meta.savedBy -eq 'the run') { $st.post = New-StageState 'done' 'Put in the post queue by the run (it passed its check).' 'the rules'; $lines += New-StageLine 'post' 'the rules' 'Put in the post queue by the run.' 'Runs are set to wait never (Settings), and it passed its check. Nothing is posted without your yes on the Post page.' '' 'post' }
        else { $lines += New-StageLine 'post' 'you' 'Saved as ready to post.' 'You pressed Ready to post. The app posts nothing without your yes.' '' 'post' }
    }
    elseif ($yours.Count) { $st.post = New-StageState 'needs you' "You passed it for posting yourself ($((@($yours | ForEach-Object { Get-StageLayoutLabel $_ })) -join ', ')), though the rule had refused it. Save it as ready to post in the Library, under Finished." 'you' }
    elseif ($st.check.state -eq 'done' -and $st.look.state -eq 'needs you') { $st.post = New-StageState 'not done yet' 'Not ready to watch yet: Look needs you first.' }
    elseif ($st.check.state -eq 'done') { $st.post = New-StageState 'needs you' 'Ready to watch: watch it, then press Ready to post.' }
    else { $st.post = New-StageState 'not done yet' 'Waiting for a clip that has passed Check.' }

    if ($wait -and (Get-CrewStageOfSeat $wait)) { $now = Get-CrewStageOfSeat $wait; return [pscustomobject]@{ stage = $now; stages = ([pscustomobject]$st); lines = @($lines) } }
    $now = 'post'; foreach ($id in $script:StageOrder) { if ($st[$id].state -notin 'done', 'not used') { $now = $id; break } }
    return [pscustomobject]@{ stage = $now; stages = ([pscustomobject]$st); lines = @($lines) }
}

# The kept history with the new lines added. A line that says what the last line with its key already says is not
# added again. One that says something new is added with the next try number. Lines you wrote are never touched.
# -Stamp gives a new line with no time of its own the time it is written down.
function Merge-StageHistory($old, $new, [switch]$Stamp) {
    $out = @(Get-StageList2 $old); $now = (Get-Date).ToString('s')
    foreach ($ln in @($new)) {
        if (-not $ln) { continue }
        $same = @($out | Where-Object { [string]$_.key -eq [string]$ln.key })
        if ($same.Count) { $last = $same[-1]; if ([string]$last.what -ceq [string]$ln.what -and [string]$last.why -ceq [string]$ln.why) { continue } }
        $add = [pscustomobject][ordered]@{ at = [string]$ln.at; stage = [string]$ln.stage; who = [string]$ln.who; what = [string]$ln.what; why = [string]$ln.why; layout = [string]$ln.layout; key = [string]$ln.key; try = ($same.Count + 1); mark = [string]$ln.mark; to = [string]$ln.to }
        if (-not $add.at -and $Stamp) { $add.at = $now }
        $out += $add
    }
    return @($out)
}

# Runs a piece of work while holding the same lock Update-ClipMeta takes, so a read and the write that follows it
# cannot have another writer slip in between. The lock may be taken again by the same thread, so Update-ClipMeta
# is called from inside as usual.
# The lock is the clip notes' lock file (Platform.ps1 Use-ClipFileLock 'ClipStudioClipNotes', the same on Windows and a
# Mac) when this engine has it, and on Windows also the named mutex every Windows process of the app has always taken
# (Update-ClipMeta, Clip-Record.ps1, the WPF screens), taken INSIDE the file lock so the order is always file, then
# mutex. Off Windows, without the lock file, the mutex is the only lock there is (as before). A wait that runs out
# runs the work anyway, as it always did (15 s).
function Invoke-StageMutexed([scriptblock]$Work) {
    $mx = New-Object Threading.Mutex($false, 'ClipStudioClipNotes'); $got = $false
    try {
        try { $got = $mx.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $got = $true }
        & $Work
    } finally { if ($got) { try { $mx.ReleaseMutex() } catch { Add-SilentError $_ } }; $mx.Dispose() }
}
function Invoke-StageLocked([scriptblock]$Work) {
    if (-not (Get-Command Use-ClipFileLock -ErrorAction SilentlyContinue)) { return (Invoke-StageMutexed $Work) }
    $stageLockMark = [bool](Test-ClipIsWindows)      # marks this frame for Set-StageCallerView; true: take the Windows mutex inside the file lock
    return (Use-ClipFileLock -Name 'ClipStudioClipNotes' -TimeoutMs 15000 -Script { Set-StageCallerView; if ($stageLockMark) { Invoke-StageMutexed $Work } else { & $Work } })
}
# The work handed to Invoke-StageLocked reads its caller's variables (Post-Rule.ps1 reads $name, the saved file's name). Run
# from inside Use-ClipFileLock it would see that function's own variables first ($Name is the lock's name), so before it
# runs, every variable the lock's frames define is set back, in the block that runs the work, to the value the caller
# sees (or to nothing, when the caller has none). Called first thing in that block; changes nothing anywhere else.
function Set-StageCallerView {
    $skip = @('_', 'PSItem', 'args', 'input', 'this', 'Matches', 'MyInvocation', 'PSBoundParameters', 'PSCmdlet', 'PSScriptRoot', 'PSCommandPath', 'foreach', 'switch', 'Work', 'stageLockMark', 'true', 'false', 'null')
    $names = @{}; $mark = 0
    for ($i = 2; $i -lt 500; $i++) {      # scope 1 is the block that runs the work; above it the lock's frames, then Invoke-StageLocked's
        $vs = $null; try { $vs = @(Get-Variable -Scope $i -ErrorAction Stop) } catch { break }
        foreach ($v in $vs) { $names[$v.Name] = $true }
        if (@($vs | Where-Object { $_.Name -eq 'stageLockMark' }).Count) { $mark = $i; break }
    }
    if (-not $mark) { return }
    foreach ($n in @($names.Keys)) {
        if ($skip -contains $n) { continue }
        $val = $null; $found = $false
        for ($i = $mark + 1; $i -lt 500 -and -not $found; $i++) {
            try { $val = (Get-Variable -Name $n -Scope $i -ErrorAction Stop).Value; $found = $true } catch [Management.Automation.ItemNotFoundException] { } catch { break }
        }
        try { Set-Variable -Name $n -Value $val -Scope 1 -ErrorAction Stop } catch { }      # a read-only automatic variable stays as it is
    }
}
function Read-StageMeta([string]$MetaFile, [string]$ClipBase) {
    $all = Read-StageJson $MetaFile
    return (Get-StageList2 $all | Where-Object { [string]$_.clip -eq $ClipBase } | Select-Object -First 1)
}
# Works out one clip's stages from its notes as they are now and writes stage, stages and history. $u may be left out:
# the understanding beside the clips is read.
function Save-ClipStages([string]$MetaFile, [string]$ClipBase, $u = $null) {
    $dir = Split-Path $MetaFile -Parent
    if (-not $u) { $u = Read-StageJson (Join-Path $dir 'understanding.json') }
    Invoke-StageLocked {
        $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { return }
        $rec = Get-ClipStageRecord $meta $u $dir
        $hist = Merge-StageHistory $meta.history $rec.lines -Stamp
        $seats = $null; try { $seats = Get-ClipCrewRecord $meta $u $rec $hist } catch { Add-SilentError $_ }      # the seats of the clip (Seats.ps1): who sat where, and the note each left
        Update-ClipMeta $MetaFile $ClipBase @{ stage = $rec.stage; stages = $rec.stages; history = @($hist); seats = $seats } -OnlyIfExists
    }
}
# Every clip of one recording (its clips folder). Called by the finder once the found clips and their notes are written.
function Save-RecordingStages([string]$Dir) {
    $mf = Join-Path $Dir 'clips.json'; if (-not [IO.File]::Exists($mf)) { return 0 }
    $u = Read-StageJson (Join-Path $Dir 'understanding.json'); $n = 0
    foreach ($e in (Get-StageList2 (Read-StageJson $mf))) { if ([string]$e.clip) { Save-ClipStages $mf ([string]$e.clip) $u; $n++ } }
    return $n
}
# One line written by a step or a page that decided something the notes do not already say. $who: measured, the rules,
# the AI or you. $Key and $Try: for a line that is another go at a stage (a clip sent back is "try 2" of that stage). The clip's stages are worked out again afterwards, so the record and the notes agree.
# $Mark: "passed", "stopped", "sent back" or "passed by you". $To: the seat a send-back went to (Seats.ps1).
function Add-ClipHistory([string]$MetaFile, [string]$ClipBase, [string]$Stage, [string]$Who, [string]$What, [string]$Why = '', [string]$Layout = '', [string]$Key = '', [int]$Try = 1, [string]$Mark = '', [string]$To = '') {
    if ($script:StageOrder -notcontains $Stage) { throw "there is no stage called '$Stage'" }
    if ($script:StageWhos -notcontains $Who) { throw "who must be one of: $($script:StageWhos -join ', ')" }
    Invoke-StageLocked {
        $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { return }
        $key = $(if ($Key) { $Key } else { "said:" + [Guid]::NewGuid().ToString('N').Substring(0, 8) })
        $line = New-StageLine $Stage $Who $What $Why ((Get-Date).ToString('s')) $key $Layout $Mark $To; $line.try = [Math]::Max(1, $Try)
        $hist = @(Get-StageList2 $meta.history) + $line
        Update-ClipMeta $MetaFile $ClipBase @{ history = @($hist) } -OnlyIfExists
    }
    Save-ClipStages $MetaFile $ClipBase
}

# Your call at Story on a moment that was made into a clip: 'held' holds it back (its clip and its notes are kept; it is
# held at Post and marked on the Stages page), 'kept' keeps it again. The choice is kept with the clip as "storyChoice" and
# written in its history as yours. Returns $true when something changed, $false when the clip was already that way.
function Set-ClipStoryChoice([string]$MetaFile, [string]$ClipBase, [string]$Choice, [string]$Why = '') {
    if ($Choice -notin 'held', 'kept') { throw "the choice is 'held' or 'kept', not '$Choice'" }
    $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { return $false }
    $now = 'kept'; if ($meta.PSObject.Properties['storyChoice'] -and [string]$meta.storyChoice.choice -eq 'held') { $now = 'held' }
    if ($now -eq $Choice) { return $false }
    Update-ClipMeta $MetaFile $ClipBase @{ storyChoice = ([pscustomobject][ordered]@{ choice = $Choice; by = 'you'; at = (Get-Date).ToString('s') }) } -OnlyIfExists
    if ($Choice -eq 'held') { Add-ClipHistory $MetaFile $ClipBase 'story' 'you' 'Held this clip back.' $(if ($Why) { $Why } else { 'Your call. Its clip is kept, and it is held at Post until you keep it again.' }) }
    else { Add-ClipHistory $MetaFile $ClipBase 'story' 'you' 'Kept this clip again.' $(if ($Why) { $Why } else { 'Your call. It goes on from where it was.' }) }
    return $true
}

# ---------- Post takes only checked clips ----------
# The rule of the last stage: a finished version goes on to Post only when its check passed and its moment was not
# held back. A version whose check failed, or was never run, is refused with the reason in plain words. You, and only
# you, can overrule that for one version ("post it anyway"): it is kept with the clip as "postAnyway_<layout>" and
# written in its history as yours. The yes is for the version that was checked then: make the clip again and it is asked
# for again. Nothing here posts anything.
function Get-ClipPostGate($meta, [string]$Layout) {
    $o = [pscustomobject]@{ Ok = $false; Kind = 'not checked'; Why = ''; Line = ''; Passed = 0; Total = 0; Anyway = $false }
    if (-not $meta) { $o.Why = 'Nothing is on record for this clip, so it is not known whether it was checked.'; $o.Line = 'Not checked'; return $o }
    $ck = $null; if ($Layout -and $meta.PSObject.Properties["check_$Layout"]) { $ck = $meta."check_$Layout" }
    $all = @(); if ($ck) { $all = @(Get-StageList2 $ck.checks) }
    $o.Total = $all.Count; $o.Passed = @($all | Where-Object { [string]$_.result -eq 'pass' }).Count
    $held = ($meta.PSObject.Properties['storyChoice'] -and [string]$meta.storyChoice.choice -eq 'held')
    $waitAt = ''; if ($meta.PSObject.Properties['seatWait'] -and $meta.seatWait) { $waitAt = [string]$meta.seatWait.seat }
    if ($waitAt) { $o.Kind = 'waiting'; $o.Why = "It is waiting for you at $(Get-CrewThe $waitAt)'s desk, on the Stages tab. Hand it on there first."; $o.Line = "Waiting for you at $(Get-CrewThe $waitAt)'s desk"; return $o }
    if ($held) { $o.Kind = 'held'; $o.Why = 'You held this clip back at Story.'; $o.Line = 'Held back by you at Story' }
    elseif (-not $ck) { $o.Kind = 'not checked'; $o.Why = 'This clip has not been checked: it was made before there was a check, or the check was never run on it. Make it again to have it checked.'; $o.Line = 'Not checked' }
    elseif ([string]$ck.result -eq 'passed') { $o.Ok = $true; $o.Kind = 'passed'; $o.Line = "Passed $($o.Passed) of $($o.Total) checks"; $o.Why = "It passed all $($o.Total) checks, measured only (not heard)."; return $o }
    else {
        $why = @(Get-StageList2 $ck.reasons | ForEach-Object { [string]$_ } | Where-Object { $_ })
        $failed = @($all | Where-Object { [string]$_.result -eq 'fail' }).Count
        if (-not $all.Count) { $o.Kind = 'not checked'; $o.Line = 'Not checked'; $o.Why = 'The check could not be run on this clip, so it is not passed as clean.' }
        elseif ($failed) { $o.Kind = 'failed'; $o.Line = "Failed its check: passed $($o.Passed) of $($o.Total)"; $o.Why = 'It failed its check: ' + (Get-StageShort ((@($why | Select-Object -First 2)) -join ' | ') 260) }
        else { $o.Kind = 'not checked'; $o.Line = "Not fully checked: passed $($o.Passed) of $($o.Total)"; $o.Why = 'Part of its check could not be run: ' + (Get-StageShort ((@($why | Select-Object -First 2)) -join ' | ') 260) }
    }
    # your own yes, for this version as it was checked then
    $pa = $null; if ($Layout -and $meta.PSObject.Properties["postAnyway_$Layout"]) { $pa = $meta."postAnyway_$Layout" }
    if ($pa -and [string]$pa.by -eq 'you' -and [string]$pa.check -ceq $(if ($ck) { [string]$ck.checked } else { '' }) -and [bool]$pa.held -eq $held) {
        $o.Ok = $true; $o.Anyway = $true; $o.Line = "You passed it anyway ($($o.Line.Substring(0, 1).ToLower() + $o.Line.Substring(1)))"; $o.Why = "You passed it for posting yourself. $($o.Why)"
    }
    return $o
}
# Your yes to posting one version that the rule refuses. Kept with the clip and written in its history as yours.
# Returns the gate as it is afterwards.
function Set-ClipPostAnyway([string]$MetaFile, [string]$ClipBase, [string]$Layout) {
    $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { return (Get-ClipPostGate $null $Layout) }
    $g = Get-ClipPostGate $meta $Layout; if ($g.Ok) { return $g }
    $ck = $meta."check_$Layout"
    $note = [pscustomobject][ordered]@{ by = 'you'; at = (Get-Date).ToString('s'); check = $(if ($ck) { [string]$ck.checked } else { '' }); held = [bool]($g.Kind -eq 'held'); kind = $g.Kind; why = $g.Why }
    Update-ClipMeta $MetaFile $ClipBase @{ "postAnyway_$Layout" = $note } -OnlyIfExists
    Add-ClipHistory $MetaFile $ClipBase 'post' 'you' "Passed for posting anyway: the $(Get-StageLayoutLabel $Layout) version." "The rule had refused it. $($g.Why) Your call, recorded here. It holds for this version: make the clip again and it is asked again." $Layout
    return (Get-ClipPostGate (Read-StageMeta $MetaFile $ClipBase) $Layout)
}
. (Join-Path $PSScriptRoot 'Run-Wait.ps1')       # a run that waits after Story: the moments picked, and your calls on them before anything is cut
. (Join-Path $PSScriptRoot 'Post-Rule.ps1')      # the folder of saved clips: which clip each file came from (Save-ClipToPost, Get-PostedGate, Set-PostedAnyway)
. (Join-Path $PSScriptRoot 'Seats.ps1')          # the seats: who works each stage, the note each leaves, send-back by the app, a seat that waits for you

# What each stage does when a clip is sent back to it with a note (Send-Back.ps1), and which notes it can act on
# without the AI. Shown on the clip's page beside the note.
function Get-SendBackHelp([string]$stage) {
    switch ($stage) {
        'cut' { return 'Cut carries out what the rules can do without the AI: "shorter", "start later by 3 seconds", "start earlier by 2 seconds", "end earlier by 4 seconds", "drop the last sentence". Then the clip is made, levelled and checked again. Anything else in the note is kept and marked as needing the AI.' }
        'look' { return 'Look makes the clip again in your Brand, then it is levelled and checked again. A headline can be set in the note: headline: your words. Anything else is kept and marked as needing the AI.' }
        'sound' { return 'Sound levels every finished version again and checks it again. The level is always -14; a note cannot change that, and it is kept for you to read.' }
        'check' { return 'Check runs the whole list again on every finished version. The note is kept with the clip.' }
    }
    return ''
}
# Which stage a clip that Check stopped is best sent back to, from the checks that failed: Stage and Why (plain words).
# The level is Sound's; what the clip opens on, holds and ends on is Cut's; what is drawn on it is Look's.
function Get-SendBackSuggestion($check) {
    $bad = @(Get-StageList2 $check.checks | Where-Object { [string]$_.result -eq 'fail' }); if (-not $bad.Count) { $bad = @(Get-StageList2 $check.checks | Where-Object { [string]$_.result -ne 'pass' }) }
    if (-not $bad.Count) { return [pscustomobject]@{ Stage = 'check'; Why = 'The check itself could not be run, so the first thing is to run it again.' } }
    $ids = @($bad | ForEach-Object { [string]$_.id })
    $cutIds = 'song-heard', 'song-first', 'sentence-end', 'black-frozen'; $soundIds = @('loudness')
    $hit = @($bad | Where-Object { $cutIds -contains [string]$_.id }) | Select-Object -First 1
    if ($hit) { return [pscustomobject]@{ Stage = 'cut'; Why = "`"$([string]$hit.name)`" is about what the clip opens on, holds and ends on, which Cut decides." } }
    $hit = @($bad | Where-Object { $soundIds -notcontains [string]$_.id }) | Select-Object -First 1
    if ($hit) { return [pscustomobject]@{ Stage = 'look'; Why = "`"$([string]$hit.name)`" is about what is on the picture, which Look makes." } }
    return [pscustomobject]@{ Stage = 'sound'; Why = 'Only the sound level failed, which Sound sets.' }
}

# ---------- one short line for a clip the check stopped (W-0558: the Needs you card says it in a few words) ----------
# The failed check's own name in plain words. The whole reason (what it measured, what it said) opens under the line on a click.
$script:CheckShort = @{
    'song-heard' = 'The song is not clearly in it'; 'song-first' = 'Opens on your words before the song'; 'reaction-shown' = 'No face while the song plays'
    'first-frame' = 'First frame is black or has no face'; 'black-frozen' = 'A black or frozen stretch'; 'loudness' = 'Sound is not at the level'
    'picture-sound' = 'Picture and sound differ in length'; 'safe-areas' = 'Words too near the edges'; 'words-over-face' = 'Words cover a face'
    'face-edge' = 'A face is cut by the edge'; 'captions-yours' = 'Captions over the song'; 'headline' = 'Headline does not read whole'
    'song-card' = 'The song card is wrong'; 'sentence-end' = 'Ends mid-sentence'; 'faces-even' = 'The two faces differ in size'; 'framing' = 'Faces framed too low or too large' }
function Get-CheckShortName($k) {
    $id = [string]$k.id
    if ($id -eq 'song-heard' -and [string]$k.said -match 'bigger') { return 'Song is the bigger part' }      # a result written before the 75/25 band
    if ($id -eq 'song-heard' -and [string]$k.said -match '^Too much song') { return 'Too much song, too few of your words' }
    if ($id -eq 'song-heard' -and [string]$k.said -match '^Too little song') { return 'Too little song, too much talk' }
    if ($script:CheckShort.ContainsKey($id)) { return [string]$script:CheckShort[$id] }
    $n = [string]$k.name; if ($n) { return (Get-StageShort $n 40) }
    return 'Needs a look'
}
# Every check of every finished version of a clip that did not pass, the failed ones first: Short, Name, Said, Value, Failed.
function Get-ClipStoppedChecks($clip) {
    $out = @(); if (-not $clip -or -not $clip.Meta) { return @() }
    foreach ($lay in @(@($clip.Made | Where-Object { $_ }) + @(Get-StageLayouts $clip.Meta) | Select-Object -Unique)) {
        $ck = $clip.Meta."check_$lay"; if (-not $ck) { continue }
        $all = @(Get-StageList2 $ck.checks)
        foreach ($k in $all) { $r = [string]$k.result; if ($r -eq 'pass') { continue }
            $out += [pscustomobject]@{ Short = $(if ($r -eq 'fail') { Get-CheckShortName $k } else { 'Could not be checked' }); Name = [string]$k.name; Said = [string]$k.said; Value = [string]$k.value; Failed = ($r -eq 'fail') } }
        if (-not $all.Count -and [string]$ck.result -ne 'passed') { $out += [pscustomobject]@{ Short = 'The check could not be run'; Name = 'The check'; Said = [string]$ck.said; Value = ''; Failed = $false } }
    }
    return @(@($out | Where-Object { $_.Failed }) + @($out | Where-Object { -not $_.Failed }))
}
function Get-ClipStoppedShort($clip) {
    $s = @(Get-ClipStoppedChecks $clip | ForEach-Object { $_.Short } | Select-Object -Unique)
    if (-not $s.Count) { return '' }
    if ($s.Count -eq 1) { return $s[0] }
    return "$($s[0]) and $($s.Count - 1) more"
}

# ---------- the sound level, before and after ----------
# The clip maker levels a version once on its side file and, when cuts, sounds or an ending changed it, once more on the
# finished file. Each result of Set-ClipLoudness is handed through here (it comes back unchanged) and kept until
# Save-ClipStageNotes writes it with the clip. A side file means a new version has begun, so what was kept is dropped.
$script:StageLevels = @()
function Set-StageLevel([string]$File, $Result) {
    try {
        if ((Split-Path ([string]$File) -Leaf) -like '~render*') { $script:StageLevels = @() }
        if ($Result) { $script:StageLevels += $Result }
    } catch { Add-SilentError $_ }
    return $Result
}
# What those results come to: the level first measured, the level last measured, and what was said.
function Get-StageLevelNote($results) {
    $rs = @($results | Where-Object { $_ }); if (-not $rs.Count) { return $null }
    $pair = { param($m) if ($m -and $null -ne $m.I) { [pscustomobject]@{ lufs = [Math]::Round([double]$m.I, 1); peak = $(if ($null -ne $m.TP) { [Math]::Round([double]$m.TP, 1) } else { $null }) } } else { $null } }
    $before = $null; foreach ($r in $rs) { if ($r.Before -and $null -ne $r.Before.I) { $before = & $pair $r.Before; break } }
    $after = $null; foreach ($r in $rs) { if ($r.After -and $null -ne $r.After.I) { $after = & $pair $r.After } elseif (-not $r.Changed -and $r.Before -and $null -ne $r.Before.I) { $after = & $pair $r.Before } }
    return [pscustomobject][ordered]@{ before = $before; after = $after; changed = [bool](@($rs | Where-Object { $_.Changed }).Count); mode = [string]$rs[-1].Mode
                                       said = ((@($rs | ForEach-Object { [string]$_.Said } | Where-Object { $_ })) -join '; then '); at = (Get-Date).ToString('s') }
}
# After a finished version is checked: keep its level, then work the clip's stages out again and write them.
function Save-ClipStageNotes([string]$MetaFile, [string]$ClipBase, [string]$Layout) {
    $note = Get-StageLevelNote $script:StageLevels; $script:StageLevels = @()
    if ($note -and $Layout) { Update-ClipMeta $MetaFile $ClipBase @{ "level_$Layout" = $note } -OnlyIfExists }
    Save-ClipStages $MetaFile $ClipBase
}

# ---------- one recording ----------
# Everything the Stages page shows for one recording's clips folder: what was understood, each clip with its record
# (the one kept, or worked out when none was kept), the moments held back with their reasons, the state of each of
# the seven stages across the clips, and what is waiting for you. Reads only.
function Get-RecordingStages([string]$Dir) {
    $u = Read-StageJson (Join-Path $Dir 'understanding.json'); $uf = Get-StageUnderstanding $u
    $mom = Read-StageJson (Join-Path $Dir 'moments.json')
    $name = Split-Path $Dir -Leaf
    $when = $null; try { $when = [DateTime]::ParseExact($name.Substring(0, [Math]::Min(19, $name.Length)), 'yyyy-MM-dd HH-mm-ss', $script:StageInv) } catch { $when = $null }
    $fmtDir = Join-Path $Dir 'Formatted'
    $clips = @()
    foreach ($e in (Get-StageList2 (Read-StageJson (Join-Path $Dir 'clips.json')))) {
        $base = [string]$e.clip; if (-not $base) { continue }
        $files = @(); if ([IO.Directory]::Exists($fmtDir)) { $files = @(Get-ChildItem -LiteralPath $fmtDir -File -Filter '*.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.Name.StartsWith("$base ") -and $_.BaseName -match ' (hook|gameplay|story|fill|fit|mix|alt|captioned) \d+x\d+$' }) }
        $made = @($files | ForEach-Object { if ($_.BaseName -match ' ([a-z]+) \d+x\d+$') { $Matches[1] } } | Select-Object -Unique)
        $rec = Get-ClipStageRecord $e $u $Dir $made
        $hist = Merge-StageHistory $e.history $rec.lines
        $rank = 0; $at = ''; if ($base -match ' highlight (\d+) at ([\d-]+)$') { $rank = [int]$Matches[1]; $at = ($Matches[2] -replace '-', ':') }
        if ($e.PSObject.Properties['rank'] -and $e.rank) { $rank = [int]$e.rank }      # the order you gave them at the Story writer's desk
        $crew = $null; try { $crew = Get-ClipCrewRecord $e $u $rec $hist } catch { Add-SilentError $_ }
        $nowAt = $null; try { $nowAt = Get-CrewNow $e ([string]$rec.stage) $rec.stages } catch { Add-SilentError $_ }
        $song = if ($e.moment -and $e.moment.song) { $e.moment.song } else { $e.song }
        $len = 0.0; if ($e.moment -and $null -ne $e.moment.length) { $len = [double]$e.moment.length } elseif ($null -ne $e.recLength) { $len = [double]$e.recLength }
        $clips += [pscustomobject]@{ Clip = $base; Title = ([string]$e.title).Trim(); Rank = $rank; At = $at; Song = $song; Length = $len; Meta = $e; Files = $files; Made = $made
                                     Stage = $rec.stage; Stages = $rec.stages; History = @($hist); Kept = [bool]$e.PSObject.Properties['stages']; Seats = $crew; Now = $nowAt }
    }
    $clips = @($clips | Sort-Object Rank, Clip)
    # held back: the recording's own list, else the lists kept with its clips (an older search)
    $held = @(); if ($mom) { $held = @(Get-StageList2 $mom.heldBack) }
    if (-not $held.Count) { $seen = @{}; foreach ($c in $clips) { foreach ($h in (Get-StageList2 $c.Meta.heldBack)) { $k = "$($h.at)|$($h.kind)"; if (-not $seen[$k]) { $seen[$k] = $true; $held += $h } } } }
    # a run that is waiting after Story (Run-Wait.ps1): its moments are picked and nothing is cut. Its own held-back list is the one shown.
    $story = Read-StoryWaiting $Dir; $waiting = @(Get-StoryWaitingMoments $story); if ($story) { $held = @(Get-StageList2 $story.held) }
    $recFile = ''; if ($story -and [string]$story.recording) { $recFile = [string]$story.recording } elseif ($mom -and [string]$mom.recording) { try { $rf = Join-Path (Get-RecordingFolder) ([string]$mom.recording); if ([IO.File]::Exists($rf)) { $recFile = $rf } } catch { Add-SilentError $_ } }
    $decided = ''; if ($story) { $decided = [string]$story.momentBy } elseif ($mom) { $decided = [string]$mom.decidedBy }
    $notes = @(); if ($story) { $notes = @(Get-StageList2 $story.notes | ForEach-Object { [string]$_ }) } elseif ($mom) { $notes = @(Get-StageList2 $mom.notes | ForEach-Object { [string]$_ }) }

    $count = { param([string]$id, [string]$state) @($clips | Where-Object { $_.Stages.$id.state -eq $state }).Count }
    $n = $clips.Count; $rail = [ordered]@{}; $needs = @()
    $mk = { param([string]$state, [string]$head, [string]$sub, [string]$knows) [pscustomobject]@{ state = $state; head = $head; sub = $sub; knows = $knows } }
    # Understand
    if ($uf) {
        $rail.understand = & $mk 'done' "$(Get-StagePlural $uf.SongCount 'song'), $(if ($null -ne $uf.People) { Get-StagePlural $uf.People 'person' 'people' } else { 'nobody counted' })" "words $($uf.Words)" `
            ("Songs: the player's clock and title read off the screen, and music heard by sound. People: $(if ($uf.PeopleBy) { $uf.PeopleBy } else { 'not counted' }). Words: $(if ($uf.Ear) { "heard on this PC by $($uf.Ear)" } else { 'not heard' }). Every fact in it says whether it was measured, read or guessed.")
    } else { $rail.understand = & $mk 'not used' 'Not used here' 'found by loudness instead' 'This recording was not understood first: that is done for Reactions recordings only, or it was switched off. Its clips were found by loudness.' }
    # Story
    $heldYou = & $count 'story' 'held'
    $sub = if ($held.Count -or $heldYou) { "$($held.Count + $heldYou) held back" } else { 'none held back' }
    $how = if ($decided -cmatch 'AI') { 'The AI judged the clips the rules found, and its answer was put through the same rules.' } elseif ($uf) { 'By the plain rules, from what was understood: no song, no clip; a cold viewer must get it; the song is about 75 percent of it and your best words 25.' } else { 'By loudness and what was said. The Story rules need a recording that was understood first.' }
    $rail.story = & $mk $(if ($n -or $held.Count) { 'done' } else { 'not done yet' }) "$(Get-StagePlural ($n - $heldYou) 'clip') kept" $sub $how
    if ($story) { $wKeep = @($waiting | Where-Object { -not $_.HeldByYou }).Count + @($held | Where-Object { $_.PSObject.Properties['keep'] -and $_.keep }).Count
        $rail.story = & $mk 'needs you' "$(Get-StagePlural $wKeep 'clip') waiting for your yes" "nothing is cut yet; $($held.Count + @($waiting | Where-Object { $_.HeldByYou }).Count - @($held | Where-Object { $_.PSObject.Properties['keep'] -and $_.keep }).Count) held back" ($how + ' The run stopped here, as Settings asks: nothing is cut until you say so.') }
    # Cut
    $lens = @($clips | ForEach-Object { [int][Math]::Round($_.Length) } | Where-Object { $_ -gt 0 } | Sort-Object)
    $lenText = if (-not $lens.Count) { 'length not on record' } elseif ($lens[0] -eq $lens[-1]) { "$($lens[0]) seconds long" } else { "$($lens[0]) to $($lens[-1]) seconds long" }
    $rail.cut = & $mk $(if ($n) { 'done' } else { 'not done yet' }) "$n of $n cut" $lenText 'Each clip keeps its pieces and every stretch taken out, with the reason. Cuts are moved to a pause in the sound.'
    if ($story) { $rail.cut = & $mk 'not done yet' 'Not cut yet' 'waiting for Story' 'Nothing is cut while the run waits after Story. Hand on to the Editor carries on from here.' }
    # Look, Sound, Check, Post
    foreach ($id in 'look', 'sound', 'check', 'post') {
        $done = & $count $id 'done'; $need = & $count $id 'needs you'; $hold = & $count $id 'held'
        $state = if (-not $n) { 'not done yet' } elseif ($need) { 'needs you' } elseif ($done -eq $n) { 'done' } elseif ($hold -and ($hold + $done) -eq $n) { 'held' } else { 'not done yet' }
        switch ($id) {
            'look' { $rail.look = & $mk $state $(if ($need) { "$need with no headline" } else { "$done of $n done" }) $(if ($need) { "$done of $n done" } elseif ($done -lt $n) { "$($n - $done) not made yet" } else { 'in your Brand' }) 'What was put on each version is noted as it is made: the caption lines, the headline, the player bar. Check then reads them back off the frames.' }
            'sound' { $rail.sound = & $mk $state "$done of $n levelled" $(if ($need) { "$need not at the level" } elseif ($done -lt $n) { "$($n - $done) not made yet" } else { 'to -14, measured' }) 'Measured with the broadcast loudness meter, before and after, on the finished file.' }
            'check' { $rail.check = & $mk $state $(if ($need) { "$need stopped here" } else { "$done passed" }) $(if ($need -and $done) { "$done passed every check" } elseif ($done -lt $n -and -not $need) { "$($n - $done) not checked yet" } else { 'measured only' }) 'A fixed list measured on the finished file. A check that could not run counts as not passed.' }
            'post' { $saved = @(Get-ReadyToPostClips $Dir).Count; $watch = @($clips | Where-Object { $_.Stages.post.state -eq 'needs you' -and $_.Stages.look.state -ne 'needs you' }).Count
                $rail.post = & $mk $(if ($need) { 'needs you' } else { $state }) $(if ($need -and $watch) { "$watch ready to watch" } elseif ($need) { 'None ready to watch' } elseif ($saved) { "$saved ready to post" } else { 'none ready' }) $(if ($hold) { "$hold held" } elseif ($need -and $saved) { "$saved ready to post" } else { 'posted by you' }) 'A clip waits here once it has passed Check, and Look has nothing left for you. Saving it as ready to post is your yes.' }
        }
    }
    if ($story) { $needs += [pscustomobject]@{ Stage = 'story'; Clip = ''; Kind = 'story'; Head = 'Story is waiting for you.'; Text = "$(Get-StagePlural $waiting.Count 'clip was' 'clips were') picked and nothing is cut yet. Look at them under Story: hold one back, or keep one the rules held back. Then press Hand on to the Editor.$(if ($n) { ' The clips listed here are from an earlier search; they are set aside, not deleted, when the new ones are cut.' })" } }
    foreach ($c in $clips) {
        $t = Get-ClipShownName $c ([string]$c.Clip) -WithTime; if (-not $t) { $t = "Clip $($c.Rank)" }      # AUDIT 7: the headline, else the song and its time (Common.ps1), not "Clip 3"
        if ($c.Meta.PSObject.Properties['seatWait'] -and $c.Meta.seatWait) { continue }      # waiting at a desk of yours: said once for the recording, below
        foreach ($id in 'check', 'sound', 'look') { if ($c.Stages.$id.state -eq 'needs you') { $needs += [pscustomobject]@{ Stage = $id; Clip = $c.Clip; Kind = 'stopped'; Head = $(if ($id -eq 'check') { 'The check stopped a clip.' } else { "$(Get-CrewSeatName (Get-CrewSeatOfStage $id)) needs you." }); Text = "In `"$t`": $(Get-StageShort ([string]$c.Stages.$id.line) 130)" } } }
    }
    # a run that stopped at a seat of yours, and clips you changed at a desk and have not handed on
    $crewWait = [pscustomobject]@{ Seat = ''; Clips = @(); Dirty = @() }; try { $crewWait = Get-CrewWaiting $Dir } catch { Add-SilentError $_ }
    if ($story -and -not $crewWait.Seat) { $crewWait = [pscustomobject]@{ Seat = 'story'; Clips = @(); Dirty = @($crewWait.Dirty) } }
    if ($crewWait.Seat -and $crewWait.Seat -ne 'story') { $needs += [pscustomobject]@{ Stage = (Get-CrewStageOfSeat $crewWait.Seat); Clip = ''; Kind = 'seat'; Head = "$(Get-CrewSeatName $crewWait.Seat)'s desk is waiting for you."; Text = "$(Get-StagePlural $crewWait.Clips.Count 'clip is' 'clips are') stopped there. Do the job at its desk, then hand on to $(Get-CrewThe (Get-CrewNextSeat $crewWait.Seat))." } }
    if ($crewWait.Dirty.Count) { $needs += [pscustomobject]@{ Stage = 'cut'; Clip = [string]$crewWait.Dirty[0]; Kind = 'seat'; Head = "$(Get-StagePlural $crewWait.Dirty.Count 'clip was' 'clips were') changed by you."; Text = 'Not made again yet. Hand on at the desk to make it with your changes.' } }
    if ($crewWait.Seat -and $crewWait.Seat -ne 'story') { $ws = Get-CrewStageOfSeat $crewWait.Seat; $rail[$ws] = & $mk 'needs you' "$($crewWait.Clips.Count) waiting for you" 'at this desk, until you hand on' ([string]$rail[$ws].knows) }
    # ruling 15: ready to WATCH is a clip at Post that passed Check, with Look not needing you (a clip you passed anyway whose headline is still missing is not);
    # ready to POST is only what you saved with Ready to post (Get-ReadyToPostClips, Common.ps1: the same count Recordings and the menu show)
    $ready = @($clips | Where-Object { $_.Stages.post.state -eq 'needs you' -and $_.Stages.look.state -ne 'needs you' })
    $readyPost = 0; try { $readyPost = @(Get-ReadyToPostClips $Dir).Count } catch { Add-SilentError $_ }
    if ($ready.Count) { $needs += [pscustomobject]@{ Stage = 'post'; Clip = $ready[0].Clip; Kind = 'ready'; Head = "$(Get-StagePlural $ready.Count 'clip is' 'clips are') ready to watch."; Text = 'Watch it in the Library, under Finished, then press Ready to post, or leave it.' } }

    return [pscustomobject]@{ Dir = $Dir; Name = $name; When = $when; Understood = $uf; Clips = $clips; Held = @($held); DecidedBy = $decided; Notes = $notes; Waiting = @($waiting); IsWaiting = [bool]$story; RecordingFile = $recFile
                              Rail = ([pscustomobject]$rail); Needs = @($needs); Kind = $(if ($uf) { 'Reactions' } else { 'found by loudness' }); CrewWait = $crewWait
                              ReadyToWatch = @($ready); ReadyToPost = [int]$readyPost }
}

# ---------- words older versions of the app wrote into the record ----------
# The app's own lines are written in today's words (the AI-tells audit of 11-28: no middle dots, no slogans, no "quiet
# point" or "real sound", the long lines L1, L8, L10, L11 said short). The RECORDS on disk were not rewritten: clips.json
# (history, stage lines, the seats' notes), moments.json and story.json keep the words of the version that wrote them
# (measured 11-28 on one recording's clips.json: "nobody judged it" 15 times, "You post, not the app" 5, "Nobody has
# listened" 46, "only ever written, never made up" 25). A page that shows a stored line shows it through this, so an
# old record reads in today's words; the file itself is left as it is. A line in today's words comes out unchanged.
$script:StageOldDot = [string][char]0xB7
$script:StageOldWords = @(
    @('Ready for you: watch it, then press Ready to post. You post, not the app.', 'Watch it, then press Ready to post.'),
    @('The run put it in the post queue: runs are set to wait never, and it passed its check. You post, not the app.', 'Put in the post queue by the run (it passed its check).'),
    @('The run put it in the post queue: runs are set to wait never, and it passed its check.', 'Put in the post queue by the run (it passed its check).'),
    @('Queues the clip to post. You post, not the app.', 'Queues the clip to post.'),
    @("Nobody has listened: the checks measure, they cannot hear a bad join. The check's own read (does a stranger get it, is the opening the strongest thing) is not built: only the measured checks decide.", 'Measured only: a check cannot hear a bad join.'),
    @('Cuts are moved to a quiet point of the real sound.', 'Cuts are moved to a pause in the sound.'), @('moved to a quiet point of the real sound.', 'moved to a pause in the sound.'),
    @('could not be moved to a quiet point.', 'could not be moved to a pause.'),
    @('not on a quiet point', 'not on a pause'),
    @('Ready for you, at Post', 'Ready to watch, at Post'),
    @('The rules did this job. Nobody judged it.', 'The rules did this job.'), @("he rules did this seat's job: nobody judged it", 'he rules did this job'),
    @(' Nobody judged it.', ''), @(' Nobody has listened.', ''), @('Nobody has listened. ', ''), @('Nobody has listened: ', 'Measured only: '), @('Never "passed" without "nobody has listened".', 'Never "passed" without "measured only".'), @('. You post, not the app.', '.'), @('a quiet point', 'a pause'), @('the real sound', 'the sound')
)
function ConvertTo-StageShownWords([string]$Text) {
    if (-not $Text) { return '' }
    $d = $script:StageOldDot
    $s = $Text.Replace("  $d  ", ', ').Replace(" $d ", ', ').Replace($d, ',')
    foreach ($p in $script:StageOldWords) { $s = $s.Replace($p[0], $p[1]) }
    $s = [regex]::Replace($s, '(?i):\s*nobody judged it', '')
    $s = [regex]::Replace($s, 'No headline on [^:."]+: one is only ever written, never made up\. Type one in Found clips, then make the clip again\.', 'No headline. Type one in Found clips, then make the clip again.')
    return $s.Trim()
}

# One clip's history as plain text, oldest first: for the log, a test, or reading in a console.
function Format-StageHistory($history) {
    $out = @()
    foreach ($h in (Get-StageList2 $history)) {
        $when = ''; if ([string]$h.at) { try { $when = ([DateTime]::Parse([string]$h.at, $script:StageInv)).ToString('ddd d MMM, h:mm tt', $script:StageInv) } catch { $when = [string]$h.at } }
        $title = Get-StageTitle ([string]$h.stage); if ([int]$h.try -gt 1) { $title += ", try $([int]$h.try)" }
        $out += ("{0,-22} {1,-10} {2}  {3}" -f $(if ($when) { $when } else { '(time not kept)' }), "[$([string]$h.who)]", "${title}:", [string]$h.what)
        if ([string]$h.why) { $out += ((' ' * 34) + [string]$h.why) }
    }
    return $out
}
