# Reading the right lines of a music player, and the song card on a finished clip (Understand-Recording.ps1:
# Find-PlayerClock, Get-WordsDoubt, Set-SongNames; Check-Clip.ps1: Get-SongCardVerdict and the song-card check).
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip, $root and $tmp.
# Not meant to be run by itself. Everything here is made up or is text read once off a real recording: no network,
# no AI, nothing is listened to. ASCII-only source.
Write-Output 'The song''s title and artist are the lines that stay the same (the lyric lines change):'
function New-PlayerLine([string]$text, [double]$x, [double]$y, [double]$w = 0.15, [double]$h = 0.03) { return [pscustomobject]@{ Text = $text; X = $x; Y = $y; W = $w; H = $h } }
function Get-PlayerLooks($samples) { return @((Find-PlayerClock $samples).Looks) }
# a player at the left: title and artist line at the top, lyric lines in the middle that change at every look, a clock at the bottom
function New-PlayerSamples([string[]]$titles, [string[]]$artists, [int]$from, [int]$count, [scriptblock]$lyricAt, [int[]]$clockAt = $null) {
    $o = @()
    for ($i = 0; $i -lt $count; $i++) {
        $k = $from + $i; $t = 10 * $k + 2; $lines = @()
        if ($titles[$k]) { $lines += New-PlayerLine $titles[$k] 0.11 0.049 0.09 0.024; $lines += New-PlayerLine $artists[$k] 0.083 0.082 0.145 0.023 }
        foreach ($l in @(& $lyricAt $k)) { $lines += $l }
        $el = 3 + 10 * $i; if ($clockAt) { $el = $clockAt[$k] }; $lines += New-PlayerLine ('{0}:{1:00}' -f [int][Math]::Floor($el / 60), ($el % 60)) 0.023 0.897 0.022 0.015
        $o += [pscustomobject]@{ T = $t; Lines = @($lines); Faces = @() } }
    return $o }
$lyricsMid = { param($k) @((New-PlayerLine "lyric line number $k one" 0.025 0.364 0.21), (New-PlayerLine "another line for look $k" 0.025 0.463 0.21), (New-PlayerLine "the lines just over the clock $k" 0.025 0.842 0.2)) }
$tt1 = @('Asleep Talking') * 8; $aa1 = @('Magnus Ferrell ' + [char]0x2014 + ' Asleep') * 8
Check 'the title is the line that stays at the top, not the lyric lines in the middle or just above the clock' {
    $lk = Get-PlayerLooks (New-PlayerSamples $tt1 $aa1 0 8 $lyricsMid)
    foreach ($k in $lk) { Equal $k.Title 'Asleep Talking'; Equal $k.ArtistLine ('Magnus Ferrell ' + [char]0x2014 + ' Asleep') }
    Equal @($lk[0].Labels).Count 2 }
Check 'a made-up player with the lyrics ABOVE the title and a lyric that holds still for two looks still gives the title (it stays through the song)' {
    $lyricsTop = { param($k) $l = @(New-PlayerLine "words that change $k" 0.025 0.30 0.2); if ($k -ge 3 -and $k -le 4) { $l += New-PlayerLine 'a line held still' 0.03 0.12 0.2; $l += New-PlayerLine 'for two looks' 0.03 0.16 0.12 }; $l }
    $s = @(); for ($k = 0; $k -lt 8; $k++) { $lines = @(& $lyricsTop $k); $lines += New-PlayerLine 'Test Song' 0.1 0.72 0.1 0.03; $lines += New-PlayerLine 'Some Artist - The Album' 0.08 0.765 0.2 0.03; $el = 3 + 10 * $k; $lines += New-PlayerLine ('0:{0:00}' -f $el) 0.023 0.897 0.022 0.015; $s += [pscustomobject]@{ T = 10 * $k + 2; Lines = @($lines); Faces = @() } }
    $lk = Get-PlayerLooks $s; foreach ($k in $lk) { Equal $k.Title 'Test Song'; Equal $k.ArtistLine 'Some Artist - The Album' } }
Check 'a title read a little wrong in one look is still one title: the reading seen most often' {
    $tt = @('Asleep Talking', 'Asleep Talking', 'Asleep Talkinq', 'Asleep Talking', 'Asleep Talking', 'Asleep Talking', 'Asleep Talking', 'Asleep Talking')
    $lk = Get-PlayerLooks (New-PlayerSamples $tt $aa1 0 8 $lyricsMid); foreach ($k in $lk) { Equal $k.Title 'Asleep Talking' }
    Equal @(Get-PlayedParts $lk).Count 1 }
