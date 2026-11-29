#!/bin/zsh
# Makes Clip Studio an app on this Mac: double-click this file once. It builds "Clip Studio.app" in your own Applications folder (~/Applications: yours
# alone, no administrator password), which you can then drag to the Dock. Nothing is downloaded and nothing is installed: the app is made here, on this
# Mac, from this folder, so the Mac does not treat it as something from the internet. No developer account is needed (the app is signed "ad hoc",
# which needs none).
#   Make-ClipStudioApp.command [--to <folder>] [--road auto|a|b|c]
#   Make-ClipStudioApp.command --self-test [--to <scratch folder>]
#     --to <folder>   make <folder>/Clip Studio.app instead of ~/Applications/Clip Studio.app (a test folder, for example)
#     --self-test     the no-hands check of road b's app (piece M21; see run_selftest below): builds road b into the scratch folder (default
#                     $TMPDIR/clipstudio-selftest; never an Applications folder) unless an app of its own is already there and not older than
#                     Mac/ClipStudioHost.swift, then starts that app's program with the self-test switched on, prints its report, and checks that
#                     its engine is gone. A Clip Studio window opens and closes by itself; nothing is clicked or typed. Road a has no self-test.
#     --road          how the window is made (default auto):
#                       b  a small app of its own (Mac/ClipStudioHost.swift) compiled here with swiftc, ONLY when the Mac's Command Line Tools are
#                          already there (this file never installs them)
#                       a  a JavaScript applet (Mac/ClipStudioHost.js) made with osacompile, which every Mac has; it does less than b
#                       c  Google Chrome or Microsoft Edge in app mode with Clip Studio's own profile (else Safari). It works, but the Dock then
#                          shows the browser's icon, not Clip Studio's: it does NOT meet "its own picture in the Dock"
#                       auto  b when swiftc answers, else a, else c
# Whichever road, the app opens Clip Studio from THIS folder (its path is kept inside the app, in Resources/clone-path) and starts and stops the engine
# through Start-ClipStudioWeb.command, so the start itself lives in one place. If this folder is moved, the app says so.
# It never uses sudo, writes only inside the target folder, and replaces only a Clip Studio.app it made itself (it leaves a marker file inside).
# UNTESTED on a Mac (written on the PC, 11-29; zsh -n has not been run on it). LF line endings only, ASCII-only source.

export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
HERE="${0:A:h}"
MARKER_NAME="made-by-Make-ClipStudioApp"

say_and_stop() {
  [[ -n "$BUILD" && -d "$BUILD" && -n "$BUILD_IS_OURS" ]] && /bin/rm -rf -- "$BUILD"
  print ""
  print -r -- "$1"
  print ""
  [[ -t 0 ]] && read -k 1 "?Press any key to close this window."
  print ""
  exit 1
}

# ----- what was asked -----
TO="$HOME/Applications"
ROAD=auto
SELFTEST=0
TO_GIVEN=""
while (( $# )); do
  case "$1" in
    --to)   [[ -n "$2" ]] || say_and_stop "--to needs a folder after it."; TO="$2"; TO_GIVEN=1; shift 2 ;;
    --road) [[ "$2" == (auto|a|b|c) ]] || say_and_stop "--road is auto, a, b or c."; ROAD="$2"; shift 2 ;;
    --self-test) SELFTEST=1; shift ;;
    *)      say_and_stop "Unknown choice '$1'. Run it with nothing, or with --to <folder> and --road auto|a|b|c, or with --self-test [--to <scratch folder>]." ;;
  esac
done
if (( SELFTEST )); then
  # The first line of the self-test's output, as asked: the window is the one thing it shows (the 9 s to Home measured 11-29, plus the steps).
  print "A Clip Studio window opens for about 10 to 20 seconds and closes by itself (never more than 2 minutes). Nothing is clicked or typed."
  [[ "$ROAD" == (auto|b) ]] || say_and_stop "The self-test is in road b's app only (Mac/ClipStudioHost.swift): leave out --road, or give --road b."
  ROAD=b
  if [[ -z "$TO_GIVEN" ]]; then TO="${TMPDIR:-/tmp}"; TO="${TO%/}/clipstudio-selftest"; fi
fi
TO="${TO:A}"
if (( SELFTEST )) && [[ "$TO" == "${HOME:A}/Applications" || "$TO" == /Applications ]]; then
  say_and_stop "The self-test builds and runs a copy of its own in a scratch folder, never in an Applications folder: give --to a scratch folder, or leave --to out."
