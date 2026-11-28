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
    Initialize-ClipPixels; if (-not [ClipStudio.Pixels]::Ffmpeg) { throw 'no ffmpeg was given to the picture code' } }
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
foreach ($nt in $script:imNotes) { Write-Output "  measured: $nt" }
Remove-Item -LiteralPath $imT -Recurse -Force -ErrorAction SilentlyContinue
