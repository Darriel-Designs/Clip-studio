# Clip editor: edits a FINISHED clip, laid out like a video editor.
#   middle: the finished clip playing        left: your sounds and the caption lines        right: whatever is selected
#   bottom: the cutting tools and a timeline of the finished clip with three tracks (captions, the video, sounds)
# What you can do: set where it starts and ends, cut a section out of the middle, fix or delete caption lines,
# add sounds at a moment. The player previews trims and cuts straight away (it skips what you removed) and plays
# added sounds as it passes them; the real clip is only replaced when "Make the clip again" is pressed, and the
# version it replaces is kept for Undo.
# Inside, moments are kept as seconds of the found clip (so they stay put if the start changes); the page shows
# everything in seconds of the finished clip, using the line-up the clip maker recorded when it made the clip.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded, [string]$File)

. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [editor] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$tmp = Join-Path $env:TEMP 'clip-review'; New-Item -ItemType Directory -Force (Join-Path $tmp 'strips') | Out-Null
$ffmpeg = Get-ClipFfmpeg
$soundDir = Join-Path $script:ToolsDir 'sounds'; New-Item -ItemType Directory -Force $soundDir | Out-Null
$LayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$padSmall = $(if ($c.Room) { '0,-8,0,-8' } else { '1' })      # the three 28 px buttons under Your sounds: in Control room their hit area reaches 44 px (a negative padding the template turns into a transparent border); no other look reads Padding

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip editor" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background></Border>
    <StackPanel x:Name="Page" Width="1150" Margin="26,20,26,22" HorizontalAlignment="Center" VerticalAlignment="Top">
      <Grid Margin="0,0,0,10">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <Button x:Name="BackButton" Tag="&#xE72B;" Style="{StaticResource PillS}" Content="Finished clips"/>
        <StackPanel Grid.Column="1" Margin="14,0" VerticalAlignment="Center">
          <TextBlock x:Name="TitleText" Text="Clip editor" FontSize="16" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
          <TextBlock x:Name="KindText" Text="" Style="{StaticResource Sub}"/>
        </StackPanel>
        <StackPanel Grid.Column="2" Orientation="Horizontal">
          <Button x:Name="ResetButton" Tag="&#xE711;" Style="{StaticResource PillS}" Content="Drop my edits" Margin="0,0,8,0" ToolTip="Forget everything changed on this page since the clip was opened."/>
          <Button x:Name="AiButton" Tag="&#xE99A;" Style="{StaticResource PillS}" Content="Send markers to the AI" Margin="0,0,8,0" IsEnabled="False" ToolTip="The AI editor reads the note on each marker and changes the clip at those spots."/>
          <Button x:Name="UndoButton" Tag="&#xE81C;" Style="{StaticResource PillS}" Content="Previous version" Margin="0,0,8,0" ToolTip="Go back to the version from before the last time this clip was made again."/>
          <Button x:Name="ApplyButton" Tag="&#xE8C6;" Style="{StaticResource BlueS}" Content="Make the clip again" MinWidth="190"/>
        </StackPanel>
      </Grid>

      <Grid Height="434">
        <Grid.ColumnDefinitions><ColumnDefinition Width="310"/><ColumnDefinition Width="*"/><ColumnDefinition Width="330"/></Grid.ColumnDefinitions>
        <!-- left: sounds and caption lines -->
        <StackPanel Grid.Column="0">
          <TextBlock Text="Your sounds" Style="{StaticResource Head}"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <Border CornerRadius="8" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Padding="3" Height="86">
                <Grid>
                  <ListBox x:Name="Library" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource Item}"/>
                  <Border x:Name="LibraryNote" Visibility="Collapsed" IsHitTestVisible="False"/>
                </Grid>
              </Border>
              <UniformGrid Rows="1" Margin="0,6,0,0">
                <Button x:Name="AddFile" Style="{StaticResource PillS}" Height="28" Padding="$padSmall" FontSize="12" Content="Add a file..." Margin="0,0,3,0" ToolTip="Bring in a sound file (mp3, wav, m4a, ogg) from your PC. It is kept for every clip."/>
                <Button x:Name="HearSound" Style="{StaticResource PillS}" Height="28" Padding="$padSmall" FontSize="12" Content="Hear it" Margin="3,0,3,0"/>
                <Button x:Name="PlaceSound" Style="{StaticResource PillS}" Height="28" Padding="$padSmall" FontSize="12" Content="Add here" Margin="3,0,0,0" ToolTip="Adds the selected sound where the playhead is."/>
              </UniformGrid>
            </StackPanel>
          </Border>
          <TextBlock x:Name="CapHead" Text="Caption lines" Style="{StaticResource Head}" Margin="4,12,0,6"/>
          <Border CornerRadius="12" Background="$($c.Group)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="4" Height="230">
            <Grid>
              <ListBox x:Name="CapList" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource Item}"/>
              <Border x:Name="CapNote" Visibility="Collapsed" IsHitTestVisible="False"/>
            </Grid>
          </Border>
        </StackPanel>

        <!-- middle: the finished clip -->
        <StackPanel Grid.Column="1" HorizontalAlignment="Center">
          <Border CornerRadius="12" Background="$($c.Stage)" Width="226" Height="390">
            <Grid>
              <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" ScrubbingEnabled="True" Stretch="Uniform" Margin="3" Volume="0.6"/>
              <Border x:Name="MediaNote" CornerRadius="13" Margin="-1" Background="$($c.Group)" BorderBrush="$($c.Hair)" BorderThickness="1" Visibility="Collapsed"/>
            </Grid>
          </Border>
          <Grid Margin="0,8,0,0" Width="430">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <StackPanel Orientation="Horizontal">
              <Button x:Name="ToStart" Style="{StaticResource PillS}" Width="40" ToolTip="Back to the start (Home)" AutomationProperties.Name="Back to the start"><TextBlock Text="&#xE892;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" FontWeight="Normal" Margin="-8,0,-8,0"/></Button>
              <Button x:Name="StepBack" Style="{StaticResource PillS}" Width="40" Margin="4,0,0,0" ToolTip="Back a little (Left arrow). Hold Shift for a whole second." AutomationProperties.Name="Back a little"><TextBlock Text="&#xE76B;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" FontWeight="Normal" Margin="-8,0,-8,0"/></Button>
              <Button x:Name="PlayButton" Tag="&#xE768;" Style="{StaticResource PillS}" Width="88" Margin="4,0,0,0" Content="Play" ToolTip="Play or pause (Space)"/>
              <Button x:Name="StepFwd" Style="{StaticResource PillS}" Width="40" Margin="4,0,0,0" ToolTip="Forward a little (Right arrow). Hold Shift for a whole second." AutomationProperties.Name="Forward a little"><TextBlock Text="&#xE76C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" FontWeight="Normal" Margin="-8,0,-8,0"/></Button>
            </StackPanel>
            <TextBlock x:Name="TimeText" Grid.Column="1" Text="0:00.0 / 0:00.0" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center" Margin="12,0,0,0"/>
            <TextBlock x:Name="NowText" Grid.Column="2" Text="" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="12,0,0,0" TextTrimming="CharacterEllipsis" TextWrapping="NoWrap"/>
          </Grid>
        </StackPanel>

        <!-- right: what is selected -->
        <StackPanel Grid.Column="2">
          <TextBlock x:Name="PropHead" Text="This clip" Style="{StaticResource Head}"/>
          <Border x:Name="PropBox" Style="{StaticResource Group}" MinHeight="250">
            <StackPanel x:Name="Props"/>
          </Border>
          <TextBlock x:Name="StatusText" Style="{StaticResource Sub}" Margin="4,10,4,0" LineHeight="18" Text=""/>
        </StackPanel>
      </Grid>

      <!-- tools -->
      <StackPanel Orientation="Horizontal" Margin="0,12,0,0">
        <Button x:Name="UndoEdit" Tag="&#xE7A7;" Style="{StaticResource PillS}" Content="Undo" Margin="0,0,4,0" MinWidth="64" ToolTip="Undo the last edit (Ctrl+Z)"/>
        <Button x:Name="RedoEdit" Tag="&#xE7A6;" Style="{StaticResource PillS}" Content="Redo" Margin="0,0,12,0" MinWidth="64" ToolTip="Redo (Ctrl+Y)"/>
        <Button x:Name="SplitButton" Tag="&#xE8C6;" Style="{StaticResource PillS}" Content="Split" Margin="0,0,4,0" MinWidth="78" ToolTip="Split the clip at the playhead (Ctrl+B). Then click a piece and delete it."/>
        <Button x:Name="DeleteButton" Tag="&#xE74D;" Style="{StaticResource RedS}" Content="Delete" Margin="0,0,12,0" MinWidth="78" ToolTip="Delete the selected piece, caption line or sound (Delete key). The clip closes up over the gap."/>
        <Button x:Name="StartHere" Tag="&#xE90C;" Style="{StaticResource PillS}" Content="Delete left" Margin="0,0,4,0" ToolTip="Delete everything before the playhead: the clip starts here."/>
        <Button x:Name="EndHere" Tag="&#xE90D;" Style="{StaticResource PillS}" Content="Delete right" Margin="0,0,12,0" ToolTip="Delete everything after the playhead: the clip ends here."/>
        <Button x:Name="MarkButton" Tag="&#xE7C1;" Style="{StaticResource PillS}" Content="Marker" Margin="0,0,12,0" ToolTip="Put a marker at the playhead and type what the AI should change at that spot (M)."/>
        <Button x:Name="StartEarlier" Tag="&#xE72B;" Style="{StaticResource PillS}" Content="+2 s at start" Margin="0,0,4,0" ToolTip="Start 2 seconds earlier. Pulls footage from the full recording if the found clip has no more."/>
        <Button x:Name="EndLater" Tag="&#xE72A;" Style="{StaticResource PillS}" Content="+2 s at end" ToolTip="End 2 seconds later. Pulls footage from the full recording if the found clip has no more."/>
      </StackPanel>
      <!-- timeline: a panel in the theme's colours; the ruler and the lanes are drawn in code (Draw-Timeline) -->
      <Border CornerRadius="12" Background="$($c.Group)" BorderBrush="$($c.Hair)" BorderThickness="1" Height="168" Margin="0,8,0,0" Padding="8,6">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="66"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Canvas Grid.Column="0">
            <TextBlock Canvas.Top="24" Text="Captions" FontSize="12" Foreground="$($c.Sub)"/>
            <TextBlock Canvas.Top="71" Text="Video" FontSize="12" Foreground="$($c.Sub)"/>
            <TextBlock Canvas.Top="119" Text="Sounds" FontSize="12" Foreground="$($c.Sub)"/>
          </Canvas>
          <Canvas x:Name="Timeline" Grid.Column="1" Background="Transparent" Cursor="Hand" ClipToBounds="True"/>
        </Grid>
      </Border>
      <TextBlock x:Name="ToolHint" Style="{StaticResource Sub}" Margin="4,8,4,0" Text=""/>
      <MediaElement x:Name="SoundPlayer" LoadedBehavior="Manual" UnloadedBehavior="Stop" Width="0" Height="0" Volume="0.7"/>
    </StackPanel>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
function Fmt([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return ('{0}:{1:00.0}' -f [int][Math]::Floor($sec / 60), ($sec % 60)) }
function Set-Status([string]$t) { (N 'StatusText').Text = $t }
$brushes = New-Object Windows.Media.BrushConverter
function Brush([string]$hex) { return $brushes.ConvertFromString($hex) }
# A see-through version of a theme colour: $alpha is two hex digits, how solid it is (FF solid, 00 clear).
function Tint([string]$hex, [string]$alpha) { return ('#' + $alpha + $hex.Substring(3)) }
# The Play button says what pressing it does: its word and its icon change together.
function Set-PlayLook([bool]$on) { $pb = N 'PlayButton'; if ($on) { $pb.Content = 'Pause'; $pb.Tag = [string][char]0xE769 } else { $pb.Content = 'Play'; $pb.Tag = [string][char]0xE768 } }
# An empty state in one of the page's boxes (LibraryNote, CapNote, MediaNote): the shared icon-and-line from Theme.ps1.
# No $line hides it. -Row is for a short box: the icon sits beside the words instead of above them.
function Set-Note([string]$name, [string]$code = '', [string]$line = '', [string]$sub = '', [switch]$Row) {
    $h = N $name
    if (-not $line) { $h.Child = $null; $h.Tag = $null; $h.Visibility = 'Collapsed'; return }
    $key = "$code|$line|$sub"
    if ([string]$h.Tag -ne $key) {
        $el = $global:ClipXaml.Parse((Get-ClipEmptyXaml $c $code $line $sub))
        if ($Row) {
            $el.Orientation = 'Horizontal'; $el.Margin = New-Object Windows.Thickness 8
            $ic = $el.Children[0]; $ic.Width = 40; $ic.Height = 40; $ic.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 20); $ic.VerticalAlignment = 'Center'; $ic.Child.FontSize = 17
            $words = New-Object Windows.Controls.StackPanel; $words.VerticalAlignment = 'Center'; $words.Width = 190; $words.Margin = New-Object Windows.Thickness 12, 0, 0, 0
            foreach ($tb in @($el.Children | Select-Object -Skip 1)) { $el.Children.Remove($tb); $tb.TextAlignment = 'Left'; $tb.Margin = New-Object Windows.Thickness 0, $(if ($words.Children.Count) { 2 } else { 0 }), 0, 0; [void]$words.Children.Add($tb) }
            [void]$el.Children.Add($words)
        }
        $h.Child = $el; $h.Tag = $key
    }
    $h.Visibility = 'Visible'
}
$media = N 'Media'

# ---------- state ----------
$script:clip = $null                       # File (finished clip), Base, Layout, Dir, Src, Meta
$script:dur = 0.0; $script:srcDur = 0.0    # length of the finished clip, and of the found clip
$script:s0 = 0.0; $script:e0 = 0.0; $script:T0 = 0.0; $script:baseCuts = @(); $script:mapExact = $false     # how the finished clip lines up, as made
$script:startS = 0.0; $script:endS = 0.0; $script:cuts = @()        # what is wanted now (seconds of the found clip)
$script:payoff = 0.0; $script:hookShaped = $false
$script:cues = @(); $script:sounds = @(); $script:capDirty = $false; $script:soundDirty = $false
$script:sel = $null; $script:cutMark = $null; $script:strip = $null; $script:splits = @()      # splits: where the clip has been split, in seconds of the finished clip
$script:playing = $false; $script:cueJob = $null; $script:job = $null; $script:lastPos = 0.0; $script:drag = $null

