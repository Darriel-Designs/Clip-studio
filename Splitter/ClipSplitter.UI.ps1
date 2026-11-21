# Clip Studio - glass-style windows (WPF). ASCII-only source; glyphs are written as character codes.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:GlassTones = @{
  accent  = @('#FF44A4FF', '#FF5E5CE6')
  success = @('#FF3DDC84', '#FF12A150')
  warning = @('#FFFFB84D', '#FFFF8A00')
  error   = @('#FFFF7468', '#FFE5352B')
}
$script:Glyph = @{ Cut = 0xE8C6; Check = 0xE73E; Warning = 0xE7BA; Error = 0xEA39; Video = 0xE714; Info = 0xE946 }

function Get-GlassPalette {
  $light = $false
  try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { }
  if ($light) {
    return @{ Top = '#F7FFFFFF'; Bottom = '#F2EEF0F6'; Text = '#FF1D1D1F'; Sub = '#B31D1D1F'; Chip = '#0F000000'; Rim1 = '#FFFFFFFF'; Rim2 = '#40FFFFFF'; Sheen = '#99FFFFFF'; Track = '#1F000000'; Sec = '#12000000'; SecBorder = '#14000000'; SecText = '#FF1D1D1F' }
  }
  return @{ Top = '#F03C3C42'; Bottom = '#F01A1A1E'; Text = '#FFFFFFFF'; Sub = '#B8FFFFFF'; Chip = '#14FFFFFF'; Rim1 = '#80FFFFFF'; Rim2 = '#12FFFFFF'; Sheen = '#26FFFFFF'; Track = '#24FFFFFF'; Sec = '#1FFFFFFF'; SecBorder = '#2EFFFFFF'; SecText = '#FFFFFFFF' }
}

function Pump-UI {
  [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Background)
}

function ConvertTo-XmlText([string]$s) { if (-not $s) { return '' }; return [Security.SecurityElement]::Escape($s).Replace("`r", '').Replace("`n", '&#10;') }

