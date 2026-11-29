# Preview: the monitor (round G3 of the Control room rebuild, 11-28). The page the app opens on when there is a finished clip to look at.
#   the monitor    the picked clip big at its true 9:16 (never stretched or cropped), a blurred dimmed copy of its picture filling the sides, a red PREVIEW tally, "CLIP n OF m" and
#                  whether he has heard it, a running timecode, and a lower third: where it sits in the recording, its headline, and its real numbers from the record
#   the inspector  THIS CLIP: checks passed and length, the clip's checks by their own names, the ONE main button (play, Space), previous and next (Left and Right)
#   the timeline   a ruler, the song and his talk as blocks, the clip's sound, a red playhead that follows playback and can be clicked or dragged, and his Resolve notes as markers
# Every number and label is read from the clip's record or measured off the finished file (Preview-Model.ps1 says where each comes from); what the record lacks is left out, or said plainly.
# Nothing here calls an AI, starts a job or writes to a record. Playing a clip marks it watched, as playing it in the Library does (Set-ClipSeen).
# Loaded by Clip-Home.ps1 as a page (-Embedded): sets $script:PageContent and offers Enter-Page, Leave-Page, Close-Page.
# To draw a picture of it:  Clip-Home.ps1 -Preview x.png -Page preview   ($env:CLIP_PREVIEW_CLIP = 2 picks the second clip, $env:CLIP_PREVIEW_AT = 12.3 parks the playhead there)
# ASCII-only source; glyphs are character codes.
param([switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Theme.ps1')
. (Join-Path $PSScriptRoot 'Clip-Record.ps1')
. (Join-Path $PSScriptRoot 'Preview-Model.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$inv = [Globalization.CultureInfo]::InvariantCulture
$c = Get-ClipTheme; $brushes = New-Object Windows.Media.BrushConverter
$dot = [string][char]0xB7
$sep = $(if ($c.Room) { ',' } else { " $dot" })      # Control room: a comma between the parts of a line, not a middle dot (the AI-tells audit, ruling 6)
$script:drawing = [bool]$env:CLIPSTUDIO_PREVIEW_DRAW      # a picture is being drawn (Clip-Home.ps1 -Preview): no video is opened, a decoded frame stands in for it

# The colours are the theme's. Control room: gold for the song (and, alone, the main button), the tally's red, a grey for his talk. The older looks use their own accent in the same places.
$tally = $(if ($c.Tally) { [string]$c.Tally } else { [string]$c.Bad })
$songBg = [string]$c.Accent; $songFg = [string]$c.AccentText
$youBg = $(if ($c.SegOn) { [string]$c.SegOn } else { [string]$c.Track }); $youFg = [string]$c.Text
$markGood = $(if ($c.Room) { [string]$c.Good } else { [string]$c.Sub })      # the pass mark and the markers are green in Control room only (the older looks keep their calm greys)
$monoFont = [string]$c.FontMono; $dispFont = [string]$c.FontDisplay

# Layout, in pixels. The page is 1340 wide: the monitor 880, a 20 px gap, the inspector 440; the monitor is 560 tall, so the 9:16 picture in it is exactly 315 x 560.
$PicW = 315; $PicH = 560; $TlW = 1292; $TlX0 = 24
$titleSize = $(if ($c.Room) { 52 } else { 38 })      # the condensed face of Control room is narrow; the other looks' faces need a smaller size to fit the same line
$lowerLeft = 150      # the open side menu lies over the first 137 px of the monitor, so the tally and the lower third start clear of it

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Preview" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Page" Width="1340" Height="790" Focusable="True" FocusVisualStyle="{x:Null}">
    <Grid.RowDefinitions><RowDefinition Height="560"/><RowDefinition Height="230"/></Grid.RowDefinitions>
    <Grid.ColumnDefinitions><ColumnDefinition Width="880"/><ColumnDefinition Width="20"/><ColumnDefinition Width="440"/></Grid.ColumnDefinitions>

    <!-- THE MONITOR -->
    <Grid x:Name="Monitor" Grid.Row="0" Grid.Column="0" Width="880" Height="560" ClipToBounds="True" Background="$($c.Stage)">
      <Image x:Name="PvBlur" Stretch="UniformToFill" Opacity="0.5" IsHitTestVisible="False"><Image.Effect><BlurEffect Radius="40" RenderingBias="Performance"/></Image.Effect></Image>
      <Border x:Name="PvPicture" Width="$PicW" Height="$PicH" HorizontalAlignment="Center" VerticalAlignment="Center" Background="#FF000000">
        <Grid>
          <Image x:Name="PvPoster" Stretch="Uniform"/>
          <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" ScrubbingEnabled="True" Stretch="Uniform" Volume="0.6"/>
        </Grid>
      </Border>
      <Grid Margin="16,14,16,0" VerticalAlignment="Top" IsHitTestVisible="False">
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="$($lowerLeft - 16),0,0,0">
          <Border x:Name="PvTally" Background="$tally" Padding="9,3,9,3" VerticalAlignment="Center"><TextBlock Text="PREVIEW" FontFamily="$monoFont" FontSize="12" FontWeight="Bold" Foreground="#FFFFFFFF"/></Border>
          <TextBlock x:Name="PvWhich" Text="" FontFamily="$monoFont" FontSize="12" Foreground="$($c.Text)" Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <TextBlock x:Name="PvTimecode" Text="00:00:00:00" FontFamily="$monoFont" FontSize="26" Foreground="$($c.Text)" HorizontalAlignment="Right" VerticalAlignment="Center"/>
      </Grid>
      <Border x:Name="PvLower" Background="#73000000" Padding="12,8,14,10" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="$lowerLeft,0,0,22" MaxWidth="640" IsHitTestVisible="False">
        <StackPanel>
          <TextBlock x:Name="PvWhere" Text="" FontFamily="$monoFont" FontSize="12" Foreground="$(if ($c.Room) { $c.Sub } else { $songBg })" Margin="0,0,0,2"/>
          <TextBlock x:Name="PvTitle" Text="" FontFamily="$dispFont" FontSize="$titleSize" FontWeight="Bold" Foreground="$($c.Text)" TextWrapping="Wrap" MaxHeight="$([int]($titleSize * 2.1))" TextTrimming="CharacterEllipsis"/>
          <TextBlock x:Name="PvNumbers" Text="" FontSize="19" Foreground="$($c.Text)" TextWrapping="Wrap" Margin="0,2,0,0"/>
        </StackPanel>
      </Border>
      <TextBlock x:Name="PvEmpty" Text="" FontSize="16" Foreground="$($c.Sub)" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
    </Grid>
    <Rectangle Grid.Row="0" Grid.Column="1" Width="1" HorizontalAlignment="Center" Fill="$($c.Hair)"/>

    <!-- THE INSPECTOR -->
    <StackPanel Grid.Row="0" Grid.Column="2" Margin="0,2,0,0">
      <TextBlock Text="$(if ($c.Room) { 'This clip' } else { 'THIS CLIP' })" Style="{StaticResource Head}" Margin="0,0,0,10"/>
      <Grid Height="92">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <StackPanel x:Name="PvChecksFigBox" Grid.Column="0">
          <TextBlock x:Name="PvChecksFig" Text="" FontFamily="$dispFont" FontSize="58" FontWeight="Bold" Foreground="$($c.Text)" Height="64"/>
          <TextBlock Text="$(if ($c.Room) { 'Checks pass' } else { 'CHECKS PASS' })" Style="{StaticResource Sub}" Margin="2,2,0,0"/>
        </StackPanel>
        <StackPanel Grid.Column="2">
          <TextBlock x:Name="PvLenFig" Text="" FontFamily="$dispFont" FontSize="58" FontWeight="Bold" Foreground="$($c.Text)" Height="64"/>
          <TextBlock Text="$(if ($c.Room) { 'Length' } else { 'LENGTH' })" Style="{StaticResource Sub}" Margin="2,2,0,0"/>
        </StackPanel>
      </Grid>
      <TextBlock Text="$(if ($c.Room) { 'Checks' } else { 'CHECKS' })" Style="{StaticResource Head}" Margin="0,16,0,6"/>
      <ScrollViewer x:Name="PvChecksScroll" Height="236" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
        <StackPanel x:Name="PvChecks"/>
      </ScrollViewer>
      <Button x:Name="PvPlay" Style="{StaticResource Blue}" Height="56" Margin="0,12,0,0" Focusable="False" ToolTip="Play or pause this clip (Space).">
        <Grid Width="372"><TextBlock x:Name="PvPlayText" Text="PLAY CLIP" FontSize="22" FontWeight="Bold" HorizontalAlignment="Left" VerticalAlignment="Center"/><TextBlock Text="SPACE" FontSize="22" FontWeight="Bold" HorizontalAlignment="Right" VerticalAlignment="Center"/></Grid>
      </Button>
      <Grid Margin="0,8,0,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="8"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <Button x:Name="PvPrev" Grid.Column="0" Tag="&#xE76B;" Style="{StaticResource Pill}" Height="36" Content="Previous" FontSize="13" Focusable="False" ToolTip="The clip before this one (Left key)."/>
        <Button x:Name="PvNext" Grid.Column="2" Tag="&#xE76C;" Style="{StaticResource Pill}" Height="36" Content="Next" FontSize="13" Focusable="False" ToolTip="The next clip (Right key)."/>
      </Grid>
    </StackPanel>

    <!-- THE TIMELINE -->
    <Rectangle Grid.Row="1" Grid.ColumnSpan="3" Height="1" VerticalAlignment="Top" Fill="$($c.Hair)"/>
    <Canvas x:Name="PvTimeline" Grid.Row="1" Grid.ColumnSpan="3" Width="1340" Height="230" Background="Transparent" ClipToBounds="True" Margin="0,1,0,0"/>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
$page = $win.Content; $win.Content = $null
$script:PageContent = $page
$media = N 'Media'; $cv = N 'PvTimeline'

$script:rows = @(); $script:idx = -1; $script:cur = $null; $script:playing = $false; $script:drag = $false; $script:at = 0.0; $script:lastShown = -1.0
$script:playhead = $null; $script:head = $null

function Write-PvLog([string]$m) { try { Add-Content -Path (Join-Path $PSScriptRoot 'ClipHotkeys.log') -Value ("{0}  [preview] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function New-PvText([string]$text, [double]$size, [string]$fg, [string]$family = '', [string]$weight = 'Normal') {
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $text; $t.FontSize = $size; $t.Foreground = $brushes.ConvertFromString($fg); $t.FontWeight = $weight
    if ($family) { $t.FontFamily = New-Object Windows.Media.FontFamily $family }
    return $t
}
function New-PvBrush([string]$hex, [double]$opacity = 1.0) { $b = $brushes.ConvertFromString($hex).Clone(); $b.Opacity = $opacity; return $b }
function Load-PvImage([string]$file) {
    if (-not $file -or -not (Test-Path -LiteralPath $file)) { return $null }
    try { $bmp = New-Object Windows.Media.Imaging.BitmapImage; $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.CreateOptions = 'IgnoreImageCache'; $bmp.UriSource = [Uri]$file; $bmp.EndInit(); $bmp.Freeze(); return $bmp } catch { Add-SilentError $_; return $null }
}

# ---------- the timeline ----------
function Set-PvPlayhead([double]$t) {
    $len = 0.0; if ($script:cur -and $null -ne $script:cur.Length) { $len = [double]$script:cur.Length }
    if (-not $script:playhead) { return }
    $x = $TlX0 + (ConvertTo-PreviewX $t $TlW $len)
    [Windows.Controls.Canvas]::SetLeft($script:playhead, $x - 1); [Windows.Controls.Canvas]::SetLeft($script:head, $x - 6)
    $fps = 0.0; if ($script:cur -and $null -ne $script:cur.Fps) { $fps = [double]$script:cur.Fps }
    (N 'PvTimecode').Text = Format-PreviewTimecode $t $fps
}
function Build-PvTimeline($m) {
    $cv.Children.Clear(); $script:playhead = $null; $script:head = $null
    if (-not $m -or $null -eq $m.Length -or [double]$m.Length -le 0) {
        $t = New-PvText $(if ($m) { 'Length unknown: the clip could not be measured.' } else { '' }) 13 ([string]$c.Sub); [Windows.Controls.Canvas]::SetLeft($t, $TlX0); [Windows.Controls.Canvas]::SetTop($t, 20); [void]$cv.Children.Add($t); return
    }
    $len = [double]$m.Length
    # the ruler: 0 to the clip's length
    foreach ($tk in @(Get-PreviewRulerTicks $len $TlW)) {
        $tb = New-PvText $tk.Label 11 ([string]$c.Sub) $monoFont; $tb.Tag = 'tick'
        if ($tk.T -ge $len - 0.0001) { $tb.Width = 60; $tb.TextAlignment = 'Right'; [Windows.Controls.Canvas]::SetLeft($tb, $TlX0 + $tk.X - 60) } else { [Windows.Controls.Canvas]::SetLeft($tb, $TlX0 + $tk.X) }
        [Windows.Controls.Canvas]::SetTop($tb, 10); [void]$cv.Children.Add($tb)
    }
    # the lane: song stretches in the accent, his talk in grey
    $laneTop = 36; $laneH = 50
    foreach ($r in @(Get-PreviewBlockRects $m.Blocks $len $TlW)) {
        $b = New-Object Windows.Controls.Border; $b.Width = $r.Width; $b.Height = $laneH; $b.ClipToBounds = $true; $b.Tag = $r.Kind
        $song = ($r.Kind -eq 'song'); $b.Background = $brushes.ConvertFromString($(if ($song) { $songBg } else { $youBg }))
        $lbT = [string]$r.Label; if ($c.Room) { $lbT = $(if ($r.Kind -eq 'song') { $(if ([string]$r.Part) { 'Song: ' + ([string]$r.Part).ToLower() } else { 'Song' }) } elseif ($lbT -ceq 'YOU') { 'You' } else { $lbT }) }      # the song part from the model's Part, not taken out of the label
        $lb = New-PvText $lbT 11 $(if ($song) { $songFg } else { $youFg }) $monoFont; $lb.Margin = New-Object Windows.Thickness 10, 0, 6, 0; $lb.VerticalAlignment = 'Center'; $b.Child = $lb
        [Windows.Controls.Canvas]::SetLeft($b, $TlX0 + $r.X); [Windows.Controls.Canvas]::SetTop($b, $laneTop); [void]$cv.Children.Add($b)
    }
    if (-not @($m.Blocks).Count) { $t = New-PvText 'No song and talk blocks on record for this clip.' 12 ([string]$c.Sub); $t.Tag = 'noblocks'; [Windows.Controls.Canvas]::SetLeft($t, $TlX0); [Windows.Controls.Canvas]::SetTop($t, $laneTop + 16); [void]$cv.Children.Add($t) }
    # the clip's sound, gold under song and grey under talk
    $peaks = Get-PreviewPeaks $m.File; $waveH = 100.0; $waveMid = 160.0
    $song = New-PvBrush $songBg 0.62; $grey = New-PvBrush ([string]$c.Faint) 0.7; $song.Freeze(); $grey.Freeze()
    foreach ($bar in @(Get-PreviewWaveBars $peaks $len $TlW $waveH $m.Blocks 4.0)) {
        $r = New-Object Windows.Shapes.Rectangle; $r.Width = 3; $r.Height = $bar.H; $r.Fill = $(if ($bar.Kind -eq 'song') { $song } else { $grey }); $r.Tag = 'wave'
        [Windows.Controls.Canvas]::SetLeft($r, $TlX0 + $bar.X); [Windows.Controls.Canvas]::SetTop($r, $waveMid - $bar.H / 2); [void]$cv.Children.Add($r)
    }
    if ($null -eq $peaks) { $t = New-PvText 'The clip''s sound could not be read.' 12 ([string]$c.Sub); [Windows.Controls.Canvas]::SetLeft($t, $TlX0); [Windows.Controls.Canvas]::SetTop($t, 150); [void]$cv.Children.Add($t) }
    elseif (-not @($peaks).Count) { $t = New-PvText 'This clip has no sound.' 12 ([string]$c.Sub); [Windows.Controls.Canvas]::SetLeft($t, $TlX0); [Windows.Controls.Canvas]::SetTop($t, 150); [void]$cv.Children.Add($t) }
    # his Resolve notes, one small marker each, the note in its tooltip
    foreach ($mk in @($m.Markers)) {
        $d = New-Object Windows.Shapes.Rectangle; $d.Width = 10; $d.Height = 10; $d.Fill = $brushes.ConvertFromString($markGood); $d.Tag = 'marker'; $d.ToolTip = [string]$mk.Text
        $d.RenderTransformOrigin = New-Object Windows.Point 0.5, 0.5; $d.RenderTransform = New-Object Windows.Media.RotateTransform 45
        [Windows.Controls.Canvas]::SetLeft($d, $TlX0 + (ConvertTo-PreviewX ([double]$mk.T) $TlW $len) - 5); [Windows.Controls.Canvas]::SetTop($d, $laneTop - 7); [void]$cv.Children.Add($d)
    }
    # the playhead, last so it lies over everything
    $ph = New-Object Windows.Shapes.Rectangle; $ph.Width = 2; $ph.Height = 214; $ph.Fill = $brushes.ConvertFromString($tally); $ph.IsHitTestVisible = $false; $ph.Tag = 'playhead'
    $hd = New-Object Windows.Shapes.Polygon; $pts = New-Object Windows.Media.PointCollection; foreach ($pp in @(@(0, 0), @(12, 0), @(6, 9))) { $pts.Add([Windows.Point]::new([double]$pp[0], [double]$pp[1])) }; $hd.Points = $pts; $hd.Fill = $brushes.ConvertFromString($tally); $hd.IsHitTestVisible = $false; $hd.Tag = 'playhead-top'
    [Windows.Controls.Canvas]::SetTop($ph, 8); [Windows.Controls.Canvas]::SetTop($hd, 4); [void]$cv.Children.Add($ph); [void]$cv.Children.Add($hd)
    $script:playhead = $ph; $script:head = $hd
}

# ---------- the inspector ----------
function Build-PvChecks($m) {
    $sp = N 'PvChecks'; $sp.Children.Clear()
    if (-not $m -or -not @($m.Checks).Count) {
        $t = New-PvText 'No checks on record for this clip.' 14 ([string]$c.Sub); $t.Margin = New-Object Windows.Thickness 0, 6, 0, 0; $t.Tag = 'nochecks'; [void]$sp.Children.Add($t); return
    }
    foreach ($ck in @($m.Checks)) {
        $row = New-Object Windows.Controls.Grid; $row.Height = 34; $row.Tag = 'check'
        $c0 = New-Object Windows.Controls.ColumnDefinition; $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::Auto; $row.ColumnDefinitions.Add($c0); $row.ColumnDefinitions.Add($c1)
        $nm = New-PvText $(if ($ck.Name) { $ck.Name } else { 'A check with no name' }) 14 ([string]$c.Text); $nm.VerticalAlignment = 'Center'; $nm.TextTrimming = 'CharacterEllipsis'; $nm.Tag = 'name'
        [void]$row.Children.Add($nm)
        if ($ck.Result -eq 'pass') {
            $mk = New-PvText ([string][char]0xE73E) 14 $markGood 'Segoe Fluent Icons, Segoe MDL2 Assets'; $mk.Tag = 'pass'
        } else {
            $word = $(if ($ck.Result -eq 'fail') { 'failed' } elseif ($ck.Result) { $ck.Result } else { 'not on record' })
            $mk = New-PvText $word 13 ([string]$c.Text) '' 'SemiBold'; $mk.Tag = 'state'; $row.ToolTip = (@($ck.Value, $ck.Said) | Where-Object { $_ }) -join "`n"
        }
        $mk.VerticalAlignment = 'Center'; $mk.Margin = New-Object Windows.Thickness 12, 0, 6, 0; [Windows.Controls.Grid]::SetColumn($mk, 1); [void]$row.Children.Add($mk)
        $line = New-Object Windows.Controls.Border; [Windows.Controls.Grid]::SetColumnSpan($line, 2); $line.Height = 1; $line.VerticalAlignment = 'Bottom'; $line.Background = $brushes.ConvertFromString([string]$c.Hair); [void]$row.Children.Add($line)
        [void]$sp.Children.Add($row)
    }
}
function Set-PvPlayLook { (N 'PvPlayText').Text = $(if ($script:playing) { 'PAUSE CLIP' } else { 'PLAY CLIP' }) }
function Set-PvWhich {
    $n = @($script:rows).Count
    if (-not $script:cur -or $script:idx -lt 0) { (N 'PvWhich').Text = ''; return }
    (N 'PvWhich').Text = $(if ($c.Room) { "Clip $($script:idx + 1) of $n$sep " + $(if ($script:cur.Seen) { 'heard' } else { 'not heard yet' }) } else { "CLIP $($script:idx + 1) OF $n $dot " + $(if ($script:cur.Seen) { 'HEARD' } else { 'NOT YET HEARD' }) })
}

# ---------- showing one clip ----------
function Show-PvClip([int]$i) {
    try { $media.Stop() } catch { Add-SilentError $_ }
    $script:playing = $false; Set-PvPlayLook
    $n = @($script:rows).Count
    if ($i -lt 0 -or $i -ge $n) { Show-PvNone; return }
    $script:idx = $i; $row = $script:rows[$i]; $f = $row.File
    $facts = Get-PreviewFacts $f; $m = Get-PreviewModel $f $facts ([bool]$row.Seen); $script:cur = $m
    (N 'PvEmpty').Visibility = 'Collapsed'; (N 'PvPicture').Visibility = 'Visible'; (N 'PvLower').Visibility = 'Visible'
    Set-PvWhich
    # the lower third: where it sits in the recording, its headline, its real numbers
    if ($c.Room) {
        $whereT = @($(if ($m.RecClock) { "$($m.RecClock) in the recording" }), $(if (-not $m.Title) { 'no headline yet' }) | Where-Object { $_ }) -join "$sep "
        if ($whereT) { $whereT = $whereT.Substring(0, 1).ToUpper() + $whereT.Substring(1) }
        (N 'PvWhere').Text = $whereT; (N 'PvWhere').Visibility = $(if ($whereT) { 'Visible' } else { 'Collapsed' })
        $shown = $(if ($m.Title) { $m.Title } elseif ($m.Shown) { $m.Shown } else { '' })
        (N 'PvTitle').Text = $shown.ToUpper(); (N 'PvTitle').ToolTip = $(if ($m.Title) { $m.Title } elseif ($shown) { "$shown (no headline is written for this clip)" } else { $null })
    } else {
    (N 'PvWhere').Text = $(if ($m.RecClock) { "$($m.RecClock) IN THE RECORDING" } else { '' }); (N 'PvWhere').Visibility = $(if ($m.RecClock) { 'Visible' } else { 'Collapsed' })
    (N 'PvTitle').Text = $(if ($m.Title) { $m.Title.ToUpper() } else { 'NO HEADLINE YET' }); (N 'PvTitle').ToolTip = $(if ($m.Title) { $m.Title } else { $null })
    }
    $parts = @(); if ($m.Opening) { $parts += $m.Opening }; if ($null -ne $m.SongPct) { $parts += "$($m.SongPct)% song" }
    if ($null -ne $m.Length) { $secs = [int][Math]::Round([double]$m.Length); $parts += "$secs second$(if ($secs -ne 1) { 's' })" }
    (N 'PvNumbers').Text = ($parts -join "$sep "); (N 'PvNumbers').Visibility = $(if ($parts.Count) { 'Visible' } else { 'Collapsed' })
    # the inspector
    (N 'PvChecksFig').Text = $(if ($m.ChecksTotal -gt 0) { "$($m.ChecksPassed)/$($m.ChecksTotal)" } else { '' }); (N 'PvChecksFigBox').Visibility = $(if ($m.ChecksTotal -gt 0) { 'Visible' } else { 'Collapsed' })
    (N 'PvLenFig').Text = $(if ($null -ne $m.Length) { Format-PreviewLength ([double]$m.Length) } else { '' })
    Build-PvChecks $m
    (N 'PvPlay').IsEnabled = $true; (N 'PvPrev').IsEnabled = ($i -gt 0); (N 'PvNext').IsEnabled = ($i -lt $n - 1)
    # the picture: one real decoded frame (under the video, and blurred at the sides); a picture being drawn parks the playhead where CLIP_PREVIEW_AT says
    $script:at = 0.0; if ($script:drawing -and $env:CLIP_PREVIEW_AT) { $d = 0.0; if ([double]::TryParse($env:CLIP_PREVIEW_AT, [Globalization.NumberStyles]::Float, $inv, [ref]$d)) { $script:at = $d } }
    $pt = $(if ($script:at -gt 0) { $script:at } else { 0.5 }); if ($null -ne $m.Length -and $pt -gt [double]$m.Length - 0.1) { $pt = [Math]::Max(0.0, [double]$m.Length / 2) }
    $img = Load-PvImage (Get-PreviewPoster $f $pt); (N 'PvPoster').Source = $img; (N 'PvBlur').Source = $img
    Build-PvTimeline $m; Set-PvPlayhead $script:at
    if (-not $script:drawing) { try { $media.Source = [Uri]$f.FullName; $media.Play(); $media.Pause() } catch { Add-SilentError $_ } }
}
function Show-PvNone {
    $script:idx = -1; $script:cur = $null
    (N 'PvEmpty').Text = 'No finished clips to preview yet. A clip you make on Found clips shows up here.'; (N 'PvEmpty').Visibility = 'Visible'; (N 'PvPicture').Visibility = 'Collapsed'; (N 'PvLower').Visibility = 'Collapsed'
    (N 'PvWhich').Text = ''; (N 'PvChecksFig').Text = ''; (N 'PvChecksFigBox').Visibility = 'Collapsed'; (N 'PvLenFig').Text = ''; (N 'PvPoster').Source = $null; (N 'PvBlur').Source = $null
    Build-PvChecks $null; Build-PvTimeline $null; (N 'PvTimecode').Text = Format-PreviewTimecode 0 0
    foreach ($b in 'PvPlay', 'PvPrev', 'PvNext') { (N $b).IsEnabled = $false }
    try { $media.Source = $null } catch { Add-SilentError $_ }
}
function Update-PvRows {
    $keep = $null; if ($script:cur) { $keep = $script:cur.File.FullName }
    $script:rows = @(Get-PreviewClipFiles); $i = 0
    if ($keep) { for ($k = 0; $k -lt $script:rows.Count; $k++) { if ($script:rows[$k].File.FullName -eq $keep) { $i = $k; break } } }
    elseif ($env:CLIP_PREVIEW_CLIP) { $d = 0; if ([int]::TryParse($env:CLIP_PREVIEW_CLIP, [ref]$d) -and $d -ge 1) { $i = [Math]::Min($d, $script:rows.Count) - 1 } }
    Show-PvClip $i
}

# ---------- behaviour ----------
function Set-PvPosition([double]$t) {
    if ($script:cur -and $null -ne $script:cur.Length) { $t = [Math]::Max(0.0, [Math]::Min($t, [double]$script:cur.Length)) }
    $script:at = $t
    if (-not $script:drawing -and $media.Source) { try { $media.Position = [TimeSpan]::FromSeconds($t) } catch { Add-SilentError $_ } }
    Set-PvPlayhead $t
}
function Switch-PvPlay {
    if (-not $script:cur) { return }
    if ($script:playing) { try { $media.Pause() } catch { Add-SilentError $_ }; $script:playing = $false }
    else {
        if ($media.NaturalDuration.HasTimeSpan -and $media.Position -ge $media.NaturalDuration.TimeSpan - [TimeSpan]::FromMilliseconds(300)) { $media.Position = [TimeSpan]::Zero }
        try { $media.Play(); $script:playing = $true } catch { Add-SilentError $_ }
        if (-not $script:cur.Seen -and -not $script:drawing) { try { Set-ClipSeen $script:cur.File; $script:cur.Seen = $true; $script:rows[$script:idx].Seen = $true; Set-PvWhich } catch { Add-SilentError $_ } }
    }
    Set-PvPlayLook
}
$media.Add_MediaFailed({ param($s, $e) Write-PvLog "this clip cannot be played here: $($e.ErrorException.Message)"; (N 'PvNumbers').Text = 'This video cannot be played here. Use Show file in the Library instead.' })
$media.Add_MediaEnded({ try { $media.Pause() } catch { Add-SilentError $_ }; $script:playing = $false; Set-PvPlayLook })
(N 'PvPlay').Add_Click({ Switch-PvPlay })
(N 'PvPrev').Add_Click({ if ($script:idx -gt 0) { Show-PvClip ($script:idx - 1) } })
(N 'PvNext').Add_Click({ if ($script:idx -ge 0 -and $script:idx -lt @($script:rows).Count - 1) { Show-PvClip ($script:idx + 1) } })
$page.Add_PreviewKeyDown({ param($s, $e)
    switch ([string]$e.Key) {
        'Space' { $e.Handled = $true; Switch-PvPlay }
        'Left' { $e.Handled = $true; if ($script:idx -gt 0) { Show-PvClip ($script:idx - 1) } }
        'Right' { $e.Handled = $true; if ($script:idx -ge 0 -and $script:idx -lt @($script:rows).Count - 1) { Show-PvClip ($script:idx + 1) } }
    }
})
# the timeline: a click or a drag anywhere on it seeks
function Move-PvSeek($e) {
    if (-not $script:cur -or $null -eq $script:cur.Length) { return }
    $x = $e.GetPosition($cv).X - $TlX0; Set-PvPosition (ConvertTo-PreviewSeekTime $x $TlW ([double]$script:cur.Length))
}
$cv.Add_MouseLeftButtonDown({ param($s, $e) if (-not $script:cur) { return }; $script:drag = $true; [void]$cv.CaptureMouse(); Move-PvSeek $e; try { $page.Focus() | Out-Null } catch { Add-SilentError $_ } })
$cv.Add_MouseMove({ param($s, $e) if ($script:drag -and $e.LeftButton -eq 'Pressed') { Move-PvSeek $e } })
$cv.Add_MouseLeftButtonUp({ param($s, $e) if ($script:drag) { Move-PvSeek $e; $script:drag = $false; $cv.ReleaseMouseCapture() } })
# the playhead follows the video
$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(50)
$timer.Add_Tick({
    if ($script:drawing -or $script:drag -or -not $script:cur -or -not $media.Source) { return }
    $t = $media.Position.TotalSeconds; if ($t -ne $script:lastShown) { $script:lastShown = $t; $script:at = $t; Set-PvPlayhead $t }
})

if ($Embedded) {
    function Enter-Page { Update-PvRows; $timer.Start(); try { $page.Focus() | Out-Null } catch { Add-SilentError $_ } }
    # Leaving the page lets go of the video file, so another page can make or replace the clip.
    function Leave-Page { $timer.Stop(); try { $media.Stop(); $media.Close(); $media.Source = $null; $script:playing = $false; Set-PvPlayLook } catch { Add-SilentError $_ } }
    function Close-Page { $timer.Stop(); try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ } }
    return
}
# On its own, in a window of its own.
Update-PvRows
$win.Content = $page
$win.Add_Loaded({ $timer.Start(); try { $page.Focus() | Out-Null } catch { Add-SilentError $_ } }); $win.Add_Closed({ $timer.Stop(); try { $media.Close() } catch { Add-SilentError $_ } })
[void]$win.ShowDialog()
