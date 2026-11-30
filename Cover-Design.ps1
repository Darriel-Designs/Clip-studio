# The cover designer: the brand system (identity, colour, type) and the cover templates built from it.
# Loaded by Hook-Cover.ps1, so the clip maker, the Brand page and the tests all draw covers with the same code.
#
# The test of a brand is the PROFILE GRID: a stranger lands on the page and sees nine covers at once. So:
#   1. A brand is three colours and two typefaces, nothing more: an ACCENT, an INK (the dark) and a PAPER (the light),
#      a headline face and a supporting face chosen as a pair.
#   2. A cover is a TEMPLATE: a fixed layout inside the middle 3:4 of the picture (the part a profile grid shows),
#      which takes every colour and letter from the brand. Change the brand and every cover changes with it.
#   3. A template is drawn as one see-through layer the size of the whole picture, so it can shade or tint the
#      picture behind the words as well as place them. The clip maker lays that layer over the first seconds.
# Everything is measured in the pixels of a "safe box" 1080 wide and 1440 high: the 3:4 crop, whatever the clip's shape.
# ASCII-only source.

# ---------- colour ----------
function Get-ColourLum([string]$hex) {
    $v = 0..2 | ForEach-Object { $x = [Convert]::ToInt32($hex.Substring(1 + 2 * $_, 2), 16) / 255.0; if ($x -le 0.03928) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }
    return 0.2126 * $v[0] + 0.7152 * $v[1] + 0.0722 * $v[2]
}
# How far apart two colours are for reading, from 1 (the same) to 21 (black on white). 4.5 reads as text, 3 as big letters.
function Get-ColourContrast([string]$a, [string]$b) { $l1 = Get-ColourLum $a; $l2 = Get-ColourLum $b; if ($l1 -lt $l2) { $l1, $l2 = $l2, $l1 }; return ($l1 + 0.05) / ($l2 + 0.05) }
# Which of two colours reads better on $bg.
function Get-ReadableOn([string]$bg, [string]$one, [string]$two) { if ((Get-ColourContrast $bg $one) -ge (Get-ColourContrast $bg $two)) { return $one } else { return $two } }
# The colour seen when $top lies over $under at $alpha (0 to 1).
function Get-ColourOver([string]$top, [string]$under, [double]$alpha) {
    $t = 0..2 | ForEach-Object { [Convert]::ToInt32($top.Substring(1 + 2 * $_, 2), 16) }; $u = 0..2 | ForEach-Object { [Convert]::ToInt32($under.Substring(1 + 2 * $_, 2), 16) }
    return '#' + ((0..2 | ForEach-Object { ([int][Math]::Round($t[$_] * $alpha + $u[$_] * (1 - $alpha))).ToString('X2') }) -join '')
}
# How strong the ink shade must be behind a headline, from 0.72 to 0.92: enough that the headline colour reads (4.5)
# and the accent shows (3) even where the picture behind is pure white, such as a white shirt or a bright window.
# The cover is drawn before the picture is known, so it is made safe for the worst picture.
function Get-CoverShadeAlpha([string]$Ink, [string]$Paper, [string]$Accent) {
    $chase = ((Get-ColourContrast $Ink $Accent) -ge 3.4)      # an accent too dark to show on the ink is boxed, not coloured
    for ($a = 0.72; $a -lt 0.915; $a += 0.02) {
        $mix = Get-ColourOver $Ink '#FFFFFF' $a
        if ((Get-ColourContrast $mix $Paper) -ge 4.5 -and (-not $chase -or (Get-ColourContrast $mix $Accent) -ge 3)) { break }
    }
    return [Math]::Round([Math]::Min(0.92, $a), 2)
}
function ConvertTo-CssRgba([string]$hex, [double]$alpha) {
    $n = 0..2 | ForEach-Object { [Convert]::ToInt32($hex.Substring(1 + 2 * $_, 2), 16) }
    return "rgba($($n[0]),$($n[1]),$($n[2]),$($alpha.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)))"
}

