# The Library's model: what the Finished and All clips views show and do, as engine functions any screen can call (the web route Routes\library.ps1 calls them).
# Moved here from the route's "COPIED FROM" blocks (build plan P6); each function says which WPF lines it came from (Clip-Library.ps1, Library-Page.ps1). Host-neutral:
# no window, no Windows-only call; a thing this machine cannot do (to the bin, show a file) answers "Not available yet: ..." in plain words, never faked.
# Nothing here knows the web server: a finished clip is passed in as the item New-LibMadeItem made, its path under the recordings folder by the caller.
# Dot-source after Common.ps1. ASCII-only source.

if (-not (Get-Command Update-ClipMeta -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }
if (-not (Get-Command Get-ClipEntry -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Clip-Record.ps1') }
if (-not (Get-Command Save-ClipToPost -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Stages.ps1') }      # Save-ClipToPost (Post-Rule.ps1), Save-ClipStages
if (-not (Get-Command Get-ClipFinishPack -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Resolve-Finish.ps1') }      # R4: the house finish per clip

$script:LibInv = [Globalization.CultureInfo]::InvariantCulture
# Clip-Library.ps1:17 (the layout names)
$script:LibLayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
# Library-Page.ps1:19-20 (the stages and their words)
$script:LibStages = @('found', 'designed', 'built', 'his notes', 'approved', 'rendered', 'posted')
$script:LibStageWord = @{ 'found' = 'Found'; 'designed' = 'Designed'; 'built' = 'Built'; 'his notes' = 'Your notes'; 'approved' = 'Approved'; 'rendered' = 'Rendered'; 'posted' = 'In Post' }
$script:LibFinishNodes = @('curve', 'edge', 'grain')

# Library-Page.ps1:145: a stage's word
function Get-LibStageWord([string]$s) { if ($script:LibStageWord.ContainsKey($s)) { return [string]$script:LibStageWord[$s] }; if ($s) { return $s.Substring(0, 1).ToUpper() + $s.Substring(1) }; return 'Not known' }
# The local time a value names, written one way ('yyyy-MM-ddTHH:mm:ss', read as local time), or '' when there is none.
function Format-LibWhen($v) {
    if ($null -eq $v -or "$v" -eq '') { return '' }
    $d = [datetime]::MinValue
    if ($v -is [datetime]) { $d = [datetime]$v } elseif (-not [datetime]::TryParse([string]$v, $script:LibInv, [Globalization.DateTimeStyles]::None, [ref]$d)) { return '' }
    return $d.ToString('yyyy-MM-ddTHH:mm:ss', $script:LibInv)
}
# A recording's own name is its start time ("2026-10-17 22-19-16"): that time, or '' when the name is not one.
function Get-LibRecWhen([string]$rec) {
    $m = [regex]::Match([string]$rec, '^(\d{4})-(\d{2})-(\d{2}) (\d{2})-(\d{2})-(\d{2})$'); if (-not $m.Success) { return '' }
    return "$($m.Groups[1].Value)-$($m.Groups[2].Value)-$($m.Groups[3].Value)T$($m.Groups[4].Value):$($m.Groups[5].Value):$($m.Groups[6].Value)"
}
# The song's name as the clip's entry in clips.json holds it: the moment's song, else the entry's song. '' when the record has none.
function Get-LibSongTitle($e) {
    if (-not $e) { return '' }
    foreach ($s in @($(if ($e.PSObject.Properties['moment'] -and $e.moment -and $e.moment.PSObject.Properties['song']) { $e.moment.song }), $(if ($e.PSObject.Properties['song']) { $e.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
# Where in the recording a found clip starts, from its name ("... highlight 05 at 0-09-32" -> "0:09:32"), or ''.
function Get-LibAt([string]$base) { $m = [regex]::Match([string]$base, ' at (?<at>[\d-]+)$'); if ($m.Success) { return ($m.Groups['at'].Value -replace '-', ':') }; return '' }

# ---------- Finished: the clips ----------
# Clip-Library.ps1:19-23 (Read-Meta), 27-30 (Get-SavedName), 31-47 (Get-Made). Two changes, both so it runs off Windows and both the same on Windows: the files come from
# the engine's own list (Get-MadeClipFiles, the list /media/clip serves; Get-Made walked the same folders with the same "\Formatted" test), and the "AI cuts" folder is
# told by its name rather than by a backslash pattern. Get-Made's own name pattern (no " v2" versions) is kept as it is.
function Read-LibMeta([string]$dir) {
    $f = Join-Path $dir 'clips.json'
    if (Test-Path -LiteralPath $f) { try { return @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @()
}
function Get-LibSavedName($m) {
    $t = ([string]$m.Title) -replace '[\\/:*?"<>|]', ''
    if ($t) { return "$t ($($m.Kind)).mp4" } else { return $m.File.Name }
}
# One finished clip as the Library sees it, or $null when its name is not a finished clip's.
function New-LibMadeItem([IO.FileInfo]$f, $seenMap, $metaCache) {
    $m = [regex]::Match($f.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$')
    if (-not $m.Success) { return $null }
    if ($null -eq $metaCache) { $metaCache = @{} }
    $dir = Split-Path $f.DirectoryName; $base = $m.Groups['base'].Value
    if (-not $metaCache.ContainsKey($dir)) { $metaCache[$dir] = @(Read-LibMeta $dir) }
    $meta = @($metaCache[$dir]) | Where-Object { $_.clip -eq $base } | Select-Object -First 1
    $hm = [regex]::Match($base, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
    $isAi = ((Split-Path $dir -Leaf) -eq 'AI cuts')
    $o = [pscustomobject]@{ Ai = $isAi; Kind = $(if ($isAi -and $m.Groups['layout'].Value -eq 'alt') { 'AI free hand' } elseif ($isAi) { "AI's cut" } else { [string]$script:LibLayoutName[$m.Groups['layout'].Value] }); File = $f; Base = $base; Dir = $dir; Layout = $m.Groups['layout'].Value; Tag = $m.Groups['tag'].Value; Meta = $meta
        Title = $(if ($meta -and $meta.title) { [string]$meta.title } else { '' }); Rec = $hm.Groups['rec'].Value; Rank = $hm.Groups['rank'].Value; At = ($hm.Groups['at'].Value -replace '-', ':'); Saved = $false; Seen = (Test-ClipSeen $f $seenMap) }
    $o.Saved = Test-Path -LiteralPath (Join-Path (Get-PostedFolder) (Get-LibSavedName $o))
    $o | Add-Member -NotePropertyName Check -NotePropertyValue (Get-ClipCheckMark $meta $m.Groups['layout'].Value)
    return $o
}
# Every finished clip, newest first (Clip-Library.ps1 Get-Made)
function Get-LibMade {
    $seenMap = Get-SeenMap; $cache = @{}; $list = @()
    foreach ($f in @(Get-MadeClipFiles)) { $o = New-LibMadeItem $f $seenMap $cache; if ($o) { $list += $o } }
    return @($list | Sort-Object { $_.File.LastWriteTime } -Descending)
}
# Clip-Library.ps1:265 (the filter) and 271-272 (the counts): all, new (not saved) or saved
function Get-LibShown($made, [string]$flt) { return @($made | Where-Object { $flt -eq 'all' -or ($flt -eq 'saved' -and $_.Saved) -or ($flt -eq 'new' -and -not $_.Saved) }) }

# What the house finish did on one Resolve timeline (record.timelines[i].finish): its word and the recorded sentence (Clip-Library.ps1's Show-ResolveRows).
function Get-LibTimelineFinish($t) {
    $f = $null; if ($t -and $t.PSObject.Properties['finish']) { $f = $t.finish }
    $st = $(if ($f -and [string]$f.state) { [string]$f.state } else { '' })
    $word = switch ($st) { 'applied' { 'applied' } 'partly' { 'partly applied' } 'failed' { 'failed' } default { 'not recorded' } }
    $said = @(); if ($f) { $said = @(@([string]$f.said) + @($f.problems | ForEach-Object { [string]$_ }) | Where-Object { $_ }) }
    return [ordered]@{ State = $st; Word = $word; Failed = ($st -eq 'failed'); Tip = $(if ($said.Count) { $said -join ' ' } elseif ($f) { "House finish $word." } else { 'This timeline was built before the house finish was recorded.' }) }
}

# The chosen clip, as the right column shows it. Clip-Library.ps1:283 (Undo allowed), 288 (the kind lines' facts), 289-295 (structure, why, story), 297-302 (the check).
# $Rel: the clip's path under the recordings folder, as the caller names it.
function Get-LibDetail($m, [string]$Rel = '') {
    $meta = $m.Meta
    $prevOk = $false
    if ($meta) { $pl = $null; if ($meta.PSObject.Properties["prev_$($m.Layout)"]) { $pl = $meta."prev_$($m.Layout)" }; $pp = $null; if ($meta.PSObject.Properties['prev']) { $pp = $meta.prev }
        $prevOk = (($pl -and ([string]$pl.file -eq $m.File.Name)) -or ($pp -and ([string]$pp.file -eq $m.File.Name))) -and (Test-Path -LiteralPath (Join-Path (Join-Path $m.File.DirectoryName 'Previous') $m.File.Name)) }
    $struct = $(if ($m.Ai -and $m.Layout -eq 'alt') { "Made free-hand by the AI editor with its own editing commands, no template. The editor, chat and markers cannot change this one.`n" + $(if ($meta -and $meta.freeNote) { [string]$meta.freeNote + "`n" } else { '' }) + $(if ($meta -and $meta.freeSteps) { 'How it was built: ' + ((@($meta.freeSteps | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join '; ') + '.' } else { '' }) + $(if ($meta -and $meta.freeWishes) { "`nIt still wanted: " + ((@($meta.freeWishes | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join ' ') } else { '' }) }
        elseif ($m.Ai) { "The AI editor's own cut of this clip, made by its own judgement.`n" + $(if ($meta -and $meta.aiNote) { [string]$meta.aiNote + "`n" } else { '' }) + $(if ($meta -and $meta.structureMix) { [string]$meta.structureMix } else { '' }) + $(if ($meta -and $meta.aiWishes) { "`nIt also wanted, but has no tool for yet: " + ((@($meta.aiWishes | ForEach-Object { $_ }) | ForEach-Object { [string]$_ }) -join ' ') } else { '' }) }
        elseif ($m.Layout -eq 'mix') { $(if ($meta -and $meta.structureMix) { [string]$meta.structureMix } else { 'One clip that switches between the formats you ticked.' }) + $(if ($meta -and $meta.shotsNote) { "`n" + [string]$meta.shotsNote } else { '' }) }
        elseif ($m.Layout -eq 'alt') { $(if ($meta -and $meta.altWhy) { 'A second way to cut the same clip: ' + [string]$meta.altWhy + "`n" } else { 'A second way to cut the same clip.' + "`n" }) + $(if ($meta -and $meta.structureAlt) { [string]$meta.structureAlt } else { '' }) }
        elseif ($m.Layout -eq 'hook' -and $meta -and $meta.structure) { [string]$meta.structure } elseif ($m.Layout -eq 'hook') { 'Hook, bridge, re-hook, payoff, resolution. Timings were not recorded for this one; make it again to see them.' } elseif ($m.Layout -eq 'story') { 'The whole clip: camera on top, full screen around the big moment.' } else { 'The whole clip in this layout, start to finish.' })
    # "Not recorded." is a slogan the audit removes (ruling 14, tell 18): "No note on record."
    $why = $(if ($meta -and $meta.why) { [string]$meta.why } elseif ($meta -and $meta.reason) { [string]$meta.reason } else { 'No note on record.' })
    $story = $(if ($meta -and $meta.story) { [string]$meta.story } else { 'None written. Add one on Found clips.' })
    $ck = $m.Check; $check = [ordered]@{ Mark = [string]$ck.Mark; Tip = [string]$ck.Tip; Kind = 'none'; Head = 'Not checked.'; Text = 'No check was recorded for this clip.' }
    if ($ck -and $ck.Mark) { $check.Kind = 'bad'; $check.Head = 'Needs a look before posting.'; $check.Text = ([string]$ck.Said -replace '^Check: NEEDS A LOOK before posting\.\r?\n', '') }
    elseif ($ck -and $ck.Said) { $check.Kind = 'pass'; $check.Head = 'Passed its checks.'; $check.Text = [string]$ck.Said }
    $tls = @(); $en = $meta
    if ($en -and (Get-ClipHasRecord $en) -and $en.record.PSObject.Properties['timelines']) {
        $tls = @(@($en.record.timelines | ForEach-Object { $_ } | Where-Object { $_ }) | Sort-Object { [int]$_.version } -Descending | ForEach-Object {
            [ordered]@{ Name = [string]$_.name; Version = [int]$_.version; Via = [string]$_.via; Made = (Format-LibWhen $_.made); Imported = [bool]$_.imported; Finish = (Get-LibTimelineFinish $_); Notes = @($_.notes | ForEach-Object { $_ } | Where-Object { $_ }).Count } })
    }
    return [ordered]@{
        Rel = $Rel; Path = $m.File.FullName; Base = $m.Base; Layout = $m.Layout; Kind = $m.Kind; Tag = ($m.Tag -replace 'x', ':'); Ai = [bool]$m.Ai
        Title = [string]$m.Title; SongTitle = (Get-LibSongTitle $meta); Shown = (Get-ClipShownName $meta $m.Base -WithTime); Rank = $(if ($m.Rank) { [int]$m.Rank } else { $null }); At = [string]$m.At; Rec = [string]$m.Rec; RecDir = (Split-Path $m.Dir -Leaf); RecWhen = (Get-LibRecWhen $m.Rec)
        SizeMb = ('{0:N0}' -f ($m.File.Length / 1MB)); Made = (Format-LibWhen $m.File.LastWriteTime); Saved = [bool]$m.Saved; Seen = [bool]$m.Seen
        Structure = $struct; Why = $why; Story = $story; Check = $check; CanUndo = [bool]$prevOk
        SaveWord = $(if ($m.Saved) { 'In Post (add again)' } else { 'Ready to post' }); Timelines = @($tls)
    }
}
# One card of the Finished list
function Get-LibCard($m, [string]$Rel = '') {
    return [ordered]@{ Rel = $Rel; Kind = $m.Kind; Title = [string]$m.Title; SongTitle = (Get-LibSongTitle $m.Meta); Shown = (Get-ClipShownName $m.Meta $m.Base -WithTime); Rank = $(if ($m.Rank) { [int]$m.Rank } else { $null }); At = [string]$m.At
        Rec = [string]$m.Rec; RecWhen = (Get-LibRecWhen $m.Rec); Made = (Format-LibWhen $m.File.LastWriteTime); Saved = [bool]$m.Saved; Seen = [bool]$m.Seen; CheckMark = [string]$m.Check.Mark; CheckTip = [string]$m.Check.Tip; Wide = ($m.Tag -eq '16x9') }
}

# Clip-Library.ps1:325-342 (Ready to post): the Post rule first (Save-ClipToPost); when it lets the clip through, status 'saved' and the record of stages.
# Returns Ok, Line and Why (the gate's, when refused), Name (the saved name), Anyway (it went on his say). The caller holds its own lock round it.
function Save-LibReadyToPost($m, [bool]$Anyway = $false) {
    $name = Get-LibSavedName $m
    $res = Save-ClipToPost $m.File.FullName (Get-PostedFolder) $name (Join-Path $m.Dir 'clips.json') $m.Base $m.Layout -Anyway:$Anyway
    if (-not $res.Ok) { return [pscustomobject]@{ Ok = $false; Line = [string]$res.Gate.Line; Why = [string]$res.Gate.Why; Name = $name; Anyway = $false } }
    Update-ClipMeta (Join-Path $m.Dir 'clips.json') $m.Base @{ status = 'saved' }
    try { Save-ClipStages (Join-Path $m.Dir 'clips.json') $m.Base } catch { Add-SilentError $_ }
    return [pscustomobject]@{ Ok = $true; Line = ''; Why = ''; Name = $name; Anyway = [bool]$res.Gate.Anyway }
}
# Clip-Library.ps1:369-379 (Send to CapCut), through the engine's Send-ClipToCapCut. Returns Sent and Said (its own sentence). The status is written only when it was
# sent (the WPF screen writes it even when CapCut is not there).
function Send-LibToCapCut($m) {
    $name = "$(if ($m.Title) { $m.Title } else { "Clip $([int]$m.Rank)" }) ($($m.Kind))"
    # every machine: Common.ps1's Send-ClipToCapCut asks Get-CapCutDraftsDir for this machine's CapCut folder (engine list item 19) and says plainly when there is none
    $msg = [string](Send-ClipToCapCut $m.File.FullName $name)
    $sent = ($msg -like 'Sent*')
    if ($sent) { Update-ClipMeta (Join-Path $m.Dir 'clips.json') $m.Base @{ status = 'capcut' } }
    return [pscustomobject]@{ Sent = $sent; Said = $msg }
}
# Delete clip (Clip-Library.ps1:374-385): the file to this machine's bin (Platform.ps1 Remove-ClipFileToBin: the Recycle Bin on Windows, the Trash on a Mac) and its
# timeline file for Resolve (.fcpxml beside it) removed, so it can be written again. The found clip it was made from is kept. Returns ok and said.
function Remove-MadeClip([string]$Path) {
    if (-not $Path -or -not [IO.File]::Exists($Path)) { return [pscustomobject]@{ ok = $false; said = 'That clip is not there any more.' } }
    if (-not (Get-Command Remove-ClipFileToBin -ErrorAction SilentlyContinue)) { return [pscustomobject]@{ ok = $false; said = 'Not available yet: deleting needs the engine''s move to the bin.'; missing = $true } }
    $r = Remove-ClipFileToBin -Path $Path
    if (-not $r -or -not $r.ok) { return [pscustomobject]@{ ok = $false; said = $(if ($r -and $r.said) { [string]$r.said } else { 'It could not be sent to the bin.' }) } }
    $tlf = [IO.Path]::ChangeExtension($Path, '.fcpxml'); if ([IO.File]::Exists($tlf)) { Remove-Item -LiteralPath $tlf -Force -ErrorAction SilentlyContinue }
    return [pscustomobject]@{ ok = $true; said = $(if ($r.said) { [string]$r.said } else { 'Sent to the bin.' }) }
}
# Show file (Clip-Library.ps1:373, and the Resolve result's file at :461): the file in this machine's file window (Platform.ps1 Show-ClipFile: Explorer on Windows,
# Finder on a Mac). Returns ok and said; "Not available yet" until the engine has it.
function Show-MadeClip([string]$Path) {
    if (-not $Path -or -not [IO.File]::Exists($Path)) { return [pscustomobject]@{ ok = $false; said = 'That file is not there any more.' } }
    if (-not (Get-Command Show-ClipFile -ErrorAction SilentlyContinue)) { return [pscustomobject]@{ ok = $false; said = "Not available yet: showing the file needs the engine's Show file. The file is $Path"; missing = $true } }
    $r = Show-ClipFile -Path $Path
    $said = $(if ($r -and $r.said) { [string]$r.said } elseif ($r -and $r.ok) { 'Shown in its folder.' } else { "It could not be shown. The file is $Path" })
    # "Not available on this machine: ..." (Show-ClipFile: no file window here, or a Mac with no "open") is a thing this machine cannot do, not a failure:
    # missing, so Routes\library.ps1 answers the framework's 501 with those words, as Routes\post.ps1 does for the same words (M2's walk, JOIN 2)
    return [pscustomobject]@{ ok = [bool]($r -and $r.ok); said = $said; missing = [bool](-not ($r -and $r.ok) -and $said -like 'Not available on this*') }
}

# ---------- Finished: changes ----------
# Clip-Library.ps1:473-493 (Start-Change): the arguments Change-Clip.ps1 is run with: -Undo, or the editor's own settings (text starting with "{") as a plan file
# beside the result file, or the request in words. Returns Args, or Error (a plain sentence) when there is nothing to do.
function Get-LibChangeArgs($m, [bool]$Undo, [string]$Ask, [string]$ResultFile) {
    $ask = ([string]$Ask).Trim()
    if (-not $Undo -and -not $ask) { return [pscustomobject]@{ Args = @(); Error = 'Type what you want changed first.' } }
    if ($ask.Length -gt 8000) { return [pscustomobject]@{ Args = @(); Error = 'That request is too long.' } }
    $a = @('-File', $m.File.FullName, '-ResultFile', $ResultFile)
    if ($Undo) { $a += '-Undo' }
    elseif ($ask.StartsWith('{')) { $plan = "$ResultFile.plan.json"; [IO.File]::WriteAllText($plan, $ask, (New-Object Text.UTF8Encoding($false))); $a += @('-PlanFile', $plan) }
    else { $a += @('-Ask', $ask) }
    return [pscustomobject]@{ Args = @($a); Error = '' }
}

# ---------- All clips ----------
# Library-Page.ps1 ConvertTo-CleanNumber: " 1200 ", "1,200", "1.2k", "1.5m" become the whole number; anything else is handed on unchanged, so the record refuses it
# with its own plain sentence.
function ConvertTo-LibCleanNumber([string]$text) {
    $s = ([string]$text).Trim(); if (-not $s) { return '' }
    if ($s -match '^\d{1,3}(,\d{3})+$') { return ($s -replace ',', '') }
    $m = [regex]::Match($s, '^(\d+(?:\.\d+)?)\s*([kKmM])$')
    if ($m.Success) { $mult = if ($m.Groups[2].Value -match '[kK]') { 1000 } else { 1000000 }; return [string][decimal]::Round([decimal]::Parse($m.Groups[1].Value, $script:LibInv) * $mult) }
    return $s
}
# The rows All clips shows: Library-Page.ps1's stage filter (an unknown one is all) and recording filter (only a recording that has rows). Returns Stage, Rec,
# Recordings (the names to filter by) and Rows.
function Select-LibRows($Rows, [string]$Stage, [string]$Rec) {
    $all = @($Rows)
    if ($Stage -ne 'all' -and $script:LibStages -notcontains $Stage) { $Stage = 'all' }
    $recs = @($all | ForEach-Object { [string]$_.Recording } | Where-Object { $_ } | Sort-Object -Unique)
    if ($Rec -ne 'all' -and $recs -notcontains $Rec) { $Rec = 'all' }
    $show = @($all | Where-Object { ($Stage -eq 'all' -or [string]$_.Stage -eq $Stage) -and ($Rec -eq 'all' -or [string]$_.Recording -eq $Rec) })
    return [pscustomobject]@{ Stage = $Stage; Rec = $Rec; Recordings = @($recs); Rows = @($show) }
}
# Library-Page.ps1 Save-RowNumbers: the four numbers for one clip ($Sent: likes, saves, shares, views, each a number, a text or empty), cleaned, through
# Set-ClipRecordNumbers ... 'you'. Throws a plain sentence for a wrong one (the record's own, or "<name> is a number or empty."). Returns the numbers as saved.
function Save-LibRowNumbers([string]$MetaFile, [string]$Clip, $Sent) {
    $nums = @{}
    foreach ($k in 'likes', 'saves', 'shares', 'views') {
        $v = $(if ($Sent -is [hashtable]) { $Sent[$k] } elseif ($Sent) { $Sent.$k } else { $null })
        if ($null -ne $v -and -not ($v -is [string]) -and -not ($v -is [int]) -and -not ($v -is [long]) -and -not ($v -is [double]) -and -not ($v -is [decimal])) { throw "$k is a number or empty." }
        if ($null -ne $v -and ([string]$v).Length -gt 20) { throw "$k is too long." }
        $nums[$k] = ConvertTo-LibCleanNumber ([string]$v)
    }
    [void](Set-ClipRecordNumbers $MetaFile $Clip $nums 'you')
    return $nums
}

# ---------- the house finish in Resolve, per clip (R4, W-0626; Library-Page.ps1's Show-Finish and Save-Finish, skin 7e16d06) ----------
function Get-LibFinishSaid([string]$Why) { $first = ($Why -split '(?<=\.)\s', 2)[0]; return [ordered]@{ Line = ('To come: ' + $first.Substring(0, 1).ToUpper() + $first.Substring(1)); Tip = ($Why.Substring(0, 1).ToUpper() + $Why.Substring(1)) } }
function Get-LibFinishView($e, $Pack) {
    $o = [ordered]@{ On = $false; Nodes = [ordered]@{ curve = $true; edge = $true; grain = $true }; Enabled = $false; NodesEnabled = $false; DefaultEnabled = $false; Own = $false; Why = ''; Tip = '' }
    if (-not $e) { return $o }
    try {
        if (-not $Pack) { $Pack = Get-ClipFinishPack }
        $ch = Get-ClipFinishChoice $e $Pack
        $opt = $null; if ((Get-ClipHasRecord $e) -and $e.record.PSObject.Properties['options'] -and $e.record.options -and $e.record.options.PSObject.Properties['finish']) { $opt = $e.record.options.finish }
        $o.On = [bool]$ch.On; $o.Own = [bool]$opt
        foreach ($k in $script:LibFinishNodes) {
            $v = $true
            if ($Pack.Ok -and $ch.Nodes.Contains($k)) { $v = [bool]$ch.Nodes[$k] } elseif ($opt -and $opt.PSObject.Properties['nodes'] -and $opt.nodes -and $opt.nodes.PSObject.Properties[$k]) { $v = [bool]$opt.nodes.$k }
            $o.Nodes[$k] = $v
        }
        if ($ch.Global -eq 'off') { $o.Why = 'Off for every clip: House finish in Resolve is Off in Settings.'; $o.Tip = $o.Why }
        elseif (-not $Pack.Ok) { $s = Get-LibFinishSaid ([string]$Pack.Why); $o.Why = $s.Line; $o.Tip = $s.Tip }
        $ok = (-not $o.Why); $o.Enabled = $ok; $o.NodesEnabled = ($ok -and [bool]$ch.On); $o.DefaultEnabled = ($ok -and [bool]$opt)
        $word = $(if ($ch.Global -eq 'clips') { 'only clips you turn on' } else { 'every clip' })
        if (-not $o.Why) { $o.Why = $(if ($opt) { "This clip's own setting. In Settings: $word." } else { "The default from Settings: $word." }) }
    } catch { Add-SilentError $_; $o.Why = "The house finish could not be read for this clip: $($_.Exception.Message)"; $o.Tip = $o.Why; $o.Enabled = $false; $o.NodesEnabled = $false; $o.DefaultEnabled = $false }
    return $o
}
