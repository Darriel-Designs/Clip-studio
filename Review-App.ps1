# App review: Claude Opus looks at how Clip Studio has actually been used (what was kept, deleted, changed,
# asked for and failed) plus the notes collected so far, and writes feedback on how to make the app better.
# The result goes to Feedback\app-review.md, for the streamer to read and for whoever next works on the app.
# It changes nothing in the app by itself. ASCII-only source.
param([string]$ResultFile)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Claude-Picker.ps1')
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [app review] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Finish([bool]$ok, [string]$message, [string]$file = '') {
    $r = [pscustomobject]@{ ok = $ok; message = $message; file = $file }
    if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, ($r | ConvertTo-Json), $utf8) } else { $r | Format-List | Out-String | Write-Output }
    exit $(if ($ok) { 0 } else { 1 })
}

try {
    Initialize-Feedback
    $videos = [Environment]::GetFolderPath('MyVideos'); $hlRoot = Join-Path $videos 'Highlights'

    # ---------- evidence: what happened to the clips ----------
    $found = @(Get-ChildItem $hlRoot -Recurse -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\(Formatted|Vertical|CapCut|Posted|AI cuts)\\' })
    $made = @(Get-ChildItem $hlRoot -Recurse -File -Filter '*.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.DirectoryName -match '\\Formatted$' })
    $posted = @(Get-ChildItem (Join-Path $hlRoot 'Posted') -File -Filter '*.mp4' -ErrorAction SilentlyContinue)
    $metas = @()
    foreach ($f in @(Get-ChildItem $hlRoot -Recurse -File -Filter 'clips.json' -ErrorAction SilentlyContinue)) { try { $metas += @((Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    $status = @{}; foreach ($m in $metas) { $s = if ($m.status) { [string]$m.status } else { 'untouched' }; $status[$s] = 1 + [int]$status[$s] }
    $lead = @($metas | Where-Object { $_.leadAdded })
    $asks = @(); foreach ($m in $metas) { foreach ($c in @($m.changes | ForEach-Object { $_ })) { if ($c) { $asks += ($c | ConvertTo-Json -Compress -Depth 4) } } }
    $asks = @($asks | Select-Object -Last 40)
    $chats = @()
    foreach ($f in @(Get-ChildItem (Join-Path $env:TEMP 'clip-chat') -File -Filter '*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
        try { $h = @((Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }); $chats += "Clip: $($f.BaseName)`n" + (($h | Select-Object -Last 10 | ForEach-Object { "  $(if ($_.role -eq 'user') { 'Streamer' } else { 'Opus' }): $($_.text)" }) -join "`n") } catch { Add-SilentError $_ }
    }
    $log = @(Get-Content $LogFile -Tail 400 -ErrorAction SilentlyContinue | Where-Object { $_ -match 'FAILED|failed|skipped|could not|0 clips found|done -|Recycle Bin|start moved|not made|did not' } | Select-Object -Last 70)
    $settings = ''; try { $settings = Get-Content $script:SettingsFile -Raw } catch { Add-SilentError $_ }

    $evidence = @"
CLIP COUNTS
Found clips on disk now: $($found.Count). Made (edited) versions on disk now: $($made.Count). Saved as ready to post: $($posted.Count).
What the streamer did with found clips (from the notes kept per clip): $(($status.Keys | Sort-Object | ForEach-Object { "$_ = $($status[$_])" }) -join ', ').
Clips where the streamer had to pull in earlier footage with "Start 15 s earlier": $($lead.Count)$(if ($lead) { ' (seconds added: ' + (($lead | ForEach-Object { $_.leadAdded }) -join ', ') + ')' }).

THE STREAMER'S STANDING RULES SO FAR
$(if (@(Get-HouseRules)) { (Get-HouseRules | ForEach-Object { "- $_" }) -join "`n" } else { '(none yet)' })

IDEAS ALREADY NOTED (from chats and failed change requests)
$(if (@(Get-AppIdeas)) { (Get-AppIdeas | Select-Object -Last 60) -join "`n" } else { '(none yet)' })

RECENT "ASK FOR CHANGES" REQUESTS AND WHAT HAPPENED
$(if ($asks) { $asks -join "`n" } else { '(none yet)' })

RECENT CHATS ABOUT CLIPS
$(if ($chats) { $chats -join "`n`n" } else { '(none yet)' })

RECENT ACTIVITY LOG LINES (failures, skips, deletions, empty searches)
$(if ($log) { $log -join "`n" } else { '(nothing notable)' })

CURRENT SETTINGS (settings.json)
$settings
"@

    $system = @'
You are reviewing a small Windows app called Clip Studio for the one streamer who uses it and for the developer who maintains it. The streamer plays GTA 6 on a console, streams with Streamlabs, and uses the app to turn stream recordings into short vertical clips. You are given evidence of how the app has actually been used. Your job is honest, specific feedback on how to make the app better. Base every point on the evidence; if the evidence is thin, say so and give fewer points rather than padding.

What the app does today:
- After a stream, it searches the recording for loud moments and asks Claude to judge each one (keep or reject, where to start and end, where the payoff is, a headline). Kept moments are cut out as "found clips".
- Review clips tab: the streamer watches each found clip, writes a headline and story, marks the payoff, picks formats, then presses Make clip. They can also mark it "Not a clip", delete it, or pull in 15 more seconds from the start of the recording when the clip begins too late.
- Formats: Hook cut (tease, build-up, a re-hook line, payoff, short reaction), Gameplay, Story cut (camera on top), Fill, Fit. Captions are burned in, in a chosen style.
- Made clips tab: watch finished clips, save as ready to post, send to CapCut as an editable project (camera, gameplay and captions as separate pieces), delete, ask for changes in plain words (Claude maps the request to the clip's settings and remakes it), and chat with Claude Opus about a clip.
- Standing rules: plain-language rules the streamer has stated, which Claude follows when picking clips, chatting and making changes.
- The chat can make those changes itself, pull earlier footage from the recording, add punch-in zooms at chosen moments, fix caption words, and add a GTA-style WASTED ending. A My socials tab puts the streamer's handles with logos on clips.
- It cannot add other sound effects, music, transitions, or cut a piece out of the middle; those are left to CapCut.

Write for a reader who is not a programmer: plain words, no jargon. For each idea say what would change for the streamer, why the evidence points to it, and roughly how big a job it is (small: a setting or wording change; medium: a new button or step; large: a new capability). Rank ideas by how much they would help, best first. Also propose standing rules only where the evidence shows a repeated preference the streamer has not written down yet; they are suggestions for the streamer to accept, not facts. Do not suggest things the app already does.
'@
    $schema = @{ type = 'object'; additionalProperties = $false; required = @('summary', 'working_well', 'ideas', 'suggested_rules')
        properties = @{
            summary = @{ type = 'string' }
            working_well = @{ type = 'array'; items = @{ type = 'string' } }
            ideas = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('title', 'what_changes', 'evidence', 'size')
                properties = @{ title = @{ type = 'string' }; what_changes = @{ type = 'string' }; evidence = @{ type = 'string' }; size = @{ type = 'string'; enum = @('small', 'medium', 'large') } } } }
            suggested_rules = @{ type = 'array'; items = @{ type = 'string' } }
        } }

    $key = Get-AnthropicKey; $cli = $null
    if (-not $key) { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } }
    if (-not $key -and -not $cli) { Finish $false 'Claude is not connected. Connect it on the Home tab, then try again.' }

    $out = $null
    if ($cli) {
        $cliDir = Join-Path $env:TEMP ("clip-appreview-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $cliDir | Out-Null
        try {
            [IO.File]::WriteAllText((Join-Path $cliDir 'evidence.md'), $evidence, $utf8); [IO.File]::WriteAllText((Join-Path $cliDir 'brief.md'), $system, $utf8)
            $common = @('--output-format', 'json', '--json-schema', ($schema | ConvertTo-Json -Depth 20 -Compress), '--system-prompt-file', (Join-Path $cliDir 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
            $prompt = 'Read evidence.md in the current folder with the Read tool, then give your review, following your instructions.'
            $r = Invoke-ClaudeCli $cli (@('-p', $prompt, '--model', 'opus') + $common) $cliDir 600
            $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
            if (-not $j -or $j.is_error) { $r = Invoke-ClaudeCli $cli (@('-p', $prompt) + $common) $cliDir 600; $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ } }
            if (-not $j -or $j.is_error) { Finish $false ("Claude did not answer: " + ([string]$(if ($j) { $j.result } else { $r.Err + ' ' + $r.Out })).Trim()) }
            if ($j.structured_output) { $out = $j.structured_output } else { $txt = ([string]$j.result).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''; $out = $txt | ConvertFrom-Json }
        } finally { Remove-Item $cliDir -Recurse -Force -ErrorAction SilentlyContinue }
    } else {
        $body = @{ model = $script:ClaudeModel; max_tokens = 16000
                   system = $system + "`n`nAnswer with JSON only, with exactly these keys: summary (string), working_well (list of strings), ideas (list of objects with title, what_changes, evidence, size which is small, medium or large), suggested_rules (list of strings)."
                   messages = @(@{ role = 'user'; content = $evidence }) } | ConvertTo-Json -Depth 10
        $resp = $(if ($key -eq 'gateway') { Invoke-AiMessages $body 400 } else { Invoke-RestMethod -Method Post -Uri 'https://api.anthropic.com/v1/messages' -Headers @{ 'x-api-key' = $key; 'anthropic-version' = '2023-06-01' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 400 })
        if ([string]$resp.stop_reason -eq 'refusal') { Finish $false 'Claude declined to do the review. Try again later.' }
        $txt = ((@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join '').Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''
        $out = $txt | ConvertFrom-Json
    }
    if (-not $out) { Finish $false 'The review came back empty. Try again.' }

    $ideas = @($out.ideas | ForEach-Object { $_ }); $rules = @($out.suggested_rules | ForEach-Object { $_ }); $good = @($out.working_well | ForEach-Object { $_ })
    $md = New-Object Text.StringBuilder
    [void]$md.AppendLine("Clip Studio review by Claude Opus, $(Get-Date -Format 'yyyy-MM-dd HH:mm')"); [void]$md.AppendLine('')
    [void]$md.AppendLine([string]$out.summary); [void]$md.AppendLine('')
    if ($good) { [void]$md.AppendLine('WORKING WELL'); foreach ($g in $good) { [void]$md.AppendLine("- $g") }; [void]$md.AppendLine('') }
    [void]$md.AppendLine('IDEAS, BEST FIRST'); $n = 0
    foreach ($i in $ideas) { $n++; [void]$md.AppendLine("$n. $($i.title)  ($($i.size) job)"); [void]$md.AppendLine("   What changes: $($i.what_changes)"); [void]$md.AppendLine("   Why: $($i.evidence)"); [void]$md.AppendLine('') }
    if (-not $ideas) { [void]$md.AppendLine('(none this time)'); [void]$md.AppendLine('') }
    [void]$md.AppendLine('RULES YOU MIGHT ADD (copy a line into house-rules.txt to turn it on)')
    if ($rules) { foreach ($r2 in $rules) { [void]$md.AppendLine("- $r2") } } else { [void]$md.AppendLine('(none suggested)') }
    $file = Join-Path $script:FeedbackDir 'app-review.md'
    if (Test-Path $file) { Copy-Item $file (Join-Path $script:FeedbackDir ("app-review {0}.md" -f (Get-Item $file).LastWriteTime.ToString('yyyy-MM-dd HH-mm'))) -Force }
    [IO.File]::WriteAllText($file, $md.ToString(), $utf8)
    [IO.File]::WriteAllText((Join-Path $script:FeedbackDir 'app-review.json'), ($out | ConvertTo-Json -Depth 8), $utf8)
    Write-Log "review written: $($ideas.Count) ideas, $($rules.Count) suggested rules"
    Finish $true "Review done: $($ideas.Count) idea$(if ($ideas.Count -ne 1) { 's' }), $($rules.Count) suggested rule$(if ($rules.Count -ne 1) { 's' })." $file
} catch {
    Write-Log "failed: $($_.Exception.Message)"
    Finish $false "The review did not finish: $($_.Exception.Message)"
}
