# What a clip of a Reactions recording IS: a small story, not a window of time.
#
# A moment has three parts, each with its times in the recording:
#   songSpan   the part of the song that causes the reaction (the viewer must hear what is being reacted to)
#   reaction   the reaction while that part plays (the people are in the picture for all of it)
#   after      what is said once it has landed
# and it carries the song, one line on why it stands alone, what the viewer sees and hears in the first three
# seconds, a headline (only ever a written one), the PIECES of the recording the clip is made of and every stretch
# that was CUT with its reason, and who decided each thing: "measured" (plain rules, below), "the AI" or "you".
# What the rules cannot honestly fill is left as "not written". Nothing is invented.
#
# The rules (they hold with the AI off and with it on; the AI's answer is put through the same rules):
#   - A moment with no song in it is not a clip. Talk on its own is HELD BACK with the reason, and when it comes
#     soon after the song it is about, it is kept as the close of that song's clip.
#   - A cold viewer must get it: a line that points at talk the viewer never saw ("like you said") is cut, and when
#     nothing is left the moment is held back.
#   - Dead talk goes: a pause of 0.9 s or more with nothing said, and stretches that are neither the song nor the
#     creator's words. A pause that MAKES A POINT stays whole (W-0477): one that is followed, within 1.0 s of its end, by a
#     laugh, a reaction word ("wow", "haha") or the sentence the clip ends on (the payoff line). So a clip is a list of
#     pieces, in the order they happened. Nothing is ever moved.
#   - Length follows the moment (W-0469). No length target and no cap. The clip is about 75 percent song and 25 percent
#     the creator's best words (W-0468): the song part is about three times the talk kept. It opens on the song (W-0467):
#     on the song's hook line (the lyric line the screen showed most often, found where it is sung) when that line sits
#     where the 75/25 aim puts the opening, else where a sung line begins, else at the song's start. Never on talk, and
#     with nothing before the first piece (W-0481). It ends where a sentence ends, as the word times say.
#   - Loudness is one hint. Moments are nominated from where a song stops and talk follows, and from words.
# Dot-source after Common.ps1, Understand-Recording.ps1 and Reaction-Layers.ps1. ASCII-only source.

$script:MomentVersion = 1
$script:MomentNotWritten = 'not written'
# The numbers are first values taken from the crew's own clipper (reaction-clipper\clip_judge.py POLICY) and rules.
$script:MomentRules = [pscustomobject]@{
    PauseCut = 0.9        # a pause this long with nothing said is dead air
    PadIn = 0.10          # air kept before the first word of a piece
    PadOut = 0.30         # air kept after the last word of a piece (the ear marks a word a little early)
    CutGap = 0.25         # a stretch shorter than this is not worth a cut
    JoinAir = 0.08        # a cut inside a sentence needs at least this much air between the words either side
    MinPiece = 1.0        # a piece shorter than this is not shown
    WordMax = 1.2         # the ear runs a sentence's last word on through the silence after it: no word is longer than this
    SongMin = 5.0         # under this much of the song nobody can tell what is being reacted to (a floor, not a length)
    SongShareAim = 0.75   # W-0468: about 75 percent of the clip is the song ...
    TalkShareAim = 0.25   # ... and 25 percent his best words
    ShareLow = 0.60       # the check passes a song share from here ...
    ShareHigh = 0.85      # ... to here (the aim plus or minus ten points, a little more above: a full listen is what he asked for)
    TalkFloor = 5.0       # the talk is never trimmed below this for the sake of 75/25 (the first thing said and the last sentence still stay whole)
    OpenBreath = 0.25     # W-0467: the song opens at least this long after the end of any word of his (his breath)
    OpenClear = 1.5       # ... and none of his words may start inside this much of the opening (the song-first check's own limit)
    HookLow = 1.7         # the opening line may sit where the song is this many times the talk (a share of 63 percent) ...
    HookHigh = 4.5        # ... to this many (82 percent); the aim is 3 times
    PointWithin = 1.0     # a pause followed this soon by a laugh, a reaction word or the payoff line is kept (W-0477)
    TalkMax = 45.0        # NOT a clip length: how far talk is looked through for a sentence end when none is heard (an ear that hears no full stop would take minutes of talk for one thought)
    MinWords = 6          # a clip does not end before this much has been said
    AttachWithin = 60.0   # talk this soon after a song stopped is taken to be about it
    CloseMax = 15.0       # NOT a clip length: a stray sentence longer than this is not taken to be the close of a clip
    Fade = 0.04           # the sound fades this long either side of a cut
    QuietBelow = 12.0     # a cut point is quiet when it is this far (dB) under the level of the talk around it
}
# Words the plain rules know by sight (all as Get-MomentKey writes them: small letters, no marks).
$script:MomentFillers = @('um', 'uh', 'erm', 'er', 'uhm', 'umm', 'uhh', 'hmm', 'mm')                                                  # never said for a reason
$script:MomentStartFillers = @('i dont know', 'okay so', 'ok so', 'all right', 'i mean', 'you know', 'okay', 'ok', 'alright', 'yeah', 'yep', 'right', 'well', 'so', 'like')      # only at the start of a sentence, longest first
$script:MomentHanging = @('the', 'a', 'an', 'at', 'to', 'of', 'and', 'but', 'so', 'like', 'because', 'or', 'with', 'in', 'on', 'for', 'is', 'was', 'that', 'very', 'really', 'just', 'my', 'this')      # a sentence does not end on one of these
$script:MomentStutters = @('i', 'you', 'he', 'she', 'we', 'they', 'it', 'the', 'a', 'an', 'and', 'but', 'to', 'of', 'in', 'on', 'my', 'this', 'its', 'im', 'like')      # said twice running, the first is a stutter
$script:MomentTrailing = @('the', 'a', 'an', 'at', 'to', 'of', 'and', 'but', 'because', 'or', 'with', 'my', 'very')      # a thought that stops on one of these before a long pause was left unfinished
$script:MomentPronouns = @('i', 'you', 'he', 'she', 'we', 'they', 'it')
$script:MomentReactionWords = @('wow', 'whoa', 'woah', 'oh', 'omg', 'wtf', 'damn', 'dang', 'holy', 'bro', 'dude', 'jeez', 'geez', 'ooh', 'ahh', 'aah', 'whew', 'phew')      # a word said as a reaction, as Get-MomentKey writes it: a pause before one is the reaction
$script:MomentLaughRx = '^(?:(?:ha){1,}h?|(?:he){2,}h?|hah+|lol|lmao|lmfao|bahaha+)$'      # a laugh the ear wrote down as a word
$script:MomentHelpers = @('was', 'were', 'am', 'is', 'are', 'did', 'do', 'does', 'didnt', 'dont', 'doesnt', 'have', 'had', 'has', 'would', 'could', 'should', 'will', 'can', 'just', 'really', 'kind', 'of', 'also', 'still')      # "I was I didn't": a start given up
$script:MomentBackRefs = '\b(?:like|as) (?:you|he|she|they|we|i) (?:just |already |always |keep |kept )?(?:said|say|saying|mentioned|were saying|was saying|told (?:me|us|you)|talked about|were talking about|was talking about|discussed)\b|\b(?:i|we|you|he|she|they) already (?:said|mentioned|talked about)\b|\b(?:i|we|ive|weve|i have|we have) said (?:it|this|that) (?:before|earlier|already)\b|\bi (?:told|was telling) you\b|\b(?:like|as) (?:said|mentioned|discussed)\b|\bas (?:mentioned|we mentioned|i mentioned)\b|\b(?:you|he|she|they|we|i) (?:said|mentioned) (?:that )?(?:earlier|before)\b|\bgoing back to what\b|\bback to what (?:you|he|she|they) (?:said|were saying|was saying)\b|\bto your point\b|\bremember (?:when|what) (?:you|he|she|we|i) said\b'

