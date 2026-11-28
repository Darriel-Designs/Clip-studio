# Brand: your page, as a stranger sees it. The picture on the left is a profile with nine of your covers and the
# newest one in the feed; everything on the right is the brand those covers are made from:
#   Kits      a palette, a type pair and a cover template that go together, to start from in one click
#   Identity  the name, the handle, a logo or a monogram
#   Colour    three colours only: an accent, an ink and a paper, each checked for reading
#   Type      a headline face and a supporting face, chosen as a pair
#   Cover     the template every clip's cover is laid out in, the series it belongs to, how the picture is treated
# Saved to brand.json next to the scripts; the clip maker reads it for every clip it makes.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [brand] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
# (The swatches below are not the app's colours: they are colours a creator can pick for their own brand.)
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$brandPanelH = $(if ($c.Room) { 544 } else { 440 }); $nextH = $(if ($c.Room) { 44 } else { 32 })      # Control room: the rows are 44 px tall, so the box that holds every tab is taller (sized to the tallest tab, the Classic cover's options; a fixed height so the page does not jump when he changes tab)
# Control room: a short label where a sentence stood; the whole sentence is the control's tooltip (nothing is dropped)
$brandSub = $(if ($c.Room) { 'Your page, as a stranger sees it' } else { 'Your page, as a stranger sees it. Every cover takes its colour, lettering and layout from here.' }); $brandSubTip = $(if ($c.Room) { ' ToolTip="Your page, as a stranger sees it. Every cover takes its colour, lettering and layout from here."' } else { '' })
$punchSub = $(if ($c.Room) { 'CAPITALS or *stars* mark the punch words' } else { 'Words in CAPITALS, or between *stars*, are the punch words and get the accent.' }); $punchSubTip = $(if ($c.Room) { ' ToolTip="Words in CAPITALS, or between *stars*, are the punch words and get the accent."' } else { '' })
$swatches = @{
    accent = '#FFD400', '#FF5A1F', '#C8201A', '#E8336D', '#8B5CFF', '#2F6BFF', '#B8F04A', '#D9B45B'
    ink    = '#0B0B0F', '#141210', '#0A1A2F', '#1A0B2E', '#10231C', '#2A0F12'
    paper  = '#FFFFFF', '#F5F3EE', '#F4EFE6', '#FFF7F0', '#F2F0E6', '#EAF2FF'
}
$roles = @(@('accent', 'Accent', 'The one colour that is yours: punch words, the series strip, the rule. Use it sparingly and it gets noticed.'),
           @('ink', 'Ink', 'The dark: the shade behind the words, and the words on a paper card.'),
           @('paper', 'Paper', 'The light: the headline on a shade, and the card itself.'))
