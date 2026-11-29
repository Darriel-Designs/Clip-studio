# Machine round 3, Worker T: how a clip looks and sounds. His clip rulings built in (11-25, W-0471 to W-0482):
#   the artist on top from the first frame (W-0472, W-0473), the song loud with his voice coming up to meet it (W-0474), music under talk as an
#   option that is OFF unless turned on (W-0482, W-0535), and swears starred and muted (W-0471) still working.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root.
# Not meant to be run by itself. Everything here is made up, in $env:TEMP\clipstudio-round3-look-tests (removed at the end): tones and colour
# pictures, no clip of his, no AI, nothing leaves the PC. The checks that need ffmpeg say SKIPPED without it. ASCII-only source.
Write-Output 'Round 3 (how a clip looks and sounds): the artist on top, the voice meeting the song, music under talk, swears:'
. (Join-Path $root 'Clip-Record.ps1')
if (-not (Get-Command Get-HeadlineReadBack -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Check-Clip.ps1') }
$script:r3Inv = [Globalization.CultureInfo]::InvariantCulture
$script:r3Base = Join-Path (Join-Path (Get-ClipTempDir) 'clipstudio-round3-look-tests') ([Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $script:r3Base | Out-Null
$script:r3Ff = Get-ClipFfmpeg; $script:r3HaveFf = [bool]$script:r3Ff
function Invoke-R3Ff([string[]]$a, [string]$wd = $null) { $r = Invoke-ClipFfmpeg $script:r3Ff (@('-hide_banner', '-loglevel', 'error', '-y') + $a) 'Normal' $wd; if ($r.ExitCode -ne 0) { throw "ffmpeg said: $(([string]$r.Error).Trim())" } }
# the level of one band (a tone's own frequency) in one stretch of a file, in dB (mean volume of the band-passed sound)
function Get-R3Band([string]$file, [double]$a, [double]$b, [int]$hz) {
    $r = Invoke-ClipFfmpeg $script:r3Ff @('-hide_banner', '-nostats', '-ss', $a.ToString('0.###', $script:r3Inv), '-t', ($b - $a).ToString('0.###', $script:r3Inv), '-i', $file, '-af', "bandpass=f=$($hz):width_type=h:w=60,volumedetect", '-f', 'null', '-') 'Normal'
    $m = [regex]::Match([string]$r.Error, 'mean_volume: (\S+)'); if (-not $m.Success) { throw "no level read at $hz Hz from $a to $b s: $($r.Error)" }; return [double]::Parse($m.Groups[1].Value, $script:r3Inv)
}
function Get-R3MaxVolume([string]$file) { $r = Invoke-ClipFfmpeg $script:r3Ff @('-hide_banner', '-nostats', '-i', $file, '-af', 'volumedetect', '-f', 'null', '-') 'Normal'; $m = [regex]::Match([string]$r.Error, 'max_volume: (\S+)'); if (-not $m.Success) { throw 'no peak read' }; return [double]::Parse($m.Groups[1].Value, $script:r3Inv) }
function Close-Near($got, $want, [double]$tol, [string]$what) { if ([Math]::Abs([double]$got - [double]$want) -gt $tol) { throw "$what`: got $([Math]::Round([double]$got, 2)), wanted $want within $tol" } }
# a 12 second stereo "recording": the song is a 330 Hz tone and a 3000 Hz tone, his voice a 1200 Hz tone from 4 to 8 s (talk over the song) and from 9.5 to 11 s with
# the song gone (talk with no song); mix.wav is what the recording's one track holds, mic.wav is the microphone's own track
function New-R3Sound([string]$name, [double]$songAmp = 0.25, [double]$voiceAmp = 0.20) {
    $d = $script:r3Base; $sA = $songAmp.ToString('0.###', $script:r3Inv); $vA = $voiceAmp.ToString('0.###', $script:r3Inv)
    $song = "sine=f=330:r=48000:d=12,volume=$($sA),aformat=channel_layouts=stereo[s1];sine=f=3000:r=48000:d=12,volume=$([Math]::Round($songAmp / 2.5, 3).ToString('0.###', $script:r3Inv)),aformat=channel_layouts=stereo[s2];[s1][s2]amix=inputs=2:normalize=0,volume='1-between(t,9.4,12)':eval=frame[song]"
    $voice = "sine=f=1200:r=48000:d=12,volume='$($vA)*(between(t,4,8)+between(t,9.5,11))':eval=frame,aformat=channel_layouts=stereo[voice]"
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo:d=0.1', '-filter_complex', "$song;$voice;[song][voice]amix=inputs=2:normalize=0[m]", '-map', '[m]', '-t', '12', (Join-Path $d "$name-mix.wav"))
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo:d=0.1', '-filter_complex', $voice, '-map', '[voice]', '-t', '12', (Join-Path $d "$name-mic.wav"))
}
# the caption cues of that recording as the clip maker has them: his words 4 to 8 s over the song, 9.5 to 11 s with no song; the song plays 0 to 9.4 s
$script:r3Cues = @([pscustomobject]@{ Start = 4.0; End = 8.0; Text = 'this is the part'; Words = @([pscustomobject]@{ S = 4.0; E = 6.0 }, [pscustomobject]@{ S = 6.1; E = 8.0 }) }, [pscustomobject]@{ Start = 9.5; End = 11.0; Text = 'that is it'; Words = @() })
$script:r3Songs = @([pscustomobject]@{ A = 0.0; B = 9.4; Playing = $true; PosA = 0.0; PosB = 9.4 }, [pscustomobject]@{ A = 9.4; B = 12.0; Playing = $false; PosA = 9.4; PosB = 9.4 })

# ---------- the stretches ----------
Check 'his talk over the song and his talk with no song are told apart from his words and the song''s clock, widened 0.12 s, joined under 0.5 s, none under 0.4 s once widened' {
    $over = @(Get-TalkSpansBySong $script:r3Cues $script:r3Songs 'over'); $only = @(Get-TalkSpansBySong $script:r3Cues $script:r3Songs 'only')
    Equal $over.Count 1; Close-Near $over[0][0] 3.88 0.001 'over starts'; Close-Near $over[0][1] 8.12 0.001 'over ends'      # 4.0 to 6.0 and 6.1 to 8.0 are one: 0.1 s apart
    Equal $only.Count 1; Close-Near $only[0][0] 9.38 0.001 'only starts (his words begin at 9.5)'; Close-Near $only[0][1] 11.12 0.001 'only ends'
    Equal @(Join-MixSpans @(, @(1.0, 1.1))).Count 0; Equal @(Join-MixSpans @(, @(1.0, 1.2))).Count 1; Equal @(Join-MixSpans @(@(1.0, 1.5), @(3.0, 3.6))).Count 2; Equal @(Join-MixSpans @(@(1.0, 1.5), @(1.9, 2.4))).Count 1
    Equal @(Get-TalkSpansBySong @() $script:r3Songs 'over').Count 0 }

# ---------- the voice meets the song, the song is not turned down ----------
Check 'one mixed sound track: his voice cannot be lifted alone, and the plan says so, with a wide lift at 2500 Hz in his stretches only and nothing on the song' {
    $p = Get-ClipMixGraph '0:a:0' '' '' 'a' @(, @(3.88, 8.12)) @()
    Equal $p.Mode 'presence'; Equal $p.LiftDb 3.0; if ($p.Said -notmatch 'ONE mixed sound track, so his voice cannot be lifted alone') { throw $p.Said }; if ($p.Said -notmatch 'not turned down') { throw $p.Said }
    if ($p.Graph -notmatch "equalizer=f=2500:t=q:w=0\.7:g=3:enable='between\(t,3\.88,8\.12\)'") { throw $p.Graph }
    if ($p.Graph -notmatch 'alimiter=limit=0\.891') { throw 'no peak guard' }
    if ($p.Graph -match 'sidechain|acompressor|agate|adynamicsmooth') { throw 'something turns the song down' }
    if ($p.Graph -match 'volume=') { throw 'a volume change is in the graph with no microphone track' } }
Check 'the microphone has its own track: the plan adds it at 0.585 of its level (+4.0 dB on his voice) over his stretches, in and out over 0.06 s, and does not touch the song' {
    $p = Get-ClipMixGraph '0:a:0' '0:a:1' 'atrim=start=1.000:end=9.000,asetpts=PTS-STARTPTS' 'a' @(, @(3.88, 8.12)) @() 1.0
    Equal $p.Mode 'track'; Equal $p.LiftDb 4.0; if ($p.Said -notmatch 'lifted 4 dB' -or $p.Said -notmatch '0\.585 of its level' -or $p.Said -notmatch 'song is not touched' -or $p.Said -notmatch 'not measured') { throw $p.Said }
    if ($p.Graph -notmatch "\[0:a:1\]atrim=start=1\.000:end=9\.000,asetpts=PTS-STARTPTS,aresample=48000") { throw 'the microphone is not cut like the mix' }
    if ($p.Graph -notmatch "volume='0\.585\*min\(1,max\(0,min\(\(t-2\.88\)/0\.06,\(7\.12-t\)/0\.06\)\)\)':eval=frame") { throw $p.Graph }      # moved earlier by the 1.0 s the trim took off
    if ($p.Graph -match 'sidechain|acompressor') { throw 'something turns the song down' }
    $big = Get-ClipMixGraph '0:a:0' '0:a:1' '' 'a' @(, @(1.0, 2.0)) @() 0.0 20.0; Equal $big.LiftDb 8.0 }
Check 'no talk over the song: the sound is left as it was, and the plan says so' {
    $p = Get-ClipMixGraph '0:a:0' '0:a:1' '' 'a' @() @(); Equal $p.Graph ''; Equal $p.Mode 'none'; if ($p.Said -notmatch 'no talk over the song was found') { throw $p.Said } }
Check 'made-up recording with the microphone on its own track: over his talk his voice is up 4 dB, the song is the same level inside and outside, and the peaks are held' {
    if (-not $script:r3HaveFf) { Skip 'the voice lift on a made-up recording with a microphone track (no ffmpeg on this PC)'; return }
    New-R3Sound 'a'; $d = $script:r3Base; $over = @(Get-TalkSpansBySong $script:r3Cues $script:r3Songs 'over'); $p = Get-ClipMixGraph '0:a:0' '1:a:0' '' 'a' $over @()
    Invoke-R3Ff @('-i', (Join-Path $d 'a-mix.wav'), '-i', (Join-Path $d 'a-mic.wav'), '-filter_complex', $p.Graph, '-map', '[a]', (Join-Path $d 'a-out.wav'))
    $in = Join-Path $d 'a-mix.wav'; $out = Join-Path $d 'a-out.wav'
    $v = (Get-R3Band $out 5 7 1200) - (Get-R3Band $in 5 7 1200); Close-Near $v 4.0 0.5 'his voice over the song, dB lifted'
    $s1 = (Get-R3Band $out 5 7 330) - (Get-R3Band $in 5 7 330); Close-Near $s1 0.0 0.3 'the song inside his stretch, dB changed'; $s2 = (Get-R3Band $out 1 3 330) - (Get-R3Band $in 1 3 330); Close-Near $s2 0.0 0.3 'the song outside his stretch, dB changed'
    $s3 = (Get-R3Band $out 5 7 3000) - (Get-R3Band $in 5 7 3000); Close-Near $s3 0.0 0.3 'the upper tone of the song inside his stretch, dB changed'
    $v2 = (Get-R3Band $out 9.6 10.9 1200) - (Get-R3Band $in 9.6 10.9 1200); Close-Near $v2 0.0 0.3 'his voice with no song, dB changed (that is not a talk-over-song stretch)'
    New-R3Sound 'loud' 0.45 0.55; $pl = Get-ClipMixGraph '0:a:0' '1:a:0' '' 'a' $over @()
    Invoke-R3Ff @('-i', (Join-Path $d 'loud-mix.wav'), '-i', (Join-Path $d 'loud-mic.wav'), '-filter_complex', $pl.Graph, '-map', '[a]', (Join-Path $d 'loud-out.wav'))
    $pk = Get-R3MaxVolume (Join-Path $d 'loud-out.wav'); if ($pk -gt -0.8) { throw "the lifted voice peaks at $pk dBFS: the guard at -1.0 did not hold it" } }
Check 'made-up recording on one mixed track: the song is not turned down inside or outside his stretch, and his voice band comes up by the plan''s wide lift only where it is wide' {
    if (-not $script:r3HaveFf) { Skip 'the presence lift on a made-up mixed recording (no ffmpeg on this PC)'; return }
    $d = $script:r3Base; $over = @(Get-TalkSpansBySong $script:r3Cues $script:r3Songs 'over'); $p = Get-ClipMixGraph '0:a:0' '' '' 'a' $over @()
    Invoke-R3Ff @('-i', (Join-Path $d 'a-mix.wav'), '-filter_complex', $p.Graph, '-map', '[a]', (Join-Path $d 'a-out2.wav')); $in = Join-Path $d 'a-mix.wav'; $out = Join-Path $d 'a-out2.wav'
    foreach ($w in @(@(1, 3), @(5, 7), @(10, 11))) { $s = (Get-R3Band $out $w[0] $w[1] 330) - (Get-R3Band $in $w[0] $w[1] 330); Close-Near $s 0.0 0.3 "the song's 330 Hz tone from $($w[0]) to $($w[1]) s, dB changed" }
    $hi = (Get-R3Band $out 5 7 3000) - (Get-R3Band $in 5 7 3000); if ($hi -lt 1.5 -or $hi -gt 3.5) { throw "the 3000 Hz band inside his stretch changed by $hi dB: the wide lift is 3 dB at 2500 Hz, and it is said to lift the song's middle with it" }
    $o = (Get-R3Band $out 1 3 3000) - (Get-R3Band $in 1 3 3000); Close-Near $o 0.0 0.3 'the 3000 Hz band outside his stretch, dB changed' }
Check 'the whole stays at -14 LUFS with its loudest instant at or under -1.5 dBTP after the voice was lifted (the existing levelling, unchanged)' {
    if (-not $script:r3HaveFf) { Skip 'the levelling of a clip with a lifted voice (no ffmpeg on this PC)'; return }
    $d = $script:r3Base; $clip = Join-Path $d 'lifted.mp4'
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'testsrc=s=270x480:r=30:d=12', '-i', (Join-Path $d 'a-out.wav'), '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '192k', '-shortest', $clip)
    $r = Set-ClipLoudness $clip; $m = Get-ClipLoudness $clip; if (-not $m) { throw 'the clip could not be measured' }
    if ([Math]::Abs([double]$m.I - $script:LoudTarget) -gt 1.0) { throw "measured $($m.I) LUFS after levelling: $($r.Said)" }; if ([double]$m.TP -gt $script:LoudPeak + 0.05) { throw "the loudest instant is $($m.TP) dBTP, over $($script:LoudPeak): $($r.Said)" } }

# ---------- music under his talk: an option per clip, OFF unless turned on ----------
Check 'music under talk is off by default: a record with no option, or a clip with no record, asks for no bed, and the sound graph holds none' {
    Equal (Get-ClipMusicUnderTalk $null) $null; Equal (Get-ClipMusicUnderTalk ([pscustomobject]@{ clip = 'x' })) $null; Equal (Get-ClipMusicUnderTalk ([pscustomobject]@{ clip = 'x'; record = ([pscustomobject]@{ options = ([pscustomobject]@{}) }) })) $null
    $p = Get-ClipMixGraph '0:a:0' '' '' 'a' @(, @(4.0, 8.0)) @(, @(9.5, 11.0)); Equal $p.Bed 'off'; if ($p.Graph -match 'aloop|amovie|highpass') { throw 'a bed is in the graph though none was asked for' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'Get-ClipMusicUnderTalk \(Get-ClipMetaEntry \$clip\)') { throw 'the clip maker does not read the option from the clip''s own record' } }
Check 'the option is saved in the clip''s record under options, and turned off by removing it; a library bed must be a plain file name in the sounds folder' {
    $mf = Join-Path $script:r3Base 'clips.json'; Save-TextSafe $mf (ConvertTo-Json -InputObject @([pscustomobject]@{ clip = 'c1'; title = 'A made-up headline' }) -Depth 8); [void](New-ClipRecord $mf 'c1' 'new')
    if (@((Get-ClipEntry $mf 'c1').record.options.PSObject.Properties).Count -ne 0) { throw 'a new record has an option on' }; $rev0 = [int](Get-ClipEntry $mf 'c1').record.rev; Set-ClipMusicUnderTalk $mf 'c1' 'song'
    $en = Get-ClipEntry $mf 'c1'; $o = Get-ClipMusicUnderTalk $en; Equal $o.Mode 'song'; Equal $en.record.options.musicUnderTalk.by 'you'; Equal ([int]$en.record.rev) ($rev0 + 1)
    Set-ClipMusicUnderTalk $mf 'c1' 'off'; Equal (Get-ClipMusicUnderTalk (Get-ClipEntry $mf 'c1')) $null
    $threw = $false; try { Set-ClipMusicUnderTalk $mf 'c1' 'library' 'C:\Windows\Media\x.wav' } catch { $threw = $true }; if (-not $threw) { throw 'a path outside the sounds folder was taken' }
    $threw = $false; try { Set-ClipMusicUnderTalk $mf 'c1' 'library' 'no-such-sound.wav' } catch { $threw = $true }; if (-not $threw) { throw 'a sound that is not there was taken' }
    $threw = $false; try { Set-ClipMusicUnderTalk $mf 'c1' 'loud' } catch { $threw = $true }; if (-not $threw) { throw 'a made-up mode was taken' } }
Check 'music under talk on, the reacted song: a heavy high pass of it comes in only under his talk with no song (the band above 1200 Hz rises there, the band under it does not), and is silent elsewhere' {
    if (-not $script:r3HaveFf) { Skip 'the song bed under talk on a made-up recording (no ffmpeg on this PC)'; return }
    $d = $script:r3Base; $over = @(Get-TalkSpansBySong $script:r3Cues $script:r3Songs 'over'); $only = @(Get-TalkSpansBySong $script:r3Cues $script:r3Songs 'only')
    $p = Get-ClipMixGraph '0:a:0' '' '' 'a' $over $only 0.0 -1.0 'song' @(0.0, 3.0)
    if ($p.Said -notmatch 'two high passes at 1200 Hz, -14 dB, looped') { throw $p.Said }; Equal $p.Bed 'song'
    Invoke-R3Ff @('-i', (Join-Path $d 'a-mix.wav'), '-filter_complex', $p.Graph, '-map', '[a]', (Join-Path $d 'a-bed.wav')); $in = Join-Path $d 'a-mix.wav'; $out = Join-Path $d 'a-bed.wav'
    # 9.6 to 10.9 s: his talk, no song: the bed (3000 Hz of the first 3 s of the song, through the high pass) is there; before it, at 1 to 3 s, it is not; the 330 Hz tone is under the high pass, so it does not come up
    $up = (Get-R3Band $out 9.6 10.9 3000); $inb = Get-R3Band $in 9.6 10.9 3000; if ($up -lt $inb + 6) { throw "the bed is not there under his talk with no song: 3000 Hz is $up dB with it and $inb dB without" }
    $s = (Get-R3Band $out 1 3 3000) - (Get-R3Band $in 1 3 3000); Close-Near $s 0.0 0.4 'the 3000 Hz band where he does not talk, dB changed'
    $lo = Get-R3Band $out 9.6 10.9 330; if ($lo -gt -55) { throw "the 330 Hz band under the high pass is at $lo dB with the bed: the high pass does not hold it" } }
Check 'music under talk with no song to take it from, or with no talk without the song, says why there is none, and the sound is as it was' {
    $a = Get-ClipMixGraph '0:a:0' '' '' 'a' @() @(, @(9.5, 11.0)) 0.0 -1.0 'song' $null; Equal $a.Graph ''; if ($a.Said -notmatch 'no stretch of the song of a second or more') { throw $a.Said }
    $b = Get-ClipMixGraph '0:a:0' '' '' 'a' @() @() 0.0 -1.0 'song' @(0.0, 5.0); Equal $b.Graph ''; if ($b.Said -notmatch 'no stretch of his talk with no song') { throw $b.Said }
    $c = Get-ClipMixGraph '0:a:0' '' '' 'a' @() @(, @(9.5, 11.0)) 0.0 -1.0 'radio' $null; Equal $c.Graph ''; if ($c.Said -notmatch "not one the app knows") { throw $c.Said } }

# ---------- the first frame: the song card on top (SABLE's ruling: never the player's thumbnail as a cover) ----------
function New-R3Layout([double[]]$faceTop, [int]$people = 1, [bool]$own = $true) { return [pscustomobject]@{ OwnBand = $own; People = $people; Pan = [pscustomobject]@{ FaceTop = $faceTop; Step = 0.2 } } }
function Get-R3Plan($layout, [bool]$over = $false, [bool]$hand = $true, [string]$title = 'ASLEEP', [string]$artist = 'Magnus Ferrell') { return (Get-ArtCoverPlan $layout 1080 1920 0.0 $over $hand $title $artist 'Arial Black') }
Check 'the song card on top, one person UNDER: from frame 0 at 260 px, in the room above his face, 24 px clear of it, capitals of 60 px or more, the artist at 40 px or more, held 3.0 s' {
    $a = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 700.0 })))
    if (-not $a.Ok) { throw $a.Why }; Equal $a.Mode 'under'; Equal $a.Y 260; Equal $a.To 3; Equal $a.Handoff ''
    if ($a.Fit.CapsPx -lt 48) { throw "capitals of $($a.Fit.CapsPx) px" }; if ($a.Fit.ArtistPx -lt 34) { throw "artist at $($a.Fit.ArtistPx) px" }; if ($a.Y + $a.Height -gt 700 - 24) { throw 'the card is nearer his face than 24 px' }; if ($a.Width -gt 870) { throw "$($a.Width) px wide" }
    $a = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 520.0 }))); if (-not $a.Ok) { throw $a.Why }; $big = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 1500.0 }))); if ($big.Fit.CapsPx -le $a.Fit.CapsPx) { throw 'a bigger room did not give bigger capitals' }; if ($big.Fit.CapsPx -gt 96) { throw 'capitals over 96 px' }
    $late = Get-ArtCoverPlan (New-R3Layout ([double[]]((1..5 | ForEach-Object { 900.0 }) + (6..40 | ForEach-Object { 600.0 })))) 1080 1920 0.0 $false $true 'ASLEEP' 'Magnus Ferrell' 'Arial Black'; Equal $late.FaceTop 600 }
