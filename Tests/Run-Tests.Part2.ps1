# More of Clip Studio's own checks. Run-Tests.ps1 runs this file near its end (it is not run by itself): it uses that
# file's Check and Equal, its temp folder ($tmp), and the made-up recordings and helpers it has built by then.
# Nothing here asks DaVinci Resolve anything, starts it, or goes anywhere but this PC.
# ASCII-only source.

. (Join-Path $root 'Resolve-Timeline.ps1')
# words with their own times: 'text|seconds of silence after it' pieces, said one after another from $at
function New-SaidWords([double]$at, [string[]]$parts) {
    $o = @()
    foreach ($part in $parts) { $bits = $part -split '\|'; $gap = 0.05; if ($bits.Count -gt 1) { $gap = [double]$bits[1] }
        $ws = @($bits[0] -split ' ' | Where-Object { $_ }); for ($i = 0; $i -lt $ws.Count; $i++) { $o += [pscustomobject]@{ s = [Math]::Round($at, 2); e = [Math]::Round($at + 0.3, 2); w = $ws[$i]; song = 0; out = ''; by = '' }; $at += 0.3 + $(if ($i -eq $ws.Count - 1) { $gap } else { 0.05 }) } }
    return $o
}
function Get-KeptText($ws) { return ((@($ws | Where-Object { -not $_.out } | ForEach-Object { $_.w })) -join ' ') }

Write-Output 'The Hook cut of a Reactions clip opens on the song, never on talk about it:'
$sungP = @(New-MomentWords 62.0 'la la love is here tonight') + @(New-MomentWords 80.0 'take me higher than before') + @(New-MomentWords 94.0 'one more time for the road')
$overP = @(New-MomentWords 96.6 'wow that was outstanding honestly')
$bagP = @('la', 'love', 'is', 'here', 'tonight', 'one', 'more', 'time', 'for', 'the', 'road', 'take', 'me', 'higher', 'than', 'before')
Check 'with too few lyric lines read to tell whose words they are, the tease is a stretch of the song where nothing at all is heard' {
    $u = New-MomentU $afterM $sungP 'mixed' $overP; $r = Find-SongOnlyStretch $u @($u.songs)[0] 60.0 100.0 2.2 @()
    if ($null -eq $r.Start) { throw $r.Said }; if ($r.End -gt 93.86 -or $r.Start -lt 81.9) { throw "it is $($r.Start) to $($r.End)" }; Equal ([Math]::Round($r.End - $r.Start, 1)) 2.2 }
Check 'with the lyric lines read, a sung line may be in the tease but the talk over the last bars may not ("that was outstanding")' {
    $u = New-MomentU $afterM $sungP 'mixed' $overP; $r = Find-SongOnlyStretch $u @($u.songs)[0] 60.0 100.0 2.2 $bagP
    if ($null -eq $r.Start) { throw $r.Said }; if ($r.End -gt 96.46) { throw "it runs into the talk: $($r.Start) to $($r.End)" }; if ($r.Start -lt 93.0) { throw "it is not the latest stretch: $($r.Start)" } }
Check 'from the microphone''s own track every word is talk; and when they talk over all of it there is no tease, with the reason' {
    $u = New-MomentU $afterM $sungP 'mic' $overP; $r = Find-SongOnlyStretch $u @($u.songs)[0] 93.0 100.0 2.2 $bagP; if ($null -ne $r.Start) { throw "a tease at $($r.Start) over the sung line, which on the mic track is their own" }; if ($r.Said -notmatch 'you talk over every stretch') { throw $r.Said }
    $u = New-MomentU $afterM $sungP 'mixed' (@(New-MomentWords 90.0 'this is the best part right here I am telling you nobody does it like this wow that was outstanding honestly yes and it keeps on going just like that') ); $r = Find-SongOnlyStretch $u @($u.songs)[0] 92.0 100.0 2.2 $bagP
    if ($null -ne $r.Start) { throw "a tease at $($r.Start)" }; if ($r.Said -notmatch 'not the song''s') { throw $r.Said } }
Check 'it fails closed: with the words of the recording not heard there is no tease' {
    $u = New-MomentU $afterM $sungP 'mixed' $overP; $u.transcript.phrases = @(); $u.transcript.words = @(); $r = Find-SongOnlyStretch $u @($u.songs)[0] 60.0 100.0 2.2 $bagP; if ($null -ne $r.Start) { throw 'a tease was found' }; if ($r.Said -notmatch 'were not heard') { throw $r.Said } }
