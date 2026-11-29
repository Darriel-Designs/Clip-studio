# The brand pack and the hook cover.
#   Brand pack  - the creator's look: colours, lettering, shape, emoji style, where the cover sits. Saved in brand.json.
#   Hook cover  - the headline of a clip, drawn in that look as a picture and laid over the first seconds of the video.
# Why it is built this way, working back from what the viewer sees:
#   1. On a profile page every video shows its FIRST frame, cropped to the middle 3:4. So the cover is on frame one,
#      and sits inside that crop, in the same place and the same look on every clip. That is what makes a page cohesive.
#   2. On the For You / Explore feed the first second decides the swipe. So the headline is big, has one highlighted
#      punch phrase, and keeps clear of TikTok's own buttons and caption.
# The picture is drawn by a Chromium browser running headless and unseen (Microsoft Edge, already on Windows; Edge or
# Google Chrome on a Mac), which gives colour emoji, blocks that hug each line and balanced line breaks. If there is no
# such browser or drawing fails, the clip maker uses the plain box.
# Dot-source after Common.ps1. ASCII-only source.

$script:BrandFile = if ($env:CLIP_BRAND_FILE) { $env:CLIP_BRAND_FILE } else { Join-Path $PSScriptRoot 'brand.json' }
# Words that are written in capitals anyway, so capitals do not mean "this is the punch word".
$script:HookPlainCaps = 'GTA', 'NPC', 'NPCS', 'POV', 'IRL', 'AI', 'TV', 'PC', 'FPS', 'RP', 'DLC', 'USA', 'UK', 'VS', 'OK', 'I', 'A'
$script:EmojiPattern = '(?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF\u2B50\u2B55\u231A-\u23FF])(?:\uFE0F|\u200D(?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF])|\uD83C[\uDFFB-\uDFFF])*'
# The brand system and the cover templates (colour, type pairs, kits, layout, the page check).
. (Join-Path $PSScriptRoot 'Cover-Design.ps1')