# ---------- type ----------
# A pair is a headline face and a supporting face that belong together. wide / wideCaps: how wide an average letter
# is, as a part of the letter height (used to work out how many lines a headline takes before it is drawn).
# need: the family that has to be installed on the PC for the headline. Inter ships with the app in Fonts\.
$script:BrandTypePairs = [ordered]@{
    poster    = @{ label = 'Poster';    head = 'Anton';             stack = "'Anton','Impact','Arial Black'";                   weight = 400; stretch = '';    wide = 0.43; wideCaps = 0.45; lh = 1.10; track = '0.005em'; caps = $true;  sub = 'Inter';   subCss = 'font-weight:700;letter-spacing:.16em;text-transform:uppercase'; subScale = 1.0;  band = @(17, 84); need = 'Anton';            says = 'Tall poster capitals with a clean label. Loud and tidy.' }
    bold      = @{ label = 'Bold';      head = 'Archivo Black';     stack = "'Archivo Black','Arial Black','Segoe UI Black'";   weight = 400; stretch = '';    wide = 0.61; wideCaps = 0.70; lh = 1.08; track = '-0.015em'; caps = $false; sub = 'Inter';   subCss = 'font-weight:700;letter-spacing:.16em;text-transform:uppercase'; subScale = 1.0;  band = @(9, 90); need = 'Archivo Black';    says = 'Wide heavy letters. Confident, friendly, easy to read small.' }
    editorial = @{ label = 'Editorial'; head = 'Archivo Black';     stack = "'Archivo Black','Arial Black','Segoe UI Black'";   weight = 400; stretch = '';    wide = 0.61; wideCaps = 0.70; lh = 1.08; track = '-0.015em'; caps = $false; sub = 'Georgia'; subCss = 'font-style:italic;font-weight:400;letter-spacing:.01em';            subScale = 1.3;  band = @(9, 90); need = 'Archivo Black';    says = 'Heavy headline, italic serif label. Reads like a magazine.' }
    swiss     = @{ label = 'Swiss';     head = 'Inter';             stack = "'Inter','Segoe UI',sans-serif";                    weight = 700; stretch = '';    wide = 0.57; wideCaps = 0.67; lh = 1.06; track = '-0.035em'; caps = $false; sub = 'Inter';   subCss = 'font-weight:600;letter-spacing:.16em;text-transform:uppercase'; subScale = 1.0;  band = @(14, 88); need = '';                 says = 'One family, tight and calm. For a brand that does not shout.' }
    signal    = @{ label = 'Signal';    head = 'Bahnschrift';       stack = "'Bahnschrift','Arial Narrow',sans-serif";          weight = 700; stretch = '75%'; wide = 0.44; wideCaps = 0.49; lh = 1.08; track = '0.005em'; caps = $true;  sub = 'Inter';   subCss = 'font-weight:700;letter-spacing:.16em;text-transform:uppercase'; subScale = 1.0;  band = @(13, 87); need = 'Bahnschrift';      says = 'Narrow road-sign capitals. Sport, tech, news.' }
    modern    = @{ label = 'Modern';    head = 'Montserrat Black';  stack = "'Montserrat Black','Montserrat','Arial Black'";    weight = 900; stretch = '';    wide = 0.66; wideCaps = 0.76; lh = 1.08; track = '-0.02em';  caps = $false; sub = 'Inter';   subCss = 'font-weight:700;letter-spacing:.16em;text-transform:uppercase'; subScale = 1.0;  band = @(12, 88); need = 'Montserrat';       says = 'Round geometric weight. Modern and open.' }
    friendly  = @{ label = 'Friendly';  head = 'Poppins Black';     stack = "'Poppins Black','Poppins','Arial Black'";          weight = 900; stretch = '';    wide = 0.66; wideCaps = 0.76; lh = 1.10; track = '-0.02em';  caps = $false; sub = 'Inter';   subCss = 'font-weight:700;letter-spacing:.16em;text-transform:uppercase'; subScale = 1.0;  band = @(14, 88); need = 'Poppins';          says = 'Soft round letters. Warm and approachable.' }
}
# A Mac also keeps typefaces in folders INSIDE its font folders (a font pack a program installs under /Library/Fonts, a family
# kept in its own folder in ~/Library/Fonts), and the font reader (Text.ps1, FontBook.Add) lists only the files directly in a
# folder it is given. So on a Mac each folder below the machine's font folders (Get-ClipFontDirs), three levels down and no
# more than 300 of them, is handed to the same reader. Windows and every other machine: nothing is added, the list is as before.
function Get-BrandMacFontSubfolders {
    if (-not (Test-ClipIsMac)) { return @() }
    $out = New-Object System.Collections.Generic.List[string]; $level = @(Get-ClipFontDirs | Where-Object { $_ -and [IO.Directory]::Exists($_) })
    for ($depth = 1; $depth -le 3 -and $level.Count -gt 0; $depth++) {
        $next = New-Object System.Collections.Generic.List[string]
        foreach ($d in $level) {
            try { $subs = [IO.Directory]::GetDirectories($d) } catch { continue }
            [Array]::Sort($subs, [StringComparer]::OrdinalIgnoreCase)
            foreach ($s in $subs) { if ([IO.Path]::GetFileName($s).StartsWith('.')) { continue }; if ($out.Count -ge 300) { return @($out) }; $out.Add($s); $next.Add($s) }
        }
        $level = @($next)
    }
    return @($out)
}
function Add-BrandMacFontFolders {
    if (-not (Test-ClipIsMac)) { return }
    Initialize-ClipFonts      # the machine's own folders and the app's Fonts folder first (Text.ps1), so these come after and a folder is read once
    foreach ($d in @(Get-BrandMacFontSubfolders)) { [ClipStudio.FontBook]::Add([string]$d, $false) }
}
$script:InstalledFontNames = $null
# The faces of the app's own Fonts folder that a cover page loads itself: one row for each @font-face rule of Get-BrandFontFaceCss (below), which writes its rules from this list and from nothing
# else. family: the name the page gives the face. Both pages that draw a cover begin with these rules: a clip's own cover (Get-CoverPageHtml) and the Brand page's picture (Hook-Cover.ps1,
# New-BrandPreview). That picture also loads Barlow Condensed (Hook-Cover.ps1, Get-BrandPageFaceCss) for its own words; a clip's cover does not, so that face is not in this list.
$script:BrandCoverFaces = @(
    @{ family = 'Inter'; weight = 400; file = 'Inter-Regular.ttf' }
    @{ family = 'Inter'; weight = 500; file = 'Inter-Medium.ttf' }
    @{ family = 'Inter'; weight = 600; file = 'Inter-SemiBold.ttf' }
    @{ family = 'Inter'; weight = 700; file = 'Inter-Bold.ttf' }
)
# The family names a Mac (or PowerShell 7) offers the brand. THE RULE (FORGE, 11-29 3:51 pm): a face in the app's Fonts folder counts for a pair only if the cover page loads it.
#   A face installed on the machine counts as a typeface list names it: its family, its typographic family, and a variable font's named instances.
#   A face of the app's own Fonts folder (FontFace.App; Initialize-ClipFonts reads that folder) counts only when its file is in $script:BrandCoverFaces, and then under the one family name the
#   page gives it there ('Inter'). Every other file in that folder is one of the shell's look fonts (Web/ui/ui.css) or something dropped in later: no cover page loads it, so a headline set
#   in it would be drawn in a stand-in. That holds for a variable font's named instance ('Archivo Black' from Archivo[wdth,wght].ttf) and for a plain .ttf that has a pair's name alike.
# Windows PowerShell 5.1 never comes here: it asks Windows for the installed faces (Test-BrandFont).
function Get-BrandFamilies {
    $all = @(Get-ClipFontFamilies)
    $loaded = @{}; foreach ($row in $script:BrandCoverFaces) { $loaded[([string]$row.file).ToLower()] = [string]$row.family }
    $counts = @{}
    foreach ($f in [ClipStudio.FontBook]::Faces) {
        if ($f.App) {
            $file = [IO.Path]::GetFileName([string]$f.Path).ToLower()
            if ($loaded.ContainsKey($file)) { $counts[$loaded[$file].ToLower()] = 1 }
            continue
        }
        $fam = $(if ($f.TypoFamily) { [string]$f.TypoFamily } else { [string]$f.Family })
        foreach ($n in @([string]$f.Family, [string]$f.TypoFamily)) { if ($n) { $counts[$n.ToLower()] = 1 } }
        foreach ($inst in @($f.Instances)) {
            $w = @(([string]$inst -split ' ') | Where-Object { $_ -and $_ -ne 'Regular' -and $_ -ne 'Bold' -and $_ -ne 'Italic' })
            $n = $(if ($w.Count -eq 0) { $fam } else { $fam + ' ' + ($w -join ' ') }); if ($n.Length -gt 31) { $n = $n.Substring(0, 31) }
            $counts[$n.ToLower()] = 1
        }
    }
    return @($all | Where-Object { $counts.ContainsKey($_.ToLower()) })
}
# Is a typeface family on this PC? ('' = nothing needed.) A family counts when any installed name starts with it.
function Test-BrandFont([string]$family) {
    if (-not $family) { return $true }
    if ($null -eq $script:InstalledFontNames -and $env:CLIP_BRAND_FONTS) { $script:InstalledFontNames = @($env:CLIP_BRAND_FONTS -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }      # lets a test see what a PC with only these faces gets
    if ($null -eq $script:InstalledFontNames -and -not (Test-ClipDrawingRoute)) { try { Add-BrandMacFontFolders; $script:InstalledFontNames = @(Get-BrandFamilies) } catch { $script:InstalledFontNames = @() } }      # PowerShell 7 and a Mac: the names in the font files of the app's Fonts folder and the machine's (Text.ps1)
    if ($null -eq $script:InstalledFontNames) {
        try { Add-Type -AssemblyName System.Drawing; $script:InstalledFontNames = @((New-Object Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }) } catch { $script:InstalledFontNames = @() }
    }
    return [bool](@($script:InstalledFontNames | Where-Object { $_ -eq $family -or $_ -like "$family *" }).Count)
}
# The pairs this PC can draw, in order.
function Get-BrandPairNames { return @($script:BrandTypePairs.Keys | Where-Object { Test-BrandFont $script:BrandTypePairs[$_].need }) }
# The pair a brand uses. A brand saved before pairs existed keeps the lettering it chose ('custom').
function Get-BrandPair($Brand) {
    $k = [string]$Brand.pair
    if ($k -and $script:BrandTypePairs.Contains($k)) { $p = $script:BrandTypePairs[$k].Clone(); $p.key = $k; return $p }
    $f = ([string]$Brand.font -replace "['`"<>;{}]", ''); if (-not $f) { $f = 'Segoe UI Black' }
    return @{ key = 'custom'; label = ($f -replace ' Heavy| Black', ''); head = $f; stack = "'$f','Segoe UI Black','Arial Black',sans-serif"; weight = 900; stretch = ''; wide = 0.60; wideCaps = 0.70; lh = 1.10; track = '-0.01em'; caps = $false
              sub = 'Inter'; subCss = 'font-weight:700;letter-spacing:.16em;text-transform:uppercase'; subScale = 1.0; band = @(12, 88); need = $f; says = 'The lettering this brand was saved with.' }
}
# The faces a cover page loads ($script:BrandCoverFaces: Inter), from the app's own Fonts folder, for the page Edge draws.
function Get-BrandFontFaceCss {
    $dir = Join-Path $PSScriptRoot 'Fonts'; $css = ''
    foreach ($w in $script:BrandCoverFaces) {
        $f = Join-Path $dir ([string]$w.file)
        if (Test-Path $f) { $css += "@font-face{font-family:'$($w.family)';font-weight:$($w.weight);src:url('$(ConvertTo-CoverFileUrl $f)')}`n" }
    }
    return $css
}

# ---------- the cover templates ----------
# box: where the headline may go inside the safe box (1080 x 1440). anchor: which edge of the box it grows from.
# The boxes stop short of the right edge low down, where the feed puts its own buttons, and above the bottom
# corner where a profile tile prints the view count.
# maxFs: the biggest letters, for a face of ordinary width. lines: the most lines a headline may take.
# treat: what the template does to the picture behind the words unless the brand says otherwise.
$script:CoverTemplates = [ordered]@{
    marquee  = @{ label = 'Marquee';  says = 'Headline low on the left over a soft shade, with a short accent rule. The face stays clear.';      box = @{ X = 72;  Y = 690; W = 850; H = 590 }; anchor = 'bottom'; align = 'left';   maxFs = 106; lines = 4; treat = 'scrim' }
    masthead = @{ label = 'Masthead'; says = 'An accent strip across the top carries the series, the headline sits low. The strips line up along a row.'; box = @{ X = 72;  Y = 690; W = 850; H = 590 }; anchor = 'bottom'; align = 'left';   maxFs = 102; lines = 4; treat = 'scrim' }
    card     = @{ label = 'Card';     says = 'A paper card low in the picture with the series on a tab. Reads on any footage.';                    box = @{ X = 112; Y = 800; W = 800; H = 450 }; anchor = 'bottom'; align = 'left';   maxFs = 98;  lines = 4; treat = 'none' }
    keyline  = @{ label = 'Keyline';  says = 'A thin frame inside the crop, the headline centred low. Quiet, like a gallery label.';              box = @{ X = 150; Y = 740; W = 780; H = 520 }; anchor = 'bottom'; align = 'center'; maxFs = 108; lines = 4; treat = 'scrim' }
    wash     = @{ label = 'Wash';     says = 'The whole picture tinted in the brand colour, a centred headline low. The strongest set on a page.'; box = @{ X = 140; Y = 640; W = 800; H = 640 }; anchor = 'bottom'; align = 'center'; maxFs = 124; lines = 4; treat = 'tint' }
    spine    = @{ label = 'Spine';    says = 'An accent spine down the left edge with the series set along it. Every tile carries the stripe.';    box = @{ X = 168; Y = 690; W = 750; H = 590 }; anchor = 'bottom'; align = 'left';   maxFs = 102; lines = 4; treat = 'scrim' }
    classic  = @{ label = 'Classic';  says = 'The headline on blocks, a card or outlined letters, set by hand. The look from before templates.';   box = @{ X = 90;  Y = 86;  W = 900; H = 520 }; anchor = 'top';    align = 'center'; maxFs = 96;  lines = 3; treat = 'none' }
}
$script:CoverMinFs = 58      # below this a headline cannot be read on a profile tile
# In a band of its own over a moving picture (a Reactions clip) the headline is read at arm's length on a phone: its capital
# letters must stand at least this many pixels tall in a 1920 frame. Anton's capitals are CoverCapRatio of the font size tall (measured).
$script:CoverSlotMinCaps = 80
$script:CoverCapRatio = 0.86

# ---------- starter kits ----------
# One click to a respectable page: a palette, a type pair and a template that were chosen to go together.
$script:BrandKits = [ordered]@{
    nightshift = @{ label = 'Night Shift'; says = 'Black, off-white and signal yellow. Poster capitals.';   accent = '#FFD400'; ink = '#0B0B0F'; paper = '#F5F3EE'; pair = 'poster';    template = 'marquee';  caps = $true;  round = 0;  treat = 'auto' }
    broadsheet = @{ label = 'Broadsheet';  says = 'Warm paper and editorial red. A magazine in a feed.';    accent = '#C8201A'; ink = '#141210'; paper = '#F4EFE6'; pair = 'editorial'; template = 'card';     caps = $false; round = 0;  treat = 'auto' }
    courtside  = @{ label = 'Court Side';  says = 'Navy and orange under a masthead. Sport and news.';      accent = '#FF5A1F'; ink = '#0A1A2F'; paper = '#FFFFFF'; pair = 'bold';      template = 'masthead'; caps = $false; round = 0;  treat = 'auto'; size = 'XL' }
    afterglow  = @{ label = 'Afterglow';   says = 'Every cover washed in one pink. Calm, tight lettering.'; accent = '#E8336D'; ink = '#1A0B2E'; paper = '#FFF7F0'; pair = 'swiss';     template = 'wash';     caps = $false; round = 26; treat = 'auto' }
    fieldnotes = @{ label = 'Field Notes'; says = 'Forest green with a lime spine down every tile.';        accent = '#B8F04A'; ink = '#10231C'; paper = '#F2F0E6'; pair = 'signal';    template = 'spine';    caps = $true;  round = 0;  treat = 'auto' }
    gallery    = @{ label = 'Gallery';     says = 'Black, white and brass inside a thin frame.';            accent = '#D9B45B'; ink = '#0E0E10'; paper = '#FFFFFF'; pair = 'swiss';     template = 'keyline';  caps = $false; round = 0;  treat = 'auto' }
}
# Puts a kit on a brand. Identity (name, handle, logo, series) is the creator's own and is never touched.
function Set-BrandKit($Brand, [string]$Kit) {
    if (-not $script:BrandKits.Contains($Kit)) { return $Brand }
    $k = $script:BrandKits[$Kit]
    foreach ($f in 'accent', 'ink', 'paper', 'template', 'caps', 'round', 'treat') { $Brand[$f] = $k[$f] }
    $pair = [string]$k.pair      # a PC without the face still gets a real pair: tall capitals stay tall capitals (Bahnschrift comes with Windows), the rest get Inter
    if (-not (Test-BrandFont $script:BrandTypePairs[$pair].need)) { $pair = if ($pair -eq 'poster' -and (Test-BrandFont 'Bahnschrift')) { 'signal' } else { 'swiss' } }
    $Brand.pair = $pair; $Brand.font = [string]$script:BrandTypePairs[$pair].head; $Brand.kit = $Kit; $Brand.size = $(if ($k.size) { [string]$k.size } else { 'L' }); $Brand.tilt = 0; $Brand.position = 'upper'; $Brand.firstFrame = $true
    return (Sync-BrandLegacy $Brand)
}
# The old colour names (block, text, highlight) are what the Classic template and older code read. They follow the palette.
function Sync-BrandLegacy($Brand) {
    # font is also the lettering of the captions, which are drawn from the faces installed on the PC. Inter is not
    # installed (it lives in the app's folder), so its nearest installed relation stands in there.
    $k = [string]$Brand.pair
    if ($k -and $script:BrandTypePairs.Contains($k)) { $Brand.font = if ([string]$script:BrandTypePairs[$k].head -eq 'Inter') { 'Segoe UI Semibold' } else { [string]$script:BrandTypePairs[$k].head } }
    if ([string]$Brand.template -ne 'classic') {
        $Brand.block = [string]$Brand.paper; $Brand.text = [string]$Brand.ink; $Brand.highlight = [string]$Brand.accent
        $Brand.highlightText = Get-ReadableOn ([string]$Brand.accent) ([string]$Brand.ink) ([string]$Brand.paper)
    }
    return $Brand
}

# Changes one palette colour ($Role: accent, ink or paper) and brings the older colour names along with it.
function Set-BrandPaletteColour($Brand, [string]$Role, [string]$Hex) {
    if ('accent', 'ink', 'paper' -notcontains $Role -or $Hex -notmatch '^#[0-9A-Fa-f]{6}$') { return $Brand }
    $Brand[$Role] = $Hex.ToUpper(); $Brand.kit = ''
    if ([string]$Brand.template -eq 'classic') {
        $darkBlock = ((Get-ColourLum ([string]$Brand.block)) -lt (Get-ColourLum ([string]$Brand.text)))
        if ($darkBlock) { $Brand.block = [string]$Brand.ink; $Brand.text = [string]$Brand.paper } else { $Brand.block = [string]$Brand.paper; $Brand.text = [string]$Brand.ink }
        $Brand.highlight = [string]$Brand.accent; $Brand.preset = 'custom'
        $Brand.highlightText = if ([string]$Brand.shape -eq 'outline') { [string]$Brand.accent } else { Get-ReadableOn ([string]$Brand.accent) ([string]$Brand.ink) ([string]$Brand.paper) }
    }
    return (Sync-BrandLegacy $Brand)
}
# Changes the type pair. A pair comes with its own habit for capitals; the creator can still switch that after.
function Set-BrandPair($Brand, [string]$Pair) {
    if (-not $script:BrandTypePairs.Contains($Pair)) { return $Brand }
    $Brand.pair = $Pair; $Brand.caps = [bool]$script:BrandTypePairs[$Pair].caps; $Brand.kit = ''
    return (Sync-BrandLegacy $Brand)
}

# ---------- identity ----------
# Up to two letters to stand for the brand when there is no logo: the first letters of the first two words.
function Get-BrandMonogram([string]$Name, [string]$Handle) {
    $src = ([string]$Name).Trim(); if (-not $src) { $src = ([string]$Handle).Trim().TrimStart('@') }
    $words = @($src -split '[^A-Za-z0-9]+' | Where-Object { $_ })
    if (-not $words.Count) { return '' }
    if ($words.Count -eq 1) { return $words[0].Substring(0, [Math]::Min(2, $words[0].Length)).ToUpper() }
    return ($words[0].Substring(0, 1) + $words[1].Substring(0, 1)).ToUpper()
}

# ---------- series ----------
# A headline may carry its own series and number: "[Reacts] #12 the headline". Returns @{ Label; Number; Text }.
function Split-CoverTitle([string]$Text) {
    $t = ([string]$Text).Trim(); $label = ''; $num = $null
    if ($t -match '^\[([^\]]{1,24})\]\s*(.*)$') { $label = $Matches[1].Trim(); $t = $Matches[2] }
    if ($t -match '^#(\d{1,4})\s+(.+)$') { $num = [int]$Matches[1]; $t = $Matches[2] }
    return @{ Label = $label; Number = $num; Text = $t.Trim() }
}
function Get-CoverTitleKey([string]$Text) { return ((Split-CoverTitle $Text).Text -replace '[^A-Za-z0-9]+', ' ').Trim().ToLower() }
# The number a headline gets: its own if it has one, else the one it was given before, else the next in the run.
# Returns @{ Number; New } and changes nothing; Register-CoverNumber is what keeps it.
function Get-CoverNumber([string]$Text, $Brand) {
    $own = (Split-CoverTitle $Text).Number; if ($null -ne $own) { return @{ Number = $own; New = $false } }
    if ([string]$Brand.numbering -ne 'auto') { return @{ Number = $null; New = $false } }
    $key = Get-CoverTitleKey $Text
    if ($key -and $Brand.numbers -and $Brand.numbers.ContainsKey($key)) { return @{ Number = [int]$Brand.numbers[$key]; New = $false } }
    return @{ Number = [Math]::Max(1, [int]$Brand.nextNumber); New = $true }
}
# What the small label on a cover says: the series when there is one, else the handle when the brand signs its covers.
function Get-CoverTag([string]$Text, $Brand, $Number) {
    $s = Split-CoverTitle $Text
    $label = if ($s.Label) { $s.Label } elseif ($Brand.seriesOn -and ([string]$Brand.series).Trim()) { ([string]$Brand.series).Trim() } elseif ($Brand.sign -and ([string]$Brand.handle).Trim()) { '@' + ([string]$Brand.handle).Trim().TrimStart('@') } else { '' }
    $n = if ($null -ne $s.Number) { $s.Number } elseif ($null -ne $Number) { $Number } else { $null }
    return @{ Label = $label; Number = $n; NumberText = $(if ($null -ne $n) { ([int]$n).ToString('00') } else { '' }); Text = $s.Text }
}
# The look a cover was drawn in, as one word. Two covers with the same word belong to the same set.
function Get-BrandLookKey($Brand) {
    if ([string]$Brand.template -eq 'classic') { return ('classic', $Brand.shape, $Brand.font, $Brand.block, $Brand.text, $Brand.highlight -join '|').ToLower() }
    return ($Brand.template, $Brand.pair, $Brand.accent, $Brand.ink, $Brand.paper, [bool]$Brand.caps, $Brand.treat -join '|').ToLower()
}

# ---------- layout ----------
# The safe box for a picture $W x $H: the middle 3:4, in a canvas measured so that the box is always 1080 x 1440.
# U is how many real pixels one canvas pixel is. For an upright 9:16 clip the box starts 240 down, as on a profile grid.
function Get-CoverSafeBox([int]$W, [int]$H) {
    if ($W -le 0 -or $H -le 0) { $W = 1080; $H = 1920 }
    $u = [Math]::Min([double]$W, $H * 0.75) / 1080.0
    $cw = [int][Math]::Round($W / $u); $ch = [int][Math]::Round($H / $u)
    return @{ U = $u; CanvasW = $cw; CanvasH = $ch; X = [int][Math]::Floor(($cw - 1080) / 2.0); Y = [int][Math]::Floor(($ch - 1440) / 2.0); W = 1080; H = 1440 }
}
function Get-CoverPlainText([string]$Text) { return (((Split-CoverTitle $Text).Text -replace '\*', '') -replace $script:EmojiPattern, '').Trim() }
# How many lines $Text takes when a line holds $perLine letters. A word longer than a line is broken.
function Get-CoverLineCount([string]$Text, [int]$perLine) {
    if ($perLine -lt 1) { $perLine = 1 }
    $lines = 0; $used = 0
    foreach ($w in @($Text -split '\s+' | Where-Object { $_ })) {
        $len = $w.Length
        if ($len -gt $perLine) { if ($used -gt 0) { $lines++ }; $lines += [int][Math]::Floor($len / $perLine); $used = $len % $perLine; continue }
        if ($used -eq 0) { $used = $len } elseif ($used + 1 + $len -le $perLine) { $used += 1 + $len } else { $lines++; $used = $len }
    }
    if ($used -gt 0) { $lines++ }
    return $lines
}
# How a headline sets in lines $room letter-heights wide: @{ Lines; Broken }. Capitals and figures are wider than
# small letters, so a punch word in CAPITALS takes more room. Broken: a word is wider than a whole line.
function Measure-CoverLines([string]$Text, [double]$wide, [double]$wideCaps, [bool]$caps, [double]$room) {
    $lines = 0; $used = 0.0; $broken = $false; $gap = $wide * 0.5
    foreach ($w in @($Text -split '\s+' | Where-Object { $_ })) {
        $big = if ($caps) { $w.Length } else { ([regex]::Matches($w, '[A-Z0-9]')).Count }
        $u = $big * $wideCaps + ($w.Length - $big) * $wide
        if ($u -gt $room) { $broken = $true; if ($used -gt 0) { $lines++ }; $n = [int][Math]::Floor($u / $room); $lines += $n; $used = $u - $n * $room; continue }
        if ($used -eq 0) { $used = $u } elseif ($used + $gap + $u -le $room) { $used += $gap + $u } else { $lines++; $used = $u }
    }
    if ($used -gt 0) { $lines++ }
    return @{ Lines = $lines; Broken = $broken }
}
# The letter size a headline gets in a template: the biggest that keeps it inside the template's box and line count
# without breaking a word. Returns @{ FontSize; Lines; Fits; MaxFs; PerLine }. Fits is $false when even the smallest
# readable size overflows. $Box: another box than the template's own (a layout that gives the headline its own band).
function Get-CoverFit([string]$Text, $Brand, [string]$Template, $Box = $null, [double]$Lh = 0, [int]$MaxLines = 0) {
    if (-not $Template) { $Template = [string]$Brand.template }; if (-not $script:CoverTemplates.Contains($Template)) { $Template = 'marquee' }
    $t = $script:CoverTemplates[$Template]; $p = Get-BrandPair $Brand
    if ($Box) { $t = @{ box = $Box; maxFs = $t.maxFs; lines = $t.lines } }
    if ($MaxLines -gt 0 -and $MaxLines -lt [int]$t.lines) { $t = @{ box = $t.box; maxFs = $t.maxFs; lines = $MaxLines } }      # a band that asks for at most this many lines (the headline above his face: two)
    $plain = Get-CoverPlainText $Text; $caps = [bool]$Brand.caps
    $scale = switch ([string]$Brand.size) { 'M' { 0.88 } 'XL' { 1.12 } default { 1.0 } }
    $max = [int]($t.maxFs * [Math]::Max(0.85, [Math]::Min(1.3, 0.60 / [double]$p.wide)) * $scale)
    $fs = $max; $m = $null; $per = 0; $lhF = if ($Lh -gt 0) { $Lh } else { [double]$p.lh }
    while ($true) {
        $room = $t.box.W * 0.96 / $fs; $per = [int][Math]::Floor($room / $(if ($caps) { [double]$p.wideCaps } else { [double]$p.wide }))
        $m = Measure-CoverLines $plain ([double]$p.wide) ([double]$p.wideCaps) $caps $room
        if (-not $m.Broken -and $m.Lines -le $t.lines -and ($m.Lines * $fs * $lhF) -le $t.box.H) { return @{ FontSize = $fs; Lines = $m.Lines; Fits = $true; MaxFs = $max; PerLine = $per } }
        if ($fs -le $script:CoverMinFs) { break }
        $fs = [Math]::Max($script:CoverMinFs, [int]($fs * $(if ($Box) { 0.98 } else { 0.94 })))      # a band of its own is stepped finely: every pixel of it counts
    }
    return @{ FontSize = $fs; Lines = $m.Lines; Fits = $false; MaxFs = $max; PerLine = $per }
}
# About how many letters a headline may have before it stops fitting.
function Get-CoverMaxLetters($Brand, [string]$Template) {
    if (-not $Template) { $Template = [string]$Brand.template }; if (-not $script:CoverTemplates.Contains($Template)) { $Template = 'marquee' }
    $t = $script:CoverTemplates[$Template]; $p = Get-BrandPair $Brand; $wide = if ($Brand.caps) { [double]$p.wideCaps } else { [double]$p.wide }
    $lines = [Math]::Min([int]$t.lines, [int][Math]::Floor($t.box.H / ($script:CoverMinFs * [double]$p.lh)))
    return [int]([Math]::Floor($t.box.W / ($script:CoverMinFs * $wide)) * $lines * 0.86)
}
# Where the headline sits in a picture $W x $H, in real pixels: @{ X; Y; W; H } and the crop it must stay inside.
function Get-CoverTextRect($Brand, [int]$W, [int]$H, [string]$Template) {
    if (-not $Template) { $Template = [string]$Brand.template }; if (-not $script:CoverTemplates.Contains($Template)) { $Template = 'marquee' }
    $sb = Get-CoverSafeBox $W $H; $u = $sb.U; $safe = @{ X = [int]($sb.X * $u); Y = [int]($sb.Y * $u); W = [int](1080 * $u); H = [int](1440 * $u) }
    if ($Template -eq 'classic') {
        $m = Get-HookCoverMargin $H $Brand; $k = $W / 1080.0
        return @{ X = [int](90 * $k); Y = $m; W = [int](900 * $k); H = [int](360 * $k); Safe = $safe; Inside = ($m -ge $safe.Y -and ($m + [int](360 * $k)) -le ($safe.Y + $safe.H)) }
    }
    $b = $script:CoverTemplates[$Template].box
    $r = @{ X = [int](($sb.X + $b.X) * $u); Y = [int](($sb.Y + $b.Y) * $u); W = [int]($b.W * $u); H = [int]($b.H * $u); Safe = $safe }
    $r.Inside = ($r.X -ge $safe.X -and $r.Y -ge $safe.Y -and ($r.X + $r.W) -le ($safe.X + $safe.W) -and ($r.Y + $r.H) -le ($safe.Y + $safe.H))
    return $r
}

# ---------- checks ----------
# A check's sentence as it is shown: its first clause (up to ": ", ". ", ", so " or "; "), 12 words or fewer, with the
# whole sentence kept for a tooltip. @{ Short; Full } (Full is '' when the sentence is already that short).
function Get-BrandShortLine([string]$Text) {
    $t = ([string]$Text).Trim(); $s = $t
    foreach ($cut in ': ', '. ', ', so ', '; ') { $i = $s.IndexOf($cut); if ($i -gt 0) { $s = $s.Substring(0, $i) } }
    $s = $s.TrimEnd('.')
    return [ordered]@{ Short = $s; Full = $(if ($s -ne $t.TrimEnd('.')) { $t } else { '' }) }
}
# Every check item gets Short and Full: the shown line and the whole sentence, of Good when it passes and of Bad when not.
function Add-BrandCheckLine($Item) { $l = Get-BrandShortLine $(if ($Item.Ok) { $Item.Good } else { $Item.Bad }); $Item.Short = $l.Short; $Item.Full = $l.Full; return $Item }
# The palette, judged for reading. Each item is @{ Ok; Good; Bad; Short; Full }: one plain sentence either way, and the line shown.
function Test-BrandPalette($Brand) {
    $a = [string]$Brand.accent; $i = [string]$Brand.ink; $p = [string]$Brand.paper; $out = @()
    $ip = Get-ColourContrast $i $p
    $out += @{ Ok = ($ip -ge 7); Good = 'Ink and paper read cleanly against each other'; Bad = 'Ink and paper are too close: make one much darker and the other much lighter' }
    $best = [Math]::Max((Get-ColourContrast $a $i), (Get-ColourContrast $a $p))
    $out += @{ Ok = ($best -ge 4.5); Good = 'Words on the accent colour can be read'; Bad = 'The accent is a middle tone: neither ink nor paper reads on it. Go brighter or deeper' }
    $tpl = [string]$Brand.template; $bg = if ($tpl -eq 'card') { $p } else { $i }
    $out += @{ Ok = ((Get-ColourContrast $a $bg) -ge 3); Good = 'The accent stands out where this cover uses it'; Bad = $(if ($tpl -eq 'card') { 'The accent is too pale for the paper card, so punch words are boxed instead of coloured' } else { 'The accent is too dark to show on the shade, so punch words are boxed instead of coloured' }) }
    return @($out | ForEach-Object { Add-BrandCheckLine $_ })
}
# The page, judged as a set. $Titles are the headlines of the covers in the grid; $Recent is what was really drawn
# lately (the brand's own record, newest last). Each item is @{ Ok; Key; Good; Bad; Short; Full }.
function Test-BrandCohesion($Brand, [string[]]$Titles, $Recent) {
    $out = @(); $tpl = [string]$Brand.template; $titles = @($Titles | Where-Object { $_ })
    # 1. one look across the grid
    $rec = @($Recent | Where-Object { $_ } | Select-Object -Last 9); $mine = Get-BrandLookKey $Brand
    $looks = @($rec | ForEach-Object { [string]$_.look } | Where-Object { $_ } | Select-Object -Unique)
    $other = @($rec | Where-Object { [string]$_.look -ne $mine }).Count
    if (-not $rec.Count) { $out += @{ Ok = $true; Key = 'mix'; Good = 'One look for every cover from here on'; Bad = '' } }
    else { $out += @{ Ok = ($other -eq 0); Key = 'mix'; Good = "Your last $($rec.Count) cover$(if ($rec.Count -ne 1) { 's' }) share one look"; Bad = "$other of your last $($rec.Count) covers were made in $(if ($looks.Count -gt 2) { "$($looks.Count - 1) other looks" } else { 'another look' }). Make those clips again, or the page reads as mixed until they scroll off" } }
    # 2. reading
    $bad = @(Test-BrandPalette $Brand | Where-Object { -not $_.Ok } | Select-Object -First 1)
    if ($tpl -eq 'classic') { $cr = Get-ColourContrast ([string]$Brand.text) ([string]$Brand.block); $out += @{ Ok = ($cr -ge 4.5); Key = 'contrast'; Good = 'The headline reads at a glance'; Bad = 'The words and their block are too close in colour to read fast' } }
    elseif ($bad.Count) { $out += @{ Ok = $false; Key = 'contrast'; Good = ''; Bad = $bad[0].Bad } }
    else { $out += @{ Ok = $true; Key = 'contrast'; Good = 'The headline reads at a glance'; Bad = '' } }
    # 3. headlines that do not fit the crop
    $long = @($titles | Where-Object { -not (Get-CoverFit $_ $Brand $tpl).Fits }); $small = @($titles | Where-Object { $f = Get-CoverFit $_ $Brand $tpl; $f.Fits -and $f.FontSize -lt 68 })
    $cap = Get-CoverMaxLetters $Brand $tpl
    if ($long.Count) { $out += @{ Ok = $false; Key = 'length'; Good = ''; Bad = "$($long.Count) of $($titles.Count) headlines $(if ($long.Count -eq 1) { 'is' } else { 'are' }) too long for this cover. Keep $(if ($long.Count -eq 1) { 'it' } else { 'them' }) under about $cap letters" } }
    elseif ($small.Count -gt [Math]::Max(1, $titles.Count / 3)) { $out += @{ Ok = $false; Key = 'length'; Good = ''; Bad = "$($small.Count) of $($titles.Count) headlines only fit in small letters. Shorter headlines read from the grid" } }
    else { $out += @{ Ok = $true; Key = 'length'; Good = 'Every headline fits the cover'; Bad = '' } }
    # 4. inside the part a profile shows
    $in = (Get-CoverTextRect $Brand 1080 1920 $tpl).Inside
    $out += @{ Ok = [bool]$in; Key = 'safe'; Good = 'All the words are inside the part your page shows'; Bad = 'The headline sits where a profile page crops it off. Move it down to Upper' }
    # 5. the cover is on the frame a profile shows
    $out += @{ Ok = [bool]$Brand.firstFrame; Key = 'frame'; Good = 'The cover is on frame one, the picture your page shows'; Bad = 'The cover drops in late, so your page shows bare video instead of covers' }
    # 6. the series reads as a set
    if ($Brand.seriesOn) {
        $has = [bool]([string]$Brand.series).Trim()
        $out += @{ Ok = $has; Key = 'series'; Good = $(if ([string]$Brand.numbering -eq 'auto') { 'Every cover carries the series and its number' } else { 'Every cover carries the series name' }); Bad = 'The series is on but has no name yet' }
    }
    # 7. the lettering is really on this PC
    $pr = Get-BrandPair $Brand
    if (-not (Test-BrandFont $pr.need)) { $out += @{ Ok = $false; Key = 'font'; Good = ''; Bad = "$($pr.head) is not on this $(if (Test-ClipIsMac) { 'Mac' } else { 'PC' }), so covers are drawn in a stand-in. Pick another pair" } }
    return @($out | ForEach-Object { Add-BrandCheckLine $_ })
}

# ---------- drawing ----------
# The script that makes a headline fit: it runs in the page Edge draws and shrinks the letters until the headline
# is inside its box and no word is wider than a line. The size worked out beforehand is nearly always right; this is
# the guarantee. Only a word too wide even at the smallest size is broken.
$script:CoverFitScript = "<script>document.querySelectorAll('.hd').forEach(function(e){var m=+e.dataset.maxh,n=+e.dataset.min,f=parseFloat(e.style.fontSize);while((e.offsetHeight>m||e.scrollWidth>e.clientWidth+1)&&f>n){f=Math.max(n,f*0.95);e.style.fontSize=f+'px';}if(e.scrollWidth>e.clientWidth+1){e.style.overflowWrap='anywhere';}});</script>"

# One cover as a layer: @{ Css; Html; CanvasW; CanvasH; U }. The layer is CanvasW x CanvasH canvas pixels and
# see-through wherever the template leaves the picture alone. $Scope is a class name that keeps its styles to itself.
# $Slot (Top, Bottom, in pixels of the picture): a layout that has faces where the headline would normally go, or a
# player bar there, names its own band for it. The headline is then set inside that band with its foot on the band's
# foot, the shade stays inside the band, and whatever the template draws elsewhere (the masthead's strip, the keyline's
# frame) is drawn around the band instead, so no face is covered.
function Get-CoverLayer([string]$Text, $Brand, [int]$W, [int]$H, [string]$Scope = 'c0', $Number, $Slot = $null) {
    $tpl = [string]$Brand.template; if (-not $script:CoverTemplates.Contains($tpl) -or $tpl -eq 'classic') { $tpl = 'marquee' }
    $t = $script:CoverTemplates[$tpl]; $p = Get-BrandPair $Brand; $sb = Get-CoverSafeBox $W $H
    $tag = Get-CoverTag $Text $Brand $Number; $fit = Get-CoverFit $tag.Text $Brand $tpl
    $cA = [string]$Brand.accent; $cI = [string]$Brand.ink; $cP = [string]$Brand.paper; $onA = Get-ReadableOn $cA $cI $cP
    $enc = { param($s) [Net.WebUtility]::HtmlEncode([string]$s) }
    $treat = [string]$Brand.treat; if ('none', 'scrim', 'tint' -notcontains $treat) { $treat = [string]$t.treat }
    $fs = [int]$fit.FontSize; $designedFs = $fs; $r = [int]$Brand.round; $cw = $sb.CanvasW; $ch = $sb.CanvasH; $sy = $sb.Y; $sx = $sb.X
    $box = $t.box
    $inSlot = [bool]($Slot -and ([double]$Slot.Bottom - [double]$Slot.Top) -ge 150 * $sb.U); $slotTop = 0; $slotFoot = 0
    $lhU = [double]$p.lh; $ruleH = 0; $ruleGap = 0; $ruleOn = $true; $levelName = ''
    $cm = 1.0; $barS = 0      # in a band the label, the strip and the paddings are set smaller, so the room goes to the headline
    if ($inSlot) {
        $tagged = [bool]($tag.Label -or $tag.NumberText)
        $cm = 0.66; $barS = if ($tagged) { 88 } else { 18 }
        $chrome = switch ($tpl) { 'marquee' { [int]((48 + $(if ($tagged) { 80 } else { 0 })) * $cm) } 'masthead' { $barS + 18 } 'card' { [int]((118 + $(if ($tagged) { 64 } else { 0 })) * $cm) } 'keyline' { 96 + $(if ($tagged) { 30 } else { 0 }) } 'wash' { [int]($(if ($tagged) { 124 } else { 0 }) * $cm) } default { 0 } }
        $slotTop = [int]([double]$Slot.Top / $sb.U) - $sy; $slotFoot = [int]([double]$Slot.Bottom / $sb.U) - $sy; $lift = if ($tpl -eq 'keyline') { 27 } else { 0 }
        $bh = [int][Math]::Max(60, $slotFoot - $slotTop - $chrome)
        $box = @{ X = $box.X; W = $box.W; Y = $slotFoot - $lift - $bh; H = $bh }
        $ml = 0; if ($Slot.PSObject.Properties['MaxLines']) { $ml = [int]$Slot.MaxLines }
        $fit = Get-CoverFit $tag.Text $Brand $tpl $box 0 $ml; $fs = [int]$fit.FontSize
        # The headline is read at arm's length: when the band is too short for capitals CoverSlotMinCaps tall, the accent rule above the
        # headline is made thinner and set closer, then dropped, and the lines are set closer, before the letters are made smaller than that.
        $floorFs = [int][Math]::Ceiling($script:CoverSlotMinCaps / $script:CoverCapRatio)
        if ($tpl -eq 'marquee' -and $fs -lt $floorFs) {
            $extra = if ($tagged) { [int](80 * $cm) } else { 0 }; $bestFs = $fs
            foreach ($lv in @(@{ N = 'thin rule'; Rule = 9; Gap = 8; Lh = 1.04; On = $true }, @{ N = 'no rule'; Rule = 0; Gap = 0; Lh = 1.0; On = $false })) {
                $bh2 = [int][Math]::Max(60, $slotFoot - $slotTop - $lv.Rule - $lv.Gap - $extra); $box2 = @{ X = $t.box.X; W = $t.box.W; Y = $slotFoot - $lift - $bh2; H = $bh2 }
                $fit2 = Get-CoverFit $tag.Text $Brand $tpl $box2 ([double]$lv.Lh) $ml
                if ([int]$fit2.FontSize -gt $bestFs) { $bestFs = [int]$fit2.FontSize; $fit = $fit2; $fs = $bestFs; $box = $box2; $lhU = [double]$lv.Lh; $ruleH = [int]$lv.Rule; $ruleGap = [int]$lv.Gap; $ruleOn = [bool]$lv.On; $levelName = [string]$lv.N }
                if ($bestFs -ge $floorFs) { break }
            }
        }
    }
    # A wide or square picture has no profile crop to sit inside, so a cover that is set from the left starts at the
    # picture's own left edge (a spine down the middle of a widescreen frame is not a spine).
    if ($sx -gt 0 -and [string]$t.align -eq 'left') { $sx = 0 }

    # what happens to the picture behind the words
    $shade = ''
    $hasTag = [bool]$tag.Label; $hasNum = [bool]$tag.NumberText
    # where the words begin: the shade is at full strength from there down, and fades out above so a face stays clear.
    # A short headline leaves more of the picture alone; a long one is still on a shade from its first line.
    $above = switch ($tpl) { 'marquee' { 48 + $(if ($hasTag -or $hasNum) { 80 } else { 0 }) } 'wash' { $(if ($hasTag -or $hasNum) { 124 } else { 0 }) } default { 0 } }
    $below = if ($tpl -eq 'keyline') { 46 } else { 0 }
    $topY = $sy + [Math]::Max(380, [int]($box.Y + $box.H - $below - $fit.Lines * $fit.FontSize * $lhU - $above))
    $sa = Get-CoverShadeAlpha $cI $cP $cA
    $low = "linear-gradient(to bottom,$(ConvertTo-CssRgba $cI 0) $($topY - 250)px,$(ConvertTo-CssRgba $cI ($sa * 0.45)) $($topY - 120)px,$(ConvertTo-CssRgba $cI $sa) $($topY - 12)px,$(ConvertTo-CssRgba $cI ([Math]::Min(0.94, $sa + 0.08))) 100%)"
    $high = "linear-gradient(to bottom,$(ConvertTo-CssRgba $cI 0.86) 0,$(ConvertTo-CssRgba $cI 0.82) $($sy + 300)px,$(ConvertTo-CssRgba $cI 0.5) $($sy + 620)px,$(ConvertTo-CssRgba $cI 0) $($sy + 920)px)"
    $even = "linear-gradient($(ConvertTo-CssRgba $cI 0.56),$(ConvertTo-CssRgba $cI 0.56))"
    switch ($treat) {
        'scrim' { $shade = if ($t.anchor -eq 'top') { $high } elseif ($t.anchor -eq 'middle') { $even } else { $low } }
        # a veil of the accent over the whole picture, light enough up where the face is that the person is still
        # seen, deepening to the full colour (and then the ink) where the words sit
        'tint'  { $shade = "linear-gradient(to bottom,$(ConvertTo-CssRgba $cI 0) $($topY - 160)px,$(ConvertTo-CssRgba $cI 0.42) $($topY - 12)px,$(ConvertTo-CssRgba $cI 0.62) 100%),linear-gradient(to bottom,$(ConvertTo-CssRgba $cA 0.2) 0,$(ConvertTo-CssRgba $cA 0.2) $($topY - 270)px,$(ConvertTo-CssRgba $cA 0.6) $($topY - 120)px,$(ConvertTo-CssRgba $cA 0.86) $($topY - 12)px,$(ConvertTo-CssRgba $cA 0.88) 100%)" }
    }
    # a light accent (yellow, lime) carries dark letters, so its tint deepens in its own colour instead of going dark
    if ($treat -eq 'tint' -and (Get-ColourLum $cA) -gt 0.45) { $shade = "linear-gradient(to bottom,$(ConvertTo-CssRgba $cA 0.2) 0,$(ConvertTo-CssRgba $cA 0.2) $($topY - 270)px,$(ConvertTo-CssRgba $cA 0.62) $($topY - 120)px,$(ConvertTo-CssRgba $cA 0.9) $($topY - 12)px,$(ConvertTo-CssRgba $cA 0.94) 100%)" }
    # in a band of its own the shade does not run to the bottom of the picture: it rises to full strength under the words and ends with the band
    if ($inSlot -and $shade) {
        $bc = if ($treat -eq 'tint') { $cA } else { $cI }; $ba = if ($treat -eq 'tint') { 0.88 } else { $sa }; $s1 = $sy + $slotFoot; $s0 = $sy + $slotTop
        # the band is where no face is: the shade rises inside it (never above its top, where the upper chin is) and is gone at its foot (the lower face starts just under it)
        # Where the words begin in the band, without the 380 px floor a whole-picture cover uses: a band high in the frame (the
        # one-person OVER slot, 250 to 480-570 px) ends above that floor, and a rise that ended below the band's foot put the stops
        # out of order (606 px, then 547), which the browser draws as a one-row cut at 606 (round 5). The rise always ends by the foot.
        $wTop = $sy + [int]($box.Y + $box.H - $below - $fit.Lines * $fit.FontSize * $lhU - $above)
        # The one-person OVER slot (the only band that sets MaxLines) has the top of the frame above it, no face: its rise may start
        # above the band's top, so the shade has no edge there either. A band under his chin keeps its rise inside the band.
        $rEnd = [Math]::Min([Math]::Max($wTop - 14, $s0 + 12), $s1 - 4)
        $rA = if ($ml -gt 0) { [Math]::Max(0, $rEnd - 136) } else { [Math]::Max($s0, $rEnd - 136) }; $rMid = [Math]::Round(($rA + $rEnd) / 2.0)
        # the foot: under his chin the shade is gone 12 px under the band (the lower face starts just under it). In the OVER slot his face
        # box starts 30 px under the band, and a 16 px fade still read as a soft line across his hair (round 5, clip 03, looked at), so
        # there it eases out over 40 px: full to 12 px above the foot, gone 28 px under it.
        $foot = if ($ml -gt 0) { "$(ConvertTo-CssRgba $bc $ba) $([Math]::Max($rEnd, $s1 - 12))px,$(ConvertTo-CssRgba $bc ($ba * 0.55)) $($s1 + 6)px,$(ConvertTo-CssRgba $bc ($ba * 0.18)) $($s1 + 18)px,$(ConvertTo-CssRgba $bc 0) $($s1 + 28)px" } else { "$(ConvertTo-CssRgba $bc $ba) $($s1 - 4)px,$(ConvertTo-CssRgba $bc 0) $($s1 + 12)px" }
        $shade = "linear-gradient(to bottom,$(ConvertTo-CssRgba $bc 0) $($rA)px,$(ConvertTo-CssRgba $bc ($ba * 0.5)) $($rMid)px,$(ConvertTo-CssRgba $bc $ba) $($rEnd)px,$foot)"
    }
    # the colour the headline is set in, and what is behind it
    $onCard = ($tpl -eq 'card'); $behind = if ($onCard) { $cP } elseif ($treat -eq 'tint') { $cA } else { $cI }
    # over a tint the picture darkens the accent, so light letters read unless the accent is itself a light colour
    $ink = if ($onCard) { $cI } elseif ($treat -eq 'tint') { if ((Get-ColourLum $cA) -gt 0.45) { $cI } else { $cP } } else { $cP }
    $glow = if ($onCard -or $ink -ne $cP) { '' } elseif ($treat -eq 'none') { 'text-shadow:0 3px 14px rgba(0,0,0,.85),0 0 3px rgba(0,0,0,.7);' } else { 'text-shadow:0 2px 3px rgba(0,0,0,.34),0 3px 22px rgba(0,0,0,.38);' }
    # punch words: the accent as a colour where it shows, otherwise a box
    $s = ".$Scope"
    # A boxed word: the box is drawn as a band the height of the capitals, so boxes on neighbouring lines never touch.
    $band = @($p.band); $boxed = { param($bg, $fg) "$s .hd b{font-weight:inherit;color:$fg;padding:0 .14em;margin:0 -.02em;background:linear-gradient(to bottom,transparent $($band[0])%,$bg $($band[0])%,$bg $($band[1])%,transparent $($band[1])%);-webkit-box-decoration-break:clone;box-decoration-break:clone;text-shadow:none}" }
    if ($treat -eq 'tint' -and -not $onCard) { $pc = if ((Get-ColourContrast $cA $ink) -ge 3) { $cA } elseif ($ink -eq $cP) { $cI } else { $cP }; $punch = & $boxed $ink $pc }
    elseif ((Get-ColourContrast $cA $behind) -ge 3) { $punch = "$s .hd b{font-weight:inherit;color:$cA}" }
    else { $punch = & $boxed $cA $onA }
    $emoji = ((Get-HookCoverCss $Brand $fs $s) -split "`n" | Where-Object { $_ -match '\.e\{' }) -join "`n"
    $headCss = "font-family:$($p.stack);font-weight:$($p.weight);$(if ($p.stretch) { "font-stretch:$($p.stretch);" })font-size:${fs}px;line-height:$lhU;letter-spacing:$($p.track);$(if ($Brand.caps) { 'text-transform:uppercase;' })text-wrap:balance;color:$ink;$glow"
    $tagLen = [Math]::Max(1, ([string]$tag.Label).Length + $(if ($tag.NumberText) { 1 + $tag.NumberText.Length } else { 0 })); $tagWide = if ([string]$p.subCss -match 'uppercase') { 0.86 } else { 0.5 }
    $subFs = { param([double]$px, [double]$room = 800) [int][Math]::Max(26, [Math]::Min($px * [double]$p.subScale, $room / ($tagLen * $tagWide))) }
    $subCss = "font-family:'$($p.sub)','Segoe UI',sans-serif;$($p.subCss);line-height:1;white-space:nowrap"
    $numCss = "font-family:$($p.stack);font-weight:$($p.weight);$(if ($p.stretch) { "font-stretch:$($p.stretch);" })line-height:1;letter-spacing:0"
    $head = "<div class=`"hd`" data-maxh=`"$($box.H)`" data-min=`"$($script:CoverMinFs)`" style=`"width:$($box.W)px;$headCss;text-align:$($t.align)`">$(ConvertTo-HookHtml $tag.Text)</div>"
    $label = & $enc $tag.Label; $num = $tag.NumberText
    $bottom = 1440 - ($box.Y + $box.H)      # how far the headline's box stops above the bottom of the safe box
    $body = ''; $numLit = ''; $numSoft = ''; $numPlain = ''
    if ($hasNum) {      # the number, set after the label
        $gap = if ($hasTag) { '.7em' } else { '0' }; $lit = if ((Get-ColourContrast $cA $cI) -ge 3) { $cA } else { $cP }
        $numLit = "<span style=`"color:$lit;margin-left:$gap`">$num</span>"; $numSoft = "<span style=`"margin-left:$gap;opacity:.82`">$num</span>"; $numPlain = "<span style=`"margin-left:$gap`">$num</span>"
    }

    switch ($tpl) {
        'marquee' {
            $line = ''
            $rh = if ($levelName) { $ruleH } else { [int](14 * $cm) }; $rg = if ($levelName) { $ruleGap } else { [int](34 * $cm) }
            $ruleHtml = ''; if ($ruleOn) { $ruleHtml = "<div style=`"width:132px;height:${rh}px;background:$cA;margin-bottom:${rg}px;border-radius:$([int]($r * 0.14))px`"></div>" }
            if ($hasTag -or $hasNum) { $line = "<div style=`"$subCss;font-size:$(& $subFs (52 * $cm) $box.W)px;color:$cP;margin-bottom:$([int](24 * $cm))px;$glow`">$label$numLit</div>" }
            $body = "<div style=`"position:absolute;left:$($box.X)px;bottom:${bottom}px;width:$($box.W)px;display:flex;flex-direction:column;align-items:flex-start`">$line$ruleHtml$head</div>"
        }
        'masthead' {
            $bar = if ($hasTag -or $hasNum) { 136 } else { 28 }
            # in the whole picture (the feed) the strip would hang in mid air, so the picture above it is closed in ink: a header, with the strip as its foot
            $strip = $(if ($sy -gt 0) { "<div style=`"position:absolute;left:-${sx}px;top:-${sy}px;width:${cw}px;height:$($sy + 1)px;background:linear-gradient(to bottom,$(ConvertTo-CssRgba $cI 0.94),$(ConvertTo-CssRgba $cI 0.86))`"></div>" } else { '' }) + "<div style=`"position:absolute;left:-${sx}px;top:0;width:${cw}px;height:${bar}px;background:$cA`"></div>"
            if ($hasTag) { $strip += "<div style=`"position:absolute;left:72px;top:0;height:${bar}px;display:flex;align-items:center;$subCss;font-size:$(& $subFs 54 $(if ($hasNum) { 740 } else { 930 }))px;color:$onA`">$label</div>" }
            if ($hasNum) { $strip += "<div style=`"position:absolute;right:$(72 - ($cw - 1080 - $sx))px;top:0;height:${bar}px;display:flex;align-items:center;$numCss;font-size:86px;color:$onA`">$num</div>" }
            $body = "$strip<div style=`"position:absolute;left:$($box.X)px;bottom:${bottom}px`">$head</div>"
            if ($inSlot) {      # the strip sits on the headline, across the picture, instead of across the top (where a face is)
                $st2 = "<div style=`"position:relative;margin-left:-$($sx + $box.X)px;width:${cw}px;height:${barS}px;background:$cA;margin-bottom:18px`">"
                if ($hasTag) { $st2 += "<div style=`"position:absolute;left:$($sx + 72)px;top:0;height:${barS}px;display:flex;align-items:center;$subCss;font-size:$(& $subFs 38 $(if ($hasNum) { 740 } else { 930 }))px;color:$onA`">$label</div>" }
                if ($hasNum) { $st2 += "<div style=`"position:absolute;right:72px;top:0;height:${barS}px;display:flex;align-items:center;$numCss;font-size:58px;color:$onA`">$num</div>" }
                $body = "<div style=`"position:absolute;left:$($box.X)px;bottom:${bottom}px;width:$($box.W)px`">$st2</div>$head</div>"
            }
        }
        'card' {
            $tab = ''
            if ($hasTag -or $hasNum) { $tab = "<div style=`"position:absolute;left:44px;top:0;transform:translateY(-50%);background:$cA;color:$onA;padding:$([int](16 * $cm))px 26px $([int](17 * $cm))px;border-radius:$([int]($r * 0.3))px;$subCss;font-size:$(& $subFs (44 * $cm) 800)px`">$label$numSoft</div>" }
            $padTop = [int]($(if ($tab) { 74 } else { 50 }) * $cm)
            $body = "<div style=`"position:absolute;left:56px;bottom:${bottom}px;width:968px;box-sizing:border-box;background:$cP;padding:${padTop}px 56px $([int](54 * $cm))px;border-radius:$([int]($r * 0.9))px;box-shadow:0 22px 50px rgba(0,0,0,.45);border-bottom:14px solid $cA`">$tab$head</div>"
        }
        'keyline' {
            $outside = if ($sy -gt 0) { "<div style=`"position:absolute;left:-${sx}px;top:-${sy}px;width:${cw}px;height:${sy}px;background:$(ConvertTo-CssRgba $cI 0.6)`"></div><div style=`"position:absolute;left:-${sx}px;top:1440px;width:${cw}px;height:$($ch - $sy - 1440)px;background:$(ConvertTo-CssRgba $cI 0.6)`"></div>" } else { '' }
            $chip = ''
            if ($hasTag -or $hasNum) { $chip = "<div style=`"position:absolute;left:0;top:46px;width:1080px;text-align:center;transform:translateY(-50%)`"><span style=`"display:inline-block;background:$cA;color:$onA;padding:16px 30px 17px;border-radius:$([int]($r * 0.3))px;$subCss;font-size:$(& $subFs 44 760)px`">$label$numSoft</span></div>" }
            $body = "$outside<div style=`"position:absolute;left:42px;top:42px;width:996px;height:1356px;box-sizing:border-box;border:7px solid $cP;border-radius:$([int]($r * 0.7))px`"></div>$chip<div style=`"position:absolute;left:$($box.X)px;bottom:${bottom}px;width:$($box.W)px;display:flex;flex-direction:column;align-items:center`">$head<div style=`"width:96px;height:10px;background:$cA;margin-top:36px`"></div></div>"
            if ($inSlot) {      # the frame is drawn round the band, not round the whole picture (it would cross a forehead)
                $ft = $slotTop + $(if ($hasTag -or $hasNum) { 30 } else { 0 })
                $chip2 = if ($chip) { $chip -replace 'top:46px', "top:${ft}px" } else { '' }
                $body = "<div style=`"position:absolute;left:42px;top:${ft}px;width:996px;height:$($slotFoot - $ft)px;box-sizing:border-box;border:7px solid $cP;border-radius:$([int]($r * 0.7))px`"></div>$chip2<div style=`"position:absolute;left:$($box.X)px;bottom:${bottom}px;width:$($box.W)px;display:flex;flex-direction:column;align-items:center`">$head<div style=`"width:96px;height:10px;background:$cA;margin-top:24px`"></div></div>"
            }
        }
        'wash' {
            $pill = ''
            if ($hasTag -or $hasNum) { $pill = "<div style=`"display:inline-block;border:5px solid $ink;color:$ink;padding:13px 28px 14px;border-radius:$([int](8 + $r * 0.9))px;margin-bottom:$([int](40 * $cm))px;$subCss;font-size:$(& $subFs (46 * $cm) 700)px`">$label$numPlain</div>" }
            $body = "<div style=`"position:absolute;left:$($box.X)px;bottom:${bottom}px;width:$($box.W)px;display:flex;flex-direction:column;align-items:center`">$pill$head</div>"
        }
        'spine' {
            $spine = "<div style=`"position:absolute;left:0;top:-${sy}px;width:104px;height:${ch}px;background:$cA`"></div>"
            if ($hasTag) { $spine += "<div style=`"position:absolute;left:0;top:0;width:104px;height:1440px;display:flex;align-items:center;justify-content:center`"><div style=`"writing-mode:vertical-rl;transform:rotate(180deg);$subCss;font-size:$(& $subFs 50 1100)px;color:$onA`">$label</div></div>" }
            if ($hasNum) { $spine += "<div style=`"position:absolute;left:0;top:54px;width:104px;text-align:center;$numCss;font-size:64px;color:$onA`">$num</div>" }
            $body = "$spine<div style=`"position:absolute;left:$($box.X)px;bottom:${bottom}px`">$head</div>"
        }
    }
    # the brand's own mark, when it signs its covers with one: the logo, or the monogram on an accent disc
    $mark = ''
    if ($Brand.markOn) {
        $mono = Get-BrandMonogram ([string]$Brand.name) ([string]$Brand.handle); $logo = [string]$Brand.logo
        $mx = if ($tpl -eq 'spine') { 150 } else { 72 }; $my = if ($tpl -eq 'masthead') { 176 } elseif ($tpl -eq 'keyline') { 92 } else { 64 }
        $side = if ($tpl -eq 'masthead' -or $tpl -eq 'card' -or $tpl -eq 'keyline') { "right:$(if ($tpl -eq 'keyline') { 92 } else { 72 })px" } else { "left:${mx}px" }
        if ($logo -and (Test-Path -LiteralPath $logo)) { $mark = "<div style=`"position:absolute;$side;top:${my}px;width:112px;height:112px;background:url('$((ConvertTo-CoverFileUrl $logo) -replace "'", '%27')') center/contain no-repeat`"></div>" }
        elseif ($mono) { $mark = "<div style=`"position:absolute;$side;top:${my}px;width:104px;height:104px;border-radius:52px;background:$cA;color:$onA;display:flex;align-items:center;justify-content:center;$numCss;font-size:$(if ($mono.Length -gt 1) { 46 } else { 58 })px`">$(& $enc $mono)</div>" }
    }
    $css = "$punch`n$emoji`n"; $shadeHtml = ''
    if ($shade) { $shadeHtml = "<div style=`"position:absolute;left:0;top:0;width:100%;height:100%;background:$shade`"></div>" }
    $html = "<div class=`"cv $Scope`" style=`"position:absolute;left:0;top:0;width:${cw}px;height:${ch}px;overflow:hidden`">$shadeHtml<div style=`"position:absolute;left:${sx}px;top:${sy}px;width:1080px;height:1440px`">$body$mark</div></div>"
    return @{ Css = $css; Html = $html; CanvasW = $cw; CanvasH = $ch; U = $sb.U; Fit = $fit; Designed = $designedFs; Tag = $tag; InSlot = $inSlot; Level = $levelName; CapPx = [int][Math]::Round([double]$fit.FontSize * $script:CoverCapRatio * $sb.U); Room = $(if ($inSlot) { [int]($slotFoot - $slotTop) } else { 0 }) }
}

# A whole page holding one cover layer for a picture $W x $H, ready for Edge to draw with a see-through background.
function Get-CoverPageHtml([string]$Text, $Brand, [int]$W, [int]$H, $Number, $Slot = $null) {
    $L = Get-CoverLayer $Text $Brand $W $H 'c0' $Number $Slot; $script:LastCoverLayer = $L
    $k = ([double]$L.U).ToString('0.#####', [Globalization.CultureInfo]::InvariantCulture)
    return "<!doctype html><html><head><meta charset=`"utf-8`"><style>`n$(Get-BrandFontFaceCss)html,body{margin:0;background:transparent;width:${W}px;height:${H}px;overflow:hidden}`n.stage{position:absolute;left:0;top:0;width:$($L.CanvasW)px;height:$($L.CanvasH)px;transform:scale($k);transform-origin:0 0}`n$($L.Css)</style></head><body><div class=`"stage`">$($L.Html)</div>$($script:CoverFitScript)</body></html>"
}

# The height of the picture a cover is for, when the caller gave only the width: the clip maker's own height if it
# is one of the shapes clips are made in, else an upright 9:16.
function Get-CoverPictureHeight([int]$W) {
    $h = 0; try { $h = [int](Get-Variable -Name H -Scope Script -ValueOnly -ErrorAction Stop) } catch { $h = 0 }
    foreach ($s in @(@(9, 16), @(16, 9), @(1, 1), @(4, 5))) { if ($h -gt 0 -and [Math]::Abs($W * $s[1] / $s[0] - $h) -le 2) { return $h } }
    return [int][Math]::Round($W * 16 / 9.0)
}
# Draws a template cover as a see-through picture $W x $H. Returns @{ Path; Width; Height; Layer }, or $null.
function New-HookCoverLayer([string]$Text, [int]$W, [int]$H, [string]$OutDir, $Brand, $Number, $Slot = $null) {
    if ($H -le 0) { $H = Get-CoverPictureHeight $W }
    try {
        New-Item -ItemType Directory -Force $OutDir | Out-Null
        $id = [Guid]::NewGuid().ToString('N'); $html = Join-Path $OutDir "$id.html"; $png = Join-Path $OutDir "$id.png"
        [IO.File]::WriteAllText($html, (Get-CoverPageHtml $Text $Brand $W $H $Number $Slot), (New-Object Text.UTF8Encoding($false)))
        $ok = Invoke-EdgeShot $html $png $W $H
        Remove-Item $html -Force -ErrorAction SilentlyContinue
        if (-not $ok) { return $null }
        $wh = Get-ClipImageSize $png; $bw = $wh[0]; $bh = $wh[1]      # through System.Drawing under 5.1 as before; the PNG's header under 7 and on a Mac (Image.ps1)
        if ($bw -ne $W -or $bh -lt $H) { Remove-Item $png -Force -ErrorAction SilentlyContinue; return $null }      # a picture of the wrong size would sit in the wrong place
        $made = @{ Path = $png; Width = $bw; Height = $bh; Layer = $true }
        $ll = $script:LastCoverLayer; if ($ll -and $ll.InSlot) { $made.InSlot = $true; $made.FontSize = [int]$ll.Fit.FontSize; $made.CapPx = [int]$ll.CapPx; $made.Lines = [int]$ll.Fit.Lines; $made.Level = [string]$ll.Level; $made.Room = [int]$ll.Room; $made.Fits = [bool]$ll.Fit.Fits; $made.MaxFs = [int]$ll.Designed }
        return $made
    } catch { Add-SilentError $_; return $null }
}

# ---------- the Brand page's picture ----------
# (The stock gradient tiles that stood in for a clip's frame are gone, by the audit's ruling 8: with no clips at all the
# Brand page shows plain tiles.)
# One cover on an upright 9:16 clip as a small tile $TileW wide: cropped to the middle 3:4 (a profile grid) or
# whole (the feed). Returns @{ Css; Html; Height }.
function Get-CoverTile([string]$Text, $Brand, [string]$Scope, [int]$TileW, [bool]$Cropped, [string]$Background, $Number) {
    $inv = [Globalization.CultureInfo]::InvariantCulture; $k = $TileW / 1080.0
    $th = if ($Cropped) { [int][Math]::Round(1440 * $k) } else { [int][Math]::Round(1920 * $k) }
    $top = if ($Cropped) { [int][Math]::Round(-240 * $k) } else { 0 }
    if ([string]$Brand.template -eq 'classic' -or -not [string]$Brand.template) {
        $t = (Split-CoverTitle $Text).Text; $css = Get-HookCoverCss $Brand (Get-HookFontSize $t $Brand) ".$Scope"
        $inner = "<div class=`"$Scope`" style=`"position:absolute;left:0;top:$(Get-HookCoverMargin 1920 $Brand)px;width:1080px;text-align:center`"><div class=`"box`"><span class=`"h`">$(ConvertTo-HookHtml $t)</span></div></div>"
    } else { $layer = Get-CoverLayer $Text $Brand 1080 1920 $Scope $Number; $css = $layer.Css; $inner = $layer.Html }
    $html = "<div style=`"position:relative;width:${TileW}px;height:${th}px;overflow:hidden;$Background`"><div style=`"position:absolute;left:0;top:${top}px;width:1080px;height:1920px;transform:scale($($k.ToString('0.#####', $inv)));transform-origin:0 0`">$inner</div></div>"
    return @{ Css = $css; Html = $html; Height = $th }
}
