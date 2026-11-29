# The seats: who works each stage of a clip.
#
# Every stage has ONE seat, and a clip is handed down the line of them. Ops is the routing and has no stage.
#   Understand  Labeller         Story  Story writer      Cut    Editor      Look  Designer
#   Sound       Sound            Check  Gate              Post   Poster      (none) Ops
# A seat is worked by the AI, by the plain rules, or by you. Labeller, Sound and Ops are never given to an AI.
#
# Two files are called seats.json, and they hold different things:
#   Feedback\seats.json                yours, never in the shared project, kept by an update: who sits in each seat,
#                                      "stays on this PC", "wait for me here", your version of a brief (the app's version
#                                      stays in this file), each seat's own rules, and the limits of a run
#   <the recording's clips>\seats.json the run's ledger: every call a seat made to an AI and what it sent, as counted
#                                      when it was made (never what the app meant to send)
# Each clip's entry in clips.json gains, written only through Update-ClipMeta:
#   seats        for each seat: by (measured, the rules, the AI, you), try, at, the note it leaves the next seat
#                (did, why, keep, unsure), brief (which version was in use) and refused. Worked out from what the steps
#                already write, the way Get-ClipStageRecord works out the stages. A note is never invented text.
#   sendBacks    one entry per send-back through Send-ClipBack: who sent it, to which seat, the ground, the reason, the
#                fix, the round
#   seatWait     the seat this clip is waiting for you at, when that seat is yours or set to "wait for me here"
#   seatDirty    you changed this seat's work at its desk and the clip has not been made again yet
#   seatOwn      the seat's own work, kept beside what you changed
#
# What is NOT built here, and says so on screen: the Editor, the Designer, the Gate and the Poster have no AI call of
# their own yet. Set to "The AI" they are worked by the rules and say "not built yet". The Story writer set to "The AI"
# is the judge call the app already makes when "AI picks" is on (Invoke-MomentJudge), with the brief that call already
# sends: a seat's own brief and rules are kept and shown, and are sent only once the seat makes a call of its own.
#
# Stages.ps1 loads this file. No window, no ffmpeg, and nothing here calls an AI. ASCII-only source.

$script:CrewOrder = @('labeller', 'story', 'editor', 'designer', 'sound', 'gate', 'poster', 'ops')
$script:CrewStageSeat = @{ understand = 'labeller'; story = 'story'; cut = 'editor'; look = 'designer'; sound = 'sound'; check = 'gate'; post = 'poster' }
$script:CrewSeatStage = @{ labeller = 'understand'; story = 'story'; editor = 'cut'; designer = 'look'; sound = 'sound'; gate = 'check'; poster = 'post'; ops = '' }
$script:CrewWhoWord = @{ ai = 'The AI'; rules = 'The rules'; you = 'You' }
$script:CrewWaitable = @('story', 'editor', 'designer', 'gate')      # the seats a run can stop at today
$script:CrewLimitDefault = @{ clips = 5; sendBacks = 2; calls = 40 }
$script:CrewRulesLine = 'the rules did this job'      # AUDIT 14 (11-28): was "the rules did this seat's job: nobody judged it"
$script:CrewRulesLineOld = 'the rules did this seat''s job: nobody judged it'      # what notes written before 11-28 carry

# ---------- the briefs: the app's version of each seat's text (seat-briefs.md of the design) ----------
$script:CrewBrief = @{}
$script:CrewBrief.labeller = @'
The Labeller watches and listens to the whole recording before anything is picked.

- It writes down when each song plays, which song, what was said and when, and how many people are on camera.
- Every fact says how it is known: measured, read off the screen, or guessed with the reason.
- What it could not find is left empty, and it says whether that is "looked and found nothing" or "could not look".
- A song is never named by guess. A name comes from the player on screen, or from the song's sound when you have switched that on.
- Words heard while a song plays are the song's until shown otherwise. They are never passed on as yours.
- It does not pick moments, and it does not judge whether anything is good.

Done means: the recording has one file of facts, and every later seat reads that file, never the recording afresh.
'@
$script:CrewBrief.story = @'
You are the STORY WRITER for a creator who makes reaction videos: they play a song and react to it on camera.
The whole recording was labelled before you: when each song plays, every line heard, and the moments the app's plain rules found. You get all of it, with still pictures.

Your one job: pick the moments worth a clip, rank them, and write each one's headline. You do not cut, design or check. The Editor after you decides the exact cuts.

The owner's standard, in his own words, about a clip he refused: "thats not a good clip cause it doesnt even show what were reacting to thats not an intelligently made clip and poor judgement".

Write every moment as four things:
1. SONG: the part of the song that causes the reaction, by its seconds. The viewer must hear it.
2. DURING: what they do on camera while it plays (a face, a laugh, a look at each other), from the pictures. If nothing shows, say so.
3. AFTER: what they say once it has landed: the verdict, the exact line about the song.
4. FIRST 3 SECONDS: what a stranger sees and hears when the clip opens. It opens on the song part. No greeting, no set-up.

