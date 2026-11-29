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

$pvDir = Join-Path (Get-ClipTempDir) ('clipstudio-preview-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $pvDir | Out-Null
$pvOld = @{}; foreach ($n in 'CLIPSTUDIO_RECORDINGS', 'CLIPSTUDIO_SKIN', 'CLIPSTUDIO_LIGHT', 'CLIPSTUDIO_PREVIEW_DRAW', 'CLIP_PREVIEW_AT', 'CLIP_PREVIEW_CLIP') { $pvOld[$n] = [Environment]::GetEnvironmentVariable($n) }
$pvOldSeen = $script:SeenFile; $pvSeen = Join-Path $pvDir 'seen.json'; [IO.File]::WriteAllText($pvSeen, '{}'); $script:SeenFile = $pvSeen      # nobody has watched the made-up clips; the real list of watched clips is never read or written
$pvDot = [string][char]0xB7
$pvHaveFf = $false; try { $pvHaveFf = [bool](Get-ClipFfmpeg) } catch { $pvHaveFf = $false }
function Reset-PvEnv { foreach ($n in $pvOld.Keys) { [Environment]::SetEnvironmentVariable($n, $pvOld[$n]) } }
function Get-PvRgb($brushOrColor) { $col = $brushOrColor; if ($brushOrColor -is [Windows.Media.SolidColorBrush]) { $col = $brushOrColor.Color } elseif ($brushOrColor -is [string]) { $col = [Windows.Media.ColorConverter]::ConvertFromString($brushOrColor) }; return ('{0:X2}{1:X2}{2:X2}' -f $col.R, $col.G, $col.B) }

# The two made-up clips are Preview-Model-Tests.ps1's New-PmFixture: the one copy, read out of that file with the parser (as Home-Model-Tests reads Clip-Home.ps1's functions).
$pvFxAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Tests\Preview-Model-Tests.ps1'), [ref]$null, [ref]$null)
$pvFxFn = $pvFxAst.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'New-PmFixture' }, $true) | Select-Object -First 1
if (-not $pvFxFn) { throw 'Preview-Model-Tests.ps1 has no New-PmFixture' }
. ([scriptblock]::Create($pvFxFn.Extent.Text))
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
        $env:CLIPSTUDIO_RECORDINGS = (Join-Path $pvDir 'recs'); $fx = New-PmFixture $env:CLIPSTUDIO_RECORDINGS
        $metaHash0 = (Get-FileHash -LiteralPath $fx.MetaFile).Hash; $tree0 = @(Get-ChildItem -LiteralPath $fx.Recs -Recurse | ForEach-Object { $_.FullName }) -join '|'
        $richFi = Get-Item -LiteralPath $fx.RichFile; $facts = Get-PreviewFacts $richFi; $model = Get-PreviewModel $richFi $facts $false
        $len = [double]$model.Length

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
            $cd = Get-PreviewCacheDir; Equal $cd (Join-Path (Join-Path (Get-ClipTempDir) 'clip-review') 'preview')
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