$tabs = @(@('kits', 'Kits'), @('identity', 'Identity'), @('colour', 'Colour'), @('type', 'Type'), @('cover', 'Cover'), @('more', 'More'))
$pairNames = @(Get-BrandPairNames)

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
function Get-ColourRow([string]$key, [string]$label, [string]$tip) {
    return @"
            <Grid Margin="0,0,0,12" ToolTip="$tip">
              <Grid.ColumnDefinitions><ColumnDefinition Width="64"/><ColumnDefinition Width="*"/><ColumnDefinition Width="92"/></Grid.ColumnDefinitions>
              <TextBlock Text="$label" VerticalAlignment="Center"/>
              <WrapPanel x:Name="Sw_$key" Grid.Column="1" VerticalAlignment="Center"/>
              <TextBox x:Name="Hex_$key" Grid.Column="2" Style="{StaticResource Txt}" MaxLength="7" FontSize="12" TextWrapping="NoWrap" VerticalContentAlignment="Center" ToolTip="Any colour as a code, for example #FFD400."/>
            </Grid>
"@
}
# A cover template as a small diagram in the given colours: the picture, what the template does to it, where the words go.
function Get-ThumbXaml([string]$tpl, [string]$acc, [string]$inkc, [string]$pap) {
    $ik = $inkc.TrimStart('#'); $onAcc = Get-ReadableOn $acc $inkc $pap
    $bar = { param($x, $y, $wd, $col) "<Rectangle Canvas.Left='$x' Canvas.Top='$y' Width='$wd' Height='5' RadiusX='1' RadiusY='1' Fill='$col'/>" }
    $pic = "<Rectangle Width='60' Height='80' Fill='$($c.SwitchOff)'/><Ellipse Canvas.Left='21' Canvas.Top='17' Width='18' Height='18' Fill='$($c.Faint)'/><Ellipse Canvas.Left='9' Canvas.Top='46' Width='42' Height='52' Fill='$($c.Faint)' Opacity='0.6'/>"
    $low = "<Rectangle Width='60' Height='80'><Rectangle.Fill><LinearGradientBrush StartPoint='0,0.3' EndPoint='0,1'><GradientStop Color='#00$ik' Offset='0'/><GradientStop Color='#F0$ik' Offset='0.8'/></LinearGradientBrush></Rectangle.Fill></Rectangle>"
    $x = switch ($tpl) {
        'marquee'  { $pic + $low + "<Rectangle Canvas.Left='6' Canvas.Top='49' Width='10' Height='2' Fill='$acc'/>" + (& $bar 6 55 38 $pap) + (& $bar 6 62 44 $pap) + (& $bar 6 69 26 $acc) }
        'masthead' { $pic + $low + "<Rectangle Width='60' Height='8' Fill='$acc'/><Rectangle Canvas.Left='5' Canvas.Top='3' Width='14' Height='2' Fill='$onAcc'/><Rectangle Canvas.Left='49' Canvas.Top='2' Width='6' Height='4' Fill='$onAcc'/>" + (& $bar 6 55 38 $pap) + (& $bar 6 62 44 $pap) + (& $bar 6 69 26 $acc) }
        'card'     { $pic + "<Rectangle Canvas.Left='4' Canvas.Top='49' Width='52' Height='25' Fill='$pap'/><Rectangle Canvas.Left='4' Canvas.Top='72' Width='52' Height='2' Fill='$acc'/><Rectangle Canvas.Left='8' Canvas.Top='46' Width='15' Height='6' Fill='$acc'/>" + (& $bar 9 56 36 $inkc) + (& $bar 9 63 26 $inkc) }
        'keyline'  { $pic + $low + "<Rectangle Canvas.Left='3' Canvas.Top='3' Width='54' Height='74' Stroke='$pap' StrokeThickness='1'/><Rectangle Canvas.Left='22' Canvas.Top='1' Width='16' Height='5' Fill='$acc'/>" + (& $bar 12 55 36 $pap) + (& $bar 16 62 28 $pap) + "<Rectangle Canvas.Left='27' Canvas.Top='71' Width='6' Height='2' Fill='$acc'/>" }
        'wash'     { $tx = if ((Get-ColourLum $acc) -gt 0.45) { $inkc } else { $pap }; $pic + "<Rectangle Width='60' Height='80' Fill='$acc' Opacity='0.72'/><Rectangle Canvas.Left='22' Canvas.Top='44' Width='16' Height='6' Stroke='$tx' StrokeThickness='1' RadiusX='3' RadiusY='3'/>" + (& $bar 10 54 40 $tx) + (& $bar 14 61 32 $tx) + (& $bar 18 68 24 $tx) }
        'spine'    { $pic + $low + "<Rectangle Width='7' Height='80' Fill='$acc'/><Rectangle Canvas.Left='2.5' Canvas.Top='30' Width='2' Height='20' Fill='$onAcc'/>" + (& $bar 12 55 34 $pap) + (& $bar 12 62 40 $pap) + (& $bar 12 69 24 $acc) }
        default    { $pic + "<Rectangle Canvas.Left='9' Canvas.Top='13' Width='42' Height='9' RadiusX='2' RadiusY='2' Fill='$pap'/><Rectangle Canvas.Left='14' Canvas.Top='23' Width='32' Height='9' RadiusX='2' RadiusY='2' Fill='$pap'/><Rectangle Canvas.Left='30' Canvas.Top='25' Width='13' Height='5' Fill='$acc'/>" + (& $bar 13 15 34 $inkc) + (& $bar 17 25 11 $inkc) }
    }
    return "<Border xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' CornerRadius='4' ClipToBounds='True'><Viewbox><Canvas Width='60' Height='80' ClipToBounds='True'>$x</Canvas></Viewbox></Border>"
}
# How a pair is shown in the app's own window (the covers themselves are drawn by Edge).
function Get-PairFontXaml([string]$key) {
    $p = $script:BrandTypePairs[$key]
    $head = switch ([string]$p.head) { 'Inter' { "FontFamily='$(Get-ClipInterFamily)' FontWeight='Bold'" } 'Bahnschrift' { "FontFamily='Bahnschrift Condensed, Bahnschrift' FontWeight='Bold'" } 'Anton' { "FontFamily='Anton, Impact'" } default { "FontFamily='$($p.head), Arial Black' FontWeight='Black'" } }
    if ([string]$p.head -eq 'Archivo Black') { $head = "FontFamily='Archivo Black, Arial Black'" }
    $sub = if ([string]$p.sub -eq 'Georgia') { "FontFamily='Georgia' FontStyle='Italic' FontSize='13'" } else { "FontFamily='$(Get-ClipInterFamily)' FontWeight='SemiBold' FontSize='11'" }
    return @{ Head = $head; Sub = $sub; Caps = [bool]$p.caps; SubCaps = ([string]$p.sub -ne 'Georgia') }
}
$esc = { param($t) [Security.SecurityElement]::Escape([string]$t) }

