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
#       titleHow, titleBy    how the name is known and from what; titleDoubt when the screen and the sound disagree, or when
#                            the line read does not read as real words (then the title is left empty)
#       onScreen             the two lines read at the top of the player, beside the album art (titleLine, artistLine), as read:
#                            the lines that stay the same for as long as the song plays (lyric lines change), never the lyrics
#       bySound              what naming it by its sound gave (title, artist), or why that was not done
#       parts[]              each stretch it played: start, end (seconds into the recording), from, to (the song's own
#                            clock at those moments, when a player clock was read), how, by
#       length               how long the whole song is, in seconds, as the player says (its clock plus the time left), or null
#       soundAgrees          of the seconds a player clock says it played, the share where music was also heard
#       player, lyrics       where the player's labels and the lyric lines sit in the frame (x, y, w, h as parts of 1), or null
#       lyricsSeen[]         lyric lines read off the screen while it played: at (seconds), lines
#   talk[]                   the stretches where no song plays: start, end, kind ("before" the first song, a "pause"
#                            inside a song, "after" a song), about (the id of the song it is about), aboutHow, words
#   people                   count (people on camera), how, by, seats[] (where each face usually is), looked, note
#   speakers                 who is speaking when (two people on camera): told (true or false), why (the result in plain
#                            words), method ("voice" or "mouth"), voice (how far the two voices could be told apart: sure,
#                            agree, chance, bar), lines and linesTold, turns[] (start, end, seat, how, sure). Person 1 is
#                            the one on the left of the camera picture, person 2 the one on the right. Fails closed: a
#                            word or a line that cannot be told is "not told", and nobody is guessed.
#   transcript               ear (what heard it), track ("mixed" or "mic"), wordTimes (true when every word has a time),
#       words[]              s, e (seconds), w (the word), song (the id of the song playing under it, or 0), and when who
#                            speaks was worked out: p (person 1 or 2, or 0 for not told), ph (how it is known: "voice",
#                            "voice and mouth" or "mouth"), pc (how sure, 0 to 1, a rough figure)
#       phrases[]            start, end, text, song (id or 0), trusted (false while a song plays: those words may be the
#                            song's own, never the creator's), lyricOnScreen (true when the screen showed the same words as a lyric),
#                            speaker (1, 2 or 0), speakerHow ("voice", "voice and mouth", "mouth" or "not told"), speakerSure
#   notes[]                  what happened while it was made, in plain words
#
# WHAT NEEDS WHAT (everything is optional except ffmpeg; without a piece, that part is left out and "tools" says so):
#   when a song plays, by sound      ffmpeg only. Music is sound that never drops for seconds on end; talk has gaps.
#   the player's clock, title, lyrics   the text reader built into Windows 10 and 11 (nothing to install)
#   people on camera                 the face finder built into Windows 10 and 11
#   who is speaking when             Python with helpers\speakers.py, numpy, and for the voices onnxruntime with a speaker
#                                    model file already on the PC ("voiceModel" in settings.json says where; without one the
#                                    voices are not compared and only a clearly moving mouth names a line). Nothing is fetched.
#   words with a time each           Python with helpers\understand.py and an ear already on the PC (see helpers\requirements.txt)
#   words as timed phrases           the app's own speech model (tools\models), when Python or its ear is missing
#   naming a song by its sound       OFF unless it is turned on ("songBySound": true in settings.json). It needs Python with
#                                    the shazamio package, and the internet: a 15 second piece of each SONG is sent to Shazam,
#                                    the only thing this stage ever sends off the PC. While it is off, a song's title comes
#                                    from the player on screen only, and nothing is sent anywhere.
# Settings (settings.json, all optional): "understand": "off" turns the whole stage off; "understandWords": "off" skips
# the words; "understandScreen": false skips reading the screen and counting faces; "songBySound": true (see above); "pythonPath";
# "understandSpeakers": "off" skips working out who speaks; "voiceModel": the speaker model file to use.
# ASCII-only source.
param([string]$UnderstandThis, [switch]$UnderstandAgain, [string]$UnderstandSettings)

$script:UnderstandVersion = 1
$script:UnderstandHelper = Join-Path (Join-Path $PSScriptRoot 'helpers') 'understand.py'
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
    $o = [ordered]@{ understand = 'auto'; understandWords = 'auto'; understandScreen = $true; songBySound = $false; pythonPath = ''; understandSpeakers = 'auto'; voiceModel = '' }      # naming a song by its sound sends a piece of it to Shazam, so it is off until asked for
    try { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json; foreach ($k in @($o.Keys)) { if ($j.PSObject.Properties[$k] -and $null -ne $j.$k) { $o[$k] = $j.$k } } } catch { Add-SilentError $_ }
    return [pscustomobject]$o
}

function Get-RecordingFacts([string]$file) {
    $ff = Get-ClipFfmpeg; if (-not $ff) { throw 'the video tool (ffmpeg) was not found on this PC' }
    $probe = Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe'); $it = Get-Item -LiteralPath $file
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
    $ff = Get-ClipFfmpeg; $raw = Join-Path (Get-ClipTempDir) ("understand-{0}.raw" -f [Guid]::NewGuid().ToString('N'))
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
    $shot = Join-Path (Get-ClipTempDir) ("understand-{0}.jpg" -f [Guid]::NewGuid().ToString('N')); $out = New-Object Collections.ArrayList
    # small text is read better from a larger picture: a recording under 2560 wide is doubled first
    $vf = @(); if ($width -gt 0 -and $width -lt 2560) { $vf = @('-vf', 'scale=iw*2:ih*2:flags=lanczos') }
    if (Test-ClipDrawingRoute) { Add-Type -AssemblyName System.Drawing }
    try {
        for ($t = [Math]::Min(2.0, $seconds / 2); $t -lt $seconds - 0.5; $t += $step) {
            Remove-Item $shot -Force -ErrorAction SilentlyContinue
            [void](Invoke-ClipFfmpeg $ff (@('-hide_banner', '-loglevel', 'error', '-y', '-ss', $t.ToString('0.###', $script:Inv), '-i', $file, '-frames:v', '1', '-update', '1') + $vf + @('-q:v', '2', $shot)) 'BelowNormal')
            if (-not (Test-Path $shot)) { continue }
            $lines = @(); $faces = @()
            try { $lines = @(Read-ImageText $shot) } catch { Add-SilentError $_ }
            if ($wantFaces) { try { $wh = Get-ClipImageSize $shot; $iw = [double]$wh[0]; $ih = [double]$wh[1]; $faces = @(Find-FacesInImage $shot | ForEach-Object { [pscustomobject]@{ X = $_.X / $iw; Y = $_.Y / $ih; W = $_.Width / $iw; H = $_.Height / $ih } }) } catch { Add-SilentError $_ } }
            [void]$out.Add([pscustomobject]@{ T = [Math]::Round($t, 2); Lines = $lines; Faces = $faces })
        }
    } finally { Remove-Item $shot -Force -ErrorAction SilentlyContinue }
    return [pscustomobject]@{ Step = $step; Samples = @($out) }
}

function ConvertTo-PlainKey([string]$s) { return (([string]$s).ToLower() -replace '\(.*?\)', ' ' -replace '[^a-z0-9]+', ' ').Trim() }
# 1:25 -> 85. The reader often sees a zero as the letter o (0:00 comes back as o:oo), so that is allowed for.
function ConvertFrom-ClockText([string]$s) { $s = ([string]$s).Trim(); if ($s -cmatch '^[0-9oO]{1,2}:[0-9oO]{2}$' -and $s -match '[0-9:]') { $s = $s -replace '[oO]', '0'; if ($s -match '^(\d{1,2}):(\d{2})$') { return [int]$Matches[1] * 60 + [int]$Matches[2] } }; return $null }

