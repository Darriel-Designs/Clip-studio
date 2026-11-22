# Clip Studio: the one home window for everything.
#   - your recordings, with what has been made from each, and buttons to find highlights or split into parts
#   - Review clips, Settings, the gallery
#   - what happens after each stream
#   - the Claude API key (typed here by you, stored in your Windows user settings, never written to a file by this tool)
# ASCII-only source; glyphs are character codes.
param([string]$Preview,
      [string]$Page = 'home')   # which page to show: home, review or settings

. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# One Clip Studio window at a time. A second launch asks the open one to come forward and show the page.
$navFile = Join-Path $env:TEMP 'clipstudio-nav.txt'
if (-not $Preview) {
    $createdNew = $false
    $script:homeMutex = New-Object Threading.Mutex($true, 'ClipStudioHomeWindow', [ref]$createdNew)
    if (-not $createdNew) { try { [IO.File]::WriteAllText($navFile, $Page) } catch { Add-SilentError $_ }; return }
}
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [home] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Run-Hidden([string]$script, [string]$more = '') {
    return Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot $script)`" $more"
}
function Get-RecordingFolder {
    $ini = Join-Path $env:APPDATA 'slobs-client\basic.ini'
    if (Test-Path $ini) {
        $line = Get-Content $ini | Where-Object { $_ -match '^FilePath=' } | Select-Object -First 1
        if ($line) { $p = ($line -replace '^FilePath=', '') -replace '\\\\', '\' -replace '/', '\'; if (Test-Path $p) { return $p } }
    }
    return [Environment]::GetFolderPath('MyVideos')
}
$folder = Get-RecordingFolder
function Read-RawSettings { try { return (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json) } catch { return $null } }
function Set-RawSetting([string]$key, $value) {
    $o = [ordered]@{}; $j = Read-RawSettings
    if ($j) { foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } } else { foreach ($p in (Get-ClipSettings).PSObject.Properties) { $o[$p.Name] = $p.Value } }
    $o[$key] = $value; Save-ClipSettings $o
}
function Test-KeySaved { return [bool]([Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User') -or [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine')) }

$light = $false
try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { Add-SilentError $_ }
if ($light) {
    $c = @{ Top = '#F9FFFFFF'; Bottom = '#F5EEF0F6'; Text = '#FF1D1D1F'; Sub = '#A61D1D1F'; Group = '#0D000000'; Hair = '#14000000'; Track = '#14000000'; SegOn = '#FFFFFFFF'
            Field = '#FFFFFFFF'; FieldBorder = '#1F000000'; Rim1 = '#FFFFFFFF'; Rim2 = '#40FFFFFF'; Sheen = '#99FFFFFF'; Sec = '#12000000'; SecBorder = '#14000000'; Sel = '#1A0A6BEB'; SwitchOff = '#29000000' }
} else {
    $c = @{ Top = '#F43A3A40'; Bottom = '#F419191D'; Text = '#FFFFFFFF'; Sub = '#C4FFFFFF'; Group = '#0FFFFFFF'; Hair = '#14FFFFFF'; Track = '#1AFFFFFF'; SegOn = '#40FFFFFF'
            Field = '#38000000'; FieldBorder = '#30FFFFFF'; Rim1 = '#80FFFFFF'; Rim2 = '#12FFFFFF'; Sheen = '#22FFFFFF'; Sec = '#26FFFFFF'; SecBorder = '#38FFFFFF'; Sel = '#33FFFFFF'; SwitchOff = '#33FFFFFF' }
}

# Every page gets the same window: as tall as fits this screen, 800 at most. Pages taller than that scroll inside it.
$hostH = 800; try { Add-Type -AssemblyName System.Windows.Forms; $hostH = [int][Math]::Max(520, [Math]::Min(800, [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height - 190)) } catch { Add-SilentError $_ }
$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip Studio" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Head" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="Margin" Value="4,0,0,7"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
    <Style x:Key="Group" TargetType="Border"><Setter Property="CornerRadius" Value="16"/><Setter Property="Background" Value="$($c.Group)"/><Setter Property="Padding" Value="16,12"/></Style>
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
        <Border x:Name="b" CornerRadius="9" Background="Transparent" Padding="12,6"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.SegOn)"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Foreground" Value="$($c.Text)"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <Grid Background="Transparent">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <ContentPresenter VerticalAlignment="Center" Margin="0,4,14,4"/>
          <Grid Grid.Column="1" Width="46" Height="27" VerticalAlignment="Center">
            <Border x:Name="track" CornerRadius="13.5" Background="$($c.SwitchOff)"/>
            <Border x:Name="thumb" Width="23" Height="23" CornerRadius="11.5" Background="White" HorizontalAlignment="Left" Margin="2,0,2,0"/>
          </Grid>
        </Grid>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="track" Property="Background" Value="#FF30D158"/><Setter TargetName="thumb" Property="HorizontalAlignment" Value="Right"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Item" TargetType="ListBoxItem">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Margin" Value="0,0,0,4"/><Setter Property="Foreground" Value="$($c.Text)"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="b" CornerRadius="12" Padding="12,9" Background="Transparent"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Group)"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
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
  </Window.Resources>

  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="44" ShadowDepth="14" Direction="270" Opacity="0.5" Color="#000000"/></Border.Effect>
    </Border>
    <Border CornerRadius="30" IsHitTestVisible="False"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Sheen)" Offset="0"/><GradientStop Color="#00FFFFFF" Offset="0.22"/></LinearGradientBrush></Border.Background></Border>
    <Border CornerRadius="30" BorderThickness="1.2" IsHitTestVisible="False">
      <Border.BorderBrush><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="$($c.Rim1)" Offset="0"/><GradientStop Color="$($c.Rim2)" Offset="0.4"/><GradientStop Color="$($c.Rim2)" Offset="0.75"/><GradientStop Color="$($c.Rim1)" Offset="1"/></LinearGradientBrush></Border.BorderBrush>
    </Border>

    <StackPanel Margin="26,20,26,22" Width="1164">
      <Grid Margin="0,0,0,16">
        <Border HorizontalAlignment="Center" VerticalAlignment="Center" CornerRadius="13" Background="$($c.Track)" Padding="3">
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="NavHome" GroupName="nav" Tag="home" Content="Home" Style="{StaticResource Seg}" MinWidth="90" IsChecked="True"/>
            <RadioButton x:Name="NavReview" GroupName="nav" Tag="review" Content="Found clips" Style="{StaticResource Seg}" MinWidth="90"/>
            <RadioButton x:Name="NavMade" GroupName="nav" Tag="library" Style="{StaticResource Seg}" MinWidth="90">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="Made clips"/>
                <Ellipse x:Name="MadeDot" Width="8" Height="8" Margin="7,1,0,0" VerticalAlignment="Center" Fill="#FF30D158" Visibility="Collapsed">
                  <Ellipse.Effect><DropShadowEffect Color="#FF30D158" BlurRadius="8" ShadowDepth="0" Opacity="0.9"/></Ellipse.Effect>
                </Ellipse>
              </StackPanel>
            </RadioButton>
            <RadioButton x:Name="NavPost" GroupName="nav" Tag="post" Style="{StaticResource Seg}" MinWidth="90" ToolTip="Clips saved as ready to post, one at a time onto TikTok.">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="Post" VerticalAlignment="Center"/>
                <Ellipse x:Name="PostDot" Width="8" Height="8" Margin="7,1,0,0" VerticalAlignment="Center" Fill="#FF30D158" Visibility="Collapsed">
                  <Ellipse.Effect><DropShadowEffect Color="#FF30D158" BlurRadius="8" ShadowDepth="0" Opacity="0.9"/></Ellipse.Effect>
                </Ellipse>
              </StackPanel>
            </RadioButton>
            <RadioButton x:Name="NavBrand" GroupName="nav" Tag="brand" Content="Brand" Style="{StaticResource Seg}" MinWidth="80" ToolTip="Your look: the cover and headline style every clip gets."/>
            <RadioButton x:Name="NavSocials" GroupName="nav" Tag="socials" Content="My socials" Style="{StaticResource Seg}" MinWidth="90" ToolTip="Your handles, and the tag shown on your clips."/>
            <RadioButton x:Name="NavSettings" GroupName="nav" Tag="settings" Content="Settings" Style="{StaticResource Seg}" MinWidth="90"/>
          </StackPanel>
        </Border>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Left" IsHitTestVisible="False">
          <Grid Width="40" Height="40" VerticalAlignment="Top">
            <Border CornerRadius="11"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#FF44A4FF" Offset="0"/><GradientStop Color="#FF5E5CE6" Offset="1"/></LinearGradientBrush></Border.Background></Border>
            <TextBlock Text="&#xE8C6;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="19" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Grid>
          <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="Clip Studio" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock x:Name="StatusLine" Text="" Style="{StaticResource Sub}" MaxWidth="186" HorizontalAlignment="Left"/>
          </StackPanel>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
          <Button x:Name="MinButton" Style="{StaticResource Pill}" Width="34" Height="34" Margin="0,0,8,0" ToolTip="Minimize">
            <TextBlock Text="&#xE921;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="-10,2,-10,0"/>
          </Button>
          <Button x:Name="CloseButton" Style="{StaticResource Pill}" Width="34" Height="34" ToolTip="Close this window. Clip Studio keeps running by the clock.">
            <TextBlock Text="&#xE8BB;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="-10,2,-10,0"/>
          </Button>
        </StackPanel>
      </Grid>

      <ScrollViewer x:Name="HostScroll" Height="$hostH" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
      <Grid x:Name="Host">
      <TextBlock x:Name="PageNote" Text="" Style="{StaticResource Sub}" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,80"/>
      <Grid x:Name="HomePage" Width="980" HorizontalAlignment="Center" VerticalAlignment="Top">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="22"/><ColumnDefinition Width="400"/></Grid.ColumnDefinitions>

        <!-- recordings -->
        <StackPanel Grid.Column="0">
          <TextBlock x:Name="RecHead" Text="Your recordings" Style="{StaticResource Head}"/>
          <Border CornerRadius="16" Background="$($c.Group)" Padding="6" Height="330">
            <ListBox x:Name="Recs" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource Item}"/>
          </Border>
          <UniformGrid Rows="1" Margin="0,12,0,0">
            <Button x:Name="BothButton" Style="{StaticResource Blue}" Content="Process stream" Margin="0,0,6,0" ToolTip="Find highlights and split into parts under 1 GB, for the selected recording."/>
            <Button x:Name="HlButton" Style="{StaticResource Pill}" Content="Find highlights" Margin="3,0,3,0" ToolTip="Search the selected recording for clips. This replaces highlights already found for it."/>
            <Button x:Name="SplitButton" Style="{StaticResource Pill}" Content="Split into parts" Margin="6,0,0,0" ToolTip="Cut the selected recording into parts under 1 GB, with no quality change."/>
          </UniformGrid>
          <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="RecNote" Text="" Style="{StaticResource Sub}" Margin="4,0,12,0" LineHeight="18" VerticalAlignment="Center"/>
            <Button x:Name="DeleteButton" Grid.Column="1" Style="{StaticResource Pill}" Height="32" FontSize="12.5" Foreground="#FFFF6B61" Content="Delete recording" VerticalAlignment="Top" ToolTip="Move the selected recording to the Recycle Bin. Clips and parts already made from it are kept."/>
          </Grid>

          <TextBlock Text="Activity" Style="{StaticResource Head}" Margin="4,18,0,7"/>
          <Border Style="{StaticResource Group}" Height="122">
            <TextBlock x:Name="Activity" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis" LineHeight="19"/>
          </Border>

          <TextBlock Text="Getting better" Style="{StaticResource Head}" Margin="4,18,0,7"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <TextBlock x:Name="LearnText" Text="" Style="{StaticResource Sub}" LineHeight="18"/>
              <UniformGrid Rows="1" Margin="0,10,0,0">
                <Button x:Name="RulesButton" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="My rules" Margin="0,0,4,0" ToolTip="Your standing rules for clips, one per line. Claude follows them when it picks clips, chats and makes changes. Opens in Notepad; edit freely."/>
                <Button x:Name="IdeasButton" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="App ideas" Margin="4,0,4,0" ToolTip="Opus's latest review of the app, or the notes collected so far if there is no review yet."/>
                <Button x:Name="AppReviewButton" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Opus review" Margin="4,0,0,0" ToolTip="Opus looks at what you kept, deleted, changed and asked for, and writes how the app could be better. Takes a few minutes."/>
                <Button x:Name="SetupButton" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Check setup" Margin="8,0,2,0" ToolTip="Checks that everything Clip Studio needs is on this PC and switched on, and says what to fix."/>
              </UniformGrid>
              <Border Height="1" Background="$($c.Hair)" Margin="0,12,0,10"/>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="34">
                  <TextBox x:Name="FeedbackBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="600" ToolTip="What is broken, confusing or missing? It goes to the shared list everyone who uses Clip Studio reports to."/>
                </Border>
                <Button x:Name="FeedbackButton" Grid.Column="1" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Send feedback" Margin="8,0,0,0"/>
                <Button x:Name="UpdateButton" Grid.Column="2" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Check for updates" Margin="8,0,2,0" ToolTip="Looks for a newer Clip Studio in the shared project and installs it. Your clips, settings and look are kept."/>
              </Grid>
            </StackPanel>
          </Border>
        </StackPanel>

        <!-- actions and setup -->
        <StackPanel Grid.Column="2">
          <TextBlock Text="Your clips" Style="{StaticResource Head}"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <TextBlock x:Name="ClipSummary" Text="" Style="{StaticResource Sub}" Margin="0,0,0,10"/>
              <Button x:Name="ReviewButton" Style="{StaticResource Blue}" Content="Review found clips" ToolTip="Opens the clips found in the recording selected on the left."/>
              <UniformGrid Rows="1" Margin="0,8,0,0">
                <Button x:Name="MadeButton" Style="{StaticResource Pill}" Content="Made clips" Margin="0,0,4,0" ToolTip="Watch the finished clips, then save, send to CapCut or delete."/>
                <Button x:Name="SettingsButton" Style="{StaticResource Pill}" Content="Settings" Margin="4,0,4,0"/>
                <Button x:Name="GalleryButton" Style="{StaticResource Pill}" Content="Gallery" Margin="4,0,0,0"/>
              </UniformGrid>
            </StackPanel>
          </Border>

          <TextBlock Text="After each stream" Style="{StaticResource Head}" Margin="4,18,0,7"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <CheckBox x:Name="AutoHl" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Find highlights automatically"/><TextBlock Text="Cut, captioned and formatted as set in Settings" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Border Height="1" Background="$($c.Hair)" Margin="0,8"/>
              <TextBlock Text="What you make" ToolTip="Tells Claude what a good moment looks like for your kind of video, and how to write the headline and caption."/>
              <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,8,0,2">
                <UniformGrid Rows="1">
                  <RadioButton x:Name="KindGameplay" GroupName="kind" Tag="gameplay" Content="Gameplay" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="KindReaction" GroupName="kind" Tag="reaction" Content="Reactions" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="KindTalk" GroupName="kind" Tag="talk" Content="Talking" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="KindOther" GroupName="kind" Tag="other" Content="Other" Style="{StaticResource Seg}"/>
                </UniformGrid>
              </Border>
              <Grid Margin="0,8,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="Game or topic" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="2,0,10,0"/>
                <Border Grid.Column="1" CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="32">
                  <TextBox x:Name="TopicBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="40" ToolTip="The game, show or subject your videos are about, for example GTA 6. Used in headlines, captions and the default hashtag. Leave empty if it varies."/>
                </Border>
              </Grid>
              <Border Height="1" Background="$($c.Hair)" Margin="0,8"/>
              <CheckBox x:Name="CamRec" Style="{StaticResource Switch}" ToolTip="Records your camera as its own file while Streamlabs records, so clips can cut you out of your green screen and place you anywhere at any size (set where on the Brand tab). Needs a green screen and Streamlabs Desktop."><StackPanel><TextBlock Text="Record my camera on its own"/><TextBlock x:Name="CamNote" Text="So clips can move you around freely" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Button x:Name="CamSetup" Style="{StaticResource Pill}" Height="32" FontSize="13" Content="Set up camera recording" Margin="0,8,0,0" ToolTip="Adds a camera-only scene to Streamlabs and points its Virtual Webcam at it. Your other scenes are not touched. Safe to press again."/>
              <Border Height="1" Background="$($c.Hair)" Margin="0,8"/>
              <TextBlock Text="Split the full recording into parts under 1 GB"/>
              <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,8,0,2">
                <UniformGrid Rows="1">
                  <RadioButton x:Name="SplitAsk" GroupName="split" Tag="ask" Content="Ask me" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="SplitAlways" GroupName="split" Tag="always" Content="Always" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="SplitNever" GroupName="split" Tag="never" Content="Never" Style="{StaticResource Seg}"/>
                </UniformGrid>
              </Border>
            </StackPanel>
          </Border>

          <TextBlock Text="AI" Style="{StaticResource Head}" Margin="4,18,0,7"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <TextBlock x:Name="SeatSummary" Text="" TextWrapping="Wrap" Margin="0,0,0,8"/>
              <Button x:Name="SeatsButton" Style="{StaticResource Pill}" Content="Choose the pilot and co-pilot" Margin="0,0,0,10" ToolTip="Pick which AI does the work, and an optional second AI that backs it up or checks it. Claude, OpenAI, Gemini, or a free model on this PC."/>
              <TextBlock x:Name="KeyStatus" Text="" TextWrapping="Wrap" Margin="0,0,0,8" Style="{StaticResource Sub}"/>
              <Button x:Name="ConnectButton" Style="{StaticResource Blue}" Content="Connect with my Claude login" ToolTip="Signs the Claude tool on this PC in to your Claude account, in your browser. No API key needed."/>
              <TextBlock x:Name="KeyToggle" Text="Use an API key instead" Style="{StaticResource Sub}" Margin="2,10,0,0" Cursor="Hand" TextDecorations="Underline" Visibility="Collapsed"/>
              <StackPanel x:Name="KeyMore">
              <TextBlock Text="Or use an API key instead:" Style="{StaticResource Sub}" Margin="0,10,0,6"/>
              <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="34">
                <PasswordBox x:Name="KeyBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" ToolTip="Paste your key here. It starts with sk-ant-"/>
              </Border>
              <UniformGrid Rows="1" Margin="0,8,0,0">
                <Button x:Name="KeySave" Style="{StaticResource Pill}" Content="Save key" Margin="0,0,4,0"/>
                <Button x:Name="KeyTest" Style="{StaticResource Pill}" Content="Test" Margin="4,0,4,0"/>
                <Button x:Name="KeyRemove" Style="{StaticResource Pill}" Content="Remove" Margin="4,0,0,0"/>
              </UniformGrid>
              <TextBlock x:Name="KeyNote" Style="{StaticResource Sub}" Margin="0,10,0,0" LineHeight="17" Text="Connected, Claude judges each moment, writes the headline and trims the clip. Your Claude login counts toward your plan's usage. An API key is billed separately (console.anthropic.com)."/>
              </StackPanel>
            </StackPanel>
          </Border>
        </StackPanel>
      </Grid>
      </Grid>
      </ScrollViewer>
    </StackPanel>
  </Grid>
</Window>
"@

$win = [Windows.Markup.XamlReader]::Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
# Anything that goes wrong in a button or timer is written to the log and shown in the header, instead of failing with no trace.
$win.Dispatcher.Add_UnhandledException({ param($src, $e) try { Write-Log "ERROR: $($e.Exception.Message)"; (N 'StatusLine').Text = "Something went wrong: $($e.Exception.Message)" } catch { Add-SilentError $_ }; $e.Handled = $true })
try { $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri](Join-Path $PSScriptRoot 'Splitter\ClipSplitter.png')) } catch { Add-SilentError $_ }

# ---------- recordings ----------
function Get-Recordings {
    return @(Get-ChildItem $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$' } | Sort-Object Name -Descending | ForEach-Object {
        $hl = @(Get-ChildItem (Join-Path (Join-Path $folder 'Highlights') $_.BaseName) -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue).Count
        $parts = @(Get-ChildItem (Join-Path $folder "$($_.BaseName) clips") -File -Filter '*.mp4' -ErrorAction SilentlyContinue).Count
        [pscustomobject]@{ File = $_; Highlights = $hl; Parts = $parts }
    })
}
# A small picture for each recording, made once in the background (one at a time) and kept in tools\recthumbs.
$script:thumbDir = Join-Path $script:ToolsDir 'recthumbs'; $script:thumbJob = $null
function Get-RecThumb($file) { return Join-Path $script:thumbDir ($file.BaseName + '.jpg') }
function Step-Thumbs {
    if ($script:thumbJob) {
        if (-not $script:thumbJob.Proc.HasExited) { return }
        if (-not (Test-Path $script:thumbJob.Out)) { try { [IO.File]::WriteAllText($script:thumbJob.Out + '.none', '') } catch { Add-SilentError $_ } }      # unreadable recording: do not try again
        $script:thumbJob = $null; $script:sig = ''
    }
    $ff = $null; try { $ff = Get-ClipFfmpeg } catch { Add-SilentError $_ }; if (-not $ff) { return }
    $next = Get-ChildItem $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$' -and $_.LastWriteTime -lt (Get-Date).AddMinutes(-2) -and -not (Test-Path (Get-RecThumb $_)) -and -not (Test-Path ((Get-RecThumb $_) + '.none')) } | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $next) { return }
    New-Item -ItemType Directory -Force $script:thumbDir | Out-Null; $out = Get-RecThumb $next
    $at = if ($next.Length -gt 3e8) { 120 } else { 5 }
    try { $script:thumbJob = @{ Out = $out; Proc = (Start-Process $ff -WindowStyle Hidden -PassThru -ArgumentList "-hide_banner -loglevel error -y -ss $at -i `"$($next.FullName)`" -frames:v 1 -vf scale=192:-2 -q:v 5 `"$out`"") } } catch { $script:thumbJob = $null }
}
function New-RecItem($r) {
    $when = try { [DateTime]::ParseExact($r.File.BaseName, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture).ToString('ddd d MMM, h:mm tt') } catch { $r.File.BaseName }
    $size = if ($r.File.Length -ge 1e9) { '{0:N1} GB' -f ($r.File.Length / 1e9) } else { '{0:N0} MB' -f ($r.File.Length / 1e6) }
    $chips = ''
    $chips += if ($r.Highlights) { "<Border CornerRadius='7' Background='#FF2F9BFF' Padding='7,1' Margin='0,0,6,0'><TextBlock Text='$($r.Highlights) clips' FontSize='10.5' FontWeight='SemiBold' Foreground='White'/></Border>" } else { "<Border CornerRadius='7' Background='#33888888' Padding='7,1' Margin='0,0,6,0'><TextBlock Text='no clips yet' FontSize='10.5'/></Border>" }
    $chips += if ($r.Parts) { "<Border CornerRadius='7' Background='#FF30D158' Padding='7,1'><TextBlock Text='$($r.Parts) parts' FontSize='10.5' FontWeight='SemiBold' Foreground='White'/></Border>" } elseif ($r.File.Length -gt 1e9) { "<Border CornerRadius='7' Background='#33888888' Padding='7,1'><TextBlock Text='not split' FontSize='10.5'/></Border>" } else { '' }
    $thumb = Get-RecThumb $r.File
    $pic = if (Test-Path $thumb) { "<Image Source='$([Security.SecurityElement]::Escape($thumb))' Stretch='UniformToFill'/>" } else { '' }
    $x = "<Grid xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
         "<Border Width='64' Height='36' CornerRadius='6' Background='#FF0B0B0D' Margin='0,0,12,0' ClipToBounds='True'>$pic</Border>" +
         "<StackPanel Grid.Column='1' VerticalAlignment='Center'><TextBlock Text='$([Security.SecurityElement]::Escape($when))' FontSize='13.5' FontWeight='SemiBold'/><TextBlock Text='$([Security.SecurityElement]::Escape($r.File.Name + '  -  ' + $size))' FontSize='11.5' Opacity='0.65'/></StackPanel>" +
         "<StackPanel Grid.Column='2' Orientation='Horizontal' VerticalAlignment='Center'>$chips</StackPanel></Grid>"
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = [Windows.Markup.XamlReader]::Parse($x); $li.Tag = $r
    return $li
}
$script:sig = ''
function Refresh-Recs([switch]$Force) {
    $recs = Get-Recordings
    $sig = ($recs | ForEach-Object { "$($_.File.Name)|$($_.File.Length)|$($_.Highlights)|$($_.Parts)|$(Test-Path (Get-RecThumb $_.File))" }) -join ';'
    if (-not $Force -and $sig -eq $script:sig) { return }
    $script:sig = $sig
    $list = N 'Recs'; $selName = if ($list.SelectedItem) { $list.SelectedItem.Tag.File.Name } else { $null }
    $list.Items.Clear(); foreach ($r in $recs) { [void]$list.Items.Add((New-RecItem $r)) }
    $i = 0; if ($selName) { for ($k = 0; $k -lt $list.Items.Count; $k++) { if ($list.Items[$k].Tag.File.Name -eq $selName) { $i = $k } } }
    if ($list.Items.Count) { $list.SelectedIndex = $i }
    (N 'RecHead').Text = "Your recordings ($($recs.Count)) in $folder"
    $hlTotal = ($recs | Measure-Object Highlights -Sum).Sum
    $posted = @(Get-ChildItem (Join-Path (Join-Path $folder 'Highlights') 'Posted') -File -Filter *.mp4 -ErrorAction SilentlyContinue).Count
    (N 'ClipSummary').Text = "$([int]$hlTotal) clips found across your recordings. $posted saved as ready to post."
}
function Update-Buttons {
    $it = (N 'Recs').SelectedItem; $has = [bool]$it
    foreach ($b in 'BothButton', 'HlButton', 'SplitButton', 'DeleteButton') { (N $b).IsEnabled = $has }
    if (-not $has) { (N 'RecNote').Text = 'No recordings found yet. They appear here when Streamlabs finishes one.'; return }
    $r = $it.Tag
    # one blue button at a time: review the clips if this recording has some, otherwise process it
    (N 'ReviewButton').Style = $win.FindResource($(if ($r.Highlights) { 'Blue' } else { 'Pill' })); (N 'BothButton').Style = $win.FindResource($(if ($r.Highlights) { 'Pill' } else { 'Blue' }))
    (N 'SplitButton').IsEnabled = ($r.File.Length -gt 1e9 -and $r.Parts -eq 0)
    $bits = @()
    $bits += if ($r.Highlights) { "$($r.Highlights) clips found (finding again replaces them)" } else { 'no clips found yet' }
    $bits += if ($r.Parts) { "split into $($r.Parts) parts" } elseif ($r.File.Length -gt 1e9) { 'not split yet' } else { 'under 1 GB, so no need to split' }
    (N 'RecNote').Text = "Selected: $($bits -join '; ')."
}
function Get-Jobs {
    return @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match 'StreamClipHotkeys\\(Find-Highlights|Convert-Clip|After-Stream|Splitter\\ClipSplitter)\.ps1' } | ForEach-Object { [regex]::Match($_.CommandLine, '(Find-Highlights|Convert-Clip|After-Stream|ClipSplitter)\.ps1').Groups[1].Value })
}
# One log line as a short sentence: the time, no file names, no tool tags.
function Format-Activity([string]$line) {
    $t = $line -replace '^\d{4}-\d{2}-\d{2} (\d{2}:\d{2}):\d{2}\s+', '$1  ' -replace '\[[a-z ]+\]\s*', ''
    if ($t -match '^(\d{2}:\d{2})  .*? -> .*?highlight 0?(\d+) at [\d-]+ (\w+) \d+x\d+\.mp4') { return "$($Matches[1])  Made clip $($Matches[2]) ($($Matches[3]))" }
    $t = $t -replace '\d{4}-\d{2}-\d{2} (\d{2})-(\d{2})-\d{2} highlight 0?(\d+) at [\d-]+( (\w+) \d+x\d+)?(\.mp4)?', 'clip $3 of the $1:$2 stream'
    $t = $t -replace '\d{4}-\d{2}-\d{2} (\d{2})-(\d{2})-\d{2}(\.mp4)?', 'the $1:$2 stream' -replace '\s+:', ':'
    return $t
}
function Refresh-Status {
    $tray = [bool](Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match 'StreamClipHotkeys\\ClipHotkeys\.ps1' })
    $jobs = Get-Jobs
    $work = if ($jobs -contains 'Find-Highlights') { 'Finding highlights now.' } elseif ($jobs -contains 'Convert-Clip') { 'Editing clips now.' } elseif ($jobs -contains 'ClipSplitter') { 'Splitting a recording now.' } else { 'Idle.' }
    (N 'StatusLine').Text = "$(if ($tray) { 'Running: F7 saves the last 2 minutes, F8 the last 5.' } else { 'The background part is not running, so hotkeys and automatic steps are off.' }) $work"
    $lines = @(Get-Content $LogFile -Tail 60 -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\d{4}-' -and $_ -notmatch '\[(home|brand|socials)\]|candidate \d+ at|camera centred|captions transcribed|captions from|headline "|dark footage|zoom\(s\)|section\(s\) cut|WASTED ending' } | Select-Object -Last 5 | ForEach-Object { Format-Activity $_ })
    (N 'Activity').Text = $lines -join "`n"
}