$tabRadios = ($tabs | ForEach-Object { "<RadioButton x:Name=`"TabBtn_$($_[0])`" GroupName=`"tab`" Tag=`"$($_[0])`" Content=`"$($_[1])`" Style=`"{StaticResource Seg}`" Padding=`"4,7`"/>" }) -join ''
$kitCards = ($script:BrandKits.Keys | ForEach-Object {
    $k = $script:BrandKits[$_]; $dots = ('accent', 'ink', 'paper' | ForEach-Object { "<Border Width='14' Height='14' CornerRadius='7' Margin='2,0' Background='$($k[$_])' BorderBrush='$($c.SecBorder)' BorderThickness='1'/>" }) -join ''
    "<RadioButton x:Name=`"Kit_$_`" GroupName=`"kit`" Tag=`"$_`" Style=`"{StaticResource Pick}`" AutomationProperties.Name=`"$(& $esc "$($k.label) kit")`" ToolTip=`"$(& $esc "$($k.label): $($script:BrandTypePairs[$k.pair].label) type on the $($script:CoverTemplates[$k.template].label) cover. Your name, handle and series stay as they are.")`"><StackPanel><ContentControl x:Name=`"KitTh_$_`" Width=`"78`" Height=`"104`" HorizontalAlignment=`"Center`" Focusable=`"False`"/><TextBlock Text=`"$(& $esc $k.label)`" FontSize=`"13`" FontWeight=`"SemiBold`" HorizontalAlignment=`"Center`" Margin=`"0,8,0,6`"/><StackPanel Orientation=`"Horizontal`" HorizontalAlignment=`"Center`">$dots</StackPanel></StackPanel></RadioButton>"
}) -join ''
$tplCards = ($script:CoverTemplates.Keys | ForEach-Object {
    $t = $script:CoverTemplates[$_]
    "<RadioButton x:Name=`"Tpl_$_`" GroupName=`"template`" Tag=`"$_`" Style=`"{StaticResource Pick}`" Padding=`"6`" AutomationProperties.Name=`"$(& $esc "$($t.label) cover")`" ToolTip=`"$(& $esc $t.says)`"><StackPanel><ContentControl x:Name=`"Th_$_`" Width=`"60`" Height=`"80`" HorizontalAlignment=`"Center`" Focusable=`"False`"/><TextBlock Text=`"$(& $esc $t.label)`" FontSize=`"12`" HorizontalAlignment=`"Center`" Margin=`"0,4,0,0`"/></StackPanel></RadioButton>"
}) -join ''
$pairCards = ($pairNames | ForEach-Object {
    $p = $script:BrandTypePairs[$_]; $f = Get-PairFontXaml $_
    $h = if ($f.Caps) { 'THE HEADLINE' } else { 'The headline' }; $l = if ($f.SubCaps) { 'SERIES LABEL' } else { 'Series label' }
    "<RadioButton x:Name=`"Pair_$_`" GroupName=`"pair`" Tag=`"$_`" Style=`"{StaticResource Pick}`" Padding=`"12,6`" Margin=`"0,0,0,6`" AutomationProperties.Name=`"$(& $esc "$($p.label) type")`" ToolTip=`"$(& $esc "$($p.head) with $($p.sub). $($p.says)")`"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width=`"*`"/><ColumnDefinition Width=`"Auto`"/></Grid.ColumnDefinitions><StackPanel><TextBlock Text=`"$h`" FontSize=`"20`" $($f.Head)/><TextBlock Text=`"$l`" $($f.Sub) Foreground=`"$($c.Sub)`" Margin=`"0,2,0,0`"/></StackPanel><StackPanel Grid.Column=`"1`" VerticalAlignment=`"Center`"><TextBlock Text=`"$(& $esc $p.label)`" FontSize=`"13`" FontWeight=`"SemiBold`" HorizontalAlignment=`"Right`"/><TextBlock Text=`"$(& $esc "$($p.head) + $($p.sub)")`" Style=`"{StaticResource Sub}`" HorizontalAlignment=`"Right`"/></StackPanel></Grid></RadioButton>"
}) -join ''
# The pairs this PC cannot draw are named, with the typeface each one is waiting for, rather than silently left out.
$pairMissing = @($script:BrandTypePairs.Keys | Where-Object { $pairNames -notcontains $_ })
$pairNote = if ($pairMissing.Count) { "<TextBlock Style=`"{StaticResource Sub}`" Margin=`"2,6,8,4`" LineHeight=`"17`" Text=`"$(& $esc "Not on this PC: $((@($pairMissing | ForEach-Object { "$($script:BrandTypePairs[$_].label) ($($script:BrandTypePairs[$_].need))" })) -join ', '). Install the typeface and the pair appears here.")`"/>" } else { '' }

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Brand" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background></Border>
    <Grid x:Name="Page" Width="1130" Margin="26,20,26,22" HorizontalAlignment="Center" VerticalAlignment="Top">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Grid.ColumnDefinitions><ColumnDefinition Width="700"/><ColumnDefinition Width="24"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

      <Grid Grid.ColumnSpan="3" Margin="4,0,0,16">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <StackPanel>
          <TextBlock Text="Brand" Style="{StaticResource Title}"/>
          <TextBlock Style="{StaticResource Sub}" Margin="0,2,0,0" Text="$brandSub"$brandSubTip/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock x:Name="StatusText" Style="{StaticResource Sub}" VerticalAlignment="Center" TextAlignment="Right" MaxWidth="330" Margin="0,0,16,0" Text=""/>
          <Button x:Name="ResetButton" Tag="&#xE7A7;" Style="{StaticResource Pill}" Content="Undo changes" Width="148" Margin="0,0,8,0" ToolTip="Back to the brand as it was last saved."/>
          <Button x:Name="SaveButton" Tag="&#xE74E;" Style="{StaticResource Blue}" Content="Save brand" Width="148" ToolTip="Every clip made from now on gets this brand."/>
        </StackPanel>
      </Grid>

      <StackPanel Grid.Row="1" Grid.Column="0">
        <Border CornerRadius="16" Background="$($c.Stage)" Padding="15,16" Height="640">
          <Grid>
            <Image x:Name="PreviewImage" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/>
            <TextBlock x:Name="PreviewNote" Foreground="$($c.StageSub)" FontSize="12" HorizontalAlignment="Center" VerticalAlignment="Center" Text="Drawing your page..."/>
            <ContentControl x:Name="StageEmpty" Focusable="False" Visibility="Collapsed"/>
          </Grid>
        </Border>
        <Grid Margin="0,12,0,0" ToolTip="Type any headline to see it on the newest cover. CAPITALS or *stars* mark the punch words. Start with #12 to give it a number, or [Name] to put it in another series.">
          <Grid.ColumnDefinitions><ColumnDefinition Width="116"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <TextBlock Text="Try a headline" VerticalAlignment="Center" Margin="4,0,0,0"/>
          <TextBox x:Name="SampleBox" Grid.Column="1" Style="{StaticResource Txt}" TextWrapping="NoWrap" VerticalContentAlignment="Center" MaxLength="110"/>
        </Grid>
        <TextBlock Style="{StaticResource Sub}" Margin="120,8,0,0" Text="$punchSub"$punchSubTip/>
      </StackPanel>

      <StackPanel Grid.Row="1" Grid.Column="2">
        <Border CornerRadius="11" Background="$($c.Track)" Padding="3" Margin="0,0,0,8"><UniformGrid Rows="1">$tabRadios</UniformGrid></Border>
        <Border Style="{StaticResource Group}" Padding="16,16,16,8" Height="$brandPanelH">
          <Grid>
            <StackPanel x:Name="Tab_kits">
              <TextBlock Style="{StaticResource Sub}" Margin="0,0,0,12" Text="Start from a brand that works, then make it yours."/>
              <UniformGrid Columns="3" Margin="0,0,-8,0">$kitCards</UniformGrid>
              <TextBlock x:Name="KitSays" Style="{StaticResource Sub}" Margin="0,4,0,0" LineHeight="17"/>
            </StackPanel>

            <StackPanel x:Name="Tab_identity" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Sub}" Margin="0,0,0,12" Text="Who the page belongs to. The name and handle are shown on the page preview; the mark can sign every cover."/>
              <Grid Margin="0,0,0,8"><Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="Name" VerticalAlignment="Center"/><TextBox x:Name="NameBox" Grid.Column="1" Style="{StaticResource Txt}" TextWrapping="NoWrap" VerticalContentAlignment="Center" MaxLength="40" ToolTip="The name of the page or the show, as you want it read."/></Grid>
              <Grid Margin="0,0,0,16"><Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="Handle" VerticalAlignment="Center"/><TextBox x:Name="HandleBox" Grid.Column="1" Style="{StaticResource Txt}" TextWrapping="NoWrap" VerticalContentAlignment="Center" MaxLength="30" ToolTip="Your handle without the @."/></Grid>
              <Border Style="{StaticResource Hair}" Margin="0,0,0,16"/>
              <Grid Margin="0,0,0,16">
                <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                <TextBlock Text="Mark" VerticalAlignment="Center"/>
                <Border x:Name="MarkDisc" Grid.Column="1" Width="56" Height="56" CornerRadius="28" Background="$($c.Sec)"><Grid><TextBlock x:Name="MarkText" HorizontalAlignment="Center" VerticalAlignment="Center" FontSize="22"/><Ellipse x:Name="MarkLogo" Width="56" Height="56" Visibility="Collapsed"/></Grid></Border>
                <TextBlock x:Name="MarkNote" Grid.Column="2" Style="{StaticResource Sub}" Margin="12,0,0,0" VerticalAlignment="Center" Text=""/>
                <StackPanel Grid.Row="1" Grid.Column="1" Grid.ColumnSpan="2" Orientation="Horizontal" Margin="0,12,0,0">
                  <Button x:Name="LogoButton" Tag="&#xE8B9;" Style="{StaticResource PillS}" Content="Choose a logo" Width="132"/>
                  <Button x:Name="LogoClear" Style="{StaticResource PillS}" Content="Use letters" Width="108" Margin="8,0,0,0" Visibility="Collapsed"/>
                </StackPanel>
              </Grid>
              <CheckBox x:Name="MarkOn" Style="{StaticResource Switch}" ToolTip="Puts your logo or monogram in the same corner of every cover."><TextBlock Text="Put the mark on every cover"/></CheckBox>
              <CheckBox x:Name="SignOn" Style="{StaticResource Switch}" Margin="0,4,0,0" ToolTip="When a cover has no series name, its small label shows your handle instead."><TextBlock Text="No series? Label covers with your handle"/></CheckBox>
            </StackPanel>

            <StackPanel x:Name="Tab_colour" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Sub}" Margin="0,0,0,12" Text="Three colours, and no more. A page looks like one brand when the same three turn up on every cover."/>
