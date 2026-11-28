# The one place Clip Studio's look is defined: colours, sizes, and the shared controls every page uses.
# A page does:
#     . (Join-Path $PSScriptRoot 'Theme.ps1'); $c = Get-ClipTheme
#     <Window.Resources>$(Get-ClipThemeXaml $c)</Window.Resources>
# and never types a colour of its own. To change how the whole app looks, change this file only.
#
# The rules the look follows (keep to them when adding a page):
#   Spacing   4, 8, 12, 16, 24, 32 only
#   Type      12 small, 14 body, 17 section, 24 page title; typefaces come from $c.Font, $c.FontDisplay, $c.FontBrand
#   Corners   8 fields, 12 panels, full round buttons, 16 the window
#   Buttons   one height (40), or 32 in a toolbar (PillS, BlueS, RedS); ONE accent button per page, the next thing to do; red only for destroying
#   Icons     Segoe Fluent Icons on every action button, set with Tag="&#x....;"
#   Colour    the accent is for the next action and for "on"; green is only for "ready" and "new"
# ASCII-only source.

$script:ClipSkins = @{
    # name = @{ dark = @{...}; light = @{...} }   only the accent family differs between skins
    studio = @{ Accent = '#FF6D4AFF'; AccentHover = '#FF8266FF'; AccentText = '#FFFFFFFF'; Focus = '#FF9D86FF'; SelDark = '#FF2B2744'; SelLight = '#FFE9E4FF' }
    ocean  = @{ Accent = '#FF0A6BEB'; AccentHover = '#FF2F86F5'; AccentText = '#FFFFFFFF'; Focus = '#FF6FB1FF'; SelDark = '#FF1D2C45'; SelLight = '#FFDCEBFF' }
    volt   = @{ Accent = '#FFC8FF2E'; AccentHover = '#FFD8FF66'; AccentText = '#FF10130A'; Focus = '#FFE4FF94'; SelDark = '#FF2B3314'; SelLight = '#FFEFFBC8' }
}

