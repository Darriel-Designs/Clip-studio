# The Resolve tab: DaVinci Resolve's own window, fitted into Clip Studio's page area.
# It only ever moves Resolve's window and brings it to the front. Resolve is never started, closed, or sent anything.
#   - tab pressed, Resolve open: its window is fitted to the area under the tab bar and brought to the front. While the tab
#     is shown, when the Clip Studio window moves or changes size the window is fitted again.
#   - Resolve not open: one line says so, and nothing else.
#   - another tab pressed: Clip Studio's window comes back to the front. Resolve is left where it is.
# ASCII-only source.
param([switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Theme.ps1')
. (Join-Path $PSScriptRoot 'Resolve-Window.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$c = Get-ClipTheme
$noteLook = $(if ($c.Room) { 'FontSize="' + $c.FsSmall + '" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="0,2,0,0"' } else { 'FontSize="15" HorizontalAlignment="Center" VerticalAlignment="Center"' })      # Control room: the one line sits at the page's top left, as a small label

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Resolve" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root" Width="1164" Height="480">
    <TextBlock x:Name="NotOpen" Text="DaVinci Resolve is not open." $noteLook Foreground="$($c.Sub)" Visibility="Collapsed"/>
  </Grid>
</Window>
"@
$win = $global:ClipXaml.Parse($xaml)
$root = $win.Content; $win.Content = $null
$script:PageContent = $root
$notOpen = $win.FindName('NotOpen')

$script:active = $false; $script:fitKey = ''
function Write-ResolveLog([string]$m) { try { Add-Content -Path (Join-Path $PSScriptRoot 'ClipHotkeys.log') -Value ("{0}  [resolve] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

# The part of the window Resolve fills: the scrolling area the pages sit in (it is the page area under the tab bar), else the
# element the page sits in, else the page itself.
function Get-AreaElement {
    $e = [Windows.Media.VisualTreeHelper]::GetParent($root)
    $first = $e
    while ($e) {
        if ($e -is [Windows.Controls.ScrollViewer]) { return $e }
        $e = [Windows.Media.VisualTreeHelper]::GetParent($e)
    }
    if ($first) { return $first }
    return $root
}
# That area on the screen, in device pixels: its top left (PointToScreen already gives device pixels) and its size in
# device-independent units times the window's pixel scale. $null while the window is hidden or has no size yet.
function Get-AreaRectPx {
    $el = Get-AreaElement
    try { $el.UpdateLayout() } catch { Add-SilentError $_ }
    $src = [Windows.PresentationSource]::FromVisual($el)
    if (-not $src -or $el.ActualWidth -lt 2 -or $el.ActualHeight -lt 2) { return $null }
    $m = $src.CompositionTarget.TransformToDevice
    $p = $el.PointToScreen([Windows.Point]::new(0, 0))
    return [pscustomobject]@{ X = [int][Math]::Round($p.X); Y = [int][Math]::Round($p.Y); W = [int][Math]::Round($el.ActualWidth * $m.M11); H = [int][Math]::Round($el.ActualHeight * $m.M22) }
}
function Get-AppWindow { return [Windows.Window]::GetWindow($root) }

# Look for Resolve; fit it to the area when it is open. $Front also brings it to the front (when the tab is pressed or Resolve
# has just been opened). Without $Front it is fitted again only when the area has changed, so a window moved by hand is left alone.
function Update-ResolveFit([switch]$Front) {
    $rw = Find-ResolveWindow
    if (-not $rw) { $notOpen.Visibility = 'Visible'; $script:fitKey = ''; return $false }
    $notOpen.Visibility = 'Collapsed'
    $app = Get-AppWindow
    if (-not $app -or $app.WindowState -eq 'Minimized') { return $true }
    $a = Get-AreaRectPx; if (-not $a) { return $true }
    $key = "$($rw.Handle)|$($a.X)|$($a.Y)|$($a.W)|$($a.H)"
    $fresh = ($key -ne $script:fitKey)
    if ($fresh -or $Front) { [void](Move-WindowTo $rw.Handle $a.X $a.Y $a.W $a.H); $script:fitKey = $key }
    if ($Front) { [void](Show-WindowFront $rw.Handle) }
    if ($fresh) { Write-ResolveLog "DaVinci Resolve was brought in under the tabs." }
    return $true
}

$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(400)
$timer.Add_Tick({
    if (-not $script:active) { return }
    try {
        $was = $notOpen.Visibility
        [void](Update-ResolveFit -Front:($was -eq 'Visible'))      # Resolve opened while the tab is shown: bring it forward once
    } catch { Add-SilentError $_ }
})

if ($Embedded) {
    function Enter-Page {
        $script:active = $true; $script:fitKey = ''
        [void](Update-ResolveFit -Front)
        $timer.Start()
    }
    # Leaving the tab: Clip Studio's window comes back to the front. Resolve is left where it is.
    function Leave-Page {
        $script:active = $false; $timer.Stop()
        try { $app = Get-AppWindow; if ($app) { [void]$app.Activate(); [void](Show-WindowFront ([Windows.Interop.WindowInteropHelper]::new($app).Handle)) } } catch { Add-SilentError $_ }
    }
    function Close-Page { $script:active = $false; $timer.Stop() }
    return
}
# On its own the page has nothing to show but the one line.
$null = Update-ResolveFit
$win.Content = $root; [void]$win.ShowDialog()