$(($roles | ForEach-Object { Get-ColourRow $_[0] $_[1] $_[2] }) -join "`n")
              <Border Style="{StaticResource Hair}" Margin="0,4,0,12"/>
              <StackPanel x:Name="PaletteChecks"/>
            </StackPanel>

            <StackPanel x:Name="Tab_type" Visibility="Collapsed">
              <ScrollViewer MaxHeight="320" VerticalScrollBarVisibility="Auto" Margin="0,0,0,8" Focusable="False"><StackPanel>$pairCards$pairNote</StackPanel></ScrollViewer>
$(Get-SegRow 'Size' 'size' @('M=Medium', 'L=Large', 'XL=Huge') 'The biggest the headline may be. Long headlines step down by themselves so they stay inside the cover.')
$(Get-SegRow 'Letters' 'caps' @('no=As typed', 'yes=ALL CAPS'))
            </StackPanel>

            <StackPanel x:Name="Tab_cover" Visibility="Collapsed">
              <UniformGrid Columns="4" Margin="0,0,-8,0">$tplCards</UniformGrid>
              <StackPanel x:Name="TemplateOptions" Margin="0,4,0,0">
                <Grid Margin="0,0,0,8" ToolTip="A series name on every cover makes a run of clips read as a set. One headline can go in another series by starting it with [Name].">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <TextBlock Text="Series" VerticalAlignment="Center"/>
                  <CheckBox x:Name="SeriesOn" Grid.Column="1" Style="{StaticResource Sw}" VerticalAlignment="Center" AutomationProperties.Name="Series on every cover"/>
                  <TextBox x:Name="SeriesBox" Grid.Column="2" Style="{StaticResource Txt}" TextWrapping="NoWrap" VerticalContentAlignment="Center" MaxLength="24"/>
                </Grid>
                <Grid Margin="0,0,0,8" ToolTip="Count up: each new headline gets the next number, and keeps it when the clip is made again. A headline can carry its own by starting with #12.">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="56"/></Grid.ColumnDefinitions>
                  <TextBlock Text="Number" VerticalAlignment="Center"/>
                  <Border Grid.Column="1" CornerRadius="11" Background="$($c.Track)" Padding="3"><UniformGrid Rows="1"><RadioButton x:Name="numbering_1" GroupName="numbering" Tag="off" Content="Off" Style="{StaticResource Seg}"/><RadioButton x:Name="numbering_2" GroupName="numbering" Tag="auto" Content="Count up" Style="{StaticResource Seg}"/></UniformGrid></Border>
                  <TextBlock Grid.Column="2" Text="next" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="12,0,8,0"/>
                  <TextBox x:Name="NextBox" Grid.Column="3" Style="{StaticResource Num}" Height="$nextH"/>
                </Grid>
$(Get-SegRow 'Picture' 'treat' @('auto=Default', 'none=Clean', 'scrim=Shade', 'tint=Tint') 'What the cover does to the picture behind the words. Default is what the template was designed with. Clean leaves it alone. Shade darkens it in your ink. Tint washes it in your accent.')
              </StackPanel>
              <StackPanel x:Name="ClassicOptions" Margin="0,4,0,0" Visibility="Collapsed">
