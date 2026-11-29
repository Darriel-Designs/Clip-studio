# The look picker: which look Clip Studio wears (his word W-0578, "make the different skins to choose from when opening").
# Two places show the same cards: a small window when Clip Studio opens (Clip-Home.ps1), and "Look" in Settings (Clip-Settings.glass.ps1).
#   skin     in settings.json   the look chosen (Theme.ps1 reads this very key before the first page is drawn: no flash of the wrong look)
#   askSkin  in settings.json   false when "Don't ask me when opening" is ticked; missing or true means ask
# Dot-source Common.ps1 and Theme.ps1 first. ASCII-only source; glyphs are character codes.

# The looks that are offered, in this order. (Theme.ps1 also knows ocean and volt: they stay valid if settings.json names them, they are just not offered.)
$script:SkinList = @(
    @{ Name = 'controlroom'; Label = 'Control room' },
    @{ Name = 'studio';      Label = 'Studio' },
    @{ Name = 'violet';      Label = 'Violet' },
    @{ Name = 'violetgold';  Label = 'Violet and gold' },
    @{ Name = 'violetpeach'; Label = 'Violet and peach' },
    @{ Name = 'forest';      Label = 'Forest' }
)

function Get-SkinNames { return @($script:SkinList | ForEach-Object { $_.Name }) }

# The look saved in settings.json. Missing, empty or a name that is no look gives the default look (Control room, from round G2).
function Get-SkinPick([string]$File = $script:SettingsFile) {
    $s = ''
    try {
        if ($File -and (Test-Path $File)) { $j = Get-Content $File -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.skin) { $s = ([string]$j.skin).Trim().ToLower() } }
    } catch { Add-SilentError $_; $s = '' }
    if (-not $s -or -not $script:ClipSkins.ContainsKey($s)) { $s = $script:ClipDefaultSkin }
    return $s
}

# Does Clip Studio ask when it opens? Yes unless askSkin is false in settings.json.
function Get-SkinAsk([string]$File = $script:SettingsFile) {
    $ask = $true
    try {
        if ($File -and (Test-Path $File)) { $j = Get-Content $File -Raw -Encoding UTF8 | ConvertFrom-Json; if ($null -ne $j.askSkin -and ([string]$j.askSkin).Trim().ToLower() -in 'false', '0', 'no') { $ask = $false } }
    } catch { Add-SilentError $_; $ask = $true }
    return $ask
}

# The side menu of Clip Studio folds to a strip of icons or opens to icons and names, and keeps the way he left it: key "menu" in the same settings.json,
# 'open' or 'folded'. Missing, empty or anything else gives folded (the thin strip, the page with the most room).
function Get-MenuFold([string]$File = $script:SettingsFile) {
    $m = 'folded'
    try {
        if ($File -and (Test-Path $File)) { $j = Get-Content $File -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.menu -and ([string]$j.menu).Trim().ToLower() -eq 'open') { $m = 'open' } }
    } catch { Add-SilentError $_; $m = 'folded' }
    return $m
}
# Whether he has ever chosen the fold: the "menu" key holds open or folded. Get-MenuFold answers 'folded' for a missing key too, so the web page asks this to tell a menu nobody set (it opens
# on the first start ever) from one he folded himself (L1, 11-29).
function Test-MenuFoldSaved([string]$File = $script:SettingsFile) {
    try {
        if ($File -and (Test-Path $File)) { $j = Get-Content $File -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.menu -and ([string]$j.menu).Trim().ToLower() -in 'open', 'folded') { return $true } }
    } catch { Add-SilentError $_ }
    return $false
}
# Saves the menu's state the way Save-SkinChoice saves the look: through Save-ClipSettings, keeping every other key as it is. Anything but open or folded is refused ($false).
function Save-MenuFold([string]$State) {
    $State = $State.Trim().ToLower(); if ($State -notin 'open', 'folded') { return $false }
    $o = [ordered]@{}
    $j = $null; try { if (Test-Path $script:SettingsFile) { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } } catch { Add-SilentError $_ }
    if ($j) { foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } } else { foreach ($p in (Get-ClipSettings).PSObject.Properties) { $o[$p.Name] = $p.Value } }
    $o['menu'] = $State
    Save-ClipSettings $o
    return $true
}