function New-GlassWindow {
  param([string]$Title, [string]$Body, [string]$Detail, [int]$Glyph = 0xE8C6, [string]$Tone = 'accent',
        [string]$Primary, [string]$Secondary, [switch]$Progress, [string]$IconPath)
  $p = Get-GlassPalette
  $t = $script:GlassTones[$Tone]; if (-not $t) { $t = $script:GlassTones.accent }
  $a = $script:GlassTones.accent
  $g = '&#x{0:X};' -f $Glyph
  $visBody   = if ($Body)      { 'Visible' } else { 'Collapsed' }
  $visDetail = if ($Detail)    { 'Visible' } else { 'Collapsed' }
  $visProg   = if ($Progress)  { 'Visible' } else { 'Collapsed' }
  $visPri    = if ($Primary)   { 'Visible' } else { 'Collapsed' }
  $visSec    = if ($Secondary) { 'Visible' } else { 'Collapsed' }
  $secMargin = if ($Primary)   { '0,0,6,0' } else { '0' }
  $priMargin = if ($Secondary) { '6,0,0,0' } else { '0' }

  $xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip Studio" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" Topmost="True" ShowInTaskbar="True"
        FontFamily="Segoe UI Variable Display, Segoe UI" Foreground="$($p.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Pill" TargetType="Button">
      <Setter Property="Height" Value="44"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid>
              <Border x:Name="b" CornerRadius="22" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
              <Border CornerRadius="22" IsHitTestVisible="False">
                <Border.Background>
                  <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                    <GradientStop Color="#38FFFFFF" Offset="0"/>
                    <GradientStop Color="#00FFFFFF" Offset="0.55"/>
                  </LinearGradientBrush>
                </Border.Background>
              </Border>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,0,0,1"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.66"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root" Margin="46" RenderTransformOrigin="0.5,0.5">
    <Grid.RenderTransform><ScaleTransform x:Name="Sc" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
    <Grid.Triggers>
      <EventTrigger RoutedEvent="FrameworkElement.Loaded">
        <BeginStoryboard>
          <Storyboard>
            <DoubleAnimation Storyboard.TargetName="Root" Storyboard.TargetProperty="Opacity" From="0" To="1" Duration="0:0:0.20"/>
            <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleX" From="0.93" To="1" Duration="0:0:0.30">
              <DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction>
            </DoubleAnimation>
            <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleY" From="0.93" To="1" Duration="0:0:0.30">
              <DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction>
            </DoubleAnimation>
          </Storyboard>
        </BeginStoryboard>
      </EventTrigger>
    </Grid.Triggers>

    <!-- glass card -->
    <Border CornerRadius="32" Width="420">
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
          <GradientStop Color="$($p.Top)" Offset="0"/>
          <GradientStop Color="$($p.Bottom)" Offset="1"/>
        </LinearGradientBrush>
      </Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="46" ShadowDepth="16" Direction="270" Opacity="0.5" Color="#000000"/></Border.Effect>
    </Border>
    <!-- soft tinted glow behind the icon -->
    <Ellipse Width="300" Height="170" VerticalAlignment="Top" Margin="0,-30,0,0" IsHitTestVisible="False" Opacity="0.30">
      <Ellipse.Fill>
        <RadialGradientBrush>
          <GradientStop Color="$($t[0])" Offset="0"/>
          <GradientStop Color="#00000000" Offset="1"/>
        </RadialGradientBrush>
      </Ellipse.Fill>
      <Ellipse.Clip><RectangleGeometry Rect="0,30,300,140"/></Ellipse.Clip>
    </Ellipse>
    <!-- top sheen -->
    <Border CornerRadius="32" IsHitTestVisible="False">
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
          <GradientStop Color="$($p.Sheen)" Offset="0"/>
          <GradientStop Color="#00FFFFFF" Offset="0.42"/>
        </LinearGradientBrush>
      </Border.Background>
    </Border>
    <!-- specular rim -->
    <Border CornerRadius="32" BorderThickness="1.2" IsHitTestVisible="False">
      <Border.BorderBrush>
        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
          <GradientStop Color="$($p.Rim1)" Offset="0"/>
          <GradientStop Color="$($p.Rim2)" Offset="0.4"/>
          <GradientStop Color="$($p.Rim2)" Offset="0.75"/>
          <GradientStop Color="$($p.Rim1)" Offset="1"/>
        </LinearGradientBrush>
      </Border.BorderBrush>
    </Border>

    <StackPanel Margin="30,34,30,26" Width="360">
      <Grid Width="72" Height="72" HorizontalAlignment="Center">
        <Border CornerRadius="20">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0.4,1">
              <GradientStop Color="$($t[0])" Offset="0"/>
              <GradientStop Color="$($t[1])" Offset="1"/>
            </LinearGradientBrush>
          </Border.Background>
          <Border.Effect><DropShadowEffect BlurRadius="22" ShadowDepth="7" Direction="270" Opacity="0.5" Color="$($t[1])"/></Border.Effect>
        </Border>
        <Border CornerRadius="20" BorderThickness="1" BorderBrush="#59FFFFFF">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
              <GradientStop Color="#4DFFFFFF" Offset="0"/>
              <GradientStop Color="#00FFFFFF" Offset="0.5"/>
            </LinearGradientBrush>
          </Border.Background>
        </Border>
        <TextBlock Text="$g" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="31" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
      </Grid>

      <TextBlock x:Name="TitleText" Text="$(ConvertTo-XmlText $Title)" FontSize="21" FontWeight="SemiBold" TextAlignment="Center" TextWrapping="Wrap" Margin="0,20,0,0"/>
      <TextBlock x:Name="BodyText" Text="$(ConvertTo-XmlText $Body)" Visibility="$visBody" FontSize="14.5" LineHeight="21" Foreground="$($p.Sub)" TextAlignment="Center" TextWrapping="Wrap" Margin="4,8,4,0"/>

      <Border Visibility="$visDetail" CornerRadius="13" Background="$($p.Chip)" Padding="14,9" Margin="0,18,0,0">
        <TextBlock x:Name="DetailText" Text="$(ConvertTo-XmlText $Detail)" FontSize="12.5" LineHeight="18" Foreground="$($p.Sub)" TextAlignment="Center" TextWrapping="Wrap"/>
      </Border>

      <StackPanel Visibility="$visProg" Margin="0,22,0,0">
        <Grid Height="8">
          <Border CornerRadius="4" Background="$($p.Track)"/>
          <Border x:Name="Fill" CornerRadius="4" HorizontalAlignment="Left" Width="0">
            <Border.Background>
              <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                <GradientStop Color="$($a[0])" Offset="0"/>
                <GradientStop Color="$($a[1])" Offset="1"/>
              </LinearGradientBrush>
            </Border.Background>
          </Border>
        </Grid>
        <Grid Margin="0,10,0,0">
          <TextBlock x:Name="StatusText" Text="" FontSize="12.5" Foreground="$($p.Sub)" HorizontalAlignment="Left"/>
          <TextBlock x:Name="PercentText" Text="" FontSize="12.5" Foreground="$($p.Sub)" HorizontalAlignment="Right"/>
        </Grid>
      </StackPanel>

      <UniformGrid Rows="1" Margin="0,24,0,0">
        <Button x:Name="SecondaryButton" Style="{StaticResource Pill}" Content="$(ConvertTo-XmlText $Secondary)" Visibility="$visSec" IsCancel="True"
                Background="$($p.Sec)" BorderBrush="$($p.SecBorder)" Foreground="$($p.SecText)" Margin="$secMargin"/>
        <Button x:Name="PrimaryButton" Style="{StaticResource Pill}" Content="$(ConvertTo-XmlText $Primary)" Visibility="$visPri" IsDefault="True"
                BorderBrush="#40FFFFFF" Foreground="White" Margin="$priMargin">
          <Button.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
              <GradientStop Color="#FF2F9BFF" Offset="0"/>
              <GradientStop Color="#FF0A6BEB" Offset="1"/>
            </LinearGradientBrush>
          </Button.Background>
        </Button>
      </UniformGrid>
    </StackPanel>
  </Grid>
</Window>
"@
  $win = [Windows.Markup.XamlReader]::Parse($xaml)
  if ($IconPath -and (Test-Path $IconPath)) { try { $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$IconPath) } catch { } }
  $win.FindName('Root').Add_MouseLeftButtonDown({ param($s, $e) try { [Windows.Window]::GetWindow($s).DragMove() } catch { } })
  $win.FindName('PrimaryButton').Add_Click({ param($s, $e) $w = [Windows.Window]::GetWindow($s); $w.Tag = 'Primary'; if ($w.Title -ne 'Clip Studio - Working') { $w.Close() } })
  $win.FindName('SecondaryButton').Add_Click({ param($s, $e) $w = [Windows.Window]::GetWindow($s); $w.Tag = 'Secondary'; if ($w.Title -ne 'Clip Studio - Working') { $w.Close() } })
  $win.Add_Loaded({ param($s, $e) $s.Activate() | Out-Null })
  return $win
}