fi
APP="$TO/Clip Studio.app"
BUILD="$TO/.Clip Studio-making.app"
BUILD_IS_OURS=""

[[ -f "$HERE/Start-ClipStudioWeb.command" && -f "$HERE/Serve-ClipStudio.ps1" ]] || say_and_stop "This file must stay in the Clip Studio folder, beside Start-ClipStudioWeb.command."

# ----- never overwrite something that is not ours -----
if [[ -e "$APP" && ! -f "$APP/Contents/Resources/$MARKER_NAME" ]]; then
  say_and_stop "There is already something called Clip Studio.app in $TO that this file did not make. Nothing was changed. Move it away first if you want a new one there."
fi
if [[ -e "$BUILD" ]]; then
  [[ -f "$BUILD/Contents/Resources/$MARKER_NAME" ]] || say_and_stop "There is a folder $BUILD that this file did not make. Nothing was changed."
  /bin/rm -rf -- "$BUILD"
fi
/bin/mkdir -p -- "$TO" || say_and_stop "Cannot make the folder $TO"

# ----- --self-test: the no-hands check of road b's app (piece M21) -----
# A run folder of its own inside the scratch folder ($TO/selftest-<date-time>): an EMPTY recordings folder, the report (report.jsonl, one JSON line a
# step, and report.txt, the same in plain words), the pictures the app writes beside the report, and the app's own output. The app's program is started
# DIRECTLY (Contents/MacOS/Clip Studio, not open), so the variables below reach it and its exit code comes back here; at most 120 seconds.
# Its own engine, apart from an open Clip Studio app: the start file keeps the one-copy file (clipstudio-web-main.json), the start log and the
# --stop-when-idle note in $TMPDIR, and the engine (pwsh) takes its temp folder, where its lock is, from $TMPDIR too. So TMPDIR=<run folder>/tmp
# gives this run's engine a one-copy check of its own. The instance NAME does not change: Start-ClipStudioWeb.command always passes
# -Instance main (its verbs take no instance, and its tests pin main), so the self-test's engine is told apart by its process number instead.
# The engine's work, picture-cache and chat folders are pointed into the run folder too (CLIP_WORK_DIR, CLIP_CACHE_DIR, CLIP_CHAT_DIR). Not
# moved: settings.json in the clone, which the engine reads (the self-test's page saves nothing into it: it opens with menu=folded).
# It removes nothing: what it made is listed at the end.
# Every other Clip Studio server is left as it was: they are written down before the app starts and checked after (a loud FAIL if one is gone). The
# self-test's engine is known ONLY by the process number the app's start reported (OURS, in the report) or the one-copy file in this run's own TMPDIR,
# and is stopped here only if it is still running after the app has gone AND ps -wwE shows that its environment carries THIS run's recordings
# folder; then through the start file's own --stop with that number (it stops only a Serve-ClipStudio.ps1 of instance main, and clears only a
# one-copy file naming that number, in this run's TMPDIR). No stop here ever finds a server by its instance name.
# The exit code: the app's; but 1 when the app said 0 and its engine was left running or a server that ran before is gone.
run_selftest() {
  local exe="$APP/Contents/MacOS/Clip Studio" apid code n=0 timed="" epid ipid left="" line lpid said seen="" before="" bpid gone="" envline
  RUN="$TO/selftest-$(/bin/date +%Y%m%d-%H%M%S)"
  [[ -e "$RUN" ]] && RUN="$RUN-$$"
  /bin/mkdir -p -- "$RUN/recordings" "$RUN/tmp" "$RUN/work" "$RUN/cache" "$RUN/chat" || { print -r -- "Cannot make the folder $RUN"; return 1; }
  print -r -- "Self-test run folder: $RUN"
  before="$(/usr/bin/pgrep -fl Serve-ClipStudio.ps1 2>/dev/null)"
  print "Clip Studio servers running BEFORE the self-test (each must still run after it):"
  if [[ -n "$before" ]]; then for line in ${(f)before}; do print -r -- "  $line"; done; else print "  none"; fi
  print -r -- "Starting $exe with the self-test switched on (CLIPSTUDIO_SELFTEST) and the empty recordings folder $RUN/recordings ..."
  CLIPSTUDIO_SELFTEST="$RUN/report.jsonl" CLIPSTUDIO_RECORDINGS="$RUN/recordings" TMPDIR="$RUN/tmp/" CLIP_WORK_DIR="$RUN/work" CLIP_CACHE_DIR="$RUN/cache" CLIP_CHAT_DIR="$RUN/chat" \
    "$exe" > "$RUN/app-output.log" 2>&1 < /dev/null &
  apid=$!
  while kill -0 "$apid" 2>/dev/null && (( n < 480 )); do /bin/sleep 0.25; (( n++ )); done
  if kill -0 "$apid" 2>/dev/null; then
    timed=1
    kill -TERM "$apid" 2>/dev/null; /bin/sleep 2
    kill -0 "$apid" 2>/dev/null && kill -KILL "$apid" 2>/dev/null
  fi
  wait "$apid" 2>/dev/null; code=$?
  print ""
  print "What the self-test found, one line a step (MARK = a moment; PASS / FAIL = a step; the number is ms since the app's process started):"
  if [[ -f "$RUN/report.txt" ]]; then /bin/cat -- "$RUN/report.txt"
  elif [[ -f "$RUN/report.jsonl" ]]; then /bin/cat -- "$RUN/report.jsonl"
  else print "  No report was written (what the app printed is in $RUN/app-output.log)."; fi
  print ""
  case "$code" in
    0) said="0: every step passed" ;;
    1) said="1: at least one step failed (the FAIL lines above)" ;;
    3) said="3: the app refused to run the self-test (the report says why)" ;;
    4) said="4: the self-test ran out of its own 90 seconds" ;;
    *) said="$code: not one of the self-test's codes (the app may have crashed; what it printed is in $RUN/app-output.log)" ;;
  esac
  [[ -n "$timed" ]] && said="$said; the app was still running after 120 seconds and was ended by this file"
  print -r -- "The app's exit code: $said."
  print "Pictures it wrote:"
  for line in "$RUN"/*.png(N); do print -r -- "  $line"; seen=1; done
  [[ -n "$seen" ]] || print "  none"
  print ""
  # The self-test's engine: its process number from the report (the start file's OURS), and the one-copy file in this run's own TMPDIR. The app's
  # stop may still be finishing (the start file waits up to 15 s before KILL): up to 20 seconds are given for the engine to end.
  epid="$(/usr/bin/sed -n -E 's/.*"engine_pid":"([0-9]+)".*/\1/p' "$RUN/report.jsonl" 2>/dev/null | /usr/bin/head -n 1)"
  n=0
  while [[ -n "$epid" ]] && kill -0 "$epid" 2>/dev/null && (( n < 80 )); do /bin/sleep 0.25; (( n++ )); done
  ipid=""
  if [[ -f "$RUN/tmp/clipstudio-web-main.json" ]]; then
    ipid="$(/usr/bin/sed -n 's/.*"Pid":\([0-9][0-9]*\).*/\1/p' "$RUN/tmp/clipstudio-web-main.json")"
    print -r -- "ONE-COPY FILE CLEANED: NO. $RUN/tmp/clipstudio-web-main.json is LEFT (it names pid ${ipid:-none})."
  else
    print -r -- "ONE-COPY FILE CLEANED: yes (there is no $RUN/tmp/clipstudio-web-main.json)."
  fi
  if [[ -z "$epid" ]]; then print "ENGINE GONE: the report names no engine of the self-test (it may never have started one)."
  elif kill -0 "$epid" 2>/dev/null; then print -r -- "ENGINE GONE: NO. The self-test's engine pid $epid is still running."
  else print -r -- "ENGINE GONE: yes (pid $epid is gone)."; fi
  print "Clip Studio servers running now (pgrep -fl Serve-ClipStudio.ps1):"
  seen=""
  for line in ${(f)"$(/usr/bin/pgrep -fl Serve-ClipStudio.ps1 2>/dev/null)"}; do
    seen=1; lpid="${line%% *}"
    if [[ -n "$lpid" && ( "$lpid" == "$epid" || "$lpid" == "$ipid" ) ]]; then left="$lpid"; print -r -- "  $line   <- the SELF-TEST's engine, still running"
    else print -r -- "  $line   (not the self-test's: left alone)"; fi
  done
  [[ -n "$seen" ]] || print "  none"
  if [[ -n "$left" ]]; then
    envline="$(/bin/ps -wwE -p "$left" -o command= 2>/dev/null)"
    if [[ "$envline" == *"CLIPSTUDIO_RECORDINGS=$RUN/recordings"* && "$envline" == *Serve-ClipStudio.ps1* ]]; then
      print -r -- "The self-test's engine (pid $left; its environment carries this run's recordings folder) is stopped now through the start file's own --stop."
      TMPDIR="$RUN/tmp/" /bin/zsh "$HERE/Start-ClipStudioWeb.command" --stop "$left"
      if kill -0 "$left" 2>/dev/null; then print -r -- "It is STILL running (pid $left)."; else print -r -- "It has stopped (pid $left is gone)."; fi
    else
      print -r -- "NOT stopped: pid $left does not show this run's recordings folder in its environment (ps -wwE), so it is not shown to be the self-test's."
    fi
  fi
  # Every server that ran before must still run.
  for line in ${(f)before}; do
    bpid="${line%% *}"
    if [[ -n "$bpid" ]] && ! kill -0 "$bpid" 2>/dev/null; then gone=1; print -r -- "FAIL FAIL FAIL: the Clip Studio server pid $bpid that was running BEFORE the self-test is GONE: $line"; fi
  done
  [[ -n "$before" && -z "$gone" ]] && print "Every Clip Studio server that ran before the self-test still runs."
  print ""
  print "Made by this self-test (nothing was removed):"
  for line in "$RUN" "$RUN"/*(N) "$RUN"/*/*(N); do print -r -- "  $line"; done
  print -r -- "  and the app it ran: $APP"
  [[ -n "$timed" ]] && return 4
  if (( code == 0 )) && [[ -n "$gone" || ( -n "$epid" && -n "$(kill -0 "$epid" 2>/dev/null && print alive)" ) ]]; then return 1; fi
  return $code
}