$(Get-SegRow 'Shape' 'shape' @('blocks=Blocks', 'card=Card', 'outline=Outline') 'Blocks: a block behind each line. Card: one card with a coloured edge. Outline: big edged letters with no block.')
$(Get-SegRow 'Sits' 'position' @('top=Top', 'upper=Upper', 'middle=Middle') 'Upper is inside the part of the video your profile page shows. Top gets cut off there.')
$(Get-SegRow 'Tilt' 'tilt' @('-3=Left', '0=Straight', '3=Right'))
              </StackPanel>
$(Get-SegRow 'Corners' 'round' @('0=Square', '26=Soft', '50=Round'))
            </StackPanel>

            <StackPanel x:Name="Tab_more" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Sub}" Margin="0,0,0,12" Text="The rest of how a clip looks."/>
$(Get-SegRow 'Captions' 'captionSize' @('S=Small', 'M=Medium', 'L=Large') 'How big the words you say are on a clip. Medium is capital letters about 80 pixels tall on a full-height clip. All three stay clear of the buttons the apps draw over a video. Not shown in the preview.')
$(Get-SegRow 'Appears' 'firstFrame' @('yes=On frame one', 'no=Drops in') 'On frame one: the cover is there on the very first frame, which is the picture your profile page shows. Drops in: it arrives a moment after the video starts, so the page shows the bare video.')
$(Get-SegRow 'Emoji' 'emoji' @('sticker=Sticker', 'plain=Plain') 'Sticker: bigger, tilted, richer colour with a dark cartoon edge. Plain: the standard emoji in line with the words.')
$(Get-SegRow 'You' 'camPlace' @('band=Box', 'left=Left', 'centre=Middle', 'right=Right') 'Where you go when your camera was recorded on its own (Home, Record my camera on its own): cut out of your green screen and placed over the full picture. Box keeps the old camera box on top. Not shown in the preview.')
$(Get-SegRow 'Your size' 'camSize' @('S=Small', 'M=Medium', 'L=Large'))
            </StackPanel>
          </Grid>
        </Border>

        <Grid Margin="4,8,4,8">
          <Expander x:Name="FoldChecks" Style="{StaticResource Fold}" Header="Page check" IsExpanded="False">
            <Border Style="{StaticResource Group}" Padding="16,12,6,4" Height="188"><ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel x:Name="Checks"/></ScrollViewer></Border>
          </Expander>
          <TextBlock x:Name="CheckCount" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Sub)" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,9,0,0" IsHitTestVisible="False" Text=""/>
        </Grid>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
$bc = New-Object Windows.Media.BrushConverter
$script:b = Get-Brand; $script:loading = $false; $script:dirty = $false
$script:samples = $null; $script:pv = $null; $script:pvWanted = $false; $script:pvDir = Join-Path $env:TEMP 'clip-brand-preview'
$segGroups = 'size', 'caps', 'shape', 'round', 'tilt', 'emoji', 'position', 'firstFrame', 'camPlace', 'camSize', 'captionSize', 'treat', 'numbering'
function Get-Radios([string]$group) { $out = @(); $stack = New-Object Collections.Stack; $stack.Push((N 'Page')); while ($stack.Count) { $e = $stack.Pop(); if ($e -is [Windows.Controls.RadioButton]) { if ($e.GroupName -eq $group) { $out += $e }; continue }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } }; return $out }
$script:radios = @{}
function Read-Xaml([string]$x) { return $global:ClipXaml.Parse($x) }

