# Routes for the clip editor (Web\pages\editor; today Clip-Editor.ps1). It edits a FINISHED clip: the page keeps every edit (trims, cuts, splits, caption lines, sounds,
# markers, 80 steps of undo) as page state, exactly as today, and only "Make the clip again", "Previous version" and "Send markers to the AI" change a file: each is a job
# running Change-Clip.ps1, the same script with the same arguments the WPF editor passes. Every word and number the page shows comes from here. Logic that lives only inside
# Clip-Editor.ps1 is copied in, marked "COPIED FROM". ASCII-only source. No Windows-only call of its own.
#   GET  /api/editor?clip=<rel>        the clip as the editor opens it (COPIED Open-Clip): lengths, how it lines up with its found clip, payoff, sounds, whether Undo can go back;
#                                       with no clip (or one that is not a finished clip), Clip = null and the empty state's words
#   GET  /api/editor/sounds            your sounds (the files in the sounds folder, COPIED Show-Library)
#   GET  /api/editor/sound?name=       one of those files, to hear it (Range, through Out-ClipFile); only a name the list holds
#   GET  /api/editor/strip?clip=<rel>  the picture strip of the video track (COPIED Open-Clip 770-772: one ffmpeg tile, kept in the temp folder by the file's time)
#   POST /api/editor/cues     { clip }                       a job: Get-ClipCues.ps1 (the caption lines saved with the clip, else what Whisper hears), as on every open today
#   POST /api/editor/make     { clip, undo } | { clip, edits: { cuts, captionCues?, sounds? }, start?, end? }   a job: Change-Clip.ps1 -Undo | -Remake -EditsFile [-StartSecond] [-EndSecond]
#   POST /api/editor/ask      { clip, marks: [{ at, atClip, note }] }   a job: Change-Clip.ps1 -Ask <the markers' notes, each at its moment> (the AI editor)
#   POST /api/editor/addsound { name, upload, part, parts, data }   "Add a file...": a sound file in parts of 45000 bytes (base64), each part a guarded POST under the
#                                       64 KB cap; the last part checks the file is a sound and puts it in the sounds folder (today a copy from the file dialog)
# Test mode only (-TestHooks): CLIPSTUDIO_WEB_SOUNDS_DIR points the sounds folder at a temp folder (today it is the app's tools\sounds, which no test may write), and
# "make" (unless CLIPSTUDIO_WEB_EDITOR_REAL=1) and "ask" (always) run Tests\Web-Editor-Standin.ps1 instead of Change-Clip.ps1: it records what it was asked and changes nothing.
# "Previous version" (-Undo) always runs the real script: it calls no AI and makes nothing new.

$script:EdInv = [Globalization.CultureInfo]::InvariantCulture
# COPIED FROM Clip-Editor.ps1:22
$script:EdLayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
# COPIED FROM Clip-Editor.ps1:736 (the finished clip's name: <found clip> <layout> <W>x<H>)
$script:EdNamePat = '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$'
$script:EdSoundExt = '^\.(mp3|wav|m4a|ogg)$'
$script:EdChunk = 45000          # bytes of a sound file in one addsound part (60000 characters of base64: under the action's 64 KB cap)
$script:EdSoundMax = 15MB