# The self-test uses the app already in the scratch folder when this file made it, it is road b's compiled program, and Mac/ClipStudioHost.swift is not
# newer than it; otherwise road b is built there first (below), as for any --to folder.
if (( SELFTEST )) && [[ -f "$APP/Contents/Resources/$MARKER_NAME" && -x "$APP/Contents/MacOS/Clip Studio" ]] \
   && /usr/bin/file -b "$APP/Contents/MacOS/Clip Studio" 2>/dev/null | /usr/bin/grep -q 'Mach-O' \
   && [[ ! "$HERE/Mac/ClipStudioHost.swift" -nt "$APP/Contents/MacOS/Clip Studio" ]]; then
  print -r -- "Using the app already made in $TO (its program is from $(/usr/bin/stat -f '%Sm' "$APP/Contents/MacOS/Clip Studio"); Mac/ClipStudioHost.swift is not newer)."
  run_selftest
  exit $?
fi

# ----- can road b be built here? Only with the Command Line Tools already present: xcode-select -p must name a folder that exists BEFORE xcrun is
# asked anything (a bare xcrun on a Mac without them offers to install them, which is the owner's decision, not this file's). -----
SWIFTC=""
DEVDIR="$(/usr/bin/xcode-select -p 2>/dev/null)"
if [[ -n "$DEVDIR" && -d "$DEVDIR" ]]; then
  SWIFTC="$(/usr/bin/xcrun --find swiftc 2>/dev/null)"
  [[ -n "$SWIFTC" && -x "$SWIFTC" ]] || SWIFTC=""
