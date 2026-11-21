# Clip Review: manual mode. Go through the clips the tool found BEFORE they are edited:
#   watch the raw clip, say what it is (headline) and what the story is, mark the payoff, tick the formats to make,
#   then Make clip. If the result is perfect: Save (copies it to Highlights\Posted). To fine-tune it: Send to CapCut.
# What you type is kept in clips.json next to the clips. ASCII-only source; glyphs are character codes.
param([string]$Converter = 'Convert-Clip.ps1', [string]$Preview,
      [switch]$Embedded,   # load as a page inside the Clip Studio window instead of opening its own window
      [string]$SelfTest, [string]$SelfTestTitle = 'Test headline')   # -SelfTest "<clip name pattern>": run Make clip (Hook cut only) for that clip without showing the window

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$inv = [Globalization.CultureInfo]::InvariantCulture
$s = Get-ClipSettings
foreach ($k in 'layoutHook', 'rehookText') { if (-not $s.PSObject.Properties[$k]) { $v = $null; try { $v = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).$k } catch { Add-SilentError $_ }; $s | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force } }
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [review] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

$videos = [Environment]::GetFolderPath('MyVideos'); $hlRoot = Join-Path $videos 'Highlights'
$tmp = Join-Path $env:TEMP 'clip-review'; New-Item -ItemType Directory -Force (Join-Path $tmp 'thumbs') | Out-Null
$ffmpeg = Get-ClipFfmpeg
$tag = ([string]$s.ratio) -replace ':', 'x'; if (-not $tag) { $tag = '9x16' }
$Layouts = [ordered]@{ gameplay = 'Camera on top'; fill = 'Full screen'; fit = 'Whole picture'; hook = 'Hook cut'; story = 'Story cut' }      # three plain views first, then the two ready-made recipes
$MadeName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Alternate' }     # every kind of finished clip
$LayoutKey = @{ hook = 'layoutHook'; gameplay = 'layoutGameplay'; story = 'layoutStory'; fill = 'layoutFill'; fit = 'layoutFit' }

