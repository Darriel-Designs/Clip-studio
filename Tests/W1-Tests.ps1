# Round W1 (11-28): real defects, the house finish's switches (R4, W-0626), and the cheap text items of the AI-tells audit in Control room (W-0617, W-0618).
# Run by Tests\Run-Tests.ps1, which dot-sources this file after the others: it uses that file's Check, Equal, $root and $tmp, and the helpers of
# Stages-Tests.ps1 (New-StClip, Add-StVersion, $stU), Library-Tests.ps1 (New-LibPageModule, New-LibShell, Add-LibPage, Invoke-LibPump, New-LibFixture,
# Get-LibPageTexts) and ControlRoom-Tests.ps1 (Get-CrXamlHash). Not meant to be run by itself.
# Everything here is made up, in the temp folder. No window of the app opens (pictures are drawn by Clip-Home.ps1 -Preview), nothing talks to Resolve. ASCII-only source.
Write-Output 'Round W1 (defects, the house finish switches, the AI-tells text items):'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }
if (-not (Get-Command Get-ClipFinishPack -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Resolve-Finish.ps1') }
if (-not (Get-Command Save-ClipToPost -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Post-Rule.ps1') }
$w1Base = Join-Path (Get-ClipTempDir) ('clipstudio-w1-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $w1Base | Out-Null
$w1OldRec = $env:CLIPSTUDIO_RECORDINGS; $w1OldSkin = $env:CLIPSTUDIO_SKIN; $w1OldLight = $env:CLIPSTUDIO_LIGHT
function Reset-W1Env {
    if ($null -eq $w1OldRec) { Remove-Item Env:\CLIPSTUDIO_RECORDINGS -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_RECORDINGS = $w1OldRec }
    if ($null -eq $w1OldSkin) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $w1OldSkin }
    if ($null -eq $w1OldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $w1OldLight }
    foreach ($v in 'CLIPSTUDIO_SCAN_TEXT', 'CLIPSTUDIO_SCAN_ALL', 'CLIPSTUDIO_ROOM_FACTS') { Remove-Item "Env:\$v" -ErrorAction SilentlyContinue }
}
# A made-up recordings folder: one recording, understood, with two clips that passed Check: one has a headline, one has none (so Look needs him).
$w1RecName = '2031-02-03 04-05-06'
function New-W1Recordings([string]$name) {
    $rec = Join-Path $w1Base $name; $d = Join-Path $rec "Highlights\$w1RecName"; New-Item -ItemType Directory -Force (Join-Path $d 'Formatted') | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $rec "$w1RecName.mkv"), [byte[]](0, 0, 0, 0))
    $a = Add-StVersion (New-StClip "$w1RecName highlight 01 at 0-03-58" 'A written headline') 'gameplay' 'passed' 'A written headline'
    $b = Add-StVersion (New-StClip "$w1RecName highlight 02 at 0-09-47") 'gameplay' 'passed'
    $b.song = [pscustomobject]@{ id = 1; title = 'Let Me Love U Better'; artist = 'Ezra' }; $b.moment.song = $b.song
    foreach ($e in $a, $b) { [IO.File]::WriteAllBytes((Join-Path $d "$($e.clip).mp4"), [byte[]](0, 0, 0, 0)); [IO.File]::WriteAllBytes((Join-Path $d "Formatted\$($e.clip) gameplay 1080x1920.mp4"), [byte[]](0, 0, 0, 0)) }
    Save-TextSafe (Join-Path $d 'clips.json') (ConvertTo-Json @($a, $b) -Depth 10)
    Save-TextSafe (Join-Path $d 'understanding.json') (ConvertTo-Json $stU -Depth 10)
    return [pscustomobject]@{ Root = $rec; Dir = $d; A = [string]$a.clip; B = [string]$b.clip; Meta = (Join-Path $d 'clips.json') }
}
# Draws one page with Clip-Home.ps1 -Preview and returns every text it shows (CLIPSTUDIO_SCAN_ALL), as 'size|face|text'.
function Get-W1Shown([string]$page, [string]$skin, [string]$recs) {
    $png = Join-Path $w1Base "$skin-$page.png"; $scan = Join-Path $w1Base "$skin-$page.txt"; foreach ($f in $png, $scan) { if (Test-Path $f) { Remove-Item $f -Force } }
    $env:CLIPSTUDIO_SKIN = $skin; $env:CLIPSTUDIO_LIGHT = '0'; $env:CLIPSTUDIO_RECORDINGS = $recs; $env:CLIPSTUDIO_SCAN_TEXT = $scan; $env:CLIPSTUDIO_SCAN_ALL = '1'
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Home.ps1') -Preview $png -Page $page -PreviewMenu folded -SkipSkinPick 2>&1 | Out-String }
    finally { $ErrorActionPreference = $eap; Reset-W1Env }
    if (-not (Test-Path $scan)) { throw "the $page page wrote no text scan: $out" }
    $lines = @([IO.File]::ReadAllLines($scan))
    return [pscustomobject]@{ Shown = @($lines | Where-Object { $_ -match '^shown  size ([\d.]+) face (.*?)  "(.*)"$' } | ForEach-Object { [pscustomobject]@{ Size = [double]$Matches[1]; Face = $Matches[2]; Text = $Matches[3] } }); Findings = @($lines | Select-Object -Skip 1 | Where-Object { $_ -notmatch '^shown  ' }) }
}

# ---------------- A1: "ready to post" means one thing, from one function ----------------
Check 'A1: a clip that passed Check but needs a headline is not counted as ready; one with a headline is "ready to watch", never "ready to post" until he saves it' {
    $b = Get-ClipStageRecord (Add-StVersion (New-StClip 'R highlight 02 at 0-09-47') 'gameplay' 'passed') $stU
    Equal $b.stages.look.state 'needs you'; Equal $b.stages.check.state 'done'; Equal $b.stages.post.state 'not done yet'; if ($b.stages.post.line -match '(?i)ready to post|ready for you') { throw $b.stages.post.line }
    $a = Get-ClipStageRecord (Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'A written headline') 'gameplay' 'passed' 'A written headline') $stU
    Equal $a.stages.post.state 'needs you'; if ($a.stages.post.line -notmatch '^Ready to watch') { throw $a.stages.post.line } }
Check 'A1: every page counts "ready to post" with Get-ReadyToPostClips: nothing saved is 0 on Home and on Stages; a saved clip is 1 on both, and only for its own recording' {
    $f = New-W1Recordings 'a1'; $env:CLIPSTUDIO_RECORDINGS = $f.Root
    try {
        Equal @(Get-ReadyToPostClips).Count 0; Equal @(Get-ReadyToPostClips $f.Dir).Count 0
        $r = Get-RecordingStages $f.Dir
        Equal $r.Rail.post.head '1 ready to watch'; Equal $r.Rail.post.state 'needs you'
        $all = (@($r.Rail.post.head, $r.Rail.post.sub) + @($r.Needs | ForEach-Object { "$($_.Head) $($_.Text)" })) -join ' | '
        if ($all -match '(?i)\d+ (clips? (is|are) )?ready to post') { throw "a clip nobody saved is called ready to post: $all" }
        Equal @($r.Needs | Where-Object { $_.Kind -eq 'ready' }).Count 1; Equal @($r.Needs | Where-Object { $_.Kind -eq 'ready' })[0].Head '1 clip is ready to watch.'
        # he saves the one with a headline, as the Library does (Save-ClipToPost, then status saved)
        $fin = Join-Path $f.Dir "Formatted\$($f.A) gameplay 1080x1920.mp4"
        $s = Save-ClipToPost $fin (Get-PostedFolder) 'A written headline.mp4' $f.Meta $f.A 'gameplay'; if (-not $s.Ok) { throw $s.Said }; Update-ClipMeta $f.Meta $f.A @{ status = 'saved' }
        Equal @(Get-ReadyToPostClips).Count 1; Equal @(Get-ReadyToPostClips $f.Dir).Count 1; Equal @(Get-ReadyToPostClips (Join-Path $f.Root 'Highlights\another')).Count 0
        $r = Get-RecordingStages $f.Dir; Equal $r.Rail.post.head '1 ready to post'; Equal @($r.Needs | Where-Object { $_.Kind -eq 'ready' }).Count 0
    } finally { Reset-W1Env }
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    Equal ([regex]::Matches($h, '@\(Get-ReadyToPostClips\)\.Count')).Count 2; if ($h -match '@\(Get-PostedClips\)\.Count') { throw 'Home still counts ready to post its own way' } }
Check 'A1: Home draws the same number as Stages for the same clips (made-up recording: 0 ready to post on both, 1 ready to watch on Stages)' {
    $f = New-W1Recordings 'a1draw'
    $home1 = Get-W1Shown 'home' 'controlroom' $f.Root; $st = Get-W1Shown 'stages' 'controlroom' $f.Root
    $hs = @($home1.Shown | Where-Object { $_.Text -match 'ready to post' }); if (-not $hs.Count -or $hs[0].Text -notmatch '0 ready to post') { throw "Home says: $(($hs | ForEach-Object { $_.Text }) -join ' | ')" }
    if (@($st.Shown | Where-Object { $_.Text -match '(?i)\b[1-9]\d* (clips? (is|are) )?ready to post' }).Count) { throw 'Stages calls a clip nobody saved ready to post' }
    if (-not @($st.Shown | Where-Object { $_.Text -eq '1 ready to watch' }).Count) { throw "the Post stage does not say 1 ready to watch: $((@($st.Shown | Where-Object { $_.Text -match 'ready' }) | ForEach-Object { $_.Text }) -join ' | ')" } }

# ---------------- A2: the All clips page shows the whole time ----------------
Check 'A2: the Last change column is wide enough for the longest time, "28 Nov, 12:59 pm", in this look''s faces (the row''s and the mono one), and the header and the rows use the one width' {
    $src = [IO.File]::ReadAllText((Join-Path $root 'Library-Page.ps1'))
    if ($src -notmatch '\$script:WhenColW = \$\(if \(\$c\.Room\) \{ (\d+) \} else \{ 100 \}\)') { throw 'no column width for the time' }; $w = [int]$Matches[1]
    Equal ([regex]::Matches($src, "ColumnDefinition Width=.\`$script:WhenColW.")).Count 2
    $cR = Get-ClipTheme 'controlroom'
    foreach ($face in $cR.Font, $cR.FontMono) { foreach ($t in '28 Nov, 12:59 pm', '28 NOV, 12:59 PM') {
        $tf = New-Object Windows.Media.Typeface((New-Object Windows.Media.FontFamily $face), 'Normal', 'Normal', 'Normal')
        $ft = New-Object Windows.Media.FormattedText($t, [Globalization.CultureInfo]::InvariantCulture, 'LeftToRight', $tf, 12, [Windows.Media.Brushes]::Black, 1.0)
        if ($ft.WidthIncludingTrailingWhitespace -gt $w) { throw "'$t' in $face is $([int]$ft.WidthIncludingTrailingWhitespace) px, the column $w" } } } }
Check 'A2: drawn in Control room, no time on the All clips page is cut (the made-up library: four rows)' {
    $d = Join-Path $w1Base 'a2lib'; New-Item -ItemType Directory -Force $d | Out-Null; [void](New-LibFixture $d)
    $s = Get-W1Shown 'records' 'controlroom' $d
    $times = @($s.Shown | Where-Object { $_.Text -match '^\d{1,2} [A-Za-z]{3}, \d{1,2}:\d\d [ap]m$' }); if ($times.Count -lt 4) { throw "the times shown: $(($s.Shown | ForEach-Object { $_.Text }) -join ' | ')" }
    $cut = @($s.Findings | Where-Object { $_ -match '"\d{1,2} [A-Za-z]{3}, \d{1,2}:\d\d' }); if ($cut.Count) { throw ($cut -join ' / ') } }

# ---------------- A3: the theme XAML's hash does not depend on how Theme.ps1's lines end ----------------
Check 'A3: the older looks'' recorded XAML hash is the same from an LF copy and a CRLF copy of Theme.ps1 (the text is the same; only the line ends differ)' {
    $want = @{}; foreach ($l in [IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'skin-tables-head.txt'))) { if ($l -match '^(.+)\|XAML=(.+)$') { $want[$Matches[1]] = $Matches[2] } }
    $raw = @{}; $text = [IO.File]::ReadAllText((Join-Path $root 'Theme.ps1')); $lf = $text.Replace("`r`n", "`n"); $crlf = $lf.Replace("`n", "`r`n")
    foreach ($case in @(@('lf', $lf), @('crlf', $crlf))) {
        $d = Join-Path $w1Base "theme-$($case[0])"; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item -Recurse -Force (Join-Path $root 'Fonts') (Join-Path $d 'Fonts')
        [IO.File]::WriteAllBytes((Join-Path $d 'Theme.ps1'), [Text.Encoding]::ASCII.GetBytes($case[1]))
        $outF = Join-Path $d 'xaml.txt'
        $cmd = "`$ErrorActionPreference = 'Stop'; . '$((Join-Path $root 'Common.ps1'))'; . '$((Join-Path $d 'Theme.ps1'))'; `$env:CLIPSTUDIO_LIGHT = '0'; `$fu = ([Uri]((Join-Path '$d' 'Fonts') + '\')).AbsoluteUri; [IO.File]::WriteAllText('$outF', (Get-ClipThemeXaml (Get-ClipTheme 'studio')).Replace(`$fu, '<FONTS>/'))"
        $null = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -Command $cmd 2>&1
        $x = [IO.File]::ReadAllText($outF)
        $raw[$case[0]] = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($x))).Replace('-', '').ToLower()
        $h = Get-CrXamlHash $x; if ($h -ne $want['studio|0']) { throw "$($case[0]): got $h, recorded $($want['studio|0'])" }
    }
    if ($raw['lf'] -eq $raw['crlf']) { throw 'the two copies gave the same bytes: the check would not test anything' }
    Equal $raw['crlf'] $want['studio|0'] }

