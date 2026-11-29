# A check on every finished clip, before it is shown as made.
#
# After a clip is rendered and its sound levelled, a fixed list of checks is run on the FINISHED FILE, and the result
# is written with the clip (clips.json, "check_<layout>"): pass, fail or not checked for each, the value measured,
# and for a picture fail the frame that failed, saved beside the clip ("<clip> check <which>.jpg").
# A clip that fails any check, or that could not be checked, is marked "needs a look" with its reasons. It is never
# passed as clean. EVERY CHECK FAILS CLOSED: when its tool or its data is missing it says "not checked".
#
# NOBODY HAS LISTENED. These checks measure levels, lengths, frames and word times. They cannot hear a bad join, a
# word clipped by a cut or a joke that does not land, and they do not judge whether the moment is a good one.
#
# The checks:
#   song-heard        (Reactions) the song is in the clip, by the recording's own clock AND by its sound, and is about 75 percent
#                     of it (W-0468): the check passes 60 to 85 percent song, with half a second of give either way, and fails
#                     a clip that is under or over that band (it used to fail any clip where the song was the bigger part)
#   song-first        (Reactions) the song is heard inside the first 3 seconds, before anybody talks about it (W-0467): by the
#                     recording's clock, by its sound, with none of the creator's own words in the opening, and with nothing
#                     before the moment's first piece (W-0481). It says how the clip opens: on the hook line, a sung line, or the start
#   reaction-shown    (Reactions) a face is found in frames taken while the song plays
#   first-frame       the first frame is not black, and (Reactions) has a face found on it
#   black-frozen      no black stretch and no frozen stretch
#   loudness          within 1 LU of -14 LUFS, and the loudest instant at or under -1.0 dBTP
#   picture-sound     the picture and the sound are the same length, within a frame and a half
#   safe-areas        the words put on the clip (captions, the player bar, the headline), read back off its frames, sit
#                     outside the top 250 px, the bottom 400 px and the right rail from 940 px across (on a 1080 x 1920 clip)
#   words-over-face   no caption reaches the eye line of a face found in the same frame (it may stand over hair and forehead), and no headline or the player bar lies over 3 percent of a face
#   face-edge         (Reactions) no face found is cut by the edge of the frame, and nobody goes missing
#   captions-yours    (Reactions) captions are up only where the creator's own words are
#   headline          the headline, if there is one, is not a line of the song and reads back whole from the frame
#   song-card         (Reactions) the song card shows the title the understanding established, and nothing else; a song with
#                     no established title (or a doubtful one) has no card, and a card on it FAILS
#   sentence-end      (Reactions) the clip ends where a sentence ends, and not inside a word
#   faces-even        (Reactions, two faces stacked) the two faces are the same size on the finished file: eye to chin,
#                     the middle value of each through the clip, within 10 percent of each other
#   framing           (Reactions, a picture that follows the faces) the eyes sit 25 to 42 percent down their panel, the
#                     lower chin is at least 320 px above the bottom (of a 1920 frame), and nothing is blown up past 1.25
#                     times unless the cut to one person, full frame, was asked for
# Not a check, reported beside them (the result's holdLine): what is on the screen at 0, 1.5 and 3 s (W-0470, the hold line):
#   the words read back off the frame, the faces found, and whether the song card is up. Information only: it is never a pass or a fail.
# Run by itself:  powershell -NoProfile -ExecutionPolicy Bypass -File Check-Clip.ps1 -CheckThis "<finished clip>.mp4"
# Dot-source after Common.ps1 and Reaction-Layers.ps1. ASCII-only source.
param([string]$CheckThis)

if ($CheckThis -and -not (Get-Command Get-ClipFfmpeg -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1'); . (Join-Path $PSScriptRoot 'Caption-Styles.ps1'); . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1') }
if (-not (Get-Command Get-LyricTimeline -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Understand-Recording.ps1') }
if (-not ('ClipStudio.Envelope' -as [type])) { . (Join-Path $PSScriptRoot 'Reaction-Moments.ps1') }      # the loudness of sound a hundred times a second

$script:CheckVersion = 1
$script:CheckTargetLufs = -14.0; $script:CheckLufsWithin = 1.0; $script:CheckPeakMax = -1.0
$script:CheckNobody = 'Nobody has listened to this clip or watched it through. These checks measure the finished file: levels, lengths, frames and word times. They cannot hear a bad join or judge whether the moment is a good one.'

# A second of the finished clip -> the second of the found clip shown there. $null when it cannot be told.
# $map: what the clip maker kept ("map_<layout>"): s0, e (the part of the found clip shown), T0 (seconds of opening
# before it), open (where in the found clip that opening comes from), cuts (from, to: stretches of the found clip left out).
function ConvertTo-FoundTime($map, [double]$t) {
    if (-not $map) { return $null }
    $T0 = [double]$map.T0; if ($t -lt $T0) { if ($map.PSObject.Properties['open'] -and $null -ne $map.open) { return [double]$map.open + $t }; return $null }
    $x = [double]$map.s0 + ($t - $T0)
    foreach ($c in @($map.cuts | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.from })) { if ($x -ge [double]$c.from) { $x += [double]$c.to - [double]$c.from } }
    return $x
}
# A second of the found clip -> where it is in the finished clip. $null when it was cut out or is not shown.
function ConvertTo-FinishedTime($map, [double]$x) {
    if (-not $map -or $x -lt [double]$map.s0 - 0.001 -or $x -gt [double]$map.e + 0.001) { return $null }
    $gone = 0.0
    foreach ($c in @($map.cuts | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.from })) { if ($x -ge [double]$c.to) { $gone += [double]$c.to - [double]$c.from } elseif ($x -gt [double]$c.from) { return $null } }
    return [double]$map.T0 + $x - [double]$map.s0 - $gone
}
# The stretches of the found clip a finished clip shows, in order: A, B (found-clip seconds) and At (where A is in the finished clip).
function Get-ShownStretches($map) {
    $out = @(); if (-not $map) { return $out }
    $T0 = [double]$map.T0; if ($T0 -gt 0.01 -and $map.PSObject.Properties['open'] -and $null -ne $map.open) { $out += [pscustomobject]@{ A = [double]$map.open; B = [double]$map.open + $T0; At = 0.0 } }
    $at = [double]$map.s0; $fin = $T0
    foreach ($c in @($map.cuts | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.from })) {
        if ([double]$c.from - $at -gt 0.01) { $out += [pscustomobject]@{ A = $at; B = [double]$c.from; At = $fin }; $fin += [double]$c.from - $at }
        $at = [Math]::Max($at, [double]$c.to)
    }
    if ([double]$map.e - $at -gt 0.01) { $out += [pscustomobject]@{ A = $at; B = [double]$map.e; At = $fin } }
    return @($out)
}
function Get-CheckTokens([string]$s) { return @((Get-RxKey $s) -split ' ' | Where-Object { $_ }) }
# How bright a frame is (0 to 255): the mean of 0.299 R + 0.587 G + 0.114 B over every 24th pixel from (8, 8). Windows
# PowerShell 5.1 reads the pixels through System.Drawing as before; PowerShell 7 and a Mac through Image.ps1 (same sum).
function Get-FrameBrightness([string]$file) {
    if (-not (Test-ClipDrawingRoute)) {
        $pic = Read-ClipPixels $file; $b = $pic.Bgra; $w = $pic.Width; $sum = 0.0; $cnt = 0
        for ($y = 8; $y -lt $pic.Height; $y += 24) { for ($x = 8; $x -lt $w; $x += 24) { $i = ($y * $w + $x) * 4; $sum += (0.299 * $b[$i + 2] + 0.587 * $b[$i + 1] + 0.114 * $b[$i]); $cnt++ } }
        return $(if ($cnt) { $sum / $cnt } else { 0 })
    }
    Add-Type -AssemblyName System.Drawing; $bmp = New-Object Drawing.Bitmap $file; $sum = 0.0; $cnt = 0
    try { for ($y = 8; $y -lt $bmp.Height; $y += 24) { for ($x = 8; $x -lt $bmp.Width; $x += 24) { $px = $bmp.GetPixel($x, $y); $sum += (0.299 * $px.R + 0.587 * $px.G + 0.114 * $px.B); $cnt++ } } } finally { $bmp.Dispose() }
    return $(if ($cnt) { $sum / $cnt } else { 0 })
}
# The headline read back off one frame (round 5). Two things the text reader built into Windows does, measured on clips 02 and 03:
#   - a single letter is not read reliably ("R&B" is the tokens "r" and "b", and was never read, not even black on white), so
#     only words of two or more letters are counted, unless the headline has nothing else;
#   - the short accent rule set close above the first line makes it drop that line's first words ("HE THOUGHT"), so when the
#     first reading falls short the frame is read again from just above the headline lines it did read (the rule left out),
#     and the readings are put together. A word cut off or covered is in neither, so it still fails.
# $lines: the frame's lines (Text, Y, H in px of the frame); $file: the frame. Returns Want (the words counted), N (read back).
function Get-HeadlineReadBack([string]$text, $lines, [string]$file) {
    $all = @(Get-CheckTokens $text); $want = @($all | Where-Object { $_.Length -ge 2 }); if (-not $want.Count) { $want = $all }
    $got = @($lines | ForEach-Object { Get-CheckTokens $_.Text }); $n = Get-TokenHits $want $got
    if ($n -lt [Math]::Ceiling(0.8 * $want.Count) -and $file -and (Test-Path $file)) {
        $mine = @($lines | Where-Object { @(Get-CheckTokens $_.Text | Where-Object { $want -contains $_ }).Count })
        if ($mine.Count) {
            $top = [int][Math]::Max(0, (($mine | ForEach-Object { [double]$_.Y } | Measure-Object -Minimum).Minimum) - 6)
            $foot = [int](($mine | ForEach-Object { [double]$_.Y + [double]$_.H } | Measure-Object -Maximum).Maximum + 8)
            $crop = Join-Path ([IO.Path]::GetDirectoryName($file)) ([IO.Path]::GetFileNameWithoutExtension($file) + '-head.png')
            $bmp = $null; $part = $null; $px = $null
            try {
                if (Test-ClipDrawingRoute) { Add-Type -AssemblyName System.Drawing; $bmp = New-Object Drawing.Bitmap $file; $foot = [Math]::Min($bmp.Height, $foot) }
                else { $px = Read-ClipPixels $file; $foot = [Math]::Min($px.Height, $foot) }      # PowerShell 7 and a Mac: the same crop without System.Drawing (Image.ps1)
                if ($foot - $top -gt 20) {
                    # the crop is set on a dark canvas with a margin round it: read tight to the letters, the reader still dropped
                    # "HE THOUGHT" (round 5, clip 03); with 24 px or 120 px of margin it read every line, so both are read
                    foreach ($pad in 24, 120) {
                        if ($bmp) {
                        $part = New-Object Drawing.Bitmap $bmp.Width, ($foot - $top + 2 * $pad); $g = [Drawing.Graphics]::FromImage($part)
                        try { $g.Clear([Drawing.Color]::FromArgb(16, 16, 18)); $g.DrawImage($bmp, (New-Object Drawing.Rectangle 0, $pad, $bmp.Width, ($foot - $top)), (New-Object Drawing.Rectangle 0, $top, $bmp.Width, ($foot - $top)), [Drawing.GraphicsUnit]::Pixel) } finally { $g.Dispose() }
                        $part.Save($crop, [Drawing.Imaging.ImageFormat]::Png); $part.Dispose(); $part = $null
                        } else { $cv = New-Object ClipStudio.Pixels $px.Width, ($foot - $top + 2 * $pad), 18, 16, 16, 255; $cv.PasteRows($px, $top, ($foot - $top), $pad); $cv.Save($crop) }
                        $got += @(Read-ClipFrameText $crop | ForEach-Object { Get-CheckTokens ([string]$_.Text) }); $n = Get-TokenHits $want $got
                        if ($n -ge [Math]::Ceiling(0.8 * $want.Count)) { break }
                    }
                }
            } catch { Add-SilentError $_ } finally { if ($part) { $part.Dispose() }; if ($bmp) { $bmp.Dispose() }; Remove-Item $crop -Force -ErrorAction SilentlyContinue }
        }
    }
    return [pscustomobject]@{ Want = $want; N = $n }
}
# How many of the words in $want were read in $got (a word read nearly right counts: one letter out in five).
function Get-TokenHits($want, $got) {
    $n = 0
    foreach ($w in @($want)) { if ($got -contains $w) { $n++; continue }; if ($w.Length -ge 5) { foreach ($g in @($got)) { if ([Math]::Abs($g.Length - $w.Length) -le 1 -and (Get-EditDistance $w $g) -le 1) { $n++; break } } } }
    return $n
}

