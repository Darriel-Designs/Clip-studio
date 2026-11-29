# The organize pass (11-27), Worker L: Home and Post as input -> output -> details, one main action, the window's one status line.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check and $root. Not meant to be run by itself.
# Home is read as text (it is the window itself); Post is loaded as the shell loads it (embedded) and read, never clicked.
# ASCII-only source.
Write-Output 'Organize pass, Home and Post (input, output, details):'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }

function Get-OrgDescendants($start) {
    $out = New-Object Collections.ArrayList; $stack = New-Object Collections.Stack; $stack.Push($start)
    while ($stack.Count) { $e = $stack.Pop(); [void]$out.Add($e); if ($e -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } } }
    return $out
}
Check 'Home: one main button (See Found clips) outside More; the rest of the recording and the links sit under More' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    $i = $t.IndexOf('<Expander x:Name="FoldMore"'); if ($i -lt 0) { throw 'no More expander' }; $j = $t.IndexOf('</Expander>', $i)
    $inside = $t.Substring($i, $j - $i); $before = $t.Substring(0, $i)
    foreach ($n in 'BothButton', 'HlButton', 'SplitButton', 'DeleteButton', 'MadeButton', 'SettingsButton', 'GalleryButton') { if ($inside -notmatch "x:Name=`"$n`"") { throw "$n is not under More" } }
    if ($inside -match 'x:Name="ReviewButton"' -or $before -notmatch 'x:Name="ReviewButton"') { throw 'the main button is not outside More' }
    if ($inside -notmatch 'Content="Find clips"') { throw 'Find clips is not called that' }
    foreach ($need in 'function Set-MainAction', 'x:Name="MainSlot"', 'x:Name="MoreSlot"') { if ($t -notmatch [regex]::Escape($need)) { throw "no $need" } } }
Check 'Home: the details are one inspector with four tabs (After stream, Your AI, Getting better, Activity), and every control it held is still there' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    foreach ($tab in 'stream', 'ai', 'better', 'activity') { if ($t -notmatch "x:Name=`"TabBtn_$tab`"" -or $t -notmatch "x:Name=`"Tab_$tab`"") { throw "no tab $tab" } }
    if ($t -match 'x:Name="Fold(Ai|Better)"') { throw 'an old fold is still there' }
    $want = @{ stream = 'AutoHl', 'KindGameplay', 'KindReaction', 'KindTalk', 'KindOther', 'TopicBox', 'CamRec', 'CamSetup', 'SplitAsk', 'SplitAlways', 'SplitNever'
               ai = 'SeatsButton', 'ConnectButton', 'KeyBox', 'KeySave', 'KeyTest', 'KeyRemove', 'KeyToggle', 'KeyWhy', 'KeyNote'
               better = 'RulesButton', 'IdeasButton', 'AppReviewButton', 'SetupButton', 'FeedbackBox', 'FeedbackButton', 'UpdateButton', 'LearnText'
               activity = 'Activity' }
    foreach ($tab in $want.Keys) {
        $s = $t.IndexOf("x:Name=`"Tab_$tab`""); $m = [regex]::Match($t.Substring($s + 10), 'x:Name="Tab_'); $e = if ($m.Success) { $s + 10 + $m.Index } else { $t.Length }
        $body = $t.Substring($s, $e - $s); foreach ($n in $want[$tab]) { if ($body -notmatch "x:Name=`"$n`"") { throw "$n is not in the $tab tab" } } }
    if ($t -match "\(N 'Fold(Ai|Better)'\)") { throw 'code still opens an old fold' }
    if ($t -notmatch "Show-HomeTab 'ai'") { throw 'with no login and no key the Your AI tab does not open by itself' } }
Check 'the window has ONE status line, in the header, with its longer facts in the tooltip; the footer is gone' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    foreach ($n in 'StatusLine', 'StatusDot', 'BusyBar') { if ([regex]::Matches($t, "x:Name=`"$n`"").Count -ne 1) { throw "$n is not there exactly once" } }
    if ($t -match 'Grid\.Row="3"') { throw 'a footer row is still there' }
    if ($t.IndexOf('x:Name="StatusLine"') -gt $t.IndexOf('x:Name="HomePage"')) { throw 'the status line is not in the header' }
    if ($t -notmatch "\(N 'StatusLine'\)\.ToolTip = \`$tip" -or $t -notmatch 'The background part is not running, so hotkeys and automatic steps are off\.') { throw 'the background sentence is not kept in the tooltip' }
    if ($t -match '(?m)^\s*\(N ''RecNote''\)\.Text = "Selected:') { throw 'the Selected sentence is still there' } }
Check 'animation: a tab or page switch is instant (no slide), and nothing on Home or Post animates for 300 ms or more except the looping busy bar' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')); if ($t -match 'Start-PageIn') { throw 'the page slide is still there' }
    foreach ($f in 'Clip-Home.ps1', 'Post-Queue.ps1') { $x = [IO.File]::ReadAllText((Join-Path $root $f)); foreach ($m in [regex]::Matches($x, 'Duration \(\[TimeSpan\]::FromMilliseconds\((\d+)\)')) { if ([int]$m.Groups[1].Value -ge 300 -and -not ($f -eq 'Clip-Home.ps1' -and [int]$m.Groups[1].Value -eq 1100)) { throw "$f animates for $($m.Groups[1].Value) ms" } } } }
Check 'Home: every button of the page is at least 44 px high' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    $s = $t.IndexOf('<Grid x:Name="HomePage"'); $e = $t.IndexOf('</ScrollViewer>', $s); $page = $t.Substring($s, $e - $s)
    $n = 0; foreach ($m in [regex]::Matches($page, '<Button [^>]*>')) { $n++; $h = [regex]::Match($m.Value, ' Height="(\d+)"'); if (-not $h.Success -or [int]$h.Groups[1].Value -lt 44) { throw "a button is under 44 px: $($m.Value.Substring(0, [Math]::Min(60, $m.Value.Length)))" } }
    if ($n -lt 15) { throw "only $n buttons read" }
    foreach ($m in [regex]::Matches($page, '<RadioButton [^>]*Style="\{StaticResource Seg\}"[^>]*>')) { if ($m.Value -notmatch 'MinHeight="44"') { throw "a tab or choice is under 44 px: $($m.Value.Substring(0, 60))" } } }
$script:orgPost = $null
try {
    $m = New-Module -Name ('OrgPost_' + [Guid]::NewGuid().ToString('N')) -ArgumentList (Join-Path $root 'Post-Queue.ps1') -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
    $script:orgPost = [pscustomobject]@{ Mod = $m; Content = (& $m { $script:PageContent }) }
} catch { Add-SilentError $_ }
function Find-OrgPost([string]$name) { return (& $script:orgPost.Mod { param($n) $win.FindName($n) } $name) }
Check 'Post: one main button (Post to TikTok) in view; Show file, Mark posted and Post it anyway sit under More; Redraft and Copy caption under the Caption tab' {
    if (-not $script:orgPost -or -not $script:orgPost.Content) { throw 'the Post page did not load' }
    $fold = Find-OrgPost 'FoldPostMore'; if (-not ($fold -is [Windows.Controls.Expander])) { throw 'no More fold' };
    $in = @(Get-OrgDescendants $fold.Content | ForEach-Object { if ($_ -is [Windows.FrameworkElement]) { $_.Name } })
    foreach ($n in 'ShowButton', 'DoneButton', 'AnywayButton') { if ($in -notcontains $n) { throw "$n is not under More" } }
    if ($in -contains 'PostButton') { throw 'the main button is under More' }
    $cap = @(Get-OrgDescendants (Find-OrgPost 'Tab_caption') | ForEach-Object { if ($_ -is [Windows.FrameworkElement]) { $_.Name } })
    foreach ($n in 'Caption', 'Tags', 'RedraftButton', 'CopyButton', 'AnswerButton') { if ($cap -notcontains $n) { throw "$n is not in the Caption tab" } } }
Check 'Post: the switches are in the Settings tab; the two that wait for Post for me are greyed (still one click away), never hidden' {
    $set = @(Get-OrgDescendants (Find-OrgPost 'Tab_settings') | ForEach-Object { if ($_ -is [Windows.FrameworkElement]) { $_.Name } })
    foreach ($n in 'AutoPost', 'AutoOpen', 'SoundOn', 'WindowButton') { if ($set -notcontains $n) { throw "$n is not in the Settings tab" } }
    if ((Find-OrgPost 'Tab_settings').Visibility -ne 'Collapsed') { throw 'Settings is open at first' }
    foreach ($n in 'SoundOn', 'WindowButton') { if ((Find-OrgPost $n).Visibility -ne 'Visible') { throw "$n is hidden" } } }
Check 'Post: every button, switch and tab is at least 44 px high' {
    foreach ($n in 'PostButton', 'ShowButton', 'DoneButton', 'AnywayButton', 'RedraftButton', 'CopyButton', 'AnswerButton', 'WindowButton') { $b = Find-OrgPost $n; if (-not $b -or [double]$b.Height -lt 44) { throw "$n is under 44 px" } }
    foreach ($n in 'AutoPost', 'AutoOpen', 'SoundOn', 'TabBtn_caption', 'TabBtn_settings') { $b = Find-OrgPost $n; if (-not $b -or [double]$b.MinHeight -lt 44) { throw "$n is under 44 px" } } }
Check 'Post: a click shows something at once, and the status sentences are short' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Post-Queue.ps1'))
    if ($t -notmatch "Set-Status 'Working on it\.\.\.'") { throw 'Post gives no answer at once' }
    foreach ($m in [regex]::Matches($t, "Set-Status '([^']*)'")) { if (($m.Groups[1].Value -split '\s+').Count -gt 12) { throw "long status: $($m.Groups[1].Value)" } } }
if ($script:orgPost) { try { & $script:orgPost.Mod { Close-Page } } catch { Add-SilentError $_ } }