# ---------------- A5: the All clips list panel is as tall as its rows in Control room ----------------
Check 'A5: in Control room the All clips list''s panel is as tall as its rows (at most 560), so four rows leave no large empty lit area; the older looks keep 560' {
    $src = [IO.File]::ReadAllText((Join-Path $root 'Library-Page.ps1'))
    if ($src -notmatch [regex]::Escape("'MaxHeight=`"560`" VerticalAlignment=`"Top`"' } else { 'Height=`"560`"' }")) { throw 'the panel is not sized to its rows in Control room' }
    $d = Join-Path $w1Base 'a5lib'; New-Item -ItemType Directory -Force $d | Out-Null; [void](New-LibFixture $d)
    $env:CLIPSTUDIO_RECORDINGS = $d; $env:CLIPSTUDIO_SKIN = 'controlroom'; $mod = $null; $shell = $null
    try {
        $mod = New-LibPageModule 'Library-Page.ps1' $root; $shell = New-LibShell -12000 100 $false; $shell.Win.Height = 1100; [void](Add-LibPage $shell $mod); $shell.Win.Show(); Invoke-LibPump 300
        & $mod { Enter-Page }; Invoke-LibPump 400
        $lb = & $mod { N 'List' }; $panel = $lb; while ($panel -and $panel -isnot [Windows.Controls.Border]) { $panel = [Windows.Media.VisualTreeHelper]::GetParent($panel) }
        while ($panel -and -not ($panel -is [Windows.Controls.Border] -and $panel.Padding.Top -eq 8 -and $panel.Padding.Left -eq 8)) { $panel = [Windows.Media.VisualTreeHelper]::GetParent($panel) }
        if (-not $panel) { throw 'the list panel was not found' }
        $rowsH = 0.0; foreach ($it in @($lb.Items)) { $c0 = $lb.ItemContainerGenerator.ContainerFromItem($it); if ($c0) { $rowsH += $c0.ActualHeight + $c0.Margin.Top + $c0.Margin.Bottom } }
        Equal @($lb.Items).Count 4
        if ($panel.ActualHeight -ge 400 -or $panel.ActualHeight -gt $rowsH + 40) { throw "the panel is $([int]$panel.ActualHeight) px for $([int]$rowsH) px of rows" }
    } finally { if ($mod) { try { & $mod { Close-Page } } catch { } }; if ($shell) { $shell.Win.Close() }; Reset-W1Env } }