Check 'the clip maker asks for that stretch on a Reactions clip, and makes the Hook cut without a tease when there is none' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    foreach ($need in 'if \(\$tease -and \$rx\) \{', 'Find-SongOnlyStretch \$rx\.U \$rx\.Song', 'else \{ \$tease = \$false; \$T0 = 0\.0; Write-Log', 'never opens on talk about a song not yet heard') { if ($t -notmatch $need) { throw "the clip maker no longer has: $need" } } }

Write-Output 'The plain rules tighten what is said after the song:'
Check '"like I said" and its close kin point at talk the viewer never saw' {
    foreach ($line in 'it was great like I said the drums hit hard', 'and as I was saying the verse is strong', 'like we talked about the bridge is the best', 'I already said this one is my favourite', 'I told you this album was good', 'like I keep saying he can sing', 'I said it before this is the one') {
        if (-not @(Find-MomentBackRefs (New-SaidWords 10.0 @($line))).Count) { throw "not caught: $line" } }
    foreach ($line in 'I said wow when that came on', 'she can really sing like that', 'you know what I like about it') { if (@(Find-MomentBackRefs (New-SaidWords 10.0 @($line))).Count) { throw "caught, and it points at nothing: $line" } } }
Check 'a start that is given up goes ("I was I didn''t expect"), and so does the filler before it when a cut falls there anyway' {
    $ws = New-SaidWords 100.3 @('Okay|0.5', 'I was|0.4', 'I didn''t expect that type of a song on this album.'); $f = @(Find-MomentLooseTalk $ws)
    Equal (Get-KeptText $ws) 'I didn''t expect that type of a song on this album.'; if (-not @($f | Where-Object { $_.Why -match 'a start that was given up \("I was"\)' }).Count) { throw 'no reason names the start given up' }; if (-not @($f | Where-Object { $_.Why -match 'a filler at the start of a sentence \("Okay"\)' }).Count) { throw 'no reason names the filler' } }
Check 'the same three words coming round again after a try that hangs: everything before the second try goes' {
    $ws = New-SaidWords 100.3 @('And it has very I really love like it has very intentional writing throughout.'); [void]@(Find-MomentLooseTalk $ws); Equal (Get-KeptText $ws) 'And it has very intentional writing throughout.' }
Check 'what is not loose talk is left alone: "I think I like it", a list said twice, a doubled word for weight, a filler word mid-sentence' {
    foreach ($line in 'I think I like it a lot honestly.', 'I love the verse I love the chorus too.', 'That was very very good to me.', 'It was so good and well made too.') { $ws = New-SaidWords 100.3 @($line); [void]@(Find-MomentLooseTalk $ws); Equal (Get-KeptText $ws) $line } }
Check 'a stutter loses its first word, "um" goes anywhere, and a thought that trails off before a long pause loses its last words' {
    $ws = New-SaidWords 100.3 @('I I guess he found this tone um later on like the second album at the|1.8', 'And that is why it works.'); $f = @(Find-MomentLooseTalk $ws)
    Equal (Get-KeptText $ws) 'I guess he found this tone later on like the second album And that is why it works.'; foreach ($need in 'a stutter \("I I"\)', 'a filler \("um"\)', 'the sentence trails off \("at the"\)') { if (-not @($f | Where-Object { $_.Why -match $need }).Count) { throw "no reason says: $need" } } }
Check 'a filler where a sentence starts is only cut where a cut falls anyway, and never when under three words would be left' {
    $ws = New-SaidWords 100.3 @('That was great.', 'So it has a big chorus.'); [void]@(Find-MomentLooseTalk $ws); Equal (Get-KeptText $ws) 'That was great. So it has a big chorus.'
    $ws = New-SaidWords 100.3 @('That was great.|1.2', 'So it has a big chorus.'); [void]@(Find-MomentLooseTalk $ws); Equal (Get-KeptText $ws) 'That was great. it has a big chorus.'
    $ws = New-SaidWords 100.3 @('Okay so good.|1.2', 'Yeah for sure.'); [void]@(Find-MomentLooseTalk $ws); Equal (Get-KeptText $ws) 'Okay so good. Yeah for sure.' }
