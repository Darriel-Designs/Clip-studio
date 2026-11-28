# Pictures without System.Drawing: the one place the engine reads a picture into plain bytes, measures it, cuts it and
# writes it back, on any machine. System.Drawing.Bitmap does not compile inside Add-Type under PowerShell 7 and does not
# exist on a Mac, so the picture code there goes through ffmpeg (which the app already ships and calls): ffmpeg decodes a
# picture or a frame into raw BGRA bytes through a pipe, the C# below works on those bytes, and ffmpeg encodes them again.
#
# TWO ROUTES, ONE ANSWER EACH (Test-ClipDrawingRoute):
#   Windows PowerShell 5.1   the app's own System.Drawing code, exactly as before this file existed. Nothing in it changed.
#   PowerShell 7, a Mac      this file. Same names (ClipStudio.PictureMath, ClipStudio.LineLight), same arithmetic.
# Why two: a PNG decodes to the same bytes either way (measured: 0 of 8,294,400 pixels differ on a 4K frame), but a JPEG
# does not: GDI+ and ffmpeg decode it differently (measured on the same 4K frame: up to 3 of 255 per channel, on 27
# percent of pixels, with the flags below; up to 33 without them). The engine reads JPEG frames in four places, so one
# route everywhere would move numbers on the app that runs today. CLIP_IMAGE_ROUTE=raw forces this route under 5.1 too
# (for the checks that compare the two routes, and for making a clip with it), and nothing else reads that variable.
#
# Measuring and drawing TEXT is Text.ps1 (the font files' own tables, and ffmpeg's drawtext), on the same two routes.
# Dot-sourced by Common.ps1 after Platform.ps1. ASCII-only source.

function Test-ClipDrawingRoute {
    if ([string]$env:CLIP_IMAGE_ROUTE -eq 'raw') { return $false }
    return ($PSVersionTable.PSEdition -ne 'Core')
}

$script:ClipPixelsSource = @'
using System; using System.IO; using System.Text; using System.Diagnostics;
namespace ClipStudio {
  // A picture as plain bytes: Width x Height pixels, 4 bytes each in the order blue, green, red, alpha, row after row with
  // no padding (stride = 4 * Width). Read by ffmpeg (raw frames through a pipe) and written by it (from a temp file); nothing here uses System.Drawing,
  // so it compiles and runs the same under Windows PowerShell 5.1, PowerShell 7 on Windows and PowerShell 7 on a Mac.
  public sealed class Pixels {
    public int Width; public int Height; public byte[] Bgra;
    public static string Ffmpeg;          // the ffmpeg to run; null or missing: "ffmpeg" found on the PATH
    public static string Ffprobe;         // the ffprobe beside it (only asked when a picture's header cannot be read)
    public static bool ThroughFile;       // false (the default): raw frames through a pipe; true: through a temp file (measured, not used)
    public static int Starts;             // how many ffmpeg / ffprobe processes this class started (for the speed measurement)
    public Pixels(int w, int h) { if (w < 1 || h < 1) throw new ArgumentException("a picture of " + w + " x " + h); Width = w; Height = h; Bgra = new byte[checked(w * h * 4)]; }
    public Pixels(int w, int h, byte b, byte g, byte r, byte a) : this(w, h) { for (int i = 0; i < Bgra.Length; i += 4) { Bgra[i] = b; Bgra[i + 1] = g; Bgra[i + 2] = r; Bgra[i + 3] = a; } }

