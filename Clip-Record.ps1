# The clip record: one saved record per clip, kept INSIDE the clip's entry in clips.json under the key "record".
# Nothing is copied into it that the entry already holds (the pieces, why this moment, the layout, the graphics and the mix
# stay in their own fields; Get-ClipRecord shows them together and says which field each part comes from).
# Written ONLY through these functions, which save through Update-ClipMeta (Common.ps1), so nobody can overwrite anybody.
#
#   record = {
#     v: 1, rev: <whole number, +1 on every write>,
#     made: 'yyyy-MM-dd HH:mm:ss', how: 'new' | 'from disk',
#     source: { recording: '<recording file name>', size: <bytes|null>, modified: '<time>|null',
#               foundClip: '<found clip file name>', foundSize: <bytes|null>, foundModified: '<time>|null' },
#     fps: <number|null>, fpsHow: 'measured' | 'not measured',
#     audioOffset: <seconds|null>, audioOffsetHow: 'measured' | 'not measured',    # picture start minus sound start, from the file's own start times
#     profile: 'song reaction short' | 'gameplay short',
#     options: { },                                                                  # effects turned on for THIS clip; empty = none
#     stage: 'found' | 'designed' | 'built' | 'his notes' | 'approved' | 'rendered' | 'posted',
#     stageWhen, stageBy: 'the app' | 'you' | 'read from disk', stageWhy,
#     stages: [ { stage, when, by, why, hisWord } ],                                 # every change, oldest first
#     versions: [ { name, layout, made, notes: [ { when, by, text } ] } ],
#     built: [ { file, layout, made, size, rev, app, foundClip: { name, size, modified }, settingsSha1, hisWord } ],
#     numbers: { likes, saves, shares, views, when, by },                            # typed in after posting; null = empty
#     notFilled: [ '<one plain sentence for each thing that could not be filled>' ]
#   }
#
# The stage is set by these functions and never guessed: found (the entry and its found clip are there), designed (the moment
# has pieces AND a written headline), built (the clip maker finished a version), his notes (a note of his was added to a
# version), approved (only with his word: a W-number or what he said), rendered (a make done after approval, with his word),
# posted (read from posted-from.json, or set when saved to post). From disk it is posted, else built, else designed or found:
# NEVER approved or rendered, because no word of his is on record; notFilled says so.
#
# The render rule (Convert-Clip.ps1 asks Test-ClipMakeAllowed first): no record, no make; an approved, rendered or posted clip
# is made again only with his word, and then as a NEW VERSION beside the old (" v1", " v2" before the extension).
# No window, no ffmpeg except to read two numbers off a recording, nothing leaves the PC. ASCII-only source.
# Dot-source after Common.ps1 (it loads Common.ps1 itself when that is not done). This file has no parameters of its own.

