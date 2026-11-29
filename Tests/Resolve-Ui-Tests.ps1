# Machine round 2, the Finished view: "Open in Resolve" builds the clip's timeline from its record, and "Bring my notes in" reads his markers back.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up. The page's slow part runs in its own hidden process, which loads a STAND-IN of the build and notes functions
# (CLIPSTUDIO_RESOLVE_STUB names it) after the real ones: no Resolve is ever started, opened or asked anything, and no file is written.
# ASCII-only source.
Write-Output 'Finished view, Resolve buttons (round 2):'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }

$script:ruiDir = Join-Path (Get-ClipTempDir) ('clipstudio-rui-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $script:ruiDir | Out-Null
$script:ruiLog = Join-Path $script:ruiDir 'calls.log'
$script:ruiStub = Join-Path $script:ruiDir 'stub.ps1'
[IO.File]::WriteAllText($script:ruiStub, @'
$mode = $env:CLIPSTUDIO_STUB_MODE
function Add-StubLog([string]$s) { Add-Content -LiteralPath $env:CLIPSTUDIO_STUB_LOG -Value $s -Encoding ascii }
function Get-ResolveInfo { return [pscustomobject]@{ Installed = $true; Running = ($mode -ne 'closed'); Api = $true; Python = 'stand-in'; Exe = ''; Edition = ''; Title = '' } }
function New-ClipTimelineBuild([string]$MetaFile, [string]$ClipBase, [string]$Layout = '', [string]$Via = 'fcpxml', [string]$Shot = 'Wide') {
    Add-StubLog "build via=$Via layout=$Layout base=$ClipBase"
    if ($env:CLIPSTUDIO_STUB_SLOW) { Start-Sleep -Seconds 2 }
    return [pscustomobject]@{ Ok = $true; Why = ''; Plan = [pscustomobject]@{ Timeline = 'Stand-in clip v1' }; Fcpxml = 'C:\stand-in\Stand-in clip v1.fcpxml'; Imported = ($Via -eq 'script'); Said = 'stand-in said' }
}
function Get-ClipEntry([string]$MetaFile, [string]$ClipBase) {
    $tl = @(); if ($mode -eq 'notes') { $tl = @([pscustomobject]@{ name = 'Stand-in clip v1'; version = 1; notes = @() }, [pscustomobject]@{ name = 'Stand-in clip v2'; version = 2; notes = @() }) }
    return [pscustomobject]@{ clip = $ClipBase; record = [pscustomobject]@{ stage = 'built'; timelines = $tl } }
}
function Read-ClipTimelineNotes([string]$TimelineName, [string]$MarkersFile = '', [string]$Py = '') {
    Add-StubLog "read timeline=$TimelineName"
    return [pscustomobject]@{ Ok = $true; Why = ''; Rows = @(1, 2, 3 | ForEach-Object { [pscustomobject]@{ Frame = [long]($_ * 30); Seconds = [double]$_; Name = "note $_"; Note = ''; Color = 'Blue' } }) }
}
function Import-ClipTimelineNotes([string]$MetaFile, [string]$ClipBase, [string]$TimelineName, $Rows) { Add-StubLog "import timeline=$TimelineName rows=$(@($Rows).Count)"; return @($Rows).Count }
'@, (New-Object Text.UTF8Encoding($false)))

function New-RuiPage {
    $path = Join-Path $root 'Clip-Library.ps1'
    $m = New-Module -Name ('RuiTest_' + [Guid]::NewGuid().ToString('N')) -ArgumentList $path -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
    return [pscustomobject]@{ Mod = $m; Content = (& $m { $script:PageContent }) }
}
function Find-RuiName($page, [string]$name) { return (& $page.Mod { param($n) $win.FindName($n) } $name) }
function Get-RuiInside($start) {
    $out = New-Object Collections.ArrayList; $stack = New-Object Collections.Stack; $stack.Push($start)
    while ($stack.Count) { $e = $stack.Pop(); [void]$out.Add($e); if ($e -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } } }
    return $out
}
function Invoke-RuiPump([int]$ms) {
    $end = [DateTime]::UtcNow.AddMilliseconds($ms)
    do { [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::ApplicationIdle); Start-Sleep -Milliseconds 20 } while ([DateTime]::UtcNow -lt $end)
}
function Get-RuiStatus($page) { return [string](& $page.Mod { (N 'StatusText').Text }) }
# Presses a button for the picked clip; returns how long the press took and the line shown at once. Then waits (pumping the window, as a person's window pumps) for the answer.
function Invoke-RuiPress($page, [string]$button, [string]$mode, [switch]$Slow) {
    $env:CLIPSTUDIO_STUB_MODE = $mode; $env:CLIPSTUDIO_STUB_LOG = $script:ruiLog; $env:CLIPSTUDIO_STUB_SLOW = $(if ($Slow) { '1' } else { '' })
    & $page.Mod { $script:cur = [pscustomobject]@{ File = [pscustomobject]@{ Name = 'Stand-in clip hook 1080x1920.mp4'; FullName = 'C:\stand-in\Stand-in clip hook 1080x1920.mp4' }; Dir = 'C:\stand-in'; Base = 'Stand-in clip'; Layout = 'hook' } }
    $b = Find-RuiName $page $button
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $b.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    $took = $sw.ElapsedMilliseconds; $first = Get-RuiStatus $page
    $t0 = [DateTime]::UtcNow; $last = $first
    while (([DateTime]::UtcNow - $t0).TotalSeconds -lt 45) { Invoke-RuiPump 150; $last = Get-RuiStatus $page; if ($last -ne $first) { break } }
    return [pscustomobject]@{ Took = $took; First = $first; Answer = $last }
}

$ruiWasRec = $env:CLIPSTUDIO_RECORDINGS; $ruiWasEnv = @{ Stub = $env:CLIPSTUDIO_RESOLVE_STUB; Mode = $env:CLIPSTUDIO_STUB_MODE; Log = $env:CLIPSTUDIO_STUB_LOG; Slow = $env:CLIPSTUDIO_STUB_SLOW }
$ruiRecs = Join-Path $script:ruiDir 'recordings'; New-Item -ItemType Directory -Force $ruiRecs | Out-Null
$ruiPage = $null
try {
    $env:CLIPSTUDIO_RECORDINGS = $ruiRecs; $env:CLIPSTUDIO_RESOLVE_STUB = $script:ruiStub
    $ruiPage = New-RuiPage
    & $ruiPage.Mod { Enter-Page }; Invoke-RuiPump 300

    Check 'Finished: Open in Resolve and Bring my notes in are both inside the More fold, shut at first, with their names' {
        $exp = Find-RuiName $ruiPage 'FoldMore'; if (-not $exp -or $exp -isnot [Windows.Controls.Expander]) { throw 'no FoldMore' }
        if ($exp.IsExpanded) { throw 'More is open at first' }
        $in = @(Get-RuiInside $exp.Content | ForEach-Object { if ($_ -is [Windows.FrameworkElement]) { $_.Name } } | Where-Object { $_ })
        foreach ($n in 'ResolveButton', 'NotesButton') { if ($in -notcontains $n) { throw "$n is not under More" } }
        Equal ([string](Find-RuiName $ruiPage 'ResolveButton').Content) 'Open in Resolve'
        Equal ([string](Find-RuiName $ruiPage 'NotesButton').Content) 'Bring my notes in' }
    Check 'the Open in Resolve tip still says what is not carried over' {
        $tip = [string](Find-RuiName $ruiPage 'ResolveButton').ToolTip; if ($tip -notmatch 'not carried over') { throw "the tip says: $tip" } }
    Check 'Open in Resolve with Resolve NOT open: a working line at once (under 400 ms), then one plain line about the timeline file; the build is asked for the file way, never the script way' {
        Remove-Item -LiteralPath $script:ruiLog -Force -ErrorAction SilentlyContinue
        $r = Invoke-RuiPress $ruiPage 'ResolveButton' 'closed'
        Write-Host ("        measured: the press took {0} ms; at once it said: {1}" -f $r.Took, $r.First)
        if ($r.Took -ge 400) { throw "the press took $($r.Took) ms" }
        Equal $r.First 'Building the timeline...'
        if ($r.Answer -notmatch '^DaVinci Resolve is not open\. ' -or $r.Answer -notmatch 'File > Import > Timeline') { throw "it said: $($r.Answer)" }
        $log = [IO.File]::ReadAllText($script:ruiLog); if ($log -notmatch 'build via=fcpxml layout=hook base=Stand-in clip') { throw "the build was asked: $log" }; if ($log -match 'via=script') { throw 'the script way was tried with Resolve closed' } }
    Check 'Open in Resolve with Resolve open and letting scripts in: the build is asked the script way and the page says it is in Resolve' {
        Remove-Item -LiteralPath $script:ruiLog -Force -ErrorAction SilentlyContinue
        $r = Invoke-RuiPress $ruiPage 'ResolveButton' 'open'; Equal $r.Answer 'It is in Resolve as "Stand-in clip v1".'
        if ([IO.File]::ReadAllText($script:ruiLog) -notmatch 'build via=script') { throw 'the script way was not asked' } }
    Check 'the slow part never holds the window: with a build that takes 2 s the press still returns under 400 ms and the window keeps answering while it works' {
        $env:CLIPSTUDIO_STUB_MODE = 'open'; $env:CLIPSTUDIO_STUB_LOG = $script:ruiLog; $env:CLIPSTUDIO_STUB_SLOW = '1'
        & $ruiPage.Mod { $script:cur = [pscustomobject]@{ File = [pscustomobject]@{ Name = 'Stand-in clip hook 1080x1920.mp4'; FullName = 'C:\stand-in\x.mp4' }; Dir = 'C:\stand-in'; Base = 'Stand-in clip'; Layout = 'hook' } }
        $sw = [Diagnostics.Stopwatch]::StartNew(); (Find-RuiName $ruiPage 'ResolveButton').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))); $took = $sw.ElapsedMilliseconds
        if ($took -ge 400) { throw "the press took $took ms" }
        $n = 0; $t0 = [DateTime]::UtcNow; while (([DateTime]::UtcNow - $t0).TotalMilliseconds -lt 600) { [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::ApplicationIdle); $n++; Start-Sleep -Milliseconds 30 }
        if ($n -lt 5) { throw "the window answered only $n times in 600 ms" }
        Equal (Get-RuiStatus $ruiPage) 'Building the timeline...'
        if ((Find-RuiName $ruiPage 'ResolveButton').IsEnabled -or (Find-RuiName $ruiPage 'NotesButton').IsEnabled) { throw 'the buttons stay pressable while it works' }
        $t0 = [DateTime]::UtcNow; while (([DateTime]::UtcNow - $t0).TotalSeconds -lt 45 -and (Get-RuiStatus $ruiPage) -eq 'Building the timeline...') { Invoke-RuiPump 150 }
        if ((Get-RuiStatus $ruiPage) -notmatch '^It is in Resolve') { throw "it ended with: $(Get-RuiStatus $ruiPage)" }
        $env:CLIPSTUDIO_STUB_SLOW = '' }
    Check 'Bring my notes in with Resolve NOT open: a working line at once, then exactly "DaVinci Resolve is not open."; the markers are never read' {
        Remove-Item -LiteralPath $script:ruiLog -Force -ErrorAction SilentlyContinue
        $r = Invoke-RuiPress $ruiPage 'NotesButton' 'closed'
        if ($r.Took -ge 400) { throw "the press took $($r.Took) ms" }; Equal $r.First 'Reading your notes from Resolve...'; Equal $r.Answer 'DaVinci Resolve is not open.'
        if (Test-Path -LiteralPath $script:ruiLog) { throw "something was asked: $([IO.File]::ReadAllText($script:ruiLog))" } }
    Check 'Bring my notes in with Resolve open but no timeline built for this clip says why, in one line' {
        $r = Invoke-RuiPress $ruiPage 'NotesButton' 'open'; Equal $r.Answer 'No Resolve timeline for this clip yet: press Open in Resolve first.' }
    Check 'Bring my notes in with 3 markers on the newest timeline says "3 notes came in from Resolve." and brings them into that newest timeline (v2)' {
        Remove-Item -LiteralPath $script:ruiLog -Force -ErrorAction SilentlyContinue
        $r = Invoke-RuiPress $ruiPage 'NotesButton' 'notes'; Equal $r.Answer '3 notes came in from Resolve.'
        $log = [IO.File]::ReadAllText($script:ruiLog); if ($log -notmatch 'read timeline=Stand-in clip v2' -or $log -notmatch 'import timeline=Stand-in clip v2 rows=3') { throw "calls were: $log" }
        if ((Find-RuiName $ruiPage 'ResolveButton').IsEnabled -ne $true -or (Find-RuiName $ruiPage 'NotesButton').IsEnabled -ne $true) { throw 'the buttons were not given back' } }
    Check 'nothing in the page can start Resolve: no Resolve.exe, no launch call, and the only programs it starts are its own hidden PowerShell worker and Explorer' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Library.ps1'))
        if ($t -match '(?i)Resolve\.exe') { throw 'it names Resolve.exe' }
        if ($t -match '(?i)launch[_ -]?resolve') { throw 'it has a launch call' }
        foreach ($l in ($t -split "`r?`n")) { if ($l -match 'Start-Process\s+(\S+)') { $what = $Matches[1]; if ($what -notmatch '^(powershell\.exe|explorer\.exe)$') { throw "it starts: $l" } } }
        # the worker (the only code that asks Resolve) goes through the build and notes functions, which refuse when Resolve is not open
        foreach ($need in 'New-ClipTimelineBuild \$MetaFile \$Base \$Layout \$via', 'Read-ClipTimelineNotes \$name', 'Import-ClipTimelineNotes \$MetaFile \$Base \$name \$fresh', "if \(-not \`$info\.Running\) \{ Save-Answer \`$false 'DaVinci Resolve is not open\.'") { if ($t -notmatch $need) { throw "the page lost: $need" } } }
} finally {
    try { if ($ruiPage) { & $ruiPage.Mod { Close-Page } } } catch { Add-SilentError $_ }
    $env:CLIPSTUDIO_RECORDINGS = $ruiWasRec; $env:CLIPSTUDIO_RESOLVE_STUB = $ruiWasEnv.Stub; $env:CLIPSTUDIO_STUB_MODE = $ruiWasEnv.Mode; $env:CLIPSTUDIO_STUB_LOG = $ruiWasEnv.Log; $env:CLIPSTUDIO_STUB_SLOW = $ruiWasEnv.Slow
    Remove-Item -LiteralPath $script:ruiDir -Recurse -Force -ErrorAction SilentlyContinue
}
