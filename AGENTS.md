# Handover for whoever builds Clip Studio next

This file is for an AI coding assistant (any of them) or a person picking up this project cold.
Read it before changing anything. `CLAUDE.md` points here.

`SHIP-CHECKLIST.md` is the working list of what is left before the app can be given to anyone: start there for what to do next.

## What this is

Clip Studio turns long recordings into short vertical clips on the creator's own Windows PC.
It finds moments, lets the creator review them, makes captioned 9:16 clips in the creator's brand look,
and queues them to post. It is plain Windows PowerShell 5.1 scripts with WPF windows. There is no build step.
Two optional Python helpers work for the understanding stage: `helpers\understand.py` hears words and names songs, and
`helpers\speakers.py` tells who is speaking when and follows the faces through a clip.

The person who owns it is a streamer, not a programmer. Everything shown on screen is written in plain
words: no file names, no tool names, no jargon. Keep it that way.

## How to check your work (do this every time)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1
```

All checks must pass. They parse every script, check every script is ASCII, and test the pure logic
(captions, hook cover, socials tag, safe saving, the AI seats against a stand-in server).
They also make one short clip: a made-up recording in the temp folder goes through the finder and the clip maker
(no AI, no speech, one layout), and the finished clip is measured: size, length, sound level, sound in step with the
picture. That part takes about 25 seconds and says SKIPPED when ffmpeg is not on the PC. It does not cover the Hook cut,
mixed clips, captions or anything the AI does.
They also understand a made-up reaction recording (talk, a "song" with a drawn player, talk) and find the reaction in it,
which takes about 12 seconds more. Hearing words and naming a song by its sound are not covered (a made-up recording has
neither), and every part that needs a tool the PC lacks says SKIPPED on its own line.
They also write made-up words into that understanding and run the finder and the clip maker once more, so that a moment
made of pieces is cut, levelled and checked for real, and they check a dozen small made-up finished clips, each with one
known fault. The whole run takes about 80 seconds. None of it listens to anything.

To see a page without opening the app (writes a PNG, touches nothing):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Clip-Home.ps1 -Preview out.png -Page home
```

Pages: `home review stages library records post brand socials resolve settings editor ai seats` (`records` is the Library tab on All clips, `library` is the same tab on Finished, the old Made clips page: the shell draws one switch for the two).

To make a test clip, copy a found clip and its `clips.json` into a scratch folder and run `Convert-Clip.ps1`
on the copy with `-SettingsOverride`. Never test on the creator's real clips: output goes next to the input.

## Rules that will bite you

1. **ASCII only in every `.ps1`.** PowerShell 5.1 reads a file without a byte-order mark as the local
   code page, so any other character breaks the script or shows as garbage. Write others as codes
   (`[char]0x2022`, `[char]::ConvertFromUtf32(0x1F480)`). The tests enforce this.
2. **Files are CRLF, UTF-8 without a byte-order mark.** When replacing text in a file, match its line endings.
3. **PowerShell 5.1, not 7.** No `&&`, `||`, ternary, `??`. `ConvertFrom-Json` returns objects, not hashtables,
   and a one-item array collapses: read lists as `@(... | ForEach-Object { $_ })`.
4. **Save shared files with `Save-TextSafe`** (Common.ps1). Several processes write `clips.json` and
   `settings.json`; a direct write can leave them half-written. `Save-ClipSettings` already uses it.
5. **Nothing fails silently.** An empty `catch` is not allowed: show the problem in plain words, or call
   `Add-SilentError $_`, which notes it in `errors.log`.
6. **One trailing comment can break a one-line statement.** Many lines here are long one-liners; a `#`
   comment added in the middle swallows the rest of the line, braces included.
7. **`[IO.File]::Replace(tmp, path, $null)` fails** in PowerShell: pass `[NullString]::Value`.
8. **Run ffmpeg with the `tools` folder as the working directory and relative paths** for subtitle files and
   overlay pictures. Absolute Windows paths need escaping ffmpeg gets wrong.
9. **Do not put `|` in an unquoted ffmpeg argument** passed through `Invoke-ClipFfmpeg`.

## How it fits together

