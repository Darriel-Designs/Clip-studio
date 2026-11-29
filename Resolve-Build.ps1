# Machine round 2: a clip's RECORD becomes a Resolve TIMELINE PLAN, written two ways from the one plan.
#
#   Get-ClipTimelinePlan <clips.json> <clip base>   reads the record (and the clip's own entry, the understanding beside it) and returns the PLAN:
#       project (one per recording), timeline ("<title> v<N>", the next free N, never over an old one), the recording's own frame rate,
#       a 1080 x 1920 timeline, and the tracks:
#         V1 (V2 for a second face)  the pieces, each on the ORIGINAL RECORDING at its true in and out (with handles: the rest of the recording),
#                                    framed as the record says (crop, zoom, position as Resolve's own units, ONE table: $script:ResolveUnits)
#         A1                         the same pieces' sound at the record's level; each swear he says is a volume point at the word's own time
#         V3 and up                  the headline and the song card, each its own track (an alpha layer, never a finished clip)
#         S1                         the captions, as Resolve SUBTITLES (editable words)
#         the top video track        the house finish (R4): its file and nodes when Finish\house-finish.json is there, else an empty slot "House finish (to come)"
#   Write-ClipTimelineFcpxml (Resolve-Timeline.ps1)  the plan as a timeline file, for when Resolve is not open
#   helpers\resolve_import.py --build                 the same plan, asked of an OPEN Resolve (run by Invoke-ClipTimelineBuild -Via script)
#   Read-ClipTimelineNotes / Import-ClipTimelineNotes his markers on the Resolve timeline come back as notes in the record
#   New-ClipTimelineBuild                             one build: the files, the version, the record
#
# What is NOT here, and says so in every plan: the clip maker's own picture effects that the record does not keep (the slow push-in, the soft seam
# between two faces, the speaker leans), the moving pan (the record keeps a summary of the follow, never its path, so a pan is one still crop),
# the picture layers drawn by the clip maker (the headline is drawn by Edge, the song card by the subtitle renderer: neither is run here), rotation, flip,
# anchor, any timeline but 1080 x 1920, any scaling mode but "scale full frame with crop" (LOKI measured none of them: the plan says "not mapped
# (not measured)" and never guesses).
# Resolve is never started, opened or driven by anything here except the script way, and only when it is ALREADY open and he asked.
# Dot-source after Common.ps1. ASCII-only source.

