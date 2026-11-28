# Round 3 (11-27), Worker S: how a clip is cut and checked, with his clip rulings built in (W-0467 to W-0485).
#   W-0467 a clip opens on the song (its hook line, else where a sung line begins), never on talk      W-0468 about 75 percent song, 25 percent his words
#   W-0469 no length target and no cap                                                                  W-0477 dead air is cut, a pause that makes a point stays whole
#   W-0481 nothing before the moment                                                                    W-0470 the hold line is reported (0, 1.5 and 3 s), not judged
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip, $root, $tmp, $ffT and $probeT.
# Not meant to be run by itself. Everything here is made up (understandings written by hand, tiny made-up clips in the temp folder): no AI, no speech, nothing real.
# ASCII-only source.
Write-Output 'Round 3, the cut: a clip opens on the song, is about 75 percent song, has no length of its own, keeps a pause that makes a point, and is checked for it (made-up understandings; the AI is off):'
. (Join-Path $root 'Reaction-Moments.ps1'); . (Join-Path $root 'Check-Clip.ps1'); if (-not (Get-Command Get-CheckShortName -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Stages.ps1') }
function New-R3Said([double]$at, [string[]]$parts) {
    $o = @(); foreach ($part in $parts) { $bits = $part -split '\|'; $gap = 0.05; if ($bits.Count -gt 1) { $gap = [double]$bits[1] }
        $ws = @($bits[0] -split ' ' | Where-Object { $_ }); for ($i = 0; $i -lt $ws.Count; $i++) { $o += [pscustomobject]@{ s = [Math]::Round($at, 2); e = [Math]::Round($at + 0.3, 2); w = $ws[$i]; song = 0 }; $at += 0.3 + $(if ($i -eq $ws.Count - 1) { $gap } else { 0.05 }) } }
    return $o }
function New-R3Words([double]$at, [string]$text, [double]$step = 0.35) { $o = @(); foreach ($x in ($text -split ' ')) { $o += [pscustomobject]@{ s = [Math]::Round($at, 2); e = [Math]::Round($at + $step - 0.05, 2); w = $x; song = 0 }; $at += $step }; return $o }
# One song from $ps to $pe of a 200-second recording, with talk before. $after: the words said after it stops. $seen: the lyric lines read off the screen.
function New-R3U($after, $seen = @(), [double]$ps = 30.0, [double]$pe = 100.0, [string]$track = 'mixed', $over = @()) {
    $song = [pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Some Artist'; album = ''; titleHow = 'read'; length = 200; parts = @([pscustomobject]@{ start = $ps; end = $pe; from = 0; to = ($pe - $ps); how = 'read' }); player = $null; lyrics = $null; lyricsSeen = @($seen) }
    $sung = @(New-R3Words 62.0 'la la love is here tonight') + @(New-R3Words 70.0 'forever in my heart again') + @(New-R3Words 80.0 'take me higher than before') + @(New-R3Words 94.0 'one more time for the road')
    $tr = [pscustomobject]@{ how = 'measured'; ear = 'made up'; track = $track; wordTimes = $true; words = @(@(New-R3Words 10.0 'hello there friends') + @($sung) + @($over) + @($after) | Sort-Object { $_.s }); phrases = @(); note = '' }
    $tr = Add-SongMarks $tr @($song)
    return [pscustomobject]@{ version = 1; songs = @($song); talk = @(Get-TalkSpans @($song) 200 $tr); people = [pscustomobject]@{ count = 2; seats = @() }; transcript = $tr }
}
function Get-R3Moment($u, [int]$seconds = 45) { return @((Get-ReactionMoments $u $null 200 $seconds).Moments)[0] }
$r3After = @(New-R3Words 100.4 'Wow that was amazing honestly.') + @(New-R3Words 102.3 'I did not expect that at all and the ending really got me.') + @(New-R3Words 140.0 'So what is next on the list.')
$r3Hook = @([pscustomobject]@{ at = 35.0; lines = @('take me higher than before') }, [pscustomobject]@{ at = 82.0; lines = @('take me higher than before') }, [pscustomobject]@{ at = 66.0; lines = @('forever in my heart again') })
$script:r3m = $null; $script:r3h = $null

# ---- W-0467: it opens on the song, never on talk ----
Check 'W-0467 a clip opens on the song: its first piece is the song and it starts before anybody talks; no piece is talk first' {
    $m = Get-R3Moment (New-R3U $r3After); $script:r3m = $m; $p = @($m.pieces)
    if ([string]$p[0].what -notmatch '^the song') { throw "the first piece is: $($p[0].what)" }; if ([double]$p[0].start -ge [double]$m.after.start) { throw 'the first piece does not start before the talk' }; Equal $p[0].start $m.songSpan.start
    if ($m.firstThreeSeconds.hears -notmatch '^the song \("Test Song" by Some Artist\) from the first frame') { throw $m.firstThreeSeconds.hears }
    if (@('hook line', 'sung line', 'song start', 'mid line') -notcontains [string]$m.songSpan.opens) { throw "it does not say how it opens: '$($m.songSpan.opens)'" } }
Check 'W-0467 it opens on the hook line when the screen showed that line in two places of the song and it is sung where the 75/25 aim puts the opening' {
    $m = Get-R3Moment (New-R3U $r3After $r3Hook); $script:r3h = $m
    Equal $m.songSpan.opens 'hook line'; Equal $m.songSpan.line 'take me higher than before'; Equal $m.songSpan.start 79.9; if ($m.songSpan.why -notmatch 'opened on its hook line "take me higher than before" \(shown on the screen in 2 places of the song\), where it is sung') { throw $m.songSpan.why }
    if ((Get-MomentOpensText $m) -notmatch 'hook line "take me higher than before"') { throw (Get-MomentOpensText $m) } }
Check 'W-0467 a line shown in only one place is not a hook, and a hook sung far from where the aim opens the clip is not used: it opens where a sung line begins, or at the start, and says which' {
    $one = @([pscustomobject]@{ at = 82.0; lines = @('take me higher than before') }); $m = Get-R3Moment (New-R3U $r3After $one); if ([string]$m.songSpan.opens -eq 'hook line') { throw 'one place on the screen was taken for a hook' }
    $far = @([pscustomobject]@{ at = 35.0; lines = @('la la love is here tonight') }, [pscustomobject]@{ at = 90.0; lines = @('la la love is here tonight') }); $m = Get-R3Moment (New-R3U $r3After $far); if ([string]$m.songSpan.opens -eq 'hook line') { throw 'a line sung at 62 s opened a clip whose opening belongs near 80 s' }
    if (@('sung line', 'song start', 'mid line') -notcontains [string]$m.songSpan.opens) { throw "opens: '$($m.songSpan.opens)'" }; if ([double]$m.songSpan.start -ge [double]$m.after.start) { throw 'it opens on talk' } }
Check 'W-0467 the song-first check says how the clip opens, and a clip that opens on talk before the song fails (the check enforces it)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')); foreach ($need in "the cut opens on the song's hook line", 'The clip opens on your words', 'Something comes before the moment') { if ($t -notmatch [regex]::Escape($need)) { throw "Check-Clip.ps1 no longer says: $need" } } }

