# The Preview monitor's numbers (round G3 of the Control room rebuild, 11-28): everything the page shows about one finished clip, and the small pure functions it is drawn with.
# Nothing here draws a window. Every number and label comes from the clip's RECORD (its entry in the recording's clips.json) or from a measurement of the finished file
# (ffprobe for its length and picture rate, ffmpeg for one still and for the sound's loudness). What the record does not hold stays empty: it is never filled with a guess.
#
#   Get-OpeningPage            the page the app opens on: Preview when there is a finished clip to preview, else Recordings (the old Home)
#   Get-PreviewClipFiles       the finished clips, those he has not watched first, then newest first
#   Get-PreviewModel           one clip: title, length, picture rate, checks, song share, how it opens, where it sits in the recording, the song and talk blocks, his Resolve notes
#   Format-PreviewTimecode     HH:MM:SS:FF from seconds and the clip's own frame rate (non-drop: the frame count is the nominal rate, 30 for 29.97)
#   ConvertTo-PreviewSeekTime / ConvertTo-PreviewX    a click on the timeline to a time, and a time back to a place on it
#   Get-PreviewBlockRects / Get-PreviewRulerTicks / Get-PreviewWaveBars   where each thing sits on the timeline, in pixels
# Caches (the app's own temp folder, never beside his clips): clip-review\preview\ holds a still of each clip and its sound's peaks, named by the file, its size and its time.
# Dot-source after Common.ps1 and Clip-Record.ps1 (it loads them itself when that is not done). ASCII-only source.

