# The Stages page's model (Stages-Model.ps1, Desks-Model.ps1: piece P5, 11-28) and the engine items that came with it, called here in this process:
#   - the old records' words: ConvertTo-StageShownWords reads a line an older version wrote in today's words, and leaves today's words as they are
#   - the engine's own words (no slogan, no "Clip 3", L1 L10 L11 short) and its own "ready to watch" / "ready to post" (item 27), on made-up clips folders
#   - the clip notes' lock (Invoke-StageLocked, item 8): the Windows mutex as before; through a stand-in Use-ClipFileLock the caller's own variables are the
#     ones its work reads (the lock's own $Name never shadows Post-Rule.ps1's $name), and on Windows the mutex is held inside it
#   - Open its folder (Show-StFolder, item 17): plain words without Show-ClipFile, its answer through a stand-in that records what it was asked, nothing opened
#   - every moved function on the fresh test recordings (read only): the page and one clip, field by field against the engine's record
# Runs on its own:  powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Stages-Model-Tests.ps1   (or the same with pwsh). Writes only into its own temp
# folder; the fresh recordings are only read. No AI is called (CLIP_CLAUDE_DRYRUN, no Claude login read), nothing is opened. ASCII-only source.
$smtAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($smtAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Stages page's model (PowerShell $($PSVersionTable.PSVersion)):"
function Test-SmtSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }

$smtTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-stages-model-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $smtTmp)
$smtRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$smtWas = @{}; foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_SEATS_FILE', 'CLIP_CLAUDE_DRYRUN', 'CLIP_LOGINS_STATE', 'CLIP_LOGINS_HOME') { $smtWas[$k] = [Environment]::GetEnvironmentVariable($k) }
$env:CLIP_SEATS_FILE = Join-Path $smtTmp 'seats.json'; $env:CLIP_CLAUDE_DRYRUN = '1'
$env:CLIP_LOGINS_STATE = Join-Path $smtTmp 'logins-state.json'; $env:CLIP_LOGINS_HOME = Join-Path $smtTmp 'logins-home'
$env:CLIPSTUDIO_RECORDINGS = $smtRecs
if (-not (Get-Command Get-HighlightsRoot -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1') }      # inside Run-Tests the engine is loaded already: loading it again would reset its own files
$smtWasSettings = $script:SettingsFile; $script:SettingsFile = Join-Path $smtTmp 'settings.json'; [IO.File]::WriteAllText($script:SettingsFile, '{}')
. (Join-Path $root 'Stages-Model.ps1')
$smtUtf8 = New-Object Text.UTF8Encoding($false)

try {
    # ---------- the words ----------
    Check 'an old record''s words read in today''s: the slogans go, "a quiet point" is "a pause", the middle dot is a comma, L1 and L10 are short' {
        $d = [string][char]0xB7
        Test-SmtSame (ConvertTo-StageShownWords 'The rules did this seat''s job: nobody judged it.') 'The rules did this job.' 'the rules line'
        Test-SmtSame (ConvertTo-StageShownWords 'Saved as ready to post. You post, not the app.') 'Saved as ready to post.' 'the slogan'
        Test-SmtSame (ConvertTo-StageShownWords "Passed all 7 checks. Nobody has listened.") 'Passed all 7 checks.' 'nobody has listened'
        Test-SmtSame (ConvertTo-StageShownWords "0:41 $d Test Song $d Test Band") '0:41, Test Song, Test Band' 'the dots'
        Test-SmtSame (ConvertTo-StageShownWords 'The cut is where you put it, not on a quiet point.') 'The cut is where you put it, not on a pause.' 'quiet point'
        Test-SmtSame (ConvertTo-StageShownWords 'No headline on Mixed, Hook cut: one is only ever written, never made up. Type one in Found clips, then make the clip again.') 'No headline. Type one in Found clips, then make the clip again.' 'L1'
        Test-SmtSame (ConvertTo-StageShownWords 'Nobody has listened: the checks measure, they cannot hear a bad join. The check''s own read (does a stranger get it, is the opening the strongest thing) is not built: only the measured checks decide.') 'Measured only: a check cannot hear a bad join.' 'L10'
        Test-SmtSame (ConvertTo-StageShownWords 'Ready for you, at Post') 'Ready to watch, at Post' 'ready for you'
        foreach ($today in 'Measured only: a check cannot hear a bad join.', 'The rules did this job.', 'Put in the post queue by the run (it passed its check).', 'Ready to watch, at Post', 'Cuts are moved to a pause in the sound.') { Test-SmtSame (ConvertTo-StageShownWords $today) $today "today's '$today'" }
        Test-SmtSame (W '') '' 'empty'
    }
    Check 'the engine writes today''s words itself: the Check stage''s note, the seats'' rules line, the clip at Post, the run''s post line, a send-back''s cut' {
        Test-SmtSame ([string]$script:StageInfo.check.notYet) 'Measured only: a check cannot hear a bad join.' 'Check notYet (L10)'
        Test-SmtSame (Get-CrewSentence $script:CrewRulesLine) 'The rules did this job.' 'CrewRulesLine'
        $src = [IO.File]::ReadAllText((Join-Path $root 'Stages.ps1')) + [IO.File]::ReadAllText((Join-Path $root 'Seats.ps1')) + [IO.File]::ReadAllText((Join-Path $root 'Send-Back.ps1'))
        foreach ($new in "'Ready to watch, at Post'", "'Put in the post queue by the run (it passed its check).'", "'No headline. Type one in Found clips, then make the clip again.'", 'The cut is where you put it, not on a pause.') { if (-not $src.Contains($new)) { throw "the engine does not write $new" } }
        foreach ($old in "Head = 'Ready for you, at Post'", 'not on a quiet point.', "New-StageState 'done' 'The run put it in the post queue", '"No headline on $(') { if ($src.Contains($old)) { throw "the engine still writes: $old" } }
    }

    # ---------- a made-up clips folder: names, ready to watch, ready to post ----------
    $smtU = [pscustomobject]@{ made = '2031-01-02T03:04:05'; recording = [pscustomobject]@{ seconds = 300 }
        songs = @([pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Test Band'; titleHow = 'read'; titleBy = 'read on the player on screen'; parts = @([pscustomobject]@{ start = 35; end = 266 }) })
        people = [pscustomobject]@{ count = 1; by = 'the face finder' }; speakers = [pscustomobject]@{ told = $false; why = 'Not worked out.' }; tools = [pscustomobject]@{ songBySound = 'switched off' }
        transcript = [pscustomobject]@{ ear = 'test ear'; track = 'mixed'; wordTimes = $true; words = @([pscustomobject]@{ s = 1; e = 2; w = 'hi' }); phrases = @() } }
    function New-SmtClip([string]$Base, [string]$Title, [string]$Result) {
        $ck = [pscustomobject]@{ result = $Result; checked = '2031-01-02T04:00:00'; said = ''; checks = @([pscustomobject]@{ id = 'level'; name = 'Sound level'; result = $(if ($Result -eq 'passed') { 'pass' } else { 'fail' }); value = '-14.0 LUFS'; said = 'measured' }) }
        $o = [pscustomobject][ordered]@{ clip = $Base; title = $Title; song = [pscustomobject]@{ title = 'Test Song'; artist = 'Test Band' }; recLength = 30; recStart = 100; check_hook = $ck
            drawn_hook = [pscustomobject]@{ caption = 'on'; headline = $(if ($Title) { $Title } else { '' }); playerBar = 'on' } }
        return $o
    }
    function New-SmtDir([string]$Name, $Clips) {
        $rec = Join-Path $smtTmp "recs-$Name"; $d = Join-Path (Join-Path $rec 'Highlights') '2031-01-02 03-04-05'
        [void](New-Item -ItemType Directory -Force (Join-Path $d 'Formatted'))
        foreach ($c in $Clips) { [IO.File]::WriteAllBytes((Join-Path (Join-Path $d 'Formatted') "$($c.clip) hook 1080x1920.mp4"), [byte[]]@(0)) }
        [IO.File]::WriteAllText((Join-Path $d 'clips.json'), (ConvertTo-Json -InputObject @($Clips) -Depth 9), $smtUtf8)
        [IO.File]::WriteAllText((Join-Path $d 'understanding.json'), ($smtU | ConvertTo-Json -Depth 9), $smtUtf8)
        return [pscustomobject]@{ Root = $rec; Dir = $d }
    }
    $smtA = New-SmtDir 'a' @((New-SmtClip '2031-01-02 03-04-05 highlight 01 at 0-01-40' 'A written headline' 'passed'), (New-SmtClip '2031-01-02 03-04-05 highlight 02 at 0-02-10' '' 'passed'), (New-SmtClip '2031-01-02 03-04-05 highlight 03 at 0-03-20' '' 'failed'))
    $env:CLIPSTUDIO_RECORDINGS = $smtA.Root
    $smtRa = Get-RecordingStages $smtA.Dir
    Check 'item 27: the engine itself says which clips are ready to watch (passed Check, Look not needing you) and how many are ready to post (saved by you): the page takes both from Get-RecordingStages' {
        $want = @($smtRa.Clips | Where-Object { [string]$_.Stages.post.state -eq 'needs you' -and [string]$_.Stages.look.state -ne 'needs you' })
        Test-SmtSame (@($smtRa.ReadyToWatch | ForEach-Object { $_.Clip }) -join '|') (@($want | ForEach-Object { $_.Clip }) -join '|') 'ReadyToWatch'
        Test-SmtSame $smtRa.ReadyToPost @(Get-ReadyToPostClips $smtA.Dir).Count 'ReadyToPost'
        Test-SmtSame @($smtRa.ReadyToWatch).Count 1 'one ready to watch (the one with a headline; the one without needs you at Look)'
        Test-SmtSame $smtRa.Rail.post.head '1 ready to watch' 'the Post rail''s head'
        $p = Get-StPage '' '' ''; Test-SmtSame $p.ReadyToWatch 1 'the page''s ReadyToWatch'; Test-SmtSame $p.ReadyToPost 0 'the page''s ReadyToPost'
        $post = @($p.Rail | Where-Object { $_.Id -eq 'post' })[0]; Test-SmtSame $post.Head '1 ready to watch' 'the page''s Post head'; if ($post.Sub -notmatch '\b0 ready to post') { throw "the Post sub says '$($post.Sub)'" }
        Test-SmtSame @($p.Needs.Items | Where-Object { $_.Kind -eq 'ready' })[0].Short '1 clip ready to watch' 'the ready item'
    }
    # E2 (11-30): the one stage each clip stands at, and the seven stations. Read off the made-up folder: every clip has its understanding (Understand done), was
    # picked by the rules (Story done) and cut as one stretch (Cut done); none has a level on record (the check's id is 'level', Sound looks for 'loudness', so
    # Sound is not done yet). 01 has a headline and passed: Post needs you (ready to watch), so it stands at post, not at sound. 02 has no headline: Look needs you.
    # 03 has no headline and failed: Look AND Check need you, and it stands at look alone.
    Check 'E2: each row''s Stage and NeedsYou on the made-up folder (01 at post, ready to watch, not red; 02 and 03 at look, needing you; 03 is stopped at Look and Check and stands at look once)' {
        $p = Get-StPage '' '' ''
        $want = [ordered]@{ '2031-01-02 03-04-05 highlight 01 at 0-01-40' = 'post|False'; '2031-01-02 03-04-05 highlight 02 at 0-02-10' = 'look|True'; '2031-01-02 03-04-05 highlight 03 at 0-03-20' = 'look|True' }
        Test-SmtSame @($p.Rows).Count 3 'rows'
        foreach ($k in $want.Keys) { $row = @($p.Rows | Where-Object { $_.Key -ceq $k })[0]; Test-SmtSame "$($row.Stage)|$($row.NeedsYou)" $want[$k] "Stage|NeedsYou of $k" }
        $c3 = Get-StClip $smtRa '2031-01-02 03-04-05 highlight 03 at 0-03-20'; Test-SmtSame "$($c3.Stages.look.state)|$($c3.Stages.check.state)" 'needs you|needs you' 'clip 03 is stopped at two stages'
        Test-SmtSame @($smtRa.Needs | Where-Object { $_.Kind -eq 'stopped' -and [string]$_.Clip -ceq [string]$c3.Clip }).Count 2 'two needs entries for clip 03'
        Test-SmtSame $p.Needs.Act 3 'the needs list''s Act (02 at Look, 03 at Look and Check)'
        Test-SmtSame ((@($p.Stations) | ForEach-Object { $_.Needs } | Measure-Object -Sum).Sum) 2 'the stations'' Needs: each clip once'
        $c1 = Get-StClip $smtRa '2031-01-02 03-04-05 highlight 01 at 0-01-40'; Test-SmtSame "$($c1.Stage)|$($c1.Stages.post.state)" 'sound|needs you' 'clip 01: the engine''s stage, and its Post'
    }
    # AMBER 12-01 3:16 am: each row carries its reason (Short) in the Needs-you list's own words (Get-StNeedShort's result for the matched entry); only a row that needs him
    Check 'the rows'' reason (Short): 02 and 03 at look ''Needs a headline'' (03, stopped at Look AND Check, gives the reason of the stage it stands at, once), 01 (ready to watch) none; each equals the Needs-you item''s Short for the same clip and stage' {
        $p = Get-StPage '' '' ''
        $want = [ordered]@{ '2031-01-02 03-04-05 highlight 01 at 0-01-40' = ''; '2031-01-02 03-04-05 highlight 02 at 0-02-10' = 'Needs a headline'; '2031-01-02 03-04-05 highlight 03 at 0-03-20' = 'Needs a headline' }
        foreach ($k in $want.Keys) {
            $row = @($p.Rows | Where-Object { $_.Key -ceq $k })[0]; Test-SmtSame ([string]$row.Short) $want[$k] "Short of $k"
            if ($row.Short) { $it = @($p.Needs.Items | Where-Object { $_.Key -ceq "stopped|$k|$($row.Stage)" })[0]; Test-SmtSame $it.Short $row.Short "the Needs-you item's Short for $k" }
        }
        # slice 3b, ruling 4: Reason follows Short (the old fields and Short unchanged, in their order)
        Test-SmtSame (@($p.Rows[0].Keys) -join ',') 'Kind,Key,Name,NoHeadline,Sub,Where,WhereTip,Checks,Still,Detail,Stage,NeedsYou,Counted,Short,Reason' 'a clip row''s fields: the old ones unchanged, Short after them, Reason after Short'
    }
    # slice 3b, ruling 4 (AMBER 12-01 5:56 am): each row carries the whole reason, the Needs-you list's own Reason for the same entry its Short comes from (Get-StRowNeed:
    # one match, the list's Get-StNeedReason on it); a row that does not need him has none
    Check 'slice 3b, ruling 4: the rows'' whole reason (Reason): each equals the Needs-you item''s Reason for the same clip and stage, whole (every line); 01 (ready to watch) none; a held-back row none' {
        $p = Get-StPage '' '' ''
        foreach ($k in '2031-01-02 03-04-05 highlight 01 at 0-01-40', '2031-01-02 03-04-05 highlight 02 at 0-02-10', '2031-01-02 03-04-05 highlight 03 at 0-03-20') {
            $row = @($p.Rows | Where-Object { $_.Key -ceq $k })[0]
            if (-not $row.Short) { Test-SmtSame ([string]$row.Reason) '' "Reason of $k (no reason: it does not need him)"; continue }
            $it = @($p.Needs.Items | Where-Object { $_.Key -ceq "stopped|$k|$($row.Stage)" })[0]; if (-not $it) { throw "no Needs-you item for $k" }
            Test-SmtSame ([string]$row.Reason) ([string]$it.Reason) "Reason of $k, the Needs-you item's own"; if (-not $row.Reason) { throw "the Needs-you item for $k has no reason to compare" }
        }
        Test-SmtSame (@($p.Rows | Where-Object { $_.Kind -eq 'held' -and $_.Reason }).Count) 0 'a held-back row has no reason'
    }
    Check 'E2: seven stations in Get-StageList''s order, each Key, Name, Count, Needs, State, Look and Number (look red 2; post lit 1; the rest dark with no number; Understand done, dark, never a number)' {
        $p = Get-StPage '' '' ''; $sl = @(Get-StageList)
        Test-SmtSame @($p.Stations).Count 7 'seven'
        $want = [ordered]@{ understand = '0|0|done|dark|'; story = '0|0|done|dark|'; cut = '0|0|done|dark|'; look = '2|2|needs-you|red|2'; sound = '0|0|empty|dark|'; check = '0|0|empty|dark|'; post = '1|0|waiting|lit|1' }
        for ($i = 0; $i -lt 7; $i++) {
            $s = @($p.Stations)[$i]; $id = [string]$sl[$i].id
            Test-SmtSame $s.Key $id "station $i Key"; Test-SmtSame $s.Name (Get-StageTitle $id) "Name of $id"
            Test-SmtSame "$($s.Count)|$($s.Needs)|$($s.State)|$($s.Look)|$($s.Number)" $want[$id] "Count|Needs|State|Look|Number of $id"
            if ($s.Look -eq 'dark' -and $null -ne $s.Number) { throw "$id is dark with a number" }
            Test-SmtSame (@($s.Keys) -join ',') 'Key,Name,Count,Needs,State,Look,Number,Gold' "fields of $id"
            Test-SmtSame $s.Gold $false "Gold of $id (the gold action opens a clip: it belongs to no station)"
        }
        if ($null -ne @($p.Stations)[0].Number) { throw 'Understand carries a number' }
        $sum = (@($p.Stations) | ForEach-Object { $_.Count } | Measure-Object -Sum).Sum; Test-SmtSame $sum @($p.Rows | Where-Object { $_.Kind -eq 'clip' }).Count 'the Counts add up to the clip rows (none saved, no wait rows)'
        $j = $p | ConvertTo-Json -Depth 14 | ConvertFrom-Json; if ($null -ne $j.Stations[0].Number) { throw 'Understand has a number in the JSON' }; Test-SmtSame $j.Stations[3].Number 2 'look''s number in the JSON'
    }
    Check 'E2: on a made-up folder with a run waiting after Story: a waiting moment (story, needs you), one he held back (story, no count), a held-back moment (story, no count), a clip saved to post (post, no count), one waiting at the Designer''s desk (look, red) and one he changed at that desk (look, plain): one place per clip, the Counts add up' {
        $b1 = New-SmtClip '2031-01-02 03-04-05 highlight 01 at 0-01-40' 'Saved one' 'passed'; $b1 | Add-Member -NotePropertyName status -NotePropertyValue 'saved'
        $b2 = New-SmtClip '2031-01-02 03-04-05 highlight 02 at 0-02-10' 'At the desk' 'passed'; $b2 | Add-Member -NotePropertyName seatWait -NotePropertyValue ([pscustomobject]@{ seat = 'designer'; at = '2031-01-02T05:00:00' })
        $b3 = New-SmtClip '2031-01-02 03-04-05 highlight 03 at 0-03-20' 'Changed by him' 'passed'; $b3 | Add-Member -NotePropertyName seatDirty -NotePropertyValue ([pscustomobject]@{ seat = 'designer'; at = '2031-01-02T05:00:00' })
        $smtB = New-SmtDir 'b' @($b1, $b2, $b3)
        $story = [pscustomobject]@{ momentBy = 'the rules'; highlights = @([pscustomobject]@{ StartSec = 60; Length = 30; Source = 'rules' }, [pscustomobject]@{ StartSec = 200; Length = 25; Source = 'rules'; hold = [pscustomobject]@{ by = 'you'; at = '2031-01-02T05:00:00' } })
            held = @([pscustomobject]@{ at = '0:04:00'; clock = '4:00'; kind = 'during'; why = 'Too short.'; nominatedBy = 'loudness'; decidedBy = 'the rules' }); notes = @() }
        [IO.File]::WriteAllText((Join-Path $smtB.Dir 'story.json'), ($story | ConvertTo-Json -Depth 9), $smtUtf8)
        $db = Get-RecordingStages $smtB.Dir
        Test-SmtSame "$($db.IsWaiting)|$(@($db.Waiting).Count)|$(@($db.Held).Count)" 'True|2|1' 'the folder as made'
        $rows = @(Get-StRows $db); $st = @(Get-StStations $db $rows)
        $want = [ordered]@{ 'wait:1' = 'story|True'; 'wait:2' = 'story|False'; '2031-01-02 03-04-05 highlight 01 at 0-01-40' = 'post|False'; '2031-01-02 03-04-05 highlight 02 at 0-02-10' = 'look|True'; '2031-01-02 03-04-05 highlight 03 at 0-03-20' = 'look|False'; 'held:0:04:00' = 'story|False' }
        Test-SmtSame (@($rows | ForEach-Object { $_.Key }) -join '|') (@($want.Keys) -join '|') 'row keys'
        foreach ($k in $want.Keys) { $row = @($rows | Where-Object { $_.Key -ceq $k })[0]; Test-SmtSame "$($row.Stage)|$($row.NeedsYou)" $want[$k] "Stage|NeedsYou of $k" }
        $by = @{}; foreach ($s in $st) { $by[$s.Key] = "$($s.Count)|$($s.Needs)|$($s.Look)|$($s.Number)" }
        Test-SmtSame $by.story '1|1|red|1' 'story: the one waiting moment he has not held back'
        $short = [ordered]@{ 'wait:1' = 'Story is waiting for you'; 'wait:2' = ''; '2031-01-02 03-04-05 highlight 01 at 0-01-40' = ''; '2031-01-02 03-04-05 highlight 02 at 0-02-10' = 'Designer''s desk is waiting for you'; '2031-01-02 03-04-05 highlight 03 at 0-03-20' = ''; 'held:0:04:00' = '' }
        foreach ($k in $short.Keys) { $row = @($rows | Where-Object { $_.Key -ceq $k })[0]; Test-SmtSame ([string]$row.Short) $short[$k] "the reason (Short) of $($k): a waiting moment and a desk wait take the entry with no clip at their stage; nothing that does not need him has one" }
        # slice 3b, ruling 4: the whole reason comes from the same entry: the Needs-you item's Reason (the list's own) for a waiting moment and a desk wait; none elsewhere
        $its = @(Get-StNeeds $db @($db.ReadyToWatch))
        foreach ($k in $short.Keys) {
            $row = @($rows | Where-Object { $_.Key -ceq $k })[0]
            $want = $(if ($short[$k]) { [string]@($its | Where-Object { $_.Short -ceq $short[$k] })[0].Reason } else { '' })
            if ($short[$k] -and -not $want) { throw "no Needs-you item says '$($short[$k])'" }
            Test-SmtSame ([string]$row.Reason) $want "the whole reason (Reason) of $k"
        }
        Test-SmtSame $by.look '2|1|red|1' 'look: the desk wait is red, the changed clip a plain count'
        Test-SmtSame $by.post '0|0|dark|' 'post: the saved clip is in no count'
        Test-SmtSame (@($st | ForEach-Object { $_.Key }) -join ',') 'understand,story,cut,look,sound,check,post' 'the order'
        Test-SmtSame (Get-StMain $db @($db.ReadyToWatch)).Do 'rest' 'E2b: the gold action hands on after Story'
        Test-SmtSame (@($st | Where-Object { $_.Gold } | ForEach-Object { $_.Key }) -join ',') 'story' 'E2b: story alone is Gold, red with its number'
        $sum = ($st | ForEach-Object { $_.Count } | Measure-Object -Sum).Sum
        $clipsIn = @($db.Clips | Where-Object { [string]$_.Stages.post.state -ne 'done' }).Count; $waitIn = @($db.Waiting | Where-Object { -not $_.HeldByYou }).Count
        Test-SmtSame $sum ($clipsIn + $waitIn) 'the Counts add up to the clips not saved and the waiting moments not held back'
        Test-SmtSame $sum 3 'three in all'
    }
    # 0c (FORGE 12-01, SABLE-OPS-3's finding): a clip saved to post whose Look still needs a headline from him stands and counts at look, red: needs him wins. Saved and
    # not needing him stays in no section. The invariant: the stations' Needs over the clip rows = the clip rows with NeedsYou; every row counted is in exactly one
    # station's Count (row.Counted, the one filter the page's panel uses too).
    Check '0c: a clip saved to post whose Look needs a headline stands at look, counted there, red; a saved clip with a headline stays in no count; the stations'' Needs equal the clip rows that need him' {
        $c1 = New-SmtClip '2031-01-02 03-04-05 highlight 01 at 0-01-40' '' 'passed'; $c1 | Add-Member -NotePropertyName status -NotePropertyValue 'saved'
        $c2 = New-SmtClip '2031-01-02 03-04-05 highlight 02 at 0-02-10' 'Saved with a headline' 'passed'; $c2 | Add-Member -NotePropertyName status -NotePropertyValue 'saved'
        $c3 = New-SmtClip '2031-01-02 03-04-05 highlight 03 at 0-03-20' '' 'passed'
        $smtC = New-SmtDir 'c' @($c1, $c2, $c3)
        $dc = Get-RecordingStages $smtC.Dir
        $k1 = Get-StClip $dc '2031-01-02 03-04-05 highlight 01 at 0-01-40'
        Test-SmtSame "$($k1.Stages.post.state)|$($k1.Stages.look.state)|$($k1.Stage)" 'done|needs you|look' 'clip 01 as made: saved to post, Look needs you, the engine''s stage look'
        $rows = @(Get-StRows $dc); $st = @(Get-StStations $dc $rows)
        $want = [ordered]@{ '2031-01-02 03-04-05 highlight 01 at 0-01-40' = 'look|True|True'; '2031-01-02 03-04-05 highlight 02 at 0-02-10' = 'post|False|False'; '2031-01-02 03-04-05 highlight 03 at 0-03-20' = 'look|True|True' }
        foreach ($k in $want.Keys) { $row = @($rows | Where-Object { $_.Key -ceq $k })[0]; Test-SmtSame "$($row.Stage)|$($row.NeedsYou)|$($row.Counted)" $want[$k] "Stage|NeedsYou|Counted of $k" }
        $row1 = @($rows | Where-Object { $_.Key -ceq '2031-01-02 03-04-05 highlight 01 at 0-01-40' })[0]; Test-SmtSame $row1.Where 'Needs you, at the Designer' 'clip 01''s Where'
        $by = @{}; foreach ($s in $st) { $by[$s.Key] = "$($s.Count)|$($s.Needs)|$($s.Look)|$($s.Number)" }
        Test-SmtSame $by.look '2|2|red|2' 'look: both clips that need a headline, the saved one too'
        Test-SmtSame $by.post '0|0|dark|' 'post: the saved clip with a headline is in no count'
        Test-SmtSame ((@($st) | ForEach-Object { $_.Needs } | Measure-Object -Sum).Sum) @($rows | Where-Object { $_.Kind -eq 'clip' -and $_.NeedsYou }).Count 'the stations'' Needs = the clip rows that need him'
        foreach ($s in $st) { Test-SmtSame $s.Count @($rows | Where-Object { $_.Counted -and $_.Stage -eq $s.Key }).Count "Count of $($s.Key) = its rows counted" }
    }
    # E2b (AMBER 11-30 9:55 pm): the floor points where the gold button points. Made-up folders, one per gold action.
    function Get-SmtGold([string]$Name, $Clips, $Story) {
        $x = New-SmtDir $Name $Clips; if ($Story) { [IO.File]::WriteAllText((Join-Path $x.Dir 'story.json'), ($Story | ConvertTo-Json -Depth 9), $smtUtf8) }
        $dd = Get-RecordingStages $x.Dir; $st = @(Get-StStations $dd @(Get-StRows $dd))
        return [pscustomobject]@{ Do = [string](Get-StMain $dd @($dd.ReadyToWatch)).Do; Gold = (@($st | Where-Object { $_.Gold } | ForEach-Object { $_.Key }) -join ','); By = $st; Keys = (@($st | ForEach-Object { @($_.Keys) -join ',' }) | Select-Object -Unique) }
    }
    function Get-SmtLook($g, [string]$k) { $s = @($g.By | Where-Object { $_.Key -eq $k })[0]; return "$($s.Count)|$($s.Needs)|$($s.State)|$($s.Look)|$($s.Number)|$($s.Gold)" }
    Check 'E2b: waiting after Story with every waiting moment held back by him: story is red with NO number (never a 0), Gold; no other station Gold' {
        $story = [pscustomobject]@{ momentBy = 'the rules'; highlights = @([pscustomobject]@{ StartSec = 60; Length = 30; Source = 'rules'; hold = [pscustomobject]@{ by = 'you'; at = '2031-01-02T05:00:00' } }); held = @(); notes = @() }
        $g = Get-SmtGold 'g-held' @() $story
        Test-SmtSame $g.Do 'rest' 'the gold action'; Test-SmtSame $g.Gold 'story' 'Gold'
        Test-SmtSame (Get-SmtLook $g 'story') '0|0|needs-you|red||True' 'story'
        if ($null -ne @($g.By | Where-Object { $_.Key -eq 'story' })[0].Number) { throw 'story carries a number' }
    }
    Check 'E2b: a run stopped at the Designer''s desk (Do handon): look is Gold and red with its own number; clips he changed at a desk and nothing waiting (Do handon): cut is Gold, red, no number' {
        $c = New-SmtClip '2031-01-02 03-04-05 highlight 01 at 0-01-40' 'At the desk' 'passed'; $c | Add-Member -NotePropertyName seatWait -NotePropertyValue ([pscustomobject]@{ seat = 'designer'; at = '2031-01-02T05:00:00' })
        $g = Get-SmtGold 'g-seat' @($c) $null
        Test-SmtSame $g.Do 'handon' 'the gold action at the desk'; Test-SmtSame $g.Gold 'look' 'Gold at the desk'; Test-SmtSame (Get-SmtLook $g 'look') '1|1|needs-you|red|1|True' 'look at the desk'
        $c2 = New-SmtClip '2031-01-02 03-04-05 highlight 01 at 0-01-40' 'Changed by him' 'passed'; $c2 | Add-Member -NotePropertyName seatDirty -NotePropertyValue ([pscustomobject]@{ seat = 'editor'; at = '2031-01-02T05:00:00' })
        $g2 = Get-SmtGold 'g-dirty' @($c2) $null
        Test-SmtSame $g2.Do 'handon' 'the gold action for a changed clip'; Test-SmtSame $g2.Gold 'cut' 'Gold for a changed clip'
        $cut = Get-SmtLook $g2 'cut'; if ($cut -notmatch '^\d+\|0\|needs-you\|red\|\|True$') { throw "cut: $cut" }
    }
    Check 'E2b: a gold action that belongs to no station (made, review, home): no station is Gold, and nothing is made red for it' {
        $g = Get-SmtGold 'g-made' @((New-SmtClip '2031-01-02 03-04-05 highlight 01 at 0-01-40' 'A written headline' 'passed')) $null
        Test-SmtSame $g.Do 'made' 'watch in the library'; Test-SmtSame $g.Gold '' 'Gold (made)'; if (@($g.By | Where-Object { $_.Look -eq 'red' }).Count) { throw 'a red station' }
        $c = New-SmtClip '2031-01-02 03-04-05 highlight 01 at 0-01-40' 'Saved one' 'passed'; $c | Add-Member -NotePropertyName status -NotePropertyValue 'saved'
        $g = Get-SmtGold 'g-review' @($c) $null
        Test-SmtSame $g.Do 'review' 'open found clips'; Test-SmtSame $g.Gold '' 'Gold (review)'; if (@($g.By | Where-Object { $_.Look -eq 'red' }).Count) { throw 'a red station' }
        $g = Get-SmtGold 'g-home' @() $null
        Test-SmtSame $g.Do 'home' 'go to recordings'; Test-SmtSame $g.Gold '' 'Gold (home)'; if (@($g.By | Where-Object { $_.Look -eq 'red' }).Count) { throw 'a red station' }
        Test-SmtSame $g.Keys 'Key,Name,Count,Needs,State,Look,Number,Gold' 'the fields'
    }
    Check 'AUDIT 7 at the source: a stopped clip with no headline is named by its song and time in the engine''s own Needs text, never "Clip 3"' {
        $n = @($smtRa.Needs | Where-Object { $_.Kind -eq 'stopped' -and $_.Stage -eq 'check' })[0]; if (-not $n) { throw 'no stopped clip in the Needs list' }
        if ($n.Text -match '"Clip \d+"') { throw $n.Text }
        if ($n.Text -notmatch [regex]::Escape('In "Test Song, at ')) { throw $n.Text }
        $look = @($smtRa.Needs | Where-Object { $_.Stage -eq 'look' })[0]; if ($look -and $look.Text -match 'only ever written') { throw $look.Text }
    }

    # ---------- the clip notes' lock ----------
    Check 'item 8: Invoke-StageLocked through THE LOCK (Use-ClipNotesLock, Platform.ps1''s door) still takes the named mutex on Windows: the work runs, its answer comes back, and another thread cannot take the mutex meanwhile' {
        $smtHeld = $null
        $got = Invoke-StageLocked {
            $ps = [PowerShell]::Create(); [void]$ps.AddScript("`$m = New-Object Threading.Mutex(`$false, 'ClipStudioClipNotes'); `$g = `$false; try { `$g = `$m.WaitOne(0) } catch [Threading.AbandonedMutexException] { `$g = `$true }; if (`$g) { `$m.ReleaseMutex() }; `$m.Dispose(); `$g")
            $global:smtHeld = -not [bool]@($ps.Invoke())[0]; $ps.Dispose(); 'the work ran' }
        Test-SmtSame $got 'the work ran' 'its answer'; Test-SmtSame $global:smtHeld ([bool](Test-ClipIsWindows)) 'the mutex was held while the work ran (Windows)'
    }
    Check 'item 8: through a stand-in Use-ClipFileLock (a $Name and a $Script of its own, as P1''s will have), the work reads its CALLER''s variables (Post-Rule.ps1''s $name), the lock is asked for ClipStudioClipNotes, and no mutex is taken outside the door (the door is the stand-in here, so none is held)' {
        $global:smtAsked = @()
        # The stand-in door is defined in this block's OWN scope (JOIN 2, 11-29), so every call made inside the block reaches it first, wherever the suite loaded the real
        # door. It was 'function global:', which won only when the suite ran with -File (the script's scope IS the global one there): called with & the real door, in the
        # script's scope, was nearer and was asked instead ('the lock asked for' came back empty: another team's 5.1 run, 11-29), and under -File the finally removed
        # the REAL door for every test after this file. The block ends and the stand-in goes with it; nothing is removed.
        & {
            function Use-ClipFileLock([string]$Name, [int]$TimeoutMs = 10000, [scriptblock]$Script) { $global:smtAsked += "$Name/$TimeoutMs"; $fs = 'the lock''s own'; $result = & { & $Script }; $result }
            function Invoke-SmtCaller { $name = 'mine.mp4'; $fs = 'caller'; $Script = 'caller script'; $result = 'caller result'; & { $inner = 'inner'; Invoke-StageLocked { "$name|$fs|$Script|$result|$inner" } } }
            Test-SmtSame (Invoke-SmtCaller) 'mine.mp4|caller|caller script|caller result|inner' 'what the work read'
            Test-SmtSame ($global:smtAsked -join ',') 'ClipStudioClipNotes/15000' 'the lock asked for'
            $global:smtHeld = $null
            [void](Invoke-StageLocked { $ps = [PowerShell]::Create(); [void]$ps.AddScript("`$m = New-Object Threading.Mutex(`$false, 'ClipStudioClipNotes'); `$g = `$m.WaitOne(0); if (`$g) { `$m.ReleaseMutex() }; `$m.Dispose(); `$g"); $global:smtHeld = -not [bool]@($ps.Invoke())[0]; $ps.Dispose() })
            Test-SmtSame $global:smtHeld $false 'a mutex taken outside the door'
            # the Post-Rule.ps1 site itself: the posted map is written under the saved file's own name
            $pd = Join-Path $smtTmp 'posted'; [void](New-Item -ItemType Directory -Force $pd)
            function Invoke-SmtMap([string]$dir) { $name = 'Saved clip.mp4'; Invoke-StageLocked { $map = @{}; $map[$name] = 1; [IO.File]::WriteAllText((Join-Path $dir 'map.txt'), (@($map.Keys) -join ',')) } }
            Invoke-SmtMap $pd; Test-SmtSame ([IO.File]::ReadAllText((Join-Path $pd 'map.txt'))) 'Saved clip.mp4' 'the key the work wrote'
        }
        if (-not (Get-Command Use-ClipFileLock -CommandType Function -ErrorAction SilentlyContinue)) { throw 'the real door is gone after the stand-in' }
    }

    # ---------- Open its folder ----------
    Check 'item 17: Show-StFolder says in plain words when this machine has no folder window (no Show-ClipFile), and names the folder' {
        if (Get-Command Show-ClipFile -ErrorAction SilentlyContinue) { $global:smtShowWas = ${function:Show-ClipFile}; Remove-Item function:Show-ClipFile -ErrorAction SilentlyContinue }
        if (Get-Command Show-ClipFile -ErrorAction SilentlyContinue) { throw 'Show-ClipFile could not be taken away for this check' }
        $r = Show-StFolder $smtA.Dir $true; Test-SmtSame $r.Ok $false 'Ok'; Test-SmtSame $r.Said "Not available on this machine: opening a folder window. The folder is $($smtA.Dir)" 'Said'
    }
    Check 'item 17: through a stand-in Show-ClipFile it shows the folder (-Folder) or the file in its folder, says what Show-ClipFile said, and -DryRun asks nothing' {
        $global:smtShown = @()
        function global:Show-ClipFile([string]$Path, [switch]$Folder) { $global:smtShown += "$Path|$([bool]$Folder)"; return @{ ok = $true; said = "Shown: $Path" } }
        try {
            $f = Join-Path (Join-Path $smtA.Dir 'Formatted') '2031-01-02 03-04-05 highlight 01 at 0-01-40 hook 1080x1920.mp4'
            $r = Show-StFolder $smtA.Dir $true; Test-SmtSame $r.Ok $true 'Ok'; Test-SmtSame $r.Said "Shown: $($smtA.Dir)" 'Said'
            $r = Show-StFolder $f $false; Test-SmtSame $r.Ok $true 'file Ok'
            Test-SmtSame ($global:smtShown -join ';') "$($smtA.Dir)|True;$f|False" 'what Show-ClipFile was asked'
            $r = Show-StFolder $f $false -DryRun; Test-SmtSame $r.Said "Would show $(Split-Path $f -Leaf) in $(Split-Path $f -Parent)" 'dry run'; Test-SmtSame $global:smtShown.Count 2 'nothing asked on a dry run'
            function global:Show-ClipFile([string]$Path, [switch]$Folder) { return @{ ok = $false; said = 'Not available on this machine: Finder.' } }
            $r = Show-StFolder $f $false; Test-SmtSame $r.Ok $false 'refused Ok'; Test-SmtSame $r.Said 'Not available on this machine: Finder.' 'refused Said'
        } finally { Remove-Item function:global:Show-ClipFile -ErrorAction SilentlyContinue; if ($global:smtShowWas) { Set-Item function:Show-ClipFile $global:smtShowWas } }
    }

    # ---------- the moved writes ----------
    Check 'Set-StPassAnyway gives your yes to each version the post rule refuses and to no other; New-StSendBackFiles writes the note (UTF-8, no mark) beside its result file' {
        $c3 = Get-StClip $smtRa '2031-01-02 03-04-05 highlight 03 at 0-03-20'; $mf = Join-Path $smtA.Dir 'clips.json'
        Test-SmtSame (Invoke-StageLocked { Set-StPassAnyway $mf $c3 }) 1 'versions passed'
        $m = Read-StageMeta $mf ([string]$c3.Clip); if (-not $m.postAnyway_hook -or [string]$m.postAnyway_hook.by -ne 'you') { throw 'no yes of yours on record' }
        $c1 = Get-StClip $smtRa '2031-01-02 03-04-05 highlight 01 at 0-01-40'; Test-SmtSame (Set-StPassAnyway $mf $c1) 0 'a passed clip'
        $sf = New-StSendBackFiles 'end earlier by 4 seconds'
        try { Test-SmtSame ([IO.File]::ReadAllText($sf.NoteFile)) 'end earlier by 4 seconds' 'the note'; if ([IO.File]::ReadAllBytes($sf.NoteFile)[0] -eq 0xEF) { throw 'a byte-order mark' }; if ($sf.Result -notmatch '\.json$' -or [IO.File]::Exists($sf.Result)) { throw "result file $($sf.Result)" } }
        finally { Remove-Item -LiteralPath $sf.NoteFile -ErrorAction SilentlyContinue }
    }
    Check 'Get-StRelPath is the server''s rel path: under the recordings folder with forward slashes, $null outside it' {
        $f = Join-Path (Join-Path $smtA.Dir 'Formatted') 'x.mp4'
        Test-SmtSame (Get-StRelPath $f) 'Highlights/2031-01-02 03-04-05/Formatted/x.mp4' 'rel'
        if ($null -ne (Get-StRelPath (Join-Path $smtTmp 'elsewhere.mp4'))) { throw 'a file outside the recordings folder' }
    }

    # ---------- M24d: the order of the recordings, on a made-up recordings folder ----------
    # Films with set times whose names sort the other way, two with one time, a recording whose film is gone ('gone': its folder's own time), and two folders
    # that are not listed (Posted; one with no notes). The Mac is the per-test seam (CLIP_PLATFORM_TEST=1, CLIP_PLATFORM=mac), set inside the check only.
    $smtOrd = Join-Path $smtTmp 'order-recs'; $smtOrdHl = Join-Path $smtOrd 'Highlights'
    foreach ($n in 'b film', '2026-01-02 03-04-05', 'Zed', 'y tie', 'x tie', 'gone', 'Posted') { $d = Join-Path $smtOrdHl $n; [void](New-Item -ItemType Directory -Force $d); [IO.File]::WriteAllText((Join-Path $d 'clips.json'), '[]') }
    [void](New-Item -ItemType Directory -Force (Join-Path $smtOrdHl 'no notes'))
    $smtOrdTimes = [ordered]@{ 'b film.mov' = (New-Object DateTime 2026, 11, 20, 10, 0, 0); '2026-01-02 03-04-05.mkv' = (New-Object DateTime 2026, 11, 25, 9, 0, 0); 'Zed.mp4' = (New-Object DateTime 2026, 5, 5, 5, 5, 0)
        'y tie.mov' = (New-Object DateTime 2026, 7, 7, 7, 0, 0); 'x tie.mov' = (New-Object DateTime 2026, 7, 7, 7, 0, 0) }
    foreach ($n in @($smtOrdTimes.Keys)) { $p = Join-Path $smtOrd $n; [IO.File]::WriteAllBytes($p, [byte[]](1, 2, 3)); [IO.File]::SetLastWriteTime($p, $smtOrdTimes[$n]) }
    [IO.Directory]::SetLastWriteTime((Join-Path $smtOrdHl 'gone'), (New-Object DateTime 2026, 9, 1, 12, 0, 0))      # after its clips.json was written
    function Get-SmtOrder { $env:CLIPSTUDIO_RECORDINGS = $smtOrd; try { return (@(Get-StRecordings | ForEach-Object { Split-Path $_ -Leaf }) -join '|') } finally { $env:CLIPSTUDIO_RECORDINGS = $smtRecs } }
    Check 'M24d a Mac: Stages lists the recordings newest first by the recording''s own time (a gone film: its folder''s time; one time: by name, Z to A); index 0 is the newest' {
        $pl = @($env:CLIP_PLATFORM_TEST, $env:CLIP_PLATFORM)
        try {
            $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; if (Test-ClipIsWindows) { throw 'the seam did not take' }
            Test-SmtSame (Get-SmtOrder) '2026-01-02 03-04-05|b film|gone|y tie|x tie|Zed' 'the recordings'
            $env:CLIPSTUDIO_RECORDINGS = $smtOrd; try { $r = Resolve-StRec ''; Test-SmtSame (Split-Path $r.Dir -Leaf) '2026-01-02 03-04-05' 'the newest (no name asked)'; Test-SmtSame $r.Index 0 'Index' } finally { $env:CLIPSTUDIO_RECORDINGS = $smtRecs }
        } finally { $env:CLIP_PLATFORM_TEST = $pl[0]; $env:CLIP_PLATFORM = $pl[1] }
    }
    Check 'M24d this PC (no seam, Windows): Stages lists the SAME folders in name order, Z to A, exactly as today' {
        if (-not (Test-ClipIsWindows)) { Skip 'not Windows: the Windows order of Stages was not checked'; return }
        Test-SmtSame (Get-SmtOrder) 'Zed|y tie|x tie|gone|b film|2026-01-02 03-04-05' 'the recordings'
        $today = @(Get-ChildItem -LiteralPath $smtOrdHl -Directory | Where-Object { $_.Name -ne 'Posted' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'clips.json')) } | Sort-Object Name -Descending | ForEach-Object { $_.Name }) -join '|'      # the line as it was before M24d
        Test-SmtSame (Get-SmtOrder) $today 'the same as the code before M24d'
    }

    # ---------- the fresh recordings, read only ----------
    $env:CLIPSTUDIO_RECORDINGS = $smtRecs
    if (-not (Test-Path -LiteralPath $smtRecs)) { Skip "the model on the fresh test recordings (the folder $smtRecs is not on this machine)" }
    else {
        $smtBefore = @(Get-ChildItem -LiteralPath $smtRecs -Recurse -File | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n"
        $smtDir = @(Get-StRecordings)[0]; $smtRef = Get-RecordingStages $smtDir; $smtName = Split-Path $smtDir -Leaf
        $smtP = Get-StPage '' '' ''
        Check "Get-StPage on the fresh recording ($smtName): its rows in the engine's order, each clip's name and still, the rail's seven jobs and states, Needs and the desk shown first" {
            Test-SmtSame $smtP.Rec.Name $smtName 'Rec.Name'; Test-SmtSame $smtP.Rec.Folder $smtDir 'Folder'
            $want = @(@($smtRef.Waiting | ForEach-Object { "wait:$($_.Rank)" }) + @($smtRef.Clips | ForEach-Object { [string]$_.Clip }) + @($smtRef.Held | ForEach-Object { "held:$([string]$_.at)" }))
            Test-SmtSame (@($smtP.Rows | ForEach-Object { $_.Key }) -join '|') ($want -join '|') 'row keys'
            foreach ($c in $smtRef.Clips) {
                $row = @($smtP.Rows | Where-Object { $_.Key -ceq [string]$c.Clip })[0]
                $nm = Get-ClipShownName $c ([string]$c.Clip) -WithTime; if (-not $nm) { $nm = "Clip $($c.Rank)" }; Test-SmtSame $row.Name $nm "name of $($c.Clip)"
                $f = $c.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1; Test-SmtSame $row.Still ($f.FullName.Substring($smtRecs.TrimEnd('\', '/').Length + 1) -replace '\\', '/') 'Still'
            }
            $sl = @(Get-StageList); for ($i = 0; $i -lt 7; $i++) { $a = @($smtP.Rail)[$i]; $id = [string]$sl[$i].id; Test-SmtSame $a.Id $id 'rail id'; $st = [string]$smtRef.Rail.$id.state; Test-SmtSame $a.State $(if ($id -eq 'post' -and $st -eq 'needs you') { 'ready' } else { $st }) "rail state $id"; if ($id -ne 'post') { Test-SmtSame $a.Head (W ([string]$smtRef.Rail.$id.head)) "head $id" } }
            Test-SmtSame $smtP.ReadyToWatch @($smtRef.ReadyToWatch).Count 'ReadyToWatch'; Test-SmtSame $smtP.ReadyToPost $smtRef.ReadyToPost 'ReadyToPost'
            Test-SmtSame @($smtP.Needs.Items | Where-Object { $_.Kind -eq 'stopped' }).Count @($smtRef.Needs | Where-Object { $_.Kind -eq 'stopped' }).Count 'stopped items'
        }
        Check 'every desk of the model answers on the fresh recording (Story, Cut, Look, Understand, Check, Sound, Post), and one clip''s page: its history line by line, its stages now, the five send-back seats' {
            foreach ($id in 'understand', 'story', 'cut', 'look', 'sound', 'check', 'post') { $p = Get-StPage $smtName $id ''; Test-SmtSame $p.Desk.Stage $id "desk $id"; if (-not @($p.Desk.Body).Count) { throw "desk $id is empty" } }
            $c1 = $smtRef.Clips[0]; $cp = Get-StClipPage $smtName ([string]$c1.Clip)
            Test-SmtSame @($cp.Timeline).Count @($c1.History).Count 'history lines'; Test-SmtSame @($cp.Now).Count 7 'stages now'
            Test-SmtSame (@($cp.Send.Seats | ForEach-Object { $_.Id }) -join ',') 'story,editor,designer,sound,gate' 'send-back seats'
            if ($null -ne (Get-StClipPage $smtName 'nope')) { throw 'a clip not on the list answered' }; if ($null -ne (Get-StPage 'nope' '' '')) { throw 'a recording not on the list answered' }
        }
        Check 'no middle dot, no slogan and no "quiet point" in anything the model gives for the fresh recording, though its records still carry the old words (rulings 6, 14, 16)' {
            $all = ($smtP | ConvertTo-Json -Depth 14) + (Get-StClipPage $smtName ([string]$smtRef.Clips[0].Clip) | ConvertTo-Json -Depth 14)
            foreach ($id in 'understand', 'story', 'cut', 'look', 'sound', 'check', 'post') { $all += ((Get-StPage $smtName $id '') | ConvertTo-Json -Depth 14) }
            if ($all.Contains([string][char]0xB7) -or $all.Contains('\u00b7')) { throw 'a middle dot' }
            foreach ($bad in 'Nobody has listened', 'nobody judged it', 'Nobody judged it', 'You post, not the app', 'quiet point', 'Ready for you') { if ($all.Contains($bad)) { throw "says '$bad'" } }
            $raw = [IO.File]::ReadAllText((Join-Path $smtDir 'clips.json')); $old = ([regex]::Matches($raw, 'nobody judged it|You post, not the app|Nobody has listened')).Count
            $script:smtOldCount = $old
        }
        Check 'Get-StDirSig names the notes files and the finished clips, and changes nothing' {
            $s = Get-StDirSig $smtDir; if (-not $s.Contains('clips.json=')) { throw $s }
            Test-SmtSame ((@(Get-ChildItem -LiteralPath $smtRecs -Recurse -File | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n")) $smtBefore 'the fresh recordings'
        }
        Write-Output "  measured: the fresh recording's clips.json carries $($script:smtOldCount) old phrases (nobody judged it / You post, not the app / Nobody has listened); none reaches the model's answers"
    }
} finally {
    foreach ($k in $smtWas.Keys) { [Environment]::SetEnvironmentVariable($k, $smtWas[$k]) }
    $script:SettingsFile = $smtWasSettings
    Remove-Item -LiteralPath $smtTmp -Recurse -Force -ErrorAction SilentlyContinue
}
if ($smtAlone) {
    Write-Output ''
    Write-Output "Stages model: $($script:pass) passed, $($script:fail) failed, $(@($script:skipNotes).Count) skipped"
    if ($script:fail) { exit 1 }
}
