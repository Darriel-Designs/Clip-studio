# The picture of a Reactions clip: the faces fill the frame, and the picture goes to whoever talks.
#
# A reaction is two things: the people, and what they are reacting to. The camera-on-top layout gave the people a
# strip at the top and filled the rest with a screenshot of the music player. Here it is the other way round:
#   two people   two close-ups stacked, each cut from the recording around where that person sits, joined by a soft
#                seam. The designed player bar (Reaction-Layers.ps1) lies over the seam and names the song, so the
#                music app itself is never in the picture. Words go between the faces, under the upper chin.
#   one person   one close-up with a slow push in, over a soft copy of itself that fills the rest of the frame.
# Where the people sit comes from the understanding (people.seats). Where the camera picture ends is measured on
# frames of the clip: a straight edge that runs the height (or width) of the picture and stays put. No side of the
# recording is ever assumed.
# A close-up is never blown up past 1.25 times the recording's own pixels. A camera too small for that falls back
# to the camera-on-top layout, and the log says why.
# Who is talking is NOT in the understanding yet. What is done without it, truthfully: while one of the creator's
# own caption lines is up, the mouth area of each face is measured for movement; when one mouth clearly moves and the
# other does not, that person's close-up cuts to a tighter crop for the line. When it cannot be told, nothing is
# guessed: both faces simply stay on screen, as they do all the time anyway.
# "reactionPicture": "camera" in settings.json keeps the old camera-on-top layout.
# Dot-source after Common.ps1 and Reaction-Layers.ps1. ASCII-only source.

$script:PicInv = [Globalization.CultureInfo]::InvariantCulture
$script:PicMaxUpscale = 1.25      # a close-up is never blown up past this
$script:PicPunch = 1.12           # how much tighter the punch-in is than the wide shot of the same person

if (-not ('ClipStudio.PictureMath' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
namespace ClipStudio { public static class PictureMath {
  // raw: n grey pictures, each w by h, one after another. For every place between two columns (x and x+1): the
  // smallest share, over the pictures, of rows where the brightness steps there (by 10 or more, and at least twice
  // the change just beside it). A window edge steps on nearly every row of every picture; things in a room do not.
  public static double[] ColumnSeams(byte[] raw, int w, int h, int n) {
    double[] o = new double[w]; if (n < 1 || w < 6) return o;
    for (int x = 2; x < w - 3; x++) {
      double least = 1.0;
      for (int f = 0; f < n; f++) {
        int hit = 0; int b = f * w * h;
        for (int y = 0; y < h; y++) { int p = b + y * w + x; int d = Math.Abs(raw[p] - raw[p + 1]); if (d >= 10 && d >= 2 * Math.Abs(raw[p - 1] - raw[p]) && d >= 2 * Math.Abs(raw[p + 1] - raw[p + 2])) hit++; }
        double s = hit / (double)h; if (s < least) least = s;
      }
      o[x] = least;
    }
    return o;
  }
  public static double[] RowSeams(byte[] raw, int w, int h, int n) {
    double[] o = new double[h]; if (n < 1 || h < 6) return o;
    for (int y = 2; y < h - 3; y++) {
      double least = 1.0;
      for (int f = 0; f < n; f++) {
        int hit = 0; int b = f * w * h;
        for (int x = 0; x < w; x++) { int p = b + y * w + x; int d = Math.Abs(raw[p] - raw[p + w]); if (d >= 10 && d >= 2 * Math.Abs(raw[p - w] - raw[p]) && d >= 2 * Math.Abs(raw[p + w] - raw[p + 2 * w])) hit++; }
        double s = hit / (double)w; if (s < least) least = s;
      }
      o[y] = least;
    }
    return o;
  }
  // raw: small grey pictures of one face (w by h), ten a second. For each picture after the first, how much changed
  // since the one before: [0] in the upper half (eyes, forehead: the head moving), [1] around the mouth.
  public static double[][] Movement(byte[] raw, int w, int h) {
    int n = raw.Length / (w * h); double[][] o = new double[2][]; int m = Math.Max(0, n - 1); o[0] = new double[m]; o[1] = new double[m];
    int my0 = h * 5 / 8, mx0 = w / 4, mx1 = w * 3 / 4;
    for (int f = 1; f < n; f++) {
      int a = (f - 1) * w * h, b = f * w * h; double up = 0, lo = 0; int cu = 0, cl = 0;
      for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int d = Math.Abs(raw[b + y * w + x] - raw[a + y * w + x]);
        if (y < h / 2) { up += d; cu++; } else if (y >= my0 && x >= mx0 && x < mx1) { lo += d; cl++; }
      }
      o[0][f - 1] = cu > 0 ? up / cu : 0; o[1][f - 1] = cl > 0 ? lo / cl : 0;
    }
    return o;
  }
  // The cover art of a music player: a square picture that sits just above the player's title line, centred on it.
  // path: a frame of the recording. (px, py, pw, ph): where the title and the clock were read. Looks above that
  // box, within reach sideways, for the block that stands out from the window around it, and returns x, y, w, h,
  // or null when there is no such block or it is not nearly square.
  public static int[] ArtBox(string path, int px, int py, int pw, int ph) {
    using (Bitmap bmp = new Bitmap(path)) {
      int W = bmp.Width, H = bmp.Height; if (py < 40) return null;
      BitmapData d = bmp.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
      try {
        int cx = px + pw / 2; int reach = (int)(H * 0.45); int x0 = Math.Max(0, cx - reach), x1 = Math.Min(W, cx + reach); int ww = x1 - x0; if (ww < 80) return null;
        byte[] g = new byte[ww * py]; byte[] row = new byte[d.Stride];
        for (int y = 0; y < py; y++) { Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), row, 0, d.Stride); for (int x = 0; x < ww; x++) { int p = (x0 + x) * 3; g[y * ww + x] = (byte)((row[p] * 114 + row[p + 1] * 587 + row[p + 2] * 299) / 1000); } }
        // what stands out: where the picture is busy. A player's own window is plain or a smooth fade; a cover is a picture.
        bool[] m = new bool[ww * py];
        for (int y = 1; y < py - 1; y++) {
          for (int x = 1; x < ww - 1; x++) { int gr = Math.Abs(g[y * ww + x + 1] - g[y * ww + x - 1]) + Math.Abs(g[(y + 1) * ww + x] - g[(y - 1) * ww + x]); m[y * ww + x] = gr > 20; }
        }
        // rows: the longest run of rows, ending within a short way above the title, where a good part of the row stands out
        int near = py - (int)(H * 0.22); int bestA = -1, bestB = -1, st = -1;
        for (int y = 0; y <= py; y++) {
          bool on = false; if (y < py) { int c = 0; for (int x = 0; x < ww; x++) if (m[y * ww + x]) c++; on = c > ww * 0.07; }
          if (on && st < 0) st = y;
          if (!on && st >= 0) { if (y >= near && y - st > bestB - bestA) { bestA = st; bestB = y; } st = -1; }
        }
        if (bestA < 0 || bestB - bestA < 64) return null;
        // columns: the run through the title's own middle where most of those rows stand out
        int mid = cx - x0; bool[] col = new bool[ww];
        for (int x = 0; x < ww; x++) { int c = 0; for (int y = bestA; y < bestB; y++) if (m[y * ww + x]) c++; col[x] = c > (bestB - bestA) * 0.10; }
        int a = mid, b = mid; int gap = 0;
        while (a > 0) { if (col[a - 1]) { a--; gap = 0; } else if (gap < 12 && a > 1) { gap++; a--; } else break; } a += gap; gap = 0;
        while (b < ww - 1) { if (col[b + 1]) { b++; gap = 0; } else if (gap < 12 && b < ww - 2) { gap++; b++; } else break; } b -= gap;
        // rows again, now only across the block: its darker top and bottom rows count when a tenth of them stands out
        int ra = bestA, rb = bestB; gap = 0;
        while (ra > 1) { int c = 0; for (int x = a; x <= b; x++) if (m[(ra - 1) * ww + x]) c++; if (c > (b - a + 1) * 0.05) { ra--; gap = 0; } else if (gap < 6) { gap++; ra--; } else break; } ra += gap; gap = 0;
        while (rb < py - 1) { int c = 0; for (int x = a; x <= b; x++) if (m[rb * ww + x]) c++; if (c > (b - a + 1) * 0.05) { rb++; gap = 0; } else if (gap < 6) { gap++; rb++; } else break; } rb -= gap;
        bestA = ra; bestB = rb;
        int bw = b - a + 1, bh = bestB - bestA; if (bw < 64 || bh < 64) return null;
        double ratio = bw / (double)bh; if (ratio < 0.75 || ratio > 1.34) return null;
        // a cover is square: the shorter side (dark rows or columns at its edge did not stand out) is brought to the longer, about its own middle
        if (bh < bw) { int c = (bestA + bestB) / 2; bestA = Math.Max(0, Math.Min(py - 2 - bw, c - bw / 2)); bh = bw; }
        else if (bw < bh) { int c = (a + b) / 2; a = Math.Max(0, Math.Min(ww - bh, c - bh / 2)); bw = bh; }
        return new int[] { x0 + a, bestA, bw, bh };
      } finally { bmp.UnlockBits(d); }
    }
  }
  // How different two frames are inside a box (0 to 255): a cover stays still, a video does not.
  public static double BoxChange(string pathA, string pathB, int x, int y, int w, int h) {
    using (Bitmap A = new Bitmap(pathA)) using (Bitmap B = new Bitmap(pathB)) {
      if (A.Width != B.Width || A.Height != B.Height) return 255; double s = 0; int c = 0;
      for (int yy = y; yy < Math.Min(A.Height, y + h); yy += 4) for (int xx = x; xx < Math.Min(A.Width, x + w); xx += 4) { Color p = A.GetPixel(xx, yy), q = B.GetPixel(xx, yy); s += Math.Abs(p.R - q.R) + Math.Abs(p.G - q.G) + Math.Abs(p.B - q.B); c += 3; }
      return c > 0 ? s / c : 255;
    }
  }
} }
'@
}