    // ---- the size of a picture file, read from its header (PNG, JPEG, GIF, BMP); null when it is none of those ----
    public static int[] SizeOf(string path) {
      using (FileStream f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
        byte[] h = new byte[32]; int n = f.Read(h, 0, 32); if (n < 10) return null;
        if (n >= 24 && h[0] == 0x89 && h[1] == 0x50 && h[2] == 0x4E && h[3] == 0x47) return new int[] { Be32(h, 16), Be32(h, 20) };
        if (h[0] == 0x47 && h[1] == 0x49 && h[2] == 0x46) return new int[] { h[6] | (h[7] << 8), h[8] | (h[9] << 8) };
        if (n >= 26 && h[0] == 0x42 && h[1] == 0x4D) { int w = h[18] | (h[19] << 8) | (h[20] << 16) | (h[21] << 24), hh = h[22] | (h[23] << 8) | (h[24] << 16) | (h[25] << 24); return new int[] { w, Math.Abs(hh) }; }
        if (h[0] == 0xFF && h[1] == 0xD8) {
          f.Position = 2;
          while (true) {
            int b = f.ReadByte(); if (b < 0) return null; if (b != 0xFF) continue;
            int m = f.ReadByte(); while (m == 0xFF) m = f.ReadByte(); if (m < 0) return null;
            if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) continue;
            int l1 = f.ReadByte(), l2 = f.ReadByte(); if (l2 < 0) return null; int len = (l1 << 8) | l2;
            if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
              byte[] s = new byte[5]; if (f.Read(s, 0, 5) < 5) return null;
              return new int[] { (s[3] << 8) | s[4], (s[1] << 8) | s[2] };
            }
            f.Position += len - 2;
          }
        }
        return null;
      }
    }
    static int Be32(byte[] b, int i) { return (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]; }

    // ---- reading: the first frame of a picture or a video, as BGRA ----
    public static Pixels Read(string path) {
      if (!File.Exists(path)) throw new FileNotFoundException("no picture at " + path, path);
      int[] s = null; try { s = SizeOf(path); } catch (IOException) { s = null; }
      if (s == null || s[0] < 1 || s[1] < 1) s = Probe(path);
      Pixels p = new Pixels(s[0], s[1]);
      string[] a = { "-hide_banner", "-loglevel", "error", "-nostdin", "-noautorotate", "-idct", "int", "-i", path, "-frames:v", "1", "-sws_flags", "bilinear+accurate_rnd+full_chroma_int", "-f", "rawvideo", "-pix_fmt", "bgra" };
      byte[] raw = ThroughFile ? RunToFile(a) : Run(Tool(Ffmpeg, "ffmpeg"), Concat(a, "pipe:1"));
      if (raw.Length != p.Bgra.Length) throw new InvalidDataException("ffmpeg gave " + raw.Length + " bytes for a " + s[0] + " x " + s[1] + " picture: " + path);
      p.Bgra = raw; return p;
    }
    // ---- reading once per run: the picture measures ask about the same frames again and again (Get-SongArtBox reads each of
    // its two frames up to three times), so they share one decoded copy. Keyed by the file's full path, length and time of
    // last writing (a frame written again is read again); the most recently used kept up to CacheBytes. The copy is SHARED:
    // only what reads a picture and never changes it may ask for it this way (PictureMath and LineLight below).
    public static long CacheBytes = 400L * 1024 * 1024;
    public static int CacheHits, CacheMisses;
    static System.Collections.Generic.List<string> cacheKeys = new System.Collections.Generic.List<string>();
    static System.Collections.Generic.Dictionary<string, Pixels> cache = new System.Collections.Generic.Dictionary<string, Pixels>();
    public static Pixels ReadShared(string path) {
      if (CacheBytes <= 0) return Read(path);
      FileInfo fi = new FileInfo(path); if (!fi.Exists) throw new FileNotFoundException("no picture at " + path, path);
      string key = fi.FullName.ToLowerInvariant() + "|" + fi.Length + "|" + fi.LastWriteTimeUtc.Ticks; Pixels p;
      lock (cache) { if (cache.TryGetValue(key, out p)) { cacheKeys.Remove(key); cacheKeys.Add(key); CacheHits++; return p; } }
      p = Read(path);
      lock (cache) {
        CacheMisses++; cache[key] = p; cacheKeys.Remove(key); cacheKeys.Add(key); long used = 0; foreach (Pixels q in cache.Values) used += q.Bgra.Length;
        while (used > CacheBytes && cacheKeys.Count > 1) { string old = cacheKeys[0]; cacheKeys.RemoveAt(0); used -= cache[old].Bgra.Length; cache.Remove(old); }
      }
      return p;
    }
    public static void ClearCache() { lock (cache) { cache.Clear(); cacheKeys.Clear(); } }
    // The size of the first video stream, asked of ffprobe.
    public static int[] Probe(string path) {
      string probe = Ffprobe; if (string.IsNullOrEmpty(probe) || !File.Exists(probe)) { string ff = Tool(Ffmpeg, "ffmpeg"); string dir = Path.GetDirectoryName(ff); string name = Path.GetFileName(ff).Replace("ffmpeg", "ffprobe"); probe = string.IsNullOrEmpty(dir) ? name : Path.Combine(dir, name); }
      string o = Encoding.ASCII.GetString(Run(probe, new string[] { "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0:s=x", path })).Trim();
      string[] wh = o.Split('\n')[0].Trim().Split('x'); int w, h;
      if (wh.Length < 2 || !int.TryParse(wh[0], out w) || !int.TryParse(wh[1], out h)) throw new InvalidDataException("ffprobe could not tell the size of " + path + " (" + o + ")");
      return new int[] { w, h };
    }

    // ---- writing: a PNG (with its alpha), a JPEG or anything else ffmpeg writes from one frame ----
    public void Save(string path) {
      // The bytes go to ffmpeg through a temp file, not its standard input: Windows PowerShell 5.1's .NET writes the console's
      // UTF-8 mark (EF BB BF) into a child's standard input before anything else, which moved every pixel by three bytes (measured).
      string raw = Path.Combine(Path.GetTempPath(), "clip-pixels-" + Guid.NewGuid().ToString("N") + ".raw");
      string[] a = { "-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", Width + "x" + Height, "-i", raw, "-frames:v", "1", "-update", "1" };
      string ext = Path.GetExtension(path).ToLowerInvariant();
      if (ext == ".jpg" || ext == ".jpeg") a = Concat(Concat(a, "-q:v"), "2");
      try { File.WriteAllBytes(raw, Bgra); Run(Tool(Ffmpeg, "ffmpeg"), Concat(a, path)); } finally { try { File.Delete(raw); } catch (IOException) { } }
      if (!File.Exists(path)) throw new IOException("ffmpeg wrote no picture at " + path);
    }

    // ---- plain pixel work ----
    public Pixels Crop(int x, int y, int w, int h) {
      if (x < 0 || y < 0 || w < 1 || h < 1 || x + w > Width || y + h > Height) throw new ArgumentOutOfRangeException("crop " + x + "," + y + " " + w + "x" + h + " of " + Width + "x" + Height);
      Pixels o = new Pixels(w, h); for (int r = 0; r < h; r++) Buffer.BlockCopy(Bgra, ((y + r) * Width + x) * 4, o.Bgra, r * w * 4, w * 4); return o;
    }
    // Copies the rows [fromY, fromY + rows) of src, whole width, into this picture at (0, toY); what falls outside is left out.
    public void PasteRows(Pixels src, int fromY, int rows, int toY) {
      int w = Math.Min(Width, src.Width) * 4;
      for (int r = 0; r < rows; r++) { int sy = fromY + r, dy = toY + r; if (sy < 0 || sy >= src.Height || dy < 0 || dy >= Height) continue; Buffer.BlockCopy(src.Bgra, sy * src.Width * 4, Bgra, dy * Width * 4, w); }
    }
    // The box of what was drawn on a see-through picture: the first and last column (every step-th from 0) and row where a
    // pixel's alpha is over the given level, as { x0, y0, x1, y1 }; null when nothing is.
    public int[] AlphaBounds(int step, int over) {
      int x0 = Width, y0 = Height, x1 = -1, y1 = -1;
      for (int y = 0; y < Height; y++) { int row = y * Width * 4; for (int x = 0; x < Width; x += step) { if (Bgra[row + x * 4 + 3] > over) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; } } }
      return x1 < 0 ? null : new int[] { x0, y0, x1, y1 };
    }
    public int[] Pixel(int x, int y) { int i = (y * Width + x) * 4; return new int[] { Bgra[i + 2], Bgra[i + 1], Bgra[i], Bgra[i + 3] }; }      // R, G, B, A

    // Two pictures compared pixel by pixel: [0] the largest difference in any channel, [1] how many pixels differ at all,
    // [2] the channel (0 B, 1 G, 2 R, 3 A) of the largest difference. Different sizes: { 256, -1, -1 }.
    public static int[] Compare(Pixels a, Pixels b) {
      if (a.Width != b.Width || a.Height != b.Height) return new int[] { 256, -1, -1 };
      int max = 0, n = 0, ch = -1;
      for (int i = 0; i < a.Bgra.Length; i += 4) { bool d = false; for (int c = 0; c < 4; c++) { int v = Math.Abs(a.Bgra[i + c] - b.Bgra[i + c]); if (v > 0) d = true; if (v > max) { max = v; ch = c; } } if (d) n++; }
      return new int[] { max, n, ch };
    }

    // A square picture with rounded corners: src (repeated if it is smaller, as a texture brush did) inside a square of
    // size x size whose corners are quarter circles of diameter d = max(2, 2 * round); outside it see-through. A pixel on
    // the edge gets the share of it that is inside (samples x samples points per pixel, shifted by offset) as its alpha;
    // its colour is the picture's own, rounded through alpha. What is outside is (0, 0, 0) with alpha 0.
    public static Pixels RoundedTile(Pixels src, int size, int round, int samples, double offset) {
      Pixels o = new Pixels(size, size);      // see-through black: what a cleared Color.Transparent picture saved as PNG reads back as
      double d = Math.Max(2, 2 * round), r = d / 2.0, hi = size - r; int n = Math.Max(1, samples);
      for (int y = 0; y < size; y++) for (int x = 0; x < size; x++) {
        int inside = 0;
        bool easy = (x >= r + 1 && x + 1 <= hi - 1) || (y >= r + 1 && y + 1 <= hi - 1);
        if (easy && x >= 1 && y >= 1 && x + 1 <= size - 1 && y + 1 <= size - 1) inside = n * n;
        else for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) {
          double fx = x + (i + 0.5) / n + offset, fy = y + (j + 0.5) / n + offset;
          if (fx < 0 || fy < 0 || fx > size || fy > size) continue;
          double cx = fx < r ? r : (fx > hi ? hi : fx), cy = fy < r ? r : (fy > hi ? hi : fy);
          if ((fx - cx) * (fx - cx) + (fy - cy) * (fy - cy) <= r * r) inside++;
        }
        if (inside == 0) continue;
        int a = (int)Math.Round(255.0 * inside / (n * n)); int q = (y * size + x) * 4, sq = ((y % src.Height) * src.Width + (x % src.Width)) * 4;
        for (int c = 0; c < 3; c++) o.Bgra[q + c] = a == 255 ? src.Bgra[sq + c] : (byte)(((src.Bgra[sq + c] * a + 127) / 255) * 255 / a);      // an edge pixel's colour as GDI+ leaves it: kept premultiplied by its alpha, then divided back
        o.Bgra[q + 3] = (byte)a;
      }
      return o;
    }

    // ---- running ffmpeg ----
    static string Tool(string given, string name) {
      if (!string.IsNullOrEmpty(given) && File.Exists(given)) return given;
      string exe = Path.DirectorySeparatorChar == '\\' ? name + ".exe" : name;
      foreach (string d in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator)) { try { string c = Path.Combine(d.Trim(), exe); if (d.Trim().Length > 0 && File.Exists(c)) return c; } catch (ArgumentException) { } }
      throw new FileNotFoundException(name + " was not found (it is what reads and writes pictures without System.Drawing)");
    }
    static string[] Concat(string[] a, string b) { string[] o = new string[a.Length + 1]; Array.Copy(a, o, a.Length); o[a.Length] = b; return o; }
    // One argument as the command line carries it (the rules both Windows and .NET on a Mac split a line by).
    public static string Quote(string s) {
      if (s.Length > 0 && s.IndexOfAny(new char[] { ' ', '\t', '"' }) < 0) return s;
      StringBuilder b = new StringBuilder("\""); int bs = 0;
      foreach (char c in s) { if (c == '\\') { bs++; continue; } if (c == '"') { b.Append('\\', bs * 2 + 1); b.Append('"'); } else { b.Append('\\', bs); b.Append(c); } bs = 0; }
      b.Append('\\', bs * 2); b.Append('"'); return b.ToString();
    }
    // Runs a program and returns what it wrote to its standard output (read on a thread of its own while its errors drain).
    public static byte[] Run(string exe, string[] args) {
      StringBuilder line = new StringBuilder(); foreach (string a in args) { if (line.Length > 0) line.Append(' '); line.Append(Quote(a)); }
      ProcessStartInfo psi = new ProcessStartInfo(exe, line.ToString());
      psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
      StringBuilder err = new StringBuilder();
      using (Process p = new Process()) {
        p.StartInfo = psi; p.ErrorDataReceived += delegate (object o, DataReceivedEventArgs e) { if (e.Data != null) lock (err) err.AppendLine(e.Data); };
        p.Start(); Starts++; p.BeginErrorReadLine();
        MemoryStream outp = new MemoryStream();
        System.Threading.Thread reader = new System.Threading.Thread(delegate () { p.StandardOutput.BaseStream.CopyTo(outp, 1 << 16); });
        reader.Start();
        reader.Join(); p.WaitForExit();
        if (p.ExitCode != 0) { string e2; lock (err) e2 = err.ToString().Trim(); throw new InvalidOperationException(Path.GetFileName(exe) + " stopped with " + p.ExitCode + ": " + e2); }
        return outp.ToArray();
      }
    }
    static byte[] RunToFile(string[] a) {
      string tmp = Path.Combine(Path.GetTempPath(), "clip-pixels-" + Guid.NewGuid().ToString("N") + ".raw");
      try { Run(Tool(Ffmpeg, "ffmpeg"), Concat(Concat(a, "-y"), tmp)); return File.ReadAllBytes(tmp); }
      finally { try { File.Delete(tmp); } catch (IOException) { } }
    }
  }
  // The picture measures of Reaction-Picture.ps1 (PictureMath) and Understand-Recording.ps1 (LineLight), moved onto a
  // Pixels buffer. The arithmetic is the old code's, line for line: only where a pixel's blue, green and red are read from
  // changed (a row of the buffer, 4 bytes a pixel, instead of a row System.Drawing locked, 3 bytes a pixel).
  public static class RawPictureMath {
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
    public static int[] ArtBox(Pixels bmp, int px, int py, int pw, int ph) {
      int W = bmp.Width, H = bmp.Height; if (py < 40) return null; byte[] d = bmp.Bgra;
      int cx = px + pw / 2; int reach = (int)(H * 0.45); int x0 = Math.Max(0, cx - reach), x1 = Math.Min(W, cx + reach); int ww = x1 - x0; if (ww < 80) return null;
      byte[] g = new byte[ww * py];
      for (int y = 0; y < py; y++) { int r0 = y * W * 4; for (int x = 0; x < ww; x++) { int p = r0 + (x0 + x) * 4; g[y * ww + x] = (byte)((d[p] * 114 + d[p + 1] * 587 + d[p + 2] * 299) / 1000); } }
      bool[] m = new bool[ww * py];
      for (int y = 1; y < py - 1; y++) {
        for (int x = 1; x < ww - 1; x++) { int gr = Math.Abs(g[y * ww + x + 1] - g[y * ww + x - 1]) + Math.Abs(g[(y + 1) * ww + x] - g[(y - 1) * ww + x]); m[y * ww + x] = gr > 20; }
      }
      int near = py - (int)(H * 0.22); int bestA = -1, bestB = -1, st = -1;
      for (int y = 0; y <= py; y++) {
        bool on = false; if (y < py) { int c = 0; for (int x = 0; x < ww; x++) if (m[y * ww + x]) c++; on = c > ww * 0.07; }
        if (on && st < 0) st = y;
        if (!on && st >= 0) { if (y >= near && y - st > bestB - bestA) { bestA = st; bestB = y; } st = -1; }
      }
      if (bestA < 0 || bestB - bestA < 64) return null;
      int mid = cx - x0; bool[] col = new bool[ww];
      for (int x = 0; x < ww; x++) { int c = 0; for (int y = bestA; y < bestB; y++) if (m[y * ww + x]) c++; col[x] = c > (bestB - bestA) * 0.10; }
      int a = mid, b = mid; int gap = 0;
      while (a > 0) { if (col[a - 1]) { a--; gap = 0; } else if (gap < 12 && a > 1) { gap++; a--; } else break; } a += gap; gap = 0;
      while (b < ww - 1) { if (col[b + 1]) { b++; gap = 0; } else if (gap < 12 && b < ww - 2) { gap++; b++; } else break; } b -= gap;
      int ra = bestA, rb = bestB; gap = 0;
      while (ra > 1) { int c = 0; for (int x = a; x <= b; x++) if (m[(ra - 1) * ww + x]) c++; if (c > (b - a + 1) * 0.05) { ra--; gap = 0; } else if (gap < 6) { gap++; ra--; } else break; } ra += gap; gap = 0;
      while (rb < py - 1) { int c = 0; for (int x = a; x <= b; x++) if (m[rb * ww + x]) c++; if (c > (b - a + 1) * 0.05) { rb++; gap = 0; } else if (gap < 6) { gap++; rb++; } else break; } rb -= gap;
      bestA = ra; bestB = rb;
      int bw = b - a + 1, bh = bestB - bestA; if (bw < 64 || bh < 64) return null;
      double ratio = bw / (double)bh; if (ratio < 0.75 || ratio > 1.34) return null;
      if (bh < bw) { int c = (bestA + bestB) / 2; bestA = Math.Max(0, Math.Min(py - 2 - bw, c - bw / 2)); bh = bw; }
      else if (bw < bh) { int c = (a + b) / 2; a = Math.Max(0, Math.Min(ww - bh, c - bh / 2)); bw = bh; }
      return new int[] { x0 + a, bestA, bw, bh };
    }
    public static int[] ArtBoxBeside(Pixels bmp, int px, int py, int pw, int ph) {
      int W = bmp.Width, H = bmp.Height; byte[] d = bmp.Bgra;
      int y0 = Math.Max(0, py - (int)(H * 0.06)), y1 = Math.Min(H, py + (int)(H * 0.12)), x0 = Math.Max(0, px - (int)(H * 0.08)), x1 = Math.Min(W, px + pw);
      int hh = y1 - y0, ww = x1 - x0; if (hh < 100 || ww < 200) return null;
      byte[] g = new byte[ww * hh];
      for (int y = 0; y < hh; y++) { int r0 = (y0 + y) * W * 4; for (int x = 0; x < ww; x++) { int p = r0 + (x0 + x) * 4; g[y * ww + x] = (byte)((d[p] * 114 + d[p + 1] * 587 + d[p + 2] * 299) / 1000); } }
      bool[] m = new bool[ww * hh];
      for (int y = 1; y < hh - 1; y++) for (int x = 1; x < ww - 1; x++) m[y * ww + x] = Math.Abs(g[y * ww + x + 1] - g[y * ww + x - 1]) + Math.Abs(g[(y + 1) * ww + x] - g[(y - 1) * ww + x]) > 20;
      int[] col = new int[ww]; for (int x = 0; x < ww; x++) { int c = 0; for (int y = 0; y < hh; y++) if (m[y * ww + x]) c++; col[x] = c; }
      int gapMax = (int)(H * 0.011), minS = (int)(H * 0.04), maxS = (int)(H * 0.22), rowGap = (int)(H * 0.007), st = -1, last = -1;
      for (int x = 0; x <= ww; x++) {
        bool on = x < ww && col[x] >= 3;
        if (on) { if (st < 0) st = x; last = x; }
        if (st >= 0 && (x == ww || (!on && x - last > gapMax))) {
          int a = st, b = last; st = -1; int bw = b - a + 1; if (bw < minS) continue; if (bw > maxS) return null;
          int bestA = 0, bestB = 0, s = -1, lastOn = -1;
          for (int y = 0; y <= hh; y++) {
            bool r = false; if (y < hh) { int c = 0; for (int xx = a; xx <= b; xx++) if (m[y * ww + xx]) c++; r = c > bw * 0.02; }
            if (r) { if (s < 0) s = y; lastOn = y; }
            else if (s >= 0 && (y - lastOn > rowGap || y == hh)) { if (lastOn + 1 - s > bestB - bestA) { bestA = s; bestB = lastOn + 1; } s = -1; }
          }
          int bh = bestB - bestA; if (bh < minS) continue;
          double ratio = bw / (double)bh; if (ratio < 0.8 || ratio > 1.25) continue;
          int near = 0; for (int y = bestA; y < bestB; y++) for (int xx = Math.Min(ww - 1, b + gapMax); xx < ww; xx++) if (m[y * ww + xx]) near++;
          if (near < 40) continue;
          int side = Math.Max(bw, bh), cx = (a + b) / 2, cy = (bestA + bestB) / 2;
          return new int[] { x0 + Math.Max(0, cx - side / 2), y0 + Math.Max(0, cy - side / 2), side, side };
        }
      }
      return null;
    }
    public static double BoxChange(Pixels A, Pixels B, int x, int y, int w, int h) {
      if (A.Width != B.Width || A.Height != B.Height) return 255; double s = 0; int c = 0;
      for (int yy = y; yy < Math.Min(A.Height, y + h); yy += 4) for (int xx = x; xx < Math.Min(A.Width, x + w); xx += 4) { if (xx < 0 || yy < 0) throw new ArgumentOutOfRangeException("x", "a pixel outside the picture");      /* what GetPixel did with it */ int i = (yy * A.Width + xx) * 4; s += Math.Abs(A.Bgra[i + 2] - B.Bgra[i + 2]) + Math.Abs(A.Bgra[i + 1] - B.Bgra[i + 1]) + Math.Abs(A.Bgra[i] - B.Bgra[i]); c += 3; }
      return c > 0 ? s / c : 255;
    }
    public static double[] LineLight(Pixels bmp, int[] boxes) {
      int W = bmp.Width, H = bmp.Height; byte[] d = bmp.Bgra;
      int n = boxes.Length / 4; double[] o = new double[n];
      for (int i = 0; i < n; i++) {
        int x0 = Math.Max(0, boxes[i * 4]), y0 = Math.Max(0, boxes[i * 4 + 1]); int x1 = Math.Min(W, x0 + boxes[i * 4 + 2]), y1 = Math.Min(H, y0 + boxes[i * 4 + 3]);
        int[] hist = new int[256]; int c = 0;
        for (int y = y0; y < y1; y++) { int r0 = y * W * 4; for (int x = x0; x < x1; x++) { int p = r0 + x * 4; hist[(d[p] * 114 + d[p + 1] * 587 + d[p + 2] * 299) / 1000]++; c++; } }
        int need = Math.Max(1, c / 10), acc = 0, v = 255; for (; v > 0; v--) { acc += hist[v]; if (acc >= need) break; }
        o[i] = c > 0 ? v : 0;
      }
      return o;
    }
  }
}
'@
$script:ClipPixelsForward = @'
namespace ClipStudio {
  // PowerShell 7 and a Mac: the classes Reaction-Picture.ps1 and Understand-Recording.ps1 compile with System.Drawing under
  // Windows PowerShell 5.1, with the same names and the same calls, reading their pictures through Pixels.
  public static class PictureMath {
    public static double[] ColumnSeams(byte[] raw, int w, int h, int n) { return RawPictureMath.ColumnSeams(raw, w, h, n); }
    public static double[] RowSeams(byte[] raw, int w, int h, int n) { return RawPictureMath.RowSeams(raw, w, h, n); }
    public static double[][] Movement(byte[] raw, int w, int h) { return RawPictureMath.Movement(raw, w, h); }
    public static int[] ArtBox(string path, int px, int py, int pw, int ph) { return RawPictureMath.ArtBox(Pixels.ReadShared(path), px, py, pw, ph); }
    public static int[] ArtBoxBeside(string path, int px, int py, int pw, int ph) { return RawPictureMath.ArtBoxBeside(Pixels.ReadShared(path), px, py, pw, ph); }
    public static double BoxChange(string pathA, string pathB, int x, int y, int w, int h) { return RawPictureMath.BoxChange(Pixels.ReadShared(pathA), Pixels.ReadShared(pathB), x, y, w, h); }
  }
}
'@
$script:ClipLineLightForward = @'
namespace ClipStudio {
  public static class LineLight {
    public static double[] Of(string path, int[] boxes) { return RawPictureMath.LineLight(Pixels.ReadShared(path), boxes); }
  }
}
'@