fi
# The Mac's SDK, asked once and only when swiftc was found: swiftc run by its full path with no -sdk cannot load Swift's standard library
# ("unable to load standard library for target 'arm64-apple-macos11.0'", measured on the owner's Mac 11-29). Empty: road b is not used.
SDK=""
if [[ -n "$SWIFTC" ]]; then
  SDK="$(/usr/bin/xcrun --show-sdk-path 2>/dev/null)"
fi

# ----- the icon: Mac/ClipStudio-icon.png (the designer's, 1024 x 1024) if it is there, else the only picture in the folder big enough to be an icon
# (Splitter/ClipSplitter.png, 256 x 256: the Splitter tool's picture, used until the designer's arrives), else none. No size is made bigger than the
# picture (a 256 picture gives the 16 to 256 sizes and no 512). Sets ICON_SAID. -----
ICON_SAID=""
make_icns() {
  local out="$1" src="" name w h set made=0
  for name in "Mac/ClipStudio-icon.png" "Splitter/ClipSplitter.png"; do
    if [[ -f "$HERE/$name" ]]; then src="$HERE/$name"; break; fi
  done
  if [[ -z "$src" ]]; then ICON_SAID="none"; return 1; fi
  w="$(/usr/bin/sips -g pixelWidth "$src" 2>/dev/null | /usr/bin/awk '/pixelWidth/ {print $2}')"
  h="$(/usr/bin/sips -g pixelHeight "$src" 2>/dev/null | /usr/bin/awk '/pixelHeight/ {print $2}')"
  if [[ "$w" != <-> || "$h" != <-> ]] || (( w < 128 )); then ICON_SAID="none ($name could not be read, or is smaller than 128 pixels)"; return 1; fi
  set="${out:h}/ClipStudio.iconset"
  /bin/rm -rf -- "$set"; /bin/mkdir -p -- "$set" || return 1
  local s
  for s in 16 32 128 256 512; do
    if (( s <= w )); then /usr/bin/sips -s format png -z $s $s "$src" --out "$set/icon_${s}x${s}.png" >/dev/null 2>&1 && (( made++ )); fi
    if (( s * 2 <= w )); then /usr/bin/sips -s format png -z $(( s * 2 )) $(( s * 2 )) "$src" --out "$set/icon_${s}x${s}@2x.png" >/dev/null 2>&1; fi
  done
  if (( made )) && /usr/bin/iconutil -c icns "$set" -o "$out" >/dev/null 2>&1; then
    ICON_SAID="$name (${w} x ${h})"
    (( w != h )) && ICON_SAID="$ICON_SAID, not square, so squeezed"
    /bin/rm -rf -- "$set"
    return 0
  fi
  /bin/rm -rf -- "$set"
  ICON_SAID="none (sips or iconutil could not make it from $name)"
  return 1
}

