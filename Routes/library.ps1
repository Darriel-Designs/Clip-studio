# Routes for the Library page (Web\pages\library): its two views behind one switch, as today (Clip-Home.ps1 LibAll / LibFinished).
#   All clips  (today Library-Page.ps1): every clip record at every stage (Clip-Record.ps1 Get-LibraryRows), the numbers typed after posting (Set-ClipRecordNumbers).
#   Finished   (today Clip-Library.ps1): every finished clip, watched, saved as ready to post, sent to CapCut, changed, talked through, opened in Resolve.
# Every word and number the page shows comes from the engine through here: the Library's own model is Library-Model.ps1, the chat Chat-Model.ps1 (both moved there from
# the blocks this file once copied out of the WPF screens, build plan P6), Resolve's slow part Resolve-Worker.ps1.
# ASCII-only source. No Windows-only call of its own.
#   GET  /api/library/rows?stage=&rec=            All clips: the rows (Get-LibraryRows, Select-LibRows), the recordings and stages to filter by
#   POST /api/library/sync         {}             All clips on entering: Add-MissingClipRecords (a write, so a POST the page sends on enter)
#   POST /api/library/numbers      { recording, clip, likes, saves, shares, views }   Save-LibRowNumbers
#   GET  /api/library/finished?filter=&clip=      Finished: the clips (Get-LibMade), the counts, and the chosen clip's details (Get-LibDetail)
#   POST /api/library/seen         { path }       playing a clip marks it watched (Set-ClipSeen), as today
#   POST /api/library/ready        { path, anyway }   Save-LibReadyToPost (the Post rule, then status 'saved' and Save-ClipStages), as today
#   POST /api/library/capcut       { path }       Send-LibToCapCut
#   POST /api/library/delete       { path }       Remove-MadeClip: to this machine's bin, and its .fcpxml; "Not available yet" (501) until the engine has the bin (Platform.ps1)
#   POST /api/library/show         { path }       Show-MadeClip: the file in its folder; "Not available yet" (501) until the engine has Show file (Platform.ps1)
#   POST /api/library/change       { path, ask | undo, fromChat }   a job: Change-Clip.ps1 -Ask / -PlanFile / -Undo; when it ends from the chat, its end step writes the note into the chat
#   POST /api/library/chat         { path, text } a job: Chat-Clip.ps1
#   GET  /api/library/chat?path=                  the chat so far (the file Chat-Clip.ps1 keeps, in the ChatDir seam's folder under -TestHooks)
#   POST /api/library/chat-clear   { path }       forget this clip's chat
#   GET  /api/library/askhint                     whether Claude is connected (Test-ClipAskConnected): which hint the Changes tab shows
#   POST /api/library/resolve      { path, kind }  a job: Resolve-Worker.ps1 -Kind open | notes; its result { ok, said, show }
. (Join-Path $script:CoreRoot 'Library-Model.ps1')      # the Library's model (it loads Stages.ps1 for Save-ClipToPost and Resolve-Finish.ps1 for the house finish)
. (Join-Path $script:CoreRoot 'Chat-Model.ps1')         # the chat about a clip

$script:LibFromChat = ' [from the chat]'      # marks a change job's note: its end step writes the chat note only for those
$script:LibResolveWorker = 'Resolve-Worker.ps1'

# One finished clip named by its path under the recordings folder: only a file the engine lists AND the Library would show. $null otherwise.
function Get-LibMadeByRel([string]$Rel) {
    $f = Resolve-ClipFile $Rel; if (-not $f) { return $null }
    return (New-LibMadeItem $f (Get-SeenMap) @{})
}

