# The brand pack and the hook cover.
#   Brand pack  - the creator's look: colours, lettering, shape, emoji style, where the cover sits. Saved in brand.json.
#   Hook cover  - the headline of a clip, drawn in that look as a picture and laid over the first seconds of the video.
# Why it is built this way, working back from what the viewer sees:
#   1. On a profile page every video shows its FIRST frame, cropped to the middle 3:4. So the cover is on frame one,
#      and sits inside that crop, in the same place and the same look on every clip. That is what makes a page cohesive.
#   2. On the For You / Explore feed the first second decides the swipe. So the headline is big, has one highlighted
#      punch phrase, and keeps clear of TikTok's own buttons and caption.
# The picture is drawn by Microsoft Edge (already on Windows) running unseen, which gives colour emoji, blocks that
# hug each line and balanced line breaks. If Edge is missing or drawing fails, the clip maker uses the plain box.
# Dot-source after Common.ps1. ASCII-only source.

$script:BrandFile = if ($env:CLIP_BRAND_FILE) { $env:CLIP_BRAND_FILE } else { Join-Path $PSScriptRoot 'brand.json' }
# Ready-made looks. shape: blocks = a rounded block behind each line; card = one card with an accent edge; outline = big outlined letters, no block.
$script:BrandPresets = [ordered]@{
    clean   = @{ label = 'Clean';   shape = 'blocks';  block = '#FFFFFF'; text = '#0B0B0D'; highlight = '#FFE600'; highlightText = '#0B0B0D' }
    night   = @{ label = 'Night';   shape = 'blocks';  block = '#0B0B0D'; text = '#FFFFFF'; highlight = '#19E3FF'; highlightText = '#0B0B0D' }
    punch   = @{ label = 'Punch';   shape = 'blocks';  block = '#FFE600'; text = '#0B0B0D'; highlight = '#0B0B0D'; highlightText = '#FFE600' }
    heat    = @{ label = 'Heat';    shape = 'card';    block = '#FF2D2D'; text = '#FFFFFF'; highlight = '#FFFFFF'; highlightText = '#D40F0F' }
    outline = @{ label = 'Outline'; shape = 'outline'; block = '#0B0B0D'; text = '#FFFFFF'; highlight = '#FFE600'; highlightText = '#FFE600' }
}
$script:BrandFonts = 'Segoe UI Black', 'Arial Black', 'Impact', 'Bahnschrift', 'Franklin Gothic Heavy', 'Cooper Black'
# Words that are written in capitals anyway, so capitals do not mean "this is the punch word".
$script:HookPlainCaps = 'GTA', 'NPC', 'NPCS', 'POV', 'IRL', 'AI', 'TV', 'PC', 'FPS', 'RP', 'DLC', 'USA', 'UK', 'VS', 'OK', 'I', 'A'
$script:EmojiPattern = '(?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF\u2B50\u2B55\u231A-\u23FF])(?:\uFE0F|\u200D(?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF])|\uD83C[\uDFFB-\uDFFF])*'

function Get-BrandDefaults {
    return [ordered]@{ preset = 'clean'; shape = 'blocks'; block = '#FFFFFF'; text = '#0B0B0D'; highlight = '#FFE600'; highlightText = '#0B0B0D'
                       font = 'Segoe UI Black'; size = 'L'; round = 26; tilt = 0; caps = $false; shadow = $true
                       emoji = 'sticker'; position = 'upper'; firstFrame = $true; camPlace = 'left'; camSize = 'M' }
}
function Get-Brand {
    $b = Get-BrandDefaults
    if (Test-Path $script:BrandFile) { try { $j = Get-Content $script:BrandFile -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($k in @($b.Keys)) { if ($null -ne $j.$k) { $b[$k] = $j.$k } } } catch { Add-SilentError $_ } }
    foreach ($k in 'block', 'text', 'highlight', 'highlightText') { if ([string]$b[$k] -notmatch '^#[0-9A-Fa-f]{6}$') { $b[$k] = (Get-BrandDefaults)[$k] } }
    $b.round = [Math]::Max(0, [Math]::Min(50, [int]$b.round)); $b.tilt = [Math]::Max(-5, [Math]::Min(5, [double]$b.tilt))
    if ('blocks', 'card', 'outline' -notcontains [string]$b.shape) { $b.shape = 'blocks' }
    if ('M', 'L', 'XL' -notcontains [string]$b.size) { $b.size = 'L' }
    if ('top', 'upper', 'middle' -notcontains [string]$b.position) { $b.position = 'upper' }
    if ('band', 'left', 'centre', 'right' -notcontains [string]$b.camPlace) { $b.camPlace = 'left' }; if ('S', 'M', 'L' -notcontains [string]$b.camSize) { $b.camSize = 'M' }
    return $b
}
function Save-Brand($b) { Save-TextSafe $script:BrandFile ($b | ConvertTo-Json) }

