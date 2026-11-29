# Routes for the Recordings page (Web\pages\home; the menu's "Recordings", today the Home page of Clip-Home.ps1). Every word and number the page shows is read here from the
# engine: Common.ps1 (Get-RecordingFolder, Get-PostedClips, Get-ReadyToPostClips, Initialize-Feedback, Save-TextSafe, ...) and Home-Model.ps1, where what Clip-Home.ps1
# itself works out now lives as engine functions (each says which lines of that window it was moved from). This file only registers the page's addresses and the server's
# own jobs. ASCII-only source.
#   GET  /api/home                 the recordings (the list's rows), the counts line, the After stream settings, the Getting better line, the AI seats line, Activity, the
#                                  running jobs of this page, and what this machine can do (camera recording and Streamlabs are Windows-only)
#   GET  /api/home/rec?name=       one recording: the middle column (its found clips: time in the recording and headline or song; the split line; what can be done)
#   GET  /api/home/thumb?name=     the recording's small picture (Home-Model.ps1 New-RecordingThumb: made once, then kept), only for a recording the list has
#   GET  /api/home/ai              Your AI: the key saved or not (never the key), the Claude tool's sign-in, the status sentence (asks the Claude tool: up to 30 s)
#   GET  /api/home/doc?which=      rules | ideas | setup: the text of My rules, App ideas (Claude's review when there is one) or the last setup check
#   POST /api/home/after           { key, value }  one After stream setting into settings.json (autoHighlights, contentKind, topic, camRecord, splitAfterStream)
#   POST /api/home/delete          { name }  refused while it is in use or worked on; to the bin through Platform.ps1 Remove-ClipFileToBin, "not available" without it
#   POST /api/home/doc-save        { which: rules | ideas, text }  the in-page editor for what today opens in Notepad
#   POST /api/home/key-save        { key }  the Claude API key into the machine's key store (Home-Model.ps1; the user's environment on Windows, as today); never sent back
#   POST /api/home/key-test        { key }  asks Anthropic whether the key (typed, or the saved one) works
#   POST /api/home/key-remove      {}  takes the saved key out of the key store
#   POST /api/home/open-folder     {}  the recordings folder in this machine's file window (M22; Home-Model.ps1 Open-HomeRecordingFolder, Platform.ps1 Show-ClipFile -Folder)
#   POST /api/home/connect         {}  "Connect with my Claude login": Home-Model.ps1 Start-ClaudeSignIn opens the sign-in window (Windows: PowerShell; a Mac: Terminal)
#   Long jobs (Register-ClipJob: start with POST, watch with GET /api/jobs/status, stop with POST /api/jobs/cancel):
#   POST /api/home/process         { name, what: process | find | split }  After-Stream.ps1 -Path <recording> -Do <highlights|split|highlights,split> -NoDialog -ResultFile
#                                  -StopFile; one per recording; Cancel writes the stop file
#   POST /api/home/cam-setup       {}  Cam-Setup.ps1 -ResultFile (Windows only: it talks to Streamlabs)
#   POST /api/home/review          {}  Review-App.ps1 -ResultFile (Claude's review of the app; minutes)
#   POST /api/home/setup           {}  Check-Setup.ps1 -ResultFile
#   POST /api/home/feedback        { text }  Send-Feedback.ps1 -TextFile -ResultFile
#   POST /api/home/update          { apply }  Update-App.ps1 [-Apply] -ResultFile
#   POST /api/home/gallery         {}  New-Gallery.ps1 -Open
# TEST SEAMS (the server's -Seam, only with -TestHooks): StandIn=<the app's script>><a stand-in> runs the stand-in in that script's place with the same arguments (the route just
# starts the app's own script); FeedbackDir points the engine's Feedback folder (rules, ideas, the review, the setup check) at a test copy: the server turns it into CLIP_FEEDBACK_DIR (Serve-ClipStudio.ps1), which Common.ps1 reads, so this route sets nothing itself.

. (Join-Path $script:CoreRoot 'Home-Model.ps1')      # the page's model: everything Clip-Home.ps1 works out about recordings, After stream, Your AI and Getting better

