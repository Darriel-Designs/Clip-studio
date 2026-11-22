# Stages: one recording, shown as the seven stages every clip goes through.
#   the rail        Understand, Story, Cut, Look, Sound, Check, Post: what each did, and how it knows
#   the clips       one row per clip with a dot per stage, then the moments that were held back
#   Needs you       whatever is waiting for you, and why
#   one stage       picked on the rail: what it does, what it refuses to pass on, what is not built yet, and its work
#                   (the kept and held-back moments at Story, every check's result at Check, the songs at Understand)
#   one clip        its history: each thing a stage did to it, why, and who decided (measured, the rules, the AI, you)
# The page READS (Stages.ps1 works everything out from the notes the steps already keep). What it writes is only ever
# your own call, recorded in the history as you: at Story, hold a moment back or keep it again (Set-ClipStoryChoice);
# on a clip's page, send it back to a stage with a note (Send-Back.ps1, in its own process; the AI is never called)
# or pass it for posting though Check stopped it (Set-ClipPostAnyway).
# To draw the send-back card filled in:  $env:CLIP_PREVIEW_NOTE = 'shorter'   and   $env:CLIP_PREVIEW_SENDSTAGE = 'cut'
# To draw a chosen view without the app:  $env:CLIP_PREVIEW_STAGE = 'check'   or   $env:CLIP_PREVIEW_CLIP = '1'
# (and CLIP_PREVIEW_REC = '2' for the second newest recording, CLIP_PREVIEW_OPEN = '1' to unfold the lists of checks)
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Stages.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$inv = [Globalization.CultureInfo]::InvariantCulture
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [stages] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$tmp = Join-Path $env:TEMP 'clip-review'; New-Item -ItemType Directory -Force (Join-Path $tmp 'made-thumbs') | Out-Null
$ffmpeg = $null; try { $ffmpeg = Get-ClipFfmpeg } catch { Add-SilentError $_ }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$iconFont = 'Segoe Fluent Icons, Segoe MDL2 Assets'
$NS = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'"
$StageIcon = @{ understand = 'E7B3'; story = 'E8FD'; cut = 'E8C6'; look = 'E790'; sound = 'E767'; check = 'E9D5'; post = 'E724' }
$WhoWord = @{ 'measured' = 'Measured'; 'the rules' = 'The rules'; 'the AI' = 'The AI chose'; 'you' = 'You' }
$stageList = @(Get-StageList)
$linkColour = $(if ($light) { $c.Accent } else { $c.Focus })

# one step of the rail: the node, the line on to the next step, and three lines of words
$railXaml = ''; $k = 0
foreach ($s in $stageList) {
    $line = if ($k -lt $stageList.Count - 1) { "<Border x:Name=`"Line_$($s.id)`" Height=`"2`" CornerRadius=`"1`" VerticalAlignment=`"Top`" Margin=`"48,19,-8,0`" Background=`"$($c.Hair)`"/>" } else { '' }
    $railXaml += @"
            <RadioButton x:Name="Rail_$($s.id)" Grid.Column="$k" GroupName="rail" Tag="$($s.id)" Style="{StaticResource RailPick}" AutomationProperties.Name="$($s.title)" ToolTip="$([Security.SecurityElement]::Escape($s.does))">
              <Grid>$line
                <StackPanel>
                  <Border x:Name="Node_$($s.id)" Width="40" Height="40" HorizontalAlignment="Left"/>
                  <TextBlock Text="$($s.title)" FontSize="16" FontWeight="SemiBold" Margin="0,12,0,0"/>
                  <TextBlock x:Name="RH_$($s.id)" Text="" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0"/>
                  <TextBlock x:Name="RS_$($s.id)" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" Margin="0,2,0,0"/>
                </StackPanel>
              </Grid>
            </RadioButton>

"@
    $k++
}
# the four stages a clip can be sent back to, as picks on its history page
$sendPicks = (@('cut', 'look', 'sound', 'check') | ForEach-Object { "                  <RadioButton x:Name=`"Send_$_`" GroupName=`"sendstage`" Tag=`"$_`" Style=`"{StaticResource Pick}`" Padding=`"12,5`" Margin=`"0,0,6,6`" AutomationProperties.Name=`"Send it back to $(Get-StageTitle $_)`"><TextBlock Text=`"$(Get-StageTitle $_)`" FontSize=`"13`" FontWeight=`"SemiBold`"/></RadioButton>" }) -join "`r`n"
$dotHeads = (@('cut', 'look', 'sound', 'check', 'post') | ForEach-Object { $i = [array]::IndexOf(@('cut', 'look', 'sound', 'check', 'post'), $_) + 2; "<TextBlock Grid.Column=`"$i`" Text=`"$(Get-StageTitle $_)`" FontSize=`"12`" Foreground=`"$($c.Sub)`" HorizontalAlignment=`"Center`"/>" }) -join ''

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Stages" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>

  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="16">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background>
    </Border>
    <StackPanel x:Name="Page" Margin="26,20,26,22" Width="1150">

      <!-- nothing to show yet -->
      <Border x:Name="EmptyView" Style="{StaticResource Group}" Height="360" Visibility="Collapsed"/>

      <!-- one recording -->
      <StackPanel x:Name="RecView">
        <Grid Margin="4,0,0,16">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel>
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="Stages" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Center"/>
              <TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="8" Foreground="$($c.Faint)" VerticalAlignment="Center" Margin="8,1,8,0"/>
              <TextBlock x:Name="Crumb" Text="" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center"/>
            </StackPanel>
            <TextBlock x:Name="RecTitle" Text="" Style="{StaticResource Title}" Margin="0,4,0,0"/>
            <TextBlock x:Name="RecSub" Text="" Style="{StaticResource Sub}" FontSize="13" Margin="0,4,0,0"/>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
            <StackPanel x:Name="RecPick" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,16,0">
              <Button x:Name="PrevRec" Style="{StaticResource Round}" AutomationProperties.Name="A newer recording" ToolTip="A newer recording"><TextBlock Text="&#xE76B;" FontFamily="$iconFont" FontSize="11" Margin="0,3,0,0"/></Button>
              <TextBlock x:Name="RecCount" Text="" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="8,0"/>
              <Button x:Name="NextRec" Style="{StaticResource Round}" AutomationProperties.Name="An older recording" ToolTip="An older recording"><TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="11" Margin="0,3,0,0"/></Button>
            </StackPanel>
            <Button x:Name="FolderButton" Tag="&#xE838;" Style="{StaticResource Pill}" Content="Open its folder" Margin="0,0,8,0" ToolTip="The folder this recording's clips are kept in."/>
            <Button x:Name="NextButton" Tag="&#xE768;" Style="{StaticResource Blue}" Content="Watch on Made clips"/>
          </StackPanel>
        </Grid>

        <!-- the rail -->
        <Border Style="{StaticResource Group}" Padding="16,16,16,12">
          <StackPanel>
            <Grid Margin="8,0,8,8">
              <Grid.ColumnDefinitions><ColumnDefinition Width="2*"/><ColumnDefinition Width="5*"/></Grid.ColumnDefinitions>
              <Grid Margin="0,0,16,0"><Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="THE WHOLE RECORDING" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)"/><Border Grid.Column="1" Style="{StaticResource Hair}" Margin="12,1,0,0" VerticalAlignment="Center"/></Grid>
              <Grid Grid.Column="1" Margin="8,0,0,0"><Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="EACH CLIP, ON ITS OWN" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)"/><Border Grid.Column="1" Style="{StaticResource Hair}" Margin="12,1,0,0" VerticalAlignment="Center"/></Grid>
            </Grid>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
$railXaml
            </Grid>
          </StackPanel>
        </Border>

        <!-- the clips, and what needs you -->
        <Grid Margin="0,16,0,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="376"/></Grid.ColumnDefinitions>
          <Border Style="{StaticResource Group}" Padding="0,12,0,4">
            <StackPanel>
              <Grid Margin="16,0,16,10">
                <Grid.ColumnDefinitions><ColumnDefinition Width="44"/><ColumnDefinition Width="*"/><ColumnDefinition Width="46"/><ColumnDefinition Width="46"/><ColumnDefinition Width="46"/><ColumnDefinition Width="46"/><ColumnDefinition Width="46"/><ColumnDefinition Width="12"/><ColumnDefinition Width="190"/><ColumnDefinition Width="16"/></Grid.ColumnDefinitions>
                <TextBlock x:Name="ClipsHead" Grid.ColumnSpan="2" Text="Clips" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Sub)"/>
                $dotHeads
                <TextBlock Grid.Column="8" Text="Where it is now" FontSize="12" Foreground="$($c.Sub)"/>
              </Grid>
              <ListBox x:Name="ClipList" Background="Transparent" BorderThickness="0" Padding="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.VerticalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource StageRow}"/>
              <Border x:Name="ClipsEmpty" Height="200" Visibility="Collapsed"/>
            </StackPanel>
          </Border>
          <StackPanel Grid.Column="2">
            <Border Style="{StaticResource Group}" Padding="16,12,16,16">
              <StackPanel>
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="Needs you" FontSize="17" FontWeight="SemiBold" VerticalAlignment="Center"/>
                  <Border x:Name="NeedsBadge" HorizontalAlignment="Right" VerticalAlignment="Center" MinWidth="24" Height="24" CornerRadius="12" Padding="7,0" BorderThickness="1" BorderBrush="$($c.Bad)" Background="$(Get-ClipTint $c.Bad)">
                    <TextBlock x:Name="NeedsN" Text="0" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Bad)" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
                </Grid>
                <StackPanel x:Name="NeedsList"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource Group}" Padding="16,12,16,12" Margin="0,16,0,0">
              <StackPanel>
                <TextBlock Text="What was understood" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Sub)" Margin="0,0,0,4"/>
                <StackPanel x:Name="Facts"/>
              </StackPanel>
            </Border>
          </StackPanel>
        </Grid>

        <!-- the stage picked on the rail -->
        <Border x:Name="Detail" Style="{StaticResource Group}" Padding="20,16,20,20" Margin="0,16,0,0">
          <StackPanel>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Border Width="40" Height="40" CornerRadius="12" Background="$($c.Sel)" Margin="0,0,12,0"><TextBlock x:Name="DetailIcon" Text="" FontFamily="$iconFont" FontSize="18" Foreground="$linkColour" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
              <StackPanel Grid.Column="1" VerticalAlignment="Center">
                <StackPanel Orientation="Horizontal"><TextBlock x:Name="DetailTitle" Text="" FontSize="20" FontFamily="$($c.FontDisplay)" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,12,0"/><Border x:Name="DetailChip" VerticalAlignment="Center"/></StackPanel>
                <TextBlock x:Name="DetailDoes" Text="" Style="{StaticResource Sub}" FontSize="13" Margin="0,2,0,0"/>
              </StackPanel>
              <TextBlock x:Name="DetailScope" Grid.Column="2" Text="" Style="{StaticResource Sub}" VerticalAlignment="Top" Margin="16,4,0,0"/>
            </Grid>
            <Grid Margin="0,16,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="24"/><ColumnDefinition Width="*"/><ColumnDefinition Width="24"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <StackPanel>
                <TextBlock Text="WHAT IT DID HERE" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)"/>
                <TextBlock x:Name="DetailDid" Text="" FontSize="13" TextWrapping="Wrap" LineHeight="19" Margin="0,6,0,0"/>
              </StackPanel>
              <StackPanel Grid.Column="2">
                <TextBlock Text="HOW IT KNOWS" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)"/>
                <TextBlock x:Name="DetailKnows" Text="" FontSize="13" TextWrapping="Wrap" LineHeight="19" Margin="0,6,0,0"/>
              </StackPanel>
              <StackPanel Grid.Column="4">
                <TextBlock Text="IT REFUSES TO PASS ON" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)"/>
                <TextBlock x:Name="DetailRefuses" Text="" FontSize="13" TextWrapping="Wrap" LineHeight="19" Margin="0,6,0,0"/>
                <TextBlock Text="NOT HERE YET" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)" Margin="0,12,0,0"/>
                <TextBlock x:Name="DetailNotYet" Text="" FontSize="13" Foreground="$($c.Warn)" TextWrapping="Wrap" LineHeight="19" Margin="0,6,0,0"/>
              </StackPanel>
            </Grid>
            <Border Style="{StaticResource Hair}" Margin="0,20,0,16"/>
            <StackPanel x:Name="StageBody"/>
          </StackPanel>
        </Border>
      </StackPanel>

      <!-- one clip: how it was made -->
      <StackPanel x:Name="ClipView" Visibility="Collapsed">
        <Grid Margin="4,0,0,16">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel Margin="0,0,16,0">
            <StackPanel Orientation="Horizontal">
              <Button x:Name="CrumbBack" Style="{StaticResource Link}" Content="Stages" FontWeight="Normal" VerticalAlignment="Center" ToolTip="Back to the recording's stages"/>
              <TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="8" Foreground="$($c.Faint)" VerticalAlignment="Center" Margin="8,1,8,0"/>
              <TextBlock x:Name="ClipCrumbRec" Text="" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Center"/>
              <TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="8" Foreground="$($c.Faint)" VerticalAlignment="Center" Margin="8,1,8,0"/>
              <TextBlock x:Name="ClipCrumb" Text="" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center" MaxWidth="420" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
            <TextBlock x:Name="ClipTitle" Text="" Style="{StaticResource Title}" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
            <Button x:Name="BackButton" Tag="&#xE72B;" Style="{StaticResource Pill}" Content="All stages" Margin="0,0,8,0"/>
            <Button x:Name="ClipFolderButton" Tag="&#xE838;" Style="{StaticResource Pill}" Content="Open its folder" Margin="0,0,8,0"/>
            <Button x:Name="ClipNextButton" Tag="&#xE768;" Style="{StaticResource Blue}" Content="Watch it on Made clips"/>
          </StackPanel>
        </Grid>
        <Grid Margin="4,0,0,16">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel x:Name="MiniRail" Orientation="Horizontal"/>
          <TextBlock x:Name="ClipWhere" Grid.Column="1" Text="" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
        </Grid>
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="244"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="316"/></Grid.ColumnDefinitions>
          <Border Style="{StaticResource Group}" Padding="12" VerticalAlignment="Top">
            <StackPanel>
              <Border x:Name="ClipThumb" HorizontalAlignment="Center"/>
              <WrapPanel x:Name="VersionChips" Margin="0,12,0,0"/>
              <TextBlock x:Name="VersionNote" Text="" Style="{StaticResource Sub}" Margin="0,4,0,0" LineHeight="17"/>
              <Border Style="{StaticResource Hair}" Margin="0,12,0,12"/>
              <TextBlock Text="Who decided what" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Sub)" Margin="0,0,0,8"/>
              <StackPanel x:Name="WhoLegend"/>
            </StackPanel>
          </Border>
          <Border Grid.Column="2" Style="{StaticResource Group}" Padding="20,16,20,8" VerticalAlignment="Top">
            <StackPanel>
              <Grid Margin="0,0,0,16"><TextBlock Text="How this clip was made" FontSize="17" FontWeight="SemiBold"/><TextBlock Text="oldest first" Style="{StaticResource Sub}" HorizontalAlignment="Right" VerticalAlignment="Center"/></Grid>
              <StackPanel x:Name="Timeline"/>
            </StackPanel>
          </Border>
          <StackPanel Grid.Column="4">
            <Border Style="{StaticResource Group}" Padding="16,12,16,8">
              <StackPanel>
                <TextBlock Text="Where it is now" FontSize="17" FontWeight="SemiBold" Margin="0,0,0,8"/>
                <StackPanel x:Name="NowList"/>
              </StackPanel>
            </Border>
            <Border x:Name="SendCard" Style="{StaticResource Group}" Padding="16,12,16,14" Margin="0,16,0,0">
              <StackPanel>
                <TextBlock Text="Send it back" FontSize="17" FontWeight="SemiBold"/>
                <TextBlock x:Name="SendHint" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" LineHeight="17" Margin="0,4,0,0"/>
                <TextBlock Text="WHICH STAGE DOES ITS PART AGAIN" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)" Margin="0,12,0,6"/>
                <WrapPanel>
