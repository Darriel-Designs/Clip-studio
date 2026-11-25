# One person who leans in (round 3): words above his face, the picture looser while they are there, the headline placed by his
# face at frame one, a slim song line when the card is late, and the check that holds the headline to 80 px capitals.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root.
# Not meant to be run by itself. Everything here is made up: no ffmpeg, no files, no AI. ASCII-only source.
Write-Output 'One person who leans in: the words above his face, the looser picture, the headline and the song:'
function New-R3Line([double]$a, [double]$b, [string]$text = 'some words') { return [pscustomobject]@{ Start = $a; End = $b; Text = $text } }
# face numbers, one per 0.2 s step, as seen: a constant chin, face box top and lower lip
function New-R3Face([int]$n, [double]$chin, [double]$top, [double]$lip) {
    $c = New-Object double[] $n; $t = New-Object double[] $n; $l = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $c[$i] = $chin; $t[$i] = $top; $l[$i] = $lip }
    return [pscustomobject]@{ Step = 0.2; Chin = $c; FaceTop = $t; Lip = $l } }
Check 'the place is chosen once for a whole line and held: a switch comes only between lines, at the start of one' {
    $ls = @((New-R3Line 0.5 2.0), (New-R3Line 3.0 4.0), (New-R3Line 7.0 8.0), (New-R3Line 12.0 13.0)); $lean = @(, @(3.0, 4.2)) + @(, @(12.0, 13.2))
    $w = @(Get-OnePlaceWish $ls $lean $true); Equal $w.Count 4; Equal ($w | ForEach-Object { $_.Place }) 'under above under above'
    $sw = @(Get-OneSwitches $w); Equal $sw.Count 3
    foreach ($s in $sw) { if (-not @($ls | Where-Object { [Math]::Abs($_.Start - $s.T) -lt 0.001 }).Count) { throw "a switch at $($s.T) s is not at the start of a line" } } }
Check 'no switch within 2.0 s of the last: a short under run between two above lines becomes above' {
    $ls = @((New-R3Line 0.0 1.0), (New-R3Line 3.0 3.9), (New-R3Line 4.3 5.0), (New-R3Line 5.6 6.2)); $lean = @(@(3.0, 4.0), @(5.5, 6.3))
    $w = @(Get-OnePlaceWish $ls $lean $true); Equal ($w | ForEach-Object { $_.Place }) 'under above above above'; Equal @(Get-OneSwitches $w).Count 1 }
Check 'a line that would switch back less than 2.0 s after a switch stays where it is, so no two switches are under 2.0 s apart' {
    $ls = @((New-R3Line 0.0 1.0), (New-R3Line 3.0 3.8), (New-R3Line 4.2 6.0), (New-R3Line 7.0 8.0)); $lean = @(, @(3.0, 3.9))
    $w = @(Get-OnePlaceWish $ls $lean $true); Equal ($w | ForEach-Object { $_.Place }) 'under above above under'
    $sw = @(Get-OneSwitches $w); Equal $sw.Count 2; if ($sw[1].T - $sw[0].T -lt 2.0) { throw "two switches $($sw[1].T - $sw[0].T) s apart" } }
Check 'with low-chin words set to below every line is under and there is no switch, as in round 2' {
    $ls = @((New-R3Line 3.0 4.0), (New-R3Line 5.0 6.0)); $w = @(Get-OnePlaceWish $ls @(, @(3.0, 6.0)) $false); Equal ($w | ForEach-Object { $_.Place }) 'under under'; Equal @(Get-OneSwitches $w).Count 0 }
Check 'the stretches with no room under the chin: gaps under 2.0 s are joined, stretches under 0.6 s dropped' {
    $n = 60; $chin = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $chin[$i] = 1300.0 }
    foreach ($i in 0, 1) { $chin[$i] = 1750.0 }; foreach ($i in 15..19) { $chin[$i] = 1750.0 }; foreach ($i in 25..30) { $chin[$i] = 1750.0 }
    $sp = @(Get-OneLeanSpans $chin 0.2 1420.0 1.0); Equal $sp.Count 1; if ([Math]::Abs($sp[0][0] - 3.0) -gt 0.01 -or [Math]::Abs($sp[0][1] - 6.2) -gt 0.01) { throw "got $($sp[0][0]) to $($sp[0][1])" }
    $none = @(Get-OneLeanSpans $chin 0.2 2000.0 1.0); Equal $none.Count 0 }
