# The seats: who works each stage (Seats.ps1), the note each seat leaves, send-back by the app with its caps, a seat that
# waits for you, your hands on a seat's work, and the pages that show them (Clip-Stages.ps1, Seat-Desk.ps1,
# Clip-Seats.ps1). Run by Tests\Run-Tests.ps1 (through Stages-Tests.ps1, which dot-sources this file): it uses that
# file's Check, Equal, $root and $tmp and the made-up clips of Stages-Tests.ps1. Not meant to be run by itself.
# Everything here is made up or read from the temp folder. The one AI in it is a stand-in server on this PC.
# Nothing listens, nothing leaves the PC, and your own seats (Feedback\seats.json) are never read. ASCII-only source.
. (Join-Path $root 'Send-Back.ps1')

$seT = Join-Path $tmp 'seats'; New-Item -ItemType Directory -Force $seT | Out-Null
$seFile = [string]$env:CLIP_SEATS_FILE
function Reset-Seats { if ($seFile -and (Test-Path -LiteralPath $seFile)) { Remove-Item -LiteralPath $seFile -Force } }
function With-AiPicks([bool]$on, [scriptblock]$do) { $old = $script:SettingsFile; $script:SettingsFile = Join-Path $seT 'set.json'; try { [IO.File]::WriteAllText($script:SettingsFile, $(if ($on) { '{"aiPicks":true}' } else { '{"aiPicks":false}' })); & $do } finally { $script:SettingsFile = $old } }
function New-SeMoment([double]$first = 238) {
    return [pscustomobject]@{ decidedBy = 'measured'; nominatedBy = 'the song stops there and talk follows'; kind = 'after'; song = [pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Test Band' }
        songSpan = [pscustomobject]@{ start = 238; end = 266; seconds = 28; why = 'the last of the song before it stops' }; reaction = [pscustomobject]@{ what = 'not written' }
        after = [pscustomobject]@{ start = 266; end = 301; words = 'That was good.'; endsOn = 'a sentence end'; endsOnSentence = $true }
        standsAlone = 'The song it reacts to plays in it.'; headline = ''; headlineBy = 'not written'; length = (301 - $first - 1); songSeconds = 28; songShare = 0.45; cutsOnSound = 0
        pieces = @([pscustomobject]@{ start = $first; end = 284; seconds = (284 - $first); what = 'the song, then your words' }, [pscustomobject]@{ start = 285; end = 301; seconds = 16; what = 'your words' })
        cuts = @([pscustomobject]@{ start = 284; end = 285; seconds = 1; why = 'a pause of 1.9 s with nothing said'; by = 'measured'; words = ''; quiet = $true }); notes = @() }
}
# A made-up recording's clips folder: one clip with a moment and one finished version, checked.
function New-SeDir([string]$name, [string]$result = 'passed', [string[]]$fail = @(), [double]$first = 238) {
    $d = Join-Path $seT $name; if (Test-Path $d) { Remove-Item $d -Recurse -Force }; New-Item -ItemType Directory -Force $d | Out-Null
    $c = New-StClip 'R highlight 01 at 0-03-58' 'The verdict came early'; $c.moment = (New-SeMoment $first); $c.recStart = [Math]::Min(236, $first); $c.recLength = 66
    $c = Add-StVersion $c 'hook' $result 'The verdict came early'
    if ($fail.Count) { Set-SeCheck $c $fail }
    [IO.File]::WriteAllText((Join-Path $d 'clips.json'), (ConvertTo-Json @($c) -Depth 9)); [IO.File]::WriteAllText((Join-Path $d 'understanding.json'), ($stU | ConvertTo-Json -Depth 9))
    [void](Save-RecordingStages $d); return $d
}
# Sets which measured checks failed on a made-up clip (ids from Check-Clip.ps1); every other check passes. 'said:<text>' gives the first one its words.
function Set-SeCheck($clip, [string[]]$fail, [string]$when = '') {
    $names = @{ 'song-first' = 'The song is heard inside the first 3 seconds'; 'sentence-end' = 'The clip ends where a sentence ends'; 'loudness' = 'Loudness'; 'headline' = 'The headline'; 'safe-areas' = 'Words inside the safe areas'; 'reaction-shown' = 'The reaction shows while the song plays'; 'picture-sound' = 'Picture and sound the same length'; 'first-frame' = 'The first frame is not black and has a face'; 'song-card' = 'The song card shows the song''s title' }
    $said = 'It failed.'; $ids = @(); foreach ($f in $fail) { if ($f -like 'said:*') { $said = $f.Substring(5) } else { $ids += $f } }
    $notRun = @($ids | Where-Object { $_ -like 'notrun:*' } | ForEach-Object { $_.Substring(7) }); $ids = @($ids | Where-Object { $_ -notlike 'notrun:*' })
    $checks = @(); foreach ($k in $names.Keys) { $r = 'pass'; if ($ids -contains $k) { $r = 'fail' } elseif ($notRun -contains $k) { $r = 'not checked' }; $checks += [pscustomobject]@{ id = $k; name = $names[$k]; result = $r; value = 'measured value'; said = $(if ($r -eq 'pass') { 'x' } else { $said }); frame = '' } }
    $bad = [bool]($ids.Count -or $notRun.Count)
    $ck = [pscustomobject]@{ result = $(if ($bad) { 'needs a look' } else { 'passed' }); checked = $(if ($when) { $when } else { (Get-Date).ToString('s') + '.' + (Get-Random -Maximum 9999) }); said = ''; reasons = @($checks | Where-Object { $_.result -ne 'pass' } | ForEach-Object { "$($_.name): $($_.said)" }); checks = $checks }
    $clip | Add-Member -NotePropertyName check_hook -NotePropertyValue $ck -Force
}
function Get-SeMeta([string]$d) { return (Read-StageMeta (Join-Path $d 'clips.json') 'R highlight 01 at 0-03-58') }
function Set-SeFail([string]$d, [string[]]$fail) { $m = Get-SeMeta $d; Set-SeCheck $m $fail; Update-ClipMeta (Join-Path $d 'clips.json') 'R highlight 01 at 0-03-58' @{ check_hook = $m.check_hook }; Save-ClipStages (Join-Path $d 'clips.json') 'R highlight 01 at 0-03-58' }
$seClip = 'R highlight 01 at 0-03-58'

Write-Output 'Seats, step 1: the seats as a table and a record:'
Check 'the tests never touch your own seats: the seats file is one in the temp folder' { if (-not $seFile -or $seFile -notlike "$((Get-ClipTempDir))*") { throw "seats file: '$seFile'" }; Equal (Get-CrewSeatsFile) $seFile; Reset-Seats }
Check 'there are eight seats, with plain role names, and every stage has exactly one seat' {
    $s = @(Get-CrewSeats); Equal (($s | ForEach-Object { $_.name }) -join ',') 'Labeller,Story writer,Editor,Designer,Sound,Check,Poster,The app'
    foreach ($st in (Get-StageList)) { Equal @($s | Where-Object { $_.stage -eq $st.id }).Count 1 }; Equal ($s | Where-Object { $_.id -eq 'ops' }).stage ''
    Equal (Get-CrewSeatOfStage 'cut') 'editor'; Equal (Get-CrewStageOfSeat 'gate') 'check'; Equal (Get-CrewNextSeat 'story') 'editor'; Equal (Get-CrewNextSeat 'poster') ''; Equal (Get-CrewNextSeat 'ops') '' }
Check 'every seat has a brief: plain ASCII, under its size, and as long as the design counted it' {
    $want = @{ labeller = 158; story = 495; editor = 438; designer = 337; sound = 207; gate = 419; poster = 226; ops = 150 }
    foreach ($s in (Get-CrewSeats)) { if (-not $s.brief) { throw "$($s.id) has no brief" }; if ($s.brief -match '[^\x09\x0A\x0D\x20-\x7E]') { throw "$($s.id): not ASCII" }; if ($s.brief.Length -gt $s.briefMax) { throw "$($s.id): $($s.brief.Length) letters, over $($s.briefMax)" }
        Equal $s.briefWords $want[$s.id]; Equal $s.briefIs 'app'; if (-not $s.holds.Count) { throw "$($s.id) holds nothing" } } }
Check 'the owner''s own words are in the briefs that judge, exactly as he wrote them' { foreach ($id in 'story', 'gate') { if ((Get-CrewSeat $id).brief -notmatch 'thats not a good clip cause it doesnt even show what were reacting to thats not an intelligently made clip and poor judgement') { throw "$id" } } }
Check 'no name, handle or address is in the seats: plain role names only' { $t = [IO.File]::ReadAllText((Join-Path $root 'Seats.ps1')); if ($t -match '@[A-Za-z0-9_]{3,}\b' -or $t -match '[A-Za-z0-9._-]+@[A-Za-z0-9-]+\.[a-z]{2,}') { throw 'a handle or an address' } }
Check 'with nothing chosen: the AI sits where the app has one today (the Story writer, when AI picks is on) and the rules elsewhere' {
    Reset-Seats; With-AiPicks $false { Equal (Get-CrewSeat 'story').who 'rules'; Equal (Get-CrewSeatWorker 'story').By 'the rules' }
    With-AiPicks $true { Equal (Get-CrewSeat 'story').who 'ai'; Equal (Get-CrewSeatWorker 'story').By 'the AI'; Equal (Get-CrewSeatWorker 'story').Sends 'True' }
    foreach ($id in 'editor', 'designer', 'gate') { Equal (Get-CrewSeat $id).who 'rules' }; Equal (Get-CrewSeat 'poster').who 'you'; Equal (Get-CrewSeat 'story').whoSet 'False' }
Check 'Labeller, Sound and Ops are never given to an AI, and say why not' {
    foreach ($id in 'labeller', 'sound', 'ops') { $s = Get-CrewSeat $id; Equal $s.may.Count 0; Equal $s.stays 'True'; Equal (Get-CrewSeatWorker $id).By 'measured'; $msg = ''; try { Set-CrewSeatWho $id 'ai' } catch { $msg = $_.Exception.Message }; if ($msg -notmatch 'always worked by the app') { throw "$id took an AI: $msg" } }
    $msg = ''; try { Set-CrewSeatWho 'poster' 'rules' } catch { $msg = $_.Exception.Message }; if ($msg -notmatch 'The AI, You') { throw $msg } }
Check 'who sits in a seat, stays on this PC and wait for me are kept in your own file and read back' {
    Reset-Seats; Set-CrewSeatWho 'editor' 'you'; Set-CrewSeatStays 'gate' $true; Set-CrewSeatWait 'designer' $true
    Equal (Get-CrewSeat 'editor').who 'you'; Equal (Get-CrewSeat 'gate').stays 'True'; Equal (Get-CrewSeat 'designer').wait 'True'; Equal (Get-CrewSeat 'story').wait 'False'
    Equal ((Get-CrewWaitSeats) -join ',') 'editor,designer'; $j = Get-Content $seFile -Raw | ConvertFrom-Json; Equal $j.seats.editor.who 'you'
    $msg = ''; try { Set-CrewSeatWait 'sound' $true } catch { $msg = $_.Exception.Message }; if ($msg -notmatch 'cannot stop at the Sound') { throw $msg }; Reset-Seats }
Check 'a seat set to the AI that has no call of its own says plainly "not built yet: the rules did this job"' {
    Reset-Seats; foreach ($id in 'editor', 'designer', 'gate') { Set-CrewSeatWho $id 'ai'; $w = Get-CrewSeatWorker $id; Equal $w.By 'the rules'; Equal $w.NotBuilt 'True'; Equal $w.Sends 'False'; if ($w.Says -notmatch '^Not built yet: the rules did this job') { throw "$id says: $($w.Says)" } }
    Set-CrewSeatWho 'poster' 'ai'; $w = Get-CrewSeatWorker 'poster'; if ($w.Says -notmatch '^Not built yet') { throw $w.Says }; Equal $w.Sends 'False'; Reset-Seats }
Check 'the Story writer set to the AI is today''s judge call and nothing more: no AI when it stays on the PC, is the rules'', is yours, or AI picks is off' {
    Reset-Seats; With-AiPicks $true {
        Equal (Test-CrewStoryAi) 'True'; Set-CrewSeatWho 'story' 'ai'; Equal (Test-CrewStoryAi) 'True'
        Set-CrewSeatStays 'story' $true; Equal (Test-CrewStoryAi) 'False'; $w = Get-CrewSeatWorker 'story'; Equal $w.By 'the rules'; if ($w.Says -notmatch 'stays on this PC') { throw $w.Says }
        Set-CrewSeatStays 'story' $false; Set-CrewSeatWho 'story' 'rules'; Equal (Test-CrewStoryAi) 'False'; Set-CrewSeatWho 'story' 'you'; Equal (Test-CrewStoryAi) 'False'; Equal (Get-CrewSeatWorker 'story').By 'you' }
    Set-CrewSeatWho 'story' 'ai'; With-AiPicks $false { $w = Get-CrewSeatWorker 'story'; Equal $w.By 'the rules'; if ($w.Says -notmatch 'off in Settings') { throw $w.Says } }; Reset-Seats }
Check 'your version of a brief is used until the app''s is put back, and the app''s stays in the code' {
    Reset-Seats; $app = (Get-CrewSeat 'editor').briefApp; Equal (Set-CrewBrief 'editor' "You are the EDITOR.`nLet the sung line finish.") 'True'
    $s = Get-CrewSeat 'editor'; Equal $s.briefIs 'yours'; Equal $s.briefWords 9; Equal $s.briefApp $app; if (-not $s.briefChanged) { throw 'no date' }; Equal (Get-CrewSeat 'designer').briefIs 'app'
    Reset-CrewBrief 'editor'; Equal (Get-CrewSeat 'editor').briefIs 'app'; Equal (Get-CrewSeat 'editor').brief $app
    [void](Set-CrewBrief 'editor' 'Mine.'); Equal (Set-CrewBrief 'editor' $app) 'False'; Equal (Get-CrewSeat 'editor').briefIs 'app'; Reset-Seats }
Check 'a rule made for a seat is that seat''s alone, is not kept twice, and can be deleted' {
    Reset-Seats; Equal (Add-CrewSeatRule 'editor' '  Let the sung line   finish before she talks. ') 'True'; Equal (Add-CrewSeatRule 'editor' 'let the sung line finish before she talks.') 'False'; Equal (Add-CrewSeatRule 'editor' ('x' * 301)) 'False'; Equal (Add-CrewSeatRule 'ops' 'never') 'False'
    Equal (Get-CrewSeat 'editor').rules.Count 1; Equal (Get-CrewSeat 'editor').rules[0] 'Let the sung line finish before she talks.'; foreach ($id in 'story', 'designer', 'gate', 'poster') { Equal (Get-CrewSeat $id).rules.Count 0 }
    if ((Get-CrewSeatRulesText 'editor') -notmatch '- Let the sung line finish') { throw 'not in the text' }; Equal (Get-CrewSeatRulesText 'designer') ''
    if ((Get-CrewSystemText 'editor') -notmatch 'Let the sung line finish') { throw 'the seat''s own text has no rule' }; if ((Get-CrewSystemText 'designer') -match 'Let the sung line finish') { throw 'another seat got it' }
    Equal (Remove-CrewSeatRule 'editor' 'Let the sung line finish before she talks.') 'True'; Equal (Get-CrewSeat 'editor').rules.Count 0; Reset-Seats }
Check 'the limits: 5 clips, 2 send-backs and 40 calls unless changed, and held inside sensible ends' {
    Reset-Seats; $l = Get-CrewLimits; Equal "$($l.clips),$($l.sendBacks),$($l.calls)" '5,2,40'; Set-CrewLimits 99 9 0; $l = Get-CrewLimits; Equal "$($l.clips),$($l.sendBacks),$($l.calls)" '30,5,1'; Set-CrewLimits 3 0 12; Equal (Get-CrewLimits).sendBacks 0; Reset-Seats }
Check 'what a run costs is worked out from the seats as set: one call when the Story writer is the AI, none otherwise' {
    Reset-Seats; With-AiPicks $true { Equal (Get-CrewRunCost).Calls 1; Set-CrewSeatWho 'editor' 'ai'; $k = Get-CrewRunCost; Equal $k.Calls 1; Equal ($k.NotBuilt -join ',') 'Editor'; Set-CrewSeatStays 'story' $true; Equal (Get-CrewRunCost).Calls 0 }; Reset-Seats }
Check 'the seat record of a clip: who sat in every seat, and the note each left, from what the steps recorded' {
    $c = Add-StVersion (New-StClip) 'hook' 'passed' 'Great chorus'; $rec = Get-ClipStageRecord $c $stU; $s = Get-ClipCrewRecord $c $stU $rec
    Equal $s.labeller.by 'measured'; Equal $s.story.by 'the rules'; Equal $s.editor.by 'the rules'; Equal $s.designer.by 'the rules'; Equal $s.sound.by 'measured'; Equal $s.gate.by 'measured'; Equal $s.poster.by ''
    if ($s.labeller.note.did -notmatch '^1 song found, 1 named') { throw $s.labeller.note.did }; if ($s.labeller.note.unsure -notmatch 'who is speaking') { throw $s.labeller.note.unsure }
    Equal $s.story.note.did $rec.stages.story.line; Equal $s.editor.note.did $rec.stages.cut.line; if ($s.editor.note.why -notmatch 'opens on the song part') { throw $s.editor.note.why }
    if ($s.gate.note.did -notmatch '^Passed all 2 checks') { throw $s.gate.note.did }; if ($s.gate.note.unsure -notmatch 'nothing was heard') { throw $s.gate.note.unsure }
    foreach ($id in 'labeller', 'story', 'editor', 'designer', 'sound', 'gate', 'poster') { Equal $s.$id.brief 'app'; Equal $s.$id.try 1 }
    $txt = (Format-CrewRecord $s) -join "`n"; if ($txt -notmatch 'Story writer\s+\[the rules\]' -or $txt -notmatch 'Poster\s+\[nobody yet\]') { throw $txt } }
Check 'a note is never invented: a seat the rules worked leaves "keep" empty and says the rules did its job' {
    $c = Add-StVersion (New-StClip) 'hook'; $s = Get-ClipCrewRecord $c $stU (Get-ClipStageRecord $c $stU)
    foreach ($id in 'story', 'editor', 'designer') { Equal $s.$id.note.keep ''; if ($s.$id.note.unsure -notmatch 'The rules did this job\.') { throw "$id unsure: $($s.$id.note.unsure)" } }
    $c.moment | Add-Member -NotePropertyName reaction -NotePropertyValue ([pscustomobject]@{ what = 'not written' }) -Force; $s = Get-ClipCrewRecord $c $stU (Get-ClipStageRecord $c $stU)
    if ($s.story.note.unsure -notmatch 'What the reaction is, is not written') { throw "the missing reaction is not said: $($s.story.note.unsure)" } }
Check 'when the AI judged the moment the Story writer and the Editor say the AI, and that it did not listen' {
    $c = New-StClip; $c.moment.decidedBy = 'the AI, held to the plain rules'; $c.source = 'opus'; $c.moment.cuts[0].by = 'the AI'; $rec = Get-ClipStageRecord $c $stU
    $rec.stages.story.by = 'the AI'; $rec.stages.cut.by = 'the AI'; $s = Get-ClipCrewRecord $c $stU $rec; Equal $s.story.by 'the AI'; Equal $s.editor.by 'the AI'; if ($s.story.note.unsure -notmatch 'it did not listen') { throw $s.story.note.unsure }; if ($s.story.note.unsure -match 'rules did this seat') { throw 'the rules line on an AI seat' } }
Check 'the record is written with the clip (seats), through the one writer, and nothing changes how the clip was made' {
    $d = New-SeDir 'rec1'; $m = Get-SeMeta $d; if (-not $m.seats) { throw 'no seats' }; Equal $m.seats.gate.by 'measured'; Equal $m.seats.editor.note.did $m.stages.cut.line; Equal $m.stage 'post'
    $before = ($m.moment | ConvertTo-Json -Depth 9); Save-ClipStages (Join-Path $d 'clips.json') $seClip; Equal ((Get-SeMeta $d).moment | ConvertTo-Json -Depth 9) $before
    if ([IO.File]::ReadAllText((Join-Path $root 'Stages.ps1')) -notmatch 'seats = \$seats \} -OnlyIfExists') { throw 'not written through Update-ClipMeta' } }
Check 'your own seats file is kept by an update and is not in the shared project' {
    if ([IO.File]::ReadAllText((Join-Path $root 'Update-App.ps1')) -notmatch "keepDirs = [^\r\n]*'Feedback'") { throw 'an update would not keep it' }
    if ([IO.File]::ReadAllText((Join-Path $root '.gitignore')) -notmatch '(?m)^Feedback/') { throw 'it would be shared' }
    $old = $env:CLIP_SEATS_FILE; try { $env:CLIP_SEATS_FILE = ''; if ((Get-CrewSeatsFile) -ne (Join-Path $script:FeedbackDir 'seats.json')) { throw (Get-CrewSeatsFile) } } finally { $env:CLIP_SEATS_FILE = $old } }

Write-Output 'Seats, step 2: who has it now, the notes passed along, this run:'
Check 'who has a clip now is said as a seat: ready at Post, stopped by the Gate, waiting at a desk of yours' {
    $d = New-SeDir 'now1'; $r = Get-RecordingStages $d; Equal $r.Clips[0].Now.Head 'Ready to watch, at Post'; Equal $r.Clips[0].Now.Kind 'ready'; if ($r.Clips[0].Now.Sub -notmatch 'The check passed it, measured only') { throw $r.Clips[0].Now.Sub }
    Set-SeFail $d @('song-first'); $r = Get-RecordingStages $d; Equal $r.Clips[0].Now.Head 'Stopped by the check'; Equal $r.Clips[0].Now.Kind 'bad'; Equal $r.Clips[0].Now.Seat 'gate'
    Set-CrewClipWait (Join-Path $d 'clips.json') $seClip 'editor'; $r = Get-RecordingStages $d; Equal $r.Clips[0].Now.Head 'Waiting for you, at the Editor''s desk'; Equal $r.Clips[0].Now.Kind 'wait'; Equal $r.CrewWait.Seat 'editor' }
Check 'the notes passed along are read from the clips'' own seat records, a send-back note first' {
    $d = New-SeDir 'notes1'; $n = @(Get-CrewNotesPassed (Get-RecordingStages $d).Clips); if (-not $n.Count) { throw 'no notes' }; Equal $n[0].From 'Story writer'; Equal $n[0].To 'Editor'; if ($n[0].Text -notmatch 'Unsure: ') { throw $n[0].Text }
    [void](Set-CrewSeatNote (Join-Path $d 'clips.json') $seClip 'editor' 'The pause before the laugh.'); Save-ClipStages (Join-Path $d 'clips.json') $seClip
    $n = @(Get-CrewNotesPassed (Get-RecordingStages $d).Clips); Equal $n[0].Kind 'keep'; Equal $n[0].Text 'Keep: The pause before the laugh.'; Equal "$($n[0].From) to $($n[0].To)" 'Editor to Designer' }
Check 'this run is read from the run''s ledger, written as a call is made: nothing is on record for a recording made before it' {
    $d = Join-Path $seT 'led'; New-Item -ItemType Directory -Force $d | Out-Null; Equal (Get-CrewRunLedger $d).Known 'False'
    Add-CrewLedgerCall $d 'story' 'not asked' '' 0 0 'AI picks is off.' -NewRun; $l = Get-CrewRunLedger $d; Equal $l.Known 'True'; Equal $l.Calls 0; Equal $l.NotAsked 'AI picks is off.'; if ($l.Stayed -notcontains 'Labeller' -or $l.Stayed -notcontains 'Sound') { throw ($l.Stayed -join ',') }
    Add-CrewLedgerCall $d 'story' 'answered' 'your API key' 120 10 '' -NewRun; $l = Get-CrewRunLedger $d; Equal $l.Calls 1; Equal $l.Lines 120; Equal $l.Stills 10; Equal $l.On 'your API key'; Equal $l.Limit 40 }
Check 'the finder writes the ledger and asks the Story writer''s seat before it asks any AI' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1'))
    foreach ($need in 'if \(\$crewAi -and \$settings\.aiPicks -and ', 'Add-CrewLedgerCall \(Get-RecordingClipsFolder \$rec\.FullName\) ''story''', '\$crewAi = \[bool\]\(Test-CrewStoryAi\)', 'Invoke-CrewOps \$outDir \$crewClips', 'Get-CrewNextWait ''editor''', 'Test-CrewWaitAt ''story''') { if ($t -notmatch $need) { throw "the finder has no: $need" } }
    $at = $t.IndexOf('$crewAi = [bool](Test-CrewStoryAi)'); foreach ($call in 'Invoke-MomentJudge $rec.FullName', 'Invoke-ClaudePicker $rec.FullName') { if ($t.IndexOf($call) -lt $at) { throw "$call comes before the seat is asked" } } }
