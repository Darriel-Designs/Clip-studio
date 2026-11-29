# The stages of a clip: the record (Stages.ps1), how it is worked out from what the steps already write, and the Stages
# page (Clip-Stages.ps1). Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal,
# $root and $tmp, and the clips its make-a-clip parts left in the temp folder. Not meant to be run by itself.
# Everything here is made up or read from the temp folder. Nothing listens, nothing leaves the PC. ASCII-only source.
. (Join-Path $root 'Stages.ps1')

Write-Output 'Stages: the record of stages for every clip (made-up notes):'
$stU = [pscustomobject]@{ made = '2031-01-02T03:04:05'; recording = [pscustomobject]@{ seconds = 300 }
    songs = @([pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Test Band'; titleHow = 'read'; titleBy = 'read on the player on screen'; parts = @([pscustomobject]@{ start = 35; end = 266 }) })
    people = [pscustomobject]@{ count = 2; by = 'the face finder' }; speakers = [pscustomobject]@{ told = $false; why = 'Not worked out.' }
    tools = [pscustomobject]@{ songBySound = 'switched off' }
    transcript = [pscustomobject]@{ ear = 'test ear'; track = 'mixed'; wordTimes = $true; words = @([pscustomobject]@{ s = 1; e = 2; w = 'hi' }, [pscustomobject]@{ s = 2; e = 3; w = 'there' }); phrases = @() } }
function New-StMoment {
    return [pscustomobject]@{ decidedBy = 'measured'; nominatedBy = 'the song stops there and talk follows'; song = [pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Test Band' }
        songSpan = [pscustomobject]@{ start = 238; end = 266; seconds = 28; why = 'the last of the song before it stops' }
        after = [pscustomobject]@{ start = 266; end = 301; words = 'That was good.'; endsOn = 'a sentence end' }
        standsAlone = 'The song it reacts to plays in it.'; headline = ''; headlineBy = 'not written'; length = 59.1; songSeconds = 28; cutsOnSound = 0
        pieces = @([pscustomobject]@{ start = 238; end = 284; seconds = 46; what = 'the song, then your words' }, [pscustomobject]@{ start = 285; end = 301; seconds = 16; what = 'your words' })
        cuts = @([pscustomobject]@{ start = 284; end = 285; seconds = 0.9; why = 'a pause of 1.9 s with nothing said'; by = 'measured'; words = ''; quiet = $true })
        notes = @() }
}
function New-StCheck([string]$result = 'passed', [string]$when = '2031-01-02T04:00:00') {
    $bad = ($result -ne 'passed')
    return [pscustomobject]@{ result = $result; checked = $when; said = ''; reasons = $(if ($bad) { @('The first frame is not black and has a face: No face was found on the first frame.') } else { @() })
        checks = @([pscustomobject]@{ id = 'first-frame'; name = 'The first frame is not black and has a face'; result = $(if ($bad) { 'fail' } else { 'pass' }); value = 'brightness 80 of 255'; said = 'x'; frame = '' },
                   [pscustomobject]@{ id = 'loudness'; name = 'Loudness'; result = 'pass'; value = '-13.9 LUFS, loudest instant -1.8 dBTP'; said = 'x'; frame = '' }) }
}
function New-StDrawn([string]$head = '') { return [pscustomobject]@{ captions = @([pscustomobject]@{ s = 1; e = 2; text = 'That was' }); captionsFrom = 'your own words'; headline = $(if ($head) { [pscustomobject]@{ text = $head; seconds = 2 } } else { $null }); bar = [pscustomobject]@{ title = 'Test Song'; artist = 'Test Band' }; faces = $false } }
function New-StClip([string]$name = 'R highlight 01 at 0-03-58', [string]$title = '') {
    return [pscustomobject]@{ clip = $name; title = $title; why = 'The recording was understood first.'; source = 'bot'; recStart = 238; recLength = 64; needsHeadline = (-not $title); moment = (New-StMoment); song = [pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Test Band' } }
}
function Add-StVersion($clip, [string]$layout, [string]$result = 'passed', [string]$head = '', [string]$when = '2031-01-02T04:00:00') {
    $clip | Add-Member -NotePropertyName "drawn_$layout" -NotePropertyValue (New-StDrawn $head) -Force; $clip | Add-Member -NotePropertyName "check_$layout" -NotePropertyValue (New-StCheck $result $when) -Force; return $clip
}
Check 'there are seven stages, in order, and each says what it does, what it refuses and what is not built yet' {
    $l = @(Get-StageList); Equal (($l | ForEach-Object { $_.title }) -join ',') 'Understand,Story,Cut,Look,Sound,Check,Post'
    foreach ($s in $l) { foreach ($f in 'does', 'refuses', 'notYet', 'scope') { if (-not [string]$s.$f) { throw "$($s.id) has no $f" } } }; Equal (@($l | Where-Object { $_.scope -eq 'recording' }).Count) 2 }
Check 'who decided is always one of four: measured, the rules, the AI, you' {
    Equal (Get-StageWho 'measured') 'measured'; Equal (Get-StageWho 'measured' -Choice) 'the rules'; Equal (Get-StageWho 'the AI') 'the AI'; Equal (Get-StageWho 'opus') 'the AI'; Equal (Get-StageWho 'you') 'you'
    Equal (Get-StageWho 'the plain rules') 'the rules'; Equal (Get-StageWho 'bot') 'the rules'; Equal (Get-StageWho 'the AI, held to the plain rules' -Choice) 'the rules' }
Check 'a found clip that has not been made yet: Understand, Story and Cut are done, Look is where it is' {
    $r = Get-ClipStageRecord (New-StClip) $stU
    Equal $r.stages.understand.state 'done'; Equal $r.stages.story.state 'done'; Equal $r.stages.cut.state 'done'; Equal $r.stages.look.state 'not done yet'; Equal $r.stages.sound.state 'not done yet'; Equal $r.stages.check.state 'not done yet'; Equal $r.stages.post.state 'not done yet'; Equal $r.stage 'look'
    foreach ($id in $script:StageOrder) { if (-not [string]$r.stages.$id.line) { throw "$id says nothing" }; if ($script:StageStates -notcontains [string]$r.stages.$id.state) { throw "$id has the state '$($r.stages.$id.state)'" } } }
Check 'a made clip that passed every check waits for you at Post, and is never past it on its own' {
    $r = Get-ClipStageRecord (Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'A written headline') 'gameplay' 'passed' 'A written headline') $stU
    Equal $r.stages.look.state 'done'; Equal $r.stages.sound.state 'done'; Equal $r.stages.check.state 'done'; Equal $r.stages.post.state 'needs you'; Equal $r.stage 'post'; if ($r.stages.check.line -notmatch 'measured only') { throw 'the check line does not say it was measured only' } }
Check 'a clip that failed a check needs you at Check and is held at Post, with the reason' {
    $r = Get-ClipStageRecord (Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'A written headline') 'gameplay' 'needs a look' 'A written headline') $stU
    Equal $r.stages.check.state 'needs you'; Equal $r.stages.post.state 'held'; Equal $r.stage 'check'; if ($r.stages.check.line -notmatch 'No face was found') { throw $r.stages.check.line }
    $ln = @($r.lines | Where-Object { $_.key -eq 'check:gameplay' }); Equal $ln.Count 1; Equal $ln[0].mark 'stopped'; Equal $ln[0].who 'measured' }
Check 'a made clip with no headline needs you at Look: a headline is never made up' {
    $r = Get-ClipStageRecord (Add-StVersion (New-StClip) 'gameplay') $stU; Equal $r.stages.look.state 'needs you'; Equal $r.stage 'look'; if ($r.stages.look.line -notmatch '^No headline\. Type one in Found clips') { throw $r.stages.look.line } }
Check 'you saving a clip finishes Post, and the history says you did it' {
    $c = Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'A written headline') 'gameplay' 'passed' 'A written headline'; $c | Add-Member -NotePropertyName status -NotePropertyValue 'saved'
    $r = Get-ClipStageRecord $c $stU; Equal $r.stages.post.state 'done'; Equal (@($r.lines | Where-Object { $_.stage -eq 'post' })[0].who) 'you' }
Check 'a recording that was not understood first: Understand is "not used", and the clip is still followed through the rest' {
    $c = [pscustomobject]@{ clip = 'G highlight 01 at 0-10-00'; title = ''; why = 'The sound jumped well above normal.'; source = 'bot'; recStart = 600; recLength = 45 }
    $r = Get-ClipStageRecord $c $null; Equal $r.stages.understand.state 'not used'; Equal $r.stages.story.state 'done'; Equal $r.stages.story.by 'the rules'; Equal $r.stage 'look'
    $c.source = 'you'; Equal (Get-ClipStageRecord $c $null).stages.story.by 'you'; $c.source = 'opus'; Equal (Get-ClipStageRecord $c $null).stages.story.by 'the AI' }
Check 'the history is derived from the notes: the song and how it is known, the moment, the pieces, each cut with its reason' {
    $r = Get-ClipStageRecord (New-StClip) $stU; $ln = @($r.lines)
    foreach ($h in $ln) { if ($script:StageWhos -notcontains [string]$h.who) { throw "who is '$($h.who)'" }; if ($script:StageOrder -notcontains [string]$h.stage) { throw "stage is '$($h.stage)'" }; if (-not [string]$h.what) { throw 'a line says nothing' } }
    $u1 = @($ln | Where-Object { $_.stage -eq 'understand' })[0]; if ($u1.what -notmatch '"Test Song" by Test Band plays from 0:35 to 4:26') { throw $u1.what }; if ($u1.why -notmatch 'read on the player on screen') { throw $u1.why }; Equal $u1.at '2031-01-02T03:04:05'; Equal $u1.who 'measured'
    $cut = @($ln | Where-Object { $_.key -eq 'cut:out:1' })[0]; if ($cut.what -notmatch 'Took out 0\.9 s at 4:44' -or $cut.why -notmatch 'a pause of 1\.9 s') { throw "$($cut.what) $($cut.why)" }; Equal $cut.who 'the rules'
    $st = @($ln | Where-Object { $_.stage -eq 'story' })[0]; if ($st.why -notmatch 'The song it reacts to plays in it') { throw $st.why } }
Check 'a headline says who wrote it: the AI when the moment says so, otherwise you' {
    $c = Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'Typed by hand') 'gameplay' 'passed' 'Typed by hand'; Equal (@((Get-ClipStageRecord $c $stU).lines | Where-Object { $_.key -eq 'look:headline:gameplay' })[0].who) 'you'
    $c.moment.headline = 'Typed by hand'; $c.moment.headlineBy = 'the AI'; Equal (@((Get-ClipStageRecord $c $stU).lines | Where-Object { $_.key -eq 'look:headline:gameplay' })[0].who) 'the AI' }
Check 'the history only grows: the same thing is not written twice, a new result is a new try, and your own lines stay' {
    $c = Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'A headline') 'gameplay' 'needs a look' 'A headline'
    $h1 = @(Merge-StageHistory @() (Get-ClipStageRecord $c $stU).lines -Stamp); $h2 = @(Merge-StageHistory $h1 (Get-ClipStageRecord $c $stU).lines -Stamp); Equal $h2.Count $h1.Count
    foreach ($h in $h1) { if (-not [string]$h.at) { throw 'a line written down has no time' } }
    $mine = New-StageLine 'story' 'you' 'Kept it.' 'I like it.' '2031-01-02T05:00:00' 'said:1'; $h2 = @($h2) + $mine
    $c = Add-StVersion $c 'gameplay' 'passed' 'A headline' '2031-01-02T06:00:00'; $h3 = @(Merge-StageHistory $h2 (Get-ClipStageRecord $c $stU).lines -Stamp)
    $ck = @($h3 | Where-Object { $_.key -eq 'check:gameplay' }); Equal $ck.Count 2; Equal $ck[0].mark 'stopped'; Equal $ck[1].mark 'passed'; Equal $ck[1].try 2; Equal $ck[1].at '2031-01-02T06:00:00'
    Equal @($h3 | Where-Object { $_.key -eq 'said:1' -and $_.who -eq 'you' }).Count 1; Equal (Format-StageHistory $h3 | Where-Object { $_ -match 'Check, try 2:' } | Measure-Object).Count 1 }
