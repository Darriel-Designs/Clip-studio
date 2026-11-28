# The folding glass side menu of Clip Studio: how it opens and folds, and the frost behind its names.
# Clip-Home.ps1 draws the menu (nine page buttons in order, with their counts and dots) and Theme.ps1 styles them; this file is only the motion and the frost,
# so a test can run them on a stand-in. Whether it is open or folded is kept by Skin-Picker.ps1 (Get-MenuFold, Save-MenuFold), beside the look.
#   Folded  56 wide: an icon for each page, its name in a tooltip.
#   Open   200 wide: icon, name and the count in brackets. It opens OVER the page: the page keeps the folded width as its left margin and never moves.
#   Motion  the width only, 180 ms, ease in and out (CubicEase). Nothing else in the menu is animated.
#   Frost   a blurred copy of the page under the menu (a VisualBrush with a small blur), drawn only while the menu is open; the see-through fill and the
#           hairline are in Clip-Home.ps1. If the blur ever costs the playback, Remove the frost rectangle there and the look stays.
# ASCII-only source.

$script:MenuFoldedW = 56
$script:MenuOpenW = 200
$script:MenuFoldMs = 180

function Get-MenuWidth([bool]$Open) { if ($Open) { return $script:MenuOpenW } else { return $script:MenuFoldedW } }

# Points the frost at the part of the page that lies under the menu. Call it after the menu is laid out and the frost is Visible.
function Update-MenuFrost($frost, $page) {
    if (-not $frost -or -not $page -or -not $frost.Fill) { return }
    try {
        $p = $frost.TransformToVisual($page).Transform([Windows.Point]::new(0, 0))
        $frost.Fill.Viewbox = [Windows.Rect]::new($p.X, $p.Y, [Math]::Max(1, $frost.ActualWidth), [Math]::Max(1, $frost.ActualHeight))
    } catch { Add-SilentError $_ }
}

# The menu in one state at once, with no motion (the first draw, a picture, a test).
function Set-MenuState($menu, $frost, $page, [bool]$Open) {
    $menu.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $null)
    $menu.Width = Get-MenuWidth $Open
    if ($frost) { $frost.Visibility = $(if ($Open) { 'Visible' } else { 'Collapsed' }) }
    if ($Open -and $frost) { try { $menu.UpdateLayout() } catch { Add-SilentError $_ }; Update-MenuFrost $frost $page }
}

# Opens or folds the menu with the one animation. $OnDone runs when the width has arrived. Returns the animation.
function Start-MenuFold($menu, $frost, $page, [bool]$Open, [scriptblock]$OnDone) {
    $to = Get-MenuWidth $Open
    if ($Open -and $frost) { $frost.Visibility = 'Visible'; try { $menu.UpdateLayout() } catch { Add-SilentError $_ }; Update-MenuFrost $frost $page }
    $anim = New-Object Windows.Media.Animation.DoubleAnimation
    $anim.From = [double]$(if ([double]::IsNaN($menu.Width)) { $menu.ActualWidth } else { $menu.Width }); $anim.To = [double]$to
    $anim.Duration = New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($script:MenuFoldMs))
    $ease = New-Object Windows.Media.Animation.CubicEase; $ease.EasingMode = 'EaseInOut'; $anim.EasingFunction = $ease
    $done = {
        $menu.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $null); $menu.Width = $to
        if ($frost -and -not $Open) { $frost.Visibility = 'Collapsed' }
        if ($OnDone) { & $OnDone }
    }.GetNewClosure()
    $anim.Add_Completed($done)
    $menu.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $anim)
    return $anim
}
