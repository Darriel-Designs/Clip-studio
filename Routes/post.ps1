# Routes for the Post page (Web\pages\post): the clips saved as ready to post (Highlights\Posted), one at a time onto TikTok. Today's page is Post-Queue.ps1, a WPF screen.
# What the page reads and does is the engine's: Post-Queue-Model.ps1 (the queue, the preferences, the drafts, the caption, Mark posted, the autopilot's browser and job
# files) and the rule (Get-PostedGate, Set-PostedAnyway: Post-Rule.ps1, through Stages.ps1). This file checks what the page sends and answers. ASCII-only source.
#   GET  /api/post                 the queue (each clip's state and its "not checked" reason), the summary, the preferences, each clip's draft, the posting job if one runs
#   GET  /api/post/clip?name=      one saved clip's file (HTTP Range), only a file the queue lists
#   GET  /api/post/still?name=     one decoded frame of it (Get-PreviewPoster)
#   POST /api/post/prefs           { always, autoOpen, sound, autoPost }   postqueue.json, as Save-Prefs writes it (soundDb kept)
#   POST /api/post/copy            { name, caption, always }   the caption with the always-tags it lacks (Get-CaptionText); saves the preferences, as Copy caption does
#   POST /api/post/anyway          { name }   Set-PostedAnyway: your yes for this one clip, written in its history
#   POST /api/post/manual          { name, caption, always }   Post to TikTok with "Post for me" off: the rule asked again, the caption made; the page copies it and opens TikTok
#   POST /api/post/markposted      { name, caption, always }   moves the file to Posted\TikTok and appends posted-log.csv (Mark posted)
#   POST /api/post/show            { name }   Show file: the file manager on the clip (Show-ClipFile); 501 with the path until this machine has it
#   POST /api/post/autopilot       a job: Post to TikTok with "Post for me" on (TikTok-Autopilot.ps1 -JobFile -MarkPosted -ResultFile)
#   POST /api/post/draft           a job: Draft-Post.ps1 for one clip (Redraft; Answer and redraft; a clip with no draft yet)
#   POST /api/post/predraft        a job: Draft-Post.ps1 -Predraft, the captions still missing, one at a time (today's window did it on its timer)
#   POST /api/post/window          a job: TikTok-Autopilot.ps1 -Open (the TikTok window)
#   GET /api/post's Can says whether this machine can do Post for me (a browser the autopilot can drive) and, when not, why in plain words; the autopilot,
#   the window and turning Post for me on are refused with that sentence then (501 / 409).
# SAFETY. With -TestHooks (the tests and the pictures) nothing can post, upload or open a posting site: the tests pass -Seam 'StandIn=TikTok-Autopilot.ps1>Tests/Web-Post-Standin.ps1'
# and Start-ClipJobChild runs that stand-in, which only records the call, in the autopilot's place; "Post for me" off and Show file record the call and open nothing; and a draft is started only
# under the app's own dry setting (CLIP_CLAUDE_EXE, the stand-in Claude the tests point the app at), so no AI is asked.

. (Join-Path $script:CoreRoot 'Hook-Cover.ps1')
. (Join-Path $script:CoreRoot 'Stages.ps1')      # Get-PostedGate, Set-PostedAnyway (Post-Rule.ps1)

. (Join-Path $script:CoreRoot 'Post-Queue-Model.ps1')      # the queue, the preferences, the drafts, Mark posted, the browser (moved out of this file and Post-Queue.ps1)

# The three files a test points elsewhere (-Seam PostQueueFile, PostDraftsFile, PostedLogFile) are the engine's own seams (CLIP_POSTQUEUE_FILE, CLIP_POSTDRAFTS_FILE,
# CLIP_POSTEDLOG_FILE), set here for this server and every child it starts (Draft-Post.ps1, the autopilot), so all of them read and write the same scratch files.
# Normal use (no -TestHooks) sets nothing: each is the file beside the app. (Asked of FORGE: set them in Serve-ClipStudio.ps1 with BrandFile's, then this goes.)
$poSeamQueue = Get-ClipSeam 'PostQueueFile'; if ($poSeamQueue) { $env:CLIP_POSTQUEUE_FILE = $poSeamQueue }
$poSeamDrafts = Get-ClipSeam 'PostDraftsFile'; if ($poSeamDrafts) { $env:CLIP_POSTDRAFTS_FILE = $poSeamDrafts }
$poSeamLog = Get-ClipSeam 'PostedLogFile'; if ($poSeamLog) { $env:CLIP_POSTEDLOG_FILE = $poSeamLog }

