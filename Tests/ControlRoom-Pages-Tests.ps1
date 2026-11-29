# Control room, every page (round G4 of the rebuild, 11-28): each page reads in the look's own language, not just in its colours.
#   the left edge and the top line the Preview page starts on, one gold main button at most, one style of section label, hairlines and spacing in place of a box in a box,
#   tab strips with no box of their own, a toggle that tells on from off without gold, a short label where a sentence stood (the sentence kept as the tooltip),
#   and the open side menu stopping above the Preview timeline. Every other look is drawn as it was.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up or read from the page's own drawing: pictures are drawn by Clip-Home.ps1 -Preview (no window of the app opens, nothing is started). ASCII-only source.
Write-Output 'Control room, every page:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }

$cpDir = Join-Path (Get-ClipTempDir) ('clipstudio-room-pages-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $cpDir | Out-Null
$cpOldSkin = $env:CLIPSTUDIO_SKIN; $cpOldLight = $env:CLIPSTUDIO_LIGHT
$cpPages = 'preview', 'home', 'review', 'stages', 'records', 'library', 'post', 'brand', 'socials', 'resolve', 'settings'
function Reset-CpEnv {
    if ($null -eq $cpOldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $cpOldSkin }
    if ($null -eq $cpOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $cpOldLight }
}
# Draws one page in Control room with the page's own facts written beside the picture; returns the facts as a hashtable (and the text the drawing said).
function Get-CpFacts([string]$page, [string]$menu = 'folded') {
    $png = Join-Path $cpDir "pg-$page-$menu.png"; $facts = Join-Path $cpDir "facts-$page-$menu.txt"
    foreach ($f in $png, $facts) { if (Test-Path $f) { Remove-Item $f -Force } }
    $env:CLIPSTUDIO_SKIN = 'controlroom'; $env:CLIPSTUDIO_LIGHT = '0'; $env:CLIPSTUDIO_ROOM_FACTS = $facts
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Home.ps1') -Preview $png -Page $page -PreviewMenu $menu -SkipSkinPick 2>&1 | Out-String }
    finally { $ErrorActionPreference = $eap; Remove-Item Env:\CLIPSTUDIO_ROOM_FACTS -ErrorAction SilentlyContinue; Reset-CpEnv }
    if (-not (Test-Path $png) -or (Get-Item $png).Length -lt 20000) { throw "no picture of the $page page: $out" }
    if ($out -match 'Exception|Cannot |cannot be|is not recognized') { throw "the $page page said: $out" }
    if (-not (Test-Path $facts)) { throw "the $page page wrote no facts: $out" }
    $h = @{ Out = $out; Tips = @() }
    foreach ($l in @(Get-Content $facts)) {
        if ($l -match '^gold (\d+)') { $h.Gold = [int]$Matches[1]; $h.GoldNames = $l }
        elseif ($l -match '^nested (\d+)') { $h.Nested = [int]$Matches[1] }
        elseif ($l -match '^labelstyles (\d+) ?(.*)$') { $h.LabelCount = [int]$Matches[1]; $h.LabelStyles = $Matches[2] }
        elseif ($l -match '^tip (.*)$') { $h.Tips += $Matches[1] }
        elseif ($l -match '^page left (-?\d+) top (-?\d+)') { $h.Left = [int]$Matches[1]; $h.Top = [int]$Matches[2] }
        elseif ($l -match '^root height (\d+)') { $h.RootH = [int]$Matches[1] }
        elseif ($l -match '^menu open (\w+) height (\d+) top (-?\d+)') { $h.MenuOpen = $Matches[1]; $h.MenuH = [int]$Matches[2]; $h.MenuTop = [int]$Matches[3] }
        elseif ($l -match '^timeline top (-?\d+)') { $h.TimelineTop = [int]$Matches[1] }
    }
    return $h
}
$cpFacts = @{}
function Get-CpFactsOnce([string]$page, [string]$menu = 'folded') { $k = "$page|$menu"; if (-not $cpFacts.ContainsKey($k)) { $cpFacts[$k] = Get-CpFacts $page $menu }; return $cpFacts[$k] }
function Get-CpRgb([string]$argb) { return @([Convert]::ToInt32($argb.Substring(3, 2), 16), [Convert]::ToInt32($argb.Substring(5, 2), 16), [Convert]::ToInt32($argb.Substring(7, 2), 16)) }
function Get-CpLum([string]$argb) { $l = foreach ($v in (Get-CpRgb $argb)) { $x = $v / 255.0; if ($x -le 0.04045) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; return 0.2126 * $l[0] + 0.7152 * $l[1] + 0.0722 * $l[2] }
function Get-CpBrushColor($b) { if ($b -is [Windows.Media.SolidColorBrush]) { return $b.Color.ToString() }; return '#00000000' }

Check 'every page draws in Control room without error: Preview, Recordings (Home), Found clips, Stages, Library (both views), Post, Brand, My socials, Resolve, Settings, and the editor empty' {
    foreach ($p in $cpPages) { [void](Get-CpFactsOnce $p) }
    $env:CLIPSTUDIO_SKIN = 'controlroom'; $env:CLIPSTUDIO_LIGHT = '0'
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $png = Join-Path $cpDir 'editor-empty.png'; $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Editor.ps1') -Preview $png 2>&1 | Out-String }
    finally { $ErrorActionPreference = $eap; Reset-CpEnv }
    if (-not (Test-Path $png) -or (Get-Item $png).Length -lt 20000) { throw "no picture of the editor: $out" }
    if ($out -match 'Exception|Cannot |cannot be|is not recognized') { throw "the editor said: $out" }
}
Check 'every page starts on the same left edge as the Preview page, and the top of the page is the same line' {
    $want = (Get-CpFactsOnce 'preview')
    foreach ($p in $cpPages) {
        $f = Get-CpFactsOnce $p
        if ($f.Left -ne $want.Left) { throw "the $p page starts at x $($f.Left), the Preview page at $($want.Left)" }
        if ($p -notin 'records', 'library' -and $f.Top -ne $want.Top) { throw "the $p page starts at y $($f.Top), the Preview page at $($want.Top)" }      # the two Library views sit under their own two-choice switch, which stands on that top line
        if ($p -in 'records', 'library' -and $f.Top -le $want.Top) { throw "the $p page is not under the Library switch" }
    }
}
Check 'one gold main button at most on a page (the ones shown), and nothing else on it is a gold Button' {
    foreach ($p in $cpPages) { $f = Get-CpFactsOnce $p; if ($f.Gold -gt 1) { throw "the $p page has $($f.Gold) gold buttons: $($f.GoldNames)" } }
    foreach ($p in 'preview', 'home', 'review', 'settings', 'socials', 'brand', 'post') { $f = Get-CpFactsOnce $p; Equal $f.Gold 1 }
}
Check 'the section labels of every page are one style: one size, one weight, one face, and they start on the left edge' {
    $seen = @{}
    foreach ($p in $cpPages) { $f = Get-CpFactsOnce $p; if ($f.LabelCount -gt 1) { throw "the $p page has $($f.LabelCount) kinds of section label: $($f.LabelStyles)" }; if ($f.LabelCount -eq 1) { $seen[$f.LabelStyles] = $p } }
    if ($seen.Count -ne 1) { throw "the pages do not share one section label: $(($seen.Keys | ForEach-Object { "$_ ($($seen[$_]))" }) -join ' / ')" }
    $c = Get-ClipTheme 'controlroom'; if (-not ($seen.Keys | Select-Object -First 1).StartsWith("$($c.FsSmall)|SemiBold|")) { throw "the label is not the small semibold size: $($seen.Keys)" }
    Equal (@($seen.Keys)[0].Split('|')[3]) '0'
}
Check 'no box with a hairline sits inside another box with a hairline on the pages that were flattened' {
    foreach ($p in 'home', 'review', 'stages', 'records', 'library', 'post', 'brand', 'socials', 'settings') { $f = Get-CpFactsOnce $p; if ($f.Nested -ne 0) { throw "the $p page has $($f.Nested) boxes in boxes" } }
}
Check 'the pass itself: a box in a box keeps a rule above it, a tab strip loses its box and keeps a hairline, and every other look is returned untouched' {
    $x = '<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Background="#FF0C0C0C" BorderBrush="#1FFFFFFF" BorderThickness="1"><StackPanel>' +
         '<Border x:Name="inner" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Background="#FF0C0C0C" BorderBrush="#1FFFFFFF" BorderThickness="1"><TextBlock Text="inside"/></Border>' +
         '<Border x:Name="strip" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Background="#FF1A1A1A"><StackPanel Orientation="Horizontal"><RadioButton Content="One"/><RadioButton Content="Two"/></StackPanel></Border>' +
         '</StackPanel></Border>'
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'; $e = [Windows.Markup.XamlReader]::Parse($x)
        $n = Set-RoomPage $e $c; Equal $n 2
        $in = [Windows.LogicalTreeHelper]::FindLogicalNode($e, 'inner'); $st = [Windows.LogicalTreeHelper]::FindLogicalNode($e, 'strip')
        Equal $in.BorderThickness.Top 1; Equal $in.BorderThickness.Left 0; Equal $in.BorderThickness.Bottom 0
        Equal (Get-CpBrushColor $in.Background) '#00FFFFFF'
        Equal $st.BorderThickness.Bottom 1; Equal $st.BorderThickness.Top 0; Equal (Get-CpBrushColor $st.Background) '#00FFFFFF'
        Equal (Set-RoomPage $e $c) 0      # a second pass changes nothing
        foreach ($s in 'studio', 'forest', 'violet', 'violetgold', 'violetpeach') {
            $o = Get-ClipTheme $s; $e2 = [Windows.Markup.XamlReader]::Parse($x); $before = [Windows.Markup.XamlWriter]::Save($e2)
            Equal (Set-RoomPage $e2 $o) 0; Equal ([Windows.Markup.XamlWriter]::Save($e2)) $before
        }
    } finally { Reset-CpEnv }
}
Check 'a toggle tells on from off without gold: off is an empty track with a grey knob on the left, on is a light filled track with a dark knob on the right' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        $x = '<Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><Grid.Resources>' + (Get-ClipThemeXaml $c) + '</Grid.Resources><StackPanel><CheckBox x:Name="on" Style="{StaticResource Switch}" IsChecked="True" Content="on"/><CheckBox x:Name="off" Style="{StaticResource Switch}" IsChecked="False" Content="off"/></StackPanel></Grid>'
        $g = $global:ClipXaml.Parse($x); $env:CLIPSTUDIO_SKIN = 'controlroom'
        $g.Measure([Windows.Size]::new(400, 200)); $g.Arrange([Windows.Rect]::new(0, 0, 400, 200)); $g.UpdateLayout()
        $res = @{}
        foreach ($n in 'on', 'off') {
            $cb = [Windows.LogicalTreeHelper]::FindLogicalNode($g, $n); [void]$cb.ApplyTemplate()
            $res[$n] = @{ Track = $cb.Template.FindName('track', $cb); Thumb = $cb.Template.FindName('thumb', $cb) }
        }
        $onT = Get-CpBrushColor $res.on.Track.Background; $offT = Get-CpBrushColor $res.off.Track.Background
        if ((Get-CpLum $onT) -lt 0.5) { throw "the on track is not light: $onT" }
        if ($offT -ne '#00FFFFFF' -and (Get-CpLum $offT) -gt 0.05) { throw "the off track is not empty: $offT" }
        $onK = Get-CpBrushColor $res.on.Thumb.Background; $offK = Get-CpBrushColor $res.off.Thumb.Background
        $ratio = ([Math]::Max((Get-CpLum $onT), (Get-CpLum $onK)) + 0.05) / ([Math]::Min((Get-CpLum $onT), (Get-CpLum $onK)) + 0.05); if ($ratio -lt 7) { throw "the knob does not stand out on the on track: $ratio" }
        Equal $res.on.Thumb.HorizontalAlignment 'Right'; Equal $res.off.Thumb.HorizontalAlignment 'Left'
        foreach ($col in $onT, $offT, $onK, $offK) { $r = Get-CpRgb $col; if ($r[0] -gt 220 -and $r[1] -gt 130 -and $r[1] -lt 200 -and $r[2] -lt 90) { throw "a toggle colour is gold: $col" } }
        $old = Get-ClipThemeXaml (Get-ClipTheme 'studio'); if ($old -notmatch 'x:Name="thumb" Width="20" Height="20" CornerRadius="10" Background="White"') { throw 'the studio toggle changed' }
    } finally { Reset-CpEnv }
}
Check 'a secondary button is a hairline on the page (no fill), the main button stays gold, the destructive one keeps its red, and the older looks keep their filled button' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'; $x = Get-ClipThemeXaml $c
        $pill = $x.Substring($x.IndexOf('x:Key="Pill"')); $pill = $pill.Substring(0, $pill.IndexOf('</Style>'))
        if ($pill -notmatch 'Property="Background" Value="Transparent"') { throw 'the secondary button still has a fill' }
        if ($pill -notmatch 'Property="BorderBrush" Value="#1EFFFFFF"') { throw 'the secondary button has no hairline' }
        $blue = $x.Substring($x.IndexOf('x:Key="Blue"')); $blue = $blue.Substring(0, $blue.IndexOf('</Style>'))
        if ($blue -notmatch 'Property="Background" Value="#FFFFB000"') { throw 'the main button is not gold' }
        $red = $x.Substring($x.IndexOf('x:Key="Red"')); $red = $red.Substring(0, $red.IndexOf('</Style>'))
        if ($red -notmatch [regex]::Escape('Value="#FFFF3B30"')) { throw 'the destructive button lost its red' }
        $oldx = Get-ClipThemeXaml (Get-ClipTheme 'studio'); $op = $oldx.Substring($oldx.IndexOf('x:Key="Pill"')); $op = $op.Substring(0, $op.IndexOf('</Style>'))
        if ($op -notmatch 'Property="Background" Value="#FF') { throw 'the studio secondary button lost its fill' }
        if ($op -notmatch 'TargetName="b" Property="Opacity" Value="0.86"') { throw 'the studio hover changed' }
    } finally { Reset-CpEnv }
}
Check 'a chosen card, row or step is a quiet grey with a grey edge in this look (gold stays with the song, the main action and the menu page); the older looks keep their own' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $c = Get-ClipTheme 'controlroom'
        Equal (Get-ClipSelFill $c) '#FF1E2125'; Equal (Get-ClipSelEdge $c) '#FF8B9096'
        $r = Get-CpRgb (Get-ClipSelFill $c); if ($r[0] -gt $r[2] + 12) { throw 'the chosen fill leans warm' }
        $x = Get-ClipThemeXaml $c
        foreach ($k in 'Pick', 'Item', 'CardItem', 'RailPick', 'StageRow') { $b = $x.Substring($x.IndexOf("x:Key=`"$k`"")); $b = $b.Substring(0, $b.IndexOf('</Style>')); if ($b -match '#FF251E0D') { throw "$k still fills a chosen one with the warm tone" } }
        $s = Get-ClipTheme 'studio'; Equal (Get-ClipSelFill $s) $s.Sel; Equal (Get-ClipSelEdge $s) $s.Accent
        $f = Get-ClipTheme 'forest'; Equal (Get-ClipSelFill $f) $f.Sel; Equal (Get-ClipSelEdge $f) $f.Accent
    } finally { Reset-CpEnv }
}
Check 'a short label stands where a sentence stood, and the whole sentence is the tooltip: Brand, My socials, Settings' {
    $b = Get-CpFactsOnce 'brand'; $s = Get-CpFactsOnce 'socials'; $t = Get-CpFactsOnce 'settings'
    if (-not (@($b.Tips) -match 'Every cover takes its colour, lettering and layout from here')) { throw 'Brand lost its sentence' }
    if (-not (@($b.Tips) -match 'are the punch words and get the accent')) { throw 'Brand lost its punch-words sentence' }
    if (-not (@($s.Tips) -match 'Only the ones you fill in appear on clips')) { throw 'My socials lost its sentence' }
    if (-not (@($t.Tips) -match 'Needs Claude connected on the Home tab')) { throw 'Settings lost the Claude note' }
    if (-not (@($t.Tips) -match 'Before it.s made preview shows it in green')) { throw 'Settings lost the Streamlabs note' }
}
Check 'the open menu stops above the Preview timeline, so time 0 and the first block are not under it; folded it is as before; on another page it is the whole height' {
    $o = Get-CpFacts 'preview' 'open'
    Equal $o.MenuOpen 'True'
    if ($null -eq $o.TimelineTop) { throw 'the timeline was not found' }
    if ($o.MenuTop + $o.MenuH -gt $o.TimelineTop) { throw "the open menu ends at $($o.MenuTop + $o.MenuH), under the timeline that starts at $($o.TimelineTop)" }
    if ($o.MenuTop + $o.MenuH -lt $o.TimelineTop - 6) { throw "the open menu stops $($o.TimelineTop - $o.MenuTop - $o.MenuH) px short of the timeline" }
    $fo = Get-CpFactsOnce 'preview'; if ($fo.MenuH -lt $fo.RootH - 40) { throw "the folded menu on Preview is not the whole height: $($fo.MenuH) of $($fo.RootH)" }
    $s = Get-CpFacts 'settings' 'open'; Equal $s.MenuOpen 'True'; if ($s.MenuH -lt $s.RootH - 40) { throw "the open menu on Settings is not the whole height: $($s.MenuH) of $($s.RootH)" }
}
Check 'Resolve: the one line sits at the top left as a small label; the older looks keep it centred' {
    $x = [IO.File]::ReadAllText((Join-Path $root 'Resolve-Tab.ps1'))
    if ($x -notmatch 'HorizontalAlignment="Left" VerticalAlignment="Top"') { throw 'the Control room line is not placed at the top left' }
    if ($x -notmatch [regex]::Escape('FontSize="15" HorizontalAlignment="Center" VerticalAlignment="Center"')) { throw 'the older looks lost their centred line' }
}
Check 'a page loaded in an older look is exactly what it was: Resolve parses to the same tree in studio, forest and violet as recorded before this round' {
    $want = @{ studio = '36b0877a2216eac8b5a99d46b0bed0017315eb68ad66a96e8a9d15211317eff0'; forest = '98035aad62fdcf5fb3f4cb170bf2c69cd72aedbc7befed2e899c52ce6497bd0d'; violet = 'dfd6ae8dec87fd9fc9896fe5cc2892438c7ab634fab881d3be0e5cf71a123fe4' }
    $fu = ([Uri]((Join-Path $root 'Fonts') + '\')).AbsoluteUri
    try {
        foreach ($s in $want.Keys) {
            $env:CLIPSTUDIO_SKIN = $s; $env:CLIPSTUDIO_LIGHT = '0'
            $m = New-Module -Name "RoomPagesSample_$s" -ArgumentList (Join-Path $root 'Resolve-Tab.ps1') -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
            $content = & $m { $script:PageContent }
            $xx = ([Windows.Markup.XamlWriter]::Save($content)).Replace($fu, '<FONTS>/')
            $h = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($xx))).Replace('-', '').ToLower()
            Equal $h $want[$s]
            Remove-Module $m.Name -Force -ErrorAction SilentlyContinue
        }
    } finally { Reset-CpEnv }
}
Remove-Item $cpDir -Recurse -Force -ErrorAction SilentlyContinue