Check 'lines seen in one look only are never taken for a name: no stable line, no title (the song stays unnamed)' {
    $tt = @(); $aa = @(); for ($k = 0; $k -lt 6; $k++) { $tt += @("Sunrise Boulevard","Quiet Harbour Lights","Maple and Thunder","Velvet Telephone","Orbit of Paper","Gravel Road Home")[$k]; $aa += @("Zed Quartet","Imelda Frost","Parker Vance","Lowtide Club","June Marlowe","Nine Elms")[$k] }
    $lk = Get-PlayerLooks (New-PlayerSamples $tt $aa 0 6 $lyricsMid); foreach ($k in $lk) { Equal $k.Title ''; Equal $k.ArtistLine ''; Equal @($k.Labels).Count 0 } }
Check 'a player whose title changes midway gives two titles, each the line that stayed through its own song' {
    $tt = @('First Song') * 4 + @('Second Song') * 4; $aa = @('Ann Artist - Album One') * 4 + @('Bob Band - Album Two') * 4; $clk = @(3, 13, 23, 33, 3, 13, 23, 33)
    $lk = Get-PlayerLooks (New-PlayerSamples $tt $aa 0 8 $lyricsMid $clk); Equal $lk[0].Title 'First Song'; Equal $lk[7].Title 'Second Song'; Equal $lk[7].ArtistLine 'Bob Band - Album Two'
    $parts = @(Get-PlayedParts $lk); Equal $parts.Count 2; Equal $parts[0].Title 'First Song'; Equal $parts[1].Title 'Second Song' }
