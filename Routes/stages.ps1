# Routes for the Stages page (Web\pages\stages): one recording, the seven jobs every clip goes through (Understand, Story, Cut, Look, Sound, Check, Post), its clips,
# what needs you, the chosen job's desk, and one clip's history. Every word and number is the engine's: the page's model is Stages-Model.ps1 and Desks-Model.ps1
# (over Stages.ps1, Seats.ps1, Run-Wait.ps1 and Post-Rule.ps1). This file only checks what the page sends, calls the model and answers; it keeps no logic of a
# WPF screen of its own (the copies that were here moved into the model files, 11-28, piece P5).
#   GET  /api/stages?rec=<folder>&stage=<id>&desk=<clip>   the recording (newest when rec is empty), its rail, clips, needs, and the desk of one stage
#   GET  /api/stages/clip?rec=<folder>&clip=<clip>         one clip: how it was made, where it is now, the send-back card
#   GET  /api/stages/sig?rec=<folder>                       the recording's notes' signature (today's 3 s timer: Clip-Stages.ps1 Get-DirSig), so the page reloads when a clip changes
#   POST /api/stages/story-choice   { rec, clip, choice: held|kept }        Set-ClipStoryChoice (clips.json)
#   POST /api/stages/wait-choice    { rec, rank, choice: held|kept }        Set-StoryWaitingChoice (story.json, a run waiting after Story)
#   POST /api/stages/held-keep      { rec, at, keep }                       Set-StoryHeldKeep (story.json); keeping one after a run is the job keep-held
#   POST /api/stages/headline       { rec, clip, text }                     Set-CrewHeadline (clips.json)
#   POST /api/stages/wait-headline  { rec, rank, text }                     Set-StoryWaitingTitle (story.json)
#   POST /api/stages/move           { rec, clip, by: -1|1 }                 Move-CrewRank (clips.json 'rank')
#   POST /api/stages/wait-move      { rec, rank, by: -1|1 }                 Move-StoryWaiting (story.json)
#   POST /api/stages/cut            { rec, clip, act, index, from, to }     Edit-CrewCut (clips.json moment)
#   POST /api/stages/top            { rec, top: left|right }                Set-CrewTop (settings.json 'reactionTop', and the clips made the other way round)
#   POST /api/stages/seat-who       { seat, who: ai|rules|you }             Set-CrewSeatWho (the seats file)
#   POST /api/stages/rule-add       { seat, text }                          Add-CrewSeatRule (the seats file)
#   POST /api/stages/rule-remove    { seat, rule }                          Remove-CrewSeatRule (the seats file; the page asks twice)
#   POST /api/stages/keep-note      { rec, clip, seat, text, rule }         Set-CrewSeatNote (clips.json) and, with rule, Add-CrewSeatRule
#   POST /api/stages/pass-anyway    { rec, clip }                           Set-ClipPostAnyway for each version the rule refuses (the page asks twice)
#   POST /api/stages/open-folder    { rec, clip? }                          Show-StFolder: the recording's folder, or the clip's newest finished file in its folder
#   Long jobs (Register-ClipJob: start, GET /api/jobs/status, POST /api/jobs/cancel):
#   POST /api/stages/rest           { rec }                                 Find-Highlights.ps1 -Path <recording> -FromCut      (today's "Hand on to the Editor")
#   POST /api/stages/keep-held      { rec, at }                             Find-Highlights.ps1 -Path <recording> -KeepHeld <at>
#   POST /api/stages/hand-on        { rec }                                 Seat-Run.ps1 -HandOn -Dir <clips folder>
#   POST /api/stages/send-back      { rec, clip, seat, note, rule }         Seat-Run.ps1 -SendBack -MetaFile -Clip -Seat -NoteFile -ResultFile [-MakeRule]
# TEST ONLY: the four jobs always call Start-ClipJobChild with the real script and its real arguments; a test passes -Seam "StandIn=<Script.ps1>><Tests\Web-Stages-Standin.ps1>"
# and the stand-in runs in its place with the same arguments (it records them and changes nothing). The seats file is the -Seam SeatsFile.
# ASCII-only source.
. (Join-Path $script:CoreRoot 'Stages-Model.ps1')      # the page's model: Stages.ps1 (and Run-Wait, Post-Rule, Seats) and Desks-Model.ps1 come with it

