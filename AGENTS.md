# Handover for whoever builds Clip Studio next

This file is for an AI coding assistant (any of them) or a person picking up this project cold.
Read it before changing anything. `CLAUDE.md` points here.

`SHIP-CHECKLIST.md` is the working list of what is left before the app can be given to anyone: start there for what to do next.

## What this is

Clip Studio turns long recordings into short vertical clips on the creator's own Windows PC.
It finds moments, lets the creator review them, makes captioned 9:16 clips in the creator's brand look,
and queues them to post. It is plain Windows PowerShell 5.1 scripts with WPF windows. There is no build step.
One optional Python helper (`helpers\understand.py`) hears words and names songs for the understanding stage.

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

To see a page without opening the app (writes a PNG, touches nothing):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Clip-Home.ps1 -Preview out.png -Page home
```

Pages: `home review library post brand socials settings editor ai`.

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
| The window. Each tab is a page loaded as its own module; a page exports `Enter-Page`, `Leave-Page`, `Close-Page` and sets `$script:PageContent` | `Clip-Home.ps1` (shell and Home), `Clip-Review.ps1` (Found clips), `Clip-Library.ps1` (Made clips), `Post-Queue.ps1`, `Clip-Brand.ps1`, `Clip-Socials.ps1`, `Clip-Settings.glass.ps1`, `Clip-Editor.ps1`, `Clip-Ai.ps1` |
| Understanding a recording first (Reactions) | `Understand-Recording.ps1` (when a song plays, which song, who is on camera, what is said), with `helpers\understand.py` for the parts PowerShell cannot do |
| Finding moments | `Find-Highlights.ps1` nominates by loudness and speech, or for Reactions from the understanding; `Claude-Picker.ps1` has the AI judge them |
| Making a clip | `Convert-Clip.ps1` (the clip maker: layouts, captions, cover, socials, brightening, endings), `Make-Story.ps1` (AI plans the shots for a mixed clip), `Caption-Styles.ps1`, `Hook-Cover.ps1` (the saved brand, drawing the cover, colour emoji), `Cover-Design.ps1` (the brand system and the cover templates: palette, type pairs, kits, layout, the page check), `Reaction-Layers.ps1` (what a Reactions clip carries: captions from the creator's own words, the music player bar, the written headline) |
| Changing a clip | `Change-Clip.ps1` (a request in words, with undo), `Chat-Clip.ps1`, `Make-AiCut.ps1`, `Make-FreeCut.ps1`, `Get-ClipCues.ps1` |
| Posting | `Draft-Post.ps1` (caption and hashtags), `TikTok-Autopilot.ps1` (drives a browser; risky, see README) |
| Camera on its own | `Cam-Setup.ps1` (Streamlabs scene and Virtual Webcam), `Cam-Record.ps1` (the recorder) |
| Shared | `Common.ps1`: settings, safe saving, ffmpeg, speech, socials, the AI seats, content type, camera cut-out, sound level (`Set-ClipLoudness`: every clip `Convert-Clip.ps1` finishes is brought to -14 LUFS, peaks at or under -1.5 dBTP) |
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

`helpers\understand.py` is the one place Python is used. It is optional, it never downloads anything, and
`helpers\requirements.txt` lists what it can use. Naming a song by its sound sends a 15 second piece of the song to
Shazam, so it is OFF by default: only `"songBySound": true` in settings.json turns it on, and the setup check and the log
say in plain words which it is and what it sends. Not built yet: who is speaking when (the file says so).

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
  (`"captionSize": "S"`, `"M"` or `"L"` in brand.json or settings.json; the Brand page has no control for it yet), and
  nothing in the top 250 px, the bottom 400 px or right of 940 px on a 1080-wide clip (`Get-ClipSafeZone`).
- **The music player bar** (`New-SongBar`): the song's title and artist for the whole clip, a progress line on the song's
  own clock (from the player's clock in the understanding; it stands still, marked paused, while the song is stopped),
  and, only while the song plays, the lyric line being sung with the next line dim. Lyric lines are READ OFF THE SCREEN
  (`Get-LyricTimeline` in Understand-Recording.ps1 reads the lyric view twice a second; the brighter line is the one
  being sung) and kept with the clip (`lyrics` in clips.json). Nothing is fetched. No line read: no lyric shown. A song
  with no title in the understanding gets no bar: a name is never guessed.
- **The headline is one that was written** (`Select-ClipHeadline`): the clip's title (the AI's, or one saved in Found
  clips), else the text typed for that run. Never the first words heard, a line of the song, or a sentence cut off with
  dots. With none, nothing is burned in and the clip is marked `needsHeadline` in clips.json. This rule holds for every
  clip, gameplay too.
- **The lower picture** of the camera-on-top layouts is taken around the player the understanding found, not the
  middle of the frame, so the clip shows what is being reacted to.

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
5. **`Make-AiCut.ps1` and `Make-FreeCut.ps1`** still write their notes directly instead of through `Update-ClipMeta`.
6. A new caption design. A page in Settings for the language (`language` in settings.json works, with no control yet).
7. The remaining stock controls, and status lines that have not been checked at their longest wording.

Done and worth knowing about: AI free hand runs only allowed operations (`Test-FfmpegStepSafe`); TikTok
auto-posting is off unless switched on (`autoPost` in postqueue.json); clip notes are changed through
`Update-ClipMeta`, one writer at a time.