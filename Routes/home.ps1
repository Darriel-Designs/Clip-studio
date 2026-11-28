# Routes for the Recordings page (Web\pages\home; the menu's "Recordings", today the Home page of Clip-Home.ps1). Every word and number the page shows is read here from the
# engine (Common.ps1: Get-RecordingFolder, Get-RecordingClipsFolder, Get-PostedClips, Get-CamSettings, Get-ContentKind, Get-ContentTopic, Get-AiSeats, Get-HouseRules,
# Get-AppIdeas, Get-ClaudeCliStatus, Get-ClaudeSignInHowTo, Initialize-Feedback, Save-TextSafe) or from what Clip-Home.ps1 itself computes, copied here where it lives only in
# that window's file (each copy is marked "COPIED FROM Clip-Home.ps1:<lines>"). ASCII-only source.
#   GET  /api/home                 the recordings (the list's rows), the counts line, the After stream settings, the Getting better line, the AI seats line, Activity, the
#                                  running jobs of this page, and what this machine can do (camera recording and Streamlabs are Windows-only)
#   GET  /api/home/rec?name=       one recording: the middle column (its found clips: time in the recording and headline or song; the split line; what can be done)
#   GET  /api/home/thumb?name=     the recording's small picture (tools\recthumbs\<name>.jpg), only for a recording the list has
#   GET  /api/home/ai              Your AI: the key saved or not (never the key), the Claude tool's sign-in, the status sentence (asks the Claude tool: up to 30 s)
#   GET  /api/home/doc?which=      rules | ideas | setup: the text of My rules, App ideas (Claude's review when there is one) or the last setup check
#   POST /api/home/after           { key, value }  one After stream setting into settings.json (autoHighlights, contentKind, topic, camRecord, splitAfterStream)
#   POST /api/home/delete          { name }  refused while it is in use or worked on; moving it to the Recycle Bin is not available yet (an engine function)
#   POST /api/home/doc-save        { which: rules | ideas, text }  the in-page editor for what today opens in Notepad
#   POST /api/home/key-save        { key }  the Claude API key into the user's environment, as today (Windows only); never sent back
#   POST /api/home/key-test        { key }  asks Anthropic whether the key (typed, or the saved one) works
#   POST /api/home/key-remove      {}  takes the saved key out of the user's environment (Windows only)
#   POST /api/home/connect         {}  "Connect with my Claude login": not available from a page yet; answers how to sign in (Get-ClaudeSignInHowTo)
#   Long jobs (Register-ClipJob: start with POST, watch with GET /api/jobs/status, stop with POST /api/jobs/cancel):
#   POST /api/home/process         { name, what: process | find | split }  After-Stream.ps1 -Path <recording> -Do <highlights|split|highlights,split>; one per recording
#   POST /api/home/cam-setup       {}  Cam-Setup.ps1 -ResultFile (Windows only: it talks to Streamlabs)
#   POST /api/home/review          {}  Review-App.ps1 -ResultFile (Claude's review of the app; minutes)
#   POST /api/home/setup           {}  Check-Setup.ps1 -ResultFile
#   POST /api/home/feedback        { text }  Send-Feedback.ps1 -TextFile -ResultFile
#   POST /api/home/update          { apply }  Update-App.ps1 [-Apply] -ResultFile
#   POST /api/home/gallery         {}  New-Gallery.ps1 -Open
# TEST SEAMS (only with -TestHooks): CLIPSTUDIO_WEB_HOME_STANDIN names a script under the app folder that every job above runs INSTEAD of the app's own script, with the same
# arguments plus -StandInScript <the app's script> -StandInOut <its result file> (Tests\Web-Home-Job.ps1 writes them back and touches nothing); CLIPSTUDIO_WEB_FEEDBACK_DIR
# points the engine's Feedback folder (rules, ideas, the review, the setup check) at a test copy. Neither is read without -TestHooks.

$script:HomeRecPattern = '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$'
if ($ClipShared.TestHooks -and $env:CLIPSTUDIO_WEB_FEEDBACK_DIR) { $script:FeedbackDir = [string]$env:CLIPSTUDIO_WEB_FEEDBACK_DIR; $script:RulesFile = Join-Path $script:FeedbackDir 'house-rules.txt'; $script:IdeasFile = Join-Path $script:FeedbackDir 'app-ideas.txt' }