# --- the web pages' own choices beside the look (L5, 11-29): the font set (W-0592) and the accent (W-0565) ---
# Each is a key in the same settings.json: fontSet and accent. The Windows app ignores both; the web pages wear them (Web\ui\look.js sets three attributes on <html>, ui.css has a block for each).
# FONT SETS: his three sets from the take-3 sheet (W-0592; the six files were fetched with his yes, W-0708, and are in Fonts\ with their licences), and the set the app was drawn in, which stays the default.
# The picker names a set 'Control room type' (the default) or 'Set A', 'Set B', 'Set C' (his sheet's letters), with ONE line under it: its two fonts (AMBER 11:57 am). The keys are plain words. Face is the sans of the set, Mono its mono. 'Archivo Wide' is
# the variable Archivo font at the wide end of its width axis (font-stretch), not a separate family.
#   a          Barlow Condensed and JetBrains Mono: the approved picture's font A                    (the default)
#   archivo    Archivo Wide and IBM Plex Mono          (take 3, set A)
#   bricolage  Bricolage Grotesque and DM Mono         (take 3, set B)
#   schibsted  Schibsted Grotesk and Fragment Mono     (take 3, set C)
$script:FontSetList = @(
    @{ Name = 'a'; Label = 'Control room type'; Words = 'Barlow Condensed, JetBrains Mono'; Foot = ''; Face = 'Barlow Condensed'; Mono = 'JetBrains Mono' },
    @{ Name = 'archivo'; Label = 'Set A'; Words = 'Archivo Wide, IBM Plex Mono'; Foot = 'set A'; Face = 'Archivo'; Mono = 'IBM Plex Mono' },
    @{ Name = 'bricolage'; Label = 'Set B'; Words = 'Bricolage Grotesque, DM Mono'; Foot = 'set B'; Face = 'Bricolage Grotesque'; Mono = 'DM Mono' },
    @{ Name = 'schibsted'; Label = 'Set C'; Words = 'Schibsted Grotesk, Fragment Mono'; Foot = 'set C'; Face = 'Schibsted Grotesk'; Mono = 'Fragment Mono' }
)
$script:ClipDefaultFontSet = 'a'
# ACCENTS: the colour sets of his reel sheet as swaps on whatever look is worn. Accent = the selected thing and the song; Main = the one main button. The first four are Theme.ps1's own
# values for the looks of the same name; cherry and galactic are the sheet's (palette-options-v2-2026-11-28.png: rose FC395A with yellow F4EB06; true blue 2C83EE with magenta EF1F8E).
# 'own' swaps nothing: the look's own colours. ui.css has one html[data-accent=...] block per name here (Web-Theme-Tests compares them).
$script:AccentList = @(
    @{ Name = 'own';         Label = 'The look''s own';  Accent = ''; Main = '' },
    @{ Name = 'violet';      Label = 'Violet';           Accent = '#6D4AFF'; Main = '#6D4AFF' },
    @{ Name = 'violetgold';  Label = 'Violet and gold';  Accent = '#7856FD'; Main = '#F4B93C' },
    @{ Name = 'violetpeach'; Label = 'Violet and peach'; Accent = '#7856FD'; Main = '#FEB19D' },
    @{ Name = 'forest';      Label = 'Forest';           Accent = '#00C987'; Main = '#FFFFFF' },
    @{ Name = 'cherry';      Label = 'Cherry';           Accent = '#FC395A'; Main = '#F4EB06' },
    @{ Name = 'galactic';    Label = 'Galactic';         Accent = '#2C83EE'; Main = '#EF1F8E' }
)
$script:ClipDefaultAccent = 'own'
function Get-FontSetNames { return @($script:FontSetList | ForEach-Object { $_.Name }) }
function Get-AccentNames { return @($script:AccentList | ForEach-Object { $_.Name }) }
function Get-SettingChoice([string]$Key, [string[]]$Valid, [string]$Default, [string]$File = $script:SettingsFile) {
    $v = ''
    try {
        if ($File -and (Test-Path $File)) { $j = Get-Content $File -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.$Key) { $v = ([string]$j.$Key).Trim().ToLower() } }
    } catch { Add-SilentError $_; $v = '' }
    if ($Valid -cnotcontains $v) { $v = $Default }
    return $v
}
# The font set saved in settings.json ('a' when missing, empty or no set) and the accent ('own' likewise).
function Get-FontSetPick([string]$File = $script:SettingsFile) { return (Get-SettingChoice 'fontSet' (Get-FontSetNames) $script:ClipDefaultFontSet $File) }
function Get-AccentPick([string]$File = $script:SettingsFile) { return (Get-SettingChoice 'accent' (Get-AccentNames) $script:ClipDefaultAccent $File) }