# ---------- after each stream ----------
$raw = Read-RawSettings
(N 'AutoHl').IsChecked = -not ($raw -and $raw.PSObject.Properties['autoHighlights'] -and $raw.autoHighlights -eq $false)
$mode = if ($raw -and $raw.splitAfterStream) { [string]$raw.splitAfterStream } else { 'ask' }
foreach ($n in 'SplitAsk', 'SplitAlways', 'SplitNever') { if ((N $n).Tag -eq $mode) { (N $n).IsChecked = $true } }
(N 'AutoHl').Add_Click({ Set-RawSetting 'autoHighlights' ([bool](N 'AutoHl').IsChecked) })
foreach ($n in 'SplitAsk', 'SplitAlways', 'SplitNever') { (N $n).Add_Click({ param($src, $e) Set-RawSetting 'splitAfterStream' ([string]$src.Tag) }) }
function Show-Cam([string]$say = '') {
    $cs = Get-CamSettings; (N 'CamRec').IsChecked = $cs.On
    (N 'CamNote').Text = if ($say) { $say } elseif ($cs.Device) { "Camera: $($cs.Device)" } else { 'Not set up yet: press the button below' }
}
Show-Cam
(N 'CamRec').Add_Click({
    $cs = Get-CamSettings
    if ((N 'CamRec').IsChecked -and -not $cs.Device) { (N 'CamRec').IsChecked = $false; Show-Cam 'Set it up first, with the button below'; return }
    Set-RawSetting 'camRecord' ([bool](N 'CamRec').IsChecked); Write-Log "camera recording: $([bool](N 'CamRec').IsChecked)"; Show-Cam
})
(N 'CamSetup').Add_Click({
    Show-Cam 'Talking to Streamlabs...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    $res = Join-Path $env:TEMP ("clipstudio-cam-" + [Guid]::NewGuid().ToString('N') + '.json')
    $proc = Run-Hidden 'Cam-Setup.ps1' "-ResultFile `"$res`""; [void]$proc.WaitForExit(60000)
    $r = $null; try { $r = Get-Content $res -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }; Remove-Item $res -Force -ErrorAction SilentlyContinue
    Show-Cam; Show-Learning $(if ($r) { [string]$r.message } else { 'The camera set-up did not finish. Try again.' })
})
(N 'TopicBox').Text = Get-ContentTopic
(N 'TopicBox').Add_LostFocus({ $v = ([string](N 'TopicBox').Text).Trim(); if ($v -ne (Get-ContentTopic)) { Set-RawSetting 'topic' $v; Write-Log "topic: $v" } })
$kind = if ($raw -and $raw.contentKind) { [string]$raw.contentKind } else { 'gameplay' }
foreach ($n in 'KindGameplay', 'KindReaction', 'KindTalk', 'KindOther') { if ((N $n).Tag -eq $kind) { (N $n).IsChecked = $true }; (N $n).Add_Click({ param($src, $e) Set-RawSetting 'contentKind' ([string]$src.Tag); Write-Log "content kind: $([string]$src.Tag)" }) }

# ---------- API key ----------
$script:cli = [pscustomobject]@{ Installed = $false; LoggedIn = $false; Exe = $null }
$script:connecting = $null
function Show-KeyStatus([string]$extra = '') {
    $t = if (Test-KeySaved) { 'Using your API key. Claude picks are on.' }
         elseif ($script:cli.LoggedIn) { 'Connected with your Claude login. Claude picks are on, with no API key.' }
         elseif (-not $script:cli.Installed) { 'Not connected. The Claude tool was not found on this PC, so only an API key will work.' }
         else { 'Not connected. Clips are picked by loudness and speech.' }
    (N 'KeyStatus').Text = if ($extra) { $extra } else { $t }
    (N 'KeyRemove').IsEnabled = Test-KeySaved
    (N 'ConnectButton').IsEnabled = [bool]$script:cli.Installed
    (N 'ConnectButton').Content = if ($script:cli.LoggedIn) { 'Sign in again' } else { 'Connect with my Claude login' }
    # connected by login: the key box is put away behind one line, and the button stops shouting
    $tidy = ($script:cli.LoggedIn -and -not (Test-KeySaved) -and -not $script:keyOpen)
    (N 'KeyMore').Visibility = if ($tidy) { 'Collapsed' } else { 'Visible' }; (N 'KeyToggle').Visibility = if ($tidy) { 'Visible' } else { 'Collapsed' }
    (N 'ConnectButton').Style = $win.FindResource($(if ($script:cli.LoggedIn -or (Test-KeySaved)) { 'Pill' } else { 'Blue' }))
}
$script:keyOpen = $false
(N 'KeyToggle').Add_MouseLeftButtonUp({ $script:keyOpen = $true; Show-KeyStatus })
(N 'ConnectButton').Add_Click({
    $exe = Get-ClaudeCli; if (-not $exe) { Show-KeyStatus 'The Claude tool was not found on this PC.'; return }
    # A visible window, so you can see the sign-in. It clears this app's own Claude settings first so the tool signs in for itself.
    $cmd = "Get-ChildItem env: | Where-Object { `$_.Name -match '^(CLAUDE|ANTHROPIC)' } | ForEach-Object { Remove-Item ('env:' + `$_.Name) }; Write-Host 'Signing the Claude tool in to your Claude account.'; Write-Host 'A browser page will open. Sign in there and approve. Then come back here.'; Write-Host ''; & '$exe' auth login --claudeai; Write-Host ''; Write-Host 'You can close this window.'; Start-Sleep -Seconds 6"
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`""
    $script:connecting = (Get-Date).AddMinutes(10)
    Write-Log 'Claude login: sign-in window opened'
    Show-KeyStatus 'Finish signing in, in the browser page that opened. This updates by itself when it is done.'
})
function Test-Key([string]$key) {
    Add-Type -AssemblyName System.Net.Http
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $client = New-Object System.Net.Http.HttpClient; $client.Timeout = [TimeSpan]::FromSeconds(20)
    try {
        $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, 'https://api.anthropic.com/v1/models?limit=1')
        [void]$req.Headers.TryAddWithoutValidation('x-api-key', $key); [void]$req.Headers.TryAddWithoutValidation('anthropic-version', '2023-06-01')
        $resp = $client.SendAsync($req).GetAwaiter().GetResult()
        if ($resp.IsSuccessStatusCode) { return 'The key works.' }
        if ([int]$resp.StatusCode -eq 401) { return 'Anthropic rejected this key. Check it was copied in full.' }
        return "Anthropic answered with an error ($([int]$resp.StatusCode)). Try again in a moment."
    } catch { return "Could not reach Anthropic: $($_.Exception.Message)" } finally { $client.Dispose() }
}
(N 'KeySave').Add_Click({
    $k = ([string](N 'KeyBox').Password).Trim()
    if (-not $k) { Show-KeyStatus 'Paste your key in the box first.'; return }
    if ($k -notmatch '^sk-ant-') { Show-KeyStatus 'That does not look like an Anthropic key. They start with sk-ant-'; return }
    [Environment]::SetEnvironmentVariable('ANTHROPIC_API_KEY', $k, 'User'); $env:ANTHROPIC_API_KEY = $k
    (N 'KeyBox').Clear(); Write-Log 'API key saved'
    Show-KeyStatus 'Saved. Press Test to check it works.'; (N 'KeyRemove').IsEnabled = $true
})
(N 'KeyTest').Add_Click({
    $k = ([string](N 'KeyBox').Password).Trim()
    if (-not $k) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User'); if (-not $k) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine') } }
    if (-not $k) { Show-KeyStatus 'There is no key to test. Paste one in the box.'; return }
    Show-KeyStatus 'Testing...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    Show-KeyStatus (Test-Key $k)
})
(N 'KeyRemove').Add_Click({
    [Environment]::SetEnvironmentVariable('ANTHROPIC_API_KEY', $null, 'User'); $env:ANTHROPIC_API_KEY = $null
    Write-Log 'API key removed'; Show-KeyStatus
})

