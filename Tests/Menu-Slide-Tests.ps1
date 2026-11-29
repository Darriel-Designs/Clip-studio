# The sliding mark of the folding glass side menu (round G4b, Control room only): the gold edge and warm fill of the current page are ONE element that slides to the row he picks.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up: the stand-in window is far off screen, pictures are drawn by Clip-Home.ps1 -Preview (no window of the app opens), the settings are never touched. ASCII-only source.
Write-Output 'Side menu, the sliding mark:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }
. (Join-Path $root 'Skin-Picker.ps1'); . (Join-Path $root 'Side-Menu.ps1')

$msHome = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')); $msTheme = [IO.File]::ReadAllText((Join-Path $root 'Theme.ps1')); $msSide = [IO.File]::ReadAllText((Join-Path $root 'Side-Menu.ps1'))
$msOldSkin = $env:CLIPSTUDIO_SKIN; $msOldLight = $env:CLIPSTUDIO_LIGHT
$msNames = 'NavPreview', 'NavHome', 'NavReview', 'NavStages', 'NavRecords', 'NavPost', 'NavBrand', 'NavSocials', 'NavResolve', 'NavSettings'
# A stand-in for the menu: a grid (the mark's parent) holding the mark and a stack of a toggle row, a hairline and ten rows of 44, laid out the way Clip-Home.ps1 lays them (top 6, toggle 44, hairline 11 with its margins).
function New-MarkStandIn {
    $w = New-Object Windows.Window; $w.WindowStyle = 'None'; $w.ShowInTaskbar = $false; $w.ShowActivated = $false; $w.Left = -32000; $w.Top = -32000; $w.Width = 400; $w.Height = 700; $w.AllowsTransparency = $true; $w.Background = [Windows.Media.Brushes]::Transparent
    $menu = New-Object Windows.Controls.Border; $menu.Width = 56; $menu.HorizontalAlignment = 'Left'; $menu.VerticalAlignment = 'Stretch'
    $g = New-Object Windows.Controls.Grid
    $mark = New-Object Windows.Controls.Grid; $mark.VerticalAlignment = 'Top'; $mark.Height = 44; $mark.Visibility = 'Collapsed'; $mark.RenderTransform = (New-Object Windows.Media.TranslateTransform)
    $sp = New-Object Windows.Controls.StackPanel; $sp.Margin = [Windows.Thickness]::new(0, 6, 0, 0)
    $tog = New-Object Windows.Controls.Border; $tog.Height = 44; [void]$sp.Children.Add($tog)
    $hair = New-Object Windows.Controls.Border; $hair.Height = 1; $hair.Margin = [Windows.Thickness]::new(10, 5, 10, 5); [void]$sp.Children.Add($hair)
    $rows = @(); foreach ($n in $msNames) { $r = New-Object Windows.Controls.Border; $r.Height = 44; $r.Tag = $n; [void]$sp.Children.Add($r); $rows += $r }
    [void]$g.Children.Add($mark); [void]$g.Children.Add($sp); $menu.Child = $g; $w.Content = $menu
    $w.Show(); $w.UpdateLayout()
    return [pscustomobject]@{ Win = $w; Menu = $menu; Grid = $g; Mark = $mark; Stack = $sp; Toggle = $tog; Rows = $rows }
}
function Wait-Ms([int]$ms) {
    $frame = New-Object Windows.Threading.DispatcherFrame; $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds($ms)
    $t.Add_Tick({ $frame.Continue = $false }.GetNewClosure()); $t.Start(); [Windows.Threading.Dispatcher]::PushFrame($frame); $t.Stop()
}
function Get-MarkFacts([string]$page, [string]$menu) {
    $facts = Join-Path (Get-ClipTempDir) ('clipstudio-markfacts-' + [Guid]::NewGuid().ToString('N') + '.txt'); $png = $facts + '.png'
    $env:CLIPSTUDIO_SKIN = 'controlroom'; $env:CLIPSTUDIO_MARK_FACTS = $facts; $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $null = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Home.ps1') -Preview $png -Page $page -PreviewMenu $menu -SkipSkinPick 2>&1 | Out-String }
    finally { $ErrorActionPreference = $eap; Remove-Item Env:\CLIPSTUDIO_MARK_FACTS -ErrorAction SilentlyContinue; if ($null -eq $msOldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $msOldSkin } }
    $lines = @(); if (Test-Path $facts) { $lines = @([IO.File]::ReadAllLines($facts)); Remove-Item $facts -Force -ErrorAction SilentlyContinue }; if (Test-Path $png) { Remove-Item $png -Force -ErrorAction SilentlyContinue }
    return $lines
}