# The sounds folder: the app's tools\sounds (COPIED FROM Clip-Editor.ps1:21), or, in test mode only, the folder the test names.
function Get-EdSoundDir {
    if ($ClipShared.TestHooks -and $env:CLIPSTUDIO_WEB_SOUNDS_DIR) { return [string]$env:CLIPSTUDIO_WEB_SOUNDS_DIR }
    return (Join-Path $script:ToolsDir 'sounds')
}
# COPIED FROM Clip-Editor.ps1:623 (Show-Library): the sound files, by name
function Get-EdSounds {
    $d = Get-EdSoundDir
    if (-not (Test-Path -LiteralPath $d)) { return @() }
    return @(Get-ChildItem -LiteralPath $d -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match $script:EdSoundExt } | Sort-Object Name)
}
# COPIED FROM Clip-Editor.ps1:186-190 (Read-Meta)
function Read-EdMeta([string]$dir, [string]$base) {
    $f = Join-Path $dir 'clips.json'
    if (Test-Path -LiteralPath $f) { try { return (@((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $base } | Select-Object -First 1) } catch { Add-SilentError $_ } }
    return $null
}
# COPIED FROM Clip-Editor.ps1:191-196 (Get-Seconds): the length ffmpeg reports
function Get-EdSeconds([string]$f) {
    $ff = Get-ClipFfmpeg; if (-not $ff) { return 0.0 }
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-i', $f) 'Normal'
    $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)')
    if ($m.Success) { return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, $script:EdInv) }
    return 0.0
}
# The song's name as the record holds it (the moment's song, else the entry's song), for the title when no headline is written (the audit, ruling 7). '' when none.
function Get-EdSong($e) {
    if (-not $e) { return '' }
    foreach ($s in @($(if ($e.PSObject.Properties['moment'] -and $e.moment -and $e.moment.PSObject.Properties['song']) { $e.moment.song }), $(if ($e.PSObject.Properties['song']) { $e.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
function Get-EdProp($o, [string]$k) { if ($o -and $o.PSObject.Properties[$k]) { return $o.$k }; return $null }

# The clip as the editor opens it. COPIED FROM Clip-Editor.ps1:743-768 (Open-Clip): the same reading of clips.json, the same guess for a clip made before its line-up was
# recorded, the same Undo test. Seconds are seconds of the found clip (s0, e0, cuts, sound "at") or of the finished clip (T0, Dur, sound "atClip"), as today.
function Get-EdModel([IO.FileInfo]$made) {
    $m = [regex]::Match($made.BaseName, $script:EdNamePat); if (-not $m.Success) { return $null }
    $base = $m.Groups['base'].Value; $layout = $m.Groups['layout'].Value; $dir = Split-Path $made.DirectoryName; $src = Join-Path $dir "$base.mp4"
    $meta = Read-EdMeta $dir $base
    $pv = $null; if ($meta) { $pv = Get-EdProp $meta "prev_$layout"; if (-not $pv -or [string]$pv.file -ne $made.Name) { $pv = Get-EdProp $meta 'prev' } }
    $undoOk = [bool]($pv -and ([string]$pv.file -eq $made.Name) -and (Test-Path -LiteralPath (Join-Path (Join-Path $made.DirectoryName 'Previous') $made.Name)))
    $dur = Get-EdSeconds $made.FullName; $srcOk = Test-Path -LiteralPath $src; $srcDur = $(if ($srcOk) { Get-EdSeconds $src } else { $dur })
    $payoff = $(if ($meta -and $null -ne (Get-EdProp $meta 'payoff')) { [double]$meta.payoff } else { [Math]::Min(30.0, $srcDur / 2) })
    $mixFormats = @(); if ($meta -and (Get-EdProp $meta 'mixFormats')) { $mixFormats = @($meta.mixFormats | ForEach-Object { [string]$_ }) }
    $hookShaped = ($layout -eq 'hook') -or (@('mix', 'alt') -contains $layout -and $mixFormats -contains 'hook')
    $mp = $(if ($meta) { Get-EdProp $meta "map_$layout" } else { $null })
    $s0 = 0.0; $e0 = 0.0; $T0 = 0.0; $exact = $true; $baseCuts = @()
    if ($mp -and $null -ne $mp.s0) {
        $s0 = [double]$mp.s0; $e0 = [double]$mp.e; $T0 = [double]$mp.T0; $exact = $true
        $baseCuts = @($mp.cuts | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from } | ForEach-Object { [pscustomobject]@{ from = [double]$_.from; to = [double]$_.to } } | Sort-Object from)
    } elseif ($hookShaped) {
        $exact = $false; $wasted = $(if ($meta -and [string](Get-EdProp $meta 'ending') -eq 'wasted') { 2.8 } else { 0.0 })
        $T0 = [Math]::Min(2.2, [Math]::Max(0.0, $payoff - 1.0)); if ($meta -and (Get-EdProp $meta 'hookTease') -eq $false) { $T0 = 0.0 }
        $payAt = $null; $pm = [regex]::Match([string]$(if ($layout -eq 'hook') { Get-EdProp $meta 'structure' } else { '' }), 'payoff at 0:(\d+)'); if ($pm.Success) { $payAt = [double]$pm.Groups[1].Value }
        $bridge = $(if ($meta -and (Get-EdProp $meta 'bridgeSeconds')) { [double]$meta.bridgeSeconds } else { 14.0 })
        $s0 = [Math]::Max(0.0, $(if ($null -ne $payAt) { $payoff - ($payAt - $T0) } else { $payoff - $bridge })); $e0 = [Math]::Min($srcDur, $s0 + ($dur - $T0 - $wasted))
    } else { $exact = $true; $T0 = 0.0; $s0 = 0.0; $e0 = [Math]::Min($srcDur, $dur - $(if ($meta -and [string](Get-EdProp $meta 'ending') -eq 'wasted') { 2.8 } else { 0.0 })) }
    $sounds = @()
    if ($meta -and (Get-EdProp $meta 'sounds')) { $sounds = @($meta.sounds | ForEach-Object { $_ } | Where-Object { $_ -and ($null -ne $_.at -or $null -ne $_.atClip) } | ForEach-Object { [ordered]@{ at = $(if ($null -ne $_.at) { [double]$_.at } else { $null }); atClip = $(if ($null -ne $_.atClip) { [double]$_.atClip } else { $null }); file = [string]$_.file; volume = [double]$_.volume } }) }
    $title = $(if ($meta -and (Get-EdProp $meta 'title')) { ([string]$meta.title).Trim() } else { '' })
    $song = Get-EdSong $meta
    $at = ''; $am = [regex]::Match($base, ' at (?<at>[\d-]+)$'); if ($am.Success) { $p = @($am.Groups['at'].Value -split '-'); $at = $(if ($p.Count -eq 3 -and [int]$p[0] -eq 0) { "$([int]$p[1]):$($p[2])" } else { $p -join ':' }) }
    return [ordered]@{
        Rel = (Get-RelPath $made.FullName); Name = $made.Name; Base = $base; Layout = $layout; LayoutName = [string]$script:EdLayoutName[$layout]
        Title = $title; Song = $song; At = $at; HasRecord = [bool]$meta
        Dur = [Math]::Round($dur, 3); SrcDur = [Math]::Round($srcDur, 3); SrcOk = [bool]$srcOk
        S0 = $s0; E0 = $e0; T0 = $T0; MapExact = [bool]$exact; BaseCuts = @($baseCuts | ForEach-Object { [ordered]@{ from = [double]$_.from; to = [double]$_.to } })
        Payoff = $payoff; HookShaped = [bool]$hookShaped; Sounds = @($sounds); UndoOk = $undoOk
        AiFree = [bool]((Split-Path $dir -Leaf) -eq 'AI cuts' -and $layout -eq 'alt')
    }
}
function Get-EdSoundList { return @(Get-EdSounds | ForEach-Object { [ordered]@{ Name = $_.Name; Base = $_.BaseName } }) }
# A finished clip named by the page, as the engine lists it (Resolve-ClipFile), with the editor's own name test.
function Resolve-EdClip([string]$rel) {
    $f = Resolve-ClipFile $rel; if (-not $f) { return $null }
    if (-not [regex]::IsMatch($f.BaseName, $script:EdNamePat)) { return $null }
    return $f
}
function Test-EdNumber($v, [double]$min, [double]$max) {
    if ($null -eq $v -or $v -is [bool] -or $v -is [string]) { return $false }
    $d = 0.0; if (-not [double]::TryParse([string]$v, [Globalization.NumberStyles]::Float, $script:EdInv, [ref]$d)) { try { $d = [double]$v } catch { return $false } }
    return (-not [double]::IsNaN($d) -and -not [double]::IsInfinity($d) -and $d -ge $min -and $d -le $max)
}
function Get-EdTempFile([string]$what, [string]$ext = '.json') { return (Join-Path ([IO.Path]::GetTempPath()) ("clipstudio-web-editor-$what-" + [Guid]::NewGuid().ToString('N') + $ext)) }
# The editor's one job at a time on a clip (today $script:job): a make, an undo or an ask on the same clip refuse each other.
function Test-EdBusy([string]$key) {
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -in 'editor.make', 'editor.ask' -and $j.Key -eq $key) { Update-ClipJobState $j; if ($j.State -eq 'running') { return $true } } }
    return $false
}
# In test mode the stand-in answers for Change-Clip.ps1 (see the top of this file).
function Get-EdChangeScript([bool]$Ask, [bool]$Undo) {
    if ($ClipShared.TestHooks -and -not $Undo -and ($Ask -or $env:CLIPSTUDIO_WEB_EDITOR_REAL -ne '1')) { return 'Tests/Web-Editor-Standin.ps1' }
    return 'Change-Clip.ps1'
}

# COPIED FROM Clip-Editor.ps1:198-203 (SrcToFin) and 147 (Fmt), for the ask text: found-clip second -> finished-clip second, or $null when that moment is not in the clip.
function ConvertTo-EdFin($mdl, [double]$t) {
    if ($t -lt $mdl.S0 - 0.001 -or $t -gt $mdl.E0 + 0.001) { return $null }
    $gone = 0.0
    foreach ($cu in @($mdl.BaseCuts)) { if ($t -ge [double]$cu.to) { $gone += [double]$cu.to - [double]$cu.from } elseif ($t -gt [double]$cu.from) { return $null } }
    return $mdl.T0 + $t - $mdl.S0 - $gone
}
function Format-EdTime([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return ('{0}:{1}' -f [int][Math]::Floor($sec / 60), ($sec % 60).ToString('00.0', $script:EdInv)) }
# COPIED FROM Clip-Editor.ps1:284-293 (Get-MarkNotes, Get-AskText): what the AI editor is told, each note at its moment on the clock it works in.
function Get-EdAskText($mdl, $marks) {
    $withFin = @($marks | Where-Object { ([string]$_.note).Trim() } | ForEach-Object { $q = $(if ($null -ne $_.atClip) { [double]$_.atClip } else { ConvertTo-EdFin $mdl ([double]$_.at) }); [pscustomobject]@{ M = $_; Q = $q } })
    $notes = @($withFin | Sort-Object { if ($null -eq $_.Q) { 99999.0 } else { [double]$_.Q } })
    $lines = @('These notes were pinned to exact moments of the clip in the clip editor. Do each one at its moment: "here", "this" or "now" in a note means that moment.'); $k = 0
    foreach ($n in $notes) {
        $k++; $mk = $n.M; $q = $n.Q
        $where = $(if ($null -ne $mk.at) { "At second $(([double]$mk.at).ToString('0.0', $script:EdInv)) of the source highlight$(if ($null -ne $q) { " ($(Format-EdTime $q) into the finished clip)" } else { ' (a moment the finished clip does not show right now)' })" } else { "In the opening tease, $(Format-EdTime ([double]$mk.atClip)) into the finished clip" })
        $lines += "$k. $where - $(([string]$mk.note).Trim())"
    }
    return ($lines -join "`n")
}

# ---------- reading ----------
Register-ClipRoute -Method GET -Page editor -Path '/api/editor' -Handler {
    param($R)
    $rel = Get-ClipQuery $R 'clip'
    $f = $(if ($rel) { Resolve-EdClip $rel } else { $null })
    $clip = $null; if ($f) { $clip = Get-EdModel $f }
    Out-ClipJson ([ordered]@{ Clip = $clip; Asked = [string]$rel; Found = [bool]$clip; Sounds = @(Get-EdSoundList); SoundDir = (Split-Path (Get-EdSoundDir) -Leaf) })
}
Register-ClipRoute -Method GET -Page editor -Path '/api/editor/sounds' -Handler { param($R) Out-ClipJson @(Get-EdSoundList) }
Register-ClipRoute -Method GET -Page editor -Path '/api/editor/sound' -Handler {
    param($R)
    $n = [string](Get-ClipQuery $R 'name')
    $f = @(Get-EdSounds | Where-Object { [string]::Equals($_.Name, $n, $script:PathCmp) }) | Select-Object -First 1
    if (-not $f) { return (Out-ClipError 404 'Not one of your sounds.') }
    Out-ClipFile $f.FullName
}
# COPIED FROM Clip-Editor.ps1:770-772: 30 pictures across the clip, 64 px tall, in one row; kept by the file's name and time, so a remade clip gets a new strip.
Register-ClipRoute -Method GET -Page editor -Path '/api/editor/strip' -Handler {
    param($R)
    $f = Resolve-EdClip ([string](Get-ClipQuery $R 'clip')); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    $dir = Join-Path (Join-Path ([IO.Path]::GetTempPath()) 'clip-review') 'strips'; [void](New-Item -ItemType Directory -Force $dir)
    $strip = Join-Path $dir ("{0}-{1}.jpg" -f ($f.BaseName -replace '[^\w\- ]', '_'), $f.LastWriteTimeUtc.Ticks)
    if (-not (Test-Path -LiteralPath $strip)) {
        $dur = Get-EdSeconds $f.FullName; $ff = Get-ClipFfmpeg
        if ($dur -gt 1 -and $ff) { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $f.FullName, '-vf', "fps=$((30.0 / $dur).ToString('0.####', $script:EdInv)),scale=-2:64,tile=30x1", '-frames:v', '1', '-update', '1', '-q:v', '5', $strip) 'Normal') }
    }
    if (-not (Test-Path -LiteralPath $strip)) { return (Out-ClipError 404 'No picture strip could be made of this clip.') }
    Out-ClipFile $strip
}

# ---------- jobs ----------
# COPIED FROM Clip-Editor.ps1:611-617 (Start-Listening): the caption lines, on every open of a clip whose found clip is there
Register-ClipJob -Page editor -Name cues -Key { param($Body) [string]$Body.clip } -Start {
    param($Body)
    $f = Resolve-EdClip ([string]$Body.clip); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    $m = [regex]::Match($f.BaseName, $script:EdNamePat); $src = Join-Path (Split-Path $f.DirectoryName) "$($m.Groups['base'].Value).mp4"
    if (-not (Test-Path -LiteralPath $src)) { return (Out-ClipError 409 'The found clip this was made from is gone.') }
    $res = Get-EdTempFile 'cues'
    $r = Start-ClipChild 'Get-ClipCues.ps1' @('-Path', $src, '-Out', $res)
    $r.ResultFile = $res; $r.Note = "caption lines of $($f.Name)"; return $r
} -Progress { param($Job) 'Listening to the clip for what is said.' }

# COPIED FROM Clip-Editor.ps1:781-803 (Start-Make): make again with the edits, or go back to the previous version
Register-ClipJob -Page editor -Name make -Key { param($Body) [string]$Body.clip } -Start {
    param($Body)
    $f = Resolve-EdClip ([string]$Body.clip); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    if (Test-EdBusy ([string]$Body.clip)) { return (Out-ClipError 409 'Already working on this.') }
    $undo = ($Body.PSObject.Properties['undo'] -and $Body.undo -eq $true)
    $res = Get-EdTempFile 'make'
    $args2 = @('-File', $f.FullName, '-ResultFile', $res)
    if ($undo) {
        $mdl = Get-EdModel $f; if (-not $mdl.UndoOk) { return (Out-ClipError 409 'There is no earlier version of this clip to go back to.') }
        $args2 += '-Undo'; $note = "previous version of $($f.Name)"
    } else {
        $e = $Body.edits; if (-not $e -or $e -is [string] -or $e -is [array]) { return (Out-ClipError 400 'No edits were sent.') }
        $mdl = Get-EdModel $f
        if (-not $mdl.SrcOk) { return (Out-ClipError 409 'The found clip is gone, so it cannot be made again.') }
        $lo = -60.0; $hi = [double]$mdl.SrcDur + 60.0
        $edits = [ordered]@{}
        if ($e.PSObject.Properties['captionCues']) {
            $cc = @($e.captionCues | ForEach-Object { $_ }); if ($cc.Count -gt 600) { return (Out-ClipError 400 'Too many caption lines.') }
            $out = @(); foreach ($c in $cc) {
                if (-not $c -or -not (Test-EdNumber $c.start $lo $hi) -or -not (Test-EdNumber $c.end $lo $hi) -or -not ($c.text -is [string])) { return (Out-ClipError 400 'A caption line is not a start, an end and its words.') }
                $t = ([string]$c.text).Trim(); if ($t.Length -gt 120) { return (Out-ClipError 400 'A caption line is over 120 characters.') }
                if ($t) { $out += [pscustomobject]@{ start = [double]$c.start; end = [double]$c.end; text = $t } }
            }
            $edits.captionCues = @($out)
        }
        if ($e.PSObject.Properties['sounds']) {
            $ss = @($e.sounds | ForEach-Object { $_ }); if ($ss.Count -gt 100) { return (Out-ClipError 400 'Too many sounds.') }
            $names = @(Get-EdSounds | ForEach-Object { $_.Name }); $out = @()
            foreach ($s in $ss) {
                if (-not $s -or -not ($s.file -is [string]) -or $names -notcontains [string]$s.file) { return (Out-ClipError 400 'A sound is not one of your sounds.') }
                if (-not (Test-EdNumber $s.volume 0.1 2.0)) { return (Out-ClipError 400 'A sound''s volume is not a number from 0.1 to 2.') }
                if ($s.PSObject.Properties['atClip'] -and $null -ne $s.atClip) {
                    if (-not (Test-EdNumber $s.atClip 0 ([double]$mdl.Dur + 60))) { return (Out-ClipError 400 'A sound''s moment is outside the clip.') }
                    $out += [pscustomobject]@{ atClip = [double]$s.atClip; file = [string]$s.file; volume = [double]$s.volume }
                } else {
                    if (-not (Test-EdNumber $s.at $lo $hi)) { return (Out-ClipError 400 'A sound''s moment is outside the clip.') }
                    $out += [pscustomobject]@{ at = [double]$s.at; file = [string]$s.file; volume = [double]$s.volume }
                }
            }
            $edits.sounds = @($out)
        }
        $cl = @($e.cuts | ForEach-Object { $_ }); if ($cl.Count -gt 200) { return (Out-ClipError 400 'Too many cuts.') }
        $out = @(); foreach ($c in $cl) {
            if (-not $c -or -not (Test-EdNumber $c.from $lo $hi) -or -not (Test-EdNumber $c.to $lo $hi) -or [double]$c.to -le [double]$c.from) { return (Out-ClipError 400 'A cut is not a from and a later to.') }
            $out += [pscustomobject]@{ from = [double]$c.from; to = [double]$c.to }
        }
        $edits.cuts = @($out | Sort-Object { [double]$_.from })
        $ef = "$res.edits.json"; [IO.File]::WriteAllText($ef, (ConvertTo-Json $edits -Depth 5), (New-Object Text.UTF8Encoding($false)))
        $args2 += @('-Remake', '-EditsFile', $ef)
        foreach ($pair in @(@('start', '-StartSecond'), @('end', '-EndSecond'))) {
            if ($Body.PSObject.Properties[$pair[0]] -and $null -ne $Body.($pair[0])) {
                if (-not (Test-EdNumber $Body.($pair[0]) $lo $hi)) { return (Out-ClipError 400 "The $($pair[0]) is not a second of the found clip.") }
                $args2 += @($pair[1], ([double]$Body.($pair[0])).ToString('0.00', $script:EdInv))
            }
        }
        $note = "make again $($f.Name)"
    }
    $r = Start-ClipChild (Get-EdChangeScript $false $undo) $args2
    $r.ResultFile = $res; $r.Note = $note; return $r
} -Progress { param($Job) $(if ($Job.Note -like 'previous version*') { 'Going back to the earlier version.' } else { 'Making the clip again with your edits.' }) }

# COPIED FROM Clip-Editor.ps1:687-698 (Start-AskJob): the AI editor gets every marker that has a note
Register-ClipJob -Page editor -Name ask -Key { param($Body) [string]$Body.clip } -Start {
    param($Body)
    $f = Resolve-EdClip ([string]$Body.clip); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    if (Test-EdBusy ([string]$Body.clip)) { return (Out-ClipError 409 'Already working on this.') }
    $mk = @($Body.marks | ForEach-Object { $_ }); if ($mk.Count -gt 40) { return (Out-ClipError 400 'Too many markers.') }
    $mdl = Get-EdModel $f; $clean = @()
    foreach ($x in $mk) {
        if (-not $x -or -not ($x.note -is [string]) -or ([string]$x.note).Length -gt 300) { return (Out-ClipError 400 'A marker is not a moment and a note of up to 300 characters.') }
        $hasAt = $x.PSObject.Properties['at'] -and $null -ne $x.at; $hasClip = $x.PSObject.Properties['atClip'] -and $null -ne $x.atClip
        if ($hasAt -and -not (Test-EdNumber $x.at -60 ([double]$mdl.SrcDur + 60))) { return (Out-ClipError 400 'A marker''s moment is outside the clip.') }
        if ($hasClip -and -not (Test-EdNumber $x.atClip 0 ([double]$mdl.Dur + 1))) { return (Out-ClipError 400 'A marker''s moment is outside the clip.') }
        if (-not $hasAt -and -not $hasClip) { return (Out-ClipError 400 'A marker has no moment.') }
        $clean += [pscustomobject]@{ at = $(if ($hasAt) { [double]$x.at } else { $null }); atClip = $(if ($hasClip -and -not $hasAt) { [double]$x.atClip } else { $null }); note = [string]$x.note }
    }
    if (-not @($clean | Where-Object { ([string]$_.note).Trim() }).Count) { return (Out-ClipError 400 'Put a marker on the timeline and type what should change there first.') }
    if (-not $mdl.SrcOk) { return (Out-ClipError 409 'The found clip is gone, so it cannot be made again.') }
    $res = Get-EdTempFile 'ask'
    $r = Start-ClipChild (Get-EdChangeScript $true $false) @('-File', $f.FullName, '-ResultFile', $res, '-Ask', (Get-EdAskText $mdl $clean))
    $r.ResultFile = $res; $r.Note = "markers to the AI editor for $($f.Name)"; return $r
} -Progress { param($Job) 'The AI editor is reading your markers and changing the clip.' }

# ---------- adding a sound file (COPIED FROM Clip-Editor.ps1:630-633, the file dialog's copy, in parts) ----------
function Test-EdSoundBytes([string]$path, [string]$ext) {
    $fs = [IO.File]::OpenRead($path); try { $h = New-Object byte[] 12; $n = $fs.Read($h, 0, 12) } finally { $fs.Dispose() }
    if ($n -lt 12) { return $false }
    $a = [Text.Encoding]::ASCII
    switch ($ext) {
        '.wav' { return ($a.GetString($h, 0, 4) -eq 'RIFF' -and $a.GetString($h, 8, 4) -eq 'WAVE') }
        '.ogg' { return ($a.GetString($h, 0, 4) -eq 'OggS') }
        '.m4a' { return ($a.GetString($h, 4, 4) -eq 'ftyp') }
        '.mp3' { return ($a.GetString($h, 0, 3) -eq 'ID3' -or ($h[0] -eq 0xFF -and ($h[1] -band 0xE0) -eq 0xE0)) }
    }
    return $false
}
Register-ClipRoute -Method POST -Page editor -Path '/api/editor/addsound' -MaxBody 65536 -Handler {
    param($R)
    $b = $R.Body
    $name = [string]$b.name; $up = [string]$b.upload
    if (-not $name -or $name.Length -gt 120 -or $name -ne [IO.Path]::GetFileName($name) -or $name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or $name.Contains('\') -or $name.Contains('/') -or $name.Contains(':') -or $name.StartsWith('.')) { return (Out-ClipError 400 'Not a file name.') }
    $ext = [IO.Path]::GetExtension($name).ToLower(); if ($ext -notmatch $script:EdSoundExt) { return (Out-ClipError 400 'A sound is an mp3, wav, m4a or ogg file.') }
    if ($up -cnotmatch '^[0-9a-f]{32}$') { return (Out-ClipError 400 'Not an upload.') }
    $maxParts = [int][Math]::Ceiling($script:EdSoundMax / $script:EdChunk)
    if (-not ($b.part -is [int] -or $b.part -is [long]) -or -not ($b.parts -is [int] -or $b.parts -is [long]) -or $b.parts -lt 1 -or $b.parts -gt $maxParts -or $b.part -lt 0 -or $b.part -ge $b.parts) { return (Out-ClipError 400 'Not a part of a sound file up to 15 MB.') }
    $bytes = $null; try { $bytes = [Convert]::FromBase64String([string]$b.data) } catch { return (Out-ClipError 400 'The part is not base64.') }
    if ($bytes.Length -lt 1 -or $bytes.Length -gt $script:EdChunk -or ($b.part -lt $b.parts - 1 -and $bytes.Length -ne $script:EdChunk)) { return (Out-ClipError 400 'A part is 45000 bytes (the last one up to that).') }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "clipstudio-web-sound-$up.part"
    $done = Use-ClipLock {
        $have = $(if (Test-Path -LiteralPath $tmp) { (Get-Item -LiteralPath $tmp).Length } else { 0L })
        if ($have -ne [long]$b.part * $script:EdChunk) { return (Out-ClipError 409 'A part came out of order. Add the file again.') }
        $fs = [IO.File]::Open($tmp, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::None); try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
        return $null
    }
    if ($done) { return $done }
    if ($b.part -lt $b.parts - 1) { return (Out-ClipDone "received part $($b.part + 1) of $($b.parts) of the sound $name" @{ Part = $b.part; Parts = $b.parts }) }
    try {
        if (-not (Test-EdSoundBytes $tmp $ext)) { return (Out-ClipError 400 "That file is not a $($ext.Substring(1)) sound. Nothing was added.") }
        $dir = Get-EdSoundDir; [void](New-Item -ItemType Directory -Force $dir)
        $to = Join-Path $dir $name; $was = Test-Path -LiteralPath $to
        Copy-Item -LiteralPath $tmp -Destination $to -Force
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    Out-ClipDone "added the sound $name to your sounds ($(if ($was) { 'replaced the one of that name; ' })$(Split-Path $dir -Leaf), $((Get-Item -LiteralPath $to).Length) bytes)" @{ Name = $name; Sounds = @(Get-EdSoundList) }
}
