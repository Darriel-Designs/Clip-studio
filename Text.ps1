# Lettering without System.Drawing: reading a font FILE's own tables to measure text, and the list of typefaces a machine
# has, for the route that has no GDI+ (PowerShell 7 and a Mac; Test-ClipDrawingRoute in Image.ps1 says which). Windows
# PowerShell 5.1 keeps the app's own System.Drawing code, line for line; nothing here runs there unless asked
# (CLIP_IMAGE_ROUTE=raw, used by the checks that compare the two routes).
#
# WHAT GDI+ MEASURES (measured on this PC, Tests\Text-Tests.ps1 holds the comparisons):
#   - Graphics.MeasureString with StringFormat.GenericTypographic is the sum of the glyphs' advance widths at the font's em
#     size, unhinted (the same at every TextRenderingHint), with NO pair kerning; trailing spaces are left out unless
#     MeasureTrailingSpaces is set. So the advance widths (hmtx) through the character map (cmap) give the same width.
#   - A Bold font asked of a family whose only face is lighter than semibold (Anton) is emboldened by GDI+: every glyph
#     that has ink gets ceil(unitsPerEm / 50) more advance, and its outline is that much wider and floor(unitsPerEm / 50)
#     taller (upwards); not when its PANOSE weight is Heavy or more (Archivo Black). A variable font (Bahnschrift)
#     emboldened this way keeps its advances and its height.
#   - GraphicsPath.AddString of 'H' is the outline of the glyph: its box (glyf) is the same box.
#   - FontFamily.GetCellAscent / GetCellDescent are the font's usWinAscent / usWinDescent (OS/2), or its typographic ascender
#     and descender when it sets USE_TYPO_METRICS (fsSelection bit 7); GetEmHeight is its unitsPerEm.
#   - A character the font does not have is measured in another font (GDI+'s fallback); here: the fallback faces below.
# A variable font is read at its DEFAULT instance (the outlines and advances stored in glyf / hmtx; gvar / HVAR are not
# applied), which is what GDI+ itself measures for a family name that is the variable font's own.
# Outlines in CFF (an .otf without glyf) have no stored box: their capital height is the OS/2 sCapHeight instead.
# Dot-sourced by Common.ps1 after Image.ps1. ASCII-only source.

$script:ClipFontSource = @'
using System; using System.IO; using System.Text; using System.Collections.Generic;
namespace ClipStudio {
  // One face of a font file (a .ttf / .otf, or one face of a .ttc collection), read from its own tables.
  public sealed class FontFace {
    public string Path; public int Index;
    public string Family = "", Sub = "", TypoFamily = "", TypoSub = "", Full = "";
    public int Weight = 400; public bool Italic; public bool Variable; public bool Cff;
    public bool App;      // from the app's own Fonts folder, not installed on the machine
    public List<string> Instances = new List<string>();      // a variable font's named instances (fvar), as a typeface list names them
    public int Upm = 1000, WinAscent, WinDescent, TypoAscender, TypoDescender, TypoLineGap, HheaAscender, HheaDescender, HheaLineGap, CapHeight, XHeight, FsSelection, MacStyle, PanoseWeight;
    bool loaded; byte[] d; int numGlyphs, numH; int[] adv; long glyfOff = -1; long locaOff = -1; bool locaLong;
    int[] s4End, s4Start, s4Delta, s4RangeOff; long s4RangeAt; bool symbol; uint[] g12a, g12b, g12g;

    static int U16(byte[] b, long i) { return (b[i] << 8) | b[i + 1]; }
    static int S16(byte[] b, long i) { return (short)((b[i] << 8) | b[i + 1]); }
    static uint U32(byte[] b, long i) { return ((uint)b[i] << 24) | ((uint)b[i + 1] << 16) | ((uint)b[i + 2] << 8) | b[i + 3]; }
    static byte[] ReadAt(FileStream f, long at, int n) { byte[] b = new byte[n]; f.Position = at; int got = 0; while (got < n) { int r = f.Read(b, got, n - got); if (r <= 0) throw new EndOfStreamException(); got += r; } return b; }

