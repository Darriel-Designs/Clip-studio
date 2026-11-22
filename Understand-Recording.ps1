# Understands a whole recording BEFORE any clip is nominated, and keeps what it found in one file:
#     <the recording's clips folder>\understanding.json      (Get-RecordingClipsFolder in Common.ps1 says where)
# The moment finder reads it for Reactions recordings; later steps (captions from the creator's voice only, lyrics
# as their own layer, the song card, the written headline) read the same file. It is made once per recording and
# made again only when the recording itself changes, or when asked.
#
# How to use it:
#     . .\Common.ps1; . .\Understand-Recording.ps1
#     $u = Get-RecordingUnderstanding 'D:\...\2026-11-19 00-55-03.mkv'          # makes the file, or reads the one already there
#     $u = Get-RecordingUnderstanding $recording -Again                         # look at the recording again
# or by itself:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Understand-Recording.ps1 -UnderstandThis <recording> [-UnderstandAgain]
#
# WHAT IS IN THE FILE. Every fact says how it is known: "measured" (worked out from the sound or the picture),
# "read" (text read off the screen) or "guessed" (a reasoned guess, and the reason is given). Nothing is invented:
# what could not be found is left empty, with the reason in plain words.
#   version, made, about     which shape this is, when it was made, and these notes in short
#   asked                    what the settings asked for when it was made (it is made again when that changes)
#   recording                name, size, modified, seconds, width, height, soundTracks
#   tools                    what ran and what was missing on this PC, in plain words (sound, screen, faces, words, songBySound)
#   musicBySound[]           every stretch where music was heard (start, end), whatever the screen showed
#   songs[]                  every song found playing, in order:
#       id                   1, 2, 3 ...
#       title, artist, album the name, or "" when it could not be established (a name is never guessed)
#       titleHow, titleBy    how the name is known and from what; titleDoubt when the screen and the sound disagree
#       onScreen             the two lines read above the player's clock (titleLine, artistLine), as read
#       bySound              what naming it by its sound gave (title, artist), or why that was not done
#       parts[]              each stretch it played: start, end (seconds into the recording), from, to (the song's own
#                            clock at those moments, when a player clock was read), how, by
#       soundAgrees          of the seconds a player clock says it played, the share where music was also heard
#       player, lyrics       where the player's labels and the lyric lines sit in the frame (x, y, w, h as parts of 1), or null
#       lyricsSeen[]         lyric lines read off the screen while it played: at (seconds), lines
#   talk[]                   the stretches where no song plays: start, end, kind ("before" the first song, a "pause"
#                            inside a song, "after" a song), about (the id of the song it is about), aboutHow, words
#   people                   count (people on camera), how, by, seats[] (where each face usually is), looked, note
#   speakers                 who is speaking when: told (true or false) and why. Not worked out yet on a mixed sound track.
#   transcript               ear (what heard it), track ("mixed" or "mic"), wordTimes (true when every word has a time),
#       words[]              s, e (seconds), w (the word), song (the id of the song playing under it, or 0)
#       phrases[]            start, end, text, song (id or 0), trusted (false while a song plays: those words may be the
#                            song's own, never the creator's), lyricOnScreen (true when the screen showed the same words as a lyric)
#   notes[]                  what happened while it was made, in plain words
#
# WHAT NEEDS WHAT (everything is optional except ffmpeg; without a piece, that part is left out and "tools" says so):
#   when a song plays, by sound      ffmpeg only. Music is sound that never drops for seconds on end; talk has gaps.
#   the player's clock, title, lyrics   the text reader built into Windows 10 and 11 (nothing to install)
#   people on camera                 the face finder built into Windows 10 and 11
#   words with a time each           Python with helpers\understand.py and an ear already on the PC (see helpers\requirements.txt)
#   words as timed phrases           the app's own speech model (tools\models), when Python or its ear is missing
#   naming a song by its sound       Python with the shazamio package, and the internet. A short piece of the SONG is sent
#                                    to Shazam: the only thing that leaves the PC, and "songBySound": false in settings.json turns it off.
# Settings (settings.json, all optional): "understand": "off" turns the whole stage off; "understandWords": "off" skips
# the words; "understandScreen": false skips reading the screen and counting faces; "songBySound": false; "pythonPath".
# ASCII-only source.
param([string]$UnderstandThis, [switch]$UnderstandAgain, [string]$UnderstandSettings)

$script:UnderstandVersion = 1
$script:UnderstandHelper = Join-Path $PSScriptRoot 'helpers\understand.py'
$script:UnderstandLogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
$script:Inv = [Globalization.CultureInfo]::InvariantCulture

function Write-UnderstandLog([string]$msg) {
    try { Add-Content -Path $script:UnderstandLogFile -Value ("{0}  [understand] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding utf8 } catch { Add-SilentError $_ }
}

# ---------- when a song plays, by its sound ----------
# Music is sound that does not drop: over any five seconds its quietest moments stay close to its loudest. Talk has
# gaps between words and sentences, so its quietest moments are far below its loudest. Measured on a real reaction
# recording (one whole song between two stretches of talk): no second of talk passed as music, and nine seconds in ten
# of the song did; the rest are bridged because they sit inside it.
if (-not ('ClipStudio.SongFinder' -as [type])) {
    Add-Type -TypeDefinition @"
using System; using System.Collections.Generic; using System.IO;
namespace ClipStudio { public static class SongFinder {
  // For every second: the 10th, 50th and 90th percentile of the loudness (dBFS, 50 readings a second) in the five
  // seconds around it, and the loudness of that second alone.
  public static double[][] Levels(string rawPath, int rate) {
    byte[] raw = File.ReadAllBytes(rawPath); int F = rate / 50; int n = raw.Length / 2 / F; double[] db = new double[n];
    for (int i = 0; i < n; i++) { double s = 0; for (int k = 0; k < F; k++) { int o = (i * F + k) * 2; short v = (short)(raw[o] | (raw[o + 1] << 8)); s += (double)v * v; }
      double rms = Math.Sqrt(s / F) / 32768.0; db[i] = rms < 0.00001 ? -100.0 : 20.0 * Math.Log10(rms); }
    int sec = n / 50; double[][] o4 = new double[4][]; for (int j = 0; j < 4; j++) o4[j] = new double[sec];
    for (int t = 0; t < sec; t++) {
      int a = Math.Max(0, (t - 2) * 50), b = Math.Min(n, (t + 3) * 50); double[] w = new double[b - a]; Array.Copy(db, a, w, 0, b - a); Array.Sort(w);
      o4[0][t] = w[(int)(w.Length * 0.10)]; o4[1][t] = w[w.Length / 2]; o4[2][t] = w[(int)(w.Length * 0.90)];
      double p = 0; int c = 0; for (int i = t * 50; i < Math.Min(n, (t + 1) * 50); i++) { p += Math.Pow(10, db[i] / 10.0); c++; } o4[3][t] = c > 0 ? 10.0 * Math.Log10(p / c + 1e-12) : -100.0;
    }
    return o4;
  }
  // The stretches of music, as start, end, start, end ... in seconds.
  //   spread: the most the loud and the quiet moments of five seconds may differ (dB) for it to count as music
  //   gate:   quieter than this (dBFS) is silence, not music
  //   bridge: a break this short (seconds) inside music stays part of it
  //   minLen: shorter than this (seconds) is a sting or a noise, not a song
  public static double[] Spans(double[][] lv, double spread, double gate, int bridge, int minLen) {
    int n = lv[0].Length; bool[] m = new bool[n]; for (int t = 0; t < n; t++) m[t] = lv[0][t] > gate && (lv[2][t] - lv[0][t]) < spread;
    var runs = new List<int[]>(); int st = -1;
    for (int t = 0; t <= n; t++) { bool on = t < n && m[t]; if (on && st < 0) st = t; if (!on && st >= 0) { runs.Add(new int[] { st, t }); st = -1; } }
    var merged = new List<int[]>(); foreach (var r in runs) { if (merged.Count > 0 && r[0] - merged[merged.Count - 1][1] <= bridge) merged[merged.Count - 1][1] = r[1]; else merged.Add(new int[] { r[0], r[1] }); }
    var o = new List<double>();
    foreach (var r in merged) {
      if (r[1] - r[0] < minLen) continue;
      double[] w = new double[r[1] - r[0]]; Array.Copy(lv[3], r[0], w, 0, w.Length); Array.Sort(w); double med = w[w.Length / 2];
      // the five-second look blurs both ends: step out while the sound still holds near the song's own level
      int a = r[0], b = r[1]; for (int k = 0; k < 2 && a > 0 && lv[3][a - 1] >= med - 8; k++) a--; for (int k = 0; k < 3 && b < n && lv[3][b] >= med - 8; k++) b++;
      o.Add(a); o.Add(b);
    }
    return o.ToArray();
  }
} }
"@
}

function Get-UnderstandSettings {
    $o = [ordered]@{ understand = 'auto'; understandWords = 'auto'; understandScreen = $true; songBySound = $true; pythonPath = '' }
    try { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json; foreach ($k in @($o.Keys)) { if ($j.PSObject.Properties[$k] -and $null -ne $j.$k) { $o[$k] = $j.$k } } } catch { Add-SilentError $_ }
    return [pscustomobject]$o
}

function Get-RecordingFacts([string]$file) {
    $ff = Get-ClipFfmpeg; if (-not $ff) { throw 'the video tool (ffmpeg) was not found on this PC' }
    $probe = Join-Path (Split-Path $ff) 'ffprobe.exe'; $it = Get-Item -LiteralPath $file
    $o = [ordered]@{ name = $it.Name; size = $it.Length; modified = $it.LastWriteTimeUtc.ToString('s'); seconds = 0.0; width = 0; height = 0; soundTracks = 0 }
    if (Test-Path $probe) {
        try { $o.seconds = [Math]::Round([double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $file | Select-Object -First 1), $script:Inv), 2) } catch { Add-SilentError $_ }
        try { $wh = [string](& $probe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=x $file | Select-Object -First 1); if ($wh -match '^(\d+)x(\d+)') { $o.width = [int]$Matches[1]; $o.height = [int]$Matches[2] } } catch { Add-SilentError $_ }
        $o.soundTracks = Get-AudioTrackCount $file
    }
    return [pscustomobject]$o
}

# The loudness of every second, and the stretches of music. Returns $null when the sound could not be read.
function Get-SoundMap([string]$file) {
    $ff = Get-ClipFfmpeg; $raw = Join-Path $env:TEMP ("understand-{0}.raw" -f [Guid]::NewGuid().ToString('N'))
    try {
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $file, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw)
        if ($r.ExitCode -ne 0 -or -not (Test-Path $raw) -or (Get-Item $raw).Length -lt 16000) { return $null }
        $lv = [ClipStudio.SongFinder]::Levels($raw, 8000)
        $flat = [ClipStudio.SongFinder]::Spans($lv, 20.0, -45.0, 6, 8)
        $spans = @(); for ($i = 0; $i + 1 -lt $flat.Length; $i += 2) { $spans += [pscustomobject]@{ start = [double]$flat[$i]; end = [double]$flat[$i + 1] } }
        return [pscustomobject]@{ Levels = $lv; Spans = $spans; Seconds = $lv[0].Length }
    } finally { if (Test-Path $raw) { Remove-Item $raw -Force } }
}

