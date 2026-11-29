#!/bin/zsh
# Opens Clip Studio on a Mac: double-click this file. It does the same job as Start-ClipStudioWeb.ps1 does on Windows, with nothing installed by it:
# it finds PowerShell 7 (pwsh), starts the web server (Serve-ClipStudio.ps1) in the background if it is not running yet, waits for its address, and opens that
# address in your default browser. If Clip Studio is already running it opens that same address and starts nothing (one copy only).
# Closing this Terminal window does NOT stop the server, as on Windows: it keeps running until you stop it (the last lines this file prints say how).
#   Start-ClipStudioWeb.command [page]        page is optional, for example "library"
# The Clip Studio app (made by Make-ClipStudioApp.command) uses the same start through these, so the start lives in this one file:
#   --serve-only            start (or find) the server and print, for the app: "URL <address>" and then "OURS <pid>" (this start began it) or
#                           "FOUND <pid>" (it was running already); or "ERROR <one plain line>" and exit 1. Opens nothing, waits for no key.
#   --jobs <pid>            the jobs still running on that server: a line "JOB <kind> <id>" each (his), "BACKGROUND <kind> <id>" each (the pages' own, M22),
#                           then "WORDS <the sentence the quit question uses>" (his jobs only)
#   --stop <pid>            stop that server (only a Serve-ClipStudio.ps1 of the instance main), then clear its one-copy file
#   --stop-when-idle <pid>  leave a small watcher in the background that stops that server once no job is running, and return at once
#   --app-window            road C: the same start, then Chrome or Edge in app mode with Clip Studio's own profile (else Safari)
# Steps for a first start are in SETUP-MAC.md beside this file. UNTESTED on a Mac (written on the PC, 11-29; zsh -n has not been run on it).
# LF line endings only (a CR in the first line breaks the shebang): keep it that way. ASCII-only source.

# A file started by a double-click (or an app started from the Dock) gets a short PATH. Add the folders Homebrew puts programs in, so pwsh and ffmpeg are found.
# The Mac's own tools are named by their full path below, so nothing else depends on the PATH.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

HERE="${0:A:h}"

MODE=plain
ARG_PID=""
case "$1" in
  --serve-only)     MODE=serve-only; shift ;;
  --app-window)     MODE=app-window; shift ;;
  --jobs)           MODE=jobs; ARG_PID="$2"; shift 2 ;;
  --stop)           MODE=stop; ARG_PID="$2"; shift 2 ;;
  --stop-when-idle) MODE=stop-when-idle; ARG_PID="$2"; shift 2 ;;
  --watch-idle)     MODE=watch-idle; ARG_PID="$2"; shift 2 ;;
esac

# Where PowerShell's temp folder is on a Mac: $TMPDIR (the server's one-copy address file lives there), else /tmp.
TMP_DIR="${TMPDIR:-/tmp}"
TMP_DIR="${TMP_DIR%/}"
INFO="$TMP_DIR/clipstudio-web-main.json"
LOG="$TMP_DIR/clipstudio-web-start.log"
# The watcher left by --stop-when-idle writes "<its pid> <the server's pid>" here, so a new start can take the server back instead of losing it.
WATCH="$TMP_DIR/clipstudio-web-main.watch"

# Say something plain and wait for a key, so the window does not vanish before it is read. For the app: an ERROR line it shows in its own window.
# For road C (no Terminal window and no page yet): one dialog.
stop_here() {
  if [[ "$MODE" == plain ]]; then
    print ""
    print -r -- "$1"
    print ""
    read -k 1 "?Press any key to close this window."
    print ""
  elif [[ "$MODE" == app-window ]]; then
    /usr/bin/osascript -e 'on run argv' -e 'display dialog (item 1 of argv) buttons {"OK"} default button "OK" with title "Clip Studio"' -e 'end run' "$1" >/dev/null 2>&1
  else
    print -r -- "ERROR $1"
  fi
  exit 1
}

cd "$HERE" || stop_here "Clip Studio: cannot open its own folder."