    // Every face in the file, with its names and metrics read (outlines and advances are read when first measured).
    public static FontFace[] Open(string path) {
      List<FontFace> o = new List<FontFace>();
      using (FileStream f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
        byte[] h = ReadAt(f, 0, 12);
        if (h[0] == 't' && h[1] == 't' && h[2] == 'c' && h[3] == 'f') {
          int n = (int)U32(h, 8); byte[] offs = ReadAt(f, 12, 4 * n);
          for (int i = 0; i < n; i++) o.Add(Head(f, path, i, U32(offs, 4 * i)));
        } else o.Add(Head(f, path, 0, 0));
      }
      return o.ToArray();
    }
    Dictionary<string, long[]> tables = new Dictionary<string, long[]>();
    long Table(string tag) { long[] t; return tables.TryGetValue(tag, out t) ? t[0] : -1; }
    static FontFace Head(FileStream f, string path, int index, long at) {
      FontFace x = new FontFace(); x.Path = path; x.Index = index;
      byte[] h = ReadAt(f, at, 12); int nt = U16(h, 4); byte[] dir = ReadAt(f, at + 12, 16 * nt);
      for (int i = 0; i < nt; i++) { string tag = Encoding.ASCII.GetString(dir, 16 * i, 4); x.tables[tag] = new long[] { U32(dir, 16 * i + 8), U32(dir, 16 * i + 12) }; }
      long[] t;
      if (x.tables.TryGetValue("head", out t)) { byte[] b = ReadAt(f, t[0], 54); x.Upm = U16(b, 18); if (x.Upm < 16) x.Upm = 1000; x.locaLong = S16(b, 50) == 1; x.MacStyle = U16(b, 44); if ((x.MacStyle & 2) != 0) x.Italic = true; }
      if (x.tables.TryGetValue("hhea", out t)) { byte[] b = ReadAt(f, t[0], 12); x.HheaAscender = S16(b, 4); x.HheaDescender = S16(b, 6); x.HheaLineGap = S16(b, 8); }
      if (x.tables.TryGetValue("OS/2", out t)) {
        byte[] b = ReadAt(f, t[0], (int)Math.Min(t[1], 96)); int ver = U16(b, 0);
        x.Weight = U16(b, 4); if (b.Length >= 42) x.PanoseWeight = b[34]; if (b.Length >= 64) { x.FsSelection = U16(b, 62); if ((x.FsSelection & 1) != 0) x.Italic = true; }
        if (b.Length >= 78) { x.TypoAscender = S16(b, 68); x.TypoDescender = S16(b, 70); x.TypoLineGap = S16(b, 72); x.WinAscent = U16(b, 74); x.WinDescent = U16(b, 76); }
        if (ver >= 2 && b.Length >= 90) { x.XHeight = S16(b, 86); x.CapHeight = S16(b, 88); }
      }
      if (x.WinAscent == 0 && x.tables.TryGetValue("hhea", out t)) { byte[] b = ReadAt(f, t[0], 8); x.WinAscent = S16(b, 4); x.WinDescent = -S16(b, 6); }
      x.Variable = x.tables.ContainsKey("fvar"); x.Cff = !x.tables.ContainsKey("glyf") && (x.tables.ContainsKey("CFF ") || x.tables.ContainsKey("CFF2"));
      List<int> ids = new List<int>();
      if (x.tables.TryGetValue("fvar", out t)) { byte[] b = ReadAt(f, t[0], (int)t[1]); int ao = U16(b, 4), ac = U16(b, 8), asz = U16(b, 10), ic = U16(b, 12), isz = U16(b, 14); for (int i = 0; i < ic; i++) { int at2 = ao + ac * asz + i * isz; if (at2 + 2 <= b.Length) ids.Add(U16(b, at2)); } }
      if (x.tables.TryGetValue("name", out t)) x.Names(ReadAt(f, t[0], (int)t[1]), ids);
      return x;
    }
    void Names(byte[] b, List<int> ids) {
      int n = U16(b, 2), so = U16(b, 4); Dictionary<int, string> win = new Dictionary<int, string>(), winAny = new Dictionary<int, string>(), mac = new Dictionary<int, string>();
      for (int i = 0; i < n; i++) {
        int r = 6 + 12 * i; if (r + 12 > b.Length) break;
        int pid = U16(b, r), eid = U16(b, r + 2), lang = U16(b, r + 4), nid = U16(b, r + 6), len = U16(b, r + 8), off = U16(b, r + 10);
        if (nid != 1 && nid != 2 && nid != 4 && nid != 16 && nid != 17 && !ids.Contains(nid)) continue; if (so + off + len > b.Length) continue;
        if (pid == 3 && (eid == 1 || eid == 0 || eid == 10)) { string s = Encoding.BigEndianUnicode.GetString(b, so + off, len); if (lang == 0x409) win[nid] = s; else if (!winAny.ContainsKey(nid)) winAny[nid] = s; }
        else if (pid == 0) { string s = Encoding.BigEndianUnicode.GetString(b, so + off, len); if (!winAny.ContainsKey(nid)) winAny[nid] = s; }
        else if (pid == 1 && eid == 0 && lang == 0) { StringBuilder s = new StringBuilder(); for (int k = 0; k < len; k++) s.Append((char)b[so + off + k]); mac[nid] = s.ToString(); }
      }
      Family = Pick(1, win, winAny, mac); Sub = Pick(2, win, winAny, mac); Full = Pick(4, win, winAny, mac); TypoFamily = Pick(16, win, winAny, mac); TypoSub = Pick(17, win, winAny, mac);
      foreach (int id in ids) { string nm = Pick(id, win, winAny, mac); if (nm.Length > 0 && !Instances.Contains(nm)) Instances.Add(nm); }
    }
    static string Pick(int id, Dictionary<int, string> a, Dictionary<int, string> b, Dictionary<int, string> c) { string s; if (a.TryGetValue(id, out s) || b.TryGetValue(id, out s) || c.TryGetValue(id, out s)) return s.Trim(); return ""; }