function Read-Meta([string]$dir, [string]$base) {
    $f = Join-Path $dir 'clips.json'
    if (Test-Path $f) { try { return (@((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $base } | Select-Object -First 1) } catch { Add-SilentError $_ } }
    return $null
}
function Get-Seconds([string]$f) {
    $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-i', $f) 'Normal'
    $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)')
    if ($m.Success) { return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, $inv) }
    return 0.0
}
# found-clip second -> finished-clip second (as the clip is now), or $null when that moment is not in the clip
function SrcToFin([double]$t) {
    if ($t -lt $script:s0 - 0.001 -or $t -gt $script:e0 + 0.001) { return $null }
    $gone = 0.0
    foreach ($cu in $script:baseCuts) { if ($t -ge [double]$cu.to) { $gone += [double]$cu.to - [double]$cu.from } elseif ($t -gt [double]$cu.from) { return $null } }
    return $script:T0 + $t - $script:s0 - $gone
}
# finished-clip second -> found-clip second, or $null inside the opening tease
function FinToSrc([double]$f) {
    if ($f -lt $script:T0 - 0.001) { return $null }
    $x = $script:s0 + ($f - $script:T0)
    foreach ($cu in $script:baseCuts) { if ($x -ge [double]$cu.from) { $x += [double]$cu.to - [double]$cu.from } }
    return [Math]::Min($script:e0, $x)
}
function Get-SoundFin($sd) { if ($null -ne $sd.atClip) { return [double]$sd.atClip }; return (SrcToFin ([double]$sd.at)) }
function New-SoundAt([double]$f, $file, [double]$volume) {
    $f = [Math]::Max(0.0, [Math]::Min($script:dur - 0.1, $f)); $sv = FinToSrc $f
    if ($null -eq $sv) { return [pscustomobject]@{ at = $null; atClip = [Math]::Round($f, 2); file = [string]$file; volume = $volume } }
    return [pscustomobject]@{ at = [Math]::Round($sv, 2); atClip = $null; file = [string]$file; volume = $volume }
}
function Test-NewCut($cu) { return -not @($script:baseCuts | Where-Object { [Math]::Abs([double]$_.from - [double]$cu.from) -lt 0.01 -and [Math]::Abs([double]$_.to - [double]$cu.to) -lt 0.01 }) }
function Get-CutKey($list) { return ((@($list) | Sort-Object { [double]$_.from } | ForEach-Object { "$([Math]::Round([double]$_.from, 2))-$([Math]::Round([double]$_.to, 2))" }) -join '|') }
function Get-Dirty { return ($script:capDirty -or $script:soundDirty -or (Get-CutKey $script:cuts) -ne (Get-CutKey $script:baseCuts) -or [Math]::Abs($script:startS - $script:s0) -gt 0.01 -or [Math]::Abs($script:endS - $script:e0) -gt 0.01) }
# how long the clip will be once made again
function Get-NewLength {
    $len = $script:endS - $script:startS
    foreach ($cu in $script:cuts) { $a = [Math]::Max($script:startS, [double]$cu.from); $b = [Math]::Min($script:endS, [double]$cu.to); if ($b -gt $a) { $len -= ($b - $a) } }
    return $script:T0 + [Math]::Max(0.0, $len)
}

# ---------- pieces: the clip is split into pieces at the split points; a piece can be selected and deleted ----------
function Get-BodyEnd { $f = SrcToFin $script:e0; if ($null -eq $f) { return $script:dur }; return [Math]::Min($script:dur, $f) }
function Get-KeptStart { if ($script:startS -gt $script:s0 + 0.01) { $f = SrcToFin $script:startS; if ($null -ne $f) { return $f } }; return $script:T0 }
function Get-KeptEnd { if ($script:endS -lt $script:e0 - 0.01) { $f = SrcToFin $script:endS; if ($null -ne $f) { return $f } }; return (Get-BodyEnd) }
# the parts already marked to go: new cuts, as ranges of the finished clip
function Get-GoneRanges { return @($script:cuts | Where-Object { Test-NewCut $_ } | ForEach-Object { $a = SrcToFin ([double]$_.from); $b = SrcToFin ([double]$_.to); if ($null -eq $a) { $a = $script:T0 }; if ($null -eq $b) { $b = Get-BodyEnd }; , @($a, $b) }) }
function Get-Pieces {
    if (-not $script:clip -or $script:dur -le 0) { return @() }
    $from = Get-KeptStart; $to = Get-KeptEnd; $gone = @(Get-GoneRanges)
    $marks = @($from, $to) + @($script:splits | Where-Object { $_ -gt $from + 0.05 -and $_ -lt $to - 0.05 }) + @($gone | ForEach-Object { $_[0]; $_[1] } | Where-Object { $_ -gt $from + 0.01 -and $_ -lt $to - 0.01 }) | Sort-Object -Unique
    $out = @()
    for ($i = 0; $i -lt $marks.Count - 1; $i++) { $a = [double]$marks[$i]; $b = [double]$marks[$i + 1]; if ($b - $a -lt 0.05) { continue }; $mid = ($a + $b) / 2
        if (@($gone | Where-Object { $mid -gt $_[0] -and $mid -lt $_[1] })) { continue }
        $out += [pscustomobject]@{ A = $a; B = $b } }
    return $out
}
function Get-PieceAt([double]$f) { return (Get-Pieces | Where-Object { $f -ge $_.A - 0.001 -and $f -lt $_.B + 0.001 } | Select-Object -First 1) }
function Split-AtPlayhead {
    if (-not $script:clip) { return }
    $f = $script:lastPos; $pc = Get-PieceAt $f
    if ($f -lt $script:T0) { Set-Status 'The playhead is in the opening tease, which is a preview of the key moment and cannot be split. Move it past the tease.'; return }
    if (-not $pc) { Set-Status 'There is nothing to split here: this part is already deleted.'; return }
    if ($f - $pc.A -lt 0.2 -or $pc.B - $f -lt 0.2) { Set-Status 'Too close to the edge of this piece to split. Move the playhead a little.'; return }
    $script:splits = @($script:splits) + [Math]::Round($f, 2)
    $right = Get-PieceAt ($f + 0.05); $script:sel = @{ Kind = 'piece'; A = $right.A; B = $right.B }
    Refresh-All; Set-Status 'Split. Click the piece you want gone and press Delete. Splitting changes nothing by itself.'
}
function Remove-Selected {
    if (-not $script:clip -or -not $script:sel) { Set-Status 'Click a piece of the clip, a caption block or a sound first.'; return }
    $s = $script:sel
    if ($s.Kind -eq 'cap') { $script:cues[$s.Index].deleted = $true; $script:capDirty = $true; $script:sel = $null; Refresh-All; Set-Status 'Caption line deleted.'; return }
    if ($s.Kind -eq 'sound') { $k = $s.Index; $script:sounds = @(for ($q = 0; $q -lt $script:sounds.Count; $q++) { if ($q -ne $k) { $script:sounds[$q] } }); $script:soundDirty = $true; $script:sel = $null; Refresh-All; Set-Status 'Sound removed.'; return }
    if ($s.Kind -eq 'mark') { $k = $s.Index; $script:marks = @(for ($q = 0; $q -lt $script:marks.Count; $q++) { if ($q -ne $k) { $script:marks[$q] } }); $script:sel = $null; Refresh-All; Set-Status 'Marker removed.'; return }
    if ($s.Kind -ne 'piece') { return }
    $sa = FinToSrc $s.A; $sb = FinToSrc ($s.B - 0.001); if ($null -eq $sa -or $null -eq $sb) { return }
    $sa = [Math]::Round($sa, 2); $sb = [Math]::Round($sb + 0.001, 2); $len = $s.B - $s.A
    if ((Get-NewLength) - $len -lt 3 + $script:T0) { Set-Status 'Deleting that would leave under 3 seconds of clip.'; return }
    if ($script:hookShaped -and $sa -lt $script:payoff + 1 -and $sb -gt $script:payoff - 1) { Set-Status 'That piece holds the key moment, which the clip is built around. Split it smaller and delete around the key moment instead.'; return }
    $first = ($s.A -le (Get-KeptStart) + 0.02); $last = ($s.B -ge (Get-KeptEnd) - 0.02)
    if ($first) { $script:startS = $sb } elseif ($last) { $script:endS = $sa } else { $script:cuts = @($script:cuts) + [pscustomobject]@{ from = $sa; to = $sb } }
    $script:sel = $null; Refresh-All
    Set-Status "Deleted $([Math]::Round($len, 1)) seconds and closed the gap. Ctrl+Z brings it back."
}

# ---------- timeline ----------
$TL = @{ RulerH = 16; CapY = 20; CapH = 24; VidY = 48; VidH = 62; SndY = 114; SndH = 26; H = 146 }
function Get-TLWidth { $w = (N 'Timeline').ActualWidth; if ($w -le 10) { $w = 1060 }; return $w }
# The timeline shows the clip the way it will be: what you deleted is gone and the rest closes up, like any video editor.
# $script:gone = the deleted stretches (seconds of the finished clip as it is on disk); $script:shown = the length left.
$script:gone = @(); $script:shown = 0.1; $script:undo = @(); $script:redo = @(); $script:editKey = $null; $script:seekAt = [DateTime]::MinValue
# markers: a note for the AI editor pinned to a moment. "at" is the second of the found clip (atClip when it sits in the opening tease).
$script:marks = @(); $script:pendingAsk = $false; $script:focusBox = $null
function New-MarkAt([double]$f, [string]$note) {
    $f = [Math]::Max(0.0, [Math]::Min($script:dur - 0.05, $f)); $sv = FinToSrc $f
    if ($null -eq $sv) { return [pscustomobject]@{ at = $null; atClip = [Math]::Round($f, 2); note = $note } }
    return [pscustomobject]@{ at = [Math]::Round($sv, 2); atClip = $null; note = $note }
}
function Get-MarkNotes { return @($script:marks | Where-Object { ([string]$_.note).Trim() }) }
# what the AI editor is told: each note with its moment on the clock it works in (seconds of the source highlight)
function Get-AskText {
    $notes = @(Get-MarkNotes | Sort-Object { $q = Get-SoundFin $_; if ($null -eq $q) { 99999.0 } else { [double]$q } })
    $lines = @('These notes were pinned to exact moments of the clip in the clip editor. Do each one at its moment: "here", "this" or "now" in a note means that moment.'); $k = 0
    foreach ($mk in $notes) { $k++; $q = Get-SoundFin $mk
        $where = if ($null -ne $mk.at) { "At second $(([double]$mk.at).ToString('0.0', $inv)) of the source highlight$(if ($null -ne $q) { " ($(Fmt $q) into the finished clip)" } else { ' (a moment the finished clip does not show right now)' })" } else { "In the opening tease, $(Fmt ([double]$mk.atClip)) into the finished clip" }
        $lines += "$k. $where - $(([string]$mk.note).Trim())" }
    return ($lines -join "`n")
}
function Show-AiButton {
    $n = @(Get-MarkNotes).Count
    (N 'AiButton').Content = if ($n) { "Send $n marker$(if ($n -ne 1) { 's' }) to the AI" } else { 'Send markers to the AI' }
    (N 'AiButton').IsEnabled = [bool]$script:clip -and -not $script:job -and $n -gt 0 -and (Test-Path $script:clip.Src)
}
function Update-Gone {
    $r = @()
    if ($script:clip -and $script:dur -gt 0) {
        $ks = Get-KeptStart; if ($ks -gt $script:T0 + 0.02) { $r += [pscustomobject]@{ A = [double]$script:T0; B = [double]$ks } }
        foreach ($g in @(Get-GoneRanges)) { if ($g[1] - $g[0] -gt 0.02) { $r += [pscustomobject]@{ A = [double]$g[0]; B = [double]$g[1] } } }
        $ke = Get-KeptEnd; $be = Get-BodyEnd; if ($be - $ke -gt 0.02) { $r += [pscustomobject]@{ A = [double]$ke; B = [double]$be } }
    }
    $m = @()
    foreach ($g in @($r | Sort-Object A)) { if ($m.Count -and $g.A -le $m[-1].B + 0.001) { if ($g.B -gt $m[-1].B) { $m[-1].B = $g.B } } else { $m += [pscustomobject]@{ A = $g.A; B = $g.B } } }
    $script:gone = @($m); $tot = $script:dur; foreach ($g in $script:gone) { $tot -= ($g.B - $g.A) }; $script:shown = [Math]::Max(0.1, $tot)
}
# second of the finished clip on disk -> second of the clip as shown, and back
function ToShown([double]$f) { $d = $f; foreach ($g in $script:gone) { if ($f -ge $g.B) { $d -= ($g.B - $g.A) } elseif ($f -gt $g.A) { $d -= ($f - $g.A) } }; return $d }
function FromShown([double]$d) { $f = $d; foreach ($g in $script:gone) { if ($f -ge $g.A - 0.0005) { $f += ($g.B - $g.A) } }; return $f }
function XToFin([double]$x) { return (FromShown ($script:shown * [Math]::Max(0.0, $x) / (Get-TLWidth))) }
function TX([double]$t) { $w = Get-TLWidth; if ($script:dur -le 0) { return 0.0 }; return [Math]::Max(0.0, [Math]::Min($w, $w * (ToShown $t) / $script:shown)) }

