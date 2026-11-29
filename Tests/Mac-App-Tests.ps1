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
    foreach ($m in [regex]::Matches($all, '(?<![<>&])>\|? *"([^"]+)"')) { $t = $m.Groups[1].Value; if (-not ($t.StartsWith('$BUILD') -or $t.StartsWith('$TO/') -or $t.StartsWith('$RUN/') -or $t -eq '$1')) { throw "it writes to $t" } }
    # the self-test's run folder ($RUN) is inside the target folder, and is set in one place only
    $runSet = @([regex]::Matches($all, '(?m)^\s*RUN="([^"]*)"') | ForEach-Object { $_.Groups[1].Value }); if ($runSet.Count -ne 1 -or -not $runSet[0].StartsWith('$TO/')) { throw "RUN is set as: $($runSet -join ' | ')" }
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
    if ($code -notmatch [regex]::Escape('is_our_server "$pid" || return 1')) { throw 'running_url trusts any running process the one-copy file names (M20)' }
    if ($code -notmatch '(?m)^\s*/usr/bin/open "\$URL"$') { throw 'the plain start no longer opens the default browser' }
    if ($code -notmatch [regex]::Escape('trap on_quit TERM INT HUP')) { throw 'road c does not trap TERM, INT and HUP' }
    # the token never goes on a command line (others can read command lines): --jobs and the watcher take a pid only, and read the address from the one-copy file
    foreach ($l in (Get-MaCode $maStart) + (Get-MaCode $maSwift) + (Get-MaCode $maJs)) { if ($l -match '--(jobs|stop|stop-when-idle|watch-idle)\b' -and $l -match '\$URL|\burl\b|\?t=') { throw "a verb is given the address: $($l.Trim())" } } }