    // ---- the tables that measure: read once, the whole file kept for the outlines' boxes ----
    void Load() {
      if (loaded) return;
      byte[] all = File.ReadAllBytes(Path); d = all; long t;
      t = Table("maxp"); numGlyphs = t >= 0 ? U16(d, t + 4) : 0;
      t = Table("hhea"); numH = t >= 0 ? U16(d, t + 34) : 0;
      adv = new int[Math.Max(numGlyphs, numH)]; t = Table("hmtx");
      if (t >= 0) { int last = 0; for (int i = 0; i < adv.Length; i++) { if (i < numH) last = U16(d, t + 4 * i); adv[i] = last; } }
      glyfOff = Table("glyf"); locaOff = Table("loca");
      t = Table("cmap");
      if (t >= 0) {
        int n = U16(d, t + 2); long best = -1; int bestRank = 0;
        for (int i = 0; i < n; i++) {
          int pid = U16(d, t + 4 + 8 * i), eid = U16(d, t + 6 + 8 * i); long sub = t + U32(d, t + 8 + 8 * i); int fmt = U16(d, sub);
          int rank = 0;
          if (fmt == 12 && (pid == 3 && eid == 10 || pid == 0)) rank = 5;
          else if (fmt == 4 && pid == 3 && eid == 1) rank = 4;
          else if (fmt == 4 && pid == 0) rank = 3;
          else if (fmt == 4 && pid == 3 && eid == 0) rank = 2;
          if (rank > bestRank) { bestRank = rank; best = sub; symbol = (pid == 3 && eid == 0); }
        }
        if (best >= 0 && U16(d, best) == 4) {
          int segX2 = U16(d, best + 6), seg = segX2 / 2; s4End = new int[seg]; s4Start = new int[seg]; s4Delta = new int[seg]; s4RangeOff = new int[seg];
          long e = best + 14, s = e + segX2 + 2, dl = s + segX2, ro = dl + segX2; s4RangeAt = ro;
          for (int i = 0; i < seg; i++) { s4End[i] = U16(d, e + 2 * i); s4Start[i] = U16(d, s + 2 * i); s4Delta[i] = S16(d, dl + 2 * i); s4RangeOff[i] = U16(d, ro + 2 * i); }
        } else if (best >= 0 && U16(d, best) == 12) {
          uint ng = U32(d, best + 12); g12a = new uint[ng]; g12b = new uint[ng]; g12g = new uint[ng];
          for (uint i = 0; i < ng; i++) { long g = best + 16 + 12 * i; g12a[i] = U32(d, g); g12b[i] = U32(d, g + 4); g12g[i] = U32(d, g + 8); }
        }
      }
      loaded = true;
    }
    // The glyph of a character (a Unicode code point); 0 when the font has none.
    public int Glyph(int cp) {
      Load();
      if (g12a != null) { int lo = 0, hi = g12a.Length - 1; while (lo <= hi) { int m = (lo + hi) / 2; if (cp < g12a[m]) hi = m - 1; else if (cp > g12b[m]) lo = m + 1; else return (int)(g12g[m] + (cp - g12a[m])); } return 0; }
      if (s4End == null) return 0;
      if (symbol && cp < 0x100) cp |= 0xF000;
      if (cp > 0xFFFF) return 0;
      for (int i = 0; i < s4End.Length; i++) {
        if (cp > s4End[i]) continue; if (cp < s4Start[i]) return 0;
        if (s4RangeOff[i] == 0) return (cp + s4Delta[i]) & 0xFFFF;
        long at = s4RangeAt + 2 * i + s4RangeOff[i] + 2 * (cp - s4Start[i]); if (at + 1 >= d.Length) return 0;
        int g = U16(d, at); return g == 0 ? 0 : (g + s4Delta[i]) & 0xFFFF;
      }
      return 0;
    }
    public int Advance(int gid) { Load(); if (adv.Length == 0) return 0; return adv[Math.Min(Math.Max(0, gid), adv.Length - 1)]; }
    // The stored box of a glyph's outline { xMin, yMin, xMax, yMax } in font units; null when it has none (a space) or the outlines are CFF.
    public int[] Box(int gid) {
      Load(); if (glyfOff < 0 || locaOff < 0 || gid < 0 || gid >= numGlyphs) return null;
      long a, b; if (locaLong) { a = U32(d, locaOff + 4 * gid); b = U32(d, locaOff + 4 * gid + 4); } else { a = 2L * U16(d, locaOff + 2 * gid); b = 2L * U16(d, locaOff + 2 * gid + 2); }
      if (b <= a) return null; long g = glyfOff + a;
      return new int[] { S16(d, g + 2), S16(d, g + 4), S16(d, g + 6), S16(d, g + 8) };
    }
    // FontFamily.GetCellAscent / GetCellDescent: usWinAscent / usWinDescent, or the typographic ones when the font says to use
    // them (OS/2 fsSelection bit 7, USE_TYPO_METRICS: Anton, Bahnschrift, Inter; measured against GDI+ on 13 faces).
    public int CellAscent { get { return (FsSelection & 0x80) != 0 && TypoAscender > 0 ? TypoAscender : WinAscent; } }
    public int CellDescent { get { return (FsSelection & 0x80) != 0 && TypoAscender > 0 ? -TypoDescender : WinDescent; } }
    public bool HasInk(int gid) { if (Cff) return Advance(gid) > 0; return Box(gid) != null; }
    // How much GDI+'s own emboldening adds, in font units: { to each advance, to the outline's width, to its height }.
    public int[] SynthBold() { if (Variable) return new int[] { 0, (int)Math.Floor(Upm / 50.0), 0 }; return new int[] { (int)Math.Ceiling(Upm / 50.0), (int)Math.Ceiling(Upm / 50.0), (int)Math.Floor(Upm / 50.0) }; }
    public override string ToString() { return Family + " / " + Sub + " (" + Weight + ") " + System.IO.Path.GetFileName(Path) + (Index > 0 ? "#" + Index : ""); }
  }