Check 'the Stages page shows the seats: a name and who sat there on the rail, who has it now, the notes, this run, a desk' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Stages.ps1')); foreach ($need in 'x:Name="RN_\$\(\$s\.id\)"', 'x:Name="RW_\$\(\$s\.id\)"', 'Text="Where it is now"', 'Text="Notes passed along"', 'Text="This run"', 'x:Name="NotesList"', 'x:Name="RunFacts"', 'Text="The plan"', 'Text="What it was given"', 'Text="What it wrote"', 'x:Name="DeskNote"', 'x:Name="DeskWho_you"', 'x:Name="SendRule"', 'Seat-Run\.ps1', 'Show-Desk \$id', 'Hand on to') { if ($t -notmatch $need) { throw "the page has no $need" } }
    $k = [IO.File]::ReadAllText((Join-Path $root 'Seat-Desk.ps1')); foreach ($need in 'function Show-SeatRail', 'function Show-NotesPassed', 'function Show-ThisRun', 'function Add-StoryDesk', 'function Add-EditorDesk', 'Set-CrewHeadline \$mf', 'Edit-CrewCut \$mf2', 'function Start-HandOn', 'function Get-SentBackCardXaml') { if ($k -notmatch $need) { throw "the desk has no $need" } }
    if ($k -match 'GetNewClosure') { throw 'a closure would lose the page''s own functions when the page is loaded inside the app' } }
