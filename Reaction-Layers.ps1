# What a clip from a Reactions recording carries on top of the picture, worked out from what was understood of the
# recording (understanding.json, written by Understand-Recording.ps1) and never from listening to the clip afresh:
#   captions    the creator's own words only, big, each word at its own time, clear of the platform's buttons.
#               Words heard while the song plays are the song's until shown otherwise, and are never captioned as speech.
#               No words of the creator's own in a clip means NO captions, never the song's words.
#   the player  a small music player bar: the song's title and artist for the whole clip, a progress line that follows
#               the song's real position (the player's own clock, as read off the screen), and, only while the song
#               plays, the lyric line being sung with the next line dim under it. Lyric lines are the ones READ OFF THE
#               SCREEN; nothing is fetched and nothing is guessed. No lines read for a stretch: the bar shows no lyric.
#               A song the understanding could not name gets no bar at all.
#   headline    only one that was written: the AI's title for the clip, else the text the creator typed. Never the
#               first words heard, never a lyric, never a sentence cut off with dots. None: the clip is marked
#               "needsHeadline" in clips.json and nothing is burned in.
# A clip with no understanding.json beside it (gameplay, or the stage switched off) is made exactly as before.
# Dot-source after Common.ps1 and Caption-Styles.ps1. ASCII-only source.

$script:RxInv = [Globalization.CultureInfo]::InvariantCulture

# ---------- the safe areas ----------
# Where words may sit so the platform's own buttons do not cover them. On a tall 1080x1920 clip: nothing in the top
# 250, nothing in the bottom 400, nothing under the right-hand rail (from 940 across). Other shapes keep a plain edge.
function Get-ClipSafeZone([int]$W, [int]$H) {
    if ($H -gt $W * 1.5) { return [pscustomobject]@{ Top = [int][Math]::Round(250 * $H / 1920.0); Bottom = [int][Math]::Round(400 * $H / 1920.0); Left = [int][Math]::Round(60 * $W / 1080.0); Right = [int][Math]::Round(140 * $W / 1080.0) } }
    return [pscustomobject]@{ Top = [int]($H * 0.06); Bottom = [int]($H * 0.08); Left = [int]($W * 0.055); Right = [int]($W * 0.055) }
}

# ---------- how big the captions are ----------
# "captionSize": "S", "M" or "L", kept with the brand look (brand.json) or, failing that, in settings.json. M is the
# default: capital letters about 80 pixels tall on a 1920-tall clip. (The Brand page gets its control for this later.)
$script:CaptionLetterPx = @{ S = 64; M = 80; L = 96 }
function Get-CaptionSizeName {
    $v = ''
    foreach ($f in @($script:BrandFile, $script:SettingsFile)) {
        if ($v -or -not $f -or -not (Test-Path -LiteralPath $f)) { continue }
        try { $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.PSObject.Properties['captionSize'] -and [string]$j.captionSize) { $v = ([string]$j.captionSize).Trim().ToUpper() } } catch { Add-SilentError $_ }
    }
    switch -Regex ($v) { '^(S|SMALL)$' { return 'S' } '^(L|LARGE)$' { return 'L' } default { return 'M' } }
}
function Get-CaptionLetterHeight([int]$H, [string]$size = '') { if (-not $size) { $size = Get-CaptionSizeName }; if (-not $script:CaptionLetterPx.ContainsKey($size)) { $size = 'M' }; return [int][Math]::Round($script:CaptionLetterPx[$size] * $H / 1920.0) }
# The subtitle font size that makes a capital letter of $font that many pixels tall. A subtitle size is the height of
# the whole line (the part above the baseline plus the part below), which differs from font to font, so it is measured.
$script:CapRatio = @{}
function Get-CapFontSize([string]$font, [double]$letterPx) {
    if (-not (Test-ClipDrawingRoute)) { return (Get-CapFontSizeRaw $font $letterPx) }      # PowerShell 7 and a Mac: the font file itself (Text.ps1)
    if (-not $script:CapRatio.ContainsKey($font)) {
        $ratio = 0.51      # Arial Black, measured; used when the font cannot be asked
        try {
            Add-Type -AssemblyName System.Drawing
            $fam = New-Object Drawing.FontFamily($font); $st = [Drawing.FontStyle]::Regular; if (-not $fam.IsStyleAvailable($st)) { $st = [Drawing.FontStyle]::Bold }
            $gp = New-Object Drawing.Drawing2D.GraphicsPath; $gp.AddString('H', $fam, [int]$st, 1000.0, (New-Object Drawing.PointF(0, 0)), [Drawing.StringFormat]::GenericTypographic)
            $capEm = $gp.GetBounds().Height / 1000.0; $line = ($fam.GetCellAscent($st) + $fam.GetCellDescent($st)) / [double]$fam.GetEmHeight($st)
            if ($capEm -gt 0.3 -and $line -gt 0.5) { $ratio = $capEm / $line }
            $gp.Dispose(); $fam.Dispose()
        } catch { Add-SilentError $_ }
        $script:CapRatio[$font] = $ratio
    }
    return [int][Math]::Round($letterPx / $script:CapRatio[$font])
}
# The lettering captions are drawn in: the brand's, as New-AssFile uses it.
function Get-CaptionFontName { $bf = 'Arial Black'; try { if (Get-Command Get-Brand -ErrorAction SilentlyContinue) { $bn = ([string](Get-Brand).font -replace '[,{}\\]', '').Trim(); if ($bn) { $bf = $bn } } } catch { Add-SilentError $_ }; return $bf }
# How many letters fit on one caption line at that letter height, between the safe edges (a heavy face is about 0.95 of its height wide per letter, spaces included).
function Get-CaptionLineChars([int]$W, [int]$H, [double]$letterPx) { $z = Get-ClipSafeZone $W $H; return [int][Math]::Max(8, [Math]::Floor(($W - $z.Left - $z.Right - 20) / ($letterPx * 0.95))) }