$longT = @(New-SaidWords 100.4 @('I did not expect that kind of song this early|1.2', 'I guess he found this tone on the second album when he was touring a lot more|1.3', 'this whole verse sounds like the one from the old record that I love|1.4', 'it has very careful writing and it is sung so well the whole way through|1.2', 'and it means a lot to me so that one is very good.|3.0', 'What is next then.')) | ForEach-Object { [pscustomobject]@{ s = $_.s; e = $_.e; w = $_.w; song = 0 } }
Check 'the cap (now a third of the song there is, 10 s for a 30 s song part, it was 20 s): talk that runs past it keeps the first thing said and the sentence it ends on; thoughts between are kept from the end backwards while they fit' {
    $u = New-MomentU $longT; $u.songs[0].parts[0].start = 70.0; $m = @((Get-ReactionMoments $u $null 200 45).Moments)[0]; $w = [string]$m.after.words
    if ($w -notmatch '^I did not expect that kind of song this early') { throw "it opens on: $w" }; if ($w -notmatch 'so that one is very good\.$') { throw "it ends on: $w" }; if (-not $m.after.endsOnSentence) { throw 'it no longer ends on a sentence end' }
    if ($w -match 'second album') { throw 'the earliest thought of the middle was kept' }
    $c = @($m.cuts | Where-Object { $_.why -match 'left out to keep what is said after the song to about 10 s \(a quarter of the clip\)' }); Equal $c.Count 1; if ($c[0].words -notmatch 'second album') { throw "the cut does not say what went: $($c[0].words)" }; Equal $c[0].by 'measured'
    if (-not @($m.notes | Where-Object { $_ -match 'thought\(s\) from the middle' -and $_ -match 'Nobody judged which words matter most' }).Count) { throw 'no note says so' }
    $talk = [double]$m.length - [double]$m.songSeconds; if ($talk -gt 15) { throw "the talk kept is $talk s" }; if ([double]$m.songShare -lt 0.6 -or [double]$m.songShare -gt 0.85) { throw "the song is $($m.songSeconds) s of $($m.length) s" } }
Check 'the cap never cuts inside a thought: one long unbroken thought is kept whole, and the clip says the words ran long' {
    $one = @(New-SaidWords 100.4 @(((1..70 | ForEach-Object { 'word' }) -join ' ') + ' end.')) | ForEach-Object { [pscustomobject]@{ s = $_.s; e = $_.e; w = $_.w; song = 0 } }
    $m = @((Get-ReactionMoments (New-MomentU $one) $null 200 45).Moments)[0]; Equal @($m.cuts).Count 0; Equal @(([string]$m.after.words) -split ' ').Count 71; if (-not @($m.notes | Where-Object { $_ -match 'one unbroken thought' }).Count) { throw 'no note' } }
Check 'the AI''s choice of words is not tightened by these rules (they are for the plain rules only)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Reaction-Moments.ps1')); if ($t -notmatch 'if \(-not \$ask\) \{\s+\[void\]@\(Find-MomentLooseTalk \$ws\)[\s\S]*?\$capSaid = Set-MomentTalkCap \$ws \$capTalk') { throw 'the tightening is no longer only for the plain rules' } }
$looseU = { New-MomentU (@(New-SaidWords 100.4 @('That was a really great song honestly.|0.3', 'I was|0.3', 'I did not see that coming at all.|3.0', 'What is next.')) | ForEach-Object { [pscustomobject]@{ s = $_.s; e = $_.e; w = $_.w; song = 0 } }) }
Check 'loose talk is cut only on quiet: where the talk does not stop, the words stay in and the clip says why' {
    $m = @((Get-ReactionMoments (& $looseU) $null 200 45).Moments)[0]; $c = @($m.cuts | Where-Object { $_.kind -eq 'loose' }); Equal $c.Count 1; Equal $c[0].words 'I was'
    $lv = New-TestLevels $m 90 115; [void](Set-MomentCutPoints $m $lv 90); Equal @($m.cuts | Where-Object { $_.kind -eq 'loose' }).Count 1; Equal $m.cutsOnSound 0; if ($m.after.words -match 'honestly\. I was I did') { throw 'the words were cut but are still listed' }
    $m = @((Get-ReactionMoments (& $looseU) $null 200 45).Moments)[0]; $lv = New-TestLevels $m 90 115 -20.0 -21.0; [void](Set-MomentCutPoints $m $lv 90)
    Equal @($m.cuts | Where-Object { $_.kind -eq 'loose' }).Count 0; if ($m.after.words -notmatch 'honestly\. I was I did not see') { throw "the words kept are: $($m.after.words)" }; if (-not @($m.notes | Where-Object { $_ -match '"I was" at .* was NOT cut' -and $_ -match 'the join would have been heard' }).Count) { throw 'no note says why' } }

