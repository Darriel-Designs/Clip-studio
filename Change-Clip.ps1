# Ask for changes: takes a made clip and a request in plain words ("make the headline about the cop",
# "yellow captions", "start a bit earlier"), works out which clip settings that means, and makes the clip again.
# The version it replaces is kept in Formatted\Previous so the change can be undone (-Undo).
# Who reads the request: Claude through a saved API key, else Claude through the Claude login, else a few simple rules.
# ASCII-only source.
param([Parameter(Mandatory = $true)][string]$File, [string]$Ask, [string]$ResultFile, [switch]$Undo, [switch]$PlanOnly, [switch]$RulesOnly,
      [switch]$Remake,                     # the clip editor: make again from what is saved with the clip, plus the numbers below
      [double]$Bridge = -1, [double]$Resolution = -1, [double]$ExtendStart = 0, [double]$ExtendEnd = 0,
      [double]$StartSecond = -99999, [double]$EndSecond = -99999,      # the clip editor: the exact source second to start and end on
      [string]$EditsFile,
      [string]$StopFile = '',              # Cancel: when this file appears the change stops (Claude and the make end too), the clip and its notes are left as they were, and it exits 3 (Jobs.ps1)
      [string]$PlanFile)                   # settings chosen by the chat editor itself, as JSON: used as they are, with no second reading by Claude                  # JSON from the clip editor: captionCues and sounds as they should be now

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Caption-Styles.ps1')
. (Join-Path $PSScriptRoot 'Claude-Picker.ps1')
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the stop file, the progress file, the chat folder, Test-ClipFileFree
Start-ClipStopWatch $StopFile
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [change] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Finish([bool]$ok, [string]$summary, [string]$cannot = '', [string]$newFile = '', [string]$how = '') {
    $code = $(if ($ok) { 0 } else { 1 })
    $r = [pscustomobject]@{ ok = $ok; summary = $summary; cannot = $cannot; file = $newFile; how = $how }
    # a change that went wrong because Cancel ended its Claude or its make is said as cancelled (the clip and its notes were put back first)
    if (-not $ok -and (Test-ClipStop)) { $code = $script:ClipCancelledCode; $r = [pscustomobject]@{ ok = $false; summary = (Get-ClipCancelledSaid 'the change'); cannot = ''; file = ''; how = $how; cancelled = $true }; Write-Log "$([IO.Path]::GetFileName($File)): $($r.summary)" }
    if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, ($r | ConvertTo-Json), $utf8) } else { $r | Format-List | Out-String | Write-Output }
    Remove-ClipJobFile
    exit $code
}
$LayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
$LayoutKey = @{ hook = 'layoutHook'; gameplay = 'layoutGameplay'; story = 'layoutStory'; fill = 'layoutFill'; fit = 'layoutFit' }
$Kept = 'title', 'rehook', 'payoff', 'captionStyle', 'captions', 'bridgeSeconds', 'resolutionSeconds', 'hookTease', 'structure', 'ending', 'captionFixes', 'zooms', 'captionFrom', 'shots', 'altShots', 'captionCues', 'sounds'