# ---------- undo / redo: every edit on this page can be stepped back ----------
function Get-EditState { return (ConvertTo-Json ([ordered]@{ cuts = @($script:cuts); startS = $script:startS; endS = $script:endS; splits = @($script:splits); sounds = @($script:sounds); cues = @($script:cues); marks = @($script:marks); capDirty = [bool]$script:capDirty; soundDirty = [bool]$script:soundDirty }) -Depth 4 -Compress) }
function Set-EditState([string]$json) {
    $o = $json | ConvertFrom-Json
    $script:cuts = @($o.cuts | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ from = [double]$_.from; to = [double]$_.to } })
    $script:startS = [double]$o.startS; $script:endS = [double]$o.endS
    $script:splits = @($o.splits | ForEach-Object { $_ } | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ })
    $script:sounds = @($o.sounds | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ at = $(if ($null -ne $_.at) { [double]$_.at } else { $null }); atClip = $(if ($null -ne $_.atClip) { [double]$_.atClip } else { $null }); file = [string]$_.file; volume = [double]$_.volume } })
    $oc = @($o.cues | ForEach-Object { $_ } | Where-Object { $_ })
    if ($oc.Count -eq @($script:cues).Count) { $script:cues = @($oc | ForEach-Object { [pscustomobject]@{ start = [double]$_.start; end = [double]$_.end; text = [string]$_.text; deleted = [bool]$_.deleted } }); $script:capDirty = [bool]$o.capDirty }
    $script:marks = @($o.marks | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ at = $(if ($null -ne $_.at) { [double]$_.at } else { $null }); atClip = $(if ($null -ne $_.atClip) { [double]$_.atClip } else { $null }); note = [string]$_.note } })
    $script:soundDirty = [bool]$o.soundDirty; $script:sel = $null
}
function Show-UndoButtons { (N 'UndoEdit').IsEnabled = [bool]$script:clip -and @($script:undo).Count -gt 0; (N 'RedoEdit').IsEnabled = [bool]$script:clip -and @($script:redo).Count -gt 0 }
function Track-Edits {
    if (-not $script:clip) { Show-UndoButtons; return }
    $k = Get-EditState
    if ($null -eq $script:editKey) { $script:editKey = $k }
    elseif ($k -ne $script:editKey) { $script:undo = @(@($script:undo) + $script:editKey | Select-Object -Last 80); $script:redo = @(); $script:editKey = $k }
    Show-UndoButtons
}
function Step-Undo([switch]$Redo) {
    if (-not $script:clip) { return }
    Track-Edits
    if ($Redo) { if (-not @($script:redo).Count) { Set-Status 'Nothing to redo.'; return }; $to = $script:redo[-1]; $script:redo = @($script:redo | Select-Object -SkipLast 1); $script:undo = @($script:undo) + $script:editKey }
    else { if (-not @($script:undo).Count) { Set-Status 'Nothing to undo.'; return }; $to = $script:undo[-1]; $script:undo = @($script:undo | Select-Object -SkipLast 1); $script:redo = @($script:redo) + $script:editKey }
    Set-EditState $to; $script:editKey = Get-EditState
    Refresh-All; Set-Status $(if ($Redo) { 'Redone.' } else { 'Undone.' })
}
function Add-Rect([double]$a, [double]$b, [double]$top, [double]$ht, [string]$fill, [double]$radius = 0) {
    $r = New-Object Windows.Shapes.Rectangle; $r.Width = [Math]::Max(1.5, (TX $b) - (TX $a)); $r.Height = $ht; $r.Fill = Brush $fill; $r.RadiusX = $radius; $r.RadiusY = $radius; $r.IsHitTestVisible = $false
    [Windows.Controls.Canvas]::SetLeft($r, (TX $a)); [Windows.Controls.Canvas]::SetTop($r, $top); [void](N 'Timeline').Children.Add($r); return $r
}
# A word on the timeline. With $back it is a small filled tag, for words that sit on top of the pictures.
function Add-Label([string]$text, [double]$left, [double]$top, [string]$color, [double]$size = 11, [string]$back = '') {
    $tb = New-Object Windows.Controls.TextBlock; $tb.Text = $text; $tb.FontSize = $size; $tb.Foreground = Brush $color; $tb.IsHitTestVisible = $false; $el = $tb
    if ($back) { $tb.FontWeight = 'SemiBold'; $el = New-Object Windows.Controls.Border; $el.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 4); $el.Padding = New-Object Windows.Thickness 4, 0, 4, 1; $el.Background = Brush $back; $el.IsHitTestVisible = $false; $el.Child = $tb }
    [Windows.Controls.Canvas]::SetLeft($el, $left); [Windows.Controls.Canvas]::SetTop($el, $top); [void](N 'Timeline').Children.Add($el)
}
# One lane of the timeline, edge to edge: the ruler, captions, the video, sounds.
function Add-Lane([double]$top, [double]$ht, [string]$fill, [double]$radius) {
    $r = New-Object Windows.Shapes.Rectangle; $r.Width = Get-TLWidth; $r.Height = $ht; $r.Fill = Brush $fill; $r.RadiusX = $radius; $r.RadiusY = $radius; $r.IsHitTestVisible = $false
    [Windows.Controls.Canvas]::SetTop($r, $top); [void](N 'Timeline').Children.Add($r)
}
# Every colour here is a theme name: lanes are fields, the video lane is the stage, what is selected is the accent,
# sounds, cuts, the payoff and its tease are calm greys (11-27: red is only for what needs him to act), markers are the accent's light tint, the playhead is the text colour.
function Draw-Timeline {
    $cv = N 'Timeline'; $cv.Children.Clear(); $script:playLine = $null
    # the ruler and the three lanes are always drawn, so with no clip open the timeline is still a timeline and not an empty box
    $open = ($script:clip -and $script:dur -gt 0)      # the video lane is the dark stage only while there are pictures to put on it
    Add-Lane 0 $TL.RulerH $c.Field 4; Add-Lane $TL.CapY $TL.CapH $c.Field 5; Add-Lane $TL.VidY $TL.VidH $(if ($open) { $c.Stage } else { $c.Field }) 6; Add-Lane $TL.SndY $TL.SndH $c.Field 5
    if (-not $open) { return }
    Update-Gone; $w = Get-TLWidth; $band = $TL.SndY + $TL.SndH - $TL.CapY; $pps = $w / $script:shown
    # ruler: click or drag anywhere on the timeline to move the playhead
    $step = if ($script:shown -gt 120) { 20 } elseif ($script:shown -gt 60) { 10 } elseif ($script:shown -gt 25) { 5 } else { 2 }
    for ($t = 0; $t -le $script:shown; $t += $step) { $rx = $w * $t / $script:shown; Add-Label ('{0}:{1:00}' -f [int][Math]::Floor($t / 60), [int]($t % 60)) ($rx + 4) 0 $c.Sub; $tk = New-Object Windows.Shapes.Rectangle; $tk.Width = 1; $tk.Height = $TL.RulerH; $tk.Fill = Brush $c.FieldBorder; $tk.IsHitTestVisible = $false; [Windows.Controls.Canvas]::SetLeft($tk, $rx); [Windows.Controls.Canvas]::SetTop($tk, 0); [void]$cv.Children.Add($tk) }
    if ($script:strip) {      # the pictures, one stretch for each part that is still in the clip
        $edges = @(0.0) + @($script:gone | ForEach-Object { $_.A; $_.B }) + @([double]$script:dur)
        for ($q = 0; $q -lt $edges.Count - 1; $q += 2) { $ka = [double]$edges[$q]; $kb = [double]$edges[$q + 1]; if ($kb - $ka -lt 0.03) { continue }
            $img = New-Object Windows.Controls.Image; $img.Source = $script:strip; $img.Stretch = 'Fill'; $img.Width = $pps * $script:dur; $img.Height = $TL.VidH; $img.IsHitTestVisible = $false; $img.Opacity = 0.9
            $img.Clip = New-Object Windows.Media.RectangleGeometry (New-Object Windows.Rect ($pps * $ka), 0, ($pps * ($kb - $ka)), $TL.VidH)
            [Windows.Controls.Canvas]::SetLeft($img, (TX $ka) - $pps * $ka); [Windows.Controls.Canvas]::SetTop($img, $TL.VidY); [void]$cv.Children.Add($img) }
    }
    # the tease is the payoff shown early, so both wear the same calm grey (11-27: no amber, nothing on this timeline needs him to act); their words are tags because they sit on the pictures
    if ($script:T0 -gt 0.3) { [void](Add-Rect 0 $script:T0 $TL.VidY $TL.VidH (Tint $c.Sub '59') 6); Add-Label 'tease' 4 ($TL.VidY + 4) $c.Stage 11 $c.Sub }
    $pf = SrcToFin $script:payoff; if ($null -ne $pf) { [void](Add-Rect $pf ($pf + 0.0001) ($TL.VidY - 2) ($TL.VidH + 4) $c.Sub); $px = TX $pf; Add-Label 'key moment' $(if ($px -gt $w - 80) { $px - 74 } else { $px + 4 }) ($TL.VidY + $TL.VidH - 19) $c.Stage 11 $c.Sub }
    # the pieces of the clip: a gap at every split, an accent frame round the selected one
    foreach ($pc in (Get-Pieces)) {
        $isSel = ($script:sel -and $script:sel.Kind -eq 'piece' -and [Math]::Abs($script:sel.A - $pc.A) -lt 0.02 -and [Math]::Abs($script:sel.B - $pc.B) -lt 0.02)
        $fr = New-Object Windows.Shapes.Rectangle; $fr.Width = [Math]::Max(3.0, (TX $pc.B) - (TX $pc.A) - 2); $fr.Height = $TL.VidH; $fr.RadiusX = 5; $fr.RadiusY = 5; $fr.IsHitTestVisible = $false
        $fr.Stroke = Brush $(if ($isSel) { $c.Accent } else { Tint $c.Sub '66' }); $fr.StrokeThickness = $(if ($isSel) { 3 } else { 1 }); $fr.Fill = $(if ($isSel) { Brush (Tint $c.Accent '40') } else { [Windows.Media.Brushes]::Transparent })
        [Windows.Controls.Canvas]::SetLeft($fr, (TX $pc.A) + 1); [Windows.Controls.Canvas]::SetTop($fr, $TL.VidY); [void]$cv.Children.Add($fr)
    }
    foreach ($pc in (Get-Pieces | Select-Object -Skip 1)) { $gp = New-Object Windows.Shapes.Rectangle; $gp.Width = 2; $gp.Height = $TL.VidH; $gp.Fill = Brush $c.Group; $gp.IsHitTestVisible = $false; [Windows.Controls.Canvas]::SetLeft($gp, (TX $pc.A) - 1); [Windows.Controls.Canvas]::SetTop($gp, $TL.VidY); [void]$cv.Children.Add($gp) }
    # caption blocks
    $ci = 0
    foreach ($cu in $script:cues) {
        $idx = $ci; $ci++
        if ($cu.deleted) { continue }
        $a = SrcToFin ([double]$cu.start); $b = SrcToFin ([double]$cu.end); if ($null -eq $a -and $null -eq $b) { continue }
        if ($null -eq $a) { $a = [Math]::Max($script:T0, $b - ([double]$cu.end - [double]$cu.start)) }; if ($null -eq $b) { $b = [Math]::Min($script:dur, $a + ([double]$cu.end - [double]$cu.start)) }
        $isSel = ($script:sel -and $script:sel.Kind -eq 'cap' -and $script:sel.Index -eq $idx)
        $bd = New-Object Windows.Controls.Border; $bd.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 4); $bd.Width = [Math]::Max(6.0, (TX $b) - (TX $a) - 1); $bd.Height = $TL.CapH - 4
        $bd.Background = Brush $(if ($isSel) { $c.Accent } else { $c.Sec }); $bd.BorderBrush = Brush $(if ($isSel) { $c.Accent } else { $c.SecBorder }); $bd.BorderThickness = New-Object Windows.Thickness 1; $bd.Cursor = 'Hand'; $bd.Tag = $idx; $bd.ToolTip = [string]$cu.text; $bd.ClipToBounds = $true
        $tb = New-Object Windows.Controls.TextBlock; $tb.Text = [string]$cu.text; $tb.FontSize = 11; $tb.Foreground = Brush $(if ($isSel) { $c.AccentText } else { $c.Text }); $tb.Margin = New-Object Windows.Thickness 3, 1, 2, 0; $tb.IsHitTestVisible = $false; $bd.Child = $tb
        $bd.Add_MouseLeftButtonDown({ param($src, $e) $e.Handled = $true; Select-Thing @{ Kind = 'cap'; Index = [int]$src.Tag } })
        [Windows.Controls.Canvas]::SetLeft($bd, (TX $a)); [Windows.Controls.Canvas]::SetTop($bd, $TL.CapY + 2); [void]$cv.Children.Add($bd)
    }
    # the two ends of the clip: drag one to trim it shorter, or back out to bring footage back
    foreach ($hd in @(@('L', (Get-KeptStart)), @('R', (Get-KeptEnd)))) {
        $hb = New-Object Windows.Controls.Border; $hb.Width = 9; $hb.Height = $TL.VidH; $hb.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 3); $hb.Background = Brush $c.Text; $hb.BorderBrush = Brush $c.Top; $hb.BorderThickness = New-Object Windows.Thickness 1; $hb.Cursor = 'SizeWE'; $hb.Tag = $hd[0]
        $hb.ToolTip = if ($hd[0] -eq 'L') { 'Drag right to trim the start. Drag left to start earlier.' } else { 'Drag left to trim the end. Drag right to end later.' }
        $gr = New-Object Windows.Shapes.Rectangle; $gr.Width = 2; $gr.Height = 18; $gr.Fill = Brush $c.Top; $gr.IsHitTestVisible = $false; $gr.HorizontalAlignment = 'Center'; $gr.VerticalAlignment = 'Center'; $hb.Child = $gr
        $hx = if ($hd[0] -eq 'L') { (TX $hd[1]) } else { (TX $hd[1]) - 9 }
        $hb.Add_MouseLeftButtonDown({ param($src, $e) $e.Handled = $true; $script:drag = @{ Kind = 'trim'; Side = [string]$src.Tag; El = $src; StartX = $e.GetPosition((N 'Timeline')).X; Left = [Windows.Controls.Canvas]::GetLeft($src); Moved = $false }; [void](N 'Timeline').CaptureMouse() })
        [Windows.Controls.Canvas]::SetLeft($hb, $hx); [Windows.Controls.Canvas]::SetTop($hb, $TL.VidY); [void]$cv.Children.Add($hb)
    }
    foreach ($pair in @(@(($script:s0 - $script:startS), 'start'), @(($script:endS - $script:e0), 'end'))) { if ($pair[0] -gt 0.01) {
        $lb = New-Object Windows.Controls.Border; $lb.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 7); $lb.Background = Brush $c.Accent; $lb.Padding = New-Object Windows.Thickness 6, 1, 6, 2; $lb.IsHitTestVisible = $false
        $lt = New-Object Windows.Controls.TextBlock; $lt.FontSize = 11; $lt.FontWeight = 'SemiBold'; $lt.Foreground = Brush $c.AccentText; $lt.Text = "+$([Math]::Round($pair[0], 1)) s"; $lb.Child = $lt
        [Windows.Controls.Canvas]::SetLeft($lb, $(if ($pair[1] -eq 'start') { (TX $script:T0) + 4 } else { $w - 58 })); [Windows.Controls.Canvas]::SetTop($lb, $TL.VidY + 14); [void]$cv.Children.Add($lb) } }
    # sections cut out: new ones as red bands (click to select), ones already made as a small red mark where the clip joins
    $ki = 0
    foreach ($cu in $script:cuts) {
        $kidx = $ki; $ki++
        $isSel = ($script:sel -and $script:sel.Kind -eq 'cut' -and $script:sel.Index -eq $kidx)
        $bd = New-Object Windows.Controls.Border; $bd.Cursor = 'Hand'; $bd.Tag = $kidx
        if (Test-NewCut $cu) { continue }      # a new cut is simply gone from the timeline; Undo brings it back
        if ($false) {
            $a = SrcToFin ([double]$cu.from); $b = SrcToFin ([double]$cu.to); if ($null -eq $a) { $a = $script:T0 }; if ($null -eq $b) { $b = $script:dur }
            $bd.Width = [Math]::Max(4.0, (TX $b) - (TX $a)); $bd.Height = $band; $bd.Background = Brush (Tint $c.Bad $(if ($isSel) { 'D9' } else { '99' })); $bd.BorderBrush = Brush $(if ($isSel) { $c.Accent } else { $c.Bad }); $bd.BorderThickness = New-Object Windows.Thickness 1; $bd.ToolTip = 'This part will be cut out. Click to select it.'
            [Windows.Controls.Canvas]::SetLeft($bd, (TX $a)); [Windows.Controls.Canvas]::SetTop($bd, $TL.CapY)
        } else {
            $j = $script:T0 + [double]$cu.from - $script:s0; foreach ($o in $script:baseCuts) { if ([double]$o.to -le [double]$cu.from) { $j -= ([double]$o.to - [double]$o.from) } }
            $bd.Width = 9; $bd.Height = $TL.VidH + 8; $bd.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 3); $bd.Background = Brush $(if ($isSel) { $c.Accent } else { $c.Sub }); $bd.ToolTip = "A section was cut out here ($([Math]::Round([double]$cu.to - [double]$cu.from, 1)) s). Click to select it and put it back."
            [Windows.Controls.Canvas]::SetLeft($bd, (TX $j) - 4); [Windows.Controls.Canvas]::SetTop($bd, $TL.VidY - 4)
        }
        $bd.Add_MouseLeftButtonDown({ param($src, $e) $e.Handled = $true; Select-Thing @{ Kind = 'cut'; Index = [int]$src.Tag } })
        [void]$cv.Children.Add($bd)
    }
    # sounds: drag to move
    $si = 0
    foreach ($sd in $script:sounds) {
        $sidx = $si; $si++
        $f = Get-SoundFin $sd; if ($null -eq $f) { continue }
        $isSel = ($script:sel -and $script:sel.Kind -eq 'sound' -and $script:sel.Index -eq $sidx)
        $bd = New-Object Windows.Controls.Border; $bd.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 5); $bd.Height = $TL.SndH - 4; $bd.Padding = New-Object Windows.Thickness 6, 0, 6, 1; $bd.Background = Brush $(if ($isSel) { $c.Accent } else { $c.SecBorder }); $bd.Cursor = 'SizeWE'; $bd.Tag = $sidx; $bd.ToolTip = 'Drag to move. Click to select.'
        $tb = New-Object Windows.Controls.TextBlock; $tb.Text = [IO.Path]::GetFileNameWithoutExtension([string]$sd.file); $tb.FontSize = 11; $tb.FontWeight = 'SemiBold'; $tb.Foreground = Brush $(if ($isSel) { $c.AccentText } else { $c.Text }); $tb.VerticalAlignment = 'Center'; $tb.IsHitTestVisible = $false; $tb.MaxWidth = 110; $tb.TextTrimming = 'CharacterEllipsis'; $bd.Child = $tb
        $bd.Add_MouseLeftButtonDown({ param($src, $e) $e.Handled = $true; $script:drag = @{ Kind = 'sound'; Index = [int]$src.Tag; El = $src; StartX = $e.GetPosition((N 'Timeline')).X; Left = [Windows.Controls.Canvas]::GetLeft($src); Moved = $false }; [void](N 'Timeline').CaptureMouse() })
        [Windows.Controls.Canvas]::SetLeft($bd, (TX $f)); [Windows.Controls.Canvas]::SetTop($bd, $TL.SndY + 2); [void]$cv.Children.Add($bd)
    }
    # markers: a numbered flag on the ruler with a line down the tracks. Click to write the note, drag to move.
    # The flag is the accent's light tint in every skin, so its number is the stage colour, which is dark in every skin.
    $mi = 0
    foreach ($mk in $script:marks) {
        $midx = $mi; $mi++
        $f = Get-SoundFin $mk; if ($null -eq $f) { continue }
        $isSel = ($script:sel -and $script:sel.Kind -eq 'mark' -and $script:sel.Index -eq $midx)
        $ln = New-Object Windows.Shapes.Rectangle; $ln.Width = 2; $ln.Height = $TL.H - $TL.RulerH; $ln.Fill = Brush $c.Focus; $ln.IsHitTestVisible = $false; [Windows.Controls.Canvas]::SetLeft($ln, (TX $f)); [Windows.Controls.Canvas]::SetTop($ln, $TL.RulerH); [void]$cv.Children.Add($ln)
        $bd = New-Object Windows.Controls.Border; $bd.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 4); $bd.Height = 16; $bd.MinWidth = 18; $bd.Padding = New-Object Windows.Thickness 5, 0, 5, 0; $bd.Background = Brush $(if ($isSel) { $c.Accent } else { $c.Focus }); $bd.Cursor = 'Hand'; $bd.Tag = $midx
        $bd.ToolTip = if (([string]$mk.note).Trim()) { [string]$mk.note } else { 'Marker with no note yet. Click it and type what should change here.' }
        $tb = New-Object Windows.Controls.TextBlock; $tb.Text = "$($midx + 1)"; $tb.FontSize = 11; $tb.FontWeight = 'Bold'; $tb.Foreground = Brush $(if ($isSel) { $c.AccentText } else { $c.Stage }); $tb.IsHitTestVisible = $false; $tb.HorizontalAlignment = 'Center'; $bd.Child = $tb
        $bd.Add_MouseLeftButtonDown({ param($src, $e) $e.Handled = $true; $script:drag = @{ Kind = 'mark'; Index = [int]$src.Tag; El = $src; StartX = $e.GetPosition((N 'Timeline')).X; Left = [Windows.Controls.Canvas]::GetLeft($src); Moved = $false }; [void](N 'Timeline').CaptureMouse() })
        [Windows.Controls.Canvas]::SetLeft($bd, [Math]::Max(0.0, (TX $f) - 8)); [Windows.Controls.Canvas]::SetTop($bd, 0); [void]$cv.Children.Add($bd)
    }
    # playhead
    $script:playLine = New-Object Windows.Controls.Canvas; $script:playLine.Width = 2; $script:playLine.Height = $TL.H; $script:playLine.IsHitTestVisible = $false
    # the text colour with a thin edge in the page colour, so it shows on the lanes and on the pictures, in light and in dark
    $pl0 = New-Object Windows.Shapes.Rectangle; $pl0.Width = 4; $pl0.Height = $TL.H; $pl0.Fill = Brush (Tint $c.Top '99'); [Windows.Controls.Canvas]::SetLeft($pl0, -1); [void]$script:playLine.Children.Add($pl0)
    $pl1 = New-Object Windows.Shapes.Rectangle; $pl1.Width = 2; $pl1.Height = $TL.H; $pl1.Fill = Brush $c.Text; [void]$script:playLine.Children.Add($pl1)
    $knob = New-Object Windows.Shapes.Polygon; $knob.Points = [Windows.Media.PointCollection]::Parse('-6,0 8,0 8,8 1,15 -6,8'); $knob.Fill = Brush $c.Text; $knob.Stroke = Brush $c.Top; $knob.StrokeThickness = 1; [void]$script:playLine.Children.Add($knob)
    [Windows.Controls.Canvas]::SetTop($script:playLine, 0); [Windows.Controls.Canvas]::SetLeft($script:playLine, (TX $script:lastPos)); [void]$cv.Children.Add($script:playLine)
}
function Seek-To([double]$f) { $f = [Math]::Max(0.0, [Math]::Min($script:dur, $f)); try { $media.Position = [TimeSpan]::FromSeconds($f) } catch { Add-SilentError $_ }; $script:lastPos = $f; $script:seekAt = [DateTime]::Now }
$tlCanvas = N 'Timeline'
$tlCanvas.Add_MouseLeftButtonDown({ param($src, $e)
    if (-not $script:clip -or $script:dur -le 0) { return }
    $e.Handled = $true; $script:tlHits = [int]$script:tlHits + 1
    $pt = $e.GetPosition($src); $f = XToFin $pt.X; $script:tlLast = "x=$([int]$pt.X) of $([int](Get-TLWidth)) -> $([Math]::Round($f, 2)) s"
    $script:drag = @{ Kind = 'scrub' }; [void]$src.CaptureMouse(); Seek-To $f; try { (N 'Page').Focusable = $true; [void](N 'Page').Focus() } catch { Add-SilentError $_ }
    if ($pt.Y -ge $TL.VidY - 2 -and $pt.Y -le $TL.VidY + $TL.VidH + 2) { $pc = Get-PieceAt $f; if ($pc) { Select-Thing @{ Kind = 'piece'; A = $pc.A; B = $pc.B } -NoSeek } else { Select-Thing $null -NoSeek } }
})
$tlCanvas.Add_MouseMove({ param($src, $e)
    if (-not $script:drag) { return }
    $x = $e.GetPosition($src).X
    if ($script:drag.Kind -eq 'scrub') { Seek-To (XToFin $x) }
    elseif ($script:drag.Kind -eq 'mark') { if ([Math]::Abs($x - $script:drag.StartX) -gt 3) { $script:drag.Moved = $true }; if ($script:drag.Moved) { [Windows.Controls.Canvas]::SetLeft($script:drag.El, [Math]::Max(0.0, [Math]::Min((Get-TLWidth) - 18, $script:drag.Left + $x - $script:drag.StartX))) } }
    elseif ($script:drag.Kind -eq 'trim') { if ([Math]::Abs($x - $script:drag.StartX) -gt 3) { $script:drag.Moved = $true }; if ($script:drag.Moved) { [Windows.Controls.Canvas]::SetLeft($script:drag.El, [Math]::Max(0.0, [Math]::Min((Get-TLWidth) - 9, $script:drag.Left + $x - $script:drag.StartX))) } }
    elseif ($script:drag.Kind -eq 'sound') { if ([Math]::Abs($x - $script:drag.StartX) -gt 3) { $script:drag.Moved = $true }; if ($script:drag.Moved) { [Windows.Controls.Canvas]::SetLeft($script:drag.El, [Math]::Max(0.0, [Math]::Min((Get-TLWidth) - 10, $script:drag.Left + $x - $script:drag.StartX))) } }
})
$tlCanvas.Add_MouseLeftButtonUp({ param($src, $e)
    $d = $script:drag; $script:drag = $null; try { $src.ReleaseMouseCapture() } catch { Add-SilentError $_ }; $e.Handled = $true
    if (-not $d) { return }
    if ($d.Kind -eq 'sound') {
        if ($d.Moved) { $f = XToFin ([Windows.Controls.Canvas]::GetLeft($d.El)); $sd = $script:sounds[$d.Index]; $script:sounds[$d.Index] = New-SoundAt $f $sd.file ([double]$sd.volume); $script:soundDirty = $true }
        Select-Thing @{ Kind = 'sound'; Index = $d.Index }; Track-Edits
    }
    if ($d.Kind -eq 'mark') {
        if ($d.Moved) { $script:marks[$d.Index] = New-MarkAt (XToFin ([Windows.Controls.Canvas]::GetLeft($d.El) + 8)) ([string]$script:marks[$d.Index].note) }
        Select-Thing @{ Kind = 'mark'; Index = $d.Index }; Track-Edits; Focus-Note
    }
    if ($d.Kind -eq 'trim') {
        if ($d.Moved) { Move-ClipEdge $d.Side (([Windows.Controls.Canvas]::GetLeft($d.El) - $d.Left) * $script:shown / (Get-TLWidth)) } else { Draw-Timeline }
    }
})
$tlCanvas.Add_LostMouseCapture({ if ($script:drag -and $script:drag.Kind -eq 'scrub') { $script:drag = $null } })      # never leave a scrub hanging
$tlCanvas.Add_SizeChanged({ Draw-Timeline })