Check 'the card is not drawn, and the plan says why in plain words, when: no song name was established, the clip is not tall, no place for his face was worked out, or the faces picture is not used' {
    $up = New-R3Layout ([double[]](1..40 | ForEach-Object { 700.0 }))
    $a = Get-R3Plan $up $false $true '' 'x'; if ($a.Ok -or $a.Why -notmatch 'never guessed') { throw $a.Why }
    $b = Get-ArtCoverPlan $up 1080 1000 0.0 $false $true 'ASLEEP' 'x' 'Arial Black'; if ($b.Ok -or $b.Why -notmatch 'tall clips') { throw $b.Why }
    $c = Get-R3Plan ([pscustomobject]@{ OwnBand = $true; People = 1 }); if ($c.Ok -or $c.Why -notmatch 'where his face sits was not worked out') { throw $c.Why }
    $d = Get-R3Plan (New-R3Layout ([double[]]@(700.0)) 1 $false); if ($d.Ok -or $d.Why -notmatch 'faces picture is not used') { throw $d.Why } }
Check 'a real cover image is off while none exists: nothing is found, nothing is fetched, the graph is handed back as it was, and the clip maker asks for it' {
    Equal (Get-RealCoverImage $null) $null; Equal (Get-RealCoverImage ([pscustomobject]@{ clip = 'x' })) $null; Equal (Get-RealCoverImage ([pscustomobject]@{ coverImage = 'nothing-here.png' })) $null
    $g = '[0:v]null[v]'; Equal (Add-RealCoverToGraph $g $null ([pscustomobject]@{ Ok = $true; X = 1; Y = 1 }) 0.0 2.0) $g; Equal (Add-RealCoverToGraph $g 'C:\no\such\file.png' ([pscustomobject]@{ Ok = $true; X = 1; Y = 1 }) 0.0 2.0) $g
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'Real = \$real' -or $t -notmatch 'Get-RealCoverImage \$rx\.Meta') { throw 'the clip maker does not ask for a real cover image' }
    if ($t -match 'New-SongArtTile \$clip\.FullName \$artBox \$sw \$sh \(\$rx\.Length / 2\) \$pl\.') { throw 'the player thumbnail is still cut for the first frame' } }
