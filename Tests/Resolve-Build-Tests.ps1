# Machine round 2: a clip's record as a Resolve timeline (Resolve-Build.ps1, Resolve-Timeline.ps1, helpers\resolve_import.py).
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root.
# Everything here is made up, in $env:TEMP\clipstudio-r2-tests (removed at the end). Resolve is never started or asked anything: the Resolve side is a STAND-IN
# object in Python that writes down every call it is given. No AI, nothing leaves the PC. The parts that need ffmpeg or Python say SKIPPED without them. ASCII-only source.
Write-Output 'Machine round 2: the plan, the timeline file, the Resolve script way (a stand-in), versions, his notes back:'
. (Join-Path $root 'Resolve-Build.ps1')
$script:rbInv = [Globalization.CultureInfo]::InvariantCulture
$script:rbBase = Join-Path (Join-Path (Get-ClipTempDir) 'clipstudio-r2-tests') ([Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $script:rbBase | Out-Null
$script:ClipFinishDirOverride = Join-Path $script:rbBase 'no-finish-pack'      # R4: these checks are of the plan with no finish pack, whatever is in the app's own Finish folder (Resolve-Finish-Tests.ps1 checks the finish)
$script:rbFf = Get-ClipFfmpeg
$script:rbPy = ''; try { $script:rbPy = Get-ClipBuildPython } catch { $script:rbPy = '' }
if (-not $script:rbPy -and (Test-Path 'D:\Projects\_clipper_env\Scripts\python.exe')) { $script:rbPy = 'D:\Projects\_clipper_env\Scripts\python.exe' }
function Get-RbNum($v) { return [double]::Parse(([string]$v).Trim(), $script:rbInv) }
function Save-RbEntries([string]$mf, $entries) { New-Item -ItemType Directory -Force (Split-Path $mf -Parent) | Out-Null; Save-TextSafe $mf (ConvertTo-Json -InputObject @($entries) -Depth 12) }
function Invoke-RbFf([string[]]$a) { $r = Invoke-ClipFfmpeg $script:rbFf (@('-hide_banner', '-loglevel', 'error', '-y') + $a) 'Normal'; if ($r.ExitCode -ne 0) { throw "ffmpeg said: $(([string]$r.Error).Trim())" } }
function ConvertFrom-RbJsonFile([string]$p) { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json) }
function Invoke-RbHelper([string[]]$a) {
    $o = & $script:rbPy $script:ResolveHelper @a 2>&1; $line = @($o | Where-Object { "$_" -match '^\s*\{' }) | Select-Object -Last 1; if (-not $line) { throw "the helper said: $($o -join ' ')" }; return ("$line" | ConvertFrom-Json)
}
# One made-up recording ($w x $h, 12 s, picture and a tone), its folder, a found clip and ONE entry in clips.json with a record: the song 2 s, a cut second, then 3 s of words.
#   found clip seconds 0-2 (recording 2-4) and 3-6 (recording 5-8); a swear ("fucking") at 5.4-5.8 on the recording's clock = 2.4-2.8 on the timeline's.
function New-RbClip([string]$name, [int]$w, [int]$h, [switch]$NoRecording, [switch]$Two) {
    $recs = Join-Path $script:rbBase $name; $rec = '2030-01-01 10-00-00'; $cd = Join-Path (Join-Path $recs 'Highlights') $rec; New-Item -ItemType Directory -Force (Join-Path $cd 'Formatted') | Out-Null
    $base = "$rec highlight 01 at 0-00-02"
    if (-not $NoRecording) { Invoke-RbFf @('-f', 'lavfi', '-i', "testsrc=s=$($w)x$($h):r=30:d=12", '-f', 'lavfi', '-i', 'sine=f=300:r=48000:d=12', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '64k', (Join-Path $recs "$rec.mkv")) }
    Invoke-RbFf @('-f', 'lavfi', '-i', "testsrc=s=$($w)x$($h):r=30:d=8", '-f', 'lavfi', '-i', 'sine=f=300:r=48000:d=8', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '64k', (Join-Path $cd "$base.mp4"))
    $seats = @([pscustomobject]@{ x = 0.0796; y = 0.3323; w = 0.0685; h = 0.3056; seenIn = 1 }, [pscustomobject]@{ x = 0.3716; y = 0.3422; w = 0.0703; h = 0.312; seenIn = 0.97 }); if (-not $Two) { $seats = @([pscustomobject]@{ x = 0.4; y = 0.3; w = 0.12; h = 0.3; seenIn = 1 }) }
    $u = [pscustomobject]@{ version = 1; recording = [pscustomobject]@{ name = "$rec.mkv"; width = $w; height = $h }; people = [pscustomobject]@{ count = @($seats).Count; seats = @($seats) }
        transcript = [pscustomobject]@{ words = @([pscustomobject]@{ s = 5.1; e = 5.4; w = 'well' }, [pscustomobject]@{ s = 5.4; e = 5.8; w = 'fucking'; }, [pscustomobject]@{ s = 6.0; e = 6.4; w = 'good' }) } }
    Save-TextSafe (Join-Path $cd 'understanding.json') (ConvertTo-Json -InputObject $u -Depth 8)
    $cam = [pscustomobject]@{ x = 0; y = 0; w = $(if ($Two) { 1920 } else { $w }); h = $h; how = 'measured' }
    $entry = [pscustomobject]@{ clip = $base; title = 'A made up title'; recStart = 2; recLength = 8
        moment = [pscustomobject]@{ pieces = @([pscustomobject]@{ start = 2.0; end = 4.0; what = 'the song'; why = 'the song part' }, [pscustomobject]@{ start = 5.0; end = 8.0; what = 'your words'; why = 'what is said after' }); cuts = @([pscustomobject]@{ start = 4.0; end = 5.0; why = 'a pause'; words = '' }) }
        picture = [pscustomobject]@{ layout = $(if ($Two) { 'two faces stacked' } else { 'one face' }); camera = $cam; top = 'left'; faces = $null; follow = $null }
        map_mix = [pscustomobject]@{ s0 = 0.0; e = 6.0; T0 = 0; cuts = @([pscustomobject]@{ from = 2.0; to = 3.0 }); open = $null }
        drawn_mix = [pscustomobject]@{ captions = @([pscustomobject]@{ s = 0.5; e = 1.5; text = 'hello there'; place = 'under' }, [pscustomobject]@{ s = 2.2; e = 2.8; text = 'cut away'; place = 'under' }, [pscustomobject]@{ s = 3.2; e = 4.0; text = 'oh fucking good'; place = 'under' }, [pscustomobject]@{ s = 4.5; e = 5.5; text = 'the end'; place = 'under' })
            headline = [pscustomobject]@{ text = 'A made up headline'; seconds = 1.0; capPx = 82; place = 'under'; songLine = '' }
            bar = [pscustomobject]@{ x = 60; y = 1348; w = 860; h = 160; title = 'Song Name'; artist = 'Some Artist'; clock = 'version'; from = 1.0; gone = @([pscustomobject]@{ a = 0; b = 1.0 }, [pscustomobject]@{ a = 3.0; b = 99 }) } }
        level_mix = [pscustomobject]@{ before = [pscustomobject]@{ lufs = -30.6; peak = -5.6 }; after = [pscustomobject]@{ lufs = -14.0; peak = -1.6 }; changed = $true; said = 'levelled' } }
    $mf = Join-Path $cd 'clips.json'; Save-RbEntries $mf @($entry); [void](New-ClipRecord $mf $base 'from disk')
    return [pscustomobject]@{ MetaFile = $mf; Clip = $base; Dir = $cd; Recs = $recs; Rec = $rec }
}
$script:rbHave = [bool]($script:rbFf -and (Test-Path (Join-Path (Split-Path $script:rbFf) 'ffprobe.exe')))

Check 'the units table holds LOKI''s measured numbers and nothing is left empty' {
    $u = $script:ResolveUnits; Equal @(Get-ResolveUnitsMissing).Count 0; Equal $u.TimelineW 1080; Equal $u.TimelineH 1920; Equal $u.Pan.PxPerUnitAt16x9 3.1605; Equal $u.Zoom.Gain 1; Equal $u.Tilt.PxPerUnit 1; Equal $u.Scaling 'scaleToCrop'
    foreach ($n in 'rotation', 'flip', 'anchor X and Y', 'other timeline sizes', 'other scaling modes') { if ($u.NotMeasured -notcontains $n) { throw "not listed as not measured: $n" } } }
Check 'LOKI''s worked example gives Pan 287.3 and Tilt 648 (source point 402,1080 at zoom 0.873 to output 270,312)' {
    $s = 0.873 * 1920 / 2160; $cw = 200.0; $t = ConvertTo-ResolveTransform ([pscustomobject]@{ X = 402 - 100; Y = 1080 - 100; W = 200; H = 200 }) ([pscustomobject]@{ OutX = 270 - $cw * $s / 2; OutY = 312 - $cw * $s / 2; OutW = $cw * $s; OutH = $cw * $s }) $s 3840 2160 1080 1920
    if (-not $t.Mapped) { throw $t.Why }; if ([Math]::Abs($t.Zoom - 0.873) -gt 0.0005) { throw "zoom $($t.Zoom)" }; if ([Math]::Abs($t.Pan - 287.3) -gt 0.1) { throw "pan $($t.Pan)" }; if ([Math]::Abs($t.Tilt - 648) -gt 0.05) { throw "tilt $($t.Tilt)" }
    if ([Math]::Abs($t.PanPx - 3.1605) -gt 0.0001) { throw "pan px $($t.PanPx)" } }
Check 'the crop is in scaled-to-fill pixels: 243 source pixels across is 80 and 3116 of 3413' {
    $t = ConvertTo-ResolveTransform ([pscustomobject]@{ X = 90; Y = 0; W = 243.0; H = 2160 }) ([pscustomobject]@{ OutX = 0; OutY = 0; OutW = 216; OutH = 1920 }) (1920 / 2160.0) 3840 2160 1080 1920
    if ([Math]::Abs($t.CropL - 80) -gt 0.01) { throw "left $($t.CropL)" }; if ([Math]::Abs($t.CropR - (3413.33 - 80 - 216)) -gt 0.5) { throw "right $($t.CropR)" }; Equal $t.CropT 0; Equal $t.CropB 0 }
Check 'a transform and its inverse agree (Resolve''s values and the timeline file''s), on a wide and a very wide footage' {
    foreach ($d in @(@(3840, 2160), @(3840, 1080), @(1920, 1080))) {
        $crop = [pscustomobject]@{ X = $d[0] * 0.25; Y = $d[1] * 0.1; W = $d[0] * 0.3; H = $d[1] * 0.7 }; $s = 1.3; $out = [pscustomobject]@{ OutX = 10; OutY = 700; OutW = $crop.W * $s; OutH = $crop.H * $s }
        $t = ConvertTo-ResolveTransform $crop $out $s $d[0] $d[1] 1080 1920; if (-not $t.Mapped) { throw $t.Why }
        $b = ConvertFrom-ResolveTransform $t $d[0] $d[1] 1080 1920
        if ([Math]::Abs($b.SrcX - $crop.X) -gt 0.1 -or [Math]::Abs($b.SrcW - $crop.W) -gt 0.1 -or [Math]::Abs($b.SrcY - $crop.Y) -gt 0.1 -or [Math]::Abs($b.SrcH - $crop.H) -gt 0.1) { throw "crop came back as $($b.SrcX),$($b.SrcY),$($b.SrcW),$($b.SrcH)" }
        if ([Math]::Abs($b.OutCx - ($out.OutX + $out.OutW / 2)) -gt 0.2 -or [Math]::Abs($b.OutCy - ($out.OutY + $out.OutH / 2)) -gt 0.2) { throw "centre came back at $($b.OutCx),$($b.OutCy)" }
        $f = ConvertTo-FcpxTransform $t $d[0] $d[1] 1080 1920; $c = ConvertFrom-FcpxTransform $f $t.PanPx $d[0] $d[1] 1080 1920
        foreach ($k in 'Zoom', 'Pan', 'Tilt', 'CropL', 'CropR', 'CropT', 'CropB') { if ([Math]::Abs([double]$c.$k - [double]$t.$k) -gt 1e-6 * [Math]::Max(1, [Math]::Abs([double]$t.$k))) { throw "$k went through the file's numbers as $($c.$k), was $($t.$k)" } } } }
Check 'with an empty unit the layout is NOT mapped and says so (nothing is guessed); another timeline size is "not mapped (not measured)"' {
    $keep = $script:ResolveUnits.Pan.PxPerUnitAt16x9; $crop = [pscustomobject]@{ X = 0; Y = 0; W = 100; H = 100 }; $out = [pscustomobject]@{ OutX = 0; OutY = 0; OutW = 100; OutH = 100 }
    try { $script:ResolveUnits.Pan.PxPerUnitAt16x9 = $null; $t = ConvertTo-ResolveTransform $crop $out 1.0 3840 2160 1080 1920; if ($t.Mapped -or $t.Why -notmatch 'layout not mapped yet' -or $null -ne $t.Zoom) { throw "answered: $($t.Why)" } } finally { $script:ResolveUnits.Pan.PxPerUnitAt16x9 = $keep }
    $t = ConvertTo-ResolveTransform $crop $out 1.0 3840 2160 1920 1080; if ($t.Mapped -or $t.Why -notmatch 'not mapped \(not measured\)') { throw "a 1920x1080 timeline: $($t.Why)" } }

Check 'the clip maker keeps a pan path as the key points it was written from: the expression text read back gives the same points (Convert-Clip.ps1, facts only)' {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Convert-Clip.ps1'), [ref]$null, [ref]$null)
    foreach ($nm in 'Get-ExprPoints', 'Get-PointsAt') { $f = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nm }, $true); if (-not $f) { throw "$nm is not in Convert-Clip.ps1" }; . ([scriptblock]::Create($f.Extent.Text)) }
    $e = Get-KeyExpression @(@(0.0, 1855.0), @(2.0, 1900.5), @(5.0, 1700.0)); $p = @(Get-ExprPoints $e)
    Equal $p[0].T 0; Equal $p[0].V 1855; Equal $p[-1].T 5; Equal $p[-1].V 1700; if ([Math]::Abs((Get-PointsAt $p 1.0) - 1877.75) -gt 1e-6) { throw "at 1 s: $(Get-PointsAt $p 1.0)" }; if ([Math]::Abs((Get-PointsAt $p 3.5) - 1800.25) -gt 1e-6) { throw "at 3.5 s: $(Get-PointsAt $p 3.5)" }
    Equal @(Get-ExprPoints '1855').Count 1; Equal (Get-PointsAt @(Get-ExprPoints '1855') 9.0) 1855
    $v = [double[]]@(0..40 | ForEach-Object { 1855 + 60 * [Math]::Sin($_ / 6.0) }); $x = Get-PanKeyExpression $v 0.2; $q = @(Get-ExprPoints $x); $kp = @(Get-KeyPoints $v 0.2 3.0)
    if ([Math]::Abs((Get-PointsAt $q 8.0) - $v[40]) -gt 20) { throw 'the path read back ends elsewhere' }; if ($q.Count -lt 3) { throw 'a moving path came back still' } }