  // The faces of a set of folders, and the GDI+ way of choosing one for a family name and a weight.
  public static class FontBook {
    public static List<FontFace> Faces = new List<FontFace>();
    public static List<string> Folders = new List<string>();
    public static List<string> Unreadable = new List<string>();
    public static void Add(string folder) { Add(folder, false); }
    public static void Add(string folder, bool app) {
      if (string.IsNullOrEmpty(folder) || Folders.Contains(folder) || !Directory.Exists(folder)) return; Folders.Add(folder);
      string[] files; try { files = Directory.GetFiles(folder); } catch (Exception) { return; }
      Array.Sort(files, StringComparer.OrdinalIgnoreCase);
      foreach (string p in files) {
        string e = System.IO.Path.GetExtension(p).ToLowerInvariant(); if (e != ".ttf" && e != ".otf" && e != ".ttc" && e != ".otc") continue;
        try { foreach (FontFace f in FontFace.Open(p)) { f.App = app; Faces.Add(f); } } catch (Exception) { Unreadable.Add(p); }
      }
    }
    // The family names a typeface list shows: each face's family (name 1), its typographic family (name 16) when it differs,
    // and a variable font's named instances.
    public static string[] Families() {
      List<string> o = new List<string>(); HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
      foreach (FontFace f in Faces) {
        foreach (string n in new string[] { f.Family, f.TypoFamily }) if (n.Length > 0 && seen.Add(n)) o.Add(n);
        // a variable font's named instances, as Windows lists them: the family and the instance's name, the styles "Regular",
        // "Bold" and "Italic" left off,
        // cut to 31 letters (the longest name GDI keeps): "Bahnschrift SemiBold SemiConden"
        string fam = f.TypoFamily.Length > 0 ? f.TypoFamily : f.Family;
        foreach (string inst in f.Instances) { List<string> w = new List<string>(); foreach (string t in inst.Split(' ')) if (t.Length > 0 && t != "Regular" && t != "Bold" && t != "Italic") w.Add(t); string n = w.Count == 0 ? fam : fam + " " + string.Join(" ", w.ToArray()); if (n.Length > 31) n = n.Substring(0, 31); if (seen.Add(n)) o.Add(n); }
      }
      return o.ToArray();
    }
    // The face GDI+ would use for (family, weight), among the faces INSTALLED on the machine (what GDI+ and the subtitle
    // renderer see; the app's own Fonts folder only with withApp): the family's faces by name 1, else by the full name or the typographic family;
    // upright before italic; the weight nearest the one asked. synth: GDI+ emboldens it: asked 200 or more heavier than it is,
    // unless its PANOSE weight already says Heavy or Black (Archivo Black, PANOSE 10, is not emboldened; Impact, 8, is: measured).
    public static FontFace Find(string family, int weight, out bool synth) { return Find(family, weight, false, out synth); }
    public static FontFace Find(string family, int weight, bool withApp, out bool synth) {
      synth = false; if (string.IsNullOrEmpty(family)) return null; family = family.Trim();
      List<FontFace> c = new List<FontFace>();
      foreach (FontFace f in Faces) if ((withApp || !f.App) && string.Equals(f.Family, family, StringComparison.OrdinalIgnoreCase)) c.Add(f);
      if (c.Count == 0) foreach (FontFace f in Faces) if ((withApp || !f.App) && (string.Equals(f.Full, family, StringComparison.OrdinalIgnoreCase) || string.Equals(f.TypoFamily, family, StringComparison.OrdinalIgnoreCase))) c.Add(f);
      if (c.Count == 0) return null;
      FontFace best = null; int bestScore = int.MaxValue;
      foreach (FontFace f in c) { int s = Math.Abs(f.Weight - weight) + (f.Italic ? 10000 : 0) + (f.Weight < weight ? 1 : 0); if (s < bestScore) { bestScore = s; best = f; } }
      synth = weight - best.Weight >= 200 && best.PanoseWeight < 9; return best;
    }
  }