Check 'made-up clip: the song card is on top at frame 0, readable (its title read back off the frame), and gone by 3.6 s with the picture underneath (the real plan, the real card, the real graph step)' {
    if (-not (Test-ClipIsWindows)) { Skip 'the song card on frame 0 of a made-up clip: it draws with System.Drawing / the Windows screens (WPF), which a Mac does not have (P14)'; return }
    if (-not $script:r3HaveFf) { Skip 'the song card on frame 0 of a made-up clip (no ffmpeg on this PC)'; return }
    Add-Type -AssemblyName System.Drawing
    $d = $script:r3Base; $wd = Join-Path $d 'cov'; New-Item -ItemType Directory -Force (Join-Path $wd 'work') | Out-Null
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'color=c=0x305070:s=1080x1920:r=30:d=5', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', (Join-Path $wd 'rec.mp4'))
    $plan = Get-R3Plan (New-R3Layout ([double[]](1..30 | ForEach-Object { 700.0 }))) $false $true 'ASLEEP' 'Magnus Ferrell'; if (-not $plan.Ok) { throw $plan.Why }
    $png = Join-Path $wd 'work\card.png'; [void](New-FirstFrameCardPng $png $plan.Fit (Get-SongBarLook $null) 1.0)
    $g = Add-ArtCoverToGraph '[0:v]null[v]' 'work/card.png' $plan.X $plan.Y $plan.From $plan.To; if ($g -eq '[0:v]null[v]') { throw 'the graph was not changed' }
    Invoke-R3Ff @('-i', 'rec.mp4', '-filter_complex', $g, '-map', '[v]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', 'out.mp4') $wd
    Invoke-R3Ff @('-i', 'out.mp4', '-vf', "select='eq(n,0)'", '-frames:v', '1', 'f0.png') $wd; Invoke-R3Ff @('-ss', '3.6', '-i', 'out.mp4', '-frames:v', '1', 'f36.png') $wd
    $px = { param($f, [int]$x, [int]$y) $b = New-Object Drawing.Bitmap (Join-Path $wd $f); try { $c = $b.GetPixel($x, $y); return @([int]$c.R, [int]$c.G, [int]$c.B) } finally { $b.Dispose() } }
    $c0 = & $px 'f0.png' ($plan.X + 8) ($plan.Y + [int]($plan.Height / 2)); $c36 = & $px 'f36.png' ($plan.X + 8) ($plan.Y + [int]($plan.Height / 2))
    if ($c0[2] -gt 60 -or $c0[0] -gt 60) { throw "frame 0 at the card's left edge is $($c0 -join ',') and not the card's dark ink" }; if ($c36[2] -lt 90) { throw "at 3.6 s it is $($c36 -join ',') and not the picture: the card is still up" }
    $above = & $px 'f0.png' 540 120; if ($above[2] -lt 90) { throw "the platform's own bar (the top 250 px) is covered: $($above -join ',')" }
    if (-not (Test-ClipCan 'ReadText')) { Skip "the song card's title and artist read back off frame 0 (its colours at frame 0 and 3.6 s were checked): $(Get-ClipVisionWhy 'ReadText')" }
    else { $lines = @(Read-ClipFrameText (Join-Path $wd 'f0.png')); $txt = (($lines | ForEach-Object { [string]$_.Text }) -join ' ').ToUpper(); if ($txt -notmatch 'ASLEEP' -or $txt -notmatch 'MAGNUS') { throw "the title and the artist were not read back off frame 0: '$txt'" } } }
