# The organize pass (11-27), Worker M's pages: Library (Finished and All clips) and Found clips.
# Input on the left, the result in the middle, details in an inspector on the right; one main action; the rest under More or in a tab.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up: the pages are loaded as the shell loads them (embedded) and read; nothing is made, posted or sent.
# ASCII-only source.
Write-Output 'Organize pass (Library and Found clips):'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }

function New-OrgPage([string]$file) {
    $path = Join-Path $root $file
    $m = New-Module -Name ('OrgTest_' + [Guid]::NewGuid().ToString('N')) -ArgumentList $path -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
    return [pscustomobject]@{ Mod = $m; Content = (& $m { $script:PageContent }) }
}
function Find-OrgName($page, [string]$name) { return (& $page.Mod { param($n) $win.FindName($n) } $name) }
function Get-OrgInside($start) {
    $out = New-Object Collections.ArrayList; $stack = New-Object Collections.Stack; $stack.Push($start)
    while ($stack.Count) { $e = $stack.Pop(); [void]$out.Add($e); if ($e -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } } }
    return $out
}
function Get-OrgFoldNames($page, [string]$fold) {
    $exp = Find-OrgName $page $fold; if (-not $exp -or $exp -isnot [Windows.Controls.Expander]) { throw "no fold called $fold" }
    if ($exp.IsExpanded) { throw "$fold is open at first" }
    return @(Get-OrgInside $exp.Content | ForEach-Object { if ($_ -is [Windows.FrameworkElement]) { $_.Name } } | Where-Object { $_ })
}
function Test-OrgVisible($page, [string]$name) {
    # shown on first view: not collapsed itself and none of its ancestors collapsed, and not inside a shut fold
    $e = Find-OrgName $page $name; if (-not $e) { throw "no $name" }
    for ($p = $e; $p; $p = [Windows.LogicalTreeHelper]::GetParent($p)) { if ($p -is [Windows.UIElement] -and $p.Visibility -ne 'Visible') { return $false }; if ($p -is [Windows.Controls.Expander] -and -not $p.IsExpanded) { return $false } }
    return $true
}

