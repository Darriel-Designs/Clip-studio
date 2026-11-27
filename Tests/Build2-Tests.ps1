# The second round on stages: the leveller fault, Post taking only checked clips, sending a clip back with a note, and a
# run that stops after Story. Run by Tests\Run-Tests.ps1 (through Stages-Tests.ps1, which dot-sources this file): it uses
# that file's Check, Equal, $root and $tmp and the helpers of the make-a-clip part. Not meant to be run by itself.
# Everything here is made up or read from the temp folder. Nothing listens, nothing leaves the PC. ASCII-only source.

$b2Ff = Get-ClipFfmpeg; $b2Probe = $null; if ($b2Ff) { $b2Probe = Join-Path (Split-Path $b2Ff) 'ffprobe.exe' }
$b2CanMake = [bool]($b2Ff -and (Test-Path $b2Probe) -and (Get-Command New-TestClip -ErrorAction SilentlyContinue))
$b2 = Join-Path $tmp 'build2'; New-Item -ItemType Directory -Force $b2 | Out-Null

Write-Output 'The leveller: one instant never turns the whole sound down (the Hook cut that came out at -15.6):'
Check 'the trial''s own numbers: an instant over the limit is held by a limiter, and the level is kept' {
    # what was measured on the trial: written at -14.1 LUFS with the loudest instant at -0.2 dBTP, no limiter in use
    $n = Get-LoudNextGo -14.1 -0.2 0.0 -2.0 $false
    Equal $n.Do 'again'; Equal $n.Hold 'True'; Equal $n.Nudge 0; Equal $n.Lift 0; Equal ([Math]::Round($n.Cap, 2)) -3.5; Equal ([Math]::Round($n.Drop, 2)) 1.5 }
Check 'an instant that does not come down when it is held lower is not chased' {
    # the trial again: held 1.5 dB lower, the instant fell 0.1 (it was made by saving the sound, not by its level)
    Equal (Get-LoudNextGo -14.2 -0.3 0.0 -3.5 $true -0.2 1.5).Do 'stuck'
    # one that does follow the limit is lowered again
    $n = Get-LoudNextGo -14.2 -1.2 0.0 -3.5 $true -0.2 1.5; Equal $n.Do 'again'; Equal ([Math]::Round($n.Cap, 2)) -4 }
Check 'a clip on the level with its peaks under the limit is left at that go' {
    Equal (Get-LoudNextGo -14.1 -2.5 0.0 -2.0 $false).Do 'stop'; Equal (Get-LoudNextGo -14.2 -1.6 1.9 -2.4 $true -1.2 0.5).Do 'stop' }
Check 'when saving the sound left a steady change off the level, it is moved the rest of the way, never past the peak limit' {
    $n = Get-LoudNextGo -15.0 -6.2 0.0 -2.0 $false; Equal $n.Do 'again'; Equal $n.Hold 'False'; Equal ([Math]::Round($n.Nudge, 2)) 1
    $n = Get-LoudNextGo -15.0 -2.4 0.0 -2.0 $false; Equal ([Math]::Round($n.Nudge, 2)) 0.4
    $n = Get-LoudNextGo -13.4 -2.4 0.0 -2.0 $false; Equal ([Math]::Round($n.Nudge, 2)) -0.6
    Equal (Get-LoudNextGo -15.0 -2.0 0.0 -2.0 $false).Do 'stop' }
