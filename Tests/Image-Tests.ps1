# Pictures without System.Drawing (Image.ps1): ffmpeg reads a picture into BGRA bytes and writes them back, and the
# picture code of the engine works on those bytes under PowerShell 7 and on a Mac.
# Two kinds of check:
#   - the new route itself, under BOTH hosts (sizes, the bytes of a picture, cutting, see-through edges, the classes of
#     the old names answering under 7);
#   - THE TWO ROUTES COMPARED, under Windows PowerShell 5.1 only: the old System.Drawing code and the new code are run on
#     the same pictures in the same process and their answers compared (numbers equal; pictures pixel-equal, or the
#     largest difference measured and held under a stated bound). The old code compiles only under 5.1, so under 7 these
#     say SKIPPED. CLIP_IMAGE_ROUTE=raw is set inside a check to run the new route of a PowerShell function, and always
#     cleared again.
# Dot-sourced by Run-Tests.ps1 after the app files are loaded (Check, Equal, Skip, $root, $tmp come from there). ASCII-only source.
Write-Output 'Pictures without System.Drawing (Image.ps1):'
$imT = Join-Path $tmp ('image-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $imT | Out-Null
$imCore = ($PSVersionTable.PSEdition -eq 'Core')
$script:imNotes = @()
function Invoke-ImRaw([scriptblock]$do) { $had = $env:CLIP_IMAGE_ROUTE; try { $env:CLIP_IMAGE_ROUTE = 'raw'; & $do } finally { $env:CLIP_IMAGE_ROUTE = $had } }
function Invoke-ImOld([scriptblock]$do) { $had = $env:CLIP_IMAGE_ROUTE; try { $env:CLIP_IMAGE_ROUTE = $null; & $do } finally { $env:CLIP_IMAGE_ROUTE = $had } }
# A made-up picture as Pixels: a dark window, a block of coloured squares, a bright bar and a soft fade (seeded, so the same every run).
function New-ImScene([int]$w, [int]$h, [int]$seed) {
    $p = New-Object ClipStudio.Pixels $w, $h, 44, 40, 40, 255; $rnd = New-Object Random $seed; $b = $p.Bgra
    for ($i = 0; $i -lt 700; $i++) { $x0 = $rnd.Next(0, [Math]::Max(1, $w - 8)); $y0 = $rnd.Next(0, [Math]::Max(1, $h - 8)); $c = @($rnd.Next(40, 256), $rnd.Next(40, 256), $rnd.Next(40, 256)); for ($y = $y0; $y -lt $y0 + 8; $y++) { for ($x = $x0; $x -lt $x0 + 8; $x++) { $q = ($y * $w + $x) * 4; $b[$q] = $c[0]; $b[$q + 1] = $c[1]; $b[$q + 2] = $c[2] } } }
    for ($y = [int]($h * 0.7); $y -lt [int]($h * 0.74); $y++) { for ($x = [int]($w * 0.1); $x -lt [int]($w * 0.6); $x++) { $q = ($y * $w + $x) * 4; $b[$q] = 235; $b[$q + 1] = 235; $b[$q + 2] = 240 } }
    for ($y = [int]($h * 0.8); $y -lt $h; $y++) { for ($x = 0; $x -lt $w; $x++) { $q = ($y * $w + $x) * 4; $v = [byte](($x * 255) / $w); $b[$q] = $v; $b[$q + 1] = [byte](255 - $v); $b[$q + 2] = 128 } }
    return $p
}
# GDI+'s reading of a picture as Pixels (5.1 only): what LockBits gives in 32 bits a pixel.
function Read-ImGdi([string]$path) {
    Add-Type -AssemblyName System.Drawing; $bmp = New-Object Drawing.Bitmap $path; $w = $bmp.Width; $h = $bmp.Height
    $d = $bmp.LockBits((New-Object Drawing.Rectangle 0, 0, $w, $h), [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format32bppArgb); $o = New-Object ClipStudio.Pixels $w, $h
    try { for ($y = 0; $y -lt $h; $y++) { [Runtime.InteropServices.Marshal]::Copy([IntPtr]($d.Scan0.ToInt64() + [long]$y * $d.Stride), $o.Bgra, $y * $w * 4, $w * 4) } } finally { $bmp.UnlockBits($d); $bmp.Dispose() }
    return $o
}
function Skip-ImOn7 { if ($imCore) { Skip 'the old System.Drawing code compiles only under Windows PowerShell 5.1; this compares the two routes there'; return $true }; return $false }

Check 'Image.ps1 is loaded by Common.ps1, and the route is System.Drawing under 5.1 and ffmpeg under 7 (CLIP_IMAGE_ROUTE=raw forces ffmpeg)' {
    foreach ($fn in 'Test-ClipDrawingRoute', 'Initialize-ClipPixels', 'Read-ClipPixels', 'Get-ClipImageSize') { if (-not (Get-Command $fn -CommandType Function -ErrorAction SilentlyContinue)) { throw "$fn is not loaded" } }
    Invoke-ImOld { Equal (Test-ClipDrawingRoute) (-not $imCore) }; Invoke-ImRaw { Equal (Test-ClipDrawingRoute) $false }
    foreach ($cs in $script:ClipPixelsSource, $script:ClipPixelsForward, $script:ClipLineLightForward) { if ($cs -match '(?m)^\s*using System\.Drawing|new Bitmap\(|\.LockBits\(|\.GetPixel\(|Graphics\.FromImage') { throw 'the C# of Image.ps1 uses System.Drawing' } }
    Initialize-ClipPixels; if (-not [ClipStudio.Pixels]::Ffmpeg) { throw 'no ffmpeg was given to the picture code' }
    foreach ($ty in 'ClipStudio.PictureMath', 'ClipStudio.LineLight') { if (-not ($ty -as [type])) { throw "$ty is not loaded" } } }
Check 'a picture written and read back through ffmpeg is the same, every byte, alpha included (PNG), and its size is read from its header' {
    Initialize-ClipPixels; $p = New-ImScene 333 217 1; for ($q = 3; $q -lt $p.Bgra.Length; $q += 28) { $p.Bgra[$q] = [byte]((($q - 3) / 4) % 256) }
    $f = Join-Path $imT 'round.png'; $p.Save($f); Equal (([ClipStudio.Pixels]::SizeOf($f)) -join 'x') '333x217'
    $r = [ClipStudio.Pixels]::Read($f); Equal (([ClipStudio.Pixels]::Compare($p, $r)) -join ',') '0,0,-1'
    for ($q = 3; $q -lt $p.Bgra.Length; $q += 4) { $p.Bgra[$q] = 255 }; $j = Join-Path $imT 'round.jpg'; $p.Save($j); Equal (([ClipStudio.Pixels]::SizeOf($j)) -join 'x') '333x217'; Equal ((Get-ClipImageSize $j) -join 'x') '333x217'
    Equal (([ClipStudio.Pixels]::Probe($j)) -join 'x') '333x217'
    $rj = [ClipStudio.Pixels]::Read($j); $c = [ClipStudio.Pixels]::Compare($p, $rj); if ($c[0] -gt 80) { throw "a JPEG read back $($c[0]) away from what was written" } }
Check 'a frame of a video is read at its own size, and a file that is no picture is refused with the reason' {
    $ff = Get-ClipFfmpeg; $v = Join-Path $imT 'v.mp4'; [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=s=320x180:r=10:d=1', '-pix_fmt', 'yuv420p', $v))
    $r = Read-ClipPixels $v; Equal "$($r.Width)x$($r.Height)" '320x180'; Equal $r.Bgra.Length (320 * 180 * 4)
    $bad = Join-Path $imT 'bad.png'; [IO.File]::WriteAllText($bad, 'not a picture'); $msg = ''; try { [void](Read-ClipPixels $bad) } catch { $msg = $_.Exception.Message }; if (-not $msg) { throw 'a file that is no picture was read' }
    $msg = ''; try { [void](Read-ClipPixels (Join-Path $imT 'none.png')) } catch { $msg = $_.Exception.Message }; if ($msg -notmatch 'no picture at') { throw "a missing file said: $msg" } }
Check 'cutting, laying rows on a canvas, the box of what was drawn and a rounded tile work on the bytes' {
    $p = New-ImScene 64 48 2; $c = $p.Crop(10, 5, 20, 30); Equal "$($c.Width)x$($c.Height)" '20x30'; Equal (($c.Pixel(0, 0)) -join ',') (($p.Pixel(10, 5)) -join ','); Equal (($c.Pixel(19, 29)) -join ',') (($p.Pixel(29, 34)) -join ',')
    $msg = ''; try { [void]$p.Crop(50, 0, 20, 10) } catch { $msg = 'refused' }; Equal $msg 'refused'
    $cv = New-Object ClipStudio.Pixels 64, 40, 18, 16, 16, 255; $cv.PasteRows($p, 10, 20, 7); Equal (($cv.Pixel(3, 0)) -join ',') '16,16,18,255'; Equal (($cv.Pixel(3, 7)) -join ',') (($p.Pixel(3, 10)) -join ','); Equal (($cv.Pixel(63, 26)) -join ',') (($p.Pixel(63, 29)) -join ','); Equal (($cv.Pixel(3, 27)) -join ',') '16,16,18,255'
    $s = New-Object ClipStudio.Pixels 50, 40; if ($null -ne $s.AlphaBounds(2, 6)) { throw 'a see-through picture has a box' }
    foreach ($xy in @(@(11, 9), @(30, 21), @(20, 30))) { $s.Bgra[($xy[1] * 50 + $xy[0]) * 4 + 3] = 200 }; Equal (($s.AlphaBounds(2, 6)) -join ',') '20,21,30,30'; Equal (($s.AlphaBounds(1, 6)) -join ',') '11,9,30,30'
    $t = [ClipStudio.Pixels]::RoundedTile($p.Crop(0, 0, 40, 40), 40, 8, 16, -0.5); Equal $t.Pixel(0, 0)[3] 0; Equal $t.Pixel(20, 20)[3] 255; Equal (($t.Pixel(20, 20))[0..2] -join ',') (($p.Pixel(20, 20))[0..2] -join ','); Equal $t.Pixel(20, 0)[3] 128 }

# ---- the two routes compared (5.1) ----
Check 'BOTH ROUTES: a PNG reads as the same bytes through GDI+ and through ffmpeg; a JPEG within 3 of 255 (made-up pictures, the app''s own frame sizes)' {
    if (Skip-ImOn7) { return }
    Add-Type -AssemblyName System.Drawing; $worst = 0; $share = 0.0
    foreach ($sz in @(@(1920, 1080), @(1080, 1920), @(800, 450))) {
        $p = New-ImScene $sz[0] $sz[1] 3; $png = Join-Path $imT "d-$($sz[0]).png"; $p.Save($png)
        $c = [ClipStudio.Pixels]::Compare((Read-ImGdi $png), [ClipStudio.Pixels]::Read($png)); Equal "$($c[0]) $($c[1])" '0 0'
        $bmp = New-Object Drawing.Bitmap $png; $gp = Join-Path $imT "g-$($sz[0]).png"; $bmp.Save($gp, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()      # a PNG GDI+ wrote itself
        $c = [ClipStudio.Pixels]::Compare((Read-ImGdi $gp), [ClipStudio.Pixels]::Read($gp)); Equal "$($c[0]) $($c[1])" '0 0'
        $jpg = Join-Path $imT "d-$($sz[0]).jpg"; [void](Invoke-ClipFfmpeg (Get-ClipFfmpeg) @('-hide_banner', '-loglevel', 'error', '-y', '-i', $png, '-q:v', '2', $jpg))      # as the app writes its frames
        $c = [ClipStudio.Pixels]::Compare((Read-ImGdi $jpg), [ClipStudio.Pixels]::Read($jpg)); if ($c[0] -gt $worst) { $worst = $c[0] }; $share = [Math]::Max($share, $c[1] / [double]($sz[0] * $sz[1]))
    }
    $script:imNotes += "JPEG read by GDI+ and by ffmpeg: largest difference $worst of 255, on at most $([Math]::Round(100 * $share, 1)) percent of pixels"
    if ($worst -gt 3) { throw "a JPEG reads $worst of 255 apart" } }
Check 'BOTH ROUTES: the seams, the movement, the cover above the title, the cover beside it and how much a box changed give the same answers' {
    if (Skip-ImOn7) { return }
    Initialize-ClipPixels; $rnd = New-Object Random 7; $raw = New-Object byte[] (120 * 60 * 3); $rnd.NextBytes($raw); for ($i = 0; $i -lt $raw.Length; $i += 120) { for ($k = 0; $k -lt 50 -and $i + $k -lt $raw.Length; $k++) { $raw[$i + $k] = 200 } }
    Equal (([ClipStudio.PictureMath]::ColumnSeams($raw, 120, 60, 3)) -join ',') (([ClipStudio.RawPictureMath]::ColumnSeams($raw, 120, 60, 3)) -join ',')
    Equal (([ClipStudio.PictureMath]::RowSeams($raw, 120, 60, 3)) -join ',') (([ClipStudio.RawPictureMath]::RowSeams($raw, 120, 60, 3)) -join ',')
    $mo = New-Object byte[] (24 * 32 * 9); $rnd.NextBytes($mo); $a = [ClipStudio.PictureMath]::Movement($mo, 24, 32); $b = [ClipStudio.RawPictureMath]::Movement($mo, 24, 32); Equal ($a[0] -join ',') ($b[0] -join ','); Equal ($a[1] -join ',') ($b[1] -join ',')
    # the pictures the app's own cover checks draw (Run-Tests.ps1), and made-up scenes, as PNG and as JPEG
    $files = @(Get-ChildItem -LiteralPath $tmp -Filter 'art*.png' -File | ForEach-Object { $_.FullName })
    foreach ($sd in 4, 5) { $p = New-ImScene 1920 1080 $sd; $f = Join-Path $imT "s$sd.png"; $p.Save($f); $files += $f; $j = Join-Path $imT "s$sd.jpg"; $p.Save($j); $files += $j }
    Add-Type -AssemblyName System.Drawing      # a cover above a title (800 x 450) and one beside a title (1920 x 1080), drawn as the app's own cover checks draw them
    foreach ($k in 1, 2, 3) { $bmp = New-Object Drawing.Bitmap 800, 450; $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(40, 40, 44)); $rnd = New-Object Random $k; $aw = @(200, 200, 380)[$k - 1]; $ah = @(200, 200, 120)[$k - 1]
        for ($i = 0; $i -lt 900; $i++) { $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($rnd.Next(60, 255), $rnd.Next(60, 255), $rnd.Next(60, 255))); $g.FillRectangle($br, 300 + $rnd.Next(0, $aw - 8), 60 + $rnd.Next(0, $ah - 8), 8, 8); $br.Dispose() }
        $g.Dispose(); $f = Join-Path $imT "above$k.png"; $bmp.Save($f, [Drawing.Imaging.ImageFormat]::Png); $j = Join-Path $imT "above$k.jpg"; $bmp.Save($j, [Drawing.Imaging.ImageFormat]::Jpeg); $bmp.Dispose(); $files += $f, $j }
    foreach ($k in 1, 2) { $bmp = New-Object Drawing.Bitmap 1920, 1080; $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(36, 34, 40)); $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAlias; $rnd = New-Object Random 5; $aw = @(100, 190)[$k - 1]; $ah = @(100, 56)[$k - 1]
        for ($i = 0; $i -lt 700; $i++) { $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($rnd.Next(40, 255), $rnd.Next(40, 255), $rnd.Next(40, 255))); $g.FillRectangle($br, 28 + $rnd.Next(0, $aw - 6), 26 + $rnd.Next(0, $ah - 6), 6, 6); $br.Dispose() }
        $f1 = New-Object Drawing.Font 'Arial', 17, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel); $f2 = New-Object Drawing.Font 'Arial', 34, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel)
        $g.DrawString('Asleep Talking', $f1, [Drawing.Brushes]::WhiteSmoke, 212, 50); $g.DrawString('Magnus Ferrell - Asleep', $f1, [Drawing.Brushes]::WhiteSmoke, 158, 98); $g.DrawString('Where did you go? We were falling', $f2, [Drawing.Brushes]::WhiteSmoke, 48, 215); $f1.Dispose(); $f2.Dispose()
        $g.Dispose(); $f = Join-Path $imT "beside$k.png"; $bmp.Save($f, [Drawing.Imaging.ImageFormat]::Png); $j = Join-Path $imT "beside$k.jpg"; $bmp.Save($j, [Drawing.Imaging.ImageFormat]::Jpeg); $bmp.Dispose(); $files += $f, $j }
    if ($files.Count -lt 14) { throw "only $($files.Count) pictures to compare" }
    $found = 0
    $asks = @(@(340, 290, 120, 40), @(44, 52, 394, 933), @(900, 600, 300, 60), @(100, 39, 50, 50), @(600, 380, 400, 80))
    $read = @{}; foreach ($f in $files) { $read[$f] = [ClipStudio.Pixels]::Read($f) }
    foreach ($f in $files) { $px = $read[$f]
        foreach ($q in $asks) {
            $o = [ClipStudio.PictureMath]::ArtBox($f, $q[0], $q[1], $q[2], $q[3]); $n = [ClipStudio.RawPictureMath]::ArtBox($px, $q[0], $q[1], $q[2], $q[3]); if ($o) { $found++ }; if ("$o" -ne "$n" -and $f -match '\.png$') { throw "ArtBox $($q -join ',') on $(Split-Path $f -Leaf): '$o' and '$n'" }
            $o = [ClipStudio.PictureMath]::ArtBoxBeside($f, $q[0], $q[1], $q[2], $q[3]); $n = [ClipStudio.RawPictureMath]::ArtBoxBeside($px, $q[0], $q[1], $q[2], $q[3]); if ($o) { $found++ }; if ("$o" -ne "$n" -and $f -match '\.png$') { throw "ArtBoxBeside $($q -join ',') on $(Split-Path $f -Leaf): '$o' and '$n'" } }
        foreach ($g in $files) { $pg = $read[$g]; if ($pg.Width -ne $px.Width -and ($f -notmatch '\.png$' -or $g -notmatch '\.png$')) { continue }
            foreach ($bx in @(@(300, 60, 200, 200), @(0, 0, 4000, 4000), @(28, 26, 100, 100))) { $o = [ClipStudio.PictureMath]::BoxChange($f, $g, $bx[0], $bx[1], $bx[2], $bx[3]); $n = [ClipStudio.RawPictureMath]::BoxChange($px, $pg, $bx[0], $bx[1], $bx[2], $bx[3]); if ($f -match '\.png$' -and $g -match '\.png$') { Equal $n $o } } } }
    if ($found -lt 4) { throw "only $found covers were found at all: the comparison says little" }
    # on a JPEG the two readings may differ by a few levels: how often that changes an answer is counted
    $same = 0; $all = 0; foreach ($f in @($files | Where-Object { $_ -match '\.jpg$' })) { $px = $read[$f]; foreach ($q in $asks) { $all += 2; if ("$([ClipStudio.PictureMath]::ArtBox($f, $q[0], $q[1], $q[2], $q[3]))" -eq "$([ClipStudio.RawPictureMath]::ArtBox($px, $q[0], $q[1], $q[2], $q[3]))") { $same++ }; if ("$([ClipStudio.PictureMath]::ArtBoxBeside($f, $q[0], $q[1], $q[2], $q[3]))" -eq "$([ClipStudio.RawPictureMath]::ArtBoxBeside($px, $q[0], $q[1], $q[2], $q[3]))") { $same++ } } }
    $script:imNotes += "covers on PNG pictures: every answer the same ($found found by the old code); on JPEG pictures: $same of $all answers the same through both readings" }
