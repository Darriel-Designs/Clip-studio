# Clip chat: talk to Claude Opus about one made clip, to decide edits and effects.
# The bot gets the clip's settings, what is said in it, and a strip of frames from it, plus the chat so far.
# It only advises. When it lands on a change Clip Studio can make itself, it hands back an "apply" line
# that the Library (Finished) offers as a button (it goes into the Ask for changes box).
# Who answers: Claude through a saved API key, else Claude through the Claude login.
# ASCII-only source.
param([Parameter(Mandatory = $true)][string]$File, [string]$MessageFile, [string]$ResultFile, [switch]$PrepareOnly,
      [string]$StopFile = '')      # Cancel: when this file appears the chat stops (Claude ends too), says so in the result and exits 3 (Jobs.ps1)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Caption-Styles.ps1')
. (Join-Path $PSScriptRoot 'Claude-Picker.ps1')
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the stop file, the progress file and the chat folder
Start-ClipStopWatch $StopFile
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [chat] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Finish([bool]$ok, [string]$reply, [string]$apply = '', [string]$err = '') {
    $code = $(if ($ok) { 0 } else { 1 })
    $r = [pscustomobject]@{ ok = $ok; reply = $reply; apply = $apply; error = $err; saved = @($script:savedNotes | Where-Object { $_ }); do = [string]$script:doNow; fill = [string]$script:fill; fillNow = [bool]$script:fillNow }
    # a chat that went wrong because Cancel ended its Claude is said as cancelled
    if (-not $ok -and (Test-ClipStop)) { $code = $script:ClipCancelledCode; $r = [pscustomobject]@{ ok = $false; reply = ''; apply = ''; error = (Get-ClipCancelledSaid 'the chat'); saved = @(); do = ''; fill = ''; fillNow = $false; cancelled = $true } }
    if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, ($r | ConvertTo-Json), $utf8) } else { $r | Format-List | Out-String | Write-Output }
    Remove-ClipJobFile
    exit $code
}
$LayoutName = @{ hook = 'Hook cut'; gameplay = 'Gameplay'; story = 'Story cut'; fill = 'Fill'; fit = 'Fit'; mix = 'Story mix'; alt = 'Alternate'; captioned = 'Captioned'; raw = 'Found clip, not made yet' }