# ---------- reading the screen (the text reader and the face finder built into Windows) ----------
$script:OcrEngine = $null; $script:OcrTried = $false; $script:OcrAsTask = $null
function Get-ScreenReader {
    if ($script:OcrTried) { return $script:OcrEngine }
    $script:OcrTried = $true
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
        $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType = WindowsRuntime]
        $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
        $script:OcrAsTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $script:OcrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    } catch { $script:OcrEngine = $null; Add-SilentError $_ }
    return $script:OcrEngine
}
# The lines of text in a picture: Text, and X, Y, W, H as parts of the picture (0 to 1).
function Read-ImageText([string]$path) {
    $eng = Get-ScreenReader; if (-not $eng) { return @() }
    $wait = { param($op, [Type]$t) $task = $script:OcrAsTask.MakeGenericMethod($t).Invoke($null, @($op)); [void]$task.Wait(20000); $task.Result }
    $file = & $wait ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    $stream = & $wait ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    try {
        $decoder = & $wait ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bmp = & $wait ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $iw = [double]$bmp.PixelWidth; $ih = [double]$bmp.PixelHeight
        $res = & $wait ($eng.RecognizeAsync($bmp)) ([Windows.Media.Ocr.OcrResult])
        $out = @()
        foreach ($l in $res.Lines) {
            $x0 = 1e9; $y0 = 1e9; $x1 = 0.0; $y1 = 0.0
            foreach ($w in $l.Words) { $b = $w.BoundingRect; if ($b.X -lt $x0) { $x0 = $b.X }; if ($b.Y -lt $y0) { $y0 = $b.Y }; if ($b.X + $b.Width -gt $x1) { $x1 = $b.X + $b.Width }; if ($b.Y + $b.Height -gt $y1) { $y1 = $b.Y + $b.Height } }
            $out += [pscustomobject]@{ Text = ([string]$l.Text).Trim(); X = $x0 / $iw; Y = $y0 / $ih; W = ($x1 - $x0) / $iw; H = ($y1 - $y0) / $ih }
        }
        return $out
    } finally { $stream.Dispose() }
}

# Looks at the recording every $step seconds: the text on screen and the faces. One list entry per look.
function Get-ScreenSamples([string]$file, [double]$seconds, [int]$width, [bool]$wantFaces = $true) {
    $ff = Get-ClipFfmpeg; $step = [int][Math]::Max(10, [Math]::Ceiling($seconds / 400.0))
    $shot = Join-Path $env:TEMP ("understand-{0}.jpg" -f [Guid]::NewGuid().ToString('N')); $out = New-Object Collections.ArrayList
    # small text is read better from a larger picture: a recording under 2560 wide is doubled first
    $vf = @(); if ($width -gt 0 -and $width -lt 2560) { $vf = @('-vf', 'scale=iw*2:ih*2:flags=lanczos') }
    Add-Type -AssemblyName System.Drawing
    try {
        for ($t = [Math]::Min(2.0, $seconds / 2); $t -lt $seconds - 0.5; $t += $step) {
            Remove-Item $shot -Force -ErrorAction SilentlyContinue
            [void](Invoke-ClipFfmpeg $ff (@('-hide_banner', '-loglevel', 'error', '-y', '-ss', $t.ToString('0.###', $script:Inv), '-i', $file, '-frames:v', '1', '-update', '1') + $vf + @('-q:v', '2', $shot)) 'BelowNormal')
            if (-not (Test-Path $shot)) { continue }
            $lines = @(); $faces = @()
            try { $lines = @(Read-ImageText $shot) } catch { Add-SilentError $_ }
            if ($wantFaces) { try { $img = [Drawing.Image]::FromFile($shot); $iw = [double]$img.Width; $ih = [double]$img.Height; $img.Dispose(); $faces = @(Find-FacesInImage $shot | ForEach-Object { [pscustomobject]@{ X = $_.X / $iw; Y = $_.Y / $ih; W = $_.Width / $iw; H = $_.Height / $ih } }) } catch { Add-SilentError $_ } }
            [void]$out.Add([pscustomobject]@{ T = [Math]::Round($t, 2); Lines = $lines; Faces = $faces })
        }
    } finally { Remove-Item $shot -Force -ErrorAction SilentlyContinue }
    return [pscustomobject]@{ Step = $step; Samples = @($out) }
}

function ConvertTo-PlainKey([string]$s) { return (([string]$s).ToLower() -replace '\(.*?\)', ' ' -replace '[^a-z0-9]+', ' ').Trim() }
# 1:25 -> 85. The reader often sees a zero as the letter o (0:00 comes back as o:oo), so that is allowed for.
function ConvertFrom-ClockText([string]$s) { $s = ([string]$s).Trim(); if ($s -cmatch '^[0-9oO]{1,2}:[0-9oO]{2}$' -and $s -match '[0-9:]') { $s = $s -replace '[oO]', '0'; if ($s -match '^(\d{1,2}):(\d{2})$') { return [int]$Matches[1] * 60 + [int]$Matches[2] } }; return $null }