# ----- Info.plist for roads b and c (road a's comes from osacompile and is changed below) -----
write_plist() {
  /bin/cat > "$1" <<'CLIPSTUDIO_PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>Clip Studio</string>
	<key>CFBundleDisplayName</key>
	<string>Clip Studio</string>
	<key>CFBundleIdentifier</key>
	<string>com.clipstudio.local</string>
	<key>CFBundleExecutable</key>
	<string>Clip Studio</string>
	<key>CFBundleIconFile</key>
	<string>ClipStudio</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>11.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsLocalNetworking</key>
		<true/>
	</dict>
</dict>
</plist>
CLIPSTUDIO_PLIST
}

# ----- the three roads; each builds $BUILD and returns 1 if it cannot -----
build_b() {
  [[ -n "$SWIFTC" ]] || { WHY_NOT="the Command Line Tools (swiftc) are not on this Mac"; return 1; }
  [[ -f "$HERE/Mac/ClipStudioHost.swift" ]] || { WHY_NOT="Mac/ClipStudioHost.swift is missing"; return 1; }
  if [[ -z "$SDK" ]]; then
    print "The Mac's SDK could not be found (xcrun --show-sdk-path said nothing), so Clip Studio's own compiled window is not made."
    WHY_NOT="xcrun --show-sdk-path gave no SDK folder"; return 1
  fi
  /bin/mkdir -p -- "$BUILD/Contents/MacOS" "$BUILD/Contents/Resources" || return 1
  BUILD_IS_OURS=1
  write_plist "$BUILD/Contents/Info.plist"
  local arch; arch="$(/usr/bin/uname -m)"
  # -swift-version 5: the host is written for Swift 5's rules (Swift 6's strict concurrency checks would refuse its plain main-queue hand-offs)
  print "Compiling Clip Studio's window (swiftc; this takes up to a minute)..."
  if ! "$SWIFTC" -sdk "$SDK" -O -swift-version 5 -target "${arch}-apple-macos11.0" -framework Cocoa -framework WebKit -o "$BUILD/Contents/MacOS/Clip Studio" "$HERE/Mac/ClipStudioHost.swift" > "$TO/.Clip Studio-compile.log" 2>&1; then
    WHY_NOT="swiftc could not compile Mac/ClipStudioHost.swift (what it said is in $TO/.Clip Studio-compile.log)"
    /bin/rm -rf -- "$BUILD"; return 1
  fi
  /bin/rm -f -- "$TO/.Clip Studio-compile.log"
  make_icns "$BUILD/Contents/Resources/ClipStudio.icns"
  return 0
}
build_a() {
  [[ -x /usr/bin/osacompile ]] || { WHY_NOT="osacompile is not on this Mac"; return 1; }
  [[ -f "$HERE/Mac/ClipStudioHost.js" ]] || { WHY_NOT="Mac/ClipStudioHost.js is missing"; return 1; }
  /usr/bin/osacompile -l JavaScript -s -o "$BUILD" "$HERE/Mac/ClipStudioHost.js" >/dev/null 2>&1 || { WHY_NOT="osacompile could not make the applet"; /bin/rm -rf -- "$BUILD"; return 1; }
  BUILD_IS_OURS=1
  local pl="$BUILD/Contents/Info.plist" pb=/usr/libexec/PlistBuddy
  # Its name and id; Clip Studio's address is plain http on 127.0.0.1 (NSAllowsLocalNetworking); and the icon is the one in applet.icns, not the
  # stock one in the asset catalogue (CFBundleIconName is removed so CFBundleIconFile is read; whether macOS 27 honours that is not known).
  "$pb" -c "Delete :CFBundleName" -c "Add :CFBundleName string Clip Studio" "$pl" >/dev/null 2>&1
  "$pb" -c "Delete :CFBundleDisplayName" -c "Add :CFBundleDisplayName string Clip Studio" "$pl" >/dev/null 2>&1
  "$pb" -c "Delete :CFBundleIdentifier" -c "Add :CFBundleIdentifier string com.clipstudio.local" "$pl" >/dev/null 2>&1
  "$pb" -c "Delete :NSAppTransportSecurity" -c "Add :NSAppTransportSecurity dict" -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$pl" >/dev/null 2>&1
  "$pb" -c "Delete :NSHighResolutionCapable" -c "Add :NSHighResolutionCapable bool true" "$pl" >/dev/null 2>&1
  # The oldest macOS, said as roads b and c say it (osacompile's applet keeps LSMinimumSystemVersionByArchitecture x86_64 = 10.6 instead).
  "$pb" -c "Delete :LSMinimumSystemVersionByArchitecture" "$pl" >/dev/null 2>&1
  "$pb" -c "Delete :LSMinimumSystemVersion" -c "Add :LSMinimumSystemVersion string 11.0" "$pl" >/dev/null 2>&1
  # osacompile's stock reasons for asking for the camera, the microphone, contacts, photos and the rest: Clip Studio asks for none of them, so every
  # top-level key whose name ends in UsageDescription is removed (read from the plist itself, not from a list kept here). If one stays, road a is not used.
  local key
  for key in ${(f)"$(/usr/bin/plutil -p "$pl" 2>/dev/null | /usr/bin/sed -n -E 's/^  "([A-Za-z0-9_.-]*UsageDescription)" .*/\1/p')"}; do
    "$pb" -c "Delete :$key" "$pl" >/dev/null 2>&1
  done
  if /usr/bin/plutil -p "$pl" 2>/dev/null | /usr/bin/grep -q 'UsageDescription"'; then
    WHY_NOT="the applet's Info.plist still asks for the camera, microphone or the like after they were removed"; /bin/rm -rf -- "$BUILD"; return 1
  fi
  /bin/mkdir -p -- "$BUILD/Contents/Resources"
  if make_icns "$BUILD/Contents/Resources/ClipStudio-new.icns"; then
    /bin/mv -f -- "$BUILD/Contents/Resources/ClipStudio-new.icns" "$BUILD/Contents/Resources/applet.icns"
    "$pb" -c "Delete :CFBundleIconName" "$pl" >/dev/null 2>&1
    "$pb" -c "Delete :CFBundleIconFile" -c "Add :CFBundleIconFile string applet" "$pl" >/dev/null 2>&1
  else
    ICON_SAID="$ICON_SAID; the applet keeps the Mac's stock script icon"
  fi
  return 0
}
build_c() {
  /bin/mkdir -p -- "$BUILD/Contents/MacOS" "$BUILD/Contents/Resources" || return 1
  BUILD_IS_OURS=1
  write_plist "$BUILD/Contents/Info.plist"
  /bin/cat > "$BUILD/Contents/MacOS/Clip Studio" <<'CLIPSTUDIO_LAUNCHER'
#!/bin/zsh
# Clip Studio's app launcher (road C), made by Make-ClipStudioApp.command. It opens Clip Studio from the folder it was made from (kept in
# ../Resources/clone-path) by running that folder's Start-ClipStudioWeb.command --app-window, which starts the server if it is not running,
# opens Clip Studio's window in Chrome or Edge with a profile of its own (else Safari), and stops the server it started when that window ends.
HERE="${0:A:h}"
CLONE=""
[[ -f "$HERE/../Resources/clone-path" ]] && CLONE="$(<"$HERE/../Resources/clone-path")"
if [[ -z "$CLONE" || ! -f "$CLONE/Start-ClipStudioWeb.command" || ! -f "$CLONE/Serve-ClipStudio.ps1" ]]; then
  /usr/bin/osascript -e 'on run argv' -e 'display dialog (item 1 of argv) buttons {"OK"} default button "OK" with title "Clip Studio"' -e 'end run' \
    "Clip Studio's folder has moved. Run Make-ClipStudioApp.command again from the new place." >/dev/null 2>&1
  exit 1
fi
exec /bin/zsh "$CLONE/Start-ClipStudioWeb.command" --app-window
CLIPSTUDIO_LAUNCHER
  /bin/chmod 755 "$BUILD/Contents/MacOS/Clip Studio" || return 1
  make_icns "$BUILD/Contents/Resources/ClipStudio.icns"
  return 0
}