# Modal dialog. Returns 'Primary' or 'Secondary'.
function Show-GlassDialog {
  param([string]$Title, [string]$Body, [string]$Detail, [int]$Glyph = 0xE8C6, [string]$Tone = 'accent',
        [string]$Primary = 'OK', [string]$Secondary, [string]$IconPath)
  $win = New-GlassWindow -Title $Title -Body $Body -Detail $Detail -Glyph $Glyph -Tone $Tone -Primary $Primary -Secondary $Secondary -IconPath $IconPath
  [void]$win.ShowDialog()
  if ($win.Tag -eq 'Primary') { return 'Primary' } else { return 'Secondary' }
}

# Non-modal progress window. Call Set-GlassProgress often; it keeps the window responsive.
function Start-GlassProgress {
  param([string]$Title, [string]$Body, [string]$IconPath)
  $win = New-GlassWindow -Title $Title -Body $Body -Glyph $script:Glyph.Cut -Secondary 'Cancel' -Progress -IconPath $IconPath
  $win.Title = 'Clip Studio - Working'
  $win.Topmost = $false
  $win.Show(); Pump-UI
  return $win
}
function Set-GlassProgress($win, [double]$Fraction, [string]$Status) {
  if (-not $win) { return }
  $f = [Math]::Max(0, [Math]::Min(1, $Fraction))
  $win.FindName('Fill').Width = 360 * $f
  $win.FindName('PercentText').Text = ('{0:N0}%' -f ($f * 100))
  if ($Status) { $win.FindName('StatusText').Text = $Status }
  Pump-UI
}
function Test-GlassCancelled($win) { return ($win -and $win.Tag -eq 'Secondary') }
function Stop-GlassProgress($win) { if ($win) { $win.Title = 'Clip Studio'; $win.Close(); Pump-UI } }

# Render a window to a PNG without showing it (for checking the design).
function Save-GlassPreview($win, [string]$Path) {
  $root = $win.Content
  $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
  $sz = $root.DesiredSize
  $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
  $dv = New-Object Windows.Media.DrawingVisual
  $dc = $dv.RenderOpen()
  $bg = New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromRgb(0x2B, 0x3A, 0x67)), ([Windows.Media.Color]::FromRgb(0x8E, 0x4B, 0x7A)), 35
  $rect = [Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)
  $dc.DrawRectangle($bg, $null, $rect)
  $dc.DrawRectangle((New-Object Windows.Media.VisualBrush $root), $null, $rect)
  $dc.Close()
  $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
  $rtb.Render($dv)
  $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
  $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
  $fs = [IO.File]::Create($Path); try { $enc.Save($fs) } finally { $fs.Close() }
}