# ---- W-0468: about 75 percent song, 25 percent his words ----
Check 'W-0468 the song part is about three times the talk kept: the clip is 75 percent song, 25 percent talk, to within a few points' {
    $m = $script:r3m; $talk = [double]$m.length - [double]$m.songSeconds; if ([Math]::Abs([double]$m.songShare - 0.75) -gt 0.04) { throw "the song is $($m.songShare) of the clip: $($m.songSeconds) s of $($m.length) s" }
    if ((Get-MomentShareText $m) -notmatch 'percent of it is the song and \d+ percent is your words \(the aim is 75 and 25; Check passes 60 to 85 percent song\)\.$') { throw (Get-MomentShareText $m) }
    if ($m.songSpan.why -notmatch 'about three times the .* s of talk kept') { throw $m.songSpan.why } }
Check 'W-0468 the band the check passes (60 to 85 percent song) is the rules'' own, and the old "song is the bigger part" rule is gone from the moment rules' {
    $r = $script:MomentRules; Equal $r.ShareLow 0.6; Equal $r.ShareHigh 0.85; Equal $r.SongShareAim 0.75; Equal $r.TalkShareAim 0.25
    $t = [IO.File]::ReadAllText((Join-Path $root 'Reaction-Moments.ps1')); if ($t -match 'shortened so the song is not the bigger part' -or $t -match 'shortened so it is never the whole song') { throw 'the old shortening is still there' } }
Check 'W-0468 the cap on his words (AfterMax, 20 s) is now a third of the song there is: a short song part keeps less of what is said, a long one keeps more, never under 5 s' {
    $longT = @(New-R3Said 100.4 @('I did not expect that kind of song this early|1.2', 'I guess he found this tone on the second album when he was touring a lot more|1.3', 'this whole verse sounds like the one from the old record that I love|1.4', 'it has very careful writing and it is sung so well the whole way through|1.2', 'and it means a lot to me so that one is very good.|3.0', 'What is next then.'))
    $long = Get-R3Moment (New-R3U $longT @() 30.0 100.0); $short = Get-R3Moment (New-R3U $longT @() 82.0 100.0)
    $tl = [double]$long.length - [double]$long.songSeconds; $ts = [double]$short.length - [double]$short.songSeconds
    if ($ts -ge $tl - 1.0) { throw "a short song part kept $ts s of talk, a long one $tl s: the cap does not follow the song" }; if ($ts -lt 5.0) { throw "the talk kept under the floor: $ts s" }
    if (@($short.cuts | Where-Object { $_.why -match 'left out to keep what is said after the song to about \d+ s \(a quarter of the clip\)' }).Count -lt 1) { throw 'no cut says the cap was a quarter of the clip' }
    $r = $script:MomentRules; foreach ($gone in 'AfterMax', 'SongMax', 'SongMaxAsked') { if ($r.PSObject.Properties[$gone]) { throw "$gone is still a rule" } } }
