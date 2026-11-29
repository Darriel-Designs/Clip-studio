# Clip Studio: the one home window for everything.
#   - your recordings, with what has been made from each, and buttons to find highlights or split into parts
#   - Review clips, Settings, the gallery
#   - what happens after each stream
#   - the Claude API key (typed here by you, stored in your Windows user settings, never written to a file by this tool)
# ASCII-only source; glyphs are character codes.
param([string]$Preview,
      [string]$Page = '',       # which page to show: preview, home (Recordings), review, settings ...; empty = the page the app opens on (Preview when there is a clip to preview, else Recordings)
      [switch]$SkipSkinPick,    # do not open the look picker (a restart that was itself the choice of a look)
      [string]$PreviewMenu,         # with -Preview only: draw the side menu 'open' or 'folded' whatever was saved (a picture never saves anything)
      [string]$PreviewSkinPicker,   # draw the opening look picker to this picture and stop (never opens a window, never takes the one-window lock)
      [int]$AfterPid = 0)       # wait for this process to end first (a restart: the old window still holds the one-window lock until it is gone)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Home-Model.ps1')      # Save key and Remove key go through Home's model to Platform.ps1's one key store (R16 fault 4, M20); its Test-RecordingBusy is replaced below by this window's own
if ($Preview) { $env:CLIPSTUDIO_PREVIEW_DRAW = '1' }      # a picture is being drawn: the Preview page opens no video and draws a decoded frame instead
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# The opening look picker, drawn to a picture for checking. It takes no lock and shows nothing.
if ($PreviewSkinPicker) {
    . (Join-Path $PSScriptRoot 'Theme.ps1'); . (Join-Path $PSScriptRoot 'Skin-Picker.ps1')
    $c0 = Get-ClipTheme; $last0 = $(if ($env:CLIPSTUDIO_SKIN -and $script:ClipSkins.ContainsKey($env:CLIPSTUDIO_SKIN.ToLower())) { $env:CLIPSTUDIO_SKIN.ToLower() } else { Get-SkinPick })
    $w0 = New-SkinPickerWindow $c0 $last0 (-not (Get-SkinAsk)); Save-SkinPicture $w0.Content $PreviewSkinPicker $c0.Field
    return
}
# A restart waits for the old window's process to be gone, so the one-window lock below is free (it never leaves two windows).
if ($AfterPid -gt 0) { $oldProc = Get-Process -Id $AfterPid -ErrorAction SilentlyContinue; if ($oldProc) { if (-not $oldProc.WaitForExit(30000)) { Add-SilentError ([Management.Automation.ErrorRecord]::new([Exception]::new('the old Clip Studio window did not end in 30 seconds'), 'RestartWait', 'OperationTimeout', $null)) } } }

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
$folder = Get-RecordingFolder      # Common.ps1: the one answer to where recordings and their clips are kept
function Read-RawSettings { try { return (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json) } catch { return $null } }
function Set-RawSetting([string]$key, $value) {
    $o = [ordered]@{}; $j = Read-RawSettings
    if ($j) { foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } } else { foreach ($p in (Get-ClipSettings).PSObject.Properties) { $o[$p.Name] = $p.Value } }
    $o[$key] = $value; Save-ClipSettings $o
}
function Test-KeySaved { return [bool]([Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User') -or [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine')) }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
. (Join-Path $PSScriptRoot 'Skin-Picker.ps1')
# The look picker: only for a live window (never under -Preview or CLIPSTUDIO_SKIN, never when ticked off), and only after the one-window lock above, so a second launch never asks.
# What he picks is saved in settings.json ("skin") before the theme is read just below, so the first page is drawn in it.
if (Test-SkinPickerWanted ([bool]$Preview) ([bool]$SkipSkinPick) ([string]$env:CLIPSTUDIO_SKIN) (Get-SkinAsk)) { [void](Invoke-SkinPicker (Get-ClipTheme)) }
$c = Get-ClipTheme; $light = [bool]$c.Light
$autoSub = $(if ($c.Room) { 'As set in Settings' } else { 'Cut, captioned and formatted as set in Settings' }); $autoSubTip = $(if ($c.Room) { ' ToolTip="Cut, captioned and formatted as set in Settings"' } else { '' })      # Control room: a short label, the whole line as the tooltip
# The calm looks (violet, violetgold, forest) draw depth with lighter surfaces, not with a shadow, a glow or a sheen; studio, ocean and volt are drawn as they were.
. (Join-Path $PSScriptRoot 'Side-Menu.ps1')
. (Join-Path $PSScriptRoot 'Preview-Model.ps1')      # which page the app opens on, and the Preview page's numbers
# The ten pages are one folding glass menu on the left, in every look (it was a row of tabs along the top). It is open or folded as he last left it.
$menuOpen = ((Get-MenuFold) -eq 'open'); if ($Preview -and $PreviewMenu) { $menuOpen = ($PreviewMenu.ToLower() -eq 'open') }
$menuW = Get-MenuWidth $menuOpen; $frostVis = $(if ($menuOpen) { 'Visible' } else { 'Collapsed' })
$menuFillOp = $(if ($c.Forest) { '1' } else { '0.92' })      # a light frost: the page shows through at 8 percent, so no word behind the menu can be read through its names
$menuFill = $(if ($c.Forest) { '#EB' + ([string]$c.Group).Substring(3) } else { [string]$c.Group })   # forest's panel colour carries its own alpha (78 percent): the menu takes the same colour at 92
if ($c.Room) { $menuFill = [string]$c.Glass }      # Control room: the glass has its own tone, a little lighter than the page
$navStyle = 'MenuNav'; $winShadow = $(if ($c.Calm) { '0' } else { '0.5' })
# Control room: the page he is on is marked by one element behind the rows (gold edge 2 px, the warm fill) that Side-Menu.ps1 slides from row to row. The other looks have none.
$menuMarkXaml = ''; if ($c.Room) { $menuMarkXaml = '<Grid x:Name="MenuMark" VerticalAlignment="Top" Height="44" Visibility="Collapsed" IsHitTestVisible="False"><Grid.RenderTransform><TranslateTransform Y="0"/></Grid.RenderTransform><Border Background="' + $c.Sel + '"/><Border Width="2" HorizontalAlignment="Left" Margin="0,6" Background="' + $c.Accent + '"/></Grid>' }
$wordFx = $(if ($c.Room) { ' FontWeight="Bold"' } else { '' })      # Control room: the wordmark is the condensed face in bold
$libSwitchLook = 'HorizontalAlignment="Center" CornerRadius="11" Background="' + $c.Track + '" Padding="3"'
if ($c.Room) { $libSwitchLook = 'HorizontalAlignment="Left" Background="Transparent" BorderBrush="' + $c.Hair + '" BorderThickness="0,0,0,1" Padding="0"' }      # Control room: the page's own left edge, a hairline under the two choices, no box
$logoFx = $(if ($c.Calm) { '' } else { "<Border.Effect><DropShadowEffect Color=`"$($c.Accent)`" BlurRadius=`"18`" ShadowDepth=`"0`" Opacity=`"0.55`"/></Border.Effect>" })

# FOREST only (empty for every other look): the one soft green glow behind the main thing on screen, and the hairline grid with its small plus marks.
$forestBack = ''; $forestFront = ''; $wordSize = 17; $statusW = 175
if ($c.Forest) {
    $wordSize = 21; $statusW = 150
    $forestBack = '<Border CornerRadius="16" ClipToBounds="True" IsHitTestVisible="False"><Canvas x:Name="ForestBack"><Ellipse x:Name="ForestGlow" Width="700" Height="560"><Ellipse.Fill><RadialGradientBrush><GradientStop Color="#E03CBF7A" Offset="0"/><GradientStop Color="#802A9A62" Offset="0.42"/><GradientStop Color="#001F8A55" Offset="1"/></RadialGradientBrush></Ellipse.Fill></Ellipse></Canvas></Border>'
    $forestFront = '<Canvas x:Name="ForestLines" IsHitTestVisible="False" ClipToBounds="True"/>'
}

# Every page gets the same window: as tall as fits this screen, 800 at most. Pages taller than that scroll inside it.
$hostH = 800; try { Add-Type -AssemblyName System.Windows.Forms; $hostH = [int][Math]::Max(520, [Math]::Min(800, [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height - 226)) } catch { Add-SilentError $_ }
$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip Studio" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="CanResize"
        Width="1508" Height="$($hostH + 204)" MinWidth="1508" MinHeight="620" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <WindowChrome.WindowChrome><WindowChrome CaptionHeight="0" ResizeBorderThickness="36" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/></WindowChrome.WindowChrome>
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>

  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="16">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="44" ShadowDepth="14" Direction="270" Opacity="$winShadow" Color="#000000"/></Border.Effect>
    </Border>
    <Border CornerRadius="16" IsHitTestVisible="False"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Sheen)" Offset="0"/><GradientStop Color="#00FFFFFF" Offset="0.22"/></LinearGradientBrush></Border.Background></Border>
    <Border CornerRadius="16" BorderThickness="1.2" IsHitTestVisible="False">
      <Border.BorderBrush><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="$($c.Rim1)" Offset="0"/><GradientStop Color="$($c.Rim2)" Offset="0.4"/><GradientStop Color="$($c.Rim2)" Offset="0.75"/><GradientStop Color="$($c.Rim1)" Offset="1"/></LinearGradientBrush></Border.BorderBrush>
    </Border>
    $forestBack

    <Grid x:Name="Content" Margin="82,20,26,22" Width="1340" HorizontalAlignment="Center" RenderOptions.ClearTypeHint="Enabled" TextOptions.TextRenderingMode="ClearType">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
      <Grid x:Name="HeaderRow" Margin="0,0,0,16">
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
          <Grid Width="40" Height="40" VerticalAlignment="Top">
            <Border CornerRadius="12" Background="$($c.On)">$logoFx</Border>
            <Rectangle Width="26" Height="15" RadiusX="3" RadiusY="3" Stroke="$($c.OnText)" StrokeThickness="1.6" Opacity="0.5" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            <Rectangle Width="13" Height="23" RadiusX="3.5" RadiusY="3.5" Fill="$($c.OnText)" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            <Polygon Points="0,0 5.5,3.5 0,7" Fill="$($c.On)" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="1.5,0,0,0"/>
          </Grid>
          <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="CLIP STUDIO" FontSize="$wordSize" FontFamily="$($c.FontBrand)"$wordFx IsHitTestVisible="False"/>
            <!-- The one status line of the window: what the app is doing now. Its tooltip carries the longer facts. -->
            <Grid Margin="0,1,0,0">
              <StackPanel Orientation="Horizontal" Background="Transparent">
                <Ellipse x:Name="StatusDot" Width="7" Height="7" Fill="$($c.Faint)" Margin="0,1,7,0" VerticalAlignment="Center"/>
                <TextBlock x:Name="StatusLine" Text="" Style="{StaticResource Sub}" FontSize="11.5" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis" MaxWidth="$statusW" VerticalAlignment="Center"/>
              </StackPanel>
              <Border x:Name="BusyBar" Width="96" Height="2" CornerRadius="1" Background="$($c.Track)" ClipToBounds="True" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="0,0,0,-3" Visibility="Collapsed" IsHitTestVisible="False">
                <Border Width="36" HorizontalAlignment="Left" CornerRadius="1" Background="$($c.Accent)"><Border.RenderTransform><TranslateTransform x:Name="BusyX" X="-36"/></Border.RenderTransform></Border>
              </Border>
            </Grid>
          </StackPanel>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
          <Button x:Name="MinButton" AutomationProperties.Name="Minimize" Style="{StaticResource Round}" Width="34" Height="34" Margin="0,0,8,0" ToolTip="Minimize">
            <TextBlock Text="&#xE921;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="0,3,0,0"/>
          </Button>
          <Button x:Name="CloseButton" AutomationProperties.Name="Close" Style="{StaticResource Round}" Width="34" Height="34" ToolTip="Close this window. Clip Studio keeps running by the clock.">
            <TextBlock Text="&#xE8BB;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="0,3,0,0"/>
          </Button>
        </StackPanel>
      </Grid>

      <!-- The Library has two views, one tab: this switch is drawn once, above the page, for either. -->
      <Border x:Name="LibSwitch" Grid.Row="1" $libSwitchLook Margin="0,0,0,14" Visibility="Collapsed">
        <StackPanel Orientation="Horizontal">
          <RadioButton x:Name="LibAll" GroupName="libview" Tag="records" Content="All clips" Style="{StaticResource Seg}" MinWidth="110" AutomationProperties.Name="All clips" ToolTip="Every clip at every stage, with how it did once posted."/>
          <RadioButton x:Name="LibFinished" GroupName="libview" Tag="library" Content="Finished" Style="{StaticResource Seg}" MinWidth="110" AutomationProperties.Name="Finished" ToolTip="Watch the finished clips, then save, send to CapCut or delete."/>
        </StackPanel>
      </Border>
      <ScrollViewer x:Name="HostScroll" Grid.Row="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
      <Grid x:Name="Host">
      <TextBlock x:Name="PageNote" Text="" Style="{StaticResource Sub}" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,80"/>
      <Grid x:Name="HomePage" Width="1340" HorizontalAlignment="Center" VerticalAlignment="Top">
        <Grid.ColumnDefinitions><ColumnDefinition Width="380"/><ColumnDefinition Width="18"/><ColumnDefinition Width="*"/><ColumnDefinition Width="18"/><ColumnDefinition Width="420"/></Grid.ColumnDefinitions>

        <!-- IN: the recordings -->
        <StackPanel Grid.Column="0">
          <TextBlock x:Name="RecHead" Text="Your recordings" Style="{StaticResource Head}"/>
          <Border CornerRadius="16" Background="$($c.Group)" Padding="6" Height="480">
            <ListBox x:Name="Recs" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource Item}"/>
          </Border>
        </StackPanel>

        <!-- OUT: what came out of the selected recording, and the one thing to do next -->
        <StackPanel Grid.Column="2">
          <TextBlock x:Name="OutHead" Text="What came out" Style="{StaticResource Head}"/>
          <Border Style="{StaticResource Group}" Padding="20,18" Height="480">
            <StackPanel>
              <TextBlock x:Name="OutCount" Text="" FontSize="26" FontWeight="SemiBold" FontFamily="$($c.FontDisplay)"/>
              <TextBlock x:Name="OutSplit" Text="" Style="{StaticResource Sub}" Margin="0,2,0,0"/>
              <Border Style="{StaticResource Hair}" Margin="0,14,0,12"/>
              <TextBlock x:Name="OutTitles" Text="" FontSize="13" LineHeight="23" TextWrapping="NoWrap" Height="168"/>
              <StackPanel x:Name="MainSlot" Margin="0,6,0,0">
                <Button x:Name="ReviewButton" Height="44" Tag="&#xE890;" Style="{StaticResource Blue}" Content="See Found clips" ToolTip="Opens the Found clips tab for the recording selected on the left."/>
              </StackPanel>
              <TextBlock x:Name="RecNote" Text="" Style="{StaticResource Sub}" Margin="4,10,0,0" MinHeight="18"/>
              <Expander x:Name="FoldMore" Style="{StaticResource Fold}" Header="More" Margin="0,4,0,0" IsExpanded="False">
                <StackPanel>
                  <StackPanel x:Name="MoreSlot" Margin="0,0,0,8">
                    <Button x:Name="BothButton" Height="44" Tag="&#xE945;" Style="{StaticResource Pill}" Content="Process stream" ToolTip="Finds the clips in the selected recording and, if it is over 1 GB and not split yet, cuts it into parts under 1 GB. This is what happens by itself after a stream."/>
                  </StackPanel>
                  <UniformGrid Rows="1">
                    <Button x:Name="HlButton" Height="44" Tag="&#xE721;" Style="{StaticResource Pill}" Content="Find clips" Margin="0,0,4,0" ToolTip="Search the selected recording for clips, and nothing else. Clips already found or made for it are kept: they are set aside, not deleted."/>
                    <Button x:Name="SplitButton" Height="44" Tag="&#xE8C6;" Style="{StaticResource Pill}" Content="Split into parts" Margin="4,0,0,0" ToolTip="Cut the selected recording into parts under 1 GB, with no quality change."/>
                  </UniformGrid>
                  <UniformGrid Rows="1" Margin="0,8,0,0">
                    <Button x:Name="MadeButton" Height="44" Tag="&#xE714;" Style="{StaticResource Pill}" Content="Finished" Margin="0,0,4,0" ToolTip="Open the Library on the finished clips: watch them, then save, send to CapCut or delete."/>
                    <Button x:Name="SettingsButton" Height="44" Tag="&#xE713;" Style="{StaticResource Pill}" Content="Settings" Margin="4,0,4,0"/>
                    <Button x:Name="GalleryButton" Height="44" Tag="&#xE8B9;" Style="{StaticResource Pill}" Content="Gallery" Margin="4,0,0,0"/>
                  </UniformGrid>
                  <Button x:Name="DeleteButton" Style="{StaticResource Red}" Height="44" FontSize="12" Tag="&#xE74D;" Content="Delete recording" Margin="0,8,0,0" HorizontalAlignment="Left" ToolTip="Move the selected recording to the Recycle Bin. Clips and parts already made from it are kept."/>
                </StackPanel>
              </Expander>
              <TextBlock x:Name="ClipSummary" Text="" Style="{StaticResource Sub}" Margin="4,6,0,0"/>
            </StackPanel>
          </Border>
        </StackPanel>

        <!-- DETAILS: an inspector, one tab open at a time -->
        <StackPanel Grid.Column="4">
          <TextBlock Text="Details" Style="{StaticResource Head}"/>
          <Border CornerRadius="11" Background="$($c.Track)" Padding="3" Margin="0,0,0,8">
            <UniformGrid Rows="1">
              <RadioButton x:Name="TabBtn_stream" GroupName="hometab" Tag="stream" Content="After stream" Style="{StaticResource Seg}" FontSize="12" Padding="4,6" MinHeight="44" IsChecked="True" ToolTip="After each stream: what happens by itself once a stream ends."/>
              <RadioButton x:Name="TabBtn_ai" GroupName="hometab" Tag="ai" Content="Your AI" Style="{StaticResource Seg}" FontSize="12" Padding="4,6" MinHeight="44"/>
              <RadioButton x:Name="TabBtn_better" GroupName="hometab" Tag="better" Content="Getting better" Style="{StaticResource Seg}" FontSize="12" Padding="4,6" MinHeight="44" ToolTip="Getting better: your rules, ideas for the app, updates."/>
              <RadioButton x:Name="TabBtn_activity" GroupName="hometab" Tag="activity" Content="Activity" Style="{StaticResource Seg}" FontSize="12" Padding="4,6" MinHeight="44"/>
            </UniformGrid>
          </Border>
          <Border Style="{StaticResource Group}" MinHeight="436">
            <Grid>
              <StackPanel x:Name="Tab_stream">
                <CheckBox x:Name="AutoHl" MinHeight="44" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Find clips automatically"/><TextBlock Text="$autoSub" Style="{StaticResource Sub}"$autoSubTip/></StackPanel></CheckBox>
                <Border Height="1" Background="$($c.Hair)" Margin="0,8"/>
                <TextBlock Text="What you make" ToolTip="Tells Claude what a good clip looks like for your kind of video, and how to write the headline and caption."/>
                <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,8,0,2">
                  <UniformGrid Rows="1">
                    <RadioButton x:Name="KindGameplay" GroupName="kind" Tag="gameplay" Content="Gameplay" MinHeight="44" Style="{StaticResource Seg}"/>
                    <RadioButton x:Name="KindReaction" GroupName="kind" Tag="reaction" Content="Reactions" MinHeight="44" Style="{StaticResource Seg}"/>
                    <RadioButton x:Name="KindTalk" GroupName="kind" Tag="talk" Content="Talking" MinHeight="44" Style="{StaticResource Seg}"/>
                    <RadioButton x:Name="KindOther" GroupName="kind" Tag="other" Content="Other" MinHeight="44" Style="{StaticResource Seg}"/>
                  </UniformGrid>
                </Border>
                <Grid Margin="0,8,0,0">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <TextBlock Text="Game or topic" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="2,0,10,0"/>
                  <Border Grid.Column="1" CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="44">
                    <TextBox x:Name="TopicBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="40" ToolTip="The game, show or subject your videos are about, for example GTA 6. Used in headlines, captions and the default hashtag. Leave empty if it varies."/>
                  </Border>
                </Grid>
                <Border Height="1" Background="$($c.Hair)" Margin="0,8"/>
                <CheckBox x:Name="CamRec" MinHeight="44" Style="{StaticResource Switch}" ToolTip="Records your camera as its own file while Streamlabs records, so clips can cut you out of your green screen and place you anywhere at any size (set where on the Brand tab). Needs a green screen and Streamlabs Desktop."><StackPanel><TextBlock Text="Record my camera on its own"/><TextBlock x:Name="CamNote" Text="So clips can move you around freely" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
                <Button x:Name="CamSetup" Tag="&#xE722;" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="Set up camera recording" Margin="0,8,0,0" ToolTip="Adds a camera-only scene to Streamlabs and points its Virtual Webcam at it. Your other scenes are not touched. Safe to press again."/>
                <Border Height="1" Background="$($c.Hair)" Margin="0,8"/>
                <TextBlock Text="Split the full recording into parts under 1 GB"/>
                <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,8,0,2">
                  <UniformGrid Rows="1">
                    <RadioButton x:Name="SplitAsk" GroupName="split" Tag="ask" Content="Ask me" MinHeight="44" Style="{StaticResource Seg}"/>
                    <RadioButton x:Name="SplitAlways" GroupName="split" Tag="always" Content="Always" MinHeight="44" Style="{StaticResource Seg}"/>
                    <RadioButton x:Name="SplitNever" GroupName="split" Tag="never" Content="Never" MinHeight="44" Style="{StaticResource Seg}"/>
                  </UniformGrid>
                </Border>
              </StackPanel>

              <StackPanel x:Name="Tab_ai" Visibility="Collapsed">
                <TextBlock x:Name="SeatSummary" Text="" TextWrapping="Wrap" Margin="0,0,0,8"/>
                <Button x:Name="SeatsButton" Height="44" Tag="&#xE99A;" Style="{StaticResource Pill}" Content="Choose the pilot and co-pilot" Margin="0,0,0,10" ToolTip="Pick which AI does the work, and an optional second AI that backs it up or checks it. Claude, OpenAI, Gemini, or a free model on this PC."/>
                <TextBlock x:Name="KeyStatus" Text="" TextWrapping="Wrap" Margin="0,0,0,8" Style="{StaticResource Sub}"/>
                <Button x:Name="ConnectButton" Height="44" Tag="&#xE77B;" Style="{StaticResource Blue}" Content="Connect with my Claude login" ToolTip="Signs the Claude tool on this PC in to your Claude account, in your browser. No API key needed."/>
                <TextBlock x:Name="KeyToggle" Text="Use an API key instead" Style="{StaticResource Sub}" Padding="0,14" Margin="2,0,0,0" Cursor="Hand" TextDecorations="Underline" Visibility="Collapsed"/>
                <StackPanel x:Name="KeyMore">
                <TextBlock Text="Or use an API key:" Style="{StaticResource Sub}" Margin="0,10,0,6"/>
                <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="44">
                  <PasswordBox x:Name="KeyBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" ToolTip="Paste your key here. It starts with sk-ant-"/>
                </Border>
                <UniformGrid Rows="1" Margin="0,8,0,0">
                  <Button x:Name="KeySave" Height="44" Tag="&#xE74E;" Style="{StaticResource Pill}" Content="Save key" Margin="0,0,4,0"/>
                  <Button x:Name="KeyTest" Height="44" Tag="&#xE73E;" Style="{StaticResource Pill}" Content="Test" Margin="4,0,4,0"/>
                  <Button x:Name="KeyRemove" Height="44" Tag="&#xE74D;" Style="{StaticResource Pill}" Content="Remove" Margin="4,0,0,0"/>
                </UniformGrid>
                <TextBlock x:Name="KeyWhy" Text="Why?" Style="{StaticResource Sub}" Padding="0,14" Margin="2,0,0,0" Cursor="Hand" TextDecorations="Underline" HorizontalAlignment="Left"/>
                <TextBlock x:Name="KeyNote" Style="{StaticResource Sub}" Margin="0,6,0,0" LineHeight="17" Visibility="Collapsed" Text="Connected, Claude judges each clip, writes the headline and trims the clip. Your Claude login counts toward your plan's usage. An API key is billed separately (console.anthropic.com)."/>
                </StackPanel>
              </StackPanel>

              <StackPanel x:Name="Tab_better" Visibility="Collapsed">
                <TextBlock x:Name="LearnText" Text="" Style="{StaticResource Sub}" LineHeight="18"/>
                <UniformGrid Columns="2" Margin="0,10,0,0">
                  <Button x:Name="RulesButton" Tag="&#xE8FD;" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="My rules" Margin="0,0,4,8" ToolTip="Your standing rules for clips, one per line. Claude follows them when it picks clips, chats and makes changes. Opens in Notepad; edit freely."/>
                  <Button x:Name="IdeasButton" Tag="&#xEA80;" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="App ideas" Margin="4,0,0,8" ToolTip="Claude's latest review of the app, or the notes collected so far if there is no review yet."/>
                  <Button x:Name="AppReviewButton" Tag="&#xE7C3;" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="Claude's review" Margin="0,0,4,0" ToolTip="Claude looks at what you kept, deleted, changed and asked for, and writes how the app could be better. Takes a few minutes."/>
                  <Button x:Name="SetupButton" Tag="&#xE95E;" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="Check setup" Margin="4,0,0,0" ToolTip="Checks that everything Clip Studio needs is on this PC and switched on, and says what to fix."/>
                </UniformGrid>
                <Border Height="1" Background="$($c.Hair)" Margin="0,12,0,10"/>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="44">
                    <TextBox x:Name="FeedbackBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="600" ToolTip="What is broken, confusing or missing? It goes to the shared list everyone who uses Clip Studio reports to."/>
                  </Border>
                  <Button x:Name="FeedbackButton" Tag="&#xED15;" Grid.Column="1" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="Send feedback" Margin="8,0,0,0"/>
                </Grid>
                <Button x:Name="UpdateButton" Tag="&#xE895;" Style="{StaticResource Pill}" Height="44" FontSize="13" Content="Check for updates" Margin="0,8,0,0" HorizontalAlignment="Left" ToolTip="Looks for a newer Clip Studio in the shared project and installs it. Your clips, settings and look are kept."/>
              </StackPanel>

              <StackPanel x:Name="Tab_activity" Visibility="Collapsed">
                <TextBlock x:Name="Activity" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis" LineHeight="19"/>
              </StackPanel>
            </Grid>
          </Border>
        </StackPanel>
      </Grid>
      </Grid>
      </ScrollViewer>
    </Grid>
    $forestFront

    <!-- THE SIDE MENU: folded it is a thin strip of icons (each with its page name as a tooltip), open it shows icon, name and the count in brackets. It opens OVER the page.
         Glass: a see-through fill and a one-pixel hairline, with a light blurred copy of the page under it (only while open). Every colour is a Theme.ps1 value. -->
    <Border x:Name="SideMenu" Width="$menuW" HorizontalAlignment="Left" VerticalAlignment="Stretch" Margin="14,14,0,14" BorderBrush="$($c.FieldBorder)" BorderThickness="1" ClipToBounds="True">
      <Grid>
        <Rectangle x:Name="MenuFrost" HorizontalAlignment="Left" VerticalAlignment="Stretch" Width="224" Margin="-12" IsHitTestVisible="False" Visibility="$frostVis">
          <Rectangle.Fill><VisualBrush x:Name="FrostBrush" Stretch="None" AlignmentX="Left" AlignmentY="Top" ViewboxUnits="Absolute" Viewbox="0,0,224,600"/></Rectangle.Fill>
          <Rectangle.Effect><BlurEffect Radius="10" RenderingBias="Performance"/></Rectangle.Effect>
        </Rectangle>
        <Border x:Name="MenuFill" Background="$menuFill" Opacity="$menuFillOp" IsHitTestVisible="False"/>$menuMarkXaml
        <StackPanel Margin="0,6,0,0">
          <Button x:Name="MenuToggle" Style="{StaticResource MenuBtn}" AutomationProperties.Name="Menu" ToolTip="Open the menu"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE700;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><TextBlock Grid.Column="1" Text="Menu" VerticalAlignment="Center" TextWrapping="NoWrap"/></Grid></Button>
          <Border Style="{StaticResource Hair}" Margin="10,5,10,5"/>
          <RadioButton x:Name="NavPreview" GroupName="nav" Tag="preview" AutomationProperties.Name="Preview" Style="{StaticResource $navStyle}" ToolTip="The finished clips you have not heard yet, one at a time: the picture, its checks and its timeline."><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE714;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Preview" TextWrapping="NoWrap"/><TextBlock x:Name="CountPreview" Tag="cnt" Text="" Margin="6,0,0,0" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavHome" GroupName="nav" Tag="home" AutomationProperties.Name="Recordings" Style="{StaticResource $navStyle}" IsChecked="True"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE80F;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Recordings" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavReview" GroupName="nav" Tag="review" AutomationProperties.Name="Found clips" Style="{StaticResource $navStyle}"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Found clips" TextWrapping="NoWrap"/><TextBlock x:Name="CountReview" Tag="cnt" Text="" Margin="6,0,0,0" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavStages" GroupName="nav" Tag="stages" AutomationProperties.Name="Stages" Style="{StaticResource $navStyle}" ToolTip="One recording, stage by stage: what each stage did to its clips, and what is waiting for you."><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE8FD;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Stages" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavRecords" GroupName="nav" Tag="records" AutomationProperties.Name="Library" Style="{StaticResource $navStyle}" ToolTip="Every clip at every stage, and the finished ones to watch."><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE8F1;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            <Ellipse x:Name="LibraryDot" Width="8" Height="8" Margin="0,8,9,0" HorizontalAlignment="Right" VerticalAlignment="Top" Fill="$($c.Sub)" Visibility="Collapsed"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Library" TextWrapping="NoWrap"/><TextBlock x:Name="CountRecords" Tag="cnt" Text="" Margin="6,0,0,0" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavPost" GroupName="nav" Tag="post" Style="{StaticResource $navStyle}" ToolTip="Clips saved as ready to post, one at a time onto TikTok." AutomationProperties.Name="Post"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE724;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            <Ellipse x:Name="PostDot" Width="8" Height="8" Margin="0,8,9,0" HorizontalAlignment="Right" VerticalAlignment="Top" Fill="$($c.Sub)" Visibility="Collapsed"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Post" TextWrapping="NoWrap"/><TextBlock x:Name="CountPost" Tag="cnt" Text="" Margin="6,0,0,0" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavBrand" GroupName="nav" Tag="brand" AutomationProperties.Name="Brand" Style="{StaticResource $navStyle}" ToolTip="Your look: the cover and headline style every clip gets."><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE790;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Brand" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavSocials" GroupName="nav" Tag="socials" AutomationProperties.Name="My socials" Style="{StaticResource $navStyle}" ToolTip="Your handles, and the tag shown on your clips."><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE716;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="My socials" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavResolve" GroupName="nav" Tag="resolve" AutomationProperties.Name="Resolve" Style="{StaticResource $navStyle}" ToolTip="DaVinci Resolve, fitted in here in the page."><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE8A7;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Resolve" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
          <RadioButton x:Name="NavSettings" GroupName="nav" Tag="settings" AutomationProperties.Name="Settings" Style="{StaticResource $navStyle}"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE713;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/><StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center"><TextBlock Tag="lbl" Text="Settings" TextWrapping="NoWrap"/></StackPanel></Grid></RadioButton>
        </StackPanel>
      </Grid>
    </Border>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
# The Details inspector on Home: four tabs, one open at a time.
$homeTabs = 'stream', 'ai', 'better', 'activity'
function Show-HomeTab([string]$name) {
    foreach ($t in $homeTabs) { (N "Tab_$t").Visibility = if ($t -eq $name) { 'Visible' } else { 'Collapsed' }; (N "TabBtn_$t").IsChecked = ($t -eq $name) }
}
foreach ($t in $homeTabs) { (N "TabBtn_$t").Add_Checked({ param($src, $e) Show-HomeTab ([string]$src.Tag) }) }
# Anything that goes wrong in a button or timer is written to the log and shown in the header, instead of failing with no trace.
$win.Dispatcher.Add_UnhandledException({ param($src, $e) try { Write-Log "ERROR: $($e.Exception.Message)"; (N 'StatusLine').Text = "Something went wrong: $($e.Exception.Message)"; (N 'StatusLine').ToolTip = "Something went wrong: $($e.Exception.Message)" } catch { Add-SilentError $_ }; $e.Handled = $true })
try { $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri](Join-Path $PSScriptRoot 'Splitter\ClipSplitter.png')) } catch { Add-SilentError $_ }

# ---------- recordings ----------
function Get-Recordings {
    return @(Get-ChildItem $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$' } | Sort-Object Name -Descending | ForEach-Object {
        $hl = @(Get-ChildItem (Get-RecordingClipsFolder $_.FullName) -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue).Count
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
# A recording as the row shows it: its date and time in words, never its file name.
function Get-RecWhen($file) { try { return [DateTime]::ParseExact($file.BaseName, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture).ToString('ddd d MMM, h:mm tt') } catch { Add-SilentError $_; return 'that day' } }
function New-RecItem($r) {
    $when = Get-RecWhen $r.File
    $size = if ($r.File.Length -ge 1e9) { '{0:N1} GB' -f ($r.File.Length / 1e9) } else { '{0:N0} MB' -f ($r.File.Length / 1e6) }
    $chips = ''
    $chips += if ($r.Highlights) { "<Border CornerRadius='7' Background='$($c.On)' Padding='7,1' Margin='0,0,6,0'><TextBlock Text='$($r.Highlights) clips' FontSize='10.5' FontWeight='SemiBold' Foreground='$($c.OnText)'/></Border>" } else { "<Border CornerRadius='7' Background='$($c.Sec)' Padding='7,1' Margin='0,0,6,0'><TextBlock Text='no clips yet' FontSize='10.5'/></Border>" }
    $chips += if ($r.Parts) { "<Border CornerRadius='7' Background='$($c.Sec)' Padding='7,1'><TextBlock Text='$($r.Parts) parts' FontSize='10.5' FontWeight='SemiBold' Foreground='$($c.Sub)'/></Border>" } elseif ($r.File.Length -gt 1e9) { "<Border CornerRadius='7' Background='$($c.Sec)' Padding='7,1'><TextBlock Text='not split' FontSize='10.5'/></Border>" } else { '' }
    $thumb = Get-RecThumb $r.File
    $pic = if (Test-Path $thumb) { "<Image Source='$([Security.SecurityElement]::Escape($thumb))' Stretch='UniformToFill'/>" } else { '' }
    $x = "<Grid xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
         "<Border Margin='0,0,12,0'>$(Get-ClipThumbXaml $c 64 36 $pic 6)</Border>" +
         "<StackPanel Grid.Column='1' Grid.ColumnSpan='2' VerticalAlignment='Center'><TextBlock Text='$([Security.SecurityElement]::Escape($when))' FontSize='13.5' FontWeight='SemiBold'/><StackPanel Orientation='Horizontal'><TextBlock Text='$([Security.SecurityElement]::Escape($size))' FontSize='11.5' Opacity='0.65' VerticalAlignment='Center'/><StackPanel Orientation='Horizontal' Margin='10,2,0,0' VerticalAlignment='Center'>$chips</StackPanel></StackPanel></StackPanel></Grid>"
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $global:ClipXaml.Parse($x); $li.Tag = $r
    return $li
}
$script:sig = ''
function Refresh-Recs([switch]$Force) {
    $recs = @(Get-Recordings)      # a list even with one recording, so the heading has its count (PowerShell 5.1 gives none for one object)
    $sig = ($recs | ForEach-Object { "$($_.File.Name)|$($_.File.Length)|$($_.Highlights)|$($_.Parts)|$(Test-Path (Get-RecThumb $_.File))" }) -join ';'
    if (-not $Force -and $sig -eq $script:sig) { return }
    $script:sig = $sig
    $list = N 'Recs'; $selName = if ($list.SelectedItem) { $list.SelectedItem.Tag.File.Name } else { $null }
    $list.Items.Clear(); foreach ($r in $recs) { [void]$list.Items.Add((New-RecItem $r)) }
    $i = 0; if ($selName) { for ($k = 0; $k -lt $list.Items.Count; $k++) { if ($list.Items[$k].Tag.File.Name -eq $selName) { $i = $k } } }
    if ($list.Items.Count) { $list.SelectedIndex = $i }
    (N 'RecHead').Text = $(if ($c.Room) { "Your recordings [$($recs.Count)]" } else { "Your recordings ($($recs.Count))" }); (N 'RecHead').ToolTip = "Recordings are read from $folder"
    $hlTotal = ($recs | Measure-Object Highlights -Sum).Sum
    $script:hlTotalN = [int]$hlTotal; try { Update-MenuCounts } catch { Add-SilentError $_ }
    $posted = @(Get-ReadyToPostClips).Count
    (N 'ClipSummary').Text = "All recordings: $([int]$hlTotal) found, $posted ready to post."
}
# The clips of a recording as a short list for the middle of Home: their titles, at most six. Read only.
function Get-RecTitlesText($r) {
    $dir = Get-RecordingClipsFolder $r.File.FullName; $f = Join-Path $dir 'clips.json'
    if (-not (Test-Path -LiteralPath $f)) { return '' }
    $rows = @(); try { $rows = @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_; return '' }
    $found = @(); $k = 0
    foreach ($row in $rows) {
        if (-not $row -or -not $row.clip -or -not (Test-Path -LiteralPath (Join-Path $dir ([string]$row.clip + '.mp4')))) { continue }
        $k++; $rank = $k; if ([string]$row.clip -match 'highlight 0?(\d+) at') { $rank = [int]$Matches[1] }
        $found += [pscustomobject]@{ Rank = $rank; Title = ([string]$row.title).Trim(); Shown = $(if ($c.Room) { Get-ClipShownName $row '' -WithTime } else { '' }) }
    }
    $out = @()
    foreach ($f2 in @($found | Sort-Object Rank | Select-Object -First 6)) {
        $title = $f2.Title; if ($c.Room -and $f2.Shown) { $title = $f2.Shown }; if (-not $title) { $title = 'No title yet' }
        if ($title.Length -gt 46) { $title = $title.Substring(0, 45).TrimEnd() + [string][char]0x2026 }
        $out += $(if ($c.Room) { $title } else { "$($f2.Rank)   $title" })
    }
    if ($found.Count -gt 6) { $out += "and $($found.Count - 6) more" }
    return ($out -join "`n")
}
# One main action for the selected recording: See Found clips once it has clips, Process stream before that. The other one waits under More.
function Set-MainAction([bool]$hasClips) {
    $main = N 'MainSlot'; $more = N 'MoreSlot'; $review = N 'ReviewButton'; $both = N 'BothButton'
    $want = if ($hasClips) { $review } else { $both }; $other = if ($hasClips) { $both } else { $review }
    if ($want.Parent -ne $main) { $want.Parent.Children.Remove($want); $main.Children.Add($want) | Out-Null }
    if ($other.Parent -ne $more) { $other.Parent.Children.Remove($other); $more.Children.Add($other) | Out-Null }
    $want.Style = $win.FindResource('Blue'); $other.Style = $win.FindResource('Pill')
}
function Update-Buttons {
    $it = (N 'Recs').SelectedItem; $has = [bool]$it
    foreach ($b in 'BothButton', 'HlButton', 'SplitButton', 'DeleteButton') { (N $b).IsEnabled = $has }
    if (-not $has) {
        (N 'OutHead').Text = 'What came out'; (N 'OutCount').Text = 'No recording'; (N 'OutSplit').Text = ''; (N 'OutTitles').Text = ''; (N 'OutCount').ToolTip = $null
        (N 'RecNote').Text = 'No recordings yet. They appear when Streamlabs finishes one.'; return
    }
    $r = $it.Tag
    Set-MainAction ([bool]$r.Highlights)
    (N 'SplitButton').IsEnabled = ($r.File.Length -gt 1e9 -and $r.Parts -eq 0)
    (N 'OutHead').Text = "From $(Get-RecWhen $r.File)"
    (N 'OutCount').Text = if ($r.Highlights) { "$($r.Highlights) clip$(if ($r.Highlights -ne 1) { 's' }) found" } else { 'No clips found yet' }
    if ($c.Forest) { try { Set-BigCount (N 'OutCount') } catch { Add-SilentError $_ } }
    elseif ($c.Room) { try { Set-BigCount (N 'OutCount') 44 } catch { Add-SilentError $_ } }      # Control room: the count is a big figure in the condensed face, its words a small label beside it
    (N 'OutCount').ToolTip = 'Finding clips again keeps the ones already found: they are set aside, not deleted.'
    (N 'OutSplit').Text = if ($r.Parts) { "Split into $($r.Parts) parts" } elseif ($r.File.Length -gt 1e9) { 'Not split yet' } else { 'Under 1 GB: no need to split' }
    (N 'OutTitles').Text = Get-RecTitlesText $r
    (N 'RecNote').Text = ''
}
function Get-JobInfo {
    return @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match ([regex]::Escape($PSScriptRoot) + '\\(Find-Highlights|Convert-Clip|After-Stream|Splitter\\ClipSplitter)\.ps1') } | ForEach-Object { [pscustomobject]@{ Name = [regex]::Match($_.CommandLine, '(Find-Highlights|Convert-Clip|After-Stream|ClipSplitter)\.ps1').Groups[1].Value; Cmd = [string]$_.CommandLine } })
}
function Get-Jobs { return @(Get-JobInfo | ForEach-Object { $_.Name }) }
# " in Sat 17 Oct" for the recording a running job names on its command line, or nothing when it names none.
function Get-JobFor($job) {
    $m = [regex]::Match([string]$job.Cmd, '\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}')
    if (-not $m.Success) { return '' }
    try { return ' in ' + [DateTime]::ParseExact($m.Value, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture).ToString('ddd d MMM') } catch { Add-SilentError $_; return '' }
}
# One log line as a sentence in his words, for the Activity list. Only what is SHOWN changes: the log file keeps every line as the app wrote it.
# Returns $null for a line that is not shown (detail only the app needs). A line no rule knows has its numbers, paths and file names taken out,
# or is left out when nothing plain is left; the technical step notes of making a clip (format, story, understand, vertical) are left out unless a rule knows them.
function ConvertTo-ActivityLine([string]$line) {
    if ($line -notmatch '^\d{4}-\d{2}-\d{2} (\d{2}):(\d{2}):\d{2}\s+(?:\[([a-z ]+)\]\s*)?(.*)$') { return $null }
    $hr = [int]$Matches[1]; $min = [string]$Matches[2]; $tag = [string]$Matches[3]; $msg = ([string]$Matches[4]).Trim()
    $when = '{0}:{1} {2}' -f $(if ($hr % 12) { $hr % 12 } else { 12 }), $min, $(if ($hr -ge 12) { 'pm' } else { 'am' })
    $layout = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; blur = 'Whole picture'; crop = 'Full screen' }
    $of = 'A clip'; if ($msg -match 'highlight 0?(\d+) at') { $of = "Clip $($Matches[1])" }
    $say = $null; $known = $true
    if ($msg -match ' -> .*?highlight 0?\d+ at [\d-]+ (\w+) \d+x\d+( v\d+)?\.mp4') {
        $lay = [string]$Matches[1]; $again = [bool]$Matches[2]
        $say = "$of made$(if ($again) { ' again' }) ($(if ($layout.ContainsKey($lay)) { $layout[$lay] } else { $lay }))"
    }
    elseif ($msg -match 'sound levelled') { $say = "${of}: sound levelled" }
    elseif ($msg -match 'sound was already at the level') { $say = "${of}: sound was already right" }
    elseif ($msg -match 'CHECK: passed all') { $say = "$of passed its checks" }
    elseif ($msg -match 'CHECK: NEEDS A LOOK') { $say = "$of needs a look" }
    elseif ($msg -match 'made again on his word, as version (\d+)') { $say = "$of made again (version $($Matches[1]))" }
    elseif ($msg -match 'This clip has no record yet') { $say = "$of was not made: it has no record yet" }
    elseif ($msg -match 'is approved, so it is not made again') { $say = "$of is approved, so it was not made again" }
    elseif ($msg -match 'FAILED finding highlights in .*?\.(mp4|mkv|mov): (.*)$') { $why = ([string]$Matches[2] -replace 'highlights?', 'clip' -replace 'moments?', 'clip').TrimEnd('.'); $say = "Finding clips failed: $why." }
    elseif ($msg -match ': highlights done$') { $say = 'Finished finding clips' }
    elseif ($msg -match 'cut (\d+) highlight clips') { $k = [int]$Matches[1]; $say = "$k clip$(if ($k -ne 1) { 's' }) cut from the recording" }
    elseif ($msg -match 'understood first: (\d+) song') { $k = [int]$Matches[1]; $say = "Listened to the whole recording first: $k song$(if ($k -ne 1) { 's' }) found" }
    elseif ($msg -match 'NOT understood first') { $say = 'Picking clips by how loud the recording is' }
    elseif ($msg -match '(\d+) moment\(s\) to make into clips.*?(\d+) candidate\(s\) held back') { $k = [int]$Matches[1]; $h = [int]$Matches[2]; $say = "$k clip$(if ($k -ne 1) { 's' }) picked$(if ($h) { ", $h held back" })" }
    elseif ($msg -match 'the clips found and made before were kept') { $say = 'Clips from before were kept, set aside' }
    elseif ($msg -match 'the run waits after Story.*?(\d+) moment\(s\) picked') { $k = [int]$Matches[1]; $say = "Waiting for you: $k clip$(if ($k -ne 1) { 's' }) picked, nothing cut yet" }
    elseif ($msg -match 'carrying on from Story: (\d+) moment') { $k = [int]$Matches[1]; $say = "Carrying on: $k clip$(if ($k -ne 1) { 's' }) to cut" }
    elseif ($msg -match 'HELD BACK at (\d+:\d+)') { $say = "A possible clip at $($Matches[1]) was held back" }
    elseif ($msg -match 'moment at (\d+:\d+): held back') { $say = "A possible clip at $($Matches[1]) was held back" }
    elseif ($msg -match 'keeping the moment at (\d+:\d+) that was held back') { $say = "A possible clip at $($Matches[1]) was kept, as you asked" }
    elseif ($msg -match 'judged by Claude') { $say = 'Claude picked the clips' }
    elseif ($tag -eq 'understand' -and $msg -match 'understood in \d+s') { $say = 'Understood the recording' }
    elseif ($tag -eq 'seats' -and $msg -match 'sent back to the (\w+) by you, with the note "([^"]*)"') { $say = "$of sent back to the $(([string]$Matches[1]).ToLower()): $($Matches[2])" }
    elseif ($tag -eq 'seats' -and $msg -match 'handed on by you from the (\w+) to the (\w+)') { $say = 'Handed on to the next step by you' }
    elseif ($msg -match '^ops: .*Sent back to the (\w+)') { $say = "$of sent back to the $(([string]$Matches[1]).ToLower()) by the app" }
    elseif ($tag -eq 'story' -and $msg -match 'shot list') { $say = "${of}: planned its shots" }
    elseif ($tag -eq 'resolve' -and $msg -match 'fitted to|brought in under the tabs') { $say = 'DaVinci Resolve brought in' }
    elseif ($tag -eq 'home' -and $msg -match 'started from home \((.*)\)') { $say = $(if ($Matches[1] -eq 'split') { 'Splitting the recording into parts' } elseif ($Matches[1] -match 'split') { 'Finding clips and splitting the recording' } else { 'Finding clips' }) + ' started' }
    elseif ($tag -eq 'stream' -and $msg -match 'finding highlights') { $say = 'Finding clips in the new recording' }
    elseif ($tag -eq 'stream' -and $msg -match ': done - (.*)$') { $say = "Done: $([string]$Matches[1] -replace 'highlights?', 'clips' -replace 'moments?', 'clips')" }
    elseif ($tag -eq 'stream' -and $msg -match ': finished \(') { $say = 'A recording finished' }
    elseif ($msg -match '^Saved last (\d+) minutes') { $say = "Saved the last $($Matches[1]) minutes of the stream" }
    elseif ($msg -match '^Stream finished: working on') { $say = 'A stream finished: working on the recording' }
    elseif ($msg -match '^Finding highlights in') { $say = 'Finding clips in the new recording' }
    elseif ($msg -match 'new clip in Highlights\\Posted') { $say = 'A new clip is ready in the Post tab' }
    elseif ($msg -match 'Words said OVER a song|candidate \d+ at|camera centred|captions transcribed|captions from|headline "|dark footage|zoom\(s\)|section\(s\) cut|WASTED ending|queued vertical conversion|understanding the recording first is switched off|the whole length of \d+ song|^ops: .*not worked by the seats') { $say = $null }
    else { $known = $false }
    if ($known) { if ($say) { return "$when  $say" }; return $null }
    # No rule knows it: the notes of the steps of making a clip are left out; anything else is shown with its numbers, paths and file names taken out.
    if ($tag -in 'format', 'story', 'understand', 'vertical', 'home', 'brand', 'socials', 'claude') { return $null }
    $t = $msg -replace '\([^)]*\)', '' -replace '^ops:\s*', '' -replace '\bOps\b', 'The app' -replace '[A-Za-z]:\\\S*', '' -replace '\S*\\\S*', '' -replace '\S+\.(mp4|mkv|mov|json|ps1|png|jpg|log|csv|txt)\b', '' -replace '\d{4}-\d{2}-\d{2}( \d{2}-\d{2}-\d{2})?', ''
    $t = $t -replace '\bhighlights\b', 'clips' -replace '\bhighlight\b', 'clip' -replace '\bmoments\b', 'clips' -replace '\bmoment\b', 'clip'
    $t = $t -replace '[-+]?\d+([.:]\d+)*[A-Za-z%]*', '' -replace '\(\s*\)', '' -replace '\s+', ' ' -replace '\s+([:;,.])', '$1' -replace '^[\s:;,.-]+', ''
    if (($t -replace '[^A-Za-z]', '').Length -lt 10) { return $null }
    return "$when  $($t.Trim())"
}
# The same sentence twice in a row (the log often writes one thing twice, like Resolve being brought in) is shown once: the first time it was said.
# Lines are "h:mm am  sentence"; only the sentence is compared, so the same thing at a later minute still counts as a repeat.
function Remove-RepeatedActivity([string[]]$lines) {
    $out = New-Object Collections.Generic.List[string]; $last = $null
    foreach ($l in @($lines)) {
        if ($null -eq $l) { continue }
        $said = ($l -replace '^\d{1,2}:\d{2} [ap]m\s+', '').Trim()
        if ($said -ceq $last) { continue }
        $last = $said; $out.Add($l)
    }
    return @($out)
}
function Refresh-Status {
    $tray = [bool](Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match ([regex]::Escape($PSScriptRoot) + '\\ClipHotkeys\.ps1') })
    $info = @(Get-JobInfo); $jobs = @($info | ForEach-Object { $_.Name })
    $find = $info | Where-Object { $_.Name -eq 'Find-Highlights' } | Select-Object -First 1; $edit = $info | Where-Object { $_.Name -eq 'Convert-Clip' } | Select-Object -First 1; $split = $info | Where-Object { $_.Name -eq 'ClipSplitter' } | Select-Object -First 1
    $work = if ($find) { 'Finding clips' + (Get-JobFor $find) } elseif ($edit) { 'Editing clips' + (Get-JobFor $edit) } elseif ($split) { 'Splitting a recording' + (Get-JobFor $split) } else { '' }
    $watch = [int]$script:unseenN; $ready = [int]$script:postN
    # One word for the window: what it is doing, else what is waiting for him, else that the background part is off, else Idle.
    $word = if ($work) { $work } elseif ($watch -gt 0) { "$watch clip$(if ($watch -ne 1) { 's' }) to watch" } elseif ($ready -gt 0) { "$ready clip$(if ($ready -ne 1) { 's' }) ready to post" } elseif (-not $tray) { 'Background off' } else { 'Idle' }
    $bg = if ($tray) { 'Running: F7 saves the last 2 minutes, F8 the last 5.' } else { 'The background part is not running, so hotkeys and automatic steps are off.' }
    $tip = "$bg $(if ($work) { "$work now." } else { 'Idle.' })"
    if ($watch -gt 0) { $tip += " $watch finished clip$(if ($watch -ne 1) { 's' }) not watched yet." }
    if ($ready -gt 0) { $tip += " $ready clip$(if ($ready -ne 1) { 's' }) waiting in the Post tab." }
    (N 'StatusLine').Text = $word; (N 'StatusLine').ToolTip = $tip
    try { (N 'StatusDot').Fill = (New-Object Windows.Media.BrushConverter).ConvertFromString($(if (@($jobs).Count) { $(if ($c.Room) { $c.Text } else { $c.Accent }) } elseif ($tray) { $c.Sub } else { $c.Faint })) } catch { Add-SilentError $_ }
    try {
        $busy = [bool](@($jobs).Count)
        if ($busy -ne $script:busyShown) {
            $script:busyShown = $busy; (N 'BusyBar').Visibility = if ($busy) { 'Visible' } else { 'Collapsed' }
            if ($busy -and -not $Preview) {
                $a = New-Object Windows.Media.Animation.DoubleAnimation (-36.0), 96.0, (New-Object Windows.Duration ([TimeSpan]::FromMilliseconds(1100)))
                $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
                (N 'BusyX').BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $a)
            } else { (N 'BusyX').BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $null) }
        }
    } catch { Add-SilentError $_ }
    $lines = @(Get-Content $LogFile -Tail 60 -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { ConvertTo-ActivityLine $_ } | Where-Object { $_ })
    $lines = @(Remove-RepeatedActivity $lines | Select-Object -Last 5)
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
    $r = $null; try { $r = Get-Content $res -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $res -Force -ErrorAction SilentlyContinue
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
         elseif ($script:cli.LoggedIn) { 'Connected with your Claude login.' }
         elseif (-not $script:cli.Installed) { 'Claude is not installed here. Use an API key.' }
         else { 'Not connected. Clips are picked by loudness and speech.' }
    (N 'KeyStatus').Text = if ($extra) { $extra } else { $t }
    if (-not (Test-KeySaved) -and -not $script:cli.LoggedIn) { Show-HomeTab 'ai' }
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
(N 'KeyWhy').Add_MouseLeftButtonUp({ (N 'KeyNote').Visibility = if ((N 'KeyNote').Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' } })
(N 'ConnectButton').Add_Click({
    $exe = Get-ClaudeCli; if (-not $exe) { Show-KeyStatus 'The Claude tool was not found on this PC.'; return }
    # A visible window, so you can see the sign-in. It clears this app's own Claude settings first so the tool signs in for itself.
    $cmd = "Get-ChildItem env: | Where-Object { `$_.Name -match '^(CLAUDE|ANTHROPIC)' } | ForEach-Object { Remove-Item ('env:' + `$_.Name) }; Write-Host 'Signing the Claude tool in to your Claude account.'; Write-Host 'A browser page will open. Sign in there and approve. Then come back here.'; Write-Host ''; & '$exe' auth login --claudeai; Write-Host ''; Write-Host 'You can close this window.'; Start-Sleep -Seconds 6"
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`""
    $script:connecting = (Get-Date).AddMinutes(10)
    Write-Log 'Claude login: sign-in window opened'
    Show-KeyStatus 'Finish signing in, in the browser.'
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
    if ($k -notmatch '^sk-ant-') { Show-KeyStatus 'That does not look like a key (sk-ant-).'; return }
    $r = Save-HomeKey $k; if (-not $r.ok) { Show-KeyStatus ([string]$r.said); return }      # Home-Model.ps1 -> Platform.ps1 Save-AiKey: the user side and this process, as before (R16 fault 4, M20)
    (N 'KeyBox').Clear(); Write-Log 'API key saved'
    Show-KeyStatus 'Saved. Press Test to check it works.'; (N 'KeyRemove').IsEnabled = $true
})
(N 'KeyTest').Add_Click({
    $k = ([string](N 'KeyBox').Password).Trim()
    if (-not $k) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User'); if (-not $k) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine') } }
    if (-not $k) { Show-KeyStatus 'No key to test. Paste one first.'; return }
    Show-KeyStatus 'Testing...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    Show-KeyStatus (Test-Key $k)
})
(N 'KeyRemove').Add_Click({
    $r = Remove-HomeKey; if (-not $r.ok) { Show-KeyStatus ([string]$r.said); return }      # Home-Model.ps1 -> Platform.ps1 Remove-AiKey, which removes with [NullString]::Value (supersedes join 3's line here; R16 fault 4, M20)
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
    try { $fs = [IO.File]::Open($file.FullName, 'Open', 'ReadWrite', 'None'); $fs.Close() } catch { return 'It is in use right now.' }
    $base = [regex]::Escape($file.BaseName)
    $job = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match [regex]::Escape($PSScriptRoot) -and $_.CommandLine -match $base } | Select-Object -First 1
    if ($job) { return 'Clip Studio is still working on it.' }
    return $null
}
(N 'DeleteButton').Add_Click({
    $it = (N 'Recs').SelectedItem; if (-not $it) { return }
    $f = $it.Tag.File; $name = $f.Name; $said = "the recording from $(Get-RecWhen $f)"
    if ($script:delArmed -ne $name) {
        $busy = Test-RecordingBusy $f
        if ($busy) { (N 'RecNote').Text = "Not deleted. $busy"; return }
        $size = if ($f.Length -ge 1e9) { '{0:N1} GB' -f ($f.Length / 1e9) } else { '{0:N0} MB' -f ($f.Length / 1e6) }
        $script:delArmed = $name; $script:delUntil = (Get-Date).AddSeconds(8)
        (N 'DeleteButton').Content = 'Click again to delete'
        (N 'RecNote').Text = "Delete this recording ($size)? It goes to the Recycle Bin."
        return
    }
    Reset-Delete
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic
        # Windows asks by itself if the file is too big for the Recycle Bin; answering No there keeps the file.
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f.FullName, 'AllDialogs', 'SendToRecycleBin', 'DoNothing')
    } catch { Write-Log "delete ${name}: $($_.Exception.Message)" }
    if (Test-Path -LiteralPath $f.FullName) { (N 'RecNote').Text = 'Not deleted: it is still there.'; return }
    Write-Log "$name moved to the Recycle Bin from home"
    Refresh-Recs -Force; Update-Buttons
    (N 'RecNote').Text = 'Deleted. It is in the Recycle Bin.'
})
# ---------- pages: Review and Settings load inside this window ----------
$script:pages = @{ home = (N 'HomePage') }; $script:mods = @{}; $script:curPage = 'home'
$pageFiles = @{ preview = 'Preview-Monitor.ps1'; records = 'Library-Page.ps1'; resolve = 'Resolve-Tab.ps1'; review = 'Clip-Review.ps1'; settings = 'Clip-Settings.glass.ps1'; library = 'Clip-Library.ps1'; socials = 'Clip-Socials.ps1'; editor = 'Clip-Editor.ps1'; post = 'Post-Queue.ps1'; brand = 'Clip-Brand.ps1'; ai = 'Clip-Ai.ps1'; stages = 'Clip-Stages.ps1'; seats = 'Clip-Seats.ps1' }
$navNames = 'NavPreview', 'NavHome', 'NavReview', 'NavStages', 'NavRecords', 'NavPost', 'NavBrand', 'NavSocials', 'NavResolve', 'NavSettings'
# The menu's counts in brackets (shown by the open menu): Found clips, Library (finished clips not watched yet) and Post. Nothing shows for a count of none.
function Update-MenuCounts {
    foreach ($p in @(@('CountPreview', $script:unseenN), @('CountReview', $script:hlTotalN), @('CountRecords', $script:unseenN), @('CountPost', $script:postN))) {
        $tb = N $p[0]; if ($tb) { $tb.Text = $(if ([int]$p[1] -gt 0) { "[$([int]$p[1])]" } else { '' }) }
    }
}
# What a button of the menu says on hover: its page name first (the only thing a folded menu shows), then what it did say.
function Set-MenuTip($b) {
    $name = [Windows.Automation.AutomationProperties]::GetName($b); $t = [string]$b.ToolTip
    if (-not $t) { $b.ToolTip = $name } elseif (-not $t.StartsWith($name + ': ')) { $b.ToolTip = "${name}: $t" }
}
function Update-MenuTips { foreach ($n in $navNames) { Set-MenuTip (N $n) } }
# A quiet grey dot on the Library tab while finished clips have not been watched yet.
function Update-LibraryDot {
    $n = 0; try { $n = Get-UnseenMadeCount } catch { Add-SilentError $_ }
    $script:unseenN = $n
    (N 'LibraryDot').Visibility = if ($n -gt 0) { 'Visible' } else { 'Collapsed' }
    (N 'NavRecords').ToolTip = if ($n -gt 0) { "$n finished clip$(if ($n -ne 1) { 's' }) in the Library you have not watched yet." } else { 'Every clip at every stage, and the finished ones to watch. Every finished clip has been watched.' }
    Update-MenuCounts; Update-MenuTips
}
# The Library is one tab with two views: All clips (page key 'records') and Finished (page key 'library').
# Which one he was last on is kept in a small note in the temp folder (never in settings.json).
function Get-LibraryView {
    $v = 'records'; try { $f = Join-Path $env:TEMP 'clipstudio-libview.txt'; if (Test-Path -LiteralPath $f) { $t = ([IO.File]::ReadAllText($f)).Trim().ToLower(); if ($t -eq 'library') { $v = 'library' } } } catch { Add-SilentError $_ }
    return $v
}
function Set-LibraryView([string]$view) {
    if ($Preview -or $view -notin 'records', 'library') { return }
    try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-libview.txt'), $view) } catch { Add-SilentError $_ }
}
function Update-PostDot {
    $n = 0
    try { $n = @(Get-ReadyToPostClips).Count } catch { Add-SilentError $_ }
    $script:postN = $n
    (N 'PostDot').Visibility = if ($n -gt 0) { 'Visible' } else { 'Collapsed' }
    (N 'NavPost').ToolTip = if ($n -gt 0) { "$n clip$(if ($n -ne 1) { 's' }) waiting to post." } else { 'Nothing waiting to post. Clips you mark Ready to post show up here.' }
    Update-MenuCounts; Update-MenuTips
}
function Load-Page([string]$name) {
    # Each page runs in its own module, so its buttons keep working after loading and the pages cannot trip over each other.
    $path = Join-Path $PSScriptRoot $pageFiles[$name]
    $m = New-Module -Name "ClipStudio_$name" -ArgumentList $path -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
    $content = & $m { $script:PageContent }
    if (-not $content) { throw "the $name page did not load" }
    $content.HorizontalAlignment = $(if ($c.Room) { 'Left' } else { 'Center' }); $content.VerticalAlignment = 'Top'; $content.Visibility = 'Collapsed'
    [void](N 'Host').Children.Add($content)
    $script:mods[$name] = $m; $script:pages[$name] = $content
}
function Show-Page([string]$name) {
    $before = $script:curPage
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
    $inLib = ($name -in 'records', 'library')
    foreach ($n in $navNames) { (N $n).IsChecked = ((N $n).Tag -eq $name -or ($name -eq 'seats' -and (N $n).Tag -eq 'settings') -or ($inLib -and (N $n).Tag -eq 'records')) }      # Seats is a part of Settings; both Library views light the Library tab
    (N 'LibSwitch').Visibility = if ($inLib) { 'Visible' } else { 'Collapsed' }
    if ($inLib) { (N 'LibAll').IsChecked = ($name -eq 'records'); (N 'LibFinished').IsChecked = ($name -eq 'library'); Set-LibraryView $name }
    if ($script:mods.ContainsKey($name)) { try { & $script:mods[$name] { Enter-Page } } catch { Write-Log "page $name : $($_.Exception.Message)" } }
    if ($name -eq 'home') { Refresh-Recs -Force; Update-Buttons; try { Show-Seats } catch { Add-SilentError $_ } }
    if ($c.Forest) { try { Set-ForestTabs; Set-ForestCase $win.Content; Update-ForestChrome $name } catch { Write-Log "forest look: $($_.Exception.Message)" } }
    elseif ($c.Room) { try { Set-ForestCase $win.Content; Set-RoomLook $name; Set-MenuReach; Move-MenuMark } catch { Write-Log "control room look: $($_.Exception.Message)" } }
}
# CONTROL ROOM only: puts the sliding mark on the menu row of the page now shown (no row checked: hidden). It slides only in a live window; before the window is laid out, or with -Still,
# it is placed with no motion. A change of size (fold, open, resize) re-places it, glued to its row, only when its row has really moved.
function Move-MenuMark([switch]$Still) {
    if (-not $c.Room) { return }
    $mk = N 'MenuMark'; if (-not $mk) { return }
    $row = $null; foreach ($n in $navNames) { $b = N $n; if ($b.IsChecked) { $row = $b; break } }
    [void](Set-MenuMark $mk $row $mk.Parent ($win.IsLoaded -and -not $Still))
}
# CONTROL ROOM only: the page-level pass (Theme.ps1 Set-RoomPage) on the page just shown, and Home's own page.
function Set-RoomLook([string]$name) {
    if (-not $c.Room) { return }
    $p = $null; if ($script:pages.ContainsKey($name)) { $p = $script:pages[$name] } elseif ($name -eq 'home') { $p = N 'HomePage' }
    if ($p) { [void](Set-RoomPage $p $c) }
}
# CONTROL ROOM only: with the menu open on the Preview page it stops above the timeline, so no part of the timeline (time 0, the first block) lies under it. Everywhere else, and folded, it is as tall as the window.
function Set-MenuReach {
    if (-not $c.Room) { return }
    $m = N 'SideMenu'
    if ($script:menuOpen -and $script:curPage -eq 'preview' -and $script:pages.ContainsKey('preview')) {
        try {
            $rootG = $win.Content
            if ($win.IsLoaded) { $win.UpdateLayout() } else { $rootG.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $rootG.DesiredSize; $rootG.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $rootG.UpdateLayout() }
            $tl = [Windows.LogicalTreeHelper]::FindLogicalNode($script:pages['preview'], 'PvTimeline')
            if ($tl) {
                $y = $tl.TransformToAncestor($rootG).Transform([Windows.Point]::new(0, 0)).Y - 1      # the hairline above the timeline is its first pixel row
                $m.VerticalAlignment = 'Top'; $m.Height = [Math]::Max(120, $y - 14 - 1)
                return
            }
        } catch { Add-SilentError $_ }
    }
    $m.ClearValue([Windows.FrameworkElement]::HeightProperty); $m.VerticalAlignment = 'Stretch'
}
# ---------- FOREST only: nothing here runs for any other look ----------
# A count is shown as a big number with a small label beside it: "6 clips found" becomes a large 6 and CLIPS FOUND. The control and its name are the same; only its runs change.
function Set-BigCount($tb, [double]$size = 52) {
    $t = [string]$tb.Text
    if ($t -notmatch '^(\d+)\s+(.+)$') { return }
    $n = $Matches[1]; $label = $(if ($c.Room) { $Matches[2] } else { $Matches[2].ToUpper() })      # Control room: the label in sentence case (W1; the AI-tells audit, ruling 1)
    $tb.Inlines.Clear()
    $r1 = New-Object Windows.Documents.Run $n; $r1.FontSize = $size; $r1.FontWeight = 'Bold'; $r1.FontFamily = (New-Object Windows.Media.FontFamily $c.FontDisplay)
    $r2 = New-Object Windows.Documents.Run ('  ' + $label); $r2.FontSize = 11; $r2.FontWeight = 'Normal'; $r2.FontFamily = (New-Object Windows.Media.FontFamily $c.FontMono)
    $r2.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString($c.Sub)
    [void]$tb.Inlines.Add($r1); [void]$tb.Inlines.Add($r2)
}
# The menu's page names in capitals and the monospace face (FOUND CLIPS). The counts in brackets are the menu's own, the same in every look (Update-MenuCounts).
function Set-ForestTabs {
    foreach ($n in $navNames) {
        $b = N $n; if (-not $b) { continue }
        $tb = $null; $stack = New-Object Collections.Stack; $stack.Push($b)
        while ($stack.Count -and -not $tb) {
            $o = $stack.Pop()
            if ($o -is [Windows.Controls.TextBlock] -and [string]$o.Tag -eq 'lbl') { $tb = $o; break }
            if ($o -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($o)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } }
        }
        if (-not $tb) { continue }
        $base = $script:forestTabWords[$n]; if (-not $base) { $base = [string]$tb.Text; $script:forestTabWords[$n] = $base }
        $word = $base.ToUpper()
        if ($tb.Text -cne $word) { $tb.Text = $word }
    }
}
$script:forestTabWords = @{}; $script:forestSeen = New-Object 'System.Collections.Generic.HashSet[object]'
# Small text (12 px and under) is set in capitals, as the labels and helper text of this look are, and so is the text of a button. A text written later by a page is
# set in capitals too (a change of its text is watched). Page titles and the big counts are made bolder. Clip pictures, covers and the Brand and Editor pages are left as they are.
# CONTROL ROOM (W1, 11-28; the AI-tells audit, ruling 1, W-0617/W-0618): small text is NOT set in capitals and keeps its own face, so labels and record notes
# read in sentence case. Kept, as the audit names them: button words in capitals, and a small text that is only a number, a time or a size in the mono face
# (figures line up). The red PREVIEW tally is written in capitals in its own page. Forest is unchanged.
function Test-RoomFigureText([string]$t) { return [bool]($t -and $t.Trim() -match '^[\[\(]?[\d][\d\s:.,/%x+-]*[\]\)]?(\s?(s|ms|GB|MB|KB|MB/s|fps|dB|LUFS|%))?$') }
function Set-ForestCase($root) {
    if (-not ($c.Forest -or $c.Room) -or -not $root) { return }
    $round = $win.TryFindResource('Round'); $link = $win.TryFindResource('Link')
    $upper = [EventHandler]{ param($s, $e) try { $t = [string]$s.Text; if ($t -and $t -cne $t.ToUpper()) { $s.Text = $t.ToUpper() } } catch { Add-SilentError $_ } }
    $upperB = [EventHandler]{ param($s, $e) try { $t = $s.Content; if ($t -is [string] -and $t -and $t -cne $t.ToUpper()) { $s.Content = $t.ToUpper() } } catch { Add-SilentError $_ } }
    $dpT = [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.Controls.TextBlock]::TextProperty, [Windows.Controls.TextBlock])
    $dpC = [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.Controls.ContentControl]::ContentProperty, [Windows.Controls.ContentControl])
    $stack = New-Object Collections.Stack; $stack.Push($root)
    while ($stack.Count) {
        $o = $stack.Pop()
        if ($o -is [Windows.Controls.TextBlock]) {
            if ($script:forestSeen.Add($o) -and $o.Inlines.Count -le 1 -and $o.Name -ne 'OutCount' -and [string]$o.Text) {
                if ($o.FontSize -le 12.5 -and $c.Room) { if ((Test-RoomFigureText ([string]$o.Text)) -and $o.FontFamily.Source -notmatch 'Segoe Fluent|MDL2|JetBrains|Consolas|Cascadia') { $o.FontFamily = (New-Object Windows.Media.FontFamily $c.FontMono) } }
                elseif ($o.FontSize -le 12.5) { $o.Text = ([string]$o.Text).ToUpper(); $dpT.AddValueChanged($o, $upper) }
                elseif ($o.FontSize -ge 22 -and $o.FontSize -le 32 -and $o.FontFamily.Source -notmatch 'Segoe Fluent|MDL2') { $o.FontWeight = 'Bold' }
            }
        } elseif ($o -is [Windows.Controls.Button] -and $o.Content -is [string] -and $o.Style -ne $round -and $o.Style -ne $link) {
            if ($script:forestSeen.Add($o)) { $o.Content = ([string]$o.Content).ToUpper(); $dpC.AddValueChanged($o, $upperB) }
        }
        if ($o -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($o)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } }
    }
}
# The glow stands behind the main thing on the page (the player where there is one), and the hairlines run between the header, the page and the foot, with a plus where two cross.
function Update-ForestChrome([string]$name) {
    if (-not $c.Forest) { return }
    $rootG = $win.Content; $glow = N 'ForestGlow'; $lines = N 'ForestLines'; $host1 = N 'HostScroll'; $hdr = N 'HeaderRow'
    if (-not $glow -or -not $lines -or -not $host1 -or -not $hdr) { return }
    if ($win.IsLoaded) { $win.UpdateLayout() }
    else { $rootG.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $rootG.DesiredSize; $rootG.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $rootG.UpdateLayout() }      # a picture is drawn without the window ever being shown
    $target = $null
    try { if ($script:pages.ContainsKey($name)) { $target = [Windows.LogicalTreeHelper]::FindLogicalNode($script:pages[$name], 'Media'); if ($target -and $target.Parent) { $target = $target.Parent } } } catch { Add-SilentError $_ }
    if (-not $target -and $name -eq 'home') { $target = (N 'OutCount').Parent }
    if (-not $target) { $target = $host1 }
    $tp = $target.TransformToAncestor($rootG).Transform([Windows.Point]::new(0, 0)); $tw = [double]$target.ActualWidth; $th = [double]$target.ActualHeight
    if ($env:CLIPSTUDIO_DEBUG_FOREST) { Write-Log "forest chrome $name target=$($target.GetType().Name) $($target.Name) at $([int]$tp.X),$([int]$tp.Y) size $([int]$tw)x$([int]$th)" }
    if ($target -eq $host1) { $th = [Math]::Min($th, 560) }
    $glow.Width = [Math]::Max(520, $tw * 2.0); $glow.Height = [Math]::Max(420, $th * 1.5)
    [Windows.Controls.Canvas]::SetLeft($glow, $tp.X + $tw / 2 - $glow.Width / 2); [Windows.Controls.Canvas]::SetTop($glow, $tp.Y + $th / 2 - $glow.Height / 2)
    # the hairlines
    $lines.Children.Clear()
    $W = [double]$rootG.ActualWidth; $H = [double]$rootG.ActualHeight
    $hp = $hdr.TransformToAncestor($rootG).Transform([Windows.Point]::new(0, 0)); $y1 = [Math]::Round($hp.Y + $hdr.ActualHeight + 8)
    $hostP = $host1.TransformToAncestor($rootG).Transform([Windows.Point]::new(0, 0)); $y2 = [Math]::Round($hostP.Y + $host1.ActualHeight + 11)
    $left = [Math]::Round(82 + ($W - 108 - 1340) / 2 - 13); $right = $left + 1340 + 26
    $xs = @($left, $right)
    if ($name -eq 'home') { $xs += @(($left + 13 + 389), ($left + 13 + 1340 - 429)) }
    $brush = (New-Object Windows.Media.BrushConverter).ConvertFromString('#38FFFFFF'); $plus = (New-Object Windows.Media.BrushConverter).ConvertFromString('#B3FFFFFF')
    function Add-Rule($x, $y, $w, $h, $b) { $r = New-Object Windows.Shapes.Rectangle; $r.Width = $w; $r.Height = $h; $r.Fill = $b; [Windows.Controls.Canvas]::SetLeft($r, $x); [Windows.Controls.Canvas]::SetTop($r, $y); [void]$lines.Children.Add($r) }
    foreach ($y in @($y1, $y2)) { Add-Rule 0 $y $W 1 $brush }
    foreach ($x in $xs) { $top = $(if ($x -in @($left, $right)) { 0 } else { $y1 }); $bot = $(if ($x -in @($left, $right)) { $H } else { $y2 }); Add-Rule $x $top 1 ($bot - $top) $brush }
    foreach ($y in @($y1, $y2)) { foreach ($x in $xs) { Add-Rule ($x - 5) $y 11 1 $plus; Add-Rule $x ($y - 5) 1 11 $plus } }
}
foreach ($n in $navNames) { (N $n).Add_Click({ param($src, $e) $t = [string]$src.Tag; if ($t -eq 'records') { $t = Get-LibraryView }; Show-Page $t }) }
# The menu's one button: folds it or opens it (200 ms, ease in and out) and remembers which way he left it, beside his look in settings.json. A picture saves nothing.
$script:menuOpen = $menuOpen
(N 'FrostBrush').Visual = (N 'Content')
function Set-MenuToggleText { (N 'MenuToggle').ToolTip = $(if ($script:menuOpen) { 'Fold the menu' } else { 'Open the menu' }) }
function Switch-Menu {
    $script:menuOpen = -not $script:menuOpen
    if (-not $Preview) { try { [void](Save-MenuFold $(if ($script:menuOpen) { 'open' } else { 'folded' })) } catch { Add-SilentError $_ } }
    Set-MenuToggleText; Set-MenuReach
    [void](Start-MenuFold (N 'SideMenu') (N 'MenuFrost') (N 'Content') $script:menuOpen $null)
}
(N 'MenuToggle').Add_Click({ Switch-Menu }); Set-MenuToggleText
if ($c.Room) { try { $mmGrid = (N 'MenuMark').Parent; $mmGrid.Add_SizeChanged({ Move-MenuMark -Still }); $mmGrid.Children[$mmGrid.Children.Count - 1].Add_SizeChanged({ Move-MenuMark -Still }) } catch { Add-SilentError $_ } }      # Control room: the mark stays glued to its row when the menu folds or opens and when the window is resized
foreach ($n in 'LibAll', 'LibFinished') { (N $n).Add_Click({ param($src, $e) Show-Page ([string]$src.Tag) }) }
(N 'ReviewButton').Add_Click({ Show-Page 'review' })
(N 'SeatsButton').Add_Click({ Show-Page 'ai' })
function Show-Seats {
    $s = $null; try { $s = Get-AiSeats } catch { Add-SilentError $_ }
    (N 'SeatSummary').Text = if ($s) { "Pilot: $($s.pilot.name). Co-pilot: $(if ($s.copilot) { "$($s.copilot.name), $(if ($s.role -eq 'check') { 'checking the pilot' } else { 'as backup' })" } else { 'nobody' })." } else { 'Pilot: Claude. Co-pilot: nobody.' }
}
(N 'MadeButton').Add_Click({ Show-Page 'library' })
(N 'SettingsButton').Add_Click({ Show-Page 'settings' })
(N 'MinButton').Add_Click({ $win.WindowState = 'Minimized' })
(N 'GalleryButton').Add_Click({ [void](Run-Hidden 'New-Gallery.ps1' '-Open') })
# True while After-Stream.ps1 is working on this recording: it holds THE LOCK ClipStudioAfterStream-<recording> (one per recording) until it ends.
# Platform.ps1 Test-ClipFileLockHeld asks the door's lock file and, on Windows, the named mutex (so an older copy's run is seen too).
function Test-RecordingWorking($file) {
    try { return [bool](Test-ClipFileLockHeld ('ClipStudioAfterStream-' + ($file.BaseName -replace '[^\w]', '_'))) } catch { Add-SilentError $_ }
    return $false
}
function Start-ForSelected([string]$do, [string]$what) {
    $it = (N 'Recs').SelectedItem; if (-not $it) { return }
    if (Test-RecordingWorking $it.Tag.File) { (N 'RecNote').Text = 'Already working on this recording.'; return }
    (N 'RecNote').Text = 'Starting...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    [void](Run-Hidden 'After-Stream.ps1' "-Path `"$($it.Tag.File.FullName)`" -Do $do")
    Write-Log "$($it.Tag.File.Name): started from home ($do)"
    (N 'RecNote').Text = "$what started. Progress shows at the top."
}
(N 'BothButton').Add_Click({ $it = (N 'Recs').SelectedItem; if ($it) { Start-ForSelected $(if ($it.Tag.File.Length -gt 1e9 -and $it.Tag.Parts -eq 0) { 'highlights,split' } else { 'highlights' }) 'Processing' } })
(N 'HlButton').Add_Click({ Start-ForSelected 'highlights' 'Finding clips' })
(N 'SplitButton').Add_Click({ Start-ForSelected 'split' 'Splitting' })
(N 'CloseButton').Add_Click({ $win.Close() })

# ---------- getting better: your rules, ideas for the app, and Claude's review ----------
$script:appReview = $null
function Show-Learning([string]$extra = '') {
    $rules = 0; $ideas = 0; try { $rules = @(Get-HouseRules).Count; $ideas = @(Get-AppIdeas).Count } catch { Add-SilentError $_ }
    $rev = Join-Path $script:FeedbackDir 'app-review.md'
    $last = if (Test-Path $rev) { 'Last review: ' + (Get-Item $rev).LastWriteTime.ToString('ddd d MMM, h:mm tt') + '.' } else { 'No review yet.' }
    (N 'LearnText').Text = if ($extra) { $extra } else { "$rules rule$(if ($rules -ne 1) { 's' }), $ideas idea$(if ($ideas -ne 1) { 's' }). $last" }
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
    Show-Learning 'Claude is reviewing the app. A few minutes.'
})
$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({
    if ($script:updating -and $script:updating.Proc.HasExited) {
        $u = $null; try { $u = Get-Content $script:updating.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; Remove-Item $script:updating.Result -Force -ErrorAction SilentlyContinue; $script:updating = $null
        (N 'UpdateButton').IsEnabled = $true; (N 'UpdateButton').Content = if ($u -and $u.available -and -not $u.applied) { 'Install update' } else { 'Check for updates' }
        (N 'UpdateButton').Style = $win.FindResource($(if ($u -and $u.available -and -not $u.applied) { 'Blue' } else { 'Pill' }))
        Show-Learning $(if ($u) { [string]$u.message } else { 'The update check did not finish. Try again.' })
    }
    if ($script:curPage -eq 'home') { try { Step-Thumbs } catch { Add-SilentError $_ }; Refresh-Recs }; try { Update-PostDot } catch { Add-SilentError $_ }; try { Update-LibraryDot } catch { Add-SilentError $_ }; Refresh-Status
    if ($c.Forest) { try { Set-ForestTabs; Set-ForestCase $win.Content } catch { Add-SilentError $_ } }
    elseif ($c.Room) { try { Set-ForestCase $win.Content; Set-RoomLook $script:curPage } catch { Add-SilentError $_ } }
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
# The theme is read once, when the window is built (every page's colours are written into its XAML), so a new look needs a new window. This opens one in the same place and closes this one:
# the new process waits (-AfterPid) until this one has ended, so the one-window lock is free and there are never two windows. If it cannot be started, this window stays.
function Restart-ClipStudio([string]$ToPage) {
    if (-not $ToPage) { $ToPage = 'home' }
    try { [void](Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Page $ToPage -SkipSkinPick -AfterPid $PID") }
    catch { Add-SilentError $_; return }
    $win.Close()
}
# A second launch (tray menu, "Review Clips" after a stream) leaves a note; come forward and show that page.
$navTimer = New-Object Windows.Threading.DispatcherTimer; $navTimer.Interval = [TimeSpan]::FromMilliseconds(600)
$navTimer.Add_Tick({
    if (-not (Test-Path $navFile)) { return }
    $want = 'home'; try { $want = ([IO.File]::ReadAllText($navFile)).Trim().ToLower() } catch { Add-SilentError $_ }
    Remove-Item $navFile -Force -ErrorAction SilentlyContinue
    # Settings > Look > "Use this look (restarts Clip Studio)": the look is already saved; open a fresh window in it, on the same page.
    if ($want -eq 'restart-look') { Restart-ClipStudio $script:curPage; return }
    # A finished make asks for the Library on Finished: follow it only while he is still on the page that made it (Found clips, or the editor); anywhere else he stays and the Library dot says so.
    if ($want -eq 'library' -and $script:curPage -notin 'review', 'editor') { try { Update-LibraryDot } catch { Add-SilentError $_ }; return }
    if ($win.WindowState -eq 'Minimized') { $win.WindowState = 'Normal' }
    $win.Topmost = $true; $win.Activate() | Out-Null; $win.Topmost = $false
    if ($want -and ($want -ne $script:curPage -or $want -eq 'library')) { Show-Page $want }
})
$win.Add_Closed({
    $timer.Stop(); $navTimer.Stop()
    foreach ($k in @($script:mods.Keys)) { try { & $script:mods[$k] { Close-Page } } catch { Add-SilentError $_ } }
    try { $script:homeMutex.ReleaseMutex() } catch { Add-SilentError $_ }
})

Refresh-Recs -Force; Update-Buttons; try { Update-PostDot } catch { Add-SilentError $_ }; try { Update-LibraryDot } catch { Add-SilentError $_ }; Refresh-Status
if (-not $Page) { $Page = 'home'; try { $Page = Get-OpeningPage @(Get-MadeClipFiles).Count } catch { Add-SilentError $_ } }      # Preview when there is a finished clip to preview, else Recordings
try { Initialize-Feedback } catch { Add-SilentError $_ }; Show-Learning
try { $script:cli = Get-ClaudeCliStatus } catch { Add-SilentError $_ }
Show-KeyStatus; try { Show-Seats } catch { Add-SilentError $_ }

# For the pictures only (CLIPSTUDIO_COUNT_ACCENT = a file to write): how many things on the page carry each of the look's strong colours, counted from what is drawn.
# A thing is a control (or a stand-alone shape) with at least one visible part painted exactly in that colour; the parts of one control count once.
function Write-AccentCount($root, [string]$file) {
    $want = [ordered]@{}; foreach ($k in 'Main', 'Accent', 'On', 'Focus') { $want[$k] = ([string]$c[$k]).Substring(3).ToUpper() }
    $found = @{}; foreach ($k in $want.Keys) { $found[$k] = @{} }
    $vt = [Windows.Media.VisualTreeHelper]
    $stack = New-Object Collections.Stack; $stack.Push($root)
    while ($stack.Count) {
        $v = $stack.Pop()
        for ($i = 0; $i -lt $vt::GetChildrenCount($v); $i++) { $stack.Push($vt::GetChild($v, $i)) }
        if ($v -isnot [Windows.FrameworkElement] -or $v.ActualWidth -lt 1 -or $v.ActualHeight -lt 1) { continue }
        $shown = $true; $p = $v; $owner = $null
        while ($p) { if ($p -is [Windows.UIElement] -and ($p.Visibility -ne 'Visible' -or $p.Opacity -lt 0.3)) { $shown = $false; break }; if ($p -is [Windows.FrameworkElement] -and $p.Name -in 'StatusDot', 'BusyBar') { $shown = $false; break }; if (-not $owner -and $p -is [Windows.Controls.Control]) { $owner = $p }; $p = $vt::GetParent($p) }
        if (-not $shown) { continue }
        if (-not $owner) { $owner = $v }
        $bs = @(); if ($v -is [Windows.Controls.Border]) { $bs = @($v.Background, $v.BorderBrush) } elseif ($v -is [Windows.Shapes.Shape]) { $bs = @($v.Fill, $v.Stroke) } elseif ($v -is [Windows.Controls.TextBlock]) { $bs = @($v.Foreground) }
        if ($v -is [Windows.Controls.Control] -and $v.Background) { $bs += $v.Background }       # a button painted by its own Background (the Save button is a gradient of one colour)
        foreach ($b in $bs) {
            if ($b -is [Windows.Media.GradientBrush] -and $b.GradientStops.Count) { $b = New-Object Windows.Media.SolidColorBrush $b.GradientStops[0].Color }
            if ($b -isnot [Windows.Media.SolidColorBrush] -or $b.Color.A -lt 0x80) { continue }
            $hex = ('{0:X2}{1:X2}{2:X2}' -f $b.Color.R, $b.Color.G, $b.Color.B)
            foreach ($k in $want.Keys) { if ($hex -eq $want[$k]) { $pt = $owner.TransformToAncestor($root).Transform([Windows.Point]::new(0, 0)); $found[$k]["$($owner.GetType().Name) $($owner.Name) $(if (-not $owner.Name -and $owner -is [Windows.FrameworkElement]) { "$([int]$owner.ActualWidth)x$([int]$owner.ActualHeight)" }) @$([int]$pt.X),$([int]$pt.Y)"] = $true } }
        }
    }
    $out = @("look $($c.Skin) page $Page"); foreach ($k in $want.Keys) { $out += "$k #$($want[$k]) : $($found[$k].Count)"; foreach ($n in ($found[$k].Keys | Sort-Object)) { $out += "    $n" } }
    [IO.File]::WriteAllLines($file, $out)
}

# For the pictures only (CLIPSTUDIO_SCAN_TEXT = a file to write): every visible piece of text that is cut off (trimmed with "...", wrapped taller than its box), that runs past its own box,
# that its slot is too small for, and every pair of texts that sit on top of each other. A list for a person to read: some of it is on purpose (a long clip title is trimmed to two lines).
function Write-TextScan($root, [string]$file) {
    $vt = [Windows.Media.VisualTreeHelper]; $items = New-Object Collections.ArrayList; $out = New-Object Collections.ArrayList
    $stack = New-Object Collections.Stack; $stack.Push($root)
    while ($stack.Count) {
        $v = $stack.Pop()
        for ($i = 0; $i -lt $vt::GetChildrenCount($v); $i++) { $stack.Push($vt::GetChild($v, $i)) }
        if ($v -isnot [Windows.Controls.TextBlock] -or $v.ActualWidth -lt 2 -or $v.ActualHeight -lt 2 -or -not ([string]$v.Text).Trim() -or [string]$v.Text -match '^[\uE000-\uF8FF\s]+$') { continue }
        $shown = $true; $p = $v; while ($p) { if ($p -is [Windows.UIElement] -and ($p.Visibility -ne 'Visible' -or $p.Opacity -lt 0.3)) { $shown = $false; break }; $p = $vt::GetParent($p) }
        if (-not $shown) { continue }
        $tf = New-Object Windows.Media.Typeface($v.FontFamily, $v.FontStyle, $v.FontWeight, $v.FontStretch)
        $ft = New-Object Windows.Media.FormattedText([string]$v.Text, [Globalization.CultureInfo]::CurrentUICulture, [Windows.FlowDirection]::LeftToRight, $tf, $v.FontSize, [Windows.Media.Brushes]::Black, 1.0)
        $pt = $v.TransformToAncestor($root).Transform([Windows.Point]::new(0, 0)); $kind = ''
        if ($v.TextWrapping -eq 'NoWrap') {
            if ($ft.WidthIncludingTrailingWhitespace -gt $v.ActualWidth + 1) { $kind = $(if ([string]$v.TextTrimming -ne 'None') { 'TRIMMED' } else { 'RUNS PAST ITS BOX' }) }
        } else {
            $ft.MaxTextWidth = [Math]::Max(1, $v.ActualWidth); if ($v.LineHeight -gt 0 -and -not [double]::IsNaN($v.LineHeight)) { $ft.LineHeight = $v.LineHeight }
            if ($ft.Height -gt $v.ActualHeight + 4) { $kind = $(if ([string]$v.TextTrimming -ne 'None') { 'TRIMMED (wrapped)' } else { 'WRAPPED TEXT CUT' }) }
        }
        # cut by a slot: the text's own box was too small for it (layout clip on itself), or an ancestor clips and the words really lie outside that ancestor's box
        if (-not $kind) {
            $q = $v
            while ($q -and $q -ne $root) {
                if ($q -is [Windows.FrameworkElement] -and $q -isnot [Windows.Controls.ScrollContentPresenter] -and [Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($q)) {
                    if ($q -eq $v) { $kind = 'CUT BY ITS OWN SLOT'; break }
                    $qp = $q.TransformToAncestor($root).Transform([Windows.Point]::new(0, 0))
                    if ($pt.X + $v.ActualWidth -gt $qp.X + $q.ActualWidth + 1 -or $pt.X -lt $qp.X - 1 -or $pt.Y + $v.ActualHeight -gt $qp.Y + $q.ActualHeight + 1 -or $pt.Y -lt $qp.Y - 1) { $kind = "CUT BY THE SLOT OF $($q.GetType().Name) $($q.Name)"; break }
                }
                $q = $vt::GetParent($q)
            }
        }
        # drawn width: where the text really sits inside its box (a stretched box is wider than its words)
        $drawn = [Math]::Min($ft.WidthIncludingTrailingWhitespace, $v.ActualWidth); $x0 = $pt.X
        if ($v.TextWrapping -ne 'NoWrap') { $drawn = [Math]::Min($ft.Width, $v.ActualWidth) }
        if ($kind -eq 'RUNS PAST ITS BOX' -and $v.TextAlignment -eq 'Left') { $drawn = $ft.WidthIncludingTrailingWhitespace }
        if ($v.TextAlignment -eq 'Center') { $x0 = $pt.X + ($v.ActualWidth - $drawn) / 2 } elseif ($v.TextAlignment -eq 'Right') { $x0 = $pt.X + $v.ActualWidth - $drawn }
        $t = ([string]$v.Text -replace '\s+', ' '); if ($t.Length -gt 60) { $t = $t.Substring(0, 60) + '...' }
        [void]$items.Add([pscustomobject]@{ X = $x0; Y = $pt.Y; W = $drawn; H = $v.ActualHeight; Text = $t; Size = $v.FontSize })
        if ($env:CLIPSTUDIO_SCAN_ALL) { [void]$out.Add("shown  size $($v.FontSize) face $($v.FontFamily.Source -replace '^.*#', '' -replace ',.*$', '')  `"$([string]$v.Text -replace '\s+', ' ')`"") }      # W1: every text shown, whole (the tests read what a page says)
        if ($kind) { [void]$out.Add("$kind  [$([int]$pt.X),$([int]$pt.Y) $([int]$v.ActualWidth)x$([int]$v.ActualHeight) size $($v.FontSize)]  `"$t`"") }
    }
    for ($a = 0; $a -lt $items.Count; $a++) { for ($b = $a + 1; $b -lt $items.Count; $b++) {
        $p = $items[$a]; $q = $items[$b]
        $ix = [Math]::Min($p.X + $p.W, $q.X + $q.W) - [Math]::Max($p.X, $q.X); $iy = [Math]::Min($p.Y + $p.H, $q.Y + $q.H) - [Math]::Max($p.Y, $q.Y)
        if ($ix -gt 3 -and $iy -gt 3) { [void]$out.Add("OVERLAP  `"$($p.Text)`" [$([int]$p.X),$([int]$p.Y)]  with  `"$($q.Text)`" [$([int]$q.X),$([int]$q.Y)]") }
    } }
    [IO.File]::WriteAllLines($file, @("look $($c.Skin) page $Page : $($items.Count) texts, $($out.Count) findings") + @($out))
}

if ($Preview) {
    if ($env:CLIP_PREVIEW_TAB -in $homeTabs) { Show-HomeTab $env:CLIP_PREVIEW_TAB }      # to draw one tab of Details: stream, ai, better or activity
    if ($Page -and $Page.ToLower() -ne 'home') { Show-Page $Page.ToLower(); "page shown: $($script:curPage); loaded: $(($script:mods.Keys) -join ',')" }
    elseif ($c.Forest) { try { Set-ForestTabs; Set-ForestCase $win.Content; Update-ForestChrome 'home' } catch { Write-Log "forest look: $($_.Exception.Message)" } }
    elseif ($c.Room) { try { Set-ForestCase $win.Content; Set-RoomLook 'home'; Set-MenuReach } catch { Write-Log "control room look: $($_.Exception.Message)" } }
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    if ($script:menuOpen) { Update-MenuFrost (N 'MenuFrost') (N 'Content') }
    if ($c.Room) { Move-MenuMark -Still }
    # Diagnostic, Control room only: CLIPSTUDIO_MARK_MIDDLE=<page tag> draws the slide from that page's row to the page now shown (-Page) frozen HALF WAY: the slide's clock sought to 50 percent. CLIPSTUDIO_MARK_FACTS=<file> writes where the mark and every row are.
    if ($env:CLIPSTUDIO_MARK_MIDDLE -and $c.Room) { try { $mkM = N 'MenuMark'; $ttM = $mkM.RenderTransform; $rowFrom = $null; $rowTo = $null; foreach ($n in $navNames) { if ([string](N $n).Tag -eq $env:CLIPSTUDIO_MARK_MIDDLE.ToLower()) { $rowFrom = N $n }; if ((N $n).IsChecked) { $rowTo = N $n } }; $fromM = (Get-MenuMarkTarget $rowFrom $mkM.Parent).Y; $tM = Get-MenuMarkTarget $rowTo $mkM.Parent; $animM = New-MenuSlideAnimation $fromM $tM.Y; $clkM = $animM.CreateClock(); $ttM.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $null); $ttM.ApplyAnimationClock([Windows.Media.TranslateTransform]::YProperty, $clkM); $clkM.Controller.Begin(); $clkM.Controller.Pause(); $clkM.Controller.Seek([TimeSpan]::FromMilliseconds($script:MenuSlideMs / 2), [Windows.Media.Animation.TimeSeekOrigin]::BeginTime); for ($k = 0; $k -lt 5 -and [Math]::Abs($ttM.Y - ($fromM + $tM.Y) / 2) -gt 1; $k++) { $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render); Start-Sleep -Milliseconds 40 }; $how = 'clock'; if ([Math]::Abs($ttM.Y - ($fromM + $tM.Y) / 2) -gt 1) { $how = 'easing evaluated at 0.5 (a window that is never shown has no ticking clock)'; $ttM.ApplyAnimationClock([Windows.Media.TranslateTransform]::YProperty, $null); $ttM.Y = $fromM + ($tM.Y - $fromM) * $animM.EasingFunction.Ease(0.5) }; "mark half way ($how): from $fromM to $($tM.Y) now $($ttM.Y)" } catch { Add-SilentError $_; "mark half way FAILED: $($_.Exception.Message)" } }
    if ($env:CLIPSTUDIO_MARK_FACTS -and $c.Room) { try { $mkF = N 'MenuMark'; $lines = @("mark visible $($mkF.Visibility) y $($mkF.RenderTransform.Y) height $($mkF.ActualHeight) width $($mkF.ActualWidth) tag $($mkF.Tag)"); foreach ($n in $navNames) { $tF = Get-MenuMarkTarget (N $n) $mkF.Parent; $lines += "row $n y $($tF.Y) height $($tF.H) checked $((N $n).IsChecked)" }; [IO.File]::WriteAllLines($env:CLIPSTUDIO_MARK_FACTS, $lines) } catch { Add-SilentError $_ } }
    if ($env:CLIPSTUDIO_ROOM_FACTS -and $c.Room) { try { $pg = $null; if ($script:pages.ContainsKey($script:curPage)) { $pg = $script:pages[$script:curPage] } else { $pg = N 'HomePage' }; $mh = [Windows.LogicalTreeHelper]::FindLogicalNode($pg, 'PvTimeline'); $mi = (N 'SideMenu'); $extra = @("menu open $($script:menuOpen) height $([int]$mi.ActualHeight) top $([int]$mi.TransformToAncestor($root).Transform([Windows.Point]::new(0, 0)).Y)"); if ($mh) { $extra += "timeline top $([int]$mh.TransformToAncestor($root).Transform([Windows.Point]::new(0, 0)).Y)" }; $pp = $pg.TransformToAncestor($root).Transform([Windows.Point]::new(0, 0)); $extra += "page left $([int]$pp.X) top $([int]$pp.Y)"; $extra += "page width $([int]$pg.ActualWidth)"; $extra += "root height $([int]$root.ActualHeight)"; [IO.File]::WriteAllLines($env:CLIPSTUDIO_ROOM_FACTS, @(@(Get-RoomFacts $pg $c) + $extra)) } catch { Add-SilentError $_ } }
    if ($env:CLIPSTUDIO_COUNT_ACCENT) { try { Write-AccentCount $root $env:CLIPSTUDIO_COUNT_ACCENT } catch { Add-SilentError $_ } }
    if ($env:CLIPSTUDIO_SCAN_TEXT) { try { Write-TextScan $root $env:CLIPSTUDIO_SCAN_TEXT } catch { Add-SilentError $_ } }
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen(); $rect = [Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)
    # What lies behind the window in the picture: the studio, ocean and volt pictures have always had a blue-to-pink backdrop; the calm looks sit on one flat colour, so a picture shows the look and not the backdrop.
    if ($c.Calm) { $dc.DrawRectangle((New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($c.Field))), $null, $rect) }
    else { $dc.DrawRectangle((New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromRgb(0x2B, 0x3A, 0x67)), ([Windows.Media.Color]::FromRgb(0x8E, 0x4B, 0x7A)), 35), $null, $rect) }
    $dc.DrawRectangle((New-Object Windows.Media.VisualBrush $root), $null, $rect); $dc.Close()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    foreach ($k in @($script:mods.Keys)) { try { & $script:mods[$k] { Close-Page } } catch { Add-SilentError $_ } }
    return
}
Remove-Item $navFile -Force -ErrorAction SilentlyContinue
$win.Add_SizeChanged({ if ($script:menuOpen) { Update-MenuFrost (N 'MenuFrost') (N 'Content') } })
$win.Add_Loaded({ Move-MenuMark -Still; if ($script:menuOpen) { Update-MenuFrost (N 'MenuFrost') (N 'Content') }; $win.Activate() | Out-Null; $timer.Start(); $navTimer.Start(); if ($Page -and $Page.ToLower() -ne 'home') { Show-Page $Page.ToLower() } })
[void]$win.ShowDialog()
