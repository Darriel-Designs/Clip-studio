# Open in DaVinci Resolve: a clip handed over as a timeline that can be re-cut, not as a flat file.
#
# What is written: one timeline file (FCPXML 1.9, a format Resolve's own import reads) beside the clip,
# "<clip>.fcpxml". In it every piece the clip is made of is its own timeline clip ON THE RECORDING, with its true
# in and out, so there is footage either side of every cut to pull. The finished clip, when there is one, lies on a
# second track above them as the reference.
#
# What goes across:   the pieces, in order, picture and sound together, on whole frames of the recording; a note on
#                     each piece (what it is, why it is there, why the stretch before it was cut); the finished clip
#                     on track 2 as a picture-only reference; a tall 1080 x 1920 timeline at the recording's own rate.
# What does NOT:      everything the clip maker draws or does to the sound. Captions, the music player bar, the
#                     headline, the close-ups of the faces and their zooms, the socials tag, an ending, brightening,
#                     added sounds, the short fades at each cut and the levelling to -14 LUFS. On the pieces the
#                     recording shows as it was recorded, whole, until it is framed again in Resolve.
#
# Resolve is never started, closed or changed by this file. When Resolve is open, "Open in Resolve" asks it to add
# the timeline to the project that is open (helpers\resolve_import.py, run by the Python that comes with Resolve).
# When it is not open, or does not answer, the file is shown and the way to bring it in by hand is said.
# Nothing here goes anywhere but this PC.
# Dot-source after Common.ps1. ASCII-only source.

$script:ResolveDir = 'C:\Program Files\Blackmagic Design\DaVinci Resolve'
$script:ResolveApiDir = Join-Path $(if ($env:PROGRAMDATA) { $env:PROGRAMDATA } else { 'C:\ProgramData' }) 'Blackmagic Design\DaVinci Resolve\Support\Developer\Scripting'
$script:ResolveHelper = Join-Path $PSScriptRoot 'helpers\resolve_import.py'
$script:ResolveByHand = 'In DaVinci Resolve: open a project, then File > Import > Timeline..., and choose this file. If Resolve asks where the footage is, point it at the folder of the recording.'
$script:ResolveNotAcross = 'Not carried over: captions, the player bar, the headline, the close-ups of the faces, zooms, the socials tag, an ending, added sounds, the fades at each cut and the levelling of the sound. The pieces show the recording as it was recorded.'

# What this PC has: Installed, Exe, Api (the scripting files are there), Python (the one that comes with Resolve, or
# ''), Running, Edition ('Studio', 'the free one' or 'not known': it is read from the open window's title, so it is
# only known while Resolve is open) and Title.
function Get-ResolveInfo {
    $exe = Join-Path $script:ResolveDir 'Resolve.exe'; $py = Join-Path $script:ResolveDir 'ResolvePython\ResolvePython.exe'
    $o = [pscustomobject]@{ Installed = (Test-Path -LiteralPath $exe); Exe = $exe; Api = (Test-Path -LiteralPath (Join-Path $script:ResolveApiDir 'Modules\DaVinciResolveScript.py')); Python = $(if (Test-Path -LiteralPath $py) { $py } else { '' }); Running = $false; Edition = 'not known'; Title = '' }
    try {
        $p = @(Get-Process -Name 'Resolve' -ErrorAction SilentlyContinue) | Select-Object -First 1
        if ($p) { $o.Running = $true; $o.Title = [string]$p.MainWindowTitle; if ($o.Title -match 'Resolve Studio') { $o.Edition = 'Studio' } elseif ($o.Title -match 'DaVinci Resolve') { $o.Edition = 'the free one' } }
    } catch { Add-SilentError $_ }
    return $o
}