Check 'the sound level before and after is kept from what the leveller said, and a new version starts a new note' {
    $script:StageLevels = @()
    [void](Set-StageLevel 'C:\x\~render abc.mp4' ([pscustomobject]@{ Changed = $true; Said = 'sound levelled'; Before = [pscustomobject]@{ I = -21.34; TP = -6.4 }; After = [pscustomobject]@{ I = -14.2; TP = -1.9 }; Mode = 'steady' }))
    $same = [pscustomobject]@{ Changed = $true; Said = 'levelled again'; Before = [pscustomobject]@{ I = -15.0; TP = -2.0 }; After = [pscustomobject]@{ I = -13.9; TP = -1.8 }; Mode = 'follows' }
    $back = Set-StageLevel 'C:\x\clip gameplay 9x16.mp4' $same; if (-not [object]::ReferenceEquals($back, $same)) { throw 'the result does not come back as it went in' }
    $n = Get-StageLevelNote $script:StageLevels; Equal $n.before.lufs '-21.3'; Equal $n.after.lufs '-13.9'; Equal $n.changed 'True'; Equal $n.mode 'follows'; if ($n.said -notmatch 'sound levelled; then levelled again') { throw $n.said }
    [void](Set-StageLevel 'C:\x\~render def.mp4' ([pscustomobject]@{ Changed = $false; Said = 'already at the level'; Before = [pscustomobject]@{ I = -14.1; TP = -2.0 }; After = $null; Mode = 'left' }))
    Equal @($script:StageLevels).Count 1; $n = Get-StageLevelNote $script:StageLevels; Equal $n.changed 'False'; Equal $n.after.lufs '-14.1'; $script:StageLevels = @()
    $c = Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'A headline') 'gameplay' 'passed' 'A headline'; $c | Add-Member -NotePropertyName level_gameplay -NotePropertyValue ([pscustomobject]@{ before = [pscustomobject]@{ lufs = -21.3 }; after = [pscustomobject]@{ lufs = -13.9 }; changed = $true; said = 'sound levelled'; at = '2031-01-02T03:59:00' })
    $s = @((Get-ClipStageRecord $c $stU).lines | Where-Object { $_.key -eq 'sound:gameplay' })[0]; if ($s.what -notmatch 'brought from -21\.3 to -13\.9 LUFS') { throw $s.what }; Equal $s.who 'measured'; Equal $s.at '2031-01-02T03:59:00' }

