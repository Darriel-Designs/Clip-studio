# Machine round 1, worker B: the Library tab and the Resolve tab.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root.
# Not meant to be run by itself. Everything here is made up: a made-up recordings folder in the temp folder, a made-up 3 second
# video, and a STAND-IN window the test opens and closes itself. DaVinci Resolve (or any program of the owner's) is never started,
# closed, moved or looked at: CLIPSTUDIO_RESOLVE_MATCH names the stand-in's title, so no program called Resolve is ever looked for.
# ASCII-only source.
Write-Output 'Library and Resolve tabs:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipFfmpeg -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1') }
. (Join-Path $root 'Resolve-Window.ps1')

# ---------- where the pages are loaded from ----------
# Normally the app's own folder. While Clip-Record.ps1 is not in it (worker A's file), a copy of the scripts with a stand-in of
# that file (CLIPSTUDIO_RECORD_STUB names the folder it is in) is used, and the output says so.
$libRoot = $root; $libSandbox = $null; $libNote = ''
if (-not (Test-Path (Join-Path $root 'Clip-Record.ps1'))) {
    $stubDir = [string]$env:CLIPSTUDIO_RECORD_STUB
    if ($stubDir -and (Test-Path (Join-Path $stubDir 'Clip-Record.ps1'))) {
        $libSandbox = Join-Path (Get-ClipTempDir) ('clipstudio-libtest-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $libSandbox | Out-Null
        Copy-Item (Join-Path $root '*.ps1') $libSandbox -Force; Copy-Item (Join-Path $stubDir 'Clip-Record.ps1') $libSandbox -Force
        $libRoot = $libSandbox; $libNote = 'Clip-Record.ps1 is not in the app folder yet: a STAND-IN of it was used'
        Write-Output "  note  $libNote"
    } else { $libRoot = $null; Skip 'Clip-Record.ps1 is not in the app folder yet, so the Library page cannot be loaded' }
}

function New-LibPageModule([string]$file, [string]$from = $libRoot) {
    $path = Join-Path $from $file
    return (New-Module -Name ("LibTest_" + [Guid]::NewGuid().ToString('N')) -ArgumentList $path -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page })
}
function Invoke-LibPump([int]$ms) {
    $end = [DateTime]::UtcNow.AddMilliseconds($ms)
    do { [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::ApplicationIdle); Start-Sleep -Milliseconds 20 } while ([DateTime]::UtcNow -lt $end)
}
function Invoke-LibClick($button) { $button.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
# A window like the shell's: a tab bar of two buttons above a scrolling area holding a host grid. Returns the pieces.
function New-LibShell([double]$left, [double]$top, [bool]$activate) {
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clip Studio test shell window" Left="$left" Top="$top" Width="760" Height="560" ShowInTaskbar="False" ShowActivated="$activate">
  <Grid><Grid.RowDefinitions><RowDefinition Height="48"/><RowDefinition Height="*"/></Grid.RowDefinitions>
    <StackPanel x:Name="Tabs" Orientation="Horizontal"><Button x:Name="TabOther" Content="Other tab" Width="120" Height="40"/><Button x:Name="TabResolve" Content="Resolve tab" Width="120" Height="40"/></StackPanel>
    <ScrollViewer x:Name="HostScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False"><Grid x:Name="Host"/></ScrollViewer>
  </Grid>
</Window>
"@
    $w = [Windows.Markup.XamlReader]::Parse($x)
    return [pscustomobject]@{ Win = $w; Tabs = $w.FindName('Tabs'); Scroll = $w.FindName('HostScroll'); Host = $w.FindName('Host'); Other = $w.FindName('TabOther'); ResolveTab = $w.FindName('TabResolve') }
}
function Add-LibPage($shell, $mod) {
    $content = & $mod { $script:PageContent }
    $content.HorizontalAlignment = 'Center'; $content.VerticalAlignment = 'Top'; $content.Visibility = 'Visible'; [void]$shell.Host.Children.Add($content)
    return $content
}
function Get-LibPageTexts($root0) {
    $out = @(); $stack = New-Object Collections.Stack; $stack.Push($root0)
    while ($stack.Count) {
        $e = $stack.Pop(); if ($e -is [Windows.UIElement] -and $e.Visibility -ne 'Visible') { continue }
        if ($e -is [Windows.Controls.TextBlock]) { $txt = [string]$e.Text; if (-not $txt) { $txt = (@($e.Inlines | ForEach-Object { if ($_ -is [Windows.Documents.Run]) { $_.Text } }) -join '') }; if ($txt) { $out += $txt } }
        if ($e -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } }
    }
    return $out
}