if (-not (Get-Command Update-ClipMeta -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }

$script:ClipStageNames = @('found', 'designed', 'built', 'his notes', 'approved', 'rendered', 'posted')
$script:ClipRecordLayouts = 'hook|gameplay|story|fill|fit|mix|alt|captioned'
$script:ClipRecordNoPage = $false      # set while many records are written at once: the page is then written once, at the end
$script:ClipRecordFacts = @{}

function Get-ClipRecordNow { return (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }
function Format-ClipRecordTime($Time) { if ($null -eq $Time) { return $null }; return ([datetime]$Time).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }
function Set-ClipRecProp($Object, [string]$Name, $Value) { $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }

# Everything that reads and then writes the record holds the one lock Update-ClipMeta uses (a named mutex can be taken again by the thread that holds it).
function Invoke-ClipRecordLocked([scriptblock]$Body) {
    $mx = New-Object Threading.Mutex($false, 'ClipStudioClipNotes'); $got = $false
    try {
        try { $got = $mx.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $got = $true }
        if (-not $got) { throw 'The clip notes are busy with something else. Nothing was changed; try again in a moment.' }
        return (& $Body)
    } finally { if ($got) { try { $mx.ReleaseMutex() } catch { Add-SilentError $_ } }; $mx.Dispose() }
}
function Read-ClipRecordEntries([string]$MetaFile) {
    if (-not $MetaFile -or -not [IO.File]::Exists($MetaFile)) { return @() }
    try { return @((Get-Content -LiteralPath $MetaFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_; return @() }
}
function Get-ClipEntry([string]$MetaFile, [string]$ClipBase) {
    return (@(Read-ClipRecordEntries $MetaFile) | Where-Object { [string]$_.clip -eq $ClipBase } | Select-Object -First 1)
}
function Get-ClipHasRecord($Entry) { return [bool]($Entry -and $Entry.PSObject.Properties['record'] -and $Entry.record -and $Entry.record.PSObject.Properties['stage'] -and [string]$Entry.record.stage) }

# ---------- reading what is on disk ----------
function Find-ClipRecordingFile([string]$ClipsDir, [string]$Hint = '') {
    try {
        $dir = Split-Path (Split-Path $ClipsDir -Parent) -Parent
        if ($Hint) {
            if ([IO.File]::Exists($Hint)) { return (Get-Item -LiteralPath $Hint) }
            if ($dir) { $p = Join-Path $dir (Split-Path $Hint -Leaf); if ([IO.File]::Exists($p)) { return (Get-Item -LiteralPath $p) } }
        }
        if (-not $dir -or -not [IO.Directory]::Exists($dir)) { return $null }
        $name = Split-Path $ClipsDir -Leaf
        return (@(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue) | Where-Object { $_.BaseName -eq $name -and $_.Extension -match '^\.(mp4|mkv|mov|flv|ts|m4v|avi|webm)$' } | Select-Object -First 1)
    } catch { Add-SilentError $_; return $null }
}
# The picture rate and the sound offset of a file, read with ffprobe. Offset = when the picture starts minus when the sound starts
# (the GTA case: a picture that starts 0.091 s after its sound reads +0.091). Nothing is guessed: what cannot be read stays $null and Why says so.
function Get-ClipRecordingFacts($File) {
    $o = [pscustomobject]@{ Fps = $null; Offset = $null; Why = @() }
    if (-not $File) { $o.Why = @('there is no file to read them from'); return $o }
    $ck = "$($File.FullName)|$($File.Length)|$($File.LastWriteTimeUtc.Ticks)"; if ($script:ClipRecordFacts.ContainsKey($ck)) { return $script:ClipRecordFacts[$ck] }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    try {
        $ff = Get-ClipFfmpeg; $probe = $null; if ($ff) { $probe = Join-Path (Split-Path $ff) (Get-ClipToolName 'ffprobe') }
        if (-not $probe -or -not (Test-Path -LiteralPath $probe)) { $o.Why = @('the video tool (ffmpeg) is not on this PC') }
        else {
            $txt = (@(& $probe -v error -show_entries stream=codec_type,r_frame_rate,start_time -of json $File.FullName) -join "`n")
            $j = $txt | ConvertFrom-Json; $vs = @($j.streams | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1); $as = @($j.streams | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1)
            $why = @()
            if ($vs.Count -and [string]$vs[0].r_frame_rate -match '^(\d+)/(\d+)$' -and [int]$Matches[2] -gt 0) { $o.Fps = [Math]::Round([int]$Matches[1] / [double][int]$Matches[2], 3) } else { $why += 'the picture rate could not be read' }
            $vt = 0.0; $at = 0.0
            if ($vs.Count -and $as.Count -and [double]::TryParse([string]$vs[0].start_time, [Globalization.NumberStyles]::Float, $inv, [ref]$vt) -and [double]::TryParse([string]$as[0].start_time, [Globalization.NumberStyles]::Float, $inv, [ref]$at)) { $o.Offset = [Math]::Round($vt - $at, 3) }
            elseif (-not $as.Count) { $why += 'the file has no sound' } else { $why += 'the start times of the picture and the sound could not be read' }
            $o.Why = @($why)
        }
    } catch { Add-SilentError $_; $o.Why = @("it could not be read ($($_.Exception.Message))") }
    $script:ClipRecordFacts[$ck] = $o; return $o
}
# Finished versions of one clip in its Formatted folder: "<clip> <layout> <shape>.mp4", and from a re-make of an approved clip "<clip> <layout> <shape> v<N>.mp4".
function Get-ClipFinishedFiles([string]$ClipsDir, [string]$ClipBase) {
    $fm = Join-Path $ClipsDir 'Formatted'; if (-not [IO.Directory]::Exists($fm)) { return @() }
    $rx = '^' + [regex]::Escape($ClipBase) + ' (?<l>' + $script:ClipRecordLayouts + ') \d+x\d+(?: v(?<n>\d+))?$'; $out = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $fm -File -Filter '*.mp4' -ErrorAction SilentlyContinue)) {
        $m = [regex]::Match($f.BaseName, $rx); if (-not $m.Success) { continue }
        $out += [pscustomobject]@{ Path = $f.FullName; Name = $f.Name; Layout = $m.Groups['l'].Value; Version = $(if ($m.Groups['n'].Success) { [int]$m.Groups['n'].Value } else { 0 }); Made = $f.LastWriteTime; Length = $f.Length }
    }
    return @($out | Sort-Object Made)
}
function Get-ClipPostedFrom([string]$ClipsDir, [string]$ClipBase) {
    try {
        $pf = Join-Path (Join-Path (Split-Path $ClipsDir -Parent) 'Posted') 'posted-from.json'; if (-not [IO.File]::Exists($pf)) { return $null }
        $m = Get-Content -LiteralPath $pf -Raw -Encoding UTF8 | ConvertFrom-ClipJson; if (-not $m) { return $null }
        $here = [IO.Path]::GetFullPath($ClipsDir).TrimEnd('\', '/')
        foreach ($p in $m.PSObject.Properties) {
            $v = $p.Value; if (-not $v -or [string]$v.clip -ne $ClipBase -or -not [string]$v.dir) { continue }
            if ([IO.Path]::GetFullPath([string]$v.dir).TrimEnd('\', '/') -ieq $here) { return [pscustomobject]@{ Name = [string]$p.Name; Saved = ([string]$v.saved -replace 'T', ' ') } }
        }
    } catch { Add-SilentError $_ }
    return $null
}
function Test-ClipEntryDesigned($Entry) {
    $pieces = 0; if ($Entry.PSObject.Properties['moment'] -and $Entry.moment) { $pieces = @($Entry.moment.pieces | ForEach-Object { $_ } | Where-Object { $_ }).Count }
    $written = ([string]$Entry.title).Trim().Length -gt 0 -and -not ($Entry.PSObject.Properties['needsHeadline'] -and $Entry.needsHeadline -eq $true)
    return [bool]($pieces -gt 0 -and $written)
}
# Where the clip stands. $FromDisk: also look at the finished files and the saved-to-post list (a record being made for a clip that already has a history).
function Get-ClipDerivedStage($Entry, [string]$ClipsDir, [bool]$FromDisk) {
    $base = [string]$Entry.clip; $o = [pscustomobject]@{ Stage = 'found'; When = (Get-ClipRecordNow); Why = 'The clip was found and its notes are kept; nothing more is on record.' }
    $posted = $null; $fin = @(); if ($FromDisk) { $posted = Get-ClipPostedFrom $ClipsDir $base; $fin = @(Get-ClipFinishedFiles $ClipsDir $base) }
    if ($posted) { $o.Stage = 'posted'; $o.Why = 'A copy of it was saved as ready to post.'; if ($posted.Saved) { $o.When = $posted.Saved } }
    elseif ($fin.Count) { $o.Stage = 'built'; $o.Why = "A finished version of it is on disk ($($fin.Count) in all)."; $o.When = (Format-ClipRecordTime $fin[-1].Made) }
    elseif (Test-ClipEntryDesigned $Entry) { $o.Stage = 'designed'; $o.Why = 'Its moment has its pieces and a written headline; nothing has been made from it yet.' }
    return $o
}

# ---------- the record ----------
function New-ClipRecordObject([string]$MetaFile, $Entry, [string]$How, [string]$Recording) {
    $clipsDir = Split-Path $MetaFile -Parent; $base = [string]$Entry.clip; $fromDisk = ($How -eq 'from disk'); $nf = New-Object Collections.ArrayList
    $recFile = Find-ClipRecordingFile $clipsDir $Recording
    $foundPath = Join-Path $clipsDir ($base + '.mp4'); $found = $null; if ([IO.File]::Exists($foundPath)) { $found = Get-Item -LiteralPath $foundPath }
    if (-not $recFile) { [void]$nf.Add('The recording is not on this PC, so its size and time are not on record.') }
    if (-not $found) { [void]$nf.Add('The found clip is not on this PC, so its size and time are not on record.') }
    $src = if ($recFile) { $recFile } else { $found }
    $facts = Get-ClipRecordingFacts $src
    $whyAll = @($facts.Why); $whyO = @($facts.Why | Where-Object { $_ -notmatch 'picture rate' })
    if ($null -eq $facts.Fps) { [void]$nf.Add("The picture rate was not measured: $(if ($whyAll.Count) { $whyAll -join '; ' } else { 'the file could not be read' }).") }
    if ($null -eq $facts.Offset) { [void]$nf.Add("The sound offset was not measured: $(if ($whyO.Count) { $whyO -join '; ' } else { 'the file could not be read' }).") }
    if ($src -and -not $recFile) { [void]$nf.Add('The picture rate and sound offset were read from the found clip, because the recording is not on this PC.') }
    $profile = 'gameplay short'; $uf = Join-Path $clipsDir 'understanding.json'
    if ([IO.File]::Exists($uf)) { try { $u = Get-Content -LiteralPath $uf -Raw -Encoding UTF8 | ConvertFrom-ClipJson; if ($u -and $u.PSObject.Properties['songs']) { $profile = 'song reaction short' } } catch { Add-SilentError $_; [void]$nf.Add('What was understood of the recording could not be read, so the kind of clip (gameplay or song reaction) is not known; it is set to gameplay.') } }
    $st = Get-ClipDerivedStage $Entry $clipsDir $fromDisk; $by = $(if ($fromDisk) { 'read from disk' } else { 'the app' })
    $versions = @(); if ($fromDisk) { $versions = @(Get-ClipFinishedFiles $clipsDir $base | ForEach-Object { [pscustomobject][ordered]@{ name = $_.Name; layout = $_.Layout; made = (Format-ClipRecordTime $_.Made); notes = @() } }) }
    if ($fromDisk) {
        [void]$nf.Add('It is not on record whether you approved this clip, so it is not marked approved. Say so (with your word) and it is.')
        if ($st.Stage -in 'built', 'posted') { [void]$nf.Add('What the finished version was made from was not kept before this record, so there is no build stamp for it.') }
    }
    $rec = [ordered]@{
        v = 1; rev = 1; made = (Get-ClipRecordNow); how = $How
        source = [pscustomobject][ordered]@{ recording = $(if ($recFile) { [string]$recFile.Name } elseif ($Recording) { (Split-Path $Recording -Leaf) } else { (Split-Path $clipsDir -Leaf) }); size = $(if ($recFile) { [int64]$recFile.Length } else { $null }); modified = $(if ($recFile) { Format-ClipRecordTime $recFile.LastWriteTime } else { $null })
                                          foundClip = ($base + '.mp4'); foundSize = $(if ($found) { [int64]$found.Length } else { $null }); foundModified = $(if ($found) { Format-ClipRecordTime $found.LastWriteTime } else { $null }) }
        fps = $facts.Fps; fpsHow = $(if ($null -ne $facts.Fps) { 'measured' } else { 'not measured' })
        audioOffset = $facts.Offset; audioOffsetHow = $(if ($null -ne $facts.Offset) { 'measured' } else { 'not measured' })
        profile = $profile; options = [pscustomobject]@{}
        stage = $st.Stage; stageWhen = $st.When; stageBy = $by; stageWhy = $st.Why
        stages = @([pscustomobject][ordered]@{ stage = $st.Stage; when = $st.When; by = $by; why = $st.Why; hisWord = $null })
        versions = @($versions); built = @()
        numbers = [pscustomobject][ordered]@{ likes = $null; saves = $null; shares = $null; views = $null; when = $null; by = $null }
        notFilled = @($nf)
    }
    return [pscustomobject]$rec
}
# Every write goes through here: the record is read, changed by the script block, its rev goes up by one, and it is saved through Update-ClipMeta.
function Edit-ClipRecord([string]$MetaFile, [string]$ClipBase, [scriptblock]$Change) {
    $r = Invoke-ClipRecordLocked {
        $en = Get-ClipEntry $MetaFile $ClipBase
        if (-not $en) { throw "There is no clip called ""$ClipBase"" on file, so nothing was changed." }
        if (-not (Get-ClipHasRecord $en)) { throw 'This clip has no record yet, so nothing was changed.' }
        $rc = $en.record; [void](& $Change $rc $en)
        Set-ClipRecProp $rc 'rev' ([int]$rc.rev + 1)
        Update-ClipMeta $MetaFile $ClipBase @{ record = $rc } -OnlyIfExists
        return $rc
    }
    Update-LibraryPageAfterWrite $MetaFile
    return $r
}
function Add-ClipRecordStageEntry($Rec, [string]$Stage, [string]$By, [string]$Why, [string]$HisWord = '') {
    $when = Get-ClipRecordNow
    Set-ClipRecProp $Rec 'stage' $Stage; Set-ClipRecProp $Rec 'stageWhen' $when; Set-ClipRecProp $Rec 'stageBy' $By; Set-ClipRecProp $Rec 'stageWhy' $Why
    Set-ClipRecProp $Rec 'stages' (@($Rec.stages) + @([pscustomobject][ordered]@{ stage = $Stage; when = $when; by = $By; why = $Why; hisWord = $(if ($HisWord.Trim()) { $HisWord.Trim() } else { $null }) }))
}

# Makes the record for a clip that has an entry in clips.json and none yet. -How 'new': the clip was just found (stage found or designed).
# -How 'from disk': the clip already has a history (stage posted, built, designed or found; never approved or rendered). A clip that has a record is left as it is.
function New-ClipRecord([string]$MetaFile, [string]$ClipBase, [string]$How = 'new', [string]$Recording = '') {
    if ($How -notin 'new', 'from disk') { throw "How a record was made is 'new' or 'from disk', not ""$How""." }
    $r = Invoke-ClipRecordLocked {
        $en = Get-ClipEntry $MetaFile $ClipBase
        if (-not $en) { throw "There is no clip called ""$ClipBase"" on file, so no record was made." }
        if (Get-ClipHasRecord $en) { return $en.record }
        $rc = New-ClipRecordObject $MetaFile $en $How $Recording
        Update-ClipMeta $MetaFile $ClipBase @{ record = $rc } -OnlyIfExists
        return $rc
    }
    Update-LibraryPageAfterWrite $MetaFile
    return $r
}
# A record for every entry in every recording's clips.json that has none, read from disk. Returns how many were made.
function Add-MissingClipRecords([string]$Folder = '') {
    if (-not $Folder) { $Folder = Get-RecordingFolder }
    $n = 0; $was = $script:ClipRecordNoPage; $script:ClipRecordNoPage = $true
    try {
        foreach ($mf in @(Get-ClipMetaFiles $Folder)) {
            foreach ($e in @(Read-ClipRecordEntries $mf | Where-Object { [string]$_.clip -and -not (Get-ClipHasRecord $_) })) {
                try { [void](New-ClipRecord $mf ([string]$e.clip) 'from disk'); $n++ } catch { Add-SilentError $_ }
            }
        }
    } finally { $script:ClipRecordNoPage = $was }
    if ($n) { Update-LibraryPageForFolder $Folder }
    return $n
}

# The record and, beside it, every part of the clip's plan with the field it lives in (so nothing is kept twice).
function Get-ClipRecord([string]$MetaFile, [string]$ClipBase) {
    $en = Get-ClipEntry $MetaFile $ClipBase; if (-not $en -or -not (Get-ClipHasRecord $en)) { return $null }
    $parts = New-Object Collections.ArrayList
    $add = { param([string]$name, [string]$from, $value) [void]$parts.Add([pscustomobject]@{ Name = $name; From = $from; Value = $value }) }
    $mo = $null; if ($en.PSObject.Properties['moment']) { $mo = $en.moment }
    & $add 'pieces' 'moment.pieces' $(if ($mo) { @($mo.pieces | ForEach-Object { $_ }) } else { @() })
    & $add 'cuts' 'moment.cuts' $(if ($mo) { @($mo.cuts | ForEach-Object { $_ }) } else { @() })
    & $add 'why this moment' 'moment' $mo
    foreach ($p in $en.PSObject.Properties) {
        if ($p.Name -eq 'picture') { & $add 'layout: the picture' 'picture' $p.Value }
        elseif ($p.Name -like 'drawn_*') { & $add "layout and graphics: $($p.Name.Substring(6))" $p.Name $p.Value }
        elseif ($p.Name -like 'level_*') { & $add "mix: sound level, $($p.Name.Substring(6))" $p.Name $p.Value }
    }
    foreach ($g in 'title', 'song', 'lyrics') { if ($en.PSObject.Properties[$g]) { & $add "graphics: $g" $g $en.$g } }
    & $add 'mix' 'fixed levelling; starSwears' ([pscustomobject]@{ levelling = '-14 LUFS, peaks at or under -1.5 dBTP (fixed)'; starSwears = $(if ($en.PSObject.Properties['starSwears']) { $en.starSwears } else { 'on unless settings.json turns it off' }) })
    return [pscustomobject]@{ Clip = $ClipBase; Record = $en.record; Parts = @($parts) }
}

# ---------- the render rule ----------
# Convert-Clip.ps1 asks this before it makes anything. Allowed: whether the make may go ahead. NewVersion: it may, but only as a new version beside
# the old files (the clip is approved, rendered or posted and he gave his word). Refusal: ONE plain sentence for the person, or ''.
function Test-ClipMakeAllowed([string]$MetaFile, [string]$ClipBase, [string]$HisWord = '') {
    $o = [pscustomobject]@{ Allowed = $false; NewVersion = $false; Stage = ''; Refusal = '' }
    $en = $null; try { $en = Get-ClipEntry $MetaFile $ClipBase } catch { Add-SilentError $_ }
    if (-not (Get-ClipHasRecord $en)) { $o.Refusal = 'This clip has no record yet, so it was not made. Open the Library and it is given one.'; return $o }
    $o.Stage = [string]$en.record.stage
    if ($o.Stage -in 'approved', 'rendered', 'posted') {
        if (-not $HisWord -or -not $HisWord.Trim()) { $o.Refusal = 'This clip is approved, so it is not made again without your word.'; return $o }
        $o.Allowed = $true; $o.NewVersion = $true; return $o
    }
    $o.Allowed = $true; return $o
}
# The next version number for a clip in its Formatted folder: one more than the highest " v<N>" any of its files carries (1 when there is none).
function Get-ClipNextVersion([string]$FormattedDir, [string]$ClipBase) {
    $hi = 0; if (-not [IO.Directory]::Exists($FormattedDir)) { return 1 }
    $rx = '^' + [regex]::Escape($ClipBase) + ' (?:' + $script:ClipRecordLayouts + ') \d+x\d+ v(\d+)(?:\.| check )'
    foreach ($f in @(Get-ChildItem -LiteralPath $FormattedDir -File -ErrorAction SilentlyContinue)) { $m = [regex]::Match($f.Name, $rx); if ($m.Success -and [int]$m.Groups[1].Value -gt $hi) { $hi = [int]$m.Groups[1].Value } }
    return ($hi + 1)
}
# "<stem> v<N>": the name (no extension) of a finished file made as a new version. With no number given it is the first not taken for that stem. A number
# whose name is taken by any file (the clip, its check pictures, its timeline file) is refused, so an earlier file is never opened for writing.
function Get-ClipVersionName([string]$FormattedDir, [string]$Stem, [int]$Number = 0) {
    $taken = { param([int]$n) $nm = "$Stem v$n"; return [bool]((Test-Path -LiteralPath $FormattedDir) -and @(Get-ChildItem -LiteralPath $FormattedDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $nm -or $_.Name.StartsWith("$nm.") -or $_.Name.StartsWith("$nm ") }).Count) }
    if ($Number -le 0) { $Number = 1; while (& $taken $Number) { $Number++ } }
    elseif (& $taken $Number) { throw "A file called ""$Stem v$Number"" is already there, so it is not written over." }
    return "$Stem v$Number"
}

# ---------- what a make leaves on the record ----------
function Get-ClipAppVersion { try { $p = Join-Path $PSScriptRoot 'VERSION'; if ([IO.File]::Exists($p)) { return ([IO.File]::ReadAllText($p)).Trim() } } catch { Add-SilentError $_ }; return $null }
# The build stamp for one finished version, and the stage: built, or rendered when the clip was approved (or rendered) and he gave his word. A clip
# that is already posted stays posted. Returns the record.
function Add-ClipRecordBuild([string]$MetaFile, [string]$ClipBase, [string]$File, [string]$Layout, [string]$HisWord = '', [string]$SettingsFile = '') {
    if (-not $SettingsFile -and $script:SettingsFile) { $SettingsFile = [string]$script:SettingsFile }
    $clipsDir = Split-Path $MetaFile -Parent; $fi = Get-Item -LiteralPath $File
    $found = $null; $fp = Join-Path $clipsDir ($ClipBase + '.mp4'); if ([IO.File]::Exists($fp)) { $found = Get-Item -LiteralPath $fp }
    $sha = $null; if ($SettingsFile -and [IO.File]::Exists($SettingsFile)) { try { $sha = (Get-FileHash -LiteralPath $SettingsFile -Algorithm SHA1).Hash.ToLower() } catch { Add-SilentError $_ } }
    $app = Get-ClipAppVersion; $word = $HisWord.Trim()
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        $when = Get-ClipRecordNow
        $stamp = [pscustomobject][ordered]@{ file = $fi.Name; layout = $Layout; made = (Format-ClipRecordTime $fi.LastWriteTime); size = [int64]$fi.Length; rev = ([int]$rc.rev + 1); app = $app
            foundClip = [pscustomobject][ordered]@{ name = $(if ($found) { $found.Name } else { $ClipBase + '.mp4' }); size = $(if ($found) { [int64]$found.Length } else { $null }); modified = $(if ($found) { Format-ClipRecordTime $found.LastWriteTime } else { $null }) }
            settingsSha1 = $sha; hisWord = $(if ($word) { $word } else { $null }) }
        Set-ClipRecProp $rc 'built' (@($rc.built) + @($stamp))
        if (-not @($rc.versions | Where-Object { [string]$_.name -eq $fi.Name })) { Set-ClipRecProp $rc 'versions' (@($rc.versions) + @([pscustomobject][ordered]@{ name = $fi.Name; layout = $Layout; made = $when; notes = @() })) }
        $was = [string]$rc.stage
        if ($was -in 'approved', 'rendered' -and $word) { Add-ClipRecordStageEntry $rc 'rendered' 'the app' "Made again after approval, on your word, as a new version ($($fi.Name))." $word }
        elseif ($was -ne 'posted' -and $was -ne 'built') { Add-ClipRecordStageEntry $rc 'built' 'the app' "A finished version was made ($($fi.Name))." }
        elseif ($was -eq 'posted' -and $word) { Add-ClipRecordStageEntry $rc 'posted' 'the app' "Made again on your word, as a new version ($($fi.Name)); the clip stays posted." $word }
    })
}
# A note of his against one finished version (by its file name). The clip goes to "his notes" unless it is already approved, rendered or posted.
function Add-ClipRecordNote([string]$MetaFile, [string]$ClipBase, [string]$Version, [string]$Text, [string]$By = 'you') {
    if (-not $Text -or -not $Text.Trim()) { throw 'There is nothing in the note, so nothing was saved.' }
    $want = [string]$Version; if ($want -and -not $want.EndsWith('.mp4')) { $want += '.mp4' }; $note = $Text.Trim()
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        $vs = @($rc.versions); $v = $vs | Where-Object { [string]$_.name -eq $want } | Select-Object -First 1
        if (-not $v) { throw "No version called ""$Version"" is on record for this clip, so the note was not saved." }
        $when = Get-ClipRecordNow
        Set-ClipRecProp $v 'notes' (@($v.notes) + @([pscustomobject][ordered]@{ when = $when; by = $By; text = $note }))
        Set-ClipRecProp $rc 'versions' @($vs)
        if ([string]$rc.stage -notin 'approved', 'rendered', 'posted') { Add-ClipRecordStageEntry $rc 'his notes' $By "A note was added to $want." }
    })
}
# Sets the stage by hand. approved and rendered need his word (a W-number or what he said), else it throws one plain sentence and changes nothing.
function Set-ClipRecordStage([string]$MetaFile, [string]$ClipBase, [string]$Stage, [string]$By = 'you', [string]$Why = '', [string]$HisWord = '') {
    if ($Stage -notin $script:ClipStageNames) { throw "There is no stage called ""$Stage"". The stages are $($script:ClipStageNames -join ', '). Nothing was changed." }
    if ($By -notin 'the app', 'you', 'read from disk') { throw "Who set the stage is 'the app', 'you' or 'read from disk', not ""$By"". Nothing was changed." }
    if ($Stage -in 'approved', 'rendered' -and (-not $HisWord -or -not $HisWord.Trim())) { throw "A clip is marked $Stage only with your word (a W-number or what you said). Nothing was changed." }
    $why2 = $(if ($Why.Trim()) { $Why.Trim() } else { "Set to $Stage." })
    return (Edit-ClipRecord $MetaFile $ClipBase { param($rc, $en) Add-ClipRecordStageEntry $rc $Stage $By $why2 $HisWord })
}
function ConvertTo-ClipNumber($Value, [string]$Label) {
    if ($null -eq $Value) { return $null }
    $bad = "$Label must be a whole number, 0 or more (like 120), or empty. ""$Value"" is not."
    if ($Value -is [string]) { $t = $Value.Trim(); if ($t -eq '') { return $null }; if ($t -notmatch '^\d{1,12}$') { throw $bad }; return [int64]$t }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [int16] -or $Value -is [byte]) { if ([int64]$Value -lt 0) { throw $bad }; return [int64]$Value }
    if ($Value -is [double] -or $Value -is [decimal] -or $Value -is [single]) { if ($Value -lt 0 -or $Value -ne [Math]::Floor($Value)) { throw $bad }; return [int64]$Value }
    throw $bad
}
# The numbers after posting, typed in by him: likes, saves, shares, views. '' or $null empties one. Anything that is not a whole number of 0 or more is refused, and nothing is changed.
function Set-ClipRecordNumbers([string]$MetaFile, [string]$ClipBase, [hashtable]$Numbers, [string]$By = 'you') {
    $labels = @{ likes = 'Likes'; saves = 'Saves'; shares = 'Shares'; views = 'Views' }; $new = @{}
    foreach ($k in @($Numbers.Keys)) {
        $kk = ([string]$k).ToLower(); if (-not $labels.ContainsKey($kk)) { throw "There is no number called ""$k"". The numbers are likes, saves, shares and views. Nothing was changed." }
        $new[$kk] = ConvertTo-ClipNumber $Numbers[$k] $labels[$kk]
    }
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        $nu = $rc.numbers; if (-not $nu) { $nu = [pscustomobject][ordered]@{ likes = $null; saves = $null; shares = $null; views = $null; when = $null; by = $null } }
        foreach ($k in $new.Keys) { Set-ClipRecProp $nu $k $new[$k] }
        $any = [bool](@('likes', 'saves', 'shares', 'views' | Where-Object { $null -ne $nu.$_ }).Count)
        Set-ClipRecProp $nu 'when' $(if ($any) { Get-ClipRecordNow } else { $null }); Set-ClipRecProp $nu 'by' $(if ($any) { $By } else { $null })
        Set-ClipRecProp $rc 'numbers' $nu
    })
}

