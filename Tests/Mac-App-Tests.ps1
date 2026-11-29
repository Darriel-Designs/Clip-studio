# The Mac app (piece M18, 11-29): Make-ClipStudioApp.command, Mac/ClipStudioHost.swift (road b), Mac/ClipStudioHost.js (road a), and the app verbs of
# Start-ClipStudioWeb.command (--serve-only, --jobs, --stop, --stop-when-idle, --app-window).
# What a PC can prove about files only a Mac runs, and nothing more: the zsh files are LF and ASCII with the zsh shebang and executable in git's index;
# the Info.plist the make script writes is well-formed XML with the keys the Mac needs (the heredoc is cut out and parsed); no file names sudo, one
# person's home folder or the real Chrome / Edge profile; every --app= has its own --user-data-dir; the verbs the hosts call exist in the start file; the
# routes and headers the hosts use exist in the server; and the start file's reading of GET /api/jobs matches what this PowerShell's JSON writer gives.
# `zsh -n` runs only where zsh exists (a PC has none: SKIPPED). `bash -n` (Git for Windows) is run where it exists and only REPORTED: bash is not zsh, and
# the zsh-only parts (glob qualifiers, <-> patterns) are errors to bash, so it proves nothing either way. Nothing here starts a server, a browser or a window.
# Run by Tests\Run-Tests.ps1 (dot-sourced: its Check, Equal, Skip and $root); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Mac-App-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$maAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($maAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) {
        $sk = @($script:skipNotes).Count
        try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; if (@($script:skipNotes).Count -gt $sk) { Write-Output "  SKIPPED  $name" } else { $script:pass++; Write-Output "  ok    $name" } }
        catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" }
    }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Mac app (Make-ClipStudioApp.command, Mac/ClipStudioHost.swift, Mac/ClipStudioHost.js; PowerShell $($PSVersionTable.PSVersion)):"

$maMake = 'Make-ClipStudioApp.command'; $maStart = 'Start-ClipStudioWeb.command'; $maSwift = 'Mac/ClipStudioHost.swift'; $maJs = 'Mac/ClipStudioHost.js'

# One git call, its output as bytes. $null when git is missing or this folder is not a work tree.
function Invoke-MaGit([string[]]$GitArgs) {
    $git = Get-Command git -ErrorAction SilentlyContinue; if (-not $git) { return $null }
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $git.Source; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.WorkingDirectory = $root
    $psi.Arguments = (@('-C', ('"' + $root + '"')) + @($GitArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } })) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $ms = New-Object IO.MemoryStream
    $errTask = $p.StandardError.ReadToEndAsync(); $p.StandardOutput.BaseStream.CopyTo($ms); [void]$p.WaitForExit(30000); [void]$errTask.Result
    if ($p.ExitCode -ne 0) { return $null }
    return ,($ms.ToArray())
}
# The file as git's index holds it (the ending that counts); the disk copy where git has no entry for it.
function Get-MaBytes([string]$Name) {
    $b = Invoke-MaGit @('cat-file', 'blob', (':' + $Name))
    if ($null -ne $b -and $b.Length) { return ,$b }
    return ,([IO.File]::ReadAllBytes((Join-Path $root $Name)))
}
function Get-MaText([string]$Name) { return [Text.Encoding]::UTF8.GetString((Get-MaBytes $Name)) }
# The words that would name the person or the machine running this, read from the machine at test time (never written in this public file): the
# user name, the machine name, the home folder's last part, git's user.name when it is set, and the clone folder's own name. A word shorter than
# 4 letters is left out (it would match inside ordinary words).
function Get-MaMachineWords {
    $w = @([Environment]::UserName, [Environment]::MachineName, (Split-Path $root -Leaf))
    foreach ($h in @([string]$HOME, [string]$env:USERPROFILE)) { if ($h.Trim()) { $w += (Split-Path $h.TrimEnd('\', '/') -Leaf) } }
    $g = Invoke-MaGit @('config', 'user.name'); if ($null -ne $g -and $g.Length) { $w += [Text.Encoding]::UTF8.GetString($g) }
    return @($w | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_.Length -ge 4 } | Sort-Object -Unique)
}
# The lines that run something (not comments: # for zsh, // for Swift and JavaScript).
function Get-MaCode([string]$Name) {
    $c = $(if ($Name -match '\.(swift|js)$') { '//' } else { '#' })
    return @((Get-MaText $Name) -split "`n" | Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith($c) })
}
# The text between "<<'TAG'" and the line "TAG" in the make script (a heredoc it writes into the app).
function Get-MaHeredoc([string]$Tag) {
    $lines = (Get-MaText $maMake) -split "`n"
    $from = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i].Contains("<<'$Tag'")) { $from = $i; break } }
    if ($from -lt 0) { throw "the make script has no heredoc <<'$Tag'" }
    $to = -1; for ($i = $from + 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -ceq $Tag) { $to = $i; break } }
    if ($to -lt 0) { throw "the heredoc $Tag has no end line" }
    return (($lines[($from + 1)..($to - 1)]) -join "`n") + "`n"
}
# The plist the make script writes, as XML (the DOCTYPE is not fetched: no network).
function Get-MaPlist {
    $s = New-Object Xml.XmlReaderSettings; $s.DtdProcessing = [Xml.DtdProcessing]::Ignore; $s.XmlResolver = $null
    $r = [Xml.XmlReader]::Create((New-Object IO.StringReader (Get-MaHeredoc 'CLIPSTUDIO_PLIST')), $s)
    try { $x = New-Object Xml.XmlDocument; $x.Load($r); return $x } finally { $r.Close() }
}
# A key's value node in the plist's top dict.
function Get-MaPlistValue($Xml, [string]$Key) {
    $k = $Xml.SelectSingleNode("/plist/dict/key[text()='$Key']"); if (-not $k) { return $null }
    $v = $k.NextSibling; while ($v -and $v.NodeType -ne [Xml.XmlNodeType]::Element) { $v = $v.NextSibling }
    return $v
}