  // Text measured the way GDI+'s MeasureString measures it with GenericTypographic (see the head of Text.ps1).
  public static class TextMeasure {
    public static List<FontFace> Fallbacks = new List<FontFace>();
    static bool Skip(int cp) { return cp == 0x200D || cp == 0x200B || (cp >= 0xFE00 && cp <= 0xFE0F); }      // joiners and variation selectors take no room
    // Each character's pen position (px from the start of the line, one more at the end: the whole width) and the face
    // that draws it. trailing: count trailing white space (MeasureTrailingSpaces); without it they are left out.
    public static double[] Pens(FontFace f, string s, double px, bool synth, bool trailing, List<FontFace> faces, List<int> cps) {
      List<double> o = new List<double>(); double w = 0; int[] sb = synth ? f.SynthBold() : null;
      if (!trailing) s = s.TrimEnd(' ', '\t', (char)0xA0, (char)0x3000);
      for (int i = 0; i < s.Length; i++) {
        int cp = s[i]; if (char.IsHighSurrogate(s[i]) && i + 1 < s.Length && char.IsLowSurrogate(s[i + 1])) { cp = char.ConvertToUtf32(s[i], s[i + 1]); i++; }
        if (Skip(cp)) continue;
        FontFace use = f; int g = f.Glyph(cp);
        // a character beyond the first 65,536 (an emoji) the font lacks is ONE missing glyph of the font itself to GDI+ (measured:
        // the font's .notdef advance, not emboldened); one inside them goes to another font (GDI+'s own font linking is not
        // copied: the fall-back faces below stand in for it, so such widths can differ: Text-Tests and the night 4 report)
        if (g == 0 && cp <= 0xFFFF) foreach (FontFace fb in Fallbacks) { int gg = fb.Glyph(cp); if (gg != 0) { use = fb; g = gg; break; } }
        o.Add(w); if (faces != null) faces.Add(use); if (cps != null) cps.Add(cp);
        w += use.Advance(g) * px / use.Upm; if (sb != null && use == f && g != 0 && f.HasInk(g)) w += sb[0] * px / f.Upm;
      }
      o.Add(w); return o.ToArray();
    }
    // Width in pixels of s set at em size px.
    public static double Width(FontFace f, string s, double px, bool synth, bool trailing) {
      if (f == null || string.IsNullOrEmpty(s)) return 0.0; double[] p = Pens(f, s, px, synth, trailing, null, null); return p[p.Length - 1];
    }
    // The height of a capital H as a part of the em: its outline's box (CFF: the OS/2 capital height).
    public static double CapsEm(FontFace f, bool synth) {
      int g = f.Glyph('H'); int[] b = f.Box(g); double h = b != null ? b[3] - b[1] : f.CapHeight; if (synth) h += f.SynthBold()[2];
      return h / f.Upm;
    }
    // The line a subtitle size stands for, as a part of the em: (cell ascent + cell descent) / unitsPerEm.
    public static double LineEm(FontFace f) { return (f.CellAscent + f.CellDescent) / (double)f.Upm; }
  }