Check 'Convert-Clip.ps1 only records facts for the movement: it writes motion_<layout> through Update-ClipMeta and builds no filter from it' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch '"motion_\$layoutName" = \(\[pscustomobject\]\$o\)') { throw 'it does not record motion_<layout>' }
    $i = $t.IndexOf('function Save-PictureMotion'); $j = $t.IndexOf('function Invoke-FinishedCheck'); $body = $t.Substring($i, $j - $i); if ($body -match 'Invoke-ClipFfmpeg|ffmpeg|\$filter|-filter_complex') { throw 'the recording code touches ffmpeg' }
    if (@([regex]::Matches($t, 'Save-PictureMotion')).Count -ne 2) { throw 'it is called from somewhere else' } }

Check 'the frames the clip maker really kept: a cut is rounded inward, so each kept piece keeps the half-frames either side (clip 04''s own cuts, measured)' {
    $map = [pscustomobject]@{ s0 = 0.4; e = 37.38; T0 = 0; cuts = @([pscustomobject]@{ from = 6; to = 11.02 }, [pscustomobject]@{ from = 14.81; to = 18.7 }, [pscustomobject]@{ from = 24.79; to = 26.19 }); open = $null }
    $want = @(@(0.4, 6, 12, 180), @(11.02, 14.81, 330, 445), @(18.7, 24.79, 561, 744), @(26.19, 37.38, 785, 1122))
    foreach ($w in $want) { $k = Get-ClipKeptFrames $map $w[0] $w[1] 30.0; if (-not $k) { throw "no frames for $($w[0])-$($w[1])" }; if ($k[0] -ne $w[2] -or $k[1] -ne $w[3]) { throw "piece $($w[0])-$($w[1]) is frames $($k[0])-$($k[1]), wanted $($w[2])-$($w[3])" } }
    if ($null -ne (Get-ClipKeptFrames $map 20.0 21.0 30.0)) { throw 'a piece that is not on the map''s edges got frames' }; $o = Get-ClipKeptFrames $map 7.4 9.6 30.0 $true; if ($o[0] -ne 222 -or $o[1] -ne 288) { throw "the opening is $($o[0])-$($o[1])" } }