function Get-PicEven([double]$x) { return [int]([Math]::Floor($x / 2) * 2) }

# Which picture a Reactions clip gets: 'faces' (the default) or 'camera' (the old camera-on-top layout).
function Get-ReactionPictureChoice {
    $v = ''; try { if ($script:SettingsFile -and (Test-Path -LiteralPath $script:SettingsFile)) { $v = [string](Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json).reactionPicture } } catch { Add-SilentError $_ }
    if ($v.Trim() -match '^(camera|classic|old)') { return 'camera' }
    return 'faces'
}

# Who is on top when two close-ups are stacked: the person on the 'left' of the camera (the default) or on the 'right'
# ("reactionTop" in settings.json, chosen in Settings next to the Reactions picture).
function Get-ReactionTopChoice {
    $v = ''; try { if ($script:SettingsFile -and (Test-Path -LiteralPath $script:SettingsFile)) { $v = [string](Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json).reactionTop } } catch { Add-SilentError $_ }
    if ($v.Trim() -match '^r') { return 'right' }
    return 'left'
}
# The seats in the order the picture uses them: the FIRST is the top close-up. Everything measured per seat (movement,
# who is talking, the panels) follows this order, so it is set once, here.
function Get-SeatOrder($seats, [string]$top = 'left') {
    $ss = @($seats | Where-Object { $_ } | Sort-Object X)
    if ($ss.Count -eq 2 -and $top -eq 'right') { return @($ss[1], $ss[0]) }
    return $ss
}

# ---------- where the people sit ----------
# The people on camera as boxes in the pixels of a picture $sw by $sh, left to right, from the understanding.
# A seat seen in under a third of the looks is somebody passing through, and is left out.
function Get-SeatBoxes($u, [int]$sw, [int]$sh) {
    $out = @(); if (-not $u -or -not $u.PSObject.Properties['people'] -or -not $u.people) { return $out }
    foreach ($s in @($u.people.seats | ForEach-Object { $_ } | Where-Object { $_ })) {
        if ($null -ne $s.seenIn -and [double]$s.seenIn -lt 0.3) { continue }
        $w = [double]$s.w * $sw; $h = [double]$s.h * $sh; if ($w -lt 24 -or $h -lt 24) { continue }
        $x = [double]$s.x * $sw; $y = [double]$s.y * $sh
        $out += [pscustomobject]@{ X = $x; Y = $y; W = $w; H = $h; Cx = $x + $w / 2; Cy = $y + $h / 2 }
    }
    return @($out | Sort-Object X)
}

