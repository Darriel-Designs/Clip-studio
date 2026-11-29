#!/bin/zsh
# Makes Clip Studio an app on this Mac: double-click this file once. It builds "Clip Studio.app" in your own Applications folder (~/Applications: yours
# alone, no administrator password), which you can then drag to the Dock. Nothing is downloaded and nothing is installed: the app is made here, on this
# Mac, from this folder, so the Mac does not treat it as something from the internet. No developer account is needed (the app is signed "ad hoc",
# which needs none).
#   Make-ClipStudioApp.command [--to <folder>] [--road auto|a|b|c]
#     --to <folder>   make <folder>/Clip Studio.app instead of ~/Applications/Clip Studio.app (a test folder, for example)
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
while (( $# )); do
  case "$1" in
    --to)   [[ -n "$2" ]] || say_and_stop "--to needs a folder after it."; TO="$2"; shift 2 ;;
    --road) [[ "$2" == (auto|a|b|c) ]] || say_and_stop "--road is auto, a, b or c."; ROAD="$2"; shift 2 ;;
    *)      say_and_stop "Unknown choice '$1'. Run it with nothing, or with --to <folder> and --road auto|a|b|c." ;;
  esac
done
TO="${TO:A}"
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
print "To put it in the Dock: in Finder choose Go, then Home, open Applications, and drag Clip Studio onto the Dock."
print "Opening it starts Clip Studio in its own window. Closing the window (or Quit) stops Clip Studio; if it is still working on something, it asks first."
print "If you move this Clip Studio folder, double-click Make-ClipStudioApp.command again from its new place."
print ""
[[ -t 0 ]] && read -k 1 "?Press any key to close this window."
print ""
exit 0
