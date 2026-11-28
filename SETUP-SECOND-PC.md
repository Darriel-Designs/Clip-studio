# Set up Clip Studio on a second PC

About 15 minutes, most of it downloads. You need Windows 10 or 11 and the GitHub account that owns the project
(it is private, so GitHub will ask you to sign in).

Run each command in **PowerShell** (press Start, type `powershell`, press Enter).

## 1. Install Git

```powershell
winget install --id Git.Git -e
```

Close PowerShell and open it again afterwards, so it can find Git.

## 2. Copy the project down

This puts it in `Documents\ClipStudio`. Pick another place if you like, but keep it somewhere permanent:
the shortcuts point at this folder.

```powershell
cd $HOME\Documents
```

```powershell
git clone https://github.com/Darriel-Designs/Clip-studio.git ClipStudio
```

A GitHub sign-in opens the first time (a small window or a browser page). Sign in and approve.

## 3. Run the installer

```powershell
cd $HOME\Documents\ClipStudio
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Install.ps1
```

It asks before each step. Answer `y` to all three:

| It asks about | Size | Without it |
|---|---|---|
| The video tool (ffmpeg) | about 250 MB | no clips can be made |
| The speech model | about 465 MB | no captions, and moments are found by loudness only |
| Start menu and Startup shortcuts | none | you open the app by running `Clip-Home.ps1` by hand |

At the end it prints what is ready and what is missing on this PC.

## 4. Open it and finish setting up

Open **Clip Studio** from the Start menu.

1. **Home, Check setup.** Fix anything marked "fix" under "Needed".
2. **Home, Choose the pilot and co-pilot.** Pick the AI. If Claude is installed and signed in on this PC,
   "Claude login" works with no key. Press **Test this seat**.
3. **Home, What you make.** Gameplay, Reactions, Talking or Other, and the game or topic.
4. **Brand.** Design the headline cover, then **Save this look**.
5. **My socials.** Your handles.

## 5. Check it works

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1
```

The last line should say every check passed.

Then the real test: on **Home**, select a recording and press **Process stream**. When it finishes, the
moments are under **Found clips** and the finished clips in the **Library**, under **Finished**.

## Optional: bring your own setup over from the first PC

Settings, handles, brand look and rules are never uploaded. To carry them across, copy these from the first
PC's `StreamClipHotkeys` folder into `Documents\ClipStudio` on this one (USB stick, cloud drive, anything):

- `settings.json`
- `socials.json`
- `brand.json`
- the `Feedback` folder

Then on **Settings**, press **Detect from Streamlabs**: the camera position saved in `settings.json` belongs
to the first PC's Streamlabs scene and may be wrong here.

## For the hotkeys and the automatic step after a stream

These need **Streamlabs Desktop** on this PC, recording to the Videos folder. For captions of your voice only,
set Streamlabs to record separate sound tracks: Settings, Output, set Mode to Advanced, Recording, tick tracks
1 to 4, with your mic on track 2 and the game on track 3. Without that, captions cover everyone who talks.

## Getting later changes

On this PC, **Home, Check for updates**. Or in PowerShell, inside the folder:

```powershell
git pull
```

## If you are handing this PC to an AI assistant

Open the `ClipStudio` folder with it and say:

> Read AGENTS.md and SHIP-CHECKLIST.md. This is the second PC. Work through section 1 of the checklist:
> get Clip Studio running here from a fresh recording to a finished clip, and write down everything that
> breaks, with the fix for each. Run Tests\Run-Tests.ps1 after every change. Do not publish anything
> without asking me.

## If something goes wrong

| What you see | What to do |
|---|---|
| `git` is not recognised | Close PowerShell and open it again. If it still fails, run step 1 again. |
| `Repository not found` when cloning | You are not signed in as the account that owns the project. Sign in at github.com in your browser as that account, then run the clone again. |
| "running scripts is disabled" | Use the full command shown above, including `-ExecutionPolicy Bypass`. |
| A download fails in the installer | Run `Install.ps1` again. It skips what is already there. |
| The app opens but F7 and F8 do nothing | The background part is not running. Restart the PC, or run `ClipHotkeys.ps1`. It needs Streamlabs Desktop. |
| Clips have a plain headline box, emoji in black and white | Microsoft Edge is missing. It normally comes with Windows. |
| Anything else | **Home, Send feedback**, or look at `ClipHotkeys.log` and `errors.log` in the folder. |
