# Routes for the Found clips page (Web\pages\review): today's Clip-Review.ps1, with what it runs behind its tabs (Convert-Clip.ps1, Make-Story.ps1, Make-AiCut.ps1,
# Make-FreeCut.ps1, Chat-Clip.ps1, Extend-FoundClip.ps1). Every word and number the page shows about a clip comes from the engine's Found clips model (Review-Model.ps1:
# Get-RvPage, the clip's record in clips.json, the made versions, the chat, Ready to post, Send to CapCut, Delete). This file only checks what a request names, holds
# the server's lock and its jobs, and answers. ASCII-only source.
#   GET  /api/review?rec=<name|all>&clip=<rel>&want=<name>   the streams, the clips of the one shown, and the chosen clip's details (Get-RvPage)
#   GET  /api/review/thumb?path=<rel>         the found clip's list still (Get-RvThumb: 432 x 244, 30 s in, else 1 s in), cached in the temp folder
#   GET  /api/review/clip?path=<rel>[&hear=me|game]   the found clip itself (HTTP Range), or the copy with one sound track that POST hear made
#   GET  /api/review/format?path=<rel>&layout=<k>     a format tile's still, from the format preview job's folder
#   GET  /api/review/chat?path=<rel>          the chat so far for this clip (Chat-Clip.ps1's history file)
#   POST /api/review/save         { path, title, story, rehook, payoff, formats }   Save-RvFields: the record's title, story, rehook, payoff, formats, reviewed
#   POST /api/review/payoff       { path, at }        Payoff is here: the payoff at this second, saved with the fields
#   POST /api/review/caption-from { path, who }       whose words become the captions (record 'captionFrom'); me or game only with separate tracks
#   POST /api/review/hear         { path, who }       both, or a copy with only your mic or only the game (ffmpeg, copied without re-encoding)
#   POST /api/review/skip         { path, ...fields } Not a clip: status 'skipped', nothing deleted
#   POST /api/review/delete       { path }            Delete clip: to the bin through Platform.ps1's Remove-ClipFileToBin; where the engine has none yet, said and nothing deleted
#   POST /api/review/ready        { path, title }     Ready to post: every made version through Save-ClipToPost (the Post rule), the refusals said
#   POST /api/review/capcut       { path, version }   Send to CapCut: the made version being watched, through Send-ClipToCapCut
#   POST /api/review/chat-clear   { path }            forget this clip's chat
#   POST /api/review/chat-plan    { path, plan }      Make it this way: the chat's plan put into the form and the record (Set-RvFormFromChat)
#   POST /api/review/chat-note    { path, text }      a "[Clip Studio]" note in the chat (what the app did with a plan)
#   jobs (Register-ClipJob; watched by GET /api/jobs/status, stopped by POST /api/jobs/cancel):
#   POST /api/review/make         { path, title, story, rehook, payoff, formats, who: me|ai|free }   Make clip: Convert-Clip.ps1 (one format), Make-Story.ps1 (two or
#                                  more), Make-AiCut.ps1 (AI decides), Make-FreeCut.ps1 (AI free hand). One of yours at a time, one of the AI's at a time, as today.
#   POST /api/review/formats      { path, at }        the format tiles' stills (Convert-Clip.ps1 -PreviewDir)
#   POST /api/review/chat         { path, text }      one chat message to Claude about this clip (Chat-Clip.ps1)
#   POST /api/review/earlier      { path, ...fields } +15 s start: Extend-FoundClip.ps1 -Side start (15 more seconds from the full recording; the found clip is replaced)
#   POST /api/review/later        { path, ...fields } +15 s end: Extend-FoundClip.ps1 -Side end. Both are cancelled through their stop file; the answer is the job's Result.

. (Join-Path $script:CoreRoot 'Stages.ps1')      # Ready to post asks the Post rule, as Clip-Review.ps1:11 does (Save-ClipToPost: Stages.ps1 loads Post-Rule.ps1)
. (Join-Path $script:CoreRoot 'Review-Model.ps1')