# ---------- what is known about each clip (clips.json next to it) ----------
function Read-Meta([string]$dir) {
    $f = Join-Path $dir 'clips.json'
    # The extra ForEach matters: Windows PowerShell hands a JSON list back as one object, not as its items.
    if (Test-Path $f) { try { return @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @()
}
function Get-ClipMeta($clip) { return (Read-Meta $clip.Dir | Where-Object { $_.clip -eq $clip.Base } | Select-Object -First 1) }
function Set-ClipMeta($clip, [hashtable]$values) {
    $all = @(Read-Meta $clip.Dir); $e = $all | Where-Object { $_.clip -eq $clip.Base } | Select-Object -First 1
    if (-not $e) { $e = [pscustomobject]@{ clip = $clip.Base }; $all += $e }
    foreach ($k in $values.Keys) { $e | Add-Member -NotePropertyName $k -NotePropertyValue $values[$k] -Force }
    [IO.File]::WriteAllText((Join-Path $clip.Dir 'clips.json'), (ConvertTo-Json @($all) -Depth 4), (New-Object Text.UTF8Encoding($false)))
}
function Get-MadeFiles($clip) {
    $made = [ordered]@{}
    foreach ($l in @($Layouts.Keys) + 'mix', 'alt') { $f = Join-Path (Join-Path $clip.Dir 'Formatted') "$($clip.Base) $l $tag.mp4"; if (Test-Path $f) { $made[$l] = $f } }
    return $made
}
$clips = @(Get-ChildItem $hlRoot -Recurse -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -notmatch '\\(Formatted|Vertical|CapCut|Posted|AI cuts)\\' } | Sort-Object FullName | ForEach-Object {
        $m = [regex]::Match($_.BaseName, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
        [pscustomobject]@{ Path = $_.FullName; Base = $_.BaseName; Dir = $_.DirectoryName; Rec = $m.Groups['rec'].Value; Rank = [int]$m.Groups['rank'].Value; At = ($m.Groups['at'].Value -replace '-', ':') }
    })

$light = $false
try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { Add-SilentError $_ }
if ($light) {
    $c = @{ Top = '#F9FFFFFF'; Bottom = '#F5EEF0F6'; Text = '#FF1D1D1F'; Sub = '#A61D1D1F'; Group = '#0D000000'; Hair = '#14000000'; Track = '#14000000'; SegOn = '#FFFFFFFF'
            Field = '#FFFFFFFF'; FieldBorder = '#1F000000'; Rim1 = '#FFFFFFFF'; Rim2 = '#40FFFFFF'; Sheen = '#99FFFFFF'; Sec = '#12000000'; SecBorder = '#14000000'; Sel = '#1A0A6BEB' }
} else {
    $c = @{ Top = '#F43A3A40'; Bottom = '#F419191D'; Text = '#FFFFFFFF'; Sub = '#C4FFFFFF'; Group = '#0FFFFFFF'; Hair = '#14FFFFFF'; Track = '#1AFFFFFF'; SegOn = '#40FFFFFF'
            Field = '#38000000'; FieldBorder = '#30FFFFFF'; Rim1 = '#80FFFFFF'; Rim2 = '#12FFFFFF'; Sheen = '#22FFFFFF'; Sec = '#26FFFFFF'; SecBorder = '#38FFFFFF'; Sel = '#33FFFFFF' }
}

$formatCards = ($Layouts.Keys | ForEach-Object {
@"
              <StackPanel Margin="3,0">
                <Border CornerRadius="10" Background="#FF0B0B0D" Width="94" Height="150"><Image x:Name="Img_$_" Stretch="Uniform" Margin="3"/></Border>
                <CheckBox x:Name="Fmt_$_" Style="{StaticResource Tick}" Content="$($Layouts[$_])" Margin="0,7,0,0" HorizontalAlignment="Center"/>
              </StackPanel>
"@ }) -join "`n"

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip Review" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Head" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="Margin" Value="4,0,0,7"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
    <Style x:Key="Txt" TargetType="TextBox">
      <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="CaretBrush" Value="$($c.Text)"/><Setter Property="FontSize" Value="13.5"/><Setter Property="MinHeight" Value="34"/><Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
        <Border x:Name="b" CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1"><ScrollViewer x:Name="PART_ContentHost" Margin="8,6"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#FF2F9BFF"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Pill" TargetType="Button">
      <Setter Property="Height" Value="40"/><Setter Property="FontSize" Value="14.5"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$($c.Sec)"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Grid x:Name="g">
          <Border x:Name="b" CornerRadius="20" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="16,0,16,1"/>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.66"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.38"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" CornerRadius="9" Background="Transparent" Padding="9,6"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.SegOn)"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Tick" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="box" Width="18" Height="18" CornerRadius="9" Background="$($c.Track)" BorderBrush="$($c.SecBorder)" BorderThickness="1" VerticalAlignment="Center">
            <TextBlock x:Name="mark" Text="&#xE73E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
          </Border>
          <ContentPresenter VerticalAlignment="Center" Margin="6,0,0,0"/>
        </StackPanel>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="box" Property="Background" Value="#FF30D158"/><Setter TargetName="mark" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Item" TargetType="ListBoxItem">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Margin" Value="0,0,0,4"/><Setter Property="Foreground" Value="$($c.Text)"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="b" CornerRadius="12" Padding="8" Background="Transparent"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Group)"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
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

    <StackPanel Margin="26,20,26,22" Width="1150">
      <Grid Margin="0,0,0,16">
        <StackPanel Orientation="Horizontal">
          <Grid Width="40" Height="40">
            <Border CornerRadius="11"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#FF44A4FF" Offset="0"/><GradientStop Color="#FF5E5CE6" Offset="1"/></LinearGradientBrush></Border.Background></Border>
            <TextBlock Text="&#xE8C6;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="19" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Grid>
          <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="Clip Review" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock Text="Pick a found clip, say what it is, choose its formats, then make it" Style="{StaticResource Sub}"/>
          </StackPanel>
        </StackPanel>
        <Button x:Name="CloseButton" Style="{StaticResource Pill}" Width="34" Height="34" HorizontalAlignment="Right" VerticalAlignment="Top" IsCancel="True" ToolTip="Close">
          <TextBlock Text="&#xE8BB;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="-12,2,-12,0"/>
        </Button>
      </Grid>

      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="270"/><ColumnDefinition Width="20"/><ColumnDefinition Width="*"/><ColumnDefinition Width="20"/><ColumnDefinition Width="300"/></Grid.ColumnDefinitions>

        <!-- found clips -->
        <StackPanel Grid.Column="0">
          <TextBlock x:Name="ListHead" Text="Found clips" Style="{StaticResource Head}"/>
          <Grid Margin="0,0,0,8">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <Button x:Name="RecPrev" Style="{StaticResource Pill}" Width="36" Height="30" ToolTip="The stream after this one"><TextBlock Text="&lt;" FontSize="14" Margin="-10,-1,-10,0"/></Button>
            <TextBlock x:Name="RecLabel" Grid.Column="1" Text="" FontSize="12.5" FontWeight="SemiBold" TextAlignment="Center" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="6,0"/>
            <Button x:Name="RecNext" Grid.Column="2" Style="{StaticResource Pill}" Width="36" Height="30" ToolTip="The stream before this one"><TextBlock Text="&gt;" FontSize="14" Margin="-10,-1,-10,0"/></Button>
            <Button x:Name="RecAll" Grid.Column="3" Style="{StaticResource Pill}" Height="30" FontSize="12" Margin="6,0,0,0" Content="All" ToolTip="Show the clips from every stream in one list"/>
          </Grid>
          <Border CornerRadius="16" Background="$($c.Group)" Padding="6" Height="602">
            <ListBox x:Name="List" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource Item}"/>
          </Border>
        </StackPanel>

        <!-- watch, mark the payoff, pick formats -->
        <StackPanel Grid.Column="2">
          <TextBlock x:Name="WatchHead" Text="Watch" Style="{StaticResource Head}"/>
          <Border CornerRadius="16" Background="#FF0B0B0D" Height="296">
            <Grid>
              <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" ScrubbingEnabled="True" Stretch="Uniform" Margin="6" Volume="0.6"/>
              <TextBlock x:Name="MediaNote" Text="" Foreground="#B3FFFFFF" FontSize="12.5" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="30"/>
            </Grid>
          </Border>
          <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <Button x:Name="PlayButton" Style="{StaticResource Pill}" Width="78" Height="34" Content="Play"/>
            <Slider x:Name="Seek" Grid.Column="1" Margin="12,0" VerticalAlignment="Center" Minimum="0" Maximum="45" IsMoveToPointEnabled="True" Focusable="False"/>
            <TextBlock x:Name="TimeText" Grid.Column="2" Text="0:00 / 0:00" Style="{StaticResource Sub}" VerticalAlignment="Center" MinWidth="76" TextAlignment="Right"/>
            <Button x:Name="EarlierButton" Grid.Column="3" Style="{StaticResource Pill}" Height="34" FontSize="12" Margin="8,0,0,0" Content="+15 s start" ToolTip="Pulls 15 more seconds from the full recording onto the START of this clip. Press again for more."/>
            <Button x:Name="LaterButton" Grid.Column="4" Style="{StaticResource Pill}" Height="34" FontSize="12" Margin="6,0,0,0" Content="+15 s end" ToolTip="Pulls 15 more seconds from the full recording onto the END of this clip. Press again for more."/>
          </Grid>
          <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <Button x:Name="PayoffButton" Style="{StaticResource Pill}" Height="34" Content="Payoff is here" ToolTip="Pause on the big moment, then press this. The cuts are built around it."/>
            <TextBlock x:Name="PayoffText" Grid.Column="1" Text="" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="12,0,10,0"/>
            <Border Grid.Column="2" CornerRadius="12" Background="$($c.Track)" Padding="3" ToolTip="Switch between the raw clip and the versions already made"><StackPanel x:Name="Versions" Orientation="Horizontal"/></Border>
          </Grid>

          <Grid Margin="0,10,0,0" x:Name="TrackRow">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock Text="Hear" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="4,0,8,0"/>
            <Border Grid.Column="1" CornerRadius="12" Background="$($c.Track)" Padding="3" ToolTip="Listen to everything, only your mic, or only the game. Needs a recording made with separate audio tracks.">
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="HearBoth" GroupName="hear" Tag="both" Content="Both" Style="{StaticResource Seg}" IsChecked="True"/>
                <RadioButton x:Name="HearMe" GroupName="hear" Tag="me" Content="Me" Style="{StaticResource Seg}"/>
                <RadioButton x:Name="HearGame" GroupName="hear" Tag="game" Content="Game" Style="{StaticResource Seg}"/>
              </StackPanel>
            </Border>
            <TextBlock Grid.Column="3" Text="Subtitle" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,8,0"/>
            <Border Grid.Column="4" CornerRadius="12" Background="$($c.Track)" Padding="3" ToolTip="Whose words become the captions when this clip is made.">
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="CapBoth" GroupName="capfrom" Tag="both" Content="Both" Style="{StaticResource Seg}" IsChecked="True"/>
                <RadioButton x:Name="CapMe" GroupName="capfrom" Tag="me" Content="Me" Style="{StaticResource Seg}"/>
                <RadioButton x:Name="CapGame" GroupName="capfrom" Tag="game" Content="Game" Style="{StaticResource Seg}"/>
              </StackPanel>
            </Border>
          </Grid>

          <TextBlock Text="Formats to use (tick more than one and they are combined in ONE clip)" Style="{StaticResource Head}" Margin="4,18,0,7"/>
          <Border CornerRadius="16" Background="$($c.Group)" Padding="10,12">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
$formatCards
            </StackPanel>
          </Border>
          <Border CornerRadius="14" Background="$($c.Group)" Padding="14,9" Margin="0,12,0,0">
            <TextBlock Style="{StaticResource Sub}" LineHeight="17" FontSize="11.5"><Run FontWeight="SemiBold" Text="Hook"/><Run Text=": the first 1 to 3 seconds, the reason to keep watching. It never shows the outcome.  "/><Run FontWeight="SemiBold" Text="Bridge"/><Run Text=": the build-up, only what is needed to follow what is coming.  "/><Run FontWeight="SemiBold" Text="Re-hook"/><Run Text=": a line just before the payoff, for anyone about to leave.  "/><Run FontWeight="SemiBold" Text="Payoff"/><Run Text=": the event that answers the hook. It comes late, never in the first seconds.  "/><Run FontWeight="SemiBold" Text="Resolution"/><Run Text=": a few seconds of reaction, then the clip ends."/></TextBlock>
          </Border>
        </StackPanel>

        <!-- say what it is, then act -->
        <StackPanel Grid.Column="4">
          <Grid Margin="0,0,0,7">
            <TextBlock x:Name="WhyHead" Text="Why this was picked" Style="{StaticResource Head}" Margin="4,6,0,0"/>
            <Border HorizontalAlignment="Right" CornerRadius="11" Background="$($c.Track)" Padding="3">
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="ModeWhy" GroupName="rmode" Content="Why" Style="{StaticResource Seg}" IsChecked="True"/>
                <RadioButton x:Name="ModeChat" GroupName="rmode" Content="Chat with Opus" Style="{StaticResource Seg}" ToolTip="Talk through how this clip should be made, before you make it."/>
              </StackPanel>
            </Border>
          </Grid>
          <Border x:Name="ChatCard" CornerRadius="14" Background="$($c.Group)" Padding="10,10" Margin="0,0,0,16" Visibility="Collapsed">
            <StackPanel>
              <ScrollViewer x:Name="ChatScroll" Height="196" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
                <StackPanel x:Name="ChatLog" Margin="2,0,6,0"/>
              </ScrollViewer>
              <Grid Margin="0,8,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="6"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="6"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <Border CornerRadius="10" Background="$($c.Track)" Padding="8,0" Height="34">
                  <TextBox x:Name="ChatBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" FontSize="13" VerticalContentAlignment="Center" MaxLength="600" ToolTip="Ask about this clip, then press Enter."/>
                </Border>
                <Button x:Name="ChatSend" Grid.Column="2" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Send"/>
                <Button x:Name="ChatClear" Grid.Column="4" Style="{StaticResource Pill}" Height="34" FontSize="12.5" Content="Clear" ToolTip="Forget this chat and start over for this clip."/>
              </Grid>
            </StackPanel>
          </Border>
          <Border x:Name="WhyCard" CornerRadius="14" Background="$($c.Group)" Padding="12,10" Margin="0,0,0,16">
            <StackPanel>
              <TextBlock x:Name="WhyText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
              <TextBlock Text="Hook" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,8,0,1"/>
              <TextBlock x:Name="HookNote" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
              <TextBlock Text="Payoff" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,8,0,1"/>
              <TextBlock x:Name="PayoffNote" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
            </StackPanel>
          </Border>
          <TextBlock Text="What is this clip? (the hook)" Style="{StaticResource Head}"/>
          <TextBox x:Name="TitleBox" Style="{StaticResource Txt}" MaxLength="60" ToolTip="The headline shown at the start. Example: This police chase went wrong"/>
          <TextBlock Text="What's the story?" Style="{StaticResource Head}" Margin="4,16,0,7"/>
          <TextBox x:Name="StoryBox" Style="{StaticResource Txt}" Height="96" MaxLength="400" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" ToolTip="The set-up and what happens. Kept with the clip and carried into the CapCut project name and notes."/>
          <TextBlock Text="Re-hook line (just before the payoff)" Style="{StaticResource Head}" Margin="4,16,0,7"/>
          <TextBox x:Name="RehookBox" Style="{StaticResource Txt}" MaxLength="40"/>
          <TextBlock x:Name="InfoText" Text="" Style="{StaticResource Sub}" Margin="4,14,4,0" LineHeight="18"/>

          <TextBlock Text="Who edits it" Style="{StaticResource Head}" Margin="4,16,0,7"/>
          <Border CornerRadius="11" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="EditMe" GroupName="who" Content="My choices" Style="{StaticResource Seg}" IsChecked="True" ToolTip="Makes the clip from the formats you ticked and what you typed here. A few minutes."/>
              <RadioButton x:Name="EditAi" GroupName="who" Content="AI decides" Style="{StaticResource Seg}" ToolTip="The AI editor makes the best clip it can by its own judgement: start and end, cuts, layouts, zooms, headline, ending. Your ticked formats guide it. A few minutes."/>
              <RadioButton x:Name="EditFree" GroupName="who" Content="AI free hand" Style="{StaticResource Seg}" ToolTip="The AI editor writes its own edit from scratch with no template, so it can do things the app has no button for. About ten minutes, and it uses more of your Claude usage."/>
            </UniformGrid>
          </Border>
          <Button x:Name="AiCutButton" Visibility="Collapsed" Style="{StaticResource Pill}" Content="AI's cut: let the AI edit it" Margin="0,18,0,0" ToolTip="The AI editor makes the best clip it can from this moment by its own judgement: where it starts and ends, what to cut, layouts, zooms, headline, ending. Your ticked formats guide it but do not limit it. It appears under Made clips as AI's cut, next to your own versions."/>
        <Button x:Name="FreeCutButton" Visibility="Collapsed" Style="{StaticResource Pill}" Content="AI free hand (slower)" Margin="0,8,0,0" ToolTip="The AI editor gets the footage and writes its own editing commands, with no template at all, like handing the video to the Claude app. It can do things the app has no button for. Takes around ten minutes and uses more of your Claude usage. It appears under Made clips as AI free hand."/>
        <Button x:Name="MakeButton" Style="{StaticResource Pill}" Content="Make clip" Margin="0,10,0,0" Foreground="White" BorderBrush="#FF0A84FF" Background="#FF0A84FF"/>
          <UniformGrid Rows="1" Margin="0,10,0,0">
            <Button x:Name="SaveButton" Style="{StaticResource Pill}" Content="Save" Margin="0,0,5,0" ToolTip="It's perfect: copy the made versions to Highlights\Posted."/>
            <Button x:Name="CapCutButton" Style="{StaticResource Pill}" Content="Send to CapCut" Margin="5,0,0,0" ToolTip="Open the made version you are watching in CapCut, with everything already on it."/>
          </UniformGrid>
          <UniformGrid Rows="1" Margin="0,10,0,0">
            <Button x:Name="SkipButton" Style="{StaticResource Pill}" Content="Not a clip" Margin="0,0,5,0" Height="34" ToolTip="Mark it as not worth making. Nothing is deleted."/>
            <Button x:Name="DeleteButton" Style="{StaticResource Pill}" Content="Delete clip" Foreground="#FFFF6B61" Margin="5,0,0,0" Height="34" ToolTip="Sends this found clip to the Recycle Bin. Versions already made from it stay under Made clips."/>
          </UniformGrid>
          <TextBlock x:Name="StatusText" Text="" Style="{StaticResource Sub}" Margin="4,14,4,0" LineHeight="18"/>
        </StackPanel>
      </Grid>
    </StackPanel>
  </Grid>
</Window>
"@

$win = [Windows.Markup.XamlReader]::Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
function Fmt([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Load-Image([string]$file) {
    if (-not $file -or -not (Test-Path $file)) { return $null }
    $bmp = New-Object Windows.Media.Imaging.BitmapImage
    $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.CreateOptions = 'IgnoreImageCache'; $bmp.UriSource = [Uri]$file; $bmp.EndInit(); return $bmp
}
$statusLabel = @{ made = 'Made'; saved = 'Saved'; capcut = 'In CapCut'; skipped = 'Not a clip' }
$statusColor = @{ made = '#FF2F9BFF'; saved = '#FF30D158'; capcut = '#FFBF5AF2'; skipped = '#FF8E8E93' }

# ---------- the list ----------
function Get-Thumb($clip) {
    $t = Join-Path (Join-Path $tmp 'thumbs') ("{0}.jpg" -f $clip.Base)
    if (-not (Test-Path $t) -and $ffmpeg) { [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '30', '-i', $clip.Path, '-frames:v', '1', '-update', '1', '-vf', 'scale=192:108', '-q:v', '5', $t) 'Normal') }
    return $t
}
function New-ListItem($clip) {
    $meta = Get-ClipMeta $clip
    $title = if ($meta -and $meta.title) { [string]$meta.title } else { "Highlight $($clip.Rank)" }
    $st = if ($meta) { [string]$meta.status } else { '' }
    $badge = if ($st -and $statusLabel[$st]) { "<Border CornerRadius='7' Background='$($statusColor[$st])' Padding='6,1' HorizontalAlignment='Left' Margin='0,4,0,0'><TextBlock Text='$($statusLabel[$st])' FontSize='10.5' FontWeight='SemiBold' Foreground='White'/></Border>" } else { '' }
    $x = "<Grid xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><Grid.ColumnDefinitions><ColumnDefinition Width='88'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
         "<Border CornerRadius='7' Background='#FF0B0B0D' Width='80' Height='45' HorizontalAlignment='Left' VerticalAlignment='Top'><Image Stretch='UniformToFill'/></Border>" +
         "<StackPanel Grid.Column='1'><TextBlock FontSize='13' FontWeight='SemiBold' TextTrimming='CharacterEllipsis'>$(Get-EmojiXaml $title 13)</TextBlock>" +
         "<TextBlock Text='$([Security.SecurityElement]::Escape($clip.Rec.Substring(5, 5) + ' stream, at ' + $clip.At))' FontSize='11.5' Opacity='0.65'/>$badge</StackPanel></Grid>"
    $g = [Windows.Markup.XamlReader]::Parse($x)
    $g.Children[0].Child.Source = Load-Image (Get-Thumb $clip)
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $g; $li.Tag = $clip
    return $li
}
function Refresh-ListItem($clip) {
    $list = N 'List'
    for ($i = 0; $i -lt $list.Items.Count; $i++) { if ($list.Items[$i].Tag.Path -eq $clip.Path) { $sel = ($list.SelectedIndex -eq $i); $script:quiet = $true; $list.Items[$i] = New-ListItem $clip; if ($sel) { $list.SelectedIndex = $i }; $script:quiet = $false; break } }
}

# ---------- the selected clip ----------
$script:cur = $null; $script:payoff = 30.0; $script:dur = 45.0; $script:drag = $false; $script:quiet = $false
$script:job = $null; $script:pv = $null; $script:playing = $false
function Set-Status([string]$t) { (N 'StatusText').Text = $t }
function Show-Payoff {
    # the Hook cut is built backwards from the payoff: up to 14 s of bridge before it, about 6 s of resolution after
    $p = $script:payoff
    (N 'PayoffText').Text = if ($p -lt 8) { "Payoff at $(Fmt $p): too early, no room for a build-up" } else { "Payoff at $(Fmt $p). Hook cut: about $([int](2 + [Math]::Min(14, $p) + 6)) s" }
}
function Play-File([string]$file, [double]$at = 0) {
    $m = N 'Media'; $m.Stop(); $script:playing = $false; (N 'PlayButton').Content = 'Play'
    $script:startAt = $at
    $m.Source = [Uri]$file; $m.Play(); $m.Pause()   # Play then Pause shows the first frame
}
function Build-Versions {
    $panel = N 'Versions'; $panel.Children.Clear()
    $items = [ordered]@{ 'Raw clip' = $script:cur.Path }
    $made = Get-MadeFiles $script:cur
    $short = @{ hook = 'Hook'; gameplay = 'Game'; story = 'Story'; fill = 'Fill'; fit = 'Fit'; mix = 'Mix'; alt = 'Alt' }
    foreach ($l in $made.Keys) { $items[$short[$l]] = $made[$l] }
    $first = $true
    foreach ($k in $items.Keys) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.FindResource('Seg'); $rb.Content = $k; $rb.Tag = $items[$k]; $rb.GroupName = 'ver'; $rb.IsChecked = $first; $first = $false
        $rb.Add_Click({ param($src, $e) $script:solo = $false; (N 'HearBoth').IsChecked = $true; Play-File ([string]$src.Tag) $(if ($src.Content -eq 'Raw clip') { [Math]::Max(0, $script:payoff - 6) } else { 0 }); (N 'WatchHead').Text = "Watch: $($src.Content)" })
        [void]$panel.Children.Add($rb)
    }
    (N 'SaveButton').IsEnabled = ($made.Count -gt 0)
}
function Start-FormatPreview {
    if ($script:pv -and -not $script:pv.HasExited) { try { $script:pv.Kill() } catch { Add-SilentError $_ } }
    foreach ($l in $Layouts.Keys) { (N "Img_$l").Source = $null }
    $out = Join-Path $tmp 'formats'
    $script:pvFor = $script:cur.Path
    $script:pv = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot $Converter)`" -Path `"$($script:cur.Path)`" -PreviewDir `"$out`" -PreviewAt $($script:payoff.ToString('0.0', $inv)) -Quiet"
}
function Select-Clip($clip) {
    $script:cur = $clip
    $meta = Get-ClipMeta $clip
    (N 'TitleBox').Text = if ($meta) { [string]$meta.title } else { '' }
    (N 'StoryBox').Text = if ($meta -and $meta.story) { [string]$meta.story } elseif ($meta -and $meta.reason) { [string]$meta.reason } else { '' }
    (N 'RehookBox').Text = if ($meta -and $meta.rehook) { [string]$meta.rehook } elseif ([string]$s.rehookText) { [string]$s.rehookText } else { 'Wait for it...' }
    $script:payoff = if ($meta -and $null -ne $meta.payoff) { [double]$meta.payoff } else { 30.0 }
    $chosen = if ($meta -and $meta.formats) { @($meta.formats) } else { @($Layouts.Keys | Where-Object { [bool]$s.($LayoutKey[$_]) }) }
    foreach ($l in $Layouts.Keys) { (N "Fmt_$l").IsChecked = ($chosen -contains $l) }
    (N 'InfoText').Text = "Found in the $($clip.Rec) stream at $($clip.At), ranked $($clip.Rank) by the tool."
    (N 'WhyText').Text = if ($meta -and $meta.why) { [string]$meta.why } elseif ($meta -and $meta.reason) { [string]$meta.reason } else { 'No note was kept for this clip. It was found before the tool started recording its reasons.' }
    (N 'HookNote').Text = if ($meta -and $meta.hookNote) { [string]$meta.hookNote } else { 'Not recorded.' }
    (N 'PayoffNote').Text = if ($meta -and $meta.payoffNote) { [string]$meta.payoffNote } else { "Assumed to be $(Fmt $script:payoff) into the clip. Mark it yourself with Payoff is here." }
    (N 'WatchHead').Text = 'Watch: Raw clip'
    $script:solo = $false; $script:hasTracks = ((Get-AudioTrackCount $clip.Path) -ge 3)
    $script:quietSeg = $true
    (N 'HearBoth').IsChecked = $true
    $cf = if ($meta -and $meta.captionFrom) { [string]$meta.captionFrom } else { 'both' }; if (-not $script:hasTracks) { $cf = 'both' }
    foreach ($n in 'CapBoth', 'CapMe', 'CapGame') { (N $n).IsChecked = ([string](N $n).Tag -eq $cf) }
    foreach ($n in 'HearMe', 'HearGame', 'CapMe', 'CapGame') { (N $n).IsEnabled = $true; (N $n).Opacity = $(if ($script:hasTracks) { 1.0 } else { 0.5 }) }      # always clickable; a click explains when the clip has no separate tracks
    $script:quietSeg = $false
    (N 'TrackRow').ToolTip = if ($script:hasTracks) { $null } else { 'This clip has one mixed audio track. Recordings made from now on keep your mic and the game apart.' }
    Show-Payoff; Build-Versions; Set-Status ''
    if ((N 'ModeChat').IsChecked) { Load-Chat }
    Play-File $clip.Path ([Math]::Max(0, $script:payoff - 6))
    Start-FormatPreview
}
function Save-Fields([hashtable]$more = @{}) {
    $v = @{ title = ([string](N 'TitleBox').Text).Trim(); story = ([string](N 'StoryBox').Text).Trim(); rehook = ([string](N 'RehookBox').Text).Trim()
            payoff = [Math]::Round($script:payoff, 1); formats = @($Layouts.Keys | Where-Object { (N "Fmt_$_").IsChecked }); reviewed = (Get-Date -Format 's') }
    foreach ($k in $more.Keys) { $v[$k] = $more[$k] }
    Set-ClipMeta $script:cur $v
}
# Runs the converter for the current clip with its own headline, re-hook, payoff and formats.
function Start-Convert([string]$kind) {
    $formats = @($Layouts.Keys | Where-Object { (N "Fmt_$_").IsChecked })
    $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json
    $o = [ordered]@{}; foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value }
    foreach ($l in $Layouts.Keys) { $o[$LayoutKey[$l]] = ($kind -eq 'make' -and $formats -contains $l) }
    $o.blur = $o.layoutFit; $o.crop = $o.layoutFill
    $o.editKit = ($kind -eq 'capcut'); $o.hook = $true
    $o.hookText = ([string](N 'TitleBox').Text).Trim(); $o.rehookText = ([string](N 'RehookBox').Text).Trim()
    $sf = Join-Path $tmp 'job-settings.json'; [IO.File]::WriteAllText($sf, ($o | ConvertTo-Json -Depth 5))
    $proc = $null; if (-not ($kind -eq 'make' -and $formats.Count -ge 2)) { $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot $Converter)`" -Path `"$($script:cur.Path)`" -PeakOffset $($script:payoff.ToString('0.0', $inv)) -SettingsOverride `"$sf`" -Quiet" }
    if ($kind -eq 'make' -and $formats.Count -ge 2) {
        # several formats: one clip that uses them together (and an alternate, if the planner sees a second good way to cut it)
        foreach ($l in $Layouts.Keys) { $o[$LayoutKey[$l]] = $false }; [IO.File]::WriteAllText($sf, ($o | ConvertTo-Json -Depth 5))
        $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Make-Story.ps1')`" -Path `"$($script:cur.Path)`" -Formats `"$($formats -join ',')`" -PeakOffset $($script:payoff.ToString('0.0', $inv)) -SettingsOverride `"$sf`" -Quiet"
        $script:job = @{ Proc = $proc; Kind = $kind; Clip = $script:cur; Started = Get-Date; Formats = @('mix'); Mixed = $true }
    } else {
    $script:job = @{ Proc = $proc; Kind = $kind; Clip = $script:cur; Started = Get-Date; Formats = $formats }
    }
    foreach ($b in 'MakeButton', 'CapCutButton', 'SaveButton', 'SkipButton', 'DeleteButton') { (N $b).IsEnabled = $false }
}
function Finish-Job {
    $job = $script:job; $script:job = $null; $clip = $job.Clip
    foreach ($b in 'MakeButton', 'CapCutButton', 'SkipButton', 'DeleteButton') { (N $b).IsEnabled = $true }
    if ($job.Kind -eq 'make') {
        $made = Get-MadeFiles $clip
        $fresh = @($job.Formats | Where-Object { $made.Contains($_) -and (Get-Item $made[$_]).LastWriteTime -ge $job.Started.AddSeconds(-2) })
        $missing = @($job.Formats | Where-Object { $fresh -notcontains $_ })
        if ($fresh) { Set-ClipMeta $clip @{ status = 'made' } }
        if ($script:cur.Path -eq $clip.Path) {
            Build-Versions
            if ($fresh) {
                $msg = "Made: $((($fresh | ForEach-Object { $MadeName[$_] }) -join ', ')). It is under the Made clips tab."
                if ($job.Mixed -and $made.Contains('alt') -and (Get-Item $made['alt']).LastWriteTime -ge $job.Started.AddSeconds(-2)) { $msg = "Made one clip that uses your formats together, plus an Alternate cut of the same moment. Both are under the Made clips tab." }
                elseif ($job.Mixed) { $msg = "Made one clip that uses your formats together. It is under the Made clips tab." }
                if ($Embedded) {
                    # take the user straight to the finished clip in the Made clips tab
                    try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-select.txt'), [string]$made[$fresh[0]]); [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'library') } catch { Add-SilentError $_ }
                }
                if ($missing) { $msg += " Not made: $((($missing | ForEach-Object { $MadeName[$_] }) -join ', ')) (see ClipHotkeys.log)." }
                Set-Status $msg
            } else { Set-Status 'Nothing was made. The reason is in ClipHotkeys.log.' }
        }
        Write-Log "$($clip.Base): made $($fresh -join ', ')$(if ($missing) { '; not made ' + ($missing -join ', ') })"
    } else {
        $kit = Join-Path (Join-Path $clip.Dir 'CapCut') $clip.Base
        if (Test-Path $kit) {
            Set-ClipMeta $clip @{ status = 'capcut' }
            $capMsg = Show-InCapCut
            if ($script:cur.Path -eq $clip.Path) { Set-Status "Sent to CapCut. $capMsg"; (N 'SaveButton').IsEnabled = ((Get-MadeFiles $clip).Count -gt 0) }
            Write-Log "$($clip.Base): sent to CapCut"
        } elseif ($script:cur.Path -eq $clip.Path) { Set-Status 'The CapCut kit was not made. The reason is in ClipHotkeys.log.' }
    }
    Refresh-ListItem $clip
}

# ---------- behaviour ----------
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase] -and $e.OriginalSource -isnot [Windows.Shapes.Shape]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
$media = N 'Media'
$media.Add_MediaOpened({
    if ($media.NaturalDuration.HasTimeSpan) { $d = $media.NaturalDuration.TimeSpan.TotalSeconds; (N 'Seek').Maximum = $d; if ($media.Source.LocalPath -eq $script:cur.Path) { $script:dur = $d; if ($script:payoff -gt $d - 2) { $script:payoff = [Math]::Max(0, $d / 2); Show-Payoff } } }
    $media.Position = [TimeSpan]::FromSeconds([Math]::Max(0, $script:startAt)); (N 'MediaNote').Text = ''
})
$media.Add_MediaFailed({ param($src, $e) (N 'MediaNote').Text = "This video can't be played here. Use the file in your Videos folder instead.`n$($e.ErrorException.Message)" })
$media.Add_MediaEnded({ $media.Pause(); $script:playing = $false; (N 'PlayButton').Content = 'Play' })
(N 'PlayButton').Add_Click({
    if ($script:playing) { $media.Pause(); $script:playing = $false; (N 'PlayButton').Content = 'Play' }
    else { if ($media.NaturalDuration.HasTimeSpan -and $media.Position -ge $media.NaturalDuration.TimeSpan - [TimeSpan]::FromMilliseconds(300)) { $media.Position = [TimeSpan]::Zero }; $media.Play(); $script:playing = $true; (N 'PlayButton').Content = 'Pause' }
})
$seek = N 'Seek'
$seek.Add_PreviewMouseLeftButtonDown({ $script:drag = $true })
$seek.Add_PreviewMouseLeftButtonUp({ $media.Position = [TimeSpan]::FromSeconds($seek.Value); $script:drag = $false })
$seek.Add_ValueChanged({ if ($script:drag) { $media.Position = [TimeSpan]::FromSeconds($seek.Value) } })
(N 'PayoffButton').Add_Click({
    if (-not $script:cur -or ($media.Source.LocalPath -ne $script:cur.Path -and -not $script:solo)) { Set-Status 'Switch back to Raw clip to mark the payoff.'; return }
    $script:payoff = [Math]::Round($media.Position.TotalSeconds, 1); Show-Payoff; Save-Fields; Start-FormatPreview
    Set-Status "Payoff set at $(Fmt $script:payoff). The cuts are built around this moment."
})
(N 'List').Add_SelectionChanged({ if ($script:quiet) { return }; $it = (N 'List').SelectedItem; if ($it) { if ($script:cur) { Save-Fields }; Select-Clip $it.Tag } })
# Makes the clip from what the form says now. Returns $true when it started; otherwise the status line says why not.
function Start-MakeFromForm {
    if (-not $script:cur) { return $false }
    if ($script:job) { Set-Status 'A clip is already being made. This one can be made when that is done.'; return $false }
    $formats = @($Layouts.Keys | Where-Object { (N "Fmt_$_").IsChecked })
    if (-not $formats) { Set-Status 'Tick at least one format first.'; return $false }
    if ($formats -contains 'hook' -and $script:payoff -lt 8) { Set-Status "The payoff is marked $(Fmt $script:payoff) into this clip. A Hook cut needs the viewer to be hooked first and then wait for the payoff, so it has to be at least 8 seconds in. Mark a later payoff, or untick Hook cut."; return $false }
    if ($formats -contains 'hook' -and -not ([string](N 'TitleBox').Text).Trim()) { Set-Status 'The Hook cut needs a hook. Say what this clip is in the first box, or untick Hook cut.'; (N 'TitleBox').Focus() | Out-Null; return $false }
    Save-Fields; Start-Convert 'make'
    Set-Status $(if ($formats.Count -ge 2) { "Making ONE clip that uses $((($formats | ForEach-Object { $Layouts[$_] }) -join ', ')) together. Opus plans which is on screen when, then it is made: a few minutes. You can keep watching." } else { "Making the $($Layouts[$formats[0]])... about a minute. You can keep watching." })
    return $true
}
# One Make button. Who edits is chosen just above it: you, the AI editor, or the AI editor with a free hand.
(N 'MakeButton').Add_Click({
    if ((N 'EditMe').IsChecked) { [void](Start-MakeFromForm); return }
    if ($script:aiJob) { Set-Status 'The AI editor is still working on a clip. It can take one at a time; this one can be made when that is done.'; return }
    $which = if ((N 'EditFree').IsChecked) { 'FreeCutButton' } else { 'AiCutButton' }
    (N $which).RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
})
(N 'FreeCutButton').Add_Click({
    if (-not $script:cur -or $script:aiJob) { return }
    $res = Join-Path $tmp ("freecut-" + [Guid]::NewGuid().ToString('N') + '.json')
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Make-FreeCut.ps1')`" -Path `"$($script:cur.Path)`" -PeakOffset $($script:payoff.ToString('0.0', $inv)) -ResultFile `"$res`" -Quiet"
    $script:aiJob = @{ Proc = $proc; Result = $res }
    (N 'AiCutButton').IsEnabled = $false; (N 'FreeCutButton').IsEnabled = $false; (N 'FreeCutButton').Content = 'The AI is editing free-hand...'
    Set-Status 'The AI editor is building its own edit of this moment from scratch. This one takes around ten minutes. You can keep reviewing other clips meanwhile; it will show under Made clips as AI free hand.'
})
# AI's cut: the AI editor makes its own version of this moment. It runs on the side, so reviewing can carry on.
$script:aiJob = $null
(N 'AiCutButton').Add_Click({
    if (-not $script:cur -or $script:aiJob) { return }
    $fm = @($Layouts.Keys | Where-Object { (N "Fmt_$_").IsChecked }); if (-not $fm) { $fm = @('none') }
    $res = Join-Path $tmp ("aicut-" + [Guid]::NewGuid().ToString('N') + '.json')
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Make-AiCut.ps1')`" -Path `"$($script:cur.Path)`" -Formats `"$($fm -join ',')`" -PeakOffset $($script:payoff.ToString('0.0', $inv)) -ResultFile `"$res`" -Quiet"
    $script:aiJob = @{ Proc = $proc; Result = $res }
    (N 'AiCutButton').IsEnabled = $false; (N 'FreeCutButton').IsEnabled = $false; (N 'AiCutButton').Content = 'The AI is cutting it...'
    Set-Status 'The AI editor is making its own cut of this moment. It takes a few minutes. You can keep reviewing other clips meanwhile; it will show under Made clips as AI''s cut.'
})
# What the chat does once the plan is agreed: put it in the form and make the clip, with no extra button to press.
function Invoke-ChatPlan([string]$json, $clip) {
    $did = Set-FormFromChat $json
    if (-not $did) { [void](Add-Bubble 'Nothing in that plan could be used, so nothing was made.' 'note'); return }
    if (Start-MakeFromForm) { Add-ChatNote $clip "[Clip Studio] The clip is being made with: $did."; [void](Add-Bubble "Making the clip now with: $did. It will be under Made clips in a few minutes." 'note') }
    else { $why = [string](N 'StatusText').Text; Add-ChatNote $clip "[Clip Studio] The form was filled in ($did) but the clip was not made: $why"; [void](Add-Bubble "Filled in: $did. Not made yet: $why" 'note') }
}
(N 'CapCutButton').Add_Click({
    # Only a clip you have made and are looking at goes to CapCut, exactly as made.
    if (-not $script:cur) { return }
    $made = Get-MadeFiles $script:cur
    if ($made.Count -eq 0) { Set-Status 'Make the clip first. Then pick the version you want next to "Raw clip" and press Send to CapCut.'; return }
    $pick = $null; foreach ($rb in @((N 'Versions').Children)) { if ($rb.IsChecked -and $rb.Content -ne 'Raw clip') { $pick = [string]$rb.Tag } }
    if (-not $pick) { Set-Status 'Pick which made version to send: press Mix, Hook, Game or Story next to "Raw clip", then press Send to CapCut.'; return }
    Save-Fields; Set-Status 'Sending this version to CapCut...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    try {
        $layout = ([regex]::Match([IO.Path]::GetFileNameWithoutExtension($pick), ' (hook|gameplay|story|fill|fit|mix|alt) \d+x\d+$')).Groups[1].Value
        $title = ([string](N 'TitleBox').Text).Trim(); if (-not $title) { $title = "Highlight $($script:cur.Rank)" }
        $msg = Send-ClipToCapCut $pick "$title ($($MadeName[$layout]))"
        Set-ClipMeta $script:cur @{ status = 'capcut' }; Refresh-ListItem $script:cur; Write-Log "$($script:cur.Base): $layout version sent to CapCut as made"
        Set-Status $msg
    } catch { Write-Log "send to CapCut failed: $($_.Exception.Message)"; Set-Status "It could not be sent to CapCut: $($_.Exception.Message)" }
})
(N 'SaveButton').Add_Click({
    if (-not $script:cur) { return }
    $made = Get-MadeFiles $script:cur
    if ($made.Count -eq 0) { Set-Status 'Make the clip first, then save it.'; return }
    $posted = Join-Path $hlRoot 'Posted'; New-Item -ItemType Directory -Force $posted | Out-Null
    $title = ([string](N 'TitleBox').Text).Trim() -replace '[\\/:*?"<>|]', ''
    foreach ($l in $made.Keys) { $name = if ($title) { "$title ($($MadeName[$l])).mp4" } else { Split-Path $made[$l] -Leaf }; Copy-Item $made[$l] (Join-Path $posted $name) -Force }
    Save-Fields @{ status = 'saved' }; Refresh-ListItem $script:cur
    Write-Log "$($script:cur.Base): saved $($made.Count) file(s) to Posted"
    Set-Status "Saved $($made.Count) file$(if ($made.Count -ne 1) { 's' }) to:`n$posted"
})
(N 'SkipButton').Add_Click({ if (-not $script:cur) { return }; Save-Fields @{ status = 'skipped' }; Refresh-ListItem $script:cur; Set-Status 'Marked as not a clip. Nothing was deleted.' })
(N 'DeleteButton').Add_Click({
    $clip = $script:cur; if (-not $clip) { return }
    if ($script:job -and $script:job.Clip.Path -eq $clip.Path) { Set-Status 'This clip is being worked on right now. Wait until it is done, then delete it.'; return }
    if ((N 'DeleteButton').Content -ne 'Press again to delete') { (N 'DeleteButton').Content = 'Press again to delete'; Set-Status 'This sends the found clip to the Recycle Bin. Versions already made from it stay under Made clips.'; return }
    (N 'DeleteButton').Content = 'Delete clip'
    try {
        if ($script:pv -and -not $script:pv.HasExited) { try { $script:pv.Kill() } catch { Add-SilentError $_ } }
        $media.Stop(); $media.Close(); $media.Source = $null
        Add-Type -AssemblyName Microsoft.VisualBasic
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($clip.Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
    } catch { Set-Status "Could not delete it: $($_.Exception.Message)"; return }
    if (Test-Path -LiteralPath $clip.Path) { Set-Status 'It was not deleted; the file is still there.'; return }
    Write-Log "$($clip.Base): found clip sent to the Recycle Bin"
    $list = N 'List'; $i = $list.SelectedIndex; $script:cur = $null
    $script:quiet = $true; if ($i -ge 0) { $list.Items.RemoveAt($i) }; $script:quiet = $false
    $script:clips = @($clips | Where-Object { $_.Path -ne $clip.Path }); Update-ListHead
    if ($list.Items.Count) { $list.SelectedIndex = [Math]::Min([Math]::Max($i, 0), $list.Items.Count - 1) }
    else { (N 'MediaNote').Text = 'No found clips left.'; foreach ($b in 'MakeButton', 'CapCutButton', 'SaveButton', 'SkipButton', 'DeleteButton', 'EarlierButton', 'LaterButton', 'PayoffButton', 'PlayButton') { (N $b).IsEnabled = $false } }
    Set-Status 'Sent to the Recycle Bin.'
})
(N 'List').Add_SelectionChanged({ (N 'DeleteButton').Content = 'Delete clip' })
# ---------- chat with Opus about a found clip, before it is made ----------
$script:chat = $null; $script:chatWait = $null
$brushes = New-Object Windows.Media.BrushConverter
function Get-ChatFile($clip) { return (Join-Path (Join-Path $env:TEMP 'clip-chat') (($clip.Base -replace '[^\w\- ]', '_') + '.json')) }
function Add-ChatNote($clip, [string]$text) {
    try {
        $f = Get-ChatFile $clip; $hist = @()
        if (Test-Path $f) { $hist = @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) }
        $hist += [pscustomobject]@{ role = 'bot'; text = $text; apply = ''; fill = '' }
        New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
        Save-TextSafe $f (ConvertTo-Json @($hist) -Depth 4)
    } catch { Add-SilentError $_ }
}
# Puts the bot's suggestion into the form. Nothing is made until Make clip is pressed.
function Set-FormFromChat([string]$json) {
    $clip = $script:cur; if (-not $clip) { return '' }
    $f = $null; try { $f = $json | ConvertFrom-Json } catch { return '' }
    $did = @(); $has = { param($k) $f.PSObject.Properties[$k] -and $null -ne $f.$k }
    if (& $has 'headline') { (N 'TitleBox').Text = ([string]$f.headline).Trim(); $did += 'headline' }
    if (& $has 'story') { (N 'StoryBox').Text = ([string]$f.story).Trim(); $did += 'story' }
    if (& $has 'rehook') { (N 'RehookBox').Text = ([string]$f.rehook).Trim(); $did += 're-hook line' }
    if (& $has 'payoff') { try { $p = [double]$f.payoff; if ($p -ge 0 -and $p -lt $script:dur) { $script:payoff = [Math]::Round($p, 1); Show-Payoff; Start-FormatPreview; $did += "payoff at $(Fmt $script:payoff)" } } catch { Add-SilentError $_ } }
    if (& $has 'formats') { $want = @($f.formats | ForEach-Object { ([string]$_).ToLower() }); if (@($want | Where-Object { $Layouts.Contains($_) })) { foreach ($l in $Layouts.Keys) { (N "Fmt_$l").IsChecked = ($want -contains $l) }; $did += 'formats' } }
    $metaSet = @{}
    if (& $has 'caption_from') { $cf = ([string]$f.caption_from).ToLower(); if (@('me', 'game', 'both') -contains $cf -and ($cf -eq 'both' -or $script:hasTracks)) { $script:quietSeg = $true; foreach ($n in 'CapBoth', 'CapMe', 'CapGame') { (N $n).IsChecked = ([string](N $n).Tag -eq $cf) }; $script:quietSeg = $false; $metaSet.captionFrom = $cf; $did += "captions from $cf" } }
    if (& $has 'ending') { $en = ([string]$f.ending).ToLower(); if (@('none', 'wasted') -contains $en) { $metaSet.ending = $en; $did += $(if ($en -eq 'wasted') { 'WASTED ending' } else { 'no ending effect' }) } }
    if ($f.PSObject.Properties['zooms'] -and $null -ne $f.zooms) {
        $zs = @($f.zooms | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.at } | ForEach-Object { $tg = ([string]$_.target).ToLower(); if (@('game', 'face', 'all') -notcontains $tg) { $tg = 'game' }
            [pscustomobject]@{ at = [Math]::Round([Math]::Max(0.0, [double]$_.at), 2); seconds = [Math]::Round([Math]::Min(8.0, [Math]::Max(0.4, [double]$_.seconds)), 2); amount = [Math]::Round([Math]::Min(2.5, [Math]::Max(1.05, [double]$_.amount)), 2); target = $tg } } | Select-Object -First 12)
        $metaSet.zooms = @($zs); $did += "$($zs.Count) zoom$(if ($zs.Count -ne 1) { 's' })"
    }
    Save-Fields $metaSet
    if (-not $did) { return '' }
    return ($did -join ', ')
}
function Add-Bubble([string]$text, [string]$who, [string]$fill = '') {
    $b = New-Object Windows.Controls.Border; $b.CornerRadius = New-Object Windows.CornerRadius 11; $b.Padding = New-Object Windows.Thickness 10, 7, 10, 8; $b.MaxWidth = 240
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $text; $t.TextWrapping = 'Wrap'; $t.FontSize = 12.5; $t.LineHeight = 17
    if ($who -eq 'user') { $b.Background = $brushes.ConvertFromString('#FF0A6BEB'); $t.Foreground = [Windows.Media.Brushes]::White; $b.HorizontalAlignment = 'Right'; $b.Margin = New-Object Windows.Thickness 24, 0, 0, 8 }
    else { $b.Background = $brushes.ConvertFromString($c.Track); $b.HorizontalAlignment = 'Left'; $b.Margin = New-Object Windows.Thickness 0, 0, 24, 8; if ($who -eq 'note') { $t.Opacity = 0.7 } }
    if ($fill) {
        $sp = New-Object Windows.Controls.StackPanel; [void]$sp.Children.Add($t)
        $btn = New-Object Windows.Controls.Button; $btn.Style = $win.FindResource('Pill'); $btn.Height = 30; $btn.FontSize = 12; $btn.Margin = New-Object Windows.Thickness 0, 8, 0, 0
        $btn.Content = 'Make it this way'; $btn.Tag = $fill
        $btn.Add_Click({ param($src, $e) $src.IsEnabled = $false; Invoke-ChatPlan ([string]$src.Tag) $script:cur })
        [void]$sp.Children.Add($btn); $b.Child = $sp
    } else { $b.Child = $t }
    [void](N 'ChatLog').Children.Add($b); (N 'ChatScroll').ScrollToEnd()
    return $b
}
function Load-Chat {
    $log = N 'ChatLog'; $log.Children.Clear(); $script:chatWait = $null
    $clip = $script:cur
    foreach ($b in 'ChatSend', 'ChatClear') { (N $b).IsEnabled = [bool]$clip -and -not $script:chat }
    (N 'ChatBox').IsEnabled = [bool]$clip
    if (-not $clip) { return }
    $hist = @(); $f = Get-ChatFile $clip
    if (Test-Path $f) { try { $hist = @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    if (-not $hist) { [void](Add-Bubble 'Talk this clip through before you make it: is it worth making, what should the hook say, where is the payoff, which formats. When you are happy, say "make it" and Opus makes the clip the way you agreed. It has what is said and six frames, not the video. Answers take up to a minute.' 'note') }
    $last = $hist.Count - 1; $k = 0
    foreach ($h in $hist) {
        $txt = [string]$h.text
        $who = if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' }
        [void](Add-Bubble ($txt -replace '^\[Clip Studio\]\s*', '') $who $(if ($k -eq $last) { [string]$h.fill } else { '' })); $k++
    }
    if ($script:chat -and $script:chat.ClipPath -eq $clip.Path) { [void](Add-Bubble $script:chat.Text 'user'); $script:chatWait = Add-Bubble 'Opus is thinking...' 'note' }
}
function Set-Mode {
    $chatOn = [bool](N 'ModeChat').IsChecked
    (N 'ChatCard').Visibility = if ($chatOn) { 'Visible' } else { 'Collapsed' }
    (N 'WhyCard').Visibility = if ($chatOn) { 'Collapsed' } else { 'Visible' }
    (N 'WhyHead').Text = if ($chatOn) { 'Talk it through' } else { 'Why this was picked' }
    if ($chatOn) { Load-Chat }
}
function Start-Chat {
    $clip = $script:cur; if (-not $clip -or $script:chat) { return }
    $text = ([string](N 'ChatBox').Text).Trim(); if (-not $text) { return }
    Save-Fields      # so the bot sees the form as it stands
    $res = Join-Path $tmp ("chat-" + [Guid]::NewGuid().ToString('N') + '.json'); $msgFile = "$res.msg.txt"
    [IO.File]::WriteAllText($msgFile, $text, (New-Object Text.UTF8Encoding($false)))
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Chat-Clip.ps1')`" -File `"$($clip.Path)`" -MessageFile `"$msgFile`" -ResultFile `"$res`""
    $script:chat = @{ Proc = $proc; Result = $res; MsgFile = $msgFile; ClipPath = $clip.Path; Clip = $clip; Text = $text }
    (N 'ChatBox').Text = ''; foreach ($b in 'ChatSend', 'ChatClear') { (N $b).IsEnabled = $false }
    [void](Add-Bubble $text 'user'); $script:chatWait = Add-Bubble 'Opus is thinking...' 'note'
}
(N 'ModeWhy').Add_Click({ Set-Mode }); (N 'ModeChat').Add_Click({ Set-Mode })
(N 'ChatSend').Add_Click({ Start-Chat })
(N 'ChatBox').Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Return') { $e.Handled = $true; Start-Chat } })
(N 'ChatClear').Add_Click({ $clip = $script:cur; if (-not $clip -or $script:chat) { return }; Remove-Item (Get-ChatFile $clip) -Force -ErrorAction SilentlyContinue; Load-Chat })
# ---------- separate audio tracks: hear one side, and pick whose words are captioned ----------
foreach ($n in 'HearBoth', 'HearMe', 'HearGame') {
    (N $n).Add_Click({ param($src, $e)
        if ($script:quietSeg -or -not $script:cur) { return }
        $who = [string]$src.Tag; $pos = 0.0; try { $pos = $media.Position.TotalSeconds } catch { Add-SilentError $_ }
        foreach ($rb in @((N 'Versions').Children)) { if ($rb.Content -eq 'Raw clip') { $rb.IsChecked = $true } }; (N 'WatchHead').Text = 'Watch: Raw clip'
        if ($who -eq 'both') { $script:solo = $false; Play-File $script:cur.Path $pos; Set-Status ''; return }
        if (-not $script:hasTracks) { $script:quietSeg = $true; (N 'HearBoth').IsChecked = $true; $script:quietSeg = $false; Set-Status 'This clip has one mixed sound track, so your mic and the game cannot be played apart. It was recorded before separate tracks were turned on. Clips from recordings made from now on can be.'; return }
        # the same picture with just that one sound, copied without re-encoding so it is instant
        $soloFile = Join-Path $tmp "solo-$who.mp4"
        try { $media.Stop(); $media.Close(); $media.Source = $null } catch { Add-SilentError $_ }
        $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-i', $script:cur.Path, '-map', '0:v:0', '-map', "0:a:$(Get-AudioTrackIndex $script:cur.Path $who)", '-c', 'copy', $soloFile) 'Normal'
        if ($r.ExitCode -ne 0 -or -not (Test-Path $soloFile)) { $script:solo = $false; $script:quietSeg = $true; (N 'HearBoth').IsChecked = $true; $script:quietSeg = $false; Play-File $script:cur.Path $pos; Set-Status 'That track could not be played on its own.'; return }
        $script:solo = $true; Play-File $soloFile $pos
        Set-Status $(if ($who -eq 'me') { 'Hearing only your mic.' } else { 'Hearing only the game.' })
    })
}
foreach ($n in 'CapBoth', 'CapMe', 'CapGame') {
    (N $n).Add_Click({ param($src, $e)
        if ($script:quietSeg -or -not $script:cur) { return }
        if (-not $script:hasTracks -and [string]$src.Tag -ne 'both') { $script:quietSeg = $true; (N 'CapBoth').IsChecked = $true; $script:quietSeg = $false; Set-Status 'This clip has one mixed sound track, so captions cannot be limited to you or the game. It was recorded before separate tracks were turned on. Clips from recordings made from now on can be.'; return }
        Set-ClipMeta $script:cur @{ captionFrom = [string]$src.Tag }
        Set-Status $(switch ([string]$src.Tag) { 'me' { 'Captions will show only what you say. Press Make clip to apply it.' } 'game' { 'Captions will show only what is said in the game. Press Make clip to apply it.' } default { 'Captions will show everything that is said. Press Make clip to apply it.' } })
    })
}
# ---------- the clip starts too late: pull earlier footage in from the full recording ----------
function Get-VideoSeconds([string]$file) {
    $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-i', $file) 'Normal'
    $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)')
    if ($m.Success) { return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, $inv) }
    return 0.0
}
(N 'EarlierButton').Add_Click({
    $clip = $script:cur; if (-not $clip) { return }
    if ($script:job) { Set-Status 'Wait until the clip being made is done, then try again.'; return }
    $rec = Get-ChildItem $videos -File -Filter "$($clip.Rec).*" -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(mp4|mkv|mov)$' } | Select-Object -First 1
    if (-not $rec) { Set-Status "The full recording ($($clip.Rec)) is no longer in your Videos folder, so there is no earlier footage to add."; return }
    $meta = Get-ClipMeta $clip; $lead = if ($meta -and $meta.leadAdded) { [double]$meta.leadAdded } else { 0.0 }
    $at = 0.0; foreach ($x in ($clip.At -split ':')) { $at = $at * 60 + [double]$x }
    $curStart = [Math]::Max(0.0, $at - $lead)
    if ($curStart -lt 1) { Set-Status 'This clip already starts at the very beginning of the recording.'; return }
    $add = [Math]::Min(15.0, $curStart); $newStart = $curStart - $add
    Save-Fields
    if ($script:pv -and -not $script:pv.HasExited) { try { $script:pv.Kill() } catch { Add-SilentError $_ } }
    $media.Stop(); $media.Close(); $media.Source = $null
    $oldDur = Get-VideoSeconds $clip.Path; if ($oldDur -le 0) { $oldDur = $script:dur }
    $out = Join-Path $tmp 'earlier.mp4'
    $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $newStart.ToString('0.###', $inv), '-i', $rec.FullName, '-t', ($oldDur + $add).ToString('0.###', $inv), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $out) 'Normal'
    $newDur = if ($r.ExitCode -eq 0) { Get-VideoSeconds $out } else { 0.0 }
    if ($newDur -le $oldDur) { Write-Log "$($clip.Base): start earlier failed: $($r.Error)"; Select-Clip $clip; Set-Status 'Could not add earlier footage. The clip is unchanged; the reason is in ClipHotkeys.log.'; return }
    try { Move-Item -LiteralPath $out -Destination $clip.Path -Force -ErrorAction Stop } catch { Select-Clip $clip; Set-Status "Could not replace the clip: $($_.Exception.Message)"; return }
    $gained = $newDur - $oldDur
    Set-ClipMeta $clip @{ leadAdded = [Math]::Round($lead + $gained, 1); payoff = [Math]::Round($script:payoff + $gained, 1) }
    Write-Log "$($clip.Base): start moved $([Math]::Round($gained, 1)) s earlier"
    Select-Clip $clip; Play-File $clip.Path 0
    Set-Status "Added $([int][Math]::Round($gained)) seconds to the start. Press again for more. Versions and CapCut projects made before still have the old start: press Send to CapCut (or Make clip) to get one with the new start."
})
(N 'LaterButton').Add_Click({
    # the clip stops too soon: pull later footage in from the full recording
    $clip = $script:cur; if (-not $clip) { return }
    if ($script:job) { Set-Status 'Wait until the clip being made is done, then try again.'; return }
    $rec = Get-ChildItem $videos -File -Filter "$($clip.Rec).*" -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(mp4|mkv|mov)$' } | Select-Object -First 1
    if (-not $rec) { Set-Status "The full recording ($($clip.Rec)) is no longer in your Videos folder, so there is no later footage to add."; return }
    $meta = Get-ClipMeta $clip; $lead = if ($meta -and $meta.leadAdded) { [double]$meta.leadAdded } else { 0.0 }; $tail = if ($meta -and $meta.tailAdded) { [double]$meta.tailAdded } else { 0.0 }
    $at = 0.0; foreach ($x in ($clip.At -split ':')) { $at = $at * 60 + [double]$x }
    $curStart = [Math]::Max(0.0, $at - $lead)
    Save-Fields; $pos = 0.0; try { $pos = $media.Position.TotalSeconds } catch { Add-SilentError $_ }
    if ($script:pv -and -not $script:pv.HasExited) { try { $script:pv.Kill() } catch { Add-SilentError $_ } }
    $media.Stop(); $media.Close(); $media.Source = $null
    $oldDur = Get-VideoSeconds $clip.Path; if ($oldDur -le 0) { $oldDur = $script:dur }
    $out = Join-Path $tmp 'later.mp4'
    $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $curStart.ToString('0.###', $inv), '-i', $rec.FullName, '-t', ($oldDur + 15).ToString('0.###', $inv), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $out) 'Normal'
    $newDur = if ($r.ExitCode -eq 0) { Get-VideoSeconds $out } else { 0.0 }
    if ($newDur -le $oldDur + 0.5) { Remove-Item $out -Force -ErrorAction SilentlyContinue; Select-Clip $clip; Set-Status $(if ($r.ExitCode -eq 0) { 'The recording ends here, so there is no later footage to add.' } else { 'Could not add later footage. The clip is unchanged; the reason is in ClipHotkeys.log.' }); if ($r.ExitCode -ne 0) { Write-Log "$($clip.Base): end later failed: $($r.Error)" }; return }
    try { Move-Item -LiteralPath $out -Destination $clip.Path -Force -ErrorAction Stop } catch { Select-Clip $clip; Set-Status "Could not replace the clip: $($_.Exception.Message)"; return }
    $gained = $newDur - $oldDur
    Set-ClipMeta $clip @{ tailAdded = [Math]::Round($tail + $gained, 1) }
    Write-Log "$($clip.Base): end moved $([Math]::Round($gained, 1)) s later"
    Select-Clip $clip; Play-File $clip.Path ([Math]::Max(0.0, $oldDur - 3))
    Set-Status "Added $([int][Math]::Round($gained)) seconds to the end. Press again for more. If the big moment is now later, mark it with Payoff is here. Versions made before still have the old ending: press Make clip to get one with the new one."
})
(N 'CloseButton').Add_Click({ $win.Close() })