# The address a running copy keeps in the one-copy file, if that copy is still alive.
running_url() {
  [[ -f "$INFO" ]] || return 1
  local text pid url
  text="$(<"$INFO")"
  pid="$(print -r -- "$text" | /usr/bin/sed -n 's/.*"Pid":\([0-9][0-9]*\).*/\1/p')"
  url="$(print -r -- "$text" | /usr/bin/sed -n 's/.*"Url":"\([^"]*\)".*/\1/p')"
  [[ -n "$pid" && -n "$url" ]] || return 1
  is_our_server "$pid" || return 1      # alive AND Clip Studio's own server (a killed server's number may belong to another program now; M20)
  print -r -- "$url"
}

# The process number the one-copy file names (the server that holds the one-copy lock writes it), or nothing.
info_pid() {
  [[ -f "$INFO" ]] || return 1
  /usr/bin/sed -n 's/.*"Pid":\([0-9][0-9]*\).*/\1/p' "$INFO"
}

# The code's version the one-copy file names (the running server wrote it at its start; an engine from before M22 writes none), or nothing.
info_version() {
  [[ -f "$INFO" ]] || return 1
  /usr/bin/sed -n 's/.*"Version":"\([^"]*\)".*/\1/p' "$INFO"
}

# The version of the code on disk, worked out as the server works it out (Serve-Core.ps1 Get-ClipCodeVersion): VERSION's text with every space taken out, then
# " (<the first 7 of HEAD's commit>)" when this folder is a git checkout. The commit is READ from the .git files, never asked of git: on a Mac without the
# Command Line Tools /usr/bin/git opens an install dialog.
code_version() {
  local v="" g="$HERE/.git" head="" ref sha="" common
  [[ -f "$HERE/VERSION" ]] && v="$(/usr/bin/tr -d ' \t\r\n' < "$HERE/VERSION")"
  if [[ -f "$g" ]]; then
    g="$(/usr/bin/sed -n 's|^gitdir: ||p' "$g" | /usr/bin/head -n 1)"
    [[ -n "$g" && "$g" != /* ]] && g="$HERE/$g"
  fi
  if [[ -n "$g" && -f "$g/HEAD" ]]; then
    head="$(<"$g/HEAD")"
    common="$g"
    if [[ -f "$g/commondir" ]]; then common="$(<"$g/commondir")"; [[ "$common" == /* ]] || common="$g/$common"; fi
    if [[ "$head" == "ref: "* ]]; then
      ref="${head#ref: }"
      if [[ -f "$g/$ref" ]]; then sha="$(<"$g/$ref")"
      elif [[ -f "$common/$ref" ]]; then sha="$(<"$common/$ref")"
      elif [[ -f "$common/packed-refs" ]]; then sha="$(/usr/bin/awk -v r="$ref" '$2 == r { print $1; exit }' "$common/packed-refs")"
      fi
    else
      sha="$head"
    fi
  fi
  sha="${sha[1,7]}"
  if [[ "$sha" =~ '^[0-9a-f]{7}$' ]]; then v="$v ($sha)"; fi
  print -r -- "$v"
}

# True when <pid> is alive and is Clip Studio's own server of the instance main (so nothing else is ever stopped by this file).
is_our_server() {
  [[ "$1" == <-> ]] || return 1
  local cmd
  cmd="$(/bin/ps -p "$1" -o command= 2>/dev/null)"
  [[ "$cmd" == *Serve-ClipStudio.ps1*"-Instance main"* ]]
}

# Stop the server <pid>: TERM first, as a Quit; the server gives open requests up to 10 seconds; after 15 seconds KILL. Then the one-copy file is
# removed if it still names that server, so the next start does not read a dead address.
stop_server() {
  local pid="$1" n=0
  if is_our_server "$pid"; then
    kill -TERM "$pid" 2>/dev/null
    while (( n < 60 )) && kill -0 "$pid" 2>/dev/null; do /bin/sleep 0.25; (( n++ )); done
    kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null
  fi
  if [[ -n "$pid" && "$(info_pid)" == "$pid" ]]; then /bin/rm -f -- "$INFO"; fi
}

# The jobs still running on the server <pid>, read from the server itself (GET /api/jobs, with the start token as a reading token: the same right the
# page has to read; nothing is changed). The address comes from the one-copy file, never from the command line (a command line is visible to others).
# Prints "JOB <kind> <id>" for each running job he started, and "BACKGROUND <kind> <id>" for one the pages started by themselves on a visit (the server marks it
# Background, M22; an engine from before M22 marks none, so all its jobs count as his); returns 2 when the server cannot be asked.
list_running_jobs() {
  local pid="$1" url base tok text re
  [[ "$(info_pid)" == "$pid" ]] || return 2
  url="$(running_url)" || return 2
  base="${url%%/\?*}"
  tok="${url#*\?t=}"; tok="${tok%%&*}"
  [[ "$base" =~ '^http://127\.0\.0\.1:[0-9]+$' && "$tok" =~ '^[0-9a-f]+$' ]] || return 2
  text="$(/usr/bin/curl -s -f --max-time 5 -H "X-Clip-Token: $tok" "$base/api/jobs")" || return 2
  re='"Id":"([^"]*)","Kind":"([^"]*)","Page":"[^"]*","State":"running"(,"Background":(true|false))?'
  while [[ "$text" =~ $re ]]; do
    if [[ "${match[4]}" == true ]]; then print -r -- "BACKGROUND ${match[2]} ${match[1]}"; else print -r -- "JOB ${match[2]} ${match[1]}"; fi
    text="${text[$((MEND + 1)),-1]}"
  done
  return 0
}

# Of list_running_jobs' lines (one text), only his: the JOB lines. The quit asks, and the watcher waits, only about these (M22, the fresh review's finding 10).
his_jobs() {
  local l
  for l in ${(f)1}; do [[ "$l" == "JOB "* ]] && print -r -- "$l"; done
  return 0
}

# The question the app asks on quit when a job runs, in plain words: what it is doing, by the job's kind.
jobs_words() {
  local line kind w
  local -a said
  for line in "$@"; do
    kind="${${line#JOB }%% *}"
    case "$kind" in
      home.process)               w="finding clips" ;;
      editor.make|review.make)    w="making a clip" ;;
      review.formats)             w="making a clip's formats" ;;
      library.chat|review.chat)   w="answering a chat" ;;
      post.*)                     w="posting" ;;
      *)                          w="a task" ;;
    esac
    (( ${said[(Ie)$w]} )) || said+=("$w")
  done
  print -r -- "Clip Studio is still working (${(j:, :)said})."
}

# ---------- the app's quit steps ----------
if [[ "$MODE" == jobs ]]; then
  OUT="$(list_running_jobs "$ARG_PID")"
  if [[ $? -eq 2 ]]; then print -r -- "ERROR the server could not be asked"; exit 1; fi
  ALL=( ${(f)OUT} )
  for J in $ALL; do print -r -- "$J"; done
  JOBS=( ${(M)ALL:#JOB *} )
  (( ${#JOBS} )) && print -r -- "WORDS $(jobs_words $JOBS)"
  exit 0
fi
if [[ "$MODE" == stop ]]; then
  stop_server "$ARG_PID"
  exit 0
fi
if [[ "$MODE" == stop-when-idle ]]; then
  is_our_server "$ARG_PID" || exit 0
  /usr/bin/nohup /bin/zsh "$HERE/Start-ClipStudioWeb.command" --watch-idle "$ARG_PID" >/dev/null 2>&1 &
  print -r -- "$! $ARG_PID" >| "$WATCH"
  disown 2>/dev/null
  exit 0
fi
if [[ "$MODE" == watch-idle ]]; then
  # Every 5 seconds: is a job still running? Once none is (or the server cannot be asked twice in a row), stop the server. If the server ended by
  # itself, or a new start took it back (it removes this file), just end.
  MISSES=0
  while is_our_server "$ARG_PID"; do
    /bin/sleep 5
    [[ -f "$WATCH" && "$(<"$WATCH")" == "$$ $ARG_PID" ]] || exit 0
    LINES="$(list_running_jobs "$ARG_PID")"
    if [[ $? -eq 2 ]]; then (( MISSES++ )); else MISSES=0; fi
    LINES="$(his_jobs "$LINES")"      # a job the pages started by themselves does not keep the engine (M22)
    if [[ -z "$LINES" ]] && (( MISSES == 0 || MISSES >= 2 )); then stop_server "$ARG_PID"; break; fi
  done
  [[ -f "$WATCH" && "$(<"$WATCH")" == "$$ $ARG_PID" ]] && /bin/rm -f -- "$WATCH"
  exit 0
fi

# A page name, if one was given: lower-case letters, digits and dashes only, as on Windows.
PAGE=""
if [[ "$MODE" == plain && -n "$1" && "$1" =~ '^[a-z][a-z0-9-]{0,30}$' ]]; then PAGE="$1"; fi

# OURS is the server this start began, and only that one: it is set further down only when the one-copy file names the very process this file started.
# A server that was already running (found through the one-copy file before anything starts), or one that won a start race (our pwsh printed RUNNING and
# ended), is never OURS, so the app never stops a copy it did not start. One exception, said here: a server an app window had already left to finish its
# jobs (--stop-when-idle) is taken back by the next app start, because that watcher was going to stop it anyway.
OURS=""
URL="$(running_url)"
if [[ -n "$URL" && "$MODE" != plain && -f "$WATCH" ]]; then
  W=( $(<"$WATCH") )
  if [[ "${W[2]}" == "$(info_pid)" ]]; then
    [[ "${W[1]}" == <-> ]] && kill -TERM "${W[1]}" 2>/dev/null
    /bin/rm -f -- "$WATCH"
    OURS="${W[2]}"
  fi
fi
# An engine left running from OLDER code (M22, the fresh review's finding 7b): its version (the one-copy file) is not the code's on disk. With no job of his
# running on it (the jobs answer says so; one the pages start by themselves on a visit does not count), it is stopped and a new one is started from the code
# on disk. With a job of his running, or when it cannot be asked, it is kept and used, and the start says so (OLD, for the app). Only Clip Studio's own
# server of the instance main is ever stopped (stop_server checks is_our_server).
OLD_SAID=""
if [[ -n "$URL" ]]; then
  RUN_PID="$(info_pid)"; RUN_VER="$(info_version)"; CODE_VER="$(code_version)"
  if [[ -n "$CODE_VER" && "$RUN_VER" != "$CODE_VER" ]] && is_our_server "$RUN_PID"; then
    OLD_OUT="$(list_running_jobs "$RUN_PID")"; OLD_RC=$?
    OLD_HIS=( ${(M)${(f)OLD_OUT}:#JOB *} )
    if [[ $OLD_RC -eq 0 ]] && (( ${#OLD_HIS} == 0 )); then
      stop_server "$RUN_PID"
      if ! kill -0 "$RUN_PID" 2>/dev/null; then URL=""; OURS=""; [[ "$MODE" == plain ]] && print "The Clip Studio that was running was older code (${RUN_VER:-no version}): it was stopped, and the new one is starting."; fi
    elif [[ $OLD_RC -eq 0 ]]; then
      OLD_SAID="The engine running is older code (${RUN_VER:-no version}; the code here is $CODE_VER), and it is kept: $(jobs_words $OLD_HIS) Quit Clip Studio when it is done, and open it again."
    else
      OLD_SAID="The engine running is older code (${RUN_VER:-no version}; the code here is $CODE_VER). It could not be asked whether it is working, so it is kept. Quit Clip Studio and open it again."
    fi
  fi
fi
if [[ -z "$URL" ]]; then
  # 1. PowerShell 7, in this order: the CLIP_PWSH variable; pwsh on the PATH; Homebrew's two folders; Microsoft's installer folder; then a portable copy in
  #    a tools/powershell-<version> folder inside, beside or one level above this Clip Studio folder (the newest version first in each).
  PWSH=""
  if [[ -n "$CLIP_PWSH" && -x "$CLIP_PWSH" ]]; then PWSH="$CLIP_PWSH"
  elif command -v pwsh >/dev/null 2>&1; then PWSH="$(command -v pwsh)"
  elif [[ -x /opt/homebrew/bin/pwsh ]]; then PWSH=/opt/homebrew/bin/pwsh
  elif [[ -x /usr/local/bin/pwsh ]]; then PWSH=/usr/local/bin/pwsh
  elif [[ -x /usr/local/microsoft/powershell/7/pwsh ]]; then PWSH=/usr/local/microsoft/powershell/7/pwsh
  else
    for TOOLS_UNDER in "$HERE" "${HERE:h}" "${HERE:h:h}"; do
      # (N) nothing when there is no match; (*) runnable files only; (nOn) by name, numbers as numbers, highest first: 7.10.0 before 7.7.0
      CANDIDATES=( ${TOOLS_UNDER}/tools/powershell-*/pwsh(N*nOn) )      # unquoted is safe in zsh: no word split, no glob of the folder name
      if (( ${#CANDIDATES} )); then PWSH="${CANDIDATES[1]}"; break; fi
    done
  fi
  if [[ -z "$PWSH" ]]; then
    stop_here "Clip Studio needs PowerShell 7 and could not find it. It looked at CLIP_PWSH, your PATH, /opt/homebrew/bin, /usr/local/bin, /usr/local/microsoft/powershell/7, and a tools/powershell-* folder in, beside and above the Clip Studio folder. Install it first: the steps are in SETUP-MAC.md, in the Clip Studio folder."
  fi
  [[ -f "$HERE/Serve-ClipStudio.ps1" ]] || stop_here "Serve-ClipStudio.ps1 is not beside Start-ClipStudioWeb.command. Keep both in the Clip Studio folder."

  # 2. Start the server in the background. Its first line says URL (new copy) or RUNNING (another copy won the race); both are read from the log.
  [[ "$MODE" == plain ]] && print "Starting Clip Studio..."
  : >| "$LOG"
  /usr/bin/nohup "$PWSH" -NoProfile -File "$HERE/Serve-ClipStudio.ps1" -Instance main -PrintUrl >> "$LOG" 2>&1 < /dev/null &
  SERVER_PID=$!
  disown 2>/dev/null

  # 3. Wait up to 60 seconds for the address.
  i=0
  while (( i < 240 )); do
    LINE="$(/usr/bin/grep -E '^(URL|RUNNING) http' "$LOG" | /usr/bin/head -n 1 | /usr/bin/awk '{print $2}')"
    if [[ -n "$LINE" ]]; then URL="$LINE"; break; fi
    kill -0 "$SERVER_PID" 2>/dev/null || break
    /bin/sleep 0.25
    (( i++ ))
  done
  if [[ -z "$URL" ]]; then
    if [[ "$MODE" != plain ]]; then stop_here "Clip Studio's web server did not start. What it said is in the file $LOG"; fi
    print -r -- "--- what the server said ---"
    /usr/bin/tail -n 20 "$LOG"
    stop_here "Clip Studio's web server did not start. The lines above are what it said; the whole text is in $LOG"
  fi
  # The server that holds the one-copy lock writes its own process number into the one-copy file before it prints its address. If that is the process
  # started just above, this start began it.
  if [[ "$(info_pid)" == "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then OURS="$SERVER_PID"; fi
fi

if [[ "$MODE" == plain ]]; then
  if [[ -n "$PAGE" ]]; then URL="${URL}&page=${PAGE}"; fi
  # 4. Open it in the default browser.
  /usr/bin/open "$URL"

  print ""
  [[ -n "$OLD_SAID" ]] && print -r -- "$OLD_SAID"
  print "Clip Studio is open in your browser."
  print "Closing this window does not stop it. To stop it: run   pkill -f Serve-ClipStudio.ps1   in Terminal."
  print "To open it again, double-click this file again: it opens the same copy."
  exit 0
fi

if [[ "$MODE" == serve-only ]]; then
  print -r -- "URL $URL"
  if [[ -n "$OURS" ]]; then print -r -- "OURS $OURS"; else print -r -- "FOUND $(info_pid)"; fi
  [[ -n "$OLD_SAID" ]] && print -r -- "OLD $OLD_SAID"
  exit 0
fi

# ---------- --app-window (road C): Chrome or Edge in app mode ----------
# NOTE: this road does not meet the owner's words "its own picture in the Dock": the Dock shows the browser's icon (Chrome's) while the window is open.
# It is the last road, for a Mac where neither app host (Mac/ClipStudioHost.swift, Mac/ClipStudioHost.js) can be built.
# The browser that draws the window, in the order the design lead chose (11-29): Google Chrome, then Microsoft Edge, in the main or the user's own
# Applications folder. With neither, Safari.
APP_BROWSER=""
for CANDIDATE in "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "$HOME/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
                 "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge" "$HOME/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"; do
  if [[ -x "$CANDIDATE" ]]; then APP_BROWSER="$CANDIDATE"; break; fi
done

# Clip Studio's OWN browser profile, never his real one. Two reasons. His sign-ins, extensions, bookmarks and history in his real Chrome or Edge stay
# untouched (nothing of Clip Studio's is written there, and his running Chrome is never restarted). And a browser started on a profile folder of its own
# is a process of its own, separate from his everyday browser, so this file can tell when Clip Studio's window has closed (that process ends). It sits
# beside the profile "Post for me" uses (ClipStudio/BrowserProfile, Post-Queue-Model.ps1) but is not that one: a profile can be open in one browser only.
PROFILE="$HOME/Library/Application Support/ClipStudio/AppWindow"
WINDOW_PID=""

# After the window: the quit rule shared by every road. No job running: stop the server this start began. A job running: ask; "Keep working and quit
# when done" leaves the watcher (--stop-when-idle); "Open the window again" opens it again. Road C cannot offer "Stop it and quit": the window, which
# alone holds the page's right to cancel a job, is already closed when this runs.
finish_ours() {
  [[ -n "$OURS" ]] || return 0
  local -a running
  local out
  out="$(list_running_jobs "$OURS")"
  running=( ${(M)${(f)out}:#JOB *} )
  if (( ${#running} )); then
    local answer
    answer="$(/usr/bin/osascript -e 'on run argv' -e 'button returned of (display dialog (item 1 of argv) buttons {"Open the window again", "Keep working and quit when done"} default button 2 with title "Clip Studio")' -e 'end run' "$(jobs_words $running)" 2>/dev/null)"
    if [[ "$answer" == "Open the window again" ]]; then return 1; fi
    /bin/zsh "$HERE/Start-ClipStudioWeb.command" --stop-when-idle "$OURS"
    OURS=""
    return 0
  fi
  stop_server "$OURS"
  OURS=""
}

# Quit from the Dock, a logout or a Ctrl-C: close the window this start opened (its own profile only) and apply the same rule, without a question
# (a logout cannot wait for one): with a job running, the watcher is left to stop the server once it is done.
on_quit() {
  if [[ -n "$WINDOW_PID" ]] && kill -0 "$WINDOW_PID" 2>/dev/null; then kill -TERM "$WINDOW_PID" 2>/dev/null; fi
  if [[ -n "$OURS" ]]; then
    if [[ -n "$(his_jobs "$(list_running_jobs "$OURS")")" ]]; then /bin/zsh "$HERE/Start-ClipStudioWeb.command" --stop-when-idle "$OURS"; else stop_server "$OURS"; fi
  fi
  exit 0
}
trap on_quit TERM INT HUP

if [[ -n "$APP_BROWSER" ]]; then
  /bin/mkdir -p -- "$PROFILE" || stop_here "Clip Studio cannot make its window's folder: $PROFILE"
  while true; do
    # 1500 x 950: the page needs at least 1448 x 860 to show whole (smaller, it scrolls); 1500 x 950 leaves room for the window's title bar and fits a
    # 16-inch MacBook Pro's usual screen (1728 x 1117) with the menu bar and the Dock.
    "$APP_BROWSER" "--app=$URL" "--user-data-dir=$PROFILE" --no-first-run --no-default-browser-check --window-size=1500,950 >/dev/null 2>&1 &
    WINDOW_PID=$!
    wait "$WINDOW_PID" 2>/dev/null
    # If Clip Studio's own window was already open, the browser just started hands the address to it and ends at once: wait for that one to end too.
    while /usr/bin/pgrep -f -- "--user-data-dir=$PROFILE" >/dev/null 2>&1; do /bin/sleep 2 & wait $!; done
    WINDOW_PID=""
    finish_ours && break
  done
  exit 0
fi

# No Chrome and no Edge: Safari, in a normal window. This file cannot tell when a Safari window closes, so a server this start began keeps running until
# the app is quit from the Dock (on_quit). A server that was already running is left as it was, and nothing is waited for.
/usr/bin/open -a Safari "$URL"
[[ -n "$OURS" ]] || exit 0
while true; do /bin/sleep 3600 & wait $!; done