Check 'Finished: one main action in view (Ready to post), the others are under More, shut at first, and the tabs are Info, Checks and Changes' {
    $p = New-OrgPage 'Clip-Library.ps1'
    try {
        $in = Get-OrgFoldNames $p 'FoldMore'
        foreach ($n in 'CapCutButton', 'FolderButton', 'EditButton', 'DeleteButton', 'ResolveButton') { if ($in -notcontains $n) { throw "$n is not under More" } }
        foreach ($n in 'SaveButton', 'HowButton', 'PlayButton') { if (-not (Test-OrgVisible $p $n)) { throw "$n is not in view" } }
        foreach ($n in 'ModeInfo', 'ModeChecks', 'ModeChat') { if (-not (Find-OrgName $p $n)) { throw "no tab $n" } }
        if ([string](Find-OrgName $p 'ModeChat').Content -ne 'Changes') { throw 'the ModeChat tab is not called Changes' }
        foreach ($n in 'AskBox', 'AskButton', 'UndoButton', 'ChatBox', 'ChatSend', 'ChatClear', 'AskHint') { $e = Find-OrgName $p $n; if (-not $e) { throw "lost $n" } }
        # one tab open at a time
        $card = { param($pg) @('InfoCard', 'ChecksCard', 'ChangesPanel' | ForEach-Object { if ((Find-OrgName $pg $_).Visibility -eq 'Visible') { $_ } }) }
        Equal ((& $card $p) -join ',') 'InfoCard'
        foreach ($pair in @(@('ModeChecks', 'ChecksCard'), @('ModeChat', 'ChangesPanel'), @('ModeInfo', 'InfoCard'))) { (Find-OrgName $p $pair[0]).IsChecked = $true; & $p.Mod { Set-Mode }; Equal ((& $card $p) -join ',') $pair[1] }
        # the chat sits in the Changes tab, so it is one click away as before (never inside a fold as well)
        $chat = Find-OrgName $p 'ChatBox'; for ($q = $chat; $q; $q = [Windows.LogicalTreeHelper]::GetParent($q)) { if ($q -is [Windows.Controls.Expander]) { throw 'the chat is behind a fold as well as the tab' } }
    } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
}
Check 'Found clips: one main action in view (Make clip); Ready to post, Send to CapCut, Not a clip and Delete clip are under More; four tabs, one open at a time' {
    $p = New-OrgPage 'Clip-Review.ps1'
    try {
        $in = Get-OrgFoldNames $p 'FoldMore'
        foreach ($n in 'SaveButton', 'CapCutButton', 'SkipButton', 'DeleteButton') { if ($in -notcontains $n) { throw "$n is not under More" } }
        foreach ($n in 'MakeButton', 'PlayButton', 'PayoffButton') { if (-not (Test-OrgVisible $p $n)) { throw "$n is not in view" } }
        foreach ($n in 'ModeWhy', 'ModeEdit', 'ModeFormats', 'ModeChat') { if (-not (Find-OrgName $p $n)) { throw "no tab $n" } }
        # what was in the middle and on the right is still there, on a tab
        foreach ($n in 'TitleBox', 'StoryBox', 'RehookBox', 'EditMe', 'EditAi', 'EditFree', 'EarlierButton', 'LaterButton', 'Fmt_hook', 'Fmt_gameplay', 'HearBoth', 'HearMe', 'HearGame', 'CapBoth', 'CapMe', 'CapGame', 'ChatBox', 'ChatSend', 'ChatClear', 'AiCutButton', 'FreeCutButton') { if (-not (Find-OrgName $p $n)) { throw "lost $n" } }
        $card = { param($pg) @('WhyCard', 'EditCard', 'FormatsCard', 'ChatCard' | ForEach-Object { if ((Find-OrgName $pg $_).Visibility -eq 'Visible') { $_ } }) }
        Equal ((& $card $p) -join ',') 'WhyCard'
        foreach ($pair in @(@('ModeEdit', 'EditCard'), @('ModeFormats', 'FormatsCard'), @('ModeChat', 'ChatCard'), @('ModeWhy', 'WhyCard'))) { (Find-OrgName $p $pair[0]).IsChecked = $true; & $p.Mod { Set-Mode }; Equal ((& $card $p) -join ',') $pair[1] }
        $why = Get-OrgFoldNames $p 'FoldWhy'; if ($why -notcontains 'WhyText') { throw 'Why? does not hold the reasons' }
    } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
}
Check 'All clips: the numbers are read on each row and typed in one inspector with one Save numbers (no Save on any row)' {
    $p = New-OrgPage 'Library-Page.ps1'
    try {
        foreach ($n in 'Likes', 'Saves', 'Shares', 'Views', 'SaveNumbers') { if (-not (Find-OrgName $p $n)) { throw "no $n" }; if (-not (Test-OrgVisible $p $n)) { throw "$n is not in view" } }
        Equal ([string](Find-OrgName $p 'SaveNumbers').Content) 'Save numbers'
        $t = [IO.File]::ReadAllText((Join-Path $root 'Library-Page.ps1')); if ($t -match "Content = 'Save numbers'") { throw 'a row still makes its own Save numbers button' }
    } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
}
Check 'first view: no sentence longer than 12 words in the texts the three pages draw before anything is clicked (action messages after a click are not counted)' {
    foreach ($f in 'Clip-Library.ps1', 'Clip-Review.ps1', 'Library-Page.ps1') {
        $p = New-OrgPage $f
        try {
            foreach ($e in (Get-OrgInside $p.Content)) {
                if ($e -isnot [Windows.Controls.TextBlock]) { continue }
                $vis = $true; for ($q = $e; $q; $q = [Windows.LogicalTreeHelper]::GetParent($q)) { if ($q -is [Windows.UIElement] -and $q.Visibility -ne 'Visible') { $vis = $false }; if ($q -is [Windows.Controls.Expander] -and -not $q.IsExpanded) { $vis = $false } }
                if (-not $vis) { continue }
                $txt = [string]$e.Text; if (-not $txt) { $txt = (@($e.Inlines | ForEach-Object { if ($_ -is [Windows.Documents.Run]) { $_.Text } }) -join '') }
                foreach ($line in ($txt -split "`n")) { $w = @($line.Trim() -split '\s+' | Where-Object { $_ }).Count; if ($w -gt 12) { throw "$f says ($w words): $line" } }
            }
        } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
    }
}