# ---------- the recordings ----------
# COPIED FROM Clip-Home.ps1:339-345 (Get-Recordings): the recordings, newest first, with how many clips were found in each and how many parts it was split into.
function Get-HomeRecordings {
    $folder = Get-RecordingFolder
    return @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $script:HomeRecPattern } | Sort-Object Name -Descending | ForEach-Object {
        $hl = @(Get-ChildItem -LiteralPath (Get-RecordingClipsFolder $_.FullName) -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue).Count
        $parts = @(Get-ChildItem -LiteralPath (Join-Path $folder "$($_.BaseName) clips") -File -Filter '*.mp4' -ErrorAction SilentlyContinue).Count
        [pscustomobject]@{ File = $_; Highlights = $hl; Parts = $parts }
    })
}
# A recording named by its file name, only when the list has it (never a path the browser made up).
function Find-HomeRecording([string]$Name) {
    if (-not $Name -or $Name -notmatch $script:HomeRecPattern) { return $null }
    foreach ($r in @(Get-HomeRecordings)) { if ([string]::Equals($r.File.Name, $Name, $script:PathCmp)) { return $r } }
    return $null
}
# COPIED FROM Clip-Home.ps1:363 (Get-RecWhen): a recording as the row shows it, its date and time in words, never its file name.
function Get-HomeRecWhen($file) { try { return [DateTime]::ParseExact($file.BaseName, 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture).ToString('ddd d MMM, h:mm tt') } catch { Add-SilentError $_; return 'that day' } }
# COPIED FROM Clip-Home.ps1:366 (New-RecItem): the size as the row shows it.
function Get-HomeRecSize($file) { if ($file.Length -ge 1e9) { return ('{0:N1} GB' -f ($file.Length / 1e9)) } else { return ('{0:N0} MB' -f ($file.Length / 1e6)) } }
# COPIED FROM Clip-Home.ps1:348 (Get-RecThumb): the small picture of a recording, made once and kept in tools\recthumbs.
function Get-HomeThumbPath($file) { return (Join-Path (Join-Path $script:ToolsDir 'recthumbs') ($file.BaseName + '.jpg')) }
# The running job of this page that works on a recording (Clip-Home.ps1 Test-RecordingWorking asks a named lock After-Stream.ps1 holds; that lock is Windows-only, so only
# the jobs this server started are known here: see the builder's guide, section 11).
function Get-HomeRunningJob([string]$Name) {
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -eq 'home.process' -and $j.Key -eq $Name) { Update-ClipJobState $j; if ($j.State -eq 'running') { return $j } } }
    return $null
}
function ConvertTo-HomeRow($r) {
    $f = $r.File
    $chips = @()
    $chips += $(if ($r.Highlights) { [ordered]@{ Text = "$($r.Highlights) clips"; Kind = 'on' } } else { [ordered]@{ Text = 'no clips yet'; Kind = '' } })      # COPIED FROM Clip-Home.ps1:368-369
    if ($r.Parts) { $chips += [ordered]@{ Text = "$($r.Parts) parts"; Kind = '' } } elseif ($f.Length -gt 1e9) { $chips += [ordered]@{ Text = 'not split'; Kind = '' } }
    $job = Get-HomeRunningJob $f.Name
    return [ordered]@{
        Name = $f.Name; Base = $f.BaseName; When = (Get-HomeRecWhen $f); Size = (Get-HomeRecSize $f); Bytes = [long]$f.Length
        Highlights = [int]$r.Highlights; Parts = [int]$r.Parts; Chips = @($chips); HasThumb = [bool](Test-Path -LiteralPath (Get-HomeThumbPath $f))
        Splittable = [bool]($f.Length -gt 1e9 -and $r.Parts -eq 0); JobId = $(if ($job) { $job.Id } else { $null })
    }
}