# --- text read once off the real recording (2026-10-17 22-19-16, a lyric view at the left of the screen): the lines at the left, looks 62 to 102 and 472 to 512
$realFix = @(
    '62|0.1099|0.0491|0.0911|0.0241|Asleep Talking',
    '62|0.0826|0.0819|0.1451|0.0227|Magnus Ferrell {D} Asleep',
    '62|0.0250|0.3644|0.0688|0.0278|Tell me',
    '62|0.0253|0.4630|0.2135|0.0333|You''re on your way to',
    '62|0.0227|0.8972|0.0219|0.0153|0:03',
    '72|0.1102|0.0491|0.0909|0.0241|Asleep Talking',
    '72|0.0826|0.0819|0.1451|0.0222|Magnus Ferrell {D} Asleep',
    '72|0.0253|0.3667|0.2135|0.0333|You''re on ycur vupay to',
    '72|0.0250|0.5069|0.1612|0.0273|''Cause I nood va',
    '72|0.0539|0.6037|0.2279|0.0347|give mc come p-ince of',
    '72|0.0250|0.8417|0.1250|0.0333|12!here''d you',
    '72|0.0234|0.8972|0.0203|0.0153|0:13',
    '72|0.0232|0.9444|0.0185|0.0227|4))',
    '82|0.1099|0.0491|0.0911|0.0241|Asleep Talking',
    '82|0.0826|0.0819|0.1451|0.0227|Magnus Ferrell {D} Asleep',
    '82|0.0250|0.2681|0.1615|0.0343|''Cause I need ya',
    '82|0.0250|0.3648|0.2568|0.0352|To give me some poace of',
    '82|0.0250|0.4093|0.0477|0.0287|mind',
    '82|0.0253|0.5069|0.0854|0.0338|Ohl yeah',
    '82|0.0250|0.6032|0.1672|0.0343|''A''herc''d you go?',
    '82|0.0612|0.6986|0.1073|0.0282|wero fallin''',
    '82|0.0250|0.7949|0.1409|0.0347|Asleep talking',
    '82|0.0234|0.8972|0.0216|0.0153|0:24',
    '82|0.0229|0.9444|0.0190|0.0227|4))',
    '92|0.1099|0.0491|0.0911|0.0241|Asleep Talking',
    '92|0.0826|0.0819|0.1451|0.0227|Magnus Ferrell {D} Asleep',
    '92|0.0253|0.1718|0.1669|0.0347|'' 4.1hcrt2''cl you go?',
    '92|0.0247|0.2667|0.1443|0.0301|We were fallin''',
    '92|0.0250|0.3634|0.2398|0.0356|Asleep talking last night',
    '92|0.0250|0.4597|0.1818|0.0356|I''m having dreams',
    '92|0.0250|0.5560|0.1771|0.0356|''Bout tho morning',
    '92|0.0448|0.6528|0.2260|0.0352|II 11m holding you again',
    '92|0.0508|0.8472|0.1125|0.0278|u ''re Ivina v:',
    '92|0.0227|0.8972|0.0219|0.0153|0:33',
    '102|0.1099|0.0491|0.0911|0.0241|Asleep Talking',
    '102|0.0826|0.0819|0.1451|0.0227|Magnus Ferrell {D} Asleep',
    '102|0.0247|0.1704|0.1823|0.0361|I''m having dreams',
    '102|0.0245|0.2667|0.1781|0.0370|''Bout the morning',
    '102|0.0250|0.3634|0.2458|0.0356|Till 11m holding you again',
    '102|0.0250|0.4611|0.0966|0.0273|So toll mc',
    '102|0.0253|0.5579|0.2435|0.0352|You''re lying wide awake,',
    '102|0.0406|0.6986|0.2094|0.0282|,ause I hate still',
    '102|0.0385|0.7440|0.1435|0.0352|-eI your lipstic.''',
    '102|0.0227|0.8972|0.0219|0.0153|0:43',
    '122|0.1099|0.0491|0.0911|0.0241|Asleep Talking',
    '122|0.0826|0.0819|0.1451|0.0227|Magnus Ferrell {D} Asleep',
    '122|0.0247|0.2681|0.2445|0.0370|You''re lying wide awake,',
    '122|0.0247|0.3125|0.0242|0.0296|oh',
    '122|0.0250|0.4093|0.2250|0.0287|''Cause I hate that I still',
    '122|0.0250|0.4551|0.2576|0.0352|fecl your lipstick all on my',
    '122|0.0250|0.5000|0.0419|0.0278|facc',
    '122|0.0406|0.5968|0.1516|0.0343|[here''d you go?',
    '122|0.0617|0.6921|0.1068|0.0282|wero fallin''',
    '122|0.0987|0.7884|0.0773|0.0352|talking ''',
    '122|0.0227|0.8972|0.0219|0.0153|0:59',
    '132|0.1099|0.0491|0.0911|0.0241|Asleep Talking',
    '132|0.0826|0.0815|0.1451|0.0231|Magnus Ferrell {D} Asleep',
    '132|0.0247|0.2681|0.2445|0.0370|You''re lying wide awake,',
    '132|0.0247|0.3125|0.0242|0.0296|oh',
    '132|0.0250|0.4093|0.2247|0.0282|''Cause I hate that I still',
    '132|0.0227|0.8972|0.0219|0.0148|0:59',
    '472|0.0911|0.0500|0.1299|0.0194|Let Me Love U Better',
    '472|0.0826|0.0819|0.1466|0.0185|Ezra {D} Let Me Love U Be',
    '472|0.0250|0.3657|0.2237|0.0343|(If you) let mo love you',
    '472|0.0250|0.4093|0.1516|0.0282|bottcr than him',
    '472|0.0253|0.5074|0.2279|0.0347|Can''t no one love you r',
    '472|0.0385|0.6491|0.1867|0.0338|ee, I hoard through',
    '472|0.0417|0.6949|0.1674|0.0338|tcncl that you got',
    '472|0.0378|0.7394|0.1383|0.0338|,yncbody ncv.''',
    '472|0.0253|0.8356|0.1693|0.0343|(Got somcbodIJ n',
    '472|0.0234|0.8972|0.0211|0.0153|0:07',
    '482|0.0914|0.0505|0.1294|0.0185|Let Me Love U Better',
    '482|0.0826|0.0819|0.1466|0.0181|Ezra {D} Let Me Love U Be',
    '482|0.0247|0.2685|0.2242|0.0361|(If you) let me love you',
    '482|0.0247|0.3125|0.1523|0.0296|better than him',
    '482|0.0250|0.8366|0.1383|0.0338|That was fast,',
    '482|0.0245|0.8972|0.0198|0.0153|0:17',
    '492|0.0911|0.0500|0.1297|0.0194|Let Me Love U Better',
    '492|0.0826|0.0819|0.1466|0.0185|Ezra {D} Let Me Love U Be',
    '492|0.0247|0.2667|0.2180|0.0370|See, I heard through a',
    '492|0.0247|0.3120|0.1852|0.0370|friend that you got',
    '492|0.0247|0.3569|0.1523|0.0366|somebody new',
    '492|0.0250|0.4546|0.2062|0.0343|(Got somebody never)',
    '492|0.0247|0.5519|0.2070|0.0343|That was fast, hasn''t',
    '492|0.0250|0.5968|0.2440|0.0278|O''/cn boon a month or tvt',
    '492|0.0570|0.6921|0.2029|0.0347|11m asking you to toll',
    '492|0.0234|0.8972|0.0211|0.0153|0:27',
    '492|0.0229|0.9444|0.0190|0.0227|4))',
    '502|0.0914|0.0505|0.1294|0.0185|Let Me Love U Better',
    '502|0.0826|0.0824|0.1466|0.0176|Ezra Let Me Love U Be',
    '502|0.0247|0.2667|0.2357|0.0366|So 11m asking you to tell',
    '502|0.0247|0.3134|0.2552|0.0287|me what does he do that I',
    '502|0.0247|0.3579|0.0802|0.0282|can''t do',
    '502|0.0237|0.8977|0.0208|0.0144|0:37',
    '512|0.0911|0.0500|0.1297|0.0194|Let Me Love U Better',
    '512|0.0826|0.0819|0.1466|0.0185|Ezra {D} Let Me Love U Be',
    '512|0.0247|0.2681|0.2518|0.0370|(See, girl, you can''t deny)',
    '512|0.0247|0.3125|0.2589|0.0366|that I''m the man you need',
    '512|0.0250|0.4120|0.2130|0.0338|(l you v:anna bo',
    '512|0.0250|0.4551|0.2107|0.0347|nnine) wanna bo minc',
    '512|0.0250|0.5514|0.2094|0.0352|(''Cause I can see it in',
    '512|0.0141|0.5986|0.2203|0.0403|_ ''-tour eyes) that you''ra',
    '512|0.0448|0.6417|0.1305|0.0347|:ppy v:ith him',
    '512|0.0563|0.7407|0.0813|0.0338|don''t go',
    '512|0.0227|0.8972|0.0221|0.0153|0:44'
)
function ConvertFrom-PlayerFix($rows) {
    $by = [ordered]@{}; $ci = [Globalization.CultureInfo]::InvariantCulture
    foreach ($r in $rows) { $c = $r -split '\|', 6; $t = [double]$c[0]; if (-not $by.Contains($t)) { $by[$t] = @() }; $by[$t] += (New-PlayerLine ($c[5] -replace '\{D\}', [string][char]0x2014) ([double]::Parse($c[1], $ci)) ([double]::Parse($c[2], $ci)) ([double]::Parse($c[3], $ci)) ([double]::Parse($c[4], $ci))) }
    return @($by.Keys | ForEach-Object { [pscustomobject]@{ T = $_; Lines = @($by[$_]); Faces = @() } }) }