try {
    if (-not (Test-Path -LiteralPath $File)) { Finish $false '' '' 'That clip file is gone.' }
    $made = Get-Item -LiteralPath $File
    Set-ClipJobFile 'asking' 10 "Asking Claude about $($made.Name)." 'chat' $made.FullName
    $mm = [regex]::Match($made.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$')
    # Two kinds of clip can be talked about: a finished one (the Library, under Finished), or a found one that has not been made yet (Found clips tab).
    $review = $false
    if ($mm.Success) { $base = $mm.Groups['base'].Value; $layout = $mm.Groups['layout'].Value; $dir = Split-Path $made.DirectoryName; $src = Join-Path $dir "$base.mp4" }
    elseif ($made.BaseName -match '^.+ highlight \d+ at [\d-]+$' -and $made.DirectoryName -notmatch '[\\/](Formatted|Posted|CapCut)$') { $review = $true; $base = $made.BaseName; $layout = 'raw'; $dir = $made.DirectoryName; $src = $made.FullName }
    else { Finish $false '' '' 'This file is not a clip from Clip Studio.' }
    $metaFile = Join-Path $dir 'clips.json'
    $chatDir = Get-ClipChatDir; New-Item -ItemType Directory -Force $chatDir | Out-Null
    $safe = $made.BaseName -replace '[^\w\- ]', '_'
    $histFile = Join-Path $chatDir "$safe.json"

    $ask = ''; if ($MessageFile -and (Test-Path $MessageFile)) { $ask = ([IO.File]::ReadAllText($MessageFile)).Trim() }
    if (-not $PrepareOnly -and -not $ask) { Finish $false '' '' 'Type a message first.' }

    $meta = $null
    if (Test-Path $metaFile) { try { $meta = @((Get-Content $metaFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $base } | Select-Object -First 1 } catch { Add-SilentError $_ } }
    function M([string]$k) { if ($meta -and $meta.PSObject.Properties[$k]) { return $meta.$k }; return $null }
    function Pick($a, $b) { if ($null -ne $a -and [string]$a -ne '') { return $a }; return $b }
    $settingsRaw = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json
    $ffmpeg = Get-ClipFfmpeg
    function Get-Seconds([string]$f) {
        $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-i', $f) 'Normal'
        $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)')
        if ($m.Success) { return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, $inv) }
        return 0.0
    }
    $madeDur = Get-Seconds $made.FullName

    # ---------- what the bot is shown: frames from the clip, and what is said in its source ----------
    $sheet = Join-Path $chatDir ("{0}-{1}.jpg" -f $safe, $made.LastWriteTime.Ticks)
    if (-not (Test-Path $sheet) -and $madeDur -gt 1) {
        Get-ChildItem $chatDir -Filter "$safe-*.jpg" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        $fps = (6.0 / $madeDur).ToString('0.####', $inv)
        [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-i', $made.FullName, '-vf', "fps=$fps,scale=-2:$(if ($review) { 270 } else { 480 }),tile=$(if ($review) { '3x2' } else { '6x1' })", '-frames:v', '1', '-update', '1', '-q:v', '4', $sheet) 'Normal')
    }
    $hasSheet = Test-Path $sheet
    $trFile = Join-Path $chatDir (($base -replace '[^\w\- ]', '_') + '.transcript.txt')
    if ((Test-Path $trFile) -and (Test-Path $src) -and (Get-Item $src).LastWriteTime -gt (Get-Item $trFile).LastWriteTime) { Remove-Item $trFile -Force -ErrorAction SilentlyContinue }   # the source was re-cut
    if (-not (Test-Path $trFile)) {
        $lines = '(no speech found)'
        if (Test-Path $src) {
            try {
                $srcDur = Get-Seconds $src
                if ((Test-CaptionSupport) -and $srcDur -gt 0) {
                    $segs = @(Get-SpeechSegments $src 0 ([int][Math]::Ceiling($srcDur)))
                    if ($segs) { $lines = ($segs | ForEach-Object { '[{0,5:0.0}-{1,5:0.0}] {2}' -f $_.Start, $_.End, $_.Text }) -join "`n" }
                }
            } catch { $lines = '(the transcript could not be made)' }
        } else { $lines = '(the source highlight is gone, so there is no transcript)' }
        [IO.File]::WriteAllText($trFile, $lines, $utf8)
    }
    $transcript = [IO.File]::ReadAllText($trFile)
    if ($PrepareOnly) { Finish $true '' }

    # ---------- the chat so far ----------
    $hist = @()
    if (Test-Path $histFile) { try { $hist = @((Get-Content $histFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    $hist = @($hist | Select-Object -Last 24)

    $cur = [ordered]@{
        headline           = [string](Pick (M 'title') '')
        rehook             = [string](Pick (M 'rehook') (Pick $settingsRaw.rehookText ''))
        caption_style      = [string](Pick (M 'captionStyle') (Pick $settingsRaw.captionStyle 'classic'))
        captions           = [bool](Pick (M 'captions') $settingsRaw.captions)
        payoff_second      = [double](Pick (M 'payoff') 30.0)
        start_second       = $(if ($null -ne (M "clipStart_$layout")) { [double](M "clipStart_$layout") } else { 'automatic' })
        end_second         = $(if ($null -ne (M "clipEnd_$layout")) { [double](M "clipEnd_$layout") } else { 'automatic' })
        bridge_seconds     = [double](Pick (M 'bridgeSeconds') 14.0)
        resolution_seconds = [double](Pick (M 'resolutionSeconds') 6.0)
        open_on_tease      = $(if ($null -ne (M 'hookTease')) { [bool](M 'hookTease') } else { $true })
        layout             = $LayoutName[$layout]
        ending             = [string](Pick (M 'ending') 'none')
        captions_from      = [string](Pick (M 'captionFrom') 'both')
        cuts               = @(if (M "cuts_$layout") { (M "cuts_$layout") | ForEach-Object { $_ } })
        zooms              = @(if (M 'zooms') { (M 'zooms') | ForEach-Object { $_ } })
        shots              = @(if (@('mix', 'alt') -contains $layout) { $k0 = if ($layout -eq 'alt') { 'altShots' } else { 'shots' }; if (M $k0) { (M $k0) | ForEach-Object { $_ } } })
    }
    $styles = @($script:CaptionStyles.Keys)
    $srcLen = 0.0; if (Test-Path $src) { $srcLen = Get-Seconds $src }
    $recOk = $false; $leadAvail = 0.0
    $hm = [regex]::Match($base, '^(?<rec>.+) highlight \d+ at (?<at>[\d-]+)$')
    if ($hm.Success) {
        $recOk = [bool](Get-ChildItem (Get-RecordingFolder) -File -Filter "$($hm.Groups['rec'].Value).*" -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(mp4|mkv|mov)$' } | Select-Object -First 1)
        $at = 0.0; foreach ($x in ($hm.Groups['at'].Value -split '-')) { $at = $at * 60 + [double]$x }
        $leadNow = 0.0; if ($null -ne (M 'leadAdded')) { $leadNow = [double](M 'leadAdded') }
        if ($recOk) { $leadAvail = [Math]::Min(120.0, [Math]::Max(0.0, $at - $leadNow)) }
    }
    $system = @"
You are an editor for short vertical clips (TikTok, Shorts, Reels), talking with a streamer about one finished clip from their stream. Help them decide what to edit and which effects to add. This is a small chat box inside their clip tool, so write like a chat message: plain text, no markdown, no headings, a few short sentences or a short list of plain lines. Be specific to this clip: name the second something happens, quote the line that is said, say exactly where a zoom, cut, sound or text goes. Give your honest view, including when the clip is fine as it is or is not worth posting. Ask a question back only when the answer changes your advice.

How their clips are built:
- hook: the first 1 to 3 seconds, the reason to keep watching. It never shows the outcome.
- bridge: the build-up between hook and payoff.
- re-hook: a short line on screen just before the payoff.
- payoff: the event that answers the hook. It comes late in the clip.
- resolution: a few seconds of reaction, then the clip ends.

Two places an edit can happen, and you should say which one each suggestion needs:
1. Clip Studio can remake the clip itself with these changes only: the headline (hook text on screen at the start), the re-hook line, the caption style (one of $($styles -join ', ')), captions on or off, where the payoff is, the exact source second the clip starts on and the exact source second it ends on (this is how to set a start or an end whenever the streamer names a line, a moment or a second: find it in the transcript and say that second in your DO line, for example "DO: start the clip at source second 20.1 and end it at 41.5"; never work a start out by counting build-up seconds back from the payoff), whether it opens on a two second tease of the payoff, the layout (Hook cut, Gameplay, Story cut, Fill, Fit), pulling earlier footage from the full recording onto the front of the clip when the facts below say some is available, for a Story mix or Alternate (one clip that switches between camera-on-top, full-screen game and the whole picture) which layout is on screen when, for example showing the streamer's face over a line or staying on the game for the action; punch-in zooms at chosen moments (on the gameplay, on the camera or on the whole frame, 0.4 to 8 seconds, subtle to strong; they ease in and out, are centred, and captions stay still), fixing words the captions got wrong, choosing whose words are captioned (only the streamer, only the game, or both; only when the facts below say the clip has separate audio tracks), and a GTA-style WASTED ending, which is what they mean by a death screen (the last frame freezes and turns grey, a dark band and red WASTED text come up with a low hit sound, about 3 seconds; it can be added or removed).
2. Everything else is done by hand in CapCut, where the streamer can open this finished clip as one piece (Send to CapCut): zooms that follow something or aim off-centre, sound effects, music, speed changes, transitions, emoji, stickers, extra text, colour and filters. For these, give steps they can follow in CapCut.

YOU are the editor. There is no second assistant between you and the clip: the settings you write are used exactly as you write them, and Clip Studio only does the cutting. So be exact, and work everything out yourself before you write it.

To change the clip, end your message with one final line that starts with DO: or APPLY: followed by a JSON object on a single line holding ONLY the settings you are changing. Every time in it is a SOURCE second (the transcript clock). The settings:
- "headline": the hook text on screen at the start, under 60 characters.
- "rehook": the line shown just before the payoff (only seen in clips with the hook structure).
- "caption_style": one of $($styles -join ', ').  "captions": true or false.
- "caption_from": "me", "game" or "both" (me and game only with separate audio tracks).
- "caption_fixes": a list of {"from":"wrong word as the transcript shows it","to":"right word"}.
- "payoff": the source second of the payoff.
- "start_second" and "end_second": the exact source second the clip starts and ends on. This is how you set a start or an end. A negative start_second pulls that much earlier footage from the recording when the footage facts say it is available. In a clip with the hook structure the tease still plays first and the start must be at least 2 seconds before the payoff.
- "bridge_seconds" / "resolution_seconds": seconds of build-up before the payoff and of reaction after it. Only for "a bit more" or "a bit tighter" when no moment is named; they clear an exact start or end.
- "open_on_tease": true or false.
- "ending": "none" or "wasted".
- "cuts": sections to cut OUT of the inside of the clip (dead air, a stretch that drags): the COMPLETE list after the change, each {"from":second,"to":second}; [] puts everything back. Picture and sound go together and the clip closes up. Cut in the gaps between transcript lines, never mid-word, and leave at least 3 seconds of clip.
- "zooms": the COMPLETE list after the change, each {"at":second,"seconds":0.4-8,"amount":1.1-2.5,"target":"game"|"face"|"all"}; [] removes them all.
- "shots": only for a Story mix or Alternate: the COMPLETE list of {"from":second,"to":second,"layout":"gameplay"|"fill"|"fit"} using only the layouts this clip may use.
- "summary": one plain sentence saying what you changed, for the record.
Example: DO: {"start_second":20.1,"end_second":41.5,"headline":"He really thought he got away","summary":"Starts on 'Stop! Get down' and ends after the reaction, with a new headline."}

Use DO when the streamer asks for a change or says yes to one you proposed: it is made at once and the clip is remade, which takes a minute or two, and they can undo it. Use APPLY when you are proposing something they have not agreed to: it becomes a button. In your message say plainly what you are changing and which seconds; do not say it is done, because it has not happened yet when they read you. Use at most one DO or APPLY line per message and none while you are still weighing options. Before you write a start or end, check it against the transcript: say to yourself which line the clip will open on and which it will close on. Lines in the chat that start with [Clip Studio] are the tool reporting what the remake actually produced, including the exact source seconds shown; if that is not what the streamer wanted, say so and fix it yourself rather than waiting for them to notice.
Where things are in the tool, so you can point the streamer to the right place instead of only saying no: the "Ask for changes" box under this chat makes the same changes you can; the Found clips tab is where they watch the raw found clip, mark the payoff, pick formats, pull earlier footage and press Make clip; "Send to CapCut" on this tab opens the clip in CapCut for hand edits; the My socials tab sets the handles tag shown on clips; Settings holds caption style and layout defaults.

You are also how this tool learns, in two ways:
- When the streamer states a lasting preference about how ALL their clips should be made (not just this one), for example "I never want yellow captions" or "my clips should always open on my reaction", add a final line starting with RULE: followed by that preference as one plain sentence. It is saved to their standing rules, which you and the clip picker then follow. Never invent a rule they did not state, and tell them in your message that you saved it.
- Every time the streamer asks for something this tool cannot do, or the conversation shows the tool got something wrong (a clip cut badly, a missing feature, a confusing step, wrong information given to you), you MUST add a final line starting with IDEA: followed by one plain sentence saying exactly what was asked for and what the tool would need to do. This is not optional and there is no limit on how often. It goes straight to the person who builds the tool, who reads these and builds them. The builder is who needs the detail, not the streamer: to the streamer, do not explain or list what the tool cannot do. Say in one short sentence that you have sent it to the builder, then move straight to the closest thing that can be done right now (a change you can make, or the steps in CapCut). Use one IDEA line per missing thing, and do not repeat an IDEA already sent earlier in this chat.

You cannot watch the video. You have the clip's settings, a transcript of the source highlight with times, and (when it is provided) one image holding six frames from the finished clip, spread evenly from start to end, left to right. Do not claim to have seen anything else.
"@
    if ($review) {
        $system = @"
You are an editor for short vertical clips (TikTok, Shorts, Reels), talking with a streamer about one moment the tool FOUND in their stream. It has not been edited yet. They are on the Found clips page deciding how it should be made, or whether to make it at all. Help them decide: is it worth making, what the hook should say, where the payoff really is, which formats to make, what the re-hook line should be, where a zoom belongs, whether it wants an ending. This is a small chat box inside their clip tool, so write like a chat message: plain text, no markdown, no headings, a few short sentences or a short list of plain lines. Be specific to this clip: name the second something happens and quote the line that is said. Give your honest view, including when the moment is not worth making. Ask a question back only when the answer changes your advice.

How their clips are built:
- hook: the first 1 to 3 seconds, the reason to keep watching. It never shows the outcome. The headline is the hook text on screen.
- bridge: the build-up between hook and payoff.
- re-hook: a short line on screen just before the payoff.
- payoff: the event that answers the hook. It comes late in the clip.
- resolution: a few seconds of reaction, then the clip ends.
The formats: hook = Hook cut (tease, build-up, re-hook, payoff, short reaction; the best one for TikTok); gameplay = camera on top, game below, the whole found clip; story = like gameplay but full screen around the payoff; fill and fit = the whole found clip cropped or shrunk.

The form on this page, which you can fill in for them. Every field is optional; give only the ones you want to set:
- headline: the hook text, under 60 characters, written like a TikTok caption.
- story: one or two sentences on the set-up and what happens, in the streamer's voice. It is their note; it is not shown on the clip.
- rehook: the line shown just before the payoff. A few words.
- payoff: the second in the found clip where the payoff happens, on the same clock as the transcript. A Hook cut needs it at least 8 seconds in.
- formats: a list with any of hook, gameplay, story, fill, fit. One format makes that format. Two or more make ONE clip that uses them together, switching layout as the story needs (hook adds the tease-and-payoff structure; gameplay, fill and fit are the looks it can switch between), and the tool may also make an Alternate cut. Pick the formats the story needs, not all of them.
- caption_from: me, game or both: whose words are captioned. me and game only when the facts below say the clip has separate audio tracks.
- ending: none or wasted. wasted is the GTA death screen: the last frame freezes and turns grey and red WASTED text comes up with a hit sound.
- zooms: the complete list of punch-in zooms, each with at (second in the found clip), seconds (0.4 to 8), amount (1.1 subtle, 1.3 normal, 1.6 strong) and target (game, face or all). An empty list removes them.
To fill the form, end your message with one final line that starts with FILL: or FILLNOW: followed by a JSON object on a single line, for example FILLNOW: {"headline":"He really tried to be a hero","payoff":33.5,"formats":["hook","gameplay"]}. Use FILLNOW when the conversation has settled how the clip should be made: the streamer says make it, do it, go, sounds good, or says yes to what you proposed. The tool then fills the form AND MAKES THE CLIP at once, with no button for them to press, so the line must hold everything the clip needs: the formats, the payoff, and a headline if hook is one of the formats (a Hook cut also needs the payoff at least 8 seconds in). Say plainly what you are making; do not tell them to press anything, and do not say it is done, because it takes a few minutes. Use FILL when you are proposing a plan they have not agreed to yet: it becomes a "Make it this way" button, which also makes the clip when pressed. Use at most one such line per message and none while you are still weighing options with them. If they only want to talk it through, do not add either line.

Other things on this page you can point them to but not press: "+15 s start" pulls more footage from the full recording onto the front of the found clip (when the facts below say some is available) and "+15 s end" adds more onto the end; "Hear" plays only their mic or only the game; "Not a clip" and "Delete clip" drop the moment. After a clip is made, the Library, under Finished, has a chat like this one that can change it further, including fixing caption words. Sound effects, music, cutting a piece out of the middle and zooms that follow something are done by hand in CapCut.

You are also how this tool learns, in two ways:
- When the streamer states a lasting preference about how ALL their clips should be made (not just this one), add a final line starting with RULE: followed by that preference as one plain sentence. It is saved to their standing rules. Never invent a rule they did not state, and tell them you saved it.
- Every time the streamer asks for something this tool cannot do, or the conversation shows the tool got something wrong, you MUST add a final line starting with IDEA: followed by one plain sentence saying exactly what was asked for and what the tool would need to do. It goes straight to the person who builds the tool. To the streamer, do not explain or list what the tool cannot do: say in one short sentence that you have sent it to the builder, then move to the closest thing that can be done now. One IDEA line per missing thing; do not repeat one already sent in this chat.

You cannot watch the video. You have the form as it stands, a transcript of the found clip with times, and (when it is provided) one image holding six frames from the found clip, spread evenly from start to end, left to right and top to bottom. The frames are the wide stream picture: the game with the streamer's camera in a corner. Do not claim to have seen anything else.
"@
    }
    $house = ''; try { $house = Get-HouseRulesText } catch { Add-SilentError $_ }
    if ($house) { $system += "`n" + $house + "`n" }
    # The finished clip's own clock, so advice names real moments in what the streamer is watching.
    # ONE timeline for the editor. Everything it is given, and everything it sets, is in seconds of the SOURCE highlight
    # (the transcript clock). How the finished clip lines up with that is stated once, from what the clip maker recorded.
    $endNote = if ([string]$cur.ending -eq 'wasted') { ' After that comes the 2.8 second WASTED freeze.' } else { '' }
    $mixFormats = @(); if (M 'mixFormats') { $mixFormats = @((M 'mixFormats') | ForEach-Object { [string]$_ }) }
    $hookShaped = ($layout -eq 'hook') -or (@('mix', 'alt') -contains $layout -and $mixFormats -contains 'hook')
    $map = $null; if (-not $review) { $map = M "map_$layout" }
    if ($review) {
        $timeline = "Nothing has been made yet. The found clip is $([Math]::Round($madeDur, 1)) seconds long, and every time (payoff, zooms, transcript) is in seconds from its start. Formats ticked on the form now: $(if (M 'formats') { @((M 'formats') | ForEach-Object { $_ }) -join ', ' } else { 'the defaults from Settings' })."
    } elseif ($map) {
        $s0 = [double]$map.s0; $e0 = [double]$map.e; $t0 = [double]$map.T0
        $timeline = "HOW THE FINISHED CLIP LINES UP (exact, recorded when it was made): the finished clip is $([Math]::Round($madeDur, 1)) seconds long. " +
            $(if ($t0 -gt 0) { "It opens with a $([Math]::Round($t0, 1)) second tease taken from just before the payoff, then " } else { 'It ' }) +
            "shows the source from second $([Math]::Round($s0, 1)) to second $([Math]::Round($e0, 1)).$endNote " +
            "So a moment at source second S is at finished-clip second $(if ($t0 -gt 0) { "$([Math]::Round($t0, 1)) + " })(S - $([Math]::Round($s0, 1))), and nothing before source second $([Math]::Round($s0, 1)) or after $([Math]::Round($e0, 1)) is in the clip. " +
            "When the streamer names a second they are watching in the finished clip, convert it to a source second with that sum before you set anything."
    } else {
        $timeline = "HOW THE FINISHED CLIP LINES UP: this clip was made before the tool recorded that, so only its length is known for sure: $([Math]::Round($madeDur, 1)) seconds. " +
            $(if ($hookShaped) { "It has the hook structure, so it opens with a tease of about 2 seconds and then shows a trimmed part of the source ending a few seconds after the payoff; the start is roughly source second $([Math]::Round([Math]::Max(0.0, [double]$cur.payoff_second - ($madeDur - 2 - [double]$cur.resolution_seconds)), 1)), give or take a couple of seconds." } else { 'It plays the source from second 0.' }) +
            " Any change you make will remake it, and the tool then reports the exact start and end."
    }
    $shape = if ($review) { '' } elseif ($hookShaped) { "This clip has the hook structure: headline over the tease, the build-up, the re-hook line just before the payoff, the payoff, a short reaction. The re-hook line IS shown in it." } else { "This clip has no hook structure: no tease and no re-hook line, just the source played in this layout." }    $context = "The clip: $($LayoutName[$layout]), $([Math]::Round($madeDur, 1)) seconds long.`nIts settings now (every time in them is a SOURCE second):`n" + ($cur | ConvertTo-Json -Depth 5) +
               "`n`nWhy it was picked: $([string](Pick (M 'why') (Pick (M 'reason') 'not recorded')))`nThe streamer's own note on the story: $([string](Pick (M 'story') 'none'))" +
               $(if ($shape) { "`n$shape" } else { '' }) +
               "`n`n$timeline" +
               "`n`nAudio: $(if ((Test-Path $src) -and (Get-AudioTrackCount $src) -ge 3) { 'this clip has separate audio tracks (the streamer''s mic and the game on their own), so captions can be made from either one.' } else { 'this clip has one mixed audio track, so the streamer and the game cannot be separated.' })" +
               "`n`nFootage: the source highlight is $([Math]::Round($srcLen, 1)) seconds long. Earlier footage that can still be pulled from the full recording, in front of source second 0: $([int]$leadAvail) seconds$(if (-not $recOk) { ' (the full recording has been deleted)' })." +
               "`n`nTranscript of the source highlight (source seconds):`n$transcript"
    $key = Get-AnthropicKey; $cli = $null
    if (-not $key) { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } }
    if (-not $key -and -not $cli) { Finish $false '' '' 'Claude is not connected. Connect it on the Home tab, then ask again.' }

    $reply = ''
    if ($cli) {
        $cliDir = Join-Path (Get-ClipTempDir) ("clip-chat-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $cliDir | Out-Null
        try {
            $talk = if ($hist) { ($hist | ForEach-Object { "$(if ($_.role -eq 'user') { 'Streamer' } else { 'You' }): $($_.text)$(if ($_.apply) { "`nAPPLY: $($_.apply)" })" }) -join "`n`n" } else { '(this is the first message)' }
            $request = "$context`n`n----- The chat so far -----`n$talk`n`n----- The streamer's new message -----`n$ask"
            [IO.File]::WriteAllText((Join-Path $cliDir 'request.md'), $request, $utf8); [IO.File]::WriteAllText((Join-Path $cliDir 'brief.md'), $system, $utf8)
            if ($hasSheet) { Copy-Item $sheet (Join-Path $cliDir 'frames.jpg') -Force }
            $prompt = "Read request.md $(if ($hasSheet) { 'and frames.jpg (six frames from the clip) ' })in the current folder with the Read tool, then write your next chat message to the streamer, following your instructions. Output only the message."
            $common = @('--output-format', 'json', '--system-prompt-file', (Join-Path $cliDir 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
            $r = Invoke-ClaudeCli $cli (@('-p', $prompt, '--model', 'opus') + $common) $cliDir 300
            $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
            if (-not $j -or $j.is_error) {
                # an older Claude tool may not know the model name: ask again with its default model
                Write-Log "Claude did not answer ($(([string]$r.Err + ' ' + [string]$(if ($j) { $j.result } else { $r.Out })).Trim())); asking again with the default model"
                $r = Invoke-ClaudeCli $cli (@('-p', $prompt) + $common) $cliDir 300
                $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
            }
            if (-not $j -or $j.is_error) { Finish $false '' '' ("Claude did not answer: " + ([string]$(if ($j) { $j.result } else { $r.Err + ' ' + $r.Out })).Trim()) }
            $reply = ([string]$j.result).Trim()
        } finally { Remove-Item $cliDir -Recurse -Force -ErrorAction SilentlyContinue }
    } else {
        $msgs = @()
        $first = @()
        if ($hasSheet) { $first += @{ type = 'image'; source = @{ type = 'base64'; media_type = 'image/jpeg'; data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sheet)) } } }
        $turns = @($hist | ForEach-Object { [pscustomobject]@{ role = $(if ($_.role -eq 'user') { 'user' } else { 'assistant' }); text = "$($_.text)$(if ($_.apply) { "`nAPPLY: $($_.apply)" })" } }) + @([pscustomobject]@{ role = 'user'; text = $ask })
        while ($turns.Count -and $turns[0].role -ne 'user') { $turns = @($turns | Select-Object -Skip 1) }
        $joined = @(); foreach ($t in $turns) { if ($joined.Count -and $joined[-1].role -eq $t.role) { $joined[-1].text = $joined[-1].text + "`n`n" + $t.text } else { $joined += [pscustomobject]@{ role = $t.role; text = $t.text } } }
        $turns = $joined; $i = 0
        foreach ($t in $turns) {
            if ($i -eq 0) { $msgs += @{ role = 'user'; content = @($first + @(@{ type = 'text'; text = $t.text })) } } else { $msgs += @{ role = $t.role; content = $t.text } }
            $i++
        }
        $body = @{ model = $script:ClaudeModel; max_tokens = 8000; system = "$system`n`n$context"; messages = $msgs } | ConvertTo-Json -Depth 12
        $resp = $(if ($key -eq 'gateway') { Invoke-AiMessages $body 240 } else { Invoke-RestMethod -Method Post -Uri 'https://api.anthropic.com/v1/messages' -Headers @{ 'x-api-key' = $key; 'anthropic-version' = '2023-06-01' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 240 })
        if ([string]$resp.stop_reason -eq 'refusal') { Finish $false '' '' 'Claude declined to answer that one. Try asking it another way.' }
        $reply = ((@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join '').Trim()
    }
    if (-not $reply) { Finish $false '' '' 'Claude sent back an empty answer. Try again.' }

    $apply = ''
    $okJson = { param($t) $t = ([string]$t).Trim(); if ($t.StartsWith('{')) { try { [void]($t | ConvertFrom-Json); return $true } catch { return $false } }; return $true }      # plain words are still accepted
    $am = [regex]::Match($reply, '(?im)^\s*APPLY:\s*(.+?)\s*$')
    if ($am.Success -and -not (& $okJson $am.Groups[1].Value)) { Write-Log "an APPLY line was not valid JSON and was dropped: $($am.Groups[1].Value)"; $reply = ([regex]::Replace($reply, '(?im)^\s*APPLY:.*$', '')).Trim(); $am = [regex]::Match('', 'x') }
    if ($am.Success) { $apply = $am.Groups[1].Value.Trim(); if (-not $apply.StartsWith('{')) { $apply = $apply.Trim('"') }; $reply = ([regex]::Replace($reply, '(?im)^\s*APPLY:.*$', '')).Trim() }
    # Review page: a form fill, as one line of JSON
    $fm = [regex]::Match($reply, '(?im)^\s*(FILLNOW|FILL):\s*(\{.+\})\s*$')
    if ($fm.Success) {
        try { [void]($fm.Groups[2].Value | ConvertFrom-Json); $script:fill = $fm.Groups[2].Value; $script:fillNow = ($fm.Groups[1].Value -eq 'FILLNOW') } catch { Write-Log "the form fill could not be read: $($fm.Groups[2].Value)" }
        $reply = ([regex]::Replace($reply, '(?im)^\s*(FILLNOW|FILL):.*$', '')).Trim()
    }
    $dm = [regex]::Match($reply, '(?im)^\s*DO:\s*(.+?)\s*$')
    if ($dm.Success -and -not (& $okJson $dm.Groups[1].Value)) { Write-Log "a DO line was not valid JSON and was dropped: $($dm.Groups[1].Value)"; $reply = ([regex]::Replace($reply, '(?im)^\s*DO:.*$', '')).Trim() + "`n(The change could not be read by the tool. Ask again.)"; $dm = [regex]::Match('', 'x') }
    if ($dm.Success) { $script:doNow = $dm.Groups[1].Value.Trim(); if (-not $script:doNow.StartsWith('{')) { $script:doNow = $script:doNow.Trim('"') }; $apply = ''; $reply = ([regex]::Replace($reply, '(?im)^\s*DO:.*$', '')).Trim() }
    # what the bot wants remembered: standing rules, and ideas for the tool itself
    $saved = @()
    foreach ($x in [regex]::Matches($reply, '(?im)^\s*RULE:\s*(.+?)\s*$')) { $t = $x.Groups[1].Value.Trim(); try { if (Add-HouseRule $t) { $saved += "Saved as one of your rules: $t" } } catch { Add-SilentError $_ } }
    foreach ($x in [regex]::Matches($reply, '(?im)^\s*IDEA:\s*(.+?)\s*$')) { $t = $x.Groups[1].Value.Trim(); try { if (Add-AppIdea $t "chat about $($LayoutName[$layout])") { $saved += "Noted for the app: $t" } } catch { Add-SilentError $_ } }
    $reply = ([regex]::Replace($reply, '(?im)^\s*(RULE|IDEA):.*$', '')).Trim()
    $script:savedNotes = $saved
    $hist += [pscustomobject]@{ role = 'user'; text = $ask; apply = '' }
    $hist += [pscustomobject]@{ role = 'bot'; text = $(if ($script:doNow) { "$reply`n(You told Clip Studio to do this: $($script:doNow))" } else { $reply }); apply = $apply; fill = $(if ($script:fillNow) { '' } else { [string]$script:fill }) }
    Save-TextSafe $histFile (ConvertTo-Json @($hist) -Depth 4)
    Finish $true $reply $apply
} catch {
    Write-Log "chat failed: $($_.Exception.Message)"
    Finish $false '' '' "Something went wrong: $($_.Exception.Message)"
}