# ---------- made-up recordings, in the shape of the contract ----------
function New-LibRecord([string]$stage, [string]$when, [hashtable]$numbers = @{}, $versions = @(), [string]$recording = 'a recording') {
    $n = [ordered]@{ likes = $null; saves = $null; shares = $null; views = $null; when = $null; by = $null }; foreach ($k in $numbers.Keys) { $n[$k] = $numbers[$k] }
    return [ordered]@{ v = 1; rev = 1; made = '2026-11-25 10:00:00'; how = 'new'
        source = [ordered]@{ recording = "$recording.mkv"; size = $null; modified = $null; foundClip = 'a found clip.mp4'; foundSize = 1000; foundModified = '2026-11-25 10:00:00' }
        fps = 30; fpsHow = 'measured'; audioOffset = $null; audioOffsetHow = 'not measured'; profile = 'song reaction short'; options = [ordered]@{}
        stage = $stage; stageWhen = $when; stageBy = 'the app'; stageWhy = 'made up for the check'
        stages = @([ordered]@{ stage = $stage; when = $when; by = 'the app'; why = 'made up for the check'; hisWord = $null }); versions = @($versions); built = @(); numbers = $n; notFilled = @() }
}
function New-LibFixture([string]$dir, [switch]$WithVideo) {
    $ff = Get-ClipFfmpeg
    $defs = @(
        @{ rec = '2026-11-20 recording A'; clip = 'rec A highlight 1 at 0-10-00'; title = ''; stage = 'found'; when = '2026-11-26 20:05:00'; nums = @{} },
        @{ rec = '2026-11-20 recording A'; clip = 'rec A highlight 2 at 0-20-00'; title = 'Wait for the drop'; stage = 'designed'; when = '2026-11-26 21:30:00'; nums = @{} },
        @{ rec = '2026-11-22 recording B'; clip = 'rec B highlight 1 at 0-05-00'; title = 'He did not see it coming'; stage = 'built'; when = '2026-11-27 08:15:00'; nums = @{} },
        @{ rec = '2026-11-22 recording B'; clip = 'rec B highlight 2 at 0-40-00'; title = 'The chorus hit him'; stage = 'posted'; when = '2026-11-25 18:00:00'; nums = @{ likes = 120; views = 5000 } })
    foreach ($d in $defs) {
        $rd = Join-Path (Join-Path $dir 'Highlights') $d.rec; New-Item -ItemType Directory -Force (Join-Path $rd 'Formatted') | Out-Null
        $vers = @(); $finName = "$($d.clip) hook 1080x1920.mp4"
        if ($d.stage -in 'built', 'posted') {
            $vers = @([ordered]@{ name = $finName; layout = 'hook'; made = $d.when; notes = @() })
            $fin = Join-Path (Join-Path $rd 'Formatted') $finName
            if ($WithVideo -and $d.stage -eq 'built' -and $ff) { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=size=270x480:rate=30', '-f', 'lavfi', '-i', 'sine=frequency=440', '-t', '3', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $fin) 'Normal') }
            else { [IO.File]::WriteAllBytes($fin, [byte[]](0, 0, 0, 0)) }
        }
        $e = [ordered]@{ clip = $d.clip; start = 600; end = 640; title = $d.title; record = (New-LibRecord $d.stage $d.when $d.nums $vers $d.rec) }
        $mf = Join-Path $rd 'clips.json'; $all = @(); if (Test-Path $mf) { $all = @((Get-Content $mf -Raw | ConvertFrom-Json) | ForEach-Object { $_ }) }
        Save-TextSafe $mf (ConvertTo-Json @($all + [pscustomobject]$e) -Depth 8)
    }
    return $defs
}
function Get-LibItems($mod) { return @(& $mod { @((N 'List').Items) }) }
function Get-LibItemFor($mod, [string]$clip) { foreach ($li in (Get-LibItems $mod)) { if ($li.Tag.Clip -eq $clip) { return $li } }; return $null }

if ($libRoot) {
    $libDir = Join-Path (Get-ClipTempDir) ('clipstudio-libdata-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $libDir | Out-Null
    $wasRec = $env:CLIPSTUDIO_RECORDINGS; $wasMatch = $env:CLIPSTUDIO_RESOLVE_MATCH
    $mod = $null; $shell = $null
    try {
        $env:CLIPSTUDIO_RECORDINGS = $libDir
        $hasFf = [bool](Get-ClipFfmpeg)
        [void](New-LibFixture $libDir -WithVideo)
        $env:CLIPSTUDIO_RESOLVE_MATCH = 'Clip Studio test: no window has this title'
        $mod = New-LibPageModule 'Library-Page.ps1'
        $shell = New-LibShell -12000 100 $false; [void](Add-LibPage $shell $mod); $shell.Win.Show(); Invoke-LibPump 300
        & $mod { Enter-Page }; Invoke-LibPump 300
        $ka = 'rec A highlight 1 at 0-10-00'; $kd = 'rec A highlight 2 at 0-20-00'; $kb = 'rec B highlight 1 at 0-05-00'; $kp = 'rec B highlight 2 at 0-40-00'

        Check 'the Library lists one row per clip record: 4 rows from clips in four stages, newest change first, the stage shown as its own word' {
            $items = Get-LibItems $mod; Equal $items.Count 4
            Equal (($items | ForEach-Object { $_.Tag.Clip }) -join ' / ') "$kb / $kd / $ka / $kp"
            Equal (($items | ForEach-Object { $_.Tag.Stage }) -join ',') 'built,designed,found,posted'
            $t = @(Get-LibPageTexts $items[0].Content); if ($t -notcontains 'Built') { throw "the first row says: $($t -join ' | ')" }
            $t3 = @(Get-LibPageTexts $items[2].Content); if ($t3 -notcontains $(if (& $mod { [bool]$c.Room }) { 'At 10:00 in the recording' } else { 'No headline yet' })) { throw "a clip with no headline says: $($t3 -join ' | ')" }
            $tj = $t -join ' | '; if ($tj -cnotmatch '\d (am|pm)\b' -or $tj -cmatch '\d (AM|PM)\b') { throw "the time is not 12-hour am/pm: $tj" } }
        Check 'the stage filter (a real click on Built) leaves 1 row, and All brings back 4' {
            & $mod { $b = N 'SBuilt'; $b.IsChecked = $true; $b.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }; Invoke-LibPump 200
            $items = Get-LibItems $mod; Equal $items.Count 1; Equal $items[0].Tag.Stage 'built'
            Equal (& $mod { (N 'ListHead').Text }) '1 of 4 clips'
            & $mod { $b = N 'SAll'; $b.IsChecked = $true; $b.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }; Invoke-LibPump 200
            Equal (Get-LibItems $mod).Count 4 }
        Check 'the recording filter (a real click on one recording) leaves that recording''s 2 rows' {
            $btn = & $mod { @((N 'RecPanel').Children) | Where-Object { [string]$_.Tag -eq '2026-11-22 recording B' } | Select-Object -First 1 }
            if (-not $btn) { throw 'no button for the recording' }
            $btn.IsChecked = $true; Invoke-LibClick $btn; Invoke-LibPump 200
            $items = Get-LibItems $mod; Equal $items.Count 2; foreach ($li in $items) { Equal $li.Tag.Recording '2026-11-22 recording B' }
            & $mod { Set-LibraryFilter 'all' 'all' }; Invoke-LibPump 200; Equal (Get-LibItems $mod).Count 4 }
        Check 'typed numbers (in the inspector of the picked row, one Save numbers): -1 is refused with the reason on the page and nothing is saved; 12 is saved and read back; empty clears; "1.2k", "1,200" and " 1200 " are read as 1200' {
            $pick = { param($clip) $i = [array]::IndexOf(@((Get-LibItems $mod) | ForEach-Object { $_.Tag.Clip }), $clip); & $mod { param($i) (N 'List').SelectedIndex = $i } $i; Invoke-LibPump 200 }
            $type = { param($box, $text) & $mod { param($b, $x) (N $b).Text = $x } $box $text }
            $save = { Invoke-LibClick (& $mod { N 'SaveNumbers' }); Invoke-LibPump 300 }
            $now = { @(& $mod { Get-LibraryRows (Get-RecordingFolder) }) | Where-Object { $_.Clip -eq $kp } | Select-Object -First 1 }
            & $pick $kp
            Equal (& $mod { (N 'Likes').Text }) '120'; Equal (& $mod { (N 'Views').Text }) '5000'
            & $type 'Likes' '-1'; & $save
            $said = [string](& $mod { (N 'StatusText').Text }); if (-not $said) { throw 'the page said nothing' }
            $want = ''; try { & $mod { param($mf, $cl) Set-ClipRecordNumbers $mf $cl @{ likes = '-1'; saves = ''; shares = ''; views = '5000' } 'you' } (& $now).MetaFile $kp } catch { $want = [string]$_.Exception.Message }
            Equal $said $want
            Write-Host "        measured: -1 refused, the page says: $said"
            Equal "$((& $now).Likes)" '120'
            & $type 'Likes' '12'; & $save
            Equal "$((& $now).Likes)" '12'; Equal "$((& $now).Views)" '5000'; Equal (& $mod { (N 'Likes').Text }) '12'
            & $type 'Views' ''; & $save
            $row = & $now; if ($null -ne $row.Views -and "$($row.Views)" -ne '') { throw "views is $($row.Views), wanted empty" }; Equal "$($row.Likes)" '12'
            foreach ($pair in @(@('1.2k', '1200'), @('1,200', '1200'), @(' 1200 ', '1200'), @('2K', '2000'), @('1.5m', '1500000'))) {
                & $type 'Likes' $pair[0]; & $save; Equal "$((& $now).Likes)" $pair[1]; Equal (& $mod { (N 'Likes').Text }) $pair[1] }
            foreach ($bad in 'twelve', '-5', '1.5', '1k2') { & $type 'Likes' $bad; & $save; Equal "$((& $now).Likes)" '1500000'; if (-not [string](& $mod { (N 'StatusText').Text })) { throw "$bad was refused without a word" } }
            Equal (& $mod { ConvertTo-CleanNumber ' 1,200 ' }) '1200'; Equal (& $mod { ConvertTo-CleanNumber '1,20' }) '1,20'      # a comma is only read in a proper thousands group
            Equal (& $mod { ConvertTo-CleanNumber '1.25k' }) '1250' }
        Check 'a number typed and not yet saved is kept for its clip when another row is picked and the first is picked again' {
            $items = Get-LibItems $mod; $i1 = [array]::IndexOf(@($items | ForEach-Object { $_.Tag.Clip }), $kd); $i2 = [array]::IndexOf(@($items | ForEach-Object { $_.Tag.Clip }), $kp)
            & $mod { param($i) (N 'List').SelectedIndex = $i } $i1; Invoke-LibPump 200
            & $mod { (N 'Shares').Text = '77' }
            & $mod { param($i) (N 'List').SelectedIndex = $i } $i2; Invoke-LibPump 200; Equal (& $mod { (N 'Shares').Text }) ''
            & $mod { param($i) (N 'List').SelectedIndex = $i } $i1; Invoke-LibPump 200; Equal (& $mod { (N 'Shares').Text }) '77'
            & $mod { (N 'Shares').Text = '' } }
        Check 'a clip that has not been made says so in plain words and cannot be played' {
            $items = Get-LibItems $mod; $i = [array]::IndexOf(@($items | ForEach-Object { $_.Tag.Clip }), $ka); & $mod { param($i) (N 'List').SelectedIndex = $i } $i; Invoke-LibPump 300
            $t = @(Get-LibPageTexts (& $mod { N 'MediaEmpty' })); if (-not ($t -join ' ').Contains('has not been made into a video yet')) { throw "it says: $($t -join ' | ')" }
            Equal (& $mod { (N 'PlayButton').IsEnabled }) $false }

        if (-not $hasFf) { Skip 'ffmpeg is not on this PC: a made clip playing in the Library page was not measured' }
        else { Check 'a made clip plays in the page: its picture opens in the page''s own video player and its position moves past 0.5 s within 5 s, with no other program started' {
            $before = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$PID" | ForEach-Object { $_.ProcessId })
            $items = Get-LibItems $mod; $i = [array]::IndexOf(@($items | ForEach-Object { $_.Tag.Clip }), $kb); & $mod { param($i) (N 'List').SelectedIndex = $i } $i; Invoke-LibPump 600
            if (-not (& $mod { [bool]$media.Source })) { throw 'the player has no video' }
            Equal (& $mod { (N 'PlayButton').IsEnabled }) $true
            Invoke-LibClick (& $mod { N "PlayButton" })
            $t0 = [DateTime]::UtcNow; $pos = 0.0
            while (([DateTime]::UtcNow - $t0).TotalSeconds -lt 5 -and $pos -le 0.5) { Invoke-LibPump 100; $pos = [double](& $mod { $media.Position.TotalSeconds }) }
            $took = ([DateTime]::UtcNow - $t0).TotalSeconds
            Write-Host ("        measured: position {0:N2} s after {1:N1} s of playing; duration {2:N2} s; button says '{3}'" -f $pos, $took, (& $mod { $media.NaturalDuration.TimeSpan.TotalSeconds }), (& $mod { (N 'PlayButton').Content }))
            if ($pos -le 0.5) { throw "the position only reached $pos s in 5 s" }
            $new = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$PID" | Where-Object { $before -notcontains $_.ProcessId } | ForEach-Object { $_.Name }); if ($new.Count) { throw "started: $($new -join ', ')" } } }
    } finally {
        try { if ($mod) { & $mod { Close-Page }; Remove-Module $mod -Force -ErrorAction SilentlyContinue } } catch { }
        try { if ($shell) { $shell.Win.Close() } } catch { }
        $env:CLIPSTUDIO_RECORDINGS = $wasRec; $env:CLIPSTUDIO_RESOLVE_MATCH = $wasMatch
        Remove-Item $libDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------- the Resolve tab, on a stand-in window ----------
if ($true) {
    Check 'the Resolve tab fits a stand-in window into the page area under the tab bar, brings it to the front, fits it again when the app window moves and changes size, and gives the front back on leaving' {
        $title = 'Clip Studio test stand-in'; $wasMatch = $env:CLIPSTUDIO_RESOLVE_MATCH
        $standFile = Join-Path (Get-ClipTempDir) ("clipstudio-standin-$PID.ps1"); $sp = $null; $mod = $null; $shell = $null
        [IO.File]::WriteAllText($standFile, @'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public static class StandInDpi { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }'
[void][StandInDpi]::SetProcessDPIAware()
$f = New-Object Windows.Forms.Form; $f.Text = 'Clip Studio test stand-in'; $f.StartPosition = 'Manual'; $f.Location = New-Object Drawing.Point 100, 100; $f.Size = New-Object Drawing.Size 400, 300; $f.ShowInTaskbar = $false
[Windows.Forms.Application]::Run($f)
'@)
        try {
            $env:CLIPSTUDIO_RESOLVE_MATCH = $title
            $hsL = Get-ClipHiddenStyle; $sp = Start-Process (Get-ClipHostExe) @hsL -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$standFile`""
            $rw = $null; $t0 = [DateTime]::UtcNow; while (-not $rw -and ([DateTime]::UtcNow - $t0).TotalSeconds -lt 20) { Start-Sleep -Milliseconds 250; $rw = Find-ResolveWindow }
            if (-not $rw) { throw 'the stand-in window did not open' }
            $r0 = Get-WindowRectPx $rw.Handle; Equal "$($r0.Left),$($r0.Top)" '100,100'
            $mod = New-LibPageModule 'Resolve-Tab.ps1' $root
            $shell = New-LibShell 560 140 $true; [void](Add-LibPage $shell $mod)
            $shell.ResolveTab.Add_Click({ & $mod { Enter-Page } }.GetNewClosure()); $shell.Other.Add_Click({ & $mod { Leave-Page } }.GetNewClosure())
            $shell.Win.Show(); Invoke-LibPump 400
            $hwnd = (New-Object Windows.Interop.WindowInteropHelper $shell.Win).Handle
            [void](Show-WindowFront $hwnd); Invoke-LibPump 300
            $startFront = ([ClipStudio.WinApi]::GetForegroundWindow() -eq $hwnd)
            # the page area and the tab bar, measured here, not by the page
            $scale = [Windows.PresentationSource]::FromVisual($shell.Win).CompositionTarget.TransformToDevice
            $area = { $p = $shell.Scroll.PointToScreen([Windows.Point]::new(0, 0)); $q = $shell.Tabs.PointToScreen([Windows.Point]::new(0, $shell.Tabs.ActualHeight))
                      [pscustomobject]@{ L = [int][Math]::Round($p.X); T = [int][Math]::Round($p.Y); R = [int][Math]::Round($p.X + $shell.Scroll.ActualWidth * $scale.M11); B = [int][Math]::Round($p.Y + $shell.Scroll.ActualHeight * $scale.M22); TabBottom = [int][Math]::Round($q.Y) } }
            Write-Host ("        measured: pixel scale of the test window {0} (1 means 100 percent)" -f $scale.M11)
            Invoke-LibClick $shell.ResolveTab; Invoke-LibPump 700
            $h = & $area; $r1 = Get-WindowRectPx $rw.Handle
            Write-Host ("        measured: page area {0},{1} to {2},{3} (tab bar ends at y {4}); stand-in {5},{6} to {7},{8}; differences L {9} T {10} R {11} B {12}" -f $h.L, $h.T, $h.R, $h.B, $h.TabBottom, $r1.Left, $r1.Top, $r1.Right, $r1.Bottom, ($r1.Left - $h.L), ($r1.Top - $h.T), ($r1.Right - $h.R), ($r1.Bottom - $h.B))
            foreach ($d in ($r1.Left - $h.L), ($r1.Top - $h.T), ($r1.Right - $h.R), ($r1.Bottom - $h.B)) { if ([Math]::Abs($d) -gt 2) { throw "the stand-in is $d px off the page area" } }
            if ($r1.Top -lt $h.TabBottom) { throw "the stand-in's top ($($r1.Top)) is above the tab bar's bottom ($($h.TabBottom))" }
            $fg = [ClipStudio.WinApi]::GetForegroundWindow(); Write-Host ("        measured: foreground window after pressing Resolve is the stand-in: {0}" -f ($fg -eq $rw.Handle))
            if ($fg -ne $rw.Handle) { throw 'the stand-in is not the window in front' }
            # the app window moves and changes size while the tab is shown
            $shell.Win.Left += 40; $shell.Win.Top += 30; $shell.Win.Width = 820; $shell.Win.Height = 600; Invoke-LibPump 1500
            $h2 = & $area; $r2 = Get-WindowRectPx $rw.Handle
            Write-Host ("        measured after the app window moved and grew: page area {0},{1} to {2},{3}; stand-in {4},{5} to {6},{7}; differences L {8} T {9} R {10} B {11}" -f $h2.L, $h2.T, $h2.R, $h2.B, $r2.Left, $r2.Top, $r2.Right, $r2.Bottom, ($r2.Left - $h2.L), ($r2.Top - $h2.T), ($r2.Right - $h2.R), ($r2.Bottom - $h2.B))
            if ($h2.L -eq $h.L -and $h2.R -eq $h.R) { throw 'the test did not move the app window' }
            foreach ($d in ($r2.Left - $h2.L), ($r2.Top - $h2.T), ($r2.Right - $h2.R), ($r2.Bottom - $h2.B)) { if ([Math]::Abs($d) -gt 2) { throw "after moving, the stand-in is $d px off the page area" } }
            # another tab: the app window is in front again, the stand-in is left where it is
            Invoke-LibClick $shell.Other; Invoke-LibPump 700
            $fg2 = [ClipStudio.WinApi]::GetForegroundWindow(); $r3 = Get-WindowRectPx $rw.Handle
            Write-Host ("        measured: foreground after pressing the other tab is the app window: {0} (the app window was in front before pressing Resolve: {1}); stand-in left at {2},{3} {4}x{5}" -f ($fg2 -eq $hwnd), $startFront, $r3.Left, $r3.Top, $r3.Width, $r3.Height)
            if ($fg2 -ne $hwnd) { throw 'the app window is not in front again' }
            if ($r3.Left -ne $r2.Left -or $r3.Top -ne $r2.Top -or $r3.Width -ne $r2.Width -or $r3.Height -ne $r2.Height) { throw 'the stand-in was moved on leaving' }
        } finally {
            try { if ($mod) { & $mod { Close-Page }; Remove-Module $mod -Force -ErrorAction SilentlyContinue } } catch { }
            try { if ($shell) { $shell.Win.Close() } } catch { }
            try { if ($sp -and -not $sp.HasExited) { Stop-Process -Id $sp.Id -Force } } catch { }
            $gone = $true; $t0 = [DateTime]::UtcNow; while (([DateTime]::UtcNow - $t0).TotalSeconds -lt 5) { if (-not (Find-ResolveWindow)) { break }; Start-Sleep -Milliseconds 100 }
            $env:CLIPSTUDIO_RESOLVE_MATCH = $wasMatch; Remove-Item $standFile -Force -ErrorAction SilentlyContinue
        } }
    Check 'with no such window the Resolve page says exactly one thing: "DaVinci Resolve is not open."' {
        $wasMatch = $env:CLIPSTUDIO_RESOLVE_MATCH; $mod = $null; $shell = $null
        try {
            $env:CLIPSTUDIO_RESOLVE_MATCH = 'Clip Studio test: no window has this title'
            $mod = New-LibPageModule "Resolve-Tab.ps1" $root; $shell = New-LibShell -12000 100 $false; $content = Add-LibPage $shell $mod; $shell.Win.Show(); Invoke-LibPump 300
            & $mod { Enter-Page }; Invoke-LibPump 300
            $t = @(Get-LibPageTexts $content); Equal $t.Count 1; Equal $t[0] 'DaVinci Resolve is not open.'
            $btn = @(& $mod { $buttons = @(); $stack = New-Object Collections.Stack; $stack.Push($script:PageContent); while ($stack.Count) { $e = $stack.Pop(); if ($e -is [Windows.Controls.Primitives.ButtonBase]) { $buttons += $e }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } }; $buttons }); Equal $btn.Count 0
        } finally {
            try { if ($mod) { & $mod { Close-Page }; Remove-Module $mod -Force -ErrorAction SilentlyContinue } } catch { }
            try { if ($shell) { $shell.Win.Close() } } catch { }
            $env:CLIPSTUDIO_RESOLVE_MATCH = $wasMatch
        } }
}

# ---------- the shell ----------
Check 'Clip-Home.ps1 still parses, the tabs are in the bar (Library is one tab for All clips and Finished, Resolve last before Settings), and every page file it names exists' {
    $f = Join-Path $root 'Clip-Home.ps1'; $e = $null; $ast = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e); if ($e.Count) { throw "line $($e[0].Extent.StartLineNumber): $($e[0].Message)" }
    $text = [IO.File]::ReadAllText($f)
    $line = ($text -split "`r?`n" | Where-Object { $_ -match '^\$pageFiles = ' } | Select-Object -First 1); if (-not $line) { throw 'no $pageFiles line' }
    $pairs = [regex]::Matches($line, "(\w+) = '([^']+\.ps1)'"); if ($pairs.Count -lt 10) { throw "only $($pairs.Count) pages named" }
    foreach ($p in $pairs) { if (-not (Test-Path (Join-Path $root $p.Groups[2].Value))) { throw "$($p.Groups[1].Value): $($p.Groups[2].Value) does not exist" } }
    Equal ($pairs | Where-Object { $_.Groups[1].Value -eq 'records' } | ForEach-Object { $_.Groups[2].Value }) 'Library-Page.ps1'; Equal ($pairs | Where-Object { $_.Groups[1].Value -eq 'resolve' } | ForEach-Object { $_.Groups[2].Value }) 'Resolve-Tab.ps1'
    $nav = ($text -split "`r?`n" | Where-Object { $_ -match '^\$navNames = ' } | Select-Object -First 1); $names = @([regex]::Matches($nav, "'(Nav\w+)'") | ForEach-Object { $_.Groups[1].Value })
    Equal ($names -join ',') 'NavPreview,NavHome,NavReview,NavStages,NavRecords,NavPost,NavBrand,NavSocials,NavResolve,NavSettings'
    foreach ($n in $names) { if ($text -notmatch "x:Name=`"$n`"") { throw "$n is not in the tab bar" } }
    if ($text -notmatch 'x:Name="NavRecords" GroupName="nav" Tag="records"' -or $text -notmatch 'x:Name="NavResolve" GroupName="nav" Tag="resolve"') { throw 'a tab has the wrong tag' }
    $order = @([regex]::Matches($text, '<RadioButton x:Name="(Nav\w+)" GroupName="nav"') | ForEach-Object { $_.Groups[1].Value }); Equal ($order -join ',') ($names -join ',') }
# The line endings (JOIN 2, 11-29): each file is held to the ending its COMMITTED copy has (git ls-files --eol, i/...), the same for all four neighbours, and one ending
# throughout on disk. On disk an i/lf file is LF (an LF checkout) or CRLF (core.autocrlf=true turns LF into CRLF on checkout); an i/crlf file is CRLF. Without git (a copy
# with no .git) the four are held to one ending each and the same ending as each other. Before, this check wanted CRLF on disk, so it passed only on a CRLF checkout.
Check 'the new scripts parse, are plain ASCII and have the line endings of their neighbours (each the ending its committed copy has, one ending throughout)' {
    $libEnds = @{}
    foreach ($n in 'Library-Page.ps1', 'Resolve-Tab.ps1', 'Resolve-Window.ps1', 'Tests\Library-Tests.ps1') {
        $f = Join-Path $root $n; $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e); if ($e.Count) { throw "$n line $($e[0].Extent.StartLineNumber): $($e[0].Message)" }
        $b = [IO.File]::ReadAllBytes($f); if ($b.Length -ge 3 -and $b[0] -eq 0xEF) { throw "$n has a byte-order mark" }; foreach ($x in $b) { if ($x -gt 127) { throw "$n is not ASCII" } }
        $lf = 0; $crlf = 0; for ($i = 0; $i -lt $b.Length; $i++) { if ($b[$i] -eq 10) { if ($i -gt 0 -and $b[$i - 1] -eq 13) { $crlf++ } else { $lf++ } } }
        if ($lf -and $crlf) { throw "$n mixes endings on disk: $crlf CRLF and $lf LF alone" }
        $libIx = ''; try { $libO = @(& git -C $root -c core.quotepath=off ls-files --eol -- ($n -replace '\\', '/') 2>$null); if ($LASTEXITCODE -eq 0 -and $libO.Count) { $libIx = ([string]$libO[0] -split '\s+')[0] } } catch { $libIx = '' }
        if ($libIx) {
            if ($libIx -ne 'i/lf' -and $libIx -ne 'i/crlf') { throw "$n is '$libIx' in the index (one ending, LF or CRLF, is wanted)" }
            if ($libIx -eq 'i/crlf' -and $lf) { throw "$n is CRLF in the index and has $lf lines ending in LF alone on disk" }
            $libEnds[$n] = $libIx
        } else { $libEnds[$n] = $(if ($crlf) { 'w/crlf' } else { 'w/lf' }) }
    }
    if (@($libEnds.Values | Sort-Object -Unique).Count -ne 1) { throw "the neighbours differ: $(($libEnds.Keys | Sort-Object | ForEach-Object { "$_ $($libEnds[$_])" }) -join ', ')" } }
# ---------- Made clips and the Library are one tab, Library, with two views ----------
function Get-HomeFn([string]$name) {
    $f = Join-Path $root 'Clip-Home.ps1'; $e = $null; $ast = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e)
    $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    if (-not $fn) { throw "Clip-Home.ps1 has no $name" }
    return $fn.Extent.Text
}
Check 'one Library tab with two views: the switch (All clips, Finished) is drawn once by the window, and both views light the Library tab' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    foreach ($need in 'x:Name="LibSwitch"', 'x:Name="LibAll" GroupName="libview" Tag="records" Content="All clips"', 'x:Name="LibFinished" GroupName="libview" Tag="library" Content="Finished"', "\(\`$inLib -and \(N \`$n\)\.Tag -eq 'records'\)", "\`$inLib = \(\`$name -in 'records', 'library'\)") { if ($t -notmatch $need) { throw "Clip-Home.ps1 has no: $need" } }
    if ($t -match 'NavMade') { throw 'the Made clips tab is still in the window' }
    $line = ($t -split "`r?`n" | Where-Object { $_ -match '^\$pageFiles = ' } | Select-Object -First 1)
    if ($line -notmatch "records = 'Library-Page\.ps1'" -or $line -notmatch "library = 'Clip-Library\.ps1'") { throw 'a Library view lost its page' }
    foreach ($f in 'Library-Page.ps1', 'Clip-Library.ps1') { $x = [IO.File]::ReadAllText((Join-Path $root $f)); foreach ($need in 'function Enter-Page', 'function Leave-Page', 'function Close-Page', '\$script:PageContent') { if ($x -notmatch $need) { throw "$f has no $need" } } }
    $fin = [IO.File]::ReadAllText((Join-Path $root 'Clip-Library.ps1')); foreach ($keep in 'Ready to post', 'Send to CapCut', 'Show file', 'Edit clip', 'Delete clip', 'Open in Resolve', 'Ask for changes') { if ($fin -notmatch [regex]::Escape($keep)) { throw "Finished lost: $keep" } } }
Check 'the Library remembers the view he was on; "library" lands on Finished and "records" on All clips; the Editor, Found clips and Stages ask for Finished' {
    $src = (Get-HomeFn 'Get-LibraryView') + "`n" + (Get-HomeFn 'Set-LibraryView')
    $was = $env:TEMP; $dir = Join-Path ([IO.Path]::GetTempPath()) ('libview-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dir | Out-Null
    try {
        $env:TEMP = $dir; $Preview = $null; Invoke-Expression $src
        Equal (Get-LibraryView) 'records'
        Set-LibraryView 'library'; Equal (Get-LibraryView) 'library'
        Set-LibraryView 'bogus'; Equal (Get-LibraryView) 'library'
        Set-LibraryView 'records'; Equal (Get-LibraryView) 'records'
        if (Test-Path (Join-Path $root 'settings.json')) { $s = [IO.File]::ReadAllText((Join-Path $root 'settings.json')); if ($s -match 'libview') { throw 'the view is kept in settings.json' } }
    } finally { $env:TEMP = $was; Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    if ($t -notmatch "\(N 'LibAll'\)\.IsChecked = \(\`$name -eq 'records'\); \(N 'LibFinished'\)\.IsChecked = \(\`$name -eq 'library'\)") { throw 'Show-Page does not set the switch from the page' }
    if ($t -notmatch "if \(\`$t -eq 'records'\) \{ \`$t = Get-LibraryView \}") { throw 'the Library tab does not open on the last view' }
    if ($t -notmatch "\(N 'MadeButton'\)\.Add_Click\(\{ Show-Page 'library' \}\)") { throw 'Home''s button does not open Finished' }
    if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Editor.ps1')) -notmatch "clipstudio-nav\.txt'\), 'library'") { throw 'the Editor''s back button does not go to Finished' }
    if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Review.ps1')) -notmatch "clipstudio-nav\.txt'\), 'library'") { throw 'Found clips does not jump to Finished' }
    if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Stages.ps1')) -notmatch "Go-Page 'library'") { throw 'Stages does not open Finished' } }
Check 'the green not-watched dot is on the Library tab, with its tooltip, and nowhere else but Post' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    $s = $t.IndexOf('<RadioButton x:Name="NavRecords"'); $e = $t.IndexOf('</RadioButton>', $s); $tab = $t.Substring($s, $e - $s)
    if ($tab -notmatch 'x:Name="LibraryDot"') { throw 'no dot on the Library tab' }
    if ($t -match 'MadeDot') { throw 'the old dot is still there' }
    if ($t -notmatch "\(N 'NavRecords'\)\.ToolTip = if \(\`$n -gt 0\) \{ \`"\`$n finished clip") { throw 'the Library tab''s tooltip does not say how many are unwatched' } }
Check 'no "Made clips" is left in any script of the app: nothing on screen, in the AI''s words, or in a note names the old tab' {
    foreach ($f in Get-ChildItem $root -Filter *.ps1) { $x = [IO.File]::ReadAllText($f.FullName); if ($x -cmatch 'Made clips') { throw "$($f.Name) still says Made clips" } }
    foreach ($f in 'Clip-Home.ps1', 'Clip-Library.ps1', 'Clip-Stages.ps1', 'Clip-Editor.ps1', 'Clip-Review.ps1', 'Post-Queue.ps1', 'Library-Page.ps1') { $x = [IO.File]::ReadAllText((Join-Path $root $f)); foreach ($m in [regex]::Matches($x, '(?:Content|Text|ToolTip|Title)="([^"]*)"')) { if ($m.Groups[1].Value -cmatch '(?i)made clips') { throw "$f shows: $($m.Groups[1].Value)" } } } }
Check 'Home''s activity list shows a sentence once when it repeats back to back (the same thing at a later minute too), and keeps what is not a repeat' {
    $src = Get-HomeFn 'Remove-RepeatedActivity'; Invoke-Expression $src
    $o = @(Remove-RepeatedActivity @('4:32 pm  DaVinci Resolve brought in', '4:32 pm  DaVinci Resolve brought in', '4:33 pm  DaVinci Resolve brought in', '4:33 pm  Clip 1 made (Full screen)', '4:34 pm  DaVinci Resolve brought in'))
    Equal $o.Count 3; Equal $o[0] '4:32 pm  DaVinci Resolve brought in'; Equal $o[1] '4:33 pm  Clip 1 made (Full screen)'; Equal $o[2] '4:34 pm  DaVinci Resolve brought in'
    Equal @(Remove-RepeatedActivity @()).Count 0; Equal @(Remove-RepeatedActivity @('4:32 pm  A')).Count 1
    if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')) -notmatch 'Remove-RepeatedActivity \$lines \| Select-Object -Last 5') { throw 'the list does not use it' } }
# ---------- flow pass 2: Home's activity list in his words, one set of layout names, one main button ----------
$script:flowAct = $null
function Get-ActivityFn {
    if (-not $script:flowAct) {
        $f = Join-Path $root 'Clip-Home.ps1'; $e = $null; $ast = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e)
        $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'ConvertTo-ActivityLine' }, $true)
        if (-not $fn) { throw 'Clip-Home.ps1 has no ConvertTo-ActivityLine' }
        $script:flowAct = [scriptblock]::Create($fn.Extent.Text + "`n" + 'ConvertTo-ActivityLine $args[0]')
    }
    return $script:flowAct
}
function Get-ActivityOf([string]$line) { return (& (Get-ActivityFn) $line) }
Check 'Home''s activity list says what happened in his words: made, levelled, checked, Resolve' {
    $mk = '2026-11-27 16:29:26  [format] 2032-04-05 06-07-08 highlight 01 at 0-01-32.mp4 -> 2032-04-05 06-07-08 highlight 01 at 0-01-32 fill 9x16.mp4 (4s)'
    Equal (Get-ActivityOf $mk) '4:29 pm  Clip 1 made (Full screen)'
    Equal (Get-ActivityOf ($mk -replace ' fill ', ' mix ')) '4:29 pm  Clip 1 made (Mixed)'
    Equal (Get-ActivityOf ($mk -replace ' fill ', ' gameplay ')) '4:29 pm  Clip 1 made (Camera on top)'
    Equal (Get-ActivityOf ($mk -replace ' fill ', ' alt ')) '4:29 pm  Clip 1 made (Other version)'
    Equal (Get-ActivityOf '2026-11-27 16:31:41  [format] rule rec highlight 01 at 0-00-05 fill 9x16.mp4: sound levelled: measured -14.0 LUFS (it was -21.9), loudest instant -12.8 dBTP (it was -20.0): one steady change of +7.9 dB for the whole clip') '4:31 pm  Clip 1: sound levelled'
    Equal (Get-ActivityOf '2026-11-27 16:31:42  [format] rule rec highlight 02 at 0-00-05 fill 9x16.mp4: CHECK: passed all 7 checks. Nobody has listened.') '4:31 pm  Clip 2 passed its checks'
    Equal (Get-ActivityOf '2026-11-27 16:29:27  [format] 2032-04-05 06-07-08 highlight 03 at 0-01-32 fill 9x16.mp4: CHECK: NEEDS A LOOK: 4 failed, 0 not checked, of 14. The reaction shows') '4:29 pm  Clip 3 needs a look'
    Equal (Get-ActivityOf '2026-11-27 16:32:13  [resolve] DaVinci Resolve was brought in under the tabs.') '4:32 pm  DaVinci Resolve brought in'
    Equal (Get-ActivityOf '2026-11-27 16:32:13  [resolve] fitted to 1452 x 800 at 10, 20') '4:32 pm  DaVinci Resolve brought in' }
Check 'the activity list: the finder''s own lines, held-back clips, the hours of the day, and no word of "highlight" or "moment"' {
    Equal (Get-ActivityOf '2026-11-27 16:29:28  [highlights] 2032-04-05 06-07-08.mp4: highlights done') '4:29 pm  Finished finding clips'
    Equal (Get-ActivityOf '2026-11-27 16:29:20  [highlights] 2032-04-05 06-07-08.mp4: cut 1 highlight clips (0 from your live clips, words used: False)') '4:29 pm  1 clip cut from the recording'
    Equal (Get-ActivityOf '2026-11-27 16:29:20  [highlights] 2032-04-05 06-07-08.mp4: cut 3 highlight clips (0 from your live clips, words used: False)') '4:29 pm  3 clips cut from the recording'
    Equal (Get-ActivityOf '2026-11-27 16:30:40  [highlights] 2032-04-05 06-07-08.mp4: HELD BACK at 0:20: It is a moment while "Test Song" by Some Artist') '4:30 pm  A possible clip at 0:20 was held back'
    Equal (Get-ActivityOf '2026-11-27 16:30:44  [highlights] 2032-04-05 06-07-08.mp4: 2 moment(s) to make into clips (3 piece(s) in all), 1 candidate(s) held back. Decided by the plain rules.') '4:30 pm  2 clips picked, 1 held back'
    Equal (Get-ActivityOf '2026-11-27 16:30:35  [highlights] 2032-04-05 06-07-08.mp4: understood first: 1 song(s) found playing, 1 reaction moment(s) nominated from them') '4:30 pm  Listened to the whole recording first: 1 song found'
    Equal (Get-ActivityOf '2026-11-27 16:31:03  [seats] run1: handed on by you from the Gate to the Poster. Handed on to the Poster. Nothing is posted without your yes.') '4:31 pm  Handed on to the next step by you'
    Equal (Get-ActivityOf '2026-11-27 00:05:00  [highlights] x.mp4: highlights done') '12:05 am  Finished finding clips'
    Equal (Get-ActivityOf '2026-11-27 12:30:00  [highlights] x.mp4: highlights done') '12:30 pm  Finished finding clips'
    Equal (Get-ActivityOf '2026-11-27 09:07:00  [highlights] x.mp4: highlights done') '9:07 am  Finished finding clips'
    Equal (Get-ActivityOf '2026-11-27 16:30:00  Saved last 5 minutes: replay.mp4') '4:30 pm  Saved the last 5 minutes of the stream'
    Equal (Get-ActivityOf '2026-11-27 16:30:00  Finding highlights in 2026-11-27 16-00-00.mkv') '4:30 pm  Finding clips in the new recording'
    $log = Join-Path $root 'ClipHotkeys.log'
    if (Test-Path $log) { foreach ($l in @(Get-Content $log -Tail 600 -Encoding UTF8)) { $o = Get-ActivityOf $l; if ($o -and $o -match 'highlight|moment|\.mp4|\.mkv|\d{4}-\d\d-\d\d|[A-Za-z]:\\') { throw "shown as: $o  (from: $($l.Substring(0, [Math]::Min(120, $l.Length))))" } } } }
Check 'the activity list: a line no rule knows has its numbers, paths and file names taken out; step notes of making a clip are left out' {
    $o = Get-ActivityOf '2026-11-27 16:30:00  [seats] something new went sideways in C:\Videos\Highlights\a b.mp4 after 12 tries at 4.5 s'; if ($o -notmatch '^4:30 pm  ') { throw "not shown: $o" }; if (($o -replace '^4:30 pm  ', '') -match '\d|\\|\.mp4') { throw "numbers or paths left in: $o" }
    Equal (Get-ActivityOf '2026-11-27 16:30:00  [format] a.mp4: the faces picture cannot be made (nobody was found), so the camera-on-top picture is used') $null
    Equal (Get-ActivityOf '2026-11-27 16:30:00  [seats] x: 1 2') $null
    Equal (Get-ActivityOf 'not a log line') $null
    Equal (Get-ActivityOf '2026-11-27 16:30:00  [home] topic: GTA 6') $null }
Check 'one set of layout names on every page: Hook cut, Full screen, Whole picture, Camera on top, Story cut, Mixed, Other version' {
    $want = 'alt=Other version;fill=Full screen;fit=Whole picture;gameplay=Camera on top;hook=Hook cut;mix=Mixed;story=Story cut'
    foreach ($p in @(@('Clip-Review.ps1', 'MadeName'), @('Clip-Library.ps1', 'LayoutName'), @('Clip-Editor.ps1', 'LayoutName'))) {
        $t = [IO.File]::ReadAllText((Join-Path $root $p[0])); $m = [regex]::Match($t, '\$' + $p[1] + ' = @\{([^}]*)\}'); if (-not $m.Success) { throw "$($p[0]) has no $($p[1])" }
        $pairs = @([regex]::Matches($m.Groups[1].Value, "(\w+) = '([^']*)'") | Where-Object { $_.Groups[1].Value -ne 'captioned' } | ForEach-Object { "$($_.Groups[1].Value)=$($_.Groups[2].Value)" } | Sort-Object)
        Equal ($pairs -join ';') $want }
    $s = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1'))
    foreach ($pv in @(@('hook', 'Hook cut'), @('gameplay', 'Camera on top'), @('story', 'Story cut'), @('fill', 'Full screen'), @('fit', 'Whole picture'), @('source', "Before it's made"))) { if ($s -notmatch ('Tag="' + $pv[0] + '" Content="' + [regex]::Escape($pv[1]) + '"')) { throw "Settings preview chip $($pv[0]) is not called $($pv[1])" } }
    $r = [IO.File]::ReadAllText((Join-Path $root 'Clip-Review.ps1')); if ($r -match "'Raw clip'" -or $r -notmatch 'RawName = "Before it''s made"') { throw 'Found clips still calls the found clip Raw clip' } }
Check 'Home has one main button for a recording (See Found clips, or Process stream before it has clips); Process stream, Find clips and Split into parts sit under More' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    $i = $t.IndexOf('<Expander x:Name="FoldMore"'); if ($i -lt 0) { throw 'no More expander' }; $j = $t.IndexOf('</Expander>', $i)
    $inside = $t.Substring($i, $j - $i); $before = $t.Substring(0, $i)
    foreach ($n in 'BothButton', 'HlButton', 'SplitButton') { if ($inside -notmatch "x:Name=`"$n`"") { throw "$n is not under More" } }
    if ($inside -match 'x:Name="ReviewButton"' -or $before -notmatch 'x:Name="ReviewButton"') { throw 'the main button is not outside More' }
    if ($t -notmatch 'function Set-MainAction') { throw 'nothing swaps the main button' }
    if ($inside -notmatch 'Content="Find clips"' -or $t -match 'Content="Find highlights"') { throw 'Find clips is not called that' } }
if ($libSandbox) { Remove-Item $libSandbox -Recurse -Force -ErrorAction SilentlyContinue }