if (-not (Get-Command Get-MadeClipFiles -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }
if (-not (Get-Command Get-ClipEntry -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Clip-Record.ps1') }

$script:PvInv = [Globalization.CultureInfo]::InvariantCulture
$script:PvSep = ', '      # between the parts of a line: a comma, not a middle dot (the AI-tells audit, ruling 6; engine list item 7)

# ---------- which page the app opens on ----------
# Preview when at least one finished clip is there to preview; with none the app opens on Recordings (the page that was Home).
function Get-OpeningPage([int]$ClipCount) { if ($ClipCount -ge 1) { return 'preview' } else { return 'home' } }

# ---------- pure functions ----------
# HH:MM:SS:FF. The frame number is counted at the nominal rate (a 29.97 clip counts 30 to the second). With no picture rate known the frames read "--": none is guessed.
function Format-PreviewTimecode([double]$Seconds, [double]$Fps) {
    if ([double]::IsNaN($Seconds) -or $Seconds -lt 0) { $Seconds = 0.0 }
    if ($Fps -gt 0 -and -not [double]::IsNaN($Fps)) {
        $nom = [long][Math]::Max(1, [Math]::Round($Fps)); $total = [long][Math]::Floor($Seconds * $Fps + 0.000001)
        $whole = [long][Math]::Floor($total / $nom); $ff = ('{0:00}' -f ($total - $whole * $nom))
    } else { $whole = [long][Math]::Floor($Seconds); $ff = '--' }
    $h = [long][Math]::Floor($whole / 3600); $m = [long][Math]::Floor(($whole % 3600) / 60); $s = $whole % 60
    return ('{0:00}:{1:00}:{2:00}:{3}' -f $h, $m, $s, $ff)
}
# m:ss for a length (the big figure): 53 -> 0:53, 125 -> 2:05
function Format-PreviewLength([double]$Seconds) { if ([double]::IsNaN($Seconds) -or $Seconds -lt 0) { $Seconds = 0.0 }; $t = [long][Math]::Round($Seconds); return ('{0}:{1:00}' -f [long][Math]::Floor($t / 60), ($t % 60)) }
# Where a clip sits in its recording: m:ss, or h:mm:ss from an hour on.
function Format-PreviewRecClock([double]$Seconds) { $t = [long][Math]::Floor($Seconds); if ($t -ge 3600) { return ('{0}:{1:00}:{2:00}' -f [long][Math]::Floor($t / 3600), [long][Math]::Floor(($t % 3600) / 60), ($t % 60)) }; return ('{0}:{1:00}' -f [long][Math]::Floor($t / 60), ($t % 60)) }
# A click at X on a timeline $Width pixels wide, over a clip $Length seconds long, is this time; and a time is this X. Both are held inside the clip.
function ConvertTo-PreviewSeekTime([double]$X, [double]$Width, [double]$Length) { if ($Width -le 0 -or $Length -le 0) { return 0.0 }; $f = [Math]::Max(0.0, [Math]::Min(1.0, $X / $Width)); return [double]($f * $Length) }
function ConvertTo-PreviewX([double]$T, [double]$Width, [double]$Length) { if ($Length -le 0 -or $Width -le 0) { return 0.0 }; $f = [Math]::Max(0.0, [Math]::Min(1.0, $T / $Length)); return [double]($f * $Width) }
function ConvertTo-PreviewPx([double]$v) { return [int][Math]::Round($v, [MidpointRounding]::AwayFromZero) }

# The blocks of the timeline as pixels: X and Width from the block's start and end seconds. Edges are rounded, so neighbours meet with no gap and no overlap.
function Get-PreviewBlockRects($Blocks, [double]$Length, [double]$Width) {
    $out = @()
    foreach ($b in @($Blocks | Where-Object { $_ })) {
        $x0 = ConvertTo-PreviewPx (ConvertTo-PreviewX ([double]$b.A) $Width $Length); $x1 = ConvertTo-PreviewPx (ConvertTo-PreviewX ([double]$b.B) $Width $Length)
        $out += [pscustomobject]@{ Kind = [string]$b.Kind; Label = [string]$b.Label; Part = $(if ($b.PSObject.Properties['Part']) { [string]$b.Part } else { '' }); X = $x0; Width = [Math]::Max(1, $x1 - $x0); A = [double]$b.A; B = [double]$b.B }
    }
    return @($out)
}
# The ruler: a label every 1, 2, 5, 10, 15, 30 or 60 seconds (the first step that leaves about ten labels or fewer), "mm:ss" like the timecode's own start.
function Get-PreviewRulerTicks([double]$Length, [double]$Width) {
    if ($Length -le 0) { return @() }
    $step = 60.0; foreach ($s in 1, 2, 5, 10, 15, 30, 60) { if ($Length / $s -le 10.5) { $step = [double]$s; break } }
    $out = @(); $t = 0.0
    while ($t -le $Length + 0.0001) { $out += [pscustomobject]@{ T = $t; X = (ConvertTo-PreviewPx (ConvertTo-PreviewX $t $Width $Length)); Label = ('{0:00}:{1:00}' -f [long][Math]::Floor($t / 60), ([long]$t % 60)) }; $t += $step }
    $last = $out[-1]; if ($last.T -lt $Length - 0.0001 -and ($Width * ($Length - $last.T) / $Length) -ge 64) { $out += [pscustomobject]@{ T = $Length; X = (ConvertTo-PreviewPx $Width); Label = ('{0:00}:{1:00}' -f [long][Math]::Floor($Length / 60), [long][Math]::Round($Length - 60 * [Math]::Floor($Length / 60))) } }
    return @($out)
}
# The waveform as bars: one every $Pitch pixels, as tall as the loudest tenth of a second under it (the peaks are 0 to 1), drawn gold where a song block lies under its middle and grey elsewhere.
function Get-PreviewWaveBars($Peaks, [double]$Length, [double]$Width, [double]$Height, $Blocks, [double]$Pitch = 4.0) {
    $out = @(); $p = @($Peaks)
    if (-not $p.Count -or $Length -le 0 -or $Width -le 0) { return @() }
    $n = [int][Math]::Floor($Width / $Pitch)
    for ($i = 0; $i -lt $n; $i++) {
        $t0 = $i * $Length / $n; $t1 = ($i + 1) * $Length / $n
        $a = [int][Math]::Floor($t0 * 10); $b = [Math]::Min($p.Count - 1, [int][Math]::Ceiling($t1 * 10) - 1); if ($a -gt $b) { $a = $b }; if ($a -lt 0) { continue }
        $v = 0.0; for ($k = $a; $k -le $b; $k++) { if ($p[$k] -gt $v) { $v = [double]$p[$k] } }
        $mid = ($t0 + $t1) / 2; $kind = 'you'; foreach ($bl in @($Blocks | Where-Object { $_ })) { if ($mid -ge [double]$bl.A -and $mid -lt [double]$bl.B) { $kind = [string]$bl.Kind; break } }
        $out += [pscustomobject]@{ X = [int][Math]::Round($i * $Pitch); H = [Math]::Max(2.0, [Math]::Round($v * $Height)); Kind = $kind }
    }
    return @($out)
}

# ---------- the cache ----------
function Get-PreviewCacheDir { $d = Join-Path (Join-Path (Get-ClipTempDir) 'clip-review') 'preview'; try { New-Item -ItemType Directory -Force $d | Out-Null } catch { Add-SilentError $_ }; return $d }
function Get-PreviewKey([IO.FileInfo]$File, [string]$What) {
    $s = "$($File.FullName.ToLower())|$($File.Length)|$($File.LastWriteTimeUtc.Ticks)|$What"
    $h = [Security.Cryptography.SHA1]::Create(); try { return ([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-', '').Substring(0, 24).ToLower() } finally { $h.Dispose() }
}
if (-not ('ClipStudio.PeakScan' -as [type])) {
    Add-Type -TypeDefinition @'
namespace ClipStudio {
    public static class PeakScan {
        // 16-bit little-endian mono samples: the loudest sample of each bucket, as 0 to 1
        public static double[] Peaks(byte[] raw, int perBucket) {
            int n = raw.Length / 2; int buckets = (n + perBucket - 1) / perBucket; double[] o = new double[buckets];
            for (int i = 0; i < n; i++) {
                int v = (short)(raw[2 * i] | (raw[2 * i + 1] << 8)); if (v < 0) v = -v; double d = v / 32768.0; int b = i / perBucket; if (d > o[b]) o[b] = d;
            }
            return o;
        }
    }
}
'@
}

# ---------- what the file itself says (measured, not recorded) ----------
$script:PvFacts = @{}
function Get-PreviewFacts([IO.FileInfo]$File) {
    $ck = Get-PreviewKey $File 'facts'; if ($script:PvFacts.ContainsKey($ck)) { return $script:PvFacts[$ck] }
    $o = [pscustomobject]@{ Length = $null; Fps = $null; W = $null; H = $null; Why = '' }
    try {
        $ff = Get-ClipFfmpeg; $probe = $null; if ($ff) { $probe = Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe') }
        if (-not $probe -or -not (Test-Path -LiteralPath $probe)) { $o.Why = 'the video tool (ffmpeg) is not on this PC' }
        else {
            $txt = (@(& $probe -v error -select_streams v:0 -show_entries 'stream=width,height,r_frame_rate,duration' -show_entries 'format=duration' -of json $File.FullName) -join "`n")
            $j = $txt | ConvertFrom-Json; $v = $j.streams | Select-Object -First 1
            if ($v) {
                $o.W = [int]$v.width; $o.H = [int]$v.height
                if ([string]$v.r_frame_rate -match '^(\d+)/(\d+)$' -and [int]$Matches[2] -gt 0) { $o.Fps = [Math]::Round([int]$Matches[1] / [double][int]$Matches[2], 3) }
                $d = 0.0; if ([double]::TryParse([string]$v.duration, [Globalization.NumberStyles]::Float, $script:PvInv, [ref]$d) -and $d -gt 0) { $o.Length = $d }
            }
            if ($null -eq $o.Length -and $j.format) { $d = 0.0; if ([double]::TryParse([string]$j.format.duration, [Globalization.NumberStyles]::Float, $script:PvInv, [ref]$d) -and $d -gt 0) { $o.Length = $d } }
            if ($null -eq $o.Length) { $o.Why = 'its length could not be read' }
        }
    } catch { Add-SilentError $_; $o.Why = "it could not be read ($($_.Exception.Message))" }
    $script:PvFacts[$ck] = $o; return $o
}
# One real frame of the clip as a picture (decoded by ffmpeg), cached; the page draws it under the video and, blurred, at the sides.
# $CacheDir: another folder for the picture (the remote viewer's own, capped one: Remote-View.ps1); '' = the preview cache, as always.
function Get-PreviewPoster([IO.FileInfo]$File, [double]$At = 0.5, [string]$CacheDir = '') {
    try {
        $f = Join-Path $(if ($CacheDir) { $CacheDir } else { Get-PreviewCacheDir }) ('poster-' + (Get-PreviewKey $File ('poster|' + $At.ToString('0.###', $script:PvInv))) + '.jpg')
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 0) { return $f }
        $ff = Get-ClipFfmpeg; if (-not $ff) { return $null }
        [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $At.ToString('0.###', $script:PvInv), '-i', $File.FullName, '-frames:v', '1', '-update', '1', '-vf', 'scale=-2:720', '-q:v', '3', $f) 'Normal')
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 0) { return $f }
    } catch { Add-SilentError $_ }
    return $null
}
# The sound's loudness, a value for every tenth of a second, 0 to 1 against the loudest tenth. @() when the file has no sound; $null when it could not be read.
function Get-PreviewPeaks([IO.FileInfo]$File) {
    $key = Get-PreviewKey $File 'peaks'; $cf = Join-Path (Get-PreviewCacheDir) "peaks-$key.txt"
    if (Test-Path -LiteralPath $cf) { try { return @((([IO.File]::ReadAllText($cf)) -split ' ') | Where-Object { $_ } | ForEach-Object { [double]::Parse($_, $script:PvInv) }) } catch { Add-SilentError $_ } }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return $null }
    $raw = Join-Path (Get-PreviewCacheDir) ("raw-$key-" + [Guid]::NewGuid().ToString('N') + '.pcm'); $peaks = $null      # M27 (f): this call's own file (the server's workers share one $PID)
    try {
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $File.FullName, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw) 'Normal'
        if ($r.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $raw)) { $peaks = @() }
        else {
            $p = [ClipStudio.PeakScan]::Peaks([IO.File]::ReadAllBytes($raw), 800); $mx = 0.0; foreach ($v in $p) { if ($v -gt $mx) { $mx = $v } }
            $peaks = @(foreach ($v in $p) { if ($mx -gt 0) { [Math]::Round($v / $mx, 3) } else { 0.0 } })
        }
    } catch { Add-SilentError $_; $peaks = $null } finally { Remove-Item -LiteralPath $raw -Force -ErrorAction SilentlyContinue }
    if ($null -ne $peaks) {      # M27 (f): written whole under this call's own name, then moved into place (replacing one another call put there meanwhile)
        $tmp = "$cf." + [Guid]::NewGuid().ToString('N') + '.tmp'
        try {
            [IO.File]::WriteAllText($tmp, ((@($peaks) | ForEach-Object { ([double]$_).ToString('0.###', $script:PvInv) }) -join ' '))
            if ([IO.File]::Exists($cf)) { [IO.File]::Replace($tmp, $cf, [NullString]::Value) } else { [IO.File]::Move($tmp, $cf) }
        } catch { if (-not [IO.File]::Exists($cf)) { Add-SilentError $_ } }      # another call's whole file got there first: nothing is wrong
        finally { try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch { } }
    }
    return $peaks
}

# ---------- the clips to preview ----------
# Every finished clip (the same files the menu's count and the Library's dot are made from), the ones he has not watched first, then the newest first.
function Get-PreviewClipFiles {
    $files = @(Get-MadeClipFiles); $seen = Get-SeenMap
    $rows = @($files | ForEach-Object { [pscustomobject]@{ File = $_; Seen = [bool](Test-ClipSeen $_ $seen) } })
    return @($rows | Sort-Object @{ Expression = { if ($_.Seen) { 1 } else { 0 } } }, @{ Expression = { $_.File.LastWriteTime }; Descending = $true })
}

# ---------- reading the record ----------
# The stretches of the found clip a finished clip shows, in order: A, B (found-clip seconds) and At (where A is in the finished clip). The same reading as Check-Clip.ps1's.
function Get-PreviewStretches($Map) {
    $out = @(); if (-not $Map) { return $out }
    $T0 = [double]$Map.T0; if ($T0 -gt 0.01 -and $Map.PSObject.Properties['open'] -and $null -ne $Map.open) { $out += [pscustomobject]@{ A = [double]$Map.open; B = [double]$Map.open + $T0; At = 0.0 } }
    $at = [double]$Map.s0; $fin = $T0
    foreach ($c in @($Map.cuts | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.from })) {
        if ([double]$c.from - $at -gt 0.01) { $out += [pscustomobject]@{ A = $at; B = [double]$c.from; At = $fin }; $fin += [double]$c.from - $at }
        $at = [Math]::Max($at, [double]$c.to)
    }
    if ([double]$Map.e - $at -gt 0.01) { $out += [pscustomobject]@{ A = $at; B = [double]$Map.e; At = $fin } }
    return @($out)
}
# Where the found clip starts in the recording, in seconds: the entry's own recStart, else the time in the clip's name ("... at 0-08-02"). $null when neither is there.
function Get-PreviewRecStart($Entry, [string]$Base) {
    if ($Entry -and $Entry.PSObject.Properties['recStart'] -and $null -ne $Entry.recStart -and "$($Entry.recStart)" -ne '') { return [double]$Entry.recStart }
    if ($Base -match ' at (\d+)-(\d\d)-(\d\d)$') { return [double]([int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3]) }
    return $null
}
# The song and talk blocks of the finished clip, in seconds of the clip: the record's one song span (recording clock) laid on what the clip shows. Song where the span covers it, talk
# (his words, "YOU") everywhere else the clip shows. Needs the record to hold a moment with a song span, and a way to place it (the clip's map and its place in the recording, or its pieces).
# $Why says what was missing when no block could be made.
function Get-PreviewBlocks($Entry, [string]$Layout, [string]$Base, [double]$Length) {
    $r = [pscustomobject]@{ Blocks = @(); Why = '' }
    $mo = $null; if ($Entry -and $Entry.PSObject.Properties['moment'] -and $Entry.moment) { $mo = $Entry.moment }
    if (-not $mo -or -not $mo.PSObject.Properties['songSpan'] -or -not $mo.songSpan -or $null -eq $mo.songSpan.start -or $null -eq $mo.songSpan.end) { $r.Why = 'the record holds no song span for this clip'; return $r }
    $sa = [double]$mo.songSpan.start; $sb = [double]$mo.songSpan.end
    $part = ''; foreach ($pn in 'part', 'name') { if ($mo.songSpan.PSObject.Properties[$pn] -and [string]$mo.songSpan.$pn) { $part = ([string]$mo.songSpan.$pn).Trim(); break } }
    $map = $null; if ($Entry.PSObject.Properties["map_$Layout"]) { $map = $Entry."map_$Layout" }
    $rec = Get-PreviewRecStart $Entry $Base; $st = @()      # each: recording-clock A and B, and At, where A is in the finished clip
    if ($map) {
        if ($null -eq $rec) { $r.Why = 'where this clip sits in the recording was not kept with it'; return $r }
        $st = @(Get-PreviewStretches $map | ForEach-Object { [pscustomobject]@{ A = $rec + $_.A; B = $rec + $_.B; At = $_.At } })
    } else {
        $at = 0.0
        foreach ($p in @($mo.pieces | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.start -and $null -ne $_.end } | Sort-Object { [double]$_.start })) { $st += [pscustomobject]@{ A = [double]$p.start; B = [double]$p.end; At = $at }; $at += [double]$p.end - [double]$p.start }
        if (-not $st.Count) { $r.Why = 'the record holds no pieces for this clip and no map of what it shows'; return $r }
    }
    $raw = @()
    foreach ($s in $st) {
        $i0 = [Math]::Max($s.A, $sa); $i1 = [Math]::Min($s.B, $sb)
        $segs = @()
        if ($i1 - $i0 -gt 0.01) {
            if ($i0 - $s.A -gt 0.01) { $segs += [pscustomobject]@{ A = $s.A; B = $i0; Kind = 'you' } }
            $segs += [pscustomobject]@{ A = $i0; B = $i1; Kind = 'song' }
            if ($s.B - $i1 -gt 0.01) { $segs += [pscustomobject]@{ A = $i1; B = $s.B; Kind = 'you' } }
        } else { $segs += [pscustomobject]@{ A = $s.A; B = $s.B; Kind = 'you' } }
        foreach ($g in $segs) { $a = $s.At + ($g.A - $s.A); $b = $s.At + ($g.B - $s.A); if ($b -gt $Length) { $b = $Length }; if ($b - $a -gt 0.01) { $raw += [pscustomobject]@{ Kind = $g.Kind; A = $a; B = $b; Label = ''; Part = '' } } }
    }
    $merged = @()
    foreach ($b in $raw) { if ($merged.Count -and $merged[-1].Kind -eq $b.Kind -and [Math]::Abs($merged[-1].B - $b.A) -lt 0.05) { $merged[-1].B = $b.B } else { $merged += $b } }
    # Label is the block's words as one line ("SONG, HOOK"); Part is the song part alone, as the record names it ("hook"), so a page words it its own way without taking the label apart.
    foreach ($b in $merged) { $b.Label = $(if ($b.Kind -eq 'song') { $(if ($part) { "SONG$script:PvSep$($part.ToUpper())" } else { 'SONG' }) } else { 'YOU' }); $b.Part = $(if ($b.Kind -eq 'song') { $part } else { '' }) }
    $r.Blocks = @($merged); return $r
}

