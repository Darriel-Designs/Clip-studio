#!/bin/zsh
# Opens Clip Studio on a Mac: double-click this file. It does the same job as Start-ClipStudioWeb.ps1 does on Windows, with nothing installed by it:
# it finds PowerShell 7 (pwsh), starts the web server (Serve-ClipStudio.ps1) in the background if it is not running yet, waits for its address, and opens that
# address in your default browser. If Clip Studio is already running it opens that same address and starts nothing (one copy only).
# Closing this Terminal window does NOT stop the server, as on Windows: it keeps running until you stop it (the last lines this file prints say how).
#   Start-ClipStudioWeb.command [page]        page is optional, for example "library"
# Steps for a first start are in SETUP-MAC.md beside this file. UNTESTED on a Mac (written on the PC, 11-29; zsh -n has not been run on it).
# LF line endings only (a CR in the first line breaks the shebang): keep it that way. ASCII-only source.

# A file started by a double-click gets a short PATH. Add the folders Homebrew puts programs in, so pwsh and ffmpeg are found.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

HERE="${0:A:h}"
cd "$HERE" || { print "Clip Studio: cannot open its own folder."; read -k 1 "?Press any key to close this window."; exit 1; }

# Where PowerShell's temp folder is on a Mac: $TMPDIR (the server's one-copy address file lives there), else /tmp.
TMP_DIR="${TMPDIR:-/tmp}"
TMP_DIR="${TMP_DIR%/}"
INFO="$TMP_DIR/clipstudio-web-main.json"
LOG="$TMP_DIR/clipstudio-web-start.log"

# Say something plain and wait for a key, so the window does not vanish before it is read.
stop_here() {
  print ""
  print -r -- "$1"
  print ""
  read -k 1 "?Press any key to close this window."
  print ""
  exit 1
}

# The address a running copy keeps in the one-copy file, if that copy is still alive.
running_url() {
  [[ -f "$INFO" ]] || return 1
  local text pid url
  text="$(<"$INFO")"
  pid="$(print -r -- "$text" | sed -n 's/.*"Pid":\([0-9][0-9]*\).*/\1/p')"
  url="$(print -r -- "$text" | sed -n 's/.*"Url":"\([^"]*\)".*/\1/p')"
  [[ -n "$pid" && -n "$url" ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  print -r -- "$url"
}

# A page name, if one was given: lower-case letters, digits and dashes only, as on Windows.
PAGE=""
if [[ -n "$1" && "$1" =~ '^[a-z][a-z0-9-]{0,30}$' ]]; then PAGE="$1"; fi

URL="$(running_url)"
if [[ -z "$URL" ]]; then
  # 1. PowerShell 7: the CLIP_PWSH variable first, then the PATH, then the two Homebrew folders.
  PWSH=""
  if [[ -n "$CLIP_PWSH" && -x "$CLIP_PWSH" ]]; then PWSH="$CLIP_PWSH"
  elif command -v pwsh >/dev/null 2>&1; then PWSH="$(command -v pwsh)"
  elif [[ -x /usr/local/bin/pwsh ]]; then PWSH=/usr/local/bin/pwsh
  elif [[ -x /opt/homebrew/bin/pwsh ]]; then PWSH=/opt/homebrew/bin/pwsh
  fi
  if [[ -z "$PWSH" ]]; then
    stop_here "Clip Studio needs PowerShell 7 and it is not on this Mac. Install it first: the steps are in SETUP-MAC.md, in this same folder."
  fi
  [[ -f "$HERE/Serve-ClipStudio.ps1" ]] || stop_here "Serve-ClipStudio.ps1 is not beside this file. Keep this file in the Clip Studio folder."

  # 2. Start the server in the background. Its first line says URL (new copy) or RUNNING (another copy won the race); both are read from the log.
  print "Starting Clip Studio..."
  : >| "$LOG"
  nohup "$PWSH" -NoProfile -File "$HERE/Serve-ClipStudio.ps1" -Instance main -PrintUrl >> "$LOG" 2>&1 &
  SERVER_PID=$!
  disown 2>/dev/null

  # 3. Wait up to 60 seconds for the address.
  i=0
  while (( i < 240 )); do
    LINE="$(grep -E '^(URL|RUNNING) http' "$LOG" | head -n 1 | awk '{print $2}')"
    if [[ -n "$LINE" ]]; then URL="$LINE"; break; fi
    kill -0 "$SERVER_PID" 2>/dev/null || break
    sleep 0.25
    (( i++ ))
  done
  if [[ -z "$URL" ]]; then
    print -r -- "--- what the server said ---"
    tail -n 20 "$LOG"
    stop_here "Clip Studio's web server did not start. The lines above are what it said; the whole text is in $LOG"
  fi
fi

if [[ -n "$PAGE" ]]; then URL="${URL}&page=${PAGE}"; fi

# 4. Open it in the default browser.
open "$URL"

print ""
print "Clip Studio is open in your browser."
print "Closing this window does not stop it. To stop it: run   pkill -f Serve-ClipStudio.ps1   in Terminal."
print "To open it again, double-click this file again: it opens the same copy."
