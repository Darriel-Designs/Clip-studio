# Uses Claude Opus to judge highlight candidates: it reads what was said and looks at still frames,
# throws out moments where nothing happens (plain driving, menus; for a gameplay creator, loudness that is only music),
# and decides where each kept clip should start (the setup) and end (after the payoff and reaction).
# For a creator who makes reactions the judge gets a brief of its own (Get-PickerBrief): there the music is the subject.
#
# Needs an Anthropic API key in the ANTHROPIC_API_KEY environment variable (user or machine level).
# Dot-source this file, then call Invoke-ClaudePicker.

$script:ClaudeModel = 'claude-opus-5-5'

# Get-AnthropicKey now lives in Common.ps1, with the AI seats.

# The filter for one still of the command-line route: 640 wide, stamped with its second in bold Arial. On Windows exactly the line it always was (the Fonts
# folder's arialbd.ttf); elsewhere the same face from this machine's font folders (Platform.ps1's Get-ClipFontFile when it is there, else Get-ClipFontDirs: a Mac
# keeps it as Supplemental/Arial Bold.ttf). A machine with neither gets the still without its stamp rather than no still at all (drawtext fails with no font file).
function Get-PickerStampFont {
    if (Test-ClipIsWindows) { return 'C\:/Windows/Fonts/arialbd.ttf' }
    $f = $null
    if (Get-Command Get-ClipFontFile -ErrorAction SilentlyContinue) { try { $f = Get-ClipFontFile -Name 'arialbd' } catch { $f = $null } }
    if (-not $f) { foreach ($d in @(Get-ClipFontDirs)) { foreach ($n in 'Arial Bold.ttf', 'arialbd.ttf', 'Arial.ttf', 'arial.ttf') { $c = Join-Path $d $n; if (Test-Path -LiteralPath $c) { $f = $c; break } }; if ($f) { break } } }
    if (-not $f) { return '' }
    return (([string]$f -replace '\\', '/') -replace ':', '\:' -replace "'", '')      # a filter's path: forward slashes, the colon escaped, inside single quotes
}
function Get-PickerStampFilter([string]$label) {
    $font = Get-PickerStampFont
    if (-not $font) { return 'scale=640:-2' }
    return "scale=640:-2,drawtext=fontfile='$font':text='$label':x=12:y=10:fontsize=34:fontcolor=white:box=1:boxcolor=black@0.65:boxborderw=8"
}

function Get-FrameBase64([string]$ffmpeg, [string]$file, [double]$atSec) {
    $tmp = Join-Path (Get-ClipTempDir) ("frame-{0}.jpg" -f [Guid]::NewGuid().ToString('N'))
    try {
        $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([Math]::Max(0, $atSec)).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture), '-i', $file, '-frames:v', '1', '-vf', 'scale=640:-2', '-q:v', '5', $tmp)
        if ($r.ExitCode -ne 0 -or -not (Test-Path $tmp)) { return $null }
        return [Convert]::ToBase64String([IO.File]::ReadAllBytes($tmp))
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}

# The judge's brief for gameplay (the app's first brief, written for a GTA 6 streamer and retargeted by topic).
$script:PickerBriefGameplay = @'
You are the short-form editor for a GTA 6 streamer. From a long stream recording you get candidate moments, each with a timed transcript and still frames. Most were nominated because the audio got loud; some because the talking picked up or the streamer's own microphone spiked while the overall sound stayed ordinary. Each candidate says which. A quiet moment can be the better clip: a dry line, a roast, a slow realisation. Decide which ones make a clip a viewer would watch to the end on TikTok or YouTube Shorts, and where each clip should start and end.

Keep a moment only if something actually happens: a chase, crash, shootout, death or arrest, a funny or surprising exchange, a strong reaction from the streamer, or a mission beat with a clear payoff. Reject plain driving with nothing going on, menus, loading screens, idle talk, and moments where the loudness is just music, sirens or engine noise.

What the words mean (the streamer uses them this way, so do you):
- hook: the first 1 to 3 seconds. The reason to keep watching. It raises a question and never shows the outcome.
- bridge: the build-up between hook and payoff. Only what a viewer needs to understand what is about to happen.
- re-hook: a short line just before the payoff, for a viewer about to leave: something is coming.
- payoff: the event that answers the hook. It comes late, in the last third of the clip. Nothing important happens after it.
- resolution: the few seconds of reaction or aftermath after the payoff. Then the clip ends.
A moment with no hook or no payoff is not a clip: set keep to false. A payoff a few seconds into the clip is wrong by definition, because the viewer has to be hooked first and then wait for it.