Check 'BOTH ROUTES: the brightness of the lyric lines is the same on a PNG, and within 3 on a JPEG' {
    if (Skip-ImOn7) { return }
    Initialize-ClipPixels; $boxes = [int[]]@(0, 0, 1920, 1080, 100, 700, 900, 60, 1800, 1000, 400, 400, -5, -5, 30, 30, 192, 756, 960, 44)
    $worst = 0.0
    foreach ($sd in 6, 8) { $p = New-ImScene 1920 1080 $sd; $f = Join-Path $imT "l$sd.png"; $p.Save($f); $j = Join-Path $imT "l$sd.jpg"; $p.Save($j)
        Equal (([ClipStudio.LineLight]::Of($f, $boxes)) -join ',') (([ClipStudio.RawPictureMath]::LineLight([ClipStudio.Pixels]::Read($f), $boxes)) -join ',')
        $o = [ClipStudio.LineLight]::Of($j, $boxes); $n = [ClipStudio.RawPictureMath]::LineLight([ClipStudio.Pixels]::Read($j), $boxes); for ($i = 0; $i -lt $o.Count; $i++) { $worst = [Math]::Max($worst, [Math]::Abs($o[$i] - $n[$i])) } }
    $script:imNotes += "lyric line brightness on JPEG: largest difference $worst of 255"; if ($worst -gt 3) { throw "a line's brightness differs by $worst" } }
