# Control room, polish (round G5a, 11-28): depth by lightness, borders that are white at 12 percent, a click area of at least 44 x 44 px on everything pressed, the editor with no box in a box and
# its empty-state sentence said once, and the wide pages using the width the window gives them. The older looks are drawn as they were (the recorded-table test in ControlRoom-Tests.ps1 still holds them).
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up or read from the page's own drawing: pictures are drawn by Clip-Home.ps1 -Preview and Clip-Editor.ps1 -Preview (no window of the app opens, nothing is started). ASCII-only source.
Write-Output 'Control room, polish:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }

$phDir = Join-Path (Get-ClipTempDir) ('clipstudio-room-polish-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $phDir | Out-Null
$phOldSkin = $env:CLIPSTUDIO_SKIN; $phOldLight = $env:CLIPSTUDIO_LIGHT
$phPages = 'preview', 'home', 'review', 'stages', 'records', 'library', 'post', 'brand', 'socials', 'resolve', 'settings'
function Reset-PhEnv {
    if ($null -eq $phOldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $phOldSkin }
    if ($null -eq $phOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $phOldLight }
}
# Draws one page (or the editor, page 'editor') in Control room with the drawing's own facts written beside the picture.
function Get-PhFacts([string]$page, [string]$brandTab = '', [string]$brandFile = '') {      # page 'brand' can be drawn on one of its tabs, and from a made-up brand file (the Classic cover's options)
    $tagP = $page + $(if ($brandTab) { '-' + $brandTab } else { '' }) + $(if ($brandFile) { '-file' } else { '' })
    $png = Join-Path $phDir "pg-$tagP.png"; $facts = Join-Path $phDir "facts-$tagP.txt"
    foreach ($f in $png, $facts) { if (Test-Path $f) { Remove-Item $f -Force } }
    $env:CLIPSTUDIO_SKIN = 'controlroom'; $env:CLIPSTUDIO_LIGHT = '0'; $env:CLIPSTUDIO_ROOM_FACTS = $facts
    $oldTab = $env:CLIPSTUDIO_BRAND_TAB; $oldFile = $env:CLIP_BRAND_FILE
    if ($brandTab) { $env:CLIPSTUDIO_BRAND_TAB = $brandTab }; if ($brandFile) { $env:CLIP_BRAND_FILE = $brandFile }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        if ($page -eq 'editor') { $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Editor.ps1') -Preview $png 2>&1 | Out-String }
        else { $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Home.ps1') -Preview $png -Page $page -PreviewMenu folded -SkipSkinPick 2>&1 | Out-String }
    }
    finally { $ErrorActionPreference = $eap; Remove-Item Env:\CLIPSTUDIO_ROOM_FACTS -ErrorAction SilentlyContinue; Reset-PhEnv; $env:CLIPSTUDIO_BRAND_TAB = $oldTab; $env:CLIP_BRAND_FILE = $oldFile }
    if (-not (Test-Path $png) -or (Get-Item $png).Length -lt 20000) { throw "no picture of the $page page: $out" }
    if (-not (Test-Path $facts)) { throw "the $page page wrote no facts: $out" }
    $h = @{ Small = @(); Dups = @(); Nested = -1; Hits = -1; SmallCount = -1; Width = 0; Cut = @(); CutCount = -1; Steal = @(); StealCount = -1; Fields = -1; Low = @(); PropBox = '' }
    foreach ($l in @(Get-Content $facts)) {
        if ($l -match '^hits (\d+) small (\d+)') { $h.Hits = [int]$Matches[1]; $h.SmallCount = [int]$Matches[2] }
        elseif ($l -match '^small (.*)$') { $h.Small += $Matches[1] }
        elseif ($l -match '^dup (.*)$') { $h.Dups += $Matches[1] }
        elseif ($l -match '^nested (\d+)') { $h.Nested = [int]$Matches[1] }
        elseif ($l -match '^page width (\d+)') { $h.Width = [int]$Matches[1] }
        elseif ($l -match '^cut (\d+)$') { $h.CutCount = [int]$Matches[1] }
        elseif ($l -match '^cut (.+)$') { $h.Cut += $Matches[1] }
        elseif ($l -match '^steal (\d+)$') { $h.StealCount = [int]$Matches[1] }
        elseif ($l -match '^steal (.+)$') { $h.Steal += $Matches[1] }
        elseif ($l -match '^fields (\d+) under') { $h.Fields = [int]$Matches[1] }
        elseif ($l -match '^field (\d+) (.+)$') { $h.Low += ($Matches[2] + ' ' + $Matches[1]) }
        elseif ($l -match '^propbox (\w+)') { $h.PropBox = $Matches[1] }
    }
    return $h
}
$phFacts = @{}
function Get-PhFactsOnce([string]$page) { if (-not $phFacts.ContainsKey($page)) { $phFacts[$page] = Get-PhFacts $page }; return $phFacts[$page] }
function Get-PhRgb([string]$argb) { return @([Convert]::ToInt32($argb.Substring(3, 2), 16), [Convert]::ToInt32($argb.Substring(5, 2), 16), [Convert]::ToInt32($argb.Substring(7, 2), 16)) }
function Get-PhLum([string]$argb) { $l = foreach ($v in (Get-PhRgb $argb)) { $x = $v / 255.0; if ($x -le 0.04045) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; return 0.2126 * $l[0] + 0.7152 * $l[1] + 0.0722 * $l[2] }
function Get-PhContrast([string]$fg, [string]$bg) { $a = Get-PhLum $fg; $b = Get-PhLum $bg; if ($a -lt $b) { $t = $a; $a = $b; $b = $t }; return ($a + 0.05) / ($b + 0.05) }
function Get-PhLightness([string]$argb) { $r = Get-PhRgb $argb; return (([Math]::Max($r[0], [Math]::Max($r[1], $r[2])) + [Math]::Min($r[0], [Math]::Min($r[1], $r[2]))) / 2.0) / 255.0 * 100 }
# A made-up page of the shared controls in Control room, laid out, with the real hit test run on it (Theme.ps1 Get-RoomHitFacts).
function Get-PhStyleHits([string]$body) {
    $env:CLIPSTUDIO_SKIN = 'controlroom'; $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        $x = '<Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Width="500" Height="900" Background="#FF0C0C0C"><Grid.Resources>' + (Get-ClipThemeXaml $c) + '</Grid.Resources><StackPanel Margin="20">' + $body + '</StackPanel></Grid>'
        $g = $global:ClipXaml.Parse($x); $g.Measure([Windows.Size]::new(500, 900)); $g.Arrange([Windows.Rect]::new(0, 0, 500, 900)); $g.UpdateLayout()
        return @(Get-RoomHitFacts $g $c)
    } finally { Reset-PhEnv }
}

Check 'depth is lightness: the page about 5 percent, a raised surface a step lighter, the menu the lightest of the three; all neutral, no blue cast, no gradient, no shadow; body text reads on every one' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        $lp = Get-PhLightness $c.Bottom; $lr = Get-PhLightness $c.Group; $lm = Get-PhLightness $c.Glass
        if ($lp -lt 3 -or $lp -gt 6) { throw ("the page is {0:N1} percent lightness, not about 5" -f $lp) }
        if (-not ($lr - $lp -ge 2)) { throw ("the raised surface ({0:N1}) is not a step lighter than the page ({1:N1})" -f $lr, $lp) }
        if (-not ($lm - $lr -ge 2)) { throw ("the menu ({0:N1}) is not a step lighter than the raised surface ({1:N1})" -f $lm, $lr) }
        foreach ($k in 'Bottom', 'Group', 'Glass', 'Track', 'Sec') { $r = Get-PhRgb $c[$k]; if ($r[0] -ne $r[1] -or $r[1] -ne $r[2]) { throw "$k has a colour cast: $($c[$k])" } }
        Equal $c.Top $c.Bottom
        if ((Get-PhLightness $c.Track) -le $lr -or (Get-PhLightness $c.Track) -ge $lm) { throw 'the hover tone (Track) is not between the raised surface and the menu' }
        foreach ($k in 'Bottom', 'Group', 'Glass') { $r = Get-PhContrast $c.Text $c[$k]; if ($r -lt 7) { throw ("body text on {0} is {1:N2}" -f $k, $r) }; $r = Get-PhContrast $c.Sub $c[$k]; if ($r -lt 4.5) { throw ("label text on {0} is {1:N2}" -f $k, $r) } }
        $x = Get-ClipThemeXaml $c; if ($x -match 'GradientBrush|DropShadowEffect') { throw 'the theme XAML has a gradient or a shadow' }
        $homeSrc = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')); if ($homeSrc -notmatch 'if \(\$c\.Room\) \{ \$menuFill = \[string\]\$c\.Glass \}') { throw 'the menu is not filled with the look''s glass tone' }
    } finally { Reset-PhEnv }
}
Check 'borders are white at about 12 percent alpha in this look, set once in the palette (a field 16 percent); the older looks keep their solid hairlines; no solid grey border is typed in the theme XAML' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        foreach ($k in 'Hair', 'SecBorder', 'Rim1', 'Rim2') { if ($c[$k] -notmatch '^#(1[0-9A-F])FFFFFF$') { throw "$k is not white at about 12 percent: $($c[$k])" } }
        if ($c.FieldBorder -notmatch '^#(2[0-9A-F])FFFFFF$') { throw "FieldBorder is not white at about 16 percent: $($c.FieldBorder)" }
        $a = [Convert]::ToInt32($c.Hair.Substring(1, 2), 16) / 255.0; if ($a -lt 0.10 -or $a -gt 0.14) { throw "the hairline alpha is $a" }
        $x = Get-ClipThemeXaml $c; $allowed = @($c.Focus, $c.Main, $c.SelEdge, $c.Bad, $c.Accent, $c.Text, $c.On, $c.Warn, $c.Good) | ForEach-Object { $_.ToUpper() }
        foreach ($m in [regex]::Matches($x, '(?:BorderBrush="|Property="BorderBrush" Value=")(#[0-9A-Fa-f]{8})"')) { $v = $m.Groups[1].Value.ToUpper(); if ($v -match '^#FF' -and $allowed -notcontains $v) { throw "a border in the theme XAML is a solid colour: $v" } }
        foreach ($s in 'studio', 'ocean', 'volt') { foreach ($l in '0', '1') { $env:CLIPSTUDIO_LIGHT = $l; $o = Get-ClipTheme $s; foreach ($k in 'Hair', 'FieldBorder', 'SecBorder', 'Rim1') { if ($o[$k] -notmatch '^#FF') { throw "$s ($l) $k is not solid: $($o[$k])" } } } }
    } finally { Reset-PhEnv }
}
Check 'the shared controls have a hit area of 44 x 44 px or more in this look, tried with the real hit test on made-up rows (the tabs and the switches stacked edge to edge, the rest 16 px apart); a 30 px button is found small' {
    $body = '<Button Style="{StaticResource Pill}" Content="Pill" Tag="&#xE72B;" Margin="12,12,12,0"/><Button Style="{StaticResource PillS}" Content="Small" Margin="12,16,12,0"/><Button Style="{StaticResource Round}" Content="+" HorizontalAlignment="Left" Margin="16,16,0,16"/>' +
        '<StackPanel Orientation="Horizontal" Margin="0,8,0,0"><RadioButton Style="{StaticResource Seg}" Content="All" GroupName="g1"/><RadioButton Style="{StaticResource Seg}" Content="Built" GroupName="g1"/></StackPanel>' +
        '<RadioButton Style="{StaticResource Seg}" Content="Stacked one" GroupName="g2"/><RadioButton Style="{StaticResource Seg}" Content="Stacked two" GroupName="g2"/>' +
        '<CheckBox Style="{StaticResource Switch}" Content="Switch"/><CheckBox Style="{StaticResource Sw}" Content="Sw"/><CheckBox Style="{StaticResource Tick}" Content="Tick"/>' +
        '<Expander Style="{StaticResource Fold}" Header="Fold"><TextBlock Text="inside"/></Expander><Expander Style="{StaticResource Fold}" Header="Fold two"><TextBlock Text="inside"/></Expander>' +
        '<Button Style="{StaticResource Link}" Content="Link one" Margin="12,16,0,0"/><Button Style="{StaticResource Link}" Content="Link two" Margin="12,0,0,12"/>'
    $r = @(Get-PhStyleHits $body)
    if ($r[0] -notmatch '^hits (\d+) small (\d+)$') { throw "no hit facts: $($r -join ' / ')" }
    if ([int]$Matches[1] -lt 14) { throw "only $($Matches[1]) controls were tried: $($r -join ' / ')" }
    if ([int]$Matches[2] -ne 0) { throw "controls under 44 x 44: $(($r | Select-Object -Skip 1) -join ' / ')" }
    $r2 = @(Get-PhStyleHits '<Button Width="30" Height="30" Content="x" Margin="12"/><Button Style="{StaticResource Pill}" Content="ok" Margin="12,20,12,12"/>')
    Equal $r2[0] 'hits 2 small 1'
}
Check 'on every page (and the editor) no control that is pressed has a hit area under 44 x 44 px, tried with the real hit test on the drawn page' {
    foreach ($p in ($phPages + 'editor')) {
        $f = Get-PhFactsOnce $p
        if ($f.SmallCount -ne 0) { throw "the $p page has $($f.SmallCount) controls under 44 x 44: $(($f.Small | Select-Object -First 6) -join ' / ')" }
        if ($p -ne 'resolve' -and $f.Hits -lt 1) { throw "the $p page tried no controls" }
    }
}
Check 'the editor has no box in a box (the sounds list lost its own frame and fill and stands in the box it is in), and the sentence about opening a clip is said once, not twice' {
    $f = Get-PhFactsOnce 'editor'
    Equal $f.Nested 0
    if (@($f.Dups).Count) { throw "the editor says a sentence twice: $($f.Dups -join ' / ')" }
    $src = [IO.File]::ReadAllText((Join-Path $root 'Clip-Editor.ps1'))
    if ($src -notmatch [regex]::Escape('if (-not $c.Room) { [void](Add-PropText ''Open a clip from the Library')) { throw 'the older looks lost the sentence in the right-hand box' }
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        $x = '<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Background="#FF141414" BorderBrush="#1FFFFFFF" BorderThickness="1"><StackPanel>' +
             '<Border x:Name="list" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Background="#FF080808" BorderBrush="#29FFFFFF" BorderThickness="1"><ListBox/></Border>' +
             '<Border x:Name="input" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Background="#FF080808" BorderBrush="#29FFFFFF" BorderThickness="1"><TextBox/></Border>' +
             '<Border x:Name="chip" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Background="#FF080808" BorderBrush="#29FFFFFF" BorderThickness="1"><TextBlock Text="MIXED"/></Border></StackPanel></Border>'
        $e = [Windows.Markup.XamlReader]::Parse($x); Equal (Set-RoomPage $e $c) 1
        $l = [Windows.LogicalTreeHelper]::FindLogicalNode($e, 'list'); $i = [Windows.LogicalTreeHelper]::FindLogicalNode($e, 'input'); $k = [Windows.LogicalTreeHelper]::FindLogicalNode($e, 'chip')
        Equal $l.BorderThickness.Top 0; Equal $l.BorderThickness.Left 0; Equal ([string]$l.Background) '#00FFFFFF'      # no rule left just under the outer box's own top edge (review of G5a: it read as a stray second line)
        Equal $i.BorderThickness.Left 1      # a frame round an input stays: it is what says "type here"
        Equal $k.BorderThickness.Left 1      # a chip in the field colours is not a well: only a box that holds a list or a picture is flattened
        Equal (Set-RoomPage $e $c) 0      # and the pass is idempotent
        foreach ($s in 'studio', 'forest', 'violet') { $o = Get-ClipTheme $s; $e2 = [Windows.Markup.XamlReader]::Parse($x); Equal (Set-RoomPage $e2 $o) 0 }
    } finally { Reset-PhEnv }
}
Check 'the pages that were a narrow column on the left use the width the window gives them in this look (Found clips, Stages, Settings, My socials), and keep their old width in every other look' {
    foreach ($p in 'review', 'stages', 'settings') { $f = Get-PhFactsOnce $p; if ($f.Width -lt 1250 -or $f.Width -gt 1340) { throw "the $p page is $($f.Width) px wide" } }
    $f = Get-PhFactsOnce 'socials'; if ($f.Width -lt 1050 -or $f.Width -gt 1340) { throw "the socials page is $($f.Width) px wide" }
    foreach ($w in @(@('Clip-Review.ps1', 1288, 1150), @('Clip-Stages.ps1', 1288, 1150), @('Clip-Settings.glass.ps1', 1284, 1090), @('Clip-Socials.ps1', 1100, 900))) {
        $src = [IO.File]::ReadAllText((Join-Path $root $w[0])); $want = '$pageW = $(if ($c.Room) { ' + $w[1] + ' } else { ' + $w[2] + ' })'
        if (-not $src.Contains($want)) { throw "$($w[0]) does not keep its old width outside Control room" }
    }
}
Check 'review of G5a: a chip keeps its frame inside a box (the Stages chips MEASURED, THE RULES), because a chip''s edge (SecBorder) is not the Hair that marks a box' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        if ($c.SecBorder -eq $c.Hair) { throw "SecBorder and Hair are the same colour ($($c.Hair)): every chip and button edge inside a box would be flattened as a box in a box" }
        $chip = (Get-ClipStateChipXaml $c 'the rules' 'the rules') -replace "^<Border xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'", "<Border x:Name='chip' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'"
        $x = "<Border xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' Background='$($c.Group)' BorderBrush='$($c.Hair)' BorderThickness='1'><StackPanel>$chip</StackPanel></Border>"
        $e = [Windows.Markup.XamlReader]::Parse($x); [void](Set-RoomPage $e $c)
        $k = [Windows.LogicalTreeHelper]::FindLogicalNode($e, 'chip'); foreach ($s in 'Left', 'Top', 'Right', 'Bottom') { Equal $k.BorderThickness.$s 1 }
    } finally { Reset-PhEnv }
}
Check 'review of G5a: nothing on any page, on any of the six Brand tabs, or among the Classic cover''s options is cut off or covered, and no control''s click area reaches over a neighbour (real hit test on the drawn page)' {
    $cls = Join-Path $phDir 'brand-classic.json'
    [IO.File]::WriteAllText($cls, '{ "version": 2, "template": "classic" }')      # a made-up brand: the defaults, with the Classic cover, whose own options are the tallest Cover tab
    $runs = @(); foreach ($p in ($phPages + 'editor')) { $runs += ,@($p, (Get-PhFactsOnce $p)) }
    foreach ($t in 'kits', 'identity', 'colour', 'type', 'cover', 'more') { $runs += ,@("brand $t", (Get-PhFacts 'brand' $t)) }
    $runs += ,@('brand cover (Classic)', (Get-PhFacts 'brand' 'cover' $cls))
    foreach ($r in $runs) {
        $f = $r[1]
        if ($f.CutCount -ne 0) { throw "$($r[0]): $($f.CutCount) controls cut off or covered: $($f.Cut -join ' / ')" }
        if ($f.StealCount -ne 0) { throw "$($r[0]): $($f.StealCount) controls under a neighbour's click area: $($f.Steal -join ' / ')" }
        if ($r[0] -eq 'brand colour') {      # the one place left under 44 wide: the colour dots, 24 px with 2 px between them; their area is 26 x 44 so no dot's area covers its neighbour
            if ($f.SmallCount -lt 1) { throw 'the colour tab tried no colour dots' }
            foreach ($s in $f.Small) { if ($s -notmatch '^(\d+) x (\d+) RadioButton tag #[0-9A-F]{6}$' -or [int]$Matches[1] -lt 26 -or [int]$Matches[2] -lt 44) { throw "brand colour: $s" } }
        } elseif ($f.SmallCount -ne 0) { throw "$($r[0]): controls under 44 x 44: $($f.Small -join ' / ')" }
    }
    $ok = ((Get-PhFacts 'brand' 'cover' $cls).Hits -gt 0); if (-not $ok) { throw 'the Classic cover tried no controls' }
}
Check 'review of G5a: an open fold with a button first in it: the button''s area does not reach over the fold''s header (the header is drawn on top), and the button keeps 44 px; two pills stacked edge to edge are found' {
    $r = @(Get-PhStyleHits '<Expander Style="{StaticResource Fold}" Header="More" IsExpanded="True"><Button Style="{StaticResource Btn}" Height="44" Content="Show file"/></Expander><Button Style="{StaticResource Pill}" Content="After" Margin="0,16,0,0"/>')
    Equal $r[0] 'hits 3 small 0'
    if (@($r | Where-Object { $_ -match '^steal \d' })[0] -ne 'steal 0') { throw "a neighbour reaches over: $($r -join ' / ')" }
    $r2 = @(Get-PhStyleHits '<Button Style="{StaticResource Pill}" Content="A"/><Button Style="{StaticResource Pill}" Content="B"/>')
    if (-not ($r2 -contains 'steal Button A by Button B')) { throw "the stealing test found nothing: $($r2 -join ' / ')" }
}
Check 'review of G5a: the text fields are 44 px tall in this look (all but the two numbers between the minus and plus buttons in Settings, kept at the buttons'' 32), and the older looks keep their sizes' {
    $seen = 0
    foreach ($r in @(@('home', $null), @('records', $null), @('post', $null), @('socials', $null), @('settings', $null), @('brand', 'identity'), @('brand', 'colour'), @('brand', 'cover'))) {
        $f = $(if ($r[1]) { Get-PhFacts $r[0] $r[1] } else { Get-PhFactsOnce $r[0] }); $seen += $f.Fields
        $low = @($f.Low | Where-Object { $_ -notmatch '^(Count|Seconds) 32$' }); if ($low.Count) { throw "$($r[0]) $($r[1]): fields under 44 px: $($low -join ' / ')" }
    }
    if ($seen -lt 25) { throw "only $seen text fields were drawn" }
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $x = Get-ClipThemeXaml (Get-ClipTheme 'controlroom'); $t = $x.Substring($x.IndexOf('x:Key="Txt"')); $t = $t.Substring(0, $t.IndexOf('</Style>')); if ($t -notmatch 'Property="MinHeight" Value="44"') { throw 'the Txt field is not 44 px tall in Control room' }
        foreach ($s in 'studio', 'violet', 'forest') { $x = Get-ClipThemeXaml (Get-ClipTheme $s); $t = $x.Substring($x.IndexOf('x:Key="Txt"')); $t = $t.Substring(0, $t.IndexOf('</Style>')); if ($t -notmatch 'Property="MinHeight" Value="36"' -or $t -match 'TemplateBinding VerticalContentAlignment') { throw "the Txt field changed in $s" } }
    } finally { Reset-PhEnv }
    foreach ($w in @(@('Clip-Socials.ps1', '$fieldH = $(if ($c.Room) { 44 } else { 34 })'), @('Clip-Settings.glass.ps1', '$camH = $(if ($c.Room) { 44 } else { 32 })'), @('Clip-Brand.ps1', '$nextH = $(if ($c.Room) { 44 } else { 32 })'))) {
        if (-not ([IO.File]::ReadAllText((Join-Path $root $w[0]))).Contains($w[1])) { throw "$($w[0]) does not keep its old field height outside Control room" }
    }
}
Check 'review of G5a: the editor draws no right-hand box while no clip is open in this look (it would hold nothing), and the older looks keep theirs with its sentence' {
    $f = Get-PhFactsOnce 'editor'
    Equal $f.PropBox 'Collapsed'
    $src = [IO.File]::ReadAllText((Join-Path $root 'Clip-Editor.ps1'))
    if (-not $src.Contains('if ($c.Room) { $v = $(if ($script:clip) { ''Visible'' } else { ''Collapsed'' }); (N ''PropHead'').Visibility = $v; (N ''PropBox'').Visibility = $v }')) { throw 'the box is not shown again when a clip opens, or not only in Control room' }
}
Check 'review of G5a: Settings keeps a gutter for its scroll bar in this look (the Another frame button and the Editing box stop short of it), the Brand box is tall enough for its tallest tab, and the Stages checks column fits its words; the older looks unchanged' {
    foreach ($w in @(@('Clip-Settings.glass.ps1', '$scrollGutter = $(if ($c.Room) { ''0,0,18,0'' } else { ''0'' })'), @('Clip-Settings.glass.ps1', '<Grid Margin="$scrollGutter">'), @('Clip-Brand.ps1', '$brandPanelH = $(if ($c.Room) { 544 } else { 440 })'), @('Clip-Stages.ps1', '$chkW = $(if ($c.Room) { 196 } else { 140 })'))) {
        if (-not ([IO.File]::ReadAllText((Join-Path $root $w[0]))).Contains($w[1])) { throw "$($w[0]) does not have: $($w[1])" }
    }
}
Check 'the Control room look has a depth table and nothing in it was left over from the grey one: no colour of the palette is the old blue-grey' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try { $c = Get-ClipTheme 'controlroom'; foreach ($k in $c.Keys) { if ([string]$c[$k] -in '#FF14161A', '#FF111315', '#FF2A2D31') { throw "$k is still the old colour $($c[$k])" } } } finally { Reset-PhEnv }
}
Remove-Item $phDir -Recurse -Force -ErrorAction SilentlyContinue
