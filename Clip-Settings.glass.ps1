# Glass-style settings window for the clip tools (WPF). Same settings as Clip-Settings.ps1, which is untouched.
# On Save it only changes the settings it shows; any other keys in settings.json are kept as they are.
# ASCII-only source; glyphs are character codes.
. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:Embedded = ($args -contains '-Embedded')   # load as a page inside the Clip Studio window instead of opening its own window
$s = Get-ClipSettings
# Settings that Get-ClipSettings may not know about yet are read straight from the file.
foreach ($k in 'layoutHook', 'rehookText') { if (-not $s.PSObject.Properties[$k]) { $v = $null; try { $v = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).$k } catch { Add-SilentError $_ }; $s | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force } }
$hasAi =($s.PSObject.Properties.Name -contains 'aiPicks')

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
. (Join-Path $PSScriptRoot 'Skin-Picker.ps1')
. (Join-Path $PSScriptRoot 'Clip-Record.ps1'); . (Join-Path $PSScriptRoot 'Resolve-Finish.ps1')      # R4: the house finish in Resolve (the global switch and the pack's status)
$c = Get-ClipTheme; $light = [bool]$c.Light
$pageW = $(if ($c.Room) { 1284 } else { 1090 }); $scrollGutter = $(if ($c.Room) { '0,0,18,0' } else { '0' }); $camH = $(if ($c.Room) { 44 } else { 32 })      # Control room: the page uses the width the window gives it (up to the 1340 of the content area less its margins), not a narrow column on the left; every other look keeps its width
$detectSub = $(if ($c.Room) { 'Read from your Streamlabs scene.' } else { "Read from your Streamlabs scene. The Before it's made preview shows it in green." }); $detectSubTip = $(if ($c.Room) { ' ToolTip="Read from your Streamlabs scene. The Before it''s made preview shows it in green."' } else { '' })
$aiSub = $(if ($c.Room) { 'Needs Claude connected' } else { 'Needs Claude connected on the Home tab' }); $aiSubTip = $(if ($c.Room) { ' ToolTip="Needs Claude connected on the Home tab"' } else { '' })
$headFs = $(if ($c.Room) { $c.FsSmall } else { 12.5 }); $headMar = $(if ($c.Room) { '0,0,0,8' } else { '6,0,0,8' }); $headMar22 = $(if ($c.Room) { '0,22,0,8' } else { '6,22,0,8' }); $subFs = $(if ($c.Room) { $c.FsSmall } else { 12 })      # Control room: the section labels and the small notes are the one small size of every page, from the left edge
$saveFg = $(if ($c.Calm) { $c.MainText } else { 'White' })      # the Save button: white lettering as before, or the look's own lettering for its main-action colour
$capNote = if (Test-CaptionSupport) { 'Adds roughly as long as the clip itself to the conversion time.' } else { 'Caption tools are not installed, so this has no effect yet.' }
$hasKey = [bool]($env:ANTHROPIC_API_KEY -or [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User') -or [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine'))
$focusNote = if ($hasKey) { 'Claude reads Clips to include as you wrote it.' } else { 'No Claude API key is set, so Clips to include works by listening for those words in what is said. Simple words work best.' }
$aiVis = if ($hasAi) { 'Visible' } else { 'Collapsed' }
$smartTitle = if ($hasAi) { 'Without Claude: use what was said' } else { 'Use what was said to choose clips' }

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip settings" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" Topmost="True" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c @('Group','Head','Sub'))
    <Style x:Key="Head" TargetType="TextBlock">
      <Setter Property="FontSize" Value="$headFs"/><Setter Property="FontWeight" Value="SemiBold"/>$($c.LabelSetter)<Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="Margin" Value="$headMar"/>
    </Style>
    <Style x:Key="Sub" TargetType="TextBlock">
      <Setter Property="FontSize" Value="$subFs"/>$($c.LabelSetter)<Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="0,2,0,0"/>
    </Style>
    <Style x:Key="Group" TargetType="Border">
      <Setter Property="CornerRadius" Value="16"/><Setter Property="Background" Value="$($c.Group)"/><Setter Property="Padding" Value="16,4"/>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root" Margin="30" RenderTransformOrigin="0.5,0.5">
    <Grid.RenderTransform><ScaleTransform x:Name="Sc" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
    <Grid.Triggers>
      <EventTrigger RoutedEvent="FrameworkElement.Loaded">
        <BeginStoryboard>
          <Storyboard>
            <DoubleAnimation Storyboard.TargetName="Root" Storyboard.TargetProperty="Opacity" From="0" To="1" Duration="0:0:0.20"/>
            <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleX" From="0.95" To="1" Duration="0:0:0.28"><DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation>
            <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleY" From="0.95" To="1" Duration="0:0:0.28"><DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation>
          </Storyboard>
        </BeginStoryboard>
      </EventTrigger>
    </Grid.Triggers>

    <Border CornerRadius="30">
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush>
      </Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="44" ShadowDepth="14" Direction="270" Opacity="0.5" Color="#000000"/></Border.Effect>
    </Border>
    <Border CornerRadius="30" IsHitTestVisible="False">
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Sheen)" Offset="0"/><GradientStop Color="#00FFFFFF" Offset="0.22"/></LinearGradientBrush>
      </Border.Background>
    </Border>
    <Border CornerRadius="30" BorderThickness="1.2" IsHitTestVisible="False">
      <Border.BorderBrush>
        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
          <GradientStop Color="$($c.Rim1)" Offset="0"/><GradientStop Color="$($c.Rim2)" Offset="0.4"/><GradientStop Color="$($c.Rim2)" Offset="0.75"/><GradientStop Color="$($c.Rim1)" Offset="1"/>
        </LinearGradientBrush>
      </Border.BorderBrush>
    </Border>

    <StackPanel Margin="28,22,28,24" Width="$pageW">
      <Grid Margin="0,0,0,20">
        <StackPanel Orientation="Horizontal">
          <Grid Width="40" Height="40">
            <Border CornerRadius="11">
              <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="$($c.Accent)" Offset="0"/>$($c.GradMid)<GradientStop Color="$($c.AccentHover)" Offset="1"/></LinearGradientBrush>
              </Border.Background>
            </Border>
            <Border CornerRadius="11" BorderThickness="1" BorderBrush="#59FFFFFF">
              <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#4DFFFFFF" Offset="0"/><GradientStop Color="#00FFFFFF" Offset="0.5"/></LinearGradientBrush>
              </Border.Background>
            </Border>
            <TextBlock Text="&#xE713;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="19" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Grid>
          <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="Clip Settings" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock Text="How your clips are shaped, captioned and picked" Style="{StaticResource Sub}" Margin="0,1,0,0"/>
          </StackPanel>
        </StackPanel>
        <Button x:Name="CloseButton" Style="{StaticResource Round}" HorizontalAlignment="Right" VerticalAlignment="Top" IsCancel="True" ToolTip="Close">
          <TextBlock Text="&#xE8BB;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="0,3,0,0"/>
        </Button>
      </Grid>

      <ScrollViewer x:Name="Scroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
      <Grid Margin="$scrollGutter">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="24"/><ColumnDefinition Width="*"/><ColumnDefinition Width="24"/><ColumnDefinition Width="300"/></Grid.ColumnDefinitions>

        <StackPanel Grid.Column="0">
          <TextBlock Text="Shape" Style="{StaticResource Head}"/>
          <Border CornerRadius="12" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="R916" GroupName="ratio" Content="9:16" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="R169" GroupName="ratio" Content="16:9" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="R11" GroupName="ratio" Content="1:1" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="R45" GroupName="ratio" Content="4:5" Style="{StaticResource Seg}"/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="HelpShape" Visibility="Collapsed" Text="9:16 suits TikTok and Shorts. 16:9 only adds captions." Style="{StaticResource Note}"/>

          <TextBlock Text="Where a run waits for you" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border CornerRadius="12" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="WaitStory" GroupName="runwaits" Tag="story" Content="After Story" Style="{StaticResource Seg}" ToolTip="The clips are picked and nothing is cut. You look at them on the Stages tab, then press Hand on to the Editor."/>
              <RadioButton x:Name="WaitPost" GroupName="runwaits" Tag="post" Content="Before Post" Style="{StaticResource Seg}" ToolTip="Clips are made and checked. You watch them and save the ones to post."/>
              <RadioButton x:Name="WaitNever" GroupName="runwaits" Tag="never" Content="Never" Style="{StaticResource Seg}" ToolTip="Clips that pass their check are put in the post queue by themselves. Posting is still yours to press."/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="HelpWaits" Visibility="Collapsed" Text="After Story: you approve the clips before anything is cut. Before Post: the usual. Never: checked clips go straight to the post queue. A clip that fails a check always stops, and nothing is posted without your yes." Style="{StaticResource Note}"/>
          <Button x:Name="SeatsButton" Style="{StaticResource Pill}" Content="Who does what" Height="36" Margin="0,12,0,0" ToolTip="Who works on each step of a clip (the AI, the plain rules, or you), what stays on this PC, what waits for you, each one's plan and its own rules, and the limits of a run."/>

          <TextBlock Text="Layouts to make" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <CheckBox x:Name="HookCut" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Hook cut"/><TextBlock Text="Payoff flash, build-up, re-hook, payoff, reaction" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Border Style="{StaticResource Hair}"/>
              <CheckBox x:Name="Fill" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Full screen"/><TextBlock Text="The picture zoomed to fill the frame, sides cut off" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Border Style="{StaticResource Hair}"/>
              <CheckBox x:Name="Fit" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Whole picture"/><TextBlock Text="Everything in the middle, blurred background" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Border Style="{StaticResource Hair}"/>
              <CheckBox x:Name="Gameplay" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Camera on top"/><TextBlock Text="Your camera on top, the picture underneath" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Border Style="{StaticResource Hair}"/>
              <CheckBox x:Name="Story" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Story cut"/><TextBlock Text="Camera on top, full screen at the big moment" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
            </StackPanel>
          </Border>
          <TextBlock x:Name="HelpNeed" Visibility="Collapsed" Text="Hook cut and Story cut need clips found automatically." Style="{StaticResource Note}"/>

          <TextBlock Text="Whole picture: how much of the picture to show" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border CornerRadius="12" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="FOrig" GroupName="fit" Content="Original" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="F43" GroupName="fit" Content="4:3" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="F11" GroupName="fit" Content="1:1" Style="{StaticResource Seg}"/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="HelpTrim" Visibility="Collapsed" Text="4:3 and 1:1 trim the sides so the picture is bigger." Style="{StaticResource Note}"/>

          <TextBlock Text="Reactions: the picture" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border CornerRadius="12" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="RxFaces" GroupName="rxpic" Tag="faces" Content="Faces fill the frame" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="RxCamera" GroupName="rxpic" Tag="camera" Content="Camera on top" Style="{StaticResource Seg}"/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="HelpRxPic" Visibility="Collapsed" Text="Faces: close-ups of the people, with the song named in a player bar. Camera on top: your camera over the music app." Style="{StaticResource Note}"/>

          <TextBlock Text="Reactions: who is on top" Style="{StaticResource Head}" Margin="$headMar22"/>
          <TextBlock x:Name="HelpRxTop" Visibility="Collapsed" Text="When two close-ups are stacked, who has the top one. The panels are equal and both faces are made the same size. The same choice is on the Designer's desk, on the Stages tab." Style="{StaticResource Note}" Margin="6,0,0,8"/>
          <Border CornerRadius="12" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="RxTopLeft" GroupName="rxtop" Tag="left" Content="Left person" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="RxTopRight" GroupName="rxtop" Tag="right" Content="Right person" Style="{StaticResource Seg}"/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="HelpRxSide" Visibility="Collapsed" Text="When two close-ups are stacked. Left and right as the camera sees you." Style="{StaticResource Note}"/>

          <TextBlock Text="Reactions: where the words go when you lean in" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border CornerRadius="12" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="LowOver" GroupName="lowchin" Tag="above" Content="Over your hair" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="LowUnder" GroupName="lowchin" Tag="below" Content="Under your chin" Style="{StaticResource Seg}"/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="HelpLow" Visibility="Collapsed" Text="One person on camera: when you sit close and there is no room under your chin, the words go in one place for the whole clip. Over your hair: every word at the top of the frame. Under your chin: always under it, as before." Style="{StaticResource Note}"/>

          <TextBlock Text="Facecam area (for the Gameplay layout)" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border Style="{StaticResource Group}" Padding="16,14">
            <StackPanel>
              <UniformGrid Rows="1">
                <StackPanel Margin="0,0,6,0"><TextBlock Text="Left" Style="{StaticResource Sub}" Margin="2,0,0,5"/><TextBox x:Name="CamX" Style="{StaticResource Num}" Height="$camH"/></StackPanel>
                <StackPanel Margin="3,0,3,0"><TextBlock Text="Top" Style="{StaticResource Sub}" Margin="2,0,0,5"/><TextBox x:Name="CamY" Style="{StaticResource Num}" Height="$camH"/></StackPanel>
                <StackPanel Margin="3,0,3,0"><TextBlock Text="Width" Style="{StaticResource Sub}" Margin="2,0,0,5"/><TextBox x:Name="CamW" Style="{StaticResource Num}" Height="$camH"/></StackPanel>
                <StackPanel Margin="6,0,0,0"><TextBlock Text="Height" Style="{StaticResource Sub}" Margin="2,0,0,5"/><TextBox x:Name="CamH" Style="{StaticResource Num}" Height="$camH"/></StackPanel>
              </UniformGrid>
              <Button x:Name="Detect" Tag="&#xE721;" Style="{StaticResource Pill}" Content="Detect from Streamlabs" Height="36" Margin="0,14,0,0"/>
            </StackPanel>
          </Border>
          <TextBlock x:Name="DetectNote" Text="$detectSub" Style="{StaticResource Note}"$detectSubTip/>
        </StackPanel>

        <StackPanel Grid.Column="2">
          <TextBlock Text="Captions" Style="{StaticResource Head}"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <CheckBox x:Name="Captions" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Burn spoken words into the clips"/><TextBlock Text="$capNote" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Border Style="{StaticResource Hair}"/>
              <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,10,0,12" ToolTip="Caption style">
                <UniformGrid Columns="3">
                  <RadioButton x:Name="CsClassic" GroupName="capstyle" Tag="classic" Content="Classic" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="CsYellow" GroupName="capstyle" Tag="yellow" Content="Yellow" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="CsBoxed" GroupName="capstyle" Tag="boxed" Content="Boxed" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="CsPop" GroupName="capstyle" Tag="pop" Content="Pop" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="CsWord" GroupName="capstyle" Tag="word" Content="Word" Style="{StaticResource Seg}"/>
                  <RadioButton x:Name="CsGlow" GroupName="capstyle" Tag="glow" Content="Glow" Style="{StaticResource Seg}"/>
                </UniformGrid>
              </Border>
            </StackPanel>
          </Border>

          <TextBlock Text="Hook headline" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <CheckBox x:Name="Hook" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Show a headline for the first 3 seconds"/><TextBlock Text="The clip's title, or your text below, or what you said" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
              <Border Style="{StaticResource Hair}"/>
              <Grid Margin="0,10,0,12">
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="8"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                <TextBlock Text="Headline" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="0"/>
                <TextBox Grid.Column="2" x:Name="HookText" Style="{StaticResource Txt}" VerticalContentAlignment="Center" MaxLength="60" ToolTip="Headline for clips that have no title. Leave empty to use what you said at the big moment."/>
                <TextBlock Grid.Row="2" Text="Re-hook" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="0"/>
                <TextBox Grid.Row="2" Grid.Column="2" x:Name="RehookText" Style="{StaticResource Txt}" VerticalContentAlignment="Center" MaxLength="40" ToolTip="The line shown just before the payoff in the Hook cut."/>
              </Grid>
            </StackPanel>
          </Border>

          <TextBlock Text="Finding clips by itself in full recordings" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <TextBlock Text="Clips to include, like: police chases, crashes, when I yell" Style="{StaticResource Sub}" Margin="0,10,0,6"/>
              <TextBox x:Name="Focus" Style="{StaticResource Txt}" Height="44" MaxLength="300" VerticalScrollBarVisibility="Auto" Margin="0,0,0,10" ToolTip="$focusNote"/>
              <Border Style="{StaticResource Hair}"/>
              <Grid Margin="0,9">
                <TextBlock Text="Clips per recording" VerticalAlignment="Center"/>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                  <Button Style="{StaticResource Round}" Content="&#x2212;" Tag="Count:-1:1:30"/>
                  <TextBox x:Name="Count" Style="{StaticResource Num}" Width="54" Margin="6,0"/>
                  <Button Style="{StaticResource Round}" Content="+" Tag="Count:1:1:30"/>
                </StackPanel>
              </Grid>
              <Border Style="{StaticResource Hair}"/>
              <Grid Margin="0,9">
                <StackPanel VerticalAlignment="Center"><TextBlock Text="Length of each clip"/><TextBlock Text="Seconds" Style="{StaticResource Sub}"/></StackPanel>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                  <Button Style="{StaticResource Round}" Content="&#x2212;" Tag="Seconds:-5:15:180"/>
                  <TextBox x:Name="Seconds" Style="{StaticResource Num}" Width="54" Margin="6,0"/>
                  <Button Style="{StaticResource Round}" Content="+" Tag="Seconds:5:15:180"/>
                </StackPanel>
              </Grid>
              <Border Style="{StaticResource Hair}" Visibility="$aiVis"/>
              <CheckBox x:Name="Ai" Style="{StaticResource Switch}" Visibility="$aiVis"><StackPanel><TextBlock Text="Let Claude pick and trim clips"/><TextBlock Text="$aiSub" Style="{StaticResource Sub}"$aiSubTip/></StackPanel></CheckBox>
              <Border Style="{StaticResource Hair}"/>
              <CheckBox x:Name="Smart" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="$smartTitle"/><TextBlock Text="Slower" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
            </StackPanel>
          </Border>

          <TextBlock Text="Look" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border Style="{StaticResource Group}" Padding="6,8">
            <StackPanel>
              <ContentControl x:Name="LookCards" Focusable="False"/>
              <Border Style="{StaticResource Hair}" Margin="0,8,0,6"/>
              <CheckBox x:Name="LookDontAsk" Style="{StaticResource Switch}" Margin="8,0,8,0" ToolTip="Clip Studio then opens in the look you picked, without asking. The picker stays here."><TextBlock Text="Don't ask me when opening"/></CheckBox>
              <Button x:Name="LookUse" Style="{StaticResource PillS}" Content="Use this look (restarts Clip Studio)" Margin="8,8,8,4" IsEnabled="False" ToolTip="Opens Clip Studio again, on this page, in the look you picked."/>
              <TextBlock x:Name="LookNote" Text="" Style="{StaticResource Note}" Margin="8,2,8,4"/>
            </StackPanel>
          </Border>
        </StackPanel>

        <StackPanel Grid.Column="4">
          <TextBlock Text="Preview" Style="{StaticResource Head}"/>
          <Border CornerRadius="16" Background="$($c.Stage)" Height="450">
            <Grid>
              <Image x:Name="PreviewImage" Stretch="Uniform" Margin="10"/>
              <TextBlock x:Name="PreviewStatus" Text="Making preview..." Foreground="#B3FFFFFF" FontSize="12.5" LineHeight="18" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="24"/>
            </Grid>
          </Border>
          <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,10,0,0">
            <UniformGrid Columns="3">
              <RadioButton x:Name="PvHook" Padding="1,6" FontSize="12" GroupName="pv" Tag="hook" Content="Hook cut" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="PvGameplay" Padding="1,6" FontSize="12" GroupName="pv" Tag="gameplay" Content="Camera on top" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="PvStory" Padding="1,6" FontSize="12" GroupName="pv" Tag="story" Content="Story cut" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="PvFill" Padding="1,6" FontSize="12" GroupName="pv" Tag="fill" Content="Full screen" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="PvFit" Padding="1,6" FontSize="12" GroupName="pv" Tag="fit" Content="Whole picture" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="PvSource" Padding="1,6" FontSize="12" GroupName="pv" Tag="source" Content="Before it's made" Style="{StaticResource Seg}"/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="PreviewNote" Text="A still from your newest clip, drawn with the settings on the left, saved or not." Style="{StaticResource Note}"/>
          <UniformGrid Rows="1" Margin="0,12,0,0">
            <Button x:Name="PvRefresh" Tag="&#xE72C;" Style="{StaticResource Pill}" Content="Refresh" Height="36" Margin="0,0,5,0"/>
            <Button x:Name="PvNext" Tag="&#xE893;" Style="{StaticResource Pill}" Content="Another frame" Height="36" Margin="5,0,0,0"/>
          </UniformGrid>

          <TextBlock Text="Editing" Style="{StaticResource Head}" Margin="$headMar22"/>
          <Border Style="{StaticResource Group}">
            <CheckBox x:Name="Kit" Style="{StaticResource Switch}"><StackPanel><TextBlock Text="Also save a CapCut kit"/><TextBlock Text="Separate camera, game and captions" Style="{StaticResource Sub}"/></StackPanel></CheckBox>
          </Border>
