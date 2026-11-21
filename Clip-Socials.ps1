# My socials: one place for your handles. They are shown as a small tag on the clips Clip Studio makes,
# for the last few seconds or the whole clip. Saved to socials.json next to the scripts.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [socials] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

$light = $false
try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { Add-SilentError $_ }
if ($light) {
    $c = @{ Top = '#F9FFFFFF'; Bottom = '#F5EEF0F6'; Text = '#FF1D1D1F'; Sub = '#A61D1D1F'; Group = '#0D000000'; Hair = '#14000000'; Track = '#14000000'; SegOn = '#FFFFFFFF'; Field = '#FFFFFFFF'; FieldBorder = '#1F000000'; Sec = '#12000000'; SecBorder = '#14000000' }
} else {
    $c = @{ Top = '#F43A3A40'; Bottom = '#F419191D'; Text = '#FFFFFFFF'; Sub = '#C4FFFFFF'; Group = '#0FFFFFFF'; Hair = '#14FFFFFF'; Track = '#1AFFFFFF'; SegOn = '#40FFFFFF'; Field = '#38000000'; FieldBorder = '#30FFFFFF'; Sec = '#26FFFFFF'; SecBorder = '#38FFFFFF' }
}
$hints = @{ TikTok = '@yourname'; Instagram = '@yourname'; YouTube = '@yourchannel'; Twitch = 'yourname'; Kick = 'yourname'; X = '@yourname' }
$rows = ($script:SocialPlatforms | ForEach-Object {
@"
              <Grid Margin="0,0,0,8">
                <Grid.ColumnDefinitions><ColumnDefinition Width="104"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="$_" VerticalAlignment="Center" FontWeight="SemiBold"/>
                <Border Grid.Column="1" CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="34">
                  <TextBox x:Name="H_$_" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="40" ToolTip="For example $($hints[$_]). Leave empty to leave it out."/>
                </Border>
              </Grid>
"@ }) -join "`n"

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="My socials" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Head" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="Margin" Value="4,0,0,7"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
    <Style x:Key="Group" TargetType="Border"><Setter Property="CornerRadius" Value="16"/><Setter Property="Background" Value="$($c.Group)"/><Setter Property="Padding" Value="16,14"/></Style>
    <Style x:Key="Pill" TargetType="Button">
      <Setter Property="Height" Value="38"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$($c.Sec)"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Grid x:Name="g">
          <Border x:Name="b" CornerRadius="19" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="14,0,14,1"/>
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
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background></Border>
    <Grid x:Name="Page" Width="900" Margin="26,20,26,22" HorizontalAlignment="Center" VerticalAlignment="Top">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="22"/><ColumnDefinition Width="430"/></Grid.ColumnDefinitions>

      <StackPanel Grid.Column="0">
        <TextBlock Text="Your handles" Style="{StaticResource Head}"/>
        <Border Style="{StaticResource Group}">
          <StackPanel>
$rows
            <Border Height="1" Background="$($c.Hair)" Margin="0,4,0,12"/>
            <TextBlock Text="Anything else (a Discord link, a schedule, a tagline)" Style="{StaticResource Sub}" Margin="0,0,0,6"/>
            <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="34">
              <TextBox x:Name="OtherBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="60"/>
            </Border>
          </StackPanel>
        </Border>
        <TextBlock Style="{StaticResource Sub}" Margin="4,10,4,0" LineHeight="18" Text="Type them the way you want them shown. Only the ones you fill in appear on clips."/>
      </StackPanel>

      <StackPanel Grid.Column="2">
        <TextBlock Text="Tag on your clips" Style="{StaticResource Head}"/>
        <Border Style="{StaticResource Group}">
          <StackPanel>
            <TextBlock Text="When to show it"/>
            <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,8,0,0">
              <UniformGrid Rows="1">
                <RadioButton x:Name="ShowEnd" GroupName="show" Tag="end" Content="At the end" Style="{StaticResource Seg}"/>
                <RadioButton x:Name="ShowWhole" GroupName="show" Tag="whole" Content="Whole clip" Style="{StaticResource Seg}"/>
                <RadioButton x:Name="ShowOff" GroupName="show" Tag="off" Content="Off" Style="{StaticResource Seg}"/>
              </UniformGrid>
            </Border>
            <Grid Margin="0,12,0,0" x:Name="SecondsRow">
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <TextBlock Text="Seconds at the end" VerticalAlignment="Center"/>
              <Border Grid.Column="1" CornerRadius="12" Background="$($c.Track)" Padding="3">
                <StackPanel Orientation="Horizontal">
                  <RadioButton x:Name="Sec3" GroupName="secs" Tag="3" Content="3" Style="{StaticResource Seg}" MinWidth="44"/>
                  <RadioButton x:Name="Sec4" GroupName="secs" Tag="4" Content="4" Style="{StaticResource Seg}" MinWidth="44"/>
                  <RadioButton x:Name="Sec6" GroupName="secs" Tag="6" Content="6" Style="{StaticResource Seg}" MinWidth="44"/>
                  <RadioButton x:Name="Sec8" GroupName="secs" Tag="8" Content="8" Style="{StaticResource Seg}" MinWidth="44"/>
                </StackPanel>
              </Border>
            </Grid>
            <Border Height="1" Background="$($c.Hair)" Margin="0,12"/>
            <TextBlock Text="Where on the screen"/>
            <Border CornerRadius="12" Background="$($c.Track)" Padding="3" Margin="0,8,0,0">
              <UniformGrid Rows="1">
                <RadioButton x:Name="PosBottom" GroupName="pos" Tag="bottom" Content="Bottom" Style="{StaticResource Seg}"/>
                <RadioButton x:Name="PosTop" GroupName="pos" Tag="top" Content="Top" Style="{StaticResource Seg}"/>
              </UniformGrid>
            </Border>
            <Border Height="1" Background="$($c.Hair)" Margin="0,12"/>
            <TextBlock Text="Words in front (for example Follow, or More on)"/>
            <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="34" Margin="0,8,0,0">
              <TextBox x:Name="LeadBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="24"/>
            </Border>
          </StackPanel>
        </Border>

        <TextBlock Text="How it will read" Style="{StaticResource Head}" Margin="4,18,0,7"/>
        <Border CornerRadius="16" Background="#FF0B0B0D" Padding="16,18" MinHeight="74">
          <WrapPanel x:Name="TagPanel" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <Button x:Name="SaveButton" Style="{StaticResource Blue}" Content="Save" Margin="0,14,0,0"/>
        <TextBlock x:Name="StatusText" Style="{StaticResource Sub}" Margin="4,10,4,0" LineHeight="18" Text=""/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
"@

$win = [Windows.Markup.XamlReader]::Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
$showNames = 'ShowEnd', 'ShowWhole', 'ShowOff'; $secNames = 'Sec3', 'Sec4', 'Sec6', 'Sec8'; $posNames = 'PosBottom', 'PosTop'
$script:loading = $false; $script:dirty = $false
function Read-Form {
    $o = Get-Socials
    foreach ($p in $script:SocialPlatforms) { $o.handles[$p] = ([string](N "H_$p").Text).Trim() }
    $o.other = ([string](N 'OtherBox').Text).Trim(); $o.lead = ([string](N 'LeadBox').Text).Trim()
    foreach ($n in $showNames) { if ((N $n).IsChecked) { $o.show = [string](N $n).Tag } }
    foreach ($n in $secNames) { if ((N $n).IsChecked) { $o.seconds = [int](N $n).Tag } }
    foreach ($n in $posNames) { if ((N $n).IsChecked) { $o.position = [string](N $n).Tag } }
    return $o
}
function Show-Form {
    $script:loading = $true
    $o = Get-Socials
    foreach ($p in $script:SocialPlatforms) { (N "H_$p").Text = [string]$o.handles[$p] }
    (N 'OtherBox').Text = [string]$o.other; (N 'LeadBox').Text = [string]$o.lead
    foreach ($n in $showNames) { (N $n).IsChecked = ([string](N $n).Tag -eq [string]$o.show) }
    if (-not ($showNames | Where-Object { (N $_).IsChecked })) { (N 'ShowEnd').IsChecked = $true }
    $best = $secNames | Sort-Object { [Math]::Abs([int](N $_).Tag - [int]$o.seconds) } | Select-Object -First 1; (N $best).IsChecked = $true
    foreach ($n in $posNames) { (N $n).IsChecked = ([string](N $n).Tag -eq [string]$o.position) }
    if (-not ($posNames | Where-Object { (N $_).IsChecked })) { (N 'PosBottom').IsChecked = $true }
    Update-Preview
    $script:loading = $false; $script:dirty = $false
}
function Update-Preview {
    $o = Read-Form; $tag = Get-SocialTag $o -EvenIfOff
    $panel = N 'TagPanel'; $panel.Children.Clear()
    $word = { param([string]$t, [double]$left = 0) $tb = New-Object Windows.Controls.TextBlock; $tb.Text = $t; $tb.Foreground = [Windows.Media.Brushes]::White; $tb.FontFamily = 'Arial Black'; $tb.FontSize = 15; $tb.VerticalAlignment = 'Center'; $tb.Margin = New-Object Windows.Thickness $left, 3, 0, 3; [void]$panel.Children.Add($tb) }
    if (-not $tag) { & $word 'Fill in at least one handle to see the tag.' }
    else {
        if ($o.lead) { & $word ([string]$o.lead) }
        foreach ($x in @(Get-SocialParts $o)) {
            # the same drawing that goes on the video, shown here as a shape
            $path = New-Object Windows.Shapes.Path; $path.Fill = [Windows.Media.Brushes]::White; $path.Width = 19; $path.Height = 19; $path.Stretch = 'Uniform'; $path.VerticalAlignment = 'Center'; $path.Margin = New-Object Windows.Thickness 14, 3, 5, 3
            try { $path.Data = [Windows.Media.Geometry]::Parse('F1 ' + ((($x.Logo -replace 'm', 'M') -replace 'l', 'L') -replace 'b', 'C')) } catch { Add-SilentError $_ }
            $grp = New-Object Windows.Controls.StackPanel; $grp.Orientation = 'Horizontal'; [void]$grp.Children.Add($path)      # logo and handle stay together when the line wraps
            $ht = New-Object Windows.Controls.TextBlock; $ht.Text = [string]$x.Handle; $ht.Foreground = [Windows.Media.Brushes]::White; $ht.FontFamily = 'Arial Black'; $ht.FontSize = 15; $ht.VerticalAlignment = 'Center'
            [void]$grp.Children.Add($ht); [void]$panel.Children.Add($grp)
        }
        if ($o.other) { & $word ([string]$o.other) 14 }
    }
    $panel.Opacity = if ($tag -and [string]$o.show -ne 'off') { 1.0 } else { 0.45 }
    (N 'SecondsRow').Opacity = if ([string]$o.show -eq 'end') { 1.0 } else { 0.4 }; (N 'SecondsRow').IsEnabled = ([string]$o.show -eq 'end')
    if (-not $script:loading) { $script:dirty = $true; (N 'StatusText').Text = 'Not saved yet.' }
}
function Save-Form {
    $o = Read-Form; Save-Socials $o; $script:dirty = $false
    $tag = Get-SocialTag $o
    Write-Log "socials saved (tag: $(if ($tag) { [string]$o.show } else { 'nothing shown' }))"
    (N 'StatusText').Text = if (-not (Get-SocialTag $o -EvenIfOff)) { 'Saved. No handles are filled in, so nothing is shown on clips.' }
                            elseif ([string]$o.show -eq 'off') { 'Saved. The tag is off, so clips are made without it.' }
                            else { 'Saved. Clips made from now on carry this tag. To add it to a clip you already made, make that clip again (Make clip, or Ask for changes).' }
}
foreach ($p in $script:SocialPlatforms) { (N "H_$p").Add_TextChanged({ if (-not $script:loading) { Update-Preview } }) }
foreach ($n in 'OtherBox', 'LeadBox') { (N $n).Add_TextChanged({ if (-not $script:loading) { Update-Preview } }) }
foreach ($n in ($showNames + $secNames + $posNames)) { (N $n).Add_Click({ Update-Preview }) }
(N 'SaveButton').Add_Click({ Save-Form })
Show-Form; (N 'StatusText').Text = ''

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { Show-Form; (N 'StatusText').Text = '' }
    function Leave-Page { if ($script:dirty) { Save-Form } }      # leaving the tab keeps what you typed
    function Close-Page { if ($script:dirty) { try { Save-Form } catch { Add-SilentError $_ } } }
    return
}
if ($Preview) {
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    return
}
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
[void]$win.ShowDialog()