# ---------- what a request names, the server's jobs ----------
# A found clip named by its path under the recordings folder: only an .mp4 that Get-FoundClipFiles lists (the pattern of Serve-Core.ps1's Resolve-ClipFile).
function Resolve-RvClip([string]$Rel) {
    $full = Resolve-InsideRoot (Get-RecordingFolder) $Rel
    if (-not $full -or [IO.Path]::GetExtension($full).ToLower() -ne '.mp4') { return $null }
    foreach ($f in @(Get-FoundClipFiles)) { if ([string]::Equals($f.FullName, $full, $script:PathCmp)) { return (ConvertTo-RvClip $f) } }
    return $null
}
# The clip a POST names, or a refusal. Usage: $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
function Get-RvPostClip($R) {
    $p = $R.Body.path; if ($p -isnot [string] -or -not $p) { return (Out-ClipError 400 'No clip was named.') }
    $c = Resolve-RvClip ([string]$p); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    return $c
}
# A model result as the answer: its refusal, or what changed and its data.
function Out-RvResult($x) { if (-not $x.Ok) { return (Out-ClipError $x.Code $x.Error) }; return (Out-ClipDone $x.Log $x.Data) }
function Test-RvJobRunning([string]$Kind, [string]$Key) {
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -eq $Kind -and (-not $Key -or $j.Key -eq $Key)) { Update-ClipJobState $j; if ($j.State -eq 'running') { return $j } } }
    return $null
}
function Get-RvShared { Use-ClipLock { if (-not $ClipShared.ContainsKey('ReviewJobs')) { $ClipShared['ReviewJobs'] = [hashtable]::Synchronized(@{}) } }; return $ClipShared['ReviewJobs'] }
# Is this clip being made (your make) or having footage added (+15 s)? The words to refuse with, or ''.
function Get-RvBusy($Clip, [string]$Doing) {
    $j = Test-RvJobRunning 'review.make' 'make'
    if ($j) { $x = (Get-RvShared)[[string]$j.Pid]; if ($x -and $x.Path -eq $Clip.Path) { return "This clip is being made. $Doing when that is done." } }
    foreach ($k in 'review.earlier', 'review.later') { if (Test-RvJobRunning $k $Clip.Rel) { return "Footage is being added to this clip. $Doing when that is done." } }
    return ''
}

# ---------- reading ----------
Register-ClipRoute -Method GET -Page review -Path '/api/review' -Handler {
    param($R)
    Out-ClipJson (Get-RvPage (Get-ClipQuery $R 'rec') (Get-ClipQuery $R 'clip') (Get-ClipQuery $R 'want'))
}
Register-ClipRoute -Method GET -Page review -Path '/api/review/thumb' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $t = Get-RvThumb $c; if (-not $t) { return (Out-ClipStillMissing 'No still could be made of this clip.') }      # M22: no ffmpeg, a dark tile (Serve-Core.ps1)
    Out-ClipFile $t
}
Register-ClipRoute -Method GET -Page review -Path '/api/review/clip' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $h = [string](Get-ClipQuery $R 'hear')
    if ($h -eq 'me' -or $h -eq 'game') {
        $f = Get-RvSoloCopy $c $h; if (-not $f) { return (Out-ClipError 404 'That sound track has not been made: press Me or Game again.') }
        return (Out-ClipFile $f)
    }
    if ($h) { return (Out-ClipError 400 'Hear both, me or game.') }
    Out-ClipFile $c.Path
}
Register-ClipRoute -Method GET -Page review -Path '/api/review/format' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $l = [string](Get-ClipQuery $R 'layout'); if (-not $script:RvLayouts.Contains($l)) { return (Out-ClipError 404 'Not a format.') }
    $f = Get-RvFormatStill $c $l; if (-not $f) { return (Out-ClipStillMissing 'No still of this format yet.') }      # M22: no ffmpeg, a dark tile (Serve-Core.ps1)
    Out-ClipFile $f
}
Register-ClipRoute -Method GET -Page review -Path '/api/review/chat' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $v = Get-RvChatItems $c
    $run = Test-RvJobRunning 'review.chat' $c.Rel; $v.Running = $(if ($run) { $run.Id } else { '' })
    Out-ClipJson $v
}

