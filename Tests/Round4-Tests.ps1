# One person, one clip, one place for its words (round 4): UNDER or OVER decided once, the fixed slot and its one bottom edge, the eye line,
# the slim song line's real height, the real row count of a caption line, and the check that holds a caption to the eye line.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root.
# Not meant to be run by itself. Everything here is made up: no ffmpeg, no files kept, no AI. ASCII-only source.
Write-Output 'One person, one clip, one place for its words: UNDER or OVER, the fixed slot, the eye line and the slim song line:'
function New-R4Item([string]$kind, [double]$from, [double]$to, [double]$boxH, [double]$stand) { return [pscustomobject]@{ Name = $kind; Kind = $kind; From = $from; To = $to; BoxH = $boxH; Stand = $stand } }
function New-R4Const([int]$n, [double]$v) { $a = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $a[$i] = $v }; return $a }
$script:r4Anton = $false; try { Add-Type -AssemblyName System.Drawing; $null = New-Object Drawing.FontFamily('Anton'); $script:r4Anton = $true } catch { $script:r4Anton = $false }
Check 'the choice: 0 or 1 item with no room is UNDER, 2 or more is OVER, and the setting below is always UNDER' {
    Equal (Get-OneWordsKind 'above' 0) 'under'; Equal (Get-OneWordsKind 'above' 1) 'under'; Equal (Get-OneWordsKind 'above' 2) 'over'; Equal (Get-OneWordsKind 'above' 16) 'over'
    Equal (Get-OneWordsKind 'below' 0) 'under'; Equal (Get-OneWordsKind 'below' 2) 'under'; Equal (Get-OneWordsKind 'below' 40) 'under'
    Equal (Get-OneWordsKind 'above' 1 $true) 'over'; Equal (Get-OneWordsKind 'above' 1 $false) 'under'; Equal (Get-OneWordsKind 'below' 1 $true) 'under' }      # the one item with no room is the headline: it could not keep 80 px under his chin, so the clip is OVER
Check 'an item has no room when the chin as seen plus 12 px is under the top of its box standing on its line; the box is the item''s own height' {
    $chin = New-R4Const 100 1380.0
    $items = @((New-R4Item 'caption' 1.0 2.0 105.0 1508.0), (New-R4Item 'caption' 3.0 4.0 245.0 1508.0), (New-R4Item 'headline' 0.0 3.0 135.0 1500.0), (New-R4Item 'card' 5.0 9.0 160.0 1700.0))
    $r = @(Get-OneNoRoom $items $chin 0.2 1.0)
    Equal $r[0].NoRoom 'False'; Equal $r[1].NoRoom 'True'; Equal $r[2].NoRoom 'True'; Equal $r[3].NoRoom 'False'; Equal $r[1].Chin 1380
    $chin2 = New-R4Const 100 1600.0; $lo = @(Get-OneNoRoom $items $chin2 0.2 1.0); Equal ($lo | Where-Object { $_.NoRoom }).Count 4
    $chin3 = New-R4Const 100 1340.0; $hi = @(Get-OneNoRoom $items $chin3 0.2 1.0); Equal $hi[0].NoRoom 'False'; Equal $hi[2].NoRoom 'False' }
Check 'only the seconds of an item count: a low chin elsewhere in the clip does not take its room away' {
    $chin = New-R4Const 100 1300.0; for ($i = 50; $i -lt 70; $i++) { $chin[$i] = 1700.0 }
    $r = @(Get-OneNoRoom @((New-R4Item 'caption' 1.0 2.0 105.0 1508.0), (New-R4Item 'caption' 11.0 12.5 105.0 1508.0)) $chin 0.2 1.0); Equal $r[0].NoRoom 'False'; Equal $r[1].NoRoom 'True' }