Things to know:
- The transcript is a single audio track: the streamer's voice and the game characters' dialogue are mixed together and not labelled. Use context to tell them apart. The streamer's webcam is in the frames (right side), so you can judge their reaction from it.
- Times are seconds from the start of that candidate's window.
- start: as late as possible while a viewer can still follow what happens, at the start of a sentence, never mid-sentence. The first two seconds should already be interesting. end: just after the payoff or the reaction lands. Most clips should be 10 to 35 seconds; go up to 60 only if the whole stretch keeps escalating.
- payoff: the second of the main event; the edit cuts to full-screen gameplay around it. It must be at least 8 seconds after start (so there is a bridge) and in the last third of the clip. end is 3 to 7 seconds after payoff.
- title: a short hook for the clip, under 60 characters, written like a TikTok caption.
- hook: one plain sentence saying what grabs a viewer in the first two seconds of this clip, or what would if the clip opened on it.
- payoff_what: one plain sentence saying what the payoff is: the thing that happens that makes the clip worth watching to the end. For a clip you reject, say what is missing.
- score: 1 to 10, how likely a viewer is to watch the clip to the end.

Return every candidate, with keep set to false for the ones to throw out.
'@

# The judge's brief for a creator who makes reactions. Music playing is the subject there, never a reason to reject.
$script:PickerBriefReactions = @'
You are the short-form editor for a creator who makes REACTION videos: they play a song, a video or a clip and react to it on camera. From a long recording you get candidate moments, each with a timed transcript and still frames. The recording was understood before anything was nominated, so most candidates were nominated because a song stops there and the reaction to it follows, or because something loud happened while it played. Each candidate says which, and names the song when its name is known. Some were nominated only because the sound got loud or the talking picked up. Decide which ones make a clip a viewer would watch to the end on TikTok or YouTube Shorts, and where each clip should start and end.

The rule above all the others: a reaction clip must show what is being reacted to. A viewer who never hears the song or sees the thing cannot follow the reaction, and that is a bad clip however strong the reaction is. So every clip you keep includes some of the song (or the video) itself, the part the reaction is about, and then the reaction to it. Music playing is the subject of these clips. It is never, by itself, a reason to throw a moment out.

Keep a moment only if there is a real reaction in it: a strong feeling on a face, a laugh, disbelief, a sharp take, a verdict worth quoting, a specific line about the song (its name, the bar they quote, exactly what they think of it). Prefer their specific words to general ones such as "that was crazy". Throw out a stretch where the song just plays and nobody reacts, flat or polite talk that says nothing, talk about something else, and a remark that only makes sense to someone who saw what came minutes earlier.

What the words mean (the creator uses them this way, so do you):
- hook: the first 1 to 3 seconds. The reason to keep watching. It raises a question and never shows the outcome.
- bridge: the build-up between hook and payoff. Only what a viewer needs to understand what is about to happen. In a reaction it is the part of the song the reaction is about.
- re-hook: a short line just before the payoff, for a viewer about to leave: something is coming.
- payoff: the event that answers the hook. In a reaction it is the moment the reaction lands. It comes late, in the last third of the clip. Nothing important happens after it.
- resolution: the few seconds of reaction or aftermath after the payoff. Then the clip ends.
A moment with no hook or no payoff is not a clip: set keep to false. A payoff a few seconds into the clip is wrong by definition, because the viewer has to be hooked first and then wait for it.

Things to know:
- The transcript is one sound track: the creators' voices and the song are mixed together. Lines marked (song playing) were heard while the song played and may be the song's own words. Never treat a lyric as something the creator said, and never use one as the title. Lines with no mark were said while nothing played: those are the creators' own words.
- A candidate may say which song is being reacted to and when it plays in the window. If it says the name could not be established, do not name the song.
- The frames show the creators on camera and, when it is on screen, the player or the video they are reacting to. Judge the reaction from their faces.
- Times are seconds from the start of that candidate's window.
- start: early enough that the viewer hears or sees what is being reacted to (several seconds of the song, ideally the line or the moment the reaction is about), at the start of a sentence or a line of the song, never mid-word. end: just after the reaction lands. Most clips should be 15 to 45 seconds; go up to 60 only if the whole stretch keeps building.
- payoff: the second the reaction lands (the song stops and they speak, the laugh, the verdict). It must be at least 8 seconds after start (so there is a bridge) and in the last third of the clip. end is 3 to 7 seconds after payoff.
- title: the headline burned onto the first seconds of the clip, in big letters. Write it yourself, about THIS moment: three to six words that make one specific claim a viewer could argue with (for example "The final chorus got him", "He called it before the drop", "Nobody expected this on track three"). It is a whole thought: never a sentence that trails off, never ends in dots. It is never a line of the song, never the song's title by itself, and never just the first words somebody said. Do not name the song unless its name was given to you. No hashtags, no emoji, no "wait for it", no question to the viewer. If you cannot write a claim about this moment, leave the title empty: the clip then gets no headline, which is better than a weak one.
- hook: one plain sentence saying what grabs a viewer in the first two seconds of this clip, or what would if the clip opened on it.
- payoff_what: one plain sentence saying what the payoff is: the thing that happens that makes the clip worth watching to the end. For a clip you reject, say what is missing.
- score: 1 to 10, how likely a viewer is to watch the clip to the end.

Return every candidate, with keep set to false for the ones to throw out.
'@

