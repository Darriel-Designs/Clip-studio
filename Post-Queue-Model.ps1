# The Post queue as the engine knows it: the clips saved as ready to post (Highlights\Posted), the preferences of the Post page
# (postqueue.json), the captions Claude drafted (postdrafts.json), the log of what was posted (posted-log.csv), and the browser
# the autopilot drives. Moved out of the WPF screen Post-Queue.ps1 (its own small functions) and Routes\post.ps1 (which had
# copies of them), so the web page, the autopilot and Draft-Post.ps1 read and write the same files the same way.
# Load after Common.ps1 and Stages.ps1 for the queue and the rule (Get-PostedFolder, Get-PostedGate, Set-PostedAnyway).
# TikTok-Autopilot.ps1 loads it after Platform.ps1 only: what it calls here (the files, the sound preferences, Mark posted, the
# browser) needs nothing else. No window, no Windows-only call outside a Test-ClipIsWindows guard, nothing leaves the PC.
# ASCII-only source.
#
# The files, each with its own seam (a test, or a second copy of the app, points it elsewhere):
#   postqueue.json   CLIP_POSTQUEUE_FILE    the preferences
#   postdrafts.json  CLIP_POSTDRAFTS_FILE   the drafts, keyed by the clip's file name
#   posted-log.csv   CLIP_POSTEDLOG_FILE    one line per clip posted
# Unset, each is the file beside the app, exactly where the app always kept it.

$script:PostAppRoot = $PSScriptRoot
$script:PostUploadUrl = 'https://www.tiktok.com/tiktokstudio/upload'

function Write-PostSilent($e) { if (Get-Command Add-SilentError -ErrorAction SilentlyContinue) { Add-SilentError $e } }

# One of the three files by its leaf name: the seam's file when it is set, else the one beside the app.
function Get-PostFile([ValidateSet('postqueue.json', 'postdrafts.json', 'posted-log.csv')][string]$Leaf) {
    $seam = $(switch ($Leaf) { 'postqueue.json' { [string]$env:CLIP_POSTQUEUE_FILE } 'postdrafts.json' { [string]$env:CLIP_POSTDRAFTS_FILE } 'posted-log.csv' { [string]$env:CLIP_POSTEDLOG_FILE } })
    if ($seam) { return $seam }
    return (Join-Path $script:PostAppRoot $Leaf)
}

# Runs a script block while holding a lock every process of the app shares (two drafts finishing at once, the page and the
# autopilot moving a clip): Platform.ps1's Use-ClipFileLock once it is there; until then the named mutex the app always used.
# As before, a lock not had within the time still runs the block (a lost turn must not lose a draft).
function Invoke-PostLocked([string]$Name, [scriptblock]$Script, [int]$TimeoutMs = 30000) {
    if (Get-Command Use-ClipFileLock -ErrorAction SilentlyContinue) { return (Use-ClipFileLock -Name $Name -TimeoutMs $TimeoutMs -Script $Script) }
    $m = New-Object Threading.Mutex($false, $Name); $got = $false
    try {
        try { $got = $m.WaitOne($TimeoutMs) } catch [Threading.AbandonedMutexException] { $got = $true }
        return (& $Script)
    } finally { if ($got) { try { $m.ReleaseMutex() } catch { Write-PostSilent $_ } }; $m.Dispose() }
}