Check 'the fit is tested on the face as seen: above when the band over his face is 300 px or more and holds the box, under when the chin clears, else chest' {
    $capSize = 80.0; $wb = 1520.0
    $a = Get-OneWordFit @((New-R3Line 1.0 2.0 'hi' | ForEach-Object { $_ | Add-Member Place 'above' -PassThru })) (New-R3Face 100 1755.0 860.0 1650.0) $wb $capSize 12 1.0
    Equal $a.Places[0].Place 'above'; Equal $a.Places[0].Top 270; Equal $a.Chest 0
    $u = Get-OneWordFit @((New-R3Line 1.0 2.0 'hi' | ForEach-Object { $_ | Add-Member Place 'under' -PassThru })) (New-R3Face 100 1300.0 860.0 1200.0) $wb $capSize 12 1.0; Equal $u.Places[0].Place 'under'
    $c = Get-OneWordFit @((New-R3Line 1.0 2.0 'hi' | ForEach-Object { $_ | Add-Member Place 'under' -PassThru })) (New-R3Face 100 1755.0 860.0 1650.0) $wb $capSize 12 1.0
    Equal $c.Places[0].Place 'chest'; Equal $c.Chest 1; Equal $c.Places[0].Bottom 1520 }
Check 'a line that fits neither place stands on his chest, is counted, and says whether its top is above his lower lip (a miss)' {
    $capSize = 80.0; $wb = 1520.0; $l1 = New-R3Line 1.0 2.0 'hi' | ForEach-Object { $_ | Add-Member Place 'above' -PassThru }; $l2 = New-R3Line 5.0 6.0 'hi' | ForEach-Object { $_ | Add-Member Place 'under' -PassThru }
    $low = Get-OneWordFit @($l1, $l2) (New-R3Face 100 1755.0 500.0 1650.0) $wb $capSize 12 1.0
    Equal $low.Chest 2; Equal $low.LipMiss 2; Equal $low.Places[0].Wish 'above'; Equal $low.Places[0].Place 'chest'
    $hi = Get-OneWordFit @($l2) (New-R3Face 100 1755.0 500.0 1400.0) $wb $capSize 12 1.0; Equal $hi.Chest 1; Equal $hi.LipMiss 0 }
Check 'the headline is placed by his face at its first 0.4 s: under when there is room under his chin for its band, above when not, and a clear chin later does not move it' {
    $n = 60; $c1 = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $c1[$i] = 1750.0 }; $c2 = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $c2[$i] = 1250.0 }; $c3 = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $c3[$i] = $(if ($i -lt 3) { 1250.0 } else { 1750.0 }) }
    Equal (Get-OneHeadlinePlace $c1 0.2 0.0 1520.0 1.0 $true).Place 'above'; Equal (Get-OneHeadlinePlace $c2 0.2 0.0 1520.0 1.0 $true).Place 'under'; Equal (Get-OneHeadlinePlace $c3 0.2 0.0 1520.0 1.0 $true).Place 'under'
    Equal (Get-OneHeadlinePlace $c1 0.2 0.0 1520.0 1.0 $false).Place 'under' }
Check 'the headline above his face has a band from 250 px to his face box less 30 px, at least 300 px tall, and its capitals are at least 80 px' {
    $n = 60; $ft = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $ft[$i] = 860.0 }
    $b = Get-OneHeadlineBand $ft 0.2 0.0 3.2 1.0 0.0; Equal $b.Top 250; Equal $b.Bottom 830; Equal $b.Ok 'True'
    $bs = Get-OneHeadlineBand $ft 0.2 0.0 3.2 1.0 60.0; Equal $bs.Bottom 770; Equal $bs.Ok 'True'
    $ft2 = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $ft2[$i] = 520.0 }; Equal (Get-OneHeadlineBand $ft2 0.2 0.0 3.2 1.0 0.0).Ok 'False'
    $br = Get-BrandDefaults; $br.template = 'marquee'
    foreach ($bd in @($b, $bs)) { $cv = Get-CoverLayer 'The vocal placement won him over' $br 1080 1920 'c0' $null ([pscustomobject]@{ Top = $bd.Top; Bottom = $bd.Bottom; MaxLines = 2 })
        if (-not $cv.InSlot -or -not $cv.Fit.Fits) { throw "the headline does not fit a band of $($bd.Top) to $($bd.Bottom)" }; if ($cv.CapPx -lt $script:CoverSlotMinCaps) { throw "capitals of $($cv.CapPx) px in a band of $($cv.Room) px" }; if ($cv.Fit.Lines -gt 2) { throw "$($cv.Fit.Lines) lines" } } }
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
Check 'the picture is looser only inside the stretches, eased by a smoothstep over at least 0.8 s, starting before the stretch, never a jump' {
    $w = Get-OneLooseWeight @(, @(5.0, 8.0)) 100 0.2 0.8; if ($w[0] -ne 0 -or $w[21] -gt 0.001) { throw 'loose before the ramp starts' }; if ($w[25] -lt 0.999 -or $w[28] -lt 0.999 -or $w[40] -lt 0.999) { throw 'not fully loose when the stretch starts' }
    for ($i = 22; $i -le 25; $i++) { if ($w[$i] -lt $w[$i - 1]) { throw 'not rising' }; if ($w[$i] - $w[$i - 1] -gt 0.6) { throw 'a jump' } }
    if ($w[45] -gt 0.001) { throw "still loose at 9.0 s: $($w[45])" } }