# The brief the judge is given, whole, for what this creator makes ("What you make" on the Home tab). BOTH routes to the
# AI use this one text: the Claude login and the API. For Reactions it is the reactions brief; for everything else the
# brief written for gameplay, retargeted by Convert-BriefForContent.
function Get-PickerBrief {
    $system = if ((Get-ContentKind) -eq 'reaction') { $script:PickerBriefReactions } else { $script:PickerBriefGameplay }
    # Research on what is going viral right now, kept in a file so it can be refreshed without touching code.
    $briefFile = Join-Path $PSScriptRoot 'viral-brief.txt'
    if (Test-Path $briefFile) { $system += "`n`n" + [IO.File]::ReadAllText($briefFile, [Text.Encoding]::UTF8) }
    $house = ''; try { $house = Get-HouseRulesText } catch { Add-SilentError $_ }
    if ($house) { $system += "`n`n" + $house }
    return (Convert-BriefForContent $system)
}

# Sends one request to the judge by whichever route is set up (the Claude login, an API key, or the shared gateway)
# and returns its answer as an object, or $null with the reason in the log. Both judges use it: the one that picks
# clips by window (Invoke-ClaudePicker) and the one that picks moments (Invoke-MomentJudge). $notes: the page the
# Claude-login route reads from a file; $content: the same page with its pictures, as the API route sends it.
function Send-JudgeRequest([string]$system, $schema, $content, [string]$key, [string]$cli, [string]$cliDir, [string]$notes, [string]$recording, [string]$logFile, [string]$listName = 'clips') {
    function Log([string]$m) { try { Add-Content -Path $logFile -Value ("{0}  [claude] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch {} }
    $result = $null
    if ($cli) {
        # ----- Route 2: the Claude command-line tool, using the signed-in Claude account -----
        try {
            $utf8 = New-Object Text.UTF8Encoding($false)
            [IO.File]::WriteAllText((Join-Path $cliDir 'candidates.md'), $notes, $utf8)
            [IO.File]::WriteAllText((Join-Path $cliDir 'brief.md'), $system, $utf8)
            if ($env:CLIP_CLAUDE_DRYRUN) { Log "dry run (command-line route): files written to $cliDir"; return $null }
            $prompt = 'Read candidates.md in the current folder. Then use the Read tool to look at every picture it names (c01.jpg, c02.jpg and so on): each is a grid of stills from one candidate, stamped with the second. Then give your answer for every candidate, following your instructions.'
            $cliArgs = @('-p', $prompt, '--output-format', 'json', '--json-schema', ($schema | ConvertTo-Json -Depth 30 -Compress), '--system-prompt-file', (Join-Path $cliDir 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $r = Invoke-ClaudeCli $cli $cliArgs $cliDir 900
            if ($r.TimedOut) { Log 'Claude (your login) did not answer within 15 minutes; using the loudness picker instead'; return $null }
            $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch {}
            if (-not $j) { Log "Claude (your login) gave no readable answer (exit $($r.ExitCode)): $(([string]$r.Err + ' ' + [string]$r.Out).Trim().Substring(0, [Math]::Min(300, ([string]$r.Err + ' ' + [string]$r.Out).Trim().Length))); using the loudness picker instead"; return $null }
            if ($j.is_error) { Log "Claude (your login) could not do it: $([string]$j.result); using the loudness picker instead"; return $null }
            Log ("{0}: judged by Claude through your Claude login{3} in {1:N0}s ({2} steps). No API charge; it counts toward your plan's usage." -f ([IO.Path]::GetFileName($recording)), $sw.Elapsed.TotalSeconds, $j.num_turns, $(if ($r.PSObject.Properties['Login'] -and [string]$r.Login) { " ($([string]$r.Login))" } else { '' }))
            if ($r.PSObject.Properties['Switch'] -and [string]$r.Switch) { Log ([string]$r.Switch) }
            if ($j.structured_output) { $result = $j.structured_output }
            else { $txt = ([string]$j.result).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''; try { $result = $txt | ConvertFrom-Json } catch { Log "could not read Claude's answer: $($_.Exception.Message)"; return $null } }
            if (-not $result -or -not $result.$listName) { Log "Claude's answer had no $listName list; the answer was not used"; return $null }
        } finally { if (-not $env:CLIP_CLAUDE_DRYRUN) { Remove-Item $cliDir -Recurse -Force -ErrorAction SilentlyContinue } }
    }
    if (-not $cli) {
    # ----- Route 1: the API, with a saved key -----
    $body = @{
        model = $script:ClaudeModel
        max_tokens = 16000
        thinking = @{ type = 'adaptive' }
        output_config = @{ effort = 'high'; format = @{ type = 'json_schema'; schema = $schema } }
        fallbacks = 'default'
        system = $system
        messages = @(@{ role = 'user'; content = $content.ToArray() })
    }
    $json = $body | ConvertTo-Json -Depth 30 -Compress
    # For testing: write the request to a file instead of sending it.
    if ($env:CLIP_CLAUDE_DRYRUN) { [IO.File]::WriteAllText($env:CLIP_CLAUDE_DRYRUN, $json, (New-Object Text.UTF8Encoding($false))); Log "dry run: request written to $($env:CLIP_CLAUDE_DRYRUN)"; return $null }

    # Other AIs, or a pilot with a co-pilot: the request goes through the shared gateway instead.
    $viaGateway = ($key -eq 'gateway')
    if ($viaGateway) {
        try {
            $sw = [Diagnostics.Stopwatch]::StartNew(); $gw = Invoke-AiMessages $json 900
            $answer = ([string]$gw.content[0].text).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''
            $result = $answer | ConvertFrom-Json
            Log ("{0}: judged by {1} in {2:N0}s" -f ([IO.Path]::GetFileName($recording)), $gw.model, $sw.Elapsed.TotalSeconds)
            if (-not $result -or -not $result.$listName) { Log "the answer had no $listName list; the answer was not used"; return $null }
        } catch { Log "the AI could not judge this recording ($($_.Exception.Message)); using the loudness picker instead"; return $null }
    }
    if (-not $viaGateway) {
    # 2. Send it.
    Add-Type -AssemblyName System.Net.Http
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromMinutes(10)
    try {
        $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, 'https://api.anthropic.com/v1/messages')
        [void]$req.Headers.TryAddWithoutValidation('x-api-key', $key)
        [void]$req.Headers.TryAddWithoutValidation('anthropic-version', '2026-10-21')
        [void]$req.Headers.TryAddWithoutValidation('anthropic-beta', 'server-side-fallback-2026-07-01')
        $req.Content = New-Object System.Net.Http.StringContent($json, [Text.Encoding]::UTF8, 'application/json')
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $resp = $client.SendAsync($req).GetAwaiter().GetResult()
        $text = [Text.Encoding]::UTF8.GetString($resp.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult())
        if (-not $resp.IsSuccessStatusCode) {
            $detail = try { ($text | ConvertFrom-Json).error.message } catch { $text.Substring(0, [Math]::Min(300, $text.Length)) }
            Log "API error $([int]$resp.StatusCode): $detail"; return $null
        }
    } catch { Log "request failed: $($_.Exception.Message)"; return $null } finally { $client.Dispose() }

    $msg = $text | ConvertFrom-Json
    $u = $msg.usage
    $cost = ([double]$u.input_tokens * 4 + [double]$u.output_tokens * 20) / 1000000
    Log ("{0}: {1} in {2:N0}s, {3} input + {4} output tokens, about `${5:N2}" -f ([IO.Path]::GetFileName($recording)), $msg.model, $sw.Elapsed.TotalSeconds, $u.input_tokens, $u.output_tokens, $cost)
    if ($msg.stop_reason -eq 'refusal') { Log 'Claude declined this request; using the loudness picker instead'; return $null }
    if ($msg.stop_reason -eq 'max_tokens') { Log 'answer was cut off; using the loudness picker instead'; return $null }
    $answer = ($msg.content | Where-Object { $_.type -eq 'text' } | Select-Object -First 1).text
    try { $result = $answer | ConvertFrom-Json } catch { Log "could not read the answer: $($_.Exception.Message)"; return $null }
    }
    }
    return $result
}

# $candidates: objects with PeakSec (seconds into the recording). Returns a list of
#   @{ PeakSec; StartSec; Length; PayoffSec; Score; Title; Reason }  for the moments worth keeping, best first,
# or $null if Claude could not be used (the caller then falls back to the loudness picker).
# $understanding (optional): what Understand-Recording.ps1 found. With it, the words come from the whole-recording
# transcript (lines heard under a song say so) and each candidate says which song is being reacted to.
function Invoke-ClaudePicker([string]$recording, $candidates, [double]$recordingLength, [string]$logFile, $understanding = $null) {
    function Log([string]$m) { try { Add-Content -Path $logFile -Value ("{0}  [claude] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch {} }
    # Two ways to reach Claude: an API key if one is saved, otherwise the Claude command-line tool signed in with
    # the user's own Claude account (no key, no separate bill).
    $key = Get-AnthropicKey; $cli = $null
    if (-not $key) { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } }
    if (-not $key -and -not $cli) { Log 'no API key saved and no Claude login connected; using the loudness picker instead'; return $null }
    $cliDir = $null; $md = New-Object Text.StringBuilder
    if ($cli) { $cliDir = Join-Path (Get-ClipTempDir) ("clip-claude-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $cliDir | Out-Null }
    $undWords = $false; if ($understanding -and (Get-Command Test-UnderstoodWords -ErrorAction SilentlyContinue)) { $undWords = Test-UnderstoodWords $understanding }
    if (-not $undWords -and -not (Test-CaptionSupport)) { Log 'Whisper is not installed; using the loudness picker instead'; return $null }
    $ffmpeg = Get-ClipFfmpeg
    $inv = [Globalization.CultureInfo]::InvariantCulture

    # 1. Gather what Claude needs for each candidate: a timed transcript and five still frames.
    $content = New-Object Collections.Generic.List[object]
    $content.Add(@{ type = 'text'; text = "Recording: $([IO.Path]::GetFileName($recording)), $([TimeSpan]::FromSeconds($recordingLength).ToString('h\:mm\:ss')) long. $($candidates.Count) candidate moments follow." })
    # "Moments to include" from Settings: what the streamer wants more of.
    $focus = ''; try { $focus = ([string](Get-ClipSettings).focus).Trim() } catch {}
    if ($focus) { $content.Add(@{ type = 'text'; text = "The streamer asked for these kinds of moments in particular: `"$focus`". Prefer candidates that match this and score them higher, and write titles with it in mind. Still reject moments where nothing happens." }) }
    $windows = @{}
    $n = 0
    foreach ($c in $candidates) {
        $n++
        $ws = [int][Math]::Max(0, $c.PeakSec - 60); $wl = [int][Math]::Min($recordingLength - $ws, 90)
        # a reaction to a song brings its own window: the last of the song, then the reaction
        if ($c.PSObject.Properties['WinStart'] -and $c.PSObject.Properties['WinLen']) { $ws = [int]$c.WinStart; $wl = [int]$c.WinLen }
        $windows[$n] = @{ Start = $ws; Length = $wl; Peak = $c.PeakSec }
        $at0 = ($c.PeakSec - $ws).ToString('0', $inv)
        $whyLine = switch ([string]$c.Why) {
            'reaction' { if ([string]$c.Kind -eq 'during') { "Nominated from what was understood of the recording: the loudest moment while a song played, at $at0 s (a reaction over the music)." } else { "Nominated from what was understood of the recording: a song stops here and the reaction to it follows, at about $at0 s." } }
            'talk' { "Nominated because the talking picked up, not because it was loud. The voices peak at $at0 s. Judge it on what is said." }
            'mic'  { "Nominated because the streamer's own microphone spiked at $at0 s (a shout, a laugh, a reaction), even though the overall sound was not loud." }
            default { "The audio is loudest at $at0 s." }
        }
        # which song this window is about, and when it plays in it (from the understanding; nothing is said when it is not known)
        if ($understanding -and (Get-Command Get-SongForMoment -ErrorAction SilentlyContinue)) {
            $sid = 0; if ($c.PSObject.Properties['SongId']) { $sid = [int]$c.SongId }
            $sn = Get-SongForMoment $understanding $ws $wl $sid
            if ($sn) {
                $whyLine += "`nWhat is being reacted to: " + $(if ($sn.title) { "the song `"$($sn.title)`"$(if ($sn.artist) { " by $($sn.artist)" })" } else { 'a song whose name could not be established (do not name it)' })
                $whyLine += $(if ($null -ne $sn.inClipFrom) { ". It plays from $($sn.inClipFrom) s to $($sn.inClipTo) s of this window." } else { ". It $($sn.relation -replace 'the clip', 'this window')." })
            }
        }
        $segs = if ($undWords) { @(Get-UnderstoodLines $understanding $ws $wl) } else { @(Get-SpeechSegments $recording $ws $wl) }
        $lines = if ($segs) { ($segs | ForEach-Object { '[{0,5:0.0}-{1,5:0.0}] {2}' -f ($_.Start - $ws), ($_.End - $ws), $_.Text }) -join "`n" } else { '(no speech)' }
        $content.Add(@{ type = 'text'; text = "=== Candidate $n ===`nWindow: $wl seconds, starting at $([TimeSpan]::FromSeconds($ws).ToString('h\:mm\:ss')) in the recording. $whyLine`nTranscript (seconds from window start):`n$lines`nFrames:" })
        if ($cli) {
            # For the command-line route everything goes into a folder: one notes file, and one picture per candidate
            # holding its stills side by side, each stamped with its second in the window.
            $tagN = '{0:00}' -f $n; $k = 0
            foreach ($t in -40, -20, -5, 3, 15) {
                $at = $c.PeakSec + $t
                if ($at -lt $ws -or $at -gt $ws + $wl) { continue }
                $k++
                $label = "$(($at - $ws).ToString('0', $inv)) s"
                $vf = Get-PickerStampFilter $label
                [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([Math]::Max(0, $at)).ToString('0.0', $inv), '-i', $recording, '-frames:v', '1', '-update', '1', '-vf', $vf, '-q:v', '4', (Join-Path $cliDir "c$($tagN)_$k.jpg")))
            }
            if ($k -gt 0) {
                [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-start_number', '1', '-i', (Join-Path $cliDir "c$($tagN)_%d.jpg"), '-vf', 'tile=3x2', '-frames:v', '1', '-update', '1', '-q:v', '4', (Join-Path $cliDir "c$tagN.jpg")))
                Get-ChildItem $cliDir -Filter "c$($tagN)_*.jpg" | Remove-Item -Force -ErrorAction SilentlyContinue
            }
            [void]$md.AppendLine("## Candidate $n"); [void]$md.AppendLine("Window: $wl seconds, starting at $([TimeSpan]::FromSeconds($ws).ToString('h\:mm\:ss')) in the recording. $whyLine")
            [void]$md.AppendLine("Stills: c$tagN.jpg (a grid of frames from this window, each stamped with its second)."); [void]$md.AppendLine('Transcript (seconds from window start):'); [void]$md.AppendLine($lines); [void]$md.AppendLine('')
            continue
        }
        foreach ($t in -40, -20, -5, 3, 15) {
            $at = $c.PeakSec + $t
            if ($at -lt $ws -or $at -gt $ws + $wl) { continue }
            $b64 = Get-FrameBase64 $ffmpeg $recording $at
            if ($b64) {
                $content.Add(@{ type = 'text'; text = "Candidate $n at $(($at - $ws).ToString('0', $inv)) s:" })
                $content.Add(@{ type = 'image'; source = @{ type = 'base64'; media_type = 'image/jpeg'; data = $b64 } })
            }
        }
    }

    $system = Get-PickerBrief      # one brief for both routes, chosen by what the creator makes
    $schema = @{
        type = 'object'; additionalProperties = $false; required = @('clips')
        properties = @{ clips = @{ type = 'array'; items = @{
            type = 'object'; additionalProperties = $false
            required = @('candidate', 'keep', 'score', 'start', 'end', 'payoff', 'title', 'reason', 'hook', 'payoff_what')
            properties = @{
                candidate = @{ type = 'integer' }; keep = @{ type = 'boolean' }; score = @{ type = 'integer' }
                start = @{ type = 'number' }; end = @{ type = 'number' }; payoff = @{ type = 'number' }
                title = @{ type = 'string' }; reason = @{ type = 'string' }; hook = @{ type = 'string' }; payoff_what = @{ type = 'string' }
            } } } }
    }
    $head = "Recording: $([IO.Path]::GetFileName($recording)), $([TimeSpan]::FromSeconds($recordingLength).ToString('h\:mm\:ss')) long. $($candidates.Count) candidate moments follow.`n"
    if ($focus) { $head += "`nThe streamer asked for these kinds of moments in particular: `"$focus`". Prefer candidates that match this and score them higher, and write titles with it in mind. Still reject moments where nothing happens.`n" }
    $script:ClaudeLoginLast = $null; $script:PickerLogin = $null
    $result = Send-JudgeRequest $system $schema $content $key $cli $cliDir ($head + "`n" + $md.ToString()) $recording $logFile 'clips'
    if ($cli -and $script:ClaudeLoginLast -and [string]$script:ClaudeLoginLast.Name) { $script:PickerLogin = $script:ClaudeLoginLast }      # which Claude login picked: the finder writes it with each clip
    if ($null -eq $result) { return $null }

    # 3. Turn the answer into clip times in the recording.
    $picked = foreach ($c in $result.clips) {
        $w = $windows[[int]$c.candidate]
        if (-not $w) { continue }
        Log ("candidate {0} at {1}: {2} (score {3}) {4} - {5}" -f $c.candidate, [TimeSpan]::FromSeconds($w.Peak).ToString('h\:mm\:ss'), $(if ($c.keep) { 'KEEP' } else { 'skip' }), $c.score, $c.title, $c.reason)
        if (-not $c.keep) { continue }
        $s = [Math]::Max(0, [Math]::Min([double]$c.start, $w.Length - 5)); $e = [Math]::Min([double]$w.Length, [Math]::Max([double]$c.end, $s + 8))
        if ($e - $s -gt 75) { $s = $e - 75 }
        $p = [Math]::Min($e, [Math]::Max($s, [double]$c.payoff))
        [pscustomobject]@{ PeakSec = [int]($w.Start + $p); StartSec = [int][Math]::Floor($w.Start + $s); Length = [int][Math]::Ceiling($e - $s); PayoffSec = $w.Start + $p
                           Score = [int]$c.score; Title = [string]$c.title; Reason = [string]$c.reason; Hook = [string]$c.hook; PayoffWhat = [string]$c.payoff_what }
    }
    # The comma keeps an empty list as a list, so "Claude kept nothing" is not mistaken for "Claude failed".
    return ,@($picked | Sort-Object Score -Descending)
}

# ---------- the judge for MOMENTS (Reactions recordings that were understood first) ----------
# A clip of a reaction is a small story (Reaction-Moments.ps1): the part of the song that causes the reaction, the
# reaction while it plays, and what is said after it lands. This judge is given the whole understanding and the
# moments the plain rules found, and says which become clips and exactly what is in each. Its answer is then put
# through the same rules (ConvertFrom-MomentAnswer), so what it cannot do is keep a clip with no song in it.
$script:MomentBriefReactions = @'
You are the short-form editor for a creator who makes REACTION videos: they play a song and react to it on camera. A long recording was understood before anything was picked: when each song plays, every line that was heard, and the moments the app found by its plain rules. You are given all of that, with still frames. Decide which moments become clips, and exactly what is in each one.

The owner's standard, in his own words, about a clip he rejected: "thats not a good clip cause it doesnt even show what were reacting to thats not an intelligently made clip and poor judgement". And: "we need to edit with the mindset of what the audience needs and wants to see".

A moment is a small story with three parts, in this order:
1. THE SONG PART: the part of the song that causes the reaction. The viewer must hear it. Give its seconds (song_start, song_end), inside a stretch where the song plays. Start it on the song's most meaningful line, or where a line of the song begins: a clip opens on the song, never on talk. Aim for about 75 percent song and 25 percent his best words (the song part is about three times what is said after it). There is no length to aim for and none is capped: the moment decides how long it runs.
2. THE REACTION WHILE IT PLAYS: what the creators do on camera during that part (a face, a laugh, singing along, a look at each other). Say what it is in "during", from the frames. If nothing shows, say so plainly.
3. WHAT IS SAID AFTER IT LANDS: their own words once that part has played (after_start, after_end): the verdict, the specific line about the song. End it where a sentence ends, on the line that lands. Nothing after that line is kept. Never end in the middle of a sentence, and never on a timer.

Rules that are not yours to bend:
- A moment with no song part is not a clip. Talk on its own, however good, is held back: set keep to false and say in why_held which song's clip it should close, if any. Never keep a verdict without the song that earned it.
- A cold viewer must get it. A line that points at talk the viewer never saw ("like you said", "as he mentioned earlier") is cut (list it in cuts), or the moment is held back.
- Cut dead talk. In "cuts" list every stretch of the talk after the song that should come out, by its seconds, with the reason: filler, a false start, a line that adds nothing, a line that only makes sense with earlier talk. Words only ever come out; nothing is moved or put in another order. What is left must still read as something a person would say.
- Length fits the moment. There is no length to aim for. Never pad a clip and never squeeze one.
- Quiet moments count as much as loud ones. Read the lines: a dry line said at normal volume can be the best moment in the recording. You may add a moment the app did not find (candidate 0), as long as it has a song part.
- Two moments close together may each be a clip.
- Prefer their specific words (the song's name, the bar they quote, the exact verdict) to general ones ("that was crazy").
- Lines marked (song playing) may be the song's own words. Never treat a lyric as something the creator said.

For every moment you keep, also give:
- stands_alone: one line on why a stranger who has never seen this channel can follow it.
- first_three_seconds: what the viewer sees and hears in the first three seconds of the clip. The clip opens on the song part: there is no lead-in.
- headline: three to six words, burned onto the first seconds in big letters. One specific claim about THIS moment that a viewer could argue with (for example "The final chorus got him", "He called it before the drop"). A whole thought: never trailing off, never ending in dots. Never a line of the song, never the song's title by itself, never the first words somebody said. No hashtags, no emoji, no question, no "wait for it". Do not name the song unless its name was given to you. If you cannot write a claim about this moment, leave it empty: no headline is better than a weak one.
- score: 1 to 10, how likely a stranger is to watch it to the end.

Return every candidate on the page, with keep true or false, and any moment of your own with candidate 0. All times are seconds into the recording, as on the page.
'@

# The moment judge's brief, whole. BOTH routes to the AI (the Claude login and the API) are given this one text.
function Get-MomentBrief {
    $system = $script:MomentBriefReactions
    $briefFile = Join-Path $PSScriptRoot 'viral-brief.txt'
    if (Test-Path $briefFile) { $system += "`n`n" + [IO.File]::ReadAllText($briefFile, [Text.Encoding]::UTF8) }
    $house = ''; try { $house = Get-HouseRulesText } catch { Add-SilentError $_ }
    if ($house) { $system += "`n`n" + $house }
    return (Convert-BriefForContent $system)
}

# Asks the judge about the moments of one recording. $built: what the rules found (Get-ReactionMoments). Returns the
# same shape with the judge's answer put through the rules, or $null when the AI could not be used (the caller then
# keeps the moments as the rules made them, and says so).
function Invoke-MomentJudge([string]$recording, $understanding, $built, [int]$recSeconds, [string]$logFile, [int]$seconds = 45) {
    function Log([string]$m) { try { Add-Content -Path $logFile -Value ("{0}  [claude] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch {} }
    # what this call sends, counted as it is built (the run's ledger reads it: Seats.ps1). Route stays empty until a request is really being made.
    $script:JudgeSent = [pscustomobject]@{ Route = ''; Lines = 0; Stills = 0; Login = ''; Switch = '' }
    $key = Get-AnthropicKey; $cli = $null
    if (-not $key) { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } }
    if (-not $key -and -not $cli) { Log 'no API key saved and no Claude login connected; the moments stay as the plain rules made them'; return $null }
    if (-not (Test-UnderstoodWords $understanding)) { Log 'the words of this recording were not heard, so there is nothing for the AI to judge moments on; they stay as the plain rules made them'; return $null }
    $cliDir = $null; if ($cli) { $cliDir = Join-Path (Get-ClipTempDir) ("clip-claude-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $cliDir | Out-Null }
    $ffmpeg = Get-ClipFfmpeg; $inv = [Globalization.CultureInfo]::InvariantCulture
    $page = Get-MomentJudgePage $understanding $built $recSeconds
    $script:JudgeSent.Route = $(if ($cli) { 'your Claude plan, through your login on this PC' } elseif ($key -eq 'gateway') { 'the AI you chose on the AI page' } else { 'your API key' }); $script:JudgeSent.Lines = @(([string]$page) -split "`n" | Where-Object { $_.Trim() }).Count
    $head = "Recording: $([IO.Path]::GetFileName($recording)), $([TimeSpan]::FromSeconds($recSeconds).ToString('h\:mm\:ss')) long."
    $focus = ''; try { $focus = ([string](Get-ClipSettings).focus).Trim() } catch {}
    if ($focus) { $head += "`nThe creator asked for these kinds of moments in particular: `"$focus`". Prefer moments that match, and still hold back a moment with no song part." }
    $content = New-Object Collections.Generic.List[object]; $md = New-Object Text.StringBuilder
    $content.Add(@{ type = 'text'; text = ($head + "`n`n" + $page) }); [void]$md.AppendLine($page)
    # stills for each moment the rules found: the song part opening, the middle of it, the moment it lands, the talk after, the end
    $n = 0
    foreach ($m in @($built.Moments)) {
        $n++; $tagN = '{0:00}' -f $n; $k = 0
        $times = @(([double]$m.songSpan.start + 0.5), (([double]$m.songSpan.start + [double]$m.songSpan.end) / 2), ([double]$m.songSpan.end - 1.0), ([double]$m.after.start + 2.0), ([double]@($m.pieces)[-1].end - 0.5))
        if ($cli) { [void]$md.AppendLine(''); [void]$md.AppendLine("Stills for candidate $($n): c$tagN.jpg (a grid of frames, each stamped with its second in the recording).") }
        foreach ($at in $times) {
            if ($at -lt 0 -or $at -gt $recSeconds) { continue }
            if ($cli) {
                $k++; $label = "$($at.ToString('0', $inv)) s"
                $vf = Get-PickerStampFilter $label
                [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([Math]::Max(0, $at)).ToString('0.0', $inv), '-i', $recording, '-frames:v', '1', '-update', '1', '-vf', $vf, '-q:v', '4', (Join-Path $cliDir "c$($tagN)_$k.jpg")))
            } else {
                $b64 = Get-FrameBase64 $ffmpeg $recording $at
                if ($b64) { $script:JudgeSent.Stills++; $content.Add(@{ type = 'text'; text = "Candidate $n at $($at.ToString('0', $inv)) s:" }); $content.Add(@{ type = 'image'; source = @{ type = 'base64'; media_type = 'image/jpeg'; data = $b64 } }) }
            }
        }
        if ($cli -and $k -gt 0) {
            $script:JudgeSent.Stills += $k
            [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-start_number', '1', '-i', (Join-Path $cliDir "c$($tagN)_%d.jpg"), '-vf', 'tile=3x2', '-frames:v', '1', '-update', '1', '-q:v', '4', (Join-Path $cliDir "c$tagN.jpg")))
            Get-ChildItem $cliDir -Filter "c$($tagN)_*.jpg" | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
    $system = Get-MomentBrief      # one brief for both routes
    $schema = @{
        type = 'object'; additionalProperties = $false; required = @('moments')
        properties = @{ moments = @{ type = 'array'; items = @{
            type = 'object'; additionalProperties = $false
            required = @('candidate', 'keep', 'why_held', 'song', 'song_start', 'song_end', 'during', 'after_start', 'after_end', 'cuts', 'stands_alone', 'first_three_seconds', 'headline', 'score')
            properties = @{
                candidate = @{ type = 'integer' }; keep = @{ type = 'boolean' }; why_held = @{ type = 'string' }; song = @{ type = 'integer' }
                song_start = @{ type = 'number' }; song_end = @{ type = 'number' }; during = @{ type = 'string' }; after_start = @{ type = 'number' }; after_end = @{ type = 'number' }
                cuts = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('start', 'end', 'why'); properties = @{ start = @{ type = 'number' }; end = @{ type = 'number' }; why = @{ type = 'string' } } } }
                stands_alone = @{ type = 'string' }; first_three_seconds = @{ type = 'string' }; headline = @{ type = 'string' }; score = @{ type = 'integer' }
            } } } }
    }
    $script:ClaudeLoginLast = $null
    $answer = Send-JudgeRequest $system $schema $content $key $cli $cliDir ($head + "`n`n" + $md.ToString()) $recording $logFile 'moments'
    # which Claude login the call went through, and a login passed over because it was out of usage: for the ledger and the history
    if ($cli -and $script:ClaudeLoginLast -and [string]$script:ClaudeLoginLast.Name) { $script:JudgeSent.Login = [string]$script:ClaudeLoginLast.Name; $script:JudgeSent.Switch = [string]$script:ClaudeLoginLast.Switch; $script:JudgeSent.Route = "your Claude plan, through $($script:JudgeSent.Login)" }
    if ($null -eq $answer) { return $null }
    $res = ConvertFrom-MomentAnswer $understanding $built $answer $seconds
    if ($script:JudgeSent.Login) { foreach ($m in @($res.Moments)) { $m | Add-Member -NotePropertyName aiLogin -NotePropertyValue $script:JudgeSent.Login -Force; $m | Add-Member -NotePropertyName aiSwitch -NotePropertyValue $script:JudgeSent.Switch -Force } }
    foreach ($m in @($res.Moments)) { Log ("moment at {0}: KEEP ({1}) {2}" -f (Format-MomentClock ([double]$m.songSpan.start)), $m.decidedBy, $m.headline) }
    foreach ($h in @($res.Held)) { Log ("moment at {0}: held back - {1}" -f $h.clock, $h.why) }
    return $res
}
