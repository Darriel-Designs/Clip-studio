# The type pairs a machine can draw (Cover-Design.ps1: Test-BrandFont, Get-BrandPairNames) on a Mac, M5 of the Mac finish plan.
# The Mac's list is read from a MADE-UP fonts folder under the per-test seam (CLIP_PLATFORM=mac with CLIP_PLATFORM_TEST=1, set and
# cleared inside each check, Get-ClipFontDirs shadowed so no real folder is read). The font files are made up in this file: tiny
# sfnt files that hold only a name table, a .ttc of two of them, a file that is not a font, and a .dfont. Under Windows the list
# is what it was: proved against the PC's own list. Under 5.1 and 7. Dot-sourced by Run-Tests.ps1 (Check, Equal, Skip, $root,
# $tmp); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Brand-Fonts-Mac-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$bfAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($bfAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIP  $why" }
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Hook-Cover.ps1')
    $tmp = Join-Path (Get-ClipTempDir) ('clipstudio-brandfonts-tests-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $tmp)
}
Write-Output 'Brand fonts on a Mac (Cover-Design.ps1, read through Text.ps1):'
$bfT = Join-Path $tmp ('brandfonts-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $bfT | Out-Null

function ConvertTo-BfBE([int]$n, [int]$bytes) { $o = New-Object byte[] $bytes; for ($i = 0; $i -lt $bytes; $i++) { $o[$bytes - 1 - $i] = [byte](($n -shr (8 * $i)) -band 255) }; return , $o }
# A name table with the family (1), the style (2), the full name (4) and, when given, the typographic family (16), as Windows records.
function New-BfNameTable([string]$family, [string]$typo = '') {
    $recs = @(, @(1, $family)) + @(, @(2, 'Regular')) + @(, @(4, $family)); if ($typo) { $recs += , @(16, $typo) }
    $strs = New-Object System.Collections.Generic.List[byte]; $head = New-Object System.Collections.Generic.List[byte]
    $head.AddRange([byte[]](ConvertTo-BfBE 0 2)); $head.AddRange([byte[]](ConvertTo-BfBE $recs.Count 2)); $head.AddRange([byte[]](ConvertTo-BfBE (6 + 12 * $recs.Count) 2))
    foreach ($r in $recs) {
        $s = [Text.Encoding]::BigEndianUnicode.GetBytes([string]$r[1])
        foreach ($v in @(@(3, 2), @(1, 2), @(0x409, 2), @($r[0], 2), @($s.Length, 2), @($strs.Count, 2))) { $head.AddRange([byte[]](ConvertTo-BfBE $v[0] $v[1])) }
        $strs.AddRange([byte[]]$s)
    }
    $head.AddRange($strs); return , $head.ToArray()
}
# One sfnt: a table directory and a name table, nothing else. $at: where the font starts in its file (0, or later inside a .ttc).
function New-BfSfnt([string]$family, [string]$typo = '', [int]$at = 0) {
    $nm = [byte[]](New-BfNameTable $family $typo); $o = New-Object System.Collections.Generic.List[byte]
    $o.AddRange([byte[]](ConvertTo-BfBE 0x00010000 4)); $o.AddRange([byte[]](ConvertTo-BfBE 1 2)); $o.AddRange([byte[]](ConvertTo-BfBE 16 2)); $o.AddRange([byte[]](ConvertTo-BfBE 0 2)); $o.AddRange([byte[]](ConvertTo-BfBE 0 2))
    $o.AddRange([Text.Encoding]::ASCII.GetBytes('name')); $o.AddRange([byte[]](ConvertTo-BfBE 0 4)); $o.AddRange([byte[]](ConvertTo-BfBE ($at + 28) 4)); $o.AddRange([byte[]](ConvertTo-BfBE $nm.Length 4)); $o.AddRange($nm)
    return , $o.ToArray()
}
function New-BfFontFile([string]$path, [string]$family, [string]$typo = '') { [IO.File]::WriteAllBytes($path, [byte[]](New-BfSfnt $family $typo)) }
function New-BfCollection([string]$path, [string[]]$families) {
    $o = New-Object System.Collections.Generic.List[byte]; $o.AddRange([Text.Encoding]::ASCII.GetBytes('ttcf')); $o.AddRange([byte[]](ConvertTo-BfBE 0x00010000 4)); $o.AddRange([byte[]](ConvertTo-BfBE $families.Count 4))
    $fonts = @(); $at = 12 + 4 * $families.Count
    foreach ($f in $families) { $b = [byte[]](New-BfSfnt $f '' $at); $fonts += , $b; $o.AddRange([byte[]](ConvertTo-BfBE $at 4)); $at += $b.Length }
    foreach ($b in $fonts) { $o.AddRange($b) }
    [IO.File]::WriteAllBytes($path, $o.ToArray())
}
# The made-up fonts folder of a Mac: flat files, a family folder, a deeper one, a hidden one, too deep, and things that are not read.
$bfFonts = Join-Path $bfT 'MadeUpMac\Library\Fonts'
foreach ($d in 'Pack\Cuts\Deeper\Deepest', '.hidden', 'Collections') { New-Item -ItemType Directory -Force (Join-Path $bfFonts $d) | Out-Null }
New-BfFontFile (Join-Path $bfFonts 'Anton-Regular.ttf') 'Anton'
New-BfFontFile (Join-Path $bfFonts 'ArchivoBlack-Regular.otf') 'Archivo Black'
New-BfFontFile (Join-Path $bfFonts 'Pack\Poppins-Black.ttf') 'Poppins Black' 'Poppins'
New-BfFontFile (Join-Path $bfFonts 'Pack\Cuts\Montserrat.ttf') 'Montserrat'
New-BfCollection (Join-Path $bfFonts 'Collections\Signal.ttc') @('Bahnschrift', 'Bahnschrift Light')
New-BfFontFile (Join-Path $bfFonts 'Pack\Cuts\Deeper\Deepest\Sorbet.ttf') 'Sorbet Too Deep'
New-BfFontFile (Join-Path $bfFonts '.hidden\Hush.ttf') 'Hush Hidden'
New-BfFontFile (Join-Path $bfFonts 'Old.dfont') 'Dfont Only'
[IO.File]::WriteAllText((Join-Path $bfFonts 'Broken.ttf'), 'this is not a font file')
$bfEmpty = Join-Path $bfT 'MadeUpMacEmpty\Library\Fonts'; New-Item -ItemType Directory -Force $bfEmpty | Out-Null

# Runs $do as a Mac whose only font folder is $dir: the seam set, the font reader's state and the cached list saved and put back.
function Invoke-BfMac([string]$dir, [scriptblock]$do) {
    Initialize-ClipFonts      # compiles the font reader (Text.ps1) when nothing has asked for it yet, as under 5.1
    $savedFaces = @([ClipStudio.FontBook]::Faces); $savedFolders = @([ClipStudio.FontBook]::Folders); $savedUnread = @([ClipStudio.FontBook]::Unreadable)
    $savedNames = $script:InstalledFontNames; $hadP = $env:CLIP_PLATFORM; $hadT = $env:CLIP_PLATFORM_TEST; $hadB = $env:CLIP_BRAND_FONTS; $hadR = $env:CLIP_IMAGE_ROUTE
    try {
        $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $env:CLIP_BRAND_FONTS = $null; $env:CLIP_IMAGE_ROUTE = 'raw'      # raw: the route a Mac takes (the font files, not GDI+), which 5.1 only takes when told
        [ClipStudio.FontBook]::Faces.Clear(); [ClipStudio.FontBook]::Folders.Clear(); [ClipStudio.FontBook]::Unreadable.Clear(); $script:InstalledFontNames = $null
        $script:bfDir = $dir
        function Get-ClipFontDirs { return @($script:bfDir) }
        & $do
    } finally {
        $env:CLIP_PLATFORM = $hadP; $env:CLIP_PLATFORM_TEST = $hadT; $env:CLIP_BRAND_FONTS = $hadB; $env:CLIP_IMAGE_ROUTE = $hadR; $script:InstalledFontNames = $savedNames
        [ClipStudio.FontBook]::Faces.Clear(); foreach ($f in $savedFaces) { [ClipStudio.FontBook]::Faces.Add($f) }
        [ClipStudio.FontBook]::Folders.Clear(); foreach ($f in $savedFolders) { [ClipStudio.FontBook]::Folders.Add($f) }
        [ClipStudio.FontBook]::Unreadable.Clear(); foreach ($f in $savedUnread) { [ClipStudio.FontBook]::Unreadable.Add($f) }
    }
}
function Assert-BfStandIn { if (-not (Test-ClipIsMac)) { throw 'the Mac seam is not active' }; $d = @(Get-ClipFontDirs); if ($d.Count -ne 1 -or $d[0] -notlike "$bfT*") { throw "the fonts folder is not the made-up one: $($d -join ', ')" } }

Check 'the Mac seam names the Mac font folders: the system, Supplemental, the machine and the user (no made-up folder in this check)' {
    $had = @($env:CLIP_PLATFORM, $env:CLIP_PLATFORM_TEST); try { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $d = @(Get-ClipFontDirs) } finally { $env:CLIP_PLATFORM = $had[0]; $env:CLIP_PLATFORM_TEST = $had[1] }
    Equal $d.Count 4; Equal $d[0] '/System/Library/Fonts'; Equal $d[1] '/System/Library/Fonts/Supplemental'; Equal $d[2] '/Library/Fonts'
    if ($d[3] -notmatch 'Library[\\/]Fonts$') { throw "the user's folder: $($d[3])" } }
Check 'a Mac sees the faces in its fonts folder, in a folder inside it, in a .ttc and by a family name in name 16, and every pair they allow is offered' {
    Invoke-BfMac $bfFonts {
        Assert-BfStandIn
        foreach ($f in 'Anton', 'Archivo Black', 'Montserrat', 'Poppins', 'Bahnschrift', 'Inter') { if (-not (Test-BrandFont $f)) { throw "$f was not found" } }
        if (-not (Test-BrandFont '')) { throw 'nothing needed failed' }
        $p = @(Get-BrandPairNames); Equal ($p -join ',') (@($script:BrandTypePairs.Keys) -join ',') } }
Check 'what a Mac does not read stays out of the list: a folder three levels down, a hidden folder, a .dfont, and a file that is no font (set aside, nothing thrown)' {
    Invoke-BfMac $bfFonts {
        Assert-BfStandIn
        foreach ($f in 'Sorbet Too Deep', 'Hush Hidden', 'Dfont Only') { if (Test-BrandFont $f) { throw "$f was listed" } }
        if (@([ClipStudio.FontBook]::Unreadable | Where-Object { $_ -like '*Broken.ttf' }).Count -ne 1) { throw "Broken.ttf is not in the unreadable list: $([ClipStudio.FontBook]::Unreadable -join ', ')" }
        if (@([ClipStudio.FontBook]::Faces | Where-Object { $_.Path -like '*.dfont' }).Count) { throw 'a .dfont was read' } } }
Check 'the .ttc of a Mac is read face by face (both faces of the collection are listed)' {
    Invoke-BfMac $bfFonts {
        Assert-BfStandIn; [void](Test-BrandFont 'Anton')
        $c = @([ClipStudio.FontBook]::Faces | Where-Object { $_.Path -like '*Signal.ttc' }); Equal $c.Count 2; Equal (@($c | ForEach-Object { $_.Family }) -join '|') 'Bahnschrift|Bahnschrift Light' } }
Check 'a Mac with no brand faces offers the one pair that needs none' {
    Invoke-BfMac $bfEmpty {
        Assert-BfStandIn
        Equal (@(Get-BrandPairNames) -join ',') 'swiss'
        foreach ($f in 'Anton', 'Archivo Black', 'Montserrat', 'Poppins', 'Bahnschrift') { if (Test-BrandFont $f) { throw "$f was found in an empty folder" } } } }
# FORGE's rule (11-29 3:51 pm): a face in the app's Fonts folder counts for a pair only if the cover page loads it. The stand-in below is a second folder read AS the app's own
# (FontBook.Add with app = true, so every face in it is FontFace.App): plain, static files that carry a pair's name, the fault a later file dropped in Fonts\ would be.
$bfApp = Join-Path $bfT 'MadeUpApp\Fonts'; New-Item -ItemType Directory -Force $bfApp | Out-Null
New-BfFontFile (Join-Path $bfApp 'Anton-Regular.ttf') 'Anton'
New-BfFontFile (Join-Path $bfApp 'Poppins-Black.ttf') 'Poppins Black' 'Poppins'
New-BfFontFile (Join-Path $bfApp 'Sorbet-Regular.ttf') 'Sorbet Made Up'
Check 'a plain face dropped in the app''s Fonts folder makes no pair available: a face of that folder counts only if the cover page loads it (Inter does; a made-up Anton, Poppins and Sorbet beside it do not)' {
    Invoke-BfMac $bfEmpty {
        Assert-BfStandIn
        Initialize-ClipFonts      # the empty Mac folder, then the app's real Fonts folder
        [ClipStudio.FontBook]::Add($bfApp, $true); $script:InstalledFontNames = $null
        $app = @([ClipStudio.FontBook]::Faces | Where-Object { $_.App -and $_.Path -like "$bfApp*" }); Equal $app.Count 3
        $fam = @(Get-ClipFontFamilies); foreach ($f in 'Anton', 'Poppins', 'Sorbet Made Up') { if ($fam -notcontains $f) { throw "the stand-in face $f was not read, so this check would prove nothing" } }
        foreach ($f in 'Anton', 'Poppins', 'Sorbet Made Up') { if (Test-BrandFont $f) { throw "$f counts for the brand though no cover page loads it" } }
        if (-not (Test-BrandFont 'Inter')) { throw 'Inter, which the cover page loads, no longer counts' }
        Equal (@(Get-BrandPairNames) -join ',') 'swiss' } }
Check 'CLIP_BRAND_FONTS still decides first on a Mac: only the faces it names count, whatever the folder holds' {
    Invoke-BfMac $bfFonts {
        Assert-BfStandIn; $env:CLIP_BRAND_FONTS = 'Anton'
        if (-not (Test-BrandFont 'Anton')) { throw 'Anton missing' }; if (Test-BrandFont 'Montserrat') { throw 'the folder was read though the seam names the faces' } } }
Check 'the page check says "Mac" on a Mac and still says "PC" on Windows when the headline face is missing' {
    $b = Get-BrandDefaults; $b.pair = 'poster'
    $say = { $s = $script:InstalledFontNames; try { $script:InstalledFontNames = @('Inter'); (@(Test-BrandCohesion $b @('x') @()) | Where-Object { $_.Key -eq 'font' }).Bad } finally { $script:InstalledFontNames = $s } }
    Equal (& $say) 'Anton is not on this PC, so covers are drawn in a stand-in. Pick another pair'
    $had = @($env:CLIP_PLATFORM, $env:CLIP_PLATFORM_TEST); try { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $m = & $say } finally { $env:CLIP_PLATFORM = $had[0]; $env:CLIP_PLATFORM_TEST = $had[1] }
    Equal $m 'Anton is not on this Mac, so covers are drawn in a stand-in. Pick another pair' }
Check 'under Windows the list is what it was: no folder is added, and the pairs offered are the ones this PC''s own installed faces allow' {
    if (-not (Test-ClipIsWindows)) { throw 'this check is for the Windows host' }
    Equal (Test-ClipIsMac) $false; Equal @(Get-BrandMacFontSubfolders).Count 0; Initialize-ClipFonts
    $savedNames = $script:InstalledFontNames; $hadB = $env:CLIP_BRAND_FONTS
    try {
        $env:CLIP_BRAND_FONTS = $null; $script:InstalledFontNames = $null
        $before = @([ClipStudio.FontBook]::Folders).Count; Add-BrandMacFontFolders; Equal @([ClipStudio.FontBook]::Folders).Count $before
        $names = @(Get-BrandPairNames); $script:InstalledFontNames = $null
        if ($PSVersionTable.PSEdition -ne 'Core') {      # Windows PowerShell 5.1 asks GDI+ itself, as before
            Add-Type -AssemblyName System.Drawing; $inst = @((New-Object Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name })
        } else { $inst = @(Get-ClipFontFamilies) }      # PowerShell 7 reads the font files (Text.ps1)
        $want = @($script:BrandTypePairs.Keys | Where-Object { $n = $script:BrandTypePairs[$_].need; (-not $n) -or @($inst | Where-Object { $_ -eq $n -or $_ -like "$n *" }).Count })
        Equal ($names -join ',') ($want -join ',')
        if ($names -notcontains 'swiss') { throw 'swiss missing' }
    } finally { $env:CLIP_BRAND_FONTS = $hadB; $script:InstalledFontNames = $savedNames } }
Check 'Windows named through the seam (CLIP_PLATFORM=windows) adds nothing either' {
    $had = @($env:CLIP_PLATFORM, $env:CLIP_PLATFORM_TEST); try { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'windows'; Equal (Test-ClipIsMac) $false; Equal @(Get-BrandMacFontSubfolders).Count 0 } finally { $env:CLIP_PLATFORM = $had[0]; $env:CLIP_PLATFORM_TEST = $had[1] } }
