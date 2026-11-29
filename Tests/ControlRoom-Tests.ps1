# Control room, the look (round G2 of the rebuild, 11-28): near-black, gold for the song and the one main action, red for a PREVIEW tally only, square edges, hairlines,
# no gradient and no glow, Barlow Condensed and JetBrains Mono from the Fonts folder, on every page.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up: pictures are drawn by Clip-Home.ps1 -Preview (no window of the app opens). ASCII-only source.
Write-Output 'Control room look:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }
. (Join-Path $root 'Skin-Picker.ps1')

$crDir = Join-Path (Get-ClipTempDir) ('clipstudio-room-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $crDir | Out-Null
$crOldSkin = $env:CLIPSTUDIO_SKIN; $crOldLight = $env:CLIPSTUDIO_LIGHT; $crOldFile = $script:SettingsFile
$crPages = 'preview', 'home', 'review', 'stages', 'records', 'library', 'post', 'brand', 'socials', 'resolve', 'settings'
$crGold = '#FFFFB000'; $crRed = '#FFFF3B30'
function Reset-CrEnv {
    if ($null -eq $crOldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $crOldSkin }
    if ($null -eq $crOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $crOldLight }
    $script:SettingsFile = $crOldFile
}
function Get-CrPicture([string]$page, [string]$count = '') {
    $png = Join-Path $crDir "room-$page.png"; if (Test-Path $png) { Remove-Item $png -Force }
    $env:CLIPSTUDIO_SKIN = 'controlroom'; $env:CLIPSTUDIO_LIGHT = '0'
    $cf = ''; if ($count) { $cf = Join-Path $crDir "count-$page.txt"; $env:CLIPSTUDIO_COUNT_ACCENT = $cf }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Home.ps1') -Preview $png -Page $page -PreviewMenu folded -SkipSkinPick 2>&1 | Out-String }
    finally { $ErrorActionPreference = $eap; Remove-Item Env:\CLIPSTUDIO_COUNT_ACCENT -ErrorAction SilentlyContinue; Reset-CrEnv }
    return [pscustomobject]@{ Png = $png; Out = $out; Count = $cf }
}
function Get-CrRgb([string]$argb) { return @([Convert]::ToInt32($argb.Substring(3, 2), 16), [Convert]::ToInt32($argb.Substring(5, 2), 16), [Convert]::ToInt32($argb.Substring(7, 2), 16)) }
function Get-CrLum([string]$argb) { $l = foreach ($v in (Get-CrRgb $argb)) { $x = $v / 255.0; if ($x -le 0.04045) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; return 0.2126 * $l[0] + 0.7152 * $l[1] + 0.0722 * $l[2] }
function Get-CrContrast([string]$fg, [string]$bg) { $a = Get-CrLum $fg; $b = Get-CrLum $bg; if ($a -lt $b) { $t = $a; $a = $b; $b = $t }; return ($a + 0.05) / ($b + 0.05) }
function Get-CrFace([string]$family, [string]$weight = 'Normal') {
    $ff = New-Object Windows.Media.FontFamily (($family -split ',')[0].Trim())
    $tf = New-Object Windows.Media.Typeface $ff, ([Windows.FontStyles]::Normal), ([Windows.FontWeight]([Windows.FontWeights]::$weight)), ([Windows.FontStretches]::Normal)
    $gt = $null; if (-not $tf.TryGetGlyphTypeface([ref]$gt)) { throw "no glyph typeface for $family" }
    return $gt
}

Check 'Control room is a look, is offered first in the picker, and is what a fresh install wears; the older looks are still offered' {
    if (-not $script:ClipSkins.ContainsKey('controlroom')) { throw 'no such look' }
    $names = Get-SkinNames; Equal $names[0] 'controlroom'; Equal ($script:SkinList | Where-Object { $_.Name -eq 'controlroom' } | ForEach-Object { $_.Label }) 'Control room'
    foreach ($n in 'studio', 'violet', 'violetgold', 'violetpeach', 'forest') { if ($names -notcontains $n) { throw "$n is no longer offered" } }
    $f = Join-Path $crDir 'none.json'; Equal (Get-SkinPick $f) 'controlroom'
    [IO.File]::WriteAllText($f, '{"skin":""}'); Equal (Get-SkinPick $f) 'controlroom'
    [IO.File]::WriteAllText($f, '{"skin":"nonsense"}'); Equal (Get-SkinPick $f) 'controlroom'
    [IO.File]::WriteAllText($f, '{"skin":"studio"}'); Equal (Get-SkinPick $f) 'studio'
    [IO.File]::WriteAllText($f, '{"skin":"forest"}'); Equal (Get-SkinPick $f) 'forest'
    Equal (Get-ClipTheme 'nonsense').Skin 'controlroom'; Equal (Get-ClipTheme 'controlroom').Skin 'controlroom'; Equal (Get-ClipTheme 'studio').Skin 'studio'
}
Check 'every corner of the look is 2 px or less: its sizes, its theme XAML, and what a page hard-codes (converted before it is parsed)' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        foreach ($k in 'RPill', 'RRound', 'RSeg', 'RGroup', 'RItem', 'RCard', 'RField', 'RThumb') { if ($c[$k] -gt 2) { throw "$k is $($c[$k])" } }
        $x = Get-ClipThemeXaml $c
        foreach ($m in [regex]::Matches($x, 'CornerRadius="([^"]+)"')) { foreach ($n in ($m.Groups[1].Value -split ',')) { if ([double]$n -gt 2) { throw "theme XAML has CornerRadius $($m.Groups[1].Value)" } } }
        if ($x -match '<Ellipse') { throw 'theme XAML has a round dot' }
        $s = '<Border CornerRadius="16"/><Border CornerRadius=''12,12,0,0''/><Setter Property="CornerRadius" Value="9"/><Rectangle RadiusX="3" RadiusY="3"/><Ellipse Width="8"/><Ellipse.Fill><SolidColorBrush Color="#FF000000"/></Ellipse.Fill></Ellipse>'
        $o = ConvertTo-ClipRoomXaml $s
        if ($o -match 'CornerRadius="(1[0-9]|[3-9])|CornerRadius=''12|Value="9"|RadiusX="3"|Ellipse') { throw "a page's own corner survived: $o" }
        Equal ([regex]::Matches($o, '<Rectangle').Count) 3
    } finally { Reset-CrEnv }
}
Check 'no gradient fill, no gradient text, no glow and no drop shadow: in the theme XAML, in the theme values, and in what the page converter lets through' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        $x = Get-ClipThemeXaml $c
        if ($x -match 'GradientBrush|GradientStop|DropShadowEffect|Effect="') { throw 'theme XAML has a gradient or a shadow' }
        if ($c.GradMid -ne '' -or -not $c.Calm) { throw 'a gradient middle is set or the calm switches are off' }
        $s = '<Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#FF0C0C0C" Offset="0"/><GradientStop Color="#FF0C0C0C" Offset="1"/></LinearGradientBrush></Border.Background>' +
             '<Border.Effect><DropShadowEffect BlurRadius="44" ShadowDepth="14" Opacity="0.5" Color="#000000"/></Border.Effect>' +
             '<Setter Property="Effect"><Setter.Value><DropShadowEffect Color="#FFB000" BlurRadius="18"/></Setter.Value></Setter>' +
             '<Border.Background><LinearGradientBrush><GradientStop Color="#4DFFFFFF" Offset="0"/><GradientStop Color="#00FFFFFF" Offset="0.5"/></LinearGradientBrush></Border.Background>' +
             '<Rectangle.Effect><BlurEffect Radius="10"/></Rectangle.Effect>'
        $o = ConvertTo-ClipRoomXaml $s
        if ($o -match 'GradientBrush|GradientStop|DropShadowEffect') { throw "a gradient or a shadow survived: $o" }
        if ($o -notmatch 'BlurEffect') { throw 'the frost blur was removed too' }
    } finally { Reset-CrEnv }
}
Check 'the fonts are the bundled files: Barlow Condensed (regular, semibold, bold) for names and buttons, JetBrains Mono for the small labels, loaded from the Fonts folder' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'; $fd = (Join-Path $root 'Fonts')
        foreach ($f in 'BarlowCondensed-Regular.ttf', 'BarlowCondensed-SemiBold.ttf', 'BarlowCondensed-Bold.ttf', 'JetBrainsMono[wght].ttf', 'OFL-BarlowCondensed.txt', 'OFL-JetBrainsMono.txt') { if (-not (Test-Path -LiteralPath (Join-Path $fd $f))) { throw "Fonts\$f is missing" } }
        foreach ($k in 'Font', 'FontDisplay', 'FontBrand', 'FontButton') { if ($c[$k] -notmatch '^file:///.*/Fonts/#Barlow Condensed') { throw "$k does not name the bundled Barlow Condensed: $($c[$k])" } }
        foreach ($k in 'FontMono', 'FontLabel') { if ($c[$k] -notmatch '^file:///.*/Fonts/#JetBrains Mono,') { throw "$k does not name the bundled JetBrains Mono: $($c[$k])" } }
        $want = [ordered]@{ Font = 'BarlowCondensed-Regular.ttf'; FontDisplay = 'BarlowCondensed-Bold.ttf'; FontBrand = 'BarlowCondensed-Bold.ttf'; FontButton = 'BarlowCondensed-SemiBold.ttf' }
        foreach ($k in $want.Keys) { $gt = Get-CrFace $c[$k]; Equal (Split-Path $gt.FontUri.LocalPath -Leaf).ToLower() $want[$k].ToLower(); Equal (Split-Path $gt.FontUri.LocalPath -Parent).ToLower() ((Resolve-Path $fd).Path).ToLower() }
        $b = Get-CrFace $c.Font; $m = Get-CrFace $c.FontLabel
        Equal (Split-Path $m.FontUri.LocalPath -Leaf).ToLower() 'jetbrainsmono[wght].ttf'
        $gi = $m.CharacterToGlyphMap[[int][char]'i']; $gm = $m.CharacterToGlyphMap[[int][char]'M']
        if ($m.AdvanceWidths[$gi] -ne $m.AdvanceWidths[$gm]) { throw 'the label face is not monospaced' }
        $bi = $b.CharacterToGlyphMap[[int][char]'i']; $bm = $b.CharacterToGlyphMap[[int][char]'M']
        if (-not ($b.AdvanceWidths[$bi] -lt $b.AdvanceWidths[$bm])) { throw 'the name face is not proportional' }
        $x = Get-ClipThemeXaml $c
        if ($x -notmatch 'x:Key="Title"[^>]*><Setter Property="FontSize" Value="32"/><Setter Property="FontFamily" Value="file:///[^"]*#Barlow Condensed') { throw 'the page title is not in Barlow Condensed' }
        if ($x -notmatch 'x:Key="Head"[^>]*>[^\r\n]*#JetBrains Mono') { throw 'the small heading is not in JetBrains Mono' }
        # a drawn string really lands on those glyphs: the same word is measurably narrower in the name face than in a proportional UI face
        $tfB = [Windows.Media.Typeface]::new([Windows.Media.FontFamily]::new(($c.Font -split ',')[0]), [Windows.FontStyles]::Normal, [Windows.FontWeights]::Normal, [Windows.FontStretches]::Normal); $ft1 = [Windows.Media.FormattedText]::new('Found clips', [Globalization.CultureInfo]::InvariantCulture, [Windows.FlowDirection]::LeftToRight, $tfB, 14.0, [Windows.Media.Brushes]::White, 1.0)
        $ft2 = [Windows.Media.FormattedText]::new('Found clips', [Globalization.CultureInfo]::InvariantCulture, [Windows.FlowDirection]::LeftToRight, [Windows.Media.Typeface]::new('Segoe UI'), 14.0, [Windows.Media.Brushes]::White, 1.0)
        if (-not ($ft1.Width -lt $ft2.Width)) { throw "Barlow Condensed is not narrower than Segoe UI ($($ft1.Width) against $($ft2.Width))" }
    } finally { Reset-CrEnv }
}
Check 'colours: gold is the main button and the page edge, red is only the tally and the needs-you badge, and nothing else is red or gold-like' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        Equal $c.Main $crGold; Equal $c.Accent $crGold; Equal $c.Tally $crRed; Equal $c.Bad $crRed
        $x = Get-ClipThemeXaml $c; $blue = $x.Substring($x.IndexOf('x:Key="Blue"')); $blue = $blue.Substring(0, $blue.IndexOf('</Style>'))
        if ($blue -notmatch 'Property="Background" Value="#FFFFB000"') { throw 'the main button is not gold' }
        $menu = $x.Substring($x.IndexOf('x:Key="MenuNav"')); $menu = $menu.Substring(0, $menu.IndexOf('</Style>'))
        $crMark = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')), '\$menuMarkXaml = ''<Grid x:Name="MenuMark"[^
]*').Value      # the page in the menu is marked by ONE sliding element (round G4b), no longer by an edge in the row's own style
        if ($menu -match 'x:Name="edge"' -or $crMark -notmatch 'Width="2" HorizontalAlignment="Left"[^>]*Background="'' \+ \$c\.Accent' -or $c.Accent -ne $crGold) { throw 'the page in the menu is not marked by a gold edge' }
        foreach ($k in $c.Keys) {
            $v = [string]$c[$k]; if ($v -notmatch '^#[0-9A-Fa-f]{8}$') { continue }
            if ($v -ieq $crRed -and $k -notin 'Bad', 'Tally') { throw "red is used by $k" }
            $r = Get-CrRgb $v; if ($r[0] -gt 200 -and $r[1] -lt 110 -and $r[2] -lt 110 -and $k -notin 'Bad', 'Tally') { throw "$k looks red: $v" }
            if ($r[0] -gt 220 -and $r[1] -gt 130 -and $r[1] -lt 200 -and $r[2] -lt 90 -and $k -notin 'Main', 'MainHover', 'Accent', 'AccentHover') { throw "$k looks gold: $v" }
        }
    } finally { Reset-CrEnv }
}
Check 'text reads: body 4.5 or more on the page and its surfaces, the small mono labels too, the gold button''s lettering, the red and the gold on the page' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        foreach ($surf in 'Bottom', 'Group', 'Track', 'Sec', 'Glass', 'Field') {
            $r = Get-CrContrast $c.Text $c[$surf]; if ($r -lt 7) { throw ("body text on {0} is {1:N2}" -f $surf, $r) }
            $r = Get-CrContrast $c.Sub $c[$surf]; if ($r -lt 4.5) { throw ("label text on {0} is {1:N2}" -f $surf, $r) }
            $r = Get-CrContrast $c.Faint $c[$surf]; if ($r -lt 4.5) { throw ("faint text on {0} is {1:N2}" -f $surf, $r) }
        }
        $r = Get-CrContrast $c.MainText $c.Main; if ($r -lt 4.5) { throw ("lettering on the gold button is {0:N2}" -f $r) }
        $r = Get-CrContrast $c.MainText $c.MainHover; if ($r -lt 4.5) { throw ("lettering on the hovered gold button is {0:N2}" -f $r) }
        $r = Get-CrContrast $c.Bad $c.Bottom; if ($r -lt 4.5) { throw ("red on the page is {0:N2}" -f $r) }
        $r = Get-CrContrast $c.Accent $c.Bottom; if ($r -lt 4.5) { throw ("gold on the page is {0:N2}" -f $r) }
        $r = Get-CrContrast $c.Text $c.Sel; if ($r -lt 7) { throw ("text on the chosen row is {0:N2}" -f $r) }
        $r = Get-CrContrast $c.OnText $c.On; if ($r -lt 4.5) { throw ("lettering on the on-tone is {0:N2}" -f $r) }
    } finally { Reset-CrEnv }
}
Check 'the glass menu in this look: a thin line, a light frost, the page he is on marked by a gold edge on a warm dark row, names in the label face' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'; $x = Get-ClipThemeXaml $c
        $menu = $x.Substring($x.IndexOf('x:Key="MenuNav"')); $menu = $menu.Substring(0, $menu.IndexOf('</Style>'))
        $crMark = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')), '\$menuMarkXaml = ''<Grid x:Name="MenuMark"[^
]*').Value      # the warm dark row is the sliding mark's fill (round G4b)
        if ($c.Sel -ne '#FF251E0D' -or $crMark -notmatch '<Border Background="'' \+ \$c\.Sel') { throw 'the chosen row is not the warm dark tone' }
        if ($menu -notmatch 'JetBrains Mono') { throw 'the menu names are not in the label face' }
        if ($menu -match 'Effect|Gradient') { throw 'the menu has a glow or a gradient' }
        $crHome = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
        if ($crHome -notmatch 'if \(\$c\.Room\) \{ \$menuFill = \[string\]\$c\.Glass \}') { throw 'the menu fill is not the look''s glass tone' }
        if ($crHome -notmatch 'BlurEffect Radius="10"') { throw 'the frost changed' }
    } finally { Reset-CrEnv }
}
Check 'every page draws in this look with -Preview and no error: Preview, Home (Recordings), Found clips, Stages, Library (both views), Post, Brand, My socials, Resolve, Settings' {
    foreach ($p in $crPages) {
        $r = Get-CrPicture $p
        if (-not (Test-Path $r.Png) -or (Get-Item $r.Png).Length -lt 20000) { throw "no picture of the $p page: $($r.Out)" }
        if ($p -ne 'home' -and $r.Out -notmatch "page shown: $(if ($p -eq 'library') { 'library' } else { $p });") { throw "the $p page was not shown: $($r.Out)" }
        if ($r.Out -match 'Exception|Cannot |cannot be|is not recognized') { throw "the $p page said: $($r.Out)" }
    }
}
Check 'Home has exactly one gold main button (the next thing to do); no page has two' {
    $r = Get-CrPicture 'home' 'count'
    $lines = @(Get-Content $r.Count); $buttons = 0; $in = $false
    foreach ($l in $lines) { if ($l -match '^Main #') { $in = $true; continue }; if ($l -match '^\S') { $in = $false }; if ($in -and $l -match '^\s+Button ') { $buttons++ } }
    Equal $buttons 1
    foreach ($p in 'preview', 'review', 'stages', 'records', 'library', 'post', 'brand', 'socials', 'resolve', 'settings') {
        $r = Get-CrPicture $p 'count'; $buttons = 0; $in = $false
        foreach ($l in @(Get-Content $r.Count)) { if ($l -match '^Main #') { $in = $true; continue }; if ($l -match '^\S') { $in = $false }; if ($in -and $l -match '^\s+Button ') { $buttons++ } }
        if ($buttons -gt 1) { throw "the $p page has $buttons gold buttons" }
    }
}
Check 'the picker shows Control room with its own small tile: square, hairlined, one gold button, no round dot' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $t = Get-ClipTheme 'controlroom'; $mini = Get-SkinMiniXaml $t
        if ($mini -match 'Ellipse|CornerRadius|Gradient') { throw 'the tile has a round shape or a gradient' }
        if ($mini -notmatch [regex]::Escape($t.Main)) { throw 'the tile has no gold button' }
        $set = New-SkinCards (Get-ClipTheme 'studio') 'controlroom' 'controlroom' 200 3 'In use now'
        Equal $set.Cards.Count (Get-SkinNames).Count
        $card = $set.Cards | Where-Object { [string]$_.Tag -eq 'controlroom' }; if (-not $card -or -not $card.IsChecked) { throw 'the Control room card is missing or not ringed' }
        $old = Get-SkinMiniXaml (Get-ClipTheme 'studio'); if ($old -notmatch 'Ellipse') { throw 'the studio tile changed' }
        $w = New-SkinPickerWindow (Get-ClipTheme 'controlroom') 'controlroom' $false; $png = Join-Path $crDir 'picker.png'; Save-SkinPicture $w.Content $png (Get-ClipTheme 'controlroom').Field
        if ((Get-Item $png).Length -lt 20000) { throw 'the picker drew nothing' }
    } finally { Reset-CrEnv }
}
# The hash of a theme's XAML does not depend on how Theme.ps1's lines end on disk (W1, 11-28): the XAML is a here-string in Theme.ps1, so a checkout with
# LF endings gave other bytes than one with CRLF, and the check failed on the same text. Every line end is made CRLF before hashing, which is what the
# recorded values were taken from (a CRLF checkout), so the recorded values did not change.
function Get-CrXamlHash([string]$x) {
    $x = $x.Replace("`r`n", "`n").Replace("`n", "`r`n")
    return [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($x))).Replace('-', '').ToLower()
}
Check 'every other look is untouched: its whole theme table and its whole theme XAML equal the values recorded from the commit before this round' {
    $want = @([IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'skin-tables-head.txt')) | Where-Object { $_ })
    $fu = ([Uri]((Join-Path $root 'Fonts') + '\')).AbsoluteUri
    $got = New-Object Collections.Generic.List[string]
    try {
        foreach ($s in 'studio', 'ocean', 'volt', 'violet', 'violetgold', 'violetpeach', 'forest') { foreach ($l in '0', '1') {
            $env:CLIPSTUDIO_LIGHT = $l; $c = Get-ClipTheme $s
            foreach ($k in ($c.Keys | Sort-Object)) { $got.Add("$s|$l|$k=" + ([string]$c[$k]).Replace($fu, '<FONTS>/')) }
            $h = Get-CrXamlHash ((Get-ClipThemeXaml $c).Replace($fu, '<FONTS>/'))
            $got.Add("$s|$l|XAML=$h")
        } }
    } finally { Reset-CrEnv }
    Equal $got.Count $want.Count
    for ($i = 0; $i -lt $want.Count; $i++) { if ($got[$i] -cne $want[$i]) { throw "line $($i + 1): got '$($got[$i])', recorded '$($want[$i])'" } }
}
Check 'a page parsed in another look is parsed exactly as it was: the converter changes nothing there' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        foreach ($s in 'studio', 'forest', 'violet') {
            $env:CLIPSTUDIO_SKIN = $s
            $e = $global:ClipXaml.Parse('<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" CornerRadius="16"><Border.Effect><DropShadowEffect BlurRadius="9"/></Border.Effect></Border>')
            Equal $e.CornerRadius.TopLeft 16; if ($null -eq $e.Effect) { throw "$s lost its shadow" }
        }
        $env:CLIPSTUDIO_SKIN = 'controlroom'
        $e = $global:ClipXaml.Parse('<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" CornerRadius="16"><Border.Effect><DropShadowEffect BlurRadius="9"/></Border.Effect></Border>')
        Equal $e.CornerRadius.TopLeft 2; if ($null -ne $e.Effect) { throw 'the shadow stayed in Control room' }
    } finally { Reset-CrEnv }
}
Remove-Item $crDir -Recurse -Force -ErrorAction SilentlyContinue