# The colours, by job. Every page reads these names; none of them is a colour a page may type itself.
function Get-ClipTheme([string]$Skin) {
    if (-not $Skin) { $Skin = [string]$env:CLIPSTUDIO_SKIN }
    if (-not $Skin) {
        try { $f = Join-Path $PSScriptRoot 'settings.json'; if (Test-Path $f) { $j = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.skin) { $Skin = [string]$j.skin } } } catch { $Skin = '' }
    }
    if (-not $Skin -or -not $script:ClipSkins.ContainsKey($Skin.ToLower())) { $Skin = 'studio' }
    $a = $script:ClipSkins[$Skin.ToLower()]
    $light = $false
    try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { $light = $false }
    if ($env:CLIPSTUDIO_LIGHT) { $light = ($env:CLIPSTUDIO_LIGHT -eq '1') }     # lets a page be drawn in either mode without changing Windows
    if ($light) {
        $c = @{ Top = '#FFFFFFFF'; Bottom = '#FFF5F5F8'; Text = '#FF17171A'; Sub = '#FF5A5A66'; Faint = '#FF8B8B96'
                Group = '#FFF0F1F4'; Hair = '#FFE0E1E6'; Track = '#FFE6E7EC'; SegOn = '#FFFFFFFF'
                Field = '#FFFFFFFF'; FieldBorder = '#FFD3D4DB'; Rim1 = '#FFD9DAE0'; Rim2 = '#FFE6E7EC'; Sheen = '#00FFFFFF'
                Sec = '#FFE9EAEE'; SecBorder = '#FFD3D4DB'; Sel = $a.SelLight; SwitchOff = '#FFC9CAD2'; Stage = '#FF0B0B0D'
                Good = '#FF1E9E45'; GoodText = '#FFFFFFFF'; Bad = '#FFD92D20'; Warn = '#FFB86E00' }
    } else {
        $c = @{ Top = '#FF17171C'; Bottom = '#FF101014'; Text = '#FFF4F4F6'; Sub = '#FFA3A3AD'; Faint = '#FF74747E'
                Group = '#FF1D1D23'; Hair = '#FF2B2B33'; Track = '#FF26262D'; SegOn = '#FF3C3C47'
                Field = '#FF121216'; FieldBorder = '#FF34343D'; Rim1 = '#FF3A3A44'; Rim2 = '#FF26262D'; Sheen = '#00FFFFFF'
                Sec = '#FF2A2A32'; SecBorder = '#FF3A3A44'; Sel = $a.SelDark; SwitchOff = '#FF3C3C47'; Stage = '#FF08080A'
                Good = '#FF30D158'; GoodText = '#FF06250F'; Bad = '#FFFF6B61'; Warn = '#FFFFB020' }
    }
    $c.Accent = $a.Accent; $c.AccentHover = $a.AccentHover; $c.AccentText = $a.AccentText; $c.Focus = $a.Focus
    $c.Light = $light; $c.Skin = $Skin.ToLower()
    # A stage is the dark surface a clip or a cover is shown on. It is dark in both modes, so it has its own text colours.
    $c.StageText = '#FFF4F4F6'; $c.StageSub = '#FFA3A3AD'; $c.StageChip = '#FF1D1D23'
    # Typefaces. Text is the cut made for small sizes; Display is for 20 px and up; Brand is the wordmark.
    # Each falls back to the next name when a PC does not have it.
    $c.Font = 'Segoe UI Variable Text, Segoe UI'; $c.FontDisplay = 'Segoe UI Variable Display, Segoe UI'; $c.FontBrand = 'Archivo Black, Segoe UI Variable Display, Segoe UI'
    # Inter ships with the app in the Fonts folder (open licence, see Fonts\OFL.txt). When it is there it is the app's typeface.
    $fontDir = Join-Path $PSScriptRoot 'Fonts'
    if (Test-Path (Join-Path $fontDir 'Inter-Regular.ttf')) { $u = ([Uri]($fontDir + '\')).AbsoluteUri; $c.Font = "$u#Inter, $($c.Font)"; $c.FontDisplay = "$u#Inter, $($c.FontDisplay)" }
    # older names some windows still read
    $c.Bg = $c.Bottom; $c.Panel = $c.Group; $c.Border = $c.FieldBorder; $c.Chip = $c.Sec
    return $c
}

# The shared controls, as XAML to put inside <Window.Resources>. -Without names any a page still defines itself.
function Get-ClipThemeXaml([hashtable]$c, [string[]]$Without) {
    $icon = 'Segoe Fluent Icons, Segoe MDL2 Assets'
    $s = [ordered]@{}
    $s.Focus = @"
<Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Border BorderBrush="$($c.Focus)" BorderThickness="2" CornerRadius="23" Margin="-3" SnapsToDevicePixels="True"/></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key="FocusBox"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Border BorderBrush="$($c.Focus)" BorderThickness="2" CornerRadius="10" Margin="-2" SnapsToDevicePixels="True"/></ControlTemplate></Setter.Value></Setter></Style>
"@
    $s.Head = "<Style x:Key=`"Head`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"12`"/><Setter Property=`"FontWeight`" Value=`"SemiBold`"/><Setter Property=`"Foreground`" Value=`"$($c.Sub)`"/><Setter Property=`"Margin`" Value=`"4,0,0,8`"/></Style>"
    $s.Sub = "<Style x:Key=`"Sub`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"12`"/><Setter Property=`"Foreground`" Value=`"$($c.Sub)`"/><Setter Property=`"TextWrapping`" Value=`"Wrap`"/></Style>"
    $s.Note = "<Style x:Key=`"Note`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"12`"/><Setter Property=`"Foreground`" Value=`"$($c.Sub)`"/><Setter Property=`"TextWrapping`" Value=`"Wrap`"/><Setter Property=`"Margin`" Value=`"4,8,4,0`"/><Setter Property=`"LineHeight`" Value=`"17`"/></Style>"
    $s.Title = "<Style x:Key=`"Title`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"24`"/><Setter Property=`"FontFamily`" Value=`"$($c.FontDisplay)`"/><Setter Property=`"FontWeight`" Value=`"SemiBold`"/><Setter Property=`"Foreground`" Value=`"$($c.Text)`"/></Style>"
    $s.Group = "<Style x:Key=`"Group`" TargetType=`"Border`"><Setter Property=`"CornerRadius`" Value=`"12`"/><Setter Property=`"Background`" Value=`"$($c.Group)`"/><Setter Property=`"BorderBrush`" Value=`"$($c.Hair)`"/><Setter Property=`"BorderThickness`" Value=`"1`"/><Setter Property=`"Padding`" Value=`"16,12`"/></Style>"
    $s.Hair = "<Style x:Key=`"Hair`" TargetType=`"Border`"><Setter Property=`"Height`" Value=`"1`"/><Setter Property=`"Background`" Value=`"$($c.Hair)`"/></Style>"
    $s.Pill = @"
<Style x:Key="Pill" TargetType="Button">
  <Setter Property="Height" Value="40"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$($c.Sec)"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Grid x:Name="g" RenderTransformOrigin="0.5,0.5">
      <Grid.RenderTransform><ScaleTransform ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
      <Border x:Name="b" CornerRadius="20" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="12,0,12,1">
        <TextBlock x:Name="ico" Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" FontFamily="$icon" FontSize="15" FontWeight="Normal" VerticalAlignment="Center" Margin="0,1,6,0"/>
        <ContentPresenter VerticalAlignment="Center"/>
      </StackPanel>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="Tag" Value="{x:Null}"><Setter TargetName="ico" Property="Visibility" Value="Collapsed"/></Trigger>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger>
      <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.7"/><Setter TargetName="g" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.97" ScaleY="0.97"/></Setter.Value></Setter></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.38"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="Btn" TargetType="Button" BasedOn="{StaticResource Pill}"/>
<Style x:Key="Blue" TargetType="Button" BasedOn="{StaticResource Pill}">
  <Setter Property="Foreground" Value="$($c.AccentText)"/><Setter Property="BorderBrush" Value="$($c.Accent)"/><Setter Property="Background" Value="$($c.Accent)"/>
  <Setter Property="Effect"><Setter.Value><DropShadowEffect Color="$($c.Accent)" BlurRadius="18" ShadowDepth="0" Opacity="0.45"/></Setter.Value></Setter>
  <Style.Triggers><Trigger Property="IsEnabled" Value="False"><Setter Property="Effect" Value="{x:Null}"/></Trigger></Style.Triggers>
</Style>
<Style x:Key="Red" TargetType="Button" BasedOn="{StaticResource Pill}"><Setter Property="Foreground" Value="$($c.Bad)"/></Style>
<Style x:Key="PillS" TargetType="Button" BasedOn="{StaticResource Pill}"><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="12"/></Style>
<Style x:Key="BlueS" TargetType="Button" BasedOn="{StaticResource Blue}"><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="12"/></Style>
<Style x:Key="RedS" TargetType="Button" BasedOn="{StaticResource Red}"><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="12"/></Style>
"@
    $s.Round = @"
<Style x:Key="Round" TargetType="Button">
  <Setter Property="Width" Value="32"/><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="16"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$($c.Sec)"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Grid><Border x:Name="b" CornerRadius="16" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,0,0,2"/></Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.8"/></Trigger>
      <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.6"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Seg = @"
<Style x:Key="Seg" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Padding" Value="9,6"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Border x:Name="b" CornerRadius="8" Background="Transparent" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="$($c.Text)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.SegOn)"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    # Dot: one colour among a few. A disc of the colour (the control's Background) with a ring that lights when chosen.
    $s.Dot = @"
<Style x:Key="Dot" TargetType="RadioButton">
  <Setter Property="Width" Value="24"/><Setter Property="Height" Value="24"/><Setter Property="Margin" Value="0,0,2,0"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Grid Background="Transparent"><Ellipse x:Name="ring" Stroke="Transparent" StrokeThickness="2"/><Ellipse Margin="4" Fill="{TemplateBinding Background}" Stroke="$($c.SecBorder)" StrokeThickness="1"/></Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="ring" Property="Stroke" Value="$($c.SecBorder)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="ring" Property="Stroke" Value="$($c.Accent)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    # Pick: one choice among a few that each need a picture (a kit, a cover template, a type pair). A card that lights when chosen.
    $s.Pick = @"
<Style x:Key="Pick" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Padding" Value="8"/><Setter Property="Margin" Value="0,0,8,8"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Border x:Name="b" CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1.5" Padding="{TemplateBinding Padding}"><ContentPresenter/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/><Setter TargetName="b" Property="BorderBrush" Value="$($c.Accent)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Switch = @"
<Style x:Key="Switch" TargetType="CheckBox">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
    <Grid Background="Transparent">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <ContentPresenter VerticalAlignment="Center" Margin="0,4,16,4"/>
      <Grid Grid.Column="1" Width="44" Height="26" VerticalAlignment="Center">
        <Border x:Name="track" CornerRadius="13" Background="$($c.SwitchOff)"/>
        <Border x:Name="thumb" Width="20" Height="20" CornerRadius="10" Background="White" HorizontalAlignment="Left" Margin="3,0,3,0"/>
      </Grid>
    </Grid>
    <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="track" Property="Background" Value="$($c.Accent)"/><Setter TargetName="thumb" Property="HorizontalAlignment" Value="Right"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="Sw" TargetType="CheckBox">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
    <StackPanel Orientation="Horizontal" Background="Transparent">
      <Grid Width="36" Height="22" VerticalAlignment="Center" Margin="0,0,8,0">
        <Border x:Name="track" CornerRadius="11" Background="$($c.SwitchOff)"/>
        <Border x:Name="thumb" Width="16" Height="16" CornerRadius="8" Background="White" HorizontalAlignment="Left" Margin="3,0,3,0"/>
      </Grid>
      <ContentPresenter VerticalAlignment="Center"/>
    </StackPanel>
    <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="track" Property="Background" Value="$($c.Accent)"/><Setter TargetName="thumb" Property="HorizontalAlignment" Value="Right"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Tick = @"
<Style x:Key="Tick" TargetType="CheckBox">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontSize" Value="12"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
    <StackPanel Orientation="Horizontal" Background="Transparent">
      <Border x:Name="box" Width="18" Height="18" CornerRadius="9" Background="$($c.Track)" BorderBrush="$($c.SecBorder)" BorderThickness="1" VerticalAlignment="Center">
        <TextBlock x:Name="mark" Text="&#xE73E;" FontFamily="$icon" FontSize="10" Foreground="$($c.AccentText)" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
      </Border>
      <ContentPresenter VerticalAlignment="Center" Margin="6,0,0,0"/>
    </StackPanel>
    <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="box" Property="Background" Value="$($c.Accent)"/><Setter TargetName="box" Property="BorderBrush" Value="$($c.Accent)"/><Setter TargetName="mark" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Item = @"
<Style x:Key="Item" TargetType="ListBoxItem">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Margin" Value="0,0,0,4"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
    <Border x:Name="b" CornerRadius="10" Padding="12,8" Background="Transparent" BorderThickness="1" BorderBrush="Transparent"><ContentPresenter/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/></Trigger>
      <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/><Setter TargetName="b" Property="BorderBrush" Value="$($c.Accent)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.CardItem = @"
<Style x:Key="CardItem" TargetType="ListBoxItem">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Margin" Value="0,0,8,8"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
    <Border x:Name="b" CornerRadius="12" Padding="6" Background="$($c.Group)" BorderThickness="1.5" BorderBrush="$($c.Hair)"><ContentPresenter/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/></Trigger>
      <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/><Setter TargetName="b" Property="BorderBrush" Value="$($c.Accent)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Fold = @"
<Style x:Key="Fold" TargetType="Expander">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Expander">
    <StackPanel>
      <ToggleButton IsChecked="{Binding IsExpanded, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}" Cursor="Hand" FocusVisualStyle="{StaticResource FocusBox}" HorizontalAlignment="Stretch">
        <ToggleButton.Template><ControlTemplate TargetType="ToggleButton">
          <Border Background="Transparent" Padding="4,8">
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="chev" Text="&#xE76C;" FontFamily="$icon" FontSize="10" Foreground="$($c.Sub)" VerticalAlignment="Center" Margin="0,1,8,0" RenderTransformOrigin="0.5,0.5"><TextBlock.RenderTransform><RotateTransform Angle="0"/></TextBlock.RenderTransform></TextBlock>
              <ContentPresenter VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="chev" Property="RenderTransform"><Setter.Value><RotateTransform Angle="90"/></Setter.Value></Setter></Trigger></ControlTemplate.Triggers>
        </ControlTemplate></ToggleButton.Template>
        <TextBlock Text="{Binding Header, RelativeSource={RelativeSource AncestorType=Expander}}" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Sub)"/>
      </ToggleButton>
      <ContentPresenter x:Name="body" Visibility="Collapsed" Margin="0,0,0,8"/>
    </StackPanel>
    <ControlTemplate.Triggers><Trigger Property="IsExpanded" Value="True"><Setter TargetName="body" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Txt = @"
<Style x:Key="Txt" TargetType="TextBox">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="CaretBrush" Value="$($c.Text)"/><Setter Property="FontSize" Value="14"/><Setter Property="MinHeight" Value="36"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
    <Border x:Name="b" CornerRadius="8" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1"><ScrollViewer x:Name="PART_ContentHost" Margin="8,6"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="$($c.Focus)"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Num = @"
<Style x:Key="Num" TargetType="TextBox">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="CaretBrush" Value="$($c.Text)"/><Setter Property="FontSize" Value="14"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
  <Setter Property="TextAlignment" Value="Center"/><Setter Property="Height" Value="32"/><Setter Property="MaxLength" Value="4"/><Setter Property="VerticalContentAlignment" Value="Center"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
    <Border x:Name="b" CornerRadius="8" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1"><ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Center" Margin="4,0"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="$($c.Focus)"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.ScrollBar = @"
<Style TargetType="ScrollBar">
  <Setter Property="Background" Value="Transparent"/><Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
    <Grid Background="Transparent"><Track x:Name="PART_Track" IsDirectionReversed="True">
      <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="$($c.SecBorder)" Margin="1,2"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
    </Track></Grid>
  </ControlTemplate></Setter.Value></Setter>
  <Style.Triggers><Trigger Property="Orientation" Value="Horizontal">
    <Setter Property="Width" Value="Auto"/><Setter Property="MinWidth" Value="0"/><Setter Property="Height" Value="8"/><Setter Property="MinHeight" Value="8"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
      <Grid Background="Transparent"><Track x:Name="PART_Track">
        <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="$($c.SecBorder)" Margin="2,1"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
      </Track></Grid>
    </ControlTemplate></Setter.Value></Setter>
  </Trigger></Style.Triggers>
</Style>
"@
    $s.ToolTip = @"
<Style TargetType="ToolTip">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontSize" Value="12"/><Setter Property="MaxWidth" Value="320"/><Setter Property="HasDropShadow" Value="True"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToolTip">
    <Border CornerRadius="8" Background="$($c.Sec)" BorderBrush="$($c.SecBorder)" BorderThickness="1" Padding="12,8"><ContentPresenter><ContentPresenter.Resources><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style></ContentPresenter.Resources></ContentPresenter></Border>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    # Stages: RailPick is one step of the stage rail (the node and its lines are its content; it lights when chosen).
    # StageRow is one row of a list that reads as a table: a hairline under it, an accent bar when chosen. Link is a small text link.
    $link = $(if ($c.Light) { $c.Accent } else { $c.Focus })
    $s.Stage = @"
<Style x:Key="RailPick" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Padding" Value="8"/>
  <Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="VerticalContentAlignment" Value="Top"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Grid>
      <Border x:Name="b" CornerRadius="12" Background="Transparent" BorderBrush="Transparent" BorderThickness="1"/>
      <ContentPresenter Margin="{TemplateBinding Padding}"/>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Track)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/><Setter TargetName="b" Property="BorderBrush" Value="$($c.Accent)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="StageRow" TargetType="ListBoxItem">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
    <Grid>
      <Border x:Name="b" Background="Transparent" BorderBrush="$($c.Hair)" BorderThickness="0,1,0,0" Padding="16,12"><ContentPresenter/></Border>
      <Border x:Name="bar" Width="3" HorizontalAlignment="Left" Background="Transparent"/>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Track)"/></Trigger>
      <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/><Setter TargetName="bar" Property="Background" Value="$($c.Accent)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="Link" TargetType="Button">
  <Setter Property="Foreground" Value="$link"/><Setter Property="FontSize" Value="12"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/>
  <Setter Property="HorizontalAlignment" Value="Left"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Border Background="Transparent" Padding="0,2"><TextBlock x:Name="t" Text="{TemplateBinding Content}" TextWrapping="Wrap"/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t" Property="TextDecorations" Value="Underline"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="t" Property="Opacity" Value="0.4"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $skip = @($Without | Where-Object { $_ })
    return (@($s.Keys | Where-Object { $skip -notcontains $_ } | ForEach-Object { $s[$_] }) -join "`r`n")
}