Check 'the real row count: a line of 12 to 20 letters in the brand''s condensed face takes one row, where the round 3 estimate (length over letters per row) said two' {
    if (-not $script:r4Anton) { Skip 'the brand''s face (Anton) is not on this PC'; return }
    $fs = [double](Get-CapFontSize 'Anton' 80.0); $room = 870.0; $old = [int](Get-CaptionLineChars 1080 1920 80.0)
    $lines = @('I mean out', 'Fucking', 'That''s it,', 'for me.', 'I mean his vocals', 'there''s no way, bro.', 'standing', 'like where his')
    foreach ($t in $lines) { $rw = Get-CaptionRows $t 'Anton' $fs $room; Equal $rw 1 }
    if ([int][Math]::Ceiling(20 / [double]$old) -lt 2) { throw "the old estimate of $old letters a row does not make a 20 letter line two rows" }
    $long = 'this line is much too long to sit on one single row of the clip'; if ((Get-CaptionRows $long 'Anton' $fs $room) -lt 2) { throw 'a long line is one row' } }
Check 'the chest-row count reads 0 for the lines of a clip like clip 04: 28 lines at the tight pick, none has its box on the chin' {
    if (-not $script:r4Anton) { Skip 'the brand''s face (Anton) is not on this PC'; return }
    $fs = [double](Get-CapFontSize 'Anton' 80.0); $items = @(); $texts = @('I mean out', 'Fucking', 'standing', 'for me.', 'That''s it,', 'sounded.', 'Crazy.', 'I mean his', 'his vocal', 'like where', 'his vocals', 'there''s no way, bro.')
    for ($i = 0; $i -lt 28; $i++) { $t = $texts[$i % $texts.Count]; $rw = Get-CaptionRows $t 'Anton' $fs 870.0; $items += (New-R4Item 'caption' (10.0 + 2 * $i) (11.5 + 2 * $i) (Get-CaptionBoxH $rw $fs) 1508.0) }
    $r = @(Get-OneNoRoom $items (New-R4Const 400 1330.0) 0.2 1.0); Equal @($r | Where-Object { $_.NoRoom }).Count 0
    $old = 0; foreach ($t in $texts) { $rows = [int][Math]::Ceiling($t.Length / 11.0); if (1.25 * $fs * $rows + 12 + 1330 -gt 1508) { $old++ } }; if ($old -lt 1) { throw 'the round 3 count would not have counted these lines' } }
Check 'the box of a caption: one row is three quarters of its font size, each more row adds a whole size' {
    Equal ([Math]::Round((Get-CaptionBoxH 1 140.0), 1)) 105; Equal ([Math]::Round((Get-CaptionBoxH 2 140.0), 1)) 245; Equal ([Math]::Round((Get-CaptionBoxH 0 140.0), 1)) 105 }
Check 'the fixed slot: B is at most 480, at or above the least eye line less 20 px, and the same number for every line' {
    $eye = New-R4Const 100 800.0; for ($i = 40; $i -lt 60; $i++) { $eye[$i] = 430.0 }
    $a = Get-OneSlotBottom $eye 0.2 @(@(1.0, 3.0), @(8.5, 11.0)) 105.0 1.0; Equal $a.B 410; Equal $a.Raised 'False'; Equal $a.EyeLeast 430
    $b = Get-OneSlotBottom $eye 0.2 @(@(1.0, 3.0), @(14.0, 15.0)) 105.0 1.0; Equal $b.B 480; if ($b.B -gt 480) { throw 'B past 480' }
    $none = Get-OneSlotBottom $eye 0.2 @() 105.0 1.0; Equal $none.B 480
    $k = 0.5; $h = Get-OneSlotBottom (New-R4Const 100 800.0) 0.2 @(, @(1.0, 3.0)) 52.0 $k; Equal $h.B 240 }
Check 'B is never so high that one row does not fit under 250 px: it is raised to 250 plus one row, and says so' {
    $eye = New-R4Const 100 300.0; $r = Get-OneSlotBottom $eye 0.2 @(, @(1.0, 3.0)) 105.0 1.0; Equal $r.B 355; Equal $r.Raised 'True'
    $ok = Get-OneSlotBottom (New-R4Const 100 600.0) 0.2 @(, @(1.0, 3.0)) 105.0 1.0; Equal $ok.B 480; Equal $ok.Raised 'False' }
