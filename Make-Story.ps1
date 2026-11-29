# Story mix: when several formats are ticked for a clip, make ONE clip that uses them together, switching
# layout as the story needs, instead of one clip per format.
#   1. Work out the shot list: which layout is on screen when. Claude Opus plans it from what is said and
#      six frames of the clip; without Claude it is camera on top with full screen around the payoff.
#   2. Make the clip (Convert-Clip.ps1 does the editing).
#   3. If the planner suggested a clearly different way to cut it, make that too, as the "Alternate".
# The shot lists are kept in clips.json next to the clip. ASCII-only source.
param([Parameter(Mandatory = $true)][string]$Path, [string]$Formats = 'hook,gameplay,fill', [double]$PeakOffset = -1,
      [string]$SettingsOverride, [switch]$NoPlan, [switch]$Quiet,
      [string]$StopFile = '')      # Cancel: when this file appears the story mix stops (its planner and its make end too) and exits 3 (Jobs.ps1)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Claude-Picker.ps1')
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the stop file and the progress file
Start-ClipStopWatch $StopFile
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [story] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Stop-StoryIfAsked { if (Test-ClipStop) { Write-Log "$([IO.Path]::GetFileName($Path)): story mix cancelled"; Remove-ClipJobFile; exit $script:ClipCancelledCode } }