if (-not $script:rbHave) { Skip 'the timeline plan was not built from a made-up recording: ffmpeg is not on this PC' }
else {
    $script:rbOne = New-RbClip 'one' 1920 1080
    $script:rbP1 = Get-ClipTimelinePlan $script:rbOne.MetaFile $script:rbOne.Clip
    Check 'the plan: one project per recording, the timeline "<title> v1", the recording''s own rate, a 1080x1920 timeline' {
        $p = $script:rbP1; if (-not $p.Ok) { throw $p.Why }; Equal $p.Project $script:rbOne.Rec; Equal $p.Timeline 'A made up title v1'; Equal $p.Version 1; Equal $p.RateNum 30; Equal $p.RateDen 1; Equal $p.Width 1080; Equal $p.Height 1920; Equal $p.Source 'recording'; Equal $p.Layout 'mix' }
    Check 'the pieces are on the original recording at their true in and out, with handles, in whole frames' {
        $v1 = @($script:rbP1.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }); Equal $v1.Count 2
        Equal $v1[0].SrcIn 60; Equal $v1[0].SrcOut 120; Equal $v1[0].At 0; Equal $v1[0].Dur 60; Equal $v1[1].SrcIn 150; Equal $v1[1].SrcOut 240; Equal $v1[1].At 60; Equal $v1[1].Dur 90
        Equal $v1[0].Handle.Before 60; Equal $v1[0].Handle.After ($script:rbP1.SrcFrames - 120); if ($script:rbP1.SrcFrames -lt 360 -or $script:rbP1.SrcFrames -gt 362) { throw "the recording is $($script:rbP1.SrcFrames) frames" }; Equal $script:rbP1.Frames 150; Equal $v1[0].What 'the song'; Equal $v1[1].What 'your words' }
    Check 'the layout comes from the record: the clip maker''s own crop, as Resolve''s values, the same on every piece' {
        $v1 = @($script:rbP1.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }); foreach ($i in $v1) { if (-not $i.Transform.Mapped) { throw $i.Transform.Why } }
        Equal $v1[0].Transform.Zoom $v1[1].Transform.Zoom; Equal $v1[0].Transform.Pan $v1[1].Transform.Pan
        $b = ConvertFrom-ResolveTransform $v1[0].Transform 1920 1080 1080 1920; if ([Math]::Abs($b.SrcW * $b.Scale - 1080) -gt 2) { throw "the crop is $($b.SrcW) wide at $($b.Scale), not 1080 across" }; if ([Math]::Abs($b.OutCx - 540) -gt 2) { throw "centre at $($b.OutCx)" } }
    Check 'the tracks: pieces on V1 and sound on A1, the headline and the song card each on a track above, captions as subtitles, the finish slot on top' {
        $t = @($script:rbP1.Tracks | ForEach-Object { "$($_.Id) $($_.Name)" }); Equal ($t -join ' | ') 'V1 Picture | V2 Headline | V3 Song card | V4 House finish (to come) | A1 Sound | S1 Captions'
        $vs = @($script:rbP1.Tracks | Where-Object { $_.Kind -eq 'video' }); Equal $vs[-1].Name 'House finish (to come)'; Equal $script:rbP1.Finish.Name 'House finish (to come)'; Equal $script:rbP1.Finish.Track 'V4' }
    Check 'the captions are subtitles on the timeline''s clock: a caption inside a cut stretch is gone, one across a cut keeps its words, a swear is starred' {
        $c = @($script:rbP1.Captions.Cues); Equal $script:rbP1.Captions.Route 'subtitle'; Equal $c.Count 3; Equal $c[0].Text 'hello there'; Equal $c[0].Start 0.5; Equal $c[0].End 1.5
        Equal $c[1].Text 'oh f*cking good'; Equal $c[1].Start 2.2; Equal $c[1].End 3; Equal $c[2].Text 'the end'; Equal $c[2].Start 3.5; Equal $c[2].End 4.5
        foreach ($x in $c) { if ($x.Text -match 'cut away') { throw 'a caption inside the cut is on the timeline' } } }
    Check 'a swear he says is a volume point at the word''s own time on the sound, not a cut piece' {
        $m = @($script:rbP1.Mutes); Equal $m.Count 1; Equal $m[0].A 2.4; Equal $m[0].B 2.8; $s = @($script:rbP1.Items | Where-Object { $_.Kind -eq 'sound' }); Equal $s.Count 2; Equal @($s[0].Mutes).Count 0; Equal @($s[1].Mutes).Count 1
        Equal $s[0].GainDb 16.6; Equal @($script:rbP1.Items | Where-Object { $_.Kind -eq 'picture' }).Count 2 }
    Check 'the headline and the song card are each a graphic on a track of their own, with their times; the card is shown only where the record shows it' {
        $g = @($script:rbP1.Graphics); Equal $g.Count 2; Equal $g[0].Kind 'headline'; Equal $g[0].Track 'V2'; Equal $g[0].Dur 30; Equal $g[0].At 0; Equal $g[1].Kind 'song card'; Equal $g[1].Track 'V3'; Equal $g[1].At 30; Equal $g[1].Dur 60
        if ($g[0].Route -notmatch 'alpha' -or $g[1].Route -notmatch 'alpha') { throw 'the route is not said' }; if ([string]$g[0].File) { throw 'a layer file was drawn by the plan' } }
    Check 'the plan says what is not on the timeline' {
        $n = @($script:rbP1.Notes) -join ' '; foreach ($w in 'movement key points', 'raised by 16.6 dB', 'NAMED EMPTY LANES', 'volume points') { if ($n -notmatch [regex]::Escape($w)) { throw "no word about: $w" } } }
    Check 'the plan writes no file, starts nothing and touches no record' {
        Equal @(Get-ChildItem -LiteralPath $script:rbOne.Dir -Directory | Where-Object { $_.Name -eq 'Resolve' }).Count 0
        $e = Get-ClipEntry $script:rbOne.MetaFile $script:rbOne.Clip; if ($e.record.PSObject.Properties['timelines']) { throw 'the plan wrote a timeline on the record' } }
    Check 'without the recording the pieces point at the found clip and the plan says so' {
        $x = New-RbClip 'norec' 1920 1080 -NoRecording; $p = Get-ClipTimelinePlan $x.MetaFile $x.Clip; if (-not $p.Ok) { throw $p.Why }; Equal $p.Source 'found clip'; if (($p.Notes -join ' ') -notmatch 'recording is not on this PC') { throw 'it does not say' }
        if ($p.Footage -notmatch 'highlight 01') { throw $p.Footage } }
    Check 'a clip with no record, and a clip not on file, are refused in a sentence' {
        $x = New-RbClip 'norecord' 1920 1080; $e = @(Read-ClipRecordEntries $x.MetaFile)[0]; $e2 = $e | Select-Object -Property * -ExcludeProperty record; Save-RbEntries $x.MetaFile @($e2)
        $p = Get-ClipTimelinePlan $x.MetaFile $x.Clip; if ($p.Ok -or $p.Why -notmatch 'no record') { throw "answered: $($p.Why)" }; $p = Get-ClipTimelinePlan $x.MetaFile 'nothing like it'; if ($p.Ok -or $p.Why -notmatch 'no clip called') { throw $p.Why } }
    Check 'with an empty unit every piece says "layout not mapped yet" and the plan is still built' {
        $keep = $script:ResolveUnits.Tilt.PxPerUnit; try { $script:ResolveUnits.Tilt.PxPerUnit = $null; $p = Get-ClipTimelinePlan $script:rbOne.MetaFile $script:rbOne.Clip } finally { $script:ResolveUnits.Tilt.PxPerUnit = $keep }
        if (-not $p.Ok) { throw $p.Why }; foreach ($i in @($p.Items | Where-Object { $_.Kind -eq 'picture' })) { if ($i.Transform.Mapped -or $i.Transform.Why -notmatch 'layout not mapped yet') { throw "piece $($i.Piece): $($i.Transform.Why)" } }; if (($p.Notes -join ' ') -notmatch 'layout not mapped yet') { throw 'the plan does not say' } }
    $script:rbTwo = New-RbClip 'two' 3840 1080 -Two
    Check 'two people: the upper face on V1 and the lower face on V2, the graphics above them, the finish slot on top' {
        $p = Get-ClipTimelinePlan $script:rbTwo.MetaFile $script:rbTwo.Clip; if (-not $p.Ok) { throw $p.Why }; $t = @($p.Tracks | ForEach-Object { "$($_.Id) $($_.Name)" }); Equal ($t -join ' | ') 'V1 Picture (upper face) | V2 Picture (lower face) | V3 Headline | V4 Song card | V5 House finish (to come) | A1 Sound | S1 Captions'
        foreach ($i in @($p.Items | Where-Object { $_.Kind -eq 'picture' })) { if (-not $i.Transform.Mapped) { throw $i.Transform.Why } }
        $a = ConvertFrom-ResolveTransform (@($p.Items | Where-Object { $_.Track -eq 'V1' })[0].Transform) 3840 1080 1080 1920; $b = ConvertFrom-ResolveTransform (@($p.Items | Where-Object { $_.Track -eq 'V2' })[0].Transform) 3840 1080 1080 1920
        if ($a.OutCy -ge $b.OutCy) { throw 'the upper face is not above the lower one' }; if ($a.SrcX + $a.SrcW -gt 1921 -or $b.SrcX + $b.SrcW -gt 1921) { throw 'a close-up shows more than the camera picture' } }

    # ----- the timeline file -----
    $script:rbOut = Join-Path $script:rbBase 'files'; New-Item -ItemType Directory -Force $script:rbOut | Out-Null
    $script:rbW1 = Write-ClipTimelineFcpxml $script:rbP1 (Join-Path $script:rbOut 'one.fcpxml')
    Check 'the timeline file is well formed and lists the tracks: V1 pieces, graphics above, the finish slot on top, captions, A1' {
        if (-not $script:rbW1.Ok) { throw $script:rbW1.Why }; $r = Read-ClipTimelineFcpxml $script:rbW1.Path; Equal $r.Width 1080; Equal $r.Height 1920; Equal $r.RateNum 30; Equal $r.RateDen 1; Equal $r.Frames 150
        Equal (@($script:rbW1.Lanes) -join ' | ') 'Picture | Headline | Song card | House finish (to come) | Sound | Captions'
        $g = @($r.Gaps | Sort-Object Lane); Equal ((@($g | ForEach-Object { $_.Lane })) -join ',') '1,2,3'; Equal $g[0].Name 'Headline (to be drawn)'; Equal $g[1].Name 'Song card (to be drawn)'; Equal $g[2].Name 'House finish (to come)'; Equal $g[2].Dur 150
        Equal (@($script:rbW1.Placeholders) -join ' | ') 'Headline | Song card | House finish (to come)'
        $c = @($r.Captions); Equal $c.Count 3; Equal $c[1].Text 'oh f*cking good'; Equal $c[1].Lane 4 }
    Check 'the file carries the pieces at their true in and out, and the layout, the same numbers as the plan' {
        $r = Read-ClipTimelineFcpxml $script:rbW1.Path; $pc = @($r.Pieces | Where-Object { $_.Lane -eq 0 }); Equal $pc.Count 2
        $pl = @($script:rbP1.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }); for ($i = 0; $i -lt 2; $i++) { Equal $pc[$i].SrcIn $pl[$i].SrcIn; Equal $pc[$i].SrcOut $pl[$i].SrcOut; Equal $pc[$i].At $pl[$i].At
            $c = ConvertFrom-FcpxTransform $pc[$i].Fcpx $pl[$i].Transform.PanPx 1920 1080 1080 1920; foreach ($k in 'Zoom', 'Pan', 'Tilt', 'CropL', 'CropR', 'CropT', 'CropB') { if ([Math]::Abs([double]$c.$k - [double]$pl[$i].Transform.$k) -gt 0.02 * [Math]::Max(1, [Math]::Abs([double]$pl[$i].Transform.$k))) { throw "piece $i $k came back $($c.$k), was $($pl[$i].Transform.$k)" } } } }
    Check 'the swear is volume points on one clip (silent for the word, 20 ms fades), the level is the record''s, and the sound is not cut' {
        $r = Read-ClipTimelineFcpxml $script:rbW1.Path; $pc = @($r.Pieces | Where-Object { $_.Lane -eq 0 }); Equal $pc[0].Gain 16.6; Equal @($pc[0].Keys).Count 0; Equal @($pc[1].Keys).Count 4
        $k = @($pc[1].Keys); Equal $k[1].Db -96; Equal $k[2].Db -96; Equal $k[0].Db 16.6; Equal $k[3].Db 16.6
        $inS = [double]$pc[1].SrcIn / 30; if ([Math]::Abs(($k[1].Sec - $inS) - 0.4) -gt 0.002 -or [Math]::Abs(($k[2].Sec - $inS) - 0.8) -gt 0.002) { throw "the points are at $($k[1].Sec - $inS) and $($k[2].Sec - $inS) s into the piece, not 0.4 and 0.8" } }
    Check 'the two-face plan writes the second face on lane 1 beside the first, the graphics on lanes 2 and 3, the finish slot on lane 4' {
        $p = Get-ClipTimelinePlan $script:rbTwo.MetaFile $script:rbTwo.Clip; $w = Write-ClipTimelineFcpxml $p (Join-Path $script:rbOut 'two.fcpxml'); if (-not $w.Ok) { throw $w.Why }; $r = Read-ClipTimelineFcpxml $w.Path
        Equal @($r.Pieces | Where-Object { $_.Lane -eq 0 }).Count 2; Equal @($r.Pieces | Where-Object { $_.Lane -eq 1 }).Count 2; Equal ((@($r.Gaps | Sort-Object Lane | ForEach-Object { $_.Lane })) -join ',') '2,3,4'
        $a = @($r.Pieces | Where-Object { $_.Lane -eq 0 })[0]; $b = @($r.Pieces | Where-Object { $_.Lane -eq 1 })[0]; Equal $a.At $b.At; Equal $a.SrcIn $b.SrcIn }

    # ----- the script way, against a stand-in Resolve -----
    if (-not $script:rbPy) { Skip 'the Resolve script way was not run against the stand-in: no Python on this PC' }
    else {
        $script:rbDoc = Join-Path $script:rbOut 'one.plan.json'; $script:rbSrt = Join-Path $script:rbOut 'one.srt'; Save-TextSafe $script:rbSrt (ConvertTo-ClipSrt $script:rbP1.Captions.Cues)
        Save-TextSafe $script:rbDoc (ConvertTo-Json -InputObject (ConvertTo-ClipPlanDoc $script:rbP1 $script:rbW1.Path $script:rbSrt) -Depth 10)
        $script:rbCalls = Join-Path $script:rbOut 'calls.json'; $ans = Invoke-RbHelper @('--fake-build', $script:rbDoc, $script:rbCalls)
        $script:rbLog = ConvertFrom-RbJsonFile $script:rbCalls
        Check 'the stand-in Resolve is asked for exactly the pieces the timeline file carries (same in, out, place and track)' {
            if (-not $ans.ok) { throw "refused: $($ans.why)" }; $ap = @($script:rbLog.calls | Where-Object { $_[1] -eq 'AppendToTimeline' -and $_[2][0][0].mediaType -eq 1 -and $_[2][0][0].mediaPoolItem -like 'mpi:*' } | ForEach-Object { $_[2][0][0] })
            $r = Read-ClipTimelineFcpxml $script:rbW1.Path; $pc = @($r.Pieces | Where-Object { $_.Lane -ge 0 -and $_.Name -notmatch 'to be drawn' }); Equal $ap.Count $pc.Count
            for ($i = 0; $i -lt $pc.Count; $i++) { Equal $ap[$i].startFrame $pc[$i].SrcIn; Equal ([long]$ap[$i].endFrame + 1) $pc[$i].SrcOut; Equal $ap[$i].recordFrame $pc[$i].At; Equal $ap[$i].trackIndex ($pc[$i].Lane + 1) }
            $fp = @($ap | ForEach-Object { $_.mediaPoolItem } | Select-Object -Unique); Equal $fp.Count 1; Equal $fp[0] ('mpi:' + $script:rbP1.Footage) }
        Check 'the stand-in is asked for the same transforms the timeline file carries (zoom, pan, tilt, crops)' {
            $sp = @($script:rbLog.calls | Where-Object { $_[0] -eq 'item' -and $_[1] -eq 'SetProperties' -and $_[2][0].PSObject.Properties['ZoomX'] } | ForEach-Object { $_[2][0] })
            $r = Read-ClipTimelineFcpxml $script:rbW1.Path; $pc = @($r.Pieces | Where-Object { $_.Lane -eq 0 }); Equal $sp.Count 2
            for ($i = 0; $i -lt 2; $i++) { $c = ConvertFrom-FcpxTransform $pc[$i].Fcpx $script:rbP1.Items[0].Transform.PanPx 1920 1080 1080 1920
                $pairs = @(@('ZoomX', 'Zoom'), @('ZoomY', 'Zoom'), @('Pan', 'Pan'), @('Tilt', 'Tilt'), @('CropLeft', 'CropL'), @('CropRight', 'CropR'), @('CropTop', 'CropT'), @('CropBottom', 'CropB'))
                foreach ($q in $pairs) { if ([Math]::Abs([double]$sp[$i].($q[0]) - [double]$c.($q[1])) -gt 0.02 * [Math]::Max(1, [Math]::Abs([double]$c.($q[1])))) { throw "piece $i $($q[0]) asked $($sp[$i].($q[0])), the file has $($c.($q[1]))" } } } }
        Check 'the stand-in is asked for the same tracks, named, a tall timeline at the recording''s rate, the level, the markers and the subtitles' {
            $tn = @($script:rbLog.calls | Where-Object { $_[1] -eq 'SetTrackName' } | ForEach-Object { "$($_[2][0]):$($_[2][1]):$($_[2][2])" }); Equal ($tn -join ' | ') 'video:1:Picture | video:2:Headline | video:3:Song card | video:4:House finish (to come) | audio:1:Sound | subtitle:1:Captions'
            $add = @($script:rbLog.calls | Where-Object { $_[1] -eq 'AddTrack' } | ForEach-Object { $_[2][0] }); Equal ($add -join ',') 'video,video,video,subtitle'
            $st = @($script:rbLog.calls | Where-Object { $_[1] -eq 'SetSettings' })[0][2][0]; Equal $st.timelineResolutionWidth '1080'; Equal $st.timelineResolutionHeight '1920'; Equal $st.timelineFrameRate '30'; Equal $st.timelineInputResMismatchBehavior 'scaleToCrop'; Equal $st.useCustomSettings '1'
            $vol = @($script:rbLog.calls | Where-Object { $_[0] -eq 'item' -and $_[1] -eq 'SetProperties' -and $_[2][0].PSObject.Properties['AudioVolume'] }); Equal $vol.Count 2; Equal $vol[0][2][0].AudioVolume 16.6
            $mk = @($script:rbLog.calls | Where-Object { $_[1] -eq 'AddMarker' }); $mute = @($mk | Where-Object { $_[2][2] -eq 'MUTE' }); Equal $mute.Count 1; Equal $mute[0][2][0] 72; foreach ($m in $mk) { Equal $m[2][5] 'clipstudio:plan' }
            if (@($mk | Where-Object { $_[2][2] -eq 'House finish (to come)' }).Count -ne 1) { throw 'no finish slot marker' }
            $ia = @($script:rbLog.calls | Where-Object { $_[1] -eq 'ImportMedia' -and "$($_[2][0])" -match 'one.srt' }); Equal $ia.Count 1; Equal $ans.captions 'imported' }
        Check 'the stand-in is told the project (one per recording), the timeline is new, and nothing is deleted or opened over' {
            Equal $ans.project $script:rbOne.Rec; Equal $ans.timeline 'A made up title v1'; foreach ($c in $script:rbLog.calls) { if ($c[1] -match '^(Delete|Remove|Save|Close|Export|Import(Timeline|Project))') { throw "it called $($c[1])" } }
            $cp = @($script:rbLog.calls | Where-Object { $_[1] -eq 'CreateProject' }); Equal $cp.Count 1; Equal $cp[0][2][0] $script:rbOne.Rec }
        Check 'a timeline already in the project is never overwritten: the next one is v2, and the old one is not asked for anything' {
            $st = Join-Path $script:rbOut 'state.json'; Save-TextSafe $st (ConvertTo-Json -InputObject ([pscustomobject]@{ current = $script:rbOne.Rec; projects = @($script:rbOne.Rec); timelines = @('A made up title v1') }) -Depth 4)
            $a2 = Invoke-RbHelper @('--fake-build', $script:rbDoc, (Join-Path $script:rbOut 'calls2.json'), $st); $l2 = ConvertFrom-RbJsonFile (Join-Path $script:rbOut 'calls2.json')
            if (-not $a2.ok) { throw $a2.why }; Equal $a2.timeline 'A made up title v2'; Equal @($l2.calls | Where-Object { $_[1] -eq 'CreateProject' }).Count 0
            $touch = @($l2.calls | Where-Object { $_[0] -eq 'tl:A made up title v1' -and $_[1] -notin 'GetName' }); Equal $touch.Count 0
            $created = @($l2.calls | Where-Object { $_[1] -eq 'CreateEmptyTimeline' }); Equal $created.Count 1; Equal $created[0][2][0] 'A made up title v2' }
        Check 'the stand-in with a transform that is not mapped sets no transform and says how many' {
            $keep = $script:ResolveUnits.Pan.PxPerUnitAt16x9; try { $script:ResolveUnits.Pan.PxPerUnitAt16x9 = $null; $pu = Get-ClipTimelinePlan $script:rbOne.MetaFile $script:rbOne.Clip } finally { $script:ResolveUnits.Pan.PxPerUnitAt16x9 = $keep }
            $d = Join-Path $script:rbOut 'unmapped.plan.json'; Save-TextSafe $d (ConvertTo-Json -InputObject (ConvertTo-ClipPlanDoc $pu '' '') -Depth 10); $a3 = Invoke-RbHelper @('--fake-build', $d, (Join-Path $script:rbOut 'calls3.json')); $l3 = ConvertFrom-RbJsonFile (Join-Path $script:rbOut 'calls3.json')
            Equal $a3.unmapped 2; Equal @($l3.calls | Where-Object { $_[0] -eq 'item' -and $_[1] -eq 'SetProperties' -and $_[2][0].PSObject.Properties['ZoomX'] }).Count 0 }
        Check 'his markers come back: a stand-in timeline with 3 markers makes 3 notes in the record, with the frame and the clip version; the plan''s own markers are left out' {
            $b = New-RbClip 'notes' 1920 1080; $res = New-ClipTimelineBuild $b.MetaFile $b.Clip; if (-not $res.Ok) { throw $res.Why }
            $mk = Join-Path $script:rbOut 'markers.json'; $o = [ordered]@{ project = $b.Rec; startFrame = 108000; fps = 30; markers = [ordered]@{
                '108000' = [pscustomobject]@{ color = 'Blue'; duration = 1; name = '01 the song'; note = 'why'; customData = 'clipstudio:plan' }
                '108045' = [pscustomobject]@{ color = 'Red'; duration = 1; name = 'too loud here'; note = ''; customData = '' }
                '108090' = [pscustomobject]@{ color = 'Green'; duration = 1; name = 'Cut earlier'; note = 'the joke lands late'; customData = '' }
                '108120' = [pscustomobject]@{ color = 'Yellow'; duration = 1; name = 'headline smaller'; note = 'not so wide'; customData = '' } } }
            Save-TextSafe $mk (ConvertTo-Json -InputObject ([pscustomobject]$o) -Depth 6)
            $rows = Read-ClipTimelineNotes $res.Plan.Timeline $mk $script:rbPy; if (-not $rows.Ok) { throw $rows.Why }; Equal @($rows.Rows).Count 3; Equal $rows.Rows[0].Frame 45; Equal $rows.Rows[1].Frame 90; Equal $rows.Rows[2].Frame 120; Equal $rows.Rows[1].Seconds 3
            $n = Import-ClipTimelineNotes $b.MetaFile $b.Clip $res.Plan.Timeline $rows.Rows; Equal $n 3
            $rc = (Get-ClipEntry $b.MetaFile $b.Clip).record; $t = @($rc.timelines)[0]; Equal @($t.notes).Count 3; Equal $t.notes[0].frame 45; Equal $t.notes[1].text '[Resolve v1, frame 90, 3.0 s] Cut earlier: the joke lands late'; Equal $t.notes[2].frame 120; Equal $rc.stage 'his notes' }
    }

    # ----- versions -----
    Check 'building twice gives v1 and v2 beside each other; v1''s files are untouched; each is on the record' {
        $b = New-RbClip 'versions' 1920 1080; $r1 = New-ClipTimelineBuild $b.MetaFile $b.Clip; if (-not $r1.Ok) { throw $r1.Why }; $h1 = @($r1.Fcpxml, $r1.Srt, $r1.PlanFile | ForEach-Object { (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash })
        $r2 = New-ClipTimelineBuild $b.MetaFile $b.Clip; if (-not $r2.Ok) { throw $r2.Why }
        Equal $r1.Plan.Timeline 'A made up title v1'; Equal $r2.Plan.Timeline 'A made up title v2'; if ($r1.Fcpxml -eq $r2.Fcpxml) { throw 'the same file' }; Equal (Split-Path $r2.Fcpxml -Leaf) 'A made up title v2.fcpxml'
        $h1b = @($r1.Fcpxml, $r1.Srt, $r1.PlanFile | ForEach-Object { (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash }); Equal ($h1b -join ',') ($h1 -join ',')
        $tl = @((Get-ClipEntry $b.MetaFile $b.Clip).record.timelines); Equal $tl.Count 2; Equal $tl[0].name 'A made up title v1'; Equal $tl[1].name 'A made up title v2'; Equal $tl[1].version 2; Equal $tl[0].via 'fcpxml'
        $x1 = Read-ClipTimelineFcpxml $r1.Fcpxml; $x2 = Read-ClipTimelineFcpxml $r2.Fcpxml; Equal @($x1.Pieces).Count @($x2.Pieces).Count }
    Check 'a file of a version is never written over, even when the record forgot it' {
        $b = New-RbClip 'versions2' 1920 1080; $r1 = New-ClipTimelineBuild $b.MetaFile $b.Clip; $mf = $b.MetaFile; $e = @(Read-ClipRecordEntries $mf)[0]; $rec = $e.record; Set-ClipRecProp $rec 'timelines' @(); Update-ClipMeta $mf $b.Clip @{ record = $rec } -OnlyIfExists
        $r2 = New-ClipTimelineBuild $b.MetaFile $b.Clip; if (-not $r2.Ok) { throw $r2.Why }; Equal $r2.Plan.Version 2; if (-not (Test-Path -LiteralPath $r1.Fcpxml)) { throw 'v1 is gone' } }
    Check 'the script way is refused when Resolve is not open, and starts nothing (it is only tried when Resolve is really closed on this PC)' {
        $i = Get-ResolveInfo; if ($i.Running) { return $true }; $b = New-RbClip 'viascript' 1920 1080; $r = New-ClipTimelineBuild $b.MetaFile $b.Clip '' 'script'; if ($r.Ok -or $r.Why -notmatch 'not open') { throw "answered: $($r.Why)" }
        if (Test-Path -LiteralPath (Get-ClipResolveDir $b.MetaFile)) { if (@(Get-ChildItem -LiteralPath (Get-ClipResolveDir $b.MetaFile) -File).Count) { throw 'it wrote files before it knew Resolve was open' } }; if (@(Get-Process -Name 'Resolve' -ErrorAction SilentlyContinue).Count) { throw 'Resolve is running' } }

    # ----- the picture's movement (key points the clip maker keeps: motion_<layout>) -----
    function Add-RbMotion($b, $motion) { $e = @(Read-ClipRecordEntries $b.MetaFile)[0]; $e | Add-Member -NotePropertyName 'motion_mix' -NotePropertyValue $motion -Force; Save-RbEntries $b.MetaFile @($e) }
    function New-RbPoints($rows) { return @($rows | ForEach-Object { $r = $_; [pscustomobject]@{ t = $r.t; panels = @($r.panels | ForEach-Object { [pscustomobject]@{ x = $_[0]; y = $_[1]; w = $_[2]; h = $_[3]; s = $_[4]; top = $_[5]; vis = $_[6] } }) } }) }
    Check 'a record with no movement key points says so, and the picture is one still crop' {
        if (($script:rbP1.Notes -join ' ') -notmatch 'keeps no movement key points') { throw 'the plan does not say' }; foreach ($i in @($script:rbP1.Items | Where-Object { $_.Kind -eq 'picture' })) { if ($i.Transform.PSObject.Properties['Moving'] -and $i.Transform.Moving) { throw 'a still picture is moving' } } }
    $script:rbMv = New-RbClip 'moving' 1920 1080
    Add-RbMotion $script:rbMv ([pscustomobject]@{ layout = 'mix'; people = 1; clock = 'seconds of the found clip'; kind = 'one-person pan'; frame = [pscustomobject]@{ w = 1080; h = 1920 }; push = @()
        points = (New-RbPoints @(@{ t = 0; panels = @(, @(300, 0, 608, 1080, 1.776, 0, 1920)) }, @{ t = 2; panels = @(, @(330, 0, 608, 1080, 1.776, 0, 1920)) }, @{ t = 4; panels = @(, @(420, 0, 608, 1080, 1.776, 0, 1920)) }, @{ t = 6; panels = @(, @(250, 0, 608, 1080, 1.776, 0, 1920)) })) })
    $script:rbPm = Get-ClipTimelinePlan $script:rbMv.MetaFile $script:rbMv.Clip
    Check 'a moving pan becomes keyframes through the units table: the piece''s start and end and each key point inside it, the crop none, the zoom steady' {
        $p = $script:rbPm; if (-not $p.Ok) { throw $p.Why }; $v1 = @($p.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }); Equal $v1.Count 2
        foreach ($i in $v1) { if (-not $i.Transform.Moving) { throw "piece $($i.Piece) is still: $($p.Notes -join ' ')" } }; Equal @($v1[0].Transform.Keys).Count 2; Equal @($v1[1].Transform.Keys).Count 3
        $k = @($v1[0].Transform.Keys); Equal $k[0].At 0; Equal $k[1].At 60; Equal $v1[0].Transform.CropL 0; Equal $v1[0].Transform.CropR 0
        $want = ConvertTo-ResolveTransform ([pscustomobject]@{ X = 300; Y = 0; W = 608; H = 1080 }) ([pscustomobject]@{ OutX = 0; OutY = 0; OutW = 1080; OutH = 1920 }) 1.776 1920 1080 1080 1920
        if ([Math]::Abs($k[0].Pan - $want.Pan) -gt 0.001 -or [Math]::Abs($k[0].Zoom - $want.Zoom) -gt 0.0001 -or [Math]::Abs($k[0].Tilt - $want.Tilt) -gt 0.01) { throw "first key is $($k[0].Zoom),$($k[0].Pan),$($k[0].Tilt), wanted $($want.Zoom),$($want.Pan),$($want.Tilt)" }
        if ([Math]::Abs($k[0].Zoom - $k[1].Zoom) -gt 1e-9) { throw 'the zoom moves' }; if ($k[1].Pan -ge $k[0].Pan) { throw 'the crop moved right, so the picture must move left (a smaller pan)' }
        $k2 = @($v1[1].Transform.Keys); if ($k2[1].At -le $k2[0].At -or $k2[2].At -le $k2[1].At) { throw 'the keys are not in order' }; Equal $k2[0].At 60; Equal $k2[2].At 150
        if (($p.Notes -join ' ') -notmatch 'MOVES as the clip maker') { throw 'the plan does not say it moves' }; if (($p.Notes -join ' ') -notmatch 'cannot set keyframes') { throw 'it does not say the script way cannot set keyframes' } }
    Check 'the timeline file carries the move as keyframes (position and scale) on the clip''s source clock, the same values as the plan' {
        $p = $script:rbPm; $w = Write-ClipTimelineFcpxml $p (Join-Path $script:rbOut 'moving.fcpxml'); if (-not $w.Ok) { throw $w.Why }; $r = Read-ClipTimelineFcpxml $w.Path; $pc = @($r.Pieces | Where-Object { $_.Lane -eq 0 }); Equal $pc.Count 2; Equal @($pc[0].Fcpx.Keys).Count 2; Equal @($pc[1].Fcpx.Keys).Count 3
        $pl = @($p.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }); for ($i = 0; $i -lt 2; $i++) { $ks = @($pc[$i].Fcpx.Keys); $pk = @($pl[$i].Transform.Keys)
            for ($j = 0; $j -lt $ks.Count; $j++) { Equal $ks[$j].Frame ($pl[$i].SrcIn + ($pk[$j].At - $pl[$i].At)); $c = ConvertFrom-FcpxTransform ([pscustomobject]@{ Scale = $ks[$j].Scale; PosX = $ks[$j].PosX; PosY = $ks[$j].PosY; TrimL = 0; TrimR = 0; TrimT = 0; TrimB = 0 }) $pl[$i].Transform.PanPx 1920 1080 1080 1920
                if ([Math]::Abs($c.Pan - $pk[$j].Pan) -gt 0.01 -or [Math]::Abs($c.Zoom - $pk[$j].Zoom) -gt 0.0005 -or [Math]::Abs($c.Tilt - $pk[$j].Tilt) -gt 0.01) { throw "piece $i key $j came back $($c.Zoom),$($c.Pan),$($c.Tilt)" } } } }
    if ($script:rbPy) {
        Check 'the script way sets the first value of a moving piece and puts a marker where the framing moves (it cannot set keyframes); the pieces are the same' {
            $d = Join-Path $script:rbOut 'moving.plan.json'; Save-TextSafe $d (ConvertTo-Json -InputObject (ConvertTo-ClipPlanDoc $script:rbPm '' '') -Depth 12); $a = Invoke-RbHelper @('--fake-build', $d, (Join-Path $script:rbOut 'calls-mv.json')); $l = ConvertFrom-RbJsonFile (Join-Path $script:rbOut 'calls-mv.json'); if (-not $a.ok) { throw $a.why }; Equal $a.moving 2
            $sp = @($l.calls | Where-Object { $_[0] -eq 'item' -and $_[1] -eq 'SetProperties' -and $_[2][0].PSObject.Properties['ZoomX'] } | ForEach-Object { $_[2][0] }); Equal $sp.Count 2; $v1 = @($script:rbPm.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' })
            for ($i = 0; $i -lt 2; $i++) { if ([Math]::Abs($sp[$i].Pan - $v1[$i].Transform.Keys[0].Pan) -gt 1e-9 -or [Math]::Abs($sp[$i].ZoomX - $v1[$i].Transform.Keys[0].Zoom) -gt 1e-9) { throw "piece $i is not set to its first key" } }
            $mk = @($l.calls | Where-Object { $_[1] -eq 'AddMarker' -and $_[2][2] -eq 'Framing moves' }); Equal $mk.Count 2; if ($mk[0][2][3] -notmatch 'sets only the first value') { throw 'the marker does not say so' }
            $ap = @($l.calls | Where-Object { $_[1] -eq 'AppendToTimeline' -and $_[2][0][0].mediaType -eq 1 }); Equal $ap.Count 2 }
    }
    $script:rbMv2 = New-RbClip 'moving2' 3840 1080 -Two
    Add-RbMotion $script:rbMv2 ([pscustomobject]@{ layout = 'mix'; people = 2; clock = 'seconds of the found clip'; kind = 'two-person follow'; frame = [pscustomobject]@{ w = 1080; h = 1920 }; push = @()
        points = (New-RbPoints @(@{ t = 0; panels = @(@(10, 100, 920, 840, 1.174, 0, 980), @(1000, 200, 880, 760, 1.227, 940, 980)) }, @{ t = 3; panels = @(@(60, 130, 920, 840, 1.174, 0, 980), @(1030, 220, 880, 760, 1.227, 940, 980)) }, @{ t = 6; panels = @(@(30, 100, 920, 840, 1.174, 0, 980), @(1000, 200, 880, 760, 1.227, 940, 980)) })) })
    Check 'two people moving: each face has its own keys on its own track, each layer cropped to the most its face ever shows' {
        $p = Get-ClipTimelinePlan $script:rbMv2.MetaFile $script:rbMv2.Clip; if (-not $p.Ok) { throw $p.Why }
        foreach ($tk in 'V1', 'V2') { $it = @($p.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq $tk })[0]; if (-not $it.Transform.Moving) { throw "$tk is still: $($p.Notes -join ' ')" }; if (@($it.Transform.Keys).Count -lt 2) { throw "$tk has no keys" } }
        $a = @($p.Items | Where-Object { $_.Track -eq 'V1' })[0].Transform; $b = @($p.Items | Where-Object { $_.Track -eq 'V2' })[0].Transform; $ca = ConvertFrom-ResolveTransform $a 3840 1080 1080 1920; $cb = ConvertFrom-ResolveTransform $b 3840 1080 1080 1920
        if ([Math]::Abs($ca.SrcX - 10) -gt 0.2 -or [Math]::Abs($ca.SrcW - 970) -gt 0.4) { throw "upper crop is $($ca.SrcX) wide $($ca.SrcW), wanted 10 and 970" }; if ([Math]::Abs($cb.SrcX - 1000) -gt 0.2 -or [Math]::Abs($cb.SrcW - 910) -gt 0.4) { throw "lower crop is $($cb.SrcX) wide $($cb.SrcW), wanted 1000 and 910" } }
    Check 'a still push (the slow push-in of a still picture) becomes keyframes from the layout''s own wide and tight crops' {
        $b = New-RbClip 'push' 1920 1080; Add-RbMotion $b ([pscustomobject]@{ layout = 'mix'; people = 1; clock = 'seconds of the found clip'; kind = 'still push'; frame = [pscustomobject]@{ w = 1080; h = 1920 }; points = @()
            push = @(, @([pscustomobject]@{ a = 0.0; b = 3.0; z0 = 1.0; z1 = 1.02 }, [pscustomobject]@{ a = 3.0; b = 6.0; z0 = 1.0; z1 = 1.03 })) })
        $p = Get-ClipTimelinePlan $b.MetaFile $b.Clip; if (-not $p.Ok) { throw $p.Why }; $it = @($p.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }); if (-not $it[0].Transform.Moving) { throw "not moving: $($p.Notes -join ' ')" }
        $k = @($it[1].Transform.Keys); $z = $k[-1].Zoom / $k[0].Zoom; if ([Math]::Abs($z - 1.03) -gt 0.001) { throw "the push is $z, wanted 1.03" } }
    Check 'key points for another number of people are not used (the plan says so and stays still)' {
        $b = New-RbClip 'wrongpeople' 1920 1080; Add-RbMotion $b ([pscustomobject]@{ layout = 'mix'; people = 2; kind = 'two-person follow'; points = @([pscustomobject]@{ t = 0; panels = @() }, [pscustomobject]@{ t = 1; panels = @() }); push = @() })
        $p = Get-ClipTimelinePlan $b.MetaFile $b.Clip; if (-not $p.Ok) { throw $p.Why }; if (($p.Notes -join ' ') -notmatch 'do not fit the layout') { throw 'it does not say' }; foreach ($i in @($p.Items | Where-Object { $_.Kind -eq 'picture' })) { if ($i.Transform.PSObject.Properties['Moving'] -and $i.Transform.Moving) { throw 'it moved' } } }
    Check 'the layout check works out a moving transform between its keys' {
        $t = [pscustomobject]@{ Zoom = 1.0; Pan = 0.0; Tilt = 0.0; Moving = $true; Keys = @([pscustomobject]@{ At = 0; Zoom = 1.0; Pan = 0.0; Tilt = 0.0 }, [pscustomobject]@{ At = 30; Zoom = 2.0; Pan = 30.0; Tilt = -6.0 }) }
        $m = Get-PlanTransformAt $t 15; if ([Math]::Abs($m.Zoom - 1.5) -gt 1e-9 -or [Math]::Abs($m.Pan - 15) -gt 1e-9 -or [Math]::Abs($m.Tilt + 3) -gt 1e-9) { throw "between the keys: $($m.Zoom),$($m.Pan),$($m.Tilt)" }; Equal (Get-PlanTransformAt $t 99).Zoom 2; Equal (Get-PlanTransformAt $t -5).Zoom 1 }

    Check 'the plan puts the pieces on the clip maker''s own frames: a cut that does not fall on a frame makes the piece before it and after it one frame longer, and the timeline''s places follow' {
        $b = New-RbClip 'fraccut' 1920 1080; $e = @(Read-ClipRecordEntries $b.MetaFile)[0]; $e.map_mix.cuts = @([pscustomobject]@{ from = 2.02; to = 3.02 }); Save-RbEntries $b.MetaFile @($e)
        $p = Get-ClipTimelinePlan $b.MetaFile $b.Clip; if (-not $p.Ok) { throw $p.Why }; $v = @($p.Items | Where-Object { $_.Kind -eq 'picture' -and $_.Track -eq 'V1' }); Equal $v.Count 2
        Equal $v[0].SrcIn 60; Equal $v[0].SrcOut 121; Equal $v[0].Dur 61; Equal $v[1].SrcIn 150; Equal $v[1].SrcOut 240; Equal $v[1].At 61; Equal $v[1].Dur 90; Equal $p.Frames 151
        $s = @($p.Items | Where-Object { $_.Kind -eq 'sound' }); Equal $s[1].At 61; Equal $s[1].SrcIn 150 }
    # ----- the layout check -----
    Check 'the layout check builds a still from the plan''s own numbers beside the clip''s finished frame, in the temp folder' {
        $fin = Join-Path $script:rbOne.Dir 'Formatted\2030-01-01 10-00-00 highlight 01 at 0-00-02 mix 9x16.mp4'; Invoke-RbFf @('-f', 'lavfi', '-i', 'testsrc=s=1080x1920:r=30:d=6', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', $fin)
        $r = New-ClipLayoutCheck $script:rbP1 $fin @(0.5, 3.0) (Join-Path $script:rbBase 'stills'); if (-not $r.Ok) { throw $r.Why }; Equal @($r.Files).Count 4; foreach ($f in $r.Files) { if ((Get-Item -LiteralPath $f).Length -lt 1000) { throw "$f is empty" } }
        $s = @(& (Join-Path (Split-Path $script:rbFf) 'ffprobe.exe') -v error -show_entries stream=width,height -of csv=p=0 $r.Files[0]); Equal ($s -join '') '1080,1920' }
}
Check 'the helper keeps its first way (a timeline file) and refuses a missing file in a sentence' {
    if (-not $script:rbPy) { return $true }; $a = Invoke-RbHelper @((Join-Path $script:rbBase 'nothing.fcpxml'), 'x'); if ($a.ok -or $a.why -notmatch 'not there') { throw ($a | ConvertTo-Json -Compress) }
    $a = Invoke-RbHelper @('--build', (Join-Path $script:rbBase 'nothing.json')); if ($a.ok -or $a.why -notmatch 'not there') { throw ($a | ConvertTo-Json -Compress) } }
Check 'nothing in this round starts, opens or drives Resolve by itself: the only place the helper is run for a build is -Via script, and it checks Resolve is open first' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Resolve-Build.ps1')); if ($t -notmatch "if \(-not \`$info\.Running\) \{ \`$o\.Why = 'DaVinci Resolve is not open") { throw 'the check is gone' }
    if ($t -match 'launch_resolve|Start-Process|Resolve\.exe') { throw 'something starts a program' } }
Remove-Item (Join-Path (Get-ClipTempDir) 'clipstudio-r2-tests') -Recurse -Force -ErrorAction SilentlyContinue
