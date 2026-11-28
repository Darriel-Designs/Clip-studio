# Routes for the Post page (Web\pages\post): the clips saved as ready to post (Highlights\Posted), one at a time onto TikTok. Today's page is Post-Queue.ps1, a WPF screen;
# its own small functions (the queue, the caption, the drafts, the preferences, Mark posted) live only inside that file, so faithful copies are here, each marked
# COPIED FROM. The rule (Get-PostedGate, Set-PostedAnyway) is the engine's (Post-Rule.ps1, through Stages.ps1). ASCII-only source.
#   GET  /api/post                 the queue (each clip's state and its "not checked" reason), the summary, the preferences, each clip's draft, the posting job if one runs
#   GET  /api/post/clip?name=      one saved clip's file (HTTP Range), only a file the queue lists
#   GET  /api/post/still?name=     one decoded frame of it (Get-PreviewPoster)
#   POST /api/post/prefs           { always, autoOpen, sound, autoPost }   postqueue.json, as Save-Prefs writes it (soundDb kept)
#   POST /api/post/copy            { name, caption, always }   the caption with the always-tags it lacks (Get-CaptionText); saves the preferences, as Copy caption does
#   POST /api/post/anyway          { name }   Set-PostedAnyway: your yes for this one clip, written in its history
#   POST /api/post/manual          { name, caption, always }   Post to TikTok with "Post for me" off: the rule asked again, the caption made; the page copies it and opens TikTok
#   POST /api/post/markposted      { name, caption, always }   moves the file to Posted\TikTok and appends posted-log.csv (Mark posted)
#   POST /api/post/autopilot       a job: Post to TikTok with "Post for me" on (TikTok-Autopilot.ps1 -JobFile -MarkPosted -ResultFile)
#   POST /api/post/draft           a job: Draft-Post.ps1 for one clip (Redraft; Answer and redraft; a clip with no draft yet)
#   POST /api/post/window          a job: TikTok-Autopilot.ps1 -Open (the TikTok window)
# SAFETY. With -TestHooks (the tests and the pictures) nothing can post, upload or open a posting site: the tests pass -Seam 'StandIn=TikTok-Autopilot.ps1>Tests/Web-Post-Standin.ps1'
# and Start-ClipJobChild runs that stand-in, which only records the call, in the autopilot's place; "Post for me" off records the call and hands the page no address to open; and a draft is started only
# under the app's own dry setting (CLIP_CLAUDE_EXE, the stand-in Claude the tests point the app at), so no AI is asked.

. (Join-Path $script:CoreRoot 'Hook-Cover.ps1')
. (Join-Path $script:CoreRoot 'Stages.ps1')      # Get-PostedGate, Set-PostedAnyway (Post-Rule.ps1)

# COPIED FROM Post-Queue.ps1:18, 22-25 (the file names and the default preferences)
$script:PostUploadUrl = 'https://www.tiktok.com/tiktokstudio/upload'
# postqueue.json, postdrafts.json, posted-log.csv: beside the app, where Draft-Post.ps1 and the autopilot read them; a test points each elsewhere (Get-ClipSeam PostQueueFile, PostDraftsFile, PostedLogFile)
function Get-PostFile([string]$Leaf) {
    $seam = $(switch ($Leaf) { 'postqueue.json' { Get-ClipSeam 'PostQueueFile' } 'postdrafts.json' { Get-ClipSeam 'PostDraftsFile' } 'posted-log.csv' { Get-ClipSeam 'PostedLogFile' } default { '' } })
    if ($seam) { return $seam }
    return (Join-Path $script:CoreRoot $Leaf)
}