$(if ($c.Room) { @'

          <TextBlock Text="House finish in Resolve" Style="{StaticResource Head}" Margin="0,22,0,8"/>
          <Border CornerRadius="12" Background="$TRACK$" Padding="3">
            <UniformGrid Columns="1">
              <RadioButton x:Name="FinishAll" GroupName="resolvefinish" Tag="all" Content="Every clip" Style="{StaticResource Seg}" ToolTip="The house finish (curve, edge fade, grain) goes on every clip's Resolve timeline, unless a clip is turned off in the Library."/>
              <RadioButton x:Name="FinishClips" GroupName="resolvefinish" Tag="clips" Content="Only clips I turn on" Style="{StaticResource Seg}" ToolTip="Only a clip you turn on in the Library, under All clips, gets the house finish."/>
              <RadioButton x:Name="FinishOff" GroupName="resolvefinish" Tag="off" Content="Off" Style="{StaticResource Seg}" ToolTip="No clip gets the house finish in Resolve."/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="FinishPackLine" Text="" Style="{StaticResource Note}" TextWrapping="Wrap" ToolTipService.ShowOnDisabled="True"/>
'@.Replace('$TRACK$', [string]$c.Track) })
        </StackPanel>
      </Grid>
      </ScrollViewer>

      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,24,0,0">
        <CheckBox x:Name="ShowHelp" Style="{StaticResource Switch}" Margin="0,0,24,0" VerticalAlignment="Center" ToolTip="Shows or hides the longer sentence under some of the choices."><TextBlock Text="Show what each choice means"/></CheckBox>
        <Button x:Name="CancelButton" Style="{StaticResource Pill}" Content="Cancel" Width="120" IsCancel="True"/>
        <Button x:Name="SaveButton" Tag="&#xE74E;" Style="{StaticResource Pill}" Content="Save" Width="140" Margin="10,0,0,0" IsDefault="True" Foreground="$saveFg" BorderBrush="#40FFFFFF" Uid="main">
          <Button.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Main)" Offset="0"/><GradientStop Color="$($c.Main)" Offset="1"/></LinearGradientBrush>
          </Button.Background>
        </Button>
      </StackPanel>
    </StackPanel>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
function Get-Int([string]$name, [int]$min, [int]$max) {
    $v = 0; [void][int]::TryParse((N $name).Text, [ref]$v)
    return [Math]::Max($min, [Math]::Min($max, $v))
}

# --- load current values ---
$ratioButtons = @((N 'R916'), (N 'R169'), (N 'R11'), (N 'R45'))
$pick = $ratioButtons | Where-Object { $_.Content -eq [string]$s.ratio } | Select-Object -First 1
if (-not $pick) { $pick = $ratioButtons[0] }; $pick.IsChecked = $true

$fitButtons = @((N 'FOrig'), (N 'F43'), (N 'F11'))
$fitName = switch ([string]$s.fitCrop) { '4:3' { '4:3' } '1:1' { '1:1' } default { 'Original' } }
($fitButtons | Where-Object { $_.Content -eq $fitName } | Select-Object -First 1).IsChecked = $true

# The picture of a Reactions clip ("reactionPicture": faces or camera) and who is on top when two close-ups are stacked
# ("reactionTop": left or right). Neither is among the settings Get-ClipSettings knows, so they are read from the file.
$rawS = $null; try { if (Test-Path $script:SettingsFile) { $rawS = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } } catch { Add-SilentError $_ }
if ($rawS -and ([string]$rawS.reactionPicture).Trim() -match '^(camera|classic|old)') { (N 'RxCamera').IsChecked = $true } else { (N 'RxFaces').IsChecked = $true }
if ($rawS -and ([string]$rawS.reactionTop).Trim() -match '^r') { (N 'RxTopRight').IsChecked = $true } else { (N 'RxTopLeft').IsChecked = $true }
# Where the words go on a one-person clip when he leans in ("lowChinWords": above or below; missing means above). Convert-Clip.ps1 reads it.
if ($rawS -and ([string]$rawS.lowChinWords).Trim() -eq 'below') { (N 'LowUnder').IsChecked = $true } else { (N 'LowOver').IsChecked = $true }
# Where a run waits for you ("runWaits": story, post or never; Get-RunWaits in Common.ps1). Before Post unless chosen.
switch (Get-RunWaits) { 'story' { (N 'WaitStory').IsChecked = $true } 'never' { (N 'WaitNever').IsChecked = $true } default { (N 'WaitPost').IsChecked = $true } }
# R4 (W-0626): the house finish's global switch, and one plain line on the finish pack (Get-ClipFinishPack): why it is still to come, or that it is ready
if (N 'FinishAll') {
    switch (Get-ClipFinishGlobal) { 'clips' { (N 'FinishClips').IsChecked = $true } 'off' { (N 'FinishOff').IsChecked = $true } default { (N 'FinishAll').IsChecked = $true } }
    try { $fp = Get-ClipFinishPack
        if ($fp.Ok) { (N 'FinishPackLine').Text = "Ready: $(Split-Path $fp.Drx -Leaf) ($($fp.Sha1.Substring(0, [Math]::Min(10, $fp.Sha1.Length)))), nodes: $((@($fp.Nodes | ForEach-Object { $_.Label })) -join ', ')"; (N 'FinishPackLine').ToolTip = $(if (@($fp.Notes).Count) { 'Note: ' + (@($fp.Notes) -join '; ') } else { $null }) }
        else { $w0 = [string]$fp.Why; $first = ($w0 -split '(?<=\.)\s', 2)[0]; (N 'FinishPackLine').Text = 'To come: ' + $first.Substring(0, 1).ToUpper() + $first.Substring(1); (N 'FinishPackLine').ToolTip = $w0.Substring(0, 1).ToUpper() + $w0.Substring(1) }
    } catch { Add-SilentError $_; (N 'FinishPackLine').Text = "The finish pack could not be read: $($_.Exception.Message)" }
}

(N 'Fill').IsChecked = [bool]$s.layoutFill;         (N 'Fit').IsChecked = [bool]$s.layoutFit
(N 'Gameplay').IsChecked = [bool]$s.layoutGameplay; (N 'Story').IsChecked = [bool]$s.layoutStory
(N 'Captions').IsChecked = [bool]$s.captions;       (N 'Smart').IsChecked = [bool]$s.smartPicks;  (N 'Kit').IsChecked = [bool]$s.editKit
if ($hasAi) { (N 'Ai').IsChecked = [bool]$s.aiPicks }
$styleButtons = @((N 'CsClassic'), (N 'CsYellow'), (N 'CsBoxed'), (N 'CsPop'), (N 'CsWord'), (N 'CsGlow'))
$pick = $styleButtons | Where-Object { $_.Tag -eq [string]$s.captionStyle } | Select-Object -First 1
if (-not $pick) { $pick = $styleButtons[0] }; $pick.IsChecked = $true
(N 'Hook').IsChecked = [bool]$s.hook; (N 'HookText').Text = [string]$s.hookText; (N 'Focus').Text = [string]$s.focus
(N 'HookCut').IsChecked = [bool]$s.layoutHook
(N 'RehookText').Text = [string]$s.rehookText
$pvButtons = @((N 'PvHook'), (N 'PvGameplay'), (N 'PvStory'), (N 'PvFill'), (N 'PvFit'), (N 'PvSource'))
if ($s.layoutHook) { (N 'PvHook').IsChecked = $true } else { (N 'PvGameplay').IsChecked = $true }
(N 'Scroll').MaxHeight = [Math]::Max(420, [Windows.SystemParameters]::WorkArea.Height - 226)
(N 'CamX').Text = [string][int]$s.cam.x; (N 'CamY').Text = [string][int]$s.cam.y; (N 'CamW').Text = [string][int]$s.cam.w; (N 'CamH').Text = [string][int]$s.cam.h
(N 'Count').Text = [string][Math]::Max(1, [Math]::Min(30, [int]$s.highlightCount))
(N 'Seconds').Text = [string][Math]::Max(15, [Math]::Min(180, [int]$s.highlightSeconds))

# --- Look: the same cards as the picker that opens with Clip Studio (Skin-Picker.ps1) ---
# A look is read once, when the window is built (its colours are written into every page), so a new one needs a new window:
# "Use this look" saves the pick and asks the Clip Studio window to reopen itself on this page (it waits for this one to end, so there are never two).
$script:LookNow = [string]$c.Skin
$script:LookSet = New-SkinCards $c $script:LookNow $script:LookNow 96 3 'In use now' 12
(N 'LookCards').Content = $script:LookSet.Panel
(N 'LookDontAsk').IsChecked = (-not (Get-SkinAsk))
function Get-LookSelected { $r = $script:LookSet.Cards | Where-Object { $_.IsChecked } | Select-Object -First 1; if ($r) { return [string]$r.Tag }; return '' }
function Update-LookButton { $sel = Get-LookSelected; (N 'LookUse').IsEnabled = [bool]($sel -and $sel -ne $script:LookNow) }
foreach ($card in $script:LookSet.Cards) { $card.Add_Checked({ Update-LookButton }) }

# The values this window would save, on top of whatever else is already in settings.json.
function Get-NewSettings {
    $out = [ordered]@{}
    foreach ($p in (Get-ClipSettings).PSObject.Properties) { $out[$p.Name] = $p.Value }
    if (Test-Path $script:SettingsFile) {
        try { foreach ($p in (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).PSObject.Properties) { $out[$p.Name] = $p.Value } } catch { Add-SilentError $_ }
    }
    $fillOn = [bool](N 'Fill').IsChecked; $fitOn = [bool](N 'Fit').IsChecked
    $out.ratio = [string]($ratioButtons | Where-Object { $_.IsChecked } | Select-Object -First 1).Content
    $out.layoutFill = $fillOn; $out.layoutFit = $fitOn
    $out.layoutGameplay = [bool](N 'Gameplay').IsChecked; $out.layoutStory = [bool](N 'Story').IsChecked
    $out.fitCrop = ([string]($fitButtons | Where-Object { $_.IsChecked } | Select-Object -First 1).Content).ToLower()
    $out.reactionPicture = $(if ((N 'RxCamera').IsChecked) { 'camera' } else { 'faces' }); $out.reactionTop = $(if ((N 'RxTopRight').IsChecked) { 'right' } else { 'left' })
    $out.lowChinWords = $(if ((N 'LowUnder').IsChecked) { 'below' } else { 'above' })
    $out.runWaits = $(if ((N 'WaitStory').IsChecked) { 'story' } elseif ((N 'WaitNever').IsChecked) { 'never' } else { 'post' })
    if (N 'FinishAll') { $out.resolveFinish = $(if ((N 'FinishClips').IsChecked) { 'clips' } elseif ((N 'FinishOff').IsChecked) { 'off' } else { 'all' }) }      # R4: the house finish in Resolve
    $out.cam = [ordered]@{ x = (Get-Int 'CamX' 0 3840); y = (Get-Int 'CamY' 0 2160); w = (Get-Int 'CamW' 0 3840); h = (Get-Int 'CamH' 0 2160) }
    $out.captions = [bool](N 'Captions').IsChecked; $out.smartPicks = [bool](N 'Smart').IsChecked
    if ($hasAi) { $out.aiPicks = [bool](N 'Ai').IsChecked }
    $out.editKit = [bool](N 'Kit').IsChecked
    $out.highlightCount = (Get-Int 'Count' 1 30); $out.highlightSeconds = (Get-Int 'Seconds' 15 180)
    $out.blur = $fitOn; $out.crop = $fillOn
    $out.captionStyle = [string]($styleButtons | Where-Object { $_.IsChecked } | Select-Object -First 1).Tag
    $out.layoutHook = [bool](N 'HookCut').IsChecked; $out.rehookText = ([string](N 'RehookText').Text).Trim()
    $out.hook = [bool](N 'Hook').IsChecked; $out.hookText = ([string](N 'HookText').Text).Trim(); $out.focus = (([string](N 'Focus').Text) -replace '\s+', ' ').Trim()
    return $out
}

# ---------- Preview: Convert-Clip.ps1 draws a still of every layout from the newest clip, using the choices on screen ----------
$script:pvDir = Join-Path $env:TEMP 'clip-settings-preview'
$script:pvProc = $null; $script:pvPending = $false; $script:pvAt = -1.0
function Find-PreviewClip {
    $videos = Get-RecordingFolder
    $c = Get-ChildItem (Get-HighlightsRoot) -Recurse -File -Filter *.mp4 -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\(Formatted|Vertical|CapCut|Posted|AI cuts|Earlier)\\' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $c) { $c = Get-ChildItem $videos -File -Filter *.mp4 -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
    return $c
}
$script:pvClip = Find-PreviewClip
function Show-PreviewImage {
    $which = [string]($pvButtons | Where-Object { $_.IsChecked } | Select-Object -First 1).Tag
    $out = Join-Path $script:pvDir 'out'
    $file = Join-Path $out "$which.png"
    if ($which -ne 'source' -and -not (Test-Path $file) -and (Test-Path (Join-Path $out 'captioned.png'))) { $file = Join-Path $out 'captioned.png' }   # 16:9 has one layout
    $info = $null; $pj = Join-Path $out 'preview.json'
    if (-not (Test-Path $pj)) { if ($script:pvProc -and -not $script:pvProc.HasExited) { return } }   # first preview still being made
    else { try { $info = Get-Content $pj -Raw -ErrorAction Stop | ConvertFrom-Json } catch { Add-SilentError $_ } }
    if (Test-Path $file) {
        $bmp = New-Object Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.CreateOptions = 'IgnoreImageCache'; $bmp.UriSource = [Uri]$file; $bmp.EndInit()
        (N 'PreviewImage').Source = $bmp; (N 'PreviewStatus').Text = ''
    } else {
        (N 'PreviewImage').Source = $null
        (N 'PreviewStatus').Text = if ($info) { 'This layout is not made with the current shape or facecam area.' } else { 'The preview could not be made. The details are in the app''s activity list on Home.' }
    }
    if ($info) {
        $what = switch ($which) {
            'hook' { 'How the Hook cut opens: a flash of the payoff with your headline. Then the build-up, the re-hook line, the payoff and your reaction.' }
            'story' { 'Story cut starts like Camera on top and switches to this full-screen view at the big moment.' }
            'source' { 'The untouched frame. The green box is your facecam area.' }
            default { 'Sample caption and headline. Yours come from what is said.' }
        }
        (N 'PreviewNote').Text = "$what`nFrom $($info.clip) at $([TimeSpan]::FromSeconds([double]$info.at).ToString('m\:ss'))."
        $script:pvAt = [double]$info.at
    }
}
$script:pvTimer = New-Object Windows.Threading.DispatcherTimer
$script:pvTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$script:pvTimer.Add_Tick({
    if ($script:pvProc -and -not $script:pvProc.HasExited) { return }
    $script:pvTimer.Stop()
    Show-PreviewImage
    if ($script:pvPending) { Start-Preview }
})
function Start-Preview([double]$at = $script:pvAt) {
    if (-not $script:pvClip) { (N 'PreviewStatus').Text = 'No clip to preview yet. Record or clip something first.'; return }
    if ($script:pvProc -and -not $script:pvProc.HasExited) { $script:pvPending = $true; return }
    $script:pvPending = $false
    New-Item -ItemType Directory -Force $script:pvDir | Out-Null
    $sf = Join-Path $script:pvDir 'settings.json'
    [IO.File]::WriteAllText($sf, ((Get-NewSettings) | ConvertTo-Json -Depth 5))
    (N 'PreviewStatus').Text = if ((N 'PreviewImage').Source) { '' } else { 'Making preview...' }
    (N 'PreviewNote').Text = 'Updating preview...'
    $atS = $at.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)
    $script:pvProc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Convert-Clip.ps1')`" -Path `"$($script:pvClip.FullName)`" -PreviewDir `"$(Join-Path $script:pvDir 'out')`" -PreviewAt $atS -SettingsOverride `"$sf`" -Quiet"
    $script:pvTimer.Start()
}