# One icon, as XAML, for places that are not a button (tabs, headings). $code is the four hex digits of the glyph.
function Get-ClipIconXaml([string]$code, [double]$size = 15, [string]$margin = '0,1,8,0') {
    return "<TextBlock Text=`"&#x$code;`" FontFamily=`"Segoe Fluent Icons, Segoe MDL2 Assets`" FontSize=`"$size`" VerticalAlignment=`"Center`" Margin=`"$margin`"/>"
}

# An empty state: one icon, one line, and an optional smaller line under it. For "nothing here yet" in a list or a preview.
function Get-ClipEmptyXaml([hashtable]$c, [string]$code, [string]$line, [string]$sub) {
    $x = "<StackPanel xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' HorizontalAlignment='Center' VerticalAlignment='Center' Margin='24'>" +
         "<Border Width='56' Height='56' CornerRadius='28' Background='$($c.Sec)' HorizontalAlignment='Center'><TextBlock Text='&#x$code;' FontFamily='Segoe Fluent Icons, Segoe MDL2 Assets' FontSize='22' Foreground='$($c.Sub)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
         "<TextBlock Text='$([Security.SecurityElement]::Escape($line))' FontSize='14' FontWeight='SemiBold' Foreground='$($c.Text)' TextAlignment='Center' TextWrapping='Wrap' Margin='0,12,0,0' MaxWidth='320'/>"
    if ($sub) { $x += "<TextBlock Text='$([Security.SecurityElement]::Escape($sub))' FontSize='12' Foreground='$($c.Sub)' TextAlignment='Center' TextWrapping='Wrap' Margin='0,4,0,0' MaxWidth='320'/>" }
    return $x + '</StackPanel>'
}