Check 'BOTH ROUTES: a frame''s brightness (the first-frame check) and a picture''s size are the same' {
    if (Skip-ImOn7) { return }
    $p = New-ImScene 1080 1920 9; $f = Join-Path $imT 'b.png'; $p.Save($f); $j = Join-Path $imT 'b.jpg'; $p.Save($j)
    $o = Invoke-ImOld { Get-FrameBrightness $f }; $n = Invoke-ImRaw { Get-FrameBrightness $f }; Equal $n $o
    $oj = Invoke-ImOld { Get-FrameBrightness $j }; $nj = Invoke-ImRaw { Get-FrameBrightness $j }; $script:imNotes += "first-frame brightness on a JPEG: $oj (System.Drawing) and $nj (ffmpeg)"; if ([Math]::Abs($oj - $nj) -gt 0.5) { throw "the brightness of a JPEG frame: $oj and $nj" }
    foreach ($x in $f, $j) { Equal ((Invoke-ImRaw { Get-ClipImageSize $x }) -join 'x') ((Invoke-ImOld { Get-ClipImageSize $x }) -join 'x') } }
Check 'BOTH ROUTES: the headline crop read again by the text reader is the same picture' {
    if (Skip-ImOn7) { return }
    $p = New-ImScene 1080 1920 10; $f = Join-Path $imT 'h.png'; $p.Save($f); $lines = @([pscustomobject]@{ Text = 'BIG'; Y = 600.0; H = 90.0 }, [pscustomobject]@{ Text = 'TODAY'; Y = 700.0; H = 90.0 })
    $got = @{}
    foreach ($route in 'old', 'raw') { $n = 0
        & { function Read-ClipFrameText([string]$path) { $script:imN++; Copy-Item -LiteralPath $path (Join-Path $imT "crop-$route-$($script:imN).png") -Force; return @() }
            $script:imN = 0; if ($route -eq 'raw') { Invoke-ImRaw { [void](Get-HeadlineReadBack 'big words today' $lines $f) } } else { Invoke-ImOld { [void](Get-HeadlineReadBack 'big words today' $lines $f) } } } }
    foreach ($k in 1, 2) { $a = Join-Path $imT "crop-old-$k.png"; $b = Join-Path $imT "crop-raw-$k.png"; if (-not (Test-Path $a) -or -not (Test-Path $b)) { throw "crop $k was not made by both" }
        $c = [ClipStudio.Pixels]::Compare((Read-ImGdi $a), [ClipStudio.Pixels]::Read($b)); Equal "$($c[0]) $($c[1])" '0 0' } }