# How far from the top the cover starts, in a picture $H high. "upper" is the default: it is inside the 3:4 crop
# a profile page shows (the top and bottom eighth are cut there) and below TikTok's own top bar.
function Get-HookCoverMargin([int]$H, $Brand) {
    switch ([string]$Brand.position) { 'top' { return [int]($H * 0.11) } 'middle' { return [int]($H * 0.34) } default { return [int]($H * 0.17) } }
}

function Get-EdgePath {
    foreach ($p in "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe") { if ($p -and (Test-Path $p)) { return $p } }
    return $null
}
# Draws one web page to a picture with a see-through background. $true when the picture was made.
function Invoke-EdgeShot([string]$HtmlPath, [string]$PngPath, [int]$Width, [int]$Height, [double]$Scale = 1, [string]$ProfileName = 'clip-hook-edge', [switch]$NoWait) {
    $edge = Get-EdgePath; if (-not $edge) { return $false }
    Remove-Item $PngPath -Force -ErrorAction SilentlyContinue
    $prof = Join-Path $env:TEMP $ProfileName
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $edgeArgs = "--headless=new --disable-gpu --no-first-run --no-default-browser-check --disable-extensions --hide-scrollbars --allow-file-access-from-files --force-device-scale-factor=$($Scale.ToString('0.##', $inv)) --default-background-color=00000000 --user-data-dir=`"$prof`" --window-size=$Width,$Height --screenshot=`"$PngPath`" `"file:///$($HtmlPath -replace '\\', '/')`""
    $p = Start-Process $edge -ArgumentList $edgeArgs -WindowStyle Hidden -PassThru
    if ($NoWait) { return $p }      # the caller watches for the picture itself, so a window stays responsive
    if (-not $p.WaitForExit(25000)) { try { $p.Kill() } catch { Add-SilentError $_ } }
    for ($i = 0; $i -lt 20 -and -not (Test-Path $PngPath); $i++) { Start-Sleep -Milliseconds 150 }
    return (Test-Path $PngPath)
}