$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(200)
$timer.Add_Tick({
    if ($media.Source) {
        if (-not $script:drag) { $script:drag2 = $true; $seek.Value = $media.Position.TotalSeconds; $script:drag2 = $false }
        (N 'TimeText').Text = "$(Fmt $media.Position.TotalSeconds) / $(Fmt $seek.Maximum)"
    }
    if ($script:job -and $script:job.Proc.HasExited) { Finish-Job }
    if ($script:aiJob -and $script:aiJob.Proc.HasExited) {
        $aj = $script:aiJob; $script:aiJob = $null; $ar = $null
        try { $ar = Get-Content $aj.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $aj.Result -Force -ErrorAction SilentlyContinue
        (N 'AiCutButton').IsEnabled = $true; (N 'AiCutButton').Content = "AI's cut: let the AI edit it"; (N 'FreeCutButton').IsEnabled = $true; (N 'FreeCutButton').Content = 'AI free hand (slower)'
        Set-Status $(if ($ar) { "$([string]$ar.summary)$(if ($ar.ok) { ' It is under the Made clips tab.' })" } else { 'The AI''s cut did not finish. The reason is in the activity log on the Home tab.' })
    }
    if ($script:chat -and $script:chat.Proc.HasExited) {
        $ch = $script:chat; $script:chat = $null; $r = $null
        try { $r = Get-Content $ch.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
        Remove-Item $ch.Result, $ch.MsgFile -Force -ErrorAction SilentlyContinue
        $here = ($script:cur -and $script:cur.Path -eq $ch.ClipPath)
        if ($here -and (N 'ModeChat').IsChecked) {
            if ($script:chatWait) { (N 'ChatLog').Children.Remove($script:chatWait); $script:chatWait = $null }
            if ($r -and $r.ok) {
                [void](Add-Bubble ([string]$r.reply) 'bot' $(if ($r.fillNow) { '' } else { [string]$r.fill }))
                if ($r.fillNow -and [string]$r.fill) { Invoke-ChatPlan ([string]$r.fill) $ch.Clip }
                foreach ($n in @($r.saved | ForEach-Object { $_ })) { if ($n -and $n -notlike 'Noted for the app*') { [void](Add-Bubble ([string]$n) 'note') } }
            } else { [void](Add-Bubble $(if ($r -and $r.error) { [string]$r.error } else { 'No answer came back. Try again.' }) 'note'); if (-not (N 'ChatBox').Text) { (N 'ChatBox').Text = $ch.Text } }
        }
        foreach ($b in 'ChatSend', 'ChatClear') { (N $b).IsEnabled = [bool]$script:cur }
    }
    if ($script:pv -and $script:pv.HasExited) {
        $script:pv = $null
        if ($script:cur -and $script:pvFor -eq $script:cur.Path) { foreach ($l in $Layouts.Keys) { (N "Img_$l").Source = Load-Image (Join-Path (Join-Path $tmp 'formats') "$l.png") } }
    }
})
$win.Add_Closed({
    $timer.Stop(); try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ }
    if ($script:cur) { try { Save-Fields } catch { Add-SilentError $_ } }
    if ($script:pv -and -not $script:pv.HasExited) { try { $script:pv.Kill() } catch { Add-SilentError $_ } }
    Remove-Item (Join-Path $tmp 'formats') -Recurse -Force -ErrorAction SilentlyContinue
})

# ---------- one stream at a time ----------
# The list shows the clips of one recording. $script:recFilter is that recording's name, or '' for every stream.
$script:recFilter = $null
function Get-RecLabel([string]$rec) { try { return [DateTime]::ParseExact($rec, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture).ToString('ddd d MMM, h:mm tt') } catch { return $rec } }
function Get-Recs { return @($clips | ForEach-Object Rec | Sort-Object -Unique -Descending) }
function Get-ShownClips { if ($script:recFilter) { return @($clips | Where-Object { $_.Rec -eq $script:recFilter }) }; return @($clips) }
function Update-ListHead {
    $recs = @(Get-Recs); $n = (N 'List').Items.Count
    if ($script:recFilter) {
        $i = [array]::IndexOf($recs, $script:recFilter)
        (N 'ListHead').Text = "Found clips: $n in this stream (stream $($i + 1) of $($recs.Count))"
        (N 'RecLabel').Text = (Get-RecLabel $script:recFilter)
        (N 'RecPrev').IsEnabled = ($i -gt 0); (N 'RecNext').IsEnabled = ($i -ge 0 -and $i -lt $recs.Count - 1)
    } else {
        (N 'ListHead').Text = "Found clips: $n from $($recs.Count) stream$(if ($recs.Count -ne 1) { 's' })"
        (N 'RecLabel').Text = 'All streams'; (N 'RecPrev').IsEnabled = $false; (N 'RecNext').IsEnabled = ($recs.Count -gt 0)
    }
    (N 'RecAll').IsEnabled = [bool]$script:recFilter
}
function Show-Stream([string]$rec) {
    if ($script:cur) { try { Save-Fields } catch { Add-SilentError $_ } }
    $script:recFilter = $rec
    $l = N 'List'; $script:quiet = $true; $l.Items.Clear(); foreach ($clip in (Get-ShownClips)) { [void]$l.Items.Add((New-ListItem $clip)) }; $script:quiet = $false
    $script:cur = $null; Update-ListHead
    $has = ($l.Items.Count -gt 0)
    foreach ($b in 'MakeButton', 'CapCutButton', 'SkipButton', 'DeleteButton', 'EarlierButton', 'LaterButton', 'PayoffButton', 'PlayButton') { (N $b).IsEnabled = $has }
    if ($has) { (N 'MediaNote').Text = ''; $l.SelectedIndex = 0 }
    else { try { $media.Stop(); $media.Source = $null } catch { Add-SilentError $_ }; (N 'SaveButton').IsEnabled = $false; (N 'MediaNote').Text = if ($clips.Count) { 'No found clips for this stream.' } else { 'No found clips yet. They appear here after a recording has been searched for highlights.' } }
}
# Which stream to open on: the one asked for, else the newest that still has clips you have not dealt with, else the newest.
function Get-StartStream([string]$want) {
    $recs = @(Get-Recs); if (-not $recs) { return '' }
    if ($want -and $recs -contains $want) { return $want }
    foreach ($r in $recs) { foreach ($cl in @($clips | Where-Object { $_.Rec -eq $r })) { $mt = Get-ClipMeta $cl; if (-not $mt -or -not $mt.status) { return $r } } }
    return $recs[0]
}
(N 'RecPrev').Add_Click({ $recs = @(Get-Recs); $i = [array]::IndexOf($recs, $script:recFilter); if ($i -gt 0) { Show-Stream $recs[$i - 1] } })
(N 'RecNext').Add_Click({ $recs = @(Get-Recs); if (-not $script:recFilter) { if ($recs) { Show-Stream $recs[0] } } else { $i = [array]::IndexOf($recs, $script:recFilter); if ($i -ge 0 -and $i -lt $recs.Count - 1) { Show-Stream $recs[$i + 1] } } })
(N 'RecAll').Add_Click({ Show-Stream '' })

# ---------- start ----------
$list = N 'List'
$script:quiet = $true; Show-Stream (Get-StartStream ''); $script:quiet = $false


if ($Preview) {
    # Draw the window to a picture without showing it (the video area stays empty).
    $first = @(Get-ShownClips) | Select-Object -First 1
    if ($first) { $script:quiet = $true; $list.SelectedIndex = 0; $script:quiet = $false; $script:cur = $first; Select-Clip $first; if ($script:pv) { [void]$script:pv.WaitForExit(120000) }; foreach ($l in $Layouts.Keys) { (N "Img_$l").Source = Load-Image (Join-Path (Join-Path $tmp 'formats') "$l.png") } }
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen(); $rect = [Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)
    $dc.DrawRectangle((New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromRgb(0x2B, 0x3A, 0x67)), ([Windows.Media.Color]::FromRgb(0x8E, 0x4B, 0x7A)), 35), $null, $rect)
    $dc.DrawRectangle((New-Object Windows.Media.VisualBrush $root), $null, $rect); $dc.Close()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    try { $media.Close() } catch { Add-SilentError $_ }
    return
}
if ($SelfTest) {
    $clip = $clips | Where-Object { $_.Base -like $SelfTest } | Select-Object -First 1
    if (-not $clip) { "no clip matches $SelfTest"; return }
    Select-Clip $clip
    (N 'TitleBox').Text = $SelfTestTitle; (N 'StoryBox').Text = 'Self-test of Make clip.'
    foreach ($l in $Layouts.Keys) { (N "Fmt_$l").IsChecked = ($l -eq 'hook') }
    Save-Fields; Start-Convert 'make'; [void]$script:job.Proc.WaitForExit(600000); Finish-Job
    "status: $((N 'StatusText').Text)"; "made: $((Get-MadeFiles $clip).Keys -join ', ')"; "meta: $((Get-ClipMeta $clip) | ConvertTo-Json -Compress)"
    if ($script:pv -and -not $script:pv.HasExited) { try { $script:pv.Kill() } catch { Add-SilentError $_ } }
    try { $media.Close() } catch { Add-SilentError $_ }
    return
}
if ($Embedded) {
    # Hand the page's contents to the Clip Studio window; this script's own window is never shown.
    $root = N 'Root'; $panel = $root.Children[$root.Children.Count - 1]; $root.Children.Remove($panel)
    $panel.Children.RemoveAt(0)          # the page's own title bar and close button
    $panel.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $panel
    function Enter-Page {
        # pick up clips found since the page was first opened
        $now = @(Get-ChildItem $hlRoot -Recurse -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\(Formatted|Vertical|CapCut|Posted|AI cuts)\\' } | Sort-Object FullName)
        $changed = ($now.Count -ne $clips.Count -or (($now | ForEach-Object FullName) -join '|') -ne (($clips | ForEach-Object Path) -join '|'))
        if ($changed) {
            $script:clips = @($now | ForEach-Object {
                $m = [regex]::Match($_.BaseName, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
                [pscustomobject]@{ Path = $_.FullName; Base = $_.BaseName; Dir = $_.DirectoryName; Rec = $m.Groups['rec'].Value; Rank = [int]$m.Groups['rank'].Value; At = ($m.Groups['at'].Value -replace '-', ':') }
            })
        }
        # Home leaves a note saying which recording was selected there
        $want = $null; $wf = Join-Path $env:TEMP 'clipstudio-review-rec.txt'
        if (Test-Path $wf) { try { $want = ([IO.File]::ReadAllText($wf)).Trim() } catch { Add-SilentError $_ }; Remove-Item $wf -Force -ErrorAction SilentlyContinue }
        $timer.Start()
        if ($want -and @(Get-Recs) -notcontains $want) {
            Show-Stream (Get-StartStream ''); Set-Status "No clips have been found yet for the $(Get-RecLabel $want) recording, so this is the newest stream that has some. To search that recording, select it on Home and press Find highlights."
        } elseif ($want -and $want -ne $script:recFilter) { Show-Stream $want }
        elseif ($changed -or $null -eq $script:recFilter) { Show-Stream $(if ($script:recFilter -and @(Get-Recs) -contains $script:recFilter) { $script:recFilter } else { Get-StartStream '' }) }
        elseif ((N 'List').Items.Count -and (N 'List').SelectedIndex -lt 0) { (N 'List').SelectedIndex = 0 }
        # coming back to the tab: load the raw clip again (the list of made versions may have changed too)
        if ($script:cur -and -not $media.Source -and (Test-Path -LiteralPath $script:cur.Path)) { try { Build-Versions; (N 'HearBoth').IsChecked = $true; (N 'WatchHead').Text = 'Watch: Raw clip'; Play-File $script:cur.Path ([Math]::Max(0, $script:payoff - 6)) } catch { Add-SilentError $_ } }
    }    function Leave-Page {
        if ($script:cur) { try { Save-Fields } catch { Add-SilentError $_ } }
        # let go of the video file, so another tab can remake or replace it
        try { $media.Stop(); $media.Close(); $media.Source = $null; $script:playing = $false; $script:solo = $false; (N 'PlayButton').Content = 'Play' } catch { Add-SilentError $_ }
    }
    function Close-Page {
        $timer.Stop(); try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ }
        if ($script:cur) { try { Save-Fields } catch { Add-SilentError $_ } }
        if ($script:pv -and -not $script:pv.HasExited) { try { $script:pv.Kill() } catch { Add-SilentError $_ } }
        Remove-Item (Join-Path $tmp 'formats') -Recurse -Force -ErrorAction SilentlyContinue
    }
    return
}
$win.Add_Loaded({ $win.Activate() | Out-Null; $timer.Start(); if ((N 'List').Items.Count -and (N 'List').SelectedIndex -lt 0) { (N 'List').SelectedIndex = 0 } })
[void]$win.ShowDialog()