Check 'the make script and both app hosts exist beside the start file' {
    foreach ($n in $maMake, $maStart, $maSwift, $maJs) { if (-not (Test-Path -LiteralPath (Join-Path $root $n) -PathType Leaf)) { throw "$n is missing" } } }

Check 'the make script is LF only, ASCII only, ends with a line ending, and its first line is the zsh shebang; the two hosts are ASCII' {
    foreach ($n in $maMake, $maSwift, $maJs) {
        $b = Get-MaBytes $n
        if ($b.Length -lt 500) { throw "$n is only $($b.Length) bytes" }
        $hi = @($b | Where-Object { $_ -gt 126 -or ($_ -lt 32 -and $_ -ne 10 -and $_ -ne 9 -and $_ -ne 13) }).Count; if ($hi) { throw "$n has $hi bytes that are not plain ASCII" }
    }
    $b = Get-MaBytes $maMake
    $cr = @($b | Where-Object { $_ -eq 13 }).Count; if ($cr) { throw "$cr carriage returns in $maMake" }
    if ($b[$b.Length - 1] -ne 10) { throw 'the last line has no line ending' }
    Equal ([Text.Encoding]::ASCII.GetString($b, 0, [Array]::IndexOf($b, [byte]10))) '#!/bin/zsh' }

Check 'git holds both zsh files executable (mode 100755) and LF, and .gitattributes pins *.command to LF' {
    if ((Get-MaText '.gitattributes') -notmatch '(?m)^\*\.command\s+text\s+eol=lf\s*$') { throw '.gitattributes does not pin *.command to LF' }
    foreach ($n in $maMake, $maStart) {
        $o = Invoke-MaGit @('ls-files', '-s', '--', $n)
        if ($null -eq $o -or -not $o.Length) { Skip "not a git work tree here, or $n is not in the index yet: its mode is not checked"; return }
        $line = [Text.Encoding]::ASCII.GetString($o).Trim(); if ($line -notmatch '^100755 ') { throw "the index says: $line" }
        $e = [Text.Encoding]::ASCII.GetString((Invoke-MaGit @('ls-files', '--eol', '--', $n))); if ($e -notmatch 'i/lf') { throw "the index copy of $n is not LF: $($e.Trim())" }
    } }

Check 'the Info.plist the make script writes is well-formed XML with the keys the Mac needs' {
    $x = Get-MaPlist
    if ($x.DocumentElement.Name -ne 'plist' -or $x.DocumentElement.GetAttribute('version') -ne '1.0') { throw 'the root is not <plist version="1.0">' }
    $want = [ordered]@{ CFBundleName = 'Clip Studio'; CFBundleDisplayName = 'Clip Studio'; CFBundleIdentifier = 'com.clipstudio.local'; CFBundleExecutable = 'Clip Studio'
        CFBundleIconFile = 'ClipStudio'; CFBundlePackageType = 'APPL'; CFBundleInfoDictionaryVersion = '6.0'; LSMinimumSystemVersion = '11.0' }
    foreach ($k in $want.Keys) { $v = Get-MaPlistValue $x $k; if (-not $v) { throw "no $k" }; if ($v.Name -ne 'string') { throw "$k is a <$($v.Name)>, not a <string>" }; Equal $v.InnerText $want[$k] }
    $hr = Get-MaPlistValue $x 'NSHighResolutionCapable'; if (-not $hr -or $hr.Name -ne 'true') { throw 'NSHighResolutionCapable is not <true/>' }
    $ats = Get-MaPlistValue $x 'NSAppTransportSecurity'; if (-not $ats -or $ats.Name -ne 'dict') { throw 'no NSAppTransportSecurity dict' }
    $lk = $ats.SelectSingleNode("key[text()='NSAllowsLocalNetworking']"); if (-not $lk) { throw 'no NSAllowsLocalNetworking' }
    $lv = $lk.NextSibling; while ($lv -and $lv.NodeType -ne [Xml.XmlNodeType]::Element) { $lv = $lv.NextSibling }; if ($lv.Name -ne 'true') { throw 'NSAllowsLocalNetworking is not true' }
    # every key once
    $keys = @($x.SelectNodes('/plist/dict/key') | ForEach-Object { $_.InnerText }); $dup = @($keys | Group-Object | Where-Object { $_.Count -gt 1 }); if ($dup.Count) { throw "a key twice: $($dup[0].Name)" } }

