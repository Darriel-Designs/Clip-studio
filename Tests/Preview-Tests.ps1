# The Preview monitor (round G3 of the Control room rebuild, 11-28): the page the app opens on, showing one finished clip big at 9:16 with its checks, its song and talk on a timeline,
# its waveform, a playhead and his Resolve notes. Every number on it comes from the clip's record or from a measurement of the clip file.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root. Not meant to be run by itself.
# Everything here is made up: two small clips with records in a temp folder (made with ffmpeg; the checks that need it say SKIPPED without it), pictures drawn by Clip-Home.ps1 -Preview
# (no window of the app opens, no video is played, nothing calls an AI), and the pages are built in a module of their own and never shown. ASCII-only source.
Write-Output 'Preview monitor:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }
. (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Preview-Model.ps1')

$pvDir = Join-Path $env:TEMP ('clipstudio-preview-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $pvDir | Out-Null
$pvOld = @{}; foreach ($n in 'CLIPSTUDIO_RECORDINGS', 'CLIPSTUDIO_SKIN', 'CLIPSTUDIO_LIGHT', 'CLIPSTUDIO_PREVIEW_DRAW', 'CLIP_PREVIEW_AT', 'CLIP_PREVIEW_CLIP') { $pvOld[$n] = [Environment]::GetEnvironmentVariable($n) }
$pvOldSeen = $script:SeenFile; $pvSeen = Join-Path $pvDir 'seen.json'; [IO.File]::WriteAllText($pvSeen, '{}'); $script:SeenFile = $pvSeen      # nobody has watched the made-up clips; the real list of watched clips is never read or written
$pvDot = [string][char]0xB7
$pvHaveFf = $false; try { $pvHaveFf = [bool](Get-ClipFfmpeg) } catch { $pvHaveFf = $false }
function Reset-PvEnv { foreach ($n in $pvOld.Keys) { [Environment]::SetEnvironmentVariable($n, $pvOld[$n]) } }
function Get-PvRgb($brushOrColor) { $col = $brushOrColor; if ($brushOrColor -is [Windows.Media.SolidColorBrush]) { $col = $brushOrColor.Color } elseif ($brushOrColor -is [string]) { $col = [Windows.Media.ColorConverter]::ConvertFromString($brushOrColor) }; return ('{0:X2}{1:X2}{2:X2}' -f $col.R, $col.G, $col.B) }

# Two finished clips in a made-up recordings folder. RICH: a headline, a moment with one song span that opens on the hook line, a map with one cut, six checks (four pass), and three Resolve notes (one beyond the clip).
# THIN: only the entry and a bare record: no headline, no moment, no checks, no notes.
function New-PvFixture([string]$Recs) {
    $ff = Get-ClipFfmpeg; $recName = '2026-11-20 10-00-00'
    $hl = Join-Path $Recs "Highlights\$recName"; $fm = Join-Path $hl 'Formatted'; New-Item -ItemType Directory -Force $fm | Out-Null
    $rich = "$recName highlight 01 at 0-09-47"; $thin = 'thin clip'
    foreach ($b in $rich, $thin) {
        $out = Join-Path $fm "$b mix 9x16.mp4"
        [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=270x480:rate=30:duration=12', '-f', 'lavfi', '-i', 'sine=frequency=330:duration=12', '-t', '12', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $out) 'Normal')
    }
    (Get-Item -LiteralPath (Join-Path $fm "$thin mix 9x16.mp4")).LastWriteTime = (Get-Date).AddMinutes(-30)
    $ck = { param($id, $name, $res, $val, $said) [pscustomobject]@{ id = $id; name = $name; result = $res; value = $val; said = $said } }
    $checks = @(
        (& $ck 'song-heard' 'The song is heard, and is about 75 percent of the clip' 'pass' '7.5 s of the song in a clip of 12.0 s (63%)' '')
        (& $ck 'song-first' 'The song is heard inside the first 3 seconds' 'pass' '0.0 s' '')
        (& $ck 'reaction-shown' 'The reaction shows while the song plays' 'pass' '' '')
        (& $ck 'first-frame' 'The first frame is not black and has a face' 'fail' 'no face found' 'The first frame has no face on it.')
        (& $ck 'loudness' 'Loudness' 'pass' '-14.2 LUFS' '')
        (& $ck 'song-card' 'The song card shows the song''s title' 'not checked' '' 'no song title was established'))
    $note = { param($t, $f, $s) [pscustomobject]@{ when = '2026-11-20 12:00:00'; by = 'you'; text = $t; frame = $f; seconds = $s } }
    $rec = [pscustomobject]@{ v = 1; rev = 1; made = '2026-11-20 11:00:00'; how = 'new'; fps = 30; stage = 'built'; stageWhen = '2026-11-20 11:00:00'; stageBy = 'the app'; stageWhy = 'made up'; versions = @(); built = @(); numbers = [pscustomobject]@{ likes = $null }
        timelines = @([pscustomobject]@{ name = 'Let me love v1'; version = 1; notes = @((& $note '[Resolve v1, frame 90, 3.0 s] Fix this cut' 90 3.0), (& $note '[Resolve v1, frame 285, 9.5 s] Louder here' 285 9.5), (& $note '[Resolve v1, frame 2970, 99.0 s] far away' 2970 99.0)) }) }
    $e1 = [pscustomobject]@{ clip = $rich; title = 'Let me love U better'
        moment = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 587.0; end = 595.5; seconds = 8.5; by = 'measured'; opens = 'hook line'; line = 'let me love u better'; part = 'hook' }; pieces = @(); songSeconds = 7.5; songShare = 0.63; length = 12 }
        map_mix = [pscustomobject]@{ s0 = 0; e = 13; T0 = 0; cuts = @([pscustomobject]@{ from = 7; to = 8 }) }
        check_mix = [pscustomobject]@{ result = 'needs a look'; checks = $checks }; record = $rec }
    $e2 = [pscustomobject]@{ clip = $thin; title = ''; record = [pscustomobject]@{ v = 1; rev = 1; fps = 30; stage = 'built'; stageWhen = 'x'; stageBy = 'read from disk'; stageWhy = 'made up'; versions = @(); built = @() } }
    $mf = Join-Path $hl 'clips.json'; [IO.File]::WriteAllText($mf, (ConvertTo-Json -InputObject @($e1, $e2) -Depth 12), (New-Object Text.UTF8Encoding($false)))
    return [pscustomobject]@{ Recs = $Recs; Hl = $hl; Formatted = $fm; MetaFile = $mf; RichFile = (Join-Path $fm "$rich mix 9x16.mp4"); ThinFile = (Join-Path $fm "$thin mix 9x16.mp4") }
}
function New-PvPage([string]$skin) {
    $env:CLIPSTUDIO_SKIN = $skin; $env:CLIPSTUDIO_LIGHT = '0'; $env:CLIPSTUDIO_PREVIEW_DRAW = '1'
    $m = New-Module -Name ('PvTest_' + [Guid]::NewGuid().ToString('N')) -ArgumentList (Join-Path $root 'Preview-Monitor.ps1') -ScriptBlock { param($p) . $p -Embedded; Export-ModuleMember -Function Enter-Page, Leave-Page, Close-Page }
    & $m { param($f) $script:SeenFile = $f } $pvSeen
    return [pscustomobject]@{ Mod = $m; Content = (& $m { $script:PageContent }) }
}
function Find-Pv($page, [string]$name) { return (& $page.Mod { param($n) $win.FindName($n) } $name) }
function Get-PvKids($page) { return @(& $page.Mod { @($cv.Children) }) }
function Get-PvAll($start) {
    $out = New-Object Collections.ArrayList; $stack = New-Object Collections.Stack; $stack.Push($start)      # depth first, in the order the page lists them
    while ($stack.Count) { $e = $stack.Pop(); [void]$out.Add($e); if ($e -is [Windows.DependencyObject]) { $kids = @(); foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($e)) { if ($ch -is [Windows.DependencyObject]) { $kids += , $ch } }; for ($i = $kids.Count - 1; $i -ge 0; $i--) { $stack.Push($kids[$i]) } } }
    return @($out)
}
function Get-PvPicture([string]$skin, [string]$recs, [string]$name, [string]$page = 'preview') {
    $png = Join-Path $pvDir "$name.png"; if (Test-Path $png) { Remove-Item $png -Force }
    $env:CLIPSTUDIO_SKIN = $skin; $env:CLIPSTUDIO_LIGHT = '0'; $env:CLIPSTUDIO_RECORDINGS = $recs; $env:CLIP_PREVIEW_AT = '5'
    $args2 = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Clip-Home.ps1'), '-Preview', $png, '-PreviewMenu', 'folded', '-SkipSkinPick'); if ($page) { $args2 += @('-Page', $page) }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $out = & (Get-ClipHostExe) @args2 2>&1 | Out-String } finally { $ErrorActionPreference = $eap; Reset-PvEnv }
    return [pscustomobject]@{ Png = $png; Out = $out }
}