# One finished clip as the page shows it. $File is the finished file; $Facts is Get-PreviewFacts of it. Every field says where it came from in the comment beside it.
function Get-PreviewModel([IO.FileInfo]$File, $Facts, [bool]$Seen = $false) {
    $m = [regex]::Match($File.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)(?: v\d+)?$')
    $base = $m.Groups['base'].Value; $layout = $m.Groups['layout'].Value
    $dir = Split-Path $File.DirectoryName -Parent; $mf = Join-Path $dir 'clips.json'
    $entry = $null; if ($m.Success) { try { $entry = Get-ClipEntry $mf $base } catch { Add-SilentError $_ } }
    $missing = New-Object Collections.ArrayList
    $len = $null; if ($Facts) { $len = $Facts.Length }
    $o = [ordered]@{ File = $File; Base = $base; Layout = $layout; Seen = $Seen; Missing = $missing
        Length = $len; Fps = $(if ($Facts) { $Facts.Fps } else { $null }); Width = $(if ($Facts) { $Facts.W } else { $null }); Height = $(if ($Facts) { $Facts.H } else { $null })
        HasRecord = [bool]($entry -and (Get-ClipHasRecord $entry)); Title = ''; Shown = ''; RecClock = ''; Opening = ''; SongPct = $null
        Checks = @(); ChecksPassed = 0; ChecksTotal = 0; Blocks = @(); Markers = @() }
    if ($null -eq $len) { [void]$missing.Add("the clip's length could not be measured$(if ($Facts -and $Facts.Why) { ' (' + $Facts.Why + ')' })") }
    if ($null -eq $o.Fps) { [void]$missing.Add("the clip's picture rate could not be measured, so the timecode shows no frame number") }
    if (-not $entry) { [void]$missing.Add('this clip has no entry in the recording''s clips.json'); return [pscustomobject]$o }
    # title: the entry's written headline (never one made up here)
    $t = ([string]$entry.title).Trim(); if ($entry.PSObject.Properties['needsHeadline'] -and $entry.needsHeadline -eq $true) { $t = '' }
    $o.Title = $t; if (-not $t) { [void]$missing.Add('no headline is written for this clip') }
    $o.Shown = $(if ($t) { $t } else { Get-ClipShownName $entry $base })      # the song's name from the record, else its place in the recording; never a filler
    # where it sits in the recording: the entry's recStart, or the time in its name
    $rs = Get-PreviewRecStart $entry $base; if ($null -ne $rs) { $o.RecClock = Format-PreviewRecClock $rs }
    # the moment: how it opens, and its song share
    $mo = $null; if ($entry.PSObject.Properties['moment'] -and $entry.moment) { $mo = $entry.moment }
    if ($mo -and $mo.PSObject.Properties['songSpan'] -and $mo.songSpan -and $mo.songSpan.PSObject.Properties['opens']) {
        switch ([string]$mo.songSpan.opens) { 'hook line' { $o.Opening = 'Opens on the hook line' } 'sung line' { $o.Opening = 'Opens on a sung line' } 'song start' { $o.Opening = 'Opens on the song' } 'mid line' { $o.Opening = 'Opens mid-line' } default { } }
    }
    if ($mo -and $mo.PSObject.Properties['songShare'] -and $null -ne $mo.songShare -and "$($mo.songShare)" -ne '' -and $mo.PSObject.Properties['songSeconds'] -and [double]$mo.songSeconds -gt 0) { $o.SongPct = [int][Math]::Round(100 * [double]$mo.songShare) }
    if (-not $mo) { [void]$missing.Add('the record holds no moment (no song share, no opening, no song and talk blocks)') }
    # the checks of the finished file (check_<layout>): each with its own name and result
    $ck = $null; if ($entry.PSObject.Properties["check_$layout"] -and $entry."check_$layout") { $ck = $entry."check_$layout" }
    if ($ck -and $ck.PSObject.Properties['checks']) {
        $o.Checks = @($ck.checks | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Name = [string]$_.name; Result = [string]$_.result; Value = [string]$_.value; Said = [string]$_.said } })
        $o.ChecksTotal = @($o.Checks).Count; $o.ChecksPassed = @($o.Checks | Where-Object { $_.Result -eq 'pass' }).Count
    }
    if (-not @($o.Checks).Count) { [void]$missing.Add('no checks are on record for this clip') }
    # the song and talk blocks
    if ($null -ne $len) { $bl = Get-PreviewBlocks $entry $layout $base ([double]$len); $o.Blocks = @($bl.Blocks); if ($bl.Why -and $mo) { [void]$missing.Add("no song and talk blocks: $($bl.Why)") } }
    # his Resolve markers, brought back as notes (round 2): the latest timeline's notes that carry a time inside the clip
    if ($o.HasRecord -and $entry.record.PSObject.Properties['timelines']) {
        $tls = @($entry.record.timelines | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [int]$_.version })
        if ($tls.Count) {
            $lt = $tls[-1]
            $o.Markers = @($lt.notes | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.seconds -and "$($_.seconds)" -ne '' -and [string]$_.text } | ForEach-Object {
                $sec = [double]$_.seconds; $txt = ([string]$_.text -replace '^\[Resolve [^\]]*\]\s*', '').Trim()
                if ($null -ne $len -and ($sec -lt 0 -or $sec -gt [double]$len)) { return }
                [pscustomobject]@{ T = $sec; Text = $txt } } | Where-Object { $_ })
        }
    }
    if (-not @($o.Markers).Count) { [void]$missing.Add('no Resolve markers are on record for this clip') }
    return [pscustomobject]$o
}