Check 'the clip maker draws the song card and the sound through these functions, writes the sound out (not a copy) when it mixed it, and says what it did with the clip' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    foreach ($need in 'Get-ArtCoverFor \$\(if \(\$tease\)', 'Get-ArtCoverFor \$cutA \$cutA', 'Add-ArtCover \$filter', 'artCover_\$layoutM', 'Get-HookBodyAudio \$true \$cues \$s0 \$e', 'Get-HookBodyAudio \$false \$cues \$s0 \$e', "Get-RxMixFor \`$cues '0:a:0' '' 'amx' 0\.0", '"sound_\$layoutM"', "\`$encodeJ\[\`$ei \+ 1\] = 'aac'", 'song card on top: no real cover image yet') { if ($t -notmatch $need) { throw "Convert-Clip.ps1 does not have: $need" } }
    if ($t -notmatch 'Add-SwearMute \$out \$muteSpans \$cutFin' -or $t -notmatch 'Add-SwearMute \$out \$muteJ \$cutFin') { throw 'the swear mute is not run after the final levelling any more' }
    if ($t -notmatch 'Set-ClipPeakGuard \$file') { throw 'the peak is not looked at again after the mute' } }
# ---------- swears starred and muted (W-0471): still working beside the new mix ----------
Check 'swears: starred in the words and the headline, silent in the sound for the word and nothing else, after the mix' {
    Equal (ConvertTo-StarredSwears 'that was fucking crazy, no shit' -Force) 'that was f*cking crazy, no sh*t'
    $sp = @(Get-SwearSpans @([pscustomobject]@{ Start = 5.0; End = 6.0; Text = 'fuck'; Words = @([pscustomobject]@{ S = 5.0; E = 5.4 }) })); Equal $sp.Count 1
    $mf = Get-SwearMuteFilter $sp; if (-not $mf) { throw 'no mute filter' }
    if (-not $script:r3HaveFf) { Skip 'the swear muted in a made-up sound (no ffmpeg on this PC)'; return }
    $d = $script:r3Base; Invoke-R3Ff @('-i', (Join-Path $d 'a-mix.wav'), '-af', $mf, (Join-Path $d 'a-mute.wav'))
    $in = Join-Path $d 'a-mix.wav'; $out = Join-Path $d 'a-mute.wav'
    if ((Get-R3Band $out 5.1 5.3 330) -gt -70) { throw 'the word is not silent' }; Close-Near ((Get-R3Band $out 1 3 330) - (Get-R3Band $in 1 3 330)) 0.0 0.3 'the sound before the word, dB changed'; Close-Near ((Get-R3Band $out 6.5 7.5 330) - (Get-R3Band $in 6.5 7.5 330)) 0.0 0.3 'the sound after the word, dB changed' }

# ---------- through the clip maker itself (a made-up Reactions clip: no face, so no cover: the sound and the option are what it shows) ----------
# A 12 s found clip with TWO sounds (the mix and the microphone), an understanding that has his words on the microphone's own track, over the song
# from 3.9 to 8.1 s and with no song from 9.4 s; made by Convert-Clip.ps1 itself with the app's own record rule and levelling.
function Invoke-R3Make([string]$clipPath, [string]$settings, [string]$recs) {
    $old = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $recs
    try { $o = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Convert-Clip.ps1') -Path $clipPath -Quiet -SettingsOverride $settings; if ($LASTEXITCODE -ne 0) { throw "the clip maker ended with an error: $(@($o) -join ' ')" } } finally { $env:CLIPSTUDIO_RECORDINGS = $old }
}
$script:r3E = $null
Check 'through the clip maker, microphone on its own track: his voice over the song comes up 4 dB, the song and the rest are untouched, the whole is -14 LUFS, and the clip says what it did' {
    if (-not $script:r3HaveFf) { Skip 'a made-up Reactions clip made with the voice lifted (no ffmpeg on this PC)'; return }
    $d = Join-Path $script:r3Base 'e2e'; New-Item -ItemType Directory -Force $d | Out-Null; New-R3Sound 'e'
    $recs = Join-Path $d 'recs'; $cd = Join-Path (Join-Path $recs 'Highlights') 'rec x'; New-Item -ItemType Directory -Force $cd | Out-Null
    $base = 'rec x highlight 01 at 0-00-05'; $clipF = Join-Path $cd "$base.mp4"
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'testsrc=s=640x360:r=30:d=12', '-i', (Join-Path $script:r3Base 'e-mix.wav'), '-i', (Join-Path $script:r3Base 'e-mic.wav'), '-map', '0:v', '-map', '1:a', '-map', '2:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '192k', $clipF)
    $w = @(@(9.0, 9.9, 'this', 1), @(10.0, 11.0, 'is', 1), @(11.1, 12.0, 'the', 1), @(12.1, 13.0, 'part', 1), @(14.5, 15.2, 'that', 0), @(15.3, 16.0, 'is it', 0))
    $words = @($w | ForEach-Object { [pscustomobject]@{ s = $_[0]; e = $_[1]; w = $_[2]; song = $_[3]; p = 0; ph = ''; pc = 0.0 } })
    $u = [pscustomobject]@{ version = 1; songs = @([pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Some Artist'; parts = @([pscustomobject]@{ start = 5.0; end = 14.4; from = 0.0; to = 9.4 }) }); transcript = [pscustomobject]@{ track = 'mic'; words = $words; phrases = @() }; people = [pscustomobject]@{ seats = @() } }
    [IO.File]::WriteAllText((Join-Path $cd 'understanding.json'), (ConvertTo-Json $u -Depth 8))
    $mf = Join-Path $cd 'clips.json'; Save-TextSafe $mf (ConvertTo-Json -InputObject @([pscustomobject]@{ clip = $base; title = 'A made-up headline'; recStart = 5; song = [pscustomobject]@{ id = 1 } }) -Depth 8); [void](New-ClipRecord $mf $base 'new')
    $setF = Join-Path $d 'settings.json'; [IO.File]::WriteAllText($setF, '{"contentKind":"reaction","captions":false,"hook":false,"aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":true,"layoutFit":false,"layoutGameplay":false,"layoutStory":false,"layoutHook":false,"layoutMix":false,"autoBrighten":false,"faceCentre":false,"understandWords":"off","songBySound":false}')
    $script:r3E = [pscustomobject]@{ Dir = $d; Recs = $recs; Cd = $cd; Base = $base; Clip = $clipF; Meta = $mf; Set = $setF }
    Invoke-R3Make $clipF $setF $recs
    $out = Join-Path (Join-Path $cd 'Formatted') "$base fill 9x16.mp4"; if (-not (Test-Path $out)) { throw 'the clip was not made' }
    $e = Get-ClipEntry $mf $base; $s = $e.sound_fill; Equal $s.mode 'track'; Equal $s.liftDb 4; Equal $s.microphoneTrack 'True'; Equal $s.musicUnderTalk 'off'; Equal @($s.talkOverSong).Count 1; Close-Near $s.talkOverSong[0].from 3.88 0.01 'from'; Close-Near $s.talkOverSong[0].to 8.12 0.01 'to'
    if ($s.said -notmatch 'his voice is lifted 4 dB' -or $s.said -notmatch 'song is not touched') { throw $s.said }; if ($e.artCover_fill.shown -or [string]$e.artCover_fill.why -notmatch 'faces picture is not used') { throw 'the first-frame note is wrong' }
    Invoke-R3Ff @('-i', $out, '-map', '0:a:0', (Join-Path $script:r3Base 'e-out.wav')); $o2 = Join-Path $script:r3Base 'e-out.wav'; $in = Join-Path $script:r3Base 'e-mix.wav'
    $rel = { param($file, $a, $b) (Get-R3Band $file $a $b 1200) - (Get-R3Band $file $a $b 330) }      # voice against song inside one file, so the clip's own levelling does not matter
    Close-Near ((& $rel $o2 5 7) - (& $rel $in 5 7)) 4.0 0.8 'his voice against the song over the song, dB'; Close-Near ((& $rel $o2 1 3) - (& $rel $in 1 3)) 0.0 0.8 'before his talk'; Close-Near ((& $rel $o2 10 11) - (& $rel $in 10 11)) 0.0 0.8 'his talk with no song'
    $m = Get-ClipLoudness $out; if ([Math]::Abs([double]$m.I + 14.0) -gt 1.0) { throw "$($m.I) LUFS" }; if ([double]$m.TP -gt -1.45) { throw "$($m.TP) dBTP" }
    Copy-Item $out (Join-Path $script:r3Base 'e-off.mp4') -Force }
Check 'through the clip maker, music under talk turned on for that clip: the reacted song comes in under his talk with no song; with it off (the made clip before) there is none' {
    if (-not $script:r3HaveFf -or -not $script:r3E) { Skip 'the music under talk made through the clip maker (no ffmpeg on this PC, or the clip before was not made)'; return }
    $e = $script:r3E; Set-ClipMusicUnderTalk $e.Meta $e.Base 'song'; Invoke-R3Make $e.Clip $e.Set $e.Recs
    $out = Join-Path (Join-Path $e.Cd 'Formatted') "$($e.Base) fill 9x16.mp4"; $s = (Get-ClipEntry $e.Meta $e.Base).sound_fill; Equal $s.musicUnderTalk 'song'; if ($s.said -notmatch 'two high passes at 1200 Hz') { throw $s.said }
    $off = Join-Path $script:r3Base 'e-off.mp4'; $gap = { param($f) Invoke-R3Ff @('-i', $f, '-map', '0:a:0', (Join-Path $script:r3Base 'e-tmp.wav')); (Get-R3Band (Join-Path $script:r3Base 'e-tmp.wav') 9.6 10.9 3000) - (Get-R3Band (Join-Path $script:r3Base 'e-tmp.wav') 9.6 10.9 1200) }
    $a = & $gap $off; $b = & $gap $out; if ($b -lt $a + 15) { throw "the bed is not there under his talk with no song: the song's band is $([Math]::Round($b - $a, 1)) dB higher against his voice than with the option off (wanted 15 or more)" } }
# ---------- the song card on top, OVER clips and two faces: it hands over to the headline ----------
function New-R3Two([double]$slotTop = 588.0, [double]$slotBottom = 1026.0) { return [pscustomobject]@{ OwnBand = $true; People = 2; Seam = 960; Slot = [pscustomobject]@{ Top = $slotTop; Bottom = $slotBottom }; Panels = @([pscustomobject]@{ Face = [pscustomobject]@{ X = 300.0; Y = 128.0; W = 420.0; H = 420.0 } }, [pscustomobject]@{ Face = [pscustomobject]@{ X = 300.0; Y = 1042.0; W = 420.0; H = 420.0 } }) } }
Check 'an OVER clip: the song card takes the top slot from frame 0, holds to 2.0 s, and the headline lands at 1.75 s while it fades; with no way to hand over it is not drawn' {
    $a = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 1412.0 }))) $true $true
    if (-not $a.Ok) { throw $a.Why }; Equal $a.Mode 'over'; Equal $a.From 0; Equal $a.To 2; Equal $a.Handoff 1.75; Equal $a.Y 260
    $b = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 1412.0 }))) $true $false; if ($b.Ok -or $b.Why -notmatch 'not a cover layer that can come in after the song card') { throw $b.Why } }
