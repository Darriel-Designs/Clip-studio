# Claude logins: more than one sign-in, the next one asked when one is out of usage (Common.ps1), and where that is
# said (the run's ledger, a clip's history, the Your AI page, the setup check). Run by Tests\Run-Tests.ps1, which
# dot-sources this file: it uses that file's Check, Equal, $root and $tmp, and the functions Stages-Tests.ps1 loaded.
# NO REAL CLAUDE IS EVER RUN HERE. The Claude tool is a stand-in made in the temp folder (a small script, written from
# the text below): it answers from files in the folder it is given as CLAUDE_CONFIG_DIR, and writes down which folder
# it was given. Every sign-in folder here is a made-up one in the temp folder; your own are never looked at.
# ASCII-only source.

Write-Output 'Claude logins (a stand-in Claude tool in the temp folder; nothing is sent anywhere):'
$lgT = Join-Path $tmp 'logins'; New-Item -ItemType Directory -Force $lgT | Out-Null
$lgHome = Join-Path $lgT 'home'; $lgA = Join-Path $lgHome '.claude-a'; $lgB = Join-Path $lgHome '.claude-b'; $lgU = Join-Path $lgT 'usual'
foreach ($d in $lgA, $lgB, $lgU, (Join-Path $lgHome '.claude'), (Join-Path $lgHome '.claude-empty'), (Join-Path $lgHome 'other')) { New-Item -ItemType Directory -Force $d | Out-Null }
$lgCanary = 'CANARY-NOT-A-REAL-SIGN-IN-' + [Guid]::NewGuid().ToString('N')
foreach ($d in $lgA, $lgB, (Join-Path $lgHome '.claude'), (Join-Path $lgHome 'other')) { [IO.File]::WriteAllText((Join-Path $d '.credentials.json'), $lgCanary) }
$lgRecord = Join-Path $lgT 'record.txt'
$lgOld = @{ exe = $env:CLIP_CLAUDE_EXE; home = $env:CLIP_LOGINS_HOME; state = $env:CLIP_LOGINS_STATE; fhome = $env:CLIPFAKE_HOME; frec = $env:CLIPFAKE_RECORD; key = $env:ANTHROPIC_API_KEY; leak = $env:CLAUDE_CODE_LEAK_TEST; set = $script:SettingsFile }
# The stand-in is a script (claude.cmd, which runs fake-claude.ps1): this PC's Application Control refuses a freshly made
# program, so a compiled one cannot be used. It answers from the files in its folder and writes down what it was given.
$lgSrc = @'
$dir = [string]$env:CLAUDE_CONFIG_DIR; $home2 = [string]$env:CLIPFAKE_HOME; $rec = [string]$env:CLIPFAKE_RECORD
$leak = @(Get-ChildItem env: | Where-Object { ($_.Name -like 'CLAUDE*' -and $_.Name -ne 'CLAUDE_CONFIG_DIR') -or $_.Name -like 'ANTHROPIC*' } | ForEach-Object { $_.Name }) -join ' '
$first = ''; if ($args.Count) { $first = [string]$args[0] }
if ($rec) { [IO.File]::AppendAllText($rec, "dir=$(if ($dir) { $dir } else { '(usual)' })|first=$first|leak=$leak`n") }
$where = if ($dir) { $dir } else { $home2 }; $auth = ($first -eq 'auth')
$f = Join-Path $where $(if ($auth) { 'fake-auth.txt' } else { 'fake-answer.txt' })
$text = if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) } elseif ($auth) { '{"loggedIn":false}' } else { '{"type":"result","is_error":true,"result":"no answer file"}' }
$sl = Join-Path $where 'fake-sleep.txt'; if (-not $auth -and (Test-Path -LiteralPath $sl)) { Start-Sleep -Milliseconds ([int]([IO.File]::ReadAllText($sl).Trim())) }
$bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($text); $o = [Console]::OpenStandardOutput(); $o.Write($bytes, 0, $bytes.Length); $o.Flush()
$code = 0; $ef = Join-Path $where 'fake-exit.txt'; if (-not $auth -and (Test-Path -LiteralPath $ef)) { $code = [int]([IO.File]::ReadAllText($ef).Trim()) }
exit $code
'@
$lgExe = Join-Path $lgT 'fake\claude.cmd'; New-Item -ItemType Directory -Force (Split-Path $lgExe) | Out-Null
[IO.File]::WriteAllText((Join-Path $lgT 'fake\fake-claude.ps1'), $lgSrc); [IO.File]::WriteAllText($lgExe, "@`"$(Get-ClipHostExe)`" -NoProfile -ExecutionPolicy Bypass -File `"%~dp0fake-claude.ps1`" %*`r`n")
# JOIN 3 (JUNIPER 11-29, a Mac: "a file name has not been provided"): off Windows a .cmd cannot start, so the stand-in is a shell script that starts the same PowerShell, made executable
if (-not (Test-ClipIsWindows)) {
    $lgFake = Join-Path $lgT 'fake'; [void](New-Item -ItemType Directory -Force $lgFake); [IO.File]::WriteAllText((Join-Path $lgFake 'fake-claude.ps1'), $lgSrc); $lgExe = Join-Path $lgFake 'claude'
    [IO.File]::WriteAllText($lgExe, "#!/bin/sh`nexec '$((Get-ClipHostExe) -replace "'", "'\''")' -NoProfile -ExecutionPolicy Bypass -File `"`$(dirname `"`$0`")/fake-claude.ps1`" `"`$@`"`n")
    [IO.File]::SetUnixFileMode($lgExe, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
}
$lgMade = (Test-Path $lgExe)
$dot = [string][char]0xB7
function Set-LgAnswer([string]$dir, [string]$text, [int]$exit = 0) { $u = New-Object Text.UTF8Encoding($false); [IO.File]::WriteAllText((Join-Path $dir 'fake-answer.txt'), $text, $u); if ($exit) { [IO.File]::WriteAllText((Join-Path $dir 'fake-exit.txt'), [string]$exit) } else { Remove-Item (Join-Path $dir 'fake-exit.txt') -ErrorAction SilentlyContinue } }
function Get-LgGood([string]$said = 'READY') { return ('{"type":"result","subtype":"success","is_error":false,"result":"' + $said + '","num_turns":1}') }
function Get-LgLimit([string]$when) { return ('{"type":"result","subtype":"success","is_error":true,"result":"You' + "'" + 've hit your Fable limit ' + $dot + ' resets ' + $when + '"}') }
function Get-LgRecord { if (Test-Path $lgRecord) { return @(Get-Content $lgRecord | Where-Object { $_ }) }; return @() }
function Reset-LgRecord { Remove-Item $lgRecord -ErrorAction SilentlyContinue }
function Set-LgLogins($list) { [IO.File]::WriteAllText($script:SettingsFile, (@{ aiPicks = $true; claudeLogins = @($list) } | ConvertTo-Json -Depth 5)) }
function Reset-LgState { Remove-Item $env:CLIP_LOGINS_STATE -ErrorAction SilentlyContinue }
$lgFuture = (Get-Date).Date.AddDays(2).AddHours(17); $lgWhen = $lgFuture.ToString('MMM d, h', [Globalization.CultureInfo]::InvariantCulture) + $lgFuture.ToString('tt', [Globalization.CultureInfo]::InvariantCulture).ToLowerInvariant()      # as the tool writes it: "Nov 25, 5pm"

try {
    $env:CLIP_LOGINS_HOME = $lgHome; $env:CLIP_LOGINS_STATE = Join-Path $lgT 'state.json'; $env:CLIPFAKE_HOME = $lgU; $env:CLIPFAKE_RECORD = $lgRecord
    $script:SettingsFile = Join-Path $lgT 'settings.json'; [IO.File]::WriteAllText($script:SettingsFile, '{}')
    Check 'the tests never touch your own sign-ins: every folder, the settings and the state file are in the temp folder' {
        foreach ($p in $lgHome, $env:CLIP_LOGINS_STATE, $script:SettingsFile, $lgA, $lgB) { if (-not ([string]$p).StartsWith((Get-ClipTempDir), [StringComparison]::OrdinalIgnoreCase)) { throw "outside the temp folder: $p" } }
        Equal (Get-ClaudeLoginsStateFile) $env:CLIP_LOGINS_STATE }
    Check 'with no list there is one login, the usual sign-in, as before' { $l = @(Get-ClaudeLogins); Equal $l.Count 1; Equal $l[0].folder ''; Equal $l[0].name 'Your Claude login'; Equal $l[0].on 'True' }
    Check 'the sign-ins found are the .claude folders with a sign-in file in them, and the file is never opened' {
        $locks = @(foreach ($d in $lgA, $lgB, (Join-Path $lgHome '.claude')) { [IO.File]::Open((Join-Path $d '.credentials.json'), 'Open', 'Read', 'None') })      # locked: a read would fail
        try { $f = @(Find-ClaudeSignInFolders) } finally { foreach ($k in $locks) { $k.Dispose() } }
        Equal (($f | ForEach-Object { $_.Name }) -join ',') '.claude,.claude-a,.claude-b'; Equal (@($f | Where-Object { $_.Usual }).Name) '.claude'
        Equal @(Find-ClaudeSignInFolders (Join-Path $lgT 'nowhere')).Count 0 }
    Check 'the setup check names the logins and the folders found, and nothing out of a sign-in file' {
        Set-LgLogins @(@{ name = 'Team A'; folder = $lgA; on = $true }, @{ name = 'Team B'; folder = $lgB; on = $false })
        $t = Get-ClaudeLoginSetupText; foreach ($w in "Team A ($lgA)", "Team B ($lgB, switched off)", '.claude-b') { if ($t.IndexOf($w) -lt 0) { throw "missing '$w': $t" } }; if ($t -match $lgCanary) { throw 'a sign-in file was read' }
        $s = [IO.File]::ReadAllText((Join-Path $root 'Check-Setup.ps1')); if ($s -notmatch 'Get-ClaudeLoginSetupText') { throw 'the setup check does not report the logins' } }
    Check 'the list keeps its order, names and switches; a folder listed twice is kept once; the other settings survive a save' {
        [IO.File]::WriteAllText($script:SettingsFile, '{"captions":false}')
        Save-ClaudeLogins @([pscustomobject]@{ name = 'Team B'; folder = "$lgB\"; on = $true }, [pscustomobject]@{ name = 'Team A'; folder = ''; on = $false }, [pscustomobject]@{ name = 'Again'; folder = $lgB; on = $true })
        $l = @(Get-ClaudeLogins); Equal (($l | ForEach-Object { "$($_.name)=$($_.on)" }) -join ',') 'Team B=True,Team A=False'; Equal $l[0].folder $lgB
        Equal (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).captions 'False' }
    Check 'two logins with the same name are refused, in plain words' { $err = ''; try { Save-ClaudeLogins @(@{ name = 'Team A'; folder = $lgA; on = $true }, @{ name = 'team a'; folder = $lgB; on = $true }) } catch { $err = $_.Exception.Message }; if ($err -notmatch 'Two logins are called') { throw "said: $err" } }

    Check 'the Claude tool''s own wording is read as out of usage, with its reset time (read from its program text, never from a live call)' {
        $now = [datetime]::new(2026, 11, 23, 14, 0, 0)
        $cases = @(
            @{ out = ('{"type":"result","is_error":true,"result":"You' + "'" + 've hit your Fable limit ' + $dot + ' resets Nov 25, 5pm"}'); want = '2026-11-25 17:00 True' },
            @{ out = '{"type":"result","is_error":true,"result":"You''ve hit your session limit. It resets 7pm."}'; want = '2026-11-23 19:00 True' },
            @{ out = ('{"is_error":true,"result":"You' + "'" + 've hit your weekly limit ' + $dot + ' resets Tue 5pm (America/Chicago)"}'); want = '2026-11-24 17:00 True' },
            @{ out = ('{"is_error":true,"result":"You' + "'" + 've hit your fast limit ' + $dot + ' resets in 2h 5m"}'); want = '2026-11-23 16:05 True' },
            @{ out = '{"is_error":true,"api_error_status":429,"result":"API Error: Rate limited","api_error_params":{"rate_limit_info":{"status":"rejected","resetsAt":1795600800}}}'; want = ([datetime]::new(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc).AddSeconds(1795600800).ToLocalTime().ToString('yyyy-MM-dd HH:mm') + ' True') },
            @{ out = '{"is_error":true,"api_error_code":"usage_limit_reached","result":"You''re out of usage credits"}'; want = '2026-11-23 15:00 False' },
            @{ err = 'Claude AI usage limit reached|1795600800'; want = ([datetime]::new(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc).AddSeconds(1795600800).ToLocalTime().ToString('yyyy-MM-dd HH:mm') + ' True') },
            @{ err = 'API Error: 429 {"type":"error","error":{"type":"rate_limit_error","message":"rate limited"}}'; want = '2026-11-23 14:10 False' })
        foreach ($k in $cases) { $h = Get-ClaudeLimitHit ([pscustomobject]@{ ExitCode = 1; Out = [string]$k.out; Err = [string]$k.err; TimedOut = $false }) $now; if (-not $h) { throw "not read as out: $($k.out)$($k.err)" }; Equal "$($h.Until.ToString('yyyy-MM-dd HH:mm')) $($h.UntilKnown)" $k.want } }
    Check 'an answer, a bad answer and a timeout are NOT read as out of usage (so they are never sent again through another login)' {
        $now = Get-Date
        foreach ($r in @([pscustomobject]@{ ExitCode = 0; Out = '{"type":"result","is_error":false,"result":"You''ve hit your limit, he said"}'; Err = ''; TimedOut = $false },
                          [pscustomobject]@{ ExitCode = 1; Out = '{"type":"result","is_error":true,"result":"The answer did not match the schema"}'; Err = ''; TimedOut = $false },
                          [pscustomobject]@{ ExitCode = 1; Out = ''; Err = 'Not logged in. Please run /login'; TimedOut = $false },
                          [pscustomobject]@{ ExitCode = -1; Out = ''; Err = 'You''ve hit your Fable limit'; TimedOut = $true })) { if (Get-ClaudeLimitHit $r $now) { throw "read as out: $($r.Out)$($r.Err)" } } }
    Check 'a reset time is read the ways the Claude tool writes it, as the PC''s own time' {
        $now = [datetime]::new(2026, 11, 23, 14, 0, 0)
        foreach ($p in @(@('Nov 25, 5pm', '2026-11-25 17:00'), @('5:30 PM', '2026-11-23 17:30'), @('1pm', '2026-11-24 13:00'), @('25 Nov', '2026-11-25 00:00'), @('Jan 2, 9am', '2027-01-02 09:00'), @('in 45m', '2026-11-23 14:45'), @('2026-11-25 17:00', '2026-11-25 17:00'))) { Equal (ConvertFrom-ClaudeResetText $p[0] $now).ToString('yyyy-MM-dd HH:mm') $p[1] }
        if ($null -ne (ConvertFrom-ClaudeResetText 'soon' $now)) { throw 'a word with no time was read as a time' }
        Equal (Format-ClaudeLoginWhen ([datetime]::new(2026, 11, 24, 17, 0, 0)) $now) 'Tue 5 pm'; Equal (Format-ClaudeLoginWhen ([datetime]::new(2026, 11, 24, 17, 30, 0)) $now) 'Tue 5:30 pm'; Equal (Format-ClaudeLoginWhen ([datetime]::new(2026, 12, 25, 9, 0, 0)) $now) '25 Dec 9 am' }

    if (-not $lgMade) { Skip 'the switch between logins was not run: the stand-in Claude tool could not be made on this PC' }
    else {
        $env:CLIP_CLAUDE_EXE = $lgExe
        $lgArgs = @('-p', 'Read request.md and answer.', '--output-format', 'json', '--no-session-persistence')
        Check 'the stand-in is what the app runs: the tests point it there, and never at the real Claude tool' { Equal (Get-ClaudeCli) $lgExe }
        Check 'THE SWITCH: Team A answers "limit hit", so it is marked out until its reset and the same call goes through Team B' {
            Reset-LgState; Reset-LgRecord; Set-LgLogins @(@{ name = 'Team A'; folder = $lgA; on = $true }, @{ name = 'Team B'; folder = $lgB; on = $true })
            Set-LgAnswer $lgA (Get-LgLimit $lgWhen) 1; Set-LgAnswer $lgB (Get-LgGood)
            $env:ANTHROPIC_API_KEY = 'not-a-key'; $env:CLAUDE_CODE_LEAK_TEST = '1'
            $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30
            Equal ($r.Out | ConvertFrom-Json).result 'READY'; Equal $r.Login 'Team B'
            $rec = @(Get-LgRecord); Equal $rec.Count 2; Equal $rec[0] "dir=$lgA|first=-p|leak="; Equal $rec[1] "dir=$lgB|first=-p|leak="
            $st = @(Get-ClaudeLoginStates); Equal $st[0].State 'out'; Equal $st[0].OutUntil.ToString('s') $lgFuture.ToString('s'); Equal $st[1].State 'ready'; if (-not $st[1].LastUsed) { throw 'Team B has no last used' }
            Equal $r.Switch "Team A was out until $(Format-ClaudeLoginWhen $lgFuture), so Team B was used."; Equal $script:ClaudeLoginLast.Name 'Team B' }
        Check 'every other CLAUDE and ANTHROPIC setting is kept from the tool; only the chosen login''s folder is given' { try { foreach ($l in Get-LgRecord) { if ($l -notmatch '\|leak=$') { throw $l } } } finally { $env:ANTHROPIC_API_KEY = $lgOld.key; $env:CLAUDE_CODE_LEAK_TEST = $lgOld.leak } }
        Check 'a login marked out is passed over until its reset time: the next call goes straight to Team B' {
            Reset-LgRecord; $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30; Equal $r.Login 'Team B'; $rec = @(Get-LgRecord); Equal $rec.Count 1; Equal $rec[0] "dir=$lgB|first=-p|leak=" }
        Check 'once its reset time has passed, Team A is asked first again' {
            Set-ClaudeLoginState (Get-ClaudeLoginKey $lgA) @{ outUntil = (Get-Date).AddMinutes(-1).ToString('s') }; Set-LgAnswer $lgA (Get-LgGood 'FROM A')
            Reset-LgRecord; $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30; Equal $r.Login 'Team A'; Equal $r.Switch ''; Equal @(Get-LgRecord).Count 1; Equal ($r.Out | ConvertFrom-Json).result 'FROM A' }
        Check 'a bad answer is NEVER sent again through another login (that would spend twice)' {
            Reset-LgState; Set-LgAnswer $lgA '{"type":"result","is_error":true,"result":"The answer did not match the schema"}' 1
            Reset-LgRecord; $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30; $rec = @(Get-LgRecord); Equal $rec.Count 1; Equal $rec[0] "dir=$lgA|first=-p|leak="; Equal $r.Login 'Team A'; Equal (@(Get-ClaudeLoginStates)[0].State) 'ready' }
        Check 'a timeout is NEVER sent again through another login' {
            Reset-LgState; Set-LgAnswer $lgA (Get-LgGood); [IO.File]::WriteAllText((Join-Path $lgA 'fake-sleep.txt'), '4000')
            try { Reset-LgRecord; $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 1; if (-not $r.TimedOut) { throw 'it did not time out' }; Equal @(Get-LgRecord).Count 1 } finally { Remove-Item (Join-Path $lgA 'fake-sleep.txt') -ErrorAction SilentlyContinue } }
        Check 'every login out: no call is made at all, and it fails as before, naming each login and when it is back' {
            Reset-LgState; Set-LgAnswer $lgA (Get-LgLimit $lgWhen) 1; Set-LgAnswer $lgB (Get-LgLimit '9am') 1
            Reset-LgRecord; $r1 = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30; Equal @(Get-LgRecord).Count 2; Equal $r1.AllOut 'True'
            Reset-LgRecord; $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30; Equal @(Get-LgRecord).Count 0
            $j = $r.Out | ConvertFrom-Json; Equal $j.is_error 'True'; if ($j.result -notmatch '^Every Claude login is out of usage: Team A is back .+; Team B is back .+\.$') { throw $j.result }; Equal $r.Err $j.result }
        Check 'a login that is switched off is never asked; the usual sign-in is run with no folder given' {
            Reset-LgState; Set-LgLogins @(@{ name = 'Team A'; folder = $lgA; on = $false }, @{ name = 'Home'; folder = ''; on = $true }); Set-LgAnswer $lgU (Get-LgGood 'USUAL')
            Reset-LgRecord; $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30; Equal $r.Login 'Home'; $rec = @(Get-LgRecord); Equal $rec.Count 1; Equal $rec[0] 'dir=(usual)|first=-p|leak=' }
        Check 'a login whose folder is gone is passed over and said, and never run' {
            Reset-LgState; Set-LgLogins @(@{ name = 'Gone'; folder = (Join-Path $lgT 'not-there'); on = $true }, @{ name = 'Team B'; folder = $lgB; on = $true }); Set-LgAnswer $lgB (Get-LgGood)
            Reset-LgRecord; $r = Invoke-ClaudeCli $lgExe $lgArgs $lgT 30; Equal $r.Login 'Team B'; Equal @(Get-LgRecord).Count 1; Equal (@(Get-ClaudeLoginStates)[0].State) 'missing' }
        Check 'the sign-in check the app makes goes to the first login in use, and "Check sign-in" asks about one folder only' {
            Reset-LgState; Set-LgLogins @(@{ name = 'Team A'; folder = $lgA; on = $true }, @{ name = 'Team B'; folder = $lgB; on = $true })
            [IO.File]::WriteAllText((Join-Path $lgB 'fake-auth.txt'), '{"loggedIn":true,"authMethod":"claude.ai"}'); Set-ClaudeLoginState (Get-ClaudeLoginKey $lgA) @{ outUntil = $lgFuture.ToString('s') }
            Reset-LgRecord; $s = Get-ClaudeCliStatus; Equal $s.LoggedIn 'True'; Equal @(Get-LgRecord)[0] "dir=$lgB|first=auth|leak="
            Reset-LgRecord; $t = Test-ClaudeLoginSignIn $lgA; Equal $t.LoggedIn 'False'; Equal @(Get-LgRecord)[0] "dir=$lgA|first=auth|leak="
            if ($t.Said -notmatch [regex]::Escape("set CLAUDE_CONFIG_DIR=$lgA then claude, then /login")) { throw $t.Said }
            Equal (Test-ClaudeLoginSignIn $lgB).Said 'Signed in (claude.ai).' }
        Check 'Claude through the login (the AI seats'' route) switches the same way: Team A out, the answer comes through Team B' {
            Reset-LgState; Set-LgAnswer $lgA (Get-LgLimit $lgWhen) 1; Set-LgAnswer $lgB (Get-LgGood 'SEAT ANSWER'); [IO.File]::WriteAllText((Join-Path $lgA 'fake-auth.txt'), '{"loggedIn":true,"authMethod":"claude.ai"}')
            Reset-LgRecord; $a = Invoke-AiSeat ([pscustomobject]@{ kind = 'claude-login'; name = 'Claude' }) 'Say READY.' @(@{ role = 'user'; content = 'Are you there?' }) 30
            Equal $a 'SEAT ANSWER'; $rec = @(Get-LgRecord | Where-Object { $_ -match 'first=-p' }); Equal $rec.Count 2; if ($rec[0] -notmatch [regex]::Escape($lgA) -or $rec[1] -notmatch [regex]::Escape($lgB)) { throw ($rec -join ' / ') } }
        Check 'drawing the Your AI page asks the Claude tool nothing (Check sign-in runs only when pressed)' {
            Reset-LgRecord; $png = Join-Path $lgT 'ai.png'
            $out = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Clip-Ai.ps1') -Preview $png 2>&1 | Out-String
            if (-not (Test-Path $png)) { throw "no picture: $out" }; Equal @(Get-LgRecord).Count 0
            $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Ai.ps1')); if (@([regex]::Matches($t, 'Test-ClaudeLoginSignIn')).Count -ne 1 -or $t -notmatch '(?s)\$chk\.Add_Click\(\{.{0,400}?\$res = Test-ClaudeLoginSignIn') { throw 'Check sign-in is run somewhere other than its button' }
            if ($t -match 'Get-ClaudeCliStatus|Invoke-ClaudeCli') { throw 'the page asks the Claude tool on its own' } }
    }
    Check 'the run''s ledger names the login a call went through, and a switch' {
        $d = Join-Path $lgT 'led'; New-Item -ItemType Directory -Force $d | Out-Null
        Add-CrewLedgerCall $d 'story' 'answered' 'your Claude plan, through Team B' 80 5 '' 'Team B' 'Team A was out until Tue 5 pm, so Team B was used.' -NewRun
        $l = Get-CrewRunLedger $d; Equal $l.Login 'Team B'; Equal ($l.Switches -join '|') 'Team A was out until Tue 5 pm, so Team B was used.'; Equal $l.On 'your Claude plan, through Team B'
        $j = Get-Content (Join-Path $d 'seats.json') -Raw | ConvertFrom-Json; Equal $j.calls[0].login 'Team B'
        $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($t -notmatch '\(\[string\]\$crewCall\.Login\) \(\[string\]\$crewCall\.Switch\) -NewRun') { throw 'the finder does not write the login into the ledger' }
        $t = [IO.File]::ReadAllText((Join-Path $root 'Claude-Picker.ps1')); if ($t -notmatch '\$script:JudgeSent\.Route = "your Claude plan, through \$\(\$script:JudgeSent\.Login\)"' -or $t -notmatch 'aiLogin -NotePropertyValue \$script:JudgeSent\.Login') { throw 'the judge does not keep which login it went through' } }
    Check 'a clip''s history says which login the AI''s call went through ("Story writer, the AI, through Team B") and the switch' {
        $cl = New-StClip; $cl.moment.decidedBy = 'the AI'; $cl.moment | Add-Member -NotePropertyName aiLogin -NotePropertyValue 'Team B'; $cl.moment | Add-Member -NotePropertyName aiSwitch -NotePropertyValue 'Team A was out until Tue 5 pm, so Team B was used.'
        $ln = @((Get-ClipStageRecord $cl $stU).lines); $s = @($ln | Where-Object { $_.key -eq 'story' })[0]; Equal $s.who 'the AI'; if ($s.why -notmatch '^Story writer, the AI, through Team B\.') { throw $s.why }
        $w = @($ln | Where-Object { $_.key -eq 'story:login' }); Equal $w.Count 1; Equal $w[0].what 'Team A was out until Tue 5 pm, so Team B was used.'
        $c2 = New-StClip; $c2.moment = $null; $c2.source = 'opus'; $c2 | Add-Member -NotePropertyName aiLogin -NotePropertyValue 'Team A'; $s2 = @((Get-ClipStageRecord $c2 $null).lines | Where-Object { $_.key -eq 'story' })[0]; if ($s2.why -notmatch '^Story writer, the AI, through Team A\.') { throw $s2.why }
        Equal @((Get-ClipStageRecord (New-StClip) $stU).lines | Where-Object { $_.key -eq 'story:login' -or $_.why -match 'through' }).Count 0 }
    Check 'This run shows the logins as they stand, read from files only' { $t = [IO.File]::ReadAllText((Join-Path $root 'Seat-Desk.ps1')); if ($t -notmatch 'Get-ClaudeLoginStates' -or $t -notmatch "Add-Fact \`$p 'Claude login used'") { throw 'This run does not show the logins' } }
    Check 'the example settings carry a neutral example: no name of anybody, and the second login switched off' {
        $e = Get-Content (Join-Path $root 'settings.example.json') -Raw | ConvertFrom-Json; Equal (($e.claudeLogins | ForEach-Object { $_.name }) -join ',') 'First login,Second login'; Equal $e.claudeLogins[1].on 'False'
        if ($e.claudeLogins[1].folder -notmatch '\\Users\\you\\') { throw $e.claudeLogins[1].folder } }
} finally {
    $env:CLIP_CLAUDE_EXE = $lgOld.exe; $env:CLIP_LOGINS_HOME = $lgOld.home; $env:CLIP_LOGINS_STATE = $lgOld.state; $env:CLIPFAKE_HOME = $lgOld.fhome; $env:CLIPFAKE_RECORD = $lgOld.frec
    $env:ANTHROPIC_API_KEY = $lgOld.key; $env:CLAUDE_CODE_LEAK_TEST = $lgOld.leak; $script:SettingsFile = $lgOld.set; $script:ClaudeLoginLast = $null
}
