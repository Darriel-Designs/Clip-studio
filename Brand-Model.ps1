# The Brand page's model: what the Brand screen offers and how one change to a brand is made, in one place for the web
# page (Routes\brand.ps1) and the window (Clip-Brand.ps1). Host-neutral: no window, no Windows-only call, nothing is
# written here (Save-Brand in Hook-Cover.ps1 writes brand.json). Dot-source after Hook-Cover.ps1 (it loads Cover-Design.ps1).
# ASCII-only source.

# The swatches a creator can pick for their own brand (not the app's colours), by role.
$script:BrandSwatches = [ordered]@{
    accent = @('#FFD400', '#FF5A1F', '#C8201A', '#E8336D', '#8B5CFF', '#2F6BFF', '#B8F04A', '#D9B45B')
    ink    = @('#0B0B0F', '#141210', '#0A1A2F', '#1A0B2E', '#10231C', '#2A0F12')
    paper  = @('#FFFFFF', '#F5F3EE', '#F4EFE6', '#FFF7F0', '#F2F0E6', '#EAF2FF')
}
# The three colours, their names and what each is for.
$script:BrandRoles = @(
    [ordered]@{ Key = 'accent'; Label = 'Accent'; Tip = 'The one colour that is yours: punch words, the series strip, the rule. Use it sparingly and it gets noticed.' },
    [ordered]@{ Key = 'ink'; Label = 'Ink'; Tip = 'The dark: the shade behind the words, and the words on a paper card.' },
    [ordered]@{ Key = 'paper'; Label = 'Paper'; Tip = 'The light: the headline on a shade, and the card itself.' })
# Every segmented row of the Brand screen: its label, its choices as value=label, its tooltip.
$script:BrandSegs = [ordered]@{
    size        = @{ Label = 'Size'; Opts = @('M=Medium', 'L=Large', 'XL=Huge'); Tip = 'The biggest the headline may be. Long headlines step down by themselves so they stay inside the cover.' }
    caps        = @{ Label = 'Letters'; Opts = @('no=As typed', 'yes=ALL CAPS'); Tip = '' }
    numbering   = @{ Label = 'Number'; Opts = @('off=Off', 'auto=Count up'); Tip = 'Count up: each new headline gets the next number, and keeps it when the clip is made again. A headline can carry its own by starting with #12.' }
    treat       = @{ Label = 'Picture'; Opts = @('auto=Default', 'none=Clean', 'scrim=Shade', 'tint=Tint'); Tip = 'What the cover does to the picture behind the words. Default is what the template was designed with. Clean leaves it alone. Shade darkens it in your ink. Tint washes it in your accent.' }
    shape       = @{ Label = 'Shape'; Opts = @('blocks=Blocks', 'card=Card', 'outline=Outline'); Tip = 'Blocks: a block behind each line. Card: one card with a coloured edge. Outline: big edged letters with no block.' }
    position    = @{ Label = 'Sits'; Opts = @('top=Top', 'upper=Upper', 'middle=Middle'); Tip = 'Upper is inside the part of the video your profile page shows. Top gets cut off there.' }
    tilt        = @{ Label = 'Tilt'; Opts = @('-3=Left', '0=Straight', '3=Right'); Tip = '' }
    round       = @{ Label = 'Corners'; Opts = @('0=Square', '26=Soft', '50=Round'); Tip = '' }
    captionSize = @{ Label = 'Captions'; Opts = @('S=Small', 'M=Medium', 'L=Large'); Tip = 'How big the words you say are on a clip. Medium is capital letters about 80 pixels tall on a full-height clip. All three stay clear of the buttons the apps draw over a video. Not shown in the preview.' }
    firstFrame  = @{ Label = 'Appears'; Opts = @('yes=On frame one', 'no=Drops in'); Tip = 'On frame one: the cover is there on the very first frame, which is the picture your profile page shows. Drops in: it arrives a moment after the video starts, so the page shows the bare video.' }
    emoji       = @{ Label = 'Emoji'; Opts = @('sticker=Sticker', 'plain=Plain'); Tip = 'Sticker: bigger, tilted, richer colour with a dark cartoon edge. Plain: the standard emoji in line with the words.' }
    camPlace    = @{ Label = 'You'; Opts = @('band=Box', 'left=Left', 'centre=Middle', 'right=Right'); Tip = 'Where you go when your camera was recorded on its own (Home, Record my camera on its own): cut out of your green screen and placed over the full picture. Box keeps the old camera box on top. Not shown in the preview.' }
    camSize     = @{ Label = 'Your size'; Opts = @('S=Small', 'M=Medium', 'L=Large'); Tip = '' }
}