# ---------- the server's own jobs on a recording ----------
# The running job of this page that works on a recording, started by this server. Runs started elsewhere (the WPF window, the hotkeys) are found by their run file
# (Home-Model.ps1 Get-RecordingRun / Test-RecordingBusy), which After-Stream.ps1 keeps on every host.
function Get-HomeRunningJob([string]$Name) {
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -eq 'home.process' -and $j.Key -eq $Name) { Update-ClipJobState $j; if ($j.State -eq 'running') { return $j } } }
    return $null
}
function ConvertTo-HomeRow($r, $HaveFfmpeg = $null) {
    $f = $r.File
    $job = Get-HomeRunningJob $f.Name
    $c = Get-HomeRecCounts $r
    return [ordered]@{
        Name = $f.Name; Base = $f.BaseName; When = (Get-HomeRecWhen $f); Size = (Get-HomeRecSize $f); Bytes = [long]$f.Length
        Highlights = [int]$r.Highlights; Parts = [int]$r.Parts; Chips = @(Get-HomeRecChips $r); HasThumb = [bool](Test-HomeThumbMakeable $f $HaveFfmpeg)
        Splittable = [bool]$c.Splittable; JobId = $(if ($job) { $job.Id } else { $null })
    }
}
function Get-HomeRecDetail($r) {
    $f = $r.File; $list = Get-HomeFoundList $f; $c = Get-HomeRecCounts $r
    return [ordered]@{
        Name = $f.Name; When = (Get-HomeRecWhen $f); Highlights = [int]$r.Highlights; Parts = [int]$r.Parts
        CountText = $c.CountText; SplitText = $c.SplitText; Splittable = [bool]$c.Splittable
        Clips = @($list.Clips); More = [int]$list.More; Unreadable = [bool]$list.Unreadable; NoRecord = [bool]$list.NoRecord
        JobId = $(if ($j = Get-HomeRunningJob $f.Name) { $j.Id } else { $null })
    }
}

# ---------- the jobs' scripts ----------
# The app's own script (under -TestHooks the server's StandIn seam may run a stand-in in its place with the same arguments: Start-ClipJobChild does that, not this route).
function Start-HomeChild([string]$Script, [string[]]$Arguments, [string]$ResultFile) {
    $r = Start-ClipJobChild $Script $Arguments
    $r.ResultFile = $ResultFile
    return $r
}
function New-HomeResultFile([string]$What) { return (Join-Path ([IO.Path]::GetTempPath()) ("clipstudio-web-$What-" + [Guid]::NewGuid().ToString('N') + '.json')) }
function Get-HomeElapsed($Job) { $s = [int]([DateTime]::UtcNow - $Job.Started).TotalSeconds; if ($s -lt 60) { return "$s s" }; return "$([int][Math]::Floor($s / 60)) min $($s % 60) s" }