  // The song card's ground: a rectangle with quarter-circle corners of radius r filling (0,0)-(w-1,h-1), as a GraphicsPath of
  // four AddArc calls draws it; a pixel on its edge gets the share of it that is inside (samples x samples points, shifted
  // by offset: -0.5 puts the points round GDI+'s pixel centres) times alpha. BGRA bytes, 4 a pixel, outside (0,0,0,0).
  public static class CardShape {
    public static byte[] Rounded(int w, int h, int r, byte b, byte g, byte rr, int alpha, int samples, double offset) {
      byte[] o = new byte[checked(w * h * 4)]; double x1 = w - 1, y1 = h - 1, rad = Math.Max(0.5, r); int n = Math.Max(1, samples);
      for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int inside = 0;
        for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) {
          double fx = x + (i + 0.5) / n + offset, fy = y + (j + 0.5) / n + offset;
          if (fx < 0 || fy < 0 || fx > x1 || fy > y1) continue;
          double cx = fx < rad ? rad : (fx > x1 - rad ? x1 - rad : fx), cy = fy < rad ? rad : (fy > y1 - rad ? y1 - rad : fy);
          if ((fx - cx) * (fx - cx) + (fy - cy) * (fy - cy) <= rad * rad) inside++;
        }
        if (inside == 0) continue;
        int a = (int)Math.Round(alpha * inside / (double)(n * n)); if (a == 0) continue; int q = (y * w + x) * 4;
        o[q] = b; o[q + 1] = g; o[q + 2] = rr; o[q + 3] = (byte)a;
      }
      return o;
    }
  }
}
'@

# The folders whose typefaces count on this machine: the app's own Fonts folder, then the machine's (Platform.ps1).
function Initialize-ClipFonts {
    if (-not ('ClipStudio.FontBook' -as [type])) { Add-Type -TypeDefinition $script:ClipFontSource }
    if ([ClipStudio.FontBook]::Folders.Count) { return }
    foreach ($d in @(Get-ClipFontDirs)) { [ClipStudio.FontBook]::Add([string]$d, $false) }
    [ClipStudio.FontBook]::Add((Join-Path $PSScriptRoot 'Fonts'), $true)      # listed for the brand (Test-BrandFont); measured only when installed, as GDI+ and the subtitle renderer see them
    # a character the brand's face lacks (inside the first 65,536) is measured, and drawn, in the first of these that has it
    foreach ($n in @('Segoe UI', 'Segoe UI Symbol', 'Arial', 'Microsoft YaHei UI', 'Yu Gothic UI', 'Malgun Gothic', 'Helvetica', 'Apple Symbols', 'PingFang SC', 'Hiragino Sans', 'Arial Unicode MS')) {
        $s = $false; $f = [ClipStudio.FontBook]::Find($n, 400, [ref]$s); if ($f -and -not [ClipStudio.TextMeasure]::Fallbacks.Contains($f)) { [ClipStudio.TextMeasure]::Fallbacks.Add($f) }
    }
}
# The face for a family name at a weight (400 regular, 700 bold) and whether GDI+ would embolden it; $null when the
# machine has no such family (where GDI+'s FontFamily throws).
function Get-ClipFontFace([string]$Family, [int]$Weight = 400) {
    Initialize-ClipFonts; $s = $false; $f = [ClipStudio.FontBook]::Find($Family, $Weight, [ref]$s)
    if (-not $f) { return $null }
    return [pscustomobject]@{ Face = $f; Synth = [bool]$s; Path = $f.Path; Index = $f.Index }
}
# Width in px of a text at em size $Px, as MeasureString with GenericTypographic gives it.
function Measure-ClipText($FontFace, [string]$Text, [double]$Px, [switch]$Trailing) {
    return [double][ClipStudio.TextMeasure]::Width($FontFace.Face, $Text, $Px, [bool]$FontFace.Synth, [bool]$Trailing)
}
# The typeface family names on this machine, from the font files themselves.
function Get-ClipFontFamilies { Initialize-ClipFonts; return @([ClipStudio.FontBook]::Families()) }

