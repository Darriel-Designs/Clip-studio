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
# THE PICTURE FOLLOWS THE FACES AND THE SPEAKER (two people; the last part of this file). Each face is followed through
# the clip (helpers\speakers.py, the face finder that comes with OpenCV; without it the faces are taken to stay where
# the understanding says the people sit), and each close-up is steered so the eyes sit about a third down its panel,
# the whole chin is inside, and the lower chin is at least 320 px above the bottom of a 1920 frame, where the
# platform's caption and buttons are. The moves are eased, and a head that is merely alive does not move the picture.
# A close-up never shows the other person's face or anything outside the camera picture, and is never blown up past
# 1.25 times. Who is speaking comes from the understanding (speakers.turns: by voice). The speaker's close-up eases
# to its tightest and takes a larger share of the frame, the listener's eases wider and gives way; nothing changes
# for under two and a half seconds, so it never flickers. When the understanding does not tell who speaks, the old
# measure is used: the mouth area of each face is measured for movement while one of the creator's own caption lines
# is up, and a line goes to a person only when that mouth clearly moved and the other did not. When it cannot be
# told, nothing is guessed: both close-ups stay as they are.
# A cut to ONE person filling the whole frame needs the picture blown up past 1.25 times, so it is OFF unless
# settings.json says "reactionSpeakerCut": "full". It is built and was rendered once: the cut happens, but the player
# bar and the words stay where the two-panel picture has them, so they lie across the lower face of the top person.
# It is not fit to switch on until they move with the cut. "reactionFollow": "off" keeps the still close-ups of before.
# "reactionPicture": "camera" in settings.json keeps the old camera-on-top layout.
# Dot-source after Common.ps1 and Reaction-Layers.ps1. ASCII-only source.

$script:PicInv = [Globalization.CultureInfo]::InvariantCulture
$script:PicMaxUpscale = 1.25      # a close-up is never blown up past this
$script:PicPunch = 1.12           # how much tighter the punch-in is than the wide shot of the same person

