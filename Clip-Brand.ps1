# Brand: the creator's look for every clip. One place to design the hook cover (the headline on the first frame),
# judged the way a viewer meets it: in the feed on a phone, and on the profile page next to the other videos.
# Saved to brand.json next to the scripts; the clip maker reads it for every clip it makes.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [brand] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

$light = $false
try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { Add-SilentError $_ }
if ($light) {
    $c = @{ Top = '#F9FFFFFF'; Bottom = '#F5EEF0F6'; Text = '#FF1D1D1F'; Sub = '#A61D1D1F'; Group = '#0D000000'; Hair = '#14000000'; Track = '#14000000'; SegOn = '#FFFFFFFF'; Field = '#FFFFFFFF'; FieldBorder = '#1F000000'; Sec = '#12000000'; SecBorder = '#14000000' }
} else {
    $c = @{ Top = '#F43A3A40'; Bottom = '#F419191D'; Text = '#FFFFFFFF'; Sub = '#C4FFFFFF'; Group = '#0FFFFFFF'; Hair = '#14FFFFFF'; Track = '#1AFFFFFF'; SegOn = '#40FFFFFF'; Field = '#38000000'; FieldBorder = '#30FFFFFF'; Sec = '#26FFFFFF'; SecBorder = '#38FFFFFF' }
}
$palette = '#FFFFFF', '#0B0B0D', '#FFE600', '#FF2D2D', '#FF8A00', '#2EE66B', '#19E3FF', '#8B5CFF'