# COPIED FROM Post-Queue.ps1:25-26 (the preferences, read)
function Get-PostPrefs {
    $prefs = [pscustomobject][ordered]@{ always = (Get-ContentTag); autoOpen = $true; sound = $true; soundDb = -40; autoPost = $false }
    $f = Get-PostFile 'postqueue.json'
    if (Test-Path -LiteralPath $f) { try { $p = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json; if ($p.always -ne $null) { $prefs.always = [string]$p.always }; if ($p.autoOpen -ne $null) { $prefs.autoOpen = [bool]$p.autoOpen }; if ($p.sound -ne $null) { $prefs.sound = [bool]$p.sound }; if ($p.autoPost -ne $null) { $prefs.autoPost = [bool]$p.autoPost }; if ($p.soundDb -ne $null) { $prefs.soundDb = [int]$p.soundDb } } catch { Add-SilentError $_ } }
    return $prefs
}
# COPIED FROM Post-Queue.ps1:254-257 (Save-Prefs). The fields the page sent replace the ones it names; the rest are kept. Returns the list of what changed.
function Save-PostPrefs($Body) {
    return (Use-ClipLock {
        $prefs = Get-PostPrefs; $changed = @()
        foreach ($k in 'always', 'autoOpen', 'sound', 'autoPost') {
            if ($null -eq $Body.PSObject.Properties[$k]) { continue }
            $v = $(if ($k -eq 'always') { ([string]$Body.$k).Trim() } else { [bool]$Body.$k })
            if ("$($prefs.$k)" -cne "$v") { $changed += "$k '$($prefs.$k)' -> '$v'"; $prefs.$k = $v }
        }
        if ($changed.Count) { [IO.File]::WriteAllText((Get-PostFile 'postqueue.json'), ($prefs | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))) }
        return $changed
    })
}
# The fields of a body the preferences take, checked: always is text of at most 500 characters, the switches are true or false. Returns a sentence when one is wrong.
function Test-PostPrefsBody($Body) {
    if ($null -eq $Body) { return 'No preferences were sent.' }
    if ($Body.PSObject.Properties['always'] -and $null -ne $Body.always -and (-not ($Body.always -is [string]) -or $Body.always.Length -gt 500)) { return 'The hashtags are text of at most 500 characters.' }
    foreach ($k in 'autoOpen', 'sound', 'autoPost') { if ($Body.PSObject.Properties[$k] -and -not ($Body.$k -is [bool])) { return "$k is true or false." } }
    return ''
}