$sendPicks
                </WrapPanel>
                <TextBlock x:Name="SendWhat" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" LineHeight="17" Margin="0,2,0,0"/>
                <TextBlock Text="YOUR NOTE" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)" Margin="0,12,0,6"/>
                <TextBox x:Name="SendNote" Style="{StaticResource Txt}" FontSize="13" AcceptsReturn="True" Height="72" VerticalScrollBarVisibility="Auto" MaxLength="600" AutomationProperties.Name="Your note" ToolTip="Say what you want, in your own words. It is kept with the clip whatever happens."/>
                <Grid Margin="0,12,0,0">
                  <Button x:Name="SendButton" Tag="&#xE72C;" Style="{StaticResource Pill}" Content="Send it back" HorizontalAlignment="Left" ToolTip="Sets the version there is now aside (it is never deleted), then that stage does its part again and the stages after it run again. The AI is not called."/>
                  <Button x:Name="PassButton" Style="{StaticResource Link}" Content="Pass it anyway" HorizontalAlignment="Right" VerticalAlignment="Center" Visibility="Collapsed" ToolTip="Your call: lets this clip go on to Post though Check stopped it. It is written in the clip's history as yours."/>
                </Grid>
                <TextBlock x:Name="SendStatus" Text="" FontSize="12" TextWrapping="Wrap" LineHeight="17" Margin="0,10,0,0" Visibility="Collapsed"/>
              </StackPanel>
            </Border>
          </StackPanel>
        </Grid>
      </StackPanel>
    </StackPanel>
  </Grid>
</Window>
"@

$win = [Windows.Markup.XamlReader]::Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
function Esc([string]$s) { $s = [string]$s; if ($s.StartsWith('{')) { $s = '{}' + $s }; return [Security.SecurityElement]::Escape($s) }
function New-Xaml([string]$x) { return [Windows.Markup.XamlReader]::Parse($x) }
function Get-Brush([string]$colour) { return (New-Object Windows.Media.BrushConverter).ConvertFromString($colour) }
function Fmt([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Get-TimeWord([string]$at, [switch]$Day) {
    if (-not $at) { return '' }
    try { $d = [DateTime]::Parse($at, $inv); return $(if ($Day) { $d.ToString('ddd d MMM, ', $inv) } else { '' }) + $d.ToString('h:mm tt', $inv).ToLower() } catch { return '' }
}
# Post waits for your yes: that is "ready" (green), not a fault. Everything else is drawn as the record says.
function Get-DrawState([string]$id, [string]$state) { if ($id -eq 'post' -and $state -eq 'needs you') { return 'ready' }; return $state }
function Go-Page([string]$name) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), $name) } catch { Add-SilentError $_ } }
function Set-Empty([string]$name, [string]$code = '', [string]$line = '', [string]$sub = '') {
    $box = N $name
    if (-not $line) { $box.Child = $null; $box.Visibility = 'Collapsed'; return }
    try { $box.Child = New-Xaml (Get-ClipEmptyXaml $c $code $(if ($line.StartsWith('{')) { '{}' + $line } else { $line }) $(if ($sub.StartsWith('{')) { '{}' + $sub } else { $sub })) } catch { Add-SilentError $_ }
    $box.Visibility = 'Visible'
}
function Get-Thumb($file) {
    if (-not $file) { return $null }
    $t = Join-Path (Join-Path $tmp 'made-thumbs') ("{0}-{1}-540.jpg" -f $file.BaseName, $file.LastWriteTime.Ticks)
    if (-not (Test-Path -LiteralPath $t) -and $ffmpeg) { try { [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '1', '-i', $file.FullName, '-frames:v', '1', '-update', '1', '-vf', 'scale=-2:540', '-q:v', '4', $t) 'Normal') } catch { Add-SilentError $_ } }
    if (Test-Path -LiteralPath $t) { return $t }; return $null
}
function Get-ThumbXaml($file, [int]$w, [int]$h, [int]$r = 6) {
    $t = Get-Thumb $file
    $img = if ($t) { "<Image Source='$(Esc $t)' Width='$w' Height='$h' Stretch='UniformToFill' RenderOptions.BitmapScalingMode='HighQuality'><Image.Clip><RectangleGeometry Rect='0,0,$w,$h' RadiusX='$r' RadiusY='$r'/></Image.Clip></Image>" } else { '' }
    return (Get-ClipThumbXaml $c $w $h $img $r)
}
function Get-ClipName($clip) { if ($clip.Title) { return $clip.Title }; return "Clip $($clip.Rank) (no headline yet)" }
function Get-ClipSubLine($clip) {
    $bits = @(); if ($clip.Length -gt 0) { $bits += (Fmt $clip.Length) }
    if ($clip.Song -and [string]$clip.Song.title) { $bits += [string]$clip.Song.title; if ([string]$clip.Song.artist) { $bits += [string]$clip.Song.artist } } elseif ($clip.At) { $bits += "at $($clip.At) of the recording" }
    return ($bits -join "  $([char]0xB7)  ")
}
# Where a clip is now, in a few words and a colour: the first stage that is not done.
function Get-ClipWhere($clip) {
    $id = [string]$clip.Stage; $stg = $clip.Stages.$id; $state = [string]$stg.state; $title = Get-StageTitle $id
    if ($id -eq 'post' -and $state -eq 'done') { return @{ Head = 'Saved to post'; Colour = $linkColour; Sub = 'It is on the Post page.' } }
    if ($id -eq 'post' -and $state -eq 'needs you') { return @{ Head = 'Ready to post'; Colour = $c.Good; Sub = ([string]$clip.Stages.check.line) } }
    if ($state -eq 'needs you') { return @{ Head = $(if ($id -eq 'check') { 'Stopped at Check' } else { "Needs you at $title" }); Colour = $c.Bad; Sub = ([string]$stg.line) } }
    if ($state -eq 'to do again') { return @{ Head = "Sent back to $title"; Colour = $c.Warn; Sub = ([string]$stg.line) } }
    if ($state -eq 'held') { return @{ Head = "Held at $title"; Colour = $c.Warn; Sub = ([string]$stg.line) } }
    return @{ Head = "Waiting for $title"; Colour = $c.Text; Sub = ([string]$stg.line) }
}
function Get-WhoChip([string]$who) { return (Get-ClipStateChipXaml $c $(if ($WhoWord.ContainsKey($who)) { $WhoWord[$who] } else { $who }) $who) }
# A label on the left and words on the right: the rows of a moment, a song, a fact.
function Get-PairXaml([string]$label, [string]$text, [string]$colour = '', [int]$labelWidth = 128) {
    return "<Grid Margin='0,3,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='$labelWidth'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
           "<TextBlock Text='$(Esc $label)' FontSize='12' Foreground='$($c.Faint)' Margin='0,1,0,0'/><TextBlock Grid.Column='1' Text='$(Esc $text)' FontSize='13' Foreground='$(if ($colour) { $colour } else { $c.Sub })' TextWrapping='Wrap' LineHeight='18'/></Grid>"
}
function Get-SectionHeadXaml([string]$text, [string]$margin = '0,0,0,8') { return "<TextBlock $NS Text='$(Esc $text)' FontSize='11' FontWeight='SemiBold' Foreground='$($c.Faint)' Margin='$margin'/>" }
function Get-QuietXaml([string]$text, [string]$colour = '') { return "<TextBlock $NS Text='$(Esc $text)' FontSize='13' Foreground='$(if ($colour) { $colour } else { $c.Sub })' TextWrapping='Wrap' LineHeight='19'/>" }
# What a history line says, without the version's name in front when a chip already names the version.
function Get-LineWhat($h) {
    $what = [string]$h.what
    if ([string]$h.layout) { $lab = (Get-StageLayoutLabel ([string]$h.layout)) + ': '; if ($what.StartsWith($lab)) { $what = $what.Substring($lab.Length); if ($what) { $what = $what.Substring(0, 1).ToUpper() + $what.Substring(1) } } }
    return $what
}

$script:recs = @(); $script:recIndex = 0; $script:data = $null; $script:stage = ''; $script:sig = ''; $script:clip = $null; $script:quiet = $false
$script:nextDo = $null; $script:clipNextDo = $null; $script:wantClip = $null; $script:resting = $null; $script:restSaid = ''