if (-not (Get-Command Update-ClipMeta -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }
if (-not (Get-Command Get-ClipEntry -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Clip-Record.ps1') }
if (-not (Get-Command New-ResolveTimeline -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Resolve-Timeline.ps1') }
if (-not (Get-Command Get-SwearSpans -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Caption-Styles.ps1') }
if (-not (Get-Command Get-SongBarBox -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1') }
if (-not (Get-Command Get-FaceLayout -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Reaction-Picture.ps1') }
if (-not (Get-Command Get-ClipFinishPlan -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Resolve-Finish.ps1') }

# ---------- Resolve's units: ONE table ----------
# Measured by LOKI on Resolve 21.2 (the Mandy edit, the Mac, 11-27): a 1080 x 1920 timeline at 29.97, "scale full frame with crop", a 3840 x 2160 source,
# read off rendered frames at 576 x 1024, so about 5 px at full size. Copied unchanged from data\ops\sable\desk\loki-resolve-units-2026-11-27.md.
#   Zoom   the image is first scaled to FILL THE HEIGHT (1920 / 2160 = 0.8889 for a 3840 x 2160 source); the scale shown = Zoom x that.
#   Pan    NOT pixels: output px = Pan x (clip width / height) x 16/9, which is x3.1605 for a 16:9 clip. +Pan moves the image right.
#   Tilt   output pixels. +Tilt moves the image UP.
#   Crop   in "scaled to fill" pixels (source px x 0.8889); trims inward from the named edge and does NOT recentre the image.
#   Anchor the frame centre (540, 960); Zoom is about the clip's own centre.
# A $null in this table means "not measured": every plan then says "layout not mapped yet" for each piece and holds back (never a guess).
$script:ResolveUnits = [ordered]@{
    Measured = 'Resolve 21.2, 1080x1920 timeline at 29.97, scale full frame with crop, 3840x2160 source, about 5 px (LOKI 11-27)'
    TimelineW = 1080; TimelineH = 1920; Scaling = 'scaleToCrop'
    Zoom = [pscustomobject]@{ Base = 'fill the height'; Gain = [double]1.0 }
    Pan = [pscustomobject]@{ PxPerUnitAt16x9 = [double]3.1605; Aspect = 16.0 / 9.0; Right = 1 }
    Tilt = [pscustomobject]@{ PxPerUnit = [double]1.0; Up = 1 }
    Crop = [pscustomobject]@{ PxPerSourcePx = 'the fill-the-height scale'; Gain = [double]1.0 }
    NotMeasured = @('rotation', 'flip', 'anchor X and Y', 'other timeline sizes', 'other scaling modes')
}
function Get-ResolveUnitsMissing {
    $u = $script:ResolveUnits; $m = @()
    foreach ($p in @(@('Zoom', 'Gain'), @('Pan', 'PxPerUnitAt16x9'), @('Pan', 'Aspect'), @('Tilt', 'PxPerUnit'), @('Crop', 'Gain'))) { if ($null -eq $u -or $null -eq $u[$p[0]] -or $null -eq $u[$p[0]].($p[1])) { $m += "$($p[0]).$($p[1])" } }
    if ($null -eq $u.TimelineW -or $null -eq $u.TimelineH) { $m += 'Timeline' }
    return @($m)
}
# Pan pixels per Pan unit for a footage of $SrcW x $SrcH
function Get-ResolvePanPx([int]$SrcW, [int]$SrcH) { $u = $script:ResolveUnits; return [double]($u.Pan.PxPerUnitAt16x9 * (([double]$SrcW / $SrcH) / $u.Pan.Aspect)) }

# Where a piece of the footage must land in the timeline, as Resolve's own values.
#   $Crop  the part of the footage to show (X, Y, W, H in footage pixels)    $Out  where it lands (OutX, OutY, OutW, OutH in timeline pixels)
#   $Scale footage pixels to timeline pixels for that part
# Returns Mapped (true when the numbers can be given), Why (when not), Zoom, Pan, Tilt, CropL, CropR, CropT, CropB, PanPx.
function ConvertTo-ResolveTransform($Crop, $Out, [double]$Scale, [int]$SrcW, [int]$SrcH, [int]$TlW, [int]$TlH) {
    $u = $script:ResolveUnits
    $r = [pscustomobject][ordered]@{ Mapped = $false; Why = ''; Zoom = $null; Pan = $null; Tilt = $null; CropL = $null; CropR = $null; CropT = $null; CropB = $null; PanPx = $null; Scale = $Scale }
    $miss = @(Get-ResolveUnitsMissing); if ($miss.Count) { $r.Why = "layout not mapped yet: Resolve's units are not measured ($($miss -join ', '))"; return $r }
    if ($TlW -ne [int]$u.TimelineW -or $TlH -ne [int]$u.TimelineH) { $r.Why = "not mapped (not measured): the units were measured on a $($u.TimelineW)x$($u.TimelineH) timeline, this one is $($TlW)x$($TlH)"; return $r }
    if ($SrcW -lt 2 -or $SrcH -lt 2 -or $Scale -le 0) { $r.Why = 'not mapped: the footage size or the scale is not known'; return $r }
    $b = [double]$TlH / $SrcH; $s = $Scale; $panPx = Get-ResolvePanPx $SrcW $SrcH
    $cx = [double]$Crop.X + [double]$Crop.W / 2; $cy = [double]$Crop.Y + [double]$Crop.H / 2; $ox = [double]$Out.OutX + [double]$Out.OutW / 2; $oy = [double]$Out.OutY + [double]$Out.OutH / 2
    $r.Zoom = [Math]::Round($s / ($b * $u.Zoom.Gain), 4)
    $r.Pan = [Math]::Round(($ox - $TlW / 2.0 - ($cx - $SrcW / 2.0) * $s) / $panPx, 3)
    $r.Tilt = [Math]::Round($TlH / 2.0 + ($cy - $SrcH / 2.0) * $s - $oy, 2)
    $k = $b * $u.Crop.Gain
    $r.CropL = [Math]::Round([double]$Crop.X * $k, 2); $r.CropR = [Math]::Round(($SrcW - [double]$Crop.X - [double]$Crop.W) * $k, 2); $r.CropT = [Math]::Round([double]$Crop.Y * $k, 2); $r.CropB = [Math]::Round(($SrcH - [double]$Crop.Y - [double]$Crop.H) * $k, 2)
    $r.PanPx = [Math]::Round($panPx, 5); $r.Mapped = $true
    return $r
}
# and back: what a transform shows. SrcX, SrcY, SrcW, SrcH (the part of the footage), OutCx, OutCy (where its centre lands), Scale (footage px to timeline px).
function ConvertFrom-ResolveTransform($T, [int]$SrcW, [int]$SrcH, [int]$TlW, [int]$TlH) {
    $u = $script:ResolveUnits; $b = [double]$TlH / $SrcH; $s = [double]$T.Zoom * $b * $u.Zoom.Gain; $k = $b * $u.Crop.Gain
    $x = [double]$T.CropL / $k; $y = [double]$T.CropT / $k; $w = $SrcW - ([double]$T.CropL + [double]$T.CropR) / $k; $h = $SrcH - ([double]$T.CropT + [double]$T.CropB) / $k
    $cx = $x + $w / 2; $cy = $y + $h / 2
    return [pscustomobject]@{ SrcX = $x; SrcY = $y; SrcW = $w; SrcH = $h; Scale = $s; OutCx = ($TlW / 2.0 + ($cx - $SrcW / 2.0) * $s + [double]$T.Pan * [double]$T.PanPx); OutCy = ($TlH / 2.0 + ($cy - $SrcH / 2.0) * $s - [double]$T.Tilt) }
}

# ---------- names and versions ----------
function Get-ClipTimelineTitle($Entry, [string]$ClipBase) {
    $t = ([string]$Entry.title).Trim(); if (-not $t) { $t = $ClipBase }
    return ((($t -replace '[\\/:*?"<>|]', ' ') -replace '\s+', ' ').Trim())
}
# Get-ClipResolveDir (the folder a clip's timeline files go to) is in Resolve-Timeline.ps1, loaded above: the Resolve page uses it without this file.
# the next free timeline number for a clip: one more than the highest v<N> on the record or in the Resolve folder beside its clips.json (1 when none)
function Get-ClipNextTimelineVersion([string]$MetaFile, [string]$ClipBase) {
    $hi = 0; $en = $null; try { $en = Get-ClipEntry $MetaFile $ClipBase } catch { Add-SilentError $_ }
    if ($en -and (Get-ClipHasRecord $en) -and $en.record.PSObject.Properties['timelines']) { foreach ($t in @($en.record.timelines | ForEach-Object { $_ } | Where-Object { $_ })) { if ([int]$t.version -gt $hi) { $hi = [int]$t.version } } }
    $dir = Get-ClipResolveDir $MetaFile
    if ($en -and [IO.Directory]::Exists($dir)) {
        $stem = [regex]::Escape((Get-ClipTimelineTitle $en $ClipBase))
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) { $m = [regex]::Match($f.Name, '^' + $stem + ' v(\d+)\.(?:fcpxml|srt|plan\.json)$'); if ($m.Success -and [int]$m.Groups[1].Value -gt $hi) { $hi = [int]$m.Groups[1].Value } }
    }
    return ($hi + 1)
}

# ---------- time on the version's clock ----------
# $Segs: the pieces as segments (A, B: seconds of the found clip, V: where the piece starts on the timeline in seconds, Opening). A found-clip time as the timeline's time,
# or $null when it falls in a stretch that was cut out.
function ConvertTo-VersionSeconds([double]$t, $Segs) {
    foreach ($g in @($Segs | Where-Object { -not $_.Opening })) { if ($t -ge [double]$g.A - 1e-6 -and $t -le [double]$g.B + 1e-6) { return ([double]$g.V + $t - [double]$g.A) } }
    return $null
}
# a span (found-clip seconds) as the pieces of it that survive the cuts, on the timeline's clock: the first start to the last end; $null when it is all cut
function ConvertTo-VersionSpan([double]$a, [double]$b, $Segs) {
    $st = $null; $en = $null
    foreach ($g in @($Segs | Where-Object { -not $_.Opening })) {
        $oa = [Math]::Max($a, [double]$g.A); $ob = [Math]::Min($b, [double]$g.B); if ($ob - $oa -lt 0.02) { continue }
        $va = [double]$g.V + $oa - [double]$g.A; $vb = [double]$g.V + $ob - [double]$g.A; if ($null -eq $st) { $st = $va }; $en = $vb
    }
    if ($null -eq $st) { return $null }
    return , @($st, $en)
}

# ---------- the picture's movement: key points the clip maker kept in the entry (motion_<layout>, Convert-Clip.ps1) ----------
# points: [ { t (seconds of the found clip), panels: [ { x, y, w, h (the part of the footage shown), s (footage px to timeline px), top, vis (where it sits on the frame) } ] } ]
function Get-MotionBoxAt($Points, [double]$t) {
    $ps = @($Points); if (-not $ps.Count) { return @() }
    if ($t -le [double]$ps[0].t) { return @($ps[0].panels) }; if ($t -ge [double]$ps[-1].t) { return @($ps[-1].panels) }
    $a = $ps[0]; $b = $ps[-1]
    for ($i = 1; $i -lt $ps.Count; $i++) { if ($t -le [double]$ps[$i].t) { $a = $ps[$i - 1]; $b = $ps[$i]; break } }
    $f = ($t - [double]$a.t) / ([double]$b.t - [double]$a.t); $pa = @($a.panels); $pb = @($b.panels); $out = @()
    for ($k = 0; $k -lt $pa.Count; $k++) { $o = [ordered]@{}; foreach ($nm in 'x', 'y', 'w', 'h', 's', 'top', 'vis') { $o[$nm] = [double]$pa[$k].$nm + ([double]$pb[$k].$nm - [double]$pa[$k].$nm) * $f }; $out += [pscustomobject]$o }
    return @($out)
}
function ConvertTo-MotionTransform($Box, [int]$SrcW, [int]$SrcH, [int]$TlW, [int]$TlH) {
    return (ConvertTo-ResolveTransform ([pscustomobject]@{ X = [double]$Box.x; Y = [double]$Box.y; W = [double]$Box.w; H = [double]$Box.h }) ([pscustomobject]@{ OutX = 0; OutY = [double]$Box.top; OutW = $TlW; OutH = [double]$Box.vis }) ([double]$Box.s) $SrcW $SrcH $TlW $TlH)
}
# a slow push (shots: per panel, a, b, z0, z1 on the found clip's clock) as the same kind of points, from the layout's own panels (Wide, Tight, SBase, Zoom, Out*)
function ConvertTo-PushPoints($Push, $Panels) {
    $ts = @(0.0); foreach ($sp in @($Push)) { foreach ($sh in @($sp)) { $ts += [double]$sh.a; $ts += [double]$sh.b - 0.001 } }; $ts = @($ts | Sort-Object -Unique); $pts = @()      # a shot's end is just before the next shot's start, so a cut in the push is two points
    foreach ($t in $ts) {
        $row = @()
        for ($k = 0; $k -lt @($Panels).Count; $k++) {
            $pn = @($Panels)[$k]; $z = 1.0; $shots = @(); if (@($Push).Count -gt $k) { $shots = @(@($Push)[$k]) }
            foreach ($sh in $shots) { if ($t -ge [double]$sh.a - 1e-6 -and $t -le [double]$sh.b - 0.0009) { $len = [double]$sh.b - [double]$sh.a; $z = [double]$sh.z0 + $(if ($len -gt 0) { ([double]$sh.z1 - [double]$sh.z0) * ($t - [double]$sh.a) / $len } else { 0.0 }); break } }
            $zm = [double]$pn.Zoom; $sb = [double]$pn.SBase; $ox = 0.0; $oy = 0.0; if ($zm -gt 1.001) { $ox = ([double]$pn.Tight.X - [double]$pn.Wide.X) * $sb * $zm / ($zm - 1.0); $oy = ([double]$pn.Tight.Y - [double]$pn.Wide.Y) * $sb * $zm / ($zm - 1.0) }
            $row += [pscustomobject]@{ x = ([double]$pn.Wide.X + $ox * ($z - 1.0) / ($z * $sb)); y = ([double]$pn.Wide.Y + $oy * ($z - 1.0) / ($z * $sb)); w = ([double]$pn.OutW / ($z * $sb)); h = ([double]$pn.OutH / ($z * $sb)); s = ($sb * $z); top = [double]$pn.OutY; vis = [double]$pn.OutH }
        }
        $pts += [pscustomobject]@{ t = $t; panels = @($row) }
    }
    return @($pts)
}

# ---------- the frames the clip maker really kept ----------
# The clip maker cuts a stretch out on WHOLE FRAMES of the clip's own clock, rounding the CUT inward (its first frame up, its last frame down), so each KEPT
# piece keeps the half-frames either side of every cut: a piece after a cut starts on the frame at or just BEFORE the cut's end and ends on the frame at or just
# AFTER the next cut's start. The first piece starts on the first frame at or after the clip's start and the clip ends on the last frame before its end.
# (Convert-Clip.ps1, the section cutter: a = ceil(from * fps - 1e-6), b = floor(to * fps + 1e-6), on the finished clip's clock.) Measured on clip 04: rounding
# each piece to the nearest frame instead puts every later piece 1, 2 and then 3 frames off the clip, which is 7 to 26 px in a fast pan.
# $Map: map_<layout> of the entry (s0, e, cuts: from, to, on the found clip's clock). A and B: the piece's seconds on that clock. Returns (first frame, one past the last frame)
# on the FOUND CLIP's frames, or $null when the piece does not sit on the map's own edges.
function Get-ClipKeptFrames($Map, [double]$A, [double]$B, [double]$Fps, [bool]$Opening = $false) {
    if (-not $Map -or $Fps -le 1) { return $null }
    $s0 = [double]$Map.s0; $s0f = [long][Math]::Ceiling($s0 * $Fps - 1e-6); $cuts = @($Map.cuts | ForEach-Object { $_ } | Where-Object { $_ })
    if ($Opening) { return @([long][Math]::Ceiling($A * $Fps - 1e-6), [long][Math]::Ceiling($B * $Fps - 1e-6)) }
    $in = $null; $out = $null
    if ([Math]::Abs($A - $s0) -lt 1e-6) { $in = $s0f } else { $c = @($cuts | Where-Object { [Math]::Abs([double]$_.to - $A) -lt 1e-6 } | Select-Object -First 1); if ($c.Count) { $in = $s0f + [long][Math]::Floor(([double]$c[0].to - $s0) * $Fps + 1e-6) } }
    $c2 = @($cuts | Where-Object { [Math]::Abs([double]$_.from - $B) -lt 1e-6 } | Select-Object -First 1)
    if ($c2.Count) { $out = $s0f + [long][Math]::Ceiling(([double]$c2[0].from - $s0) * $Fps - 1e-6) } elseif ([Math]::Abs($B - [double]$Map.e) -lt 1e-6) { $out = [long][Math]::Ceiling($B * $Fps - 1e-6) }
    if ($null -eq $in -or $null -eq $out) { return $null }
    return @($in, $out)
}

# ---------- the plan ----------
# $Layout: which finished layout's numbers to follow (default: the clip's newest version's). $Shot: Wide (the clip maker's own base crop) or Tight (its punch-in).
function Get-ClipTimelinePlan([string]$MetaFile, [string]$ClipBase, [string]$Layout = '', [string]$Shot = 'Wide') {
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $plan = [pscustomobject][ordered]@{ Ok = $false; Why = ''; Clip = $ClipBase; Title = ''; Project = ''; Version = 0; Timeline = ''; Layout = ''; Source = ''; Footage = ''; FootageName = ''
        RateNum = 0; RateDen = 0; Fps = 0.0; FpsText = ''; Width = 1080; Height = 1920; SrcW = 0; SrcH = 0; SrcFrames = 0; Frames = 0; Seconds = 0.0
        Tracks = @(); Items = @(); Graphics = @(); Captions = [pscustomobject][ordered]@{ Route = 'none'; Why = ''; Cues = @(); Srt = '' }; Mutes = @(); Finish = $null; Sound = $null; Notes = @(); Units = ''; LayoutNote = '' }
    $notes = New-Object Collections.ArrayList
    $en = $null; try { $en = Get-ClipEntry $MetaFile $ClipBase } catch { Add-SilentError $_ }
    if (-not $en) { $plan.Why = "There is no clip called ""$ClipBase"" on file."; return $plan }
    if (-not (Get-ClipHasRecord $en)) { $plan.Why = 'This clip has no record yet, so there is nothing to build a timeline from. Open the Library and it is given one.'; return $plan }
    $rec = $en.record; $clipsDir = Split-Path $MetaFile -Parent
    $lay = $Layout
    if (-not $lay) { $vv = @($rec.versions | ForEach-Object { $_ } | Where-Object { $_ -and [string]$_.layout }); if ($vv.Count) { $lay = [string]$vv[-1].layout } }
    if (-not $lay) { foreach ($l in 'mix', 'gameplay', 'hook', 'story', 'fill', 'fit', 'alt', 'captioned') { if ($en.PSObject.Properties["map_$l"]) { $lay = $l; break } } }
    $plan.Layout = $lay
    $found = $null; $fp = Join-Path $clipsDir ($ClipBase + '.mp4'); if (Test-Path -LiteralPath $fp) { $found = Get-Item -LiteralPath $fp }
    $recStart = $null
    if ($en.PSObject.Properties['recStart'] -and $null -ne $en.recStart) { $recStart = [double]$en.recStart } elseif ($ClipBase -match ' at (\d+)-(\d\d)-(\d\d)$') { $recStart = [double]([int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3]) }
    $recBase = ''; if ($ClipBase -match '^(?<rec>.+) highlight \d+ at [\d-]+$') { $recBase = $Matches['rec'] }
    $recording = Find-ClipRecording $clipsDir $recBase
    $footage = $null; $shift = 0.0
    if ($recording -and $null -ne $recStart) { $footage = $recording; $shift = [double]$recStart; $plan.Source = 'recording' }
    elseif ($found) { $footage = $found.FullName; $plan.Source = 'found clip'; [void]$notes.Add($(if ($recording) { 'The clip does not say where in the recording it starts, so its pieces are cut from the found clip: there is only as much footage either side of a cut as the found clip holds.' } else { 'The recording is not on this PC any more, so the pieces are cut from the found clip: there is only as much footage either side of a cut as the found clip holds.' })) }
    if (-not $footage) { $plan.Why = 'neither the recording nor the found clip this was made from is on this PC any more, so there is no footage to put on a timeline'; return $plan }
    $media = Get-TimelineMedia $footage; if (-not $media) { $plan.Why = "the footage could not be read ($(Split-Path $footage -Leaf))"; return $plan }
    $foundLen = 0.0; if ($found) { $fm = $(if ($footage -eq $found.FullName) { $media } else { Get-TimelineMedia $found.FullName }); if ($fm) { $foundLen = [double]$fm.Seconds } }
    if ($foundLen -le 0 -and $en.PSObject.Properties['recLength'] -and $en.recLength) { $foundLen = [double]$en.recLength }
    $pieces = @(Get-TimelinePieces $en $lay $recStart $foundLen)
    if (-not $pieces) { $plan.Why = 'what this clip is made of was not kept with it, so its pieces are not known'; return $plan }
    $num = [int]$media.RateNum; $den = [int]$media.RateDen; $plan.RateNum = $num; $plan.RateDen = $den; $plan.Fps = [Math]::Round($num / [double]$den, 3)
    $plan.FpsText = $(if ($den -eq 1) { [string]$num } else { $plan.Fps.ToString('0.###', $inv) })
    $plan.SrcW = [int]$media.Width; $plan.SrcH = [int]$media.Height; $plan.SrcFrames = ConvertTo-TimelineFrame ([double]$media.Seconds) $num $den
    $plan.Footage = $footage; $plan.FootageName = (Split-Path $footage -Leaf)
    $plan.Title = Get-ClipTimelineTitle $en $ClipBase; $plan.Project = $(if ($recBase) { $recBase } else { (Split-Path $clipsDir -Leaf) }); $plan.Project = (($plan.Project -replace '[\\/:*?"<>|]', ' ').Trim())
    $plan.Version = Get-ClipNextTimelineVersion $MetaFile $ClipBase; $plan.Timeline = "$($plan.Title) v$($plan.Version)"
    # ----- the layout: the panels the clip maker's own layout puts on the frame, as Resolve's values -----
    $panels = @(); $layWhy = ''
    $pic = $null; if ($en.PSObject.Properties['picture']) { $pic = $en.picture }
    if (-not $pic -or -not $pic.camera) { $layWhy = 'layout not mapped yet: the record has no picture layout for this clip' }
    elseif ([string]$pic.layout -notin 'one face', 'two faces stacked') { $layWhy = "layout not mapped yet: the picture layout '$([string]$pic.layout)' is not one this plan knows how to place" }
    else {
        $u = $null; $uf = Join-Path $clipsDir 'understanding.json'
        if (Test-Path -LiteralPath $uf) { try { $u = Get-Content -LiteralPath $uf -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { Add-SilentError $_ } }
        if (-not $u) { $layWhy = 'layout not mapped yet: understanding.json (where the people sit) is not beside the clip' }
        else {
            $rw = $plan.SrcW; $rh = $plan.SrcH; if ($u.PSObject.Properties['recording'] -and $u.recording -and $u.recording.width) { $rw = [int]$u.recording.width; $rh = [int]$u.recording.height }
            $kx = [double]$plan.SrcW / $rw; $ky = [double]$plan.SrcH / $rh
            $region = [pscustomobject]@{ X = [double]$pic.camera.x * $kx; Y = [double]$pic.camera.y * $ky; W = [double]$pic.camera.w * $kx; H = [double]$pic.camera.h * $ky }
            if ([Math]::Abs($kx - 1) -gt 0.001 -or [Math]::Abs($ky - 1) -gt 0.001) { [void]$notes.Add("The footage is $($plan.SrcW)x$($plan.SrcH) but the recording was understood at $($rw)x$($rh); the camera picture and the faces are scaled to it.") }
            $top = 'left'; if ($pic.PSObject.Properties['top'] -and [string]$pic.top) { $top = [string]$pic.top }
            $seats = @(Get-SeatOrder @(Get-SeatBoxes $u $plan.SrcW $plan.SrcH) $top)
            $fl = $null; try { $fl = Get-FaceLayout 1080 1920 $plan.SrcW $plan.SrcH $seats $region } catch { Add-SilentError $_; $layWhy = "layout not mapped yet: the clip maker's own layout could not be worked out ($($_.Exception.Message))" }
            if ($fl -and -not $fl.Ok) { $layWhy = "layout not mapped yet: $($fl.Why)" }
            elseif ($fl) { $panels = @($fl.Panels); if ($fl.PSObject.Properties['Fill'] -and $fl.Fill) { [void]$notes.Add('The picture is one close-up from the top of the frame; the soft copy of it that fills the rest of the frame is not on the timeline.') } }
        }
    }
    if ($layWhy) { [void]$notes.Add($layWhy) }
    $plan.LayoutNote = $layWhy
    $trans = @(); for ($i = 0; $i -lt [Math]::Max(1, $panels.Count); $i++) {
        if ($i -lt $panels.Count) {
            $pn = $panels[$i]; $c = $(if ($Shot -eq 'Tight') { $pn.Tight } else { $pn.Wide }); $sc = $(if ($Shot -eq 'Tight') { [double]$pn.SMax } else { [double]$pn.SBase })
            $trans += , (ConvertTo-ResolveTransform $c ([pscustomobject]@{ OutX = $pn.OutX; OutY = $pn.OutY; OutW = $pn.OutW; OutH = $pn.OutH }) $sc $plan.SrcW $plan.SrcH $plan.Width $plan.Height)
        } else { $trans += , ([pscustomobject][ordered]@{ Mapped = $false; Why = $(if ($layWhy) { $layWhy } else { 'layout not mapped yet' }); Zoom = $null; Pan = $null; Tilt = $null; CropL = $null; CropR = $null; CropT = $null; CropB = $null; PanPx = $null; Scale = $null }) }
    }
    foreach ($t in $trans) { if (-not $t.Mapped -and $t.Why -notmatch 'layout not mapped yet' -and $t.Why -notmatch '^not mapped') { $t.Why = 'layout not mapped yet: ' + $t.Why } }
    $unm = @($trans | Where-Object { -not $_.Mapped } | Select-Object -First 1); if ($unm.Count -and $unm[0].Why -ne $layWhy) { [void]$notes.Add([string]$unm[0].Why) }
    # ----- the movement: the key points the clip maker kept for this layout (motion_<layout>) -----
    $mpts = @(); $mkind = ''; $mUnion = @(); $mStill = ''; $mot = $null; if ($en.PSObject.Properties["motion_$lay"]) { $mot = $en."motion_$lay" }
    if ($mot -and $trans.Count -and $trans[0].Mapped -and $panels.Count -and [int]$mot.people -eq $panels.Count) {
        if (@($mot.points).Count -ge 2) { $mpts = @($mot.points | ForEach-Object { $_ }); $mkind = [string]$mot.kind }
        elseif (@($mot.points).Count -eq 1 -and [string]$mot.kind -eq 'one-person pan') {
            # a pan path that stayed where it began: one still picture, but THE PAN'S (its own crop and scale), not the layout's first guess
            $sp1 = ConvertTo-MotionTransform @(@($mot.points)[0].panels)[0] $plan.SrcW $plan.SrcH $plan.Width $plan.Height
            if ($sp1.Mapped) { $trans[0] = $sp1; $mStill = 'the pan path the clip maker used stayed where it began, so it is one still crop: the pan''s own, not the layout''s first guess' }
        }
        elseif (@($mot.push).Count) { $mpts = @(ConvertTo-PushPoints $mot.push $panels); $mkind = 'still push' }
        if ($mpts.Count -lt 2) { $mpts = @(); $mkind = '' }
    }
    if ($mpts.Count) {
        for ($i = 0; $i -lt $trans.Count; $i++) {
            $xs = @($mpts | ForEach-Object { @($_.panels)[$i] }); $x0 = ($xs | ForEach-Object { [double]$_.x } | Measure-Object -Minimum).Minimum; $y0 = ($xs | ForEach-Object { [double]$_.y } | Measure-Object -Minimum).Minimum
            $x1 = ($xs | ForEach-Object { [double]$_.x + [double]$_.w } | Measure-Object -Maximum).Maximum; $y1 = ($xs | ForEach-Object { [double]$_.y + [double]$_.h } | Measure-Object -Maximum).Maximum
            $mUnion += , ([pscustomobject]@{ X = [Math]::Max(0.0, $x0); Y = [Math]::Max(0.0, $y0); W = ([Math]::Min([double]$plan.SrcW, $x1) - [Math]::Max(0.0, $x0)); H = ([Math]::Min([double]$plan.SrcH, $y1) - [Math]::Max(0.0, $y0)) })
        }
        $tsText = $(if ($mkind -eq 'one-person pan') { 'the pan path the make used' } elseif ($mkind -eq 'two-person follow') { 'the follow plan and the speaker leans' } else { 'the slow push' })
        [void]$notes.Add("The picture MOVES as the clip maker's did (${tsText}: $($mpts.Count) key points kept in the record, on the found clip's clock). The timeline file carries them as keyframes (position and scale); the Resolve script way cannot set keyframes, so it sets the first value of each piece and puts a marker where the framing moves: open the .fcpxml for the whole move.")
        if ($panels.Count -eq 2) { [void]$notes.Add('The two faces are two hard-edged layers (the soft seam is not on the timeline); each layer is cropped to the most its face ever shows, so while a close-up leans it can lie over a little of the other.') }
    } elseif ($mStill) { [void]$notes.Add("The picture does not move: $mStill (key point kept in the record).")
    } else {
        [void]$notes.Add($(if ($mot) { 'The record has movement key points for this version, but they do not fit the layout worked out now, so the picture is one still crop.' } else { "The record keeps no movement key points for the '$lay' version (it was made before they were kept): the picture is one still crop, so it can differ from the clip where the clip maker's picture moved. Make the clip again to keep them." }))
    }
    # ----- the pieces on V1 (V2), the sound on A1 -----
    $segs = @(); $items = @(); $place = [long]0; $n = 0; $gain = 0.0
    $lv = $null; if ($en.PSObject.Properties["level_$lay"]) { $lv = $en."level_$lay" }
    if ($lv -and $lv.PSObject.Properties['before'] -and $lv.before -and $lv.after -and $null -ne $lv.before.lufs -and $null -ne $lv.after.lufs -and [bool]$lv.changed) { $gain = [Math]::Round([double]$lv.after.lufs - [double]$lv.before.lufs, 2) }
    elseif (-not $lv) { [void]$notes.Add("The record has no sound level for the '$lay' version, so the sound is at the recording's own level (0 dB).") }
    if ($gain -ne 0.0) { [void]$notes.Add("The sound is raised by $($gain.ToString('0.##', $inv)) dB: the difference the clip maker measured between the recording ($([string]$lv.before.lufs) LUFS) and the finished clip ($([string]$lv.after.lufs) LUFS). A plain gain: the clip maker also followed the sound with a limiter, which is not on the timeline.") }
    $hasSound = [bool]$media.Sound
    $kmap = $null; if ($lay -and $en.PSObject.Properties["map_$lay"]) { $kmap = $en."map_$lay" }
    foreach ($p in $pieces) {
        $fIn = ConvertTo-TimelineFrame ($shift + [double]$p.A) $num $den; $fOut = ConvertTo-TimelineFrame ($shift + [double]$p.B) $num $den
        $r0 = [long][Math]::Round($shift * $num / [double]$den)
        if ($kmap) { $kf0 = Get-ClipKeptFrames $kmap ([double]$p.A) ([double]$p.B) ($num / [double]$den) ([bool]($p.What -eq 'the opening')); if ($kf0) { $fIn = $r0 + $kf0[0]; $fOut = $r0 + $kf0[1] } }
        if ($fOut -gt $plan.SrcFrames -and $plan.SrcFrames -gt $fIn) { $fOut = $plan.SrcFrames }
        $dur = $fOut - $fIn; if ($dur -lt 1) { continue }
        $n++; $name = ('{0:00} {1}' -f $n, $p.What); $opening = ($p.What -eq 'the opening')
        $fa0 = [double]($fIn - $r0) * $den / $num; $fb0 = [double]($fOut - $r0) * $den / $num
        $segs += [pscustomobject]@{ A = $fa0; B = $fb0; V = ($place * $den / [double]$num); Opening = $opening; Rec0 = ($shift + $fa0); Rec1 = ($shift + $fb0); Piece = $n }
        for ($i = 0; $i -lt $trans.Count; $i++) {
            $tr = $trans[$i]
            if ($mpts.Count) {
                # keyframes: the piece's own start and end, and every key point inside it, on the timeline's clock
                $kts = @($fa0, $fb0) + @($mpts | ForEach-Object { [double]$_.t } | Where-Object { $_ -gt $fa0 + 0.02 -and $_ -lt $fb0 - 0.02 }); $kts = @($kts | Sort-Object -Unique); $keys = @()
                foreach ($kt in $kts) {
                    $bx = @(Get-MotionBoxAt $mpts $kt)[$i]; $kk = ConvertTo-MotionTransform $bx $plan.SrcW $plan.SrcH $plan.Width $plan.Height; if (-not $kk.Mapped) { $keys = @(); break }
                    $kf = [long]$place + [long][Math]::Round(($kt - $fa0) * $num / [double]$den); if ($kf -gt $place + $dur) { $kf = $place + $dur }
                    $keys += [pscustomobject][ordered]@{ At = $kf; Zoom = $kk.Zoom; Pan = $kk.Pan; Tilt = $kk.Tilt }
                }
                if ($keys.Count -ge 2) {
                    $cr = $null; if ($mkind -eq 'one-person pan') { $cr = [pscustomobject]@{ L = 0.0; R = 0.0; T = 0.0; B = 0.0 } } else { $uc = ConvertTo-ResolveTransform $mUnion[$i] ([pscustomobject]@{ OutX = 0; OutY = 0; OutW = 1080; OutH = 1920 }) 1.0 $plan.SrcW $plan.SrcH $plan.Width $plan.Height; $cr = [pscustomobject]@{ L = $uc.CropL; R = $uc.CropR; T = $uc.CropT; B = $uc.CropB } }
                    $tr = [pscustomobject][ordered]@{ Mapped = $true; Why = ''; Zoom = $keys[0].Zoom; Pan = $keys[0].Pan; Tilt = $keys[0].Tilt; CropL = $cr.L; CropR = $cr.R; CropT = $cr.T; CropB = $cr.B; PanPx = $trans[$i].PanPx; Scale = $null; Moving = $true; Keys = @($keys) }
                }
            }
            $items += [pscustomobject][ordered]@{ Kind = 'picture'; Track = "V$($i + 1)"; Piece = $n; Name = $(if ($i -eq 0) { $name } else { "$name (lower face)" }); SrcIn = $fIn; SrcOut = $fOut; At = $place; Dur = $dur
                Handle = [pscustomobject]@{ Before = $fIn; After = [Math]::Max(0, $plan.SrcFrames - $fOut) }; What = [string]$p.What; Why = [string]$p.Why; CutBefore = [string]$p.CutBefore; Transform = $tr; GainDb = $null; Mutes = @() }
        }
        if ($hasSound) { $items += [pscustomobject][ordered]@{ Kind = 'sound'; Track = 'A1'; Piece = $n; Name = $name; SrcIn = $fIn; SrcOut = $fOut; At = $place; Dur = $dur; Handle = [pscustomobject]@{ Before = $fIn; After = [Math]::Max(0, $plan.SrcFrames - $fOut) }; What = [string]$p.What; Why = ''; CutBefore = ''; Transform = $null; GainDb = $gain; Mutes = @() } }
        $place += $dur
    }
    if (-not $items) { $plan.Why = 'no piece of this clip is as long as one frame'; return $plan }
    $plan.Frames = $place; $plan.Seconds = [Math]::Round($place * $den / [double]$num, 3); $total = $plan.Seconds
    # ----- swears he says: volume points at the word's own times (never a cut) -----
    $mutes = @()
    $starOn = -not ($en.PSObject.Properties['starSwears'] -and $en.starSwears -eq $false)
    if ($hasSound -and $starOn) {
        $tf = Join-Path $clipsDir 'understanding.json'; $uu = $null; if (Test-Path -LiteralPath $tf) { try { $uu = Get-Content -LiteralPath $tf -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { Add-SilentError $_ } }
        $words = @(); if ($uu -and $uu.PSObject.Properties['transcript'] -and $uu.transcript -and $uu.transcript.words) { $words = @($uu.transcript.words | ForEach-Object { $_ } | Where-Object { $_ }) }
        $spans = @()
        foreach ($g in @($segs | Where-Object { -not $_.Opening })) {
            foreach ($w in $words) {
                if ([double]$w.s -lt [double]$g.Rec0 - 0.01 -or [double]$w.e -gt [double]$g.Rec1 + 0.01) { continue }
                $txt = [string]$w.w; if ((ConvertTo-StarredSwears $txt -Force) -eq $txt) { continue }
                $spans += [pscustomobject]@{ A = ([double]$g.V + [double]$w.s - [double]$g.Rec0); B = ([double]$g.V + [double]$w.e - [double]$g.Rec0); Word = $txt }
            }
        }
        $spans = @($spans | Sort-Object A); $mm = @()
        foreach ($sp in $spans) { if ($mm.Count -and $sp.A -le $mm[-1].B + 0.04) { $mm[-1].B = [Math]::Max($mm[-1].B, $sp.B) } else { $mm += [pscustomobject]@{ A = [Math]::Round($sp.A, 3); B = [Math]::Round($sp.B, 3); Word = [string]$sp.Word } } }
        $mutes = @($mm)
        foreach ($it in @($items | Where-Object { $_.Kind -eq 'sound' })) { $va = [double]$it.At * $den / $num; $vb = ([double]$it.At + [double]$it.Dur) * $den / $num; $it.Mutes = @($mutes | Where-Object { $_.A -ge $va - 1e-6 -and $_.B -le $vb + 1e-6 }) }
    }
    $plan.Mutes = @($mutes)
    # ----- captions: Resolve subtitles -----
    $dr = $null; if ($en.PSObject.Properties["drawn_$lay"]) { $dr = $en."drawn_$lay" } else { foreach ($pp in $en.PSObject.Properties) { if ($pp.Name -like 'drawn_*') { $dr = $pp.Value; [void]$notes.Add("The record has no drawing for the '$lay' version, so the graphics and captions are taken from $($pp.Name)."); break } } }
    $cues = @(); $ci = 0
    if ($dr -and $dr.PSObject.Properties['captions']) {
        foreach ($c in @($dr.captions | ForEach-Object { $_ } | Where-Object { $_ -and ([string]$_.text).Trim() })) {
            $sp = ConvertTo-VersionSpan ([double]$c.s) ([double]$c.e) $segs; if ($null -eq $sp) { continue }
            $ci++; $cues += [pscustomobject]@{ Index = $ci; Start = [Math]::Round($sp[0], 3); End = [Math]::Round($sp[1], 3); Text = (ConvertTo-StarredSwears ([string]$c.text).Trim()); Place = [string]$c.place }
        }
    }
    if ($cues.Count) {
        $plan.Captions.Route = 'subtitle'; $plan.Captions.Cues = @($cues)
        $plan.Captions.Why = 'Resolve subtitles on their own subtitle track: the words stay editable and the timing is the record''s. The look (size, the place under the chin or on the chest, the lit word) is Resolve''s own subtitle look, not the clip maker''s; if Resolve will not bring the subtitles in, the .srt beside the file does the same by hand.'
    } else { $plan.Captions.Why = $(if ($dr) { 'the record has no spoken-word captions for this clip' } else { 'the record has no drawing for this clip' }) }
    # ----- graphics: each on its own track -----
    $gfx = @(); $gi = 0; $frames = { param([double]$s) [long][Math]::Round($s * $num / [double]$den) }
    if ($dr -and $dr.PSObject.Properties['headline'] -and $dr.headline -and [string]$dr.headline.text) {
        $hd = [long][Math]::Min($place, (& $frames ([double]$dr.headline.seconds))); if ($hd -ge 1) { $gi++; $gfx += [pscustomobject][ordered]@{ Id = "g$gi"; Kind = 'headline'; Track = 'HEADLINE'; Name = 'Headline'; Text = (ConvertTo-StarredSwears ([string]$dr.headline.text)); At = [long]0; Dur = $hd; Box = $null; File = ''
            Route = 'alpha picture layer (never a finished clip)'; DrawnBy = 'New-HookCover (Hook-Cover.ps1), drawn by Microsoft Edge'; Why = 'The headline is brand-styled text drawn by Edge as a picture, so it cannot be Resolve text without losing the look; the picture is laid, not rendered into the clip.' } }
    }
    if ($dr -and $dr.PSObject.Properties['bar'] -and $dr.bar -and [string]$dr.bar.title) {
        $from = [double]$dr.bar.from; $gone = @(); foreach ($gg in @($dr.bar.gone | ForEach-Object { $_ } | Where-Object { $_ })) { $gone += [pscustomobject]@{ A = [double]$gg.a; B = [double]$gg.b } }
        $gone = @($gone | Sort-Object A); $shown = @(); $at = [Math]::Max(0.0, $from)
        foreach ($g in $gone) { if ($g.A -gt $at + 0.05) { $shown += [pscustomobject]@{ A = $at; B = [Math]::Min($total, $g.A) } }; $at = [Math]::Max($at, $g.B) }
        if ($at -lt $total - 0.05) { $shown += [pscustomobject]@{ A = $at; B = $total } }
        $shown = @($shown | Where-Object { $_.B - $_.A -ge 0.05 })
        $bx = [pscustomobject]@{ X = [int]$dr.bar.x; Y = [int]$dr.bar.y; W = [int]$dr.bar.w; H = [int]$dr.bar.h }; $k = 0
        foreach ($sh in $shown) { $k++; $a = & $frames $sh.A; $d = (& $frames $sh.B) - $a; if ($d -lt 1) { continue }; $gi++; $gfx += [pscustomobject][ordered]@{ Id = "g$gi"; Kind = 'song card'; Track = 'SONGCARD'; Name = $(if ($shown.Count -gt 1) { "Song card $k" } else { 'Song card' }); Text = ("$([string]$dr.bar.title) - $([string]$dr.bar.artist)"); At = $a; Dur = $d; Box = $bx; File = ''
            Route = 'alpha picture layer (never a finished clip)'; DrawnBy = 'New-SongBar (Reaction-Layers.ps1): subtitle-renderer lines, drawn over the picture by ffmpeg'; Why = 'The song card is drawn by the subtitle renderer with a moving progress line; it cannot be Resolve text, so it is a laid alpha layer.' } }
        if ($gone.Count -and -not $shown.Count) { [void]$notes.Add('The song card is hidden for the whole clip in the record.') }
    }
    $plan.Graphics = @($gfx)
    if ($gfx.Count) { [void]$notes.Add('The headline and the song card are on their own tracks as NAMED EMPTY LANES with their times: the layers are drawn by the clip maker (Edge for the headline, ffmpeg and the subtitle renderer for the card), and nothing here starts either. New-ClipGraphicLayers draws the headline when asked.') }
    # ----- tracks -----
    $tracks = @(); $nv = [Math]::Max(1, $trans.Count)
    for ($i = 1; $i -le $nv; $i++) { $tracks += [pscustomobject]@{ Id = "V$i"; Kind = 'video'; Name = $(if ($nv -eq 1) { 'Picture' } elseif ($i -eq 1) { 'Picture (upper face)' } else { 'Picture (lower face)' }); Role = 'picture' } }
    $nextV = $nv + 1
    foreach ($g in @($gfx | Group-Object Track)) { $id = "V$nextV"; $nextV++; $nm = $(if ($g.Name -eq 'HEADLINE') { 'Headline' } else { 'Song card' }); $tracks += [pscustomobject]@{ Id = $id; Kind = 'video'; Name = $nm; Role = 'graphic' }; foreach ($x in $g.Group) { $x.Track = $id } }
    $fid = "V$nextV"; $fin = $null
    try { $fin = Get-ClipFinishPlan $en $fid } catch { Add-SilentError $_; $fin = New-ClipFinishSlot $fid "the finish pack could not be read ($($_.Exception.Message)), so nothing is applied" }      # a finish never fails the plan
    $tracks += [pscustomobject]@{ Id = $fid; Kind = 'video'; Name = $fin.Name; Role = 'finish' }
    $plan.Finish = $fin      # R4: the finish file and its nodes when a pack is on disk (Resolve-Finish.ps1); otherwise the empty slot, with the plain reason
    if ($fin.State -eq 'on') { [void]$notes.Add("The house finish is applied in Resolve itself when the timeline is built in an open Resolve: $($fin.Why)") }
    if ($hasSound) { $tracks += [pscustomobject]@{ Id = 'A1'; Kind = 'audio'; Name = 'Sound'; Role = 'sound' } }
    if ($cues.Count) { $tracks += [pscustomobject]@{ Id = 'S1'; Kind = 'subtitle'; Name = 'Captions'; Role = 'captions' } }
    $plan.Tracks = @($tracks); $plan.Items = @($items)
    $plan.Sound = [pscustomobject]@{ Track = $(if ($hasSound) { 'A1' } else { '' }); GainDb = $gain; Basis = $(if ($lv) { [string]$lv.said } else { '' }); Streams = [int]$media.Sound
        Why = $(if ($hasSound) { "One sound track: the recording's own sound as recorded ($([int]$media.Sound) track(s)), at the clip maker's level. His voice and the second person's are not on tracks of their own: the record does not say which of the recording's tracks each is." } else { 'The footage has no sound.' }) }
    if ($mutes.Count) { [void]$notes.Add("$($mutes.Count) swear(s) he says are volume points at the word's own times (silent for the word, 20 ms either side), never a cut.") }
    $plan.Units = "Resolve units: $($script:ResolveUnits.Measured)."
    $plan.Notes = @($notes); $plan.Ok = $true
    return $plan
}

# the plan as the plain document the Resolve script way reads (helpers\resolve_import.py --build): every number a whole frame or a plain value
function ConvertTo-ClipPlanDoc($Plan, [string]$FcpxmlPath = '', [string]$SrtPath = '') {
    return [pscustomobject][ordered]@{
        v = 1; clip = $Plan.Clip; title = $Plan.Title; project = $Plan.Project; version = $Plan.Version; timeline = $Plan.Timeline; footage = $Plan.Footage; source = $Plan.Source
        fps = $Plan.FpsText; rateNum = $Plan.RateNum; rateDen = $Plan.RateDen; width = $Plan.Width; height = $Plan.Height; srcW = $Plan.SrcW; srcH = $Plan.SrcH; frames = [long]$Plan.Frames
        scaling = [string]$script:ResolveUnits.Scaling; fcpxml = $FcpxmlPath; srt = $SrtPath
        tracks = @($Plan.Tracks | ForEach-Object { [pscustomobject][ordered]@{ id = $_.Id; kind = $_.Kind; name = $_.Name; role = $_.Role } })
        items = @($Plan.Items | ForEach-Object {
            $t = $_.Transform
            [pscustomobject][ordered]@{ kind = $_.Kind; track = $_.Track; piece = $_.Piece; name = $_.Name; srcIn = [long]$_.SrcIn; srcOut = [long]$_.SrcOut; at = [long]$_.At; dur = [long]$_.Dur; why = $_.Why; cutBefore = $_.CutBefore
                gainDb = $(if ($null -ne $_.GainDb) { [double]$_.GainDb } else { $null }); mutes = @($_.Mutes | ForEach-Object { [pscustomobject][ordered]@{ a = [double]$_.A; b = [double]$_.B; word = $_.Word } })
                transform = $(if ($t -and $t.Mapped) { [pscustomobject][ordered]@{ mapped = $true; zoom = $t.Zoom; pan = $t.Pan; tilt = $t.Tilt; cropL = $t.CropL; cropR = $t.CropR; cropT = $t.CropT; cropB = $t.CropB; panPx = $t.PanPx; moving = [bool]($t.PSObject.Properties['Moving'] -and $t.Moving); keys = @($(if ($t.PSObject.Properties['Keys']) { $t.Keys | ForEach-Object { [pscustomobject][ordered]@{ at = [long]$_.At; zoom = $_.Zoom; pan = $_.Pan; tilt = $_.Tilt } } })) } } elseif ($t) { [pscustomobject][ordered]@{ mapped = $false; why = $t.Why } } else { $null }) }
        })
        graphics = @($Plan.Graphics | ForEach-Object { [pscustomobject][ordered]@{ id = $_.Id; kind = $_.Kind; track = $_.Track; name = $_.Name; text = $_.Text; at = [long]$_.At; dur = [long]$_.Dur; file = [string]$_.File } })
        captions = [pscustomobject][ordered]@{ route = $Plan.Captions.Route; cues = @($Plan.Captions.Cues | ForEach-Object { [pscustomobject][ordered]@{ start = $_.Start; end = $_.End; text = $_.Text } }) }
        mutes = @($Plan.Mutes | ForEach-Object { [pscustomobject][ordered]@{ a = [double]$_.A; b = [double]$_.B; word = $_.Word } })
        finish = $(if ($Plan.Finish) { ConvertTo-ClipFinishDoc $Plan.Finish } else { $null })
        notes = @($Plan.Notes)
    }
}

# the headline layer as a picture with alpha, drawn by the clip maker's own function (it starts Edge unseen: so it is only run when asked, never by a build).
# Returns the plan with the file set on the headline graphic (and nothing changed on disk when Edge is not there). The song card is not drawn here.
function New-ClipGraphicLayers($Plan, [string]$OutDir) {
    foreach ($g in @($Plan.Graphics | Where-Object { $_.Kind -eq 'headline' })) {
        try { New-Item -ItemType Directory -Force $OutDir | Out-Null; $r = New-HookCover ([string]$g.Text) $Plan.Width $OutDir (Get-Brand) $Plan.Height -NoRecord; if ($r) { $f = $(if ($r.PSObject.Properties['File']) { [string]$r.File } else { [string]$r }); if ($f -and (Test-Path -LiteralPath $f)) { $g.File = $f } } } catch { Add-SilentError $_ }
    }
    return $Plan
}

# ---------- the record: its Resolve timelines ----------
# record.timelines = [ { name, version, layout, made, project, via, fcpxml, srt, imported, notes: [ { when, by, text, frame, seconds } ] } ]
function Add-ClipRecordTimeline([string]$MetaFile, [string]$ClipBase, $Plan, [string]$Via, [string]$Fcpxml = '', [string]$Srt = '', [bool]$Imported = $false) {
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        $when = Get-ClipRecordNow
        $row = [pscustomobject][ordered]@{ name = [string]$Plan.Timeline; version = [int]$Plan.Version; layout = [string]$Plan.Layout; made = $when; project = [string]$Plan.Project; via = $Via
            fcpxml = $(if ($Fcpxml) { (Split-Path $Fcpxml -Leaf) } else { '' }); srt = $(if ($Srt) { (Split-Path $Srt -Leaf) } else { '' }); imported = $Imported; notes = @() }
        $cur = @(); if ($rc.PSObject.Properties['timelines']) { $cur = @($rc.timelines | ForEach-Object { $_ } | Where-Object { $_ }) }
        Set-ClipRecProp $rc 'timelines' (@($cur) + @($row))
    })
}
# Marks a recorded timeline as brought into Resolve (the script way)
function Set-ClipRecordTimelineImported([string]$MetaFile, [string]$ClipBase, [string]$TimelineName, [string]$ResolveName = '') {
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        foreach ($t in @($rc.timelines)) { if ([string]$t.name -eq $TimelineName) { Set-ClipRecProp $t 'imported' $true; if ($ResolveName) { Set-ClipRecProp $t 'resolveName' $ResolveName } } }
    })
}
# A note of his against one Resolve timeline version of the clip. This is Add-ClipRecordNote's twin for timelines: that one finds a finished .mp4 by name and a
# Resolve timeline has none, so a made-up file name would have been the only way to use it. Same rules: the clip goes to "his notes" unless approved, rendered or posted.
function Add-ClipTimelineNote([string]$MetaFile, [string]$ClipBase, [string]$TimelineName, [string]$Text, [long]$Frame = -1, [double]$Seconds = -1, [string]$By = 'you') {
    if (-not $Text -or -not $Text.Trim()) { throw 'There is nothing in the note, so nothing was saved.' }
    $note = $Text.Trim()
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        $ts = @($rc.timelines | ForEach-Object { $_ } | Where-Object { $_ }); $t = $ts | Where-Object { [string]$_.name -eq $TimelineName } | Select-Object -First 1
        if (-not $t) { throw "No Resolve timeline called ""$TimelineName"" is on record for this clip, so the note was not saved." }
        $when = Get-ClipRecordNow
        Set-ClipRecProp $t 'notes' (@($t.notes | ForEach-Object { $_ } | Where-Object { $_ }) + @([pscustomobject][ordered]@{ when = $when; by = $By; text = $note; frame = $(if ($Frame -ge 0) { $Frame } else { $null }); seconds = $(if ($Seconds -ge 0) { $Seconds } else { $null }) }))
        Set-ClipRecProp $rc 'timelines' @($ts)
        if ([string]$rc.stage -notin 'approved', 'rendered', 'posted') { Add-ClipRecordStageEntry $rc 'his notes' $By "A note was added to the Resolve timeline $TimelineName." }
    })
}

# ---------- Resolve's side ----------
function Get-ClipBuildPython {
    if ($env:CLIPSTUDIO_PYTHON -and (Test-Path -LiteralPath $env:CLIPSTUDIO_PYTHON)) { return [string]$env:CLIPSTUDIO_PYTHON }
    $i = Get-ResolveInfo; if ($i.Python) { return [string]$i.Python }
    return [string](Find-ClipResolvePython)      # Resolve-Timeline.ps1: python.exe on Windows as always, python3 on a Mac
}
# Runs the helper with $HelperArgs; returns the one JSON line it prints (as an object), or an object with ok = false and why. $Py and $EnvVars are for the tests' stand-in.
function Invoke-ClipResolveHelper([string[]]$HelperArgs, [string]$Py = '', $EnvVars = @{}, [int]$WaitSeconds = 120) {
    if (-not $Py) { $Py = Get-ClipBuildPython }
    if (-not $Py) { return [pscustomobject]@{ ok = $false; why = 'Python was not found on this PC' } }
    try {
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $Py; $psi.Arguments = ((@($script:ResolveHelper) + @($HelperArgs) | ForEach-Object { '"' + ([string]$_ -replace '"', '') + '"' }) -join ' ')
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $rp = Get-ClipResolvePaths; $psi.EnvironmentVariables['RESOLVE_SCRIPT_API'] = $rp.Api; $psi.EnvironmentVariables['RESOLVE_SCRIPT_LIB'] = $rp.Lib
        foreach ($k in @($EnvVars.Keys)) { $psi.EnvironmentVariables[[string]$k] = [string]$EnvVars[$k] }
        $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($WaitSeconds * 1000)) { try { $p.Kill() } catch { Add-SilentError $_ }; return [pscustomobject]@{ ok = $false; why = 'no-answer' } }
        $line = @(([string]$o.Result) -split "`r?`n" | Where-Object { $_ -match '^\s*\{' }) | Select-Object -Last 1
        if ($line) { return ($line | ConvertFrom-Json) }
        $err = ([string]$e.Result).Trim(); if (-not $err) { $err = 'it gave no answer' }; return [pscustomobject]@{ ok = $false; why = $err }
    } catch { return [pscustomobject]@{ ok = $false; why = $_.Exception.Message } }
}

# ---------- one build ----------
# -Via fcpxml (default): writes <Resolve folder>\<title> v<N>.fcpxml, .srt and .plan.json, and records the timeline on the clip's record. Resolve is not touched.
# -Via script: the same, then asks an OPEN Resolve to build the same plan (helpers\resolve_import.py --build); it is refused when Resolve is not open (it is never started).
# A rebuild is always a NEW version beside the old: no file or timeline of an earlier version is opened for writing.
function New-ClipTimelineBuild([string]$MetaFile, [string]$ClipBase, [string]$Layout = '', [ValidateSet('fcpxml', 'script')][string]$Via = 'fcpxml', [string]$Shot = 'Wide') {
    $o = [pscustomobject][ordered]@{ Ok = $false; Why = ''; Plan = $null; Fcpxml = ''; Srt = ''; PlanFile = ''; Imported = $false; Said = ''; Lanes = @() }
    $plan = Get-ClipTimelinePlan $MetaFile $ClipBase $Layout $Shot; $o.Plan = $plan
    if (-not $plan.Ok) { $o.Why = $plan.Why; $o.Said = "A timeline could not be planned for this clip: $($plan.Why)"; return $o }
    $dir = Get-ClipResolveDir $MetaFile; New-Item -ItemType Directory -Force $dir | Out-Null
    $stem = Join-Path $dir $plan.Timeline
    foreach ($ext in '.fcpxml', '.srt', '.plan.json') { if (Test-Path -LiteralPath ($stem + $ext)) { $o.Why = "A file called ""$(Split-Path ($stem + $ext) -Leaf)"" is already there, so it is not written over."; $o.Said = $o.Why; return $o } }
    $info = $null
    if ($Via -eq 'script') { $info = Get-ResolveInfo; if (-not $info.Running) { $o.Why = 'DaVinci Resolve is not open, and Clip Studio does not start it.'; $o.Said = $o.Why; return $o } }
    $w = Write-ClipTimelineFcpxml $plan ($stem + '.fcpxml'); if (-not $w.Ok) { $o.Why = $w.Why; $o.Said = $w.Why; return $o }
    $o.Fcpxml = $w.Path; $o.Lanes = @($w.Lanes)
    if ($plan.Captions.Cues.Count) { Save-TextSafe ($stem + '.srt') (ConvertTo-ClipSrt $plan.Captions.Cues); $o.Srt = $stem + '.srt'; $plan.Captions.Srt = $o.Srt }
    $doc = ConvertTo-ClipPlanDoc $plan $o.Fcpxml $o.Srt; Save-TextSafe ($stem + '.plan.json') (ConvertTo-Json -InputObject $doc -Depth 10); $o.PlanFile = $stem + '.plan.json'
    [void](Add-ClipRecordTimeline $MetaFile $ClipBase $plan $Via $o.Fcpxml $o.Srt $false)
    $o.Ok = $true
    $o.Said = "The timeline plan is written: $($plan.Timeline) ($(@($plan.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }).Count) piece(s), $($plan.Seconds) s). In Resolve: File > Import > Timeline, and choose $(Split-Path $o.Fcpxml -Leaf)."
    if ($Via -eq 'script') {
        $r = Invoke-ClipResolveHelper @('--build', $o.PlanFile)
        if ($r -and $r.ok) {
            $o.Imported = $true; [void](Set-ClipRecordTimelineImported $MetaFile $ClipBase $plan.Timeline ([string]$r.timeline)); $o.Said = "It is in Resolve: the timeline ""$([string]$r.timeline)"" was built in the project ""$([string]$r.project)"". Nothing else in that project was changed."
            if ($plan.Finish -and $plan.Finish.State -eq 'on') {
                # R4: what Resolve did with the house finish goes on the record against this timeline; a finish that went wrong never undoes the build
                $fr = $(if ($r.PSObject.Properties['finish']) { $r.finish } else { $null })
                try { [void](Set-ClipRecordTimelineFinish $MetaFile $ClipBase $plan.Timeline $plan.Finish $fr) } catch { Add-SilentError $_; $o.Said += " The house finish could not be written on the record: $($_.Exception.Message)." }
                $o.Said += " House finish: $(if ($fr -and $fr.PSObject.Properties['said']) { [string]$fr.said } else { 'Resolve gave no word on it, so it is recorded as not applied' })."
            }
        }
        elseif ($r -and [string]$r.why -eq 'busy') { $o.Said = "Resolve is busy with $([string]$r.project), so nothing was added to it and no project was switched. The timeline file is written instead: $(Split-Path $o.Fcpxml -Leaf). In Resolve: File > Import > Timeline." }      # resolve_import.py's guard
        else { $o.Said = "Resolve is open, but the timeline was not built: $([string]$r.why). The timeline file is written instead: $(Split-Path $o.Fcpxml -Leaf)." }
    }
    return $o
}

# ---------- his notes come back ----------
# The markers on a Resolve timeline as rows (Frame, Seconds, Name, Note, Color): the plan's own markers (custom data "clipstudio:plan") are left out.
# -MarkersFile reads a stand-in's markers (the tests); otherwise the OPEN Resolve is asked (helpers\resolve_import.py --notes).
function Read-ClipTimelineNotes([string]$TimelineName, [string]$MarkersFile = '', [string]$Py = '') {
    $args2 = @('--notes', $TimelineName); if ($MarkersFile) { $args2 = @('--fake-notes', $MarkersFile, $TimelineName) }
    $r = Invoke-ClipResolveHelper $args2 $Py
    if (-not $r -or -not $r.ok) { return [pscustomobject]@{ Ok = $false; Why = $(if ($r) { [string]$r.why } else { 'it gave no answer' }); Rows = @() } }
    $rows = @($r.markers | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Frame = [long]$_.frame; Seconds = [double]$_.seconds; Name = [string]$_.name; Note = [string]$_.note; Color = [string]$_.color } })
    return [pscustomobject]@{ Ok = $true; Why = ''; Rows = @($rows) }
}
# "Bring my notes in": each marker becomes a note in the record against the timeline, with its frame and the clip version. Returns how many were added.
function Import-ClipTimelineNotes([string]$MetaFile, [string]$ClipBase, [string]$TimelineName, $Rows) {
    $n = 0
    foreach ($m in @($Rows | Where-Object { $_ } | Sort-Object Frame)) {
        $txt = (@([string]$m.Name, [string]$m.Note) | Where-Object { $_ -and $_.Trim() }) -join ': '; if (-not $txt) { continue }
        $en = Get-ClipEntry $MetaFile $ClipBase; $ver = ''
        if ($en -and (Get-ClipHasRecord $en) -and $en.record.PSObject.Properties['timelines']) { $t = @($en.record.timelines | ForEach-Object { $_ } | Where-Object { [string]$_.name -eq $TimelineName }) | Select-Object -First 1; if ($t) { $ver = "v$([int]$t.version)" } }
        [void](Add-ClipTimelineNote $MetaFile $ClipBase $TimelineName "[Resolve $ver, frame $([long]$m.Frame), $(([double]$m.Seconds).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)) s] $txt" ([long]$m.Frame) ([double]$m.Seconds) 'you'); $n++
    }
    return $n
}

# A transform at one frame of the timeline: the plan's own values, or (a moving one) the keyframes' values worked out between the two keys around it
function Get-PlanTransformAt($T, [long]$Frame) {
    if (-not ($T.PSObject.Properties['Moving'] -and $T.Moving) -or @($T.Keys).Count -lt 2) { return $T }
    $ks = @($T.Keys); $a = $ks[0]; $b = $ks[-1]
    if ($Frame -le [long]$ks[0].At) { $b = $a } elseif ($Frame -ge [long]$ks[-1].At) { $a = $b } else { for ($i = 1; $i -lt $ks.Count; $i++) { if ($Frame -le [long]$ks[$i].At) { $a = $ks[$i - 1]; $b = $ks[$i]; break } } }
    $f = 0.0; if ([long]$b.At -gt [long]$a.At) { $f = ([double]$Frame - [double]$a.At) / ([double]$b.At - [double]$a.At) }
    $o = $T | Select-Object *; $o.Zoom = [double]$a.Zoom + ([double]$b.Zoom - [double]$a.Zoom) * $f; $o.Pan = [double]$a.Pan + ([double]$b.Pan - [double]$a.Pan) * $f; $o.Tilt = [double]$a.Tilt + ([double]$b.Tilt - [double]$a.Tilt) * $f
    return $o
}

# ---------- the layout check ----------
# Builds, for $Times (seconds on the timeline), one picture from the PLAN'S numbers alone (the footage cropped, scaled and placed the way Resolve's units place it,
# worked back out of Zoom, Pan, Tilt and the crops) beside the clip's own finished frame at the same time, so the framing can be looked at. Scratch stills only, in
# $OutDir; nothing is a clip. Needs ffmpeg and a finished file of the clip. Returns Files (the pictures) or Why.
function New-ClipLayoutCheck($Plan, [string]$FinishedFile, [double[]]$Times, [string]$OutDir) {
    $ff = Get-ClipFfmpeg; if (-not $ff) { return [pscustomobject]@{ Ok = $false; Why = 'ffmpeg is not on this PC'; Files = @() } }
    if (-not (Test-Path -LiteralPath $FinishedFile)) { return [pscustomobject]@{ Ok = $false; Why = 'the finished file is not there'; Files = @() } }
    New-Item -ItemType Directory -Force $OutDir | Out-Null; $files = @(); $errs = @(); $inv = [Globalization.CultureInfo]::InvariantCulture; $W = [int]$Plan.Width; $H = [int]$Plan.Height
    $pics = @($Plan.Items | Where-Object { $_.Kind -eq 'picture' }); $un = @($pics | Where-Object { -not $_.Transform.Mapped })
    if ($un.Count) { return [pscustomobject]@{ Ok = $false; Why = [string]$un[0].Transform.Why; Files = @() } }
    foreach ($t in $Times) {
        $fr = [long][Math]::Round($t * $Plan.RateNum / [double]$Plan.RateDen); $filters = @(); $ov = '[0:v]'; $k = 0
        $here = @($pics | Where-Object { $fr -ge $_.At -and $fr -lt $_.At + $_.Dur })
        if (-not $here.Count) { continue }
        $args2 = @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', "color=c=black:s=$($W)x$($H):d=1")
        foreach ($it in ($here | Sort-Object Track)) {
            $k++; $tv = Get-PlanTransformAt $it.Transform $fr; $c = ConvertFrom-ResolveTransform $tv $Plan.SrcW $Plan.SrcH $W $H; $sec = ([double]($it.SrcIn + ($fr - $it.At)) * $Plan.RateDen / $Plan.RateNum)
            $args2 += @('-ss', $sec.ToString('0.###', $inv), '-i', $Plan.Footage)
            $ow = [int][Math]::Round($c.SrcW * $c.Scale); $oh = [int][Math]::Round($c.SrcH * $c.Scale); $ox = [int][Math]::Round($c.OutCx - $ow / 2.0); $oy = [int][Math]::Round($c.OutCy - $oh / 2.0)
            $filters += "[$k`:v]setpts=PTS-STARTPTS,crop=$([int][Math]::Round($c.SrcW)):$([int][Math]::Round($c.SrcH)):$([int][Math]::Round($c.SrcX)):$([int][Math]::Round($c.SrcY)),scale=$($ow):$($oh)[p$k]"
            $filters += "$ov[p$k]overlay=$($ox):$($oy):eof_action=pass$(if ($k -lt $here.Count) { "[o$k]" } else { '[mine]' })"; $ov = "[o$k]"
        }
        $f1 = Join-Path $OutDir ("plan-{0}.png" -f $fr); $args3 = $args2 + @('-filter_complex', ($filters -join ';'), '-map', '[mine]', '-frames:v', '1', $f1)
        $r = Invoke-ClipFfmpeg $ff $args3 'Normal'; if ($r.ExitCode -eq 0) { $files += $f1 } else { $errs += "t=$t s: $(([string]$r.Error).Trim())" }
        $f2 = Join-Path $OutDir ("clip-{0}.png" -f $fr); $r2 = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $t.ToString('0.###', $inv), '-i', $FinishedFile, '-frames:v', '1', $f2) 'Normal'; if ($r2.ExitCode -eq 0) { $files += $f2 }
    }
    return [pscustomobject]@{ Ok = [bool]$files.Count; Why = $(if ($errs.Count) { $errs -join ' | ' } else { '' }); Files = @($files) }
}