try {
    if (-not (Test-Path $File)) { Finish $false 'That clip file is gone.' }
    $made = Get-Item $File
    Set-ClipJobFile 'starting' 0 "Changing $($made.Name)." 'change' $made.FullName
    $mm = [regex]::Match($made.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$')
    if (-not $mm.Success) { Finish $false 'This file is not a clip made by Clip Studio.' }
    $base = $mm.Groups['base'].Value; $layout = $mm.Groups['layout'].Value; $tag = $mm.Groups['tag'].Value
    $outDir = $made.DirectoryName; $dir = Split-Path $outDir; $prevDir = Join-Path $outDir 'Previous'
    $src = Join-Path $dir "$base.mp4"; $metaFile = Join-Path $dir 'clips.json'
    if ((Split-Path $dir -Leaf) -eq 'AI cuts' -and $layout -eq 'alt') { Finish $false 'This clip was made free-hand by the AI with its own commands, not from settings, so the editor, chat and markers cannot change it. To get a different one, press "AI free hand" on the Review tab again, or use the AI''s cut, which can be edited.' }

    function Read-All { if (Test-Path $metaFile) { try { return @((Get-Content $metaFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }; return @() }
    function Save-Meta([hashtable]$values) {
        Update-ClipMeta $metaFile $base $values
    }
    $meta = Read-All | Where-Object { $_.clip -eq $base } | Select-Object -First 1
    function M([string]$k) { if ($meta -and $meta.PSObject.Properties[$k]) { return $meta.$k }; return $null }

    # ---------- undo ----------
    if ($Undo) {
        $old = Join-Path $prevDir $made.Name; $pv = M "prev_$layout"; if (-not $pv -or [string]$pv.file -ne $made.Name) { $pv = M 'prev' }
        if (-not (Test-Path $old) -or -not $pv -or [string]$pv.file -ne $made.Name) { Finish $false 'There is no earlier version of this clip to go back to.' }
        if (-not (Test-ClipFileFree $made.FullName)) { Finish $false 'This clip is open somewhere else (another Clip Studio tab, a video player or CapCut), so it cannot be put back yet. Close it there and press Undo again. Nothing was changed.' }
        Copy-Item $old $made.FullName -Force; Remove-Item $old -Force
        $back = @{ prev = $null; "prev_$layout" = $null }; foreach ($k in $Kept) { $back[$k] = $pv.values.$k }; foreach ($pp in $pv.values.PSObject.Properties) { $back[$pp.Name] = $pp.Value }      # everything that was kept, including this version's exact start and end
        Save-Meta $back
        Write-Log "$($made.Name): last change undone"
        Finish $true 'Went back to the version from before the last change.' '' $made.FullName
    }

    if ($Remake -and -not ([string]$Ask).Trim()) { $Ask = '(edited in the clip editor)' }
    if ($PlanFile -and -not ([string]$Ask).Trim()) { $Ask = '(set by the chat editor)' }
    if (-not ([string]$Ask).Trim()) { Finish $false 'Type what you want changed first.' }
    # say so now, before any work, if the clip cannot be replaced
    if (-not $PlanOnly) { if (-not (Test-ClipFileFree $made.FullName)) { Finish $false 'This clip is open somewhere else (a video player, CapCut or an Explorer preview), so it cannot be replaced. Close it there and ask again. Nothing was changed.' } }
    if (-not (Test-Path $src)) { Finish $false 'The source highlight for this clip is gone, so it cannot be made again.' }
    $settingsRaw = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json
    $ffmpeg = Get-ClipFfmpeg
    $dur = 0.0; try { $dur = [double]::Parse((& (Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $src | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }

    # ---------- what the clip is now ----------
    function Pick($a, $b) { if ($null -ne $a -and [string]$a -ne '') { return $a }; return $b }
    $cur = [ordered]@{
        headline           = [string](Pick (M 'title') '')
        rehook             = [string](Pick (M 'rehook') (Pick $settingsRaw.rehookText ''))
        caption_style      = [string](Pick (M 'captionStyle') (Pick $settingsRaw.captionStyle 'classic'))
        captions           = [bool](Pick (M 'captions') $settingsRaw.captions)
        payoff             = [double](Pick (M 'payoff') 30.0)
        bridge_seconds     = [double](Pick (M 'bridgeSeconds') 14.0)
        resolution_seconds = [double](Pick (M 'resolutionSeconds') 6.0)
        open_on_tease      = $(if ($null -ne (M 'hookTease')) { [bool](M 'hookTease') } else { $true })
        layout             = $layout
        start_second       = $(if ($null -ne (M "clipStart_$layout")) { [double](M "clipStart_$layout") } else { $null })
        end_second         = $(if ($null -ne (M "clipEnd_$layout")) { [double](M "clipEnd_$layout") } else { $null })
        ending             = [string](Pick (M 'ending') 'none')
        caption_from       = [string](Pick (M 'captionFrom') 'both')
    }
    $styles = @($script:CaptionStyles.Keys)
    $isMix = @('mix', 'alt') -contains $layout; $shotsKey = if ($layout -eq 'alt') { 'altShots' } else { 'shots' }
    $mixFormats = @(); if (M 'mixFormats') { $mixFormats = @((M 'mixFormats') | ForEach-Object { [string]$_ }) }
    $mixPalette = @('gameplay', 'fill', 'fit' | Where-Object { $mixFormats -contains $_ -or ($_ -ne 'fit' -and $mixFormats -contains 'story') }); if (-not $mixPalette) { $mixPalette = @('gameplay', 'fill') }
    $shotsNow = @(); if ($isMix -and (M $shotsKey)) { $shotsNow = @((M $shotsKey) | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from }) }
    $cutsNow = @(); if (M "cuts_$layout") { $cutsNow = @((M "cuts_$layout") | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from }) }
    $zoomsNow = @(); if (M 'zooms') { $zoomsNow = @((M 'zooms') | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.at }) }
    # how much earlier footage the full recording still holds in front of this highlight
    $recFile = $null; $leadNow = 0.0; $leadAvail = 0.0
    $hm = [regex]::Match($base, '^(?<rec>.+) highlight \d+ at (?<at>[\d-]+)$')
    if ($hm.Success) {
        $recFile = Get-ChildItem (Get-RecordingFolder) -File -Filter "$($hm.Groups['rec'].Value).*" -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(mp4|mkv|mov)$' } | Select-Object -First 1
        $at = 0.0; foreach ($x in ($hm.Groups['at'].Value -split '-')) { $at = $at * 60 + [double]$x }
        if ($null -ne (M 'leadAdded')) { $leadNow = [double](M 'leadAdded') }
        if ($recFile) { $leadAvail = [Math]::Min(120.0, [Math]::Max(0.0, $at - $leadNow)) }
    }

    # ---------- work out the change ----------
    Set-ClipJobFile 'planning' 10 "Working out the change to $($made.Name)."
    $plan = $null; $how = ''
    $key = Get-AnthropicKey; $cli = $null
    if (-not $RulesOnly -and -not $key) { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } }
    if ($Remake) {
        $plan = [pscustomobject]@{ summary = 'Made again with your edits.'; cannot = $null }
        if ($Bridge -ge 0) { $plan | Add-Member -NotePropertyName bridge_seconds -NotePropertyValue $Bridge }
        if ($Resolution -ge 0) { $plan | Add-Member -NotePropertyName resolution_seconds -NotePropertyValue $Resolution }
        if ($ExtendStart -gt 0) { $plan | Add-Member -NotePropertyName extend_start_seconds -NotePropertyValue $ExtendStart }
        if ($StartSecond -gt -99998) { $plan | Add-Member -NotePropertyName start_second -NotePropertyValue $StartSecond }
        if ($EndSecond -gt -99998) { $plan | Add-Member -NotePropertyName end_second -NotePropertyValue $EndSecond }
        $how = 'the clip editor'
    }
    if (-not $Remake -and $PlanFile -and (Test-Path $PlanFile)) {
        try {
            $plan = Get-Content $PlanFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson
            foreach ($k0 in 'summary', 'cannot') { if (-not $plan.PSObject.Properties[$k0]) { $plan | Add-Member -NotePropertyName $k0 -NotePropertyValue $null } }
            $how = 'the chat editor, directly'
        } catch { $plan = $null; Write-Log "the chat editor's settings could not be read: $($_.Exception.Message)" }
    }
    if (-not $Remake -and -not $plan -and -not $RulesOnly -and ($key -or $cli)) {
        $segs = @(); try { if (Test-CaptionSupport) { $segs = @(Get-SpeechSegments $src 0 ([int][Math]::Ceiling($dur))) } } catch { Add-SilentError $_ }
        $lines = if ($segs) { ($segs | ForEach-Object { '[{0,5:0.0}-{1,5:0.0}] {2}' -f $_.Start, $_.End, $_.Text }) -join "`n" } else { '(no speech)' }
        $system = @"
You turn a streamer's request to change one finished short clip into settings for the tool that makes the clip. You do not edit video yourself; you only fill in the settings below. Change only what was asked. Use null for every setting the request does not touch.

What the words mean:
- hook: the first 1 to 3 seconds. The reason to keep watching. Never shows the outcome.
- bridge: the build-up between hook and payoff.
- re-hook: a short line on screen just before the payoff.
- payoff: the event that answers the hook. It comes late, in the last part of the clip.
- resolution: the few seconds after the payoff. Then the clip ends.

Settings you can change:
- headline: the hook text on screen at the start. Under 60 characters, written like a TikTok caption.
- rehook: the line shown just before the payoff. A few words.
- caption_style: one of $($styles -join ', ').
- captions: true or false, whether what is said is shown as captions.
- payoff: the second in the source highlight where the payoff happens. Times in the transcript are seconds into the source highlight.
- start_second and end_second: the exact second of the source highlight where the finished clip starts and ends, on the transcript clock. THIS IS THE WAY TO SET WHERE A CLIP STARTS OR ENDS whenever the streamer names a moment, a line or a second ("start on 'Stop! Get down'", "cut the last 10 seconds", "end right after he says X"): find the line in the transcript and give its second. The tool cuts exactly there, with no rounding to a sentence. Null leaves it as it is. A start below 0 means earlier footage is needed: give the negative number and the tool pulls it from the recording if it can. In a clip with the hook structure the 2 second tease still plays first, and the start must be at least 2 seconds before the payoff. When you set start_second, leave bridge_seconds null; when you set end_second, leave resolution_seconds null.
- bridge_seconds: only for "a bit more build-up" or "tighter" when no moment is named. How long before the payoff the clip starts (5 to 45). Setting it clears an exact start_second. Smaller makes the clip shorter and faster; larger shows more build-up. "Start earlier" means a larger number.
- extend_start_seconds: seconds of earlier footage to pull from the full recording onto the front of the source highlight. Null for none; never more than the amount the request says is available. The Hook cut starts bridge_seconds before the payoff, or at second 0 of the source highlight if that comes first, so it cannot start before the source does. To start N seconds before the source highlight begins, set extend_start_seconds to N and bridge_seconds to the current payoff plus N (45 at most). Give payoff on the current clock; the tool moves it by the amount added.
- resolution_seconds: only when no moment is named. How long the clip runs after the payoff (2.5 to 12). Setting it clears an exact end_second.
- open_on_tease: true opens on a two second glimpse from just before the payoff; false opens straight on the build-up.
- ending: none or wasted. wasted is what the streamer means by a GTA death screen, a wasted screen, or making it look like they die at the end. It adds a GTA-style ending: the last frame freezes and turns grey, a dark band and red WASTED text come up, with a low hit sound, for about 3 seconds. It works on every layout.
- caption_from: whose words become captions: me (only the streamer's mic), game (only the game's sound), or both. me and game only work when the request says the clip has separate audio tracks; otherwise leave it and say so in cannot.
- shots: only for a Story mix or an Alternate (one clip that switches between layouts). The COMPLETE list of which layout is on screen when, after the change: null leaves it as it is. Each shot has from and to (seconds into the source highlight, same clock as the transcript) and layout. The request says which layouts this clip may use. gameplay = the streamer's camera on top with the game below; fill = the game full screen; fit = the whole wide picture shown small with blurred bars. Shots should cover the clip without overlapping and each last at least 2 seconds. "Show my face when I say X" means a gameplay shot over that line; "stay on the game" means fill.
- cuts: sections to cut OUT of the inside of the clip (dead air, a slow stretch, a line that drags). The COMPLETE list after the change: null leaves it as it is, an empty list puts everything back. Each is from and to, in seconds of the source highlight; picture and sound are removed together and the clip closes up over the gap. Cut on the gaps between lines in the transcript, not in the middle of a word. At least 3 seconds of clip must remain.
- zooms: punch-in zooms. This is the COMPLETE list for the clip after the change: null leaves the zooms as they are, an empty list removes them all, and to add one you repeat the existing ones and add the new one. Each zoom has: at (the second in the source highlight where it starts, on the same clock as the transcript and the payoff), seconds (how long it holds, 0.4 to 8; about 1.5 to 3 is normal), amount (1.1 is subtle, 1.3 is a normal punch-in, 1.6 is strong, 2.5 at most), and target (game = the gameplay picture, face = the camera, all = the whole frame). The zoom eases in and out, is centred on that part of the picture, and captions do not zoom. In the Hook cut a zoom only shows if its moment is inside the part of the highlight the cut uses.
- caption_fixes: corrections to words the captions got wrong, as a list of pairs: "from" is the wrong word or phrase exactly as the transcript shows it, "to" is what it should say. Null when no caption words need fixing. Fixes are remembered for this clip and added to earlier ones.
- layout: one of hook, gameplay, story, fill, fit. hook = Hook cut (hook, bridge, re-hook, payoff, resolution). gameplay = game only. story = camera on top, whole highlight. fill and fit = whole highlight cropped or shrunk. bridge_seconds, resolution_seconds, rehook and open_on_tease only affect the Hook cut.

Rules: the payoff must stay at least 8 seconds into the source highlight and the tool keeps it in the last part of the clip, so do not promise otherwise. Anything these settings cannot do (music, zooms, emoji, effects, cutting a piece out of the middle, changing what was said) goes in "cannot", in one plain sentence that says exactly what was asked for and what the tool would need to be able to do. That sentence is sent to the person who builds the tool, so write it for them. "summary" is one or two plain sentences telling the streamer what you changed, with the new values. Answer with the JSON only.
"@
            $house = ''; try { $house = Get-HouseRulesText } catch { Add-SilentError $_ }
            if ($house) { $system += "`n" + $house + "`nThe request below wins over these rules when the two disagree.`n" }
            $request = "The clip now:`n" + ($cur | ConvertTo-Json) + "`nSeparate audio tracks in this clip (mic and game on their own): $(if ((Get-AudioTrackCount $src) -ge 3) { 'yes' } else { 'no, one mixed track' })`n$(if ($isMix) { "This clip is a $($LayoutName[$layout]): one clip that switches layouts. Layouts it may use: $($mixPalette -join ', '). Its shots now: $(if ($shotsNow) { ($shotsNow | ConvertTo-Json -Compress) } else { 'the default (camera on top, full screen around the payoff)' })" } else { 'This clip uses one layout the whole way, so it has no shot list.' })`nSections cut out of this version now: $(if ($cutsNow) { ($cutsNow | ConvertTo-Json -Compress) } else { 'none' })`nZooms on the clip now: $(if ($zoomsNow) { ($zoomsNow | ConvertTo-Json -Compress) } else { 'none' })`n`nSource highlight length: $($dur.ToString('0.0', $inv)) seconds.`nEarlier footage that can still be pulled from the full recording: $($leadAvail.ToString('0', $inv)) seconds$(if (-not $recFile) { ' (the full recording is gone)' }).`nWhy it was picked: $([string](Pick (M 'why') (Pick (M 'reason') 'not recorded')))`nTranscript of the source highlight (seconds):`n$lines`n`nThe streamer asks: `"$Ask`""
        $nul = { param($t) @{ type = @($t, 'null') } }
        $schema = @{ type = 'object'; additionalProperties = $false
            required = @('headline', 'rehook', 'caption_style', 'captions', 'payoff', 'start_second', 'end_second', 'bridge_seconds', 'resolution_seconds', 'extend_start_seconds', 'open_on_tease', 'layout', 'ending', 'caption_from', 'caption_fixes', 'cuts', 'zooms', 'shots', 'summary', 'cannot')
            properties = @{ headline = (& $nul 'string'); rehook = (& $nul 'string'); caption_style = (& $nul 'string'); captions = (& $nul 'boolean'); payoff = (& $nul 'number')
                            start_second = (& $nul 'number'); end_second = (& $nul 'number'); bridge_seconds = (& $nul 'number'); resolution_seconds = (& $nul 'number'); extend_start_seconds = (& $nul 'number'); open_on_tease = (& $nul 'boolean'); layout = (& $nul 'string'); ending = (& $nul 'string'); caption_from = (& $nul 'string'); cuts = @{ type = @('array', 'null'); items = @{ type = 'object'; additionalProperties = $false; required = @('from', 'to'); properties = @{ from = @{ type = 'number' }; to = @{ type = 'number' } } } }; shots = @{ type = @('array', 'null'); items = @{ type = 'object'; additionalProperties = $false; required = @('from', 'to', 'layout'); properties = @{ from = @{ type = 'number' }; to = @{ type = 'number' }; layout = @{ type = 'string' } } } }; zooms = @{ type = @('array', 'null'); items = @{ type = 'object'; additionalProperties = $false; required = @('at', 'seconds', 'amount', 'target'); properties = @{ at = @{ type = 'number' }; seconds = @{ type = 'number' }; amount = @{ type = 'number' }; target = @{ type = 'string' } } } }; caption_fixes = @{ type = @('array', 'null'); items = @{ type = 'object'; additionalProperties = $false; required = @('from', 'to'); properties = @{ from = @{ type = 'string' }; to = @{ type = 'string' } } } }
                            summary = @{ type = 'string' }; cannot = (& $nul 'string') } }
        try {
            if ($cli) {
                $how = 'your Claude login'
                $cliDir = Join-Path (Get-ClipTempDir) ("clip-change-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $cliDir | Out-Null
                try {
                    [IO.File]::WriteAllText((Join-Path $cliDir 'request.md'), $request, $utf8); [IO.File]::WriteAllText((Join-Path $cliDir 'brief.md'), $system, $utf8)
                    $r = Invoke-ClaudeCli $cli @('-p', 'Read request.md in the current folder with the Read tool, then answer it following your instructions.', '--output-format', 'json', '--json-schema', ($schema | ConvertTo-Json -Depth 20 -Compress), '--system-prompt-file', (Join-Path $cliDir 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence') $cliDir 300
                    $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
                    if ($j -and -not $j.is_error) {
                        if ($j.structured_output) { $plan = $j.structured_output }
                        else { $txt = ([string]$j.result).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''; $plan = $txt | ConvertFrom-Json }
                    } else { Write-Log "Claude (your login) did not answer: $(([string]$r.Err + ' ' + [string]$(if ($j) { $j.result } else { $r.Out })).Trim())" }
                } finally { Remove-Item $cliDir -Recurse -Force -ErrorAction SilentlyContinue }
            } else {
                $how = 'your API key'
                $body = @{ model = $script:ClaudeModel; max_tokens = 1200; system = $system + "`n`nThe JSON must have exactly these keys: headline, rehook, caption_style, captions, payoff, start_second, end_second, bridge_seconds, resolution_seconds, extend_start_seconds, open_on_tease, layout, ending, caption_from, caption_fixes (a list of objects with from and to, or null), cuts (a list of objects with from and to, or null), zooms (a list of objects with at, seconds, amount, target, or null), shots (a list of objects with from, to, layout, or null), summary, cannot."
                           messages = @(@{ role = 'user'; content = $request }) } | ConvertTo-Json -Depth 10
                $resp = $(if ($key -eq 'gateway') { Invoke-AiMessages $body 180 } else { Invoke-RestMethod -Method Post -Uri 'https://api.anthropic.com/v1/messages' -Headers @{ 'x-api-key' = $key; 'anthropic-version' = '2023-06-01' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 180 })
                $txt = ((@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join '').Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''
                $plan = $txt | ConvertFrom-Json
            }
        } catch { Write-Log "Claude could not read the request ($how): $($_.Exception.Message)"; $plan = $null }
        try { if ($plan -and [string]$plan.cannot) { [void](Add-AppIdea ("Asked: '$Ask'. Could not do: $($plan.cannot)") 'ask for changes') } } catch { Add-SilentError $_ }
    }
    if (-not $plan) {
        # Simple rules: enough for the common asks when Claude is not connected.
        $how = $(if ($how) { "simple rules ($how did not answer)" } else { 'simple rules' })
        $a = $Ask.Trim(); $p = [ordered]@{}; $said = @()
        $q = '["' + [char]0x201C + [char]0x201D + ']'
        $m = [regex]::Match($a, "(?i)re-?hook\b[^:]*?(?:\bto\b|:|\bsays?\b|\bshould (?:say|be)\b)\s*$q?(.+?)$q?\s*$")
        if ($m.Success) { $p.rehook = $m.Groups[1].Value.Trim(); $said += "re-hook line is now `"$($p.rehook)`"" }
        else {
            $m = [regex]::Match($a, "(?i)\b(?:headline|title|hook)\b[^:]*?(?:\bto\b|:|\bsays?\b|\bshould (?:say|be)\b)\s*$q?(.+?)$q?\s*$")
            if ($m.Success) { $p.headline = $m.Groups[1].Value.Trim(); $said += "headline is now `"$($p.headline)`"" }
        }
        if (-not $m.Success) {
            if ($a -match '(?i)\b(no|remove|without|turn off|hide)\b.{0,12}\bcaptions?\b') { $p.captions = $false; $said += 'captions are off' }
            elseif ($a -match '(?i)\b(add|show|turn on)\b.{0,12}\bcaptions?\b') { $p.captions = $true; $said += 'captions are on' }
            if ($a -match '(?i)\b(caption|captions|style|subtitles?)\b') { foreach ($sn in $styles) { if ($a -match "(?i)\b$sn\b") { $p.caption_style = $sn; $said += "captions use the $sn style"; break } } }
            $m2 = [regex]::Match($a, '(?i)\b(?:pay-?off|key[- ]?moment)\b.*?(\d+(?:\.\d+)?)\s*(?:s|sec|secs|seconds?)?\s*(earlier|sooner|later)')
            if ($m2.Success) { $d = [double]::Parse($m2.Groups[1].Value, $inv); if ($m2.Groups[2].Value -eq 'later') { $p.payoff = $cur.payoff + $d } else { $p.payoff = $cur.payoff - $d }; $said += "key moment moved to $([int]$p.payoff) seconds into the highlight" }
            $m3 = [regex]::Match($a, '(?i)\bstart\w*\b.*?(\d+(?:\.\d+)?)\s*(?:s|sec|secs|seconds?)?\s*(earlier|sooner|later)')
            if ($m3.Success) { $d = [double]::Parse($m3.Groups[1].Value, $inv); if ($m3.Groups[2].Value -eq 'later') { $p.bridge_seconds = $cur.bridge_seconds - $d } else { $p.bridge_seconds = $cur.bridge_seconds + $d }; $said += "starts $([int]$p.bridge_seconds) seconds before the key moment" }
            elseif ($a -match '(?i)\b(shorter|faster|tighter|trim)\b') { $p.bridge_seconds = $cur.bridge_seconds - 4; $said += "shorter build-up ($([int]$p.bridge_seconds) seconds before the key moment)" }
            elseif ($a -match '(?i)\b(longer|more build|start earlier|more context)\b') { $p.bridge_seconds = $cur.bridge_seconds + 5; $said += "longer build-up ($([int]$p.bridge_seconds) seconds before the key moment)" }
            if ($a -match '(?i)\bend\w*\b.{0,12}\b(sooner|earlier)\b') { $p.resolution_seconds = $cur.resolution_seconds - 2; $said += 'ends sooner after the key moment' }
            elseif ($a -match '(?i)(\bend\w*\b.{0,12}\blater\b|more reaction)') { $p.resolution_seconds = $cur.resolution_seconds + 3; $said += 'runs longer after the key moment' }
            if ($a -match "(?i)(no tease|without the tease|don'?t open on|skip the (glimpse|tease))") { $p.open_on_tease = $false; $said += 'opens straight on the build-up' }
            foreach ($ln in 'gameplay', 'story', 'fill', 'fit') { if ($a -match "(?i)\b$ln\b.{0,10}\b(layout|cut|version|format)\b|\b(as|in|to)\b\s+(the\s+)?$ln\b") { $p.layout = $ln; $said += "made as $($LayoutName[$ln])"; break } }
            if ($a -match '(?i)\b(hook|opening) cut\b' -and $layout -ne 'hook') { $p.layout = 'hook'; $said += 'made as Opening cut' }
            if ($a -match '(?i)\bwasted\b') { if ($a -match '(?i)\b(no|remove|without|take off|drop)\b') { $p.ending = 'none'; $said += 'WASTED ending removed' } else { $p.ending = 'wasted'; $said += 'WASTED ending added' } }
        }
        if (-not $said) { Finish $false "I could not work out that change with the simple rules. Connect Claude on the Home tab to ask in your own words, or try one of these: `"headline: ...`", `"re-hook: ...`", `"yellow captions`", `"no captions`", `"shorter`", `"start 5 seconds earlier`", `"key moment 2 seconds later`", `"end sooner`"." '' '' $how }
        $p.summary = 'Changed: ' + ($said -join '; ') + '.'; $p.cannot = $null
        $plan = [pscustomobject]$p
    }
    function P([string]$k) { if ($plan.PSObject.Properties[$k] -and $null -ne $plan.$k -and [string]$plan.$k -ne '') { return $plan.$k }; return $null }

    # ---------- the new values ----------
    if (Test-ClipStop) { Finish $false '' }
    $new = [ordered]@{}; foreach ($k in $cur.Keys) { $new[$k] = $cur[$k] }
    foreach ($k in @($cur.Keys)) { $v = P $k; if ($null -ne $v) { $new[$k] = $v } }
    if ($styles -notcontains [string]$new.caption_style) { $new.caption_style = $cur.caption_style }
    if (-not $LayoutKey.ContainsKey([string]$new.layout) -or $isMix) { $new.layout = $layout }      # a mix stays a mix: its layouts are changed through the shots
    $new.caption_from = ([string]$new.caption_from).ToLower(); if (@('me', 'game', 'both') -notcontains $new.caption_from) { $new.caption_from = $cur.caption_from }
    $new.ending = ([string]$new.ending).ToLower(); if (@('none', 'wasted') -notcontains $new.ending) { $new.ending = $cur.ending }
    # ---------- earlier footage: make the source highlight longer at the front ----------
    $startAsk = P 'start_second'; $endAsk = P 'end_second'; $bridgeAsk = P 'bridge_seconds'; $resAsk = P 'resolution_seconds'
    $gained = 0.0; $ext = 0.0; try { $ext = [double](P 'extend_start_seconds') } catch { Add-SilentError $_ }
    if ($null -ne $startAsk -and [double]$startAsk -lt 0) { $ext = [Math]::Max($ext, [Math]::Ceiling(-[double]$startAsk)) }
    if ($null -ne $endAsk -and [double]$endAsk -gt $dur + 0.5 -and $ExtendEnd -lt 1) { $ExtendEnd = [Math]::Ceiling([double]$endAsk - $dur) }
    $hookShaped = ($layout -eq 'hook') -or ($isMix -and $mixFormats -contains 'hook')
    $ext = [Math]::Min($ext, $leadAvail)
    if ($ext -ge 1 -and $recFile -and -not $PlanOnly) {
        $probe = Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')
        $work0 = Join-Path (Get-ClipTempDir) 'clip-review'; New-Item -ItemType Directory -Force $work0 | Out-Null
        $longer = Join-Path $work0 ("earlier-" + [Guid]::NewGuid().ToString('N') + '.mp4')
        $newStart = [Math]::Max(0.0, $at - $leadNow - $ext)
        $r0 = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $newStart.ToString('0.###', $inv), '-i', $recFile.FullName, '-t', ($dur + $ext).ToString('0.###', $inv), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $longer) 'Normal'
        $newDur = 0.0; try { $newDur = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $longer | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
        if ($r0.ExitCode -ne 0 -or $newDur -le $dur) { Remove-Item $longer -Force -ErrorAction SilentlyContinue; Finish $false 'The earlier footage could not be pulled from the recording, so nothing was changed.' '' '' $how }
        try { Move-Item -LiteralPath $longer -Destination $src -Force -ErrorAction Stop }
        catch { Remove-Item $longer -Force -ErrorAction SilentlyContinue; Finish $false 'The found clip is open somewhere else (the Found clips tab or a video player), so earlier footage could not be added. Pick another clip there or close the player, then try again.' '' '' $how }
        $gained = $newDur - $dur; $dur = $newDur
        $new.payoff = [double]$new.payoff + $gained
        Save-Meta @{ leadAdded = [Math]::Round($leadNow + $gained, 1); payoff = [Math]::Round([double]$cur.payoff + $gained, 1) }
        Remove-Item (Join-Path (Get-ClipChatDir) (($base -replace '[^\w\- ]', '_') + '.transcript.txt')) -Force -ErrorAction SilentlyContinue
        Write-Log "$($base): $([Math]::Round($gained, 1)) s of earlier footage pulled from the recording"
    }
    if ($gained -gt 0) {
        # everything pinned to a moment in the source moves later with it
        $shift = @{}
        foreach ($k0 in 'captionCues', 'sounds') { if (M $k0) { $shift[$k0] = @((M $k0) | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { $o0 = [ordered]@{}; foreach ($p0 in $_.PSObject.Properties) { $o0[$p0.Name] = $p0.Value }; foreach ($t0 in 'start', 'end', 'at') { if ($o0.Contains($t0)) { $o0[$t0] = [Math]::Round([double]$o0[$t0] + $gained, 2) } }; [pscustomobject]$o0 }) } }
        if ($shift.Count) { Save-Meta $shift }
    }
    $tailGained = 0.0
    if ($ExtendEnd -ge 1 -and $recFile -and -not $PlanOnly) {
        $probe = Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe'); $work0 = Join-Path (Get-ClipTempDir) 'clip-review'; New-Item -ItemType Directory -Force $work0 | Out-Null
        $longer = Join-Path $work0 ("later-" + [Guid]::NewGuid().ToString('N') + '.mp4')
        $curStart = [Math]::Max(0.0, $at - $leadNow - $gained)
        $r1 = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $curStart.ToString('0.###', $inv), '-i', $recFile.FullName, '-t', ($dur + [Math]::Min(60.0, $ExtendEnd)).ToString('0.###', $inv), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $longer) 'Normal'
        $newDur = 0.0; try { $newDur = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $longer | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
        if ($r1.ExitCode -eq 0 -and $newDur -gt $dur + 0.5) {
            try { Move-Item -LiteralPath $longer -Destination $src -Force -ErrorAction Stop; $tailGained = $newDur - $dur; $dur = $newDur; Save-Meta @{ tailAdded = [Math]::Round([double]$(if (M 'tailAdded') { M 'tailAdded' } else { 0 }) + $tailGained, 1) }; Write-Log "$($base): $([Math]::Round($tailGained, 1)) s of later footage pulled from the recording" }
            catch { Remove-Item $longer -Force -ErrorAction SilentlyContinue; Finish $false 'The found clip is open somewhere else (the Found clips tab or a video player), so later footage could not be added. Pick another clip there or close the player, then try again.' '' '' $how }
        } else { Remove-Item $longer -Force -ErrorAction SilentlyContinue }
    }
    $new.payoff = [Math]::Min([Math]::Max(0.0, [double]$new.payoff), [Math]::Max(0.0, $dur - 1))
    # exact start and end: asked for now, else what the clip already has (moved along if the source grew at the front)
    $clipStart = $(if ($null -ne $startAsk) { [Math]::Max(0.0, [double]$startAsk + $gained) } elseif ($null -ne $bridgeAsk) { $null } elseif ($null -ne $cur.start_second) { [double]$cur.start_second + $gained } else { $null })
    $clipEnd = $(if ($null -ne $endAsk) { [Math]::Min($dur, [double]$endAsk + $gained) } elseif ($null -ne $resAsk) { $null } elseif ($null -ne $cur.end_second) { [double]$cur.end_second + $gained } else { $null })
    if ($null -ne $clipStart -and $hookShaped) { $clipStart = [Math]::Min($clipStart, [Math]::Max(0.0, [double]$new.payoff - 2)) }
    if ($null -ne $clipEnd -and $null -ne $clipStart -and $clipEnd -lt $clipStart + 3) { $clipEnd = [Math]::Min($dur, $clipStart + 3) }
    # pulled footage with no start named: the clip should begin that much earlier, not leave the new footage unused in front of it
    if ($gained -gt 0 -and $null -eq $startAsk -and $null -eq $bridgeAsk) { if ($null -ne $clipStart) { $clipStart = [Math]::Max(0.0, $clipStart - $gained) } elseif ($hookShaped) { $new.bridge_seconds = [double]$new.bridge_seconds + $gained } }
    $new.start_second = $clipStart; $new.end_second = $clipEnd
    $new.bridge_seconds = [Math]::Min(45.0, [Math]::Max(5.0, [double]$new.bridge_seconds))
    $new.resolution_seconds = [Math]::Min(12.0, [Math]::Max(2.5, [double]$new.resolution_seconds))
    $changed = @($cur.Keys | Where-Object { [string]$cur[$_] -ne [string]$new[$_] })
    # caption word fixes: kept with the clip, newest wins for the same word
    $fixes = @(); if (M 'captionFixes') { $fixes = @((M 'captionFixes') | ForEach-Object { $_ } | Where-Object { $_ -and $_.from }) }
    $addFix = @(); if ($plan.PSObject.Properties['caption_fixes'] -and $plan.caption_fixes) { $addFix = @($plan.caption_fixes | ForEach-Object { $_ } | Where-Object { $_ -and ([string]$_.from).Trim() -and ([string]$_.from).Trim() -ne ([string]$_.to).Trim() }) }
    if ($addFix) {
        foreach ($x in $addFix) { $fixes = @($fixes | Where-Object { [string]$_.from -ine ([string]$x.from).Trim() }) + [pscustomobject]@{ from = ([string]$x.from).Trim(); to = ([string]$x.to).Trim() } }
        $changed += 'caption_fixes'
    }
    $summary = [string](P 'summary'); $cannot = [string](P 'cannot')
    if ($gained -gt 0) { $summary = ($summary + " Pulled $([int][Math]::Round($gained)) seconds of earlier footage from the full recording.").Trim() }
    if ($PlanOnly) { [pscustomobject]@{ how = $how; changed = ($changed -join ', '); summary = $summary; cannot = $cannot; new = ($new | ConvertTo-Json -Compress) } | Format-List | Out-String | Write-Output; exit 0 }

    # zooms: the plan carries the whole new list, or nothing
    $zoomsNew = $zoomsNow
    if ($plan.PSObject.Properties['zooms'] -and $null -ne $plan.zooms) {
        $zoomsNew = @($plan.zooms | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.at } | ForEach-Object {
            $tg = ([string]$_.target).ToLower(); if (@('game', 'face', 'all') -notcontains $tg) { $tg = 'game' }
            [pscustomobject]@{ at = [Math]::Round([Math]::Max(0.0, [double]$_.at) + $gained, 2); seconds = [Math]::Round([Math]::Min(8.0, [Math]::Max(0.4, [double]$_.seconds)), 2); amount = [Math]::Round([Math]::Min(2.5, [Math]::Max(1.05, [double]$_.amount)), 2); target = $tg } } | Select-Object -First 12)
    } elseif ($gained -gt 0 -and $zoomsNow) {
        $zoomsNew = @($zoomsNow | ForEach-Object { [pscustomobject]@{ at = [Math]::Round([double]$_.at + $gained, 2); seconds = $_.seconds; amount = $_.amount; target = $_.target } })   # the source got longer at the front
    }
    if ((ConvertTo-Json @($zoomsNew) -Compress) -ne (ConvertTo-Json @($zoomsNow) -Compress)) { $changed += 'zooms' }

    # cuts: the plan or the editor carries the whole new list, or nothing
    $cutsNew = $cutsNow; $cutsGiven = $null
    if ($plan.PSObject.Properties['cuts'] -and $null -ne $plan.cuts) { $cutsGiven = @($plan.cuts | ForEach-Object { $_ }) }
    if ($Remake -and $EditsFile -and (Test-Path $EditsFile)) { try { $ed0 = Get-Content $EditsFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson; if ($ed0.PSObject.Properties['cuts'] -and $null -ne $ed0.cuts) { $cutsGiven = @($ed0.cuts | ForEach-Object { $_ }) } } catch { Add-SilentError $_ } }
    if ($null -ne $cutsGiven) { $cutsNew = @($cutsGiven | Where-Object { $_ -and $null -ne $_.from -and [double]$_.to - [double]$_.from -ge 0.2 } | ForEach-Object { [pscustomobject]@{ from = [Math]::Round([Math]::Max(0.0, [double]$_.from) + $gained, 2); to = [Math]::Round([double]$_.to + $gained, 2) } } | Sort-Object from | Select-Object -First 20) }
    elseif ($gained -gt 0 -and $cutsNow) { $cutsNew = @($cutsNow | ForEach-Object { [pscustomobject]@{ from = [Math]::Round([double]$_.from + $gained, 2); to = [Math]::Round([double]$_.to + $gained, 2) } }) }
    if ((ConvertTo-Json @($cutsNew) -Compress) -ne (ConvertTo-Json @($cutsNow) -Compress)) { $changed += 'cuts' }

    # shots: the plan carries the whole new list, or nothing
    $shotsNew = $shotsNow
    if ($isMix -and $plan.PSObject.Properties['shots'] -and $null -ne $plan.shots) {
        $shotsNew = @($plan.shots | ForEach-Object { $_ } | Where-Object { $_ -and $mixPalette -contains ([string]$_.layout).ToLower() -and [double]$_.to - [double]$_.from -ge 0.5 } | ForEach-Object {
            [pscustomobject]@{ from = [Math]::Round([Math]::Max(0.0, [double]$_.from) + $gained, 2); to = [Math]::Round([double]$_.to + $gained, 2); layout = ([string]$_.layout).ToLower() } } | Sort-Object from)
    } elseif ($gained -gt 0 -and $shotsNow) { $shotsNew = @($shotsNow | ForEach-Object { [pscustomobject]@{ from = [Math]::Round([double]$_.from + $gained, 2); to = [Math]::Round([double]$_.to + $gained, 2); layout = $_.layout } }) }
    if ($isMix -and (ConvertTo-Json @($shotsNew) -Compress) -ne (ConvertTo-Json @($shotsNow) -Compress)) { $changed += 'shots' }

    # only now is it known whether anything changed: zooms, cuts and shots are worked out above
    if ($Remake -and -not $changed) { $changed = @('edits') }
    if (-not $summary -and $changed) { $summary = 'Changed: ' + (($changed | ForEach-Object { ($_ -replace '_', ' ') }) -join ', ') + '.' }
    if (-not $changed) { Finish $false $(if ($cannot) { "Nothing was changed: the tool cannot do that yet. It has been sent to the builder." } else { 'Nothing to change: the clip already matches that.' }) '' '' $how }

    # Some settings only show in the Hook cut. On another layout, remember them but do not spend minutes remaking a clip that would look the same.
    $hookOnly = 'rehook', 'bridge_seconds', 'resolution_seconds', 'open_on_tease'
    if (-not $Remake -and [string]$new.layout -ne 'hook' -and -not ($isMix -and $mixFormats -contains 'hook') -and $gained -le 0 -and -not @($changed | Where-Object { $hookOnly -notcontains $_ })) {
        Save-Meta @{ rehook = [string]$new.rehook; bridgeSeconds = [double]$new.bridge_seconds; resolutionSeconds = [double]$new.resolution_seconds; hookTease = [bool]$new.open_on_tease }
        Write-Log "$($made.Name): asked `"$($Ask.Trim())`" -> saved for the Hook cut only; this layout was not remade"
        Finish $true "Saved, but this clip was not remade because it would look the same: the re-hook line, build-up length, reaction length and tease opening only show in the Opening cut, and this is the $($LayoutName[[string]$new.layout]) version. Ask for the Opening cut to see it." $cannot $made.FullName $how
    }

    # ---------- make it again ----------
    $newLayout = [string]$new.layout
    $outFile = Join-Path $outDir ("{0} {1} {2}.mp4" -f $base, $newLayout, $tag)
    $Kept = @($Kept) + "clipStart_$newLayout", "clipEnd_$newLayout", "cuts_$newLayout", "map_$newLayout"      # map: how the finished clip lines up, so Undo puts that back too      # the exact start and end belong to this version only
    $snapshot = [ordered]@{}; foreach ($k in $Kept) { $snapshot[$k] = M $k }
    if ($gained -gt 0) { $snapshot['payoff'] = [Math]::Round([double]$cur.payoff + $gained, 1) }
    $moveLater = { param($list) @($list | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { $o0 = [ordered]@{}; foreach ($p0 in $_.PSObject.Properties) { $o0[$p0.Name] = $p0.Value }; foreach ($t0 in 'start', 'end', 'at') { if ($o0.Contains($t0)) { $o0[$t0] = [Math]::Round([double]$o0[$t0] + $gained, 2) } }; [pscustomobject]$o0 }) }
    if ($gained -gt 0) { foreach ($k0 in 'captionCues', 'sounds') { if ($null -ne $snapshot[$k0]) { $snapshot[$k0] = & $moveLater $snapshot[$k0] } } }      # so Undo puts them back in the right place in the longer source
    if ($Remake -and $EditsFile -and (Test-Path $EditsFile)) {
        # the editor's caption lines and sounds become the clip's own, after the old ones were kept for Undo
        $ed = Get-Content $EditsFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson; $set = @{}
        if ($ed.PSObject.Properties['captionCues'] -and $null -ne $ed.captionCues) { $set.captionCues = $(if ($gained -gt 0) { & $moveLater $ed.captionCues } else { @($ed.captionCues | ForEach-Object { $_ }) }) }
        if ($ed.PSObject.Properties['sounds'] -and $null -ne $ed.sounds) { $set.sounds = $(if ($gained -gt 0) { & $moveLater $ed.sounds } else { @($ed.sounds | ForEach-Object { $_ }) }) }
        if ($set.Count) { Save-Meta $set }
    }   # the source is longer now, so the old payoff sits later too
    New-Item -ItemType Directory -Force $prevDir | Out-Null
    $backup = $null
    if (Test-Path $outFile) { $backup = Join-Path $prevDir (Split-Path $outFile -Leaf); Copy-Item $outFile $backup -Force }
    $history = @(); if (M 'changes') { $history = @((M 'changes') | ForEach-Object { $_ }) }
    $history += [pscustomobject]@{ when = (Get-Date -Format 'yyyy-MM-dd HH:mm'); ask = $Ask.Trim(); did = $summary; layout = $newLayout }
    Save-Meta @{ title = [string]$new.headline; rehook = [string]$new.rehook; payoff = [double]$new.payoff; captionStyle = [string]$new.caption_style; captions = [bool]$new.captions
                 bridgeSeconds = [double]$new.bridge_seconds; resolutionSeconds = [double]$new.resolution_seconds; hookTease = [bool]$new.open_on_tease; ending = [string]$new.ending; "clipStart_$newLayout" = $clipStart; "clipEnd_$newLayout" = $clipEnd; "cuts_$newLayout" = @($cutsNew); captionFrom = [string]$new.caption_from; captionFixes = @($fixes); zooms = @($zoomsNew) }
    if ($isMix) { Save-Meta @{ $shotsKey = @($shotsNew) } }

    $o = [ordered]@{}; foreach ($pp in $settingsRaw.PSObject.Properties) { $o[$pp.Name] = $pp.Value }
    foreach ($l in $LayoutKey.Keys) { $o[$LayoutKey[$l]] = ($l -eq $newLayout) }
    if (@('mix', 'alt') -contains $newLayout) { $o.layoutMix = $true; $o.mixVariant = $newLayout; $o.mixLayouts = @($mixPalette); $o.mixHook = [bool]($mixFormats -contains 'hook') }
    $o.blur = $o.layoutFit; $o.crop = $o.layoutFill; $o.editKit = $false; $o.hook = $true
    $o.hookText = [string]$new.headline; $o.rehookText = [string]$new.rehook; $o.captionStyle = [string]$new.caption_style; $o.captions = [bool]$new.captions
    $o.ending = [string]$new.ending; $o.captionFrom = [string]$new.caption_from
    $o.clipStart = $(if ($null -ne $clipStart) { $clipStart } else { -1 }); $o.clipEnd = $(if ($null -ne $clipEnd) { $clipEnd } else { -1 })
    $o.hookTease = [bool]$new.open_on_tease; $o.bridgeSeconds = [double]$new.bridge_seconds; $o.resolutionSeconds = [double]$new.resolution_seconds
    $work = Join-Path (Get-ClipTempDir) 'clip-review'; New-Item -ItemType Directory -Force $work | Out-Null
    $sf = Join-Path $work ("change-settings-" + [Guid]::NewGuid().ToString('N') + '.json'); [IO.File]::WriteAllText($sf, ($o | ConvertTo-Json -Depth 5), $utf8)
    if (Test-ClipStop) { Remove-Item $sf -Force -ErrorAction SilentlyContinue; Finish $false '' }
    Set-ClipJobFile 'making' 40 "Making $($made.Name) again with the change."
    $started = Get-Date
    Write-Log "$($made.Name): asked `"$($Ask.Trim())`" -> $summary (read by $how)"
    $proc = Start-ClipChild -Wait -Script (Join-Path $PSScriptRoot 'Convert-Clip.ps1') -More "-Path `"$src`" -PeakOffset $(([double]$new.payoff).ToString('0.0', $inv)) -SettingsOverride `"$sf`" -Quiet$(Get-ClipStopArg)"
    Remove-Item $sf -Force -ErrorAction SilentlyContinue

    $fresh = (Test-Path $outFile) -and ((Get-Item $outFile).LastWriteTime -ge $started.AddSeconds(-2)) -and ((Get-Item $outFile).Length -gt 0)
    if (-not $fresh) {
        # put everything back the way it was
        if ($backup -and (Test-Path $backup)) { Copy-Item $backup $outFile -Force }
        $back = @{}; foreach ($k in $Kept) { $back[$k] = $snapshot[$k] }; Save-Meta $back
        $why = ''
        try { $hit = Get-Content $LogFile -Tail 40 | Where-Object { $_ -match 'NOT A CLIP|FAILED' -and $_.Contains($base) } | Select-Object -Last 1; if ($hit) { $why = ' ' + (($hit -replace '^\S+\s+\S+\s+\[format\]\s*', '') -replace [regex]::Escape("$base.mp4: "), '') } } catch { Add-SilentError $_ }
        if ($why -match 'Permission denied') { $why = ' The clip file is open somewhere else (a video player, CapCut or another Clip Studio window). Close that and try again.' }
        Finish $false "The clip could not be made with that change, so the old version was kept.$why" $cannot '' $how
    }
    $pv = $null; if ($backup) { $pv = [pscustomobject]@{ file = (Split-Path $outFile -Leaf); values = [pscustomobject]$snapshot } }
    Save-Meta @{ changes = @($history | Select-Object -Last 12); prev = $pv; "prev_$newLayout" = $pv }
    try {
        $mp = (Read-All | Where-Object { $_.clip -eq $base } | Select-Object -First 1)."map_$newLayout"
        if ($mp) { $lenOut = 0.0; try { $lenOut = [double]::Parse((& (Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $outFile | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
            $summary = ($summary + " What came out: the clip is $([Math]::Round($lenOut, 1)) seconds long and shows source seconds $([Math]::Round([double]$mp.s0, 1)) to $([Math]::Round([double]$mp.e, 1))$(if ([double]$mp.T0 -gt 0) { ", after a $([Math]::Round([double]$mp.T0, 1)) second tease" }).").Trim() }
    } catch { Add-SilentError $_ }
    Finish $true $summary $cannot $outFile $how
} catch {
    Write-Log "change failed: $($_.Exception.Message)"
    Finish $false "Something went wrong: $($_.Exception.Message)"
}