# ---------------- B: the house finish's switches ----------------
# a made-up complete pack (a .drx of any bytes, the manifest of three labelled nodes)
function New-W1Pack {
    $d = Join-Path $w1Base ('pack-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $d | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $d 'house-finish.drx'), [Text.Encoding]::ASCII.GetBytes('made-up still')); [IO.File]::WriteAllText((Join-Path $d 'house-film-curve.cube'), "LUT_1D_SIZE 2`n0 0 0`n1 1 1`n")
    $m = [ordered]@{ drx = 'house-finish.drx'; lut = 'house-film-curve.cube'; scope = 'timeline'; gradeMode = 0; nodes = @([ordered]@{ label = 'House curve'; setting = 'curve'; default = $true; lutFor = $true }, [ordered]@{ label = 'House edge fade'; setting = 'edge'; default = $true }, [ordered]@{ label = 'House grain'; setting = 'grain'; default = $true; cache = 'enabled' }) }
    [IO.File]::WriteAllText((Join-Path $d 'house-finish.json'), (ConvertTo-Json -InputObject $m -Depth 6)); return $d
}
Check 'B: Settings has "House finish in Resolve" with Every clip (all), Only clips I turn on (clips) and Off (off), written to settings.json resolveFinish, started from it, with the pack''s status line under it from Get-ClipFinishPack' {
    $s = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1'))
    foreach ($r in @(@('FinishAll', 'all', 'Every clip'), @('FinishClips', 'clips', 'Only clips I turn on'), @('FinishOff', 'off', 'Off'))) { if ($s -notmatch ('x:Name="' + $r[0] + '" GroupName="resolvefinish" Tag="' + $r[1] + '" Content="' + [regex]::Escape($r[2]) + '" Style="\{StaticResource Seg\}"')) { throw "no $($r[2]) choice" } }
    if ($s -notmatch [regex]::Escape("`$out.resolveFinish = `$(if ((N 'FinishClips').IsChecked) { 'clips' } elseif ((N 'FinishOff').IsChecked) { 'off' } else { 'all' }) }")) { throw 'the choice is not written to resolveFinish' }
    if ($s -notmatch [regex]::Escape("switch (Get-ClipFinishGlobal) { 'clips' { (N 'FinishClips').IsChecked = `$true } 'off' { (N 'FinishOff').IsChecked = `$true } default { (N 'FinishAll').IsChecked = `$true } }")) { throw 'the choice does not start from settings.json' }
    if ($s -notmatch 'x:Name="FinishPackLine"' -or $s -notmatch [regex]::Escape('$fp = Get-ClipFinishPack')) { throw 'no status line from the pack' }
    $sh = Get-W1Shown 'settings' 'controlroom' $w1Base
    foreach ($t in 'House finish in Resolve', 'Every clip', 'Only clips I turn on') { if (-not @($sh.Shown | Where-Object { $_.Text -ceq $t -or $_.Text -ceq $t.ToUpper() }).Count) { throw "Settings does not show '$t'" } }
    $line = @($sh.Shown | Where-Object { $_.Text -like 'To come: *' -or $_.Text -like 'Ready: *' }); if (-not $line.Count) { throw 'no status line is shown' }
    $p = Get-ClipFinishPack; if (-not $p.Ok -and $line[0].Text -notmatch 'To come: The finish pack is not complete') { throw $line[0].Text } }
Check 'B: All clips, per clip: House finish with Curve, Edge fade and Grain, and Use the default; greyed with the reason while the pack is not complete or Settings says Off; each change written by Set-ClipFinishOption' {
    $d = Join-Path $w1Base 'blib'; New-Item -ItemType Directory -Force $d | Out-Null; [void](New-LibFixture $d)
    $env:CLIPSTUDIO_RECORDINGS = $d; $env:CLIPSTUDIO_SKIN = 'controlroom'; $mod = $null; $shell = $null
    $setF = Join-Path $w1Base 'b-settings.json'; [IO.File]::WriteAllText($setF, '{"resolveFinish":"all"}')
    try {
        $mod = New-LibPageModule 'Library-Page.ps1' $root; $shell = New-LibShell -12000 100 $false; [void](Add-LibPage $shell $mod); $shell.Win.Show(); Invoke-LibPump 300
        & $mod { param($f) $script:SettingsFile = $f; $script:ClipFinishDirOverride = Join-Path (Get-ClipTempDir) ('clipstudio-w1-nopack-' + [Guid]::NewGuid().ToString('N')) } $setF
        & $mod { Enter-Page }; Invoke-LibPump 300
        $st = { & $mod { [pscustomobject]@{ On = (N 'FinishOn').IsChecked; OnEn = (N 'FinishOn').IsEnabled; Grain = (N 'FinishGrain').IsChecked; GrainEn = (N 'FinishGrain').IsEnabled; DefEn = (N 'FinishDefault').IsEnabled; Why = [string](N 'FinishWhy').Text; Tip = [string](N 'FinishOn').ToolTip; Cur = $script:cur } } }
        $s0 = & $st; if ($s0.OnEn -or $s0.GrainEn -or $s0.DefEn) { throw 'not greyed with no finish pack' }; if ($s0.Why -notmatch '^To come: There is no finish pack yet') { throw $s0.Why }; if ($s0.Tip -notmatch 'house-finish\.json is not there') { throw "the tooltip: $($s0.Tip)" }
        $pack = New-W1Pack; & $mod { param($p) $script:ClipFinishDirOverride = $p; Show-Finish $script:cur } $pack; Invoke-LibPump 100
        $s1 = & $st; if (-not $s1.OnEn -or -not $s1.On -or -not $s1.Grain -or -not $s1.GrainEn -or $s1.DefEn) { throw "with a pack and Every clip: $($s1 | Out-String)" }; if ($s1.Why -notmatch 'every clip') { throw $s1.Why }
        & $mod { (N 'FinishGrain').IsChecked = $false; (N 'FinishGrain').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }; Invoke-LibPump 100
        $e = Get-ClipEntry ([string]$s1.Cur.MetaFile) ([string]$s1.Cur.Clip); Equal $e.record.options.finish.on 'True'; Equal $e.record.options.finish.nodes.grain 'False'; Equal $e.record.options.finish.nodes.curve 'True'
        $s2 = & $st; if ($s2.Grain -or -not $s2.DefEn) { throw 'the grain switch or Use the default did not follow' }
        & $mod { (N 'FinishDefault').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }; Invoke-LibPump 100
        $e = Get-ClipEntry ([string]$s1.Cur.MetaFile) ([string]$s1.Cur.Clip); if ($e.record.options.PSObject.Properties['finish']) { throw 'Use the default left the clip''s own setting' }
        $s3 = & $st; if (-not $s3.Grain -or $s3.DefEn) { throw 'after Use the default' }
        [IO.File]::WriteAllText($setF, '{"resolveFinish":"off"}'); & $mod { Show-Finish $script:cur }; $s4 = & $st
        if ($s4.OnEn -or $s4.GrainEn) { throw 'not greyed while Settings says Off' }; if ($s4.Why -notmatch 'Off in Settings') { throw $s4.Why }
    } finally { if ($mod) { try { & $mod { Close-Page } } catch { } }; if ($shell) { $shell.Win.Close() }; Reset-W1Env } }
Check 'B: Finished: each Resolve timeline on the clip''s record shows what the house finish did there, its whole sentence as the tooltip' {
    $mod = $null; $env:CLIPSTUDIO_SKIN = 'controlroom'
    try {
        $mod = New-LibPageModule 'Clip-Library.ps1' $root
        $meta = [pscustomobject]@{ record = [pscustomobject]@{ stage = 'built'; timelines = @(
            [pscustomobject]@{ name = 'Clip 1 v1'; finish = [pscustomobject]@{ state = 'applied'; said = 'The house finish was applied on the timeline: 3 nodes set.'; problems = @() } },
            [pscustomobject]@{ name = 'Clip 1 v2'; finish = [pscustomobject]@{ state = 'failed'; said = ''; problems = @('Resolve gave no word on the house finish, so it is recorded as not applied') } },
            [pscustomobject]@{ name = 'Clip 1 v0' }) } }
        $rows = & $mod { param($m) Show-ResolveRows $m; @((N 'ResolveRows').Children | ForEach-Object { [pscustomobject]@{ Text = $_.Text; Tip = [string]$_.ToolTip } }) } $meta
        Equal $rows.Count 3
        Equal $rows[0].Text 'Clip 1 v1: house finish applied'; Equal $rows[0].Tip 'The house finish was applied on the timeline: 3 nodes set.'
        Equal $rows[1].Text 'Clip 1 v2: house finish failed'; if ($rows[1].Tip -notmatch 'no word on the house finish') { throw $rows[1].Tip }
        Equal $rows[2].Text 'Clip 1 v0: house finish not recorded'
        $none = & $mod { Show-ResolveRows ([pscustomobject]@{ record = [pscustomobject]@{ stage = 'found' } }); (N 'ResolveRows').Children.Count }; Equal $none 0
    } finally { if ($mod) { try { & $mod { Close-Page } } catch { } }; Reset-W1Env } }
Check 'B: no new gold: the controls use the theme''s switch, tick, segment and link styles, and the drawn All clips and Settings pages keep at most three gold things' {
    $l = [IO.File]::ReadAllText((Join-Path $root 'Library-Page.ps1')); foreach ($n in 'FinishOn', 'FinishCurve', 'FinishEdge', 'FinishGrain', 'FinishDefault') { if ($l -notmatch "x:Name=`"$n`" Style=`"\{StaticResource (Sw|Tick|Link)\}`" MinHeight=`"44`"") { throw "$n is not a theme style with a 44 px hit area" } }
    if ($l -match 'x:Name="Finish[^"]*"[^>]*\$\(\$c\.Accent\)') { throw 'a finish control is gold' }
    foreach ($pg in 'records', 'settings') {
        $facts = Join-Path $w1Base "gold-$pg.txt"; $env:CLIPSTUDIO_RECORDINGS = $w1Base; $env:CLIPSTUDIO_SKIN = 'controlroom'; $env:CLIPSTUDIO_LIGHT = '0'; $env:CLIPSTUDIO_ROOM_FACTS = $facts; $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $null = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Home.ps1') -Preview (Join-Path $w1Base "gold-$pg.png") -Page $pg -PreviewMenu folded -SkipSkinPick 2>&1 | Out-String } finally { $ErrorActionPreference = $eap; Reset-W1Env }
        $g = @([IO.File]::ReadAllLines($facts) | Where-Object { $_ -match '^gold (\d+)' }); if (-not $g.Count) { throw "$pg wrote no gold count" }; if ([int]($g[0] -replace '^gold (\d+).*$', '$1') -gt 3) { throw "$pg : $($g[0])" } } }

# ---------------- C: the AI-tells audit's text items, Control room ----------------
Check 'C1: in Control room small text is not set in capitals (button words and figures in mono are kept); Forest still sets it in capitals' {
    $f = New-W1Recordings 'c1'
    $r = Get-W1Shown 'home' 'controlroom' $f.Root
    $small = @($r.Shown | Where-Object { $_.Size -le 12.5 -and $_.Text -match '[a-z]' }); if ($small.Count -lt 5) { throw "only $($small.Count) small texts in lower case: $(($r.Shown | Where-Object { $_.Size -le 12.5 } | ForEach-Object { $_.Text }) -join ' | ')" }
    foreach ($t in 'Your recordings [1]', 'Details') { if (-not @($r.Shown | Where-Object { $_.Text -ceq $t }).Count) { throw "'$t' is not shown in sentence case" } }
    $fig = @($r.Shown | Where-Object { $_.Text -match '^\d+(\.\d+)? (GB|MB)$' }); if (-not $fig.Count -or $fig[0].Face -notmatch 'Mono') { throw 'the size is not a mono figure' }
    $fo = Get-W1Shown 'home' 'forest' $f.Root
    $low = @($fo.Shown | Where-Object { $_.Size -le 12.5 -and $_.Text -cmatch '[a-z]' -and $_.Text -notmatch '^\d' }); $caps = @($fo.Shown | Where-Object { $_.Size -le 12.5 -and $_.Text -cmatch '[A-Z]{3}' -and $_.Text -cnotmatch '[a-z]' })
    if ($caps.Count -lt 3) { throw "Forest lost its capitals: $(($fo.Shown | Where-Object { $_.Size -le 12.5 } | ForEach-Object { $_.Text }) -join ' | ')" } }
Check 'C2/C3/C4: drawn in Control room, Home and Stages show no middle dot, no filler headline, no "quiet" or "real", and none of the three slogans; a clip with no headline is called by its song and its place' {
    $f = New-W1Recordings 'c2'
    foreach ($pg in 'home', 'stages') {
        $r = Get-W1Shown $pg 'controlroom' $f.Root; $txt = @($r.Shown | ForEach-Object { $_.Text })
        $dot = @($txt | Where-Object { $_.Contains([string][char]0xB7) }); if ($dot.Count) { throw "$pg shows a middle dot: $($dot -join ' | ')" }
        $fill = @($txt | Where-Object { $_ -match '(?i)no title yet|no headline yet\)|^no headline yet$' }); if ($fill.Count) { throw "$pg shows a filler: $($fill -join ' | ')" }
        $words = @($txt | Where-Object { $_ -match '(?i)\bquiet\b|\breal(ly)?\b|nobody has listened|nobody judged it|you post, not the app' }); if ($words.Count) { throw "$pg says: $($words -join ' | ')" }
        if (-not @($txt | Where-Object { $_ -match 'Let Me Love U Better, at 9:47' }).Count) { throw "$pg does not name the clip by its song and place: $($txt -join ' | ')" }
    } }
Check 'C4/C5: the slogans are gone from the stage lines in every look, and the long lines are said short in Control room with the whole sentence kept' {
    $r = Get-ClipStageRecord (Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' 'A written headline') 'gameplay' 'passed' 'A written headline') $stU
    foreach ($id in $script:StageOrder) { if ([string]$r.stages.$id.line -match '(?i)nobody has listened|nobody judged|you post, not the app') { throw "$id : $($r.stages.$id.line)" } }
    if ($r.stages.check.line -notmatch 'measured only') { throw $r.stages.check.line }
    Equal (Get-RoomShortLine 'No headline on Mixed: one is only ever written, never made up. Type one in Found clips, then make the clip again.') 'No headline. Type one in Found clips, then make the clip again.'
    Equal (Get-RoomShortLine 'The song part ends and their words follow, 0:41 into the found clip. It ends on a sentence end (a full stop heard after "this." at 10:41).') 'Song ends at 0:41, then their words. Ends on a full stop at 10:41.'
    Equal (Get-RoomShortLine 'Not written: the tool knows which song this is about and what is said after it, not what the claim is. Give it a headline in Review.') 'No headline: the finder knows the song and what is said after it, not the point. Write one on the Edit tab.'
    Equal (Get-RoomShortLine 'Some other line.') ''
    Equal (Get-ClipShownName ([pscustomobject]@{ clip = 'x highlight 01 at 0-09-47'; title = ''; needsHeadline = $true; song = [pscustomobject]@{ title = 'Let Me Love U Better' } }) '' -WithTime) 'Let Me Love U Better, at 9:47'
    Equal (Get-ClipShownName ([pscustomobject]@{ clip = 'x highlight 01 at 1-02-03'; title = '' })) 'At 1:02:03 in the recording'
    Equal (Get-ClipShownName ([pscustomobject]@{ clip = 'x highlight 01 at 0-09-47'; title = 'Written' }) '' -WithTime) 'Written' }
Check 'C6: in Control room the "in the recording" line is grey and the status square is not gold while a job runs; the older looks keep their colours' {
    $p = [IO.File]::ReadAllText((Join-Path $root 'Preview-Monitor.ps1')); if ($p -notmatch [regex]::Escape('x:Name="PvWhere" Text="" FontFamily="$monoFont" FontSize="12" Foreground="$(if ($c.Room) { $c.Sub } else { $songBg })"')) { throw 'the where line is still gold' }
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')); if ($h -notmatch [regex]::Escape("(N 'StatusDot').Fill = (New-Object Windows.Media.BrushConverter).ConvertFromString(`$(if (@(`$jobs).Count) { `$(if (`$c.Room) { `$c.Text } else { `$c.Accent }) }")) { throw 'the status square still turns gold' } }

Remove-Item $w1Base -Recurse -Force -ErrorAction SilentlyContinue