Check 'the Swift host: a real Mac app (menu with Cut / Copy / Paste / Select All and Quit, its own window titled Clip Studio at least 1448 x 860 when the screen has room, frame kept), the page''s panels, outside links to the default browser' {
    $s = (Get-MaCode $maSwift) -join "`n"
    foreach ($w in 'import Cocoa', 'import WebKit', 'NSApplication.shared', 'setActivationPolicy(.regular)', '"Clip Studio"', 'setFrameAutosaveName', 'applicationShouldTerminate', '.terminateLater',
                   'applicationShouldHandleReopen', 'windowShouldClose', 'runJavaScriptAlertPanelWithMessage', 'runJavaScriptConfirmPanelWithMessage', 'runJavaScriptTextInputPanelWithPrompt',
                   'runOpenPanelWith', 'createWebViewWith', 'decidePolicyFor navigationAction', 'NSWorkspace.shared.open', 'mediaTypesRequiringUserActionForPlayback = []',
                   'callAsyncJavaScript', 'say("Starting...")', 'Engine.tool("/bin/zsh", [folder + "/Start-ClipStudioWeb.command"] + args') { if ($s.IndexOf($w) -lt 0) { throw "'$w' is missing" } }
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

# ---------- the no-hands self-test (piece M21): Mac/ClipStudioHost.swift's SelfTest and Make-ClipStudioApp.command --self-test ----------
# The Swift host's code lines from "final class SelfTest" to the line before the top-level start ("let startedAt"), and the rest of the host.
function Get-MaSelfTestPart {
    $s = (Get-MaCode $maSwift) -join "`n"
    $a = $s.IndexOf('final class SelfTest {'); $b = $s.IndexOf('let startedAt = Date()')
    if ($a -lt 0 -or $b -lt $a) { throw 'the Swift host has no SelfTest class before its start lines' }
    return @{ Test = $s.Substring($a, $b - $a); Host = $s.Substring(0, $a); Start = $s.Substring($b); All = $s }
}
# The make script's run_selftest function (its code lines from "run_selftest() {" to the first line that is only "}").
function Get-MaRunSelftest {
    $lines = @(Get-MaCode $maMake); $from = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^run_selftest\(\) \{') { $from = $i; break } }
    if ($from -lt 0) { throw 'the make script has no run_selftest function' }
    for ($i = $from + 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\}\s*$') { return (($lines[$from..$i]) -join "`n") } }
    throw 'run_selftest has no end line'
}

Check 'the self-test is reachable only behind CLIPSTUDIO_SELFTEST: one reading of it, nil when unset, one SelfTest made, and every use in the host is optional' {
    $p = Get-MaSelfTestPart
    if (@([regex]::Matches($p.All, '"CLIPSTUDIO_SELFTEST"')).Count -ne 1) { throw 'CLIPSTUDIO_SELFTEST is read other than once' }
    if (@([regex]::Matches($p.All, 'ProcessInfo\.processInfo\.environment')).Count -ne 1) { throw 'the environment is read in more than one place' }
    if ($p.Test -notmatch [regex]::Escape('guard let report = env["CLIPSTUDIO_SELFTEST"], !report.isEmpty else { return nil }')) { throw 'an unset or empty CLIPSTUDIO_SELFTEST does not give nil' }
    if (@([regex]::Matches($p.All, '(?<![\w.])SelfTest\(')).Count -ne 1) { throw 'a SelfTest is made in more than one place' }
    $g = $p.Test.IndexOf('env["CLIPSTUDIO_SELFTEST"]'); $mk = $p.Test.IndexOf('return SelfTest(report:'); if ($mk -lt $g) { throw 'the SelfTest is made before the variable is read' }
    if (@([regex]::Matches($p.All, 'SelfTest\.fromEnvironment\(')).Count -ne 1 -or $p.Start -notmatch [regex]::Escape('let startTest = SelfTest.fromEnvironment(mainAt: startedAt)')) { throw 'fromEnvironment is not called once, at the start' }
    if ($p.Start -notmatch [regex]::Escape('if let st = startTest { st.app = delegate; delegate.selfTest = st }')) { throw 'the delegate is not given the self-test only when there is one' }
    if (@([regex]::Matches($p.Host, 'selfTest\s*=(?!=)')).Count -ne 0) { throw 'the host sets selfTest itself' }
    if ($p.Host -notmatch 'var selfTest: SelfTest\?') { throw 'the host''s selfTest is not an optional' }
    if ($p.All -match 'selfTest!|startTest!') { throw 'the self-test is force-unwrapped somewhere' }
    # every use of selfTest in the host: selfTest?. / if let st = selfTest / selfTest == nil / selfTest != nil
    foreach ($m in [regex]::Matches($p.Host, 'selfTest(?!: SelfTest\?)(.{0,8})')) { $after = $m.Groups[1].Value; if ($after -notmatch '^(\?\.|\s*[=!]=\s*nil|\s*\{|\s*,|\s*$)') { throw "selfTest is used plainly: selfTest$after" } } }

Check 'the self-test refuses (exit code 3, one line in the report) without CLIPSTUDIO_RECORDINGS, or with his own folder named there, before anything opens' {
    $t = (Get-MaSelfTestPart).Test
    $f = $t.IndexOf('static func fromEnvironment('); $e = $t.IndexOf('init(report:'); if ($f -lt 0 -or $e -lt $f) { throw 'fromEnvironment is not found' }
    $fe = $t.Substring($f, $e - $f)
    $r = $fe.IndexOf('env["CLIPSTUDIO_RECORDINGS"]'); $empty = $fe.IndexOf('if rec.isEmpty {'); $x3 = $fe.LastIndexOf('exit(3)'); $mk = $fe.IndexOf('return SelfTest(report:')
    if ($r -lt 0 -or $empty -lt $r -or $x3 -lt $empty -or $mk -lt $x3) { throw "the order is not: read CLIPSTUDIO_RECORDINGS, refuse when empty, exit 3, then make the test ($r $empty $x3 $mk)" }
    if ($fe -notmatch [regex]::Escape('[home, home + "/Movies", home + "/Movies/Clip Studio"].contains(recStd)')) { throw 'his own folders are not refused' }
    $refuse = $fe.Substring($empty, $x3 - $empty); foreach ($w in '"step": "refused"', 'fh.write(line)', 'fsync(fh.fileDescriptor)') { if ($refuse.IndexOf($w) -lt 0) { throw "the refusal does not write '$w'" } }
    # it is decided at the start, before the app and its window exist
    $s = (Get-MaSelfTestPart).Start; if ($s.IndexOf('SelfTest.fromEnvironment') -gt $s.IndexOf('NSApplication.shared')) { throw 'the refusal comes after the app is made' } }

Check 'the self-test saves the clipboard (every item and type, as bytes) before its first copy and puts it back after the last, and at the end or a timeout' {
    $t = (Get-MaSelfTestPart).Test
    foreach ($w in 'pb.pasteboardItems', 'item.data(forType: t)', 'savedClip = all', '_ = pb.clearContents()', 'it.setData(d, forType: t)', 'pb.writeObjects(items)', 'back[i].data(forType: t) != it.data(forType: t)') { if ($t.IndexOf($w) -lt 0) { throw "'$w' is missing" } }
    $order = @('("edit-keys", self.stepEditKeys)', '("page-copy-api", self.stepPageCopyApi)', '("page-copy-fallback", self.stepPageCopyFallback)', '("clipboard-restored", self.stepClipboardRestore)') | ForEach-Object { $t.IndexOf($_) }
    for ($i = 0; $i -lt $order.Count; $i++) { if ($order[$i] -lt 0 -or ($i -and $order[$i] -lt $order[$i - 1])) { throw 'the steps are not: edit keys, page copy (api), page copy (fallback), clipboard back' } }
    # the edit keys copy only after saveClipboard answered; the page-copy steps only when something was saved
    $ek = $t.Substring($t.IndexOf('func stepEditKeys('), $t.IndexOf('func removeTestBox(') - $t.IndexOf('func stepEditKeys('))
    if ($ek.IndexOf('saveClipboard {') -lt 0 -or $ek.IndexOf('saveClipboard {') -gt $ek.IndexOf('self.editPass(')) { throw 'the edit keys run before the clipboard is saved' }
    foreach ($fn in 'func stepPageCopyApi(', 'func stepPageCopyFallback(') { $b = $t.Substring($t.IndexOf($fn), 600); if ($b.IndexOf('guard savedClip != nil else') -lt 0 -or $b.IndexOf('guard savedClip != nil else') -gt $b.IndexOf('clearContents')) { throw "$fn may touch the clipboard without a saved copy" } }
    foreach ($fn in 'func end()', 'func abort(') { $b = $t.Substring($t.IndexOf($fn), 400); if ($b.IndexOf('restoreClipboard()') -lt 0) { throw "$fn does not put the clipboard back" } }
    if ($t -notmatch 'accessBehavior') { throw 'macOS''s clipboard setting is not asked' } }

Check 'no dialog in the self-test: no alert, panel or browser in SelfTest, and every alert, panel and outside link in the host has a self-test answer first' {
    $p = Get-MaSelfTestPart
    foreach ($w in 'NSAlert', 'runModal', 'beginSheetModal', 'NSOpenPanel', 'NSSavePanel', 'NSWorkspace.shared.open', 'orderFrontStandardAboutPanel') { if ($p.Test.IndexOf($w) -ge 0) { throw "SelfTest uses $w" } }
    foreach ($m in [regex]::Matches($p.Host, 'NSAlert\(\)|NSOpenPanel\(\)|NSWorkspace\.shared\.open\(')) {
        $fn = $p.Host.LastIndexOf('func ', $m.Index); if ($fn -lt 0) { throw "$($m.Value) is outside a function" }
        if ($p.Host.Substring($fn, $m.Index - $fn) -notmatch 'if let st = (self\.)?selfTest \{') { throw "$($m.Value) at $($m.Index) has no self-test answer before it in its function" } } }

Check 'the self-test writes one JSON line a step and flushes it (fsync) at once; its timeouts are 20 s a step and 90 s in all; exit codes 0, 1, 3, 4' {
    $t = (Get-MaSelfTestPart).Test
    $w = $t.Substring($t.IndexOf('func write('), $t.IndexOf('func markOnce(') - $t.IndexOf('func write('))
    $writes = @([regex]::Matches($w, '\b(json|tx)\.write\(')).Count; $syncs = @([regex]::Matches($w, 'fsync\((json|tx)\.fileDescriptor\)')).Count
    if ($writes -ne 2 -or $syncs -ne 2) { throw "the write function has $writes writes and $syncs fsyncs" }
    if ($w.IndexOf('json.write(line)') -gt $w.IndexOf('fsync(json.fileDescriptor)')) { throw 'the report line is synced before it is written' }
    foreach ($h in 'json', 'tx', 'fh') { if (@([regex]::Matches($t, '\b' + $h + '\.write\(')).Count -ne 1) { throw "the report handle $h is written in more than one place" } }
    if (@([regex]::Matches($t, 'FileHandle\(forWritingAtPath')).Count -ne 2) { throw 'a file handle other than the report and its words copy is opened' }
    foreach ($x in 'JSONSerialization.data(withJSONObject: d, options: [.sortedKeys])', 'd["step"] = step; d["ok"] = ok; d["detail"] = detail; d["ms"] = t', 'asyncAfter(deadline: .now() + 20)', 'asyncAfter(deadline: .now() + 90)', 'exit(failed ? 1 : 0)', 'exit(3)', 'exit(4)') { if ($t.IndexOf($x) -lt 0) { throw "'$x' is missing" } }
    if ($t -match 'exit\((?!3\)|4\)|failed \? 1 : 0\))') { throw 'an exit code other than 0, 1, 3 or 4' } }

Check 'the self-test quits through the Quit item''s own menu (from the run loop, not a GCD block), and the quit writes a line at every stage before the exit; quit while starting stops the engine the start began' {
    $p = Get-MaSelfTestPart
    if ($p.Test -notmatch [regex]::Escape('AppDelegate.onMain { f.0.performActionForItem(at: f.1) }') -or $p.Test -notmatch [regex]::Escape('it.action == #selector(NSApplication.terminate(_:))')) { throw 'the Quit item is not found by its action and performed through its menu from the run loop' }
    $q = $p.Host.Substring($p.Host.IndexOf('func replyQuit('), $p.Host.IndexOf('func applicationWillTerminate(') - $p.Host.IndexOf('func replyQuit('))
    foreach ($x in '"quit-entered"', '"quit-jobs-asked"', '"quit-jobs-answer"', '"quit-replied"', '"quit-watch"') { if ($q.IndexOf($x) -lt 0) { throw "the quit rule does not write $x" } }
    $so = $p.Test.Substring($p.Test.IndexOf('func stopOwnEngine('), $p.Test.IndexOf('func begin()') - $p.Test.IndexOf('func stopOwnEngine('))
    foreach ($x in '"quit-stop-check"', '"quit-stop-checked"', '"quit-stop-sent"', '"quit-stop-result"') { if ($so.IndexOf($x) -lt 0) { throw "the self-test's stop does not write $x" } }
    if ($so.IndexOf('"quit-stop-sent"') -gt $so.IndexOf('e.run(["--stop", pid]')) { throw 'the stop is not written down before it is sent' }
    if ($q.IndexOf('if let st = selfTest {') -lt 0 -or $q.IndexOf('if let st = selfTest {') -gt $q.IndexOf('let a = NSAlert()')) { throw 'the self-test answer does not come before the quit question' }
    if ($p.Host -notmatch [regex]::Escape('func applicationWillTerminate(_ note: Notification) {') -or $p.Host -notmatch [regex]::Escape('selfTest?.end()')) { throw 'the exit code is not set as the app ends' }
    # every reply to the quit goes through replyQuit (once), but the one "Cancel"; every stage that waits arms a watch first
    $replies = @([regex]::Matches($q, 'NSApp\.reply\(toApplicationShouldTerminate: (true|false)\)') | ForEach-Object { $_.Groups[1].Value }); if (($replies -join ',') -ne 'true,false') { throw "the quit replies other than once through replyQuit and once for Cancel: $($replies -join ',')" }
    foreach ($w in 'armQuitWatch(75, "the start")', 'armQuitWatch(20, "the jobs question and the stop")', 'armQuitWatch(45, ', 'e.run(["--jobs", pid], timeout: 3)', 'e.run([verb, pid], timeout: 10, endOnTimeout: false)', 'exit(hard)') { if ($q.IndexOf($w) -lt 0) { throw "the quit is missing: $w" } }
    if ($q -match 'DispatchQueue\.main') { throw 'the quit hands an answer back through GCD''s main queue (run 1''s hang)' }
    # M18's fault: quit while "Starting Clip Studio..." showed left the just-started server running
    if ($q -notmatch [regex]::Escape('if starting && engine != nil {') -or $q.IndexOf('quitWhenStarted = true') -lt 0) { throw 'quit while starting is not held until the start answers' }
    $ea = $p.Host.Substring($p.Host.IndexOf('func engineAnswered('), 400); if ($ea.IndexOf('if quitWhenStarted { finishQuitAfterStart(); return }') -lt 0) { throw 'the start''s answer does not finish a waiting quit' }
    $fq = $p.Host.Substring($p.Host.IndexOf('func finishQuitAfterStart('), 500); if ($fq.IndexOf('stopThen(e, pid, "--stop")') -lt 0 -or $fq.IndexOf('st.stopOwnEngine(e, pid)') -lt 0) { throw 'a waiting quit does not stop the engine' } }

# The blocks of a piece of Swift, as the thread each runs on: 'bg' (a DispatchQueue.global block), 'main' (a func, or an AppDelegate.onMain block),
# 'inherit' (any other block: an if, a closure called where it is). Returns, for every blocking call, the thread it runs on.
function Get-MaBlockingCalls([string]$Code) {
    $stack = New-Object System.Collections.ArrayList; $out = @(); $last = 0
    $calls = [regex]::Matches($Code, '\b(e|en)\.run\(|Engine\.tool\(|SelfTest\.servers\(\)|isOwnEngine\(|Thread\.sleep|\.wait\(|waitUntilExit|readDataToEndOfFile')
    $ci = 0
    for ($i = 0; $i -lt $Code.Length; $i++) {
        while ($ci -lt $calls.Count -and $calls[$ci].Index -eq $i) {
            $kind = 'main'; for ($k = $stack.Count - 1; $k -ge 0; $k--) { if ($stack[$k] -ne 'inherit') { $kind = $stack[$k]; break } }
            $out += [pscustomobject]@{ Call = $calls[$ci].Value; At = $i; Kind = $kind; Line = ($Code.Substring([Math]::Max(0, $i - 50), [Math]::Min(100, $Code.Length - [Math]::Max(0, $i - 50)))) -replace '\s+', ' ' }; $ci++ }
        $c = $Code[$i]
        if ($c -eq '{') {
            $from = [Math]::Max($Code.LastIndexOf("`n", $i), [Math]::Max($Code.LastIndexOf('{', [Math]::Max(0, $i - 1)), $Code.LastIndexOf('}', [Math]::Max(0, $i - 1))))
            $head = $Code.Substring($from + 1, $i - $from - 1)
            if ($head -match 'DispatchQueue\.global') { [void]$stack.Add('bg') } elseif ($head -match 'AppDelegate\.onMain|\bfunc ') { [void]$stack.Add('main') } else { [void]$stack.Add('inherit') }
        } elseif ($c -eq '}' -and $stack.Count) { $stack.RemoveAt($stack.Count - 1) }
    }
    return $out
}

Check 'no wait on the main thread in the quit: every start-file call, ps, pgrep, sleep or semaphore in the quit and in the self-test''s stop and timeout runs in a DispatchQueue.global block' {
    $p = Get-MaSelfTestPart
    $q = $p.Host.Substring($p.Host.IndexOf('func replyQuit('), $p.Host.IndexOf('func applicationWillTerminate(') - $p.Host.IndexOf('func replyQuit('))
    $so = $p.Test.Substring($p.Test.IndexOf('func stopOwnEngine('), $p.Test.IndexOf('func begin()') - $p.Test.IndexOf('func stopOwnEngine('))
    $ab = $p.Test.Substring($p.Test.IndexOf('func abort('), $p.Test.IndexOf('func stepWaitEngine(') - $p.Test.IndexOf('func abort('))
    $n = 0
    foreach ($part in $q, $so, $ab) { foreach ($b in (Get-MaBlockingCalls $part)) { $n++; if ($b.Kind -ne 'bg') { throw "$($b.Call) runs on the main thread: ...$($b.Line)..." } } }
    if ($n -lt 6) { throw "only $n blocking calls found: the scan is not reading the quit" }
    # the waits themselves have limits, and the runner never reads a pipe to its end
    $h = $p.Host
    if ($h -notmatch [regex]::Escape('let inTime = ended.wait(timeout: .now() + timeout) == .success') -or $h -match 'readDataToEndOfFile|waitUntilExit|Pipe\(\)') { throw 'the start file is still awaited with no limit, or through a pipe' }
    if (@([regex]::Matches($h + $p.Test, '\.run\(\[[^\]]*\](?!,)')).Count) { throw 'a start-file call has no time limit of its own (only the start keeps the 70 s default)' } }

Check 'the self-test acts only on its own engine: known by the pid its start reported plus the one-copy file in its own TMPDIR, and stopped only after ps shows its own recordings folder in that engine''s environment' {
    $p = Get-MaSelfTestPart; $t = $p.Test
    $io = $t.Substring($t.IndexOf('func isOwnEngine('), $t.IndexOf('func stopOwnEngine(') - $t.IndexOf('func isOwnEngine('))
    foreach ($w in '"/bin/ps", ["-wwE", "-p", pid, "-o", "command="]', 'cmd.contains("Serve-ClipStudio.ps1") && cmd.contains("-Instance main")', 'cmd.contains("CLIPSTUDIO_RECORDINGS=" + recordingsRaw)', 'tmpDir + "/clipstudio-web-main.json"', 'return (server && rec && infoOk, said)') { if ($io.IndexOf($w) -lt 0) { throw "isOwnEngine is missing: $w" } }
    # every --stop of the self-test comes after isOwnEngine said yes, with the pid the start reported
    foreach ($fn in 'func stopOwnEngine(', 'func abort(') {
        $b = $t.Substring($t.IndexOf($fn), 2200); $own = $b.IndexOf('isOwnEngine('); $stop = $b.IndexOf('.run(["--stop", ')
        if ($own -lt 0 -or $stop -lt 0 -or $own -gt $stop) { throw "$fn stops before it checks the engine is its own" } }
    if ($t -notmatch [regex]::Escape('if !own.0 {') -or $t -notmatch [regex]::Escape('if own.0 { let (c, _) = en.run(["--stop", p]')) { throw 'a NO from isOwnEngine does not keep the stop from being sent' }
    # in the host, a self-test stops only through stopOwnEngine, and the pid is only ever the start's OURS
    $q = $p.Host.Substring($p.Host.IndexOf('func replyQuit('), $p.Host.IndexOf('func applicationWillTerminate(') - $p.Host.IndexOf('func replyQuit('))
    $stIf = $q.IndexOf('if let st = selfTest {'); $stEnd = $q.IndexOf('return', $stIf); if ($q.Substring($stIf, $stEnd - $stIf) -notmatch 'st\.stopOwnEngine\(e, pid\)') { throw 'the self-test''s quit does not stop through stopOwnEngine' }
    if (@([regex]::Matches($p.Host, 'oursPid = ')).Count -ne 1 -or $p.Host -notmatch [regex]::Escape('oursPid = Engine.value(lines, "OURS")      // nil for a server it found running (FOUND)')) { throw 'oursPid is set from something other than the start''s OURS' }
    # the maker: the leftover engine is stopped only by its own number, after ps -wwE shows this run's recordings folder
    $f = Get-MaRunSelftest
    $env = $f.IndexOf('envline="$(/bin/ps -wwE -p "$left" -o command= 2>/dev/null)"'); $chk = $f.IndexOf('[[ "$envline" == *"CLIPSTUDIO_RECORDINGS=$RUN/recordings"* && "$envline" == *Serve-ClipStudio.ps1* ]]'); $stp = $f.IndexOf('--stop "$left"')
    if ($env -lt 0 -or $chk -lt $env -or $stp -lt $chk) { throw 'the maker stops before checking the environment' }
    if ($f -notmatch [regex]::Escape('if [[ -n "$lpid" && ( "$lpid" == "$epid" || "$lpid" == "$ipid" ) ]]; then left="$lpid"')) { throw 'left is set from something other than the report''s pid or this run''s one-copy file' } }

Check 'the self-test never reuses a running server: it refuses without a TMPDIR of its own, and refuses (exit 3, nothing stopped) when its start answers FOUND or names a server that ran before' {
    $p = Get-MaSelfTestPart; $t = $p.Test
    foreach ($w in 'var tmp = (env["TMPDIR"] ?? "")', 'if tmp.isEmpty || !tmp.hasPrefix("/") {', '(tmp.hasPrefix("/var/folders/") && tmp.hasSuffix("/T")) || tmp == "/tmp"', 'fm.fileExists(atPath: tmp + "/clipstudio-web-main.json") || fm.fileExists(atPath: tmp + "/clipstudio-web-main.watch")') { if ($t.IndexOf($w) -lt 0) { throw "fromEnvironment is missing: $w" } }
    $fs = $t.Substring($t.IndexOf('func foreignServer('), 600)
    if ($fs -notmatch [regex]::Escape('guard let pid = ours else { return "refused: the start found a Clip Studio server already running (FOUND') -or $fs -notmatch [regex]::Escape('before.contains(pid)')) { throw 'foreignServer does not refuse FOUND and a server that ran before' }
    $rn = $t.Substring($t.IndexOf('func refuseNow('), 300); if ($rn -notmatch 'exit\(3\)' -or $rn -match '\.run\(|kill\(') { throw 'refuseNow does not exit 3, or stops something' }
    $ea = $p.Host.Substring($p.Host.IndexOf('func engineAnswered('), $p.Host.IndexOf('baseURL = URL(string:') - $p.Host.IndexOf('func engineAnswered('))
    if ($ea -notmatch [regex]::Escape('if let why = st.foreignServer(oursPid, Engine.value(lines, "FOUND")) { st.refuseNow(why) }')) { throw 'the start''s answer is not checked before the page is loaded' }
    # the start file looks for a running server only through the one-copy file in $TMPDIR (so the self-test's own TMPDIR keeps it apart)
    $st = (Get-MaCode $maStart) -join "`n"; if ($st -notmatch [regex]::Escape('INFO="$TMP_DIR/clipstudio-web-main.json"') -or @([regex]::Matches($st, 'clipstudio-web-main\.json')).Count -ne 1) { throw 'the start file finds a server some other way than $TMPDIR/clipstudio-web-main.json' } }

Check 'no stop in the self-test finds a server by its instance name: every --stop names a pid, nothing uses pkill or killall, and the servers running before are written down and checked after' {
    $p = Get-MaSelfTestPart; $all = (Get-MaCode $maMake) -join "`n"
    foreach ($m in [regex]::Matches($p.All, '\.run\(\["--stop", ([A-Za-z]+)\]')) { if ($m.Groups[1].Value -notin 'pid', 'p') { throw "a --stop is given $($m.Groups[1].Value)" } }
    foreach ($m in [regex]::Matches($all, 'Start-ClipStudioWeb\.command" --stop ("\$[a-z]+")')) { if ($m.Groups[1].Value -ne '"$left"') { throw "the maker's --stop is given $($m.Groups[1].Value)" } }
    if (@([regex]::Matches($all, 'Start-ClipStudioWeb\.command"? --stop')).Count -ne 1) { throw 'the maker calls --stop in more than one place' }
    if (($p.All + $all) -match '\b(pkill|killall)\b') { throw 'pkill or killall is used' }
    # the host writes the servers before it starts its own, and checks them after
    $dl = $p.Host.Substring($p.Host.IndexOf('func applicationDidFinishLaunching('), $p.Host.IndexOf('static func onMain(') - $p.Host.IndexOf('func applicationDidFinishLaunching('))
    $sb = $dl.IndexOf('let before = SelfTest.servers(); AppDelegate.onMain { t.serversBefore(before) }'); $so = $dl.IndexOf('e.run(["--serve-only"]')
    if ($sb -lt 0 -or $so -lt $sb) { throw 'the servers running before are not written down before the start' }
    if ($p.Test -notmatch [regex]::Escape('let gone = (beforePids ?? []).filter { !now.contains($0) }') -or $p.Test -notmatch [regex]::Escape('write("servers-after", gone.isEmpty,')) { throw 'the servers after are not checked against the servers before' }
    # the maker: before the app starts, and a loud FAIL after for any that is gone
    $f = Get-MaRunSelftest; $b = $f.IndexOf('before="$(/usr/bin/pgrep -fl Serve-ClipStudio.ps1 2>/dev/null)"'); $x = $f.IndexOf('"$exe" > "$RUN/app-output.log"')
    if ($b -lt 0 -or $x -lt $b) { throw 'the maker does not write down the servers before the app starts' }
    if ($f.IndexOf('FAIL FAIL FAIL: the Clip Studio server pid $bpid that was running BEFORE the self-test is GONE') -lt 0) { throw 'no loud FAIL for a server that is gone' }
    foreach ($w in 'ONE-COPY FILE CLEANED: yes', 'ONE-COPY FILE CLEANED: NO', 'ENGINE GONE: yes', 'ENGINE GONE: NO') { if ($f.IndexOf($w) -lt 0) { throw "the maker does not print '$w'" } } }

Check 'the self-test leaves his app''s saved things alone: no saved window frame, a non-persistent web store, a page that saves no choice' {
    $h = (Get-MaSelfTestPart).Host
    if ($h -notmatch [regex]::Escape('if selfTest == nil { window.setFrameAutosaveName("ClipStudioMainWindow") }')) { throw 'the self-test would save its window frame into his app''s settings' }
    if ($h -notmatch [regex]::Escape('if selfTest != nil { config.websiteDataStore = WKWebsiteDataStore.nonPersistent() }')) { throw 'the self-test would use his app''s web store' }
    if ($h -notmatch [regex]::Escape('menu=folded')) { throw 'the self-test page would save its page and fold choice' }
    # app.js: an address that names the menu turns the saving off
    if ([IO.File]::ReadAllText((Join-Path $root 'Web/app.js')) -notmatch [regex]::Escape("if (q.get('menu') || q.get('page') || q.get('look')) { shell.saveWanted = false; }")) { throw 'app.js no longer turns saving off for ?menu=' }
    # the stable marks the self-test waits for are in the page
    $html = [IO.File]::ReadAllText((Join-Path $root 'Web/index.html')); foreach ($id in 'id="menu-rows"', 'id="page-note"', 'id="host"') { if ($html.IndexOf($id) -lt 0) { throw "index.html has no $id" } }
    if ([IO.File]::ReadAllText((Join-Path $root 'Web/app.js')) -notmatch [regex]::Escape("document.documentElement.setAttribute('data-ready', '1')")) { throw 'app.js no longer sets data-ready' } }

Check 'the maker''s --self-test: a run folder of its own with its own TMPDIR (so its own one-copy file), the app''s program started directly, at most 120 s, pgrep after, and no rm' {
    $f = Get-MaRunSelftest; $all = (Get-MaCode $maMake) -join "`n"
    if ($f -cmatch '(?<![\w-])rm(?![\w-])|/bin/rm|rmdir|unlink') { throw 'run_selftest removes something' }
    foreach ($w in 'CLIPSTUDIO_SELFTEST="$RUN/report.jsonl"', 'CLIPSTUDIO_RECORDINGS="$RUN/recordings"', 'TMPDIR="$RUN/tmp/"', '"$exe" > "$RUN/app-output.log" 2>&1 < /dev/null &', 'local exe="$APP/Contents/MacOS/Clip Studio"', '(( n < 480 ))', '/usr/bin/pgrep -fl Serve-ClipStudio.ps1', '"$RUN/tmp/clipstudio-web-main.json"', 'TMPDIR="$RUN/tmp/" /bin/zsh "$HERE/Start-ClipStudioWeb.command" --stop "$left"') { if ($f.IndexOf($w) -lt 0) { throw "run_selftest is missing: $w" } }
    if ($f -match '/usr/bin/open|(?<![\w-])open "') { throw 'run_selftest starts the app with open (the variables would not reach it)' }
    if ($f -notmatch '/bin/mkdir -p -- "\$RUN/recordings"') { throw 'the recordings folder is not made new in the run folder' }
    # the start file keeps the one-copy file in TMPDIR, so the run's own TMPDIR is the self-test's own one-copy check
    $st = (Get-MaCode $maStart) -join "`n"; foreach ($w in 'TMP_DIR="${TMPDIR:-/tmp}"', 'INFO="$TMP_DIR/clipstudio-web-main.json"', 'LOG="$TMP_DIR/clipstudio-web-start.log"', 'WATCH="$TMP_DIR/clipstudio-web-main.watch"') { if ($st.IndexOf($w) -lt 0) { throw "the start file no longer has $w" } }
    if ([IO.File]::ReadAllText((Join-Path $root 'Serve-ClipStudio.ps1')) -notmatch [regex]::Escape('$tmp = [IO.Path]::GetTempPath()')) { throw 'the server no longer takes its temp folder (its lock) from GetTempPath (TMPDIR on a Mac)' }
    # self-test only on road b, never into an Applications folder, and the window sentence is its first line
    foreach ($w in 'ROAD=b', '[[ "$TO" == "${HOME:A}/Applications" || "$TO" == /Applications ]]', 'TO="${TO%/}/clipstudio-selftest"') { if ($all.IndexOf($w) -lt 0) { throw "the make script is missing: $w" } }
    $first = $all.IndexOf('print "A Clip Studio window opens for about'); $parse = $all.IndexOf('--self-test) SELFTEST=1; shift ;;')
    if ($first -lt $parse) { throw 'the window sentence is not printed right after the choices are read' }
    $others = @([regex]::Matches($all.Substring($parse, $first - $parse), '(?m)^\s*print\b')).Count; if ($others) { throw "$others print line(s) come between the choices and the window sentence" }
    if (@([regex]::Matches($all, 'run_selftest\s*$', 'Multiline')).Count -ne 2) { throw 'run_selftest is not called in exactly the two places (an app already there, a new build)' } }

Check 'the self-test code is ASCII, keeps to Swift 5 forms (no async, await or actors in Swift) and its JavaScript brackets pair' {
    $p = Get-MaSelfTestPart
    $sw = [regex]::Replace([regex]::Replace($p.All, '"""[\s\S]*?"""', '""'), '"(?:[^"\\\n]|\\.)*"', '""')       # Swift with its string literals emptied (the triple-quoted one first)
    if ($sw -cmatch '(?<!\.)\b(async|await|actor)\b|@MainActor|@Sendable|\bTask \{') { throw "Swift concurrency is used: $($Matches[0])" }
    foreach ($m in [regex]::Matches($p.Test, 'js\("((?:[^"\\]|\\.)*)"')) { $j = $m.Groups[1].Value; foreach ($pair in @(@('{', '}'), @('(', ')'), @('[', ']'))) { $d = ($j.ToCharArray() | Where-Object { $_ -eq $pair[0] }).Count - ($j.ToCharArray() | Where-Object { $_ -eq $pair[1] }).Count; if ($d) { throw "a page script's $($pair[0]) $($pair[1]) do not pair: $($j.Substring(0, [Math]::Min(60, $j.Length)))" } } }
    foreach ($n in 'stateJS', 'factsJS') { $m = [regex]::Match($p.Test, "static let $n = `"((?:[^`"\\]|\\.)*)`""); if (-not $m.Success) { throw "$n is not found" }; $j = $m.Groups[1].Value; foreach ($pair in @(@('{', '}'), @('(', ')'))) { if (($j.ToCharArray() | Where-Object { $_ -eq $pair[0] }).Count -ne ($j.ToCharArray() | Where-Object { $_ -eq $pair[1] }).Count) { throw "$n's $($pair[0]) $($pair[1]) do not pair" } } }
    }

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

Check 'M22 E: the Swift host reads the start file''s OLD line (an engine from older code was kept) and says so under the window''s title' {
    $s = (Get-MaCode $maSwift) -join "`n"
    foreach ($w in 'if let old = Engine.value(lines, "OLD") {', 'window.subtitle = "An older engine is running. Quit and open Clip Studio again when its work is done."') { if ($s.IndexOf($w) -lt 0) { throw "the host is missing: $w" } }
    if ((Get-MaText $maStart).IndexOf('[[ -n "$OLD_SAID" ]] && print -r -- "OLD $OLD_SAID"') -lt 0) { throw 'the start file does not print OLD' } }

Check 'M22 H: the Swift host asks nothing about BACKGROUND jobs (the pages'' own): it cancels them from inside the page and stops the engine; the question counts JOB lines only' {
    $s = (Get-MaCode $maSwift) -join "`n"
    foreach ($w in 'let running = lines.filter { $0.hasPrefix("JOB ") }', 'let bg = lines.filter { $0.hasPrefix("BACKGROUND ") }', 'if bg.isEmpty { stopThen(e, pid, "--stop"); return }', 'cancelInPage(bg) { self.stopThen(e, pid, "--stop") }') {
        if ($s.IndexOf($w) -lt 0) { throw "the host is missing: $w" } }
    $i = $s.IndexOf('let bg = lines.filter'); $j = $s.IndexOf('let a = NSAlert()'); if ($i -lt 0 -or $j -lt $i) { throw 'the background branch is not before the question' } }

Check 'M22 G: the Swift host is dark from the first frame: the page''s own dark (#0C0C0C, ui.css --bottom) as the window''s colour, the dark appearance, a see-through title bar, and a cover with the icon (96 pt), the wordmark and "Starting..." in light text until the page is in' {
    $s = (Get-MaCode $maSwift) -join "`n"
    $ui = [IO.File]::ReadAllText((Join-Path $root 'Web/ui/ui.css')); $app = [IO.File]::ReadAllText((Join-Path $root 'Web/app.css'))
    if ($ui -notmatch '--bottom: #0C0C0C;' -or $app -notmatch 'html, body \{[^}]*background: var\(--bottom\)') { throw 'the page''s own dark is no longer --bottom #0C0C0C: the host''s colour must follow it' }
    foreach ($w in 'static let pageDark = NSColor(srgbRed: 12.0 / 255.0, green: 12.0 / 255.0, blue: 12.0 / 255.0, alpha: 1.0)', 'static let pageText = NSColor(srgbRed: 242.0 / 255.0, green: 241.0 / 255.0, blue: 236.0 / 255.0, alpha: 1.0)',
                   'window.appearance = NSAppearance(named: .darkAqua)', 'window.backgroundColor = AppDelegate.pageDark', 'window.titlebarAppearsTransparent = true', 'c.layer?.backgroundColor = AppDelegate.pageDark.cgColor',
                   'NSRect(x: 252, y: 196, width: 96, height: 96)', 'Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile")', 'NSTextField(labelWithString: "Clip Studio")', 'mark.textColor = AppDelegate.pageText', 'say("Starting...")',
                   'wv.isHidden = true', 'window.contentView!.addSubview(wv, positioned: .below, relativeTo: cover)') { if ($s.IndexOf($w) -lt 0) { throw "the host is missing: $w" } }
    $df = $s.Substring($s.IndexOf('didFinish navigation: WKNavigation!) {'), 600); if ($df.IndexOf('webView.isHidden = false') -lt 0 -or $df.IndexOf('cover.isHidden = true') -lt 0) { throw 'the cover does not make way on the first page' }
    # no new picture file: the icon is the bundle's own
    if ($s -match 'NSImage\((named|contentsOfFile): [^)]*\.png') { throw 'the host loads a picture file of its own' } }

Check 'M22 F: the Swift host watches its engine after the page is in (every 5 s, off the main thread, answers through onMain), covers the page only when it is really gone (its process gone, or 3 misses), offers "Start it again" and "Quit", and is off in a self-test unless its engine step asks' {
    $p = Get-MaSelfTestPart; $h = $p.Host
    foreach ($w in 'Timer(timeInterval: 5, target: self, selector: #selector(engineTimerFired(_:)), userInfo: nil, repeats: true)', 'RunLoop.main.add(t, forMode: .common)',
                   'let gone = Engine.pidGone(pid)', 'let answered = gone ? false : Engine.answers(probe, within: 2)', 'AppDelegate.onMain { self.engineChecked(gone: gone, answered: answered) }',
                   'if gone || watchMisses >= 3 { showEngineStopped(', 'label.stringValue = "Clip Studio''s engine has stopped."', 'NSButton(title: "Start it again", target: self, action: #selector(startEngineAgain(_:)))',
                   'NSButton(title: "Quit", target: self, action: #selector(quitFromCover(_:)))', '@objc func quitFromCover(_ sender: Any?) { NSApp.terminate(nil) }',
                   'let (code, lines) = e.run(["--serve-only"], timeout: 70)', 'if selfTest == nil { startEngineWatch() }', 'return kill(n, 0) != 0 && errno == ESRCH',
                   'URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: seconds)', 'if done.wait(timeout: .now() + seconds + 0.5) != .success { task.cancel(); return false }') {
        if ($h.IndexOf($w) -lt 0) { throw "the host is missing: $w" } }
    # the tick does its waiting in a DispatchQueue.global block, and nothing new in the watch hands back through GCD's main queue
    $wt = $h.Substring($h.IndexOf('func engineTick() {'), $h.IndexOf('func engineChecked(') - $h.IndexOf('func engineTick() {'))
    if ($wt.IndexOf('DispatchQueue.global(qos: .utility).async {') -lt 0 -or $wt.IndexOf('DispatchQueue.global') -gt $wt.IndexOf('Engine.answers(')) { throw 'the watch''s look is not off the main thread' }
    $wa = $h.Substring($h.IndexOf('var watchTimer: Timer?'), $h.IndexOf('func buildWindow()') - $h.IndexOf('var watchTimer: Timer?'))
    if ($wa -match 'DispatchQueue\.main') { throw 'the watch uses GCD''s main queue' }
    # quitting copes with an engine already gone: nothing asked, nothing stopped, and (self-test) no failed line
    $q = $h.Substring($h.IndexOf('func applicationShouldTerminate('), 1800)
    $g = $q.IndexOf('if engine != nil, Engine.pidGone(oursPid) {'); $j = $q.IndexOf('e.run(["--jobs", pid], timeout: 3)')
    if ($g -lt 0 -or $j -lt $g -or $q.Substring($g, 300) -notmatch 'selfTest\?\.write\("quit-engine-gone", true,[^\n]*\n\s*return \.terminateNow') { throw 'the quit does not skip an engine already gone before asking about jobs' }
    # the self-test's engine step: only behind CLIPSTUDIO_SELFTEST_ENGINE=1, its own engine checked first, stopped by its pid, the cover seen, before the quit
    $t = $p.Test
    if ($t.IndexOf('let engineStep = (env["CLIPSTUDIO_SELFTEST_ENGINE"] ?? "") == "1"') -lt 0 -or $t.IndexOf('if engineStep { steps.append(("engine-stop", self.stepEngineStop)) }') -lt 0 -or $t.IndexOf('steps.append(("quit", self.stepQuit))') -lt $t.IndexOf('if engineStep {')) { throw 'the engine step is not only behind CLIPSTUDIO_SELFTEST_ENGINE=1, before the quit' }
    $es = $t.Substring($t.IndexOf('func stepEngineStop('), $t.IndexOf('func stepQuit(') - $t.IndexOf('func stepEngineStop('))
    $own = $es.IndexOf('self.isOwnEngine(pid)'); $stop = $es.IndexOf('e.run(["--stop", pid], timeout: 10, endOnTimeout: false)'); $watch = $es.IndexOf('a.startEngineWatch()')
    if ($own -lt 0 -or $stop -lt $own -or $watch -lt $own -or $watch -gt $stop -or $es.IndexOf('if !own.0 {') -lt 0) { throw 'the engine step does not check its own engine, turn the watch on, then stop it by its pid' }
    if ($es -notmatch [regex]::Escape('done(shown && a.label.stringValue == "Clip Studio''s engine has stopped."')) { throw 'the engine step does not judge the cover''s words' }
    if ($es -match 'DispatchQueue\.main') { throw 'the engine step hands back through GCD''s main queue' } }

foreach ($maNote in @($script:maBashNotes)) { Write-Output $maNote }      # what bash said (the row above cannot print from inside its check)
if ($maAlone) { Write-Output ''; Write-Output "  $($script:pass) passed, $($script:fail) failed, $(@($script:skipNotes).Count) skipped"; if ($script:fail) { exit 1 } }
