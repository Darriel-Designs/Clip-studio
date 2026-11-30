# The clip editor's model (engine piece P11, 11-28): everything the editor knows about one FINISHED clip and everything it asks the clip maker to do, without a window.
# Moved out of the web route (Routes\editor.ps1), where it had been copied from the WPF editor (Clip-Editor.ps1); the WPF screen keeps its own copies for now (see
# the piece's report). Host-neutral: no WPF, no Windows-only call, no fixed folder but the app's own tools folder (and CLIP_SOUNDS_DIR in its place when set).
#
#   $script:EditorLayoutName / EditorNamePat / EditorSoundExt   the layout names, the finished clip's name pattern, the sound files' kinds (Clip-Editor.ps1:22, 736, 623)
#   Get-EditorSoundsDir         the sounds folder: CLIP_SOUNDS_DIR when set, else the app's tools\sounds (Clip-Editor.ps1:21)
#   Get-EditorSounds            the sound files in a folder, by name (Clip-Editor.ps1:623 Show-Library)
#   Read-EditorMeta             one clip's entry in its recording's clips.json (Clip-Editor.ps1:186-190 Read-Meta)
#   Get-EditorSeconds           a file's length as ffmpeg reports it (Clip-Editor.ps1:191-196 Get-Seconds)
#   Get-EditorSong              the song's name the record holds, for the title when no headline is written
#   Get-EditorModel             the clip as the editor opens it (Clip-Editor.ps1:743-768 Open-Clip, with its line-up guess for a clip made before its line-up was kept)
#   ConvertTo-EditorFin / Format-EditorTime / Get-EditorAskText   found-clip second -> finished-clip second, m:ss.s, what the AI editor is told (Clip-Editor.ps1:198-203, 147, 284-293)
#   Get-EditorStrip             the picture strip of the video track, kept in the temp folder (Clip-Editor.ps1:770-772)
#   Get-EditorCuesRequest / Get-EditorMakeRequest / Get-EditorAskRequest   the checked arguments of the three jobs (Clip-Editor.ps1:611-617, 781-803, 687-698)
#   Test-EditorScriptTakesStop / Get-EditorStopFile / Stop-EditorJob       Cancel through a stop file, for a script that takes -StopFile (engine list item 9)
# A request answers @{ Status = <http status>; Said = '<why not>' } when it refuses, else @{ Args = <the script's arguments>; Note = '<what it is>' }: the route turns the first into
# its refusal and starts the second. Nothing here starts a process.
# Dot-source after Common.ps1 (it loads it itself when that is not done). ASCII-only source.