# --- behaviour ---
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
foreach ($n in 'CamX', 'CamY', 'CamW', 'CamH', 'Count', 'Seconds') {
    (N $n).Add_PreviewTextInput({ param($src, $e) $e.Handled = ($e.Text -notmatch '^\d+$') })
    (N $n).Add_GotKeyboardFocus({ param($src, $e) $src.SelectAll() })
}
# the round - / + buttons carry "Field:step:min:max" in their Tag
$win.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] {
    param($src, $e)
    $b = $e.OriginalSource
    if ($b -is [Windows.Controls.Button] -and $b.Tag) {
        $p = ([string]$b.Tag).Split(':'); $box = N $p[0]
        $v = 0; [void][int]::TryParse($box.Text, [ref]$v)
        $box.Text = [string][Math]::Max([int]$p[2], [Math]::Min([int]$p[3], $v + [int]$p[1]))
    }
})
(N 'Detect').Add_Click({
    $cam = Get-FacecamFromStreamlabs
    if ($cam) {
        (N 'CamX').Text = [string]$cam.x; (N 'CamY').Text = [string]$cam.y; (N 'CamW').Text = [string]$cam.w; (N 'CamH').Text = [string]$cam.h
        (N 'DetectNote').Text = "Found it: $($cam.w) x $($cam.h) at $($cam.x), $($cam.y)."
        Start-Preview
    } else { (N 'DetectNote').Text = 'Could not find a camera. Is Streamlabs open with your camera visible?' }
})
# Anything that changes how a clip looks redraws the preview; the layout chips only switch which still is shown.
foreach ($b in ($ratioButtons + $fitButtons + $styleButtons)) { $b.Add_Checked({ Start-Preview }) }
foreach ($n in 'Captions', 'Hook') { (N $n).Add_Click({ Start-Preview }) }
foreach ($n in 'HookText', 'CamX', 'CamY', 'CamW', 'CamH') { (N $n).Add_LostKeyboardFocus({ Start-Preview }) }
foreach ($b in $pvButtons) { $b.Add_Checked({ Show-PreviewImage }) }
(N 'PvRefresh').Add_Click({ Start-Preview })
(N 'PvNext').Add_Click({ Start-Preview ([Math]::Max(0, $script:pvAt) + 6) })
$win.Add_Closed({
    $script:pvTimer.Stop()
    if ($script:pvProc -and -not $script:pvProc.HasExited) { try { $script:pvProc.Kill() } catch { Add-SilentError $_ } }
    Remove-Item $script:pvDir -Recurse -Force -ErrorAction SilentlyContinue
})
(N 'SaveButton').Add_Click({
    Save-ClipSettings (Get-NewSettings); $script:dirty = $false
    if ($script:Embedded) { (N 'SaveButton').Content = 'Saved'; (N 'PreviewNote').Text = "Settings saved at $(Get-Date -Format 'h:mm:ss tt'). They apply to the next clips made." } else { $win.Close() }
})
(N 'SeatsButton').Add_Click({ try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'seats') } catch { Add-SilentError $_ }; if (-not $script:Embedded) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Clip-Seats.ps1')`"" } })
(N 'LookUse').Add_Click({
    $pick = Get-LookSelected
    if (-not $pick -or $pick -eq $script:LookNow) { return }
    if (-not (Save-SkinChoice $pick $null)) { (N 'LookNote').Text = 'That look could not be saved.'; return }
    if ($script:Embedded) {
        try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), 'restart-look'); (N 'LookUse').IsEnabled = $false; (N 'LookNote').Text = 'Opening Clip Studio in the new look...' }
        catch { Add-SilentError $_; (N 'LookNote').Text = 'The look is saved. Close and open Clip Studio to see it.' }
    } else { $script:LookNow = $pick; Update-LookButton; (N 'LookNote').Text = 'Saved. Clip Studio uses it the next time it opens.' }
})
(N 'LookDontAsk').Add_Click({
    $off = [bool](N 'LookDontAsk').IsChecked
    if (Save-SkinChoice '' (-not $off)) { (N 'LookNote').Text = $(if ($off) { 'Clip Studio will open without asking.' } else { 'Clip Studio will ask which look when it opens.' }) }
    else { (N 'LookNote').Text = 'That could not be saved.' }
})
(N 'CancelButton').Add_Click({ $win.Close() })
(N 'CloseButton').Add_Click({ $win.Close() })
# Calm (11-27): the longer sentences under the choices are shut until he asks for them. Nothing they sit under moves or changes.
$script:helpNotes = 'HelpShape', 'HelpWaits', 'HelpNeed', 'HelpTrim', 'HelpRxPic', 'HelpRxTop', 'HelpRxSide', 'HelpLow'
if ($c.Room) { (N 'HelpRxTop').ToolTip = (N 'HelpRxTop').Text; (N 'HelpRxTop').Text = "Who is on top when two faces are stacked. Same as the Designer's desk." }      # W-0560: short; the whole sentence is its tooltip
(N 'ShowHelp').Add_Click({ $v = if ((N 'ShowHelp').IsChecked) { 'Visible' } else { 'Collapsed' }; foreach ($n in $script:helpNotes) { (N $n).Visibility = $v } })
Update-LookButton
$win.Add_Loaded({ $win.Activate() | Out-Null; Start-Preview })
if ($script:Embedded) {
    # Hand the page's contents to the Clip Studio window; this script's own window is never shown.
    $root = N 'Root'; $panel = $root.Children[$root.Children.Count - 1]; $root.Children.Remove($panel)
    $panel.Children.RemoveAt(0)          # the page's own title bar and close button
    $panel.Margin = New-Object Windows.Thickness 0
    (N 'CancelButton').Visibility = 'Collapsed'
    (N 'Scroll').MaxHeight = [Math]::Max(420, [Windows.SystemParameters]::WorkArea.Height - 250)
    # any change makes the button say Save again
    $panel.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] { param($src, $e) if ($e.OriginalSource -ne (N 'SaveButton')) { (N 'SaveButton').Content = 'Save'; if (($e.OriginalSource -is [Windows.Controls.CheckBox] -and $e.OriginalSource.Name -ne 'LookDontAsk') -or ($e.OriginalSource -is [Windows.Controls.RadioButton] -and $e.OriginalSource.GroupName -notin 'pv', 'skinpick')) { $script:dirty = $true } } })
    $panel.AddHandler([Windows.Controls.TextBox]::TextChangedEvent, [Windows.Controls.TextChangedEventHandler] { param($src, $e) $script:dirty = $true; (N 'SaveButton').Content = 'Save' })
    $script:dirty = $false
    $script:PageContent = $panel
    function Enter-Page { if (-not (N 'PreviewImage').Source) { Start-Preview } }
    # Leaving the tab keeps what was changed here (the same path as the Save button), only when something was changed.
    function Save-IfChanged {
        if (-not $script:dirty) { return }
        try { Save-ClipSettings (Get-NewSettings); $script:dirty = $false; (N 'SaveButton').Content = 'Saved'; (N 'PreviewNote').Text = "Settings saved at $(Get-Date -Format 'h:mm:ss tt'). They apply to the next clips made." }
        catch { Add-SilentError $_; (N 'PreviewNote').Text = 'Your changes on this page could not be saved. Open Settings again and press Save.' }
    }
    function Leave-Page { Save-IfChanged }
    function Close-Page {
        Save-IfChanged
        $script:pvTimer.Stop()
        if ($script:pvProc -and -not $script:pvProc.HasExited) { try { $script:pvProc.Kill() } catch { Add-SilentError $_ } }
        Remove-Item $script:pvDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    return
}