# ---------- form <-> brand ----------
function Set-Value([string]$group, $value) {
    $want = if ($value -is [bool]) { if ($value) { 'yes' } else { 'no' } } else { [string]$value }
    $rs = $script:radios[$group]; $hit = $rs | Where-Object { [string]$_.Tag -eq $want } | Select-Object -First 1
    if (-not $hit -and ($group -eq 'round' -or $group -eq 'tilt')) { $hit = $rs | Sort-Object { [Math]::Abs([double]$_.Tag - [double]$value) } | Select-Object -First 1 }
    foreach ($r in $rs) { $r.IsChecked = ($r -eq $hit) }
}
function Show-Swatches {
    foreach ($k in 'accent', 'ink', 'paper') {
        foreach ($el in (N "Sw_$k").Children) { $el.IsChecked = ([string]$el.Tag -ieq [string]$script:b[$k]) }
        if (-not (N "Hex_$k").IsKeyboardFocused) { (N "Hex_$k").Text = [string]$script:b[$k] }
    }
}
function Add-CheckRow($panel, [bool]$ok, [string]$text, [double]$width) {
    $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = New-Object Windows.Thickness 0, 0, 0, 8
    $dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 8; $dot.Height = 8; $dot.Margin = New-Object Windows.Thickness 0, 5, 8, 0; $dot.VerticalAlignment = 'Top'; $dot.Fill = $bc.ConvertFromString($(if ($ok) { $c.Faint } else { $c.Text }))      # calm: nothing on this page blocks a clip, so no green and no amber
    $tb = New-Object Windows.Controls.TextBlock; $tb.Text = $text; $tb.TextWrapping = 'Wrap'; $tb.Width = $width; $tb.FontSize = 12; $tb.LineHeight = 17; if (-not $ok) { $tb.FontWeight = 'SemiBold' }
    [void]$row.Children.Add($dot); [void]$row.Children.Add($tb); [void]$panel.Children.Add($row)
}
function Get-GridTitles {
    $t = @($script:samples | ForEach-Object { [string]$_.Title }); $s = ([string](N 'SampleBox').Text).Trim()
    if ($s -and $t.Count) { $t[0] = $s } elseif ($s) { $t = @($s) }
    return $t
}
function Show-Checks {
    $p = N 'Checks'; $p.Children.Clear()
    $all = @(Test-BrandCohesion $script:b (Get-GridTitles) $script:b.recent); $fix = @($all | Where-Object { -not $_.Ok })
    foreach ($it in ($fix + @($all | Where-Object { $_.Ok }))) { Add-CheckRow $p ([bool]$it.Ok) $(if ($it.Ok) { $it.Good } else { $it.Bad }) 336 }      # what needs fixing comes first
    $cc = N 'CheckCount'; $cc.Text = if ($fix.Count) { "$($fix.Count) to fix" } else { "All $($all.Count) pass" }; $cc.Foreground = $bc.ConvertFromString($c.Sub); if ($fix.Count) { (N 'FoldChecks').IsExpanded = $true }      # shut while everything passes, open by itself when something needs fixing
    $q = N 'PaletteChecks'; $q.Children.Clear()
    foreach ($it in (Test-BrandPalette $script:b)) { Add-CheckRow $q ([bool]$it.Ok) $(if ($it.Ok) { $it.Good } else { $it.Bad }) 342 }
}
# The sentence under the kits: the kit the pointer is on, else the kit in use, else that this brand is the creator's own mix.
function Show-KitSays([string]$kit) {
    if (-not $kit) { $kit = [string]$script:b.kit }
    if ($kit -and $script:BrandKits.Contains($kit)) { $k = $script:BrandKits[$kit]; (N 'KitSays').Text = "$($k.label). $($k.says) $($script:BrandTypePairs[$k.pair].label) type on the $($script:CoverTemplates[$k.template].label) cover." }
    else { (N 'KitSays').Text = 'Your own mix. A kit replaces the colours, the lettering and the cover; your name, handle and series stay.' }
}
function Show-Thumbs {
    foreach ($t in $script:CoverTemplates.Keys) { try { (N "Th_$t").Content = Read-Xaml (Get-ThumbXaml $t ([string]$script:b.accent) ([string]$script:b.ink) ([string]$script:b.paper)) } catch { Add-SilentError $_ } }
}
function Show-Mark {
    $mono = Get-BrandMonogram ([string]$script:b.name) ([string]$script:b.handle); $logo = [string]$script:b.logo; $hasLogo = ($logo -and (Test-Path -LiteralPath $logo))
    $disc = N 'MarkDisc'; $txt = N 'MarkText'; $img = N 'MarkLogo'
    if ($hasLogo) {
        try { $bi = New-Object Windows.Media.Imaging.BitmapImage; $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.DecodePixelWidth = 168; $bi.UriSource = New-Object Uri $logo; $bi.EndInit(); $bi.Freeze(); $ib = New-Object Windows.Media.ImageBrush $bi; $ib.Stretch = 'UniformToFill'; $img.Fill = $ib; $img.Visibility = 'Visible'; $txt.Text = '' } catch { $hasLogo = $false }
    }
    if (-not $hasLogo) {
        $img.Visibility = 'Collapsed'; $txt.Text = $mono
        if ($mono) { $disc.Background = $bc.ConvertFromString([string]$script:b.accent); $txt.Foreground = $bc.ConvertFromString((Get-ReadableOn ([string]$script:b.accent) ([string]$script:b.ink) ([string]$script:b.paper))) } else { $disc.Background = $bc.ConvertFromString($c.Sec) }
        $pk = [string]$script:b.pair; if ($pk -and $script:BrandTypePairs.Contains($pk)) { try { $tmp = Read-Xaml "<TextBlock xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' $((Get-PairFontXaml $pk).Head)/>"; $txt.FontFamily = $tmp.FontFamily; $txt.FontWeight = $tmp.FontWeight } catch { Add-SilentError $_ } }
    }
    (N 'LogoClear').Visibility = if ($hasLogo) { 'Visible' } else { 'Collapsed' }
    (N 'MarkNote').Text = if ($hasLogo) { 'Your logo. Keep the file where it is: the covers read it from there.' } elseif ($mono) { 'A monogram made from your name, in your accent. Or use a logo: a square picture works best.' } else { 'Type a name and you get a monogram. Or use a logo: a square picture works best.' }
}
function Show-Form {
    $script:loading = $true
    foreach ($g in 'size', 'shape', 'round', 'tilt', 'emoji', 'position', 'camPlace', 'camSize', 'captionSize', 'treat', 'numbering') { Set-Value $g $script:b[$g] }
    Set-Value 'caps' ([bool]$script:b.caps); Set-Value 'firstFrame' ([bool]$script:b.firstFrame)
    foreach ($k in $script:BrandKits.Keys) { (N "Kit_$k").IsChecked = ([string]$script:b.kit -eq $k) }
    foreach ($k in $script:CoverTemplates.Keys) { (N "Tpl_$k").IsChecked = ([string]$script:b.template -eq $k) }
    foreach ($k in $pairNames) { (N "Pair_$k").IsChecked = ([string]$script:b.pair -eq $k) }
    foreach ($pr in @(@('NameBox', 'name'), @('HandleBox', 'handle'), @('SeriesBox', 'series'))) { if (-not (N $pr[0]).IsKeyboardFocused) { (N $pr[0]).Text = [string]$script:b[$pr[1]] } }
    if (-not (N 'NextBox').IsKeyboardFocused) { (N 'NextBox').Text = [string]$script:b.nextNumber }
    (N 'SeriesOn').IsChecked = [bool]$script:b.seriesOn; (N 'MarkOn').IsChecked = [bool]$script:b.markOn; (N 'SignOn').IsChecked = [bool]$script:b.sign
    $classic = ([string]$script:b.template -eq 'classic')
    (N 'ClassicOptions').Visibility = if ($classic) { 'Visible' } else { 'Collapsed' }; (N 'TemplateOptions').Visibility = if ($classic) { 'Collapsed' } else { 'Visible' }
    (N 'SeriesBox').IsEnabled = [bool]$script:b.seriesOn; (N 'NextBox').IsEnabled = ([string]$script:b.numbering -eq 'auto')
    Show-Swatches; Show-Thumbs; Show-Mark; Show-KitSays ''
    $script:loading = $false
}
function Update-Look {      # something changed: show it, redo the checks, ask for a fresh picture of the page
    Show-Form; Show-Checks
    if (-not $script:loading) { $script:dirty = $true; (N 'StatusText').Text = 'Not saved yet.' }
    $script:pvWanted = $true
}
function Set-Colour([string]$key, [string]$hex) {
    if ($hex -notmatch '^#[0-9A-Fa-f]{6}$') { return }
    $script:b = Set-BrandPaletteColour $script:b $key $hex; Update-Look
}
function Show-Tab([string]$name) {
    foreach ($t in $tabs) { (N "Tab_$($t[0])").Visibility = if ($t[0] -eq $name) { 'Visible' } else { 'Collapsed' }; (N "TabBtn_$($t[0])").IsChecked = ($t[0] -eq $name) }
}

