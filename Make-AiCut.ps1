# AI's cut: Claude Opus edits one found moment by its own judgement, with every tool the app has, and no request from you.
#   1. The moment gets a private copy under "AI cuts" next to the found clips, with settings of its own, so nothing the
#      AI decides here can change your other versions of the same moment.
#   2. Opus reads what is said and looks at twelve frames, then decides everything: headline, where the clip starts and
#      ends, whether to open on a tease, what to cut out, which layout is on screen when, zooms, sounds, the ending.
#      The formats you ticked and the usual hook structure are given to it as guidance, not as rules.
#   3. The clip is made (Convert-Clip.ps1 does the editing) and shows in the Library, under Finished, as "AI's cut".
#   4. Anything it wanted to do but has no tool for is sent to the builder's inbox (Feedback\app-ideas.txt).
# ASCII-only source.
param([Parameter(Mandatory = $true)][string]$Path, [string]$Formats = '', [double]$PeakOffset = -1, [string]$SettingsOverride,
      [string]$ResultFile, [string]$PlanFile, [switch]$Quiet,
      [string]$StopFile = '')      # Cancel: when this file appears the AI's cut stops (Claude and the make end too), says so in the result and exits 3 (Jobs.ps1)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Claude-Picker.ps1')
. (Join-Path $PSScriptRoot 'Clip-Record.ps1')      # the clip machine: every clip has a record; an approved clip is never re-made without his word
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the stop file, the progress file and the sounds folder
Start-ClipStopWatch $StopFile
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [ai cut] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Finish([bool]$ok, [string]$summary, [string]$file = '') {
    if ($ResultFile) { try { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json ([ordered]@{ ok = $ok; summary = $summary; file = $file })), $utf8) } catch { Add-SilentError $_ } }
    if (-not $Quiet) { $summary }
    Remove-ClipJobFile
    exit $(if ($ok) { 0 } else { 1 })
}
function Stop-AiCutIfAsked {
    if (-not (Test-ClipStop)) { return }
    $said = Get-ClipCancelledSaid "the AI's cut"; Write-Log "$([IO.Path]::GetFileName($Path)): $said"
    if ($ResultFile) { try { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json ([ordered]@{ ok = $false; summary = $said; file = ''; cancelled = $true })), $utf8) } catch { Add-SilentError $_ } }
    if (-not $Quiet) { $said }
    Remove-ClipJobFile; exit $script:ClipCancelledCode
}