# Compiles the picture code once (with the two classes of the same names as the old ones when this route is the one used)
# and tells it which ffmpeg to run. Cheap after the first call.
function Initialize-ClipPixels {
    if (-not ('ClipStudio.Pixels' -as [type])) {
        $src = $script:ClipPixelsSource
        if (-not (Test-ClipDrawingRoute)) {      # the old names, each only when System.Drawing's class of that name was not compiled first
            if (-not ('ClipStudio.PictureMath' -as [type])) { $src = $src + "`n" + $script:ClipPixelsForward }
            if (-not ('ClipStudio.LineLight' -as [type])) { $src = $src + "`n" + $script:ClipLineLightForward }
        }
        Add-Type -TypeDefinition $src
    }
    if (-not [ClipStudio.Pixels]::Ffmpeg -and (Get-Command Get-ClipFfmpeg -ErrorAction SilentlyContinue)) {
        $ff = Get-ClipFfmpeg
        if ($ff) { [ClipStudio.Pixels]::Ffmpeg = $ff; $pr = Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe'); if (Test-Path -LiteralPath $pr) { [ClipStudio.Pixels]::Ffprobe = $pr } }
    }
}
# A picture file as Pixels (BGRA bytes, Width, Height).
function Read-ClipPixels([string]$Path) { Initialize-ClipPixels; return [ClipStudio.Pixels]::Read($Path) }
# The width and height of a picture file. The System.Drawing route opens it as the app always did; the other reads the
# header (PNG, JPEG, GIF, BMP) and asks ffprobe only for anything else.
function Get-ClipImageSize([string]$Path) {
    if (Test-ClipDrawingRoute) {
        Add-Type -AssemblyName System.Drawing
        $img = [Drawing.Image]::FromFile($Path); try { return @([int]$img.Width, [int]$img.Height) } finally { $img.Dispose() }
    }
    Initialize-ClipPixels; $s = [ClipStudio.Pixels]::SizeOf($Path); if (-not $s) { $s = [ClipStudio.Pixels]::Probe($Path) }
    return @([int]$s[0], [int]$s[1])
}