# ---------- reading ----------
Register-ClipRoute -Method GET -Page home -Path '/api/home' -Handler {
    param($R)
    $recs = @(Get-HomeRecordings)
    $ff = $null; try { $ff = Get-ClipFfmpeg } catch { Add-SilentError $_ }
    $found = [int](($recs | Measure-Object Highlights -Sum).Sum)
    $posted = @(Get-ReadyToPostClips).Count
    $jobs = @(@($ClipShared.Jobs.Values) | Where-Object { $_.Page -eq 'home' } | ForEach-Object { Update-ClipJobState $_; $_ } | Where-Object { $_.State -eq 'running' } | ForEach-Object { [ordered]@{ Id = $_.Id; Kind = $_.Kind; Key = $_.Key } })
    $o = [ordered]@{
        Folder = [string](Get-RecordingFolder); Count = $recs.Count
        Recordings = @($recs | ForEach-Object { ConvertTo-HomeRow $_ ([bool]$ff) })
        Found = $found; Posted = $posted
        Summary = (Get-HomeSummary $found $posted)
        After = (Get-HomeAfterStream); Learning = (Get-HomeLearning); Seats = (Get-HomeSeatsText); Activity = @(Get-HomeActivity $ClipShared.LogFile)
        Jobs = @($jobs)
        Machine = (Get-HomeMachine)      # what this machine can do (Home-Model.ps1): camera recording and its set-up are Windows and Streamlabs only
    }
    $door = Get-HomeFolderDoor      # M22 (Home-Model.ps1): CanOpenFolder, Skipped, SkippedNames, ExpectedName, EmptyHint; on Windows the door is closed and the hint is today's sentence
    foreach ($k in @($door.Keys)) { $o[$k] = $door[$k] }
    Out-ClipJson $o
}
# M22: the recordings folder in this machine's own file window (Home-Model.ps1 Open-HomeRecordingFolder: always Get-RecordingFolder, never a path the page sent)
Register-ClipRoute -Method POST -Page home -Path '/api/home/open-folder' -MaxBody 256 -Handler {
    param($R)
    $o = Open-HomeRecordingFolder
    if (-not $o.ok) { return (Out-ClipError 409 ([string]$o.said)) }
    Out-ClipDone '' @{ Said = [string]$o.said }
}
Register-ClipRoute -Method GET -Page home -Path '/api/home/rec' -Handler {
    param($R)
    $r = Find-HomeRecording (Get-ClipQuery $R 'name'); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    Out-ClipJson (Get-HomeRecDetail $r)
}
Register-ClipRoute -Method GET -Page home -Path '/api/home/thumb' -Handler {
    param($R)
    $r = Find-HomeRecording (Get-ClipQuery $R 'name'); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    $p = New-RecordingThumb $r.File.FullName      # made once with ffmpeg when there is none yet (Home-Model.ps1)
    if (-not $p -or -not [IO.File]::Exists($p)) { return (Out-ClipStillMissing 'No picture of this recording yet.') }      # M22: no ffmpeg, a dark tile (Serve-Core.ps1)
    Out-ClipFile $p
}
Register-ClipRoute -Method GET -Page home -Path '/api/home/ai' -Handler { param($R) Out-ClipJson (Get-HomeAi) }
Register-ClipRoute -Method GET -Page home -Path '/api/home/doc' -Handler {
    param($R)
    $w = [string](Get-ClipQuery $R 'which'); if ($w -notin 'rules', 'ideas', 'setup') { return (Out-ClipError 400 'Rules, ideas or setup.') }
    if ($w -ne 'setup') { try { Initialize-Feedback } catch { Add-SilentError $_ } }
    $p = Get-HomeDocFile $w; $text = ''; $there = [IO.File]::Exists($p)
    if ($there) { $text = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) }
    Out-ClipJson ([ordered]@{ Which = $w; File = [IO.Path]::GetFileName($p); There = $there; Text = $text; Editable = ($w -ne 'setup') })
}