Check 'a two-row line grows upward and never above 250: it is set smaller until its box fits under B, and a line that fits keeps its size' {
    $font = 'Arial'; $fs = 140.0; $room = 870.0; $b = 480.0
    $short = Get-OneOverFit 'for me.' $font $fs $room $b 1.0; Equal $short.Fs 140; Equal $short.Fit 'True'; Equal $short.Scale 1
    $txt = 'I mean his vocals were so good'; $rows0 = Get-CaptionRows $txt $font $fs $room; if ($rows0 -lt 2) { throw "the test line is $rows0 row" }
    $f = Get-OneOverFit $txt $font $fs $room $b 1.0; if (-not $f.Fit) { throw 'it did not fit' }; if ($f.Fs -ge 140) { throw 'it was not made smaller' }
    $top = $b - (Get-CaptionBoxH $f.Rows $f.Fs); if ($top -lt 250 - 0.001) { throw "its top is at $top px" }
    $hopeless = Get-OneOverFit ('word ' * 40) $font $fs $room 400.0 1.0; Equal $hopeless.Fit 'False' }
Check 'every caption of an OVER clip is written bottom-anchored at the same B: an and pos in the subtitle file, and a smaller size only where asked' {
    $tmp = Join-Path (Get-ClipTempDir) ('r4-' + [Guid]::NewGuid().ToString('N') + '.ass')
    try {
        $cs = @(); foreach ($i in 0..3) { $cs += [pscustomobject]@{ Start = 1.0 + 2 * $i; End = 2.5 + 2 * $i; Text = "line $i here"; Place = 'over'; BottomY = 437; FsOver = $(if ($i -eq 2) { 111 } else { $null }) } }
        $cs += [pscustomobject]@{ Start = 12.0; End = 13.0; Text = 'under line'; Place = 'under'; BottomY = $null; FsOver = $null }
        New-AssFile -OutPath $tmp -Cues $cs -Style 'classic' -W 1080 -H 1920 -CapSize 140
        $txt = [IO.File]::ReadAllText($tmp); $d = @($txt -split "`n" | Where-Object { $_ -match '^Dialogue: 0,' })
        Equal $d.Count 5; foreach ($i in 0..3) { if ($d[$i] -notmatch [regex]::Escape('{\an2\pos(540,437)')) { throw "line $i is not at B: $($d[$i])" } }
        if ($d[2] -notmatch [regex]::Escape('\fs111')) { throw 'the smaller size was not written' }; if ($d[0] -match '\\fs\d') { throw 'a line that fits was given a size' }
        if ($d[4] -match 'an2\\pos') { throw 'an under line was put in the slot' }
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue } }
Check 'the face is aimed for the slot: one enlargement for the whole clip, the top of his face box at the aim where the crop can lower him, higher where the camera picture''s edge stops it' {
    $seatS = [pscustomobject]@{ X = 1777.0; Y = 837.0; W = 570.0; H = 758.0; Cx = 2062.0; Cy = 1216.0 }; $regS = [pscustomobject]@{ X = 1089; Y = 0; W = 2751; H = 2160 }
    $res = @()
    foreach ($eyeY in 900.0, 700.0) {
        $lay = Get-FaceLayout 1080 1920 3840 2160 @($seatS) $regS; $n = 80; $tt = New-Object double[] $n; $ex = New-Object double[] $n; $ey = New-Object double[] $n; $fh = New-Object double[] $n
        for ($i = 0; $i -lt $n; $i++) { $tt[$i] = $i * 0.2; $ex[$i] = 2062.0; $ey[$i] = $eyeY; $fh[$i] = 650.0 }
        $r = Set-OnePersonPan $lay ([pscustomobject]@{ T = $tt; Ex = $ex; Ey = $ey; Fh = $fh; Seen = 1.0 }) $regS 1080 1920; Equal $r.Ok 'True'
        $aim = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $aim[$i] = 510.0 }
        $op = Get-OneOverPan $lay.PanBase 1080 1920 1.0 $aim; if (-not $op) { throw 'no OVER pan' }
        if ([Math]::Abs($op.S - [Math]::Max([double]$lay.PanBase.SFill, 1.0)) -gt 0.001) { throw "the enlargement is $($op.S)" }
        $res += , $op
        if ($op.FaceTop.Length -lt 60) { throw 'no path' }
        $lay.Pan = $op; $c = Get-FacesChain '0:v' '' $lay 1080 1920 @() $null; if ($c -match 'eval=frame' -or $c -notmatch '^\[0:v\]crop=') { throw "the OVER picture is not the plain crop chain: $c" } }
    $mid = $res[0].FaceTop[40]; if ([Math]::Abs($mid - 510.0) -gt 20.0) { throw "the face top stands at $mid px, aimed at 510" }
    $edge = $res[1].FaceTop[40]; if ($edge -ge 480.0) { throw "against the camera picture's edge the face top is $edge px: it should stand higher than the aim" }
    $eyeL = $res[0].EyeLine[40]; $ft = $res[0].FaceTop[40]; $ch = $res[0].Chin[40]; if ([Math]::Abs($eyeL - ($ft + 0.30 * ($ch - $ft))) -gt 0.5) { throw 'the eye line is not the face box top plus 0.30 of its height' }
    if ($res[0].Speed -gt [double]$script:PanSpeedMax * 1.05) { throw "the crop slides at $($res[0].Speed) px a second" } }
