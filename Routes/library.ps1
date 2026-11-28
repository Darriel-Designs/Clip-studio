# Routes for the Library page (Web\pages\library): its two views behind one switch, as today (Clip-Home.ps1 LibAll / LibFinished).
#   All clips  (today Library-Page.ps1): every clip record at every stage (Clip-Record.ps1 Get-LibraryRows), the numbers typed after posting (Set-ClipRecordNumbers).
#   Finished   (today Clip-Library.ps1): every finished clip, watched, saved as ready to post, sent to CapCut, changed, talked through, opened in Resolve.
# Every word and number the page shows comes from the engine through here. Logic that lives only inside a WPF screen file is copied in, marked "COPIED FROM".
# ASCII-only source. No Windows-only call of its own.
#   GET  /api/library/rows?stage=&rec=            All clips: the rows (Get-LibraryRows, filtered), the recordings and stages to filter by
#   POST /api/library/sync         {}             All clips on entering: Add-MissingClipRecords (a write, so a POST the page sends on enter)
#   POST /api/library/numbers      { recording, clip, likes, saves, shares, views }   Set-ClipRecordNumbers ... 'you'
#   GET  /api/library/finished?filter=&clip=      Finished: the clips (COPIED Get-Made), the counts, and the chosen clip's details
#   POST /api/library/seen         { path }       playing a clip marks it watched (Set-ClipSeen), as today
#   POST /api/library/ready        { path, anyway }   Save-ClipToPost, then status 'saved' and Save-ClipStages, as today
#   POST /api/library/capcut       { path }       Send-ClipToCapCut
#   POST /api/library/delete       { path }       not available until the engine has a cross-platform "to the bin" (today: the Windows Recycle Bin)
#   POST /api/library/change       { path, ask | undo, fromChat }   a job: Change-Clip.ps1 -Ask / -PlanFile / -Undo; when it ends from the chat, its end step writes the note into the chat
#   POST /api/library/chat         { path, text } a job: Chat-Clip.ps1
#   GET  /api/library/chat?path=                  the chat so far (the file Chat-Clip.ps1 keeps, in the ChatDir seam's folder under -TestHooks)
#   POST /api/library/chat-clear   { path }       forget this clip's chat
#   GET  /api/library/askhint                     whether Claude is connected (Get-AnthropicKey, Get-ClaudeCliStatus): which hint the Changes tab shows
#   POST /api/library/resolve      { path, kind }  a job: the engine's Resolve worker (open | notes); refused in plain words until the engine has it
. (Join-Path $script:CoreRoot 'Stages.ps1')      # Save-ClipToPost (Post-Rule.ps1), Save-ClipStages, Get-ClipPostGate
if (-not (Get-Command Get-ClipFinishPack -ErrorAction SilentlyContinue)) { . (Join-Path $script:CoreRoot 'Resolve-Finish.ps1') }      # R4: the house finish in Resolve, per clip (Get-ClipFinishChoice, Set-ClipFinishOption)

$script:LibInv = [Globalization.CultureInfo]::InvariantCulture
# COPIED FROM Clip-Library.ps1:17
$script:LibLayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
# COPIED FROM Library-Page.ps1:19-20
$script:LibStages = @('found', 'designed', 'built', 'his notes', 'approved', 'rendered', 'posted')
$script:LibStageWord = @{ 'found' = 'Found'; 'designed' = 'Designed'; 'built' = 'Built'; 'his notes' = 'Your notes'; 'approved' = 'Approved'; 'rendered' = 'Rendered'; 'posted' = 'In Post' }
$script:LibFromChat = ' [from the chat]'      # marks a change job's note: its end step writes the chat note only for those
$script:LibResolveWorker = 'Resolve-Worker.ps1'      # the fixed engine script the Resolve job needs (today Clip-Library.ps1:384-416 writes one to a temp file and runs it)