# ---------- changing ----------
Register-ClipRoute -Method POST -Page home -Path '/api/home/after' -MaxBody 1024 -Handler {
    param($R)
    $b = $R.Body; if (-not $b -or -not $b.PSObject.Properties['key'] -or -not $b.PSObject.Properties['value']) { return (Out-ClipError 400 'A setting and its value.') }
    $key = [string]$b.key; $v = $b.value
    switch ($key) {
        'autoHighlights' { if ($v -isnot [bool]) { return (Out-ClipError 400 'On or off.') } }
        'camRecord' {
            if (-not (Get-HomeMachine).CamRecording) { return (Out-ClipError 501 'Not available on this computer: camera recording needs Windows and Streamlabs Desktop.') }
            if ($v -isnot [bool]) { return (Out-ClipError 400 'On or off.') }
            if ($v) { $g = Get-HomeCamGuard; if ($g) { return (Out-ClipError 409 $g) } }
        }
        'contentKind' { if ($v -isnot [string] -or $v -notin 'gameplay', 'reaction', 'talk', 'other') { return (Out-ClipError 400 'Gameplay, Reactions, Talking or Other.') } }
        'splitAfterStream' { if ($v -isnot [string] -or $v -notin 'ask', 'always', 'never') { return (Out-ClipError 400 'Ask me, Always or Never.') } }
        'topic' {
            if ($v -isnot [string]) { return (Out-ClipError 400 'The game or topic is text.') }
            $v = $v.Trim(); if ($v.Length -gt 40) { return (Out-ClipError 400 'At most 40 letters.') }      # the field's MaxLength today
            if ($v -match '[\x00-\x1F]') { return (Out-ClipError 400 'One line of text.') }
            if ($v -eq (Get-ContentTopic)) { return (Out-ClipDone '' @{ Value = $v }) }
        }
        default { return (Out-ClipError 400 'Not an After stream setting.') }
    }
    $was = $null; try { $j = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json; if ($j -and $j.PSObject.Properties[$key]) { $was = $j.$key } } catch { $was = $null }
    Set-ClipSettingKey $key $v
    Out-ClipDone "After stream: $key '$was' -> '$v' (settings.json)" @{ Value = $v; After = (Get-HomeAfterStream) }
}
# Deleting a recording: refused while it is in use or worked on (this server's own jobs, then Home-Model.ps1 Test-RecordingBusy: the file opened by nobody else, a run file,
# an app process on it). The move to the Recycle Bin / the Trash is Platform.ps1's Remove-ClipFileToBin when this build has it; until then the answer says plainly that it
# is not available here.
Register-ClipRoute -Method POST -Page home -Path '/api/home/delete' -MaxBody 1024 -Handler {
    param($R)
    $r = Find-HomeRecording ([string]$R.Body.name); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    if (Get-HomeRunningJob $r.File.Name) { return (Out-ClipError 409 'Not deleted. Clip Studio is still working on it.') }
    $busy = Test-RecordingBusy $r.File; if ($busy) { return (Out-ClipError 409 "Not deleted. $busy") }
    if (-not (Get-Command Remove-ClipFileToBin -ErrorAction SilentlyContinue)) { return (Out-ClipError 501 'Not deleted: moving a recording to the Recycle Bin is not available here yet.') }
    $d = Remove-ClipFileToBin -Path $r.File.FullName
    if (Test-Path -LiteralPath $r.File.FullName) { return (Out-ClipError 409 $(if ($d -and $d.said) { "Not deleted: $($d.said)" } else { 'Not deleted: it is still there.' })) }
    Out-ClipDone "recording $($r.File.Name) moved to the bin from the page" @{ Said = $(if ($d -and $d.said) { [string]$d.said } else { 'Deleted.' }) }
}
Register-ClipRoute -Method POST -Page home -Path '/api/home/doc-save' -MaxBody 65536 -Handler {
    param($R)
    $w = [string]$R.Body.which; $t = $R.Body.text
    if ($w -notin 'rules', 'ideas') { return (Out-ClipError 400 'Rules or ideas.') }
    if ($t -isnot [string]) { return (Out-ClipError 400 'The text is text.') }
    if ($t.Length -gt 60000) { return (Out-ClipError 413 'Too long.') }
    Initialize-Feedback
    $p = Get-HomeDocFile $w
    $was = $(if ([IO.File]::Exists($p)) { [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) } else { '' })
    if ($was -ceq $t) { return (Out-ClipDone '' @{ File = [IO.Path]::GetFileName($p) }) }
    Use-ClipLock { Save-TextSafe $p $t }
    $n = @($t -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch '^\s*#' }).Count
    Out-ClipDone "saved $([IO.Path]::GetFileName($p)) from the page ($n line$(if ($n -ne 1) { 's' }) in use)" @{ File = [IO.Path]::GetFileName($p); Learning = (Get-HomeLearning) }
}
# The API key (Home-Model.ps1: the machine's key store), never written to a file, never sent back to the page.
Register-ClipRoute -Method POST -Page home -Path '/api/home/key-save' -MaxBody 1024 -Handler {
    param($R)
    $k = ([string]$R.Body.key).Trim()
    if (-not $k) { return (Out-ClipError 400 'Paste your key in the box first.') }
    if ($k -notmatch '^sk-ant-[A-Za-z0-9_-]{8,200}$') { return (Out-ClipError 400 'That does not look like a key (sk-ant-).') }
    if (-not (Test-HomeKeyStore)) { return (Out-ClipError 501 'Not available on this computer yet: the key store is a Windows setting.') }
    $s = Save-HomeKey $k; if (-not $s.ok) { return (Out-ClipError 501 ([string]$s.said)) }
    Out-ClipDone 'API key saved (the key store, ANTHROPIC_API_KEY)' @{ Status = [string]$s.said }
}
Register-ClipRoute -Method POST -Page home -Path '/api/home/key-remove' -MaxBody 256 -Handler {
    param($R)
    if (-not (Test-HomeKeyStore)) { return (Out-ClipError 501 'Not available on this computer yet: the key store is a Windows setting.') }
    $s = Remove-HomeKey; if (-not $s.ok) { return (Out-ClipError 501 ([string]$s.said)) }
    if (-not $s.was) { return (Out-ClipDone '' @{ Status = [string]$s.said }) }
    Out-ClipDone 'API key removed (the key store, ANTHROPIC_API_KEY)'
}
Register-ClipRoute -Method POST -Page home -Path '/api/home/key-test' -MaxBody 1024 -Handler {
    param($R)
    $k = ([string]$R.Body.key).Trim()
    if (-not $k) { $k = Get-HomeSavedKey }
    if (-not $k) { return (Out-ClipError 400 'No key to test. Paste one first.') }
    if ($k -notmatch '^sk-ant-[A-Za-z0-9_-]{8,200}$') { return (Out-ClipError 400 'That does not look like a key (sk-ant-).') }
    Out-ClipDone '' @{ Status = (Test-HomeKey $k) }
}
# "Connect with my Claude login": Home-Model.ps1 Start-ClaudeSignIn opens the sign-in window (Windows: a PowerShell window, as today; a Mac: Terminal). Where it cannot,
# it says how to sign in by hand.
Register-ClipRoute -Method POST -Page home -Path '/api/home/connect' -MaxBody 256 -Handler {
    param($R)
    $s = Start-ClaudeSignIn
    if (-not $s.ok) { return (Out-ClipError 409 ([string]$s.said)) }
    Out-ClipDone 'Claude login: sign-in window opened' @{ Status = [string]$s.said }
}