Check 'the oldest macOS is said the same in three places: the plist (11.0), the swiftc target (macos11.0), and the Swift file' {
    $make = (Get-MaCode $maMake) -join "`n"
    if ($make -notmatch [regex]::Escape('-target "${arch}-apple-macos11.0"')) { throw 'swiftc is not given -target <arch>-apple-macos11.0' }
    if ((Get-MaText $maSwift) -notmatch 'Oldest macOS: 11\.0') { throw 'the Swift file does not say its oldest macOS is 11.0' }
    Equal (Get-MaPlistValue (Get-MaPlist) 'LSMinimumSystemVersion').InnerText '11.0' }

Check 'swiftc is given the Mac''s SDK (-sdk from xcrun --show-sdk-path, asked once after swiftc was found), and with no SDK road b steps aside and says so' {
    $all = (Get-MaCode $maMake) -join "`n"
    $sdk = $all.IndexOf('SDK="$(/usr/bin/xcrun --show-sdk-path 2>/dev/null)"'); $sw = $all.IndexOf('SWIFTC="$(/usr/bin/xcrun --find swiftc 2>/dev/null)"')
    if ($sdk -lt 0) { throw 'the SDK is not asked of xcrun --show-sdk-path' }
    if ($sw -lt 0 -or $sdk -lt $sw) { throw 'the SDK is asked before swiftc was found' }
    if (@([regex]::Matches($all, [regex]::Escape('/usr/bin/xcrun --show-sdk-path'))).Count -ne 1) { throw 'the SDK is asked more than once' }
    $line = @((Get-MaCode $maMake) | Where-Object { $_.Contains('"$SWIFTC" -') })      # the line that runs swiftc (the others only test the variable)
    if ($line.Count -ne 1) { throw "$($line.Count) swiftc lines" }
    if ($line[0] -notmatch [regex]::Escape('"$SWIFTC" -sdk "$SDK" -O -swift-version 5 -target "${arch}-apple-macos11.0"')) { throw "the swiftc line is: $($line[0].Trim())" }
    if ($all -notmatch [regex]::Escape('if [[ -z "$SDK" ]]; then')) { throw 'road b does not step aside when there is no SDK' } }

