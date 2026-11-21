# Made clips: every finished (formatted) clip in one place, inside Clip Studio.
# Watch it, see its headline and structure, then Save it as ready to post, send it to CapCut, or delete it.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, Microsoft.VisualBasic
$inv = [Globalization.CultureInfo]::InvariantCulture
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [made] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$videos = [Environment]::GetFolderPath('MyVideos'); $hlRoot = Join-Path $videos 'Highlights'; $posted = Join-Path $hlRoot 'Posted'
$tmp = Join-Path $env:TEMP 'clip-review'; New-Item -ItemType Directory -Force (Join-Path $tmp 'made-thumbs') | Out-Null
$ffmpeg = Get-ClipFfmpeg
$LayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Alternate'; captioned = 'Captioned' }

function Read-Meta([string]$dir) {
    $f = Join-Path $dir 'clips.json'
    if (Test-Path $f) { try { return @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @()
}
function Set-Meta([string]$dir, [string]$base, [hashtable]$values) {
    $all = @(Read-Meta $dir); $e = $all | Where-Object { $_.clip -eq $base } | Select-Object -First 1
    if (-not $e) { $e = [pscustomobject]@{ clip = $base }; $all += $e }
    foreach ($k in $values.Keys) { $e | Add-Member -NotePropertyName $k -NotePropertyValue $values[$k] -Force }
    [IO.File]::WriteAllText((Join-Path $dir 'clips.json'), (ConvertTo-Json @($all) -Depth 5), (New-Object Text.UTF8Encoding($false)))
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
        $list += $o
    }
    return @($list | Sort-Object { $_.File.LastWriteTime } -Descending)
}

$light = $false
try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { Add-SilentError $_ }
if ($light) {
    $c = @{ Top = '#F9FFFFFF'; Bottom = '#F5EEF0F6'; Text = '#FF1D1D1F'; Sub = '#A61D1D1F'; Group = '#0D000000'; Track = '#14000000'; SegOn = '#FFFFFFFF'; Rim1 = '#FFFFFFFF'; Rim2 = '#40FFFFFF'; Sheen = '#99FFFFFF'; Sec = '#12000000'; SecBorder = '#14000000'; Sel = '#1A0A6BEB' }
} else {
    $c = @{ Top = '#F43A3A40'; Bottom = '#F419191D'; Text = '#FFFFFFFF'; Sub = '#C4FFFFFF'; Group = '#0FFFFFFF'; Track = '#1AFFFFFF'; SegOn = '#40FFFFFF'; Rim1 = '#80FFFFFF'; Rim2 = '#12FFFFFF'; Sheen = '#22FFFFFF'; Sec = '#26FFFFFF'; SecBorder = '#38FFFFFF'; Sel = '#33FFFFFF' }
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Made clips" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Head" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="Margin" Value="4,0,0,7"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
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
    <Style x:Key="Blue" TargetType="Button" BasedOn="{StaticResource Pill}">
      <Setter Property="Foreground" Value="White"/><Setter Property="BorderBrush" Value="#40FFFFFF"/>
      <Setter Property="Background" Value="#FF0A84FF"/>
    </Style>
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" CornerRadius="9" Background="Transparent" Padding="12,6"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.SegOn)"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger></ControlTemplate.Triggers>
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
    </Border>
    <StackPanel Margin="26,20,26,22" Width="1150">
      <Grid Margin="0,0,0,16"><TextBlock Text="Made clips" FontSize="20" FontWeight="SemiBold"/></Grid>
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="360"/><ColumnDefinition Width="22"/><ColumnDefinition Width="386"/><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

        <StackPanel Grid.Column="0">
          <Grid Margin="0,0,0,7">
            <TextBlock x:Name="ListHead" Text="Made clips" Style="{StaticResource Head}" Margin="4,6,0,0"/>
            <Border HorizontalAlignment="Right" CornerRadius="11" Background="$($c.Track)" Padding="3">
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="FAll" GroupName="flt" Tag="all" Content="All" Style="{StaticResource Seg}" IsChecked="True"/>
                <RadioButton x:Name="FNew" GroupName="flt" Tag="new" Content="To review" Style="{StaticResource Seg}"/>
                <RadioButton x:Name="FSaved" GroupName="flt" Tag="saved" Content="Saved" Style="{StaticResource Seg}"/>
              </StackPanel>
            </Border>
          </Grid>
          <Border CornerRadius="16" Background="$($c.Group)" Padding="6" Height="676">
            <Grid>
              <ListBox x:Name="List" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource Item}"/>
              <TextBlock x:Name="EmptyNote" Text="" Style="{StaticResource Sub}" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" Margin="26" LineHeight="18"/>
            </Grid>
          </Border>
        </StackPanel>

        <StackPanel Grid.Column="2">
          <TextBlock x:Name="WatchHead" Text="Watch" Style="{StaticResource Head}" Margin="4,6,0,7"/>
          <Border CornerRadius="16" Background="#FF0B0B0D" Height="632">
            <Grid>
              <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" ScrubbingEnabled="True" Stretch="Uniform" Margin="6" Volume="0.6"/>
              <TextBlock x:Name="MediaNote" Text="" Foreground="#B3FFFFFF" FontSize="12.5" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="30"/>
            </Grid>
          </Border>
          <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <Button x:Name="PlayButton" Style="{StaticResource Pill}" Width="78" Height="34" Content="Play"/>
            <Slider x:Name="Seek" Grid.Column="1" Margin="12,0" VerticalAlignment="Center" Minimum="0" Maximum="30" IsMoveToPointEnabled="True" Focusable="False"/>
            <TextBlock x:Name="TimeText" Grid.Column="2" Text="0:00 / 0:00" Style="{StaticResource Sub}" VerticalAlignment="Center" MinWidth="76" TextAlignment="Right"/>
          </Grid>
        </StackPanel>

        <StackPanel Grid.Column="4">
          <Grid Margin="0,0,0,7">
            <TextBlock Text="This clip" Style="{StaticResource Head}" Margin="4,6,0,0"/>
            <Border HorizontalAlignment="Right" CornerRadius="11" Background="$($c.Track)" Padding="3">
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="ModeInfo" GroupName="mode" Content="Info" Style="{StaticResource Seg}" IsChecked="True"/>
                <RadioButton x:Name="ModeChat" GroupName="mode" Content="Chat with Opus" Style="{StaticResource Seg}" ToolTip="Talk through edits and effects for this clip with Claude Opus."/>
              </StackPanel>
            </Border>
          </Grid>
          <Border x:Name="ChatCard" CornerRadius="14" Background="$($c.Group)" Padding="10,10" Visibility="Collapsed">
            <StackPanel>
              <ScrollViewer x:Name="ChatScroll" Height="236" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
                <StackPanel x:Name="ChatLog" Margin="2,0,6,0"/>
              </ScrollViewer>
              <Grid Margin="0,8,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="8"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="6"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <Border CornerRadius="10" Background="$($c.Track)" Padding="8,0" Height="34">
                  <TextBox x:Name="ChatBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" FontSize="13" VerticalContentAlignment="Center" MaxLength="600" ToolTip="Ask about this clip, then press Enter."/>
                </Border>
                <Button x:Name="ChatSend" Grid.Column="2" Style="{StaticResource Blue}" Height="34" Width="66" Content="Send"/>
                <Button x:Name="ChatClear" Grid.Column="4" Style="{StaticResource Pill}" Height="34" Width="62" FontSize="12.5" Content="Clear" ToolTip="Forget this chat and start over for this clip."/>
              </Grid>
            </StackPanel>
          </Border>
          <Border x:Name="InfoCard" CornerRadius="14" Background="$($c.Group)" Padding="14,12">
            <StackPanel>
              <TextBlock x:Name="TitleText" Text="" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
              <TextBlock x:Name="KindText" Text="" Style="{StaticResource Sub}" Margin="0,4,0,0" LineHeight="18"/>
              <TextBlock Text="Structure" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,10,0,1"/>
              <TextBlock x:Name="StructText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
              <TextBlock Text="Why it was picked" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,10,0,1"/>
              <TextBlock x:Name="WhyText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
              <TextBlock Text="Story" FontSize="11" FontWeight="SemiBold" Opacity="0.6" Margin="0,10,0,1"/>
              <TextBlock x:Name="StoryText" Text="" Style="{StaticResource Sub}" LineHeight="17"/>
            </StackPanel>
          </Border>
          <Button x:Name="SaveButton" Style="{StaticResource Blue}" Content="Save: ready to post" Margin="0,16,0,0" ToolTip="Copies this clip to Highlights\Posted, named after its headline."/>
          <UniformGrid Rows="1" Margin="0,10,0,0">
            <Button x:Name="CapCutButton" Style="{StaticResource Pill}" Content="Send to CapCut" Margin="0,0,5,0" ToolTip="Open this exact clip in CapCut, with its captions, socials, zooms and ending already on it."/>
            <Button x:Name="FolderButton" Style="{StaticResource Pill}" Content="Show file" Margin="5,0,0,0"/>
          </UniformGrid>
          <UniformGrid Rows="1" Margin="0,10,0,0">
            <Button x:Name="EditButton" Style="{StaticResource Pill}" Content="Edit clip" Margin="0,0,5,0" Height="34" ToolTip="Open this clip in the editor: fix caption lines, add sounds, make it start earlier or end later."/>
            <Button x:Name="DeleteButton" Style="{StaticResource Pill}" Content="Delete clip" Foreground="#FFFF6B61" Margin="5,0,0,0" Height="34" ToolTip="Sends this file to the Recycle Bin. The source highlight is kept."/>
          </UniformGrid>
          <TextBlock Text="Ask for changes" Style="{StaticResource Head}" Margin="4,16,0,7"/>
          <Border CornerRadius="14" Background="$($c.Group)" Padding="12,10">
            <StackPanel>
              <Border CornerRadius="10" Background="$($c.Track)" Padding="8,6">
                <TextBox x:Name="AskBox" Height="54" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" FontSize="13"/>
              </Border>
              <TextBlock x:Name="AskHint" Style="{StaticResource Sub}" FontSize="11.5" Margin="2,6,2,0" LineHeight="16" Text=""/>
              <Grid Margin="0,8,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="10"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <Button x:Name="AskButton" Style="{StaticResource Pill}" Height="36" Content="Make the change" ToolTip="Makes this clip again with your change. The version it replaces is kept so you can undo."/>
                <Button x:Name="UndoButton" Grid.Column="2" Style="{StaticResource Pill}" Height="36" Width="84" Content="Undo" ToolTip="Go back to the version from before the last change."/>
              </Grid>
            </StackPanel>
          </Border>
          <TextBlock x:Name="StatusText" Text="" Style="{StaticResource Sub}" Margin="4,12,4,0" LineHeight="18"/>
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
function Get-Thumb($m) {
    $t = Join-Path (Join-Path $tmp 'made-thumbs') ("{0}-{1}.jpg" -f $m.File.BaseName, $m.File.LastWriteTime.Ticks)
    if (-not (Test-Path $t) -and $ffmpeg) { [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '1', '-i', $m.File.FullName, '-frames:v', '1', '-update', '1', '-vf', 'scale=-2:160', '-q:v', '5', $t) 'Normal') }
    return $t
}
function Esc([string]$s) { return [Security.SecurityElement]::Escape($s) }
function New-Item2($m) {
    $title = if ($m.Title) { $m.Title } else { "Highlight $([int]$m.Rank)" }
    # green light = made and not watched yet; a plain grey word once it has been
    $seenMark = if ($m.Seen) { "<TextBlock Text='Watched' FontSize='10.5' Opacity='0.5' VerticalAlignment='Center' Margin='7,0,0,0'/>" }
                else { "<Ellipse Width='9' Height='9' Fill='#FF30D158' VerticalAlignment='Center' Margin='8,0,0,0'><Ellipse.Effect><DropShadowEffect Color='#FF30D158' BlurRadius='8' ShadowDepth='0' Opacity='0.95'/></Ellipse.Effect></Ellipse><TextBlock Text='New' FontSize='10.5' FontWeight='SemiBold' Foreground='#FF30D158' VerticalAlignment='Center' Margin='5,0,0,0'/>" }
    $badge = if ($m.Saved) { "<Border CornerRadius='7' Background='#FF30D158' Padding='6,1' Margin='6,0,0,0'><TextBlock Text='Saved' FontSize='10.5' FontWeight='SemiBold' Foreground='White'/></Border>" } else { '' }
    $x = "<Grid xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><Grid.ColumnDefinitions><ColumnDefinition Width='58'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
         "<Border CornerRadius='7' Background='#FF0B0B0D' Width='48' Height='80' HorizontalAlignment='Left'><Image Stretch='Uniform'/></Border>" +
         "<StackPanel Grid.Column='1' VerticalAlignment='Center'><TextBlock FontSize='13' FontWeight='SemiBold' TextWrapping='Wrap' MaxHeight='38' TextTrimming='CharacterEllipsis'>$(Get-EmojiXaml $title 13)</TextBlock>" +
         "<StackPanel Orientation='Horizontal' Margin='0,4,0,0'><Border CornerRadius='7' Background='#FF2F9BFF' Padding='6,1'><TextBlock Text='$(Esc $m.Kind)' FontSize='10.5' FontWeight='SemiBold' Foreground='White'/></Border>$badge$seenMark</StackPanel>" +
         "<TextBlock Text='$(Esc ($m.Rec.Substring([Math]::Min(5, $m.Rec.Length)).Split(' ')[0] + ' stream, made ' + $m.File.LastWriteTime.ToString('h:mm tt')))' FontSize='11.5' Opacity='0.65' Margin='0,4,0,0'/></StackPanel></Grid>"
    $g = [Windows.Markup.XamlReader]::Parse($x)
    $g.Children[0].Child.Source = Load-Image (Get-Thumb $m)
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $g; $li.Tag = $m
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
    (N 'EmptyNote').Text = if ($show.Count) { '' } elseif ($made.Count) { 'Nothing in this view.' } else { "No clips made yet.`nUnder Review clips, pick a found clip and press Make clip. It will appear here." }
    if ($sel -lt 0) { if ($list.Items.Count) { $list.SelectedIndex = 0 } else { Show-Clip $null } }
}
function Show-Clip($m) {
    $script:cur = $m; $media = N 'Media'
    foreach ($b in 'SaveButton', 'CapCutButton', 'FolderButton', 'DeleteButton', 'EditButton', 'PlayButton') { (N $b).IsEnabled = [bool]$m }
    (N 'AskButton').IsEnabled = [bool]$m -and -not $script:chg
    if ((N 'ModeChat').IsChecked) { Load-Chat }
    (N 'UndoButton').IsEnabled = [bool]$m -and -not $script:chg -and $m.Meta -and ((($m.Meta."prev_$($m.Layout)") -and ([string]$m.Meta."prev_$($m.Layout)".file -eq $m.File.Name)) -or ($m.Meta.prev -and ([string]$m.Meta.prev.file -eq $m.File.Name))) -and (Test-Path (Join-Path (Join-Path $m.File.DirectoryName 'Previous') $m.File.Name))
    if (-not $m) { $media.Stop(); $media.Source = $null; (N 'TitleText').Text = ''; (N 'KindText').Text = ''; (N 'StructText').Text = ''; (N 'WhyText').Text = ''; (N 'StoryText').Text = ''; (N 'WatchHead').Text = 'Watch'; return }
    $meta = $m.Meta
    Set-EmojiText (N 'TitleText') $(if ($m.Title) { $m.Title } else { "Highlight $([int]$m.Rank) (no headline yet)" }) 17
    (N 'KindText').Text = "$($m.Kind), $($m.Tag -replace 'x', ':'). From highlight $([int]$m.Rank) of the $($m.Rec) stream, at $($m.At). Made $($m.File.LastWriteTime.ToString('ddd h:mm tt')), $('{0:N0}' -f ($m.File.Length / 1MB)) MB."
    (N 'StructText').Text = if ($m.Ai -and $m.Layout -eq 'alt') { "Made free-hand by the AI editor with its own editing commands, no template. The editor, chat and markers cannot change this one.`n" + $(if ($meta -and $meta.freeNote) { [string]$meta.freeNote + "`n" } else { '' }) + $(if ($meta -and $meta.freeSteps) { 'How it was built: ' + ((@($meta.freeSteps | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join '; ') + '.' } else { '' }) + $(if ($meta -and $meta.freeWishes) { "`nIt still wanted: " + ((@($meta.freeWishes | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join ' ') } else { '' }) }
        elseif ($m.Ai) { "The AI editor's own cut of this moment, made by its own judgement.`n" + $(if ($meta -and $meta.aiNote) { [string]$meta.aiNote + "`n" } else { '' }) + $(if ($meta -and $meta.structureMix) { [string]$meta.structureMix } else { '' }) + $(if ($meta -and $meta.aiWishes) { "`nIt also wanted, but has no tool for yet: " + ((@($meta.aiWishes | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join ' ') } else { '' }) }
        elseif ($m.Layout -eq 'mix') { $(if ($meta -and $meta.structureMix) { [string]$meta.structureMix } else { 'One clip that switches between the formats you ticked.' }) + $(if ($meta -and $meta.shotsNote) { "`n" + [string]$meta.shotsNote } else { '' }) }
                             elseif ($m.Layout -eq 'alt') { $(if ($meta -and $meta.altWhy) { 'A second way to cut the same moment: ' + [string]$meta.altWhy + "`n" } else { 'A second way to cut the same moment.' + "`n" }) + $(if ($meta -and $meta.structureAlt) { [string]$meta.structureAlt } else { '' }) }
                             elseif ($m.Layout -eq 'hook' -and $meta -and $meta.structure) { [string]$meta.structure } elseif ($m.Layout -eq 'hook') { 'Hook, bridge, re-hook, payoff, resolution. Timings were not recorded for this one; make it again to see them.' } elseif ($m.Layout -eq 'story') { 'The whole highlight: camera on top, full screen around the big moment.' } else { 'The whole highlight in this layout, start to finish.' }
    (N 'WhyText').Text = if ($meta -and $meta.why) { [string]$meta.why } elseif ($meta -and $meta.reason) { [string]$meta.reason } else { 'Not recorded.' }
    (N 'StoryText').Text = if ($meta -and $meta.story) { [string]$meta.story } else { 'None written. Add one under Review clips.' }
    (N 'SaveButton').Content = if ($m.Saved) { 'Saved (save again)' } else { 'Save: ready to post' }
    (N 'WatchHead').Text = "Watch: $($m.Kind)"
    Set-Status ''
    $media.Stop(); $script:playing = $false; (N 'PlayButton').Content = 'Play'
    $media.Source = [Uri]$m.File.FullName; $media.Play(); $media.Pause()
}

# ---------- behaviour ----------
$media = N 'Media'; $seek = N 'Seek'
$media.Add_MediaOpened({ if ($media.NaturalDuration.HasTimeSpan) { $seek.Maximum = $media.NaturalDuration.TimeSpan.TotalSeconds }; (N 'MediaNote').Text = '' })
$media.Add_MediaFailed({ param($src, $e) (N 'MediaNote').Text = "This video can't be played here. Use Show file instead.`n$($e.ErrorException.Message)" })
$media.Add_MediaEnded({ $media.Pause(); $script:playing = $false; (N 'PlayButton').Content = 'Play' })
(N 'PlayButton').Add_Click({
    if ($script:playing) { $media.Pause(); $script:playing = $false; (N 'PlayButton').Content = 'Play' }
    else { if ($media.NaturalDuration.HasTimeSpan -and $media.Position -ge $media.NaturalDuration.TimeSpan - [TimeSpan]::FromMilliseconds(300)) { $media.Position = [TimeSpan]::Zero }; $media.Play(); $script:playing = $true; (N 'PlayButton').Content = 'Pause'
        if ($script:cur -and -not $script:cur.Seen) { try { Set-ClipSeen $script:cur.File; $script:cur.Seen = $true; $script:seenDirty = $true } catch { Add-SilentError $_ } } }
})
$seek.Add_PreviewMouseLeftButtonDown({ $script:drag = $true })
$seek.Add_PreviewMouseLeftButtonUp({ $media.Position = [TimeSpan]::FromSeconds($seek.Value); $script:drag = $false })
$seek.Add_ValueChanged({ if ($script:drag) { $media.Position = [TimeSpan]::FromSeconds($seek.Value) } })
(N 'List').Add_SelectionChanged({ if ($script:quiet) { return }; $it = (N 'List').SelectedItem; if ($it) { Show-Clip $it.Tag } })
foreach ($n in 'FAll', 'FNew', 'FSaved') { (N $n).Add_Click({ Refresh-List -Force }) }
(N 'SaveButton').Add_Click({
    $m = $script:cur; if (-not $m) { return }
    New-Item -ItemType Directory -Force $posted | Out-Null
    $name = Get-SavedName $m; Copy-Item $m.File.FullName (Join-Path $posted $name) -Force
    Set-Meta $m.Dir $m.Base @{ status = 'saved' }
    Write-Log "$($m.File.Name): saved to Posted as $name"
    Refresh-List -Force; Set-Status "Saved as `"$name`" in:`n$posted"
})
(N 'EditButton').Add_Click({
    $m = $script:cur; if (-not $m) { return }
    try { $media.Pause(); $script:playing = $false; (N 'PlayButton').Content = 'Play' } catch { Add-SilentError $_ }
    try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-edit.txt'), $m.File.FullName); [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'editor') } catch { Set-Status 'The editor could not be opened.' }
    if (-not $Embedded) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Clip-Editor.ps1')`" -File `"$($m.File.FullName)`"" }
})
(N 'FolderButton').Add_Click({ if ($script:cur) { Start-Process explorer.exe "/select,`"$($script:cur.File.FullName)`"" } })
(N 'DeleteButton').Add_Click({
    $m = $script:cur; if (-not $m) { return }
    if ((N 'DeleteButton').Content -ne 'Press again to delete') { (N 'DeleteButton').Content = 'Press again to delete'; Set-Status 'This sends the file to the Recycle Bin. The source highlight is kept, so the clip can be made again.'; return }
    (N 'DeleteButton').Content = 'Delete clip'
    try {
        $media.Stop(); $media.Close(); $media.Source = $null
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($m.File.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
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
        $name = "$(if ($m.Title) { $m.Title } else { "Highlight $([int]$m.Rank)" }) ($($m.Kind))"
        $msg = Send-ClipToCapCut $m.File.FullName $name
        Set-Meta $m.Dir $m.Base @{ status = 'capcut' }; Write-Log "$($m.File.Name): sent to CapCut as made"
        Set-Status $msg
    } catch { Write-Log "send to CapCut failed for $($m.File.Name): $($_.Exception.Message)"; Set-Status "It could not be sent to CapCut: $($_.Exception.Message)" }
})
# ---------- ask for changes ----------
$script:chg = $null
function Set-AskHint {
    $ok = $false; $ok = [bool]([Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User') -or [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine'))
    if (-not $ok) { try { $ok = [bool](Get-ClaudeCliStatus).LoggedIn } catch { Add-SilentError $_ } }
    (N 'AskHint').Text = if ($ok) { 'Say it your own way: "make the headline about the cop", "start a bit earlier", "yellow captions". Claude works out the change and the clip is made again.' }
                         else { 'Claude is not connected, so keep it simple: "headline: ...", "re-hook: ...", "yellow captions", "no captions", "shorter", "start 5 seconds earlier", "payoff 2 seconds later", "end sooner". Connect Claude on the Home tab to ask in your own words.' }
}
function Start-Change([switch]$UndoIt, [string]$Text) {
    $m = $script:cur; if (-not $m -or $script:chg -or $script:job) { return $false }
    $ask = if ($Text) { $Text.Trim() } else { ([string](N 'AskBox').Text).Trim() }
    if (-not $UndoIt -and -not $ask) { Set-Status 'Type what you want changed first.'; return $false }
    # let go of the video so the new version can replace it
    try { $media.Stop(); $media.Close(); $media.Source = $null } catch { Add-SilentError $_ }
    $script:playing = $false; (N 'PlayButton').Content = 'Play'
    $res = Join-Path $tmp ("change-" + [Guid]::NewGuid().ToString('N') + '.json'); $askFile = "$res.ask.txt"
    [IO.File]::WriteAllText($askFile, $ask, (New-Object Text.UTF8Encoding($false)))
    # the request travels in a file, so quotes and line breaks in it cannot break the command
    $direct = (-not $UndoIt -and $ask.StartsWith('{'))      # settings written by the chat editor itself: used as they are
    $planFile = "$res.plan.json"; if ($direct) { [IO.File]::WriteAllText($planFile, $ask, (New-Object Text.UTF8Encoding($false))) }
    $cmd = "& '$((Join-Path $PSScriptRoot 'Change-Clip.ps1') -replace "'", "''")' -File '$($m.File.FullName -replace "'", "''")' -ResultFile '$res' " + $(if ($UndoIt) { '-Undo' } elseif ($direct) { "-PlanFile '$planFile'" } else { "-Ask ([IO.File]::ReadAllText('$askFile'))" })
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"$cmd`""
    $script:chg = @{ Proc = $proc; Clip = $m; Result = $res; AskFile = $askFile; Undo = [bool]$UndoIt; Started = Get-Date; FromChat = [bool]$Text }
    (N 'AskButton').IsEnabled = $false; (N 'UndoButton').IsEnabled = $false
    (N 'MediaNote').Text = if ($UndoIt) { 'Going back to the earlier version...' } else { 'Making the clip again with your change...' }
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
    $b = New-Object Windows.Controls.Border; $b.CornerRadius = New-Object Windows.CornerRadius 11; $b.Padding = New-Object Windows.Thickness 10, 7, 10, 8; $b.MaxWidth = 288
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $text; $t.TextWrapping = 'Wrap'; $t.FontSize = 12.5; $t.LineHeight = 17
    if ($who -eq 'user') { $b.Background = $brushes.ConvertFromString('#FF0A6BEB'); $t.Foreground = [Windows.Media.Brushes]::White; $b.HorizontalAlignment = 'Right'; $b.Margin = New-Object Windows.Thickness 30, 0, 0, 8 }
    else { $b.Background = $brushes.ConvertFromString($c.Track); $b.HorizontalAlignment = 'Left'; $b.Margin = New-Object Windows.Thickness 0, 0, 30, 8; if ($who -eq 'note') { $t.Opacity = 0.7 } }
    if ($apply) {
        $sp = New-Object Windows.Controls.StackPanel; [void]$sp.Children.Add($t)
        $btn = New-Object Windows.Controls.Button; $btn.Style = $win.FindResource('Pill'); $btn.Height = 30; $btn.FontSize = 12; $btn.Margin = New-Object Windows.Thickness 0, 8, 0, 0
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
    if (-not $hist) { [void](Add-Bubble 'Ask about this clip, or tell Opus to change it: "start 5 seconds earlier", "new headline about the cop", "yellow captions". It makes those edits itself and you can undo them. Zooms, sounds and music it explains for CapCut. It sees the settings, what is said and six frames, not the video. Answers take up to a minute.' 'note') }
    $last = $hist.Count - 1; $k = 0
    foreach ($h in $hist) {
        $txt = ([string]$h.text) -replace '\s*\(You told Clip Studio to do this: .*\)\s*$', ''
        $who = if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' }
        [void](Add-Bubble ($txt -replace '^\[Clip Studio\]\s*', '') $who $(if ($k -eq $last) { [string]$h.apply } else { '' })); $k++     # only the newest suggestion keeps its button
    }
    if ($script:chat -and $script:chat.ClipFile -eq $m.File.FullName) { [void](Add-Bubble $script:chat.Text 'user'); $script:chatWait = Add-Bubble 'Opus is thinking...' 'note' }
}
function Set-Mode {
    $chatOn = [bool](N 'ModeChat').IsChecked
    (N 'ChatCard').Visibility = if ($chatOn) { 'Visible' } else { 'Collapsed' }
    (N 'InfoCard').Visibility = if ($chatOn) { 'Collapsed' } else { 'Visible' }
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
    [void](Add-Bubble $text 'user'); $script:chatWait = Add-Bubble 'Opus is thinking...' 'note'
}
(N 'ModeInfo').Add_Click({ Set-Mode }); (N 'ModeChat').Add_Click({ Set-Mode })
(N 'ChatSend').Add_Click({ Start-Chat })
(N 'ChatBox').Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Return') { $e.Handled = $true; Start-Chat } })
(N 'ChatClear').Add_Click({ $m = $script:cur; if (-not $m -or $script:chat) { return }; Remove-Item (Get-ChatFile $m) -Force -ErrorAction SilentlyContinue; Load-Chat })
$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(250); $script:tick = 0
$timer.Add_Tick({
    if ($script:chg -and $script:chg.Proc.HasExited) {
        $ch = $script:chg; $script:chg = $null; $r = $null
        try { $r = Get-Content $ch.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
        Remove-Item $ch.Result, $ch.AskFile -Force -ErrorAction SilentlyContinue
        (N 'MediaNote').Text = ''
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
    function Leave-Page { try { $media.Stop(); $media.Close(); $media.Source = $null; $script:playing = $false; (N 'PlayButton').Content = 'Play' } catch { Add-SilentError $_ } }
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