Check 'BOTH ROUTES: a cover trimmed to what Edge drew, and the emoji cut from one strip, are the same pictures' {
    if (Skip-ImOn7) { return }
    $shotP = New-Object ClipStudio.Pixels 1080, 1000; $rnd = New-Object Random 11; for ($y = 170; $y -lt 410; $y++) { for ($x = 131; $x -lt 951; $x++) { $q = ($y * 1080 + $x) * 4; $shotP.Bgra[$q] = 255; $shotP.Bgra[$q + 1] = [byte]$rnd.Next(0, 256); $shotP.Bgra[$q + 2] = 40; $shotP.Bgra[$q + 3] = [byte]$(if ($x -lt 140 -or $y -lt 176) { 5 + ($x % 7) } else { 255 - ($y % 50) }) } }
    $fake = Join-Path $imT 'edge.png'; $shotP.Save($fake); $br = Get-BrandDefaults; $br.template = 'classic'; $out = @{}
    foreach ($route in 'old', 'raw') { $od = Join-Path $imT "cover-$route"
        $r = & { function Get-EdgePath { 'edge' }; function Invoke-EdgeShot([string]$HtmlPath, [string]$PngPath) { Copy-Item -LiteralPath $fake $PngPath -Force; return $true }
            if ($route -eq 'raw') { Invoke-ImRaw { New-HookCover 'A headline to trim' 1080 $od $br 1920 -NoRecord } } else { Invoke-ImOld { New-HookCover 'A headline to trim' 1080 $od $br 1920 -NoRecord } } }
        if (-not $r) { throw "no cover by the $route route" }; $out[$route] = $r }
    Equal "$($out.raw.Width)x$($out.raw.Height)" "$($out.old.Width)x$($out.old.Height)"
    $c = [ClipStudio.Pixels]::Compare((Read-ImGdi $out.old.Path), [ClipStudio.Pixels]::Read($out.raw.Path)); Equal "$($c[0]) $($c[1])" '0 0'
    $strip = New-ImScene 288 96 12; for ($q = 3; $q -lt $strip.Bgra.Length; $q += 4) { $strip.Bgra[$q] = [byte]((($q - 3) / 4) % 251) }; $sf = Join-Path $imT 'strip.png'; $strip.Save($sf)
    $had = $script:EmojiDir
    try { foreach ($route in 'old', 'raw') { $script:EmojiDir = Join-Path $imT "emoji-$route"
            & { function Get-EdgePath { 'edge' }; function Invoke-EdgeShot([string]$HtmlPath, [string]$PngPath) { Copy-Item -LiteralPath $sf $PngPath -Force; return $true }
                if ($route -eq 'raw') { Invoke-ImRaw { Initialize-EmojiImages "go $([char]0xD83D)$([char]0xDE00) $([char]0xD83D)$([char]0xDD25) $([char]0x2764)" } } else { Invoke-ImOld { Initialize-EmojiImages "go $([char]0xD83D)$([char]0xDE00) $([char]0xD83D)$([char]0xDD25) $([char]0x2764)" } } } } }
    finally { $script:EmojiDir = $had }
    $o = @(Get-ChildItem (Join-Path $imT 'emoji-old') -Filter *.png | Sort-Object Name); $n = @(Get-ChildItem (Join-Path $imT 'emoji-raw') -Filter *.png | Sort-Object Name)
    if ($o.Count -lt 2) { throw "only $($o.Count) emoji were cut" }; Equal (($n | ForEach-Object { $_.Name }) -join ',') (($o | ForEach-Object { $_.Name }) -join ',')
    for ($i = 0; $i -lt $o.Count; $i++) { $c = [ClipStudio.Pixels]::Compare((Read-ImGdi $o[$i].FullName), [ClipStudio.Pixels]::Read($n[$i].FullName)); Equal "$($c[0]) $($c[1])" '0 0' } }