try {
    $clip = Get-Item -LiteralPath $Path
    Set-ClipJobFile 'planning' 0 "Planning the shots of $($clip.Name)." 'story' $clip.FullName
    $base = $clip.BaseName; $dir = $clip.DirectoryName; $metaFile = Join-Path $dir 'clips.json'
    function Read-All { if (Test-Path $metaFile) { try { return @((Get-Content $metaFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }; return @() }
    function Save-Meta([hashtable]$values) {
        Update-ClipMeta $metaFile $base $values
    }
    $meta = Read-All | Where-Object { $_.clip -eq $base } | Select-Object -First 1
    function M([string]$k) { if ($meta -and $meta.PSObject.Properties[$k]) { return $meta.$k }; return $null }

    $want = @($Formats -split '[,; ]+' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
    $useHook = $want -contains 'hook'
    $palette = @('gameplay', 'fill', 'fit' | Where-Object { $want -contains $_ })
    if ($want -contains 'story') { $palette = @('gameplay', 'fill' | Where-Object { $palette -notcontains $_ }) + $palette }
    if (-not $palette) { $palette = @('gameplay', 'fill') }
    $palette = @('gameplay', 'fill', 'fit' | Where-Object { $palette -contains $_ })

    $ffmpeg = Get-ClipFfmpeg; $probe = Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')
    $dur = 0.0; try { $dur = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
    $payoff = if ($PeakOffset -ge 0) { $PeakOffset } elseif ($null -ne (M 'payoff')) { [double](M 'payoff') } else { [Math]::Min(30.0, $dur / 2) }

    # ---------- 1. the shot list ----------
    $shots = @(); $note = ''; $alt = $null; $how = 'the simple rule (camera on top, full screen around the payoff)'
    $key = Get-AnthropicKey; $cli = $null
    if (-not $NoPlan -and -not $key) { try { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } } catch { Add-SilentError $_ } }
    if (-not $NoPlan -and ($key -or $cli) -and $dur -gt 3) {
        $names = @{ gameplay = 'gameplay = the streamer''s camera across the top with the game below it. Use it when the streamer''s face or reaction matters, and for talk and build-up.'
                    fill = 'fill = the game full screen, cropped to the middle of the picture. Use it for action and for the big moment, when what happens in the game is the point.'
                    fit = 'fit = the whole wide stream picture shown small, with blurred bars above and below. Use it only when something at the edge of the screen matters (the map, the HUD, text, a wide view).' }
        $segs = @(); try { if (Test-CaptionSupport) { $segs = @(Get-SpeechSegments $clip.FullName 0 ([int][Math]::Ceiling($dur))) } } catch { Add-SilentError $_ }
        $lines = if ($segs) { ($segs | ForEach-Object { '[{0,5:0.0}-{1,5:0.0}] {2}' -f $_.Start, $_.End, $_.Text }) -join "`n" } else { '(no speech found)' }
        $system = @"
You plan the shots for one short vertical clip (TikTok, Shorts, Reels) cut from a game stream. The clip is ONE video that switches between a few layouts. Your job is to decide which layout is on screen at each moment so the story is easy to follow and the big moment lands. You do not edit video; you return a shot list.

The layouts you may use for this clip, and only these:
$(($palette | ForEach-Object { '- ' + $names[$_] }) -join "`n")

How to plan:
- Think about the story first: what is the set-up, what is the turn, what is the payoff, what is the reaction. Each shot should serve one of those.
- Cover the whole clip from second 0 to its end with shots that do not overlap. Times are seconds from the start of the clip, on the same clock as the transcript.
- Change layout only when it helps: on a new beat, when a speaker or the focus changes, at the payoff, for the reaction. A shot is at least 2 seconds; most are 3 to 12. Do not flicker.
- The payoff second is given. The payoff itself should be in the layout that shows it best, usually full-screen game, and the streamer's reaction right after it is usually worth the camera.
- $(if ($useHook) { 'This clip will be trimmed to a hook structure: it opens on a 2 second tease, then plays from roughly 14 seconds before the payoff to a few seconds after it. Shots outside that part will not be seen, so put your care into that stretch.' } else { 'The whole clip is shown, start to end.' })
- note: one or two plain sentences, for the streamer, saying how you cut it and why.
- rehook: a line of at most five words shown on screen for two or three seconds just before the payoff, to hold a viewer who is about to swipe. It must be about THIS clip (for example "watch the old lady" or "he has no idea") and must not give the payoff away. Never a stock line like "wait for it". If no line would help, give an empty string.
- alternate: only if there is a genuinely different way to tell this that some viewers would prefer (for example staying on the game the whole way, or leading with the reaction), give a second complete shot list with one sentence saying how it differs. If your plan is clearly the right one, set alternate to null. Do not invent an alternate just to have one.

You cannot watch the video. You have the transcript with times, the reason the moment was picked, and (when provided) one image of six frames spread evenly through the clip, left to right and top to bottom. The frames are the wide stream picture: the game with the streamer's camera in a corner.
"@
        $house = ''; try { $house = Get-HouseRulesText } catch { Add-SilentError $_ }
        if ($house) { $system += "`n" + $house + "`n" }
        $request = "Clip length: $($dur.ToString('0.0', $inv)) seconds. Payoff at second $($payoff.ToString('0.0', $inv)).`nHeadline: $([string](M 'title'))`nWhy it was picked: $([string]$(if (M 'why') { M 'why' } else { M 'reason' }))`nThe streamer's note on the story: $([string](M 'story'))`n`nTranscript (seconds):`n$lines"
        $shotSchema = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('from', 'to', 'layout'); properties = @{ from = @{ type = 'number' }; to = @{ type = 'number' }; layout = @{ type = 'string'; enum = @($palette) } } } }
        $schema = @{ type = 'object'; additionalProperties = $false; required = @('shots', 'note', 'rehook', 'alternate')
            properties = @{ shots = $shotSchema; note = @{ type = 'string' }; rehook = @{ type = 'string' }
                            alternate = @{ type = @('object', 'null'); additionalProperties = $false; required = @('why', 'shots'); properties = @{ why = @{ type = 'string' }; shots = $shotSchema } } } }
        $plan = $null
        try {
            $work = Join-Path (Get-ClipTempDir) ("clip-story-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $work | Out-Null
            try {
                $sheet = Join-Path $work 'frames.jpg'
                [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName, '-vf', "fps=$((6.0 / $dur).ToString('0.####', $inv)),scale=-2:270,tile=3x2", '-frames:v', '1', '-update', '1', '-q:v', '4', $sheet) 'Normal')
                $hasSheet = Test-Path $sheet
                if ($cli) {
                    [IO.File]::WriteAllText((Join-Path $work 'request.md'), $request, $utf8); [IO.File]::WriteAllText((Join-Path $work 'brief.md'), (Convert-BriefForContent $system), $utf8)
                    $prompt = "Read request.md $(if ($hasSheet) { 'and frames.jpg (six frames from the clip) ' })in the current folder with the Read tool, then give the shot list, following your instructions."
                    $common = @('--output-format', 'json', '--json-schema', ($schema | ConvertTo-Json -Depth 20 -Compress), '--system-prompt-file', (Join-Path $work 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
                    $r = Invoke-ClaudeCli $cli (@('-p', $prompt, '--model', 'opus') + $common) $work 300
                    $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
                    if (-not $j -or $j.is_error) { $r = Invoke-ClaudeCli $cli (@('-p', $prompt) + $common) $work 300; $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ } }
                    if ($j -and -not $j.is_error) { if ($j.structured_output) { $plan = $j.structured_output } else { $plan = (([string]$j.result).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', '') | ConvertFrom-Json } }
                    else { Write-Log "$base : the planner did not answer ($(([string]$r.Err).Trim()))" }
                    $how = 'Claude (your Claude login)'
                } else {
                    $content = @(); if ($hasSheet) { $content += @{ type = 'image'; source = @{ type = 'base64'; media_type = 'image/jpeg'; data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sheet)) } } }
                    $content += @{ type = 'text'; text = $request }
                    $body = @{ model = $script:ClaudeModel; max_tokens = 8000; system = $system + "`n`nAnswer with JSON only: an object with shots (list of objects with from, to, layout), note (string), rehook (string) and alternate (null, or an object with why and shots)."; messages = @(@{ role = 'user'; content = $content }) } | ConvertTo-Json -Depth 12
                    $resp = $(if ($key -eq 'gateway') { Invoke-AiMessages $body 240 } else { Invoke-RestMethod -Method Post -Uri 'https://api.anthropic.com/v1/messages' -Headers @{ 'x-api-key' = $key; 'anthropic-version' = '2023-06-01' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 240 })
                    if ([string]$resp.stop_reason -ne 'refusal') { $plan = (((@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join '').Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', '') | ConvertFrom-Json }
                    $how = 'Claude (your API key)'
                }
            } finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
        } catch { Write-Log "$base : the planner failed ($($_.Exception.Message)); using the simple rule" }
        $clean = { param($list) @($list | ForEach-Object { $_ } | Where-Object { $_ -and $palette -contains [string]$_.layout } | ForEach-Object {
                $a = [Math]::Max(0.0, [double]$_.from); $b = [Math]::Min($dur, [double]$_.to); if ($b - $a -ge 0.5) { [pscustomobject]@{ from = [Math]::Round($a, 2); to = [Math]::Round($b, 2); layout = [string]$_.layout } } } | Sort-Object from) }
        if ($plan) {
            $shots = & $clean $plan.shots; $note = [string]$plan.note
            # the re-hook line Claude wrote for this clip, unless you already typed your own
            $rh = (([string]$plan.rehook) -replace '\s+', ' ').Trim(); if ($rh.Length -gt 40) { $rh = $rh.Substring(0, 40) }
            $mine = ([string](M 'rehook')).Trim()
            if ($rh -and $rh -notmatch '^\s*wait for it' -and (-not $mine -or $mine -match '^\s*wait for it')) { Save-Meta @{ rehook = $rh }; Write-Log "$base : re-hook line ""$rh""" }
            if ($plan.alternate -and $plan.alternate.shots) { $as = & $clean $plan.alternate.shots; if ($as -and (ConvertTo-Json @($as) -Compress) -ne (ConvertTo-Json @($shots) -Compress)) { $alt = [pscustomobject]@{ why = [string]$plan.alternate.why; shots = $as } } }
        }
        if (-not $shots) { $how = 'the simple rule (the planner gave nothing usable)' }
    }
    Stop-StoryIfAsked
    Save-Meta @{ shots = @($shots); shotsNote = $note; mixFormats = @($want); altShots = $(if ($alt) { @($alt.shots) } else { @() }); altWhy = $(if ($alt) { $alt.why } else { '' }) }
    Write-Log "$base : shot list by $how - $($shots.Count) shot(s)$(if ($alt) { ', plus an alternate' })$(if ($note) { ". $note" })"

    # ---------- 2 and 3. make the clip, and the alternate if there is one ----------
    $baseSettings = if ($SettingsOverride -and (Test-Path $SettingsOverride)) { $SettingsOverride } else { $script:SettingsFile }
    $j0 = Get-Content $baseSettings -Raw | ConvertFrom-ClipJson
    $tag = ([string]$j0.ratio) -replace ':', 'x'; if (-not $tag) { $tag = '9x16' }
    $variants = @('mix') + $(if ($alt) { @('alt') } else { @() }); $vAt = 0
    foreach ($variant in $variants) {
        $vAt++; Stop-StoryIfAsked; Set-ClipJobFile 'making' ([int](10 + 90 * ($vAt - 1) / $variants.Count)) "Making the $(if ($variant -eq 'alt') { 'other version' } else { 'story mix' }) of $($clip.Name)."
        $o = [ordered]@{}; foreach ($p in $j0.PSObject.Properties) { $o[$p.Name] = $p.Value }
        foreach ($k in 'layoutHook', 'layoutGameplay', 'layoutStory', 'layoutFill', 'layoutFit', 'blur', 'crop', 'editKit') { $o[$k] = $false }
        $o.layoutMix = $true; $o.mixVariant = $variant; $o.mixLayouts = @($palette); $o.mixHook = [bool]$useHook; $o.hook = $true
        $sf = Join-Path (Get-ClipTempDir) ("clip-story-settings-" + [Guid]::NewGuid().ToString('N') + '.json'); [IO.File]::WriteAllText($sf, ($o | ConvertTo-Json -Depth 6), $utf8)
        $proc = Start-ClipChild -Wait -Script (Join-Path $PSScriptRoot 'Convert-Clip.ps1') -More "-Path `"$($clip.FullName)`" -PeakOffset $($payoff.ToString('0.0', $inv)) -SettingsOverride `"$sf`" -Quiet$(Get-ClipStopArg)"
        Remove-Item $sf -Force -ErrorAction SilentlyContinue
    }
    Stop-StoryIfAsked
    if (-not $alt) { Remove-Item (Join-Path (Join-Path $dir 'Formatted') "$base alt $tag.mp4") -Force -ErrorAction SilentlyContinue }      # an alternate from an earlier plan no longer applies
    Remove-ClipJobFile
    exit 0
} catch {
    Write-Log "FAILED story mix for $([IO.Path]::GetFileName($Path)): $($_.Exception.Message)"
    Remove-ClipJobFile
    exit 1
}