# The fields of a body the preferences take, checked: always is text of at most 500 characters, the switches are true or false. Returns a sentence when one is wrong.
function Test-PostPrefsBody($Body) {
    if ($null -eq $Body) { return 'No preferences were sent.' }
    if ($Body.PSObject.Properties['always'] -and $null -ne $Body.always -and (-not ($Body.always -is [string]) -or $Body.always.Length -gt 500)) { return 'The hashtags are text of at most 500 characters.' }
    foreach ($k in 'autoOpen', 'sound', 'autoPost') { if ($Body.PSObject.Properties[$k] -and -not ($Body.$k -is [bool])) { return "$k is true or false." } }
    return ''
}
# The caption and hashtags a POST body carries, checked: text of at most 4000 and 500 characters. Returns a sentence when one is wrong.
function Test-PostCaptionBody($Body) {
    if ($null -eq $Body) { return 'Nothing was sent.' }
    foreach ($k in @(@('caption', 4000), @('always', 500))) {
        $v = $Body.PSObject.Properties[$k[0]]
        if ($v -and $null -ne $v.Value -and (-not ($v.Value -is [string]) -or $v.Value.Length -gt $k[1])) { return "The $($k[0]) is text of at most $($k[1]) characters." }
    }
    return ''
}

# The jobs this server runs for the Post page: the running draft per clip, and the running post (one at a time, as today's $script:posting).
function Get-PostJobs([string]$Kind) { return @($ClipShared.Jobs.Values | ForEach-Object { Update-ClipJobState $_; $_ } | Where-Object { $_.Kind -eq $Kind -and $_.State -eq 'running' }) }
# Under -TestHooks a step that would reach outside the app (open TikTok, show the file in the file manager) only records itself, beside the queue file a test
# points the route at (the PostQueueFile seam), else in the temp folder. Returns nothing.
function Write-PostTestStep([hashtable]$What) {
    $qf = Get-ClipSeam 'PostQueueFile'
    $rec = $(if ($qf) { Join-Path (Split-Path -Parent $qf) 'post-manual.log' } else { Join-Path (Get-ClipTempDir) 'clipstudio-web-post-manual.log' })
    $o = [ordered]@{ at = (Get-Date).ToString('s') }; foreach ($k in $What.Keys) { $o[$k] = $What[$k] }
    Use-ClipLock { [IO.File]::AppendAllText($rec, ($o | ConvertTo-Json -Compress) + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false))) }
}

