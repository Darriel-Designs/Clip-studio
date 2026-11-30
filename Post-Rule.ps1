# Post takes only checked clips: the folder of clips saved as ready to post, and which clip each file in it came from.
# The rule itself (Get-ClipPostGate) and your yes for one clip (Set-ClipPostAnyway) are in Stages.ps1, which loads this
# file: they read and write the clip's own record. What is here keeps "posted-from.json" beside the saved files, so the
# Post page can ask the rule about a file that has been copied out of its recording's folder.
# No window, no ffmpeg, nothing leaves the PC. ASCII-only source.

# Which clip a file saved as ready to post came from: kept in "posted-from.json" in the folder of saved clips, one entry
# per file name (the clips folder, the clip, its layout, and the time of the check it had when it was saved).
function Read-PostedMap([string]$PostedDir) {
    $m = Read-StageJson (Join-Path $PostedDir 'posted-from.json'); $h = @{}
    if ($m) { foreach ($p in $m.PSObject.Properties) { $h[$p.Name] = $p.Value } }
    return $h
}
function Save-PostedMap([string]$PostedDir, [hashtable]$Map) { $o = [ordered]@{}; foreach ($k in ($Map.Keys | Sort-Object)) { $o[$k] = $Map[$k] }; Save-TextSafe (Join-Path $PostedDir 'posted-from.json') (([pscustomobject]$o) | ConvertTo-Json -Depth 6) }
# Saves one finished version as ready to post, when the rule lets it through. Returns Ok, Gate, Name and Said. With
# -Anyway your yes is recorded first (Set-ClipPostAnyway), so the save goes through and the history says it was you.
function Save-ClipToPost([string]$File, [string]$PostedDir, [string]$Name, [string]$MetaFile, [string]$ClipBase, [string]$Layout, [switch]$Anyway) {
    $meta = Read-StageMeta $MetaFile $ClipBase; $g = Get-ClipPostGate $meta $Layout
    $o = [pscustomobject]@{ Ok = $false; Gate = $g; Name = $Name; Said = '' }
    $loose = $false      # a clip with nothing on record: your yes is kept beside the saved file instead
    if (-not $g.Ok -and $Anyway -and $meta) { $g = Set-ClipPostAnyway $MetaFile $ClipBase $Layout; $o.Gate = $g }
    elseif (-not $g.Ok -and $Anyway) { $loose = $true }
    if (-not $g.Ok -and -not $loose) { $o.Said = "Not saved as ready to post. $($g.Why)"; return $o }
    New-Item -ItemType Directory -Force $PostedDir | Out-Null
    $ck = $null; if ($meta) { $ck = $meta."check_$Layout" }
    Invoke-StageLocked {
        $map = Read-PostedMap $PostedDir
        # Never replace a different clip's video that has the same name (two clips given one title): a free name is picked, " (2)", " (3)" ...,
        # and used for the file and for the record. The same clip saved again under its own name still replaces its own file.
        $final = $Name; $old = $map[$Name]
        if ([IO.File]::Exists((Join-Path $PostedDir $Name)) -and $old -and [string]$old.clip -cne $ClipBase) {
            $stem = [IO.Path]::GetFileNameWithoutExtension($Name); $ext = [IO.Path]::GetExtension($Name); $n = 2
            while ($true) { $try = "$stem ($n)$ext"; $e2 = $map[$try]; if (-not [IO.File]::Exists((Join-Path $PostedDir $try)) -or ($e2 -and [string]$e2.clip -ceq $ClipBase)) { $final = $try; break }; $n++ }
        }
        Copy-Item -LiteralPath $File -Destination (Join-Path $PostedDir $final) -Force; $o.Name = $final
        if ($loose) { $map[$final] = [pscustomobject][ordered]@{ dir = ''; clip = ''; layout = ''; saved = (Get-Date).ToString('s'); checked = ''; anyway = ([pscustomobject][ordered]@{ by = 'you'; at = (Get-Date).ToString('s'); why = $g.Why }) } }
        else { $map[$final] = [pscustomobject][ordered]@{ dir = (Split-Path $MetaFile -Parent); clip = $ClipBase; layout = $Layout; saved = (Get-Date).ToString('s'); checked = $(if ($ck) { [string]$ck.checked } else { '' }) } }
        Save-PostedMap $PostedDir $map
    }
    if ($loose) { $g = Get-PostedGate (Join-Path $PostedDir $o.Name); $o.Gate = $g }
    $o.Ok = $true; $o.Said = $(if ($g.Anyway) { 'Saved as ready to post, on your say: it had not passed its check.' } else { 'Saved as ready to post.' }); return $o
}
# Why a clip that IS on record cannot be read here, as the end of one plain sentence: its folder is not on this computer
# (moved, or the record came from another machine), or the folder is here but the clip is not in its list (clips.json).
function Get-PostedLost($e) {
    if (-not [string]$e.dir -or -not [IO.Directory]::Exists([string]$e.dir)) { return "this clip's folder cannot be found on this computer" }
    return "this clip is not in its recording's list on this computer"
}
# The rule, for a file already in the folder of saved clips (the Post page and the queue ask this before anything goes on).
function Get-PostedGate([string]$PostedFile) {
    $dir = Split-Path $PostedFile -Parent; $name = Split-Path $PostedFile -Leaf
    $e = (Read-PostedMap $dir)[$name]
    if (-not $e -or -not [string]$e.clip) {
        $o = [pscustomobject]@{ Ok = $false; Kind = 'not checked'; Why = 'It is not on record which clip this file came from (it was saved before the app kept that), so it is not known whether it passed its check. Save it again in the Library, under Finished, or overrule this yourself.'; Line = 'Not checked: where it came from is not on record'; Passed = 0; Total = 0; Anyway = $false; Source = $null }
        if ($e -and $e.anyway -and [string]$e.anyway.by -eq 'you') { $o.Ok = $true; $o.Anyway = $true; $o.Line = 'You passed it anyway (not checked)'; $o.Why = "You passed it for posting yourself. $($o.Why)" }
        return $o
    }
    $meta = Read-StageMeta (Join-Path ([string]$e.dir) 'clips.json') ([string]$e.clip)
    $g = Get-ClipPostGate $meta ([string]$e.layout); $g | Add-Member -NotePropertyName Source -NotePropertyValue $e
    if (-not $meta) {      # the record names a clip that cannot be read here: that is never "nothing is on record" (AMBER 11-30, M29)
        $lost = Get-PostedLost $e; $g.Line = "Not checked: $lost"
        $g.Why = "This file came from the clip '$([string]$e.clip)', but $lost, so its check cannot be read. Open it on the computer that made it, or save it again in the Library, under Finished."
    }
    $ck = $null; if ($meta) { $ck = $meta."check_$([string]$e.layout)" }
    if ($g.Ok -and -not $g.Anyway -and $ck -and [string]$e.checked -cne [string]$ck.checked) {
        $g.Ok = $false; $g.Kind = 'not checked'; $g.Line = 'Not checked: the clip was made again after this copy was saved'; $g.Why = 'The clip was made again after this copy was saved, so the check on record is not for this file. Save it again in the Library, under Finished.'
    }
    if ($g.Ok -and -not $g.Anyway -and $e.PSObject.Properties['anyway'] -and $e.anyway -and [string]$e.anyway.by -eq 'you') { $g.Anyway = $true; $g.Line = 'You passed it anyway (a copy saved before the clip was made again)' }
    return $g
}
# Your yes for a file in the folder of saved clips. Where the clip is known it goes into the clip's history as yours;
# where it is not, it is kept beside the file. Returns the gate afterwards.
function Set-PostedAnyway([string]$PostedFile) {
    $dir = Split-Path $PostedFile -Parent; $name = Split-Path $PostedFile -Leaf
    $g = Get-PostedGate $PostedFile; if ($g.Ok) { return $g }
    $e = $g.Source
    $known = [bool]($e -and (Read-StageMeta (Join-Path ([string]$e.dir) 'clips.json') ([string]$e.clip)))
    if ($known) {
        $mf = Join-Path ([string]$e.dir) 'clips.json'
        if ((Get-ClipPostGate (Read-StageMeta $mf ([string]$e.clip)) ([string]$e.layout)).Ok) { Add-ClipHistory $mf ([string]$e.clip) 'post' 'you' "Passed for posting anyway: a saved copy of the $(Get-StageLayoutLabel ([string]$e.layout)) version." "The rule had refused it. $($g.Why) Your call, recorded here." ([string]$e.layout) }
        else { [void](Set-ClipPostAnyway $mf ([string]$e.clip) ([string]$e.layout)) }
        $meta = Read-StageMeta $mf ([string]$e.clip); $ck = $meta."check_$([string]$e.layout)"
        Invoke-StageLocked { $map = Read-PostedMap $dir; $map[$name] = [pscustomobject][ordered]@{ dir = [string]$e.dir; clip = [string]$e.clip; layout = [string]$e.layout; saved = [string]$e.saved; checked = $(if ($ck) { [string]$ck.checked } else { '' }); anyway = ([pscustomobject][ordered]@{ by = 'you'; at = (Get-Date).ToString('s'); why = $g.Why }) }; Save-PostedMap $dir $map }
    } elseif ($e -and [string]$e.clip) {
        # The record names a clip, but its folder does not answer here (the recordings are on another machine, or were moved):
        # it is NOT the same as "nothing on record", so the record is left exactly as it is and your yes is refused in plain words.
        $g.Line = 'Not recorded: the clip this file came from cannot be found here'
        $g.Why = "Your yes was not recorded. This file came from the clip '$([string]$e.clip)', but its folder ('$([string]$e.dir)') cannot be read on this machine, so there is nowhere to write your call, and the note of where the file came from is left as it is. Open it on the machine that made it, or save it again in the Library, under Finished."
        $lost = Get-PostedLost $e      # the one sentence the Post page shows as it is (AMBER 11-30, M29)
        $g | Add-Member -NotePropertyName Said -NotePropertyValue ('Not recorded. ' + $lost.Substring(0, 1).ToUpper() + $lost.Substring(1) + '.') -Force
        return $g
    } else {
        Invoke-StageLocked { $map = Read-PostedMap $dir; $map[$name] = [pscustomobject][ordered]@{ dir = ''; clip = ''; layout = ''; saved = ''; checked = ''; anyway = ([pscustomobject][ordered]@{ by = 'you'; at = (Get-Date).ToString('s'); why = $g.Why }) }; Save-PostedMap $dir $map }
    }
    return (Get-PostedGate $PostedFile)
}