# ---------- the two faces of a stacked Reactions clip, measured on the finished file ----------
# Looks for both faces through the finished clip, twice a second (helpers\speakers.py: the face finder that comes with
# OpenCV for Python, the same one that follows the faces when the clip is made). $seam: where the two panels meet
# while nobody speaks. Returns Ok and Why, Looks (how many frames were looked at), T (their seconds) and Faces (top,
# lower), each with Found and Finds (one per look: $null, or Cy and H: the middle and the height of the face box in
# the clip's own pixels). Nothing is guessed: without Python or OpenCV, Ok is false and Why says so.
function Measure-ClipFaces([string]$File, [int]$W, [int]$H, [double]$len, [double]$seam, [double]$box = 0.0) {
    $res = [pscustomobject]@{ Ok = $false; Why = ''; Looks = 0; T = @(); Faces = @() }
    try {
        $ff = Get-ClipFfmpeg
        if (-not $ff -or $len -le 0.5 -or $W -lt 16 -or $H -lt 16) { $res.Why = 'the clip could not be looked at'; return $res }
        if (-not (Get-UnderstandPython) -or -not (Test-Path $script:SpeakerHelper)) { $res.Why = 'Python (or helpers\speakers.py) was not found on this PC, so the faces could not be looked for'; return $res }
        if ($box -le 0) { $box = 0.19 * $H }
        $eyes = @(($seam / 3.0), ($seam + ($H - $seam) / 3.0))
        $job = [ordered]@{ video = $File; ffmpeg = $ff; width = $W; height = $H; from = 0.0; to = $len; fps = 2.0; seats = @($eyes | ForEach-Object { [pscustomobject]@{ x = $W / 2.0 - $box / 2.0; y = $_ - 0.38 * $box; w = $box; h = $box } }) }
        $jobFile = Join-Path (Get-ClipTempDir) ("clip-faces-{0}.json" -f [Guid]::NewGuid().ToString('N'))
        try { [IO.File]::WriteAllText($jobFile, (ConvertTo-Json -InputObject $job -Depth 5 -Compress), (New-Object Text.UTF8Encoding($false))); $r = Invoke-UnderstandHelper @('track', '--job', $jobFile) ([int][Math]::Max(300, $len * 6)) $script:SpeakerHelper }
        finally { Remove-Item $jobFile -Force -ErrorAction SilentlyContinue }
        if ($r.PSObject.Properties['error'] -and $r.error) { $res.Why = "the faces could not be looked for ($([string]$r.error))"; return $res }
        $got = @($r.seats | ForEach-Object { $_ }); $looks = [int][Math]::Floor($len * 2.0); $ts = @()
        foreach ($g in $got) { if ($g -and @($g.t).Count -gt $ts.Count) { $ts = @($g.t | ForEach-Object { [double]$_ }) } }
        if ($ts.Count) { $looks = $ts.Count }
        $faces = @()
        for ($i = 0; $i -lt 2; $i++) {
            $finds = New-Object object[] $looks; $n = 0; $g = $null; if ($i -lt $got.Count) { $g = $got[$i] }
            if ($g -and $g.PSObject.Properties['raw'] -and $g.raw) { $k = 0; foreach ($f in $g.raw) { if ($k -ge $looks) { break }; if ($null -ne $f -and @($f).Count -ge 3) { $finds[$k] = [pscustomobject]@{ Cy = [double]$f[1]; H = [double]$f[2] }; $n++ }; $k++ } }
            $faces += [pscustomobject]@{ Found = $n; Finds = $finds }
        }
        $res.Looks = $looks; $res.T = $ts; $res.Faces = $faces; $res.Ok = $true
        if (-not $r.ok -and $r.why) { $res.Why = [string]$r.why }
    } catch { Add-SilentError $_; $res.Why = "the faces could not be looked for ($($_.Exception.Message))" }
    return $res
}
function Get-CheckMiddle($values) { $s = @($values | Sort-Object); if (-not $s.Count) { return $null }; return [double]$s[[int][Math]::Floor(($s.Count - 1) / 2.0)] }
# Are the two faces the same size? $m: Measure-ClipFaces' answer. Eye to chin is taken as 0.72 of the face box's height,
# as it is when the clip is made (the finder gives a box, not the eyes and the chin). Returns Result, Value and Said.
# FAILS CLOSED: a face found on fewer than 4 in 10 of the looks (or on fewer than 6) is "not checked".
function Get-FacesEvenVerdict($m, [double]$within = 10.0) {
    $o = [pscustomobject]@{ Result = 'not checked'; Value = ''; Said = ''; Sizes = @() }
    if (-not $m -or -not $m.Ok) { $o.Said = $(if ($m -and $m.Why) { [string]$m.Why } else { 'the faces could not be looked for' }); return $o }
    $need = [Math]::Max(6, [int][Math]::Ceiling(0.4 * $m.Looks)); $found = @($m.Faces | ForEach-Object { [int]$_.Found })
    if ($found.Count -lt 2 -or $found[0] -lt $need -or $found[1] -lt $need) {
        $o.Value = "the top face was found on $(if ($found.Count) { $found[0] } else { 0 }) and the lower on $(if ($found.Count -gt 1) { $found[1] } else { 0 }) of $($m.Looks) frames"
        $o.Said = "Both faces have to be found on at least $need of the $($m.Looks) frames looked at before their sizes can be compared, and they were not."; return $o
    }
    $sz = @(); foreach ($f in $m.Faces) { $sz += 0.72 * (Get-CheckMiddle @($f.Finds | Where-Object { $_ } | ForEach-Object { $_.H })) }
    $apart = 100.0 * ([Math]::Max($sz[0], $sz[1]) / [Math]::Max(1.0, [Math]::Min($sz[0], $sz[1])) - 1.0); $o.Sizes = $sz
    $o.Value = "eye to chin: top $([int][Math]::Round($sz[0])) px, lower $([int][Math]::Round($sz[1])) px ($([Math]::Round($apart, 1))% apart); the middle value of $($found[0]) and $($found[1]) finds on $($m.Looks) frames"
    if ($apart -le $within) { $o.Result = 'pass'; $o.Said = "The two faces are the same size on the finished clip, within $([int]$within) percent (eye to chin, taken as 0.72 of the face box found on each frame)." }
    else { $o.Result = 'fail'; $o.Said = "The $(if ($sz[0] -gt $sz[1]) { 'top' } else { 'lower' }) person's face is the bigger one: $([int][Math]::Round($sz[0])) px against $([int][Math]::Round($sz[1])) px eye to chin, $([Math]::Round($apart, 1)) percent apart ($([int]$within) is the most allowed)." }
    return $o
}
# Do the faces sit right in their panels? $m: Measure-ClipFaces' answer. $follow: what the clip maker kept (picture.follow:
# mostBlownUp, fullAsked, lowerChinClear, seamDown, seamUp, leans). $seam: where the panels meet while nobody speaks.
# $foundAt: a scriptblock that turns a second of the finished clip into the second of the found clip (or $null), so
# the panels are taken as they stand at each look (the seam moves while somebody speaks). Returns Result, Value, Said.
function Get-FramingVerdict($m, $follow, [double]$seam, [int]$H, $foundAt = $null) {
    $o = [pscustomobject]@{ Result = 'not checked'; Value = ''; Said = '' }; $k = $H / 1920.0; $why = @(); $vals = @()
    $blown = $null; if ($follow -and $null -ne $follow.mostBlownUp) { $blown = [double]$follow.mostBlownUp }
    $full = [bool]($follow -and $follow.PSObject.Properties['fullAsked'] -and $follow.fullAsked); if (-not $full -and $follow) { $full = [bool]@($follow.leans | ForEach-Object { $_ } | Where-Object { $_ -and $_.full }).Count }
    if ($null -ne $blown) { $vals += "blown up $($blown.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)) times at the most$(if ($full) { ' (the cut to one person, full frame, was asked for)' })"; if ($blown -gt 1.2505 -and -not $full) { $why += "a close-up is blown up $($blown.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)) times (1.25 is the most)" } }
    if (-not $m -or -not $m.Ok) { $o.Value = ($vals -join '; '); $o.Said = $(if ($m -and $m.Why) { [string]$m.Why } else { 'the faces could not be looked for' }); if ($why) { $o.Result = 'fail'; $o.Said = (($why -join '; ') + '. Where the eyes and the chin sit was not checked: ' + $o.Said) }; return $o }
    $need = [Math]::Max(6, [int][Math]::Ceiling(0.4 * $m.Looks)); $found = @($m.Faces | ForEach-Object { [int]$_.Found })
    if ($found.Count -lt 2 -or $found[0] -lt $need -or $found[1] -lt $need) {
        $o.Value = ((@($vals) + "the top face was found on $(if ($found.Count) { $found[0] } else { 0 }) and the lower on $(if ($found.Count -gt 1) { $found[1] } else { 0 }) of $($m.Looks) frames") -join '; ')
        $o.Said = "Both faces have to be found on at least $need of the $($m.Looks) frames looked at before where they sit can be measured, and they were not."; if ($why) { $o.Result = 'fail'; $o.Said = ($why -join '; ') + '. ' + $o.Said }; return $o
    }
    $down = 0.0; $up = 0.0; if ($follow -and $follow.PSObject.Properties['seamDown'] -and $null -ne $follow.seamDown) { $down = [double]$follow.seamDown }; if ($follow -and $follow.PSObject.Properties['seamUp'] -and $null -ne $follow.seamUp) { $up = [double]$follow.seamUp }
    $leans = @(); if ($follow) { $leans = @($follow.leans | ForEach-Object { $_ } | Where-Object { $_ }) }
    $share = @((New-Object Collections.ArrayList), (New-Object Collections.ArrayList)); $chin = New-Object Collections.ArrayList
    for ($j = 0; $j -lt $m.Looks; $j++) {
        $d = 0.0; $t = $(if ($j -lt @($m.T).Count) { [double]$m.T[$j] } else { $j / 2.0 }); $x = $t; if ($foundAt) { $x = & $foundAt $t }
        if ($null -ne $x) { foreach ($l in $leans) { if ([double]$x -ge [double]$l.from -and [double]$x -lt [double]$l.to -and -not $l.full) { $d = $(if ([int]$l.panel -eq 1) { $down } else { -$up }) } } }
        $s = $seam + $d
        for ($i = 0; $i -lt 2; $i++) {
            $f = $m.Faces[$i].Finds[$j]; if (-not $f) { continue }
            $eye = [double]$f.Cy - 0.12 * [double]$f.H
            if ($i -eq 0) { [void]$share[0].Add($eye / [Math]::Max(1.0, $s)) } else { [void]$share[1].Add(($eye - $s) / [Math]::Max(1.0, $H - $s)); [void]$chin.Add($H - ([double]$f.Cy + 0.60 * [double]$f.H)) }
        }
    }
    $e0 = Get-CheckMiddle $share[0]; $e1 = Get-CheckMiddle $share[1]; $cl = Get-CheckMiddle $chin
    $vals += "the eyes sit $([int][Math]::Round(100 * $e0))% down the top panel and $([int][Math]::Round(100 * $e1))% down the lower one; the lower chin is $([int][Math]::Round($cl)) px above the bottom (the middle values of $($found[0]) and $($found[1]) finds on $($m.Looks) frames)"
    foreach ($pr in @(@('top', $e0), @('lower', $e1))) { if ([double]$pr[1] -lt 0.25 -or [double]$pr[1] -gt 0.42) { $why += "the $($pr[0]) person's eyes sit $([int][Math]::Round(100 * [double]$pr[1])) percent down their panel (25 to 42 is where they belong)" } }
    if ($cl -lt 320.0 * $k) { $why += "the lower chin is $([int][Math]::Round($cl)) px above the bottom, inside the $([int](320 * $k)) px the platform's caption and buttons cover" }
    if ($follow -and $null -ne $follow.lowerChinClear -and [double]$follow.lowerChinClear -lt 319.0 * $k) { $why += "as the clip was planned, the lower chin comes within $([int]$follow.lowerChinClear) px of the bottom" }
    $o.Value = ($vals -join '; ')
    if ($why) { $o.Result = 'fail'; $o.Said = (($why -join '; ') + '.'); $o.Said = $o.Said.Substring(0, 1).ToUpper() + $o.Said.Substring(1) }
    elseif ($null -eq $blown) { $o.Result = 'not checked'; $o.Said = 'Where the eyes and the chin sit is right, but how far the close-ups were blown up was not kept with this clip.' }
    else { $o.Result = 'pass'; $o.Said = 'The eyes sit 25 to 42 percent down each panel, the lower chin is clear of the bottom 320 px, and no close-up is blown up past 1.25 times' + $(if ($full) { ' except in the cut to one person, which was asked for.' } else { '.' }) }
    return $o
}