# ---------- which found clip this is ----------
function Get-RxKey([string]$s) { return (([string]$s).ToLower() -replace "[`'" + [char]0x2019 + "]", '' -replace '[^a-z0-9]+', ' ').Trim() }
function Get-ClipMetaEntry([IO.FileInfo]$clip) {
    $f = Join-Path $clip.DirectoryName 'clips.json'; if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { return (@((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1) } catch { Add-SilentError $_; return $null }
}
# The second of the recording a found clip starts at: kept with the clip ("recStart"), else read from its name (... at 0-04-03).
function Get-ClipRecStart($meta, [string]$clipBase) {
    if ($meta -and $meta.PSObject.Properties['recStart'] -and $null -ne $meta.recStart) { return [double]$meta.recStart }
    if ($clipBase -match ' at (\d+)-(\d\d)-(\d\d)$') { return [double]([int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3]) }
    return $null
}
# Everything a Reactions clip needs from what was understood, or $null when this is not such a clip (then it is made as before).
#   U        the understanding           Start, Length   where the clip sits in the recording (seconds)
#   Song     the song this clip is about (from the understanding), or $null       Meta   the clip's notes
function Get-ReactionContext([IO.FileInfo]$clip, [double]$length) {
    $uf = Join-Path $clip.DirectoryName 'understanding.json'; if (-not (Test-Path -LiteralPath $uf)) { return $null }
    $u = $null; try { $u = Get-Content -LiteralPath $uf -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { Add-SilentError $_; return $null }
    if (-not $u -or -not $u.PSObject.Properties['songs']) { return $null }
    $meta = Get-ClipMetaEntry $clip; $start = Get-ClipRecStart $meta $clip.BaseName
    if ($null -eq $start -or $length -le 0) { return $null }
    $songs = @($u.songs | ForEach-Object { $_ } | Where-Object { $_ }); $song = $null
    if ($meta -and $meta.PSObject.Properties['song'] -and $meta.song) { $song = $songs | Where-Object { [int]$_.id -eq [int]$meta.song.id } | Select-Object -First 1 }
    if (-not $song) {
        # not noted with the clip: the song that plays most inside it, else the one that stopped within two minutes before it
        $best = 0.0; foreach ($s in $songs) { foreach ($p in @($s.parts | ForEach-Object { $_ })) { $in = [Math]::Min($start + $length, [double]$p.end) - [Math]::Max($start, [double]$p.start); if ($in -gt $best) { $best = $in; $song = $s } } }
        if (-not $song) { $gap = 120.0; foreach ($s in $songs) { foreach ($p in @($s.parts | ForEach-Object { $_ })) { $g = $start - [double]$p.end; if ($g -ge 0 -and $g -lt $gap) { $gap = $g; $song = $s } } } }
    }
    return [pscustomobject]@{ U = $u; Start = [double]$start; Length = [double]$length; Song = $song; Meta = $meta; Songs = $songs }
}

# ---------- the song's clock ----------
# The stretches of the clip (in clip seconds) where the song is and is not playing, each with the song's own clock at
# its two ends (PosA, PosB; $null when no player clock was read). Before the song first plays the clock stands at its
# start; after a stretch it stands where it stopped.
function Get-SongSpansInClip($song, [double]$start, [double]$length) {
    $out = @(); if (-not $song) { return $out }
    $parts = @($song.parts | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.start })
    $at = 0.0; $pos = $null
    foreach ($p in $parts) { if ([double]$p.end -le $start) { if ($null -ne $p.to) { $pos = [double]$p.to } } }
    if ($null -eq $pos) { $first = $parts | Where-Object { [double]$_.end -gt $start } | Select-Object -First 1; if ($first -and $null -ne $first.from) { $pos = [double]$first.from } }
    foreach ($p in $parts) {
        $a = [Math]::Max(0.0, [double]$p.start - $start); $b = [Math]::Min($length, [double]$p.end - $start); if ($b - $a -le 0.05) { continue }
        if ($a - $at -gt 0.05) { $out += [pscustomobject]@{ A = $at; B = $a; Playing = $false; PosA = $pos; PosB = $pos } }
        $pa = $null; $pb = $null
        if ($null -ne $p.from) { $pa = [double]$p.from + ($start + $a - [double]$p.start); $pb = [double]$p.from + ($start + $b - [double]$p.start); if ($null -ne $p.to) { $pa = [Math]::Min($pa, [double]$p.to); $pb = [Math]::Min($pb, [double]$p.to) } }
        $out += [pscustomobject]@{ A = $a; B = $b; Playing = $true; PosA = $pa; PosB = $pb }
        $at = $b; if ($null -ne $pb) { $pos = $pb }
    }
    if ($length - $at -gt 0.05) { $out += [pscustomobject]@{ A = $at; B = $length; Playing = $false; PosA = $pos; PosB = $pos } }
    return $out
}
function Format-SongClock([double]$sec) { $s = [int][Math]::Floor([Math]::Max(0.0, $sec)); return ('{0}:{1:00}' -f [int][Math]::Floor($s / 60), ($s % 60)) }

# ---------- the lyric lines, as read off the screen ----------
# Kept with the clip (clips.json "lyrics") once read, so a clip made again does not read the screen again.
# Returns: lines[] (s, e in clip seconds, text, next), words[] (every word seen in the lyric view while the song
# played in this clip, used to tell the song's words from talk), how, note.
function Get-ClipLyrics($rx, [IO.FileInfo]$clip) {
    $none = [pscustomobject]@{ lines = @(); words = @(); how = ''; note = '' }
    if (-not $rx -or -not $rx.Song) { $none.note = 'no song belongs to this clip'; return $none }
    if ($rx.Meta -and $rx.Meta.PSObject.Properties['lyrics'] -and $rx.Meta.lyrics -and [int]$rx.Meta.lyrics.version -eq 1) { return $rx.Meta.lyrics }
    $playing = @(Get-SongSpansInClip $rx.Song $rx.Start $rx.Length | Where-Object { $_.Playing })
    if (-not $playing) { $none.note = 'the song does not play inside this clip'; return $none }
    $box = $rx.Song.lyrics; if (-not $box) { $none.note = 'no lyric lines were seen on screen when the recording was understood'; return $none }
    if (-not (Get-Command Get-LyricTimeline -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Understand-Recording.ps1') }
    $lines = @(); $words = @{}; $looks = 0
    foreach ($sp in $playing) {
        $r = Get-LyricTimeline $clip.FullName $box ([double]$sp.A) ([double]$sp.B - [double]$sp.A)
        if (-not $r) { continue }
        $looks += [int]$r.looks; $lines += @($r.lines); foreach ($w in @($r.words)) { $words[[string]$w] = 1 }
    }
    # the lines the first pass saw anywhere in this song count as the song's words too
    foreach ($seen in @($rx.Song.lyricsSeen | ForEach-Object { $_ })) { foreach ($l in @($seen.lines)) { foreach ($w in @((Get-RxKey ([string]$l)) -split ' ' | Where-Object { $_.Length -ge 2 })) { $words[$w] = 1 } } }
    $res = [pscustomobject]@{ version = 1; lines = @($lines); words = @($words.Keys | Sort-Object); how = 'read'; note = "read off the screen in $looks pictures of the clip, where the understanding says the lyric lines sit" }
    if (-not $looks) { $res.how = ''; $res.note = 'the lyric lines could not be read off the screen (the text reader built into Windows is not available)' }
    try { Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ lyrics = $res } -OnlyIfExists } catch { Add-SilentError $_ }
    return $res
}

# ---------- the creator's own words ----------
# Small words that say nothing about whose line it is, and sounds a singer makes between lines.
$script:RxSmallWords = @('a', 'an', 'and', 'the', 'to', 'of', 'in', 'on', 'at', 'is', 'it', 'its', 'im', 'i', 'me', 'my', 'you', 'your', 'we', 'he', 'she', 'they', 'them', 'that', 'this', 'was', 'be', 'so', 'for', 'with', 'but', 'or', 'not', 'no', 'do', 'did', 'have', 'has', 'had', 'are', 'am', 'just', 'like', 'up', 'out', 'if', 'as', 'by', 'what', 'all', 'one', 'can', 'will', 'from', 'how', 'when', 'there', 'then', 'us', 'our', 'his', 'her', 'him', 'were', 'been', 'get', 'got', 'go', 'now', 'oh', 'ooh', 'ah', 'uh', 'um', 'yeah', 'yea', 'whoa', 'woah', 'la', 'na', 'da', 'hey', 'mm', 'mmm', 'hmm', 'baby', 'dont', 'aint', 'cause', 'gonna', 'wanna', 'know', 'let', 'say', 'said', 'see', 'come', 'down', 'again', 'more', 'day', 'way', 'time', 'too', 'right')
# The words of the recording that fall in the clip and are the creator's own: s, e (recording seconds), w, how.
#   - from the microphone's own sound track: every word ("measured")
#   - on a mixed track: every word said while no song plays ("measured")
#   - on a mixed track, while a song plays: nothing, unless the lyric view on screen shows the words are not the
#     song's. That takes a whole breath (words with no half-second pause between them) with at least three telling
#     words and not one word, right or nearly right, of the lyric lines read off the screen for this clip
#     ("guessed"; "captionOverSong": "off" in settings.json turns it off). With no lyric lines read: nothing.
# $lyricWords: the words seen in the lyric view (Get-ClipLyrics), or @() when none were read.
# Round 3 fix (02: "no, He's like that" captioned as his words at 0 s while the song played). Measured cause: on a recording whose microphone
# has its own track ('mic') the words were all taken as his, the song flag and the lyric guard were never looked at (the guard ran only on a
# mixed track). Now, on a mic track, a breath said while a song plays (words parted by under 0.5 s) is NOT his when (a) it has a telling
# word of the lyric lines read off the screen (right or nearly right), or (b) $micDb is given (Get-MicLevels: the microphone's own level in
# found-clip seconds) and the microphone is 15 dB or more under his own speaking level there (the 75th percentile of the microphone where he
# speaks with no song): the microphone is hearing the song, and the speech finder is hearing words in it. Without either, the breath stays his.
$script:MicSongUnder = 15.0
# A word the ear ran on through the music (clip 04: "crazy." 22 s long, 665.41 to 687.41) is held to 1.2 s from its start, the same clamp the finder
# and the song-first check use (Find-MomentClearStart), so the captions, the finder and the check agree on where a word is.
$script:WordMaxSeconds = 1.2
function Set-WordClamp($w) { if (([double]$w.e - [double]$w.s) -gt $script:WordMaxSeconds) { $w.e = [double]$w.s + $script:WordMaxSeconds }; return $w }
function Get-MicLevels([string]$clipFile) {
    $ff = Get-ClipFfmpeg; if (-not $ff -or -not (Test-Path -LiteralPath $clipFile)) { return @() }
    $probe = Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe'); $n = @(& $probe -v error -select_streams a -show_entries stream=index -of csv=p=0 $clipFile).Count; if ($n -lt 2) { return @() }
    $tmp = Join-Path (Get-ClipTempDir) ('miclv-' + [Guid]::NewGuid().ToString('N') + '.txt')
    try {
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clipFile, '-map', '0:a:1', '-vn', '-af', "asetnsamples=n=12000:p=0,astats=metadata=1:reset=1,ametadata=print:key=lavfi.astats.Overall.RMS_level:file=$(($tmp -replace '\\', '/') -replace ':', '\\:')", '-f', 'null', '-') 'Idle'
        if ($r.ExitCode -ne 0 -or -not (Test-Path $tmp)) { return @() }
        $out = @(); $t0 = $null
        foreach ($l in [IO.File]::ReadAllLines($tmp)) {
            if ($l -match 'pts_time:([0-9.]+)') { $t0 = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture) }
            elseif ($l -match 'RMS_level=(\S+)' -and $null -ne $t0) { $v = -120.0; if ($Matches[1] -ne '-inf') { [void][double]::TryParse($Matches[1], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v) }; $out += [pscustomobject]@{ T = $t0; Db = $v } }
        }
        return @($out)
    } catch { Add-SilentError $_; return @() } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}
function Get-CreatorWords($u, [double]$from, [double]$to, $lyricWords = @(), [bool]$overSong = $true, $micDb = @()) {
    if (-not $u -or -not $u.PSObject.Properties['transcript'] -or -not $u.transcript) { return @() }
    $tr = $u.transcript; $mic = ([string]$tr.track -eq 'mic'); $out = New-Object Collections.ArrayList
    # a little more than the clip on both sides, so a line that the clip cuts into is judged whole
    $ws = @($tr.words | ForEach-Object { $_ } | Where-Object { $_ -and [double]$_.e -gt $from - 6 -and [double]$_.s -lt $to + 6 })
    if (-not $ws) {
        # no single words: the timed phrases the understanding trusts, each word given a share of its phrase by its length
        foreach ($p in @($tr.phrases | ForEach-Object { $_ } | Where-Object { $_ -and $_.trusted -and [double]$_.end -gt $from -and [double]$_.start -lt $to })) {
            $toks = @(([string]$p.text) -split '\s+' | Where-Object { $_ }); if (-not $toks) { continue }
            $tot = ($toks | ForEach-Object { $_.Length + 1 } | Measure-Object -Sum).Sum; $t = [double]$p.start; $span = [double]$p.end - [double]$p.start
            foreach ($x in $toks) { $t2 = $t + $span * ($x.Length + 1) / $tot; if ($t2 -gt $from -and $t -lt $to) { [void]$out.Add([pscustomobject]@{ s = $t; e = $t2; w = $x; how = 'estimated'; p = [int]$p.speaker; ph = [string]$p.speakerHow; pc = [double]$p.speakerSure }) }; $t = $t2 }
        }
        return @($out | ForEach-Object { Set-WordClamp $_ })
    }
    $bag = @{}; foreach ($w in @($lyricWords)) { if ($w) { $bag[[string]$w] = 1 } }
    $canTell = $overSong -and -not $mic -and $bag.Count -ge 8
    $micDbL = @($micDb | Where-Object { $_ }); $micRef = $null
    if ($mic -and $micDbL.Count) {
        $vals = @(); foreach ($w in $ws) { if (-not [int]$w.song -and [double]$w.e -gt $from -and [double]$w.s -lt $to) { foreach ($m in $micDbL) { if ($m.T -lt [double]$w.e - $from -and $m.T + 0.25 -gt [double]$w.s - $from) { $vals += [double]$m.Db } } } }
        if ($vals.Count -ge 8) { $sv = @($vals | Sort-Object); $micRef = [double]$sv[[int][Math]::Floor(0.75 * ($sv.Count - 1))] }
    }
    $micLow = { param([double]$s, [double]$e) if ($null -eq $micRef) { return $false }; $mx = -120.0; foreach ($m in $micDbL) { if ($m.T -lt $e - $from -and $m.T + 0.25 -gt $s - $from -and [double]$m.Db -gt $mx) { $mx = [double]$m.Db } }; return ($mx -lt $micRef - $script:MicSongUnder) }
    # Under the song the words are taken a breath at a time (parted by a pause of half a second or more). A breath is
    # the creator's only when it has at least three telling words and NOT ONE word of the song in it, heard right or
    # nearly right: a sung line the ear got half wrong still has the song's words either side of the wrong ones.
    $bagList = @($bag.Keys | Where-Object { $_.Length -ge 5 })
    $isSongWord = { param([string]$k)
        foreach ($p in @($k -split ' ' | Where-Object { $_ })) {
            if ($bag.ContainsKey($p)) { return $true }
            if ($p.Length -ge 5) { foreach ($b in $bagList) { if ([Math]::Abs($b.Length - $p.Length) -le 2 -and (Get-EditDistance $p $b) -le 2) { return $true } } }
        }
        return $false }
    $breath = New-Object Collections.ArrayList
    $close = {
        if ($breath.Count) {
            $telling = 0; $song = $false
            foreach ($r in $breath) { $k = Get-RxKey ([string]$r.w); if ((-not $k) -or $k.Length -lt 2 -or $script:RxSmallWords -contains $k) { continue }; if (& $isSongWord $k) { $song = $true; break }; $telling++ }
            if ($mic) { if (-not $song -and -not (& $micLow ([double]$breath[0].s) ([double]$breath[$breath.Count - 1].e))) { foreach ($r in $breath) { [void]$out.Add([pscustomobject]@{ s = [double]$r.s; e = [double]$r.e; w = [string]$r.w; how = 'measured'; p = [int]$r.p; ph = [string]$r.ph; pc = [double]$r.pc }) } } }
            elseif (-not $song -and $telling -ge 3) { foreach ($r in $breath) { [void]$out.Add([pscustomobject]@{ s = [double]$r.s; e = [double]$r.e; w = [string]$r.w; how = 'guessed'; p = [int]$r.p; ph = [string]$r.ph; pc = [double]$r.pc }) } }
            $breath.Clear()
        } }
    $prevE = -100.0
    foreach ($w in $ws) {
        if ($mic -and [int]$w.song -and $overSong -and ($bag.Count -or $null -ne $micRef)) { if ($breath.Count -and ([double]$w.s - $prevE) -ge 0.5) { & $close }; [void]$breath.Add($w); $prevE = [double]$w.e; continue }
        if ($mic -or -not [int]$w.song) { & $close; [void]$out.Add([pscustomobject]@{ s = [double]$w.s; e = [double]$w.e; w = [string]$w.w; how = 'measured'; p = [int]$w.p; ph = [string]$w.ph; pc = [double]$w.pc }); $prevE = [double]$w.e; continue }
        if ($canTell) { if ($breath.Count -and ([double]$w.s - $prevE) -ge 0.5) { & $close }; [void]$breath.Add($w) }
        $prevE = [double]$w.e
    }
    & $close
    return @($out | Where-Object { $_.e -gt $from -and $_.s -lt $to } | ForEach-Object { Set-WordClamp $_ })
}
function Get-EditDistance([string]$a, [string]$b) {
    $n = $a.Length; $m = $b.Length; if (-not $n) { return $m }; if (-not $m) { return $n }
    $prev = New-Object int[] ($m + 1); $cur = New-Object int[] ($m + 1); for ($j = 0; $j -le $m; $j++) { $prev[$j] = $j }
    for ($i = 1; $i -le $n; $i++) { $cur[0] = $i; for ($j = 1; $j -le $m; $j++) { $c = if ($a[$i - 1] -ceq $b[$j - 1]) { 0 } else { 1 }; $cur[$j] = [Math]::Min([Math]::Min($prev[$j] + 1, $cur[$j - 1] + 1), $prev[$j - 1] + $c) }; $t = $prev; $prev = $cur; $cur = $t }
    return $prev[$m]
}

# Caption lines from words: short enough to be read big (at most $lineChars letters on a line, two lines), broken
# where the speaker pauses or a sentence ends. Times are clip seconds. Each line keeps its words with their times.
# Who speaks (when the understanding worked it out: p on each word): a line is never shared by two people, and it
# says whose it is (Speaker: person 1 or 2, SpeakerHow, SpeakerSure) only when at least half its words are told and
# every told word is the same person's. Anything else is Speaker 0: not told.
function ConvertTo-CaptionCues($words, [double]$clipStart, [double]$clipLength, [int]$lineChars = 12) {
    $cues = New-Object Collections.ArrayList; $cur = $null; $max = [Math]::Max(10, $lineChars * 2 - 2)
    foreach ($w in @($words)) {
        $txt = (([string]$w.w) -replace '\s+', ' ').Trim(); if (-not $txt) { continue }
        $s = [Math]::Max(0.0, [double]$w.s - $clipStart); $e = [Math]::Min($clipLength, [double]$w.e - $clipStart); if ($e -le $s) { continue }
        $wp = 0; $wh = ''; $wc = 0.0; if ($w.PSObject.Properties['p'] -and [int]$w.p -gt 0) { $wp = [int]$w.p; $wh = [string]$w.ph; $wc = [double]$w.pc }
        $break = (-not $cur) -or ($s - $cur.End -ge 0.6) -or ($cur.Text -match '[.!?]["'']?$') -or (($cur.Text.Length + 1 + $txt.Length) -gt $max) -or ($cur.How -ne [string]$w.how) -or ($cur.Words.Count -ge 2 -and $cur.Text -match ',$') -or ($wp -gt 0 -and $cur.LastP -gt 0 -and $wp -ne $cur.LastP)
        if ($break) { $cur = [pscustomobject]@{ Start = $s; End = $e; Text = $txt; How = [string]$w.how; Words = (New-Object Collections.ArrayList); Speaker = 0; SpeakerHow = 'not told'; SpeakerSure = 0.0; LastP = 0 }; [void]$cues.Add($cur) }
        else { $cur.End = $e; $cur.Text += ' ' + $txt }
        [void]$cur.Words.Add([pscustomobject]@{ S = $s; E = $e; W = $txt; P = $wp; Ph = $wh; Pc = $wc })
        if ($wp -gt 0) { $cur.LastP = $wp }
    }
    foreach ($c in $cues) {
        $told = @($c.Words | Where-Object { $_.P -gt 0 }); if (-not $told.Count -or $told.Count * 2 -lt $c.Words.Count) { continue }
        if (@($told | ForEach-Object { $_.P } | Sort-Object -Unique).Count -ne 1) { continue }
        $hs = @($told | ForEach-Object { $_.Ph }); $c.Speaker = [int]$told[0].P; $c.SpeakerHow = if ($hs -contains 'voice and mouth') { 'voice and mouth' } elseif ($hs -contains 'voice') { 'voice' } else { 'mouth' }
        $c.SpeakerSure = [Math]::Round((($told | ForEach-Object { $_.Pc } | Measure-Object -Average).Average), 2)
    }
    # a line stays up a moment after its last word, never into the next line
    for ($i = 0; $i -lt $cues.Count; $i++) { $next = if ($i + 1 -lt $cues.Count) { [double]$cues[$i + 1].Start } else { $clipLength }; $cues[$i].End = [Math]::Max($cues[$i].End, [Math]::Min($cues[$i].End + 0.45, $next)) }
    return @($cues)
}
# A colour for each person, from the brand: person 1 (on the left of the camera picture) speaks in the brand's accent,
# person 2 in its companion (the accent turned well round the colour wheel, kept light enough to read with a dark
# edge). Returns the two as #RRGGBB, person 1 first.
function Get-SpeakerColours($brand = $null) {
    $accent = '#FFE600'; if ($brand) { foreach ($k in 'accent', 'highlight') { if ([string]$brand.$k -match '^#[0-9A-Fa-f]{6}$') { $accent = [string]$brand.$k; break } } }
    $r = [Convert]::ToInt32($accent.Substring(1, 2), 16) / 255.0; $g = [Convert]::ToInt32($accent.Substring(3, 2), 16) / 255.0; $b = [Convert]::ToInt32($accent.Substring(5, 2), 16) / 255.0
    $mx = [Math]::Max($r, [Math]::Max($g, $b)); $mn = [Math]::Min($r, [Math]::Min($g, $b)); $l = ($mx + $mn) / 2; $d = $mx - $mn; $h = 0.0; $s = 0.0
    if ($d -gt 0.0001) { $s = $d / (1 - [Math]::Abs(2 * $l - 1)); if ($mx -eq $r) { $h = 60 * ((($g - $b) / $d) % 6) } elseif ($mx -eq $g) { $h = 60 * (($b - $r) / $d + 2) } else { $h = 60 * (($r - $g) / $d + 4) } }
    if ($h -lt 0) { $h += 360 }
    $toHex = { param([double]$hh, [double]$ss, [double]$ll)
        $c = (1 - [Math]::Abs(2 * $ll - 1)) * $ss; $x = $c * (1 - [Math]::Abs(($hh / 60) % 2 - 1)); $m = $ll - $c / 2; $k = [int][Math]::Floor($hh / 60) % 6
        $rgb = switch ($k) { 0 { $c, $x, 0 } 1 { $x, $c, 0 } 2 { 0, $c, $x } 3 { 0, $x, $c } 4 { $x, 0, $c } default { $c, 0, $x } }
        '#' + (($rgb | ForEach-Object { ([int][Math]::Round(($_ + $m) * 255)).ToString('X2') }) -join '') }
    # a caption has a dark edge, so both colours are kept light; a brand accent that is dark or grey is lifted
    $one = & $toHex $h ([Math]::Max($s, 0.75)) ([Math]::Max(0.5, [Math]::Min(0.72, $l)))
    if ($s -ge 0.75 -and $l -ge 0.5 -and $l -le 0.72) { $one = $accent.ToUpper() }
    $two = & $toHex (($h + 150) % 360) ([Math]::Max($s, 0.75)) 0.62
    # how light a colour looks depends on its hue (a blue is far darker than a yellow of the same lightness): each is lifted until it reads
    $lum = { param([string]$c) $v = 0..2 | ForEach-Object { $x = [Convert]::ToInt32($c.Substring(1 + 2 * $_, 2), 16) / 255.0; if ($x -le 0.03928) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; 0.2126 * $v[0] + 0.7152 * $v[1] + 0.0722 * $v[2] }
    $lift = { param([string]$c, [double]$hh) $ll = 0.62; while ((& $lum $c) -lt 0.30 -and $ll -lt 0.9) { $ll += 0.04; $c = & $toHex $hh 0.9 $ll }; $c }
    return @((& $lift $one $h), (& $lift $two (($h + 150) % 360)))
}
# Gives each caption line whose speaker is known that person's colour: the word being said lights up in it (Lit), and
# a look that lights no word writes the whole line in it (Tint); both are subtitle colours. In a clip where somebody
# is known, a line whose speaker is NOT told lights its word in plain white, so it cannot be taken for anybody's.
# With nobody known in the clip, or "captionSpeakerColours": "off" in settings.json, every line is left as it was.
# Returns how many lines were coloured.
function Set-CueSpeakerColours($cues, $brand = $null) {
    try { if ($script:SettingsFile -and (Test-Path -LiteralPath $script:SettingsFile) -and [string](Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json).captionSpeakerColours -eq 'off') { return 0 } } catch { Add-SilentError $_ }
    $cols = @(Get-SpeakerColours $brand); $n = 0
    $known = @($cues | Where-Object { $_ -and $_.PSObject.Properties['Speaker'] -and [int]$_.Speaker -ge 1 -and [int]$_.Speaker -le 2 }); if (-not $known.Count) { return 0 }
    foreach ($c in @($cues | Where-Object { $_ })) {
        if ($known -contains $c) { $col = (ConvertTo-AssColour $cols[[int]$c.Speaker - 1]) + '&'; $c | Add-Member -NotePropertyName Lit -NotePropertyValue $col -Force; $c | Add-Member -NotePropertyName Tint -NotePropertyValue $col -Force; $n++ }
        else { $c | Add-Member -NotePropertyName Lit -NotePropertyValue '&H00FFFFFF&' -Force }
    }
    return $n
}
function ConvertTo-SrtText($cues) {
    $tc = { param([double]$x) $ts = [TimeSpan]::FromSeconds([Math]::Max(0.0, $x)); '{0:00}:{1:00}:{2:00},{3:000}' -f [int][Math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds, $ts.Milliseconds }
    $sb = New-Object Text.StringBuilder; $n = 0
    foreach ($c in @($cues)) { $n++; [void]$sb.Append("$n`n$(& $tc ([double]$c.Start)) --> $(& $tc ([double]$c.End))`n$((([string]$c.Text) -replace '\s+', ' ').Trim())`n`n") }
    return $sb.ToString()
}

# The captions of a Reactions clip. Returns Cues (Start, End, Text, Words) and Said (one plain line for the log).
# $listen: a script block that listens to the clip itself and returns timed lines (Start, End, Text); used only when
# the understanding did not hear the words at all, and then only the lines said while no song plays are kept.
function Get-ReactionCaptions($rx, $lyrics, [int]$lineChars, [scriptblock]$listen = $null, [bool]$overSong = $true) {
    $tr = $rx.U.transcript; $heard = $tr -and (@($tr.words | ForEach-Object { $_ } | Where-Object { $_ }).Count -or @($tr.phrases | ForEach-Object { $_ } | Where-Object { $_ }).Count)
    if ($heard) {
        $ws = @(Get-CreatorWords $rx.U $rx.Start ($rx.Start + $rx.Length) @($lyrics.words) $overSong $(if ($rx.PSObject.Properties['MicDb']) { @($rx.MicDb) } else { @() }))
        $cues = @(ConvertTo-CaptionCues $ws $rx.Start $rx.Length $lineChars)
        $g = @($ws | Where-Object { $_.how -eq 'guessed' }).Count
        if (-not $cues) { return [pscustomobject]@{ Cues = @(); Said = 'none: none of your own words were heard in this clip, and the song''s words are never shown as captions' } }
        $said = "your own words only, from what was understood of the recording ($($cues.Count) lines, $(if (@($ws | Where-Object { $_.how -eq 'estimated' }).Count) { 'word times estimated from timed phrases' } else { 'each word at its own time' }))"
        if ($g) { $said += ". $g word(s) said over the song are included: none of them is in the lyric lines read off the screen, so they are taken to be yours (a guess; `"captionOverSong`": `"off`" in settings.json stops this)" }
        return [pscustomobject]@{ Cues = $cues; Said = $said }
    }
    if (-not $listen) { return [pscustomobject]@{ Cues = @(); Said = 'none: the words of this recording were not heard when it was understood' } }
    $mic = ([string]$tr.track -eq 'mic'); $spans = @(); foreach ($s in @($rx.Songs)) { $spans += @(Get-SongSpansInClip $s $rx.Start $rx.Length | Where-Object { $_.Playing }) }
    $all = @(& $listen); $keep = @($all | Where-Object { $c = $_; $mic -or -not @($spans | Where-Object { [Math]::Min([double]$c.End, $_.B) - [Math]::Max([double]$c.Start, $_.A) -gt 0.15 }).Count })
    $cues = @($keep | ForEach-Object { [pscustomobject]@{ Start = [double]$_.Start; End = [double]$_.End; Text = [string]$_.Text; How = 'estimated'; Words = $null } })
    if (-not $cues) { return [pscustomobject]@{ Cues = @(); Said = "none: the clip was listened to afresh, and $(if ($all) { 'everything heard was said while the song played, so it may be the song''s own words' } else { 'nothing was heard' })" } }
    return [pscustomobject]@{ Cues = $cues; Said = "listened to afresh (the understanding has no words): $($cues.Count) line(s) said while no song played; $($all.Count - $cues.Count) heard under the song were left out" }
}

# ---------- the headline ----------
# Why a text cannot be a headline, or '' when it can: it is cut off with dots, or it is a line of the song.
function Get-HeadlineProblem([string]$text, $lyricLines = @(), [string]$songTitle = '') {
    $t = ([string]$text).Trim(); if (-not $t) { return 'empty' }
    if ($t -match '(\.\.\.|\.\.|' + [char]0x2026 + ')\s*$') { return 'it is cut off with dots' }
    if ($t -match '^\s*wait for it[\s.!]*$') { return 'it is the stock line, not a headline about this clip' }
    $k = Get-RxKey $t; $toks = @($k -split ' ' | Where-Object { $_ }); if (-not $toks) { return 'empty' }
    foreach ($l in (@($lyricLines) + @($songTitle))) { $lk = Get-RxKey ([string]$l); if (-not $lk) { continue }
        if ($lk -eq $k) { return 'it is a line of the song' }
        $lt = @($lk -split ' ' | Where-Object { $_ }); if ($toks.Count -ge 3 -and $lt.Count -ge 3) { $hit = @($toks | Where-Object { $lt -contains $_ }).Count; if ($hit / [double]$toks.Count -ge 0.8 -and $hit / [double]$lt.Count -ge 0.6) { return 'it is a line of the song' } } }
    return ''
}
# The headline a clip gets, in order: the title written for it (the AI's, or one the creator saved), else the text
# the creator typed for this run. Never what was heard. Returns Text ('' = none) and Why (plain words for the log).
function Select-ClipHeadline([string]$title, [string]$typed, $lyricLines = @(), [string]$songTitle = '') {
    $why = @()
    foreach ($c in @(@('the title written for this clip', $title), @('the headline text you typed', $typed))) {
        $t = ([string]$c[1]).Trim(); if (-not $t) { continue }
        $p = Get-HeadlineProblem $t $lyricLines $songTitle
        if (-not $p) { return [pscustomobject]@{ Text = $t; Why = $c[0] } }
        $why += "$($c[0]) (`"$t`") was not used: $p"
    }
    if (-not $why) { $why = @('no title was written for it and no headline was typed') }
    return [pscustomobject]@{ Text = ''; Why = ($why -join '; ') }
}

# ---------- the music player bar ----------
function ConvertTo-AssColour([string]$hex, [string]$alpha = '00') { if ($hex -notmatch '^#([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$') { return "&H$($alpha)FFFFFF" }; return "&H$alpha$($Matches[3])$($Matches[2])$($Matches[1])".ToUpper() }
function Get-RoundRectPath([int]$w, [int]$h, [int]$r) {
    $r = [Math]::Min($r, [int]([Math]::Min($w, $h) / 2)); $k = [int][Math]::Round($r * 0.45)
    return "m $r 0 l $($w - $r) 0 b $($w - $k) 0 $w $k $w $r l $w $($h - $r) b $w $($h - $k) $($w - $k) $h $($w - $r) $h l $r $h b $k $h 0 $($h - $k) 0 $($h - $r) l 0 $r b 0 $k $k 0 $r 0"
}
# Where the bar sits in a picture W x H: above the bottom safe area, inside the left and right safe edges.
# $tall: with the two lyric rows. Returns X, Y, W, H (pixels) and K (the scale against a 1080-wide clip).
function Get-SongBarBox([int]$W, [int]$H, [bool]$tall) {
    $z = Get-ClipSafeZone $W $H; $k = $W / 1080.0; if ($H -lt $W) { $k = $H / 1080.0 }
    $bh = [int][Math]::Round($(if ($tall) { 268 } else { 160 }) * $k); $bw = [Math]::Min($W - $z.Left - $z.Right, [int][Math]::Round(860 * $k))
    return [pscustomobject]@{ X = [int]$z.Left; Y = [int]($H - $z.Bottom - $bh - [Math]::Round(12 * $k)); W = [int]$bw; H = $bh; K = $k }
}
# Filter text that softens the picture behind the bar (added to a chain just before the subtitles are burned in), so
# the bar reads as a pane of glass over the video and not as a slab. Kept a little inside the bar's rounded corners.
function Get-SongBarBlend($bar) {
    if (-not $bar) { return '' }
    $b = $bar.Box; $i = [int][Math]::Round(9 * $b.K); $w = [int]([Math]::Floor(($b.W - 2 * $i) / 2) * 2); $x = $b.X + $i
    $pc = $bar.PaneC; $pt = $bar.PaneT; $fi = { param([double]$v) $v.ToString('0.000', $script:RxInv) }
    $yc = $pc.Y + $i; $hc = [int]([Math]::Floor(($pc.H - 2 * $i) / 2) * 2); $yt = $pt.Y + $i; $ht = [int]([Math]::Floor(($pt.H - 2 * $i) / 2) * 2)
    $spans = @($bar.TallSpans | Where-Object { $_ })
    $shownEn = Get-SongBarShownExpr $bar; if ($shownEn) { $shownEn = ":enable='$shownEn'" }      # the glass goes with the card when a caption takes its place
    if (-not $spans -or $ht - $hc -lt 8) { return ",split[sbb1][sbb2];[sbb2]crop=$($w):$($hc):$($x):$($yc),gblur=sigma=18[sbb3];[sbb1][sbb3]overlay=$($x):$($yc)$shownEn" }
    # softened behind the whole open pane while a lyric line shows, and behind the closed pane the rest of the time
    $en = ($spans | ForEach-Object { "between(t,$(& $fi $_[0]),$(& $fi $_[1]))" }) -join '+'
    return ",split=3[sbb1][sbb2][sbb4];[sbb2]crop=$($w):$($hc):$($x):$($yc),gblur=sigma=18[sbb3];[sbb4]crop=$($w):$($ht):$($x):$($yt),gblur=sigma=18[sbb5];[sbb1][sbb3]overlay=$($x):$($yc):enable='not($en)'[sbb6];[sbb6][sbb5]overlay=$($x):$($yt):enable='$en'"
}
# Filter text that lays the song's real cover over the bar's tile (added to a chain straight after the subtitles are
# burned in), or '' when the bar has no cover picture and keeps its drawn note.
function Get-SongBarArt($bar) {
    if (-not $bar -or -not [string]$bar.ArtRel) { return '' }
    $wait = ''; if ($bar.PSObject.Properties['HideUntil'] -and [double]$bar.HideUntil -gt 0.05) { $wait = ":enable='gte(t,$(([double]$bar.HideUntil).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)))'" }      # the cover waits while the headline is up over the bar
    $shownEn = Get-SongBarShownExpr $bar; if ($shownEn) { $wait = ":enable='$shownEn'" }      # (CardGone carries the wait for the headline too)
    return "[sba0];movie=$($bar.ArtRel)[sba1];[sba0][sba1]overlay=$([int]$bar.TileX):$([int]$bar.TileY)$wait"
}
# While the headline is up over the bar (a layout with no free room for it anywhere else), the bar waits: every line it
# is made of is invisible until $until seconds and is shown from then on, in its own alpha. Nothing is re-timed, so the
# progress line and the clock are where they would have been. An event that ends before $until is dropped.
function Hide-SongBarEvents($events, [double]$until) {
    $out = New-Object Collections.ArrayList; $inv = [Globalization.CultureInfo]::InvariantCulture
    $secs = { param([string]$t) $p = $t -split '[:.]'; [double]$p[0] * 3600 + [double]$p[1] * 60 + [double]$p[2] + [double]$p[3] / 100.0 }
    foreach ($e in @($events)) {
        $s = [string]$e
        if ($s -notmatch '^Dialogue: \d+,(\d+:\d\d:\d\d\.\d\d),(\d+:\d\d:\d\d\.\d\d),') { [void]$out.Add($s); continue }
        $a = & $secs $Matches[1]; $b = & $secs $Matches[2]
        if ($a -ge $until - 0.005) { [void]$out.Add($s); continue }
        if ($b -le $until + 0.005) { continue }
        $i = $s.IndexOf('{'); $j = if ($i -ge 0) { $s.IndexOf('}', $i) } else { -1 }
        if ($i -lt 0 -or $j -lt 0) { [void]$out.Add($s); continue }
        $tags = $s.Substring($i + 1, $j - $i - 1); $at = [int][Math]::Round(($until - $a) * 1000)
        $m1 = [regex]::Matches($tags, '\\1a&H([0-9A-Fa-f]{2})&'); $a1 = if ($m1.Count) { $m1[$m1.Count - 1].Groups[1].Value } else { '00' }
        $m3 = [regex]::Matches($tags, '\\3a&H([0-9A-Fa-f]{2})&'); $hide = '\1a&HFF&'; $back = "\1a&H$($a1)&"
        if ($m3.Count) { $hide += '\3a&HFF&'; $back += "\3a&H$($m3[$m3.Count - 1].Groups[1].Value)&" }
        [void]$out.Add($s.Substring(0, $j) + $hide + "\t($at,$($at + 20),$back)" + $s.Substring($j))
    }
    return @($out)
}
# The card gives way to a spoken caption (one person fills the frame, and the caption stands where the card does): the
# stretches of the finished clip, in seconds, when a caption is up (pairs, any order), are joined when under $join
# seconds apart (the card does not flicker between two words), and each is padded by $pad. Returns sorted pairs.
function Get-CardGoneSpans($spans, [double]$pad = 0.08, [double]$join = 0.7) {
    $out = @(); foreach ($sp in @($spans | Where-Object { $_ -and [double]$_[1] -gt [double]$_[0] } | Sort-Object { [double]$_[0] })) {
        $a = [double]$sp[0] - $pad; $b = [double]$sp[1] + $pad
        if ($out.Count -and $a - [double]$out[-1][1] -lt $join) { $out[-1][1] = [Math]::Max([double]$out[-1][1], $b) } else { $out += , @([Math]::Max(0.0, $a), $b) } }
    return $out
}
# One rule for when the one-person song card is hidden, and so for whether the slim song line rides (round 5): the drawing
# (Get-RxLayer in Convert-Clip.ps1, then New-SongBar) and the choice between UNDER and OVER (Set-OneWordsPicture) all call these,
# so the choice can never count a slim line the drawing then leaves out (round 4, clip 02), or the other way round.
#   Get-CardStepAside: the stretches the card steps aside for. OVER: while captions are up, gaps under 2.0 s joined. UNDER: while a
#     caption is up or the chin is down in the card ($chinSpans), padded 0.08 s and joined over 0.7 s.
#   Get-CardHidden: those with the wait for the headline ($hideUntil) put in front, joined over 0.6 s, as New-SongBar draws them.
#   Test-SlimRides: the slim line rides when the full card is not on screen for good by $by seconds.
function Get-CardStepAside($capSpans, $chinSpans, [bool]$over) {
    if ($over) { return @(Get-CardGoneSpans $capSpans 0.0 2.0) }
    return @(Get-CardGoneSpans (@($capSpans) + @(Get-CardGoneSpans $chinSpans 0.0 0.1)) 0.08 0.7)
}
function Get-CardHidden($cardGone, [double]$hideUntil) {
    $gone = @(Get-CardGoneSpans $cardGone 0.0 0.0); if (-not $gone.Count) { return @() }
    $all2 = @(); if ($hideUntil -gt 0.05) { $all2 += , @(0.0, $hideUntil) }; foreach ($g in $gone) { $all2 += , @([double]$g[0], [double]$g[1]) }
    return @(Get-CardGoneSpans $all2 0.0 0.6)
}
function Test-SlimRides($capSpans, $chinSpans, [bool]$over, [double]$hideUntil, [double]$length, [double]$by = 3.5) {
    $aside = @(Get-CardStepAside $capSpans $chinSpans $over)      # collected first: one stretch passed on bare would be two loose numbers
    $bar = [pscustomobject]@{ HideUntil = $hideUntil; CardGone = @(Get-CardHidden $aside $hideUntil) }
    return [bool](Test-SlimSongLine 'song' (Get-CardFirstShown $bar $length) $by)
}
# ffmpeg's enable expression for "the card is on screen now" given the stretches it is gone for, or '' when there are none.
function Get-SongBarShownExpr($bar) {
    if (-not $bar -or -not $bar.PSObject.Properties['CardGone'] -or -not @($bar.CardGone).Count) { return '' }
    $fi = { param([double]$v) $v.ToString('0.###', $script:RxInv) }
    return 'not(' + ((@($bar.CardGone) | ForEach-Object { "between(t,$(& $fi $_[0]),$(& $fi $_[1]))" }) -join '+') + ')'
}
# The same as Hide-SongBarEvents for any number of stretches: every line of the card is invisible inside each stretch
# in $spans (pairs, seconds) and comes back, in its own alpha, when it ends. Nothing is re-timed. A line wholly inside
# one stretch is dropped.
function Hide-SongBarSpans($events, $spans) {
    $out = New-Object Collections.ArrayList
    $secs = { param([string]$t) $p = $t -split '[:.]'; [double]$p[0] * 3600 + [double]$p[1] * 60 + [double]$p[2] + [double]$p[3] / 100.0 }
    $gs = @($spans | Where-Object { $_ -and [double]$_[1] -gt [double]$_[0] } | Sort-Object { [double]$_[0] })
    foreach ($e in @($events)) {
        $s = [string]$e
        if ($s -notmatch '^Dialogue: \d+,(\d+:\d\d:\d\d\.\d\d),(\d+:\d\d:\d\d\.\d\d),') { [void]$out.Add($s); continue }
        $a = & $secs $Matches[1]; $b = & $secs $Matches[2]
        $hit = @($gs | Where-Object { [double]$_[0] -lt $b - 0.005 -and [double]$_[1] -gt $a + 0.005 })
        if (-not $hit.Count) { [void]$out.Add($s); continue }
        if (@($hit | Where-Object { [double]$_[0] -le $a + 0.005 -and [double]$_[1] -ge $b - 0.005 }).Count) { continue }
        $i = $s.IndexOf('{'); $j = if ($i -ge 0) { $s.IndexOf('}', $i) } else { -1 }
        if ($i -lt 0 -or $j -lt 0) { [void]$out.Add($s); continue }
        $tags = $s.Substring($i + 1, $j - $i - 1)
        $m1 = [regex]::Matches($tags, '\\1a&H([0-9A-Fa-f]{2})&'); $a1 = if ($m1.Count) { $m1[$m1.Count - 1].Groups[1].Value } else { '00' }
        $m3 = [regex]::Matches($tags, '\\3a&H([0-9A-Fa-f]{2})&'); $hide = '\1a&HFF&'; $back = "\1a&H$($a1)&"
        if ($m3.Count) { $hide += '\3a&HFF&'; $back += "\3a&H$($m3[$m3.Count - 1].Groups[1].Value)&" }
        $add = ''
        foreach ($g in $hit) {
            $g0 = [Math]::Max([double]$g[0], $a); $g1 = [Math]::Min([double]$g[1], $b)
            if ($g0 -le $a + 0.005) { $add += $hide } else { $at = [int][Math]::Round(($g0 - $a) * 1000); $add += "\t($at,$($at + 20),$hide)" }
            if ($g1 -lt $b - 0.005) { $at = [int][Math]::Round(($g1 - $a) * 1000); $add += "\t($at,$($at + 20),$back)" }
        }
        [void]$out.Add($s.Substring(0, $j) + $add + $s.Substring($j))
    }
    return @($out)
}
# What the bar is drawn in: the brand's own three colours and its type pair, so the bar belongs to the same brand
# as the cover. Ink is the glass, paper the lettering, the accent the progress line and the edge of the tile.
# With no brand: near-black, white and yellow, in Segoe UI. Fonts are ones installed on the PC (the subtitle burner
# cannot use the app's own Inter file, so Segoe UI stands in for it, as it does for the captions).
function Get-SongBarLook($brand) {
    $o = [pscustomobject]@{ Accent = '#FFE600'; Ink = '#0E0E14'; Paper = '#FFFFFF'; Head = 'Segoe UI Semibold'; Sub = 'Segoe UI'; SubItalic = 0; Caps = $false; Wide = 0.42 }
    if (-not $brand) { return $o }
    foreach ($pr in @(@('Accent', 'accent', 'highlight'), @('Ink', 'ink', ''), @('Paper', 'paper', ''))) { foreach ($k in $pr[1], $pr[2]) { if ($k -and [string]$brand.$k -match '^#[0-9A-Fa-f]{6}$') { $o.($pr[0]) = [string]$brand.$k; break } } }
    try {
        if (Get-Command Get-BrandPair -ErrorAction SilentlyContinue) {
            $p = Get-BrandPair $brand; $head = ([string]$brand.font -replace '[,{}\\]', '').Trim()
            if ($head) { $o.Head = $head; $o.Caps = [bool]$brand.caps; $o.Wide = [Math]::Max(0.36, [Math]::Min(0.62, $(if ($o.Caps) { [double]$p.wideCaps } else { [double]$p.wide }) * 0.86)) }
            if ([string]$p.sub -eq 'Georgia') { $o.Sub = 'Georgia'; $o.SubItalic = -1 }
        }
    } catch { Add-SilentError $_ }
    if ((Get-Command Get-ColourContrast -ErrorAction SilentlyContinue) -and (Get-ColourContrast $o.Ink $o.Paper) -lt 4.5) { $o.Ink = '#0E0E14'; $o.Paper = '#FFFFFF' }      # the lettering has to read on the glass
    return $o
}
# The bar as subtitle lines. $segments: how the finished clip maps to the found clip, each Out (second of the finished
# clip it starts at), Src (second of the found clip shown there), Len. Returns $null when there is no song or no title
# (a name is never guessed), else Styles[], Events[], Box, and Said (plain words for the log).
#   $place  where the bar goes when the layout says so: Y (the top of the title row) and LyricsAbove (the lyric rows
#           open upward from the title row instead of downward). Without it: just above the bottom safe area.
#   $quiet  stretches of the finished clip (pairs: start, end) when a spoken caption is up: the lyric line gives way.
#   $art    the song's real cover as a picture ffmpeg can read (path relative to its folder), the size of the tile.
function New-SongBar($rx, $lyrics, [int]$W, [int]$H, $segments, $brand = $null, $place = $null, $quiet = @(), [string]$art = '', [double]$hideUntil = 0.0, $cardGone = @()) {
    if (-not $rx -or -not $rx.Song) { return $null }
    $title = ([string]$rx.Song.title).Trim(); if (-not $title) { return $null }
    $artist = ([string]$rx.Song.artist).Trim(); $album = ([string]$rx.Song.album).Trim()
    $lines = @($lyrics.lines | ForEach-Object { $_ } | Where-Object { $_ -and [string]$_.text })
    $spans = @(Get-SongSpansInClip $rx.Song $rx.Start $rx.Length)
    $total = $null; if ($rx.Song.PSObject.Properties['length'] -and $null -ne $rx.Song.length -and [double]$rx.Song.length -gt 5) { $total = [double]$rx.Song.length }
    $hasClock = [bool]@($spans | Where-Object { $null -ne $_.PosA }).Count
    $box = Get-SongBarBox $W $H ([bool]$lines.Count); $k = $box.K; $f = { param([double]$v) [int][Math]::Round($v * $k) }
    $compactH = [int][Math]::Round(160 * $k); $rows = (& $f 268) - $compactH; $above = [bool]($place -and $place.LyricsAbove)
    # $y0 is the top of the title row. The lyric rows open under it, or (when the layout asks) above it.
    $y0 = $box.Y; if ($place -and $null -ne $place.Y) { $y0 = [int]$place.Y }
    $paneTY = $y0; if ($above -and $lines.Count) { $paneTY = $y0 - $rows }
    $box = [pscustomobject]@{ X = $box.X; Y = $paneTY; W = $box.W; H = $(if ($lines.Count) { $compactH + $rows } else { $compactH }); K = $k }
    $look = Get-SongBarLook $brand
    $cAccent = ConvertTo-AssColour $look.Accent; $cPaper = ConvertTo-AssColour $look.Paper; $cDim = ConvertTo-AssColour $look.Paper '78'; $cInk = ConvertTo-AssColour $look.Ink
    $c1 = { param([string]$c) $c.Substring(0, 2) + $c.Substring(4) + '&' }      # &H00BBGGRR -> &HBBGGRR& for use inside a line
    $x0 = $box.X; $pad = & $f 24; $tile = & $f 86
    $styles = @(
        "Style: BarShape,Arial,20,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1",
        "Style: BarTitle,$($look.Head),$(& $f 50),$cPaper,&H000000FF,&H50000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1",
        "Style: BarArtist,$($look.Sub),$(& $f 38),$cPaper,&H000000FF,&H50000000,&H00000000,0,$($look.SubItalic),0,0,100,100,0,0,1,0,0,7,0,0,0,1",
        "Style: BarClock,Segoe UI Semibold,$(& $f 30),$cPaper,&H000000FF,&H50000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,9,0,0,0,1",
        "Style: BarLyric,$(if ($look.Sub -eq 'Segoe UI') { 'Segoe UI Semibold' } else { $look.Sub }),$(& $f 44),$cPaper,&H000000FF,&H50000000,&H00000000,0,-1,0,0,100,100,0,0,1,0,0,7,0,0,0,1",
        "Style: BarNext,$($look.Sub),$(& $f 34),$cDim,&H000000FF,&H50000000,&H00000000,0,-1,0,0,100,100,0,0,1,0,0,7,0,0,0,1")
    $ev = New-Object Collections.ArrayList
    $tm = { param([double]$a, [double]$b) "$(ConvertTo-AssTime $a),$(ConvertTo-AssTime $b)" }
    $endAll = 0.0; foreach ($sg in @($segments)) { $endAll = [Math]::Max($endAll, [double]$sg.Out + [double]$sg.Len) }
    $fit = { param([string]$text, [double]$size, [double]$room, [double]$wide = 0.42) $need = $text.Length * $size * $wide * $k; if ($need -gt $room) { "\fscx$([int][Math]::Max(55, [Math]::Floor(100 * $room / $need)))" } else { '' } }
    $all = & $tm 0 $endAll
    # the tile: the song's real cover when it was found on the player, else a square of the accent with a drawn note
    $tx0 = $x0 + $pad; $ty0 = $y0 + $pad
    if ($art) {
        $e = & $f 3; [void]$ev.Add("Dialogue: 4,$all,BarShape,,0,0,0,,{\an7\pos($($tx0 - $e),$($ty0 - $e))\1c$(& $c1 $cAccent)\p1}$(Get-RoundRectPath ($tile + 2 * $e) ($tile + 2 * $e) (& $f 20)){\p0}")
    } else {
        [void]$ev.Add("Dialogue: 4,$all,BarShape,,0,0,0,,{\an7\pos($tx0,$ty0)\1c$(& $c1 $cAccent)\1a&H28&\p1}$(Get-RoundRectPath $tile $tile (& $f 18)){\p0}")
        $nx = $x0 + $pad + (& $f 21); $ny = $y0 + $pad + (& $f 15)
        # a music note, drawn: two heads, two stems and the beam
        $note = "m 14 40 b 14 32 30 32 30 40 b 30 48 14 48 14 40 m 40 34 b 40 26 56 26 56 34 b 56 42 40 42 40 34 m 25 40 l 30 40 30 8 25 8 m 51 34 l 56 34 56 2 51 2 m 25 8 l 56 2 56 12 25 18"
        [void]$ev.Add("Dialogue: 5,$all,BarShape,,0,0,0,,{\an7\pos($($nx - (& $f 12)),$($ny - (& $f 4)))\fscx$([int](100 * $k))\fscy$([int](100 * $k))\1c$(& $c1 $cInk)\p1}$note{\p0}")
    }
    $tx = $x0 + $pad + $tile + (& $f 24); $room = $box.W - ($tx - $x0) - $pad
    $shownTitle = if ($look.Caps) { $title.ToUpper() } else { $title }
    [void]$ev.Add("Dialogue: 5,$all,BarTitle,,0,0,0,,{\an7\pos($tx,$($y0 + $pad - (& $f 8)))$(& $fit $shownTitle 50 $room $look.Wide)}$(ConvertTo-AssText $shownTitle)")
    $by = @($artist, $album | Where-Object { $_ }) -join " $([char]0xB7) "
    if ($by) { [void]$ev.Add("Dialogue: 5,$all,BarArtist,,0,0,0,,{\an7\pos($tx,$($y0 + $pad + (& $f 46)))\1a&H1E&$(& $fit $by 38 $room)}$(ConvertTo-AssText $by)") }
    # the progress line and the clock
    $py = $y0 + $pad + $tile + (& $f 20); $px0 = $x0 + $pad + (& $f 34); $px1 = $x0 + $box.W - $pad - (& $f 92); $pl = $px1 - $px0; $th = [Math]::Max(4, (& $f 6))
    $shown = 0
    if ($hasClock) {
        [void]$ev.Add("Dialogue: 4,$all,BarShape,,0,0,0,,{\an7\pos($px0,$py)\1c$(& $c1 $cPaper)\1a&HB4&\p1}$(Get-RoundRectPath $pl $th ([int]($th / 2))){\p0}")
        foreach ($sg in @($segments)) {
            $so = [double]$sg.Out; $ss = [double]$sg.Src; $se = $ss + [double]$sg.Len
            foreach ($sp in $spans) {
                $a = [Math]::Max($ss, [double]$sp.A); $b = [Math]::Min($se, [double]$sp.B); if ($b - $a -lt 0.04 -or $null -eq $sp.PosA) { continue }
                $oa = $so + $a - $ss; $ob = $so + $b - $ss; $t = & $tm $oa $ob; $shown++
                $pa = [double]$sp.PosA; $pb = [double]$sp.PosB; if ($sp.Playing -and $sp.B - $sp.A -gt 0) { $pa = $sp.PosA + ($sp.PosB - $sp.PosA) * ($a - $sp.A) / ($sp.B - $sp.A); $pb = $sp.PosA + ($sp.PosB - $sp.PosA) * ($b - $sp.A) / ($sp.B - $sp.A) }
                # play or pause mark, left of the line
                $ix = $x0 + $pad; $iy = $py - (& $f 9); $is = & $f 24
                if ($sp.Playing) { [void]$ev.Add("Dialogue: 5,$t,BarShape,,0,0,0,,{\an7\pos($ix,$iy)\1c$(& $c1 $cPaper)\1a&H20&\p1}m 0 0 l $([int]($is * 0.85)) $([int]($is / 2)) 0 $is{\p0}") }
                else { $bw = [int]($is * 0.3); [void]$ev.Add("Dialogue: 5,$t,BarShape,,0,0,0,,{\an7\pos($ix,$iy)\1c$(& $c1 $cPaper)\1a&H20&\p1}m 0 0 l $bw 0 $bw $is 0 $is m $([int]($is * 0.55)) 0 l $([int]($is * 0.55) + $bw) 0 $([int]($is * 0.55) + $bw) $is $([int]($is * 0.55)) $is{\p0}") }
                if ($total) {
                    $xa = $px0 + [int][Math]::Round($pl * [Math]::Min(1.0, $pa / $total)); $xb = $px0 + [int][Math]::Round($pl * [Math]::Min(1.0, $pb / $total))
                    $clipA = "\clip($px0,$($py - 2),$([Math]::Max($px0 + 1, $xa)),$($py + $th + 2))"; $grow = if ($xb -ne $xa) { "\t(\clip($px0,$($py - 2),$([Math]::Max($px0 + 1, $xb)),$($py + $th + 2)))" } else { '' }
                    [void]$ev.Add("Dialogue: 5,$t,BarShape,,0,0,0,,{\an7\pos($px0,$py)$clipA$grow\1c$(& $c1 $cAccent)\p1}$(Get-RoundRectPath $pl $th ([int]($th / 2))){\p0}")
                    $kr = & $f 9; $ky = $py + [int]($th / 2) - $kr
                    [void]$ev.Add("Dialogue: 6,$t,BarShape,,0,0,0,,{\an7$(if ($xb -ne $xa) { "\move($($xa - $kr),$ky,$($xb - $kr),$ky)" } else { "\pos($($xa - $kr),$ky)" })\1c$(& $c1 $cPaper)\p1}$(Get-RoundRectPath ($kr * 2) ($kr * 2) $kr){\p0}")
                }
                # the clock: one line of text for each second of the song shown
                $cx = $x0 + $box.W - $pad; $cy = $py - (& $f 14)
                if (-not $sp.Playing -or $pb - $pa -lt 0.5) { [void]$ev.Add("Dialogue: 5,$t,BarClock,,0,0,0,,{\an9\pos($cx,$cy)}$(Format-SongClock $pa)") }
                else {
                    $at = $oa
                    while ($at -lt $ob - 0.01) { $pos = $pa + ($at - $oa); $nextAt = [Math]::Min($ob, $at + ([Math]::Floor($pos) + 1 - $pos)); if ($nextAt - $at -lt 0.02) { $nextAt = [Math]::Min($ob, $at + 1) }
                        [void]$ev.Add("Dialogue: 5,$(& $tm $at $nextAt),BarClock,,0,0,0,,{\an9\pos($cx,$cy)}$(Format-SongClock ($pos + 0.001))"); $at = $nextAt }
                }
            }
        }
    }
    # the lyric rows: only while the song plays, only lines read off the screen, and never while a spoken caption is up
    $lyricShown = 0; $tallSpans = New-Object Collections.ArrayList
    $qs = @($quiet | Where-Object { $_ -and $_[1] -gt $_[0] } | Sort-Object { [double]$_[0] })
    $free = { param([double]$a, [double]$b)      # the parts of a..b with no caption up, each at least a quarter of a second
        $out = @(); $at = $a
        foreach ($q in $qs) { $qa = [double]$q[0] - 0.1; $qb = [double]$q[1] + 0.1; if ($qb -le $at -or $qa -ge $b) { continue }; if ($qa - $at -ge 0.25) { $out += , @($at, $qa) }; $at = [Math]::Max($at, $qb) }
        if ($b - $at -ge 0.25) { $out += , @($at, $b) }
        return $out }
    if ($lines.Count) {
        $ly = if ($above) { $paneTY + (& $f 14) } else { $py + (& $f 22) }; $ly2 = $ly + (& $f 58); $lroom = $box.W - 2 * $pad
        foreach ($sg in @($segments)) {
            $so = [double]$sg.Out; $ss = [double]$sg.Src; $se = $ss + [double]$sg.Len
            foreach ($ln in $lines) {
                foreach ($sp in @($spans | Where-Object { $_.Playing })) {
                    $a = [Math]::Max([Math]::Max($ss, [double]$sp.A), [double]$ln.s); $b = [Math]::Min([Math]::Min($se, [double]$sp.B), [double]$ln.e); if ($b - $a -lt 0.25) { continue }
                    foreach ($piece in @(& $free ($so + $a - $ss) ($so + $b - $ss))) {
                        $t = & $tm $piece[0] $piece[1]; $lyricShown++; [void]$tallSpans.Add(@([double]$piece[0], [double]$piece[1]))
                        $fade = if ($a -le [double]$ln.s + 0.01 -and $a -gt $ss + 0.05 -and [Math]::Abs($piece[0] - ($so + $a - $ss)) -lt 0.01) { '\fad(140,0)' } else { '' }      # a line already up when the clip opens is there on the first frame
                        [void]$ev.Add("Dialogue: 5,$t,BarLyric,,0,0,0,,{\an7\pos($($x0 + $pad),$ly)$fade$(& $fit ([string]$ln.text) 44 $lroom)}$(ConvertTo-AssText ([string]$ln.text))")
                        if ([string]$ln.next) { [void]$ev.Add("Dialogue: 5,$t,BarNext,,0,0,0,,{\an7\pos($($x0 + $pad),$ly2)$fade$(& $fit ([string]$ln.next) 34 $lroom)}$(ConvertTo-AssText ([string]$ln.next))") }
                    }
                }
            }
        }
    }
    # The pane: glass in the brand's ink with a hairline of its paper. It is as tall as the title, artist and progress
    # line need, and opens for the two lyric rows only while a lyric line is showing (stretches under 3 seconds apart are joined).
    $tall = @()
    foreach ($sp in @($tallSpans | Sort-Object { $_[0] })) { if ($tall.Count -and $sp[0] - $tall[-1][1] -lt 3.0) { $tall[-1][1] = [Math]::Max($tall[-1][1], $sp[1]) } else { $tall += , @([double]$sp[0], [double]$sp[1]) } }
    $pane = { param([double]$a, [double]$b, [int]$y, [int]$h) if ($b - $a -gt 0.01) { [void]$ev.Add("Dialogue: 3,$(& $tm $a $b),BarShape,,0,0,0,,{\an7\pos($x0,$y)\1c$(& $c1 $cInk)\1a&H74&\bord$(& $f 2)\3c$(& $c1 $cPaper)\3a&HC8&\blur1\p1}$(Get-RoundRectPath $box.W $h (& $f 30)){\p0}") } }
    $at = 0.0; foreach ($sp in $tall) { & $pane $at $sp[0] $y0 $compactH; & $pane $sp[0] $sp[1] $paneTY $box.H; $at = $sp[1] }; & $pane $at $endAll $y0 $compactH
    $said = "the song card `"$title`"$(if ($artist) { " by $artist" }) is on for the whole clip, in the brand's colours and lettering"
    $said += $(if ($art) { ', with the song''s real cover, cut from the player on screen' } else { ', with a drawn note for a cover (no cover picture was found on the player)' })
    $said += $(if (-not $hasClock) { ', with no progress line (no player clock was read)' } elseif (-not $total) { ', with the song''s clock but no progress line (the song''s length was not read)' } else { ', with a progress line on the song''s own clock' })
    $said += $(if ($lyricShown) { "; $($lines.Count) lyric line(s) read off the screen are shown while it plays" } else { "; no lyric line is shown ($(if ([string]$lyrics.note) { [string]$lyrics.note } else { 'none were read' }))" })
    $evOut = @($ev); $gone = @(Get-CardHidden $cardGone $hideUntil)
    if ($gone.Count) {      # caption stretches (and the wait for the headline, as the first stretch): one pass for all (Get-CardHidden)
        $evOut = @(Hide-SongBarSpans $evOut $gone)
        $said += "; it gives way while a spoken caption is up, which stands in the same place ($($gone.Count) stretch(es) in all)"
    } elseif ($hideUntil -gt 0.05) { $evOut = @(Hide-SongBarEvents $evOut $hideUntil) }
    return [pscustomobject]@{ Styles = $styles; Events = $evOut; HideUntil = $hideUntil; CardGone = @($gone); Box = $box; Said = $said; LyricEvents = $lyricShown; CompactH = $compactH; TallSpans = @($tall)
                              PaneC = [pscustomobject]@{ Y = $y0; H = $compactH }; PaneT = [pscustomobject]@{ Y = $paneTY; H = $box.H }; TitleY = $y0; ArtRel = $art; TileX = $tx0; TileY = $ty0; TileSize = $tile; Look = $look }
}

# ---------- one person: one clip, one place for its words (round 4) ----------
# A one-person clip (OwnBand, one person, the picture following the face) is decided ONCE, before the render, as UNDER (the
# words under his chin: the round 2 look) or OVER (every word in one fixed slot at the top of the frame, over his hair).
# Words never change place inside a clip. These functions are pure (no ffmpeg, no files): lines and numbers in, numbers out.
# Lines carry Start and End (seconds of the found clip) and Text. Pixels are of a 1920 frame; $k is the frame's height over 1920.
$script:SlimCapPx = 38.0          # the slim song line's capital letters are about this tall in a 1920 frame (36 to 40), measured on a render
$script:SlimCapRatio = 0.485      # a capital's height over the ASS font size of the slim line; measured on a render (round 3's 0.53 made 33 px capitals)
$script:SlimRowH = 0.85           # from the top of the slim line's box to the foot of its ink and edge: 0.85 of its ASS font size (measured on clip 05: ink 25 to 62 px under y at size 78, plus the 4 px edge, so a row of 38 px capitals reaches 66 px)
$script:SlimGap = 14.0            # px between the headline's band and the slim line
$script:CapBoxFirst = 0.75        # a caption row's box (letters, a descender and the edge) is this much of the font size above the foot of its line, measured on a render of clip 04 (ink 101 px up at font size 140)
$script:CapRowPitch = 1.00        # one more row adds this much of the font size
$script:OverSlotTop = 250.0       # the top of the slot: nothing above it (the platform's own bar)
$script:OverSlotMaxB = 480.0      # the caption bottom edge B is never lower than this
$script:OverFaceTopAim = 510.0    # px: the top of his face box is aimed here while captions are up: B at its highest (480) plus 30 px
$script:OverHeadGap = 30.0        # px between the headline band's foot and the top of his face box
$script:OverHeadMaxH = 320.0      # px: the headline's band in the slot is never taller than this: two lines at the brand's own largest size (138 px, set 1.04 apart) and its rule, 304 px, rounded up. A taller band sets the headline at its foot, low over his forehead, where the check's face finder (which reaches higher than the tracker) found it on 5 to 7 percent of his face (round 4, clip 01 at 1.5 s)
# What the slim song line reserves under the headline's band: its gap and the row it really takes at font size $fs (px of the frame).
function Get-SlimRoom([double]$fs, [double]$k = 1.0) { return [double]($script:SlimGap * $k + $script:SlimRowH * $fs) }
# The ASS font size of the slim line for capitals of $script:SlimCapPx in a frame $k times a 1920 one.
function Get-SlimFontSize([double]$k = 1.0) { return [int][Math]::Round([double]$script:SlimCapPx * $k / [double]$script:SlimCapRatio) }
# How wide a text is, in px, set in $font at ASS font size $fs (the ASS size is the whole line height, ascent and descent). The
# font is asked through System.Drawing; when it cannot be asked, a width per letter that holds for a condensed brand face.
$script:CapMeter = @{}
function Get-CaptionTextWidth([string]$font, [double]$fs, [string]$text) {
    if (-not (Test-ClipDrawingRoute)) { return (Get-CaptionTextWidthRaw $font $fs $text) }      # PowerShell 7 and a Mac: the font file itself (Text.ps1)
    if (-not $text) { return 0.0 }
    try {
        if (-not $script:CapMeter.ContainsKey($font)) {
            Add-Type -AssemblyName System.Drawing
            $fam = New-Object Drawing.FontFamily($font); $st = [Drawing.FontStyle]::Regular; if (-not $fam.IsStyleAvailable($st)) { $st = [Drawing.FontStyle]::Bold }
            $line = ($fam.GetCellAscent($st) + $fam.GetCellDescent($st)) / [double]$fam.GetEmHeight($st)
            $bmp = New-Object Drawing.Bitmap 1, 1; $g = [Drawing.Graphics]::FromImage($bmp); $g.PageUnit = [Drawing.GraphicsUnit]::Pixel
            $script:CapMeter[$font] = @{ Fam = $fam; Style = $st; Line = $line; G = $g; Fonts = @{} }
        }
        $m = $script:CapMeter[$font]; $em = [Math]::Round($fs / $m.Line, 1); $key = [string]$em
        if (-not $m.Fonts.ContainsKey($key)) { $m.Fonts[$key] = New-Object Drawing.Font($m.Fam, [single]$em, $m.Style, [Drawing.GraphicsUnit]::Pixel) }
        return [double]$m.G.MeasureString($text, $m.Fonts[$key], [Drawing.PointF]::Empty, [Drawing.StringFormat]::GenericTypographic).Width
    } catch { Add-SilentError $_; return [double]($text.Length * $fs * 0.42) }
}
# How many rows a caption line really takes when New-AssFile writes it: the words laid out one after another in the room between
# the side margins, a new row when the next word does not fit (a word wider than a row is broken). This is the count the fit tests
# use. (Round 3 counted rows as the text's length over Get-CaptionLineChars, which assumes a heavy wide face about 0.95 of the
# capitals' height per letter: the brand's own Anton is about half that, so a line of 12 to 20 letters took one row but was counted
# as two, and clip 04's 23 of 28 lines read as "on the chest" though they stood where round 2 put them.)
function Get-CaptionRows([string]$text, [string]$font, [double]$fs, [double]$room) {
    $words = @(([string]$text).Trim() -split '\s+' | Where-Object { $_ }); if (-not $words.Count) { return 1 }
    $space = Get-CaptionTextWidth $font $fs 'a a'; $space = $space - 2.0 * (Get-CaptionTextWidth $font $fs 'a')
    $rows = 1; $used = 0.0
    foreach ($wd in $words) {
        $u = Get-CaptionTextWidth $font $fs $wd
        if ($u -gt $room) { if ($used -gt 0) { $rows++ }; $n = [int][Math]::Floor($u / $room); $rows += $n; $used = $u - $n * $room; continue }
        if ($used -le 0) { $used = $u } elseif ($used + $space + $u -le $room) { $used += $space + $u } else { $rows++; $used = $u }
    }
    return [int]$rows
}
# The box of a caption of $rows rows standing on a line at its foot: from its ink's top (with the edge) to that line, in px.
function Get-CaptionBoxH([int]$rows, [double]$fs) { return [double]($fs * ($script:CapBoxFirst + $script:CapRowPitch * ([Math]::Max(1, $rows) - 1))) }
# Items that need room (a caption line, the headline, the card): each Name, From, To (seconds of the found clip), BoxH, Stand (the
# line the item's foot stands on, px down the frame). An item has NO ROOM when, at any step in its seconds (less and plus 0.2 s),
# the chin as seen plus 12 px is under the top of its box when it stands on Stand (that is, the chin is down in it). $chin: one
# per step of $step seconds. Returns the items with NoRoom (and the lowest chin, Chin).
function Get-OneNoRoom($items, [double[]]$chin, [double]$step, [double]$k = 1.0) {
    $out = @(); $n = $chin.Length
    foreach ($it in @($items | Where-Object { $_ })) {
        $j0 = [int][Math]::Max(0, [Math]::Floor(([double]$it.From - 0.2) / $step)); $j1 = [int][Math]::Min($n - 1, [Math]::Ceiling(([double]$it.To + 0.2) / $step)); if ($j1 -lt $j0) { $j0 = [Math]::Max(0, $n - 1); $j1 = $j0 }
        $cm = -1e9; for ($j = $j0; $j -le $j1; $j++) { if ($chin[$j] -gt $cm) { $cm = $chin[$j] } }
        $top = [double]$it.Stand - [double]$it.BoxH
        $out += [pscustomobject]@{ Name = [string]$it.Name; Kind = [string]$it.Kind; From = [double]$it.From; To = [double]$it.To; BoxH = [double]$it.BoxH; Stand = [double]$it.Stand; Chin = $cm; NoRoom = [bool]($cm + 12.0 * $k -gt $top) }
    }
    return @($out)
}
# UNDER or OVER: with the setting 'below' always UNDER; with 'above' (the default) UNDER for 0 or 1 items with no room, else OVER.
# One exception: when the item with no room is the headline itself, the clip is OVER, because an UNDER clip's headline must keep
# capitals of 80 px or more (round 4, point 5), and with no room under the chin it cannot (SABLE-OPS's reading of the brief).
function Get-OneWordsKind([string]$setting, [int]$noRoom, [bool]$headNoRoom = $false) {
    if ($setting -eq 'below') { return 'under' }
    if ($noRoom -le 1 -and -not $headNoRoom) { return 'under' }
    return 'over'
}
# The one bottom edge B of the captions of an OVER clip: the least of 480 and, over the seconds captions are up, the eye line less
# 20 px; never so high that one row does not fit under 250 px (then B = 250 + one row, and Raised says so). $eye: the eye line per
# step. $spans: pairs of seconds the captions are up. Returns B, Raised, EyeLeast (the least eye line over those seconds).
function Get-OneSlotBottom([double[]]$eye, [double]$step, $spans, [double]$oneRow, [double]$k = 1.0) {
    $m = 1e9; $n = $eye.Length
    foreach ($sp in @($spans | Where-Object { $_ })) {
        $j0 = [int][Math]::Max(0, [Math]::Floor(([double]$sp[0] - 0.05) / $step)); $j1 = [int][Math]::Min($n - 1, [Math]::Ceiling(([double]$sp[1] + 0.05) / $step))
        for ($j = $j0; $j -le $j1; $j++) { if ($eye[$j] -lt $m) { $m = $eye[$j] } }
    }
    $b = $script:OverSlotMaxB * $k; if ($m -lt 1e8) { $b = [Math]::Min($b, $m - 20.0 * $k) }
    $raised = $false; $floor = $script:OverSlotTop * $k + $oneRow; if ($b -lt $floor) { $b = $floor; $raised = $true }
    return [pscustomobject]@{ B = [double]$b; Raised = $raised; EyeLeast = $(if ($m -lt 1e8) { $m } else { 0.0 }) }
}
# A caption's size in an OVER clip: its rows grow upward from B, and nothing may rise above 250 px. Returns the ASS font size to
# write (the same as $fs when the box fits, else the largest in steps of 5 percent down to 60 percent that does), the rows it then
# takes, and Fit ($false when even the smallest does not).
function Get-OneOverFit([string]$text, [string]$font, [double]$fs, [double]$room, [double]$b, [double]$k = 1.0) {
    $avail = $b - $script:OverSlotTop * $k
    for ($f = 1.0; $f -ge 0.595; $f -= 0.05) {
        $s = [int][Math]::Round($fs * $f); $rows = Get-CaptionRows $text $font $s $room
        if ((Get-CaptionBoxH $rows $s) -le $avail) { return [pscustomobject]@{ Fs = $s; Rows = $rows; Fit = $true; Scale = [Math]::Round($f, 2) } }
    }
    $s = [int][Math]::Round($fs * 0.6); return [pscustomobject]@{ Fs = $s; Rows = (Get-CaptionRows $text $font $s $room); Fit = $false; Scale = 0.6 }
}
# The aim of the top of his face box per step for an OVER clip: $capAim everywhere, and while the headline is up ($from to $to, eased
# in and out over 0.4 s so the crop is led there) at least $headAim, which holds the headline's band and the slim line over him.
function Get-OneAimSeries([int]$n, [double]$step, [double]$capAim, [double]$headAim, [double]$from, [double]$to) {
    $a = New-Object double[] $n
    for ($j = 0; $j -lt $n; $j++) { $t = $j * $step; $v = $capAim; if ($headAim -gt $capAim -and $t -ge $from - 0.4 -and $t -le $to + 0.4) { $u = 1.0; if ($t -lt $from) { $u = 1.0 - ($from - $t) / 0.4 } elseif ($t -gt $to) { $u = 1.0 - ($t - $to) / 0.4 }; $v = $capAim + ($headAim - $capAim) * [Math]::Max(0.0, [Math]::Min(1.0, $u)) }; $a[$j] = $v }
    return $a
}
# An UNDER clip's headline band when a slim song line rides as its last row: the band's foot is lifted by what the slim line reserves,
# so the whole block (band and slim line) ends at or above 1520 px. $top, $bottom: the band the layout gave (px down the frame).
function Get-UnderSlimBottom([double]$top, [double]$bottom, [double]$slimRoom, [double]$k = 1.0) {
    $limit = [Math]::Min($bottom, 1520.0 * $k)
    return [double][Math]::Max($top + 110.0 * $k, $limit - $slimRoom)
}
# The headline's band above his face: from 250 px down to the face box's top as seen (its least over $a to $b seconds) less 30 px,
# and less the slim song line's room ($slimRoom, px of the frame, with its gap) when that is to ride under the headline. Ok: it is at
# least 150 px tall (the least a cover is drawn in a band of its own for).
function Get-OneHeadlineBand([double[]]$faceTop, [double]$step, [double]$a, [double]$b, [double]$k = 1.0, [double]$slimRoom = 0.0) {
    $m = 1e9; for ($j = 0; $j -lt $faceTop.Length; $j++) { $t = $j * $step; if ($t -ge $a - 0.2 -and $t -le $b + 0.2 -and $faceTop[$j] -lt $m) { $m = $faceTop[$j] } }
    if ($m -gt 1e8) { return [pscustomobject]@{ Top = 0; Bottom = 0; Ok = $false; FaceTop = 0.0 } }
    $top = $script:OverSlotTop * $k; $bottom = [Math]::Min($m - $script:OverHeadGap * $k - $slimRoom, $top + $script:OverHeadMaxH * $k)
    return [pscustomobject]@{ Top = [int][Math]::Round($top); Bottom = [int][Math]::Round($bottom); Ok = ($bottom + $slimRoom - $top -ge 150.0 * $k); FaceTop = $m }
}
# When the full song card is first on screen for good, in seconds of the version ($bar from New-SongBar: HideUntil, the wait for
# the headline, and CardGone, the stretches it steps aside for), or $null when it never is within $length seconds.
function Get-CardFirstShown($bar, [double]$length) {
    if (-not $bar) { return $null }
    $gone = @(); if ($bar.PSObject.Properties['CardGone']) { $gone = @($bar.CardGone | Where-Object { $_ } | ForEach-Object { , @([double]$_[0], [double]$_[1]) }) }
    if ($bar.PSObject.Properties['HideUntil'] -and [double]$bar.HideUntil -gt 0.05) { $gone += , @(0.0, [double]$bar.HideUntil) }
    $t = 0.0; for ($pass = 0; $pass -le $gone.Count; $pass++) { $moved = $false; foreach ($g in $gone) { if ([double]$g[0] -le $t + 0.02 -and [double]$g[1] -gt $t) { $t = [double]$g[1]; $moved = $true } }; if (-not $moved) { break } }
    if ($t -ge $length - 0.3) { return $null }
    return $t
}
# Whether a slim song line is needed: there is a song to name, and the full card is not on screen for good by $by seconds ($firstShown $null: never).
function Test-SlimSongLine([string]$text, $firstShown, [double]$by = 3.5) { return [bool]($text -and ($null -eq $firstShown -or [double]$firstShown -gt $by)) }
# The slim one-row song line that rides as the last row of the headline: TITLE, a space, the middle dot, a space, the artist.
function Get-SlimSongText([string]$title, [string]$artist) {
    $t = $title.Trim().ToUpper(); $a = $artist.Trim()
    if (-not $t) { return '' }; if (-not $a) { return $t }
    return $t + ' ' + [char]0x00B7 + ' ' + $a
}

# ---------- music under his talk: an option of ONE clip, OFF unless turned on (round 3: W-0482 and W-0535) ----------
# Kept in the clip's record, `record.options.musicUnderTalk` = { mode: 'song' | 'library', file, when, by }. Absent means off: the default, and
# what every clip is until he turns it on and hears it. 'song': the reacted song itself under his talk with no song, with a heavy high pass
# (Get-ClipMixGraph in Common.ps1). 'library': a plain file name from the app's own sounds folder (tools\sounds); nothing is fetched, and the app
# knows no other library folder of his, so a path outside the sounds folder is refused. The Settings page is not changed in this round.
function Get-ClipMusicUnderTalk($entry) {
    if (-not $entry -or -not $entry.PSObject.Properties['record'] -or -not $entry.record) { return $null }
    $r = $entry.record; if (-not $r.PSObject.Properties['options'] -or -not $r.options) { return $null }
    if (-not $r.options.PSObject.Properties['musicUnderTalk'] -or -not $r.options.musicUnderTalk) { return $null }
    $m = $r.options.musicUnderTalk; $mode = [string]$m.mode; if ($mode -ne 'song' -and $mode -ne 'library') { return $null }
    return [pscustomobject]@{ Mode = $mode; File = [string]$m.file }
}
function Set-ClipMusicUnderTalk([string]$MetaFile, [string]$ClipBase, [string]$Mode, [string]$File = '', [string]$By = 'you') {
    if ($Mode -notin 'off', 'song', 'library') { throw "Music under talk is 'song', 'library' or 'off', not ""$Mode""." }
    if ($Mode -eq 'library') {
        if (-not $File -or $File -ne [IO.Path]::GetFileName($File)) { throw 'Name one sound from the app''s sounds folder (a file name, not a path).' }
        $soundsHere = $(if (Get-Command Get-ClipSoundsDir -ErrorAction SilentlyContinue) { Get-ClipSoundsDir } else { Join-Path $script:ToolsDir 'sounds' })      # CLIP_SOUNDS_DIR (Jobs.ps1) or tools\sounds, as the maker looks for it
        if (-not (Test-Path -LiteralPath (Join-Path $soundsHere $File))) { throw "There is no sound called ""$File"" in the app's sounds folder." }
    }
    if (-not (Get-Command Edit-ClipRecord -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Clip-Record.ps1') }
    $change = { param($rc, $en)
        if (-not $rc.PSObject.Properties['options'] -or -not $rc.options) { $rc | Add-Member -NotePropertyName options -NotePropertyValue ([pscustomobject]@{}) -Force }
        if ($Mode -eq 'off') { $rc.options.PSObject.Properties.Remove('musicUnderTalk') }
        else { $rc.options | Add-Member -NotePropertyName musicUnderTalk -NotePropertyValue ([pscustomobject]@{ mode = $Mode; file = $(if ($Mode -eq 'library') { $File } else { $null }); when = (Get-ClipRecordNow); by = $By }) -Force }
    }
    [void](Edit-ClipRecord $MetaFile $ClipBase $change)
}