Write-Output 'Open in DaVinci Resolve:'
Check 'times are whole frames, written as fractions of a second (29.97 frames a second too)' {
    Equal (ConvertTo-TimelineFrame 238.33 30 1) 7150; Equal (ConvertTo-TimelineFrame 10.0 30000 1001) 300; Equal (Format-TimelineTime 7150 30 1) '715/3s'; Equal (Format-TimelineTime 1 30000 1001) '1001/30000s'; Equal (Format-TimelineTime 300 30000 1001) '1001/100s'; Equal (Format-TimelineTime 0 30 1) '0s'; Equal (Format-TimelineTime 60 30 1) '2s' }
Check 'a path becomes an address a timeline file can carry, and comes back the same' {
    $p = 'D:\My Videos\1 Raw #2\2026-01-02 03-04-05 (take 1).mkv'; $u = ConvertTo-FileUrl $p; Equal $u 'file:///D:/My%20Videos/1%20Raw%20%232/2026-01-02%2003-04-05%20(take%201).mkv'; Equal (ConvertFrom-FileUrl $u) $p }
$metaR = [pscustomobject]@{ clip = 'x'; recStart = 5.0; recLength = 12.0
    moment = [pscustomobject]@{ pieces = @([pscustomobject]@{ start = 6.03; end = 9.52; what = 'the song, then your words'; why = 'the last of the song' }, [pscustomobject]@{ start = 11.21; end = 14.0; what = 'your words'; why = 'what is said after it lands' })
                                cuts = @([pscustomobject]@{ start = 9.52; end = 11.21; why = 'a pause of 1.7 s with nothing said'; words = '' }) }
    map_fill = [pscustomobject]@{ s0 = 1.03; e = 9.0; T0 = 2.0; open = 6.5; cuts = @([pscustomobject]@{ from = 4.52; to = 6.21 }) } }
Check 'a found clip''s pieces are the pieces of its moment; a finished version''s are what it shows, its opening first' {
    $p = @(Get-TimelinePieces $metaR '' 5.0 12.0); Equal $p.Count 2; Equal ([Math]::Round($p[0].A, 2)) 1.03; Equal ([Math]::Round($p[0].B, 2)) 4.52; Equal ([Math]::Round($p[1].A, 2)) 6.21; Equal $p[1].What 'your words'; if ($p[1].CutBefore -notmatch 'a pause of 1\.7 s with nothing said \(1\.7 s left out\)') { throw $p[1].CutBefore }
    $p = @(Get-TimelinePieces $metaR 'fill' 5.0 12.0); Equal $p.Count 3; Equal $p[0].What 'the opening'; Equal $p[0].A 6.5; Equal $p[0].B 8.5; Equal $p[1].What 'the song, then your words'; Equal $p[2].What 'your words'; Equal ([Math]::Round($p[2].B, 2)) 9
    $p = @(Get-TimelinePieces ([pscustomobject]@{ clip = 'y' }) '' $null 20.0); Equal $p.Count 1; Equal $p[0].B 20 }
Check 'Resolve is only ever asked through its own helper, by a Python that is there; with no scripting files there is no way in and none is made up' {
    $info = [pscustomobject]@{ Installed = $true; Api = $true; Python = 'C:\somewhere\ResolvePython.exe'; Running = $true }; $c = Get-ResolveImportCall 'D:\a b\t.fcpxml' 'name' $info
    Equal $c.Exe 'C:\somewhere\ResolvePython.exe'; Equal $c.Args[0] (Join-Path $root 'helpers\resolve_import.py'); Equal $c.Args[1] 'D:\a b\t.fcpxml'; if (-not $c.Env.RESOLVE_SCRIPT_LIB) { throw 'no library path' }
    $info.Api = $false; if ($null -ne (Get-ResolveImportCall 'x' 'y' $info)) { throw 'a call was made up' } }
Check 'nothing here can start, close or quit Resolve, delete or save over anything in it, or send anything off the PC (round 2 may make a project and a timeline in a Resolve he opened)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Resolve-Timeline.ps1')); foreach ($bad in 'Start-Process', 'Stop-Process', '\.Kill\(\)\s*\}\s*catch[^\n]*Resolve\.exe', 'Invoke-WebRequest', 'Invoke-RestMethod', 'http://', 'https://') { if ($t -match $bad) { throw "Resolve-Timeline.ps1 has: $bad" } }
    $h = [IO.File]::ReadAllText((Join-Path $root 'helpers\resolve_import.py')); foreach ($bad in 'subprocess', 'os\.system', 'Popen', 'urllib', 'requests', 'socket', 'Quit\(', 'SaveProject', 'CloseProject', 'DeleteProject', 'DeleteTimelines', 'DeleteClips', 'Resolve\.exe') { if ($h -match $bad) { throw "the helper has: $bad" } }
    if ($h -notmatch 'ImportTimelineFromFile') { throw 'the helper does not import a timeline' } }