Check 'on screen, "seat" now means a team seat: the AI page says "your AI" and "second AI", and the code kept its names' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Ai.ps1')); foreach ($m in [regex]::Matches($t, '(?:Content|Text|ToolTip)="([^"]*)"')) { if ($m.Groups[1].Value -match '(?i)\bseats?\b' -and $m.Groups[1].Value -notmatch 'under Seats, in Settings') { throw "still says seat: $($m.Groups[1].Value)" } }
    foreach ($need in 'Content="Test this AI"', 'Content="Save your AI"', 'your AI and your second AI', 'function Save-Seats', 'Get-AiSeats') { if ($t -notmatch $need) { throw "the AI page has no: $need" } } }

Write-Output 'Seats, step 6: Seats in Settings:'
Check 'Settings has the Seats page: the table, the brief with "put the app''s brief back", the seat''s own rules, the limits, the cost' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Seats.ps1')); foreach ($need in 'x:Name=`"Who_\$\{id\}_\$k`"', 'x:Name="Stay_\$id"', 'x:Name="Wait_\$id"', 'x:Name="Leaves_\$id"', 'x:Name="BriefBox"', 'Content="Put the app''s plan back"', 'x:Name="SeatRules"', 'Get-LimitRow ''LimClips''', 'Get-LimitRow ''LimBacks''', 'Get-LimitRow ''LimCalls''', 'Text="What a run costs, as set"', 'Worked out from the choices on this page, not measured', 'Set-CrewBrief \$id', 'Set-CrewLimits \$a \$b', 'function Enter-Page', '\$script:PageContent = \$page') { if ($t -notmatch $need) { throw "the Seats page has no $need" } }
    if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')) -notmatch "seats = 'Clip-Seats\.ps1'") { throw 'the window does not know the page' }
    if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1')) -notmatch 'x:Name="SeatsButton"') { throw 'Settings has no way to it' } }