# ---------- the library ----------
# Every recording's clips.json under a recordings folder (Highlights\<recording>\clips.json), or the one folder given when it holds a clips.json itself.
function Get-ClipMetaFiles([string]$Folder) {
    $hl = Get-HighlightsRoot (Join-Path $Folder 'x.mp4'); $out = @()      # the Highlights folder beside the recordings, as Common.ps1 names it
    if ([IO.Directory]::Exists($hl)) { foreach ($d in @(Get-ChildItem -LiteralPath $hl -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'Posted' } | Sort-Object Name)) { $mf = Join-Path $d.FullName 'clips.json'; if ([IO.File]::Exists($mf)) { $out += $mf } } }
    elseif ([IO.File]::Exists((Join-Path $Folder 'clips.json'))) { $out += (Join-Path $Folder 'clips.json') }
    return @($out)
}
function Get-LibraryRows([string]$Folder = '') {
    if (-not $Folder) { $Folder = Get-RecordingFolder }
    $rows = @()
    foreach ($mf in @(Get-ClipMetaFiles $Folder)) {
        $clipsDir = Split-Path $mf -Parent
        foreach ($e in @(Read-ClipRecordEntries $mf)) {
            if (-not (Get-ClipHasRecord $e)) { continue }
            $r = $e.record; $base = [string]$e.clip
            $changes = @([string]$r.stageWhen) + @($r.built | ForEach-Object { [string]$_.made }) + @($r.versions | ForEach-Object { $_.notes | ForEach-Object { if ($_) { [string]$_.when } } })
            $last = (@($changes | Where-Object { $_ } | Sort-Object) | Select-Object -Last 1)
            $fin = @(Get-ClipFinishedFiles $clipsDir $base | Sort-Object Made | Select-Object -Last 1)
            $num = { param([string]$n) if ($r.numbers -and $null -ne $r.numbers.$n -and "$($r.numbers.$n)" -ne '') { return [int64]$r.numbers.$n } else { return $null } }
            $recName = [IO.Path]::GetFileNameWithoutExtension([string]$r.source.recording); if (-not $recName) { $recName = Split-Path $clipsDir -Leaf }
            $headline = ([string]$e.title).Trim(); if (-not $headline -or ($e.PSObject.Properties['needsHeadline'] -and $e.needsHeadline -eq $true)) { $headline = 'not written' }
            $rows += [pscustomobject]@{ Recording = $recName; Clip = $base; Title = $headline; Stage = [string]$r.stage; StageWhen = [string]$r.stageWhen; StageBy = [string]$r.stageBy; LastChange = [string]$last
                Likes = (& $num 'likes'); Saves = (& $num 'saves'); Shares = (& $num 'shares'); Views = (& $num 'views')
                Finished = $(if ($fin.Count) { [string]$fin[0].Path } else { $null }); FinishedName = $(if ($fin.Count) { [string]$fin[0].Name } else { $null }); Versions = @($r.versions).Count; MetaFile = $mf }
        }
    }
    return @($rows | Sort-Object @{ Expression = { $_.LastChange }; Descending = $true }, Recording, Clip)
}

