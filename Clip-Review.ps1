# Clip Review: manual mode. Go through the clips the tool found BEFORE they are edited:
#   watch the raw clip, say what it is (headline) and what the story is, mark the payoff, tick the formats to make,
#   then Make clip. If the result is perfect: Save (copies it to Highlights\Posted). To fine-tune it: Send to CapCut.
# What you type is kept in clips.json next to the clips. ASCII-only source; glyphs are character codes.
param([string]$Converter = 'Convert-Clip.ps1', [string]$Preview,
      [switch]$Embedded,   # load as a page inside the Clip Studio window instead of opening its own window
      [string]$SelfTest, [string]$SelfTestTitle = 'Test headline')   # -SelfTest "<clip name pattern>": run Make clip (Hook cut only) for that clip without showing the window

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
. (Join-Path $PSScriptRoot 'Stages.ps1')      # Save asks the rule of the Post stage (Save-ClipToPost)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$inv = [Globalization.CultureInfo]::InvariantCulture
$s = Get-ClipSettings
foreach ($k in 'layoutHook', 'rehookText') { if (-not $s.PSObject.Properties[$k]) { $v = $null; try { $v = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).$k } catch { Add-SilentError $_ }; $s | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force } }
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [review] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

$videos = Get-RecordingFolder; $hlRoot = Get-HighlightsRoot
$tmp = Join-Path $env:TEMP 'clip-review'; New-Item -ItemType Directory -Force (Join-Path $tmp 'thumbs') | Out-Null
$ffmpeg = Get-ClipFfmpeg
$tag = ([string]$s.ratio) -replace ':', 'x'; if (-not $tag) { $tag = '9x16' }
$Layouts = [ordered]@{ gameplay = 'Camera on top'; fill = 'Full screen'; fit = 'Whole picture'; hook = 'Hook cut'; story = 'Story cut' }      # three plain views first, then the two ready-made recipes
$RawName = "Before it's made"      # the found clip, before any version of it is made
$MadeName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version' }     # every kind of finished clip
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
    Update-ClipMeta (Join-Path $clip.Dir 'clips.json') $clip.Base $values
}
function Get-MadeFiles($clip) {
    $made = [ordered]@{}
    foreach ($l in @($Layouts.Keys) + 'mix', 'alt') { $f = Join-Path (Join-Path $clip.Dir 'Formatted') "$($clip.Base) $l $tag.mp4"; if (Test-Path $f) { $made[$l] = $f } }
    return $made
}
$clips = @(Get-FoundClipFiles | ForEach-Object {
        $m = [regex]::Match($_.BaseName, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
        [pscustomobject]@{ Path = $_.FullName; Base = $_.BaseName; Dir = $_.DirectoryName; Rec = $m.Groups['rec'].Value; Rank = [int]$m.Groups['rank'].Value; At = ($m.Groups['at'].Value -replace '-', ':') }
    })

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$pageW = $(if ($c.Room) { 1288 } else { 1150 })      # Control room: the page uses the width the window gives it (up to the 1340 of the content area less its margins), not a narrow column on the left; every other look keeps its width

$formatCards = ($Layouts.Keys | ForEach-Object {
@"
              <StackPanel Margin="3,0,3,8">
                $(Get-ClipThumbXaml $c 90 160 "<Image x:Name='Img_$_' Width='90' Height='160' Stretch='Uniform' RenderOptions.BitmapScalingMode='HighQuality'><Image.Clip><RectangleGeometry Rect='0,0,90,160' RadiusX='10' RadiusY='10'/></Image.Clip></Image>" 10)
                <CheckBox MinHeight="44" x:Name="Fmt_$_" Style="{StaticResource Tick}" Content="$($Layouts[$_])" Margin="0,7,0,0" HorizontalAlignment="Center"/>
              </StackPanel>
"@ }) -join "`n"

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip Review" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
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

    <StackPanel Margin="26,20,26,22" Width="$pageW">
      <Grid Margin="0,0,0,16">
        <StackPanel Orientation="Horizontal">
          <Grid Width="40" Height="40">
            <Border CornerRadius="11"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="$($c.Accent)" Offset="0"/>$($c.GradMid)<GradientStop Color="$($c.AccentHover)" Offset="1"/></LinearGradientBrush></Border.Background></Border>
            <TextBlock Text="&#xE8C6;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="19" Foreground="$($c.AccentText)" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Grid>
          <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="Clip Review" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock Text="Pick a found clip, say what it is, choose its formats, then make it" Style="{StaticResource Sub}"/>
          </StackPanel>
        </StackPanel>
        <Button x:Name="CloseButton" Style="{StaticResource Pill}" Width="34" Height="44" HorizontalAlignment="Right" VerticalAlignment="Top" IsCancel="True" ToolTip="Close">
          <TextBlock Text="&#xE8BB;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="-12,2,-12,0"/>
        </Button>
      </Grid>

      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="270"/><ColumnDefinition Width="20"/><ColumnDefinition Width="*"/><ColumnDefinition Width="20"/><ColumnDefinition Width="372"/></Grid.ColumnDefinitions>

        <!-- found clips -->
        <StackPanel Grid.Column="0">
          <TextBlock x:Name="ListHead" Text="Found clips" Style="{StaticResource Head}" TextWrapping="Wrap"/>
          <Grid Margin="0,0,0,8">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <Button x:Name="RecPrev" Style="{StaticResource Pill}" Width="44" Height="44" ToolTip="The stream after this one"><TextBlock Text="&lt;" FontSize="14" Margin="-10,-1,-10,0"/></Button>
            <TextBlock x:Name="RecLabel" Grid.Column="1" Text="" FontSize="12.5" FontWeight="SemiBold" TextAlignment="Center" VerticalAlignment="Center" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" Margin="6,0"/>
            <Button x:Name="RecNext" Grid.Column="2" Style="{StaticResource Pill}" Width="44" Height="44" ToolTip="The stream before this one"><TextBlock Text="&gt;" FontSize="14" Margin="-10,-1,-10,0"/></Button>
            <Button x:Name="RecAll" Grid.Column="3" Style="{StaticResource Pill}" Height="44" FontSize="12" Margin="6,0,0,0" Content="All" ToolTip="Show the clips from every stream in one list"/>
          </Grid>
          <Border CornerRadius="16" Background="$($c.Group)" Padding="6" Height="602">
            <Grid>
              <ListBox x:Name="List" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.VerticalScrollBarVisibility="Auto" ScrollViewer.CanContentScroll="False" ItemContainerStyle="{StaticResource Item}"/>
              <Border x:Name="EmptyBox" Visibility="Collapsed"/>
            </Grid>
          </Border>
        </StackPanel>

        <!-- the result: watch it, mark the payoff, pick the version -->
        <StackPanel Grid.Column="2">
          <TextBlock x:Name="WatchHead" Text="Watch" Style="{StaticResource Head}"/>
          <Border CornerRadius="16" Background="$($c.Stage)" Height="270">
            <Grid>
              <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" ScrubbingEnabled="True" Stretch="Uniform" Margin="6" Volume="0.6"/>
              <Border x:Name="MediaEmpty" CornerRadius="17" Margin="-1" Background="$($c.Group)" BorderBrush="$($c.Hair)" BorderThickness="1" Visibility="Collapsed"/>
            </Grid>
          </Border>
          <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <Button x:Name="PlayButton" Tag="&#xE768;" Style="{StaticResource Pill}" Width="96" Height="44" Content="Play"/>
            <Slider Height="44" x:Name="Seek" Grid.Column="1" Margin="12,0" VerticalAlignment="Center" Minimum="0" Maximum="45" IsMoveToPointEnabled="True" Focusable="False"/>
            <TextBlock x:Name="TimeText" Grid.Column="2" Text="0:00 / 0:00" Style="{StaticResource Sub}" VerticalAlignment="Center" MinWidth="76" TextAlignment="Right"/>
          </Grid>
          <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Button x:Name="PayoffButton" Tag="&#xE7C1;" Style="{StaticResource Pill}" Height="44" Content="Key moment is here" ToolTip="Pause on the big moment, then press this. The cuts are built around it."/>
            <TextBlock x:Name="PayoffText" Grid.Column="1" Text="" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="12,0,10,0"/>
          </Grid>
          <Border HorizontalAlignment="Left" CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,10,0,0" ToolTip="Switch between the clip before it is made and the versions already made"><WrapPanel x:Name="Versions" Orientation="Horizontal"/></Border>
        </StackPanel>

        <!-- the details: one tab open at a time, then the one thing to do -->
        <StackPanel Grid.Column="4">
          <Grid Margin="0,0,0,7">
            <TextBlock x:Name="WhyHead" Text="This clip" Style="{StaticResource Head}" Margin="4,6,0,0"/>
            <Border HorizontalAlignment="Right" CornerRadius="11" Background="$($c.Track)" Padding="3">
              <StackPanel Orientation="Horizontal">
                <RadioButton Height="44" MinWidth="44" x:Name="ModeWhy" GroupName="rmode" Content="Info" Style="{StaticResource Seg}" IsChecked="True" ToolTip="Why this clip was picked, and where it was found."/>
                <RadioButton Height="44" MinWidth="44" x:Name="ModeEdit" GroupName="rmode" Content="Edit" Style="{StaticResource Seg}" ToolTip="The headline, the story, the re-hook line, who edits it, and the start and end."/>
                <RadioButton Height="44" MinWidth="44" x:Name="ModeFormats" GroupName="rmode" Content="Formats" Style="{StaticResource Seg}" ToolTip="Which formats to make, whose sound to hear and whose words to caption."/>
                <RadioButton Height="44" MinWidth="44" x:Name="ModeChat" GroupName="rmode" Content="Chat" Style="{StaticResource Seg}" ToolTip="Talk through how this clip should be made, before you make it, with Claude."/>
              </StackPanel>
            </Border>
          </Grid>
          <Border x:Name="WhyCard" CornerRadius="14" Background="$($c.Group)" Padding="12,10">
            <StackPanel>
              <TextBlock x:Name="InfoText" Text="" Style="{StaticResource Sub}" LineHeight="18"/>
              <Expander x:Name="FoldWhy" Style="{StaticResource Fold}" Header="Why?" Margin="0,4,0,0" IsExpanded="False" ToolTip="Why the tool picked this clip.">
                <TextBlock x:Name="WhyText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
              </Expander>
              <Expander x:Name="FoldWhyMore" Style="{StaticResource Fold}" Header="How it opens, and where the key moment is" Margin="0,0,0,0" IsExpanded="False">
                <StackPanel>
                  <TextBlock Text="Hook" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,2,0,1"/>
                  <TextBlock x:Name="HookNote" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
                  <TextBlock Text="Key moment" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,8,0,1"/>
                  <TextBlock x:Name="PayoffNote" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
                </StackPanel>
              </Expander>
              <Expander x:Name="FoldGloss" Style="{StaticResource Fold}" Header="What the terms mean" ToolTip="What Hook, Bridge, Re-hook, Key moment and Resolution mean." Margin="0,0,0,0" IsExpanded="False">
                <TextBlock Style="{StaticResource Sub}" LineHeight="17" FontSize="11.5"><Run FontWeight="SemiBold" Text="Hook"/><Run Text=": the first 1 to 3 seconds, the reason to keep watching. It never shows the outcome.  "/><Run FontWeight="SemiBold" Text="Bridge"/><Run Text=": the build-up, only what is needed to follow what is coming.  "/><Run FontWeight="SemiBold" Text="Re-hook"/><Run Text=": a line just before the key moment, for anyone about to leave.  "/><Run FontWeight="SemiBold" Text="Key moment"/><Run Text=": the event that answers the hook. It comes late, never in the first seconds.  "/><Run FontWeight="SemiBold" Text="Resolution"/><Run Text=": a few seconds of reaction, then the clip ends."/></TextBlock>
              </Expander>
            </StackPanel>
          </Border>
          <StackPanel x:Name="EditCard" Visibility="Collapsed">
            <TextBlock Text="Headline (the hook)" Style="{StaticResource Head}"/>
            <TextBox MinHeight="44" x:Name="TitleBox" Style="{StaticResource Txt}" MaxLength="60" ToolTip="The headline shown at the start. Example: This police chase went wrong"/>
            <TextBlock Text="Story" Style="{StaticResource Head}" Margin="4,14,0,7"/>
            <TextBox x:Name="StoryBox" Style="{StaticResource Txt}" Height="84" MaxLength="400" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" ToolTip="The set-up and what happens. Kept with the clip and carried into the CapCut project name and notes."/>
            <TextBlock Text="Re-hook line" Style="{StaticResource Head}" Margin="4,14,0,7" ToolTip="A line just before the key moment, for anyone about to leave."/>
            <TextBox MinHeight="44" x:Name="RehookBox" Style="{StaticResource Txt}" MaxLength="40" ToolTip="A line just before the key moment, for anyone about to leave."/>
            <TextBlock Text="Who edits it" Style="{StaticResource Head}" Margin="4,14,0,7"/>
            <Border CornerRadius="11" Background="$($c.Track)" Padding="3">
              <UniformGrid Rows="1">
                <RadioButton Height="44" x:Name="EditMe" GroupName="who" Content="My choices" Style="{StaticResource Seg}" IsChecked="True" ToolTip="Makes the clip from the formats you ticked and what you typed here. A few minutes."/>
                <RadioButton Height="44" x:Name="EditAi" GroupName="who" Content="AI decides" Style="{StaticResource Seg}" ToolTip="The AI editor makes the best clip it can by its own judgement: start and end, cuts, layouts, zooms, headline, ending. Your ticked formats guide it. A few minutes."/>
                <RadioButton Height="44" x:Name="EditFree" GroupName="who" Content="AI free hand" Style="{StaticResource Seg}" ToolTip="The AI editor writes its own edit from scratch with no template, so it can do things the app has no button for. About ten minutes, and it uses more of your Claude usage."/>
              </UniformGrid>
            </Border>
            <TextBlock Text="Start and end" Style="{StaticResource Head}" Margin="4,14,0,7"/>
            <UniformGrid Rows="1">
              <Button x:Name="EarlierButton" Style="{StaticResource Pill}" Height="44" FontSize="12" Margin="0,0,4,0" Content="+15 s start" ToolTip="Pulls 15 more seconds from the full recording onto the START of this clip. Press again for more."/>
              <Button x:Name="LaterButton" Style="{StaticResource Pill}" Height="44" FontSize="12" Margin="4,0,0,0" Content="+15 s end" ToolTip="Pulls 15 more seconds from the full recording onto the END of this clip. Press again for more."/>
            </UniformGrid>
          </StackPanel>
          <StackPanel x:Name="FormatsCard" Visibility="Collapsed">
            <TextBlock Text="Formats to use" Style="{StaticResource Head}" ToolTip="Tick more than one and they are combined in ONE clip."/>
            <Border CornerRadius="16" Background="$($c.Group)" Padding="8,10,8,2">
              <WrapPanel Orientation="Horizontal" HorizontalAlignment="Center">
$formatCards
              </WrapPanel>
            </Border>
            <TextBlock Text="Tick two or more to combine them in one clip." Style="{StaticResource Sub}" Margin="4,6,0,0"/>
            <Grid x:Name="TrackRow" Margin="0,12,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <TextBlock Text="Hear" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="4,0,12,0"/>
              <Border Grid.Column="1" HorizontalAlignment="Left" CornerRadius="12" Background="$($c.Track)" Padding="3" ToolTip="Listen to everything, only your mic, or only the game. Needs a recording made with separate audio tracks.">
                <StackPanel Orientation="Horizontal">
                  <RadioButton Height="44" x:Name="HearBoth" GroupName="hear" Tag="both" Content="Both" Style="{StaticResource Seg}" IsChecked="True"/>
                  <RadioButton Height="44" x:Name="HearMe" GroupName="hear" Tag="me" Content="Me" Style="{StaticResource Seg}"/>
                  <RadioButton Height="44" x:Name="HearGame" GroupName="hear" Tag="game" Content="Game" Style="{StaticResource Seg}"/>
                </StackPanel>
              </Border>
              <TextBlock Grid.Row="1" Text="Subtitle" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="4,8,12,0"/>
              <Border Grid.Row="1" Grid.Column="1" HorizontalAlignment="Left" CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,8,0,0" ToolTip="Whose words become the captions when this clip is made.">
                <StackPanel Orientation="Horizontal">
                  <RadioButton Height="44" x:Name="CapBoth" GroupName="capfrom" Tag="both" Content="Both" Style="{StaticResource Seg}" IsChecked="True"/>
                  <RadioButton Height="44" x:Name="CapMe" GroupName="capfrom" Tag="me" Content="Me" Style="{StaticResource Seg}"/>
                  <RadioButton Height="44" x:Name="CapGame" GroupName="capfrom" Tag="game" Content="Game" Style="{StaticResource Seg}"/>
                </StackPanel>
              </Border>
            </Grid>
          </StackPanel>
          <Border x:Name="ChatCard" CornerRadius="14" Background="$($c.Group)" Padding="10,10" Visibility="Collapsed">
            <StackPanel>
              <ScrollViewer x:Name="ChatScroll" Height="250" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
                <StackPanel x:Name="ChatLog" Margin="2,0,6,0"/>
              </ScrollViewer>
              <Grid Margin="0,8,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="6"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="6"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <Border CornerRadius="10" Background="$($c.Track)" Padding="8,0" Height="44">
                  <TextBox x:Name="ChatBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" FontSize="13" VerticalContentAlignment="Center" MaxLength="600" ToolTip="Ask about this clip, then press Enter. Claude can say if it is worth making, what the hook should say, where the key moment is and which formats. When you are happy, say make it. It has what is said and six frames, not the video. Answers take up to a minute."/>
                </Border>
                <Button x:Name="ChatSend" Tag="&#xE724;" Grid.Column="2" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="Send"/>
                <Button x:Name="ChatClear" Grid.Column="4" Style="{StaticResource Pill}" Height="44" FontSize="12.5" Content="Clear" ToolTip="Forget this chat and start over for this clip."/>
              </Grid>
            </StackPanel>
          </Border>
          <Button Height="44" x:Name="AiCutButton" Tag="&#xE99A;" Visibility="Collapsed" Style="{StaticResource Pill}" Content="AI's cut: let the AI edit it" Margin="0,18,0,0" ToolTip="The AI editor makes the best clip it can from this clip by its own judgement: where it starts and ends, what to cut, layouts, zooms, headline, ending. Your ticked formats guide it but do not limit it. It appears in the Library, under Finished, as AI's cut, next to your own versions."/>
          <Button Height="44" x:Name="FreeCutButton" Tag="&#xE945;" Visibility="Collapsed" Style="{StaticResource Pill}" Content="AI free hand (slower)" Margin="0,8,0,0" ToolTip="The AI editor gets the footage and writes its own editing commands, with no template at all, like handing the video to the Claude app. It can do things the app has no button for. Takes around ten minutes and uses more of your Claude usage. It appears in the Library, under Finished, as AI free hand."/>
          <Button Height="48" x:Name="MakeButton" Tag="&#xE8C6;" Style="{StaticResource Blue}" Content="Make clip" Margin="0,16,0,0"/>
          <Expander x:Name="FoldMore" Style="{StaticResource Fold}" Header="More" Margin="0,6,0,0" IsExpanded="False" ToolTip="Ready to post, send to CapCut, not a clip, delete.">
            <StackPanel>
              <Grid Margin="0,2,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="1.1*"/></Grid.ColumnDefinitions>
                <Button Height="44" x:Name="SaveButton" Tag="&#xE74E;" Style="{StaticResource Pill}" Content="Ready to post" FontSize="12.5" Margin="0,0,4,0" ToolTip="Every made version of this clip goes to the Post tab."/>
                <Button Height="44" x:Name="CapCutButton" Grid.Column="1" Tag="&#xE72D;" Style="{StaticResource Pill}" Content="Send to CapCut" FontSize="12.5" Margin="4,0,0,0" ToolTip="Open the made version you are watching in CapCut, with everything already on it."/>
              </Grid>
              <UniformGrid Rows="1" Margin="0,10,0,0">
                <Button x:Name="SkipButton" Tag="&#xE711;" Style="{StaticResource Pill}" Content="Not a clip" Margin="0,0,5,0" Height="44" ToolTip="Mark it as not worth making. Nothing is deleted."/>
                <Button x:Name="DeleteButton" Tag="&#xE74D;" Style="{StaticResource Pill}" Content="Delete clip" Foreground="$($c.Bad)" Margin="5,0,0,0" Height="44" ToolTip="Sends this found clip to the Recycle Bin. Versions already made from it stay in the Library, under Finished."/>
              </UniformGrid>
            </StackPanel>
          </Expander>
          <TextBlock x:Name="StatusText" Text="" Style="{StaticResource Sub}" Margin="4,10,4,0" LineHeight="18"/>
        </StackPanel>
      </Grid>
    </StackPanel>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
# An empty state in the box called $name: one icon, one line, an optional smaller line. With no line the box goes away.
function Set-Empty([string]$name, [string]$code = '', [string]$line = '', [string]$sub = '') {
    $box = N $name
    if (-not $line) { $box.Child = $null; $box.Visibility = 'Collapsed'; return }
    if ($line.StartsWith('{')) { $line = '{}' + $line }
    if ($sub.StartsWith('{')) { $sub = '{}' + $sub }
    try { $box.Child = $global:ClipXaml.Parse((Get-ClipEmptyXaml $c $code $line $sub)) } catch { Add-SilentError $_ }
    $box.Visibility = 'Visible'
}
# The Play button says what pressing it does, in its word and in its icon.
function Set-PlayLook([bool]$playing) {
    $b = N 'PlayButton'
    if ($playing) { $b.Content = 'Pause'; $b.Tag = [string][char]0xE769 } else { $b.Content = 'Play'; $b.Tag = [string][char]0xE768 }
    if ($c.Calm) { Start-ClipIconBlur $b }
}
# The picture laid over a thumbnail tile, with the tile's rounded corners.
function Get-ThumbImageXaml([int]$w, [int]$h, [int]$r = 8) {
    return "<Image Width='$w' Height='$h' Stretch='UniformToFill' RenderOptions.BitmapScalingMode='HighQuality'><Image.Clip><RectangleGeometry Rect='0,0,$w,$h' RadiusX='$r' RadiusY='$r'/></Image.Clip></Image>"
}
# Nothing to show at all: the list and the player each say so, and the format cards go back to their quiet tiles.
function Show-NoClips([string]$line, [string]$sub = '') {
    Set-Empty 'EmptyBox' 'E721' $line $sub
    Set-Empty 'MediaEmpty' 'E714' 'Nothing to watch yet.' 'A found clip plays here.'
    foreach ($fk in $Layouts.Keys) { (N "Img_$fk").Source = $null }
    Set-PlayLook $false
}
function Fmt([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Load-Image([string]$file) {
    if (-not $file -or -not (Test-Path $file)) { return $null }
    $bmp = New-Object Windows.Media.Imaging.BitmapImage
    $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.CreateOptions = 'IgnoreImageCache'; $bmp.UriSource = [Uri]$file; $bmp.EndInit(); return $bmp
}
$statusLabel = @{ made = 'Made'; saved = 'In Post'; capcut = 'In CapCut'; skipped = 'Not a clip' }
$statusLook = @{ made = @{ Bg = $c.Track; Fg = $c.Sub; Line = $c.SecBorder }; saved = @{ Bg = $c.Track; Fg = $c.Sub; Line = $c.SecBorder }; capcut = @{ Bg = $c.Track; Fg = $c.Text; Line = $c.SecBorder }; skipped = @{ Bg = $c.Track; Fg = $c.Faint; Line = $c.Hair } }

# ---------- the list ----------
function Get-Thumb($clip) {
    $t = Join-Path (Join-Path $tmp 'thumbs') ("{0}-432.jpg" -f $clip.Base)
    # 30 seconds in is usually near the moment; a clip shorter than that gets its picture from its first second instead
    foreach ($at in '30', '1') { if (-not (Test-Path $t) -and $ffmpeg) { [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $at, '-i', $clip.Path, '-frames:v', '1', '-update', '1', '-vf', 'scale=432:244', '-q:v', '4', $t) 'Normal') } }
    return $t
}
function New-ListItem($clip) {
    $meta = Get-ClipMeta $clip
    $title = if ($meta -and $meta.title) { [string]$meta.title } else { "Clip $($clip.Rank)" }
    $st = if ($meta) { [string]$meta.status } else { '' }
    $look = $statusLook[$st]
    $badge = if ($st -and $statusLabel[$st]) { "<Border Grid.Column='1' CornerRadius='8' Background='$($look.Bg)' BorderBrush='$($look.Line)' BorderThickness='1' Padding='6,1' VerticalAlignment='Center' Margin='8,0,0,0'><TextBlock Text='$($statusLabel[$st])' FontSize='11' FontWeight='SemiBold' Foreground='$($look.Fg)'/></Border>" } else { '' }
    # A row: the clip's picture (wide, as it was recorded), its headline, then where it came from and what has been done with it.
    $x = "<StackPanel xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' Width='216' HorizontalAlignment='Center' Margin='0,4,0,2'>" +
         (Get-ClipThumbXaml $c 216 122 (Get-ThumbImageXaml 216 122)) +
         "<TextBlock FontSize='13' FontWeight='SemiBold' TextWrapping='Wrap' TextTrimming='CharacterEllipsis' LineHeight='18' LineStackingStrategy='BlockLineHeight' MaxHeight='36' Margin='2,8,2,0'>$(Get-EmojiXaml $title 13)</TextBlock>" +
         "<Grid Margin='2,2,2,0'><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
         "<TextBlock Text='$([Security.SecurityElement]::Escape($clip.Rec.Substring(5, 5) + ' stream, at ' + $clip.At))' FontSize='12' Foreground='$($c.Sub)' VerticalAlignment='Center' TextWrapping='Wrap'/>$badge</Grid></StackPanel>"
    $g = $global:ClipXaml.Parse($x)
    $pic = $null; try { $pic = Load-Image (Get-Thumb $clip) } catch { Add-SilentError $_ }
    $g.Children[0].Child.Children[1].Source = $pic      # no picture leaves the quiet tile showing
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
function Set-Status([string]$t, [string]$tip = '') { (N 'StatusText').Text = $t; (N 'StatusText').ToolTip = $(if ($tip) { $tip } else { $null }) }
function Show-Payoff {
    # the Hook cut is built backwards from the payoff: up to 14 s of bridge before it, about 6 s of resolution after
    $p = $script:payoff
    (N 'PayoffText').Text = if ($p -lt 8) { "Key moment at $(Fmt $p): too early, no room for a build-up" } else { "Key moment at $(Fmt $p). Hook cut: about $([int](2 + [Math]::Min(14, $p) + 6)) s" }
}
function Play-File([string]$file, [double]$at = 0) {
    $m = N 'Media'; $m.Stop(); $script:playing = $false; Set-PlayLook $false
    Set-Empty 'MediaEmpty'
    $script:startAt = $at
    $m.Source = [Uri]$file; $m.Play(); $m.Pause()   # Play then Pause shows the first frame
}
function Build-Versions {
    $panel = N 'Versions'; $panel.Children.Clear()
    $items = [ordered]@{ $RawName = $script:cur.Path }
    $made = Get-MadeFiles $script:cur
    foreach ($l in $made.Keys) { $items[[string]$MadeName[$l]] = $made[$l] }
    $first = $true
    foreach ($k in $items.Keys) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.FindResource('Seg'); $rb.Height = 44; $rb.Content = $k; $rb.Tag = $items[$k]; $rb.GroupName = 'ver'; $rb.IsChecked = $first; $first = $false
        $rb.Add_Click({ param($src, $e) $script:solo = $false; (N 'HearBoth').IsChecked = $true; Play-File ([string]$src.Tag) $(if ($src.Content -eq $RawName) { [Math]::Max(0, $script:payoff - 6) } else { 0 }); (N 'WatchHead').Text = "Watch: $($src.Content)" })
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
    (N 'RehookBox').Text = if ($meta -and $meta.rehook) { [string]$meta.rehook } elseif ([string]$s.rehookText) { [string]$s.rehookText } else { '' }
    $script:payoff = if ($meta -and $null -ne $meta.payoff) { [double]$meta.payoff } else { 30.0 }
    $chosen = if ($meta -and $meta.formats) { @($meta.formats) } else { @($Layouts.Keys | Where-Object { [bool]$s.($LayoutKey[$_]) }) }
    foreach ($l in $Layouts.Keys) { (N "Fmt_$l").IsChecked = ($chosen -contains $l) }
    (N 'InfoText').Text = "From the $($clip.Rec) stream, at $($clip.At).`nRanked $($clip.Rank) by the tool."; (N 'InfoText').ToolTip = $null
    if ($c.Room) { $recD = $null; try { $recD = [DateTime]::ParseExact(([string]$clip.Rec).Substring(0, 19), 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture) } catch { $recD = $null }
        $atT = [string]$clip.At; if ($atT -match '^0:(\d\d:\d\d)$') { $atT = $Matches[1].TrimStart('0'); if ($atT.StartsWith(':')) { $atT = '0' + $atT } }
        if ($recD) { (N 'InfoText').ToolTip = (N 'InfoText').Text; (N 'InfoText').Text = "$($recD.ToString('ddd d MMM', [Globalization.CultureInfo]::InvariantCulture)) stream, at $atT. Ranked $($clip.Rank)." } }
    (N 'WhyText').Text = if ($meta -and $meta.why) { [string]$meta.why } elseif ($meta -and $meta.reason) { [string]$meta.reason } else { 'No note was kept for this clip. It was found before the tool started recording its reasons.' }
    (N 'HookNote').Text = $(if ($meta -and $meta.needsHeadline -and -not ([string]$meta.title).Trim()) { 'NEEDS A HEADLINE: none was written for this clip, so none is put on it. Type one on the Edit tab. ' } else { '' }) + $(if ($meta -and $meta.hookNote) { [string]$meta.hookNote } else { 'No note on record.' })
    (N 'PayoffNote').Text = if ($meta -and $meta.payoffNote) { [string]$meta.payoffNote } else { "Assumed to be $(Fmt $script:payoff) into the clip. Mark it yourself with Key moment is here." }
    (N 'HookNote').ToolTip = $null; (N 'PayoffNote').ToolTip = $null
    if ($c.Room) {      # short lines, each whole sentence kept as the tooltip of the same line (W-0560; the AI-tells audit L4, L5, L6)
        $hk = @(); if ($meta -and $meta.needsHeadline -and -not ([string]$meta.title).Trim()) { $hk += 'Needs a headline. Type one on the Edit tab.' }
        if ($meta -and $meta.hookNote) { $s5 = Get-RoomShortLine ([string]$meta.hookNote); $hk += $(if ($s5) { $s5 } else { [string]$meta.hookNote }) } else { $hk += 'No note on record.' }
        $full = (N 'HookNote').Text.Trim(); $short = $hk -join ' '; if ($short -ne $full) { (N 'HookNote').ToolTip = $full; (N 'HookNote').Text = $short }
        if ($meta -and $meta.payoffNote) { $s6 = Get-RoomShortLine ([string]$meta.payoffNote); if ($s6) { (N 'PayoffNote').ToolTip = [string]$meta.payoffNote; (N 'PayoffNote').Text = $s6 } }
    }
    # The fold stays shut unless the clip still NEEDS A HEADLINE: that is something he has to see and do.
    (N 'FoldWhyMore').IsExpanded = [bool]($meta -and $meta.needsHeadline -and -not ([string]$meta.title).Trim())
    (N 'WatchHead').Text = "Watch: $RawName"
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
                $msg = "Made: $((($fresh | ForEach-Object { $MadeName[$_] }) -join ', ')). It is in the Library, under Finished."
                if ($job.Mixed -and $made.Contains('alt') -and (Get-Item $made['alt']).LastWriteTime -ge $job.Started.AddSeconds(-2)) { $msg = "Made one clip that uses your formats together, plus an Other version of the same clip. Both are in the Library, under Finished." }
                elseif ($job.Mixed) { $msg = "Made one clip that uses your formats together. It is in the Library, under Finished." }
                if ($Embedded) {
                    # take the user straight to the finished clip, in the Library under Finished
                    try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-select.txt'), [string]$made[$fresh[0]]); [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'library') } catch { Add-SilentError $_ }
                }
                if ($missing) { $msg += " Not made: $((($missing | ForEach-Object { $MadeName[$_] }) -join ', ')). The details are in the app's activity list on Home." }
                Set-Status $msg
            } else { Set-Status 'Nothing was made. The details are in the app''s activity list on Home.' }
        }
        Write-Log "$($clip.Base): made $($fresh -join ', ')$(if ($missing) { '; not made ' + ($missing -join ', ') })"
    } else {
        $kit = Join-Path (Join-Path $clip.Dir 'CapCut') $clip.Base
        if (Test-Path $kit) {
            Set-ClipMeta $clip @{ status = 'capcut' }
            $capMsg = Show-InCapCut
            if ($script:cur.Path -eq $clip.Path) { Set-Status "Sent to CapCut. $capMsg"; (N 'SaveButton').IsEnabled = ((Get-MadeFiles $clip).Count -gt 0) }
            Write-Log "$($clip.Base): sent to CapCut"
        } elseif ($script:cur.Path -eq $clip.Path) { Set-Status 'The CapCut kit was not made. The details are in the app''s activity list on Home.' }
    }
    Refresh-ListItem $clip
}