function Get-LibStageWord([string]$s) { if ($script:LibStageWord.ContainsKey($s)) { return [string]$script:LibStageWord[$s] }; if ($s) { return $s.Substring(0, 1).ToUpper() + $s.Substring(1) }; return 'Not known' }      # COPIED FROM Library-Page.ps1:145
# The local time a value names, written one way for the page ('yyyy-MM-ddTHH:mm:ss', read as local time), or '' when there is none.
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
# COPIED FROM Clip-Library.ps1:19-23 (Read-Meta), 27-30 (Get-SavedName), 31-47 (Get-Made). Two changes, both so it runs off Windows and both the same on Windows:
# the files come from the engine's own list (Get-MadeClipFiles, the list /media/clip serves; Get-Made walked the same folders with the same "\Formatted" test), and
# the "AI cuts" folder is told by its name rather than by a backslash pattern. Get-Made's own name pattern (no " v2" versions) is kept as it is.
function Read-LibMeta([string]$dir) {
    $f = Join-Path $dir 'clips.json'
    if (Test-Path -LiteralPath $f) { try { return @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @()
}
function Get-LibSavedName($m) {
    $t = ([string]$m.Title) -replace '[\\/:*?"<>|]', ''
    if ($t) { return "$t ($($m.Kind)).mp4" } else { return $m.File.Name }
}
function New-LibMadeItem([IO.FileInfo]$f, $seenMap, $metaCache) {
    $m = [regex]::Match($f.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$')
    if (-not $m.Success) { return $null }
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
function Get-LibMade {
    $seenMap = Get-SeenMap; $cache = @{}; $list = @()
    foreach ($f in @(Get-MadeClipFiles)) { $o = New-LibMadeItem $f $seenMap $cache; if ($o) { $list += $o } }
    return @($list | Sort-Object { $_.File.LastWriteTime } -Descending)
}
# One finished clip named by its path under the recordings folder: only a file the engine lists AND Get-Made would show. $null otherwise.
function Get-LibMadeByRel([string]$Rel) {
    $f = Resolve-ClipFile $Rel; if (-not $f) { return $null }
    return (New-LibMadeItem $f (Get-SeenMap) @{})
}
# COPIED FROM Clip-Library.ps1:265 (the filter) and 271-272 (the counts)
function Get-LibShown($made, [string]$flt) { return @($made | Where-Object { $flt -eq 'all' -or ($flt -eq 'saved' -and $_.Saved) -or ($flt -eq 'new' -and -not $_.Saved) }) }

# The chosen clip, as the right column shows it. COPIED FROM Clip-Library.ps1:283 (Undo allowed), 288 (the kind lines' facts), 289-295 (structure, why, story), 297-302 (the check).
function Get-LibDetail($m) {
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
        Rel = (Get-RelPath $m.File.FullName); Path = $m.File.FullName; Base = $m.Base; Layout = $m.Layout; Kind = $m.Kind; Tag = ($m.Tag -replace 'x', ':'); Ai = [bool]$m.Ai
        Title = [string]$m.Title; SongTitle = (Get-LibSongTitle $meta); Shown = (Get-ClipShownName $meta $m.Base -WithTime); Rank = $(if ($m.Rank) { [int]$m.Rank } else { $null }); At = [string]$m.At; Rec = [string]$m.Rec; RecDir = (Split-Path $m.Dir -Leaf); RecWhen = (Get-LibRecWhen $m.Rec)
        SizeMb = ('{0:N0}' -f ($m.File.Length / 1MB)); Made = (Format-LibWhen $m.File.LastWriteTime); Saved = [bool]$m.Saved; Seen = [bool]$m.Seen
        Structure = $struct; Why = $why; Story = $story; Check = $check; CanUndo = [bool]$prevOk
        SaveWord = $(if ($m.Saved) { 'In Post (add again)' } else { 'Ready to post' }); Timelines = @($tls)
    }
}
function Get-LibCard($m) {
    return [ordered]@{ Rel = (Get-RelPath $m.File.FullName); Kind = $m.Kind; Title = [string]$m.Title; SongTitle = (Get-LibSongTitle $m.Meta); Shown = (Get-ClipShownName $m.Meta $m.Base -WithTime); Rank = $(if ($m.Rank) { [int]$m.Rank } else { $null }); At = [string]$m.At
        Rec = [string]$m.Rec; RecWhen = (Get-LibRecWhen $m.Rec); Made = (Format-LibWhen $m.File.LastWriteTime); Saved = [bool]$m.Saved; Seen = [bool]$m.Seen; CheckMark = [string]$m.Check.Mark; CheckTip = [string]$m.Check.Tip; Wide = ($m.Tag -eq '16x9') }
}

Register-ClipRoute -Method GET -Page library -Path '/api/library/finished' -Handler {
    param($R)
    $flt = [string](Get-ClipQuery $R 'filter'); if ($flt -notin 'all', 'new', 'saved') { $flt = 'all' }
    $made = @(Get-LibMade); $show = @(Get-LibShown $made $flt)
    $want = [string](Get-ClipQuery $R 'clip'); $pick = $null
    if ($want) { $pick = @($show | Where-Object { (Get-RelPath $_.File.FullName) -eq $want }) | Select-Object -First 1 }
    if (-not $pick -and $show.Count) { $pick = $show[0] }
    Out-ClipJson ([ordered]@{
        Filter = $flt; Total = $made.Count; Shown = $show.Count; Unseen = @($show | Where-Object { -not $_.Seen }).Count
        ReadyToPost = @(Get-ReadyToPostClips).Count      # the ONE count of "ready to post": what he saved with Ready to post (Home's and the shell's count; Common.ps1 Get-ReadyToPostClips)
        Clips = @($show | ForEach-Object { Get-LibCard $_ }); Clip = $(if ($pick) { Get-LibDetail $pick } else { $null })
    })
}
Register-ClipRoute -Method POST -Page library -Path '/api/library/seen' -MaxBody 2048 -Handler {
    param($R)
    $f = Resolve-ClipFile ([string]$R.Body.path); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    if (Test-ClipSeen $f) { return (Out-ClipDone '' @{ Seen = $true }) }
    Use-ClipLock { Set-ClipSeen $f }
    Out-ClipDone "marked watched: $($f.Name) (seen-clips.json)" @{ Seen = $true }
}
# COPIED FROM Clip-Library.ps1:325-342 (Ready to post). A refusal comes back as a 409 with the gate's line and why; pressing again sends anyway = $true, "your call".
Register-ClipRoute -Method POST -Page library -Path '/api/library/ready' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    if ($null -ne $R.Body.anyway -and -not ($R.Body.anyway -is [bool])) { return (Out-ClipError 400 'Anyway is true or false.') }
    $anyway = ($R.Body.anyway -eq $true)
    $name = Get-LibSavedName $m
    $res = $null
    try { $res = Use-ClipLock { Save-ClipToPost $m.File.FullName (Get-PostedFolder) $name (Join-Path $m.Dir 'clips.json') $m.Base $m.Layout -Anyway:$anyway } }
    catch { Add-SilentError $_; return (Out-ClipError 500 "It could not be sent to the Post tab: $($_.Exception.Message)") }
    if (-not $res.Ok) {
        Write-ClipLog "library.ready : $($m.File.Name): not saved as ready to post: $($res.Gate.Why)"
        return (Out-ClipJson ([ordered]@{ ok = $false; Refused = $true; Line = [string]$res.Gate.Line; Why = [string]$res.Gate.Why }) 409)
    }
    Update-ClipMeta (Join-Path $m.Dir 'clips.json') $m.Base @{ status = 'saved' }
    try { Save-ClipStages (Join-Path $m.Dir 'clips.json') $m.Base } catch { Add-SilentError $_ }
    Out-ClipDone "$($m.File.Name): saved to Posted as $name$(if ($res.Gate.Anyway) { ' (passed for posting by you: it had not passed its check)' })" @{ Anyway = [bool]$res.Gate.Anyway; Name = $name }
}
# COPIED FROM Clip-Library.ps1:369-379 (Send to CapCut). The status is written only when it was sent (today it is written even when CapCut is not installed).
Register-ClipRoute -Method POST -Page library -Path '/api/library/capcut' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $name = "$(if ($m.Title) { $m.Title } else { "Clip $([int]$m.Rank)" }) ($($m.Kind))"
    $msg = $null
    try { $msg = [string](Send-ClipToCapCut $m.File.FullName $name) } catch { return (Out-ClipError 500 "It could not be sent to CapCut: $($_.Exception.Message)") }
    if ($msg -like 'Sent*') { Update-ClipMeta (Join-Path $m.Dir 'clips.json') $m.Base @{ status = 'capcut' }; return (Out-ClipDone "$($m.File.Name): sent to CapCut as made" @{ Said = $msg }) }
    Out-ClipDone '' @{ Said = $msg }
}
# Delete clip: today the file goes to the Windows Recycle Bin (Clip-Library.ps1:356-367, a .NET call that only Windows has) and its .fcpxml is removed. A route file may not make that
# call; the engine is asked for Remove-MadeClip (to the bin on Windows and on a Mac). Until it exists the page is told so in plain words and nothing is deleted.
Register-ClipRoute -Method POST -Page library -Path '/api/library/delete' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    if (-not (Get-Command Remove-MadeClip -ErrorAction SilentlyContinue)) { return (Out-ClipError 501 'Not available yet: deleting needs the engine''s move to the bin.') }
    try { Remove-MadeClip $m.File.FullName } catch { return (Out-ClipError 500 "Could not delete it: $($_.Exception.Message)") }
    Out-ClipDone "$($m.File.Name): sent to the bin"
}