# ---------- the small pure functions ----------
Check 'the timecode counts frames of the clip''s own rate: 30 and 60 fps (and 25, 29.97), and says "--" for a frame it cannot know' {
    Equal (Format-PreviewTimecode (368 / 30.0) 30) '00:00:12:08'
    Equal (Format-PreviewTimecode 0 30) '00:00:00:00'
    Equal (Format-PreviewTimecode (1799 / 30.0) 30) '00:00:59:29'
    Equal (Format-PreviewTimecode 60 30) '00:01:00:00'
    Equal (Format-PreviewTimecode (3725 + 15 / 30.0) 30) '01:02:05:15'
    Equal (Format-PreviewTimecode 1.5 60) '00:00:01:30'
    Equal (Format-PreviewTimecode (119 / 60.0) 60) '00:00:01:59'
    Equal (Format-PreviewTimecode 60 60) '00:01:00:00'
    Equal (Format-PreviewTimecode (12 / 25.0) 25) '00:00:00:12'
    Equal (Format-PreviewTimecode 1.0 29.97) '00:00:00:29'
    Equal (Format-PreviewTimecode 7.4 0) '00:00:07:--'
    Equal (Format-PreviewTimecode -3 30) '00:00:00:00'
}
Check 'a click on the timeline is a time and a time is a place on it, held inside the clip, and the two agree' {
    Equal (ConvertTo-PreviewSeekTime 646 1292 12) 6; Equal (ConvertTo-PreviewSeekTime 0 1292 12) 0; Equal (ConvertTo-PreviewSeekTime 1292 1292 12) 12
    Equal (ConvertTo-PreviewSeekTime -40 1292 12) 0; Equal (ConvertTo-PreviewSeekTime 5000 1292 12) 12; Equal (ConvertTo-PreviewSeekTime 100 0 12) 0
    Equal (ConvertTo-PreviewX 3 1292 12) 323; Equal (ConvertTo-PreviewX 99 1292 12) 1292; Equal (ConvertTo-PreviewX -1 1292 12) 0
    foreach ($x in 0, 1, 17, 323, 646, 1000, 1292) { $t = ConvertTo-PreviewSeekTime $x 1292 53.4; if ([Math]::Abs((ConvertTo-PreviewX $t 1292 53.4) - $x) -gt 0.000001) { throw "x $x came back as $(ConvertTo-PreviewX $t 1292 53.4)" } }
    Equal (Format-PreviewLength 53) '0:53'; Equal (Format-PreviewLength 125.4) '2:05'; Equal (Format-PreviewLength 0.4) '0:00'
    Equal (Format-PreviewRecClock 587) '9:47'; Equal (Format-PreviewRecClock 482) '8:02'; Equal (Format-PreviewRecClock 3725) '1:02:05'
}
Check 'the opening page rule: Preview when there is a finished clip to preview, else Recordings (the old Home), and Clip-Home applies it when no page is asked for' {
    Equal (Get-OpeningPage 0) 'home'; Equal (Get-OpeningPage 1) 'preview'; Equal (Get-OpeningPage 6) 'preview'
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    if ($h -notmatch '\[string\]\$Page = '''',') { throw 'a window with no page asked for still opens on home' }
    if ($h -notmatch 'if \(-not \$Page\) \{ \$Page = ''home''; try \{ \$Page = Get-OpeningPage @\(Get-MadeClipFiles\)\.Count \}') { throw 'Clip-Home does not ask Get-OpeningPage with the count of finished clips' }
}
Check 'the ruler runs from 0 to the clip''s length, the timeline blocks sit where the spans say, and the waveform is gold under song and grey under talk (pure functions)' {
    $tk = @(Get-PreviewRulerTicks 53 1292); Equal $tk[0].Label '00:00'; Equal $tk[0].X 0; Equal $tk[-1].Label '00:53'; Equal $tk[-1].X 1292; Equal $tk[1].Label '00:10'
    $tk = @(Get-PreviewRulerTicks 12 1292); Equal $tk[0].Label '00:00'; Equal $tk[-1].Label '00:12'; Equal $tk[-1].X 1292
    $bl = @([pscustomobject]@{ Kind = 'song'; A = 0.0; B = 7.5; Label = 'SONG' }, [pscustomobject]@{ Kind = 'you'; A = 7.5; B = 12.0; Label = 'YOU' })
    $rc = @(Get-PreviewBlockRects $bl 12 1292); Equal $rc[0].X 0; Equal $rc[0].Width 808; Equal $rc[1].X 808; Equal $rc[1].Width 484; Equal ($rc[0].Width + $rc[1].Width) 1292
    $peaks = @(1..120 | ForEach-Object { 0.5 }); $bars = @(Get-PreviewWaveBars $peaks 12 1292 100 $bl 4.0)
    Equal $bars.Count 323; foreach ($b in $bars) { $mid = ($b.X + 2) / 1292 * 12; $want = $(if ($mid -lt 7.5) { 'song' } else { 'you' }); if ([Math]::Abs($mid - 7.5) -gt 0.05 -and $b.Kind -ne $want) { throw "the bar at $($b.X) is $($b.Kind), wanted $want" } }
    Equal $bars[0].H 50
    Equal @(Get-PreviewWaveBars @() 12 1292 100 $bl).Count 0
}

# ---------- the menu ----------
Check 'the menu shows ten pages, Preview first and Recordings (the old Home, Tag home) second, and every other button keeps its name, Tag and place' {
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    $order = @([regex]::Matches($h, '<RadioButton x:Name="(Nav\w+)" GroupName="nav" Tag="(\w+)"') | ForEach-Object { $_.Groups[1].Value + ':' + $_.Groups[2].Value })
    Equal ($order -join ',') 'NavPreview:preview,NavHome:home,NavReview:review,NavStages:stages,NavRecords:records,NavPost:post,NavBrand:brand,NavSocials:socials,NavResolve:resolve,NavSettings:settings'
    $b0 = $h.IndexOf('x:Name="SideMenu"'); $blk = $h.Substring($b0, $h.IndexOf('</Window>', $b0) - $b0)
    $labels = @([regex]::Matches($blk, 'Tag="lbl" Text="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    Equal ($labels -join ',') 'Preview,Recordings,Found clips,Stages,Library,Post,Brand,My socials,Resolve,Settings'
    Equal ([regex]::Matches($h, 'GroupName="nav"').Count) 10
    if ($h -notmatch '\$navNames = ''NavPreview'', ''NavHome'', ''NavReview'', ''NavStages'', ''NavRecords'', ''NavPost'', ''NavBrand'', ''NavSocials'', ''NavResolve'', ''NavSettings''') { throw 'the list of pages is not the ten' }
    if ($h -notmatch "preview = 'Preview-Monitor\.ps1'") { throw 'the Preview page has no file' }
    if (-not (Test-Path (Join-Path $root 'Preview-Monitor.ps1'))) { throw 'Preview-Monitor.ps1 is missing' }
    if ($h -notmatch "@\('CountPreview', \`$script:unseenN\)" -or $h -notmatch 'x:Name="CountPreview" Tag="cnt"') { throw 'Preview has no count in brackets (the finished clips not yet watched)' }
}
Check 'Preview is in every look''s menu, reachable by its Tag, and its count is the finished clips he has not watched (the same number the Library''s dot counts)' {
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    if ($h -notmatch 'function Update-LibraryDot \{\s*\$n = 0; try \{ \$n = Get-UnseenMadeCount \}[^\r\n]*\r?\n\s*\$script:unseenN = \$n') { throw 'the count is not the unwatched finished clips' }
}

