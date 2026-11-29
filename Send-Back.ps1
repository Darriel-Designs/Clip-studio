# Send a clip back to a stage with a note.
#
# From a clip on the Stages tab you pick a stage (Cut, Look, Sound or Check) and write a note in your own words. Then:
#   1. the version there is now is SET ASIDE, never deleted: its finished files and its notes are copied, whole, into
#      Earlier\<date and time> inside the recording's clips folder (the same place a new search sets earlier clips
#      aside), where the Library still shows and plays them;
#   2. the stage does its part again, WITHOUT the AI:
#        Cut     the plain instructions in the note that the rules can act on are carried out on the clip's pieces
#                (shorter, start later / earlier by N seconds, end earlier / later by N seconds, drop the last
#                sentence), then the clip is made again, which dresses, levels and checks it again;
#        Look    a headline written in the note ('headline: ...') is set, then the clip is made again;
#        Sound   every finished version is levelled again, then checked again;
#        Check   every finished version is checked again;
#   3. while that runs the stages from that one on are marked "to do again" (Stages.ps1 reads "sendBack");
#   4. the history gets a line for that stage, "try 2" (3, 4 ...), with the note, as you.
# A note the rules cannot act on is NOT acted on: it is kept, the history says plainly that it needs the AI, and the AI
# is not called. Nothing here sends anything anywhere.
#
#   .\Send-Back.ps1 -Run -MetaFile <clips.json> -Clip <clip name> -Stage cut -Note "shorter" [-ResultFile <json>]
# Dot-sourced (without -Run) it only gives its functions. ASCII-only source.
param([switch]$Run, [string]$MetaFile, [string]$Clip, [string]$Stage, [string]$Note, [string]$NoteFile, [string]$SettingsOverride, [string]$ResultFile, [switch]$NoRemake)