# A brand is: who it is (name, handle, logo), three colours (accent, ink, paper), a type pair, and a cover template.
# The older names (block, text, highlight, font) are still written, because the Classic template and the captions read them.
# numbers / recent are the brand's own record: which headline got which series number, and the look of the last covers drawn.
function Get-BrandDefaults {
    $pair = if (Test-BrandFont 'Anton') { 'poster' } else { 'swiss' }
    return [ordered]@{ version = 2; kit = ''; preset = 'clean'; shape = 'blocks'; block = '#FFFFFF'; text = '#0B0B0D'; highlight = '#FFE600'; highlightText = '#0B0B0D'
                       font = $(if ($pair -eq 'swiss') { 'Segoe UI Semibold' } else { 'Anton' }); size = 'L'; round = 0; tilt = 0; caps = ($pair -eq 'poster'); shadow = $true
                       emoji = 'sticker'; position = 'upper'; firstFrame = $true; camPlace = 'left'; camSize = 'M'; captionSize = 'M'
                       name = ''; handle = ''; logo = ''; markOn = $false; sign = $false
                       accent = '#FFE600'; ink = '#0B0B0D'; paper = '#FFFFFF'; pair = $pair; template = 'marquee'; treat = 'auto'
                       series = ''; seriesOn = $false; numbering = 'off'; nextNumber = 1; numbers = @{}; recent = @() }
}
# The saved brand. A file from before templates (no "version") is read as the Classic template with the lettering and
# colours it had, so clips keep the look they were given until the creator picks something new.
function Get-Brand {
    $b = Get-BrandDefaults; $j = $null; $old = $false
    if (Test-Path $script:BrandFile) { try { $j = Get-Content $script:BrandFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { Add-SilentError $_ } }
    if ($j) {
        $old = ($null -eq $j.version)
        if ($old) { $b.template = 'classic'; $b.pair = ''; $b.font = 'Segoe UI Black'; $b.round = 26; $b.caps = $false }
        foreach ($k in @($b.Keys)) { if ($k -ne 'numbers' -and $k -ne 'recent' -and $null -ne $j.$k) { $b[$k] = $j.$k } }
        try {
            if ($j.numbers) { foreach ($pr in $j.numbers.PSObject.Properties) { $b.numbers[[string]$pr.Name] = [int]$pr.Value } }
            if ($j.recent) { $b.recent = @(@($j.recent | ForEach-Object { $_ }) | ForEach-Object { @{ title = [string]$_.title; look = [string]$_.look; number = $_.number; at = [string]$_.at } }) }
        } catch { Add-SilentError $_ }
    }
    foreach ($k in 'block', 'text', 'highlight', 'highlightText', 'accent', 'ink', 'paper') { if ([string]$b[$k] -notmatch '^#[0-9A-Fa-f]{6}$') { $b[$k] = (Get-BrandDefaults)[$k] } else { $b[$k] = ([string]$b[$k]).ToUpper() } }
    $b.round = [Math]::Max(0, [Math]::Min(50, [int]$b.round)); $b.tilt = [Math]::Max(-5, [Math]::Min(5, [double]$b.tilt))
    if ('blocks', 'card', 'outline' -notcontains [string]$b.shape) { $b.shape = 'blocks' }
    if ('M', 'L', 'XL' -notcontains [string]$b.size) { $b.size = 'L' }
    if ('top', 'upper', 'middle' -notcontains [string]$b.position) { $b.position = 'upper' }
    if ('band', 'left', 'centre', 'right' -notcontains [string]$b.camPlace) { $b.camPlace = 'left' }; if ('S', 'M', 'L' -notcontains [string]$b.camSize) { $b.camSize = 'M' }
    # How big the words said on a clip are: S, M or L (Small, Medium, Large are read too). A brand saved before this was kept
    # here takes the size settings.json asks for, so nothing changes until the creator picks one on the Brand page.
    if ((-not $j -or $null -eq $j.captionSize) -and $script:SettingsFile -and (Test-Path -LiteralPath $script:SettingsFile)) { try { $sv = (Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json).captionSize; if ($sv) { $b.captionSize = [string]$sv } } catch { Add-SilentError $_ } }
    $b.captionSize = switch -Regex (([string]$b.captionSize).Trim().ToUpper()) { '^(S|SMALL)$' { 'S' } '^(L|LARGE)$' { 'L' } default { 'M' } }
    if ($old) {      # the palette of an older brand is what its cover already used
        $dark, $lite = @([string]$b.block, [string]$b.text) | Sort-Object { Get-ColourLum $_ }
        if ((Get-ColourContrast $dark $lite) -ge 3) { $b.ink = $dark; $b.paper = $lite }
        $b.accent = [string]$b.highlight
    }
    if (-not $script:CoverTemplates.Contains([string]$b.template)) { $b.template = $(if ($old) { 'classic' } else { 'marquee' }) }
    if ([string]$b.pair -and -not $script:BrandTypePairs.Contains([string]$b.pair)) { $b.pair = '' }
    if ('auto', 'none', 'scrim', 'tint' -notcontains [string]$b.treat) { $b.treat = 'auto' }
    if ('off', 'auto' -notcontains [string]$b.numbering) { $b.numbering = 'off' }
    $n = 1; if (-not [int]::TryParse([string]$b.nextNumber, [ref]$n)) { $n = 1 }; $b.nextNumber = [Math]::Max(1, [Math]::Min(9999, $n))
    foreach ($k in 'caps', 'firstFrame', 'markOn', 'sign', 'seriesOn') { $b[$k] = [bool]$b[$k] }
    foreach ($kv in @(@('name', 40), @('handle', 30), @('series', 24), @('logo', 260))) { $v = ([string]$b[$kv[0]]).Trim(); if ($v.Length -gt $kv[1]) { $v = $v.Substring(0, $kv[1]) }; $b[$kv[0]] = $v }
    return (Sync-BrandLegacy $b)
}
# Saves the brand. The numbers handed out and the covers drawn while a page had the brand open belong to the file,
# so they are read back from it rather than overwritten by the copy being saved.
function Save-Brand($b) {
    $o = [ordered]@{}; foreach ($k in @($b.Keys)) { $o[$k] = $b[$k] }; $o.version = 2
    if (-not $b.ledgerMine -and (Test-Path $script:BrandFile)) { $d = Get-Brand; $o.numbers = $d.numbers; $o.recent = $d.recent; if (-not $b.nextNumberSet) { $o.nextNumber = $d.nextNumber } }
    $o.Remove('ledgerMine'); $o.Remove('nextNumberSet'); $o.recent = @($o.recent | Where-Object { $_ })
    Save-TextSafe $script:BrandFile ($o | ConvertTo-Json -Depth 5)
}
# Keeps what the clip maker just drew: the number this headline got, and the look of the cover (for the page check).
function Register-CoverDrawn([string]$Text, $Brand, $Number) {
    try {
        $d = Get-Brand; $key = Get-CoverTitleKey $Text; if (-not $key) { return }
        if ($null -ne $Number -and [string]$d.numbering -eq 'auto' -and $null -eq (Split-CoverTitle $Text).Number -and -not $d.numbers.ContainsKey($key)) {
            $d.numbers[$key] = [int]$Number; if ([int]$Number -ge [int]$d.nextNumber) { $d.nextNumber = [int]$Number + 1 }
            if ($d.numbers.Count -gt 400) { foreach ($gone in @($d.numbers.GetEnumerator() | Sort-Object Value | Select-Object -First ($d.numbers.Count - 400))) { $d.numbers.Remove($gone.Key) } }
        }
        $d.recent = @(@($d.recent | Where-Object { $_ -and [string]$_.title -ne $key }) + @(@{ title = $key; look = (Get-BrandLookKey $Brand); number = $Number; at = (Get-Date -Format 'yyyy-MM-dd') }) | Select-Object -Last 12)
        $d.ledgerMine = $true; Save-Brand $d
    } catch { Add-SilentError $_ }
}

# How far from the top the cover starts, in a picture $H high. "upper" is the default: it is inside the 3:4 crop
# a profile page shows (the top and bottom eighth are cut there) and below TikTok's own top bar.
function Get-HookCoverMargin([int]$H, $Brand) {
    # A template is one layer the size of the whole picture; its words begin where the profile crop begins.
    if ($Brand -and [string]$Brand.template -and [string]$Brand.template -ne 'classic') { return [int]($H * 0.125) }
    switch ([string]$Brand.position) { 'top' { return [int]($H * 0.11) } 'middle' { return [int]($H * 0.34) } default { return [int]($H * 0.17) } }
}

# The browser that draws the covers. Get-ClipBrowserExe (Platform.ps1) answers when the engine has it; until then the
# same places are asked here: CLIP_BROWSER_EXE first (a test, or a browser somewhere else), then on Windows Edge where it
# always was, on a Mac Microsoft Edge and then Google Chrome, in /Applications or ~/Applications. Safari has no headless
# mode, so a Mac with neither gets $null: the clip is made with the plain box, and Check-Setup says the browser is missing.
$script:CoverMacBrowsers = @('Microsoft Edge.app/Contents/MacOS/Microsoft Edge', 'Google Chrome.app/Contents/MacOS/Google Chrome')
$script:CoverMacAppRoots = $null      # $null: /Applications, then ~/Applications (a test points it at a scratch folder)
function Get-EdgePath {
    if (Get-Command Get-ClipBrowserExe -ErrorAction SilentlyContinue) { return (Get-ClipBrowserExe) }
    $own = [string]$env:CLIP_BROWSER_EXE; if ($own -and (Test-Path -LiteralPath $own -PathType Leaf)) { return $own }
    if (Test-ClipIsWindows) {
        $exe = Get-ClipToolName 'msedge'
        foreach ($p in "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\$exe", "$env:ProgramFiles\Microsoft\Edge\Application\$exe", "$(Get-ClipDataDir 'Local')\Microsoft\Edge\Application\$exe") { if ($p -and (Test-Path $p)) { return $p } }
        return $null
    }
    if (Test-ClipIsMac) {
        $roots = $script:CoverMacAppRoots; if ($null -eq $roots) { $roots = @('/Applications', (Join-Path (Get-ClipDataDir 'Home') 'Applications')) }
        foreach ($app in $script:CoverMacBrowsers) { foreach ($r in @($roots)) { $p = Join-Path $r $app; if (Test-Path -LiteralPath $p -PathType Leaf) { return $p } } }
    }
    return $null
}
# A file as an address the browser opens: file:///C:/... on Windows (exactly as before), file:///Users/... on a Mac.
function ConvertTo-CoverFileUrl([string]$Path) {
    if (Test-ClipIsWindows) { return "file:///$($Path -replace '\\', '/')" }
    return 'file://' + $Path
}
# The colour emoji face the browser draws emoji in: Segoe UI Emoji on Windows (as always), Apple Color Emoji on a Mac,
# Noto Color Emoji elsewhere. As CSS, quoted.
function Get-CoverEmojiFace {
    if (Test-ClipIsWindows) { return "'Segoe UI Emoji'" }
    if (Test-ClipIsMac) { return "'Apple Color Emoji'" }
    return "'Noto Color Emoji'"
}
# Draws one web page to a picture with a see-through background. $true when the picture was made.
# The browser is started directly through .NET (the PowerShell cmdlet's -WindowStyle exists on Windows only): no shell, no
# console window, and headless, so no window on either machine; what it prints is read and thrown away so it can never stall.
function Invoke-EdgeShot([string]$HtmlPath, [string]$PngPath, [int]$Width, [int]$Height, [double]$Scale = 1, [string]$ProfileName = 'clip-hook-edge', [switch]$NoWait) {
    $edge = Get-EdgePath; if (-not $edge) { return $false }
    Remove-Item $PngPath -Force -ErrorAction SilentlyContinue
    $prof = Join-Path (Get-ClipTempDir) $ProfileName
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $edgeArgs = "--headless=new --disable-gpu --no-first-run --no-default-browser-check --disable-extensions --hide-scrollbars --allow-file-access-from-files --force-device-scale-factor=$($Scale.ToString('0.##', $inv)) --default-background-color=00000000 --user-data-dir=`"$prof`" --window-size=$Width,$Height --screenshot=`"$PngPath`" `"$(ConvertTo-CoverFileUrl $HtmlPath)`""
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $edge; $psi.Arguments = $edgeArgs
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi); $p.BeginOutputReadLine(); $p.BeginErrorReadLine()
    if ($NoWait) { return $p }      # the caller watches for the picture itself, so a window stays responsive
    if (-not $p.WaitForExit(25000)) { try { $p.Kill() } catch { Add-SilentError $_ } }
    for ($i = 0; $i -lt 20 -and -not (Test-Path $PngPath); $i++) { Start-Sleep -Milliseconds 150 }
    return (Test-Path $PngPath)
}

