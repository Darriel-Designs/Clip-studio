# Finished (in the Library): every finished (formatted) clip in one place, inside Clip Studio.
# Watch it, see its headline and structure, then press Ready to post, send it to CapCut, or delete it.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
. (Join-Path $PSScriptRoot 'Resolve-Timeline.ps1')
. (Join-Path $PSScriptRoot 'Stages.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, Microsoft.VisualBasic
$inv = [Globalization.CultureInfo]::InvariantCulture
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [made] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$videos = Get-RecordingFolder; $hlRoot = Get-HighlightsRoot; $posted = Get-PostedFolder
$tmp = Join-Path $env:TEMP 'clip-review'; New-Item -ItemType Directory -Force (Join-Path $tmp 'made-thumbs') | Out-Null
$ffmpeg = Get-ClipFfmpeg
$LayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }

function Read-Meta([string]$dir) {
    $f = Join-Path $dir 'clips.json'
    if (Test-Path $f) { try { return @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @()
}
function Set-Meta([string]$dir, [string]$base, [hashtable]$values) {
    Update-ClipMeta (Join-Path $dir 'clips.json') $base $values
}
function Get-SavedName($m) {
    $t = ([string]$m.Title) -replace '[\\/:*?"<>|]', ''
    if ($t) { return "$t ($($m.Kind)).mp4" } else { return $m.File.Name }
}
function Get-Made {
    $list = @(); $seenMap = Get-SeenMap
    foreach ($f in @(Get-ChildItem $hlRoot -Recurse -File -Filter '*.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.DirectoryName -match '\\Formatted$' })) {
        $m = [regex]::Match($f.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$')
        if (-not $m.Success) { continue }
        $dir = Split-Path $f.DirectoryName; $base = $m.Groups['base'].Value
        $meta = Read-Meta $dir | Where-Object { $_.clip -eq $base } | Select-Object -First 1
        $hm = [regex]::Match($base, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
        $isAi = ($dir -match '\\AI cuts$')      # the AI's own cut lives in its own folder with its own settings
        $o = [pscustomobject]@{ Ai = $isAi; Kind = $(if ($isAi -and $m.Groups['layout'].Value -eq 'alt') { 'AI free hand' } elseif ($isAi) { "AI's cut" } else { [string]$LayoutName[$m.Groups['layout'].Value] }); File = $f; Base = $base; Dir = $dir; Layout = $m.Groups['layout'].Value; Tag = $m.Groups['tag'].Value; Meta = $meta
                                Title = $(if ($meta -and $meta.title) { [string]$meta.title } else { '' }); Rec = $hm.Groups['rec'].Value; Rank = $hm.Groups['rank'].Value; At = ($hm.Groups['at'].Value -replace '-', ':'); Saved = $false; Seen = (Test-ClipSeen $f $seenMap) }
        $o.Saved = Test-Path (Join-Path $posted (Get-SavedName $o))
        $o | Add-Member -NotePropertyName Check -NotePropertyValue (Get-ClipCheckMark $meta $m.Groups['layout'].Value)      # what the check on the finished file said
        $list += $o
    }
    return @($list | Sort-Object { $_.File.LastWriteTime } -Descending)
}

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Finished clips" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>

  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background>
    </Border>
    <StackPanel Margin="26,20,26,22" Width="1150">
      <Grid Margin="0,0,0,16"><TextBlock Text="Finished clips" FontSize="20" FontWeight="SemiBold"/></Grid>
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="372"/><ColumnDefinition Width="16"/><ColumnDefinition Width="386"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

        <StackPanel Grid.Column="0">
          <Grid Margin="0,0,0,7">
            <TextBlock x:Name="ListHead" Text="Finished clips" Style="{StaticResource Head}" Margin="4,6,0,0"/>
            <Border HorizontalAlignment="Right" CornerRadius="11" Background="$($c.Track)" Padding="3">
              <StackPanel Orientation="Horizontal">
                <RadioButton Height="44" x:Name="FAll" GroupName="flt" Tag="all" Content="All" Style="{StaticResource Seg}" IsChecked="True"/>
                <RadioButton Height="44" x:Name="FNew" GroupName="flt" Tag="new" Content="To review" Style="{StaticResource Seg}"/>
                <RadioButton Height="44" x:Name="FSaved" GroupName="flt" Tag="saved" Content="In Post" Style="{StaticResource Seg}"/>
              </StackPanel>
            </Border>
          </Grid>
          <Border CornerRadius="16" Background="$($c.Group)" Padding="8,8,2,8" Height="676">
            <Grid>
              <ListBox x:Name="List" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.VerticalScrollBarVisibility="Auto" ScrollViewer.CanContentScroll="False" ItemContainerStyle="{StaticResource CardItem}">
                <ListBox.ItemsPanel><ItemsPanelTemplate><WrapPanel Orientation="Horizontal"/></ItemsPanelTemplate></ListBox.ItemsPanel>
              </ListBox>
              <Border x:Name="EmptyBox" Margin="0,0,6,0" Visibility="Collapsed"/>
            </Grid>
          </Border>
        </StackPanel>

        <StackPanel Grid.Column="2">
          <TextBlock x:Name="WatchHead" Text="Watch" Style="{StaticResource Head}" Margin="4,6,0,7"/>
          <Border CornerRadius="16" Background="$($c.Stage)" Height="632">
            <Grid>
              <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" ScrubbingEnabled="True" Stretch="Uniform" Margin="6" Volume="0.6"/>
              <Border x:Name="MediaEmpty" CornerRadius="17" Margin="-1" Background="$($c.Group)" BorderBrush="$($c.Hair)" BorderThickness="1" Visibility="Collapsed"/>
            </Grid>
          </Border>
          <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <Button x:Name="PlayButton" Tag="&#xE768;" Style="{StaticResource Pill}" Width="96" Height="44" Content="Play"/>
            <Slider Height="44" x:Name="Seek" Grid.Column="1" Margin="12,0" VerticalAlignment="Center" Minimum="0" Maximum="30" IsMoveToPointEnabled="True" Focusable="False"/>
            <TextBlock x:Name="TimeText" Grid.Column="2" Text="0:00 / 0:00" Style="{StaticResource Sub}" VerticalAlignment="Center" MinWidth="76" TextAlignment="Right"/>
          </Grid>
        </StackPanel>

        <StackPanel Grid.Column="4">
          <Grid Margin="0,0,0,7">
            <TextBlock Text="This clip" Style="{StaticResource Head}" Margin="4,6,0,0"/>
            <Border HorizontalAlignment="Right" CornerRadius="11" Background="$($c.Track)" Padding="3">
              <StackPanel Orientation="Horizontal">
                <RadioButton Height="44" MinWidth="44" x:Name="ModeInfo" GroupName="mode" Content="Info" Style="{StaticResource Seg}" IsChecked="True"/>
                <RadioButton Height="44" MinWidth="44" x:Name="ModeChecks" GroupName="mode" Content="Checks" Style="{StaticResource Seg}" ToolTip="What the check said about this finished clip."/>
                <RadioButton Height="44" MinWidth="44" x:Name="ModeChat" GroupName="mode" Content="Changes" Style="{StaticResource Seg}" ToolTip="Ask for a change to this clip, or talk it through with Claude."/>
              </StackPanel>
            </Border>
          </Grid>
          <Border x:Name="InfoCard" CornerRadius="14" Background="$($c.Group)" Padding="14,12">
            <StackPanel>
              <TextBlock x:Name="TitleText" Text="" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
              <TextBlock x:Name="KindText" Text="" Style="{StaticResource Sub}" Margin="0,4,0,0" LineHeight="18"/>
              <TextBlock x:Name="CheckLine" Text="" Foreground="$($c.Bad)" FontWeight="SemiBold" FontSize="12.5" TextWrapping="Wrap" Margin="0,8,0,0" Visibility="Collapsed"/>
              <Expander x:Name="FoldInfo" Style="{StaticResource Fold}" Header="Why?" Margin="0,4,0,0" IsExpanded="False" ToolTip="Why this clip was picked, its structure and its story.">
                <StackPanel>
                  <TextBlock Text="Structure" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,2,0,1"/>
                  <TextBlock x:Name="StructText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
                  <TextBlock Text="Why it was picked" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,10,0,1"/>
                  <TextBlock x:Name="WhyText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
                  <TextBlock Text="Story" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,10,0,1"/>
                  <TextBlock x:Name="StoryText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
                </StackPanel>
              </Expander>
              <Button Height="44" x:Name="HowButton" Style="{StaticResource Link}" Content="How it was made" Margin="0,10,0,0" ToolTip="Opens this clip's history on the Stages page: every stage, and who decided what."/>
            </StackPanel>
          </Border>
          <Border x:Name="ChecksCard" CornerRadius="14" Background="$($c.Group)" Padding="14,12" Visibility="Collapsed">
            <StackPanel>
              <TextBlock x:Name="CheckHead" Text="" FontSize="14" FontWeight="SemiBold" TextWrapping="Wrap"/>
              <TextBlock x:Name="CheckText" Text="" Style="{StaticResource Sub}" Margin="0,6,0,0" LineHeight="17"/>
            </StackPanel>
          </Border>
          <StackPanel x:Name="ChangesPanel" Visibility="Collapsed">
            <TextBlock Text="Ask for changes" Style="{StaticResource Head}" Margin="4,0,0,7"/>
            <Border CornerRadius="14" Background="$($c.Group)" Padding="12,10">
              <StackPanel>
                <Border CornerRadius="10" Background="$($c.Track)" Padding="8,6">
                  <TextBox x:Name="AskBox" Height="54" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" FontSize="13" ToolTip="Say what you want changed, then press Make the change."/>
                </Border>
                <Expander x:Name="FoldAsk" Style="{StaticResource Fold}" Header="What can I say?" Margin="0,2,0,0" IsExpanded="False">
                  <TextBlock x:Name="AskHint" Style="{StaticResource Sub}" FontSize="11.5" Margin="2,0,2,0" LineHeight="16" Text=""/>
                </Expander>
                <Grid Margin="0,4,0,0">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="10"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Button x:Name="AskButton" Tag="&#xE945;" Style="{StaticResource Pill}" Height="44" Content="Make the change" ToolTip="Makes this clip again with your change. The version it replaces is kept so you can undo."/>
                  <Button x:Name="UndoButton" Tag="&#xE7A7;" Grid.Column="2" Style="{StaticResource Pill}" Height="44" Width="84" Content="Undo" ToolTip="Go back to the version from before the last change."/>
                </Grid>
              </StackPanel>
            </Border>
            <TextBlock Text="Or talk it through" Style="{StaticResource Head}" Margin="4,14,0,7"/>
            <Border x:Name="ChatCard" CornerRadius="14" Background="$($c.Group)" Padding="10,10">
              <StackPanel>
                <ScrollViewer x:Name="ChatScroll" Height="150" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
                  <StackPanel x:Name="ChatLog" Margin="2,0,6,0"/>
                </ScrollViewer>
                <Grid Margin="0,8,0,0">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="8"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="6"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Border CornerRadius="10" Background="$($c.Track)" Padding="8,0" Height="44">
                    <TextBox x:Name="ChatBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" FontSize="13" VerticalContentAlignment="Center" MaxLength="600" ToolTip="Ask about this clip, then press Enter. Claude can make edits itself, and you can undo them. It explains zooms, sounds and music for CapCut. It sees the settings, what is said and six frames, not the video. Answers take up to a minute."/>
                  </Border>
                  <Button x:Name="ChatSend" Tag="&#xE724;" Grid.Column="2" Style="{StaticResource Blue}" Height="44" Width="86" Content="Send"/>
                  <Button x:Name="ChatClear" Grid.Column="4" Style="{StaticResource Pill}" Height="44" Width="72" FontSize="12.5" Content="Clear" ToolTip="Forget this chat and start over for this clip."/>
                </Grid>
              </StackPanel>
            </Border>
          </StackPanel>
          <Button Height="48" x:Name="SaveButton" Tag="&#xE73E;" Style="{StaticResource Blue}" Content="Ready to post" Margin="0,16,0,0" ToolTip="Sends this clip to the Post tab, named after its headline."/>
          <Expander x:Name="FoldMore" Style="{StaticResource Fold}" Header="More" Margin="0,6,0,0" IsExpanded="False" ToolTip="Send to CapCut, show the file, edit, delete, open in Resolve, bring notes in.">
            <StackPanel>
              <UniformGrid Rows="1" Margin="0,2,0,0">
                <Button Height="44" x:Name="CapCutButton" Tag="&#xE72D;" Style="{StaticResource Pill}" Content="Send to CapCut" Margin="0,0,5,0" ToolTip="Open this exact clip in CapCut, with its captions, socials, zooms and ending already on it."/>
                <Button Height="44" x:Name="FolderButton" Tag="&#xE838;" Style="{StaticResource Pill}" Content="Show file" Margin="5,0,0,0"/>
              </UniformGrid>
              <UniformGrid Rows="1" Margin="0,10,0,0">
                <Button x:Name="EditButton" Tag="&#xE70F;" Style="{StaticResource Pill}" Content="Edit clip" Margin="0,0,5,0" Height="44" ToolTip="Open this clip in the editor: fix caption lines, add sounds, make it start earlier or end later."/>
                <Button x:Name="DeleteButton" Tag="&#xE74D;" Style="{StaticResource Pill}" Content="Delete clip" Foreground="$($c.Bad)" Margin="5,0,0,0" Height="44" ToolTip="Sends this file to the Recycle Bin. The found clip it was made from is kept."/>
              </UniformGrid>
              <Button x:Name="ResolveButton" Tag="&#xE714;" Style="{StaticResource Pill}" Content="Open in Resolve" Margin="0,10,0,0" Height="44" ToolTip="Builds this clip as a new timeline in DaVinci Resolve from its record: each piece on the recording, the captions as subtitles, the headline and song card on their own tracks. The slow push-in, the soft seam between two faces and a moving pan are not carried over. If Resolve is not open, it is not started: a timeline file is written to import."/>
$(if ($c.Room) { '              <StackPanel x:Name="ResolveRows" Margin="2,6,0,0"/>' })
              <Button x:Name="NotesButton" Tag="&#xE90A;" Style="{StaticResource Pill}" Content="Bring my notes in" Margin="0,10,0,0" Height="44" ToolTip="Reads the markers you put on this clip's newest timeline in DaVinci Resolve and keeps them as notes on the clip. Resolve must already be open."/>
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
# R4: one line per Resolve timeline on the clip's record, with what the house finish did there (record.timelines[i].finish.state); its whole sentence is the tooltip
function Show-ResolveRows($meta) {
    $p = $win.FindName('ResolveRows'); if (-not $p) { return }
    $p.Children.Clear()
    $tls = @(); if ($meta -and $meta.PSObject.Properties['record'] -and $meta.record -and $meta.record.PSObject.Properties['timelines']) { $tls = @($meta.record.timelines | ForEach-Object { $_ } | Where-Object { $_ }) }
    foreach ($t in $tls) {
        $f = $null; if ($t.PSObject.Properties['finish']) { $f = $t.finish }
        $st = $(if ($f -and [string]$f.state) { [string]$f.state } else { '' })
        $word = switch ($st) { 'applied' { 'applied' } 'partly' { 'partly applied' } 'failed' { 'failed' } default { 'not recorded' } }
        $tb = New-Object Windows.Controls.TextBlock; $tb.Text = "$([string]$t.name): house finish $word"; $tb.FontSize = 12; $tb.TextTrimming = 'CharacterEllipsis'; $tb.MinHeight = 22
        $tb.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString($(if ($st -eq 'failed') { [string]$c.Bad } else { [string]$c.Sub }))
        $said = $(if ($f) { @([string]$f.said) + @($f.problems | ForEach-Object { [string]$_ }) | Where-Object { $_ } } else { @() })
        $tb.ToolTip = $(if (@($said).Count) { (@($said) -join ' ') } elseif ($f) { "House finish $word." } else { 'This timeline was built before the house finish was recorded.' })
        [void]$p.Children.Add($tb)
    }
}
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
function Fmt([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Load-Image([string]$file) {
    if (-not $file -or -not (Test-Path $file)) { return $null }
    $bmp = New-Object Windows.Media.Imaging.BitmapImage
    $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.CreateOptions = 'IgnoreImageCache'; $bmp.UriSource = [Uri]$file; $bmp.EndInit(); return $bmp
}
function Get-Thumb($m) {
    $t = Join-Path (Join-Path $tmp 'made-thumbs') ("{0}-{1}-540.jpg" -f $m.File.BaseName, $m.File.LastWriteTime.Ticks)
    if (-not (Test-Path $t) -and $ffmpeg) { [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '1', '-i', $m.File.FullName, '-frames:v', '1', '-update', '1', '-vf', 'scale=-2:540', '-q:v', '4', $t) 'Normal') }
    return $t
}
function Esc([string]$s) { return [Security.SecurityElement]::Escape($s) }
function New-Item2($m) {
    $title = if ($m.Title) { $m.Title } else { "Clip $([int]$m.Rank)" }
    # A card: the clip's picture (phone-shaped), its headline on two lines at most, then small chips.
    # The chips: what kind of clip, Saved once it is ready to post, and a green New until it has been watched.
    $chip = "<Border CornerRadius='8' Padding='6,1' Margin='0,0,4,4' VerticalAlignment='Center'"
    $kind = "$chip Background='$($c.Track)' BorderBrush='$($c.SecBorder)' BorderThickness='1'><TextBlock Text='$(Esc $m.Kind)' FontSize='11' FontWeight='SemiBold' Foreground='$($c.Text)'/></Border>"
    $badge = if ($m.Saved) { "$chip Background='$($c.Track)' BorderBrush='$($c.SecBorder)' BorderThickness='1'><TextBlock Text='In Post' FontSize='11' FontWeight='SemiBold' Foreground='$($c.Sub)'/></Border>" } else { '' }
    # a clip that failed its check (or could not be checked) is not shown as ready: it says so, and the tooltip says why
    $look = if ($m.Check -and $m.Check.Mark) { "$chip Background='Transparent' BorderBrush='$($c.Bad)' BorderThickness='1'><TextBlock Text='$(Esc $m.Check.Mark)' FontSize='11' FontWeight='SemiBold' Foreground='$($c.Bad)'/></Border>" } else { '' }
    $seenMark = if ($m.Seen) { "<TextBlock Text='Watched' FontSize='11' Foreground='$($c.Faint)' VerticalAlignment='Center' Margin='2,0,4,4'/>" }
                else { "<StackPanel Orientation='Horizontal' VerticalAlignment='Center' Margin='2,0,4,4'><Ellipse Width='8' Height='8' Fill='$($c.Sub)' VerticalAlignment='Center'/><TextBlock Text='New' FontSize='11' FontWeight='SemiBold' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='4,0,0,0'/></StackPanel>" }
    $x = "<StackPanel xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' Width='150'>" +
         (Get-ClipThumbXaml $c 150 267 (Get-ThumbImageXaml 150 267)) +
         "<TextBlock FontSize='13' FontWeight='SemiBold' TextWrapping='Wrap' TextTrimming='CharacterEllipsis' LineHeight='18' LineStackingStrategy='BlockLineHeight' Height='36' Margin='2,8,2,0'>$(Get-EmojiXaml $title 13)</TextBlock>" +
         "<WrapPanel Margin='2,6,0,0'>$kind$look$badge$seenMark</WrapPanel></StackPanel>"
    $g = $global:ClipXaml.Parse($x)
    $pic = $null; try { $pic = Load-Image (Get-Thumb $m) } catch { Add-SilentError $_ }
    $g.Children[0].Child.Children[1].Source = $pic      # no picture leaves the quiet tile showing
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $g; $li.Tag = $m
    $li.ToolTip = "$($m.Kind). $($m.Rec.Substring([Math]::Min(5, $m.Rec.Length)).Split(' ')[0]) stream, made $($m.File.LastWriteTime.ToString('h:mm tt')).$(if ($m.Check -and $m.Check.Tip) { ' ' + $m.Check.Tip })"
    return $li
}

$script:all = @(); $script:cur = $null; $script:playing = $false; $script:drag = $false; $script:quiet = $false; $script:sig = ''; $script:job = $null
function Set-Status([string]$t) { (N 'StatusText').Text = $t }
function Get-Filter { foreach ($n in 'FAll', 'FNew', 'FSaved') { if ((N $n).IsChecked) { return [string](N $n).Tag } }; return 'all' }
function Refresh-List([switch]$Force) {
    $made = Get-Made
    $sig = (($made | ForEach-Object { "$($_.File.FullName)|$($_.File.LastWriteTime.Ticks)|$($_.Saved)|$($_.Seen)|$($_.Title)" }) -join ';') + '#' + (Get-Filter)
    if (-not $Force -and $sig -eq $script:sig) { return }
    $script:sig = $sig; $script:all = $made
    $flt = Get-Filter
    $show = @($made | Where-Object { $flt -eq 'all' -or ($flt -eq 'saved' -and $_.Saved) -or ($flt -eq 'new' -and -not $_.Saved) })
    $list = N 'List'; $keep = if ($script:cur) { $script:cur.File.FullName } else { $null }
    $script:quiet = $true; $list.Items.Clear(); foreach ($m in $show) { [void]$list.Items.Add((New-Item2 $m)) }
    $sel = -1; for ($k = 0; $k -lt $list.Items.Count; $k++) { if ($list.Items[$k].Tag.File.FullName -eq $keep) { $sel = $k } }
    if ($sel -ge 0) { $list.SelectedIndex = $sel }
    $script:quiet = $false
    $fresh = @($show | Where-Object { -not $_.Seen }).Count
    (N 'ListHead').Text = "$($show.Count) clip$(if ($show.Count -ne 1) { 's' })$(if ($fresh) { ", $fresh not watched" })"
    if ($c.Room) { Set-RoomFigure (N 'ListHead') $c }      # Control room: the count is a big figure
    if ($show.Count) { Set-Empty 'EmptyBox' } elseif ($made.Count) { Set-Empty 'EmptyBox' 'E71C' 'Nothing in this view.' } else { Set-Empty 'EmptyBox' 'E8C6' 'No clips made yet.' 'On Found clips, pick a clip and press Make clip. It will appear here.' }
    if ($sel -lt 0) { if ($list.Items.Count) { $list.SelectedIndex = 0 } else { Show-Clip $null } }
    if ($list.SelectedItem) { $list.ScrollIntoView($list.SelectedItem) }
}
function Show-Clip($m) {
    $script:cur = $m; $media = N 'Media'
    foreach ($b in 'SaveButton', 'CapCutButton', 'FolderButton', 'DeleteButton', 'EditButton', 'PlayButton', 'ResolveButton', 'NotesButton') { (N $b).IsEnabled = [bool]$m }
    (N 'AskButton').IsEnabled = [bool]$m -and -not $script:chg
    if ((N 'ModeChat').IsChecked) { Load-Chat }
    (N 'UndoButton').IsEnabled = [bool]$m -and -not $script:chg -and $m.Meta -and ((($m.Meta."prev_$($m.Layout)") -and ([string]$m.Meta."prev_$($m.Layout)".file -eq $m.File.Name)) -or ($m.Meta.prev -and ([string]$m.Meta.prev.file -eq $m.File.Name))) -and (Test-Path (Join-Path (Join-Path $m.File.DirectoryName 'Previous') $m.File.Name))
    if (-not $m) { $media.Stop(); $media.Source = $null; (N 'TitleText').Text = ''; (N 'KindText').Text = ''; (N 'StructText').Text = ''; (N 'WhyText').Text = ''; (N 'StoryText').Text = ''; (N 'CheckLine').Visibility = 'Collapsed'; (N 'CheckHead').Text = ''; (N 'CheckText').Text = ''; (N 'WatchHead').Text = 'Watch'; Set-PlayLook $false; Set-Empty 'MediaEmpty' 'E714' 'Nothing to watch yet.' 'A made clip plays here.'; return }
    $meta = $m.Meta
    Set-EmojiText (N 'TitleText') $(if ($m.Title) { $m.Title } elseif ($c.Room -and (Get-ClipShownName $m.Meta ([string]$m.Base) -WithTime)) { Get-ClipShownName $m.Meta ([string]$m.Base) -WithTime } else { "Clip $([int]$m.Rank) (no headline yet)" }) 17
    # four short lines, each its own fact (it was one sentence of about 22 words)
    (N 'KindText').Text = "$($m.Kind), $($m.Tag -replace 'x', ':'). $('{0:N0}' -f ($m.File.Length / 1MB)) MB.`nFound clip $([int]$m.Rank), at $($m.At).`nFrom the $($m.Rec) stream.`nMade $($m.File.LastWriteTime.ToString('ddd h:mm tt').Replace(' AM', ' am').Replace(' PM', ' pm'))."
    (N 'StructText').Text = if ($m.Ai -and $m.Layout -eq 'alt') { "Made free-hand by the AI editor with its own editing commands, no template. The editor, chat and markers cannot change this one.`n" + $(if ($meta -and $meta.freeNote) { [string]$meta.freeNote + "`n" } else { '' }) + $(if ($meta -and $meta.freeSteps) { 'How it was built: ' + ((@($meta.freeSteps | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join '; ') + '.' } else { '' }) + $(if ($meta -and $meta.freeWishes) { "`nIt still wanted: " + ((@($meta.freeWishes | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join ' ') } else { '' }) }
        elseif ($m.Ai) { "The AI editor's own cut of this clip, made by its own judgement.`n" + $(if ($meta -and $meta.aiNote) { [string]$meta.aiNote + "`n" } else { '' }) + $(if ($meta -and $meta.structureMix) { [string]$meta.structureMix } else { '' }) + $(if ($meta -and $meta.aiWishes) { "`nIt also wanted, but has no tool for yet: " + ((@($meta.aiWishes | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join ' ') } else { '' }) }
        elseif ($m.Layout -eq 'mix') { $(if ($meta -and $meta.structureMix) { [string]$meta.structureMix } else { 'One clip that switches between the formats you ticked.' }) + $(if ($meta -and $meta.shotsNote) { "`n" + [string]$meta.shotsNote } else { '' }) }
                             elseif ($m.Layout -eq 'alt') { $(if ($meta -and $meta.altWhy) { 'A second way to cut the same clip: ' + [string]$meta.altWhy + "`n" } else { 'A second way to cut the same clip.' + "`n" }) + $(if ($meta -and $meta.structureAlt) { [string]$meta.structureAlt } else { '' }) }
                             elseif ($m.Layout -eq 'hook' -and $meta -and $meta.structure) { [string]$meta.structure } elseif ($m.Layout -eq 'hook') { 'Hook, bridge, re-hook, key moment, resolution. Timings were not recorded for this one; make it again to see them.' } elseif ($m.Layout -eq 'story') { 'The whole clip: camera on top, full screen around the big moment.' } else { 'The whole clip in this layout, start to finish.' }
    Show-ResolveRows $meta
    (N 'WhyText').Text = $(if ($meta -and $meta.why) { [string]$meta.why } elseif ($meta -and $meta.reason) { [string]$meta.reason } else { 'No note on record.' })
    (N 'StoryText').Text = if ($meta -and $meta.story) { [string]$meta.story } else { 'None written. Add one on Found clips.' }
    # One short red line when the check says he has to look before posting; the result itself is on the Checks tab.
    (N 'CheckLine').Text = 'Needs a look before posting. See Checks.'; (N 'CheckLine').Visibility = if ($m.Check -and $m.Check.Mark) { 'Visible' } else { 'Collapsed' }
    $bc = New-Object Windows.Media.BrushConverter
    if ($m.Check -and $m.Check.Mark) { (N 'CheckHead').Text = 'Needs a look before posting.'; (N 'CheckHead').Foreground = $bc.ConvertFromString($c.Bad); (N 'CheckText').Text = ([string]$m.Check.Said -replace '^Check: NEEDS A LOOK before posting\.\r?\n', '') }
    elseif ($m.Check -and $m.Check.Said) { (N 'CheckHead').Text = 'Passed its checks.'; (N 'CheckHead').Foreground = $bc.ConvertFromString($c.Text); (N 'CheckText').Text = [string]$m.Check.Said }
    else { (N 'CheckHead').Text = 'Not checked.'; (N 'CheckHead').Foreground = $bc.ConvertFromString($c.Text); (N 'CheckText').Text = 'No check was recorded for this clip.' }
    (N 'SaveButton').Content = if ($m.Saved) { 'In Post (add again)' } else { 'Ready to post' }; $script:saveAnyway = $null
    (N 'WatchHead').Text = "Watch: $($m.Kind)"
    Set-Status ''
    $media.Stop(); $script:playing = $false; Set-PlayLook $false
    Set-Empty 'MediaEmpty'
    $media.Source = [Uri]$m.File.FullName; $media.Play(); $media.Pause()
}

# ---------- behaviour ----------
$media = N 'Media'; $seek = N 'Seek'
$media.Add_MediaOpened({ if ($media.NaturalDuration.HasTimeSpan) { $seek.Maximum = $media.NaturalDuration.TimeSpan.TotalSeconds }; Set-Empty 'MediaEmpty' })
$media.Add_MediaFailed({ param($src, $e) Set-Empty 'MediaEmpty' 'E7BA' "This video can't be played here. Use Show file instead." ([string]$e.ErrorException.Message) })
$media.Add_MediaEnded({ $media.Pause(); $script:playing = $false; Set-PlayLook $false })
(N 'PlayButton').Add_Click({
    if ($script:playing) { $media.Pause(); $script:playing = $false; Set-PlayLook $false }
    else { if ($media.NaturalDuration.HasTimeSpan -and $media.Position -ge $media.NaturalDuration.TimeSpan - [TimeSpan]::FromMilliseconds(300)) { $media.Position = [TimeSpan]::Zero }; $media.Play(); $script:playing = $true; Set-PlayLook $true
        if ($script:cur -and -not $script:cur.Seen) { try { Set-ClipSeen $script:cur.File; $script:cur.Seen = $true; $script:seenDirty = $true } catch { Add-SilentError $_ } } }
})
$seek.Add_PreviewMouseLeftButtonDown({ $script:drag = $true })
$seek.Add_PreviewMouseLeftButtonUp({ $media.Position = [TimeSpan]::FromSeconds($seek.Value); $script:drag = $false })
$seek.Add_ValueChanged({ if ($script:drag) { $media.Position = [TimeSpan]::FromSeconds($seek.Value) } })
(N 'List').Add_SelectionChanged({ if ($script:quiet) { return }; $it = (N 'List').SelectedItem; if ($it) { Show-Clip $it.Tag } })
foreach ($n in 'FAll', 'FNew', 'FSaved') { (N $n).Add_Click({ Refresh-List -Force }) }
(N 'SaveButton').Add_Click({
    $m = $script:cur; if (-not $m) { return }
    # Post takes only checked clips (Save-ClipToPost in Stages.ps1): a clip whose check failed or was never run, or whose
    # moment you held back, is not saved, and the reason is said. Pressing again is your "save it anyway": recorded as yours.
    Set-Status 'Sending to the Post tab...'; (N 'SaveButton').IsEnabled = $false; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    $name = Get-SavedName $m; $anyway = ($script:saveAnyway -eq $m.File.FullName); $script:saveAnyway = $null
    $res = $null; try { $res = Save-ClipToPost $m.File.FullName $posted $name (Join-Path $m.Dir 'clips.json') $m.Base $m.Layout -Anyway:$anyway } catch { Add-SilentError $_; (N 'SaveButton').IsEnabled = $true; Set-Status "It could not be sent to the Post tab: $($_.Exception.Message)"; return }
    (N 'SaveButton').IsEnabled = $true
    if (-not $res.Ok) {
        $script:saveAnyway = $m.File.FullName; (N 'SaveButton').Content = 'Ready to post anyway'
        Write-Log "$($m.File.Name): not saved as ready to post: $($res.Gate.Why)"
        Set-Status "Not sent to the Post tab. $($res.Gate.Why)`nTo overrule that, press Ready to post anyway. It is written in the clip's history as your call."; return
    }
    Set-Meta $m.Dir $m.Base @{ status = 'saved' }
    try { Save-ClipStages (Join-Path $m.Dir 'clips.json') $m.Base } catch { Add-SilentError $_ }      # the record of stages: Post is done, by you
    Write-Log "$($m.File.Name): saved to Posted as $name$(if ($res.Gate.Anyway) { ' (passed for posting by you: it had not passed its check)' })"
    Refresh-List -Force; Set-Status "Sent 1 to the Post tab.$(if ($res.Gate.Anyway) { ' It went on your say: it had not passed its check.' })"
})
(N 'EditButton').Add_Click({
    $m = $script:cur; if (-not $m) { return }
    try { $media.Pause(); $script:playing = $false; Set-PlayLook $false } catch { Add-SilentError $_ }
    try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-edit.txt'), $m.File.FullName); [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'editor') } catch { Set-Status 'The editor could not be opened.' }
    if (-not $Embedded) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Clip-Editor.ps1')`" -File `"$($m.File.FullName)`"" }
})
# the clip's history is on the Stages page: a note says which clip, and the window is asked to show that page
(N 'HowButton').Add_Click({
    $m = $script:cur; if (-not $m) { return }
    if ($m.Ai) { Set-Status 'The AI editor''s own cuts keep no stage history yet.'; return }
    try { [IO.File]::WriteAllLines((Join-Path $env:TEMP 'clipstudio-stages-clip.txt'), [string[]]@($m.Dir, $m.Base)); [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'stages') } catch { Set-Status 'The Stages page could not be opened.' }
})
(N 'FolderButton').Add_Click({ if ($script:cur) { Start-Process explorer.exe "/select,`"$($script:cur.File.FullName)`"" } })
(N 'DeleteButton').Add_Click({
    $m = $script:cur; if (-not $m) { return }
    if ((N 'DeleteButton').Content -ne 'Press again to delete') { (N 'DeleteButton').Content = 'Press again to delete'; Set-Status 'This sends the file to the Recycle Bin. The found clip it was made from is kept, so it can be made again.'; return }
    (N 'DeleteButton').Content = 'Delete clip'
    try {
        $media.Stop(); $media.Close(); $media.Source = $null
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($m.File.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
        $tlf = [IO.Path]::ChangeExtension($m.File.FullName, '.fcpxml'); if (Test-Path -LiteralPath $tlf) { Remove-Item -LiteralPath $tlf -Force -ErrorAction SilentlyContinue }      # its timeline file for Resolve can be written again
        Write-Log "$($m.File.Name): sent to the Recycle Bin"
        $script:cur = $null; Refresh-List -Force; Set-Status 'Sent to the Recycle Bin.'
    } catch { Set-Status "Could not delete it: $($_.Exception.Message)" }
})
(N 'List').Add_SelectionChanged({ (N 'DeleteButton').Content = 'Delete clip' })
(N 'CapCutButton').Add_Click({
    # Sends the clip you are looking at, exactly as made: captions, socials, zooms and ending all come with it.
    $m = $script:cur; if (-not $m -or $script:chg) { return }
    Set-Status 'Sending this clip to CapCut...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    try {
        $name = "$(if ($m.Title) { $m.Title } else { "Clip $([int]$m.Rank)" }) ($($m.Kind))"
        $msg = Send-ClipToCapCut $m.File.FullName $name
        Set-Meta $m.Dir $m.Base @{ status = 'capcut' }; Write-Log "$($m.File.Name): sent to CapCut as made"
        Set-Status $msg
    } catch { Write-Log "send to CapCut failed for $($m.File.Name): $($_.Exception.Message)"; Set-Status "It could not be sent to CapCut: $($_.Exception.Message)" }
})
# ---------- Resolve: the clip's record as a timeline, and his markers back ----------
# The slow part (asking Resolve, or writing the files) runs in its own hidden process and answers in a result file, as the
# other slow work on this page does, so the window never waits. Resolve is never started, closed or driven unless it is already open.
$script:rjob = $null
$script:ResolveWorker = @'
param([string]$Kind, [string]$Root, [string]$MetaFile, [string]$Base, [string]$Layout, [string]$ResultFile)
$ErrorActionPreference = 'Stop'
function Save-Answer([bool]$ok, [string]$said, [string]$show = '') { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json -InputObject ([pscustomobject]@{ ok = $ok; said = $said; show = $show }) -Compress), (New-Object Text.UTF8Encoding($false))) }
try {
    . (Join-Path $Root 'Common.ps1'); . (Join-Path $Root 'Resolve-Timeline.ps1'); . (Join-Path $Root 'Resolve-Build.ps1')
    if ($env:CLIPSTUDIO_RESOLVE_STUB) { . $env:CLIPSTUDIO_RESOLVE_STUB }
    $info = Get-ResolveInfo
    if ($Kind -eq 'open') {
        $via = 'fcpxml'; if ($info.Running) { $via = 'script' }
        $b = New-ClipTimelineBuild $MetaFile $Base $Layout $via
        if (-not $b.Ok) { Save-Answer $false ([string]$b.Said); return }
        if ($b.Imported) { Save-Answer $true "It is in Resolve as ""$($b.Plan.Timeline)""."; return }
        if ($via -eq 'script') { Save-Answer $true "$([string]$b.Said) In Resolve: File > Import > Timeline." $b.Fcpxml; return }
        Save-Answer $true "DaVinci Resolve is not open. The timeline file is written: in Resolve, File > Import > Timeline." $b.Fcpxml
        return
    }
    if (-not $info.Running) { Save-Answer $false 'DaVinci Resolve is not open.'; return }
    $en = Get-ClipEntry $MetaFile $Base
    $tls = @(); if ($en -and (Get-ClipHasRecord $en) -and $en.record.PSObject.Properties['timelines']) { $tls = @($en.record.timelines | ForEach-Object { $_ } | Where-Object { $_ }) }
    if (-not $tls.Count) { Save-Answer $false 'No Resolve timeline for this clip yet: press Open in Resolve first.'; return }
    $t = $tls | Sort-Object { [int]$_.version } | Select-Object -Last 1; $name = [string]$t.name
    $r = Read-ClipTimelineNotes $name
    if (-not $r.Ok) { Save-Answer $false "Resolve did not give the notes: $($r.Why)"; return }
    $rows = @($r.Rows | ForEach-Object { $_ } | Where-Object { $_ })
    if (-not $rows.Count) { Save-Answer $true 'There are no notes on that timeline yet.'; return }
    $have = @($t.notes | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { "$([long]$_.frame)|$(([string]$_.text) -replace '^\[[^\]]*\]\s*', '')" })
    $fresh = @($rows | Where-Object { $k = "$([long]$_.Frame)|$((@([string]$_.Name, [string]$_.Note) | Where-Object { $_ -and $_.Trim() }) -join ': ')"; $have -notcontains $k })
    if (-not $fresh.Count) { Save-Answer $true 'Those notes are already in. None are new.'; return }
    $n = [int](Import-ClipTimelineNotes $MetaFile $Base $name $fresh)
    Save-Answer $true "$n $(if ($n -eq 1) { 'note came' } else { 'notes came' }) in from Resolve."
} catch { Save-Answer $false "It did not work: $($_.Exception.Message)" }
'@
function Start-ResolveJob([string]$Kind, [string]$Working) {
    $m = $script:cur; if (-not $m -or $script:chg -or $script:rjob) { return }
    if (-not $m.Dir -or -not $m.Base) { Set-Status 'Pick a finished clip first.'; return }
    Set-Status $Working; (N 'ResolveButton').IsEnabled = $false; (N 'NotesButton').IsEnabled = $false
    $script:rjob = @{ Proc = $null; Kind = $Kind; Name = $m.File.Name }      # the press answers at once; the hidden process is started just after the window has drawn the line
    $script:rjobArgs = @{ Kind = $Kind; M = $m }
    [void]$win.Dispatcher.BeginInvoke([Action] { Start-ResolveProcess }, [Windows.Threading.DispatcherPriority]::Background)
}
function Start-ResolveProcess {
    $Kind = [string]$script:rjobArgs.Kind; $m = $script:rjobArgs.M; $script:rjobArgs = $null
    try {
        $res = Join-Path $tmp ('resolve-' + [Guid]::NewGuid().ToString('N') + '.json'); $ps = "$res.ps1"
        [IO.File]::WriteAllText($ps, $script:ResolveWorker, (New-Object Text.UTF8Encoding($false)))
        $a = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ps`" -Kind $Kind -Root `"$PSScriptRoot`" -MetaFile `"$(Join-Path $m.Dir 'clips.json')`" -Base `"$($m.Base)`" -Layout `"$($m.Layout)`" -ResultFile `"$res`""
        $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList $a
        $script:rjob = @{ Proc = $proc; Result = $res; Script = $ps; Kind = $Kind; Name = $m.File.Name }
    } catch { $script:rjob = $null; (N 'ResolveButton').IsEnabled = $true; (N 'NotesButton').IsEnabled = $true; Write-Log "Resolve ($Kind) could not start for $($m.File.Name): $($_.Exception.Message)"; Set-Status "It could not be started: $($_.Exception.Message)" }
}
function Complete-ResolveJob {
    $j = $script:rjob; $script:rjob = $null; $r = $null
    try { if (Test-Path -LiteralPath $j.Result) { $r = Get-Content -LiteralPath $j.Result -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { Add-SilentError $_ }
    Remove-Item -LiteralPath $j.Result, $j.Script -Force -ErrorAction SilentlyContinue
    foreach ($b in 'ResolveButton', 'NotesButton') { (N $b).IsEnabled = [bool]$script:cur }
    if (-not $r) { Write-Log "$($j.Name): Resolve ($($j.Kind)) gave no answer"; Set-Status 'It did not finish. The reason is in the activity log on the Home tab.'; return }
    Write-Log "$($j.Name): Resolve ($($j.Kind)): $([string]$r.said)"
    Set-Status ([string]$r.said)
    if ($r.ok -and [string]$r.show -and -not $env:CLIPSTUDIO_RESOLVE_STUB) { Start-Process explorer.exe "/select,`"$([string]$r.show)`"" }
}
(N 'ResolveButton').Add_Click({ Start-ResolveJob 'open' 'Building the timeline...' })
(N 'NotesButton').Add_Click({ Start-ResolveJob 'notes' 'Reading your notes from Resolve...' })
# ---------- ask for changes ----------
$script:chg = $null
function Set-AskHint {
    $ok = $false; $ok = [bool](Get-AnthropicKey)
    if (-not $ok) { try { $ok = [bool](Get-ClaudeCliStatus).LoggedIn } catch { Add-SilentError $_ } }
    (N 'AskHint').Text = if ($ok) { 'Say it your own way: "make the headline about the cop", "start a bit earlier", "yellow captions". Claude works out the change and the clip is made again.' }
                         else { 'Claude is not connected, so keep it simple: "headline: ...", "re-hook: ...", "yellow captions", "no captions", "shorter", "start 5 seconds earlier", "key moment 2 seconds later", "end sooner". Connect Claude on the Home tab to ask in your own words.' }
}
function Start-Change([switch]$UndoIt, [string]$Text) {
    $m = $script:cur; if (-not $m -or $script:chg -or $script:job) { return $false }
    $ask = if ($Text) { $Text.Trim() } else { ([string](N 'AskBox').Text).Trim() }
    if (-not $UndoIt -and -not $ask) { Set-Status 'Type what you want changed first.'; return $false }
    (N 'AskButton').IsEnabled = $false; (N 'UndoButton').IsEnabled = $false; Set-Status 'Starting...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    # let go of the video so the new version can replace it
    try { $media.Stop(); $media.Close(); $media.Source = $null } catch { Add-SilentError $_ }
    $script:playing = $false; Set-PlayLook $false
    $res = Join-Path $tmp ("change-" + [Guid]::NewGuid().ToString('N') + '.json'); $askFile = "$res.ask.txt"
    [IO.File]::WriteAllText($askFile, $ask, (New-Object Text.UTF8Encoding($false)))
    # the request travels in a file, so quotes and line breaks in it cannot break the command
    $direct = (-not $UndoIt -and $ask.StartsWith('{'))      # settings written by the chat editor itself: used as they are
    $planFile = "$res.plan.json"; if ($direct) { [IO.File]::WriteAllText($planFile, $ask, (New-Object Text.UTF8Encoding($false))) }
    $cmd = "& '$((Join-Path $PSScriptRoot 'Change-Clip.ps1') -replace "'", "''")' -File '$($m.File.FullName -replace "'", "''")' -ResultFile '$res' " + $(if ($UndoIt) { '-Undo' } elseif ($direct) { "-PlanFile '$planFile'" } else { "-Ask ([IO.File]::ReadAllText('$askFile'))" })
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"$cmd`""
    $script:chg = @{ Proc = $proc; Clip = $m; Result = $res; AskFile = $askFile; Undo = [bool]$UndoIt; Started = Get-Date; FromChat = [bool]$Text }
    (N 'AskButton').IsEnabled = $false; (N 'UndoButton').IsEnabled = $false
    Set-Empty 'MediaEmpty' 'E895' $(if ($UndoIt) { 'Going back to the earlier version...' } else { 'Making the clip again with your change...' })
    Set-Status $(if ($UndoIt) { 'Going back to the earlier version...' } elseif ($direct) { 'Making the clip again with the editor''s settings. This takes a minute or two.' } else { 'Working out the change, then making the clip again. This takes a minute or two.' })
    return $true
}
(N 'AskButton').Add_Click({ [void](Start-Change) })
(N 'UndoButton').Add_Click({ [void](Start-Change -UndoIt) })

# ---------- chat with Opus about the clip ----------
$script:chat = $null; $script:chatWait = $null
$brushes = New-Object Windows.Media.BrushConverter
function Get-ChatFile($m) { return (Join-Path (Join-Path $env:TEMP 'clip-chat') (($m.File.BaseName -replace '[^\w\- ]', '_') + '.json')) }
function Add-Bubble([string]$text, [string]$who, [string]$apply = '') {
    $b = New-Object Windows.Controls.Border; $b.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 11); $b.Padding = New-Object Windows.Thickness 10, 7, 10, 8; $b.MaxWidth = 288
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $text; $t.TextWrapping = 'Wrap'; $t.FontSize = 12.5; $t.LineHeight = 17
    if ($who -eq 'user') { $b.Background = $brushes.ConvertFromString($c.On); $t.Foreground = $brushes.ConvertFromString($c.OnText); $b.HorizontalAlignment = 'Right'; $b.Margin = New-Object Windows.Thickness 30, 0, 0, 8 }
    else { $b.Background = $brushes.ConvertFromString($c.Track); $b.HorizontalAlignment = 'Left'; $b.Margin = New-Object Windows.Thickness 0, 0, 30, 8; if ($who -eq 'note') { $t.Opacity = 0.7 } }
    if ($apply) {
        $sp = New-Object Windows.Controls.StackPanel; [void]$sp.Children.Add($t)
        $btn = New-Object Windows.Controls.Button; $btn.Style = $win.FindResource('Pill'); $btn.Height = 44; $btn.FontSize = 12; $btn.Margin = New-Object Windows.Thickness 0, 8, 0, 0
        $btn.Content = 'Make this change'; $btn.Tag = $apply; $btn.ToolTip = $(try { if ($apply.StartsWith('{')) { $pj = $apply | ConvertFrom-Json; if ($pj.summary) { [string]$pj.summary } else { 'Makes the change described above.' } } else { $apply } } catch { 'Makes the change described above.' })
        $btn.Add_Click({ param($src, $e) if (Start-Change -Text ([string]$src.Tag)) { $src.IsEnabled = $false; [void](Add-Bubble 'Making that change now. The clip is being made again; this takes a minute or two.' 'note') } else { Set-Status 'Another change is still being made. Try again when it is done.' } })
        [void]$sp.Children.Add($btn); $b.Child = $sp
    } else { $b.Child = $t }
    [void](N 'ChatLog').Children.Add($b); (N 'ChatScroll').ScrollToEnd()
    return $b
}
function Add-ChatNote($m, [string]$text) {
    # kept in the chat history, so the bot reads what actually happened to its change
    try {
        $f = Get-ChatFile $m; $hist = @()
        if (Test-Path $f) { $hist = @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) }
        $hist += [pscustomobject]@{ role = 'bot'; text = $text; apply = '' }
        New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
        Save-TextSafe $f (ConvertTo-Json @($hist) -Depth 4)
    } catch { Add-SilentError $_ }
}
function Load-Chat {
    $log = N 'ChatLog'; $log.Children.Clear(); $script:chatWait = $null
    $m = $script:cur
    foreach ($b in 'ChatSend', 'ChatClear') { (N $b).IsEnabled = [bool]$m -and -not $script:chat }
    (N 'ChatBox').IsEnabled = [bool]$m
    if (-not $m) { return }
    $hist = @(); $f = Get-ChatFile $m
    if (Test-Path $f) { try { $hist = @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    if (-not $hist) { [void](Add-Bubble 'Ask about this clip, or tell Claude to change it. Try "start 5 seconds earlier".' 'note') }
    $last = $hist.Count - 1; $k = 0
    foreach ($h in $hist) {
        $txt = ([string]$h.text) -replace '\s*\(You told Clip Studio to do this: .*\)\s*$', ''
        $who = if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' }
        [void](Add-Bubble ($txt -replace '^\[Clip Studio\]\s*', '') $who $(if ($k -eq $last) { [string]$h.apply } else { '' })); $k++     # only the newest suggestion keeps its button
    }
    if ($script:chat -and $script:chat.ClipFile -eq $m.File.FullName) { [void](Add-Bubble $script:chat.Text 'user'); $script:chatWait = Add-Bubble 'Claude is thinking...' 'note' }
}
# Three tabs, one open at a time: Info, Checks, and Changes (the radio button called ModeChat: Ask for changes and the chat).
function Set-Mode {
    $chatOn = [bool](N 'ModeChat').IsChecked; $checksOn = [bool](N 'ModeChecks').IsChecked
    (N 'InfoCard').Visibility = if ($chatOn -or $checksOn) { 'Collapsed' } else { 'Visible' }
    (N 'ChecksCard').Visibility = if ($checksOn) { 'Visible' } else { 'Collapsed' }
    (N 'ChangesPanel').Visibility = if ($chatOn) { 'Visible' } else { 'Collapsed' }
    if ($chatOn) { Load-Chat }
}
function Start-Chat {
    $m = $script:cur; if (-not $m -or $script:chat) { return }
    $text = ([string](N 'ChatBox').Text).Trim(); if (-not $text) { return }
    $res = Join-Path $tmp ("chat-" + [Guid]::NewGuid().ToString('N') + '.json'); $msgFile = "$res.msg.txt"
    [IO.File]::WriteAllText($msgFile, $text, (New-Object Text.UTF8Encoding($false)))
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Chat-Clip.ps1')`" -File `"$($m.File.FullName)`" -MessageFile `"$msgFile`" -ResultFile `"$res`""
    $script:chat = @{ Proc = $proc; Result = $res; MsgFile = $msgFile; ClipFile = $m.File.FullName; Text = $text }
    (N 'ChatBox').Text = ''; foreach ($b in 'ChatSend', 'ChatClear') { (N $b).IsEnabled = $false }
    [void](Add-Bubble $text 'user'); $script:chatWait = Add-Bubble 'Claude is thinking...' 'note'
}
(N 'ModeInfo').Add_Click({ Set-Mode }); (N 'ModeChecks').Add_Click({ Set-Mode }); (N 'ModeChat').Add_Click({ Set-Mode })
(N 'ChatSend').Add_Click({ Start-Chat })
(N 'ChatBox').Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Return') { $e.Handled = $true; Start-Chat } })
(N 'ChatClear').Add_Click({ $m = $script:cur; if (-not $m -or $script:chat) { return }; Remove-Item (Get-ChatFile $m) -Force -ErrorAction SilentlyContinue; Load-Chat })
$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(250); $script:tick = 0
$timer.Add_Tick({
    if ($script:chg -and $script:chg.Proc.HasExited) {
        $ch = $script:chg; $script:chg = $null; $r = $null
        try { $r = Get-Content $ch.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
        Remove-Item $ch.Result, $ch.AskFile -Force -ErrorAction SilentlyContinue
        Set-Empty 'MediaEmpty'
        if ($ch.FromChat) {
            $note = if (-not $r) { '[Clip Studio] The change did not finish, so the clip is as it was.' } elseif ($r.ok) { "[Clip Studio] Done. $([string]$r.summary)$(if ($r.cannot) { " Part of it is not possible yet and has been sent to the builder." }) Undo is under Ask for changes." } else { "[Clip Studio] Not changed. $([string]$r.summary)" }
            Add-ChatNote $ch.Clip $note
        }
        $show = if ($r -and $r.file) { [string]$r.file } else { $ch.Clip.File.FullName }
        $script:cur = [pscustomobject]@{ File = [pscustomobject]@{ FullName = $show } }
        Refresh-List -Force
        $it = (N 'List').SelectedItem; if ($it) { Show-Clip $it.Tag } else { Show-Clip $null }
        if (-not $r) { Set-Status 'The change did not finish. The reason is in the activity log on the Home tab.' }
        else {
            $t = [string]$r.summary
            if ($r.cannot) { $t += "`nPart of that is not possible yet. It has been sent to the builder." }
            if ($r.ok -and -not $ch.Undo) { (N 'AskBox').Text = ''; $t += "`nPress Undo to go back." }
            Set-Status $t
        }
    }
    if ($script:rjob -and $script:rjob.Proc -and $script:rjob.Proc.HasExited) { Complete-ResolveJob }
    if ($script:chat -and $script:chat.Proc.HasExited) {
        $ch = $script:chat; $script:chat = $null; $r = $null
        try { $r = Get-Content $ch.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
        Remove-Item $ch.Result, $ch.MsgFile -Force -ErrorAction SilentlyContinue
        if ($script:cur -and $script:cur.File.FullName -eq $ch.ClipFile -and (N 'ModeChat').IsChecked) {
            if ($script:chatWait) { (N 'ChatLog').Children.Remove($script:chatWait); $script:chatWait = $null }
            if ($r -and $r.ok) { [void](Add-Bubble ([string]$r.reply) 'bot' ([string]$r.apply))
                if ([string]$r.do) { if (Start-Change -Text ([string]$r.do)) { [void](Add-Bubble 'Making that change now. The clip is being made again; this takes a minute or two.' 'note') } else { [void](Add-Bubble 'Another change is still being made, so this one was not started. Ask again when it is done.' 'note') } } foreach ($n in @($r.saved | ForEach-Object { $_ })) { if ($n) { [void](Add-Bubble ([string]$n) 'note') } } }
            else { [void](Add-Bubble $(if ($r -and $r.error) { [string]$r.error } else { 'No answer came back. Try again.' }) 'note'); if (-not (N 'ChatBox').Text) { (N 'ChatBox').Text = $ch.Text } }
        }
        foreach ($b in 'ChatSend', 'ChatClear') { (N $b).IsEnabled = [bool]$script:cur }
    }
    if ($media.Source) {
        if (-not $script:drag) { $seek.Value = $media.Position.TotalSeconds }
        (N 'TimeText').Text = "$(Fmt $media.Position.TotalSeconds) / $(Fmt $seek.Maximum)"
    }
    if ($script:job -and $script:job.Proc.HasExited) {
        $m = $script:job.Clip; $script:job = $null; (N 'CapCutButton').IsEnabled = [bool]$script:cur
        $kit = Join-Path (Join-Path $m.Dir 'CapCut') $m.Base
        if (Test-Path $kit) { Set-Meta $m.Dir $m.Base @{ status = 'capcut' }; Write-Log "$($m.Base): sent to CapCut"; Set-Status ("Sent to CapCut. " + (Show-InCapCut)) }
        else { Set-Status 'The CapCut kit was not made. The reason is in the activity log on the Home tab.' }
    }
    if ($script:seenDirty -and -not $script:playing) { $script:seenDirty = $false; $script:sig = '' }      # redraw the list mark once playback stops
    $script:tick++; if ($script:tick % 12 -eq 0) { Refresh-List }      # new clips appear on their own every few seconds
})

if ($Embedded) {
    $root = N 'Root'; $panel = $root.Children[$root.Children.Count - 1]; $root.Children.Remove($panel)
    $panel.Children.RemoveAt(0); $panel.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $panel
    function Enter-Page {
        # Review leaves a note saying which clip it just made, so that one is shown first.
        $want = $null; $sel = Join-Path $env:TEMP 'clipstudio-select.txt'
        if (Test-Path $sel) { try { $want = ([IO.File]::ReadAllText($sel)).Trim() } catch { Add-SilentError $_ }; Remove-Item $sel -Force -ErrorAction SilentlyContinue }
        if ($want) { (N 'FAll').IsChecked = $true; $script:cur = [pscustomobject]@{ File = [pscustomobject]@{ FullName = $want } } }
        Refresh-List -Force
        if ($want) { $it = (N 'List').SelectedItem; if ($it) { Show-Clip $it.Tag } }
        elseif (-not $media.Source) { $it = (N 'List').SelectedItem; if ($it) { Show-Clip $it.Tag } }      # coming back to the tab: load the video again
        Set-AskHint
        if ($env:CLIP_PREVIEW_CHAT) { (N 'ModeChat').IsChecked = $true; Set-Mode }
        $timer.Start()
    }
    # Leaving the tab lets go of the video file, so another tab (the editor, Review) can remake or replace it.
    function Leave-Page { try { $media.Stop(); $media.Close(); $media.Source = $null; $script:playing = $false; Set-PlayLook $false } catch { Add-SilentError $_ } }
    function Close-Page { $timer.Stop(); try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ } }
    return
}
Refresh-List -Force; Set-AskHint
if ($Preview) {
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    try { $media.Close() } catch { Add-SilentError $_ }
    return
}
$win.Add_Loaded({ $timer.Start() })
$win.Add_Closed({ $timer.Stop(); try { $media.Close() } catch { Add-SilentError $_ } })
[void]$win.ShowDialog()