# One labelled row with a segmented choice: $opts is tag=label pairs.
function Get-SegRow([string]$label, [string]$group, [string[]]$opts, [string]$tip = '') {
    $n = 0; $radios = ($opts | ForEach-Object { $tag, $text = $_ -split '=', 2; $n++; "<RadioButton x:Name=`"${group}_$n`" GroupName=`"$group`" Tag=`"$tag`" Content=`"$text`" Style=`"{StaticResource Seg}`"/>" }) -join ''
    return @"
            <Grid Margin="0,0,0,8"$(if ($tip) { " ToolTip=`"$tip`"" })>
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="$label" VerticalAlignment="Center"/>
              <Border Grid.Column="1" CornerRadius="11" Background="$($c.Track)" Padding="3"><UniformGrid Rows="1">$radios</UniformGrid></Border>
            </Grid>
"@
}
function Get-ColourRow([string]$label, [string]$key, [string]$tip) {
    return @"
            <Grid Margin="0,0,0,8" ToolTip="$tip">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="76"/></Grid.ColumnDefinitions>
              <TextBlock Text="$label" VerticalAlignment="Center"/>
              <WrapPanel x:Name="Sw_$key" Grid.Column="1" VerticalAlignment="Center"/>
              <Border Grid.Column="2" CornerRadius="8" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="28">
                <TextBox x:Name="Hex_$key" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="6,0" MaxLength="7" FontSize="12.5" ToolTip="Any colour as a code, for example #FFE600."/>
              </Border>
            </Grid>
"@
}
$fontRadios = ($script:BrandFonts | ForEach-Object { "<RadioButton x:Name=`"font_$($_ -replace '[^A-Za-z0-9]', '')`" GroupName=`"font`" Tag=`"$_`" Style=`"{StaticResource Seg}`"><TextBlock Text=`"$($_ -replace ' Heavy| Black', '')`" FontFamily=`"$_`" FontSize=`"13`"/></RadioButton>" }) -join ''

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Brand" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Head" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="Margin" Value="4,0,0,7"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
    <Style x:Key="Group" TargetType="Border"><Setter Property="CornerRadius" Value="16"/><Setter Property="Background" Value="$($c.Group)"/><Setter Property="Padding" Value="14,12,14,6"/></Style>
    <Style x:Key="Pill" TargetType="Button">
      <Setter Property="Height" Value="38"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$($c.Sec)"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Grid x:Name="g">
          <Border x:Name="b" CornerRadius="19" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="14,0,14,1"/>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.66"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.38"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Blue" TargetType="Button" BasedOn="{StaticResource Pill}">
      <Setter Property="Foreground" Value="White"/><Setter Property="BorderBrush" Value="#FF0A84FF"/><Setter Property="Background" Value="#FF0A84FF"/>
    </Style>
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" CornerRadius="8" Background="Transparent" Padding="6,5"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.SegOn)"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background></Border>
    <Grid x:Name="Page" Width="1130" Margin="26,20,26,22" HorizontalAlignment="Center" VerticalAlignment="Top">
      <Grid.ColumnDefinitions><ColumnDefinition Width="388"/><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

      <StackPanel Grid.Column="0">
        <TextBlock Text="Start from a look" Style="{StaticResource Head}"/>
        <UniformGrid x:Name="Presets" Rows="1" Margin="0,0,0,14"/>

        <TextBlock Text="Colours" Style="{StaticResource Head}"/>
        <Border Style="{StaticResource Group}" Margin="0,0,0,14">
          <StackPanel>
$(Get-ColourRow 'Block' 'block' 'The block behind the words. With the Outline shape this is the edge round the letters.')
$(Get-ColourRow 'Words' 'text' 'The headline itself.')
$(Get-ColourRow 'Highlight' 'highlight' 'The punch words: anything in CAPITALS or between *stars* in a title.')
          </StackPanel>
        </Border>

        <TextBlock Text="Lettering and shape" Style="{StaticResource Head}"/>
        <Border Style="{StaticResource Group}" Margin="0,0,0,14">
          <StackPanel>
            <Border CornerRadius="11" Background="$($c.Track)" Padding="3" Margin="0,0,0,8"><UniformGrid Columns="3">$fontRadios</UniformGrid></Border>
$(Get-SegRow 'Size' 'size' @('M=Medium', 'L=Large', 'XL=Huge'))
$(Get-SegRow 'Letters' 'caps' @('no=As typed', 'yes=ALL CAPS'))
$(Get-SegRow 'Shape' 'shape' @('blocks=Blocks', 'card=Card', 'outline=Outline') 'Blocks: a block behind each line. Card: one card with a coloured edge. Outline: big edged letters with no block.')
$(Get-SegRow 'Corners' 'round' @('0=Square', '26=Soft', '50=Round'))
$(Get-SegRow 'Tilt' 'tilt' @('-3=Left', '0=Straight', '3=Right'))
          </StackPanel>
        </Border>

        <TextBlock Text="Emoji and placement" Style="{StaticResource Head}"/>
        <Border Style="{StaticResource Group}">
          <StackPanel>
$(Get-SegRow 'Emoji' 'emoji' @('sticker=Sticker', 'plain=Plain') 'Sticker: bigger, tilted, richer colour with a dark cartoon edge. Plain: the standard emoji in line with the words.')
$(Get-SegRow 'Sits' 'position' @('top=Top', 'upper=Upper', 'middle=Middle') 'Upper is inside the part of the video your profile page shows. Top gets cut off there.')
$(Get-SegRow 'You' 'camPlace' @('band=Box on top', 'left=Left', 'centre=Middle', 'right=Right') 'Where you go when your camera was recorded on its own (Home, Record my camera on its own): cut out of your green screen and placed over the full picture. Box on top keeps the old camera box. Not shown in the preview.')
$(Get-SegRow 'Your size' 'camSize' @('S=Small', 'M=Medium', 'L=Large'))
$(Get-SegRow 'Appears' 'firstFrame' @('yes=On frame one', 'no=Drops in') 'On frame one: the cover is there on the very first frame, which is the picture your profile page shows. Drops in: it slides in a moment after the video starts, so the page shows the bare video.')
          </StackPanel>
        </Border>
      </StackPanel>

      <StackPanel Grid.Column="2">
        <TextBlock Text="How it looks: in the feed, and on your page" Style="{StaticResource Head}"/>
        <Border CornerRadius="16" Background="#FF0B0B0D" Padding="14" Height="492">
          <Grid>
            <Image x:Name="PreviewImage" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/>
            <TextBlock x:Name="PreviewNote" Foreground="#A6FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center" Text="Drawing the preview..."/>
          </Grid>
        </Border>
        <Grid Margin="0,12,0,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="18"/><ColumnDefinition Width="300"/></Grid.ColumnDefinitions>
          <StackPanel>
            <TextBlock Text="Try a headline" Style="{StaticResource Head}"/>
            <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="34">
              <TextBox x:Name="SampleBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="90" ToolTip="Type any headline to see it on the phone. CAPITALS or *stars* mark the punch words."/>
            </Border>
            <TextBlock Style="{StaticResource Sub}" Margin="4,8,0,0" Text="Put the punch words in CAPITALS, or between *stars*, and they get the highlight colour."/>
            <StackPanel Orientation="Horizontal" Margin="0,14,0,0">
              <Button x:Name="SaveButton" Style="{StaticResource Blue}" Content="Save this look" Width="170"/>
              <Button x:Name="ResetButton" Style="{StaticResource Pill}" Content="Undo changes" Width="140" Margin="10,0,0,0"/>
            </StackPanel>
            <TextBlock x:Name="StatusText" Style="{StaticResource Sub}" Margin="4,10,4,0" Text=""/>
          </StackPanel>
          <StackPanel Grid.Column="2">
            <TextBlock Text="Page check" Style="{StaticResource Head}"/>
            <Border Style="{StaticResource Group}" Padding="14,12,14,8"><StackPanel x:Name="Checks"/></Border>
          </StackPanel>
        </Grid>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
"@

$win = [Windows.Markup.XamlReader]::Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
$bc = New-Object Windows.Media.BrushConverter
$script:b = Get-Brand; $script:loading = $false; $script:dirty = $false
$script:samples = $null; $script:pv = $null; $script:pvWanted = $false; $script:pvDir = Join-Path $env:TEMP 'clip-brand-preview'
$segGroups = 'size', 'caps', 'shape', 'round', 'tilt', 'emoji', 'position', 'firstFrame', 'font', 'camPlace', 'camSize'
function Get-Radios([string]$group) { $out = @(); $stack = New-Object Collections.Stack; $stack.Push((N 'Page')); while ($stack.Count) { $e = $stack.Pop(); if ($e -is [Windows.Controls.RadioButton]) { if ($e.GroupName -eq $group) { $out += $e }; continue }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } }; return $out }
$script:radios = @{}

function Get-Lum([string]$hex) { $v = 0..2 | ForEach-Object { $x = [Convert]::ToInt32($hex.Substring(1 + 2 * $_, 2), 16) / 255.0; if ($x -le 0.03928) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; return 0.2126 * $v[0] + 0.7152 * $v[1] + 0.0722 * $v[2] }
function Get-Distance([string]$a, [string]$bb) { $d = 0; 0..2 | ForEach-Object { $x = [Convert]::ToInt32($a.Substring(1 + 2 * $_, 2), 16) - [Convert]::ToInt32($bb.Substring(1 + 2 * $_, 2), 16); $d += $x * $x }; return [Math]::Sqrt($d) }
function Get-Contrast([string]$a, [string]$bb) { $l1 = Get-Lum $a; $l2 = Get-Lum $bb; if ($l1 -lt $l2) { $l1, $l2 = $l2, $l1 }; return ($l1 + 0.05) / ($l2 + 0.05) }

# ---------- form <-> brand ----------
function Set-Value([string]$group, $value) {
    $want = if ($value -is [bool]) { if ($value) { 'yes' } else { 'no' } } else { [string]$value }
    $rs = $script:radios[$group]; $hit = $rs | Where-Object { [string]$_.Tag -eq $want } | Select-Object -First 1
    if (-not $hit -and ($group -eq 'round' -or $group -eq 'tilt')) { $hit = $rs | Sort-Object { [Math]::Abs([double]$_.Tag - [double]$value) } | Select-Object -First 1 }
    foreach ($r in $rs) { $r.IsChecked = ($r -eq $hit) }
}
function Show-Swatches {
    foreach ($k in 'block', 'text', 'highlight') {
        $panel = N "Sw_$k"
        foreach ($el in $panel.Children) { $on = ([string]$el.Tag -ieq [string]$script:b[$k]); $el.BorderBrush = $bc.ConvertFromString($(if ($on) { '#FF0A84FF' } else { '#40FFFFFF' })); $el.BorderThickness = New-Object Windows.Thickness $(if ($on) { 3 } else { 1 }) }
        if (-not (N "Hex_$k").IsKeyboardFocused) { (N "Hex_$k").Text = [string]$script:b[$k] }
    }
}
function Show-Form {
    $script:loading = $true
    foreach ($g in 'size', 'shape', 'round', 'tilt', 'emoji', 'position', 'font', 'camPlace', 'camSize') { Set-Value $g $script:b[$g] }
    Set-Value 'caps' ([bool]$script:b.caps); Set-Value 'firstFrame' ([bool]$script:b.firstFrame)
    Show-Swatches
    $script:loading = $false
}
function Show-Checks {
    $p = N 'Checks'; $p.Children.Clear(); $b = $script:b
    $items = @()
    if ([string]$b.shape -eq 'outline') { $cr = Get-Contrast $b.text $b.block; $items += , @(($cr -ge 4.5), 'Words stand out from their edge', 'The words and their edge are too close in colour to read') }
    else { $cr = Get-Contrast $b.text $b.block; $items += , @(($cr -ge 4.5), 'Easy to read at a glance', 'Words and block are too close in colour to read fast') }
    $hc = if ([string]$b.shape -eq 'outline') { Get-Distance $b.highlight $b.text } else { Get-Distance $b.highlight $b.block }      # how different the colours are, hue included
    $items += , @(($hc -ge 90), 'The punch words pop', 'The highlight is too close to the rest, so nothing pops')
    $items += , @(([string]$b.position -ne 'top'), 'Fully visible on your profile page', 'Top gets cut off on your profile page: use Upper')
    $items += , @(([bool]$b.firstFrame), 'Your page shows the cover, so it looks like a set', 'Drops in: your page shows bare video frames, not covers')
    $items += , @(([string]$b.size -ne 'M'), 'Big enough to read in the first second', 'Medium is small on a phone: Large reads faster')
    foreach ($it in $items) {
        $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = New-Object Windows.Thickness 0, 0, 0, 7
        $dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 9; $dot.Height = 9; $dot.Margin = New-Object Windows.Thickness 0, 5, 9, 0; $dot.VerticalAlignment = 'Top'; $dot.Fill = $bc.ConvertFromString($(if ($it[0]) { '#FF30D158' } else { '#FFFF9F0A' }))
        $tb = New-Object Windows.Controls.TextBlock; $tb.Text = $(if ($it[0]) { $it[1] } else { $it[2] }); $tb.TextWrapping = 'Wrap'; $tb.Width = 246; $tb.FontSize = 12.5; if (-not $it[0]) { $tb.FontWeight = 'SemiBold' }
        [void]$row.Children.Add($dot); [void]$row.Children.Add($tb); [void]$p.Children.Add($row)
    }
}
function Update-Look {      # something changed: note it, redo the checks, ask for a fresh preview
    Show-Swatches; Show-Checks
    if (-not $script:loading) { $script:dirty = $true; (N 'StatusText').Text = 'Not saved yet.' }
    $script:pvWanted = $true
}
function Set-Colour([string]$key, [string]$hex) {
    if ($hex -notmatch '^#[0-9A-Fa-f]{6}$') { return }
    $script:b[$key] = $hex.ToUpper()
    if ($key -eq 'highlight') { $script:b.highlightText = if ([string]$script:b.shape -eq 'outline') { $hex.ToUpper() } elseif ((Get-Lum $hex) -gt 0.4) { '#0B0B0D' } else { '#FFFFFF' } }
    $script:b.preset = 'custom'; Update-Look
}

# ---------- build the swatches and the look chips ----------
foreach ($k in 'block', 'text', 'highlight') {
    $panel = N "Sw_$k"
    foreach ($hex in $palette) {
        $sw = New-Object Windows.Controls.Border; $sw.Width = 20; $sw.Height = 20; $sw.CornerRadius = New-Object Windows.CornerRadius 10; $sw.Margin = New-Object Windows.Thickness 0, 0, 3, 0
        $sw.Background = $bc.ConvertFromString($hex); $sw.Cursor = [Windows.Input.Cursors]::Hand; $sw.Tag = $hex; $sw.ToolTip = $hex; $sw.Name = "s_$k"
        $sw.Add_MouseLeftButtonUp({ param($src, $e) Set-Colour ($src.Name -replace '^s_', '') ([string]$src.Tag) })
        [void]$panel.Children.Add($sw)
    }
    (N "Hex_$k").Tag = $k
    (N "Hex_$k").Add_TextChanged({ param($src, $e) if (-not $script:loading -and $src.IsKeyboardFocused) { $t = ([string]$src.Text).Trim(); if ($t -match '^[0-9A-Fa-f]{6}$') { $t = "#$t" }; if ($t -match '^#[0-9A-Fa-f]{6}$' -and $t -ine [string]$script:b[[string]$src.Tag]) { Set-Colour ([string]$src.Tag) $t } } })
}
foreach ($name in $script:BrandPresets.Keys) {
    $pr = $script:BrandPresets[$name]
    $chip = New-Object Windows.Controls.Border; $chip.CornerRadius = New-Object Windows.CornerRadius 12; $chip.Height = 58; $chip.Margin = New-Object Windows.Thickness 0, 0, 6, 0; $chip.Cursor = [Windows.Input.Cursors]::Hand
    $chip.Background = $bc.ConvertFromString('#FF26262B'); $chip.BorderBrush = $bc.ConvertFromString($c.SecBorder); $chip.BorderThickness = New-Object Windows.Thickness 1; $chip.Tag = $name; $chip.ToolTip = "Start from the $($pr.label) look. You can change anything after."
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    $tag = New-Object Windows.Controls.Border; $tag.CornerRadius = New-Object Windows.CornerRadius 6; $tag.HorizontalAlignment = 'Center'; $tag.Padding = New-Object Windows.Thickness 7, 1, 7, 2
    $aa = New-Object Windows.Controls.TextBlock; $aa.FontFamily = 'Segoe UI Black'; $aa.FontSize = 14
    if ($pr.shape -eq 'outline') { $tag.Background = [Windows.Media.Brushes]::Transparent; $aa.Inlines.Add((New-Object Windows.Documents.Run 'Aa ')); $r2 = New-Object Windows.Documents.Run 'Aa'; $r2.Foreground = $bc.ConvertFromString($pr.highlight); $aa.Inlines.Add($r2); $aa.Foreground = $bc.ConvertFromString($pr.text) }
    else { $tag.Background = $bc.ConvertFromString($pr.block); $aa.Inlines.Add((New-Object Windows.Documents.Run 'Aa ')); $r2 = New-Object Windows.Documents.Run 'Aa'; $r2.Foreground = $bc.ConvertFromString($pr.highlightText); $r2.Background = $bc.ConvertFromString($pr.highlight); $aa.Inlines.Add($r2); $aa.Foreground = $bc.ConvertFromString($pr.text) }
    $tag.Child = $aa
    $lb = New-Object Windows.Controls.TextBlock; $lb.Text = $pr.label; $lb.FontSize = 11.5; $lb.HorizontalAlignment = 'Center'; $lb.Margin = New-Object Windows.Thickness 0, 5, 0, 0; $lb.Foreground = $bc.ConvertFromString('#C8FFFFFF')
    [void]$sp.Children.Add($tag); [void]$sp.Children.Add($lb); $chip.Child = $sp
    $chip.Add_MouseLeftButtonUp({ param($src, $e) $pr2 = $script:BrandPresets[[string]$src.Tag]; foreach ($k in 'shape', 'block', 'text', 'highlight', 'highlightText') { $script:b[$k] = $pr2[$k] }; $script:b.preset = [string]$src.Tag; Show-Form; Update-Look })
    [void](N 'Presets').Children.Add($chip)
}
foreach ($g in $segGroups) {
    $script:radios[$g] = @(Get-Radios $g)
    foreach ($r in $script:radios[$g]) {
        $r.Add_Click({ param($src, $e)
            $g2 = [string]$src.GroupName; $v = [string]$src.Tag
            switch ($g2) { 'caps' { $script:b.caps = ($v -eq 'yes') } 'firstFrame' { $script:b.firstFrame = ($v -eq 'yes') } 'round' { $script:b.round = [int]$v } 'tilt' { $script:b.tilt = [double]$v } default { $script:b[$g2] = $v } }
            if ($g2 -eq 'shape') { $script:b.highlightText = if ($v -eq 'outline') { [string]$script:b.highlight } elseif ((Get-Lum $script:b.highlight) -gt 0.4) { '#0B0B0D' } else { '#FFFFFF' } }
            Update-Look })
    }
}
(N 'SampleBox').Add_TextChanged({ if (-not $script:loading) { $script:pvWanted = $true } })
(N 'SaveButton').Add_Click({ Save-Look })
(N 'ResetButton').Add_Click({ $script:b = Get-Brand; Show-Form; Show-Checks; $script:dirty = $false; (N 'StatusText').Text = 'Back to the saved look.'; $script:pvWanted = $true })
function Save-Look {
    Save-Brand $script:b; $script:dirty = $false
    Write-Log "brand saved ($($script:b.preset), $($script:b.shape), $($script:b.font), cover $($script:b.position)$(if ($script:b.firstFrame) { ', on frame one' }))"
    (N 'StatusText').Text = 'Saved. Every clip made from now on gets this look. To put it on a clip you already made, make that clip again.'
}

# ---------- preview: drawn in the background, shown when ready ----------
function Show-PreviewFile([string]$png) {
    try { $bi = New-Object Windows.Media.Imaging.BitmapImage; $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.UriSource = New-Object Uri $png; $bi.EndInit(); $bi.Freeze(); (N 'PreviewImage').Source = $bi; (N 'PreviewNote').Text = '' } catch { (N 'PreviewNote').Text = 'The preview could not be shown.' }
}
$pvTimer = New-Object Windows.Threading.DispatcherTimer; $pvTimer.Interval = [TimeSpan]::FromMilliseconds(220)
$pvTimer.Add_Tick({
    if ($script:pv) {
        if ($script:pv.Proc -and -not $script:pv.Proc.HasExited -and ((Get-Date) - $script:pv.Started).TotalSeconds -lt 25) { return }
        if (Test-Path $script:pv.Png) { Show-PreviewFile $script:pv.Png } elseif (-not (N 'PreviewImage').Source) { (N 'PreviewNote').Text = 'The preview needs Microsoft Edge, which was not found. Clips will use the plain headline box.' }
        Remove-Item $script:pv.Png, $script:pv.Html -Force -ErrorAction SilentlyContinue; $script:pv = $null
    }
    if (-not $script:pvWanted) { return }
    $script:pvWanted = $false
    if (-not $script:samples) { $script:samples = Get-BrandSamples 7 }
    New-Item -ItemType Directory -Force $script:pvDir | Out-Null
    $png = Join-Path $script:pvDir ([Guid]::NewGuid().ToString('N') + '.png')
    try { $script:pv = New-BrandPreview $script:b $png $script:samples ([string](N 'SampleBox').Text).Trim() -NoWait; $script:pv.Started = Get-Date } catch { $script:pv = $null }
})

Show-Form; Show-Checks; (N 'StatusText').Text = ''

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { if (-not $script:dirty) { $script:b = Get-Brand; Show-Form; Show-Checks }; $script:pvWanted = $true; $pvTimer.Start() }
    function Leave-Page { $pvTimer.Stop(); if ($script:dirty) { Save-Look } }      # leaving the tab keeps the look you designed
    function Close-Page { $pvTimer.Stop(); if ($script:dirty) { try { Save-Look } catch { Add-SilentError $_ } } }
    return
}
if ($Preview) {
    New-Item -ItemType Directory -Force $script:pvDir | Out-Null
    $png = Join-Path $script:pvDir ([Guid]::NewGuid().ToString('N') + '.png')
    if (New-BrandPreview $script:b $png (Get-BrandSamples 7) '') { Show-PreviewFile $png }
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    Remove-Item $png -Force -ErrorAction SilentlyContinue
    return
}
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
$script:pvWanted = $true; $pvTimer.Start()
[void]$win.ShowDialog()