# ---------- build the swatches and wire the controls ----------
foreach ($role in $roles) {
    $k = $role[0]; $panel = N "Sw_$k"
    foreach ($hex in $swatches[$k]) {
        $sw = New-Object Windows.Controls.RadioButton; $sw.Style = $win.FindResource('Dot'); $sw.GroupName = "sw_$k"; [Windows.Automation.AutomationProperties]::SetName($sw, "$($role[1]) $hex")
        $sw.Background = $bc.ConvertFromString($hex); $sw.Tag = $hex; $sw.ToolTip = $hex
        $sw.Add_Checked({ param($src, $e) if ($script:loading) { return }; Set-Colour ($src.GroupName -replace '^sw_', '') ([string]$src.Tag) })
        [void]$panel.Children.Add($sw)
    }
    (N "Hex_$k").Tag = $k
    (N "Hex_$k").Add_TextChanged({ param($src, $e) if (-not $script:loading -and $src.IsKeyboardFocused) { $t = ([string]$src.Text).Trim(); if ($t -match '^[0-9A-Fa-f]{6}$') { $t = "#$t" }; if ($t -match '^#[0-9A-Fa-f]{6}$' -and $t -ine [string]$script:b[[string]$src.Tag]) { Set-Colour ([string]$src.Tag) $t } } })
}
foreach ($k in $script:BrandKits.Keys) {
    $kit = $script:BrandKits[$k]; try { (N "KitTh_$k").Content = Read-Xaml (Get-ThumbXaml ([string]$kit.template) ([string]$kit.accent) ([string]$kit.ink) ([string]$kit.paper)) } catch { Add-SilentError $_ }
    (N "Kit_$k").Add_MouseEnter({ param($src, $e) Show-KitSays ([string]$src.Tag) }); (N "Kit_$k").Add_MouseLeave({ Show-KitSays '' })
    (N "Kit_$k").Add_Checked({ param($src, $e) if ($script:loading) { return }; $script:b = Set-BrandKit $script:b ([string]$src.Tag); Update-Look })
}
foreach ($k in $script:CoverTemplates.Keys) {
    (N "Tpl_$k").Add_Checked({ param($src, $e) if ($script:loading) { return }; $script:b.template = [string]$src.Tag; $script:b.kit = ''; $script:b = Sync-BrandLegacy $script:b; Update-Look })
}
foreach ($k in $pairNames) { (N "Pair_$k").Add_Checked({ param($src, $e) if ($script:loading) { return }; $script:b = Set-BrandPair $script:b ([string]$src.Tag); Update-Look }) }
foreach ($t in $tabs) { (N "TabBtn_$($t[0])").Add_Checked({ param($src, $e) Show-Tab ([string]$src.Tag) }) }
foreach ($g in $segGroups) {
    $script:radios[$g] = @(Get-Radios $g)
    foreach ($r in $script:radios[$g]) {
        $r.Add_Checked({ param($src, $e)
            if ($script:loading) { return }
            $g2 = [string]$src.GroupName; $v = [string]$src.Tag
            switch ($g2) { 'caps' { $script:b.caps = ($v -eq 'yes') } 'firstFrame' { $script:b.firstFrame = ($v -eq 'yes') } 'round' { $script:b.round = [int]$v } 'tilt' { $script:b.tilt = [double]$v } default { $script:b[$g2] = $v } }
            if ($g2 -eq 'shape') { $script:b.highlightText = if ($v -eq 'outline') { [string]$script:b.highlight } else { Get-ReadableOn ([string]$script:b.highlight) ([string]$script:b.ink) ([string]$script:b.paper) } }
            if ('treat', 'caps', 'round' -contains $g2) { $script:b.kit = '' }
            Update-Look })
    }
}
foreach ($pr in @(@('NameBox', 'name'), @('HandleBox', 'handle'), @('SeriesBox', 'series'))) {
    (N $pr[0]).Tag = $pr[1]
    (N $pr[0]).Add_TextChanged({ param($src, $e) if (-not $script:loading -and $src.IsKeyboardFocused) { $v = ([string]$src.Text).Trim(); if ([string]$src.Tag -eq 'handle') { $v = $v.TrimStart('@') }; $script:b[[string]$src.Tag] = $v; Update-Look } })
}
(N 'NextBox').Add_TextChanged({ param($src, $e) if (-not $script:loading -and $src.IsKeyboardFocused) { $n = 0; if ([int]::TryParse(([string]$src.Text).Trim(), [ref]$n) -and $n -ge 1) { $script:b.nextNumber = $n; $script:b.nextNumberSet = $true; Update-Look } } })
# A switch answers to being switched (mouse, keyboard or a screen reader), either way.
$onSeries = { if ($script:loading) { return }; $script:b.seriesOn = [bool](N 'SeriesOn').IsChecked; Update-Look; if ($script:b.seriesOn) { [void](N 'SeriesBox').Focus() } }
$onMark = { if ($script:loading) { return }; $script:b.markOn = [bool](N 'MarkOn').IsChecked; Update-Look }
$onSign = { if ($script:loading) { return }; $script:b.sign = [bool](N 'SignOn').IsChecked; Update-Look }
(N 'SeriesOn').Add_Checked($onSeries); (N 'SeriesOn').Add_Unchecked($onSeries)
(N 'MarkOn').Add_Checked($onMark); (N 'MarkOn').Add_Unchecked($onMark)
(N 'SignOn').Add_Checked($onSign); (N 'SignOn').Add_Unchecked($onSign)
(N 'LogoButton').Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog; $dlg.Title = 'Choose your logo'; $dlg.Filter = 'Pictures|*.png;*.jpg;*.jpeg;*.webp;*.bmp'
    if ($dlg.ShowDialog()) { $script:b.logo = [string]$dlg.FileName; Update-Look }
})
(N 'LogoClear').Add_Click({ $script:b.logo = ''; Update-Look })
(N 'SampleBox').Add_TextChanged({ if (-not $script:loading) { Show-Checks; $script:pvWanted = $true } })
(N 'SaveButton').Add_Click({ Save-Look })
(N 'ResetButton').Add_Click({ $script:b = Get-Brand; Show-Form; Show-Checks; $script:dirty = $false; (N 'StatusText').Text = 'Back to the saved brand.'; $script:pvWanted = $true })
function Save-Look {
    Save-Brand $script:b; $script:b = Get-Brand; $script:dirty = $false
    Write-Log "brand saved ($($script:b.template) cover, $(if ($script:b.pair) { $script:b.pair } else { $script:b.font }) type, accent $($script:b.accent)$(if ($script:b.seriesOn) { ', in a series' })$(if ($script:b.firstFrame) { ', on frame one' }))"
    (N 'StatusText').Text = 'Saved. Every clip made from now on gets this brand. To put it on a clip you already made, make that clip again.'
}