if (-not (Get-Command Get-ClipFfmpeg -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }

$script:EditorInv = [Globalization.CultureInfo]::InvariantCulture
# Clip-Editor.ps1:22
$script:EditorLayoutName = @{ hook = 'Opening cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
# Clip-Editor.ps1:736 (the finished clip's name: <found clip> <layout> <W>x<H>)
$script:EditorNamePat = '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$'
$script:EditorSoundExt = '^\.(mp3|wav|m4a|ogg)$'

# ---------- the sounds ----------
# The sounds folder. CLIP_SOUNDS_DIR (engine list item 14) points every part of the app that reads the sounds at another folder; without it, the app's tools\sounds as today.
function Get-EditorSoundsDir {
    if ($env:CLIP_SOUNDS_DIR) { return [string]$env:CLIP_SOUNDS_DIR }
    return (Join-Path $script:ToolsDir 'sounds')
}
function Get-EditorSounds([string]$Dir = '') {
    if (-not $Dir) { $Dir = Get-EditorSoundsDir }
    if (-not (Test-Path -LiteralPath $Dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $Dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match $script:EditorSoundExt } | Sort-Object Name)
}
function Get-EditorSoundList([string]$Dir = '') { return @(Get-EditorSounds $Dir | ForEach-Object { [ordered]@{ Name = $_.Name; Base = $_.BaseName } }) }

# ---------- reading a clip ----------
function Read-EditorMeta([string]$Dir, [string]$Base) {
    $f = Join-Path $Dir 'clips.json'
    if (Test-Path -LiteralPath $f) { try { return (@((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $Base } | Select-Object -First 1) } catch { Add-SilentError $_ } }
    return $null
}
function Get-EditorSeconds([string]$Path) {
    $ff = Get-ClipFfmpeg; if (-not $ff) { return 0.0 }
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-i', $Path) 'Normal'
    $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)')
    if ($m.Success) { return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, $script:EditorInv) }
    return 0.0
}
# The song's name as the record holds it (the moment's song, else the entry's song), for the title when no headline is written (the audit, ruling 7). '' when none.
function Get-EditorSong($Entry) {
    if (-not $Entry) { return '' }
    foreach ($s in @($(if ($Entry.PSObject.Properties['moment'] -and $Entry.moment -and $Entry.moment.PSObject.Properties['song']) { $Entry.moment.song }), $(if ($Entry.PSObject.Properties['song']) { $Entry.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
function Get-EditorProp($o, [string]$k) { if ($o -and $o.PSObject.Properties[$k]) { return $o.$k }; return $null }
# Is this file named as a finished clip (<found clip> <layout> <W>x<H>)?
function Test-EditorClipName([string]$BaseName) { return [regex]::IsMatch($BaseName, $script:EditorNamePat) }

# The clip as the editor opens it: the same reading of clips.json, the same guess for a clip made before its line-up was recorded, the same Undo test as Clip-Editor.ps1.
# Seconds are seconds of the found clip (S0, E0, cuts, sound "at") or of the finished clip (T0, Dur, sound "atClip"), as today. $Rel is the page's name for the file.
function Get-EditorModel([IO.FileInfo]$File, [string]$Rel = '') {
    $made = $File
    $m = [regex]::Match($made.BaseName, $script:EditorNamePat); if (-not $m.Success) { return $null }
    $base = $m.Groups['base'].Value; $layout = $m.Groups['layout'].Value; $dir = Split-Path $made.DirectoryName; $src = Join-Path $dir "$base.mp4"
    $meta = Read-EditorMeta $dir $base
    $pv = $null; if ($meta) { $pv = Get-EditorProp $meta "prev_$layout"; if (-not $pv -or [string]$pv.file -ne $made.Name) { $pv = Get-EditorProp $meta 'prev' } }
    $undoOk = [bool]($pv -and ([string]$pv.file -eq $made.Name) -and (Test-Path -LiteralPath (Join-Path (Join-Path $made.DirectoryName 'Previous') $made.Name)))
    $dur = Get-EditorSeconds $made.FullName; $srcOk = Test-Path -LiteralPath $src; $srcDur = $(if ($srcOk) { Get-EditorSeconds $src } else { $dur })
    $payoff = $(if ($meta -and $null -ne (Get-EditorProp $meta 'payoff')) { [double]$meta.payoff } else { [Math]::Min(30.0, $srcDur / 2) })
    $mixFormats = @(); if ($meta -and (Get-EditorProp $meta 'mixFormats')) { $mixFormats = @($meta.mixFormats | ForEach-Object { [string]$_ }) }
    $hookShaped = ($layout -eq 'hook') -or (@('mix', 'alt') -contains $layout -and $mixFormats -contains 'hook')
    $mp = $(if ($meta) { Get-EditorProp $meta "map_$layout" } else { $null })
    $s0 = 0.0; $e0 = 0.0; $T0 = 0.0; $exact = $true; $baseCuts = @()
    if ($mp -and $null -ne $mp.s0) {
        $s0 = [double]$mp.s0; $e0 = [double]$mp.e; $T0 = [double]$mp.T0; $exact = $true
        $baseCuts = @($mp.cuts | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from } | ForEach-Object { [pscustomobject]@{ from = [double]$_.from; to = [double]$_.to } } | Sort-Object from)
    } elseif ($hookShaped) {
        $exact = $false; $wasted = $(if ($meta -and [string](Get-EditorProp $meta 'ending') -eq 'wasted') { 2.8 } else { 0.0 })
        $T0 = [Math]::Min(2.2, [Math]::Max(0.0, $payoff - 1.0)); if ($meta -and (Get-EditorProp $meta 'hookTease') -eq $false) { $T0 = 0.0 }
        $payAt = $null; $pm = [regex]::Match([string]$(if ($layout -eq 'hook') { Get-EditorProp $meta 'structure' } else { '' }), 'payoff at 0:(\d+)'); if ($pm.Success) { $payAt = [double]$pm.Groups[1].Value }
        $bridge = $(if ($meta -and (Get-EditorProp $meta 'bridgeSeconds')) { [double]$meta.bridgeSeconds } else { 14.0 })
        $s0 = [Math]::Max(0.0, $(if ($null -ne $payAt) { $payoff - ($payAt - $T0) } else { $payoff - $bridge })); $e0 = [Math]::Min($srcDur, $s0 + ($dur - $T0 - $wasted))
    } else { $exact = $true; $T0 = 0.0; $s0 = 0.0; $e0 = [Math]::Min($srcDur, $dur - $(if ($meta -and [string](Get-EditorProp $meta 'ending') -eq 'wasted') { 2.8 } else { 0.0 })) }
    $sounds = @()
    if ($meta -and (Get-EditorProp $meta 'sounds')) { $sounds = @($meta.sounds | ForEach-Object { $_ } | Where-Object { $_ -and ($null -ne $_.at -or $null -ne $_.atClip) } | ForEach-Object { [ordered]@{ at = $(if ($null -ne $_.at) { [double]$_.at } else { $null }); atClip = $(if ($null -ne $_.atClip) { [double]$_.atClip } else { $null }); file = [string]$_.file; volume = [double]$_.volume } }) }
    $title = $(if ($meta -and (Get-EditorProp $meta 'title')) { ([string]$meta.title).Trim() } else { '' })
    $song = Get-EditorSong $meta
    $at = ''; $am = [regex]::Match($base, ' at (?<at>[\d-]+)$'); if ($am.Success) { $p = @($am.Groups['at'].Value -split '-'); $at = $(if ($p.Count -eq 3 -and [int]$p[0] -eq 0) { "$([int]$p[1]):$($p[2])" } else { $p -join ':' }) }
    return [ordered]@{
        Rel = $Rel; Name = $made.Name; Base = $base; Layout = $layout; LayoutName = [string]$script:EditorLayoutName[$layout]
        Title = $title; Song = $song; At = $at; Shown = (Get-ClipShownName $meta $base -WithTime); HasRecord = [bool]$meta
        Dur = [Math]::Round($dur, 3); SrcDur = [Math]::Round($srcDur, 3); SrcOk = [bool]$srcOk
        S0 = $s0; E0 = $e0; T0 = $T0; MapExact = [bool]$exact; BaseCuts = @($baseCuts | ForEach-Object { [ordered]@{ from = [double]$_.from; to = [double]$_.to } })
        Payoff = $payoff; HookShaped = [bool]$hookShaped; Sounds = @($sounds); UndoOk = $undoOk
        AiFree = [bool]((Split-Path $dir -Leaf) -eq 'AI cuts' -and $layout -eq 'alt')
    }
}

# ---------- the clocks and the AI editor's text ----------
# Found-clip second -> finished-clip second, or $null when that moment is not in the clip (Clip-Editor.ps1:198-203 SrcToFin). $Model needs S0, E0, T0 and BaseCuts.
function ConvertTo-EditorFin($Model, [double]$t) {
    if ($t -lt $Model.S0 - 0.001 -or $t -gt $Model.E0 + 0.001) { return $null }
    $gone = 0.0
    foreach ($cu in @($Model.BaseCuts)) { if ($t -ge [double]$cu.to) { $gone += [double]$cu.to - [double]$cu.from } elseif ($t -gt [double]$cu.from) { return $null } }
    return $Model.T0 + $t - $Model.S0 - $gone
}
function Format-EditorTime([double]$Seconds) { $sec = $Seconds; if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return ('{0}:{1}' -f [int][Math]::Floor($sec / 60), ($sec % 60).ToString('00.0', $script:EditorInv)) }
# What the AI editor is told: each note at its moment on the clock it works in, in the finished clip's order (Clip-Editor.ps1:284-293 Get-MarkNotes, Get-AskText).
# $Marks: @{ at = <found-clip second or $null>; atClip = <finished-clip second or $null>; note }
function Get-EditorAskText($Model, $Marks) {
    $withFin = @($Marks | Where-Object { ([string]$_.note).Trim() } | ForEach-Object { $q = $(if ($null -ne $_.atClip) { [double]$_.atClip } else { ConvertTo-EditorFin $Model ([double]$_.at) }); [pscustomobject]@{ M = $_; Q = $q } })
    $notes = @($withFin | Sort-Object { if ($null -eq $_.Q) { 99999.0 } else { [double]$_.Q } })
    $lines = @('These notes were pinned to exact moments of the clip in the clip editor. Do each one at its moment: "here", "this" or "now" in a note means that moment.'); $k = 0
    foreach ($n in $notes) {
        $k++; $mk = $n.M; $q = $n.Q
        $where = $(if ($null -ne $mk.at) { "At second $(([double]$mk.at).ToString('0.0', $script:EditorInv)) of the source highlight$(if ($null -ne $q) { " ($(Format-EditorTime $q) into the finished clip)" } else { ' (a moment the finished clip does not show right now)' })" } else { "In the opening tease, $(Format-EditorTime ([double]$mk.atClip)) into the finished clip" })
        $lines += "$k. $where - $(([string]$mk.note).Trim())"
    }
    return ($lines -join "`n")
}

# ---------- the picture strip ----------
# 30 pictures across the clip, 64 px tall, in one row (Clip-Editor.ps1:770-772); kept in the temp folder by the file's name and time, so a remade clip gets a new strip.
# Answers the strip's path, or $null when none could be made (no ffmpeg, a clip under a second).
function Get-EditorStrip([IO.FileInfo]$File) {
    $dir = Join-Path (Join-Path ([IO.Path]::GetTempPath()) 'clip-review') 'strips'; [void](New-Item -ItemType Directory -Force $dir)
    $strip = Join-Path $dir ("{0}-{1}.jpg" -f ($File.BaseName -replace '[^\w\- ]', '_'), $File.LastWriteTimeUtc.Ticks)
    if (-not (Test-Path -LiteralPath $strip)) {
        $dur = Get-EditorSeconds $File.FullName; $ff = Get-ClipFfmpeg
        if ($dur -gt 1 -and $ff) { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $File.FullName, '-vf', "fps=$((30.0 / $dur).ToString('0.####', $script:EditorInv)),scale=-2:64,tile=30x1", '-frames:v', '1', '-update', '1', '-q:v', '5', $strip) 'Normal') }
    }
    if (-not (Test-Path -LiteralPath $strip)) { return $null }
    return $strip
}

# ---------- the jobs' arguments ----------
function Test-EditorNumber($v, [double]$min, [double]$max) {
    if ($null -eq $v -or $v -is [bool] -or $v -is [string]) { return $false }
    $d = 0.0; if (-not [double]::TryParse([string]$v, [Globalization.NumberStyles]::Float, $script:EditorInv, [ref]$d)) { try { $d = [double]$v } catch { return $false } }
    return (-not [double]::IsNaN($d) -and -not [double]::IsInfinity($d) -and $d -ge $min -and $d -le $max)
}
function New-EditorRefusal([int]$Status, [string]$Said) { return @{ Status = $Status; Said = $Said } }
# The caption lines of a clip whose found clip is there, as on every open today (Clip-Editor.ps1:611-617 Start-Listening): Get-ClipCues.ps1's arguments.
function Get-EditorCuesRequest([IO.FileInfo]$File, [string]$ResultFile) {
    $m = [regex]::Match($File.BaseName, $script:EditorNamePat); $src = Join-Path (Split-Path $File.DirectoryName) "$($m.Groups['base'].Value).mp4"
    if (-not (Test-Path -LiteralPath $src)) { return (New-EditorRefusal 409 'The found clip this was made from is gone.') }
    return @{ Args = @('-Path', $src, '-Out', $ResultFile); Note = "caption lines of $($File.Name)" }
}
# Make again with the edits, or go back to the previous version (Clip-Editor.ps1:781-803 Start-Make): Change-Clip.ps1's arguments. Every field of $Body is checked here;
# the edits go to "<ResultFile>.edits.json" for -EditsFile. $Body: { undo: true } | { edits: { cuts, captionCues?, sounds? }, start?, end? }.
function Get-EditorMakeRequest([IO.FileInfo]$File, $Body, [string]$ResultFile, [string]$SoundsDir = '') {
    $undo = ($Body.PSObject.Properties['undo'] -and $Body.undo -eq $true)
    $args2 = @('-File', $File.FullName, '-ResultFile', $ResultFile)
    if ($undo) {
        $mdl = Get-EditorModel $File; if (-not $mdl.UndoOk) { return (New-EditorRefusal 409 'There is no earlier version of this clip to go back to.') }
        return @{ Args = @($args2 + '-Undo'); Note = "previous version of $($File.Name)" }
    }
    $e = $Body.edits; if (-not $e -or $e -is [string] -or $e -is [array]) { return (New-EditorRefusal 400 'No edits were sent.') }
    $mdl = Get-EditorModel $File
    if (-not $mdl.SrcOk) { return (New-EditorRefusal 409 'The found clip is gone, so it cannot be made again.') }
    $lo = -60.0; $hi = [double]$mdl.SrcDur + 60.0
    $edits = [ordered]@{}
    if ($e.PSObject.Properties['captionCues']) {
        $cc = @($e.captionCues | ForEach-Object { $_ }); if ($cc.Count -gt 600) { return (New-EditorRefusal 400 'Too many caption lines.') }
        $out = @(); foreach ($c in $cc) {
            if (-not $c -or -not (Test-EditorNumber $c.start $lo $hi) -or -not (Test-EditorNumber $c.end $lo $hi) -or -not ($c.text -is [string])) { return (New-EditorRefusal 400 'A caption line is not a start, an end and its words.') }
            $t = ([string]$c.text).Trim(); if ($t.Length -gt 120) { return (New-EditorRefusal 400 'A caption line is over 120 characters.') }
            if ($t) { $out += [pscustomobject]@{ start = [double]$c.start; end = [double]$c.end; text = $t } }
        }
        $edits.captionCues = @($out)
    }
    if ($e.PSObject.Properties['sounds']) {
        $ss = @($e.sounds | ForEach-Object { $_ }); if ($ss.Count -gt 100) { return (New-EditorRefusal 400 'Too many sounds.') }
        $names = @(Get-EditorSounds $SoundsDir | ForEach-Object { $_.Name }); $out = @()
        foreach ($s in $ss) {
            if (-not $s -or -not ($s.file -is [string]) -or $names -notcontains [string]$s.file) { return (New-EditorRefusal 400 'A sound is not one of your sounds.') }
            if (-not (Test-EditorNumber $s.volume 0.1 2.0)) { return (New-EditorRefusal 400 'A sound''s volume is not a number from 0.1 to 2.') }
            if ($s.PSObject.Properties['atClip'] -and $null -ne $s.atClip) {
                if (-not (Test-EditorNumber $s.atClip 0 ([double]$mdl.Dur + 60))) { return (New-EditorRefusal 400 'A sound''s moment is outside the clip.') }
                $out += [pscustomobject]@{ atClip = [double]$s.atClip; file = [string]$s.file; volume = [double]$s.volume }
            } else {
                if (-not (Test-EditorNumber $s.at $lo $hi)) { return (New-EditorRefusal 400 'A sound''s moment is outside the clip.') }
                $out += [pscustomobject]@{ at = [double]$s.at; file = [string]$s.file; volume = [double]$s.volume }
            }
        }
        $edits.sounds = @($out)
    }
    $cl = @($e.cuts | ForEach-Object { $_ }); if ($cl.Count -gt 200) { return (New-EditorRefusal 400 'Too many cuts.') }
    $out = @(); foreach ($c in $cl) {
        if (-not $c -or -not (Test-EditorNumber $c.from $lo $hi) -or -not (Test-EditorNumber $c.to $lo $hi) -or [double]$c.to -le [double]$c.from) { return (New-EditorRefusal 400 'A cut is not a from and a later to.') }
        $out += [pscustomobject]@{ from = [double]$c.from; to = [double]$c.to }
    }
    $edits.cuts = @($out | Sort-Object { [double]$_.from })
    foreach ($pair in @(@('start', '-StartSecond'), @('end', '-EndSecond'))) {
        if ($Body.PSObject.Properties[$pair[0]] -and $null -ne $Body.($pair[0])) {
            if (-not (Test-EditorNumber $Body.($pair[0]) $lo $hi)) { return (New-EditorRefusal 400 "The $($pair[0]) is not a second of the found clip.") }
        }
    }
    $ef = "$ResultFile.edits.json"; [IO.File]::WriteAllText($ef, (ConvertTo-Json $edits -Depth 5), (New-Object Text.UTF8Encoding($false)))
    $args2 += @('-Remake', '-EditsFile', $ef)
    foreach ($pair in @(@('start', '-StartSecond'), @('end', '-EndSecond'))) {
        if ($Body.PSObject.Properties[$pair[0]] -and $null -ne $Body.($pair[0])) { $args2 += @($pair[1], ([double]$Body.($pair[0])).ToString('0.00', $script:EditorInv)) }
    }
    return @{ Args = @($args2); Note = "make again $($File.Name)" }
}
# The AI editor gets every marker that has a note (Clip-Editor.ps1:687-698 Start-AskJob): Change-Clip.ps1's arguments. $Marks: [{ at?, atClip?, note }].
function Get-EditorAskRequest([IO.FileInfo]$File, $Marks, [string]$ResultFile) {
    $mk = @($Marks | ForEach-Object { $_ }); if ($mk.Count -gt 40) { return (New-EditorRefusal 400 'Too many markers.') }
    $mdl = Get-EditorModel $File; $clean = @()
    foreach ($x in $mk) {
        if (-not $x -or -not ($x.note -is [string]) -or ([string]$x.note).Length -gt 300) { return (New-EditorRefusal 400 'A marker is not a moment and a note of up to 300 characters.') }
        $hasAt = $x.PSObject.Properties['at'] -and $null -ne $x.at; $hasClip = $x.PSObject.Properties['atClip'] -and $null -ne $x.atClip
        if ($hasAt -and -not (Test-EditorNumber $x.at -60 ([double]$mdl.SrcDur + 60))) { return (New-EditorRefusal 400 'A marker''s moment is outside the clip.') }
        if ($hasClip -and -not (Test-EditorNumber $x.atClip 0 ([double]$mdl.Dur + 1))) { return (New-EditorRefusal 400 'A marker''s moment is outside the clip.') }
        if (-not $hasAt -and -not $hasClip) { return (New-EditorRefusal 400 'A marker has no moment.') }
        $clean += [pscustomobject]@{ at = $(if ($hasAt) { [double]$x.at } else { $null }); atClip = $(if ($hasClip -and -not $hasAt) { [double]$x.atClip } else { $null }); note = [string]$x.note }
    }
    if (-not @($clean | Where-Object { ([string]$_.note).Trim() }).Count) { return (New-EditorRefusal 400 'Put a marker on the timeline and type what should change there first.') }
    if (-not $mdl.SrcOk) { return (New-EditorRefusal 409 'The found clip is gone, so it cannot be made again.') }
    return @{ Args = @('-File', $File.FullName, '-ResultFile', $ResultFile, '-Ask', (Get-EditorAskText $mdl $clean)); Note = "markers to the AI editor for $($File.Name)" }
}

# ---------- Cancel through a stop file (engine list item 9) ----------
# The clip maker's scripts are to take -StopFile <path> (engine piece P3): they look for that file between steps and while ffmpeg runs, and end "cancelled", their own ffmpeg
# with them. Until a script has that parameter, Cancel ends its process tree as today. This reads the script's own param block, so the answer follows the script.
function Test-EditorScriptTakesStop([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $false }
    $tok = $null; $err = $null
    try { $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tok, [ref]$err) } catch { Add-SilentError $_; return $false }
    if (-not $ast -or -not $ast.ParamBlock) { return $false }
    return [bool](@($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'StopFile' }).Count)
}
# The stop file of one job run: beside its result file, so the route needs to keep nothing else.
function Get-EditorStopFile([string]$ResultFile) { return "$ResultFile.stop" }
# Asks a running script to stop: writes its stop file and waits up to $WaitMs for it to end by itself. $true when it ended; $false when it is still running (the caller then
# ends its process tree). The stop file is removed afterwards either way.
function Stop-EditorJob([Diagnostics.Process]$Process, [string]$StopFile, [int]$WaitMs = 8000) {
    if (-not $Process) { return $true }
    $ended = $false
    try {
        if ($Process.HasExited) { return $true }
        [IO.File]::WriteAllText($StopFile, 'stop', (New-Object Text.UTF8Encoding($false)))
        try { $ended = [bool]$Process.WaitForExit($WaitMs) } catch { Add-SilentError $_ }
    } catch { Add-SilentError $_ }
    finally { try { if ($StopFile -and [IO.File]::Exists($StopFile)) { [IO.File]::Delete($StopFile) } } catch { Add-SilentError $_ } }
    return $ended
}