if (-not ('ClipStudio.PictureMath' -as [type]) -and -not (Test-ClipDrawingRoute)) { Initialize-ClipPixels }      # PowerShell 7 and a Mac: the same class, without System.Drawing (Image.ps1)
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
  // The cover art when it sits BESIDE the title, to its left (Apple Music's lyric view: a small square at the top left, the title and
  // the artist to its right). (px, py, pw, ph): where the title was read. Looks in the rows from a little above the title to a good
  // way under it (the title and the artist, not the lyrics further down), from the player's left edge outward, for the first block of busy columns that is nearly square and has text
  // right beside it in its own rows. Text (a wide, short block) and anything not square are never taken. Returns x, y, w, h or null.
  public static int[] ArtBoxBeside(string path, int px, int py, int pw, int ph) {
    using (Bitmap bmp = new Bitmap(path)) {
      int W = bmp.Width, H = bmp.Height;
      int y0 = Math.Max(0, py - (int)(H * 0.06)), y1 = Math.Min(H, py + (int)(H * 0.12)), x0 = Math.Max(0, px - (int)(H * 0.08)), x1 = Math.Min(W, px + pw);
      int hh = y1 - y0, ww = x1 - x0; if (hh < 100 || ww < 200) return null;
      BitmapData d = bmp.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
      try {
        byte[] g = new byte[ww * hh]; byte[] row = new byte[d.Stride];
        for (int y = 0; y < hh; y++) { Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)(y0 + y) * d.Stride), row, 0, d.Stride); for (int x = 0; x < ww; x++) { int p = (x0 + x) * 3; g[y * ww + x] = (byte)((row[p] * 114 + row[p + 1] * 587 + row[p + 2] * 299) / 1000); } }
        bool[] m = new bool[ww * hh];
        for (int y = 1; y < hh - 1; y++) for (int x = 1; x < ww - 1; x++) m[y * ww + x] = Math.Abs(g[y * ww + x + 1] - g[y * ww + x - 1]) + Math.Abs(g[(y + 1) * ww + x] - g[(y - 1) * ww + x]) > 20;
        int[] col = new int[ww]; for (int x = 0; x < ww; x++) { int c = 0; for (int y = 0; y < hh; y++) if (m[y * ww + x]) c++; col[x] = c; }
        // clusters of busy columns, a gap of up to a few letters wide bridged: a title line is one cluster, the cover another
        int gapMax = (int)(H * 0.011), minS = (int)(H * 0.04), maxS = (int)(H * 0.22), rowGap = (int)(H * 0.007), st = -1, last = -1;
        for (int x = 0; x <= ww; x++) {
          bool on = x < ww && col[x] >= 3;
          if (on) { if (st < 0) st = x; last = x; }
          if (st >= 0 && (x == ww || (!on && x - last > gapMax))) {
            int a = st, b = last; st = -1; int bw = b - a + 1; if (bw < minS) continue; if (bw > maxS) return null;
            // rows through the block: the longest run where a few in a hundred columns stand out, a short gap bridged
            int bestA = 0, bestB = 0, s = -1, lastOn = -1;
            for (int y = 0; y <= hh; y++) {
              bool r = false; if (y < hh) { int c = 0; for (int xx = a; xx <= b; xx++) if (m[y * ww + xx]) c++; r = c > bw * 0.02; }
              if (r) { if (s < 0) s = y; lastOn = y; }
              else if (s >= 0 && (y - lastOn > rowGap || y == hh)) { if (lastOn + 1 - s > bestB - bestA) { bestA = s; bestB = lastOn + 1; } s = -1; }
            }
            int bh = bestB - bestA; if (bh < minS) continue;
            double ratio = bw / (double)bh; if (ratio < 0.8 || ratio > 1.25) continue;
            int near = 0; for (int y = bestA; y < bestB; y++) for (int xx = Math.Min(ww - 1, b + gapMax); xx < ww; xx++) if (m[y * ww + xx]) near++;
            if (near < 40) continue;      // nothing written beside it: not the cover of a player
            int side = Math.Max(bw, bh), cx = (a + b) / 2, cy = (bestA + bestB) / 2;
            return new int[] { x0 + Math.Max(0, cx - side / 2), y0 + Math.Max(0, cy - side / 2), side, side };
          }
        }
        return null;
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
    $dir = Join-Path (Get-ClipTempDir) ('clip-picture-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dir | Out-Null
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
        $seam = & $q 960; $fe = Get-PicEven (& $q 40); $topChin = & $q 548; $botTop = & $q 1042; $faceMax = & $q 420; $barY = [int](& $q 864)
        $outs = @(@{ Y = 0.0; H = (Get-PicEven ($seam + $fe / 2)) }, @{ Y = [double](Get-PicEven ($seam - $fe / 2)); H = 0.0 }); $outs[1].H = $H - $outs[1].Y
        $panels = @()
        # both faces the same size: each close-up gets its own zoom (Get-FaceMatch), here on the seats' own boxes (a face is about 1.2 of one high)
        $needs = @(); $fhs = @(); for ($i = 0; $i -lt 2; $i++) { $needs += [Math]::Max([double]$W / [double]$region.W, [double]$outs[$i].H / [double]$region.H); $fhs += 1.2 * [double]$ss[$i].H }
        $match = Get-FaceMatch ([double[]]$fhs) ([double[]]$needs) ([double[]]@($max, $max)) (1.2 * $faceMax)
        for ($i = 0; $i -lt 2; $i++) {
            $seat = $ss[$i]; $pw = [double]$W; $ph = [double]$outs[$i].H
            $sMax = [double]$match.Scale[$i]; $need = [double]$needs[$i]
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
        # The words stand above the bar (WordsBottom). The HEADLINE has the whole gap between the two faces, from under the upper
        # chin to just above the lower face: it is up only a few seconds, and the bar stays under its shade, which is what
        # keeps it off the lower face (the lower face starts under the bar, where the bar's own room ends).
        $headBottom = [int]([Math]::Min($botTop, [double]$panels[1].Face.Y) - (& $q 16))
        return [pscustomobject]@{ Ok = $true; Why = ''; People = 2; OwnBand = $true; Panels = $panels; Seam = [int]$seam; Feather = $fe; Fill = $false; BarY = $barY; LyricsAbove = $true; WordsBottom = $slotBottom; Faces = $match
                                  Slot = [pscustomobject]@{ Top = $slotTop; Bottom = [int][Math]::Max($slotBottom, $headBottom) } }
    }
    # one person, and the camera gives a whole 9:16 frame at no more than the enlargement limit (a 3840x2160 recording
    # gives a 1215x2160 piece): the close-up fills the WHOLE frame, edge to edge. No soft copy of itself, no bars.
    # The piece is taken from the foot of the camera picture upward, which puts the eyes about a third of the way
    # down; that leaves the room under the chin (down to the platform's own caption, 400 px from the bottom) for
    # the headline, the words and the player bar. The bar is the short one, at the foot of the safe area, with NO lyric
    # rows (they opened upward over the chin and mouth). The captions and the card share the foot of the safe area (the
    # short bar's own box, WordsBottom is its bottom): a caption stands there while it is up and the card gives way.
    $seat = $ss[0]; $pw = [double]$W
    $sFill = [Math]::Max($pw / [double]$region.W, [double]$H / [double]$region.H)
    if ($sFill -le $max * 1.02) {
        $eyeFrac = 0.35; $rb = [double]$region.Y + [double]$region.H; $eyeY = [double]$seat.Cy - [double]$script:PicEyeUp * [double]$seat.H
        $sWant = if ($rb - $eyeY -gt 1.0) { (1.0 - $eyeFrac) * [double]$H / ($rb - $eyeY) } else { $max }
        $sBase = [Math]::Max($sFill, [Math]::Min($sWant, $max / 1.03)); $sMax = [Math]::Max($sBase, [Math]::Min($max, $sBase * 1.03)); $ph = [double]$H
        $fyW = $eyeFrac * [double]$H + [double]$script:PicEyeUp * [double]$seat.H * $sBase; $fyT = $eyeFrac * [double]$H + [double]$script:PicEyeUp * [double]$seat.H * $sMax
        $wide = Get-PanelCrop $seat $region $pw $ph ($pw / 2) $fyW $sBase; $tight = Get-PanelCrop $seat $wide $pw $ph ($pw / 2) $fyT $sMax
        $faceOut = [double]$seat.H * $sMax; $fcx = ([double]$seat.Cx - $tight.X) * $sMax; $fcy = ([double]$seat.Cy - $tight.Y) * $sMax
        $panel = [pscustomobject]@{ Seat = $seat; OutX = 0; OutY = 0; OutW = [int]$pw; OutH = [int]$ph; Wide = $wide; Tight = $tight; SBase = $sBase; SMax = $sMax; Zoom = $sMax / $sBase
                                    Face = [pscustomobject]@{ X = $fcx - [double]$seat.W * $sMax / 2; Y = $fcy - $faceOut / 2; W = [double]$seat.W * $sMax; H = $faceOut } }
        $barOne = Get-SongBarBox $W $H $false; $zOne = Get-ClipSafeZone $W $H; $slotTop = [int]($panel.Face.Y + $faceOut + (& $q 26))
        return [pscustomobject]@{ Ok = $true; Why = ''; People = 1; OwnBand = $true; Panels = @($panel); Seam = 0; Feather = Get-PicEven (& $q 60); Fill = $false; BarY = [int]$barOne.Y; LyricsAbove = $false; WordsBottom = [int]($barOne.Y + $barOne.H)
                                  Slot = [pscustomobject]@{ Top = $slotTop; Bottom = [int]($H - $zOne.Bottom) } }
    }
    # one person, the camera too small to fill the frame without blowing it up: one close-up from the top of the frame, as tall as the camera gives at that scale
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
# $follow: Plan (Get-FollowPlan) and Shift (seconds to add to this chain's clock to get the clip's): when the plan is
# good, the picture is the one that follows the faces and the speaker (Get-FollowChain), and $zooms is not used.
function Get-FacesChain([string]$in, [string]$x, $layout, [int]$W, [int]$H, $zooms = @(), $follow = $null) {
    if ($follow -and $follow.Plan -and $follow.Plan.Ok) { return (Get-FollowChain $in $x $follow.Plan $W $H ([double]$follow.Shift)) }
    if ($layout.PSObject.Properties['Pan'] -and $layout.Pan) { return (Get-PanChain $in $x $layout.Pan $W $H $(if ($follow) { [double]$follow.Shift } else { 0.0 })) }      # one person filling the frame, the close-up following the face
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

# ---------- the picture follows the faces and the speaker ----------
$script:PicUiBottom = 320.0       # of a 1920 frame: the platform's caption and buttons cover this much at the bottom
$script:PicEyeUp = 0.12           # the eyes are this share of the face finder's box above its middle
$script:PicChinDown = 0.60        # ... and the chin this share below it
$script:PicChinSeen = 0.53        # the chin AS SEEN (the foot of the goatee) is this share below the box's middle: measured on frames, the box's own foot is the visible chin, and PicChinDown is a margin for framing, too low to lay a headline by
$script:PicHold = 2.5             # the picture stays as it is at least this long (seconds)
$script:PicEase = 0.6             # how long a change takes
$script:PicFaceEven = 450.0       # of a 1920 frame: how tall each face is aimed to be while the picture is even, as 1.2 times the seat's box (375 px of the seat's own box)
$script:PicLean = 1.04            # the speaker's close-up is this much tighter than even, the listener's this much wider: the two faces are never 10 percent apart

# ---------- even faces ----------
# Two people sit at different distances from the camera, so one zoom for both leaves one face bigger. Here each close-up
# gets its OWN zoom, so that both faces come out the same size in the finished clip.
# The measure is EYE TO CHIN. The face finder gives a box, not the eyes and the chin, so eye to chin is taken as a fixed
# share of the tracked box's height (the eyes $script:PicEyeUp above its middle, the chin $script:PicChinDown below it:
# 0.72 of the box), the same for both people. Matching eye to chin is therefore matching the two box heights.
#   $faceH  how tall each face box is in the recording (pixels; the middle value through the clip), top person first
#   $least  the smallest zoom each close-up can have (its piece of the camera picture must still fill the frame's width)
#   $most   the largest zoom each may have (never past the enlargement limit)
#   $want   how tall the box is aimed to be in the finished clip
# A face that cannot reach the other inside the limit is not blown up further: the LARGER one is shrunk to meet it, and
# that is said. When even that cannot be done (the larger person's side of the camera picture is too narrow to show
# them smaller), each is brought as near as it goes and how far apart they stay is said.
# Returns Scale (the zoom of each), Out (each box's height in the finished clip), EyeChin (0.72 of it), Apart (percent
# between the two), Even (within 5 percent), Shrunk (0 or 1: whose face was made smaller to meet the other, else -1)
# and Said.
function Get-FaceMatch([double[]]$faceH, [double[]]$least, [double[]]$most, [double]$want) {
    $share = [double]$script:PicEyeUp + [double]$script:PicChinDown; $who = @('top', 'lower')
    $lo = @(0.0, 0.0); $hi = @(0.0, 0.0)
    for ($i = 0; $i -lt 2; $i++) { $lo[$i] = $faceH[$i] * $least[$i]; $hi[$i] = [Math]::Max($lo[$i], $faceH[$i] * $most[$i]) }
    $low = [Math]::Max($lo[0], $lo[1]); $high = [Math]::Min($hi[0], $hi[1]); $out = @(0.0, 0.0); $shrunk = -1; $said = ''
    $n = { param([double]$v) [string][int][Math]::Round($v) }
    if ($low -le $high) {
        $f = [Math]::Max($low, [Math]::Min($high, $want)); $out = @($f, $f)
        if ($want -gt $high + 0.5) {
            $small = 0; if ($hi[1] -lt $hi[0]) { $small = 1 }
            # is the other one being held under what it could have been? then it was shrunk to meet the smaller face
            if ([Math]::Min($want, $hi[1 - $small]) -gt $f * 1.02) { $shrunk = 1 - $small; $said = "the $($who[$small]) person's face is the smaller in the recording and cannot be enlarged past the limit, so the $($who[1 - $small]) person's is shrunk to meet it" }
            else { $said = 'both faces are as large as the enlargement limit allows' }
        } elseif ($want -lt $low - 0.5) { $said = 'both faces come out larger than aimed for, because a close-up cannot show more of the camera picture than its own side of it' }
        else { $said = 'each close-up has its own zoom, so both faces are the same size' }
    } else {
        # the one that cannot get big enough goes as big as it may, the one that cannot get small enough as small as it may
        $a = 0; if ($hi[1] -lt $hi[0]) { $a = 1 }; $out[$a] = $hi[$a]; $out[1 - $a] = $lo[1 - $a]
        $said = "the two faces could NOT be made the same size: the $($who[$a]) person's cannot be enlarged past the limit, and the $($who[1 - $a]) person's close-up cannot show more of the camera picture than its own side of it"
    }
    $scale = @(($out[0] / $faceH[0]), ($out[1] / $faceH[1]))
    $apart = 100.0 * ([Math]::Max($out[0], $out[1]) / [Math]::Max(1.0, [Math]::Min($out[0], $out[1])) - 1.0)
    $said = "eye to chin is $(& $n ($share * $out[0])) px for the top person and $(& $n ($share * $out[1])) px for the lower one in the finished clip ($([Math]::Round($apart, 1))% apart; in the recording $(& $n ($share * $faceH[0])) and $(& $n ($share * $faceH[1])) px, zoomed $($scale[0].ToString('0.00', $script:PicInv)) and $($scale[1].ToString('0.00', $script:PicInv)) times): $said"
    return [pscustomobject]@{ Scale = $scale; Out = $out; EyeChin = @(($share * $out[0]), ($share * $out[1])); Source = @(($share * $faceH[0]), ($share * $faceH[1])); Apart = $apart; Even = ($apart -le 5.0); Shrunk = $shrunk; Said = $said }
}
# What is kept with the clip about the two faces (clips.json, picture.faces), in the order top, lower.
function Get-FaceNotes($match, [string]$from, [double]$seam, [int]$H) {
    if (-not $match) { return $null }
    $r = { param([double]$v) [Math]::Round($v, 1) }
    return [pscustomobject][ordered]@{ measure = 'eye to chin, taken as 0.72 of the height of the face box (the face finder gives a box, not the eyes and the chin)'; from = $from
        inRecording = @((& $r $match.Source[0]), (& $r $match.Source[1])); zoom = @([Math]::Round($match.Scale[0], 3), [Math]::Round($match.Scale[1], 3)); inClip = @((& $r $match.EyeChin[0]), (& $r $match.EyeChin[1]))
        apart = [Math]::Round($match.Apart, 1); even = [bool]$match.Even; shrunk = $(if ($match.Shrunk -eq 0) { 'top' } elseif ($match.Shrunk -eq 1) { 'lower' } else { '' }); said = [string]$match.Said
        seam = [int]$seam; split = @([int][Math]::Round(100.0 * $seam / $H), (100 - [int][Math]::Round(100.0 * $seam / $H))) }
}

# What settings.json asks of the faces picture: Follow (the close-ups follow the faces and the speaker; on unless
# "reactionFollow" is "off") and Full (a cut to the speaker alone, full frame: only with "reactionSpeakerCut": "full",
# because it blows the picture up past the 1.25 limit).
function Get-ReactionFollowChoice {
    $o = [pscustomobject]@{ Follow = $true; Full = $false }
    try { if ($script:SettingsFile -and (Test-Path -LiteralPath $script:SettingsFile)) { $j = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json; if ([string]$j.reactionFollow -match '^(off|no|false|still)') { $o.Follow = $false }; if ([string]$j.reactionSpeakerCut -match '^full') { $o.Full = $true } } } catch { Add-SilentError $_ }
    return $o
}

# Where each face is through the clip. Returns Tracked (the face finder followed them), By (plain words) and Seats:
# for each seat T (clip seconds), Ex and Ey (where the eyes are, in the recording's pixels) and Fh (the height of the
# face finder's box). Without the helper, or when it finds nobody, each face is taken to stay where the understanding
# says the person sits, and By says so.
function Get-FaceTracks([string]$clipFile, [int]$sw, [int]$sh, [double]$dur, $seats, [double]$fps = 5.0) {
    $ss = @($seats | Where-Object { $_ })
    # the seat is the tighter box of the face finder built into Windows: the eyes are about a third down it, and the other finder's box is about 1.2 of it high
    $still = { param($s) [pscustomobject]@{ T = [double[]]@(0.0); Ex = [double[]]@([double]$s.Cx); Ey = [double[]]@([double]$s.Y + 0.36 * [double]$s.H); Fh = [double[]]@(1.2 * [double]$s.H); Seen = 0.0 } }
    $res = [pscustomobject]@{ Tracked = $false; By = ''; Seats = @($ss | ForEach-Object { & $still $_ }) }
    $why = ''
    try {
        if (-not (Get-Command Invoke-UnderstandHelper -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Understand-Recording.ps1') }
        $ff = Get-ClipFfmpeg
        if (-not $ff -or $dur -le 0.5 -or -not $ss) { $why = 'the clip could not be looked at' }
        elseif (-not (Get-UnderstandPython) -or -not (Test-Path $script:SpeakerHelper)) { $why = 'Python (or helpers\speakers.py) was not found' }
        else {
            $job = [ordered]@{ video = $clipFile; ffmpeg = $ff; width = $sw; height = $sh; from = 0.0; to = $dur; fps = $fps; seats = @($ss | ForEach-Object { [pscustomobject]@{ x = [double]$_.X; y = [double]$_.Y; w = [double]$_.W; h = [double]$_.H } }) }
            $jobFile = Join-Path (Get-ClipTempDir) ("clip-track-{0}.json" -f [Guid]::NewGuid().ToString('N'))
            try {
                [IO.File]::WriteAllText($jobFile, (ConvertTo-Json -InputObject $job -Depth 5 -Compress), (New-Object Text.UTF8Encoding($false)))
                $r = Invoke-UnderstandHelper @('track', '--job', $jobFile) ([int][Math]::Max(300, $dur * 6)) $script:SpeakerHelper
            } finally { Remove-Item $jobFile -Force -ErrorAction SilentlyContinue }
            if ($r.PSObject.Properties['error'] -and $r.error) { $why = [string]$r.error }
            elseif (-not $r.ok) { $why = [string]$r.why }
            else {
                $got = @($r.seats | ForEach-Object { $_ }); $out = @(); $n = 0
                for ($i = 0; $i -lt $ss.Count; $i++) {
                    $g = $null; if ($i -lt $got.Count) { $g = $got[$i] }
                    if ($g -and @($g.t).Count -ge 3) {
                        $t = [double[]]@($g.t); $cx = [double[]]@($g.cx); $cy = [double[]]@($g.cy); $h = [double[]]@($g.h); $ey = New-Object double[] $t.Length
                        for ($k = 0; $k -lt $t.Length; $k++) { $ey[$k] = $cy[$k] - $script:PicEyeUp * $h[$k] }
                        # Rx: where the face really was at each look, unsmoothed (the helper's raw finds; the smoothed x where a look found
                        # nothing or something a face away). The side guard steers by it: the smoothing averages a quick bob away (round 5).
                        $rxx = [double[]]$cx.Clone(); $rw = @(); if ($g.PSObject.Properties['raw'] -and $g.raw) { $rw = @($g.raw) }
                        # a raw find is used only when it passes the helper's own cleaning (clean_track: 0.6 to 2.4 times the usual face height,
                        # within a face of the middle of the five looks around it) and is within 0.35 of a face height of the smoothed track (a bob
                        # is 0.2 to 0.3 of one; clip 04 measured a false find, a face on the screen beside him, pulling the crop away)
                        if ($rw.Count -eq $t.Length) {
                            $okR = @(); for ($k = 0; $k -lt $t.Length; $k++) { $fr = $rw[$k]; if ($fr -and @($fr).Count -ge 3 -and [double]$fr[2] -gt 0) { $okR += $k } }
                            if ($okR.Count -ge 5) {
                                $hs = @($okR | ForEach-Object { [double]$rw[$_][2] } | Sort-Object); $usual = [double]$hs[[int][Math]::Floor(($hs.Count - 1) / 2)]
                                for ($q = 0; $q -lt $okR.Count; $q++) {
                                    $k = $okR[$q]; $fx = [double]$rw[$k][0]; $fhk = [double]$rw[$k][2]
                                    $nb = @($okR[[Math]::Max(0, $q - 2)..[Math]::Min($okR.Count - 1, $q + 2)] | ForEach-Object { [double]$rw[$_][0] } | Sort-Object); $med = [double]$nb[[int][Math]::Floor(($nb.Count - 1) / 2)]
                                    if ($fhk -ge 0.6 * $usual -and $fhk -le 2.4 * $usual -and [Math]::Abs($fx - $med) -le $usual -and [Math]::Abs($fx - $cx[$k]) -le 0.35 * $h[$k]) { $rxx[$k] = $fx }
                                }
                            }
                        }
                        $out += [pscustomobject]@{ T = $t; Ex = $cx; Ey = $ey; Fh = $h; Seen = [double]$g.seen; Rx = $rxx }; $n++
                    } else { $out += (& $still $ss[$i]) }
                }
                $res.Seats = @($out); $res.Tracked = ($n -gt 0); $res.By = "each face is followed through the clip ($([string]$r.by)); a face was found in $((@($out | ForEach-Object { '{0:N0}%' -f (100 * $_.Seen) }) -join ' and ')) of the looks"
            }
        }
    } catch { Add-SilentError $_; $why = $_.Exception.Message }
    if (-not $res.Tracked) { $res.By = "the faces are not followed ($why), so each close-up stays where the understanding says that person sits" }
    return $res
}
# The face's unsmoothed x at second $t (Rx, see Get-FaceTracks), on the straight line between two looks.
function Get-TrackRawX($track, [double]$t) {
    $ts = $track.T; $n = $ts.Length; $r = $track.Rx
    if ($n -le 1 -or $t -le $ts[0]) { return [double]$r[0] }; if ($t -ge $ts[$n - 1]) { return [double]$r[$n - 1] }
    $lo = 0; $hi = $n - 1; while ($hi - $lo -gt 1) { $m = [int](($lo + $hi) / 2); if ($ts[$m] -le $t) { $lo = $m } else { $hi = $m } }
    $u = 0.0; if ($ts[$hi] -gt $ts[$lo]) { $u = ($t - $ts[$lo]) / ($ts[$hi] - $ts[$lo]) }; return [double]($r[$lo] + ($r[$hi] - $r[$lo]) * $u)
}
# One track at second $t: Ex, Ey, Fh (between two looks it is on the straight line between them).
function Get-TrackAt($track, [double]$t) {
    $ts = $track.T; $n = $ts.Length
    if ($n -le 1 -or $t -le $ts[0]) { return @($track.Ex[0], $track.Ey[0], $track.Fh[0]) }
    if ($t -ge $ts[$n - 1]) { return @($track.Ex[$n - 1], $track.Ey[$n - 1], $track.Fh[$n - 1]) }
    $lo = 0; $hi = $n - 1; while ($hi - $lo -gt 1) { $m = [int](($lo + $hi) / 2); if ($ts[$m] -le $t) { $lo = $m } else { $hi = $m } }
    $u = 0.0; if ($ts[$hi] -gt $ts[$lo]) { $u = ($t - $ts[$lo]) / ($ts[$hi] - $ts[$lo]) }
    return @(($track.Ex[$lo] + ($track.Ex[$hi] - $track.Ex[$lo]) * $u), ($track.Ey[$lo] + ($track.Ey[$hi] - $track.Ey[$lo]) * $u), ($track.Fh[$lo] + ($track.Fh[$hi] - $track.Fh[$lo]) * $u))
}

# Who the picture leans to, and when. $turns: stretches of one person talking (A, B in clip seconds; Seat: 0 = the top
# close-up, 1 = the lower one). Returns stretches A, B, Who; between them the picture is even. Calm on purpose:
#   - a turn under a second does not move the picture; one person's turns under 1.5 s apart are one stretch;
#   - every stretch lasts at least $hold seconds, and a stretch of the other person that would start sooner waits;
#   - an even moment shorter than $hold between two stretches is not shown: the earlier stretch runs up to the later.
# So nothing changes twice within $hold seconds.
function Get-SpeakerStates($turns, [double]$length, [double]$hold = 0.0) {
    if ($hold -le 0) { $hold = [double]$script:PicHold }
    $ts = @($turns | Where-Object { $_ -and ([double]$_.B - [double]$_.A) -gt 0.05 -and [int]$_.Seat -ge 0 -and [int]$_.Seat -le 1 } | Sort-Object { [double]$_.A })
    $merged = @(); foreach ($t in $ts) { if ($merged.Count -and $merged[-1].Who -eq [int]$t.Seat -and [double]$t.A - $merged[-1].B -lt 1.5) { $merged[-1].B = [Math]::Max($merged[-1].B, [double]$t.B) } else { $merged += [pscustomobject]@{ A = [double]$t.A; B = [double]$t.B; Who = [int]$t.Seat } } }
    $out = @()
    foreach ($m in @($merged | Where-Object { $_.B - $_.A -ge 1.0 })) {
        $a = [Math]::Max(0.0, $m.A - 0.2); $b = [Math]::Min($length, $m.B + 0.5)
        if ($out.Count) {
            $last = $out[-1]
            if ($last.Who -eq $m.Who -and $a - $last.B -lt $hold) { $last.B = [Math]::Max($last.B, $b); continue }
            if ($a -lt $last.B) { $a = $last.B }                      # the earlier stretch has not had its time yet
            elseif ($a - $last.B -lt $hold) { $last.B = $a }         # too short an even moment: the earlier stretch runs on
        } elseif ($a -lt $hold) { $a = 0.0 }                          # the clip opens on it, not on an even moment that ends at once
        if ($b - $a -lt 1.0) { continue }
        if ($b - $a -lt $hold) { $b = [Math]::Min($length, $a + $hold) }
        if ($b - $a -lt 1.0) { continue }
        $out += [pscustomobject]@{ A = $a; B = $b; Who = $m.Who }
    }
    if ($out.Count -and $length - $out[-1].B -lt $hold) { $out[-1].B = $length }
    return @($out)
}

# A value that rests at one number per stretch and eases from one to the next. $levels: stretches A, B, V (the value
# through that stretch); between stretches it is $even. Returns Start (its value as the clip opens) and Steps (At,
# Len, By: at second At it starts to change by By, over Len seconds).
function Get-EasedSteps($levels, [double]$even, [double]$length, [double]$ease = 0.0) {
    if ($ease -le 0) { $ease = [double]$script:PicEase }
    $cur = $even; $steps = @(); $start = $even; $at = 0.0
    foreach ($s in @($levels | Where-Object { $_ })) {
        $v = [double]$s.V
        if ([double]$s.A -le 0.001) { $start = $v; $cur = $v }
        else { if ([double]$s.A - $at -gt 0.001 -and $cur -ne $even) { $steps += [pscustomobject]@{ At = $at; Len = $ease; By = $even - $cur }; $cur = $even }
               if ($v -ne $cur) { $steps += [pscustomobject]@{ At = [double]$s.A; Len = $ease; By = $v - $cur }; $cur = $v } }
        $at = [double]$s.B
    }
    if ($cur -ne $even -and $at -lt $length - 0.05) { $steps += [pscustomobject]@{ At = $at; Len = $ease; By = $even - $cur } }
    return [pscustomobject]@{ Start = [double]$start; Steps = @($steps) }
}
function Get-EasedAt($eased, [double]$t) {
    $v = [double]$eased.Start
    foreach ($s in $eased.Steps) { $u = ($t - $s.At) / $s.Len; if ($u -le 0) { continue }; if ($u -ge 1) { $v += $s.By } else { $v += $s.By * (0.5 - 0.5 * [Math]::Cos([Math]::PI * $u)) } }
    return $v
}
# The same value as text ffmpeg works out for each frame. TT stands for the clip's clock (Get-FollowChain puts it in).
function Get-EasedExpression($eased) {
    $f = { param([double]$v) $v.ToString('0.####', $script:PicInv) }
    $e = (& $f $eased.Start)
    foreach ($s in $eased.Steps) { if ([Math]::Abs($s.By) -lt 0.00005) { continue }; $e += "$(if ($s.By -ge 0) { '+' } else { '-' })$(& $f ([Math]::Abs($s.By)))*(0.5-0.5*cos(PI*clip((TT-$(& $f $s.At))/$(& $f $s.Len)\,0\,1)))" }
    return $e
}
# A list of values, one every $step seconds from 0, as a few straight pieces that stay within $tol of it
# (the points kept are returned as pairs: second, value).
function Get-KeyPoints([double[]]$v, [double]$step, [double]$tol) {
    $n = $v.Length; if ($n -lt 1) { return @() }; if ($n -eq 1) { return @(, @(0.0, $v[0])) }
    $keep = New-Object bool[] $n; $keep[0] = $true; $keep[$n - 1] = $true
    $stack = New-Object Collections.Stack; $stack.Push(@(0, ($n - 1)))
    while ($stack.Count) {
        $p = $stack.Pop(); $a = [int]$p[0]; $b = [int]$p[1]; if ($b - $a -lt 2) { continue }
        $worst = 0.0; $at = -1
        for ($i = $a + 1; $i -lt $b; $i++) { $d = [Math]::Abs($v[$i] - ($v[$a] + ($v[$b] - $v[$a]) * ($i - $a) / ($b - $a))); if ($d -gt $worst) { $worst = $d; $at = $i } }
        if ($worst -gt $tol) { $keep[$at] = $true; $stack.Push(@($a, $at)); $stack.Push(@($at, $b)) }
    }
    return @(for ($i = 0; $i -lt $n; $i++) { if ($keep[$i]) { , @(($i * $step), $v[$i]) } })
}
# A path as an ffmpeg expression that ffmpeg will take (round 5): its key points 3 px apart, as always, unless that writes more than
# $script:PanExprMax characters as ffmpeg reads them. Measured: ffmpeg's crop refused an x of 97 terms, 3480 characters ('Failed to configure input
# pad'), and took 96 terms, 3442; clips 01 and 02 passed that once the side guard added its small moves. Then the points are taken
# further apart (4, 6, 8, 12, 16 px) until it fits. A path that fits at 3 px is written exactly as before.
$script:PanExprMax = 3300      # as ffmpeg reads it: each TT counted as up to 10 characters, the clock Get-PanChain puts in for it, such as (t+12.345)
# Round 3 (the 9:47 moment could not be made: ffmpeg "Failed to configure input pad on Parsed_crop_3"). Measured cause: the loop below ended at 16 px
# and RETURNED the last expression whether it fitted or not; a path that moves a lot (281 looks, the face outside the frame's side for 51 of them) is
# still over the cap at 16 px, ffmpeg refuses an expression that long, and the make fails. Now the points go on being taken further apart (24 to 128
# px), and as a last resort the points are thinned (every second one dropped, the first and last always kept) until it fits: it ALWAYS fits.
function Get-PanKeyExpression([double[]]$v, [double]$step) {
    $fits = { param([string]$e) ($e.Length + 8 * ([regex]::Matches($e, 'TT')).Count) -le $script:PanExprMax }
    $e = ''; foreach ($tol in 3.0, 4.0, 6.0, 8.0, 12.0, 16.0, 24.0, 32.0, 48.0, 64.0, 96.0, 128.0) { $pts = @(Get-KeyPoints $v $step $tol); $e = Get-KeyExpression $pts; if (& $fits $e) { return $e } }
    while ($pts.Count -gt 2) { $thin = @(); for ($i = 0; $i -lt $pts.Count; $i++) { if ($i -eq 0 -or $i -eq $pts.Count - 1 -or ($i % 2) -eq 0) { $thin += , $pts[$i] } }; $pts = $thin; $e = Get-KeyExpression $pts; if (& $fits $e) { return $e } }
    return $e
}function Get-KeyExpression($points) {
    $f = { param([double]$v) $v.ToString('0.###', $script:PicInv) }; $ps = @($points)
    if (-not $ps.Count) { return '0' }
    $e = (& $f $ps[0][1])
    for ($i = 1; $i -lt $ps.Count; $i++) {
        $dt = [double]$ps[$i][0] - [double]$ps[$i - 1][0]; $dv = [double]$ps[$i][1] - [double]$ps[$i - 1][1]; if ($dt -le 0 -or [Math]::Abs($dv) -lt 0.05) { continue }
        $e += "$(if ($dv -ge 0) { '+' } else { '-' })$(& $f ([Math]::Abs($dv)))*clip((TT-$(& $f $ps[$i - 1][0]))/$(& $f $dt)\,0\,1)"
    }
    return $e
}

# The whole plan of a two-person picture that follows the faces and the speaker.
#   $layout  Get-FaceLayout's answer (its seam, feather, bar and slot stay as they are; its Slot.Top is moved down
#            here when a followed chin would reach into it)
#   $tracks  Get-FaceTracks' Seats, in the order of the panels (top first)
#   $states  Get-SpeakerStates' answer (who the picture leans to, when)
#   $region  the camera picture (Get-CameraRegion); $full: a speaker of 3 s or more gets the whole frame (past 1.25)
# Returns Ok and Why; when Ok: Panels (each: RX, RY, RW, RH (the piece of the recording it is cut from), PW, PH (its
# canvas), AX, AY (where the eyes are put on the canvas), S, EX, EY (text for ffmpeg: its scale, and where the eyes
# are in the recording), Soft (its canvas is filled softly where the camera picture ends)), Y0 and D (where the lower
# canvas starts, and how far it is moved, as text), Feather, MaxScale, MinChinClear (the least distance of the lower
# chin above the bottom of the frame, in pixels), EyeShare (where the eyes sit down each panel while the picture is
# even), Share (the top panel's share of the frame: even, while the top person speaks, while the lower one does),
# Sides (how far left and right each close-up may look), Samples (what was worked out every tenth of a second, for
# the checks), Faces (Get-FaceMatch: the size both faces are given, each by its own zoom), Seam and Said.
function Get-FollowPlan($layout, $tracks, $states, [double]$length, $region, [int]$W, [int]$H, [bool]$full = $false, [double]$tol = 2.0) {
    $bad = { param([string]$why) [pscustomobject]@{ Ok = $false; Why = $why } }
    if (-not $layout -or -not $layout.Ok -or [int]$layout.People -ne 2) { return (& $bad 'the picture that follows the speaker is made for two people on camera') }
    $tr = @($tracks | Where-Object { $_ }); if ($tr.Count -ne 2 -or $length -le 0.5) { return (& $bad 'the two faces could not be placed') }
    $k = $H / 1920.0; $max = [double]$script:PicMaxUpscale; $pw = [double]$W; $fe = [double]$layout.Feather; $seam0 = [double]$layout.Seam; $y0 = $seam0 - $fe / 2
    $ui = $script:PicUiBottom * $k; $chinDown = [double]$script:PicChinDown; $eyeUp = [double]$script:PicEyeUp
    $rx0 = [double]$region.X; $ry0 = [double]$region.Y; $rx1 = $rx0 + [double]$region.W; $ry1 = $ry0 + [double]$region.H
    $barBottom = $(if ([int]$layout.BarY -gt 0) { [double]$layout.BarY + 160.0 * $W / 1080.0 } else { $seam0 })
    $step = 0.1; $n = [int][Math]::Floor($length / $step) + 1
    # how big each face usually is, and how far it goes, through the clip
    $pct = { param([double[]]$a, [double]$p) $s = @($a | Sort-Object); $s[[int][Math]::Min($s.Count - 1, [Math]::Floor($p * $s.Count))] }
    $fh = @(); $lo = @(); $hi = @()
    foreach ($t in $tr) { $fh += (& $pct $t.Fh 0.8); $l = New-Object double[] $t.T.Length; $r = New-Object double[] $t.T.Length; for ($i = 0; $i -lt $t.T.Length; $i++) { $l[$i] = $t.Ex[$i] - 0.5 * $t.Fh[$i]; $r[$i] = $t.Ex[$i] + 0.5 * $t.Fh[$i] }; $lo += (& $pct $l 0.05); $hi += (& $pct $r 0.95) }
    # each close-up keeps to its own person's side: it stops at the line half way between the two faces. When the two sit
    # too close for that, it stops short of the other face; when even that cannot be done, it is said (Apart).
    $ax0 = @($rx0, $rx0); $ax1 = @($rx1, $rx1); $apart = 'each close-up keeps to its own side of the line half way between the two faces'
    $left = 0; if ($tr[1].Ex[0] -lt $tr[0].Ex[0]) { $left = 1 }; $right = 1 - $left; $mid = ($hi[$left] + $lo[$right]) / 2.0
    $ax1[$left] = [Math]::Min($rx1, $mid); $ax0[$right] = [Math]::Max($rx0, $mid)
    if (($ax1[$left] - $ax0[$left]) -lt $pw / $max -or ($ax1[$right] - $ax0[$right]) -lt $pw / $max) {
        $ax1[$left] = [Math]::Min($rx1, $lo[$right] - 0.1 * $fh[$right]); $ax0[$right] = [Math]::Max($rx0, $hi[$left] + 0.1 * $fh[$left]); $apart = 'the two sit too close for a close-up to keep to its own side, so each stops short of the other face'
        for ($i = 0; $i -lt 2; $i++) { if ($ax1[$i] - $ax0[$i] -lt $pw / $max) { $ax0[$i] = $rx0; $ax1[$i] = $rx1; $apart = 'the two sit too close for a close-up to stop short of the other face' } }
    }
    if ($rx1 - $rx0 -lt $pw / ($max * 1.02)) { return (& $bad 'the camera picture is too narrow for a close-up without blowing it up past the limit') }
    # where the eyes go: a third down each panel as it stands when the picture is even
    $ayT = [Math]::Round($seam0 / 3.0); $ayB = [Math]::Round(($H - $seam0) / 3.0 + ($seam0 - $y0)); $ay = @($ayT, $ayB)
    # the three sizes of each close-up: tight for the speaker, wide for the listener, between them when the picture is even.
    # The EVEN size is worked out for the two together (Get-FaceMatch): each close-up gets its own zoom so that both faces
    # come out the same size. The speaker's is a little tighter than that and the listener's a little wider, where there is room.
    $scT = @(); $scE = @(); $scW = @(); $lean = [double]$script:PicLean; $fhMid = @(); foreach ($t in $tr) { $fhMid += (& $pct $t.Fh 0.5) }
    # how big the faces are aimed to be: as big as the still close-ups made them (the seat's box 375 px tall in a 1920 frame),
    # said in the tracked box's own terms, because the two face finders do not draw the same box round a face
    $per = 0.0; for ($i = 0; $i -lt 2; $i++) { $per += $fhMid[$i] / [Math]::Max(1.0, [double]$layout.Panels[$i].Seat.H) / 2.0 }
    $matchNow = {
        $nd = @(); $le = @(); $mo = @()
        for ($i = 0; $i -lt 2; $i++) {
            $needW = $pw / ($ax1[$i] - $ax0[$i]); $nd += $needW
            if ($needW * $lean -le $max / $lean) { $le += ($needW * $lean); $mo += ($max / $lean) } else { $le += $needW; $mo += [Math]::Max($needW, $max) }      # no room to lean: the even size may use the whole range
        }
        [pscustomobject]@{ Needs = $nd; Match = (Get-FaceMatch ([double[]]$fhMid) ([double[]]$le) ([double[]]$mo) ([double]$script:PicFaceEven / 1.2 * $per * $k)) }
    }
    $mm = & $matchNow
    if (-not $mm.Match.Even) {
        # the nearer person cannot be shown small enough from their own side of the camera picture: that close-up may look
        # past the line half way between the two, as far as just short of the other face, so that the faces can match
        $big = 0; if ($mm.Match.Out[1] -gt $mm.Match.Out[0]) { $big = 1 }; $keepA = $ax0[$big]; $keepB = $ax1[$big]
        if ($big -eq $left) { $ax1[$left] = [Math]::Max($ax1[$left], [Math]::Min($rx1, $lo[$right] - 0.1 * $fh[$right])) } else { $ax0[$right] = [Math]::Min($ax0[$right], [Math]::Max($rx0, $hi[$left] + 0.1 * $fh[$left])) }
        $m2 = & $matchNow
        if ($m2.Match.Apart -lt $mm.Match.Apart - 0.5) { $mm = $m2; $apart = "the $(if ($big -eq 0) { 'top' } else { 'lower' }) person's close-up looks past the line half way between the two, and stops short of the other face, so that the two faces can be the same size" }
        else { $ax0[$big] = $keepA; $ax1[$big] = $keepB }
    }
    $needs = @($mm.Needs); $match = $mm.Match
    for ($i = 0; $i -lt 2; $i++) { $e = [double]$match.Scale[$i]; $scE += $e; $scT += [Math]::Max($e, [Math]::Min([Math]::Max($needs[$i], $max), $e * $lean)); $scW += [Math]::Min($e, [Math]::Max($needs[$i], $e / $lean)) }
    # how far the lower close-up moves: down while the top person speaks (its chin stays clear of the platform's
    # buttons), up while it speaks itself (its forehead stays clear of the player bar, and the seam stays under the bar)
    $dDown = [Math]::Max(0.0, [Math]::Min(96.0 * $k, ($H - $ui - 10 * $k) - ($y0 + $ayB + $chinDown * $fh[1] * $scW[1])))
    $dUp = [Math]::Max(0.0, [Math]::Min([Math]::Min(96.0 * $k, $seam0 - $fe / 2 - [double]$layout.BarY), ($y0 + $ayB - (0.5 - $eyeUp) * $fh[1] * $scT[1]) - ($barBottom + 6 * $k)))
    if ([int]$layout.BarY -le 0) { $dUp = [Math]::Min(96.0 * $k, $dUp) }
    # a cut to the speaker alone (only when asked for): that person's canvas is the whole frame
    $given = @($states | Where-Object { $_ }); $sFull = @(0.0, 0.0); $anyFull = $false
    if ($full) { for ($i = 0; $i -lt 2; $i++) { $sFull[$i] = [Math]::Max($scT[$i], [Math]::Max($H / ($ry1 - $ry0), $pw / ($rx1 - $rx0))) }; $anyFull = [bool]@($given | Where-Object { [double]$_.B - [double]$_.A -ge 3.0 }).Count }
    $stS = @($given | ForEach-Object { [pscustomobject]@{ A = [double]$_.A; B = [double]$_.B; Who = [int]$_.Who; Full = [bool]($anyFull -and [double]$_.B - [double]$_.A -ge 3.0) } })
    # the canvases
    $phT = Get-PicEven $(if ($anyFull) { $H } else { $seam0 + $dDown + $fe / 2 }); $yMin = $(if ($anyFull) { -$fe } else { $y0 - $dUp }); $phB = Get-PicEven ($H - $yMin)
    # each value over the clip: what it is in an even moment, while the top person speaks, and while the lower one does
    $mk = { param([double]$even, [double]$top, [double]$bottom, [double]$topFull, [double]$bottomFull)
        Get-EasedSteps @($stS | ForEach-Object { [pscustomobject]@{ A = $_.A; B = $_.B; V = $(if ($_.Who -eq 0) { if ($_.Full) { $topFull } else { $top } } else { if ($_.Full) { $bottomFull } else { $bottom } }) } }) $even $length }
    $eS = @((& $mk $scE[0] $scT[0] $scW[0] $sFull[0] $scW[0]), (& $mk $scE[1] $scW[1] $scT[1] $scW[1] $sFull[1]))
    $eD = & $mk 0.0 $dDown (-$dUp) ($H - $y0) (-$fe - $y0)
    # every tenth of a second: where each close-up looks
    $ex = @((New-Object double[] $n), (New-Object double[] $n)); $ey = @((New-Object double[] $n), (New-Object double[] $n))
    $bx0 = @(1e9, 1e9); $bx1 = @(-1e9, -1e9); $by0 = @(1e9, 1e9); $by1 = @(-1e9, -1e9); $soft = @($false, $false)
    $maxScale = 0.0; $minChin = 1e9; $samples = New-Object Collections.ArrayList
    for ($j = 0; $j -lt $n; $j++) {
        $t = $j * $step; $d = Get-EasedAt $eD $t; $row = [ordered]@{ T = $t; D = $d }
        for ($i = 0; $i -lt 2; $i++) {
            $s = Get-EasedAt $eS[$i] $t; if ($s -gt $maxScale) { $maxScale = $s }
            $p = Get-TrackAt $tr[$i] $t; $px = [double]$p[0]; $py = [double]$p[1]; $ph = [double]$p[2]; $chin = $py + ($chinDown + $eyeUp) * $ph
            if ($i -eq 0) { $yb = 0.0; $vis = [Math]::Min([double]$phT, $seam0 + $d + $fe / 2); $allow = 0.0; $chinMax = $vis - $fe - 6 * $k }
            else { $yb = $y0 + $d; $vis = [Math]::Min([double]$phB, $H - $yb); $allow = $ui; $chinMax = $H - $ui - $yb }
            $vx = $px - ($pw / 2) / $s; $vx = [Math]::Max($ax0[$i], [Math]::Min($ax1[$i] - $pw / $s, $vx))
            $vy = $py - $ay[$i] / $s
            $vy = [Math]::Max($vy, $chin - $chinMax / $s)                    # the whole chin inside (the lower one clear of the buttons)
            $vy = [Math]::Min($vy, $ry1 - ($vis - $allow) / $s)              # not past the bottom of the camera picture (the lower canvas may end in the buttons' zone)
            $vy = [Math]::Max($vy, $ry0)                                     # never above the camera picture
            $ex[$i][$j] = $vx + ($pw / 2) / $s; $ey[$i][$j] = $vy + $ay[$i] / $s
            $vh = [Math]::Min($vis / $s, $ry1 - $vy); if ($vy + $vis / $s -gt $ry1 + 0.5) { $soft[$i] = $true }
            if ($vx -lt $bx0[$i]) { $bx0[$i] = $vx }; if ($vx + $pw / $s -gt $bx1[$i]) { $bx1[$i] = $vx + $pw / $s }; if ($vy -lt $by0[$i]) { $by0[$i] = $vy }; if ($vy + $vh -gt $by1[$i]) { $by1[$i] = $vy + $vh }
            $eyeOut = $yb + ($py - $vy) * $s; $chinOut = $yb + ($chin - $vy) * $s
            if ($i -eq 1 -and $yb -lt $H - 1 -and $H - $chinOut -lt $minChin) { $minChin = $H - $chinOut }
            $row["FaceTop$i"] = $yb + ($py - (0.5 - $eyeUp) * $ph - $vy) * $s; $row["ChinSeen$i"] = $yb + ($py + ($eyeUp + [double]$script:PicChinSeen) * $ph - $vy) * $s; $row["S$i"] = $s; $row["X$i"] = $vx; $row["Y$i"] = $vy; $row["W$i"] = $pw / $s; $row["H$i"] = $vh; $row["Eye$i"] = $eyeOut; $row["Chin$i"] = $chinOut; $row["Top$i"] = $yb; $row["Vis$i"] = $vis
        }
        [void]$samples.Add([pscustomobject]$row)
    }
    # the piece of the recording each close-up is cut from: everything it ever looks at, and no more
    $panels = @(); $f = { param([double]$v) $v.ToString('0.###', $script:PicInv) }
    for ($i = 0; $i -lt 2; $i++) {
        $x0 = [Math]::Max([Math]::Ceiling($ax0[$i] / 2) * 2, [Math]::Floor(($bx0[$i] - 4) / 2) * 2); $x1 = [Math]::Min([Math]::Floor($ax1[$i] / 2) * 2, [Math]::Ceiling(($bx1[$i] + 4) / 2) * 2)
        $yy0 = [Math]::Max([Math]::Ceiling($ry0 / 2) * 2, [Math]::Floor(($by0[$i] - 4) / 2) * 2); $yy1 = [Math]::Min([Math]::Floor($ry1 / 2) * 2, [Math]::Ceiling(($by1[$i] + 4) / 2) * 2)
        $panels += [pscustomobject]@{ RX = [int]$x0; RY = [int]$yy0; RW = [int]($x1 - $x0); RH = [int]($yy1 - $yy0); PW = [int]$pw; PH = [int]$(if ($i -eq 0) { $phT } else { $phB }); AX = [int]($pw / 2); AY = [int]$ay[$i]
                                      S = (Get-EasedExpression $eS[$i]); EX = ''; EY = ''; Soft = [bool]$soft[$i]; Tight = $scT[$i]; Even = $scE[$i]; Wide = $scW[$i]; Full = $sFull[$i]; ExPoints = @(); EyPoints = @() }
    }
    # the paths as a few straight pieces; fewer when the text for ffmpeg would get too long
    for ($try = 0; $try -lt 5; $try++) {
        $len = 0
        for ($i = 0; $i -lt 2; $i++) { $panels[$i].ExPoints = @(Get-KeyPoints $ex[$i] $step $tol); $panels[$i].EyPoints = @(Get-KeyPoints $ey[$i] $step $tol); $panels[$i].EX = Get-KeyExpression $panels[$i].ExPoints; $panels[$i].EY = Get-KeyExpression $panels[$i].EyPoints; $len += $panels[$i].EX.Length + $panels[$i].EY.Length + $panels[$i].S.Length }
        if ($len -le 12000) { break }; $tol *= 1.7
    }
    $dExpr = Get-EasedExpression $eD
    $share = { param([double]$d) [Math]::Round(100.0 * [Math]::Max(0.0, [Math]::Min([double]$H, $seam0 + $d)) / $H) }
    $evenRow = $samples | Where-Object { [Math]::Abs($_.D) -lt 0.5 } | Select-Object -First 1; $eyeShare = @()
    if ($evenRow) { $eyeShare = @([Math]::Round($evenRow.Eye0 / $seam0, 2), [Math]::Round(($evenRow.Eye1 - $seam0) / ($H - $seam0), 2)) }
    # the band for the words starts under the top chin as it is at its lowest
    $chinTop = ($samples | ForEach-Object { $_.Chin0 } | Measure-Object -Maximum).Maximum
    if (-not $anyFull -and $layout.Slot -and $chinTop + 30 * $k -gt [double]$layout.Slot.Top) { $layout.Slot.Top = [int][Math]::Min([double]$layout.Slot.Bottom - 110 * $k, $chinTop + 30 * $k) }
    # ... and ends above the lower face as it is at its highest, so the headline never lies over a face
    if (-not $anyFull -and $layout.Slot) { $lowTop = ($samples | ForEach-Object { $_.FaceTop1 } | Measure-Object -Minimum).Minimum; if ($null -ne $lowTop -and $lowTop - 16 * $k -lt [double]$layout.Slot.Bottom) { $layout.Slot.Bottom = [int][Math]::Min([double]$layout.Slot.Bottom, [Math]::Max([double]$layout.Slot.Top + 1, $lowTop - 16 * $k)) } }
    $said = "$($match.Said); the eyes are put a third down each panel; the speaker's close-up eases to $(& $f $scT[0]) and $(& $f $scT[1]) times and the listener's to $(& $f $scW[0]) and $(& $f $scW[1]) (never past $(& $f $max))" +
            "; the top panel is $(& $share 0)% of the frame, $(& $share $dDown)% while the top person speaks and $(& $share (-$dUp))% while the lower one does; $($stS.Count) stretch(es) lean to a speaker, none shorter than $([double]$script:PicHold) s" +
            "; the lower chin is never nearer the bottom than $([int]$minChin) px; $apart" + $(if ($anyFull) { "; a speaker of 3 s or more gets the whole frame, blown up $(& $f $sFull[0]) and $(& $f $sFull[1]) times, as settings.json asks" })
    return [pscustomobject]@{ Ok = $true; Why = ''; Panels = $panels; Y0 = [int]$y0; D = $dExpr; Feather = [int]$fe; MaxScale = $maxScale; MinChinClear = $minChin; EyeShare = $eyeShare
                              Share = @((& $share 0), (& $share $dDown), (& $share (-$dUp))); DDown = $dDown; DUp = $dUp; States = $stS; AnyFull = $anyFull; Apart = $apart; Sides = @(@($ax0[0], $ax1[0]), @($ax0[1], $ax1[1])); Samples = @($samples); Said = $said; Faces = $match; Seam = $seam0 }
}
# The picture as filter text, the way Get-FacesChain gives it: takes the stream labelled $in and ends on the finished
# picture with no label after it. $shift: seconds to add to this chain's clock to get the clip's.
function Get-FollowChain([string]$in, [string]$x, $plan, [int]$W, [int]$H, [double]$shift = 0.0) {
    $clock = if ([Math]::Abs($shift) -lt 0.0005) { 't' } else { "(t+$($shift.ToString('0.###', $script:PicInv)))" }
    $use = { param([string]$e) $e -creplace 'TT', $clock }
    $one = { param($p, [string]$from, [string]$to, [string]$tag)
        $base = if ($p.Soft) { "scale=$(Get-PicEven ($p.PW / 4)):$(Get-PicEven ($p.PH / 4)):flags=bilinear,gblur=sigma=7,eq=brightness=-0.16,scale=$($p.PW):$($p.PH):flags=bilinear" } else { "scale=$($p.PW):$($p.PH):flags=bilinear" }
        "[$from]crop=$($p.RW):$($p.RH):$($p.RX):$($p.RY),split[c$tag][z$tag];[c$tag]$base[n$tag];" +
        "[z$tag]scale=w='2*trunc($($p.RW)*($(& $use $p.S))/2)':h='2*trunc(ow*$($p.RH)/$($p.RW)/2)':eval=frame:flags=bicubic[s$tag];" +
        "[n$tag][s$tag]overlay=x='$($p.AX)-(($(& $use $p.EX))-$($p.RX))*w/$($p.RW)':y='$($p.AY)-(($(& $use $p.EY))-$($p.RY))*w/$($p.RW)':format=yuv444:eof_action=pass[$to]" }
    $t = $plan.Panels[0]; $b = $plan.Panels[1]; $fe = [int]$plan.Feather
    return "[$in]split[fa$x][fb$x];" + (& $one $t "fa$x" "ft$x" "t$x") + ';' + (& $one $b "fb$x" "fo$x" "b$x") + ';' +
           "[ft$x]pad=$($W):$($H):0:0:black[fp$x];color=c=white:s=$($b.PW)x$($b.PH):d=0.04,format=gray,geq=lum='255*clip(Y/$fe\,0\,1)'[fm$x];[fo$x][fm$x]alphamerge[fq$x];" +
           "[fp$x][fq$x]overlay=x=0:y='$([int]$plan.Y0)+($(& $use $plan.D))':eof_action=pass,format=yuv420p,setsar=1"
}

# ---------- one person, filling the frame: the close-up follows the face ----------
# A face that fills a whole 9:16 frame has little room to move: a head that leans over would leave the frame, or sink
# onto the words. So the piece of the recording follows the face (helpers\speakers.py, the same face finder as for two
# people), and never leaves the camera picture. Without the tracks (no Python) the still close-up Get-FaceLayout made
# stays as it is. Changes $layout in place: Pan (Cw, Ch, X, Y: the crop and where its corner is at each moment, as text
# for ffmpeg), the panel's scale, and where the headline's band starts. Returns Ok, Why, Said.
#   ACROSS: the crop is made to lead the face back in before its edge reaches the frame's, not after: the face's own
#   edges (its width is $script:PanFaceWide of the box's height) are kept $script:PanSideMargin px from each side of
#   the frame, and the crop moves only when the face would leave the inner 55 percent of the room it has (so a head
#   that is merely alive does not move the picture). The path is worked out on the whole track, so it knows where the
#   face is going; it is then eased (a Gaussian of 0.3 s) and held to $script:PanSpeedMax px per second in the frame.
#   HOW TIGHT: the loosest crop at which the chin, as seen, is clear of the foot band (the card and the captions stand
#   in it) for nine tenths of the clip, and never past the enlargement limit or a face over half the frame tall. A
#   looser crop keeps the face off the sides; a tighter one lifts the chin: this is the loosest that still clears it.
$script:PanFaceWide = 0.90        # the face as seen is this share of the tracked box's height wide (headphones and a turned head make it wider than the skin)
$script:PanSideMargin = 40.0      # px of a 1080 frame: the face keeps at least this far from each side
$script:PanSpeedMax = 360.0       # px per second in the finished frame: the fastest the crop may slide (a third of the frame's width a second)
$script:PanFootClear = 10.0       # px of a 1920 frame: the chin, as seen, stays this far above the foot band (the card's top)
function Get-PanSmooth([double[]]$v, [double]$step, [double]$sigma) {
    $n = $v.Length; $o = New-Object double[] $n; $r = [int][Math]::Ceiling(3.0 * $sigma / $step); if ($r -lt 1 -or $n -lt 3) { return $v }
    $w = New-Object double[] (2 * $r + 1); $ws = 0.0; for ($i = -$r; $i -le $r; $i++) { $w[$i + $r] = [Math]::Exp(-0.5 * ($i * $step / $sigma) * ($i * $step / $sigma)); $ws += $w[$i + $r] }
    for ($j = 0; $j -lt $n; $j++) { $a = 0.0; for ($i = -$r; $i -le $r; $i++) { $q = [Math]::Min($n - 1, [Math]::Max(0, $j + $i)); $a += $w[$i + $r] * $v[$q] }; $o[$j] = $a / $ws }
    return $o
}
# A speed limit on a path: no step bigger than $d, worked forward and then backward so a move starts early enough.
function Get-PanLimited([double[]]$v, [double]$d) {
    $n = $v.Length; $o = [double[]]$v.Clone()
    for ($pass = 0; $pass -lt 2; $pass++) {
        for ($j = 1; $j -lt $n; $j++) { if ($o[$j] -gt $o[$j - 1] + $d) { $o[$j] = $o[$j - 1] + $d } elseif ($o[$j] -lt $o[$j - 1] - $d) { $o[$j] = $o[$j - 1] - $d } }
        for ($j = $n - 2; $j -ge 0; $j--) { if ($o[$j] -gt $o[$j + 1] + $d) { $o[$j] = $o[$j + 1] + $d } elseif ($o[$j] -lt $o[$j + 1] - $d) { $o[$j] = $o[$j + 1] - $d } }
    }
    return $o
}
# The side guard (round 5, clip 02 at 6.4 s): the eased path waits while the face is inside its dead zone and averages a quick
# bob away, so a big face (at 1.00 a 4K camera's face box is 650 to 790 px of a 1080 frame) that bobs to one side for under a
# second had its edge cut by the frame's. Wherever the face's whole box (as wide as it is tall, the box the face check measures)
# would come nearer a side than $script:PanSideGuard px (just outside that check's 2 percent of the width), the crop's centre is pulled just far enough, then held to the same speed limit ($d per step,
# as two envelopes worked both ways, so the move starts early enough). Where the face never comes that near nothing changes.
# A face wider than the frame less the guard is centred. The camera picture's edge still wins (Get-OnePanPath clamps after this):
# when he has left the camera picture, nothing can show him.
$script:PanSideGuard = 24.0       # px of a 1080 frame: the face's whole box keeps at least this far from each side, when the camera has room (the check fails a face within 2 percent, 21.6 px)
function Get-PanSideGuarded([double[]]$cx, [double[]]$ex, [double[]]$fh, [double]$cw, [double]$se, [double]$d) {
    $n = $cx.Length; $g = [double]$script:PanSideGuard / $se; $lo = New-Object double[] $n; $hi = New-Object double[] $n; $bad = $false
    for ($j = 0; $j -lt $n; $j++) {
        $hw = 0.5 * $fh[$j]; $lo[$j] = $ex[$j] + $hw + $g - $cw / 2.0; $hi[$j] = $ex[$j] - $hw - $g + $cw / 2.0
        if ($lo[$j] -gt $hi[$j]) { $lo[$j] = $ex[$j]; $hi[$j] = $ex[$j] }
        if ($cx[$j] -lt $lo[$j] - 0.5 -or $cx[$j] -gt $hi[$j] + 0.5) { $bad = $true }
    }
    if (-not $bad) { return $cx }
    # Two envelopes, each within the speed limit: the most each step's centre may be (its own bound, or a step near it plus $d per
    # step between) and the least. The eased path is within the limit already, so clamped between them it still is, and it meets
    # the guard wherever the two do not cross (they cross only where the camera has no room, and the upper one wins there).
    $U = [double[]]$hi.Clone(); $L = [double[]]$lo.Clone()
    for ($j = 1; $j -lt $n; $j++) { $U[$j] = [Math]::Min($U[$j], $U[$j - 1] + $d); $L[$j] = [Math]::Max($L[$j], $L[$j - 1] - $d) }
    for ($j = $n - 2; $j -ge 0; $j--) { $U[$j] = [Math]::Min($U[$j], $U[$j + 1] + $d); $L[$j] = [Math]::Max($L[$j], $L[$j + 1] - $d) }
    $o = New-Object double[] $n; for ($j = 0; $j -lt $n; $j++) { $o[$j] = [Math]::Min($U[$j], [Math]::Max($L[$j], $cx[$j])) }
    return $o
}
# The crop for one enlargement $s over the whole track: X, Y (corner in the recording, per step), Chin (as seen, px down the
# frame), Side (the face's nearest edge to a side of the frame, px), Speed (the fastest slide, px per second in the frame).
#   $aim (round 4, an OVER clip): per step, where the top of his face box is aimed to stand, px down the finished frame, in place of
#   "the eyes 0.35 of the way down"; the crop's height is then eased and held to the same speed limit as its width. Without it
#   the path is exactly what it was. FaceTop, Lip, EyeLine (the face box top plus 0.30 of its height as seen) are per step too.
function Get-OnePanPath($track, $region, [int]$W, [int]$H, [double]$s, [double]$step = 0.2, [double[]]$aim = $null) {
    $pw = [double]$W; $cw = [int](Get-PicEven ($pw / $s)); $cw = [int][Math]::Min($cw, (Get-PicEven $region.W)); $se = $pw / $cw
    $ch = [int](Get-PicEven ([double]$cw * $H / $pw)); $ch = [int][Math]::Min($ch, (Get-PicEven $region.H))
    $len = [double]$track.T[@($track.T).Count - 1]; $n = [int][Math]::Floor($len / $step) + 1
    $eyeFrac = 0.35; $below = [double]$script:PicEyeUp + [double]$script:PicChinSeen; $m = [double]$script:PanSideMargin / $se
    $ex = New-Object double[] $n; $ey = New-Object double[] $n; $fh = New-Object double[] $n
    for ($j = 0; $j -lt $n; $j++) { $p = Get-TrackAt $track ($j * $step); $ex[$j] = [double]$p[0]; $ey[$j] = [double]$p[1]; $fh[$j] = [double]$p[2] }
    $cx = New-Object double[] $n; $cy = New-Object double[] $n; $dzy = 0.04 * $H / $se
    for ($j = 0; $j -lt $n; $j++) {
        $hw = 0.5 * [double]$script:PanFaceWide * $fh[$j]; $room = [Math]::Max(0.0, $cw / 2.0 - $hw - $m); $ain = 0.55 * $room; $ty = $ey[$j] - $eyeFrac * $ch
        if ($aim -and $aim.Length) { $aj = $aim[[Math]::Min($j, $aim.Length - 1)]; $ty = $ey[$j] - (0.5 - [double]$script:PicEyeUp) * $fh[$j] - $aj / $se }
        if ($j -eq 0) { $cx[0] = $ex[0]; $cy[0] = $ty } else {
            $cx[$j] = [Math]::Min($ex[$j] + $ain, [Math]::Max($ex[$j] - $ain, $cx[$j - 1]))
            $cy[$j] = [Math]::Min($ty + $dzy, [Math]::Max($ty - $dzy, $cy[$j - 1])) }
    }
    $cx = Get-PanSmooth $cx $step 0.3; $cy = Get-PanSmooth $cy $step 0.3
    $dmax = [double]$script:PanSpeedMax / $se * $step; $cx = Get-PanLimited $cx $dmax
    $exr = $ex; if ($track.PSObject.Properties['Rx'] -and $track.Rx -and @($track.Rx).Count -eq @($track.T).Count) { $exr = New-Object double[] $n; for ($j = 0; $j -lt $n; $j++) { $exr[$j] = Get-TrackRawX $track ($j * $step) } }
    $cx = Get-PanSideGuarded $cx $exr $fh $cw $se $dmax
    if ($aim -and $aim.Length) { $cy = Get-PanLimited $cy $dmax }
    $X = New-Object double[] $n; $Y = New-Object double[] $n; $chin = New-Object double[] $n; $side = New-Object double[] $n; $speed = 0.0; $ftop = New-Object double[] $n; $lip = New-Object double[] $n; $eyel = New-Object double[] $n
    for ($j = 0; $j -lt $n; $j++) {
        $X[$j] = [Math]::Max([double]$region.X, [Math]::Min([double]$region.X + [double]$region.W - $cw, $cx[$j] - $cw / 2.0))
        $Y[$j] = [Math]::Max([double]$region.Y, [Math]::Min([double]$region.Y + [double]$region.H - $ch, $cy[$j]))
        $chin[$j] = ($ey[$j] - $Y[$j] + $below * $fh[$j]) * $se
        $ftop[$j] = ($ey[$j] - (0.5 - [double]$script:PicEyeUp) * $fh[$j] - $Y[$j]) * $se; $lip[$j] = ($ey[$j] + ([double]$script:PicEyeUp + 0.25) * $fh[$j] - $Y[$j]) * $se      # the lower lip: 0.25 of the box below its middle (read off round2-options-framing.jpg by SABLE-OPS)
        $eyel[$j] = $ftop[$j] + 0.30 * ($chin[$j] - $ftop[$j])      # the eye line: the face box top plus 0.30 of the box's height as seen
        $hw = 0.5 * [double]$script:PanFaceWide * $fh[$j]; $side[$j] = ($cw / 2.0 - [Math]::Abs($ex[$j] - ($X[$j] + $cw / 2.0)) - $hw) * $se
        if ($j -gt 0) { $v = [Math]::Abs($X[$j] - $X[$j - 1]) * $se / $step; if ($v -gt $speed) { $speed = $v } }
    }
    return [pscustomobject]@{ S = $se; Cw = $cw; Ch = $ch; Step = $step; X = $X; Y = $Y; Chin = $chin; Side = $side; Speed = $speed; FaceTop = $ftop; Lip = $lip; EyeLine = $eyel }
}
# The lowest the chin, as seen, gets in the stretches $windows (pairs of seconds of the found clip) of a path, 0 for none.
function Get-PanWindowChin($pa, $windows) {
    $m = 0.0; foreach ($w in @($windows | Where-Object { $_ })) { for ($j = 0; $j -lt $pa.Chin.Length; $j++) { $t = $j * [double]$pa.Step; if ($t -ge [double]$w[0] - 0.2 -and $t -le [double]$w[1] + 0.2 -and $pa.Chin[$j] -gt $m) { $m = $pa.Chin[$j] } } }
    return $m
}
function Set-OnePersonPan($layout, $track, $region, [int]$W, [int]$H, $headWindows = @()) {
    $res = [pscustomobject]@{ Ok = $false; Why = ''; Said = '' }
    if (-not $layout -or -not $layout.OwnBand -or [int]$layout.People -ne 1 -or -not $track -or @($track.T).Count -lt 3) { $res.Why = 'the face was not followed through the clip'; return $res }
    $k = $H / 1920.0; $max = [double]$script:PicMaxUpscale; $pw = [double]$W
    $sFill = [Math]::Max($pw / [double]$region.W, [double]$H / [double]$region.H)
    $fhs = @($track.Fh | Sort-Object); $n = $fhs.Count; $fhMed = [double]$fhs[[int][Math]::Floor(0.5 * ($n - 1))]; $fh90 = [double]$fhs[[int][Math]::Min($n - 1, [Math]::Floor(0.9 * $n))]
    if ($fhMed -lt 20) { $res.Why = 'the followed face is too small to steer by'; return $res }
    $sHi = [Math]::Max($sFill, [Math]::Min($max, 0.50 * $H / $fh90))      # the tightest: the limit, or a face half the frame tall
    $limit = [double]$layout.BarY - [double]$script:PanFootClear * $k       # the chin, as seen, stays above this (the card's top less a margin)
    # The headline is up in $headWindows (pairs: seconds of the found clip) in the band under the chin, and its capitals need
    # about 215 px there (80 px letters): the chin, as seen, stays above the foot of the safe area less that and a margin.
    $headLimit = [double]$layout.Slot.Bottom - (215.0 + 12.0) * $k
    $pick = $null; $why = ''
    for ($s = $sFill; $s -le $sHi + 0.0001; $s += 0.01) {
        $pa = Get-OnePanPath $track $region $W $H ([Math]::Min($s, $sHi)); $cs = @($pa.Chin | Sort-Object); $c90 = [double]$cs[[int][Math]::Min($cs.Count - 1, [Math]::Floor(0.9 * $cs.Count))]
        $hc = Get-PanWindowChin $pa $headWindows
        if ($c90 -le $limit -and $hc -le $headLimit) { $pick = $pa; break }
        if ($s + 0.01 -gt $sHi + 0.0001) { $pick = $pa
            if ($c90 -gt $limit) { $why = ("no crop within the limit lifts the chin clear of the foot band for nine tenths of the clip (at {0:N2} times the chin is at or under {1:N0} px for nine tenths of it, and the band starts at {2:N0})" -f $pa.S, $c90, $limit) }
            if ($hc -gt $headLimit) { $why += $(if ($why) { '; ' } else { '' }) + ("while the headline is up the chin is as low as {0:N0} px at the tightest crop, so its band (needs {1:N0} px or lower) is short and the headline's capitals will be under 80 px" -f $hc, $headLimit) } }
    }
    $hcPick = Get-PanWindowChin $pick $headWindows
    $pa = $pick; $s = [double]$pa.S; $step = [double]$pa.Step
    $xe = Get-PanKeyExpression $pa.X $step; $ye = Get-PanKeyExpression $pa.Y $step
    Add-Member -InputObject $layout -NotePropertyName Pan -NotePropertyValue ([pscustomobject]@{ Cw = $pa.Cw; Ch = $pa.Ch; X = $xe; Y = $ye; S = $s; Chin = $pa.Chin; Step = $step; Side = $pa.Side; Speed = $pa.Speed; FaceTop = $pa.FaceTop; Lip = $pa.Lip; EyeLine = $pa.EyeLine; Path = $pa; Track = $track; Region = $region; SFill = $sFill }) -Force
    Add-Member -InputObject $layout -NotePropertyName PanBase -NotePropertyValue $layout.Pan -Force      # the tight pick (the UNDER look); Set-OneWordsPicture may swap $layout.Pan for the one loose pan of an OVER clip
    $pn = $layout.Panels[0]; $pn.Zoom = 1.0; $pn.SBase = $s; $pn.SMax = $s
    $chinMax = ($pa.Chin | Measure-Object -Maximum).Maximum; $sideMin = ($pa.Side | Measure-Object -Minimum).Minimum; $under = @($pa.Side | Where-Object { $_ -lt [double]$script:PanSideMargin }).Count
    $inBand = @($pa.Chin | Where-Object { $_ -gt $limit }).Count
    $layout.Slot.Top = [int][Math]::Min([double]$layout.Slot.Bottom - 150.0 * $k, $chinMax + 12.0 * $k)      # until the clip maker knows which seconds the headline is up for: then Get-PanChinMax
    $res.Ok = $true
    $res.Said = ("the close-up follows the face across and down (the face finder that comes with OpenCV), blown up {0:N2} times at most {1:N2}: the loosest crop that lifts the chin, as seen, clear of the foot band (above {2:N0} px) for nine tenths of the clip, so the face is as far from the sides as that allows; the lowest the chin gets is {3:N0} px down and it is in the band for {4} of {5} looks (the card steps aside then, and a caption there is noted); the headline's band starts at {6} px unless the seconds the headline is up allow it higher (the chin while it is up: {12:N0} px at most); the face is never nearer a side than {7:N0} px (kept at {8:N0} or more in all but {9} of {5} looks); the crop slides at {10:N0} px a second at the fastest (limit {11:N0})" -f $s, $max, $limit, $chinMax, $inBand, $pa.Chin.Count, $layout.Slot.Top, $sideMin, [double]$script:PanSideMargin, $under, $pa.Speed, [double]$script:PanSpeedMax, $hcPick)
    if ($why) { $res.Said += "; NOTE: $why" }
    return $res
}
# The lowest the chin gets (pixels down the finished frame) in the stretch $a to $b seconds of the found clip, or 0 when
# the picture does not follow the face. The headline's band starts under it.
function Get-PanChinMax($pan, [double]$a, [double]$b) {
    if (-not $pan -or -not $pan.Chin) { return 0.0 }
    $m = 0.0; for ($j = 0; $j -lt @($pan.Chin).Count; $j++) { $t = $j * [double]$pan.Step; if ($t -ge $a - 0.2 -and $t -le $b + 0.2 -and [double]$pan.Chin[$j] -gt $m) { $m = [double]$pan.Chin[$j] } }
    return $m
}
# The same for two people: the lowest the TOP person's chin is as seen (pixels down the finished frame) in the stretch $a to $b
# seconds of the found clip, from the plan's samples, or 0 when there is no plan. The headline's band starts under it.
function Get-FollowChinMax($plan, [double]$a, [double]$b) {
    if (-not $plan -or -not $plan.Ok -or -not $plan.Samples) { return 0.0 }
    $m = 0.0; foreach ($r in @($plan.Samples)) { if ([double]$r.T -ge $a - 0.1 -and [double]$r.T -le $b + 0.1 -and $r.PSObject.Properties['ChinSeen0'] -and [double]$r.ChinSeen0 -gt $m) { $m = [double]$r.ChinSeen0 } }
    return $m
}
# The picture of that close-up as filter text (the way Get-FacesChain gives it). $shift: seconds to add to this chain's clock to get the clip's.
function Get-PanChain([string]$in, [string]$x, $pan, [int]$W, [int]$H, [double]$shift = 0.0) {
    $clock = if ([Math]::Abs($shift) -lt 0.0005) { 't' } else { "(t+$($shift.ToString('0.###', $script:PicInv)))" }
    $xe = ([string]$pan.X) -creplace 'TT', $clock; $ye = ([string]$pan.Y) -creplace 'TT', $clock
    return "[$in]crop=$($pan.Cw):$($pan.Ch):x='$xe':y='$ye',scale=$($W):$($H):flags=lanczos,setsar=1"
}

# ---------- one person: an OVER clip (round 4) ----------
# A one-person clip is decided ONCE, before the render, as UNDER (the tight pick of Set-OnePersonPan, the words under his chin:
# the round 2 look) or OVER (every word in one fixed slot at the top of the frame, over his hair). For an OVER clip the picture
# is ONE enlargement for the whole clip, no zooming in and out, and he is framed so the top of his face box stands at an aim
# the slot sets (Set-OneWordsPicture in Convert-Clip.ps1 decides and calls this).
# The one loose pan of an OVER clip: $base is the tight pick ($layout.PanBase). The enlargement is the loosest the camera allows
# up to $sLoose (1.00), never under what fills the frame; $aim is the per-step aim of the face box top (px down the frame).
# Where the camera picture's edge stops the crop lowering him he simply stands higher: the path says so in FaceTop and EyeLine.
# Returns a pan like Set-OnePersonPan's (so Get-PanChain draws it and Get-PanChinMax reads it), or $null with no base.
function Get-OneOverPan($base, [int]$W, [int]$H, [double]$sLoose, [double[]]$aim) {
    if (-not $base -or -not $base.PSObject.Properties['Path'] -or -not $base.Path) { return $null }
    $s = [Math]::Max([double]$base.SFill, $sLoose); $step = [double]$base.Step
    $pa = Get-OnePanPath $base.Track $base.Region $W $H $s $step $aim
    $xe = Get-PanKeyExpression $pa.X $step; $ye = Get-PanKeyExpression $pa.Y $step
    return [pscustomobject]@{ Cw = $pa.Cw; Ch = $pa.Ch; X = $xe; Y = $ye; S = [double]$pa.S; Chin = $pa.Chin; Step = $step; Side = $pa.Side; Speed = $pa.Speed; FaceTop = $pa.FaceTop; Lip = $pa.Lip; EyeLine = $pa.EyeLine; Path = $pa; Track = $base.Track; Region = $base.Region; SFill = $base.SFill }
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
    $shot = Join-Path (Get-ClipTempDir) ('clip-open-' + [Guid]::NewGuid().ToString('N') + '.jpg'); $seen = @()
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
        $box = [ClipStudio.PictureMath]::ArtBox($a, $px, $py, $pw, $ph); if (-not $box) { $box = [ClipStudio.PictureMath]::ArtBox($b, $px, $py, $pw, $ph) }
        $how = 'the square picture above the title on the player, still from one end of the clip to the other'
        if (-not $box) {      # the player that keeps its cover beside the title, to the left of it (Apple Music's lyric view)
            $box = [ClipStudio.PictureMath]::ArtBoxBeside($a, $px, $py, $pw, $ph); if (-not $box) { $box = [ClipStudio.PictureMath]::ArtBoxBeside($b, $px, $py, $pw, $ph) }
            $how = 'the square picture to the left of the title on the player, still from one end of the clip to the other'
        }
        if (-not $box) { return $null }
        if ([ClipStudio.PictureMath]::BoxChange($a, $b, $box[0], $box[1], $box[2], $box[3]) -gt 6.0) { return $null }      # it moves: a video, not a cover
        return [pscustomobject]@{ x = [Math]::Round($box[0] / [double]$sw, 4); y = [Math]::Round($box[1] / [double]$sh, 4); w = [Math]::Round($box[2] / [double]$sw, 4); h = [Math]::Round($box[3] / [double]$sh, 4); how = 'measured'; by = $how }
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
        Save-SongArtTile $raw $size $round $png
        return $png
    } catch { Add-SilentError $_; return $null }
    finally { Remove-Item $raw -Force -ErrorAction SilentlyContinue }
}
# The square $raw (a PNG $size pixels square) with its corners rounded ($round px), saved as the PNG $png. Windows
# PowerShell 5.1 fills a rounded path with it through GDI+ as before; PowerShell 7 and a Mac work out each edge pixel's share
# in Image.ps1 (inside: the same pixels; on the corners' curve the share differs from GDI+'s, measured in Tests\Image-Tests.ps1).
function Save-SongArtTile([string]$raw, [int]$size, [int]$round, [string]$png) {
    if (-not (Test-ClipDrawingRoute)) { Initialize-ClipPixels; ([ClipStudio.Pixels]::RoundedTile([ClipStudio.Pixels]::Read($raw), $size, $round, 16, -0.5)).Save($png); return }
    Add-Type -AssemblyName System.Drawing
    $src = New-Object Drawing.Bitmap $raw; $bmp = New-Object Drawing.Bitmap $size, $size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $g = [Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'; $g.Clear([Drawing.Color]::Transparent)
        $d = [Math]::Max(2, 2 * $round); $path = New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddArc(0, 0, $d, $d, 180, 90); $path.AddArc($size - $d, 0, $d, $d, 270, 90); $path.AddArc($size - $d, $size - $d, $d, $d, 0, 90); $path.AddArc(0, $size - $d, $d, $d, 90, 90); $path.CloseFigure()
        $tb = New-Object Drawing.TextureBrush $src; $g.FillPath($tb, $path); $tb.Dispose(); $path.Dispose(); $g.Dispose()
        $bmp.Save($png, [Drawing.Imaging.ImageFormat]::Png)
    } finally { $src.Dispose(); $bmp.Dispose() }
}

# ---------- the artist on top, from the first frame (round 3: W-0472 and W-0473) ----------
# His words: "both", the artist on top and him underneath, the artist being "the album cover or a good picture of the artist from that drop".
# The cover is only ever the one the app already cut from the player on screen (Get-SongArtBox, kept with the clip as `art`): nothing is
# fetched and nothing is guessed. Drawn as a large rounded picture at the top of the frame from frame 0, with him under it, in the room
# above his face. HOW LONG it holds: 3.0 s, the length of the hold line he set (W-0470: about 58 percent still watching at 3 s). It is the
# FIRST-FRAME rule and not the clip: the song card (with the same cover on its tile) names the song for the rest, and the last 0.25 s is a
# fade, so the face is back by 3 s. Not drawn, and the clip says why in plain words (record and log) while the first frame stays as it was:
# no cover was found; (two faces and the OVER look were left out in the first build and are drawn now, see the handover below); (an OVER
# clip); the room above his face is under 240 px at 1920 (a cover that small shows no artist).
$script:ArtCoverHold = 3.0
$script:ArtCoverTop = 260.0        # px at 1920: a little under the platform's own bar (250)
$script:ArtCoverMax = 560.0
$script:ArtCoverMin = 240.0
$script:ArtCoverGap = 24.0         # px between the cover's foot and the top of his face box
$script:ArtCoverFade = 0.25
# Round 3, his second ruling (W-0472/0473 "both"): a clip whose headline stands where the cover does (the words over his head, or two faces) hands over: the cover is on
# top from frame 0, the headline comes in at 1.75 s and the cover fades out over 0.25 s as it lands (gone at 2.0 s), so the hook still reads inside 3 s (W-0470).
# Two faces: a SQUARE cover as tall as the gap between the two faces allows (at most 300 px at 1920, at least 140), centred on the seam where the gap holds it,
# never nearer a face than 24 px; its rectangle is kept with the clip (drawn_<layout>.artCover) for the words-over-face check.
$script:ArtCoverHoldHand = 2.0
$script:ArtCoverHandoff = 1.75
$script:ArtCoverBand = 300.0
$script:ArtCoverBandMin = 140.0
# ---------- the song card on top, from the first frame (round 3, SABLE's ruling after W-0472/0473) ----------
# The picture cut from the player on screen is NEVER drawn as a cover: it is a small blurred crop and looks broken (02 and 06: blown up and
# hiding the title). Until a real cover image exists the first frame shows the SONG CARD itself, large, at the top, with him underneath: the title
# in capitals with capitals of at least 60 px at 1920 (the largest that the room allows, up to 96), the artist under it at 40 px or more. It is only
# ever the title and artist the understanding established; with none, no card is drawn (a name is never guessed). Timing as before: on from frame 0;
# where a headline stands in the same place (OVER, two faces) the headline lands at 1.75 s while the card fades out over 0.25 s (gone at 2.0 s), and
# the ordinary song card, which waits for the headline, takes over; one person UNDER holds 3.0 s. Not drawn when the room is too small for capitals
# of 60 px with the artist under them (about 180 px of height at 1920), and the clip says so with the numbers. A real cover image would be drawn
# through Add-RealCoverToGraph (none today: Get-RealCoverImage finds none unless a clip names a file in tools\covers).
$script:CardCapsMin = 48.0         # px at 1920 (3b: the card is fitted to the room, down to 48; under that it is STACKED over a band)
$script:CardCapsMax = 96.0
$script:CardArtistMin = 34.0       # px of the artist's lettering at 1920 (it is half the title's font size above that)
$script:CardPad = 16.0
function Get-TextCapsRatio([string]$font) {
    if (-not (Test-ClipDrawingRoute)) { return (Get-TextCapsRatioRaw $font) }      # PowerShell 7 and a Mac: the font file itself (Text.ps1)
    Add-Type -AssemblyName System.Drawing
    $gp = New-Object Drawing.Drawing2D.GraphicsPath; try { $ff = New-Object Drawing.FontFamily $font } catch { $ff = New-Object Drawing.FontFamily 'Arial' }
    $gp.AddString('H', $ff, 1, 100.0, (New-Object Drawing.PointF 0, 0), [Drawing.StringFormat]::GenericTypographic); $b = $gp.GetBounds(); $gp.Dispose(); $ff.Dispose(); return [double]($b.Height / 100.0)
}
# The largest card that fits: Lines (the title, in capitals, broken on words, at most three), TitlePx (the font size), CapsPx (the height of its capitals), ArtistPx, W, H. $null when none fits.
function Get-FirstFrameCardFit([string]$title, [string]$artist, [string]$font, [double]$maxW, [double]$maxH, [double]$k) {
    if (-not (Test-ClipDrawingRoute)) { return (Get-FirstFrameCardFitRaw $title $artist $font $maxW $maxH $k) }      # PowerShell 7 and a Mac: the font file itself (Text.ps1)
    Add-Type -AssemblyName System.Drawing
    $title = ([string]$title).Trim().ToUpper(); $artist = ([string]$artist).Trim(); if (-not $title) { return $null }
    try { $fam = New-Object Drawing.FontFamily $font } catch { $fam = New-Object Drawing.FontFamily 'Arial' }
    $bmp = New-Object Drawing.Bitmap 4, 4; $g = [Drawing.Graphics]::FromImage($bmp); $sf = [Drawing.StringFormat]::GenericTypographic; $sf.FormatFlags = $sf.FormatFlags -bor [Drawing.StringFormatFlags]::MeasureTrailingSpaces
    try {
        $ratio = Get-TextCapsRatio $font; $pad = $script:CardPad * $k; $inner = $maxW - 2 * $pad
        $measure = { param([string]$s, [double]$px) $f = New-Object Drawing.Font $fam, ([single]$px), ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel); try { return [double]$g.MeasureString($s, $f, 100000, $sf).Width } finally { $f.Dispose() } }
        $aPx = $script:CardArtistMin * $k; $aw = 0.0; if ($artist) { $aw = & $measure $artist $aPx; if ($aw -gt $inner) { return $null } }
        for ($caps = $script:CardCapsMax * $k; $caps -ge $script:CardCapsMin * $k - 0.01; $caps -= 4 * $k) {
            $px = $caps / $ratio; $lines = @(); $cur = ''
            foreach ($wd in ($title -split '\s+' | Where-Object { $_ })) { $try = $(if ($cur) { "$cur $wd" } else { $wd }); if ((& $measure $try $px) -le $inner -or -not $cur) { $cur = $try } else { $lines += $cur; $cur = $wd } }
            if ($cur) { $lines += $cur }
            if ($lines.Count -gt 3) { continue }
            $widest = 0.0; foreach ($l in $lines) { $widest = [Math]::Max($widest, (& $measure $l $px)) }; if ($widest -gt $inner) { continue }
            $lineH = $px * 1.12; $ap = $aPx; if ($artist) { $ap = [Math]::Max($aPx, 0.5 * $px); while ($ap -gt $aPx -and (& $measure $artist $ap) -gt $inner) { $ap -= 2 } }
            $h = 2 * $pad + $lines.Count * $lineH + $(if ($artist) { 0.18 * $px + 1.2 * $ap } else { 0.0 })
            if ($h -le $maxH) { return [pscustomobject]@{ Lines = @($lines); TitlePx = [Math]::Round($px, 1); CapsPx = [Math]::Round($caps, 1); ArtistPx = [Math]::Round($ap, 1); LineH = [Math]::Round($lineH, 1); W = [int](2 * [Math]::Ceiling(([Math]::Max($widest, $(if ($artist) { & $measure $artist $ap } else { 0.0 })) + 2 * $pad) / 2)); H = [int][Math]::Ceiling($h); Font = $font; Artist = $artist } }
        }
        return $null
    } finally { $g.Dispose(); $bmp.Dispose(); $fam.Dispose() }
}
function New-FirstFrameCardPng([string]$path, $fit, $look, [double]$k) {
    if (-not (Test-ClipDrawingRoute)) { return (New-FirstFrameCardPngRaw $path $fit $look $k) }      # PowerShell 7 and a Mac: ffmpeg's drawtext with the same font file (Text.ps1)
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object Drawing.Bitmap ([int]$fit.W), ([int]$fit.H), ([Drawing.Imaging.PixelFormat]::Format32bppArgb); $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.Clear([Drawing.Color]::Transparent)
        $hex = { param([string]$h, [int]$a) $c = [Drawing.ColorTranslator]::FromHtml($h); [Drawing.Color]::FromArgb($a, $c.R, $c.G, $c.B) }
        $r = [int](22 * $k); $d = 2 * $r; $w = [int]$fit.W; $hh = [int]$fit.H; $p = New-Object Drawing.Drawing2D.GraphicsPath
        $p.AddArc(0, 0, $d, $d, 180, 90); $p.AddArc($w - $d - 1, 0, $d, $d, 270, 90); $p.AddArc($w - $d - 1, $hh - $d - 1, $d, $d, 0, 90); $p.AddArc(0, $hh - $d - 1, $d, $d, 90, 90); $p.CloseFigure()
        $br = New-Object Drawing.SolidBrush (& $hex ([string]$look.Ink) 245); $g.FillPath($br, $p); $br.Dispose(); $p.Dispose()
        try { $fam = New-Object Drawing.FontFamily ([string]$fit.Font) } catch { $fam = New-Object Drawing.FontFamily 'Arial' }
        $sf = [Drawing.StringFormat]::GenericTypographic; $sf.Alignment = 'Center'
        $ft = New-Object Drawing.Font $fam, ([single]$fit.TitlePx), ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel); $bt = New-Object Drawing.SolidBrush (& $hex ([string]$look.Paper) 255)
        $y = [double]($script:CardPad * $k); foreach ($l in @($fit.Lines)) { $g.DrawString([string]$l, $ft, $bt, (New-Object Drawing.RectangleF 0, ($y - 0.28 * [double]$fit.TitlePx), $w, (1.7 * [double]$fit.TitlePx)), $sf); $y += [double]$fit.LineH }      # the rectangle is taller than the line, or GDI+ draws nothing; the lettering is moved up by the font's own top room
        if ([string]$fit.Artist) { $fa = New-Object Drawing.Font $fam, ([single]$fit.ArtistPx), ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel); $ba = New-Object Drawing.SolidBrush (& $hex ([string]$look.Accent) 255); $g.DrawString([string]$fit.Artist, $fa, $ba, (New-Object Drawing.RectangleF 0, ($y + 0.18 * [double]$fit.TitlePx - 0.28 * [double]$fit.ArtistPx), $w, (1.7 * [double]$fit.ArtistPx)), $sf); $fa.Dispose(); $ba.Dispose() }
        $ft.Dispose(); $bt.Dispose(); $fam.Dispose(); $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Png)
    } finally { $g.Dispose(); $bmp.Dispose() }
    return $path
}
$script:ArtCoverHold = 3.0
$script:StackBand = 0.30         # 3b: the top band of a STACKED opening, of the frame's height (576 px at 1920), holds the card; his picture sits under it
$script:StackMinHold = 2.0; $script:StackMaxHold = 4.0
$script:ArtCoverHair = 0.25      # of the face box's height, above the box
$script:BarChinSlack = -40.0     # the small card steps aside when the chin is more than this many px (at 1920) from its top: the finder's face box ends lower than the chin as seen (06: 12 percent covered)
function Get-ArtCoverPlan($layout, [int]$W, [int]$H, [double]$from, [bool]$wordsOnTop = $false, [bool]$canHand = $true, [string]$title = '', [string]$artist = '', [string]$font = 'Arial Black') {
    $o = [pscustomobject]@{ Ok = $false; Why = ''; Mode = 'under'; Band = 0; HeadTop = $null; X = 0; Y = 0; Width = 0; Height = 0; From = $from; To = ($from + $script:ArtCoverHold); Handoff = $null; Room = 0; FaceTop = $null; Fit = $null }
    if (-not ([string]$title).Trim()) { $o.Why = 'the song''s name was not established, so there is no song card to show on top (a name is never guessed) and the first frame is as it was'; return $o }
    if ($H -le $W * 1.5) { $o.Why = 'the song card on top is made for tall clips (9:16), so the first frame is as it was'; return $o }
    if (-not $layout -or -not $layout.OwnBand) { $o.Why = 'the faces picture is not used for this clip, so there is no place worked out for the song card and the first frame is as it was'; return $o }
    $k = $H / 1920.0; $two = ([int]$layout.People -eq 2); $z = Get-ClipSafeZone $W $H; $maxW = [double]($W - [Math]::Max(70, $z.Left) - [Math]::Max(70, $z.Right))
    if ($two -or $wordsOnTop) {
        $o.Mode = $(if ($two) { 'two' } else { 'over' }); $o.To = $from + $script:ArtCoverHoldHand; $o.Handoff = [double]$script:ArtCoverHandoff
        if (-not $canHand) { $o.Why = 'the headline of this version is not a cover layer that can come in after the song card, so the first frame is as it was'; return $o }
    }
    if ($two) {
        if (-not $layout.PSObject.Properties['Slot'] -or -not $layout.Slot -or -not $layout.PSObject.Properties['Panels'] -or @($layout.Panels).Count -lt 2) { $o.Why = 'the gap between the two faces was not worked out, so the first frame is as it was'; return $o }
        $top = [Math]::Max([double]$layout.Slot.Top, [double]$layout.Panels[0].Face.Y + [double]$layout.Panels[0].Face.H + $script:ArtCoverGap * $k)
        $bot = [Math]::Min([double]$layout.Slot.Bottom, [double]$layout.Panels[1].Face.Y - $script:ArtCoverGap * $k)
        $room = $bot - $top; $o.Room = [int][Math]::Floor($room); $o.FaceTop = [Math]::Round([double]$layout.Panels[1].Face.Y, 0)
    } else {
        $top = $script:ArtCoverTop * $k
        $pan = $null; if ($layout.PSObject.Properties['Pan']) { $pan = $layout.Pan }
        if (-not $pan -or -not $pan.PSObject.Properties['FaceTop'] -or -not $pan.FaceTop -or [double]$pan.Step -le 0) { $o.Why = 'where his face sits was not worked out for this clip, so the first frame is as it was'; return $o }
        $hold = $(if ($wordsOnTop) { $script:ArtCoverHoldHand } else { $script:ArtCoverHold }); $ft = @($pan.FaceTop); $step = [double]$pan.Step
        $i0 = [Math]::Max(0, [int][Math]::Floor($from / $step)); $i1 = [Math]::Min($ft.Count - 1, [int][Math]::Ceiling(($from + $hold) / $step))
        if ($i1 -lt $i0) { $o.Why = 'where his face sits was not worked out for the first seconds, so the first frame is as it was'; return $o }
        # his HEAD, not the face box: the finder's box starts at the forehead and the hair stands above it (05: the card's foot was 26 px over the box and covered the hair). Hair is
        # allowed 0.25 of the face box's height above the box (the box's height from the eye line: it is the box top plus 0.30 of its height); an estimate, never measured on the hair itself.
        $eye = $null; if ($pan.PSObject.Properties['EyeLine'] -and $pan.EyeLine) { $eye = @($pan.EyeLine) }
        $min = [double]::MaxValue; $boxTop = [double]::MaxValue; for ($i = $i0; $i -le $i1; $i++) { $hair = 0.0; if ($eye -and $i -lt $eye.Count) { $hair = [Math]::Max(0.0, [double]$script:ArtCoverHair * ([double]$eye[$i] - [double]$ft[$i]) / 0.30) }; $min = [Math]::Min($min, [double]$ft[$i] - $hair); $boxTop = [Math]::Min($boxTop, [double]$ft[$i]) }
        $o.FaceTop = [Math]::Round($boxTop, 0); $o.HeadTop = [Math]::Round($min, 0); $bot = $min - $script:ArtCoverGap * $k; $room = $bot - $top; $o.Room = [int][Math]::Floor($room)
    }
    $fit = Get-FirstFrameCardFit $title $artist $font $maxW ([Math]::Max(0.0, $room)) $k
    if (-not $fit -and -not $two) {
        # not even 48 px capitals fit above his head: a STACKED opening. A band of 30 percent of the height holds the card, his whole picture sits under it (scaled, nothing cropped, so his whole face stays in frame), and it goes back to the normal framing at the first cut
        $o.Mode = 'stacked'; $o.Handoff = $null; $o.To = $from + $script:ArtCoverHold; $band = [int](2 * [Math]::Round($script:StackBand * $H / 2)); $roomB = $band - $top - $script:CardPad * $k
        $fitB = Get-FirstFrameCardFit $title $artist $font $maxW $roomB $k
        if ($fitB) { $o.Fit = $fitB; $o.Width = [int]$fitB.W; $o.Height = [int]$fitB.H; $o.X = [int](2 * [Math]::Floor(($W - $fitB.W) / 4)); $o.Y = [int][Math]::Round($top); $o.Band = $band; $o.Room = [int][Math]::Floor($roomB); $o.Ok = $true; return $o }
        $o.Why = ("there is {0:N0} px of room above his head and not even a stacked band of {1:N0} px holds the song card, so the first frame is as it was" -f [Math]::Max(0, $room), $band); return $o
    }
    if (-not $fit) { $o.Why = ("there is {0:N0} px of room{1} and the song card needs about {2:N0} px for capitals of {3:N0} px with the artist under them, so the first frame is as it was" -f [Math]::Max(0, $room), $(if ($two) { ' between the two faces' } else { " under the $([int]$top) px edge, above his head (the face box starts at $([int]$o.FaceTop) px, his head about $([int]$o.HeadTop) px)" }), ((2 * $script:CardPad + 1.30 * $script:CardCapsMin / (Get-TextCapsRatio $font) + 1.2 * $script:CardArtistMin) * $k), ($script:CardCapsMin * $k)); return $o }
    $o.Fit = $fit; $o.Width = [int]$fit.W; $o.Height = [int]$fit.H; $o.X = [int](2 * [Math]::Floor(($W - $fit.W) / 4))
    if ($two) {
        $y = [Math]::Max($top, [Math]::Min([double]$layout.Seam - $fit.H / 2.0, $bot - $fit.H))
        if ($y -gt [double]$layout.Seam -or $y + $fit.H -lt [double]$layout.Seam) { $o.Why = 'the gap between the two faces does not reach the seam, so the first frame is as it was'; return $o }
        $o.Y = [int][Math]::Round($y)
    } else { $o.Y = [int][Math]::Round($top) }
    $o.Ok = $true; return $o
}
# The stacked opening ends at the first cut when that falls 2 to 4 s in (the change of framing hides in the cut), else at 3.0 s, the hold line (W-0470). Times are the graph clock; $cutAts the cuts on it.
function Get-StackedOpeningEnd([double]$from, $cutAts = @()) {
    foreach ($c in @($cutAts | Where-Object { $null -ne $_ } | Sort-Object)) { if ([double]$c -ge $from + $script:StackMinHold -and [double]$c -le $from + $script:StackMaxHold) { return [double]$c } }
    return [double]($from + $script:ArtCoverHold)
}
# Lays the stacked opening over the finished picture from $From to $To: the whole frame scaled to the height under the band (nothing cut off), its sides and the band filled with a darkened soft copy of
# the frame, and the card in the band. At $To it is simply gone, the normal framing underneath: a hard cut. Returns the graph as it was when it cannot be done.
function Add-StackedOpeningToGraph([string]$Graph, [string]$CardRel, [int]$W, [int]$H, [int]$Band, [int]$CardX, [int]$CardY, [double]$From, [double]$To) {
    if (([regex]::Matches($Graph, '\[v\]')).Count -ne 1 -or -not $CardRel) { return $Graph }
    $f = { param([double]$x) $x.ToString('0.###', $script:PicInv) }; $hs = $H - $Band; $dur = [Math]::Max(0.6, $To - $From)
    return $Graph.Replace('[v]', '[stv]') + ";[stv]split=3[sto][stb][stf];[stb]scale=$($W):$($H),boxblur=40:4,eq=brightness=-0.25[stbg];[stf]scale=-2:$($hs)[stfs];[stbg][stfs]overlay=x=(W-w)/2:y=$($Band)[stk];" +
        "movie=$($CardRel):loop=0,setpts=N/30/TB,fps=30,format=rgba,trim=duration=$(& $f $dur),setpts=PTS+$(& $f $From)/TB[stc];[stk][stc]overlay=x=$($CardX):y=$($CardY):eof_action=pass[sts];[sto][sts]overlay=0:0:enable='between(t,$(& $f $From),$(& $f $To))'[v]"
}
# A real cover image (none today). Get-RealCoverImage finds one only when the clip's own notes name a file that is in tools\covers; the app fetches nothing.
# Add-RealCoverToGraph would lay it where the card goes (its height square, at the card's left); with no image it hands the graph back untouched.
function Get-RealCoverImage($meta) {
    if (-not $meta -or -not $meta.PSObject.Properties['coverImage'] -or -not [string]$meta.coverImage) { return $null }
    $f = Join-Path (Join-Path $script:ToolsDir 'covers') ([IO.Path]::GetFileName([string]$meta.coverImage)); if (Test-Path -LiteralPath $f) { return $f }; return $null
}
function Add-RealCoverToGraph([string]$Graph, [string]$ImageFile, $Plan, [double]$From, [double]$To) {
    if (-not $ImageFile -or -not (Test-Path -LiteralPath $ImageFile) -or -not $Plan -or -not $Plan.Ok) { return $Graph }
    $rel = 'work/' + [Guid]::NewGuid().ToString('N') + '.png'; New-Item -ItemType Directory -Force (Join-Path $script:ToolsDir 'work') | Out-Null; Copy-Item -LiteralPath $ImageFile (Join-Path $script:ToolsDir $rel) -Force
    return (Add-ArtCoverToGraph $Graph $rel ([int]$Plan.X) ([int]$Plan.Y) $From $To)
}
# The cover over the finished picture (the graph's single [v]) from $From for the hold, fading out over the last 0.25 s. Returns the graph as it was when it cannot be done.
function Add-ArtCoverToGraph([string]$Graph, [string]$RelPath, [int]$X, [int]$Y, [double]$From, [double]$To) {
    if (([regex]::Matches($Graph, '\[v\]')).Count -ne 1 -or -not $RelPath) { return $Graph }
    $f = { param([double]$x) $x.ToString('0.###', $script:PicInv) }; $dur = [Math]::Max(0.6, $To - $From)
    $src = "movie=$($RelPath):loop=0,setpts=N/30/TB,fps=30,format=rgba,trim=duration=$(& $f $dur),fade=t=out:st=$(& $f ($dur - $script:ArtCoverFade)):d=$(& $f $script:ArtCoverFade):alpha=1,setpts=PTS+$(& $f $From)/TB[arc]"
    return $Graph.Replace('[v]', '[arv]') + ";$src;[arv][arc]overlay=x=$($X):y=$($Y):eof_action=pass[v]"
}