Check 'the aim is higher while the headline is up, eased in and out, and the same everywhere else' {
    $a = Get-OneAimSeries 100 0.2 510.0 640.0 0.0 3.2
    if ([Math]::Abs($a[0] - 640.0) -gt 0.001 -or [Math]::Abs($a[10] - 640.0) -gt 0.001) { throw 'not at the headline aim while the headline is up' }
    if ($a[30] -ne 510.0 -or $a[99] -ne 510.0) { throw 'not at the caption aim later' }; if ($a[17] -le 510.0 -or $a[17] -ge 640.0) { throw 'not eased out' }
    $none = Get-OneAimSeries 50 0.2 510.0 0.0 0.0 3.2; if (@($none | Where-Object { $_ -ne 510.0 }).Count) { throw 'no headline, yet the aim moved' } }
Check 'a caption fails "no words over a face" only at the eye line or lower; a headline or a card still fails at 3 percent of the face box' {
    $f = [pscustomobject]@{ X = 100.0; Y = 500.0; W = 400.0; H = 500.0 }      # eye line 650
    $cap = { param($y, $h) [pscustomobject]@{ X = 100.0; Y = [double]$y; W = 400.0; H = [double]$h; What = 'the caption "x"'; Kind = 'caption' } }
    if (Get-WordsOnFaceVerdict $f (& $cap 400 200) 1.0) { throw 'a caption over the forehead (bottom 600) failed' }
    if (Get-WordsOnFaceVerdict $f (& $cap 300 349) 1.0) { throw 'a caption ending 1 px above the eye line failed' }
    if (-not (Get-WordsOnFaceVerdict $f (& $cap 400 250) 1.0)) { throw 'a caption reaching the eye line passed' }
    if (-not (Get-WordsOnFaceVerdict $f (& $cap 550 300) 1.0)) { throw 'a caption over the mouth passed' }
    if (Get-WordsOnFaceVerdict $f ([pscustomobject]@{ X = 700.0; Y = 600.0; W = 200.0; H = 200.0; What = 'x'; Kind = 'caption' }) 1.0) { throw 'a caption beside the face failed' }
    $hd = { param($y, $h) [pscustomobject]@{ X = 100.0; Y = [double]$y; W = 400.0; H = [double]$h; What = 'the headline "x"'; Kind = 'headline' } }
    if (-not (Get-WordsOnFaceVerdict $f (& $hd 400 130) 1.0)) { throw 'a headline over 6 percent of the face passed' }
    if (Get-WordsOnFaceVerdict $f (& $hd 400 105) 1.0) { throw 'a headline over 1 percent of the face failed' }
    $bar = [pscustomobject]@{ X = 100.0; Y = 480.0; W = 400.0; H = 40.0; What = 'the player bar'; Kind = 'bar' }; if (-not (Get-WordsOnFaceVerdict $f $bar 1.0)) { throw 'a bar over 4 percent of the face passed' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')); if ($t -notmatch 'Get-WordsOnFaceVerdict \$f \$b') { throw 'the check does not use the rule' } }
Check 'the slim song line: capitals 36 to 40 px, and it reserves the height it really takes (its gap and its whole row), not a guess' {
    $fs = Get-SlimFontSize 1.0; $cap = $fs * [double]$script:SlimCapRatio; if ($cap -lt 36 -or $cap -gt 40) { throw "capitals of $cap px" }
    $room = Get-SlimRoom $fs 1.0; Equal $room ([double]$script:SlimGap + [double]$script:SlimRowH * $fs); if ($room -lt $fs + 1) { throw "it reserves $room px for a row of $fs px" }
    $half = Get-SlimRoom (Get-SlimFontSize 0.5) 0.5; if ([Math]::Abs($half - 0.5 * $room) -gt 2.0) { throw 'the room does not scale with the frame' } }
Check 'an UNDER headline block with a slim line ends at or above 1520 px, the slim line included' {
    foreach ($bottom in 1400.0, 1508.0, 1560.0, 1600.0) {
        $room = Get-SlimRoom (Get-SlimFontSize 1.0) 1.0; $nb = Get-UnderSlimBottom 600.0 $bottom $room 1.0
        $slimBottom = $nb + [double]$script:SlimGap + [double]$script:SlimRowH * (Get-SlimFontSize 1.0); if ($slimBottom -gt 1520.001) { throw "a band to $bottom ends at $slimBottom px" }; if ($nb -gt $bottom) { throw 'the band grew' } }
    Equal (Get-UnderSlimBottom 600.0 650.0 200.0 1.0) 710 }
Check 'the headline above his face has a band from 250 px to his face box less 30 px and the slim room; capitals are at least 80 px in it' {
    $n = 60; $ft = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $ft[$i] = 860.0 }
    $b = Get-OneHeadlineBand $ft 0.2 0.0 3.2 1.0 0.0; Equal $b.Top 250; Equal $b.Bottom 570; Equal $b.Ok 'True'      # a face low in the frame: the band stops at 250 + 320, so the headline does not sit low over his forehead
    $room = Get-SlimRoom (Get-SlimFontSize 1.0) 1.0; $ft3 = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $ft3[$i] = 600.0 }
    $bs = Get-OneHeadlineBand $ft3 0.2 0.0 3.2 1.0 $room; Equal $bs.Bottom ([int][Math]::Round(570 - $room)); Equal $bs.Ok 'True'      # a face higher: its top less 30 px and the slim room decide
    $ft2 = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $ft2[$i] = 400.0 }; Equal (Get-OneHeadlineBand $ft2 0.2 0.0 3.2 1.0 0.0).Ok 'False'
    $br = Get-BrandDefaults; $br.template = 'marquee'
    foreach ($bd in @($b, $bs)) { $cv = Get-CoverLayer 'The vocal placement won him over' $br 1080 1920 'c0' $null ([pscustomobject]@{ Top = $bd.Top; Bottom = $bd.Bottom; MaxLines = 2 })
        if (-not $cv.InSlot -or -not $cv.Fit.Fits) { throw "the headline does not fit a band of $($bd.Top) to $($bd.Bottom)" }; if ($cv.CapPx -lt $script:CoverSlotMinCaps) { throw "capitals of $($cv.CapPx) px in a band of $($cv.Room) px" }; if ($cv.Fit.Lines -gt 2) { throw "$($cv.Fit.Lines) lines" } } }