# Saves the pick and/or the "ask" answer through Save-ClipSettings (Save-TextSafe), keeping every other key as it is.
# -Skin '' leaves the look alone; -Ask $null leaves the question alone; -FontSet '' and -Accent '' leave those alone (the web pages' two choices, keys fontSet and accent).
# A name that is no look, font set or accent is refused ($false) and nothing is written.
function Save-SkinChoice([string]$Skin = '', $Ask = $null, [string]$FontSet = '', [string]$Accent = '') {
    if ($Skin) { $Skin = $Skin.Trim().ToLower(); if (-not $script:ClipSkins.ContainsKey($Skin)) { return $false } }
    if ($FontSet) { $FontSet = $FontSet.Trim().ToLower(); if ((Get-FontSetNames) -cnotcontains $FontSet) { return $false } }
    if ($Accent) { $Accent = $Accent.Trim().ToLower(); if ((Get-AccentNames) -cnotcontains $Accent) { return $false } }
    $o = [ordered]@{}
    $j = $null; try { if (Test-Path $script:SettingsFile) { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } } catch { Add-SilentError $_ }
    if ($j) { foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } } else { foreach ($p in (Get-ClipSettings).PSObject.Properties) { $o[$p.Name] = $p.Value } }
    if ($Skin) { $o['skin'] = $Skin }
    if ($null -ne $Ask) { $o['askSkin'] = [bool]$Ask }
    if ($FontSet) { $o['fontSet'] = $FontSet }
    if ($Accent) { $o['accent'] = $Accent }
    Save-ClipSettings $o
    return $true
}

# Should the picker open now? Never under a picture or a test (-Preview, CLIPSTUDIO_SKIN set), never right after a restart that was the choice itself, never when ticked off.
function Test-SkinPickerWanted([bool]$Preview, [bool]$Skip, [string]$EnvSkin, [bool]$Ask) {
    if ($Preview -or $Skip -or $EnvSkin -or -not $Ask) { return $false }
    return $true
}

# What a key does in the picker. Enter opens in the look that is selected (and keeps the tick); Esc keeps the last pick and saves nothing; any other key does nothing here.
function Get-SkinKeyResult([string]$Key, [string]$Selected, [bool]$DontAsk) {
    if ($Key -in 'Return', 'Enter') { return @{ Action = 'open'; Skin = $Selected; Ask = (-not $DontAsk) } }
    if ($Key -eq 'Escape') { return @{ Action = 'keep' } }
    return $null
}

# Carries out what the picker answered. Returns the look now in force.
function Save-SkinPickerResult($r) {
    if ($r -and $r.Action -eq 'open') { [void](Save-SkinChoice $r.Skin $r.Ask) }
    return (Get-SkinPick)
}

