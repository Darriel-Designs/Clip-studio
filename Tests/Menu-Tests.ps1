# The folding glass side menu (round G1 of the Control room rebuild, 11-28): the top row of tabs became one menu on the left, in every look.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up: pictures are drawn by Clip-Home.ps1 -Preview (no window of the app opens), the settings are temp files, and the one window built
# (to time the fold) is a stand-in of its own, far off screen. ASCII-only source.
Write-Output 'Side menu:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }
. (Join-Path $root 'Skin-Picker.ps1'); . (Join-Path $root 'Side-Menu.ps1')

$mnDir = Join-Path (Get-ClipTempDir) ('clipstudio-menu-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $mnDir | Out-Null
$mnOldFile = $script:SettingsFile; $mnOldSkin = $env:CLIPSTUDIO_SKIN; $mnOldLight = $env:CLIPSTUDIO_LIGHT
$mnHome = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
$mnTags = 'preview', 'home', 'review', 'stages', 'records', 'post', 'brand', 'socials', 'resolve', 'settings'
$mnNames = 'NavPreview', 'NavHome', 'NavReview', 'NavStages', 'NavRecords', 'NavPost', 'NavBrand', 'NavSocials', 'NavResolve', 'NavSettings'
$mnLooks = 'studio', 'violet', 'violetgold', 'violetpeach', 'forest'
function Use-MenuSettings([string]$json) { $f = Join-Path $mnDir ([Guid]::NewGuid().ToString('N') + '.json'); if ($null -ne $json) { [IO.File]::WriteAllText($f, $json) }; $script:SettingsFile = $f; return $f }
function Get-HomePicture([string]$skin, [string]$page, [string]$menu) {
    $png = Join-Path $mnDir ("$skin-$page-$menu.png"); if (Test-Path $png) { Remove-Item $png -Force }
    $env:CLIPSTUDIO_SKIN = $skin; $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'      # a PC with no settings.json yet writes a harmless line to stderr: not a failure
    try { $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Home.ps1') -Preview $png -Page $page -PreviewMenu $menu 2>&1 | Out-String } finally { $ErrorActionPreference = $eap; if ($null -eq $mnOldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $mnOldSkin } }
    return [pscustomobject]@{ Png = $png; Out = $out }
}

Check 'the menu holds ten pages, Preview first and then today''s nine in order (Home is shown as Recordings), each with its own name, its own Tag and its click handler' {
    $order = @([regex]::Matches($mnHome, '<RadioButton x:Name="(Nav\w+)" GroupName="nav" Tag="(\w+)"') | ForEach-Object { $_.Groups[1].Value + ':' + $_.Groups[2].Value })
    Equal ($order -join ',') ((0..9 | ForEach-Object { $mnNames[$_] + ':' + $mnTags[$_] }) -join ',')
    if ($mnHome -notmatch '\$navNames = ''NavPreview'', ''NavHome'', ''NavReview'', ''NavStages'', ''NavRecords'', ''NavPost'', ''NavBrand'', ''NavSocials'', ''NavResolve'', ''NavSettings''') { throw 'the list of pages changed' }
    if ($mnHome -notmatch 'foreach \(\$n in \$navNames\) \{ \(N \$n\)\.Add_Click\(\{ param\(\$src, \$e\) \$t = \[string\]\$src\.Tag; if \(\$t -eq ''records''\) \{ \$t = Get-LibraryView \}; Show-Page \$t \}\) \}') { throw 'a click on a menu button no longer opens its page' }
    $pf = ($mnHome -split "`r?`n" | Where-Object { $_ -match '^\$pageFiles = ' } | Select-Object -First 1)
    foreach ($t in $mnTags) { if ($t -ne 'home' -and $pf -notmatch "\b$t = '[^']+\.ps1'") { throw "the $t page has no file to open" } }
    foreach ($n in $mnNames) { $i = $mnHome.IndexOf("x:Name=`"$n`""); $j = $mnHome.IndexOf('x:Name="SideMenu"'); if ($i -lt $j) { throw "$n is not inside the side menu" } }
}
Check 'every page is reachable from the menu: Clip-Home draws each one by the Tag of its menu button' {
    foreach ($t in $mnTags) {
        $r = Get-HomePicture 'studio' $t 'folded'
        if (-not (Test-Path $r.Png) -or (Get-Item $r.Png).Length -lt 20000) { throw "no picture of the $t page: $($r.Out)" }
        if ($t -ne 'home' -and $r.Out -notmatch "page shown: $t;") { throw "the $t page was not shown: $($r.Out)" }
    }
}
Check 'the old row of tabs is gone: nothing in the header row, and the menu is the only home of the ten buttons' {
    $h0 = $mnHome.IndexOf('x:Name="HeaderRow"'); $h1 = $mnHome.IndexOf('x:Name="LibSwitch"'); $head = $mnHome.Substring($h0, $h1 - $h0)
    if ($head -match 'GroupName="nav"|CornerRadius="13"') { throw 'a tab is still in the header row' }
    Equal ([regex]::Matches($mnHome, 'GroupName="nav"').Count) 10
}
Check 'the menu is in every look: its style is in the theme, and every look draws a picture of the page with the menu folded and open' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        foreach ($s in ($mnLooks + 'ocean', 'volt')) { $x = Get-ClipThemeXaml (Get-ClipTheme $s); if ($x -notmatch 'x:Key="MenuNav"' -or $x -notmatch 'x:Key="MenuBtn"') { throw "$s has no menu style" } }
        foreach ($s in $mnLooks) { foreach ($m in 'folded', 'open') { $r = Get-HomePicture $s 'home' $m; if (-not (Test-Path $r.Png) -or (Get-Item $r.Png).Length -lt 20000) { throw "$s ($m) drew no picture: $($r.Out)" } } }
    } finally { if ($null -eq $mnOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $mnOldLight } }
}
Check 'the menu is folded about 56 wide and open about 200 wide, and a button is never smaller than 44 by 44' {
    Equal (Get-MenuWidth $false) 56; Equal (Get-MenuWidth $true) 200
    $x = Get-ClipThemeXaml (Get-ClipTheme 'studio'); $s = $x.Substring($x.IndexOf('x:Key="MenuNav"')); $s = $s.Substring(0, $s.IndexOf('</Style>'))
    if ($s -notmatch 'Property="MinHeight" Value="44"') { throw 'a menu button can be shorter than 44' }
    if ($mnHome -notmatch '<ColumnDefinition Width="54"/>') { throw 'the icon column is not 54 (56 less the hairline)' }
}
Check 'colours: the menu takes every colour from Theme.ps1 values, in every look (the page marked by an edge in the accent on the look''s selected tone, no gradient, no glow)' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        foreach ($sk in $mnLooks) {
            $c = Get-ClipTheme $sk; $x = Get-ClipThemeXaml $c
            foreach ($key in 'MenuNav', 'MenuBtn') {
                $st = $x.Substring($x.IndexOf("x:Key=`"$key`"")); $st = $st.Substring(0, $st.IndexOf('</Style>'))
                foreach ($m in [regex]::Matches($st, '#[0-9A-Fa-f]{6,8}')) { if (@($c.Values) -notcontains $m.Value) { throw "$sk $key uses $($m.Value), which is not a Theme.ps1 colour" } }
                if ($st -match 'Gradient|DropShadow|BlurEffect') { throw "$sk $key has a gradient or a glow" }
            }
            $nav = $x.Substring($x.IndexOf('x:Key="MenuNav"')); $nav = $nav.Substring(0, $nav.IndexOf('</Style>'))
            if ($nav -notmatch [regex]::Escape("Background=`"$($c.Accent)`"")) { throw "${sk}: the edge is not the accent" }
            if ($nav -notmatch [regex]::Escape("Property=`"Background`" Value=`"$($c.Sel)`"")) { throw "${sk}: the chosen page is not on the look's selected tone" }
        }
    } finally { if ($null -eq $mnOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $mnOldLight } }
    $b0 = $mnHome.IndexOf('x:Name="SideMenu"'); $blk = $mnHome.Substring($b0, $mnHome.IndexOf('</Window>', $b0) - $b0)
    if ($blk -match '#[0-9A-Fa-f]{6,8}|Gradient|DropShadow') { throw 'the menu block types a colour of its own, or has a gradient or a glow' }
    if ($blk -notmatch 'x:Name="MenuFill" Background="\$menuFill"' -or $mnHome -notmatch '\$menuFill = \$\(if \(\$c\.Forest\) \{ ''#EB'' \+ \(\[string\]\$c\.Group\)\.Substring\(3\) \} else \{ \[string\]\$c\.Group \}\)' -or $blk -notmatch 'BorderThickness="1"' -or $blk -notmatch '<BlurEffect Radius="10"') { throw 'the glass is not a see-through theme fill, a one-pixel hairline and a small blur' }
}
Check 'the fold is the one animation of the menu itself: the width, 180 ms, ease in and out, on nothing else (the one other mover is the Control room mark''s own offset, tested in Menu-Slide-Tests.ps1)' {
    $sm = [IO.File]::ReadAllText((Join-Path $root 'Side-Menu.ps1'))
    if (([regex]::Matches($sm, 'BeginAnimation').Count - [regex]::Matches($sm, 'BeginAnimation\(\[Windows\.Media\.TranslateTransform\]::YProperty').Count) -ne 3 -or [regex]::Matches($sm, 'WidthProperty').Count -ne 3) { throw 'something besides the width is animated' }
    if ($sm -notmatch 'CubicEase' -or $sm -notmatch "EasingMode = 'EaseInOut'") { throw 'not ease in and out' }
    if ($script:MenuFoldMs -ge 300) { throw "the fold takes $($script:MenuFoldMs) ms" }
    $b0 = $mnHome.IndexOf('x:Name="SideMenu"'); $blk = $mnHome.Substring($b0, $mnHome.IndexOf('</Window>', $b0) - $b0)
    if ($blk -match 'Storyboard|Animation|EventTrigger') { throw 'the menu block animates something itself' }
    if ($mnHome -match 'SideMenu[^\r\n]*BeginAnimation|MenuFrost[^\r\n]*BeginAnimation') { throw 'Clip-Home animates the menu itself' }
}
Check 'the fold really runs in under 300 ms, both ways, on a stand-in window far off screen, and ends at 200 and at 56' {
    $w = New-Object Windows.Window; $w.WindowStyle = 'None'; $w.ShowInTaskbar = $false; $w.ShowActivated = $false; $w.Left = -32000; $w.Top = -32000; $w.Width = 400; $w.Height = 300; $w.AllowsTransparency = $true; $w.Background = [Windows.Media.Brushes]::Transparent
    $g = New-Object Windows.Controls.Grid; $b = New-Object Windows.Controls.Border; $b.Width = 56; $b.HorizontalAlignment = 'Left'; $b.Background = [Windows.Media.Brushes]::Gray; [void]$g.Children.Add($b); $w.Content = $g
    $times = @()
    try {
        $w.Show()
        foreach ($open in $true, $false) {
            $state = @{ done = $false; ms = 0.0 }; $sw = [Diagnostics.Stopwatch]::StartNew()
            $null = Start-MenuFold $b $null $null $open ({ $state.done = $true; $state.ms = $sw.Elapsed.TotalMilliseconds }.GetNewClosure())
            $frame = New-Object Windows.Threading.DispatcherFrame; $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(20)
            $t.Add_Tick({ if ($state.done -or $sw.ElapsedMilliseconds -gt 3000) { $frame.Continue = $false } }.GetNewClosure()); $t.Start()
            [Windows.Threading.Dispatcher]::PushFrame($frame); $t.Stop()
            if (-not $state.done) { throw "the fold never finished ($open)" }
            $times += [Math]::Round($state.ms)
            Equal $b.Width $(if ($open) { 200 } else { 56 })
        }
    } finally { $w.Close() }
    foreach ($ms in $times) { if ($ms -ge 300) { throw "a fold took $ms ms" } }
    Write-Output "        (fold measured: open $($times[0]) ms, fold $($times[1]) ms)"
}
Check 'folded or open is saved under one key beside the look, read back, and every other setting is kept' {
    try {
        Equal (Get-MenuFold (Use-MenuSettings '{}')) 'folded'
        Equal (Get-MenuFold (Join-Path $mnDir 'there-is-no-such-file.json')) 'folded'
        Equal (Get-MenuFold (Use-MenuSettings '{"menu":"nonsense"}')) 'folded'
        Equal (Get-MenuFold (Use-MenuSettings '{"menu":"OPEN"}')) 'open'
        $f = Use-MenuSettings '{"skin":"forest","captions":false,"cam":{"w":3}}'
        if (-not (Save-MenuFold 'open')) { throw 'open was refused' }
        Equal (Get-MenuFold $f) 'open'; $j = Get-Content $f -Raw | ConvertFrom-Json
        Equal $j.skin 'forest'; Equal $j.captions 'False'; Equal $j.cam.w 3; Equal $j.menu 'open'
        Equal (Get-SkinPick $f) 'forest'
        [void](Save-MenuFold 'folded'); Equal (Get-MenuFold $f) 'folded'; Equal (Get-SkinPick $f) 'forest'
        [void](Save-SkinChoice 'violet' $null); Equal (Get-MenuFold $f) 'folded'; Equal (Get-SkinPick $f) 'violet'
        $before = [IO.File]::ReadAllText($f); Equal (Save-MenuFold 'sideways') 'False'; Equal ([IO.File]::ReadAllText($f)) $before
        Equal (@(Get-ChildItem $mnDir -Filter *.tmp).Count) 0
    } finally { $script:SettingsFile = $mnOldFile }
}
Check 'the window saves the fold only when it is a live window, and a picture draws the menu in the state it is asked for and saves nothing' {
    if ($mnHome -notmatch 'if \(-not \$Preview\) \{ try \{ \[void\]\(Save-MenuFold') { throw 'a picture could save the fold' }
    $sf = Join-Path $root 'settings.json'; $had = Test-Path $sf; $h0 = $(if ($had) { (Get-FileHash $sf).Hash } else { '' })
    [void](Get-HomePicture 'studio' 'home' 'open')
    Equal (Test-Path $sf) $had; if ($had) { Equal (Get-FileHash $sf).Hash $h0 }
    if (-not (Test-Path (Join-Path $mnDir 'studio-home-open.png'))) { throw 'no picture' }
}
Check 'the page does not reflow when the menu opens: the pictures of the folded and the open menu are the same size and the menu is over the page, not beside it' {
    Add-Type -AssemblyName System.Drawing
    foreach ($s in $mnLooks) {
        $f = New-Object Drawing.Bitmap (Join-Path $mnDir "$s-home-folded.png"); $o = New-Object Drawing.Bitmap (Join-Path $mnDir "$s-home-open.png")
        try {
            if ($f.Width -ne $o.Width -or $f.Height -ne $o.Height) { throw "$s changed size when the menu opened" }
            for ($x = 300; $x -lt $f.Width; $x += 11) { for ($y = 0; $y -lt $f.Height; $y += 9) { if ($f.GetPixel($x, $y).ToArgb() -ne $o.GetPixel($x, $y).ToArgb()) { throw "${s}: the page moved or changed at $x,$y when the menu opened" } } }
        } finally { $f.Dispose(); $o.Dispose() }
    }
    if ($mnHome -notmatch 'x:Name="Content" Margin="82,20,26,22"') { throw 'the page lost the folded strip as its left margin' }
}
if (Test-Path $mnDir) { Remove-Item $mnDir -Recurse -Force -ErrorAction SilentlyContinue }