# COPIED FROM Post-Queue.ps1:145-154 (Get-Title, Get-Queue): the saved clips, oldest first, each with the rule's answer. A gate that cannot be read fails closed.
function Get-PostTitle([string]$base) { return ($base -replace '\s*\([^)]*\)\s*$', '').Trim() }
function Get-PostQueue {
    $postedDir = Get-PostedFolder
    if (-not (Test-Path -LiteralPath $postedDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $postedDir -File -Filter *.mp4 | Sort-Object LastWriteTime | ForEach-Object {
        $layout = if ($_.BaseName -match '\(([^)]*)\)\s*$') { $Matches[1] } else { '' }
        $gate = $null; try { $gate = Get-PostedGate $_.FullName } catch { Add-SilentError $_ }
        if (-not $gate) { $gate = [pscustomobject]@{ Ok = $false; Kind = 'not checked'; Why = 'Its check could not be read.'; Line = 'Not checked'; Anyway = $false } }
        [pscustomobject]@{ Path = $_.FullName; Name = $_.Name; Title = Get-PostTitle $_.BaseName; Layout = $layout; Saved = $_.LastWriteTime; Gate = $gate; File = $_ }
    })
}
# One clip of the queue named by its file name: a plain name (no folder part) that Get-PostQueue lists, or $null. Never a path the browser made up.
function Find-PostClip([string]$Name) {
    if (-not $Name -or $Name.Length -gt 260 -or $Name.IndexOfAny([char[]]@('/', '\', ':', [char]0)) -ge 0 -or $Name -eq '.' -or $Name -eq '..') { return $null }
    foreach ($q in (Get-PostQueue)) { if ([string]::Equals($q.Name, $Name, $script:PathCmp)) { return $q } }
    return $null
}

# COPIED FROM Post-Queue.ps1:164 (Get-Draft): the drafts Claude wrote (Draft-Post.ps1), postdrafts.json, keyed by file name
function Get-PostDraft([string]$name) { $f = Get-PostFile 'postdrafts.json'; if (Test-Path -LiteralPath $f) { try { return (Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson).$name } catch { Add-SilentError $_ } }; return $null }
# COPIED FROM Post-Queue.ps1:176-193 (Format-Sec, Show-Draft): what the caption tab shows for one clip. Ready: a caption is there. Ask: Claude's questions stand
# (asked, not answered, not being redrafted). Note: "Caption ready." or the writing line. Why: what the Why? fold holds.
function Get-PostDraftView($q, [bool]$Running) {
    $d = Get-PostDraft $q.Name
    $qs = @(if ($d -and $d.questions -and -not $d.answers) { @($d.questions) | ForEach-Object { [string]$_ } })
    $ready = [bool]($d -and $d.caption -and $d.status -ne 'drafting')
    $writing = [bool]($Running -or ($d -and $d.status -eq 'drafting'))
    $why = ''
    if ($ready) {
        $why = $(if ($d.status -eq 'ready') { "Searches it should rank for: $(@($d.keywords) -join ', ').  Best cover: the frame at $([TimeSpan]::FromSeconds([double]$d.cover).ToString('m\:ss')).  $([string]$d.note)" } else { [string]$d.note })
    }
    return [ordered]@{
        Status = $(if ($d) { [string]$d.status } else { '' }); Ready = $ready; Writing = $writing
        Caption = $(if ($ready) { [string]$d.caption } else { '' })
        Note = $(if ($ready) { 'Caption ready.' } elseif ($writing) { 'Claude is writing the caption (about a minute)...' } else { '' })
        Why = $why.Trim(); Questions = $qs; Ask = [bool]($qs.Count -and $d.status -ne 'drafting' -and -not $Running)
        Started = $(if ($d -and $d.started) { [string]$d.started } else { '' })
    }
}
# COPIED FROM Post-Queue.ps1:155-161 (Get-CaptionText): the caption, with every always-include hashtag it is missing added at the end
function Get-PostCaptionText([string]$Caption, [string]$Tags) {
    $cap = ([string]$Caption).Trim()
    $missing = @([regex]::Matches([string]$Tags, '#\w+') | ForEach-Object { $_.Value } | Where-Object { $cap -notmatch ('(?i)' + [regex]::Escape($_) + '(?!\w)') })
    if ($missing) { $cap = ($cap + ' ' + ($missing -join ' ')).Trim() }
    return $cap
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

# COPIED FROM Post-Queue.ps1:275-279 (the summary over the list) and 268 (each row's second line: the layout and when it was saved)
function Get-PostSummary($queue) {
    $postedDir = Get-PostedFolder
    $posted = @(Get-ChildItem -LiteralPath (Join-Path $postedDir 'TikTok') -File -Filter *.mp4 -ErrorAction SilentlyContinue).Count
    $titles = @($queue | ForEach-Object Title | Sort-Object -Unique).Count
    $refused = @($queue | Where-Object { -not $_.Gate.Ok }).Count
    $n = @($queue).Count
    return [ordered]@{
        Waiting = $n; Refused = $refused; Titles = $titles; Posted = $posted
        Text = $(if ($n) { "$n waiting$(if ($refused) { ", $refused cannot be posted" }). $posted posted so far." } else { "Nothing waiting. $posted posted so far." })
        Tip = $(if ($n) { "$n videos waiting ($titles different clips), oldest first. A clip that was not checked, or failed its check, cannot be posted." } else { '' })
    }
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
    if (-not $s) { return (Out-ClipError 404 'No still could be made of this clip.') }
    Out-ClipFile $s
}

Register-ClipRoute -Method POST -Page post -Path '/api/post/prefs' -MaxBody 2048 -Handler {
    param($R)
    $bad = Test-PostPrefsBody $R.Body; if ($bad) { return (Out-ClipError 400 $bad) }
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
    # COPIED FROM Post-Queue.ps1:307-313 (Post it anyway)
    $g = $null; try { $g = Use-ClipLock { Set-PostedAnyway $q.Path } } catch { Add-SilentError $_; return (Out-ClipError 500 "Your yes could not be recorded: $($_.Exception.Message)") }
    $ok = [bool]($g -and $g.Ok)
    Out-ClipDone "post it anyway, by you: $($q.Name) ($([string]$q.Gate.Why))$(if (-not $ok) { ' - NOT recorded' })" @{ Ok = $ok; Said = $(if ($ok) { 'Recorded as your call. Nothing is posted yet.' } else { 'Your yes could not be recorded, so the clip is still refused.' }) }
}
# The rule, asked again at the moment of posting (Post-Queue.ps1:199-207 Test-PostGate): $null when the clip may go on, else the refusal to send back.
function Get-PostRefusal($q) {
    $g = $null; try { $g = Get-PostedGate $q.Path } catch { Add-SilentError $_ }
    if ($g -and $g.Ok) { return $null }
    $line = $(if ($g) { [string]$g.Line } else { 'Not checked' }); $why = $(if ($g) { [string]$g.Why } else { 'Its check could not be read.' })
    return (Out-ClipError 409 "Not posted. $line. Post it anyway is under More.")
}
# The step that hands a clip to the outside world. Today (Post-Queue.ps1:233-238 Do-ManualPost) it copies the caption, opens TikTok's upload page in the browser and shows
# the file in the file manager. In the web build the page copies the caption and opens the address this returns. With -TestHooks it only records the call and returns no address.
function Invoke-PostManualStep($q, [string]$Caption) {
    if ($ClipShared.TestHooks) {
        # the record sits beside the queue file a test points the route at (PostQueueFile seam), else in the temp folder
        $qf = Get-ClipSeam 'PostQueueFile'
        $rec = $(if ($qf) { Join-Path (Split-Path -Parent $qf) 'post-manual.log' } else { Join-Path ([IO.Path]::GetTempPath()) 'clipstudio-web-post-manual.log' })
        $line = ([ordered]@{ at = (Get-Date).ToString('s'); step = 'manual'; path = $q.Path; caption = $Caption; wouldOpen = $script:PostUploadUrl } | ConvertTo-Json -Compress)
        Use-ClipLock { [IO.File]::AppendAllText($rec, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false))) }
        return ''
    }
    return $script:PostUploadUrl
}
Register-ClipRoute -Method POST -Page post -Path '/api/post/manual' -MaxBody 16384 -Handler {
    param($R)
    $bad = Test-PostCaptionBody $R.Body; if ($bad) { return (Out-ClipError 400 $bad) }
    $q = Find-PostClip ([string]$R.Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $ch = @(Save-PostPrefs ([pscustomobject]@{ always = [string]$R.Body.always }))
    $refused = Get-PostRefusal $q; if ($refused) { return $refused }
    $text = Get-PostCaptionText ([string]$R.Body.caption) ([string]$R.Body.always)
    $url = Invoke-PostManualStep $q $text
    Out-ClipDone "post to TikTok by hand: $($q.Name) (caption made for the page to copy$(if ($url) { "; the page opens $url" } else { '; test mode: recorded only, nothing opened' }))$(if ($ch.Count) { "; post preferences: $($ch -join ', ')" })" ([ordered]@{ Caption = $text; UploadUrl = $url; Path = $q.Path; Folder = (Split-Path $q.Path -Parent) })
}
# COPIED FROM Post-Queue.ps1:351-366 (Mark posted): the file goes into Posted\TikTok (a second file of the same name gets the time added) and one line into posted-log.csv
Register-ClipRoute -Method POST -Page post -Path '/api/post/markposted' -MaxBody 16384 -Handler {
    param($R)
    $bad = Test-PostCaptionBody $R.Body; if ($bad) { return (Out-ClipError 400 $bad) }
    $q = Find-PostClip ([string]$R.Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $cap = Get-PostCaptionText ([string]$R.Body.caption) ([string]$R.Body.always)
    $moved = Use-ClipLock {
        $doneDir = Join-Path (Get-PostedFolder) 'TikTok'
        New-Item -ItemType Directory -Force $doneDir | Out-Null
        $dest = Join-Path $doneDir $q.Name
        if (Test-Path -LiteralPath $dest) { $dest = Join-Path $doneDir ("{0} {1}{2}" -f [IO.Path]::GetFileNameWithoutExtension($q.Name), (Get-Date -Format 'yyyyMMdd-HHmmss'), [IO.Path]::GetExtension($q.Name)) }
        try {
            Move-Item -LiteralPath $q.Path -Destination $dest -ErrorAction Stop
            $hist = Get-PostFile 'posted-log.csv'
            $line = '"{0}","{1}","{2}"' -f (Get-Date -Format 's'), ([IO.Path]::GetFileName($dest) -replace '"', "'"), ($cap -replace '"', "'" -replace '\r?\n', ' ')
            if (-not (Test-Path -LiteralPath $hist)) { [IO.File]::WriteAllText($hist, "posted,file,caption`r`n", (New-Object Text.UTF8Encoding($false))) }
            [IO.File]::AppendAllText($hist, "$line`r`n", (New-Object Text.UTF8Encoding($false)))
            return $dest
        } catch { return (Out-ClipError 500 "Couldn't move the file: $($_.Exception.Message)") }
    }
    if ($moved -is [hashtable]) { return $moved }
    Out-ClipDone "marked posted to TikTok: $([IO.Path]::GetFileName($moved)) (moved to Posted\TikTok; posted-log.csv)" @{ File = [IO.Path]::GetFileName($moved) }
}

# COPIED FROM Post-Queue.ps1:217-232 (Do-Post with "Post for me" on): the caption goes in a job file (no quoting of emoji on a command line); the autopilot uploads, writes
# the caption, posts and with -MarkPosted files the clip under Posted\TikTok. Its result file is { ok, message, url }. With -TestHooks the stand-in runs instead.
Register-ClipJob -Page post -Name autopilot -Key { param($Body) 'tiktok' } -Start {
    param($Body)
    $bad = Test-PostCaptionBody $Body; if ($bad) { return (Out-ClipError 400 $bad) }
    $q = Find-PostClip ([string]$Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    [void](Save-PostPrefs ([pscustomobject]@{ always = [string]$Body.always }))
    $refused = Get-PostRefusal $q; if ($refused) { return $refused }
    if (-not (Get-PostPrefs).autoPost) { return (Out-ClipError 409 'Post for me is off: Post copies the caption and opens TikTok instead.') }
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clip-post-' + [Guid]::NewGuid().ToString('N') + '.json')
    $capFile = $res -replace '\.json$', '.job'
    [IO.File]::WriteAllText($capFile, (@{ path = $q.Path; caption = (Get-PostCaptionText ([string]$Body.caption) ([string]$Body.always)) } | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    $r = Start-ClipJobChild 'TikTok-Autopilot.ps1' @('-JobFile', $capFile, '-MarkPosted', '-ResultFile', $res)
    $r.ResultFile = $res; $r.Note = "posting to TikTok: $($q.Name)"
    return $r
}
# COPIED FROM Post-Queue.ps1:166-174 (Start-Draft): no caption is drafted for a clip the rule refuses until you overrule it (force); answers go with -Answers.
Register-ClipJob -Page post -Name draft -Key { param($Body) [string]$Body.name } -Start {
    param($Body)
    $q = Find-PostClip ([string]$Body.name); if (-not $q) { return (Out-ClipError 404 'Not a clip in the post queue.') }
    $force = [bool]($Body.force -is [bool] -and $Body.force)
    $answers = [string]$Body.answers; if ($answers.Length -gt 1000) { return (Out-ClipError 400 'The answer is text of at most 1000 characters.') }
    if ($q.Gate -and -not $q.Gate.Ok -and -not $force) { return (Out-ClipError 409 'No caption is drafted for a clip the rule refuses.') }
    if ($ClipShared.TestHooks -and -not $env:CLIP_CLAUDE_EXE) { return (Out-ClipError 409 'Test mode: a draft runs only with the app''s dry setting (CLIP_CLAUDE_EXE).') }
    $a = @('-Path', $q.Path); if ($force) { $a += '-Force' }
    if ($answers.Trim()) { $a += @('-Answers', ($answers.Trim() -replace '"', "'")) }
    $r = Start-ClipJobChild 'Draft-Post.ps1' $a
    $r.Note = "drafting the post for $($q.Name)$(if ($force) { ' (again)' })$(if ($answers.Trim()) { ' with your answers' })"
    return $r
}
# COPIED FROM Post-Queue.ps1:341-345 (the TikTok window): the autopilot opens Clip Studio's own TikTok window. With -TestHooks the stand-in runs instead.
Register-ClipJob -Page post -Name window -Key { param($Body) 'window' } -Start {
    param($Body)
    $r = Start-ClipJobChild 'TikTok-Autopilot.ps1' @('-Open')
    $r.Note = "opening Clip Studio's TikTok window"
    return $r
}