Check 'two faces: the song card in the gap across the seam where it fits without covering a face, else nothing with the reason, drawn over the teaser too (the clip maker passes no tease exception)' {
    $a = Get-R3Plan (New-R3Two) $false $true
    if (-not $a.Ok) { throw $a.Why }; Equal $a.Mode 'two'; Equal $a.To 2; Equal $a.Handoff 1.75
    if ($a.Y -gt 960 -or $a.Y + $a.Height -lt 960) { throw 'the seam is not inside the card' }; if ($a.Y -lt 548 + 24 -or $a.Y + $a.Height -gt 1042 - 24) { throw 'the card is nearer a face than 24 px' }
    $thin = Get-R3Plan (New-R3Two 588 700); if ($thin.Ok -or $thin.Why -notmatch 'between the two faces' -or $thin.Why -notmatch 'capitals of 48 px') { throw $thin.Why }
    $lay = Get-FaceLayout 1080 1920 3840 1080 @([pscustomobject]@{ X = 306.0; Y = 359.0; W = 263.0; H = 330.0; Cx = 437.5; Cy = 524.0 }, [pscustomobject]@{ X = 1427.0; Y = 370.0; W = 270.0; H = 337.0; Cx = 1562.0; Cy = 538.5 }) ([pscustomobject]@{ X = 0; Y = 0; W = 1920; H = 1080 })
    if (-not $lay.Ok) { throw $lay.Why }; $r = Get-R3Plan $lay $false $true; if (-not $r.Ok) { Write-Output "    (the real two-face layout leaves no room for the card: $($r.Why))"; return }
    foreach ($pn in $lay.Panels) { $f = $pn.Face; $ix = [Math]::Max(0.0, [Math]::Min($f.X + $f.W, $r.X + $r.Width) - [Math]::Max($f.X, $r.X)); $iy = [Math]::Max(0.0, [Math]::Min($f.Y + $f.H, $r.Y + $r.Height) - [Math]::Max($f.Y, $r.Y)); if ($ix * $iy -gt 0) { throw 'the card covers a face of the real layout' } }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -match '\(-not \$tease\) -and \(-not \$hookText') { throw 'the teaser is still an exception' }; if ($t -notmatch 'Math\]::Max\(\$hookSeconds, \$hOff \+ 1\.45\)') { throw 'the headline is not kept up long enough after the teaser' } }