Check 'Made clips has the button, and the page says what is not carried over' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Library.ps1')); foreach ($need in 'x:Name="ResolveButton"', 'Content="Open in Resolve"', 'are not carried over', 'New-ClipTimelineBuild \$MetaFile \$Base \$Layout \$via', "Start-ResolveJob 'open'", "'ResolveButton'\)") { if ($t -notmatch $need) { throw "Made clips no longer has: $need" } } }
if (-not $ffT -or -not (Test-Path $probeT)) { Skip 'writing a timeline for a made-up recording and reading it back: ffmpeg and ffprobe were not found on this PC' }
else {
    $recsR = Join-Path $tmp 'resolve recs'; $recR = Join-Path $recsR '2026-03-04 05-06-07.mkv'; $dirR = Join-Path $recsR 'Highlights\2026-03-04 05-06-07'; $baseR = '2026-03-04 05-06-07 highlight 01 at 0-00-05'
    New-Item -ItemType Directory -Force (Join-Path $dirR 'Formatted') | Out-Null
    [void](Invoke-ClipFfmpeg $ffT @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=s=640x180:r=30:d=20', '-f', 'lavfi', '-i', 'sine=f=330:r=44100:d=20', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $recR))
    $foundR = Join-Path $dirR ($baseR + '.mp4'); [void](Invoke-ClipFfmpeg $ffT @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '5', '-t', '12', '-i', $recR, '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', $foundR))
    $finR = Join-Path $dirR "Formatted\$baseR fill 9x16.mp4"; [void](Invoke-ClipFfmpeg $ffT @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=s=270x480:r=30:d=8.3', '-f', 'lavfi', '-i', 'sine=f=440:r=48000:d=8.3', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $finR))
    $mR = $metaR | ConvertTo-Json -Depth 8 | ConvertFrom-Json; $mR.clip = $baseR; [IO.File]::WriteAllText((Join-Path $dirR 'clips.json'), (ConvertTo-Json @($mR) -Depth 8))
    $script:tlR = $null
    Check 'a found clip becomes a timeline of its moment''s pieces, each cut from the recording at the moment''s own times, to the frame' {
        $script:tlR = New-ResolveTimeline $foundR; if (-not $script:tlR.Ok) { throw $script:tlR.Why }; Equal $script:tlR.OnRecording 'True'; Equal $script:tlR.Footage $recR; Equal $script:tlR.Reference ''
        $r = Read-ResolveTimeline $script:tlR.Path; Equal @($r.Pieces).Count 2; Equal "$($r.RateNum)/$($r.RateDen)" '30/1'
        Equal $r.Pieces[0].In 181; Equal $r.Pieces[0].Out 286; Equal $r.Pieces[1].In 336; Equal $r.Pieces[1].Out 420      # 6.03, 9.52, 11.21 and 14.0 s of the recording at 30 frames a second
        Equal $r.Pieces[0].Place 0; Equal $r.Pieces[1].Place 105; Equal $r.Frames 189; Equal $r.Width 640; Equal $r.Height 180 }
    Check 'the file is well formed, every piece points at footage that is there, and each piece says what it is and why the stretch before it went' {
        $x = New-Object Xml.XmlDocument; $set = New-Object Xml.XmlReaderSettings; $set.DtdProcessing = [Xml.DtdProcessing]::Ignore; $rd = [Xml.XmlReader]::Create($script:tlR.Path, $set); try { $x.Load($rd) } finally { $rd.Close() }
        Equal $x.DocumentElement.GetAttribute('version') '1.9'; $first = [IO.File]::ReadAllLines($script:tlR.Path)[0..1] -join '|'; Equal $first '<?xml version="1.0" encoding="UTF-8"?>|<!DOCTYPE fcpxml>'
        $r = Read-ResolveTimeline $script:tlR.Path; foreach ($p in $r.Pieces) { if (-not (Test-Path -LiteralPath $p.Src)) { throw "not there: $($p.Src)" }; Equal $p.Src $recR }
        if ($r.Pieces[0].Markers[0] -notmatch '^01 the song, then your words: the last of the song') { throw $r.Pieces[0].Markers[0] }; if (-not @($r.Pieces[1].Markers | Where-Object { $_ -match '^Cut before this piece: a pause of 1\.7 s' }).Count) { throw 'the cut is not noted' }
        if ($script:tlR.Said -notmatch 'Not carried over: captions, the player bar, the headline') { throw 'it does not say what is not carried over' } }
    Check 'a finished clip becomes the pieces it shows (its opening first) with the finished clip above them as the reference, picture only, on a timeline of its own shape' {
        $t = New-ResolveTimeline $finR; if (-not $t.Ok) { throw $t.Why }; Equal $t.Path ([IO.Path]::ChangeExtension($finR, '.fcpxml')); $r = Read-ResolveTimeline $t.Path; Equal @($r.Pieces).Count 3
        Equal $r.Pieces[0].In 345; Equal $r.Pieces[0].Out 405; Equal $r.Pieces[1].In 181; Equal $r.Pieces[1].Out 286; Equal $r.Pieces[2].In 336; Equal $r.Pieces[2].Out 420; Equal $r.Frames 249
        Equal $r.Width 270; Equal $r.Height 480; if (-not $r.Reference) { throw 'no reference' }; Equal $r.Reference.Src $finR; Equal $r.Reference.Lane 1; Equal $r.Reference.Sound 'False'; Equal $r.Reference.At 0; Equal $r.Reference.Frames 249 }
    Check 'with Resolve not asked, the file is written and the page is told how to bring it in by hand' {
        $o = Open-InResolve $finR -FileOnly; Equal $o.Ok 'True'; Equal $o.Imported 'False'; Equal $o.Show 'True'; if ($o.Said -notmatch 'File > Import > Timeline') { throw $o.Said }; if (-not (Test-Path -LiteralPath $o.Path)) { throw 'no file' } }
    Check 'with the recording gone the pieces are cut from the found clip, and the answer says so; with both gone there is no timeline and the reason is given' {
        Rename-Item -LiteralPath $recR -NewName 'gone.bin'; try {
            $t = New-ResolveTimeline $foundR; if (-not $t.Ok) { throw $t.Why }; Equal $t.OnRecording 'False'; Equal $t.Footage $foundR; $r = Read-ResolveTimeline $t.Path; Equal $r.Pieces[0].In 31; Equal $r.Pieces[0].Out 136; if ($t.Said -notmatch 'recording is not on this PC any more') { throw $t.Said }
            Rename-Item -LiteralPath $foundR -NewName 'gone2.bin'; $t = New-ResolveTimeline $finR; Equal $t.Ok 'False'; if ($t.Why -notmatch 'no footage to put on a timeline') { throw $t.Why }
        } finally { if (Test-Path -LiteralPath (Join-Path $dirR 'gone2.bin')) { Rename-Item -LiteralPath (Join-Path $dirR 'gone2.bin') -NewName ($baseR + '.mp4') }; Rename-Item -LiteralPath (Join-Path $recsR 'gone.bin') -NewName '2026-03-04 05-06-07.mkv' } }
}

Write-Output 'A Reactions clip is checked for the song in its first 3 seconds:'
if (-not $ffT -or -not (Test-Path $probeT) -or -not $script:rxClip) { Skip 'checking a made-up finished clip for the song in its first 3 seconds: ffmpeg and ffprobe were not found on this PC' }
else {
    Check 'a clip that opens on the song passes: by the recording''s clock, by its sound, and with none of the creator''s words in the opening' {
        Set-CheckNotes $script:rxClip (New-CheckMeta) (New-CheckU); $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'song-first'; Equal $c.result 'pass'; if ($c.value -notmatch '^the song plays for 3\.0 s of the first 3 s by the recording''s clock; music heard by sound in [23] of the first 3 seconds; none of your own words') { throw $c.value } }
    Check 'a version that opens on a tease of talk fails: the verdict comes after the song' {
        $m = New-CheckMeta; $m.map_fill = [pscustomobject]@{ s0 = 0.0; e = 23.8; T0 = 2.2; cuts = @(); open = 22.0 }; Set-CheckNotes $script:rxClip $m (New-CheckU)
        $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'song-first'; Equal $c.result 'fail'; if ($c.said -notmatch 'not heard in the first 3 seconds|opens on your words') { throw $c.said } }
    Check 'a clip that opens on the creator''s own words over the song fails, and names the words' {
        $u = New-CheckU 100.0 112.0 (@(New-MomentWords 100.3 'that was so good honestly') + @($rxWords)); $u.transcript.track = 'mic'; Set-CheckNotes $script:rxClip (New-CheckMeta) $u
        $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'song-first'; Equal $c.result 'fail'; if ($c.said -notmatch 'opens on your words \("that was so good honestly"\) before the song has been heard on its own') { throw $c.said } }
    Check 'a "song" in the first 3 seconds that cannot be heard as music fails, and with the words not heard it is "not checked": it fails closed' {
        $nm = New-CheckClip 'nomusic' 'testsrc=s=270x480:r=30:d=8' "aevalsrc='(random(0)*2-1)*0.3*if(lt(mod(t,0.6),0.35),1,0.02)':s=48000:d=8" (New-CheckMeta 0 8) (New-CheckU 100 106)
        $c = Get-CheckOf (Test-FinishedClip $nm -NoSave) 'song-first'; Equal $c.result 'fail'; if ($c.said -notmatch 'could not be heard as music') { throw "$($c.said) | $($c.value)" }
        $u = New-CheckU; $u.transcript.words = @(); Set-CheckNotes $script:rxClip (New-CheckMeta) $u; $c = Get-CheckOf (Test-FinishedClip $script:rxClip -NoSave) 'song-first'; Equal $c.result 'not checked'; if ($c.said -notmatch 'words of this recording were not heard') { throw $c.said }
        Set-CheckNotes $script:rxClip (New-CheckMeta) (New-CheckU) }
}

Write-Output 'The other clip makers finish their clips the same way, and one answer for where clips are kept:'
Check 'clip notes can be started afresh through the one writer (the AI''s own cut does), leaving every other clip''s notes alone' {
    $mf = Join-Path $tmp 'replace\clips.json'; New-Item -ItemType Directory -Force (Split-Path $mf) | Out-Null
    Update-ClipMeta $mf 'a' @{ title = 'old'; check_mix = 'stale'; shots = @(1, 2) }; Update-ClipMeta $mf 'b' @{ title = 'other' }
    Update-ClipMeta $mf 'a' @{ title = 'new'; aiCut = $true } -Replace
    $all = @((Get-Content $mf -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }); Equal $all.Count 2; $a = $all | Where-Object { $_.clip -eq 'a' }
    Equal $a.title 'new'; Equal $a.aiCut 'True'; if ($a.PSObject.Properties['check_mix'] -or $a.PSObject.Properties['shots']) { throw 'what the earlier plan left is still there' }; Equal ($all | Where-Object { $_.clip -eq 'b' }).title 'other' }
Check 'the AI''s own cut and the AI''s free hand write clip notes only through that writer; the free hand and the vertical versions level and check what they make' {
    foreach ($f in 'Make-AiCut.ps1', 'Make-FreeCut.ps1', 'Convert-Vertical.ps1') { $t = [IO.File]::ReadAllText((Join-Path $root $f)); if ($t -match 'Save-TextSafe \$metaFile' -or $t -match 'WriteAllText\(\$metaFile') { throw "$f still writes clips.json itself" } }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Make-AiCut.ps1')); if ($t -notmatch 'Update-ClipMeta \$metaFile \$base \$e -Replace') { throw 'the AI''s cut does not use the writer' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Make-FreeCut.ps1')); foreach ($need in 'Update-ClipMeta \$metaFile \$base \$vals', "Complete-MadeClip \`$side \`$outFile \`$metaFile \`$base 'alt'", "Check-Clip\.ps1'\)") { if ($t -notmatch $need) { throw "the free hand no longer has: $need" } }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Vertical.ps1')); foreach ($need in 'Complete-MadeClip \$out \$final \$metaFile', 'Get-RenderTempPath \$final', "Check-Clip\.ps1'\)") { if ($t -notmatch $need) { throw "the vertical maker no longer has: $need" } } }