Check 'road a''s applet: LSMinimumSystemVersion 11.0 is set and the ByArchitecture key deleted; every *UsageDescription key is removed by reading the plist (no list kept); signing comes after the last plist change' {
    $code = @(Get-MaCode $maMake); $all = $code -join "`n"
    $fa = $all.IndexOf('build_a() {'); $fc = $all.IndexOf('build_c() {'); if ($fa -lt 0 -or $fc -lt $fa) { throw 'build_a is not found before build_c' }
    $a = $all.Substring($fa, $fc - $fa)
    foreach ($w in '"$pb" -c "Delete :LSMinimumSystemVersionByArchitecture" "$pl"', '"$pb" -c "Delete :LSMinimumSystemVersion" -c "Add :LSMinimumSystemVersion string 11.0" "$pl"',
                   'for key in ${(f)"$(/usr/bin/plutil -p "$pl"', 'UsageDescription)', '"$pb" -c "Delete :$key" "$pl"', "/usr/bin/grep -q 'UsageDescription`"'") { if ($a.IndexOf($w) -lt 0) { throw "build_a is missing: $w" } }
    $listed = @([regex]::Matches($all, 'NS[A-Za-z]+UsageDescription') | ForEach-Object { $_.Value } | Sort-Object -Unique); if ($listed.Count) { throw "the keys are named one by one: $($listed -join ', ')" }
    # the one sign happens after every plist write and after the files that go in the app (clone-path, the marker), for roads a and b alike
    $sign = $all.IndexOf('/usr/bin/codesign -s - --force'); if ($sign -lt 0) { throw 'no ad hoc signing' }
    if (@([regex]::Matches($all, [regex]::Escape('/usr/bin/codesign'))).Count -ne 1) { throw 'codesign is run more than once' }
    $lastPb = $all.LastIndexOf('"$pb" -c'); $lastPl = $all.LastIndexOf('write_plist "$BUILD'); $cp = $all.IndexOf('> "$BUILD/Contents/Resources/clone-path"'); $mk = $all.IndexOf(': > "$BUILD/Contents/Resources/$MARKER_NAME"')
    foreach ($p in @(@('the last PlistBuddy change', $lastPb), @('the last write_plist', $lastPl), @('clone-path', $cp), @('the marker', $mk))) { if ($p[1] -lt 0 -or $p[1] -gt $sign) { throw "$($p[0]) ($($p[1])) is not before the signing ($sign)" } }
    $loop = $all.IndexOf('for R in $TRY; do'); if ($loop -lt 0 -or $loop -gt $sign) { throw 'the roads are not all built before the signing' } }

Check 'no Mac file names sudo, one person''s home folder, or the real Chrome / Edge profile' {
    foreach ($n in $maMake, $maStart, $maSwift, $maJs) {
        $t = Get-MaText $n; $code = (Get-MaCode $n) -join "`n"
        if ($code -match '(?<![\w-])sudo(?![\w-])') { throw "$n runs sudo" }
        foreach ($bad in @('/Users/', '/Volumes/', '/home/', '/private/var', 'C:\', 'D:\', 'E:\', '\Users\') + @(Get-MaMachineWords)) { if ($t.IndexOf($bad, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw "$n contains '$bad'" } }
        foreach ($bad in 'Library/Application Support/Google/Chrome', 'Application Support/Google', 'Application Support/Microsoft Edge') { if ($t.IndexOf($bad, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw "$n names the real browser profile: '$bad'" } }
    } }

Check 'every --app= is started with its own --user-data-dir, under Clip Studio''s own data folder, and Chrome comes before Edge' {
    $lines = @(Get-MaCode $maStart) + @(Get-MaCode $maMake)
    $apps = @($lines | Where-Object { $_.Contains('--app=') })
    if (-not $apps.Count) { throw 'no line starts a browser in app mode' }
    foreach ($l in $apps) { if (-not $l.Contains('"--user-data-dir=$PROFILE"')) { throw "this line has --app= without --user-data-dir=`$PROFILE: $($l.Trim())" } }
    $code = (Get-MaCode $maStart) -join "`n"
    if ($code -notmatch [regex]::Escape('PROFILE="$HOME/Library/Application Support/ClipStudio/AppWindow"')) { throw 'the profile is not ~/Library/Application Support/ClipStudio/AppWindow' }
    # Platform.ps1's data folder on a Mac is Library/Application Support, and "Post for me" keeps its own profile (BrowserProfile) beside it: not the same folder
    if ([IO.File]::ReadAllText((Join-Path $root 'Platform.ps1')) -notmatch [regex]::Escape("(Join-Path (Join-Path `$h 'Library') 'Application Support')")) { throw 'Platform.ps1''s Mac data folder is no longer Library/Application Support' }
    if ([IO.File]::ReadAllText((Join-Path $root 'Post-Queue-Model.ps1')) -notmatch "'ClipStudio'\) \`$\(if \(Test-ClipIsWindows\) \{ 'EdgeProfile' \} else \{ 'BrowserProfile' \}\)") { throw 'Post for me''s profile folder changed: check that AppWindow is still not it' }
    $ic = $code.IndexOf('Google Chrome.app'); $ie = $code.IndexOf('Microsoft Edge.app'); if ($ic -lt 0 -or $ie -lt 0 -or $ic -gt $ie) { throw "Chrome ($ic) is not looked for before Edge ($ie)" }
    foreach ($f in '--no-first-run', '--no-default-browser-check') { if ($apps[0].IndexOf($f) -lt 0) { throw "$f is missing" } }
    $m = [regex]::Match($apps[0], '--window-size=(\d+),(\d+)'); if (-not $m.Success) { throw 'no --window-size' }
    if ([int]$m.Groups[1].Value -lt 1448 -or [int]$m.Groups[2].Value -lt 860) { throw "the window $($m.Groups[1].Value) x $($m.Groups[2].Value) is smaller than the page's 1448 x 860" } }

Check 'the make script refuses a Clip Studio.app it did not make, removes only its own folders, never writes outside the target, and asks before nothing it installs' {
    $code = @(Get-MaCode $maMake); $all = $code -join "`n"
    $guard = $all.IndexOf('if [[ -e "$APP" && ! -f "$APP/Contents/Resources/$MARKER_NAME" ]]; then'); $rmApp = $all.IndexOf('/bin/rm -rf -- "$APP"')
    if ($guard -lt 0) { throw 'no marker check before an existing Clip Studio.app is touched' }
    if ($rmApp -lt 0 -or $rmApp -lt $guard) { throw 'the old app is removed before (or without) the marker check' }
    foreach ($m in [regex]::Matches($all, '/bin/rm -rf -- "([^"]+)"')) { if ($m.Groups[1].Value -notin '$APP', '$BUILD', '$set') { throw "it removes $($m.Groups[1].Value)" } }
    if ($all -notmatch [regex]::Escape('BUILD="$TO/.Clip Studio-making.app"') -or $all -notmatch [regex]::Escape('APP="$TO/Clip Studio.app"')) { throw 'the app or its build folder is not inside the target folder' }
    if ($all -notmatch [regex]::Escape('TO="$HOME/Applications"')) { throw 'the default target is not ~/Applications' }
    foreach ($m in [regex]::Matches($all, '(?<![<>&])>\|? *"([^"]+)"')) { $t = $m.Groups[1].Value; if (-not ($t.StartsWith('$BUILD') -or $t.StartsWith('$TO/') -or $t -eq '$1')) { throw "it writes to $t" } }
    if ($all -notmatch [regex]::Escape(': > "$BUILD/Contents/Resources/$MARKER_NAME"')) { throw 'the marker is not written into the app' }
    if ($all -match 'xcode-select --install|softwareupdate|brew install|curl |/usr/bin/curl') { throw 'it installs or downloads something' }
    # xcrun is asked only after xcode-select -p named a folder that exists (a bare xcrun offers to install the Command Line Tools)
    $xs = $all.IndexOf('DEVDIR="$(/usr/bin/xcode-select -p'); $xr = $all.IndexOf('/usr/bin/xcrun'); $gd = $all.IndexOf('if [[ -n "$DEVDIR" && -d "$DEVDIR" ]]; then')
    if ($xs -lt 0 -or $gd -lt 0 -or $xr -lt 0 -or -not ($xs -lt $gd -and $gd -lt $xr)) { throw "xcrun is not guarded by xcode-select -p ($xs $gd $xr)" }
    if ($all -notmatch [regex]::Escape('/usr/bin/codesign -s - --force')) { throw 'the app is not signed ad hoc' } }

Check 'the roads: auto tries b, then a, then c; --road takes only auto, a, b, c; each road builds from its own file; the icon is read from Mac/ClipStudio-icon.png first' {
    $all = (Get-MaCode $maMake) -join "`n"
    if ($all -notmatch [regex]::Escape('auto) TRY=(b a c) ;;')) { throw 'auto is not b, a, c' }
    if ($all -notmatch [regex]::Escape('[[ "$2" == (auto|a|b|c) ]]')) { throw '--road is not held to auto|a|b|c' }
    foreach ($w in 'build_a()', 'build_b()', 'build_c()', '"$HERE/Mac/ClipStudioHost.swift"', '"$HERE/Mac/ClipStudioHost.js"', '/usr/bin/osacompile -l JavaScript -s -o "$BUILD"', '-framework Cocoa -framework WebKit', '/usr/bin/iconutil -c icns', '/usr/bin/sips') {
        if ($all.IndexOf($w) -lt 0) { throw "'$w' is missing" } }
    $i1 = $all.IndexOf('"Mac/ClipStudio-icon.png"'); $i2 = $all.IndexOf('"Splitter/ClipSplitter.png"'); if ($i1 -lt 0 -or $i2 -lt 0 -or $i1 -gt $i2) { throw 'the designer''s picture is not read first' }
    if (-not (Test-Path -LiteralPath (Join-Path $root 'Splitter/ClipSplitter.png'))) { throw 'Splitter/ClipSplitter.png, the stand-in picture, is gone' }
    # road c's launcher (a heredoc) hands over to the start file and says plainly when the folder has moved
    $l = Get-MaHeredoc 'CLIPSTUDIO_LAUNCHER'
    if (-not $l.StartsWith("#!/bin/zsh`n")) { throw 'the launcher does not start with the zsh shebang' }
    if ($l -notmatch [regex]::Escape('exec /bin/zsh "$CLONE/Start-ClipStudioWeb.command" --app-window')) { throw 'the launcher does not run the start file --app-window' }
    if ($l -notmatch [regex]::Escape("Clip Studio's folder has moved. Run Make-ClipStudioApp.command again from the new place.")) { throw 'the moved-folder line is not the agreed words' }
    if ($l -notmatch [regex]::Escape('../Resources/clone-path')) { throw 'the launcher does not read the folder from Resources/clone-path' } }

Check 'the designer''s icon Mac/ClipStudio-icon.png is there, is a PNG and is 1024 x 1024 (read from its IHDR bytes), so every .icns size is made from it' {
    $p = Join-Path $root 'Mac/ClipStudio-icon.png'
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw 'Mac/ClipStudio-icon.png is missing (the Splitter stand-in would be used)' }
    $b = [IO.File]::ReadAllBytes($p)
    if ($b.Length -lt 33) { throw "only $($b.Length) bytes" }
    $sig = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A); for ($i = 0; $i -lt 8; $i++) { if ($b[$i] -ne $sig[$i]) { throw 'it does not start with the PNG signature' } }
    if ([Text.Encoding]::ASCII.GetString($b, 12, 4) -cne 'IHDR') { throw 'the first chunk is not IHDR' }
    $w = ([int]$b[16] -shl 24) -bor ([int]$b[17] -shl 16) -bor ([int]$b[18] -shl 8) -bor [int]$b[19]
    $h = ([int]$b[20] -shl 24) -bor ([int]$b[21] -shl 16) -bor ([int]$b[22] -shl 8) -bor [int]$b[23]
    Equal "$w x $h" '1024 x 1024' }

Check 'the start file has every verb the hosts call, and the hosts call only those' {
    $start = (Get-MaCode $maStart) -join "`n"
    foreach ($v in '--serve-only', '--app-window', '--jobs', '--stop', '--stop-when-idle', '--watch-idle') { if ($start -notmatch ('(?m)^\s*' + [regex]::Escape($v) + '\)\s')) { throw "the start file has no case for $v" } }
    foreach ($n in $maSwift, $maJs) {
        $code = (Get-MaCode $n) -join "`n"
        $used = @([regex]::Matches($code, '[''"](--[a-z-]+)[''"]') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        foreach ($u in $used) { if ($u -notin '--serve-only', '--jobs', '--stop', '--stop-when-idle') { throw "$n calls $u, which is not an app verb" } }
        foreach ($need in '--serve-only', '--jobs', '--stop', '--stop-when-idle') { if ($used -notcontains $need) { throw "$n never calls $need" } }
        if ($code -notmatch '/clone-path') { throw "$n does not read Resources/clone-path" }
        if ($code -notmatch [regex]::Escape("Clip Studio's folder has moved. Run Make-ClipStudioApp.command again from the new place.")) { throw "$n does not say the moved-folder line" }
        foreach ($w in 'Keep working and quit when done', 'Stop it and quit', 'Cancel', '/api/jobs/cancel', 'cs-form', 'X-Clip-Form') { if ($code.IndexOf($w) -lt 0) { throw "$n is missing '$w' (the quit rule)" } }
    } }

Check 'what the hosts and the start file use is in the server: GET /api/jobs, POST /api/jobs/cancel, the X-Clip-Token reading header, the cs-form meta and X-Clip-Form' {
    $jobs = [IO.File]::ReadAllText((Join-Path $root 'Routes/jobs.ps1')); $core = [IO.File]::ReadAllText((Join-Path $root 'Serve-Core.ps1'))
    if ($jobs -notmatch [regex]::Escape("Register-ClipRoute -Method GET -Page jobs -Path '/api/jobs' ")) { throw 'GET /api/jobs is gone' }
    if ($jobs -notmatch [regex]::Escape("Register-ClipRoute -Method POST -Page jobs -Path '/api/jobs/cancel'")) { throw 'POST /api/jobs/cancel is gone' }
    if ($jobs -notmatch [regex]::Escape('$id = [string]$R.Body.id')) { throw 'the cancel route no longer reads { id }' }
    if ($core -notmatch [regex]::Escape("`$tok = [string]`$req.Headers['X-Clip-Token']")) { throw 'X-Clip-Token is no longer a reading token' }
    if ($core -notmatch [regex]::Escape('<meta name="cs-form" content="')) { throw 'the page no longer carries the cs-form meta' }
    if ($core -notmatch [regex]::Escape("Test-ClipFormToken ([string]`$req.Headers['X-Clip-Form'])")) { throw 'the write guard no longer reads X-Clip-Form' }
    if ((Get-MaText $maStart) -notmatch [regex]::Escape('-H "X-Clip-Token: $tok" "$base/api/jobs"')) { throw 'the start file does not read /api/jobs with X-Clip-Token' } }

Check 'the start file''s reading of /api/jobs finds the running jobs in what the server''s JSON writer gives (Get-ClipJobView''s key order, ConvertTo-Json -Compress here)' {
    $core = [IO.File]::ReadAllText((Join-Path $root 'Serve-Core.ps1'))
    if ($core -notmatch [regex]::Escape('[ordered]@{ Id = $j.Id; Kind = $j.Kind; Page = $j.Page; State = $j.State;')) { throw 'Get-ClipJobView no longer starts Id, Kind, Page, State' }
    if ($core -notmatch [regex]::Escape('ConvertTo-Json -InputObject $Data -Depth 10 -Compress')) { throw 'Send-Json no longer writes compressed JSON' }
    $m = [regex]::Match((Get-MaText $maStart), "(?m)^\s*re='([^']+)'"); if (-not $m.Success) { throw 'the start file has no re=''...'' line' }
    $re = $m.Groups[1].Value
    $one = [ordered]@{ Id = 'a1b2'; Kind = 'home.process'; Page = 'home'; State = 'running'; Pid = 41; ExitCode = $null; Started = '2026-11-29T10:00:00'; Seconds = 3.5; Progress = 'step 2 of 5'; Result = $null; Note = 'x' }
    $two = [ordered]@{ Id = 'c3d4'; Kind = 'review.make'; Page = 'review'; State = 'done'; Pid = 42; ExitCode = 0; Started = '2026-11-29T09:00:00'; Seconds = 9; Progress = ''; Result = [ordered]@{ State = 'running' }; Note = '' }
    $three = [ordered]@{ Id = 'e5f6'; Kind = 'editor.make'; Page = 'editor'; State = 'running'; Pid = 43; ExitCode = $null; Started = '2026-11-29T10:01:00'; Seconds = 1; Progress = ''; Result = $null; Note = '' }
    $json = ConvertTo-Json -InputObject @($one, $two, $three) -Depth 10 -Compress
    $found = @([regex]::Matches($json, $re) | ForEach-Object { $_.Groups[2].Value + ' ' + $_.Groups[1].Value })
    Equal ($found -join '|') 'home.process a1b2|editor.make e5f6'
    $none = ConvertTo-Json -InputObject @($two) -Depth 10 -Compress; if ([regex]::IsMatch($none, $re)) { throw 'a finished job was read as running' } }

Check 'the quit question names real jobs: every kind it puts into words is a job kind the server registers' {
    $t = Get-MaText $maStart
    $kinds = @([regex]::Matches($t, '(?m)^\s+([a-z.|-]+)\)\s+w=') | ForEach-Object { $_.Groups[1].Value -split '\|' } | Where-Object { $_ -notmatch '\*' })
    if ($kinds.Count -lt 4) { throw "only $($kinds.Count) kinds found" }
    $reg = @(Get-ChildItem -LiteralPath (Join-Path $root 'Routes') -Filter *.ps1 | ForEach-Object { [regex]::Matches([IO.File]::ReadAllText($_.FullName), 'Register-ClipJob -Page (\S+) -Name (\S+)') | ForEach-Object { $_.Groups[1].Value + '.' + $_.Groups[2].Value } })
    foreach ($k in $kinds) { if ($reg -notcontains $k) { throw "'$k' is not a job kind the server registers" } } }

Check 'the start file stops only Clip Studio''s own server and only the one it began; the plain double-click keeps opening the default browser' {
    $code = (Get-MaCode $maStart) -join "`n"
    if ($code -notmatch [regex]::Escape('[[ "$cmd" == *Serve-ClipStudio.ps1*"-Instance main"* ]]')) { throw 'is_our_server does not check the command line' }
    if ($code -notmatch [regex]::Escape('if [[ "$(info_pid)" == "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then OURS="$SERVER_PID"; fi')) { throw 'OURS is not set from the one-copy file naming the process this start began' }
    foreach ($m in [regex]::Matches($code, 'kill -(TERM|KILL) "\$([A-Za-z_]+)"')) { if ($m.Groups[2].Value -notin 'pid', 'WINDOW_PID') { throw "it sends $($m.Groups[1].Value) to `$$($m.Groups[2].Value)" } }
    if ($code -notmatch [regex]::Escape('if is_our_server "$pid"; then')) { throw 'stop_server does not check is_our_server first' }
    if ($code -notmatch '(?m)^\s*/usr/bin/open "\$URL"$') { throw 'the plain start no longer opens the default browser' }
    if ($code -notmatch [regex]::Escape('trap on_quit TERM INT HUP')) { throw 'road c does not trap TERM, INT and HUP' }
    # the token never goes on a command line (others can read command lines): --jobs and the watcher take a pid only, and read the address from the one-copy file
    foreach ($l in (Get-MaCode $maStart) + (Get-MaCode $maSwift) + (Get-MaCode $maJs)) { if ($l -match '--(jobs|stop|stop-when-idle|watch-idle)\b' -and $l -match '\$URL|\burl\b|\?t=') { throw "a verb is given the address: $($l.Trim())" } } }

Check 'the Swift host: a real Mac app (menu with Cut / Copy / Paste / Select All and Quit, its own window titled Clip Studio at least 1448 x 860 when the screen has room, frame kept), the page''s panels, outside links to the default browser' {
    $s = (Get-MaCode $maSwift) -join "`n"
    foreach ($w in 'import Cocoa', 'import WebKit', 'NSApplication.shared', 'setActivationPolicy(.regular)', '"Clip Studio"', 'setFrameAutosaveName', 'applicationShouldTerminate', '.terminateLater',
                   'applicationShouldHandleReopen', 'windowShouldClose', 'runJavaScriptAlertPanelWithMessage', 'runJavaScriptConfirmPanelWithMessage', 'runJavaScriptTextInputPanelWithPrompt',
                   'runOpenPanelWith', 'createWebViewWith', 'decidePolicyFor navigationAction', 'NSWorkspace.shared.open', 'mediaTypesRequiringUserActionForPlayback = []',
                   'callAsyncJavaScript', 'Starting Clip Studio...', 'URL(fileURLWithPath: "/bin/zsh")') { if ($s.IndexOf($w) -lt 0) { throw "'$w' is missing" } }
    foreach ($k in @(@('Cut', 'x'), @('Copy', 'c'), @('Paste', 'v'), @('Select All', 'a'), @('Quit Clip Studio', 'q'), @('Undo', 'z'), @('Minimize', 'm'))) {
        if ($s -notmatch ('addItem\(withTitle: "' + [regex]::Escape($k[0]) + '", action: [^,]+, keyEquivalent: "' + $k[1] + '"\)')) { throw "the menu has no $($k[0]) on Cmd+$($k[1])" } }
    $m = [regex]::Match($s, 'min\((\d+), room\.width[^)]*\), height: min\((\d+), room\.height'); if (-not $m.Success) { throw 'the window size is not read' }
    if ([int]$m.Groups[1].Value -lt 1448 -or [int]$m.Groups[2].Value -lt 860) { throw "the window $($m.Groups[1].Value) x $($m.Groups[2].Value) is smaller than 1448 x 860" }
    if ($s -match 'Process\(\)[\s\S]*Terminal') { throw 'the host names Terminal' }
    $braces = ($s.ToCharArray() | Where-Object { $_ -eq '{' }).Count - ($s.ToCharArray() | Where-Object { $_ -eq '}' }).Count; if ($braces) { throw "the braces do not pair ($braces)" } }

Check 'the JavaScript host parses as JavaScript-like source (balanced brackets) and builds its window and view the same way' {
    $j = Get-MaText $maJs
    foreach ($w in "ObjC.import('Cocoa')", "ObjC.import('WebKit')", 'function run()', 'function quit()', 'WKWebView', "win.title = 'Clip Studio'", 'setFrameAutosaveName', 'NSWorkspace') { if ($j.IndexOf($w) -lt 0) { throw "'$w' is missing" } }
    $code = (Get-MaCode $maJs) -join "`n"
    # brackets outside strings and regex literals: a rough check, by removing quoted strings first
    $bare = [regex]::Replace($code, "'(?:[^'\\\n]|\\.)*'|`"(?:[^`"\\\n]|\\.)*`"|/(?:[^/\\\n]|\\.)+/[gimsuy]*(?=[),;.])", "''")
    foreach ($p in @(@('{', '}'), @('(', ')'), @('[', ']'))) { $d = ($bare.ToCharArray() | Where-Object { $_ -eq $p[0] }).Count - ($bare.ToCharArray() | Where-Object { $_ -eq $p[1] }).Count; if ($d) { throw "$($p[0]) $($p[1]) do not pair ($d)" } }
    $m = [regex]::Match($code, 'Math\.min\((\d+), room\.width[^)]*\), h = Math\.min\((\d+), room\.height'); if (-not $m.Success -or [int]$m.Groups[1].Value -lt 1448 -or [int]$m.Groups[2].Value -lt 860) { throw 'the window is not at least 1448 x 860' } }

Check 'zsh -n finds no syntax error in the two zsh files and road c''s launcher (only where zsh exists; the PC has none)' {
    $z = Get-Command zsh -ErrorAction SilentlyContinue
    if (-not $z) { Skip 'there is no zsh on this machine: zsh -n is not run (a real Mac must do it)'; return }
    foreach ($pair in @(@($maMake, (Get-MaBytes $maMake)), @($maStart, (Get-MaBytes $maStart)), @('launcher', [Text.Encoding]::ASCII.GetBytes((Get-MaHeredoc 'CLIPSTUDIO_LAUNCHER'))))) {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-macapp-' + [Guid]::NewGuid().ToString('N') + '.zsh')
        try { [IO.File]::WriteAllBytes($tmp, $pair[1]); $out = & $z.Source -n $tmp 2>&1; if ($LASTEXITCODE -ne 0) { throw "zsh -n on $($pair[0]) said: $out" } }
        finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } } }

Check 'bash -n (Git for Windows) on the two zsh files and the launcher: REPORTED only, never a pass or a fail (bash is not zsh)' {
    $bash = 'C:\Program Files\Git\bin\bash.exe'; $script:maBashNotes = @()
    if (-not (Test-Path -LiteralPath $bash)) { Skip 'Git for Windows'' bash is not here: bash -n is not run'; return }
    foreach ($pair in @(@($maMake, (Get-MaBytes $maMake)), @($maStart, (Get-MaBytes $maStart)), @('launcher', [Text.Encoding]::ASCII.GetBytes((Get-MaHeredoc 'CLIPSTUDIO_LAUNCHER'))))) {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-macapp-' + [Guid]::NewGuid().ToString('N') + '.sh')
        try {
            [IO.File]::WriteAllBytes($tmp, $pair[1])
            # started as a process (not with &): Windows PowerShell 5.1 turns a native program's stderr into errors, which would stop this script
            $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $bash; $psi.Arguments = '-n "' + $tmp + '"'; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
            $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $pr = [Diagnostics.Process]::Start($psi); $eT = $pr.StandardError.ReadToEndAsync(); [void]$pr.StandardOutput.ReadToEnd(); [void]$pr.WaitForExit(30000)
            $said = (($eT.Result -split "`n") | Where-Object { $_.Trim() } | Select-Object -First 1); if ($said) { $said = $said.Replace($tmp, $pair[0]).Trim() }
            if ($pr.ExitCode -eq 0) { $script:maBashNotes += "        bash -n $($pair[0]): no complaint (bash, not zsh)" } else { $script:maBashNotes += "        bash -n $($pair[0]): bash says: $said (bash, not zsh: expected where zsh-only syntax is)" }
        } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } } }

foreach ($maNote in @($script:maBashNotes)) { Write-Output $maNote }      # what bash said (the row above cannot print from inside its check)
if ($maAlone) { Write-Output ''; Write-Output "  $($script:pass) passed, $($script:fail) failed, $(@($script:skipNotes).Count) skipped"; if ($script:fail) { exit 1 } }