# ---------- the six text functions' other route ----------
# Get-CapFontSize, Get-CaptionTextWidth (Reaction-Layers.ps1), Get-TextCapsRatio, Get-FirstFrameCardFit, New-FirstFrameCardPng
# (Reaction-Picture.ps1) and Test-BrandFont (Cover-Design.ps1) hand over to these when Test-ClipDrawingRoute says there is no
# System.Drawing. Each is its old function's arithmetic and fall-back, line for line, with the font file in place of GDI+.
$script:CapRatioRaw = @{}
function Get-CapFontSizeRaw([string]$font, [double]$letterPx) {
    if (-not $script:CapRatioRaw.ContainsKey($font)) {
        $ratio = 0.51      # Arial Black, measured; used when the font cannot be asked (as the old route)
        try {
            $ff = Get-ClipFontFace $font 400
            if ($ff) { $capEm = [ClipStudio.TextMeasure]::CapsEm($ff.Face, $false); $line = [ClipStudio.TextMeasure]::LineEm($ff.Face); if ($capEm -gt 0.3 -and $line -gt 0.5) { $ratio = $capEm / $line } }
        } catch { Add-SilentError $_ }
        $script:CapRatioRaw[$font] = $ratio
    }
    return [int][Math]::Round($letterPx / $script:CapRatioRaw[$font])
}
$script:CapMeterRaw = @{}
function Get-CaptionTextWidthRaw([string]$font, [double]$fs, [string]$text) {
    if (-not $text) { return 0.0 }
    try {
        if (-not $script:CapMeterRaw.ContainsKey($font)) {
            $ff = Get-ClipFontFace $font 400; if (-not $ff) { throw "the typeface '$font' is not on this machine" }
            $script:CapMeterRaw[$font] = @{ F = $ff; Line = [ClipStudio.TextMeasure]::LineEm($ff.Face) }
        }
        $m = $script:CapMeterRaw[$font]; $em = [Math]::Round($fs / $m.Line, 1)
        return [double][ClipStudio.TextMeasure]::Width($m.F.Face, $text, [double][single]$em, $false, $false)
    } catch { Add-SilentError $_; return [double]($text.Length * $fs * 0.42) }
}
# The bold face of a family, else Arial's (where the old code's FontFamily fell back to Arial).
function Get-ClipBoldFaceOrArial([string]$font) {
    $ff = Get-ClipFontFace $font 700; if (-not $ff) { $ff = Get-ClipFontFace 'Arial' 700 }
    if (-not $ff) { throw "neither '$font' nor Arial is on this machine, so the lettering cannot be measured" }
    return $ff
}
function Get-TextCapsRatioRaw([string]$font) { $ff = Get-ClipBoldFaceOrArial $font; return [double][ClipStudio.TextMeasure]::CapsEm($ff.Face, [bool]$ff.Synth) }
function Get-FirstFrameCardFitRaw([string]$title, [string]$artist, [string]$font, [double]$maxW, [double]$maxH, [double]$k) {
    $title = ([string]$title).Trim().ToUpper(); $artist = ([string]$artist).Trim(); if (-not $title) { return $null }
    $ff = Get-ClipBoldFaceOrArial $font
    $ratio = Get-TextCapsRatioRaw $font; $pad = $script:CardPad * $k; $inner = $maxW - 2 * $pad
    $measure = { param([string]$s, [double]$px) return [double][ClipStudio.TextMeasure]::Width($ff.Face, $s, [double][single]$px, [bool]$ff.Synth, $true) }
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
}