# ---------- behaviour ----------
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase] -and $e.OriginalSource -isnot [Windows.Shapes.Shape]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
$media = N 'Media'
$media.Add_MediaOpened({
    if ($media.NaturalDuration.HasTimeSpan) { $d = $media.NaturalDuration.TimeSpan.TotalSeconds; (N 'Seek').Maximum = $d; if ($media.Source.LocalPath -eq $script:cur.Path) { $script:dur = $d; if ($script:payoff -gt $d - 2) { $script:payoff = [Math]::Max(0, $d / 2); Show-Payoff } } }
    $media.Position = [TimeSpan]::FromSeconds([Math]::Max(0, $script:startAt)); Set-Empty 'MediaEmpty'
})
$media.Add_MediaFailed({ param($src, $e) Set-Empty 'MediaEmpty' 'E7BA' "This video can't be played here. Use the file in your Videos folder instead." ([string]$e.ErrorException.Message) })
$media.Add_MediaEnded({ $media.Pause(); $script:playing = $false; Set-PlayLook $false })
(N 'PlayButton').Add_Click({
    if ($script:playing) { $media.Pause(); $script:playing = $false; Set-PlayLook $false }
    else { if ($media.NaturalDuration.HasTimeSpan -and $media.Position -ge $media.NaturalDuration.TimeSpan - [TimeSpan]::FromMilliseconds(300)) { $media.Position = [TimeSpan]::Zero }; $media.Play(); $script:playing = $true; Set-PlayLook $true }
})
$seek = N 'Seek'
$seek.Add_PreviewMouseLeftButtonDown({ $script:drag = $true })
$seek.Add_PreviewMouseLeftButtonUp({ $media.Position = [TimeSpan]::FromSeconds($seek.Value); $script:drag = $false })
$seek.Add_ValueChanged({ if ($script:drag) { $media.Position = [TimeSpan]::FromSeconds($seek.Value) } })
(N 'PayoffButton').Add_Click({
    if (-not $script:cur -or ($media.Source.LocalPath -ne $script:cur.Path -and -not $script:solo)) { Set-Status "Switch back to $RawName to mark the key moment."; return }
    $script:payoff = [Math]::Round($media.Position.TotalSeconds, 1); Show-Payoff; Save-Fields; Start-FormatPreview
    Set-Status "Key moment set at $(Fmt $script:payoff). The cuts are built around this moment."
})
(N 'List').Add_SelectionChanged({ if ($script:quiet) { return }; $it = (N 'List').SelectedItem; if ($it) { if ($script:cur) { Save-Fields }; Select-Clip $it.Tag } })
# Makes the clip from what the form says now. Returns $true when it started; otherwise the status line says why not.
function Start-MakeFromForm {
    if (-not $script:cur) { return $false }
    if ($script:job) { Set-Status 'A clip is already being made. This one can be made when that is done.'; return $false }
    $formats = @($Layouts.Keys | Where-Object { (N "Fmt_$_").IsChecked })
    if (-not $formats) { Show-Tab 'ModeFormats'; Set-Status 'Tick at least one format first.'; return $false }
    if ($formats -contains 'hook' -and $script:payoff -lt 8) { Set-Status "The key moment is marked $(Fmt $script:payoff) into this clip. A Hook cut needs the viewer to be hooked first and then wait for the key moment, so it has to be at least 8 seconds in. Mark a later key moment, or untick Hook cut."; return $false }
    if ($formats -contains 'hook' -and -not ([string](N 'TitleBox').Text).Trim()) { Show-Tab 'ModeEdit'; Set-Status 'The Hook cut needs a hook. Say what this clip is in the first box, or untick Hook cut.'; (N 'TitleBox').Focus() | Out-Null; return $false }
    Set-Status 'Starting...'; (N 'MakeButton').IsEnabled = $false; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    Save-Fields; Start-Convert 'make'
    Set-Status $(if ($formats.Count -ge 2) { "Making ONE clip that uses $((($formats | ForEach-Object { $Layouts[$_] }) -join ', ')) together. Claude plans which is on screen when, then it is made: a few minutes. You can keep watching." } else { "Making the $($Layouts[$formats[0]])... about a minute. You can keep watching." })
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
    Set-Status 'The AI editor is building its own edit of this clip from scratch. This one takes around ten minutes. You can keep reviewing other clips meanwhile; it will show in the Library, under Finished, as AI free hand.'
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
    Set-Status 'The AI editor is making its own cut of this clip. It takes a few minutes. You can keep reviewing other clips meanwhile; it will show in the Library, under Finished, as AI''s cut.'
})
# What the chat does once the plan is agreed: put it in the form and make the clip, with no extra button to press.
function Invoke-ChatPlan([string]$json, $clip) {
    $did = Set-FormFromChat $json
    if (-not $did) { [void](Add-Bubble 'Nothing in that plan could be used, so nothing was made.' 'note'); return }
    if (Start-MakeFromForm) { Add-ChatNote $clip "[Clip Studio] The clip is being made with: $did."; [void](Add-Bubble "Making the clip now with: $did. It will be in the Library, under Finished, in a few minutes." 'note') }
    else { $why = [string](N 'StatusText').Text; Add-ChatNote $clip "[Clip Studio] The form was filled in ($did) but the clip was not made: $why"; [void](Add-Bubble "Filled in: $did. Not made yet: $why" 'note') }
}
(N 'CapCutButton').Add_Click({
    # Only a clip you have made and are looking at goes to CapCut, exactly as made.
    if (-not $script:cur) { return }
    $made = Get-MadeFiles $script:cur
    if ($made.Count -eq 0) { Set-Status "Make the clip first. Then pick the version you want next to $RawName and press Send to CapCut."; return }
    $pick = $null; foreach ($rb in @((N 'Versions').Children)) { if ($rb.IsChecked -and $rb.Content -ne $RawName) { $pick = [string]$rb.Tag } }
    if (-not $pick) { Set-Status "Pick which made version to send: press one of the made versions next to $RawName ($((($MadeName.Values | Sort-Object) -join ', '))), then press Send to CapCut."; return }
    Save-Fields; Set-Status 'Sending this version to CapCut...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    try {
        $layout = ([regex]::Match([IO.Path]::GetFileNameWithoutExtension($pick), ' (hook|gameplay|story|fill|fit|mix|alt) \d+x\d+$')).Groups[1].Value
        $title = ([string](N 'TitleBox').Text).Trim(); if (-not $title) { $title = "Clip $($script:cur.Rank)" }
        $msg = Send-ClipToCapCut $pick "$title ($($MadeName[$layout]))"
        Set-ClipMeta $script:cur @{ status = 'capcut' }; Refresh-ListItem $script:cur; Write-Log "$($script:cur.Base): $layout version sent to CapCut as made"
        Set-Status $msg
    } catch { Write-Log "send to CapCut failed: $($_.Exception.Message)"; Set-Status "It could not be sent to CapCut: $($_.Exception.Message)" }
})
(N 'SaveButton').Add_Click({
    if (-not $script:cur) { return }
    $made = Get-MadeFiles $script:cur
    if ($made.Count -eq 0) { Set-Status 'Make the clip first, then press Ready to post.'; return }
    Set-Status 'Sending to the Post tab...'; (N 'SaveButton').IsEnabled = $false; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    $posted = Join-Path $hlRoot 'Posted'; New-Item -ItemType Directory -Force $posted | Out-Null
    $title = ([string](N 'TitleBox').Text).Trim() -replace '[\\/:*?"<>|]', ''
    # Post takes only checked clips (Save-ClipToPost in Stages.ps1): a version whose check failed or was never run is not
    # saved from here, and the reason is said. Overruling that is done in the Library, under Finished ("Ready to post anyway"), where it is recorded as yours.
    $okN = 0; $refused = @()
    foreach ($l in $made.Keys) {
        $name = if ($title) { "$title ($($MadeName[$l])).mp4" } else { Split-Path $made[$l] -Leaf }
        $res = $null; try { $res = Save-ClipToPost $made[$l] $posted $name (Join-Path $script:cur.Dir 'clips.json') $script:cur.Base $l } catch { Add-SilentError $_ }
        if ($res -and $res.Ok) { $okN++ } else { $refused += "$($MadeName[$l]): $(if ($res) { $res.Gate.Why } else { 'it could not be saved.' })" }
    }
    if ($okN) { Save-Fields @{ status = 'saved' }; Refresh-ListItem $script:cur }
    Write-Log "$($script:cur.Base): saved $okN file(s) to Posted$(if ($refused) { "; not saved: $($refused -join ' | ')" })"
    (N 'SaveButton').IsEnabled = $true
    Set-Status ($(if ($okN) { "Sent $okN version$(if ($okN -ne 1) { 's' }) to the Post tab." } else { 'Nothing was sent to the Post tab.' }) + $(if ($refused) { "`nNot sent. " + ($refused -join "`n") + "`nTo overrule that, use Ready to post anyway in the Library, under Finished: it is written in the clip's history as your call." } else { '' }))
})
(N 'SkipButton').Add_Click({ if (-not $script:cur) { return }; Save-Fields @{ status = 'skipped' }; Refresh-ListItem $script:cur; Set-Status 'Marked as not a clip. Nothing was deleted.' })
(N 'DeleteButton').Add_Click({
    $clip = $script:cur; if (-not $clip) { return }
    if ($script:job -and $script:job.Clip.Path -eq $clip.Path) { Set-Status 'This clip is being worked on right now. Wait until it is done, then delete it.'; return }
    if ((N 'DeleteButton').Content -ne 'Press again to delete') { (N 'DeleteButton').Content = 'Press again to delete'; Set-Status 'This sends the found clip to the Recycle Bin. Versions already made from it stay in the Library, under Finished.'; return }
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
    else { Show-NoClips 'No found clips left.'; foreach ($b in 'MakeButton', 'CapCutButton', 'SaveButton', 'SkipButton', 'DeleteButton', 'EarlierButton', 'LaterButton', 'PayoffButton', 'PlayButton') { (N $b).IsEnabled = $false } }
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
    if (& $has 'payoff') { try { $p = [double]$f.payoff; if ($p -ge 0 -and $p -lt $script:dur) { $script:payoff = [Math]::Round($p, 1); Show-Payoff; Start-FormatPreview; $did += "key moment at $(Fmt $script:payoff)" } } catch { Add-SilentError $_ } }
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
    $b = New-Object Windows.Controls.Border; $b.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 11); $b.Padding = New-Object Windows.Thickness 10, 7, 10, 8; $b.MaxWidth = 240
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $text; $t.TextWrapping = 'Wrap'; $t.FontSize = 12.5; $t.LineHeight = 17
    if ($who -eq 'user') { $b.Background = $brushes.ConvertFromString($c.On); $t.Foreground = $brushes.ConvertFromString($c.OnText); $b.HorizontalAlignment = 'Right'; $b.Margin = New-Object Windows.Thickness 24, 0, 0, 8 }
    else { $b.Background = $brushes.ConvertFromString($c.Track); $b.HorizontalAlignment = 'Left'; $b.Margin = New-Object Windows.Thickness 0, 0, 24, 8; if ($who -eq 'note') { $t.Opacity = 0.7 } }
    if ($fill) {
        $sp = New-Object Windows.Controls.StackPanel; [void]$sp.Children.Add($t)
        $btn = New-Object Windows.Controls.Button; $btn.Style = $win.FindResource('Pill'); $btn.Height = 44; $btn.FontSize = 12; $btn.Margin = New-Object Windows.Thickness 0, 8, 0, 0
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
    if (-not $hist) { [void](Add-Bubble 'Talk this clip through before you make it. When you are happy, say "make it".' 'note') }
    $last = $hist.Count - 1; $k = 0
    foreach ($h in $hist) {
        $txt = [string]$h.text
        $who = if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' }
        [void](Add-Bubble ($txt -replace '^\[Clip Studio\]\s*', '') $who $(if ($k -eq $last) { [string]$h.fill } else { '' })); $k++
    }
    if ($script:chat -and $script:chat.ClipPath -eq $clip.Path) { [void](Add-Bubble $script:chat.Text 'user'); $script:chatWait = Add-Bubble 'Claude is thinking...' 'note' }
}
# Four tabs, one open at a time: Info (the radio button called ModeWhy), Edit, Formats and Chat.
function Get-ModeTab { foreach ($p in @(@('ModeChat', 'chat'), @('ModeEdit', 'edit'), @('ModeFormats', 'formats'))) { if ((N $p[0]).IsChecked) { return $p[1] } }; return 'why' }
function Set-Mode {
    $tab = Get-ModeTab
    foreach ($p in @(@('WhyCard', 'why'), @('EditCard', 'edit'), @('FormatsCard', 'formats'), @('ChatCard', 'chat'))) { (N $p[0]).Visibility = if ($tab -eq $p[1]) { 'Visible' } else { 'Collapsed' } }
    if ($tab -eq 'chat') { Load-Chat }
}
# Opens a tab when a message sends him to it.
function Show-Tab([string]$name) { (N $name).IsChecked = $true; Set-Mode }
function Start-Chat {
    $clip = $script:cur; if (-not $clip -or $script:chat) { return }
    $text = ([string](N 'ChatBox').Text).Trim(); if (-not $text) { return }
    Save-Fields      # so the bot sees the form as it stands
    $res = Join-Path $tmp ("chat-" + [Guid]::NewGuid().ToString('N') + '.json'); $msgFile = "$res.msg.txt"
    [IO.File]::WriteAllText($msgFile, $text, (New-Object Text.UTF8Encoding($false)))
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Chat-Clip.ps1')`" -File `"$($clip.Path)`" -MessageFile `"$msgFile`" -ResultFile `"$res`""
    $script:chat = @{ Proc = $proc; Result = $res; MsgFile = $msgFile; ClipPath = $clip.Path; Clip = $clip; Text = $text }
    (N 'ChatBox').Text = ''; foreach ($b in 'ChatSend', 'ChatClear') { (N $b).IsEnabled = $false }
    [void](Add-Bubble $text 'user'); $script:chatWait = Add-Bubble 'Claude is thinking...' 'note'
}
foreach ($n in 'ModeWhy', 'ModeEdit', 'ModeFormats', 'ModeChat') { (N $n).Add_Click({ Set-Mode }) }
(N 'ChatSend').Add_Click({ Start-Chat })
(N 'ChatBox').Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Return') { $e.Handled = $true; Start-Chat } })
(N 'ChatClear').Add_Click({ $clip = $script:cur; if (-not $clip -or $script:chat) { return }; Remove-Item (Get-ChatFile $clip) -Force -ErrorAction SilentlyContinue; Load-Chat })
# ---------- separate audio tracks: hear one side, and pick whose words are captioned ----------
foreach ($n in 'HearBoth', 'HearMe', 'HearGame') {
    (N $n).Add_Click({ param($src, $e)
        if ($script:quietSeg -or -not $script:cur) { return }
        $who = [string]$src.Tag; $pos = 0.0; try { $pos = $media.Position.TotalSeconds } catch { Add-SilentError $_ }
        foreach ($rb in @((N 'Versions').Children)) { if ($rb.Content -eq $RawName) { $rb.IsChecked = $true } }; (N 'WatchHead').Text = "Watch: $RawName"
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
    if (-not $rec) { Set-Status "The full recording ($($clip.Rec)) is no longer in your recordings folder, so there is no earlier footage to add."; return }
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
    if ($newDur -le $oldDur) { Write-Log "$($clip.Base): start earlier failed: $($r.Error)"; Select-Clip $clip; Set-Status 'Could not add earlier footage. The clip is unchanged. The details are in the app''s activity list on Home.'; return }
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
    if (-not $rec) { Set-Status "The full recording ($($clip.Rec)) is no longer in your recordings folder, so there is no later footage to add."; return }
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
    if ($newDur -le $oldDur + 0.5) { Remove-Item $out -Force -ErrorAction SilentlyContinue; Select-Clip $clip; Set-Status $(if ($r.ExitCode -eq 0) { 'The recording ends here, so there is no later footage to add.' } else { 'Could not add later footage. The clip is unchanged. The details are in the app''s activity list on Home.' }); if ($r.ExitCode -ne 0) { Write-Log "$($clip.Base): end later failed: $($r.Error)" }; return }
    try { Move-Item -LiteralPath $out -Destination $clip.Path -Force -ErrorAction Stop } catch { Select-Clip $clip; Set-Status "Could not replace the clip: $($_.Exception.Message)"; return }
    $gained = $newDur - $oldDur
    Set-ClipMeta $clip @{ tailAdded = [Math]::Round($tail + $gained, 1) }
    Write-Log "$($clip.Base): end moved $([Math]::Round($gained, 1)) s later"
    Select-Clip $clip; Play-File $clip.Path ([Math]::Max(0.0, $oldDur - 3))
    Set-Status "Added $([int][Math]::Round($gained)) seconds to the end. Press again for more. If the big moment is now later, mark it with Key moment is here. Versions made before still have the old ending: press Make clip to get one with the new one."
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
        Set-Status $(if ($ar) { "$([string]$ar.summary)$(if ($ar.ok) { ' It is in the Library, under Finished.' })" } else { 'The AI''s cut did not finish. The reason is in the activity log on the Home tab.' })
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
        (N 'ListHead').Text = $(if ($c.Room) { "Found clips [$n], stream $($i + 1) of $($recs.Count)" } else { "Found clips: $n in this stream (stream $($i + 1) of $($recs.Count))" })
        (N 'RecLabel').Text = (Get-RecLabel $script:recFilter)
        (N 'RecPrev').IsEnabled = ($i -gt 0); (N 'RecNext').IsEnabled = ($i -ge 0 -and $i -lt $recs.Count - 1)
    } else {
        (N 'ListHead').Text = $(if ($c.Room) { "Found clips [$n], $($recs.Count) stream$(if ($recs.Count -ne 1) { 's' })" } else { "Found clips: $n from $($recs.Count) stream$(if ($recs.Count -ne 1) { 's' })" })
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
    if ($has) { Set-Empty 'EmptyBox'; Set-Empty 'MediaEmpty'; $l.SelectedIndex = 0 }
    else { try { $media.Stop(); $media.Source = $null } catch { Add-SilentError $_ }; (N 'SaveButton').IsEnabled = $false; if ($clips.Count) { Show-NoClips 'No found clips for this stream.' } else { Show-NoClips 'No found clips yet.' 'On Home, pick a recording and press Find clips. The clips appear here when it is done.' } }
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
        $now = @(Get-FoundClipFiles)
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
            Show-Stream (Get-StartStream ''); if ($c.Room) { Set-Status "No clips yet for the $(Get-RecLabel $want) recording: this is the newest stream that has some." "No clips have been found yet for the $(Get-RecLabel $want) recording, so this is the newest stream that has some. To search that recording, select it on Home and press Find clips." } else { Set-Status "No clips have been found yet for the $(Get-RecLabel $want) recording, so this is the newest stream that has some. To search that recording, select it on Home and press Find clips." }
        } elseif ($want -and $want -ne $script:recFilter) { Show-Stream $want }
        elseif ($changed -or $null -eq $script:recFilter) { Show-Stream $(if ($script:recFilter -and @(Get-Recs) -contains $script:recFilter) { $script:recFilter } else { Get-StartStream '' }) }
        elseif ((N 'List').Items.Count -and (N 'List').SelectedIndex -lt 0) { (N 'List').SelectedIndex = 0 }
        # coming back to the tab: load the raw clip again (the list of made versions may have changed too)
        if ($script:cur -and -not $media.Source -and (Test-Path -LiteralPath $script:cur.Path)) { try { Build-Versions; (N 'HearBoth').IsChecked = $true; (N 'WatchHead').Text = "Watch: $RawName"; Play-File $script:cur.Path ([Math]::Max(0, $script:payoff - 6)) } catch { Add-SilentError $_ } }
    }    function Leave-Page {
        if ($script:cur) { try { Save-Fields } catch { Add-SilentError $_ } }
        # let go of the video file, so another tab can remake or replace it
        try { $media.Stop(); $media.Close(); $media.Source = $null; $script:playing = $false; $script:solo = $false; Set-PlayLook $false } catch { Add-SilentError $_ }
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