try {
    $found = Get-Item -LiteralPath $Path
    $base = $found.BaseName
    Set-ClipJobFile 'starting' 0 "The AI's cut of $($found.Name)." 'aicut' $found.FullName
    $aiDir = if ((Split-Path $found.DirectoryName -Leaf) -eq 'AI cuts') { $found.DirectoryName } else { Join-Path $found.DirectoryName 'AI cuts' }
    $srcDir = if ($aiDir -eq $found.DirectoryName) { Split-Path $aiDir } else { $found.DirectoryName }
    New-Item -ItemType Directory -Force $aiDir | Out-Null
    $clipPath = Join-Path $aiDir $found.Name

    function Read-From([string]$dir) { $f = Join-Path $dir 'clips.json'; if (Test-Path $f) { try { return @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }; return @() }
    $srcMeta = Read-From $srcDir | Where-Object { $_.clip -eq $base } | Select-Object -First 1
    function S([string]$k) { if ($srcMeta -and $srcMeta.PSObject.Properties[$k]) { return $srcMeta.$k }; return $null }

    # ---------- 1. the private copy ----------
    $ffmpeg = Get-ClipFfmpeg; $probe = Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')
    $tagNow = '9x16'; try { $tg = ([string](Get-Content $(if ($SettingsOverride -and (Test-Path $SettingsOverride)) { $SettingsOverride } else { $script:SettingsFile }) -Raw | ConvertFrom-Json).ratio) -replace ':', 'x'; if ($tg) { $tagNow = $tg } } catch { Add-SilentError $_ }
    $outFile = Join-Path (Join-Path $aiDir 'Formatted') "$base mix $tagNow.mp4"
    if (-not (Test-ClipFileFree $outFile)) { Finish $false 'The AI''s cut of this moment is open somewhere (the player, the editor or CapCut). Close it and try again.' }
    if ($found.FullName -ne $clipPath) {
        $fresh = (Test-Path $clipPath) -and ((Get-Item $clipPath).Length -eq $found.Length) -and ((Get-Item $clipPath).LastWriteTimeUtc -eq $found.LastWriteTimeUtc)
        if (-not $fresh) {
            Remove-Item $clipPath -Force -ErrorAction SilentlyContinue
            try { New-Item -ItemType HardLink -Path $clipPath -Target $found.FullName -ErrorAction Stop | Out-Null } catch { Copy-Item -LiteralPath $found.FullName -Destination $clipPath -Force }
        }
    }
    $clip = Get-Item -LiteralPath $clipPath
    $dur = 0.0; try { $dur = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
    if ($dur -lt 6) { Finish $false 'This found clip is too short to cut.' }
    $payoff0 = if ($PeakOffset -ge 0) { $PeakOffset } elseif ($null -ne (S 'payoff')) { [double](S 'payoff') } else { [Math]::Min(30.0, $dur / 2) }

    # ---------- 2. the plan ----------
    $soundDir = Get-ClipSoundsDir
    $soundFiles = @(Get-ChildItem $soundDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(mp3|wav|m4a|ogg)$' -and $_.BaseName -ne 'wasted' } | ForEach-Object Name)
    $plan = $null; $how = ''
    Set-ClipJobFile 'planning' 10 "Claude is planning the AI's cut of $($found.Name)."
    if ($PlanFile -and (Test-Path $PlanFile)) { $plan = Get-Content $PlanFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson; $how = 'a plan handed in' }
    else {
        $key = Get-AnthropicKey; $cli = $null
        if (-not $key) { try { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } } catch { Add-SilentError $_ } }
        if (-not $key -and -not $cli) { Finish $false 'The AI''s cut needs Claude. Sign in on the Settings tab first.' }
        $ticked = @($Formats -split '[,; ]+' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
        $segs = @(); try { if (Test-CaptionSupport) { $segs = @(Get-SpeechSegments $clip.FullName 0 ([int][Math]::Ceiling($dur))) } } catch { Add-SilentError $_ }
        $lines = if ($segs) { ($segs | ForEach-Object { '[{0,5:0.0}-{1,5:0.0}] {2}' -f $_.Start, $_.End, $_.Text }) -join "`n" } else { '(no speech found)' }
        $system = @"
You are the editor of one short vertical clip (TikTok, Shorts, Reels) cut from a game stream. Nobody has asked you for anything specific. Make the best clip you can from this moment by your own judgement: the version you would be proud to post. A viewer who has never seen this streamer should understand it, feel something, and watch to the end.

You have a free hand. The guidance below is what usually works and what this streamer tends to like; it is direction, not a set of rules. When the moment is better told another way, tell it that way. Do not make a safe, average clip to satisfy a checklist. Prefer one clear idea done well over a little of everything, and leave out any effect that does not earn its place.

How to think:
- Find the story first: what is the set-up, what is the turn, where is the payoff, what is the reaction. Decide what the clip is ABOUT in one sentence before you choose anything.
- Cut everything that does not serve it: dead air, repeats, side talk, a slow walk. Short and tight beats long and complete. Most good clips from a moment like this are 12 to 35 seconds, but use the length the story needs.
- Start where the story starts, not where the recording happens to start. End on the strongest beat (the payoff or the reaction to it), not on trailing talk.
- Guidance on shape: opening on a two second glimpse of what is coming, then the build-up, then the payoff late in the clip usually holds viewers. Use it when it fits. If the moment is funnier or clearer played straight, play it straight.
- Guidance on layout: the streamer's face matters for talk and reactions; the game full screen matters for action and for the big moment. Change layout on a beat, not at random.
- A zoom is emphasis. One or two that land exactly on the moment are worth more than many.

Your tools (times are seconds into the source clip, the same clock as the transcript):
- headline: the text on screen at the start. Under 60 characters, written like a TikTok caption. It must make someone want to see what happens and must not give the outcome away.
- structure: "hook" opens on the tease and plays build-up, a short re-hook line, payoff, reaction. "straight" plays the clip from your start to your end with no tease.
- open_on_tease: with structure hook, true shows a two second glimpse from just before the payoff first; false goes straight into the build-up.
- rehook: with structure hook, a few words shown just before the payoff. Null for none.
- payoff: the second the big moment happens. You are given the tool's guess; correct it if the transcript or frames show it is elsewhere.
- start_second and end_second: exactly where the finished clip starts and ends. Between 0 and the clip length. With structure hook the start must be at least 2 seconds before the payoff and the payoff should be at least 8 seconds into the source clip; if it is not, use straight.
- cuts: sections to cut OUT of the inside of the clip, each with from and to. Picture and sound go together and the clip closes up. Cut on the gaps between lines, never inside a word, and never across the payoff. An empty list for none.
- shots: which layout is on screen when, as a list covering your whole clip with no overlaps, each with from, to and layout. gameplay = the streamer's camera across the top with the game below. fill = the game full screen, cropped to the middle. fit = the whole wide picture shown small with blurred bars, for when the edge of the screen matters.
- zooms: punch-ins, each with at (when it starts), seconds (how long it holds, 0.4 to 8), amount (1.1 subtle, 1.3 normal, 1.6 strong, 2.5 at most) and target (game, face or all). Captions do not zoom. An empty list for none.
- sounds: sound effects from the streamer's own library, each with at, file (a file name exactly as listed in the request) and volume (0.4 quiet, 0.8 normal, 1.3 loud). An empty list if the library is empty or nothing fits.
- ending: "none", or "wasted" for a GTA-style death screen (the last frame freezes grey with red WASTED text and a low hit). Only when the clip really ends on the streamer dying or failing hard in a way that joke fits.
- note: two or three plain sentences for the streamer: what the clip is about, and the main choices you made and why.
- wishes: things you would have done to make this clip better but have no tool for (a freeze frame, a speed ramp, slow motion, a sound you do not have, text pointing at something, a split screen, music). One plain sentence each, saying exactly what and at which second. These go to the person who builds the tool and to a second editor who can do more, so be specific. An empty list if you had everything you needed.

You cannot play the video. You have the transcript with times, the reason the moment was picked, and one image of twelve frames spread evenly through the source clip, read left to right, top to bottom. The frames are the wide stream picture: the game with the streamer's camera in a corner. Look at them for what is actually on screen at each stage.
"@
        $house = ''; try { $house = Get-HouseRulesText } catch { Add-SilentError $_ }
        if ($house) { $system += "`n" + $house + "`nThese are the streamer's standing preferences. Follow them unless doing so would clearly make this clip worse.`n" }
        $step = $dur / 12.0
        $request = "Source clip length: $($dur.ToString('0.0', $inv)) seconds. The twelve frames are at about seconds $((0..11 | ForEach-Object { ($_ * $step + $step / 2).ToString('0', $inv) }) -join ', ').`nThe tool's guess for the payoff: second $($payoff0.ToString('0.0', $inv)).`nHeadline the tool wrote (yours to replace): $([string](S 'title'))`nWhy the moment was picked: $([string]$(if (S 'why') { S 'why' } else { S 'reason' }))`nThe streamer's note on the story: $([string](S 'story'))`nFormats the streamer ticked for this clip (a hint about what they like, not a limit): $(if ($ticked) { $ticked -join ', ' } else { 'none ticked' })`nSeparate audio tracks (mic and game on their own): $(if ((Get-AudioTrackCount $clip.FullName) -ge 3) { 'yes' } else { 'no, one mixed track' })`nSound effects in the streamer's library: $(if ($soundFiles) { $soundFiles -join ', ' } else { 'none yet' })`n`nTranscript of the source clip (seconds):`n$lines"
        $num = @{ type = 'number' }; $numN = @{ type = @('number', 'null') }; $strN = @{ type = @('string', 'null') }
        $schema = @{ type = 'object'; additionalProperties = $false
            required = @('headline', 'structure', 'open_on_tease', 'rehook', 'payoff', 'start_second', 'end_second', 'cuts', 'shots', 'zooms', 'sounds', 'ending', 'note', 'wishes')
            properties = @{ headline = @{ type = 'string' }; structure = @{ type = 'string'; enum = @('hook', 'straight') }; open_on_tease = @{ type = 'boolean' }; rehook = $strN; payoff = $num; start_second = $num; end_second = $num
                cuts = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('from', 'to'); properties = @{ from = $num; to = $num } } }
                shots = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('from', 'to', 'layout'); properties = @{ from = $num; to = $num; layout = @{ type = 'string'; enum = @('gameplay', 'fill', 'fit') } } } }
                zooms = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('at', 'seconds', 'amount', 'target'); properties = @{ at = $num; seconds = $num; amount = $num; target = @{ type = 'string'; enum = @('game', 'face', 'all') } } } }
                sounds = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('at', 'file', 'volume'); properties = @{ at = $num; file = @{ type = 'string' }; volume = $num } } }
                ending = @{ type = 'string'; enum = @('none', 'wasted') }; note = @{ type = 'string' }; wishes = @{ type = 'array'; items = @{ type = 'string' } } } }
        $work = Join-Path (Get-ClipTempDir) ("clip-aicut-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $work | Out-Null
        try {
            $sheet = Join-Path $work 'frames.jpg'
            [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ($step / 2).ToString('0.###', $inv), '-i', $clip.FullName, '-vf', "fps=$((12.0 / $dur).ToString('0.####', $inv)),scale=-2:300,tile=4x3", '-frames:v', '1', '-update', '1', '-q:v', '4', $sheet) 'Normal')
            $hasSheet = Test-Path $sheet
            if ($cli) {
                [IO.File]::WriteAllText((Join-Path $work 'request.md'), $request, $utf8); [IO.File]::WriteAllText((Join-Path $work 'brief.md'), $system, $utf8)
                $prompt = "Read request.md $(if ($hasSheet) { 'and frames.jpg (twelve frames from the clip) ' })in the current folder with the Read tool, then give your edit, following your instructions."
                $common = @('--output-format', 'json', '--json-schema', ($schema | ConvertTo-Json -Depth 20 -Compress), '--system-prompt-file', (Join-Path $work 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
                $r = Invoke-ClaudeCli $cli (@('-p', $prompt, '--model', 'opus') + $common) $work 420
                $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
                if (-not $j -or $j.is_error) { $r = Invoke-ClaudeCli $cli (@('-p', $prompt) + $common) $work 420; $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ } }
                if ($j -and -not $j.is_error) { if ($j.structured_output) { $plan = $j.structured_output } else { $plan = (([string]$j.result).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', '') | ConvertFrom-Json } }
                else { Write-Log "$base : Claude did not answer ($(([string]$r.Err).Trim()))" }
                $how = 'Claude (your Claude login)'
            } else {
                $content = @(); if ($hasSheet) { $content += @{ type = 'image'; source = @{ type = 'base64'; media_type = 'image/jpeg'; data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sheet)) } } }
                $content += @{ type = 'text'; text = $request }
                $body = @{ model = $script:ClaudeModel; max_tokens = 8000; system = $system + "`n`nAnswer with JSON only, one object with exactly these fields: " + ($schema.required -join ', ') + '.'; messages = @(@{ role = 'user'; content = $content }) } | ConvertTo-Json -Depth 12
                $resp = $(if ($key -eq 'gateway') { Invoke-AiMessages $body 300 } else { Invoke-RestMethod -Method Post -Uri 'https://api.anthropic.com/v1/messages' -Headers @{ 'x-api-key' = $key; 'anthropic-version' = '2023-06-01' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 300 })
                if ([string]$resp.stop_reason -ne 'refusal') { $plan = (((@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join '').Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', '') | ConvertFrom-Json }
                $how = 'Claude (your API key)'
            }
        } finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
        Stop-AiCutIfAsked
        if (-not $plan) { Finish $false 'Claude did not come back with an edit. Nothing was made. Try again in a minute.' }
    }

    # ---------- 3. tidy the plan: keep what the AI chose, only fix what would break the make ----------
    $said = @()
    $start = [Math]::Round([Math]::Max(0.0, [Math]::Min($dur - 5, [double]$plan.start_second)), 2)
    $end = [Math]::Round([Math]::Max($start + 5, [Math]::Min($dur, [double]$plan.end_second)), 2); if ($end -gt $dur) { $end = [Math]::Round($dur, 2) }
    $payoff = [Math]::Round([Math]::Max(0.5, [Math]::Min($dur - 0.5, [double]$plan.payoff)), 1)
    $hookShape = ([string]$plan.structure -eq 'hook')
    if ($hookShape -and ($payoff -lt 8 -or $payoff -lt $start + 2 -or $payoff -gt $end - 1)) { $hookShape = $false; $said += 'It asked for the tease opening, but the big moment sits too close to the start or end of this footage for it, so the clip plays straight.' }
    $cuts = @($plan.cuts | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { $a = [Math]::Max($start + 0.3, [double]$_.from); $b = [Math]::Min($end - 0.3, [double]$_.to); if ($b - $a -ge 0.3 -and -not ($a -lt $payoff + 0.5 -and $b -gt $payoff - 0.5)) { [pscustomobject]@{ from = [Math]::Round($a, 2); to = [Math]::Round($b, 2) } } } | Sort-Object from)
    $kept = @(); foreach ($cu in $cuts) { if (-not $kept.Count -or $cu.from -ge $kept[-1].to) { $kept += $cu } }; $cuts = $kept
    $left = $end - $start; foreach ($cu in $cuts) { $left -= ($cu.to - $cu.from) }
    if ($left -lt 5) { $cuts = @(); $said += 'Its cuts would have left under 5 seconds, so they were dropped.' }
    $shots = @($plan.shots | ForEach-Object { $_ } | Where-Object { $_ -and @('gameplay', 'fill', 'fit') -contains [string]$_.layout } | ForEach-Object { $a = [Math]::Max(0.0, [double]$_.from); $b = [Math]::Min($dur, [double]$_.to); if ($b - $a -ge 0.5) { [pscustomobject]@{ from = [Math]::Round($a, 2); to = [Math]::Round($b, 2); layout = [string]$_.layout } } } | Sort-Object from)
    $zooms = @($plan.zooms | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.at -and [double]$_.at -ge 0 -and [double]$_.at -lt $dur } | ForEach-Object { [pscustomobject]@{ at = [Math]::Round([double]$_.at, 2); seconds = [Math]::Round([Math]::Max(0.4, [Math]::Min(8.0, [double]$_.seconds)), 2); amount = [Math]::Round([Math]::Max(1.1, [Math]::Min(2.5, [double]$_.amount)), 2); target = $(if (@('game', 'face', 'all') -contains [string]$_.target) { [string]$_.target } else { 'all' }) } })
    $sounds = @($plan.sounds | ForEach-Object { $_ } | Where-Object { $_ -and $soundFiles -contains [string]$_.file -and [double]$_.at -ge $start -and [double]$_.at -le $end } | ForEach-Object { [pscustomobject]@{ at = [Math]::Round([double]$_.at, 2); atClip = $null; file = [string]$_.file; volume = [Math]::Round([Math]::Max(0.3, [Math]::Min(1.5, [double]$_.volume)), 2) } })
    $headline = ([string]$plan.headline).Trim(); if ($headline.Length -gt 80) { $headline = $headline.Substring(0, 80) }
    $rehook = ([string]$plan.rehook).Trim()
    $ending = if ([string]$plan.ending -eq 'wasted') { 'wasted' } else { 'none' }
    $wishes = @($plan.wishes | ForEach-Object { $_ } | Where-Object { ([string]$_).Trim() } | ForEach-Object { ([string]$_).Trim() })
    $note = (([string]$plan.note).Trim() + $(if ($said) { ' ' + ($said -join ' ') } else { '' })).Trim()

    # ---------- 4. its own settings, then make it ----------
    $metaFile = Join-Path $aiDir 'clips.json'
    $gate = Test-ClipMakeAllowed $metaFile $base ''; if (-not $gate.Allowed -and $gate.Stage) { Write-Log "$base : not made again: $($gate.Refusal)"; Finish $false $gate.Refusal }      # an approved AI cut keeps its record and its file
    $e = @{}      # this clip's notes are started afresh: they go in through Update-ClipMeta like everyone else's (-Replace), one writer at a time
    foreach ($k in 'why', 'reason', 'story', 'score', 'rank', 'leadAdded', 'tailAdded', 'captionFrom', 'captionStyle') { $v = S $k; if ($null -ne $v) { $e[$k] = $v } }
    $e.title = $headline; $e.rehook = $rehook; $e.payoff = $payoff; $e.hookTease = [bool]$plan.open_on_tease; $e.ending = $ending
    $e.shots = @($shots); $e.mixFormats = @($(if ($hookShape) { 'hook' }) ; 'gameplay'; 'fill'; 'fit' | Where-Object { $_ }); $e.zooms = @($zooms); $e.sounds = @($sounds)
    $e.clipStart_mix = $start; $e.clipEnd_mix = $end; $e.cuts_mix = @($cuts)
    $e.shotsNote = $note; $e.aiCut = $true; $e.aiNote = $note; $e.aiWishes = @($wishes); $e.aiMade = (Get-Date -Format 'yyyy-MM-dd HH:mm'); $e.status = 'made'
    Update-ClipMeta $metaFile $base $e -Replace
    try { [void](New-ClipRecord $metaFile $base) } catch { Write-Log "$base : the clip's record could not be written ($($_.Exception.Message)), so it will not be made" }
    foreach ($w in $wishes) { try { [void](Add-AppIdea ("AI's cut of '$headline' wanted: $w") 'AI''s cut') } catch { Add-SilentError $_ } }
    Write-Log "$base : planned by $how - $(if ($hookShape) { 'hook shape' } else { 'played straight' }), source $start to $end, $($cuts.Count) cut(s), $($shots.Count) shot(s), $($zooms.Count) zoom(s), $($sounds.Count) sound(s), ending $ending$(if ($wishes) { ", $($wishes.Count) wish(es) sent to the builder" }). $note"

    $baseSettings = if ($SettingsOverride -and (Test-Path $SettingsOverride)) { $SettingsOverride } else { $script:SettingsFile }
    $j0 = Get-Content $baseSettings -Raw | ConvertFrom-ClipJson
    $o = [ordered]@{}; foreach ($p in $j0.PSObject.Properties) { $o[$p.Name] = $p.Value }
    foreach ($k in 'layoutHook', 'layoutGameplay', 'layoutStory', 'layoutFill', 'layoutFit', 'blur', 'crop', 'editKit') { $o[$k] = $false }
    $o.layoutMix = $true; $o.mixVariant = 'mix'; $o.mixLayouts = @('gameplay', 'fill', 'fit'); $o.mixHook = [bool]$hookShape; $o.hook = $true
    $o.hookText = $headline; $o.rehookText = $rehook; $o.hookTease = [bool]$plan.open_on_tease; $o.ending = $ending
    foreach ($k in 'clipStart', 'clipEnd', 'bridgeSeconds', 'resolutionSeconds') { if ($o.Contains($k)) { $o.Remove($k) } }
    $sf = Join-Path (Get-ClipTempDir) ("clip-aicut-settings-" + [Guid]::NewGuid().ToString('N') + '.json'); [IO.File]::WriteAllText($sf, ($o | ConvertTo-Json -Depth 6), $utf8)
    Stop-AiCutIfAsked; Set-ClipJobFile 'making' 40 "Making the AI's cut of $($found.Name)."
    $began = Get-Date
    $proc = Start-ClipChild -Wait -Script (Join-Path $PSScriptRoot 'Convert-Clip.ps1') -More "-Path `"$($clip.FullName)`" -PeakOffset $($payoff.ToString('0.0', $inv)) -SettingsOverride `"$sf`" -Quiet$(Get-ClipStopArg)"
    Remove-Item $sf -Force -ErrorAction SilentlyContinue
    Stop-AiCutIfAsked
    if (-not (Test-Path $outFile) -or (Get-Item $outFile).LastWriteTime -lt $began.AddSeconds(-2)) { Write-Log "FAILED: the AI's cut of $base was planned but the clip was not made"; Finish $false 'The AI planned its cut, but the clip did not get made. The reason is in the activity log on the Home tab.' }
    $len = 0.0; try { $len = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $outFile | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
    Write-Log "$base : AI's cut made, $($len.ToString('0.0', $inv)) s"
    Finish $true "AI's cut made, $($len.ToString('0', $inv)) seconds. $note$(if ($wishes) { " It also asked for $($wishes.Count) thing$(if ($wishes.Count -ne 1) { 's' }) it has no tool for; those went to the builder." })" $outFile
} catch {
    Stop-AiCutIfAsked
    Write-Log "FAILED AI's cut for $([IO.Path]::GetFileName($Path)): $($_.Exception.Message)"
    Finish $false "The AI's cut did not work: $($_.Exception.Message)"
}
