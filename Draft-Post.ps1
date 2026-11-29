# Drafts the TikTok post for one clip in Highlights\Posted: a hook line, a search-friendly description and
# hashtags, plus the best moment for the cover. Claude watches stills from the clip, reads what is said in it,
# and uses what is known about the clip from when it was found.
# Uses the Claude command-line tool with your Claude sign-in (no API key). Saved to postdrafts.json (CLIP_POSTDRAFTS_FILE;
# the hashtags the streamer always wants come from postqueue.json, CLIP_POSTQUEUE_FILE: Post-Queue-Model.ps1).
#   .\Draft-Post.ps1 -Path "<clip in Highlights\Posted>" [-Force] [-Answers "<text>"]
#   .\Draft-Post.ps1 -Predraft      every clip in Highlights\Posted that the rule lets go on and that has no caption yet, one at a time, oldest first
# ASCII-only source; glyphs are character codes.
[CmdletBinding(DefaultParameterSetName = 'One')]
param([Parameter(Mandatory = $true, ParameterSetName = 'One')][string]$Path, [Parameter(ParameterSetName = 'One')][switch]$Force,
      [Parameter(ParameterSetName = 'One')][string]$Answers,   # the streamer's answers to Claude's questions about this clip, used for a better draft
      [Parameter(Mandatory = $true, ParameterSetName = 'Predraft')][switch]$Predraft)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Post-Queue-Model.ps1')      # the files (Get-PostFile), the drafts (Read-PostDrafts, Save-PostDraft), the queue
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [draft] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$utf8 = New-Object Text.UTF8Encoding($false)
$prefsFile = Get-PostFile 'postqueue.json'

function Read-Drafts { return (Read-PostDrafts) }
# Several drafts can finish close together: they take turns writing the shared file (Save-PostDraft holds the app's lock).
function Save-Draft([string]$key, $value) { Save-PostDraft $key $value }

# Pre-drafting: this same script for each clip still without a caption, in this process, one after another. The rule decides which clips (Get-PostedGate,
# Stages.ps1); a clip whose draft fails gets the plain caption, so it is not tried again. At most as many rounds as there are clips.
if ($Predraft) {
    . (Join-Path $PSScriptRoot 'Stages.ps1')
    $done = 0; $rounds = @(Get-PostQueue).Count
    for ($i = 0; $i -lt $rounds; $i++) {
        $next = Get-PostPredraftNext (Get-PostQueue)
        if (-not $next) { break }
        Write-Log "pre-drafting $($next.Name)"
        try { [void](& $PSCommandPath -Path $next.Path) } catch { Write-Log "pre-drafting $($next.Name) failed: $($_.Exception.Message)"; break }
        $done++
    }
    "pre-drafted $done"
    return
}

$clip = Get-Item -LiteralPath $Path
$key = $clip.Name
if (-not $Force) { $d = (Read-Drafts).$key; if ($d -and $d.caption) { "already drafted"; return } }
Save-Draft $key ([pscustomobject]@{ status = 'drafting'; started = (Get-Date -Format 's') })

$title = ($clip.BaseName -replace '\s*\([^)]*\)\s*$', '').Trim()
$layout = if ($clip.BaseName -match '\(([^)]*)\)\s*$') { $Matches[1] } else { '' }
$always = Get-ContentTag
if (Test-Path $prefsFile) { try { $p = Get-Content $prefsFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson; if ($p.always -ne $null) { $always = [string]$p.always } } catch { Add-SilentError $_ } }
$alwaysTags = @([regex]::Matches($always, '#[\w]+') | ForEach-Object { $_.Value })

function Get-Fallback([string]$why) {
    $tags = @($alwaysTags + $(if ((Get-ContentKind) -eq 'gameplay') { @('#gaming') } else { @() })) | Select-Object -Unique
    return [pscustomobject]@{ status = 'fallback'; caption = "$title`n`n$($tags -join ' ')"; hook = $title; description = ''; hashtags = $tags; keywords = @(); cover = 0; note = $why; made = (Get-Date -Format 's') }
}