if (-not ('ClipStudio.Envelope' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.IO;
namespace ClipStudio { public static class Envelope {
  // How loud the sound is, in dBFS, for every $hop samples of mono 16-bit sound.
  public static double[] Db(string rawPath, int hop) {
    byte[] raw = File.ReadAllBytes(rawPath); int n = raw.Length / 2 / hop; double[] o = new double[n];
    for (int i = 0; i < n; i++) { double s = 0; for (int k = 0; k < hop; k++) { int p = (i * hop + k) * 2; short v = (short)(raw[p] | (raw[p + 1] << 8)); s += (double)v * v; }
      double rms = Math.Sqrt(s / hop) / 32768.0; o[i] = rms < 0.00001 ? -100.0 : 20.0 * Math.Log10(rms); }
    return o;
  }
} }
'@
}

function Format-MomentClock([double]$sec) { $t = [TimeSpan]::FromSeconds([Math]::Max(0.0, $sec)); return ('{0}:{1:00}' -f [int][Math]::Floor($t.TotalMinutes), $t.Seconds) }
function Get-MomentKey([string]$s) { return (([string]$s).ToLower() -replace "['" + [char]0x2019 + "]", '' -replace '[^a-z0-9]+', ' ').Trim() }

# The creator's own words between two moments of the recording, in order: s, e, w, how. On a mixed sound track that
# is every word said while no song plays; from the microphone's own track it is every word (Get-CreatorWords).
function Get-MomentTalkWords($u, [double]$from, [double]$to) {
    $ws = @(Get-CreatorWords $u $from $to @() $false | Where-Object { $_ })      # already in the order they were said (sorting again could swap two words that start together)
    return @($ws | ForEach-Object { [pscustomobject]@{ s = [double]$_.s; e = [Math]::Max([double]$_.s + 0.05, [Math]::Min([double]$_.e, [double]$_.s + $script:MomentRules.WordMax)); w = [string]$_.w; how = [string]$_.how } })
}

# Words -> sentences: s, e, words, text, ended ('stop' a full stop was heard, 'pause' a long pause and no stop,
# 'end' the talk ends there). When the ear gave no full stops at all, a pause of 0.9 s ends a sentence (a guess).
function Get-MomentSentences($words) {
    $ws = @($words | Where-Object { $_ }); $out = @(); if (-not $ws.Count) { return $out }
    $rxStop = '[.!?]["'')\]]?$'
    $stops = [bool]@($ws | Where-Object { ([string]$_.w) -match $rxStop }).Count
    $cur = New-Object Collections.ArrayList
    for ($i = 0; $i -lt $ws.Count; $i++) {
        $w = $ws[$i]; [void]$cur.Add($w); $ended = ''
        $gap = 1e9; if ($i + 1 -lt $ws.Count) { $gap = [double]$ws[$i + 1].s - [double]$w.e }
        if (([string]$w.w) -match $rxStop) { $ended = 'stop' }
        elseif ($i + 1 -ge $ws.Count) { $ended = 'end' }
        elseif (-not $stops -and $gap -ge $script:MomentRules.PauseCut) { $ended = 'pause' }
        elseif ($gap -ge 2.5) { $ended = 'pause' }
        if ($ended) {
            $out += [pscustomobject]@{ s = [double]$cur[0].s; e = [double]$w.e; words = @($cur.ToArray()); ended = $ended; text = ((@($cur | ForEach-Object { [string]$_.w })) -join ' ') }
            $cur = New-Object Collections.ArrayList
        }
    }
    return @($out)
}

# The words of a sentence that point at talk the viewer never saw, as runs to take out: First, Last (word numbers in
# the list given), Phrase (what matched) and Whole ($true when the sentence cannot be said without them).
function Find-MomentBackRefs($words) {
    $ws = @($words); $out = @(); if (-not $ws.Count) { return $out }
    $rules = $script:MomentRules; $sb = New-Object Text.StringBuilder; $at = @()
    for ($i = 0; $i -lt $ws.Count; $i++) { $k = Get-MomentKey ([string]$ws[$i].w); if (-not $k) { continue }; if ($sb.Length) { [void]$sb.Append(' ') }; $at += [pscustomobject]@{ I = $i; A = $sb.Length; B = $sb.Length + $k.Length }; [void]$sb.Append($k) }
    $fill = @('um', 'uh', 'erm', 'er', 'uhm'); $joins = @('and', 'but', 'so', 'because', 'then')
    foreach ($m in [regex]::Matches($sb.ToString(), $script:MomentBackRefs)) {
        $hit = @($at | Where-Object { $_.B -gt $m.Index -and $_.A -lt $m.Index + $m.Length }); if (-not $hit) { continue }
        $i0 = [int]$hit[0].I; $i1 = [int]$hit[-1].I; $whole = $false
        # forward to where the aside ends: a comma or stop, a breath, or a word that starts the next clause
        $j = $i1
        while ($j -lt $ws.Count - 1) {
            if (([string]$ws[$j].w) -match '[,;:.!?]["'')\]]?$') { break }
            if ($j -gt $i1 -and ([double]$ws[$j + 1].s - [double]$ws[$j].e) -ge $rules.CutGap) { break }
            if ($j -gt $i1 -and $joins -contains (Get-MomentKey ([string]$ws[$j + 1].w))) { break }
            if ($j - $i1 -ge 10) { $whole = $true; break }
            $j++
        }
        while ($j + 1 -lt $ws.Count -and $fill -contains (Get-MomentKey ([string]$ws[$j + 1].w))) { $j++ }
        while ($i0 -gt 0 -and $fill -contains (Get-MomentKey ([string]$ws[$i0 - 1].w))) { $i0-- }
        # what is left either side must still be worth saying
        $left = $ws.Count - ($j - $i0 + 1)
        if ($left -lt 3 -or ($j - $i0 + 1) -gt 0.6 * $ws.Count) { $whole = $true }
        if ($whole) { $i0 = 0; $j = $ws.Count - 1 }
        $out += [pscustomobject]@{ First = $i0; Last = $j; Phrase = $m.Value; Whole = $whole }
    }
    return @($out)
}

# Loose talk the plain rules take out of what is said after the song, when no AI is there to say which words matter.
# $ws: the words kept so far, in order (s, e, w, out, by); a word already to come out has its reason in "out".
#   a filler               "um", "uh" anywhere; "okay", "yeah", "so", "I don't know" and the like only where a sentence
#                          starts AND a cut falls there anyway (the first words said, after a pause, after other cut words)
#   a stutter              a small word said twice running ("I I guess"): the first goes
#   a start given up       "I was I didn't expect": the first try goes; "it has very I really love like it has very
#                          intentional": the same three words come round again and the first try ends on a word no
#                          sentence ends on, so everything before the second try goes
#   a sentence trailing    a thought that stops on "at the" before a long pause: those last words go
# Marks the words (out = the reason, by = 'measured') and returns what it marked: First, Last, Why.
function Find-MomentLooseTalk($ws) {
    $ws = @($ws); $n = $ws.Count; $found = @(); if ($n -lt 4) { return $found }
    $rules = $script:MomentRules; $rxStop = '[.!?]["'')\]]?$'; $rxMark = '[,;:.!?]["'')\]]?$'
    $k = @($ws | ForEach-Object { Get-MomentKey ([string]$_.w) })
    $gone = New-Object bool[] $n; for ($i = 0; $i -lt $n; $i++) { $gone[$i] = [bool]$ws[$i].out }
    $said = { param([int]$a, [int]$b) ((@($a..$b | ForEach-Object { ([string]$ws[$_].w) -replace '[.,;:!?]+$', '' })) -join ' ') }
    $mark = { param([int]$a, [int]$b, [string]$why) $any = $false; for ($q = $a; $q -le $b; $q++) { if (-not $gone[$q]) { $gone[$q] = $true; $ws[$q].out = $why; $ws[$q].by = 'measured'; $any = $true } }; if ($any) { [pscustomobject]@{ First = $a; Last = $b; Why = $why } } }
    $clean = { param([int]$a, [int]$b) for ($q = $a; $q -le $b; $q++) { if ($gone[$q] -or ([string]$ws[$q].w) -match $rxMark) { return $false }; if ($q -gt $a -and ([double]$ws[$q].s - [double]$ws[$q - 1].e) -ge $rules.PauseCut) { return $false } }; return $true }
    # 1. fillers that are never said for a reason
    for ($i = 0; $i -lt $n; $i++) { if (-not $gone[$i] -and $script:MomentFillers -contains $k[$i]) { $found += (& $mark $i $i "a filler (`"$(& $said $i $i)`")") } }
    # 2. fillers where a sentence starts and a cut falls anyway
    for ($i = 0; $i -lt $n; $i++) {
        if ($gone[$i]) { continue }
        $p = $i - 1; while ($p -ge 0 -and $gone[$p]) { $p-- }
        $free = ($p -lt 0 -or $p -lt $i - 1 -or ([double]$ws[$i].s - [double]$ws[$p].e) -ge $rules.PauseCut)
        if (-not $free) { continue }
        foreach ($ph in $script:MomentStartFillers) {
            $parts = @($ph -split ' '); $last = $i + $parts.Count - 1; if ($last + 3 -ge $n) { continue }
            $hit = $true; for ($q = 0; $q -lt $parts.Count; $q++) { if ($gone[$i + $q] -or $k[$i + $q] -ne $parts[$q] -or ([string]$ws[$i + $q].w) -match $rxStop) { $hit = $false; break } }
            if (-not $hit) { continue }
            # three words or more must be left to say in that sentence
            $left = 0; for ($q = $last + 1; $q -lt $n -and $left -lt 3; $q++) { if ($gone[$q]) { continue }; $left++; if (([string]$ws[$q].w) -match $rxStop) { break } }
            if ($left -lt 3) { continue }
            $found += (& $mark $i $last "a filler at the start of a sentence (`"$(& $said $i $last)`")"); break      # the word after it is looked at next: it now starts the sentence
        }
    }
    # 3. stutters and starts that were given up
    for ($i = 0; $i -lt $n - 1; $i++) {
        if ($gone[$i]) { continue }
        if ($k[$i] -and $k[$i] -eq $k[$i + 1] -and $script:MomentStutters -contains $k[$i] -and (& $clean $i ($i + 1))) { $found += (& $mark $i $i "a stutter (`"$(& $said $i ($i + 1))`")"); continue }
        if ($script:MomentPronouns -contains $k[$i]) {
            $done = $false
            foreach ($j in ($i + 2), ($i + 3)) {
                if ($j -ge $n -or $k[$j] -ne $k[$i] -or -not (& $clean $i $j)) { continue }
                $mid = $true; for ($q = $i + 1; $q -lt $j; $q++) { if ($script:MomentHelpers -notcontains $k[$q]) { $mid = $false } }
                if ($mid) { $found += (& $mark $i ($j - 1) "a start that was given up (`"$(& $said $i ($j - 1))`")"); $done = $true; break }
            }
            if ($done) { continue }
        }
        if ($i + 2 -lt $n -and $k[$i] -ne $k[$i + 1]) {
            for ($j = $i + 3; $j -le [Math]::Min($n - 3, $i + 8); $j++) {
                if ($k[$j] -eq $k[$i] -and $k[$j + 1] -eq $k[$i + 1] -and $k[$j + 2] -eq $k[$i + 2] -and $script:MomentHanging -contains $k[$j - 1] -and (& $clean $i ($j + 2))) {
                    $found += (& $mark $i ($j - 1) "a start that was given up (`"$(& $said $i ($j - 1))`", then said again)"); break
                }
            }
        }
    }
    # 4. a thought that trails off before a long pause
    for ($i = 3; $i -lt $n - 1; $i++) {
        if ($gone[$i] -or ([string]$ws[$i].w) -match $rxMark -or $script:MomentTrailing -notcontains $k[$i]) { continue }
        $nx = $i + 1; while ($nx -lt $n -and $gone[$nx]) { $nx++ }; if ($nx -ge $n -or ([double]$ws[$nx].s - [double]$ws[$i].e) -lt $rules.PauseCut) { continue }
        $b = $i; while ($b - 1 -ge 1 -and $i - $b -lt 2 -and -not $gone[$b - 1] -and $script:MomentTrailing -contains $k[$b - 1] -and ([string]$ws[$b - 1].w) -notmatch $rxMark) { $b-- }
        $found += (& $mark $b $i "the sentence trails off (`"$(& $said $b $i)`")")
    }
    return @($found | Where-Object { $_ })
}

# The cap on what is said after the song, for the plain rules only. The words still in ($ws, those with no "out")
# are taken as thoughts (parted by a full stop, or by 0.9 s or more in which nothing is kept). When they run past
# $cap seconds (W-0468: a third of the song part that is there, never under TalkFloor, so the clip comes out about 75 percent
# song), the first thought (the first thing said) and the last (the sentence the clip ends on) stay, and thoughts
# between them are kept from the end backwards for as long as they fit: what leads into the last sentence belongs to
# it. Never cuts inside a thought, so one long unbroken thought is kept whole (the words earn it). Marks the words it
# leaves out and returns a note in plain words ('' when nothing had to go).
function Set-MomentTalkCap($ws, [double]$cap) {
    $ws = @($ws); $rules = $script:MomentRules; $rxStop = '[.!?]["'')\]]?$'
    $live = @(); for ($i = 0; $i -lt $ws.Count; $i++) { if (-not $ws[$i].out) { $live += $i } }
    if ($live.Count -lt 2) { return '' }
    $th = New-Object Collections.ArrayList; $cur = New-Object Collections.ArrayList; [void]$cur.Add($live[0])
    for ($q = 1; $q -lt $live.Count; $q++) {
        $p = $ws[$live[$q - 1]]; $w = $ws[$live[$q]]
        if (([string]$p.w) -match $rxStop -or ([double]$w.s - [double]$p.e) -ge $rules.PauseCut) { [void]$th.Add(@($cur.ToArray())); $cur = New-Object Collections.ArrayList }
        [void]$cur.Add($live[$q])
    }
    [void]$th.Add(@($cur.ToArray()))
    $len = { param($t) ([double]$ws[$t[-1]].e + $rules.PadOut) - ([double]$ws[$t[0]].s - $rules.PadIn) }
    $total = 0.0; foreach ($t in $th) { $total += (& $len $t) }
    if ($total -le $cap) { return '' }
    if ($th.Count -lt 3) { return "What is said after the song runs $([int][Math]::Round($total)) s, more than the $([int][Math]::Round($cap)) s that keeps the clip about 75 percent song, but it is $(if ($th.Count -eq 1) { 'one unbroken thought' } else { 'two thoughts, the first thing said and the sentence it ends on' }), so nothing was left out of it." }
    $sum = (& $len $th[0]) + (& $len $th[$th.Count - 1]); $dropped = 0; $gone = 0.0
    for ($q = $th.Count - 2; $q -ge 1; $q--) {
        $l = & $len $th[$q]
        if ($sum + $l -le $cap) { $sum += $l; continue }
        foreach ($i in $th[$q]) { $ws[$i].out = "left out to keep what is said after the song to about $([int][Math]::Round($cap)) s (a quarter of the clip): it is neither the first thing said nor what leads into the sentence the clip ends on"; $ws[$i].by = 'measured' }
        $dropped++; $gone += $l
    }
    if (-not $dropped) { return '' }
    return "What is said after the song ran $([int][Math]::Round($total)) s. The plain rules keep it to about $([int][Math]::Round($cap)) s so the clip stays about 75 percent song and 25 percent your words, so $dropped thought(s) from the middle ($([int][Math]::Round($gone)) s) were left out. The first thing said and the sentence the clip ends on were kept. Nobody judged which words matter most."
}

# Where sung lines begin in a stretch of a song: the words heard under it, parted by a breath.
function Get-MomentLineStarts($u, [int]$songId, [double]$from, [double]$to) {
    if (-not $u -or -not $u.PSObject.Properties['transcript'] -or -not $u.transcript) { return @() }
    $ws = @($u.transcript.words | ForEach-Object { $_ } | Where-Object { $_ -and [int]$_.song -eq $songId -and [double]$_.s -ge $from - 8 -and [double]$_.s -le $to + 1 } | Sort-Object { [double]$_.s })
    $out = @(); $prevE = -100.0
    foreach ($w in $ws) { if ([double]$w.s - $prevE -ge 0.6 -and [double]$w.s -ge $from -and [double]$w.s -le $to) { $out += [double]$w.s }; $prevE = [Math]::Min([double]$w.e, [double]$w.s + $script:MomentRules.WordMax) }
    return @($out)
}
function Get-MomentHeardUnderSong($u, [int]$songId, [double]$from, [double]$to) {
    if (-not $u -or -not $u.PSObject.Properties['transcript'] -or -not $u.transcript) { return '' }
    return ((@($u.transcript.words | ForEach-Object { $_ } | Where-Object { $_ -and [int]$_.song -eq $songId -and [double]$_.s -ge $from - 0.05 -and [double]$_.s -lt $to } | Sort-Object { [double]$_.s } | ForEach-Object { [string]$_.w })) -join ' ').Trim()
}
function Get-MomentSongTotal($song) {
    if ($song.PSObject.Properties['length'] -and $null -ne $song.length -and [double]$song.length -gt 5) { return [double]$song.length }
    $t = 0.0; foreach ($p in @($song.parts | ForEach-Object { $_ })) { $t += [Math]::Max(0.0, [double]$p.end - [double]$p.start) }; return $t
}

# Does the pause just before word $i make a point (W-0477)? A pause is dead air, unless within PointWithin (1.0 s) of its end
# comes a laugh the ear wrote down ("haha"), a reaction word ("wow", "oh", "damn") or the payoff: the sentence the clip ends
# on, which starts at $payoffAt. Returns the reason in plain words, or '' when it is dead air.
function Get-MomentPointPause($ws, [int]$i, [double]$payoffAt) {
    $rules = $script:MomentRules; $at = [double]$ws[$i].s; $inv = [Globalization.CultureInfo]::InvariantCulture
    for ($j = $i; $j -lt @($ws).Count -and [double]$ws[$j].s -le $at + $rules.PointWithin; $j++) {
        if ($ws[$j].out) { continue }
        $k = Get-MomentKey ([string]$ws[$j].w); if (-not $k) { continue }
        if ($k -match $script:MomentLaughRx) { return "a laugh (`"$([string]$ws[$j].w)`") follows within $($rules.PointWithin.ToString('0.0', $inv)) s" }
        if ($script:MomentReactionWords -contains $k) { return "a reaction word (`"$([string]$ws[$j].w)`") follows within $($rules.PointWithin.ToString('0.0', $inv)) s" }
    }
    if ($payoffAt -ge $at - 0.05 -and $payoffAt -le $at + $rules.PointWithin) { return 'the last sentence of the clip (the payoff line) follows it' }
    return ''
}

# The hook line of a song, and where it is sung (W-0467: "the most meaningful line"). Meaning is a judgement the plain
# rules cannot make, so this is the one thing they CAN measure: a lyric line the screen showed in two places of the song, more
# than 20 s apart (the chorus, the hook), read off the lyric view and kept in $song.lyricsSeen. Where it is sung is found in
# the words heard under the song (a line is taken to be sung where 3 words or 60 percent of its words are heard in a row, the
# first of them a word of the line). Returns the sung start nearest $ideal inside $from to $to: Start, Text, Looks (how many
# places on screen), or $null when no such line is found there.
function Find-MomentHookLine($u, $song, [double]$from, [double]$to, [double]$ideal) {
    if (-not $u -or -not $song -or -not $u.PSObject.Properties['transcript'] -or -not $u.transcript) { return $null }
    $seen = @{}; $text = @{}
    foreach ($sn in @($song.lyricsSeen | ForEach-Object { $_ } | Where-Object { $_ })) { foreach ($l in @($sn.lines | ForEach-Object { $_ })) {
        $k = Get-MomentKey ([string]$l); if (@($k -split ' ' | Where-Object { $_.Length -ge 3 }).Count -lt 3) { continue }
        if (-not $seen.ContainsKey($k)) { $seen[$k] = @(); $text[$k] = [string]$l }; $seen[$k] += [double]$sn.at } }
    $heard = @($u.transcript.words | ForEach-Object { $_ } | Where-Object { $_ -and [int]$_.song -eq [int]$song.id } | Sort-Object { [double]$_.s })
    $best = $null
    foreach ($k in $seen.Keys) {
        $at = @($seen[$k] | Sort-Object); $places = 1; for ($q = 1; $q -lt $at.Count; $q++) { if ($at[$q] - $at[$q - 1] -gt 20.0) { $places++ } }
        if ($places -lt 2) { continue }
        $lw = @($k -split ' ' | Where-Object { $_.Length -ge 3 }); $need = [Math]::Max(3, [int][Math]::Ceiling(0.6 * $lw.Count))
        for ($i = 0; $i -lt $heard.Count; $i++) {
            $s = [double]$heard[$i].s; if ($s -lt $from -or $s -gt $to) { continue }
            if ($lw -notcontains (Get-MomentKey ([string]$heard[$i].w))) { continue }
            $hit = 0; for ($j = $i; $j -lt [Math]::Min($heard.Count, $i + $lw.Count + 2); $j++) { if ($lw -contains (Get-MomentKey ([string]$heard[$j].w))) { $hit++ } }
            if ($hit -lt $need) { continue }
            if ($null -eq $best -or [Math]::Abs($s - $ideal) -lt [Math]::Abs([double]$best.Start - $ideal)) { $best = [pscustomobject]@{ Start = $s; Text = [string]$text[$k]; Looks = $places } }
        }
    }
    return $best
}

# What the moment says about how it opens, how much of it is song, and the pauses it kept: plain words for the finder's notes and log.
function Get-MomentKeptPauses($m) { if (-not $m -or -not $m.PSObject.Properties['keptPauses'] -or -not $m.keptPauses) { return @() }; return @($m.keptPauses | ForEach-Object { $_ } | Where-Object { $_ }) }
function Get-MomentOpensText($m) {
    $o = ''; if ($m.songSpan -and $m.songSpan.PSObject.Properties['opens']) { $o = [string]$m.songSpan.opens }
    switch ($o) {
        'hook line' { return "opens on the song's hook line `"$([string]$m.songSpan.line)`" ($(Format-MomentClock ([double]$m.songSpan.start)))." }
        'sung line' { return "opens on the song, where a sung line begins ($(Format-MomentClock ([double]$m.songSpan.start)))." }
        'song start' { return "opens on the song, at the start of the stretch where it plays ($(Format-MomentClock ([double]$m.songSpan.start)))." }
        'mid line' { return "opens on the song, but mid-line: no sung line was heard beginning near that point ($(Format-MomentClock ([double]$m.songSpan.start)))." }
        default { return "opens on the song ($(Format-MomentClock ([double]$m.songSpan.start))), chosen by $([string]$m.songSpan.by)$(if (-not $m.wordsKnown) { '; the words were not heard, so no sung line or hook line was looked for' })." }
    }
}
function Get-MomentShareText($m) {
    $r = $script:MomentRules; $sh = [double]$m.songShare
    return "$([int][Math]::Round(100 * $sh)) percent of it is the song and $([int][Math]::Round(100 * (1 - $sh))) percent is your words (the aim is $([int](100 * $r.SongShareAim)) and $([int](100 * $r.TalkShareAim)); Check passes $([int](100 * $r.ShareLow)) to $([int](100 * $r.ShareHigh)) percent song)$(if ($sh -lt $r.ShareLow -or $sh -gt $r.ShareHigh) { ': OUTSIDE that band' })."
}

# W-0467: where a song part may open so that it opens on the SONG. The first start at or after $from where no word of his sits in
# the opening: none ends within OpenBreath (0.25 s) before it, none starts within OpenClear (1.5 s) after it. His words are read the
# way the clip is built from them (Get-MomentTalkWords: a word is never longer than WordMax, so a word the ear ran on through 20 s
# of music is not taken to be talking for 20 s). A start inside a word, or in the breath after one, is moved to after it. $null when
# there is no such start before $limit (his words run over the whole part).
function Find-MomentClearStart($u, [double]$from, [double]$limit) {
    $r = $script:MomentRules; $t = $from
    $ws = @(Get-MomentTalkWords $u ($from - 4.0) ($limit + $r.OpenClear + 1.0))
    for ($n = 0; $n -lt 300; $n++) {
        $hit = @($ws | Where-Object { [double]$_.e -gt $t - $r.OpenBreath -and [double]$_.s -lt $t + $r.OpenClear })
        if (-not $hit.Count) { break }
        $t = (($hit | ForEach-Object { [double]$_.e } | Measure-Object -Maximum).Maximum) + $r.OpenBreath
        if ($t -gt $limit) { return $null }
    }
    if ($t -gt $limit) { return $null }
    return [Math]::Round($t, 2)
}
# W-0468 and SABLE's ruling: a moment whose song share is outside what Check passes (60 to 85 percent) is NOT made. '' when it is inside,
# else the reason in plain words (it is written in moments.json's heldBack and the log).
function Get-MomentShareProblem($m) {
    if (-not $m -or -not $m.wordsKnown -or [double]$m.length -le 0) { return '' }
    $r = $script:MomentRules; $sh = [double]$m.songShare; $pc = [int][Math]::Round(100 * $sh)
    if ($sh -ge $r.ShareLow -and $sh -le $r.ShareHigh) { return '' }
    $talk = [Math]::Round([double]$m.length - [double]$m.songSeconds, 1)
    return "only the song's own time counts as song: it would be $pc percent of the clip ($([Math]::Round([double]$m.songSeconds, 1)) s of song, $talk s of talk), and Check passes $([int](100 * $r.ShareLow)) to $([int](100 * $r.ShareHigh)) percent song (the aim is 75 and 25). The song could not be made longer, and the talk could not be cut shorter without cutting inside a thought, so it is held back and not made as a clip that cannot pass"
}

# Fills in everything about a moment that follows from its pieces: lengths, the share that is song, the envelope.
function Update-MomentTotals($m) {
    $ps = @($m.pieces | Sort-Object { [double]$_.start }); $len = 0.0; $song = 0.0
    foreach ($p in $ps) {
        $p.seconds = [Math]::Round([double]$p.end - [double]$p.start, 2); $len += [double]$p.end - [double]$p.start
        $song += [Math]::Max(0.0, [Math]::Min([double]$p.end, [double]$m.songSpan.end) - [Math]::Max([double]$p.start, [double]$m.songSpan.start))
    }
    foreach ($c in @($m.cuts)) { $c.seconds = [Math]::Round([double]$c.end - [double]$c.start, 2) }
    $m.pieces = @($ps); $m.length = [Math]::Round($len, 2); $m.songSeconds = [Math]::Round($song, 2); $m.songShare = $(if ($len -gt 0) { [Math]::Round($song / $len, 2) } else { 0 })
    $m.songSpan.seconds = [Math]::Round([double]$m.songSpan.end - [double]$m.songSpan.start, 2)
    return $m
}

# ONE moment, built by the rules. $part: the stretch of the song that played ($song.parts). $landAt: where the
# reaction lands (the song stops, or the first of their words over it). $talkTo: how far the talk about it may run.
# $ask: what the AI (or the creator) asked for, each optional: SongStart, SongEnd, AfterStart, AfterEnd, Cuts
# (start, end, why), By ('the AI' or 'you'). It is put through the same rules, and what the rules changed says so.
# Returns Moment (or $null) and Held (the reason, in plain words, when it is not a clip).
function New-ReactionMoment {
    param($u, $song, $part, [double]$landAt, [double]$talkTo, [string]$kind = 'after', [string]$nominatedBy = '', [int]$seconds = 45, $ask = $null)
    $rules = $script:MomentRules; $res = [pscustomobject]@{ Moment = $null; Held = '' }
    $ps = [double]$part.start; $pe = [double]$part.end; $who = 'measured'; if ($ask -and [string]$ask.By) { $who = [string]$ask.By }
    $label = Get-SongLabel $song; $notes = New-Object Collections.ArrayList
    $songNote = [pscustomobject][ordered]@{ id = [int]$song.id; title = [string]$song.title; artist = [string]$song.artist }
    $new = { param($a, $b, $what, $why) [pscustomobject][ordered]@{ start = [Math]::Round([double]$a, 2); end = [Math]::Round([double]$b, 2); seconds = 0.0; what = [string]$what; why = [string]$why } }
    $heard = Test-UnderstoodWords $u
    if (-not $heard) {
        # The words of this recording were not heard, so no sentence and no pause is known. What can honestly be done: open on the
        # last of the song and run on into what follows, for the length set in Settings: THE ONE PLACE A SET LENGTH IS LEFT (W-0469),
        # because with no word times there is nothing else to say where a thought ends. It keeps the 75/25 aim. The moment says so.
        $lead = [int][Math]::Round($seconds * $rules.SongShareAim); $a = [Math]::Max($ps, $landAt - $lead); $a = [Math]::Floor($a); $b = [Math]::Min([double]$talkTo, $a + $seconds); if ($b - $a -lt 3) { $res.Held = 'there is too little after the song stops to make a clip'; return $res }
        $m = [pscustomobject][ordered]@{ version = $script:MomentVersion; kind = $kind; nominatedBy = $nominatedBy; decidedBy = 'measured'; song = $songNote
            songSpan = [pscustomobject][ordered]@{ start = [Math]::Round($a, 2); end = [Math]::Round($landAt, 2); seconds = 0.0; by = 'measured'; why = 'the last of the song before it stops' }
            reaction = [pscustomobject][ordered]@{ start = [Math]::Round($a, 2); end = [Math]::Round($landAt, 2); what = $script:MomentNotWritten; heardOverIt = ''; by = 'measured' }
            after = [pscustomobject][ordered]@{ start = [Math]::Round($landAt, 2); end = [Math]::Round($b, 2); words = ''; endsOn = "a set length ($seconds s): the words of this recording were not heard, so no sentence end is known"; endsOnSentence = $false; by = 'measured' }
            standsAlone = $script:MomentNotWritten; standsAloneBy = ''
            firstThreeSeconds = [pscustomobject][ordered]@{ sees = $script:MomentNotWritten; hears = "the song ($label)"; by = 'measured' }
            headline = ''; headlineBy = $script:MomentNotWritten
            pieces = @((& $new $a $b 'the song, then what follows it' 'one stretch: without the words nothing can be told apart to cut')); cuts = @(); attached = @()
            length = 0.0; songSeconds = 0.0; songShare = 0.0; cutsOnSound = $null; wordsKnown = $false
            notes = @('The words of this recording were not heard when it was understood, so this clip was made the plain way: the last of the song (about three quarters of the length set in Settings), then what follows. This is the one place a set length is still used: with no word times nothing else says where a thought ends. Dead talk was not cut, no pause could be kept or cut, and the end is not a sentence end.')
            envelope = [pscustomobject]@{ start = [int]$a; length = [int][Math]::Ceiling($b - $a) } }
        $res.Moment = Update-MomentTotals $m; return $res
    }

    # ---- 3. what is said after it lands ----
    $from = $landAt - 0.3; if ($ask -and $null -ne $ask.AfterStart) { $from = [Math]::Max($landAt - 0.3, [double]$ask.AfterStart - 0.3) }
    $all = @(Get-MomentTalkWords $u $from $talkTo | Where-Object { [double]$_.s -ge $from })
    # Words said WHILE the song plays cannot be told from the song's own on a mixed sound track by the rules. When the AI
    # (or the creator) names a stretch of them as what is said, that is taken on its word, and the moment says so.
    $overSongAsked = ($ask -and $landAt -lt $pe - 1.0 -and $null -ne $ask.AfterStart -and $null -ne $ask.AfterEnd -and -not $all)
    if ($overSongAsked) {
        $all = @($u.transcript.words | ForEach-Object { $_ } | Where-Object { $_ -and [double]$_.s -ge $from -and [double]$_.s -le [double]$ask.AfterEnd + 1.5 } | ForEach-Object { [pscustomobject]@{ s = [double]$_.s; e = [Math]::Max([double]$_.s + 0.05, [Math]::Min([double]$_.e, [double]$_.s + $rules.WordMax)); w = [string]$_.w; how = 'said by ' + $who } })
        if ($all) { [void]$notes.Add("The words after it were heard while the song played. $who says they are yours and not the song's: that is a judgement, not something measured.") }
    }
    if (-not $all) { $res.Held = "nothing of your own was heard $(if ($landAt -lt $pe - 1.0) { "after that part of $label (words under a song cannot be told from the song's own on one mixed sound track)" } else { "after $label stopped" }), and a reaction with no words after it is not made into a clip by rule"; return $res }
    $sents = @(Get-MomentSentences $all); $keep = @(); $endSaid = ''; $endOk = $true
    if ($ask -and $null -ne $ask.AfterEnd) {
        # asked for to a second: it is moved to the end of the sentence it falls in, so no thought is cut
        foreach ($s in $sents) { if ($s.s -lt [double]$ask.AfterEnd - 0.2 -or -not $keep) { $keep += $s } }
        if ($keep -and [Math]::Abs([double]$keep[-1].e - [double]$ask.AfterEnd) -gt 0.6) { [void]$notes.Add("The end asked for ($(Format-MomentClock ([double]$ask.AfterEnd))) fell inside a sentence, so it was moved to that sentence's end.") }
    } else {
        $first = [double]$sents[0].s; $count = 0
        foreach ($s in $sents) {
            if ($keep -and ($s.e - $first) -gt $rules.TalkMax) { break }
            $keep += $s; $count += @($s.words).Count
            if ($count -ge $rules.MinWords -and ($s.e - $first) -ge $rules.SongMin) { break }
        }
        # one sentence that runs past the limit with no end heard: it stops at its longest breath, and says so
        if ($keep.Count -eq 1 -and ($keep[0].e - $keep[0].s) -gt $rules.TalkMax) {
            $wsL = @($keep[0].words); $best = -1; $bg = 0.0
            for ($i = 0; $i -lt $wsL.Count - 1; $i++) { $run = [double]$wsL[$i].e - $first; if ($run -lt $rules.SongMin -or $run -gt $rules.TalkMax) { continue }; $g = [double]$wsL[$i + 1].s - [double]$wsL[$i].e; if ($g -gt $bg) { $bg = $g; $best = $i } }
            if ($best -ge 0) { $cutW = @($wsL[0..$best]); $keep = @([pscustomobject]@{ s = [double]$cutW[0].s; e = [double]$cutW[-1].e; words = $cutW; ended = 'breath'; text = ((@($cutW | ForEach-Object { [string]$_.w })) -join ' ') }) }
        }
    }
    # the end lands on a sentence end (W-0467 ruling, round 3): when full stops were heard, a last sentence that has none (the talk just stops, or a pause
    # after "they would I") is not kept: the clip ends on the sentence before it, and says so. With only that one sentence there is no end to land on.
    if (-not $ask) {
        $anyStop = [bool]@($all | Where-Object { ([string]$_.w) -match '[.!?]["'')\]]?$' }).Count
        while ($anyStop -and $keep.Count -gt 1 -and [string]$keep[-1].ended -in 'end', 'pause') { [void]$notes.Add("The last thing said (`"$([string]$keep[-1].text)`") does not end in a sentence end, so the clip ends on the sentence before it."); $keep = @($keep | Select-Object -First ($keep.Count - 1)) }
        if ($anyStop -and $keep.Count -eq 1 -and [string]$keep[0].ended -in 'end', 'pause') { $res.Held = "what is said after $label has no sentence end that was heard (it stops on `"$(([string]$keep[0].words[-1].w))`"), and a clip must end where a sentence ends"; return $res }
    }
    $last = $keep[-1]
    switch ([string]$last.ended) {
        'stop' { $endSaid = "a sentence end (a full stop heard after `"$(([string]$last.words[-1].w))`" at $(Format-MomentClock $last.e))" }
        'end' { $endSaid = "where the talk stops, at $(Format-MomentClock $last.e) (no full stop was heard on the last word)"; $endOk = $true }
        'pause' { $endSaid = "a long pause after `"$(([string]$last.words[-1].w))`" at $(Format-MomentClock $last.e) (a guess at a sentence end: no full stop was heard)"; $endOk = $false }
        default { $endSaid = "a breath after `"$(([string]$last.words[-1].w))`" at $(Format-MomentClock $last.e): no sentence end was heard within $([int]$rules.TalkMax) s, so this is NOT a finished thought"; $endOk = $false }
    }

    # the words of those sentences, each marked when it is to come out, and why
    $ws = @(); foreach ($s in $keep) { foreach ($w in @($s.words)) { $ws += [pscustomobject]@{ s = [double]$w.s; e = [double]$w.e; w = [string]$w.w; out = ''; by = '' } } }
    $base = 0
    foreach ($s in $keep) {
        $n = @($s.words).Count
        foreach ($b in @(Find-MomentBackRefs $s.words)) {
            for ($i = $b.First; $i -le $b.Last; $i++) { if (-not $ws[$base + $i].out) { $ws[$base + $i].out = "it points at talk the viewer never saw (`"$($b.Phrase)`")"; $ws[$base + $i].by = 'measured' } }
        }
        $base += $n
    }
    foreach ($c in @($(if ($ask) { $ask.Cuts }) | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.start -and [double]$_.end -gt [double]$_.start })) {
        foreach ($w in $ws) { $mid = ($w.s + $w.e) / 2; if ($mid -ge [double]$c.start -and $mid -le [double]$c.end -and -not $w.out) { $w.out = $(if ([string]$c.why) { [string]$c.why } else { 'it adds nothing' }); $w.by = $who } }
    }
    # W-0467: the earliest the song can open ON THE SONG: after any word of his that sits in the opening (or in its breath)
    $openFloor = Find-MomentClearStart $u $ps ([Math]::Min($pe, $landAt) - 3.0)
    if ($null -eq $openFloor) { $res.Held = "his own words run over $label from the start of that part to its end, so no clip can open on the song alone (a clip never opens on talk)"; return $res }
    if ($openFloor -gt $ps + 0.01) { [void]$notes.Add("His own words sit at the start of that part of $label, so the song cannot open before $(Format-MomentClock $openFloor) (after the last of them and his breath).") }
    # with no AI to say which words matter, the plain rules tighten the talk themselves: loose talk goes, and what is left is kept short
    if (-not $ask) {
        [void]@(Find-MomentLooseTalk $ws)
        # 75/25 (W-0468): the talk is kept to a third of the song there is to open on (never under TalkFloor), so the song can be three times it
        $capTalk = [Math]::Max($rules.TalkFloor, ([Math]::Min($pe, $landAt) - $openFloor) * $rules.TalkShareAim / $rules.SongShareAim)
        $capSaid = Set-MomentTalkCap $ws $capTalk; if ($capSaid) { [void]$notes.Add($capSaid) }
    }
    $kept = @($ws | Where-Object { -not $_.out })
    # when the end of the last sentence was itself cut out, the clip no longer ends where a sentence ends
    if ($kept.Count -and $ws[-1].out) { $endOk = $false; $endSaid = "the last words kept, `"$([string]$kept[-1].w)`" at $(Format-MomentClock $kept[-1].e): the end of that sentence was cut out ($([string]$ws[-1].out)), so this is not a sentence end" }
    if ($kept.Count -lt 3) {
        $why = @($ws | Where-Object { $_.out } | ForEach-Object { $_.out } | Select-Object -Unique) -join '; '
        $res.Held = $(if ($why) { "what is said after $label stops cannot stand on its own: $why, and nothing else is said" } else { "too little is said after $label stops ($($kept.Count) word(s)) to make a clip" }); return $res
    }

    # runs of kept words, parted where words came out or nobody spoke for 0.9 s
    # a pause of PauseCut or more is dead air and parts two runs, unless it makes a point (W-0477): then the words stay one run, the pause stays whole, and the moment says so
    $runs = @(); $cur = $null; $gapWhy = @{}; $keptPauses = @(); $payoffAt = [double]$keep[-1].s
    for ($i = 0; $i -lt $ws.Count; $i++) {
        $w = $ws[$i]; if ($w.out) { continue }
        $prev = $null; for ($k = $i - 1; $k -ge 0; $k--) { if (-not $ws[$k].out) { $prev = $ws[$k]; break } }
        $outBetween = @(); for ($k = $i - 1; $k -ge 0 -and $ws[$k].out; $k--) { $outBetween = @($ws[$k]) + $outBetween }
        $pause = 0.0; if ($prev) { $pause = $w.s - $prev.e }
        $pointed = ''; if ($cur -and -not $outBetween -and $pause -ge $rules.PauseCut) { $pointed = Get-MomentPointPause $ws $i $payoffAt; if ($pointed) { $keptPauses += [pscustomobject][ordered]@{ start = [Math]::Round([double]$prev.e, 2); end = [Math]::Round([double]$w.s, 2); seconds = [Math]::Round($pause, 2); why = "a pause of $([Math]::Round($pause, 1)) s at $(Format-MomentClock ([double]$prev.e)) was KEPT whole, not cut as dead air: $pointed" } } }
        if (-not $cur -or $outBetween -or ($pause -ge $rules.PauseCut -and -not $pointed)) {
            $cur = [pscustomobject]@{ words = (New-Object Collections.ArrayList); gapOut = $outBetween; pause = $pause; prevAny = $(if ($i -gt 0) { $ws[$i - 1] } else { $null }); nextAny = $null; first = $i }
            $runs += $cur
        }
        [void]$cur.words.Add($w); $cur.nextAny = $(if ($i + 1 -lt $ws.Count) { $ws[$i + 1] } else { $null })
    }
    # what is said straight after the last word kept (so the last piece cannot end inside the next word)
    $afterAll = $all | Where-Object { [double]$_.s -gt $kept[-1].e - 0.01 } | Select-Object -First 1

    # ---- 1. the part of the song that causes it ----
    $songEnd = [Math]::Min($pe, $landAt); $songStart = $null; $songWhy = ''; $songBy = 'measured'
    $talk = 0.0; foreach ($r in $runs) { $talk += ($r.words[-1].e + $rules.PadOut) - ($r.words[0].s - $rules.PadIn) }
    if ($ask -and $null -ne $ask.SongStart -and $null -ne $ask.SongEnd) {
        $a = [Math]::Max($ps, [double]$ask.SongStart); $b = [Math]::Min([Math]::Min($pe, $landAt), [double]$ask.SongEnd)
        if ($b - $a -lt 1.0) { $res.Held = "the song part asked for ($(Format-MomentClock ([double]$ask.SongStart)) to $(Format-MomentClock ([double]$ask.SongEnd))) is not a stretch where $label plays, and a clip that does not play what is reacted to is not made"; return $res }
        $songStart = $a; $songEnd = $b; $songBy = $who; $songWhy = "the part of the song chosen by $who"
    } else {
        # W-0468: about 75 percent song, 25 percent his words, so the song is three times the talk kept; W-0469: no cap on it, only what plays
        $want = $talk * $rules.SongShareAim / $rules.TalkShareAim; $songStart = [Math]::Max($openFloor, $songEnd - $want)
        $songWhy = "the song as it plays up to where it stops: about three times the $([Math]::Round($talk, 1)) s of talk kept, so the clip is about 75 percent song and 25 percent your words"
        if ($songEnd - $openFloor -lt $want - 0.05) { $songWhy += "; the song only plays for $([Math]::Round($songEnd - $openFloor, 1)) s there in the clear, so that is all of it" }
    }
    $opens = ''; $opensLine = ''
    if ($songBy -eq 'measured') {
        # W-0467: open on the song, never on talk. On its hook line when that sits where the 75/25 aim puts the opening, else where a sung line begins, else at the part's start
        $hook = $null
        if ($talk -gt 0 -and $songEnd - $openFloor -gt $rules.HookLow * $talk) { $hook = Find-MomentHookLine $u $song ([Math]::Max($openFloor, $songEnd - $rules.HookHigh * $talk)) ($songEnd - $rules.HookLow * $talk) ($songEnd - $want) }
        if ($hook -and ($songEnd - [double]$hook.Start) -ge 3.0) { $songStart = [Math]::Max($openFloor, [double]$hook.Start - $rules.PadIn); $opens = 'hook line'; $opensLine = [string]$hook.Text; $songWhy += "; opened on its hook line `"$([string]$hook.Text)`" (shown on the screen in $([int]$hook.Looks) places of the song), where it is sung" }
        else {
            $ls = @(Get-MomentLineStarts $u ([int]$song.id) $songStart ($songStart + 6.0) | Where-Object { $songEnd - $_ -ge [Math]::Max(3.0, 0.6 * ($songEnd - $songStart)) })
            if ($ls) { $songStart = [Math]::Max($openFloor, [double]$ls[0] - $rules.PadIn); $opens = 'sung line'; $songWhy += '; opened where a sung line begins' }
            elseif ($songStart -le $openFloor + 0.01) { $opens = 'song start'; $songWhy += '; opened at the start of the song as it plays there' }
            else { $opens = 'mid line'; $songWhy += '; no sung line was heard beginning near its start, so it opens mid-line' }
        }
    }
    # whatever chose the opening (the rules, the AI, the creator): it opens after his words, never inside one or its breath
    $cs = Find-MomentClearStart $u $songStart ($songEnd - 3.0)
    if ($null -eq $cs) { $res.Held = "his own words run over $label from where the song part would open to where it stops, so no clip can open on the song alone"; return $res }
    if ($cs -gt $songStart + 0.01) { $songWhy += "; moved from $(Format-MomentClock $songStart) to $(Format-MomentClock $cs): a word of his sat there, and the song opens after it and its breath"; $songStart = $cs; $opens = 'after his words' }
    if ($talk -lt 3.0) { $res.Held = "too little is said after $label stops ($([Math]::Round($talk, 1)) s of talk) to make a clip of a reaction"; return $res }
    $estShare = ($songEnd - $songStart) / [Math]::Max(0.1, ($songEnd - $songStart) + $talk)
    if ($songEnd - $songStart -ge 3.0 -and ($estShare -lt $rules.ShareLow -or $estShare -gt $rules.ShareHigh)) { $res.Held = "the song plays for $([Math]::Round($songEnd - $songStart, 1)) s in the clear and what is said after it runs $([Math]::Round($talk, 1)) s: $([int][Math]::Round(100 * $estShare)) percent song, and Check passes $([int](100 * $rules.ShareLow)) to $([int](100 * $rules.ShareHigh)) percent song (the aim is 75 and 25). The song could not be made longer and the talk could not be cut shorter without cutting inside a thought, so it is held back and not made as a clip that cannot pass"; return $res }
    if ($songEnd - $songStart -lt 3.0) { $res.Held = "too little of $label plays before it stops ($([Math]::Round($songEnd - $songStart, 1)) s) to show what is being reacted to"; return $res }
    if ($songEnd - $songStart -lt $rules.SongMin) { [void]$notes.Add("Only $([Math]::Round($songEnd - $songStart, 1)) s of the song fits, because the talk after it is short. That may be too little to tell what is being reacted to.") }

    # ---- the pieces, and what was cut with the reason for each ----
    $pieces = @(); $cuts = @()
    $cut = { param($a, $b, $why, $ckind, $by, $said) if ($b - $a -gt 0.01) { [pscustomobject][ordered]@{ start = [Math]::Round([double]$a, 2); end = [Math]::Round([double]$b, 2); seconds = 0.0; why = [string]$why; kind = [string]$ckind; by = [string]$by; words = [string]$said } } }
    $at = $songStart; $what = 'the song'; $whyP = $songWhy; $edges = @()
    for ($q = 0; $q -lt $runs.Count; $q++) {
        $r = $runs[$q]; $a = $r.words[0].s - $rules.PadIn; $prevWord = $(if ($q -eq 0) { $null } else { $runs[$q - 1].words[-1] })
        $prevEnd = $(if ($q -eq 0) { $songEnd } elseif ($r.gapOut) { [Math]::Max($prevWord.e, [Math]::Min($prevWord.e + $rules.PadOut, [double]$r.gapOut[0].s + 0.05)) } else { $prevWord.e + $rules.PadOut })
        $said = ((@($r.gapOut | ForEach-Object { $_.w })) -join ' ')
        if ($q -eq 0 -and -not $r.gapOut -and ($r.words[0].s - $songEnd) -ge $rules.PauseCut) {
            $pp = Get-MomentPointPause $ws ([int]$r.first) $payoffAt
            if ($pp) { $keptPauses = @($keptPauses) + @([pscustomobject][ordered]@{ start = [Math]::Round($songEnd, 2); end = [Math]::Round([double]$r.words[0].s, 2); seconds = [Math]::Round([double]$r.words[0].s - $songEnd, 2); why = "the pause of $([Math]::Round([double]$r.words[0].s - $songEnd, 1)) s after the song stops at $(Format-MomentClock $songEnd) was KEPT whole, not cut as dead air: $pp" }); $what = 'the song, then your words'; continue }
        }
        if ($q -eq 0 -and -not $r.gapOut -and ($r.words[0].s - $songEnd) -lt $rules.PauseCut) { $what = 'the song, then your words'; continue }      # the talk follows straight on
        $room = $(if ($r.gapOut) { 0.15 } else { $rules.CutGap })
        if ($a - $prevEnd -lt $room) { if ($q -eq 0) { $what = 'the song, then your words' }; foreach ($gw in @($r.gapOut)) { $gw.out = ''; $gw.by = '' }; continue }      # no room for a cut: the pieces touch, and those words stay in
        $why = if ($r.gapOut) { (@($r.gapOut | ForEach-Object { [string]$_.out } | Select-Object -Unique)) -join '; ' } elseif ($q -eq 0) { "neither the song nor your words: $([Math]::Round($r.words[0].s - $songEnd, 1)) s after the song stops with nothing said" } else { "a pause of $([Math]::Round($r.pause, 1)) s with nothing said" }
        $pieces += (& $new $at $prevEnd $what $whyP)
        # a cut that only takes out loose talk (a filler, a stutter, a start given up) is one the clip can do without: it is "loose", and is made only when it lands on quiet
        $looseOnly = ($r.gapOut -and -not @($r.gapOut | Where-Object { ([string]$_.out) -notmatch '^(a filler|a stutter|a start that was given up|the sentence trails off)' }).Count)
        $made = (& $cut $prevEnd $a $why $(if ($looseOnly) { 'loose' } elseif ($r.gapOut) { 'words' } else { 'pause' }) $(if ($r.gapOut) { [string]$r.gapOut[0].by } else { 'measured' }) $said); $cuts += $made
        # where each side of this cut may be moved to find a quiet point. The ear's word times are a little early and a
        # little loose, so each side is looked for a short way either side of where the words say it is.
        $nextOfPrev = $(if ($q -eq 0) { $null } else { $runs[$q - 1].nextAny })
        $edges += [pscustomobject]@{ cut = $made; endLo = $(if ($prevWord) { $prevWord.e - 0.05 } else { $null }); endHi = $(if ($prevWord) { [Math]::Min($prevWord.e + 0.6, $(if ($nextOfPrev) { [Math]::Max($prevWord.e, [double]$nextOfPrev.s) + 0.25 } else { $prevWord.e + 0.6 })) } else { $null })
                                     startLo = [Math]::Max($(if ($r.prevAny) { [double]$r.prevAny.e - 0.05 } else { $prevEnd }), $r.words[0].s - 0.45); startHi = $r.words[0].s + $(if ($r.gapOut) { 0.25 } else { 0.05 }) }
        $at = $a; $what = 'your words'; $whyP = 'what is said after it lands'
    }
    $lastW = $runs[-1].words[-1]; $endAt = $lastW.e + $rules.PadOut; if ($afterAll) { $endAt = [Math]::Max($lastW.e + 0.02, [Math]::Min($endAt, [double]$afterAll.s - 0.02)) }
    $pieces += (& $new $at $endAt $what $whyP)
    # the first piece is the song when the talk does not follow straight on
    if ($pieces.Count -gt 1 -and $pieces[0].what -eq 'the song') { $pieces[0].why = $songWhy }
    $short = @($pieces | Where-Object { ([double]$_.end - [double]$_.start) -lt $rules.MinPiece })
    foreach ($sp in $short) { $cuts += (& $cut $sp.start $sp.end "too short to show on its own ($([Math]::Round([double]$sp.end - [double]$sp.start, 1)) s)" 'short' 'measured' '') }
    $pieces = @($pieces | Where-Object { ([double]$_.end - [double]$_.start) -ge $rules.MinPiece })
    if (-not $pieces) { $res.Held = 'nothing long enough to show was left after the cuts'; return $res }

    $kept = @($ws | Where-Object { -not $_.out })      # (words that were to come out but had no room for a cut are back in)
    $overSong = Get-MomentHeardUnderSong $u ([int]$song.id) $songStart $songEnd
    $first3 = Get-MomentHeardUnderSong $u ([int]$song.id) $songStart ($songStart + 3.0)
    $people = $null; if ($u.PSObject.Properties['people'] -and $u.people) { $people = $u.people.count }
    $sees = if ($people -ge 1) { "the $(if ($people -eq 1) { 'person' } else { "$people people" }) on camera while the song plays, as found when the recording was understood (the made clip is checked for faces on its first frame)" } else { $script:MomentNotWritten }
    $hears = "the song ($label) from the first frame" + $(if ($first3) { ": `"$first3`" (as the ear heard it over the music; it may be misheard)" } else { '' })
    $cutBack = @($cuts | Where-Object { $_.why -match 'never saw' }).Count
    $m = [pscustomobject][ordered]@{ version = $script:MomentVersion; kind = $kind; nominatedBy = $nominatedBy; decidedBy = $who; song = $songNote
        songSpan = [pscustomobject][ordered]@{ start = [Math]::Round($songStart, 2); end = [Math]::Round($songEnd, 2); seconds = 0.0; by = $songBy; why = $songWhy; opens = $opens; line = $opensLine }
        reaction = [pscustomobject][ordered]@{ start = [Math]::Round($songStart, 2); end = [Math]::Round($songEnd, 2); what = $script:MomentNotWritten; heardOverIt = $overSong; by = 'measured' }
        after = [pscustomobject][ordered]@{ start = [Math]::Round([double]$kept[0].s, 2); end = [Math]::Round($endAt, 2); words = ((@($kept | ForEach-Object { $_.w })) -join ' '); endsOn = $endSaid; endsOnSentence = [bool]$endOk; by = $(if ($ask -and ($null -ne $ask.AfterEnd -or $null -ne $ask.AfterStart)) { $who } else { 'measured' }) }
        standsAlone = "The song it reacts to plays in it, and no line left in it points at talk the viewer never saw$(if ($cutBack) { " ($cutBack such line(s) cut)" })."; standsAloneBy = 'measured'
        firstThreeSeconds = [pscustomobject][ordered]@{ sees = $sees; hears = $hears; by = 'measured' }
        headline = ''; headlineBy = $script:MomentNotWritten
        pieces = @($pieces); cuts = @($cuts | Sort-Object { [double]$_.start }); attached = @()
        length = 0.0; songSeconds = 0.0; songShare = 0.0; cutsOnSound = $null; wordsKnown = $true; keptPauses = @($keptPauses); notes = @(@($notes) + @($keptPauses | ForEach-Object { [string]$_.why })); envelope = $null }
    $m | Add-Member -NotePropertyName edges -NotePropertyValue @($edges)
    $m | Add-Member -NotePropertyName talkWords -NotePropertyValue @($kept)
    $m | Add-Member -NotePropertyName nextWordAt -NotePropertyValue $(if ($afterAll) { [double]$afterAll.s } else { $null })
    $res.Moment = Update-MomentTotals $m; return $res
}

# A held-back candidate, as it is written down: at (seconds), kind, nominatedBy, why, about (song id or $null), attachedTo.
function New-HeldMoment([double]$at, [string]$kind, [string]$nominatedBy, [string]$why, $songId = $null) {
    return [pscustomobject][ordered]@{ at = [Math]::Round($at, 1); clock = (Format-MomentClock $at); kind = $kind; nominatedBy = $nominatedBy; why = $why; about = $songId; attachedTo = $null; decidedBy = 'measured' }
}

# Talk that was nominated on its own, kept as the CLOSE of the song's clip it follows: the sentence around $at is added
# as a later piece, and the talk between is cut. Returns '' when it was attached, else why it could not be.
function Add-MomentClose($u, $m, [double]$at, [double]$talkTo) {
    $rules = $script:MomentRules; $lastEnd = [double](@($m.pieces)[-1].end)
    $ws = @(Get-MomentTalkWords $u ($lastEnd - 0.05) $talkTo | Where-Object { [double]$_.s -ge $lastEnd - 0.05 }); if (-not $ws) { return 'no words were heard there' }
    $sents = @(Get-MomentSentences $ws)
    $s = $sents | Where-Object { $at -ge $_.s - 1.0 -and $at -le $_.e + 1.0 } | Select-Object -First 1
    if (-not $s) { $s = $sents | Where-Object { $_.s -ge $at -and $_.s - $at -le 6.0 } | Select-Object -First 1 }
    if (-not $s) { return 'no sentence was heard at that moment' }
    if (@($s.words).Count -lt 3) { return "only $(@($s.words).Count) word(s) are said there" }
    if (($s.e - $s.s) -gt $rules.CloseMax) { return "the sentence there runs $([int]($s.e - $s.s)) s, too long for a close" }
    if ([string]$s.ended -notin 'stop', 'end') { return 'the sentence there has no end that was heard' }
    if (@(Find-MomentBackRefs $s.words).Count) { return 'the line there points at talk the viewer never saw' }
    $a = [Math]::Max($lastEnd, $s.s - $rules.PadIn); $next = $ws | Where-Object { [double]$_.s -gt $s.e - 0.01 } | Select-Object -First 1
    $b = $s.e + $rules.PadOut; if ($next) { $b = [Math]::Max($s.e + 0.02, [Math]::Min($b, [double]$next.s - 0.02)) }
    if ($a - $lastEnd -ge $rules.CutGap) {
        $m.cuts = @($m.cuts) + @([pscustomobject][ordered]@{ start = [Math]::Round($lastEnd, 2); end = [Math]::Round($a, 2); seconds = 0.0; why = "the talk between what is said after the song and its close, left out ($([int]($a - $lastEnd)) s)"; kind = 'between'; by = 'measured'; words = '' })
        $m.pieces = @($m.pieces) + @([pscustomobject][ordered]@{ start = [Math]::Round($a, 2); end = [Math]::Round($b, 2); seconds = 0.0; what = 'your words (the close)'; why = 'talk nominated on its own, with no song in it: kept as the close of this clip, the song it follows' })
        $m.edges = @($m.edges) + @([pscustomobject]@{ cut = @($m.cuts)[-1]; endLo = $null; endHi = $null; startLo = [Math]::Max($lastEnd, $s.s - 0.45); startHi = $s.s + 0.05 })
    } else { @($m.pieces)[-1].end = [Math]::Round($b, 2) }
    $m.after.endsOn = "a sentence end (the close, `"$([string]$s.words[-1].w)`" at $(Format-MomentClock $s.e))"; $m.after.endsOnSentence = $true
    $m | Add-Member -NotePropertyName close -NotePropertyValue ([pscustomobject][ordered]@{ start = [Math]::Round($s.s, 2); end = [Math]::Round($b, 2); words = [string]$s.text; by = 'measured'; why = "it comes $([int]($s.s - [double]$m.songSpan.end)) s after the song stopped, so it is taken to be about it (a guess)" }) -Force
    [void](Update-MomentTotals $m); return ''
}

# EVERY moment of a Reactions recording, by the rules: the ones that are clips (Moments) and the ones held back with
# the reason (Held), plus Notes in plain words. $levels: loudness per second (a hint only). $extra: candidates that
# came from loudness, talk picking up or the microphone (PeakSec, Why): each is placed against the rules.
function Get-ReactionMoments($u, [double[]]$levels, [int]$recSeconds, [int]$seconds = 45, $extra = @()) {
    $moments = @(); $held = @(); $notes = @(); $rules = $script:MomentRules
    $songs = @(Get-UnderstoodSongs $u); $talks = @($u.talk | ForEach-Object { $_ } | Where-Object { $_ })
    $mic = ($u.PSObject.Properties['transcript'] -and $u.transcript -and [string]$u.transcript.track -eq 'mic')
    $cands = @(Get-ReactionCandidates $u $levels $recSeconds)
    foreach ($c in @($cands | Where-Object { $_.Kind -ne 'during' })) {
        $song = $songs | Where-Object { [int]$_.id -eq [int]$c.SongId } | Select-Object -First 1
        $part = @($song.parts | ForEach-Object { $_ }) | Where-Object { [Math]::Abs([double]$_.end - [double]$c.SongEnd) -lt 0.01 } | Select-Object -First 1
        $by = "the song stops there and talk follows (from what was understood of the recording, not from loudness)"
        $r = New-ReactionMoment -u $u -song $song -part $part -landAt ([double]$c.SongEnd) -talkTo ([double]$c.TalkEnd) -kind ([string]$c.Kind) -nominatedBy $by -seconds $seconds
        if ($r.Moment) { $r.Moment | Add-Member -NotePropertyName talkStart -NotePropertyValue ([double]$c.SongEnd); $r.Moment | Add-Member -NotePropertyName talkEnd -NotePropertyValue ([double]$c.TalkEnd); $moments += $r.Moment }
        else { $held += (New-HeldMoment ([double]$c.SongEnd) ([string]$c.Kind) $by $r.Held ([int]$c.SongId)) }
    }
    # words said over a song are a moment too, loud or not: only where they can be told from the song's own
    if ($mic -and (Test-UnderstoodWords $u)) {
        foreach ($song in $songs) { foreach ($part in @($song.parts | ForEach-Object { $_ })) {
            $ws = @(Get-MomentTalkWords $u ([double]$part.start + $rules.SongMin) ([double]$part.end - 1.0)); $run = @()
            for ($i = 0; $i -le $ws.Count; $i++) {
                if ($i -lt $ws.Count -and (-not $run -or ($ws[$i].s - $run[-1].e) -lt 1.5)) { $run += $ws[$i]; continue }
                if ($run.Count -ge 4 -and -not @($moments | Where-Object { $run[0].s -ge [double]$_.songSpan.start -and $run[0].s -le [double]@($_.pieces)[-1].end }).Count) {
                    $by = 'your own words over the song, loud or not (your microphone has its own sound track, so they can be told from the song''s)'
                    $r = New-ReactionMoment -u $u -song $song -part $part -landAt ([double]$run[0].s) -talkTo ([double]$run[-1].e + 0.5) -kind 'during' -nominatedBy $by -seconds $seconds
                    if ($r.Moment) { $r.Moment | Add-Member -NotePropertyName talkStart -NotePropertyValue ([double]$run[0].s); $r.Moment | Add-Member -NotePropertyName talkEnd -NotePropertyValue ([double]$run[-1].e + 0.5); $moments += $r.Moment }
                    else { $held += (New-HeldMoment ([double]$run[0].s) 'during' $by $r.Held ([int]$song.id)) }
                }
                $run = @(); if ($i -lt $ws.Count) { $run += $ws[$i] }
            }
        } }
    } elseif ($songs -and (Test-UnderstoodWords $u)) { $notes += 'Words said OVER a song were not used to nominate moments: this recording has one mixed sound track, where they cannot be told from the song''s own words at this stage. Where a song stops and talk follows is nominated whether it is loud or quiet.' }

    # everything nominated some other way (the loudest moment over a song, loudness, the talk picking up, the mic)
    $others = @($cands | Where-Object { $_.Kind -eq 'during' } | ForEach-Object { [pscustomobject]@{ PeakSec = [double]$_.PeakSec; Why = 'the loudest moment while a song played' } })
    foreach ($x in @($extra | Where-Object { $_ })) { $others += [pscustomobject]@{ PeakSec = [double]$x.PeakSec; Why = $(switch ([string]$x.Why) { 'talk' { 'the talking picked up' } 'mic' { 'your microphone spiked' } 'you' { 'you clipped it live' } default { 'loudness' } }) } }
    foreach ($x in $others) {
        $t = [double]$x.PeakSec; $clock = Format-MomentClock $t
        $inPiece = $moments | Where-Object { $mm = $_; @($mm.pieces | Where-Object { $t -ge [double]$_.start - 1.0 -and $t -le [double]$_.end + 1.0 }).Count } | Select-Object -First 1
        if ($inPiece) { $inPiece.notes = @($inPiece.notes) + @("Also nominated by $($x.Why), at $($clock): that moment is already inside this clip."); continue }
        $song = $null; $part = $null
        foreach ($s in $songs) { foreach ($p in @($s.parts | ForEach-Object { $_ })) { if ($t -ge [double]$p.start -and $t -lt [double]$p.end) { $song = $s; $part = $p } } }
        if ($song) {
            $why = "It is a moment while $(Get-SongLabel $song) plays (at $clock), nominated by $($x.Why). "
            $why += $(if ($mic) { 'Nothing of your own was heard around it, and a reaction with no words after it is not made into a clip by rule.' } else { 'What was said after it cannot be told from the song''s own words on this recording''s one mixed sound track, so by rule it is not a clip of its own. The AI judge, when it is on, may keep it.' })
            $h = New-HeldMoment $t 'during' $x.Why $why ([int]$song.id); $held += $h; continue
        }
        $talk = $talks | Where-Object { $t -ge [double]$_.start -and $t -lt [double]$_.end } | Select-Object -First 1
        $about = $null; if ($talk -and $null -ne $talk.about) { $about = [int]$talk.about }
        $h = New-HeldMoment $t 'talk' $x.Why '' $about
        if (-not $about) { $h.why = "Talk only, at $($clock): no song plays in it and it is not about a song the tool can name$(if ($talk -and [string]$talk.kind -eq 'before') { ' (it comes before the first song)' }). A clip must show what is being reacted to, so it is held back." ; $held += $h; continue }
        $m = $moments | Where-Object { [int]$_.song.id -eq $about -and $_.PSObject.Properties['talkStart'] -and [Math]::Abs([double]$_.talkStart - [double]$talk.start) -le 2.0 } | Select-Object -First 1
        $label = Get-SongLabel ($songs | Where-Object { [int]$_.id -eq $about } | Select-Object -First 1)
        if (-not $m) { $h.why = "Talk only, at $($clock): no song plays in it. It follows $label, but that song has no clip to attach it to. Held back."; $held += $h; continue }
        if (-not $m.wordsKnown) { $h.why = "Talk only, at $($clock): no song plays in it. It could not be attached to the clip about $label because the words of this recording were not heard."; $held += $h; continue }
        if (($t - [double]$talk.start) -gt $rules.AttachWithin) { $h.why = "Talk only, at $($clock): no song plays in it. It comes $([int]($t - [double]$talk.start)) s after $label stopped, too long after to say it is about that song, so it is held back and not attached."; $held += $h; continue }
        $no = Add-MomentClose $u $m $t ([double]$talk.end)
        if ($no) { $h.why = "Talk only, at $($clock): no song plays in it. It follows $label but could not be kept as that clip's close ($no). Held back." }
        else { $h.why = "Talk only, at $($clock): no song plays in it, so it is not a clip of its own. It is kept as the close of the clip about $label, which it follows."; $h.attachedTo = [int]$m.song.id; $m.attached = @($m.attached) + @($h) }
        $held += $h
    }
    return [pscustomobject]@{ Moments = @($moments | Sort-Object { [double]$_.songSpan.start }); Held = @($held); Notes = @($notes) }
}

# Moves every cut onto a quiet point, as the sound itself says. $env: loudness (dBFS) every $hop seconds from $envStart
# (seconds into the recording). A pause that is NOT quiet (a laugh, a gasp: something is heard in it) is not cut.
# Says how many cut points still land on sound (cutsOnSound).
function Set-MomentCutPoints($m, [double[]]$lv, [double]$envStart, [double]$hop = 0.01) {
    if (-not $m -or -not $m.wordsKnown -or -not $lv -or $lv.Length -lt 10) { return $m }
    $rules = $script:MomentRules; $ix = { param([double]$t) [int][Math]::Max(0, [Math]::Min($lv.Length - 1, [Math]::Round(($t - $envStart) / $hop))) }
    # the level of the talk: the loud tenth of the sound inside their words
    $inWords = New-Object 'Collections.Generic.List[double]'
    foreach ($w in @($m.talkWords)) { for ($i = (& $ix ([double]$w.s)); $i -le (& $ix ([double]$w.e)); $i++) { $inWords.Add($lv[$i]) } }
    if ($inWords.Count -lt 20) { return $m }
    $sorted = $inWords.ToArray(); [Array]::Sort($sorted); $ref = $sorted[[int]($sorted.Length * 0.9)]
    $quietest = { param([double]$lo, [double]$hi)
        $a = & $ix $lo; $b = & $ix $hi; if ($b -lt $a) { $b = $a }; $best = $a; $bv = 1e9
        for ($i = $a; $i -le $b; $i++) { $v = ($lv[[Math]::Max(0, $i - 1)] + $lv[$i] + $lv[[Math]::Min($lv.Length - 1, $i + 1)]) / 3.0; if ($v -lt $bv - 0.5) { $bv = $v; $best = $i } }
        [pscustomobject]@{ T = $envStart + $best * $hop; Db = $bv } }
    $onSound = 0; $drop = @(); $cuts = @($m.cuts); $pieces = @($m.pieces)
    foreach ($e in @($m.edges)) {
        $c = $e.cut; if (-not $c -or $cuts -notcontains $c) { continue }
        if ([string]$c.kind -eq 'pause') {
            # is it dead? the loud quarter of the sound inside the pause against the level of the talk
            $a = & $ix ([double]$c.start + 0.05); $b = & $ix ([double]$c.end - 0.05); $seg = @(); for ($i = $a; $i -le $b; $i++) { $seg += $lv[$i] }
            if ($seg.Count -ge 5) { $ss = @($seg | Sort-Object); $q3 = $ss[[int]($ss.Count * 0.75)]; if ($q3 -gt $ref - $rules.QuietBelow) { $drop += $c; $m.notes = @($m.notes) + @("A pause of $([Math]::Round([double]$c.end - [double]$c.start, 1)) s at $(Format-MomentClock ([double]$c.start)) was NOT cut: something is heard in it (a laugh, a breath, a sound), so it may be part of the reaction."); continue } }
        }
        $pBefore = $pieces | Where-Object { [Math]::Abs([double]$_.end - [double]$c.start) -lt 0.011 } | Select-Object -First 1
        $pAfter = $pieces | Where-Object { [Math]::Abs([double]$_.start - [double]$c.end) -lt 0.011 } | Select-Object -First 1
        $levels = @()
        if ($null -ne $e.endLo -and $pBefore) { $q = & $quietest ([double]$e.endLo) ([double]$e.endHi); $pBefore.end = [Math]::Round($q.T, 2); $c.start = $pBefore.end; $levels += $q.Db }
        if ($null -ne $e.startLo -and $pAfter) { $q = & $quietest ([double]$e.startLo) ([double]$e.startHi); $pAfter.start = [Math]::Round([Math]::Max($q.T, [double]$c.start + 0.05), 2); $c.end = $pAfter.start; $levels += $q.Db }
        $loud = @($levels | Where-Object { $_ -gt $ref - $rules.QuietBelow }).Count
        if ($loud -and [string]$c.kind -eq 'loose') {
            # loose talk that could only be cut on sound stays in: a join that is heard is worse than a stutter
            $drop += $c; $mid = ([double]$c.start + [double]$c.end) / 2; $tw = @($m.talkWords)
            $m.after.words = ((@($tw | Where-Object { [double]$_.s -lt $mid } | ForEach-Object { [string]$_.w }) + @([string]$c.words) + @($tw | Where-Object { [double]$_.s -ge $mid } | ForEach-Object { [string]$_.w }) | Where-Object { $_ }) -join ' ')
            $m.notes = @($m.notes) + @("`"$([string]$c.words)`" at $(Format-MomentClock ([double]$c.start)) was NOT cut ($([string]$c.why)): the talk does not stop there, so the join would have been heard."); continue
        }
        $c | Add-Member -NotePropertyName quiet -NotePropertyValue ($loud -eq 0) -Force
        $c | Add-Member -NotePropertyName levelDb -NotePropertyValue $(if ($levels) { [Math]::Round(($levels | Measure-Object -Maximum).Maximum, 1) } else { $null }) -Force
        if ($loud) { $onSound++ }
    }
    if ($drop) {
        # a pause that is kept: the pieces either side of it become one again
        $keepCuts = @($cuts | Where-Object { $drop -notcontains $_ })
        foreach ($d in $drop) { $c = $d; $a = $pieces | Where-Object { [Math]::Abs([double]$_.end - [double]$c.start) -lt 0.011 } | Select-Object -First 1; $b = $pieces | Where-Object { [Math]::Abs([double]$_.start - [double]$c.end) -lt 0.011 } | Select-Object -First 1
            if ($a -and $b) { $a.end = $b.end; if ($a.what -eq 'the song' -and $b.what -match 'words') { $a.what = 'the song, then your words' }; $pieces = @($pieces | Where-Object { $_ -ne $b }) } }
        $cuts = $keepCuts
    }
    # the very end: the quietest point after the last word. The next word's own start IS the wall (round 3: a clip
    # that was allowed 0.3 s past it ended on the first word of the next sentence, "The" with "the" 0.16 s later).
    $lw = @($m.talkWords)[-1]; $lastP = $pieces[-1]
    if ($lw -and -not $m.PSObject.Properties['close'] -and [double]$lastP.end -ge [double]$lw.e) {
        $hiE = [double]$lw.e + 0.6; if ($m.PSObject.Properties['nextWordAt'] -and $null -ne $m.nextWordAt) { $hiE = [Math]::Min($hiE, [Math]::Max([double]$lw.e + 0.1, [double]$m.nextWordAt - 0.05)) }
        $q = & $quietest ([double]$lw.e + 0.02) $hiE; $endQuiet = ($q.Db -le $ref - $rules.QuietBelow); $tE = [double]$q.T
        # a little air after the word, for as long as it stays quiet (up to 0.15 s), so the clip does not stop on the word's last breath
        if ($endQuiet) { $kE = & $ix $tE; $limE = & $ix ([Math]::Min($hiE, $tE + 0.15)); while ($kE + 1 -le $limE -and $lv[$kE + 1] -le $ref - $rules.QuietBelow) { $kE++ }; $tE = $envStart + $kE * $hop }
        $lastP.end = [Math]::Round([Math]::Max($tE, [double]$lw.e + 0.02), 2); $m.after.end = $lastP.end
        $m.after | Add-Member -NotePropertyName endLevelDb -NotePropertyValue ([Math]::Round($q.Db, 1)) -Force; $m.after | Add-Member -NotePropertyName endQuiet -NotePropertyValue $endQuiet -Force
        if (-not $endQuiet) { $onSound++; $m.notes = @($m.notes) + @("The clip's end could not be put on a quiet point: `"$([string]$lw.w)`" runs straight into what is said next. Listen to the end.") }
    }
    $m.pieces = @($pieces); $m.cuts = @($cuts); $m.cutsOnSound = $onSound; $m.edges = @()
    if ($onSound) { $m.notes = @($m.notes) + @("$onSound cut(s) could not be put on a quiet point: the talk does not stop there. Listen to those joins.") }
    return (Update-MomentTotals $m)
}

# The part of the recording a moment's found clip is copied from (whole seconds): from its first piece to its last.
function Get-MomentEnvelope($m) {
    if ($m.envelope) { return $m.envelope }
    $a = [int][Math]::Floor([double]@($m.pieces)[0].start); $b = [double]@($m.pieces)[-1].end
    return [pscustomobject]@{ start = $a; length = [int][Math]::Ceiling($b - $a + 0.75) }
}
# The moment as it is written into clips.json: plain fields only.
function ConvertTo-MomentNote($m) {
    $o = [ordered]@{}; foreach ($p in $m.PSObject.Properties) { if ($p.Name -in 'edges', 'talkWords', 'envelope', 'talkStart', 'talkEnd', 'nextWordAt') { continue }; $o[$p.Name] = $p.Value }
    $o['nobodyListened'] = 'Chosen from word times, the song''s clock and sound levels. Nobody has listened to it.'
    return [pscustomobject]$o
}
# The pieces of a moment on a found clip's own clock (the clip starts $recStart seconds into the recording).
function Get-MomentPiecesInClip($meta, [double]$recStart, [double]$clipLength) {
    if (-not $meta -or -not $meta.PSObject.Properties['moment'] -or -not $meta.moment) { return @() }
    $out = @()
    foreach ($p in @($meta.moment.pieces | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.start })) {
        $a = [Math]::Max(0.0, [double]$p.start - $recStart); $b = [Math]::Min($clipLength, [double]$p.end - $recStart); if ($b - $a -ge 0.2) { $out += [pscustomobject]@{ A = $a; B = $b; What = [string]$p.what } }
    }
    return @($out | Sort-Object A)
}

# A stretch of the recording where the song plays and NOBODY TALKS, for a version that opens on a tease: $len seconds,
# as late as it can be found between $from and $before (seconds into the recording). A reaction clip shows what is
# reacted to first: it never opens on talk about a song the viewer has not heard yet, and words said over the song's
# last bars ("that was outstanding") are that talk.
# What counts as talk: from the microphone's own track, every word. On one mixed track, every word heard under the
# song that is not one of the song's own ($lyricWords: the lyric lines read off the screen), heard right or nearly; and
# when too few lyric lines were read to tell (under 8 words), ANY word heard. So this fails closed: when it cannot
# be shown that only the song is heard, there is no such stretch.
# Returns Start, End (seconds into the recording) and Said; Start is $null when there is none, and Said says why.
function Find-SongOnlyStretch($u, $song, [double]$from, [double]$before, [double]$len = 2.2, $lyricWords = @()) {
    $res = [pscustomobject]@{ Start = $null; End = $null; Said = '' }
    if (-not $u -or -not $song) { $res.Said = 'no song is known for this clip'; return $res }
    if (-not (Test-UnderstoodWords $u)) { $res.Said = 'the words of this recording were not heard, so it cannot be shown that nobody talks'; return $res }
    $tr = $u.transcript; $mic = ([string]$tr.track -eq 'mic')
    $bag = @{}; foreach ($w in @($lyricWords)) { if ($w) { $bag[[string]$w] = 1 } }
    foreach ($seen in @($song.lyricsSeen | ForEach-Object { $_ })) { foreach ($l in @($seen.lines)) { foreach ($w in @((Get-RxKey ([string]$l)) -split ' ' | Where-Object { $_.Length -ge 2 })) { $bag[$w] = 1 } } }
    $canTell = (-not $mic -and $bag.Count -ge 8); $bagList = @($bag.Keys | Where-Object { $_.Length -ge 5 })
    $isTalk = { param($w)
        if ($mic -or -not $canTell) { return $true }
        foreach ($p in @((Get-RxKey ([string]$w.w)) -split ' ' | Where-Object { $_ })) {
            if ($p.Length -lt 2 -or $bag.ContainsKey($p)) { continue }
            $near = $false; if ($p.Length -ge 5) { foreach ($b in $bagList) { if ([Math]::Abs($b.Length - $p.Length) -le 2 -and (Get-EditDistance $p $b) -le 2) { $near = $true; break } } }
            if (-not $near) { return $true }
        }
        return $false }
    $best = $null
    foreach ($part in @($song.parts | ForEach-Object { $_ } | Where-Object { $_ })) {
        $lo = [Math]::Max($from, [double]$part.start); $hi = [Math]::Min($before, [double]$part.end); if ($hi - $lo -lt $len) { continue }
        $talk = @($tr.words | ForEach-Object { $_ } | Where-Object { $_ -and [double]$_.e -gt $lo - 1 -and [double]$_.s -lt $hi + 1 } | Where-Object { & $isTalk $_ } | ForEach-Object { [pscustomobject]@{ s = [double]$_.s; e = [Math]::Min([double]$_.e, [double]$_.s + $script:MomentRules.WordMax) } })
        for ($t = $hi - $len; $t -ge $lo - 0.001; $t -= 0.1) {
            if (-not @($talk | Where-Object { $_.e -gt $t - 0.15 -and $_.s -lt $t + $len + 0.15 }).Count) { if ($null -eq $best -or $t -gt $best) { $best = $t }; break }
        }
    }
    if ($null -eq $best) { $res.Said = $(if ($mic) { 'you talk over every stretch of the song that could open the clip' } elseif (-not $canTell) { 'too few lyric lines were read off the screen to tell your words from the song''s, and words are heard over every stretch of the song that could open the clip' } else { 'words that are not the song''s are heard over every stretch of the song that could open the clip' }); return $res }
    $res.Start = [Math]::Round($best, 2); $res.End = [Math]::Round($best + $len, 2); $res.Said = "$len s of the song with nobody talking, from $(Format-MomentClock $best)"
    return $res
}

# ---------- the AI judge's part ----------
# The page the judge reads: each song with when it plays, the lines heard (those under the song say so), and the
# moments the rules found, kept and held back. Both routes to the AI are given this same text.
function Get-MomentJudgePage($u, $built, [int]$recSeconds) {
    $sb = New-Object Text.StringBuilder; $inv = [Globalization.CultureInfo]::InvariantCulture
    $f = { param([double]$v) $v.ToString('0.0', $inv) }
    [void]$sb.AppendLine("The recording is $recSeconds seconds long. All times are seconds into the recording.")
    foreach ($s in (Get-UnderstoodSongs $u)) {
        $name = 'its name could not be established (do not name it)'; if ([string]$s.title) { $name = Get-SongLabel $s }
        [void]$sb.AppendLine(''); [void]$sb.AppendLine("== Song $($s.id): $name ==")
        foreach ($p in @($s.parts | ForEach-Object { $_ })) { [void]$sb.AppendLine("It plays from $(& $f ([double]$p.start)) to $(& $f ([double]$p.end)).") }
    }
    [void]$sb.AppendLine(''); [void]$sb.AppendLine('== Everything that was heard, in order =='); [void]$sb.AppendLine('Lines marked (song playing) were heard while a song played and may be the song''s own words. Lines with no mark are the creators'' own.')
    foreach ($l in @(Get-UnderstoodLines $u 0 $recSeconds)) { [void]$sb.AppendLine(('[{0,6}-{1,6}] {2}' -f (& $f $l.Start), (& $f $l.End), $l.Text)) }
    [void]$sb.AppendLine(''); [void]$sb.AppendLine('== The moments the app found by its plain rules ==')
    $n = 0
    foreach ($m in @($built.Moments)) {
        $n++
        [void]$sb.AppendLine("Candidate $($n): song $($m.song.id). Song part $(& $f $m.songSpan.start) to $(& $f $m.songSpan.end). After: $(& $f $m.after.start) to $(& $f $m.after.end): `"$($m.after.words)`". Ends on: $($m.after.endsOn). Cut out: $(if (@($m.cuts).Count) { (@($m.cuts | ForEach-Object { "$(& $f $_.start)-$(& $f $_.end) ($($_.why))" }) -join '; ') } else { 'nothing' }).")
    }
    if (-not $n) { [void]$sb.AppendLine('None.') }
    if (@($built.Held).Count) { [void]$sb.AppendLine(''); [void]$sb.AppendLine('== Held back by the rules (you may bring one back as a moment of your own, with candidate 0, if it has a song part) =='); foreach ($h in @($built.Held)) { [void]$sb.AppendLine("At $(& $f $h.at): $($h.why)") } }
    return $sb.ToString()
}

# What the judge's answer means, put through the rules. $answer.moments[]: candidate (the number on the page, or 0 for
# a moment of its own), keep, why_held, song, song_start, song_end, during, after_start, after_end, cuts[] (start,
# end, why), stands_alone, first_three_seconds, headline, score. Returns Moments, Held and Notes like Get-ReactionMoments.
function ConvertFrom-MomentAnswer($u, $built, $answer, [int]$seconds = 45) {
    $moments = @(); $held = @($built.Held); $notes = @($built.Notes); $songs = @(Get-UnderstoodSongs $u); $talks = @($u.talk | ForEach-Object { $_ } | Where-Object { $_ })
    $base = @($built.Moments); $seen = @{}
    foreach ($a in @($answer.moments | ForEach-Object { $_ } | Where-Object { $_ })) {
        $n = [int]$a.candidate; $old = $null; if ($n -ge 1 -and $n -le $base.Count) { $old = $base[$n - 1]; $seen[$n] = 1 }
        $at = $(if ($old) { [double]$old.after.start } elseif ($null -ne $a.after_start) { [double]$a.after_start } else { 0.0 })
        if (-not $a.keep) { $h = New-HeldMoment $at $(if ($old) { [string]$old.kind } else { 'the AI' }) $(if ($old) { [string]$old.nominatedBy } else { 'the AI' }) $(if ([string]$a.why_held) { "The AI held it back: $([string]$a.why_held)" } else { 'The AI held it back and gave no reason.' }) $(if ($old) { [int]$old.song.id } else { $null }); $h.decidedBy = 'the AI'; $held += $h; continue }
        $sid = $(if ($old) { [int]$old.song.id } else { [int]$a.song }); $song = $songs | Where-Object { [int]$_.id -eq $sid } | Select-Object -First 1
        $noSong = { param($why) $h = New-HeldMoment $at 'the AI' 'the AI' $why $null; $h.decidedBy = 'measured'; $h }
        if (-not $song -or $null -eq $a.song_start -or $null -eq $a.song_end) { $held += (& $noSong 'The AI kept a moment with no song part in it. A clip must play what is being reacted to, so by rule it is held back.'); continue }
        $part = @($song.parts | ForEach-Object { $_ }) | Sort-Object { -([Math]::Min([double]$_.end, [double]$a.song_end) - [Math]::Max([double]$_.start, [double]$a.song_start)) } | Select-Object -First 1
        if (-not $part -or ([Math]::Min([double]$part.end, [double]$a.song_end) - [Math]::Max([double]$part.start, [double]$a.song_start)) -lt 1.0) { $held += (& $noSong "The AI kept a moment whose song part ($(Format-MomentClock ([double]$a.song_start)) to $(Format-MomentClock ([double]$a.song_end))) is not a stretch where the song plays. Held back by rule."); continue }
        $land = $(if ($old) { [double]$old.talkStart } else { [Math]::Max([double]$a.song_end, [Math]::Min([double]$part.end, [double]$(if ($null -ne $a.after_start) { $a.after_start } else { $part.end }))) })
        if (-not $old -and $null -ne $a.after_start -and [double]$a.after_start -ge [double]$part.end - 0.5) { $land = [double]$part.end }
        $talk = $talks | Where-Object { [double]$_.start -le $land + 2 -and [double]$_.end -gt $land } | Select-Object -First 1
        $to = $(if ($old) { [double]$old.talkEnd } elseif ($talk) { [double]$talk.end } else { [double]$part.end })
        $ask = [pscustomobject]@{ By = 'the AI'; SongStart = [double]$a.song_start; SongEnd = [double]$a.song_end; AfterStart = $(if ($null -ne $a.after_start) { [double]$a.after_start } else { $null }); AfterEnd = $(if ($null -ne $a.after_end) { [double]$a.after_end } else { $null }); Cuts = @($a.cuts | ForEach-Object { $_ } | Where-Object { $_ }) }
        $r = New-ReactionMoment -u $u -song $song -part $part -landAt $land -talkTo $to -kind $(if ($old) { [string]$old.kind } else { 'the AI' }) -nominatedBy $(if ($old) { [string]$old.nominatedBy } else { 'the AI, from the words of the whole recording (not from loudness)' }) -seconds $seconds -ask $ask
        if (-not $r.Moment) { $h = New-HeldMoment $at 'the AI' 'the AI' "The AI kept it, but the rules do not let it be a clip: $($r.Held)" $sid; $held += $h; continue }
        $m = $r.Moment; $m | Add-Member -NotePropertyName talkStart -NotePropertyValue $land -Force; $m | Add-Member -NotePropertyName talkEnd -NotePropertyValue $to -Force
        if (([string]$a.during).Trim()) { $m.reaction.what = ([string]$a.during).Trim(); $m.reaction.by = 'the AI' }
        if (([string]$a.stands_alone).Trim()) { $m.standsAlone = ([string]$a.stands_alone).Trim(); $m.standsAloneBy = 'the AI' }
        if (([string]$a.first_three_seconds).Trim()) { $m.firstThreeSeconds = [pscustomobject][ordered]@{ sees = ([string]$a.first_three_seconds).Trim(); hears = $m.firstThreeSeconds.hears; by = 'the AI (what is seen), measured (what is heard)' } }
        # the headline: three to six words, a whole thought, never a line of the song
        $hl = (([string]$a.headline) -replace '\s+', ' ').Trim()
        if ($hl) {
            $nw = @($hl -split ' ' | Where-Object { $_ }).Count; $lyr = @($song.lyricsSeen | ForEach-Object { $_ } | ForEach-Object { $_.lines } | ForEach-Object { [string]$_ })
            $bad = Get-HeadlineProblem $hl $lyr ([string]$song.title)
            if (-not $bad -and ($nw -lt 3 -or $nw -gt 6)) { $bad = "it is $nw words, and a headline is three to six" }
            if ($bad) { $m.notes = @($m.notes) + @("The AI's headline (`"$hl`") was not used: $bad."); $m.headline = ''; $m.headlineBy = $script:MomentNotWritten } else { $m.headline = $hl; $m.headlineBy = 'the AI' }
        }
        $m | Add-Member -NotePropertyName score -NotePropertyValue ([int]$a.score) -Force
        $moments += $m
    }
    # a candidate the judge said nothing about stays as the rules made it, and says so
    for ($i = 0; $i -lt $base.Count; $i++) { if (-not $seen[$i + 1]) { $base[$i].notes = @($base[$i].notes) + @('The AI gave no answer for this moment, so it stays as the rules made it.'); $moments += $base[$i] } }
    return [pscustomobject]@{ Moments = @($moments); Held = @($held); Notes = @($notes) }
}

# The Story list of one recording, beside its clips (moments.json): every moment that was made into a clip and every
# candidate that was held back with its reason. clips.json carries the same per clip; this file also has the held-back
# candidates that belong to no clip.
function Save-MomentsFile([string]$dir, [string]$recName, $made, $held, $notes, [string]$by) {
    $o = [pscustomobject][ordered]@{ version = $script:MomentVersion; recording = $recName; found = (Get-Date -Format 's'); decidedBy = $by
        about = 'The moments of this recording. A moment is the part of a song that causes a reaction, the reaction while it plays and what is said after. Times are seconds into the recording. Nobody has listened: this was worked out from word times, the song''s clock and sound levels.'
        made = @($made | Where-Object { $_ }); heldBack = @($held | Where-Object { $_ }); notes = @($notes | Where-Object { $_ }) }
    New-Item -ItemType Directory -Force $dir | Out-Null
    Save-TextSafe (Join-Path $dir 'moments.json') (ConvertTo-Json $o -Depth 8)
}
