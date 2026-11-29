# The looks beside studio (11-27, his words W-0561 to W-0565): violet, violetgold (and its peach variant) and forest.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check and $root. Not meant to be run by itself.
# Everything here is made up: colours are read from Get-ClipTheme and the XAML is only parsed, never shown. ASCII-only source.
Write-Output 'Looks (violet, violetgold, forest) and the studio default that must not move:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }

function Get-SkinRgb([string]$argb, [string]$over = '') {
    $a = [Convert]::ToInt32($argb.Substring(1, 2), 16) / 255.0; $r = [Convert]::ToInt32($argb.Substring(3, 2), 16); $g = [Convert]::ToInt32($argb.Substring(5, 2), 16); $b = [Convert]::ToInt32($argb.Substring(7, 2), 16)
    if ($over -and $a -lt 1) { $o = Get-SkinRgb $over; $r = $r * $a + $o[0] * (1 - $a); $g = $g * $a + $o[1] * (1 - $a); $b = $b * $a + $o[2] * (1 - $a) }
    return @($r, $g, $b)
}
function Get-SkinLum($rgb) { $l = foreach ($v in $rgb) { $x = $v / 255.0; if ($x -le 0.04045) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; return 0.2126 * $l[0] + 0.7152 * $l[1] + 0.0722 * $l[2] }
function Get-SkinContrast([string]$fg, [string]$bg, [string]$page = '#FF000000') {
    $b = Get-SkinRgb $bg $page; $f = Get-SkinRgb $fg ('#FF{0:X2}{1:X2}{2:X2}' -f [int]$b[0], [int]$b[1], [int]$b[2])
    $l1 = Get-SkinLum $f; $l2 = Get-SkinLum $b; if ($l1 -lt $l2) { $t = $l1; $l1 = $l2; $l2 = $t }
    return ($l1 + 0.05) / ($l2 + 0.05)
}
function Get-SkinHslL([string]$argb, [string]$over = '') { $rgb = Get-SkinRgb $argb $over; $mx = ($rgb | Measure-Object -Maximum).Maximum / 255.0; $mn = ($rgb | Measure-Object -Minimum).Minimum / 255.0; return ($mx + $mn) / 2 }

$looks = 'violet', 'violetgold', 'violetpeach', 'forest'
$oldSkin = $env:CLIPSTUDIO_SKIN; $oldLight = $env:CLIPSTUDIO_LIGHT

Check 'CLIPSTUDIO_SKIN picks the look when it is set, and is ignored when it is empty or names nothing' {
    try {
        $env:CLIPSTUDIO_LIGHT = '0'
        $env:CLIPSTUDIO_SKIN = ''; $a = (Get-ClipTheme).Skin; if ($a -ne 'controlroom') { throw "empty gave $a" }
        Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue; $a = (Get-ClipTheme).Skin; if ($a -ne 'controlroom') { throw "unset gave $a" }
        $env:CLIPSTUDIO_SKIN = 'violet'; $a = (Get-ClipTheme).Skin; if ($a -ne 'violet') { throw "violet gave $a" }
        $env:CLIPSTUDIO_SKIN = 'FOREST'; $a = (Get-ClipTheme).Skin; if ($a -ne 'forest') { throw "FOREST gave $a" }
        $env:CLIPSTUDIO_SKIN = 'nonsense'; $a = (Get-ClipTheme).Skin; if ($a -ne 'controlroom') { throw "a name that is no look gave $a" }
        $env:CLIPSTUDIO_SKIN = 'violet'; $a = (Get-ClipTheme 'ocean').Skin; if ($a -ne 'ocean') { throw 'a name given to Get-ClipTheme did not win' }
    } finally { if ($null -eq $oldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $oldSkin }; if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight } }
}
Check 'studio, ocean and volt are untouched: every new role equals the accent, and nothing of a calm look is switched on' {
    foreach ($s in 'studio', 'ocean', 'volt') { foreach ($l in '0', '1') {
        $env:CLIPSTUDIO_LIGHT = $l; $c = Get-ClipTheme $s
        if ($c.Main -ne $c.Accent -or $c.MainHover -ne $c.AccentHover -or $c.MainText -ne $c.AccentText) { throw "$s ($l): Main is not the accent" }
        if ($c.On -ne $c.Accent -or $c.OnText -ne $c.AccentText) { throw "$s ($l): On is not the accent" }
        if ($c.Calm -or $c.Forest -or $c.GradMid -ne '' -or $c.Thumb -ne $c.SecBorder -or $c.LabelSetter -ne '') { throw "$s ($l): a calm switch is on" }
        if ($c.RPill -ne 20 -or $c.RGroup -ne 12 -or $c.RFocus -ne 23 -or $c.FsSmall -ne 12 -or $c.FsTitle -ne 24) { throw "$s ($l): a size moved" }
    } }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'the studio XAML draws what it drew: the accent button keeps its glow, and no look-only part (the arrow, the nav bar, the mono face) is in it' {
    $env:CLIPSTUDIO_LIGHT = '0'
    foreach ($s in 'studio', 'ocean', 'volt') {
        $x = Get-ClipThemeXaml (Get-ClipTheme $s)
        if ($x -notmatch 'DropShadowEffect Color="[^"]+" BlurRadius="18" ShadowDepth="0" Opacity="0.45"') { throw "$s lost the glow on the main button" }
        if ($x -match 'x:Name="arr"|Uid=|SegNav|Cascadia|Consolas|\{x:Null\}"/><Setter Property="Uid"') { throw "$s has a part that belongs to a look" }
        if ($x -notmatch 'x:Key="Pill"[^>]*>\s*<Setter Property="Height" Value="40"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/>') { throw "$s Pill changed" }
        if ($x -notmatch 'CornerRadius="20" Background="\{TemplateBinding Background\}"') { throw "$s Pill corners changed" }
    }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'every look has every colour a page reads, and is dark whatever Windows says' {
    $env:CLIPSTUDIO_LIGHT = '1'
    $studioKeys = @((Get-ClipTheme 'studio').Keys)
    foreach ($s in $looks) {
        $c = Get-ClipTheme $s
        foreach ($k in $studioKeys) { if (-not $c.ContainsKey($k)) { throw "$s has no $k" }; if (($c[$k] -is [string]) -and ($c[$k] -eq '') -and ($k -notin 'GradMid', 'LabelSetter', 'FontLabel')) { throw "$s has an empty $k" } }
        if ($c.Light) { throw "$s was drawn light" }
        if (-not $c.Calm) { throw "$s is not marked calm" }
    }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'text reads on every surface of every look: secondary text 4.5 or more on the page, cards, tab bars and menus; the red too; the main button and the accent carry their own lettering' {
    $env:CLIPSTUDIO_LIGHT = '0'
    foreach ($s in $looks) {
        $c = Get-ClipTheme $s; $page = $c.Bottom
        foreach ($surf in 'Bottom', 'Group', 'Track', 'Sec') {
            $r = Get-SkinContrast $c.Sub $c[$surf] $page; if ($r -lt 4.5) { throw ("{0}: secondary text on {1} is {2:N2}" -f $s, $surf, $r) }
            $r = Get-SkinContrast $c.Faint $c[$surf] $page; if ($r -lt 4.5) { throw ("{0}: faint text on {1} is {2:N2}" -f $s, $surf, $r) }
            $r = Get-SkinContrast $c.Text $c[$surf] $page; if ($r -lt 7) { throw ("{0}: text on {1} is {2:N2}" -f $s, $surf, $r) }
        }
        $r = Get-SkinContrast $c.Bad $c.Group $page; if ($r -lt 4.5) { throw ("{0}: the red on cards is {1:N2}" -f $s, $r) }
        $r = Get-SkinContrast $c.Bad $c.Sec $page; if ($r -lt 4.5) { throw ("{0}: the red on menus is {1:N2}" -f $s, $r) }
        $r = Get-SkinContrast $c.MainText $c.Main $page; if ($r -lt 4.5) { throw ("{0}: lettering on the main button is {1:N2}" -f $s, $r) }
        $r = Get-SkinContrast $c.AccentText $c.Accent $page; if ($r -lt 4.5) { throw ("{0}: lettering on the accent is {1:N2}" -f $s, $r) }
        $r = Get-SkinContrast $c.OnText $c.On $page; if ($r -lt 4.5) { throw ("{0}: lettering on the on-tone is {1:N2}" -f $s, $r) }
    }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'violet and violetgold raise their surfaces the way a dark page does: page about 13, cards 15, tab bars 17, menus 19 (HSL lightness), and the red stays far from the accent colours' {
    $env:CLIPSTUDIO_LIGHT = '0'
    foreach ($s in 'violet', 'violetgold', 'violetpeach') {
        $c = Get-ClipTheme $s
        $want = @{ Bottom = 0.13; Group = 0.15; Track = 0.17; Sec = 0.19 }
        foreach ($k in $want.Keys) { $l = Get-SkinHslL $c[$k]; if ([Math]::Abs($l - $want[$k]) -gt 0.012) { throw ("{0}: {1} is lightness {2:N3}, wanted {3}" -f $s, $k, $l, $want[$k]) } }
        if ($c.Top -ne $c.Bottom) { throw "$s has a gradient page" }
        if ($c.Hair -ne '#1FFFFFFF' -or $c.SecBorder -ne '#1FFFFFFF' -or $c.Rim1 -ne $c.Rim2) { throw "$s borders are not 12 percent white" }
    }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'violetgold: the one main action is gold, the selection and tabs are his violet; violetpeach is the same with #FEB19D; violet keeps his violet as the accent' {
    $env:CLIPSTUDIO_LIGHT = '0'
    $g = Get-ClipTheme 'violetgold'; $p = Get-ClipTheme 'violetpeach'; $v = Get-ClipTheme 'violet'
    if ($g.Main -eq $g.Accent) { throw 'gold look: the main button is the violet' }
    if ($p.Main -ne '#FFFEB19D') { throw 'peach is not #FEB19D' }
    if ($p.Accent -ne $g.Accent -or $p.Sel -ne $g.Sel) { throw 'the peach look differs from the gold one in more than the main button' }
    if ($v.Accent -ne '#FF6D4AFF' -or $v.Main -ne '#FF6D4AFF') { throw 'violet is not his violet' }
    foreach ($c in $g, $p, $v) { $x = Get-ClipThemeXaml $c; if ($x -notmatch 'Property="Effect" Value="\{x:Null\}"') { throw "$($c.Skin): the main button still glows" } }
    if ((Get-ClipThemeXaml $g) -notmatch ('x:Key="Blue"[^\r\n]*\r?\n\s*<Setter Property="Foreground" Value="' + [regex]::Escape($g.MainText) + '"/><Setter Property="BorderBrush" Value="' + [regex]::Escape($g.Main))) { throw 'the Blue style does not read Main' }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'the done state and the rail node take the quiet on-tone, with no glow, in a calm look; in studio they are the accent with the glow' {
    $env:CLIPSTUDIO_LIGHT = '0'
    $c = Get-ClipTheme 'violetgold'; $k = Get-ClipStateLook $c 'done'; if ($k.Colour -ne $c.On) { throw 'done is not the on-tone' }
    if ((Get-ClipRailNodeXaml $c 'done') -match 'DropShadowEffect') { throw 'a calm rail node glows' }
    $s = Get-ClipTheme 'studio'; if ((Get-ClipStateLook $s 'done').Colour -ne $s.Accent) { throw 'studio done is not the accent' }
    if ((Get-ClipRailNodeXaml $s 'done') -notmatch 'DropShadowEffect') { throw 'the studio rail node lost its glow' }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'a gradient of a calm look carries its OKLCH midpoint so the middle does not go grey; studio has none' {
    foreach ($s in 'violet', 'violetgold', 'forest') { $c = Get-ClipTheme $s; if ($c.GradMid -notmatch '^<GradientStop Color="#FF[0-9A-F]{6}" Offset="0.5"/>$') { throw "$s has no midpoint" } }
    if ((Get-ClipTheme 'studio').GradMid -ne '') { throw 'studio has a midpoint' }
}
Check 'forest: deep green surfaces (#01281D), his bright green only for what is selected, a plain white main button with an arrow, monospace capitals for small text' {
    $env:CLIPSTUDIO_LIGHT = '0'
    $c = Get-ClipTheme 'forest'; $x = Get-ClipThemeXaml $c
    if ($c.Bottom -ne '#FF01281D') { throw "the page is $($c.Bottom)" }
    if ($c.Accent -ne '#FF00C987') { throw 'the selected colour is not #00C987' }
    if ($c.Main -ne '#FFFFFFFF') { throw 'the main button is not white' }
    if ($c.On -eq $c.Accent) { throw 'the on-tone is the selected green' }
    if ($x -notmatch 'x:Name="arr" Text="&#xE72A;"') { throw 'no arrow in the button' }
    if ($x -notmatch 'Trigger Property="Uid" Value="main"') { throw 'the arrow is not tied to the main button' }
    if ($x -notmatch 'Property="Uid" Value="main"/>') { throw 'the Blue style is not marked main' }
    if ($x -notmatch 'FontFamily" Value="Cascadia Mono, Consolas"') { throw 'no mono face' }
    if (-not $c.Forest -or (Get-ClipTheme 'violet').Forest) { throw 'the forest flag is wrong' }
    if ((Get-ClipThemeXaml (Get-ClipTheme 'violet')) -match 'x:Name="arr"|Cascadia') { throw 'violet got a forest-only part' }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'the shared controls of every look are valid XAML and load' {
    $env:CLIPSTUDIO_LIGHT = '0'
    foreach ($s in (@('studio', 'ocean', 'volt') + $looks)) {
        $c = Get-ClipTheme $s
        $doc = "<Window xmlns=`"http://schemas.microsoft.com/winfx/2006/xaml/presentation`" xmlns:x=`"http://schemas.microsoft.com/winfx/2006/xaml`"><Window.Resources>$(Get-ClipThemeXaml $c)</Window.Resources><Grid/></Window>"
        try { $w = [Windows.Markup.XamlReader]::Parse($doc); if (-not $w.TryFindResource('Blue')) { throw 'no Blue' } } catch { throw "$s : $($_.Exception.Message)" }
        if ($c.Calm -and -not $w.TryFindResource('SegNav')) { throw "$s has no SegNav" }
    }
    if ($null -eq $oldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $oldLight }
}
Check 'the forest-only touches are drawn only for forest: the shell holds them behind the forest flag, and the pages hold no colour of a look' {
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    foreach ($m in "`$forestBack = ''; `$forestFront = ''", 'if ($c.Forest) {', 'function Set-ForestCase', 'function Update-ForestChrome', 'function Set-ForestTabs', 'function Set-BigCount') { if ($h.IndexOf($m) -lt 0) { throw "Clip-Home.ps1 lacks: $m" } }
    foreach ($f in 'Clip-Home.ps1', 'Clip-Review.ps1', 'Clip-Library.ps1', 'Library-Page.ps1', 'Clip-Stages.ps1', 'Seat-Desk.ps1', 'Clip-Settings.glass.ps1') {
        $t = [IO.File]::ReadAllText((Join-Path $root $f))
        if ($t -match '#00C987|#FEB19D|#01281D|#FFF4B93C|#FF7856FD') { throw "$f types a colour of a look" }
    }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    if ($t -notmatch "Background='\`$\(\`$c\.On\)' Padding='7,1'") { throw 'the clips chip does not read On' }
}
Check 'the ten pages are buttons of the one side menu (MenuNav, the same in every look); the Play icon blur is asked for by calm looks only' {
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    if ($h -notmatch "\`$navStyle = 'MenuNav'") { throw 'the menu style is not the nav style' }
    if ([regex]::Matches($h, 'GroupName="nav"[^\r\n]*StaticResource \$navStyle').Count -ne 10) { throw 'not all ten pages use the menu style' }
    foreach ($f in 'Clip-Review.ps1', 'Clip-Library.ps1', 'Library-Page.ps1') { $t = [IO.File]::ReadAllText((Join-Path $root $f)); if ($t -notmatch 'if \(\$c\.Calm\) \{ Start-ClipIconBlur \$b \}') { throw "$f swaps Play without the calm guard" } }
}