# ---------- reading ----------
Register-ClipRoute -Method GET -Page stages -Path '/api/stages/sig' -Handler {
    param($R)
    $all = @(Get-StRecordings); $r = Resolve-StRec (Get-ClipQuery $R 'rec')
    $sig = ''; if ($r) { $sig = Get-StDirSig $r.Dir }
    try { $sig += '|seats=' + $(if ([IO.File]::Exists((Get-CrewSeatsFile))) { [IO.File]::GetLastWriteTimeUtc((Get-CrewSeatsFile)).Ticks } else { 0 }) } catch { Add-SilentError $_ }
    Out-ClipJson ([ordered]@{ Count = $all.Count; Sig = $sig })
}
Register-ClipRoute -Method GET -Page stages -Path '/api/stages' -Handler {
    param($R)
    $p = Get-StPage (Get-ClipQuery $R 'rec') (Get-ClipQuery $R 'stage') (Get-ClipQuery $R 'desk')
    if (-not $p) { return (Out-ClipError 404 'Not a recording with stages.') }
    Out-ClipJson $p
}
Register-ClipRoute -Method GET -Page stages -Path '/api/stages/clip' -Handler {
    param($R)
    $p = Get-StClipPage (Get-ClipQuery $R 'rec') (Get-ClipQuery $R 'clip')
    if (-not $p) { return (Out-ClipError 404 'Not a clip of this recording.') }
    Out-ClipJson $p
}

# ---------- what every write checks first ----------
# The recording must be one Get-StRecordings lists, and a clip one its clips.json lists. Returns @{ Dir; Data; Clip; Meta } or an Out-ClipError.
function Get-StTarget($Body, [switch]$NeedClip) {
    $name = [string]$Body.rec; if (-not $name -or $name.Length -gt 80) { return (Out-ClipError 400 'Which recording?') }
    $r = Resolve-StRec $name; if (-not $r) { return (Out-ClipError 404 'Not a recording with stages.') }
    $d = Get-RecordingStages $r.Dir; $o = @{ Dir = $r.Dir; Name = (Split-Path $r.Dir -Leaf); Data = $d; Clip = $null; Meta = (Join-Path $r.Dir 'clips.json') }
    if ($NeedClip) { $base = [string]$Body.clip; if (-not $base -or $base.Length -gt 200) { return (Out-ClipError 400 'Which clip?') }; $o.Clip = Get-StClip $d $base; if (-not $o.Clip) { return (Out-ClipError 404 'Not a clip of this recording.') } }
    return $o
}
function Test-StRefused($t) { return ($t -is [hashtable] -and $t.ClipReply) }
function Get-StInt($v, [int]$Min, [int]$Max) { $n = 0; if ($null -eq $v -or -not [int]::TryParse([string]$v, [ref]$n) -or $n -lt $Min -or $n -gt $Max) { return $null }; return $n }
function Get-StText($v, [int]$Max) { if ($null -ne $v -and -not ($v -is [string])) { return $null }; $s = [string]$v; if ($s.Length -gt $Max) { return $null }; return $s }
function Get-StSaid($res, [string]$what) { $ok = [bool]$res.Ok; return @{ Ok = $ok; Said = (W ([string]$res.Said)); Log = "${what}: $([string]$res.Said)" } }