Check 'on text read off the real recording: "Asleep Talking" and "Let Me Love U Better" are read, not the lyric lines that were read before' {
    $lk = @(Get-PlayerLooks (ConvertFrom-PlayerFix $realFix)); $titles = @($lk | Where-Object { $_.Title } | ForEach-Object { $_.Title } | Select-Object -Unique); Equal ($titles -join ' / ') 'Asleep Talking / Let Me Love U Better'
    $arts = @($lk | Where-Object { $_.ArtistLine } | ForEach-Object { $_.ArtistLine } | Select-Object -Unique); Equal $arts.Count 2; Equal $arts[0] ('Magnus Ferrell ' + [char]0x2014 + ' Asleep'); if ($arts[1] -notmatch '^Ezra ') { throw $arts[1] }
    $parts = @(Get-PlayedParts $lk); if ($parts.Count -lt 2) { throw "only $($parts.Count) part(s)" }; Equal $parts[0].Title 'Asleep Talking'; Equal $parts[-1].Title 'Let Me Love U Better'
    foreach ($p in $parts) { if ($p.Title -match "here'd|morning|tour eyes") { throw "a lyric line was read as the title: $($p.Title)" } } }
Check 'and the names that come of it are the real ones: the artist and the album are split at the dash' {
    $lk = @(Get-PlayerLooks (ConvertFrom-PlayerFix $realFix)); $p = @(Get-PlayedParts $lk)[0]
    $s = [pscustomobject]@{ id = 1; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = $p.Title; artistLine = $p.ArtistLine }; bySound = $null }
    Set-SongNames @($s); Equal $s.title 'Asleep Talking'; Equal $s.artist 'Magnus Ferrell'; Equal $s.album 'Asleep'; Equal $s.titleHow 'read'; Equal $s.titleDoubt '' }

Write-Output 'An album that is the title cut off by the player:'
function New-NameSong([string]$title, [string]$artistLine) { return [pscustomobject]@{ id = 1; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = $title; artistLine = $artistLine }; bySound = $null } }
Check 'the album that is the title cut off in the middle of a word is dropped, and titleBy says so (the real second song: "Let Me Love U Be")' {
    $s = New-NameSong 'Let Me Love U Better' ('Ezra ' + [char]0x2014 + ' Let Me Love U Be'); Set-SongNames @($s)
    Equal $s.title 'Let Me Love U Better'; Equal $s.artist 'Ezra'; Equal $s.album ''; if ($s.titleBy -notmatch 'cut short by the width of the player' -or $s.titleBy -notmatch 'Let Me Love U Be') { throw $s.titleBy } }
Check 'an album that ends on a whole word of the title is kept ("Asleep" in "Asleep Talking")' {
    $s = New-NameSong 'Asleep Talking' ('Magnus Ferrell ' + [char]0x2014 + ' Asleep'); Set-SongNames @($s); Equal $s.album 'Asleep'; if ($s.titleBy -match 'cut short') { throw $s.titleBy }
    $s = New-NameSong 'Let Me Love U Better' ('Ezra ' + [char]0x2014 + ' Let Me Love U'); Set-SongNames @($s); Equal $s.album 'Let Me Love U' }
Check 'an album equal to the title is kept (a single named like its album)' {
    $s = New-NameSong 'Let Me Love U Better' ('Ezra ' + [char]0x2014 + ' Let Me Love U Better'); Set-SongNames @($s); Equal $s.album 'Let Me Love U Better'
    $s = New-NameSong 'Heartless' ('Some Band ' + [char]0x2014 + ' Heartless'); Set-SongNames @($s); Equal $s.album 'Heartless' }