# ---------- Finished: the clips ----------
Register-ClipRoute -Method GET -Page library -Path '/api/library/finished' -Handler {
    param($R)
    $flt = [string](Get-ClipQuery $R 'filter'); if ($flt -notin 'all', 'new', 'saved') { $flt = 'all' }
    $made = @(Get-LibMade); $show = @(Get-LibShown $made $flt)
    $want = [string](Get-ClipQuery $R 'clip'); $pick = $null
    if ($want) { $pick = @($show | Where-Object { (Get-RelPath $_.File.FullName) -eq $want }) | Select-Object -First 1 }
    if (-not $pick -and $show.Count) { $pick = $show[0] }
    Out-ClipJson ([ordered]@{
        Filter = $flt; Total = $made.Count; Shown = $show.Count; Unseen = @($show | Where-Object { -not $_.Seen }).Count
        Bin = (Get-ClipBinWord)      # where Delete clip sends it, the page's word (M7; Platform.ps1)
        ReadyToPost = @(Get-ReadyToPostClips).Count      # the ONE count of "ready to post": what he saved with Ready to post (Home's and the shell's count; Common.ps1 Get-ReadyToPostClips)
        Clips = @($show | ForEach-Object { Get-LibCard $_ (Get-RelPath $_.File.FullName) }); Clip = $(if ($pick) { Get-LibDetail $pick (Get-RelPath $pick.File.FullName) } else { $null })
    })
}
Register-ClipRoute -Method POST -Page library -Path '/api/library/seen' -MaxBody 2048 -Handler {
    param($R)
    $f = Resolve-ClipFile ([string]$R.Body.path); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    if (Test-ClipSeen $f) { return (Out-ClipDone '' @{ Seen = $true }) }
    Use-ClipLock { Set-ClipSeen $f }
    Out-ClipDone "marked watched: $($f.Name) (seen-clips.json)" @{ Seen = $true }
}
# Ready to post: a refusal comes back as a 409 with the gate's line and why; pressing again sends anyway = $true, "your call".
Register-ClipRoute -Method POST -Page library -Path '/api/library/ready' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    if ($null -ne $R.Body.anyway -and -not ($R.Body.anyway -is [bool])) { return (Out-ClipError 400 'Anyway is true or false.') }
    $anyway = ($R.Body.anyway -eq $true)
    $res = $null
    try { $res = Use-ClipLock { Save-LibReadyToPost $m $anyway } }
    catch { Add-SilentError $_; return (Out-ClipError 500 "It could not be sent to the Post tab: $($_.Exception.Message)") }
    if (-not $res.Ok) {
        Write-ClipLog "library.ready : $($m.File.Name): not saved as ready to post: $($res.Why)"
        return (Out-ClipJson ([ordered]@{ ok = $false; Refused = $true; Line = [string]$res.Line; Why = [string]$res.Why }) 409)
    }
    Out-ClipDone "$($m.File.Name): saved to Posted as $($res.Name)$(if ($res.Anyway) { ' (passed for posting by you: it had not passed its check)' })" @{ Anyway = [bool]$res.Anyway; Name = $res.Name }
}
Register-ClipRoute -Method POST -Page library -Path '/api/library/capcut' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $s = $null
    try { $s = Send-LibToCapCut $m } catch { return (Out-ClipError 500 "It could not be sent to CapCut: $($_.Exception.Message)") }
    if ($s.Sent) { return (Out-ClipDone "$($m.File.Name): sent to CapCut as made" @{ Said = $s.Said }) }
    Out-ClipDone '' @{ Said = $s.Said }
}
# Delete clip: Remove-MadeClip (the bin on Windows and on a Mac, and the .fcpxml). Until the engine has the bin, the page is told so in plain words and nothing is deleted.
Register-ClipRoute -Method POST -Page library -Path '/api/library/delete' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $r = $null; try { $r = Remove-MadeClip $m.File.FullName } catch { return (Out-ClipError 500 "Could not delete it: $($_.Exception.Message)") }
    if (-not $r.ok) { return (Out-ClipError $(if ($r.PSObject.Properties['missing'] -and $r.missing) { 501 } else { 500 }) ([string]$r.said)) }
    Out-ClipDone "$($m.File.Name): sent to the bin" @{ Said = [string]$r.said }
}
# Show file: Show-MadeClip (the file in its folder on this machine). Until the engine has Show file, the answer says where the file is.
Register-ClipRoute -Method POST -Page library -Path '/api/library/show' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $r = Show-MadeClip $m.File.FullName
    if (-not $r.ok) { return (Out-ClipError $(if ($r.PSObject.Properties['missing'] -and $r.missing) { 501 } else { 500 }) ([string]$r.said)) }
    Out-ClipDone '' @{ Said = [string]$r.said }
}