# The headline as HTML. Punch words get the highlight: words marked *like this*, words in CAPITALS (apart from names
# such as GTA) and money amounts. Emoji are wrapped so they can be drawn as stickers.
function ConvertTo-HookHtml([string]$text) {
    $script:hkEmoji = @(); $held = [regex]::Replace($text.Trim(), $script:EmojiPattern, { param($m) $script:hkEmoji += , $m.Value; [string][char](0xE000 + $script:hkEmoji.Count - 1) })
    # a swear is starred word by word AFTER the *punch* markup is read, so its star is never taken for markup (Caption-Styles.ps1)
    $star = [bool](Get-Command ConvertTo-StarredSwears -ErrorAction SilentlyContinue)
    $enc = { param($t) $t = [string]$t; if ($star) { $t = ConvertTo-StarredSwears $t }; [Net.WebUtility]::HtmlEncode($t) }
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
    $pr = Get-BrandPair $b; $stack = [string]$pr.stack; $wt = [int]$pr.weight      # the brand's headline face
    $css = "$scope .box{display:inline-block;max-width:900px;text-wrap:balance;transform:rotate($([double]$b.tilt)deg);$(if ($b.shadow) { 'filter:drop-shadow(0 8px 18px rgba(0,0,0,.55));' })}`n"
    $css += "$scope .h{font-family:$stack;font-weight:$wt;$(if ($pr.stretch) { "font-stretch:$($pr.stretch);" })font-size:${fs}px;line-height:1.52;letter-spacing:-0.01em;$(if ($b.caps) { 'text-transform:uppercase;' })color:$($b.text);"
    switch ([string]$b.shape) {
        'outline' { $css += "display:inline;-webkit-text-stroke:$([int]($fs * 0.16))px $($b.block);paint-order:stroke fill;line-height:1.3}`n$scope b{font-weight:$wt;color:$($b.highlight)}`n" }
        'card'    { $css += "display:inline-block;line-height:1.3;background:$($b.block);padding:$([int]($fs * 0.30))px $([int]($fs * 0.44))px $([int]($fs * 0.36))px;border-radius:$($r)px;border-bottom:$([int]($fs * 0.16))px solid $($b.highlight)}`n$scope b{font-weight:$wt;background:$($b.highlight);color:$($b.highlightText);border-radius:$([int]($r * 0.5))px;padding:0 $([int]($fs * 0.12))px}`n" }
        default   { $css += "display:inline;background:$($b.block);padding:$([int]($fs * 0.10))px $([int]($fs * 0.30))px $([int]($fs * 0.16))px;border-radius:$($r)px;-webkit-box-decoration-break:clone;box-decoration-break:clone}`n$scope b{font-weight:$wt;background:$($b.highlight);color:$($b.highlightText);border-radius:$([int]($r * 0.55))px;padding:0 $([int]($fs * 0.10))px;margin:0 -$([int]($fs * 0.04))px}`n" }
    }
    # Emoji. "sticker": bigger, tilted, richer colour, a dark cartoon edge and a soft drop shadow, so it reads as a sticker
    # slapped on the cover. They are drawn from the system's colour emoji as shapes, so they stay sharp at any size.
    $inv = [Globalization.CultureInfo]::InvariantCulture; $os = $o.ToString('0.#', $inv); $face = Get-CoverEmojiFace
    if ([string]$b.emoji -eq 'sticker') {
        $css += "$scope .e{display:inline-block;font-family:$face;font-weight:400;-webkit-text-stroke:0;font-size:1.26em;line-height:1;vertical-align:-0.14em;margin:0 0.03em 0 0.08em;transform:rotate(-8deg);text-transform:none;" +
                "filter:saturate(1.4) contrast(1.08) brightness(1.04) drop-shadow(${os}px 0 0 #0b0b0d) drop-shadow(-${os}px 0 0 #0b0b0d) drop-shadow(0 ${os}px 0 #0b0b0d) drop-shadow(0 -${os}px 0 #0b0b0d) drop-shadow(0 $([int]($fs * 0.06))px $([int]($fs * 0.05))px rgba(0,0,0,.45))}`n"
    } else {
        $css += "$scope .e{display:inline-block;font-family:$face;font-weight:400;-webkit-text-stroke:0;line-height:1;vertical-align:-0.06em;text-transform:none}`n"
    }
    return $css
}

