# The Library: one row for every clip record across every recording, at any stage, newest change first.
# The Finished view shows finished videos with their watch-and-post actions; this page shows the whole life of each clip:
# which stage it is at, when it last changed, how it did once posted. The stage is read from the clip's record, never worked out here.
#   - the numbers (likes, saves, shares, views) are read on each row and typed in the inspector for the picked clip, saved with
#     Save numbers (or Enter); empty is allowed, and a wrong one is refused with the reason, on the page
#   - a clip that has been made plays on this page, with nothing else opened
# Loaded by Clip-Home.ps1 as a page (-Embedded): sets $script:PageContent and offers Enter-Page, Leave-Page, Close-Page.
# ASCII-only source; glyphs are character codes.
param([switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Theme.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')      # the emoji in a headline
. (Join-Path $PSScriptRoot 'Clip-Record.ps1')
. (Join-Path $PSScriptRoot 'Resolve-Finish.ps1')      # R4: the house finish in Resolve, per clip (Set-ClipFinishOption, Get-ClipFinishPlan)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$inv = [Globalization.CultureInfo]::InvariantCulture
$c = Get-ClipTheme; $brushes = New-Object Windows.Media.BrushConverter

$Stages = @('found', 'designed', 'built', 'his notes', 'approved', 'rendered', 'posted')
$StageWord = @{ 'found' = 'Found'; 'designed' = 'Designed'; 'built' = 'Built'; 'his notes' = 'Your notes'; 'approved' = 'Approved'; 'rendered' = 'Rendered'; 'posted' = 'In Post' }
# one look per stage (the chip kinds of Theme.ps1): the first stages quiet, then the accent, amber for his notes, green once he has said yes
# Calm (11-27): every stage word is one quiet grey chip. None of these stages is something that needs him to act, so none gets the red.
$StageKind = @{ 'found' = 'plain'; 'designed' = 'plain'; 'built' = 'plain'; 'his notes' = 'plain'; 'approved' = 'plain'; 'rendered' = 'plain'; 'posted' = 'plain' }

# One labelled box for a number typed in by hand (likes, saves, shares, views), in the inspector.
function Get-NumBoxXaml([string]$name, [string]$tip, [int]$col, [int]$row) {
    return "<StackPanel Grid.Column=`"$col`" Grid.Row=`"$row`" Margin=`"0,0,0,10`"><TextBlock Text=`"$name`" Style=`"{StaticResource Sub}`" Margin=`"2,0,0,3`"/><Border CornerRadius=`"8`" Background=`"$($c.Track)`" BorderBrush=`"$($c.SecBorder)`" BorderThickness=`"1`" Padding=`"6,0`" Height=`"44`"><TextBox x:Name=`"$name`" Background=`"Transparent`" BorderThickness=`"0`" Foreground=`"$($c.Text)`" CaretBrush=`"$($c.Text)`" FontSize=`"13`" VerticalContentAlignment=`"Center`" MaxLength=`"12`" IsEnabled=`"False`" ToolTip=`"$tip`"/></Border></StackPanel>"
}

# The Last change column: as wide as its longest time can be ("28 Nov, 12:59 pm"), measured in the face the rows are drawn in (W1, 11-28: it was 100 and
# Control room cut "9:36 am" to "9:36 A"). 100 in the older looks, which always had room for it.
$script:WhenColW = $(if ($c.Room) { 128 } else { 100 })
$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Library" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <StackPanel x:Name="Page" Width="1164">
    <TextBlock x:Name="ListHead" Text="Library" Style="{StaticResource Head}" Margin="4,0,0,8"/>
    <Grid Margin="0,0,0,8">
      <Grid.ColumnDefinitions><ColumnDefinition Width="86"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <TextBlock Text="Stage" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="4,0,0,0"/>
      <Border Grid.Column="1" HorizontalAlignment="Left" CornerRadius="11" Background="$($c.Track)" Padding="3">
        <StackPanel Orientation="Horizontal">
          <RadioButton Height="44" x:Name="SAll" GroupName="stg" Tag="all" Content="All" Style="{StaticResource Seg}" IsChecked="True"/>
          <RadioButton Height="44" x:Name="SFound" GroupName="stg" Tag="found" Content="Found" Style="{StaticResource Seg}"/>
          <RadioButton Height="44" x:Name="SDesigned" GroupName="stg" Tag="designed" Content="Designed" Style="{StaticResource Seg}"/>
          <RadioButton Height="44" x:Name="SBuilt" GroupName="stg" Tag="built" Content="Built" Style="{StaticResource Seg}"/>
          <RadioButton Height="44" x:Name="SNotes" GroupName="stg" Tag="his notes" Content="Your notes" Style="{StaticResource Seg}"/>
          <RadioButton Height="44" x:Name="SApproved" GroupName="stg" Tag="approved" Content="Approved" Style="{StaticResource Seg}"/>
          <RadioButton Height="44" x:Name="SRendered" GroupName="stg" Tag="rendered" Content="Rendered" Style="{StaticResource Seg}"/>
          <RadioButton Height="44" x:Name="SPosted" GroupName="stg" Tag="posted" Content="In Post" Style="{StaticResource Seg}"/>
        </StackPanel>
      </Border>
    </Grid>
    <Grid Margin="0,0,0,14">
      <Grid.ColumnDefinitions><ColumnDefinition Width="86"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <TextBlock Text="Recording" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="4,0,0,0"/>
      <Border Grid.Column="1" HorizontalAlignment="Left" CornerRadius="11" Background="$($c.Track)" Padding="3">
        <WrapPanel x:Name="RecPanel" Orientation="Horizontal" MaxWidth="1040">
          <RadioButton Height="44" x:Name="RAll" GroupName="rec" Tag="all" Content="All" Style="{StaticResource Seg}" IsChecked="True"/>
        </WrapPanel>
      </Border>
    </Grid>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="18"/><ColumnDefinition Width="250"/><ColumnDefinition Width="18"/><ColumnDefinition Width="270"/></Grid.ColumnDefinitions>
      <StackPanel Grid.Column="0">
        <Grid Margin="13,0,17,5">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="80"/><ColumnDefinition Width="$script:WhenColW"/><ColumnDefinition Width="46"/><ColumnDefinition Width="46"/><ColumnDefinition Width="46"/><ColumnDefinition Width="46"/></Grid.ColumnDefinitions>
          <TextBlock Text="Clip" Style="{StaticResource Head}" Margin="4,0,0,0"/>
          <TextBlock Grid.Column="1" Text="Stage" Style="{StaticResource Head}" Margin="0"/>
          <TextBlock Grid.Column="2" Text="Last change" Style="{StaticResource Head}" Margin="0"/>
          <TextBlock Grid.Column="3" Text="Likes" Style="{StaticResource Head}" Margin="0"/>
          <TextBlock Grid.Column="4" Text="Saves" Style="{StaticResource Head}" Margin="0"/>
          <TextBlock Grid.Column="5" Text="Shares" Style="{StaticResource Head}" Margin="0"/>
          <TextBlock Grid.Column="6" Text="Views" Style="{StaticResource Head}" Margin="0"/>
        </Grid>
        <Border CornerRadius="16" Background="$($c.Group)" Padding="8,8,2,8" $(if ($c.Room) { 'MaxHeight="560" VerticalAlignment="Top"' } else { 'Height="560"' })>
          <Grid>
            <ListBox x:Name="List" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.VerticalScrollBarVisibility="Auto" ScrollViewer.CanContentScroll="False" ItemContainerStyle="{StaticResource Item}"/>
            <Border x:Name="EmptyBox" Margin="0,0,6,0" Visibility="Collapsed"/>
          </Grid>
        </Border>
        <TextBlock x:Name="StatusText" Text="" Style="{StaticResource Sub}" Margin="4,10,4,0" LineHeight="18"/>
      </StackPanel>
      <StackPanel Grid.Column="2">
        <TextBlock x:Name="WatchHead" Text="Watch" Style="{StaticResource Head}" Margin="4,0,0,7"/>
        <Border CornerRadius="16" Background="$($c.Stage)" Height="444">
          <Grid>
            <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" ScrubbingEnabled="True" Stretch="Uniform" Margin="6" Volume="0.6"/>
            <Border x:Name="MediaEmpty" CornerRadius="17" Margin="-1" Background="$($c.Group)" BorderBrush="$($c.Hair)" BorderThickness="1" Visibility="Collapsed"/>
          </Grid>
        </Border>
        <Grid Margin="0,10,0,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <Button x:Name="PlayButton" Tag="&#xE768;" Style="{StaticResource Pill}" Width="84" Height="44" Content="Play"/>
          <Slider Height="44" x:Name="Seek" Grid.Column="1" Margin="8,0" VerticalAlignment="Center" Minimum="0" Maximum="30" IsMoveToPointEnabled="True" Focusable="False"/>
          <TextBlock x:Name="TimeText" Grid.Column="2" Text="0:00 / 0:00" Style="{StaticResource Sub}" VerticalAlignment="Center" MinWidth="62" TextAlignment="Right"/>
        </Grid>
      </StackPanel>
      <StackPanel Grid.Column="4">
        <TextBlock Text="This clip" Style="{StaticResource Head}" Margin="4,0,0,7"/>
        <Border CornerRadius="14" Background="$($c.Group)" Padding="14,12">
          <StackPanel>
            <TextBlock x:Name="TitleText" Text="" FontSize="14" FontWeight="SemiBold" TextWrapping="Wrap"/>
            <TextBlock x:Name="KindText" Text="" Style="{StaticResource Sub}" Margin="0,4,0,0" LineHeight="17"/>
            <TextBlock Text="Numbers" Style="{StaticResource Head}" Margin="0,16,0,7"/>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="10"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              $(Get-NumBoxXaml 'Likes' 'How many likes it has.' 0 0)
              $(Get-NumBoxXaml 'Saves' 'How many saves it has.' 2 0)
              $(Get-NumBoxXaml 'Shares' 'How many shares it has.' 0 1)
              $(Get-NumBoxXaml 'Views' 'How many views it has.' 2 1)
            </Grid>
            <Button x:Name="SaveNumbers" Style="{StaticResource Pill}" Height="44" Content="Save numbers" IsEnabled="False" ToolTip="Keeps the numbers you typed for this clip."/>
$(if ($c.Room) { @'
            <TextBlock Text="House finish in Resolve" Style="{StaticResource Head}" Margin="0,16,0,2"/>
            <CheckBox x:Name="FinishOn" Style="{StaticResource Sw}" MinHeight="44" Content="House finish" IsEnabled="False" ToolTipService.ShowOnDisabled="True" ToolTip="This clip gets the house finish (curve, edge fade, grain) on its Resolve timeline."/>
            <WrapPanel Margin="44,0,0,0">
              <CheckBox x:Name="FinishCurve" Style="{StaticResource Tick}" MinHeight="44" Content="Curve" Margin="0,0,16,0" IsEnabled="False" ToolTipService.ShowOnDisabled="True" ToolTip="The house film curve (house-film-curve.cube)."/>
              <CheckBox x:Name="FinishEdge" Style="{StaticResource Tick}" MinHeight="44" Content="Edge fade" Margin="0,0,16,0" IsEnabled="False" ToolTipService.ShowOnDisabled="True" ToolTip="The soft darkening at the edges."/>
              <CheckBox x:Name="FinishGrain" Style="{StaticResource Tick}" MinHeight="44" Content="Grain" IsEnabled="False" ToolTipService.ShowOnDisabled="True" ToolTip="Resolve's Film Grain, last."/>
            </WrapPanel>
            <Button x:Name="FinishDefault" Style="{StaticResource Link}" MinHeight="44" Content="Use the default" IsEnabled="False" ToolTipService.ShowOnDisabled="True" ToolTip="Takes this clip's own setting away, so the choice in Settings decides."/>
            <TextBlock x:Name="FinishWhy" Text="" Style="{StaticResource Sub}" TextWrapping="Wrap" LineHeight="17"/>
'@ })
          </StackPanel>
        </Border>
      </StackPanel>
    </Grid>
  </StackPanel>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
$page = $win.Content; $win.Content = $null
$script:PageContent = $page
$list = N 'List'; $media = N 'Media'; $seek = N 'Seek'

function Esc([string]$s) { return [Security.SecurityElement]::Escape($s) }
function Fmt([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Get-WhenValue($v) {
    if ($null -eq $v -or "$v" -eq '') { return $null }
    if ($v -is [datetime]) { return [datetime]$v }
    $d = [datetime]::MinValue
    if ([datetime]::TryParse([string]$v, $inv, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $d }
    return $null
}
# 12-hour, am and pm in small letters: "27 Nov, 9:45 am"
function Format-When($v) {
    $d = Get-WhenValue $v; if ($null -eq $d) { return 'not yet' }
    return ($d.ToString('d MMM, h:mm tt', $inv).Replace(' AM', ' am').Replace(' PM', ' pm'))
}
function Get-StageWord([string]$s) { if ($StageWord.ContainsKey($s)) { return [string]$StageWord[$s] }; if ($s) { return $s.Substring(0, 1).ToUpper() + $s.Substring(1) }; return 'Not known' }
function Get-RowKey($r) { if ($r) { return "$($r.Recording)|$($r.Clip)" } else { return '' } }
function Show-Said([string]$text, [string]$kind = 'plain') {
    $t = N 'StatusText'; $t.Text = $text
    $t.Foreground = $brushes.ConvertFromString($(if ($kind -eq 'bad') { $c.Bad } else { $c.Sub }))
}
# An empty state in the box called $name: an icon, a line, an optional smaller line. With no line the box goes away.
function Set-Empty([string]$name, [string]$code = '', [string]$line = '', [string]$sub = '') {
    $box = N $name
    if (-not $line) { $box.Child = $null; $box.Visibility = 'Collapsed'; return }
    try { $box.Child = $global:ClipXaml.Parse((Get-ClipEmptyXaml $c $code $line $sub)) } catch { Add-SilentError $_ }
    $box.Visibility = 'Visible'
}
function Set-PlayLook([bool]$playing) {
    $b = N 'PlayButton'
    if ($playing) { $b.Content = 'Pause'; $b.Tag = [string][char]0xE769 } else { $b.Content = 'Play'; $b.Tag = [string][char]0xE768 }
    if ($c.Calm) { Start-ClipIconBlur $b }
}

$script:rows = @(); $script:cur = $null; $script:playing = $false; $script:drag = $false; $script:quiet = $false; $script:sig = ''
$script:stage = 'all'; $script:rec = 'all'; $script:tick = 0

# ---------- the rows ----------
function Get-LibraryNow {
    try { return @(Get-LibraryRows (Get-RecordingFolder) | ForEach-Object { $_ }) }
    catch { Add-SilentError $_; Show-Said "The library could not be read: $($_.Exception.Message)" 'bad'; return @() }
}
# What the two filters leave, newest change first (a row that never changed goes last).
function Get-ShownRows {
    $x = @($script:rows | Where-Object { ($script:stage -eq 'all' -or [string]$_.Stage -eq $script:stage) -and ($script:rec -eq 'all' -or [string]$_.Recording -eq $script:rec) })
    $with = @($x | Where-Object { $null -ne (Get-WhenValue $_.LastChange) } | Sort-Object { Get-WhenValue $_.LastChange } -Descending)
    $without = @($x | Where-Object { $null -eq (Get-WhenValue $_.LastChange) } | Sort-Object { [string]$_.Recording }, { [string]$_.Clip })
    return @($with) + @($without)
}
# Control room: what a row with no headline is called: the song from the clip's entry in its recording's clips.json, else its place in the recording.
$script:libShown = @{}
function Get-LibShownName($r) {
    $k = "$([string]$r.Recording)|$([string]$r.Clip)"; if ($script:libShown.ContainsKey($k)) { return $script:libShown[$k] }
    $e = $null; try { $mf = [string]$r.MetaFile; if ($mf -and (Test-Path -LiteralPath $mf)) { $e = @((Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ } | Where-Object { $_ -and [string]$_.clip -eq [string]$r.Clip }) | Select-Object -First 1 } } catch { Add-SilentError $_ }
    $n = Get-ClipShownName $e ([string]$r.Clip) -WithTime; $script:libShown[$k] = $n; return $n
}
# The numbers as they read: whole numbers 0 or more as typed, nothing for a blank.
function Get-NumText($v) { if ($null -ne $v -and "$v" -ne '') { return [string]$v } else { return '' } }
function New-RowItem($r) {
    $noHead = (-not $r.Title -or [string]$r.Title -eq 'not written'); $title = if ($noHead) { 'No headline yet' } else { [string]$r.Title }
    if ($noHead -and $c.Room) { $sn = Get-LibShownName $r; if ($sn) { $title = $sn } }      # Control room: the song and its place in the recording, never a filler (the AI-tells audit, ruling 7)      # a clip with no headline says so in plain words, in the grey of other secondary text
    $ns = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'"
    $chip = Get-ClipStateChipXaml $c (Get-StageWord ([string]$r.Stage)) $(if ($StageKind.ContainsKey([string]$r.Stage)) { $StageKind[[string]$r.Stage] } else { 'plain' }) '0,0,0,0'
    $num = { param($col, $v) "<TextBlock Grid.Column='$col' Text='$(Esc (Get-NumText $v))' FontSize='12' Foreground='$($c.Sub)' VerticalAlignment='Center'/>" }
    $x = "<Grid $ns Height='46'><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='80'/><ColumnDefinition Width='$script:WhenColW'/><ColumnDefinition Width='46'/><ColumnDefinition Width='46'/><ColumnDefinition Width='46'/><ColumnDefinition Width='46'/></Grid.ColumnDefinitions>" +
         "<StackPanel VerticalAlignment='Center' Margin='0,0,10,0'>$(if ($noHead) { "<TextBlock FontSize='13' Foreground='$($c.Sub)' Text='$(Esc $title)'/>" } else { "<TextBlock FontSize='13' FontWeight='SemiBold' TextTrimming='CharacterEllipsis' ToolTip='$(Esc $title)'>$(Get-EmojiXaml $title 13)</TextBlock>" })" +
         "<TextBlock Text='$(Esc ([string]$r.Recording))' FontSize='11' Foreground='$($c.Sub)' TextTrimming='CharacterEllipsis' Margin='0,1,0,0'/></StackPanel>" +
         "<Grid Grid.Column='1' VerticalAlignment='Center' HorizontalAlignment='Left'>$chip</Grid>" +
         "<TextBlock Grid.Column='2' Text='$(Esc (Format-When $r.LastChange))' FontSize='12' Foreground='$($c.Sub)' VerticalAlignment='Center'/>" +
         (& $num 3 $r.Likes) + (& $num 4 $r.Saves) + (& $num 5 $r.Shares) + (& $num 6 $r.Views) + "</Grid>"
    $g = $global:ClipXaml.Parse($x)
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $g; $li.Tag = $r
    return $li
}
# The inspector's four boxes. What was typed and not yet saved is kept per clip, so going to another row and back loses nothing.
$script:typed = @{}; $script:fill = $false
$numNames = 'Likes', 'Saves', 'Shares', 'Views'
function Get-NumberTexts { return @{ likes = [string](N 'Likes').Text; saves = [string](N 'Saves').Text; shares = [string](N 'Shares').Text; views = [string](N 'Views').Text } }
function Test-NumbersSame($r, [hashtable]$t) { foreach ($n in 'likes', 'saves', 'shares', 'views') { if ($t[$n] -ne (Get-NumText $r.$n)) { return $false } }; return $true }
function Set-NumberTexts($r) {
    $script:fill = $true
    try {
        $k = Get-RowKey $r
        foreach ($n in $numNames) { $b = N $n; $b.IsEnabled = [bool]$r; $b.Text = $(if (-not $r) { '' } elseif ($script:typed.ContainsKey($k)) { [string]$script:typed[$k][$n.ToLower()] } else { Get-NumText $r.$n }) }
        (N 'SaveNumbers').IsEnabled = [bool]$r
    } finally { $script:fill = $false }
}
# The numbers typed on a row, kept through Set-ClipRecordNumbers. A wrong one is refused with that function's own sentence.
# A number as he may type it: " 1200 ", "1,200", "1.2k", "1.5m" all become the whole number. Anything else (a minus sign, a word,
# 1.5 with no k) is handed on unchanged, so the record refuses it with its own plain sentence.
function ConvertTo-CleanNumber([string]$text) {
    $s = ([string]$text).Trim(); if (-not $s) { return '' }
    if ($s -match '^\d{1,3}(,\d{3})+$') { return ($s -replace ',', '') }
    $m = [regex]::Match($s, '^(\d+(?:\.\d+)?)\s*([kKmM])$')
    if ($m.Success) { $mult = if ($m.Groups[2].Value -match '[kK]') { 1000 } else { 1000000 }; return [string][decimal]::Round([decimal]::Parse($m.Groups[1].Value, $inv) * $mult) }
    return $s
}
function Save-RowNumbers($r, [hashtable]$texts) {
    $nums = @{}; foreach ($k in 'likes', 'saves', 'shares', 'views') { $nums[$k] = ConvertTo-CleanNumber ([string]$texts[$k]) }
    try { Set-ClipRecordNumbers $r.MetaFile $r.Clip $nums 'you' }
    catch { return [pscustomobject]@{ Ok = $false; Said = [string]$_.Exception.Message } }
    return [pscustomobject]@{ Ok = $true; Said = 'Saved.' }
}
# The one Save, in the inspector: it keeps the numbers typed for the picked clip.
function Save-Row {
    $r = $script:cur; if (-not $r -or -not $r.MetaFile) { return }
    Show-Said 'Saving...'; (N 'SaveNumbers').IsEnabled = $false; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    $res = Save-RowNumbers $r (Get-NumberTexts)
    (N 'SaveNumbers').IsEnabled = $true
    if (-not $res.Ok) { Show-Said $res.Said 'bad'; return }
    $script:typed.Remove((Get-RowKey $r))
    $title = if ($r.Title -and [string]$r.Title -ne 'not written') { [string]$r.Title } else { 'this clip' }
    Refresh-Rows -Force
    Show-Said "Saved the numbers for $title." 'good'
}
function Test-Editing { $f = [Windows.Input.Keyboard]::FocusedElement; return ($f -is [Windows.Controls.TextBox] -and $numNames -contains $f.Name) }

function Update-RecordingFilter {
    $names = @($script:rows | ForEach-Object { [string]$_.Recording } | Where-Object { $_ } | Sort-Object -Unique)
    if ($script:rec -ne 'all' -and $names -notcontains $script:rec) { $script:rec = 'all' }
    $p = N 'RecPanel'; $p.Children.Clear()
    foreach ($n in @('all') + $names) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.FindResource('Seg'); $rb.Height = 44; $rb.GroupName = 'rec'; $rb.Tag = $n; $rb.Content = $(if ($n -eq 'all') { 'All' } else { $n })
        $rb.IsChecked = ($n -eq $script:rec)
        $rb.Add_Click({ param($src, $e) $script:rec = [string]$src.Tag; Rebuild-List })
        [void]$p.Children.Add($rb)
    }
}
function Rebuild-List {
    $show = @(Get-ShownRows); $keep = Get-RowKey $script:cur
    $script:quiet = $true; $list.Items.Clear()
    foreach ($r in $show) {
        [void]$list.Items.Add((New-RowItem $r))
    }
    $sel = -1; for ($i = 0; $i -lt $list.Items.Count; $i++) { if ((Get-RowKey $list.Items[$i].Tag) -eq $keep) { $sel = $i } }
    if ($sel -ge 0) { $list.SelectedIndex = $sel }
    $script:quiet = $false
    (N 'ListHead').Text = if ($show.Count -eq $script:rows.Count) { "$($show.Count) clip$(if ($show.Count -ne 1) { 's' })" } else { "$($show.Count) of $($script:rows.Count) clips" }
    if ($c.Room) { Set-RoomFigure (N 'ListHead') $c }      # Control room: the count is a big figure
    if ($show.Count) { Set-Empty 'EmptyBox' } elseif ($script:rows.Count) { Set-Empty 'EmptyBox' 'E71C' 'Nothing in this view.' } else { Set-Empty 'EmptyBox' 'E8F1' 'Nothing in the library yet.' 'Every clip found in a recording appears here, and stays as it goes on.' }
    if ($sel -ge 0) { $now = $list.Items[$sel].Tag; $changed = ($script:cur -and [string]$now.Finished -ne [string]$script:cur.Finished); $script:cur = $now; if ($changed) { Show-Row $now } else { Set-NumberTexts $now } }
    elseif ($list.Items.Count) { $list.SelectedIndex = 0 }
    else { Show-Row $null }
    if ($list.SelectedItem) { $list.ScrollIntoView($list.SelectedItem) }
}
# Reads the rows again and redraws the list when anything changed (or -Force). Numbers typed and not yet saved are kept ($script:typed).
function Refresh-Rows([switch]$Force) {
    $rows = @(Get-LibraryNow)
    $sig = (($rows | ForEach-Object { "$($_.Recording)|$($_.Clip)|$($_.Stage)|$($_.LastChange)|$($_.Likes)|$($_.Saves)|$($_.Shares)|$($_.Views)|$($_.Finished)|$($_.Title)" }) -join ';')
    if (-not $Force -and $sig -eq $script:sig) { return }
    $script:sig = $sig; $script:rows = $rows
    Update-RecordingFilter; Rebuild-List
}
function Set-LibraryFilter([string]$Stage = 'all', [string]$Recording = 'all') {
    $script:stage = $Stage; $script:rec = $Recording
    foreach ($n in 'SAll', 'SFound', 'SDesigned', 'SBuilt', 'SNotes', 'SApproved', 'SRendered', 'SPosted') { (N $n).IsChecked = ([string](N $n).Tag -eq $Stage) }
    Update-RecordingFilter; Rebuild-List
}
foreach ($n in 'SAll', 'SFound', 'SDesigned', 'SBuilt', 'SNotes', 'SApproved', 'SRendered', 'SPosted') { (N $n).Add_Click({ param($src, $e) $script:stage = [string]$src.Tag; Rebuild-List }) }

# ---------- the house finish in Resolve, per clip (R4, W-0626) ----------
# Its starting state is the clip's own choice (Get-ClipFinishChoice: its own setting, else the Settings switch). Each change is written at once with every
# node's value (Set-ClipFinishOption); Use the default takes the clip's own setting away. Greyed, with the reason said under it and as the tooltip, while the
# finish pack is not complete (Get-ClipFinishPlan says 'to come') or the Settings switch is Off. Nothing here talks to Resolve.
$script:finFill = $false; $script:finNodes = @(@('curve', 'FinishCurve'), @('edge', 'FinishEdge'), @('grain', 'FinishGrain'))
function Show-Finish($r) {
    if (-not (N 'FinishOn')) { return }
    $all = @('FinishOn', 'FinishCurve', 'FinishEdge', 'FinishGrain', 'FinishDefault')
    $script:finFill = $true
    try {
        if (-not $r -or -not [string]$r.MetaFile) { foreach ($n in $all) { (N $n).IsEnabled = $false }; (N 'FinishWhy').Text = ''; return }
        $e = Get-ClipEntry ([string]$r.MetaFile) ([string]$r.Clip); $pack = Get-ClipFinishPack; $ch = Get-ClipFinishChoice $e $pack; $plan = Get-ClipFinishPlan $e ''
        $opt = $null; if ($e -and (Get-ClipHasRecord $e) -and $e.record.PSObject.Properties['options'] -and $e.record.options -and $e.record.options.PSObject.Properties['finish']) { $opt = $e.record.options.finish }
        (N 'FinishOn').IsChecked = [bool]$ch.On
        foreach ($p in $script:finNodes) {
            $v = $true
            if ($pack.Ok -and $ch.Nodes.Contains($p[0])) { $v = [bool]$ch.Nodes[$p[0]] } elseif ($opt -and $opt.PSObject.Properties['nodes'] -and $opt.nodes -and $opt.nodes.PSObject.Properties[$p[0]]) { $v = [bool]$opt.nodes.($p[0]) }
            (N $p[1]).IsChecked = $v
        }
        $why = ''; $tip = ''
        if ($ch.Global -eq 'off') { $why = 'Off for every clip: House finish in Resolve is Off in Settings.'; $tip = $why }
        elseif ([string]$plan.State -eq 'to come') { $w0 = [string]$plan.Why; $first = ($w0 -split '(?<=\.)\s', 2)[0]; $why = 'To come: ' + $first.Substring(0, 1).ToUpper() + $first.Substring(1); $tip = $w0.Substring(0, 1).ToUpper() + $w0.Substring(1) }
        $ok = (-not $why)
        (N 'FinishOn').IsEnabled = $ok; foreach ($p in $script:finNodes) { (N $p[1]).IsEnabled = ($ok -and [bool]$ch.On) }; (N 'FinishDefault').IsEnabled = ($ok -and [bool]$opt)
        foreach ($n in $all) { (N $n).ToolTip = $(if ($tip) { $tip } else { (N $n).Tag }) }
        (N 'FinishWhy').Text = $(if ($why) { $why } elseif ($opt) { "This clip's own setting. In Settings: $(switch ($ch.Global) { 'clips' { 'only clips you turn on' } default { 'every clip' } })." } else { "The default from Settings: $(switch ($ch.Global) { 'clips' { 'only clips you turn on' } default { 'every clip' } })." })
    } catch { Add-SilentError $_; (N 'FinishWhy').Text = "The house finish could not be read for this clip: $($_.Exception.Message)" }
    finally { $script:finFill = $false }
}
function Save-Finish([switch]$Default) {
    if ($script:finFill -or -not $script:cur -or -not (N 'FinishOn')) { return }
    try {
        if ($Default) { [void](Set-ClipFinishOption ([string]$script:cur.MetaFile) ([string]$script:cur.Clip) $false -Default); Show-Said 'This clip follows the choice in Settings again.' }
        else { $nd = @{}; foreach ($p in $script:finNodes) { $nd[$p[0]] = [bool](N $p[1]).IsChecked }; [void](Set-ClipFinishOption ([string]$script:cur.MetaFile) ([string]$script:cur.Clip) ([bool](N 'FinishOn').IsChecked) -Nodes $nd); Show-Said "House finish $(if ((N 'FinishOn').IsChecked) { 'on' } else { 'off' }) for this clip." }
    } catch { Add-SilentError $_; Show-Said "The house finish could not be saved: $($_.Exception.Message)" 'bad' }
    Show-Finish $script:cur
}
if (N 'FinishOn') {
    foreach ($n in 'FinishOn', 'FinishCurve', 'FinishEdge', 'FinishGrain', 'FinishDefault') { (N $n).Tag = (N $n).ToolTip }      # each control's own tooltip, put back when it is not greyed
    foreach ($n in 'FinishOn', 'FinishCurve', 'FinishEdge', 'FinishGrain') { (N $n).Add_Click({ Save-Finish }) }
    (N 'FinishDefault').Add_Click({ Save-Finish -Default })
}

# ---------- the clip that is picked ----------
function Show-Row($r) {
    $script:cur = $r
    (N 'PlayButton').IsEnabled = $false
    try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ }
    $media.Source = $null; $script:playing = $false; Set-PlayLook $false; $seek.Value = 0; (N 'TimeText').Text = '0:00 / 0:00'
    Set-NumberTexts $r
    if (-not $r) { Show-Finish $null; (N 'TitleText').Text = ''; (N 'KindText').Text = ''; (N 'WatchHead').Text = 'Watch'; Set-Empty 'MediaEmpty' 'E714' 'Nothing to watch yet.' 'Pick a clip in the list.'; return }
    Set-EmojiText (N 'TitleText') $(if ($r.Title -and [string]$r.Title -ne 'not written') { [string]$r.Title } elseif ($c.Room -and (Get-LibShownName $r)) { Get-LibShownName $r } else { 'No headline yet' }) 14
    $hasHead = ($r.Title -and [string]$r.Title -ne 'not written'); (N 'TitleText').Foreground = $brushes.ConvertFromString($(if ($hasHead) { $c.Text } else { $c.Sub })); (N 'TitleText').FontWeight = $(if ($hasHead) { 'SemiBold' } else { 'Normal' })
    (N 'KindText').Text = "$(Get-StageWord ([string]$r.Stage)).`nRecording: $($r.Recording)."
    Show-Finish $r
    (N 'WatchHead').Text = 'Watch'
    if ($r.Finished -and (Test-Path -LiteralPath ([string]$r.Finished))) {
        Set-Empty 'MediaEmpty'; (N 'PlayButton').IsEnabled = $true
        $media.Source = [Uri][string]$r.Finished; $media.Play(); $media.Pause()
    } else {
        Set-Empty 'MediaEmpty' 'E714' 'This clip has not been made into a video yet.' 'When it has, it plays here.'
    }
}
$media.Add_MediaOpened({ if ($media.NaturalDuration.HasTimeSpan) { $seek.Maximum = $media.NaturalDuration.TimeSpan.TotalSeconds } })
$media.Add_MediaFailed({ param($src, $e) Set-Empty 'MediaEmpty' 'E7BA' "This video can't be played here." ([string]$e.ErrorException.Message) })
$media.Add_MediaEnded({ $media.Pause(); $script:playing = $false; Set-PlayLook $false })
(N 'PlayButton').Add_Click({
    if ($script:playing) { $media.Pause(); $script:playing = $false; Set-PlayLook $false }
    else {
        if ($media.NaturalDuration.HasTimeSpan -and $media.Position -ge $media.NaturalDuration.TimeSpan - [TimeSpan]::FromMilliseconds(300)) { $media.Position = [TimeSpan]::Zero }
        $media.Play(); $script:playing = $true; Set-PlayLook $true
    }
})
$seek.Add_PreviewMouseLeftButtonDown({ $script:drag = $true })
$seek.Add_PreviewMouseLeftButtonUp({ $media.Position = [TimeSpan]::FromSeconds($seek.Value); $script:drag = $false })
$seek.Add_ValueChanged({ if ($script:drag) { $media.Position = [TimeSpan]::FromSeconds($seek.Value) } })
(N 'SaveNumbers').Add_Click({ Save-Row })
foreach ($n in $numNames) {
    $b = N $n
    $b.Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Return') { $e.Handled = $true; Save-Row } })
    $b.Add_TextChanged({ if ($script:fill -or -not $script:cur) { return }; $k = Get-RowKey $script:cur; $tx = Get-NumberTexts; if (Test-NumbersSame $script:cur $tx) { $script:typed.Remove($k) } else { $script:typed[$k] = $tx } })
}
$list.Add_SelectionChanged({ if ($script:quiet) { return }; $it = $list.SelectedItem; if ($it -and (Get-RowKey $it.Tag) -ne (Get-RowKey $script:cur)) { Show-Row $it.Tag } })

$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    if ($media.Source) {
        if (-not $script:drag) { $seek.Value = [Math]::Min($seek.Maximum, $media.Position.TotalSeconds) }
        (N 'TimeText').Text = "$(Fmt $media.Position.TotalSeconds) / $(Fmt $seek.Maximum)"
    }
    $script:tick++; if ($script:tick % 16 -eq 0 -and -not (Test-Editing)) { try { Refresh-Rows } catch { Add-SilentError $_ } }      # new clips and changes appear by themselves
})

if ($Embedded) {
    function Enter-Page {
        try { [void](Add-MissingClipRecords (Get-RecordingFolder)) } catch { Add-SilentError $_; Show-Said "Some clips could not be added to the library: $($_.Exception.Message)" 'bad' }
        Refresh-Rows -Force
        $timer.Start()
    }
    # Leaving the tab lets go of the video, so another page can make the clip again.
    function Leave-Page { $timer.Stop(); try { $media.Stop(); $media.Close(); $media.Source = $null; $script:playing = $false; Set-PlayLook $false } catch { Add-SilentError $_ } }
    function Close-Page { $timer.Stop(); try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ } }
    return
}
# On its own, in a window of its own.
try { [void](Add-MissingClipRecords (Get-RecordingFolder)) } catch { Add-SilentError $_ }
Refresh-Rows -Force
$win.Content = $page
$win.Add_Loaded({ $timer.Start() }); $win.Add_Closed({ $timer.Stop(); try { $media.Close() } catch { Add-SilentError $_ } })
[void]$win.ShowDialog()