if (-not (Get-Command Update-ClipMeta -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }
if (-not (Get-Command Get-ClipStageRecord -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Stages.ps1') }
if (-not (Get-Command Get-CreatorWords -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1') }
if (-not (Get-Command Get-MomentSentences -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Reaction-Moments.ps1') }

$script:SendBackStages = @('cut', 'look', 'sound', 'check')
$script:SendBackInv = [Globalization.CultureInfo]::InvariantCulture
function Get-SendBackNumber([string]$s) { $d = 0.0; if ([double]::TryParse(($s -replace ',', '.'), [Globalization.NumberStyles]::Float, $script:SendBackInv, [ref]$d)) { return $d }; return $null }
function Format-SendBackNumber([double]$x) { return $x.ToString('0.#', $script:SendBackInv) }

# The plain instructions in a note. Returns Actions (each with Kind, Seconds, Text, Said), NeedsAi (the parts of the
# note the rules cannot act on, as written) and Note. Kinds: shorter, startLater, startEarlier, endEarlier, endLater,
# dropLast (for Cut) and headline (for Look). A part of the note that is an instruction for another stage counts as
# not acted on, and says which stage it is for.
function Read-SendBackNote([string]$Note, [string]$Stage) {
    $res = [pscustomobject]@{ Note = ([string]$Note).Trim(); Actions = @(); NeedsAi = @(); OtherStage = @() }
    if (-not $res.Note) { return $res }
    $num = '(\d+(?:[.,]\d+)?)\s*(?:s|sec|secs|second|seconds)\b'
    $acts = @(); $rest = @(); $other = @()
    # a headline is taken whole, before the note is split at its commas and full stops
    $text = $res.Note
    $hm = [regex]::Match($text, '(?i)\b(?:the\s+)?headline\s*(?:should\s+(?:be|say)|is|to|:|=)\s*["'']?(.+?)["'']?\s*$')
    if ($hm.Success -and $hm.Groups[1].Value.Trim()) {
        $a = [pscustomobject]@{ Kind = 'headline'; Seconds = $null; Text = $hm.Groups[1].Value.Trim().TrimEnd('.').Trim('"', "'"); Said = "the headline is `"$($hm.Groups[1].Value.Trim().TrimEnd('.').Trim('"', "'"))`"" }
        if ($Stage -eq 'look') { $acts += $a } else { $other += 'a headline is set at Look' }
        $text = $text.Substring(0, $hm.Index)
    }
    foreach ($part in @([regex]::Split($text, '(?i)\s*(?:[,;]|\.(?=\s|$)|\band\b|\bthen\b|\bplus\b)\s*') | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
        $p = $part.ToLower(); $a = $null
        if ($p -match "(?:drop|cut|remove|lose|take out|without|delete|skip)\s+(?:the\s+|that\s+|its\s+)?(?:very\s+)?(?:last|final|closing)\s+(?:sentence|line|thought|bit|thing(?: (?:said|they say|he says|she says))?)") { $a = [pscustomobject]@{ Kind = 'dropLast'; Seconds = $null; Text = ''; Said = 'drop the last sentence' } }
        elseif ($p -match "(?:start|starts|open|opens|begin|begins)(?:\s+it)?\s+(?:(?:about|around)\s+)?$num\s+(later|earlier|sooner)" -or $p -match "(?:start|starts|open|opens|begin|begins)(?:\s+it)?\s+(later|earlier|sooner)(?:\s+by)?\s+(?:(?:about|around)\s+)?$num") {
            $n = $null; $way = ''; foreach ($g in 1, 2) { $v = Get-SendBackNumber $Matches[$g]; if ($null -ne $v) { $n = $v } else { $way = $Matches[$g] } }
            $a = [pscustomobject]@{ Kind = $(if ($way -eq 'later') { 'startLater' } else { 'startEarlier' }); Seconds = $n; Text = ''; Said = "start $(if ($way -eq 'later') { 'later' } else { 'earlier' }) by $(Format-SendBackNumber $n) s" }
        }
        elseif ($p -match "(?:end|ends|stop|stops|finish|finishes)(?:\s+it)?\s+(?:(?:about|around)\s+)?$num\s+(later|earlier|sooner)" -or $p -match "(?:end|ends|stop|stops|finish|finishes)(?:\s+it)?\s+(later|earlier|sooner)(?:\s+by)?\s+(?:(?:about|around)\s+)?$num") {
            $n = $null; $way = ''; foreach ($g in 1, 2) { $v = Get-SendBackNumber $Matches[$g]; if ($null -ne $v) { $n = $v } else { $way = $Matches[$g] } }
            $a = [pscustomobject]@{ Kind = $(if ($way -eq 'later') { 'endLater' } else { 'endEarlier' }); Seconds = $n; Text = ''; Said = "end $(if ($way -eq 'later') { 'later' } else { 'earlier' }) by $(Format-SendBackNumber $n) s" }
        }
        elseif ($p -match "(?:start|starts|open|opens|begin|begins)(?:\s+it)?\s+(?:a\s+(?:bit|little)\s+)?(later|earlier|sooner)\b" -or $p -match "^(?:it\s+)?starts?\s+too\s+(late|early|soon)") {
            $w = $Matches[1]; $later = ($w -in 'later', 'early', 'soon')
            $a = [pscustomobject]@{ Kind = $(if ($later) { 'startLater' } else { 'startEarlier' }); Seconds = 2.0; Text = ''; Said = "start $(if ($later) { 'later' } else { 'earlier' }) (no number was given, so 2 s)" }
        }
        elseif ($p -match "$num\s+shorter" -or $p -match "shorter\s+by\s+(?:(?:about|around)\s+)?$num" -or $p -match "(?:cut|trim|lose|take)\s+(?:off\s+)?(?:(?:about|around)\s+)?$num\b") { $n = Get-SendBackNumber $Matches[1]; $a = [pscustomobject]@{ Kind = 'shorter'; Seconds = $n; Text = ''; Said = "shorter by $(Format-SendBackNumber $n) s" } }
        elseif ($p -match "\bshorter\b|\btoo long\b|\btighter\b|\btighten\b|\bshorten\b|\btrim it\b") { $a = [pscustomobject]@{ Kind = 'shorter'; Seconds = $null; Text = ''; Said = 'shorter' } }
        if ($a) { if ($Stage -eq 'cut') { $acts += $a } else { $other += "`"$part`" is done at Cut" } }
        else { $rest += $part }
    }
    $res.Actions = @($acts); $res.NeedsAi = @($rest); $res.OtherStage = @($other)
    return $res
}

# The creator's own sentences that a moment still shows, in order. A sentence is a REAL one: worked out from everything
# that was said (the understanding's word times), not from the pieces, because a cut between two pieces leaves a gap
# that would look like a sentence end. Each has s, e, text, Shown (the words of it the clip still shows, as text),
# ShownCount and LastKept ($true when the clip shows its last word, so the clip could end on it).
function Get-SendBackSentences($moment, $u) {
    $ps = @($moment.pieces | ForEach-Object { $_ } | Where-Object { $_ }); if (-not $ps.Count -or -not $u) { return @() }
    $from = [double]$ps[0].start; if ($moment.after -and $null -ne $moment.after.start) { $from = [Math]::Max($from, [double]$moment.after.start - 0.5) }
    $ws = @(Get-MomentTalkWords $u $from ([double]$ps[-1].end + 0.5)); if (-not $ws.Count) { return @() }
    # a word is in a piece when it starts in it and not in the air kept after its last word (a piece runs on for a moment after
    # the last word it keeps, and the first word of the NEXT sentence can start inside that air: it is not part of the clip)
    $in = { param($w) @($ps | Where-Object { [double]$w.s -ge [double]$_.start - 0.06 -and [double]$w.s -lt [double]$_.end - 0.2 }).Count -gt 0 }
    $kept = @($ws | Where-Object { & $in $_ })
    # the moment says what its last words are ("after.words"): a word or two of the next sentence that start inside the air at the
    # end of the last piece are not the clip's (seen on the trial: "purposeful." ends at 300.88 and "It" starts at 300.88)
    $lastSaid = ''; if ($moment.after -and [string]$moment.after.words) { $lastSaid = Get-MomentKey ((([string]$moment.after.words).Trim() -split '\s+')[-1]) }
    if ($lastSaid -and $kept.Count) { $k = $kept.Count - 1; $n = 0; while ($k -ge 0 -and $n -lt 4 -and (Get-MomentKey ([string]$kept[$k].w)) -ne $lastSaid) { $k--; $n++ }; if ($n -gt 0 -and $n -lt 4 -and $k -ge 0) { $kept = @($kept[0..$k]) } }
    $out = @()
    foreach ($s in @(Get-MomentSentences $ws)) {
        $mine = @($s.words | Where-Object { $w = $_; @($kept | Where-Object { [object]::ReferenceEquals($_, $w) }).Count -gt 0 })
        if (-not $mine.Count) { continue }
        $out += [pscustomobject]@{ s = [double]$s.s; e = [double]$s.e; text = [string]$s.text; ended = [string]$s.ended; Shown = ((@($mine | ForEach-Object { [string]$_.w })) -join ' '); ShownCount = $mine.Count
                                   FirstShown = [double]$mine[0].s; LastKept = [object]::ReferenceEquals($mine[-1], @($s.words)[-1]) }
    }
    return @($out)
}
# What is said inside one stretch of the recording, as text (for saying which words a cut took out).
function Get-SendBackWords($u, [double]$from, [double]$to) { if (-not $u) { return '' }; return ((@(Get-MomentTalkWords $u $from $to | Where-Object { [double]$_.s -ge $from - 0.06 -and [double]$_.s -lt $to - 0.2 } | ForEach-Object { [string]$_.w })) -join ' ') }

# Carries the plain instructions of a note out on a moment (the note kept in clips.json: its pieces, its three parts).
# $recStart and $clipLength say what footage the found clip holds: nothing outside it can be shown.
# Returns Moment (a changed copy, or $null when nothing changed), Did (what was done, in plain words) and NotDone.
function Edit-MomentForNote($moment, $u, $actions, [double]$recStart, [double]$clipLength) {
    $m = $moment | ConvertTo-Json -Depth 9 | ConvertFrom-ClipJson
    $did = @(); $not = @(); $changed = $false; $r = $script:MomentRules; $clipEnd = $recStart + $clipLength
    $whose = 'your note'; if ([string]$script:SendBackWhose) { $whose = [string]$script:SendBackWhose }; $cutBy = 'you'; if ($whose -like '*Gate*') { $cutBy = 'the rules' }      # who asked: you, or the Gate (the app's own send-back)
    $m.pieces = @($m.pieces | ForEach-Object { $_ } | Sort-Object { [double]$_.start })
    $m.cuts = @($m.cuts | ForEach-Object { $_ } | Where-Object { $_ }); $m.notes = @($m.notes | ForEach-Object { $_ } | Where-Object { $_ })
    foreach ($a in @($actions)) {
        $ps = @($m.pieces); if (-not $ps.Count) { $not += "$($a.Said): this clip has no pieces on record"; continue }
        switch ([string]$a.Kind) {
            'startLater' {
                $n = [double]$a.Seconds; $room = ([double]$ps[0].end - [double]$ps[0].start) - $r.MinPiece
                if ($room -lt 0.5) { $not += "$($a.Said): the opening piece is too short to lose any of it"; break }
                $n2 = [Math]::Min($n, $room); $old = [double]$ps[0].start; $ps[0].start = [Math]::Round($old + $n2, 2)
                if ($m.songSpan -and [double]$m.songSpan.start -lt [double]$ps[0].start) { $m.songSpan.start = [double]$ps[0].start }
                $m.cuts = @($m.cuts) + @([pscustomobject][ordered]@{ start = [Math]::Round($old, 2); end = [double]$ps[0].start; seconds = [Math]::Round($n2, 2); why = "${whose}: start later by $(Format-SendBackNumber $n) s"; kind = 'yours'; by = $cutBy; words = ''; quiet = $false })
                $did += "It now opens $(Format-SendBackNumber $n2) s later, at $(Format-MomentClock ([double]$ps[0].start)) of the recording$(if ($n2 -lt $n - 0.05) { " (you asked for $(Format-SendBackNumber $n) s; any more and the opening piece would be under a second)" }). The cut is where you put it, not on a pause."; $changed = $true
            }
            'startEarlier' {
                $n = [double]$a.Seconds; $room = [double]$ps[0].start - $recStart
                if ($room -lt 0.2) { $not += "$($a.Said): the found clip has no footage before where this clip opens"; break }
                $n2 = [Math]::Min($n, $room); $ps[0].start = [Math]::Round([double]$ps[0].start - $n2, 2)
                if ($m.songSpan -and $m.songSpan.start -gt [double]$ps[0].start) { $m.songSpan.start = [double]$ps[0].start }
                $did += "It now opens $(Format-SendBackNumber $n2) s earlier, at $(Format-MomentClock ([double]$ps[0].start)) of the recording$(if ($n2 -lt $n - 0.05) { " (you asked for $(Format-SendBackNumber $n) s; the found clip holds no more footage before it)" })."; $changed = $true
            }
            'endEarlier' {
                $n = [double]$a.Seconds; $room = ([double]$ps[-1].end - [double]$ps[-1].start) - $r.MinPiece
                if ($room -lt 0.5) { $not += "$($a.Said): the last piece is too short to lose any of it. `"Drop the last sentence`" takes a whole sentence off"; break }
                $n2 = [Math]::Min($n, $room); $old = [double]$ps[-1].end; $ps[-1].end = [Math]::Round($old - $n2, 2)
                $m.cuts = @($m.cuts) + @([pscustomobject][ordered]@{ start = [double]$ps[-1].end; end = [Math]::Round($old, 2); seconds = [Math]::Round($n2, 2); why = "${whose}: end earlier by $(Format-SendBackNumber $n) s"; kind = 'yours'; by = $cutBy; words = ''; quiet = $false })
                if ($m.after) { $m.after.end = [double]$ps[-1].end; $m.after.endsOn = "where you put it ($(Format-SendBackNumber $n2) s earlier than the sentence end the rules chose)"; if ($m.after.PSObject.Properties['endsOnSentence']) { $m.after.endsOnSentence = $false } }
                $did += "It now ends $(Format-SendBackNumber $n2) s earlier. That may be inside a sentence: Check says so if it is."; $changed = $true
            }
            'endLater' {
                $n = [double]$a.Seconds; $room = $clipEnd - [double]$ps[-1].end
                if ($room -lt 0.2) { $not += "$($a.Said): the found clip has no footage after where this clip ends"; break }
                $n2 = [Math]::Min($n, $room); $ps[-1].end = [Math]::Round([double]$ps[-1].end + $n2, 2)
                if ($m.after) { $m.after.end = [double]$ps[-1].end; $m.after.endsOn = "where you put it ($(Format-SendBackNumber $n2) s later than the sentence end the rules chose)"; if ($m.after.PSObject.Properties['endsOnSentence']) { $m.after.endsOnSentence = $false } }
                $did += "It now ends $(Format-SendBackNumber $n2) s later$(if ($n2 -lt $n - 0.05) { " (you asked for $(Format-SendBackNumber $n) s; the found clip holds no more footage after it)" }). That may be inside a sentence: Check says so if it is."; $changed = $true
            }
            { $_ -in 'dropLast', 'shorter' } {
                $want = 0.0; if ($a.Kind -eq 'shorter' -and $null -ne $a.Seconds) { $want = [double]$a.Seconds }
                # "shorter": as the rules themselves do it. The first thing said and the sentence the clip ends on stay; the
                # thoughts between them (the pieces in the middle) go, earliest first, one, or as many as the seconds asked for take.
                if ($a.Kind -eq 'shorter' -and $ps.Count -ge 3) {
                    $goneP = @(); $lost = 0.0
                    foreach ($p in @($ps[1..($ps.Count - 2)])) { if ($goneP.Count -and $lost -ge $want - 0.25) { break }; $goneP += $p; $lost += [double]$p.end - [double]$p.start }
                    $said = @()
                    foreach ($p in $goneP) { $wd = Get-SendBackWords $u ([double]$p.start) ([double]$p.end); if ($wd) { $said += $wd }
                        $m.cuts = @($m.cuts) + @([pscustomobject][ordered]@{ start = [double]$p.start; end = [double]$p.end; seconds = [Math]::Round([double]$p.end - [double]$p.start, 2); why = "${whose}: $($a.Said)"; kind = 'yours'; by = $cutBy; words = $wd; quiet = $true }) }
                    $saidText = ''; if ($said.Count) { $saidText = ': "' + (Get-StageShort ($said -join ' ... ') 110) + '"' }
                    $m.pieces = @($ps | Where-Object { $x = $_; @($goneP | Where-Object { [object]::ReferenceEquals($_, $x) }).Count -eq 0 })
                    $did += "$(if ($goneP.Count -eq 1) { 'One thought from the middle was' } else { "$($goneP.Count) thoughts from the middle were" }) taken out ($(Format-SendBackNumber $lost) s)$saidText. The first thing said and the sentence it ends on are kept, so it still ends where a sentence ends$(if ($want -gt 0 -and $lost -lt $want - 0.5) { " (you asked for $(Format-SendBackNumber $want) s; nothing more can go without cutting inside a thought)" })."
                    $changed = $true; break
                }
                # the last whole sentence: only when the clip can then end on the sentence before it
                $sn = @(Get-SendBackSentences $m $u)
                if (-not $sn.Count) { $not += "$($a.Said): the words of this clip are not on record, so the rules cannot tell where a sentence ends. To end sooner, say by how much (`"end earlier by 4 seconds`")"; break }
                if ($sn.Count -lt 2) { $not += "$($a.Said): what is said after the song is ONE sentence as it was heard (one full stop), and a thought is never cut inside. To end sooner all the same, say by how much (`"end earlier by 4 seconds`"): Check will then say if it stops mid-sentence"; break }
                if (-not $sn[-2].LastKept) { $not += "$($a.Said): the sentence before the last one was itself cut short in this clip, so ending on it would stop mid-sentence"; break }
                $take = 1; $gone = [double]$ps[-1].end - [double]$sn[-1].FirstShown
                while ($a.Kind -eq 'shorter' -and $gone -lt $want - 0.25 -and $take -lt $sn.Count - 1 -and $sn[$sn.Count - $take - 2].LastKept) { $take++; $gone = 0.0; $cutFrom = [double]$sn[$sn.Count - $take].FirstShown; foreach ($p in $ps) { $gone += [Math]::Max(0.0, [double]$p.end - [Math]::Max([double]$p.start, $cutFrom)) } }
                $last = $sn[$sn.Count - $take - 1]; $firstGone = $sn[$sn.Count - $take]
                $newEnd = [Math]::Min([double]$last.e + $r.PadOut, [double]$firstGone.FirstShown - 0.05); if ($newEnd -le [double]$last.e) { $newEnd = [double]$last.e + 0.05 }
                $keep = @(); $oldEnd = [double]$ps[-1].end; $lost = 0.0
                foreach ($p in $ps) { if ([double]$p.start -ge $newEnd - 0.2) { $lost += [double]$p.end - [double]$p.start; continue }; if ([double]$p.end -gt $newEnd) { $lost += [double]$p.end - $newEnd; $p.end = [Math]::Round($newEnd, 2) }; $keep += $p }
                if (-not $keep.Count) { $not += "$($a.Said): nothing would be left of the clip"; break }
                $words = (@($sn | Select-Object -Last $take | ForEach-Object { [string]$_.Shown })) -join ' '
                $m.pieces = @($keep)
                $m.cuts = @($m.cuts | Where-Object { [double]$_.start -lt $newEnd - 0.2 }) + @([pscustomobject][ordered]@{ start = [Math]::Round($newEnd, 2); end = [Math]::Round($oldEnd, 2); seconds = [Math]::Round($lost, 2); why = "${whose}: $($a.Said)"; kind = 'yours'; by = $cutBy; words = $words; quiet = $true })
                if ($m.after) {
                    $m.after.end = [Math]::Round($newEnd, 2); $m.after.words = ((@($sn | Select-Object -First ($sn.Count - $take) | ForEach-Object { [string]$_.Shown })) -join ' ')
                    $m.after.endsOn = "a sentence end (after `"$((([string]$last.text) -split '\s+')[-1])`" at $(Format-MomentClock ([double]$last.e)); $(if ($take -eq 1) { 'the sentence after it was' } else { "the $take sentences after it were" }) taken off at $whose)"
                    if ($m.after.PSObject.Properties['endsOnSentence']) { $m.after.endsOnSentence = $true }
                }
                $did += "$(if ($take -eq 1) { 'The last sentence was' } else { "The last $take sentences were" }) taken off: `"$(Get-StageShort $words 110)`". $(Format-SendBackNumber $lost) s shorter, and it still ends where a sentence ends$(if ($a.Kind -eq 'shorter' -and $want -gt 0 -and $lost -lt $want - 0.5) { " (you asked for $(Format-SendBackNumber $want) s; the first thing said is always kept, and a thought is never cut inside)" })."
                $changed = $true
            }
            default { $not += "$($a.Said): not something Cut does" }
        }
    }
    if (-not $changed) { return [pscustomobject]@{ Moment = $null; Did = @($did); NotDone = @($not) } }
    $m = Update-MomentTotals $m
    # the song is about 75 percent of a clip (W-0468): when a change leaves its share outside what Check passes, say it now
    if ([double]$m.length -gt 0) {
        $shNow = [double]$m.songSeconds / [double]$m.length; $rl = $script:MomentRules
        if ($shNow -gt [double]$rl.ShareHigh) { $did += "The song is now $([int][Math]::Round(100 * $shNow)) percent of the clip, and Check passes $([int](100 * $rl.ShareLow)) to $([int](100 * $rl.ShareHigh)) percent song (the aim is 75 percent song, 25 percent your best words). To put that right, send it back to Cut with `"start later by $([int][Math]::Ceiling(([double]$m.songSeconds - [double]$rl.SongShareAim * [double]$m.length) / (1.0 - [double]$rl.SongShareAim))) seconds`"." }
        elseif ($shNow -lt [double]$rl.ShareLow) { $did += "The song is now $([int][Math]::Round(100 * $shNow)) percent of the clip, and Check passes $([int](100 * $rl.ShareLow)) to $([int](100 * $rl.ShareHigh)) percent song (the aim is 75 percent song, 25 percent your best words), so there is too much talk. Shorten what is said, or start earlier in the song." }
    }
    $m.notes = @($m.notes) + @("Sent back to Cut with $whose. " + ($did -join ' '))
    return [pscustomobject]@{ Moment = $m; Did = @($did); NotDone = @($not) }
}

# The same for a clip that is not a moment (found by loudness): only its start and end can be moved, per finished
# version, from what that version shows now ("map_<layout>"). Returns Values (fields for clips.json), Did and NotDone.
function Edit-PlainCutForNote($meta, $actions, [string[]]$layouts) {
    $vals = @{}; $did = @(); $not = @()
    $len = 0.0; if ($null -ne $meta.recLength) { $len = [double]$meta.recLength }
    foreach ($a in @($actions)) {
        if ($a.Kind -eq 'dropLast' -or ($a.Kind -eq 'shorter' -and $null -eq $a.Seconds)) { $not += "$($a.Said): this clip was found by loudness and has no word times on record, so the rules cannot tell where a sentence ends. Give a number of seconds, or use the editor"; continue }
        $done = @()
        foreach ($lay in @($layouts)) {
            $mp = $meta."map_$lay"; if (-not $mp -or $null -eq $mp.s0 -or $null -eq $mp.e) { continue }
            $s0 = [double]$mp.s0; $e = [double]$mp.e; if ($vals.ContainsKey("clipStart_$lay")) { $s0 = [double]$vals["clipStart_$lay"] }; if ($vals.ContainsKey("clipEnd_$lay")) { $e = [double]$vals["clipEnd_$lay"] }
            $n = [double]$a.Seconds
            switch ([string]$a.Kind) {
                'startLater' { $s0 = [Math]::Min($e - 3.0, $s0 + $n) }
                'startEarlier' { $s0 = [Math]::Max(0.0, $s0 - $n) }
                'endEarlier' { $e = [Math]::Max($s0 + 3.0, $e - $n) }
                'shorter' { $e = [Math]::Max($s0 + 3.0, $e - $n) }
                'endLater' { if ($len -gt 0) { $e = [Math]::Min($len, $e + $n) } else { $e = $e + $n } }
            }
            $vals["clipStart_$lay"] = [Math]::Round($s0, 2); $vals["clipEnd_$lay"] = [Math]::Round($e, 2); $done += (Get-StageLayoutLabel $lay)
        }
        if ($done.Count) { $did += "$($a.Said): done on $($done -join ', '). The cut is where you put it, not on a pause." } else { $not += "$($a.Said): no finished version of this clip says what it shows, so there is nothing to move it from. Make the clip once first" }
    }
    return [pscustomobject]@{ Values = $vals; Did = @($did); NotDone = @($not) }
}

# Sets the version there is now aside, never deleting it: the clip's finished files and its notes are copied into
# Earlier\<date and time> inside the recording's clips folder. Returns the folder, or $null when there was nothing to keep.
function Copy-ClipAside([string]$MetaFile, [string]$ClipBase, [int]$Try = 2) {
    $dir = Split-Path $MetaFile -Parent; $fm = Join-Path $dir 'Formatted'
    $meta = Read-StageMeta $MetaFile $ClipBase
    $files = @(); if (Test-Path -LiteralPath $fm) { $files = @(Get-ChildItem -LiteralPath $fm -File -ErrorAction SilentlyContinue | Where-Object { $_.Name.StartsWith("$ClipBase ") -and $_.Name -notlike '~*' }) }
    if (-not $files.Count -and -not $meta) { return $null }
    $stamp = Get-Date -Format 'yyyy-MM-dd HH-mm-ss'; $earlier = Join-Path $dir 'Earlier'; $aside = Join-Path $earlier "$stamp before try $Try"; $k = 1
    while (Test-Path -LiteralPath $aside) { $k++; $aside = Join-Path $earlier "$stamp before try $Try ($k)" }
    New-Item -ItemType Directory -Force (Join-Path $aside 'Formatted') | Out-Null
    foreach ($f in $files) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path (Join-Path $aside 'Formatted') $f.Name) -Force -ErrorAction Stop }
    if ($meta) { Save-TextSafe (Join-Path $aside 'clips.json') (ConvertTo-Json @($meta) -Depth 9) }
    return $aside
}

# The finished versions of a clip that are on the disk now: Layout and File.
function Get-SendBackVersions([string]$MetaFile, [string]$ClipBase) {
    $fm = Join-Path (Split-Path $MetaFile -Parent) 'Formatted'; $out = @()
    if (Test-Path -LiteralPath $fm) { foreach ($f in @(Get-ChildItem -LiteralPath $fm -File -Filter '*.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.Name.StartsWith("$ClipBase ") })) { if ($f.BaseName.Substring($ClipBase.Length) -match '^ (hook|gameplay|story|fill|fit|mix|alt|captioned) \d+x\d+$') { $out += [pscustomobject]@{ Layout = $Matches[1]; File = $f } } } }
    return @($out)
}

# Sends one clip back to a stage with a note, and does that stage's part again without the AI (see the top of this
# file). $Remake: $false leaves the making, levelling and checking out (the cut and the record are still changed), for
# a caller that will run them itself. Returns Ok, Said (plain words, for the page), Did, NotDone, NeedsAi, Aside, Try.
# $From: who sent it: 'you', or 'the Gate' when the app's own routing sent it after a measured check refused the clip
# (Send-ClipBack in Seats.ps1). The record then says the rules did it, answering the Gate, and never says it was you.
function Invoke-SendBack([string]$MetaFile, [string]$ClipBase, [string]$Stage, [string]$Note, [string]$SettingsOverride = '', [bool]$Remake = $true, [string]$From = 'you') {
    $byApp = ($From -ne 'you'); $who = $(if ($byApp) { 'the rules' } else { 'you' }); $script:SendBackWhose = $(if ($byApp) { "$From's note" } else { '' })
    $res = [pscustomobject]@{ Ok = $false; Said = ''; Did = @(); NotDone = @(); NeedsAi = @(); Aside = ''; Try = 2; Stage = $Stage }
    if ($script:SendBackStages -notcontains $Stage) { $res.Said = "A clip can be sent back to Cut, Look, Sound or Check, not to '$Stage'."; return $res }
    $meta = Read-StageMeta $MetaFile $ClipBase; if (-not $meta) { $res.Said = 'This clip has nothing on record, so it cannot be sent back.'; return $res }
    $dir = Split-Path $MetaFile -Parent; $title = Get-StageTitle $Stage
    $u = Read-StageJson (Join-Path $dir 'understanding.json')
    $res.Try = @(Get-StageList2 $meta.history | Where-Object { [string]$_.key -eq "sentback:$Stage" }).Count + 2
    $parsed = Read-SendBackNote $Note $Stage; $res.NeedsAi = @($parsed.NeedsAi)
    $versions = @(Get-SendBackVersions $MetaFile $ClipBase); $layouts = @($versions | ForEach-Object { $_.Layout } | Select-Object -Unique)
    # 1. the version there is now is set aside
    try { $res.Aside = [string](Copy-ClipAside $MetaFile $ClipBase $res.Try) } catch { $res.Said = "The version there is now could not be set aside ($($_.Exception.Message)), so nothing was changed."; return $res }
    # 2. what the note asks that the rules can do
    $vals = @{}; $did = @(); $not = @($parsed.OtherStage)
    if ($Stage -eq 'cut' -and $parsed.Actions.Count) {
        if ($meta.PSObject.Properties['moment'] -and $meta.moment) {
            try { $ed = Edit-MomentForNote $meta.moment $u $parsed.Actions ([double]$meta.recStart) ([double]$meta.recLength) } finally { $script:SendBackWhose = '' }
            $did += @($ed.Did); $not += @($ed.NotDone); if ($ed.Moment) { $vals['moment'] = $ed.Moment }
        } else { $ed = Edit-PlainCutForNote $meta $parsed.Actions $layouts; $did += @($ed.Did); $not += @($ed.NotDone); foreach ($k in $ed.Values.Keys) { $vals[$k] = $ed.Values[$k] } }
    }
    if ($Stage -eq 'look') { foreach ($a in @($parsed.Actions | Where-Object { $_.Kind -eq 'headline' })) { $vals['title'] = [string]$a.Text; $vals['titleBy'] = 'you'; $vals['needsHeadline'] = $false; $did += "The headline is now `"$([string]$a.Text)`", as you wrote it." } }
    $res.Did = @($did); $res.NotDone = @($not); $script:SendBackWhose = ''
    # 3. the record: sent back, by you, and the stages from here on are to do again until they have run
    $why = @()
    if ($did.Count) { $why += 'Done without the AI: ' + ($did -join ' ') }
    if ($not.Count) { $why += 'Not done: ' + (($not | ForEach-Object { ([string]$_).TrimEnd('.') + '.' }) -join ' ') }
    if ($parsed.NeedsAi.Count) { $why += "This part of the note needs the AI to act on it, and the AI was not called: `"$($parsed.NeedsAi -join '; ')`". It is kept here for when you ask the AI yourself (Ask for changes, in the Library, under Finished)." }
    if (-not $parsed.Note) { $why += 'No note was written.' }
    $does = switch ($Stage) { 'cut' { 'The clip is made, levelled and checked again.' } 'look' { 'The clip is made again in your Brand, then levelled and checked again.' } 'sound' { 'Every finished version is levelled again, then checked again.' } default { 'Every finished version is checked again.' } }
    if (-not $layouts.Count) { $does = 'There is no finished version yet, so nothing was made again.' }
    $why += $does; if ($res.Aside) { $why += "The version before this is kept: $(Join-Path Earlier (Split-Path $res.Aside -Leaf)), and it still plays in the Library, under Finished." }
    $vals['sendBack'] = [pscustomobject][ordered]@{ stage = $Stage; note = $parsed.Note; by = $who; at = (Get-Date).ToString('s'); try = $res.Try; state = 'running'; said = ''; needsAi = @($parsed.NeedsAi); aside = $(if ($res.Aside) { Split-Path $res.Aside -Leaf } else { '' }) }
    Update-ClipMeta $MetaFile $ClipBase $vals -OnlyIfExists
    if ($byApp) { Add-ClipHistory $MetaFile $ClipBase $Stage 'the rules' "Answering ${From}: $(if ($did.Count) { $did -join ' ' } else { $does })" (($why | Where-Object { $_ -notlike 'Done without the AI:*' -and $_ -ne 'No note was written.' }) -join ' ') '' "sentback:$Stage" $res.Try }
    else { Add-ClipHistory $MetaFile $ClipBase $Stage 'you' $(if ($parsed.Note) { "Sent back to $title with a note: `"$(Get-StageShort $parsed.Note 200)`"" } else { "Sent back to $title." }) ($why -join ' ') '' "sentback:$Stage" $res.Try }
    # 4. the stage runs again, and the stages after it
    $ran = ''; $ok = $true
    try {
        if (-not $Remake) { $ran = 'The making was left to the caller.' }
        elseif (-not $layouts.Count) { $ran = 'There is no finished version yet, so there was nothing to make again.' }
        elseif ($Stage -in 'cut', 'look') { $x = Invoke-SendBackRemake $MetaFile $ClipBase $layouts $SettingsOverride; $ran = $x.Said; $ok = $x.Ok }
        elseif ($Stage -eq 'sound') { $x = Invoke-SendBackLevel $MetaFile $ClipBase $versions; $ran = $x.Said; $ok = $x.Ok }
        else { $x = Invoke-SendBackCheck $MetaFile $ClipBase $versions; $ran = $x.Said; $ok = $x.Ok }
    } catch { $ok = $false; $ran = "Doing it again failed: $($_.Exception.Message)" }
    $sb = (Read-StageMeta $MetaFile $ClipBase).sendBack | ConvertTo-Json -Depth 5 | ConvertFrom-ClipJson
    $sb.state = $(if ($ok) { 'done' } else { 'failed' }); $sb.said = $ran
    Update-ClipMeta $MetaFile $ClipBase @{ sendBack = $sb } -OnlyIfExists
    Save-ClipStages $MetaFile $ClipBase
    $now = Read-StageMeta $MetaFile $ClipBase
    $res.Ok = $ok
    $bits = @()      # (a list with two empty $(...) in a row comes out EMPTY in PowerShell 5.1, so the parts are added one by one)
    if ($did.Count) { $bits += ($did -join ' ') }
    if ($not.Count) { $bits += 'Not done: ' + ((@($not | ForEach-Object { ([string]$_).TrimEnd('.') + '.' })) -join ' ') }
    if ($parsed.NeedsAi.Count) { $bits += 'Kept, not acted on (it needs the AI, which was not called): "' + ($parsed.NeedsAi -join '; ') + '".' }
    if ($ran) { $bits += $ran }
    if ($now -and $now.stages -and $ok) { $bits += "Now: $(Get-StageTitle ([string]$now.stage)), $([string]$now.stages.([string]$now.stage).state)." }
    $res.Said = ($bits -join ' ')
    return $res
}

# Cut and Look: the clip maker makes the finished versions again (each is dressed, levelled and checked as always).
# Only the layouts the clip maker makes by itself are asked for; a mixed clip of a moment is made without its planner.
function Invoke-SendBackRemake([string]$MetaFile, [string]$ClipBase, [string[]]$layouts, [string]$SettingsOverride) {
    $dir = Split-Path $MetaFile -Parent; $found = Join-Path $dir "$ClipBase.mp4"
    if (-not (Test-Path -LiteralPath $found)) { return [pscustomobject]@{ Ok = $false; Said = 'The found clip is no longer there, so the clip could not be made again.' } }
    $meta = Read-StageMeta $MetaFile $ClipBase
    $base = $script:SettingsFile; if ($SettingsOverride -and (Test-Path -LiteralPath $SettingsOverride)) { $base = $SettingsOverride }
    $set = $null; try { $set = Get-Content -LiteralPath $base -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { $set = [pscustomobject]@{} }
    $own = @($layouts | Where-Object { $_ -in 'hook', 'gameplay', 'story', 'fill', 'fit' }); $skipped = @($layouts | Where-Object { $_ -notin 'hook', 'gameplay', 'story', 'fill', 'fit', 'mix' })
    $said = @(); $ok = $true; $before = @{}; foreach ($l in $layouts) { $ck = $meta."check_$l"; $before[$l] = $(if ($ck) { [string]$ck.checked } else { '' }) }
    $peak = -1.0; if ($null -ne $meta.payoff) { $peak = [double]$meta.payoff }
    $tmpSet = Join-Path (Get-ClipTempDir) ("clip-sendback-" + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        if ($own.Count) {
            foreach ($pair in @(@('hook', 'layoutHook'), @('gameplay', 'layoutGameplay'), @('story', 'layoutStory'), @('fill', 'layoutFill'), @('fit', 'layoutFit'))) { $set | Add-Member -NotePropertyName $pair[1] -NotePropertyValue ($own -contains $pair[0]) -Force }
            $set | Add-Member -NotePropertyName layoutMix -NotePropertyValue $false -Force
            [IO.File]::WriteAllText($tmpSet, ($set | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($false)))
            $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Convert-Clip.ps1'), '-Path', $found, '-Quiet', '-PeakOffset', $peak.ToString('0.0', $script:SendBackInv), '-SettingsOverride', $tmpSet)
            & (Get-ClipHostExe) @a | Out-Null
        }
        if ($layouts -contains 'mix') {
            if ($meta.PSObject.Properties['moment'] -and $meta.moment) {
                $on = @(); foreach ($pair in @(@('hook', 'layoutHook'), @('gameplay', 'layoutGameplay'), @('story', 'layoutStory'), @('fill', 'layoutFill'), @('fit', 'layoutFit'))) { $raw = $null; try { $raw = Get-Content -LiteralPath $base -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }; if ($raw -and $raw.($pair[1]) -eq $true) { $on += $pair[0] } }
                if ($on.Count -ge 2) { $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Make-Story.ps1'), '-Path', $found, '-Formats', ($on -join ','), '-PeakOffset', $peak.ToString('0.0', $script:SendBackInv), '-Quiet', '-NoPlan'); if ($SettingsOverride -and (Test-Path -LiteralPath $SettingsOverride)) { $a += @('-SettingsOverride', $SettingsOverride) }; & (Get-ClipHostExe) @a | Out-Null }
                else { $skipped += 'mix' }
            } else { $skipped += 'mix' }
        }
    } finally { Remove-Item -LiteralPath $tmpSet -Force -ErrorAction SilentlyContinue }
    $meta2 = Read-StageMeta $MetaFile $ClipBase; $made = @(); $notMade = @()
    foreach ($l in @($layouts | Where-Object { $skipped -notcontains $_ })) { $ck = $meta2."check_$l"; if ($ck -and [string]$ck.checked -and [string]$ck.checked -cne [string]$before[$l]) { $made += "$(Get-StageLayoutLabel $l): $(if ([string]$ck.result -eq 'passed') { "passed all $(@(Get-StageList2 $ck.checks).Count) checks" } else { 'needs a look' })" } else { $notMade += (Get-StageLayoutLabel $l) } }
    if ($made.Count) { $said += "Made again, levelled and checked: $($made -join '; ')." }
    if ($notMade.Count) { $ok = $false; $said += "Could not be made again: $($notMade -join ', ') (the log says why). The version there was is still in place." }
    if ($skipped.Count) { $said += "Left as it was: $((@($skipped | ForEach-Object { Get-StageLayoutLabel $_ })) -join ', '). That kind of version is planned by the AI, which was not called." }
    return [pscustomobject]@{ Ok = $ok; Said = ($said -join ' ') }
}

# Sound: every finished version is levelled again in place (Set-ClipLoudness swaps it in only when it worked), its level
# is kept with the clip, and it is checked again.
function Invoke-SendBackLevel([string]$MetaFile, [string]$ClipBase, $versions) {
    if (-not (Get-Command Test-FinishedClip -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Check-Clip.ps1') }
    $said = @(); $ok = $true
    foreach ($v in @($versions)) {
        $lv = Set-ClipLoudness $v.File.FullName
        $note = Get-StageLevelNote @($lv); if ($note) { Update-ClipMeta $MetaFile $ClipBase @{ "level_$($v.Layout)" = $note } -OnlyIfExists }
        $ck = $null; try { $ck = Test-FinishedClip $v.File.FullName } catch { Add-SilentError $_ }
        $said += "$(Get-StageLayoutLabel $v.Layout): $([string]$lv.Said). Checked again: $(if ($ck -and [string]$ck.result -eq 'passed') { 'passed' } elseif ($ck) { 'needs a look' } else { 'the check could not be run' })."
        if (-not $ck) { $ok = $false }
    }
    return [pscustomobject]@{ Ok = $ok; Said = ($said -join ' ') }
}
# Check: the whole list again, on every finished version.
function Invoke-SendBackCheck([string]$MetaFile, [string]$ClipBase, $versions) {
    if (-not (Get-Command Test-FinishedClip -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Check-Clip.ps1') }
    $said = @(); $ok = $true
    foreach ($v in @($versions)) {
        $ck = $null; try { $ck = Test-FinishedClip $v.File.FullName } catch { Add-SilentError $_ }
        if (-not $ck) { $ok = $false; $said += "$(Get-StageLayoutLabel $v.Layout): the check could not be run."; continue }
        $all = @(Get-StageList2 $ck.checks); $said += "$(Get-StageLayoutLabel $v.Layout), checked again: $(if ([string]$ck.result -eq 'passed') { "passed all $($all.Count) checks" } else { "$(@($all | Where-Object { [string]$_.result -eq 'fail' }).Count) of $($all.Count) failed" })."
    }
    return [pscustomobject]@{ Ok = $ok; Said = ($said -join ' ') }
}

if ($Run) {
    $ErrorActionPreference = 'Stop'
    if ($SettingsOverride -and (Test-Path -LiteralPath $SettingsOverride)) { $script:SettingsFile = $SettingsOverride }
    $LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
    function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [send back] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
    if ($NoteFile -and (Test-Path -LiteralPath $NoteFile)) { $Note = [IO.File]::ReadAllText($NoteFile) }
    $out = $null
    try { $out = Invoke-SendBack $MetaFile $Clip $Stage $Note $SettingsOverride (-not $NoRemake) }
    catch { $out = [pscustomobject]@{ Ok = $false; Said = "Sending it back failed: $($_.Exception.Message)"; Did = @(); NotDone = @(); NeedsAi = @(); Aside = ''; Try = 0; Stage = $Stage } }
    Write-Log "${Clip}: sent back to $Stage by you, try $($out.Try), note `"$Note`". $($out.Said)"
    if ($ResultFile) { try { [IO.File]::WriteAllText($ResultFile, ($out | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false))) } catch { Add-SilentError $_ } }
    $out.Said
}