Check 'the tray part has no folder lookup of its own: it asks the same functions as every page' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'ClipHotkeys.ps1')); foreach ($bad in 'slobs-client\\basic\.ini', 'MyVideos', 'function Get-RecordingFolder', "'Highlights'\) 'Posted'") { if ($t -match $bad) { throw "ClipHotkeys.ps1 still has: $bad" } }
    foreach ($need in "\. \(Join-Path \`$PSScriptRoot 'Common\.ps1'\)", 'Get-ChildItem \(Get-PostedFolder\)', 'Test-Path \(Get-RecordingClipsFolder \$_\.FullName\)', '\$postedDir = Get-PostedFolder', '\$folder = Get-RecordingFolder') { if ($t -notmatch $need) { throw "ClipHotkeys.ps1 no longer has: $need" } }
    $old = $env:CLIPSTUDIO_RECORDINGS; try { $else = Join-Path $tmp 'somewhere else'; $env:CLIPSTUDIO_RECORDINGS = $else; Equal (Get-RecordingFolder) $else; Equal (Get-PostedFolder) (Join-Path $else 'Highlights\Posted'); Equal (Get-RecordingClipsFolder (Join-Path $else '2026-01-02 03-04-05.mkv')) (Join-Path $else 'Highlights\2026-01-02 03-04-05') } finally { $env:CLIPSTUDIO_RECORDINGS = $old } }