# ---------- whole frames ----------
# A second as a whole frame of footage that runs at $num / $den frames a second (the nearest one).
function ConvertTo-TimelineFrame([double]$seconds, [int]$num, [int]$den) { return [long][Math]::Floor($seconds * $num / $den + 0.5) }
# A number of frames as the timeline file writes time: a fraction of a second, such as 1001/30000s.
function Format-TimelineTime([long]$frames, [int]$num, [int]$den) {
    $a = [long]$frames * $den; $b = [long]$num; if ($a -eq 0) { return '0s' }
    $x = [Math]::Abs($a); $y = $b; while ($y -ne 0) { $t = $x % $y; $x = $y; $y = $t }
    $a = [long]($a / $x); $b = [long]($b / $x); if ($b -eq 1) { return "$($a)s" }; return "$a/$($b)s"
}
# file:///D:/Videos/a%20file.mkv : the drive's colon and the slashes kept, everything else that needs it escaped.
function ConvertTo-FileUrl([string]$path) {
    $parts = @(([string]$path -replace '\\', '/') -split '/' | ForEach-Object { if ($_ -match '^[A-Za-z]:$') { $_ } else { [Uri]::EscapeDataString($_) } })
    return 'file:///' + ($parts -join '/')
}
function ConvertFrom-FileUrl([string]$url) { return ([Uri]::UnescapeDataString(([string]$url -replace '^file:///', '')) -replace '/', '\') }

# What a video file is, read from the file itself (never assumed): RateNum, RateDen, Width, Height, Seconds, Sound
# (how many sound tracks), Channels, SampleRate. $null when it could not be read.
function Get-TimelineMedia([string]$file) {
    $ff = Get-ClipFfmpeg; if (-not $ff -or -not (Test-Path -LiteralPath $file)) { return $null }
    $probe = Join-Path (Split-Path $ff) 'ffprobe.exe'; if (-not (Test-Path -LiteralPath $probe)) { return $null }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    try {
        $j = (& $probe -v error -show_entries 'stream=codec_type,r_frame_rate,width,height,sample_rate,channels:format=duration' -of json $file | Out-String | ConvertFrom-Json)
        $v = @($j.streams) | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1; $a = @(@($j.streams) | Where-Object { $_.codec_type -eq 'audio' })
        if (-not $v -or [string]$v.r_frame_rate -notmatch '^(\d+)/(\d+)$' -or [int]$Matches[2] -le 0 -or [int]$Matches[1] -le 0) { return $null }
        return [pscustomobject]@{ RateNum = [int]$Matches[1]; RateDen = [int]$Matches[2]; Width = [int]$v.width; Height = [int]$v.height; Seconds = [double]::Parse([string]$j.format.duration, $inv)
            Sound = $a.Count; Channels = $(if ($a.Count) { [int]$a[0].channels } else { 0 }); SampleRate = $(if ($a.Count) { [int]$a[0].sample_rate } else { 48000 }) }
    } catch { Add-SilentError $_; return $null }
}

# The recording a clips folder belongs to: the file of that name beside the Highlights folder. $null when it is gone.
function Find-ClipRecording([string]$clipsDir, [string]$recBase) {
    if (-not $clipsDir -or -not $recBase) { return $null }
    $recDir = $null; try { $recDir = Split-Path (Split-Path $clipsDir -Parent) -Parent } catch { return $null }
    if (-not $recDir -or -not (Test-Path -LiteralPath $recDir)) { return $null }
    foreach ($ext in '.mkv', '.mp4', '.mov', '.flv', '.ts', '.m4v') { $p = Join-Path $recDir ($recBase + $ext); if (Test-Path -LiteralPath $p) { return $p } }
    return $null
}

# The pieces a clip is made of, in the order they play, in seconds of the FOUND clip: A, B, What, Why, CutBefore.
#   a finished version   what its map says it shows (the opening tease first when it has one, then the part shown
#                        with every cut stretch left out)
#   a found clip         the pieces of its moment; with no moment, the whole clip as one piece
# $recStart: the second of the recording the found clip starts at ($null when not known: the moment cannot be placed).
function Get-TimelinePieces($meta, [string]$layout, $recStart, [double]$foundLength) {
    $out = @(); $map = $null; if ($meta -and $layout -and $meta.PSObject.Properties["map_$layout"]) { $map = $meta."map_$layout" }
    $mom = $null; if ($meta -and $meta.PSObject.Properties['moment'] -and $meta.moment -and $null -ne $recStart) { $mom = $meta.moment }
    $mp = @(); $mc = @()
    if ($mom) {
        $mp = @($mom.pieces | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.start } | Sort-Object { [double]$_.start })
        $mc = @($mom.cuts | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.start } | Sort-Object { [double]$_.start })
    }
    if ($map) {
        $T0 = [double]$map.T0
        if ($T0 -gt 0.01 -and $map.PSObject.Properties['open'] -and $null -ne $map.open) { $out += [pscustomobject]@{ A = [double]$map.open; B = [double]$map.open + $T0; What = 'the opening'; Why = 'the few seconds this version opens on, shown again later where they happened'; CutBefore = '' } }
        $at = [double]$map.s0
        foreach ($c in @($map.cuts | ForEach-Object { $_ } | Where-Object { $_ } | Sort-Object { [double]$_.from })) {
            if ([double]$c.from - $at -gt 0.01) { $out += [pscustomobject]@{ A = $at; B = [double]$c.from; What = ''; Why = ''; CutBefore = '' } }
            $at = [Math]::Max($at, [double]$c.to)
        }
        if ([double]$map.e - $at -gt 0.01) { $out += [pscustomobject]@{ A = $at; B = [double]$map.e; What = ''; Why = ''; CutBefore = '' } }
    } elseif ($mp) {
        foreach ($p in $mp) { $a = [Math]::Max(0.0, [double]$p.start - [double]$recStart); $b = [double]$p.end - [double]$recStart; if ($foundLength -gt 0) { $b = [Math]::Min($foundLength, $b) }; if ($b - $a -gt 0.01) { $out += [pscustomobject]@{ A = $a; B = $b; What = [string]$p.what; Why = [string]$p.why; CutBefore = '' } } }
    } elseif ($foundLength -gt 0) { $out += [pscustomobject]@{ A = 0.0; B = $foundLength; What = 'the whole found clip'; Why = 'nothing was cut out of it'; CutBefore = '' } }
    # what each piece is, and why the stretch before it went, from the moment (when there is one)
    for ($i = 0; $i -lt $out.Count; $i++) {
        $o = $out[$i]; if ($o.What -eq 'the opening') { continue }
        if ($mom) {
            $mid = [double]$recStart + ($o.A + $o.B) / 2
            if (-not $o.What) { $p = $mp | Where-Object { $mid -ge [double]$_.start - 0.05 -and $mid -le [double]$_.end + 0.05 } | Select-Object -First 1; if ($p) { $o.What = [string]$p.what; $o.Why = [string]$p.why } }
            $c = $mc | Where-Object { [Math]::Abs(([double]$_.end - [double]$recStart) - $o.A) -lt 0.2 } | Select-Object -First 1
            if ($c) { $saidC = ''; if ([string]$c.words) { $saidC = ': "' + [string]$c.words + '"' }; $o.CutBefore = [string]$c.why + ' (' + [Math]::Round([double]$c.end - [double]$c.start, 1) + ' s left out' + $saidC + ')' }
        }
        if (-not $o.What) { $o.What = 'a piece of the clip' }
        if (-not $o.CutBefore -and $i -gt 0 -and $out[$i - 1].What -ne 'the opening' -and $o.A - $out[$i - 1].B -gt 0.05) { $o.CutBefore = "a stretch of $([Math]::Round($o.A - $out[$i - 1].B, 1)) s was cut out" }
    }
    return @($out)
}