# ---------- the preferences (Post-Queue.ps1:25-26 read, 254-257 Save-Prefs) ----------
function Get-PostPrefs {
    $tag = ''; if (Get-Command Get-ContentTag -ErrorAction SilentlyContinue) { $tag = Get-ContentTag }
    $prefs = [pscustomobject][ordered]@{ always = $tag; autoOpen = $true; sound = $true; soundDb = -40; autoPost = $false }
    $f = Get-PostFile 'postqueue.json'
    if (Test-Path -LiteralPath $f) {
        try {
            $p = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($p.always -ne $null) { $prefs.always = [string]$p.always }; if ($p.autoOpen -ne $null) { $prefs.autoOpen = [bool]$p.autoOpen }; if ($p.sound -ne $null) { $prefs.sound = [bool]$p.sound }
            if ($p.autoPost -ne $null) { $prefs.autoPost = [bool]$p.autoPost }; if ($p.soundDb -ne $null) { $prefs.soundDb = [int]$p.soundDb }
        } catch { Write-PostSilent $_ }
    }
    return $prefs
}
# The fields $Body names (always, autoOpen, sound, autoPost) replace the saved ones; the rest, soundDb among them, are kept.
# Returns the list of what changed, in words ("always '#a' -> '#b'"); the file is written only when something did.
function Save-PostPrefs($Body) {
    return (Invoke-PostLocked 'ClipStudioPostPrefs' {
        $prefs = Get-PostPrefs; $changed = @()
        foreach ($k in 'always', 'autoOpen', 'sound', 'autoPost') {
            if ($null -eq $Body.PSObject.Properties[$k]) { continue }
            $v = $(if ($k -eq 'always') { ([string]$Body.$k).Trim() } else { [bool]$Body.$k })
            if ("$($prefs.$k)" -cne "$v") { $changed += "$k '$($prefs.$k)' -> '$v'"; $prefs.$k = $v }
        }
        if ($changed.Count) { [IO.File]::WriteAllText((Get-PostFile 'postqueue.json'), ($prefs | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))) }
        return $changed
    } 10000)
}