if (-not $ffT -or -not (Test-Path $probeT)) { Skip 'making a vertical version of a made-up clip, levelling it and checking it: ffmpeg and ffprobe were not found on this PC' }
else {
    $recsV = Join-Path $tmp 'vert recs'; $dirV = Join-Path $recsV 'Highlights\2026-05-06 07-08-09'; $baseV = '2026-05-06 07-08-09 highlight 01 at 0-00-05'; New-Item -ItemType Directory -Force $dirV | Out-Null
    $clipV = Join-Path $dirV ($baseV + '.mp4'); [void](Invoke-ClipFfmpeg $ffT @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=s=640x360:r=30:d=6', '-f', 'lavfi', '-i', 'sine=f=330:r=48000:d=6', '-af', 'volume=-22dB', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $clipV))
    [IO.File]::WriteAllText((Join-Path $dirV 'clips.json'), (ConvertTo-Json @([pscustomobject]@{ clip = $baseV; title = 'A made-up clip' }) -Depth 4))
    $setV = Join-Path $tmp 'vert-settings.json'; [IO.File]::WriteAllText($setV, '{"blur":true,"crop":false,"captions":false,"aiPicks":false}')
    $wasV = Get-ClipLoudness $clipV; $oldRecsV = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $recsV
    try { & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Convert-Vertical.ps1') -Path $clipV -Quiet -SettingsOverride $setV | Out-Null } finally { $env:CLIPSTUDIO_RECORDINGS = $oldRecsV }
    $outV = Join-Path $dirV "Vertical\$baseV blur.mp4"
    Check 'the vertical maker makes its version, tall, and leaves no side file behind' {
        if (-not (Test-Path -LiteralPath $outV)) { throw 'no vertical version was made' }; Equal (& $probeT -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 $outV | Select-Object -First 1) '1080,1920'
        Equal @(Get-ChildItem (Join-Path $dirV 'Vertical') -File | Where-Object { $_.Name -like '~*' }).Count 0; Equal @(Get-ChildItem (Join-Path $dirV 'Vertical') -File -Filter '*.mp4').Count 1 }
    Check 'its sound is levelled: the made-up clip was far too quiet, the version is within 1 of -14 LUFS with its loudest instant under the limit' {
        if ($wasV.I -gt -30) { throw "the made-up clip was $($wasV.I) LUFS: not a test of levelling" }; $m = Get-ClipLoudness $outV; if ([Math]::Abs($m.I - (-14.0)) -gt 1.0) { throw "it is $($m.I) LUFS" }; if ($m.TP -gt -1.0) { throw "its loudest instant is $($m.TP) dBTP" } }
    Check 'it is checked like any finished clip, and the result is kept in the clip''s notes through the one writer' {
        $e = @((Get-Content (Join-Path $dirV 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; Equal $e.title 'A made-up clip'; $c = $e.check_blur; if (-not $c) { throw 'no check was written' }
        Equal @($c.checks).Count 7; Equal (@($c.checks | Where-Object { $_.id -eq 'loudness' })[0].result) 'pass'; Equal (@($c.checks | Where-Object { $_.id -eq 'picture-sound' })[0].result) 'pass'; Equal $c.result 'passed'; Equal $c.listened 'False'
        Equal $e.drawn_blur.captionsFrom 'none'; Equal $e.map_blur.e 6 }
    Check 'a clip the check does not know is put in place and levelled, but marked "needs a look": it is never passed as clean' {
        $odd = Join-Path $tmp 'odd\made.mp4'; New-Item -ItemType Directory -Force (Split-Path $odd) | Out-Null; $side = Get-RenderTempPath $odd; Copy-Item -LiteralPath $clipV -Destination $side; $mf = Join-Path $tmp 'odd\clips.json'
        $r = Complete-MadeClip $side $odd $mf 'made' 'alt' -AddEntry; Equal $r.Ok 'True'; Equal $r.NeedsLook 'True'; if ($r.Level -notmatch '^sound levelled') { throw $r.Level }; if (Test-Path -LiteralPath $side) { throw 'the side file is still there' }
        $e = @((Get-Content $mf -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; Equal $e.check_alt.result 'needs a look'
        $r = Complete-MadeClip (Join-Path $tmp 'odd\never-rendered.mp4') $odd $mf 'made' 'alt'; Equal $r.Ok 'False'; if (-not (Test-Path -LiteralPath $odd)) { throw 'the clip made before was lost' } }
}