# ---------- the clips (needs ffmpeg to make two small ones) ----------
$pvPages = New-Object Collections.ArrayList
try {
    if (-not $pvHaveFf) { Skip 'the Preview page on made-up clips: its numbers, blocks, waveform, markers, thin record, pictures (no ffmpeg on this PC)' }
    else {
        $env:CLIPSTUDIO_RECORDINGS = (Join-Path $pvDir 'recs'); $fx = New-PvFixture $env:CLIPSTUDIO_RECORDINGS
        $metaHash0 = (Get-FileHash -LiteralPath $fx.MetaFile).Hash; $tree0 = @(Get-ChildItem -LiteralPath $fx.Recs -Recurse | ForEach-Object { $_.FullName }) -join '|'
        $files = @(Get-PreviewClipFiles)
        $richFi = Get-Item -LiteralPath $fx.RichFile; $facts = Get-PreviewFacts $richFi; $model = Get-PreviewModel $richFi $facts $false
        $len = [double]$model.Length

        Check 'the clips to preview are the finished clips, newest first, and a clip he has watched goes after the ones he has not' {
            Equal $files.Count 2; Equal $files[0].File.Name (Split-Path $fx.RichFile -Leaf); Equal $files[0].Seen $false
            Equal @(Get-MadeClipFiles).Count 2
            [IO.File]::WriteAllText($pvSeen, ('{"' + $fx.RichFile.ToLower().Replace('\', '\\') + '": "' + $richFi.LastWriteTimeUtc.Ticks + '"}'))
            $f2 = @(Get-PreviewClipFiles); Equal $f2[0].File.Name (Split-Path $fx.ThinFile -Leaf); Equal $f2[1].Seen $true
            Equal (Get-UnseenMadeCount) 1
            [IO.File]::WriteAllText($pvSeen, '{}')
        }
        Check 'the record''s numbers are read as they are: title, where it sits in the recording, opening, song share, checks n of m, the length and picture rate measured off the file' {
            if ([Math]::Abs($len - 12.0) -gt 0.2) { throw "the length is $len" }
            Equal $model.Fps 30; Equal $model.Title 'Let me love U better'; Equal $model.RecClock '9:47'; Equal $model.Opening 'Opens on the hook line'; Equal $model.SongPct 63
            Equal $model.ChecksTotal 6; Equal $model.ChecksPassed 4; Equal $model.Checks[3].Name 'The first frame is not black and has a face'; Equal $model.Checks[3].Result 'fail'; Equal $model.Checks[5].Result 'not checked'
            Equal $model.Markers.Count 2; Equal $model.Markers[0].T 3; Equal $model.Markers[0].Text 'Fix this cut'; Equal $model.Markers[1].T 9.5; Equal $model.Markers[1].Text 'Louder here'
            Equal $model.Blocks.Count 2
            Equal $model.Blocks[0].Kind 'song'; if ([Math]::Abs($model.Blocks[0].A) -gt 0.01 -or [Math]::Abs($model.Blocks[0].B - 7.5) -gt 0.01) { throw "song block $($model.Blocks[0].A) to $($model.Blocks[0].B)" }
            Equal $model.Blocks[1].Kind 'you'; if ([Math]::Abs($model.Blocks[1].A - 7.5) -gt 0.01 -or [Math]::Abs($model.Blocks[1].B - 12.0) -gt 0.01) { throw "talk block $($model.Blocks[1].A) to $($model.Blocks[1].B)" }
            Equal $model.Blocks[0].Label 'SONG, HOOK'; Equal $model.Blocks[1].Label 'YOU'      # a comma between the parts, not a middle dot (engine list item 7)
            Equal $model.Blocks[0].Part 'hook'; Equal $model.Blocks[1].Part ''      # the song part alone, as the record names it, for a page to word itself
            $rc = @(Get-PreviewBlockRects $model.Blocks $len 1292); Equal $rc[0].Part 'hook'; Equal $rc[1].Part ''
            Equal ([string](Get-PreviewBlockRects @([pscustomobject]@{ Kind = 'song'; A = 0.0; B = 1.0; Label = 'SONG' }) 2.0 100)[0].Part) ''      # a block from elsewhere with no Part gives an empty one
            foreach ($b in @($model.Blocks)) { if (([string]$b.Label).Contains($pvDot)) { throw "a label carries a middle dot: $($b.Label)" } }
        }
        Check 'a thin record (no headline, no moment, no checks, no notes) gives a thin model: nothing in it is made up, and it says what is missing' {
            $tm = Get-PreviewModel (Get-Item -LiteralPath $fx.ThinFile) (Get-PreviewFacts (Get-Item -LiteralPath $fx.ThinFile)) $false
            Equal $tm.Title ''; Equal $tm.RecClock ''; Equal $tm.Opening ''; Equal $tm.SongPct $null; Equal $tm.ChecksTotal 0; Equal @($tm.Blocks).Count 0; Equal @($tm.Markers).Count 0
            if ([Math]::Abs([double]$tm.Length - 12.0) -gt 0.2) { throw 'its length is measured from the file, so it is there' }
            $said = @($tm.Missing) -join ' | '
            foreach ($w in 'no headline', 'no moment', 'no checks', 'no Resolve markers') { if ($said -notmatch $w) { throw "the missing list does not say '$w': $said" } }
        }

        $pg = New-PvPage 'controlroom'; [void]$pvPages.Add($pg); $cc = Get-ClipTheme 'controlroom'
        & $pg.Mod { Enter-Page }
        Check 'the page builds in Control room and the numbers on screen equal the record: title, length, song share, opening, place in the recording, checks n/m and the state of each check' {
            Equal (Find-Pv $pg 'PvTitle').Text 'LET ME LOVE U BETTER'; Equal (Find-Pv $pg 'PvWhere').Text '9:47 in the recording'
            Equal (Find-Pv $pg 'PvNumbers').Text 'Opens on the hook line, 63% song, 12 seconds'
            Equal (Find-Pv $pg 'PvLenFig').Text '0:12'; Equal (Find-Pv $pg 'PvChecksFig').Text '4/6'
            Equal (Find-Pv $pg 'PvWhich').Text 'Clip 1 of 2, not heard yet'
            $rows = @(Get-PvAll (Find-Pv $pg 'PvChecks') | Where-Object { $_ -is [Windows.Controls.Grid] -and $_.Tag -eq 'check' }); Equal $rows.Count 6
            $names = @($rows | ForEach-Object { @(Get-PvAll $_ | Where-Object { $_ -is [Windows.Controls.TextBlock] -and $_.Tag -eq 'name' })[0].Text })
            Equal ($names -join '/') (@($model.Checks | ForEach-Object { $_.Name }) -join '/')
            $marks = @($rows | ForEach-Object { $r = @(Get-PvAll $_ | Where-Object { $_ -is [Windows.Controls.TextBlock] -and $_.Tag -in 'pass', 'state' })[0]; if ($r.Tag -eq 'pass') { 'pass' } else { $r.Text } })
            Equal ($marks -join ',') 'pass,pass,pass,failed,pass,not checked'
        }
        Check 'the timeline blocks sit where the record''s spans say, in pixels, with the song in the accent labelled SONG and his talk in grey labelled YOU' {
            $kids = Get-PvKids $pg; $blocks = @($kids | Where-Object { $_ -is [Windows.Controls.Border] } | Sort-Object { [Windows.Controls.Canvas]::GetLeft($_) })
            Equal $blocks.Count 2
            $exp = @(@{ A = 0.0; B = 7.5; Kind = 'song' }, @{ A = 7.5; B = 12.0; Kind = 'you' })
            for ($i = 0; $i -lt 2; $i++) {
                $x0 = [int][Math]::Round($exp[$i].A / $len * 1292, [MidpointRounding]::AwayFromZero); $x1 = [int][Math]::Round($exp[$i].B / $len * 1292, [MidpointRounding]::AwayFromZero)
                Equal ([Windows.Controls.Canvas]::GetLeft($blocks[$i]) - 24) $x0; Equal $blocks[$i].Width ($x1 - $x0); Equal $blocks[$i].Tag $exp[$i].Kind
            }
            Equal (Get-PvRgb $blocks[0].Background) (Get-PvRgb $cc.Accent); Equal (Get-PvRgb $blocks[1].Background) (Get-PvRgb $cc.SegOn)
            Equal $blocks[0].Child.Text 'Song: hook'; Equal $blocks[1].Child.Text 'You'
            $ruler = @($kids | Where-Object { $_ -is [Windows.Controls.TextBlock] -and $_.Tag -eq 'tick' }); Equal $ruler[0].Text '00:00'; Equal $ruler[-1].Text '00:12'
        }
        Check 'the waveform is gold under song and grey under talk, and his Resolve markers sit at their times with the note in a tooltip (the one beyond the clip is left out)' {
            $kids = Get-PvKids $pg; $bars = @($kids | Where-Object { $_ -is [Windows.Shapes.Rectangle] -and $_.Tag -eq 'wave' })
            if ($bars.Count -lt 300) { throw "only $($bars.Count) waveform bars" }
            $songBars = @($bars | Where-Object { ([Windows.Controls.Canvas]::GetLeft($_) - 24) / 1292 * $len -lt 7.0 }); $talkBars = @($bars | Where-Object { ([Windows.Controls.Canvas]::GetLeft($_) - 24) / 1292 * $len -gt 8.0 -and ([Windows.Controls.Canvas]::GetLeft($_) - 24) / 1292 * $len -lt 11.0 })
            foreach ($b in $songBars) { if ((Get-PvRgb $b.Fill) -ne (Get-PvRgb $cc.Accent)) { throw 'a bar under the song is not gold' } }
            foreach ($b in $talkBars) { if ((Get-PvRgb $b.Fill) -ne (Get-PvRgb $cc.Faint)) { throw 'a bar under his talk is not grey' } }
            $mk = @($kids | Where-Object { $_ -is [Windows.Shapes.Rectangle] -and $_.Tag -eq 'marker' } | Sort-Object { [Windows.Controls.Canvas]::GetLeft($_) }); Equal $mk.Count 2
            Equal $mk[0].ToolTip 'Fix this cut'; Equal $mk[1].ToolTip 'Louder here'
            if ([Math]::Abs([Windows.Controls.Canvas]::GetLeft($mk[0]) + 5 - 24 - 3.0 / $len * 1292) -gt 0.001 -or [Math]::Abs([Windows.Controls.Canvas]::GetLeft($mk[1]) + 5 - 24 - 9.5 / $len * 1292) -gt 0.001) { throw 'a marker is not at its time' }
        }
        Check 'the picture is a 9:16 box holding a real decoded frame of the clip, shown whole (Uniform, never stretched or cropped), with a blurred dimmed copy of the same picture at the sides' {
            $pic = Find-Pv $pg 'PvPicture'; Equal ($pic.Width / $pic.Height) 0.5625
            $poster = Find-Pv $pg 'PvPoster'; if (-not $poster.Source -or $poster.Source.PixelWidth -lt 100) { throw 'no decoded frame under the video' }
            Equal ([string]$poster.Stretch) 'Uniform'; Equal ([string](Find-Pv $pg 'Media').Stretch) 'Uniform'
            $blur = Find-Pv $pg 'PvBlur'; if ($blur.Source -ne $poster.Source) { throw 'the sides are not the same picture' }
            if ($blur.Effect -isnot [Windows.Media.Effects.BlurEffect] -or $blur.Opacity -ge 1) { throw 'the sides are not blurred and dimmed' }
            $mon = Find-Pv $pg 'Monitor'; if ($mon.Width -le $pic.Width -or $mon.Height -ne $pic.Height) { throw 'the monitor is not wider than the picture' }
        }
        Check 'exactly one gold Button on the page (Play clip, with SPACE at its right edge); previous and next are quiet' {
            $btns = @(Get-PvAll $pg.Content | Where-Object { $_ -is [Windows.Controls.Button] }); $gold = (Get-PvRgb $cc.Main)
            $g = @($btns | Where-Object { $_.Background -is [Windows.Media.SolidColorBrush] -and (Get-PvRgb $_.Background) -eq $gold }); Equal $g.Count 1; Equal $g[0].Name 'PvPlay'
            Equal $btns.Count 3
            $texts = @(Get-PvAll $g[0] | Where-Object { $_ -is [Windows.Controls.TextBlock] } | ForEach-Object { $_.Text }); Equal ($texts -join ',') 'PLAY CLIP,SPACE'
            $sp = @(Get-PvAll $g[0] | Where-Object { $_ -is [Windows.Controls.TextBlock] })[1]; Equal ([string]$sp.HorizontalAlignment) 'Right'
            if ((Get-PvRgb (Find-Pv $pg 'PvTally').Background) -eq $gold) { throw 'the tally is gold' }
        }
        Check 'the tally is the theme''s Tally key (red), followed by CLIP n OF m and whether it has been heard' {
            Equal (Get-PvRgb (Find-Pv $pg 'PvTally').Background) (Get-PvRgb $cc.Tally); Equal $cc.Tally '#FFFF3B30'
            Equal (@(Get-PvAll (Find-Pv $pg 'PvTally') | Where-Object { $_ -is [Windows.Controls.TextBlock] })[0].Text) 'PREVIEW'
            & $pg.Mod { $script:cur.Seen = $true; Set-PvWhich }; Equal (Find-Pv $pg 'PvWhich').Text 'Clip 1 of 2, heard'
            & $pg.Mod { $script:cur.Seen = $false; Set-PvWhich }
            $kids = Get-PvKids $pg; $ph = @($kids | Where-Object { $_.Tag -eq 'playhead' }); Equal $ph.Count 1; Equal (Get-PvRgb $ph[0].Fill) (Get-PvRgb $cc.Tally)
        }
        Check 'the playhead and the timecode follow a position (6 s of a 30 fps clip is 00:00:06:00), and a click or drag on the timeline seeks there' {
            & $pg.Mod { Set-PvPosition 6.0 }
            Equal (Find-Pv $pg 'PvTimecode').Text '00:00:06:00'
            $ph = @((Get-PvKids $pg) | Where-Object { $_.Tag -eq 'playhead' })[0]; if ([Math]::Abs([Windows.Controls.Canvas]::GetLeft($ph) + 1 - 24 - 6.0 / $len * 1292) -gt 0.001) { throw 'the playhead is not at 6 s' }
            $fake = New-Object PSObject; Add-Member -InputObject $fake -MemberType ScriptMethod -Name GetPosition -Value { param($el) [Windows.Point]::new(24 + 323, 100) }
            & $pg.Mod { param($e) Move-PvSeek $e } $fake
            if ([Math]::Abs((& $pg.Mod { $script:at }) - 323 / 1292 * $len) -gt 0.0001) { throw 'a click at 323 did not seek there' }
            Equal (Find-Pv $pg 'PvTimecode').Text (Format-PreviewTimecode (323 / 1292 * $len) 30)
            Add-Member -InputObject $fake -MemberType ScriptMethod -Name GetPosition -Value { param($el) [Windows.Point]::new(99999, 100) } -Force
            & $pg.Mod { param($e) Move-PvSeek $e } $fake; if ([Math]::Abs((& $pg.Mod { $script:at }) - $len) -gt 0.0001) { throw 'a drag past the end did not stop at the end' }
            & $pg.Mod { Set-PvPosition 0.0 }
        }
        Check 'play toggles the one main button between PLAY CLIP and PAUSE CLIP, and next and previous move through the clips (Left and Right keys do the same)' {
            & $pg.Mod { Switch-PvPlay }; Equal (Find-Pv $pg 'PvPlayText').Text 'PAUSE CLIP'; & $pg.Mod { Switch-PvPlay }; Equal (Find-Pv $pg 'PvPlayText').Text 'PLAY CLIP'
            $prev = Find-Pv $pg 'PvPrev'; $next = Find-Pv $pg 'PvNext'; Equal $prev.IsEnabled $false; Equal $next.IsEnabled $true
            $next.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)); Equal (Find-Pv $pg 'PvWhich').Text 'Clip 2 of 2, not heard yet'
            Equal $next.IsEnabled $false; Equal $prev.IsEnabled $true
            $prev.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)); Equal (Find-Pv $pg 'PvWhich').Text 'Clip 1 of 2, not heard yet'
            $src = [IO.File]::ReadAllText((Join-Path $root 'Preview-Monitor.ps1'))
            foreach ($k in "'Space' \{ \`$e\.Handled = \`$true; Switch-PvPlay \}", "'Left' \{ \`$e\.Handled = \`$true;", "'Right' \{ \`$e\.Handled = \`$true;") { if ($src -notmatch $k) { throw "the key handler is missing: $k" } }
        }
        Check 'the thin record draws without error and shows nothing invented: no checks figure, no song share, no blocks, no markers, the plain truth where they would be' {
            & $pg.Mod { Show-PvClip 1 }
            Equal (Find-Pv $pg 'PvNumbers').Text '12 seconds'; Equal (Find-Pv $pg 'PvTitle').Text ''; Equal (Find-Pv $pg 'PvWhere').Text 'No headline yet'; Equal ([string](Find-Pv $pg 'PvWhere').Visibility) 'Visible'
            Equal ([string](Find-Pv $pg 'PvChecksFigBox').Visibility) 'Collapsed'; Equal (Find-Pv $pg 'PvLenFig').Text '0:12'
            $nc = @(Get-PvAll (Find-Pv $pg 'PvChecks') | Where-Object { $_ -is [Windows.Controls.TextBlock] }); Equal $nc.Count 1; Equal $nc[0].Text 'No checks on record for this clip.'
            $kids = Get-PvKids $pg
            Equal @($kids | Where-Object { $_ -is [Windows.Controls.Border] }).Count 0; Equal @($kids | Where-Object { $_.Tag -eq 'marker' }).Count 0
            Equal @($kids | Where-Object { $_ -is [Windows.Controls.TextBlock] -and $_.Tag -eq 'noblocks' }).Count 1
            if (@($kids | Where-Object { $_.Tag -eq 'wave' }).Count -lt 300) { throw 'the sound is not drawn' }
            if ((Find-Pv $pg 'PvNumbers').Text -match '%|Opens') { throw 'a number that is not in the record is on screen' }
            & $pg.Mod { Show-PvClip 0 }
        }
        Check 'the page builds in the older looks too (studio and forest) with the same numbers, the tally in the theme''s red and one main button' {
            foreach ($sk in 'studio', 'forest') {
                $p2 = New-PvPage $sk; [void]$pvPages.Add($p2); $cs = Get-ClipTheme $sk; & $p2.Mod { Enter-Page }
                Equal (Find-Pv $p2 'PvChecksFig').Text '4/6'; Equal (Find-Pv $p2 'PvLenFig').Text '0:12'; Equal (Find-Pv $p2 'PvNumbers').Text "Opens on the hook line $pvDot 63% song $pvDot 12 seconds"
                Equal (Get-PvRgb (Find-Pv $p2 'PvTally').Background) (Get-PvRgb $cs.Bad)
                $g = @(Get-PvAll $p2.Content | Where-Object { $_ -is [Windows.Controls.Button] -and $_.Background -is [Windows.Media.SolidColorBrush] -and (Get-PvRgb $_.Background) -eq (Get-PvRgb $cs.Main) }); Equal $g.Count 1
                if (@((Get-PvKids $p2) | Where-Object { $_ -is [Windows.Controls.Border] }).Count -ne 2) { throw "$sk lost the blocks" }
            }
        }
        Check 'Clip-Home -Preview draws the page with a real decoded frame in Control room and in studio, opens on it when no page is asked for, and opens on Recordings when there is no clip' {
            foreach ($sk in 'controlroom', 'studio') {
                $r = Get-PvPicture $sk $fx.Recs "preview-$sk"
                if (-not (Test-Path $r.Png) -or (Get-Item $r.Png).Length -lt 20000) { throw "$sk drew no picture: $($r.Out)" }
                if ($r.Out -notmatch 'page shown: preview;') { throw "$sk did not show the Preview page: $($r.Out)" }
                $bmp = New-Object Drawing.Bitmap $r.Png
                try { $seen = @{}; foreach ($x in (430..640 | Where-Object { $_ % 14 -eq 0 })) { foreach ($y in (140..560 | Where-Object { $_ % 20 -eq 0 })) { $seen[$bmp.GetPixel($x, $y).ToArgb()] = 1 } }; if ($seen.Count -lt 6) { throw "${sk}: the picture area is flat ($($seen.Count) colours), so no frame was drawn" } } finally { $bmp.Dispose() }
            }
            $r = Get-PvPicture 'controlroom' $fx.Recs 'preview-default' ''; if ($r.Out -notmatch 'page shown: preview;') { throw "no page asked for, with clips, did not open on Preview: $($r.Out)" }
            $none = Join-Path $pvDir 'norecs'; New-Item -ItemType Directory -Force $none | Out-Null
            $r = Get-PvPicture 'controlroom' $none 'preview-none' ''; if ($r.Out -match 'page shown') { throw "no clips did not open on Recordings: $($r.Out)" }
            if (-not (Test-Path $r.Png) -or (Get-Item $r.Png).Length -lt 20000) { throw 'Recordings drew no picture' }
            $r = Get-PvPicture 'controlroom' $none 'preview-nopage' 'preview'; if ($r.Out -notmatch 'page shown: preview;' -or -not (Test-Path $r.Png)) { throw "the Preview page with no clips did not draw: $($r.Out)" }
        }
        Check 'with no finished clip the page says so, disables its buttons and draws nothing else' {
            $env:CLIPSTUDIO_RECORDINGS = (Join-Path $pvDir 'norecs'); $p3 = New-PvPage 'controlroom'; [void]$pvPages.Add($p3); & $p3.Mod { Enter-Page }
            if ((Find-Pv $p3 'PvEmpty').Text -notmatch 'No finished clips to preview yet') { throw 'it does not say so' }
            Equal ([string](Find-Pv $p3 'PvEmpty').Visibility) 'Visible'; foreach ($n in 'PvPlay', 'PvPrev', 'PvNext') { Equal (Find-Pv $p3 $n).IsEnabled $false }
            Equal @((Get-PvKids $p3)).Count 1; $env:CLIPSTUDIO_RECORDINGS = (Join-Path $pvDir 'recs')
        }
        Check 'the page only reads: his clips.json is unchanged, nothing was written beside the clips, and the stills and sound peaks are cached in the app''s own temp folder' {
            Equal (Get-FileHash -LiteralPath $fx.MetaFile).Hash $metaHash0
            Equal ((@(Get-ChildItem -LiteralPath $fx.Recs -Recurse | ForEach-Object { $_.FullName }) -join '|')) $tree0
            $cd = Get-PreviewCacheDir; Equal $cd (Join-Path (Join-Path $env:TEMP 'clip-review') 'preview')
            if (@(Get-ChildItem -LiteralPath $cd -Filter 'poster-*.jpg').Count -lt 1) { throw 'no still was cached' }
            if (@(Get-ChildItem -LiteralPath $cd -Filter 'peaks-*.txt').Count -lt 1) { throw 'no peaks were cached' }
        }
    }
} finally {
    foreach ($p in $pvPages) { try { & $p.Mod { Close-Page } } catch { } }
    Reset-PvEnv; $script:SeenFile = $pvOldSeen
}
Check 'the page is calm: no animation but the playhead, no AI call, no job started, nothing written to a record, and the two files are plain ASCII' {
    foreach ($f in 'Preview-Monitor.ps1', 'Preview-Model.ps1') {
        $t = [IO.File]::ReadAllText((Join-Path $root $f))
        if ($t -match 'Storyboard|BeginAnimation|DoubleAnimation|ColorAnimation|ThicknessAnimation') { throw "$f animates something" }
        if ($t -match 'Start-Process|Run-Hidden|Invoke-Claude|claude\.exe|Invoke-WebRequest|Invoke-RestMethod|Update-ClipMeta|Edit-ClipRecord|Add-MissingClipRecords') { throw "$f calls an AI, starts a job or writes a record" }
        if ($t -match 'innerHTML|insertAdjacentHTML') { throw "$f writes HTML" }
        if ($t -match '[^\x00-\x7F]') { throw "$f is not ASCII" }
    }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Preview-Monitor.ps1'))
    Equal ([regex]::Matches($t, 'New-Object Windows\.Threading\.DispatcherTimer').Count) 1
    if ($t -notmatch 'Set-ClipSeen') { throw 'playing a clip no longer marks it watched' }
}
if (Test-Path $pvDir) { Remove-Item $pvDir -Recurse -Force -ErrorAction SilentlyContinue }