# --- the cards ---
# The Control room mini: a near-black page, a thin glass strip on the left with a gold edge on the page he is on, hairlines instead of cards, a gold song bar and one gold button.
function Get-SkinMiniRoomXaml($t) {
    $x = New-Object Text.StringBuilder
    function Rc($l, $tp, $w, $h, $fill, $edge = '') { $e = $(if ($edge) { " Stroke=`"$edge`" StrokeThickness=`"1`"" } else { '' }); return "<Rectangle Canvas.Left=`"$l`" Canvas.Top=`"$tp`" Width=`"$w`" Height=`"$h`" Fill=`"$fill`"$e/>" }
    [void]$x.AppendLine((Rc 0 0 200 124 $t.Bottom $t.Hair))
    [void]$x.AppendLine((Rc 1 1 30 122 $t.Glass)); [void]$x.AppendLine((Rc 31 1 1 122 $t.Hair))
    [void]$x.AppendLine((Rc 1 12 2 14 $t.Accent)); [void]$x.AppendLine((Rc 9 16 14 5 $t.Accent))
    foreach ($y in 34, 48, 62) { [void]$x.AppendLine((Rc 9 $y 14 3 $t.Faint)) }
    [void]$x.AppendLine((Rc 42 10 44 5 $t.Text)); [void]$x.AppendLine((Rc 42 19 30 3 $t.Sub))
    [void]$x.AppendLine((Rc 42 32 90 1 $t.Hair))
    foreach ($y in 40, 54, 68) { [void]$x.AppendLine((Rc 42 $y 60 3 $t.Text)); [void]$x.AppendLine((Rc 150 $y 12 3 $t.Sub)); [void]$x.AppendLine((Rc 42 ($y + 8) 120 1 $t.Hair)) }
    [void]$x.AppendLine((Rc 140 10 52 22 $t.Field $t.Hair)); [void]$x.AppendLine((Rc 146 17 24 8 $t.Text)); [void]$x.AppendLine((Rc 176 14 10 5 $t.On))
    [void]$x.AppendLine((Rc 42 88 138 12 $t.Accent)); [void]$x.AppendLine((Rc 100 90 20 8 $t.Group)); [void]$x.AppendLine((Rc 128 88 24 12 $t.SegOn))
    [void]$x.AppendLine((Rc 42 104 138 1 $t.Hair))
    [void]$x.AppendLine((Rc 150 108 42 10 $t.Main)); [void]$x.AppendLine((Rc 156 111 22 4 $t.MainText))
    return $x.ToString()
}
function Get-SkinMiniXaml($t) {
    if ($t.Room) { return (Get-SkinMiniRoomXaml $t) }
    $f = [bool]$t.Forest
    $rWin = $(if ($f) { 6 } else { 10 }); $rPan = $(if ($f) { 3 } else { 6 }); $rBtn = $(if ($f) { 3 } else { 8 }); $rLogo = $(if ($f) { 3 } else { 5 }); $rTab = $(if ($f) { 3 } else { 5 })
    $x = New-Object Text.StringBuilder
    function B($l, $tp, $w, $h, $fill, $rad, $edge = '', $op = 1) {
        $e = $(if ($edge) { " BorderBrush=`"$edge`" BorderThickness=`"1`"" } else { '' }); $o = $(if ($op -ne 1) { " Opacity=`"$op`"" } else { '' })
        return "<Border Canvas.Left=`"$l`" Canvas.Top=`"$tp`" Width=`"$w`" Height=`"$h`" CornerRadius=`"$rad`" Background=`"$fill`"$e$o/>"
    }
    function Dot($l, $tp, $d, $fill) { return "<Ellipse Canvas.Left=`"$l`" Canvas.Top=`"$tp`" Width=`"$d`" Height=`"$d`" Fill=`"$fill`"/>" }
    # the window: its page colour, one hairline rim
    [void]$x.AppendLine("<Border Width=`"200`" Height=`"124`" CornerRadius=`"$rWin`" BorderBrush=`"$($t.Hair)`" BorderThickness=`"1`"><Border.Background><LinearGradientBrush StartPoint=`"0,0`" EndPoint=`"0,1`"><GradientStop Color=`"$($t.Top)`" Offset=`"0`"/><GradientStop Color=`"$($t.Bottom)`" Offset=`"1`"/></LinearGradientBrush></Border.Background></Border>")
    if ($f) { [void]$x.AppendLine("<Ellipse Canvas.Left=`"40`" Canvas.Top=`"30`" Width=`"120`" Height=`"70`"><Ellipse.Fill><RadialGradientBrush><GradientStop Color=`"#553CBF7A`" Offset=`"0`"/><GradientStop Color=`"#003CBF7A`" Offset=`"1`"/></RadialGradientBrush></Ellipse.Fill></Ellipse>") }
    # the header: logo tile, wordmark, the tab bar, two round buttons
    [void]$x.AppendLine((B 12 10 15 15 $t.On $rLogo)); [void]$x.AppendLine((B 17 14 5 7 $t.OnText 2))
    [void]$x.AppendLine((B 31 13 32 4 $t.Text 2 '' 0.85)); [void]$x.AppendLine((B 31 20 20 3 $t.Sub 1.5))
    [void]$x.AppendLine((B 70 8 92 19 $t.Track 7))
    if ($f) { [void]$x.AppendLine((B 78 23 16 2 $t.Accent 1)) } else { [void]$x.AppendLine((B 74 11 24 13 $t.SegOn $rTab)) }
    $tabs = 80, 102, 124, 146
    for ($i = 0; $i -lt 4; $i++) { $fill = $(if ($i -eq 0) { $(if ($f) { $t.Accent } else { $t.Text }) } else { $t.Sub }); [void]$x.AppendLine((B $tabs[$i] 16 12 3 $fill 1.5)) }
    [void]$x.AppendLine((Dot 168 10 12 $t.Sec)); [void]$x.AppendLine((Dot 182 10 12 $t.Sec))
    # three panels
    foreach ($px in 10, 71, 132) { [void]$x.AppendLine((B $px 36 58 58 $t.Group $rPan $t.Hair)) }
    [void]$x.AppendLine((B 17 43 26 3 $t.Sub 1.5)); [void]$x.AppendLine((B 17 50 38 2.5 $t.Faint 1.2 '' 0.8)); [void]$x.AppendLine((B 17 56 28 2.5 $t.Faint 1.2 '' 0.8))
    [void]$x.AppendLine((B 17 67 20 10 $t.On 5)); [void]$x.AppendLine((Dot 28 68.5 7 $t.OnText))
    [void]$x.AppendLine((B 17 80 20 10 $t.SwitchOff 5)); [void]$x.AppendLine((Dot 18.5 81.5 7 '#FFFFFFFF'))
    [void]$x.AppendLine((B 78 43 26 3 $t.Sub 1.5)); [void]$x.AppendLine((B 78 52 44 5 $t.Track 2.5)); [void]$x.AppendLine((B 78 52 28 5 $t.Accent 2.5))
    [void]$x.AppendLine((Dot 78 64 7 $t.Good)); [void]$x.AppendLine((B 89 65.5 30 3 $t.Faint 1.5 '' 0.8))
    [void]$x.AppendLine((Dot 78 76 7 $t.Warn)); [void]$x.AppendLine((B 89 77.5 24 3 $t.Faint 1.5 '' 0.8)); [void]$x.AppendLine((B 78 87 20 2.5 $t.Faint 1.2 '' 0.5))
    [void]$x.AppendLine((B 139 43 26 3 $t.Sub 1.5))
    foreach ($ry in 52, 65, 78) { [void]$x.AppendLine((B 139 $ry 16 11 $t.Sec 2.5 $t.SecBorder)); [void]$x.AppendLine((B 159 ($ry + 1.5) 22 3 $t.Text 1.5 '' 0.8)); [void]$x.AppendLine((B 159 ($ry + 7) 15 2.5 $t.Faint 1.2 '' 0.7)) }
    # the buttons: one quiet, one main
    [void]$x.AppendLine((B 10 101 46 16 $t.Sec $rBtn $t.SecBorder)); [void]$x.AppendLine((B 21 107 24 3 $t.Text 1.5 '' 0.75))
    [void]$x.AppendLine((B 126 101 64 16 $t.Main $rBtn)); [void]$x.AppendLine((B 140 107 32 3 $t.MainText 1.5))
    return $x.ToString()
}

# One card: a live mini of Home in that look, its name under it, and a ring when it is the one selected. $Tagline is a short line under the name ("In use now").
function New-SkinCardXaml([string]$Name, [string]$Label, [string]$Tagline, $host_, [int]$MiniWidth, [string]$Margin, [int]$LabelSize = 14) {
    $t = Get-ClipTheme $Name
    $mh = [int][Math]::Round($MiniWidth * 124 / 200)
    $mini = Get-SkinMiniXaml $t
    return @"
<RadioButton xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" GroupName="skinpick" Tag="$Name" Margin="$Margin" Cursor="Hand" FocusVisualStyle="{x:Null}" AutomationProperties.Name="$Label" ToolTip="$Label">
  <RadioButton.Template><ControlTemplate TargetType="RadioButton">
    <Border x:Name="card" CornerRadius="$(if ($host_.Room) { 2 } else { 14 })" Padding="8" Background="Transparent" BorderBrush="Transparent" BorderThickness="2">
      <StackPanel>
        <Viewbox Width="$MiniWidth" Height="$mh" Stretch="Uniform"><Canvas Width="200" Height="124" ClipToBounds="True">$mini</Canvas></Viewbox>
        <TextBlock Text="$Label" FontSize="$LabelSize" FontWeight="SemiBold" Foreground="$($host_.Text)" Margin="2,8,0,0" TextWrapping="Wrap" Width="$MiniWidth" HorizontalAlignment="Left"/>
        <TextBlock Text="$Tagline" FontSize="12" Foreground="$($host_.Sub)" Margin="2,1,0,0" TextWrapping="NoWrap" Visibility="$(if ($Tagline) { 'Visible' } else { 'Collapsed' })"/>
      </StackPanel>
    </Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="card" Property="Background" Value="$($host_.Track)"/></Trigger>
      <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="card" Property="BorderBrush" Value="$($host_.Hair)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="card" Property="BorderBrush" Value="$($host_.Focus)"/><Setter TargetName="card" Property="Background" Value="$(Get-ClipSelFill $host_)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></RadioButton.Template>
</RadioButton>
"@
}

# All the cards, as a panel. $PerRow cards to a row, rows centred. $Current is the look in use now, $Selected the one ringed. Returns @{ Panel; Cards }.
function New-SkinCards($host_, [string]$Current, [string]$Selected, [int]$MiniWidth, [int]$PerRow, [string]$CurrentWords = 'In use now', [int]$LabelSize = 14) {
    $rows = New-Object Windows.Controls.StackPanel; $cards = @()
    $row = $null; $n = 0
    foreach ($s in $script:SkinList) {
        if ($n % $PerRow -eq 0) { $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Center'; [void]$rows.Children.Add($row) }
        $words = $(if ($s.Name -eq $Current) { $CurrentWords } else { '' })
        $card = [Windows.Markup.XamlReader]::Parse((New-SkinCardXaml $s.Name $s.Label $words $host_ $MiniWidth '2' $LabelSize))
        if ($s.Name -eq $Selected) { $card.IsChecked = $true }
        [void]$row.Children.Add($card); $cards += $card; $n++
    }
    return @{ Panel = $rows; Cards = $cards }
}

function Get-SkinPickerSelected { $r = $script:SkinPickCards | Where-Object { $_.IsChecked } | Select-Object -First 1; if ($r) { return [string]$r.Tag }; return [string]$script:SkinPickLast }
function Close-SkinPicker($answer) { $script:SkinPickWin.Tag = $answer; $script:SkinPickWin.Close() }

# The window that opens with Clip Studio. Never shown by this function: the caller shows it (ShowDialog) or draws it to a picture.
# $win.Tag is set to the answer (see Get-SkinKeyResult) when it closes; it stays $null if it was closed some other way (counts as Esc).
function New-SkinPickerWindow($c, [string]$Last, [bool]$DontAsk) {
    $xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip Studio" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" Topmost="True" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="16">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="44" ShadowDepth="14" Direction="270" Opacity="$(if ($c.Calm) { '0' } else { '0.5' })" Color="#000000"/></Border.Effect>
    </Border>
    <Border CornerRadius="16" BorderThickness="1.2" IsHitTestVisible="False" BorderBrush="$($c.Rim1)"/>
    <StackPanel Margin="28,24,28,24" Width="690">
      <TextBlock Text="Pick a look" Style="{StaticResource Title}"/>
      <TextBlock Text="Choose how Clip Studio looks. You can change it any time in Settings." Style="{StaticResource Sub}" Margin="0,4,0,16"/>
      <ContentControl x:Name="Cards"/>
      <Border Style="{StaticResource Hair}" Margin="0,16,0,12"/>
      <Grid>
        <CheckBox x:Name="DontAsk" Style="{StaticResource Sw}" HorizontalAlignment="Left" VerticalAlignment="Center" ToolTip="Clip Studio then opens in the look you picked, without asking. The picker is always in Settings."><TextBlock Text="Don't ask me when opening"/></CheckBox>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock Text="Enter opens it. Esc keeps your last look." Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,16,0"/>
          <Button x:Name="OpenButton" Tag="&#xE768;" Style="{StaticResource Blue}" Content="Open Clip Studio" Width="180"/>
        </StackPanel>
      </Grid>
    </StackPanel>
  </Grid>
</Window>
"@
    $win = $global:ClipXaml.Parse($xaml)
    $set = New-SkinCards $c $Last $Last 200 3 'Your last look'
    $win.FindName('Cards').Content = $set.Panel
    $win.FindName('DontAsk').IsChecked = $DontAsk
    $win.Tag = $null
    # the handlers read these (script scope, so a handler run later still finds them)
    $script:SkinPickWin = $win; $script:SkinPickCards = $set.Cards; $script:SkinPickLast = $Last
    # one click on a look opens the app in it (mouse only: the arrow keys move the ring without opening anything)
    foreach ($card in $set.Cards) { $card.Add_PreviewMouseLeftButtonUp({ param($s, $e) Close-SkinPicker (Get-SkinKeyResult 'Enter' ([string]$s.Tag) ([bool]$script:SkinPickWin.FindName('DontAsk').IsChecked)) }) }
    $win.FindName('OpenButton').Add_Click({ Close-SkinPicker (Get-SkinKeyResult 'Enter' (Get-SkinPickerSelected) ([bool]$script:SkinPickWin.FindName('DontAsk').IsChecked)) })
    $win.Add_PreviewKeyDown({ param($s, $e)
        $r = Get-SkinKeyResult ([string]$e.Key) (Get-SkinPickerSelected) ([bool]$script:SkinPickWin.FindName('DontAsk').IsChecked)
        if ($r) { $e.Handled = $true; Close-SkinPicker $r }
    })
    $win.FindName('Root').Add_MouseLeftButtonDown({ param($s, $e) if ($e.OriginalSource -is [Windows.Controls.Border] -or $e.OriginalSource -is [Windows.Controls.Grid] -or $e.OriginalSource -is [Windows.Controls.TextBlock]) { try { $script:SkinPickWin.DragMove() } catch { Add-SilentError $_ } } })
    $win.Add_Loaded({ $script:SkinPickWin.Activate() | Out-Null; $sel = $script:SkinPickCards | Where-Object { $_.IsChecked } | Select-Object -First 1; if ($sel) { [void]$sel.Focus() } })
    return $win
}

# Shows the picker and saves the answer. Returns the look to open in. Any trouble: say so in errors.log and open in the last pick (the picker never stands between him and the app).
function Invoke-SkinPicker($c) {
    try {
        $last = Get-SkinPick; $win = New-SkinPickerWindow $c $last (-not (Get-SkinAsk))
        [void]$win.ShowDialog()
        return (Save-SkinPickerResult $win.Tag)
    } catch { Add-SilentError $_; return (Get-SkinPick) }
}

# Draws a window or panel to a picture (the same way the page pictures are made).
function Save-SkinPicture($root, [string]$File, [string]$Under = '#FF08080A') {
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen(); $rect = [Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)
    $dc.DrawRectangle((New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($Under))), $null, $rect)
    $dc.DrawRectangle((New-Object Windows.Media.VisualBrush $root), $null, $rect); $dc.Close()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($File); try { $enc.Save($fs) } finally { $fs.Close() }
}