Check 'an unrelated album is kept' {
    $s = New-NameSong 'Test Song' 'Some Artist - The Album'; Set-SongNames @($s); Equal $s.album 'The Album' }

Check 'on text read off the real recording: the second song (Ezra) gets no album, the first keeps "Asleep"' {
    $lk = @(Get-PlayerLooks (ConvertFrom-PlayerFix $realFix)); $ps = @(Get-PlayedParts $lk); $names = @()
    foreach ($p in @($ps[0], $ps[-1])) { $s = New-NameSong $p.Title $p.ArtistLine; Set-SongNames @($s); $names += $s }
    Equal $names[0].album 'Asleep'; Equal $names[1].title 'Let Me Love U Better'; Equal $names[1].artist 'Ezra'; Equal $names[1].album '' }

Write-Output 'A song title has to be real words:'
Check 'a read that is mostly symbols, digits or broken fragments is not a title, and the reason is in plain words' {
    foreach ($bad in "12!here'd you", '- out tho morning', ",yncbody ncv.'", '!!!', '<<>> ## 12', '[he man in you- :orlal') { $w = Get-WordsDoubt $bad; if (-not $w) { throw "accepted: $bad" } }
    if ((Get-WordsDoubt "12!here'd you") -notmatch 'symbols, digits mixed into letters, or broken fragments') { throw (Get-WordsDoubt "12!here'd you") }
    if ((Get-WordsDoubt '!!!') -notmatch 'no real word') { throw (Get-WordsDoubt '!!!') } }
Check 'real titles pass, numbers and apostrophes and a short word among them included' {
    foreach ($ok in 'Asleep Talking', 'Let Me Love U Better', '7 rings', '21 Guns', 'Mr. Brightside', "Don't Stop Believin'", 'Hymn for the Weekend', 'Rock & Roll', 'Heartless', 'I Wanna Be Yours') { $w = Get-WordsDoubt $ok; if ($w) { throw "refused $ok : $w" } } }
Check 'accented letters are letters: real names with them pass, and a long run with no vowel at all is still a fragment' {
    $e = [char]0xE9; $names = @(('Beyonc' + $e), ('D' + $e + 'j' + [char]0xE0 + ' Vu'), ('Se' + [char]0xF1 + 'orita'), ('Sigur R' + [char]0xF3 + 's'), ('Mot' + [char]0xF6 + 'rhead'), ('Caf' + $e + ' del Mar'))
    foreach ($n in $names) { $w = Get-WordsDoubt $n; if ($w) { throw "refused $n : $w" } }
    foreach ($bad in "12!here'd you", '- out tho morning', ",yncbody ncv.'", ('Bcdfgh Kl' + $e + 'p')) { if (-not (Get-WordsDoubt $bad)) { throw "accepted: $bad" } } }
Check 'an accented title and artist are kept by Set-SongNames, not refused' {
    $s = New-NameSong ('Se' + [char]0xF1 + 'orita') ('Sigur R' + [char]0xF3 + 's ' + [char]0x2014 + ' Valtari'); Set-SongNames @($s)
    Equal $s.title ('Se' + [char]0xF1 + 'orita'); Equal $s.artist ('Sigur R' + [char]0xF3 + 's'); Equal $s.album 'Valtari'; Equal $s.titleDoubt '' }
Check 'a title that is not real words is left empty, with titleDoubt saying why (a name is never guessed), and the player''s other facts are kept' {
    $s = [pscustomobject]@{ id = 1; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = "12!here'd you"; artistLine = '' }; bySound = $null }
    Set-SongNames @($s); Equal $s.title ''; Equal $s.artist ''; Equal $s.titleHow ''; if ($s.titleDoubt -notmatch 'is not a title' -or $s.titleDoubt -notmatch 'never guessed') { throw $s.titleDoubt }; if ($s.titleBy -notmatch 'not established') { throw $s.titleBy }; Equal $s.onScreen.titleLine "12!here'd you" }
Check 'a good title with an artist line that is not a name keeps its title and gives no artist' {
    $s = [pscustomobject]@{ id = 1; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = 'Asleep Talking'; artistLine = "(Got somcb0dIJ n ## 4 7" }; bySound = $null }
    Set-SongNames @($s); Equal $s.title 'Asleep Talking'; Equal $s.artist ''; Equal $s.titleDoubt ''; if ($s.titleBy -notmatch 'no artist is given') { throw $s.titleBy } }