# ---------- the panel on the right ----------
function Add-PropText([string]$text, [double]$size = 12, [double]$opacity = 0.75) { $tb = New-Object Windows.Controls.TextBlock; $tb.Text = $text; $tb.TextWrapping = 'Wrap'; $tb.FontSize = $size; $tb.Opacity = $opacity; $tb.LineHeight = 17; $tb.Margin = New-Object Windows.Thickness 2, 0, 2, 8; [void](N 'Props').Children.Add($tb); return $tb }
function Add-PropButton([string]$text, [scriptblock]$onClick, [string]$style = 'PillS') { $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource($style); $b.Content = $text; $b.Margin = New-Object Windows.Thickness 0, 0, 0, 6; $b.Add_Click($onClick); [void](N 'Props').Children.Add($b); return $b }
function Show-Props {
    $p = N 'Props'; $p.Children.Clear()
    if ($c.Room) { $v = $(if ($script:clip) { 'Visible' } else { 'Collapsed' }); (N 'PropHead').Visibility = $v; (N 'PropBox').Visibility = $v }      # Control room: with no clip open the box would hold nothing (not a control, not a word), so it is not drawn at all
    if (-not $script:clip) { (N 'PropHead').Text = 'This clip'; if (-not $c.Room) { [void](Add-PropText 'Open a clip from the Library, under Finished, with "Edit clip".') }; return }      # Control room says it once, under the title
    $s = $script:sel
    if ($s -and $s.Kind -eq 'cap' -and $s.Index -lt $script:cues.Count -and -not $script:cues[$s.Index].deleted) {
        $cu = $script:cues[$s.Index]; (N 'PropHead').Text = 'Caption line'
        $f = SrcToFin ([double]$cu.start); [void](Add-PropText $(if ($null -ne $f) { "Shown at $(Fmt $f) in the clip." } else { 'This line is outside the part the clip shows.' }))
        $bd = New-Object Windows.Controls.Border; $bd.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 9); $bd.Background = Brush $c.Field; $bd.BorderBrush = Brush $c.FieldBorder; $bd.BorderThickness = New-Object Windows.Thickness 1; $bd.Margin = New-Object Windows.Thickness 0, 0, 0, 8; $bd.Padding = New-Object Windows.Thickness 8, 6, 8, 6
        $tx = New-Object Windows.Controls.TextBox; $tx.Text = [string]$cu.text; $tx.Background = [Windows.Media.Brushes]::Transparent; $tx.BorderThickness = New-Object Windows.Thickness 0; $tx.Foreground = Brush $c.Text; $tx.CaretBrush = Brush $c.Text; $tx.FontSize = 14; $tx.MaxLength = 120; $tx.TextWrapping = 'Wrap'; $tx.AcceptsReturn = $false; $tx.MinHeight = 44; $tx.Tag = $s.Index
        $tx.Add_TextChanged({ param($src, $e) $k = [int]$src.Tag; if ([string]$script:cues[$k].text -ne [string]$src.Text) { $script:cues[$k].text = [string]$src.Text; $script:capDirty = $true; $script:redrawSoon = $true } })
        $bd.Child = $tx; [void]$p.Children.Add($bd)
        [void](Add-PropText 'Type the words the way they should read. The player still shows the old words until you make the clip again.' 11.5 0.6)
        [void](Add-PropButton 'Delete this line' { $script:cues[$script:sel.Index].deleted = $true; $script:capDirty = $true; $script:sel = $null; Refresh-All } 'RedS')
    } elseif ($s -and $s.Kind -eq 'sound' -and $s.Index -lt $script:sounds.Count) {
        $sd = $script:sounds[$s.Index]; (N 'PropHead').Text = 'Sound'
        $f = Get-SoundFin $sd
        [void](Add-PropText ([IO.Path]::GetFileNameWithoutExtension([string]$sd.file)) 14 1.0)
        [void](Add-PropText $(if ($null -ne $f) { "Plays at $(Fmt $f) in the clip. Drag it along the Sounds track to move it, or nudge it." } else { 'This sound sits outside the part the clip shows, so it will not be heard.' }))
        $row = New-Object Windows.Controls.Border; $row.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 11); $row.Background = Brush $c.Track; $row.Padding = New-Object Windows.Thickness 3; $row.HorizontalAlignment = 'Left'; $row.Margin = New-Object Windows.Thickness 0, 0, 0, 8
        $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'; $picked = $false
        foreach ($opt in @(@('Low', 0.4), @('Normal', 0.8), @('Loud', 1.3))) { $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.FindResource('Seg'); $rb.Content = $opt[0]; $rb.Tag = [double]$opt[1]; $rb.GroupName = 'selvol'
            if (-not $picked -and [Math]::Abs([double]$sd.volume - [double]$opt[1]) -lt 0.21) { $rb.IsChecked = $true; $picked = $true }
            $rb.Add_Click({ param($src, $e) $o = $script:sounds[$script:sel.Index]; $script:sounds[$script:sel.Index] = [pscustomobject]@{ at = $o.at; atClip = $o.atClip; file = $o.file; volume = [double]$src.Tag }; $script:soundDirty = $true })
            [void]$sp.Children.Add($rb) }
        $row.Child = $sp; [void]$p.Children.Add($row)
        $ug = New-Object Windows.Controls.Primitives.UniformGrid; $ug.Rows = 1; $ug.Margin = New-Object Windows.Thickness 0, 0, 0, 6
        foreach ($nd in @(@('0.25 s earlier', -0.25, 0xE72B), @('0.25 s later', 0.25, 0xE72A))) { $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('PillS'); $b.Content = $nd[0]; $b.DataContext = [double]$nd[1]; $b.Tag = [string][char]$nd[2]; $b.Margin = New-Object Windows.Thickness 0, 0, 4, 0
            $b.Add_Click({ param($src, $e) $o = $script:sounds[$script:sel.Index]; $cf = Get-SoundFin $o; if ($null -ne $cf) { $script:sounds[$script:sel.Index] = New-SoundAt ($cf + [double]$src.DataContext) $o.file ([double]$o.volume); $script:soundDirty = $true; Show-Props; Draw-Timeline } }); [void]$ug.Children.Add($b) }
        [void]$p.Children.Add($ug)
        [void](Add-PropButton 'Hear it in the clip' { $cf = Get-SoundFin $script:sounds[$script:sel.Index]; if ($null -ne $cf) { Seek-To ([Math]::Max(0.0, $cf - 1.5)); if (-not $script:playing) { $media.Play(); $script:playing = $true; Set-PlayLook $true } } })
        [void](Add-PropButton 'Remove this sound' { $k = $script:sel.Index; $script:sounds = @(for ($q = 0; $q -lt $script:sounds.Count; $q++) { if ($q -ne $k) { $script:sounds[$q] } }); $script:soundDirty = $true; $script:sel = $null; Refresh-All } 'RedS')
    } elseif ($s -and $s.Kind -eq 'cut' -and $s.Index -lt $script:cuts.Count) {
        $cu = $script:cuts[$s.Index]; (N 'PropHead').Text = 'Cut section'
        $len = [Math]::Round([double]$cu.to - [double]$cu.from, 1)
        if (Test-NewCut $cu) { [void](Add-PropText "$len seconds will be cut out here (the red band). The player already skips it, so press Play from just before it to check the join.") }
        else { [void](Add-PropText "$len seconds were cut out here when the clip was last made. Putting it back shows that part again once the clip is made again.") }
        [void](Add-PropButton 'Put this part back' { $k = $script:sel.Index; $script:cuts = @(for ($q = 0; $q -lt $script:cuts.Count; $q++) { if ($q -ne $k) { $script:cuts[$q] } }); $script:sel = $null; Refresh-All })
    } elseif ($s -and $s.Kind -eq 'mark' -and $s.Index -lt $script:marks.Count) {
        $mk = $script:marks[$s.Index]; (N 'PropHead').Text = "Marker $($s.Index + 1)"
        $f = Get-SoundFin $mk; [void](Add-PropText $(if ($null -ne $f) { "At $(Fmt (ToShown $f)) in the clip. What should the AI change here?" } else { 'This spot is not in the clip right now.' }) 13 1.0)
        $bd = New-Object Windows.Controls.Border; $bd.CornerRadius = New-Object Windows.CornerRadius (Get-ClipRadius $c 9); $bd.Background = Brush $c.Field; $bd.BorderBrush = Brush $c.Focus; $bd.BorderThickness = New-Object Windows.Thickness 1; $bd.Margin = New-Object Windows.Thickness 0, 0, 0, 8; $bd.Padding = New-Object Windows.Thickness 8, 6, 8, 6
        $tx = New-Object Windows.Controls.TextBox; $tx.Text = [string]$mk.note; $tx.Background = [Windows.Media.Brushes]::Transparent; $tx.BorderThickness = New-Object Windows.Thickness 0; $tx.Foreground = Brush $c.Text; $tx.CaretBrush = Brush $c.Text; $tx.FontSize = 14; $tx.MaxLength = 300; $tx.TextWrapping = 'Wrap'; $tx.AcceptsReturn = $false; $tx.MinHeight = 66; $tx.Tag = $s.Index
        $tx.Add_TextChanged({ param($src, $e) $k = [int]$src.Tag; if ($k -lt $script:marks.Count -and [string]$script:marks[$k].note -ne [string]$src.Text) { $o = $script:marks[$k]; $script:marks[$k] = [pscustomobject]@{ at = $o.at; atClip = $o.atClip; note = [string]$src.Text }; Show-AiButton } })
        $tx.Add_LostFocus({ Track-Edits })
        $bd.Child = $tx; [void]$p.Children.Add($bd); $script:focusBox = $tx
        [void](Add-PropText 'For example: "zoom in on my face here", "cut the pause after this", "this caption is wrong, it should say...", "end the clip here".' 11.5 0.6)
        [void](Add-PropButton 'Send markers to the AI' { Start-Ask })
        [void](Add-PropButton 'Remove this marker' { Remove-Selected } 'RedS')
    } elseif ($s -and $s.Kind -eq 'piece') {
        (N 'PropHead').Text = 'Selected piece'
        [void](Add-PropText "$(Fmt (ToShown $s.A)) to $(Fmt (ToShown $s.B))  ($([Math]::Round($s.B - $s.A, 1)) seconds)" 14 1.0)
        [void](Add-PropText 'Press Delete to remove this piece. The rest of the clip closes up over the gap.')
        [void](Add-PropButton 'Delete this piece' { Remove-Selected } 'RedS')
        [void](Add-PropText 'To make a piece: put the playhead where it should begin and press Split, then where it should end and press Split again.' 11.5 0.6)
    } elseif ($s -and ($s.Kind -eq 'trimStart' -or $s.Kind -eq 'trimEnd')) {
        (N 'PropHead').Text = 'Deleted part'
        [void](Add-PropText $(if ($s.Kind -eq 'trimStart') { 'The start of the clip was deleted up to here.' } else { 'The end of the clip was deleted from here.' }))
        [void](Add-PropButton 'Put this part back' { if ($script:sel.Kind -eq 'trimStart') { $script:startS = [Math]::Min($script:startS, $script:s0) } else { $script:endS = [Math]::Max($script:endS, $script:e0) }; $script:sel = $null; Refresh-All })
    } else {
        (N 'PropHead').Text = 'This clip'
        [void](Add-PropText "$($LayoutName[$script:clip.Layout]), $(Fmt $script:dur) long now." 13.5 1.0)
        if (Get-Dirty) { [void](Add-PropText "With your edits it will be about $(Fmt (Get-NewLength)) long. Press `"Make the clip again`" to keep them.") } else { [void](Add-PropText 'No edits yet.') }
        $bits = @()
        if ($script:startS -lt $script:s0 - 0.01) { $bits += "starts $([Math]::Round($script:s0 - $script:startS, 1)) s earlier" } elseif ($script:startS -gt $script:s0 + 0.01) { $bits += "starts $([Math]::Round($script:startS - $script:s0, 1)) s later" }
        if ($script:endS -gt $script:e0 + 0.01) { $bits += "ends $([Math]::Round($script:endS - $script:e0, 1)) s later" } elseif ($script:endS -lt $script:e0 - 0.01) { $bits += "ends $([Math]::Round($script:e0 - $script:endS, 1)) s sooner" }
        $nc = @($script:cuts | Where-Object { Test-NewCut $_ }).Count; if ($nc) { $bits += "$nc section$(if ($nc -ne 1) { 's' }) cut out" }
        $back = @($script:baseCuts | Where-Object { $o = $_; -not @($script:cuts | Where-Object { [Math]::Abs([double]$_.from - [double]$o.from) -lt 0.01 }) }).Count; if ($back) { $bits += "$back cut section$(if ($back -ne 1) { 's' }) put back" }
        if ($script:capDirty) { $bits += 'captions edited' }; if ($script:soundDirty) { $bits += 'sounds changed' }
        if ($bits) { [void](Add-PropText ('Edits: ' + ($bits -join '; ') + '.')) }
        [void](Add-PropText 'To cut a section out: move the playhead to where it begins and press Split, move to where it ends and press Split again, click the piece between them, press Delete.' 11.5 0.6)
        if (-not $script:mapExact) { [void](Add-PropText 'This clip was made before the editor could record how it lines up with its footage, so positions here can be off by a second or two. Make it again once and they are exact.' 11.5 0.6) }
    }
}
function Select-Thing($what, [switch]$NoSeek) {
    $script:sel = $what
    if (-not $NoSeek -and $what -and $what.Kind -eq 'mark' -and $what.Index -lt $script:marks.Count) { $f = Get-SoundFin $script:marks[$what.Index]; if ($null -ne $f) { Seek-To $f } }
    if (-not $NoSeek -and $what -and $what.Kind -eq 'cap') { $f = SrcToFin ([double]$script:cues[$what.Index].start); if ($null -ne $f) { Seek-To ($f + 0.05) } }
    $script:quietList = $true; (N 'CapList').SelectedItem = $null
    if ($what -and $what.Kind -eq 'cap') { foreach ($it in (N 'CapList').Items) { if ([int]$it.Tag -eq $what.Index) { (N 'CapList').SelectedItem = $it; $it.BringIntoView() } } }
    $script:quietList = $false
    Show-Props; Draw-Timeline
}

# ---------- caption list (left) ----------
function Show-Captions {
    $lb = N 'CapList'; $script:quietList = $true; $lb.Items.Clear()
    $shown = 0; $i = 0
    foreach ($cu in $script:cues) {
        $idx = $i; $i++
        if ($cu.deleted) { continue }
        $f = SrcToFin ([double]$cu.start); if ($null -eq $f) { continue }
        $shown++
        $g = New-Object Windows.Controls.Grid; foreach ($wd in 46, 0) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = if ($wd) { New-Object Windows.GridLength $wd } else { New-Object Windows.GridLength 1, 'Star' }; [void]$g.ColumnDefinitions.Add($cd) }
        $t1 = New-Object Windows.Controls.TextBlock; $t1.Text = ('{0}:{1:00}' -f [int][Math]::Floor($f / 60), [int]($f % 60)); $t1.Opacity = 0.6; $t1.FontSize = 11.5
        $t2 = New-Object Windows.Controls.TextBlock; $t2.Text = [string]$cu.text; $t2.TextTrimming = 'CharacterEllipsis'; [Windows.Controls.Grid]::SetColumn($t2, 1)
        [void]$g.Children.Add($t1); [void]$g.Children.Add($t2)
        $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $g; $li.Tag = $idx; [void]$lb.Items.Add($li)
        if ($script:sel -and $script:sel.Kind -eq 'cap' -and $script:sel.Index -eq $idx) { $lb.SelectedItem = $li }
    }
    $script:quietList = $false
    (N 'CapHead').Text = $(if ($c.Room) { "Caption lines [$shown]$(if ($script:capDirty) { ', edited' })" } else { "Caption lines ($shown)$(if ($script:capDirty) { ', edited' })" })
    if ($script:cueJob) { Set-Note 'CapNote' 'E720' 'Listening to the clip for what is said...' } elseif (-not $shown) { Set-Note 'CapNote' 'E7F0' 'No caption lines in this clip.' } else { Set-Note 'CapNote' }
}
(N 'CapList').Add_SelectionChanged({ if ($script:quietList) { return }; $it = (N 'CapList').SelectedItem; if ($it) { Select-Thing @{ Kind = 'cap'; Index = [int]$it.Tag } } })
function Start-Listening {
    if (-not $script:clip) { return }
    $out = Join-Path $tmp ("cues-" + [Guid]::NewGuid().ToString('N') + '.json')
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Get-ClipCues.ps1')`" -Path `"$($script:clip.Src)`" -Out `"$out`""
    $script:cueJob = @{ Proc = $proc; Out = $out; For = $script:clip.Src }
    $script:cues = @(); Show-Captions
}
function Receive-Cues($r) { $script:cues = @(); if ($r) { $script:cues = @($r.cues | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ start = [double]$_.start; end = [double]$_.end; text = [string]$_.text; deleted = $false } }) } }