Check 'nothing on the seats'' pages is under 11 px, and no page types a colour of its own' {
    foreach ($f in 'Clip-Seats.ps1', 'Seat-Desk.ps1') { $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root $f))) { $n++
        foreach ($m in [regex]::Matches($line, "FontSize=[`"'``]+(\d+(?:\.\d+)?)")) { if ([double]$m.Groups[1].Value -lt 11 -and $line -notmatch ('FontFamily=[''"`]+\$iconFont[''"`]+ FontSize=[''"`]+' + [regex]::Escape($m.Groups[1].Value))) { throw "${f} line ${n}: $($m.Value)" } }
        if ($line -match "=[`"'``]+#[0-9A-Fa-f]{6,8}[`"'``]") { throw "${f} line ${n} types a colour" } } } }
$seFf = Get-ClipFfmpeg
Check 'the Seats page draws to a picture, with a seat set to you and a brief of your own' {
    if (-not (Test-ClipIsWindows)) { Skip 'the Seats page picture (Clip-Seats.ps1, a Windows screen): it draws with System.Drawing / the Windows screens (WPF), which a Mac does not have (P14)'; return }
    Reset-Seats; Set-CrewSeatWho 'editor' 'you'; [void](Set-CrewBrief 'gate' 'You are the GATE. Check, never fix.'); [void](Add-CrewSeatRule 'gate' 'Never pass a clip that ends on "you know".')
    $png = Join-Path $seT 'seats-page.png'; $oldS = $env:CLIP_PREVIEW_SEAT; $env:CLIP_PREVIEW_SEAT = 'gate'
    try { $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Seats.ps1') -Preview $png 2>&1 | Out-String } finally { $env:CLIP_PREVIEW_SEAT = $oldS }
    if (-not (Test-Path $png) -or (Get-Item $png).Length -lt 20000) { throw "no picture: $out" }; Add-Type -AssemblyName System.Drawing; $im = [Drawing.Image]::FromFile($png); try { if ($im.Width -ne 1262) { throw "it is $($im.Width) wide, the other pages are 1262" } } finally { $im.Dispose() }; Reset-Seats }
# a stand-in AI on this PC that counts what reaches it: the proof that a seat which stays on the PC makes no request
$sePort = 18950 + (Get-Random -Maximum 40); $sePs = $null
try {
    $sePs = [powershell]::Create()
    [void]$sePs.AddScript({ param($port)
        $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://localhost:$port/"); $l.Start(); $n = 0
        while ($l.IsListening) {
            $ctx = $l.GetContext(); $path = $ctx.Request.Url.AbsolutePath; [void](New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8)).ReadToEnd()
            if ($path -eq '/stop') { $ctx.Response.Close(); $l.Stop(); break }
            if ($path -eq '/count') { $answer = [string]$n } else { $n++; $answer = (@{ choices = @(@{ message = @{ role = 'assistant'; content = '{"moments":[]}' } }) } | ConvertTo-Json -Depth 6) }
            $out = [Text.Encoding]::UTF8.GetBytes($answer); $ctx.Response.ContentType = 'application/json'; $ctx.Response.OutputStream.Write($out, 0, $out.Length); $ctx.Response.Close()
        } }).AddArgument($sePort)
    [void]$sePs.BeginInvoke(); Start-Sleep -Milliseconds 700
    function Get-SeCount { return [int](Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:$sePort/count" -TimeoutSec 5).Content }
    # the Story writer's turn of a run, as the finder takes it: the seat is asked first, then the judge the app already has
    function Invoke-SeStoryTurn { if ((Test-CrewStoryAi) -and (Get-ClipSettings).aiPicks) { try { [void](Invoke-MomentJudge (Join-Path $tmp 'no-such-recording.mp4') $script:uM $script:bM 200 (Join-Path $seT 'judge.log') 45) } catch { Add-SilentError $_ } } }
    $seOldSet = $script:SettingsFile; $seOldKey = $env:ANTHROPIC_API_KEY; $seOldDry = $env:CLIP_CLAUDE_DRYRUN
    try {
        $env:ANTHROPIC_API_KEY = ''; $env:CLIP_CLAUDE_DRYRUN = ''; $script:SettingsFile = Join-Path $seT 'ai.json'
        [IO.File]::WriteAllText($script:SettingsFile, (@{ aiPicks = $true; contentKind = 'reaction'; ai = @{ pilot = @{ kind = 'other'; base = "http://localhost:$sePort/seat"; model = 'stand-in' } } } | ConvertTo-Json -Depth 6))
        Check 'the Story writer set to the AI makes the one call the app already makes, and what it sent is counted as it is built' { if (-not $seFf) { Skip 'the Story writer''s request: it is built from stills, and ffmpeg is not on this machine'; return }
            Reset-Seats; Set-CrewSeatWho 'story' 'ai'; $a = Get-SeCount; Invoke-SeStoryTurn; Equal ((Get-SeCount) - $a) 1
            Equal $script:JudgeSent.Route 'the AI you chose on the AI page'; if ($script:JudgeSent.Lines -lt 3) { throw "lines counted: $($script:JudgeSent.Lines)" } }
        Check 'a seat set to stay on this PC makes no request: the stand-in server counts none' { Reset-Seats; Set-CrewSeatWho 'story' 'ai'; Set-CrewSeatStays 'story' $true; $a = Get-SeCount; Invoke-SeStoryTurn; Equal ((Get-SeCount) - $a) 0 }
        Check 'the Story writer set to the rules, or to you, makes no request either' { Reset-Seats; $a = Get-SeCount; Set-CrewSeatWho 'story' 'rules'; Invoke-SeStoryTurn; Set-CrewSeatWho 'story' 'you'; Invoke-SeStoryTurn; Equal ((Get-SeCount) - $a) 0 }
        Check 'the other seats set to the AI add no call: the Editor, the Designer, the Gate and the Poster have none of their own yet' { if (-not $seFf) { Skip 'the Story writer''s request: it is built from stills, and ffmpeg is not on this machine'; return }
            Reset-Seats; foreach ($id in 'editor', 'designer', 'gate', 'poster') { Set-CrewSeatWho $id 'ai' }; $a = Get-SeCount; Invoke-SeStoryTurn; Equal ((Get-SeCount) - $a) 1
            $t = [IO.File]::ReadAllText((Join-Path $root 'Seats.ps1')); if ($t -match 'Invoke-AiMessages|Invoke-AiSeat|Send-JudgeRequest|Invoke-ClaudeCli|Invoke-WebRequest|Invoke-RestMethod') { throw 'Seats.ps1 can call an AI' } }
    } finally { $script:SettingsFile = $seOldSet; $env:ANTHROPIC_API_KEY = $seOldKey; $env:CLIP_CLAUDE_DRYRUN = $seOldDry; Reset-Seats }
} finally {
    try { [void](Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:$sePort/stop" -Method Post -TimeoutSec 3) } catch { Add-SilentError $_ }
    if ($sePs) { try { $sePs.Stop(); $sePs.Dispose() } catch { Add-SilentError $_ } }
}

Write-Output 'Seats, steps 5 and 7: a seat''s desk, and your hands on a seat''s work:'
Check 'a headline you write at the Story writer''s desk is yours, the seat''s own line is kept beside it, and the clip is to be made again' {
    $d = New-SeDir 'head1'; $mf = Join-Path $d 'clips.json'; $r = Set-CrewHeadline $mf $seClip 'She called it early'; Equal $r.Ok 'True'
    $m = Get-SeMeta $d; Equal $m.title 'She called it early'; Equal $m.titleBy 'you'; Equal $m.seatOwn.headline.text 'The verdict came early'; Equal $m.seatDirty.seat 'designer'
    $h = @($m.history | Where-Object { $_.key -eq 'desk:story:headline' }); Equal $h.Count 1; Equal $h[0].who 'you'; Equal $h[0].stage 'story'; Equal $h[0].what 'Headline changed to "She called it early".'; if ($h[0].why -notmatch 'wrote: "The verdict came early"') { throw $h[0].why }
    Equal $m.stages.look.state 'to do again'; Equal $m.stages.cut.state 'done'; Equal $m.stages.post.state 'held'; Equal $m.seats.story.by 'you'
    Equal (Set-CrewHeadline $mf $seClip 'She called it early').Ok 'False'; [void](Set-CrewHeadline $mf $seClip 'Told you so'); Equal (Get-SeMeta $d).seatOwn.headline.text 'The verdict came early' }
Check 'your headline is held to the same test as anyone''s: a line of the song, or one cut off with dots, is refused and nothing changes' {
    $d = New-SeDir 'head2'; $mf = Join-Path $d 'clips.json'; Update-ClipMeta $mf $seClip @{ lyrics = ([pscustomobject]@{ lines = @([pscustomobject]@{ s = 1; e = 2; text = 'Life is worth living again' }) }) }
    $r = Set-CrewHeadline $mf $seClip 'Life is worth living again'; Equal $r.Ok 'False'; if ($r.Said -notmatch 'a line of the song') { throw $r.Said }; $r = Set-CrewHeadline $mf $seClip 'And then he just...'; Equal $r.Ok 'False'
    $r = Set-CrewHeadline $mf $seClip 'Test Song'; Equal $r.Ok 'False'; Equal (Get-SeMeta $d).title 'The verdict came early'; if ((Get-SeMeta $d).PSObject.Properties['seatDirty']) { throw 'marked as changed' } }
Check 'the order is yours to change, and is written in the history as you' {
    $d = Join-Path $seT 'rank'; New-Item -ItemType Directory -Force $d | Out-Null; $mf = Join-Path $d 'clips.json'
    [IO.File]::WriteAllText($mf, (ConvertTo-Json @((New-StClip 'R highlight 01 at 0-01-00' 'One'), (New-StClip 'R highlight 02 at 0-02-00' 'Two'), (New-StClip 'R highlight 03 at 0-03-00' 'Three')) -Depth 9)); [IO.File]::WriteAllText((Join-Path $d 'understanding.json'), ($stU | ConvertTo-Json -Depth 9))
    Equal (Move-CrewRank $d 'R highlight 03 at 0-03-00' -2) 'True'; Equal (((Get-RecordingStages $d).Clips | ForEach-Object { $_.Title }) -join ',') 'Three,One,Two'; Equal (Move-CrewRank $d 'R highlight 03 at 0-03-00' -1) 'False'
    $h = @((Read-StageMeta $mf 'R highlight 03 at 0-03-00').history | Where-Object { $_.key -eq 'desk:story:rank' }); Equal $h[0].who 'you'; Equal $h[0].what 'Moved to number 1 of 3.' }
Check 'while a run waits at the Story writer''s desk: your headline and your order go into what will be cut' {
    $d = Join-Path $seT 'wait'; New-Item -ItemType Directory -Force $d | Out-Null
    $story = [pscustomobject]@{ version = 1; highlights = @([pscustomobject]@{ StartSec = 10; Length = 30; Source = 'bot'; Title = 'First one' }, [pscustomobject]@{ StartSec = 90; Length = 30; Source = 'bot'; Title = '' }); held = @(); notes = @() }; Save-StoryWaiting $d $story
    Equal (Set-StoryWaitingTitle $d 2 'The bridge changed his mind').Ok 'True'; Equal (Set-StoryWaitingTitle $d 2 'Wait for it...').Ok 'False'; Equal (Move-StoryWaiting $d 2 -1) 'True'; Equal (Move-StoryWaiting $d 1 -1) 'False'
    $w = @(Get-StoryWaitingMoments (Read-StoryWaiting $d)); Equal $w[0].Title 'The bridge changed his mind'; Equal $w[1].Title 'First one'; $s = Read-StoryWaiting $d; Equal $s.highlights[0].TitleBy 'you'; Equal $s.highlights[0].RankWas 2
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); foreach ($need in "'desk:story:headline'", "'desk:story:rank'", 'titleBy = ''you'' \} -OnlyIfExists') { if ($t -notmatch $need) { throw "the finder does not carry $need into the history" } } }
Check 'the cut list at the Editor''s desk: a stretch put back, as you, with the Editor''s own cut kept beside it' {
    $d = New-SeDir 'cut1'; $mf = Join-Path $d 'clips.json'; $r = Edit-CrewCut $mf $seClip 'putBack' 1; Equal $r.Ok 'True'
    $m = Get-SeMeta $d; Equal @($m.moment.pieces).Count 1; Equal @($m.moment.cuts).Count 0; Equal $m.moment.pieces[0].end 301; Equal $m.moment.cutBy 'you'; Equal $m.moment.decidedBy 'measured'; Equal $m.stages.story.by 'the rules'; Equal $m.seats.story.by 'the rules'; Equal @($m.seatOwn.cut.pieces).Count 2; Equal $m.seatOwn.cut.by 'the rules'; Equal $m.seatDirty.seat 'editor'
    $h = @($m.history | Where-Object { $_.key -like 'desk:editor:cut*' }); Equal $h.Count 1; Equal $h[0].who 'you'; Equal $h[0].stage 'cut'; if ($h[0].why -notmatch 'The rules had cut it to 2 pieces') { throw $h[0].why }
    Equal $m.stages.cut.state 'to do again'; Equal $m.seats.editor.by 'you' }
Check 'a stretch taken out at the Editor''s desk comes out as yours, with what was said there' {
    $d = New-SeDir 'cut2'; $mf = Join-Path $d 'clips.json'; $r = Edit-CrewCut $mf $seClip 'takeOut' 0 290 295; Equal $r.Ok 'True'; $m = Get-SeMeta $d
    Equal @($m.moment.pieces).Count 3; $cx = @($m.moment.cuts | Where-Object { [string]$_.by -eq 'you' }); Equal $cx.Count 1; Equal $cx[0].start 290; Equal $cx[0].end 295; Equal $m.moment.length 57
    $r = Edit-CrewCut $mf $seClip 'takeOut' 0 283 286; Equal $r.Ok 'False'; if ($r.Said -notmatch 'does not lie inside one piece') { throw $r.Said } }
Check 'a change at the Editor''s desk is held to the same rules, and a refusal says which rule' {
    $d = New-SeDir 'cut3'; $mf = Join-Path $d 'clips.json'; $before = ((Get-SeMeta $d).moment | ConvertTo-Json -Depth 9)
    $r = Edit-CrewCut $mf $seClip 'takeOut' 0 239 265.5; Equal $r.Ok 'False'; if ($r.Said -notmatch 'Refused by the rules: the song part must be at least 5 seconds') { throw $r.Said }
    $r = Edit-CrewCut $mf $seClip 'takeOut' 0 285.5 301; Equal $r.Ok 'False'; if ($r.Said -notmatch 'a piece under 1 second is not shown') { throw $r.Said }
    Equal ((Get-SeMeta $d).moment | ConvertTo-Json -Depth 9) $before; if ((Get-SeMeta $d).PSObject.Properties['seatDirty']) { throw 'marked as changed' } }
Check 'a hand edit is no longer refused because the song would be the bigger part (that rule is gone: the clip is about 75 percent song, and Check judges the share)' {
    $d = New-SeDir 'cut3b'; $mf = Join-Path $d 'clips.json'; $r = Edit-CrewCut $mf $seClip 'takeOut' 0 267 284; if ([string]$r.Said -match 'bigger part') { throw "refused for the old rule: $($r.Said)" }; Equal $r.Ok 'True' }
Check 'the start and the end are moved at the Editor''s desk, inside the footage the found clip holds' {
    $d = New-SeDir 'cut4'; $mf = Join-Path $d 'clips.json'; $r = Edit-CrewCut $mf $seClip 'endEarlier' 0 0 0 2; Equal $r.Ok 'True'; Equal (Get-SeMeta $d).moment.pieces[-1].end 299
    $r = Edit-CrewCut $mf $seClip 'startEarlier' 0 0 0 1; Equal $r.Ok 'True'; Equal (Get-SeMeta $d).moment.pieces[0].start 237
    $cx = @((Get-SeMeta $d).moment.cuts | Where-Object { [string]$_.why -like 'your change at the Editor*' }); Equal $cx.Count 1; Equal $cx[0].by 'you' }
Check 'what the next seat must keep, written at a desk, rides with the clip as that seat''s note and is yours' {
    $d = New-SeDir 'keep1'; $mf = Join-Path $d 'clips.json'; Equal (Set-CrewSeatNote $mf $seClip 'story' 'The first line of the song, whole.') 'True'; Equal (Set-CrewSeatNote $mf $seClip 'story' 'The first line of the song, whole.') 'False'
    Save-ClipStages $mf $seClip; $m = Get-SeMeta $d; Equal $m.seats.story.note.keep 'The first line of the song, whole.'; Equal $m.seats.story.by 'you'; Equal $m.seats.editor.note.keep ''
    $h = @($m.history | Where-Object { $_.key -eq 'desk:story:note' }); Equal $h[0].who 'you'; if ((Get-SeMeta $d).PSObject.Properties['seatDirty']) { throw 'a note does not need the clip made again' } }
Check 'a seat that is yours stops the run there: the clip waits at that desk, and Post does not take it' {
    $d = New-SeDir 'w1'; $mf = Join-Path $d 'clips.json'; Set-CrewClipWait $mf $seClip 'gate'; Save-ClipStages $mf $seClip; $m = Get-SeMeta $d
    Equal $m.stage 'check'; Equal $m.stages.check.state 'needs you'; if ($m.stages.check.line -notmatch 'Waiting for you at the check''s desk') { throw $m.stages.check.line }; Equal $m.stages.post.state 'held'
    $g = Get-ClipPostGate $m 'hook'; Equal $g.Ok 'False'; Equal $g.Kind 'waiting'; if ($g.Why -notmatch 'check''s desk') { throw $g.Why }
    $r = Get-RecordingStages $d; Equal $r.CrewWait.Seat 'gate'; Equal @($r.Needs | Where-Object { $_.Kind -eq 'seat' }).Count 1; Equal @($r.Needs | Where-Object { $_.Kind -eq 'stopped' }).Count 0 }
Check '"Hand on" moves the clips down the line, as you: from the check''s desk to the Poster, and Post takes the clip again' {
    $d = New-SeDir 'w2'; $mf = Join-Path $d 'clips.json'; Set-CrewClipWait $mf $seClip 'gate'; Save-ClipStages $mf $seClip
    $r = Invoke-CrewHandOn $d '' $false; Equal $r.From 'gate'; Equal $r.To 'poster'; $m = Get-SeMeta $d; if ($m.PSObject.Properties['seatWait']) { throw 'still waiting' }; Equal (Get-ClipPostGate $m 'hook').Ok 'True'; Equal $m.stage 'post'
    $h = @($m.history | Where-Object { $_.key -like 'handon:gate:*' }); Equal $h.Count 1; Equal $h[0].who 'you'; Equal $h[0].what 'Handed on to the Poster.'; Equal (Invoke-CrewHandOn $d '' $false).Said 'Nothing was waiting to be handed on.' }
Check 'when the Editor''s and the Designer''s seats both wait for you, handing on from the Editor stops at the Designer' {
    Reset-Seats; Set-CrewSeatWho 'editor' 'you'; Set-CrewSeatWait 'designer' $true; Equal (Get-CrewNextWait 'editor') 'editor'; Equal (Get-CrewNextWait 'designer') 'designer'
    $d = New-SeDir 'w3'; $mf = Join-Path $d 'clips.json'; Set-CrewClipWait $mf $seClip 'editor'; Save-ClipStages $mf $seClip; Equal (Get-SeMeta $d).stage 'cut'
    $r = Invoke-CrewHandOn $d '' $false; Equal $r.To 'designer'; $m = Get-SeMeta $d; Equal $m.seatWait.seat 'designer'; Equal $m.stage 'look'; Equal @($m.history | Where-Object { $_.what -eq 'Handed on to the Designer.' -and $_.who -eq 'you' }).Count 1
    Set-CrewSeatWait 'designer' $false; Set-CrewSeatWho 'editor' 'rules'; Equal (Get-CrewNextWait 'editor') ''; Set-CrewSeatWho 'gate' 'you'; Equal (Get-CrewNextWait 'editor') 'gate'; Reset-Seats }

Write-Output 'Seats, step 4: send-back by the app:'
Check 'the fixed table: each measured check goes to the seat whose stage it belongs to, and no AI chooses' {
    $want = [ordered]@{ 'song-heard' = 'editor'; 'song-first' = 'editor'; 'sentence-end' = 'editor'; 'black-frozen' = 'editor'; 'first-frame' = 'editor'; 'reaction-shown' = 'editor'; 'safe-areas' = 'designer'; 'words-over-face' = 'designer'; 'face-edge' = 'designer'; 'captions-yours' = 'designer'; 'headline' = 'designer'; 'song-card' = 'designer'; 'loudness' = 'sound'; 'picture-sound' = '' }
    foreach ($k in $want.Keys) { Equal $script:CrewCheckSeat[$k].seat $want[$k] }; Equal $script:CrewCheckSeat.Count 14
    $ids = [regex]::Matches([IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')), "\`$names = \[ordered\]@\{[\s\S]*?'sentence-end' = ") | Select-Object -First 1; foreach ($k in $want.Keys) { if ($ids.Value -notmatch "'$k' = ") { throw "the check list has no $k" } } }
Check 'where a refused clip goes: the Editor for the song not first, the Designer for words outside the safe areas, Sound for the level' {
    $c = New-StClip; Set-SeCheck $c @('song-first', 'said:The song is first heard at second 9.'); $t = Get-CrewSendBackTarget $c; Equal $t.Kind 'back'; Equal $t.Seat 'editor'; Equal $t.Ground 'song-first'; Equal $t.Reason 'The song is first heard at second 9.'; if ($t.Fix -notmatch 'Open on the song part') { throw $t.Fix }
    Set-SeCheck $c @('safe-areas'); Equal (Get-CrewSendBackTarget $c).Seat 'designer'; Set-SeCheck $c @('loudness'); Equal (Get-CrewSendBackTarget $c).Seat 'sound'
    Set-SeCheck $c @('loudness', 'safe-areas', 'sentence-end'); Equal (Get-CrewSendBackTarget $c).Seat 'editor'; Set-SeCheck $c @(); Equal (Get-CrewSendBackTarget $c).Kind 'none' }
Check 'a headline that is a line of the song goes to the Story writer; one that is cut off goes to the Designer' {
    $c = New-StClip; Set-SeCheck $c @('headline', 'said:The headline cannot stand: it is a line of the song.'); $t = Get-CrewSendBackTarget $c; Equal $t.Seat 'story'
    Set-SeCheck $c @('headline', 'said:Only part of the headline could be read on the frame, so it may be cut off or covered.'); Equal (Get-CrewSendBackTarget $c).Seat 'designer' }
Check 'no reaction on screen goes to the Editor, and to the Story writer the second time' {
    $c = New-StClip; Set-SeCheck $c @('reaction-shown'); Equal (Get-CrewSendBackTarget $c).Seat 'editor'
    $c | Add-Member -NotePropertyName sendBacks -NotePropertyValue @([pscustomobject]@{ n = 1; by = 'measured'; seat = 'editor'; ground = 'reaction-shown' }) -Force; Equal (Get-CrewSendBackTarget $c).Seat 'story' }
Check 'a check that could not run, and picture and sound of different lengths, go to nobody' {
    $c = New-StClip; Set-SeCheck $c @('notrun:sentence-end'); $t = Get-CrewSendBackTarget $c; Equal $t.Kind 'wait'; Equal $t.Seat ''; if ($t.Why -notmatch 'could not be run, so it goes to nobody: it waits for you') { throw $t.Why }
    Set-SeCheck $c @('picture-sound'); $t = Get-CrewSendBackTarget $c; Equal $t.Kind 'again'; Equal $t.Seat '' }
Check 'a clip whose only failed check is the song card goes back to the Designer, with the fix in plain words' {
    $c = New-StClip; Set-SeCheck $c @('song-card', 'said:The card shows "OUT THO MORNING" but the song''s title is "Asleep Talking".'); $t = Get-CrewSendBackTarget $c
    Equal $t.Kind 'back'; Equal $t.Seat 'designer'; Equal $t.Ground 'song-card'; if ($t.Fix -notmatch 'established title and artist, or no card') { throw $t.Fix }; if ($t.Why -match 'belongs to no seat') { throw $t.Why } }
Check 'the rules answer for the Designer on the song card: it can be made again, at the look stage' {
    $c = New-StClip; $a = Get-CrewRulesAnswer $c 'designer' 'song-card'; Equal $a.Can 'True'; Equal $a.Stage 'look'; if (-not $a.Said -or $a.Said -notmatch 'song card') { throw "said: $($a.Said)" } }
Check 'the same song-card reason is never sent to the Designer twice: the cap holds for it' {
    Reset-Seats; $c = New-StClip; Equal (Test-CrewSendBackAllowed $c 'designer' 'song-card').Ok 'True'
    $c | Add-Member -NotePropertyName sendBacks -NotePropertyValue @([pscustomobject]@{ n = 1; by = 'measured'; seat = 'designer'; ground = 'song-card' }) -Force
    $a = Test-CrewSendBackAllowed $c 'designer' 'song-card'; Equal $a.Ok 'False'; if ($a.Why -notmatch 'never sent to the same job twice') { throw $a.Why }; Reset-Seats }
Check 'the caps: twice by the app, never the same reason to the same seat twice, and one more round after a send-back of yours' {
    Reset-Seats; $c = New-StClip; Equal (Test-CrewSendBackAllowed $c 'editor' 'song-first').Ok 'True'
    $c | Add-Member -NotePropertyName sendBacks -NotePropertyValue @([pscustomobject]@{ n = 1; by = 'measured'; seat = 'editor'; ground = 'song-first' }) -Force
    $a = Test-CrewSendBackAllowed $c 'editor' 'song-first'; Equal $a.Ok 'False'; if ($a.Why -notmatch 'never sent to the same job twice') { throw $a.Why }; Equal (Test-CrewSendBackAllowed $c 'editor' 'sentence-end').Ok 'True'; Equal (Test-CrewSendBackAllowed $c 'designer' 'song-first').Ok 'True'
    $c.sendBacks = @($c.sendBacks) + @([pscustomobject]@{ n = 2; by = 'measured'; seat = 'sound'; ground = 'loudness' }); $a = Test-CrewSendBackAllowed $c 'designer' 'safe-areas'; Equal $a.Ok 'False'; if ($a.Why -notmatch 'Stopped after 2 rounds') { throw $a.Why }
    $c.sendBacks = @($c.sendBacks) + @([pscustomobject]@{ n = 3; by = 'you'; seat = 'editor'; ground = '' }); Equal (Test-CrewSendBackAllowed $c 'designer' 'safe-areas').Ok 'True'
    $c.sendBacks = @($c.sendBacks) + @([pscustomobject]@{ n = 4; by = 'measured'; seat = 'designer'; ground = 'safe-areas' }); $a = Test-CrewSendBackAllowed $c 'editor' 'sentence-end'; Equal $a.Ok 'False'; if ($a.Why -notmatch 'once more, and it has') { throw $a.Why }
    Set-CrewLimits 5 0 40; Equal (Test-CrewSendBackAllowed (New-StClip) 'editor' 'song-first').Ok 'False'; Reset-Seats }
Check 'a clip that opens on talk is stopped, goes back to the Editor, and the rules open it on the song part: all of it in the history' {
    Reset-Seats; $d = New-SeDir 'back1' 'needs a look' @('song-first', 'said:The song is first heard at second 2. Her own words come before it.') 236; $mf = Join-Path $d 'clips.json'
    $out = @(Invoke-CrewOps $d @() '' $false); $m = Get-SeMeta $d; Equal @($m.sendBacks).Count 1; $sb = $m.sendBacks[0]
    Equal $sb.by 'measured'; Equal $sb.seat 'editor'; Equal $sb.ground 'song-first'; Equal $sb.round 1; Equal $sb.of 2; Equal ($sb.again -join ',') 'Designer,Sound,Gate'; Equal $sb.state 'done'
    Equal $m.moment.pieces[0].start 238; $cx = @($m.moment.cuts | Where-Object { [string]$_.why -like 'the Gate''s note:*' }); Equal $cx.Count 1; Equal $cx[0].by 'the rules'
    $h = @($m.history | Where-Object { $_.mark -eq 'sent back' }); Equal $h.Count 1; Equal $h[0].stage 'check'; Equal $h[0].who 'measured'; Equal $h[0].what 'Sent back to the Editor.'; Equal $h[0].to 'editor'
    foreach ($need in 'No AI chose this', 'The reason: The song is first heard at second 2', 'What would fix it: Open on the song part', 'Done again after it: Designer, Sound, Check', 'Round 1 of 2') { if ($h[0].why -notmatch $need) { throw "the line does not say: $need" } }
    $e = @($m.history | Where-Object { $_.key -eq 'sentback:cut' }); Equal $e.Count 1; Equal $e[0].who 'the rules'; Equal $e[0].try 2; if ($e[0].what -notmatch '^Answering the Gate: It now opens 2 s later') { throw $e[0].what }
    if (@($m.history | Where-Object { $_.who -eq 'you' -and ([string]$_.key -like 'ops:*' -or [string]$_.key -like 'sentback:*') }).Count) { throw 'the history says it was you' }; Equal $m.sendBack.by 'the rules'
    $n = (Get-RecordingStages $d).Clips[0].Now; if ($n.Head -notmatch 'Stopped by the check|With the Editor') { throw $n.Head } }
Check 'the second try passes: the Gate lets it through, and who has it now says it passed on its second try' {
    $d = Join-Path $seT 'back1'; Set-SeFail $d @(); $out = @(Invoke-CrewOps $d @() '' $false); Equal $out.Count 0; $m = Get-SeMeta $d; Equal @($m.sendBacks).Count 1; Equal $m.stage 'post'
    $n = (Get-RecordingStages $d).Clips[0].Now; Equal $n.Head 'Ready to watch, at Post'; if ($n.Sub -notmatch 'on its second try') { throw $n.Sub } }
Check 'a clip that cannot be fixed stops after two rounds and waits for you, with the reason, and is not sent a third time' {
    Reset-Seats; $d = New-SeDir 'back2' 'needs a look' @('song-first') 236; $mf = Join-Path $d 'clips.json'
    [void](Invoke-CrewOps $d @() '' $false); Set-SeFail $d @('sentence-end', 'said:It stops in the middle of a sentence.'); [void](Invoke-CrewOps $d @() '' $false); Equal @((Get-SeMeta $d).sendBacks).Count 2; Equal (Get-SeMeta $d).sendBacks[1].round 2
    Set-SeFail $d @('loudness', 'said:It is at -16.2.'); $out = @(Invoke-CrewOps $d @() '' $false); $m = Get-SeMeta $d; Equal @($m.sendBacks).Count 2; if (-not $m.seatStop) { throw 'not stopped' }; if ($m.seatStop.why -notmatch 'Stopped after 2 rounds') { throw $m.seatStop.why }
    $h = @($m.history | Where-Object { $_.mark -eq 'stopped' -and $_.who -eq 'the rules' }); Equal $h.Count 1; Equal $h[0].what 'Stopped after 2 rounds. Waiting for you.'; if ($h[0].why -notmatch 'The last reason: It is at -16.2' -or $h[0].why -notmatch 'Every version is kept') { throw $h[0].why }
    $n = (Get-RecordingStages $d).Clips[0].Now; Equal $n.Head 'Stopped by the app'; Equal @(Invoke-CrewOps $d @() '' $false).Count 0; Equal @((Get-SeMeta $d).history | Where-Object { $_.mark -eq 'stopped' -and $_.who -eq 'the rules' }).Count 1 }
Check 'the same reason coming up again is never sent to the same job twice: the clip waits for you at once' {
    Reset-Seats; $d = New-SeDir 'back3' 'needs a look' @('song-first') 236; [void](Invoke-CrewOps $d @() '' $false); Set-SeFail $d @('song-first'); [void](Invoke-CrewOps $d @() '' $false)
    $m = Get-SeMeta $d; Equal @($m.sendBacks).Count 1; if ($m.seatStop.why -notmatch 'never sent to the same job twice') { throw $m.seatStop.why } }
Check 'a note the rules cannot answer is said plainly, and the clip waits for you instead of going round' {
    Reset-Seats; $d = New-SeDir 'back4' 'needs a look' @('safe-areas', 'said:A caption sits in the bottom 400 px.'); [void](Invoke-CrewOps $d @() '' $false); $m = Get-SeMeta $d
    Equal $m.sendBacks[0].seat 'designer'; Equal $m.sendBacks[0].state 'waiting'; if (-not $m.seatStop -or $m.seatStop.why -notmatch 'The rules cannot answer this note') { throw 'not stopped for you' }
    Equal @($m.history | Where-Object { $_.what -eq 'Designer: the rules cannot answer this note.' -and $_.who -eq 'the rules' }).Count 1; if ($m.PSObject.Properties['sendBack']) { throw 'something was made again' } }
Check 'a check that could not run waits for you and is sent to nobody; only the top clips get the seats' {
    Reset-Seats; $d = New-SeDir 'back5' 'needs a look' @('notrun:sentence-end'); $out = @(Invoke-CrewOps $d @() '' $false); $m = Get-SeMeta $d; Equal @(Get-CrewSendBacks $m).Count 0; if ($m.seatStop.why -notmatch 'goes to nobody') { throw $m.seatStop.why }
    Set-CrewLimits 1 2 40; $d2 = Join-Path $seT 'top'; New-Item -ItemType Directory -Force $d2 | Out-Null; $a = New-StClip 'R highlight 01 at 0-01-00' 'One'; $b = New-StClip 'R highlight 02 at 0-02-00' 'Two'; foreach ($x in $a, $b) { [void](Add-StVersion $x 'hook'); Set-SeCheck $x @('loudness') }
    [IO.File]::WriteAllText((Join-Path $d2 'clips.json'), (ConvertTo-Json @($a, $b) -Depth 9)); $out = @(Invoke-CrewOps $d2 @() '' $false); if (-not @($out | Where-Object { $_ -match 'highlight 02.*only the top 1 are' }).Count) { throw ($out -join ' | ') }
    Equal @(Get-CrewSendBacks (Read-StageMeta (Join-Path $d2 'clips.json') 'R highlight 02 at 0-02-00')).Count 0; Equal @(Get-CrewSendBacks (Read-StageMeta (Join-Path $d2 'clips.json') 'R highlight 01 at 0-01-00')).Count 1; Reset-Seats }
Check 'your own send-back comes through the same door: written down as yours, and the note can become that seat''s rule and no other''s' {
    Reset-Seats; $d = New-SeDir 'yours1'; $mf = Join-Path $d 'clips.json'; $r = Send-ClipBack $mf $seClip 'editor' 'you' '' '' '' 'end earlier by 2 seconds' $true '' $false
    Equal $r.Ok 'True'; Equal $r.Rule 'True'; $m = Get-SeMeta $d; Equal $m.sendBacks[0].by 'you'; Equal $m.sendBacks[0].round 0; Equal $m.sendBacks[0].rule 'True'; Equal $m.moment.pieces[-1].end 299
    $h = @($m.history | Where-Object { $_.mark -eq 'sent back' }); Equal $h[0].who 'you'; Equal $h[0].to 'editor'; if ($h[0].why -notmatch 'Your note: "end earlier by 2 seconds" It is now a rule for the Editor, and for no other job') { throw $h[0].why }
    Equal (Get-CrewSeat 'editor').rules[0] 'end earlier by 2 seconds'; Equal (Get-CrewSeat 'designer').rules.Count 0; Equal @($m.history | Where-Object { $_.key -eq 'sentback:cut' -and $_.who -eq 'you' }).Count 1; Reset-Seats }
Check 'sent back to the Story writer by you, the note is kept and nothing is made again: the rules cannot pick a different moment' {
    Reset-Seats; $d = New-SeDir 'yours2'; $mf = Join-Path $d 'clips.json'; $r = Send-ClipBack $mf $seClip 'story' 'you' '' '' '' 'a different moment' $false '' $false
    $m = Get-SeMeta $d; Equal $m.sendBacks[0].state 'waiting'; if ($r.Said -notmatch 'cannot pick a different clip') { throw $r.Said }; if ($m.PSObject.Properties['sendBack']) { throw 'something was made again' }; if ($m.PSObject.Properties['seatStop']) { throw 'your own note stopped the clip' }
    Equal (Send-ClipBack $mf $seClip 'poster' 'you').Sent 'False'; Equal (Send-ClipBack $mf $seClip 'editor' 'somebody').Sent 'False' }
Check 'the runner the page starts has the three doors and never calls an AI' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Seat-Run.ps1')); foreach ($need in 'Send-ClipBack \$srMeta \$srClip \$srSeat ''you''', 'Invoke-CrewHandOn \$srDir', 'Invoke-CrewOps \$srDir') { if ($t -notmatch $need) { throw "the runner has no: $need" } }
    foreach ($f in 'Seat-Run.ps1', 'Seat-Desk.ps1', 'Clip-Seats.ps1') { if ([IO.File]::ReadAllText((Join-Path $root $f)) -match 'Invoke-AiMessages|Invoke-AiSeat|Send-JudgeRequest|Invoke-ClaudeCli|Get-ClaudeCliStatus|Invoke-WebRequest|Invoke-RestMethod') { throw "$f can call out" } } }
Check 'loading the send-back script where it is needed empties nothing of the caller''s (it has parameters with the same names)' {
    $ps = Join-Path $seT 'imp.ps1'
    [IO.File]::WriteAllText($ps, ". '$root\Common.ps1'; . '$root\Stages.ps1'`r`n`$Stage = 'mine'; `$Clip = 'my clip'; `$Note = 'n'`r`nfunction T { param([string]`$MetaFile, [string]`$Note) Import-CrewSendBack; `"`$MetaFile|`$Note`" }`r`n(T 'a.json' 'keep me') + '|' + `$Stage + '|' + `$Clip + '|' + `$Note + '|' + [bool](Get-Command Invoke-SendBack -ErrorAction SilentlyContinue) + '|' + [bool](Get-Command Get-MomentSentences -ErrorAction SilentlyContinue)")
    $out = (& (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File $ps 2>&1 | Out-String).Trim(); Equal $out 'a.json|keep me|mine|my clip|n|True|True'
    $t = [IO.File]::ReadAllText((Join-Path $root 'Seats.ps1')); Equal ([regex]::Matches($t, "\. \(Join-Path \`$PSScriptRoot 'Send-Back\.ps1'\)")).Count 1 }
Check 'the runner sends a clip back through the door for real: a made-up clip, its name and the note with spaces in them, nothing made again' {
    Reset-Seats; $d = New-SeDir 'run1'; $mf = Join-Path $d 'clips.json'; $res = Join-Path $seT 'run1.json'
    $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Seat-Run.ps1') -SendBack -MetaFile $mf -Clip $seClip -Seat editor -Note 'end earlier by 2 seconds' -MakeRule -NoRemake -ResultFile $res 2>&1 | Out-String
    $r = Get-Content $res -Raw | ConvertFrom-Json; Equal $r.Ok 'True'; Equal $r.Rule 'True'; $m = Get-SeMeta $d; Equal $m.sendBacks[0].note 'end earlier by 2 seconds'; Equal $m.sendBacks[0].seat 'editor'; Equal $m.moment.pieces[-1].end 299; Equal (Get-CrewSeat 'editor').rules[0] 'end earlier by 2 seconds'
    Set-CrewClipWait $mf $seClip 'gate'; $res2 = Join-Path $seT 'run2.json'; $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Seat-Run.ps1') -HandOn -Dir $d -NoRemake -ResultFile $res2 2>&1 | Out-String
    $r = Get-Content $res2 -Raw | ConvertFrom-Json; Equal $r.From 'gate'; Equal $r.To 'poster'; if ((Get-SeMeta $d).PSObject.Properties['seatWait']) { throw 'still waiting' }; Reset-Seats }
if ($seFf) {
    Check 'the Stages page still draws with the seats on it, and a clip''s page draws the card of a send-back' {
        Reset-Seats; $d0 = Join-Path $seT 'back1'; $rr = Join-Path $seT 'recs'; $hl = Join-Path (Join-Path $rr 'Highlights') '2031-01-02 03-04-05'; New-Item -ItemType Directory -Force $hl | Out-Null; Copy-Item (Join-Path $d0 '*.json') $hl
        $old = $env:CLIPSTUDIO_RECORDINGS; $oc = $env:CLIP_PREVIEW_CLIP; $os = $env:CLIP_PREVIEW_STAGE
        try { $env:CLIPSTUDIO_RECORDINGS = $rr; foreach ($pair in @(@('', 'cut', 'desk.png'), @('1', '', 'clip.png'))) { $env:CLIP_PREVIEW_CLIP = $pair[0]; $env:CLIP_PREVIEW_STAGE = $pair[1]; $png = Join-Path $seT $pair[2]
            $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Stages.ps1') -Preview $png 2>&1 | Out-String; if (-not (Test-Path $png) -or (Get-Item $png).Length -lt 20000) { throw "no picture $($pair[2]): $out" } } }
        finally { $env:CLIPSTUDIO_RECORDINGS = $old; $env:CLIP_PREVIEW_CLIP = $oc; $env:CLIP_PREVIEW_STAGE = $os } }
} else { Skip 'the Stages page with the seats on it was not drawn: ffmpeg is not on this PC' }
Reset-Seats

# ---------- flow pass 2: plain words on the Stages tab, the desks and Who does what, and one line per clip ----------
Check 'the jobs go by plain names: the check is "Check" and the app is "The app", and a sentence says "the check", "the app"' {
    Equal (Get-CrewSeatName 'gate') 'Check'; Equal (Get-CrewSeatName 'ops') 'The app'; Equal (Get-CrewThe 'gate') 'the check'; Equal (Get-CrewThe 'ops') 'the app'; Equal (Get-CrewThe 'editor') 'the Editor'; Equal (Get-CrewThe 'story') 'the Story writer'
    Equal (Get-CrewStageOfSeat 'gate') 'check'; Equal (Get-CrewSeatOfStage 'check') 'gate' }      # the ids that are stored did not change
Check 'what each job says about itself (its name, its job, what it hands on, what it holds) uses none of the old words' {
    $bad = '(?i)\b(seats?|gates?|briefs?|ops|routing|moments?|highlights?)\b'
    foreach ($id in $script:CrewOrder) { $i = $script:CrewInfo[$id]; foreach ($v in @($i.name, $i.job, $i.hands, $i.leaves, $i.lock) + @($i.holds)) { if ([string]$v -match $bad) { throw "$id says '$v'" } } } }
Check 'the Stages tab, the desks and Who does what show no seat, gate, brief, ops, moment or highlight in any text, tip or name they put on screen' {
    $bad = '(?i)\b(seats?|gates?|briefs?|ops|routing|moments?|highlights?)\b'
    foreach ($f in 'Clip-Stages.ps1', 'Seat-Desk.ps1', 'Clip-Seats.ps1') { $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root $f))) { $n++
        foreach ($m in [regex]::Matches($line, '(?<![:\w])(?:Text|Content|ToolTip|Header)=[''"`]+([^''"`]*)|AutomationProperties\.Name=[''"`]+([^''"`]*)')) { $v = $m.Groups[1].Value + $m.Groups[2].Value; if ($v -match $bad) { throw "$f line $n shows: $v" } } } } }
Check 'a clip''s checks come to "N of M checks passed" over every finished version it has, and an unchecked clip adds nothing' {
    $ck = { param($r) [pscustomobject]@{ result = $r } }
    $clip = [pscustomobject]@{ Made = @('hook', 'fill', 'mix'); Meta = [pscustomobject]@{ check_hook = [pscustomobject]@{ checks = @((& $ck 'pass'), (& $ck 'pass'), (& $ck 'fail')) }; check_fill = [pscustomobject]@{ checks = @((& $ck 'pass'), (& $ck 'not checked')) } } }
    $s = Get-ClipChecksSummary $clip; Equal $s.Pass 3; Equal $s.Total 5; Equal $s.Fail 1
    $none = Get-ClipChecksSummary ([pscustomobject]@{ Made = @('hook'); Meta = [pscustomobject]@{ title = 'x' } }); Equal $none.Total 0; Equal $none.Pass 0 }
Check 'the Stages page keeps each clip to one line that opens, one open at a time, and the list never draws shorter when one is opened' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Stages.ps1')); foreach ($need in 'function Set-RowOpen', 'function Set-CheckOpen', 'function Set-BlockOpen', 'function Get-ClipChecksLine', 'checks passed', 'Press to open or close') { if ($t -notmatch $need) { throw "Clip-Stages.ps1 has no: $need" } }
    if (-not $seFf) { return }
    Reset-Seats; $rr = Join-Path $seT 'recs'; $hl = Join-Path (Join-Path $rr 'Highlights') '2031-01-02 03-04-05'; if (-not (Test-Path $hl)) { throw 'the made-up recording is not there' }
    $old = @{ r = $env:CLIPSTUDIO_RECORDINGS; s = $env:CLIP_PREVIEW_STAGE; a = $env:CLIP_PREVIEW_ROWOPEN; b = $env:CLIP_PREVIEW_CHECKOPEN; c = $env:CLIP_PREVIEW_BLOCKOPEN }
    $h = @{}
    try { $env:CLIPSTUDIO_RECORDINGS = $rr
        foreach ($st in 'check', 'look') { foreach ($open in '', '1') { $env:CLIP_PREVIEW_STAGE = $st; $env:CLIP_PREVIEW_ROWOPEN = $open; $env:CLIP_PREVIEW_CHECKOPEN = $open; $env:CLIP_PREVIEW_BLOCKOPEN = $open
            $png = Join-Path $seT "one-$st-$open.png"; $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Stages.ps1') -Preview $png 2>&1 | Out-String
            if ($out.Trim() -or -not (Test-Path $png) -or (Get-Item $png).Length -lt 20000) { throw "no picture $st/$open`: $out" }
            Add-Type -AssemblyName PresentationCore; $fs = [IO.File]::OpenRead($png); try { $h["$st/$open"] = [Windows.Media.Imaging.BitmapDecoder]::Create($fs, 'None', 'OnLoad').Frames[0].PixelHeight } finally { $fs.Close() } } }
        foreach ($st in 'check', 'look') { if ($h["$st/1"] -lt $h["$st/"]) { throw "$st drew shorter with a line open ($($h["$st/1"]) against $($h["$st/"]))" } } }
    finally { $env:CLIPSTUDIO_RECORDINGS = $old.r; $env:CLIP_PREVIEW_STAGE = $old.s; $env:CLIP_PREVIEW_ROWOPEN = $old.a; $env:CLIP_PREVIEW_CHECKOPEN = $old.b; $env:CLIP_PREVIEW_BLOCKOPEN = $old.c } }

# ---------- calm pass (W-0558): Stages, its desks ----------
Check 'calm: the Stages page and its desks use red only for "needs you": no green and no amber is left in them' {
    foreach ($f in 'Clip-Stages.ps1', 'Seat-Desk.ps1') { $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root $f))) { $n++; if ($line -match '\$c\.(Good|Warn)\b') { throw "$f line $n uses green or amber" } } } }
Check 'calm: a clip a check stopped is said in one short line from the failed check, and the whole reason is kept for the click' {
    . (Join-Path $root 'Stages.ps1')
    $mk = { param($id, $r, $said) [pscustomobject]@{ id = $id; name = "Name of $id"; result = $r; said = $said; value = 'v' } }
    $clip = [pscustomobject]@{ Made = @('hook'); Meta = [pscustomobject]@{ check_hook = [pscustomobject]@{ result = 'needs a look'; checks = @((& $mk 'sentence-end' 'fail' 'The clip stops mid-sentence.'), (& $mk 'loudness' 'pass' 'ok'), (& $mk 'song-heard' 'fail' 'The song is the bigger part of this clip.')) } } }
    Equal (Get-ClipStoppedShort $clip) 'Ends mid-sentence and 1 more'
    $one = [pscustomobject]@{ Made = @('hook'); Meta = [pscustomobject]@{ check_hook = [pscustomobject]@{ result = 'needs a look'; checks = @((& $mk 'song-heard' 'fail' 'The song is the bigger part of this clip.')) } } }
    Equal (Get-ClipStoppedShort $one) 'Song is the bigger part'
    Equal @(Get-ClipStoppedChecks $clip).Count 2; Equal (@(Get-ClipStoppedChecks $clip)[0].Said) 'The clip stops mid-sentence.' }
Check 'calm: the lower half is folded behind one "Show how it works" and holds what it held before, with the work and the clip picks left outside' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Stages.ps1'))
    foreach ($need in 'x:Name="HowToggle"', 'x:Name="HowBody"', 'Show how it works') { if ($t -notmatch $need) { throw "no $need" } }
    $a = $t.IndexOf('x:Name="HowBody"'); $b = $t.IndexOf('<!-- one clip: how it was made -->'); $in = $t.Substring($a, $b - $a)
    foreach ($need in 'x:Name="BriefText"', 'x:Name="BriefChange"', 'x:Name="RuleNew"', 'x:Name="RuleAdd"', 'x:Name="KeepBox"', 'x:Name="KeepSave"', 'x:Name="NotesList"', 'x:Name="RunFacts"', 'x:Name="DeskGiven"', 'x:Name="DeskNote"') { if ($in -notmatch $need) { throw "the fold does not hold $need" } }
    foreach ($out in 'x:Name="StageBody"', 'x:Name="DeskPick"', 'x:Name="DeskWho_ai"') { if ($in -match $out) { throw "$out is inside the fold" } } }