# The recordings that have clips or moments on record, newest first.
function Get-StageRecordings {
    $root = Get-HighlightsRoot
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    return @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'Posted' -and ((Test-Path -LiteralPath (Join-Path $_.FullName 'clips.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'moments.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'story.json'))) } | Sort-Object Name -Descending | ForEach-Object { $_.FullName })
}
function Get-DirSig([string]$dir) {
    $bits = @()
    foreach ($n in 'clips.json', 'moments.json', 'understanding.json', 'story.json') { $p = Join-Path $dir $n; if ([IO.File]::Exists($p)) { $bits += "$n=$([IO.File]::GetLastWriteTimeUtc($p).Ticks)" } }
    $f = Join-Path $dir 'Formatted'; if ([IO.Directory]::Exists($f)) { $bits += (@(Get-ChildItem -LiteralPath $f -File -Filter '*.mp4' -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name)=$($_.LastWriteTimeUtc.Ticks)" }) -join ',') }
    return ($bits -join ';')
}

# ---------- the recording ----------
function Show-Rail {
    $d = $script:data; $prevDone = $false
    foreach ($s in $stageList) {
        $r = $d.Rail.($s.id); $draw = Get-DrawState $s.id ([string]$r.state)
        (N "Node_$($s.id)").Child = New-Xaml (Get-ClipRailNodeXaml $c $draw ([string]$s.number))
        (N "RH_$($s.id)").Text = [string]$r.head; (N "RS_$($s.id)").Text = [string]$r.sub
        $look = Get-ClipStateLook $c $draw
        (N "RH_$($s.id)").Foreground = Get-Brush $(if ($draw -in 'needs you', 'ready', 'held') { $look.Colour } elseif ($draw -eq 'done') { $c.Text } else { $c.Sub })
        $ln = N "Line_$($s.id)"; if ($ln) { $ln.Background = Get-Brush $(if ($draw -eq 'done') { $c.Accent } else { $c.Hair }); $ln.Opacity = $(if ($draw -eq 'done') { 0.7 } else { 1.0 }) }
        (N "Rail_$($s.id)").ToolTip = "$($s.does) $(if ($s.id -eq $script:stage) { 'Shown below.' } else { 'Press to see its work below.' })"
    }
}
function New-ClipRow($clip) {
    $w = Get-ClipWhere $clip; $file = $clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $dots = ''; $k = 2
    foreach ($id in 'cut', 'look', 'sound', 'check', 'post') {
        $dots += "<Border Grid.Column='$k' HorizontalAlignment='Center' VerticalAlignment='Center' Background='Transparent' ToolTip='$(Esc ((Get-StageTitle $id) + ': ' + [string]$clip.Stages.$id.line))'>$((Get-ClipStageDotXaml $c (Get-DrawState $id ([string]$clip.Stages.$id.state))) -replace " xmlns='[^']+'", '')</Border>"; $k++
    }
    $x = "<Grid $NS><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/><ColumnDefinition Width='46'/><ColumnDefinition Width='46'/><ColumnDefinition Width='46'/><ColumnDefinition Width='46'/><ColumnDefinition Width='46'/><ColumnDefinition Width='12'/><ColumnDefinition Width='190'/><ColumnDefinition Width='16'/></Grid.ColumnDefinitions>" +
         "<Border HorizontalAlignment='Left' VerticalAlignment='Center'>$(Get-ThumbXaml $file 32 57)</Border>" +
         "<StackPanel Grid.Column='1' VerticalAlignment='Center' Margin='0,0,8,0'><TextBlock Text='$(Esc (Get-ClipName $clip))' FontSize='14' FontWeight='SemiBold' TextWrapping='Wrap' TextTrimming='CharacterEllipsis' LineHeight='18' MaxHeight='36'/><TextBlock Text='$(Esc (Get-ClipSubLine $clip))' FontSize='12' Foreground='$($c.Sub)' TextTrimming='CharacterEllipsis' Margin='0,2,0,0'/></StackPanel>" +
         $dots +
         "<StackPanel Grid.Column='8' VerticalAlignment='Center'><TextBlock Text='$(Esc $w.Head)' FontSize='13' FontWeight='SemiBold' Foreground='$($w.Colour)'/><TextBlock Text='$(Esc (Get-StageShort $w.Sub 70))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='16' MaxHeight='34' Margin='0,2,0,0'/></StackPanel>" +
         "<TextBlock Grid.Column='9' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid>"
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = New-Xaml $x; $li.Tag = $clip
    $li.ToolTip = 'See how this clip was made: every stage, and who decided what.'
    [Windows.Automation.AutomationProperties]::SetName($li, (Get-ClipName $clip))
    return $li
}
function Get-HeldTitle($h) {
    $kind = switch ([string]$h.kind) { 'during' { 'while the song plays' } 'after' { 'after the song' } 'pause' { 'where the song was stopped' } 'talk' { 'talk on its own' } default { [string]$h.kind } }
    return "A moment at $([string]$h.clock)$(if ($kind) { ", $kind" })"
}
function New-HeldRow($h) {
    $x = "<Grid $NS><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/><ColumnDefinition Width='12'/><ColumnDefinition Width='190'/><ColumnDefinition Width='16'/></Grid.ColumnDefinitions>" +
         "<Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Center' Background='$(Get-ClipTint $c.Warn)'><TextBlock Text='&#xE769;' FontFamily='$iconFont' FontSize='13' Foreground='$($c.Warn)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
         "<StackPanel Grid.Column='1' VerticalAlignment='Center' Margin='0,0,8,0'><TextBlock Text='$(Esc (Get-HeldTitle $h))' FontSize='14' FontWeight='SemiBold' Foreground='$($c.Sub)' TextTrimming='CharacterEllipsis'/><TextBlock Text='$(Esc ("Not made into a clip  $([char]0xB7)  nominated by $([string]$h.nominatedBy)"))' FontSize='12' Foreground='$($c.Faint)' TextTrimming='CharacterEllipsis' Margin='0,2,0,0'/></StackPanel>" +
         "<StackPanel Grid.Column='3' VerticalAlignment='Center'><TextBlock Text='$(if ($h.PSObject.Properties['keep'] -and $h.keep) { 'Kept by you: to be cut' } else { 'Held back at Story' })' FontSize='13' FontWeight='SemiBold' Foreground='$(if ($h.PSObject.Properties['keep'] -and $h.keep) { $c.Good } else { $c.Warn })'/><TextBlock Text='$(Esc (Get-StageShort ([string]$h.why) 64))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='16' MaxHeight='34' Margin='0,2,0,0'/></StackPanel>" +
         "<TextBlock Grid.Column='4' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid>"
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = New-Xaml $x; $li.Tag = 'held'
    $li.ToolTip = "$([string]$h.why) Press to see the Story stage."
    [Windows.Automation.AutomationProperties]::SetName($li, (Get-HeldTitle $h))
    return $li
}
function Get-WaitTitle($w) { if ($w.Title) { return $w.Title }; if ($w.Song -and [string]$w.Song.title) { return "The reaction to `"$([string]$w.Song.title)`", at $($w.Clock)" }; return "A moment at $($w.Clock)" }
# one moment of a run that is waiting after Story: picked, not cut yet
function New-WaitRow($w) {
    $col = if ($w.HeldByYou) { $c.Warn } else { $linkColour }
    $x = "<Grid $NS><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/><ColumnDefinition Width='12'/><ColumnDefinition Width='190'/><ColumnDefinition Width='16'/></Grid.ColumnDefinitions>" +
         "<Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Center' Background='$(Get-ClipTint $col)'><TextBlock Text='$(if ($w.HeldByYou) { '&#xE769;' } else { '&#xE8FD;' })' FontFamily='$iconFont' FontSize='13' Foreground='$col' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
         "<StackPanel Grid.Column='1' VerticalAlignment='Center' Margin='0,0,8,0'><TextBlock Text='$(Esc (Get-WaitTitle $w))' FontSize='14' FontWeight='SemiBold' TextTrimming='CharacterEllipsis'/><TextBlock Text='$(Esc ("$(Fmt $w.Length)  $([char]0xB7)  picked, not cut yet"))' FontSize='12' Foreground='$($c.Sub)' TextTrimming='CharacterEllipsis' Margin='0,2,0,0'/></StackPanel>" +
         "<StackPanel Grid.Column='3' VerticalAlignment='Center'><TextBlock Text='$(if ($w.HeldByYou) { 'Held back by you' } else { 'Waiting at Story' })' FontSize='13' FontWeight='SemiBold' Foreground='$col'/><TextBlock Text='$(if ($w.HeldByYou) { 'It will not be cut.' } else { 'It is cut when you say so.' })' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='16' Margin='0,2,0,0'/></StackPanel>" +
         "<TextBlock Grid.Column='4' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid>"
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = New-Xaml $x; $li.Tag = 'held'
    $li.ToolTip = 'Picked at Story; nothing is cut yet. Press to see the Story stage.'
    [Windows.Automation.AutomationProperties]::SetName($li, (Get-WaitTitle $w))
    return $li
}
function Show-Clips {
    $d = $script:data; $list = N 'ClipList'
    $script:quiet = $true; $list.Items.Clear()
    foreach ($w in $d.Waiting) { [void]$list.Items.Add((New-WaitRow $w)) }
    foreach ($cl in $d.Clips) { [void]$list.Items.Add((New-ClipRow $cl)) }
    foreach ($h in $d.Held) { [void]$list.Items.Add((New-HeldRow $h)) }
    $script:quiet = $false
    (N 'ClipsHead').Text = "$(if ($d.IsWaiting) { "$($d.Waiting.Count) to cut, " })$(if ($d.IsWaiting) { Get-StagePlural $d.Clips.Count 'earlier clip' } else { Get-StagePlural $d.Clips.Count 'clip' })$(if ($d.Held.Count) { ", $($d.Held.Count) held back" })"
    if ($list.Items.Count) { Set-Empty 'ClipsEmpty' } else { Set-Empty 'ClipsEmpty' 'E8C6' 'No clips from this recording yet.' 'Nothing was kept at Story. The reasons are under Story, below.' }
}
function Show-Needs {
    $d = $script:data; $p = N 'NeedsList'; $p.Children.Clear()
    $stopped = @($d.Needs | Where-Object { $_.Kind -eq 'stopped' })
    $badge = $(if ($stopped.Count) { $c.Bad } else { $c.Good })
    (N 'NeedsN').Text = [string]$d.Needs.Count; (N 'NeedsN').Foreground = Get-Brush $badge; (N 'NeedsBadge').BorderBrush = Get-Brush $badge; (N 'NeedsBadge').Background = Get-Brush (Get-ClipTint $badge)
    (N 'NeedsBadge').Visibility = $(if ($d.Needs.Count) { 'Visible' } else { 'Collapsed' })
    if (-not $d.Needs.Count) {
        [void]$p.Children.Add((New-Xaml "<Grid $NS Margin='0,8,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$($c.Sec)'><TextBlock Text='&#xE73E;' FontFamily='$iconFont' FontSize='14' Foreground='$($c.Sub)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border><TextBlock Grid.Column='1' Text='Nothing is waiting for you on this recording.' FontSize='13' Foreground='$($c.Sub)' TextWrapping='Wrap' VerticalAlignment='Center'/></Grid>"))
        return
    }
    $first = $true
    foreach ($n in $d.Needs) {
        $col = if ($n.Kind -eq 'ready') { $c.Good } elseif ($n.Kind -eq 'story') { $linkColour } else { $c.Bad }; $gl = if ($n.Kind -eq 'ready') { 'E724' } elseif ($n.Kind -eq 'story') { 'E8FD' } else { 'E7BA' }
        if (-not $first) { [void]$p.Children.Add((New-Xaml "<Border $NS Height='1' Background='$($c.Hair)' Margin='0,12,0,0'/>")) }; $first = $false
        $g = New-Xaml ("<Grid $NS Margin='0,12,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
            "<Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$(Get-ClipTint $col)'><TextBlock Text='&#x$gl;' FontFamily='$iconFont' FontSize='14' Foreground='$col' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
            "<StackPanel Grid.Column='1'><TextBlock FontSize='13' TextWrapping='Wrap' LineHeight='19'><Run FontWeight='SemiBold' Text='$(Esc $n.Head)'/><Run Text=' '/><Run Foreground='$($c.Sub)' Text='$(Esc $n.Text)'/></TextBlock></StackPanel></Grid>")
        $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Margin = New-Object Windows.Thickness 0, 4, 0, 0
        if ($n.Kind -eq 'ready') { $b.Content = 'Watch on Made clips'; $b.Add_Click({ Open-Made $null }) }
        elseif ($n.Kind -eq 'story') { $b.Content = 'Look at the moments'; $b.Add_Click({ Show-Stage 'story'; try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ } }) }
        else { $b.Content = 'Send it back, or see how it was made'; $b.Tag = [string]$n.Clip; $b.ToolTip = 'Opens the clip: its history, and the door to send it back to a stage with a note or to pass it anyway.'; $b.Add_Click({ param($src, $e) Show-ClipByName ([string]$src.Tag) }) }
        [void]$g.Children[1].Children.Add($b); [void]$p.Children.Add($g)
    }
}
function Add-Fact($panel, [string]$label, [string]$value, [string]$colour = '') {
    [void]$panel.Children.Add((New-Xaml ("<Grid $NS Margin='0,6,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
        "<TextBlock Text='$(Esc $label)' FontSize='13' Foreground='$($c.Sub)' Margin='0,0,12,0'/><TextBlock Grid.Column='1' Text='$(Esc $value)' FontSize='13' Foreground='$(if ($colour) { $colour } else { $c.Text })' TextAlignment='Right' TextWrapping='Wrap'/></Grid>")))
}
function Show-Facts {
    $d = $script:data; $p = N 'Facts'; $p.Children.Clear(); $u = $d.Understood
    if (-not $u) { [void]$p.Children.Add((New-Xaml (Get-QuietXaml 'This recording was not understood first. That is done for Reactions recordings (What you make, on Home). Its clips were found by loudness, so Understand is not used and Story has only the reason each clip was picked.'))); return }
    Add-Fact $p 'Songs found and named' "$($u.Named) of $($u.SongCount)" $(if ($u.Named -lt $u.SongCount) { $c.Warn } else { '' })
    Add-Fact $p 'People on camera' $(if ($null -ne $u.People) { [string]$u.People } else { 'not counted' })
    Add-Fact $p 'Words' $(if ($u.WordCount) { "$($u.WordCount), $($u.Words)" } else { $u.Words }) $(if ($u.Words -eq 'not heard') { $c.Warn } else { '' })
    Add-Fact $p 'Who is speaking when' $(if ($u.SpeakersTold -and $u.SpeakersLines -gt 0) { "$($u.SpeakersLinesTold) of $($u.SpeakersLines) lines, by $(if ($u.SpeakersBy -eq 'voice') { 'voice' } else { 'a moving mouth' })" } elseif ($u.SpeakersTold) { 'worked out' } else { 'not told' }) $(if ($u.SpeakersTold) { '' } else { $c.Warn })
    Add-Fact $p 'Sent off this PC' $(if ($u.SongBySound -match '^switched off') { 'nothing' } elseif ($u.SongBySound) { 'a piece of each song, to name it' } else { 'not on record' })
    [void]$p.Children.Add((New-Xaml "<Border $NS Height='1' Background='$($c.Hair)' Margin='0,12,0,0'/>"))
    [void]$p.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc $(switch (Get-RunWaits) { 'story' { 'A run waits for you after Story: the moments are picked and nothing is cut until you say so. Nothing is posted without your yes.' } 'never' { 'A run does not wait: clips that pass their check go into the post queue. Nothing is posted without your yes.' } default { 'A run waits for you before Post. Nothing is posted without your yes.' } }))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,8,0,0'/>"))
}

# ---------- one stage, picked on the rail ----------
function Get-StageLines($clip, [string]$id) { return @($clip.History | Where-Object { [string]$_.stage -eq $id }) }
# One clip's part in a stage: its name, the state of the stage for it, and each thing the stage did, with who decided.
function Add-ClipBlock($panel, $clip, [string]$id, [bool]$first) {
    $stg = $clip.Stages.$id; $draw = Get-DrawState $id ([string]$stg.state); $look = Get-ClipStateLook $c $draw
    $rows = ''
    foreach ($h in (Get-StageLines $clip $id)) {
        $chips = (Get-WhoChip ([string]$h.who)) + $(if ([string]$h.layout) { Get-ClipStateChipXaml $c (Get-StageLayoutLabel ([string]$h.layout)) 'plain' } else { '' }) + $(if ([int]$h.try -gt 1) { Get-ClipStateChipXaml $c "try $([int]$h.try)" 'plain' } else { '' })
        $rows += "<Grid Margin='0,10,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='232'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><StackPanel Orientation='Horizontal' VerticalAlignment='Top' Margin='0,1,0,0'>$($chips -replace " xmlns='[^']+'", '')</StackPanel>" +
                 "<StackPanel Grid.Column='1'><TextBlock Text='$(Esc (Get-LineWhat $h))' FontSize='13' TextWrapping='Wrap' LineHeight='19'/>$(if ([string]$h.why) { "<TextBlock Text='$(Esc ([string]$h.why))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,2,0,0'/>" })</StackPanel></Grid>"
    }
    if (-not $rows) { $rows = "<TextBlock Text='$(Esc ([string]$stg.line))' FontSize='13' Foreground='$($c.Sub)' TextWrapping='Wrap' Margin='0,8,0,0'/>" }
    $x = "<StackPanel $NS Margin='0,$(if ($first) { 0 } else { 20 }),0,0'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
         "<Border VerticalAlignment='Center' Margin='0,0,10,0'>$((Get-ClipStageDotXaml $c $draw) -replace " xmlns='[^']+'", '')</Border>" +
         "<TextBlock Grid.Column='1' Text='$(Esc (Get-ClipName $clip))' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' MaxWidth='420' TextTrimming='CharacterEllipsis'/>" +
         "<TextBlock Grid.Column='2' Text='$(Esc ([string]$stg.line))' FontSize='12' Foreground='$(if ($draw -in 'needs you', 'held') { $look.Colour } else { $c.Sub })' TextTrimming='CharacterEllipsis' VerticalAlignment='Center' Margin='16,1,0,0' TextAlignment='Right'/></Grid>$rows</StackPanel>"
    [void]$panel.Children.Add((New-Xaml $x))
}
function Set-StoryChoice([string]$base, [string]$choice) {
    if (-not $script:data) { return }
    try { [void](Set-ClipStoryChoice (Join-Path $script:data.Dir 'clips.json') $base $choice); Write-Log "${base}: $(if ($choice -eq 'held') { 'held back at Story by you' } else { 'kept again at Story by you' })" }
    catch { Write-Log "the Story choice could not be saved for ${base}: $($_.Exception.Message)" }
    Show-Recording -Keep
}
# Your call on a moment of a run that is waiting after Story, or on one the rules held back.
function Set-WaitChoice([int]$rank, [string]$choice) {
    try { [void](Set-StoryWaitingChoice $script:data.Dir $rank $choice); Write-Log "$($script:data.Name): moment $rank $(if ($choice -eq 'held') { 'held back at Story by you, before it was cut' } else { 'kept again at Story by you' })" } catch { Write-Log "your call at Story could not be saved: $($_.Exception.Message)" }
    Show-Recording -Keep
}
function Set-HeldKeep([double]$at, [bool]$keep) {
    if (-not $script:data) { return }
    try {
        if ($script:data.IsWaiting) { [void](Set-StoryHeldKeep $script:data.Dir $at $keep); Write-Log "$($script:data.Name): the held-back moment at $at s $(if ($keep) { 'will be cut with the rest: kept by you over the rules' } else { 'is left held back again' })" }
        elseif ($keep -and $script:data.RecordingFile -and -not $script:resting) {
            # after a run: the finder cuts and makes this one moment, in its own hidden process (no AI is asked: the rules already spoke)
            $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Find-Highlights.ps1')`" -Path `"$($script:data.RecordingFile)`" -KeepHeld $($at.ToString('0.0', $inv))"
            $script:resting = @{ Proc = $proc; What = 'Cutting and making the moment you kept. This takes a few minutes.' }; Write-Log "$($script:data.Name): keeping the held-back moment at $at s, by you: it is being cut and made now"
        }
    } catch { Write-Log "keeping the held-back moment could not start: $($_.Exception.Message)" }
    Show-Recording -Keep
}
function Start-Rest {
    $d = $script:data; if (-not $d -or -not $d.IsWaiting -or $script:resting) { return }
    if (-not $d.RecordingFile -or -not (Test-Path -LiteralPath $d.RecordingFile)) { $script:restSaid = 'The recording is no longer where it was, so the rest cannot be done. Nothing was changed.'; Show-Recording -Keep; return }
    try {
        $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Find-Highlights.ps1')`" -Path `"$($d.RecordingFile)`" -FromCut"
        $script:resting = @{ Proc = $proc; What = 'Doing the rest: cutting, making and checking. This takes a few minutes for each clip.' }; $script:restSaid = ''
        Write-Log "$($d.Name): Do the rest for me, pressed by you: carrying on from Cut"
    } catch { $script:restSaid = "The rest could not be started: $($_.Exception.Message)"; Write-Log "the rest could not be started for $($d.Name): $($_.Exception.Message)" }
    Show-Recording -Keep
}
function Check-Resting { $r = $script:resting; if (-not $r -or -not $r.Proc.HasExited) { return }; $script:resting = $null; $script:restSaid = $(if ($r.Proc.ExitCode -ne 0) { 'It stopped with an error. Nothing that was there has been lost. The log on Home says why.' } else { '' }); Show-Recording -Keep }
function Add-StoryBody($panel) {
    $d = $script:data
    if ($d.IsWaiting) {
        [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "PICKED, WAITING TO BE CUT ($($d.Waiting.Count))")))
        foreach ($w in $d.Waiting) {
            $mo = $w.Moment; $rows = ''
            if ($mo) {
                $rows += Get-PairXaml 'Stands alone' ([string]$mo.standsAlone)
                if ($mo.firstThreeSeconds) { $rows += Get-PairXaml 'First 3 s, sees' ([string]$mo.firstThreeSeconds.sees); $rows += Get-PairXaml 'First 3 s, hears' ([string]$mo.firstThreeSeconds.hears) }
                if ($mo.after -and [string]$mo.after.words) { $rows += Get-PairXaml 'Said after it' ('"' + (Get-StageShort ([string]$mo.after.words) 150) + '"') }
                $rows += Get-PairXaml 'The cut will be' "$(Get-StagePlural @(Get-StageList2 $mo.pieces).Count 'piece'), $(Fmt $w.Length), with $(Get-StagePlural @(Get-StageList2 $mo.cuts).Count 'stretch' 'stretches') taken out"
            } else { $rows += Get-PairXaml 'Why it was picked' $(if ($w.Source -eq 'you') { 'You clipped it live with a hotkey.' } elseif ($w.Source -eq 'opus') { 'The AI picked it.' } else { 'Picked by loudness.' }) }
            $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
                 "<Border Width='28' Height='28' CornerRadius='14' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$(if ($w.HeldByYou) { Get-ClipTint $c.Warn } else { $c.Sel })'><TextBlock Text='$($w.Rank)' FontSize='12' FontWeight='SemiBold' Foreground='$(if ($w.HeldByYou) { $c.Warn } else { $linkColour })' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
                 "<StackPanel Grid.Column='1'><Grid><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc (Get-WaitTitle $w))' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' MaxWidth='520' TextTrimming='CharacterEllipsis' Margin='0,0,12,0'/>" +
                 "$((Get-ClipStateChipXaml $c $(if ($w.HeldByYou) { 'Held back by you' } else { 'Not cut yet' }) $(if ($w.HeldByYou) { 'held' } else { 'plain' })) -replace " xmlns='[^']+'", '')</StackPanel>" +
                 "<TextBlock Text='$(Esc (Fmt $w.Length))' FontSize='12' Foreground='$($c.Sub)' HorizontalAlignment='Right' VerticalAlignment='Center'/></Grid>$rows</StackPanel></Grid>"
            $g = New-Xaml $x
            $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Margin = New-Object Windows.Thickness 0, 6, 0, 0; $b.Tag = [int]$w.Rank
            if ($w.HeldByYou) { $b.Content = 'Keep it again'; $b.ToolTip = 'Takes the hold off: it is cut with the rest.'; $b.Add_Click({ param($src, $e) Set-WaitChoice ([int]$src.Tag) 'kept' }) }
            else { $b.Content = 'Hold it back'; $b.ToolTip = 'Your call: this moment is not cut. It is listed as held back by you.'; $b.Add_Click({ param($src, $e) Set-WaitChoice ([int]$src.Tag) 'held' }) }
            [void]$g.Children[1].Children.Add($b); [void]$panel.Children.Add($g)
        }
    }
    if (-not $d.IsWaiting -or $d.Clips.Count) { [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "MADE INTO CLIPS ($($d.Clips.Count))$(if ($d.IsWaiting) { ', IN AN EARLIER SEARCH' })" $(if ($d.IsWaiting) { '0,8,0,8' } else { '0,0,0,8' })))) }
    if (-not $d.Clips.Count -and -not $d.IsWaiting) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'No moment was kept from this recording.'))) }
    $n = 0
    foreach ($cl in $d.Clips) {
        $n++; $mo = $cl.Meta.moment; $who = [string]$cl.Stages.story.by
        $rows = ''
        if ($mo) {
            $rows += Get-PairXaml 'Stands alone' ([string]$mo.standsAlone)
            if ($mo.firstThreeSeconds) { $rows += Get-PairXaml 'First 3 s, sees' ([string]$mo.firstThreeSeconds.sees); $rows += Get-PairXaml 'First 3 s, hears' ([string]$mo.firstThreeSeconds.hears) }
            if ($mo.reaction) { if ([string]$mo.reaction.what -and [string]$mo.reaction.what -ne 'not written') { $rows += Get-PairXaml 'The reaction' ([string]$mo.reaction.what) } else { $rows += Get-PairXaml 'The reaction' 'Not written: the plain rules know when it happens, not what it is.' $c.Warn } }
            if ($mo.after -and [string]$mo.after.words) { $rows += Get-PairXaml 'Said after it' ('"' + (Get-StageShort ([string]$mo.after.words) 150) + '"') }
        } else {
            $rows += Get-PairXaml 'Why it was picked' $(if ([string]$cl.Meta.why) { [string]$cl.Meta.why } else { 'Not on record.' })
            if ([string]$cl.Meta.hookNote) { $rows += Get-PairXaml 'The hook' ([string]$cl.Meta.hookNote) }
        }
        $song = if ($cl.Song -and [string]$cl.Song.title) { "<Border CornerRadius='9' Padding='8,1,8,2' Margin='12,0,0,0' VerticalAlignment='Center' Background='$($c.Sel)'><StackPanel Orientation='Horizontal'><TextBlock Text='&#xE8D6;' FontFamily='$iconFont' FontSize='11' Foreground='$linkColour' VerticalAlignment='Center' Margin='0,1,6,0'/><TextBlock Text='$(Esc ([string]$cl.Song.title))' FontSize='11' FontWeight='SemiBold' Foreground='$linkColour'/></StackPanel></Border>" } else { '' }
        $held = ([string]$cl.Stages.story.state -eq 'held')
        $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             "<Border Width='28' Height='28' CornerRadius='14' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$(if ($held) { Get-ClipTint $c.Warn } else { $c.Accent })'><TextBlock Text='$n' FontSize='12' FontWeight='SemiBold' Foreground='$(if ($held) { $c.Warn } else { $c.AccentText })' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
             "<StackPanel Grid.Column='1'><Grid><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc (Get-ClipName $cl))' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' MaxWidth='460' TextTrimming='CharacterEllipsis'/>$song" +
             "<Border Margin='12,0,0,0' VerticalAlignment='Center'>$((Get-WhoChip $who) -replace " xmlns='[^']+'", '')</Border>$(if ($held) { (Get-ClipStateChipXaml $c 'Held back by you' 'held') -replace " xmlns='[^']+'", '' })</StackPanel>" +
             "<TextBlock Text='$(Esc (Fmt $cl.Length))' FontSize='12' Foreground='$($c.Sub)' HorizontalAlignment='Right' VerticalAlignment='Center'/></Grid>$rows</StackPanel></Grid>"
        $g = New-Xaml $x
        # your call: hold this moment back, or keep it again. Written in the clip's history as yours.
        $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Margin = New-Object Windows.Thickness 0, 6, 0, 0; $b.Tag = [string]$cl.Clip
        if ($held) { $b.Content = 'Keep it again'; $b.ToolTip = 'Takes the hold off. It goes on from where it was.'; $b.Add_Click({ param($src, $e) Set-StoryChoice ([string]$src.Tag) 'kept' }) }
        else { $b.Content = 'Hold it back'; $b.ToolTip = 'Your call: this moment is held at Post and marked as held back. Its clip is kept, and you can keep it again.'; $b.Add_Click({ param($src, $e) Set-StoryChoice ([string]$src.Tag) 'held' }) }
        [void]$g.Children[1].Children.Add($b)
        [void]$panel.Children.Add($g)
    }
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "HELD BACK ($($d.Held.Count))" '0,8,0,8')))
    if (-not $d.Held.Count) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml $(if ($d.Understood) { 'Nothing was held back.' } else { 'Holding a moment back with its reason is done for recordings that were understood first.' })))) }
    foreach ($h in $d.Held) {
        $kept = [bool]($h.PSObject.Properties['keep'] -and $h.keep)
        $rows = (Get-PairXaml 'Why not' ([string]$h.why)) + (Get-PairXaml 'Nominated by' ([string]$h.nominatedBy))
        if ($null -ne $h.attachedTo -and [string]$h.attachedTo) { $rows += Get-PairXaml 'Where it went' "Kept as the close of the clip about song $([string]$h.attachedTo)." }
        $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             "<Border HorizontalAlignment='Left' VerticalAlignment='Top'>$((Get-ClipRailNodeXaml $c 'held' '' 28) -replace " xmlns='[^']+'", '')</Border>" +
             "<StackPanel Grid.Column='1'><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc (Get-HeldTitle $h))' FontSize='15' FontWeight='SemiBold' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='0,0,12,0'/>" +
             "$((Get-ClipStateChipXaml $c $(if ($kept) { 'Kept by you: it will be cut' } else { 'Held back' }) $(if ($kept) { 'ready' } else { 'held' })) -replace " xmlns='[^']+'", '')$((Get-WhoChip (Get-StageWho ([string]$h.decidedBy) -Choice)) -replace " xmlns='[^']+'", '')</StackPanel>$rows</StackPanel></Grid>"
        $g = New-Xaml $x
        # your call: keep it all the same. The finder cuts it; its clip's history says it was you.
        if ([string]$h.decidedBy -ne 'you' -and ($d.IsWaiting -or $d.RecordingFile)) {
            $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Margin = New-Object Windows.Thickness 0, 6, 0, 0; $b.Tag = [double]$h.at; $b.IsEnabled = (-not $script:resting)
            $whole = [bool]($h.PSObject.Properties['moment'] -and $h.moment)
            if ($kept) { $b.Content = 'Leave it held back after all'; $b.Add_Click({ param($src, $e) Set-HeldKeep ([double]$src.Tag) $false }) }
            else { $b.Content = $(if ($d.IsWaiting) { 'Keep it: cut it with the rest' } else { 'Keep it: cut and make it now' }); $b.ToolTip = "You overrule the rules for this moment. $(if ($whole) { 'It is cut as the rules had built it.' } else { 'The rules built no clip for it, so it is cut the plain way: a stretch around this point.' }) Its history says it was you."; $b.Add_Click({ param($src, $e) Set-HeldKeep ([double]$src.Tag) $true }) }
            [void]$g.Children[1].Children.Add($b)
        }
        [void]$panel.Children.Add($g)
    }
    foreach ($nt in $d.Notes) { [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc $nt)' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='44,0,0,8'/>")) }
}
function Add-UnderstandBody($panel) {
    $d = $script:data; $u = $d.Understood
    if (-not $u) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'Not used for this recording: it was not understood first, so there are no songs, people or words on record for it.'))); return }
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "SONGS FOUND ($($u.SongCount))")))
    foreach ($s in $u.Songs) {
        $parts = @(Get-StageList2 $s.parts); $named = [bool][string]$s.title
        $when = if ($parts.Count) { (@($parts | ForEach-Object { "$(Get-StageClock ([double]$_.start)) to $(Get-StageClock ([double]$_.end))" }) -join ', ') } else { 'not on record' }
        $rows = (Get-PairXaml 'Plays' "$when of the recording" '' 160) + (Get-PairXaml 'How the name is known' $(if ($named) { [string]$s.titleBy } else { 'No name could be read off the player on screen. A name is never guessed.' }) $(if ($named) { '' } else { $c.Warn }) 160)
        if ([string]$s.titleDoubt) { $rows += Get-PairXaml 'In doubt' ([string]$s.titleDoubt) $c.Warn 160 }
        $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             "<Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$($c.Sel)'><TextBlock Text='&#xE8D6;' FontFamily='$iconFont' FontSize='14' Foreground='$linkColour' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
             "<StackPanel Grid.Column='1'><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc $(if ($named) { [string]$s.title } else { 'A song the app could not name' }))' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' Margin='0,0,8,0'/>" +
             "<TextBlock Text='$(Esc ([string]$s.artist))' FontSize='13' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='0,0,12,0'/>$(if ([string]$s.titleHow) { (Get-ClipStateChipXaml $c ([string]$s.titleHow) 'measured') -replace " xmlns='[^']+'", '' })</StackPanel>$rows</StackPanel></Grid>"
        [void]$panel.Children.Add((New-Xaml $x))
    }
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml 'WHAT RAN ON THIS PC' '0,8,0,4')))
    $tools = (Read-StageJson (Join-Path $d.Dir 'understanding.json')).tools
    if ($tools) { $rows = ''; foreach ($pair in @(@('Sound', 'sound'), @('The screen', 'screen'), @('Faces', 'faces'), @('Words', 'words'), @('Naming a song by its sound', 'songBySound'))) { if ([string]$tools.($pair[1])) { $rows += Get-PairXaml $pair[0] (([string]$tools.($pair[1])) -replace '\s*Turning it on .*$', '') '' 200 } }
        [void]$panel.Children.Add((New-Xaml "<StackPanel $NS>$rows</StackPanel>")) }
    if (-not $u.SpeakersTold -and $u.SpeakersWhy) { [void]$panel.Children.Add((New-Xaml "<StackPanel $NS>$(Get-PairXaml 'Who is speaking when' $u.SpeakersWhy $c.Warn 200)</StackPanel>")) }
}
# The checks of one finished version: what failed first (with the frame that failed, when one was saved), then every check.
function Get-CheckColumnXaml($clip, [string]$layout) {
    $ck = $clip.Meta."check_$layout"; $all = @(Get-StageList2 $ck.checks)
    $pass = @($all | Where-Object { [string]$_.result -eq 'pass' }).Count; $fail = @($all | Where-Object { [string]$_.result -eq 'fail' }); $not = @($all | Where-Object { [string]$_.result -notin 'pass', 'fail' })
    $chips = ''
    if ($fail.Count) { $chips += Get-ClipStateChipXaml $c "$($fail.Count) failed" 'needs you' }
    if ($not.Count) { $chips += Get-ClipStateChipXaml $c "$($not.Count) not checked" 'held' }
    $chips += Get-ClipStateChipXaml $c "$pass passed" $(if ($fail.Count -or $not.Count -or -not $all.Count) { 'plain' } else { 'ready' }) '0,0,0,0'
    $x = "<StackPanel><Grid Margin='0,0,0,8'><StackPanel><TextBlock Text='$(Esc (Get-ClipName $clip))' FontSize='15' FontWeight='SemiBold' TextTrimming='CharacterEllipsis' Margin='0,0,170,0'/><TextBlock Text='$(Esc ((Get-StageLayoutLabel $layout) + $(if ([string]$ck.checked) { ", checked $(Get-TimeWord ([string]$ck.checked) -Day)" } else { '' })))' FontSize='12' Foreground='$($c.Sub)' Margin='0,2,0,0'/></StackPanel>" +
         "<StackPanel Orientation='Horizontal' HorizontalAlignment='Right' VerticalAlignment='Top'>$($chips -replace " xmlns='[^']+'", '')</StackPanel></Grid>"
    if (-not $all.Count) { $x += "<Border CornerRadius='10' Padding='12,10' Background='$(Get-ClipTint $c.Bad '18')' BorderBrush='$($c.Bad)' BorderThickness='1'><TextBlock Text='$(Esc ([string]$ck.said))' FontSize='13' TextWrapping='Wrap' LineHeight='19'/></Border>" }
    foreach ($f in (@($fail) + @($not))) {
        $bad = ([string]$f.result -eq 'fail'); $col = if ($bad) { $c.Bad } else { $c.Warn }
        $pic = ''; if ([string]$f.frame) { $fp = Join-Path (Join-Path $script:data.Dir 'Formatted') ([string]$f.frame); if (Test-Path -LiteralPath $fp) { $pic = "<Border Grid.Column='1' Width='72' Height='128' CornerRadius='6' Margin='12,0,0,0' VerticalAlignment='Top' ToolTip='The frame that failed' ClipToBounds='True' Background='$($c.Stage)'><Image Source='$(Esc $fp)' Stretch='Uniform'/></Border>" } }
        $x += "<Border CornerRadius='10' Padding='12,10' Margin='0,0,0,8' Background='$(Get-ClipTint $col '18')' BorderBrush='$col' BorderThickness='1'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
              "<StackPanel><StackPanel Orientation='Horizontal'><TextBlock Text='$(if ($bad) { '&#xE7BA;' } else { '&#xE946;' })' FontFamily='$iconFont' FontSize='13' Foreground='$col' VerticalAlignment='Center' Margin='0,1,8,0'/><TextBlock Text='$(Esc ([string]$f.name))' FontSize='13' FontWeight='SemiBold' TextWrapping='Wrap'/></StackPanel>" +
              "<TextBlock Text='$(Esc ([string]$f.said))' FontSize='13' TextWrapping='Wrap' LineHeight='19' Margin='0,6,0,0'/>$(if ([string]$f.value) { "<TextBlock Text='$(Esc ('Measured: ' + [string]$f.value))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,4,0,0'/>" })</StackPanel>$pic</Grid></Border>"
    }
    $clean = ($all.Count -and -not $fail.Count -and -not $not.Count)
    if ($clean) { $x += "<Expander Style='{DynamicResource Fold}' Header='$(Esc "See all $($all.Count) checks and what each measured")' IsExpanded='$(if ($env:CLIP_PREVIEW_OPEN) { 'True' } else { 'False' })'><StackPanel>" }
    foreach ($k in $all) {
        $r = [string]$k.result; $col = if ($r -eq 'pass') { $c.Good } elseif ($r -eq 'fail') { $c.Bad } else { $c.Warn }
        $x += "<Grid Margin='0,0,0,0' ToolTip='$(Esc ([string]$k.said + $(if ([string]$k.value) { ' Measured: ' + [string]$k.value } else { '' })))' Background='Transparent'><Grid.ColumnDefinitions><ColumnDefinition Width='20'/><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
              "<Border BorderBrush='$($c.Hair)' BorderThickness='0,1,0,0' Grid.ColumnSpan='3'/><Ellipse Width='8' Height='8' Fill='$col' HorizontalAlignment='Left' VerticalAlignment='Center'/>" +
              "<TextBlock Grid.Column='1' Text='$(Esc ([string]$k.name))' FontSize='13' Margin='0,8,12,8' VerticalAlignment='Center'/>" +
              "<TextBlock Grid.Column='2' Text='$(Esc $(if ($r -eq 'pass' -or $r -eq 'fail') { [string]$k.value } else { 'not checked' }))' FontSize='12' Foreground='$(if ($r -eq 'pass') { $c.Sub } else { $col })' TextTrimming='CharacterEllipsis' TextAlignment='Right' VerticalAlignment='Center'/></Grid>"
    }
    if ($clean) { $x += '</StackPanel></Expander>' }
    return $x + '</StackPanel>'
}
function Add-CheckBody($panel) {
    $d = $script:data; $cols = @()
    foreach ($cl in $d.Clips) { foreach ($lay in $cl.Made + @(Get-StageLayouts $cl.Meta) | Select-Object -Unique) { if ($cl.Meta."check_$lay") { $cols += , @($cl, $lay) } } }
    if (-not $cols.Count) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'No finished clip of this recording has been checked yet. A clip is checked as soon as it is made.'))) }
    for ($i = 0; $i -lt $cols.Count; $i += 2) {
        $a = Get-CheckColumnXaml $cols[$i][0] $cols[$i][1]; $b = if ($i + 1 -lt $cols.Count) { Get-CheckColumnXaml $cols[$i + 1][0] $cols[$i + 1][1] } else { '' }
        [void]$panel.Children.Add((New-Xaml "<Grid $NS Margin='0,$(if ($i) { 24 } else { 0 }),0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='32'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>$a$(if ($b) { $b -replace '^<StackPanel>', "<StackPanel Grid.Column='2'>" })</Grid>"))
        # a clip that Check stopped is offered the door: back to a stage with a note (or passed anyway), on its own page
        $door = New-Object Windows.Controls.WrapPanel; $door.Margin = New-Object Windows.Thickness 0, 4, 0, 0
        foreach ($col in @($cols[$i], $(if ($i + 1 -lt $cols.Count) { $cols[$i + 1] }))) {
            if (-not $col -or [string]$col[0].Meta."check_$($col[1])".result -eq 'passed') { continue }
            if (@($door.Children | Where-Object { [string]$_.Tag -eq [string]$col[0].Clip }).Count) { continue }
            $sg = Get-SendBackSuggestion $col[0].Meta."check_$($col[1])"
            $lb = New-Object Windows.Controls.Button; $lb.Style = $win.FindResource('Link'); $lb.Margin = New-Object Windows.Thickness 0, 0, 20, 0; $lb.Tag = [string]$col[0].Clip
            $lb.Content = "Send `"$(Get-StageShort (Get-ClipName $col[0]) 40)`" back to $(Get-StageTitle $sg.Stage) with a note, or pass it anyway"; $lb.ToolTip = "$($sg.Why) Opens the clip, where you write the note."
            $lb.Add_Click({ param($src, $e) Show-ClipByName ([string]$src.Tag) }); [void]$door.Children.Add($lb)
        }
        if ($door.Children.Count) { [void]$panel.Children.Add($door) }
    }
    $unchecked = @($d.Clips | Where-Object { [string]$_.Stages.check.state -eq 'not done yet' })
    if ($unchecked.Count -and $cols.Count) { [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc ("Not checked yet: " + ((@($unchecked | ForEach-Object { Get-ClipName $_ })) -join ', ') + '.'))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' Margin='0,16,0,0'/>")) }
    [void]$panel.Children.Add((New-Xaml "<Grid $NS Margin='0,16,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='24'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><TextBlock Text='&#xE946;' FontFamily='$iconFont' FontSize='14' Foreground='$($c.Warn)' VerticalAlignment='Top' Margin='0,2,0,0'/><TextBlock Grid.Column='1' Text='Nobody has listened to these clips or watched them through. The checks measure the finished file: levels, lengths, frames and word times. They cannot hear a bad join or judge whether the moment is a good one.' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17'/></Grid>"))
}
function Show-Stage([string]$id) {
    if ($script:StageOrder -notcontains $id) { $id = 'story' }
    $script:stage = $id; $d = $script:data; $s = $stageList | Where-Object { $_.id -eq $id }; $r = $d.Rail.$id
    $script:quiet = $true; foreach ($x in $stageList) { (N "Rail_$($x.id)").IsChecked = ($x.id -eq $id) }; $script:quiet = $false
    (N 'DetailIcon').Text = [string][char][Convert]::ToInt32($StageIcon[$id], 16)
    (N 'DetailTitle').Text = $s.title; (N 'DetailDoes').Text = $s.does
    $draw = Get-DrawState $id ([string]$r.state); (N 'DetailChip').Child = New-Xaml (Get-ClipStateChipXaml $c (Get-ClipStateLook $c $draw).Word $draw '0,0,0,0')
    (N 'DetailScope').Text = "Stage $($s.number) of 7  $([char]0xB7)  $(if ($s.scope -eq 'recording') { 'works on the whole recording' } else { 'works on one clip at a time' })"
    (N 'DetailDid').Text = "$([string]$r.head). $(([string]$r.sub).Substring(0, 1).ToUpper() + ([string]$r.sub).Substring(1))."
    (N 'DetailKnows').Text = [string]$r.knows; (N 'DetailRefuses').Text = $s.refuses; (N 'DetailNotYet').Text = $s.notYet
    $p = N 'StageBody'; $p.Children.Clear()
    switch ($id) {
        'understand' { Add-UnderstandBody $p }
        'story' { Add-StoryBody $p }
        'check' { Add-CheckBody $p }
        default {
            if (-not $d.Clips.Count) { [void]$p.Children.Add((New-Xaml (Get-QuietXaml 'No clip has reached this stage.'))) }
            $first = $true; foreach ($cl in $d.Clips) { Add-ClipBlock $p $cl $id $first; $first = $false }
        }
    }
    Show-Rail
}

function Show-Recording([switch]$Keep) {
    $script:recs = @(Get-StageRecordings)
    if (-not $script:recs.Count) {
        (N 'RecView').Visibility = 'Collapsed'; (N 'ClipView').Visibility = 'Collapsed'
        Set-Empty 'EmptyView' 'E8FD' 'No stages to show yet.' 'Process a recording on Home. Its clips then appear here, stage by stage: what each stage did, and what is waiting for you.'
        $script:data = $null; return
    }
    Set-Empty 'EmptyView'
    if ($script:recIndex -ge $script:recs.Count) { $script:recIndex = 0 }
    $dir = $script:recs[$script:recIndex]
    $script:data = Get-RecordingStages $dir; $script:sig = Get-DirSig $dir; $d = $script:data
    (N 'RecPick').Visibility = $(if ($script:recs.Count -gt 1) { 'Visible' } else { 'Collapsed' })
    (N 'RecCount').Text = "Recording $($script:recIndex + 1) of $($script:recs.Count)"; (N 'PrevRec').IsEnabled = ($script:recIndex -gt 0); (N 'NextRec').IsEnabled = ($script:recIndex -lt $script:recs.Count - 1)
    $whenText = if ($d.When) { $d.When.ToString('dddd d MMMM, ', $inv) + $d.When.ToString('h:mm tt', $inv).ToLower() } else { 'A recording' }
    (N 'Crumb').Text = $(if ($script:recIndex -eq 0) { 'Your newest recording' } else { 'An earlier recording' })
    (N 'RecTitle').Text = $whenText
    $mins = 0; if ($d.Understood -and $d.Understood.Seconds -gt 0) { $mins = [int][Math]::Max(1, [Math]::Round($d.Understood.Seconds / 60.0)) }
    (N 'RecSub').Text = ((@($(if ($mins) { "$mins minute recording" }), $d.Kind, 'every clip goes through the same seven stages') | Where-Object { $_ }) -join "  $([char]0xB7)  ") + '.'
    # one accent button: the next thing to do
    $stopped = @($d.Needs | Where-Object { $_.Kind -eq 'stopped' }) | Select-Object -First 1; $ready = @($d.Needs | Where-Object { $_.Kind -eq 'ready' }) | Select-Object -First 1
    $b = N 'NextButton'
    if ($d.IsWaiting) { $b.Content = $(if ($script:resting) { 'Doing the rest...' } else { 'Do the rest for me' }); $b.Tag = [string][char]0xE768; $b.IsEnabled = (-not $script:resting); $script:nextDo = @{ Do = 'rest' } }
    elseif ($stopped) { $b.Content = 'See what needs you'; $b.Tag = [string][char]0xE7BA; $script:nextDo = @{ Do = 'clip'; Clip = [string]$stopped.Clip } }
    elseif ($ready) { $b.Content = 'Watch on Made clips'; $b.Tag = [string][char]0xE768; $script:nextDo = @{ Do = 'made'; Clip = [string]$ready.Clip } }
    elseif ($d.Clips.Count) { $b.Content = 'Open Found clips'; $b.Tag = [string][char]0xE721; $script:nextDo = @{ Do = 'review' } }
    else { $b.Content = 'Go to Home'; $b.Tag = [string][char]0xE80F; $script:nextDo = @{ Do = 'home' } }
    if (-not $d.IsWaiting) { $b.IsEnabled = $true }
    if ($script:resting) { (N 'RecSub').Text = [string]$script:resting.What } elseif ($script:restSaid) { (N 'RecSub').Text = [string]$script:restSaid }
    Show-Clips; Show-Needs; Show-Facts
    $want = $script:stage
    if (-not $Keep -or -not $want) { $want = ''; if ($d.IsWaiting) { $want = 'story' }; foreach ($id in 'check', 'sound', 'look') { if (-not $want -and [string]$d.Rail.$id.state -eq 'needs you') { $want = $id } }; if (-not $want) { $want = 'story' } }
    if ($env:CLIP_PREVIEW_STAGE -and ($Preview -or $Embedded)) { $want = [string]$env:CLIP_PREVIEW_STAGE }
    Show-Stage $want
    if ($script:clip) { $again = $d.Clips | Where-Object { $_.Clip -eq $script:clip.Clip } | Select-Object -First 1; if ($again) { Show-Clip $again } else { Show-Rec } }
}
function Show-Rec { $script:clip = $null; (N 'ClipView').Visibility = 'Collapsed'; (N 'RecView').Visibility = $(if ($script:data) { 'Visible' } else { 'Collapsed' }); $script:quiet = $true; (N 'ClipList').SelectedIndex = -1; $script:quiet = $false }
function Open-Made($clip) {
    # Made clips shows the clip named in this note first
    if (-not $clip -and $script:data) { $clip = $script:data.Clips | Where-Object { $_.Stages.post.state -eq 'needs you' } | Select-Object -First 1 }
    $file = $null; if ($clip) { $file = $clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
    if ($file) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-select.txt'), $file.FullName) } catch { Add-SilentError $_ } }
    Go-Page 'library'
}

# ---------- one clip: how it was made ----------
function Show-ClipByName([string]$base) { if (-not $script:data) { return }; $cl = $script:data.Clips | Where-Object { $_.Clip -eq $base } | Select-Object -First 1; if ($cl) { Show-Clip $cl } }
function Show-Clip($clip) {
    $script:clip = $clip; $d = $script:data
    (N 'RecView').Visibility = 'Collapsed'; (N 'ClipView').Visibility = 'Visible'
    (N 'ClipCrumbRec').Text = (N 'RecTitle').Text; (N 'ClipCrumb').Text = Get-ClipName $clip; (N 'ClipTitle').Text = Get-ClipName $clip
    # the seven stages in a row, small
    $mr = N 'MiniRail'; $mr.Children.Clear(); $k = 0
    foreach ($s in $stageList) {
        $st = [string]$clip.Stages.($s.id).state; $draw = Get-DrawState $s.id $st; $now = ($s.id -eq $clip.Stage)
        $x = "<StackPanel $NS Orientation='Horizontal' VerticalAlignment='Center' ToolTip='$(Esc ([string]$clip.Stages.($s.id).line))' Background='Transparent'>" +
             $(if ($k) { "<Border Width='20' Height='2' CornerRadius='1' Background='$(if ($draw -eq 'done') { $c.Accent } else { $c.Hair })' VerticalAlignment='Center' Margin='8,0,8,0'/>" } else { '' }) +
             "<Border CornerRadius='16' Padding='$(if ($now) { '6,4,12,4' } else { '0' })' Background='$(if ($now) { $c.Sel } else { 'Transparent' })' BorderBrush='$(if ($now) { $c.Accent } else { 'Transparent' })' BorderThickness='1'><StackPanel Orientation='Horizontal'>" +
             "$((Get-ClipRailNodeXaml $c $draw ([string]$s.number) 24) -replace " xmlns='[^']+'", '')<TextBlock Text='$($s.title)' FontSize='13' FontWeight='$(if ($now) { 'SemiBold' } else { 'Normal' })' Foreground='$(if ($draw -in 'not done yet', 'not used') { $c.Sub } else { $c.Text })' VerticalAlignment='Center' Margin='8,0,0,0'/></StackPanel></Border></StackPanel>"
        [void]$mr.Children.Add((New-Xaml $x)); $k++
    }
    $w = Get-ClipWhere $clip
    (N 'ClipWhere').Text = "$(if ($clip.Length -gt 0) { (Fmt $clip.Length) + "  $([char]0xB7)  " })$($w.Head)"; (N 'ClipWhere').Foreground = Get-Brush $w.Colour
    # the picture, its versions, who decided
    $file = $clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    (N 'ClipThumb').Child = New-Xaml ((Get-ThumbXaml $file 220 391 10) -replace '^<Border ', "<Border $NS ")
    $vc = N 'VersionChips'; $vc.Children.Clear()
    foreach ($lay in $clip.Made) { $ck = $clip.Meta."check_$lay"; $kind = if (-not $ck) { 'plain' } elseif ([string]$ck.result -eq 'passed') { 'ready' } else { 'needs you' }
        $chip = New-Xaml (Get-ClipStateChipXaml $c ((Get-StageLayoutLabel $lay) + $(if (-not $ck) { ': not checked' } elseif ($kind -eq 'ready') { ': passed' } else { ': needs a look' })) $kind '0,0,6,6'); [void]$vc.Children.Add($chip) }
    (N 'VersionNote').Text = if ($clip.Made.Count -gt 1) { "$($clip.Made.Count) finished versions of this clip. Each was dressed, levelled and checked on its own." } elseif ($clip.Made.Count) { 'One finished version.' } else { 'No finished version yet: it has been found and cut, nothing more.' }
    $wl = N 'WhoLegend'; $wl.Children.Clear()
    $said = @{ 'measured' = 'a fact read off the sound or the picture'; 'the rules' = 'a choice made by the plain rules'; 'the AI' = 'a choice the AI made'; 'you' = 'something you chose or wrote' }
    foreach ($who in $script:StageWhos) {
        $n = @($clip.History | Where-Object { [string]$_.who -eq $who }).Count
        [void]$wl.Children.Add((New-Xaml "<Grid $NS Margin='0,0,0,8' Opacity='$(if ($n) { '1' } else { '0.45' })'><Grid.ColumnDefinitions><ColumnDefinition Width='100'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><Border HorizontalAlignment='Left' VerticalAlignment='Top'>$((Get-WhoChip $who) -replace " xmlns='[^']+'", '')</Border><TextBlock Grid.Column='1' Text='$(Esc "${n}: $($said[$who])")' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' VerticalAlignment='Center'/></Grid>"))
    }
    # the history, oldest first
    $tl = N 'Timeline'; $tl.Children.Clear(); $hist = @($clip.History); $i = 0
    if (-not $hist.Count) { [void]$tl.Children.Add((New-Xaml (Get-QuietXaml 'Nothing is on record for this clip.'))) }
    foreach ($h in $hist) {
        $i++; $id = [string]$h.stage; $mark = [string]$h.mark
        $look = if ($mark -eq 'stopped') { Get-ClipStateLook $c 'needs you' } elseif ($mark -eq 'passed') { Get-ClipStateLook $c 'ready' } else { $null }
        $ring = if ($look) { $look.Colour } else { $c.SecBorder }; $fill = if ($look) { Get-ClipTint $look.Colour } else { $c.Track }; $ink = if ($look) { $look.Colour } elseif ([string]$h.who -eq 'you') { $c.Text } else { $linkColour }
        $title = (Get-StageTitle $id) + $(if ([int]$h.try -gt 1) { ", try $([int]$h.try)" } else { '' })
        $chips = (Get-WhoChip ([string]$h.who)) + $(if ([string]$h.layout) { Get-ClipStateChipXaml $c (Get-StageLayoutLabel ([string]$h.layout)) 'plain' } else { '' }) + $(if ($mark -eq 'stopped') { Get-ClipStateChipXaml $c 'Stopped it' 'needs you' } elseif ($mark -eq 'passed') { Get-ClipStateChipXaml $c 'Passed' 'ready' } else { '' })
        $x = "<Grid $NS><Grid.ColumnDefinitions><ColumnDefinition Width='48'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             $(if ($i -lt $hist.Count) { "<Border Width='2' Background='$($c.Hair)' HorizontalAlignment='Left' Margin='15,36,0,0'/>" } else { '' }) +
             "<Border Width='32' Height='32' CornerRadius='16' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$fill' BorderBrush='$ring' BorderThickness='1'><TextBlock Text='&#x$($StageIcon[$id]);' FontFamily='$iconFont' FontSize='13' Foreground='$ink' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
             "<StackPanel Grid.Column='1' Margin='0,4,0,20'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
             "<StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc $title)' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' Margin='0,0,10,0'/>$($chips -replace " xmlns='[^']+'", '')</StackPanel>" +
             "<TextBlock Grid.Column='1' Text='$(Esc $(if ([string]$h.at) { Get-TimeWord ([string]$h.at) } else { 'time not kept' }))' FontSize='12' Foreground='$($c.Faint)' VerticalAlignment='Center' ToolTip='$(Esc (Get-TimeWord ([string]$h.at) -Day))'/></Grid>" +
             "<TextBlock Text='$(Esc (Get-LineWhat $h))' FontSize='14' TextWrapping='Wrap' LineHeight='20' Margin='0,6,0,0'/>" +
             $(if ([string]$h.why) { "<TextBlock Text='$(Esc ([string]$h.why))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,3,0,0'/>" } else { '' }) + '</StackPanel></Grid>'
        [void]$tl.Children.Add((New-Xaml $x))
    }
    if (-not $clip.Kept -and $hist.Count) { [void]$tl.Children.Add((New-Xaml "<TextBlock $NS Text='This clip was made before the app kept a history, so these lines were worked out from its notes just now. Times are shown only where the notes kept one.' FontSize='12' Foreground='$($c.Faint)' TextWrapping='Wrap' LineHeight='17' Margin='48,0,0,12'/>")) }
    # where it is now
    $nl = N 'NowList'; $nl.Children.Clear()
    foreach ($s in $stageList) {
        $stg = $clip.Stages.($s.id); $draw = Get-DrawState $s.id ([string]$stg.state); $look = Get-ClipStateLook $c $draw
        [void]$nl.Children.Add((New-Xaml ("<Grid $NS Margin='0,0,0,12'><Grid.ColumnDefinitions><ColumnDefinition Width='32'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><Border HorizontalAlignment='Left' VerticalAlignment='Top'>$((Get-ClipStageDotXaml $c $draw) -replace " xmlns='[^']+'", '')</Border>" +
            "<StackPanel Grid.Column='1'><StackPanel Orientation='Horizontal'><TextBlock Text='$($s.title)' FontSize='13' FontWeight='SemiBold' VerticalAlignment='Center' Margin='0,2,8,0'/><TextBlock Text='$(Esc $look.Word.ToLower())' FontSize='12' Foreground='$(if ($draw -in 'needs you', 'ready', 'held') { $look.Colour } else { $c.Faint })' VerticalAlignment='Center' Margin='0,3,0,0'/></StackPanel>" +
            "<TextBlock Text='$(Esc ([string]$stg.line))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,2,0,0'/></StackPanel></Grid>")))
    }
    $b = N 'ClipNextButton'
    if ($clip.Files.Count) { $b.Content = 'Watch it on Made clips'; $b.Tag = [string][char]0xE768; $script:clipNextDo = 'made' } else { $b.Content = 'Open Found clips'; $b.Tag = [string][char]0xE721; $script:clipNextDo = 'review' }
    Show-SendCard $clip
}