# A run that never waits ("runWaits": "never"): every finished version of the clips named that passed its check, and
# is not saved yet, is put in the folder of saved clips, through the same rule. One that failed, or was not checked, stays
# where it is. The clip's record says the run did it. Nothing is posted. Returns how many files were saved.
function Save-RecordingToPost([string]$Dir, [string[]]$Clips = @()) {
    $mf = Join-Path $Dir 'clips.json'; $fm = Join-Path $Dir 'Formatted'; $n = 0; if (-not [IO.File]::Exists($mf) -or -not [IO.Directory]::Exists($fm)) { return 0 }
    foreach ($e in (Get-StageList2 (Read-StageJson $mf))) {
        $base = [string]$e.clip; if (-not $base -or ($Clips.Count -and $Clips -notcontains $base) -or [string]$e.status -eq 'saved') { continue }
        $saved = 0
        foreach ($f in @(Get-ChildItem -LiteralPath $fm -File -Filter '*.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.Name.StartsWith("$base ") })) {
            if ($f.BaseName.Substring($base.Length) -notmatch '^ (hook|gameplay|story|fill|fit|mix|alt|captioned) \d+x\d+( v\d+)?$') { continue }; $lay = $Matches[1]
            $g = Get-ClipPostGate $e $lay; if (-not $g.Ok -or $g.Anyway) { continue }      # only what passed by itself: the run never overrules a check
            $title = ([string]$e.title).Trim() -replace '[\\/:*?"<>|]', ''; $name = $(if ($title) { "$title ($(Get-StageLayoutLabel $lay)).mp4" } else { $f.Name })
            if ((Save-ClipToPost $f.FullName (Get-PostedFolder) $name $mf $base $lay).Ok) { $saved++; $n++ }
        }
        if ($saved) { Update-ClipMeta $mf $base @{ status = 'saved'; savedBy = 'the run' } -OnlyIfExists; Save-ClipStages $mf $base }
    }
    return $n
}
