# The folding glass side menu of Clip Studio: how it opens and folds, and the frost behind its names.
# Clip-Home.ps1 draws the menu (nine page buttons in order, with their counts and dots) and Theme.ps1 styles them; this file is only the motion and the frost,
# so a test can run them on a stand-in. Whether it is open or folded is kept by Skin-Picker.ps1 (Get-MenuFold, Save-MenuFold), beside the look.
#   Folded  56 wide: an icon for each page, its name in a tooltip.
#   Open   200 wide: icon, name and the count in brackets. It opens OVER the page: the page keeps the folded width as its left margin and never moves.
#   Motion  the width, 180 ms, ease in and out (CubicEase). In the Control room look one more thing moves: the mark of the page he is on (below).
#   Mark    CONTROL ROOM only: the gold edge and warm fill of the current page are ONE element (MenuMark in Clip-Home.ps1) that slides vertically from the old page's row to the
#           new one, 220 ms, ease in and out (CubicEase: a fast middle, a settle, no overshoot). The first time it is shown it is simply in place; a page with no menu row hides it.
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
# ---- The sliding mark (Control room only) ----
$script:MenuSlideMs = 220

# Where the mark must sit for a row: the row's top and its height, in the coordinates of $ref (the grid the mark lives in). $null when the row has not been laid out yet.
function Get-MenuMarkTarget($row, $ref) {
    if (-not $row -or -not $ref) { return $null }
    try {
        if ($row.ActualHeight -le 0) { return $null }
        $p = $row.TransformToAncestor($ref).Transform([Windows.Point]::new(0, 0))
        return [pscustomobject]@{ Y = [double]$p.Y; H = [double]$row.ActualHeight }
    } catch { Add-SilentError $_; return $null }
}

# The one slide: from one offset to another, 220 ms, ease in and out. A cubic ease in and out cannot pass its end: no bounce, no overshoot.
function New-MenuSlideAnimation([double]$From, [double]$To) {
    $anim = New-Object Windows.Media.Animation.DoubleAnimation
    $anim.From = $From; $anim.To = $To
    $anim.Duration = New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($script:MenuSlideMs))
    $ease = New-Object Windows.Media.Animation.CubicEase; $ease.EasingMode = 'EaseInOut'; $anim.EasingFunction = $ease
    return $anim
}

# Puts the mark on a row. $row $null: the page has no menu row, the mark is hidden. The first time (the mark is not visible yet) it is placed with no motion; after that,
# when $Animate, it slides from where it is now (even half way along an earlier slide) to the new row. The mark is a Grid with a TranslateTransform as its RenderTransform;
# its Tag holds the offset it is going to. Returns the animation when one was started, else $null.
function Set-MenuMark($mark, $row, $ref, [bool]$Animate) {
    if (-not $mark) { return $null }
    if (-not $row) {
        $mark.RenderTransform.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $null)
        $mark.Visibility = 'Collapsed'; $mark.Tag = $null
        return $null
    }
    $t = Get-MenuMarkTarget $row $ref
    if (-not $t) { return $null }
    $tt = $mark.RenderTransform
    if ($tt -isnot [Windows.Media.TranslateTransform]) { $tt = New-Object Windows.Media.TranslateTransform; $mark.RenderTransform = $tt }
    $mark.Height = $t.H
    if ($mark.Visibility -eq 'Visible' -and $null -ne $mark.Tag -and [Math]::Abs([double]$mark.Tag - $t.Y) -lt 0.5) { return $null }      # already there, or already on its way there
    $first = ($mark.Visibility -ne 'Visible' -or $null -eq $mark.Tag)
    $from = [double]$tt.Y
    $mark.Tag = [double]$t.Y; $mark.Visibility = 'Visible'
    if ($first -or -not $Animate -or [Math]::Abs($from - $t.Y) -lt 0.5) {
        $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $null); $tt.Y = $t.Y
        return $null
    }
    $to = [double]$t.Y
    $anim = New-MenuSlideAnimation $from $to
    $anim.Add_Completed({ if ($null -ne $mark.Tag -and [Math]::Abs([double]$mark.Tag - $to) -lt 0.5) { $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $null); $tt.Y = $to } }.GetNewClosure())
    $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $anim)
    return $anim
}