Check 'the leveller never lowers the whole sound inside its goes, and fades the first instants of the sound in' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Common.ps1')); $a = $t.IndexOf('function Set-ClipLoudness('); $b = $t.IndexOf('function Complete-MadeClip('); $body = $t.Substring($a, $b - $a)
    if ($body -match '\$fix = \$fix - ') { throw 'the whole sound can still be turned down for one instant' }
    if ($body -notmatch '\(Get-LoudStartFade\)') { throw 'the write does not fade the start of the sound in' }
    Equal (Get-LoudStartFade) 'afade=t=in:st=0:d=0.03' }
if (-not $b2CanMake) { Skip 'the levelling of made-up clips in the second round on stages: ffmpeg was not found' }
else {
    Check 'a made-up clip that saving takes a whole unit under the level now lands within half a unit of -14 (it came out at -15.0)' {
        # one channel pink noise, the other white: the encoder drops the top of the white noise, which the rehearsal cannot see
        $f = Join-Path $b2 'steady-short.mp4'
        Run-Ff @('-f', 'lavfi', '-i', 'testsrc=s=320x180:r=30:d=8', '-f', 'lavfi', '-i', 'anoisesrc=c=pink:r=48000:a=1:d=8:seed=31[l];anoisesrc=c=white:r=48000:a=0.4:d=8:seed=32[r];[l][r]join=inputs=2:channel_layout=stereo,volume=1.6,alimiter=limit=0.82:level=false:attack=2:release=20[out]', '-shortest', '-c:a', 'flac', '-strict', '-2', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', $f)
        $w = Get-Measured $f; $r = Set-ClipLoudness $f; $m = Get-Measured $f; Equal $r.Mode 'steady'
        if ([Math]::Abs($m.I + 14) -gt 0.5 -or $m.TP -gt -1.5) { throw "was $($w.I) LUFS, $($w.TP) dBTP; now $($m.I) LUFS, $($m.TP) dBTP: $($r.Said)" } }
    Check 'a levelled clip''s sound is faded in over its first instants, and is at its own level a tenth of a second in' {
        $f = Join-Path $b2 'fade.mp4'; New-TestClip $f 6 'sine=f=1000:r=48000:d=6,volume=3'; $r = Set-ClipLoudness $f; if (-not $r.Changed) { throw $r.Said }
        $top = { param([string]$from) $raw = Join-Path $b2 'fade.raw'; Run-Ff @('-ss', $from, '-t', '0.004', '-i', $f, '-map', '0:a:0', '-vn', '-ac', '1', '-ar', '48000', '-f', 's16le', $raw); $by = [IO.File]::ReadAllBytes($raw); $mx = 0; for ($k = 0; $k + 1 -lt $by.Length; $k += 2) { $v = [Math]::Abs([int][BitConverter]::ToInt16($by, $k)); if ($v -gt $mx) { $mx = $v } }; $mx }
        $start = & $top '0'; $later = & $top '0.5'; if ($later -lt 1000) { throw "the sound is not there half a second in ($later)" }; if ($start -gt 0.35 * $later) { throw "the first instants are at $start of ${later}: not faded in" } }
}

Write-Output 'Post takes only checked clips:'
$pqDir = Join-Path $b2 'post\recs\Highlights\2031-02-03 04-05-06'; $pqMeta = Join-Path $pqDir 'clips.json'; $pqPosted = Join-Path $b2 'post\recs\Highlights\Posted'
New-Item -ItemType Directory -Force (Join-Path $pqDir 'Formatted') | Out-Null
$pqOk = 'P highlight 01 at 0-01-00'; $pqBad = 'P highlight 02 at 0-02-00'; $pqNone = 'P highlight 03 at 0-03-00'; $pqHeld = 'P highlight 04 at 0-04-00'
$pqAll = @((Add-StVersion (New-StClip $pqOk 'It passed') 'hook' 'passed' 'It passed'), (Add-StVersion (New-StClip $pqBad 'It failed') 'hook' 'needs a look' 'It failed'), (New-StClip $pqNone 'Never checked'), (Add-StVersion (New-StClip $pqHeld 'Held back') 'hook' 'passed' 'Held back'))
[IO.File]::WriteAllText($pqMeta, (ConvertTo-Json @($pqAll) -Depth 9))
foreach ($n in $pqOk, $pqBad, $pqNone, $pqHeld) { [IO.File]::WriteAllText((Join-Path $pqDir "Formatted\$n hook 9x16.mp4"), "the clip $n") }
[void](Set-ClipStoryChoice $pqMeta $pqHeld 'held')
function Get-PqFile([string]$n) { return (Join-Path $pqDir "Formatted\$n hook 9x16.mp4") }
Check 'a clip that passed its check goes on, and the answer says how many checks it passed' {
    $g = Get-ClipPostGate (Read-StageMeta $pqMeta $pqOk) 'hook'; Equal $g.Ok 'True'; Equal $g.Kind 'passed'; Equal $g.Line 'Passed 2 of 2 checks'; Equal $g.Anyway 'False' }
Check 'a clip whose check failed is refused, and the reason is the check''s own words' {
    $g = Get-ClipPostGate (Read-StageMeta $pqMeta $pqBad) 'hook'; Equal $g.Ok 'False'; Equal $g.Kind 'failed'; Equal $g.Line 'Failed its check: passed 1 of 2'; if ($g.Why -notmatch '^It failed its check: .*No face was found') { throw $g.Why } }
Check 'a clip that was never checked is refused; so is one whose check could not be run, and one with nothing on record' {
    $g = Get-ClipPostGate (Read-StageMeta $pqMeta $pqNone) 'hook'; Equal $g.Ok 'False'; Equal $g.Kind 'not checked'; if ($g.Why -notmatch 'has not been checked') { throw $g.Why }
    $m = New-StClip 'X' 'x'; $m | Add-Member -NotePropertyName check_hook -NotePropertyValue ([pscustomobject]@{ result = 'needs a look'; reasons = @('the check itself failed to run'); checks = @() })
    $g = Get-ClipPostGate $m 'hook'; Equal $g.Ok 'False'; Equal $g.Kind 'not checked'; Equal (Get-ClipPostGate $null 'hook').Ok 'False' }
Check 'a moment you held back is refused though its clip passed' { $g = Get-ClipPostGate (Read-StageMeta $pqMeta $pqHeld) 'hook'; Equal $g.Ok 'False'; Equal $g.Kind 'held'; Equal $g.Why 'You held this moment back at Story.' }
Check 'saving a refused clip as ready to post saves nothing and says why; a passed clip is saved and it is on record where it came from' {
    $r = Save-ClipToPost (Get-PqFile $pqBad) $pqPosted 'It failed (Hook cut).mp4' $pqMeta $pqBad 'hook'; Equal $r.Ok 'False'; if ($r.Said -notmatch '^Not saved as ready to post\. It failed its check') { throw $r.Said }
    if (Test-Path -LiteralPath (Join-Path $pqPosted 'It failed (Hook cut).mp4')) { throw 'the refused clip was saved all the same' }
    $r = Save-ClipToPost (Get-PqFile $pqOk) $pqPosted 'It passed (Hook cut).mp4' $pqMeta $pqOk 'hook'; Equal $r.Ok 'True'; Equal ([IO.File]::ReadAllText((Join-Path $pqPosted 'It passed (Hook cut).mp4'))) "the clip $pqOk"
    $e = (Read-PostedMap $pqPosted)['It passed (Hook cut).mp4']; Equal $e.clip $pqOk; Equal $e.layout 'hook'; Equal $e.checked '2031-01-02T04:00:00'
    $g = Get-PostedGate (Join-Path $pqPosted 'It passed (Hook cut).mp4'); Equal $g.Ok 'True'; Equal $g.Line 'Passed 2 of 2 checks' }
Check '"save it anyway" is recorded: the yes is kept with the clip, and its history says it was you' {
    $before = @((Read-StageMeta $pqMeta $pqBad).history).Count
    $r = Save-ClipToPost (Get-PqFile $pqBad) $pqPosted 'It failed (Hook cut).mp4' $pqMeta $pqBad 'hook' -Anyway; Equal $r.Ok 'True'; Equal $r.Gate.Anyway 'True'; if ($r.Said -notmatch 'on your say') { throw $r.Said }
    $m = Read-StageMeta $pqMeta $pqBad; Equal $m.postAnyway_hook.by 'you'; Equal $m.postAnyway_hook.kind 'failed'; Equal $m.postAnyway_hook.check '2031-01-02T04:00:00'
    $ln = @($m.history | Where-Object { $_.stage -eq 'post' -and $_.who -eq 'you' -and $_.what -match '^Passed for posting anyway' }); Equal $ln.Count 1; if ($ln[0].why -notmatch 'No face was found') { throw $ln[0].why }; if (@($m.history).Count -le $before) { throw 'no line was added' }
    $g = Get-PostedGate (Join-Path $pqPosted 'It failed (Hook cut).mp4'); Equal $g.Ok 'True'; Equal $g.Anyway 'True'; if ($g.Line -notmatch '^You passed it anyway') { throw $g.Line } }
Check 'a clip you passed yourself is ready at Post, by you; one that only failed stays held' {
    $r = Get-ClipStageRecord (Read-StageMeta $pqMeta $pqBad) $stU $pqDir @('hook'); Equal $r.stages.check.state 'needs you'; Equal $r.stages.post.state 'needs you'; Equal $r.stages.post.by 'you'
    $r = Get-ClipStageRecord (Add-StVersion (New-StClip 'R2' 'h') 'hook' 'needs a look' 'h') $stU; Equal $r.stages.post.state 'held'; if ($r.stages.post.line -notmatch 'pass it anyway') { throw $r.stages.post.line } }
Check 'the yes is for the version that was checked then: check the clip again and it is asked again' {
    $m = Read-StageMeta $pqMeta $pqBad; $ck = $m.check_hook | ConvertTo-Json -Depth 6 | ConvertFrom-Json; $ck.checked = '2031-01-03T09:00:00'; Update-ClipMeta $pqMeta $pqBad @{ check_hook = $ck } -OnlyIfExists
    Equal (Get-ClipPostGate (Read-StageMeta $pqMeta $pqBad) 'hook').Ok 'False'
    $g = Get-PostedGate (Join-Path $pqPosted 'It failed (Hook cut).mp4'); Equal $g.Ok 'False' }
Check 'a copy saved before the clip was made again is refused, though the newer version passed' {
    $m = Read-StageMeta $pqMeta $pqOk; $ck = $m.check_hook | ConvertTo-Json -Depth 6 | ConvertFrom-Json; $ck.checked = '2031-01-04T09:00:00'; Update-ClipMeta $pqMeta $pqOk @{ check_hook = $ck } -OnlyIfExists
    $g = Get-PostedGate (Join-Path $pqPosted 'It passed (Hook cut).mp4'); Equal $g.Ok 'False'; if ($g.Why -notmatch 'made again after this copy was saved') { throw $g.Why } }
Check 'a file in the queue that nothing is on record for is refused; your yes for it is kept beside it' {
    $f = Join-Path $pqPosted 'Saved long ago (Hook cut).mp4'; [IO.File]::WriteAllText($f, 'old')
    $g = Get-PostedGate $f; Equal $g.Ok 'False'; if ($g.Why -notmatch 'not on record which clip') { throw $g.Why }
    $g = Set-PostedAnyway $f; Equal $g.Ok 'True'; Equal $g.Anyway 'True'; Equal (Read-PostedMap $pqPosted)['Saved long ago (Hook cut).mp4'].anyway.by 'you' }
Check 'the Post page asks the rule before anything is posted, on every way to post, and offers "Post it anyway"' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Post-Queue.ps1'))
    if ($t -notmatch 'function Do-Post \{\r?\n    Save-Prefs\r?\n    if \(-not \(Test-PostGate\)\) \{ return \}') { throw 'Do-Post does not ask the rule first' }
    if ($t -notmatch '\(N ''PostButton''\)\.Add_Click\(\{\r?\n    if \(-not \$script:cur\) \{ return \}\r?\n    if \(-not \(Test-PostGate\)\) \{ return \}') { throw 'the Post button does not ask the rule first' }
    if ($t -notmatch 'x:Name="AnywayButton"[^\r\n]*Content="Post it anyway"') { throw 'there is no Post it anyway button' }; if ($t -notmatch 'Set-PostedAnyway \$script:cur\.Path') { throw 'the yes is not recorded' }
    if ($t -notmatch 'if \(\$Preview\) \{ return \}      # drawing the page') { throw 'a drawn picture of the page could start a caption draft' }
    if ($t -notmatch 'if \(\$q\.Gate -and -not \$q\.Gate\.Ok -and -not \$Force\) \{ return \}') { throw 'a refused clip is still drafted for' } }
Check 'Made clips and Found clips save through the rule, never straight into the folder' {
    foreach ($n in 'Clip-Library.ps1', 'Clip-Review.ps1') { $t = [IO.File]::ReadAllText((Join-Path $root $n)); if ($t -notmatch 'Save-ClipToPost ') { throw "$n does not ask the rule" }; if ($t -match 'Copy-Item [^\r\n]*\(Join-Path \$posted') { throw "$n still copies straight into the folder of saved clips" } }
    if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Library.ps1')) -notmatch 'Ready to post anyway') { throw 'Made clips has no Ready to post anyway' } }

Write-Output 'Send a clip back to a stage with a note (the AI is never called):'
. (Join-Path $root 'Send-Back.ps1')
Check 'the plain instructions in a note are read: shorter, start and end earlier or later, drop the last sentence' {
    $k = { param([string]$note, [string]$stage = 'cut') $r = Read-SendBackNote $note $stage; ((@($r.Actions | ForEach-Object { "$($_.Kind)$(if ($null -ne $_.Seconds) { ':' + ([double]$_.Seconds).ToString('0.#', [Globalization.CultureInfo]::InvariantCulture) })" }) -join ',') + '|' + (@($r.NeedsAi) -join ';')) }
    Equal (& $k 'shorter') 'shorter|'; Equal (& $k 'Make it 5 seconds shorter.') 'shorter:5|'; Equal (& $k 'too long') 'shorter|'
    Equal (& $k 'start later by 3 seconds') 'startLater:3|'; Equal (& $k 'Start 2.5 s earlier') 'startEarlier:2.5|'; Equal (& $k 'it starts too late') 'startEarlier:2|'; Equal (& $k 'start it a bit later') 'startLater:2|'
    Equal (& $k 'end earlier by 4 seconds') 'endEarlier:4|'; Equal (& $k 'end 1 second later') 'endLater:1|'
    Equal (& $k 'drop the last sentence') 'dropLast|'; Equal (& $k 'Cut the final line') 'dropLast|'
    Equal (& $k 'start later by 3 seconds and drop the last sentence') 'startLater:3,dropLast|' }
Check 'a note the rules cannot act on is kept as needing the AI, never guessed at; one for another stage says which' {
    $r = Read-SendBackNote 'drop the last sentence, and make it funnier' 'cut'; Equal @($r.Actions).Count 1; Equal (@($r.NeedsAi) -join ';') 'make it funnier'
    $r = Read-SendBackNote 'more energy please' 'cut'; Equal @($r.Actions).Count 0; Equal (@($r.NeedsAi) -join ';') 'more energy please'
    $r = Read-SendBackNote 'shorter' 'sound'; Equal @($r.Actions).Count 0; Equal @($r.NeedsAi).Count 0; if ((@($r.OtherStage) -join ' ') -notmatch 'is done at Cut') { throw (@($r.OtherStage) -join ' ') }
    $r = Read-SendBackNote 'headline: The final chorus got him' 'look'; Equal $r.Actions[0].Kind 'headline'; Equal $r.Actions[0].Text 'The final chorus got him'
    Equal @((Read-SendBackNote '' 'cut').Actions).Count 0 }
$sbNote = ConvertTo-MomentNote $script:m1 | ConvertTo-Json -Depth 9 | ConvertFrom-Json; $sbStart = [Math]::Floor([double]@($sbNote.pieces)[0].start); $sbLen = [Math]::Ceiling([double]@($sbNote.pieces)[-1].end - $sbStart + 0.75)
Check '"drop the last sentence" takes a whole sentence off the end, on a sentence end, and says which words went' {
    $before = [double]@($sbNote.pieces)[-1].end; $r = Edit-MomentForNote $sbNote $script:uM @(Read-SendBackNote 'drop the last sentence' 'cut').Actions $sbStart $sbLen
    Equal @($r.NotDone).Count 0; $m = $r.Moment; $end = [double]@($m.pieces)[-1].end; if ($end -lt 102.0 -or $end -gt 102.3) { throw "it now ends at $end; `"honestly.`" ends at 102.1 and the next sentence starts at 102.3" }
    if ([string]$m.after.words -notmatch 'honestly\.$') { throw $m.after.words }; if ([string]$m.after.endsOn -notmatch 'a sentence end \(after "honestly\."') { throw $m.after.endsOn }
    $cx = @($m.cuts | Where-Object { [string]$_.by -eq 'you' }); Equal $cx.Count 1; if ([string]$cx[0].words -notmatch 'the ending really got me\.$') { throw $cx[0].words }; if ($m.length -ge $sbNote.length) { throw 'it is not shorter' }
    if ([double]@($sbNote.pieces)[-1].end -ne $before) { throw 'the moment handed in was changed' }; if ((@($r.Did) -join ' ') -notmatch 'still ends where a sentence ends') { throw (@($r.Did) -join ' ') } }
Check 'a thought is never cut inside: with one sentence left, "shorter" is refused in plain words and nothing changes' {
    $one = (Edit-MomentForNote $sbNote $script:uM @(Read-SendBackNote 'drop the last sentence' 'cut').Actions $sbStart $sbLen).Moment
    $r = Edit-MomentForNote $one $script:uM @(Read-SendBackNote 'shorter' 'cut').Actions $sbStart $sbLen; if ($r.Moment) { throw 'it was changed' }; if ((@($r.NotDone) -join ' ') -notmatch 'ONE sentence as it was heard') { throw (@($r.NotDone) -join ' ') } }
Check 'a cut between two pieces is not taken for a sentence end: the sentences are the real ones, from everything that was said' {
    $sn = @(Get-SendBackSentences $sbNote $script:uM); Equal $sn.Count 2; Equal $sn[0].text 'Wow that was amazing honestly.'; Equal $sn[0].LastKept 'True'; if ($sn[1].Shown -match 'like you said') { throw "the line that was cut is counted as shown: $($sn[1].Shown)" }; if ($sn[1].Shown -notmatch 'the ending really got me\.$') { throw $sn[1].Shown } }
Check '"shorter" does what the rules do: a thought from the middle goes; the first thing said and the sentence it ends on stay' {
    $three = $sbNote | ConvertTo-Json -Depth 9 | ConvertFrom-Json; $endWas = [double]@($three.pieces)[-1].end
    $three.pieces = @([pscustomobject]@{ start = [double]@($three.pieces)[0].start; end = 102.2; seconds = 0; what = 'the song, then your words'; why = '' }, [pscustomobject]@{ start = 102.3; end = 103.9; seconds = 0; what = 'your words'; why = '' }, [pscustomobject]@{ start = 106.5; end = $endWas; seconds = 0; what = 'your words'; why = '' })
    $r = Edit-MomentForNote $three $script:uM @(Read-SendBackNote 'shorter' 'cut').Actions $sbStart $sbLen; Equal @($r.NotDone).Count 0; Equal @($r.Moment.pieces).Count 2; Equal ([double]@($r.Moment.pieces)[-1].end) $endWas; Equal ([double]@($r.Moment.pieces)[0].end) 102.2
    $cx = @($r.Moment.cuts | Where-Object { [string]$_.by -eq 'you' }); Equal $cx.Count 1; if ([string]$cx[0].words -notmatch '^I did not expect') { throw $cx[0].words }; if ((@($r.Did) -join ' ') -notmatch '^One thought from the middle was taken out') { throw (@($r.Did) -join ' ') } }
Check '"start later by N seconds" moves the opening; "start earlier" goes only as far as the found clip holds footage' {
    $p0 = [double]@($sbNote.pieces)[0].start
    $m = (Edit-MomentForNote $sbNote $script:uM @(Read-SendBackNote 'start later by 3 seconds' 'cut').Actions $sbStart $sbLen).Moment; Equal ([double]@($m.pieces)[0].start) ([Math]::Round($p0 + 3, 2)); Equal ([double]$m.songSpan.start) ([Math]::Round($p0 + 3, 2))
    $r = Edit-MomentForNote $sbNote $script:uM @(Read-SendBackNote 'start earlier by 30 seconds' 'cut').Actions $sbStart $sbLen; Equal ([double]@($r.Moment.pieces)[0].start) $sbStart; if ((@($r.Did) -join ' ') -notmatch 'holds no more footage before it') { throw (@($r.Did) -join ' ') } }
# a made-up clip on record, with two finished files
$sbDir = Join-Path $b2 'sendback\recs\Highlights\2031-05-06 07-08-09'; $sbMeta = Join-Path $sbDir 'clips.json'; $sbClip = 'S highlight 01 at 0-01-33'
New-Item -ItemType Directory -Force (Join-Path $sbDir 'Formatted') | Out-Null
$sbE = Add-StVersion (New-StClip $sbClip 'A headline') 'hook' 'passed' 'A headline'; $sbE.moment = $sbNote; $sbE.recStart = $sbStart; $sbE.recLength = $sbLen
[IO.File]::WriteAllText($sbMeta, (ConvertTo-Json @($sbE) -Depth 9)); [IO.File]::WriteAllText((Join-Path $sbDir 'understanding.json'), ($script:uM | ConvertTo-Json -Depth 9))
[IO.File]::WriteAllText((Join-Path $sbDir "Formatted\$sbClip hook 9x16.mp4"), 'version one'); [void](Save-RecordingStages $sbDir)
$script:sbR = $null
Check 'sending a clip back sets the version there is now aside, whole, and never deletes it' {
    $script:sbR = Invoke-SendBack $sbMeta $sbClip 'cut' 'drop the last sentence, and make it funnier' '' $false
    if (-not $script:sbR.Aside -or -not (Test-Path -LiteralPath $script:sbR.Aside)) { throw 'nothing was set aside' }; if ((Split-Path (Split-Path $script:sbR.Aside -Parent) -Leaf) -ne 'Earlier') { throw "set aside in $($script:sbR.Aside)" }
    Equal ([IO.File]::ReadAllText((Join-Path $script:sbR.Aside "Formatted\$sbClip hook 9x16.mp4"))) 'version one'; Equal ([IO.File]::ReadAllText((Join-Path $sbDir "Formatted\$sbClip hook 9x16.mp4"))) 'version one'
    $old = @((Get-Content (Join-Path $script:sbR.Aside 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; Equal $old.clip $sbClip; Equal ([double]@($old.moment.pieces)[-1].end) ([double]@($sbNote.pieces)[-1].end) }
Check 'the history gets a "try 2" line for that stage, with the note, as you; what needs the AI is said and the AI is not called' {
    $m = Read-StageMeta $sbMeta $sbClip; $ln = @($m.history | Where-Object { $_.key -eq 'sentback:cut' }); Equal $ln.Count 1; Equal $ln[0].stage 'cut'; Equal $ln[0].who 'you'; Equal $ln[0].try 2
    if ($ln[0].what -notmatch '^Sent back to Cut with a note: "drop the last sentence, and make it funnier"') { throw $ln[0].what }
    if ($ln[0].why -notmatch 'needs the AI to act on it, and the AI was not called: "make it funnier"') { throw $ln[0].why }; if ($ln[0].why -notmatch 'Done without the AI: The last sentence was taken off') { throw $ln[0].why }
    if ((Format-StageHistory $m.history) -join "`n" -notmatch 'Cut, try 2:') { throw 'the history does not read "Cut, try 2"' }
    Equal (@($script:sbR.NeedsAi) -join ';') 'make it funnier'; Equal $script:sbR.Try 2
    $t = [IO.File]::ReadAllText((Join-Path $root 'Send-Back.ps1')); foreach ($bad in 'Invoke-AiMessages', 'Invoke-ClaudeCli', 'Get-AnthropicKey', 'Claude-Picker', 'Change-Clip\.ps1', 'Invoke-AiSeat') { if ($t -match $bad) { throw "Send-Back.ps1 reaches for the AI: $bad" } } }
Check 'the cut was changed as the note asked, and the pieces on record are the new ones' {
    $m = Read-StageMeta $sbMeta $sbClip; $end = [double]@($m.moment.pieces)[-1].end; if ($end -gt 102.3) { throw "the clip still ends at $end" }; Equal $m.sendBack.stage 'cut'; Equal $m.sendBack.by 'you'; Equal $m.sendBack.try 2; Equal $m.sendBack.state 'done' }
Check 'until it has been done again, that stage and the ones after it say "to do again", and Post holds the clip' {
    $m = Read-StageMeta $sbMeta $sbClip; $sb = $m.sendBack | ConvertTo-Json | ConvertFrom-Json; $sb.state = 'running'; $m.sendBack = $sb
    $r = Get-ClipStageRecord $m $script:uM $sbDir @('hook'); Equal $r.stages.story.state 'done'; foreach ($id in 'cut', 'look', 'sound', 'check') { Equal $r.stages.$id.state 'to do again' }; Equal $r.stages.post.state 'held'; Equal $r.stage 'cut'
    if ($r.stages.look.line -notmatch 'You sent it back to Cut with the note "drop the last sentence') { throw $r.stages.look.line }
    $sb.stage = 'sound'; $r = Get-ClipStageRecord $m $script:uM $sbDir @('hook'); Equal $r.stages.cut.state 'done'; Equal $r.stages.look.state 'done'; Equal $r.stages.sound.state 'to do again'; Equal $r.stages.check.state 'to do again'
    $sb.state = 'done'; $r = Get-ClipStageRecord $m $script:uM $sbDir @('hook'); Equal $r.stages.check.state 'done' }
Check 'sent back again, it is try 3, and the version before that is kept as well' {
    $r = Invoke-SendBack $sbMeta $sbClip 'cut' 'start later by 2 seconds' '' $false; Equal $r.Try 3; if ($r.Aside -eq $script:sbR.Aside) { throw 'the second version was put over the first' }
    Equal @(Get-ChildItem -LiteralPath (Join-Path $sbDir 'Earlier') -Directory).Count 2; $m = Read-StageMeta $sbMeta $sbClip; Equal @($m.history | Where-Object { $_.key -eq 'sentback:cut' })[-1].try 3 }
Check 'a clip can only be sent back to Cut, Look, Sound or Check; a failed check says which of them it belongs to' {
    $r = Invoke-SendBack $sbMeta $sbClip 'story' 'x' '' $false; Equal $r.Ok 'False'; if ($r.Said -notmatch 'Cut, Look, Sound or Check') { throw $r.Said }
    $ck = New-StCheck 'needs a look'; Equal (Get-SendBackSuggestion $ck).Stage 'look'
    $ck.checks[0].result = 'pass'; $ck.checks[1].result = 'fail'; Equal (Get-SendBackSuggestion $ck).Stage 'sound'
    $ck.checks[0].id = 'song-first'; $ck.checks[0].result = 'fail'; Equal (Get-SendBackSuggestion $ck).Stage 'cut'
    foreach ($id in 'cut', 'look', 'sound', 'check') { if (-not (Get-SendBackHelp $id)) { throw "nothing is said about $id" } } }
Check 'the Stages page offers the door: a stage, a note, Send it back, and Pass it anyway where Check stopped the clip' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Stages.ps1')); foreach ($need in 'x:Name="SendNote"', 'x:Name="SendButton"', 'x:Name="PassButton"', 'Send-Back\.ps1', 'Set-ClipPostAnyway \$mf', 'Get-SendBackSuggestion') { if ($t -notmatch $need) { throw "the page has no $need" } }
    if ($t -match 'Not built yet: sending a clip back') { throw 'the page still says send back is not built' } }
if (-not $b2CanMake -or -not (Get-Command New-CheckClip -ErrorAction SilentlyContinue)) { Skip 'sending a made clip back to Sound and to Check: ffmpeg was not found' }
else {
    Check 'sent back to Sound, a finished clip is levelled again and checked again; sent back to Check, checked again' {
        $f = New-CheckClip 'sendback' 'testsrc=s=270x480:r=30:d=6' 'sine=f=300:r=48000:d=6,volume=0.3' $plainMeta; $d = Split-Path (Split-Path $f -Parent) -Parent; $mf = Join-Path $d 'clips.json'; $cb = 'sendback highlight 01 at 0-01-40'
        $w = Get-Measured $f; if ([Math]::Abs($w.I + 14) -lt 2) { throw "the made-up clip was already at $($w.I) LUFS" }
        $r = Invoke-SendBack $mf $cb 'sound' 'the level sounds low'; Equal $r.Ok 'True'; $m = Get-Measured $f; if ([Math]::Abs($m.I + 14) -gt 0.5) { throw "after Sound it is at $($m.I) LUFS: $($r.Said)" }
        $e = Read-StageMeta $mf $cb; Equal $e.check_fill.result 'passed'; if ([Math]::Abs([double]$e.level_fill.after.lufs + 14) -gt 0.5) { throw "the level on record is $($e.level_fill.after.lufs)" }; Equal $e.sendBack.state 'done'; Equal $e.stages.sound.state 'done'
        if (@($e.history | Where-Object { $_.key -eq 'sentback:sound' -and $_.who -eq 'you' -and $_.why -match 'the level sounds low' }).Count -ne 1) { throw 'the note is not in the history' }
        $r = Invoke-SendBack $mf $cb 'check' ''; Equal $r.Ok 'True'; if ($r.Said -notmatch 'checked again: passed all \d+ checks') { throw $r.Said }
        Equal @(Get-ChildItem -LiteralPath (Join-Path $d 'Earlier') -Directory).Count 2 }
}

Write-Output 'A run that waits after Story, and keeping a moment the rules held back:'
Check 'the setting says where a run waits: after Story, before Post (when nothing is chosen), or never' {
    $old = $script:SettingsFile; $f = Join-Path $b2 'waits.json'
    try { foreach ($case in @(@('{"runWaits":"story"}', 'story'), @('{"runWaits":"Never"}', 'never'), @('{"runWaits":"post"}', 'post'), @('{}', 'post'), @('{"runWaits":"sometimes"}', 'post'))) { [IO.File]::WriteAllText($f, $case[0]); $script:SettingsFile = $f; Equal (Get-RunWaits) $case[1] } } finally { $script:SettingsFile = $old }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1')); foreach ($need in 'x:Name="WaitStory"', 'x:Name="WaitPost"', 'x:Name="WaitNever"', '\$out\.runWaits = ') { if ($t -notmatch $need) { throw "Settings has no $need" } } }
Check 'a run that never waits puts only the clips that passed their check in the post queue, and the record says the run did it' {
    $nv = Join-Path $b2 'never\recs'; $nd = Join-Path $nv 'Highlights\2031-06-07 08-09-10'; New-Item -ItemType Directory -Force (Join-Path $nd 'Formatted') | Out-Null; $nm = Join-Path $nd 'clips.json'
    $good = 'N highlight 01 at 0-01-00'; $bad = 'N highlight 02 at 0-02-00'
    [IO.File]::WriteAllText($nm, (ConvertTo-Json @((Add-StVersion (New-StClip $good 'Good one') 'hook' 'passed' 'Good one'), (Add-StVersion (New-StClip $bad 'Bad one') 'hook' 'needs a look' 'Bad one')) -Depth 9))
    foreach ($n in $good, $bad) { [IO.File]::WriteAllText((Join-Path $nd "Formatted\$n hook 9x16.mp4"), "the clip $n") }
    $oldR = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $nv
    try { Equal (Save-RecordingToPost $nd) 1; $posted = Get-PostedFolder; Equal ([IO.File]::ReadAllText((Join-Path $posted 'Good one (Hook cut).mp4'))) "the clip $good"; Equal @(Get-ChildItem -LiteralPath $posted -Filter *.mp4).Count 1; Equal (Save-RecordingToPost $nd) 0 } finally { $env:CLIPSTUDIO_RECORDINGS = $oldR }
    $e = Read-StageMeta $nm $good; Equal $e.status 'saved'; Equal $e.savedBy 'the run'; Equal $e.stages.post.state 'done'; Equal $e.stages.post.by 'the rules'; if (@($e.history | Where-Object { $_.stage -eq 'post' -and $_.who -eq 'the rules' -and $_.what -match 'by the run' }).Count -ne 1) { throw 'the history does not say the run did it' }
    $e = Read-StageMeta $nm $bad; if ([string]$e.status -eq 'saved') { throw 'a clip that failed its check was put in the queue' } }
Check 'the finder can stop after Story, carry on from Cut, and keep one held-back moment; one-click runs are as they were' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); foreach ($need in '\[switch\]\$StopAfterStory', '\[switch\]\$FromCut', '\[string\]\$KeepHeld', 'if \(-not \$resume\) \{', '\$stopAtStory = \(\$runWaits -eq ''story'' -and -not \$resume', 'if \(-not \$appendOnly -and \(Test-Path \$outDir\)\)') { if ($t -notmatch $need) { throw "Find-Highlights.ps1 has no: $need" } }
    foreach ($bad in 'Invoke-MomentJudge', 'Invoke-ClaudePicker') { $at = $t.IndexOf('# ---------- carrying on from Story'); $to = $t.IndexOf('# ---------- 4. Cut the clips'); if ($t.Substring($at, $to - $at) -match $bad) { throw "carrying on from Story asks the AI ($bad)" } } }
$wOk = $false; try { $wOk = [bool]($b2CanMake -and $urRec -and (Test-Path -LiteralPath $urRec) -and $undFile -and (Test-Path -LiteralPath $undFile) -and (Get-Command Run-Script -ErrorAction SilentlyContinue)) } catch { $wOk = $false }
if (-not $wOk) { Skip 'a run that stops after Story and carries on (the made-up reaction recording was not made on this PC)' }
else {
    $wDir = Split-Path $undFile -Parent; $wRaw = Get-Content -LiteralPath $undFile -Raw -Encoding UTF8 | ConvertFrom-Json; $wSet = $(if ([string]$wRaw.asked -match 'screen=True') { $urSet } else { $urSetBlind })
    $wOld = @{ r = $env:CLIPSTUDIO_RECORDINGS; b = $env:CLIP_BRAND_FILE; s = $env:CLIP_SOCIALS_FILE }; $env:CLIPSTUDIO_RECORDINGS = (Split-Path $urRec -Parent); $env:CLIP_BRAND_FILE = Join-Path $mk 'brand.json'; $env:CLIP_SOCIALS_FILE = Join-Path $mk 'socials.json'
    function Get-WFiles { return ((@(Get-ChildItem -LiteralPath $wDir -Recurse -File -Filter '*.mp4' | ForEach-Object { $_.FullName.Substring($wDir.Length) + '=' + $_.Length } | Sort-Object)) -join ';') }
    function Get-WEntries { return @((Get-Content -LiteralPath (Join-Path $wDir 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) }
    try {
        $script:wBefore = Get-WFiles; $script:wHeldAt = 20.0
        # the made-up recording has nothing the rules hold back, so one is written in by hand: talk on its own, 20 seconds in
        function New-WHeld { return [pscustomobject][ordered]@{ at = 20.0; clock = '0:20'; kind = 'talk'; nominatedBy = 'loudness'; why = 'It is talk with no song in it, so by rule it is not a clip of its own.'; about = $null; attachedTo = $null; decidedBy = 'measured' } }
        Check 'a run that waits after Story picks the moments and writes them down, and cuts nothing' {
            $o = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $wSet, '-StopAfterStory'); if ($o -notmatch 'Stopped after Story: 1 moment\(s\) picked, nothing cut') { throw "it said: $o" }
            Equal (Get-WFiles) $script:wBefore; $s = Read-StoryWaiting $wDir; if (-not $s) { throw 'nothing was written down' }; Equal @($s.highlights).Count 1; if (@($s.highlights[0].Moment.pieces).Count -lt 2) { throw 'the moment has no pieces' }; Equal $s.momentBy 'the plain rules'
            if ($null -eq $s.PSObject.Properties['held']) { throw 'the held-back list is not written down' } }
        Check 'the Stages page shows it waiting: Story needs you, Cut has not run, and it says what to do' {
            $r = Get-RecordingStages $wDir; Equal $r.IsWaiting 'True'; Equal @($r.Waiting).Count 1; Equal $r.Rail.story.state 'needs you'; Equal $r.Rail.cut.state 'not done yet'; Equal $r.RecordingFile $urRec
            $n = @($r.Needs | Where-Object { $_.Kind -eq 'story' }); Equal $n.Count 1; if ($n[0].Text -notmatch 'Hand on to the Editor') { throw $n[0].Text } }
        Check 'your calls on a waiting run are kept: hold a picked moment back, and keep it again' {
            Equal (Set-StoryWaitingChoice $wDir 1 'held') 'True'; Equal (Set-StoryWaitingChoice $wDir 1 'held') 'False'; Equal @(Get-StoryWaitingMoments (Read-StoryWaiting $wDir))[0].HeldByYou 'True'
            Equal (Set-StoryWaitingChoice $wDir 1 'kept') 'True'; Equal @(Get-StoryWaitingMoments (Read-StoryWaiting $wDir))[0].HeldByYou 'False' }
        Check '"Do the rest for me" carries on from Cut: the clip is cut from what was written down, the earlier clips are set aside, the waiting run is gone' {
            $asideBefore = @(Get-ChildItem -LiteralPath (Join-Path $wDir 'Earlier') -Directory -ErrorAction SilentlyContinue).Count
            $o = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $wSet, '-FromCut', '-NoFormat'); if ($o -notmatch 'Done: 1 highlights') { throw "it said: $o" }
            if (Test-Path -LiteralPath (Join-Path $wDir 'story.json')) { throw 'the waiting run is still on record' }; Equal @(Get-ChildItem -LiteralPath (Join-Path $wDir 'Earlier') -Directory).Count ($asideBefore + 1)
            $e = @(Get-WEntries); Equal $e.Count 1; if (-not $e[0].moment -or @($e[0].moment.pieces).Count -lt 2) { throw 'the clip has no moment' }; Equal $e[0].stages.cut.state 'done'; if (-not (Test-Path -LiteralPath (Join-Path $wDir "$($e[0].clip).mp4"))) { throw 'the found clip was not cut' }
            Equal (Get-RecordingStages $wDir).IsWaiting 'False' }
        Check 'carrying on when no run is waiting changes nothing and says so' {
            $n = Get-WFiles; $threw = $false; try { [void](Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $wSet, '-FromCut', '-NoFormat')) } catch { $threw = $true }; if (-not $threw) { throw 'it ran' }; Equal (Get-WFiles) $n }
        Check 'after a run, a moment the rules held back is kept by you: the finder cuts it, nothing is set aside, and its history says you' {
            $asideBefore = @(Get-ChildItem -LiteralPath (Join-Path $wDir 'Earlier') -Directory).Count; $first = @(Get-WEntries)[0].clip
            $mj = Get-Content -LiteralPath (Join-Path $wDir 'moments.json') -Raw -Encoding UTF8 | ConvertFrom-Json; $mj.heldBack = @(@($mj.heldBack | ForEach-Object { $_ } | Where-Object { $_ }) + (New-WHeld)); [IO.File]::WriteAllText((Join-Path $wDir 'moments.json'), ($mj | ConvertTo-Json -Depth 9))
            $o = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $wSet, '-KeepHeld', $script:wHeldAt.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture), '-NoFormat'); if ($o -notmatch 'Done: 1 highlights') { throw "it said: $o" }
            Equal @(Get-ChildItem -LiteralPath (Join-Path $wDir 'Earlier') -Directory).Count $asideBefore; $e = @(Get-WEntries); Equal $e.Count 2; Equal $e[0].clip $first
            $k = $e | Where-Object { $_.PSObject.Properties['keptOver'] }; Equal @($k).Count 1; Equal $k.keptOver.by 'you'; Equal $k.source 'you'; if ($k.clip -notmatch ' highlight 02 at ') { throw "it is named $($k.clip)" }; if (-not (Test-Path -LiteralPath (Join-Path $wDir "$($k.clip).mp4"))) { throw 'it was not cut' }
            Equal $k.stages.story.by 'you'; if ($k.stages.story.line -notmatch '^Kept by you') { throw $k.stages.story.line }
            if (@($k.history | Where-Object { $_.stage -eq 'story' -and $_.who -eq 'you' -and $_.what -eq 'Kept this moment, though the rules had held it back.' -and $_.why -match '^The rule had said: ' }).Count -ne 1) { throw 'the history does not say it was you, with what the rule had said' }
            $j = Get-Content -LiteralPath (Join-Path $wDir 'moments.json') -Raw -Encoding UTF8 | ConvertFrom-Json; if (@($j.heldBack | Where-Object { [Math]::Abs([double]$_.at - $script:wHeldAt) -lt 0.3 }).Count) { throw 'it is still listed as held back' } }
        Check 'a held-back moment kept while the run waits is cut with the rest, as you' {
            $o = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $wSet, '-StopAfterStory'); if ($o -notmatch 'Stopped after Story') { throw "it said: $o" }
            $sj = Read-StoryWaiting $wDir; $sj.held = @(@($sj.held | ForEach-Object { $_ } | Where-Object { $_ }) + (New-WHeld)); Save-StoryWaiting $wDir $sj
            $at = 20.0; Equal (Set-StoryHeldKeep $wDir $at $true) 'True'; Equal (Get-RecordingStages $wDir).Rail.story.head '2 moments waiting for your yes'
            $o = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $wSet, '-FromCut', '-NoFormat'); if ($o -notmatch 'Done: 2 highlights') { throw "it said: $o" }
            $e = @(Get-WEntries); Equal $e.Count 2; Equal @($e | Where-Object { $_.PSObject.Properties['keptOver'] -and $_.stages.story.by -eq 'you' }).Count 1; Equal @($e | Where-Object { -not $_.PSObject.Properties['keptOver'] -and $_.stages.story.by -eq 'the rules' }).Count 1 }
    } finally { $env:CLIPSTUDIO_RECORDINGS = $wOld.r; $env:CLIP_BRAND_FILE = $wOld.b; $env:CLIP_SOCIALS_FILE = $wOld.s }
}

Write-Output 'A missing headline needs you on a Reactions clip only:'
Check 'a clip of a recording that was not understood first (gameplay) is not stopped at Look for having no headline; a Reactions clip still is' {
    $r = Get-ClipStageRecord (Add-StVersion (New-StClip 'G highlight 01 at 0-03-58' '') 'gameplay' 'passed' '') $null; Equal $r.stages.look.state 'done'; if ($r.stages.look.line -notmatch 'no headline') { throw $r.stages.look.line }
    $r = Get-ClipStageRecord (Add-StVersion (New-StClip 'R highlight 01 at 0-03-58' '') 'gameplay' 'passed' '') $stU; Equal $r.stages.look.state 'needs you' }