# ---------- where the camera picture ends ----------
# $vSeams / $hSeams: the places (pixels across / down) where a straight edge runs through the whole picture and
# stays put. $avoid: boxes known not to be camera (the player, the lyric lines), as X, Y, W, H in pixels.
# The camera region is the part of the picture around the faces, out to the nearest such edge on each side. With
# no edge on a side, it runs to the frame's own edge, or stops short of a box that is known not to be camera (then
# that side is a guess, and How says so).
function Get-CameraRegion([int]$sw, [int]$sh, $seats, $vSeams = @(), $hSeams = @(), $avoid = @()) {
    $ss = @($seats | Where-Object { $_ }); if (-not $ss) { return $null }
    $fx0 = ($ss | ForEach-Object { $_.X } | Measure-Object -Minimum).Minimum; $fx1 = ($ss | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum
    $fy0 = ($ss | ForEach-Object { $_.Y } | Measure-Object -Minimum).Minimum; $fy1 = ($ss | ForEach-Object { $_.Y + $_.H } | Measure-Object -Maximum).Maximum
    $fw = ($ss | ForEach-Object { $_.W } | Measure-Object -Average).Average; $fh = ($ss | ForEach-Object { $_.H } | Measure-Object -Average).Average
    $x0 = 0.0; $x1 = [double]$sw; $y0 = 0.0; $y1 = [double]$sh; $by = @(); $guess = $false
    $l = @($vSeams | Where-Object { $_ -le $fx0 - 0.15 * $fw } | Sort-Object -Descending | Select-Object -First 1); if ($l.Count) { $x0 = [double]$l[0] + 1; $by += 'an edge on the left' }
    $r = @($vSeams | Where-Object { $_ -ge $fx1 + 0.15 * $fw } | Sort-Object | Select-Object -First 1); if ($r.Count) { $x1 = [double]$r[0]; $by += 'an edge on the right' }
    $t = @($hSeams | Where-Object { $_ -le $fy0 - 0.3 * $fh } | Sort-Object -Descending | Select-Object -First 1); if ($t.Count) { $y0 = [double]$t[0] + 1; $by += 'an edge above' }
    $b = @($hSeams | Where-Object { $_ -ge $fy1 + 0.3 * $fh } | Sort-Object | Select-Object -First 1); if ($b.Count) { $y1 = [double]$b[0]; $by += 'an edge below' }
    foreach ($a in @($avoid | Where-Object { $_ })) {
        if ([double]$a.Y + [double]$a.H -le $y0 -or [double]$a.Y -ge $y1) { continue }
        if ([double]$a.X -ge $fx1 -and [double]$a.X -lt $x1) { $x1 = [double]$a.X; $guess = $true }
        if ([double]$a.X + [double]$a.W -le $fx0 -and [double]$a.X + [double]$a.W -gt $x0) { $x0 = [double]$a.X + [double]$a.W; $guess = $true }
    }
    $x0 = [Math]::Max(0.0, $x0); $y0 = [Math]::Max(0.0, $y0); $x1 = [Math]::Min([double]$sw, $x1); $y1 = [Math]::Min([double]$sh, $y1)
    return [pscustomobject]@{ X = [int][Math]::Ceiling($x0); Y = [int][Math]::Ceiling($y0); W = [int]([Math]::Floor($x1) - [Math]::Ceiling($x0)); H = [int]([Math]::Floor($y1) - [Math]::Ceiling($y0))
                              How = $(if ($guess) { 'guessed' } else { 'measured' })
                              By = $(if ($guess) { 'no straight edge was found on one side, so the camera picture is taken to stop where the player on screen starts' } elseif ($by) { "the camera picture ends at $($by -join ', ') found in frames of the clip" } else { 'no edge was found, so the camera fills the whole picture' }) }
}
# The seams as pixel positions, from the scores PictureMath gives: a place counts when the step shows on at least
# $share of the rows in every picture looked at. Neighbours are merged to the strongest. $scale: how many real
# pixels one scored column (or row) is.
function ConvertTo-SeamList([double[]]$scores, [double]$scale = 1.0, [double]$share = 0.6) {
    $out = @(); $i = 0
    while ($i -lt $scores.Length) {
        if ($scores[$i] -ge $share) { $best = $i; $j = $i; while ($j -lt $scores.Length -and $j - $i -lt 6 -and $scores[$j] -ge $share) { if ($scores[$j] -gt $scores[$best]) { $best = $j }; $j++ }; $out += [int][Math]::Round(($best + 1) * $scale); $i = $j } else { $i++ }
    }
    return $out
}

# ---------- one look at the clip: the camera's edges, and how much each mouth moves ----------
# One pass of ffmpeg over the clip. Returns V and H (the seams, in pixels), and Motion: for each seat, Fps and two
# lists, Upper and Mouth (how much the upper face and the mouth area changed from one tenth of a second to the next).
function Measure-ReactionPicture([string]$clipFile, [int]$sw, [int]$sh, [double]$dur, $seats) {
    $res = [pscustomobject]@{ V = @(); H = @(); Motion = @(); Note = '' }
    $ff = Get-ClipFfmpeg; if (-not $ff -or $dur -le 0.5) { $res.Note = 'the clip could not be looked at'; return $res }
    $dir = Join-Path $env:TEMP ('clip-picture-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dir | Out-Null
    try {
        $f = { param([double]$v) $v.ToString('0.###', $script:PicInv) }
        $step = [Math]::Max(0.5, $dur / 5.0); $aw = $sw; $ah = Get-PicEven ([Math]::Max(16, $sh / 8.0)); $bw = Get-PicEven ([Math]::Max(16, $sw / 8.0)); $bh = $sh
        $ss = @($seats | Where-Object { $_ }); $n = 2 + $ss.Count
        $g = "[0:v]split=$n[pa][pb]$((0..([Math]::Max(0, $ss.Count - 1)) | Where-Object { $ss.Count } | ForEach-Object { "[pm$_]" }) -join '');"
        $g += "[pa]fps=1/$(& $f $step),scale=$($aw):$($ah):flags=area,format=gray[va];[pb]fps=1/$(& $f $step),scale=$($bw):$($bh):flags=area,format=gray[vb]"
        $maps = @('-map', '[va]', '-f', 'rawvideo', (Join-Path $dir 'a.raw'), '-map', '[vb]', '-f', 'rawvideo', (Join-Path $dir 'b.raw'))
        for ($i = 0; $i -lt $ss.Count; $i++) {
            $s = $ss[$i]; $cx = Get-PicEven ([Math]::Max(0, $s.X - 0.10 * $s.W)); $cy = Get-PicEven ([Math]::Max(0, $s.Y - 0.05 * $s.H))
            $cw = Get-PicEven ([Math]::Min($sw - $cx, $s.W * 1.2)); $ch = Get-PicEven ([Math]::Min($sh - $cy, $s.H * 1.2))
            $g += ";[pm$i]fps=10,crop=$($cw):$($ch):$($cx):$($cy),scale=24:32:flags=area,format=gray[vm$i]"
            $maps += @('-map', "[vm$i]", '-f', 'rawvideo', (Join-Path $dir "m$i.raw"))
        }
        $r = Invoke-ClipFfmpeg $ff (@('-hide_banner', '-loglevel', 'error', '-y', '-i', $clipFile, '-an', '-filter_complex', $g) + $maps) 'BelowNormal'
        if ($r.ExitCode -ne 0) { $res.Note = "the clip could not be looked at ($(([string]$r.Error).Trim()))"; return $res }
        $a = [IO.File]::ReadAllBytes((Join-Path $dir 'a.raw')); $na = [int]($a.Length / ($aw * $ah))
        if ($na -ge 1) { $res.V = @(ConvertTo-SeamList ([ClipStudio.PictureMath]::ColumnSeams($a, $aw, $ah, $na)) 1.0) }
        $b = [IO.File]::ReadAllBytes((Join-Path $dir 'b.raw')); $nb = [int]($b.Length / ($bw * $bh))
        if ($nb -ge 1) { $res.H = @(ConvertTo-SeamList ([ClipStudio.PictureMath]::RowSeams($b, $bw, $bh, $nb)) 1.0) }
        $mo = @()
        for ($i = 0; $i -lt $ss.Count; $i++) { $m = [ClipStudio.PictureMath]::Movement([IO.File]::ReadAllBytes((Join-Path $dir "m$i.raw")), 24, 32); $mo += [pscustomobject]@{ Fps = 10.0; Upper = $m[0]; Mouth = $m[1] } }
        $res.Motion = @($mo)
    } catch { Add-SilentError $_; $res.Note = "the clip could not be looked at ($($_.Exception.Message))" }
    finally { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
    return $res
}

# ---------- the layout ----------
# The piece of the recording one close-up shows at scale $s (output pixels per recording pixel): as wide and tall
# as the panel needs, with the face's middle put $faceX across and $faceY down the panel, pushed back inside the
# camera region where it would stick out. Returns X, Y, W, H in recording pixels (floating; the caller rounds).
function Get-PanelCrop($seat, $region, [double]$panelW, [double]$panelH, [double]$faceX, [double]$faceY, [double]$s) {
    $w = $panelW / $s; $h = $panelH / $s
    $x = [double]$seat.Cx - $faceX / $s; $y = [double]$seat.Cy - $faceY / $s
    $x = [Math]::Max([double]$region.X, [Math]::Min([double]$region.X + [double]$region.W - $w, $x)); $y = [Math]::Max([double]$region.Y, [Math]::Min([double]$region.Y + [double]$region.H - $h, $y))
    return [pscustomobject]@{ X = $x; Y = $y; W = $w; H = $h }
}
# Everything about where things go in a Reactions picture $W by $H made from a recording $sw by $sh.
# Returns Ok and Why; when Ok: People (1 or 2), Panels (each: Seat, OutX, OutY, OutW, OutH, Wide and Tight (the piece
# of the recording shown in the wide shot and in the punch-in), SBase and SMax (the two scales), Zoom (SMax / SBase),
# Face (where the face lands in the finished picture at the tightest crop)), Seam and Feather (two people), Fill (one
# person: the frame under the close-up is a soft copy of it), BarY (the top of the player bar's title row),
# LyricsAbove, WordsBottom (the line the captions stand on), Slot (Top, Bottom: where a headline may go without
# touching a face or the bar).
function Get-FaceLayout([int]$W, [int]$H, [int]$sw, [int]$sh, $seats, $region) {
    $bad = { param([string]$why) [pscustomobject]@{ Ok = $false; Why = $why } }
    $ss = @($seats | Where-Object { $_ }); if (-not $ss) { return (& $bad 'the understanding has nobody on camera') }
    if ($ss.Count -gt 2) { return (& $bad "the understanding has $($ss.Count) people on camera, and the faces picture is made for one or two") }
    if ($H -le $W * 1.5) { return (& $bad 'the faces picture is made for tall clips (9:16)') }
    if (-not $region -or $region.W -lt 64 -or $region.H -lt 64) { return (& $bad 'the camera picture could not be found in the recording') }
    $k = $H / 1920.0; $q = { param([double]$v) [double]($v * $k) }
    $max = [double]$script:PicMaxUpscale
    if ($ss.Count -eq 2) {
        $seam = & $q 944; $fe = Get-PicEven (& $q 40); $topChin = & $q 548; $botTop = & $q 1026; $faceMax = & $q 420; $barY = [int](& $q 864)
        $outs = @(@{ Y = 0.0; H = (Get-PicEven ($seam + $fe / 2)) }, @{ Y = [double](Get-PicEven ($seam - $fe / 2)); H = 0.0 }); $outs[1].H = $H - $outs[1].Y
        $panels = @()
        for ($i = 0; $i -lt 2; $i++) {
            $seat = $ss[$i]; $pw = [double]$W; $ph = [double]$outs[$i].H
            $sMax = [Math]::Min($max, $faceMax / [double]$seat.H); $need = [Math]::Max($pw / [double]$region.W, $ph / [double]$region.H)
            $sBase = [Math]::Max($need, $sMax / [double]$script:PicPunch); if ($sBase -gt $sMax) { $sMax = $sBase }
            if ($sMax -gt $max * 1.02) { return (& $bad ("the camera picture is too small: a close-up would have to be blown up {0:N2} times, and {1:N2} is the most" -f $sMax, $max)) }
            $faceOut = [double]$seat.H * $sMax
            $fy = if ($i -eq 0) { $topChin - $faceOut / 2 } else { $botTop + $faceOut / 2 - $outs[1].Y }
            $wide = Get-PanelCrop $seat $region $pw $ph ($pw / 2) $fy $sBase
            $tight = Get-PanelCrop $seat $wide $pw $ph ($pw / 2) $fy $sMax
            $fcx = ([double]$seat.Cx - $tight.X) * $sMax; $fcy = ([double]$seat.Cy - $tight.Y) * $sMax + $outs[$i].Y
            $panels += [pscustomobject]@{ Seat = $seat; OutX = 0; OutY = [int]$outs[$i].Y; OutW = [int]$pw; OutH = [int]$ph; Wide = $wide; Tight = $tight; SBase = $sBase; SMax = $sMax; Zoom = $sMax / $sBase
                                          Face = [pscustomobject]@{ X = $fcx - [double]$seat.W * $sMax / 2; Y = $fcy - $faceOut / 2; W = [double]$seat.W * $sMax; H = $faceOut } }
        }
        $slotTop = [int]([Math]::Max($topChin, $panels[0].Face.Y + $panels[0].Face.H) + (& $q 40)); $slotBottom = $barY - [int](& $q 14)
        return [pscustomobject]@{ Ok = $true; Why = ''; People = 2; Panels = $panels; Seam = [int]$seam; Feather = $fe; Fill = $false; BarY = $barY; LyricsAbove = $true; WordsBottom = $slotBottom
                                  Slot = [pscustomobject]@{ Top = $slotTop; Bottom = $slotBottom } }
    }
    # one person: one close-up from the top of the frame, as tall as the camera gives at that scale
    $seat = $ss[0]; $faceMax = & $q 560; $pw = [double]$W
    $sMax = [Math]::Min($max, $faceMax / [double]$seat.H); $sBase = [Math]::Max($pw / [double]$region.W, $sMax / 1.06); if ($sBase -gt $sMax) { $sMax = $sBase }
    if ($sMax -gt $max * 1.02) { return (& $bad ("the camera picture is too small: a close-up would have to be blown up {0:N2} times, and {1:N2} is the most" -f $sMax, $max)) }
    $ph = [double](Get-PicEven ([Math]::Min([double]$H, [double]$region.H * $sBase)))
    if ($ph -lt $H * 0.5) { return (& $bad 'the camera picture is too small to fill half the frame without blowing it up') }
    $faceOut = [double]$seat.H * $sMax; $chin = [Math]::Min($ph * 0.70, (& $q 900)); $fy = [Math]::Max((& $q 250) + $faceOut / 2, $chin - $faceOut / 2)
    $wide = Get-PanelCrop $seat $region $pw $ph ($pw / 2) $fy $sBase; $tight = Get-PanelCrop $seat $wide $pw $ph ($pw / 2) $fy $sMax
    $fcx = ([double]$seat.Cx - $tight.X) * $sMax; $fcy = ([double]$seat.Cy - $tight.Y) * $sMax
    $panel = [pscustomobject]@{ Seat = $seat; OutX = 0; OutY = 0; OutW = [int]$pw; OutH = [int]$ph; Wide = $wide; Tight = $tight; SBase = $sBase; SMax = $sMax; Zoom = $sMax / $sBase
                                Face = [pscustomobject]@{ X = $fcx - [double]$seat.W * $sMax / 2; Y = $fcy - $faceOut / 2; W = [double]$seat.W * $sMax; H = $faceOut } }
    $bar = Get-SongBarBox $W $H $true
    return [pscustomobject]@{ Ok = $true; Why = ''; People = 1; Panels = @($panel); Seam = 0; Feather = Get-PicEven (& $q 60); Fill = ($ph -lt $H); BarY = -1; LyricsAbove = $false; WordsBottom = -1
                              Slot = [pscustomobject]@{ Top = [int]($panel.Face.Y + $faceOut + (& $q 18)); Bottom = [int]($bar.Y - (& $q 14)) } }
}

# ---------- who the picture goes to ----------
# $cues: the creator's own caption lines (Start, End in clip seconds). $motion: per seat, Fps, Upper and Mouth
# (Measure-ReactionPicture). Each line is judged on its own. A line goes to a seat only when that mouth moved
# clearly (at least $floor), at least $ratio times as much as the other mouth, and not just because the whole head
# moved. Anything else is left untold. Returns Turns (A, B, Seat), Told and Breaths (how many lines were judged).
function Get-SpeakerTurns($cues, $motion, [double]$ratio = 1.8, [double]$floor = 6.0) {
    $res = [pscustomobject]@{ Turns = @(); Told = 0; Breaths = 0 }
    $mo = @($motion | Where-Object { $_ }); $cs = @($cues | Where-Object { $_ } | Sort-Object { [double]$_.Start })
    if ($mo.Count -lt 2 -or -not $cs) { return $res }
    $breaths = @(); foreach ($c in $cs) { $breaths += [pscustomobject]@{ A = [double]$c.Start; B = [double]$c.End } }
    $mean = { param($list, [double]$fps, [double]$a, [double]$b) $i0 = [int][Math]::Max(0, [Math]::Floor($a * $fps)); $i1 = [int][Math]::Min($list.Length, [Math]::Ceiling($b * $fps)); if ($i1 -le $i0) { return 0.0 }; $s = 0.0; for ($i = $i0; $i -lt $i1; $i++) { $s += $list[$i] }; $s / ($i1 - $i0) }
    $turns = @()
    foreach ($br in $breaths) {
        if ($br.B - $br.A -lt 0.5) { continue }
        $res.Breaths++
        $e = @(); $up = @(); foreach ($m in $mo) { $e += (& $mean $m.Mouth ([double]$m.Fps) $br.A $br.B); $up += (& $mean $m.Upper ([double]$m.Fps) $br.A $br.B) }
        $best = 0; for ($i = 1; $i -lt $e.Count; $i++) { if ($e[$i] -gt $e[$best]) { $best = $i } }
        $other = 0.0; for ($i = 0; $i -lt $e.Count; $i++) { if ($i -ne $best -and $e[$i] -gt $other) { $other = $e[$i] } }
        if ($e[$best] -ge $floor -and $e[$best] -ge $ratio * $other -and $e[$best] -ge 0.8 * $up[$best]) { $res.Told++; $turns += [pscustomobject]@{ A = $br.A; B = $br.B; Seat = $best } }
    }
    # one person's lines close together are one shot; a punch-in lasts long enough to be read as a shot
    $merged = @(); foreach ($t in $turns) { if ($merged.Count -and $merged[-1].Seat -eq $t.Seat -and $t.A - $merged[-1].B -lt 1.5) { $merged[-1].B = $t.B } else { $merged += [pscustomobject]@{ A = $t.A; B = $t.B; Seat = $t.Seat } } }
    for ($i = 0; $i -lt $merged.Count; $i++) {
        $t = $merged[$i]; $t.A = [Math]::Max(0.0, $t.A - 0.15); $t.B = $t.B + 0.25
        if ($t.B - $t.A -lt 1.2) { $t.B = $t.A + 1.2 }
        if ($i + 1 -lt $merged.Count -and $t.B -gt $merged[$i + 1].A - 0.15) { $t.B = [Math]::Max($t.A + 0.5, $merged[$i + 1].A - 0.15) }
    }
    $res.Turns = @($merged)
    return $res
}

# The shots of each close-up over a clip $length seconds long. While nobody is known to be talking, a shot is a
# slow push in (about 1.2 percent a second, never past half way to the punch-in), cut again every 8 to 14 seconds,
# on the start of a sung line when there is one near. While a person is known to be talking, their close-up is the
# tight crop. Returns one list per panel of A, B, Z0, Z1 (the zoom at the two ends of the shot; 1 = the wide shot).
# $joins: moments where a stretch was cut out of the clip (the second the next piece starts). A shot always starts
# there, so the picture changes with the join; a cut of the usual kind that falls within 3 seconds of one gives way to it.
function Get-PictureShots([double]$length, $panels, $turns = @(), $cutPoints = @(), $joins = @()) {
    $ps = @($panels | Where-Object { $_ }); $out = @()
    $marks = @(0.0); $cands = @($cutPoints | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ } | Sort-Object)
    while ($length - $marks[-1] -gt 14.0) {
        $last = $marks[-1]; $c = @($cands | Where-Object { $_ -ge $last + 8.0 -and $_ -le $last + 14.0 } | Select-Object -First 1)
        $marks += $(if ($c.Count) { $c[0] } else { $last + 11.0 })
    }
    $must = @($joins | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ } | Where-Object { $_ -gt 0.5 -and $_ -lt $length - 0.5 } | Sort-Object -Unique)
    if ($must) { $marks = @(@($marks | Where-Object { $mk = $_; $mk -eq 0.0 -or -not @($must | Where-Object { [Math]::Abs($_ - $mk) -lt 3.0 }).Count }) + $must | Sort-Object -Unique) }
    $marks += $length
    for ($p = 0; $p -lt $ps.Count; $p++) {
        $zoom = [double]$ps[$p].Zoom; $push = 1.0 + ($zoom - 1.0) * 0.5; $shots = @()
        $mine = @($turns | Where-Object { $_ -and [int]$_.Seat -eq $p } | Sort-Object { [double]$_.A })
        for ($i = 0; $i -lt $marks.Count - 1; $i++) {
            $a = [double]$marks[$i]; $b = [double]$marks[$i + 1]; if ($b - $a -lt 0.05) { continue }
            $z1 = [Math]::Min($push, 1.0 + 0.012 * ($b - $a)); $at = $a
            $zAt = { param([double]$t) 1.0 + ($z1 - 1.0) * ($t - $a) / ($b - $a) }
            foreach ($t in $mine) {
                $ta = [Math]::Max($a, [double]$t.A); $tb = [Math]::Min($b, [double]$t.B); if ($tb - $ta -lt 0.05 -or $zoom -le 1.001) { continue }
                if ($ta - $at -gt 0.05) { $shots += [pscustomobject]@{ A = $at; B = $ta; Z0 = (& $zAt $at); Z1 = (& $zAt $ta) } }
                $shots += [pscustomobject]@{ A = $ta; B = $tb; Z0 = $zoom; Z1 = $zoom }; $at = $tb
            }
            if ($b - $at -gt 0.05) { $shots += [pscustomobject]@{ A = $at; B = $b; Z0 = (& $zAt $at); Z1 = (& $zAt $b) } }
        }
        $out += , @($shots)
    }
    return $out
}
# The zoom of one close-up as text ffmpeg can work out for each frame (t = seconds). $shift is taken off the
# times, for a chain whose clock starts later than the clip's; shots outside $from..$to are left out.
function Get-ZoomExpression($shots, [double]$shift = 0.0, [double]$from = 0.0, [double]$to = 1e9) {
    $f = { param([double]$v) $v.ToString('0.####', $script:PicInv) }; $terms = @()
    foreach ($s in @($shots | Where-Object { $_ })) {
        $a = [Math]::Max($from, [double]$s.A); $b = [Math]::Min($to, [double]$s.B); if ($b - $a -lt 0.02) { continue }
        $len = [double]$s.B - [double]$s.A; $za = [double]$s.Z0 + ([double]$s.Z1 - [double]$s.Z0) * ($a - [double]$s.A) / $len; $zb = [double]$s.Z0 + ([double]$s.Z1 - [double]$s.Z0) * ($b - [double]$s.A) / $len
        $a -= $shift; $b -= $shift
        if ([Math]::Abs($za - 1.0) -lt 0.0005 -and [Math]::Abs($zb - 1.0) -lt 0.0005) { continue }
        if ([Math]::Abs($zb - $za) -lt 0.0005) { $terms += "gte(t,$(& $f $a))*lt(t,$(& $f $b))*$(& $f ($za - 1.0))" }
        else { $terms += "gte(t,$(& $f $a))*lt(t,$(& $f $b))*($(& $f ($za - 1.0))+$(& $f (($zb - $za) / ($b - $a)))*(t-$(& $f $a)))" }
    }
    if (-not $terms) { return '1' }
    return '1+' + ($terms -join '+')
}

# ---------- the filter ----------
# One close-up as filter text: takes the stream labelled $in, gives the stream labelled $out, exactly OutW by OutH.
# The wide piece is cut from the recording once; a zoom scales it up frame by frame and the picture is taken from
# it so that at the tightest it shows exactly the Tight piece.
function Get-PanelChain([string]$in, [string]$out, $panel, [string]$zoomExpr, [string]$x) {
    $f = { param([double]$v) $v.ToString('0.###', $script:PicInv) }
    $pw = [int]$panel.OutW; $ph = [int]$panel.OutH
    $bw = Get-PicEven $panel.Wide.W; $bh = Get-PicEven $panel.Wide.H; $bx = Get-PicEven $panel.Wide.X; $by = Get-PicEven $panel.Wide.Y
    $crop = "crop=$($bw):$($bh):$($bx):$($by)"
    if ($zoomExpr -eq '1' -or [double]$panel.Zoom -le 1.001) { return "[$in]$crop,scale=$($pw):$($ph):flags=lanczos[$out]" }
    $z = [double]$panel.Zoom; $ox = ([double]$panel.Tight.X - [double]$panel.Wide.X) * [double]$panel.SBase * $z / ($z - 1.0); $oy = ([double]$panel.Tight.Y - [double]$panel.Wide.Y) * [double]$panel.SBase * $z / ($z - 1.0)
    return "[$in]$crop,split[pc$x][pz$x];[pc$x]scale=$($pw):$($ph):flags=bilinear[pn$x];" +
           "[pz$x]scale=w='2*trunc($($pw)*($zoomExpr)/2)':h='2*trunc($($ph)*($zoomExpr)/2)':eval=frame:flags=bicubic[ps$x];" +
           "[pn$x][ps$x]overlay=x='-$(& $f $ox)*(w/$pw-1)':y='-$(& $f $oy)*(w/$pw-1)':eof_action=pass[$out]"
}
# The whole picture as filter text: takes the stream labelled $in and ends on the finished picture ($W by $H),
# with no label after it, the way the other layouts of the clip maker do. $zooms: one zoom text per panel
# (Get-ZoomExpression), or nothing for a still picture. $x keeps the labels of one use apart from another's.
function Get-FacesChain([string]$in, [string]$x, $layout, [int]$W, [int]$H, $zooms = @()) {
    $zs = @($zooms); $z0 = if ($zs.Count -ge 1 -and $zs[0]) { [string]$zs[0] } else { '1' }
    $ramp = { param([int]$w, [int]$h, [int]$fe) "color=c=white:s=$($w)x$($h):d=0.04,format=gray,geq=lum='255*clip(($h-Y)/$fe\,0\,1)'" }
    if ([int]$layout.People -eq 2) {
        $z1 = if ($zs.Count -ge 2 -and $zs[1]) { [string]$zs[1] } else { '1' }; $t = $layout.Panels[0]; $b = $layout.Panels[1]
        return "[$in]split[fa$x][fb$x];" + (Get-PanelChain "fa$x" "ft$x" $t $z0 "t$x") + ';' + (Get-PanelChain "fb$x" "fo$x" $b $z1 "b$x") + ';' +
               "[fo$x]pad=$($W):$($H):0:$([int]$b.OutY):black[fp$x];$(& $ramp ([int]$t.OutW) ([int]$t.OutH) ([int]$layout.Feather))[fm$x];[ft$x][fm$x]alphamerge[fq$x];" +
               "[fp$x][fq$x]overlay=0:0:eof_action=pass,setsar=1"
    }
    $p = $layout.Panels[0]
    if (-not $layout.Fill) { return (Get-PanelChain $in "fo$x" $p $z0 "t$x") + ";[fo$x]setsar=1" }
    # one person, and the camera does not reach the bottom of the frame: a soft, darker copy of the close-up fills it
    $bw = Get-PicEven $p.Wide.W; $bh = Get-PicEven $p.Wide.H; $bx = Get-PicEven $p.Wide.X; $by = Get-PicEven $p.Wide.Y; $sw4 = Get-PicEven ($W / 4); $sh4 = Get-PicEven ($H / 4)
    return "[$in]split[fa$x][fb$x];[fb$x]crop=$($bw):$($bh):$($bx):$($by),scale=$($sw4):$($sh4):force_original_aspect_ratio=increase,crop=$($sw4):$($sh4),gblur=sigma=9,eq=brightness=-0.30:saturation=0.85,scale=$($W):$($H):flags=bilinear[fg$x];" +
           (Get-PanelChain "fa$x" "ft$x" $p $z0 "t$x") + ";$(& $ramp ([int]$p.OutW) ([int]$p.OutH) ([int]$layout.Feather))[fm$x];[ft$x][fm$x]alphamerge[fq$x];[fg$x][fq$x]overlay=0:0:eof_action=pass,setsar=1"
}

# ---------- the first frame ----------
# Frame 0 should be a face that can be read, never the back of a head or a hand over a face when a better frame is
# within the first second. The face finder built into Windows is asked about five frames of that second; the clip
# opens on the first one where every seat has a face, when the very first frame does not. Returns the seconds to
# open later by (0 when the first frame is fine, or nothing better was found) and Said for the log.
function Get-OpeningShift([string]$clipFile, $seats, [double]$from = 0.0) {
    $res = [pscustomobject]@{ Shift = 0.0; Said = '' }
    $ss = @($seats | Where-Object { $_ }); if (-not $ss) { return $res }
    $ff = Get-ClipFfmpeg; if (-not $ff -or -not (Get-Command Find-FacesInImage -ErrorAction SilentlyContinue)) { return $res }
    $shot = Join-Path $env:TEMP ('clip-open-' + [Guid]::NewGuid().ToString('N') + '.jpg'); $seen = @()
    try {
        foreach ($t in 0.0, 0.25, 0.5, 0.75, 1.0) {
            Remove-Item $shot -Force -ErrorAction SilentlyContinue
            [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ($from + $t).ToString('0.###', $script:PicInv), '-i', $clipFile, '-frames:v', '1', '-update', '1', '-q:v', '2', $shot) 'Normal')
            if (-not (Test-Path $shot)) { $seen += 0; continue }
            $faces = @(); try { $faces = @(Find-FacesInImage $shot) } catch { Add-SilentError $_; return $res }
            $n = 0; foreach ($s in $ss) { if (@($faces | Where-Object { $cx = $_.X + $_.Width / 2.0; $cy = $_.Y + $_.Height / 2.0; [Math]::Abs($cx - $s.Cx) -le $s.W * 0.8 -and [Math]::Abs($cy - $s.Cy) -le $s.H * 0.8 }).Count) { $n++ } }
            $seen += $n
            if ($t -eq 0.0 -and $n -ge $ss.Count) { $res.Said = 'a face was found at every seat on the very first frame'; return $res }
        }
    } finally { Remove-Item $shot -Force -ErrorAction SilentlyContinue }
    $best = 0; for ($i = 1; $i -lt $seen.Count; $i++) { if ($seen[$i] -gt $seen[$best]) { $best = $i } }
    if ($best -gt 0 -and $seen[$best] -gt $seen[0]) { $res.Shift = 0.25 * $best; $res.Said = "the very first frame shows $($seen[0]) of $($ss.Count) faces, and $($res.Shift.ToString('0.##', $script:PicInv)) s later shows $($seen[$best]), so the clip opens there" }
    else { $res.Said = "the first frame shows $($seen[0]) of $($ss.Count) faces to the face finder, and no frame in the first second shows more" }
    return $res
}