# Draws the cover for a picture $W wide. Returns @{ Path; Width; Height }, or $null.
#   A template: a see-through picture the size of the whole frame ($W x $H) holding the shade, the label and the headline.
#   Classic:    a see-through picture trimmed to the headline, which the clip maker places by Get-HookCoverMargin.
# $H is the height of the clip; when the caller does not give it, the clip maker's own is used, else an upright 9:16.
# The number and look are kept in the brand's record unless -NoRecord (a preview, a test).
# No headline, no cover: a text that is empty, or only a series label and a number, draws nothing at all. An empty
# card or a series strip over nothing reads as a mistake, so a clip with no headline opens on its bare picture.
# $Slot: the band a layout gives the headline (Top, Bottom in pixels), see Get-CoverLayer.
function Test-CoverHasHeadline([string]$Text) { return [bool](((Get-CoverPlainText ([string]$Text)) -replace '^\s*#\d+\s*$', '') -replace '[^A-Za-z0-9]', '') }
function New-HookCover([string]$Text, [int]$W, [string]$OutDir, $Brand, [int]$H = 0, [switch]$NoRecord, $Slot = $null) {
    if (-not $Text -or -not (Test-CoverHasHeadline $Text) -or -not (Get-EdgePath)) { return $null }
    if (-not $Brand) { $Brand = Get-Brand }
    $record = (-not $NoRecord -and -not (Get-Variable -Name PreviewDir -Scope Script -ValueOnly -ErrorAction SilentlyContinue))
    $num = $null; try { $num = (Get-CoverNumber $Text $Brand).Number } catch { Add-SilentError $_ }
    if ([string]$Brand.template -and [string]$Brand.template -ne 'classic') {
        $made = New-HookCoverLayer $Text $W $H $OutDir $Brand $num $Slot
        if ($made -and $record) { Register-CoverDrawn $Text $Brand $num }
        return $made
    }
    $Text = (Split-CoverTitle $Text).Text; if (-not $Text) { return $null }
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
        if (-not (Test-ClipDrawingRoute)) {      # PowerShell 7 and a Mac: the same trim without System.Drawing (Image.ps1)
            $pic = Read-ClipPixels $shot; $bb = $pic.AlphaBounds(2, 6); if (-not $bb) { return $null }
            $x0 = [Math]::Max(0, $bb[0] - 2); $y0 = [Math]::Max(0, $bb[1] - 2); $cw = [Math]::Min($pic.Width - $x0, $bb[2] - $x0 + 5); $ch = [Math]::Min($pic.Height - $y0, $bb[3] - $y0 + 5)
            $cw -= $cw % 2; $ch -= $ch % 2
            $pic.Crop($x0, $y0, $cw, $ch).Save($png)
            Remove-Item $html, $shot -Force -ErrorAction SilentlyContinue
            if ($record) { Register-CoverDrawn $Text $Brand $num }; return @{ Path = $png; Width = $cw; Height = $ch }
        }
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
        if ($record) { Register-CoverDrawn $Text $Brand $num }; return @{ Path = $png; Width = $cw; Height = $ch }
    } catch { return $null }
}

