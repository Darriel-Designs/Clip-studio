# Lettering without System.Drawing (Text.ps1), the reader and finder through one door (Vision.ps1), and the frames read once
# (Image.ps1's shared copy). Three kinds of check:
#   - the new code itself, under BOTH hosts (font files read, the card drawn, the reader's contract with a stand-in helper,
#     what a machine without a reader is told, the shared frame);
#   - THE TWO ROUTES COMPARED, under Windows PowerShell 5.1 only: GDI+ and the font files measure the same strings in the
#     same process (widths, capital heights, the card's fit) and the two cards are drawn (their boxes compared). Under 7
#     these say SKIPPED;
#   - the reader and finder built into Windows read a card back, in this process (5.1) or through the 5.1 child (7).
# Dot-sourced by Run-Tests.ps1 after the app files are loaded (Check, Equal, Skip, $root, $tmp come from there). ASCII-only source.
Write-Output 'Lettering and reading without System.Drawing or WinRT in this process (Text.ps1, Vision.ps1):'
$txT = Join-Path $tmp ('text-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $txT | Out-Null
$txCore = ($PSVersionTable.PSEdition -eq 'Core')
function Invoke-TxRaw([scriptblock]$do) { $had = $env:CLIP_IMAGE_ROUTE; try { $env:CLIP_IMAGE_ROUTE = 'raw'; & $do } finally { $env:CLIP_IMAGE_ROUTE = $had } }
function Invoke-TxOld([scriptblock]$do) { $had = $env:CLIP_IMAGE_ROUTE; try { $env:CLIP_IMAGE_ROUTE = $null; & $do } finally { $env:CLIP_IMAGE_ROUTE = $had } }
function Skip-TxOn7 { if ($txCore) { Skip 'the old System.Drawing lettering is compared only under Windows PowerShell 5.1'; return $true }; return $false }
$script:txFonts = @(@('Arial Black', 'Segoe UI Semibold', 'Arial', 'Impact', 'Anton', 'Bahnschrift') | Where-Object { Get-ClipFontFace $_ 400 })
$script:txStrings = @('LET ME LOVE U BETTER', 'Asleep Talking', 'Magnus Ferrell', 'Ezra', 'He thought this was from 1998', 'No, no, no.', 'IT''S 3:07 AM -- 100% REAL?!', ('Beyonc' + [char]0xE9 + ' ' + [char]0xC9 + 'toile'), 'a a')      # no trailing space: GDI+ counts one only after Get-FirstFrameCardFit has set MeasureTrailingSpaces on the shared GenericTypographic (night 4)
# A made-up title on a card, from the new route; used by several checks.
function New-TxCard([string]$path, [string]$title = 'ASLEEP TALKING', [string]$artist = 'Magnus Ferrell') {
    $font = $(if (Get-ClipFontFace 'Arial Black' 700) { 'Arial Black' } else { 'Arial' })
    $fit = Invoke-TxRaw { Get-FirstFrameCardFit $title $artist $font 870 300 1.0 }; if (-not $fit) { throw 'no card fitted' }
    $look = [pscustomobject]@{ Ink = '#0B0B0D'; Paper = '#FFFFFF'; Accent = '#FFE600' }
    [void](Invoke-TxRaw { New-FirstFrameCardPng $path $fit $look 1.0 }); return $fit
}

Check 'the font files: the app''s own Fonts folder and the machine''s are read, each face named from its own name table' {
    $fam = @(Get-ClipFontFamilies); foreach ($n in 'Inter', 'Barlow Condensed', 'JetBrains Mono') { if ($fam -notcontains $n) { throw "$n (in the app's Fonts folder) is not listed" } }
    if ([ClipStudio.FontBook]::Unreadable.Count) { throw "unreadable: $([ClipStudio.FontBook]::Unreadable -join ', ')" }
    $sy = $false; $i = [ClipStudio.FontBook]::Find('Inter', 700, $true, [ref]$sy); if (-not $i -or $i.Weight -ne 700) { throw "Inter Bold from the app: $i" }
    $inst = @([ClipStudio.FontBook]::Faces | Where-Object { $_.Family -eq 'Inter' -and -not $_.App }).Count
    if (-not $inst -and [ClipStudio.FontBook]::Find('Inter', 700, [ref]$sy)) { throw 'a face only in the app''s folder was measured as if installed' }
    $jb = @([ClipStudio.FontBook]::Faces | Where-Object { $_.Family -eq 'JetBrains Mono' })[0]; if (-not $jb.Variable) { throw 'JetBrains Mono is a variable font and was not seen as one' }
    $h = $i.Glyph([int][char]'H'); if ($h -le 0 -or $i.Advance($h) -le 0 -or -not $i.Box($h)) { throw 'the H of Inter Bold has no glyph, advance or box' }
    if ($i.Glyph(0x1F525) -ne 0) { throw 'Inter has no fire emoji, but a glyph was found' } }
Check 'the brand''s typefaces off GDI+: the font files of the app and the machine; a made-up face is not found' {
    $old = $script:InstalledFontNames; try { $script:InstalledFontNames = $null; Invoke-TxRaw { if (-not (Test-BrandFont 'Inter')) { throw 'Inter (the app''s own) not offered' }; if (Test-BrandFont 'No Such Typeface 123') { throw 'a made-up face was found' }; if (-not (Test-BrandFont '')) { throw 'nothing needed failed' }; if (@(Get-BrandPairNames) -notcontains 'swiss') { throw 'swiss missing' } } } finally { $script:InstalledFontNames = $old } }
Check 'BOTH ROUTES: text widths, capital heights and caption font sizes are GDI+''s on every face installed here (within 0.01 px)' {
    if (Skip-TxOn7) { return }; if (-not $script:txFonts.Count) { Skip 'none of the faces compared is installed'; return }
    foreach ($f in $script:txFonts) {
        foreach ($s in $script:txStrings) { foreach ($fs in 80.0, 157.0) { $o = Invoke-TxOld { Get-CaptionTextWidth $f $fs $s }; $w = Invoke-TxRaw { Get-CaptionTextWidth $f $fs $s }; if ([Math]::Abs($o - $w) -gt 0.01) { throw "$f at $fs '$s': GDI+ $o, the font file $w" } } }
        foreach ($lp in 64, 80, 96) { $script:CapRatio.Remove($f); $script:CapRatioRaw.Remove($f); Equal (Invoke-TxRaw { Get-CapFontSize $f $lp }) (Invoke-TxOld { Get-CapFontSize $f $lp }) }
        $a = Invoke-TxOld { Get-TextCapsRatio $f }; $b = Invoke-TxRaw { Get-TextCapsRatio $f }; if ([Math]::Abs($a - $b) -gt 0.0001) { throw "$f capitals: GDI+ $a, the font file $b" }
    } }
Check 'BOTH ROUTES: the song card is fitted the same (lines, sizes, width, height) on the faces installed here' {
    if (Skip-TxOn7) { return }
    foreach ($f in $script:txFonts) { foreach ($t in @(@('Let Me Love U Better', 'Ezra'), @('Asleep Talking', 'Magnus Ferrell'), @('A', 'A Very Long Artist Name And Friends'))) { foreach ($mh in 150.0, 214.0, 300.0, 337.0) {
        $o = Invoke-TxOld { Get-FirstFrameCardFit $t[0] $t[1] $f 870 $mh 1.0 }; $w = Invoke-TxRaw { Get-FirstFrameCardFit $t[0] $t[1] $f 870 $mh 1.0 }
        $so = $(if ($o) { "$(@($o.Lines) -join '|') $($o.TitlePx) $($o.CapsPx) $($o.ArtistPx) $($o.W) $($o.H)" } else { 'none' }); $sw = $(if ($w) { "$(@($w.Lines) -join '|') $($w.TitlePx) $($w.CapsPx) $($w.ArtistPx) $($w.W) $($w.H)" } else { 'none' })
        if ($so -ne $sw) { throw "$f '$($t[0])' in $mh px: GDI+ [$so], the font file [$sw]" } } } } }
Check 'the song card drawn without GDI+: its size, its dark ground, the title in the paper colour centred, the artist in the accent under it' {
    $p = Join-Path $txT 'card.png'; $fit = New-TxCard $p; $px = [ClipStudio.Pixels]::Read($p); Equal "$($px.Width)x$($px.Height)" "$($fit.W)x$($fit.H)"
    $g = $px.Pixel([int]($px.Width / 2), $px.Height - 6); if ($g[0] -gt 20 -or $g[3] -lt 230) { throw "the ground is $($g -join ',')" }
    Equal (($px.Pixel(0, 0)) -join ',') '0,0,0,0'
    $x0 = $px.Width; $x1 = -1; $ay = -1; $ty1 = -1; $b = $px.Bgra
    for ($y = 0; $y -lt $px.Height; $y++) { for ($x = 0; $x -lt $px.Width; $x++) { $q = ($y * $px.Width + $x) * 4
        if ($b[$q] -gt 230 -and $b[$q + 1] -gt 230 -and $b[$q + 2] -gt 230) { if ($x -lt $x0) { $x0 = $x }; if ($x -gt $x1) { $x1 = $x }; if ($y -gt $ty1) { $ty1 = $y } }
        elseif ($ay -lt 0 -and $b[$q] -lt 60 -and $b[$q + 1] -gt 200 -and $b[$q + 2] -gt 230) { $ay = $y } } }
    if ($x1 -lt 0) { throw 'no title lettering' }; if ([Math]::Abs(($x0 + $x1) / 2.0 - $px.Width / 2.0) -gt 4) { throw "the title is not centred: $x0..$x1 of $($px.Width)" }
    if ($ay -le $ty1) { throw "the artist (first row $ay) is not under the title (last row $ty1)" } }
Check 'BOTH ROUTES: the song card''s box, and its title''s top and foot, stand where GDI+ puts them (within 2 px); the title''s width within 3 percent' {
    if (Skip-TxOn7) { return }; if (-not (Get-ClipFontFace 'Arial Black' 700)) { Skip 'Arial Black is not installed'; return }
    $fit = Invoke-TxOld { Get-FirstFrameCardFit 'Asleep Talking' 'Magnus Ferrell' 'Arial Black' 870 300 1.0 }; $look = [pscustomobject]@{ Ink = '#0B0B0D'; Paper = '#FFFFFF'; Accent = '#FFE600' }
    $a = Join-Path $txT 'old.png'; $b = Join-Path $txT 'new.png'; [void](Invoke-TxOld { New-FirstFrameCardPng $a $fit $look 1.0 }); [void](Invoke-TxRaw { New-FirstFrameCardPng $b $fit $look 1.0 })
    $ink = { param($p) $x0 = $p.Width; $x1 = -1; $y0 = $p.Height; $y1 = -1; for ($y = 0; $y -lt [int](16 + $fit.LineH); $y++) { for ($x = 0; $x -lt $p.Width; $x++) { $q = ($y * $p.Width + $x) * 4; if ($p.Bgra[$q] -gt 200 -and $p.Bgra[$q + 1] -gt 200 -and $p.Bgra[$q + 2] -gt 200) { if ($x -lt $x0) { $x0 = $x }; if ($x -gt $x1) { $x1 = $x }; if ($y -lt $y0) { $y0 = $y }; if ($y -gt $y1) { $y1 = $y } } } }; return @($x0, $y0, $x1, $y1) }
    $pa = [ClipStudio.Pixels]::Read($a); $pb = [ClipStudio.Pixels]::Read($b); Equal "$($pa.Width)x$($pa.Height)" "$($pb.Width)x$($pb.Height)"; Equal (($pa.AlphaBounds(1, 0)) -join ',') (($pb.AlphaBounds(1, 0)) -join ',')
    $ia = & $ink $pa; $ib = & $ink $pb
    if ([Math]::Abs($ia[1] - $ib[1]) -gt 2 -or [Math]::Abs($ia[3] - $ib[3]) -gt 2) { throw "the title's capitals: GDI+ rows $($ia[1])..$($ia[3]), drawtext $($ib[1])..$($ib[3])" }
    $wa = $ia[2] - $ia[0]; $wb = $ib[2] - $ib[0]; if ([Math]::Abs($wa - $wb) -gt 0.03 * $wa) { throw "the title's width: GDI+ $wa px, drawtext $wb px" } }
Check 'the reader''s contract: a stand-in helper''s answer in pixels comes out as the callers'' lines and faces; its error is said in words' {
    $h = Join-Path $txT 'fake-helper.ps1'; $esc = '\' + 'u00e9'
    [IO.File]::WriteAllText($h, (@'
[Console]::Out.WriteLine('{"ready":true,"can":["ReadText","FindFaces"],"name":"stand-in"}'); [Console]::Out.Flush()
while ($null -ne ($l = [Console]::In.ReadLine())) { $q = $l | ConvertFrom-Json
  if ($q.path -match 'broken') { [Console]::Out.WriteLine('{"id":' + $q.id + ',"ok":false,"error":"could not open it"}') }
  elseif ($q.op -eq 'text') { [Console]::Out.WriteLine('{"id":' + $q.id + ',"ok":true,"width":1000,"height":500,"lines":[{"text":" CafESC SONG ","x":100,"y":50,"w":300,"h":25},{"text":"2:10","x":0,"y":0,"w":10,"h":5}]}') }
  else { [Console]::Out.WriteLine('{"id":' + $q.id + ',"ok":true,"width":1000,"height":500,"faces":[{"x":10,"y":20,"w":30,"h":40}]}') }
  [Console]::Out.Flush() }
'@).Replace('ESC', $esc))
    $had = $env:CLIP_VISION_HELPER; $hadNot = $env:CLIP_CAN_NOT; Stop-ClipVisionWorker
    try {
        # the door itself is checked, so a run that takes the reader away (CLIP_CAN_NOT) gives it back here
        $env:CLIP_CAN_NOT = $null; $env:CLIP_VISION_HELPER = $h; $pic = Join-Path $txT 'any.png'; [IO.File]::WriteAllBytes($pic, [byte[]](1, 2, 3))
        if (-not (Test-ClipCan 'ReadText') -or -not (Test-ClipCan 'FindFaces')) { throw 'the stand-in said it can, and the machine says it cannot' }
        $l = @(Read-ClipFrameText $pic); Equal $l.Count 2; Equal $l[0].Text ('Caf' + [char]0xE9 + ' SONG'); Equal "$($l[0].X) $($l[0].Y) $($l[0].W) $($l[0].H)" '0.1 0.1 0.3 0.05'
        $f = @(Find-ClipFaces $pic); Equal "$($f[0].X) $($f[0].Y) $($f[0].Width) $($f[0].Height)" '10 20 30 40'
        $bad = Join-Path $txT 'broken.png'; [IO.File]::WriteAllBytes($bad, [byte[]](1)); $said = ''; try { [void](Read-ClipFrameText $bad) } catch { $said = $_.Exception.Message }; if ($said -notmatch 'could not open it') { throw "the helper's error was not said: '$said'" }
        Equal @(Read-ClipFrameText $pic)[1].Text '2:10'      # the same helper answers again after an error
    } finally { Stop-ClipVisionWorker; $env:CLIP_VISION_HELPER = $had; $env:CLIP_CAN_NOT = $hadNot } }
Check 'a machine with no text reader or face finder says so in words, and nothing is read or found' {
    $had = $env:CLIP_CAN_NOT; try { $env:CLIP_CAN_NOT = 'ReadText,FindFaces'
        if ((Test-ClipCan 'ReadText') -or (Test-ClipCan 'FindFaces')) { throw 'a switched-off ability was answered as there' }
        $m = ''; try { [void](Read-ClipFrameText (Join-Path $txT 'x.png')) } catch { $m = $_.Exception.Message }; if ($m -notmatch 'no text read') { throw "Read-ClipFrameText said '$m'" }
        $m = ''; try { [void](Find-ClipFaces (Join-Path $txT 'x.png')) } catch { $m = $_.Exception.Message }; if ($m -notmatch 'no faces looked for') { throw "Find-ClipFaces said '$m'" }
    } finally { $env:CLIP_CAN_NOT = $had }
    $hv = $env:CLIP_VISION_HELPER; try { $env:CLIP_CAN_NOT = $null; $env:CLIP_VISION_HELPER = (Join-Path $txT 'no-such-helper'); Stop-ClipVisionWorker; if (Test-ClipCan 'ReadText') { throw 'a missing helper can read' }; if ((Get-ClipVisionWhy 'ReadText') -notmatch 'not there') { throw (Get-ClipVisionWhy 'ReadText') } } finally { $env:CLIP_VISION_HELPER = $hv; $env:CLIP_CAN_NOT = $had; Stop-ClipVisionWorker } }
Check 'the reader built into Windows reads a song card back, in this process under 5.1 and through the 5.1 child under 7; the finder answers' {
    if (-not (Test-ClipCan 'ReadText')) { Skip "a card read back by the text reader: $(Get-ClipVisionWhy 'ReadText')"; return }
    $p = Join-Path $txT 'readme.png'; [void](New-TxCard $p 'LET ME LOVE U BETTER' 'Ezra'); $l = @(Read-ClipFrameText $p); $t = (($l | ForEach-Object { $_.Text }) -join ' ').ToUpper()
    foreach ($w in 'LOVE', 'BETTER', 'EZRA') { if ($t -notmatch $w) { throw "'$w' not read: '$t'" } }
    if (@($l | Where-Object { $_.X -lt 0 -or $_.Y -lt 0 -or $_.X + $_.W -gt 1.0001 -or $_.Y + $_.H -gt 1.0001 }).Count) { throw 'a line box is outside the picture' }
    if (Test-ClipCan 'FindFaces') { $f = @(Find-ClipFaces $p); if ($f.Count) { throw "$($f.Count) faces found on a card with none" } } }
Check 'a frame asked about several times is read once (the shared copy), and read again once its file changes' {
    Initialize-ClipPixels; $p = Join-Path $txT 'shared.png'; (New-Object ClipStudio.Pixels 64, 32, 10, 20, 30, 255).Save($p); [ClipStudio.Pixels]::ClearCache()
    $had = [ClipStudio.Pixels]::CacheBytes; [ClipStudio.Pixels]::CacheBytes = 64MB
    try {
        $s0 = [ClipStudio.Pixels]::Starts; $a = [ClipStudio.Pixels]::ReadShared($p); $b = [ClipStudio.Pixels]::ReadShared($p); if (-not [object]::ReferenceEquals($a, $b)) { throw 'read twice' }; Equal ([ClipStudio.Pixels]::Starts - $s0) 1
        (New-Object ClipStudio.Pixels 64, 32, 200, 20, 30, 255).Save($p); [IO.File]::SetLastWriteTimeUtc($p, [DateTime]::UtcNow.AddSeconds(5))
        $c = [ClipStudio.Pixels]::ReadShared($p); Equal $c.Bgra[0] 200
        [ClipStudio.Pixels]::CacheBytes = 0; $s1 = [ClipStudio.Pixels]::Starts; [void][ClipStudio.Pixels]::ReadShared($p); [void][ClipStudio.Pixels]::ReadShared($p); Equal ([ClipStudio.Pixels]::Starts - $s1) 2
    } finally { [ClipStudio.Pixels]::CacheBytes = $had; [ClipStudio.Pixels]::ClearCache() } }
Remove-Item -LiteralPath $txT -Recurse -Force -ErrorAction SilentlyContinue