# ---------- one recording: the middle column ----------
# The song a clip's record names (clips.json: the moment's song, else the entry's song), or ''.
function Get-HomeSongOf($row) {
    foreach ($s in @($(if ($row.PSObject.Properties['moment'] -and $row.moment -and $row.moment.PSObject.Properties['song']) { $row.moment.song }), $(if ($row.PSObject.Properties['song']) { $row.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
# COPIED FROM Clip-Home.ps1:395-413 (Get-RecTitlesText), changed by the audit's ruling 7: each found clip by its time in the recording and its headline, or its song when no
# headline is written, never "1 No title yet" (and no rank number in front: ruling 19). At most six, then "and N more", in the finder's own order (its rank).
function Get-HomeFoundList($file) {
    $dir = Get-RecordingClipsFolder $file.FullName; $f = Join-Path $dir 'clips.json'
    $out = [ordered]@{ Clips = @(); More = 0; Unreadable = $false; NoRecord = $false }
    if (-not (Test-Path -LiteralPath $f)) { $out.NoRecord = $true; return $out }
    $rows = @(); try { $rows = @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_; $out.Unreadable = $true; return $out }
    $found = @(); $k = 0
    foreach ($row in $rows) {
        if (-not $row -or -not $row.PSObject.Properties['clip'] -or -not $row.clip -or -not (Test-Path -LiteralPath (Join-Path $dir ([string]$row.clip + '.mp4')))) { continue }
        $k++; $rank = $k; if ([string]$row.clip -match 'highlight 0?(\d+) at') { $rank = [int]$Matches[1] }
        $at = ''; if ([string]$row.clip -match ' at (\d+)-(\d{2})-(\d{2})$') { $h = [int]$Matches[1]; $at = $(if ($h) { "${h}:$($Matches[2]):$($Matches[3])" } else { "$([int]$Matches[2]):$($Matches[3])" }) }
        $title = $(if ($row.PSObject.Properties['title']) { ([string]$row.title).Trim() } else { '' })
        $found += [pscustomobject]@{ Rank = $rank; At = $at; Title = $title; Song = (Get-HomeSongOf $row) }
    }
    $out.Clips = @($found | Sort-Object Rank | Select-Object -First 6 | ForEach-Object { [ordered]@{ At = $_.At; Title = $_.Title; Song = $_.Song } })
    if ($found.Count -gt 6) { $out.More = $found.Count - 6 }
    return $out
}
function Get-HomeRecDetail($r) {
    $f = $r.File; $list = Get-HomeFoundList $f
    return [ordered]@{
        Name = $f.Name; When = (Get-HomeRecWhen $f); Highlights = [int]$r.Highlights; Parts = [int]$r.Parts
        # COPIED FROM Clip-Home.ps1:432-437 (Update-Buttons)
        CountText = $(if ($r.Highlights) { "$($r.Highlights) clip$(if ($r.Highlights -ne 1) { 's' }) found" } else { 'No clips found yet' })
        SplitText = $(if ($r.Parts) { "Split into $($r.Parts) parts" } elseif ($f.Length -gt 1e9) { 'Not split yet' } else { 'Under 1 GB: no need to split' })
        Splittable = [bool]($f.Length -gt 1e9 -and $r.Parts -eq 0)
        Clips = @($list.Clips); More = [int]$list.More; Unreadable = [bool]$list.Unreadable; NoRecord = [bool]$list.NoRecord
        JobId = $(if ($j = Get-HomeRunningJob $f.Name) { $j.Id } else { $null })
    }
}

# ---------- Activity ----------
# COPIED FROM Clip-Home.ps1:454-509 (ConvertTo-ActivityLine): one log line as a sentence in his words, or $null for a line that is not shown. Two changes: this server's own lines
# ([web]) are treated as the window's own ([home]) are, so only the start of a job on a recording is said ("Finding clips started"), with today's words.
function ConvertTo-HomeActivityLine([string]$line) {
    if ($line -notmatch '^\d{4}-\d{2}-\d{2} (\d{2}):(\d{2}):\d{2}\s+(?:\[([a-z ]+)\]\s*)?(.*)$') { return $null }
    $hr = [int]$Matches[1]; $min = [string]$Matches[2]; $tag = [string]$Matches[3]; $msg = ([string]$Matches[4]).Trim()
    $when = '{0}:{1} {2}' -f $(if ($hr % 12) { $hr % 12 } else { 12 }), $min, $(if ($hr -ge 12) { 'pm' } else { 'am' })
    $layout = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; blur = 'Whole picture'; crop = 'Full screen' }
    $of = 'A clip'; if ($msg -match 'highlight 0?(\d+) at') { $of = "Clip $($Matches[1])" }
    $say = $null; $known = $true
    if ($tag -eq 'web') {
        if ($msg -match '^home\.process : started job home\.process \(([a-z,]+) for ') { $d = [string]$Matches[1]; $say = $(if ($d -eq 'split') { 'Splitting the recording into parts' } elseif ($d -match 'split') { 'Finding clips and splitting the recording' } else { 'Finding clips' }) + ' started' }
        if ($say) { return "$when  $say" }; return $null
    }
    if ($msg -match ' -> .*?highlight 0?\d+ at [\d-]+ (\w+) \d+x\d+( v\d+)?\.mp4') {
        $lay = [string]$Matches[1]; $again = [bool]$Matches[2]
        $say = "$of made$(if ($again) { ' again' }) ($(if ($layout.ContainsKey($lay)) { $layout[$lay] } else { $lay }))"
    }
    elseif ($msg -match 'sound levelled') { $say = "${of}: sound levelled" }
    elseif ($msg -match 'sound was already at the level') { $say = "${of}: sound was already right" }
    elseif ($msg -match 'CHECK: passed all') { $say = "$of passed its checks" }
    elseif ($msg -match 'CHECK: NEEDS A LOOK') { $say = "$of needs a look" }
    elseif ($msg -match 'made again on his word, as version (\d+)') { $say = "$of made again (version $($Matches[1]))" }
    elseif ($msg -match 'This clip has no record yet') { $say = "$of was not made: it has no record yet" }
    elseif ($msg -match 'is approved, so it is not made again') { $say = "$of is approved, so it was not made again" }
    elseif ($msg -match 'FAILED finding highlights in .*?\.(mp4|mkv|mov): (.*)$') { $why = ([string]$Matches[2] -replace 'highlights?', 'clip' -replace 'moments?', 'clip').TrimEnd('.'); $say = "Finding clips failed: $why." }
    elseif ($msg -match ': highlights done$') { $say = 'Finished finding clips' }
    elseif ($msg -match 'cut (\d+) highlight clips') { $k = [int]$Matches[1]; $say = "$k clip$(if ($k -ne 1) { 's' }) cut from the recording" }
    elseif ($msg -match 'understood first: (\d+) song') { $k = [int]$Matches[1]; $say = "Listened to the whole recording first: $k song$(if ($k -ne 1) { 's' }) found" }
    elseif ($msg -match 'NOT understood first') { $say = 'Picking clips by how loud the recording is' }
    elseif ($msg -match '(\d+) moment\(s\) to make into clips.*?(\d+) candidate\(s\) held back') { $k = [int]$Matches[1]; $h = [int]$Matches[2]; $say = "$k clip$(if ($k -ne 1) { 's' }) picked$(if ($h) { ", $h held back" })" }
    elseif ($msg -match 'the clips found and made before were kept') { $say = 'Clips from before were kept, set aside' }
    elseif ($msg -match 'the run waits after Story.*?(\d+) moment\(s\) picked') { $k = [int]$Matches[1]; $say = "Waiting for you: $k clip$(if ($k -ne 1) { 's' }) picked, nothing cut yet" }
    elseif ($msg -match 'carrying on from Story: (\d+) moment') { $k = [int]$Matches[1]; $say = "Carrying on: $k clip$(if ($k -ne 1) { 's' }) to cut" }
    elseif ($msg -match 'HELD BACK at (\d+:\d+)') { $say = "A possible clip at $($Matches[1]) was held back" }
    elseif ($msg -match 'moment at (\d+:\d+): held back') { $say = "A possible clip at $($Matches[1]) was held back" }
    elseif ($msg -match 'keeping the moment at (\d+:\d+) that was held back') { $say = "A possible clip at $($Matches[1]) was kept, as you asked" }
    elseif ($msg -match 'judged by Claude') { $say = 'Claude picked the clips' }
    elseif ($tag -eq 'understand' -and $msg -match 'understood in \d+s') { $say = 'Understood the recording' }
    elseif ($tag -eq 'seats' -and $msg -match 'sent back to the (\w+) by you, with the note "([^"]*)"') { $say = "$of sent back to the $(([string]$Matches[1]).ToLower()): $($Matches[2])" }
    elseif ($tag -eq 'seats' -and $msg -match 'handed on by you from the (\w+) to the (\w+)') { $say = 'Handed on to the next step by you' }
    elseif ($msg -match '^ops: .*Sent back to the (\w+)') { $say = "$of sent back to the $(([string]$Matches[1]).ToLower()) by the app" }
    elseif ($tag -eq 'story' -and $msg -match 'shot list') { $say = "${of}: planned its shots" }
    elseif ($tag -eq 'resolve' -and $msg -match 'fitted to|brought in under the tabs') { $say = 'DaVinci Resolve brought in' }
    elseif ($tag -eq 'home' -and $msg -match 'started from home \((.*)\)') { $say = $(if ($Matches[1] -eq 'split') { 'Splitting the recording into parts' } elseif ($Matches[1] -match 'split') { 'Finding clips and splitting the recording' } else { 'Finding clips' }) + ' started' }
    elseif ($tag -eq 'stream' -and $msg -match 'finding highlights') { $say = 'Finding clips in the new recording' }
    elseif ($tag -eq 'stream' -and $msg -match ': done - (.*)$') { $say = "Done: $([string]$Matches[1] -replace 'highlights?', 'clips' -replace 'moments?', 'clips')" }
    elseif ($tag -eq 'stream' -and $msg -match ': finished \(') { $say = 'A recording finished' }
    elseif ($msg -match '^Saved last (\d+) minutes') { $say = "Saved the last $($Matches[1]) minutes of the stream" }
    elseif ($msg -match '^Stream finished: working on') { $say = 'A stream finished: working on the recording' }
    elseif ($msg -match '^Finding highlights in') { $say = 'Finding clips in the new recording' }
    elseif ($msg -match 'new clip in Highlights\\Posted') { $say = 'A new clip is ready in the Post tab' }
    elseif ($msg -match 'Words said OVER a song|candidate \d+ at|camera centred|captions transcribed|captions from|headline "|dark footage|zoom\(s\)|section\(s\) cut|WASTED ending|queued vertical conversion|understanding the recording first is switched off|the whole length of \d+ song|^ops: .*not worked by the seats') { $say = $null }
    else { $known = $false }
    if ($known) { if ($say) { return "$when  $say" }; return $null }
    if ($tag -in 'format', 'story', 'understand', 'vertical', 'home', 'brand', 'socials', 'claude') { return $null }
    $t = $msg -replace '\([^)]*\)', '' -replace '^ops:\s*', '' -replace '\bOps\b', 'The app' -replace '[A-Za-z]:\\\S*', '' -replace '\S*\\\S*', '' -replace '\S+\.(mp4|mkv|mov|json|ps1|png|jpg|log|csv|txt)\b', '' -replace '\d{4}-\d{2}-\d{2}( \d{2}-\d{2}-\d{2})?', ''
    $t = $t -replace '\bhighlights\b', 'clips' -replace '\bhighlight\b', 'clip' -replace '\bmoments\b', 'clips' -replace '\bmoment\b', 'clip'
    $t = $t -replace '[-+]?\d+([.:]\d+)*[A-Za-z%]*', '' -replace '\(\s*\)', '' -replace '\s+', ' ' -replace '\s+([:;,.])', '$1' -replace '^[\s:;,.-]+', ''
    if (($t -replace '[^A-Za-z]', '').Length -lt 10) { return $null }
    return "$when  $($t.Trim())"
}
# COPIED FROM Clip-Home.ps1:512-521 (Remove-RepeatedActivity): the same sentence twice in a row is shown once.
function Remove-HomeRepeatedActivity([string[]]$lines) {
    $out = New-Object Collections.Generic.List[string]; $last = $null
    foreach ($l in @($lines)) {
        if ($null -eq $l) { continue }
        $said = ($l -replace '^\d{1,2}:\d{2} [ap]m\s+', '').Trim()
        if ($said -ceq $last) { continue }
        $last = $said; $out.Add($l)
    }
    return @($out)
}
# COPIED FROM Clip-Home.ps1:547-548 (Refresh-Status): the last five things done, from the app's log (the server's own log file, which the tests point elsewhere).
function Get-HomeActivity {
    $lines = @(Get-Content -LiteralPath $ClipShared.LogFile -Tail 60 -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { ConvertTo-HomeActivityLine $_ } | Where-Object { $_ })
    return @(Remove-HomeRepeatedActivity $lines | Select-Object -Last 5)
}

# ---------- After stream, Your AI, Getting better ----------
# COPIED FROM Clip-Home.ps1:553-556, 578 (the After stream tab's first state): the raw keys as the window reads them, with its defaults.
function Get-HomeAfterStream {
    $raw = $null; try { $raw = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json } catch { $raw = $null }
    $cs = Get-CamSettings
    return [ordered]@{
        AutoHighlights = -not ($raw -and $raw.PSObject.Properties['autoHighlights'] -and $raw.autoHighlights -eq $false)
        ContentKind = $(if ($raw -and $raw.contentKind) { [string]$raw.contentKind } else { 'gameplay' })
        Topic = [string](Get-ContentTopic)
        SplitMode = $(if ($raw -and $raw.splitAfterStream) { [string]$raw.splitAfterStream } else { 'ask' })
        CamOn = [bool]$cs.On; CamDevice = [string]$cs.Device
        # COPIED FROM Clip-Home.ps1:561 (Show-Cam)
        CamNote = $(if ($cs.Device) { "Camera: $($cs.Device)" } else { 'Not set up yet: press the button below' })
    }
}
# COPIED FROM Clip-Home.ps1:890 (Show-Seats)
function Get-HomeSeatsText {
    $s = $null; try { $s = Get-AiSeats } catch { Add-SilentError $_ }
    if ($s) { return "Pilot: $($s.pilot.name). Co-pilot: $(if ($s.copilot) { "$($s.copilot.name), $(if ($s.role -eq 'check') { 'checking the pilot' } else { 'as backup' })" } else { 'nobody' })." }
    return 'Pilot: Claude. Co-pilot: nobody.'
}
# COPIED FROM Clip-Home.ps1:917-922 (Show-Learning)
function Get-HomeLearning {
    $rules = 0; $ideas = 0; try { $rules = @(Get-HouseRules).Count; $ideas = @(Get-AppIdeas).Count } catch { Add-SilentError $_ }
    $rev = Join-Path $script:FeedbackDir 'app-review.md'
    $last = $(if (Test-Path -LiteralPath $rev) { 'Last review: ' + (Get-Item -LiteralPath $rev).LastWriteTime.ToString('ddd d MMM, h:mm tt') + '.' } else { 'No review yet.' })
    return [ordered]@{ Rules = $rules; Ideas = $ideas; Text = "$rules rule$(if ($rules -ne 1) { 's' }), $ideas idea$(if ($ideas -ne 1) { 's' }). $last" }
}
# COPIED FROM Clip-Home.ps1:47 (Test-KeySaved): a key in the user's (or the machine's) environment. These scopes exist only on Windows; elsewhere this is false.
function Test-HomeKeySaved { return [bool]([Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User') -or [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine')) }
# COPIED FROM Clip-Home.ps1:584-598 (Show-KeyStatus): the status sentence, the Connect button's words and whether the key box is put away.
function Get-HomeAi {
    $cli = [pscustomobject]@{ Installed = $false; LoggedIn = $false; Method = 'none' }
    try { $cli = Get-ClaudeCliStatus } catch { Add-SilentError $_ }
    $saved = Test-HomeKeySaved
    $t = $(if ($saved) { 'Using your API key. Claude picks are on.' } elseif ($cli.LoggedIn) { 'Connected with your Claude login.' } elseif (-not $cli.Installed) { 'Claude is not installed here. Use an API key.' } else { 'Not connected. Clips are picked by loudness and speech.' })
    return [ordered]@{
        KeySaved = $saved; Installed = [bool]$cli.Installed; LoggedIn = [bool]$cli.LoggedIn; Method = [string]$cli.Method; Status = $t
        ConnectText = $(if ($cli.LoggedIn) { 'Sign in again' } else { 'Connect with my Claude login' })
        KeyTidy = [bool]($cli.LoggedIn -and -not $saved); OpenAiTab = [bool](-not $saved -and -not $cli.LoggedIn)
        KeyStore = [bool]$script:Win; Seats = (Get-HomeSeatsText)
    }
}
# The files the Getting better tab shows (today they open in Notepad): My rules, App ideas (Claude's review when there is one, COPIED FROM Clip-Home.ps1:948) and the last setup check.
function Get-HomeDocFile([string]$Which) {
    switch ($Which) {
        'rules' { return $script:RulesFile }
        'ideas' { $rev = Join-Path $script:FeedbackDir 'app-review.md'; if (Test-Path -LiteralPath $rev) { return $rev }; return $script:IdeasFile }
        'setup' { return (Join-Path $script:FeedbackDir 'setup-check.txt') }
    }
    return $null
}

# ---------- the jobs' scripts ----------
# The app's own script, or (tests only, -TestHooks) the stand-in that writes back what it was given and touches nothing.
function Start-HomeChild([string]$Script, [string[]]$Arguments, [string]$ResultFile) {
    $sub = $(if ($ClipShared.TestHooks) { [string]$env:CLIPSTUDIO_WEB_HOME_STANDIN } else { '' })
    if ($sub) {
        if (-not $ResultFile) { $ResultFile = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-home-standin-' + [Guid]::NewGuid().ToString('N') + '.json') }
        $r = Start-ClipChild $sub (@($Arguments) + @('-StandInScript', $Script, '-StandInOut', $ResultFile))
    } else { $r = Start-ClipChild $Script $Arguments }
    $r.ResultFile = $ResultFile
    return $r
}
function New-HomeResultFile([string]$What) { return (Join-Path ([IO.Path]::GetTempPath()) ("clipstudio-web-$What-" + [Guid]::NewGuid().ToString('N') + '.json')) }
function Get-HomeElapsed($Job) { $s = [int]([DateTime]::UtcNow - $Job.Started).TotalSeconds; if ($s -lt 60) { return "$s s" }; return "$([int][Math]::Floor($s / 60)) min $($s % 60) s" }

# ---------- reading ----------
Register-ClipRoute -Method GET -Page home -Path '/api/home' -Handler {
    param($R)
    $recs = @(Get-HomeRecordings)
    $found = [int](($recs | Measure-Object Highlights -Sum).Sum)
    $posted = @(Get-PostedClips).Count
    $jobs = @(@($ClipShared.Jobs.Values) | Where-Object { $_.Page -eq 'home' } | ForEach-Object { Update-ClipJobState $_; $_ } | Where-Object { $_.State -eq 'running' } | ForEach-Object { [ordered]@{ Id = $_.Id; Kind = $_.Kind; Key = $_.Key } })
    Out-ClipJson ([ordered]@{
        Folder = [string](Get-RecordingFolder); Count = $recs.Count
        Recordings = @($recs | ForEach-Object { ConvertTo-HomeRow $_ })
        Found = $found; Posted = $posted
        Summary = "All recordings: $found found, $posted ready to post."      # COPIED FROM Clip-Home.ps1:392
        After = (Get-HomeAfterStream); Learning = (Get-HomeLearning); Seats = (Get-HomeSeatsText); Activity = @(Get-HomeActivity)
        Jobs = @($jobs)
        # What this machine can do. Recording the camera and setting it up talk to Streamlabs Desktop through a Windows pipe and record a DirectShow device; they exist only
        # on Windows. The engine has no "what can this machine do" function yet: this is the plainest test there is (the path separator).
        Machine = [ordered]@{ Windows = [bool]$script:Win; CamRecording = [bool]$script:Win; KeyStore = [bool]$script:Win }
    })
}
Register-ClipRoute -Method GET -Page home -Path '/api/home/rec' -Handler {
    param($R)
    $r = Find-HomeRecording (Get-ClipQuery $R 'name'); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    Out-ClipJson (Get-HomeRecDetail $r)
}
Register-ClipRoute -Method GET -Page home -Path '/api/home/thumb' -Handler {
    param($R)
    $r = Find-HomeRecording (Get-ClipQuery $R 'name'); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    $p = Get-HomeThumbPath $r.File
    if (-not [IO.File]::Exists($p)) { return (Out-ClipError 404 'No picture of this recording yet.') }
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
            if (-not $script:Win) { return (Out-ClipError 501 'Not available on this computer: camera recording needs Windows and Streamlabs Desktop.') }
            if ($v -isnot [bool]) { return (Out-ClipError 400 'On or off.') }
            if ($v -and -not (Get-CamSettings).Device) { return (Out-ClipError 409 'Set it up first, with the button below') }      # COPIED FROM Clip-Home.ps1:566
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
# Deleting a recording: COPIED FROM Clip-Home.ps1:650-656 (Test-RecordingBusy, its first part: the file opened by nobody else) and this server's own jobs in place of its Windows
# process query. Moving the file to the Recycle Bin (Clip-Home.ps1:672-674) is a Windows-only call that lives only in that window's file: it is not done here, and the answer
# says so plainly. The engine worker is asked for a function that moves a file to the Recycle Bin (Windows) or the Trash (a Mac).
Register-ClipRoute -Method POST -Page home -Path '/api/home/delete' -MaxBody 1024 -Handler {
    param($R)
    $r = Find-HomeRecording ([string]$R.Body.name); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    if (Get-HomeRunningJob $r.File.Name) { return (Out-ClipError 409 'Not deleted. Clip Studio is still working on it.') }
    try { $fs = [IO.File]::Open($r.File.FullName, 'Open', 'ReadWrite', 'None'); $fs.Close() } catch { return (Out-ClipError 409 'Not deleted. It is in use right now.') }
    return (Out-ClipError 501 'Not deleted: moving a recording to the Recycle Bin is not available here yet.')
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
# The API key, as today: kept in the user's environment (Windows), never written to a file, never sent back to the page. COPIED FROM Clip-Home.ps1:624-631 and 639-642.
Register-ClipRoute -Method POST -Page home -Path '/api/home/key-save' -MaxBody 1024 -Handler {
    param($R)
    $k = ([string]$R.Body.key).Trim()
    if (-not $k) { return (Out-ClipError 400 'Paste your key in the box first.') }
    if ($k -notmatch '^sk-ant-[A-Za-z0-9_-]{8,200}$') { return (Out-ClipError 400 'That does not look like a key (sk-ant-).') }
    if (-not $script:Win) { return (Out-ClipError 501 'Not available on this computer yet: the key store is a Windows setting.') }
    [Environment]::SetEnvironmentVariable('ANTHROPIC_API_KEY', $k, 'User'); $env:ANTHROPIC_API_KEY = $k
    Out-ClipDone 'API key saved (the user environment, ANTHROPIC_API_KEY)' @{ Status = 'Saved. Press Test to check it works.' }
}
Register-ClipRoute -Method POST -Page home -Path '/api/home/key-remove' -MaxBody 256 -Handler {
    param($R)
    if (-not $script:Win) { return (Out-ClipError 501 'Not available on this computer yet: the key store is a Windows setting.') }
    if (-not [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User')) { return (Out-ClipDone '' @{ Status = 'No key was saved.' }) }
    [Environment]::SetEnvironmentVariable('ANTHROPIC_API_KEY', $null, 'User'); $env:ANTHROPIC_API_KEY = $null
    Out-ClipDone 'API key removed (the user environment, ANTHROPIC_API_KEY)'
}
# COPIED FROM Clip-Home.ps1:611-623 and 632-638 (Test-Key and the Test button): one read of Anthropic's model list with the key; nothing is paid for. Invoke-WebRequest in place of
# the window's HttpClient (which needs a library loaded by name, not allowed in a route file).
Register-ClipRoute -Method POST -Page home -Path '/api/home/key-test' -MaxBody 1024 -Handler {
    param($R)
    $k = ([string]$R.Body.key).Trim()
    if (-not $k) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User'); if (-not $k) { $k = [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'Machine') } }
    if (-not $k) { return (Out-ClipError 400 'No key to test. Paste one first.') }
    if ($k -notmatch '^sk-ant-[A-Za-z0-9_-]{8,200}$') { return (Out-ClipError 400 'That does not look like a key (sk-ant-).') }
    $said = ''
    try {
        $null = Invoke-WebRequest -Uri 'https://api.anthropic.com/v1/models?limit=1' -Headers @{ 'x-api-key' = $k; 'anthropic-version' = '2023-06-01' } -UseBasicParsing -TimeoutSec 20 -Method Get
        $said = 'The key works.'
    } catch {
        $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch { $code = 0 }
        $said = $(if ($code -eq 401) { 'Anthropic rejected this key. Check it was copied in full.' } elseif ($code) { "Anthropic answered with an error ($code). Try again in a moment." } else { "Could not reach Anthropic: $($_.Exception.Message)" })
    }
    Out-ClipDone '' @{ Status = $said }
}
# "Connect with my Claude login" opens a visible PowerShell window today (Clip-Home.ps1:602-610), which a page cannot do and a route file must not. The engine's own words for how
# to sign in are given instead.
Register-ClipRoute -Method POST -Page home -Path '/api/home/connect' -MaxBody 256 -Handler {
    param($R)
    $how = ''; try { $how = Get-ClaudeSignInHowTo '' } catch { $how = 'To sign in: open a terminal and run: claude, then /login' }
    return (Out-ClipError 501 "Not available from this page yet. $how")
}

# ---------- the long jobs ----------
# Process stream, Find clips and Split into parts: one After-Stream.ps1 run per recording at a time (today a named lock per recording; here the job key). COPIED FROM
# Clip-Home.ps1:902-912 (Start-ForSelected and the three buttons): what each asks After-Stream.ps1 to do.
Register-ClipJob -Page home -Name process -Key { param($Body) [string]$Body.name } -Start {
    param($Body)
    $r = Find-HomeRecording ([string]$Body.name); if (-not $r) { return (Out-ClipError 404 'Not a recording.') }
    $what = [string]$Body.what; $f = $r.File
    $do = switch ($what) {
        'process' { $(if ($f.Length -gt 1e9 -and $r.Parts -eq 0) { 'highlights,split' } else { 'highlights' }) }
        'find' { 'highlights' }
        'split' { 'split' }
        default { $null }
    }
    if (-not $do) { return (Out-ClipError 400 'Process stream, Find clips or Split into parts.') }
    if ($do -eq 'split' -and -not ($f.Length -gt 1e9 -and $r.Parts -eq 0)) { return (Out-ClipError 400 $(if ($r.Parts) { 'Already split into parts.' } else { 'Under 1 GB: no need to split.' })) }
    $c = Start-HomeChild 'After-Stream.ps1' @('-Path', $f.FullName, '-Do', $do) ''
    $c.Note = "$do for $($f.Name)"
    return $c
} -Progress {
    param($Job)
    $d = ([string]$Job.Note -split ' for ')[0]
    "$(if ($d -eq 'split') { 'Splitting' } elseif ($d -match 'split') { 'Finding clips and splitting' } else { 'Finding clips' }), $(Get-HomeElapsed $Job)"
}
Register-ClipJob -Page home -Name cam-setup -Key { param($Body) 'camera' } -Start {
    param($Body)
    if (-not $script:Win) { return (Out-ClipError 501 'Not available on this computer: setting up camera recording needs Windows and Streamlabs Desktop.') }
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
