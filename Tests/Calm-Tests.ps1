# The calm-down pass (11-27), Worker J's pages: one colour for "needs YOU", long explanations folded behind one click.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check and $root. Not meant to be run by itself.
# Everything here is made up: the pages are loaded as the shell loads them (embedded) and read, never clicked into a clip.
# ASCII-only source.
Write-Output 'Calm-down pass (colour, folds):'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }

$calmPages = 'Clip-Home.ps1', 'Clip-Review.ps1', 'Clip-Library.ps1', 'Library-Page.ps1', 'Post-Queue.ps1', 'Clip-Brand.ps1', 'Clip-Socials.ps1', 'Clip-Settings.glass.ps1', 'Clip-Seats.ps1', 'Clip-Ai.ps1', 'Clip-Editor.ps1', 'Resolve-Tab.ps1'

Check 'the calm rule: none of the pages ever paints green or amber (the theme red is the only status colour)' {
    foreach ($f in $calmPages) {
        $t = [IO.File]::ReadAllText((Join-Path $root $f))
        if ($t -match '\$c\.(Good|GoodText|Warn)\b') { throw "$f still uses a green or amber status colour" }
    }
}
Check 'the calm helper gives the red only to a thing that needs him, the grey to everything else' {
    $c = Get-ClipTheme
    if ((Get-CalmStatusColour $c $true) -ne $c.Bad) { throw 'needs him is not the red' }
    if ((Get-CalmStatusColour $c $false) -ne $c.Sub) { throw 'the rest is not the grey' }
    if ((Get-CalmStatusColour $c) -ne $c.Sub) { throw 'the default is not the grey' }
}
Check 'Finished: only "Needs a look" is red; In Post and New are grey' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Library.ps1'))
    if ($t -notmatch "BorderBrush='\`$\(\`$c\.Bad\)' BorderThickness='1'><TextBlock Text='\`$\(Esc \`$m\.Check\.Mark\)'") { throw 'Needs a look is not red' }
    if ($t -notmatch "Text='In Post' FontSize='11' FontWeight='SemiBold' Foreground='\`$\(\`$c\.Sub\)'") { throw 'In Post is not grey' }
    if ($t -notmatch "Text='New' FontSize='11' FontWeight='SemiBold' Foreground='\`$\(\`$c\.Sub\)'") { throw 'New is not grey' }
}
Check 'the post queue paints a refused clip red and every other line grey' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Post-Queue.ps1'))
    if ([regex]::Matches($t, 'Get-CalmStatusColour \$c \(-not \$(ok|q\.Gate\.Ok)\)').Count -ne 2) { throw 'the gate lines do not use the calm rule' }
}
Check 'the Library tab and the nav bar show no green: the stage chips are all plain and the dots are grey' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Library-Page.ps1'))
    if ($t -match "StageKind = @\{[^}]*'(done|held|ready|the AI|you|the rules)'") { throw 'a stage chip is coloured' }
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    if ($h -notmatch 'x:Name="LibraryDot"[^\r\n]*Fill="\$\(\$c\.Sub\)"' -or $h -notmatch 'x:Name="PostDot"[^\r\n]*Fill="\$\(\$c\.Sub\)"') { throw 'a nav dot is not grey' }
}

