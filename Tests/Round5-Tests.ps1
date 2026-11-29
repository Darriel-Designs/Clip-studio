# Round 5: what the pre-swap look found. The shade under a headline in a band has no edge, the crop keeps a big face off the
# frame's side, swears are starred in the words and muted in his voice, the headline check reads a headline that reads, one rule
# for the slim song line, the words-place setting on the Settings page, and the home heading's count.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root.
# Not meant to be run by itself. Everything here is made up: no clip is made, no AI. ASCII-only source.
Write-Output 'Round 5: the shade, the side of the frame, swears, the headline check, the slim line, the words setting, the home count:'
. (Join-Path $root 'Cover-Design.ps1')
function Get-R5Stops([string]$css) {
    $m = [regex]::Match($css, 'linear-gradient\(to bottom,(rgba\([^)]*\) -?\d+px,?){5,7}\)'); if (-not $m.Success) { throw 'no shade of five to seven stops in the cover' }
    return @([regex]::Matches($m.Value, 'rgba\(([^)]*)\) (-?\d+)px') | ForEach-Object { [pscustomobject]@{ A = [double](($_.Groups[1].Value -split ',')[3]); Y = [int]$_.Groups[2].Value } })
}
Check 'the shade in the OVER slot: its stops are in order, it is at full strength to 12 px above the band''s foot and eases out to nothing 28 px under it (40 px), and it rises from above the band''s top' {
    foreach ($foot in 477, 551, 570) {
        $lay = Get-CoverLayer 'He thought this was from 1998' (Get-Brand) 1080 1920 'c0' $null ([pscustomobject]@{ Top = 250; Bottom = $foot; MaxLines = 2 })
        $st = @(Get-R5Stops ([string]$lay.Css + [string]$lay.Html)); for ($i = 1; $i -lt $st.Count; $i++) { if ($st[$i].Y -lt $st[$i - 1].Y) { throw "band to $($foot): stop $i at $($st[$i].Y) px is above stop $($i - 1) at $($st[$i - 1].Y) px (the one-row cut of the pre-swap look)" } }
        Equal $st[3].Y ($foot - 12); Equal $st[-1].Y ($foot + 28); Equal $st[-1].A 0; if ($st[0].Y -ge 250) { throw "the rise starts at $($st[0].Y) px, at or under the band's top: an edge there" }
    } }
Check 'the shade in a band under his chin (no MaxLines) is as before: it rises inside the band, never above its top, and is gone 12 px under its foot' {
    $lay = Get-CoverLayer 'He thought this was from 1998' (Get-Brand) 1080 1920 'c0' $null ([pscustomobject]@{ Top = 1180; Bottom = 1500 })
    $st = @(Get-R5Stops ([string]$lay.Css + [string]$lay.Html)); Equal $st.Count 5; Equal $st[3].Y 1496; Equal $st[4].Y 1512; if ($st[0].Y -lt 1180) { throw "the rise starts at $($st[0].Y) px, above the band's top" }; for ($i = 1; $i -lt $st.Count; $i++) { if ($st[$i].Y -lt $st[$i - 1].Y) { throw 'stops out of order' } } }
Check 'the side guard: a big face that bobs to one side for under a second is kept 24 px off the frame''s side, under the speed limit, where the camera has room' {
    $n = 50; $step = 0.2; $d = 360.0 * $step; $cw = 1080.0; $cx = New-Object double[] $n; $ex = New-Object double[] $n; $fh = New-Object double[] $n
    for ($j = 0; $j -lt $n; $j++) { $cx[$j] = 2250.0; $ex[$j] = 2250.0; $fh[$j] = 800.0 }; for ($j = 30; $j -le 33; $j++) { $ex[$j] = 2050.0 }
    $o = Get-PanSideGuarded $cx $ex $fh $cw 1.0 $d
    for ($j = 0; $j -lt $n; $j++) { $hw = 0.5 * $fh[$j]; $left = ($ex[$j] - $hw) - ($o[$j] - $cw / 2.0); $right = ($o[$j] + $cw / 2.0) - ($ex[$j] + $hw); if ($left -lt 23.5 -or $right -lt 23.5) { throw "at step $j the face is $([int]$left) px from the left and $([int]$right) px from the right" } }
    for ($j = 1; $j -lt $n; $j++) { if ([Math]::Abs($o[$j] - $o[$j - 1]) -gt $d + 0.001) { throw "the crop slides faster than the limit at step $j" } } }