# ---------- writing: your own calls, each recorded as yours ----------
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/story-choice' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $ch = [string]$R.Body.choice; if ($ch -notin 'held', 'kept') { return (Out-ClipError 400 'The choice is held or kept.') }
    $ok = Use-ClipLock { [bool](Set-ClipStoryChoice $t.Meta ([string]$t.Clip.Clip) $ch) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'It already was.' }) }
    Out-ClipDone "$($t.Clip.Clip): $(if ($ch -eq 'held') { 'held back at Story by you' } else { 'kept again at Story by you' }) (clips.json storyChoice)" @{ Ok = $true; Said = $(if ($ch -eq 'held') { 'Held back, by you.' } else { 'Kept again, by you.' }) }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/wait-choice' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    $rank = Get-StInt $R.Body.rank 1 999; if ($null -eq $rank) { return (Out-ClipError 400 'Which clip, by its number?') }
    $ch = [string]$R.Body.choice; if ($ch -notin 'held', 'kept') { return (Out-ClipError 400 'The choice is held or kept.') }
    $ok = Use-ClipLock { [bool](Set-StoryWaitingChoice $t.Dir $rank $ch) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Nothing changed.' }) }
    Out-ClipDone "$($t.Name): moment $rank $(if ($ch -eq 'held') { 'held back at Story by you, before it was cut' } else { 'kept again at Story by you' }) (story.json)" @{ Ok = $true; Said = $(if ($ch -eq 'held') { 'Held back, by you.' } else { 'Kept again, by you.' }) }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/held-keep' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    $at = 0.0; if (-not [double]::TryParse([string]$R.Body.at, [Globalization.NumberStyles]::Float, $script:StInv, [ref]$at) -or $at -lt 0 -or $at -gt 86400) { return (Out-ClipError 400 'Where in the recording?') }
    if (-not ($R.Body.keep -is [bool])) { return (Out-ClipError 400 'Keep it, true or false.') }
    $keep = [bool]$R.Body.keep
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story: keeping a held-back moment now cuts and makes it (Keep it: cut and make it now).') }
    $ok = Use-ClipLock { [bool](Set-StoryHeldKeep $t.Dir $at $keep) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Nothing changed.' }) }
    Out-ClipDone "$($t.Name): the held-back moment at $at s $(if ($keep) { 'will be cut with the rest: kept by you over the rules' } else { 'is left held back again' }) (story.json)" @{ Ok = $true; Said = $(if ($keep) { 'Kept, by you: it is cut with the rest.' } else { 'Left held back.' }) }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/headline' -MaxBody 2048 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $text = Get-StText $R.Body.text 60; if ($null -eq $text) { return (Out-ClipError 400 'A headline is text, 60 letters at most.') }
    $res = Use-ClipLock { Set-CrewHeadline $t.Meta ([string]$t.Clip.Clip) $text }
    $s = Get-StSaid $res "$($t.Clip.Clip): headline by you"
    Out-ClipDone $(if ($s.Ok) { "$($s.Log) (clips.json title)" } else { '' }) @{ Ok = $s.Ok; Said = $s.Said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/wait-headline' -MaxBody 2048 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    $rank = Get-StInt $R.Body.rank 1 999; if ($null -eq $rank) { return (Out-ClipError 400 'Which clip, by its number?') }
    $text = Get-StText $R.Body.text 60; if ($null -eq $text) { return (Out-ClipError 400 'A headline is text, 60 letters at most.') }
    $res = Use-ClipLock { Set-StoryWaitingTitle $t.Dir $rank $text }
    $s = Get-StSaid $res "moment ${rank}: headline by you"
    Out-ClipDone $(if ($s.Ok) { "$($s.Log) (story.json)" } else { '' }) @{ Ok = $s.Ok; Said = $s.Said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/move' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $by = Get-StInt $R.Body.by -1 1; if ($null -eq $by -or $by -eq 0) { return (Out-ClipError 400 'Up (-1) or down (1).') }
    $ok = Use-ClipLock { [bool](Move-CrewRank $t.Dir ([string]$t.Clip.Clip) $by) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = $(if ($by -lt 0) { 'It is already first.' } else { 'It is already last.' }) }) }
    Out-ClipDone "$($t.Clip.Clip): moved $(if ($by -lt 0) { 'up' } else { 'down' }) by you (clips.json rank)" @{ Ok = $true; Said = "Moved $(if ($by -lt 0) { 'up' } else { 'down' }). The order is yours now." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/wait-move' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    $rank = Get-StInt $R.Body.rank 1 999; if ($null -eq $rank) { return (Out-ClipError 400 'Which clip, by its number?') }
    $by = Get-StInt $R.Body.by -1 1; if ($null -eq $by -or $by -eq 0) { return (Out-ClipError 400 'Up (-1) or down (1).') }
    $ok = Use-ClipLock { [bool](Move-StoryWaiting $t.Dir $rank $by) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'It cannot move that way.' }) }
    Out-ClipDone "moment ${rank}: moved $(if ($by -lt 0) { 'up' } else { 'down' }) by you (story.json)" @{ Ok = $true; Said = "Moved number $rank $(if ($by -lt 0) { 'up' } else { 'down' }). The clips are cut in your order." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/cut' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $act = [string]$R.Body.act
    if ($act -cnotin 'putBack', 'takeOut', 'startEarlier', 'startLater', 'endEarlier', 'endLater') { return (Out-ClipError 400 'Not a change to a cut.') }
    $index = 0; $from = 0.0; $to = 0.0
    if ($act -eq 'putBack') { $index = Get-StInt $R.Body.index 1 999; if ($null -eq $index) { return (Out-ClipError 400 'Which stretch, by its number?') } }
    if ($act -eq 'takeOut') {
        $a = Read-StClock (Get-StText $R.Body.from 12); $b = Read-StClock (Get-StText $R.Body.to 12)
        if ($null -eq $a -or $null -eq $b) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Type both times as they stand in the cut list, such as 4:12 and 4:15.5.' }) }
        $from = [double]$a; $to = [double]$b
    }
    $res = Use-ClipLock { Edit-CrewCut $t.Meta ([string]$t.Clip.Clip) $act $index $from $to 1 }
    $s = Get-StSaid $res "$($t.Clip.Clip): $act by you"
    Out-ClipDone $(if ($s.Ok) { "$($s.Log) (clips.json moment)" } else { '' }) @{ Ok = $s.Ok; Said = $s.Said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/top' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    $top = [string]$R.Body.top; if ($top -cnotin 'left', 'right') { return (Out-ClipError 400 'Left or right.') }
    $res = Use-ClipLock { Set-CrewTop $t.Dir $top }
    $s = Get-StSaid $res "who is on top: the person on the $top, chosen by you"
    Out-ClipDone "$($s.Log) (settings.json reactionTop)" @{ Ok = $s.Ok; Said = $s.Said }
}
function Test-StSeat([string]$seat) { return ($script:CrewOrder -ccontains $seat) }
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/seat-who' -MaxBody 512 -Handler {
    param($R)
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat)) { return (Out-ClipError 400 'Not a job.') }
    $who = [string]$R.Body.who; if ($who -cnotin 'ai', 'rules', 'you') { return (Out-ClipError 400 'The AI, the rules or you.') }
    try { Use-ClipLock { Set-CrewSeatWho $seat $who } } catch { return (Out-ClipError 400 (W $_.Exception.Message)) }
    Out-ClipDone "seats: $seat is now worked by $who, set by you (the seats file)" @{ Ok = $true; Said = "$(Get-CrewSeatName $seat) is now worked by $(([string]$script:CrewWhoWord[$who]).ToLower()), from the next run on. What is already made stays as it is." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/rule-add' -MaxBody 2048 -Handler {
    param($R)
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat) -or $seat -eq 'ops') { return (Out-ClipError 400 'Not a job that takes rules.') }
    $text = Get-StText $R.Body.text 300; if ($null -eq $text -or -not $text.Trim()) { return (Out-ClipError 400 'A rule is text, 300 letters at most.') }
    $ok = Use-ClipLock { [bool](Add-CrewSeatRule $seat $text.Trim()) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'That rule is already there.' }) }
    Out-ClipDone "a rule for $(Get-CrewThe $seat) by you: $($text.Trim()) (the seats file)" @{ Ok = $true; Said = "That is now a rule for $(Get-CrewThe $seat), and for no other job." }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/rule-remove' -MaxBody 2048 -Handler {
    param($R)
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat)) { return (Out-ClipError 400 'Not a job.') }
    $rule = Get-StText $R.Body.rule 300; if ($null -eq $rule -or -not $rule) { return (Out-ClipError 400 'Which rule?') }
    if (@((Get-CrewSeat $seat).rules) -cnotcontains $rule) { return (Out-ClipError 404 'Not a rule of this job.') }
    $ok = Use-ClipLock { [bool](Remove-CrewSeatRule $seat $rule) }
    if (-not $ok) { return (Out-ClipDone '' @{ Ok = $false; Said = 'Nothing changed.' }) }
    Out-ClipDone "a rule of $(Get-CrewThe $seat) deleted by you: $rule (the seats file)" @{ Ok = $true; Said = 'The rule was deleted.' }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/keep-note' -MaxBody 2048 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $seat = [string]$R.Body.seat; if (-not (Test-StSeat $seat) -or $seat -eq 'ops' -or -not (Get-CrewNextSeat $seat)) { return (Out-ClipError 400 'Not a job with a next job.') }
    $text = Get-StText $R.Body.text 300; if ($null -eq $text) { return (Out-ClipError 400 'A note is text, 300 letters at most.') }
    $rule = $false; if ($null -ne $R.Body.rule) { if (-not ($R.Body.rule -is [bool])) { return (Out-ClipError 400 'Make it a rule, true or false.') }; $rule = [bool]$R.Body.rule }
    $base = [string]$t.Clip.Clip; $text = $text.Trim()
    $res = Use-ClipLock { $ok = [bool](Set-CrewSeatNote $t.Meta $base $seat $text); $r2 = $false; if ($rule -and $text) { $r2 = [bool](Add-CrewSeatRule $seat $text) }; @{ Ok = $ok; Rule = $r2 } }
    $said = $(if ($res.Ok) { 'Your note is written down, as yours, and goes with the clip.' } else { 'That is the note it already has.' }) + $(if ($res.Rule) { " It is now a rule for $(Get-CrewThe $seat), and for no other job." } else { '' })
    if (-not $res.Ok -and -not $res.Rule) { return (Out-ClipDone '' @{ Ok = $false; Said = $said }) }
    Out-ClipDone "${base}: note at $(Get-CrewThe $seat) by you: $text$(if ($res.Rule) { ' (also a rule)' }) (clips.json seatNotes)" @{ Ok = $true; Said = $said }
}
Register-ClipRoute -Method POST -Page stages -Path '/api/stages/pass-anyway' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }
    $base = [string]$t.Clip.Clip
    $n = Use-ClipLock { Set-StPassAnyway $t.Meta $t.Clip }
    if (-not $n) { return (Out-ClipDone '' @{ Ok = $false; Said = 'No version of it is refused, so there is nothing to pass.' }) }
    Out-ClipDone "${base}: passed for posting anyway by you ($n version(s)) (clips.json postAnyway)" @{ Ok = $true; Said = 'Passed anyway, by you. It is written in the history. Save it as ready to post in the Library, under Finished.' }
}