Check 'W-0468 a song part too short to reach the band is NOT made: it is held back with the reason in plain words (SABLE: never made "flagged")' {
    $b = Get-ReactionMoments (New-R3U $r3After @() 92.0 100.0) $null 200 45; Equal @($b.Moments).Count 0; $h = @($b.Held); Equal $h.Count 1
    if ($h[0].why -notmatch 'the song plays for \d+(\.\d)? s in the clear and what is said after it runs \d+(\.\d)? s: \d+ percent song, and Check passes 60 to 85 percent song' -or $h[0].why -notmatch 'held back and not made as a clip that cannot pass') { throw $h[0].why }
    $fake = [pscustomobject]@{ wordsKnown = $true; length = 20.0; songSeconds = 7.0; songShare = 0.35 }; if ((Get-MomentShareProblem $fake) -notmatch '^only the song''s own time counts as song: it would be 35 percent of the clip \(7 s of song, 13 s of talk\)') { throw (Get-MomentShareProblem $fake) }
    foreach ($ok in 0.6, 0.75, 0.85) { $fake.songShare = $ok; Equal (Get-MomentShareProblem $fake) '' }; $fake.songShare = 0.9; if (-not (Get-MomentShareProblem $fake)) { throw '90 percent was let through' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($t -notmatch 'Get-MomentShareProblem \$mo') { throw 'the finder does not hold back a moment outside the band' } }
# ---- round 3, after Worker U's re-make: openings on his word, the share, ends mid-sentence
Check 'W-0467 a word of his before the song part, or in its breath, moves the opening to after it (the moment and the song-first check agree on how long a word is)' {
    $w = @(New-R3Words 87.7 'it.')
    $m = Get-R3Moment (New-R3U $r3After @() 88.0 100.0 'mic' $w)
    if ([double]$m.songSpan.start -lt 88.24) { throw "it opens at $($m.songSpan.start), inside his word and its breath" }; if ([string]$m.songSpan.opens -eq '') { throw 'no opening is said' }; if (-not @($m.notes | Where-Object { $_ -match 'His own words sit at the start of that part' }).Count) { throw 'no note says why it opens later' }
    $lw = @(Get-MomentTalkWords (New-R3U $r3After @() 88.0 100.0 'mic' $w) ([double]$m.songSpan.start - 1) ([double]$m.songSpan.start + 1.5)); if (@($lw | Where-Object { $_.e -gt [double]$m.songSpan.start - 0.25 -and $_.s -lt [double]$m.songSpan.start + 1.5 }).Count) { throw 'a word of his is still in the opening' }
    $long = [pscustomobject]@{ s = 85.0; e = 99.0; w = 'crazy.'; song = 0 }; $m2 = Get-R3Moment (New-R3U $r3After @() 88.0 100.0 'mic' @($long)); if ([double]$m2.songSpan.start -gt 88.8) { throw "a word the ear ran on for 14 s kept the opening shut: it opens at $($m2.songSpan.start)" } }
Check 'W-0467 when his words run over the whole song part no clip opens on the song: the moment is held back with the reason, never made opening on talk' {
    $over = @(New-R3Words 87.0 ((1..30 | ForEach-Object { 'yes' }) -join ' ')); $b = Get-ReactionMoments (New-R3U $r3After @() 88.0 100.0 'mic' $over) $null 200 45
    Equal @($b.Moments).Count 0; if (-not @($b.Held | Where-Object { $_.why -match 'his own words run over .* so no clip can open on the song alone' }).Count) { throw (@($b.Held | ForEach-Object { $_.why }) -join ' | ') } }
Check 'W-0468 ONE song span: the check counts the song as the time the clock says it plays and none of his words are in it, which is the finder''s own number (his words over the song are talk)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')); if ($t -notmatch 'ONE song span \(round 3' -or $t -notmatch '\$wordsIn = ') { throw 'the check does not take his words out of the song' } }
Check 'W-0481 the end never runs into the next sentence: the quiet point is looked for up to the next word''s start, not 0.3 s past it' {
    $a = @(New-R3Words 100.4 'Wow that was truly amazing and honestly outstanding.' 0.7) + @(New-R3Words 106.4 'The ending was great.')
    $m = Get-R3Moment (New-R3U $a); $nx = [double]$m.nextWordAt; if ($nx -lt 106.3 -or $nx -gt 106.5) { throw "the next word is at $nx" }
    $n = 3000; $lv = New-Object double[] $n; for ($i = 0; $i -lt $n; $i++) { $lv[$i] = -60.0 }; foreach ($w in @($m.talkWords)) { for ($i = [int](($w.s - 90) / 0.01); $i -le [int](($w.e - 90) / 0.01); $i++) { $lv[$i] = -20.0 } }
    for ($i = [int](($nx - 90) / 0.01); $i -lt [int](($nx + 0.4 - 90) / 0.01); $i++) { $lv[$i] = -45.0 }; for ($i = [int](($nx + 0.15 - 90) / 0.01); $i -lt [int](($nx + 0.25 - 90) / 0.01); $i++) { $lv[$i] = -80.0 }
    [void](Set-MomentCutPoints $m $lv 90.0); $end = [double]@($m.pieces)[-1].end; if ($end -gt $nx + 0.001) { throw "the clip ends at $end, after the next sentence's first word began at $nx" } }