# ---------- Finished: changes and the chat ----------
function Get-LibTempFile([string]$what, [string]$ext = '.json') { return (Join-Path (Get-ClipTempDir) ('clipstudio-web-library-' + $what + '-' + [Guid]::NewGuid().ToString('N') + $ext)) }
# the chat file of one finished clip: the ChatDir seam's folder under -TestHooks, else the engine's own (Chat-Model.ps1)
function Get-LibChatFile($m) { return (Get-ClipChatFile $m.File.BaseName (Get-ClipSeam 'ChatDir')) }
Register-ClipJob -Page library -Name change -Key { param($Body) [string]$Body.path } -Start {
    param($Body)
    $m = Get-LibMadeByRel ([string]$Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $undo = ($Body.undo -eq $true)
    if ($null -ne $Body.fromChat -and -not ($Body.fromChat -is [bool])) { return (Out-ClipError 400 'fromChat is true or false.') }
    $res = Get-LibTempFile 'change'
    $a = Get-LibChangeArgs $m $undo ([string]$Body.ask) $res; if ($a.Error) { return (Out-ClipError 400 $a.Error) }
    $r = Start-ClipJobWithStop 'Change-Clip.ps1' $a.Args $res      # Routes\jobs.ps1: with -StopFile, which Cancel writes
    $r.ResultFile = $res; $r.Note = $(if ($undo) { "undo $($m.File.Name)" } else { "change $($m.File.Name)" }) + $(if ($Body.fromChat -eq $true) { $script:LibFromChat } else { '' })
    return $r
} -Progress { param($Job) '' } -Cancel { param($Job) Stop-ClipJobWithStop $Job } -OnEnd {
    param($Job, $Result)
    # after a change the chat asked for, what happened goes into the chat (Add-ClipChatNote), so Claude reads it next time. Done here, when the job ends, whichever
    # request sees it end: the page does not have to be there.
    if (-not ([string]$Job.Note).EndsWith($script:LibFromChat)) { return 'not started from the chat: no note' }
    $m = Get-LibMadeByRel ([string]$Job.Key); if (-not $m) { return 'the clip is gone: no note' }
    $f = Get-LibChatFile $m; $note = Get-ClipChangeNote $Result
    Use-ClipLock { Add-ClipChatNote $f $note }
    return "the chat about $($m.File.Name) was told what the change did"
}
Register-ClipJob -Page library -Name chat -Key { param($Body) [string]$Body.path } -Start {
    param($Body)
    $m = Get-LibMadeByRel ([string]$Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    $res = Get-LibTempFile 'chat'
    $a = Get-ClipChatArgs $m.File.FullName ([string]$Body.text) $res; if ($a.Error) { return (Out-ClipError 400 $a.Error) }
    $r = Start-ClipJobWithStop 'Chat-Clip.ps1' $a.Args $res
    $r.ResultFile = $res; $r.Note = "chat about $($m.File.Name)"
    return $r
} -Cancel { param($Job) Stop-ClipJobWithStop $Job }
Register-ClipRoute -Method GET -Page library -Path '/api/library/chat' -Handler {
    param($R)
    $m = Get-LibMadeByRel (Get-ClipQuery $R 'path'); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    Out-ClipJson ([ordered]@{ Lines = @(Get-ClipChatLines @(Read-ClipChat (Get-LibChatFile $m))) })
}
Register-ClipRoute -Method POST -Page library -Path '/api/library/chat-clear' -MaxBody 2048 -Handler {
    param($R)
    $m = Get-LibMadeByRel ([string]$R.Body.path); if (-not $m) { return (Out-ClipError 404 'Not a finished clip.') }
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -eq 'library.chat' -and $j.Key -eq [string]$R.Body.path) { Update-ClipJobState $j; if ($j.State -eq 'running') { return (Out-ClipError 409 'Claude is still answering about this clip.') } } }
    $f = Get-LibChatFile $m; if (-not (Test-Path -LiteralPath $f)) { return (Out-ClipDone '') }
    Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    Out-ClipDone "forgot the chat about $($m.File.Name)"
}
Register-ClipRoute -Method GET -Page library -Path '/api/library/askhint' -Handler {
    param($R)
    Out-ClipJson ([ordered]@{ Connected = [bool](Test-ClipAskConnected) })
}
# Open in Resolve and Bring my notes in: the engine's Resolve worker (Resolve-Worker.ps1), as its own hidden process. Resolve is never started by it.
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
    $sel = Select-LibRows $rows ([string](Get-ClipQuery $R 'stage')) ([string](Get-ClipQuery $R 'rec'))
    Use-LibFinishSeam; $finPack = $null; try { $finPack = Get-ClipFinishPack } catch { Add-SilentError $_ }      # read once for every row
    Out-ClipJson ([ordered]@{
        Stage = $sel.Stage; Rec = $sel.Rec; Total = $rows.Count; Shown = @($sel.Rows).Count; Error = $err
        Stages = @($script:LibStages | ForEach-Object { [ordered]@{ Value = $_; Text = (Get-LibStageWord $_) } })
        Recordings = @($sel.Recordings | ForEach-Object { [ordered]@{ Value = $_; When = (Get-LibRecWhen $_) } })
        Rows = @($sel.Rows | ForEach-Object { Get-LibRowJson $_ $finPack })
    })
}
# All clips on entering (Library-Page.ps1 Enter-Page): a record for every clip that has none
Register-ClipRoute -Method POST -Page library -Path '/api/library/sync' -MaxBody 256 -Handler {
    param($R)
    $n = 0
    try { $n = [int](Use-ClipLock { Add-MissingClipRecords (Get-RecordingFolder) }) } catch { Add-SilentError $_; return (Out-ClipError 500 "Some clips could not be added to the library: $($_.Exception.Message)") }
    if ($n -le 0) { return (Out-ClipDone '' @{ Made = 0 }) }
    Out-ClipDone "made $n clip record$(if ($n -ne 1) { 's' }) (clips.json)" @{ Made = $n }
}
# ---------- the house finish in Resolve, per clip (R4, W-0626) ----------
# As Library-Page.ps1's Show-Finish and Save-Finish do it on Windows (skin 7e16d06): Get-LibFinishView (Library-Model.ps1) and Set-ClipFinishOption. Nothing here talks to Resolve.
# TEST ONLY: the FinishDir seam (-TestHooks) points Resolve-Finish.ps1 at a made-up Finish folder, as the Windows tests' ClipFinishDirOverride does.
function Use-LibFinishSeam { $d = Get-ClipSeam 'FinishDir'; if ($d) { $script:ClipFinishDirOverride = $d } }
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

# The four numbers typed after posting, for one clip (Save-LibRowNumbers). A wrong one is refused with its own sentence.
Register-ClipRoute -Method POST -Page library -Path '/api/library/numbers' -MaxBody 2048 -Handler {
    param($R)
    $b = $R.Body; if (-not $b) { return (Out-ClipError 400 'No numbers were sent.') }
    $recName = [string]$b.recording; $clip = [string]$b.clip
    $row = @(Get-LibraryRows (Get-RecordingFolder) | Where-Object { [string]$_.Recording -eq $recName -and [string]$_.Clip -eq $clip }) | Select-Object -First 1
    if (-not $row -or -not $row.MetaFile) { return (Out-ClipError 404 'Not a clip in the library.') }
    $nums = $null
    try { $nums = Use-ClipLock { Save-LibRowNumbers $row.MetaFile $row.Clip $b } } catch { return (Out-ClipError 400 ([string]$_.Exception.Message)) }
    Out-ClipDone "numbers saved for $clip ($($recName)): likes '$($nums.likes)', saves '$($nums.saves)', shares '$($nums.shares)', views '$($nums.views)' (clips.json)"
}