# One change to a brand, made the way the Brand screen's own controls make it. $Op: '' (none), kit, template, pair, colour,
# seg, text, next, switch, logo-clear, logo-set. $TestLogo: a script block that says whether a picture path may be the logo
# (the caller knows where chosen pictures are kept); without one a logo cannot be set here. Returns @{ Brand; Bad }.
$script:BrandTexts = [ordered]@{ name = 40; handle = 30; series = 24 }
function Invoke-BrandChange($b, [string]$Op, [string]$Key, [string]$Value, [scriptblock]$TestLogo = $null) {
    switch ($Op) {
        '' { }
        'kit' { if (-not $script:BrandKits.Contains($Key)) { return @{ Bad = 'Not a kit.' } }; $b = Set-BrandKit $b $Key }
        'template' { if (-not $script:CoverTemplates.Contains($Key)) { return @{ Bad = 'Not a cover template.' } }; $b.template = $Key; $b.kit = ''; $b = Sync-BrandLegacy $b }
        'pair' { if (-not $script:BrandTypePairs.Contains($Key) -or (@(Get-BrandPairNames) -notcontains $Key)) { return @{ Bad = "Not a type pair this $(if (Test-ClipIsMac) { 'Mac' } else { 'PC' }) can draw." } }; $b = Set-BrandPair $b $Key }
        'colour' {
            if ('accent', 'ink', 'paper' -notcontains $Key) { return @{ Bad = 'Not one of the three colours.' } }
            $t = ([string]$Value).Trim(); if ($t -match '^[0-9A-Fa-f]{6}$') { $t = "#$t" }
            if ($t -notmatch '^#[0-9A-Fa-f]{6}$') { return @{ Bad = 'A colour is a code like #FFD400.' } }
            $b = Set-BrandPaletteColour $b $Key $t
        }
        'seg' {
            if (-not $script:BrandSegs.Contains($Key)) { return @{ Bad = 'Not a choice on this page.' } }
            $tags = @($script:BrandSegs[$Key].Opts | ForEach-Object { ($_ -split '=', 2)[0] }); if ($tags -cnotcontains $Value) { return @{ Bad = "Not one of the $($script:BrandSegs[$Key].Label) choices." } }
            switch ($Key) { 'caps' { $b.caps = ($Value -eq 'yes') } 'firstFrame' { $b.firstFrame = ($Value -eq 'yes') } 'round' { $b.round = [int]$Value } 'tilt' { $b.tilt = [double]$Value } default { $b[$Key] = $Value } }
            if ($Key -eq 'shape') { $b.highlightText = if ($Value -eq 'outline') { [string]$b.highlight } else { Get-ReadableOn ([string]$b.highlight) ([string]$b.ink) ([string]$b.paper) } }
            if ('treat', 'caps', 'round' -contains $Key) { $b.kit = '' }
        }
        'text' {
            if (-not $script:BrandTexts.Contains($Key)) { return @{ Bad = 'Not a text field.' } }
            $t = ([string]$Value).Trim(); if ($Key -eq 'handle') { $t = $t.TrimStart('@') }
            if ($t.Length -gt $script:BrandTexts[$Key] -or $t -match '[\x00-\x1F]') { return @{ Bad = "At most $($script:BrandTexts[$Key]) letters." } }
            $b[$Key] = $t
        }
        'next' { $n = 0; if (-not [int]::TryParse(([string]$Value).Trim(), [ref]$n) -or $n -lt 1 -or $n -gt 9999) { return @{ Bad = 'The next number is a whole number from 1.' } }; $b.nextNumber = $n; $b.nextNumberSet = $true }
        'switch' { if ('seriesOn', 'markOn', 'sign' -notcontains $Key -or 'yes', 'no' -cnotcontains $Value) { return @{ Bad = 'Not a switch on this page.' } }; $b[$Key] = ($Value -eq 'yes') }
        'logo-clear' { $b.logo = '' }
        'logo-set' { if (-not $TestLogo -or -not (& $TestLogo $Value)) { return @{ Bad = 'Not a picture chosen here.' } }; $b.logo = $Value }
        default { return @{ Bad = 'Not a change this page makes.' } }
    }
    return @{ Brand = $b; Bad = '' }
}