Check 'the card in an OVER clip: it stays away while a caption is up and for gaps under 2.0 s, and stands in gaps of 2.0 s or more' {
    $gone = @(Get-CardGoneSpans @(@(1.0, 5.0), @(6.0, 9.0), @(12.0, 15.0), @(16.5, 18.0)) 0.0 2.0)
    Equal $gone.Count 2; if ([Math]::Abs($gone[0][0] - 1.0) -gt 0.001 -or [Math]::Abs($gone[0][1] - 9.0) -gt 0.001) { throw "first stretch $($gone[0][0]) to $($gone[0][1])" }
    if ([Math]::Abs($gone[1][0] - 12.0) -gt 0.001 -or [Math]::Abs($gone[1][1] - 18.0) -gt 0.001) { throw "second stretch $($gone[1][0]) to $($gone[1][1])" }
    Equal (Get-CardFirstShown ([pscustomobject]@{ HideUntil = 3.2; CardGone = $gone }) 30.0) 9
    Equal (Get-CardFirstShown ([pscustomobject]@{ HideUntil = 3.2; CardGone = @(@(0.0, 3.2), @(3.5, 9.0)) }) 30.0) 3.2 }
Check 'the full card first on screen for good: after the wait for the headline and the stretches it steps aside for' {
    Equal (Get-CardFirstShown ([pscustomobject]@{ HideUntil = 4.2; CardGone = @() }) 20.0) 4.2
    Equal (Get-CardFirstShown ([pscustomobject]@{ HideUntil = 0.0; CardGone = @() }) 20.0) 0
    Equal (Get-CardFirstShown ([pscustomobject]@{ HideUntil = 3.0; CardGone = @(@(0.0, 3.0), @(3.01, 6.5)) }) 20.0) 6.5
    Equal ($null -eq (Get-CardFirstShown ([pscustomobject]@{ HideUntil = 0.0; CardGone = @(, @(0.0, 100.0)) }) 20.0)) 'True' }