Check 'W-0467 the clip ends on a sentence end: a last thing said with no full stop ("Or they would I") is left off, and the clip says so' {
    $a = @(New-R3Words 100.4 'Oh no he is like that and I mean it.') + @(New-R3Words 104.3 'Or they would I')
    $m = Get-R3Moment (New-R3U $a); if ([string]$m.after.words -match 'they would') { throw $m.after.words }; if ([string]$m.after.words -notmatch 'mean it\.$') { throw $m.after.words }; if (-not $m.after.endsOnSentence) { throw 'not a sentence end' }
    if (-not @($m.notes | Where-Object { $_ -match 'does not end in a sentence end, so the clip ends on the sentence before it' }).Count) { throw 'no note says so' }
    $b = Get-ReactionMoments (New-R3U (@(New-R3Words 100.4 'Or they would I'))) $null 200 45; if (@($b.Moments).Count -gt 1) { throw 'made' } }

# ---- W-0469: no length target, no cap ----
Check 'W-0469 length follows the moment: a long thought gets a song of three times its length (past the old 30 s cap), and the length setting changes nothing' {
    $long = @(New-R3Words 100.4 ((1..40 | ForEach-Object { 'word' }) -join ' ' | ForEach-Object { $_ + ' end.' }))
    $a = Get-R3Moment (New-R3U $long) 12; $b = Get-R3Moment (New-R3U $long) 90
    if ([double]$a.songSeconds -le 30.0) { throw "the song is $($a.songSeconds) s: the old 30 s cap is still there" }; Equal $a.length $b.length; Equal $a.songSeconds $b.songSeconds; Equal @($a.pieces).Count @($b.pieces).Count
    if ([Math]::Abs([double]$a.songShare - 0.75) -gt 0.04) { throw "share $($a.songShare)" } }
Check 'W-0469 no cap or target is left in the moment rules or the finder: the old numbers are gone, and the ones that stay say what they are for (a search limit, a floor)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Reaction-Moments.ps1')); foreach ($gone in '\$rules\.AfterMax', '\$rules\.SongMax\b', 'SongMaxAsked', '0\.9 \* \$total') { if ($t -match $gone) { throw "still in Reaction-Moments.ps1: $gone" } }
    $f = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($f -notmatch 'A Reactions moment has NO set length \(W-0469\)') { throw 'the finder does not say its length is not a target for a moment' }
    $r = $script:MomentRules; if ($r.TalkMax -ne 45.0 -or $r.CloseMax -ne 15.0) { throw 'the search limits changed' } }
Check 'W-0469 the one place a set length is left: the words were not heard, so nothing says where a thought ends; it keeps the 75/25 aim and says so' {
    $u = New-R3U @(); $u.transcript.words = @(); $u.transcript.phrases = @(); $m = Get-R3Moment $u 12
    Equal $m.wordsKnown 'False'; Equal $m.songSeconds 9; Equal $m.length 12; Equal $m.songShare 0.75; if ($m.after.endsOn -notmatch 'a set length \(12 s\)') { throw $m.after.endsOn }; if (-not @($m.notes | Where-Object { $_ -match 'the one place a set length is still used' }).Count) { throw 'no note says so' } }

# ---- W-0477: dead air is cut, a pause that makes a point stays whole ----
$r3Mk = { param([string]$second) @(New-R3Words 100.4 'That was good.') + @(New-R3Words 103.0 $second) + @(New-R3Words 105.6 'The ending got me.') }      # a gap of 1.6 s before the second thought and before the last
Check 'W-0477 dead air is cut: a pause of 1.6 s with nothing after it that makes a point is cut, with its times, and the pause before the last sentence (the payoff) is kept whole' {
    $m = Get-R3Moment (New-R3U (& $r3Mk 'Really good honestly.')); $c = @($m.cuts); Equal $c.Count 1; Equal $c[0].kind 'pause'
    if ($c[0].start -lt 101.4 -or $c[0].start -gt 101.8 -or $c[0].end -lt 102.8 -or $c[0].end -gt 103.0) { throw "the cut runs $($c[0].start) to $($c[0].end)" }; if ($c[0].why -notmatch '^a pause of 1\.\d s with nothing said') { throw $c[0].why }
    $k = @($m.keptPauses); Equal $k.Count 1; if ($k[0].start -lt 104.0 -or $k[0].end -gt 105.7 -or [double]$k[0].seconds -lt 1.4) { throw "the kept pause runs $($k[0].start) to $($k[0].end)" }; if ($k[0].why -notmatch 'was KEPT whole, not cut as dead air: the last sentence of the clip \(the payoff line\) follows it') { throw $k[0].why }
    Equal @($m.pieces).Count 2; if (-not @($m.notes | Where-Object { $_ -match 'KEPT whole' }).Count) { throw 'the moment''s notes do not say a pause was kept' } }