# What a thumbnail shows before its picture exists: a quiet tile with a film icon, never a black hole.
# $imageXaml is the <Image .../> to lay over it, or '' when there is no picture yet.
function Get-ClipThumbXaml([hashtable]$c, [double]$w, [double]$h, [string]$imageXaml, [double]$radius = 8) {
    $ph = "<TextBlock Text='&#xE714;' FontFamily='Segoe Fluent Icons, Segoe MDL2 Assets' FontSize='$([Math]::Round([Math]::Min($w, $h) * 0.3))' Foreground='$($c.Faint)' HorizontalAlignment='Center' VerticalAlignment='Center'/>"
    return "<Border Width='$w' Height='$h' CornerRadius='$radius' Background='$($c.Sec)' ClipToBounds='True'><Grid>$ph$imageXaml</Grid></Border>"
}

# ---------- stages: the rail node, the stage dot, the state chip ----------
# A stage is in one of a few states, and each state has ONE look wherever it is drawn (the rail, a clip's row of dots,
# a chip). "ready" is a clip waiting for your yes at Post: green, as "ready" is everywhere else in the app.
#   done            the accent, a tick          needs you    red, an exclamation mark
#   ready           green, the send arrow       held         amber, a pause mark
#   not done yet    grey, the stage's number    not used     grey and dashed
#   to do again     amber, the again arrow (a clip sent back to an earlier stage: this one has to run again)
function Get-ClipStateLook([hashtable]$c, [string]$state) {
    switch ($state) {
        'done'      { return @{ Colour = $c.Accent; Glyph = 'E73E'; Word = 'Done' } }
        'needs you' { return @{ Colour = $c.Bad; Glyph = ''; Word = 'Needs you' } }
        'ready'     { return @{ Colour = $c.Good; Glyph = 'E724'; Word = 'Ready' } }
        'held'      { return @{ Colour = $c.Warn; Glyph = 'E769'; Word = 'Held' } }
        'to do again' { return @{ Colour = $c.Warn; Glyph = 'E72C'; Word = 'To do again' } }
        'not used'  { return @{ Colour = $c.Faint; Glyph = ''; Word = 'Not used' } }
        default     { return @{ Colour = $c.Faint; Glyph = ''; Word = 'Not done yet' } }
    }
}
# A colour of the theme made see-through: for the soft fill behind a node, a chip or an icon tile. $alpha: two hex digits.
function Get-ClipTint([string]$colour, [string]$alpha = '24') { if ($colour -match '^#[0-9A-Fa-f]{8}$') { return '#' + $alpha + $colour.Substring(3) }; return $colour }
# The round node of one step on the stage rail. $label is drawn in it when the state has no mark of its own (the stage's number).
function Get-ClipRailNodeXaml([hashtable]$c, [string]$state, [string]$label = '', [double]$size = 40) {
    $k = Get-ClipStateLook $c $state; $icon = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $r = $size / 2; $fs = [Math]::Max(11, [Math]::Round($size * 0.36))
    $ns = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'"
    if ($state -eq 'done') {
        return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$($k.Colour)'><Border.Effect><DropShadowEffect Color='$($k.Colour)' BlurRadius='14' ShadowDepth='0' Opacity='0.5'/></Border.Effect></Border>" +
               "<TextBlock Text='&#x$($k.Glyph);' FontFamily='$icon' FontSize='$fs' Foreground='$($c.AccentText)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Grid>"
    }
    if ($state -eq 'needs you') {
        return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$(Get-ClipTint $k.Colour)' BorderBrush='$($k.Colour)' BorderThickness='2'/>" +
               "<TextBlock Text='!' FontSize='$([Math]::Round($size * 0.45))' FontWeight='Bold' Foreground='$($k.Colour)' HorizontalAlignment='Center' VerticalAlignment='Center' Margin='0,0,0,1'/></Grid>"
    }
    if ($state -eq 'ready' -or $state -eq 'held' -or $state -eq 'to do again') {
        return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$(Get-ClipTint $k.Colour)' BorderBrush='$($k.Colour)' BorderThickness='2'/>" +
               "<TextBlock Text='&#x$($k.Glyph);' FontFamily='$icon' FontSize='$fs' Foreground='$($k.Colour)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Grid>"
    }
    $ring = if ($state -eq 'not used') { "<Ellipse Stroke='$($c.SecBorder)' StrokeThickness='1.5' StrokeDashArray='2 2'/>" } else { "<Border CornerRadius='$r' Background='$($c.Track)' BorderBrush='$($c.SecBorder)' BorderThickness='1.5'/>" }
    return "<Grid $ns Width='$size' Height='$size'>$ring<TextBlock Text='$([Security.SecurityElement]::Escape($label))' FontSize='$([Math]::Max(11, [Math]::Round($size * 0.36)))' FontWeight='SemiBold' Foreground='$($c.Sub)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Grid>"
}
# The small dot that stands for one stage of one clip, in a row of them.
function Get-ClipStageDotXaml([hashtable]$c, [string]$state, [double]$size = 22) {
    $k = Get-ClipStateLook $c $state; $icon = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $r = $size / 2
    $ns = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'"
    if ($state -eq 'not done yet' -or $state -eq 'not used' -or -not $state) {
        return "<Grid $ns Width='$size' Height='$size'><Ellipse Stroke='$($c.SecBorder)' StrokeThickness='1.5' StrokeDashArray='2 2.4'/></Grid>"
    }
    $mark = if ($state -eq 'needs you') { "<TextBlock Text='!' FontSize='$([Math]::Max(11, [Math]::Round($size * 0.55)))' FontWeight='Bold' Foreground='$($k.Colour)' HorizontalAlignment='Center' VerticalAlignment='Center' Margin='0,0,0,1'/>" }
            else { "<TextBlock Text='&#x$($k.Glyph);' FontFamily='$icon' FontSize='$([Math]::Max(11, [Math]::Round($size * 0.5)))' Foreground='$(if ($state -eq 'done') { $c.Text } else { $k.Colour })' HorizontalAlignment='Center' VerticalAlignment='Center'/>" }
    $fill = if ($state -eq 'done') { $c.Sel } else { Get-ClipTint $k.Colour }
    return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$fill' BorderBrush='$($k.Colour)' BorderThickness='1.5'/>$mark</Grid>"
}
# A small chip of words. $kind: a state (done, needs you, ready, held, not done yet, not used), or who decided
# (measured, the rules, the AI, you), or plain. The words are whatever the page passes: the chip only gives the look.
function Get-ClipStateChipXaml([hashtable]$c, [string]$text, [string]$kind = 'plain', [string]$margin = '0,0,6,0') {
    $bg = $c.Track; $fg = $c.Sub; $bd = $c.SecBorder
    switch ($kind) {
        'done'      { $bg = $c.Sel; $fg = $(if ($c.Light) { $c.Accent } else { $c.Focus }); $bd = $c.Accent }
        'needs you' { $bg = Get-ClipTint $c.Bad; $fg = $c.Bad; $bd = $c.Bad }
        'ready'     { $bg = Get-ClipTint $c.Good; $fg = $c.Good; $bd = $c.Good }
        'held'      { $bg = Get-ClipTint $c.Warn; $fg = $c.Warn; $bd = $c.Warn }
        'to do again' { $bg = Get-ClipTint $c.Warn; $fg = $c.Warn; $bd = $c.Warn }
        'the AI'    { $bg = $c.Sel; $fg = $(if ($c.Light) { $c.Accent } else { $c.Focus }); $bd = $c.Sel }
        'you'       { $bg = $c.Text; $fg = $c.Bottom; $bd = $c.Text }
        'the rules' { $bg = $c.Sec; $fg = $c.Text; $bd = $c.SecBorder }
        'measured'  { $bg = 'Transparent'; $fg = $c.Sub; $bd = $c.SecBorder }
    }
    return "<Border xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' CornerRadius='9' Padding='8,1,8,2' Margin='$margin' VerticalAlignment='Center' Background='$bg' BorderBrush='$bd' BorderThickness='1'>" +
           "<TextBlock Text='$([Security.SecurityElement]::Escape($text))' FontSize='11' FontWeight='SemiBold' Foreground='$fg'/></Border>"
}
# The calm-down rule (11-27): ONE colour says "this needs YOU to act", the theme's red ($c.Bad), and only where the clip cannot move on until
# he does something. Every other status (stopped by the check, held back, ready, in Post, built, passed, levelled) is the calm grey, $c.Sub.
function Get-CalmStatusColour([hashtable]$c, [bool]$needsYou = $false) { if ($needsYou) { return $c.Bad }; return $c.Sub }