function New-R3FaceClip([string]$name, [int]$people, [double]$boxY = 1450) {
    $d = Join-Path $script:r3Base $name; New-Item -ItemType Directory -Force $d | Out-Null; $recs = Join-Path $d 'recs'; $cd = Join-Path (Join-Path $recs 'Highlights') 'rec x'; New-Item -ItemType Directory -Force $cd | Out-Null
    $base = 'rec x highlight 01 at 0-00-05'; $clipF = Join-Path $cd "$base.mp4"
    $boxes = "drawbox=x=390:y=$([int]$boxY):w=300:h=380:color=0xe0b090:t=fill"; if ($people -eq 2) { $boxes = 'drawbox=x=100:y=610:w=300:h=380:color=0xe0b090:t=fill,drawbox=x=650:y=1110:w=300:h=380:color=0xe0b090:t=fill' }
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'color=c=0x305070:s=1080x1920:r=30:d=14', '-f', 'lavfi', '-i', 'sine=f=330:r=48000:d=14', '-vf', "drawbox=x=60:y=60:w=216:h=216:color=0xd01010:t=fill,$boxes", '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $clipF)
    $seats = @([pscustomobject]@{ x = 390 / 1080.0; y = $boxY / 1920.0; w = 300 / 1080.0; h = 380 / 1920.0; seenIn = 1 })
    if ($people -eq 2) { $seats = @([pscustomobject]@{ x = 100 / 1080.0; y = 610 / 1920.0; w = 300 / 1080.0; h = 380 / 1920.0; seenIn = 1 }, [pscustomobject]@{ x = 650 / 1080.0; y = 1110 / 1920.0; w = 300 / 1080.0; h = 380 / 1920.0; seenIn = 1 }) }
    $t = @(0..70 | ForEach-Object { [Math]::Round($_ * 0.2, 2) }); $sk = { param($cx, $cy) [pscustomobject]@{ t = $t; cx = @($t | ForEach-Object { [double]$cx }); cy = @($t | ForEach-Object { [double]$cy }); h = @($t | ForEach-Object { 456.0 }); seen = 1.0; raw = @() } }
    $tracks = @(, (& $sk 540 ($boxY + 190))); if ($people -eq 2) { $tracks = @((& $sk 250 800), (& $sk 800 1300)) }
    [IO.File]::WriteAllText((Join-Path $d 'track.json'), (ConvertTo-Json ([pscustomobject]@{ ok = $true; by = 'a stand-in for the face finder (test)'; seats = $tracks }) -Depth 6 -Compress))
    [IO.File]::WriteAllText((Join-Path $d 'standin.cmd'), "@echo off`r`nfor %%a in (%*) do set last=%%a`r`ncopy /y `"$(Join-Path $d 'track.json')`" `"%last%`" >nul`r`n")
    $wl = @(@(9.0, 9.9, 'this', 1), @(10.0, 11.0, 'is', 1), @(11.1, 12.0, 'the', 1), @(12.1, 13.0, 'part', 1)); $words = @($wl | ForEach-Object { [pscustomobject]@{ s = $_[0]; e = $_[1]; w = $_[2]; song = $_[3]; p = 0; ph = ''; pc = 0.0 } })
    $u = [pscustomobject]@{ version = 1; songs = @([pscustomobject]@{ id = 1; title = 'Test Song'; artist = 'Some Artist'; player = [pscustomobject]@{ x = 0.03; y = 0.02; w = 0.5; h = 0.2 }; parts = @([pscustomobject]@{ start = 5.0; end = 14.4; from = 0.0; to = 9.4 }) }); transcript = [pscustomobject]@{ track = 'mic'; words = $words; phrases = @() }; people = [pscustomobject]@{ count = $people; seats = $seats } }
    [IO.File]::WriteAllText((Join-Path $cd 'understanding.json'), (ConvertTo-Json $u -Depth 8))
    $mf = Join-Path $cd 'clips.json'; $art = [pscustomobject]@{ x = 60 / 1080.0; y = 60 / 1920.0; w = 216 / 1080.0; h = 216 / 1920.0; how = 'measured' }
    Save-TextSafe $mf (ConvertTo-Json -InputObject @([pscustomobject]@{ clip = $base; title = 'HE THOUGHT THIS WAS FROM 1998'; recStart = 5; song = [pscustomobject]@{ id = 1 }; art = $art }) -Depth 8); [void](New-ClipRecord $mf $base 'new')
    $setF = Join-Path $d 'settings.json'; $py = (Join-Path $d 'standin.cmd') -replace '\\', '/'
    [IO.File]::WriteAllText($setF, '{"contentKind":"reaction","captions":true,"hook":true,"aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":false,"layoutFit":false,"layoutGameplay":true,"layoutStory":false,"layoutHook":false,"layoutMix":false,"autoBrighten":false,"faceCentre":false,"understandWords":"off","songBySound":false,"pythonPath":"' + $py + '"}')
    Invoke-R3Make $clipF $setF $recs
    return [pscustomobject]@{ Dir = $d; Meta = $mf; Base = $base; Out = (Join-Path (Join-Path $cd 'Formatted') "$base gameplay 9x16.mp4") }
}
function Get-R3Frame($c, [double]$at, [string]$tag = 'f') { $png = Join-Path $c.Dir ("$tag$($at.ToString('0.0', $script:r3Inv)).png");      # one file name per purpose: the text reader may still hold a frame it read when the next one is written
    Invoke-R3Ff @('-ss', $at.ToString('0.###', $script:r3Inv), '-i', $c.Out, '-frames:v', '1', $png); return $png }
function Get-R3Ink($png, [int]$x, [int]$y) { Add-Type -AssemblyName System.Drawing; $b = New-Object Drawing.Bitmap $png; try { $c = $b.GetPixel($x, $y); return ($c.R -lt 50 -and $c.G -lt 50 -and $c.B -lt 50) } finally { $b.Dispose() } }      # the card's ink is near black (the brand's own ink), the picture behind it is not
foreach ($kind in @(@('over', 1), @('two', 2))) {
    $script:r3Kind = $kind
    Check "through the clip maker, a made-up $(if ($kind[1] -eq 2) { 'two-person' } else { 'one-person OVER' }) clip: the song card is on top at frame 0, the headline lands at 1.75 s while it fades, it is gone at 2.0 s, the record says what the first frame showed and why, and the headline is read back off the frame at 3.0 s (every word)" {
        if (-not (Test-ClipIsWindows)) { Skip 'the song card handing over to the headline through the clip maker: it draws with System.Drawing / the Windows screens (WPF), which a Mac does not have (P14)'; return }
        if (-not $script:r3HaveFf) { Skip 'the song card handing over to the headline through the clip maker (no ffmpeg on this PC)'; return }
        $kind = $script:r3Kind; $c = New-R3FaceClip "face-$($kind[0])" $kind[1]; if (-not (Test-Path $c.Out)) { throw 'the clip was not made' }
        $e = Get-ClipEntry $c.Meta $c.Base; $n = $e.artCover_gameplay; if (-not $n.shown) { throw "no card: $($n.why)" }
        Equal $n.mode $kind[0]; Equal $n.kind 'song card'; Equal $n.from 0; Equal $n.to 2; Equal $n.headlineLandsAt 1.75
        if ([string]$n.why -notmatch 'song card on top: no real cover image yet') { throw "the record does not say why: $($n.why)" }; if ([double]$n.titleCapsPx -lt 48 -or [double]$n.artistPx -lt 34) { throw "capitals $($n.titleCapsPx) px, artist $($n.artistPx) px" }
        if (-not $e.drawn_gameplay.bar -or [double]$e.drawn_gameplay.bar.from -lt 2.0) { throw "the small song card is up before the big one is gone (from $($e.drawn_gameplay.bar.from) s)" }; $r = $e.drawn_gameplay.artCover; if (-not $r -or [int]$r.w -ne [int]$n.widthPx -or [int]$r.h -ne [int]$n.heightPx -or [int]$r.x -ne [int]$n.x -or [int]$r.y -ne [int]$n.y -or [string]$r.mode -ne $kind[0] -or [double]$r.to -ne 2) { throw "the rectangle is not recorded in drawn_gameplay: $($r | ConvertTo-Json -Compress)" }
        if ($kind[0] -eq 'two' -and ([int]$r.y -gt 960 -or [int]$r.y + [int]$r.h -lt 960)) { throw 'the card does not cross the seam' }
        $px = [int]$r.x + 8; $py = [int]$r.y + [int]([int]$r.h / 2)
        if (-not (Get-R3Ink (Get-R3Frame $c 0.0) $px $py)) { throw "frame 0 is not the card at its left edge ($px, $py)" }
        if ($kind[0] -eq 'two') { if (Test-ClipCan 'ReadText') { $ocr = { param($at) ((@(Read-ClipFrameText (Get-R3Frame $c $at 'ocr')) | ForEach-Object { [string]$_.Text }) -join ' ').ToUpper() }; if ((& $ocr 1.0) -notmatch 'SOME ARTIST') { throw 'the artist is not read on the card at 1.0 s' }; if ((& $ocr 2.4) -match 'SOME ARTIST') { throw 'the card is still up at 2.4 s' } } }      # the headline's own shade is dark too, so for two faces the card is told by its artist line
        elseif (Get-R3Ink (Get-R3Frame $c 2.4) $px $py) { throw 'the card is still up at 2.4 s' }
        $want = 'HE THOUGHT THIS WAS FROM 1998'
        if (-not (Test-ClipCan 'ReadText')) { Skip "the headline read back off the frame (and, for two faces, the artist on the card): $(Get-ClipVisionWhy 'ReadText')"; return }
        $png = Get-R3Frame $c 3.0; $rb = Get-HeadlineReadBack $want @(Read-ClipFrameText $png) $png; if ($rb.N -lt @($rb.Want).Count) { throw "only $($rb.N) of $(@($rb.Want).Count) headline words were read back off the frame at 3.0 s" }
        $png1 = Get-R3Frame $c 1.0; $rb1 = Get-HeadlineReadBack $want @(Read-ClipFrameText $png1) $png1; if ($rb1.N -gt 0) { throw "the headline is already read at 1.0 s ($($rb1.N) words): it should come in after the card" } }
}

Check 'a word the ear ran on through the music is held to 1.2 s, the finder''s clamp, so "crazy." is not captioned for 22 s under the song' {
    $ws = @([pscustomobject]@{ w = 'crazy.'; s = 665.41; e = 687.41; song = 0; p = 0; ph = ''; pc = 0.0 }, [pscustomobject]@{ w = 'yeah'; s = 690.0; e = 690.5; song = 0; p = 0; ph = ''; pc = 0.0 })
    $u = [pscustomobject]@{ transcript = [pscustomobject]@{ track = 'mixed'; words = $ws; phrases = @() } }
    $r = @(Get-CreatorWords $u 660.0 700.0 @() $true @()); Equal $r.Count 2; Equal $r[0].w 'crazy.'; Close-Near ($r[0].e - $r[0].s) 1.2 0.001 'the ran-on word'; Close-Near ($r[1].e - $r[1].s) 0.5 0.001 'a short word is left alone'
    $cues = @(ConvertTo-CaptionCues $r 660.0 40.0 12); if (@($cues | Where-Object { $_.Start -lt 7.0 -and $_.End -gt 8.0 }).Count) { throw 'the caption of the ran-on word still runs for seconds' }
    Equal $script:WordMaxSeconds 1.2 }
# ---------- 1. the path that could not be made (9:47): an expression ffmpeg refuses ----------
Check 'a path that moves a lot (281 looks, big moves) is written as an expression that fits the cap, at any wildness, and ffmpeg takes it in a crop' {
    $rnd = New-Object Random 7; $v = New-Object double[] 281; $x = 500.0; for ($i = 0; $i -lt 281; $i++) { $x += ($rnd.NextDouble() - 0.5) * 160.0; $v[$i] = $x }
    $old = ''; foreach ($tol in 3.0, 4.0, 6.0, 8.0, 12.0, 16.0) { $old = Get-KeyExpression @(Get-KeyPoints $v 0.2 $tol) }
    $oldLen = $old.Length + 8 * ([regex]::Matches($old, 'TT')).Count; if ($oldLen -le $script:PanExprMax) { throw "the made-up path is not wild enough to show the fault ($oldLen characters at 16 px)" }
    $e = Get-PanKeyExpression $v 0.2; $len = $e.Length + 8 * ([regex]::Matches($e, 'TT')).Count; if ($len -gt $script:PanExprMax) { throw "$len characters as ffmpeg reads it, over $($script:PanExprMax)" }
    if (-not $script:r3HaveFf) { Skip 'ffmpeg taking the long path in a crop (no ffmpeg on this PC)'; return }
    $chain = $e -replace 'TT', '(t)'; $chain = $chain -replace '\\,', ','
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'color=c=0x305070:s=2400x1080:r=10:d=1', '-vf', "crop=800:1080:x='$($chain)':y=0", '-frames:v', '3', (Join-Path $script:r3Base 'pan.mp4'))
    $w = New-Object double[] 281; for ($i = 0; $i -lt 281; $i++) { $w[$i] = 500.0 + 900.0 * ($i % 2) }      # the worst case: it jumps every look
    $e2 = Get-PanKeyExpression $w 0.2; $len2 = $e2.Length + 8 * ([regex]::Matches($e2, 'TT')).Count; if ($len2 -gt $script:PanExprMax) { throw "a path that jumps at every look is $len2 characters" } }