# ---------- the cover art ----------
# The cover of the song, cut from the player on screen (the box the understanding read the title in), as a small
# picture with rounded corners for the player bar. Returns the path of a PNG $size pixels square in $outDir, or
# $null when no cover was found (then the bar keeps its drawn note). Where it was found is kept with the clip.
function Get-SongArtBox([string]$clipFile, $playerBox, [int]$sw, [int]$sh, [double]$dur, [string]$outDir) {
    if (-not $playerBox -or $dur -le 0.5) { return $null }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return $null }
    $a = Join-Path $outDir ('art-a-' + [Guid]::NewGuid().ToString('N') + '.png'); $b = Join-Path $outDir ('art-b-' + [Guid]::NewGuid().ToString('N') + '.png')
    try {
        New-Item -ItemType Directory -Force $outDir | Out-Null
        foreach ($pr in @(@($a, ($dur * 0.2)), @($b, ($dur * 0.8)))) { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([double]$pr[1]).ToString('0.###', $script:PicInv), '-i', $clipFile, '-frames:v', '1', '-update', '1', $pr[0]) 'BelowNormal') }
        if (-not (Test-Path $a) -or -not (Test-Path $b)) { return $null }
        $px = [int]([double]$playerBox.x * $sw); $py = [int]([double]$playerBox.y * $sh); $pw = [int]([double]$playerBox.w * $sw); $ph = [int]([double]$playerBox.h * $sh)
        $box = [ClipStudio.PictureMath]::ArtBox($a, $px, $py, $pw, $ph); if (-not $box) { $box = [ClipStudio.PictureMath]::ArtBox($b, $px, $py, $pw, $ph) }; if (-not $box) { return $null }
        if ([ClipStudio.PictureMath]::BoxChange($a, $b, $box[0], $box[1], $box[2], $box[3]) -gt 6.0) { return $null }      # it moves: a video, not a cover
        return [pscustomobject]@{ x = [Math]::Round($box[0] / [double]$sw, 4); y = [Math]::Round($box[1] / [double]$sh, 4); w = [Math]::Round($box[2] / [double]$sw, 4); h = [Math]::Round($box[3] / [double]$sh, 4); how = 'measured'; by = 'the square picture above the title on the player, still from one end of the clip to the other' }
    } catch { Add-SilentError $_; return $null }
    finally { Remove-Item $a, $b -Force -ErrorAction SilentlyContinue }
}
function New-SongArtTile([string]$clipFile, $artBox, [int]$sw, [int]$sh, [double]$at, [int]$size, [int]$round, [string]$outDir) {
    if (-not $artBox) { return $null }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return $null }
    $raw = Join-Path $outDir ('art-' + [Guid]::NewGuid().ToString('N') + '-raw.png'); $png = Join-Path $outDir ('art-' + [Guid]::NewGuid().ToString('N') + '.png')
    try {
        New-Item -ItemType Directory -Force $outDir | Out-Null
        $w = [int]([double]$artBox.w * $sw); $h = [int]([double]$artBox.h * $sh); $side = Get-PicEven ([Math]::Min($w, $h) * 0.97); $x = [int]([double]$artBox.x * $sw + ($w - $side) / 2); $y = [int]([double]$artBox.y * $sh + ($h - $side) / 2)
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $at.ToString('0.###', $script:PicInv), '-i', $clipFile, '-frames:v', '1', '-update', '1', '-vf', "crop=$($side):$($side):$($x):$($y),scale=$($size):$($size):flags=lanczos", $raw) 'BelowNormal'
        if ($r.ExitCode -ne 0 -or -not (Test-Path $raw)) { return $null }
        Add-Type -AssemblyName System.Drawing
        $src = New-Object Drawing.Bitmap $raw; $bmp = New-Object Drawing.Bitmap $size, $size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $g = [Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'; $g.Clear([Drawing.Color]::Transparent)
            $d = [Math]::Max(2, 2 * $round); $path = New-Object Drawing.Drawing2D.GraphicsPath
            $path.AddArc(0, 0, $d, $d, 180, 90); $path.AddArc($size - $d, 0, $d, $d, 270, 90); $path.AddArc($size - $d, $size - $d, $d, $d, 0, 90); $path.AddArc(0, $size - $d, $d, $d, 90, 90); $path.CloseFigure()
            $tb = New-Object Drawing.TextureBrush $src; $g.FillPath($tb, $path); $tb.Dispose(); $path.Dispose(); $g.Dispose()
            $bmp.Save($png, [Drawing.Imaging.ImageFormat]::Png)
        } finally { $src.Dispose(); $bmp.Dispose() }
        return $png
    } catch { Add-SilentError $_; return $null }
    finally { Remove-Item $raw -Force -ErrorAction SilentlyContinue }
}