# ----- build: the road asked, or (auto) the best one that can be built here -----
WHY_NOT=""
MADE_ROAD=""
SKIPPED=""
case "$ROAD" in
  auto) TRY=(b a c) ;;
  *)    TRY=("$ROAD") ;;
esac
for R in $TRY; do
  WHY_NOT=""
  if "build_$R"; then MADE_ROAD="$R"; break; fi
  SKIPPED="${SKIPPED}Road $R was not used: ${WHY_NOT:-it could not be built}."$'\n'
  [[ -d "$BUILD" && -n "$BUILD_IS_OURS" ]] && /bin/rm -rf -- "$BUILD"
  BUILD_IS_OURS=""
done
[[ -n "$MADE_ROAD" ]] || { print -rn -- "$SKIPPED"; say_and_stop "Nothing was made."; }

# What the app needs to find this folder, and the marker that lets this file replace it next time.
print -r -- "$HERE" > "$BUILD/Contents/Resources/clone-path"
: > "$BUILD/Contents/Resources/$MARKER_NAME"

# Signed ad hoc ("-": no developer account, no certificate), after every file is in place and after the last Info.plist change (a change after
# signing breaks the signature), so the Mac sees one sealed app. Road c's launcher is a script, which is not signed.
SIGN_SAID="not signed (road c is a script)"
if [[ "$MADE_ROAD" != c ]]; then
  if /usr/bin/codesign -s - --force --deep "$BUILD" >/dev/null 2>&1; then SIGN_SAID="signed ad hoc (codesign -s -)"; else SIGN_SAID="NOT signed: codesign said no (it may still open; if the Mac calls it damaged, tell whoever gave you this folder)"; fi