# Finds a media player's clock in what was read off the screen: text like 1:25 that sits in one place and moves on
# by about as many seconds as passed between two looks. A clock on the wall (one minute a minute) does not pass.
# Returns $null when there is none, else what each look says: T, Elapsed, Title, ArtistLine, and where things sit.
function Find-PlayerClock($samples) {
    $hits = @()
    foreach ($s in $samples) { foreach ($l in $s.Lines) { $e = ConvertFrom-ClockText $l.Text; if ($null -ne $e) { $hits += [pscustomobject]@{ T = $s.T; E = $e; X = $l.X + $l.W / 2; Y = $l.Y + $l.H / 2; Line = $l } } } }
    if (-not $hits) { return $null }
    $groups = @()
    foreach ($h in $hits) {
        $g = $groups | Where-Object { [Math]::Abs($_.X - $h.X) -lt 0.02 -and [Math]::Abs($_.Y - $h.Y) -lt 0.015 } | Select-Object -First 1
        if ($g) { [void]$g.Hits.Add($h) } else { $n = [pscustomobject]@{ X = $h.X; Y = $h.Y; Hits = (New-Object Collections.ArrayList); Moves = 0 }; [void]$n.Hits.Add($h); $groups += $n }
    }
    foreach ($g in $groups) { $hs = @($g.Hits | Sort-Object T); for ($i = 1; $i -lt $hs.Count; $i++) { $dt = $hs[$i].T - $hs[$i - 1].T; $d = $hs[$i].E - $hs[$i - 1].E; if ($dt -gt 0 -and $dt -le 90 -and $d -gt 0 -and [Math]::Abs($d - $dt) -le 2.5) { $g.Moves++ } } }
    $clock = $groups | Sort-Object Moves -Descending | Select-Object -First 1
    if (-not $clock -or $clock.Moves -lt 2) { return $null }
    # the time left (-2:30) sits on the same line, further right: it bounds the player's width, and fills in a look where the clock itself was not read
    $leftX = $null; $leftHits = @()
    foreach ($s in $samples) { foreach ($l in $s.Lines) { if ($l.Text -match '^-\s?(\d{1,2}):(\d{2})$' -and [Math]::Abs(($l.Y + $l.H / 2) - $clock.Y) -lt 0.015 -and ($l.X + $l.W / 2) -gt $clock.X) { $leftHits += [pscustomobject]@{ T = $s.T; Left = [int]$Matches[1] * 60 + [int]$Matches[2]; X = $l.X + $l.W } } } }
    if ($leftHits) { $leftX = ($leftHits | Measure-Object X -Maximum).Maximum }
    $x0 = $clock.X - 0.04; $x1 = if ($null -ne $leftX) { $leftX + 0.02 } else { $clock.X + 0.25 }
    # The player's labels: the two lines of words just above the clock, within the player's width. The nearer one is
    # the artist line, the one above it the title. They are found from where the clock is in THAT look, because a
    # player shifts its labels and its clock together (measured: Apple Music moves them 20 pixels when the mouse is over it).
    $looks = @()
    foreach ($s in $samples) {
        $h = $clock.Hits | Where-Object { $_.T -eq $s.T } | Select-Object -First 1
        $refY = if ($h) { $h.Y } else { $clock.Y }
        $above = @($s.Lines | Where-Object { $cx = $_.X + $_.W / 2; $cy = $_.Y + $_.H / 2; $cx -ge $x0 -and $cx -le $x1 -and $cy -lt $refY - 0.015 -and $cy -gt $refY - 0.2 -and $_.Text -match '[A-Za-z]{3}' } | Sort-Object Y -Descending)
        $title = ''; $artistLine = ''; $labels = @()
        if ($above.Count -ge 2) { $artistLine = $above[0].Text; $title = $above[1].Text; $labels = @($above[0], $above[1]) } elseif ($above.Count -eq 1) { $title = $above[0].Text; $labels = @($above[0]) }
        $lf = $leftHits | Where-Object { $_.T -eq $s.T } | Select-Object -First 1
        $looks += [pscustomobject]@{ T = $s.T; Elapsed = $(if ($h) { $h.E } else { $null }); Left = $(if ($lf) { $lf.Left } else { $null }); Title = $title; ArtistLine = $artistLine; Labels = $labels; ClockLine = $(if ($h) { $h.Line } else { $null }); Sample = $s }
    }
    # a look where only one label was read: when that one is a line seen as the artist line in other looks, it is the artist line, not a title
    $artistKeys = @($looks | Where-Object { $_.ArtistLine } | Group-Object { ConvertTo-PlainKey $_.ArtistLine } | Where-Object { $_.Count -ge 2 } | ForEach-Object { $_.Name })
    foreach ($k in $looks) { if ($k.Title -and -not $k.ArtistLine -and $artistKeys -contains (ConvertTo-PlainKey $k.Title)) { $k.ArtistLine = $k.Title; $k.Title = '' } }
    # a song's full length is clock + time left; where only the time left was read, the clock is worked out from it
    $totals = @{}
    foreach ($k in $looks) { if ($null -ne $k.Elapsed -and $null -ne $k.Left -and $k.Title) { $key = ConvertTo-PlainKey $k.Title; if (-not $totals[$key]) { $totals[$key] = @() }; $totals[$key] += ($k.Elapsed + $k.Left) } }
    foreach ($k in $looks) {
        if ($null -eq $k.Elapsed -and $null -ne $k.Left -and $k.Title) { $key = ConvertTo-PlainKey $k.Title; if ($totals[$key] -and @($totals[$key]).Count -ge 2) { $tot = (@($totals[$key]) | Group-Object | Sort-Object Count -Descending | Select-Object -First 1).Name; $k.Elapsed = [int]$tot - $k.Left } }
    }
    return [pscustomobject]@{ X = $clock.X; Y = $clock.Y; X0 = $x0; X1 = $x1; Looks = $looks; Totals = $totals }
}

# Turns what the player's clock said at each look into the stretches each song played. A clock that moves on by as
# many seconds as passed is playing; one that stands still is paused; a new title, or a clock that jumps, is a new stretch.
# Returns parts: Start, End (recording seconds), From, To (the song's clock), Title, ArtistLine.
function Get-PlayedParts($looks) {
    $rs = @($looks | Where-Object { $null -ne $_.Elapsed } | Sort-Object T); $parts = New-Object Collections.ArrayList; $cur = $null; $prev = $null
    $open = { param($start, $from, $look) [pscustomobject]@{ Start = [double]$start; End = [double]$start; From = [double]$from; To = [double]$from; Titles = (New-Object Collections.ArrayList); Artists = (New-Object Collections.ArrayList) } }
    $note = { param($p, $look) if ($look.Title) { [void]$p.Titles.Add($look.Title) }; if ($look.ArtistLine) { [void]$p.Artists.Add($look.ArtistLine) } }
    foreach ($r in $rs) {
        if ($prev) {
            $dt = $r.T - $prev.T; $d = $r.Elapsed - $prev.Elapsed
            $same = (-not $r.Title) -or (-not $prev.Title) -or ((ConvertTo-PlainKey $r.Title) -eq (ConvertTo-PlainKey $prev.Title))
            if ($same -and [Math]::Abs($d - $dt) -le 2.5) {
                # playing all the way from the last look to this one
                if (-not $cur) { $cur = & $open $prev.T $prev.Elapsed $prev; & $note $cur $prev }
                $cur.End = $r.T; $cur.To = $r.Elapsed; & $note $cur $r
            } elseif ($same -and $d -ge 0 -and $d -lt $dt - 2.5) {
                # it played for $d of these seconds and stood still for the rest
                if ($cur -and $cur.End - $cur.Start -lt 0.5) { if ($d -ge 1) { $cur.Start = $r.T - $d; $cur.From = $prev.Elapsed; $cur.End = $r.T; $cur.To = $r.Elapsed; & $note $cur $r } }      # it was standing at its start: it began $d seconds ago
                elseif ($cur) { $stop = $cur.Start + ($r.Elapsed - $cur.From); $cur.End = [Math]::Max($prev.T - 2.5, [Math]::Min($r.T, $stop)); $cur.To = $r.Elapsed; [void]$parts.Add($cur); $cur = $null }
                elseif ($d -ge 1) { $cur = & $open ($r.T - $d) $prev.Elapsed $r; $cur.End = $r.T; $cur.To = $r.Elapsed; & $note $cur $r }
            } else {
                # another song, or a jump inside this one
                if ($cur) { $cur.End = $prev.T; [void]$parts.Add($cur); $cur = $null }
                if ($r.Elapsed -le $dt + 2.5) { $cur = & $open ([Math]::Max($prev.T, $r.T - $r.Elapsed)) ([Math]::Max(0, $r.Elapsed - ($r.T - $prev.T))) $r } else { $cur = & $open $r.T $r.Elapsed $r }
                $cur.End = $r.T; $cur.To = $r.Elapsed; & $note $cur $r
            }
        }
        $prev = $r
    }
    if ($cur) { [void]$parts.Add($cur) }
    $out = @()
    foreach ($p in $parts) {
        if ($p.End - $p.Start -lt 3) { continue }
        $t = ''; if ($p.Titles.Count) { $t = ($p.Titles | Group-Object | Sort-Object Count -Descending | Select-Object -First 1).Name }
        $a = ''; if ($p.Artists.Count) { $a = ($p.Artists | Group-Object | Sort-Object Count -Descending | Select-Object -First 1).Name }
        $out += [pscustomobject]@{ Start = [Math]::Round($p.Start, 1); End = [Math]::Round($p.End, 1); From = [Math]::Round($p.From, 1); To = [Math]::Round($p.To, 1); Title = [string]$t; ArtistLine = [string]$a }
    }
    return $out
}