Register-ClipRoute -Method POST -Page stages -Path '/api/stages/open-folder' -MaxBody 1024 -Handler {
    param($R)
    $t = Get-StTarget $R.Body; if (Test-StRefused $t) { return $t }
    $full = $t.Dir; $folder = $true; $what = "the folder of $($t.Name)"
    if ($null -ne $R.Body.clip) { $t = Get-StTarget $R.Body -NeedClip; if (Test-StRefused $t) { return $t }; $f = Get-StFile $t.Clip; if ($f) { $full = $f.FullName; $folder = $false; $what = "$($f.Name), in its folder" } }
    # under -TestHooks nothing is opened: the answer says what would be shown (a test never opens a window)
    $res = Show-StFolder $full $folder -DryRun:([bool]$ClipShared.TestHooks)
    Out-ClipDone $(if ($res.Ok) { "shown: $what ($full)" } else { '' }) @{ Ok = [bool]$res.Ok; Said = [string]$res.Said; Path = $full; Folder = $folder }
}

# ---------- the long jobs ----------
# Today's page starts these as hidden child processes of Windows PowerShell (Clip-Stages.ps1:689, 699, 1067; Seat-Desk.ps1:377) and watches them exit on a 3 s
# timer. Here each is a registered job: Start-ClipJobChild runs the same script with the same arguments under the server's own PowerShell, no window.
function Start-StJob([string]$Script, [string[]]$Arguments, [string]$Note, [string]$ResultFile = '') {
    # a test stands a script in through the server's StandIn seam (Start-ClipJobChild does it); the route always names the real script with its real arguments
    $r = Start-ClipJobChild $Script $Arguments; $r.ResultFile = $ResultFile; $r.Note = $Note; return $r
}
Register-ClipJob -Page stages -Name rest -Key { param($Body) 'rec:' + [string]$Body.rec } -Start {
    param($Body)
    $t = Get-StTarget $Body; if (Test-StRefused $t) { return $t }
    if (-not $t.Data.IsWaiting) { return (Out-ClipError 409 'No run is waiting after Story.') }
    if (-not $t.Data.RecordingFile -or -not [IO.File]::Exists($t.Data.RecordingFile)) { return (Out-ClipError 404 'The recording is no longer where it was, so the rest cannot be done. Nothing was changed.') }
    Start-StJob 'Find-Highlights.ps1' @('-Path', $t.Data.RecordingFile, '-FromCut') "$($t.Name): Hand on to the Editor, pressed by you: carrying on from Cut"
}
Register-ClipJob -Page stages -Name keep-held -Key { param($Body) 'rec:' + [string]$Body.rec } -Start {
    param($Body)
    $t = Get-StTarget $Body; if (Test-StRefused $t) { return $t }
    $at = 0.0; if (-not [double]::TryParse([string]$Body.at, [Globalization.NumberStyles]::Float, $script:StInv, [ref]$at) -or $at -lt 0 -or $at -gt 86400) { return (Out-ClipError 400 'Where in the recording?') }
    if ($t.Data.IsWaiting) { return (Out-ClipError 409 'A run is waiting after Story: keep it there, and it is cut with the rest.') }
    $h = @($t.Data.Held | Where-Object { [Math]::Abs([double]$_.at - $at) -lt 0.26 }) | Select-Object -First 1
    if (-not $h) { return (Out-ClipError 404 'Not a held-back moment of this recording.') }
    if (-not $t.Data.RecordingFile -or -not [IO.File]::Exists($t.Data.RecordingFile)) { return (Out-ClipError 404 'The recording is no longer where it was, so it cannot be cut.') }
    Start-StJob 'Find-Highlights.ps1' @('-Path', $t.Data.RecordingFile, '-KeepHeld', $at.ToString('0.0', $script:StInv)) "$($t.Name): keeping the held-back moment at $at s, by you: it is being cut and made now"
}
Register-ClipJob -Page stages -Name hand-on -Key { param($Body) 'rec:' + [string]$Body.rec } -Start {
    param($Body)
    $t = Get-StTarget $Body; if (Test-StRefused $t) { return $t }
    $cw = $t.Data.CrewWait; if (-not ($cw.Seat -or $cw.Dirty.Count)) { return (Out-ClipError 409 'Nothing is waiting at a desk, and nothing you changed is waiting to be made.') }
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clip-handon-' + [Guid]::NewGuid().ToString('N') + '.json')
    Start-StJob 'Seat-Run.ps1' @('-HandOn', '-Dir', $t.Dir, '-ResultFile', $res) "$($t.Name): Hand on, pressed by you" $res
}
Register-ClipJob -Page stages -Name send-back -Key { param($Body) 'clip:' + [string]$Body.rec + '|' + [string]$Body.clip } -Start {
    param($Body)
    $t = Get-StTarget $Body -NeedClip; if (Test-StRefused $t) { return $t }
    $seat = [string]$Body.seat; if ($script:StSeatsBack -cnotcontains $seat) { return (Out-ClipError 400 'Send it back to the Story writer, the Editor, the Designer, Sound or the check.') }
    $note = Get-StText $Body.note 600; if ($null -eq $note) { return (Out-ClipError 400 'A note is text, 600 letters at most.') }
    $rule = $false; if ($null -ne $Body.rule) { if (-not ($Body.rule -is [bool])) { return (Out-ClipError 400 'Make it a rule, true or false.') }; $rule = [bool]$Body.rule }
    $note = $note.Trim(); $rule = ($rule -and [bool]$note)
    $sf = New-StSendBackFiles $note      # the note goes in a file, the answer comes back in a result file (Stages-Model.ps1)
    $a = @('-SendBack', '-MetaFile', $t.Meta, '-Clip', [string]$t.Clip.Clip, '-Seat', $seat, '-NoteFile', $sf.NoteFile, '-ResultFile', $sf.Result); if ($rule) { $a += '-MakeRule' }
    Start-StJob 'Seat-Run.ps1' $a "$($t.Clip.Clip): sent back to $(Get-CrewThe $seat) by you, with the note `"$note`"$(if ($rule) { ', which is also made a rule for that seat' })" $sf.Result
}