# Adds the cover to a finished filter graph (one whose picture is labelled [v]). $Align 8 = measured from the top,
# 2 = from the bottom; $Margin in pixels. With -OnFirstFrame the cover is fully there on the very first frame (that
# frame is what a profile page shows); otherwise it drops in from slightly above with a quick fade. It always fades out.
# $RelPath is the picture's path as ffmpeg will see it (relative to the folder ffmpeg runs in).
# $MaxH: a trimmed cover taller than this is made smaller to fit (a layout that gives the headline a band of its own).
function Add-HookCoverToGraph([string]$Graph, [string]$RelPath, [int]$CoverH, [int]$H, [double]$From, [double]$To, [int]$Align, [int]$Margin, [switch]$OnFirstFrame, [int]$MaxH = 0) {
    if (([regex]::Matches($Graph, '\[v\]')).Count -ne 1) { return $Graph }      # the finished picture must be labelled [v] exactly once
    $inv = [Globalization.CultureInfo]::InvariantCulture; $f = { param([double]$x) $x.ToString('0.###', $inv) }
    $shrink = ''; if ($MaxH -gt 40 -and $CoverH -lt $H -and $CoverH -gt $MaxH) { $shrink = "scale=-2:$($MaxH):flags=lanczos,"; $CoverH = $MaxH }
    $y = if ($CoverH -ge $H) { 0 } elseif ($Align -eq 2) { [Math]::Max(0, $H - $Margin - $CoverH) } else { $Margin }      # a template layer is the whole picture, so it starts at the top
    $dur = [Math]::Max(0.6, $To - $From); $still = ($OnFirstFrame -and $From -le 0.01)
    $src = "movie=$($RelPath):loop=0,setpts=N/30/TB,fps=30,format=rgba,$($shrink)trim=duration=$(& $f $dur),$(if (-not $still) { 'fade=t=in:st=0:d=0.14:alpha=1,' })fade=t=out:st=$(& $f ($dur - 0.24)):d=0.24:alpha=1,setpts=PTS+$(& $f $From)/TB[hkc]"
    $yExpr = if ($still -or $CoverH -ge $H) { "$y" } else { "'$y-26*max(0\,1-(t-$(& $f $From))/0.16)'" }
    return $Graph.Replace('[v]', '[hkv]') + ";$src;[hkv][hkc]overlay=x=(W-w)/2:y=$($yExpr):eof_action=pass[v]"
}