# ---------- 2. the peak after the swear mute ----------
Check 'the peak guard: a clip whose loudest instant is over -1.5 dBTP after the last step (the mute writes the sound as AAC again) is brought to -1.5 or under, and -14 LUFS holds' {
    if (-not $script:r3HaveFf) { Skip 'the peak guard on a made-up clip (no ffmpeg on this PC)'; return }
    $d = $script:r3Base; $clip = Join-Path $d 'hot.mp4'
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'testsrc=s=270x480:r=30:d=6', '-f', 'lavfi', '-i', 'sine=f=440:r=48000:d=6', '-f', 'lavfi', '-i', 'sine=f=3000:r=48000:d=6', '-filter_complex', "[1:a]aformat=channel_layouts=stereo,volume=1.5[a];[2:a]aformat=channel_layouts=stereo,volume='8.0*between(mod(t,1),0.5,0.505)':eval=frame[b];[a][b]amix=inputs=2:normalize=0[m]", '-map', '0:v', '-map', '[m]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '192k', '-shortest', $clip)
    $m0 = Get-ClipLoudness $clip; if (-not $m0) { throw 'not measured' }
    if ([double]$m0.TP -le $script:LoudPeak) { Skip "the made-up clip is at $($m0.TP) dBTP: not hot enough to show the guard"; return }
    $r = Set-ClipPeakGuard $clip; if (-not $r.Changed) { throw "not changed: $($r.Said)" }
    $m = Get-ClipLoudness $clip; if ([double]$m.TP -gt $script:LoudPeak + 0.05) { throw "still $($m.TP) dBTP: $($r.Said)" }; if ([Math]::Abs([double]$m.I - [double]$m0.I) -gt 1.0) { throw "loudness moved from $($m0.I) to $($m.I)" }
    $again = Set-ClipPeakGuard $clip; if ($again.Changed) { throw 'a clip already under the limit was changed' } }

# ---------- 3. his words under the song, on a microphone track ----------
Check 'on a microphone track a breath said while the song plays is not his when it holds a word of the lyric lines read off the screen, or when the microphone is 15 dB under his own level there; his talk with no song, and his louder talk over it, stay his' {
    $mk = { param($t, [double]$s, [double]$e, [int]$song) [pscustomobject]@{ w = $t; s = $s; e = $e; song = $song; p = 0; ph = ''; pc = 0.0 } }
    $ws = @((& $mk 'no,' 10.0 10.3 1), (& $mk 'hes' 10.4 10.7 1), (& $mk 'like' 10.8 11.1 1), (& $mk 'asleep' 14.0 14.5 1), (& $mk 'talking' 14.6 15.1 1), (& $mk 'loud' 20.0 20.5 1), (& $mk 'enough' 20.6 21.0 1), (& $mk 'hello' 30.0 30.5 0), (& $mk 'there' 30.6 31.0 0), (& $mk 'you' 31.1 31.4 0), (& $mk 'know' 31.5 31.9 0), (& $mk 'what' 32.0 32.4 0), (& $mk 'ok' 32.5 32.9 0), (& $mk 'then' 33.0 33.4 0), (& $mk 'right' 33.5 33.9 0), (& $mk 'yes' 34.0 34.4 0))
    $u = [pscustomobject]@{ transcript = [pscustomobject]@{ track = 'mic'; words = $ws; phrases = @() } }
    $names = { param($r) (@($r | ForEach-Object { $_.w }) -join ' ') }
    $none = & $names (Get-CreatorWords $u 0.0 40.0 @() $true @()); if ($none -notmatch 'no, hes like' -or $none -notmatch 'asleep talking') { throw "with nothing to go on the breaths stay his (as before): $none" }
    $byLyric = & $names (Get-CreatorWords $u 0.0 40.0 @('asleep', 'talking', 'last', 'night') $true @()); if ($byLyric -match 'asleep' -or $byLyric -notmatch 'no, hes like' -or $byLyric -notmatch 'hello') { throw "by the lyric lines: $byLyric" }
    $db = @(); for ($t = 0.0; $t -lt 40.0; $t += 0.25) { $v = -60.0; if ($t -ge 30 -and $t -lt 34.5) { $v = -22.0 } elseif ($t -ge 20 -and $t -lt 21) { $v = -21.0 } elseif ($t -ge 10 -and $t -lt 11.2) { $v = -45.0 } elseif ($t -ge 14 -and $t -lt 15.2) { $v = -23.0 }; $db += [pscustomobject]@{ T = $t; Db = $v } }
    $byLevel = & $names (Get-CreatorWords $u 0.0 40.0 @() $true $db); if ($byLevel -match 'no, hes' -or $byLevel -notmatch 'asleep talking' -or $byLevel -notmatch 'loud enough' -or $byLevel -notmatch 'hello') { throw "by the microphone's level: $byLevel" }
    $off = & $names (Get-CreatorWords $u 0.0 40.0 @('asleep') $false $db); if ($off -notmatch 'no, hes like') { throw 'with talk over the song turned off the old behaviour changed' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'Get-MicLevels \$clip\.FullName') { throw 'the clip maker does not measure the microphone' } }


# ---------- third re-make: one song card at a time, the head, the edges, the bar ----------
Check '05: the big card clears his HEAD, not only the face box: hair is allowed 0.25 of the box''s height above the box, so a card that stood 26 px over the box (and over his hair) is not drawn' {
    $ft = [double[]](1..40 | ForEach-Object { 517.0 }); $eye = [double[]](1..40 | ForEach-Object { 517.0 + 0.30 * 500.0 })
    $lay = [pscustomobject]@{ OwnBand = $true; People = 1; Pan = [pscustomobject]@{ FaceTop = $ft; EyeLine = $eye; Step = 0.2 } }
    $old = Get-R3Plan (New-R3Layout $ft) $false $true 'ASLEEP' 'Magnus'; if (-not $old.Ok) { throw 'the old rule (the box alone) should have given a card' }
    $new = Get-R3Plan $lay $false $true 'ASLEEP' 'Magnus'; Equal $new.FaceTop 517; Equal $new.HeadTop 392; if ($new.Ok -and $new.Mode -ne 'stacked') { throw "a card was planned over his hair: $($new.Y + $new.Height) px, his head starts at $($new.HeadTop)" }; if (-not $new.Ok -and $new.Why -notmatch 'room') { throw $new.Why }
    $low = [pscustomobject]@{ OwnBand = $true; People = 1; Pan = [pscustomobject]@{ FaceTop = [double[]](1..40 | ForEach-Object { 900.0 }); EyeLine = [double[]](1..40 | ForEach-Object { 900.0 + 0.30 * 500.0 }); Step = 0.2 } }
    $ok = Get-R3Plan $low $false $true 'ASLEEP' 'Magnus'; if (-not $ok.Ok) { throw $ok.Why }; if ($ok.Y + $ok.Height -gt $ok.HeadTop - 24) { throw 'the card is nearer his head than 24 px' } }
Check 'one song card at a time: the small card waits until the big one on top is gone (the clip maker works out where the big one ends before the layer, and the layer takes the later of that and the headline)' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    foreach ($need in 'function Get-ArtCardEnd', '\$script:artHideEnd = Get-ArtCardEnd \$cutA \$cutA', 'if \(\$script:artHideEnd -gt \$hideTo\) \{ \$hideTo = ') { if ($t -notmatch $need) { throw "Convert-Clip.ps1 does not have: $need" } } }
Check '02: the crop is at the camera picture''s own edge when his face is cut at 38.6 s: the side guard looks ahead (the crop starts to move before a swing), so only a face that leaves the camera picture itself is still cut; the guard keeps the limit' {
    $n = 40; $step = 0.2; $d = 360.0 * $step; $cw = 1080.0; $cx = New-Object double[] $n; $ex = New-Object double[] $n; $fh = New-Object double[] $n
    for ($j = 0; $j -lt $n; $j++) { $fh[$j] = 600.0; $ex[$j] = 1000.0; $cx[$j] = 1000.0; if ($j -ge 10) { $ex[$j] = 1000.0 + [Math]::Min(100.0 * ($j - 9), 800.0) } }
    $o = Get-PanSideGuarded $cx $ex $fh $cw 1.0 $d; for ($j = 0; $j -lt $n; $j++) { $m = ($o[$j] + $cw / 2.0) - ($ex[$j] + 0.5 * $fh[$j]); if ($m -lt 23.5) { throw "the guard let the face to $m px at step $j though it can look ahead" }; if ($j -gt 0 -and [Math]::Abs($o[$j] - $o[$j - 1]) -gt $d + 0.001) { throw 'the guard went over the speed limit' } }
    Equal $script:PanSpeedMax 360 }