Register-ClipRoute -Method GET -Page post -Path '/api/post' -Handler {
    param($R)
    $queue = @(Get-PostQueue)
    $drafting = @{}; foreach ($j in (Get-PostJobs 'post.draft')) { $drafting[[string]$j.Key] = $true }
    $posting = @(Get-PostJobs 'post.autopilot') | Select-Object -First 1
    $inv = [Globalization.CultureInfo]::InvariantCulture
    Out-ClipJson ([ordered]@{
        Summary = (Get-PostSummary $queue)
        Queue = @(for ($i = 0; $i -lt $queue.Count; $i++) {
            $q = $queue[$i]; $g = $q.Gate
            [ordered]@{
                Index = $i; Name = $q.Name; Title = $q.Title; Layout = $q.Layout; Saved = $q.Saved.ToString('s'); SavedText = $q.Saved.ToString('MMM d, h:mm tt', $inv)
                Gate = [ordered]@{ Ok = [bool]$g.Ok; Kind = [string]$g.Kind; Line = [string]$g.Line; Why = [string]$g.Why; Anyway = [bool]$g.Anyway }
                Draft = (Get-PostDraftView $q ([bool]$drafting[$q.Name]))
            }
        })
        Prefs = (Get-PostPrefs)
        Can = (Get-PostCapability)
        Posting = $(if ($posting) { [ordered]@{ JobId = $posting.Id; Name = [string]$posting.Key; Note = [string]$posting.Note } } else { $null })
        Folder = (Get-PostedFolder)
        TestHooks = [bool]$ClipShared.TestHooks
    })
}
Register-ClipRoute -Method GET -Page post -Path '/api/post/clip' -Handler {
    param($R)
    $q = Find-PostClip (Get-ClipQuery $R 'name'); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    Out-ClipFile $q.Path
}
Register-ClipRoute -Method GET -Page post -Path '/api/post/still' -Handler {
    param($R)
    $q = Find-PostClip (Get-ClipQuery $R 'name'); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $s = Get-PreviewPoster $q.File 0.5
    if (-not $s) { return (Out-ClipStillMissing 'No still could be made of this clip.') }      # M22: no ffmpeg, a dark tile (Serve-Core.ps1)
    Out-ClipFile $s
}