# ---------- the queue (Post-Queue.ps1:145-154 Get-Title, Get-Queue) ----------
# The saved clips, oldest first, each with the rule's answer. A gate that cannot be read fails closed.
function Get-PostTitle([string]$base) { return ($base -replace '\s*\([^)]*\)\s*$', '').Trim() }
function Get-PostQueue {
    $postedDir = Get-PostedFolder
    if (-not (Test-Path -LiteralPath $postedDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $postedDir -File -Filter *.mp4 | Sort-Object LastWriteTime | ForEach-Object {
        $layout = if ($_.BaseName -match '\(([^)]*)\)\s*$') { $Matches[1] } else { '' }
        $gate = $null; try { $gate = Get-PostedGate $_.FullName } catch { Write-PostSilent $_ }
        if (-not $gate) { $gate = [pscustomobject]@{ Ok = $false; Kind = 'not checked'; Why = 'Its check could not be read.'; Line = 'Not checked'; Anyway = $false } }
        [pscustomobject]@{ Path = $_.FullName; Name = $_.Name; Title = Get-PostTitle $_.BaseName; Layout = $layout; Saved = $_.LastWriteTime; Gate = $gate; File = $_ }
    })
}
# One clip of the queue named by its file name: a plain name (no folder part) that Get-PostQueue lists, or $null. Never a path made up by the asker.
function Find-PostClip([string]$Name) {
    if (-not $Name -or $Name.Length -gt 260 -or $Name.IndexOfAny([char[]]@('/', '\', ':', [char]0)) -ge 0 -or $Name -eq '.' -or $Name -eq '..') { return $null }
    $cmp = $(if (Test-ClipIsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal })
    foreach ($q in (Get-PostQueue)) { if ([string]::Equals($q.Name, $Name, $cmp)) { return $q } }
    return $null
}
# The rule, asked again at the moment of posting (Post-Queue.ps1:199-207 Test-PostGate): '' when the clip may go on, else the sentence to say.
function Get-PostRefusal($q) {
    $g = $null; try { $g = Get-PostedGate $q.Path } catch { Write-PostSilent $_ }
    if ($g -and $g.Ok) { return '' }
    return "Not posted. $(if ($g) { [string]$g.Line } else { 'Not checked' }). Post it anyway is under More."
}
# Post it anyway (Post-Queue.ps1:307-313): your yes for this one clip, written in its history. @{ Ok; Said }.
function Set-PostAnyway($q) {
    $g = Set-PostedAnyway $q.Path
    $ok = [bool]($g -and $g.Ok)
    return @{ Ok = $ok; Said = $(if ($ok) { 'Recorded as your call. Nothing is posted yet.' } else { 'Your yes could not be recorded, so the clip is still refused.' }) }
}

# ---------- the drafts (Post-Queue.ps1:164 Get-Draft, 176-193 Format-Sec and Show-Draft) ----------
function Read-PostDrafts { $f = Get-PostFile 'postdrafts.json'; if (Test-Path -LiteralPath $f) { try { $o = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson; if ($o) { return $o } } catch { Write-PostSilent $_ } }; return [pscustomobject]@{} }
function Get-PostDraft([string]$name) { return (Read-PostDrafts).$name }
# One draft written into postdrafts.json under the clip's file name, every other draft kept. Several drafts can finish close together: they take turns.
function Save-PostDraft([string]$Key, $Value) {
    Invoke-PostLocked 'StreamClipPostDrafts' {
        $all = Read-PostDrafts; $all | Add-Member -NotePropertyName $Key -NotePropertyValue $Value -Force
        [IO.File]::WriteAllText((Get-PostFile 'postdrafts.json'), ($all | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
    } 30000 | Out-Null
}
# What the caption tab shows for one clip. Ready: a caption is there. Ask: Claude's questions stand (asked, not answered, not being
# redrafted). Note: "Caption ready." or the writing line. Why: what the Why? fold holds.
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
# The arguments Draft-Post.ps1 takes for one clip (Post-Queue.ps1:166-174 Start-Draft): no caption is drafted for a clip the rule
# refuses until you overrule it (-Force); answers go with -Answers. @{ Refused = '<sentence>' } or @{ Args; Note }.
function Get-PostDraftPlan($q, [bool]$Force, [string]$Answers) {
    if ($q.Gate -and -not $q.Gate.Ok -and -not $Force) { return @{ Refused = 'No caption is drafted for a clip the rule refuses.' } }
    $a = @('-Path', $q.Path); if ($Force) { $a += '-Force' }
    $ans = ([string]$Answers).Trim(); if ($ans) { $a += @('-Answers', ($ans -replace '"', "'")) }
    return @{ Args = $a; Note = "drafting the post for $($q.Name)$(if ($Force) { ' (again)' })$(if ($ans) { ' with your answers' })" }
}
# The clip to pre-draft next (Post-Queue.ps1:396-399): the oldest that the rule lets go on, has no caption yet, and is not being drafted
# (a draft that says "drafting" for six minutes or more is taken as stopped). $null when every clip that may go has a caption.
function Get-PostPredraftNext($Queue) {
    foreach ($q in @($Queue)) {
        if (-not ($q.Gate -and $q.Gate.Ok)) { continue }
        $d = Get-PostDraft $q.Name
        if ($d -and $d.caption) { continue }
        if ($d -and $d.status -eq 'drafting') {
            $at = [datetime]::MinValue
            if ([datetime]::TryParse([string]$d.started, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$at) -and ((Get-Date) - $at).TotalMinutes -lt 6) { continue }
        }
        return $q
    }
    return $null
}

# ---------- the caption and the summary (Post-Queue.ps1:155-161 Get-CaptionText, 268 and 275-279) ----------
# The caption, with every always-include hashtag it is missing added at the end.
function Get-PostCaptionText([string]$Caption, [string]$Tags) {
    $cap = ([string]$Caption).Trim()
    $missing = @([regex]::Matches([string]$Tags, '#\w+') | ForEach-Object { $_.Value } | Where-Object { $cap -notmatch ('(?i)' + [regex]::Escape($_) + '(?!\w)') })
    if ($missing) { $cap = ($cap + ' ' + ($missing -join ' ')).Trim() }
    return $cap
}
function Get-PostSummary($queue) {
    $posted = @(Get-ChildItem -LiteralPath (Join-Path (Get-PostedFolder) 'TikTok') -File -Filter *.mp4 -ErrorAction SilentlyContinue).Count
    $titles = @($queue | ForEach-Object Title | Sort-Object -Unique).Count
    $refused = @($queue | Where-Object { -not $_.Gate.Ok }).Count
    $n = @($queue).Count
    return [ordered]@{
        Waiting = $n; Refused = $refused; Titles = $titles; Posted = $posted
        Text = $(if ($n) { "$n waiting$(if ($refused) { ", $refused cannot be posted" }). $posted posted so far." } else { "Nothing waiting. $posted posted so far." })
        Tip = $(if ($n) { "$n videos waiting ($titles different clips), oldest first. A clip that was not checked, or failed its check, cannot be posted." } else { '' })
    }
}

# ---------- Mark posted (Post-Queue.ps1:351-366, and the autopilot's -MarkPosted) ----------
# The clip goes into the TikTok folder beside it (a second file of the same name gets the time added) and one line, with the caption,
# into posted-log.csv. @{ Ok; Dest; Said }.
function Move-PostToPosted([string]$Path, [string]$Caption) {
    return (Invoke-PostLocked 'ClipStudioPostedLog' {
        $doneDir = Join-Path (Split-Path -Parent $Path) 'TikTok'
        New-Item -ItemType Directory -Force $doneDir | Out-Null
        $name = [IO.Path]::GetFileName($Path); $dest = Join-Path $doneDir $name
        if (Test-Path -LiteralPath $dest) { $dest = Join-Path $doneDir ("{0} {1}{2}" -f [IO.Path]::GetFileNameWithoutExtension($name), (Get-Date -Format 'yyyyMMdd-HHmmss'), [IO.Path]::GetExtension($name)) }
        try { Move-Item -LiteralPath $Path -Destination $dest -ErrorAction Stop } catch { return @{ Ok = $false; Dest = ''; Said = "Couldn't move the file: $($_.Exception.Message)" } }
        $u8 = New-Object Text.UTF8Encoding($false); $hist = Get-PostFile 'posted-log.csv'
        $line = '"{0}","{1}","{2}"' -f (Get-Date -Format 's'), ([IO.Path]::GetFileName($dest) -replace '"', "'"), ([string]$Caption -replace '"', "'" -replace '\r?\n', ' ')
        if (-not (Test-Path -LiteralPath $hist)) { [IO.File]::WriteAllText($hist, "posted,file,caption`r`n", $u8) }
        [IO.File]::AppendAllText($hist, "$line`r`n", $u8)
        return @{ Ok = $true; Dest = $dest; Said = 'Marked posted.' }
    } 10000)
}

# ---------- the autopilot's job files (Post-Queue.ps1:217-232 and 243) ----------
# The caption goes to the autopilot in a job file (no quoting of emoji on a command line); its answer comes back in a result file
# beside it: <temp>\clip-post-<id>.json and .job. @{ JobFile; ResultFile }.
function New-PostJobFile([string]$Path, [string]$Caption) {
    $res = Join-Path (Get-ClipTempDir) ('clip-post-' + [Guid]::NewGuid().ToString('N') + '.json')
    $job = $res -replace '\.json$', '.job'
    [IO.File]::WriteAllText($job, (@{ path = $Path; caption = $Caption } | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    return @{ JobFile = $job; ResultFile = $res }
}
# After a post: the job file goes (the result file too when -ResultFile is given), and any clip-post-* pair older than -OlderThanHours
# left by an earlier post (the web page reads a result after its job ended, so a server removes it on a later post). Returns how many went.
function Remove-PostJobFiles([string]$JobFile = '', [string]$ResultFile = '', [double]$OlderThanHours = 24) {
    $n = 0
    foreach ($f in @($JobFile, $ResultFile)) { if ($f -and [IO.File]::Exists($f)) { try { [IO.File]::Delete($f); $n++ } catch { Write-PostSilent $_ } } }
    if ($OlderThanHours -gt 0) {
        $cut = (Get-Date).AddHours(-$OlderThanHours)
        foreach ($f in @(Get-ChildItem -LiteralPath (Get-ClipTempDir) -File -Filter 'clip-post-*' -ErrorAction SilentlyContinue)) {
            if ($f.Name -match '^clip-post-[0-9a-f]{32}\.(json|job)$' -and $f.LastWriteTime -lt $cut) { try { $f.Delete(); $n++ } catch { Write-PostSilent $_ } }
        }
    }
    return $n
}

# ---------- the browser the autopilot drives (TikTok-Autopilot.ps1) ----------
# Which browser "Post for me" drives, the profile it keeps signed in to TikTok, and whether this machine can do it at all:
# @{ Exe; Profile; Can; Said }. The autopilot needs a browser with the DevTools protocol and a profile of its own that stays signed in:
# Microsoft Edge or Google Chrome. Safari has neither a lasting profile for automation (safaridriver starts clean every time) nor a way
# for a script to put a file in the upload box, and a Mac has no Chromium browser until one is installed, so on a Mac without Chrome
# or Edge Post for me is withdrawn, said in plain words; Post (by hand) still works everywhere.
#   CLIP_BROWSER_EXE      that browser (and no other) when set; a path that is not there means none
#   CLIP_BROWSER_PROFILE  the profile folder (a test's own); unset: Local data\ClipStudio\EdgeProfile on Windows, exactly as always;
#                         ~/Library/Application Support/ClipStudio/BrowserProfile on a Mac
function Get-PostBrowser {
    $exe = $null; $named = [string]$env:CLIP_BROWSER_EXE
    if ($named) { if ([IO.File]::Exists($named)) { $exe = $named } }
    elseif (Get-Command Get-ClipBrowserExe -ErrorAction SilentlyContinue) { $exe = Get-ClipBrowserExe }
    elseif (Test-ClipIsWindows) {
        # until Platform.ps1 has Get-ClipBrowserExe (piece P1): the two places the app always looked for Edge
        foreach ($pf in @([Environment]::GetEnvironmentVariable('ProgramFiles(x86)'), [Environment]::GetEnvironmentVariable('ProgramFiles'))) {
            if (-not $pf) { continue }
            $p = Join-Path (Join-Path (Join-Path (Join-Path $pf 'Microsoft') 'Edge') 'Application') (Get-ClipToolName 'msedge')
            if ([IO.File]::Exists($p)) { $exe = $p; break }
        }
    }
    $prof = [string]$env:CLIP_BROWSER_PROFILE
    if (-not $prof) { $prof = Join-Path (Join-Path (Get-ClipDataDir 'Local') 'ClipStudio') $(if (Test-ClipIsWindows) { 'EdgeProfile' } else { 'BrowserProfile' }) }
    $said = ''
    if (-not $exe) {
        $said = $(if ($named) { "Not available on this machine: Post for me. The browser CLIP_BROWSER_EXE names is not there ($named)." }
            elseif (Test-ClipIsWindows) { 'Not available on this machine: Post for me. It drives Microsoft Edge, which was not found here.' }
            else { 'Not available on this machine: Post for me. It drives Google Chrome or Microsoft Edge with its own TikTok sign-in, and neither is installed here; Safari cannot be driven that way.' })
        $said += ' Post still copies the caption and opens TikTok for you to finish.'
    }
    return @{ Exe = $exe; Profile = $prof; Can = [bool]$exe; Said = $said }
}
# The command line the browser is started with: the DevTools port on this machine only, the profile, one window on the page.
function Get-PostBrowserArgs([int]$Port, [string]$ProfileDir, [string]$Url) {
    return @("--remote-debugging-port=$Port", "--remote-allow-origins=http://127.0.0.1:$Port", "--user-data-dir=`"$ProfileDir`"", '--no-first-run', '--no-default-browser-check', '--window-size=1500,1000', '--new-window', $Url)
}
# Starts that browser on the page (a window of its own, which the person signs in to TikTok in once) and returns the process.
# Through ProcessStartInfo, the same on Windows and a Mac (no shell in between, no window style); the arguments are exactly
# the ones the app always passed.
function Start-PostBrowser([int]$Port, [string]$Url) {
    $b = Get-PostBrowser
    if (-not $b.Can) { throw $b.Said }
    New-Item -ItemType Directory -Force $b.Profile | Out-Null
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $b.Exe; $psi.UseShellExecute = $false; $psi.Arguments = ((Get-PostBrowserArgs $Port $b.Profile $Url) -join ' ')
    return [Diagnostics.Process]::Start($psi)
}

# What the Post page can offer on this machine: @{ PostForMe; PostForMeSaid }. A control whose answer is false is withdrawn (with the sentence), never faked.
function Get-PostCapability {
    $b = Get-PostBrowser
    return [ordered]@{ PostForMe = [bool]$b.Can; PostForMeSaid = [string]$b.Said }
}