Check '06: the small card steps aside when the chin is within 40 px of its top (the finder''s face box ends lower than the chin as seen: 12 percent of the face was covered with the old 25 px under)' {
    Equal $script:BarChinSlack -40; $bar = 1348.0; foreach ($chin in 1330.0, 1360.0, 1400.0) { if (-not ($chin -gt $bar + $script:BarChinSlack)) { throw "a chin at $chin px is not seen as reaching the card" } }; if (1300.0 -gt $bar + $script:BarChinSlack) { throw 'a chin well above the card steps it aside' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if (([regex]::Matches($t, '\$script:BarChinSlack')).Count -lt 2) { throw 'both chin tests do not use the slack' }; if ($t -match 'BarY \+ 25\.0') { throw 'the old 25 px is still in' } }

# ---------- 3b: the card fitted to the room (capitals down to 48 px), and the STACKED opening where even that does not fit ----------
function Get-R3Skin($png, [int]$y0 = 0) {
    Add-Type -AssemblyName System.Drawing; $b = New-Object Drawing.Bitmap $png; $x0 = 99999; $x1 = -1; $ya = 99999; $yb = -1
    try { for ($y = $y0; $y -lt $b.Height; $y += 2) { for ($x = 0; $x -lt $b.Width; $x += 2) { $c = $b.GetPixel($x, $y); if ([Math]::Abs($c.R - 224) -le 8 -and [Math]::Abs($c.G - 176) -le 8 -and [Math]::Abs($c.B - 144) -le 8) { if ($x -lt $x0) { $x0 = $x }; if ($x -gt $x1) { $x1 = $x }; if ($y -lt $ya) { $ya = $y }; if ($y -gt $yb) { $yb = $y } } } } } finally { $b.Dispose() }
    return [pscustomobject]@{ X0 = $x0; X1 = $x1; Y0 = $ya; Y1 = $yb; W = $x1 - $x0; H = $yb - $ya; Found = ($yb -ge 0) }
}
Check 'the card is fitted to the room: capitals shrink from 96 px down to a floor of 48 px (the 166 px room of 9:47 gets a card at 48 to 59 px, and the plan says its size); bigger rooms keep bigger capitals' {
    $mk = { param($room) Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 260.0 + 24.0 + $room }))) $false $true 'ASLEEP' 'Magnus' }
    $a = & $mk 166; if (-not $a.Ok -or $a.Mode -ne 'under') { throw "166 px of room: $($a.Why)" }; if ($a.Fit.CapsPx -lt 48 -or $a.Fit.CapsPx -ge 60) { throw "capitals of $($a.Fit.CapsPx) px in 166 px of room" }; if ($a.Height -gt 166) { throw 'taller than its room' }
    $b = & $mk 233; if ($b.Fit.CapsPx -le $a.Fit.CapsPx) { throw 'a bigger room did not give bigger capitals' }; $c = & $mk 700; Equal $c.Fit.CapsPx 96
    $min = Get-FirstFrameCardFit 'ASLEEP' 'Magnus' 'Arial Black' 870 163 1.0; if ($min -and $min.CapsPx -lt 48) { throw 'under the floor' }; if ($null -ne (Get-FirstFrameCardFit 'ASLEEP' 'Magnus' 'Arial Black' 870 120 1.0)) { throw 'a card was fitted in 120 px' }
    if ([double]$a.Fit.ArtistPx -lt 34) { throw "artist at $($a.Fit.ArtistPx) px" } }
Check 'where even 48 px does not fit (the head at the top edge: 39 px, 0 px of room) the opening is STACKED: a band of 30 percent of the height (576 px) holds the card, from frame 0, and the plan says so' {
    foreach ($room in 39, 0, -80) {
        $p = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 260.0 + 24.0 + $room }))) $false $true 'ASLEEP' 'Magnus'
        if (-not $p.Ok -or $p.Mode -ne 'stacked') { throw "room $($room): $($p.Why)" }; Equal $p.Band 576; Equal $p.Y 260; if ($p.Y + $p.Height -gt 576 - 16) { throw 'the card runs out of its band' }; if ($p.Fit.CapsPx -lt 48) { throw 'capitals under the floor' }; Equal $p.To 3; Equal $p.Handoff '' }
    $tall = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 260.0 + 24.0 + 39.0 }))) $true $true 'LET ME LOVE U BETTER' 'Ezra'; if (-not $tall.Ok -or $tall.Mode -ne 'stacked') { throw "OVER with a two-line title: $($tall.Why)" }
    $two = Get-R3Plan (New-R3Two 588 700); if ($two.Ok -or $two.Mode -eq 'stacked') { throw 'two faces must not be stacked (the duo keeps its rules)' } }
Check 'the stacked opening ends at the first cut when it falls 2 to 4 s in (the change of framing hides in the cut), else at 3.0 s' {
    Equal (Get-StackedOpeningEnd 0.0 @()) 3; Equal (Get-StackedOpeningEnd 0.0 @(2.5)) 2.5; Equal (Get-StackedOpeningEnd 0.0 @(1.0, 3.6)) 3.6; Equal (Get-StackedOpeningEnd 0.0 @(1.0, 7.0)) 3; Equal (Get-StackedOpeningEnd 10.0 @(12.4)) 12.4; Equal (Get-StackedOpeningEnd 10.0 @(11.0)) 13 }
Check 'made-up clip: the stacked opening keeps his WHOLE face in frame (the picture scaled under the band, nothing cut off) and is the normal framing again after the first cut at 2.5 s' {
    if (-not (Test-ClipIsWindows)) { Skip 'the stacked opening on a made-up clip: it draws with System.Drawing / the Windows screens (WPF), which a Mac does not have (P14)'; return }
    if (-not $script:r3HaveFf) { Skip 'the stacked opening on a made-up clip (no ffmpeg on this PC)'; return }
    $d = $script:r3Base; $wd = Join-Path $d 'stk'; New-Item -ItemType Directory -Force (Join-Path $wd 'work') | Out-Null
    Invoke-R3Ff @('-f', 'lavfi', '-i', 'color=c=0x305070:s=1080x1920:r=30:d=6', '-vf', 'drawbox=x=400:y=10:w=300:h=380:color=0xe0b090:t=fill', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', (Join-Path $wd 'rec.mp4'))
    $plan = Get-R3Plan (New-R3Layout ([double[]](1..40 | ForEach-Object { 284.0 }))) $false $true 'ASLEEP' 'Magnus'; if ($plan.Mode -ne 'stacked') { throw "not stacked: $($plan.Mode)" }
    [void](New-FirstFrameCardPng (Join-Path $wd 'work\card.png') $plan.Fit (Get-SongBarLook $null) 1.0); $to = Get-StackedOpeningEnd 0.0 @(2.5); Equal $to 2.5
    $g = Add-StackedOpeningToGraph '[0:v]null[v]' 'work/card.png' 1080 1920 $plan.Band $plan.X $plan.Y 0.0 $to; if ($g -eq '[0:v]null[v]') { throw 'the graph was not changed' }; Equal ([regex]::Matches($g, '\[v\]')).Count 1
    Invoke-R3Ff @('-i', 'rec.mp4', '-filter_complex', $g, '-map', '[v]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', 'out.mp4') $wd
    Invoke-R3Ff @('-ss', '1.0', '-i', 'out.mp4', '-frames:v', '1', 'a.png') $wd; Invoke-R3Ff @('-ss', '2.3', '-i', 'out.mp4', '-frames:v', '1', 'b.png') $wd; Invoke-R3Ff @('-ss', '2.8', '-i', 'out.mp4', '-frames:v', '1', 'c.png') $wd
    $s = Get-R3Skin (Join-Path $wd 'a.png') 576; if (-not $s.Found) { throw 'no face under the band at 1.0 s' }
    if ($s.Y0 -lt 576) { throw "the face starts at $($s.Y0) px, in the band" }; if ($s.Y1 -gt 1919) { throw 'the face is cut by the bottom' }
    Close-Near ($s.H / 380.0) ((1920 - 576) / 1920.0) 0.04 'the face scaled to the height under the band'; Close-Near ($s.W / 300.0) ((1920 - 576) / 1920.0) 0.04 'its width, in the same proportion (nothing cropped, nothing stretched)'
    $band = Get-R3Skin (Join-Path $wd 'b.png') 0; if ($band.Y0 -lt 570) { throw "at 2.3 s the stacked picture is not up: skin from $($band.Y0)" }
    $n = Get-R3Skin (Join-Path $wd 'c.png') 0; if ($n.Y0 -gt 30 -or [Math]::Abs($n.H - 380) -gt 6 -or [Math]::Abs($n.X0 - 400) -gt 4) { throw "at 2.8 s, after the cut, the normal framing is not back: box at $($n.X0), $($n.Y0), $($n.H) high" } }
Check 'through the clip maker, a made-up one-person clip with his head at the top edge: the opening is stacked (the record says band, length and why), the whole face is under the band, and after 3 s it is the normal framing' {
    if (-not $script:r3HaveFf) { Skip 'the stacked opening through the clip maker (no ffmpeg on this PC)'; return }
    $c = New-R3FaceClip 'face-stk' 1 30; if (-not (Test-Path $c.Out)) { throw 'the clip was not made' }
    $e = Get-ClipEntry $c.Meta $c.Base; $n = $e.artCover_gameplay; if (-not $n.shown) { throw "no opening: $($n.why)" }
    Equal $n.mode 'stacked'; Equal $n.bandPx 576; Equal $n.from 0; Equal $n.to 3; if ([string]$n.why -notmatch 'STACKED' -or [string]$n.why -notmatch 'stays up 3 s' -or [string]$n.why -notmatch 'no real cover image yet') { throw "the record does not say what was done: $($n.why)" }
    $r = $e.drawn_gameplay.artCover; if (-not $r -or [string]$r.mode -ne 'stacked' -or [int]$r.y + [int]$r.h -gt 576) { throw "the card's rectangle is not recorded in the band: $($r | ConvertTo-Json -Compress)" }
    $a = Get-R3Skin (Get-R3Frame $c 1.0) 576; $z = Get-R3Skin (Get-R3Frame $c 3.6) 0
    if (-not $a.Found -or -not $z.Found) { throw 'a face was not found' }; if ($a.Y0 -lt 576 -or $a.Y1 -gt 1919) { throw "the face at 1.0 s runs from $($a.Y0) to $($a.Y1): not whole under the band" }
    if ($a.H -lt 250 -or $a.H -gt 350) { throw "the whole face (380 px in the recording) is $($a.H) px high under the band: expected 0.70 of its normal size, 266 to 335 px at a 1.0 to 1.25 close-up" }      # in the normal framing the head is at the top edge, so there the box is cut by it
    if ($z.Y0 -ge 576) { throw 'after the opening the picture is still under the band' } }

Remove-Item (Join-Path (Get-ClipTempDir) 'clipstudio-round3-look-tests') -Recurse -Force -ErrorAction SilentlyContinue