function Get-BoxAround($lines) {
    $ls = @($lines | Where-Object { $_ }); if (-not $ls) { return $null }
    $x0 = ($ls | ForEach-Object { $_.X } | Measure-Object -Minimum).Minimum; $y0 = ($ls | ForEach-Object { $_.Y } | Measure-Object -Minimum).Minimum
    $x1 = ($ls | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum; $y1 = ($ls | ForEach-Object { $_.Y + $_.H } | Measure-Object -Maximum).Maximum
    return [pscustomobject]@{ x = [Math]::Round($x0, 4); y = [Math]::Round($y0, 4); w = [Math]::Round($x1 - $x0, 4); h = [Math]::Round($y1 - $y0, 4) }
}

# How many people are on camera: faces that keep turning up in the same place. A face that never moves at all is a
# picture (an album cover, a poster), not a person, and is not counted.
function Get-PeopleOnCamera($samples) {
    $looked = @($samples).Count; $seats = @()
    foreach ($s in $samples) { foreach ($f in $s.Faces) {
        $cx = $f.X + $f.W / 2; $cy = $f.Y + $f.H / 2
        $seat = $seats | Where-Object { [Math]::Abs($_.Cx - $cx) -lt 0.09 } | Sort-Object { [Math]::Abs($_.Cx - $cx) } | Select-Object -First 1
        if ($seat) { [void]$seat.Xs.Add($cx); [void]$seat.Ys.Add($cy); [void]$seat.Ws.Add($f.W); [void]$seat.Hs.Add($f.H); $seat.Cx = ($seat.Xs | Measure-Object -Average).Average }
        else { $n = [pscustomobject]@{ Cx = $cx; Xs = (New-Object Collections.ArrayList); Ys = (New-Object Collections.ArrayList); Ws = (New-Object Collections.ArrayList); Hs = (New-Object Collections.ArrayList) }; [void]$n.Xs.Add($cx); [void]$n.Ys.Add($cy); [void]$n.Ws.Add($f.W); [void]$n.Hs.Add($f.H); $seats += $n }
    } }
    $people = @(); $pictures = 0
    foreach ($seat in $seats) {
        $n = $seat.Xs.Count; if ($looked -lt 1 -or $n / [double]$looked -lt 0.25 -or $n -lt 2) { continue }
        $mx = ($seat.Xs | Measure-Object -Average).Average; $my = ($seat.Ys | Measure-Object -Average).Average
        $sdx = [Math]::Sqrt((($seat.Xs | ForEach-Object { ($_ - $mx) * ($_ - $mx) }) | Measure-Object -Average).Average); $sdy = [Math]::Sqrt((($seat.Ys | ForEach-Object { ($_ - $my) * ($_ - $my) }) | Measure-Object -Average).Average)
        if ($n -ge 4 -and $sdx -lt 0.0015 -and $sdy -lt 0.0015) { $pictures++; continue }
        $w = ($seat.Ws | Sort-Object)[[int][Math]::Floor($n / 2)]; $h = ($seat.Hs | Sort-Object)[[int][Math]::Floor($n / 2)]
        $people += [pscustomobject]@{ x = [Math]::Round($mx - $w / 2, 4); y = [Math]::Round($my - $h / 2, 4); w = [Math]::Round($w, 4); h = [Math]::Round($h, 4); seenIn = [Math]::Round($n / [double]$looked, 2) }
    }
    $note = "Faces were looked for in $looked pictures of the recording."; if ($pictures) { $note += " $pictures face(s) that never moved were taken to be a picture on screen, not a person." }
    return [pscustomobject]@{ count = @($people).Count; how = 'measured'; by = 'the face finder built into Windows, on pictures taken through the recording'; seats = @($people | Sort-Object x); looked = $looked; note = $note }
}

# ---------- the Python helper ----------
$script:UnderstandPy = $null; $script:UnderstandPyTried = $false
function Get-UnderstandPython {
    if ($script:UnderstandPyTried) { return $script:UnderstandPy }
    $script:UnderstandPyTried = $true
    if (-not (Test-Path $script:UnderstandHelper)) { return $null }
    $want = ([string](Get-UnderstandSettings).pythonPath).Trim()
    if ($want -and (Test-Path $want)) { $script:UnderstandPy = [pscustomobject]@{ Exe = $want; Pre = @() }; return $script:UnderstandPy }
    $py = Get-Command py.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($py) { $script:UnderstandPy = [pscustomobject]@{ Exe = $py.Source; Pre = @('-3') }; return $script:UnderstandPy }
    # "python.exe" under WindowsApps is the Store's stand-in, which opens the Store instead of running anything
    $p = Get-Command python.exe -All -ErrorAction SilentlyContinue | Where-Object { $_.Source -notmatch '\\WindowsApps\\' } | Select-Object -First 1
    if ($p) { $script:UnderstandPy = [pscustomobject]@{ Exe = $p.Source; Pre = @() } }
    return $script:UnderstandPy
}
# Runs the helper and returns what it wrote (an object), or an object with only "error".
function Invoke-UnderstandHelper([string[]]$helperArgs, [int]$timeoutSec = 600) {
    $py = Get-UnderstandPython; if (-not $py) { return [pscustomobject]@{ error = 'Python was not found on this PC' } }
    $outFile = Join-Path $env:TEMP ("understand-{0}.json" -f [Guid]::NewGuid().ToString('N'))
    $all = @($py.Pre) + @($script:UnderstandHelper) + $helperArgs + @('--out', $outFile)
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $py.Exe
    $psi.Arguments = ($all | ForEach-Object { if ($_ -match '[\s"]' -or $_ -eq '') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['HF_HUB_OFFLINE'] = '1'     # a speech model that is not on the disk is never fetched
    try {
        $p = [Diagnostics.Process]::Start($psi)
        try {
            try { $p.PriorityClass = 'BelowNormal' } catch { Add-SilentError $_ }
            $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
            if (-not $p.WaitForExit($timeoutSec * 1000)) { try { & taskkill.exe /F /T /PID $p.Id 2>$null | Out-Null } catch { Add-SilentError $_ }; return [pscustomobject]@{ error = "it did not finish in $timeoutSec seconds" } }
            [void]$o.Wait(5000); [void]$e.Wait(5000)
            if (Test-Path $outFile) { return (Get-Content $outFile -Raw -Encoding UTF8 | ConvertFrom-Json) }
            $said = ([string]$e.Result).Trim(); if ($said.Length -gt 300) { $said = $said.Substring($said.Length - 300) }
            return [pscustomobject]@{ error = "it ended without an answer (exit $($p.ExitCode)): $said" }
        } finally { $p.Dispose() }
    } catch { return [pscustomobject]@{ error = $_.Exception.Message } } finally { Remove-Item $outFile -Force -ErrorAction SilentlyContinue }
}

# What this PC can do for the understanding stage, in plain words. Changes nothing. The setup check and the tests use it.
function Get-UnderstandingSupport {
    $o = [ordered]@{ sound = [bool](Get-ClipFfmpeg); screen = $false; python = $false; pythonSays = ''; wordTimes = $false; ears = ''; phrases = [bool](Test-CaptionSupport); songBySound = $false }
    try { $o.screen = [bool](Get-ScreenReader) } catch { Add-SilentError $_ }
    if (Get-UnderstandPython) {
        $c = Invoke-UnderstandHelper @('check') 60
        if ($c.PSObject.Properties['error'] -and $c.error) { $o.pythonSays = [string]$c.error }
        else { $o.python = $true; $o.wordTimes = [bool]($c.parakeet -or $c.whisper); $o.songBySound = [bool]$c.songBySound
               $o.ears = (@($(if ($c.parakeet) { 'Parakeet' }), $(if ($c.whisper) { "faster-whisper ($(@($c.whisperModels) -join ', '))" })) | Where-Object { $_ }) -join '; '
               $o.pythonSays = "Python $($c.python)" }
    } else { $o.pythonSays = 'Python was not found (or helpers\understand.py is missing)' }
    return [pscustomobject]$o
}
# The same, as one line for the setup check: Ok (everything is there), and what to say.
function Get-UnderstandingSupportText {
    $s = Get-UnderstandingSupport; $miss = @()
    if (-not $s.sound) { $miss += 'the video tool is missing, so nothing can be understood' }
    if (-not $s.screen) { $miss += 'the text reader built into Windows is not available, so the player on screen is not read' }
    if (-not $s.wordTimes) { $miss += $(if ($s.phrases) { "words come as timed phrases, not one by one ($($s.pythonSays); a speech ear for Python is not on this PC)" } else { "words are not heard at all ($($s.pythonSays), and the app's speech model is missing)" }) }
    if (-not $s.songBySound) { $miss += 'songs are not named by their sound (that needs Python with the shazamio package)' }
    $good = "Ready: when a song plays (by sound), the player read off the screen, people on camera, words one by one ($($s.ears))$(if ($s.songBySound) { ', songs named by their sound' })."
    return [pscustomobject]@{ Ok = (-not $miss); Good = $good; Bad = "Works in part. Not on this PC: $($miss -join '; '). See helpers\requirements.txt." }
}

# ---------- the words ----------
# Every word with its own time through the helper when an ear is on the PC; otherwise timed phrases from the app's own
# speech model; otherwise nothing, and the reason.
function Get-RecordingWords([string]$file, $facts, $set) {
    $t = [ordered]@{ how = 'measured'; ear = ''; track = 'mixed'; wordTimes = $false; words = @(); phrases = @(); note = '' }
    if ([string]$set.understandWords -eq 'off') { $t.how = ''; $t.note = 'The words were not listened to: it is switched off in settings ("understandWords": "off").'; return [pscustomobject]$t }
    # a recording with the microphone on its own track: the words are taken from the mic alone, so they are the creator's own
    $trk = 0; if ([int]$facts.soundTracks -ge 3) { $trk = 1; $t.track = 'mic' }
    $ff = Get-ClipFfmpeg; $why = @()
    if (Get-UnderstandPython) {
        $wav = Join-Path $env:TEMP ("understand-{0}.wav" -f [Guid]::NewGuid().ToString('N'))
        try {
            $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $file, '-vn', '-map', "0:a:$trk", '-ac', '1', '-ar', '16000', $wav)
            if ($r.ExitCode -eq 0 -and (Test-Path $wav)) {
                $res = Invoke-UnderstandHelper @('words', '--wav', $wav) ([int][Math]::Max(900, $facts.seconds * 2))
                if ($res.PSObject.Properties['error'] -and $res.error) { $why += "the helper could not hear the words ($([string]$res.error))" }
                else {
                    $t.ear = [string]$res.ear; $t.wordTimes = $true
                    $t.words = @($res.words | ForEach-Object { $_ } | ForEach-Object { [pscustomobject]@{ s = [double]$_.start; e = [double]$_.end; w = [string]$_.text; song = 0 } })
                    if (@($res.tried).Count) { $t.note = "Tried first: $(@($res.tried) -join '; ')." }
                    return [pscustomobject]$t
                }
            } else { $why += 'the sound could not be taken out of the recording for the helper' }
        } finally { Remove-Item $wav -Force -ErrorAction SilentlyContinue }
    } else { $why += 'Python (or helpers\understand.py) was not found, so words do not each have a time' }
    if (Test-CaptionSupport) {
        $who = if ($trk -eq 1) { 'me' } else { 'both' }; $ph = @()
        for ($at = 0; $at -lt $facts.seconds; $at += 300) { $ph += @(Get-SpeechSegments $file ([int]$at) ([int][Math]::Min(300, [Math]::Ceiling($facts.seconds - $at))) $who) }
        $t.ear = "the app's own speech model"; $t.phrases = @($ph | ForEach-Object { [pscustomobject]@{ start = [Math]::Round([double]$_.Start, 2); end = [Math]::Round([double]$_.End, 2); text = [string]$_.Text; song = 0; trusted = $true; lyricOnScreen = $false } })
        $t.note = "Timed phrases only, because $($why -join '; ')."
        return [pscustomobject]$t
    }
    $t.how = ''; $t.note = "The words were not heard: $($why -join '; '), and the app's own speech model is not installed either."
    return [pscustomobject]$t
}

function Get-SongAt($songs, [double]$at) { foreach ($s in $songs) { foreach ($p in $s.parts) { if ($at -ge $p.start -and $at -lt $p.end) { return [int]$s.id } } }; return 0 }

# Marks every word and phrase with the song playing under it, builds phrases from words, and notes which phrases the
# screen showed as lyrics. Words heard while a song plays are never trusted as the creator's own (unless they came from
# the microphone's own track).
function Add-SongMarks($transcript, $songs) {
    $mic = ([string]$transcript.track -eq 'mic')
    foreach ($w in @($transcript.words)) { $w.song = Get-SongAt $songs (($w.s + $w.e) / 2) }
    if (@($transcript.words).Count) {
        $ph = New-Object Collections.ArrayList; $cur = $null
        foreach ($w in @($transcript.words)) {
            $break = (-not $cur) -or ($w.s - $cur.end -ge 0.7) -or ($cur.text -match '[.!?]["'']?$') -or ($w.e - $cur.start -gt 12) -or ($w.song -ne $cur.song)
            if ($break) { $cur = [pscustomobject]@{ start = [Math]::Round($w.s, 2); end = [Math]::Round($w.e, 2); text = $w.w; song = $w.song; trusted = $true; lyricOnScreen = $false }; [void]$ph.Add($cur) }
            else { $cur.end = [Math]::Round($w.e, 2); $cur.text += ' ' + $w.w }
        }
        $transcript.phrases = @($ph)
    } else {
        foreach ($p in @($transcript.phrases)) { $in = 0.0; $len = [Math]::Max(0.01, $p.end - $p.start); foreach ($s in $songs) { foreach ($q in $s.parts) { $in += [Math]::Max(0.0, [Math]::Min($p.end, $q.end) - [Math]::Max($p.start, $q.start)) } }; if ($in / $len -ge 0.5) { $p.song = Get-SongAt $songs (($p.start + $p.end) / 2); if (-not $p.song) { $p.song = Get-SongAt $songs $p.start }; if (-not $p.song) { $p.song = Get-SongAt $songs ($p.end - 0.01) } } }
    }
    foreach ($p in @($transcript.phrases)) {
        $p.trusted = ($mic -or -not $p.song)
        if (-not $p.song) { continue }
        $song = $songs | Where-Object { $_.id -eq $p.song } | Select-Object -First 1; if (-not $song) { continue }
        $toks = @((ConvertTo-PlainKey $p.text) -split ' ' | Where-Object { $_.Length -ge 2 }); if ($toks.Count -lt 3) { continue }
        $near = @($song.lyricsSeen | Where-Object { $_.at -ge $p.start - 20 -and $_.at -le $p.end + 20 } | ForEach-Object { $_.lines } | ForEach-Object { (ConvertTo-PlainKey $_) -split ' ' })
        if (-not $near) { continue }
        $hit = @($toks | Where-Object { $near -contains $_ }).Count
        if ($hit / [double]$toks.Count -ge 0.6) { $p.lyricOnScreen = $true }
    }
    return $transcript
}

# The stretches where no song plays, each tied to the song it is about.
function Get-TalkSpans($songs, [double]$seconds, $transcript) {
    $parts = @(foreach ($s in $songs) { foreach ($p in $s.parts) { [pscustomobject]@{ id = [int]$s.id; start = [double]$p.start; end = [double]$p.end } } }) | Sort-Object start
    $out = @(); $at = 0.0; $prev = $null
    $add = { param($a, $b, $before, $after)
        if ($b - $a -lt 3) { return }
        $kind = if (-not $before) { 'before' } elseif ($after -and $after.id -eq $before.id) { 'pause' } else { 'after' }
        $about = $null; $how = ''; $why = ''
        if ($before) { $about = $before.id; $how = 'guessed'; $why = $(if ($kind -eq 'pause') { 'the song was stopped here and started again after: the talk in between is taken to be about it' } else { 'it comes straight after that song: the talk is taken to be about it' }) }
        $leads = $null; if ($after) { $leads = $after.id }
        $n = @(@($transcript.phrases) | Where-Object { $_.start -ge $a -and $_.start -lt $b } | ForEach-Object { @(([string]$_.text) -split '\s+' | Where-Object { $_ }).Count } | Measure-Object -Sum).Sum
        [pscustomobject]@{ start = [Math]::Round($a, 1); end = [Math]::Round($b, 1); kind = $kind; about = $about; aboutHow = $how; aboutWhy = $why; leadsInto = $leads; words = [int]$n }
    }
    foreach ($p in $parts) { if ($p.start -gt $at) { $out += @(& $add $at $p.start $prev $p) }; if ($p.end -gt $at) { $at = $p.end }; $prev = $p }
    if ($seconds -gt $at) { $out += @(& $add $at $seconds $prev $null) }
    return @($out)
}

function Compare-SongNames([string]$a, [string]$b) { $x = ConvertTo-PlainKey $a; $y = ConvertTo-PlainKey $b; if (-not $x -or -not $y) { return $false }; return ($x -eq $y -or $x.Contains($y) -or $y.Contains($x)) }

# Names songs by their sound through the helper: a short piece from the middle of each is sent to Shazam.
function Add-SongNamesBySound([string]$file, $songs, $set, $notes) {
    foreach ($s in $songs) { $s.bySound = [pscustomobject]@{ title = ''; artist = ''; note = '' } }
    if (-not @($songs).Count) { return 'no song was found, so there was nothing to name' }
    if ($set.songBySound -eq $false) { foreach ($s in $songs) { $s.bySound.note = 'not asked: switched off in settings' }; return 'switched off in settings ("songBySound": false)' }
    if (-not (Get-UnderstandPython)) { foreach ($s in $songs) { $s.bySound.note = 'not asked: Python was not found' }; return 'not done: Python (or helpers\understand.py) was not found on this PC' }
    $ff = Get-ClipFfmpeg; $dir = Join-Path $env:TEMP ("understand-id-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dir | Out-Null
    try {
        $job = @()
        foreach ($s in $songs) {
            $p = @($s.parts | Sort-Object { $_.end - $_.start } -Descending)[0]; $len = $p.end - $p.start; $wavs = @(); $k = 0
            foreach ($pct in 0.5, 0.3, 0.7) {
                $k++; $at = [Math]::Max($p.start, $p.start + $len * $pct - 7.5); $wav = Join-Path $dir "s$($s.id)_$k.wav"
                [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $at.ToString('0.###', $script:Inv), '-t', '15', '-i', $file, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '44100', '-c:a', 'pcm_s16le', $wav))
                if (Test-Path $wav) { $wavs += $wav }; if ($len -lt 30) { break }
            }
            $job += @{ id = [int]$s.id; wavs = @($wavs) }
        }
        $jobFile = Join-Path $dir 'job.json'; [IO.File]::WriteAllText($jobFile, (ConvertTo-Json -InputObject @{ songs = @($job) } -Depth 5), (New-Object Text.UTF8Encoding($false)))
        $res = Invoke-UnderstandHelper @('identify', '--job', $jobFile) (60 + 150 * @($songs).Count)
        if ($res.PSObject.Properties['error'] -and $res.error) { foreach ($s in $songs) { $s.bySound.note = "not named: $([string]$res.error)" }; return "not done: $([string]$res.error)" }
        $named = 0
        foreach ($r in @($res.songs | ForEach-Object { $_ })) {
            $s = $songs | Where-Object { $_.id -eq [int]$r.id } | Select-Object -First 1; if (-not $s) { continue }
            if ($r.found -and [string]$r.found.title) { $s.bySound.title = [string]$r.found.title; $s.bySound.artist = [string]$r.found.artist; $s.bySound.note = 'recognised by Shazam from a 15 second piece of the song'; $named++ }
            else { $s.bySound.note = $(if ([string]$r.problem) { "not recognised ($([string]$r.problem))" } else { "not recognised from $([int]$r.asked) piece(s) of the song" }) }
        }
        return "asked Shazam about $(@($songs).Count) song(s); $named recognised"
    } finally { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

# Settles each song's name from what the screen said and what the sound said. A name is never guessed: when the two
# disagree the title is left empty and both are kept, for a person to settle.
function Set-SongNames($songs) {
    $dash = '\s+[-' + [char]0x2013 + [char]0x2014 + ']\s+'
    foreach ($s in $songs) {
        $scr = [string]$s.onScreen.titleLine; $snd = [string]$s.bySound.title
        $scrArtist = ''; $scrAlbum = ''
        if ([string]$s.onScreen.artistLine) { $bits = @([regex]::Split([string]$s.onScreen.artistLine, $dash)); $scrArtist = $bits[0].Trim(); if ($bits.Count -ge 2) { $scrAlbum = ($bits[1..($bits.Count - 1)] -join ' - ').Trim() } }
        if ($snd -and $scr) {
            if (Compare-SongNames $snd $scr) { $s.title = $snd; $s.artist = [string]$s.bySound.artist; $s.album = $scrAlbum; $s.titleHow = 'measured'; $s.titleBy = 'named by its sound (Shazam), and the same title was read on the player on screen' }
            else { $s.title = ''; $s.artist = ''; $s.titleHow = ''; $s.titleBy = ''; $s.titleDoubt = "The player on screen reads `"$scr`" but its sound was recognised as `"$snd`" by $([string]$s.bySound.artist). Left empty for a person to settle." }
        } elseif ($snd) { $s.title = $snd; $s.artist = [string]$s.bySound.artist; $s.titleHow = 'measured'; $s.titleBy = 'named by its sound (Shazam); no title was read on screen' }
        elseif ($scr) { $s.title = $scr; $s.artist = $scrArtist; $s.album = $scrAlbum; $s.titleHow = 'read'; $s.titleBy = 'read on the player on screen (the line above the artist line, over the clock); not checked by sound' }
        else { $s.title = ''; $s.artist = ''; $s.titleHow = ''; $s.titleBy = 'not established: no player title was read and its sound was not recognised' }
    }
}

function Write-UnderstandingFile([string]$path, $u) {
    New-Item -ItemType Directory -Force (Split-Path $path -Parent) | Out-Null
    $rows = @(); foreach ($k in $u.Keys) { $rows += ('  ' + (ConvertTo-Json -InputObject ([string]$k)) + ': ' + (ConvertTo-Json -InputObject $u[$k] -Depth 9 -Compress)) }
    Save-TextSafe $path ("{`r`n" + ($rows -join ",`r`n") + "`r`n}`r`n")
}

# THE ENTRY POINT. Returns what is understood of the recording (the object read back from understanding.json), making
# the file first when it is not there or the recording has changed. Returns $null, with the reason in the log, when
# the stage is switched off or could not run at all; the caller then carries on as it did before.
function Get-RecordingUnderstanding([string]$Recording, [switch]$Again) {
    $set = Get-UnderstandSettings
    if ([string]$set.understand -eq 'off') { Write-UnderstandLog "$([IO.Path]::GetFileName($Recording)): understanding the recording first is switched off in settings"; return $null }
    $file = Join-Path (Get-RecordingClipsFolder $Recording) 'understanding.json'
    $facts = Get-RecordingFacts $Recording
    # made again when the recording changed, or when what was asked for changed (the words, the screen, naming by sound)
    $asked = "words=$([string]$set.understandWords); screen=$([bool]$set.understandScreen); songBySound=$([bool]$set.songBySound)"
    if (-not $Again -and (Test-Path -LiteralPath $file)) {
        try { $old = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json; if ([int]$old.version -eq $script:UnderstandVersion -and [string]$old.asked -eq $asked -and [string]$old.recording.name -eq $facts.name -and [long]$old.recording.size -eq [long]$facts.size -and [string]$old.recording.modified -eq $facts.modified) { return $old } } catch { Add-SilentError $_ }
    }
    $sw = [Diagnostics.Stopwatch]::StartNew(); $notes = New-Object Collections.ArrayList; $tools = [ordered]@{}
    $say = { param($m) [void]$notes.Add([string]$m) }

    # 1. when music plays, by its sound
    $sound = Get-SoundMap $Recording
    if ($sound) { $tools.sound = "Listened to all $([int]$sound.Seconds) seconds: $(@($sound.Spans).Count) stretch(es) of music by sound." } else { $tools.sound = 'The sound could not be read, so music was not looked for by sound.' }
    $soundSpans = @(); if ($sound) { $soundSpans = @($sound.Spans) }

    # 2. what the screen shows: a player's clock, its labels, the lyric lines, the faces
    $samples = @(); $clock = $null; $step = 0
    if ($set.understandScreen -eq $false) { $tools.screen = 'The screen was not read: switched off in settings ("understandScreen": false).'; $tools.faces = 'Faces were not counted: switched off with the screen reading.' }
    else {
        $reader = $null; try { $reader = Get-ScreenReader } catch { Add-SilentError $_ }
        $scr = Get-ScreenSamples $Recording $facts.seconds $facts.width; $samples = @($scr.Samples); $step = $scr.Step
        if (-not $reader) { $tools.screen = 'The text reader built into Windows was not available, so nothing was read off the screen.' }
        else { $clock = Find-PlayerClock $samples; $tools.screen = "Read the screen every $step seconds ($($samples.Count) pictures). " + $(if ($clock) { 'A player with a moving clock was found.' } else { 'No player clock was found on screen.' }) }
        $tools.faces = "Looked for faces in the same $($samples.Count) pictures."
    }

    # 3. the songs: from the player's clock where there is one, and from the sound for anything the clock does not cover
    $songs = New-Object Collections.ArrayList
    $newSong = { [pscustomobject][ordered]@{ id = 0; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = ''; artistLine = '' }; bySound = $null; parts = @(); soundAgrees = $null; player = $null; lyrics = $null; lyricsSeen = @() } }
    if ($clock) {
        $played = @(Get-PlayedParts $clock.Looks)
        foreach ($p in $played) {
            $key = ConvertTo-PlainKey $p.Title
            $s = $null; if ($key) { $s = $songs | Where-Object { (ConvertTo-PlainKey $_.onScreen.titleLine) -eq $key } | Select-Object -First 1 }
            if (-not $s -and -not $key -and $songs.Count) { $last = $songs[$songs.Count - 1]; $lp = @($last.parts)[-1]; if ([Math]::Abs($lp.to - $p.From) -le 3) { $s = $last } }
            if (-not $s) { $s = & $newSong; $s.id = $songs.Count + 1; $s.onScreen.titleLine = $p.Title; $s.onScreen.artistLine = $p.ArtistLine; [void]$songs.Add($s) }
            if (-not $s.onScreen.artistLine -and $p.ArtistLine) { $s.onScreen.artistLine = $p.ArtistLine }
            $s.parts = @($s.parts) + @([pscustomobject]@{ start = $p.Start; end = $p.End; from = $p.From; to = $p.To; how = 'read'; by = "the player's clock on screen (looked at every $step seconds; the ends are worked out from the clock, to about 2 seconds)" })
        }
        foreach ($s in $songs) {
            $mine = @($clock.Looks | Where-Object { $t = $_.T; @($s.parts | Where-Object { $t -ge $_.start - 0.5 -and $t -le $_.end + 0.5 }).Count })
            $s.player = Get-BoxAround (@($mine | ForEach-Object { $_.Labels }) + @($mine | ForEach-Object { $_.ClockLine }))
            # lyric lines: the text that changes while the song plays, outside the player's own labels and clock
            $seen = @(); $lyricLines = @()
            foreach ($k in $mine) {
                $skip = @($k.Labels) + @($k.ClockLine)
                $ls = @($k.Sample.Lines | Where-Object { $l = $_; $skip -notcontains $l -and $l.Text -notmatch '^-?\s?\d{1,2}[:.]\d{2}$' -and @(([string]$l.Text) -split '\s+').Count -ge 2 -and $l.H -ge 0.02 })
                if ($ls) { $seen += [pscustomobject]@{ at = $k.T; lines = @($ls | Sort-Object Y | Select-Object -First 4 | ForEach-Object { $_.Text }) }; $lyricLines += $ls }
            }
            # only text that CHANGES is lyrics: a line that reads the same in most looks is a caption or a label of some other kind
            if ($seen.Count -ge 3) { $common = @($seen | ForEach-Object { $_.lines } | Group-Object | Where-Object { $_.Count -ge 0.6 * $seen.Count } | ForEach-Object { $_.Name }); if ($common) { $lyricLines = @($lyricLines | Where-Object { $common -notcontains $_.Text }); $seen = @($seen | ForEach-Object { [pscustomobject]@{ at = $_.at; lines = @($_.lines | Where-Object { $common -notcontains $_ }) } } | Where-Object { @($_.lines).Count }) } }
            $s.lyricsSeen = @($seen); $s.lyrics = Get-BoxAround $lyricLines
            if ($sound) { $tot = 0; $hit = 0; foreach ($p in $s.parts) { for ($t = [int][Math]::Ceiling($p.start); $t -lt [int]$p.end; $t++) { $tot++; if (@($soundSpans | Where-Object { $t -ge $_.start -and $t -lt $_.end }).Count) { $hit++ } } }; if ($tot) { $s.soundAgrees = [Math]::Round($hit / [double]$tot, 2) } }
        }
    }
    foreach ($sp in $soundSpans) {
        $covered = 0.0; foreach ($s in $songs) { foreach ($p in $s.parts) { $covered += [Math]::Max(0.0, [Math]::Min($sp.end, $p.end) - [Math]::Max($sp.start, $p.start)) } }
        if ($covered / [Math]::Max(1.0, $sp.end - $sp.start) -ge 0.5) { continue }
        $s = & $newSong; $s.id = $songs.Count + 1
        $s.parts = @([pscustomobject]@{ start = [Math]::Round($sp.start, 1); end = [Math]::Round($sp.end, 1); from = $null; to = $null; how = 'measured'; by = 'by sound: the sound never dropped the way talk does (to about 2 seconds)' })
        [void]$songs.Add($s)
    }
    $songs = @($songs | Sort-Object { @($_.parts)[0].start }); $n = 0; foreach ($s in $songs) { $n++; $s.id = $n }
    foreach ($s in $songs) { $weak = ($null -ne $s.soundAgrees -and $s.soundAgrees -lt 0.5); if ($weak) { & $say "Song $($s.id): the player's clock says it played, but music was heard for only $([int]($s.soundAgrees * 100)) percent of that time. Treat its times with care." } }

    # 4. the names
    $tools.songBySound = Add-SongNamesBySound $Recording $songs $set $notes
    Set-SongNames $songs
    foreach ($s in $songs) { if ($s.titleDoubt) { & $say "Song $($s.id): $($s.titleDoubt)" } }

    # 5. the people, and who speaks
    $people = if ($samples.Count) { Get-PeopleOnCamera $samples } else { [pscustomobject]@{ count = $null; how = ''; by = ''; seats = @(); looked = 0; note = 'Not looked for.' } }
    $speakers = [pscustomobject]@{ told = $false; why = $(if ($people.count -eq 1) { 'One person is on camera, so talk outside the songs is taken to be theirs (a guess: nobody was matched to a voice).' } else { 'Not worked out: the recording has one mixed sound track, and telling voices apart needs a voice model this app does not have yet. Nobody is named as the speaker of any line.' }) }

    # 6. the words, marked with the song playing under them
    $tr = Get-RecordingWords $Recording $facts $set
    $tr = Add-SongMarks $tr $songs
    $nW = @($tr.words).Count; $nP = @($tr.phrases).Count
    $tools.words = if ($nW) { "Heard by $($tr.ear): $nW words, each with its own time." } elseif ($nP) { "Heard by $($tr.ear): $nP phrases with times (not single words). $($tr.note)" } elseif ([string]$tr.how -eq 'measured') { "Listened with $($tr.ear): no words were heard. $($tr.note)".Trim() } else { [string]$tr.note }
    if ([string]$tr.track -eq 'mic') { & $say 'The words come from the microphone''s own sound track, so they are the creator''s own even while a song plays.' }

    # 7. the talk between the songs
    $talk = @(Get-TalkSpans $songs $facts.seconds $tr)

    $u = [ordered]@{
        version = $script:UnderstandVersion; made = (Get-Date -Format 's'); asked = $asked
        about = 'What Clip Studio understood of this recording before it looked for clips. Times are seconds into the recording. Every fact says how it is known: measured, read (off the screen) or guessed; what could not be found is left empty. The shape is described at the top of Understand-Recording.ps1.'
        recording = $facts; tools = [pscustomobject]$tools; musicBySound = @($soundSpans | ForEach-Object { [pscustomobject]@{ start = $_.start; end = $_.end; how = 'measured' } }); songs = @($songs); talk = @($talk); people = $people; speakers = $speakers; transcript = $tr; notes = @($notes) + @("Made in $([int]$sw.Elapsed.TotalSeconds) seconds.")
    }
    Write-UnderstandingFile $file $u
    $names = @($songs | ForEach-Object { if ($_.title) { "`"$($_.title)`"$(if ($_.artist) { " by $($_.artist)" })" } else { 'a song it could not name' } }) -join ', '
    Write-UnderstandLog "$($facts.name): understood in $([int]$sw.Elapsed.TotalSeconds)s. $(@($songs).Count) song(s)$(if ($names) { ": $names" }). $(@($talk).Count) stretch(es) of talk. People on camera: $(if ($null -eq $people.count) { 'not looked for' } else { $people.count }). Words: $(if ($nW) { "$nW, each timed" } elseif ($nP) { "$nP timed phrases" } else { 'not heard' })."
    return (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json)
}

# ---------- what the moment finder asks ----------
function Get-UnderstoodSongs($u) { if (-not $u) { return @() }; return @($u.songs | ForEach-Object { $_ } | Where-Object { $_ }) }
function Get-SongLabel($song) { if (-not $song) { return '' }; if ([string]$song.title) { return "`"$($song.title)`"$(if ([string]$song.artist) { " by $($song.artist)" })" }; return 'a song the tool could not name' }

# Candidate moments for a Reactions recording, from what was understood: the reaction right after a song stops (a pause
# inside it, or the verdict after it), and the loudest moment while it plays (a shout or a laugh over the music).
# Each one carries the song that caused it. $levels is the per-second loudness (dB) the finder already has.
function Get-ReactionCandidates($u, [double[]]$levels, [int]$recSeconds) {
    $out = @()
    foreach ($s in (Get-UnderstoodSongs $u)) {
        foreach ($p in @($s.parts | ForEach-Object { $_ })) {
            $ps = [double]$p.start; $pe = [double]$p.end
            $talk = @($u.talk | ForEach-Object { $_ } | Where-Object { [Math]::Abs([double]$_.start - $pe) -le 1.5 }) | Select-Object -First 1
            if ($talk -and ($talk.end - $talk.start) -ge 4) {
                $peak = [int][Math]::Min($recSeconds - 1, [Math]::Round($pe + 3))
                $out += [pscustomobject]@{ PeakSec = $peak; Why = 'reaction'; Kind = [string]$talk.kind; SongId = [int]$s.id; SongStart = $ps; SongEnd = $pe; TalkEnd = [double]$talk.end; Words = [int]$talk.words
                                           WinStart = [int][Math]::Max(0, $pe - 45); WinLen = [int][Math]::Min($recSeconds - [Math]::Max(0, $pe - 45), 90) }
            }
            if ($levels -and $pe - $ps -ge 40) {
                $a = [int]($ps + 10); $b = [int][Math]::Min($levels.Length - 1, $pe - 10); if ($b - $a -lt 10) { continue }
                $seg = $levels[$a..$b]; $med = ($seg | Sort-Object)[[int]($seg.Count / 2)]; $best = -1; $bv = $med + 6.0
                for ($t = $a; $t -le $b; $t++) { if ($levels[$t] -gt $bv) { $bv = $levels[$t]; $best = $t } }
                if ($best -ge 0) { $out += [pscustomobject]@{ PeakSec = $best; Why = 'reaction'; Kind = 'during'; SongId = [int]$s.id; SongStart = $ps; SongEnd = $pe; TalkEnd = $pe; Words = 0; WinStart = [int][Math]::Max(0, $best - 60); WinLen = [int][Math]::Min($recSeconds - [Math]::Max(0, $best - 60), 90) } }
            }
        }
    }
    return @($out | Sort-Object PeakSec)
}

# Which song a clip belongs to: the one playing inside it, else the one that stopped shortly before it began.
# Returns the note kept with the found clip (clips.json "song"), or $null when no song is near.
function Get-SongForMoment($u, [double]$start, [double]$length, [int]$songId = 0) {
    $end = $start + $length; $best = $null; $bestIn = 0.0; $bestPart = $null
    foreach ($s in (Get-UnderstoodSongs $u)) { foreach ($p in @($s.parts | ForEach-Object { $_ })) {
        $in = [Math]::Max(0.0, [Math]::Min($end, [double]$p.end) - [Math]::Max($start, [double]$p.start))
        if ($songId -and [int]$s.id -eq $songId -and $in -gt 0) { $in += 100000 }
        if ($in -gt $bestIn) { $bestIn = $in; $best = $s; $bestPart = $p }
    } }
    $relation = 'plays in the clip'
    if (-not $best) {
        $gap = 120.0
        foreach ($s in (Get-UnderstoodSongs $u)) { foreach ($p in @($s.parts | ForEach-Object { $_ })) { $g = $start - [double]$p.end; if ($g -ge 0 -and $g -lt $gap) { $gap = $g; $best = $s; $bestPart = $p } } }
        if (-not $best) { return $null }
        $relation = "stopped $([int]$gap) seconds before the clip starts; the song itself is not in the clip"
    }
    $from = [Math]::Round([Math]::Max(0.0, [double]$bestPart.start - $start), 1); $to = [Math]::Round([Math]::Min($length, [double]$bestPart.end - $start), 1)
    return [pscustomobject][ordered]@{ id = [int]$best.id; title = [string]$best.title; artist = [string]$best.artist; album = [string]$best.album; titleHow = [string]$best.titleHow
                                       start = [double]$bestPart.start; end = [double]$bestPart.end; inClipFrom = $(if ($relation -eq 'plays in the clip') { $from } else { $null }); inClipTo = $(if ($relation -eq 'plays in the clip') { $to } else { $null }); relation = $relation }
}

# What was said between two moments of the recording, from what was understood, as timed lines for the AI judge.
# Lines heard while a song played say so: they may be the song's own words. Returns @() when the words were not heard.
function Get-UnderstoodLines($u, [double]$from, [double]$length) {
    if (-not $u -or -not $u.transcript) { return @() }
    return @($u.transcript.phrases | ForEach-Object { $_ } | Where-Object { $_ -and [double]$_.end -gt $from -and [double]$_.start -lt $from + $length } | ForEach-Object {
        $tag = ''; if ([int]$_.song -and -not $_.trusted) { $tag = $(if ($_.lyricOnScreen) { '(song playing; the screen shows these words as a lyric) ' } else { '(song playing: may be the song''s own words) ' }) }
        [pscustomobject]@{ Start = [double]$_.start; End = [double]$_.end; Text = $tag + [string]$_.text; Song = [int]$_.song }
    })
}
function Test-UnderstoodWords($u) { return [bool]($u -and $u.transcript -and @($u.transcript.phrases | ForEach-Object { $_ } | Where-Object { $_ }).Count) }

# Run by itself: understand one recording and say what was found.
if ($UnderstandThis) {
    . (Join-Path $PSScriptRoot 'Common.ps1')
    if ($UnderstandSettings -and (Test-Path $UnderstandSettings)) { $script:SettingsFile = $UnderstandSettings }
    $u = Get-RecordingUnderstanding $UnderstandThis -Again:$UnderstandAgain
    if (-not $u) { 'Not understood (see ClipHotkeys.log).'; exit 1 }
    "Understood: $(Join-Path (Get-RecordingClipsFolder $UnderstandThis) 'understanding.json')"
    foreach ($s in (Get-UnderstoodSongs $u)) { "  Song $($s.id): $(Get-SongLabel $s)  [$($s.titleBy)]"; foreach ($p in @($s.parts)) { "      plays $($p.start) to $($p.end) s  ($($p.how))" } }
    foreach ($t in @($u.talk)) { "  Talk $($t.start) to $($t.end) s: $($t.kind)$(if ($t.about) { ", about song $($t.about)" }), $($t.words) words" }
    "  People on camera: $($u.people.count). Words: $($u.tools.words)"
}