| Part | Files |
|---|---|
| Background part: tray icon, F7/F8 hotkeys, runs steps after a stream | `ClipHotkeys.ps1`, `After-Stream.ps1` |
| The window. Each tab is a page loaded as its own module; a page exports `Enter-Page`, `Leave-Page`, `Close-Page` and sets `$script:PageContent` | `Clip-Home.ps1` (shell and Home), `Clip-Review.ps1` (Found clips), `Clip-Library.ps1` (Finished, a view of the Library tab), `Clip-Stages.ps1` (Stages: one recording as its seven stages, and one clip's history), `Post-Queue.ps1`, `Clip-Brand.ps1`, `Clip-Socials.ps1`, `Clip-Settings.glass.ps1`, `Clip-Editor.ps1`, `Clip-Ai.ps1` |
| Understanding a recording first (Reactions) | `Understand-Recording.ps1` (when a song plays, which song, who is on camera, what is said), with `helpers\understand.py` for the parts PowerShell cannot do |
| Finding moments | `Find-Highlights.ps1` nominates by loudness and speech, or for Reactions from the understanding; `Reaction-Moments.ps1` turns what was understood into moments (a Reactions clip is one), by plain rules; `Claude-Picker.ps1` has the AI judge them |
| The stages of a clip | `Stages.ps1`: the seven stages (Understand, Story, Cut, Look, Sound, Check, Post) and the record of them kept with each clip in `clips.json` (`stage`, `stages`, `history`: who decided each thing, what, why, when). Worked out from what the steps already write; written only through `Update-ClipMeta` |
| Post takes only checked clips | The rule is `Get-ClipPostGate` in `Stages.ps1`: a finished version goes on to Post only when its check passed and its moment was not held back. `Post-Rule.ps1` keeps `posted-from.json` beside the saved clips (which clip each saved file came from) so the Post page can ask the rule (`Get-PostedGate`), and saves through it (`Save-ClipToPost`). "Post it anyway" / "Save it anyway" is the creator's own yes for one version (`Set-ClipPostAnyway`, `postAnyway_<layout>`), written in the history as "you"; it holds only for the version that was checked then |
| Sending a clip back with a note | `Send-Back.ps1` (run in its own hidden process by the Stages page): the version there is now is copied, whole, into `Earlier\<date and time> before try N`; the stage does its part again WITHOUT the AI (Cut carries out plain instructions on the clip's pieces: shorter, start/end earlier or later by N seconds, drop the last sentence; Look sets a headline written as `headline: ...`; then the clip is made, levelled and checked again; Sound re-levels and re-checks; Check re-checks); the history gets a line for that stage with the next try number, as "you"; `sendBack` in clips.json marks the stages from there on "to do again" until it has run. A note the rules cannot act on is kept and said to need the AI; the AI is never called from here |
| The seats: who works each stage | `Seats.ps1` (loaded by `Stages.ps1`). Every stage has ONE seat (Labeller, Story writer, Editor, Designer, Sound, Gate, Poster) and Ops is the routing. A seat is worked by the AI, the plain rules, or the creator; Labeller, Sound and Ops are never an AI. Who sits where, "stays on this PC", "wait for me here", the creator's version of a brief, each seat's own rules and the limits of a run are the creator's own, in `Feedback\seats.json` (kept by an update, never shared; the app's briefs are in `Seats.ps1`). Each clip's entry gains `seats` (who sat in each seat and the four-part note it left the next: did, why, keep, unsure, worked out from what the steps recorded and never invented), `sendBacks`, `seatWait`, `seatDirty`, `seatOwn`. **Only the Story writer has an AI call today, and it is the judge call the app already made** (`Test-CrewStoryAi` is asked before `Invoke-MomentJudge`; the brief that call sends is unchanged). The Editor, Designer, Gate and Poster set to "The AI" are worked by the rules and say "not built yet". What a run really asked and sent is written to `seats.json` beside the recording's clips as it happens (`Add-CrewLedgerCall`). |
| Send-back by the app (Ops) | `Send-ClipBack` in `Seats.ps1` is the one door, for the app and for the creator. After a run's clips are made, `Invoke-CrewOps` takes each refused clip of the top N: a fixed table (`$script:CrewCheckSeat`) gives the failed measured check to the seat whose stage it belongs to; the seat's part is done again by the plain rules through `Send-Back.ps1` (never the AI) where the rules know how (open on the song part, end on the sentence before, level again, drop a headline that is a lyric, make it again once); anything else waits for the creator. Caps: twice per clip, never the same check to the same seat twice, one more round after a send-back of the creator's. Every version is kept in `Earlier`. |
| A seat's desk, and a seat that waits | `Seat-Desk.ps1` (loaded by `Clip-Stages.ps1`): the stage picked on the rail is drawn as its seat's desk (the brief, what it was given, what it wrote, its note). At the Story writer's desk the creator rewrites a headline, changes the order, holds back; at the Editor's desk works the cut list (`Edit-CrewCut`: put back, take out, move the ends, each held to the same rules). A seat set to "You" or "wait for me here" stops a run there (`seatWait`; the Editor and the Designer before a clip is made, the Gate before Post); "Hand on" runs `Seat-Run.ps1` (its own hidden process). `Clip-Seats.ps1` is Seats in Settings. **Trap:** `Send-Back.ps1` and `Seat-Run.ps1` have parameters; dot-sourcing a script with parameters empties the caller's variables of the same names, so `Send-Back.ps1` is loaded only through `Import-CrewSendBack`. |
| A run that waits | `Get-RunWaits` (Common.ps1; `runWaits` in settings.json: `story`, `post` or `never`, chosen in Settings). With `story` the finder stops once the moments are picked and writes `story.json` beside the clips (nothing is cut; earlier clips are untouched); `Run-Wait.ps1` reads it and records the creator's calls on it; "Do the rest for me" on the Stages tab runs `Find-Highlights.ps1 -FromCut`. `-KeepHeld <second>` cuts one moment the rules held back, after a run, as "you" (`keptOver`). With `never`, versions that passed their check go into the post queue by themselves (`Save-RecordingToPost`); nothing is ever posted by a run |
| Checking a clip | `Check-Clip.ps1`: the fixed list of checks run on every finished clip before it is shown as made |
| Making a clip | `Convert-Clip.ps1` (the clip maker: layouts, captions, cover, socials, brightening, endings), `Make-Story.ps1` (AI plans the shots for a mixed clip), `Caption-Styles.ps1`, `Hook-Cover.ps1` (the saved brand, drawing the cover, colour emoji), `Cover-Design.ps1` (the brand system and the cover templates: palette, type pairs, kits, layout, the page check), `Reaction-Layers.ps1` (what a Reactions clip carries: captions from the creator's own words, the music player bar, the written headline), `Reaction-Picture.ps1` (the picture of a Reactions clip: the faces fill the frame, and the close-up of whoever is talking cuts tighter) |
| Changing a clip | `Change-Clip.ps1` (a request in words, with undo), `Chat-Clip.ps1`, `Make-AiCut.ps1`, `Make-FreeCut.ps1`, `Get-ClipCues.ps1` |
| Posting | `Draft-Post.ps1` (caption and hashtags), `TikTok-Autopilot.ps1` (drives a browser; risky, see README) |
| Camera on its own | `Cam-Setup.ps1` (Streamlabs scene and Virtual Webcam), `Cam-Record.ps1` (the recorder) |
| Shared | `Common.ps1`: settings, safe saving, ffmpeg, speech, socials, the AI seats, content type, camera cut-out, sound level (`Set-ClipLoudness`: every clip `Convert-Clip.ps1` finishes is brought to -14 LUFS, peaks at or under -1.5 dBTP; when the gain has to follow the sound, the last of the way is made up with a limiter holding the peaks, because loudnorm alone left such clips up to 1.6 under. The whole sound is never turned down for the sake of one loud instant: an instant over the limit is held by a limiter (`Get-LoudNextGo`), and the first 0.03 s of the sound are faded in, because a sound that starts at full level makes the AAC encoder overshoot inside its first frame, by an amount that does not follow the volume: that left a Hook cut at -15.6) |
| The clip machine (round 1) | `Clip-Record.ps1`: one RECORD per clip, inside its entry in `clips.json` under `record`; the render rule (`Test-ClipMakeAllowed`), versions, the build stamp, the stages, the numbers, the Library rows and the Mac page. `Library-Page.ps1` (the Library tab), `Resolve-Tab.ps1` with `Resolve-Window.ps1` (the Resolve tab). See "The clip machine" below |
| Handing a clip to an editor | `Resolve-Timeline.ps1` (Open in DaVinci Resolve: a timeline file of the clip's pieces, cut from the recording), with `helpers\resolve_import.py` (asks a Resolve that is already open to add it) |
| Sharing | `Install.ps1`, `Check-Setup.ps1`, `Update-App.ps1`, `Send-Feedback.ps1`, `Publish-Update.ps1`, `Save-Snapshot.ps1` |

Pages talk to workers by starting a hidden PowerShell process and polling for a result file in `%TEMP%`.
Navigation between pages uses small drop files in `%TEMP%` (`clipstudio-nav.txt` and friends).

### Where things are kept

- `settings.json`, `socials.json`, `brand.json`: the creator's own. Not in the shared project.
- `Videos\Highlights\<recording>\clips.json`: one entry per found clip (title, story, payoff second, shots,
  re-hook line, caption fixes, zooms, sounds, and a map from clip time to source time).
- `Videos\Highlights\<recording>\Formatted\`: finished clips, named `<clip> <layout> <shape>.mp4`.
  Layouts: `gameplay` (camera on top), `fill` (full screen), `fit` (whole picture), `hook`, `story`, `mix`, `alt`.
- `Videos\Highlights\Posted\`: clips saved as ready to post.
- `tools\`: ffmpeg, the speech model, cached pictures. Downloaded by `Install.ps1`, never committed.
- `ClipHotkeys.log`: what happened, in plain words. `errors.log`: quiet failures.

### Understanding the recording first (Reactions)

When "What you make" is Reactions, nothing is nominated until the whole recording is understood. `Find-Highlights.ps1`
calls one function, `Get-RecordingUnderstanding` (Understand-Recording.ps1), which writes
`Highlights\<recording>\understanding.json` once per recording and reads it back after that. The file's shape is written
out at the top of `Understand-Recording.ps1`. Every fact in it says how it is known: `measured`, `read` (off the screen)
or `guessed`. What could not be found is left empty: a song title is never made up.

- **When a song plays**: by sound (music never drops for seconds on end; talk has gaps), and, when a media player is on
  screen, from the player's own clock read every ten seconds with the text reader built into Windows.
- **Which song**: the title and artist line read above the player's clock. Naming it by its sound as well (through the
  helper) is OFF unless it is turned on, because that is the one thing that sends anything off the PC (see below).
  When both are used and they disagree the title is left empty and both are kept.
- **Words**: one by one with times through `helpers\understand.py` when Python and a speech ear are on the PC, else as timed
  phrases from the app's own speech model. Words heard while a song plays are marked with it and are never trusted as the
  creator's own (`trusted: false`), unless the recording keeps the microphone on its own sound track.
- **The finder** then nominates the reaction to each song (`Get-ReactionCandidates`), and every found clip of a Reactions
  recording gets a `song` note in `clips.json` (`Get-SongForMoment`): which song, and from when to when it plays in the clip.
- **The judge** gets a brief of its own for Reactions (`Get-PickerBrief` in Claude-Picker.ps1; both routes use it): there
  the music is the subject, and a clip must show what is being reacted to.
- Without the understanding (switched off, or it failed) the finder nominates by loudness as before and the log says so.
  Gameplay recordings never go through it.

`helpers\understand.py` is the one place Python is used for making clips (`helpers\resolve_import.py` only talks to
DaVinci Resolve, see below). It is optional, it never downloads anything, and
`helpers\requirements.txt` lists what it can use. Naming a song by its sound sends a 15 second piece of the song to
Shazam, so it is OFF by default: only `"songBySound": true` in settings.json turns it on, and the setup check and the log
say in plain words which it is and what it sends.

**Who is speaking when** (two people on camera, one mixed sound track): `Get-RecordingSpeakers` (Understand-Recording.ps1)
runs `helpers\speakers.py who`, which is the method of our own reaction clipper (`talkers.py`) brought into the app. The
voice decides and the mouths only teach: stretches of talk a second and a half long are turned into voice prints by a
small speaker model that is already on the PC (NeMo TitaNet small as an .onnx file, run with onnxruntime; `"voiceModel"`
in settings.json says where it is, else `tools\models\voice\`, else one a neighbouring project keeps); the stretches
where one mouth is plainly the busy one teach which voice is whose; the line between the two voices then names every
other stretch. It is trusted only when, on stretches it did not learn from, the voice names the person with the busier
mouth far more often than chance does, with chance measured on that recording. Sound while a song plays is never named.
Every word gets `p` (person 1 is on the left of the camera picture, person 2 on the right, 0 is not told), `ph` (how it
is known: `voice`, `voice and mouth`, `mouth`) and `pc` (how sure, a rough figure); every phrase gets `speaker`,
`speakerHow`, `speakerSure`; `speakers` in the file has `told`, `why` (the result in plain words, which the Stages tab
shows), `voice` (how far the voices are trusted) and `turns`. It FAILS CLOSED: a word across two people, a line with
two voices in it, a stretch the voice is not clear about: all "not told". With the voices learned, a mouth alone names
nobody (on the trial recording the one line named wrongly was named by a mouth alone: a laugh). With no model on the
PC, or voices that cannot be trusted, a clearly moving mouth is all there is, and about half the lines stay not told.
Nothing is fetched and nothing is sent. An understanding made before this has it added without the words being heard
again (`Add-MissingSpeakers`). `"understandSpeakers": "off"` skips it. Not tried: a recording with the microphone on its
own sound track (the code then learns from the whole of that track), and three or more people (not told).

### A Reactions clip is a moment, made of pieces

When songs were found in a Reactions recording, the finder does not cut windows of time. It makes MOMENTS
(`Reaction-Moments.ps1`, `Get-ReactionMoments`). A moment has three parts, each with its times in the recording: the part
of the song that causes the reaction (`songSpan`), the reaction while it plays (`reaction`), and what is said after it
lands (`after`). It also carries the song, why it stands alone, what the viewer sees and hears in the first three seconds,
a headline, the PIECES it is made of and every stretch that was CUT with its reason, and who decided each thing
(`measured`, `the AI` or `you`). It is written per clip in `clips.json` as `moment` (with `heldBack` beside it), and the
whole list for a recording, made and held back, is in `moments.json` beside the clips.

The rules hold with the AI off and on (the AI's answer is put through them, `ConvertFrom-MomentAnswer`):

- **No song, no clip.** Talk on its own is held back with the reason. When it comes within a minute of the song it
  follows, it is kept as the close of that song's clip (`Add-MomentClose`), never made into a clip of its own.
- **A cold viewer must get it.** A line that points at talk the viewer never saw ("like you said") is cut
  (`Find-MomentBackRefs`); when nothing else is said, the moment is held back.
- **Dead talk goes, a pause that makes a point stays** (W-0477). A pause of 0.9 s or more with nothing said is cut, unless
  the sound says something is heard in it (a laugh is part of the reaction), or unless, within 1.0 s of where it ends
  (`PointWithin`), comes a laugh the ear wrote down ("haha", "lol"), a reaction word ("wow", "oh", "damn": `MomentReactionWords`)
  or the sentence the clip ends on (the payoff line): `Get-MomentPointPause`. A kept pause is written on the moment
  (`keptPauses`: its times and why) and in its notes, the finder's notes and the log. Every cut is moved to a quiet point of the
  real sound (`Set-MomentCutPoints`), and cuts that still land on sound are counted and said.
- **Length follows the moment, about 75 percent song and 25 percent his words** (W-0467, W-0468, W-0469, W-0481). There
  is no length target and no cap: the song part is about three times the talk kept (`SongShareAim` 0.75), however long that is,
  and the clip opens on the song, never on talk, with nothing before the first piece. It opens on the song's hook line
  (`Find-MomentHookLine`: a lyric line the screen showed in two places of the song, more than 20 s apart, found where it is sung in the
  words heard under the song) when that sits where the 75/25 aim puts the opening (1.7 to 4.5 times the talk before the song stops),
  else where a sung line begins, else at the start of the stretch where the song plays; `songSpan.opens` says which. The talk is kept
  to a third of the song there is (`Set-MomentTalkCap`, never under `TalkFloor` 5 s; it was `AfterMax` 20 s), the first thing said and the
  sentence the clip ends on staying whole. `SongMax` (30 s), `SongMaxAsked` (45 s), `AfterMax` (20 s), "never the bigger part" and
  "never the whole song" are gone. `TalkMax` (45 s) and `CloseMax` (15 s) are search limits, not lengths. The ONE set length left is
  the Settings number, used only when the words of the recording were not heard (nothing else says where a thought ends); it keeps
  the 75/25 aim. The clip ends where a sentence ends as the word times say.
- **Loudness is a hint, not the nominator.** A song stopping with talk after it is nominated whether loud or quiet. Words
  said over a song nominate a moment only when the microphone has its own sound track (on a mixed track they cannot be
  told from the song's at that stage, and the log says so).
- **With no AI, the plain rules tighten the talk themselves** (`Find-MomentLooseTalk`, `Set-MomentTalkCap`; never applied
  to what the AI chose). "um" goes; a filler at a sentence start goes where a cut falls anyway; a stutter and a start
  that is given up ("I was I didn't expect") go; a thought that trails off loses its last words. Then what is said
  after the song is kept to a third of the song there is, never under 5 s (it was about 20 s, `AfterMax`): the first thing said and the sentence the clip ends on stay, and
  thoughts between are kept from the end backwards while they fit. A thought is never cut inside. A cut that only takes
  out loose talk is made only when it lands on quiet; otherwise the words stay and the clip says so.
- **No version opens on talk about a song not yet heard.** The Hook cut of a Reactions clip teases with a stretch where
  the song plays and nobody talks (`Find-SongOnlyStretch`), or has no tease. The check `song-first` fails a clip whose
  first 3 seconds do not have the song, or have the creator's words before it, or that opens before the moment's first piece; it
  says how the cut opens (hook line, sung line, start of the song).
- What the plain rules cannot know (what the reaction is, a headline) is written as `not written`, never made up. With
  the words not heard at all, the clip is made the old way (the last of the song, then a set length) and says so.

**How the pieces are carried.** The found clip is still ONE stream-copied stretch, from the moment's first piece to its
last, so it keeps one clock: everything else (captions, lyric lines, the player's clock, the editor, the maps) counts in
found-clip seconds and needed no change. `Convert-Clip.ps1` reads the pieces (`Get-MomentPiecesInClip`), opens each
version on the first piece and ends it on the last, and cuts the stretches between them out of the finished version with
the same step that removes sections asked for in the editor (`Get-ClipCuts`, `Remove-ClipSections`): on whole frames, so
picture and sound are cut at the same instants, with a 0.04 s fade of the sound either side. The clip is rendered to a
side file and levelled before and after the cut, as before. The cost: a clip with cuts has its picture encoded twice.
`map_<layout>` in `clips.json` says what was kept. Gameplay clips never go through any of this.

The judge for moments has its own brief (`Get-MomentBrief`, one text for both routes, sent by `Send-JudgeRequest`). It is
given the whole understanding and the rule-made moments, and returns the same fields plus a three to six word headline.

### A check on every clip before it is shown as made

`Convert-Clip.ps1` calls `Test-FinishedClip` (`Check-Clip.ps1`) on every finished version, after the last levelling. The
result goes into `clips.json` as `check_<layout>`: pass, fail or not checked for each check, the value measured, and for
a picture fail the frame, saved beside the clip as `<clip> check <which>.jpg`. A clip that fails, or could not be
checked, is `needs a look` with its reasons: the Library (Finished) shows that on its card, and the tray tip says so. What the clip
maker put on the picture is noted first (`drawn_<layout>`), so the check knows which words to look for on the frames.

- Every check FAILS CLOSED: a missing tool or missing data is "not checked", and the clip is not passed as clean.
- The words on a clip are READ BACK off its frames (the text reader built into Windows) and held against the safe areas
  and the faces found in the same frame. They are not taken from where the clip maker meant to put them.
  The headline passes when 8 in 10 of its words of two letters or more are read back (`Get-HeadlineReadBack`): the
  reader does not read a single letter reliably (the r and b of R&B), and it drops the first words of a line set close
  under the accent rule, so a short first reading is read again from just above the headline lines it did read, set
  on a dark canvas with a margin round it (the reader drops words read tight to the crop's edge).
  A word cut off or covered is in neither reading, so it still fails.
- The song check does not trust the recording's clock alone: the stretch must also sound like music in the finished file.
- **The song is about 75 percent of the clip** (W-0468). `song-heard` passes a song share of 60 to 85 percent (half a second of give either
  way) and fails a clip outside it, saying "Too little song and too much talk" or "Too much song and too few of your words" (it used to fail
  any clip where the song was the bigger part). The band is the moment rules' own (`ShareLow`, `ShareHigh`). `song-first` also says how the cut
  opens (the hook line, a sung line, the start) and fails a clip that opens ahead of the moment's first piece (W-0481).
- **Round 3, after the re-make on a real recording.** (1) A moment opens AFTER any word of his in its opening (`Find-MomentClearStart`: none ends within
  0.25 s before the start, none starts within 1.5 s after it; a word is never longer than 1.2 s, as the ear runs a word on through the music, e.g.
  "crazy." for 22 s); where his words run over the whole song part no moment is made. `song-first` reads his words the same way. (2) A moment whose
  song share is outside 60 to 85 percent is NOT made: it is held back with the reason (`Get-MomentShareProblem`, before and again after the cuts are put
  on quiet points; moments.json heldBack and the log). (3) ONE song span: the check counts the song as the time the clock says it plays AND none of his
  words are in it, which is the finder's own number. (4) The clip ends on a sentence end: a last thing said with no full stop is left off when full
  stops were heard, and the quiet point at the end is looked for only up to the next word's start.
- **Round 3, second pass.** (1) The song card's rectangle (`drawn.artCover`, else the first-frame note `artCover_<layout>` or `artCover_hook`) is the CARD while it
  shows: text inside it is not a caption or "big words". (2) With a moment in the clip's record the check counts the song as the record's `songSpan` (the check's own
  re-reading of his words, with the lyric lines, took "there's no way, bro." for the song's and counted 100 percent against the record's 76); only a Hook tease is
  counted by the clock; `sentence-end` falls back to the record's end when its own reading finds none of his words. (3) The finder does not make a moment on a song
  it cannot hear: `Test-MomentSongHeard` (the check's own music test, on the recording's first sound track over the song part) holds it back with the reason
  (one real recording's desktop audio never reached its stream: the clock said the song played, the sound was at -46 dB).
- **The hold line is reported, not judged** (W-0470). Beside the checks, never among them, the result carries `holdLine`: what is on the
  screen at 0, 1.5 and 3 s (the words read back off the frame, the faces found, whether the song card is up). It cannot fail a clip or make
  one "need a look". The aim it reports against: about 58 percent still watching at 3 s and 50 percent at 5 s, measured later on posts.
- Words over a face (`Get-WordsOnFaceVerdict`): a caption fails only when it reaches a face's eye line (the face box's
  top plus 0.30 of its height) or lower, so it may stand over hair and forehead; a headline or the player bar fails when
  it covers 3 percent of a face. The headline fails when its recorded capitals are under 80 px.
- The song card (`song-card`, `Get-SongCardVerdict`): the card shows the title the understanding established and
  nothing else; a card on a song with no established, or a doubtful, title fails. With it a one-person Reactions clip
  runs 14 checks and a two-person one 16 (the list is at the top of Check-Clip.ps1).
- The checks that need the understanding (the song heard, the reaction shown, faces, captions on the creator's own
  words, the sentence end) run on Reactions clips only, and the result says so on any other clip.
- **Nobody has listened.** The result says so on every clip. The checks measure; they cannot hear a bad join.

### What a clip from a Reactions recording carries

`Convert-Clip.ps1` treats a found clip as a Reactions clip when `understanding.json` sits beside it, and then takes the
words on the clip from that file, never from listening to the clip afresh (`Reaction-Layers.ps1`). A clip with no
understanding beside it (gameplay) is made as it always was.

- **Captions are the creator's own words only** (`Get-CreatorWords`): every word from the microphone's own track, or on a
  mixed track every word said while no song plays. Words under the song are the song's until shown otherwise: a whole
  breath of them is captioned only when it has three telling words and not one word of the lyric lines read off the
  screen (marked `guessed`; `"captionOverSong": "off"` stops it). Nothing of the creator's own in a clip means NO
  captions, never "everything that was said". Each word is lit at its own time when the understanding has word times.
- **Captions are big and clear of the buttons**: capital letters about 80 px tall on a 1920-tall clip
  (`captionSize`: S, M or L, kept with the brand and chosen on the Brand page's More tab; a brand saved before that takes
  the size settings.json asks for), and
  nothing in the top 250 px, the bottom 400 px or right of 940 px on a 1080-wide clip (`Get-ClipSafeZone`).
- **The music player bar** (`New-SongBar`): the song's title and artist for the whole clip, a progress line on the song's
  own clock (from the player's clock in the understanding; it stands still, marked paused, while the song is stopped),
  and, only while the song plays, the lyric line being sung with the next line dim. Lyric lines are READ OFF THE SCREEN
  (`Get-LyricTimeline` in Understand-Recording.ps1 reads the lyric view twice a second; the brighter line is the one
  being sung) and kept with the clip (`lyrics` in clips.json). Nothing is fetched. No line read: no lyric shown. A song
  with no title in the understanding gets no bar: a name is never guessed. The bar is drawn in the brand: its ink is the
  glass, its paper the lettering (in the brand's own headline face), its accent the progress line (`Get-SongBarLook`).
  Its tile is the song's REAL cover, cut from the player on screen: the still, square picture above the title the
  understanding read (`Get-SongArtBox` in Reaction-Picture.ps1; where it was found is kept with the clip as `art`). No
  such picture: the tile is a drawn note. On a one-person clip the card is the short one, with no lyric rows (they would
  open upward over the chin and mouth); it waits while the headline is up where the card would stand, and steps aside
  while a caption stands in its place or the chin is down in it. In an OVER clip (below) it stands in the slot at the
  top whenever no caption is up for 2.0 s or more.
- **The song is named by 3.5 s.** When the full card is not on screen for good by 3.5 s (`Test-SlimRides`, the
  one rule the choice and the drawing both call), a slim one-row line, the title in capitals, a middle dot, the artist, rides as the last row of
  the headline: the card title's face, capitals 36 to 40 px, no cover, no bar. The headline's band reserves the height
  it really takes (`Get-SlimRoom`). It is burned in after the cover (`Add-SlimAfterCover` in Convert-Clip.ps1), so the
  cover's shade does not dim it.
- **The headline is one that was written** (`Select-ClipHeadline`): the clip's title (the AI's, or one saved in Found
  clips), else the text typed for that run. Never the first words heard, a line of the song, or a sentence cut off with
  dots. With none, nothing is burned in and the clip is marked `needsHeadline` in clips.json. This rule holds for every
  clip, gameplay too.
- **The picture is the faces** (`Reaction-Picture.ps1`), on a tall clip. Two people on camera: two close-ups stacked,
  the person on the left on top (or on the right: `"reactionTop": "right"`, chosen in Settings), each cut from the recording around where the understanding says that person sits
  (`people.seats`), joined by a soft seam, with the player bar over the seam and the words between the faces. One
  person: one close-up that fills the whole frame, edge to edge, with no soft copy and no bars (`Get-FaceLayout`,
  `OwnBand`). The music app is never in the picture: the
  bar is what shows and names the song. Where the camera picture ends is measured on frames of the clip (a straight
  edge that runs the whole height or width and stays put, `Get-CameraRegion`); no side is assumed. A close-up is never
  blown up past 1.25 times (`Get-FaceLayout`). When that cannot be done (nobody found on camera, three or more people,
  a camera box too small, a clip that is not 9:16) the camera-on-top picture is made instead and the log says why.
  `"reactionPicture": "camera"` in settings.json keeps camera-on-top by choice; there the lower picture is taken
  around the player the understanding found.
- **The close-ups follow the faces** (two people; the last part of `Reaction-Picture.ps1`). `Get-FaceTracks` has
  `helpers\speakers.py track` find each face five times a second through the found clip (the face finder that comes
  with OpenCV for Python), smoothed so a head that is merely alive does not move the picture. `Get-FollowPlan` then
  steers each close-up: the eyes about a third down its panel, the whole chin inside, and the lower chin at least
  320 px above the bottom of a 1920 frame (the platform's caption and buttons; the lower panel may end in a soft fill
  inside that zone when the person sits low in the camera picture). A close-up never leaves the camera picture, never
  crosses the line half way between the two faces, and is never blown up past 1.25 times. Without Python or OpenCV the
  faces are taken to stay where the understanding says the people sit, and the log says so.
  `"reactionFollow": "off"` keeps the still close-ups.
  One person: the full-frame close-up follows the face across and down (`Set-OnePersonPan`, `Get-OnePanPath`), eased
  and held to 360 px a second in the frame, the face kept 40 px inside the sides where the camera picture allows; a
  face that bobs to a side faster than the easing follows is still kept 24 px off it (`Get-PanSideGuarded`, steered
  by where the face really was at each look, the helper's unsmoothed finds, kept as `Rx` by `Get-FaceTracks`), within
  the same speed limit, while the camera picture has room. Its
  enlargement (the tight pick) is the loosest that lifts the chin, as seen, clear of the foot band for nine tenths of the
  clip, never past 1.25 times. While the face is followed, the slow push of `Get-PictureShots` is not drawn (the log
  still names it).
- **One person: one clip, one place for its words** (`Set-OneWordsPicture` in Convert-Clip.ps1, helpers in
  Reaction-Layers.ps1). The creator often sits low in the camera picture, and when he leans in there is no room under
  his chin at any enlargement. So a one-person clip is decided ONCE, before the render, as UNDER or OVER, and its words
  never change place inside it. `"lowChinWords"` in settings.json (on the Settings page: Over your hair or Under your chin): `above` (the
  default) or `below` (always UNDER).
  Every caption line, the headline and the card are tested at the tight pick for room under the chin, at their real
  heights (caption rows counted in the real font, `Get-CaptionRows`; the headline at 80 px capitals, the slim line
  included when it will ride). 0 or 1 without room: UNDER. 2 or more, or the headline itself without room: OVER.
  - UNDER: the words, the headline and the card under his chin, the tight pick, exactly the look before this rule.
  - OVER: every word in one slot at the top, over his hair. Captions keep ONE bottom edge for the whole clip (B: at
    most 480 px, and never lower than his eye line less 20 px, `Get-OneSlotBottom`); a second row grows upward and
    nothing rises above 250 px (a line is set smaller if it would). The picture is ONE enlargement for the whole clip,
    the looser of 1.00 and what fills the frame (`Get-OneOverPan`), with the top of his face box aimed 30 px under B
    (lower still while the headline is up); where the camera picture's edge stops that, he stands higher. The headline
    stands in the slot, in a band from 250 px to his face box less 30 px and never taller than 320 px, so it sits high.
  - What was decided is kept with the clip: `wordsKind`, `slotBottom`, `noRoom` in `drawn_<layout>`, and said in the log.
- **Who the picture goes to.** From the understanding (`speakers.turns`), when it worked out who speaks: the speaker's
  close-up eases to its tightest and its panel takes a larger share of the frame (the lower panel slides: down while
  the top person speaks, up while it speaks itself), the listener's eases wider (`Get-SpeakerStates`: a turn under a
  second moves nothing, and nothing changes twice within 2.5 s). The player bar and the words stay where they are.
  When the understanding does not tell who speaks, the old measure is used: for each of the creator's own caption
  lines the mouth area of each face is measured for movement (`Measure-ReactionPicture`), and a line is given to a
  person only when that mouth clearly moved, the other did not, and it was not the whole head (`Get-SpeakerTurns`).
  Anything else is left untold. A cut to ONE person filling the frame needs the picture blown up past 1.25 times, so
  it is OFF unless `"reactionSpeakerCut": "full"` is in settings.json (no control on any page). It was rendered once on
  the trial: the cut happens, held 3 s or more, but the player bar and the words stay where the two-panel picture has
  them, so in a full-frame shot of the top person they lie across the mouth and chin. NOT fit to switch on until the
  bar and the words move with the cut.
  What was done is kept with the clip as `picture` (`speakerHow`, `turns`, `follow`). The clip opens up to a second
  later when the very first frame hides a face and a later one does not (`Get-OpeningShift`); the Hook cut gets the
  same check on the frame it really opens on. One person on camera: as before, a slow push that is cut again every 8
  to 14 seconds (`Get-PictureShots`); that picture does not follow the face yet.
- **Captions say who speaks.** A caption line never holds two people's words, and on a line whose speaker is known
  the word being said lights up in that person's colour: person 1 in the brand's accent, person 2 in its companion
  (`Get-SpeakerColours`, `Set-CueSpeakerColours`; the colour rides on the line as `Lit`, and as `Tint` for a caption
  look that lights no word, and `New-AssFile` writes it). In a clip where somebody is known, a line that is not told
  lights up in plain white, so it cannot be taken for anybody's. `"captionSpeakerColours": "off"` turns it off.
- **Swears are starred and muted** (his rule for his own pages). In the captions and the headline the first vowel of a
  swear's root becomes a star (f*cking, sh*t, b*tch; `ConvertTo-StarredSwears` in Caption-Styles.ps1), so the word
  keeps its length, timing and colour; in the headline it is starred after the punch markup is read. A swear he says
  is also silent in the sound for that word (`Get-SwearSpans`, `Get-SwearMuteFilter`): its own start to end, 20 ms
  fades outside it, no tone, the song under it silent too, done last on the finished file after its final levelling
  (`Add-SwearMute` in Convert-Clip.ps1; the levelling reacts to a silent spot). The captions are only his words, so a swear sung in the
  song is not touched. `"starSwears": false` in settings.json turns both off.
- **The headline has a band of its own** on these clips. A cover template sets its headline low in the picture, which
  is where the lower face and the bar are, so the clip maker hands the cover a band (`Slot`: under the upper chin, above
  the bar) and the template draws itself inside it (`Get-CoverLayer`): smaller label, the shade only in the band and fading out
  at its foot, over 16 px under his chin and over 40 px in the OVER slot (where it also rises from above the slot's
  top, as there is no face there), the
  masthead's strip on the headline, the keyline's frame round the band. While the headline is up the caption lines and
  the lyric line wait. A text with no headline in it (empty, or only a series and a number) draws NO cover at all.
  In a band the headline keeps capitals of at least 80 px (`CoverSlotMinCaps`), in at most two lines: the accent rule is
  made thinner, then dropped, before the letters get smaller; a smaller one is said in the log, and the `headline`
  check fails it.

### The clip machine: one record per clip (round 1)

His words (11-27): a clip is a saved RECORD first, nothing finished is rebuilt without his word, the app has a Library of every
clip and a Resolve tab. `Clip-Record.ps1` holds all of it; nothing else writes a record.

- **The record** lives inside the clip's own entry in `clips.json`, under `record`, so there is one truth. It holds only what the
  entry did not: the source by identity (recording and found clip: name, size, time), fps and audio offset (each `measured` or
  `not measured`), the profile, `options` (Director-style effects turned on for THIS clip, W-0535; empty means none), the stage
  and every change of it (`stages`: when, by, why, his word), `versions` (each finished file and his notes against it), `built`
  (the build stamp of every make: file, layout, size, record rev, the app's VERSION, the found clip, the settings SHA1, his word),
  `numbers` (likes, saves, shares, views, typed in) and `notFilled` (what could not be filled, in plain words). Pieces, why this
  moment, layout, graphics and mix stay in their own fields; `Get-ClipRecord` shows the whole view and names each part's field.
  The schema is written out at the top of `Clip-Record.ps1`. Every write goes through `Update-ClipMeta` under one lock and adds 1 to `rev`.
- **Stages**, set only by the record's functions, never guessed: found, designed (pieces and a written headline), built (a version
  was made), his notes, approved and rendered (each only with `hisWord`: a W-number or his quote), posted. A clip that had no
  record gets one FROM DISK (`Add-MissingClipRecords`, run by the Library on entry): posted, built, designed or found from what is
  there; never approved or rendered, and `notFilled` says so.
- **The render rule** (`Convert-Clip.ps1`, its `-HisWord`): a make reads the record. No record, no make: one sentence, exit 2,
  nothing written. Approved, rendered or posted without `-HisWord`: refused the same way. With it, the make is a NEW VERSION:
  every file it writes into Formatted carries ` v<N>` before the extension (`Get-ClipNextVersion`), so no earlier file is opened
  for writing. Below approved a make is exactly as before (round 5's clip 04 and the two-person clip were re-made byte-identical).
  The finder gives every clip it writes a record before anything is made (`New-ClipRecord`); so does `Make-AiCut.ps1`, which
  also refuses to replace an approved AI cut. The check, the Library's Finished view and the post queue read ` v<N>` names. Trap: the layout-keyed
  fields (`check_<layout>`, `drawn_`, `map_`, `level_`) belong to the newest version of that layout.
- **The Library tab** (`Library-Page.ps1`, tag `records`): one row per record across every recording, newest change first, filter
  by stage and by recording, the numbers typed in place (`Set-ClipRecordNumbers` refuses anything but whole numbers 0 or more),
  and a finished clip plays in the page's own player. Finished, the other view of the same tab, is unchanged (it is one card per finished FILE).
- **The Resolve tab** (`Resolve-Tab.ps1`, `Resolve-Window.ps1`, tag `resolve`): pressed, it finds Resolve's main window (process
  `Resolve`), fits it to the page area under the app's tab bar in screen pixels, and brings it to the front; it fits it again when
  the app window moves or changes size; leaving the tab brings the app back. Not open: one line, "DaVinci Resolve is not open."
  It never starts, closes or sends anything to Resolve. `CLIPSTUDIO_RESOLVE_MATCH` (a window title) is for the tests' stand-in
  window only. Measured on a stand-in at 100 percent scale: 0 px off on every side; other scales and a second monitor not measured.
- **The Mac page** (`Export-LibraryPage`): one self-contained `index.html` (data inline, no outside file, no path, nothing from
  settings) in a `Library page` folder beside the Highlights folder, written again after every record write. Serving it to the
  Mac is not built (it would open a port).
- The window is 1452 px wide (was 1276) so the tabs fit beside the wordmark (nine since Made clips became the Finished view of the Library). The Library is ONE tab with a switch above the page: All clips (page key `records`, Library-Page.ps1) and Finished (page key `library`, Clip-Library.ps1). Each page stays its own module; the shell lights the Library tab for both, draws the switch once, remembers the last view in a note in the temp folder (clipstudio-libview.txt), and puts the green not-watched dot on the Library tab. Show-Page records shows All clips, Show-Page library shows Finished, and the nav drop file takes either key.

### The clip machine, round 2: the record as a Resolve timeline

`Resolve-Build.ps1` (with `helpers\resolve_import.py`) turns a clip's record into a Resolve timeline he can open and change. Nothing is
rendered; Resolve is never started, closed or saved by the app.
- **One plan, two writers.** `Get-ClipTimelinePlan` reads the record and returns the plan: one project per recording, one timeline per
  version ("<title> v<N>", never overwritten), 1080x1920 at the recording's rate, "scale full frame with crop", and its tracks: V1 the
  pieces on the ORIGINAL recording at their true in/out (whole frames, handles kept; the found clip when the recording is gone, and the
  plan says so); V2/V3 named lanes for the headline and the song card; a top lane for the house finish (R4, `Resolve-Finish.ps1`: "House finish (to come)"
  until `Finish\house-finish.drx` is there; then the script way applies that grade to the NEW timeline only, on by default, switchable per clip and
  per node; see `Finish\README.txt`); A1 the sound at the record's
  level with every swear he says as volume points at the word's own times; S1 the captions as Resolve subtitles (an .srt + FCPXML
  captions, swears starred; the clip maker's caption look does not carry over). `Write-ClipTimelineFcpxml` writes it as a file;
  `resolve_import.py --build` builds it in an OPEN Resolve. The script way cannot set keyframes or volume points: it puts the first value
  and a marker ("Framing moves", red "MUTE"); the file way has them.
- **Framing in Resolve's units.** `$script:ResolveUnits` holds LOKI's measured numbers (Resolve 21.2, 1080x1920, 3840x2160 source): base
  fill x0.8889; Zoom x0.8889; Pan px = Pan x 3.1605 for 16:9; Tilt in output px, +up; anchor the frame centre. A piece that needs anything not
  measured (rotation, flip, other sizes) is "not mapped (not measured)", never guessed.
- **The movement is kept.** `Convert-Clip.ps1` writes `motion_<layout>` in the clip's entry (facts only; no output byte changes): the one-person
  pan path's own key points, the two-person follow plan and speaker leans per panel, or the still push. The plan turns them into keyframes.
  Measured against the finished frames: the two-person clip within 1 px; clip 04 within 3 px except 7 to 26 px sideways in the fast pans
  after cuts (cause not measured).
- **Notes back.** `Import-ClipTimelineNotes` reads the newest timeline's markers (his, not the plan's own) into the record's notes with the
  frame and the version (`record.timelines[]`); pressing it twice adds nothing twice.
- **In the Library, under Finished > More:** "Open in Resolve" builds the timeline (the script way when Resolve is open and lets scripts in,
  else the file, with how to import it); "Bring my notes in". Both run in a hidden process and say a working line at once.
- **His live check** (never done by a seat): open Resolve Studio, Preferences > System > General > External scripting: Local; press Open in
  Resolve on clip 04; look at the framing against the finished clip, the subtitles, and the MUTE markers; add a marker; press Bring my notes in.

### Open in DaVinci Resolve

The Finished view of the Library has "Open in Resolve". `New-ResolveTimeline` (Resolve-Timeline.ps1) writes `<clip>.fcpxml` beside the clip
(FCPXML 1.9, which Resolve's own import reads): every piece the clip shows is its own timeline clip on THE RECORDING, at
the moment's own times rounded to whole frames, so there is footage either side of every cut; each piece carries a note
of what it is and why the stretch before it was cut; the finished clip lies on a second track, picture only, as the
reference. With the recording gone the pieces point at the found clip. What the app draws or does to the sound does NOT
go across (captions, the player bar, the headline, the close-ups, zooms, fades, the levelling): the file's header and the
button's tip say so. Resolve is never started, closed or changed. When it is open, `helpers\resolve_import.py` (run by the
Python that comes with Resolve 21.1 and later) asks it to add the timeline to the open project; when it is not, the file
is shown and the page says how to import it by hand. **The live import has not been seen working**: only the file was
made and read back. In the free Resolve other apps are not let in, so there it is always the by-hand way.

The checks added after step 11 are in `Tests\Run-Tests.Part2.ps1`, which `Run-Tests.ps1` runs near its end; who is
speaking and the picture that follows it are checked in `Tests\Speaker-Tests.ps1` (made-up words, voices and faces: no
voice model is used and nothing is listened to; the part that runs the helper says SKIPPED without Python and numpy).

### The camera recorded on its own

Streamlabs bakes the camera into the stream picture, so by default a clip can only move it as a box.
With `camRecord` on in settings, `Cam-Record.ps1` records the camera as its own file while Streamlabs records
(started by `ClipHotkeys.ps1`, stops by itself). The files are in `Videos\Camera` and keep real clock times.

A capture device such as a Cam Link can be read by only one program, and Streamlabs has it. So the recorder
reads Streamlabs' own Virtual Webcam, which `Cam-Setup.ps1` points at a scene called "Clip Studio camera":
the camera, full picture, over plain green. The Virtual Webcam has to be installed once from inside Streamlabs.

When a clip is made, `Get-ClipCam` (Common.ps1) finds the camera file that was running at that clock time,
fine-tunes the position by matching the sound of the voice (`Find-AudioLag`), samples the green (`Get-CamKey`),
and keeps the answer in the clip's notes as `camSync`. `Convert-Clip.ps1` then treats "camera on top" as
"the creator cut out over the full picture": `Get-CamCutout` builds the green removal and the placement, which
comes from the brand pack (`camPlace`: band, left, centre, right; `camSize`: S, M, L).

The green removal is ffmpeg's plain chroma key. A neural keyer (CorridorKey, open source) would give cleaner
hair and edges; the place to swap it in is `Get-CamCutout`.

### The AI seats

Any AI can drive the app. `settings.json` holds `ai.pilot`, `ai.copilot` and `ai.copilotRole`
(`backup` or `check`). A seat is `claude-login` (the Claude tool signed in on the PC), `anthropic`
(API key) or `other` (any service with a chat-completions address: OpenAI, Gemini, Ollama and so on).

Every AI feature starts with `$key = Get-AnthropicKey`:
- a real key: call Anthropic directly;
- `'gateway'`: send the request through `Invoke-AiMessages` (Common.ps1), which handles both seats;
- nothing: use the Claude tool with the feature's own file-based request.

`Make-FreeCut.ps1` only knows the Claude tool so far (it needs an AI that can work in a folder of files).

## How the creator wants things done

- Work back from what the viewer sees. A profile page shows frame one of each video cropped to the middle 3:4;
  the feed gives one second. Text stays clear of TikTok's own buttons and caption.
- One blue button per page: the next thing to do. No stock Windows controls.
- Never caption what the picture already captions. No stock lines such as "wait for it".
- Say plainly what was tested and what was not. A render or a script check is not a click-through.
- Commit after each round of changes so it can be rolled back on its own. `Publish-Update.ps1` does the
  checks, the version number, the commit and the push in one go.

## Open work

Roughly in order of value.

1. **Prove it on a second PC.** The shared files were copied to an empty folder on the owner's PC, the installer
   run and every page opened without error, but that copy still saw the owner's Windows, Streamlabs and videos.
   A real second machine has not been tried. Expect trouble where there is no Streamlabs, no camera box, or a
   picture that is not 16:9.
2. **Untested on real material:** mic-only captions (needs a recording with separate sound tracks), reaction and
   talking videos, any AI service other than Claude, publishing and updating through a real shared project.
3. **Nobody has clicked through the running app end to end** since the big rounds of changes. Renders and
   scripted checks only.
4. **Shared helpers.** `Write-Log`, `Read-Meta` and the chat panel are copied between pages.
5. (Done: `Make-AiCut.ps1` and `Make-FreeCut.ps1` write their notes through `Update-ClipMeta`; the free hand and
   `Convert-Vertical.ps1` level and check what they make through `Complete-MadeClip` in Common.ps1. The free hand's
   path has not been run since: it needs the AI.)
6. A new caption design. A page in Settings for the language (`language` in settings.json works, with no control yet).
7. The remaining stock controls, and status lines that have not been checked at their longest wording.

Done and worth knowing about: AI free hand runs only allowed operations (`Test-FfmpegStepSafe`); TikTok
auto-posting is off unless switched on (`autoPost` in postqueue.json); clip notes are changed through
`Update-ClipMeta`, one writer at a time.