Write-Output 'The song card on a finished clip must show the title that was established:'
function New-CardSong([string]$title, [string]$artist = '', [string]$doubt = '') { return [pscustomobject]@{ id = 1; title = $title; artist = $artist; titleDoubt = $doubt } }
function New-CardBar([string]$title, [string]$artist = '') { return [pscustomobject]@{ x = 70; y = 500; w = 400; h = 160; title = $title; artist = $artist } }
$cardRead = { param($t, $lines) [pscustomobject]@{ T = $t; Lines = @($lines) } }
Check 'a song with no established title has no card, and that passes' { $v = Get-SongCardVerdict (New-CardSong '') $null @() $true; Equal $v.Result 'pass'; if ($v.Said -notmatch 'no sure title') { throw $v.Said }; Equal (Get-SongCardVerdict $null $null @() $true).Result 'pass' }
Check 'a card on a song with no established title FAILS, in plain words' { $v = Get-SongCardVerdict (New-CardSong '') (New-CardBar '- OUT THO MORNING' "Till I'm holdince") @() $true; Equal $v.Result 'fail'; if ($v.Said -notmatch 'no sure title' -or $v.Said -notmatch 'no song card' -or $v.Said -notmatch 'OUT THO MORNING') { throw $v.Said } }
Check 'a card on a doubtful title FAILS, even when the title is there' { $v = Get-SongCardVerdict (New-CardSong 'Some Title' 'Some Artist' 'the screen says one thing and the sound another') (New-CardBar 'Some Title' 'Some Artist') @() $true; Equal $v.Result 'fail'; if ($v.Said -notmatch 'the screen says one thing') { throw $v.Said }
    $v = Get-SongCardVerdict (New-CardSong "12!here'd you") (New-CardBar "12!here'd you") @() $true; Equal $v.Result 'fail'; if ($v.Said -notmatch 'does not read as real words') { throw $v.Said } }