# The value a segmented row shows: yes / no for the two switches kept as true / false; the nearest choice for the corners and the tilt.
function Get-BrandSegValue($b, [string]$g) {
    $v = $b[$g]
    if ($v -is [bool]) { return $(if ($v) { 'yes' } else { 'no' }) }
    if ($g -eq 'round' -or $g -eq 'tilt') {
        $best = $null; $bd = [double]::MaxValue
        foreach ($o in $script:BrandSegs[$g].Opts) { $t = ($o -split '=', 2)[0]; $d = [Math]::Abs([double]$t - [double]$v); if ($d -lt $bd) { $bd = $d; $best = $t } }
        return $best
    }
    return [string]$v
}
# What the line under the kits says for a kit: its name and words shown, the type and the cover in the tooltip.
function Get-BrandKitSays([string]$k) {
    $kit = $script:BrandKits[$k]
    return [ordered]@{ Short = "$($kit.label). $($kit.says)"; Full = "$($kit.label). $($kit.says) $($script:BrandTypePairs[$kit.pair].label) type on the $($script:CoverTemplates[$kit.template].label) cover." }
}
# The note under the mark: shown words and the whole sentence.
function Get-BrandMarkNote([bool]$HasLogo, [string]$Mono) {
    if ($HasLogo) { return [ordered]@{ Short = 'Your logo. Keep the file where it is.'; Full = 'Your logo. Keep the file where it is: the covers read it from there.' } }
    if ($Mono) { return [ordered]@{ Short = 'A monogram from your name, in your accent.'; Full = 'A monogram made from your name, in your accent. Or use a logo: a square picture works best.' } }
    return [ordered]@{ Short = 'Type a name to get a monogram.'; Full = 'Type a name and you get a monogram. Or use a logo: a square picture works best.' }
}

# A cover template's diagram as shapes in a 60 x 80 box (the screen's template cards). Each shape is an ordered map: e = rect,
# ellipse, frame or low (the ink rising from see-through at 0.3 of the height to 0.94 at 0.8). A fill or stroke is a colour
# code, or 'theme:switch-off' / 'theme:faint' (the app's own colours, Theme.ps1's SwitchOff and Faint: the stand-in picture).
function Get-BrandThumbShapes([string]$tpl, [string]$acc, [string]$inkc, [string]$pap) {
    $onAcc = Get-ReadableOn $acc $inkc $pap
    $R = { param($x, $y, $w, $h, $fill, $rx = 0, $op = 1) [ordered]@{ e = 'rect'; x = $x; y = $y; w = $w; h = $h; fill = $fill; rx = $rx; op = $op } }
    $bar = { param($x, $y, $wd, $col) & $R $x $y $wd 5 $col 1 }
    $pic = @((& $R 0 0 60 80 'theme:switch-off'), [ordered]@{ e = 'ellipse'; x = 21; y = 17; w = 18; h = 18; fill = 'theme:faint'; op = 1 }, [ordered]@{ e = 'ellipse'; x = 9; y = 46; w = 42; h = 52; fill = 'theme:faint'; op = 0.6 })
    $low = @([ordered]@{ e = 'low'; ink = $inkc })
    $x = switch ($tpl) {
        'marquee'  { $pic + $low + @((& $R 6 49 10 2 $acc), (& $bar 6 55 38 $pap), (& $bar 6 62 44 $pap), (& $bar 6 69 26 $acc)) }
        'masthead' { $pic + $low + @((& $R 0 0 60 8 $acc), (& $R 5 3 14 2 $onAcc), (& $R 49 2 6 4 $onAcc), (& $bar 6 55 38 $pap), (& $bar 6 62 44 $pap), (& $bar 6 69 26 $acc)) }
        'card'     { $pic + @((& $R 4 49 52 25 $pap), (& $R 4 72 52 2 $acc), (& $R 8 46 15 6 $acc), (& $bar 9 56 36 $inkc), (& $bar 9 63 26 $inkc)) }
        'keyline'  { $pic + $low + @([ordered]@{ e = 'frame'; x = 3; y = 3; w = 54; h = 74; stroke = $pap; sw = 1 }, (& $R 22 1 16 5 $acc), (& $bar 12 55 36 $pap), (& $bar 16 62 28 $pap), (& $R 27 71 6 2 $acc)) }
        'wash'     { $tx = if ((Get-ColourLum $acc) -gt 0.45) { $inkc } else { $pap }; $pic + @((& $R 0 0 60 80 $acc 0 0.72), [ordered]@{ e = 'frame'; x = 22; y = 44; w = 16; h = 6; stroke = $tx; sw = 1; rx = 3 }, (& $bar 10 54 40 $tx), (& $bar 14 61 32 $tx), (& $bar 18 68 24 $tx)) }
        'spine'    { $pic + $low + @((& $R 0 0 7 80 $acc), (& $R 2.5 30 2 20 $onAcc), (& $bar 12 55 34 $pap), (& $bar 12 62 40 $pap), (& $bar 12 69 24 $acc)) }
        default    { $pic + @((& $R 9 13 42 9 $pap 2), (& $R 14 23 32 9 $pap 2), (& $R 30 25 13 5 $acc), (& $bar 13 15 34 $inkc), (& $bar 17 25 11 $inkc)) }
    }
    return @($x)
}