# ---------- the folds: shut at first, and what is inside is what was on the page before ----------
function New-CalmPage([string]$file) {
    $path = Join-Path $root $file
    $m = New-Module -Name ('CalmTest_' + [Guid]::NewGuid().ToString('N')) -ArgumentList $path -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
    return [pscustomobject]@{ Mod = $m; Content = (& $m { $script:PageContent }) }
}
function Find-CalmName($page, [string]$name) { return (& $page.Mod { param($n) $win.FindName($n) } $name) }
function Get-CalmDescendants($start) {
    $out = New-Object Collections.ArrayList; $stack = New-Object Collections.Stack; $stack.Push($start)
    while ($stack.Count) { $e = $stack.Pop(); [void]$out.Add($e); if ($e -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } } }
    return $out
}
function Test-CalmFold($page, [string]$fold, [string[]]$inside) {
    $exp = (Find-CalmName $page $fold)
    if (-not $exp) { throw "no fold called $fold" }
    if ($exp -isnot [Windows.Controls.Expander]) { throw "$fold is not a fold" }
    if ($exp.IsExpanded) { throw "$fold is open at first" }
    $names = @(Get-CalmDescendants $exp.Content | ForEach-Object { if ($_ -is [Windows.FrameworkElement]) { $_.Name } })
    foreach ($n in $inside) { if ($names -notcontains $n) { throw "$n is not inside $fold" } }
    $exp.IsExpanded = $true; if (-not $exp.IsExpanded) { throw "$fold does not open" }
}
$calmFolds = @(
    @('Clip-Review.ps1', 'FoldGloss', @()),
    @('Clip-Review.ps1', 'FoldWhyMore', @('HookNote', 'PayoffNote')),
    @('Clip-Library.ps1', 'FoldInfo', @('StructText', 'WhyText', 'StoryText')),
    @('Clip-Brand.ps1', 'FoldChecks', @('Checks')),
    @('Clip-Seats.ps1', 'FoldBriefHow', @('BriefSub')),
    @('Clip-Seats.ps1', 'FoldHolds', @('SeatHolds')),
    @('Clip-Ai.ps1', 'FoldAiFree', @()),
    @('Clip-Ai.ps1', 'FoldLoginHow', @())
)
foreach ($cf in $calmFolds) {
    $f = $cf[0]; $fold = $cf[1]; $inside = [string[]]$cf[2]
    Check "$f : the fold $fold is shut at first, holds what it held before, and opens" {
        $p = New-CalmPage $f
        try { Test-CalmFold $p $fold $inside } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
    }
}
Check 'the controls the folds sit beside are still on the page, at the same depth (not inside any fold)' {
    # every control the inventory lists as depth 0 on these pages is still found by name, and not inside an Expander
    $want = @{
        'Clip-Review.ps1' = 'TitleBox', 'StoryBox', 'RehookBox', 'MakeButton', 'ModeWhy', 'ModeChat', 'PayoffButton'      # Ready to post, Send to CapCut, Not a clip, Delete clip went under More (Organize pass, Tests\Organize-M-Tests.ps1)
        'Clip-Library.ps1' = 'HowButton', 'SaveButton', 'AskBox', 'AskButton', 'UndoButton'      # Send to CapCut, Show file, Edit clip, Delete clip, Open in Resolve went under More (Organize pass)
        'Clip-Brand.ps1' = 'SaveButton', 'ResetButton', 'SampleBox'
        'Clip-Seats.ps1' = 'BriefBox', 'BriefBack', 'RuleNew', 'RuleAdd', 'SaveButton', 'StagesButton', 'CrumbBack', 'LimClips', 'LimBacks', 'LimCalls'
        'Clip-Ai.ps1' = 'PTest', 'CTest', 'SaveButton', 'LoginFolder', 'LoginAddFolder', 'RoleBackup', 'RoleCheck'
    }
    foreach ($f in $want.Keys) {
        $p = New-CalmPage $f
        try {
            $inFold = @{}
            foreach ($e in (Get-CalmDescendants $p.Content)) { if ($e -is [Windows.Controls.Expander]) { foreach ($d in (Get-CalmDescendants $e.Content)) { if ($d -is [Windows.FrameworkElement] -and $d.Name) { $inFold[$d.Name] = $true } } } }
            foreach ($n in $want[$f]) {
                if (-not (Find-CalmName $p $n)) { throw "$f lost $n" }
                if ($inFold.ContainsKey($n)) { throw "$f : $n went behind a fold" }
            }
        } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
    }
}
Check 'Settings: the longer sentences are shut until the switch is pressed, then every one shows' {
    $p = New-CalmPage 'Clip-Settings.glass.ps1'
    try {
        $names = 'HelpShape', 'HelpWaits', 'HelpNeed', 'HelpTrim', 'HelpRxPic', 'HelpRxTop', 'HelpRxSide', 'HelpLow'
        $sw = (Find-CalmName $p 'ShowHelp'); if (-not $sw) { throw 'no switch' }
        if ($sw.IsChecked) { throw 'the switch is on at first' }
        foreach ($n in $names) { $e = (Find-CalmName $p $n); if (-not $e) { throw "no $n" }; if ($e.Visibility -ne 'Collapsed') { throw "$n shows at first" } }
        $sw.IsChecked = $true; $sw.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        foreach ($n in $names) { if ((Find-CalmName $p $n).Visibility -ne 'Visible') { throw "$n does not show when asked" } }
        $sw.IsChecked = $false; $sw.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        foreach ($n in $names) { if ((Find-CalmName $p $n).Visibility -ne 'Collapsed') { throw "$n does not shut again" } }
        # the two lines that carry a result (what Detect found, what the preview is) are never put behind the switch
        foreach ($n in 'DetectNote', 'PreviewNote') { if ((Find-CalmName $p $n).Visibility -eq 'Collapsed') { throw "$n is hidden" } }
    } finally { try { & $p.Mod { Close-Page } } catch { Add-SilentError $_ } }
}