fi

# ----- swap in the new app (the old one only if this file made it) -----
if [[ -e "$APP" ]]; then /bin/rm -rf -- "$APP" || say_and_stop "Cannot replace the old $APP"; fi
/bin/mv -- "$BUILD" "$APP" || say_and_stop "Cannot put the app at $APP"
BUILD_IS_OURS=""

case "$MADE_ROAD" in
  b) ROAD_SAID="b: Clip Studio's own window (compiled here from Mac/ClipStudioHost.swift)" ;;
  a) ROAD_SAID="a: Clip Studio's own window (a JavaScript applet from Mac/ClipStudioHost.js; a file box and pop-up questions on the pages do not work in it)" ;;
  c) ROAD_SAID="c: Google Chrome or Microsoft Edge in app mode (else Safari). The Dock shows the browser's icon while the window is open, not Clip Studio's" ;;
esac

print ""
print -rn -- "$SKIPPED"
print -r -- "Made: $APP"
print -r -- "Road $ROAD_SAID."
print -r -- "It opens Clip Studio from this folder: $HERE"
print -r -- "Icon: ${ICON_SAID:-none}."
print -r -- "It is $SIGN_SAID."
print ""
if (( SELFTEST )); then
  run_selftest
  exit $?
fi
print "To put it in the Dock: in Finder choose Go, then Home, open Applications, and drag Clip Studio onto the Dock."
print "Opening it starts Clip Studio in its own window. Closing the window (or Quit) stops Clip Studio; if it is still working on something, it asks first."
print "If you move this Clip Studio folder, double-click Make-ClipStudioApp.command again from its new place."
print ""
[[ -t 0 ]] && read -k 1 "?Press any key to close this window."
print ""
exit 0
