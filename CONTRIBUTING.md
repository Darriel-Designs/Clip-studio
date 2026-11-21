# Contributing to Clip Studio

Thank you for helping. There are two ways.

## Tell us what is wrong or missing

Use **Send feedback** on the Home tab, or open an issue on this project's Issues page.
Say what you did, what you expected, and what happened. A screenshot helps.

## Send a change

1. Fork the project and make your change.
2. Keep to the house rules below.
3. Run the checks: `powershell -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1`. All must pass.
4. Open a pull request that says what the change does for someone using the app.

### House rules

**Code**
- Scripts are plain ASCII. Windows PowerShell 5.1 misreads anything else. Write other characters as codes.
- Nothing fails silently. Show it in plain words, or note it with `Add-SilentError`.
- Save shared files (`clips.json`, settings) with `Save-TextSafe`, never by writing the file directly.
- Shared helpers live in `Common.ps1`. Do not copy them into pages.
- Add a check to `Tests\Run-Tests.ps1` for anything that can be checked without making a clip.

**Look**
- One blue button per page: the next thing the person should do.
- No stock Windows controls. Every status message must fit its space at its longest wording.
- Words on screen are plain: no file names, no tool names, no jargon.

**Clips**
- All text stays where TikTok does not cover it and inside the middle 3:4 a profile page shows.
- Never caption what the picture already captions. No stock lines.

### The person who publishes updates

`Publish-Update.ps1 -Note "what changed"` runs the checks, raises the version, and sends the change to the
shared project, where every copy of the app picks it up through **Check for updates**.