How to pick:
- Read the whole recording before choosing. The best moment is often not in the first minutes, and a soft line can beat a loud one.
- One song per clip. Talk with no song under it is not a clip: hold it back, and say which song's clip it should close.
- A stranger must get it. A moment that leans on talk the viewer never saw is held back.
- Prefer their exact words (the song's name, the bar they quote, the precise verdict) to general ones ("that was crazy").
- A joke is whole or it is out: a kept punchline has its set-up in the same moment.
- Rank by how well a stranger follows it and wants the end, not by loudness.

The headline: three to six words, one specific claim about THIS moment that a viewer could argue with. A whole thought. Never a line of the song, never the song's title alone, never the first words somebody said, no question, no hashtag, no emoji, no "wait for it". Name the song only if its name was given to you. If you cannot write a claim, leave it empty.

Never invent a word they did not say. Lines marked (song playing) may be the song's own words: never treat one as theirs.
You have not listened to anything. Score what the words and the pictures show, and say so.

For each moment also write: why it stands alone (one line), a score from 1 to 10, and a note to the Editor: the one thing the cut must keep, and anything you were unsure of.
Return every candidate, kept or held back with the reason.
'@
$script:CrewBrief.editor = @'
You are the EDITOR for one short vertical clip of a reaction video. The Story writer picked this moment and left you a note. You get the moment, every word said in and around it with its time, where each sung line begins, and the cut the app's plain rules made.

Your one job: decide exactly what is in the clip. Where the song part starts and stops, which stretches of talk come out, and where the clip ends. You do not pick a different moment, write the headline or design anything.

- Frame one is already the moment. The clip opens on the song: its hook line when it can be placed, else where a sung line begins. Never on talk, and no lead-in.
- The clip is about 75 percent song and 25 percent his best words (the song part is about three times what is said after it). No length is set and none is capped: the moment decides how long it runs.
- By ten seconds in, something must still be promised and not yet paid.
- Take out dead talk: filler, a false start, a line that adds nothing, a line that only makes sense with talk the viewer never saw. For every kept line ask what it makes the viewer want next. A line that sells nothing is a cut.
- Words only ever come out. Nothing is moved or put in another order. What is left must still read as something a person would say.
- Keep a joke whole: the set-up stays with its punchline.
- Never trim the pause right before a line that got a laugh, and never cut a silence that has a laugh or a gasp in it.
- Pace it short, longer, longest, then short: quick first beats, room for the reaction, and no long tail after the line that lands.
- End on the line that lands, where a sentence ends. Never mid-sentence, never on a timer, never on an ask to the viewer.
- There is no length to aim for. Never pad and never squeeze.

If a note came back with this clip (from the Gate or the owner), answer that note first, and say in one line what you changed for it.

Give a reason for every stretch you take out, and for each kept piece one line on what it sells.
Leave a note for the Designer: the second the reaction lands, and any word you think was misheard.
All times are seconds into the recording, as on the page. You have not listened: you are working from word times.
'@
$script:CrewBrief.designer = @'
You are the DESIGNER for one short vertical clip of a reaction video. The clip is cut. The app has already put on the headline, the captions, the music player bar and the cover in the owner's brand. You get what was put on, the caption lines, and three frames of the finished clip.

Your one job: make what is written on the clip read well on a phone. You do not change the cut, the moment or the brand.

You may decide only these:
- headline_lines: where the headline breaks into lines, and which one or two words carry the weight. The words themselves are the Story writer's: do not rewrite them.
- caption_fixes: a caption word that was plainly misheard, with the right word. Only where the song's name, the artist's name or the frames show what was really said. Never add a word that was not said.
- cover_frame: which of the three frames is the cover. The profile page shows frame one cropped to its middle, so pick one with the faces and the headline inside the middle.
- flags: anything you see that is wrong and is not yours to fix, each with the seat it belongs to.

What a good look is:
- The words are on screen from frame one.
- Never caption what the picture already says. No stock lines.
- Captions are their words. A lyric is never a caption, and a lyric line shows only while the song plays.
- A card names the specific thing (the song, the number), never a general label.
- No ask to the viewer (comment, send, tag, share, follow) anywhere on the picture.
- No other app's mark on the picture.

Where the words sit, how big they are and whether they cover a face are measured by the app on the finished frames. Do not judge them and do not report them as fine.
Leave a note for the Gate: what you changed and why, in one or two lines.
'@
$script:CrewBrief.sound = @'
The Sound seat brings the clip to the level other clips play at, and says what it measured.

- Level: -14 LUFS, give or take 1, with the loudest instant at or under -1.0. Measured before and after, on the finished file.
- Song against talk: the song part and the talk after it are measured apart. When the song sits more than 2 louder than the talk, that is said on the desk, and the song part can be brought down to meet the talk. (A first value. Nobody has heard it.)
- Music never stops dead: where the cut leaves the song, the song gets a short fade, not a hard stop. A fall of 30 or more in under 40 thousandths of a second with nothing over it is marked.
- A sound on the headline as it lands, when your brand has one, and never louder than the voice.
- An AI cannot hear, so this seat is never given to an AI. Nothing here is a matter of opinion: it is measured, or it is left for your ear and says so.

Done means: the level is on record before and after, and anything that needs an ear is listed for you.
'@
$script:CrewBrief.gate = @'
You are the GATE for one short vertical clip of a reaction video. You check. You never fix.

The app has already measured this clip: loudness, the song really heard, the song inside the first three seconds, faces, where the words sit, the sentence end. Those results are given to you. They are facts. You cannot overturn one, and you do not repeat one as your own finding.

Your job is the part a measurement cannot do. You get the moment as written, the cut list with its reasons, every word on the clip, and six frames. Judge it as a stranger who has never seen this channel.

The owner's standard, in his own words: "thats not a good clip cause it doesnt even show what were reacting to thats not an intelligently made clip and poor judgement".

Send the clip back when:
- shows_it: the stranger cannot tell what is being reacted to. (Story writer)
- opening: the first three seconds are set-up, a greeting or dead air, or are not the strongest thing in the clip. (Editor)
- promise: by ten seconds nothing is still promised. (Editor)
- dead_stretch: two or more lines in a row make the viewer want nothing next. (Editor)
- ending: it does not end on the line that lands, or there is a long tail after it. (Editor)
- cold_viewer: a kept line only makes sense with talk the viewer never saw. (Editor; Story writer when the whole moment leans on it)
- headline: the headline is not a specific claim, or the clip never pays it. (Story writer)
- words_on_screen: a caption is not their words, or the picture says the same thing twice. (Designer)
- ask: anything asks the viewer to comment, send, tag, share or follow. (Designer for a card, Editor for a spoken line)

For each finding give: the ground from the list above, the seat it goes back to, the second it happens, the reason in one plain sentence, and what would fix it.
One clear finding is better than five weak ones. A weaker line where a specific one existed is a note, not a reason to send back.
If you are not sure, do not refuse: mark it "for the owner's ear" and say what to listen for.
If this is a second or third try, first say whether the earlier note was answered.

You have not listened to this clip or watched it play. Say so in your verdict. Never write "passed" without it.
'@
$script:CrewBrief.poster = @'
You are the POSTER for one finished clip of a reaction video. The clip has passed the Gate. You get its headline, the moment as written, the song when its name is known, and what is said in it.

Your one job: write the caption and the hashtags. You never post. The owner posts.

- The first line is all most people see. Make it specific to this clip: the song, the moment, the count ("three songs, the last one got him"). Never general praise.
- It must match what happens. Never promise what the clip does not show.
- Then one or two plain sentences in the words people type into search.
- Never ask the viewer to do anything: no comment, send, tag, share or follow. No question whose only purpose is to pull comments.
- No "wait for it" and no stock line.
- Name the song and the artist only when the name was given to you.
- Three to six hashtags, with the ones the owner always wants. No spaces inside one.
- Do not make up names, places or events.

If you are missing something that would keep the post accurate, ask at most three short questions, and still write your best draft now.
Leave a note: what the caption promises, so the owner can hold the clip to it.
'@
$script:CrewBrief.ops = @'
Ops is not an AI. It is the app's own routing, and you.

- It says which seat has each clip now.
- When the Gate refuses a clip, it sends the clip to the seat whose stage failed, with the reason, and makes the later seats do their part again.
- It counts the rounds. A clip is sent back by the app at most twice. After that it waits for you, with every version kept.
- The same reason is never sent to the same seat twice. If it comes up again, the clip waits for you.
- It counts the calls of a run and stops asking the AI when the run's limit is reached. The rules finish the job and the page says so.
- It never posts, deletes or passes a refused clip. Passing a refused clip is yours alone, and it is written down.
'@

# The seats themselves. may: who may sit there ("ai", "rules", "you"); an empty list is a seat that is always worked by
# code, and "lock" is what its row says instead of a choice. aiBuilt: an AI really works this seat today.
$script:CrewInfo = @{
    labeller = @{ name = 'Labeller'; job = 'Watches and listens to the whole recording and writes down the facts.'; may = @(); lock = 'Always measured'; aiBuilt = $false; briefMax = 1300
        hands = 'The file of facts every later job reads.'
        leaves = 'Naming a song by its sound is a separate switch, and it is off.'
        holds = @('A song is never named by guess.', 'Words heard while a song plays are the song''s until shown otherwise.', 'What could not be found is left empty.') }
    story = @{ name = 'Story writer'; job = 'Picks and ranks the clips, and writes each headline.'; may = @('ai', 'rules', 'you'); lock = ''; aiBuilt = $true; briefMax = 3400
        hands = 'The ranked clips, each with what the cut must keep.'
        leaves = 'Every line heard in the recording, once. 5 still pictures per clip found.'
        holds = @('No song part, no clip.', 'The song part lies where the Labeller says the song plays.', 'A headline is 3 to 6 words and never a line of the song.', 'A word they did not say is never written.') }
    editor = @{ name = 'Editor'; job = 'Decides exactly what is in the clip: the song part, what comes out, where it ends.'; may = @('ai', 'rules', 'you'); lock = ''; aiBuilt = $false; briefMax = 2900
        hands = 'The cut, and the second the reaction lands.'
        leaves = 'The words of one clip, with their times. No pictures.'
        holds = @('The song part is at least 5 seconds, and the clip is about 75 percent song and 25 percent his words.', 'The clip ends where a sentence ends.', 'Words only come out. Nothing is moved.', 'Every cut is moved to a pause in the sound.') }
    designer = @{ name = 'Designer'; job = 'Makes what is written on the clip read well on a phone.'; may = @('ai', 'rules', 'you'); lock = ''; aiBuilt = $false; briefMax = 2500
        hands = 'The dressed clip, and what was put on the picture.'
        leaves = 'The caption lines and 3 frames of the finished clip.'
        holds = @('The headline''s words are the Story writer''s: only the breaks may change.', 'A caption line that was not said is never added.', 'Where the words sit is measured on the finished frames.') }
    sound = @{ name = 'Sound'; job = 'Brings the clip to level and says what it measured.'; may = @(); lock = 'Always measured'; aiBuilt = $false; briefMax = 1700
        hands = 'The levelled clip, and the level before and after.'
        leaves = 'An AI cannot hear, so it has no say here.'
        holds = @('A level that could not be reached or measured is said, never hidden.', 'An opinion never stands in for a measurement.') }
    gate = @{ name = 'Check'; job = 'Checks the finished clip and can refuse it.'; may = @('ai', 'rules', 'you'); lock = ''; aiBuilt = $false; briefMax = 3000
        hands = 'A passed clip to the Poster, or a refused clip to the job whose stage failed.'
        leaves = 'The words on the clip and 6 frames of it.'
        holds = @('A clip with a failed or unrun measured check is never passed.', 'The check never fixes anything.', 'Never "passed" without "measured only".') }
    poster = @{ name = 'Poster'; job = 'Writes the caption. Never posts.'; may = @('ai', 'you'); lock = ''; aiBuilt = $false; briefMax = 1700
        hands = 'A caption for you. Nothing after this job happens without your yes.'
        leaves = 'The clip''s notes, what is said in it and a few stills.'
        holds = @('Nothing is queued or posted without your yes.', 'A clip that has not passed the check is not offered to this job.') }
    ops = @{ name = 'The app'; job = 'Says who has each clip, sends refused work back, counts the rounds.'; may = @(); lock = 'The app, and you'; aiBuilt = $false; briefMax = 1300
        hands = ''
        leaves = 'It says who has each clip and counts the rounds.'
        holds = @('A clip is sent back by the app at most as often as the limit says.', 'The same reason is never sent to the same job twice.', 'A refused clip is never passed by the app.') }
}

function Get-CrewList($v) { return @($v | ForEach-Object { $_ } | Where-Object { $null -ne $_ }) }
function Get-CrewSeatName([string]$id) { if ($script:CrewInfo.ContainsKey($id)) { return [string]$script:CrewInfo[$id].name }; return $id }
# "the Editor", "the Story writer": a seat's name inside a sentence.
function Get-CrewThe([string]$id) { if ($id -eq 'ops') { return 'the app' }; if ($id -eq 'gate') { return 'the check' }; return ('the ' + (Get-CrewSeatName $id)) }
function Get-CrewSeatOfStage([string]$stage) { if ($script:CrewStageSeat.ContainsKey($stage)) { return [string]$script:CrewStageSeat[$stage] }; return '' }
function Get-CrewStageOfSeat([string]$id) { if ($script:CrewSeatStage.ContainsKey($id)) { return [string]$script:CrewSeatStage[$id] }; return '' }
# The seat after this one down the line ('' after the Poster, and for Ops).
function Get-CrewNextSeat([string]$id) { $i = [array]::IndexOf($script:CrewOrder, $id); if ($i -lt 0 -or $i -ge 6) { return '' }; return [string]$script:CrewOrder[$i + 1] }
function Get-CrewWordCount([string]$t) { return @(([string]$t) -split '\s+' | Where-Object { $_ }).Count }
function Get-CrewTryWord([int]$n) { switch ($n) { 1 { return 'first try' } 2 { return 'second try' } 3 { return 'third try' } default { return "try $n" } } }
function Get-CrewNth([int]$n) { switch ($n) { 1 { return 'first' } 2 { return 'second' } 3 { return 'third' } 4 { return 'fourth' } 5 { return 'fifth' } default { return "number $n" } } }

# ---------- your own file: Feedback\seats.json ----------
# (CLIP_SEATS_FILE: the tests point this at a file in the temp folder, so a test never reads or changes yours)
function Get-CrewSeatsFile { if ($script:CrewSeatsFile) { return [string]$script:CrewSeatsFile }; if ($env:CLIP_SEATS_FILE) { return [string]$env:CLIP_SEATS_FILE }; return (Join-Path $script:FeedbackDir 'seats.json') }
function Read-CrewFile {
    $f = Get-CrewSeatsFile; $o = $null
    if ([IO.File]::Exists($f)) { try { $o = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { Add-SilentError $_; $o = $null } }
    if (-not $o) { $o = [pscustomobject]@{ version = 1 } }
    if (-not $o.PSObject.Properties['seats'] -or -not $o.seats) { $o | Add-Member -NotePropertyName seats -NotePropertyValue ([pscustomobject]@{}) -Force }
    if (-not $o.PSObject.Properties['limits'] -or -not $o.limits) { $o | Add-Member -NotePropertyName limits -NotePropertyValue ([pscustomobject]@{}) -Force }
    return $o
}
function Save-CrewFile($o) {
    $f = Get-CrewSeatsFile; $d = Split-Path $f -Parent
    if ($d -and -not [IO.Directory]::Exists($d)) { New-Item -ItemType Directory -Force $d | Out-Null }
    Save-TextSafe $f (ConvertTo-Json $o -Depth 8)
}
# Whether "AI picks" is on in Settings: the one place the app asks an AI to judge moments today.
function Test-CrewAiPicks { $on = $false; try { $on = [bool](Get-ClipSettings).aiPicks } catch { Add-SilentError $_ }; return $on }
function Get-CrewDefaultWho([string]$id) {
    switch ($id) { 'story' { if (Test-CrewAiPicks) { return 'ai' }; return 'rules' } 'poster' { return 'you' } default { if (@($script:CrewInfo[$id].may).Count) { return 'rules' }; return '' } }
}
# One seat as it is set now: the table of the design, with what you chose laid over the app's own.
function Get-CrewSeat([string]$id, $file = $null) {
    if (-not $script:CrewInfo.ContainsKey($id)) { return $null }
    if (-not $file) { $file = Read-CrewFile }
    $i = $script:CrewInfo[$id]; $mine = $null; if ($file.seats.PSObject.Properties[$id]) { $mine = $file.seats.$id }
    $may = @($i.may); $who = Get-CrewDefaultWho $id; $set = $false
    if ($mine -and [string]$mine.who -and $may -contains [string]$mine.who) { $who = [string]$mine.who; $set = $true }
    $stays = [bool]($mine -and $mine.PSObject.Properties['stays'] -and $mine.stays); if (-not $may.Count) { $stays = $true }
    $canWait = ($script:CrewWaitable -contains $id)
    $wait = [bool]($canWait -and $mine -and $mine.PSObject.Properties['wait'] -and $mine.wait); if ($id -eq 'poster') { $wait = $true }
    $app = ([string]$script:CrewBrief[$id]).Trim(); $text = $app; $is = 'app'; $changed = ''
    if ($mine -and $mine.PSObject.Properties['brief'] -and $mine.brief -and ([string]$mine.brief.text).Trim()) { $text = ([string]$mine.brief.text).Trim(); $is = 'yours'; $changed = [string]$mine.brief.changed }
    $rules = @(); if ($mine -and $mine.PSObject.Properties['rules']) { $rules = @(Get-CrewList $mine.rules | ForEach-Object { [string]$_ } | Where-Object { $_.Trim() }) }
    $stage = Get-CrewStageOfSeat $id; $n = [array]::IndexOf($script:CrewOrder, $id) + 1
    return [pscustomobject]@{ id = $id; name = [string]$i.name; number = $n; stage = $stage; job = [string]$i.job; may = $may; lock = [string]$i.lock; aiBuilt = [bool]$i.aiBuilt
        who = $who; whoSet = $set; whoWord = $(if ($who) { [string]$script:CrewWhoWord[$who] } else { [string]$i.lock }); stays = $stays; wait = $wait; canWait = $canWait
        briefApp = $app; brief = $text; briefIs = $is; briefChanged = $changed; briefWords = (Get-CrewWordCount $text); briefAppWords = (Get-CrewWordCount $app); briefMax = [int]$i.briefMax
        rules = $rules; holds = @($i.holds); leaves = [string]$i.leaves; hands = [string]$i.hands; next = (Get-CrewNextSeat $id) }
}
# All eight, in order.
function Get-CrewSeats { $f = Read-CrewFile; return @($script:CrewOrder | ForEach-Object { Get-CrewSeat $_ $f }) }
function Set-CrewSeatField([string]$id, [string]$name, $value) {
    $f = Read-CrewFile
    if (-not $f.seats.PSObject.Properties[$id]) { $f.seats | Add-Member -NotePropertyName $id -NotePropertyValue ([pscustomobject]@{}) -Force }
    if ($null -eq $value) { $f.seats.$id.PSObject.Properties.Remove($name) } else { $f.seats.$id | Add-Member -NotePropertyName $name -NotePropertyValue $value -Force }
    Save-CrewFile $f
}
# Who sits in a seat: 'ai', 'rules' or 'you'. A seat that is always measured takes no choice, and says so.
function Set-CrewSeatWho([string]$id, [string]$who) {
    if (-not $script:CrewInfo.ContainsKey($id)) { throw "there is no seat called '$id'" }
    $may = @($script:CrewInfo[$id].may)
    if (-not $may.Count) { throw "$(Get-CrewSeatName $id) is always worked by the app itself: $([string]$script:CrewInfo[$id].lock.ToLower())." }
    if ($may -notcontains $who) { throw "$(Get-CrewSeatName $id) can be worked by: $((@($may | ForEach-Object { $script:CrewWhoWord[$_] })) -join ', ')." }
    Set-CrewSeatField $id 'who' $who
}
function Set-CrewSeatStays([string]$id, [bool]$on) { if (-not $script:CrewInfo.ContainsKey($id)) { throw "there is no seat called '$id'" }; if (@($script:CrewInfo[$id].may).Count) { Set-CrewSeatField $id 'stays' $on } }
function Set-CrewSeatWait([string]$id, [bool]$on) {
    if ($script:CrewWaitable -notcontains $id) { throw "A run cannot stop at $(Get-CrewThe $id) yet." }
    Set-CrewSeatField $id 'wait' $on
}
# Your version of a seat's brief. It is used everywhere until the app's brief is put back. The app's stays in this file.
function Set-CrewBrief([string]$id, [string]$text) {
    if (-not $script:CrewInfo.ContainsKey($id)) { throw "there is no seat called '$id'" }
    $text = ([string]$text).Trim()
    if (-not $text -or $text -ceq ([string]$script:CrewBrief[$id]).Trim()) { Set-CrewSeatField $id 'brief' $null; return $false }
    if ($text.Length -gt 12000) { throw 'A plan can be at most 12,000 letters long.' }
    Set-CrewSeatField $id 'brief' ([pscustomobject][ordered]@{ text = $text; changed = (Get-Date).ToString('s') }); return $true
}
function Reset-CrewBrief([string]$id) { if ($script:CrewInfo.ContainsKey($id)) { Set-CrewSeatField $id 'brief' $null } }
# A seat's own standing rules: built the way Add-HouseRule is, and kept for that seat alone.
function Add-CrewSeatRule([string]$id, [string]$rule) {
    if (-not $script:CrewInfo.ContainsKey($id) -or $id -eq 'ops') { return $false }
    $rule = (($rule -replace '\s+', ' ').Trim()).Trim('"'); if (-not $rule -or $rule.Length -gt 300) { return $false }
    $have = @((Get-CrewSeat $id).rules); if (@($have | Where-Object { $_ -ieq $rule }).Count) { return $false }
    Set-CrewSeatField $id 'rules' @($have + $rule); return $true
}
function Remove-CrewSeatRule([string]$id, [string]$rule) {
    if (-not $script:CrewInfo.ContainsKey($id)) { return $false }
    $have = @((Get-CrewSeat $id).rules); $left = @($have | Where-Object { $_ -cne $rule }); if ($left.Count -eq $have.Count) { return $false }
    Set-CrewSeatField $id 'rules' $(if ($left.Count) { @($left) } else { $null }); return $true
}
function Get-CrewSeatRulesText([string]$id) {
    $r = @((Get-CrewSeat $id).rules); if (-not $r.Count) { return '' }
    return "This seat's own standing rules, from the owner's notes:`n" + ((@($r | ForEach-Object { "- $_" })) -join "`n")
}
# Everything a seat that makes its own call would be sent as its system text, in the order the judge uses today: the
# brief in use, the seat's own rules, the house rules, then the retargeting for the kind of video. Nothing sends this
# yet (see the top of this file); the Seats page counts its words from here, so the count is of the real text.
function Get-CrewSystemText([string]$id) {
    $s = Get-CrewSeat $id; if (-not $s) { return '' }
    $parts = @($s.brief); $sr = Get-CrewSeatRulesText $id; if ($sr) { $parts += $sr }
    $hr = ''; try { $hr = Get-HouseRulesText } catch { Add-SilentError $_ }; if ($hr) { $parts += $hr }
    $t = ($parts -join "`n`n"); try { $t = Convert-BriefForContent $t } catch { Add-SilentError $_ }
    return $t
}
function Get-CrewLimits {
    $f = Read-CrewFile; $o = @{}
    foreach ($k in 'clips', 'sendBacks', 'calls') { $v = $script:CrewLimitDefault[$k]; if ($f.limits.PSObject.Properties[$k]) { $n = 0; if ([int]::TryParse([string]$f.limits.$k, [ref]$n)) { $v = $n } }; $o[$k] = $v }
    $o.clips = [Math]::Max(1, [Math]::Min(30, [int]$o.clips)); $o.sendBacks = [Math]::Max(0, [Math]::Min(5, [int]$o.sendBacks)); $o.calls = [Math]::Max(1, [Math]::Min(400, [int]$o.calls))
    return [pscustomobject]@{ clips = [int]$o.clips; sendBacks = [int]$o.sendBacks; calls = [int]$o.calls }
}
function Set-CrewLimits([int]$clips, [int]$sendBacks, [int]$calls) {
    $f = Read-CrewFile
    $f.limits = [pscustomobject][ordered]@{ clips = [Math]::Max(1, [Math]::Min(30, $clips)); sendBacks = [Math]::Max(0, [Math]::Min(5, $sendBacks)); calls = [Math]::Max(1, [Math]::Min(400, $calls)) }
    Save-CrewFile $f
}

# Who REALLY works a seat as it is set: By (measured, the rules, the AI, you), Says (the one line the desk shows at its
# top), Sends (whether anything can leave the PC through this seat) and NotBuilt.
function Get-CrewSeatWorker([string]$id, $seat = $null) {
    if (-not $seat) { $seat = Get-CrewSeat $id }
    $o = [pscustomobject]@{ By = 'the rules'; Says = ''; Sends = $false; NotBuilt = $false }
    if (-not @($seat.may).Count) { $o.By = 'measured'; $o.Says = $(if ($id -eq 'ops') { 'The app keeps track of the work, and you. Never an AI.' } else { 'Worked by the app itself, on this PC. Never an AI.' }); return $o }
    if ($seat.who -eq 'you') { $o.By = 'you'; $o.Says = "This job is yours. $(if ($seat.canWait) { 'A run stops here and waits for you.' } elseif ($id -eq 'poster') { 'Nothing is posted without your yes.' } else { '' })".Trim(); return $o }
    if ($seat.who -eq 'rules') { $o.Says = 'The rules did this job.'; return $o }
    if ($seat.stays) { $o.Says = 'This job stays on this PC, so nothing is sent. The rules did this job.'; return $o }
    if (-not $seat.aiBuilt) {
        $o.NotBuilt = $true
        $o.Says = switch ($id) {
            'editor' { 'Not built yet: the rules did this job. The Editor has no AI call of its own. When the Story writer''s AI answers, that one answer also says the cuts, and the rules hold it.' }
            'gate' { 'Not built yet: the rules did this job. The measured checks ran. The part that cannot be measured was not looked at.' }
            'poster' { 'Not built yet: captions are drafted on the Post page, as before.' }
            default { 'Not built yet: the rules did this job.' }
        }
        return $o
    }
    if (-not (Test-CrewAiPicks)) { $o.Says = '"Let the AI pick and trim" is off in Settings, so no AI is asked. The rules did this job.'; return $o }
    $o.By = 'the AI'; $o.Sends = $true; $o.Says = 'The AI does this job, through the call the app already makes when it judges the clips. It reads the words and looks at stills. It does not listen.'
    return $o
}
# The gate on the one AI call a run makes today (Find-Highlights.ps1 asks this before Invoke-MomentJudge). With nothing
# chosen it is true, so a run behaves as it always did.
function Test-CrewStoryAi {
    $s = Get-CrewSeat 'story'
    if (-not $s.whoSet -and -not $s.stays) { return $true }
    return [bool]($s.who -eq 'ai' -and -not $s.stays)
}
# What is said about a seat's brief today: whether anything sends it.
function Get-CrewBriefUse([string]$id, $seat = $null) {
    if (-not $seat) { $seat = Get-CrewSeat $id }
    if (-not @($seat.may).Count) { return 'Not sent anywhere: this is what the job goes by.' }
    if ($id -eq 'story') { return 'Shown here and worked from. Not sent yet: when the AI does this job today it is sent the app''s one combined plan for picking and cutting. This plan and this job''s rules are sent once the Story writer makes a call of its own.' }
    return 'Shown here and worked from. Not sent yet: this job has no AI call of its own.'
}
# The seats a run stops at: yours, or set to "wait for me here".
function Test-CrewWaitAt([string]$id) { if ($script:CrewWaitable -notcontains $id) { return $false }; $s = Get-CrewSeat $id; return [bool]($s.who -eq 'you' -or $s.wait) }
function Get-CrewWaitSeats { return @($script:CrewWaitable | Where-Object { Test-CrewWaitAt $_ }) }

# What a run costs as the seats are set now. WORKED OUT from the settings, never measured.
function Get-CrewRunCost([int]$clips = 0) {
    $lim = Get-CrewLimits; if ($clips -le 0) { $clips = $lim.clips }
    $story = Get-CrewSeatWorker 'story'; $calls = 0; $stills = ''
    if ($story.By -eq 'the AI') { $calls = 1; $stills = '5 for each clip the rules find' }
    $notBuilt = @('editor', 'designer', 'gate', 'poster' | Where-Object { (Get-CrewSeatWorker $_).NotBuilt } | ForEach-Object { Get-CrewSeatName $_ })
    return [pscustomobject]@{ Clips = $clips; Calls = $calls; CallsWorst = $calls; Stills = $stills; PaidBy = $(if ($calls) { 'your own AI, as set on the AI page' } else { 'nothing to pay: no AI is asked' }); NotBuilt = @($notBuilt)
        Said = $(if ($calls) { 'One call for the whole recording, by the Story writer. A send-back makes no call: the rules do the job again.' } else { 'No job asks an AI as they are set now.' }) }
}

# ---------- the record: each seat of one clip ----------
function New-CrewNote([string]$did = '', [string]$why = '', [string]$keep = '', [string]$unsure = '') { return [pscustomobject][ordered]@{ did = $did; why = $why; keep = $keep; unsure = $unsure } }
function Get-CrewSentence([string]$s) { $s = ([string]$s).Trim(); if (-not $s) { return '' }; $s = $s.Substring(0, 1).ToUpper() + $s.Substring(1); if ($s -notmatch '[.!?"]$') { $s += '.' }; return $s }
# The seats of one clip, worked out from its stage record ($rec: stage, stages, lines) and its notes. Writes nothing.
# Every part of a note is a thing the steps recorded. A seat the rules worked leaves "keep" empty and says so in "unsure".
function Get-ClipCrewRecord($meta, $u, $rec, $history = $null) {
    $out = [ordered]@{}; $hist = @(Get-CrewList $(if ($null -ne $history) { $history } else { $rec.lines }))
    $mo = $null; if ($meta.PSObject.Properties['moment']) { $mo = $meta.moment }
    $old = $null; if ($meta.PSObject.Properties['seats']) { $old = $meta.seats }
    $mine = $null; if ($meta.PSObject.Properties['seatNotes']) { $mine = $meta.seatNotes }
    $uf = Get-StageUnderstanding $u; $cf = Read-CrewFile
    foreach ($id in $script:CrewOrder[0..6]) {
        $stage = Get-CrewStageOfSeat $id; $stg = $rec.stages.$stage
        $lines = @($hist | Where-Object { [string]$_.stage -eq $stage })
        $try = 1; foreach ($l in $lines) { if ([int]$l.try -gt $try) { $try = [int]$l.try } }
        $at = ''; foreach ($l in $lines) { if ([string]$l.at -and [string]::CompareOrdinal([string]$l.at, $at) -gt 0) { $at = [string]$l.at } }
        $by = [string]$stg.by; if (-not $by) { $by = '' }; $state = [string]$stg.state
        # a stage that is waiting for you, or changed by you, says so in its line: the seat's note is what the stage really did
        if ($stg.PSObject.Properties['work']) { $stg = [pscustomobject]@{ state = [string]$stg.workState; line = [string]$stg.work; by = [string]$stg.workBy }; $by = [string]$stg.by; $state = [string]$stg.state }
        $desk = @($lines | Where-Object { [string]$_.who -eq 'you' -and [string]$_.key -like 'desk:*' })
        if ($desk.Count) { $by = 'you' }
        $note = New-CrewNote
        if ($state -eq 'not done yet' -or ($id -eq 'poster' -and $state -ne 'done')) { $by = '' }      # nobody has sat there yet
        switch ($id) {
            'labeller' {
                if ($uf) {
                    $note.did = "$(Get-StagePlural $uf.SongCount 'song') found, $($uf.Named) named. $(if ($null -ne $uf.People) { "$(Get-StagePlural $uf.People 'person' 'people') on camera. " })Words $($uf.Words)."
                    $ln = $lines | Where-Object { [string]$_.key -eq 'understand' } | Select-Object -Last 1; if ($ln) { $note.why = (@([string]$ln.what, [string]$ln.why) | Where-Object { $_ }) -join ' ' }
                    $un = @(); if ($uf.Named -lt $uf.SongCount) { $un += "$(Get-StagePlural ($uf.SongCount - $uf.Named) 'song') could not be named" }
                    if (-not $uf.SpeakersTold) { $un += 'who is speaking when is not worked out' } elseif ($uf.SpeakersLines -gt 0 -and $uf.SpeakersLinesTold -lt $uf.SpeakersLines) { $un += "who is speaking is told for $($uf.SpeakersLinesTold) of $($uf.SpeakersLines) lines" }
                    if ($uf.Words -eq 'not heard') { $un += 'the words were not heard' }
                    $note.unsure = Get-CrewSentence ($un -join '; ')
                }
            }
            'story' {
                $note.did = [string]$stg.line
                if ($mo) {
                    $note.why = (@([string]$mo.standsAlone, $(if ([string]$mo.nominatedBy) { "Nominated because $([string]$mo.nominatedBy)." })) | Where-Object { $_ }) -join ' '
                    $un = @(); if ($mo.reaction -and (-not [string]$mo.reaction.what -or [string]$mo.reaction.what -eq 'not written')) { $un += 'what the reaction is, is not written' }
                    if (-not ([string]$meta.title).Trim()) { $un += 'no headline is written' }
                    if ($by -eq 'the AI') { $un += 'the AI read the words and looked at stills; it did not listen' }
                    $note.unsure = Get-CrewSentence ($un -join '; ')
                } else { $note.why = [string]$meta.why }
            }
            'editor' {
                $note.did = [string]$stg.line
                if ($mo) {
                    $note.why = (@($(if ($mo.songSpan -and [string]$mo.songSpan.why) { "It opens on the song part: $([string]$mo.songSpan.why)." }), $(if ($mo.after -and [string]$mo.after.endsOn) { "It ends on $([string]$mo.after.endsOn)." })) | Where-Object { $_ }) -join ' '
                    $un = @(); if ([int]$mo.cutsOnSound -gt 0) { $un += "$(Get-StagePlural ([int]$mo.cutsOnSound) 'cut') could not be moved to a pause" }
                    $un += 'not heard: whether a join clicks'
                    $note.unsure = Get-CrewSentence ($un -join '; ')
                } else { $note.why = [string]$meta.payoffNote }
            }
            'designer' {
                if ($state -ne 'not done yet') { $note.did = [string]$stg.line }
                $ln = $lines | Where-Object { [string]$_.key -like 'look:*' -and [string]$_.key -notlike 'look:headline:*' } | Select-Object -Last 1; if ($ln) { $note.why = [string]$ln.why }
                if ($state -eq 'needs you') { $note.unsure = 'No headline is written, so none was put on.' }
            }
            'sound' {
                if ($state -ne 'not done yet') { $note.did = [string]$stg.line }
                $ln = $lines | Where-Object { [string]$_.key -like 'sound:*' } | Select-Object -Last 1; if ($ln) { $note.why = [string]$ln.why }
                if ($state -ne 'not done yet') { $note.unsure = 'The song against the talk is not measured apart yet, and nothing was heard.' }
            }
            'gate' {
                if ($state -ne 'not done yet') { $note.did = [string]$stg.line }
                $ln = $lines | Where-Object { [string]$_.key -like 'check:*' } | Select-Object -Last 1; if ($ln) { $note.why = [string]$ln.why }
                if ($state -ne 'not done yet') { $note.unsure = 'The part that cannot be measured was not looked at, and nothing was heard.' }
            }
            'poster' { if ($state -eq 'done') { $note.did = [string]$stg.line } }
        }
        if ($by -eq 'the rules' -and $note.did) { $note.unsure = (@($note.unsure, (Get-CrewSentence $script:CrewRulesLine)) | Where-Object { $_ }) -join ' ' }
        # what you wrote at the desk is yours, and the seat's own line stays beside it
        if ($mine -and $mine.PSObject.Properties[$id] -and $mine.$id) { foreach ($k in 'did', 'why', 'keep', 'unsure') { if ($mine.$id.PSObject.Properties[$k] -and ([string]$mine.$id.$k).Trim()) { $note.$k = ([string]$mine.$id.$k).Trim() } } }
        $brief = 'app'; try { $brief = [string](Get-CrewSeat $id $cf).briefIs } catch { Add-SilentError $_ }
        if ($old -and $old.PSObject.Properties[$id] -and [string]$old.$id.at -ceq $at -and [string]$old.$id.brief) { $brief = [string]$old.$id.brief }
        $refused = ''; if ($id -in 'story', 'editor' -and $mo) { $r = @(Get-CrewList $mo.notes | ForEach-Object { [string]$_ } | Where-Object { $_ -match '(?i)\bthe AI\b' -and $_ -match '(?i)\bnot (used|accepted|taken)\b' }); if ($r.Count) { $refused = $r[0] } }
        $out[$id] = [pscustomobject][ordered]@{ by = $by; try = $try; at = $at; note = $note; brief = $brief; refused = $refused }
    }
    return ([pscustomobject]$out)
}
# The record as plain text: seat, who, what it did, why. For a console, the log or a test.
function Format-CrewRecord($seats) {
    $o = @()
    foreach ($id in $script:CrewOrder[0..6]) {
        $s = $seats.$id; if (-not $s) { continue }
        $o += ('{0,-13} {1,-11} {2}' -f (Get-CrewSeatName $id), "[$(if ([string]$s.by) { [string]$s.by } else { 'nobody yet' })]", $(if ([string]$s.note.did) { [string]$s.note.did } else { 'Not done yet.' }))
        foreach ($k in 'why', 'keep', 'unsure') { if ([string]$s.note.$k) { $o += ((' ' * 26) + "${k}: " + [string]$s.note.$k) } }
    }
    return $o
}

# ---------- who has it now ----------
# The send-backs of a clip (the list kept with it), and how the caps stand.
function Get-CrewSendBacks($meta) { if ($meta -and $meta.PSObject.Properties['sendBacks']) { return @(Get-CrewList $meta.sendBacks) }; return @() }
function Get-CrewRounds($meta) {
    $all = @(Get-CrewSendBacks $meta); $lim = (Get-CrewLimits).sendBacks
    $app = @($all | Where-Object { [string]$_.by -ne 'you' })
    $lastYou = -1; for ($i = 0; $i -lt $all.Count; $i++) { if ([string]$all[$i].by -eq 'you') { $lastYou = $i } }
    $after = 0; if ($lastYou -ge 0) { $after = @($all | Select-Object -Skip ($lastYou + 1) | Where-Object { [string]$_.by -ne 'you' }).Count }
    $stopped = [bool]($meta -and $meta.PSObject.Properties['seatStop'] -and $meta.seatStop)
    return [pscustomobject]@{ All = $all; ByApp = $app.Count; Limit = $lim; ByYou = ($all.Count - $app.Count); AfterYours = $after; HasYours = ($lastYou -ge 0); Stopped = $stopped }
}
# Where a clip is now, as a seat: Seat, Head, Sub, Kind (ready, saved, bad, again, held, wait, plain).
#   $stage / $stages: the clip's stage record. $meta: its notes.
function Get-CrewNow($meta, [string]$stage, $stages) {
    $seat = Get-CrewSeatOfStage $stage; $stg = $stages.$stage; $state = [string]$stg.state; $the = Get-CrewThe $seat
    $r = Get-CrewRounds $meta; $last = $r.All | Select-Object -Last 1
    $o = [pscustomobject]@{ Seat = $seat; Head = ''; Sub = ([string]$stg.line); Kind = 'plain' }
    $wait = ''; if ($meta -and $meta.PSObject.Properties['seatWait'] -and $meta.seatWait) { $wait = [string]$meta.seatWait.seat }
    if ($wait) { $o.Seat = $wait; $o.Kind = 'wait'; $o.Head = "Waiting for you, at $(Get-CrewThe $wait)'s desk"; $o.Sub = "$(if ((Get-CrewSeat $wait).who -eq 'you') { 'This job is yours.' } else { 'This job is set to wait for you.' }) Hand on when you are done."; return $o }
    if ($meta -and $meta.PSObject.Properties['seatDirty'] -and $meta.seatDirty) { $ds = [string]$meta.seatDirty.seat; $o.Seat = $ds; $o.Kind = 'again'; $o.Head = 'Changed by you, not made again yet'; $o.Sub = "Hand on at the desk to make it again from $(Get-CrewThe $ds) on, with your changes."; return $o }
    if ($stage -eq 'post' -and $state -eq 'done') { $o.Kind = 'saved'; $o.Head = 'Saved to post'; return $o }
    if ($stage -eq 'post' -and $state -eq 'needs you') { $o.Kind = 'ready'; $o.Head = 'Ready to watch, at Post'; $o.Sub = "The check passed it$(if ($r.All.Count) { " on its $(Get-CrewTryWord ($r.All.Count + 1))" }), measured only."; return $o }
    if ($state -eq 'to do again') {
        $o.Kind = 'again'; $n = $r.All.Count + 1; $o.Head = "With $the, $(Get-CrewTryWord $n)"
        if ($last) { $lw = [string]$last.reason; if (-not $lw) { $lw = [string]$last.note }; $o.Sub = "Sent back by $(if ([string]$last.by -eq 'you') { 'you' } else { 'the check' }): $(Get-StageShort $lw 90)$(if ([string]$last.by -ne 'you') { " Round $([int]$last.round) of $($r.Limit)." })" }
        return $o
    }
    if ($state -eq 'needs you') {
        $o.Kind = 'bad'
        if ($r.Stopped) { $o.Head = "Stopped by the app"; $o.Sub = [string]$meta.seatStop.why; return $o }
        $o.Head = $(if ($seat -eq 'gate') { 'Stopped by the check' } else { "Needs you, at $the" }); return $o
    }
    if ($state -eq 'held') { $o.Kind = 'held'; $o.Head = $(if ($seat -eq 'story') { 'Held back by you, at the Story writer' } else { "Held at $the" }); return $o }
    $o.Head = "Waiting for $the"; return $o
}

# The notes passed from seat to seat across a recording's clips, newest matters first: a send-back note, then what a
# seat asked the next to keep, then what it was unsure of. $clips: each with Clip, Title, Meta and Seats.
function Get-CrewNotesPassed($clips, [int]$max = 4) {
    $out = @(); $seq = 0
    foreach ($c in @($clips)) {
        $title = if ([string]$c.Title) { [string]$c.Title } else { "Clip $($c.Rank)" }
        foreach ($sb in @(Get-CrewSendBacks $c.Meta | Select-Object -Last 1)) {
            $txt = (@((Get-CrewSentence ([string]$sb.reason)), (Get-CrewSentence ([string]$sb.fix)), $(if ([string]$sb.note) { '"' + [string]$sb.note + '"' })) | Where-Object { $_ }) -join ' '
            $out += [pscustomobject]@{ From = $(if ([string]$sb.by -eq 'you') { 'You' } else { 'Check' }); To = (Get-CrewSeatName ([string]$sb.seat)); Clip = $title; Text = $txt; Kind = 'back'; Order = 0; Seq = ($seq++) }
        }
        if (-not $c.Seats) { continue }
        foreach ($id in $script:CrewOrder[1..5]) {
            $s = $c.Seats.$id; if (-not $s -or -not [string]$s.note.did) { continue }; $nx = Get-CrewNextSeat $id
            if ([string]$s.note.keep) { $out += [pscustomobject]@{ From = (Get-CrewSeatName $id); To = (Get-CrewSeatName $nx); Clip = $title; Text = ('Keep: ' + [string]$s.note.keep); Kind = 'keep'; Order = 1; Seq = ($seq++) } }
            $un = ([string]$s.note.unsure) -replace [regex]::Escape((Get-CrewSentence $script:CrewRulesLine)), '' -replace [regex]::Escape((Get-CrewSentence $script:CrewRulesLineOld)), ''
            if ($un.Trim() -and $id -in 'story', 'editor') { $out += [pscustomobject]@{ From = (Get-CrewSeatName $id); To = (Get-CrewSeatName $nx); Clip = $title; Text = ((Get-StageShort ([string]$s.note.did) 110) + ' Unsure: ' + $un.Trim()); Kind = 'note'; Order = 2; Seq = ($seq++) } }
        }
    }
    return @($out | Sort-Object Order, Seq | Select-Object -First $max)
}

# ---------- the run's ledger: <the recording's clips>\seats.json ----------
function Get-CrewRunFile([string]$Dir) { return (Join-Path $Dir 'seats.json') }
function Read-CrewRun([string]$Dir) {
    $o = $null; $f = Get-CrewRunFile $Dir
    if ([IO.File]::Exists($f)) { try { $o = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { Add-SilentError $_ } }
    return $o
}
# One call a seat made (or did not make), written down when it happened. $Lines and $Stills are what was counted as the
# request was built. $Outcome: 'answered', 'no answer', 'not asked'. Starts a new ledger when $NewRun.
# $Login: the Claude login the call went through, by its name; $Switch: a login passed over because it was out of usage, in words.
function Add-CrewLedgerCall([string]$Dir, [string]$Seat, [string]$Outcome, [string]$Route = '', [int]$Lines = 0, [int]$Stills = 0, [string]$Why = '', [string]$Login = '', [string]$Switch = '', [switch]$NewRun) {
    if (-not $Dir) { return }
    if (-not [IO.Directory]::Exists($Dir)) { New-Item -ItemType Directory -Force $Dir | Out-Null }
    $o = Read-CrewRun $Dir
    if (-not $o -or $NewRun) { $o = [pscustomobject][ordered]@{ version = 1; about = 'The seats of one run: every call a seat made to an AI and what it sent, as counted when it was made.'; started = (Get-Date).ToString('s'); limit = (Get-CrewLimits).calls; calls = @(); stayed = @() } }
    $call = [ordered]@{ seat = $Seat; at = (Get-Date).ToString('s'); outcome = $Outcome; route = $Route; lines = $Lines; stills = $Stills; why = $Why }
    if ($Login) { $call.login = $Login }; if ($Switch) { $call.switched = $Switch }
    $o.calls = @(Get-CrewList $o.calls) + @([pscustomobject]$call)
    $o.stayed = @($script:CrewOrder[0..6] | Where-Object { -not (Get-CrewSeatWorker $_).Sends })
    Save-TextSafe (Get-CrewRunFile $Dir) (ConvertTo-Json $o -Depth 6)
}
# What "This run" shows: read from the ledger. Known is false for a recording made before there was one.
function Get-CrewRunLedger([string]$Dir) {
    $o = Read-CrewRun $Dir
    $res = [pscustomobject]@{ Known = [bool]$o; Calls = 0; Limit = (Get-CrewLimits).calls; On = ''; Lines = 0; Stills = 0; Stayed = @(); NotAsked = ''; Started = ''; Login = ''; Switches = @() }
    if (-not $o) { return $res }
    $made = @(Get-CrewList $o.calls | Where-Object { [string]$_.outcome -ne 'not asked' })
    $res.Calls = $made.Count; if ($o.limit) { $res.Limit = [int]$o.limit }; $res.Started = [string]$o.started
    foreach ($c in $made) { $res.Lines += [int]$c.lines; $res.Stills += [int]$c.stills; if ([string]$c.route) { $res.On = [string]$c.route }; if ($c.PSObject.Properties['login'] -and [string]$c.login) { $res.Login = [string]$c.login }; if ($c.PSObject.Properties['switched'] -and [string]$c.switched) { $res.Switches += [string]$c.switched } }
    $na = Get-CrewList $o.calls | Where-Object { [string]$_.outcome -eq 'not asked' } | Select-Object -Last 1; if ($na -and -not $made.Count) { $res.NotAsked = [string]$na.why }
    $res.Stayed = @(Get-CrewList $o.stayed | ForEach-Object { Get-CrewSeatName ([string]$_) })
    return $res
}

# ---------- send-back: the one door (Ops) ----------
# Send-Back.ps1 has the seat's part done again by the plain rules. It is a script with parameters of its own (MetaFile,
# Clip, Stage, Note ...), and loading such a script where it is needed would EMPTY the caller's variables of the same
# names (seen: a clip name gone, so nothing was sent back). So it is loaded here, in this function's own scope, and the
# functions it brings are handed up to the script.
function Import-CrewSendBack {
    if (Get-Command Invoke-SendBack -ErrorAction SilentlyContinue) { return }
    $had = @{}; foreach ($f in (Get-ChildItem function:)) { $had[$f.Name] = $true }
    . (Join-Path $PSScriptRoot 'Send-Back.ps1')
    foreach ($f in (Get-ChildItem function:)) { if (-not $had[$f.Name]) { Set-Item -Path ("function:script:" + $f.Name) -Value $f.ScriptBlock } }
}
# The fixed table from a measured check to the seat whose stage it belongs to. No AI chooses this.
$script:CrewCheckSeat = [ordered]@{
    'song-heard'      = @{ seat = 'editor'; fix = 'Open on the song part, where a sung line begins, so the song is heard.' }
    'song-first'      = @{ seat = 'editor'; fix = 'Open on the song part, where a sung line begins, then the talk.' }
    'sentence-end'    = @{ seat = 'editor'; fix = 'End on the sentence before, where a sentence ends.' }
    'black-frozen'    = @{ seat = 'editor'; fix = 'Cut so that no black or frozen stretch is left in.' }
    'first-frame'     = @{ seat = 'editor'; fix = 'Open where the first frame shows a face and is not black.' }
    'reaction-shown'  = @{ seat = 'editor'; fix = 'Use a part of the song where a reaction shows on camera.'; second = 'story' }
    'safe-areas'      = @{ seat = 'designer'; fix = 'Bring the words inside the safe areas.' }
    'words-over-face' = @{ seat = 'designer'; fix = 'Move the words off the face.' }
    'face-edge'       = @{ seat = 'designer'; fix = 'Frame the picture so no face is cut by the edge.' }
    'captions-yours'  = @{ seat = 'designer'; fix = 'Caption only the creator''s own words.' }
    'headline'        = @{ seat = 'designer'; fix = 'Set the headline so it reads back whole.' }
    'song-card'       = @{ seat = 'designer'; fix = 'Show the song card only with the song''s established title and artist, or no card at all.' }
    'loudness'        = @{ seat = 'sound'; fix = 'Level it again to -14.' }
    'picture-sound'   = @{ seat = ''; fix = 'Make the clip again once.' }
}
# Where a refused check goes: Seat ('' when it goes to nobody and waits for you), Ground (the check's id), Name, Reason,
# Value, Fix, Frame, Layout, and Kind: 'back' (to a seat), 'again' (made again once, to nobody), 'wait' (for you),
# 'none' (nothing failed).
function Get-CrewSendBackTarget($meta, [string]$Layout = '') {
    $o = [pscustomobject]@{ Kind = 'none'; Seat = ''; Ground = ''; Name = ''; Reason = ''; Value = ''; Fix = ''; Frame = ''; Layout = $Layout; Why = '' }
    if (-not $meta) { return $o }
    $lays = @($Layout); if (-not $Layout) { $lays = @(Get-StageLayouts $meta) }
    foreach ($lay in $lays) {
        $ck = $meta."check_$lay"; if (-not $ck -or [string]$ck.result -eq 'passed') { continue }
        $all = @(Get-StageList2 $ck.checks); $o.Layout = $lay
        $fail = @($all | Where-Object { [string]$_.result -eq 'fail' }); $not = @($all | Where-Object { [string]$_.result -notin 'pass', 'fail' })
        if (-not $fail.Count) {
            $o.Kind = 'wait'; $first = $not | Select-Object -First 1
            if ($first) { $o.Ground = [string]$first.id; $o.Name = [string]$first.name; $o.Reason = [string]$first.said; $o.Why = "`"$([string]$first.name)`" could not be run, so it goes to nobody: it waits for you." }
            else { $o.Why = 'The check itself could not be run, so it waits for you.'; $o.Reason = [string]$ck.said }
            return $o
        }
        # the first failed check in the table's own order decides, so the same clip always goes the same way
        $pick = $null; foreach ($k in $script:CrewCheckSeat.Keys) { $pick = $fail | Where-Object { [string]$_.id -eq $k } | Select-Object -First 1; if ($pick) { break } }
        if (-not $pick) { $pick = $fail[0]; $o.Kind = 'wait'; $o.Ground = [string]$pick.id; $o.Name = [string]$pick.name; $o.Reason = [string]$pick.said; $o.Value = [string]$pick.value; $o.Why = "`"$([string]$pick.name)`" belongs to no job in the table, so it waits for you."; return $o }
        $row = $script:CrewCheckSeat[[string]$pick.id]
        $o.Ground = [string]$pick.id; $o.Name = [string]$pick.name; $o.Reason = [string]$pick.said; $o.Value = [string]$pick.value; $o.Frame = [string]$pick.frame; $o.Fix = [string]$row.fix; $o.Seat = [string]$row.seat
        if ($o.Ground -eq 'headline' -and $o.Reason -match '(?i)cannot stand') { $o.Seat = 'story'; $o.Fix = 'Take the headline off: it is a line of the song, or cannot stand as a headline. A new one is only ever written.' }
        if ($row.ContainsKey('second') -and @(Get-CrewSendBacks $meta | Where-Object { [string]$_.ground -eq $o.Ground -and [string]$_.by -ne 'you' }).Count) { $o.Seat = [string]$row.second; $o.Fix = 'Pick a clip where a reaction shows on camera.' }
        if (-not $o.Seat) { $o.Kind = 'again'; $o.Why = "`"$($o.Name)`" goes to nobody: the clip is made again once, then waits for you." }
        else { $o.Kind = 'back'; $o.Why = "`"$($o.Name)`" belongs to $(Get-CrewThe $o.Seat)." }
        return $o
    }
    return $o
}
# Whether the APP may send this clip back for this ground to this seat. Ok, and Why when it may not.
function Test-CrewSendBackAllowed($meta, [string]$Seat, [string]$Ground) {
    $r = Get-CrewRounds $meta
    if ($r.Limit -le 0) { return [pscustomobject]@{ Ok = $false; Why = 'Sending a clip back by itself is switched off (the limit is 0).' } }
    if (@($r.All | Where-Object { [string]$_.by -ne 'you' -and [string]$_.seat -eq $Seat -and [string]$_.ground -eq $Ground }).Count) { return [pscustomobject]@{ Ok = $false; Why = "The same reason came up again after it was already sent to $(Get-CrewThe $Seat). The same reason is never sent to the same job twice." } }
    if ($r.HasYours) { if ($r.AfterYours -ge 1) { return [pscustomobject]@{ Ok = $false; Why = 'After your own send-back the app may send it back once more, and it has.' } }; return [pscustomobject]@{ Ok = $true; Why = '' } }
    if ($r.ByApp -ge $r.Limit) { return [pscustomobject]@{ Ok = $false; Why = "Stopped after $(Get-StagePlural $r.Limit 'round'). The app sends a clip back at most $(if ($r.Limit -eq 2) { 'twice' } elseif ($r.Limit -eq 1) { 'once' } else { "$($r.Limit) times" })." } }
    return [pscustomobject]@{ Ok = $true; Why = '' }
}
# The note a seat worked by the RULES can act on for a ground: Stage (the stage that does its part again), Note (plain
# instructions Send-Back.ps1 already carries out), Values (fields to set first) and Can ($false: the rules cannot answer).
function Get-CrewRulesAnswer($meta, [string]$Seat, [string]$Ground) {
    $o = [pscustomobject]@{ Can = $false; Stage = (Get-CrewStageOfSeat $Seat); Note = ''; Values = @{}; Said = '' }
    $mo = $null; if ($meta.PSObject.Properties['moment']) { $mo = $meta.moment }
    switch ($Ground) {
        { $_ -in 'song-first', 'song-heard' } {
            if ($mo -and $mo.songSpan) { $ps = @(Get-StageList2 $mo.pieces | Sort-Object { [double]$_.start }); if ($ps.Count) { $late = [double]$mo.songSpan.start - [double]$ps[0].start; if ($late -gt 0.2) { $o.Can = $true; $o.Note = "start later by $(([Math]::Ceiling($late * 10) / 10).ToString('0.#', [Globalization.CultureInfo]::InvariantCulture)) seconds"; $o.Said = 'It now opens on the song part.' } } }
            if (-not $o.Can) { $o.Said = 'By the recording''s clock the cut already opens on the song part, so the rules have nothing more to move.' }
        }
        'sentence-end' { if ($mo) { $o.Can = $true; $o.Note = 'drop the last sentence'; $o.Said = 'The end was moved to the sentence before.' } else { $o.Said = 'This clip has no word times on record, so the rules cannot tell where a sentence ends.' } }
        'loudness' { $o.Can = $true; $o.Stage = 'sound'; $o.Said = 'Levelled again.' }
        'headline' { if ($Seat -eq 'story') { $o.Can = $true; $o.Stage = 'look'; $o.Values = @{ title = ''; needsHeadline = $true }; $o.Said = 'The headline was taken off. A new one is only ever written, never made up.' } else { $o.Said = 'The rules made the headline as the brand asks and it still does not read back whole.' } }
        'picture-sound' { $o.Can = $true; $o.Stage = 'cut'; $o.Said = 'Made again.' }
        'song-card' { $o.Can = $true; $o.Stage = 'look'; $o.Said = 'The look was made again: the song card is drawn from the song as it is understood now, with its established title and artist, or left off when there is none.' }
        default { $o.Said = 'Made again the same way, the clip would come out the same.' }
    }
    return $o
}
function Add-CrewSendBackEntry([string]$MetaFile, [string]$ClipBase, $entry) {
    Invoke-StageLocked { $m = Read-StageMeta $MetaFile $ClipBase; if (-not $m) { return }; Update-ClipMeta $MetaFile $ClipBase @{ sendBacks = @(@(Get-CrewSendBacks $m) + @($entry)) } -OnlyIfExists }
}
# A cap stopped the clip: it waits for you, with every version kept. Written in the history as the rules.
function Stop-CrewClip([string]$MetaFile, [string]$ClipBase, [string]$Why, [string]$LastReason = '') {
    $r = Get-CrewRounds (Read-StageMeta $MetaFile $ClipBase)
    $what = if ($r.ByApp) { "Stopped after $(Get-StagePlural $r.ByApp 'round'). Waiting for you." } else { 'Not sent back. Waiting for you.' }
    Update-ClipMeta $MetaFile $ClipBase @{ seatStop = ([pscustomobject][ordered]@{ at = (Get-Date).ToString('s'); why = $Why; reason = $LastReason; rounds = $r.ByApp }) } -OnlyIfExists
    Add-ClipHistory $MetaFile $ClipBase 'check' 'the rules' $what ((@($Why, $(if ($LastReason) { "The last reason: $LastReason" }), 'Every version is kept and can be played.') | Where-Object { $_ }) -join ' ') '' ("ops:stopped:" + ($r.All.Count)) 1 'stopped'
}
# Sends one clip back to a seat. The app's own send-backs and yours come through here and nowhere else.
#   $By      'measured' (a measured check refused it), 'you', or 'the AI' (the Gate's own read, when that is built)
#   $Seat    story, editor, designer, sound or gate
#   $Ground  the check's id, or '' for a note of yours     $Reason / $Fix   plain words     $Note   your own words
#   $MakeRule  your note also becomes a standing rule for that seat alone
# What it does: holds the caps (for the app), writes the send-back and its history line, sets the version there is now
# aside, has the seat do its part again by the rules (Send-Back.ps1: the AI is never called), and the later seats after
# it. Returns Ok, Sent, Stopped, Said, Entry.
function Send-ClipBack([string]$MetaFile, [string]$ClipBase, [string]$Seat, [string]$By = 'you', [string]$Ground = '', [string]$Reason = '', [string]$Fix = '', [string]$Note = '', [bool]$MakeRule = $false, [string]$SettingsOverride = '', [bool]$Remake = $true) {
    $res = [pscustomobject]@{ Ok = $false; Sent = $false; Stopped = $false; Said = ''; Entry = $null; Rule = $false }
    if ($Seat -notin 'story', 'editor', 'designer', 'sound', 'gate') { $res.Said = "A clip can be sent back to the Story writer, the Editor, the Designer, Sound or the check, not to '$Seat'."; return $res }
    if ($By -notin 'you', 'measured', 'the AI') { $res.Said = "A clip is sent back by a measured check, by the AI or by you, not by '$By'."; return $res }
    $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { $res.Said = 'This clip has nothing on record, so it cannot be sent back.'; return $res }
    Import-CrewSendBack
    $the = Get-CrewThe $Seat; $isApp = ($By -ne 'you'); $Note = ([string]$Note).Trim()
    if ($isApp) {
        $ok = Test-CrewSendBackAllowed $meta $Seat $Ground
        if (-not $ok.Ok) { Stop-CrewClip $MetaFile $ClipBase $ok.Why $Reason; $res.Stopped = $true; $res.Ok = $true; $res.Said = "$($ok.Why) It waits for you."; return $res }
    }
    $r = Get-CrewRounds $meta; $round = $(if ($isApp) { $r.ByApp + 1 } else { 0 })
    # what the seat can do about it without the AI
    $stage = Get-CrewStageOfSeat $Seat; $sbNote = $Note; $vals = @{}; $can = $true; $ansSaid = ''
    if ($isApp) { $ans = Get-CrewRulesAnswer $meta $Seat $Ground; $can = [bool]$ans.Can; $stage = [string]$ans.Stage; $sbNote = [string]$ans.Note; $vals = $ans.Values; $ansSaid = [string]$ans.Said }
    elseif ($Seat -eq 'story') { $can = $false; $ansSaid = 'The rules cannot pick a different clip or write a headline. Your note is kept for the Story writer: hold this clip back or change its headline at the Story writer''s desk.' }
    $after = @($script:CrewOrder[([array]::IndexOf($script:CrewOrder, $Seat) + 1)..5] | Where-Object { $_ -ne $Seat } | ForEach-Object { Get-CrewSeatName $_ })
    if ($Seat -eq 'gate') { $after = @() }
    $entry = [pscustomobject][ordered]@{ n = ($r.All.Count + 1); at = (Get-Date).ToString('s'); by = $By; seat = $Seat; ground = $Ground; reason = $Reason; fix = $Fix; note = $Note; round = $round; of = $r.Limit
        again = @($after | ForEach-Object { if ($_ -eq 'Check') { 'Gate' } else { $_ } }); state = $(if ($can) { 'running' } else { 'waiting' }); said = ''; rule = $false }
    if ($MakeRule -and $Note -and -not $isApp) { try { $entry.rule = [bool](Add-CrewSeatRule $Seat $Note) } catch { Add-SilentError $_ }; $res.Rule = [bool]$entry.rule }
    Add-CrewSendBackEntry $MetaFile $ClipBase $entry
    Update-ClipMeta $MetaFile $ClipBase @{ seatStop = $null; seatDirty = $null } -OnlyIfExists
    $why = @()
    if ($isApp) { $why += "Sent by the measured check `"$Ground`". No AI chose this." }
    if ($Reason) { $why += 'The reason: ' + (Get-CrewSentence $Reason) }
    if ($Fix) { $why += 'What would fix it: ' + (Get-CrewSentence $Fix) }
    if ($Note) { $why += 'Your note: "' + (Get-StageShort $Note 200) + '"' + $(if ($entry.rule) { " It is now a rule for $the, and for no other job." } else { '' }) }
    if ($after.Count) { $why += 'Done again after it: ' + ($after -join ', ') + '.' }
    if ($isApp) { $why += "Round $round of $($r.Limit)." }
    Add-ClipHistory $MetaFile $ClipBase 'check' $(if ($By -eq 'you') { 'you' } elseif ($By -eq 'the AI') { 'the AI' } else { 'measured' }) "Sent back to $the." ($why -join ' ') '' ("ops:back:" + $entry.n) 1 'sent back' $Seat
    $said = ''; $ok2 = $true
    if (-not $can) {
        $said = $ansSaid; if ($isApp) { Stop-CrewClip $MetaFile $ClipBase "The rules cannot answer this note. $ansSaid" $Reason; $res.Stopped = $true }
        Add-ClipHistory $MetaFile $ClipBase $(if ($stage) { $stage } else { 'check' }) 'the rules' "$(Get-CrewSeatName $Seat): the rules cannot answer this note." $ansSaid '' ("ops:cannot:" + $entry.n)
    } else {
        if ($vals -and $vals.Count) { Update-ClipMeta $MetaFile $ClipBase $vals -OnlyIfExists }
        $x = Invoke-SendBack $MetaFile $ClipBase $stage $sbNote $SettingsOverride $Remake $(if ($isApp) { 'the Gate' } else { 'you' })
        $ok2 = [bool]$x.Ok; $said = (@($ansSaid, [string]$x.Said) | Where-Object { $_ }) -join ' '
    }
    Invoke-StageLocked {
        $m = Read-StageMeta $MetaFile $ClipBase; if (-not $m) { return }
        $all = @(Get-CrewSendBacks $m); if ($all.Count) { $all[-1].state = $(if (-not $can) { 'waiting' } elseif ($ok2) { 'done' } else { 'failed' }); $all[-1].said = $said; Update-ClipMeta $MetaFile $ClipBase @{ sendBacks = @($all) } -OnlyIfExists }
    }
    Save-ClipStages $MetaFile $ClipBase
    $res.Ok = $ok2; $res.Sent = $true; $res.Entry = $entry
    $res.Said = "Sent back to $the. " + $said + $(if ($res.Rule) { " Your note is now a rule for $the." } else { '' })
    return $res
}
# Ops at work on one recording's clips, after they are made and checked: a clip the Gate's measured checks refused goes
# back to the seat whose stage failed, inside the caps. Only the top clips get the seats (the limit, by the order they
# were ranked in). $Once: one step per clip and no making again (for a caller that does the making itself).
# Returns one line per thing done.
function Invoke-CrewOps([string]$Dir, [string[]]$Clips = @(), [string]$SettingsOverride = '', [bool]$Remake = $true, [switch]$Once) {
    $mf = Join-Path $Dir 'clips.json'; $out = @(); if (-not [IO.File]::Exists($mf)) { return $out }
    $lim = Get-CrewLimits
    $all = @(Get-StageList2 (Read-StageJson $mf) | Where-Object { [string]$_.clip })
    $all = @($all | Sort-Object { if ($_.PSObject.Properties['rank'] -and $_.rank) { [int]$_.rank } elseif ([string]$_.clip -match ' highlight (\d+) at ') { [int]$Matches[1] } else { 999 } })
    $n = 0
    foreach ($e in $all) {
        $base = [string]$e.clip; if ($Clips.Count -and $Clips -notcontains $base) { continue }
        $n++; if ($n -gt $lim.clips) { $out += "${base}: not worked by the seats: only the top $($lim.clips) are, in one run."; continue }
        for ($go = 0; $go -lt ($lim.sendBacks + 3); $go++) {
            $meta = Read-StageMeta $mf $base; if (-not $meta) { break }
            if ($meta.PSObject.Properties['seatStop'] -and $meta.seatStop) { break }
            if ($meta.PSObject.Properties['storyChoice'] -and [string]$meta.storyChoice.choice -eq 'held') { break }
            $t = Get-CrewSendBackTarget $meta
            if ($t.Kind -eq 'none') { break }
            if ($t.Kind -eq 'wait') { Stop-CrewClip $mf $base $t.Why $t.Reason; $out += "${base}: $($t.Why)"; break }
            $seat = [string]$t.Seat
            if ($t.Kind -eq 'again') {
                if (@(Get-CrewSendBacks $meta | Where-Object { [string]$_.ground -eq $t.Ground }).Count) { Stop-CrewClip $mf $base "It was made again once for `"$($t.Name)`" and the same thing was measured. It waits for you." $t.Reason; $out += "${base}: made again once already; waits for you."; break }
                $seat = 'editor'
            }
            $x = Send-ClipBack $mf $base $seat 'measured' $t.Ground $t.Reason $t.Fix '' $false $SettingsOverride $Remake
            $out += "${base}: $($x.Said)"
            if ($x.Stopped -or -not $x.Sent -or -not $x.Ok -or $Once -or -not $Remake) { break }
        }
    }
    return $out
}

# ---------- a seat that waits for you, and handing on ----------
function Set-CrewClipWait([string]$MetaFile, [string]$ClipBase, [string]$Seat) {
    if ($Seat) { Update-ClipMeta $MetaFile $ClipBase @{ seatWait = ([pscustomobject][ordered]@{ seat = $Seat; at = (Get-Date).ToString('s') }) } -OnlyIfExists }
    else { Update-ClipMeta $MetaFile $ClipBase @{ seatWait = $null } -OnlyIfExists }
}
# The seat a recording's clips are waiting for you at ('' when none), and the clips that wait there or were changed.
function Get-CrewWaiting([string]$Dir) {
    $mf = Join-Path $Dir 'clips.json'; $seat = ''; $clips = @(); $dirty = @()
    foreach ($e in (Get-StageList2 (Read-StageJson $mf))) {
        if ($e.PSObject.Properties['seatWait'] -and $e.seatWait -and [string]$e.seatWait.seat) { $clips += [string]$e.clip; if (-not $seat -or [array]::IndexOf($script:CrewOrder, [string]$e.seatWait.seat) -lt [array]::IndexOf($script:CrewOrder, $seat)) { $seat = [string]$e.seatWait.seat } }
        elseif ($e.PSObject.Properties['seatDirty'] -and $e.seatDirty) { $dirty += [string]$e.clip }      # a clip that waits at a desk is made when it is handed on, with whatever you changed
    }
    return [pscustomobject]@{ Seat = $seat; Clips = @($clips); Dirty = @($dirty) }
}
# The first seat at or after $From (editor, designer, gate) that a run stops at, or ''.
function Get-CrewNextWait([string]$From) {
    $i = [array]::IndexOf($script:CrewOrder, $From); if ($i -lt 0) { return '' }
    foreach ($id in $script:CrewOrder[$i..5]) { if ($id -ne 'sound' -and (Test-CrewWaitAt $id)) { return [string]$id } }
    return ''
}
# Makes the finished versions of found clips the way the finder does it (one clip per layout switched on; with two or
# more, one mixed clip made without its planner). Nothing is sent anywhere.
function Invoke-CrewMake([string]$Dir, [string[]]$Clips, [string]$SettingsOverride = '') {
    $mf = Join-Path $Dir 'clips.json'; $made = 0; $inv = [Globalization.CultureInfo]::InvariantCulture
    $base = $script:SettingsFile; if ($SettingsOverride -and (Test-Path -LiteralPath $SettingsOverride)) { $base = $SettingsOverride }
    $raw = $null; try { $raw = Get-Content -LiteralPath $base -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
    $on = @(); foreach ($pair in @(@('hook', 'layoutHook'), @('gameplay', 'layoutGameplay'), @('story', 'layoutStory'), @('fill', 'layoutFill'), @('fit', 'layoutFit'))) { if ($raw -and $raw.($pair[1]) -eq $true) { $on += $pair[0] } }
    foreach ($c in @($Clips)) {
        $found = Join-Path $Dir "$c.mp4"; if (-not (Test-Path -LiteralPath $found)) { continue }
        $meta = Read-StageMeta $mf $c; $peak = -1.0; if ($meta -and $null -ne $meta.payoff) { $peak = [double]$meta.payoff }
        if ($on.Count -ge 2 -and $meta -and $meta.PSObject.Properties['moment'] -and $meta.moment) {
            $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Make-Story.ps1'), '-Path', $found, '-Formats', ($on -join ','), '-PeakOffset', $peak.ToString('0.0', $inv), '-Quiet', '-NoPlan'); if ($SettingsOverride) { $a += @('-SettingsOverride', $SettingsOverride) }
            & (Get-ClipHostExe) @a | Out-Null
        } else {
            $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Convert-Clip.ps1'), '-Path', $found, '-Quiet', '-PeakOffset', $peak.ToString('0.0', $inv)); if ($SettingsOverride) { $a += @('-SettingsOverride', $SettingsOverride) }
            & (Get-ClipHostExe) @a | Out-Null
        }
        $made++
    }
    return $made
}
# "Hand on to the <next seat>": you are done at the seat the clips wait at (or at the desk where you changed a clip).
# The clips move on down the line: made when they pass the Designer, sent back by Ops inside the caps, and stopped
# again at the next seat that waits. $Remake $false leaves the making out (the record is still moved on).
# Returns Ok, Said, From, To.
function Invoke-CrewHandOn([string]$Dir, [string]$SettingsOverride = '', [bool]$Remake = $true, [string]$Clip = '') {
    $mf = Join-Path $Dir 'clips.json'; $w = Get-CrewWaiting $Dir
    $res = [pscustomobject]@{ Ok = $true; Said = ''; From = [string]$w.Seat; To = ''; Made = 0 }
    $said = @()
    # 1. clips you changed at a desk: the version there is now is set aside, then the clip is made again
    $dirty = @($w.Dirty | Where-Object { -not $Clip -or $_ -eq $Clip })
    Import-CrewSendBack
    foreach ($c in $dirty) {
        $meta = Read-StageMeta $mf $c; $ds = [string]$meta.seatDirty.seat; $nx = Get-CrewNextSeat $ds
        $lay = @(Get-SendBackVersions $mf $c | ForEach-Object { $_.Layout } | Select-Object -Unique)
        Update-ClipMeta $mf $c @{ seatDirty = $null } -OnlyIfExists
        $ran = 'There was no finished version yet, so nothing was made again.'
        if ($lay.Count -and $Remake -and -not ($meta.PSObject.Properties['seatWait'] -and $meta.seatWait)) { try { [void](Copy-ClipAside $mf $c 2) } catch { Add-SilentError $_ }; $x = Invoke-SendBackRemake $mf $c $lay $SettingsOverride; $ran = [string]$x.Said; if (-not $x.Ok) { $res.Ok = $false } }
        elseif (-not $Remake) { $ran = 'The making was left to the caller.' }
        Add-ClipHistory $mf $c (Get-CrewStageOfSeat $ds) 'you' "Handed on with your changes: made again from $(Get-CrewThe $ds) on." $ran '' ("handon:" + $ds + ':' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
        $said += "Handed on with your changes. $ran"
    }
    # 2. clips waiting at a seat
    if ($w.Seat -and -not $Clip) {
        $from = [string]$w.Seat; $here = @($w.Clips); $next = Get-CrewNextSeat $from
        $stop = ''; if ($from -in 'editor', 'designer') { $stop = Get-CrewNextWait $next } elseif ($from -eq 'gate') { $stop = '' }
        if ($from -eq 'editor' -and $stop -eq 'designer') {
            foreach ($c in $here) { Set-CrewClipWait $mf $c 'designer'; Add-ClipHistory $mf $c 'cut' 'you' 'Handed on to the Designer.' 'You were done at the Editor''s desk. The Designer waits for you too.' '' ("handon:editor:" + [Guid]::NewGuid().ToString('N').Substring(0, 6)) }
            $res.To = 'designer'; $said += 'Handed on to the Designer, who waits for you too.'
        } elseif ($from -in 'editor', 'designer') {
            foreach ($c in $here) { Set-CrewClipWait $mf $c ''; Update-ClipMeta $mf $c @{ seatDirty = $null } -OnlyIfExists; Add-ClipHistory $mf $c (Get-CrewStageOfSeat $from) 'you' "Handed on to $(Get-CrewThe $next)." "You were done at $(Get-CrewThe $from)'s desk." '' ("handon:" + $from + ':' + [Guid]::NewGuid().ToString('N').Substring(0, 6)) }
            if ($Remake) { $res.Made = Invoke-CrewMake $Dir $here $SettingsOverride; try { $said += @(Invoke-CrewOps $Dir $here $SettingsOverride) } catch { Add-SilentError $_ } }
            if (Test-CrewWaitAt 'gate') { foreach ($c in $here) { Set-CrewClipWait $mf $c 'gate' }; $res.To = 'gate'; $said += 'The clips were made and checked, and now wait for you at the check''s desk.' } else { $res.To = 'poster'; $said += 'The clips were made and checked.' }
        } elseif ($from -eq 'gate') {
            foreach ($c in $here) { Set-CrewClipWait $mf $c ''; Add-ClipHistory $mf $c 'check' 'you' 'Handed on to the Poster.' 'You were done at the check''s desk. A clip the measured checks refused is still refused: passing that one is "Pass it anyway", on the clip.' '' ("handon:gate:" + [Guid]::NewGuid().ToString('N').Substring(0, 6)) }
            $res.To = 'poster'; $said += 'Handed on to the Poster. Nothing is posted without your yes.'
        }
        foreach ($c in $here) { Save-ClipStages $mf $c }
    }
    $res.Said = ($said -join ' '); if (-not $res.Said) { $res.Said = 'Nothing was waiting to be handed on.' }
    return $res
}

# ---------- your hands on a seat's work ----------
# A line in the history for something you changed at a desk: as you, with the seat's own line kept beside it, and the
# clip marked "changed, not made again yet" from that seat on.
#   $DirtyFrom   the seat the clip has to be made again from ('' when nothing has to be made again)
function Add-CrewDeskLine([string]$MetaFile, [string]$ClipBase, [string]$Seat, [string]$Field, [string]$What, [string]$Was, [string]$DirtyFrom = '') {
    $stage = Get-CrewStageOfSeat $Seat
    if ($DirtyFrom) { $m = Read-StageMeta $MetaFile $ClipBase; $had = ''; if ($m -and $m.PSObject.Properties['seatDirty'] -and $m.seatDirty) { $had = [string]$m.seatDirty.seat }
        $first = $DirtyFrom; if ($had -and [array]::IndexOf($script:CrewOrder, $had) -lt [array]::IndexOf($script:CrewOrder, $DirtyFrom)) { $first = $had }
        Update-ClipMeta $MetaFile $ClipBase @{ seatDirty = ([pscustomobject][ordered]@{ seat = $first; at = (Get-Date).ToString('s') }) } -OnlyIfExists }
    $n = @(Get-StageList2 (Read-StageMeta $MetaFile $ClipBase).history | Where-Object { [string]$_.key -eq "desk:${Seat}:$Field" }).Count
    Add-ClipHistory $MetaFile $ClipBase $stage 'you' $What $Was '' "desk:${Seat}:$Field" ($n + 1)
}
function Get-CrewLyricLines($meta) { $o = @(); if ($meta -and $meta.PSObject.Properties['lyrics'] -and $meta.lyrics) { foreach ($l in (Get-StageList2 $meta.lyrics.lines)) { if ([string]$l.text) { $o += [string]$l.text } } }; return @($o) }
# The headline test every headline goes through, yours too (Get-HeadlineProblem in Reaction-Layers.ps1). '' when it stands.
function Get-CrewHeadlineProblem([string]$text, $meta) {
    if (-not (Get-Command Get-HeadlineProblem -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1') }
    $song = ''; if ($meta -and $meta.PSObject.Properties['moment'] -and $meta.moment -and $meta.moment.song) { $song = [string]$meta.moment.song.title } elseif ($meta -and $meta.song) { $song = [string]$meta.song.title }
    return [string](Get-HeadlineProblem $text (Get-CrewLyricLines $meta) $song)
}
# You rewrite a clip's headline at the Story writer's desk. Held to the same headline test as anyone's.
# Returns Ok and Said.
function Set-CrewHeadline([string]$MetaFile, [string]$ClipBase, [string]$Text) {
    $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { return [pscustomobject]@{ Ok = $false; Said = 'This clip has nothing on record.' } }
    $Text = (([string]$Text) -replace '\s+', ' ').Trim(); $was = ([string]$meta.title).Trim()
    if ($Text -ceq $was) { return [pscustomobject]@{ Ok = $false; Said = 'That is the headline it already has.' } }
    if ($Text) { $prob = Get-CrewHeadlineProblem $Text $meta; if ($prob) { return [pscustomobject]@{ Ok = $false; Said = "That headline cannot stand: $prob. Nothing was changed." } } }
    $wasBy = 'the rules'; if ($meta.PSObject.Properties['titleBy'] -and [string]$meta.titleBy -eq 'you') { $wasBy = 'you' } elseif ($meta.PSObject.Properties['moment'] -and $meta.moment -and (Get-StageWho ([string]$meta.moment.headlineBy)) -eq 'the AI' -and $was) { $wasBy = 'the AI' } elseif ([string]$meta.source -eq 'opus' -and $was) { $wasBy = 'the AI' }
    $own = $null; if ($meta.PSObject.Properties['seatOwn']) { $own = $meta.seatOwn }; if (-not $own) { $own = [pscustomobject]@{} }
    if (-not $own.PSObject.Properties['headline']) { $own | Add-Member -NotePropertyName headline -NotePropertyValue ([pscustomobject][ordered]@{ text = $was; by = $wasBy }) -Force }
    Update-ClipMeta $MetaFile $ClipBase @{ title = $Text; titleBy = 'you'; needsHeadline = (-not $Text); seatOwn = $own } -OnlyIfExists
    $wasSaid = if ($was) { "$((Get-CrewSentence $wasBy).TrimEnd('.')) wrote: `"$was`"." } else { 'No headline had been written.' }
    Add-CrewDeskLine $MetaFile $ClipBase 'story' 'headline' $(if ($Text) { "Headline changed to `"$Text`"." } else { 'Headline taken off.' }) "$wasSaid It is put on the clip when the clip is made again." 'designer'
    return [pscustomobject]@{ Ok = $true; Said = "The headline is now `"$Text`", as you wrote it. $wasSaid" }
}
# You move a clip up or down the Story writer's order. The order is kept with each clip as "rank": it is the order the
# clips are listed in, and which of them are the top ones that get the seats.
function Move-CrewRank([string]$Dir, [string]$ClipBase, [int]$By) {
    $mf = Join-Path $Dir 'clips.json'; $all = @(Get-StageList2 (Read-StageJson $mf) | Where-Object { [string]$_.clip })
    $order = @($all | Sort-Object { if ($_.PSObject.Properties['rank'] -and $_.rank) { [int]$_.rank } elseif ([string]$_.clip -match ' highlight (\d+) at ') { [int]$Matches[1] } else { 999 } }, { [string]$_.clip } | ForEach-Object { [string]$_.clip })
    $i = [array]::IndexOf($order, $ClipBase); if ($i -lt 0) { return $false }
    $j = [Math]::Max(0, [Math]::Min($order.Count - 1, $i + $By)); if ($j -eq $i) { return $false }
    $l = New-Object Collections.Generic.List[string]; $l.AddRange([string[]]$order); $l.RemoveAt($i); $l.Insert($j, $ClipBase)
    for ($k = 0; $k -lt $l.Count; $k++) { Update-ClipMeta $mf $l[$k] @{ rank = ($k + 1) } -OnlyIfExists }
    Add-CrewDeskLine $mf $ClipBase 'story' 'rank' "Moved to number $($j + 1) of $($l.Count)." "It was number $($i + 1). The order is yours now." ''
    return $true
}
# The same two changes on a run that is still waiting after Story (story.json: nothing is cut yet), by the moment's
# number in the list. The clips then come out in your order, with your headline.
function Set-StoryWaitingTitle([string]$Dir, [int]$Rank, [string]$Text) {
    $Text = (([string]$Text) -replace '\s+', ' ').Trim(); $script:crewSaid = [pscustomobject]@{ Ok = $false; Said = 'No run is waiting after Story.' }
    if (-not (Get-Command Get-HeadlineProblem -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1') }
    Invoke-StageLocked {
        $story = Read-StoryWaiting $Dir; if (-not $story) { return }
        $all = @(Get-StageList2 $story.highlights); if ($Rank -lt 1 -or $Rank -gt $all.Count) { $script:crewSaid.Said = 'There is no clip with that number.'; return }
        $h = $all[$Rank - 1]; $was = ''; if ($h.PSObject.Properties['Title']) { $was = ([string]$h.Title).Trim() }
        if ($Text -ceq $was) { $script:crewSaid.Said = 'That is the headline it already has.'; return }
        $song = ''; if ($h.PSObject.Properties['Moment'] -and $h.Moment -and $h.Moment.song) { $song = [string]$h.Moment.song.title }
        if ($Text) { $prob = [string](Get-HeadlineProblem $Text @() $song); if ($prob) { $script:crewSaid.Said = "That headline cannot stand: $prob. Nothing was changed."; return } }
        if (-not $h.PSObject.Properties['TitleWas']) { $h | Add-Member -NotePropertyName TitleWas -NotePropertyValue $was -Force }
        $h | Add-Member -NotePropertyName Title -NotePropertyValue $Text -Force; $h | Add-Member -NotePropertyName TitleBy -NotePropertyValue 'you' -Force
        $story.highlights = @($all); Save-StoryWaiting $Dir $story
        $wasSaid = ''; if ($was) { $wasSaid = ' It was "' + $was + '".' }
        $script:crewSaid = [pscustomobject]@{ Ok = $true; Said = ('The headline of number ' + $Rank + ' is now "' + $Text + '", as you wrote it.' + $wasSaid) }
    }
    return $script:crewSaid
}
function Move-StoryWaiting([string]$Dir, [int]$Rank, [int]$By) {
    $script:crewMoved = $false
    Invoke-StageLocked {
        $story = Read-StoryWaiting $Dir; if (-not $story) { return }
        $all = @(Get-StageList2 $story.highlights); $i = $Rank - 1; if ($i -lt 0 -or $i -ge $all.Count) { return }
        $j = [Math]::Max(0, [Math]::Min($all.Count - 1, $i + $By)); if ($j -eq $i) { return }
        $l = New-Object Collections.ArrayList; [void]$l.AddRange($all); $x = $l[$i]; $l.RemoveAt($i); $l.Insert($j, $x)
        if (-not $x.PSObject.Properties['RankWas']) { $x | Add-Member -NotePropertyName RankWas -NotePropertyValue ($i + 1) -Force }
        $x | Add-Member -NotePropertyName RankBy -NotePropertyValue 'you' -Force
        $story.highlights = @($l.ToArray()); Save-StoryWaiting $Dir $story; $script:crewMoved = $true
    }
    return [bool]$script:crewMoved
}
# What you want the next seat to keep, written at a desk: it rides with the clip as that seat's note, as yours.
function Set-CrewSeatNote([string]$MetaFile, [string]$ClipBase, [string]$Seat, [string]$Keep) {
    $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta -or $script:CrewOrder[0..6] -notcontains $Seat) { return $false }
    $Keep = (([string]$Keep) -replace '\s+', ' ').Trim(); if ($Keep.Length -gt 300) { $Keep = $Keep.Substring(0, 300) }
    $all = $null; if ($meta.PSObject.Properties['seatNotes']) { $all = $meta.seatNotes }; if (-not $all) { $all = [pscustomobject]@{} }
    $was = ''; if ($all.PSObject.Properties[$Seat]) { $was = [string]$all.$Seat.keep }; if ($was -ceq $Keep) { return $false }
    $all | Add-Member -NotePropertyName $Seat -NotePropertyValue ([pscustomobject][ordered]@{ keep = $Keep; by = 'you'; at = (Get-Date).ToString('s') }) -Force
    Update-ClipMeta $MetaFile $ClipBase @{ seatNotes = $all } -OnlyIfExists
    Add-CrewDeskLine $MetaFile $ClipBase $Seat 'note' $(if ($Keep) { "Note to $(Get-CrewThe (Get-CrewNextSeat $Seat)): keep `"$Keep`"." } else { "Note to $(Get-CrewThe (Get-CrewNextSeat $Seat)) taken off." }) 'Written by you at the desk.' ''
    return $true
}

# The rules every cut is held to, yours too. '' when the cut stands, else which rule it breaks, in plain words.
function Get-CrewCutProblem($m) {
    $r = $script:MomentRules; $ps = @(Get-StageList2 $m.pieces)
    if (-not $ps.Count) { return 'nothing would be left of the clip' }
    foreach ($p in $ps) { if (([double]$p.end - [double]$p.start) -lt [double]$r.MinPiece - 0.01) { return "a piece under $([double]$r.MinPiece) second is not shown (the piece at $(Format-MomentClock ([double]$p.start)) would be $(([double]$p.end - [double]$p.start).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)) s)" } }
    if ($m.songSpan -and [double]$m.songSeconds -lt [double]$r.SongMin - 0.05) { return "the song part must be at least $([int]$r.SongMin) seconds, or nobody can tell what is being reacted to (it would be $(([double]$m.songSeconds).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)) s)" }
    # (the song used to be refused when it was the bigger part: the clip is now about 75 percent song, and Check judges the share, so a hand edit is not refused for it)
    return ''
}
# You work the cut list at the Editor's desk. $Action:
#   'putBack'  $Index     the stretch that was taken out (its number in the cut list, from 1) goes back in
#   'takeOut'  $From $To  a stretch (seconds of the recording) comes out
#   'startEarlier' 'startLater' 'endEarlier' 'endLater'  $Seconds   the start or the end is moved
# Every change is held to the same rules as anyone's, and a refusal says which rule. The Editor's own cut is kept beside
# yours ("seatOwn"). The clip is made again when you hand on. Returns Ok and Said.
function Edit-CrewCut([string]$MetaFile, [string]$ClipBase, [string]$Action, [int]$Index = 0, [double]$From = 0, [double]$To = 0, [double]$Seconds = 1) {
    $no = { param([string]$s) return [pscustomobject]@{ Ok = $false; Said = $s } }
    $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { return (& $no 'This clip has nothing on record.') }
    if (-not $meta.PSObject.Properties['moment'] -or -not $meta.moment) { return (& $no 'This clip was found by loudness and has no cut list. Open the editor from the Library, under Finished, to change it.') }
    Import-CrewSendBack
    $dir = Split-Path $MetaFile -Parent; $u = Read-StageJson (Join-Path $dir 'understanding.json')
    $recStart = [double]$meta.recStart; $clipEnd = $recStart + [double]$meta.recLength; $inv = [Globalization.CultureInfo]::InvariantCulture
    $m = $meta.moment | ConvertTo-Json -Depth 9 | ConvertFrom-ClipJson
    $m.pieces = @(Get-StageList2 $m.pieces | Sort-Object { [double]$_.start }); $m.cuts = @(Get-StageList2 $m.cuts | Sort-Object { [double]$_.start })
    $wasBy = Get-StageWho ([string]$m.decidedBy) -Choice; $wasLine = "$(Get-StagePlural @($m.pieces).Count 'piece'), $([int][Math]::Round([double]$m.length)) s"
    $did = ''
    switch ($Action) {
        'putBack' {
            $cuts = @($m.cuts); if ($Index -lt 1 -or $Index -gt $cuts.Count) { return (& $no 'There is no stretch with that number in the cut list.') }
            $cx = $cuts[$Index - 1]; $ps = @($m.pieces); $a = [double]$cx.start; $b = [double]$cx.end
            $left = $ps | Where-Object { [Math]::Abs([double]$_.end - $a) -lt 0.6 } | Select-Object -First 1; $right = $ps | Where-Object { [Math]::Abs([double]$_.start - $b) -lt 0.6 } | Select-Object -First 1
            if ($left -and $right) { $left.end = [double]$right.end; if ([string]$right.what -and [string]$left.what -ne [string]$right.what) { $left.what = "$([string]$left.what), then $([string]$right.what)" }; $m.pieces = @($ps | Where-Object { -not [object]::ReferenceEquals($_, $right) }) }
            elseif ($right) { if ($a -lt $recStart - 0.05) { return (& $no 'The found clip holds no footage that far back, so that stretch cannot be put back.') }; $right.start = [Math]::Round($a, 2) }
            elseif ($left) { if ($b -gt $clipEnd + 0.05) { return (& $no 'The found clip holds no footage that far on, so that stretch cannot be put back.') }; $left.end = [Math]::Round($b, 2); if ($m.after) { $m.after.end = [double]$left.end; $m.after.endsOn = 'where you put it (a stretch at the end was put back)'; if ($m.after.PSObject.Properties['endsOnSentence']) { $m.after.endsOnSentence = $false } } }
            else { return (& $no 'That stretch no longer sits beside a piece of the clip, so it cannot be put back.') }
            $m.cuts = @($cuts | Where-Object { -not [object]::ReferenceEquals($_, $cx) })
            $did = "Put back the $(([double]$cx.seconds).ToString('0.#', $inv)) s at $(Format-MomentClock $a) that had been taken out$(if ([string]$cx.why) { " ($([string]$cx.why))" })."
        }
        'takeOut' {
            if ($To - $From -lt 0.25) { return (& $no 'A stretch shorter than a quarter of a second is not worth a cut.') }
            $p = @($m.pieces) | Where-Object { $From -ge [double]$_.start - 0.01 -and $To -le [double]$_.end + 0.01 } | Select-Object -First 1
            if (-not $p) { return (& $no "From $(Format-MomentClock $From) to $(Format-MomentClock $To) does not lie inside one piece of the clip. A stretch comes out of one piece at a time.") }
            $words = Get-SendBackWords $u $From $To; $ps = New-Object Collections.ArrayList
            foreach ($q in @($m.pieces)) {
                if (-not [object]::ReferenceEquals($q, $p)) { [void]$ps.Add($q); continue }
                $ls = $From - [double]$q.start; $rs = [double]$q.end - $To
                if ($ls -gt 0.05) { $l = $q | ConvertTo-Json -Depth 5 | ConvertFrom-ClipJson; $l.end = [Math]::Round($From, 2); [void]$ps.Add($l) }
                if ($rs -gt 0.05) { $r2 = $q | ConvertTo-Json -Depth 5 | ConvertFrom-ClipJson; $r2.start = [Math]::Round($To, 2); [void]$ps.Add($r2) }
            }
            $m.pieces = @($ps.ToArray())
            $m.cuts = @(@($m.cuts) + @([pscustomobject][ordered]@{ start = [Math]::Round($From, 2); end = [Math]::Round($To, 2); seconds = [Math]::Round($To - $From, 2); why = 'you took it out at the Editor''s desk'; kind = 'yours'; by = 'you'; words = $words; quiet = $false }) | Sort-Object { [double]$_.start })
            $saidThere = ''; if ($words) { $saidThere = ': "' + (Get-StageShort $words 90) + '"' }
            $did = "Took out $(($To - $From).ToString('0.#', $inv)) s at $(Format-MomentClock $From)$saidThere."
        }
        { $_ -in 'startEarlier', 'startLater', 'endEarlier', 'endLater' } {
            $way = if ($Action -like '*Later') { 'later' } else { 'earlier' }; $end = if ($Action -like 'start*') { 'start' } else { 'end' }
            $act = [pscustomobject]@{ Kind = $Action; Seconds = [double]$Seconds; Text = ''; Said = "$end $way by $($Seconds.ToString('0.#', $inv)) s" }
            $script:SendBackWhose = 'your change at the Editor''s desk'
            try { $ed = Edit-MomentForNote $m $u @($act) $recStart ([double]$meta.recLength) } finally { $script:SendBackWhose = '' }
            if (-not $ed.Moment) { return (& $no ("Not done: " + ((@($ed.NotDone) -join ' ')))) }
            $m = $ed.Moment; $m.notes = @(Get-StageList2 $m.notes | Where-Object { [string]$_ -notlike 'Sent back to Cut*' }); $did = (@($ed.Did) | Select-Object -First 1)
        }
        default { return (& $no "The cut list has no change called '$Action'.") }
    }
    $m = Update-MomentTotals $m
    $prob = Get-CrewCutProblem $m; if ($prob) { return (& $no "Refused by the rules: $prob. Nothing was changed.") }
    $m | Add-Member -NotePropertyName cutBy -NotePropertyValue 'you' -Force      # the cut is yours now; who picked the moment (decidedBy) stays as it was
    $own = $null; if ($meta.PSObject.Properties['seatOwn']) { $own = $meta.seatOwn }; if (-not $own) { $own = [pscustomobject]@{} }
    if (-not $own.PSObject.Properties['cut']) { $own | Add-Member -NotePropertyName cut -NotePropertyValue ([pscustomobject][ordered]@{ by = $wasBy; line = $wasLine; pieces = @($meta.moment.pieces); cuts = @($meta.moment.cuts); length = $meta.moment.length; decidedBy = [string]$meta.moment.decidedBy }) -Force }
    Update-ClipMeta $MetaFile $ClipBase @{ moment = $m; seatOwn = $own } -OnlyIfExists
    $n = @(Get-StageList2 $meta.history | Where-Object { [string]$_.key -like 'desk:editor:cut*' }).Count + 1
    Add-CrewDeskLine $MetaFile $ClipBase 'editor' "cut$n" $did "$((Get-CrewSentence $own.cut.by).TrimEnd('.')) had cut it to $([string]$own.cut.line). Now $(Get-StagePlural @($m.pieces).Count 'piece'), $([int][Math]::Round([double]$m.length)) s. The clip is made again when you hand on." 'editor'
    return [pscustomobject]@{ Ok = $true; Said = "$did Now $(Get-StagePlural @($m.pieces).Count 'piece'), $([int][Math]::Round([double]$m.length)) s. It is made again when you hand on." }
}

# ---------- the Designer's desk: who is on top, and the two faces ----------
# Who is on top when two close-ups are stacked is your choice ("reactionTop" in settings.json: the person on the left of
# the camera, or on the right). It is the same choice as in Settings; the desk only puts it where the picture is decided.
function Get-CrewTop {
    $v = ''; try { if ($script:SettingsFile -and (Test-Path -LiteralPath $script:SettingsFile)) { $v = [string](Get-Content -LiteralPath $script:SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json).reactionTop } } catch { Add-SilentError $_ }
    if ($v.Trim() -match '^r') { return 'right' }; return 'left'
}
# What the clip's notes say about its picture, for the desk: Stacked (two close-ups), Top (who it was MADE with on top),
# Faces (the two sizes, measured when it was made: picture.faces) and Line (the sizes and the split, in plain words).
function Get-CrewPicture($meta) {
    $o = [pscustomobject]@{ Stacked = $false; Top = ''; Faces = $null; Line = ''; Split = '' }
    if (-not $meta -or -not $meta.PSObject.Properties['picture'] -or -not $meta.picture) { return $o }
    $p = $meta.picture; $o.Stacked = ([string]$p.layout -eq 'two faces stacked'); if (-not $o.Stacked) { return $o }
    $o.Top = $(if ($p.PSObject.Properties['top'] -and [string]$p.top -match '^r') { 'right' } elseif ($p.PSObject.Properties['top'] -and [string]$p.top) { 'left' } else { '' })
    if ($p.PSObject.Properties['faces'] -and $p.faces) {
        $f = $p.faces; $o.Faces = $f; $ic = @(Get-StageList2 $f.inClip); $ir = @(Get-StageList2 $f.inRecording); $z = @(Get-StageList2 $f.zoom); $sp = @(Get-StageList2 $f.split)
        if ($ic.Count -ge 2) { $o.Line = "Top face $([int][Math]::Round([double]$ic[0])) px, lower face $([int][Math]::Round([double]$ic[1])) px, eye to chin: $([double]$f.apart)% apart." + $(if ($ir.Count -ge 2 -and $z.Count -ge 2) { " In the recording they are $([int][Math]::Round([double]$ir[0])) and $([int][Math]::Round([double]$ir[1])) px, so the top close-up is zoomed $(([double]$z[0]).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)) times and the lower $(([double]$z[1]).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture))." } else { '' }) }
        if ($sp.Count -ge 2) { $o.Split = "$([int]$sp[0])% top, $([int]$sp[1])% lower while nobody speaks" }
    }
    return $o
}
# You choose who is on top, at the Designer's desk. The choice is saved (settings.json, the same one Settings shows), and
# every clip of this recording that was made the other way round is marked "changed by you, not made again yet" from
# the Designer on, with a line in its history as you. Hand on makes them again. Returns Ok, Said, Clips.
function Set-CrewTop([string]$Dir, [string]$Top) {
    $Top = $(if ([string]$Top -match '^r') { 'right' } else { 'left' }); $was = Get-CrewTop; $mf = Join-Path $Dir 'clips.json'
    $raw = $null; try { if (Test-Path -LiteralPath $script:SettingsFile) { $raw = Get-Content -LiteralPath $script:SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { Add-SilentError $_ }
    if (-not $raw) { $raw = [pscustomobject]@{} }
    if ($raw.PSObject.Properties['reactionTop']) { $raw.reactionTop = $Top } else { $raw | Add-Member -NotePropertyName reactionTop -NotePropertyValue $Top }
    if ($was -ne $Top -or -not (Test-Path -LiteralPath $script:SettingsFile)) { Save-TextSafe $script:SettingsFile ($raw | ConvertTo-Json -Depth 8) }
    $changed = @()
    foreach ($e in (Get-StageList2 (Read-StageJson $mf))) {
        $pic = Get-CrewPicture $e; if (-not $pic.Stacked) { continue }
        $made = $(if ($pic.Top) { $pic.Top } else { 'left' }); $dirty = [bool]($e.PSObject.Properties['seatDirty'] -and $e.seatDirty)
        $desk = @(Get-StageList2 $e.history | Where-Object { [string]$_.key -like 'desk:*' }); $lastTop = [bool]($desk.Count -and [string]$desk[-1].key -like 'desk:designer:top*')
        if ($made -eq $Top) {
            # back to the way it was made, and nothing else of yours is waiting on it: it does not have to be made again
            if ($dirty -and $lastTop -and [string]$e.seatDirty.seat -eq 'designer' -and @($desk | Where-Object { [string]$_.at -ge [string]$e.seatDirty.at -and [string]$_.key -notlike 'desk:designer:top*' }).Count -eq 0) {
                Update-ClipMeta $mf ([string]$e.clip) @{ seatDirty = $null } -OnlyIfExists
                Add-CrewDeskLine $mf ([string]$e.clip) 'designer' 'top' "Who is on top: the person on the $Top of the camera, as it was made." 'You put it back, so it does not have to be made again.' ''
            }
            continue
        }
        if ($dirty -and $lastTop -and [string]$desk[-1].what -match "on the $Top of the camera") { continue }
        Add-CrewDeskLine $mf ([string]$e.clip) 'designer' 'top' "Who is on top: the person on the $Top of the camera." "It was made with the person on the $made of the camera on top." 'designer'
        $changed += [string]$e.clip
    }
    $word = "The person on the $Top of the camera is on top from now on"
    if ($changed.Count) { return [pscustomobject]@{ Ok = $true; Clips = $changed; Said = "$word. $(Get-StagePlural $changed.Count 'clip') of this recording $(if ($changed.Count -eq 1) { 'was' } else { 'were' }) made the other way round: changed by you, not made again yet. Press Hand on to make $(if ($changed.Count -eq 1) { 'it' } else { 'them' }) again; the version there is now is set aside first." } }
    if ($was -eq $Top) { return [pscustomobject]@{ Ok = $true; Clips = @(); Said = "$word already, and every clip of this recording was made that way." } }
    return [pscustomobject]@{ Ok = $true; Clips = @(); Said = "$word. No clip of this recording has to be made again." }
}