# The song card drawn without GDI+: the rounded ground in pixel code (CardShape), then every letter by ffmpeg's drawtext
# from the same font FILE, each at the pen position GDI+ lays it at (TextMeasure.Pens: no kerning, GDI+'s emboldening
# added to the advances), its baseline where DrawString puts it (the line's top plus the font's cell ascent). Where GDI+
# emboldens the face (Anton), each letter gets an outline of its own colour of about 0.01 em, moved right and up by as
# much, so it is about 0.02 em heavier to the right and upwards, as GDI+'s is. drawtext sets a whole-pixel size (the em
# is rounded) and grid-fits with FreeType's hinting, not GDI+'s: the letters are not GDI+'s pixels.
function ConvertFrom-ClipHexColour([string]$h) { $h = ([string]$h).TrimStart('#'); if ($h -notmatch '^[0-9A-Fa-f]{6}$') { $h = 'FFFFFF' }; return @([Convert]::ToByte($h.Substring(0, 2), 16), [Convert]::ToByte($h.Substring(2, 2), 16), [Convert]::ToByte($h.Substring(4, 2), 16)) }
function Invoke-ClipFfmpegIn([string]$Dir, [string[]]$FfArgs) {
    Initialize-ClipPixels; $ff = [ClipStudio.Pixels]::Ffmpeg; if (-not $ff) { $ff = 'ffmpeg' }
    $line = (@($FfArgs | ForEach-Object { [ClipStudio.Pixels]::Quote([string]$_) }) -join ' ')
    $psi = New-Object Diagnostics.ProcessStartInfo $ff, $line; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardOutput = $true; $psi.WorkingDirectory = $Dir
    $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync(); [void]$p.StandardOutput.ReadToEnd(); $p.WaitForExit()
    if ($p.ExitCode -ne 0) { throw "ffmpeg stopped with $($p.ExitCode) drawing lettering: $($errTask.Result.Trim())" }
}
function New-FirstFrameCardPngRaw([string]$path, $fit, $look, [double]$k) {
    Initialize-ClipPixels; Initialize-ClipFonts
    $w = [int]$fit.W; $hh = [int]$fit.H; $r = [int](22 * $k); $ink = ConvertFrom-ClipHexColour ([string]$look.Ink)
    $card = New-Object ClipStudio.Pixels $w, $hh; $card.Bgra = [ClipStudio.CardShape]::Rounded($w, $hh, $r, $ink[2], $ink[1], $ink[0], 245, 16, -0.5)
    $ff = Get-ClipBoldFaceOrArial ([string]$fit.Font)
    $dir = Join-Path (Get-ClipTempDir) ('clip-card-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dir | Out-Null
    try {
        $card.Save((Join-Path $dir 'ground.png'))
        $fonts = @{}; $n = 0; $chain = New-Object Collections.ArrayList; $inv = [Globalization.CultureInfo]::InvariantCulture
        $put = {
            param([string]$text, [double]$px, [double]$top, [string]$colour)
            $faces = New-Object 'Collections.Generic.List[ClipStudio.FontFace]'; $cps = New-Object 'Collections.Generic.List[int]'
            $pens = [ClipStudio.TextMeasure]::Pens($ff.Face, $text, [double][single]$px, [bool]$ff.Synth, $false, $faces, $cps)
            $x0 = ($w - $pens[$pens.Length - 1]) / 2.0
            for ($i = 0; $i -lt $cps.Count; $i++) {
                $cp = $cps[$i]; if ([char]::IsWhiteSpace([char]::ConvertFromUtf32($cp), 0)) { continue }
                $face = $faces[$i]; if (-not $fonts.ContainsKey($face.Path)) { $fonts[$face.Path] = "f$($fonts.Count)$([IO.Path]::GetExtension($face.Path))"; Copy-Item -LiteralPath $face.Path (Join-Path $dir $fonts[$face.Path]) }
                $gf = "g$($script:cardGlyphN).txt"; $script:cardGlyphN++; [IO.File]::WriteAllText((Join-Path $dir $gf), [char]::ConvertFromUtf32($cp), (New-Object Text.UTF8Encoding($false)))
                $base = $top + $face.CellAscent * $px / $face.Upm; $x = $x0 + $pens[$i]; $bw = 0
                if ($ff.Synth -and $face -eq $ff.Face -and -not $face.Variable) { $bw = [int][Math]::Round(0.5 * $face.SynthBold()[1] * $px / $face.Upm) }
                $f = "drawtext=fontfile=$($fonts[$face.Path]):textfile=$($gf):expansion=none:text_shaping=0:fontsize=$(([Math]::Round($px, 3)).ToString($inv)):fontcolor=0x$($colour):x=$(([Math]::Round($x + $bw, 3)).ToString($inv)):y=$(([Math]::Round($base - $bw, 3)).ToString($inv)):y_align=baseline"
                if ($bw -gt 0) { $f += ":borderw=$($bw):bordercolor=0x$($colour)" }
                [void]$chain.Add($f)
            }
        }
        $script:cardGlyphN = 0; $paper = (ConvertFrom-ClipHexColour ([string]$look.Paper) | ForEach-Object { $_.ToString('X2') }) -join ''; $acc = (ConvertFrom-ClipHexColour ([string]$look.Accent) | ForEach-Object { $_.ToString('X2') }) -join ''
        $y = [double]($script:CardPad * $k); foreach ($l in @($fit.Lines)) { & $put ([string]$l) ([double]$fit.TitlePx) ($y - 0.28 * [double]$fit.TitlePx) $paper; $y += [double]$fit.LineH }
        if ([string]$fit.Artist) { & $put ([string]$fit.Artist) ([double]$fit.ArtistPx) ($y + 0.18 * [double]$fit.TitlePx - 0.28 * [double]$fit.ArtistPx) $acc }
        if (-not $chain.Count) { [void]$chain.Add('null') }
        [IO.File]::WriteAllText((Join-Path $dir 'letters.txt'), ($chain -join ",`n"), (New-Object Text.UTF8Encoding($false)))
        $out = Join-Path $dir 'card.png'
        Invoke-ClipFfmpegIn $dir @('-hide_banner', '-loglevel', 'error', '-nostdin', '-y', '-i', 'ground.png', '-/vf', 'letters.txt', '-frames:v', '1', '-update', '1', '-pix_fmt', 'rgba', 'card.png')
        Copy-Item -LiteralPath $out $path -Force
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    return $path
}
