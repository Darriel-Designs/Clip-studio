# My socials: one place for your handles. They are shown as a small tag on the clips Clip Studio makes,
# for the last few seconds or the whole clip. Saved to socials.json next to the scripts.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [socials] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$pageW = $(if ($c.Room) { 1100 } else { 900 }); $fieldH = $(if ($c.Room) { 44 } else { 34 })      # Control room: the page uses the width the window gives it (up to the 1340 of the content area less its margins), not a narrow column on the left; every other look keeps its width
$typeSub = $(if ($c.Room) { 'Type them as you want them shown' } else { 'Type them the way you want them shown. Only the ones you fill in appear on clips.' }); $typeSubTip = $(if ($c.Room) { ' ToolTip="Type them the way you want them shown. Only the ones you fill in appear on clips."' } else { '' })      # Control room: a short label, the whole sentence as the tooltip
$hints = @{ TikTok = '@yourname'; Instagram = '@yourname'; YouTube = '@yourchannel'; Twitch = 'yourname'; Kick = 'yourname'; X = '@yourname' }
$rows = ($script:SocialPlatforms | ForEach-Object {
@"
              <Grid Margin="0,0,0,8">
                <Grid.ColumnDefinitions><ColumnDefinition Width="104"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="$_" VerticalAlignment="Center" FontWeight="SemiBold"/>
                <Border Grid.Column="1" CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="$fieldH">
                  <TextBox x:Name="H_$_" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="40" ToolTip="For example $($hints[$_]). Leave empty to leave it out."/>
                </Border>
              </Grid>
"@ }) -join "`n"

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="My socials" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background></Border>
    <Grid x:Name="Page" Width="$pageW" Margin="26,20,26,22" HorizontalAlignment="Center" VerticalAlignment="Top">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="22"/><ColumnDefinition Width="430"/></Grid.ColumnDefinitions>

      <StackPanel Grid.Column="0">
        <TextBlock Text="Your handles" Style="{StaticResource Head}"/>
        <Border Style="{StaticResource Group}">
          <StackPanel>
$rows
            <Border Height="1" Background="$($c.Hair)" Margin="0,4,0,12"/>
            <TextBlock Text="Anything else (a Discord link, a schedule, a tagline)" Style="{StaticResource Sub}" Margin="0,0,0,6"/>
            <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="$fieldH">
              <TextBox x:Name="OtherBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="60"/>
            </Border>
          </StackPanel>
        </Border>
        <TextBlock Style="{StaticResource Sub}" Margin="4,10,4,0" LineHeight="18" Text="$typeSub"$typeSubTip/>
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
            <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="$fieldH" Margin="0,8,0,0">
              <TextBox x:Name="LeadBox" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" MaxLength="24"/>
            </Border>
          </StackPanel>
        </Border>

        <TextBlock Text="How it will read" Style="{StaticResource Head}" Margin="4,18,0,7"/>
        <Border CornerRadius="16" Background="$($c.Stage)" Padding="16,18" MinHeight="74">
          <WrapPanel x:Name="TagPanel" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <Button x:Name="SaveButton" Tag="&#xE74E;" Style="{StaticResource Blue}" Content="Save" Margin="0,14,0,0"/>
        <TextBlock x:Name="StatusText" Style="{StaticResource Sub}" Margin="4,10,4,0" LineHeight="18" Text=""/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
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