# ---------- the long jobs ----------
# Process stream, Find clips and Split into parts: one After-Stream.ps1 run per recording at a time, without its windows (-NoDialog: it writes what it made to -ResultFile
# instead) and with a stop file its Cancel writes (-StopFile): After-Stream.ps1 stops at its next step and ends what it started. What each button asks for is
# Home-Model.ps1 Get-HomeProcessDo. A run started elsewhere (the WPF window, the hotkeys) is found by its run file, and refused here as the server's own are.
function Get-HomeStopFile($Job) { if ($Job.ResultFile) { return [IO.Path]::ChangeExtension([string]$Job.ResultFile, '.stop') }; return '' }
Register-ClipJob -Page home -Name process -Key { param($Body) [string]$Body.name } -Start {
    param($Body)
    $r = Find-HomeRecording ([string]$Body.name); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    $w = Get-HomeProcessDo $r ([string]$Body.what); if ($w.Error) { return (Out-ClipError 400 $w.Error) }
    if (Get-RecordingRun $r.File.FullName) { return (Out-ClipError 409 'Already working on this.') }
    $res = New-HomeResultFile 'stream'; $stop = [IO.Path]::ChangeExtension($res, '.stop')
    $c = Start-HomeChild 'After-Stream.ps1' @('-Path', $r.File.FullName, '-Do', $w.Do, '-NoDialog', '-ResultFile', $res, '-StopFile', $stop) $res
    $c.Note = "$($w.Do) for $($r.File.Name)"
    return $c
} -Progress {
    param($Job)
    $d = ([string]$Job.Note -split ' for ')[0]
    "$(if ($d -eq 'split') { 'Splitting' } elseif ($d -match 'split') { 'Finding clips and splitting' } else { 'Finding clips' }), $(Get-HomeElapsed $Job)"
} -Cancel {
    param($Job)
    # the run's own stop first (it ends its children and says so in its result), then, if it has not ended in 12 s, its whole process tree
    $stop = Get-HomeStopFile $Job
    if ($stop) { try { [IO.File]::WriteAllText($stop, 'stop') } catch { Add-SilentError $_ } }
    $ended = $false; try { $ended = $Job.Process.WaitForExit(12000) } catch { $ended = $false }
    if (-not $ended) { Stop-ClipJobProcess $Job.Process }
} -OnEnd {
    param($Job, $Result)
    $stop = Get-HomeStopFile $Job; if ($stop) { try { if ([IO.File]::Exists($stop)) { [IO.File]::Delete($stop) } } catch { Add-SilentError $_ } }
    if ($Result -and $Result.PSObject.Properties['said']) { return [string]$Result.said }
    return ''
}
Register-ClipJob -Page home -Name cam-setup -Key { param($Body) 'camera' } -Start {
    param($Body)
    if (-not (Test-ClipIsWindows)) { return (Out-ClipError 501 'Not available on this computer: setting up camera recording needs Windows and Streamlabs Desktop.') }
    $res = New-HomeResultFile 'cam'
    $c = Start-HomeChild 'Cam-Setup.ps1' @('-ResultFile', $res) $res; $c.Note = 'camera set-up'; return $c
} -Progress { param($Job) "Talking to Streamlabs, $(Get-HomeElapsed $Job)" }
Register-ClipJob -Page home -Name review -Key { param($Body) 'review' } -Start {
    param($Body)
    $res = New-HomeResultFile 'appreview'
    $c = Start-HomeChild 'Review-App.ps1' @('-ResultFile', $res) $res; $c.Note = 'app review'; return $c
} -Progress { param($Job) "Claude is reviewing the app, $(Get-HomeElapsed $Job)" }
Register-ClipJob -Page home -Name setup -Key { param($Body) 'setup' } -Start {
    param($Body)
    $res = New-HomeResultFile 'setup'
    $c = Start-HomeChild 'Check-Setup.ps1' @('-ResultFile', $res) $res; $c.Note = 'setup check'; return $c
} -Progress { param($Job) "Checking this computer, $(Get-HomeElapsed $Job)" }
Register-ClipJob -Page home -Name feedback -Key { param($Body) 'feedback' } -Start {
    param($Body)
    $t = $Body.text; if ($t -isnot [string] -or -not $t.Trim()) { return (Out-ClipError 400 'Type what is wrong or missing in the box first.') }
    $t = $t.Trim(); if ($t.Length -gt 600) { return (Out-ClipError 400 'At most 600 letters.') }      # the box's MaxLength today
    $res = New-HomeResultFile 'fb'; $tf = [IO.Path]::ChangeExtension($res, '.txt'); [IO.File]::WriteAllText($tf, $t, (New-Object Text.UTF8Encoding($false)))
    $c = Start-HomeChild 'Send-Feedback.ps1' @('-TextFile', $tf, '-ResultFile', $res) $res; $c.Note = "feedback of $($t.Length) letters"; return $c
} -Progress { param($Job) "Sending, $(Get-HomeElapsed $Job)" }
Register-ClipJob -Page home -Name update -Key { param($Body) 'update' } -Start {
    param($Body)
    $apply = $false; if ($Body -and $Body.PSObject.Properties['apply']) { if ($Body.apply -isnot [bool]) { return (Out-ClipError 400 'Check or install.') }; $apply = [bool]$Body.apply }
    $res = New-HomeResultFile 'upd'
    $a = @(); if ($apply) { $a += '-Apply' }; $a += @('-ResultFile', $res)
    $c = Start-HomeChild 'Update-App.ps1' $a $res; $c.Note = $(if ($apply) { 'install update' } else { 'check for updates' }); return $c
} -Progress { param($Job) "$(if ($Job.Note -eq 'install update') { 'Installing the update' } else { 'Checking for a newer version' }), $(Get-HomeElapsed $Job)" }
Register-ClipJob -Page home -Name gallery -Key { param($Body) 'gallery' } -Start {
    param($Body)
    $c = Start-HomeChild 'New-Gallery.ps1' @('-Open') ''; $c.Note = 'gallery'; return $c
} -Progress { param($Job) "Building the gallery, $(Get-HomeElapsed $Job)" }