Write-Output 'Stages: the record is written with the clip, and only through the one safe writer:'
$stDir = Join-Path $tmp 'stages\recs\Highlights\2031-01-02 03-04-05'; New-Item -ItemType Directory -Force (Join-Path $stDir 'Formatted') | Out-Null
$stMeta = Join-Path $stDir 'clips.json'; $stA = '2031-01-02 03-04-05 highlight 01 at 0-03-58'; $stB = '2031-01-02 03-04-05 highlight 02 at 0-10-00'
function Read-StClips { return @((Get-Content -LiteralPath $stMeta -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) }
Check 'the record is saved for every clip of a recording, and nothing else in its notes is touched' {
    Save-TextSafe $stMeta (ConvertTo-Json @((Add-StVersion (New-StClip $stA 'A written headline') 'gameplay' 'needs a look' 'A written headline'), (New-StClip $stB)) -Depth 8)
    Save-TextSafe (Join-Path $stDir 'understanding.json') (ConvertTo-Json $stU -Depth 8)
    Save-TextSafe (Join-Path $stDir 'moments.json') (ConvertTo-Json ([pscustomobject]@{ decidedBy = 'the plain rules'; notes = @('A note.'); heldBack = @([pscustomobject]@{ at = 93; clock = '1:33'; kind = 'during'; nominatedBy = 'loudness'; why = 'By rule it is not a clip of its own.'; decidedBy = 'measured' }) }) -Depth 6)
    Equal (Save-RecordingStages $stDir) 2; $all = Read-StClips; Equal $all.Count 2
    Equal $all[0].stage 'check'; Equal $all[0].stages.check.state 'needs you'; Equal $all[1].stage 'look'; Equal $all[0].title 'A written headline'; Equal $all[0].moment.song.title 'Test Song'; Equal @($all[0].moment.pieces).Count 2
    if (@($all[0].history).Count -lt 6) { throw "only $(@($all[0].history).Count) history lines" }; foreach ($h in @($all[0].history)) { if (-not [string]$h.at) { throw 'a saved line has no time' } } }
Check 'saving the record again changes nothing; a clip made again gains a second try and keeps the first' {
    $n1 = @((Read-StClips)[0].history).Count; [void](Save-RecordingStages $stDir); Equal @((Read-StClips)[0].history).Count $n1
    Update-ClipMeta $stMeta $stA @{ check_gameplay = (New-StCheck 'passed' '2031-01-02T07:00:00') }; Save-ClipStages $stMeta $stA
    $a = (Read-StClips)[0]; Equal $a.stage 'post'; Equal $a.stages.post.state 'needs you'; $ck = @($a.history | Where-Object { $_.key -eq 'check:gameplay' }); Equal $ck.Count 2; Equal $ck[1].try 2 }
Check 'a line you write is kept with your name on it, and a stage or a who that does not exist is refused' {
    Add-ClipHistory $stMeta $stB 'story' 'you' 'Kept this moment.' 'It is the best one.'
    $b = (Read-StClips)[1]; $mine = @($b.history | Where-Object { $_.who -eq 'you' }); Equal $mine.Count 1; Equal $mine[0].what 'Kept this moment.'; if (-not [string]$mine[0].at) { throw 'no time' }
    [void](Save-RecordingStages $stDir); Equal @((Read-StClips)[1].history | Where-Object { $_.who -eq 'you' }).Count 1
    $threw = $false; try { Add-ClipHistory $stMeta $stB 'polish' 'you' 'x' } catch { $threw = $true }; Equal $threw 'True'; $threw = $false; try { Add-ClipHistory $stMeta $stB 'story' 'somebody' 'x' } catch { $threw = $true }; Equal $threw 'True' }
Check 'your call at Story: holding a moment back holds it at Post, keeping it again lifts the hold, and both are in the history as you' {
    Equal (Set-ClipStoryChoice $stMeta $stB 'held') 'True'; $b = (Read-StClips)[1]; Equal $b.stages.story.state 'held'; Equal $b.stages.story.by 'you'; Equal $b.stages.post.state 'held'; Equal $b.stage 'story'
    $l = @($b.history | Where-Object { $_.who -eq 'you' -and $_.what -eq 'Held this clip back.' }); Equal $l.Count 1; if (-not [string]$l[0].at) { throw 'no time' }
    Equal (Set-ClipStoryChoice $stMeta $stB 'held') 'False'; Equal @((Read-StClips)[1].history | Where-Object { $_.what -eq 'Held this clip back.' }).Count 1
    Equal (Set-ClipStoryChoice $stMeta $stB 'kept' 'It is the one.') 'True'; $b = (Read-StClips)[1]; Equal $b.stages.story.state 'done'; Equal $b.stage 'look'; $k = @($b.history | Where-Object { $_.what -eq 'Kept this clip again.' }); Equal $k.Count 1; Equal $k[0].who 'you'; Equal $k[0].why 'It is the one.'
    $threw = $false; try { [void](Set-ClipStoryChoice $stMeta $stB 'maybe') } catch { $threw = $true }; Equal $threw 'True' }
Check 'the record is written only through Update-ClipMeta, and the finder and the clip maker each write it in one place' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Stages.ps1')); foreach ($bad in 'WriteAllText', 'WriteAllLines', 'Set-Content', 'Out-File', 'Save-TextSafe', 'Add-Content') { if ($t -match "(?m)^[^#\r\n]*\b$bad\b") { throw "Stages.ps1 writes a file with $bad" } }
    if (([regex]::Matches($t, 'Update-ClipMeta \$MetaFile \$ClipBase @\{')).Count -ne 5) { throw 'the writes are not the five expected (stages, history, your Story choice, the level, your yes to posting)' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($t -notmatch "'clips\.json'\), \(ConvertTo-Json @\(\`$script:titles\) -Depth 8\)[^\r\n]*\r?\n[^\r\n]*\r?\n[^\r\n]*Save-RecordingStages \`$outDir") { throw 'the finder does not write the record after the notes' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); Equal (([regex]::Matches($t, 'Save-ClipStageNotes \(Join-Path \$clip\.DirectoryName ''clips\.json''\) \$clip\.BaseName \$layoutName')).Count) 1; Equal (([regex]::Matches($t, 'Set-StageLevel \$out(Tmp)? \(Set-ClipLoudness \$out(Tmp)?\)')).Count) 4 }
Check 'one recording as its stages: the rail, the held-back moments with their reasons, and what needs you' {
    $r = Get-RecordingStages $stDir; Equal $r.Clips.Count 2; Equal $r.Held.Count 1; Equal $r.Held[0].why 'By rule it is not a clip of its own.'; Equal $r.Kind 'Reactions'
    foreach ($id in $script:StageOrder) { $x = $r.Rail.$id; foreach ($f in 'state', 'head', 'sub', 'knows') { if (-not [string]$x.$f) { throw "$id has no $f" } } }
    Equal $r.Rail.understand.state 'done'; Equal $r.Rail.story.head '2 clips kept'; Equal $r.Rail.story.sub '1 held back'; if ($r.Rail.story.knows -notmatch 'plain rules') { throw $r.Rail.story.knows }
    Equal $r.Rail.post.state 'needs you'; Equal $r.Rail.check.state 'not done yet'; Equal @($r.Needs | Where-Object { $_.Kind -eq 'ready' }).Count 1
    Update-ClipMeta $stMeta $stA @{ check_gameplay = (New-StCheck 'needs a look' '2031-01-02T08:00:00') }; $r = Get-RecordingStages $stDir; Equal $r.Rail.check.state 'needs you'; Equal $r.Rail.check.head '1 stopped here'; Equal @($r.Needs | Where-Object { $_.Kind -eq 'stopped' -and $_.Stage -eq 'check' }).Count 1
    Equal $r.Clips[0].Kept 'True'; Equal @($r.Clips[0].History | Where-Object { $_.key -eq 'check:gameplay' }).Count 3 }
Check 'a recording with nothing kept still shows why: its held-back moments are read without any clips' {
    $d2 = Join-Path $tmp 'stages\recs\Highlights\2031-01-03 03-04-05'; New-Item -ItemType Directory -Force $d2 | Out-Null
    Save-TextSafe (Join-Path $d2 'moments.json') (ConvertTo-Json ([pscustomobject]@{ decidedBy = 'the plain rules'; notes = @(); heldBack = @([pscustomobject]@{ at = 10; clock = '0:10'; kind = 'talk'; nominatedBy = 'loudness'; why = 'No song, no clip.'; decidedBy = 'measured' }) }) -Depth 6)
    $r = Get-RecordingStages $d2; Equal $r.Clips.Count 0; Equal $r.Held.Count 1; Equal $r.Rail.understand.state 'not used'; Equal $r.Rail.cut.state 'not done yet'; Equal $r.Needs.Count 0 }

Write-Output 'Stages: the record on clips the real finder and clip maker just made:'
if ($script:skipped -or -not $mkRecs) { Skip 'the record of stages on a clip made by the real finder and clip maker: no clip was made (ffmpeg and ffprobe were not found on this PC)' }
else {
    $mkMeta = Join-Path (Join-Path (Join-Path $mkRecs 'Highlights') $mkName) 'clips.json'
    Check 'the clip the make-a-clip check made has its stage, its seven stages and its history, written by the finder and the clip maker' {
        $e = @((Get-Content -LiteralPath $mkMeta -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]
        foreach ($id in $script:StageOrder) { if ($script:StageStates -notcontains [string]$e.stages.$id.state) { throw "${id}: '$($e.stages.$id.state)'" } }
        Equal $e.stages.understand.state 'not used'; Equal $e.stages.story.state 'done'; Equal $e.stages.cut.state 'done'
        $h = @($e.history); foreach ($x in $h) { if ($script:StageWhos -notcontains [string]$x.who) { throw "who: $($x.who)" }; if (-not [string]$x.at) { throw "no time on: $($x.what)" } }
        foreach ($need in 'story', 'cut', 'look', 'sound', 'check') { if (-not @($h | Where-Object { $_.stage -eq $need }).Count) { throw "nothing in the history for $need" } } }
    Check 'its sound level before and after was kept: it was brought up to -14, give or take 1' {
        $e = @((Get-Content -LiteralPath $mkMeta -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; $lv = $e.level_fill; if (-not $lv) { throw 'no level was kept' }
        if ($null -eq $lv.before -or $null -eq $lv.after) { throw "before or after is missing: $($lv.said)" }; if ([Math]::Abs([double]$lv.after.lufs + 14) -gt 1.0) { throw "after: $($lv.after.lufs)" }
        $s = @($e.history | Where-Object { $_.key -eq 'sound:fill' }); if (-not $s.Count -or $s[-1].what -notmatch '(brought from -?\d+\.\d to|already at) -1[345]\.\d LUFS') { throw "the history says: $(@($s | ForEach-Object { $_.what }) -join ' / ')" }; Equal $s[-1].who 'measured' }
}
if (-not $urRecs -or -not (Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $urRecs 'Highlights') $urName) 'clips.json'))) { Skip 'the record of stages on a Reactions clip made from pieces: that clip was not made on this PC' }
else {
    Check 'the Reactions clip made from pieces: Story and Cut say the rules decided, Check stopped it, and Post is held' {
        $e = @((Get-Content -LiteralPath (Join-Path (Join-Path (Join-Path $urRecs 'Highlights') $urName) 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]
        Equal $e.stages.understand.state 'done'; Equal $e.stages.story.by 'the rules'; Equal $e.stages.check.state 'needs you'; Equal $e.stages.post.state 'held'; Equal $e.stage $(if ($e.stages.look.state -eq 'needs you') { 'look' } else { 'check' })
        if (-not @($e.history | Where-Object { $_.key -like 'cut:out:*' -and $_.why -match 'Because ' }).Count) { throw 'no cut with its reason in the history' }
        $ck = @($e.history | Where-Object { $_.key -like 'check:*' }); if (-not $ck.Count -or $ck[-1].mark -ne 'stopped') { throw 'the stop at Check is not in the history' } }
}

Write-Output 'Stages: the page:'
Check 'the look of a stage is in Theme.ps1: the rail node, the stage dot, the state chip, for every state' {
    . (Join-Path $root 'Theme.ps1'); $th = Get-ClipTheme
    foreach ($st in 'done', 'needs you', 'ready', 'held', 'not done yet', 'not used') {
        foreach ($x in (Get-ClipRailNodeXaml $th $st '4'), (Get-ClipStageDotXaml $th $st), (Get-ClipStateChipXaml $th 'Words' $st)) { [void][xml]$x }
        if (-not (Get-ClipStateLook $th $st).Word) { throw "no word for $st" } }
    foreach ($who in $script:StageWhos) { [void][xml](Get-ClipStateChipXaml $th 'x' $who) }
    $t = Get-ClipThemeXaml $th; foreach ($k in 'RailPick', 'StageRow', 'Link') { if ($t -notmatch "x:Key=`"$k`"") { throw "Theme.ps1 has no $k" } }
    Equal (Get-ClipTint '#FF112233' '24') '#24112233' }
Check 'the Stages page types no colour of its own and draws nothing under 11 px' {
    $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'Clip-Stages.ps1'))) { $n++
        if ($line -match '#[0-9A-Fa-f]{6,8}\b') { throw "a colour is typed on line $n" }
        foreach ($m in [regex]::Matches($line, 'FontSize=[''"`]+(\d+(\.\d+)?)')) { if ([double]::Parse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture) -lt 11 -and $line -notmatch 'FontFamily=[''"`]+\$iconFont[''"`]+ FontSize=[''"`]+' + [regex]::Escape($m.Groups[1].Value)) { throw "text of $($m.Groups[1].Value) px on line $n" } } } }
Check 'the window knows the page: a Stages tab, its file, and the page follows the pattern the other pages do' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')); foreach ($need in 'x:Name="NavStages" GroupName="nav" Tag="stages"', "stages = 'Clip-Stages\.ps1'", "'NavReview', 'NavStages', 'NavRecords'") { if ($t -notmatch $need) { throw "Clip-Home.ps1 has no: $need" } }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Stages.ps1')); foreach ($need in 'function Enter-Page', 'function Leave-Page', 'function Close-Page', '\$script:PageContent = \$page', 'Get-RecordingStages') { if ($t -notmatch $need) { throw "Clip-Stages.ps1 has no: $need" } }
    foreach ($bad in 'Update-ClipMeta', 'Save-ClipStages', 'Add-ClipHistory', 'Save-TextSafe', 'Set-Content') { if ($t -match "(?m)^[^#\r\n]*\b$bad\b") { throw "the page calls ${bad}: the only thing it may write is your Story choice" } }
    Equal (([regex]::Matches($t, '(?m)^[^#\r\n]*\bSet-ClipStoryChoice\b')).Count) 1 }
Check 'Made clips links each clip to its history, and saving a clip writes its record again' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Library.ps1')); foreach ($need in 'x:Name="HowButton"', "clipstudio-stages-clip\.txt", "clipstudio-nav\.txt'\), 'stages'\)", "status = 'saved' \}\r?\n\s*try \{ Save-ClipStages") { if ($t -notmatch $need) { throw "Clip-Library.ps1 has no: $need" } } }
# The page is built and drawn for real, by itself (not inside the window), from the made-up recording above. It reads only.
function Invoke-StagesDraw([string]$png, [string]$stage = '', [string]$clip = '', [string]$light = '0', [string]$skin = '') {
    $old = @{ r = $env:CLIPSTUDIO_RECORDINGS; s = $env:CLIP_PREVIEW_STAGE; c = $env:CLIP_PREVIEW_CLIP; l = $env:CLIPSTUDIO_LIGHT; k = $env:CLIPSTUDIO_SKIN }
    try {
        if ($skin) { $env:CLIPSTUDIO_SKIN = $skin }      # light is a studio, ocean or volt thing: Control room is always dark, and is the default now
        $env:CLIPSTUDIO_RECORDINGS = Join-Path $tmp 'stages\recs'; $env:CLIP_PREVIEW_STAGE = $stage; $env:CLIP_PREVIEW_CLIP = $clip; $env:CLIPSTUDIO_LIGHT = $light
        $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Stages.ps1') -Preview $png 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0 -or $out.Trim()) { throw "the page said: $($out.Trim())" }
        if (-not (Test-Path -LiteralPath $png) -or (Get-Item -LiteralPath $png).Length -lt 20000) { throw 'no picture, or an empty one' }
        Add-Type -AssemblyName PresentationCore; $fs = [IO.File]::OpenRead($png); try { $d = [Windows.Media.Imaging.BitmapDecoder]::Create($fs, 'None', 'OnLoad'); return [pscustomobject]@{ W = $d.Frames[0].PixelWidth; H = $d.Frames[0].PixelHeight } } finally { $fs.Close() }
    } finally { $env:CLIPSTUDIO_RECORDINGS = $old.r; $env:CLIP_PREVIEW_STAGE = $old.s; $env:CLIP_PREVIEW_CLIP = $old.c; $env:CLIPSTUDIO_LIGHT = $old.l; $env:CLIPSTUDIO_SKIN = $old.k }
}
$stBefore = (Get-FileHash -LiteralPath $stMeta).Hash
$stWpfOnly = 'the Stages page picture: Clip-Stages.ps1 is a Windows screen (WPF), which this machine does not have'      # JOIN 3 (JUNIPER 11-29, a Mac: Add-Type at Clip-Stages.ps1:22)
Check 'the Stages page builds and draws from a recording''s notes: the rail, the clips, what needs you (dark)' { if (-not (Test-ClipIsWindows)) { Skip $stWpfOnly; return }; $p = Invoke-StagesDraw (Join-Path $tmp 'stages-rail.png'); if ($p.W -lt 1200 -or $p.H -lt 700) { throw "the picture is $($p.W) x $($p.H)" } }
Check 'every one of the seven stages can be picked and draws its own work' { if (-not (Test-ClipIsWindows)) { Skip $stWpfOnly; return }; foreach ($id in $script:StageOrder) { $p = Invoke-StagesDraw (Join-Path $tmp "stages-$id.png") $id; if ($p.H -lt 700) { throw "$id drew $($p.H) px tall" } } }
Check 'one clip''s history page builds and draws (light), and is a different picture from the rail' { if (-not (Test-ClipIsWindows)) { Skip $stWpfOnly; return }; $p = Invoke-StagesDraw (Join-Path $tmp 'stages-clip.png') '' '1' '1' 'studio'; if ($p.W -lt 1200 -or $p.H -lt 600) { throw "the picture is $($p.W) x $($p.H)" }; if ((Get-FileHash -LiteralPath (Join-Path $tmp 'stages-clip.png')).Hash -eq (Get-FileHash -LiteralPath (Join-Path $tmp 'stages-rail.png')).Hash) { throw 'the same picture as the rail' } }
Check 'drawing the page changed nothing in the recording''s notes: it only reads' { Equal (Get-FileHash -LiteralPath $stMeta).Hash $stBefore }

. (Join-Path $PSScriptRoot 'Build2-Tests.ps1')      # the second round on stages: the leveller, Post, send back, a run that stops after Story
. (Join-Path $PSScriptRoot 'Seats-Tests.ps1')      # the seats: who works each stage, the notes, send-back by the app, a seat that waits for you