# ---------- send it back with a note (Send-Back.ps1 does the work, in its own hidden process; the AI is never called) ----------
$script:sending = $null; $script:sendFor = ''; $script:sendSaid = ''; $script:sendOk = $true
function Get-SendStage { foreach ($id in 'cut', 'look', 'sound', 'check') { if ((N "Send_$id").IsChecked) { return $id } }; return 'cut' }
function Set-SendStage([string]$id) {
    if ('cut', 'look', 'sound', 'check' -notcontains $id) { $id = 'cut' }
    foreach ($x in 'cut', 'look', 'sound', 'check') { (N "Send_$x").IsChecked = ($x -eq $id) }
    (N 'SendWhat').Text = Get-SendBackHelp $id
}
function Set-SendStatus([string]$text, [string]$colour = '') { $t = N 'SendStatus'; $t.Text = $text; $t.Visibility = $(if ($text) { 'Visible' } else { 'Collapsed' }); $t.Foreground = Get-Brush $(if ($colour) { $colour } else { $c.Sub }) }
# The card on a clip's page: which stage, your note, and what happened the last time. When Check stopped the clip it says
# why, and picks the stage the failed check belongs to.
function Show-SendCard($clip) {
    $meta = $clip.Meta; $stopped = ([string]$clip.Stages.check.state -eq 'needs you')
    $busy = [bool]($script:sending -and $script:sending.Clip -eq $clip.Clip)
    $sb = $null; if ($meta.PSObject.Properties['sendBack']) { $sb = $meta.sendBack }
    $badLay = ''; foreach ($lay in $clip.Made) { $ck = $meta."check_$lay"; if (-not $badLay -and $ck -and [string]$ck.result -ne 'passed') { $badLay = $lay } }
    $sg = $null; if ($badLay) { $sg = Get-SendBackSuggestion $meta."check_$badLay" }
    if ($script:sendFor -ne $clip.Clip) {
        $script:sendFor = $clip.Clip; $script:sendSaid = ''; (N 'SendNote').Text = $(if ($Preview -or $Embedded) { [string]$env:CLIP_PREVIEW_NOTE } else { '' })
        $want = 'cut'; if ($stopped -and $sg) { $want = [string]$sg.Stage }; if ($env:CLIP_PREVIEW_SENDSTAGE -and ($Preview -or $Embedded)) { $want = [string]$env:CLIP_PREVIEW_SENDSTAGE }
        Set-SendStage $want
    }
    $hint = N 'SendHint'
    if ($stopped -and $sg) {
        $why = @(Get-StageList2 $meta."check_$badLay".reasons | ForEach-Object { [string]$_ } | Where-Object { $_ }) | Select-Object -First 1
        $hint.Text = "Check stopped this clip ($(Get-StageLayoutLabel $badLay)). $(Get-StageShort ([string]$why) 170) $($sg.Why) Send it back there with a note, or pass it anyway: your call, written in its history."; $hint.Foreground = Get-Brush $c.Bad
    } else { $hint.Text = 'Pick the stage that should do its part again and say what you want. The version there is now is set aside, never deleted. The AI is not called.'; $hint.Foreground = Get-Brush $c.Sub }
    $refused = @($clip.Made | Where-Object { -not (Get-ClipPostGate $meta $_).Ok })
    (N 'PassButton').Visibility = $(if ($refused.Count -and [string]$clip.Stages.story.state -ne 'held' -and -not $busy) { 'Visible' } else { 'Collapsed' })
    (N 'SendButton').IsEnabled = (-not $script:sending); (N 'SendNote').IsEnabled = (-not $busy)
    if ($busy) { Set-SendStatus "Sent back to $(Get-StageTitle ([string]$script:sending.Stage)). It is being done again now$(if ([string]$script:sending.Stage -in 'cut', 'look') { ': making a clip again takes a few minutes' }). You can leave this page." $c.Warn }
    elseif ($script:sendSaid) { Set-SendStatus $script:sendSaid $(if ($script:sendOk) { $c.Text } else { $c.Bad }) }
    elseif ($sb -and [string]$sb.state -eq 'running') { Set-SendStatus "Sent back to $(Get-StageTitle ([string]$sb.stage)) at $(Get-TimeWord ([string]$sb.at)): being done again now, or it was stopped part-way. Send it back again if nothing changes." $c.Warn }
    elseif ($sb) { $with = ''; if ([string]$sb.note) { $with = ' with "' + (Get-StageShort ([string]$sb.note) 60) + '"' }
        Set-SendStatus ("Last time (try $([int]$sb.try), $(Get-TimeWord ([string]$sb.at) -Day)): sent back to $(Get-StageTitle ([string]$sb.stage))$with. " + (Get-StageShort ([string]$sb.said) 260)) $(if ([string]$sb.state -eq 'failed') { $c.Bad } else { '' }) }
    else { Set-SendStatus '' }
}
function Start-SendBack {
    $cl = $script:clip; if (-not $cl -or -not $script:data -or $script:sending) { return }
    $stage = Get-SendStage; $note = ([string](N 'SendNote').Text).Trim()
    $res = Join-Path $env:TEMP ('clip-sendback-' + [Guid]::NewGuid().ToString('N') + '.json'); $nf = $res -replace '\.json$', '.txt'
    try {
        [IO.File]::WriteAllText($nf, $note, (New-Object Text.UTF8Encoding($false)))
        $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Send-Back.ps1')`" -Run -MetaFile `"$(Join-Path $script:data.Dir 'clips.json')`" -Clip `"$($cl.Clip)`" -Stage $stage -NoteFile `"$nf`" -ResultFile `"$res`""
        $script:sending = @{ Proc = $proc; Result = $res; NoteFile = $nf; Clip = [string]$cl.Clip; Stage = $stage }; $script:sendSaid = ''
        Write-Log "$($cl.Clip): sent back to $stage by you, with the note `"$note`""
    } catch { $script:sendOk = $false; $script:sendSaid = "It could not be sent back: $($_.Exception.Message)"; Write-Log "send back could not start for $($cl.Clip): $($_.Exception.Message)" }
    Show-SendCard $cl
}
function Check-Sending {
    $s = $script:sending; if (-not $s -or -not $s.Proc.HasExited) { return }
    $script:sending = $null; $r = $null
    try { if (Test-Path -LiteralPath $s.Result) { $r = Get-Content -LiteralPath $s.Result -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { Add-SilentError $_ }
    Remove-Item -LiteralPath $s.Result, $s.NoteFile -Force -ErrorAction SilentlyContinue
    if ($r) { $script:sendOk = [bool]$r.Ok; $script:sendSaid = [string]$r.Said } else { $script:sendOk = $false; $script:sendSaid = 'Sending it back did not finish, and it left no answer. The version there was is still in place. The log on Home says more.' }
    if ($script:clip -and $script:clip.Clip -eq $s.Clip -and $r -and $r.Ok) { (N 'SendNote').Text = '' }
    Show-Recording -Keep
}
function Set-PassAnyway {
    $cl = $script:clip; if (-not $cl -or -not $script:data) { return }
    $mf = Join-Path $script:data.Dir 'clips.json'; $n = 0
    try { foreach ($lay in $cl.Made) { if (-not (Get-ClipPostGate (Read-StageMeta $mf $cl.Clip) $lay).Ok) { [void](Set-ClipPostAnyway $mf $cl.Clip $lay); $n++ } }; Write-Log "$($cl.Clip): passed for posting anyway by you ($n version(s))"; $script:sendOk = $true; $script:sendSaid = 'Passed anyway, by you. It is written in the history. It can now be saved as ready to post on Made clips.' }
    catch { $script:sendOk = $false; $script:sendSaid = "Your yes could not be recorded: $($_.Exception.Message)"; Write-Log "pass it anyway failed for $($cl.Clip): $($_.Exception.Message)" }
    Show-Recording -Keep
}

# ---------- behaviour ----------
foreach ($s in $stageList) { (N "Rail_$($s.id)").Add_Click({ param($src, $e) if ($script:quiet -or -not $script:data) { return }; Show-Stage ([string]$src.Tag); try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ } }) }
(N 'ClipList').Add_SelectionChanged({
    if ($script:quiet) { return }; $it = (N 'ClipList').SelectedItem; if (-not $it) { return }
    if ($it.Tag -is [string]) { Show-Stage 'story'; try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ }; $script:quiet = $true; (N 'ClipList').SelectedIndex = -1; $script:quiet = $false; return }
    Show-Clip $it.Tag
})
# a list inside a page that scrolls: the wheel moves the page, not the list
(N 'ClipList').Add_PreviewMouseWheel({ param($src, $e)
    $e.Handled = $true; $ev = New-Object Windows.Input.MouseWheelEventArgs $e.MouseDevice, $e.Timestamp, $e.Delta; $ev.RoutedEvent = [Windows.UIElement]::MouseWheelEvent; $ev.Source = $src
    $par = [Windows.Media.VisualTreeHelper]::GetParent($src); if ($par) { $par.RaiseEvent($ev) } })
(N 'PrevRec').Add_Click({ if ($script:recIndex -gt 0) { $script:recIndex--; $script:stage = ''; Show-Recording } })
(N 'NextRec').Add_Click({ if ($script:recIndex -lt $script:recs.Count - 1) { $script:recIndex++; $script:stage = ''; Show-Recording } })
(N 'FolderButton').Add_Click({ if ($script:data) { Start-Process explorer.exe "`"$($script:data.Dir)`"" } })
(N 'NextButton').Add_Click({
    $a = $script:nextDo; if (-not $a) { return }
    switch ([string]$a.Do) { 'rest' { Start-Rest } 'clip' { Show-ClipByName ([string]$a.Clip) } 'made' { Open-Made ($script:data.Clips | Where-Object { $_.Clip -eq [string]$a.Clip } | Select-Object -First 1) } default { Go-Page ([string]$a.Do) } }
})
foreach ($n in 'BackButton', 'CrumbBack') { (N $n).Add_Click({ Show-Rec }) }
(N 'ClipFolderButton').Add_Click({ $cl = $script:clip; if (-not $cl) { return }; $f = $cl.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($f) { Start-Process explorer.exe "/select,`"$($f.FullName)`"" } elseif ($script:data) { Start-Process explorer.exe "`"$($script:data.Dir)`"" } })
(N 'ClipNextButton').Add_Click({ if ($script:clipNextDo -eq 'made') { Open-Made $script:clip } else { Go-Page 'review' } })
foreach ($id in 'cut', 'look', 'sound', 'check') { (N "Send_$id").Add_Click({ param($src, $e) (N 'SendWhat').Text = Get-SendBackHelp ([string]$src.Tag) }) }
(N 'SendButton').Add_Click({ Start-SendBack })
(N 'PassButton').Add_Click({ Set-PassAnyway })

# Made clips (and anything else) can ask for one clip's history: a note with the clips folder and the clip's name.
function Read-WantedClip {
    $f = Join-Path $env:TEMP 'clipstudio-stages-clip.txt'; if (-not (Test-Path -LiteralPath $f)) { return $null }
    $t = @(); try { $t = @([IO.File]::ReadAllLines($f)) } catch { Add-SilentError $_ }; Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    if ($t.Count -ge 2 -and $t[0] -and $t[1]) { return @{ Dir = $t[0].Trim(); Clip = $t[1].Trim() } }; return $null
}
function Open-Wanted($want) {
    if (-not $want) { return }
    $all = @(Get-StageRecordings); $at = -1; for ($i = 0; $i -lt $all.Count; $i++) { if ($all[$i].TrimEnd('\') -ieq ([string]$want.Dir).TrimEnd('\')) { $at = $i } }
    if ($at -lt 0) { return }
    $script:recIndex = $at; $script:clip = $null; Show-Recording; Show-ClipByName ([string]$want.Clip)
}
$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({
    try {
        Check-Sending; Check-Resting
        $want = Read-WantedClip; if ($want) { Open-Wanted $want; return }
        if (-not $script:data) { Show-Recording; return }
        if ((Get-DirSig $script:data.Dir) -ne $script:sig -or @(Get-StageRecordings).Count -ne $script:recs.Count) { Show-Recording -Keep }      # a clip was made, checked or saved: show it
    } catch { Add-SilentError $_ }
})
function Show-First {
    $want = Read-WantedClip
    if ($env:CLIP_PREVIEW_REC) { $n = 0; if ([int]::TryParse([string]$env:CLIP_PREVIEW_REC, [ref]$n) -and $n -ge 1) { $script:recIndex = $n - 1 } }
    Show-Recording -Keep:([bool]$script:stage)
    if ($want) { Open-Wanted $want }
    elseif ($env:CLIP_PREVIEW_CLIP -and $script:data -and $script:data.Clips.Count) { $n = 0; if ([int]::TryParse([string]$env:CLIP_PREVIEW_CLIP, [ref]$n) -and $n -ge 1 -and $n -le $script:data.Clips.Count) { Show-Clip $script:data.Clips[$n - 1] } else { Show-ClipByName ([string]$env:CLIP_PREVIEW_CLIP) } }
}

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { Show-First; $timer.Start() }
    function Leave-Page { $timer.Stop() }
    function Close-Page { $timer.Stop() }
    return
}
Show-First
if ($Preview) {
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    return
}
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) try { $win.DragMove() } catch { Add-SilentError $_ } })
$win.Add_Loaded({ $timer.Start() })
$win.Add_Closed({ $timer.Stop() })
[void]$win.ShowDialog()