# ---------- changing ----------
Register-ClipRoute -Method POST -Page review -Path '/api/review/save' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    Save-RvFields $c $f
    Out-ClipDone "saved the form of $($c.Base) (clips.json: title, story, rehook, payoff $($f.payoff), formats $($f.formats -join ','))" @{ PayoffText = (Get-RvPayoffText $f.payoff) }
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/payoff' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body; $at = [Math]::Round((Get-RvBodyNumber $R.Body 'at' 0 21600), 1) } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $f.payoff = $at; Save-RvFields $c $f
    Out-ClipDone "payoff of $($c.Base) set at $at s (clips.json)" @{ Payoff = $at; PayoffText = (Get-RvPayoffText $at); Said = "Payoff set at $(Format-RvTime $at). The cuts are built around it." }
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/caption-from' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    $who = $R.Body.who; if ($who -isnot [string] -or @('both', 'me', 'game') -cnotcontains $who) { return (Out-ClipError 400 'Captions from both, me or game.') }
    if ($who -ne 'both' -and (Get-AudioTrackCount $c.Path) -lt 3) { return (Out-ClipError 409 'One mixed sound track: captions cannot be split.') }
    Set-RvMeta $c @{ captionFrom = $who }
    $said = switch ($who) { 'me' { 'Captions: only what you say. Make clip to apply it.' } 'game' { 'Captions: only the game. Make clip to apply it.' } default { 'Captions: everything said. Make clip to apply it.' } }
    Out-ClipDone "captions of $($c.Base) from $who (clips.json captionFrom)" @{ CaptionFrom = $who; Said = $said }
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/hear' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    $who = $R.Body.who; if ($who -isnot [string] -or @('both', 'me', 'game') -cnotcontains $who) { return (Out-ClipError 400 'Hear both, me or game.') }
    Out-RvResult (New-RvSoloCopy $c $who ('/api/review/clip?path=' + [Uri]::EscapeDataString($c.Rel)))
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/skip' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    Save-RvFields $c $f @{ status = 'skipped' }
    Out-ClipDone "marked not a clip: $($c.Base) (clips.json status skipped; nothing deleted)" @{ Status = 'skipped'; StatusLabel = $script:RvStatusLabel['skipped']; Said = 'Marked as not a clip. Nothing was deleted.' }
}
# Delete clip (Clip-Review.ps1:572-584): refused while the clip is being made or lengthened, as today; the format stills of it are stopped first (today's window killed its
# preview), then Remove-RvFoundClip sends it to the bin, or says this engine cannot yet.
Register-ClipRoute -Method POST -Page review -Path '/api/review/delete' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    $busy = Get-RvBusy $c 'Delete it'; if ($busy) { return (Out-ClipError 409 $busy) }
    foreach ($old in @($ClipShared.Jobs.Values | Where-Object { $_.Kind -eq 'review.formats' })) { if (Stop-ClipJob $old) { Write-ClipLog "review: stopped the format stills before a delete ($($old.Note))" } }
    Out-RvResult (Remove-RvFoundClip $c)
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/ready' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    Out-RvResult (Send-RvToPost $c $f)
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/capcut' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    Out-RvResult (Send-RvToCapCut $c $f $R.Body.version)
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/chat-clear' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    if (Test-RvJobRunning 'review.chat' $c.Rel) { return (Out-ClipError 409 'Claude is still answering. Clear it when the answer is in.') }
    Out-RvResult (Clear-RvChat $c)
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/chat-note' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $t = Get-RvBodyText $R.Body 'text' 600 } catch { return (Out-ClipError 400 $_.Exception.Message) }
    if (-not $t) { return (Out-ClipError 400 'No note was sent.') }
    Out-RvResult (Add-RvChatNote $c $t)
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/chat-plan' -MaxBody 16384 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $fields = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $plan = $R.Body.plan; if ($plan -isnot [string] -or -not $plan -or $plan.Length -gt 12000) { return (Out-ClipError 400 'No plan was sent.') }
    Out-RvResult (Set-RvFormFromChat $c $fields $plan)
}