Check 'BOTH ROUTES: the song''s rounded cover tile is the same inside; on the curve of its corners the see-through edge is within 100 of 255' {
    if (Skip-ImOn7) { return }
    $worstA = 0; $worstC = 0; $inside = 0
    foreach ($case in @(@(86, 14), @(172, 28), @(60, 3), @(40, 0))) { $sz = $case[0]; $rd = $case[1]
        $src = New-ImScene $sz $sz (20 + $sz); $raw = Join-Path $imT "tile-$sz.png"; $src.Save($raw); $a = Join-Path $imT "tile-$sz-old.png"; $b = Join-Path $imT "tile-$sz-raw.png"
        Invoke-ImOld { Save-SongArtTile $raw $sz $rd $a }; Invoke-ImRaw { Save-SongArtTile $raw $sz $rd $b }
        $o = Read-ImGdi $a; $n = [ClipStudio.Pixels]::Read($b); $r = [Math]::Max(1, $rd) + 2
        for ($y = 0; $y -lt $sz; $y++) { for ($x = 0; $x -lt $sz; $x++) { $q = ($y * $sz + $x) * 4
            $corner = (($x -lt $r -or $x -ge $sz - $r) -and ($y -lt $r -or $y -ge $sz - $r)); $edge = ($x -eq 0 -or $y -eq 0 -or $x -eq $sz - 1 -or $y -eq $sz - 1)
            $da = [Math]::Abs($o.Bgra[$q + 3] - $n.Bgra[$q + 3]); $dc = 0; if ($o.Bgra[$q + 3] -gt 0 -and $n.Bgra[$q + 3] -gt 0) { for ($k = 0; $k -lt 3; $k++) { $dc = [Math]::Max($dc, [Math]::Abs($o.Bgra[$q + $k] - $n.Bgra[$q + $k])) } }
            if (-not $corner -and -not $edge) { if ($da -or $dc) { throw "tile $sz differs inside at $x,$y" }; $inside++ }
            else { $worstA = [Math]::Max($worstA, $da); $worstC = [Math]::Max($worstC, $dc) } } } }
    $script:imNotes += "rounded tile: $inside inside pixels equal; on the edges and corners the alpha differs by up to $worstA and the colour of a part-covered pixel by up to $worstC"
    if ($worstA -gt 100) { throw "the corner's see-through edge differs by $worstA" } }
foreach ($nt in $script:imNotes) { Write-Output "  measured: $nt" }
Remove-Item -LiteralPath $imT -Recurse -Force -ErrorAction SilentlyContinue