Check 'the side guard reads where the face really was (Rx, the unsmoothed finds) between two looks, and a track without Rx is steered as before' {
    $tr = [pscustomobject]@{ T = [double[]]@(0.0, 0.2, 0.4); Ex = [double[]]@(2000.0, 2000.0, 2000.0); Ey = [double[]]@(900.0, 900.0, 900.0); Fh = [double[]]@(800.0, 800.0, 800.0); Rx = [double[]]@(2000.0, 1800.0, 2000.0) }
    Equal (Get-TrackRawX $tr 0.2) 1800; Equal (Get-TrackRawX $tr 0.1) 1900; Equal (Get-TrackRawX $tr 9.0) 2000
    $t = [IO.File]::ReadAllText((Join-Path $root 'Reaction-Picture.ps1')); if ($t -notmatch '\$cx = Get-PanSideGuarded \$cx \$exr ') { throw 'the guard is not steered by the raw face' }; if ($t -notmatch 'Rx = \$rxx') { throw 'Get-FaceTracks does not keep the raw finds' } }
Check 'the OVER estimate of the slim line works out its stretches with brackets (a comma binds tighter than a minus, so without them it threw and was never counted, rounds 4 and 5)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -match ', @\(\[double\]\$_\.Start - ') { throw 'a pair is still written without brackets round its subtraction' } }
Check 'the side guard changes nothing when the face never comes near a side (clip 04 and every calm clip stay as they were)' {
    $n = 20; $cx = New-Object double[] $n; $ex = New-Object double[] $n; $fh = New-Object double[] $n
    for ($j = 0; $j -lt $n; $j++) { $cx[$j] = 2000.0 + $j; $ex[$j] = 2000.0 + 2 * $j; $fh[$j] = 500.0 }
    $o = Get-PanSideGuarded $cx $ex $fh 1080.0 1.0 72.0; for ($j = 0; $j -lt $n; $j++) { if ($o[$j] -ne $cx[$j]) { throw "step $j moved" } } }
Check 'swears are starred on the first vowel of their root, keep their length, and other words are left alone' {
    $pairs = @(@('fucking', 'f*cking'), @('Fuck', 'F*ck'), @('motherfucker', 'motherf*cker'), @('shit', 'sh*t'), @('bullshit', 'bullsh*t'), @('Shitty', 'Sh*tty'), @('bitch', 'b*tch'), @('bitches', 'b*tches'), @('asshole', '*sshole'), @('cunt', 'c*nt'), @('pussy', 'p*ssy'), @('bastard', 'b*stard'))
    foreach ($p in $pairs) { $got = ConvertTo-StarredSwears $p[0] -Force; Equal $got $p[1]; Equal $got.Length $p[0].Length }
    foreach ($w in 'shitake', 'Dickens', 'class', 'cocktail', 'scunthorpe', 'Damn', 'crazy', 'fuchsia') { Equal (ConvertTo-StarredSwears $w -Force) $w }
    Equal (ConvertTo-StarredSwears 'that was fucking crazy, no shit' -Force) 'that was f*cking crazy, no sh*t' }
Check 'starring follows the setting: "starSwears": false leaves the words as they are; unset is on' {
    $was = $script:StarSwears
    try { $script:StarSwears = $null; Equal (ConvertTo-StarredSwears 'fucking') 'f*cking'; $script:StarSwears = $false; Equal (ConvertTo-StarredSwears 'fucking') 'fucking'; Equal @(Get-SwearSpans @([pscustomobject]@{ Start = 0.0; End = 1.0; Text = 'fucking' })).Count 0 } finally { $script:StarSwears = $was } }
Check 'a starred caption keeps its timing and its lit words: the same Dialogue lines, only the vowel is a star' {
    $f = Join-Path (Get-ClipTempDir) ("r5-ass-" + [Guid]::NewGuid().ToString('N') + '.ass')
    try { New-AssFile -OutPath $f -Cues @([pscustomobject]@{ Start = 1.0; End = 2.0; Text = 'that fucking song' }) -Style 'word' -W 1080 -H 1920
          $ev = @(Get-Content $f | Where-Object { $_ -match '^Dialogue: 0,' }); Equal $ev.Count 3; if (-not ($ev[1] -match '\{\\c&H0000E6FF&\}f\*cking\{')) { throw $ev[1] }; if (@($ev | Where-Object { $_ -match 'fucking' }).Count) { throw 'the swear is drawn in full' }
          if ($ev[0] -notmatch '^Dialogue: 0,0:00:01\.00,0:00:01\.2') { throw $ev[0] } } finally { Remove-Item $f -Force -ErrorAction SilentlyContinue } }
Check 'the headline is starred after its punch markup is read, so a star is never taken for markup' {
    $h = ConvertTo-HookHtml 'this *BEAT* is fucking crazy, no shit'; if ($h -notmatch '<b>BEAT</b>') { throw $h }; if ($h -notmatch 'f\*cking' -or $h -notmatch 'sh\*t') { throw $h }; if ($h -match 'fucking|shit') { throw $h } }
Check 'the mute: the swear''s own word times when the line has them, else the lit word''s share; spans that touch are one; the filter is silence with 20 ms fades, no tone' {
    $c1 = [pscustomobject]@{ Start = 0.8; End = 2.0; Text = 'that was fucking crazy'; Words = @([pscustomobject]@{ S = 0.8; E = 1.0 }, [pscustomobject]@{ S = 1.0; E = 1.2 }, [pscustomobject]@{ S = 1.2; E = 1.6 }, [pscustomobject]@{ S = 1.6; E = 2.0 }) }
    $c2 = [pscustomobject]@{ Start = 5.0; End = 6.0; Text = 'oh shit'; Words = $null }
    $sp = @(Get-SwearSpans @($c1, $c2)); Equal $sp.Count 2; Equal $sp[0][0] 1.2; Equal $sp[0][1] 1.6; Equal ([Math]::Round($sp[1][0], 3)) 5.375; Equal $sp[1][1] 6
    $mf = Get-SwearMuteFilter $sp; if ($mf -notmatch "^asetnsamples=n=48:p=0,volume=volume='clip\(\(abs\(t-1\.4\)-0\.2\)/0\.02\\,0\\,1\)\*clip\(" -or $mf -notmatch ":eval=frame$") { throw $mf }
    if ($mf -match 'sine|anoisesrc|amix') { throw 'something is laid over the word' }; Equal (Get-SwearMuteFilter @()) ''
    $two = @(Get-SwearSpans @([pscustomobject]@{ Start = 0.0; End = 1.0; Text = 'fuck fuck'; Words = @([pscustomobject]@{ S = 0.0; E = 0.5 }, [pscustomobject]@{ S = 0.5; E = 1.0 }) })); Equal $two.Count 1 }
Check 'the mute really is silent under the word and leaves the sound either side as it was (ffmpeg on a tone)' {
    $ff = Get-ClipFfmpeg; if (-not $ff) { Skip 'ffmpeg is not on this PC'; return }
    $w = Join-Path (Get-ClipTempDir) ("r5-mute-" + [Guid]::NewGuid().ToString('N') + '.wav')
    try { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=3', '-af', (Get-SwearMuteFilter @(, @(1.2, 1.6))), $w) 'Normal')
          $lv = { param([double]$a, [double]$b) $o = & cmd /c "`"$ff`" -hide_banner -i `"$w`" -af atrim=$($a):$($b),astats=metadata=0:measure_overall=Peak_level:measure_perchannel=none -f null - 2>&1" | Select-String 'Peak level'; $v = (([string]$o[-1]) -replace '.*Peak level dB: ', '').Trim(); if ($v -eq '-inf') { -999.0 } else { [double]::Parse($v, [Globalization.CultureInfo]::InvariantCulture) } }
          $in = & $lv 1.2 1.6; $before = & $lv 0.5 1.17; $after = & $lv 1.63 2.3
          if ($in -gt -60) { throw "the word is at $in dB, not silent" }; if ([Math]::Abs($before - $after) -gt 0.5 -or $before -lt -19) { throw "the sound either side changed: $before and $after dB" } } finally { Remove-Item $w -Force -ErrorAction SilentlyContinue } }
Check 'the swears are muted LAST, on the finished file after its final levelling (the -14 LUFS levelling moved the sound round a silent word by up to 1.6 dB), on both ways a clip is made, and the render itself mutes nothing' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    if (([regex]::Matches($t, '(?s)Set-ClipLoudness \$out\)\)\.Said\)" \}[^\r\n]*\r?\n\s*if \(\$mute(Spans|J)\.Count\) \{ try \{ Add-SwearMute \$out \$mute(Spans|J) \$cutFin \}')).Count -ne 2) { throw 'the mute does not come straight after the final levelling on both paths' }
    if ($t -match '\[amute\]' -or $t -match "@\('-af', \`$muteJ\)") { throw 'the render still mutes' } }
Check 'the headline check counts words of two letters or more (the "r" and "b" of R&B are not read reliably)' {
    $rb = Get-HeadlineReadBack 'R&B used to actually love people' @([pscustomobject]@{ Text = 'USED TO'; Y = 366; H = 86 }, [pscustomobject]@{ Text = 'ACTUALLY LOVE PEOPLE'; Y = 472; H = 86 }) ''
    Equal @($rb.Want).Count 5; Equal $rb.N 5
    $rb = Get-HeadlineReadBack 'I am back' @([pscustomobject]@{ Text = 'AM BACK'; Y = 0; H = 80 }) ''; Equal @($rb.Want).Count 2; Equal $rb.N 2 }
Check 'the headline check reads a whole headline under its accent rule, and still fails one with a word covered' {
    if (-not (Test-ClipCan 'ReadText')) { Skip "the headline read back under its accent rule: $(Get-ClipVisionWhy 'ReadText')"; return }
    Add-Type -AssemblyName System.Drawing
    $draw = { param([string]$file, [bool]$cover)
        $b = New-Object Drawing.Bitmap 1080, 700; $g = [Drawing.Graphics]::FromImage($b)
        try { $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit; $g.Clear([Drawing.Color]::FromArgb(28, 26, 30)); $fnt = New-Object Drawing.Font('Arial Black', 60, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
              $g.FillRectangle((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 230, 0))), 72, 250, 132, 9)
              $g.DrawString('HE THOUGHT THIS', $fnt, [Drawing.Brushes]::White, 66, 266); $g.DrawString('WAS FROM 1998', $fnt, [Drawing.Brushes]::White, 66, 352)
              if ($cover) { $g.FillRectangle((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(28, 26, 30))), 140, 262, 330, 90) }
              $b.Save($file, [Drawing.Imaging.ImageFormat]::Png) } finally { $g.Dispose(); $b.Dispose() } }
    $f1 = Join-Path (Get-ClipTempDir) ("r5-head-" + [Guid]::NewGuid().ToString('N') + '.png'); $f2 = $f1 -replace '\.png$', '-cut.png'
    try { & $draw $f1 $false; & $draw $f2 $true
          foreach ($pair in @(@($f1, $true), @($f2, $false))) {
              $ls = @(Read-ClipFrameText $pair[0] | ForEach-Object { [pscustomobject]@{ Text = [string]$_.Text; Y = $_.Y * 700; H = $_.H * 700 } })
              $rb = Get-HeadlineReadBack 'He thought this was from 1998' $ls $pair[0]; $ok = ($rb.N -ge [Math]::Ceiling(0.8 * @($rb.Want).Count))
              if ($ok -ne $pair[1]) { throw "$(if ($pair[1]) { 'the whole' } else { 'the covered' }) headline: $($rb.N) of $(@($rb.Want).Count) words read back" } } }
    finally { Remove-Item $f1, $f2 -Force -ErrorAction SilentlyContinue } }