# ---------- sounds (left) ----------
function Show-Library {
    $lb = N 'Library'; $keep = if ($lb.SelectedItem) { [string]$lb.SelectedItem.Tag } else { $null }; $lb.Items.Clear()
    $files = @(Get-ChildItem $soundDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(mp3|wav|m4a|ogg)$' } | Sort-Object Name)
    foreach ($f in $files) { $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $f.BaseName; $li.Tag = $f.Name; [void]$lb.Items.Add($li); if ($f.Name -eq $keep) { $lb.SelectedItem = $li } }
    if ($lb.Items.Count -and -not $lb.SelectedItem) { $lb.SelectedIndex = 0 }
    if ($files) { Set-Note 'LibraryNote' } else { Set-Note 'LibraryNote' 'E767' 'No sounds yet.' 'Press "Add a file..." to bring in your own.' -Row }
    foreach ($b in 'HearSound', 'PlaceSound') { (N $b).IsEnabled = [bool]$files -and [bool]$script:clip }
}
function Play-Sound([string]$name, [double]$vol = 0.8) { $pl = N 'SoundPlayer'; try { $pl.Stop(); $pl.Volume = [Math]::Min(1.0, [Math]::Max(0.1, 0.6 * $vol / 0.8)); $pl.Source = [Uri](Join-Path $soundDir $name); $pl.Position = [TimeSpan]::Zero; $pl.Play() } catch { Add-SilentError $_ } }
(N 'AddFile').Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog; $dlg.Title = 'Choose a sound'; $dlg.Filter = 'Sound files|*.mp3;*.wav;*.m4a;*.ogg'; $dlg.Multiselect = $true
    if ($dlg.ShowDialog()) { $n = 0; foreach ($f in $dlg.FileNames) { try { Copy-Item -LiteralPath $f -Destination (Join-Path $soundDir ([IO.Path]::GetFileName($f))) -Force; $n++ } catch { Add-SilentError $_ } }; Show-Library; Set-Status "$n sound$(if ($n -ne 1) { 's' }) added to your sounds. They are kept for every clip." }
})
(N 'HearSound').Add_Click({ $it = (N 'Library').SelectedItem; if ($it) { Play-Sound ([string]$it.Tag) } })
(N 'PlaceSound').Add_Click({
    $it = (N 'Library').SelectedItem; if (-not $it -or -not $script:clip) { return }
    $f = [Math]::Round($script:lastPos, 2)
    $script:sounds = @($script:sounds) + (New-SoundAt $f ([string]$it.Tag) 0.8); $script:soundDirty = $true
    Select-Thing @{ Kind = 'sound'; Index = $script:sounds.Count - 1 }; Refresh-All
    Set-Status "Sound added at $(Fmt $f). Press Play from a little before it to hear it against the clip."
})