# How many single-letter changes turn one short text into the other.
function Get-LineEditDistance([string]$a, [string]$b) {
    $n = $a.Length; $m = $b.Length; if (-not $n) { return $m }; if (-not $m) { return $n }
    $prev = New-Object 'int[]' ($m + 1); $cur = New-Object 'int[]' ($m + 1); for ($j = 0; $j -le $m; $j++) { $prev[$j] = $j }
    for ($i = 1; $i -le $n; $i++) {
        $cur[0] = $i
        for ($j = 1; $j -le $m; $j++) { $c = 1; if ($a[$i - 1] -ceq $b[$j - 1]) { $c = 0 }; $cur[$j] = [Math]::Min([Math]::Min($prev[$j] + 1, $cur[$j - 1] + 1), $prev[$j - 1] + $c) }
        $t = $prev; $prev = $cur; $cur = $t
    }
    return $prev[$m]
}
# The same line of text, read twice: the letters agree but for a slip or two of the text reader ("Be" for "Bc").
function Test-SimilarText([string]$a, [string]$b) {
    $x = ConvertTo-PlainKey $a; $y = ConvertTo-PlainKey $b; if (-not $x -or -not $y) { return $false }; if ($x -eq $y) { return $true }
    $m = [Math]::Max($x.Length, $y.Length); if ([Math]::Abs($x.Length - $y.Length) -gt 0.25 * $m) { return $false }
    return ((Get-LineEditDistance $x $y) -le 0.2 * $m)
}
# $cand[$i] is the lines read inside the player (above its clock) at look $i. Returns the title line and the artist line
# under it for that look, as Title, Artist and Score, or $null. Only a line that the look before or after reads again in
# about the same place can be one (a lyric line changes from look to look); the two must sit one under the other; the
# pair seen in the most of the looks around wins (a lyric that holds still while the song is paused is seen in few).
function Get-StableLabelPair($cand, [int]$i, [int]$reach = 6) {
    $lines = @($cand[$i]); if ($lines.Count -lt 2) { return $null }
    $near = { param($l, $j) foreach ($m in @($cand[$j])) { if ([Math]::Abs($l.Y - $m.Y) -le 0.035 -and (Test-SimilarText ([string]$l.Text) ([string]$m.Text))) { return $true } }; return $false }
    $info = @()
    foreach ($l in @($lines | Sort-Object Y)) {
        $adj = $false; foreach ($j in ($i - 1), ($i + 1)) { if ($j -ge 0 -and $j -lt @($cand).Count -and (& $near $l $j)) { $adj = $true } }
        if (-not $adj) { continue }
        $c = 0; for ($j = [Math]::Max(0, $i - $reach); $j -le [Math]::Min(@($cand).Count - 1, $i + $reach); $j++) { if ($j -ne $i -and (& $near $l $j)) { $c++ } }
        $info += [pscustomobject]@{ Line = $l; Seen = $c }
    }
    $best = $null
    for ($k = 0; $k + 1 -lt $info.Count; $k++) {
        $a = $info[$k].Line; $b = $info[$k + 1].Line; $gap = $b.Y - ($a.Y + $a.H)
        if ($gap -gt [Math]::Max($a.H, $b.H) -or $gap -lt -0.01) { continue }
        $score = [Math]::Min($info[$k].Seen, $info[$k + 1].Seen)
        if (-not $best -or $score -gt $best.Score) { $best = [pscustomobject]@{ Title = $a; Artist = $b; Score = $score } }
    }
    return $best
}
# Looks that read one text a little differently each time are given the reading seen most often (a dash beats none,
# then the longer): $prop is 'Title' or 'ArtistLine'.
function Set-CanonicalReadings($looks, [string]$prop) {
    $clusters = @()
    foreach ($k in $looks) {
        $t = [string]$k.$prop; if (-not $t) { continue }
        $c = $clusters | Where-Object { Test-SimilarText $_.Key $t } | Select-Object -First 1
        if (-not $c) { $c = [pscustomobject]@{ Key = $t; Texts = (New-Object Collections.ArrayList) }; $clusters += $c }
        [void]$c.Texts.Add($t)
    }
    foreach ($c in $clusters) {
        $pick = [string](@($c.Texts | Group-Object | Sort-Object @{ e = { $_.Count }; Descending = $true }, @{ e = { if ($_.Name -match '[\u2013\u2014]') { 1 } else { 0 } }; Descending = $true }, @{ e = { $_.Name.Length }; Descending = $true })[0].Name)
        foreach ($k in $looks) { if ([string]$k.$prop -and (Test-SimilarText $c.Key ([string]$k.$prop))) { $k.$prop = $pick } }
    }
}
# Is this text made of real words? '' when it is, else the reason in plain words. A title read off a screen that is
# mostly symbols, digits or broken fragments is not a title. A real word is letters (with an inner ' or -), or a plain
# number; "12!here'd", "- out tho", ",yncbody" are fragments; a long run of letters with no vowel is a fragment too.
# A letter is any letter of any language (accented ones too), and an accented vowel is a vowel.
function Get-WordsDoubt([string]$text) {
    $t = ([string]$text).Trim(); if (-not $t) { return 'nothing was read' }
    $tokens = @($t -split '\s+' | Where-Object { $_ }); $broken = 0; $alpha = 0
    foreach ($k in $tokens) {
        $c = $k.TrimStart([char]39, [char]0x2019, [char]34, '(').TrimEnd([char]39, [char]0x2019, [char]34, ')', ',', '.', '!', '?', ':', ';')      # a quote or bracket may open a word; a stop may close it; anything else in front is a fragment
        if ($c -eq '&' -or $c -eq '+') { continue }
        if ($c -cmatch '^[0-9]{1,4}$') { continue }
        if ($c -cmatch '^\p{L}+([''\u2019-]\p{L}+)*$') {
            # any letter counts, accented ones too; for the vowel test the accents are taken off first (e with an acute is an e)
            $bare = -join @($c.Normalize([Text.NormalizationForm]::FormD).ToCharArray() | Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne [Globalization.UnicodeCategory]::NonSpacingMark })
            if ($c.Length -ge 4 -and $bare -notmatch '[AEIOUYaeiouy\u00C6\u00E6\u00D8\u00F8\u0152\u0153]') { $broken++ } elseif ($c.Length -ge 2) { $alpha++ }; continue
        }
        $broken++
    }
    $flat = ($t -replace '\s', ''); $letters = ([regex]::Matches($flat, '\p{L}')).Count
    if ($alpha -eq 0) { return 'it holds no real word of two letters or more' }
    if ($broken * 6 -gt $tokens.Count) { return "$broken of its $($tokens.Count) pieces are symbols, digits mixed into letters, or broken fragments" }
    if ($letters -lt 0.6 * $flat.Length) { return 'most of its characters are symbols or digits, not letters' }
    return ''
}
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
    # The player's labels: its title and the artist line under it. They are the lines that STAY THE SAME for as long as a
    # song plays (and keep their place); a lyric line changes from one look to the next. So a line within the player's
    # width and above its clock counts as a label only when the look before or after it reads the same line in about
    # the same place (Get-StableLabelPair), and of those the pair that stays longest wins, the topmost on a tie: the
    # title block sits beside the album art at the top of the player, however much lyric lies between it and the clock.
    # (Measured on a lyric view: the two lines just above the clock were LYRIC lines, and a lyric was read as the title.)
    # A line seen in one look only is never taken for a name: no stable pair, no title.
    $sa = @($samples); $cand = @()
    foreach ($s in $sa) {
        $h = $clock.Hits | Where-Object { $_.T -eq $s.T } | Select-Object -First 1
        $refY = if ($h) { $h.Y } else { $clock.Y }
        $cand += ,@($s.Lines | Where-Object { $cx = $_.X + $_.W / 2; $cy = $_.Y + $_.H / 2; $cx -ge $x0 -and $cx -le $x1 -and $cy -lt $refY - 0.015 -and $_.Text -match '[A-Za-z]{3}' })
    }
    $looks = @()
    for ($i = 0; $i -lt $sa.Count; $i++) {
        $s = $sa[$i]
        $h = $clock.Hits | Where-Object { $_.T -eq $s.T } | Select-Object -First 1
        $pair = Get-StableLabelPair $cand $i
        $title = ''; $artistLine = ''; $labels = @()
        if ($pair) { $title = [string]$pair.Title.Text; $artistLine = [string]$pair.Artist.Text; $labels = @($pair.Artist, $pair.Title) }
        $lf = $leftHits | Where-Object { $_.T -eq $s.T } | Select-Object -First 1
        $looks += [pscustomobject]@{ T = $s.T; Elapsed = $(if ($h) { $h.E } else { $null }); Left = $(if ($lf) { $lf.Left } else { $null }); Title = $title; ArtistLine = $artistLine; Labels = $labels; ClockLine = $(if ($h) { $h.Line } else { $null }); Sample = $s }
    }
    # one title read a little differently in different looks ("Let Me Love U Better", "Lct Me Love U Better") is one title: the reading seen most often
    Set-CanonicalReadings $looks 'Title'; Set-CanonicalReadings $looks 'ArtistLine'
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
    $p = Get-Command (Get-ClipToolName 'python') -All -ErrorAction SilentlyContinue | Where-Object { $_.Source -notmatch '\\WindowsApps\\' } | Select-Object -First 1
    if ($p) { $script:UnderstandPy = [pscustomobject]@{ Exe = $p.Source; Pre = @() } }
    return $script:UnderstandPy
}
# Runs the helper and returns what it wrote (an object), or an object with only "error".
function Invoke-UnderstandHelper([string[]]$helperArgs, [int]$timeoutSec = 600, [string]$helper = '') {
    $py = Get-UnderstandPython; if (-not $py) { return [pscustomobject]@{ error = 'Python was not found on this PC' } }
    $outFile = Join-Path (Get-ClipTempDir) ("understand-{0}.json" -f [Guid]::NewGuid().ToString('N'))
    if (-not $helper) { $helper = $script:UnderstandHelper }      # helpers\speakers.py is run the same way (who is speaking, following a face)
    $all = @($py.Pre) + @($helper) + $helperArgs + @('--out', $outFile)
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $py.Exe
    $psi.Arguments = ($all | ForEach-Object { if ($_ -match '[\s"]' -or $_ -eq '') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['HF_HUB_OFFLINE'] = '1'     # a speech model that is not on the disk is never fetched
    try {
        $p = [Diagnostics.Process]::Start($psi)
        try {
            try { $p.PriorityClass = 'BelowNormal' } catch { Add-SilentError $_ }
            $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
            if (-not $p.WaitForExit($timeoutSec * 1000)) { try { Stop-ClipProcessTree $p } catch { Add-SilentError $_ }; return [pscustomobject]@{ error = "it did not finish in $timeoutSec seconds" } }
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
    # naming a song by its sound is the one thing that sends anything off the PC, so what it is set to is always said
    $on = ((Get-UnderstandSettings).songBySound -eq $true)
    if ($on -and -not $s.songBySound) { $miss += 'naming songs by their sound is switched on, but it cannot run (that needs Python with the shazamio package)' }
    $shazam = Get-SongBySoundText $on
    $good = "Ready: when a song plays (by sound), the player read off the screen, people on camera, words one by one ($($s.ears)). $shazam"
    return [pscustomobject]@{ Ok = (-not $miss); Good = $good; Bad = "Works in part. Not on this PC: $($miss -join '; '). See helpers\requirements.txt. $shazam"; SongBySoundOn = $on }
}
# What "name the song by its sound" is set to, and what it sends, in plain words. The setup check and the log say this.
function Get-SongBySoundText([bool]$on) {
    if ($on) { return 'Naming a song by its sound is ON: a 15 second piece of each song is sent to Shazam over the internet ("songBySound": false in settings.json turns it off).' }
    return 'Naming a song by its sound is OFF: a song''s title comes from the player on screen only, and nothing is sent off this PC. Turning it on ("songBySound": true in settings.json) sends a 15 second piece of each song to Shazam over the internet.'
}

# ---------- who is speaking when ----------
# Two people on camera and one mixed sound track: helpers\speakers.py learns the two voices from the recording itself
# (the mouths teach, the voice decides; see that file) and gives every word said with no song under it to person 1 (on
# the left of the camera picture) or person 2 (on the right), or to nobody. It runs here, on this PC, with a speaker
# model that is already on the disk: nothing is fetched and nothing is sent. Without the model, or when the voices
# cannot be trusted for this recording, only a clearly moving mouth names a line. What cannot be told is "not told".
$script:SpeakerHelper = Join-Path (Join-Path $PSScriptRoot 'helpers') 'speakers.py'
$script:SpeakersVersion = 1
# The speaker model file to use: the one settings.json names ("voiceModel"), else one kept with the app's own tools,
# else one a neighbouring project on this PC already keeps. '' when there is none (nothing is ever fetched).
function Get-VoiceModelPath {
    $want = ([string](Get-UnderstandSettings).voiceModel).Trim()
    try { if ($want -and (Test-Path -LiteralPath $want -ErrorAction Stop)) { return $want } } catch { Add-SilentError $_ }      # a path that cannot be one is the same as none
    $places = @((Join-Path (Join-Path (Join-Path (Join-Path $PSScriptRoot 'tools') 'models') 'voice') '*.onnx'), (Join-Path (Join-Path (Join-Path (Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) '*') 'data') 'models') 'voice-id') '*titanet*.onnx'))
    foreach ($pl in $places) { try { $f = Get-ChildItem -Path $pl -File -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1; if ($f) { return $f.FullName } } catch { Add-SilentError $_ } }
    return ''
}
# What this PC has for telling who speaks, in plain words (the setup check can show it). Changes nothing.
function Get-SpeakerSupport {
    $o = [ordered]@{ python = $false; faces = $false; voices = $false; model = (Get-VoiceModelPath); said = '' }
    if (-not (Get-UnderstandPython) -or -not (Test-Path $script:SpeakerHelper)) { $o.said = 'Who is speaking cannot be worked out: Python (or helpers\speakers.py) was not found.'; return [pscustomobject]$o }
    $a = @('check'); if ($o.model) { $a += @('--model', $o.model) }
    $c = Invoke-UnderstandHelper $a 60 $script:SpeakerHelper
    if ($c.PSObject.Properties['error'] -and $c.error) { $o.said = "Who is speaking cannot be worked out: $([string]$c.error)"; return [pscustomobject]$o }
    $o.python = [bool]$c.numpy; $o.faces = [bool]$c.faces; $o.voices = [bool]($c.voiceRunner -and $c.voiceModel)
    $o.said = if (-not $o.python) { 'Who is speaking cannot be worked out: the Python on this PC has no numpy.' }
              elseif ($o.voices) { "Who is speaking: by voice (a speaker model on this PC), taught by the mouths$(if (-not $o.faces) { '; faces are not followed (OpenCV for Python is missing), so each mouth is measured where the person usually sits' })." }
              else { "Who is speaking: by a clearly moving mouth only, because $(if (-not $c.voiceRunner) { 'the onnxruntime package is not installed' } else { 'no speaker model file is on this PC ("voiceModel" in settings.json says where one is)' }). About half the lines stay not told that way." }
    return [pscustomobject]$o
}
# The people on camera as boxes in the recording's own pixels, left to right (somebody seen in under a third of the
# looks was passing through, and is left out).
function Get-SeatsInPixels($people, [int]$w, [int]$h) {
    $out = @(); if (-not $people) { return $out }
    foreach ($s in @($people.seats | ForEach-Object { $_ } | Where-Object { $_ })) {
        if ($null -ne $s.seenIn -and [double]$s.seenIn -lt 0.3) { continue }
        $out += [pscustomobject]@{ x = [Math]::Round([double]$s.x * $w, 1); y = [Math]::Round([double]$s.y * $h, 1); w = [Math]::Round([double]$s.w * $w, 1); h = [Math]::Round([double]$s.h * $h, 1) }
    }
    return @($out | Sort-Object x)
}
# Writes who speaks into the transcript. $marks: for each word (or, when the words have no times of their own, each
# phrase), in order: person (1, 2 or 0), how it is known, how sure. Every word gets p, ph and pc; every phrase gets
# speaker, speakerHow and speakerSure. A phrase is given to a person only when at least half its words are told and
# at least four in five of those are that person's; anything else is "not told". Returns Lines (phrases said with no
# song under them, or from the mic's own track), Told, and Voice / Mouth (how many of the told ones are known which way).
function Set-TranscriptSpeakers($tr, $marks) {
    $res = [pscustomobject]@{ Lines = 0; Told = 0; Voice = 0; Mouth = 0 }
    $ws = @($tr.words | ForEach-Object { $_ } | Where-Object { $_ }); $ps = @($tr.phrases | ForEach-Object { $_ } | Where-Object { $_ }); $ms = @($marks)
    $set = { param($o, [string]$n, $v) $o | Add-Member -NotePropertyName $n -NotePropertyValue $v -Force }
    $mic = ([string]$tr.track -eq 'mic')
    if ($ws.Count) {
        for ($i = 0; $i -lt $ws.Count; $i++) { $m = $null; if ($i -lt $ms.Count) { $m = @($ms[$i]) }
            if ($m -and $m.Count -ge 3 -and [int]$m[0] -gt 0) { & $set $ws[$i] 'p' ([int]$m[0]); & $set $ws[$i] 'ph' ([string]$m[1]); & $set $ws[$i] 'pc' ([Math]::Round([double]$m[2], 2)) }
            else { & $set $ws[$i] 'p' 0; & $set $ws[$i] 'ph' ''; & $set $ws[$i] 'pc' 0 } }
        $at = 0
        foreach ($p in $ps) {
            $mine = @(); while ($at -lt $ws.Count -and [double]$ws[$at].s -lt [double]$p.end - 0.004) { if ([double]$ws[$at].e -gt [double]$p.start + 0.004) { $mine += $ws[$at] }; $at++ }
            $told = @($mine | Where-Object { [int]$_.p -gt 0 }); $who = 0; $how = 'not told'; $sure = 0.0
            if ($mine.Count -and $told.Count * 2 -ge $mine.Count) {
                $g = @($told | Group-Object { [int]$_.p } | Sort-Object Count -Descending)[0]
                if ($g.Count * 5 -ge $told.Count * 4) { $who = [int]$g.Name; $hs = @($g.Group | ForEach-Object { [string]$_.ph }); $how = if ($hs -contains 'voice and mouth') { 'voice and mouth' } elseif ($hs -contains 'voice') { 'voice' } else { 'mouth' }; $sure = [Math]::Round((($g.Group | ForEach-Object { [double]$_.pc } | Measure-Object -Average).Average), 2) }
            }
            & $set $p 'speaker' $who; & $set $p 'speakerHow' $how; & $set $p 'speakerSure' $sure
        }
    } else {
        for ($i = 0; $i -lt $ps.Count; $i++) { $m = $null; if ($i -lt $ms.Count) { $m = @($ms[$i]) }
            if ($m -and $m.Count -ge 3 -and [int]$m[0] -gt 0) { & $set $ps[$i] 'speaker' ([int]$m[0]); & $set $ps[$i] 'speakerHow' ([string]$m[1]); & $set $ps[$i] 'speakerSure' ([Math]::Round([double]$m[2], 2)) }
            else { & $set $ps[$i] 'speaker' 0; & $set $ps[$i] 'speakerHow' 'not told'; & $set $ps[$i] 'speakerSure' 0 } }
    }
    foreach ($p in $ps) { if (-not $mic -and [int]$p.song) { continue }; $res.Lines++; if ([int]$p.speaker -gt 0) { $res.Told++; if ([string]$p.speakerHow -eq 'mouth') { $res.Mouth++ } else { $res.Voice++ } } }
    return $res
}
# Works out who speaks and writes it into the transcript ($tr). Returns the "speakers" part of the understanding.
function Get-RecordingSpeakers([string]$file, $facts, $people, $songs, $soundSpans, $talk, $tr, $set) {
    $no = { param([string]$why) [pscustomobject][ordered]@{ v = $script:SpeakersVersion; told = $false; why = $why } }
    $nobody = 'Nobody is named as the speaker of any line.'
    if ($people -and $people.count -eq 1) { return (& $no 'One person is on camera, so talk outside the songs is taken to be theirs (a guess: nobody was matched to a voice).') }
    if ([string]$set.understandSpeakers -eq 'off') { return (& $no "Not worked out: it is switched off in settings (`"understandSpeakers`": `"off`"). $nobody") }
    $seats = @(Get-SeatsInPixels $people ([int]$facts.width) ([int]$facts.height))
    if ($seats.Count -ne 2) { return (& $no "Not worked out: who speaks is worked out for two people on camera, and $(if ($people -and $null -ne $people.count) { "$($seats.Count) were found" } else { 'the people were not looked for' }). $nobody") }
    $units = @($tr.words | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { , @([double]$_.s, [double]$_.e) })
    if (-not $units) { $units = @($tr.phrases | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { , @([double]$_.start, [double]$_.end) }) }
    if (-not $units) { return (& $no "Not worked out: the words of this recording were not heard, so there is no line to give to anybody. $nobody") }
    if (-not (Get-UnderstandPython) -or -not (Test-Path $script:SpeakerHelper)) { return (& $no "Not worked out: that needs Python with helpers\speakers.py, and it was not found on this PC. $nobody") }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return (& $no "Not worked out: the video tool is missing. $nobody") }
    $mic = ([string]$tr.track -eq 'mic')
    # from the microphone's own sound track the song is not in the sound, so every stretch can be learned from and named
    if ($mic) { $spans = @(, @(0.0, [double]$facts.seconds)); $music = @() }
    else {
        $spans = @($talk | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { , @([double]$_.start, [double]$_.end) })
        $music = @(foreach ($s in @($songs)) { foreach ($p in @($s.parts)) { if ($p) { , @([double]$p.start, [double]$p.end) } } }) + @($soundSpans | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { , @([double]$_.start, [double]$_.end) })
    }
    if (-not $spans) { return (& $no "Not worked out: no stretch of talk without a song under it was found to learn the voices from. $nobody") }
    $job = [ordered]@{ recording = $file; ffmpeg = $ff; width = [int]$facts.width; height = [int]$facts.height; audio = $(if ($mic) { 1 } else { 0 }); seats = @($seats); spans = @($spans); music = @($music); words = @($units); model = (Get-VoiceModelPath) }
    $jobFile = Join-Path (Get-ClipTempDir) ("understand-who-{0}.json" -f [Guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($jobFile, (ConvertTo-Json -InputObject $job -Depth 6 -Compress), (New-Object Text.UTF8Encoding($false)))
        $res = Invoke-UnderstandHelper @('who', '--job', $jobFile) ([int][Math]::Max(900, [double]$facts.seconds * 2)) $script:SpeakerHelper
    } finally { Remove-Item $jobFile -Force -ErrorAction SilentlyContinue }
    if ($res.PSObject.Properties['error'] -and $res.error) { return (& $no "Not worked out: the helper could not do it ($([string]$res.error)). $nobody") }
    $n = Set-TranscriptSpeakers $tr @($res.words)
    $why = [string]$res.why + " Of $($n.Lines) line(s), $($n.Told) are given to a person ($($n.Voice) by voice, $($n.Mouth) by the mouth alone) and $($n.Lines - $n.Told) are not told."
    return [pscustomobject][ordered]@{ v = $script:SpeakersVersion; told = [bool]$res.told; why = $why; method = [string]$res.method
        seats = 'person 1 is on the left of the camera picture, person 2 on the right'; voice = $res.voice; used = $res.used
        lines = $n.Lines; linesTold = $n.Told; linesByVoice = $n.Voice; linesByMouth = $n.Mouth; turns = @($res.turns | ForEach-Object { $_ } | Where-Object { $_ }) }
}
# An understanding made before who speaks was worked out: it is worked out now and saved into the file (the words are
# not heard again, and nothing else in the file changes). Returns $true when the file was changed.
function Add-MissingSpeakers([string]$Recording, $u, [string]$file) {
    if (-not $u -or -not $u.transcript) { return $false }
    if ($u.PSObject.Properties['speakers'] -and $u.speakers -and $u.speakers.PSObject.Properties['v'] -and [int]$u.speakers.v -ge $script:SpeakersVersion) { return $false }
    $sp = Get-RecordingSpeakers $Recording $u.recording $u.people @($u.songs | ForEach-Object { $_ }) @($u.musicBySound | ForEach-Object { $_ }) @($u.talk | ForEach-Object { $_ }) $u.transcript (Get-UnderstandSettings)
    $o = [ordered]@{}; foreach ($pr in $u.PSObject.Properties) { $o[$pr.Name] = $pr.Value }
    $o['speakers'] = $sp
    $o['notes'] = @($u.notes) + @("Who is speaking when was worked out afterwards: $(if ($sp.told) { "$($sp.linesTold) of $($sp.lines) lines are given to a person" } else { 'nobody could be named' }).")
    Write-UnderstandingFile $file $o
    Write-UnderstandLog "$([IO.Path]::GetFileName($Recording)): who is speaking when: $([string]$sp.why)"
    return $true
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
        $wav = Join-Path (Get-ClipTempDir) ("understand-{0}.wav" -f [Guid]::NewGuid().ToString('N'))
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
    if ($set.songBySound -ne $true) { foreach ($s in $songs) { $s.bySound.note = 'not asked: naming a song by its sound is switched off' }; return 'switched off, as it is unless you turn it on: titles come from the player on screen only, and nothing was sent off this PC. Turning it on ("songBySound": true in settings.json) sends a 15 second piece of each song to Shazam.' }
    if (-not (Get-UnderstandPython)) { foreach ($s in $songs) { $s.bySound.note = 'not asked: Python was not found' }; return 'not done: Python (or helpers\understand.py) was not found on this PC' }
    $ff = Get-ClipFfmpeg; $dir = Join-Path (Get-ClipTempDir) ("understand-id-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dir | Out-Null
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
        elseif ($scr) {
            $doubt = Get-WordsDoubt $scr
            if ($doubt) { $s.title = ''; $s.artist = ''; $s.album = ''; $s.titleHow = ''; $s.titleBy = 'not established: the title line read on the player did not read as real words'; $s.titleDoubt = "The title line read off the player on screen, `"$scr`", is not a title: $doubt. Left empty, never guessed." }
            else {
                $artDoubt = ''; if ($scrArtist) { $artDoubt = Get-WordsDoubt $scrArtist }
                if ($artDoubt) { $scrArtist = ''; $scrAlbum = '' }
                $s.title = $scr; $s.artist = $scrArtist; $s.album = $scrAlbum; $s.titleHow = 'read'; $s.titleBy = 'read on the player on screen (the title line at the top of the player, one of the two lines that stay the same while the song plays); not checked by sound' + $(if ($artDoubt) { '; the artist line read beside it did not read as a name, so no artist is given' } else { '' })
            }
        }
        else { $s.title = ''; $s.artist = ''; $s.titleHow = ''; $s.titleBy = 'not established: no player title was read and its sound was not recognised' }
        # An album that is the title cut short by the player's width is not an album. The rule: the album is a shorter
        # start of the title, of three words or more, that stops INSIDE a word of the title ("Let Me Love U Be" in front of
        # "Let Me Love U Better"). An album that ends on a whole word of the title ("Asleep" in "Asleep Talking") is real, and
        # so is one equal to the title (a single named like its album).
        if ([string]$s.album -and [string]$s.title -and (Test-AlbumIsCutTitle ([string]$s.album) ([string]$s.title))) {
            $cut = [string]$s.album; $s.album = ''
            $s.titleBy = ([string]$s.titleBy + "; the album read beside the artist (`"$cut`") is the title cut short by the width of the player, so no album is given")
        }
    }
}
# Is this album only the start of the title, cut off in the middle of a word by the player's width? See Set-SongNames.
function Test-AlbumIsCutTitle([string]$album, [string]$title) {
    $plain = { param($x) ((([string]$x).ToLower() -replace '\(.*?\)', ' ') -replace '[^\p{L}\p{N}]+', ' ').Trim() }
    $a = & $plain $album; $t = & $plain $title
    if (-not $a -or $a.Length -ge $t.Length -or -not $t.StartsWith($a)) { return $false }
    if (@($a -split ' ').Count -lt 3) { return $false }
    return ($t[$a.Length] -ne ' ')
}

function Write-UnderstandingFile([string]$path, $u) {
    New-Item -ItemType Directory -Force (Split-Path $path -Parent) | Out-Null
    $rows = @(); foreach ($k in $u.Keys) { $rows += ('  ' + (ConvertTo-Json -InputObject ([string]$k)) + ': ' + (ConvertTo-Json -InputObject $u[$k] -Depth 9 -Compress)) }
    Save-TextSafe $path ("{`r`n" + ($rows -join ",`r`n") + "`r`n}`r`n")
}

# An understanding made before a song's whole length was kept has the player's clock but no length, and the player bar
# on a clip then has no progress line. The length is read here from a few looks at the player (its clock plus the time
# left, on the same row), and saved into the file. Two looks have to agree. Returns $true when the file was changed.
function Add-MissingSongLength([string]$Recording, $u, [string]$file) {
    $need = @($u.songs | ForEach-Object { $_ } | Where-Object { $_ -and $_.player -and (-not $_.PSObject.Properties['length'] -or $null -eq $_.length) -and @($_.parts | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from }).Count })
    if (-not $need) { return $false }
    $reader = $null; try { $reader = Get-ScreenReader } catch { Add-SilentError $_ }; if (-not $reader) { return $false }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return $false }
    $shot = Join-Path (Get-ClipTempDir) ("understand-len-{0}.jpg" -f [Guid]::NewGuid().ToString('N')); $changed = $false
    $vf = @(); if ([int]$u.recording.width -gt 0 -and [int]$u.recording.width -lt 2560) { $vf = @('-vf', 'scale=iw*2:ih*2:flags=lanczos') }
    try {
        foreach ($s in $need) {
            $sums = @(); $bx = $s.player
            foreach ($p in @($s.parts | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from -and ([double]$_.end - [double]$_.start) -ge 6 })) {
                foreach ($frac in 0.3, 0.5, 0.7, 0.2, 0.8) {
                    if ($sums.Count -ge 3) { break }
                    $t = [double]$p.start + $frac * ([double]$p.end - [double]$p.start); Remove-Item $shot -Force -ErrorAction SilentlyContinue
                    [void](Invoke-ClipFfmpeg $ff (@('-hide_banner', '-loglevel', 'error', '-y', '-ss', $t.ToString('0.###', $script:Inv), '-i', $Recording, '-frames:v', '1', '-update', '1') + $vf + @('-q:v', '2', $shot)) 'BelowNormal')
                    if (-not (Test-Path $shot)) { continue }
                    $lines = @(); try { $lines = @(Read-ImageText $shot) } catch { Add-SilentError $_ }
                    # only what sits in and just under the player's own labels
                    $near = @($lines | Where-Object { $cx = $_.X + $_.W / 2; $cy = $_.Y + $_.H / 2; $cx -ge [double]$bx.x - 0.06 -and $cx -le [double]$bx.x + [double]$bx.w + 0.06 -and $cy -ge [double]$bx.y - 0.03 -and $cy -le [double]$bx.y + [double]$bx.h + 0.08 })
                    foreach ($c in $near) { $e = ConvertFrom-ClockText $c.Text; if ($null -eq $e) { continue }
                        $l = $near | Where-Object { $_.Text -match '^-\s?(\d{1,2}):(\d{2})$' -and [Math]::Abs(($_.Y + $_.H / 2) - ($c.Y + $c.H / 2)) -lt 0.015 -and $_.X -gt $c.X } | Select-Object -First 1
                        if ($l -and $l.Text -match '^-\s?(\d{1,2}):(\d{2})$') { $sums += ($e + [int]$Matches[1] * 60 + [int]$Matches[2]); break } }
                }
            }
            if ($sums.Count -ge 2) { $g = @($sums) | Group-Object | Sort-Object Count -Descending | Select-Object -First 1
                if ($g.Count -ge 2 -and [int]$g.Name -gt 5) { $s | Add-Member -NotePropertyName length -NotePropertyValue ([int]$g.Name) -Force; $changed = $true } }
        }
    } finally { Remove-Item $shot -Force -ErrorAction SilentlyContinue }
    if ($changed) {
        $o = [ordered]@{}; foreach ($pr in $u.PSObject.Properties) { $o[$pr.Name] = $pr.Value }
        $o['notes'] = @($u.notes) + @('The whole length of a song was read from the player afterwards (its clock plus the time left), so its progress line can be drawn on clips.')
        Write-UnderstandingFile $file $o
        Write-UnderstandLog "$([IO.Path]::GetFileName($Recording)): the whole length of $(@($need | Where-Object { $null -ne $_.length }).Count) song(s) was read from the player and added to what is understood of the recording"
    }
    return $changed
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
        try { $old = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-ClipJson; if ([int]$old.version -eq $script:UnderstandVersion -and [string]$old.asked -eq $asked -and [string]$old.recording.name -eq $facts.name -and [long]$old.recording.size -eq [long]$facts.size -and [string]$old.recording.modified -eq $facts.modified) {
            # a file made before the song's whole length was kept: it is read now, so the player bar can draw its progress line
            try { if (Add-MissingSongLength $Recording $old $file) { $old = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-ClipJson } } catch { Add-SilentError $_ }
            # a file made before who speaks was worked out: that is added now (the words are not heard again)
            try { if (Add-MissingSpeakers $Recording $old $file) { $old = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-ClipJson } } catch { Add-SilentError $_ }
            return $old } } catch { Add-SilentError $_ }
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
    $newSong = { [pscustomobject][ordered]@{ id = 0; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = ''; artistLine = '' }; bySound = $null; parts = @(); length = $null; soundAgrees = $null; player = $null; lyrics = $null; lyricsSeen = @() } }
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
            # how long the whole song is: the clock plus the time left, as most looks read it (the progress line in a clip needs it)
            $tk = ConvertTo-PlainKey $s.onScreen.titleLine; if ($tk -and $clock.Totals[$tk]) { $s.length = [int](@($clock.Totals[$tk]) | Group-Object | Sort-Object Count -Descending | Select-Object -First 1).Name }
            # the title was not read in the looks that had both numbers (or it read differently): the looks inside this song's own stretches still say it
            if ($null -eq $s.length) { $sums = @($mine | Where-Object { $null -ne $_.Elapsed -and $null -ne $_.Left } | ForEach-Object { [int]$_.Elapsed + [int]$_.Left }); if ($sums.Count) { $s.length = [int](@($sums) | Group-Object | Sort-Object Count -Descending | Select-Object -First 1).Name } }
            # only the time left was read: the clock at that look is worked out from the stretch the song played
            if ($null -eq $s.length) { $sums = @(foreach ($k in @($mine | Where-Object { $null -ne $_.Left })) { $kp = $s.parts | Where-Object { $k.T -ge $_.start - 0.5 -and $k.T -le $_.end + 0.5 } | Select-Object -First 1; if ($kp -and $null -ne $kp.from) { [int][Math]::Round([double]$kp.from + ($k.T - [double]$kp.start) + [int]$k.Left) } }); if ($sums.Count -ge 2) { $s.length = [int](@($sums | Sort-Object)[[int]($sums.Count / 2)]) } }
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
    $speakers = $null      # worked out below, once the words and the talk between the songs are known

    # 6. the words, marked with the song playing under them
    $tr = Get-RecordingWords $Recording $facts $set
    $tr = Add-SongMarks $tr $songs
    $nW = @($tr.words).Count; $nP = @($tr.phrases).Count
    $tools.words = if ($nW) { "Heard by $($tr.ear): $nW words, each with its own time." } elseif ($nP) { "Heard by $($tr.ear): $nP phrases with times (not single words). $($tr.note)" } elseif ([string]$tr.how -eq 'measured') { "Listened with $($tr.ear): no words were heard. $($tr.note)".Trim() } else { [string]$tr.note }
    if ([string]$tr.track -eq 'mic') { & $say 'The words come from the microphone''s own sound track, so they are the creator''s own even while a song plays.' }

    # 7. the talk between the songs
    $talk = @(Get-TalkSpans $songs $facts.seconds $tr)

    # 8. who is speaking when (two people on camera): the voices are learned from this recording, on this PC
    try { $speakers = Get-RecordingSpeakers $Recording $facts $people $songs $soundSpans $talk $tr $set }
    catch { Add-SilentError $_; $speakers = [pscustomobject][ordered]@{ v = $script:SpeakersVersion; told = $false; why = "Not worked out: it could not be done ($($_.Exception.Message)). Nobody is named as the speaker of any line." } }
    $tools.speakers = [string]$speakers.why

    $u = [ordered]@{
        version = $script:UnderstandVersion; made = (Get-Date -Format 's'); asked = $asked
        about = 'What Clip Studio understood of this recording before it looked for clips. Times are seconds into the recording. Every fact says how it is known: measured, read (off the screen) or guessed; what could not be found is left empty. The shape is described at the top of Understand-Recording.ps1.'
        recording = $facts; tools = [pscustomobject]$tools; musicBySound = @($soundSpans | ForEach-Object { [pscustomobject]@{ start = $_.start; end = $_.end; how = 'measured' } }); songs = @($songs); talk = @($talk); people = $people; speakers = $speakers; transcript = $tr; notes = @($notes) + @("Made in $([int]$sw.Elapsed.TotalSeconds) seconds.")
    }
    Write-UnderstandingFile $file $u
    $names = @($songs | ForEach-Object { if ($_.title) { "`"$($_.title)`"$(if ($_.artist) { " by $($_.artist)" })" } else { 'a song it could not name' } }) -join ', '
    Write-UnderstandLog "$($facts.name): understood in $([int]$sw.Elapsed.TotalSeconds)s. $(@($songs).Count) song(s)$(if ($names) { ": $names" }). $(@($talk).Count) stretch(es) of talk. People on camera: $(if ($null -eq $people.count) { 'not looked for' } else { $people.count }). Words: $(if ($nW) { "$nW, each timed" } elseif ($nP) { "$nP timed phrases" } else { 'not heard' }). $(Get-SongBySoundText ($set.songBySound -eq $true))"
    return (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-ClipJson)
}

# ---------- the lyric lines of one stretch, read closely ----------
# The first pass looks at the screen every ten seconds, which says where the lyric lines sit but not which line is
# being sung when. This reads that part of the picture a few times a second over one stretch (of the recording, or of
# a clip cut from it) and returns the lines in the order they were sung, each with the time it was the line being sung.
# A lyric view shows the line being sung brighter than the lines waiting under it; that is how the line is told. When
# every line is as bright as the next, which one is being sung cannot be told and no line is returned for that look.
if (-not ('ClipStudio.LineLight' -as [type]) -and -not (Test-ClipDrawingRoute)) { Initialize-ClipPixels }      # PowerShell 7 and a Mac: the same class, without System.Drawing (Image.ps1)
if (-not ('ClipStudio.LineLight' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
namespace ClipStudio { public static class LineLight {
  // For each box (x, y, w, h in pixels, one after another): the brightness (0 to 255) that only a tenth of its pixels
  // are above. That is the brightness of the lettering, not of what is behind it.
  public static double[] Of(string path, int[] boxes) {
    using (Bitmap bmp = new Bitmap(path)) {
      BitmapData d = bmp.LockBits(new Rectangle(0, 0, bmp.Width, bmp.Height), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
      try {
        int n = boxes.Length / 4; double[] o = new double[n]; byte[] row = new byte[d.Stride];
        for (int i = 0; i < n; i++) {
          int x0 = Math.Max(0, boxes[i * 4]), y0 = Math.Max(0, boxes[i * 4 + 1]); int x1 = Math.Min(bmp.Width, x0 + boxes[i * 4 + 2]), y1 = Math.Min(bmp.Height, y0 + boxes[i * 4 + 3]);
          int[] hist = new int[256]; int c = 0;
          for (int y = y0; y < y1; y++) { Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), row, 0, d.Stride); for (int x = x0; x < x1; x++) { int p = x * 3; hist[(row[p] * 114 + row[p + 1] * 587 + row[p + 2] * 299) / 1000]++; c++; } }
          int need = Math.Max(1, c / 10), acc = 0, v = 255; for (; v > 0; v--) { acc += hist[v]; if (acc >= need) break; }
          o[i] = c > 0 ? v : 0;
        }
        return o;
      } finally { bmp.UnlockBits(d); }
    }
  }
} }
'@
}
function Test-SameLyricLine([string]$a, [string]$b) {
    $x = ConvertTo-PlainKey $a; $y = ConvertTo-PlainKey $b; if (-not $x -or -not $y) { return $false }; if ($x -eq $y) { return $true }
    $tx = @($x -split ' '); $ty = @($y -split ' '); $hit = @($tx | Where-Object { $ty -contains $_ }).Count
    return ($hit / [double][Math]::Min($tx.Count, $ty.Count) -ge 0.75 -and [Math]::Abs($tx.Count - $ty.Count) -le 2)
}
# One look at the lyric view: which line is being sung (Current), the line waiting under it (Next), every line read (All).
# $lines: what Read-ImageText gave, each with Light (its brightness) added. Current is '' when it cannot be told.
function Read-LyricLook($lines) {
    # the credits a player shows when the words run out ("Written by ...") are not a line of the song
    $ls = @($lines | Where-Object { $_ -and ([string]$_.Text) -match '[A-Za-z]{2}' -and ([string]$_.Text) -notmatch '^\s*(written|produced|composed|performed|lyrics|music)\s+by\b' } | Sort-Object Y)
    $o = [pscustomobject]@{ Current = ''; Next = ''; All = @($ls | ForEach-Object { [string]$_.Text }) }
    if (-not $ls) { return $o }
    # the rows of one long line sit closer together than two lines do
    $wraps = { param($a, $b) (($b.Y - $a.Y) -lt 1.75 * [Math]::Max($a.H, $b.H)) }      # measured on Apple Music: rows of one line 1.3 to 1.5 letter heights apart, two lines 2.0
    if ($ls.Count -eq 1) { $o.Current = [string]$ls[0].Text; return $o }
    $top = ($ls | Measure-Object Light -Maximum).Maximum; $bi = 0; for ($i = 0; $i -lt $ls.Count; $i++) { if ($ls[$i].Light -eq $top) { $bi = $i; break } }
    $isBright = { param($l) ($l.Light -ge 0.86 * $top) }
    if (@($ls | Where-Object { & $isBright $_ }).Count -eq $ls.Count) {
        # all as bright as each other: it is one line only when every row wraps onto the next
        $one = $true; for ($i = 1; $i -lt $ls.Count; $i++) { if (-not (& $wraps $ls[$i - 1] $ls[$i])) { $one = $false } }
        if ($one) { $o.Current = (@($ls | ForEach-Object { [string]$_.Text }) -join ' ') }
        return $o
    }
    $a = $bi; $b = $bi
    while ($a -gt 0 -and (& $isBright $ls[$a - 1]) -and (& $wraps $ls[$a - 1] $ls[$a])) { $a-- }
    while ($b + 1 -lt $ls.Count -and (& $isBright $ls[$b + 1]) -and (& $wraps $ls[$b] $ls[$b + 1])) { $b++ }
    $o.Current = (@($ls[$a..$b] | ForEach-Object { [string]$_.Text }) -join ' ')
    if ($b + 1 -lt $ls.Count) { $n = $b + 1; $m = $n; while ($m + 1 -lt $ls.Count -and (& $wraps $ls[$m] $ls[$m + 1]) -and [Math]::Abs($ls[$m + 1].Light - $ls[$n].Light) -le 0.12 * $top) { $m++ }; $o.Next = (@($ls[$n..$m] | ForEach-Object { [string]$_.Text }) -join ' ') }
    return $o
}
# Looks (T, Current, Next) in time order -> the lines as sung: s, e (seconds), text, next. A line counts once it was
# read in two looks; its words are the reading seen most often.
function ConvertTo-LyricLines($looks, [double]$step) {
    $groups = New-Object Collections.ArrayList; $cur = $null
    foreach ($k in @($looks | Sort-Object T)) {
        if (-not [string]$k.Current) { continue }
        if ($cur -and (Test-SameLyricLine $cur.Key ([string]$k.Current)) -and ($k.T - $cur.Last) -le [Math]::Max(2.5, 3 * $step)) { $cur.Last = [double]$k.T; [void]$cur.Texts.Add([string]$k.Current); if ([string]$k.Next) { [void]$cur.Nexts.Add([string]$k.Next) } }
        else { $cur = [pscustomobject]@{ Key = [string]$k.Current; First = [double]$k.T; Last = [double]$k.T; Texts = (New-Object Collections.ArrayList); Nexts = (New-Object Collections.ArrayList) }; [void]$cur.Texts.Add([string]$k.Current); if ([string]$k.Next) { [void]$cur.Nexts.Add([string]$k.Next) }; [void]$groups.Add($cur) }
    }
    $pick = { param($list) if (-not $list.Count) { return '' }; return [string](@($list | Group-Object | Sort-Object @{ e = { $_.Count }; Descending = $true }, @{ e = { $_.Name.Length }; Descending = $true })[0].Name) }
    $out = @()
    foreach ($g in $groups) { if ($g.Texts.Count -lt 2) { continue }; $out += [pscustomobject]@{ s = [Math]::Round([Math]::Max(0.0, $g.First - $step / 2), 2); e = [Math]::Round($g.Last + $step / 2, 2); text = (& $pick $g.Texts); next = (& $pick $g.Nexts) } }
    for ($i = 0; $i -lt $out.Count - 1; $i++) { if ($out[$i + 1].s - $out[$i].e -lt 1.0) { $out[$i].e = $out[$i + 1].s } }
    return @($out)
}
# Reads the lyric view of $file from $from for $length seconds. $box: where the lyric lines sit (x, y, w, h as parts
# of 1; the understanding's song.lyrics). Returns lines[], words[] (every word seen there), looks; $null when the
# screen cannot be read on this PC.
function Get-LyricTimeline([string]$file, $box, [double]$from, [double]$length, [double]$perSecond = 2.0) {
    if (-not $box -or $length -lt 0.5) { return $null }
    $reader = $null; try { $reader = Get-ScreenReader } catch { Add-SilentError $_ }; if (-not $reader) { return $null }
    $ff = Get-ClipFfmpeg; $probe = Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe'); $sw = 0; $sh = 0
    try { $wh = [string](& $probe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=x $file | Select-Object -First 1); if ($wh -match '^(\d+)x(\d+)') { $sw = [int]$Matches[1]; $sh = [int]$Matches[2] } } catch { Add-SilentError $_ }
    if (-not $sw -or -not $sh) { return $null }
    # a little wider and taller than where lines were seen: a line can be longer than any seen so far
    $x0 = [Math]::Max(0.0, [double]$box.x - 0.02); $y0 = [Math]::Max(0.0, [double]$box.y - 0.06); $x1 = [Math]::Min(1.0, [double]$box.x + [double]$box.w + 0.06); $y1 = [Math]::Min(1.0, [double]$box.y + [double]$box.h + 0.06)
    $cw = [int]([Math]::Floor(($x1 - $x0) * $sw / 2) * 2); $ch = [int]([Math]::Floor(($y1 - $y0) * $sh / 2) * 2); $cx = [int]($x0 * $sw); $cy = [int]($y0 * $sh); if ($cw -lt 40 -or $ch -lt 20) { return $null }
    $vf = "crop=$($cw):$($ch):$($cx):$($cy),fps=$($perSecond.ToString('0.###', $script:Inv))"; if ($sw -lt 2560) { $vf += ',scale=iw*2:ih*2:flags=lanczos' }
    $dir = Join-Path (Get-ClipTempDir) ("understand-lyrics-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dir | Out-Null
    try {
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $from.ToString('0.###', $script:Inv), '-t', $length.ToString('0.###', $script:Inv), '-i', $file, '-an', '-vf', $vf, '-q:v', '2', (Join-Path $dir 'l%05d.jpg')) 'BelowNormal'
        $shots = @(Get-ChildItem -LiteralPath $dir -Filter 'l*.jpg' | Sort-Object Name); if (-not $shots) { return $null }
        if (Test-ClipDrawingRoute) { Add-Type -AssemblyName System.Drawing }
        $looks = @(); $words = @{}; $i = 0
        foreach ($shot in $shots) {
            $t = $from + $i / $perSecond; $i++
            $lines = @(); try { $lines = @(Read-ImageText $shot.FullName) } catch { Add-SilentError $_ }
            $lines = @($lines | Where-Object { $_.Text -notmatch '^-?\s?\d{1,2}[:.]\d{2}$' -and $_.H -gt 0 })
            if ($lines) {
                $wh = Get-ClipImageSize $shot.FullName; $iw = $wh[0]; $ih = $wh[1]
                $boxes = New-Object 'Collections.Generic.List[int]'; foreach ($l in $lines) { $boxes.Add([int]($l.X * $iw)); $boxes.Add([int]($l.Y * $ih)); $boxes.Add([int][Math]::Max(1, $l.W * $iw)); $boxes.Add([int][Math]::Max(1, $l.H * $ih)) }
                $light = [ClipStudio.LineLight]::Of($shot.FullName, $boxes.ToArray())
                for ($q = 0; $q -lt $lines.Count; $q++) { $lines[$q] | Add-Member -NotePropertyName Light -NotePropertyValue ([double]$light[$q]) -Force }
            }
            $look = Read-LyricLook $lines
            foreach ($txt in @($look.All)) { foreach ($w in @((ConvertTo-PlainKey $txt) -split ' ' | Where-Object { $_.Length -ge 2 })) { $words[$w] = 1 } }
            $looks += [pscustomobject]@{ T = $t; Current = $look.Current; Next = $look.Next }
        }
        return [pscustomobject]@{ lines = @(ConvertTo-LyricLines $looks (1.0 / $perSecond)); words = @($words.Keys | Sort-Object); looks = $looks.Count }
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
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
    if (-not $u) { 'Not understood. The details are in the app''s activity list on Home.'; exit 1 }
    "Understood: $(Join-Path (Get-RecordingClipsFolder $UnderstandThis) 'understanding.json')"
    foreach ($s in (Get-UnderstoodSongs $u)) { "  Song $($s.id): $(Get-SongLabel $s)  [$($s.titleBy)]"; foreach ($p in @($s.parts)) { "      plays $($p.start) to $($p.end) s  ($($p.how))" } }
    foreach ($t in @($u.talk)) { "  Talk $($t.start) to $($t.end) s: $($t.kind)$(if ($t.about) { ", about song $($t.about)" }), $($t.words) words" }
    "  People on camera: $($u.people.count). Words: $($u.tools.words)"
}