Check 'a card with any other text than the established title FAILS: it says what the card shows and what the title is' { $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking' 'Magnus Ferrell') (New-CardBar '- OUT THO MORNING' "Till I'm holdince") @() $true; Equal $v.Result 'fail'; if ($v.Said -notmatch 'OUT THO MORNING' -or $v.Said -notmatch 'Asleep Talking') { throw $v.Said }
    $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking' 'Magnus Ferrell') (New-CardBar 'Asleep Talking' 'Somebody Else') @() $true; Equal $v.Result 'fail'; if ($v.Said -notmatch 'artist') { throw $v.Said } }
Check 'a song with a title but no card FAILS' { $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking') $null @() $true; Equal $v.Result 'fail'; if ($v.Said -notmatch 'carries no song card') { throw $v.Said } }
Check 'the right card passes when the title is read back off the frames, and says "not checked" when it cannot be read back' {
    $good = @((& $cardRead 1.0 @('Asleep Talking', 'Magnus Ferrell Asleep')), (& $cardRead 5.0 @('ASLEEP TALKING', 'Magnus Ferrell Asleep', '0:12')))
    $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking' 'Magnus Ferrell') (New-CardBar 'Asleep Talking' 'Magnus Ferrell') $good $true; Equal $v.Result 'pass'; if ($v.Value -notmatch 'read back in the card on 2 of 2 frames') { throw $v.Value }
    $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking' 'Magnus Ferrell') (New-CardBar 'Asleep Talking' 'Magnus Ferrell') $null $true; Equal $v.Result 'not checked'
    $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking' 'Magnus Ferrell') (New-CardBar 'Asleep Talking' 'Magnus Ferrell') @((& $cardRead 1.0 @())) $true; Equal $v.Result 'not checked'
    $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking') (New-CardBar 'Asleep Talking') $good $false; Equal $v.Result 'not checked' }
Check 'a card whose frames read other text FAILS, and names the frame' {
    $bad = @((& $cardRead 1.0 @('OUT THO MORNING', "Till I'm holdince")), (& $cardRead 5.0 @('OUT THO MORNING', "Till I'm holdince")), (& $cardRead 9.0 @('Asleep Talking')))
    $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking') (New-CardBar 'Asleep Talking') $bad $true; Equal $v.Result 'fail'; Equal $v.BadAt 1; if ($v.Said -notmatch 'OUT THO MORNING') { throw $v.Said } }
Check 'the card is read only on frames where it is shown: a frame before it comes up (the headline is in its box) is not looked at' {
    $bar = New-CardBar 'Let Me Love U Better' 'Ezra'; $bar | Add-Member -NotePropertyName from -NotePropertyValue 2.4 -Force
    $reads = @((& $cardRead 0.0 @('INSTANT STANK', 'FACE ON THIS LINE')), (& $cardRead 3.1 @('LET ME LOVE U BETTER', 'Ezra')), (& $cardRead 6.0 @('LET ME LOVE U BETTER')))
    $v = Get-SongCardVerdict (New-CardSong 'Let Me Love U Better' 'Ezra') $bar $reads $true; Equal $v.Result 'pass'; if ($v.Value -notmatch 'read back in the card on 2 of 2 frames' -or $v.Value -notmatch '1 frame\(s\) with the card away') { throw $v.Value }
    $old = New-CardBar 'Let Me Love U Better' 'Ezra'; $v2 = Get-SongCardVerdict (New-CardSong 'Let Me Love U Better' 'Ezra') $old $reads $true; Equal $v2.Result 'pass'      # no note kept: the card is taken to be shown throughout, and the frame at 0.0 is one frame in three, so two of three still pass
    $v3 = Get-SongCardVerdict (New-CardSong 'Let Me Love U Better' 'Ezra') $bar @((& $cardRead 0.0 @('INSTANT STANK', 'FACE ON THIS LINE')), (& $cardRead 1.0 @('INSTANT STANK'))) $true; Equal $v3.Result 'not checked'; if ($v3.Said -notmatch 'not on screen on any frame') { throw $v3.Said } }
Check 'a card that steps aside for a caption is not looked for where the caption stands, and a wrong card on a frame where it is shown still fails' {
    $bar = New-CardBar 'Asleep Talking' 'Magnus Ferrell'; $bar | Add-Member -NotePropertyName from -NotePropertyValue 0.0 -Force; $bar | Add-Member -NotePropertyName gone -NotePropertyValue @([pscustomobject]@{ a = 4.0; b = 9.0 }) -Force
    if (Test-BarShownAt $bar 5.0) { throw 'the card is shown in the middle of its stretch away' }; if (-not (Test-BarShownAt $bar 3.0) -or -not (Test-BarShownAt $bar 9.5)) { throw 'the card is away outside its stretch' }
    $sp = @(Get-BarShownSpans $bar 12.0); Equal $sp.Count 2; if ([Math]::Abs($sp[0].B - 3.98) -gt 0.001 -or [Math]::Abs($sp[1].A - 9.02) -gt 0.001 -or $sp[1].B -ne 12) { throw "the stretches it is shown for: $((($sp | ForEach-Object { "$($_.A)-$($_.B)" }) -join ' '))" }
    $caption = @((& $cardRead 5.0 @('like where his vocals')), (& $cardRead 6.0 @('sit is so')), (& $cardRead 2.0 @('ASLEEP TALKING', 'Magnus Ferrell')))
    $v = Get-SongCardVerdict (New-CardSong 'Asleep Talking' 'Magnus Ferrell') $bar $caption $true; Equal $v.Result 'pass'; if ($v.Value -notmatch 'read back in the card on 1 of 1 frames') { throw $v.Value }
    $v2 = Get-SongCardVerdict (New-CardSong 'Asleep Talking' 'Magnus Ferrell') $bar @((& $cardRead 2.0 @('OUT THO MORNING')), (& $cardRead 10.0 @('OUT THO MORNING'))) $true; Equal $v2.Result 'fail' }
Check 'the card''s waiting and stepping aside are noted on the clock of the version as made, and the check moves them onto the finished clip through the cuts' {
    $map = [pscustomobject]@{ s0 = 0.4; e = 37.38; T0 = 0.0; cuts = @([pscustomobject]@{ from = 6.0; to = 11.02 }, [pscustomobject]@{ from = 14.81; to = 18.7 }); open = $null }
    $bar = New-CardBar 'Asleep Talking' 'Magnus Ferrell'; $bar | Add-Member -NotePropertyName clock -NotePropertyValue 'version' -Force; $bar | Add-Member -NotePropertyName from -NotePropertyValue 3.2 -Force
    $bar | Add-Member -NotePropertyName gone -NotePropertyValue @([pscustomobject]@{ a = 9.8; b = 12.0 }, [pscustomobject]@{ a = 20.0; b = 22.0 }) -Force
    $f = Convert-BarClock $bar $map; Equal $f.clock 'finished'; if ([Math]::Abs($f.from - 3.2) -gt 0.001) { throw "from is $($f.from)" }
    if ([Math]::Abs($f.gone[0].a - 5.6) -gt 0.001 -or [Math]::Abs($f.gone[0].b - 6.98) -gt 0.001) { throw "a stretch that starts inside a cut starts where the cut was: $($f.gone[0].a) to $($f.gone[0].b)" }
    if ([Math]::Abs($f.gone[1].a - (20.4 - 0.4 - 5.02 - 3.89)) -gt 0.001) { throw "a stretch after two cuts: $($f.gone[1].a)" }
    if (Test-BarShownAt $f 6.0) { throw 'the card is shown at 6.0 s, where its stretch away is' }; if (-not (Test-BarShownAt $f 4.0)) { throw 'the card is away at 4 s' }
    $same = Convert-BarClock (New-CardBar 'Asleep Talking') $map; if ($same.PSObject.Properties['clock']) { throw 'a note with no clock was converted' } }
Check 'the clip maker records when the card waits and where it steps aside, and the check looks at frames where it is shown' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'from = \[Math\]::Round\(\[double\]\$layer\.Bar\.HideUntil, 2\); gone = ') { throw 'drawn.bar has no from and gone' }
    $c = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')); if ($c -notmatch 'if \(\$bar -and \(Test-BarShownAt \$bar \$lk\.T\)\)' -or $c -notmatch '\$cardLooks') { throw 'the check counts the card where it is not shown' } }
Check 'the check is in the list of every clip''s checks, for Reactions clips' { $t = [IO.File]::ReadAllText((Join-Path $root 'Check-Clip.ps1')); foreach ($need in "'song-card' = 'The song card shows the song''s title'", "& `$add 'song-card'", '#   song-card ') { if (-not $t.Contains($need)) { throw "Check-Clip.ps1 no longer has: $need" } } }
if (-not (Get-Command New-CheckClip -ErrorAction SilentlyContinue)) { Skip 'the song-card check on made-up finished clips: ffmpeg was not found on this PC' }
elseif (-not (Get-ScreenReader)) { Skip 'the song-card check on made-up finished clips: the text reader built into Windows is not available on this PC' }
else {
    $cardFont = "fontfile='C\:/Windows/Fonts/arialbd.ttf'"
    $cardVideo = "color=c=0x303840:s=540x960:r=30:d=4,drawtext=$($cardFont):text='Test Song':x=90:y=520:fontsize=54:fontcolor=white,drawtext=$($cardFont):text='Some Artist':x=90:y=600:fontsize=40:fontcolor=white"
    $cardMap = [pscustomobject]@{ s0 = 0; e = 4; T0 = 0; cuts = @(); open = $null }
    function New-CardDrawn($bar) { return [pscustomobject]@{ captions = @(); captionsFrom = 'none'; headline = $null; bar = $bar; ending = ''; faces = $false; people = 0 } }
    function New-CardMeta($bar) { return [pscustomobject]@{ recStart = 100.0; recLength = 26.0; song = [pscustomobject]@{ id = 1 }; map_fill = $cardMap; drawn_fill = (New-CardDrawn $bar) } }
    $script:cardClip = $null
    Check 'on a finished clip: the card that shows the established title, read back off the frames, passes the song-card check' {
        $script:cardClip = New-CheckClip 'card' $cardVideo 'sine=f=300:r=48000:d=4' (New-CardMeta (New-CardBar 'Test Song' 'Some Artist')) (New-CheckU)
        $r = Test-FinishedClip $script:cardClip -NoSave; $c = Get-CheckOf $r 'song-card'; Equal $c.result 'pass'; if ($c.value -notmatch 'read back in the card on [1-9]') { throw $c.value }; Equal @($r.checks).Count 14 }
    Check 'a card whose title is not the one established FAILS the check on the finished clip, and the clip needs a look' {
        $u2 = New-CheckU; $u2.songs[0].title = 'Asleep Talking'; $u2.songs[0].artist = 'Magnus Ferrell'; Set-CheckNotes $script:cardClip (New-CardMeta (New-CardBar 'Test Song' 'Some Artist')) $u2
        $r = Test-FinishedClip $script:cardClip -NoSave; $c = Get-CheckOf $r 'song-card'; Equal $c.result 'fail'; if ($c.said -notmatch 'Test Song' -or $c.said -notmatch 'Asleep Talking') { throw $c.said }; Equal $r.result 'needs a look'; if (@($r.reasons | Where-Object { $_ -match '^The song card shows the song''s title: ' }).Count -ne 1) { throw ($r.reasons -join ' | ') } }
    Check 'the card as the frames show it is held too, not only what was recorded: the record says the right title, the frame reads another' {
        $f2 = New-CheckClip 'cardframe' ($cardVideo -replace 'Test Song', 'OUT THO MORNING') 'sine=f=300:r=48000:d=4' (New-CardMeta (New-CardBar 'Test Song' 'Some Artist')) (New-CheckU)
        $r = Test-FinishedClip $f2 -NoSave; $c = Get-CheckOf $r 'song-card'; Equal $c.result 'fail'; if ($c.said -notmatch 'should show "Test Song"') { throw $c.said }; if ($c.said -notmatch '(?i)OUT THO') { throw $c.said } }
    Check 'an unnamed song with no card passes the check on the finished clip; a doubtful title with a card fails it' {
        $u3 = New-CheckU; $u3.songs[0].title = ''; $u3.songs[0].artist = ''; Set-CheckNotes $script:cardClip (New-CardMeta $null) $u3; Equal (Get-CheckOf (Test-FinishedClip $script:cardClip -NoSave) 'song-card').result 'pass'
        $u3.songs[0] | Add-Member -NotePropertyName titleDoubt -NotePropertyValue 'The player on screen reads one thing but its sound was recognised as another.' -Force; Set-CheckNotes $script:cardClip (New-CardMeta (New-CardBar 'Test Song' 'Some Artist')) $u3
        $c = Get-CheckOf (Test-FinishedClip $script:cardClip -NoSave) 'song-card'; Equal $c.result 'fail'; if ($c.said -notmatch 'no sure title') { throw $c.said } }
}
