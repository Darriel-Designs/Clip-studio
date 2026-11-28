# Clip Studio: what it is, and what is left before it ships

This is the working list for getting Clip Studio from "works on the owner's PC" to "anyone can install it".
It is written for whoever picks the project up on a second computer: a person, or an AI assistant.
For how the code fits together and the rules that will bite you, read `AGENTS.md` next.

## What the app is

Clip Studio turns long recordings into short vertical clips, on the creator's own Windows PC.

1. **You stream or record.** With Streamlabs Desktop, F7 saves the last 2 minutes and F8 the last 5 while live.
2. **It finds the moments.** It listens for where things get loud or the talking picks up, then an AI judges each
   one and keeps only those where something actually happens.
3. **You review.** One recording at a time: watch the moment, talk the edit through with the AI, or just make it.
4. **It makes the clip.** Vertical 9:16, camera and picture arranged shot by shot, captions, a headline cover in
   the creator's brand look, their socials at the end, dark footage brightened.
5. **You post.** Finished clips queue up with a caption and hashtags already written.

It works for gameplay, reaction videos and talking to camera: the creator says what they make on the Home tab.
Any AI can drive it: Claude, OpenAI, Gemini, or a free model on the PC, with an optional second AI as co-pilot.

It is plain Windows PowerShell 5.1 scripts with WPF windows. There is nothing to build.

## Get it running on the second PC

While the project is private you need to be signed in to GitHub as someone who has access.

1. Install Git: `winget install --id Git.Git -e`
2. Open PowerShell where you want the app to live (for example `Documents`) and copy the project down:
   `git clone https://github.com/Darriel-Designs/Clip-studio.git ClipStudio`
   A browser window asks you to sign in to GitHub the first time.
3. Run the installer from inside that folder:
   `powershell -NoProfile -ExecutionPolicy Bypass -File Install.ps1`
   It asks before each download: the video tool (about 250 MB) and the speech model (about 465 MB).
4. Open **Clip Studio** from the Start menu. On **Home**, press **Check setup**, choose your AI, and choose
   what you make. On **Brand**, design the look.
5. Run the checks: `powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1`. All must pass.

Not copied across, on purpose: settings, socials, brand look, rules, logs, and the clips themselves. Those
belong to each person and each PC. To carry the owner's own setup over, copy `settings.json`, `socials.json`,
`brand.json` and the `Feedback` folder by hand.

## What has to be fixed or proven before going public

In order. Each item says how you know it is done.

### 1. Prove it on the second PC (this is the big one)

Nothing has ever run on a machine other than the owner's. Write down everything that breaks.

- [ ] The installer finishes, both downloads work, and the shortcuts open the app.
- [ ] **Check setup** reports honestly what is missing.
- [ ] Every tab opens with **no recordings at all**. The empty states have never been seen.
- [ ] A recording that did not come from Streamlabs can be processed from Home.
- [ ] A PC with no Streamlabs: the app still opens, and says plainly that the hotkeys are off.
- [ ] A PC with no NVIDIA card: a clip is still made (slower).
- [ ] A recording that is not 1920x1080, or has no camera in the corner: the clip is still sensible.
      The camera position is read from the Streamlabs scene; with no scene there is no camera box, and layouts
      that need one ("Camera on top", "Hook cut", "Story cut") should be skipped with a plain explanation.

Done when: one full run on the second PC, from a fresh recording to a finished clip, with a list of what broke.

### 2. Click through the running app

Everything so far was checked by drawing pages to pictures and by scripted checks. Nobody has pressed every
button in the live app since the large rounds of changes.

- [ ] Home: process a recording, find highlights, delete one, check setup, send feedback, check for updates.
- [ ] Found clips: play, move the payoff, +15 s start and end, each "Who edits it" choice, Make clip, Save,
      Not a clip, Delete, and a chat that ends in a made clip.
- [ ] Library, Finished view: play, Ask for changes and Undo, chat, Edit clip, Send to CapCut, Delete.
- [ ] Editor: move a sound, fix a caption line, cut a section, make the clip again.
- [ ] Post: caption drafts appear, Redraft, Copy caption, Post with "Post for me" off, Mark posted.
- [ ] Brand: every control redraws the preview; Save; a new clip uses the look.
- [ ] AI: save seats, Test this seat for each, and one clip made with a co-pilot checking.

Done when: every box is ticked, or has an issue written up for it.

### 3. Try what has only been tested with stand-ins

- [ ] **A reaction video and a talking video.** Set "What you make" and run one of each. The AI's instructions
      were written for gameplay and only retargeted in words.
- [ ] **Captions from the mic only.** Needs a recording made with separate sound tracks (Streamlabs: Output,
      Advanced, Recording, tracks 1 to 4). Check that game characters are no longer captioned.
- [ ] **A real AI other than Claude** in the pilot seat, and one as co-pilot. The three preset addresses were
      written from memory; **Test this seat** tells you if one is wrong.
- [ ] **The camera recorded on its own.** Tested only with a stand-in camera file. Still to do with the real
      camera: install the Streamlabs Virtual Webcam, press **Set up camera recording** on Home, record a short
      stream, make a clip, and check the cut-out edges, the lip sync, and the load on the PC while live.
- [ ] **Sharing, end to end:** `Publish-Update.ps1` from one PC, **Check for updates** on the other, and
      **Send feedback** landing on the project's Issues page.

### 4. Decide before the switch to Public

- [ ] **TikTok auto-posting.** It drives a signed-in browser, which TikTok does not allow for. It is off by
      default and warns when turned on. Decide whether it stays in the public version at all.
- [ ] **The "WASTED" ending and platform logos.** The lettering font cannot be shared (it is not in the project).
      The ending's name and look, and the hand-drawn logos, lean on other companies' marks. Rename, or accept it.
- [ ] **The licence.** It is MIT now: anyone may use, change and sell it.
- [ ] **Who may publish updates.** Whoever can push to the project decides what code runs on every user's PC
      through "Check for updates". Keep that list short.

### 5. Worth doing, not blocking

- A new caption design (the current ones are plain bold letters with an outline).
- A control in Settings for the spoken language (`language` in settings.json works already).
- `Write-Log`, `Read-Meta` and the chat panel are copied between pages; they belong in `Common.ps1`.
- `Make-AiCut.ps1` and `Make-FreeCut.ps1` still save their notes directly, not through `Update-ClipMeta`.
- Remaining stock Windows controls; status lines not yet checked at their longest wording.
- `Find-Highlights.ps1` deletes a recording's old highlights when it runs again, without the Recycle Bin.
- The log file grows without limit.

## Going public

When sections 1 to 4 are done: on GitHub, **Settings**, **General**, scroll to **Danger Zone**,
**Change repository visibility**, **Public**. From then on the plain download in the README works, and the
update button and feedback box work for everyone.