# ---------- cutting tools ----------
function Refresh-All {
    Update-Gone
    if ($script:clip -and -not $script:playing) { foreach ($g in $script:gone) { if ($script:lastPos -gt $g.A + 0.01 -and $script:lastPos -lt $g.B) { Seek-To $(if ($g.B -ge (Get-BodyEnd) - 0.02) { [Math]::Max(0.0, $g.A - 0.05) } else { $g.B }) } } }      # the playhead never sits in a deleted part
    Track-Edits; Show-AiButton
    Show-Captions; Show-Props; Draw-Timeline; (N 'ApplyButton').IsEnabled = [bool]$script:clip -and -not $script:job -and (Test-Path $script:clip.Src); (N 'ResetButton').IsEnabled = [bool]$script:clip -and (Get-Dirty) }
function Get-PlayheadSrc { $sv = FinToSrc $script:lastPos; if ($null -eq $sv) { Set-Status 'The playhead is in the opening tease, which is a preview of the key moment and cannot be cut or used as a start or end. Move it past the tease.'; return $null }; return $sv }
function Get-SrcAt([double]$f) { $sv = FinToSrc $f; if ($null -eq $sv) { Set-Status 'That is in the opening tease, which is a preview of the key moment and cannot be cut or used as a start or end. Go past the tease.'; return $null }; return $sv }
function Set-StartAt([double]$f) {
    if (-not $script:clip) { return $false }; $sv = Get-SrcAt $f; if ($null -eq $sv) { return $false }
    if ($script:hookShaped -and $sv -gt $script:payoff - 2) { Set-Status 'That is too close to the key moment. A clip with the hook structure needs at least 2 seconds of build-up before it.'; return $false }
    if ($sv -gt $script:endS - 3) { Set-Status 'That would leave under 3 seconds of clip.'; return $false }
    $script:startS = [Math]::Round($sv, 2); $script:sel = $null; Refresh-All; Set-Status 'The clip starts here now. Ctrl+Z undoes it.'; return $true
}
function Set-EndAt([double]$f) {
    if (-not $script:clip) { return $false }; $sv = Get-SrcAt $f; if ($null -eq $sv) { return $false }
    if ($script:hookShaped -and $sv -lt $script:payoff + 1) { Set-Status 'That is before the key moment has landed. End a little later.'; return $false }
    if ($sv -lt $script:startS + 3) { Set-Status 'That would leave under 3 seconds of clip.'; return $false }
    $script:endS = [Math]::Round($sv, 2); $script:sel = $null; Refresh-All; Set-Status 'The clip ends here now. Ctrl+Z undoes it.'; return $true
}
# an end of the clip was dragged by this many seconds (plus = to the right)
function Move-ClipEdge([string]$side, [double]$by) {
    if ([Math]::Abs($by) -lt 0.05) { Draw-Timeline; return }
    if ($side -eq 'L') {
        if ($by -gt 0) { if (-not (Set-StartAt (FromShown ((ToShown (Get-KeptStart)) + $by)))) { Draw-Timeline } }
        else { $script:startS = [Math]::Round([Math]::Max(-60.0, $script:startS + $by), 2); $script:sel = $null; Refresh-All
            Set-Status $(if ($script:startS -lt $script:s0 - 0.01) { "The clip will start $([Math]::Round($script:s0 - $script:startS, 1)) s earlier than it does now. That footage is not in this file yet, so you see it once the clip is made again." } else { 'Start moved earlier.' }) }
    } else {
        if ($by -lt 0) { if (-not (Set-EndAt (FromShown ((ToShown (Get-KeptEnd)) + $by)))) { Draw-Timeline } }
        else { $script:endS = [Math]::Round([Math]::Min($script:srcDur + 60.0, $script:endS + $by), 2); $script:sel = $null; Refresh-All
            Set-Status $(if ($script:endS -gt $script:e0 + 0.01) { "The clip will end $([Math]::Round($script:endS - $script:e0, 1)) s later than it does now. That footage is not in this file yet, so you see it once the clip is made again." } else { 'End moved later.' }) }
    }
}
(N 'StartHere').Add_Click({ [void](Set-StartAt $script:lastPos) })
(N 'EndHere').Add_Click({ [void](Set-EndAt $script:lastPos) })
function Focus-Note { try { [void]$win.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Input, [Action]{ try { if ($script:focusBox) { [void]$script:focusBox.Focus(); $script:focusBox.CaretIndex = $script:focusBox.Text.Length } } catch { Add-SilentError $_ } }) } catch { Add-SilentError $_ } }
function Add-Marker {
    if (-not $script:clip) { return }
    if ($script:playing) { $media.Pause(); $script:playing = $false; Set-PlayLook $false }
    $script:marks = @($script:marks) + (New-MarkAt $script:lastPos '')
    Select-Thing @{ Kind = 'mark'; Index = $script:marks.Count - 1 } -NoSeek; Refresh-All; Focus-Note
    Set-Status 'Marker added. Type what should change at this spot, then press "Send markers to the AI".'
}
# The AI editor gets every marker that has a note. Edits of your own that are not made yet are made first, so it works on the clip you see.
function Start-AskJob {
    if (-not $script:clip -or $script:job -or -not @(Get-MarkNotes).Count) { return }
    $ask = Get-AskText
    try { $media.Stop(); $media.Close(); $media.Source = $null; (N 'SoundPlayer').Stop() } catch { Add-SilentError $_ }; $script:playing = $false; Set-PlayLook $false
    $res = Join-Path $tmp ("mark-" + [Guid]::NewGuid().ToString('N') + '.json'); $askFile = "$res.ask.txt"; [IO.File]::WriteAllText($askFile, $ask, $utf8)
    $cmd = "& '$((Join-Path $PSScriptRoot 'Change-Clip.ps1') -replace "'", "''")' -File '$($script:clip.File.FullName -replace "'", "''")' -ResultFile '$res' -Ask ([IO.File]::ReadAllText('$askFile'))"
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"$cmd`""
    $script:job = @{ Proc = $proc; Result = $res; Edits = $askFile; Undo = $false; Ask = $true; File = $script:clip.File.FullName }
    foreach ($b in 'ApplyButton', 'UndoButton', 'ResetButton', 'AiButton') { (N $b).IsEnabled = $false }
    Set-Note 'MediaNote' 'E99A' 'The AI editor is reading your markers and changing the clip...'
    Set-Status 'The AI editor is reading your markers and changing the clip. This takes a few minutes; longer while you are streaming.'
}
function Start-Ask {
    if (-not $script:clip -or $script:job) { return }
    Track-Edits
    if (-not @(Get-MarkNotes).Count) { Set-Status 'Put a marker on the timeline and type what should change there first.'; return }
    if (Get-Dirty) { $script:pendingAsk = $true; Start-Make; if ($script:job) { Set-Status 'Making your own edits first, then the AI editor does the markers. A few minutes in all.' } else { $script:pendingAsk = $false } }
    else { Start-AskJob }
}
(N 'MarkButton').Add_Click({ Add-Marker }); (N 'AiButton').Add_Click({ Start-Ask })
(N 'UndoEdit').Add_Click({ Step-Undo }); (N 'RedoEdit').Add_Click({ Step-Undo -Redo })
(N 'StartEarlier').Add_Click({ if (-not $script:clip -or $script:startS -le -60) { return }; $script:startS = [Math]::Round($script:startS - 2, 2); $script:sel = $null; Refresh-All
    Set-Status $(if ($script:startS -lt 0) { "The clip will start $([Math]::Round($script:s0 - $script:startS, 1)) s earlier. $([int][Math]::Ceiling(-$script:startS)) s of that has to come from the full recording; if the recording is gone, it starts as early as the found clip allows." } elseif ($script:startS -lt $script:s0) { "The clip will start $([Math]::Round($script:s0 - $script:startS, 1)) s earlier than it does now. That footage is not in the clip yet, so you will see it once the clip is made again." } else { 'Start moved 2 s earlier.' }) })
(N 'EndLater').Add_Click({ if (-not $script:clip -or $script:endS -ge $script:srcDur + 60) { return }; $script:endS = [Math]::Round($script:endS + 2, 2); $script:sel = $null; Refresh-All
    Set-Status $(if ($script:endS -gt $script:srcDur) { "The clip will end $([Math]::Round($script:endS - $script:e0, 1)) s later. $([int][Math]::Ceiling($script:endS - $script:srcDur)) s of that has to come from the full recording; if the recording is gone, it ends where the found clip ends." } elseif ($script:endS -gt $script:e0) { "The clip will end $([Math]::Round($script:endS - $script:e0, 1)) s later than it does now. That footage is not in the clip yet, so you will see it once the clip is made again." } else { 'End moved 2 s later.' }) })