Check 'W-0477 a pause followed within 1 s by a laugh ("haha") is kept whole, and so is one followed by a reaction word ("wow"): nothing is cut' {
    foreach ($case in @(@('Haha really good honestly.', 'a laugh \("Haha"\) follows within 1\.0 s'), @('Wow really good honestly.', 'a reaction word \("Wow"\) follows within 1\.0 s'))) {
        $m = Get-R3Moment (New-R3U (& $r3Mk $case[0])); Equal @($m.cuts).Count 0; Equal @($m.pieces).Count 1; $k = @($m.keptPauses | Where-Object { $_.start -lt 102.5 }); Equal $k.Count 1; if ($k[0].why -notmatch $case[1]) { throw $k[0].why }
        if ([double]$k[0].start -lt 101.3 -or [double]$k[0].end -gt 103.1) { throw "the kept pause runs $($k[0].start) to $($k[0].end)" } } }
Check 'W-0477 the pause after the song stops stays when it is followed by a reaction word, and is cut when it is followed by plain talk' {
    $keep = Get-R3Moment (New-R3U (@(New-R3Words 102.0 'Wow that was amazing honestly.') + @(New-R3Words 103.9 'I did not expect that at all.')))
    Equal @($keep.cuts).Count 0; Equal @($keep.pieces).Count 1; if (-not @($keep.keptPauses | Where-Object { $_.why -match 'after the song stops at 1:40 was KEPT whole' -and $_.why -match 'a reaction word' }).Count) { throw 'the pause after the song was not kept' }
    $cut = Get-R3Moment (New-R3U (@(New-R3Words 102.0 'That was amazing honestly.') + @(New-R3Words 103.7 'I did not expect that at all.')))
    $c = @($cut.cuts | Where-Object { $_.kind -eq 'pause' -or $_.why -match 'neither the song nor your words' }); Equal $c.Count 1; if ($c[0].start -lt 99.9 -or $c[0].end -gt 102.0) { throw "the cut runs $($c[0].start) to $($c[0].end)" }; Equal @($cut.keptPauses).Count 0 }
Check 'W-0477 the rule and its numbers are in the code: dead air 0.9 s or more, kept when a laugh, a reaction word or the payoff comes within 1.0 s' {
    $r = $script:MomentRules; Equal $r.PauseCut 0.9; Equal $r.PointWithin 1.0; foreach ($w in 'wow', 'oh', 'damn') { if ($script:MomentReactionWords -notcontains $w) { throw "$w is not a reaction word" } }
    foreach ($w in 'haha', 'ha', 'hahaha', 'lol', 'hehe') { if ($w -notmatch $script:MomentLaughRx) { throw "$w is not a laugh" } }; foreach ($w in 'have', 'hall', 'that') { if ($w -match $script:MomentLaughRx) { throw "$w was taken for a laugh" } } }

# ---- W-0481: nothing before the moment ----
Check 'W-0481 nothing comes before the moment: the found clip starts at most a second before the first piece (the clip maker opens on the piece itself), and no piece is a lead-in' {
    $m = $script:r3m; $en = Get-MomentEnvelope $m; $p0 = [double]@($m.pieces)[0].start; if ($p0 - [double]$en.start -gt 1.0 -or $p0 - [double]$en.start -lt 0) { throw "the found clip starts at $($en.start), the first piece at $p0" }
    foreach ($p in @($m.pieces)) { if ([string]$p.what -match 'lead|intro|announce') { throw "a piece is a lead-in: $($p.what)" } }
    $pc = @(Get-MomentPiecesInClip ([pscustomobject]@{ moment = (ConvertTo-MomentNote $m) }) ([double]$en.start) ([double]$en.length)); if ([double]$pc[0].A -gt 1.0) { throw "the clip maker is given a first piece $($pc[0].A) s into the found clip" } }

