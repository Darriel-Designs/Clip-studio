# Clip Studio

Turns long recordings into short vertical clips, on your own PC.

You stream or record. Clip Studio finds the moments worth keeping, cuts them, adds captions,
a headline in your own look, and your socials, and lines them up ready to post.
It works for gameplay, reaction videos, talking to camera, and anything else: you tell it what you make.

Windows 10 or 11. Free and open source (MIT licence).

## What it does

- **Finds the moments.** Listens for when things get loud or the talking picks up, then your AI judges
  each one and keeps only the ones where something actually happens.
- **Makes the clip.** Vertical 9:16, your camera and the picture arranged shot by shot, captions burned in,
  dark footage brightened.
- **Your brand.** One page to design the headline cover every clip opens with. It is shown the way a
  viewer meets it: on a phone in the feed, and on your profile page next to your other videos.
- **Move yourself around.** With a green screen, it can record your camera on its own and place you anywhere
  over the picture at any size, instead of in a fixed box. (Needs Streamlabs Desktop and its Virtual Webcam.)
- **You stay in charge.** Review each moment, chat with Claude about the edit, ask for changes in your own
  words, or open the built-in editor.
- **Hotkeys while live** (with Streamlabs Desktop): F7 saves the last 2 minutes, F8 the last 5.

## Set it up

1. Download this project (green **Code** button, **Download ZIP**) and unzip it somewhere you will keep it,
   for example `Documents\ClipStudio`.
2. In that folder, right-click `Install.ps1` and choose **Run with PowerShell**. It asks before each
   download (the video tool, about 260 MB, and the speech model, about 465 MB) and adds the shortcuts.
3. Open **Clip Studio** from the Start menu.
4. On **Home**: connect Claude, and choose what you make. On **Brand**: design your look.

**Check setup** on the Home tab tells you at any time what is ready and what is missing.

### What you need

| | Needed for |
|---|---|
| Windows 10 or 11 | everything |
| An AI: Claude, OpenAI, Gemini, or a free model on your PC | judging moments, headlines, chat. Without one, moments are picked by loudness and speech only. |
| Microsoft Edge (comes with Windows) | drawing the headline cover and colour emoji |
| Streamlabs Desktop | the live hotkeys and the automatic step after each stream. Recordings from anything else can still be processed from Home. |
| An NVIDIA graphics card | faster clip making. Without one it still works, more slowly. |

## Choose your AI

Clip Studio has two seats, set from **Choose the pilot and co-pilot** on the Home tab.

- **Pilot** does the work: judges moments, plans the edit, writes headlines, chats with you.
- **Co-pilot** is optional and meant to be a different AI. It either steps in when the pilot fails, or checks the pilot's work.

Either seat can be Claude (through its login on your PC, or an API key), OpenAI, Google Gemini, a free model
running on your own PC, or any service that speaks the same format. The model must be able to look at pictures.
One feature still needs Claude: AI free hand.

## Send feedback

Type it into the box on the **Home** tab and press **Send feedback**. Your browser opens a report,
already filled in; press Submit there. Everyone's reports land in one place: this project's
**Issues** page. You need a free GitHub account.

## Get updates

Press **Check for updates** on the **Home** tab. Your clips, settings, look and rules are kept, and the
version you had is saved so you can go back.

## Make changes and share them

Clip Studio is plain PowerShell scripts; there is nothing to build.

- Run the checks after any change: `powershell -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1`
- See `CONTRIBUTING.md` for how to send a change.

## Things to know before you use it

- **Your recordings never leave your PC** except what you choose to send to Claude for judging:
  a transcript and a few still frames of each candidate moment.
- **Posting to TikTok for you** works by driving a signed-in browser window. That is against how
  TikTok expects to be used and could put an account at risk. It is off unless you use it; posting by
  hand is always available.
- **The "WASTED" ending** needs a lettering font that cannot be shared here. Without your own font file in
  `tools\fonts` it uses a plain one.
- **Platform logos** in the socials tag are simple hand-drawn likenesses, not official artwork.
- The video tool this downloads (ffmpeg) is under the GPL; the speech model (Whisper) is under the MIT licence.

## Licence

MIT. See `LICENSE`.