# ---------- buttons ----------
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase] -and $e.OriginalSource -isnot [Windows.Controls.PasswordBox]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
(N 'Recs').Add_SelectionChanged({ Reset-Delete; Update-Buttons })
# ---------- delete a recording: two clicks, and it goes to the Recycle Bin ----------
$script:delArmed = $null; $script:delUntil = $null
function Reset-Delete { $script:delArmed = $null; $script:delUntil = $null; (N 'DeleteButton').Content = 'Delete recording' }
function Test-RecordingBusy($file) {
    # still being written by Streamlabs, open in a player, or being worked on by this tool
    try { $fs = [IO.File]::Open($file.FullName, 'Open', 'ReadWrite', 'None'); $fs.Close() } catch { return 'It is in use right now (still recording, or open in another program).' }
    $base = [regex]::Escape($file.BaseName)
    $job = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match 'StreamClipHotkeys' -and $_.CommandLine -match $base } | Select-Object -First 1
    if ($job) { return 'Clip Studio is still working on it. Wait until Activity shows it is done.' }
    return $null
}
(N 'DeleteButton').Add_Click({
    $it = (N 'Recs').SelectedItem; if (-not $it) { return }
    $f = $it.Tag.File; $name = $f.Name
    if ($script:delArmed -ne $name) {
        $busy = Test-RecordingBusy $f
        if ($busy) { (N 'RecNote').Text = "Not deleted: $name. $busy"; return }
        $size = if ($f.Length -ge 1e9) { '{0:N1} GB' -f ($f.Length / 1e9) } else { '{0:N0} MB' -f ($f.Length / 1e6) }
        $script:delArmed = $name; $script:delUntil = (Get-Date).AddSeconds(8)
        (N 'DeleteButton').Content = 'Click again to delete'
        (N 'RecNote').Text = "Delete $name ($size)? It goes to the Recycle Bin. Clips and parts already made from it are kept."
        return
    }
    Reset-Delete
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic
        # Windows asks by itself if the file is too big for the Recycle Bin; answering No there keeps the file.
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f.FullName, 'AllDialogs', 'SendToRecycleBin', 'DoNothing')
    } catch { Write-Log "delete ${name}: $($_.Exception.Message)" }
    if (Test-Path -LiteralPath $f.FullName) { (N 'RecNote').Text = "Not deleted: $name is still there."; return }
    Write-Log "$name moved to the Recycle Bin from home"
    Refresh-Recs -Force; Update-Buttons
    (N 'RecNote').Text = "Deleted $name. It is in the Recycle Bin if you want it back."
})
# ---------- pages: Review and Settings load inside this window ----------
$script:pages = @{ home = (N 'HomePage') }; $script:mods = @{}; $script:curPage = 'home'
$pageFiles = @{ review = 'Clip-Review.ps1'; settings = 'Clip-Settings.glass.ps1'; library = 'Clip-Library.ps1'; socials = 'Clip-Socials.ps1'; editor = 'Clip-Editor.ps1'; post = 'Post-Queue.ps1'; brand = 'Clip-Brand.ps1'; ai = 'Clip-Ai.ps1' }
$navNames = 'NavHome', 'NavReview', 'NavMade', 'NavPost', 'NavBrand', 'NavSocials', 'NavSettings'
# Green light on the Post tab while clips are waiting in Highlights\Posted.
function Update-MadeDot {
    $n = 0; try { $n = Get-UnseenMadeCount } catch { Add-SilentError $_ }
    (N 'MadeDot').Visibility = if ($n -gt 0) { 'Visible' } else { 'Collapsed' }
    (N 'NavMade').ToolTip = if ($n -gt 0) { "$n made clip$(if ($n -ne 1) { 's' }) you have not watched yet." } else { 'Every made clip has been watched.' }
}
function Update-PostDot {
    $n = 0
    try { $n = @(Get-ChildItem (Join-Path (Join-Path ([Environment]::GetFolderPath('MyVideos')) 'Highlights') 'Posted') -File -Filter *.mp4 -ErrorAction Stop).Count } catch { Add-SilentError $_ }
    (N 'PostDot').Visibility = if ($n -gt 0) { 'Visible' } else { 'Collapsed' }
    (N 'NavPost').ToolTip = if ($n -gt 0) { "$n clip$(if ($n -ne 1) { 's' }) waiting to post." } else { 'Nothing waiting to post. Clips you save in Review clips show up here.' }
}
function Load-Page([string]$name) {
    # Each page runs in its own module, so its buttons keep working after loading and the pages cannot trip over each other.
    $path = Join-Path $PSScriptRoot $pageFiles[$name]
    $m = New-Module -Name "ClipStudio_$name" -ArgumentList $path -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
    $content = & $m { $script:PageContent }
    if (-not $content) { throw "the $name page did not load" }
    $content.HorizontalAlignment = 'Center'; $content.VerticalAlignment = 'Top'; $content.Visibility = 'Collapsed'
    [void](N 'Host').Children.Add($content)
    $script:mods[$name] = $m; $script:pages[$name] = $content
}
function Show-Page([string]$name) {
    if (-not $script:pages.ContainsKey($name) -and -not $pageFiles.ContainsKey($name)) { $name = 'home' }
    if ($name -eq 'review' -and $script:curPage -eq 'home') { $sel = (N 'Recs').SelectedItem; if ($sel) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-review-rec.txt'), $sel.Tag.File.BaseName) } catch { Add-SilentError $_ } } }
    if ($script:mods.ContainsKey($script:curPage)) { try { & $script:mods[$script:curPage] { Leave-Page } } catch { Add-SilentError $_ } }
    if (-not $script:pages.ContainsKey($name)) {
        foreach ($k in @($script:pages.Keys)) { $script:pages[$k].Visibility = 'Collapsed' }
        (N 'PageNote').Text = 'Loading...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
        try { Load-Page $name } catch {
            Write-Log "could not load the $name page: $($_.Exception.Message)"
            (N 'PageNote').Text = ''; [void](Run-Hidden $pageFiles[$name]); $name = 'home'      # fall back to its own window
        }
    }
    (N 'PageNote').Text = ''
    foreach ($k in @($script:pages.Keys)) { $script:pages[$k].Visibility = if ($k -eq $name) { 'Visible' } else { 'Collapsed' } }
    $script:curPage = $name
    foreach ($n in $navNames) { (N $n).IsChecked = ((N $n).Tag -eq $name) }
    if ($script:mods.ContainsKey($name)) { try { & $script:mods[$name] { Enter-Page } } catch { Write-Log "page $name : $($_.Exception.Message)" } }
    if ($name -eq 'home') { Refresh-Recs -Force; Update-Buttons; try { Show-Seats } catch { } }
}
foreach ($n in $navNames) { (N $n).Add_Click({ param($src, $e) Show-Page ([string]$src.Tag) }) }
(N 'ReviewButton').Add_Click({ Show-Page 'review' })
(N 'SeatsButton').Add_Click({ Show-Page 'ai' })
function Show-Seats {
    $s = $null; try { $s = Get-AiSeats } catch { }
    (N 'SeatSummary').Text = if ($s) { "Pilot: $($s.pilot.name). Co-pilot: $(if ($s.copilot) { "$($s.copilot.name), $(if ($s.role -eq 'check') { 'checking the pilot' } else { 'as backup' })" } else { 'nobody' })." } else { 'Pilot: Claude. Co-pilot: nobody.' }
}
(N 'MadeButton').Add_Click({ Show-Page 'library' })
(N 'SettingsButton').Add_Click({ Show-Page 'settings' })
(N 'MinButton').Add_Click({ $win.WindowState = 'Minimized' })
(N 'GalleryButton').Add_Click({ [void](Run-Hidden 'New-Gallery.ps1' '-Open') })
function Start-ForSelected([string]$do, [string]$what) {
    $it = (N 'Recs').SelectedItem; if (-not $it) { return }
    [void](Run-Hidden 'After-Stream.ps1' "-Path `"$($it.Tag.File.FullName)`" -Do $do")
    Write-Log "$($it.Tag.File.Name): started from home ($do)"
    (N 'RecNote').Text = "$what started for $($it.Tag.File.Name). You will get a window when it is done; progress shows under Activity."
}
(N 'BothButton').Add_Click({ $it = (N 'Recs').SelectedItem; if ($it) { Start-ForSelected $(if ($it.Tag.File.Length -gt 1e9 -and $it.Tag.Parts -eq 0) { 'highlights,split' } else { 'highlights' }) 'Processing' } })
(N 'HlButton').Add_Click({ Start-ForSelected 'highlights' 'Finding highlights' })
(N 'SplitButton').Add_Click({ Start-ForSelected 'split' 'Splitting' })
(N 'CloseButton').Add_Click({ $win.Close() })

# ---------- getting better: your rules, ideas for the app, and Opus's review ----------
$script:appReview = $null
function Show-Learning([string]$extra = '') {
    $rules = 0; $ideas = 0; try { $rules = @(Get-HouseRules).Count; $ideas = @(Get-AppIdeas).Count } catch { Add-SilentError $_ }
    $rev = Join-Path $script:FeedbackDir 'app-review.md'
    $last = if (Test-Path $rev) { 'Last Opus review: ' + (Get-Item $rev).LastWriteTime.ToString('ddd d MMM, h:mm tt') + '.' } else { 'No Opus review yet.' }
    (N 'LearnText').Text = if ($extra) { $extra } else { "$rules rule$(if ($rules -ne 1) { 's' }) Claude follows for your clips. $ideas idea$(if ($ideas -ne 1) { 's' }) noted for the app. $last" }
}
(N 'FeedbackButton').Add_Click({
    $text = ([string](N 'FeedbackBox').Text).Trim(); if (-not $text) { Show-Learning 'Type what is wrong or missing in the box first.'; return }
    $res = Join-Path $env:TEMP ("clipstudio-fb-" + [Guid]::NewGuid().ToString('N') + '.json'); $tf = [IO.Path]::ChangeExtension($res, '.txt'); [IO.File]::WriteAllText($tf, $text, (New-Object Text.UTF8Encoding($false)))
    $proc = Run-Hidden 'Send-Feedback.ps1' "-TextFile `"$tf`" -ResultFile `"$res`""; [void]$proc.WaitForExit(30000)
    $r = $null; try { $r = Get-Content $res -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $res, $tf -Force -ErrorAction SilentlyContinue
    if ($r -and $r.ok) { (N 'FeedbackBox').Text = '' }; Show-Learning $(if ($r) { [string]$r.message } else { 'The feedback could not be saved. Try again.' })
})
$script:updating = $null
(N 'UpdateButton').Add_Click({
    if ($script:updating) { return }
    $res = Join-Path $env:TEMP ("clipstudio-upd-" + [Guid]::NewGuid().ToString('N') + '.json')
    $apply = ((N 'UpdateButton').Content -eq 'Install update')
    $script:updating = @{ Proc = (Run-Hidden 'Update-App.ps1' "$(if ($apply) { '-Apply ' })-ResultFile `"$res`""); Result = $res }
    (N 'UpdateButton').IsEnabled = $false; Show-Learning $(if ($apply) { 'Installing the update...' } else { 'Checking for a newer version...' })
})
(N 'SetupButton').Add_Click({
    Show-Learning 'Checking this PC...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    $res = Join-Path $env:TEMP ("clipstudio-setup-" + [Guid]::NewGuid().ToString('N') + '.json')
    $proc = Run-Hidden 'Check-Setup.ps1' "-ResultFile `"$res`""; [void]$proc.WaitForExit(60000)
    $r = $null; try { $r = Get-Content $res -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $res -Force -ErrorAction SilentlyContinue
    if (-not $r) { Show-Learning 'The setup check did not finish. Try again.'; return }
    Show-Learning ([string]$r.summary); Write-Log ([string]$r.summary)
    if ([int]$r.problems -gt 0) { Start-Process notepad.exe ("`"" + (Join-Path $script:FeedbackDir 'setup-check.txt') + "`"") }
})
(N 'RulesButton').Add_Click({ Initialize-Feedback; Start-Process notepad.exe "`"$script:RulesFile`"" })
(N 'IdeasButton').Add_Click({ Initialize-Feedback; $rev = Join-Path $script:FeedbackDir 'app-review.md'; Start-Process notepad.exe ("`"" + $(if (Test-Path $rev) { $rev } else { $script:IdeasFile }) + "`"") })
(N 'AppReviewButton').Add_Click({
    if ($script:appReview) { return }
    $res = Join-Path $env:TEMP ("clipstudio-appreview-" + [Guid]::NewGuid().ToString('N') + '.json')
    $proc = Run-Hidden 'Review-App.ps1' "-ResultFile `"$res`""
    $script:appReview = @{ Proc = $proc; Result = $res }
    (N 'AppReviewButton').IsEnabled = $false; Write-Log 'app review started'
    Show-Learning 'Opus is reviewing how the app has been used. This takes a few minutes; you can keep working.'
})
$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({
    if ($script:updating -and $script:updating.Proc.HasExited) {
        $u = $null; try { $u = Get-Content $script:updating.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $script:updating.Result -Force -ErrorAction SilentlyContinue; $script:updating = $null
        (N 'UpdateButton').IsEnabled = $true; (N 'UpdateButton').Content = if ($u -and $u.available -and -not $u.applied) { 'Install update' } else { 'Check for updates' }
        (N 'UpdateButton').Style = $win.FindResource($(if ($u -and $u.available -and -not $u.applied) { 'Blue' } else { 'Pill' }))
        Show-Learning $(if ($u) { [string]$u.message } else { 'The update check did not finish. Try again.' })
    }
    if ($script:curPage -eq 'home') { try { Step-Thumbs } catch { Add-SilentError $_ }; Refresh-Recs }; Refresh-Status; try { Update-PostDot } catch { Add-SilentError $_ }; try { Update-MadeDot } catch { Add-SilentError $_ }
    if ($script:delUntil -and (Get-Date) -gt $script:delUntil) { Reset-Delete; Update-Buttons }
    if ($script:appReview -and $script:appReview.Proc.HasExited) {
        $ar = $script:appReview; $script:appReview = $null; $r = $null
        try { $r = Get-Content $ar.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
        Remove-Item $ar.Result -Force -ErrorAction SilentlyContinue
        (N 'AppReviewButton').IsEnabled = $true
        if ($r -and $r.ok) { Show-Learning; if ($r.file -and (Test-Path $r.file)) { Start-Process notepad.exe "`"$($r.file)`"" } }
        else { Show-Learning $(if ($r -and $r.message) { [string]$r.message } else { 'The review did not finish. The reason is under Activity.' }) }
    } elseif (-not $script:appReview -and $script:curPage -eq 'home') { Show-Learning }
    # while a sign-in is under way, notice when it finishes
    if ($script:connecting) {
        if ((Get-Date) -gt $script:connecting) { $script:connecting = $null; Show-KeyStatus }
        elseif (Test-Path (Join-Path $env:USERPROFILE '.claude\.credentials.json')) {
            $st = Get-ClaudeCliStatus
            if ($st.LoggedIn) { $script:cli = $st; $script:connecting = $null; Write-Log 'Claude login: connected'; Show-KeyStatus }
        }
    }
})
# A second launch (tray menu, "Review Clips" after a stream) leaves a note; come forward and show that page.
$navTimer = New-Object Windows.Threading.DispatcherTimer; $navTimer.Interval = [TimeSpan]::FromMilliseconds(600)
$navTimer.Add_Tick({
    if (-not (Test-Path $navFile)) { return }
    $want = 'home'; try { $want = ([IO.File]::ReadAllText($navFile)).Trim().ToLower() } catch { Add-SilentError $_ }
    Remove-Item $navFile -Force -ErrorAction SilentlyContinue
    if ($win.WindowState -eq 'Minimized') { $win.WindowState = 'Normal' }
    $win.Topmost = $true; $win.Activate() | Out-Null; $win.Topmost = $false
    if ($want -and ($want -ne $script:curPage -or $want -eq 'library')) { Show-Page $want }
})
$win.Add_Closed({
    $timer.Stop(); $navTimer.Stop()
    foreach ($k in @($script:mods.Keys)) { try { & $script:mods[$k] { Close-Page } } catch { Add-SilentError $_ } }
    try { $script:homeMutex.ReleaseMutex() } catch { Add-SilentError $_ }
})

Refresh-Recs -Force; Update-Buttons; Refresh-Status; try { Update-PostDot } catch { Add-SilentError $_ }; try { Update-MadeDot } catch { Add-SilentError $_ }
try { Initialize-Feedback } catch { Add-SilentError $_ }; Show-Learning
try { $script:cli = Get-ClaudeCliStatus } catch { Add-SilentError $_ }
Show-KeyStatus; try { Show-Seats } catch { }

if ($Preview) {
    if ($Page -and $Page.ToLower() -ne 'home') { Show-Page $Page.ToLower(); "page shown: $($script:curPage); loaded: $(($script:mods.Keys) -join ',')" }
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen(); $rect = [Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)
    $dc.DrawRectangle((New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromRgb(0x2B, 0x3A, 0x67)), ([Windows.Media.Color]::FromRgb(0x8E, 0x4B, 0x7A)), 35), $null, $rect)
    $dc.DrawRectangle((New-Object Windows.Media.VisualBrush $root), $null, $rect); $dc.Close()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    foreach ($k in @($script:mods.Keys)) { try { & $script:mods[$k] { Close-Page } } catch { Add-SilentError $_ } }
    return
}
Remove-Item $navFile -Force -ErrorAction SilentlyContinue
$win.Add_Loaded({ $win.Activate() | Out-Null; $timer.Start(); $navTimer.Start(); if ($Page -and $Page.ToLower() -ne 'home') { Show-Page $Page.ToLower() } })
[void]$win.ShowDialog()