Register-ClipRoute -Method POST -Page post -Path '/api/post/prefs' -MaxBody 2048 -Handler {
    param($R)
    $bad = Test-PostPrefsBody $R.Body; if ($bad) { return (Out-ClipError 400 $bad) }
    # Post for me cannot be turned on where this machine cannot do it (no browser it can drive): the switch is withdrawn, never faked
    if ($R.Body.PSObject.Properties['autoPost'] -and $R.Body.autoPost) { $can = Get-PostCapability; if (-not $can.PostForMe) { return (Out-ClipError 409 $can.PostForMeSaid) } }
    $ch = @(Save-PostPrefs $R.Body)
    Out-ClipDone $(if ($ch.Count) { "post preferences: $($ch -join ', ') (postqueue.json)" } else { '' }) (Get-PostPrefs)
}
Register-ClipRoute -Method POST -Page post -Path '/api/post/copy' -MaxBody 16384 -Handler {
    param($R)
    $bad = Test-PostCaptionBody $R.Body; if ($bad) { return (Out-ClipError 400 $bad) }
    $q = Find-PostClip ([string]$R.Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $ch = @(Save-PostPrefs ([pscustomobject]@{ always = [string]$R.Body.always }))
    $text = Get-PostCaptionText ([string]$R.Body.caption) ([string]$R.Body.always)
    Out-ClipDone "caption made for copying: $($q.Name)$(if ($ch.Count) { "; post preferences: $($ch -join ', ') (postqueue.json)" })" @{ Caption = $text }
}
Register-ClipRoute -Method POST -Page post -Path '/api/post/anyway' -MaxBody 2048 -Handler {
    param($R)
    $q = Find-PostClip ([string]$R.Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    if ($q.Gate.Ok) { return (Out-ClipDone '' @{ Ok = $true; Said = 'It may already be posted: nothing to overrule.' }) }
    $a = $null; try { $a = Use-ClipLock { Set-PostAnyway $q } } catch { Add-SilentError $_; return (Out-ClipError 500 "Your yes could not be recorded: $($_.Exception.Message)") }
    Out-ClipDone "post it anyway, by you: $($q.Name) ($([string]$q.Gate.Why))$(if (-not $a.Ok) { ' - NOT recorded' })" @{ Ok = [bool]$a.Ok; Said = [string]$a.Said }
}
# The step that hands a clip to the outside world. Today (Post-Queue.ps1:233-238 Do-ManualPost) it copies the caption, opens TikTok's upload page in the browser and shows
# the file in the file manager. In the web build the page copies the caption and opens the address this returns. With -TestHooks it only records the call and returns no address.
function Invoke-PostManualStep($q, [string]$Caption) {
    if ($ClipShared.TestHooks) { Write-PostTestStep @{ step = 'manual'; path = $q.Path; caption = $Caption; wouldOpen = $script:PostUploadUrl }; return '' }
    return $script:PostUploadUrl
}
Register-ClipRoute -Method POST -Page post -Path '/api/post/manual' -MaxBody 16384 -Handler {
    param($R)
    $bad = Test-PostCaptionBody $R.Body; if ($bad) { return (Out-ClipError 400 $bad) }
    $q = Find-PostClip ([string]$R.Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $ch = @(Save-PostPrefs ([pscustomobject]@{ always = [string]$R.Body.always }))
    $refused = Get-PostRefusal $q; if ($refused) { return (Out-ClipError 409 $refused) }
    $text = Get-PostCaptionText ([string]$R.Body.caption) ([string]$R.Body.always)
    $url = Invoke-PostManualStep $q $text
    Out-ClipDone "post to TikTok by hand: $($q.Name) (caption made for the page to copy$(if ($url) { "; the page opens $url" } else { '; test mode: recorded only, nothing opened' }))$(if ($ch.Count) { "; post preferences: $($ch -join ', ')" })" ([ordered]@{ Caption = $text; UploadUrl = $url; Path = $q.Path; Folder = (Split-Path $q.Path -Parent) })
}
# Mark posted: Move-PostToPosted (Post-Queue-Model.ps1), the file into Posted\TikTok and one line into posted-log.csv
Register-ClipRoute -Method POST -Page post -Path '/api/post/markposted' -MaxBody 16384 -Handler {
    param($R)
    $bad = Test-PostCaptionBody $R.Body; if ($bad) { return (Out-ClipError 400 $bad) }
    $q = Find-PostClip ([string]$R.Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $m = Move-PostToPosted $q.Path (Get-PostCaptionText ([string]$R.Body.caption) ([string]$R.Body.always))
    if (-not $m.Ok) { return (Out-ClipError 500 $m.Said) }
    Out-ClipDone "marked posted to TikTok: $([IO.Path]::GetFileName($m.Dest)) (moved to Posted\TikTok; posted-log.csv)" @{ File = [IO.Path]::GetFileName($m.Dest) }
}
# Show file: the file manager opens on the clip, through Platform.ps1's Show-ClipFile (the file manager of this machine). Until that is there (piece P1) the
# path is said instead. With -TestHooks it only records the call: no window opens.
Register-ClipRoute -Method POST -Page post -Path '/api/post/show' -MaxBody 2048 -Handler {
    param($R)
    $q = Find-PostClip ([string]$R.Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    if ($ClipShared.TestHooks) { Write-PostTestStep @{ step = 'show'; path = $q.Path }; return (Out-ClipDone "show file, test mode: recorded only, nothing opened: $($q.Name)" @{ Ok = $true; Said = 'Test mode: nothing was opened.'; Path = $q.Path }) }
    if (-not (Get-Command Show-ClipFile -ErrorAction SilentlyContinue)) { return (Out-ClipError 501 "Not available yet: showing the file. It is $($q.Path)") }
    $s = Show-ClipFile -Path $q.Path
    if (-not $s.ok) { return (Out-ClipError 501 "$([string]$s.said) It is $($q.Path)") }
    Out-ClipDone "show file: $($q.Name)" @{ Ok = $true; Said = [string]$s.said; Path = $q.Path }
}

# Post to TikTok with "Post for me" on: the caption goes in a job file (New-PostJobFile); the autopilot uploads, writes the caption, posts and with -MarkPosted files the clip
# under Posted\TikTok. Its result file is { ok, message, url }. At the end the job file goes, and pairs left by older posts (Remove-PostJobFiles); the result file stays for
# the page to read. With -TestHooks the stand-in runs instead. Where this machine cannot drive a browser, Post for me is withdrawn: 501 with the reason.
Register-ClipJob -Page post -Name autopilot -Key { param($Body) 'tiktok' } -Start {
    param($Body)
    $bad = Test-PostCaptionBody $Body; if ($bad) { return (Out-ClipError 400 $bad) }
    $q = Find-PostClip ([string]$Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $can = Get-PostCapability; if (-not $can.PostForMe) { return (Out-ClipError 501 $can.PostForMeSaid) }
    [void](Save-PostPrefs ([pscustomobject]@{ always = [string]$Body.always }))
    $refused = Get-PostRefusal $q; if ($refused) { return (Out-ClipError 409 $refused) }
    if (-not (Get-PostPrefs).autoPost) { return (Out-ClipError 409 'Post for me is off: Post copies the caption and opens TikTok instead.') }
    $jf = New-PostJobFile $q.Path (Get-PostCaptionText ([string]$Body.caption) ([string]$Body.always))
    $r = Start-ClipJobChild 'TikTok-Autopilot.ps1' @('-JobFile', $jf.JobFile, '-MarkPosted', '-ResultFile', $jf.ResultFile)
    $r.ResultFile = $jf.ResultFile; $r.Note = "posting to TikTok: $($q.Name)"
    return $r
} -OnEnd {
    param($Job, $Result)
    $n = Remove-PostJobFiles -JobFile ([string]$Job.ResultFile -replace '\.json$', '.job')
    "the post's job file removed ($n file$(if ($n -ne 1) { 's' }) in all, older posts' pairs included)"
}
# A draft for one clip (Get-PostDraftPlan: no caption is drafted for a clip the rule refuses until you overrule it; answers go with -Answers).
Register-ClipJob -Page post -Name draft -Key { param($Body) [string]$Body.name } -Start {
    param($Body)
    $q = Find-PostClip ([string]$Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $force = [bool]($Body.force -is [bool] -and $Body.force)
    $answers = [string]$Body.answers; if ($answers.Length -gt 1000) { return (Out-ClipError 400 'The answer is text of at most 1000 characters.') }
    $plan = Get-PostDraftPlan $q $force $answers; if ($plan.Refused) { return (Out-ClipError 409 $plan.Refused) }
    if ($ClipShared.TestHooks -and -not $env:CLIP_CLAUDE_EXE) { return (Out-ClipError 409 'Test mode: a draft runs only with the app''s dry setting (CLIP_CLAUDE_EXE).') }
    $r = Start-ClipJobChild 'Draft-Post.ps1' $plan.Args
    $r.Note = $plan.Note
    return $r
}
# Pre-drafting (Post-Queue.ps1:396-399, which did it on the window's 3 s timer): ONE background job, Draft-Post.ps1 -Predraft, drafts every clip that may go on
# and has no caption yet, one at a time, oldest first. Not while a draft of one clip runs; nothing to do is said, not started.
# M22: Background: the Post page starts it by itself while it is open (page.js predraft); the quit asks nothing about it
Register-ClipJob -Page post -Name predraft -Background -Key { param($Body) 'predraft' } -Start {
    param($Body)
    if (@(Get-PostJobs 'post.draft').Count) { return (Out-ClipError 409 'A caption is being written already; the rest are drafted after it.') }
    $next = Get-PostPredraftNext (Get-PostQueue)
    if (-not $next) { return (Out-ClipDone '' @{ JobId = $null; Said = 'Every clip that may be posted has a caption.' }) }
    if ($ClipShared.TestHooks -and -not $env:CLIP_CLAUDE_EXE) { return (Out-ClipError 409 'Test mode: a draft runs only with the app''s dry setting (CLIP_CLAUDE_EXE).') }
    $r = Start-ClipJobChild 'Draft-Post.ps1' @('-Predraft')
    $r.Note = "drafting the captions still missing, first $($next.Name)"
    return $r
}
# The TikTok window: the autopilot opens Clip Studio's own browser window on TikTok (TikTok-Autopilot.ps1 -Open), where you sign in once. Withdrawn (501, with the reason)
# where this machine cannot drive a browser. With -TestHooks the stand-in runs instead.
Register-ClipJob -Page post -Name window -Key { param($Body) 'window' } -Start {
    param($Body)
    $can = Get-PostCapability; if (-not $can.PostForMe) { return (Out-ClipError 501 $can.PostForMeSaid) }
    $r = Start-ClipJobChild 'TikTok-Autopilot.ps1' @('-Open')
    $r.Note = "opening Clip Studio's TikTok window"
    return $r
}