function ConvertTo-XmlText([string]$s) { return [Security.SecurityElement]::Escape((([string]$s) -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', ' ')) }

# Writes the timeline file for one clip, beside it. $File: a finished clip (Formatted\<clip> <layout> <shape>.mp4) or
# a found clip (<recording> highlight NN at H-MM-SS.mp4). Returns
#   Ok, Path, Why (when it could not be written), Clips (each piece as written: N, Name, In, Out, Place in whole
#   frames of the footage, Seconds, What, CutBefore), Footage (the file the pieces point at), OnRecording (false when
#   the recording is gone and the pieces point at the found clip), Reference (the finished clip, or ''), RateNum,
#   RateDen, Frames (the timeline's length), Said (plain words: what was written and what does not go across).
function New-ResolveTimeline([string]$File, [string]$OutPath = '') {
    $res = [pscustomobject]@{ Ok = $false; Path = ''; Why = ''; Clips = @(); Footage = ''; OnRecording = $false; Reference = ''; RateNum = 0; RateDen = 0; Frames = 0; Said = ''; Name = '' }
    if (-not $File -or -not (Test-Path -LiteralPath $File)) { $res.Why = 'the clip was not found'; return $res }
    $fi = Get-Item -LiteralPath $File; $layout = ''; $found = $null; $clipsDir = ''
    $nm = [regex]::Match($fi.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$')
    if ($nm.Success -and $fi.DirectoryName -match '\\Formatted$') {
        $layout = $nm.Groups['layout'].Value; $base = $nm.Groups['base'].Value; $clipsDir = Split-Path $fi.DirectoryName -Parent
        $fp = Join-Path $clipsDir ($base + '.mp4'); if (Test-Path -LiteralPath $fp) { $found = Get-Item -LiteralPath $fp }
    } else { $base = $fi.BaseName; $clipsDir = $fi.DirectoryName; $found = $fi }
    $meta = $null; $mf = Join-Path $clipsDir 'clips.json'
    if (Test-Path -LiteralPath $mf) { try { $meta = @((Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $base } | Select-Object -First 1 } catch { Add-SilentError $_ } }
    $recStart = $null
    if ($meta -and $meta.PSObject.Properties['recStart'] -and $null -ne $meta.recStart) { $recStart = [double]$meta.recStart } elseif ($base -match ' at (\d+)-(\d\d)-(\d\d)$') { $recStart = [double]([int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3]) }
    $recBase = ''; if ($base -match '^(?<rec>.+) highlight \d+ at [\d-]+$') { $recBase = $Matches['rec'] }
    $recording = Find-ClipRecording $clipsDir $recBase
    # the footage the pieces point at: the recording when it is there (footage either side of every cut), else the found clip
    $footage = $null; $shift = 0.0; $onRec = $false
    if ($recording -and $null -ne $recStart) { $footage = $recording; $shift = [double]$recStart; $onRec = $true } elseif ($found) { $footage = $found.FullName }
    if (-not $footage) { $res.Why = 'neither the recording nor the found clip this was made from is on this PC any more, so there is no footage to put on a timeline'; return $res }
    $media = Get-TimelineMedia $footage; if (-not $media) { $res.Why = "the footage could not be read ($(Split-Path $footage -Leaf))"; return $res }
    $foundLen = 0.0; if ($found) { $fm = $(if ($footage -eq $found.FullName) { $media } else { Get-TimelineMedia $found.FullName }); if ($fm) { $foundLen = [double]$fm.Seconds } }
    if ($foundLen -le 0 -and $meta -and $meta.PSObject.Properties['recLength'] -and $meta.recLength) { $foundLen = [double]$meta.recLength }
    $pieces = @(Get-TimelinePieces $meta $layout $recStart $foundLen)
    if (-not $pieces) { $res.Why = 'what this clip is made of was not kept with it, so its pieces are not known'; return $res }
    $ref = $null; $refMedia = $null; if ($layout) { $refMedia = Get-TimelineMedia $fi.FullName; if ($refMedia) { $ref = $fi.FullName } }
    $num = [int]$media.RateNum; $den = [int]$media.RateDen; $tt = { param([long]$f) Format-TimelineTime $f $num $den }
    $seqW = $(if ($refMedia) { $refMedia.Width } else { $media.Width }); $seqH = $(if ($refMedia) { $refMedia.Height } else { $media.Height })
    $srcFrames = ConvertTo-TimelineFrame ([double]$media.Seconds) $num $den
    $title = $fi.BaseName; $sb = New-Object Text.StringBuilder; $nl = "`r`n"
    [void]$sb.Append('<?xml version="1.0" encoding="UTF-8"?>' + $nl + '<!DOCTYPE fcpxml>' + $nl + '<fcpxml version="1.9">' + $nl + ' <resources>' + $nl)
    [void]$sb.Append("  <format id=`"r1`" name=`"timeline $($seqW)x$($seqH)`" frameDuration=`"$(& $tt 1)`" width=`"$seqW`" height=`"$seqH`"/>$nl")
    [void]$sb.Append("  <format id=`"r2`" name=`"footage $($media.Width)x$($media.Height)`" frameDuration=`"$(& $tt 1)`" width=`"$($media.Width)`" height=`"$($media.Height)`"/>$nl")
    [void]$sb.Append("  <asset id=`"r3`" name=`"$(ConvertTo-XmlText (Split-Path $footage -Leaf))`" start=`"0s`" duration=`"$(& $tt $srcFrames)`" hasVideo=`"1`" format=`"r2`" hasAudio=`"$(if ($media.Sound) { 1 } else { 0 })`" audioSources=`"$([Math]::Max(1, [int]$media.Sound))`" audioChannels=`"$([Math]::Max(1, [int]$media.Channels))`" audioRate=`"$($media.SampleRate)`">$nl   <media-rep kind=`"original-media`" src=`"$(ConvertTo-XmlText (ConvertTo-FileUrl $footage))`"/>$nl  </asset>$nl")
    $refFrames = 0
    if ($ref) {
        $refFrames = ConvertTo-TimelineFrame ([double]$refMedia.Seconds) $num $den
        [void]$sb.Append("  <format id=`"r4`" name=`"finished clip $($refMedia.Width)x$($refMedia.Height)`" frameDuration=`"$(Format-TimelineTime 1 $refMedia.RateNum $refMedia.RateDen)`" width=`"$($refMedia.Width)`" height=`"$($refMedia.Height)`"/>$nl")
        [void]$sb.Append("  <asset id=`"r5`" name=`"$(ConvertTo-XmlText $fi.Name)`" start=`"0s`" duration=`"$(& $tt $refFrames)`" hasVideo=`"1`" format=`"r4`" hasAudio=`"$(if ($refMedia.Sound) { 1 } else { 0 })`" audioSources=`"$([Math]::Max(1, [int]$refMedia.Sound))`" audioChannels=`"$([Math]::Max(1, [int]$refMedia.Channels))`" audioRate=`"$($refMedia.SampleRate)`">$nl   <media-rep kind=`"original-media`" src=`"$(ConvertTo-XmlText (ConvertTo-FileUrl $ref))`"/>$nl  </asset>$nl")
    }
    [void]$sb.Append(' </resources>' + $nl + ' <library>' + $nl + "  <event name=`"$(ConvertTo-XmlText $title)`">$nl   <project name=`"$(ConvertTo-XmlText $title)`">$nl")
    $body = New-Object Text.StringBuilder; $place = [long]0; $clips = @(); $n = 0
    foreach ($p in $pieces) {
        $fIn = ConvertTo-TimelineFrame ($shift + [double]$p.A) $num $den; $fOut = ConvertTo-TimelineFrame ($shift + [double]$p.B) $num $den
        if ($fOut -gt $srcFrames -and $srcFrames -gt $fIn) { $fOut = $srcFrames }
        $dur = $fOut - $fIn; if ($dur -lt 1) { continue }
        $n++; $name = ('{0:00} {1}' -f $n, $p.What)
        [void]$body.Append("      <asset-clip ref=`"r3`" name=`"$(ConvertTo-XmlText $name)`" offset=`"$(& $tt $place)`" start=`"$(& $tt $fIn)`" duration=`"$(& $tt $dur)`" format=`"r2`" tcFormat=`"NDF`">$nl")
        # the finished clip, on the track above, hung from the first piece: picture only, so its sound does not play over the pieces'
        if ($n -eq 1 -and $ref) { [void]$body.Append("       <asset-clip ref=`"r5`" lane=`"1`" name=`"the finished clip (reference)`" offset=`"$(& $tt $fIn)`" start=`"0s`" duration=`"$(& $tt $refFrames)`" format=`"r4`" tcFormat=`"NDF`" srcEnable=`"video`" enabled=`"0`"/>$nl") }
        $note = "$($name): $($p.Why)"; if (-not [string]$p.Why) { $note = $name }
        [void]$body.Append("       <marker start=`"$(& $tt $fIn)`" duration=`"$(& $tt 1)`" value=`"$(ConvertTo-XmlText ($note.Substring(0, [Math]::Min(400, $note.Length))))`"/>$nl")
        if ([string]$p.CutBefore -and $dur -gt 2) { $cb = "Cut before this piece: $([string]$p.CutBefore)"; [void]$body.Append("       <marker start=`"$(& $tt ($fIn + 1))`" duration=`"$(& $tt 1)`" value=`"$(ConvertTo-XmlText ($cb.Substring(0, [Math]::Min(400, $cb.Length))))`"/>$nl") }
        [void]$body.Append("      </asset-clip>$nl")
        $clips += [pscustomobject]@{ N = $n; Name = $name; In = $fIn; Out = $fOut; Place = $place; Seconds = [Math]::Round($dur * $den / [double]$num, 3); What = [string]$p.What; CutBefore = [string]$p.CutBefore }
        $place += $dur
    }
    if (-not $clips) { $res.Why = 'no piece of this clip is as long as one frame'; return $res }
    [void]$sb.Append("    <sequence format=`"r1`" duration=`"$(& $tt $place)`" tcStart=`"0s`" tcFormat=`"NDF`" audioLayout=`"stereo`" audioRate=`"48k`">$nl     <spine>$nl")
    [void]$sb.Append($body.ToString()); [void]$sb.Append("     </spine>$nl    </sequence>$nl   </project>$nl  </event>$nl </library>$nl</fcpxml>$nl")
    if (-not $OutPath) { $OutPath = Join-Path $fi.DirectoryName ($fi.BaseName + '.fcpxml') }
    try { Save-TextSafe $OutPath $sb.ToString() } catch { $res.Why = "the timeline file could not be written ($($_.Exception.Message))"; return $res }
    $secs = [Math]::Round($place * $den / [double]$num, 1)
    $res.Ok = $true; $res.Path = $OutPath; $res.Clips = @($clips); $res.Footage = $footage; $res.OnRecording = $onRec; $res.Reference = $(if ($ref) { $ref } else { '' }); $res.RateNum = $num; $res.RateDen = $den; $res.Frames = $place; $res.Name = $title
    $res.Said = "A timeline of $($clips.Count) piece(s), $secs s, was written: $(Split-Path $OutPath -Leaf). " +
        $(if ($onRec) { "Each piece is cut from the recording ($(Split-Path $footage -Leaf)), so there is footage either side of every cut to pull. " } else { 'The recording is not on this PC any more, so the pieces are cut from the found clip: there is only as much footage either side of a cut as the found clip holds. ' }) +
        $(if ($ref) { 'The finished clip lies on the track above as the reference, picture only: switch that track off to see the pieces. ' } else { '' }) + $script:ResolveNotAcross
    return $res
}

# The timeline file read back: each piece (Name, Src, In, Out, Place, Markers), the reference (Src, Lane, Frames),
# RateNum, RateDen and Frames (the timeline's length). Throws when the file is not well formed or a time in it is
# not a whole frame.
function Read-ResolveTimeline([string]$path) {
    $x = New-Object Xml.XmlDocument; $x.XmlResolver = $null
    $set = New-Object Xml.XmlReaderSettings; $set.DtdProcessing = [Xml.DtdProcessing]::Ignore; $set.XmlResolver = $null
    $rd = [Xml.XmlReader]::Create($path, $set); try { $x.Load($rd) } finally { $rd.Close() }
    if ($x.DocumentElement.Name -ne 'fcpxml') { throw 'not a timeline file of this kind' }
    $fmt = @{}; foreach ($f in @($x.SelectNodes('/fcpxml/resources/format'))) { $fmt[$f.GetAttribute('id')] = $f }
    $seq = $x.SelectSingleNode('/fcpxml/library/event/project/sequence'); if (-not $seq) { throw 'no timeline in the file' }
    $fd = [string]$fmt[$seq.GetAttribute('format')].GetAttribute('frameDuration'); if ($fd -notmatch '^(\d+)(?:/(\d+))?s$') { throw "frame length '$fd'" }
    $den = [int]$Matches[1]; $num = $(if ($Matches[2]) { [int]$Matches[2] } else { 1 })      # one frame lasts den/num seconds
    $src = @{}; foreach ($a in @($x.SelectNodes('/fcpxml/resources/asset'))) { $src[$a.GetAttribute('id')] = ConvertFrom-FileUrl ([string]$a.SelectSingleNode('media-rep').GetAttribute('src')) }
    $fr = { param([string]$t) if ($t -notmatch '^(-?\d+)(?:/(\d+))?s$') { throw "time '$t'" }; $a = [long]$Matches[1] * $num; $b = [long]$(if ($Matches[2]) { $Matches[2] } else { 1 }) * $den; if ($a % $b -ne 0) { throw "$t is not a whole frame" }; [long]($a / $b) }
    $pieces = @(); $ref = $null
    foreach ($c in @($seq.SelectNodes('spine/asset-clip'))) {
        $in = & $fr $c.GetAttribute('start'); $d = & $fr $c.GetAttribute('duration')
        $pieces += [pscustomobject]@{ Name = $c.GetAttribute('name'); Src = $src[$c.GetAttribute('ref')]; In = $in; Out = $in + $d; Place = (& $fr $c.GetAttribute('offset')); Markers = @($c.SelectNodes('marker') | ForEach-Object { $_.GetAttribute('value') }) }
        foreach ($k in @($c.SelectNodes('asset-clip'))) { $ref = [pscustomobject]@{ Src = $src[$k.GetAttribute('ref')]; Lane = [int]$k.GetAttribute('lane'); Frames = (& $fr $k.GetAttribute('duration')); At = ((& $fr $k.GetAttribute('offset')) - $in); Sound = ($k.GetAttribute('srcEnable') -ne 'video') } }
    }
    return [pscustomobject]@{ Pieces = @($pieces); Reference = $ref; RateNum = $num; RateDen = $den; Frames = (& $fr $seq.GetAttribute('duration')); Width = [int]$fmt[$seq.GetAttribute('format')].GetAttribute('width'); Height = [int]$fmt[$seq.GetAttribute('format')].GetAttribute('height') }
}

# How Resolve would be asked to bring a timeline in: Exe (the Python to run), Args and Env. $null when there is no
# way on this PC (no helper, no scripting files, or no Python).
function Get-ResolveImportCall([string]$timelineFile, [string]$name, $info = $null) {
    if (-not $info) { $info = Get-ResolveInfo }
    if (-not $info.Api -or -not (Test-Path -LiteralPath $script:ResolveHelper)) { return $null }
    $py = [string]$info.Python
    if (-not $py) { try { $c = Get-Command python.exe -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c -and $c.Source -notmatch '\\WindowsApps\\') { $py = [string]$c.Source } } catch { Add-SilentError $_ } }
    if (-not $py) { return $null }
    return [pscustomobject]@{ Exe = $py; Args = @($script:ResolveHelper, $timelineFile, $name); Env = @{ RESOLVE_SCRIPT_API = $script:ResolveApiDir; RESOLVE_SCRIPT_LIB = (Join-Path $script:ResolveDir 'fusionscript.dll') } }
}

# "Open in Resolve" for one clip. Writes the timeline file, then:
#   Resolve open       asks it to add the timeline to the project that is open (nothing else in the project is touched)
#   Resolve not open   does not start it: says where the file is and how to bring it in by hand
# -FileOnly writes the file and asks Resolve nothing. Returns Ok (the file was written), Path, Imported, Show (the
# file should be shown in its folder) and Said (plain words for the page).
function Open-InResolve([string]$File, [switch]$FileOnly) {
    $t = New-ResolveTimeline $File
    $o = [pscustomobject]@{ Ok = [bool]$t.Ok; Path = [string]$t.Path; Imported = $false; Show = $false; Said = ''; Timeline = $t }
    if (-not $t.Ok) { $o.Said = "A timeline could not be made for this clip: $($t.Why)."; return $o }
    $info = Get-ResolveInfo; $o.Show = $true
    $wrote = "The timeline file is written ($(@($t.Clips).Count) piece(s)) and shown in its folder."
    if ($FileOnly) { $o.Said = "$wrote $script:ResolveByHand"; return $o }
    if (-not $info.Installed) { $o.Said = "DaVinci Resolve was not found on this PC. $wrote $script:ResolveByHand"; return $o }
    if (-not $info.Running) { $o.Said = "DaVinci Resolve is not open, and Clip Studio does not start it. $wrote $script:ResolveByHand"; return $o }
    $call = Get-ResolveImportCall $t.Path $t.Name $info
    if (-not $call) { $o.Said = "Resolve is open, but the part that lets another app hand it a timeline was not found on this PC. $wrote $script:ResolveByHand"; return $o }
    $ans = $null; $err = ''
    try {
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $call.Exe; $psi.Arguments = ((@($call.Args | ForEach-Object { '"' + ([string]$_ -replace '"', '') + '"' })) -join ' ')
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        foreach ($k in $call.Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$call.Env[$k] }
        $p = [Diagnostics.Process]::Start($psi); $outTask = $p.StandardOutput.ReadToEndAsync(); $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit(90000)) { try { $p.Kill() } catch { Add-SilentError $_ }; $err = 'Resolve did not answer within a minute and a half' }
        else { $txt = [string]$outTask.Result; $line = @($txt -split "`r?`n" | Where-Object { $_ -match '^\s*\{' }) | Select-Object -Last 1; if ($line) { $ans = $line | ConvertFrom-Json } else { $err = ([string]$errTask.Result).Trim(); if (-not $err) { $err = 'it gave no answer' } } }
    } catch { $err = $_.Exception.Message }
    if ($ans -and $ans.ok) { $o.Imported = $true; $o.Show = $false; $o.Said = "It is in Resolve: the timeline `"$([string]$ans.timeline)`" was added to the project `"$([string]$ans.project)`". The pieces are on track 1 and the finished clip on track 2 for reference. Nothing else in that project was changed."; return $o }
    $why = $(if ($ans) { switch ([string]$ans.why) { 'no-answer' { 'Resolve did not answer. In the free Resolve, other apps are not let in; in Resolve Studio it is switched on under Preferences > System > General > External scripting using: Local' } 'no-project' { 'no project is open in Resolve' } 'refused' { 'Resolve would not read the timeline file' } default { [string]$ans.why } } } else { $err })
    $o.Said = "Resolve is open, but the timeline was not added: $why. $wrote $script:ResolveByHand"
    return $o
}