function Step-Playhead([double]$by) { if (-not $script:clip) { return }; if ($script:playing) { $media.Pause(); $script:playing = $false; Set-PlayLook $false }; Seek-To ($script:lastPos + $by) }
(N 'ToStart').Add_Click({ Step-Playhead (-99999) }); (N 'StepBack').Add_Click({ Step-Playhead (-0.2) }); (N 'StepFwd').Add_Click({ Step-Playhead 0.2 })
(N 'SplitButton').Add_Click({ Split-AtPlayhead })
(N 'DeleteButton').Add_Click({ Remove-Selected })
# keys, the way a video editor has them: Ctrl+B splits, Delete deletes, Space plays
(N 'Page').Add_PreviewKeyDown({ param($src, $e)
    if ($e.OriginalSource -is [Windows.Controls.Primitives.TextBoxBase]) { return }
    $ctrl = [bool]([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control); $shift = [bool]([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift)
    if ($ctrl -and $e.Key -eq 'B') { $e.Handled = $true; Split-AtPlayhead }
    elseif ($ctrl -and ($e.Key -eq 'Y' -or ($e.Key -eq 'Z' -and $shift))) { $e.Handled = $true; Step-Undo -Redo }
    elseif ($ctrl -and $e.Key -eq 'Z') { $e.Handled = $true; Step-Undo }
    elseif (-not $ctrl -and $e.Key -eq 'M') { $e.Handled = $true; Add-Marker }
    elseif ($e.Key -eq 'Delete' -or $e.Key -eq 'Back') { $e.Handled = $true; Remove-Selected }
    elseif ($e.Key -eq 'Left' -or $e.Key -eq 'Right') { $e.Handled = $true; $stepBy = if ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift) { 1.0 } else { 0.2 }; Step-Playhead $(if ($e.Key -eq 'Left') { -$stepBy } else { $stepBy }) }
    elseif ($e.Key -eq 'Home') { $e.Handled = $true; Step-Playhead (-99999) }
    elseif ($e.Key -eq 'Space') { $e.Handled = $true; (N 'PlayButton').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
})
(N 'ResetButton').Add_Click({ if ($script:clip) { $f = $script:clip.File.FullName; Open-Clip $f; Set-Status 'Your edits on this page were dropped. The clip itself was not changed.' } })

# ---------- open a clip ----------
function Open-Clip([string]$file) {
    $script:clip = $null; $script:cues = @(); $script:sounds = @(); $script:capDirty = $false; $script:soundDirty = $false; $script:sel = $null; $script:cutMark = $null; $script:baseCuts = @(); $script:cuts = @(); $script:strip = $null; $script:lastPos = 0.0; $script:splits = @(); $script:undo = @(); $script:redo = @(); $script:editKey = $null; $script:gone = @(); $script:shown = 0.1; $script:marks = @(); $script:focusBox = $null
    try { $media.Stop(); $media.Close(); $media.Source = $null } catch { Add-SilentError $_ }; $script:playing = $false; Set-PlayLook $false; (N 'NowText').Text = ''
    $ok = $file -and (Test-Path -LiteralPath $file)
    $m = if ($ok) { [regex]::Match([IO.Path]::GetFileNameWithoutExtension($file), '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$') } else { $null }
    $tools = 'MarkButton', 'UndoEdit', 'RedoEdit', 'ApplyButton', 'UndoButton', 'ResetButton', 'PlayButton', 'ToStart', 'StepBack', 'StepFwd', 'StartHere', 'EndHere', 'SplitButton', 'DeleteButton', 'StartEarlier', 'EndLater', 'PlaceSound', 'HearSound'
    if (-not $ok -or -not $m.Success) {
        (N 'TitleText').Text = 'Clip editor'; (N 'KindText').Text = 'Open a clip from the Library, under Finished, with "Edit clip".'; Set-Note 'MediaNote' 'E714' 'No clip is open.'
        foreach ($b in $tools) { (N $b).IsEnabled = $false }; $script:dur = 0.0; (N 'ToolHint').Text = ''
        Show-Captions; Show-Library; Show-Props; Draw-Timeline; return
    }
    $made = Get-Item -LiteralPath $file; $base = $m.Groups['base'].Value; $layout = $m.Groups['layout'].Value; $dir = Split-Path $made.DirectoryName; $src = Join-Path $dir "$base.mp4"
    $meta = Read-Meta $dir $base
    $script:clip = [pscustomobject]@{ File = $made; Base = $base; Layout = $layout; Dir = $dir; Src = $src; Meta = $meta }
    (N 'TitleText').Text = if ($meta -and $meta.title) { [string]$meta.title } else { $base }
    (N 'KindText').Text = "$($LayoutName[$layout]). You are editing the finished clip. Trims and cuts preview straight away; the clip itself changes when you press `"Make the clip again`"."
    foreach ($b in $tools) { (N $b).IsEnabled = $true }
    $pv = $null; if ($meta) { $pv = $meta."prev_$layout"; if (-not $pv -or [string]$pv.file -ne $made.Name) { $pv = $meta.prev } }
    (N 'UndoButton').IsEnabled = [bool]($pv -and ([string]$pv.file -eq $made.Name) -and (Test-Path (Join-Path (Join-Path $made.DirectoryName 'Previous') $made.Name)))
    $script:dur = Get-Seconds $made.FullName; $srcOk = Test-Path $src; $script:srcDur = if ($srcOk) { Get-Seconds $src } else { $script:dur }
    $script:payoff = if ($meta -and $null -ne $meta.payoff) { [double]$meta.payoff } else { [Math]::Min(30.0, $script:srcDur / 2) }
    $mixFormats = @(); if ($meta -and $meta.mixFormats) { $mixFormats = @($meta.mixFormats | ForEach-Object { [string]$_ }) }
    $script:hookShaped = ($layout -eq 'hook') -or (@('mix', 'alt') -contains $layout -and $mixFormats -contains 'hook')
    $mp = if ($meta) { $meta."map_$layout" } else { $null }
    if ($mp -and $null -ne $mp.s0) {
        $script:s0 = [double]$mp.s0; $script:e0 = [double]$mp.e; $script:T0 = [double]$mp.T0; $script:mapExact = $true
        $script:baseCuts = @($mp.cuts | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from } | ForEach-Object { [pscustomobject]@{ from = [double]$_.from; to = [double]$_.to } } | Sort-Object from)
    } elseif ($script:hookShaped) {
        # made before the line-up was recorded: work out a close guess
        $script:mapExact = $false; $wasted = if ($meta -and [string]$meta.ending -eq 'wasted') { 2.8 } else { 0.0 }
        $script:T0 = [Math]::Min(2.2, [Math]::Max(0.0, $script:payoff - 1.0)); if ($meta -and $meta.hookTease -eq $false) { $script:T0 = 0.0 }
        $payAt = $null; $pm = [regex]::Match([string]$(if ($layout -eq 'hook') { $meta.structure } else { '' }), 'payoff at 0:(\d+)'); if ($pm.Success) { $payAt = [double]$pm.Groups[1].Value }
        $bridge = if ($meta -and $meta.bridgeSeconds) { [double]$meta.bridgeSeconds } else { 14.0 }
        $script:s0 = [Math]::Max(0.0, $(if ($null -ne $payAt) { $script:payoff - ($payAt - $script:T0) } else { $script:payoff - $bridge })); $script:e0 = [Math]::Min($script:srcDur, $script:s0 + ($script:dur - $script:T0 - $wasted))
    } else { $script:mapExact = $true; $script:T0 = 0.0; $script:s0 = 0.0; $script:e0 = [Math]::Min($script:srcDur, $script:dur - $(if ($meta -and [string]$meta.ending -eq 'wasted') { 2.8 } else { 0.0 })) }
    $script:startS = $script:s0; $script:endS = $script:e0; $script:cuts = @($script:baseCuts | ForEach-Object { [pscustomobject]@{ from = [double]$_.from; to = [double]$_.to } })
    if ($meta -and $meta.sounds) { $script:sounds = @($meta.sounds | ForEach-Object { $_ } | Where-Object { $_ -and ($null -ne $_.at -or $null -ne $_.atClip) } | ForEach-Object { [pscustomobject]@{ at = $(if ($null -ne $_.at) { [double]$_.at } else { $null }); atClip = $(if ($null -ne $_.atClip) { [double]$_.atClip } else { $null }); file = [string]$_.file; volume = [double]$_.volume } }) }
    # a strip of pictures for the video track
    try { $stripFile = Join-Path (Join-Path $tmp 'strips') ("{0}-{1}.jpg" -f ($made.BaseName -replace '[^\w\- ]', '_'), $made.LastWriteTimeUtc.Ticks)
          if (-not (Test-Path $stripFile) -and $script:dur -gt 1) { [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-i', $made.FullName, '-vf', "fps=$((30.0 / $script:dur).ToString('0.####', $inv)),scale=-2:64,tile=30x1", '-frames:v', '1', '-update', '1', '-q:v', '5', $stripFile) 'Normal') }
          if (Test-Path $stripFile) { $bmp = New-Object Windows.Media.Imaging.BitmapImage; $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.UriSource = [Uri]$stripFile; $bmp.EndInit(); $script:strip = $bmp } } catch { Add-SilentError $_ }
    Set-Note 'MediaNote'
    $media.Source = [Uri]$made.FullName; $media.Play(); $media.Pause()
    if (-not $srcOk) { Set-Status 'The found clip this was made from is gone, so it can be watched here but not made again.' } else { Set-Status '' }
    (N 'ToolHint').Text = 'Click the timeline to move.  Drag an end of the clip to trim.  Ctrl+B split,  Del delete,  Ctrl+Z undo,  M marker,  Space play.'
    Show-Library; if ($srcOk) { Start-Listening }; Refresh-All
}

# ---------- make again / undo ----------
function Start-Make([switch]$UndoIt) {
    if (-not $script:clip -or $script:job) { return }
    if (-not $UndoIt -and -not (Get-Dirty)) { Set-Status 'There are no edits to make yet.'; return }
    try { $media.Stop(); $media.Close(); $media.Source = $null; (N 'SoundPlayer').Stop() } catch { Add-SilentError $_ }; $script:playing = $false; Set-PlayLook $false
    $res = Join-Path $tmp ("edit-" + [Guid]::NewGuid().ToString('N') + '.json'); $ef = "$res.edits.json"
    $argList = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Change-Clip.ps1')`" -File `"$($script:clip.File.FullName)`" -ResultFile `"$res`""
    if ($UndoIt) { $argList += ' -Undo' }
    else {
        $edits = [ordered]@{}
        if ($script:capDirty) { $edits.captionCues = @($script:cues | Where-Object { -not $_.deleted -and ([string]$_.text).Trim() } | ForEach-Object { [pscustomobject]@{ start = [double]$_.start; end = [double]$_.end; text = ([string]$_.text).Trim() } }) }
        if ($script:soundDirty) { $edits.sounds = @($script:sounds | ForEach-Object { if ($null -ne $_.atClip) { [pscustomobject]@{ atClip = [double]$_.atClip; file = [string]$_.file; volume = [double]$_.volume } } else { [pscustomobject]@{ at = [double]$_.at; file = [string]$_.file; volume = [double]$_.volume } } }) }
        $edits.cuts = @($script:cuts | Sort-Object { [double]$_.from } | ForEach-Object { [pscustomobject]@{ from = [double]$_.from; to = [double]$_.to } })
        [IO.File]::WriteAllText($ef, (ConvertTo-Json $edits -Depth 5), $utf8)
        $argList += " -Remake -EditsFile `"$ef`""
        if ([Math]::Abs($script:startS - $script:s0) -gt 0.01) { $argList += " -StartSecond $($script:startS.ToString('0.00', $inv))" }
        if ([Math]::Abs($script:endS - $script:e0) -gt 0.01) { $argList += " -EndSecond $($script:endS.ToString('0.00', $inv))" }
    }
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList $argList
    $script:job = @{ Proc = $proc; Result = $res; Edits = $ef; Undo = [bool]$UndoIt; File = $script:clip.File.FullName }
    foreach ($b in 'ApplyButton', 'UndoButton', 'ResetButton') { (N $b).IsEnabled = $false }
    Set-Note 'MediaNote' 'E895' $(if ($UndoIt) { 'Going back to the earlier version...' } else { 'Making the clip again with your edits...' })
    Set-Status $(if ($UndoIt) { 'Going back to the earlier version...' } else { 'Making the clip again. This takes a minute or two; longer while you are streaming.' })
}
(N 'ApplyButton').Add_Click({ Start-Make })
(N 'UndoButton').Add_Click({ Start-Make -UndoIt })
(N 'BackButton').Add_Click({
    try { $media.Pause(); (N 'SoundPlayer').Stop() } catch { Add-SilentError $_ }
    if ($script:clip) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-select.txt'), $script:clip.File.FullName) } catch { Add-SilentError $_ } }
    try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'library') } catch { Add-SilentError $_ }
    if (-not $Embedded) { $win.Close() }
})

# ---------- player ----------
$media.Add_MediaOpened({ Set-Note 'MediaNote' })
$media.Add_MediaFailed({ param($src, $e) Set-Note 'MediaNote' 'E7BA' "This video can't be played here." ([string]$e.ErrorException.Message) })
$media.Add_MediaEnded({ $media.Pause(); $script:playing = $false; Set-PlayLook $false })
(N 'PlayButton').Add_Click({
    if (-not $media.Source) { return }
    if ($script:playing) { $media.Pause(); $script:playing = $false; Set-PlayLook $false }
    else { if ($script:lastPos -ge $script:dur - 0.3 -or ($script:endS -lt $script:e0 - 0.01 -and $script:lastPos -ge (Get-KeptEnd) - 0.15)) { Seek-To 0 }; $media.Play(); $script:playing = $true; Set-PlayLook $true }
})

$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(80)
$timer.Add_Tick({
    if ($script:drag -and $script:drag.Kind -eq 'scrub' -and [Windows.Input.Mouse]::LeftButton -ne 'Pressed') { $script:drag = $null }
    if ($media.Source -and $script:dur -gt 0 -and -not ($script:drag -and $script:drag.Kind -eq 'scrub')) {
        $pos = $script:lastPos; try { $pos = $media.Position.TotalSeconds } catch { Add-SilentError $_ }
        if (-not $script:playing -and ([DateTime]::Now - $script:seekAt).TotalMilliseconds -lt 700 -and [Math]::Abs($pos - $script:lastPos) -gt 0.15) { $pos = $script:lastPos }      # the player has not caught up with a click yet: the playhead stays where you put it
        if ($script:playing) {
            # preview: skip what the edits remove, and play added sounds as the playhead passes them
            $sv = FinToSrc $pos; $jump = $null
            if ($null -ne $sv) {
                if ($script:startS -gt $script:s0 + 0.01 -and $sv -lt $script:startS - 0.02) { $jump = SrcToFin $script:startS }
                foreach ($cu in $script:cuts) { if ((Test-NewCut $cu) -and $sv -ge [double]$cu.from -and $sv -lt [double]$cu.to - 0.02) { $jf = SrcToFin ([double]$cu.to); $jump = if ($null -ne $jf) { $jf } else { $script:dur } } }
                if ($script:endS -lt $script:e0 - 0.01 -and $sv -ge $script:endS) { $media.Pause(); $script:playing = $false; Set-PlayLook $false }
            }
            if ($null -ne $jump -and $jump -gt $pos + 0.03) { Seek-To $jump; $pos = $jump }
            elseif ($pos -gt $script:lastPos -and $pos - $script:lastPos -lt 0.6) { foreach ($sd in $script:sounds) { $f = Get-SoundFin $sd; if ($null -ne $f -and $f -gt $script:lastPos -and $f -le $pos) { Play-Sound ([string]$sd.file) ([double]$sd.volume) } } }
        }
        $script:lastPos = $pos
        $now = ''; $sv2 = FinToSrc $pos; if ($null -ne $sv2) { foreach ($cu in $script:cues) { if (-not $cu.deleted -and $sv2 -ge [double]$cu.start -and $sv2 -le [double]$cu.end) { $now = [string]$cu.text; break } } }
        (N 'NowText').Text = if ($now) { "Caption: $now" } else { '' }
    }
    if ($script:dur -gt 0) { (N 'TimeText').Text = "$(Fmt (ToShown $script:lastPos)) / $(Fmt $script:shown)"; if ($script:playLine) { [Windows.Controls.Canvas]::SetLeft($script:playLine, [Math]::Max(0.0, [Math]::Min((Get-TLWidth) - 2, (TX $script:lastPos)))) } }
    if ($script:redrawSoon) { $script:redrawSoon = $false; Track-Edits; Show-Captions; Draw-Timeline; (N 'ResetButton').IsEnabled = $true }
    if ($script:cueJob -and $script:cueJob.Proc.HasExited) {
        $cj = $script:cueJob; $script:cueJob = $null; $r = $null
        try { $r = Get-Content $cj.Out -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $cj.Out -Force -ErrorAction SilentlyContinue
        if ($script:clip -and $script:clip.Src -eq $cj.For) { Receive-Cues $r; $script:editKey = $null; Refresh-All }
    }
    if ($script:job -and $script:job.Proc.HasExited) {
        $jb = $script:job; $script:job = $null; $r = $null
        try { $r = Get-Content $jb.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
        Remove-Item $jb.Result, $jb.Edits -Force -ErrorAction SilentlyContinue
        $show = if ($r -and $r.file) { [string]$r.file } else { $jb.File }
        # markers stay until the AI editor has done them
        $keepMarks = @($script:marks); $wasAsk = [bool]$jb.Ask; $chain = [bool]$script:pendingAsk; $script:pendingAsk = $false
        Open-Clip $show
        if (-not ($wasAsk -and $r -and $r.ok)) { $script:marks = $keepMarks; $script:editKey = $null; Refresh-All }
        Set-Status $(if (-not $r) { 'It did not finish. The reason is in the activity log on the Home tab.' } elseif ($r.ok -and $jb.Undo) { 'Back to the earlier version.' } elseif ($r.ok) { "Done: the player shows the new version. $([string]$r.summary)" } else { [string]$r.summary })
        if ($r -and $r.ok) { Write-Log "$([IO.Path]::GetFileName($show)): $(if ($jb.Undo) { 'undone from the editor' } elseif ($wasAsk) { 'changed by the AI editor from markers' } else { 'made again from the editor' })" }
        if ($chain -and -not $wasAsk -and $r -and $r.ok) { Start-AskJob }
    }
})

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page {
        $want = $null; $wf = Join-Path $env:TEMP 'clipstudio-edit.txt'
        if (Test-Path $wf) { try { $want = ([IO.File]::ReadAllText($wf)).Trim() } catch { Add-SilentError $_ }; Remove-Item $wf -Force -ErrorAction SilentlyContinue }
        $timer.Start()
        if ($want) { Open-Clip $want } elseif (-not $script:clip) { Open-Clip '' }
        else { Show-Library; if (-not $media.Source -and (Test-Path -LiteralPath $script:clip.File.FullName)) { try { $media.Source = [Uri]$script:clip.File.FullName; $media.Play(); $media.Pause(); $script:lastPos = 0.0 } catch { Add-SilentError $_ } } }      # back on the tab: load the clip again, edits kept
    }
    # Leaving the tab lets go of the clip file, so the Library can change or undo it. Edits not yet made stay on this page.
    function Leave-Page { try { $media.Stop(); $media.Close(); $media.Source = $null; $script:playing = $false; Set-PlayLook $false; (N 'SoundPlayer').Stop(); (N 'SoundPlayer').Close() } catch { Add-SilentError $_ } }
    function Close-Page { $timer.Stop(); try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ } }
    return
}
Open-Clip $File
if ($c.Room) { try { [void](Set-RoomPage $win.Content $c) } catch { Add-SilentError $_ } }      # Control room: the page-level pass (Theme.ps1), the same as on every page of the window
if ($Preview) {
    if ($script:cueJob) { [void]$script:cueJob.Proc.WaitForExit(180000); $r = $null; try { $r = Get-Content $script:cueJob.Out -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $script:cueJob.Out -Force -ErrorAction SilentlyContinue; $script:cueJob = $null; Receive-Cues $r }
    if ($env:CLIP_EDITOR_SELFTEST -and $script:clip) {      # works the tools the way a person would, and prints what they did
        "clip $(Fmt $script:dur); tease $($script:T0); shows source $($script:s0) to $($script:e0)"
        $script:lastPos = 8.0; Split-AtPlayhead; $script:lastPos = 11.0; Split-AtPlayhead
        "pieces after two splits: $((Get-Pieces | ForEach-Object { "$($_.A)-$($_.B)" }) -join ', ')"
        $pc = Get-PieceAt 9.5; $script:sel = @{ Kind = 'piece'; A = $pc.A; B = $pc.B }; Remove-Selected; "after deleting the middle piece: $((N 'StatusText').Text)"
        $script:lastPos = 4.0; (N 'StartHere').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))); "after Delete left at 4.0: $((N 'StatusText').Text)"
        "cuts: $($script:cuts | ConvertTo-Json -Compress); start $($script:startS); end $($script:endS); new length $([Math]::Round((Get-NewLength), 2)); pieces now: $((Get-Pieces | ForEach-Object { "$([Math]::Round($_.A, 2))-$([Math]::Round($_.B, 2))" }) -join ', ')"
        [IO.File]::WriteAllText($env:CLIP_EDITOR_SELFTEST, (ConvertTo-Json ([ordered]@{ cuts = @($script:cuts); start = $script:startS; end = $script:endS; length = (Get-NewLength) }) -Depth 4))
    }
    if ($env:CLIP_EDITOR_MARKTEST -and $script:clip) {
        $script:marks = @((New-MarkAt ($script:dur * 0.35) 'zoom in on the game here'), (New-MarkAt ($script:dur * 0.7) 'cut the two seconds after this'), (New-MarkAt 1.0 ''))
        $script:sel = @{ Kind = 'mark'; Index = 0 }; [IO.File]::WriteAllText($env:CLIP_EDITOR_MARKTEST, (Get-AskText)); Show-AiButton; "AI button: $((N 'AiButton').Content)"
        $script:editKey = $null; Track-Edits; $script:marks = @($script:marks | Select-Object -First 2); Track-Edits; Step-Undo; "after removing one marker and Undo: $($script:marks.Count) markers"; $script:sel = @{ Kind = 'mark'; Index = 0 }
    }
    if ($env:CLIP_EDITOR_DEMO -and $script:clip) {      # a picture with some edits on it, for checking the layout
        $span = $script:e0 - $script:s0; $script:startS = $script:s0 + 1.5; $script:cuts = @($script:cuts) + [pscustomobject]@{ from = [Math]::Round($script:s0 + $span * 0.42, 2); to = [Math]::Round($script:s0 + $span * 0.42 + 2.5, 2) }
        $script:sounds = @($script:sounds) + [pscustomobject]@{ at = [Math]::Round($script:s0 + $span * 0.7, 2); atClip = $null; file = 'example sound.mp3'; volume = 0.8 }; $script:soundDirty = $true
        $script:splits = @([Math]::Round($script:dur * 0.62, 2), [Math]::Round($script:dur * 0.74, 2)); $script:lastPos = $script:dur * 0.74; $script:sel = @{ Kind = 'piece'; A = $script:splits[0]; B = $script:splits[1] }
    }
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout(); Refresh-All; $root.UpdateLayout()
    if ($env:CLIPSTUDIO_ROOM_FACTS -and $c.Room) { try { [IO.File]::WriteAllLines($env:CLIPSTUDIO_ROOM_FACTS, @(@(Get-RoomFacts $root $c) + "propbox $((N 'PropBox').Visibility) children $((N 'Props').Children.Count)")) } catch { Add-SilentError $_ } }      # the tests read what the drawn page claims (Theme.ps1 Get-RoomFacts)
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    try { $media.Close() } catch { Add-SilentError $_ }
    return
}
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase] -and -not $script:drag -and $e.GetPosition((N 'Timeline')).Y -lt 0) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
if ($env:CLIP_EDITOR_LIVETEST) {
    # A real window worked with the real mouse pointer for a few seconds: checks clicking, dragging, split, delete, undo and trimming.
    # Every click first checks that this window is what is under the pointer, so nothing else can be clicked by mistake.
    Add-Type -Namespace ClipEd -Name Real -MemberDefinition @"
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern bool GetCursorPos(out System.Drawing.Point p);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, System.UIntPtr e);
[DllImport("user32.dll")] public static extern System.IntPtr WindowFromPoint(System.Drawing.Point p);
[DllImport("user32.dll")] public static extern System.IntPtr GetAncestor(System.IntPtr h, uint f);
"@ -ReferencedAssemblies System.Drawing -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.Drawing
    $win.WindowStartupLocation = 'Manual'; $win.Left = 20; $win.Top = 10; $win.Topmost = $true
    $script:lt = @{ Step = 0; Wait = 0; Log = @(); Down = $false; Stop = $false }
    $script:ltHome = New-Object Drawing.Point; [void][ClipEd.Real]::GetCursorPos([ref]$script:ltHome)
    function Move-Real([double]$tx, [double]$ty) {
        $sp = (N 'Timeline').PointToScreen((New-Object Windows.Point $tx, $ty)); [void][ClipEd.Real]::SetCursorPos([int]$sp.X, [int]$sp.Y)
        $hwnd = (New-Object Windows.Interop.WindowInteropHelper $win).Handle; $under = [ClipEd.Real]::GetAncestor([ClipEd.Real]::WindowFromPoint((New-Object Drawing.Point ([int]$sp.X), ([int]$sp.Y))), 2)
        if ($under -ne $hwnd) { $script:lt.Stop = $true; return $false }; return $true
    }
    function Press-Real { if (-not $script:lt.Stop) { [ClipEd.Real]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); $script:lt.Down = $true } }
    function Lift-Real { if ($script:lt.Down) { [ClipEd.Real]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero); $script:lt.Down = $false } }
    function End-LiveTest { Lift-Real; [void][ClipEd.Real]::SetCursorPos($script:ltHome.X, $script:ltHome.Y); [IO.File]::WriteAllLines($env:CLIP_EDITOR_LIVETEST, [string[]]$script:lt.Log); $ltTimer.Stop(); $win.Close() }
    function Get-PieceText { return ((Get-Pieces | ForEach-Object { "$([Math]::Round((ToShown $_.A), 1))-$([Math]::Round((ToShown $_.B), 1))" }) -join ', ') }
    $ltTimer = New-Object Windows.Threading.DispatcherTimer; $ltTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $ltTimer.Add_Tick({
        $L = $script:lt; $w = Get-TLWidth; $vy = $TL.VidY + 30
        if ($L.Stop) { $L.Log += 'STOPPED: another window was under the pointer, so nothing more was clicked.'; End-LiveTest; return }
        switch ($L.Step) {
            0 { if (-not $script:cueJob -or $L.Wait -gt 150) { $L.Log += "opened: $(Fmt $script:dur) long, timeline $([int]$w) px wide"; $L.Step = 1 } else { $L.Wait++ } }
            1 { if (Move-Real ($w * 0.5) 6) { Press-Real }; $L.Step = 2 }
            2 { Lift-Real; $L.Step = 3 }
            3 { $L.Log += "   detail: handler saw $($script:tlLast); lastPos $([Math]::Round($script:lastPos, 2)); player says $([Math]::Round($media.Position.TotalSeconds, 2)); playing $($script:playing); ms since seek $([int]([DateTime]::Now - $script:seekAt).TotalMilliseconds)"
                $L.Log += "click on the ruler at the middle -> playhead at $([Math]::Round((ToShown $script:lastPos), 2)) s (middle is $([Math]::Round($script:shown / 2, 2)) s); clicks the timeline got: $([int]$script:tlHits)"
                if (Move-Real ($w * 0.2) 6) { Press-Real }; $L.Step = 4 }
            4 { [void](Move-Real ($w * 0.3) 6); $L.Step = 5 }
            5 { [void](Move-Real ($w * 0.4) 6); $L.Step = 6 }
            6 { Lift-Real; $L.Step = 7 }
            7 { $L.Log += "press at 20%, drag to 40%, let go -> playhead at $([Math]::Round((ToShown $script:lastPos), 2)) s (40% is $([Math]::Round($script:shown * 0.4, 2)) s); still dragging: $([bool]$script:drag)"
                if (Move-Real ($w * 0.5) $vy) { Press-Real }; $L.Step = 8 }
            8 { Lift-Real; $L.Step = 9 }
            9 { Split-AtPlayhead; $L.Log += "click at 50% then Split -> pieces: $(Get-PieceText)"; if (Move-Real ($w * 0.7) $vy) { Press-Real }; $L.Step = 10 }
            10 { Lift-Real; $L.Step = 11 }
            11 { Split-AtPlayhead; $L.Log += "click at 70% then Split -> pieces: $(Get-PieceText)"; if (Move-Real ($w * 0.6) $vy) { Press-Real }; $L.Step = 12 }
            12 { Lift-Real; $L.Step = 13 }
            13 { $L.Log += "click the piece at 60% -> selected: $(if ($script:sel) { "$($script:sel.Kind) $([Math]::Round((ToShown $script:sel.A), 1))-$([Math]::Round((ToShown $script:sel.B), 1))" } else { 'nothing' })"
                 $L.Before = $script:shown; Remove-Selected; Update-Gone
                 $L.Log += "Delete -> length $(Fmt $L.Before) became $(Fmt $script:shown); pieces: $(Get-PieceText); message: $((N 'StatusText').Text)"
                 Step-Undo; $L.Log += "Undo -> length $(Fmt $script:shown); pieces: $(Get-PieceText)"
                 Step-Undo -Redo; $L.Log += "Redo -> length $(Fmt $script:shown)"; $L.Before = $script:shown
                 if (Move-Real ($w - 4) $vy) { Press-Real }; $L.Step = 14 }
            14 { [void](Move-Real ($w * 0.93) $vy); $L.Step = 15 }
            15 { [void](Move-Real ($w * 0.88) $vy); $L.Step = 16 }
            16 { Lift-Real; $L.Step = 17 }
            17 { $L.Log += "drag the right end of the clip in to 88% -> length $(Fmt $L.Before) became $(Fmt $script:shown) (about $(Fmt ($L.Before * 0.88)) expected); message: $((N 'StatusText').Text)"
                 $L.Log += "what would be made: start $($script:startS), end $($script:endS), cuts $(ConvertTo-Json @($script:cuts | Where-Object { Test-NewCut $_ }) -Compress), length $([Math]::Round((Get-NewLength), 2)) s"
                 End-LiveTest }
        }
    })
    $win.Add_Loaded({ $timer.Start(); $ltTimer.Start() })
    [void]$win.ShowDialog(); return
}
$win.Add_Loaded({ $timer.Start() })
[void]$win.ShowDialog()