# ---------- Finished: changes and the chat ----------
function Get-LibTempFile([string]$what, [string]$ext = '.json') { return (Join-Path (Get-ClipTempDir) ('clipstudio-web-library-' + $what + '-' + [Guid]::NewGuid().ToString('N') + $ext)) }
# COPIED FROM Clip-Library.ps1:455-475 (Start-Change): -Undo, or the editor's own settings (text starting with "{") as a plan file, or the request in words.
Register-ClipJob -Page library -Name change -Key { param($Body) [string]$Body.path } -Start {
    param($Body)
    $m = Get-LibMadeByRel ([string]$Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $undo = ($Body.undo -eq $true)
    $ask = ([string]$Body.ask).Trim()
    if (-not $undo -and -not $ask) { return (Out-ClipError 400 'Type what you want changed first.') }
    if ($ask.Length -gt 8000) { return (Out-ClipError 400 'That request is too long.') }
    $res = Get-LibTempFile 'change'
    $a = @('-File', $m.File.FullName, '-ResultFile', $res)
    if ($undo) { $a += '-Undo' }
    elseif ($ask.StartsWith('{')) { $plan = "$res.plan.json"; [IO.File]::WriteAllText($plan, $ask, (New-Object Text.UTF8Encoding($false))); $a += @('-PlanFile', $plan) }
    else { $a += @('-Ask', $ask) }
    if ($null -ne $Body.fromChat -and -not ($Body.fromChat -is [bool])) { return (Out-ClipError 400 'fromChat is true or false.') }
    $r = Start-ClipJobChild 'Change-Clip.ps1' $a
    $r.ResultFile = $res; $r.Note = $(if ($undo) { "undo $($m.File.Name)" } else { "change $($m.File.Name)" }) + $(if ($Body.fromChat -eq $true) { $script:LibFromChat } else { '' })
    return $r
} -Progress { param($Job) '' } -OnEnd {
    param($Job, $Result)
    # COPIED FROM Clip-Library.ps1:498-507 (Add-ChatNote) and 555 (the note): after a change the chat asked for, what happened goes into the chat, so Claude reads it next time.
    # Done here, when the job ends, whichever request sees it end: the page does not have to be there.
    if (-not ([string]$Job.Note).EndsWith($script:LibFromChat)) { return 'not started from the chat: no note' }
    $m = Get-LibMadeByRel ([string]$Job.Key); if (-not $m) { return 'the clip is gone: no note' }
    $r = $Result
    $note = $(if (-not $r) { '[Clip Studio] The change did not finish, so the clip is as it was.' } elseif ($r.ok) { "[Clip Studio] Done. $([string]$r.summary)$(if ($r.cannot) { " Part of it is not possible yet and has been sent to the builder." }) Undo is under Ask for changes." } else { "[Clip Studio] Not changed. $([string]$r.summary)" })
    $f = Get-LibChatFile $m
    Use-ClipLock {
        $hist = @(Read-LibChat $m)
        $hist += [pscustomobject]@{ role = 'bot'; text = $note; apply = '' }
        New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
        Save-TextSafe $f (ConvertTo-Json @($hist) -Depth 4)
    }
    return "the chat about $($m.File.Name) was told what the change did"
}
# COPIED FROM Clip-Library.ps1:533-542 (Start-Chat)
Register-ClipJob -Page library -Name chat -Key { param($Body) [string]$Body.path } -Start {
    param($Body)
    $m = Get-LibMadeByRel ([string]$Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $text = ([string]$Body.text).Trim(); if (-not $text) { return (Out-ClipError 400 'Type a message first.') }
    if ($text.Length -gt 600) { return (Out-ClipError 400 'A message is 600 characters at most.') }
    $res = Get-LibTempFile 'chat'; $msg = "$res.msg.txt"
    [IO.File]::WriteAllText($msg, $text, (New-Object Text.UTF8Encoding($false)))
    $r = Start-ClipJobChild 'Chat-Clip.ps1' @('-File', $m.File.FullName, '-MessageFile', $msg, '-ResultFile', $res)
    $r.ResultFile = $res; $r.Note = "chat about $($m.File.Name)"
    return $r
}
# COPIED FROM Clip-Library.ps1:482 (Get-ChatFile): the chat Chat-Clip.ps1 keeps for one clip
function Get-LibChatFile($m) { $d = Get-ClipSeam 'ChatDir'; if (-not $d) { $d = Join-Path (Get-ClipTempDir) 'clip-chat' }; return (Join-Path $d (($m.File.BaseName -replace '[^\w\- ]', '_') + '.json')) }
function Read-LibChat($m) { $f = Get-LibChatFile $m; $h = @(); if (Test-Path -LiteralPath $f) { try { $h = @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }; return @($h) }
# COPIED FROM Clip-Library.ps1:514-522 (Load-Chat) and 491 (the button's tooltip): who said each line, and only the newest suggestion keeps its "Make this change" button
Register-ClipRoute -Method GET -Page library -Path '/api/library/chat' -Handler {
    param($R)
    $m = Get-LibMadeByRel (Get-ClipQuery $R 'path'); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $hist = @(Read-LibChat $m); $last = $hist.Count - 1; $k = 0; $out = @()
    foreach ($h in $hist) {
        $txt = ([string]$h.text) -replace '\s*\(You told Clip Studio to do this: .*\)\s*$', ''
        $who = $(if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' })
        $apply = $(if ($k -eq $last) { [string]$h.apply } else { '' }); $applyTip = ''
        if ($apply) { $applyTip = $(try { if ($apply.StartsWith('{')) { $pj = $apply | ConvertFrom-Json; if ($pj.summary) { [string]$pj.summary } else { 'Makes the change described above.' } } else { $apply } } catch { 'Makes the change described above.' }) }
        $out += [ordered]@{ Who = $who; Text = ($txt -replace '^\[Clip Studio\]\s*', ''); Apply = $apply; ApplyTip = $applyTip }; $k++
    }
    Out-ClipJson ([ordered]@{ Lines = @($out) })
}
Register-ClipRoute -Method POST -Page library -Path '/api/library/chat-clear' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -eq 'library.chat' -and $j.Key -eq [string]$R.Body.path) { Update-ClipJobState $j; if ($j.State -eq 'running') { return (Out-ClipError 409 'Claude is still answering about this clip.') } } }
    $f = Get-LibChatFile $m; if (-not (Test-Path -LiteralPath $f)) { return (Out-ClipDone '') }
    Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    Out-ClipDone "forgot the chat about $($m.File.Name)"
}
# COPIED FROM Clip-Library.ps1:449-454 (Set-AskHint): which hint shows under Ask for changes
Register-ClipRoute -Method GET -Page library -Path '/api/library/askhint' -Handler {
    param($R)
    $ok = [bool](Get-AnthropicKey)
    if (-not $ok) { try { $ok = [bool](Get-ClaudeCliStatus).LoggedIn } catch { Add-SilentError $_ } }
    Out-ClipJson ([ordered]@{ Connected = $ok })
}
# Open in Resolve and Bring my notes in: today Clip-Library.ps1:384-416 writes its worker script to a temp file and runs it hidden. The web build needs that worker as a fixed
# engine script (Resolve-Worker.ps1: -Kind open|notes -MetaFile -Base -Layout -ResultFile, answering { ok, said, show }). Until the engine has it, the page is told so.
Register-ClipJob -Page library -Name resolve -Key { param($Body) [string]$Body.path } -Start {
    param($Body)
    $m = Get-LibMadeByRel ([string]$Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $kind = [string]$Body.kind; if ($kind -notin 'open', 'notes') { return (Out-ClipError 400 'Open or notes.') }
    if (-not (Test-Path -LiteralPath (Join-Path $script:CoreRoot $script:LibResolveWorker))) { return (Out-ClipError 501 'Not available yet: Resolve needs the engine''s Resolve worker script.') }
    $res = Get-LibTempFile 'resolve'
    $r = Start-ClipJobChild $script:LibResolveWorker @('-Kind', $kind, '-MetaFile', (Join-Path $m.Dir 'clips.json'), '-Base', $m.Base, '-Layout', $m.Layout, '-ResultFile', $res)
    $r.ResultFile = $res; $r.Note = "Resolve ($kind) for $($m.File.Name)"
    return $r
}

# ---------- All clips ----------
# COPIED FROM Library-Page.ps1:212-218 (ConvertTo-CleanNumber): " 1200 ", "1,200", "1.2k", "1.5m" become the whole number; anything else is handed on unchanged, so the record
# refuses it with its own plain sentence.
function ConvertTo-LibCleanNumber([string]$text) {
    $s = ([string]$text).Trim(); if (-not $s) { return '' }
    if ($s -match '^\d{1,3}(,\d{3})+$') { return ($s -replace ',', '') }
    $m = [regex]::Match($s, '^(\d+(?:\.\d+)?)\s*([kKmM])$')
    if ($m.Success) { $mult = if ($m.Groups[2].Value -match '[kK]') { 1000 } else { 1000000 }; return [string][decimal]::Round([decimal]::Parse($m.Groups[1].Value, $script:LibInv) * $mult) }
    return $s
}
function Get-LibRowJson($r, $FinishPack = $null) {
    $e = $null; try { $e = Get-ClipEntry $r.MetaFile $r.Clip } catch { Add-SilentError $_ }
    $fin = $null; if ($r.Finished) { $f = Resolve-ClipFile (Get-RelPath ([string]$r.Finished)); if ($f) { $fin = Get-RelPath $f.FullName } }
    return [ordered]@{
        Recording = [string]$r.Recording; RecWhen = (Get-LibRecWhen $r.Recording); Clip = [string]$r.Clip; At = (Get-LibAt $r.Clip)
        Title = $(if ($r.Title -and [string]$r.Title -ne 'not written') { [string]$r.Title } else { '' }); SongTitle = (Get-LibSongTitle $e); Shown = $(if ($e) { Get-ClipShownName $e ([string]$r.Clip) -WithTime } else { Get-ClipShownName $null ([string]$r.Clip) -WithTime })
        Stage = [string]$r.Stage; StageWord = (Get-LibStageWord ([string]$r.Stage)); LastChange = (Format-LibWhen $r.LastChange)
        Likes = $r.Likes; Saves = $r.Saves; Shares = $r.Shares; Views = $r.Views; Finished = $fin; FinishedName = [string]$r.FinishedName; Finish = (Get-LibFinishView $e $FinishPack)
    }
}
Register-ClipRoute -Method GET -Page library -Path '/api/library/rows' -Handler {
    param($R)
    $rows = @(); $err = ''
    try { $rows = @(Get-LibraryRows (Get-RecordingFolder) | ForEach-Object { $_ }) } catch { Add-SilentError $_; $err = "The library could not be read: $($_.Exception.Message)" }
    $stage = [string](Get-ClipQuery $R 'stage'); if ($stage -ne 'all' -and $script:LibStages -notcontains $stage) { $stage = 'all' }
    $recs = @($rows | ForEach-Object { [string]$_.Recording } | Where-Object { $_ } | Sort-Object -Unique)
    $rec = [string](Get-ClipQuery $R 'rec'); if ($rec -ne 'all' -and $recs -notcontains $rec) { $rec = 'all' }      # COPIED FROM Library-Page.ps1:241
    $show = @($rows | Where-Object { ($stage -eq 'all' -or [string]$_.Stage -eq $stage) -and ($rec -eq 'all' -or [string]$_.Recording -eq $rec) })      # COPIED FROM Library-Page.ps1:174
    Use-LibFinishSeam; $finPack = $null; try { $finPack = Get-ClipFinishPack } catch { Add-SilentError $_ }      # read once for every row
    Out-ClipJson ([ordered]@{
        Stage = $stage; Rec = $rec; Total = $rows.Count; Shown = $show.Count; Error = $err
        Stages = @($script:LibStages | ForEach-Object { [ordered]@{ Value = $_; Text = (Get-LibStageWord $_) } })
        Recordings = @($recs | ForEach-Object { [ordered]@{ Value = $_; When = (Get-LibRecWhen $_) } })
        Rows = @($show | ForEach-Object { Get-LibRowJson $_ $finPack })
    })
}
# COPIED FROM Library-Page.ps1:333 (Enter-Page): a record for every clip that has none, made when the page is entered
Register-ClipRoute -Method POST -Page library -Path '/api/library/sync' -MaxBody 256 -Handler {
    param($R)
    $n = 0
    try { $n = [int](Use-ClipLock { Add-MissingClipRecords (Get-RecordingFolder) }) } catch { Add-SilentError $_; return (Out-ClipError 500 "Some clips could not be added to the library: $($_.Exception.Message)") }
    if ($n -le 0) { return (Out-ClipDone '' @{ Made = 0 }) }
    Out-ClipDone "made $n clip record$(if ($n -ne 1) { 's' }) (clips.json)" @{ Made = $n }
}
# ---------- the house finish in Resolve, per clip (R4, W-0626) ----------
# As Library-Page.ps1's Show-Finish and Save-Finish do it on Windows (skin 7e16d06): the starting state is the clip's own choice (Get-ClipFinishChoice: its own
# setting, else the Settings switch); a change is written at once with every node's value (Set-ClipFinishOption); Use the default takes the clip's own setting
# away. Greyed, with the reason, while the finish pack is not complete or Settings says Off. Nothing here talks to Resolve.
# TEST ONLY: the FinishDir seam (-TestHooks) points Resolve-Finish.ps1 at a made-up Finish folder, as the Windows tests' ClipFinishDirOverride does.
function Use-LibFinishSeam { $d = Get-ClipSeam 'FinishDir'; if ($d) { $script:ClipFinishDirOverride = $d } }
$script:LibFinishNodes = @('curve', 'edge', 'grain')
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
# What the house finish did on one Resolve timeline (record.timelines[i].finish): its word and the recorded sentence (Clip-Library.ps1's Show-ResolveRows).
function Get-LibTimelineFinish($t) {
    $f = $null; if ($t -and $t.PSObject.Properties['finish']) { $f = $t.finish }
    $st = $(if ($f -and [string]$f.state) { [string]$f.state } else { '' })
    $word = switch ($st) { 'applied' { 'applied' } 'partly' { 'partly applied' } 'failed' { 'failed' } default { 'not recorded' } }
    $said = @(); if ($f) { $said = @(@([string]$f.said) + @($f.problems | ForEach-Object { [string]$_ }) | Where-Object { $_ }) }
    return [ordered]@{ State = $st; Word = $word; Failed = ($st -eq 'failed'); Tip = $(if ($said.Count) { $said -join ' ' } elseif ($f) { "House finish $word." } else { 'This timeline was built before the house finish was recorded.' }) }
}
# { recording, clip, on: bool, nodes: { curve, edge, grain: bool } } or { recording, clip, default: true }. Refused (409) while the pack is not complete or Settings says Off.
Register-ClipRoute -Method POST -Page library -Path '/api/library/finish' -MaxBody 1024 -Handler {
    param($R)
    Use-LibFinishSeam
    $b = $R.Body; if (-not $b) { return (Out-ClipError 400 'Nothing was sent.') }
    $recName = [string]$b.recording; $clip = [string]$b.clip
    $row = @(Get-LibraryRows (Get-RecordingFolder) | Where-Object { [string]$_.Recording -eq $recName -and [string]$_.Clip -eq $clip }) | Select-Object -First 1
    if (-not $row -or -not $row.MetaFile) { return (Out-ClipError 404 'Not a clip in the library.') }
    $useDefault = ($b.PSObject.Properties['default'] -and $b.default -eq $true)
    $nd = @{}
    if (-not $useDefault) {
        if (-not ($b.on -is [bool])) { return (Out-ClipError 400 'on is on or off.') }
        foreach ($k in $script:LibFinishNodes) { $v = $(if ($b.nodes) { $b.nodes.$k } else { $null }); if (-not ($v -is [bool])) { return (Out-ClipError 400 "nodes.$k is on or off.") }; $nd[$k] = [bool]$v }
    }
    $pack = Get-ClipFinishPack
    if ((Get-ClipFinishGlobal) -eq 'off') { return (Out-ClipError 409 'House finish in Resolve is Off in Settings, so no clip gets it. Turn it on there first.') }
    if (-not $pack.Ok) { return (Out-ClipError 409 (Get-LibFinishSaid ([string]$pack.Why)).Tip) }
    try {
        if ($useDefault) { [void](Use-ClipLock { Set-ClipFinishOption $row.MetaFile $row.Clip $false -Default }) }
        else { [void](Use-ClipLock { Set-ClipFinishOption $row.MetaFile $row.Clip ([bool]$b.on) -Nodes $nd }) }
    } catch { return (Out-ClipError 400 ([string]$_.Exception.Message)) }
    $view = Get-LibFinishView (Get-ClipEntry $row.MetaFile $row.Clip) $pack
    $said = $(if ($useDefault) { 'This clip follows the choice in Settings again.' } else { "House finish $(if ($b.on) { 'on' } else { 'off' }) for this clip." })
    $what = $(if ($useDefault) { 'back to the Settings default' } else { "$(if ($b.on) { 'on' } else { 'off' }) (curve $($nd.curve), edge $($nd.edge), grain $($nd.grain))" })
    Out-ClipDone "house finish for $clip ($recName): $what (clips.json record.options.finish)" ([ordered]@{ Said = $said; Finish = $view })
}

# COPIED FROM Library-Page.ps1:219-224 (Save-RowNumbers): the four numbers for one clip, through Set-ClipRecordNumbers ... 'you'. A wrong one is refused with its own sentence.
Register-ClipRoute -Method POST -Page library -Path '/api/library/numbers' -MaxBody 2048 -Handler {
    param($R)
    $b = $R.Body; if (-not $b) { return (Out-ClipError 400 'No numbers were sent.') }
    $recName = [string]$b.recording; $clip = [string]$b.clip
    $row = @(Get-LibraryRows (Get-RecordingFolder) | Where-Object { [string]$_.Recording -eq $recName -and [string]$_.Clip -eq $clip }) | Select-Object -First 1
    if (-not $row -or -not $row.MetaFile) { return (Out-ClipError 404 'Not a clip in the library.') }
    $nums = @{}
    foreach ($k in 'likes', 'saves', 'shares', 'views') {
        $v = $b.$k
        if ($null -ne $v -and -not ($v -is [string]) -and -not ($v -is [int]) -and -not ($v -is [long]) -and -not ($v -is [double]) -and -not ($v -is [decimal])) { return (Out-ClipError 400 "$k is a number or empty.") }
        if ($null -ne $v -and ([string]$v).Length -gt 20) { return (Out-ClipError 400 "$k is too long.") }
        $nums[$k] = ConvertTo-LibCleanNumber ([string]$v)
    }
    try { [void](Use-ClipLock { Set-ClipRecordNumbers $row.MetaFile $row.Clip $nums 'you' }) } catch { return (Out-ClipError 400 ([string]$_.Exception.Message)) }
    Out-ClipDone "numbers saved for $clip ($($recName)): likes '$($nums.likes)', saves '$($nums.saves)', shares '$($nums.shares)', views '$($nums.views)' (clips.json)"
}