Check 'the slim song line is added when the full card is first shown after 3.5 s or never, and not when it is shown by then; it reads TITLE, a dot, Artist' {
    Equal (Test-SlimSongLine 'X' 4.2 3.5) 'True'; Equal (Test-SlimSongLine 'X' $null 3.5) 'True'; Equal (Test-SlimSongLine 'X' 3.4 3.5) 'False'; Equal (Test-SlimSongLine 'X' 0.0 3.5) 'False'; Equal (Test-SlimSongLine '' 9.0 3.5) 'False'
    Equal (Get-SlimSongText 'Let Me Love U Better' 'Ezra') ('LET ME LOVE U BETTER ' + [char]0x00B7 + ' Ezra'); Equal (Get-SlimSongText 'Song' '') 'SONG' }
Check 'the headline check fails on capitals of 64 px and passes on 82, with the words the brief gives' {
    $bad = Get-HeadlineCapVerdict ([pscustomobject]@{ text = 'x'; capPx = 64 }); Equal $bad.Value 'capitals 64 px'; Equal $bad.Said 'The headline''s capital letters are 64 px tall, under the 80 px the brand needs.'
    if ($null -ne (Get-HeadlineCapVerdict ([pscustomobject]@{ text = 'x'; capPx = 82 }))) { throw '82 px failed' }; if ($null -ne (Get-HeadlineCapVerdict ([pscustomobject]@{ text = 'x' }))) { throw 'a headline with no recorded size failed' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')); if ($t -notmatch 'Get-HeadlineCapVerdict \$head') { throw 'the headline check does not use the rule' } }
Check 'Convert-Clip carries the setting, the decision and the record; what round 3 left (per-line places, switches, the variable-zoom chain) is gone' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    foreach ($m in "'lowChinWords'", 'Set-OneWordsPicture', 'wordsKind', 'slotBottom', 'noRoom', 'Get-OneWordsKind', 'Get-OneOverPan', 'Get-CardFirstShown') { if ($t -notmatch [regex]::Escape($m)) { throw "Convert-Clip.ps1 does not have $m" } }
    foreach ($m in 'captionPlaces', 'captionSwitches', 'captionChest', 'Get-OnePlaceWish', 'Get-OneWordFit', 'Get-OneLoosePan', 'Get-PanVarChain', 'Get-OneLeanSpans', 'Get-OneHeadlinePlace', 'TopY') { if ($t -match [regex]::Escape($m)) { throw "Convert-Clip.ps1 still has $m" } }
    foreach ($f in 'Reaction-Layers.ps1', 'Reaction-Picture.ps1', 'Caption-Styles.ps1') { $u = [IO.File]::ReadAllText((Join-Path $root $f)); foreach ($m in 'Get-OnePlaceWish', 'Get-OneWordFit', 'Get-OneLoosePan', 'Get-PanVarChain', 'Get-OneVarPath', 'Get-OneLeanSpans', 'Get-OneLooseWeight', 'Get-OneHeadlinePlace', 'Join-OneSpans') { if ($u -match [regex]::Escape($m)) { throw "$f still has $m" } } } }