# ---------- the long jobs ----------
# Make clip: Get-RvMakePlan says which script with which arguments. Yours and the AI's each run one at a time (the key), as today's two slots; never while footage is
# being added to that clip.
Register-ClipJob -Page review -Name make -Key { param($Body) $(if ([string]$Body.who -eq 'ai' -or [string]$Body.who -eq 'free') { 'ai' } else { 'make' }) } -Start {
    param($Body)
    $R = [pscustomobject]@{ Body = $Body }
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $who = [string]$Body.who; if (@('me', 'ai', 'free') -cnotcontains $who) { return (Out-ClipError 400 'Who edits it: me, ai or free.') }
    foreach ($k in 'review.earlier', 'review.later') { if (Test-RvJobRunning $k $c.Rel) { return (Out-ClipError 409 'Footage is being added to this clip. Make it when that is done.') } }
    $plan = Get-RvMakePlan $c $f $who (Join-Path (Get-RvTemp) ("make-" + [Guid]::NewGuid().ToString('N') + '.json'))
    if (-not $plan.Ok) { return (Out-ClipError $plan.Code $plan.Error) }
    $p = $plan.Data
    $r = Start-ClipJobWithStop $p.Script $p.Args ([string]$p.ResultFile)      # Routes\jobs.ps1: with -StopFile, which Cancel writes
    if ($p.ResultFile) { $r.ResultFile = $p.ResultFile }
    (Get-RvShared)[[string]$r.Process.Id] = [hashtable]::Synchronized(@{ Path = $c.Path; Rel = $c.Rel; Base = $c.Base; Dir = $c.Dir; Who = $who; Kinds = @($p.Kinds); Mixed = $p.Mixed; Started = (Get-Date); Done = $false; Said = ''; Tip = ''; Made = '' })
    $r.Note = $p.Note
    return $r
} -Cancel { param($Job) Stop-ClipJobWithStop $Job } -Progress {
    param($Job)
    $x = (Get-RvShared)[[string]$Job.Pid]; if (-not $x) { return '' }
    if ($Job.State -eq 'running') { return (Get-RvMakeProgress $x ([int]([DateTime]::UtcNow - $Job.Started).TotalSeconds)) }
    if ($x.Done) { return (Get-RvEndWord $x) }
    # once, when the job has ended: which versions are new, the record's status, and what is said (Complete-RvMake)
    Use-ClipLock {
        if ($x.Done) { return }
        $line = Complete-RvMake $x $Job.State $Job.ResultFile
        if ($line) { Write-ClipLog $line }
    }
    return (Get-RvEndWord $x)
}
# The format stills (Clip-Review.ps1:357-363 Start-FormatPreview): one preview at a time; a new one stops the one before (any clip), as today. So it has no key: a second
# start is never refused, it replaces (and Delete stops it).
# M22: Background: Found clips starts it by itself when a clip is shown (page.js startFormatStills); the quit asks nothing about it
Register-ClipJob -Page review -Name formats -Background -Start {
    param($Body)
    $R = [pscustomobject]@{ Body = $Body }
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $at = Get-RvBodyNumber $Body 'at' 0 21600 } catch { return (Out-ClipError 400 $_.Exception.Message) }
    foreach ($old in @($ClipShared.Jobs.Values | Where-Object { $_.Kind -eq 'review.formats' })) { if (Stop-ClipJob $old) { Write-ClipLog "review: stopped the format stills before ($($old.Note))" } }
    $r = Start-ClipJobWithStop 'Convert-Clip.ps1' (Get-RvFormatArgs $c $at)
    $r.Note = "format stills of $($c.Base) at $([Math]::Round($at, 1)) s"
    return $r
} -Cancel { param($Job) Stop-ClipJobWithStop $Job } -Before {
    # M27 (a): the stills before are stopped HERE, before Start-ClipJob takes the server's one lock (a stop can wait about 8 s, then 5 s more), and only for a start that
    # names a found clip and a good 'at', as -Start checks. -Start's own loop above stays: it then finds nothing running, unless another start came in meanwhile.
    param($Body)
    $c = Get-RvPostClip ([pscustomobject]@{ Body = $Body }); if ($c -is [hashtable]) { return }
    try { [void](Get-RvBodyNumber $Body 'at' 0 21600) } catch { return }
    foreach ($old in @(Use-ClipLock { @($ClipShared.Jobs.Values) } | Where-Object { $_.Kind -eq 'review.formats' })) { if (Stop-ClipJob $old) { Write-ClipLog "review: stopped the format stills before ($($old.Note))" } }
}
# A chat message (Clip-Review.ps1:658-668 Start-Chat), one at a time per clip.
Register-ClipJob -Page review -Name chat -Key { param($Body) [string]$Body.path } -Start {
    param($Body)
    $R = [pscustomobject]@{ Body = $Body }
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $Body; $t = Get-RvBodyText $Body 'text' 600 } catch { return (Out-ClipError 400 $_.Exception.Message) }
    if (-not $t) { return (Out-ClipError 400 'Type a message first.') }
    $res = Join-Path (Get-RvTemp) ("chat-" + [Guid]::NewGuid().ToString('N') + '.json')
    $r = Start-ClipJobWithStop 'Chat-Clip.ps1' (New-RvChatRequest $c $f $t $res) $res
    $r.ResultFile = $res; $r.Note = "chat about $($c.Base)"
    return $r
} -Cancel { param($Job) Stop-ClipJobWithStop $Job }
# +15 s start / +15 s end (item 36): Extend-FoundClip.ps1 as a job, keyed by the clip, so a long recording never holds a request and Stop works. Refused while the clip
# is being made, or while the other side is being added; what can be said at once (the recording is gone, the clip starts at its start) is said before anything starts.
# Cancel writes the job's stop file: the script ends its ffmpeg, leaves the clip as it was and answers "cancelled"; if it has not ended in 5 s, its process tree is ended.
function Start-RvExtend($Body, [string]$Side) {
    $R = [pscustomobject]@{ Body = $Body }
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    if (Test-RvJobRunning 'review.make' 'make') { return (Out-ClipError 409 'Wait until the clip being made is done, then try again.') }
    $other = $(if ($Side -eq 'start') { 'review.later' } else { 'review.earlier' }); if (Test-RvJobRunning $other $c.Rel) { return (Out-ClipError 409 'Footage is being added to this clip already. Try again when that is done.') }
    $no = Test-RvExtend $c $Side; if ($no) { return (Out-ClipError $no.Code $no.Error) }
    Save-RvFields $c $f
    $res = Join-Path (Get-RvTemp) ("extend-" + [Guid]::NewGuid().ToString('N') + '.json')
    $r = Start-ClipJobChild 'Extend-FoundClip.ps1' @('-Path', $c.Path, '-Side', $Side, '-Seconds', '15', '-Payoff', $f.payoff.ToString('0.0', $script:RvInv), '-ResultFile', $res, '-StopFile', "$res.stop")
    $r.ResultFile = $res; $r.Note = "+15 s $Side of $($c.Base)"
    return $r
}
$script:RvExtendCancel = {
    param($Job)
    try { [IO.File]::WriteAllText("$($Job.ResultFile).stop", 'stop') } catch { Add-SilentError $_ }
    try { if (-not $Job.Process.WaitForExit(5000)) { Stop-ClipJobProcess $Job.Process } } catch { Add-SilentError $_ }
}
$script:RvExtendEnd = {
    param($Job, $Result)
    try { Remove-Item -LiteralPath "$($Job.ResultFile).stop" -Force -ErrorAction SilentlyContinue } catch { Add-SilentError $_ }
    if ($Result) { return "$($Job.Note): $([string]$Result.said)$(if ($Result.error) { " ($([string]$Result.error))" })" }
    return "$($Job.Note): no answer was written"
}
Register-ClipJob -Page review -Name earlier -Key { param($Body) [string]$Body.path } -Start { param($Body) Start-RvExtend $Body 'start' } -Cancel $script:RvExtendCancel -OnEnd $script:RvExtendEnd -Progress {
    param($Job) if ($Job.State -eq 'running') { return "Adding earlier footage, $([int]([DateTime]::UtcNow - $Job.Started).TotalSeconds) s so far." }; return ''
}
Register-ClipJob -Page review -Name later -Key { param($Body) [string]$Body.path } -Start { param($Body) Start-RvExtend $Body 'end' } -Cancel $script:RvExtendCancel -OnEnd $script:RvExtendEnd -Progress {
    param($Job) if ($Job.State -eq 'running') { return "Adding later footage, $([int]([DateTime]::UtcNow - $Job.Started).TotalSeconds) s so far." }; return ''
}