# -Preview <file.png>: draw the window to a picture without showing it.
# -SaveTest <file.json>: write what Save would store to that file instead (does not touch settings.json).
if ($args -contains '-SaveTest') { [IO.File]::WriteAllText($args[($args.IndexOf('-SaveTest')) + 1], ((Get-NewSettings) | ConvertTo-Json)) }
if ($args -contains '-Preview') {
    $path = $args[($args.IndexOf('-Preview')) + 1]
    if ($args -contains '-Show') { $t = [string]$args[($args.IndexOf('-Show')) + 1]; ($pvButtons | Where-Object { $_.Tag -eq $t } | Select-Object -First 1).IsChecked = $true }
    Start-Preview; if ($script:pvProc) { [void]$script:pvProc.WaitForExit(120000) }; $script:pvTimer.Stop(); Show-PreviewImage
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen(); $rect = [Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)
    $dc.DrawRectangle((New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromRgb(0x2B, 0x3A, 0x67)), ([Windows.Media.Color]::FromRgb(0x8E, 0x4B, 0x7A)), 35), $null, $rect)
    $dc.DrawRectangle((New-Object Windows.Media.VisualBrush $root), $null, $rect); $dc.Close()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($path); try { $enc.Save($fs) } finally { $fs.Close() }
}
if (($args -contains '-Preview') -or ($args -contains '-SaveTest')) { return }
[void]$win.ShowDialog()