# ---------- the song card ----------
# Is the card on screen at second $t of the finished clip? The clip maker records (drawn.bar) when it waits ('from': the
# headline is up over it until then) and the stretches it steps aside for a spoken caption or a chin ('gone': a, b). A card
# is only looked for, and only counted against a face, on a frame where it is shown. No note: it is shown throughout.
function Test-BarShownAt($bar, [double]$t) {
    if (-not $bar) { return $false }
    if ($bar.PSObject.Properties['from'] -and $null -ne $bar.from -and $t -lt [double]$bar.from) { return $false }
    if ($bar.PSObject.Properties['gone']) { foreach ($g in @($bar.gone | ForEach-Object { $_ })) { if ($g -and $t -ge [double]$g.a - 0.02 -and $t -le [double]$g.b + 0.02) { return $false } } }
    return $true
}
# The clip maker notes the card's waiting and stepping aside on the clock of the version as it was made (before the cuts
# between the pieces, with the opening tease first: clock 'version'). This gives the same note on the finished clip's own
# clock, through the clip's map (found-clip seconds s0, T0, the cuts). A note on any other clock is returned as it is.
function Convert-BarClock($bar, $map) {
    if (-not $bar -or -not $map -or -not $bar.PSObject.Properties['clock'] -or [string]$bar.clock -ne 'version') { return $bar }
    $fin = { param([double]$tv) if ($tv -lt [double]$map.T0) { return $tv }; $x = [double]$map.s0 + $tv - [double]$map.T0; foreach ($cc in @($map.cuts | ForEach-Object { $_ } | Where-Object { $_ })) { if ($x -gt [double]$cc.from -and $x -lt [double]$cc.to) { $x = [double]$cc.from } }; $f = ConvertTo-FinishedTime $map $x; if ($null -eq $f) { return $tv }; return [double]$f }
    $o = [ordered]@{}; foreach ($p in $bar.PSObject.Properties) { $o[$p.Name] = $p.Value }
    if ($bar.PSObject.Properties['from'] -and $null -ne $bar.from) { $o['from'] = & $fin ([double]$bar.from) }
    if ($bar.PSObject.Properties['gone']) { $o['gone'] = @($bar.gone | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ a = (& $fin ([double]$_.a)); b = (& $fin ([double]$_.b)) } }) }
    $o['clock'] = 'finished'
    return [pscustomobject]$o
}
# The stretches (A, B in seconds of a finished clip $len long) in which the card is shown.
function Get-BarShownSpans($bar, [double]$len) {
    $out = @(); if (-not $bar) { return $out }
    $at = 0.0; if ($bar.PSObject.Properties['from'] -and $null -ne $bar.from) { $at = [double]$bar.from }
    $gs = @(); if ($bar.PSObject.Properties['gone']) { $gs = @($bar.gone | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.a }) }
    foreach ($g in $gs) { if ([double]$g.a - 0.02 -gt $at) { $out += [pscustomobject]@{ A = $at; B = [double]$g.a - 0.02 } }; $at = [Math]::Max($at, [double]$g.b + 0.02) }
    if ($len - $at -gt 0.05) { $out += [pscustomobject]@{ A = $at; B = $len } }
    return $out
}
# Does the song card on a finished clip show the title the understanding established? $song: the song as understood
# (title, artist, titleDoubt) or $null; $bar: what the clip maker recorded it drew (drawn.bar: x, y, w, h, title, artist)
# or $null when it drew none; $reads: for each frame looked at, the words read inside the card's box (T, Lines), or $null
# when the text reader is not there; $drawnKnown: false when the clip maker's note is missing. Returns Result (pass, fail
# or not checked), Value, Said (plain words) and BadAt (the second of a frame that failed, or $null).
# A song with no established title, or a doubtful one, has NO card: a card on it fails. A name is never guessed.
function Get-SongCardVerdict($song, $bar, $reads, [bool]$drawnKnown = $true) {
    $o = [ordered]@{ Result = 'not checked'; Value = ''; Said = ''; BadAt = $null }
    if (-not $drawnKnown) { $o.Said = 'what the clip maker put on this clip was not kept with it'; return [pscustomobject]$o }
    $title = ''; $artist = ''; $doubt = ''
    if ($song) {
        $title = ([string]$song.title).Trim(); $artist = ([string]$song.artist).Trim()
        if ($song.PSObject.Properties['titleDoubt']) { $doubt = ([string]$song.titleDoubt).Trim() }
        if ($title -and -not $doubt) { $why = Get-WordsDoubt $title; if ($why) { $doubt = "the title `"$title`" does not read as real words ($why)" } }
    }
    $cardTitle = ''; $cardArtist = ''; if ($bar) { $cardTitle = ([string]$bar.title).Trim(); $cardArtist = ([string]$bar.artist).Trim() }
    if (-not $title -or $doubt) {
        $why = $(if ($doubt) { $doubt } elseif ($song) { 'no title could be established for it' } else { 'no song belongs to this clip' })
        if ($bar) {
            $o.Result = 'fail'; $o.Value = "a song card reading `"$cardTitle`" on a song with no sure title"
            $byCard = ''; if ($cardArtist) { $byCard = ' by "' + $cardArtist + '"' }
            $o.Said = "This song has no sure title ($why), so the clip should carry no song card, but it shows one reading `"$cardTitle`"$byCard. A name is never guessed."
        } else { $o.Result = 'pass'; $o.Value = 'no sure title, no card'; $o.Said = 'The song has no sure title and the clip carries no song card, which is right: a name is never guessed.' }
        return [pscustomobject]$o
    }
    if (-not $bar) { $o.Result = 'fail'; $o.Value = "no song card; the title is `"$title`""; $o.Said = "The song is `"$title`", but this clip carries no song card to show it."; return [pscustomobject]$o }
    if ((Get-RxKey $cardTitle) -ne (Get-RxKey $title)) {
        $o.Result = 'fail'; $o.Value = "card `"$cardTitle`", title `"$title`""; $o.Said = "The song card says `"$cardTitle`", but the title established for this song is `"$title`"."; return [pscustomobject]$o
    }
    if ((Get-RxKey $cardArtist) -ne (Get-RxKey $artist)) {
        $o.Result = 'fail'; $o.Value = "card artist `"$cardArtist`", artist `"$artist`""; $none = ''; if (-not $artist) { $none = ' (none)' }; $o.Said = "The song card names the artist as `"$cardArtist`", but the artist established for this song is `"$artist`"$none."; return [pscustomobject]$o
    }
    $skipped = 0
    if ($null -ne $reads) {      # only frames where the card is shown: it waits for the headline and steps aside for a caption
        $allReads = @($reads | Where-Object { $_ }); $reads = @($allReads | Where-Object { Test-BarShownAt $bar ([double]$_.T) }); $skipped = $allReads.Count - $reads.Count
        if ($allReads.Count -and -not $reads.Count) { $o.Value = "title `"$title`" in the record; the card was away on all $($allReads.Count) frames looked at"; $o.Said = 'The card is recorded as showing the right title, but it was not on screen on any frame looked at (it waits for the headline and steps aside for a caption), so it could not be read back.'; return [pscustomobject]$o }
    }
    if ($null -eq $reads) { $o.Value = "title `"$title`" in the record"; $o.Said = "The card is recorded as showing `"$title`", but the text reader built into Windows is not available, so the card could not be read back off the frames."; return [pscustomobject]$o }
    $want = @(Get-CheckTokens $title); $need = [Math]::Max(1, [int][Math]::Ceiling(0.6 * $want.Count))
    $seen = @($reads | Where-Object { $_ -and @($_.Lines).Count }); $hit = @(); $miss = @()
    foreach ($r in $seen) { $got = @(); foreach ($ln in @($r.Lines)) { $got += @(Get-CheckTokens ([string]$ln)) }; if ((Get-TokenHits $want $got) -ge $need) { $hit += $r } else { $miss += $r } }
    if (-not $seen.Count) { $o.Value = "title `"$title`" in the record; no words read in the card"; $o.Said = 'The card is recorded as showing the right title, but no words could be read inside it on any frame looked at.'; return [pscustomobject]$o }
    $o.Value = "title `"$title`": read back in the card on $($hit.Count) of $($seen.Count) frames"; if ($skipped) { $o.Value += "; $skipped frame(s) with the card away not looked at" }
    if ($hit.Count * 2 -ge $seen.Count) { $o.Result = 'pass'; $by = ''; if ($artist) { $by = ' by ' + $artist }; $o.Said = "The song card shows `"$title`"$by, the title established for this song."; return [pscustomobject]$o }
    $o.Result = 'fail'; $o.BadAt = [double]$miss[0].T; $o.Said = "The song card should show `"$title`", but on the frame at $(([double]$miss[0].T).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)) s it reads `"$((@($miss[0].Lines) | Select-Object -First 3) -join ' | ')`"."
    return [pscustomobject]$o
}

# The headline's capital letters (round 3): a headline drawn in a band of its own records how tall its capitals are (capPx), and the
# brand needs them at least $script:CoverSlotMinCaps (80) px tall. Returns $null when it is fine or was not recorded, else Value and Said.
function Get-HeadlineCapVerdict($head) {
    if (-not $head -or -not $head.PSObject.Properties['capPx'] -or $null -eq $head.capPx -or [string]$head.capPx -eq '') { return $null }
    $min = 80; if ($null -ne $script:CoverSlotMinCaps) { $min = [int]$script:CoverSlotMinCaps }
    $px = [int]$head.capPx; if ($px -ge $min) { return $null }
    return [pscustomobject]@{ Value = "capitals $px px"; Said = "The headline's capital letters are $px px tall, under the $min px the brand needs." }
}
# Words on a face (round 4). A CAPTION may stand over a face's hair and forehead: it fails only when its box reaches the eye line (the
# face box's top plus 0.30 of its height) or lower, over the face. A headline or a card (the player bar) still fails when it covers
# 3 percent of the face box. $f: the face box (X, Y, W, H); $b: the words' box (X, Y, W, H, What, Kind: caption, headline, bar).
# $at: the second, for the words. Returns $null when it is fine, else one plain sentence.
function Get-WordsOnFaceVerdict($f, $b, [double]$at) {
    $ix = [Math]::Max(0.0, [Math]::Min($f.X + $f.W, $b.X + $b.W) - [Math]::Max($f.X, $b.X)); $iy = [Math]::Max(0.0, [Math]::Min($f.Y + $f.H, $b.Y + $b.H) - [Math]::Max($f.Y, $b.Y))
    $share = ($ix * $iy) / [Math]::Max(1.0, $f.W * $f.H)
    if ([string]$b.Kind -eq 'caption') {
        $eyeLine = $f.Y + 0.30 * $f.H
        if ($ix -gt 0 -and $iy -gt 0 -and $b.Y + $b.H -ge $eyeLine) { return "$($b.What) reaches the eye line of a face ($([int]($b.Y + $b.H)) px, the eye line is at $([int]$eyeLine) px) at $($at.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)) s" }
        return $null
    }
    if ($share -ge 0.03) { return "$($b.What) covers $([int](100 * $share)) percent of a face at $($at.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)) s" }
    return $null
}
# Which of the "faces" the face finder gave on one frame are faces (round 3): the finder takes a hand holding a phone, or a dark forearm at a corner, for a face.
# The face that is his is the largest on the frame (the one the picture follows). A "face" under HALF the height of the largest is not one, and on a clip
# of ONE person nothing but the largest is. Two people on camera keep both when they are about the same size.
function Get-CheckRealFaces($faces, [int]$people) {
    $fs = @($faces | Where-Object { $_ }); if ($fs.Count -lt 2) { return $fs }
    $big = ($fs | ForEach-Object { [double]$_.H } | Measure-Object -Maximum).Maximum
    $keep = @($fs | Where-Object { [double]$_.H -ge 0.5 * $big })
    if ($people -eq 1 -and $keep.Count -gt 1) { $keep = @($keep | Sort-Object { [double]$_.H } -Descending | Select-Object -First 1) }
    return @($keep)
}
# Checks one finished clip and writes the result with it. Returns the result (see the top of this file), or $null when
# the file is not a finished clip of the app's. -NoSave: do not write anything (the result is only returned).
function Test-FinishedClip([string]$File, [switch]$NoSave) {
    if (-not (Test-Path -LiteralPath $File)) { return $null }
    $fi = Get-Item -LiteralPath $File; $inv = [Globalization.CultureInfo]::InvariantCulture
    $nm = [regex]::Match($fi.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)(?: v\d+)?$')
    # the plain vertical versions (Convert-Vertical.ps1) are finished clips too: Vertical\<clip> blur.mp4 and <clip> crop.mp4
    if (-not $nm.Success -and $fi.DirectoryName -match '[\\/]Vertical$') { $nm = [regex]::Match($fi.BaseName, '^(?<base>.+) (?<layout>blur|crop)$') }
    if (-not $nm.Success) { return $null }
    $base = $nm.Groups['base'].Value; $layout = $nm.Groups['layout'].Value; $dir = Split-Path $fi.DirectoryName -Parent; $metaFile = Join-Path $dir 'clips.json'
    $meta = $null; if (Test-Path -LiteralPath $metaFile) { try { $meta = @((Get-Content -LiteralPath $metaFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $base } | Select-Object -First 1 } catch { Add-SilentError $_ } }
    $map = $null; $drawn = $null; if ($meta) { $map = $meta."map_$layout"; $drawn = $meta."drawn_$layout" }
    $u = $null; $uf = Join-Path $dir 'understanding.json'; if (Test-Path -LiteralPath $uf) { try { $u = Get-Content -LiteralPath $uf -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { Add-SilentError $_ } }
    $isRx = [bool]($u -and $u.PSObject.Properties['songs']); $recStart = $null; if ($isRx) { $recStart = Get-ClipRecStart $meta $base }
    $checks = New-Object Collections.ArrayList; $script:holdLine = $null
    $add = { param([string]$id, [string]$name, [string]$result, [string]$value, [string]$said, [string]$frame = '') [void]$checks.Add([pscustomobject][ordered]@{ id = $id; name = $name; result = $result; value = $value; said = $said; frame = $frame }) }
    $ff = Get-ClipFfmpeg; $probe = $null; if ($ff) { $probe = Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe') }
    $names = [ordered]@{ 'song-heard' = 'The song is heard, and is about 75 percent of the clip'; 'song-first' = 'The song is heard inside the first 3 seconds'; 'reaction-shown' = 'The reaction shows while the song plays'; 'first-frame' = 'The first frame is not black and has a face'; 'black-frozen' = 'No black or frozen stretch'
        'loudness' = 'Loudness'; 'picture-sound' = 'Picture and sound the same length'; 'safe-areas' = 'Words inside the safe areas'; 'words-over-face' = 'No words over a face'; 'face-edge' = 'No face cut by the edge'
        'captions-yours' = 'Captions only where your words are'; 'headline' = 'The headline'; 'song-card' = 'The song card shows the song''s title'; 'sentence-end' = 'The clip ends where a sentence ends' }
    if (-not $ff -or -not (Test-Path $probe)) {
        foreach ($k in $names.Keys) { & $add $k $names[$k] 'not checked' '' 'the video tool (ffmpeg) was not found on this PC' }
    } else {
    # ---- what the file is ----
    $W = 0; $H = 0; $fps = 30.0; $vd = $null; $ad = $null
    try {
        $st = @((& $probe -v error -show_entries stream=codec_type,width,height,duration,r_frame_rate -of json $File | Out-String | ConvertFrom-Json).streams)
        $vS = $st | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1; $aS = $st | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1
        if ($vS) { $W = [int]$vS.width; $H = [int]$vS.height; $vd = [double]::Parse([string]$vS.duration, $inv); if ([string]$vS.r_frame_rate -match '^(\d+)/(\d+)$' -and [int]$Matches[2] -gt 0) { $fps = [int]$Matches[1] / [double][int]$Matches[2] } }
        if ($aS) { $ad = [double]::Parse([string]$aS.duration, $inv) }
    } catch { Add-SilentError $_ }
    $len = $(if ($null -ne $vd) { $vd } else { 0.0 })
    $work = Join-Path (Get-ClipTempDir) ('clip-check-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $work | Out-Null
    $kept = @()      # the frames that failed, to be saved beside the clip
    try {
    if (Test-ClipDrawingRoute) { Add-Type -AssemblyName System.Drawing }
    # one look at a frame of the finished clip: the words read on it and the faces found on it, in its own pixels
    $looks = @{}
    $look = { param([double]$t)
        $t = [Math]::Max(0.0, [Math]::Min($t, [Math]::Max(0.0, $len - 0.05))); $key = $t.ToString('0.00', $inv); if ($looks.ContainsKey($key)) { return $looks[$key] }
        $jpg = Join-Path $work ("f$($looks.Count).jpg")
        [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $t.ToString('0.###', $inv), '-i', $File, '-frames:v', '1', '-update', '1', '-q:v', '2', $jpg) 'Normal')
        $o = [pscustomobject]@{ T = $t; File = $jpg; Ok = (Test-Path $jpg); Lines = @(); Read = $false; Faces = @(); Found = $false }
        if ($o.Ok) {
            try { if (Test-ClipCan 'ReadText') { $o.Lines = @(Read-ClipFrameText $jpg | ForEach-Object { [pscustomobject]@{ Text = [string]$_.Text; X = $_.X * $W; Y = $_.Y * $H; W = $_.W * $W; H = $_.H * $H } }); $o.Read = $true } } catch { Add-SilentError $_ }
            try { if (Test-ClipCan 'FindFaces') { $o.Faces = @(Find-ClipFaces $jpg | ForEach-Object { [pscustomobject]@{ X = [double]$_.X; Y = [double]$_.Y; W = [double]$_.Width; H = [double]$_.Height } }); $o.Found = $true } } catch { Add-SilentError $_ }
        }
        $looks[$key] = $o; return $o }
    $save = { param($lk, [string]$id) if (-not $lk -or -not $lk.Ok) { return '' }; $n = "$($fi.BaseName) check $id.jpg"; $script:checkKeep += , @($lk.File, $n); return $n }
    $script:checkKeep = @()

    # ---- (Reactions) where the song is in this clip ----
    $shown = @(Get-ShownStretches $map); $songFin = @(); $songSec = 0.0; $song = $null; $rxOk = ($isRx -and $null -ne $recStart -and $shown.Count -gt 0)
    if ($rxOk) {
        $songs = @($u.songs | ForEach-Object { $_ } | Where-Object { $_ })
        if ($meta -and $meta.PSObject.Properties['song'] -and $meta.song) { $song = $songs | Where-Object { [int]$_.id -eq [int]$meta.song.id } | Select-Object -First 1 }
        # ONE song span (round 3, second pass): where the clip's record has a moment, ITS song span is the song (the finder built the cut on it, and it ends where his
        # first word starts); the check re-reading his words on its own (with the lyric lines and the microphone) judged "there's no way, bro." to be the song's own
        # and counted 13.6 s of 13.6 s as song against the record's 10.3 s. Only a Hook tease (the stretches before T0, song with nobody talking) is counted by the clock.
        $spanRec = $null; if ($meta -and $meta.PSObject.Properties['moment'] -and $meta.moment -and $meta.moment.PSObject.Properties['songSpan'] -and $meta.moment.songSpan -and $null -ne $meta.moment.songSpan.start -and $null -ne $meta.moment.songSpan.end) { $spanRec = $meta.moment.songSpan }
        $t0S = 0.0; if ($map -and $map.PSObject.Properties['T0'] -and $null -ne $map.T0) { $t0S = [double]$map.T0 }
        # (without a record the song is) the time the recording's clock says it plays AND none of his words are in it. The finder's song
        # part ends where his first word starts, so it counts the same time; a clock alone counted his words over the song as song (clip 07: 74 percent
        # in the record, 100 in the check). A word is never longer than 1.2 s here either.
        $wordsIn = @(); $lwS = @(); if ($meta -and $meta.PSObject.Properties['lyrics'] -and $meta.lyrics) { $lwS = @($meta.lyrics.words) }
        try { $wordsIn = @(Get-CreatorWords $u ($recStart + [double]$shown[0].A - 2) ($recStart + [double]$shown[-1].B + 2) $lwS $true | ForEach-Object { [pscustomobject]@{ S = [double]$_.s - $recStart; E = [Math]::Min([double]$_.e, [double]$_.s + 1.2) - $recStart } } | Sort-Object S) } catch { Add-SilentError $_ }
        foreach ($s in $(if ($song) { @($song) } else { $songs })) { foreach ($p in @($s.parts | ForEach-Object { $_ })) { foreach ($sh in $shown) {
            $a = [Math]::Max([double]$sh.A, [double]$p.start - $recStart); $b = [Math]::Min([double]$sh.B, [double]$p.end - $recStart)
            if ($b - $a -le 0.05) { continue }
            if ($spanRec -and [double]$sh.At -ge $t0S - 0.001) {
                $a = [Math]::Max($a, [double]$spanRec.start - $recStart); $b = [Math]::Min($b, [double]$spanRec.end - $recStart)
                if ($b - $a -gt 0.05) { $songFin += [pscustomobject]@{ A = $sh.At + ($a - $sh.A); B = $sh.At + ($b - $sh.A) }; $songSec += $b - $a }
                continue
            }
            $cur = $a
            foreach ($wd in @($wordsIn | Where-Object { $_.E -gt $a -and $_.S -lt $b })) {
                if ($wd.S - $cur -gt 0.05) { $songFin += [pscustomobject]@{ A = $sh.At + ($cur - $sh.A); B = $sh.At + ($wd.S - $sh.A) }; $songSec += $wd.S - $cur }
                $cur = [Math]::Max($cur, $wd.E)
            }
            if ($b - $cur -gt 0.05) { $songFin += [pscustomobject]@{ A = $sh.At + ($cur - $sh.A); B = $sh.At + ($b - $sh.A) }; $songSec += $b - $cur }
        } } }
    }
    $whyNoRx = if (-not $isRx) { '' } elseif ($null -eq $recStart) { 'where this clip sits in the recording was not kept with it' } elseif (-not $shown.Count) { 'how this clip lines up with the found clip was not kept with it' } else { '' }

    # 1. the song is heard in the clip, and is about 75 percent of it (W-0468). The band is the moment rules' own (Reaction-Moments.ps1).
    $bandLow = 0.60; $bandHigh = 0.85; if ($script:MomentRules -and $script:MomentRules.PSObject.Properties['ShareLow']) { $bandLow = [double]$script:MomentRules.ShareLow; $bandHigh = [double]$script:MomentRules.ShareHigh }
    if ($isRx) {
        try {
            if (-not $rxOk) { & $add 'song-heard' $names['song-heard'] 'not checked' '' $whyNoRx }
            elseif ($songSec -lt 3.0) { & $add 'song-heard' $names['song-heard'] 'fail' ("{0:N1} s of the song in a clip of {1:N1} s" -f $songSec, $len) 'The song is not in this clip (or under three seconds of it is). A reaction clip must play what is being reacted to.' }
            elseif ($songSec -lt $bandLow * $len - 0.5) { & $add 'song-heard' $names['song-heard'] 'fail' ("{0:N1} s of the song in a clip of {1:N1} s ({2:P0})" -f $songSec, $len, ($songSec / [Math]::Max(0.1, $len))) "Too little song and too much talk: the aim is 75 percent song and 25 percent your best words, and this check passes $([int](100 * $bandLow)) to $([int](100 * $bandHigh)) percent song." }
            elseif ($songSec -gt $bandHigh * $len + 0.5) { & $add 'song-heard' $names['song-heard'] 'fail' ("{0:N1} s of the song in a clip of {1:N1} s ({2:P0})" -f $songSec, $len, ($songSec / [Math]::Max(0.1, $len))) "Too much song and too few of your words: the aim is 75 percent song and 25 percent your best words, and this check passes $([int](100 * $bandLow)) to $([int](100 * $bandHigh)) percent song." }
            else {
                # by its sound, on the finished file: music never drops for seconds on end the way talk does (the same test the understanding uses)
                $longest = $songFin | Sort-Object { $_.B - $_.A } -Descending | Select-Object -First 1
                if (($longest.B - $longest.A) -lt 6.0) { & $add 'song-heard' $names['song-heard'] 'not checked' ("{0:N1} s of the song by the recording's clock" -f $songSec) 'The song is in the clip by the recording''s own clock, but the stretch is too short (under six seconds) to confirm by its sound.' }
                else {
                    $raw = Join-Path $work 'sound.raw'
                    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $File, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw) 'Normal'
                    if ($r.ExitCode -ne 0 -or -not (Test-Path $raw)) { & $add 'song-heard' $names['song-heard'] 'not checked' '' 'the sound of the finished clip could not be read' }
                    else {
                        $lv = [ClipStudio.SongFinder]::Levels($raw, 8000); $tot = 0; $hit = 0
                        for ($t = [int][Math]::Ceiling($longest.A) + 2; $t -le [int][Math]::Floor($longest.B) - 3 -and $t -lt $lv[0].Length; $t++) { $tot++; if ($lv[0][$t] -gt -45.0 -and ($lv[2][$t] - $lv[0][$t]) -lt 20.0) { $hit++ } }
                        $val = "{0:N1} s of the song in a clip of {1:N1} s ({2:P0}); music heard by sound in {3} of {4} seconds looked at" -f $songSec, $len, ($songSec / [Math]::Max(0.1, $len)), $hit, $tot
                        if ($tot -ge 1 -and $hit -ge 0.5 * $tot) { & $add 'song-heard' $names['song-heard'] 'pass' $val 'The song plays in the clip, by the recording''s clock and by its sound, and is within the 75 percent song, 25 percent your words band.' }
                        else { & $add 'song-heard' $names['song-heard'] 'fail' $val 'The recording''s clock says the song plays here, but it could not be heard as music in the finished clip.' }
                    }
                }
            }
        } catch { & $add 'song-heard' $names['song-heard'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
    }

    # 1b. the song is heard inside the first 3 seconds, before anybody talks about it. A reaction clip shows what is
    # reacted to: the verdict comes after the song part, so a version that opens on talk about a song not yet heard fails.
    if ($isRx) {
        try {
            if (-not $rxOk) { & $add 'song-first' $names['song-first'] 'not checked' '' $whyNoRx }
            else {
                $in3 = 0.0; foreach ($sf in $songFin) { $in3 += [Math]::Max(0.0, [Math]::Min(3.0, [double]$sf.B) - [Math]::Max(0.0, [double]$sf.A)) }
                $heardW = [bool]($u.PSObject.Properties['transcript'] -and $u.transcript -and @($u.transcript.words | ForEach-Object { $_ } | Where-Object { $_ }).Count)
                # the creator's own words in the opening, on the finished clip's clock (the opening may be a tease taken from later in the found clip)
                $firstSaid = $null; $firstText = ''
                if ($heardW) {
                    $lw3 = @(); if ($meta -and $meta.PSObject.Properties['lyrics'] -and $meta.lyrics) { $lw3 = @($meta.lyrics.words) }
                    foreach ($sh in $shown) {
                        if ([double]$sh.At -ge 3.0) { break }
                        $ra = $recStart + [double]$sh.A; $rb = $recStart + [Math]::Min([double]$sh.B, [double]$sh.A + (3.0 - [double]$sh.At))
                        $mine3 = @(Get-CreatorWords $u $ra $rb $lw3 $true | ForEach-Object { [pscustomobject]@{ s = [double]$_.s; e = [Math]::Min([double]$_.e, [double]$_.s + 1.2); w = [string]$_.w } } | Where-Object { [double]$_.e -gt $ra + 0.05 -and [double]$_.s -lt $rb - 0.05 })      # a word is never longer than 1.2 s (the finder's own rule): the ear runs a word on through the music
                        if ($mine3) { $firstSaid = [double]$sh.At + [Math]::Max(0.0, [double]$mine3[0].s - $ra); $firstText = ((@($mine3 | Select-Object -First 6 | ForEach-Object { [string]$_.w })) -join ' '); break }
                    }
                }
                # by its sound: the first seconds of the finished file must sound like music (it never drops away the way talk does)
                $hit3 = $null
                $raw3 = Join-Path $work 'first.raw'
                $r3 = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-t', '6', '-i', $File, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw3) 'Normal'
                if ($r3.ExitCode -eq 0 -and (Test-Path $raw3) -and (Get-Item $raw3).Length -ge 48000) { $lv3 = [ClipStudio.SongFinder]::Levels($raw3, 8000); $hit3 = 0; for ($t = 0; $t -lt 3 -and $t -lt $lv3[0].Length; $t++) { if ($lv3[0][$t] -gt -45.0 -and ($lv3[2][$t] - $lv3[0][$t]) -lt 20.0) { $hit3++ } } }
                $opensSaid = ''; $leadIn = $null
                if ($meta -and $meta.PSObject.Properties['moment'] -and $meta.moment -and $meta.moment.songSpan) {
                    $sp = $meta.moment.songSpan; $op = ''; if ($sp.PSObject.Properties['opens']) { $op = [string]$sp.opens }
                    $opensSaid = $(switch ($op) { 'hook line' { "the cut opens on the song's hook line `"$([string]$sp.line)`"; " } 'sung line' { 'the cut opens on the song where a sung line begins; ' } 'song start' { 'the cut opens at the start of the stretch where the song plays; ' } 'mid line' { 'the cut opens on the song mid-line (no sung line was heard beginning near that point); ' } default { '' } })
                    $pcs = @($meta.moment.pieces | ForEach-Object { $_ } | Where-Object { $_ })
                    # W-0481: nothing before the moment. Where the clip's first second comes from, against where the moment's first piece starts (an opening taken from later, a tease, is the opening and not a lead-in)
                    if ($pcs.Count -and $map -and [double]$map.T0 -le 0.001) { $at0 = ConvertTo-FoundTime $map 0.0; if ($null -ne $at0) { $leadIn = [double]$pcs[0].start - ($recStart + [double]$at0) } }
                }
                $val = $opensSaid + $(if ($null -ne $leadIn -and $leadIn -gt 0.35) { "something comes $($leadIn.ToString('0.0', $inv)) s before the moment's first piece; " } else { '' }) + "the song plays for $($in3.ToString('0.0', $inv)) s of the first 3 s by the recording's clock; " + $(if ($null -ne $hit3) { "music heard by sound in $hit3 of the first 3 seconds; " } else { 'its sound could not be read; ' }) + $(if (-not $heardW) { 'the words were not heard' } elseif ($null -ne $firstSaid) { "your first words (`"$firstText`") come $($firstSaid.ToString('0.0', $inv)) s in" } else { 'none of your own words in the first 3 s' })
                if ($null -ne $firstSaid -and $firstSaid -lt 1.5) { & $add 'song-first' $names['song-first'] 'fail' $val "The clip opens on your words (`"$firstText`") before the song has been heard on its own. A reaction clip shows what is reacted to first; the verdict comes after the song part." }
                elseif ($in3 -lt 1.5) { & $add 'song-first' $names['song-first'] 'fail' $val 'The song is not heard in the first 3 seconds (under a second and a half of it is there). A reaction clip opens on what is reacted to.' }
                elseif ($null -ne $leadIn -and $leadIn -gt 0.35) { & $add 'song-first' $names['song-first'] 'fail' $val "Something comes before the moment: the clip opens $($leadIn.ToString('0.0', $inv)) s ahead of the moment's first piece. A short clip has nothing before the moment." }
                elseif (-not $heardW) { & $add 'song-first' $names['song-first'] 'not checked' $val 'The song plays from the start by the recording''s clock, but the words of this recording were not heard, so it could not be told whether the clip opens on talk.' }
                elseif ($null -ne $firstSaid -and $firstSaid -lt 1.5) { & $add 'song-first' $names['song-first'] 'fail' $val "The clip opens on your words (`"$firstText`") before the song has been heard on its own. A reaction clip shows what is reacted to first; the verdict comes after the song part." }
                elseif ($null -eq $hit3) { & $add 'song-first' $names['song-first'] 'not checked' $val 'The song plays from the start by the recording''s clock, but the sound of the first seconds could not be read to confirm it.' }
                elseif ($hit3 -lt 2) { & $add 'song-first' $names['song-first'] 'fail' $val 'The recording''s clock says the song plays in the first 3 seconds, but it could not be heard as music there in the finished clip.' }
                else { & $add 'song-first' $names['song-first'] 'pass' $val 'The song is heard from the start, by the recording''s clock and by its sound, and none of your own words come before it.' }
            }
        } catch { & $add 'song-first' $names['song-first'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
    }

    # 2. the reaction shows while it plays: faces found in frames taken across the song
    $songLooks = @()
    if ($isRx) {
        try {
            if (-not $rxOk) { & $add 'reaction-shown' $names['reaction-shown'] 'not checked' '' $whyNoRx }
            elseif (-not $songFin) { & $add 'reaction-shown' $names['reaction-shown'] 'fail' 'no song in the clip' 'There is no song in the clip to show a reaction to.' }
            else {
                $times = @(); $totalS = ($songFin | ForEach-Object { $_.B - $_.A } | Measure-Object -Sum).Sum; $nS = [int][Math]::Max(2, [Math]::Min(5, [Math]::Floor($totalS / 3.0)))
                for ($i = 0; $i -lt $nS; $i++) { $want = $totalS * ($i + 0.5) / $nS; foreach ($sf in $songFin) { $l = $sf.B - $sf.A; if ($want -le $l) { $times += $sf.A + $want; break }; $want -= $l } }
                $songLooks = @($times | ForEach-Object { & $look $_ })
                if (@($songLooks | Where-Object { -not $_.Found }).Count) { & $add 'reaction-shown' $names['reaction-shown'] 'not checked' '' 'the face finder built into Windows could not be used on the frames' }
                else {
                    $with = @($songLooks | Where-Object { @($_.Faces).Count -ge 1 }); $val = "a face found in $($with.Count) of $($songLooks.Count) frames taken while the song plays"
                    if ($with.Count -ge 0.6 * $songLooks.Count) { & $add 'reaction-shown' $names['reaction-shown'] 'pass' $val 'The people are in the picture while the song plays. Whether they visibly react was not judged.' }
                    else { $bad = $songLooks | Where-Object { @($_.Faces).Count -lt 1 } | Select-Object -First 1; & $add 'reaction-shown' $names['reaction-shown'] 'fail' $val 'No face could be found in most frames taken while the song plays, so the reaction may not be in the picture.' (& $save $bad 'reaction-shown') }
                }
            }
        } catch { & $add 'reaction-shown' $names['reaction-shown'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
    }

    # 3. the first frame
    $first = $null
    try {
        $first = & $look 0.0
        if (-not $first.Ok) { & $add 'first-frame' $names['first-frame'] 'not checked' '' 'the first frame could not be read from the clip' }
        else {
            $avg = Get-FrameBrightness $first.File; $val = "brightness $([int]$avg) of 255"
            if ($avg -lt 20) { & $add 'first-frame' $names['first-frame'] 'fail' $val 'The first frame is black.' (& $save $first 'first-frame') }
            elseif (-not $isRx) { & $add 'first-frame' $names['first-frame'] 'pass' $val 'The first frame is not black. (A face is only looked for on a Reactions clip.)' }
            elseif (-not $first.Found) { & $add 'first-frame' $names['first-frame'] 'not checked' $val 'The first frame is not black, but the face finder built into Windows could not be used on it.' }
            elseif (@($first.Faces).Count -lt 1) { & $add 'first-frame' $names['first-frame'] 'fail' "$val, no face found" 'No face was found on the first frame. Frame 0 is what the profile grid and the first half-second show.' (& $save $first 'first-frame') }
            else { & $add 'first-frame' $names['first-frame'] 'pass' "$val, $(@($first.Faces).Count) face(s) found" 'The first frame is not black and a face was found on it.' }
        }
    } catch { & $add 'first-frame' $names['first-frame'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }

    # 4. no black or frozen stretch
    try {
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-nostats', '-i', $File, '-map', '0:v:0', '-an', '-vf', 'blackdetect=d=0.25:pic_th=0.98:pix_th=0.10,freezedetect=n=0.001:d=2.0', '-f', 'null', '-') 'Normal'
        if ($r.ExitCode -ne 0) { & $add 'black-frozen' $names['black-frozen'] 'not checked' '' 'the picture could not be read through' }
        else {
            $bad = @(); $txt = [string]$r.Error
            foreach ($m in [regex]::Matches($txt, 'black_start:([\d.]+)\s+black_end:([\d.]+)')) { $bad += [pscustomobject]@{ Kind = 'black'; A = [double]::Parse($m.Groups[1].Value, $inv); B = [double]::Parse($m.Groups[2].Value, $inv) } }
            $fs = [regex]::Matches($txt, 'freeze_start:\s*([\d.]+)'); $fd = [regex]::Matches($txt, 'freeze_duration:\s*([\d.]+)')
            for ($i = 0; $i -lt $fs.Count; $i++) { $a = [double]::Parse($fs[$i].Groups[1].Value, $inv); $d = $(if ($i -lt $fd.Count) { [double]::Parse($fd[$i].Groups[1].Value, $inv) } else { $len - $a }); $bad += [pscustomobject]@{ Kind = 'frozen'; A = $a; B = $a + $d } }
            # an ending that freezes the last frame on purpose (the WASTED ending) is not a fault
            if ($drawn -and [string]$drawn.ending -eq 'wasted') { $bad = @($bad | Where-Object { -not ($_.Kind -eq 'frozen' -and $_.A -ge $len - 7.0) }) }
            if (-not $bad) { & $add 'black-frozen' $names['black-frozen'] 'pass' 'none' 'No black stretch of a quarter of a second or more, and no frozen stretch of two seconds or more.' }
            else { $b0 = $bad[0]; $lk = & $look ($b0.A + 0.1); & $add 'black-frozen' $names['black-frozen'] 'fail' ((@($bad | ForEach-Object { "{0} from {1:N1} s to {2:N1} s" -f $_.Kind, $_.A, $_.B })) -join '; ') "The picture is $($b0.Kind) for part of the clip." (& $save $lk 'black-frozen') }
        }
    } catch { & $add 'black-frozen' $names['black-frozen'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }

    # 5. loudness
    try {
        $m = $null; if ($null -ne $ad) { $m = Get-ClipLoudness $File }
        if ($null -eq $ad) { & $add 'loudness' $names['loudness'] 'not checked' 'no sound track' 'The clip has no sound to measure.' }
        elseif (-not $m -or $null -eq $m.I -or $null -eq $m.TP) { & $add 'loudness' $names['loudness'] 'not checked' 'silent' 'The clip is silent or too short for the meter, so its level could not be measured.' }
        else {
            $val = "{0} LUFS, loudest instant {1} dBTP" -f $m.I.ToString('0.0', $inv), $m.TP.ToString('0.0', $inv); $why = @()
            if ([Math]::Abs($m.I - $script:CheckTargetLufs) -gt $script:CheckLufsWithin) { $why += "it is $([Math]::Round([Math]::Abs($m.I - $script:CheckTargetLufs), 1)) away from -14 LUFS (1 is the most allowed)" }
            if ($m.TP -gt $script:CheckPeakMax) { $why += "its loudest instant is over -1.0 dBTP" }
            if ($why) { & $add 'loudness' $names['loudness'] 'fail' $val ("The sound level is off: " + ($why -join ', and ') + '.') } else { & $add 'loudness' $names['loudness'] 'pass' $val 'Within 1 of -14 LUFS, with the loudest instant at or under -1.0 dBTP.' }
        }
    } catch { & $add 'loudness' $names['loudness'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }

    # 6. picture and sound the same length
    try {
        if ($null -eq $vd -or $null -eq $ad) { & $add 'picture-sound' $names['picture-sound'] 'not checked' '' $(if ($null -eq $ad) { 'the clip has no sound track to compare' } else { 'the lengths could not be read' }) }
        else { $diff = [Math]::Abs($vd - $ad); $most = 1.5 / $fps; $val = "picture {0} s, sound {1} s: {2} s apart (a frame and a half is {3} s)" -f $vd.ToString('0.000', $inv), $ad.ToString('0.000', $inv), $diff.ToString('0.000', $inv), $most.ToString('0.000', $inv)
            if ($diff -le $most) { & $add 'picture-sound' $names['picture-sound'] 'pass' $val 'The picture and the sound end together.' } else { & $add 'picture-sound' $names['picture-sound'] 'fail' $val 'The picture and the sound are not the same length.' } }
    } catch { & $add 'picture-sound' $names['picture-sound'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }

    # ---- the words put on the clip, read back off its frames ----
    $caps = @(); if ($drawn) { $caps = @($drawn.captions | ForEach-Object { $_ } | Where-Object { $_ -and [string]$_.text }) }
    $head = $null; if ($drawn -and $drawn.headline -and [string]$drawn.headline.text) { $head = $drawn.headline }
    $bar = $null; if ($drawn -and $drawn.bar) { $bar = Convert-BarClock $drawn.bar $map }
    $z = Get-ClipSafeZone $W $H; $letter = Get-CaptionLetterHeight $H
    $capAt = @()      # each caption line on the finished clip's own clock
    foreach ($c in $caps) { $fa = $null; $fb = $null; if ($map) { $fa = ConvertTo-FinishedTime $map ([double]$c.s + 0.02); $fb = ConvertTo-FinishedTime $map ([double]$c.e - 0.02) } else { $fa = [double]$c.s; $fb = [double]$c.e }
        if ($null -ne $fa -and $null -ne $fb -and $fb -gt $fa) { $capAt += [pscustomobject]@{ A = $fa; B = $fb; Text = [string]$c.text; S = [double]$c.s; E = [double]$c.e } } }
    $headTo = $(if ($head) { [double]$head.seconds } else { 0.0 })
    $capLooks = @(); $pickC = @($capAt | Where-Object { $_.A -ge $headTo + 0.1 -and ($_.B - $_.A) -ge 0.3 })
    if ($pickC.Count -gt 5) { $pickC = @(0, [int]($pickC.Count / 4), [int]($pickC.Count / 2), [int](3 * $pickC.Count / 4), ($pickC.Count - 1) | Select-Object -Unique | ForEach-Object { $pickC[$_] }) }
    foreach ($c in $pickC) { $capLooks += (& $look (($c.A + $c.B) / 2)) }
    # where the song card on top hands to the headline (round 3), the headline is read after it lands, not under the card
    $headFrom = 0.0; foreach ($hn in @($(if ($meta -and $meta.PSObject.Properties["artCover_$layout"]) { $meta."artCover_$layout" }), $(if ($meta -and $meta.PSObject.Properties['artCover_hook']) { $meta.artCover_hook }))) { if ($hn -and $hn.PSObject.Properties['shown'] -and $hn.shown -and $hn.PSObject.Properties['headlineLandsAt'] -and $null -ne $hn.headlineLandsAt) { $headFrom = [double]$hn.headlineLandsAt; break } }
    $headAt = [Math]::Min($headTo / 2, 1.5); if ($headFrom -gt 0 -and $headTo -gt $headFrom) { $headAt = [Math]::Min([Math]::Max($headAt, $headFrom + 0.4), $headTo - 0.1) }
    $headLook = $null; if ($head) { $headLook = & $look $headAt }
    # the card, when it steps aside for the captions, is looked for in the middle of the longest stretches it is shown
    $cardLooks = @(); if ($bar -and $isRx) { foreach ($cs in @(Get-BarShownSpans $bar $len | Where-Object { $_.B - $_.A -ge 0.8 } | Sort-Object { $_.B - $_.A } -Descending | Select-Object -First 3)) { $cardLooks += (& $look (($cs.A + $cs.B) / 2)) } }
    $allLooks = @(@($first) + @($songLooks) + @($capLooks) + @($headLook) + @($cardLooks) | Where-Object { $_ -and $_.Ok } | Sort-Object T -Unique)
    # the song's own lines, as read off the screen: big words in the footage that are these are the music app's lyric view, not captions
    $lyricTokens = @(); if ($meta -and $meta.PSObject.Properties['lyrics'] -and $meta.lyrics) { $lyricTokens = @($meta.lyrics.lines | ForEach-Object { $_ } | ForEach-Object { Get-CheckTokens ([string]$_.text); Get-CheckTokens ([string]$_.next) }) + @($meta.lyrics.words | ForEach-Object { [string]$_ }) }
    if ($isRx) { $lyricTokens += @($u.songs | ForEach-Object { $_ } | ForEach-Object { $_.lyricsSeen } | ForEach-Object { $_ } | ForEach-Object { $_.lines } | ForEach-Object { Get-CheckTokens ([string]$_) }) }
    $lyricTokens = @($lyricTokens | Where-Object { $_ } | Select-Object -Unique)
    # every line of words read on a frame is one of: a caption, the headline, the player bar's own text, or something in the footage
    $marked = @()
    # the song card on top (round 3): the rectangle the clip maker kept (drawn.artCover, else the first-frame note artCover_<layout>, whichever version was made) while it shows
    $card = $null
    foreach ($src in @($(if ($drawn -and $drawn.PSObject.Properties['artCover']) { $drawn.artCover } else { $null }), $(if ($meta -and $meta.PSObject.Properties["artCover_$layout"]) { $meta."artCover_$layout" } else { $null }), $(if ($meta -and $meta.PSObject.Properties['artCover_hook']) { $meta.artCover_hook } else { $null }))) {
        if (-not $src -or ($src.PSObject.Properties['shown'] -and -not $src.shown) -or $null -eq $src.x) { continue }
        $cw = $null; if ($src.PSObject.Properties['w'] -and $null -ne $src.w) { $cw = [double]$src.w } elseif ($src.PSObject.Properties['widthPx']) { $cw = [double]$src.widthPx }
        $ch = $null; if ($src.PSObject.Properties['h'] -and $null -ne $src.h) { $ch = [double]$src.h } elseif ($src.PSObject.Properties['heightPx']) { $ch = [double]$src.heightPx }
        if ($cw -and $ch) { $card = [pscustomobject]@{ x = [double]$src.x; y = [double]$src.y; w = $cw; h = $ch; from = [double]$src.from; to = [double]$src.to }; break }
    }
    foreach ($lk in $allLooks) {
        $capNow = @($capAt | Where-Object { $lk.T -ge $_.A - 0.05 -and $lk.T -le $_.B + 0.05 } | ForEach-Object { Get-CheckTokens $_.Text })
        $headNow = @(); if ($head -and $lk.T -lt $headTo) { $headNow = @(Get-CheckTokens ([string]$head.text)) }
        foreach ($ln in @($lk.Lines)) {
            $tk = @(Get-CheckTokens $ln.Text); if (-not $tk) { continue }
            $kind = 'footage'; $cx = $ln.X + $ln.W / 2; $cy = $ln.Y + $ln.H / 2
            # (a caption or the headline is told by its words first: in the faces picture they share the band the bar's lyric rows open into)
            if ($headNow -and (Get-TokenHits $tk $headNow) -ge 0.5 * $tk.Count) { $kind = 'headline' }
            elseif ($capNow -and (Get-TokenHits $tk $capNow) -ge 0.5 * $tk.Count) { $kind = 'caption' }
            elseif ($card -and [double]$lk.T -ge $card.from - 0.05 -and [double]$lk.T -le $card.to + 0.3 -and $cx -ge $card.x - 10 -and $cx -le $card.x + $card.w + 10 -and $cy -ge $card.y - 10 -and $cy -le $card.y + $card.h + 10) { $kind = 'card' }
            elseif ($bar -and $cx -ge [double]$bar.x - 10 -and $cx -le [double]$bar.x + [double]$bar.w + 10 -and $cy -ge [double]$bar.y - 10 -and $cy -le [double]$bar.y + [double]$bar.h + 10) { $kind = 'bar' }
            elseif ($ln.H -ge 0.6 * $letter -and $tk.Count -ge 1 -and (($tk -join '').Length -ge 4)) { $kind = $(if ($lyricTokens -and (Get-TokenHits $tk $lyricTokens) -ge 0.5 * $tk.Count) { 'footage' } else { 'big words' }) }      # as big as a caption, and not one the clip maker put there at this moment (a line of the song in the footage is the music app's own lyric view)
            $marked += [pscustomobject]@{ Look = $lk; Kind = $kind; Line = $ln; Tokens = $tk }
        }
    }
    $overlay = @($marked | Where-Object { $_.Kind -in 'caption', 'headline', 'bar' })
    $expects = [bool]($caps.Count -or $head -or $bar); $readable = [bool](@($allLooks | Where-Object { $_.Read }).Count)

    # 7. inside the safe areas
    try {
        if (-not $drawn) { & $add 'safe-areas' $names['safe-areas'] 'not checked' '' 'what the clip maker put on this clip was not kept with it, so there is nothing to look for' }
        elseif (-not $expects) { & $add 'safe-areas' $names['safe-areas'] 'pass' 'no words were put on this clip' 'There are no captions, no player bar and no headline on this clip.' }
        elseif (-not $readable) { & $add 'safe-areas' $names['safe-areas'] 'not checked' '' 'the text reader built into Windows is not available, so the words could not be read back off the frames' }
        elseif (-not $overlay) { & $add 'safe-areas' $names['safe-areas'] 'not checked' "0 lines read on $($allLooks.Count) frames" 'Words were put on this clip, but none of them could be read back off the frames looked at.' }
        else {
            $out = @()
            foreach ($o in $overlay) { $l = $o.Line; $edgeWhy = @()
                if ($l.Y -lt $z.Top - 3) { $edgeWhy += "top at $([int]$l.Y) px (nothing above $($z.Top))" }
                if ($l.Y + $l.H -gt $H - $z.Bottom + 3) { $edgeWhy += "bottom at $([int]($l.Y + $l.H)) px (nothing below $($H - $z.Bottom))" }
                if ($H -gt $W * 1.5 -and $l.X + $l.W -gt $W - $z.Right + 3) { $edgeWhy += "right edge at $([int]($l.X + $l.W)) px (nothing past $($W - $z.Right), the buttons are there)" }
                if ($edgeWhy) { $out += [pscustomobject]@{ O = $o; Why = "the $($o.Kind) `"$($l.Text)`" at $($o.Look.T.ToString('0.0', $inv)) s: " + ($edgeWhy -join ', ') } } }
            if ($bar -and $H -gt $W * 1.5) { if ([double]$bar.y -lt $z.Top - 3 -or [double]$bar.y + [double]$bar.h -gt $H - $z.Bottom + 3 -or [double]$bar.x + [double]$bar.w -gt $W - $z.Right + 3) { $out += [pscustomobject]@{ O = $overlay[0]; Why = "the player bar's box ($([int]$bar.x), $([int]$bar.y), $([int]$bar.w) x $([int]$bar.h)) reaches outside the safe area" } } }
            $kinds = (@($overlay | Group-Object Kind | ForEach-Object { "$($_.Count) of the $($_.Name)" })) -join ', '
            if ($out) { & $add 'safe-areas' $names['safe-areas'] 'fail' "$($out.Count) outside, of $($overlay.Count) lines read on $($allLooks.Count) frames" ((@($out | Select-Object -First 3 | ForEach-Object { $_.Why })) -join '; ') (& $save $out[0].O.Look 'safe-areas') }
            else { & $add 'safe-areas' $names['safe-areas'] 'pass' "$($overlay.Count) lines read on $($allLooks.Count) frames ($kinds), all inside" 'Every caption, bar line and headline that could be read back sits clear of the top 250 px, the bottom 400 px and the right rail.' }
        }
    } catch { & $add 'safe-areas' $names['safe-areas'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }

    # 8. not over a face
    $faceLooks = @($allLooks | Where-Object { $_.Found })
    try {
        if (-not $drawn) { & $add 'words-over-face' $names['words-over-face'] 'not checked' '' 'what the clip maker put on this clip was not kept with it' }
        elseif (-not $expects) { & $add 'words-over-face' $names['words-over-face'] 'pass' 'no words were put on this clip' 'There is nothing on this clip that could cover a face.' }
        elseif (-not $faceLooks -or -not @($faceLooks | Where-Object { @($_.Faces).Count }).Count) { & $add 'words-over-face' $names['words-over-face'] $(if ($isRx) { 'not checked' } else { 'pass' }) "no face found on $($allLooks.Count) frames" $(if ($isRx) { 'No face could be found on any frame looked at, so nothing could be checked against a face.' } else { 'No face was found on the frames looked at, so there was no face to cover.' }) }
        elseif (-not $overlay -and -not $bar) { & $add 'words-over-face' $names['words-over-face'] 'not checked' '' 'none of the words on this clip could be read back off the frames looked at' }
        else {
            $hits = @(); $tested = 0
            $cv = $null; if ($card) { $cv = $card } elseif ($drawn -and $drawn.PSObject.Properties['artCover'] -and $drawn.artCover) { $cv = $drawn.artCover }      # the artist's cover on top (round 3): held to the same rule as the player bar
            foreach ($lk in $faceLooks) {
                $boxes = @($overlay | Where-Object { $_.Look -eq $lk } | ForEach-Object { [pscustomobject]@{ X = $_.Line.X; Y = $_.Line.Y; W = $_.Line.W; H = $_.Line.H; What = "the $($_.Kind) `"$($_.Line.Text)`""; Kind = [string]$_.Kind } })
                if ($bar -and (Test-BarShownAt $bar $lk.T)) { $boxes += [pscustomobject]@{ X = [double]$bar.x; Y = [double]$bar.y; W = [double]$bar.w; H = [double]$bar.h; What = 'the player bar'; Kind = 'bar' } }
                if ($cv -and [double]$lk.T -ge [double]$cv.from -and [double]$lk.T -lt [double]$cv.to) { $boxes += [pscustomobject]@{ X = [double]$cv.x; Y = [double]$cv.y; W = [double]$cv.w; H = [double]$cv.h; What = 'the cover'; Kind = 'bar' } }
                foreach ($f in @($lk.Faces)) { foreach ($b in $boxes) { $tested++
                    $why = Get-WordsOnFaceVerdict $f $b ([double]$lk.T); if ($why) { $hits += [pscustomobject]@{ Look = $lk; Why = $why } } } }
            }
            if ($hits) { & $add 'words-over-face' $names['words-over-face'] 'fail' "$($hits.Count) case(s) on $($faceLooks.Count) frames" ((@($hits | Select-Object -First 3 | ForEach-Object { $_.Why })) -join '; ') (& $save $hits[0].Look 'words-over-face') }
            else { & $add 'words-over-face' $names['words-over-face'] 'pass' "$tested pairs of a face and something drawn, on $($faceLooks.Count) frames: no caption reaches an eye line, and no headline or bar covers 3 percent of a face" 'No caption reaches the eye line of a face that was found, and no headline or bar lies over one.' }
        }
    } catch { & $add 'words-over-face' $names['words-over-face'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }

    # 9. no face cut by the edge of the frame, and nobody missing
    if ($isRx) {
        try {
            $people = 0; if ($drawn -and $drawn.faces) { $people = [int]$drawn.people } elseif ($u.PSObject.Properties['people'] -and $u.people -and $null -ne $u.people.count) { $people = [int]$u.people.count }
            if (-not $faceLooks) { & $add 'face-edge' $names['face-edge'] 'not checked' '' 'the face finder built into Windows could not be used on the frames' }
            else {
                $cut = @(); $seam = $(if ($drawn -and $drawn.faces -and [int]$drawn.people -eq 2) { $(if ($meta -and $meta.PSObject.Properties['picture'] -and $meta.picture -and $meta.picture.PSObject.Properties['faces'] -and $meta.picture.faces -and [int]$meta.picture.faces.seam -gt 0) { [double]$meta.picture.faces.seam } else { 960.0 * $H / 1920.0 }) } else { -1 })
                foreach ($lk in $faceLooks) { foreach ($f in @(Get-CheckRealFaces $lk.Faces $people)) {      # (a hand with a phone at a corner is not a face: see Get-CheckRealFaces)
                    $edgeWhy = @(); if ($f.X -le 0.02 * $W) { $edgeWhy += 'the left edge' }; if ($f.X + $f.W -ge 0.98 * $W) { $edgeWhy += 'the right edge' }; if ($f.Y -le 0.01 * $H) { $edgeWhy += 'the top edge' }; if ($f.Y + $f.H -ge 0.99 * $H) { $edgeWhy += 'the bottom edge' }
                    if ($seam -gt 0 -and $f.Y + $f.H / 2 -gt $seam -and $f.Y -le $seam + 0.008 * $H) { $edgeWhy += 'the top of the lower close-up' }
                    if ($seam -gt 0 -and $f.Y + $f.H / 2 -lt $seam -and $f.Y + $f.H -ge $seam - 0.008 * $H) { $edgeWhy += 'the bottom of the upper close-up' }
                    if ($edgeWhy) { $cut += [pscustomobject]@{ Look = $lk; Why = "a face touches $($edgeWhy -join ' and ') at $($lk.T.ToString('0.0', $inv)) s" } } } }
                $short = @($faceLooks | Where-Object { @(Get-CheckRealFaces $_.Faces $people).Count -lt $people }); $counts = (@($faceLooks | ForEach-Object { @($_.Faces).Count })) -join ', '
                $val = "faces found per frame: $counts ($people expected)"
                if ($cut) { & $add 'face-edge' $names['face-edge'] 'fail' $val ((@($cut | Select-Object -First 3 | ForEach-Object { $_.Why })) -join '; ') (& $save $cut[0].Look 'face-edge') }
                elseif ($people -ge 1 -and $short.Count -gt 0.5 * $faceLooks.Count) { & $add 'face-edge' $names['face-edge'] 'fail' $val "Fewer than $people face(s) could be found in $($short.Count) of $($faceLooks.Count) frames: somebody may be cut off, turned away or covered." (& $save $short[0] 'face-edge') }
                else { & $add 'face-edge' $names['face-edge'] 'pass' $val 'No face that was found touches an edge of the frame or of its close-up.' }
            }
        } catch { & $add 'face-edge' $names['face-edge'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
    }

    # 9b. (two faces stacked) both faces the same size, and sitting right in their panels: measured on the finished file
    $pic = $null; if ($meta -and $meta.PSObject.Properties['picture'] -and $meta.picture) { $pic = $meta.picture }
    if ($isRx -and $pic -and $drawn -and $drawn.faces -and [int]$drawn.people -eq 2) {
        $fm = $null; $seamPx = 960.0 * $H / 1920.0; $boxPx = 0.0
        if ($pic.PSObject.Properties['faces'] -and $pic.faces) { if ([int]$pic.faces.seam -gt 0) { $seamPx = [double]$pic.faces.seam }; $ic = @($pic.faces.inClip | ForEach-Object { $_ }); if ($ic.Count -ge 2) { $boxPx = (([double]$ic[0] + [double]$ic[1]) / 2.0) / 0.72 } }
        try { $fm = Measure-ClipFaces $File $W $H $len $seamPx $boxPx } catch { Add-SilentError $_ }
        try { $v = Get-FacesEvenVerdict $fm; & $add 'faces-even' 'Both faces the same size' $v.Result $v.Value $v.Said } catch { & $add 'faces-even' 'Both faces the same size' 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
        if ($pic.PSObject.Properties['follow'] -and $pic.follow) {
            try { $v = Get-FramingVerdict $fm $pic.follow $seamPx $H { param([double]$t) ConvertTo-FoundTime $map $t }; & $add 'framing' 'The faces sit right in their panels' $v.Result $v.Value $v.Said } catch { & $add 'framing' 'The faces sit right in their panels' 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
        }
    }

    # 10. captions only where the creator's own words are
    if ($isRx) {
        try {
            $heard = ($u.PSObject.Properties['transcript'] -and $u.transcript -and (@($u.transcript.words | ForEach-Object { $_ } | Where-Object { $_ }).Count -or @($u.transcript.phrases | ForEach-Object { $_ } | Where-Object { $_ }).Count))
            if (-not $drawn) { & $add 'captions-yours' $names['captions-yours'] 'not checked' '' 'what the clip maker put on this clip was not kept with it' }
            elseif ([string]$drawn.captionsFrom -match 'typed in the editor') { & $add 'captions-yours' $names['captions-yours'] 'pass' "$($caps.Count) lines, typed by you" 'The caption lines on this clip are ones you typed in the editor, so they are yours by your own hand.' }
            elseif (-not $rxOk) { & $add 'captions-yours' $names['captions-yours'] 'not checked' '' $whyNoRx }
            elseif (-not $heard) { & $add 'captions-yours' $names['captions-yours'] $(if ($caps.Count) { 'not checked' } else { 'pass' }) "$($caps.Count) lines" $(if ($caps.Count) { 'The words of this recording were not heard when it was understood, so the captions could not be held against them.' } else { 'There are no captions on this clip.' }) }
            else {
                $lw = @(); if ($meta -and $meta.PSObject.Properties['lyrics'] -and $meta.lyrics) { $lw = @($meta.lyrics.words) }
                $mine = @(Get-CreatorWords $u ($recStart + [double]$shown[0].A - 3) ($recStart + [double]$shown[-1].B + 3) $lw $true)
                $said = { param([double]$a, [double]$b) [bool]@($mine | Where-Object { [double]$_.e -gt $recStart + $a -and [double]$_.s -lt $recStart + $b }).Count }
                # only the caption lines that are IN the finished clip are held against the words (a line in a stretch that was cut out is not on it)
                $stray = @($capAt | Where-Object { -not (& $said ([double]$_.S - 0.4) ([double]$_.E + 0.4)) })
                # frames taken while the song plays and nobody of theirs is speaking: no caption-sized words may be up, apart from the bar's
                $quiet = @(); foreach ($lk in $songLooks) { $x = ConvertTo-FoundTime $map $lk.T; if ($null -ne $x -and -not (& $said ($x - 0.8) ($x + 0.8))) { $quiet += $lk } }
                $up = @($marked | Where-Object { $quiet -contains $_.Look -and $_.Kind -in 'caption', 'big words' })
                $val = "$($capAt.Count) caption line(s) in the clip, $($capAt.Count - $stray.Count) on your own words; $($quiet.Count) frame(s) of the song with nobody speaking looked at, caption-sized words on $(@($up | ForEach-Object { $_.Look.T } | Select-Object -Unique).Count)"
                if ($stray) { & $add 'captions-yours' $names['captions-yours'] 'fail' $val "A caption is up where none of your own words were heard: `"$([string]$stray[0].Text)`"." }
                elseif ($up) { & $add 'captions-yours' $names['captions-yours'] 'fail' $val "Caption-sized words are on screen while only the song plays: `"$($up[0].Line.Text)`" at $($up[0].Look.T.ToString('0.0', $inv)) s." (& $save $up[0].Look 'captions-yours') }
                elseif ($songFin -and -not $quiet.Count -and -not $caps.Count) { & $add 'captions-yours' $names['captions-yours'] 'pass' $val 'There are no captions on this clip.' }
                else { & $add 'captions-yours' $names['captions-yours'] 'pass' $val 'Every caption line sits on words that are your own, and no caption is up while only the song plays.' }
            }
        } catch { & $add 'captions-yours' $names['captions-yours'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
    }

    # 11. the headline
    try {
        if (-not $drawn) { & $add 'headline' $names['headline'] 'not checked' '' 'what the clip maker put on this clip was not kept with it' }
        elseif (-not $head) { & $add 'headline' $names['headline'] 'pass' 'none' 'There is no headline on this clip (it is marked as needing one; one is only ever written, never made from what was heard).' }
        else {
            $lyr = @(); $st = ''; if ($meta -and $meta.PSObject.Properties['lyrics'] -and $meta.lyrics) { $lyr = @($meta.lyrics.lines | ForEach-Object { $_ } | ForEach-Object { [string]$_.text }) }
            if ($isRx) { foreach ($s in @($u.songs | ForEach-Object { $_ })) { if ($meta -and $meta.song -and [int]$s.id -eq [int]$meta.song.id) { $st = [string]$s.title; $lyr += @($s.lyricsSeen | ForEach-Object { $_ } | ForEach-Object { $_.lines } | ForEach-Object { [string]$_ }) } } }
            $prob = Get-HeadlineProblem ([string]$head.text) $lyr $st; $want = @(Get-CheckTokens ([string]$head.text)); $capBad = Get-HeadlineCapVerdict $head
            if ($capBad) { & $add 'headline' $names['headline'] 'fail' $capBad.Value $capBad.Said (& $save $headLook 'headline') }
            elseif ($prob) { & $add 'headline' $names['headline'] 'fail' "`"$([string]$head.text)`"" "The headline cannot stand: $prob." (& $save $headLook 'headline') }
            elseif (-not $headLook -or -not $headLook.Read) { & $add 'headline' $names['headline'] 'not checked' "`"$([string]$head.text)`"" 'The headline is not a line of the song, but it could not be read back off the frame (the text reader built into Windows is not available).' }
            else {
                $headShown = [string]$head.text; if (Get-Command ConvertTo-StarredSwears -ErrorAction SilentlyContinue) { $headShown = ConvertTo-StarredSwears $headShown }      # the frame shows it starred
                $rb = Get-HeadlineReadBack $headShown $headLook.Lines $headLook.File; $want = @($rb.Want); $n = [int]$rb.N; $val ="`"$([string]$head.text)`": $n of $($want.Count) words read back off the frame at $($headLook.T.ToString('0.0', $inv)) s"
                if ($n -ge [Math]::Ceiling(0.8 * $want.Count)) { & $add 'headline' $names['headline'] 'pass' $val 'The headline is not a line of the song and reads back whole.' }
                elseif ($n -ge 1) { & $add 'headline' $names['headline'] 'fail' $val 'Only part of the headline could be read on the frame, so it may be cut off or covered.' (& $save $headLook 'headline') }
                else { & $add 'headline' $names['headline'] 'not checked' $val 'None of the headline could be read back off the frame, so it could not be checked for being cut off.' (& $save $headLook 'headline') }
            }
        }
    } catch { & $add 'headline' $names['headline'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }

    # 11b. the song card shows the title the understanding established, and nothing else (Reactions)
    if ($isRx) {
        try {
            $cardSong = $null; if ($meta -and $meta.PSObject.Properties['song'] -and $meta.song) { $cardSong = @($u.songs | ForEach-Object { $_ } | Where-Object { $_ -and [int]$_.id -eq [int]$meta.song.id }) | Select-Object -First 1 }
            $cardReads = $null
            if ($drawn -and $readable) {
                $cardReads = @()
                if ($bar) { foreach ($lk in $allLooks) { if (-not $lk.Read) { continue }
                    $inCard = @($lk.Lines | Where-Object { $cx = $_.X + $_.W / 2; $cy = $_.Y + $_.H / 2; $cx -ge [double]$bar.x - 10 -and $cx -le [double]$bar.x + [double]$bar.w + 10 -and $cy -ge [double]$bar.y - 10 -and $cy -le [double]$bar.y + [double]$bar.h + 10 } | ForEach-Object { [string]$_.Text })
                    $cardReads += [pscustomobject]@{ T = $lk.T; Lines = $inCard } } }
            }
            $cv = Get-SongCardVerdict $cardSong $bar $cardReads ([bool]$drawn)
            $cf = ''; if ($cv.Result -eq 'fail' -and $null -ne $cv.BadAt) { $cf = & $save (@($allLooks | Where-Object { [Math]::Abs($_.T - [double]$cv.BadAt) -lt 0.001 }) | Select-Object -First 1) 'song-card' }
            & $add 'song-card' $names['song-card'] $cv.Result $cv.Value $cv.Said $cf
        } catch { & $add 'song-card' $names['song-card'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
    }

    # 12. the clip ends where a sentence ends
    if ($isRx) {
        try {
            if (-not $rxOk) { & $add 'sentence-end' $names['sentence-end'] 'not checked' '' $whyNoRx }
            else {
                $endRec = $recStart + [double]$shown[-1].B; $lw = @(); if ($meta -and $meta.PSObject.Properties['lyrics'] -and $meta.lyrics) { $lw = @($meta.lyrics.words) }
                $near = @(Get-CreatorWords $u ($endRec - 12) ($endRec + 4) $lw $true)
                # the ear marks a word a little early, so a word that starts in the last quarter second is taken to come after the end
                $before = @($near | Where-Object { [double]$_.s -lt $endRec - 0.25 }); $after = @($near | Where-Object { [double]$_.s -ge $endRec - 0.25 })
                # and by the sound itself: is something still sounding in the last tenth of a second of the finished clip?
                $tailSaid = ''; $tailLoud = $false
                try {
                    $rawE = Join-Path $work 'end.raw'
                    $rE = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-sseof', '-6', '-i', $File, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', $rawE) 'Normal'
                    if ($rE.ExitCode -eq 0 -and (Test-Path $rawE)) {
                        $dbE = [ClipStudio.Envelope]::Db($rawE, 80)
                        if ($dbE.Length -gt 120) { $srt = [double[]]$dbE.Clone(); [Array]::Sort($srt); $refE = $srt[[int]($srt.Length * 0.9)]; $sumE = 0.0; for ($qE = $dbE.Length - 11; $qE -lt $dbE.Length - 3; $qE++) { $sumE += $dbE[$qE] }; $tailE = $sumE / 8.0
                            $tailSaid = "; the last tenth of a second is $([int][Math]::Round($refE - $tailE)) dB under the talk before it"; $tailLoud = (($refE - $tailE) -lt 6.0) }
                    }
                } catch { Add-SilentError $_ }
                $recEnd = $null; if ($meta -and $meta.PSObject.Properties['moment'] -and $meta.moment -and $meta.moment.PSObject.Properties['after'] -and $meta.moment.after -and [bool]$meta.moment.after.endsOnSentence -and [string]$meta.moment.after.words) { $recEnd = $meta.moment }
                if (-not $before -and $recEnd) {
                    # this check's own reading (the lyric lines, the microphone's level) took the words said over the song for the song's; the record says what the finder heard
                    # as his and where it ends. The clip must end where the record's last piece does, and the record's end must be a sentence end.
                    $pe = [double]@($recEnd.pieces | ForEach-Object { $_ })[-1].end; $gap = $endRec - $pe
                    if ([Math]::Abs($gap) -le 0.35) { & $add 'sentence-end' $names['sentence-end'] 'pass' "by the record: the clip ends $([Math]::Round([Math]::Abs($gap), 2)) s from where the cut ends, on $([string]$recEnd.after.endsOn)" 'The clip ends where the cut ends, and the cut ends on a sentence end as the word times say (this check''s own reading of the words took the words over the song for the song''s, so the record is what says it).' }
                    else { & $add 'sentence-end' $names['sentence-end'] 'fail' "by the record: the clip ends $([Math]::Round($gap, 2)) s from where the cut ends" 'The clip does not end where the cut ends, so it may stop inside a sentence.' }
                }
                elseif (-not $before) { & $add 'sentence-end' $names['sentence-end'] 'not checked' '' 'None of your own words were heard in the last twelve seconds of the clip, so there is no sentence to end on.' }
                else {
                    $last = $before[-1]; $le = [Math]::Min([double]$last.e, [double]$last.s + 1.2); $stops = [bool]@($near | Where-Object { ([string]$_.w) -match '[.!?]["'')\]]?$' }).Count
                    $val = "the last word is `"$([string]$last.w)`", ending $([Math]::Round($endRec - $le, 2)) s before the clip does$tailSaid"
                    if ($tailLoud) { & $add 'sentence-end' $names['sentence-end'] 'fail' $val 'Something is still sounding at full level when the clip ends, so the end may cut into a word.' }
                    elseif ($le -gt $endRec + 0.15) { & $add 'sentence-end' $names['sentence-end'] 'fail' "the clip ends $([Math]::Round($le - $endRec, 2)) s inside the word `"$([string]$last.w)`"" 'The end cuts into a word.' }
                    elseif (([string]$last.w) -match '[.!?]["'')\]]?$') { & $add 'sentence-end' $names['sentence-end'] 'pass' $val 'The clip ends after a full stop, as the word times say. Whether the thought is finished was not judged.' }
                    elseif ($after -and ([double]$after[0].s - $le) -lt 0.9) { & $add 'sentence-end' $names['sentence-end'] 'fail' "$val; `"$([string]$after[0].w)`" follows $([Math]::Round([double]$after[0].s - $le, 2)) s later" 'The clip stops in the middle of a sentence.' }
                    elseif (-not $stops) { & $add 'sentence-end' $names['sentence-end'] 'not checked' $val 'No full stops were heard anywhere near the end, so whether this is a sentence end could not be told.' }
                    else { & $add 'sentence-end' $names['sentence-end'] 'fail' $val 'The last word kept does not end a sentence (no full stop was heard on it).' }
                }
            }
        } catch { & $add 'sentence-end' $names['sentence-end'] 'not checked' '' "it could not be measured ($($_.Exception.Message))" }
    }

    # 13. NOT a check: the hold line (W-0470). What is on the screen at 0, 1.5 and 3 s, as it was read back off those frames: the words, the
    # faces, and whether the song card is up. The aim is about 58 percent still watching at 3 s and 50 percent at 5 s; this only reports what
    # the first three seconds hold, so the person who looks can see it. It is never a pass or a fail, and it cannot make a clip "need a look".
    try {
        $holdAt = @(); $cardTitleKey = ''
        if ($isRx -and $meta -and $meta.PSObject.Properties['song'] -and $meta.song) { $sg = @($u.songs | ForEach-Object { $_ } | Where-Object { $_ -and [int]$_.id -eq [int]$meta.song.id }) | Select-Object -First 1; if ($sg -and [string]$sg.title) { $cardTitleKey = ConvertTo-PlainKey ([string]$sg.title) } }
        foreach ($ht in 0.0, 1.5, 3.0) {
            if ($ht -gt $len - 0.1) { continue }
            $hk = & $look $ht; $hw = @(); $hf = $null; $hc = $null
            if ($hk.Ok -and $hk.Read) { $hw = @($hk.Lines | ForEach-Object { [string]$_.Text } | Where-Object { $_ -and $_.Trim().Length -ge 2 }) }
            if ($hk.Ok -and $hk.Found) { $hf = @($hk.Faces).Count }
            if ($cardTitleKey -and $hk.Ok -and $hk.Read) { $hc = [bool]@($hw | Where-Object { (ConvertTo-PlainKey $_) -match [regex]::Escape($cardTitleKey) }).Count }
            $holdAt += [pscustomobject][ordered]@{ at = $ht; words = @($hw | Select-Object -First 6); read = [bool]($hk.Ok -and $hk.Read); faces = $hf; card = $hc }
        }
        $holdSaid = (@($holdAt | ForEach-Object { "at $($_.at.ToString('0.0', $inv)) s: " + $(if (-not $_.read) { 'the words could not be read back' } elseif ($_.words.Count) { 'words ' + ((@($_.words | ForEach-Object { '"' + $_ + '"' })) -join ', ') } else { 'no words' }) + '; ' + $(if ($null -eq $_.faces) { 'faces not counted' } else { "$($_.faces) face(s)" }) + $(if ($null -ne $_.card) { $(if ($_.card) { '; the song card is up' } else { '; no song card' }) }) }) -join ' | ')
        $script:holdLine = [pscustomobject][ordered]@{ info = 'Reported for him to look at. Never a pass or a fail.'; aim = 'about 58 percent still watching at 3 s and 50 percent at 5 s (W-0470): a target for the first seconds, measured later on posts'; at = @($holdAt); said = $holdSaid }
    } catch { Add-SilentError $_; $script:holdLine = [pscustomobject][ordered]@{ info = 'Reported for him to look at. Never a pass or a fail.'; at = @(); said = "the first seconds could not be read ($($_.Exception.Message))" } }

    # the frames that failed go beside the clip; frames from an earlier check of this clip are cleared first
    if (-not $NoSave) {
        Get-ChildItem -LiteralPath $fi.DirectoryName -File -Filter '*.jpg' -ErrorAction SilentlyContinue | Where-Object { $_.Name.StartsWith("$($fi.BaseName) check ") } | Remove-Item -Force -ErrorAction SilentlyContinue
        foreach ($k in $script:checkKeep) { try { Copy-Item -LiteralPath $k[0] -Destination (Join-Path $fi.DirectoryName $k[1]) -Force } catch { Add-SilentError $_ } }
    }
    } finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $fails = @($checks | Where-Object { $_.result -eq 'fail' }); $unknown = @($checks | Where-Object { $_.result -eq 'not checked' })
    $reasons = @(@($fails | ForEach-Object { "$($_.name): $($_.said)" }) + @($unknown | ForEach-Object { "$($_.name): not checked ($($_.said))" }))
    $ok = (-not $fails -and -not $unknown)
    $said = if ($ok) { "passed all $($checks.Count) checks. Nobody has listened." } else { "NEEDS A LOOK: $($fails.Count) failed, $($unknown.Count) not checked, of $($checks.Count). " + ($reasons -join ' | ') + ' Nobody has listened.' }
    $res = [pscustomobject][ordered]@{ version = $script:CheckVersion; checked = (Get-Date -Format 's'); clip = $fi.Name; result = $(if ($ok) { 'passed' } else { 'needs a look' }); said = $said; reasons = @($reasons)
        listened = $false; nobodyListened = $script:CheckNobody; notRun = @($(if (-not $isRx) { 'The checks that need the recording to have been understood (the song heard, the reaction shown, a face on the first frame and at the edges, captions on your own words, a sentence end) are for Reactions clips and were not run on this one.' })); checks = @($checks) }
    if ($script:holdLine) { $res | Add-Member -NotePropertyName holdLine -NotePropertyValue $script:holdLine -Force }
    if (-not $NoSave -and $meta) { try { Update-ClipMeta $metaFile $base @{ "check_$layout" = $res } -OnlyIfExists } catch { Add-SilentError $_ } }
    return $res
}

if ($CheckThis) {
    $r = Test-FinishedClip $CheckThis
    if (-not $r) { 'Not a finished clip of Clip Studio (or it was not found).'; exit 1 }
    "$($r.clip): $($r.result)"; foreach ($c in $r.checks) { '  {0,-12} {1,-40} {2}' -f $c.result, $c.name, $c.value }
    $r.nobodyListened
    if ($r.result -ne 'passed') { exit 2 }
}