# The headline as HTML. Punch words get the highlight: words marked *like this*, words in CAPITALS (apart from names
# such as GTA) and money amounts. Emoji are wrapped so they can be drawn as stickers.
function ConvertTo-HookHtml([string]$text) {
    $script:hkEmoji = @(); $held = [regex]::Replace($text.Trim(), $script:EmojiPattern, { param($m) $script:hkEmoji += , $m.Value; [string][char](0xE000 + $script:hkEmoji.Count - 1) })
    $enc = { param($t) [Net.WebUtility]::HtmlEncode([string]$t) }
    $out = New-Object Text.StringBuilder
    foreach ($piece in [regex]::Split($held, '(\*[^*]+\*)')) {
        if (-not $piece) { continue }
        if ($piece -match '^\*([^*]+)\*$') { [void]$out.Append("<b>$(& $enc $Matches[1])</b>"); continue }
        foreach ($w in [regex]::Split($piece, '(\s+)')) {
            if (-not $w) { continue }
            $core = $w -replace '[^A-Za-z0-9$]', ''
            $isPunch = ($core.Length -ge 2 -and $core -cmatch '^[A-Z0-9$]+$' -and $core -cmatch '[A-Z]' -and $script:HookPlainCaps -notcontains $core) -or ($core -match '^\$\d')
            if ($isPunch) { [void]$out.Append("<b>$(& $enc $w)</b>") } else { [void]$out.Append((& $enc $w)) }
        }
    }
    $html = ($out.ToString() -replace '</b>(\s+)<b>', '$1')      # neighbouring punch words read as one highlighted phrase
    for ($i = 0; $i -lt $script:hkEmoji.Count; $i++) { $html = $html.Replace([string][char](0xE000 + $i), "<span class=`"e`">$($script:hkEmoji[$i])</span>") }
    return $html
}

# Letter size for a headline in a picture 1080 wide: the brand's size, stepped down for long headlines so they stay at three lines or fewer.
function Get-HookFontSize([string]$Text, $Brand) {
    $fs = switch ([string]$Brand.size) { 'M' { 70 } 'XL' { 96 } default { 82 } }
    $len = ($Text -replace '\*', '').Length
    if ($len -gt 46) { $fs = [int]($fs * 0.86) }; if ($len -gt 70) { $fs = [int]($fs * 0.86) }
    return $fs
}
# The look as CSS, for a headline with letters $fs high. Everything is in pixels of a 1080-wide picture.
function Get-HookCoverCss($Brand, [int]$fs, [string]$scope = '') {
    $b = $Brand; $r = [int]($fs * [int]$b.round / 100.0); $o = [Math]::Max(1.5, $fs * 0.026)
    $font = ([string]$b.font -replace "['`"<>;{}]", '')
    $css = "$scope .box{display:inline-block;max-width:900px;text-wrap:balance;transform:rotate($([double]$b.tilt)deg);$(if ($b.shadow) { 'filter:drop-shadow(0 8px 18px rgba(0,0,0,.55));' })}`n"
    $css += "$scope .h{font-family:'$font','Segoe UI Black','Arial Black',sans-serif;font-weight:900;font-size:${fs}px;line-height:1.52;letter-spacing:-0.01em;$(if ($b.caps) { 'text-transform:uppercase;' })color:$($b.text);"
    switch ([string]$b.shape) {
        'outline' { $css += "display:inline;-webkit-text-stroke:$([int]($fs * 0.16))px $($b.block);paint-order:stroke fill;line-height:1.3}`n$scope b{font-weight:900;color:$($b.highlight)}`n" }
        'card'    { $css += "display:inline-block;line-height:1.3;background:$($b.block);padding:$([int]($fs * 0.30))px $([int]($fs * 0.44))px $([int]($fs * 0.36))px;border-radius:$($r)px;border-bottom:$([int]($fs * 0.16))px solid $($b.highlight)}`n$scope b{font-weight:900;background:$($b.highlight);color:$($b.highlightText);border-radius:$([int]($r * 0.5))px;padding:0 $([int]($fs * 0.12))px}`n" }
        default   { $css += "display:inline;background:$($b.block);padding:$([int]($fs * 0.10))px $([int]($fs * 0.30))px $([int]($fs * 0.16))px;border-radius:$($r)px;-webkit-box-decoration-break:clone;box-decoration-break:clone}`n$scope b{font-weight:900;background:$($b.highlight);color:$($b.highlightText);border-radius:$([int]($r * 0.55))px;padding:0 $([int]($fs * 0.10))px;margin:0 -$([int]($fs * 0.04))px}`n" }
    }
    # Emoji. "sticker": bigger, tilted, richer colour, a dark cartoon edge and a soft drop shadow, so it reads as a sticker
    # slapped on the cover. They are drawn from the system's colour emoji as shapes, so they stay sharp at any size.
    $inv = [Globalization.CultureInfo]::InvariantCulture; $os = $o.ToString('0.#', $inv)
    if ([string]$b.emoji -eq 'sticker') {
        $css += "$scope .e{display:inline-block;font-family:'Segoe UI Emoji';font-weight:400;-webkit-text-stroke:0;font-size:1.26em;line-height:1;vertical-align:-0.14em;margin:0 0.03em 0 0.08em;transform:rotate(-8deg);text-transform:none;" +
                "filter:saturate(1.4) contrast(1.08) brightness(1.04) drop-shadow(${os}px 0 0 #0b0b0d) drop-shadow(-${os}px 0 0 #0b0b0d) drop-shadow(0 ${os}px 0 #0b0b0d) drop-shadow(0 -${os}px 0 #0b0b0d) drop-shadow(0 $([int]($fs * 0.06))px $([int]($fs * 0.05))px rgba(0,0,0,.45))}`n"
    } else {
        $css += "$scope .e{display:inline-block;font-family:'Segoe UI Emoji';font-weight:400;-webkit-text-stroke:0;line-height:1;vertical-align:-0.06em;text-transform:none}`n"
    }
    return $css
}

# Draws the cover for a picture $W wide. Returns @{ Path; Width; Height } (a see-through PNG trimmed to the drawing), or $null.
function New-HookCover([string]$Text, [int]$W, [string]$OutDir, $Brand) {
    if (-not $Text -or -not $Text.Trim() -or -not (Get-EdgePath)) { return $null }
    if (-not $Brand) { $Brand = Get-Brand }
    try {
        New-Item -ItemType Directory -Force $OutDir | Out-Null
        $id = [Guid]::NewGuid().ToString('N')
        $html = Join-Path $OutDir "$id.html"; $shot = Join-Path $OutDir "$id-full.png"; $png = Join-Path $OutDir "$id.png"
        $zoom = ($W / 1080.0).ToString('0.####', [Globalization.CultureInfo]::InvariantCulture); $canvasH = [int](1000 * $W / 1080.0)
        $fs = Get-HookFontSize $Text $Brand
        $page = "<!doctype html><html><head><meta charset=`"utf-8`"><style>`nhtml,body{margin:0;background:transparent;width:${W}px;height:${canvasH}px;overflow:hidden}`n.stage{zoom:$zoom;width:1080px;position:absolute;left:0;top:0;text-align:center;padding-top:90px}`n$(Get-HookCoverCss $Brand $fs)</style></head><body><div class=`"stage`"><div class=`"box`"><span class=`"h`">$(ConvertTo-HookHtml $Text)</span></div></div></body></html>"
        [IO.File]::WriteAllText($html, $page, (New-Object Text.UTF8Encoding($false)))
        if (-not (Invoke-EdgeShot $html $shot $W $canvasH)) { return $null }
        # Trim the picture to what was drawn.
        Add-Type -AssemblyName System.Drawing
        $bmp = New-Object Drawing.Bitmap $shot
        try {
            $rect = New-Object Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
            $data = $bmp.LockBits($rect, [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $stride = $data.Stride; $bytes = New-Object byte[] ($stride * $bmp.Height); [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length); $bmp.UnlockBits($data)
            $x0 = $bmp.Width; $y0 = $bmp.Height; $x1 = -1; $y1 = -1
            for ($y = 0; $y -lt $bmp.Height; $y++) { $row = $y * $stride; for ($x = 0; $x -lt $bmp.Width; $x += 2) { if ($bytes[$row + $x * 4 + 3] -gt 6) { if ($x -lt $x0) { $x0 = $x }; if ($x -gt $x1) { $x1 = $x }; if ($y -lt $y0) { $y0 = $y }; if ($y -gt $y1) { $y1 = $y } } } }
            if ($x1 -lt 0) { return $null }
            $x0 = [Math]::Max(0, $x0 - 2); $y0 = [Math]::Max(0, $y0 - 2); $cw = [Math]::Min($bmp.Width - $x0, $x1 - $x0 + 5); $ch = [Math]::Min($bmp.Height - $y0, $y1 - $y0 + 5)
            $cw -= $cw % 2; $ch -= $ch % 2
            $cut = $bmp.Clone((New-Object Drawing.Rectangle $x0, $y0, $cw, $ch), [Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $cut.Save($png, [Drawing.Imaging.ImageFormat]::Png); $cut.Dispose()
        } finally { $bmp.Dispose() }
        Remove-Item $html, $shot -Force -ErrorAction SilentlyContinue
        return @{ Path = $png; Width = $cw; Height = $ch }
    } catch { return $null }
}

# Adds the cover to a finished filter graph (one whose picture is labelled [v]). $Align 8 = measured from the top,
# 2 = from the bottom; $Margin in pixels. With -OnFirstFrame the cover is fully there on the very first frame (that
# frame is what a profile page shows); otherwise it drops in from slightly above with a quick fade. It always fades out.
# $RelPath is the picture's path as ffmpeg will see it (relative to the folder ffmpeg runs in).
function Add-HookCoverToGraph([string]$Graph, [string]$RelPath, [int]$CoverH, [int]$H, [double]$From, [double]$To, [int]$Align, [int]$Margin, [switch]$OnFirstFrame) {
    if (([regex]::Matches($Graph, '\[v\]')).Count -ne 1) { return $Graph }      # the finished picture must be labelled [v] exactly once
    $inv = [Globalization.CultureInfo]::InvariantCulture; $f = { param([double]$x) $x.ToString('0.###', $inv) }
    $y = if ($Align -eq 2) { [Math]::Max(0, $H - $Margin - $CoverH) } else { $Margin }
    $dur = [Math]::Max(0.6, $To - $From); $still = ($OnFirstFrame -and $From -le 0.01)
    $src = "movie=$($RelPath):loop=0,setpts=N/30/TB,fps=30,format=rgba,trim=duration=$(& $f $dur),$(if (-not $still) { 'fade=t=in:st=0:d=0.14:alpha=1,' })fade=t=out:st=$(& $f ($dur - 0.24)):d=0.24:alpha=1,setpts=PTS+$(& $f $From)/TB[hkc]"
    $yExpr = if ($still) { "$y" } else { "'$y-26*max(0\,1-(t-$(& $f $From))/0.16)'" }
    return $Graph.Replace('[v]', '[hkv]') + ";$src;[hkv][hkc]overlay=x=(W-w)/2:y=$($yExpr):eof_action=pass[v]"
}

# ---------- preview for the Brand page ----------
# Up to $Count of the creator's own clips as sample material: @{ Title; Frame (a 9:16 still, cached) }.
function Get-BrandSamples([int]$Count = 7) {
    $out = @(); $cache = Join-Path $script:ToolsDir 'brandframes'; New-Item -ItemType Directory -Force $cache | Out-Null
    $root = Join-Path ([Environment]::GetFolderPath('MyVideos')) 'Highlights'
    $ff = Get-ClipFfmpeg
    if ($ff -and (Test-Path $root)) {
        foreach ($tf in (Get-ChildItem $root -Recurse -Filter clips.json -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
            $metas = @(); try { $metas = @((Get-Content $tf.FullName -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { Add-SilentError $_ }
            foreach ($m in $metas) {
                if ($out.Count -ge $Count) { break }
                if (-not $m.title -or -not $m.clip) { continue }
                $clip = Join-Path $tf.DirectoryName "$($m.clip).mp4"; if (-not (Test-Path $clip)) { continue }
                $jpg = Join-Path $cache ((($m.clip -replace '[^\w\- ]', '_')) + '.jpg')
                if (-not (Test-Path $jpg)) { $at = if ($m.payoff) { [Math]::Max(0, [double]$m.payoff - 1) } else { 5 }; [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([string][int]$at), '-i', $clip, '-frames:v', '1', '-vf', 'crop=ih*9/16:ih,scale=540:960,eq=gamma=1.15', '-q:v', '4', $jpg) 'BelowNormal' $script:ToolsDir) }
                if (Test-Path $jpg) { $out += @{ Title = [string]$m.title; Frame = $jpg } }
            }
            if ($out.Count -ge $Count) { break }
        }
    }
    $stock = 'sold my treasure for SIX BANDS', 'this NPC did NOT see it coming', 'worst getaway driver EVER', 'I should not have opened that door', 'he really tried to be a hero', 'the cops were NOT ready', 'one shot. ONE.'
    for ($i = 0; $out.Count -lt $Count; $i++) { $out += @{ Title = $stock[$i % $stock.Count]; Frame = $null } }
    return $out
}
# One picture for the Brand page: a phone showing the first frame of a clip as the feed shows it (with TikTok's own
# buttons ghosted in), and beside it a profile page grid of six clips, each cropped the way a profile crops them.
function New-BrandPreview($Brand, [string]$PngPath, $Samples, [string]$SampleText, [switch]$NoWait) {
    if (-not $Samples) { $Samples = Get-BrandSamples 7 }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $css = New-Object Text.StringBuilder; $tiles = New-Object Text.StringBuilder
    $margin = Get-HookCoverMargin 1920 $Brand
    $bg = { param($s, $i) if ($s.Frame) { "background:url('file:///$($s.Frame -replace '\\', '/')') center/cover" } else { "background:linear-gradient(160deg,hsl($(200 + 37 * $i),45%,32%),hsl($(250 + 37 * $i),50%,16%))" } }
    # phone: 300 x 533, the whole 9:16 frame
    $t0 = if ($SampleText) { $SampleText } else { [string]$Samples[0].Title }; $k = (300 / 1080.0).ToString('0.####', $inv)
    [void]$css.Append((Get-HookCoverCss $Brand (Get-HookFontSize $t0 $Brand) '.t0'))
    $ghost = '<div class="ui"><i style="top:296px"></i><i style="top:338px"></i><i style="top:380px"></i><i style="top:422px"></i><u style="width:150px;bottom:54px"></u><u style="width:190px;bottom:38px"></u><u style="width:110px;bottom:22px"></u></div>'
    $phone = "<div class=`"phone`" style=`"$(& $bg $Samples[0] 0)`"><div class=`"stage t0`" style=`"zoom:$k;top:$($margin)px`"><div class=`"box`"><span class=`"h`">$(ConvertTo-HookHtml $t0)</span></div></div>$ghost</div>"
    # grid: six tiles 152 x 203 (3:4), showing the middle of each frame: 240 of 1920 is cut from the top
    $kg = (152 / 1080.0).ToString('0.####', $inv)
    for ($i = 1; $i -le 6; $i++) {
        $s = $Samples[$i % $Samples.Count]; $t = [string]$s.Title
        [void]$css.Append((Get-HookCoverCss $Brand (Get-HookFontSize $t $Brand) ".t$i"))
        [void]$tiles.Append("<div class=`"tile`" style=`"$(& $bg $s $i)`"><div class=`"stage t$i`" style=`"zoom:$kg;top:$($margin - 240)px`"><div class=`"box`"><span class=`"h`">$(ConvertTo-HookHtml $t)</span></div></div><em>&#9655; $((3 + $i * 7) % 40 + 1).$($i)K</em></div>")
    }
    $page = @"
<!doctype html><html><head><meta charset="utf-8"><style>
html,body{margin:0;background:transparent;width:800px;height:540px;overflow:hidden;font-family:'Segoe UI',sans-serif}
.phone{position:absolute;left:4px;top:4px;width:300px;height:533px;border-radius:22px;overflow:hidden;box-shadow:0 0 0 3px #2a2a30}
.grid{position:absolute;left:334px;top:66px;width:462px;display:grid;grid-template-columns:repeat(3,152px);gap:3px}
.tile{position:relative;width:152px;height:203px;overflow:hidden;border-radius:3px}
.tile em{position:absolute;left:6px;bottom:5px;font-style:normal;font-size:11px;font-weight:600;color:#fff;text-shadow:0 1px 2px #000}
.stage{position:absolute;left:0;width:1080px;text-align:center}
.ui i{position:absolute;right:10px;width:30px;height:30px;border-radius:15px;background:rgba(255,255,255,.34)}
.ui u{position:absolute;left:12px;height:8px;border-radius:4px;background:rgba(255,255,255,.34)}
.who{position:absolute;left:334px;top:6px;display:flex;align-items:center;gap:10px;color:#fff}
.who s{width:44px;height:44px;border-radius:22px;background:linear-gradient(135deg,#ff2d55,#7a5cff)}
.who b{font-size:15px}.who span{font-size:11.5px;opacity:.62;display:block}
$($css.ToString())
</style></head><body>$phone<div class="who"><s></s><div><b>Your page</b><span>what someone sees before they tap a video</span></div></div><div class="grid">$($tiles.ToString())</div></body></html>
"@
    $html = [IO.Path]::ChangeExtension($PngPath, '.html')
    [IO.File]::WriteAllText($html, $page, (New-Object Text.UTF8Encoding($false)))
    if ($NoWait) { return @{ Proc = (Invoke-EdgeShot $html $PngPath 800 540 1.5 'clip-brand-edge' -NoWait); Png = $PngPath; Html = $html } }
    $ok = Invoke-EdgeShot $html $PngPath 800 540 1.5
    Remove-Item $html -Force -ErrorAction SilentlyContinue
    return $ok
}

# ---------- colour emoji inside the app ----------
# The window toolkit can only draw emoji in black and white, so each emoji is drawn once as a small colour picture
# (by Edge, kept in tools\emoji) and shown in place of the character.
$script:EmojiDir = Join-Path $script:ToolsDir 'emoji'
function Get-EmojiFile([string]$emoji) {
    $cps = @(); for ($i = 0; $i -lt $emoji.Length; $i++) { if ([char]::IsHighSurrogate($emoji[$i]) -and $i + 1 -lt $emoji.Length) { $cps += [char]::ConvertToUtf32($emoji[$i], $emoji[$i + 1]).ToString('x'); $i++ } else { $cps += ([int]$emoji[$i]).ToString('x') } }
    return Join-Path $script:EmojiDir (($cps -join '-') + '.png')
}
# Draws the pictures that are missing for the emoji in $text. One unseen run of Edge for all of them.
function Initialize-EmojiImages([string]$text) {
    $need = @([regex]::Matches([string]$text, $script:EmojiPattern) | ForEach-Object { $_.Value } | Select-Object -Unique | Where-Object { -not (Test-Path (Get-EmojiFile $_)) } | Select-Object -First 18)
    if (-not $need -or -not (Get-EdgePath)) { return }
    try {
        New-Item -ItemType Directory -Force $script:EmojiDir | Out-Null
        $id = [Guid]::NewGuid().ToString('N'); $html = Join-Path $script:EmojiDir "$id.html"; $shot = Join-Path $script:EmojiDir "$id.png"
        $cells = ($need | ForEach-Object { "<div>$_</div>" }) -join ''
        [IO.File]::WriteAllText($html, "<!doctype html><html><head><meta charset=`"utf-8`"><style>html,body{margin:0;background:transparent;overflow:hidden}body{display:flex}div{width:96px;height:96px;font:74px/96px 'Segoe UI Emoji';text-align:center;flex:none}</style></head><body>$cells</body></html>", (New-Object Text.UTF8Encoding($false)))
        if (Invoke-EdgeShot $html $shot (96 * $need.Count) 96 1 'clip-emoji-edge') {
            Add-Type -AssemblyName System.Drawing
            $bmp = New-Object Drawing.Bitmap $shot
            try { for ($i = 0; $i -lt $need.Count; $i++) { $cut = $bmp.Clone((New-Object Drawing.Rectangle (96 * $i), 0, 96, 96), [Drawing.Imaging.PixelFormat]::Format32bppArgb); $cut.Save((Get-EmojiFile $need[$i]), [Drawing.Imaging.ImageFormat]::Png); $cut.Dispose() } } finally { $bmp.Dispose() }
        }
        Remove-Item $html, $shot -Force -ErrorAction SilentlyContinue
    } catch { Add-SilentError $_ }
}
# $text as the inside of a XAML TextBlock: words as they are, each emoji as its colour picture $size high.
# Use it as: "<TextBlock ...>$(Get-EmojiXaml $title 15)</TextBlock>". Emoji with no picture stay as characters.
function Get-EmojiXaml([string]$text, [double]$size = 15) {
    $text = [string]$text; if (-not $text) { return '' }
    $esc = { param($t) [Security.SecurityElement]::Escape([string]$t) }
    if ($text -notmatch $script:EmojiPattern) { return "<Run Text='$(& $esc $text)'/>" }
    Initialize-EmojiImages $text
    $sb = New-Object Text.StringBuilder; $pos = 0; $px = [int][Math]::Round($size * 1.2)
    foreach ($m in [regex]::Matches($text, $script:EmojiPattern)) {
        if ($m.Index -gt $pos) { [void]$sb.Append("<Run Text='$(& $esc $text.Substring($pos, $m.Index - $pos))'/>") }
        $file = Get-EmojiFile $m.Value
        if (Test-Path $file) { [void]$sb.Append("<InlineUIContainer BaselineAlignment='Center'><Image Source='$(& $esc $file)' Width='$px' Height='$px' Margin='1,0,1,0' RenderOptions.BitmapScalingMode='HighQuality'/></InlineUIContainer>") }
        else { [void]$sb.Append("<Run Text='$(& $esc $m.Value)'/>") }
        $pos = $m.Index + $m.Length
    }
    if ($pos -lt $text.Length) { [void]$sb.Append("<Run Text='$(& $esc $text.Substring($pos))'/>") }
    return $sb.ToString()
}
# Puts $text into an existing TextBlock with colour emoji.
function Set-EmojiText($TextBlock, [string]$text, [double]$size = 15) {
    try {
        $tmp = [Windows.Markup.XamlReader]::Parse("<TextBlock xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'>$(Get-EmojiXaml $text $size)</TextBlock>")
        $TextBlock.Inlines.Clear(); foreach ($i in @($tmp.Inlines)) { $tmp.Inlines.Remove($i); $TextBlock.Inlines.Add($i) }
    } catch { $TextBlock.Text = $text }
}