Check 'the mark''s target is the row''s own top and height for each of the ten rows, the menu folded (56) and open (200), and the same either way' {
    $s = New-MarkStandIn
    try {
        foreach ($open in $false, $true) {
            $s.Menu.Width = Get-MenuWidth $open; $s.Win.UpdateLayout()
            for ($i = 0; $i -lt 10; $i++) {
                $t = Get-MenuMarkTarget $s.Rows[$i] $s.Grid
                Equal $t.Y (61 + 44 * $i); Equal $t.H 44
            }
        }
        if ($null -ne (Get-MenuMarkTarget $null $s.Grid)) { throw 'a missing row has a target' }
        $lone = New-Object Windows.Controls.Border; if ($null -ne (Get-MenuMarkTarget $lone $s.Grid)) { throw 'a row that is not laid out has a target' }
    } finally { $s.Win.Close() }
}
Check 'in the real window (a picture, Control room) the mark sits exactly on its row, the menu open and folded: Home 105, Preview 61, Settings 457, every row 44 high' {
    foreach ($case in @(@('home', 'open', 'NavHome', 105), @('preview', 'open', 'NavPreview', 61), @('settings', 'folded', 'NavSettings', 457), @('settings', 'open', 'NavSettings', 457))) {
        $f = Get-MarkFacts $case[0] $case[1]
        if ($f.Count -lt 11) { throw "$($case[0]) $($case[1]): no facts written" }
        if ($f[0] -notmatch '^mark visible Visible y (\S+) height (\S+) width (\S+)') { throw "$($case[0]) $($case[1]): the mark is not visible: $($f[0])" }
        $my = [double]$Matches[1]; $mh = [double]$Matches[2]; $mw = [double]$Matches[3]
        Equal $my $case[3]; Equal $mh 44
        $wantW = $(if ($case[1] -eq 'open') { 198 } else { 54 }); Equal $mw $wantW      # the menu less its one-pixel hairline each side
        $i = 0; foreach ($n in $msNames) { if ($f[1 + $i] -notmatch "^row $n y (\S+) height (\S+) checked (\S+)") { throw "no row $n" }; Equal ([double]$Matches[1]) (61 + 44 * $i); Equal ([double]$Matches[2]) 44; if (($Matches[3] -eq 'True') -ne ($n -eq $case[2])) { throw "$n has the wrong checked state" }; $i++ }
    }
}
Check 'the slide takes between 180 and 260 ms, and the animation carries that duration' {
    if ($script:MenuSlideMs -lt 180 -or $script:MenuSlideMs -gt 260) { throw "the slide is $($script:MenuSlideMs) ms" }
    $a = New-MenuSlideAnimation 61 457
    Equal $a.Duration.TimeSpan.TotalMilliseconds $script:MenuSlideMs; Equal $a.From 61; Equal $a.To 457
}
Check 'the ease is in and out and cannot overshoot: a slow start, a fast middle, a settle, always between 0 and 1, never going back' {
    $a = New-MenuSlideAnimation 0 100; $e = $a.EasingFunction
    if ($e -isnot [Windows.Media.Animation.CubicEase] -or $e.EasingMode -ne 'EaseInOut') { throw 'not a cubic ease in and out' }
    $prev = -1.0; for ($k = 0; $k -le 100; $k++) { $v = $e.Ease($k / 100.0); if ($v -lt -1e-9 -or $v -gt 1 + 1e-9) { throw "the ease leaves 0..1 at $k : $v" }; if ($v + 1e-9 -lt $prev) { throw "the ease goes back at $k" }; $prev = $v }
    Equal $e.Ease(0) 0; Equal $e.Ease(1) 1; Equal $e.Ease(0.5) 0.5
    if (-not ($e.Ease(0.1) -lt 0.1 -and $e.Ease(0.9) -gt 0.9)) { throw 'the ends are not slow' }
    if (-not (($e.Ease(0.55) - $e.Ease(0.45)) -gt 0.1 * 1.5)) { throw 'the middle is not fast' }
    if ($msSide -match 'BounceEase|ElasticEase|BackEase|SpringEase') { throw 'a bounce or a spring is in the menu' }
}
Check 'the first time the mark is shown it is simply in place: no animation, even when asked to animate; the same row again does nothing' {
    $s = New-MarkStandIn
    try {
        $a = Set-MenuMark $s.Mark $s.Rows[4] $s.Grid $true
        if ($null -ne $a) { throw 'the first show was animated' }
        Equal $s.Mark.Visibility 'Visible'; Equal $s.Mark.RenderTransform.Y (61 + 44 * 4); Equal $s.Mark.Height 44
        if ($null -ne (Set-MenuMark $s.Mark $s.Rows[4] $s.Grid $true)) { throw 'the same row started an animation' }
    } finally { $s.Win.Close() }
}
Check 'picking another page slides the mark from the old row to the new one in about 220 ms, ends exactly on the row, and no other element is animated' {
    $s = New-MarkStandIn
    try {
        [void](Set-MenuMark $s.Mark $s.Rows[0] $s.Grid $false)
        $a = Set-MenuMark $s.Mark $s.Rows[9] $s.Grid $true
        if ($null -eq $a) { throw 'no slide started' }
        Equal $a.From 61; Equal $a.To 457
        if (-not $s.Mark.RenderTransform.HasAnimatedProperties) { throw 'the mark is not being animated' }
        # part way, read off the slide's own clock and not the wall clock (W1, 11-28: "after 60 ms" by the wall clock failed when other jobs ran beside it,
        # because the first frame can come later than 60 ms): a clock of the very animation Set-MenuMark started, stopped at 60 ms and at 160 ms of its time
        $at = { param([int]$ms) $k = $a.CreateClock(); $k.Controller.Begin(); $k.Controller.Pause(); $k.Controller.SeekAlignedToLastTick([TimeSpan]::FromMilliseconds($ms), [Windows.Media.Animation.TimeSeekOrigin]::BeginTime); $v = [double]$a.GetCurrentValue([double]61, [double]457, $k); $k.Controller.Stop(); $v }
        $m60 = & $at 60; $m160 = & $at 160
        if ($m60 -le 61 -or $m60 -ge 457) { throw "60 ms into the slide the mark is at $m60, not part way" }
        if ($m160 -le $m60 -or $m160 -ge 457) { throw "160 ms into the slide the mark is at $m160, not further on than $m60 and short of 457" }
        # and on the screen: every place the mark is drawn at while it slides lies between the two rows and never goes back, and it ends exactly on the row
        $seen = New-Object Collections.Generic.List[double]; $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.ElapsedMilliseconds -lt 5000) { $seen.Add([double]$s.Mark.RenderTransform.Y); if (-not $s.Mark.RenderTransform.HasAnimatedProperties -and [double]$s.Mark.RenderTransform.Y -eq 457) { break }; Wait-Ms 10 }
        for ($k = 0; $k -lt $seen.Count; $k++) { if ($seen[$k] -lt 61 -or $seen[$k] -gt 457) { throw "the mark was drawn at $($seen[$k]), outside the two rows" }; if ($k -and $seen[$k] + 0.01 -lt $seen[$k - 1]) { throw "the mark went back from $($seen[$k - 1]) to $($seen[$k])" } }
        Equal $s.Mark.RenderTransform.Y 457; Equal $s.Mark.Tag 457
        if ($s.Mark.RenderTransform.HasAnimatedProperties) { throw 'the slide is still holding the position' }
        Equal $s.Rows[9].ActualHeight 44; Equal $s.Menu.Width 56
    } finally { $s.Win.Close() }
}
Check 'a second pick part way along a slide starts from where the mark is (no jump), and a pick of the row it is already heading for is ignored' {
    $s = New-MarkStandIn
    try {
        [void](Set-MenuMark $s.Mark $s.Rows[0] $s.Grid $false)
        $a1 = Set-MenuMark $s.Mark $s.Rows[9] $s.Grid $true; Wait-Ms 80
        if ($null -ne (Set-MenuMark $s.Mark $s.Rows[9] $s.Grid $true)) { throw 'the same target restarted the slide' }
        $here = [double]$s.Mark.RenderTransform.Y
        $a2 = Set-MenuMark $s.Mark $s.Rows[3] $s.Grid $true
        if ($null -eq $a2) { throw 'no second slide' }
        if ([Math]::Abs($a2.From - $here) -gt 40) { throw "the second slide starts at $($a2.From), the mark was at $here" }
        Equal $a2.To (61 + 44 * 3); Wait-Ms 400; Equal $s.Mark.RenderTransform.Y (61 + 44 * 3)
    } finally { $s.Win.Close() }
}
Check 'a page with no menu row hides the mark, and showing a row again puts it in place with no slide' {
    $s = New-MarkStandIn
    try {
        [void](Set-MenuMark $s.Mark $s.Rows[2] $s.Grid $false); Equal $s.Mark.Visibility 'Visible'
        if ($null -ne (Set-MenuMark $s.Mark $null $s.Grid $true)) { throw 'hiding returned an animation' }
        Equal $s.Mark.Visibility 'Collapsed'
        if ($null -ne (Set-MenuMark $s.Mark $s.Rows[7] $s.Grid $true)) { throw 'the mark slid in from nowhere' }
        Equal $s.Mark.Visibility 'Visible'; Equal $s.Mark.RenderTransform.Y (61 + 44 * 7)
    } finally { $s.Win.Close() }
}
Check 'the mark follows the menu: folding and opening (the real fold) leave it on its row and as wide as the menu, and a row that moved is followed with no slide' {
    $s = New-MarkStandIn
    try {
        [void](Set-MenuMark $s.Mark $s.Rows[5] $s.Grid $false)
        foreach ($open in $true, $false) {
            $null = Start-MenuFold $s.Menu $null $null $open $null; Wait-Ms 400; $s.Win.UpdateLayout()
            Equal $s.Menu.Width (Get-MenuWidth $open); Equal $s.Mark.ActualWidth (Get-MenuWidth $open)
            Equal $s.Mark.RenderTransform.Y (61 + 44 * 5)
            if ($null -ne (Set-MenuMark $s.Mark $s.Rows[5] $s.Grid $false)) { throw 'a re-place moved a mark that was on its row' }
        }
        $s.Toggle.Height = 60; $s.Win.UpdateLayout()      # something above the rows grew: the row is 16 lower
        $s.Win.Width = 500; $s.Win.Height = 800; $s.Win.UpdateLayout()      # and the window is resized
        if ($null -ne (Set-MenuMark $s.Mark $s.Rows[5] $s.Grid $false)) { throw 'a re-place animated' }
        Equal $s.Mark.RenderTransform.Y (61 + 16 + 44 * 5); Equal $s.Mark.Tag (61 + 16 + 44 * 5)
    } finally { $s.Win.Close() }
}
Check 'Control room only: the older looks have no mark in their XAML and their row style is exactly as it was (edge 3 wide, the fill on the row itself); the Control room row draws neither' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        foreach ($sk in 'studio', 'violet', 'violetgold', 'violetpeach', 'forest', 'ocean', 'volt') {
            $c = Get-ClipTheme $sk; $x = Get-ClipThemeXaml $c
            if ($c.Room) { throw "$sk is a Control room look" }
            $nav = $x.Substring($x.IndexOf('x:Key="MenuNav"')); $nav = $nav.Substring(0, $nav.IndexOf('</Style>'))
            if ($nav -notmatch [regex]::Escape("<Border x:Name=`"edge`" Width=`"3`" HorizontalAlignment=`"Left`" Margin=`"0,6`" Background=`"$($c.Accent)`" Visibility=`"Collapsed`"/>")) { throw "$sk lost its edge" }
            if ($nav -notmatch [regex]::Escape("<Setter TargetName=`"b`" Property=`"Background`" Value=`"$($c.Sel)`"/><Setter TargetName=`"edge`" Property=`"Visibility`" Value=`"Visible`"/>")) { throw "$sk lost its chosen-row fill" }
            if ($x -match 'MenuMark') { throw "$sk has a mark" }
        }
        $r = Get-ClipTheme 'controlroom'; if (-not $r.Room) { throw 'controlroom is not the Control room look' }
        $x = Get-ClipThemeXaml $r; $nav = $x.Substring($x.IndexOf('x:Key="MenuNav"')); $nav = $nav.Substring(0, $nav.IndexOf('</Style>'))
        if ($nav -match 'x:Name="edge"|TargetName="edge"') { throw 'the Control room row still draws an edge of its own' }
        if ($nav -notmatch 'IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="Transparent"/>') { throw 'the Control room row still fills itself' }
    } finally { if ($null -eq $msOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $msOldLight } }
    if ($msHome -notmatch '\$menuMarkXaml = ''''; if \(\$c\.Room\) \{ \$menuMarkXaml = ') { throw 'the mark is not drawn for Control room only' }
    if ($msHome -notmatch 'Opacity="\$menuFillOp" IsHitTestVisible="False"/>\$menuMarkXaml') { throw 'the mark is not in the menu block' }
    if ($msTheme -notmatch '(?s)if \(\$c\.Room\) \{      # Control room: the page he is on is marked by ONE element') { throw 'the row style change is not Control room only' }
}
Check 'the mark is wired in: placed on every page shown, on load, and on every change of the menu''s size; all colours are the theme''s (gold edge 2 wide, the row fill), no glow' {
    if ($msHome -notmatch 'Set-RoomLook \$name; Set-MenuReach; Move-MenuMark') { throw 'Show-Page does not move the mark' }
    if ($msHome -notmatch '\$win\.Add_Loaded\(\{ Move-MenuMark -Still;') { throw 'the mark is not placed on load' }
    if ($msHome -notmatch 'Add_SizeChanged\(\{ Move-MenuMark -Still \}\)') { throw 'the mark is not glued to its row on a resize' }
    $m = [regex]::Match($msHome, '\$menuMarkXaml = ''<Grid x:Name="MenuMark"[^\r\n]*'); if (-not $m.Success) { throw 'no mark xaml' }
    if ($m.Value -match '#[0-9A-Fa-f]{6,8}|Gradient|DropShadow|BlurEffect|Opacity') { throw 'the mark types a colour of its own or has a glow' }
    if ($m.Value -notmatch 'Width="2"') { throw 'the edge is not 2 wide' }
    if ($m.Value -notmatch '\$c\.Sel' -or $m.Value -notmatch '\$c\.Accent') { throw 'the mark does not take the theme''s fill and accent' }
}
if ($null -eq $msOldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $msOldSkin }