# ---------- the Mac page ----------
# One self-contained page (styles, script and the rows inline; no picture, font or script from anywhere): every row, filtered by stage and by
# recording. Recording and clip names only: no path, and nothing from settings. It is written again after every write to a record. Serving it is not done here.
function Export-LibraryPage([string]$Folder = '', [string]$OutDir = '') {
    if (-not $Folder) { $Folder = Get-RecordingFolder }
    if (-not $OutDir) { $OutDir = Join-Path $Folder 'Library page' }
    $data = @(Get-LibraryRows $Folder | ForEach-Object {
        [ordered]@{ recording = [string]$_.Recording; clip = [string]$_.Clip; title = [string]$_.Title; stage = [string]$_.Stage; changed = [string]$_.LastChange
                    likes = $_.Likes; saves = $_.Saves; shares = $_.Shares; views = $_.Views; finished = [bool]$_.Finished; versions = [int]$_.Versions } })
    $json = (ConvertTo-Json -InputObject @($data) -Depth 4 -Compress).Replace('</', '<\/')
    $html = $script:LibraryPageHtml.Replace('__ROWS__', $json).Replace('__WHEN__', (Get-Date).ToString('d MMM yyyy, h:mm tt', [Globalization.CultureInfo]::InvariantCulture))
    New-Item -ItemType Directory -Force $OutDir | Out-Null
    $p = Join-Path $OutDir 'index.html'; Save-TextSafe $p $html
    return $p
}
function Update-LibraryPageForFolder([string]$Folder) { try { [void](Export-LibraryPage $Folder) } catch { Add-SilentError $_ } }
# Called after every write to a record: the page is written again for the recordings folder the clip belongs to. Never throws into a make.
function Update-LibraryPageAfterWrite([string]$MetaFile) {
    if ($script:ClipRecordNoPage) { return }
    try {
        $clipsDir = Split-Path $MetaFile -Parent; $hl = Split-Path $clipsDir -Parent
        $recDir = Split-Path $hl -Parent; if (-not $recDir -or (Get-HighlightsRoot (Join-Path $recDir 'x.mp4')) -ine $hl) { return }      # only a clip kept the way Common.ps1 keeps them
        [void](Export-LibraryPage $recDir)
    } catch { Add-SilentError $_ }
}
$script:LibraryPageHtml = @'
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Clip Studio library</title>
<style>
:root { --bg:#f5f5f8; --card:#ffffff; --ink:#17171a; --sub:#5a5a66; --faint:#8b8b96; --line:#e0e1e6; --accent:#6d4aff; --accent-ink:#ffffff; --sel:#e9e4ff; }
@media (prefers-color-scheme: dark) { :root { --bg:#101014; --card:#17171c; --ink:#f4f4f6; --sub:#a3a3ad; --faint:#74747e; --line:#2b2b33; --sel:#2b2744; } }
* { box-sizing:border-box; }
body { margin:0; background:var(--bg); color:var(--ink); font-family:Inter, "Segoe UI", system-ui, -apple-system, Roboto, Helvetica, Arial, sans-serif; line-height:1.4; }
main { max-width:980px; margin:0 auto; padding:24px 16px 56px; }
h1 { font-size:26px; margin:0 0 4px; letter-spacing:-0.01em; }
.sub { color:var(--sub); margin:0 0 20px; font-size:14px; }
.chips { display:flex; flex-wrap:wrap; gap:8px; margin:0 0 14px; }
.chip { border:1px solid var(--line); background:var(--card); color:var(--ink); border-radius:999px; padding:6px 12px; font:inherit; font-size:13px; cursor:pointer; }
.chip b { margin-left:6px; color:var(--accent); }
.chip.on { background:var(--accent); border-color:var(--accent); color:var(--accent-ink); }
.chip.on b { color:var(--accent-ink); }
.bar { display:flex; flex-wrap:wrap; gap:10px; align-items:center; margin:0 0 16px; }
.bar label { font-size:13px; color:var(--sub); display:flex; gap:8px; align-items:center; }
select { font:inherit; font-size:14px; color:var(--ink); background:var(--card); border:1px solid var(--line); border-radius:8px; padding:6px 10px; max-width:100%; }
.row { background:var(--card); border:1px solid var(--line); border-radius:12px; padding:14px 16px; margin:0 0 10px; display:grid; grid-template-columns:1fr auto; gap:6px 16px; }
.head { font-size:16px; font-weight:600; overflow-wrap:anywhere; }
.head.none { color:var(--faint); font-weight:500; font-style:italic; }
.meta { color:var(--sub); font-size:13px; overflow-wrap:anywhere; }
.pill { justify-self:end; align-self:start; background:var(--sel); color:var(--accent); border-radius:999px; padding:3px 12px; font-size:13px; font-weight:600; white-space:nowrap; }
.nums { grid-column:1 / -1; display:flex; flex-wrap:wrap; gap:6px 18px; font-size:13px; color:var(--sub); }
.nums span b { color:var(--ink); font-weight:600; }
.empty { color:var(--sub); padding:28px 0; text-align:center; }
@media (max-width:520px) { .row { grid-template-columns:1fr; } .pill { justify-self:start; } }
</style>
</head>
<body>
<main>
<h1>Your clips</h1>
<p class="sub">Where every clip stands. Written __WHEN__.</p>
<div class="chips" id="chips"></div>
<div class="bar">
<label>Recording <select id="rec"></select></label>
<label>Stage <select id="stage"></select></label>
</div>
<div id="list"></div>
</main>
<script id="rows" type="application/json">__ROWS__</script>
<script>
(function () {
  var rows = JSON.parse(document.getElementById('rows').textContent);
  var stages = [['found', 'Found'], ['designed', 'Designed'], ['built', 'Built'], ['his notes', 'Your notes'], ['approved', 'Approved'], ['rendered', 'Rendered'], ['posted', 'In Post']];
  var label = {}; stages.forEach(function (s) { label[s[0]] = s[1]; });
  var want = { stage: '', rec: '' };
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) { e.className = cls; } if (text !== undefined && text !== null) { e.textContent = text; } return e; }
  function fill(sel, first, items) {
    sel.textContent = '';
    var o = el('option', '', first); o.value = ''; sel.appendChild(o);
    items.forEach(function (it) { var p = el('option', '', it[1]); p.value = it[0]; sel.appendChild(p); });
  }
  var recs = []; rows.forEach(function (r) { if (recs.indexOf(r.recording) < 0) { recs.push(r.recording); } });
  var recSel = document.getElementById('rec'), stSel = document.getElementById('stage');
  fill(recSel, 'All recordings', recs.map(function (r) { return [r, r]; }));
  fill(stSel, 'Every stage', stages);
  function shown() { return rows.filter(function (r) { return (!want.stage || r.stage === want.stage) && (!want.rec || r.recording === want.rec); }); }
  function num(name, v) { var s = el('span', '', name + ' '); s.appendChild(el('b', '', v === null || v === undefined ? '-' : String(v))); return s; }
  function draw() {
    var chips = document.getElementById('chips'); chips.textContent = '';
    var all = el('button', 'chip' + (want.stage ? '' : ' on'), 'All'); all.appendChild(el('b', '', String(rows.length))); all.onclick = function () { want.stage = ''; stSel.value = ''; draw(); }; chips.appendChild(all);
    stages.forEach(function (s) {
      var n = rows.filter(function (r) { return r.stage === s[0]; }).length; if (!n) { return; }
      var c = el('button', 'chip' + (want.stage === s[0] ? ' on' : ''), s[1]); c.appendChild(el('b', '', String(n)));
      c.onclick = function () { want.stage = s[0]; stSel.value = s[0]; draw(); }; chips.appendChild(c);
    });
    var list = document.getElementById('list'); list.textContent = '';
    var rs = shown();
    if (!rs.length) { list.appendChild(el('div', 'empty', rows.length ? 'Nothing matches that filter.' : 'No clips are on record yet.')); return; }
    rs.forEach(function (r) {
      var row = el('div', 'row'), left = el('div', '');
      left.appendChild(el('div', 'head' + (r.title === 'not written' ? ' none' : ''), r.title === 'not written' ? 'No headline yet' : r.title));
      left.appendChild(el('div', 'meta', r.recording + ' - ' + r.clip));
      left.appendChild(el('div', 'meta', (r.changed ? 'Last change ' + r.changed : 'No change on record') + (r.finished ? ' - a finished clip is ready' : '')));
      row.appendChild(left); row.appendChild(el('div', 'pill', label[r.stage] || r.stage));
      var nums = el('div', 'nums'); nums.appendChild(num('Likes', r.likes)); nums.appendChild(num('Saves', r.saves)); nums.appendChild(num('Shares', r.shares)); nums.appendChild(num('Views', r.views)); row.appendChild(nums);
      list.appendChild(row);
    });
  }
  recSel.onchange = function () { want.rec = recSel.value; draw(); };
  stSel.onchange = function () { want.stage = stSel.value; draw(); };
  draw();
})();
</script>
</body>
</html>
'@