# ---------- Fitts: every thing to click is at least 44 px high (and the buttons 44 wide) ----------
$orgClick = @{
    'Clip-Library.ps1' = 'PlayButton', 'SaveButton', 'CapCutButton', 'FolderButton', 'EditButton', 'DeleteButton', 'ResolveButton', 'AskButton', 'UndoButton', 'HowButton', 'ChatSend', 'ChatClear', 'ModeInfo', 'ModeChecks', 'ModeChat', 'FAll', 'FNew', 'FSaved', 'Seek'
    'Clip-Review.ps1' = 'PlayButton', 'PayoffButton', 'MakeButton', 'SaveButton', 'CapCutButton', 'SkipButton', 'DeleteButton', 'EarlierButton', 'LaterButton', 'RecPrev', 'RecNext', 'RecAll', 'ChatSend', 'ChatClear', 'ModeWhy', 'ModeEdit', 'ModeFormats', 'ModeChat', 'HearBoth', 'HearMe', 'HearGame', 'CapBoth', 'CapMe', 'CapGame', 'EditMe', 'EditAi', 'EditFree', 'Fmt_hook', 'Fmt_gameplay', 'Fmt_fill', 'Fmt_fit', 'Fmt_story', 'TitleBox', 'RehookBox', 'Seek'
    'Library-Page.ps1' = 'PlayButton', 'SaveNumbers', 'SAll', 'SFound', 'SDesigned', 'SBuilt', 'SNotes', 'SApproved', 'SRendered', 'SPosted', 'Seek'
}
foreach ($f in $orgClick.Keys) {
    Check "$f : every button, tab and box to click is set at least 44 px high (and the buttons 44 px wide)" {
        $p = New-OrgPage $f
        try {
            foreach ($n in $orgClick[$f]) {
                $e = Find-OrgName $p $n; if (-not $e) { throw "no $n" }
                $h = [Math]::Max([double]$(if ([double]::IsNaN($e.Height)) { 0 } else { $e.Height }), [double]$e.MinHeight)
                if ($h -lt 44) { throw "$n is only $h px high" }
                if ($e -is [Windows.Controls.Button] -and -not [double]::IsNaN($e.Width) -and $e.Width -lt 44) { throw "$n is only $($e.Width) px wide" }
            }
        } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
    }
}
Check 'measured on the laid-out pages: Make clip and Ready to post are 48 px high, Play 44, the tabs 44 (the folds are the theme''s own and are not counted)' {
    foreach ($spec in @(@('Clip-Review.ps1', 'MakeButton', 48), @('Clip-Review.ps1', 'PlayButton', 44), @('Clip-Review.ps1', 'ModeEdit', 44), @('Clip-Library.ps1', 'SaveButton', 48), @('Clip-Library.ps1', 'PlayButton', 44), @('Clip-Library.ps1', 'ModeChecks', 44), @('Library-Page.ps1', 'SaveNumbers', 44), @('Library-Page.ps1', 'PlayButton', 44))) {
        $p = New-OrgPage $spec[0]
        try {
            $w = New-Object Windows.Window; $w.WindowStyle = 'None'; $w.Left = -12000; $w.Top = 0; $w.Width = 1200; $w.Height = 900; $w.ShowInTaskbar = $false; $w.Content = $p.Content; $w.Show()
            $p.Content.Measure((New-Object Windows.Size 1200, 1600)); $p.Content.Arrange([Windows.Rect]::new(0, 0, 1200, 1600)); $p.Content.UpdateLayout()
            $e = Find-OrgName $p $spec[1]; if ($e.ActualHeight -lt $spec[2] - 0.5) { throw "$($spec[0]) $($spec[1]) is $($e.ActualHeight) px high, wanted $($spec[2])" }
            Write-Host ("        measured: {0} {1} {2:N0} x {3:N0} px" -f $spec[0], $spec[1], $e.ActualWidth, $e.ActualHeight)
            $w.Content = $null; $w.Close()
        } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
    }
}