# ---------- preview for the Brand page ----------
# His own clips as sample material (the audit's ruling 8): every clip in a clips.json whose file is there counts, with or
# without a headline (the song's name stands in for a missing one, as the Preview page does); the newest clips.json first,
# at most $Count; never padded with stock. Each is [ordered]@{ Title; HasTitle; Song; Clip; Name; Payoff }. No frame is cut here.
function Get-BrandSongTitle($m) {
    foreach ($s in @($(if ($m.PSObject.Properties['moment'] -and $m.moment -and $m.moment.PSObject.Properties['song']) { $m.moment.song }), $(if ($m.PSObject.Properties['song']) { $m.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
function Find-BrandSamples([int]$Count = 9) {
    $out = @(); $root = Get-HighlightsRoot
    if ($root -and (Test-Path -LiteralPath $root)) {
        foreach ($tf in (Get-ChildItem -LiteralPath $root -Recurse -Filter clips.json -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
            $metas = @(); try { $metas = @((Get-Content -LiteralPath $tf.FullName -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ }
            foreach ($m in $metas) {
                if ($out.Count -ge $Count) { break }
                if (-not $m -or -not $m.PSObject.Properties['clip'] -or -not $m.clip) { continue }
                $clip = Join-Path $tf.DirectoryName "$($m.clip).mp4"; if (-not (Test-Path -LiteralPath $clip)) { continue }
                $title = ''; if ($m.PSObject.Properties['title']) { $title = ([string]$m.title).Trim() }
                $song = Get-BrandSongTitle $m
                $pay = $null; if ($m.PSObject.Properties['payoff'] -and $null -ne $m.payoff) { $pay = [double]$m.payoff }
                $out += [ordered]@{ Title = $(if ($title) { $title } else { $song }); HasTitle = [bool]$title; Song = $song; Clip = $clip; Name = [string]$m.clip; Payoff = $pay }
            }
            if ($out.Count -ge $Count) { break }
        }
    }
    return $out
}
# No clips at all: headlines of the kind this creator makes (Settings, What you make), short and long, so the page can be judged.
function Get-BrandStockTitles {
    switch (Get-ContentKind) {
        'reaction' { return @('the FINAL CHORUS got him', 'he was NOT ready for that verse', 'this beat switch is CRAZY', 'first time hearing the whole album', 'why did nobody tell me about her', 'that bridge changed EVERYTHING', 'verse of the YEAR', 'I had to pause it', 'the outro broke him') }
        'talk'     { return @('the advice I wish I got at 20', 'nobody talks about THIS part', 'I was WRONG about it', 'three things that actually work', 'the question that changed my mind', 'stop doing this on camera', 'what the numbers REALLY say', 'it took me ten years to learn', 'the honest answer') }
        'other'    { return @('the part nobody shows you', 'I did NOT expect this', 'it finally worked', 'three tries. ONE result.', 'this is why I started', 'the mistake that cost me a week', 'watch what happens NEXT', 'what I would do differently', 'the short version') }
        default    { return @('sold my treasure for SIX BANDS', 'this NPC did NOT see it coming', 'worst getaway driver EVER', 'I should not have opened that door', 'he really tried to be a hero', 'the cops were NOT ready', 'one shot. ONE.', 'the plan lasted nine seconds', 'do NOT trust the bridge') }
    }
}
# Where the sample frames are kept: the app's cache folder (Get-ClipCacheDir) when the engine has it, else tools\brandframes as before.
function Get-BrandFrameDir {
    if (Get-Command Get-ClipCacheDir -ErrorAction SilentlyContinue) { return (Join-Path (Get-ClipCacheDir) 'brandframes') }
    return (Join-Path $script:ToolsDir 'brandframes')
}
# One sample's 9:16 frame: the moment before the payoff (else 5 s in), cropped 9:16, 540 x 960, lifted a little; cut once into
# $CacheDir (default Get-BrandFrameDir) under a name that changes when the clip does. The JPEG's path, or $null (no ffmpeg, no file).
function Get-BrandSampleFrame($Sample, [string]$CacheDir = '') {
    if (-not $Sample -or -not $Sample.Clip) { return $null }
    $f = Get-Item -LiteralPath $Sample.Clip -ErrorAction SilentlyContinue; if (-not $f) { return $null }
    $at = if ($null -ne $Sample.Payoff) { [Math]::Max(0, [double]$Sample.Payoff - 1) } else { 5 }
    if (-not $CacheDir) { $CacheDir = Get-BrandFrameDir }
    try { New-Item -ItemType Directory -Force $CacheDir | Out-Null } catch { Add-SilentError $_; return $null }
    $sha = [Security.Cryptography.SHA1]::Create()
    try { $key = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)|$([int]$at)"))) -replace '-', '').Substring(0, 20).ToLower() } finally { $sha.Dispose() }
    $jpg = Join-Path $CacheDir "brandframe-$key.jpg"
    if ((Test-Path -LiteralPath $jpg) -and (Get-Item -LiteralPath $jpg).Length -gt 0) { return $jpg }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return $null }
    $tmp = $jpg + '.' + [Guid]::NewGuid().ToString('N') + '.jpg'
    [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([string][int]$at), '-i', $f.FullName, '-frames:v', '1', '-vf', 'crop=ih*9/16:ih,scale=540:960,eq=gamma=1.15', '-q:v', '4', $tmp) 'BelowNormal')
    if (Test-Path -LiteralPath $tmp) { try { Move-Item -LiteralPath $tmp -Destination $jpg -Force } catch { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }
    if ((Test-Path -LiteralPath $jpg) -and (Get-Item -LiteralPath $jpg).Length -gt 0) { return $jpg }
    return $null
}
# Up to $Count of his own clips with their frames, for the Brand page's picture: @{ Title; Frame (a 9:16 still, or $null) }.
# No clips is an empty list: New-BrandPreview then shows the stock headlines on plain tiles.
function Get-BrandSamples([int]$Count = 9) { return @(Find-BrandSamples $Count | ForEach-Object { @{ Title = [string]$_.Title; Frame = (Get-BrandSampleFrame $_) } }) }
# The numbers Count up puts on the covers of the grid (Get-CoverNumber): a headline with its own #n or a number on record keeps
# it; the others get the numbers Count up would hand out, the oldest tile (the last) first, one per headline (the same
# headline twice is one number, as the record keys it). Returns @{ tile index = number }; empty unless the brand counts up.
function Get-BrandPreviewNumbers($Brand, [string[]]$Titles) {
    $nums = @{}; $auto = ([string]$Brand.numbering -eq 'auto' -and [string]$Brand.template -ne 'classic'); $next = [int]$Brand.nextNumber; $given = @{}
    for ($i = @($Titles).Count - 1; $i -ge 0; $i--) {
        $t = [string]$Titles[$i]; if (-not (Test-CoverHasHeadline $t)) { continue }
        $g = Get-CoverNumber $t $Brand
        if (-not $g.New) { if ($null -ne $g.Number) { $nums[$i] = [int]$g.Number }; continue }
        if (-not $auto) { continue }
        $key = Get-CoverTitleKey $t; if (-not $given.ContainsKey($key)) { $given[$key] = $next; $next++ }; $nums[$i] = $given[$key]
    }
    return $nums
}
# The app's own condensed face (Web\ui\ui.css), from its Fonts folder, for the words of the Brand page's picture.
function Get-BrandPageFaceCss {
    $dir = Join-Path $PSScriptRoot 'Fonts'; $css = ''
    foreach ($w in @(@(400, 'Regular'), @(600, 'SemiBold'), @(700, 'Bold'))) {
        $f = Join-Path $dir "BarlowCondensed-$($w[1]).ttf"
        if (Test-Path $f) { $css += "@font-face{font-family:'Barlow Condensed';font-weight:$($w[0]);src:url('$(ConvertTo-CoverFileUrl $f)')}`n" }
    }
    return $css
}
# One picture for the Brand page: YOUR PAGE AS A STRANGER SEES IT. A profile with the brand's own mark, name and
# handle over a grid of nine places holding his own covers, each cropped the way a profile crops them (fewer clips leave
# places empty; no clips at all shows the stock headlines on plain tiles); beside it a phone showing the newest clip's
# first frame as the feed shows it (with TikTok's own buttons ghosted in), and the brand on one small sheet.
# The covers are drawn by the same code the clip maker uses, so what is seen here is what a clip gets. No view counts.
function New-BrandPreview($Brand, [string]$PngPath, $Samples, [string]$SampleText, [switch]$NoWait) {
    if ($null -eq $Samples) { $Samples = Get-BrandSamples 9 }
    $Samples = @(@($Samples) | Where-Object { $_ })
    if (-not $Samples.Count) { $Samples = @(Get-BrandStockTitles | ForEach-Object { @{ Title = $_; Frame = $null } }) }
    $n = [Math]::Min(9, $Samples.Count)
    $css = New-Object Text.StringBuilder; $tiles = New-Object Text.StringBuilder
    $enc = { param($s) [Net.WebUtility]::HtmlEncode([string]$s) }
    $pair = Get-BrandPair $Brand; $acc = [string]$Brand.accent; $inkc = [string]$Brand.ink; $pap = [string]$Brand.paper; $onAcc = Get-ReadableOn $acc $inkc $pap
    $titles = @(for ($i = 0; $i -lt $n; $i++) { if ($i -eq 0 -and $SampleText) { $SampleText } else { [string]$Samples[$i].Title } })
    $nums = Get-BrandPreviewNumbers $Brand $titles
    $bgOf = { param($i) $s = $Samples[$i]; if ($s.Frame) { "background:url('$(ConvertTo-CoverFileUrl $s.Frame)') center/cover" } else { 'background:#24242a' } }
    for ($i = 0; $i -lt 9; $i++) {
        if ($i -ge $n) { [void]$tiles.Append('<div class="tile"></div>'); continue }
        $num = $(if ($nums.ContainsKey($i)) { $nums[$i] } else { $null })
        $tile = if ($Brand.firstFrame) { Get-CoverTile $titles[$i] $Brand "g$i" 132 $true (& $bgOf $i) $num } else { @{ Css = ''; Html = "<div style=`"width:132px;height:176px;$(& $bgOf $i)`"></div>" } }
        [void]$css.Append($tile.Css); [void]$tiles.Append("<div class=`"tile`">$($tile.Html)</div>")
    }
    $ph = Get-CoverTile $titles[0] $Brand 'ph' 222 $false (& $bgOf 0) $(if ($nums.ContainsKey(0)) { $nums[0] } else { $null }); [void]$css.Append($ph.Css)
    $ghost = '<div class="ui"><i style="top:214px"></i><i style="top:246px"></i><i style="top:278px"></i><i style="top:310px"></i><u style="width:112px;bottom:44px"></u><u style="width:142px;bottom:30px"></u><u style="width:84px;bottom:16px"></u></div>'
    # who the page belongs to
    $name = ([string]$Brand.name).Trim(); $handle = ([string]$Brand.handle).Trim().TrimStart('@'); $mono = Get-BrandMonogram $name $handle; $logo = [string]$Brand.logo
    $avatar = if ($logo -and (Test-Path -LiteralPath $logo)) { "<s style=`"background:#fff url('$((ConvertTo-CoverFileUrl $logo) -replace "'", '%27')') center/cover`"></s>" }
              elseif ($mono) { "<s style=`"background:$acc;color:$onAcc;font-family:$($pair.stack);font-weight:$($pair.weight);font-size:$(if ($mono.Length -gt 1) { 22 } else { 27 })px`">$(& $enc $mono)</s>" }
              else { '<s style="background:rgba(255,255,255,.16)"></s>' }
    $who = "<b>$(if ($name) { & $enc $name } else { 'Your page' })</b><span>$(if ($handle) { '@' + (& $enc $handle) } else { 'add your name and handle under Identity' })</span>"
    $tplName = [string]$script:CoverTemplates[$(if ($script:CoverTemplates.Contains([string]$Brand.template)) { [string]$Brand.template } else { 'marquee' })].label
    $sheet = "<div class=`"sheet`"><div class=`"sw`"><p style=`"background:$acc`"></p><p style=`"background:$inkc`"></p><p style=`"background:$pap`"></p></div><div class=`"ty`"><span style=`"font-family:$($pair.stack);font-weight:$($pair.weight);$(if ($pair.stretch) { "font-stretch:$($pair.stretch);" })$(if ($Brand.caps) { 'text-transform:uppercase;' })letter-spacing:$($pair.track)`">Headline</span><small style=`"font-family:'$($pair.sub)','Segoe UI',sans-serif;$($pair.subCss)`">Label</small></div><div class=`"nm`">$(& $enc $pair.label) type, $(& $enc $tplName) cover</div></div>"
    $page = @"
<!doctype html><html><head><meta charset="utf-8"><style>
$(Get-BrandFontFaceCss)$(Get-BrandPageFaceCss)html,body{margin:0;background:transparent;width:670px;height:608px;overflow:hidden;font-family:'Barlow Condensed','Bahnschrift Condensed','Arial Narrow',sans-serif;color:#fff}
.who{position:absolute;left:0;top:0;width:402px;height:62px;display:flex;align-items:center;gap:12px}
.who s{flex:none;width:54px;height:54px;border-radius:27px;display:flex;align-items:center;justify-content:center;text-decoration:none}
.who b{font-size:16px;font-weight:700;display:block;line-height:1.25}.who span{font-size:12px;opacity:.62;display:block}
.grid{position:absolute;left:0;top:74px;width:402px;display:grid;grid-template-columns:repeat(3,132px);gap:3px}
.tile{position:relative;width:132px;height:176px;overflow:hidden;border-radius:2px}
.lab{position:absolute;left:444px;top:0;height:62px;display:flex;flex-direction:column;justify-content:center}
.lab b{font-size:13px;font-weight:600}.lab span{font-size:12px;opacity:.62}
.phone{position:absolute;left:444px;top:74px;width:222px;height:395px;border-radius:20px;overflow:hidden;box-shadow:0 0 0 3px #2a2a30}
.ui i{position:absolute;right:8px;width:24px;height:24px;border-radius:12px;background:rgba(255,255,255,.34)}
.ui u{position:absolute;left:10px;height:6px;border-radius:3px;background:rgba(255,255,255,.34)}
.sheet{position:absolute;left:444px;top:492px;width:222px;height:116px}
.sw{display:flex;gap:4px}.sw p{margin:0;flex:1;height:30px;border-radius:5px;box-shadow:inset 0 0 0 1px rgba(255,255,255,.16)}
.ty{display:flex;align-items:baseline;gap:10px;margin-top:11px;white-space:nowrap;overflow:hidden}.ty span{font-size:25px;line-height:1.1}.ty small{font-size:11px;opacity:.8}
.nm{font-size:12px;opacity:.62;margin-top:6px}
$($css.ToString())
</style></head><body><div class="who">$avatar<div>$who</div></div><div class="grid">$($tiles.ToString())</div><div class="lab"><b>In the feed</b><span>the first second of your newest clip</span></div><div class="phone">$($ph.Html)$ghost</div>$sheet$($script:CoverFitScript)</body></html>
"@
    $html = [IO.Path]::ChangeExtension($PngPath, '.html')
    [IO.File]::WriteAllText($html, $page, (New-Object Text.UTF8Encoding($false)))
    if ($NoWait) { return @{ Proc = (Invoke-EdgeShot $html $PngPath 670 608 1.5 'clip-brand-edge' -NoWait); Png = $PngPath; Html = $html } }
    $ok = Invoke-EdgeShot $html $PngPath 670 608 1.5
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
        [IO.File]::WriteAllText($html, "<!doctype html><html><head><meta charset=`"utf-8`"><style>html,body{margin:0;background:transparent;overflow:hidden}body{display:flex}div{width:96px;height:96px;font:74px/96px $(Get-CoverEmojiFace);text-align:center;flex:none}</style></head><body>$cells</body></html>", (New-Object Text.UTF8Encoding($false)))
        if (Invoke-EdgeShot $html $shot (96 * $need.Count) 96 1 'clip-emoji-edge') {
            if (-not (Test-ClipDrawingRoute)) { $pic = Read-ClipPixels $shot; for ($i = 0; $i -lt $need.Count; $i++) { $pic.Crop(96 * $i, 0, 96, 96).Save((Get-EmojiFile $need[$i])) } } else {      # PowerShell 7 and a Mac: the same cells without System.Drawing (Image.ps1)
            Add-Type -AssemblyName System.Drawing
            $bmp = New-Object Drawing.Bitmap $shot
            try { for ($i = 0; $i -lt $need.Count; $i++) { $cut = $bmp.Clone((New-Object Drawing.Rectangle (96 * $i), 0, 96, 96), [Drawing.Imaging.PixelFormat]::Format32bppArgb); $cut.Save((Get-EmojiFile $need[$i]), [Drawing.Imaging.ImageFormat]::Png); $cut.Dispose() } } finally { $bmp.Dispose() }
            }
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