Check 'a looser pan for the stretches: the enlargement falls toward 1.00 only there, by small steps, the crop slides within the limit, and the picture is the variable-zoom chain' {
    $seatS = [pscustomobject]@{ X = 1777.0; Y = 837.0; W = 570.0; H = 758.0; Cx = 2062.0; Cy = 1216.0 }; $regS = [pscustomobject]@{ X = 1089; Y = 0; W = 2751; H = 2160 }
    $lay = Get-FaceLayout 1080 1920 3840 2160 @($seatS) $regS; $n = 60; $tt = New-Object double[] $n; $ex = New-Object double[] $n; $ey = New-Object double[] $n; $fh = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $tt[$i] = $i * 0.2; $ex[$i] = 2062.0; $ey[$i] = $(if ($tt[$i] -lt 4.0) { 1100.0 } else { 1330.0 }); $fh[$i] = 650.0 }
    $r = Set-OnePersonPan $lay ([pscustomobject]@{ T = $tt; Ex = $ex; Ey = $ey; Fh = $fh; Seen = 1.0 }) $regS 1080 1920; Equal $r.Ok 'True'
    $base = $lay.PanBase; if ($base.S -le 1.02) { Skip "the tight pick is $($base.S) times: nothing looser to go to"; return }
    $lp = Get-OneLoosePan $base 1080 1920 @(, @(6.0, 10.0)) 1.0; if (-not $lp) { throw 'no looser pan was made' }
    if ($lp.SMax -gt $base.S + 0.001 -or $lp.SMin -gt 1.0 + 0.02) { throw "enlargement from $($lp.SMin) to $($lp.SMax); the tight pick is $($base.S)" }; if ($lp.SMin -lt $base.SFill - 0.001) { throw 'under what fills the frame' }
    for ($j = 1; $j -lt $lp.Path.S.Length; $j++) { if ([Math]::Abs($lp.Path.S[$j] - $lp.Path.S[$j - 1]) -gt 0.12) { throw "the enlargement jumps by $([Math]::Abs($lp.Path.S[$j] - $lp.Path.S[$j - 1])) in 0.2 s" } }
    if ([Math]::Abs($lp.Path.S[0] - $base.S) -gt 0.001) { throw 'the picture is not tight before the stretch' }
    if ($lp.Speed -gt [double]$script:PanSpeedMax * 1.05) { throw "the crop slides at $($lp.Speed) px a second" }
    if ($lp.FaceTop[40] -le $base.FaceTop[40] + 20) { throw 'there is no more room over his face when the picture is looser' }
    $lay.Pan = $lp; $c = Get-FacesChain '0:v' '' $lay 1080 1920 @() $null; if ($c -notmatch 'eval=frame' -or $c -notmatch 'overlay=x=' -or $c -match 'TT' -or $c -notmatch '^\[0:v\]crop=') { throw $c }
    $c5 = Get-FacesChain 'vot' 'op' $lay 1080 1920 @() @{ Plan = $null; Shift = 5.0 }; if ($c5 -notmatch '\(t\+5\)') { throw "a chain on a later clock does not say so: $c5" }
    $lay.Pan = $base; $c0 = Get-FacesChain '0:v' '' $lay 1080 1920 @() $null; if ($c0 -match 'eval=frame') { throw 'a clip whose enlargement never changes does not use the plain crop chain' }
    if ((Get-OneLoosePan $base 1080 1920 @() 1.0)) { throw 'a pan was made with no stretch' } }
Check 'Convert-Clip carries the setting, the plan and the record' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    foreach ($m in "'lowChinWords'", 'Set-OneWordsPicture', 'captionPlaces', 'songLine', 'Get-CardFirstShown') { if ($t -notmatch [regex]::Escape($m)) { throw "Convert-Clip.ps1 does not have $m" } } }
