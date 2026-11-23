# Who is speaking when, and the picture that follows the faces and the speaker (Understand-Recording.ps1,
# helpers\speakers.py, Reaction-Layers.ps1, Reaction-Picture.ps1, Caption-Styles.ps1). Run by Tests\Run-Tests.ps1,
# which dot-sources this file: it uses that file's Check, Equal, Skip, $root and $tmp. Not meant to be run by itself.
# Everything here is made up. Nothing listens to anybody, no model is used, nothing leaves the PC. ASCII-only source.
if (-not (Get-Command New-AssFile -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Caption-Styles.ps1') }
if (-not (Get-Command Get-FollowPlan -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Reaction-Picture.ps1') }

Write-Output 'Who is speaking when (made-up words; no voice is listened to):'
function New-SpkWords([double]$at, [string]$text, [int]$song = 0) {
    $o = @(); foreach ($x in @($text -split ' ' | Where-Object { $_ })) { $o += [pscustomobject]@{ s = [Math]::Round($at, 2); e = [Math]::Round($at + 0.3, 2); w = $x; song = $song }; $at += 0.35 }
    return $o
}
function New-SpkTranscript {
    $w = @(New-SpkWords 1.0 'one two three four.') + @(New-SpkWords 4.0 'five six seven eight.') + @(New-SpkWords 8.0 'nine ten eleven twelve.') + @(New-SpkWords 12.0 'la la la la.' 1) + @(New-SpkWords 16.0 'yes no.')
    $ph = @(); foreach ($a in 1.0, 4.0, 8.0, 12.0, 16.0) { $mine = @($w | Where-Object { $_.s -ge $a -and $_.s -lt $a + 2.5 }); $ph += [pscustomobject]@{ start = $mine[0].s; end = $mine[-1].e; text = (($mine | ForEach-Object { $_.w }) -join ' '); song = $mine[0].song; trusted = (-not $mine[0].song); lyricOnScreen = $false } }
    return [pscustomobject]@{ ear = 'test ear'; track = 'mixed'; wordTimes = $true; words = $w; phrases = $ph }
}
# for each of the 18 words: person, how, how sure
$spkMarks = @(, @(1, 'voice', 0.8)) * 4 + @(, @(2, 'voice and mouth', 0.9)) * 4 + @(@(1, 'voice', 0.7), @(2, 'voice', 0.7), @(1, 'voice', 0.7), @(2, 'voice', 0.7)) + @(, @(0, '', 0)) * 4 + @(@(1, 'voice', 0.6), @(0, '', 0))
Check 'every word says who said it, how that is known and how sure; a word that could not be told says 0' {
    $tr = New-SpkTranscript; $n = Set-TranscriptSpeakers $tr $spkMarks
    Equal "$($tr.words[0].p) $($tr.words[0].ph) $($tr.words[0].pc)" '1 voice 0.8'; Equal "$($tr.words[5].p) $($tr.words[5].ph)" '2 voice and mouth'; Equal "$($tr.words[13].p)|$($tr.words[13].ph)|$($tr.words[13].pc)" '0||0' }
Check 'a line is given to a person only when it is plainly theirs: one voice through it, and at least half of it told' {
    $tr = New-SpkTranscript; [void](Set-TranscriptSpeakers $tr $spkMarks); $p = $tr.phrases
    Equal "$($p[0].speaker) $($p[0].speakerHow) $($p[0].speakerSure)" '1 voice 0.8'; Equal "$($p[1].speaker) $($p[1].speakerHow)" '2 voice and mouth'
    Equal "$($p[2].speaker) $($p[2].speakerHow)" '0 not told'      # two people in one line: nobody is named
    Equal "$($p[3].speaker) $($p[3].speakerHow)" '0 not told'      # under the song: not told
    Equal "$($p[4].speaker)" '1' }                                 # one of its two words told, and that one is person 1
Check 'the lines are counted told and not told; the song''s own lines are not counted on a mixed track' {
    $tr = New-SpkTranscript; $n = Set-TranscriptSpeakers $tr $spkMarks; Equal "$($n.Lines) $($n.Told) $($n.Voice) $($n.Mouth)" '4 3 3 0' }
Check 'with nothing told, every word and line says not told (nobody is guessed)' {
    $tr = New-SpkTranscript; $n = Set-TranscriptSpeakers $tr @(); Equal $n.Told 0; Equal @($tr.words | Where-Object { $_.p -ne 0 }).Count 0; Equal @($tr.phrases | Where-Object { $_.speakerHow -ne 'not told' }).Count 0 }
Check 'timed phrases with no single words are marked phrase by phrase' {
    $tr = New-SpkTranscript; $tr.words = @(); $n = Set-TranscriptSpeakers $tr @(@(2, 'mouth', 0.6), @(0, '', 0), @(1, 'voice', 0.8), @(0, '', 0), @(0, '', 0))
    Equal "$($tr.phrases[0].speaker) $($tr.phrases[0].speakerHow)" '2 mouth'; Equal "$($tr.phrases[1].speaker) $($tr.phrases[1].speakerHow)" '0 not told'; Equal "$($n.Told) $($n.Mouth) $($n.Voice)" '2 1 1' }
$spkFacts = [pscustomobject]@{ name = 'x.mkv'; seconds = 60; width = 1920; height = 1080; soundTracks = 1 }
$spkTwo = [pscustomobject]@{ count = 2; seats = @([pscustomobject]@{ x = 0.1; y = 0.3; w = 0.1; h = 0.2; seenIn = 1 }, [pscustomobject]@{ x = 0.6; y = 0.3; w = 0.1; h = 0.2; seenIn = 0.9 }) }
Check 'it fails closed, with the reason in plain words: one person, three people, switched off, no words heard' {
    $set = [pscustomobject]@{ understandSpeakers = 'auto'; voiceModel = '' }; $tr = New-SpkTranscript
    $one = [pscustomobject]@{ count = 1; seats = @($spkTwo.seats[0]) }; $r = Get-RecordingSpeakers 'x.mkv' $spkFacts $one @() @() @() $tr $set; Equal $r.told 'False'; if ($r.why -notmatch 'One person is on camera') { throw $r.why }
    $three = [pscustomobject]@{ count = 3; seats = @($spkTwo.seats[0], $spkTwo.seats[1], $spkTwo.seats[1]) }; $r = Get-RecordingSpeakers 'x.mkv' $spkFacts $three @() @() @() $tr $set; Equal $r.told 'False'; if ($r.why -notmatch 'two people on camera, and 3 were found') { throw $r.why }
    $off = [pscustomobject]@{ understandSpeakers = 'off'; voiceModel = '' }; $r = Get-RecordingSpeakers 'x.mkv' $spkFacts $spkTwo @() @() @() $tr $off; Equal $r.told 'False'; if ($r.why -notmatch 'switched off') { throw $r.why }
    $none = [pscustomobject]@{ track = 'mixed'; words = @(); phrases = @() }; $r = Get-RecordingSpeakers 'x.mkv' $spkFacts $spkTwo @() @() @() $none $set; Equal $r.told 'False'; if ($r.why -notmatch 'were not heard') { throw $r.why }
    foreach ($x in $r, (Get-RecordingSpeakers 'x.mkv' $spkFacts $three @() @() @() $tr $set)) { Equal $x.v $script:SpeakersVersion; if ($x.why -notmatch 'Nobody is named') { throw $x.why } } }
Check 'somebody who only passed through is not a seat; the seats are in the recording''s own pixels, left to right' {
    $p = [pscustomobject]@{ count = 2; seats = @($spkTwo.seats[1], [pscustomobject]@{ x = 0.4; y = 0.3; w = 0.1; h = 0.2; seenIn = 0.1 }, $spkTwo.seats[0]) }
    $s = @(Get-SeatsInPixels $p 1920 1080); Equal $s.Count 2; Equal "$($s[0].x) $($s[0].y) $($s[0].w) $($s[0].h)" '192 324 192 216'; Equal $s[1].x 1152 }
Check 'a voice model path that is wrong or cannot be a path is the same as none, and nothing is fetched' {
    $sf = Join-Path $tmp 'spk-set.json'; $old = $script:SettingsFile; $script:SettingsFile = $sf
    try { foreach ($bad in 'C:\\nowhere\\none.onnx', 'D:\\a\u000bb\nc.onnx') { [IO.File]::WriteAllText($sf, "{`"voiceModel`": `"$bad`"}"); $m = Get-VoiceModelPath; if ($m -and $m -match 'nowhere|a.b') { throw "it gave $m" } }
          $real = Join-Path $tmp 'spk-model.onnx'; [IO.File]::WriteAllText($real, 'x'); [IO.File]::WriteAllText($sf, (ConvertTo-Json @{ voiceModel = $real })); Equal (Get-VoiceModelPath) $real
          $src = [IO.File]::ReadAllText((Join-Path $root 'helpers\speakers.py')); foreach ($w in 'urllib', 'requests', 'http://', 'https://', 'hf_hub', 'pip install') { if ($src -match [regex]::Escape($w)) { throw "helpers\speakers.py mentions $w" } } }
    finally { $script:SettingsFile = $old } }
Check 'an understanding made before who speaks was worked out has it added (and one that has it is left alone)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Understand-Recording.ps1')); if ($t -notmatch 'Add-MissingSpeakers \$Recording \$old \$file') { throw 'an older understanding is not brought up to date' }
    $u = [pscustomobject]@{ transcript = (New-SpkTranscript); speakers = [pscustomobject]@{ v = $script:SpeakersVersion; told = $false; why = 'x' } }; Equal (Add-MissingSpeakers 'x.mkv' $u (Join-Path $tmp 'never-written.json')) 'False'; if (Test-Path (Join-Path $tmp 'never-written.json')) { throw 'it wrote the file' } }
# the helper's own checks of the rules, on made-up voices and mouths (no model, no recording)
$spkPy = $false; try { $spkPy = [bool]((Get-UnderstandPython) -and (Get-SpeakerSupport).python) } catch { $spkPy = $false }
if (-not $spkPy) { Skip 'the rules for telling who speaks were not run on made-up voices: Python with numpy is not on this PC (helpers\speakers.py needs it)' }
else {
    $self = Invoke-UnderstandHelper @('selftest') 180 $script:SpeakerHelper
    Check 'the helper''s own checks ran' { if ($self.PSObject.Properties['error'] -and $self.error) { throw [string]$self.error }; if (@($self.checks.PSObject.Properties).Count -lt 12) { throw 'too few checks came back' } }
    foreach ($pr in @($self.checks.PSObject.Properties)) { $script:spkOk = [bool]$pr.Value; Check "who speaks: $([string]$pr.Name)" { if (-not $script:spkOk) { throw 'the helper says this does not hold' } } }
    Check 'what this PC has for telling who speaks is said in plain words' { $s = Get-SpeakerSupport; if (-not [string]$s.said) { throw 'nothing said' }; if ($s.said -notmatch 'Who is speaking') { throw $s.said } }
}

Write-Output 'Captions that say who speaks:'
$uSpk = [pscustomobject]@{ transcript = (New-SpkTranscript) }; [void](Set-TranscriptSpeakers $uSpk.transcript $spkMarks)
Check 'the creator''s own words carry who said them into the caption lines' {
    $w = @(Get-CreatorWords $uSpk 0 20); Equal $w.Count 14; Equal "$($w[0].p) $($w[0].ph)" '1 voice'; Equal "$($w[4].p)" '2'
    $c = @(ConvertTo-CaptionCues $w 0 20 30); Equal "$($c[0].Text)|$($c[0].Speaker)|$($c[0].SpeakerHow)" 'one two three four.|1|voice'; Equal "$($c[1].Speaker)|$($c[1].SpeakerHow)" '2|voice and mouth' }
Check 'a caption line is never shared by two people: it breaks where the speaker changes' {
    $c = @(ConvertTo-CaptionCues @(Get-CreatorWords $uSpk 7 12) 0 20 40); Equal $c.Count 4; Equal (($c | ForEach-Object { "$($_.Text)=$($_.Speaker)" }) -join ' ') 'nine=1 ten=2 eleven=1 twelve.=2' }
Check 'a line with too little of it told, or with words of nobody''s, is not told' {
    $w = @(New-SpkWords 1.0 'a b c d'); foreach ($x in $w) { $x | Add-Member -NotePropertyName how -NotePropertyValue 'measured'; $x | Add-Member -NotePropertyName p -NotePropertyValue 0; $x | Add-Member -NotePropertyName ph -NotePropertyValue ''; $x | Add-Member -NotePropertyName pc -NotePropertyValue 0 }
    $w[0].p = 2; $w[0].ph = 'voice'; $c = @(ConvertTo-CaptionCues $w 0 20 30); Equal "$($c.Count) $($c[0].Speaker) $($c[0].SpeakerHow)" '1 0 not told'
    $w[1].p = 2; $w[1].ph = 'mouth'; $c = @(ConvertTo-CaptionCues $w 0 20 30); Equal "$($c[0].Speaker) $($c[0].SpeakerHow)" '2 voice' }
Check 'each person gets a colour from the brand: the accent, and its companion; both light enough for a dark edge' {
    $c = @(Get-SpeakerColours $null); Equal $c[0] '#FFE600'; if ($c[1] -eq $c[0] -or $c[1] -notmatch '^#[0-9A-F]{6}$') { throw "the second is $($c[1])" }
    $d = @(Get-SpeakerColours ([pscustomobject]@{ accent = '#102040' })); foreach ($x in $c + $d) { if ((Get-ColourLum $x) -lt 0.18) { throw "$x is too dark to read" } }
    $v = @(Get-SpeakerColours ([pscustomobject]@{ accent = '#7C3AED' })); if ($v[0] -eq $v[1]) { throw 'the two are the same' } }
Check 'only a line whose speaker is known is coloured, and a line that is not told can then not be taken for anybody''s; "captionSpeakerColours": "off" leaves every line alone' {
    $mk = { @([pscustomobject]@{ Start = 0; End = 1; Text = 'a b'; Speaker = 1 }, [pscustomobject]@{ Start = 1; End = 2; Text = 'c d'; Speaker = 2 }, [pscustomobject]@{ Start = 2; End = 3; Text = 'e f'; Speaker = 0 }, [pscustomobject]@{ Start = 3; End = 4; Text = 'g' }) }
    $sf = Join-Path $tmp 'spk-col.json'; $old = $script:SettingsFile; $script:SettingsFile = $sf
    try { [IO.File]::WriteAllText($sf, '{}'); $c = & $mk; Equal (Set-CueSpeakerColours $c $null) 2; Equal $c[0].Lit '&H0000E6FF&'; Equal $c[0].Tint '&H0000E6FF&'; if ($c[1].Lit -eq $c[0].Lit) { throw 'both people have one colour' }; if ($c[2].PSObject.Properties['Tint'] -or $c[3].PSObject.Properties['Tint']) { throw 'a line nobody was named for was coloured' }; Equal "$($c[2].Lit) $($c[3].Lit)" '&H00FFFFFF& &H00FFFFFF&'
          $nobody = @([pscustomobject]@{ Start = 0; End = 1; Text = 'a b'; Speaker = 0 }); Equal (Set-CueSpeakerColours $nobody $null) 0; if ($nobody[0].PSObject.Properties['Lit']) { throw 'with nobody known in the clip a line was changed' }
          [IO.File]::WriteAllText($sf, '{"captionSpeakerColours": "off"}'); $c = & $mk; Equal (Set-CueSpeakerColours $c $null) 0; if ($c[0].PSObject.Properties['Lit']) { throw 'coloured although switched off' } }
    finally { $script:SettingsFile = $old } }
Check 'the subtitle file lights the word being said in the speaker''s colour, and writes every other line as it always was' {
    $f = Join-Path $tmp 'spk.ass'; $cues = @([pscustomobject]@{ Start = 0; End = 1; Text = 'hello there'; Tint = '&H00FF9A1F&'; Lit = '&H00FF9A1F&' }, [pscustomobject]@{ Start = 1; End = 2; Text = 'plain words' })
    New-AssFile -OutPath $f -Cues $cues -Style 'word' -W 1080 -H 1920; $t = [IO.File]::ReadAllText($f)
    if ($t -notmatch [regex]::Escape(',,{\c&H00FF9A1F&}hello{\c&H00FFFFFF&} there')) { throw 'the word being said is not in the speaker''s colour' }
    if ($t -notmatch [regex]::Escape(',,{\c&H0000E6FF&}plain{\c&H00FFFFFF&} words')) { throw 'the plain line changed' }
    New-AssFile -OutPath $f -Cues $cues -Style 'classic' -W 1080 -H 1920; $t = [IO.File]::ReadAllText($f); if ($t -notmatch [regex]::Escape(',,{\c&H00FF9A1F&}hello there') -or $t -notmatch ',,plain words') { throw 'the classic look is wrong' } }

Write-Output 'The picture follows the faces and the speaker (made-up faces; no picture is drawn):'
Check 'who the picture leans to: a word or two does not move it, and nothing changes twice within the hold' {
    $s = @(Get-SpeakerStates @([pscustomobject]@{ A = 5.0; B = 5.6; Seat = 1 }) 30); Equal $s.Count 0
    $t = @([pscustomobject]@{ A = 2.0; B = 6.0; Seat = 0 }, [pscustomobject]@{ A = 6.2; B = 7.0; Seat = 1 }, [pscustomobject]@{ A = 7.2; B = 12.0; Seat = 0 }, [pscustomobject]@{ A = 12.5; B = 14.0; Seat = 1 }, [pscustomobject]@{ A = 20.0; B = 24.0; Seat = 1 })
    $s = @(Get-SpeakerStates $t 30); Equal (($s | ForEach-Object { "$($_.Who):$($_.A)-$($_.B)" }) -join ' ') '0:0-12.5 1:12.5-15 1:19.8-24.5'
    $marks = @(); foreach ($x in $s) { $marks += $x.A; $marks += $x.B }; $marks = @($marks | Where-Object { $_ -gt 0 -and $_ -lt 30 } | Sort-Object -Unique)
    for ($i = 1; $i -lt $marks.Count; $i++) { if ($marks[$i] - $marks[$i - 1] -lt $script:PicHold - 0.001) { throw "two changes $($marks[$i] - $marks[$i - 1]) s apart" } }
    foreach ($x in $s) { if ($x.B - $x.A -lt $script:PicHold - 0.001) { throw "a stretch of $($x.B - $x.A) s" } } }
Check 'one person''s turns close together are one stretch, and a stretch near the end runs to the end' {
    $s = @(Get-SpeakerStates @([pscustomobject]@{ A = 3.0; B = 5.0; Seat = 1 }, [pscustomobject]@{ A = 6.0; B = 9.0; Seat = 1 }, [pscustomobject]@{ A = 26.0; B = 28.5; Seat = 0 }) 30); Equal (($s | ForEach-Object { "$($_.Who):$($_.A)-$($_.B)" }) -join ' ') '1:2.8-9.5 0:25.8-30' }
Check 'a value eases from one level to the next: it rests, it never jumps, and ffmpeg gets the same curve' {
    $e = Get-EasedSteps @([pscustomobject]@{ A = 4.0; B = 9.0; V = 1.25 }, [pscustomobject]@{ A = 9.0; B = 14.0; V = 1.0 }) 1.1 20
    Equal (Get-EasedAt $e 0) 1.1; Equal (Get-EasedAt $e 4.0) 1.1; Equal ([Math]::Round((Get-EasedAt $e 4.3), 4)) 1.175; Equal (Get-EasedAt $e 6) 1.25; Equal ([Math]::Round((Get-EasedAt $e 12), 4)) 1; Equal ([Math]::Round((Get-EasedAt $e 19), 4)) 1.1
    $prev = Get-EasedAt $e 0; for ($t = 0.0; $t -le 20; $t += 1 / 30.0) { $v = Get-EasedAt $e $t; if ([Math]::Abs($v - $prev) -gt 0.03) { throw "a jump of $($v - $prev) at $t" }; $prev = $v }
    $x = Get-EasedExpression $e; if ($x -notmatch '^1\.1\+0\.15\*\(0\.5-0\.5\*cos\(PI\*clip\(\(TT-4\)/0\.6\\,0\\,1\)\)\)-0\.25\*') { throw $x }
    $o = Get-EasedSteps @([pscustomobject]@{ A = 0.0; B = 5.0; V = 2.0 }) 1.0 20; Equal (Get-EasedAt $o 0) 2; Equal (Get-EasedAt $o 10) 1 }
Check 'a path is kept as a few straight pieces that stay within the tolerance' {
    $v = New-Object double[] 101; for ($i = 0; $i -le 100; $i++) { $v[$i] = 500 + $(if ($i -lt 40) { 0 } elseif ($i -lt 60) { ($i - 40) * 5 } else { 100 }) + 0.4 * [Math]::Sin($i) }
    $k = @(Get-KeyPoints $v 0.1 2.0); if ($k.Count -lt 4 -or $k.Count -gt 6) { throw "$($k.Count) points" }; Equal $k[0][0] 0; Equal ([Math]::Round($k[-1][0], 1)) 10
    $x = Get-KeyExpression $k; if ($x -notmatch 'clip\(\(TT-') { throw $x }
    Equal @(Get-KeyPoints ([double[]]@(7, 7, 7, 7)) 0.1 2.0).Count 2; Equal (Get-KeyExpression @(, @(0.0, 7.0))) '7' }
# two people in a camera picture 1920 by 1080 (the left of a 3840 recording), as the face finder gives them
$seatsF = @([pscustomobject]@{ X = 306.0; Y = 359.0; W = 263.0; H = 330.0; Cx = 437.5; Cy = 524.0 }, [pscustomobject]@{ X = 1427.0; Y = 370.0; W = 270.0; H = 337.0; Cx = 1562.0; Cy = 538.5 })
$regF = [pscustomobject]@{ X = 0; Y = 0; W = 1920; H = 1080 }
function New-SpkLayout { return (Get-FaceLayout 1080 1920 3840 1080 $seatsF $regF) }
# a track every fifth of a second for 40 s: still, except that $lean moves the face (seconds 10 to 14, there and back)
function New-SpkTrack([double]$ex, [double]$ey, [double]$fh, [double]$leanX = 0, [double]$leanY = 0) {
    $n = 201; $t = New-Object double[] $n; $x = New-Object double[] $n; $y = New-Object double[] $n; $h = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $t[$i] = $i * 0.2; $u = 0.0; if ($t[$i] -gt 10 -and $t[$i] -lt 14) { $u = 0.5 - 0.5 * [Math]::Cos([Math]::PI * ($t[$i] - 10) / 2) }; $x[$i] = $ex + $leanX * $u; $y[$i] = $ey + $leanY * $u; $h[$i] = $fh }
    return [pscustomobject]@{ T = $t; Ex = $x; Ey = $y; Fh = $h; Seen = 1.0 }
}
$trkStill = @((New-SpkTrack 438 480 350), (New-SpkTrack 1562 500 350))
$trkLean = @((New-SpkTrack 438 480 350 160 60), (New-SpkTrack 1562 500 350 -120 90))
$statesF = @(Get-SpeakerStates @([pscustomobject]@{ A = 4.0; B = 12.0; Seat = 0 }, [pscustomobject]@{ A = 12.2; B = 22.0; Seat = 1 }, [pscustomobject]@{ A = 30.0; B = 36.0; Seat = 0 }) 40)
$planF = Get-FollowPlan (New-SpkLayout) $trkLean $statesF 40 $regF 1080 1920 $false
Check 'the plan is made, and no close-up is ever blown up past 1.25 times' { Equal $planF.Ok 'True'; if ($planF.MaxScale -gt 1.2501) { throw "blown up $($planF.MaxScale)" }; foreach ($r in $planF.Samples) { if ($r.S0 -gt 1.2501 -or $r.S1 -gt 1.2501) { throw "at $($r.T): $($r.S0), $($r.S1)" } } }
Check 'the eyes sit about a third down each panel while the picture is even' { foreach ($e in $planF.EyeShare) { if ($e -lt 0.28 -or $e -gt 0.40) { throw "the eyes are $e down the panel" } } }
Check 'the whole chin is inside the top panel, and the lower chin is never under 320 px from the bottom, lean or no lean' {
    if ($planF.MinChinClear -lt 319.5) { throw "the lower chin comes within $($planF.MinChinClear) px of the bottom" }
    foreach ($r in $planF.Samples) { if ($r.Chin0 -gt $r.Vis0 - 40) { throw "at $($r.T) the top chin is at $($r.Chin0) of $($r.Vis0)" }; if (1920 - $r.Chin1 -lt 319.5) { throw "at $($r.T) the lower chin is $(1920 - $r.Chin1) from the bottom" }; if ($r.Eye0 -lt 0 -or $r.Eye1 -lt $r.Top1) { throw "at $($r.T) the eyes are out of the panel" } } }
Check 'a close-up never leaves the camera picture, and never crosses to the other person''s side' {
    $mid = $planF.Sides[0][1]; Equal $planF.Sides[1][0] $mid; if ($mid -lt 700 -or $mid -gt 1300) { throw "the line between the two is at $mid" }      # the faces are at 438 and 1562 across, and lean toward each other
    foreach ($r in $planF.Samples) {
        if ($r.X0 -lt -0.01 -or $r.Y0 -lt -0.01 -or $r.X1 -lt -0.01 -or $r.Y1 -lt -0.01) { throw "at $($r.T) a close-up starts outside the camera" }
        if ($r.X0 + $r.W0 -gt $mid + 0.01) { throw "at $($r.T) the top close-up reaches $($r.X0 + $r.W0), past the line between the two ($mid)" }; if ($r.X1 -lt $mid - 0.01) { throw "at $($r.T) the lower close-up starts at $($r.X1), past the line between the two ($mid)" }
        if ($r.X1 + $r.W1 -gt 1920.01 -or $r.Y0 + $r.H0 -gt 1080.01 -or $r.Y1 + $r.H1 -gt 1080.01) { throw "at $($r.T) a close-up runs past the camera" } }
    foreach ($p in $planF.Panels) { if ($p.RX -lt 0 -or $p.RY -lt 0 -or $p.RX + $p.RW -gt 1920 -or $p.RY + $p.RH -gt 1080) { throw 'a piece is cut from outside the camera' }; if ($p.RX % 2 -or $p.RW % 2 -or $p.RY % 2 -or $p.RH % 2) { throw 'odd sizes' } }
    if ($planF.Apart -notmatch 'own side') { throw $planF.Apart } }
Check 'a lean stays in frame: the close-up goes with the face' {
    $a = $planF.Samples | Where-Object { [Math]::Abs($_.T - 8.0) -lt 0.01 }; $b = $planF.Samples | Where-Object { [Math]::Abs($_.T - 12.0) -lt 0.01 }
    if ($b.X0 - $a.X0 -lt 60) { throw "the top close-up moved $($b.X0 - $a.X0) px across with a face that moved 160" }; if ($b.Y0 -lt $a.Y0) { throw 'the top close-up went up while the face went down' }
    foreach ($r in @($planF.Samples | Where-Object { $_.T -ge 10 -and $_.T -le 14 })) { $p = Get-TrackAt $trkLean[0] $r.T; if ($p[0] -lt $r.X0 + 60 -or $p[0] -gt $r.X0 + $r.W0 - 60 -or $p[1] -lt $r.Y0 + 60) { throw "at $($r.T) the top face is at the edge or out" }
        $q = Get-TrackAt $trkLean[1] $r.T; if ($q[0] -lt $r.X1 + 60 -or $q[0] -gt $r.X1 + $r.W1 - 60) { throw "at $($r.T) the lower face is at the edge or out" } } }
Check 'the moves are eased: from one tenth of a second to the next nothing jumps, and a still face in an even picture does not move at all' {
    $prev = $null; foreach ($r in $planF.Samples) { if ($prev) { foreach ($k in 'X0', 'Y0', 'X1', 'Y1') { if ([Math]::Abs($r.$k - $prev.$k) -gt 40) { throw "$k jumps $($r.$k - $prev.$k) px at $($r.T)" } }; foreach ($k in 'S0', 'S1') { if ([Math]::Abs($r.$k - $prev.$k) -gt 0.07) { throw "$k jumps at $($r.T)" } }; if ([Math]::Abs($r.D - $prev.D) -gt 45) { throw "the seam jumps $($r.D - $prev.D) px at $($r.T)" } }; $prev = $r }      # from one speaker straight to the other the lower panel travels about 150 px in 0.6 s
    $calm = @($planF.Samples | Where-Object { $_.T -ge 25 -and $_.T -le 29 }); foreach ($k in 'X0', 'Y0', 'X1', 'Y1', 'S0', 'S1', 'Eye0', 'Eye1') { $m = $calm | ForEach-Object { $_.$k } | Measure-Object -Minimum -Maximum; if ($m.Maximum - $m.Minimum -gt 0.001) { throw "$k moves by $($m.Maximum - $m.Minimum) while nothing happens" } } }
Check 'the speaker''s panel takes a larger share of the frame and its close-up is the tighter one' {
    if (-not ($planF.Share[1] -gt $planF.Share[0] -and $planF.Share[0] -gt $planF.Share[2])) { throw "shares $($planF.Share -join ', ')" }
    $top = $planF.Samples | Where-Object { [Math]::Abs($_.T - 8.0) -lt 0.01 }; $low = $planF.Samples | Where-Object { [Math]::Abs($_.T - 18.0) -lt 0.01 }; $even = $planF.Samples | Where-Object { [Math]::Abs($_.T - 27.0) -lt 0.01 }
    if (-not ($top.S0 -gt $even.S0 -and $top.S0 -gt $top.S1 - 0.2 -and $top.D -gt 10 -and $top.S1 -lt $even.S1 + 0.0001)) { throw 'while the top person speaks' }
    if (-not ($low.S1 -gt $even.S1 -and $low.D -lt -10 -and $low.S0 -lt $even.S0)) { throw 'while the lower person speaks' }
    Equal ([Math]::Round($even.D, 3)) 0 }
Check 'with nobody known to be speaking the picture stays even, and still follows the faces' {
    $p = Get-FollowPlan (New-SpkLayout) $trkLean @() 40 $regF 1080 1920 $false; Equal $p.Ok 'True'; Equal $p.States.Count 0; Equal (@($p.Samples | Where-Object { [Math]::Abs($_.D) -gt 0.001 }).Count) 0
    if (@($p.Panels[0].EyPoints).Count -lt 3) { throw 'the lean is not followed' }; $s = Get-FollowPlan (New-SpkLayout) $trkStill @() 40 $regF 1080 1920 $false; Equal @($s.Panels[0].ExPoints).Count 2 }
Check 'a cut to one person, full frame, is OFF unless asked for; asked for, it is said that it goes past the limit' {
    Equal $planF.AnyFull 'False'; if (@($planF.States | Where-Object { $_.Full }).Count) { throw 'a full-frame stretch without being asked' }
    $p = Get-FollowPlan (New-SpkLayout) $trkStill $statesF 40 $regF 1080 1920 $true; Equal $p.AnyFull 'True'; if ($p.MaxScale -le 1.25) { throw "blown up only $($p.MaxScale)" }; if ($p.Said -notmatch 'whole frame, blown up') { throw $p.Said }
    $sf = Join-Path $tmp 'spk-follow.json'; $old = $script:SettingsFile; $script:SettingsFile = $sf
    try { [IO.File]::WriteAllText($sf, '{}'); $c = Get-ReactionFollowChoice; Equal "$($c.Follow) $($c.Full)" 'True False'
          [IO.File]::WriteAllText($sf, '{"reactionSpeakerCut": "full", "reactionFollow": "off"}'); $c = Get-ReactionFollowChoice; Equal "$($c.Follow) $($c.Full)" 'False True' }
    finally { $script:SettingsFile = $old } }
Check 'the band for the words starts under the top chin as it is at its lowest' { $l = New-SpkLayout; $p = Get-FollowPlan $l $trkStill $statesF 40 $regF 1080 1920 $false; $chin = ($p.Samples | ForEach-Object { $_.Chin0 } | Measure-Object -Maximum).Maximum; if ($l.Slot.Top -lt $chin) { throw "the words start at $($l.Slot.Top), the chin reaches $chin" }; if ($l.Slot.Bottom - $l.Slot.Top -lt 100) { throw 'no room for a line of words' } }
Check 'the filter text follows the plan, on the clip''s own clock or a later one' {
    $g = Get-FollowChain '0:v' '' $planF 1080 1920; foreach ($w in 'eval=frame', 'overlay=x=', 'alphamerge', 'setsar=1') { if ($g -notmatch [regex]::Escape($w)) { throw "no $w" } }; if ($g -cmatch 'TT') { throw 'the clock was not put in' }; if ($g.Length -gt 20000) { throw "the text is $($g.Length) letters long" }
    $h = Get-FollowChain 'vb0' 'm0' $planF 1080 1920 7.25; if ($h -notmatch [regex]::Escape('(t+7.25)')) { throw 'the later clock is not used' }
    $f = Get-FacesChain '0:v' '' (New-SpkLayout) 1080 1920 @() @{ Plan = $planF; Shift = 0.0 }; Equal $f $g
    $o = Get-FacesChain '0:v' '' (New-SpkLayout) 1080 1920 @() $null; if ($o -match 'eval=frame') { throw 'the still picture was not kept' }; $o2 = Get-FacesChain '0:v' '' (New-SpkLayout) 1080 1920 @() @{ Plan = [pscustomobject]@{ Ok = $false }; Shift = 0.0 }; Equal $o2 $o }
Check 'it says why when it cannot be done, and the still close-ups are used' {
    $one = Get-FaceLayout 1080 1920 3840 1080 @($seatsF[0]) $regF; Equal (Get-FollowPlan $one @($trkStill[0]) @() 40 $regF 1080 1920).Ok 'False'
    $r = Get-FollowPlan (New-SpkLayout) $trkStill @() 40 ([pscustomobject]@{ X = 0; Y = 0; W = 700; H = 1080 }) 1080 1920; Equal $r.Ok 'False'; if ($r.Why -notmatch 'too narrow') { throw $r.Why } }
Check 'without the face finder each face is taken to stay where the understanding says the person sits, and that is said' {
    $t = Get-FaceTracks 'no-such-clip.mp4' 3840 1080 0 $seatsF; Equal $t.Tracked 'False'; Equal $t.Seats.Count 2; Equal ([Math]::Round($t.Seats[0].Ex[0], 1)) 437.5; Equal ([Math]::Round($t.Seats[0].Ey[0], 1)) 477.8; if ($t.By -notmatch 'not followed') { throw $t.By }
    $p = Get-FollowPlan (New-SpkLayout) $t.Seats $statesF 40 $regF 1080 1920 $false; Equal $p.Ok 'True'; if ($p.MinChinClear -lt 319.5) { throw 'the chin rule does not hold for the still faces' } }

# ---------- even faces: each close-up has its own zoom, so both faces come out the same size ----------
if (-not (Get-Command Get-FacesEvenVerdict -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Check-Clip.ps1') }
Check 'two faces the same size in the recording get the same zoom and come out the same size' {
    $m = Get-FaceMatch ([double[]]@(300, 300)) ([double[]]@(0.6, 0.6)) ([double[]]@(1.25, 1.25)) 330; Equal ([Math]::Round($m.Scale[0], 3)) 1.1; Equal ([Math]::Round($m.Scale[1], 3)) 1.1; Equal $m.Even 'True'; Equal $m.Shrunk -1; Equal ([Math]::Round($m.EyeChin[0], 1)) 237.6 }
Check 'people at different distances are zoomed separately: the faces match, and the far one is never blown up past 1.25' {
    $m = Get-FaceMatch ([double[]]@(300, 200)) ([double[]]@(0.6, 0.6)) ([double[]]@(1.25, 1.25)) 330
    Equal ([Math]::Round($m.Out[0], 2)) 250; Equal ([Math]::Round($m.Out[1], 2)) 250; Equal ([Math]::Round($m.Scale[1], 3)) 1.25; if ($m.Scale[0] -ge 1.0) { throw "the near face was not shrunk: $($m.Scale[0])" }
    Equal $m.Shrunk 0; Equal $m.Even 'True'; if ($m.Said -notmatch 'top person''s is shrunk to meet it' -or $m.Said -notmatch 'lower person''s face is the smaller') { throw $m.Said }
    $r = Get-FaceMatch ([double[]]@(200, 300)) ([double[]]@(0.6, 0.6)) ([double[]]@(1.25, 1.25)) 330; Equal $r.Shrunk 1; Equal ([Math]::Round($r.Apart, 2)) 0 }
Check 'when the faces cannot be matched (no room to show the near person smaller) it says so, with how far apart they stay' {
    $m = Get-FaceMatch ([double[]]@(400, 200)) ([double[]]@(1.1, 0.6)) ([double[]]@(1.25, 1.25)) 330
    Equal $m.Even 'False'; Equal ([Math]::Round($m.Out[0])) 440; Equal ([Math]::Round($m.Out[1])) 250; if ($m.Apart -lt 70) { throw $m.Apart }; if ($m.Said -notmatch 'could NOT be made the same size') { throw $m.Said }; if ($m.Scale[1] -gt 1.2501) { throw 'past the limit' } }
Check 'the plan that follows the faces gives two people at different distances the same face size, within 5 percent, inside the limit' {
    $far = @((New-SpkTrack 438 480 350), (New-SpkTrack 1562 500 270)); $p = Get-FollowPlan (New-SpkLayout) $far @() 40 $regF 1080 1920 $false; Equal $p.Ok 'True'
    if (-not $p.Faces.Even -or $p.Faces.Apart -gt 5.0) { throw "apart $($p.Faces.Apart)" }; if ($p.MaxScale -gt 1.2501) { throw "blown up $($p.MaxScale)" }
    $r = $p.Samples[100]; $a = 350 * $r.S0; $b = 270 * $r.S1; if ([Math]::Abs($a / $b - 1) -gt 0.05) { throw "as drawn: $a and $b" }; if ($r.S0 -ge $r.S1) { throw 'the far face is not zoomed more than the near one' }
    if ($p.Said -notmatch 'eye to chin is \d+ px for the top person and \d+ px for the lower one') { throw $p.Said }
    $q = Get-FollowPlan (New-SpkLayout) $far $statesF 40 $regF 1080 1920 $false; foreach ($s in $q.Samples) { $x = 350 * $s.S0; $y = 270 * $s.S1; if ([Math]::Max($x, $y) / [Math]::Min($x, $y) -gt 1.10) { throw "at $($s.T) the faces are $x and ${y}: more than 10 percent apart while somebody speaks" } } }
Check 'the two panels are equal while nobody speaks (the seam is half way down), and the notes kept with the clip say the sizes' {
    Equal (New-SpkLayout).Seam 960; Equal $planF.Share[0] 50; Equal $planF.Seam 960
    $n = Get-FaceNotes $planF.Faces 'made up' 960 1920; Equal ($n.split -join '/') '50/50'; Equal $n.seam 960; Equal @($n.inClip).Count 2; Equal @($n.zoom).Count 2; if ($n.measure -notmatch 'eye to chin') { throw $n.measure }; Equal $n.even 'True'
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); foreach ($w in 'faces = \$facesRx', 'top = \[string\]\$rxPic\.Top', 'seamDown = ', 'fullAsked = ') { if ($t -notmatch $w) { throw "the clip maker does not keep: $w" } } }
Check 'the still close-ups are matched too' { $l = Get-FaceLayout 1080 1920 3840 1080 @($seatsF[0], [pscustomobject]@{ X = 1447.0; Y = 400.0; W = 230.0; H = 277.0; Cx = 1562.0; Cy = 538.5 }) $regF; Equal $l.Ok 'True'
    $a = $l.Panels[0].Face.H; $b = $l.Panels[1].Face.H; if ([Math]::Abs($a / $b - 1) -gt 0.05) { throw "$a and $b" }; foreach ($p in $l.Panels) { if ($p.SMax -gt 1.2501) { throw 'past the limit' } } }
# the check on the finished file: made-up finds (two faces, 20 looks)
function New-SpkFinds([double]$hTop, [double]$hLow, [int]$looks = 20, [int]$foundTop = 20, [int]$foundLow = 20, [double]$eyeTop = 330, [double]$eyeLow = 1290) {
    $mk = { param([double]$h, [int]$n, [double]$eye) $f = New-Object object[] $looks; for ($i = 0; $i -lt $n; $i++) { $f[$i] = [pscustomobject]@{ Cy = $eye + 0.12 * $h; H = $h } }; [pscustomobject]@{ Found = $n; Finds = $f } }
    return [pscustomobject]@{ Ok = $true; Why = ''; Looks = $looks; T = @(0..($looks - 1) | ForEach-Object { $_ / 2.0 }); Faces = @((& $mk $hTop $foundTop $eyeTop), (& $mk $hLow $foundLow $eyeLow)) }
}
Check 'the check on the finished clip: two faces within 10 percent pass, further apart is "needs a look" with both numbers' {
    $v = Get-FacesEvenVerdict (New-SpkFinds 360 350); Equal $v.Result 'pass'; if ($v.Value -notmatch 'top 259 px, lower 252 px') { throw $v.Value }
    $v = Get-FacesEvenVerdict (New-SpkFinds 420 340); Equal $v.Result 'fail'; if ($v.Said -notmatch '302 px against 245 px' -or $v.Said -notmatch 'top person') { throw $v.Said } }
Check 'it FAILS CLOSED: faces found on too few frames, or no face finder, is "not checked", never a pass' {
    $v = Get-FacesEvenVerdict (New-SpkFinds 360 350 20 20 5); Equal $v.Result 'not checked'; if ($v.Value -notmatch 'lower on 5 of 20') { throw $v.Value }
    $v = Get-FacesEvenVerdict ([pscustomobject]@{ Ok = $false; Why = 'Python was not found'; Looks = 0; Faces = @() }); Equal $v.Result 'not checked'; if ($v.Said -notmatch 'Python') { throw $v.Said }
    Equal (Get-FacesEvenVerdict $null).Result 'not checked'; Equal (Get-FramingVerdict $null ([pscustomobject]@{ mostBlownUp = 1.2; leans = @() }) 960 1920).Result 'not checked' }
Check 'the framing check: eyes 25 to 42 percent down, the lower chin 320 px clear, nothing past 1.25 unless the full cut was asked' {
    $fo = [pscustomobject]@{ mostBlownUp = 1.24; fullAsked = $false; lowerChinClear = 320; seamDown = 80; seamUp = 76; leans = @() }
    $v = Get-FramingVerdict (New-SpkFinds 360 350) $fo 960 1920; Equal $v.Result 'pass'; if ($v.Value -notmatch '34% down the top panel and 34% down the lower') { throw $v.Value }
    $v = Get-FramingVerdict (New-SpkFinds 360 350 20 20 20 120) $fo 960 1920; Equal $v.Result 'fail'; if ($v.Said -notmatch 'top person''s eyes sit 12 percent') { throw $v.Said }
    $v = Get-FramingVerdict (New-SpkFinds 360 350 20 20 20 330 1400) $fo 960 1920; Equal $v.Result 'fail'; if ($v.Said -notmatch 'lower chin is 268 px above the bottom') { throw $v.Said }
    $big = [pscustomobject]@{ mostBlownUp = 1.9; fullAsked = $false; lowerChinClear = 320; leans = @() }; $v = Get-FramingVerdict (New-SpkFinds 360 350) $big 960 1920; Equal $v.Result 'fail'; if ($v.Said -notmatch 'blown up 1.90 times') { throw $v.Said }
    $big.fullAsked = $true; Equal (Get-FramingVerdict (New-SpkFinds 360 350) $big 960 1920).Result 'pass'
    # while the top person speaks the seam is lower: the lower eyes are held against the panel as it stands then
    $lean = [pscustomobject]@{ mostBlownUp = 1.2; fullAsked = $false; lowerChinClear = 320; seamDown = 90; seamUp = 76; leans = @([pscustomobject]@{ from = 0; to = 99; panel = 1; full = $false }) }
    $v = Get-FramingVerdict (New-SpkFinds 360 300 20 20 20 330 1370) $lean 960 1920 { param([double]$t) $t }; Equal $v.Result 'pass' }
Check 'the two checks are run on a stacked Reactions clip only, from the finished file' { $t = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1'))
    foreach ($w in "'faces-even'", "'framing'", 'Measure-ClipFaces \$File', '\[int\]\$drawn\.people -eq 2') { if ($t -notmatch $w) { throw "missing: $w" } }
    $m = Measure-ClipFaces 'no-such-clip.mp4' 1080 1920 0 960; Equal $m.Ok 'False'; if (-not $m.Why) { throw 'no reason' } }