Check 'one rule for the slim song line: the card on screen for good by 3.5 s means no slim line, for the choice and the drawing alike' {
    Equal (Test-SlimRides @(, @(0.5, 3.0)) @() $true 3.2 20.0) 'False'                                     # headline to 3.2 s, nothing after: the card shows at 3.2 s
    Equal (Test-SlimRides @(@(0.5, 3.0), @(3.6, 4.4), @(4.9, 6.0)) @() $true 3.2 20.0) 'True'              # a caption 0.4 s after the headline joins its wait (clip 05)
    Equal (Test-SlimRides @(, @(8.0, 9.0)) @() $false 3.2 20.0) 'False'                                     # UNDER: the card shows when the headline goes
    Equal (Test-SlimRides @(, @(8.0, 9.0)) @(, @(3.0, 5.0)) $false 3.2 20.0) 'True'                         # UNDER: the chin down in the card from 3.0 s keeps it hidden past 3.5 s
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if (([regex]::Matches($t, 'Test-SlimRides ')).Count -lt 3) { throw 'the drawing and both estimates of the choice do not all use Test-SlimRides' }
    if ($t -match '\$goneU0 = |\$barPre = ') { throw 'a hand-made copy of the card''s rule is still in the choice' } }
Check 'Settings has the words-place control in plain words, and saves it as lowChinWords (below for Under your chin, above otherwise)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1'))
    foreach ($need in 'x:Name="LowOver"', 'x:Name="LowUnder"', 'Content="Over your hair"', 'Content="Under your chin"', "\`$out\.lowChinWords = \`$\(if \(\(N 'LowUnder'\)\.IsChecked\) \{ 'below' \} else \{ 'above' \}\)", "lowChinWords\)\.Trim\(\) -eq 'below'\) \{ \(N 'LowUnder'\)\.IsChecked = \`$true \} else \{ \(N 'LowOver'\)\.IsChecked = \`$true \}") { if ($t -notmatch $need) { throw "Settings does not have: $need" } }
    $c = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($c -notmatch "\`$lowAbove = \(\[string\]\`$s\.lowChinWords -ne 'below'\)") { throw 'the clip maker does not read lowChinWords' } }
Check 'the home heading has its count with one recording: the list is made a list' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1')); if ($t -notmatch '\$recs = @\(Get-Recordings\)') { throw 'the recordings are not made a list' }
    $one = @([pscustomobject]@{ File = 'a' }); Equal $one.Count 1 }