try {
    # What is already known about the clip: Clip Studio keeps notes next to each found clip (clips.json).
    $meta = $null
    $root = Get-HighlightsRoot
    foreach ($f in Get-ChildItem $root -Recurse -Filter clips.json -ErrorAction SilentlyContinue) {
        try { foreach ($e in @((Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ })) { if ($e.title -and ([string]$e.title).Trim() -eq $title) { $meta = $e } } } catch { Add-SilentError $_ }
    }

    $viaGw = $false; try { $viaGw = ((Get-AnthropicKey) -eq 'gateway') } catch { Add-SilentError $_ }      # another AI, or a pilot with a co-pilot
    $cli = Get-ClaudeCli
    if (-not $cli -and -not $viaGw) { Save-Draft $key (Get-Fallback 'Claude is not available on this PC, so this is a plain caption.'); Write-Log "$key : no Claude, plain caption"; return }

    $work = Join-Path (Get-ClipTempDir) ("clip-draft-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $work | Out-Null
    try {
        $ffmpeg = Get-ClipFfmpeg; $probe = Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')
        $dur = 30.0; try { $dur = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), [Globalization.CultureInfo]::InvariantCulture) } catch { Add-SilentError $_ }
        # Six stills across the clip, stamped with their time, in one picture.
        $times = @(0.08, 0.25, 0.42, 0.58, 0.75, 0.92 | ForEach-Object { [Math]::Round($dur * $_, 1) })
        $i = 0
        foreach ($t in $times) { $i++; [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $t.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture), '-i', $clip.FullName, '-frames:v', '1', '-vf', 'scale=360:-2', (Join-Path $work ("s{0}.jpg" -f $i)))) }
        $stamps = for ($k = 1; $k -le $times.Count; $k++) { "s$k.jpg at $($times[$k - 1]) s" }
        $speech = ''; try { $speech = Get-SpeechText $clip.FullName 0 ([int][Math]::Ceiling($dur)) } catch { Add-SilentError $_ }

        $req = New-Object Text.StringBuilder
        [void]$req.AppendLine("Clip: `"$title`" ($layout layout, vertical, $([Math]::Round($dur)) seconds), $(if ((Get-ContentKind) -eq 'gameplay') { 'a ' + (Get-ContentTopic) + ' stream clip' } else { 'a ' + (Get-ContentKind) + ' clip' + $(if (Get-ContentTopic) { ' about ' + (Get-ContentTopic) }) }).")
        if ($meta) {
            foreach ($f in 'reason', 'story', 'hook', 'payoff_what', 'why') { if ($meta.$f) { [void]$req.AppendLine("Note from when it was picked ($f): $([string]$meta.$f)") } }
        }
        [void]$req.AppendLine("`nWhat is said in the clip (streamer and game characters mixed, not labelled):`n$(if ($speech) { $speech } else { '(nothing clear)' })")
        [void]$req.AppendLine("`nStills from the clip, to look at with the Read tool: $($stamps -join '; ').")
        [void]$req.AppendLine("`nHashtags the streamer always wants included: $(if ($alwaysTags) { $alwaysTags -join ' ' } else { '(none)' }).")
        # Earlier questions and the streamer's answers: facts to rely on.
        $prev = $null; try { $prev = (Read-Drafts).$key } catch { Add-SilentError $_ }
        if (-not $Answers -and $prev -and $prev.answers) { $Answers = [string]$prev.answers }
        if ($Answers) {
            $qs = if ($prev -and $prev.questions) { (@($prev.questions) | ForEach-Object { "- $_" }) -join "`n" } else { '' }
            [void]$req.AppendLine("`nYou asked the streamer about this clip:`n$qs`nTheir answer (treat it as fact): $Answers")
        }
        [IO.File]::WriteAllText((Join-Path $work 'request.md'), $req.ToString(), $utf8)

        $brief = @'
You write TikTok posts for a GTA 6 streamer's clips. For the clip described in request.md, write the caption and hashtags that give it the best chance on TikTok, where many viewers arrive through TikTok search.

How TikTok captions work best:
- The first line is all most viewers see before "more". Make it a hook under 70 characters that makes someone want to watch to the end, in the streamer's voice: casual, reaction-style, at most one emoji. It must match what really happens; never promise something the clip does not show.
- Then one or two short natural sentences that say what happens using the words people actually type into TikTok search, for example "GTA 6 police chase", "GTA 6 funny NPC", "GTA 6 glitch", "Vice City", the mission or character names if they are clear from the clip. Natural language, not a list of keywords.
- Optionally end the description with a short question that invites comments, only if it fits.
- Hashtags: 3 to 6. One or two broad ones (#gta6, #gta), two to four specific ones about what happens (#gta6funny, #gta6glitch, #gtaclips, #vicecity and the like). Include the streamer's always-included tags. Skip #fyp, #foryou and #viral: they add nothing. No spaces inside a hashtag.
- keywords: the 3 to 5 search phrases this clip should rank for.
- cover: the second that makes the best cover image (clear action or a strong face), between 0 and the clip length.
- Do not make up names, places or events that are not in the clip or the notes.

When you are missing context that would make the post clearly better or keep it accurate, ask. For example: you cannot tell what the joke is, who a character or friend on stream is, which mission this is, or whether something was a glitch or on purpose. Ask at most 3 short, specific questions the streamer can answer in a few words. Still write your best draft now from what you can see, and keep it accurate without the answers. If you have enough to go on, ask nothing (an empty list). Never ask about things you can see or read in the clip.
'@
        $briefFile = Join-Path $PSScriptRoot 'viral-brief.txt'
        if (Test-Path $briefFile) { $brief += "`n`nWhat is working for GTA 6 short clips right now:`n" + [IO.File]::ReadAllText($briefFile, [Text.Encoding]::UTF8) }
        [IO.File]::WriteAllText((Join-Path $work 'brief.md'), (Convert-BriefForContent $brief), $utf8)

        $schema = @{ type = 'object'; additionalProperties = $false; required = @('hook', 'description', 'hashtags', 'keywords', 'cover', 'note', 'questions')
            properties = @{ hook = @{ type = 'string' }; description = @{ type = 'string' }; hashtags = @{ type = 'array'; items = @{ type = 'string' } }
                            keywords = @{ type = 'array'; items = @{ type = 'string' } }; cover = @{ type = 'number' }; note = @{ type = 'string' }
                            questions = @{ type = 'array'; items = @{ type = 'string' } } } }
        $prompt = 'Read request.md in the current folder, look at each still it names with the Read tool, then write the post following your instructions. note: one short sentence on why this caption should work.'
        $common = @('--output-format', 'json', '--json-schema', ($schema | ConvertTo-Json -Depth 10 -Compress), '--system-prompt-file', (Join-Path $work 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $o = $null
        if ($viaGw) {
            try {
                $content = @(); foreach ($sf in (Get-ChildItem $work -Filter 's?.jpg' | Sort-Object Name)) { $content += @{ type = 'image'; source = @{ type = 'base64'; media_type = 'image/jpeg'; data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sf.FullName)) } } }
                $content += @{ type = 'text'; text = ($req.ToString() + "`nThe stills are attached in order (s1 first). note: one short sentence on why this caption should work.") }
                $gwBody = @{ system = (Convert-BriefForContent $brief); output_config = @{ format = @{ type = 'json_schema'; schema = $schema } }; messages = @(@{ role = 'user'; content = $content }) } | ConvertTo-Json -Depth 20 -Compress
                $gw = Invoke-AiMessages $gwBody 300
                $o = (([string]$gw.content[0].text).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', '') | ConvertFrom-Json
            } catch {
                Save-Draft $key (Get-Fallback "The AI could not draft it ($(([string]$_.Exception.Message).Substring(0, [Math]::Min(120, ([string]$_.Exception.Message).Length)))), so this is a plain caption.")
                Write-Log "$key : the AI failed: $($_.Exception.Message)"; return
            }
        } else {
        $r = Invoke-ClaudeCli $cli (@('-p', $prompt, '--model', 'opus') + $common) $work 300
        $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
        if (-not $j -or $j.is_error) { $r = Invoke-ClaudeCli $cli (@('-p', $prompt) + $common) $work 300; $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ } }
        if (-not $j -or $j.is_error) {
            $why = if ($j) { [string]$j.result } else { ([string]$r.Err).Trim() }
            Save-Draft $key (Get-Fallback "Claude could not draft it ($($why.Substring(0, [Math]::Min(120, $why.Length)))), so this is a plain caption.")
            Write-Log "$key : Claude failed: $why"; return
        }
        $o = $j.structured_output
        if (-not $o) { $txt = ([string]$j.result).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', ''; $o = $txt | ConvertFrom-Json }
        }

        $tags = New-Object Collections.Generic.List[string]
        foreach ($t in @($alwaysTags) + @($o.hashtags)) {
            $t = '#' + (([string]$t).Trim().TrimStart('#') -replace '\s+', '')
            if ($t.Length -gt 1 -and -not ($tags | Where-Object { $_ -ieq $t })) { $tags.Add($t) }
        }
        $tagList = @($tags | Select-Object -First 8)
        $caption = ([string]$o.hook).Trim()
        if (([string]$o.description).Trim()) { $caption += "`n" + ([string]$o.description).Trim() }
        $caption += "`n`n" + ($tagList -join ' ')
        # Questions only stand while unanswered: a draft made with answers keeps them as the record.
        $qs = @($o.questions | Where-Object { ([string]$_).Trim() } | Select-Object -First 3)
        if ($Answers) { $qs = @(if ($prev -and $prev.questions) { $prev.questions }) }
        Save-Draft $key ([pscustomobject]@{ status = 'ready'; caption = $caption; hook = [string]$o.hook; description = [string]$o.description; hashtags = $tagList
                                            keywords = @($o.keywords); cover = [Math]::Round([double]$o.cover, 1); note = [string]$o.note; made = (Get-Date -Format 's')
                                            questions = $qs; answers = [string]$Answers })
        Write-Log ("{0} : drafted in {1:N0}s - {2}" -f $key, $sw.Elapsed.TotalSeconds, ([string]$o.hook))
        "drafted"
    } finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
} catch {
    Save-Draft $key (Get-Fallback "Drafting failed ($($_.Exception.Message)), so this is a plain caption.")
    Write-Log "$key : drafting failed: $($_.Exception.Message)"
}