Check 'a hand with a phone, or a forearm, at a corner is not a face for the edge check (clip 03): under half the height of the largest face, or any but the largest on a one-person clip' {
    $face = [pscustomobject]@{ X = 120.0; Y = 300.0; W = 220.0; H = 260.0 }; $hand = [pscustomobject]@{ X = 0.0; Y = 880.0; W = 90.0; H = 100.0 }; $arm = [pscustomobject]@{ X = 400.0; Y = 700.0; W = 170.0; H = 200.0 }
    $k = @(Get-CheckRealFaces @($face, $hand) 1); Equal $k.Count 1; Equal $k[0].H 260
    $k = @(Get-CheckRealFaces @($hand, $face) 2); Equal $k.Count 1; Equal $k[0].H 260
    $k = @(Get-CheckRealFaces @($face, $arm) 1); Equal $k.Count 1; Equal $k[0].H 260; $k = @(Get-CheckRealFaces @($face, $arm) 2); Equal $k.Count 2
    $twin = [pscustomobject]@{ X = 600.0; Y = 1000.0; W = 210.0; H = 250.0 }; Equal @(Get-CheckRealFaces @($face, $twin) 2).Count 2; Equal @(Get-CheckRealFaces @($face) 1).Count 1; Equal @(Get-CheckRealFaces @() 1).Count 0
    $t = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')); if ($t -notmatch 'foreach \(\$f in @\(Get-CheckRealFaces \$lk\.Faces \$people\)\)') { throw 'the edge check does not use it' } }
# ---- the check: song-heard holds the 75/25 band; song-first says how it opens; the hold line is reported ----
if (-not $ffT -or -not (Test-Path $probeT)) { Skip 'checking made-up finished clips for the 75/25 band, how a clip opens, and the hold line: ffmpeg and ffprobe were not found on this PC' }
else {
    $r3c = Join-Path $tmp 'round3-check'; New-Item -ItemType Directory -Force $r3c | Out-Null
    function Invoke-R3Ff([string[]]$a) { $r = Invoke-ClipFfmpeg $ffT (@('-hide_banner', '-loglevel', 'error', '-y') + $a) 'Normal'; if ($r.ExitCode -ne 0) { throw "ffmpeg said: $(([string]$r.Error).Trim())" } }
    # 20 seconds: a "song" (steady tones) for the first 15, then talk-like bursts to 19.6, then silence. The recording clock says the song plays 100 to $songTo.
    $r3Sound = "aevalsrc='if(lt(t,15),0.2*sin(2*PI*220*t)+0.2*sin(2*PI*330*t)+0.1*sin(2*PI*110*t),if(lt(t,19.6),(random(0)*2-1)*0.3*if(lt(mod(t,0.6),0.35),1,0.02),0))':s=48000:d=20"
    $script:r3f = Join-Path (Join-Path $r3c 'Formatted') 'r3 highlight 01 at 0-01-40 fill 9x16.mp4'; New-Item -ItemType Directory -Force (Split-Path $script:r3f -Parent) | Out-Null
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'testsrc=s=270x480:r=30:d=20', '-f', 'lavfi', '-i', $r3Sound, '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $script:r3f)
    $r3Drawn = [pscustomobject]@{ captions = @(); captionsFrom = 'none'; headline = $null; bar = $null; ending = ''; faces = $false; people = 0 }
    function Set-R3Notes([double]$songTo, $moment = $null, [string]$track = 'mixed', $extra = @(), $lyrics = $null, $drawn = $null, $artNote = $null) {
        $song = [pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Some Artist'; album = ''; titleHow = 'read'; length = 200; parts = @([pscustomobject]@{ start = 100.0; end = $songTo; from = 0; to = ($songTo - 100.0); how = 'read' }); player = $null; lyrics = $null; lyricsSeen = @() }
        $words = @(New-R3Words 115.4 'Okay so here is the thing about that song') + @(New-R3Words 119.0 'outstanding.') + @($extra)
        $tr = Add-SongMarks ([pscustomobject]@{ how = 'measured'; ear = 'made up'; track = $track; wordTimes = $true; words = @($words | ForEach-Object { [pscustomobject]@{ s = $_.s; e = $_.e; w = $_.w; song = 0 } }); phrases = @(); note = '' }) @($song)
        $u = [pscustomobject]@{ version = 1; songs = @($song); talk = @(); people = [pscustomobject]@{ count = 0; seats = @() }; transcript = $tr }
        $meta = [pscustomobject]@{ clip = 'r3 highlight 01 at 0-01-40'; recStart = 100.0; recLength = 20.0; song = [pscustomobject]@{ id = 1 }; map_fill = [pscustomobject]@{ s0 = 0; e = 20; T0 = 0; cuts = @(); open = $null }; drawn_fill = $(if ($drawn) { $drawn } else { $r3Drawn }) }
        if ($lyrics) { $meta | Add-Member -NotePropertyName lyrics -NotePropertyValue $lyrics }
        if ($artNote) { $meta | Add-Member -NotePropertyName artCover_hook -NotePropertyValue $artNote }
        if ($moment) { $meta | Add-Member -NotePropertyName moment -NotePropertyValue $moment }
        [IO.File]::WriteAllText((Join-Path $r3c 'clips.json'), (ConvertTo-Json @($meta) -Depth 9)); [IO.File]::WriteAllText((Join-Path $r3c 'understanding.json'), ($u | ConvertTo-Json -Depth 9)) }
    function Get-R3Check($res, [string]$id) { $c = @($res.checks | Where-Object { $_.id -eq $id }); if ($c.Count -ne 1) { throw "the result has $($c.Count) checks called $id" }; return $c[0] }
    Check 'W-0468 a clip that is 75 percent song passes the song check, and one at the 60 and the 85 percent edges does too' {
        foreach ($to in 115.0, 112.0, 117.0) { Set-R3Notes $to; $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-heard'; if ($c.result -ne 'pass') { throw "song to $to ($([Math]::Round(($to - 100) / 20 * 100)) percent): $($c.result): $($c.value): $($c.said)" } }
        Set-R3Notes 115.0; $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-heard'; if ($c.said -notmatch '75 percent song, 25 percent your words band') { throw $c.said }; if ($c.value -notmatch '^15\.0 s of the song in a clip of 2\d\.\d s \(7\d ?%\)') { throw $c.value } }
    Check 'W-0468 a clip with too little song fails ("too much talk"), and one that is nearly all song fails ("too few of your words"); the old "bigger part" wording is gone' {
        Set-R3Notes 106.0; $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-heard'; Equal $c.result 'fail'; if ($c.said -notmatch '^Too little song and too much talk' -or $c.said -notmatch '60 to 85 percent song') { throw $c.said }; Equal (Get-CheckShortName $c) 'Too little song, too much talk'
        Set-R3Notes 119.0; $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-heard'; Equal $c.result 'fail'; if ($c.said -notmatch '^Too much song and too few of your words') { throw $c.said }; Equal (Get-CheckShortName $c) 'Too much song, too few of your words'
        if ($c.said -match 'bigger part') { throw 'the old wording is still there' }
        Equal (Get-CheckShortName ([pscustomobject]@{ id = 'song-heard'; said = 'The song is the bigger part of this clip. The talk should be most of it.'; name = '' })) 'Song is the bigger part' }
    Check 'W-0467 the song-first check says how the cut opens (the hook line, here), and W-0481 fails a clip that opens before the moment''s first piece' {
        $mo = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 100.0; end = 115.0; opens = 'hook line'; line = 'take me higher than before' }; pieces = @([pscustomobject]@{ start = 100.0; end = 120.0; what = 'the song, then your words' }) }
        Set-R3Notes 115.0 $mo; $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-first'; if ($c.value -notmatch "^the cut opens on the song's hook line ""take me higher than before""; the song plays for 3\.0 s of the first 3 s") { throw "$($c.result): $($c.value)" }; if ($c.result -eq 'fail' -and $c.said -match 'before the moment') { throw "a clip that opens on its first piece was failed for a lead-in: $($c.said)" }
        $mo.pieces[0].start = 102.5; Set-R3Notes 115.0 $mo; $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-first'; Equal $c.result 'fail'; if ($c.said -notmatch 'Something comes before the moment: the clip opens 2\.5 s ahead of the moment''s first piece') { throw $c.said }; if ($c.value -notmatch 'something comes 2\.5 s before the moment''s first piece') { throw $c.value } }
    Check 'ONE song span: his words over the song are talk, not song (clip 07 was 74 percent in the record and 100 in the check); and a word the ear ran on for 21 s does not make the clip open on talk (clip 04)' {
        Set-R3Notes 119.0 $null 'mic' @(New-R3Words 114.0 'Okay so here is the thing'); $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-heard'; if ($c.value -notmatch '^1[3-5]\.\d s of the song in a clip of 2\d\.\d s \([67]\d ?%\)') { throw "$($c.result): $($c.value)" }; Equal $c.result 'pass'
        Set-R3Notes 115.0 $null 'mic' @([pscustomobject]@{ s = 95.0; e = 116.0; w = 'crazy.'; song = 0 }); $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-first'; if ($c.said -match 'opens on your words') { throw "$($c.value): $($c.said)" } }
    Check 'ONE number for the song (06): the record''s song span is the song where the clip has a moment, even when the check''s own reading of the words took his words over the song for the song''s' {
        $mo = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 100.0; end = 115.0; opens = 'song start' }; pieces = @([pscustomobject]@{ start = 100.0; end = 119.8; what = 'the song, then your words' }); after = [pscustomobject]@{ endsOnSentence = $true; words = 'there''s no way, bro.'; endsOn = 'a full stop heard after "bro."' } }
        $ly = [pscustomobject]@{ words = @('okay', 'so', 'here', 'is', 'the', 'thing', 'about', 'that', 'song', 'outstanding', 'way', 'bro'); lines = @() }
        Set-R3Notes 119.9 $null 'mic' @() $ly; $c = Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'song-heard'; if ($c.result -ne 'fail' -or $c.said -notmatch '^Too much song') { throw "without a record the clock alone counts it all as song: $($c.result): $($c.value)" }
        Set-R3Notes 119.9 $mo 'mic' @() $ly; $r = Test-FinishedClip $script:r3f -NoSave; $c = Get-R3Check $r 'song-heard'; Equal $c.result 'pass'; if ($c.value -notmatch '^15\.0 s of the song in a clip of 2\d\.\d s \(7\d ?%\)') { throw $c.value }
        $e = Get-R3Check $r 'sentence-end'; Equal $e.result 'pass'; if ($e.value -notmatch '^by the record: the clip ends 0\.\d+ s from where the cut ends, on a full stop heard after "bro\."') { throw $e.value }
        $mo.pieces[0].end = 117.0; Set-R3Notes 119.9 $mo 'mic' @() $ly; Equal (Get-R3Check (Test-FinishedClip $script:r3f -NoSave) 'sentence-end').result 'fail' }
    if (-not (Get-ScreenReader)) { Skip 'the song card''s words are not a caption (clip 05): the text reader built into Windows is not available on this PC' }
    else {
        Check 'the song card''s artist line is the card, not a caption: text inside the card''s rectangle, while it shows, is not held against the clip as caption-sized words over the song (clip 05)' {
            $font = "fontfile='C\:/Windows/Fonts/arialbd.ttf'"; $keep = $script:r3f; $big = Join-Path (Join-Path $r3c 'Formatted') 'r3 highlight 01 at 0-01-40 fill 9x16.mp4'
            Invoke-R3Ff @('-f', 'lavfi', '-i', "color=c=0x303840:s=540x960:r=30:d=20,drawtext=$($font):text='MAGNUS FERRELL':x=40:y=380:fontsize=48:fontcolor=white:enable='between(t,0,3.2)'", '-f', 'lavfi', '-i', $r3Sound, '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $big)
            try {
                $dc0 = [pscustomobject]@{ captions = @([pscustomobject]@{ s = 16.0; e = 17.0; text = 'Okay so here' }); captionsFrom = 'your own words, from what was understood of the recording'; headline = $null; bar = $null; ending = ''; faces = $false; people = 0 }
                Set-R3Notes 115.0 $null 'mixed' @() $null $dc0; $r0 = Test-FinishedClip $big -NoSave; $c = Get-R3Check $r0 'captions-yours'; if ($c.result -ne 'fail' -or $c.said -notmatch 'Caption-sized words are on screen while only the song plays') { throw "without the card's rectangle the artist line is a caption: $($c.result): $($c.value) / $($c.said) / $($r0.holdLine.said)" }
                $dc = [pscustomobject]@{ captions = @([pscustomobject]@{ s = 16.0; e = 17.0; text = 'Okay so here' }); captionsFrom = 'your own words, from what was understood of the recording'; headline = $null; bar = $null; ending = ''; faces = $false; people = 0 }
                $note = [pscustomobject]@{ shown = $true; kind = 'song card'; mode = 'under'; from = 0.0; to = 3.0; widthPx = 480; heightPx = 140; x = 40; y = 340 }
                Set-R3Notes 115.0 $null 'mixed' @() $null $dc $note; $c = Get-R3Check (Test-FinishedClip $big -NoSave) 'captions-yours'; if ($c.result -eq 'fail') { throw "with the card's rectangle kept, the artist line is still held against the clip: $($c.said)" } }
            finally { Invoke-R3Ff @('-f', 'lavfi', '-i', 'testsrc=s=270x480:r=30:d=20', '-f', 'lavfi', '-i', $r3Sound, '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $big) } }
    }
    Check 'a song that the clock says plays but that cannot be heard in the recording''s own sound is NOT made into a clip (clip 02: "my desktop audio isn''t going to my stream labs"); one that is heard is' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); $m = [regex]::Match($t, 'function Test-MomentSongHeard\(\$mo\) \{.*?\r?\n\}\r?\n', 'Singleline'); if (-not $m.Success) { throw 'the finder has no such test' }; if ($t -notmatch '\$sh = Test-MomentSongHeard \$mo; if \(\$sh -eq \$false\) \{ \$heldList \+=') { throw 'the finder does not hold a moment back for it' }
        Invoke-Expression $m.Value; $ffmpeg = $ffT
        foreach ($case in @(@('loud', 0.2, $true), @('quiet', 0.0006, $false))) {
            $f = Join-Path $r3c ("heard-$($case[0]).mp4"); Invoke-R3Ff @('-f', 'lavfi', '-i', 'color=c=black:s=64x64:r=10:d=20', '-f', 'lavfi', '-i', "aevalsrc='$($case[1])*sin(2*PI*220*t)+$($case[1])*sin(2*PI*330*t)':s=48000:d=20", '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-ac', '2', $f)
            $script:SongHeardSaid = ''; $rec = Get-Item $f; $mo = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 0.0; end = 20.0 } }; $r = Test-MomentSongHeard $mo
            if ($r -ne $case[2]) { throw "$($case[0]): got '$r'" }; if (-not $case[2] -and $script:SongHeardSaid -notmatch 'cannot be heard as music in the recording''s own sound there \(0 of the \d+ seconds looked at\)') { throw $script:SongHeardSaid } }
        $mo = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 0.0; end = 4.0 } }; if ($null -ne (Test-MomentSongHeard $mo)) { throw 'a stretch too short to tell was judged' } }
    Check 'W-0470 the hold line is reported beside the checks, not as one: what is on screen at 0, 1.5 and 3 s (words, faces, the card), and it can never fail a clip' {
        Set-R3Notes 115.0; $r = Test-FinishedClip $script:r3f -NoSave; if (-not $r.PSObject.Properties['holdLine'] -or -not $r.holdLine) { throw 'no hold line in the result' }; $h = $r.holdLine; Equal @($h.at).Count 3; Equal (($h.at | ForEach-Object { $_.at }) -join ' ') '0 1.5 3'
        foreach ($a in @($h.at)) { foreach ($k in 'words', 'read', 'faces', 'card') { if (-not $a.PSObject.Properties[$k]) { throw "at $($a.at) s there is no $k" } } }
        if ($h.info -notmatch 'Never a pass or a fail' -or $h.aim -notmatch '58 percent still watching at 3 s and 50 percent at 5 s' -or $h.said -notmatch '^at 0\.0 s: ') { throw ($h | ConvertTo-Json -Depth 5 -Compress) }
        if (@($r.checks | Where-Object { $_.id -match 'hold' }).Count) { throw 'the hold line was written as a check' }; if (@($r.reasons | Where-Object { $_ -match 'hold' }).Count) { throw 'the hold line is a reason a clip needs a look' } }
}
