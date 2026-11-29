# Clip Studio on a Mac: setup

Written on the PC on 2026-11-29 from the code, and not yet tried on a Mac. If something here is wrong, the words on your screen are right: tell whoever gave you this folder what it said.

## Make it an app

Double-click `Make-ClipStudioApp.command` once. Clip Studio then sits in your own Applications folder (in Finder: Go, Home, Applications). Drag it to the Dock. No developer account is needed, and nothing is downloaded or installed: the app is made on your Mac, from this folder.

- Clicking it opens Clip Studio in a window of its own, with its own name in the Dock and no Terminal window.
- Closing the window, or Quit, stops Clip Studio. If it is still working on something (finding clips, making a clip), it asks first: keep working and stop when done, stop it now, or cancel.
- If you move this Clip Studio folder, double-click `Make-ClipStudioApp.command` again from its new place. The app tells you if you forget.
- Clip Studio keeps its recordings in a folder of its own: Movies > Clip Studio. Put a recording there to see it. Your other films in Movies are not touched.
- If your Mac has Apple's Command Line Tools, the app is a small program made just for Clip Studio. Without them it is a simpler one, which cannot use the logo picker on the Brand page. This file never installs anything to get there.

The first double-click of a `.command` file that came from a download may be stopped by the Mac ("cannot be opened because it is from an unidentified developer"). This may happen; it has not yet been seen on a real Mac. The way round it: right-click (or Control-click) the file, choose **Open**, then **Open** again.

Clip Studio runs on your Mac as a small program that you reach in your web browser. Nothing leaves your Mac. It is only ever open to your own computer.

## What the Mac needs

You need three things. Two are installs, and installing is your decision: this page installs nothing.

1. **PowerShell 7** (the program is called `pwsh`). Clip Studio needs version 7.4 or newer. 7.5 or newer is best. To check, open Terminal and type `pwsh --version`. If it says "command not found", you need to install it. The usual way is Homebrew: `brew install powershell`. The other way is the installer on Microsoft's PowerShell page (search for "install PowerShell on macOS").
2. **ffmpeg and ffprobe**, both, in the same folder. Clip Studio uses them to show a picture from a video, to measure how long it is, and to make clips. The usual way is Homebrew: `brew install ffmpeg` (this gives you both). Clip Studio looks in this order:
   - a folder called `tools/ffmpeg` inside the Clip Studio folder, if you put one there;
   - then wherever your Terminal finds `ffmpeg`;
   - then `/opt/homebrew/bin` and `/usr/local/bin`, where Homebrew keeps them.
   It looks for `ffprobe` only beside the `ffmpeg` it found.
3. **A browser**, only for `Start-ClipStudioWeb.command`: it opens Clip Studio in whichever browser your Mac opens web links in (your default browser; that is Safari only if you never chose another). Clip Studio has only been tested in Microsoft Edge on the PC, so if a page looks wrong, say so.

Without ffmpeg the pages still open, but anything that needs a picture, a length or a clip will say so instead of working.

## Start it

1. Put the whole Clip Studio folder somewhere on your Mac (the Desktop or Documents is fine).
2. Double-click `Start-ClipStudioWeb.command`.
3. A Terminal window opens, says it is starting, and a few seconds later Clip Studio appears in your browser.

To open it again later, double-click the same file. If Clip Studio is already running it opens the same copy. It never starts a second one.

Closing the Terminal window does **not** stop Clip Studio. To stop it, type this in Terminal: `pkill -f Serve-ClipStudio.ps1`

### If the double-click does not work

- **"cannot be opened because it is from an unidentified developer"**: right-click (or Control-click) the file, choose **Open**, then **Open** again. Once is enough. Or in Terminal: `xattr -d com.apple.quarantine Start-ClipStudioWeb.command`
- **"permission denied"**: the file lost its "can be run" mark on the way to your Mac (a zip file or a cloud folder can do this). In Terminal: `chmod +x Start-ClipStudioWeb.command`, then double-click again.
- **A window says PowerShell 7 is not on this Mac**: do step 1 under "What the Mac needs". Clip Studio looks for it in `CLIP_PWSH`, then your PATH, then `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/local/microsoft/powershell/7`, and last in a `tools/powershell-<version>` folder inside, beside or one level above the Clip Studio folder (newest first). If `pwsh` is somewhere else, set `CLIP_PWSH` to its full path before you start it.
- **The window says the server did not start**: the last lines it printed are on the screen and the whole text is in the file `clipstudio-web-start.log` in your temporary folder. Send those lines to whoever gave you this folder.

You can start it from Terminal instead, in the Clip Studio folder: `./Start-ClipStudioWeb.command`

## Where your recordings are

Clip Studio keeps its recordings in a folder of its own: **Movies > Clip Studio**. Put a recording there to see it. Your other films in Movies are not touched.

Clip Studio makes that folder, empty, the first time it opens. To use another folder, set `CLIPSTUDIO_RECORDINGS` to its path in Terminal and start Clip Studio from there with `./Start-ClipStudioWeb.command`.

**Do not point Clip Studio on the Mac at the PC's recordings folder over the network yet** (a shared folder or a network drive): the Mac copy could wipe the PC's record of which clips passed their check and which ones are posted. Use a folder on the Mac itself for now.

## Looking from another device

This is off unless Clip Studio is started with `-Lan`. Never point a proxy (Tailscale serve, a tunnel) at the remote viewer's port: a proxy connects from this PC itself, so every device behind it would look like the PC and skip the pass code and its limits.

## What does not work on a Mac, and why

Clip Studio says "Not available on this machine" in plain words where something cannot work. It does not pretend.

- **DaVinci Resolve steps.** The Resolve page and the timeline file are written for a Mac but have never been tried on one.
- **Camera recording and setting up the camera.** They need Windows and Streamlabs Desktop. These buttons are hidden.
- **Reading the player off the screen and finding faces.** The helper that does this exists only on Windows. Anything that needs it is skipped.
- **Captions.** They need an ffmpeg with the `whisper` filter placed in `tools/ffmpeg`, and the speech model in `tools/models`. A Homebrew ffmpeg alone does not give you captions.
- **The cover picture on a clip.** It needs Google Chrome or Microsoft Edge installed (Safari cannot be driven this way). Without one, the clip gets the plain headline box.
- **"Post for me".** Posting for you runs on the PC, so on a Mac it is not offered, even with Chrome installed. Post still copies the caption and opens TikTok for you to finish.
- **Brand type pairs.** Clip Studio reads the fonts in the Mac's font folders (the system's, `/Library/Fonts` and your own `Library/Fonts`, and folders inside them), and offers a pair when its fonts are there. Fonts in the old `.dfont` format are not read, and a font you install while Clip Studio is running is seen after you start it again.
- **Keeping a key safely.** It uses the Mac's Keychain. The first time, the Mac may ask you to allow it.
- **Delete to the Trash.** It goes through Finder. The first time, the Mac asks whether Terminal may control Finder. If you say No, the delete does not happen.

On this branch the PC makes the short clips and the Mac is for looking, playing, reviewing and the Library, so making clips on a Mac is the last part to be proven.

## What nobody has checked yet

This has never run on a Mac. These are the first things to watch, and each one you report helps:

- the server starts at all;
- Safari shows the pages and plays a clip (a `.mkv` recording is a format Safari cannot play);
- ffmpeg is found when you double-click (a double-click gets a shorter PATH than your Terminal);
- the double-click works without a stop from the Mac's safety checks.