# ---------- the picture of the page: drawn in the background, shown when ready ----------
function Show-PreviewFile([string]$png) {
    try { $bi = New-Object Windows.Media.Imaging.BitmapImage; $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.UriSource = New-Object Uri $png; $bi.EndInit(); $bi.Freeze(); (N 'PreviewImage').Source = $bi; (N 'PreviewNote').Text = ''; (N 'StageEmpty').Visibility = 'Collapsed' } catch { Show-StageEmpty }
}
# No picture could be drawn (Edge is not on this PC): say so on the stage, in its own colours.
function Show-StageEmpty {
    if ((N 'PreviewImage').Source) { return }
    try {
        $cs = $c.Clone(); $cs.Text = $c.StageText; $cs.Sub = $c.StageSub; $cs.Sec = $c.StageChip
        (N 'StageEmpty').Content = Read-Xaml (Get-ClipEmptyXaml $cs 'E8B9' 'Your page cannot be drawn on this PC' 'The picture is drawn with Microsoft Edge, which was not found. Your brand is still saved, and clips get the plain headline box.')
        (N 'StageEmpty').Visibility = 'Visible'; (N 'PreviewNote').Text = ''
    } catch { (N 'PreviewNote').Text = 'Your page could not be drawn.' }
}
function Get-Samples { if (-not $script:samples) { $script:samples = Get-BrandSamples 9 }; return $script:samples }
$pvTimer = New-Object Windows.Threading.DispatcherTimer; $pvTimer.Interval = [TimeSpan]::FromMilliseconds(220)
$pvTimer.Add_Tick({
    if ($script:pv) {
        if ($script:pv.Proc -and -not $script:pv.Proc.HasExited -and ((Get-Date) - $script:pv.Started).TotalSeconds -lt 25) { return }
        if (Test-Path $script:pv.Png) { Show-PreviewFile $script:pv.Png } else { Show-StageEmpty }
        Remove-Item $script:pv.Png, $script:pv.Html -Force -ErrorAction SilentlyContinue; $script:pv = $null
    }
    if (-not $script:pvWanted) { return }
    $script:pvWanted = $false
    New-Item -ItemType Directory -Force $script:pvDir | Out-Null
    $png = Join-Path $script:pvDir ([Guid]::NewGuid().ToString('N') + '.png')
    try { $script:pv = New-BrandPreview $script:b $png (Get-Samples) ([string](N 'SampleBox').Text).Trim() -NoWait; $script:pv.Started = Get-Date } catch { $script:pv = $null; Add-SilentError $_ }
})
# Draws the picture now and waits for it: for a page that is being drawn to a file rather than shown.
function Show-PreviewNow {
    New-Item -ItemType Directory -Force $script:pvDir | Out-Null
    $png = Join-Path $script:pvDir ([Guid]::NewGuid().ToString('N') + '.png')
    try { if (New-BrandPreview $script:b $png (Get-Samples) '') { Show-PreviewFile $png } else { Show-StageEmpty } } catch { Add-SilentError $_; Show-StageEmpty }
    Remove-Item $png -Force -ErrorAction SilentlyContinue
}

[void](Get-Samples)
$firstTab = [string]$env:CLIPSTUDIO_BRAND_TAB; if (-not (@($tabs | ForEach-Object { $_[0] }) -contains $firstTab)) { $firstTab = if (Test-Path $script:BrandFile) { 'cover' } else { 'kits' } }
Show-Form; Show-Checks; Show-Tab $firstTab; (N 'StatusText').Text = ''
$drawNow = [bool](@([Environment]::GetCommandLineArgs()) -contains '-Preview')      # the window is being drawn to a file

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { if (-not $script:dirty) { $script:b = Get-Brand; Show-Form; Show-Checks }; if ($drawNow) { Show-PreviewNow; return }; $script:pvWanted = $true; $pvTimer.Start() }
    function Leave-Page { $pvTimer.Stop(); if ($script:dirty) { Save-Look } }      # leaving the tab keeps the brand you designed
    function Close-Page { $pvTimer.Stop(); if ($script:dirty) { try { Save-Look } catch { Add-SilentError $_ } } }
    return
}
if ($Preview) {
    Show-PreviewNow
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    return
}
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
$script:pvWanted = $true; $pvTimer.Start()
[void]$win.ShowDialog()
