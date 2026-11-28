# Routes for the Brand page (Web\pages\brand), from Clip-Brand.ps1, Hook-Cover.ps1 and Cover-Design.ps1. ASCII-only source.
#   GET  /api/brand                  the saved brand (Get-Brand), the kits, cover templates and type pairs, the swatches, the choices, his clips as samples,
#                                    and the look of the saved brand (below)
#   GET  /api/brand/look?brand=<json>&op=<op>&key=<k>&value=<v>&sample=<text>
#                                    a brand being edited, with ONE change made the engine's own way (Set-BrandKit, Set-BrandPair, Set-BrandPaletteColour,
#                                    Sync-BrandLegacy, as Clip-Brand.ps1's handlers do), and its look: the page preview (every cover laid out by Get-CoverTile,
#                                    the clip maker's own code), the page check (Test-BrandCohesion, Test-BrandPalette), the template diagrams, the mark.
#                                    It changes nothing, so it is a GET (nothing is written and nothing is logged).
#   GET  /api/brand/frame?i=n        sample n's frame (a 9:16 still of his own clip, cached in the preview cache)
#   GET  /api/brand/logo[?f=<name>]  the saved brand's logo picture, or the picture of that name in the logo upload folder (.png .jpg .jpeg .webp .bmp)
#   POST /api/brand/logo             the bytes of a picture (Register-ClipUpload, folder uploads/logo); answers { Full }, changes nothing in brand.json
#   POST /api/brand/save             { brand: {...} }  Save-Brand (brand.json; the server's BrandFile seam redirects it, which the tests use)
# Nothing here is kept between requests but the sample list in $ClipShared (10 s), so a keystroke does not search the Highlights folder again.

. (Join-Path $script:CoreRoot 'Hook-Cover.ps1')       # Get-Brand, Save-Brand, Get-BrandSamples' rules; it loads Cover-Design.ps1 (the kits, templates, pairs, Get-CoverTile)
. (Join-Path $script:CoreRoot 'Caption-Styles.ps1')   # ConvertTo-StarredSwears: the clip maker (Convert-Clip.ps1) stars a swear in a headline, so the preview does too

# COPIED FROM Clip-Brand.ps1:25-29 (the swatches a creator can pick for their own brand; not the app's colours)
$script:BrSwatches = [ordered]@{
    accent = @('#FFD400', '#FF5A1F', '#C8201A', '#E8336D', '#8B5CFF', '#2F6BFF', '#B8F04A', '#D9B45B')
    ink    = @('#0B0B0F', '#141210', '#0A1A2F', '#1A0B2E', '#10231C', '#2A0F12')
    paper  = @('#FFFFFF', '#F5F3EE', '#F4EFE6', '#FFF7F0', '#F2F0E6', '#EAF2FF')
}
# COPIED FROM Clip-Brand.ps1:30-32 (the three colours, their names and what each is for)
$script:BrRoles = @(
    [ordered]@{ Key = 'accent'; Label = 'Accent'; Tip = 'The one colour that is yours: punch words, the series strip, the rule. Use it sparingly and it gets noticed.' },
    [ordered]@{ Key = 'ink'; Label = 'Ink'; Tip = 'The dark: the shade behind the words, and the words on a paper card.' },
    [ordered]@{ Key = 'paper'; Label = 'Paper'; Tip = 'The light: the headline on a shade, and the card itself.' })
# COPIED FROM Clip-Brand.ps1:186-187, 202, 206, 209-213, 218-222 (every segmented row: its label, its choices as tag=label, its tooltip)
$script:BrSegs = [ordered]@{
    size        = @{ Label = 'Size'; Opts = @('M=Medium', 'L=Large', 'XL=Huge'); Tip = 'The biggest the headline may be. Long headlines step down by themselves so they stay inside the cover.' }
    caps        = @{ Label = 'Letters'; Opts = @('no=As typed', 'yes=ALL CAPS'); Tip = '' }
    numbering   = @{ Label = 'Number'; Opts = @('off=Off', 'auto=Count up'); Tip = 'Count up: each new headline gets the next number, and keeps it when the clip is made again. A headline can carry its own by starting with #12.' }
    treat       = @{ Label = 'Picture'; Opts = @('auto=Default', 'none=Clean', 'scrim=Shade', 'tint=Tint'); Tip = 'What the cover does to the picture behind the words. Default is what the template was designed with. Clean leaves it alone. Shade darkens it in your ink. Tint washes it in your accent.' }
    shape       = @{ Label = 'Shape'; Opts = @('blocks=Blocks', 'card=Card', 'outline=Outline'); Tip = 'Blocks: a block behind each line. Card: one card with a coloured edge. Outline: big edged letters with no block.' }
    position    = @{ Label = 'Sits'; Opts = @('top=Top', 'upper=Upper', 'middle=Middle'); Tip = 'Upper is inside the part of the video your profile page shows. Top gets cut off there.' }
    tilt        = @{ Label = 'Tilt'; Opts = @('-3=Left', '0=Straight', '3=Right'); Tip = '' }
    round       = @{ Label = 'Corners'; Opts = @('0=Square', '26=Soft', '50=Round'); Tip = '' }
    captionSize = @{ Label = 'Captions'; Opts = @('S=Small', 'M=Medium', 'L=Large'); Tip = 'How big the words you say are on a clip. Medium is capital letters about 80 pixels tall on a full-height clip. All three stay clear of the buttons the apps draw over a video. Not shown in the preview.' }
    firstFrame  = @{ Label = 'Appears'; Opts = @('yes=On frame one', 'no=Drops in'); Tip = 'On frame one: the cover is there on the very first frame, which is the picture your profile page shows. Drops in: it arrives a moment after the video starts, so the page shows the bare video.' }
    emoji       = @{ Label = 'Emoji'; Opts = @('sticker=Sticker', 'plain=Plain'); Tip = 'Sticker: bigger, tilted, richer colour with a dark cartoon edge. Plain: the standard emoji in line with the words.' }
    camPlace    = @{ Label = 'You'; Opts = @('band=Box', 'left=Left', 'centre=Middle', 'right=Right'); Tip = 'Where you go when your camera was recorded on its own (Home, Record my camera on its own): cut out of your green screen and placed over the full picture. Box keeps the old camera box on top. Not shown in the preview.' }
    camSize     = @{ Label = 'Your size'; Opts = @('S=Small', 'M=Medium', 'L=Large'); Tip = '' }
}
# The brand's fields the page edits and sends back, and what each may hold (Get-Brand's own rules, Hook-Cover.ps1:46-67). numbers, recent and version are the
# file's own record (Save-Brand keeps them from the file) and are never taken from the browser; nor is ledgerMine, which would let a save overwrite that record.
$script:BrHex = @('accent', 'ink', 'paper', 'block', 'text', 'highlight', 'highlightText')
$script:BrSets = @{ shape = @('blocks', 'card', 'outline'); size = @('M', 'L', 'XL'); position = @('top', 'upper', 'middle'); camPlace = @('band', 'left', 'centre', 'right'); camSize = @('S', 'M', 'L')
    captionSize = @('S', 'M', 'L'); treat = @('auto', 'none', 'scrim', 'tint'); numbering = @('off', 'auto'); emoji = @('sticker', 'plain') }
$script:BrBools = @('caps', 'firstFrame', 'markOn', 'sign', 'seriesOn', 'shadow', 'nextNumberSet')
$script:BrTexts = [ordered]@{ name = 40; handle = 30; series = 24 }
$script:BrFields = @($script:BrHex + @($script:BrSets.Keys) + $script:BrBools + @($script:BrTexts.Keys) + @('template', 'pair', 'kit', 'font', 'preset', 'round', 'tilt', 'nextNumber', 'logo'))

# ---------- the logo: the saved one, none, or a picture in the logo upload folder ----------
$script:BrLogoExt = @('.png', '.jpg', '.jpeg', '.webp', '.bmp')
function Get-BrLogoDir { return (Get-ClipUploadDir $script:ClipPosts['/api/brand/logo']) }
# A file that lies directly in the logo upload folder (the folder Get-ClipUploadDir gives this route), is a picture by its name and exists.
function Test-BrUploadedLogo([string]$Path) {
    if (-not $Path -or $Path.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0 -or -not [IO.Path]::IsPathRooted($Path)) { return $false }
    try { $full = [IO.Path]::GetFullPath($Path) } catch { return $false }
    $dir = (Get-BrLogoDir).TrimEnd('\', '/'); $parent = ([IO.Path]::GetDirectoryName($full) + '').TrimEnd('\', '/')
    return ([string]::Equals($parent, $dir, $script:PathCmp) -and ($script:BrLogoExt -contains [IO.Path]::GetExtension($full).ToLower()) -and (Test-Path -LiteralPath $full -PathType Leaf))
}
# The address the page draws a brand's logo from, or '' when there is none to draw.
function Get-BrLogoUrl([string]$Logo) {
    if (-not $Logo) { return '' }
    if (Test-BrUploadedLogo $Logo) { return '/api/brand/logo?f=' + [Uri]::EscapeDataString([IO.Path]::GetFileName($Logo)) }
    if ($Logo -ceq [string](Get-Brand).logo -and (Test-Path -LiteralPath $Logo -PathType Leaf) -and ($script:BrLogoExt -contains [IO.Path]::GetExtension($Logo).ToLower())) { return '/api/brand/logo' }
    return ''
}

# ---------- reading a brand from the browser ----------
function Test-BrNumber($v) { return ($v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [decimal]) }
# The saved brand with the fields of $In laid over it, each one checked. Returns @{ Brand; Bad } (Bad: the sentence to refuse it with).
function ConvertFrom-BrBody($In) {
    if ($null -eq $In -or $In -isnot [Management.Automation.PSCustomObject]) { return @{ Bad = 'No brand was sent.' } }
    $b = Get-Brand; $savedLogo = [string]$b.logo
    foreach ($p in $In.PSObject.Properties) {
        $k = $p.Name; $v = $p.Value
        if ($script:BrFields -cnotcontains $k) { return @{ Bad = "Not a brand field: $k." } }
        if ($script:BrHex -contains $k) { if ($v -isnot [string] -or $v -notmatch '^#[0-9A-Fa-f]{6}$') { return @{ Bad = "$k is a colour like #FFD400." } }; $b[$k] = $v.ToUpper(); continue }
        if ($script:BrSets.ContainsKey($k)) { if ($v -isnot [string] -or $script:BrSets[$k] -cnotcontains $v) { return @{ Bad = "$k is one of $($script:BrSets[$k] -join ', ')." } }; $b[$k] = $v; continue }
        if ($script:BrBools -contains $k) { if ($v -isnot [bool]) { return @{ Bad = "$k is true or false." } }; $b[$k] = $v; continue }
        if ($script:BrTexts.Contains($k)) {
            if ($v -isnot [string]) { return @{ Bad = "$k is text." } }
            $t = $v.Trim(); if ($k -eq 'handle') { $t = $t.TrimStart('@') }
            if ($t.Length -gt $script:BrTexts[$k] -or $t -match '[\x00-\x1F]') { return @{ Bad = "$k is at most $($script:BrTexts[$k]) letters on one line." } }
            $b[$k] = $t; continue
        }
        switch ($k) {
            'template' { if ($v -isnot [string] -or -not $script:CoverTemplates.Contains($v)) { return @{ Bad = 'Not a cover template.' } }; $b.template = $v }
            'pair'     { if ($v -isnot [string] -or ($v -and -not $script:BrandTypePairs.Contains($v))) { return @{ Bad = 'Not a type pair.' } }; $b.pair = $v }
            'kit'      { if ($v -isnot [string] -or ($v -and -not $script:BrandKits.Contains($v))) { return @{ Bad = 'Not a kit.' } }; $b.kit = $v }
            'font'     { if ($v -isnot [string] -or $v -notmatch '^[A-Za-z0-9 ]{1,60}$') { return @{ Bad = 'Not a typeface name.' } }; $b.font = $v }
            'preset'   { if ($v -isnot [string] -or $v -notmatch '^[a-z]{0,20}$') { return @{ Bad = 'Not a preset.' } }; $b.preset = $v }
            'round'    { if (-not (Test-BrNumber $v) -or [double]$v -lt 0 -or [double]$v -gt 50 -or [double]$v -ne [Math]::Floor([double]$v)) { return @{ Bad = 'round is a whole number from 0 to 50.' } }; $b.round = [int]$v }
            'tilt'     { if (-not (Test-BrNumber $v) -or [double]$v -lt -5 -or [double]$v -gt 5) { return @{ Bad = 'tilt is from -5 to 5.' } }; $b.tilt = [double]$v }
            'nextNumber' { if (-not (Test-BrNumber $v) -or [double]$v -lt 1 -or [double]$v -gt 9999 -or [double]$v -ne [Math]::Floor([double]$v)) { return @{ Bad = 'nextNumber is a whole number from 1 to 9999.' } }; $b.nextNumber = [int]$v }
            'logo'     { if ($v -isnot [string] -or ($v -and $v -cne $savedLogo -and -not (Test-BrUploadedLogo $v))) { return @{ Bad = 'The logo can be kept, taken off, or a picture you chose here.' } }; $b.logo = $v }
        }
    }
    return @{ Brand = $b; Bad = '' }
}
# The brand as the page holds it: the fields above only.
function Get-BrEditable($b) { $o = [ordered]@{}; foreach ($k in $script:BrFields) { if ($b.Contains($k)) { $o[$k] = $b[$k] } }; if (-not $o.Contains('nextNumberSet')) { $o.nextNumberSet = [bool]$b.nextNumberSet }; return $o }

# ---------- one change, the engine's way (COPIED FROM Clip-Brand.ps1's handlers: 327, 343, 348, 351, 353, 358-364, 369, 371, 373-375, 383) ----------
# Returns @{ Brand; Bad }.
function Invoke-BrOp($b, [string]$Op, [string]$Key, [string]$Value) {
    switch ($Op) {
        '' { }
        'kit' { if (-not $script:BrandKits.Contains($Key)) { return @{ Bad = 'Not a kit.' } }; $b = Set-BrandKit $b $Key }
        'template' { if (-not $script:CoverTemplates.Contains($Key)) { return @{ Bad = 'Not a cover template.' } }; $b.template = $Key; $b.kit = ''; $b = Sync-BrandLegacy $b }
        'pair' { if (-not $script:BrandTypePairs.Contains($Key) -or (@(Get-BrandPairNames) -notcontains $Key)) { return @{ Bad = 'Not a type pair this PC can draw.' } }; $b = Set-BrandPair $b $Key }
        'colour' {
            if ('accent', 'ink', 'paper' -notcontains $Key) { return @{ Bad = 'Not one of the three colours.' } }
            $t = ([string]$Value).Trim(); if ($t -match '^[0-9A-Fa-f]{6}$') { $t = "#$t" }
            if ($t -notmatch '^#[0-9A-Fa-f]{6}$') { return @{ Bad = 'A colour is a code like #FFD400.' } }
            $b = Set-BrandPaletteColour $b $Key $t
        }
        'seg' {
            if (-not $script:BrSegs.Contains($Key)) { return @{ Bad = 'Not a choice on this page.' } }
            $tags = @($script:BrSegs[$Key].Opts | ForEach-Object { ($_ -split '=', 2)[0] }); if ($tags -cnotcontains $Value) { return @{ Bad = "Not one of the $($script:BrSegs[$Key].Label) choices." } }
            switch ($Key) { 'caps' { $b.caps = ($Value -eq 'yes') } 'firstFrame' { $b.firstFrame = ($Value -eq 'yes') } 'round' { $b.round = [int]$Value } 'tilt' { $b.tilt = [double]$Value } default { $b[$Key] = $Value } }
            if ($Key -eq 'shape') { $b.highlightText = if ($Value -eq 'outline') { [string]$b.highlight } else { Get-ReadableOn ([string]$b.highlight) ([string]$b.ink) ([string]$b.paper) } }
            if ('treat', 'caps', 'round' -contains $Key) { $b.kit = '' }
        }
        'text' {
            if (-not $script:BrTexts.Contains($Key)) { return @{ Bad = 'Not a text field.' } }
            $t = ([string]$Value).Trim(); if ($Key -eq 'handle') { $t = $t.TrimStart('@') }
            if ($t.Length -gt $script:BrTexts[$Key] -or $t -match '[\x00-\x1F]') { return @{ Bad = "At most $($script:BrTexts[$Key]) letters." } }
            $b[$Key] = $t
        }
        'next' { $n = 0; if (-not [int]::TryParse(([string]$Value).Trim(), [ref]$n) -or $n -lt 1 -or $n -gt 9999) { return @{ Bad = 'The next number is a whole number from 1.' } }; $b.nextNumber = $n; $b.nextNumberSet = $true }
        'switch' { if ('seriesOn', 'markOn', 'sign' -notcontains $Key -or 'yes', 'no' -cnotcontains $Value) { return @{ Bad = 'Not a switch on this page.' } }; $b[$Key] = ($Value -eq 'yes') }
        'logo-clear' { $b.logo = '' }
        'logo-set' { if (-not (Test-BrUploadedLogo $Value)) { return @{ Bad = 'Not a picture chosen here.' } }; $b.logo = $Value }
        default { return @{ Bad = 'Not a change this page makes.' } }
    }
    return @{ Brand = $b; Bad = '' }
}

# ---------- the samples: his own clips ----------
# COPIED FROM Hook-Cover.ps1:237-262 (Get-BrandSamples) with the audit's ruling 8 applied: every clip with a file counts, with or without a headline (the song's
# name stands in for a missing one, as the Preview page does: Routes\preview.ps1 Get-ClipSongTitle); stock headlines only when he has no clips at all, on plain tiles;
# the frame is cut when it is asked for (GET /api/brand/frame), into the preview cache, not into tools\.
function Get-BrSongTitle($m) {
    foreach ($s in @($(if ($m.PSObject.Properties['moment'] -and $m.moment -and $m.moment.PSObject.Properties['song']) { $m.moment.song }), $(if ($m.PSObject.Properties['song']) { $m.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
function Find-BrSamples {
    $out = @(); $root = Get-HighlightsRoot
    if (Test-Path -LiteralPath $root) {
        foreach ($tf in (Get-ChildItem -LiteralPath $root -Recurse -Filter clips.json -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
            $metas = @(); try { $metas = @((Get-Content -LiteralPath $tf.FullName -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ }
            foreach ($m in $metas) {
                if ($out.Count -ge 9) { break }
                if (-not $m -or -not $m.PSObject.Properties['clip'] -or -not $m.clip) { continue }
                $clip = Join-Path $tf.DirectoryName "$($m.clip).mp4"; if (-not (Test-Path -LiteralPath $clip)) { continue }
                $title = ''; if ($m.PSObject.Properties['title']) { $title = ([string]$m.title).Trim() }
                $song = Get-BrSongTitle $m
                $pay = $null; if ($m.PSObject.Properties['payoff'] -and $null -ne $m.payoff) { $pay = [double]$m.payoff }
                $out += [ordered]@{ Title = $(if ($title) { $title } else { $song }); HasTitle = [bool]$title; Song = $song; Clip = $clip; Name = [string]$m.clip; Payoff = $pay }
            }
            if ($out.Count -ge 9) { break }
        }
    }
    return $out
}
function Get-BrSamples {
    $hit = $ClipShared['BrandSamples']
    if ($hit -and $hit.Root -eq (Get-HighlightsRoot) -and ([DateTime]::UtcNow - $hit.At).TotalSeconds -lt 10) { return @($hit.List) }
    $list = @(Find-BrSamples)
    $ClipShared['BrandSamples'] = @{ At = [DateTime]::UtcNow; Root = (Get-HighlightsRoot); List = $list }
    return $list
}
# No clips at all: the engine's stock headlines for what he makes (Hook-Cover.ps1:256-261), on plain tiles, with no counts.
function Get-BrStock {
    $stock = switch (Get-ContentKind) {
        'reaction' { 'the FINAL CHORUS got him', 'he was NOT ready for that verse', 'this beat switch is CRAZY', 'first time hearing the whole album', 'why did nobody tell me about her', 'that bridge changed EVERYTHING', 'verse of the YEAR', 'I had to pause it', 'the outro broke him' }
        'talk'     { 'the advice I wish I got at 20', 'nobody talks about THIS part', 'I was WRONG about it', 'three things that actually work', 'the question that changed my mind', 'stop doing this on camera', 'what the numbers REALLY say', 'it took me ten years to learn', 'the honest answer' }
        'other'    { 'the part nobody shows you', 'I did NOT expect this', 'it finally worked', 'three tries. ONE result.', 'this is why I started', 'the mistake that cost me a week', 'watch what happens NEXT', 'what I would do differently', 'the short version' }
        default    { 'sold my treasure for SIX BANDS', 'this NPC did NOT see it coming', 'worst getaway driver EVER', 'I should not have opened that door', 'he really tried to be a hero', 'the cops were NOT ready', 'one shot. ONE.', 'the plan lasted nine seconds', 'do NOT trust the bridge' }
    }
    return @($stock | ForEach-Object { [ordered]@{ Title = $_; HasTitle = $true; Song = ''; Clip = $null; Name = ''; Payoff = $null } })
}
# The 9:16 frame of one sample, cut once (COPIED FROM Hook-Cover.ps1:248-249: the moment before the payoff, else 5 s in; cropped 9:16, 540 x 960, lifted a little).
function Get-BrFrame($s) {
    if (-not $s.Clip) { return $null }
    $f = Get-Item -LiteralPath $s.Clip -ErrorAction SilentlyContinue; if (-not $f) { return $null }
    $at = if ($null -ne $s.Payoff) { [Math]::Max(0, [double]$s.Payoff - 1) } else { 5 }
    $jpg = Join-Path (Get-PreviewCacheDir) ('brandframe-' + (Get-PreviewKey $f "brandframe|$([int]$at)") + '.jpg')
    if ((Test-Path -LiteralPath $jpg) -and (Get-Item -LiteralPath $jpg).Length -gt 0) { return $jpg }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return $null }
    $tmp = $jpg + '.' + [Guid]::NewGuid().ToString('N') + '.jpg'
    [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ([string][int]$at), '-i', $f.FullName, '-frames:v', '1', '-vf', 'crop=ih*9/16:ih,scale=540:960,eq=gamma=1.15', '-q:v', '4', $tmp) 'BelowNormal')
    if (Test-Path -LiteralPath $tmp) { try { Move-Item -LiteralPath $tmp -Destination $jpg -Force } catch { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }
    if ((Test-Path -LiteralPath $jpg) -and (Get-Item -LiteralPath $jpg).Length -gt 0) { return $jpg }
    return $null
}

# ---------- the engine's cover HTML, as data the page builds with createElement ----------
# Get-CoverTile gives HTML text (div / span / b with class and style). The page never parses HTML, so the text is read here into a flat list of nodes:
# @{ p = parent index (-1 for the top); t = tag; c = class; s = style; mh, mn = data-maxh, data-min } or @{ p; x = text }. Anything else in it is refused.
function ConvertTo-BrNodes([string]$Html) {
    $nodes = New-Object Collections.ArrayList; $stack = New-Object Collections.Stack; $stack.Push(@{ i = -1; t = '' })
    $pos = 0
    foreach ($m in [regex]::Matches($Html, '<(/?)([a-z]+)((?:\s+[a-z-]+="[^"]*")*)\s*>|([^<]+)')) {
        if ($m.Index -ne $pos) { throw "the cover HTML has something unreadable at $pos" }
        $pos = $m.Index + $m.Length
        if ($m.Groups[4].Success) { [void]$nodes.Add([ordered]@{ p = $stack.Peek().i; x = [Net.WebUtility]::HtmlDecode($m.Groups[4].Value) }); continue }
        $tag = $m.Groups[2].Value
        if ($m.Groups[1].Value) { if ($stack.Peek().t -ne $tag) { throw "the cover HTML closes a $tag it did not open" }; [void]$stack.Pop(); continue }
        if ('div', 'span', 'b' -notcontains $tag) { throw "the cover HTML has a $tag" }
        $n = [ordered]@{ p = $stack.Peek().i; t = $tag }
        foreach ($a in [regex]::Matches($m.Groups[3].Value, '([a-z-]+)="([^"]*)"')) {
            $v = [Net.WebUtility]::HtmlDecode($a.Groups[2].Value)
            switch ($a.Groups[1].Value) { 'class' { $n.c = $v } 'style' { $n.s = $v } 'data-maxh' { $n.mh = $v } 'data-min' { $n.mn = $v } default { throw "the cover HTML has a $($a.Groups[1].Value) attribute" } }
        }
        $idx = $nodes.Add($n); $stack.Push(@{ i = $idx; t = $tag })
    }
    if ($pos -ne $Html.Length -or $stack.Count -ne 1) { throw 'the cover HTML does not close' }
    return , $nodes.ToArray()
}
# The cover's CSS rules (".g0 .hd b{...}") as @{ Sel = '.hd b'; Css = '...' }: the selector inside the cover's own scope, which the page applies to those elements.
function ConvertTo-BrRules([string]$Css, [string]$Scope) {
    $out = @()
    foreach ($m in [regex]::Matches($Css, '([^{}]+)\{([^{}]*)\}')) {
        $sel = $m.Groups[1].Value.Trim(); $pre = ".$Scope "
        if (-not $sel.StartsWith($pre)) { throw "a cover rule outside its scope: $sel" }
        $sel = $sel.Substring($pre.Length).Trim(); if ($sel -cnotmatch '^[a-z.][a-z0-9. ]{0,30}$') { throw "a cover rule with an unexpected selector: $sel" }
        $out += [ordered]@{ Sel = $sel; Css = $m.Groups[2].Value }
    }
    return $out
}
function ConvertTo-BrTile($tile, [string]$Scope) { return [ordered]@{ Scope = $Scope; Nodes = (ConvertTo-BrNodes $tile.Html); Rules = @(ConvertTo-BrRules $tile.Css $Scope); Height = [int]$tile.Height } }

# ---------- the template diagrams (COPIED FROM Clip-Brand.ps1:58-73, Get-ThumbXaml, as SVG shapes in a 60 x 80 box) ----------
# A fill or stroke is a colour code, or 'theme:switch-off' / 'theme:faint' (the app's own colours, Theme.ps1's SwitchOff and Faint: the stand-in picture).
function Get-BrThumb([string]$tpl, [string]$acc, [string]$inkc, [string]$pap) {
    $onAcc = Get-ReadableOn $acc $inkc $pap
    $R = { param($x, $y, $w, $h, $fill, $rx = 0, $op = 1) [ordered]@{ e = 'rect'; x = $x; y = $y; w = $w; h = $h; fill = $fill; rx = $rx; op = $op } }
    $bar = { param($x, $y, $wd, $col) & $R $x $y $wd 5 $col 1 }
    $pic = @((& $R 0 0 60 80 'theme:switch-off'), [ordered]@{ e = 'ellipse'; x = 21; y = 17; w = 18; h = 18; fill = 'theme:faint'; op = 1 }, [ordered]@{ e = 'ellipse'; x = 9; y = 46; w = 42; h = 52; fill = 'theme:faint'; op = 0.6 })
    $low = @([ordered]@{ e = 'low'; ink = $inkc })      # 60 x 80, the ink from see-through at 0.3 of the height to 0.94 at 0.8
    $x = switch ($tpl) {
        'marquee'  { $pic + $low + @((& $R 6 49 10 2 $acc), (& $bar 6 55 38 $pap), (& $bar 6 62 44 $pap), (& $bar 6 69 26 $acc)) }
        'masthead' { $pic + $low + @((& $R 0 0 60 8 $acc), (& $R 5 3 14 2 $onAcc), (& $R 49 2 6 4 $onAcc), (& $bar 6 55 38 $pap), (& $bar 6 62 44 $pap), (& $bar 6 69 26 $acc)) }
        'card'     { $pic + @((& $R 4 49 52 25 $pap), (& $R 4 72 52 2 $acc), (& $R 8 46 15 6 $acc), (& $bar 9 56 36 $inkc), (& $bar 9 63 26 $inkc)) }
        'keyline'  { $pic + $low + @([ordered]@{ e = 'frame'; x = 3; y = 3; w = 54; h = 74; stroke = $pap; sw = 1 }, (& $R 22 1 16 5 $acc), (& $bar 12 55 36 $pap), (& $bar 16 62 28 $pap), (& $R 27 71 6 2 $acc)) }
        'wash'     { $tx = if ((Get-ColourLum $acc) -gt 0.45) { $inkc } else { $pap }; $pic + @((& $R 0 0 60 80 $acc 0 0.72), [ordered]@{ e = 'frame'; x = 22; y = 44; w = 16; h = 6; stroke = $tx; sw = 1; rx = 3 }, (& $bar 10 54 40 $tx), (& $bar 14 61 32 $tx), (& $bar 18 68 24 $tx)) }
        'spine'    { $pic + $low + @((& $R 0 0 7 80 $acc), (& $R 2.5 30 2 20 $onAcc), (& $bar 12 55 34 $pap), (& $bar 12 62 40 $pap), (& $bar 12 69 24 $acc)) }
        default    { $pic + @((& $R 9 13 42 9 $pap 2), (& $R 14 23 32 9 $pap 2), (& $R 30 25 13 5 $acc), (& $bar 13 15 34 $inkc), (& $bar 17 25 11 $inkc)) }
    }
    return @($x)
}

# ---------- shown text: 12 words or fewer, the whole sentence as the tooltip (the audit, ruling 8 of the look) ----------
# The first clause of an engine sentence: up to ": ", ". " or ", so ". The full sentence is kept as Full.
function Get-BrShort([string]$Text) {
    $t = ([string]$Text).Trim(); $s = $t
    foreach ($cut in ': ', '. ', ', so ', '; ') { $i = $s.IndexOf($cut); if ($i -gt 0) { $s = $s.Substring(0, $i) } }
    $s = $s.TrimEnd('.')
    return [ordered]@{ Short = $s; Full = $(if ($s -ne $t.TrimEnd('.')) { $t } else { '' }) }
}

# ---------- the look of one brand: what the page shows for it ----------
function Get-BrLook($b, [string]$SampleText, $Samples) {
    $script:StarSwears = $true; try { $sv = (Get-ClipSettings).starSwears; if ($sv -eq $false) { $script:StarSwears = $false } } catch { Add-SilentError $_ }      # as Convert-Clip.ps1:63
    $mine = [bool]@($Samples).Count; $list = $(if ($mine) { @($Samples) } else { @(Get-BrStock) })
    $SampleText = ([string]$SampleText).Trim(); if ($SampleText.Length -gt 110) { $SampleText = $SampleText.Substring(0, 110) }
    $acc = [string]$b.accent; $inkc = [string]$b.ink; $pap = [string]$b.paper; $onAcc = Get-ReadableOn $acc $inkc $pap; $pair = Get-BrandPair $b
    $n = [Math]::Min(9, $list.Count)
    $titles = @(for ($i = 0; $i -lt $n; $i++) { if ($i -eq 0 -and $SampleText) { $SampleText } else { [string]$list[$i].Title } })
    # Count up (Get-CoverNumber, Cover-Design.ps1:181): a headline with its own #n or a number on record keeps it; the others get the numbers Count up would hand
    # out, the oldest tile first, one per headline (the same headline twice is one number, as the record keys it).
    $nums = @{}; $auto = ([string]$b.numbering -eq 'auto' -and [string]$b.template -ne 'classic'); $next = [int]$b.nextNumber; $given = @{}
    for ($i = $n - 1; $i -ge 0; $i--) {
        $t = $titles[$i]; if (-not (Test-CoverHasHeadline $t)) { continue }
        $g = Get-CoverNumber $t $b
        if (-not $g.New) { if ($null -ne $g.Number) { $nums[$i] = [int]$g.Number }; continue }
        if (-not $auto) { continue }
        $key = Get-CoverTitleKey $t; if (-not $given.ContainsKey($key)) { $given[$key] = $next; $next++ }; $nums[$i] = $given[$key]
    }
    $bg = { param($i) if ($mine) { "background:url('/api/brand/frame?i=$i') center/cover" } else { 'background:var(--stage)' } }
    $tiles = @()
    for ($i = 0; $i -lt $n; $i++) {
        $t = $titles[$i]; $num = $(if ($nums.ContainsKey($i)) { $nums[$i] } else { $null })
        $o = [ordered]@{ Index = $i; Title = $t; Song = [string]$list[$i].Song; HasTitle = $(if ($i -eq 0 -and $SampleText) { $true } else { [bool]$list[$i].HasTitle }); Frame = $(if ($mine) { "/api/brand/frame?i=$i" } else { '' }); Cover = $null }
        if ($b.firstFrame -and (Test-CoverHasHeadline $t)) { $o.Cover = ConvertTo-BrTile (Get-CoverTile $t $b "g$i" 132 $true (& $bg $i) $num) "g$i" }
        $tiles += $o
    }
    $phone = $null
    if ($n -gt 0) {
        $t0 = $titles[0]; $num0 = $(if ($nums.ContainsKey(0)) { $nums[0] } else { $null })
        $phone = [ordered]@{ Title = $t0; Frame = $(if ($mine) { '/api/brand/frame?i=0' } else { '' }); Cover = $null }
        if (Test-CoverHasHeadline $t0) { $phone.Cover = ConvertTo-BrTile (Get-CoverTile $t0 $b 'ph' 222 $false (& $bg 0) $num0) 'ph' }
    }
    # who the page belongs to (Hook-Cover.ps1:284-288)
    $name = ([string]$b.name).Trim(); $handle = ([string]$b.handle).Trim().TrimStart('@'); $mono = Get-BrandMonogram $name $handle
    $logo = [string]$b.logo; $logoUrl = Get-BrLogoUrl $logo; $hasLogo = [bool]$logoUrl
    $tplKey = $(if ($script:CoverTemplates.Contains([string]$b.template)) { [string]$b.template } else { 'marquee' })
    $who = [ordered]@{ Name = $(if ($name) { $name } else { 'Your page' }); Handle = $(if ($handle) { '@' + $handle } else { 'add your name and handle under Identity' }); HasHandle = [bool]$handle
        Mono = $mono; Logo = $logoUrl; Bg = $acc; Fg = $onAcc; Stack = [string]$pair.stack; Weight = [int]$pair.weight; MonoPx = $(if ($mono.Length -gt 1) { 22 } else { 27 }) }
    $sheet = [ordered]@{ Accent = $acc; Ink = $inkc; Paper = $pap; Stack = [string]$pair.stack; Weight = [int]$pair.weight; Stretch = [string]$pair.stretch; Caps = [bool]$b.caps; Track = [string]$pair.track
        Sub = [string]$pair.sub; SubCss = [string]$pair.subCss; Says = "$($pair.label) type, $($script:CoverTemplates[$tplKey].label) cover" }
    # the page check (Clip-Brand.ps1:268-280): what needs fixing first; and the palette's own three checks under Colour
    $gridTitles = @($titles)
    $all = @(Test-BrandCohesion $b $gridTitles $b.recent); $fix = @($all | Where-Object { -not $_.Ok })
    $checks = @(@($fix) + @($all | Where-Object { $_.Ok }) | ForEach-Object { $s = Get-BrShort $(if ($_.Ok) { $_.Good } else { $_.Bad }); [ordered]@{ Ok = [bool]$_.Ok; Key = [string]$_.Key; Short = $s.Short; Full = $s.Full } })
    $palette = @(Test-BrandPalette $b | ForEach-Object { $s = Get-BrShort $(if ($_.Ok) { $_.Good } else { $_.Bad }); [ordered]@{ Ok = [bool]$_.Ok; Short = $s.Short; Full = $s.Full } })
    # the mark (Clip-Brand.ps1:290-303)
    $markNote = if ($hasLogo) { 'Your logo. Keep the file where it is: the covers read it from there.' } elseif ($mono) { 'A monogram made from your name, in your accent. Or use a logo: a square picture works best.' } else { 'Type a name and you get a monogram. Or use a logo: a square picture works best.' }
    $markShort = if ($hasLogo) { 'Your logo. Keep the file where it is.' } elseif ($mono) { 'A monogram from your name, in your accent.' } else { 'Type a name to get a monogram.' }
    $mark = [ordered]@{ Mono = $mono; Logo = $logoUrl; HasLogoFile = [bool]$logo; Bg = $(if ($mono) { $acc } else { '' }); Fg = $onAcc; Stack = [string]$pair.stack; Weight = [int]$pair.weight
        Note = $markShort; NoteFull = $markNote }
    $thumbs = [ordered]@{}; foreach ($k in $script:CoverTemplates.Keys) { $thumbs[$k] = @(Get-BrThumb $k $acc $inkc $pap) }
    $kit = [string]$b.kit
    $kitSays = if ($kit -and $script:BrandKits.Contains($kit)) { Get-BrKitSays $kit } else { [ordered]@{ Short = 'Your own mix.'; Full = 'Your own mix. A kit replaces the colours, the lettering and the cover; your name, handle and series stay.' } }
    $form = [ordered]@{}; foreach ($g in $script:BrSegs.Keys) { $form[$g] = Get-BrSegValue $b $g }
    return [ordered]@{
        Brand = (Get-BrEditable $b); Form = $form; Classic = ([string]$b.template -eq 'classic'); KitSays = $kitSays
        Preview = [ordered]@{ Mine = $mine; Who = $who; Tiles = $tiles; Phone = $phone; Sheet = $sheet; FirstFrame = [bool]$b.firstFrame; Count = $n }
        Checks = [ordered]@{ Items = $checks; Fix = $fix.Count; Total = $all.Count; Count = $(if ($fix.Count) { "$($fix.Count) to fix" } else { "All $($all.Count) pass" }) }
        Palette = $palette; Mark = $mark; Thumbs = $thumbs
    }
}
# The value a segmented row shows (Clip-Brand.ps1:250-255, Set-Value): a yes / no for the two switches kept as true / false; the nearest choice for the corners and the tilt.
function Get-BrSegValue($b, [string]$g) {
    $v = $b[$g]
    if ($v -is [bool]) { return $(if ($v) { 'yes' } else { 'no' }) }
    if ($g -eq 'round' -or $g -eq 'tilt') {
        $best = $null; $bd = [double]::MaxValue
        foreach ($o in $script:BrSegs[$g].Opts) { $t = ($o -split '=', 2)[0]; $d = [Math]::Abs([double]$t - [double]$v); if ($d -lt $bd) { $bd = $d; $best = $t } }
        return $best
    }
    return [string]$v
}
# What the line under the kits says for a kit (Clip-Brand.ps1:282-286): its name and words shown, the type and the cover in the tooltip.
function Get-BrKitSays([string]$k) {
    $kit = $script:BrandKits[$k]
    return [ordered]@{ Short = "$($kit.label). $($kit.says)"; Full = "$($kit.label). $($kit.says) $($script:BrandTypePairs[$kit.pair].label) type on the $($script:CoverTemplates[$kit.template].label) cover." }
}

# ---------- what does not change while the page is open ----------
function Get-BrStatic {
    $onPc = @(Get-BrandPairNames)
    $pairs = @($script:BrandTypePairs.Keys | ForEach-Object {
        $p = $script:BrandTypePairs[$_]
        [ordered]@{ Key = $_; Label = [string]$p.label; Head = [string]$p.head; Sub = [string]$p.sub; Says = [string]$p.says; Caps = [bool]$p.caps; OnPc = ($onPc -contains $_); Need = [string]$p.need
            Stack = [string]$p.stack; Weight = [int]$p.weight; Stretch = [string]$p.stretch; Track = [string]$p.track; SubCss = [string]$p.subCss; Tip = "$($p.head) with $($p.sub). $($p.says)" }
    })
    $missing = @($pairs | Where-Object { -not $_.OnPc })
    $kits = @($script:BrandKits.Keys | ForEach-Object {
        $k = $script:BrandKits[$_]; $s = Get-BrKitSays $_
        [ordered]@{ Key = $_; Label = [string]$k.label; Accent = [string]$k.accent; Ink = [string]$k.ink; Paper = [string]$k.paper; Says = $s.Short; SaysFull = $s.Full
            Tip = "$($k.label): $($script:BrandTypePairs[$k.pair].label) type on the $($script:CoverTemplates[$k.template].label) cover. Your name, handle and series stay as they are."
            Thumb = @(Get-BrThumb ([string]$k.template) ([string]$k.accent) ([string]$k.ink) ([string]$k.paper)) }
    })
    $tpls = @($script:CoverTemplates.Keys | ForEach-Object { [ordered]@{ Key = $_; Label = [string]$script:CoverTemplates[$_].label; Says = [string]$script:CoverTemplates[$_].says } })
    $segs = [ordered]@{}; foreach ($g in $script:BrSegs.Keys) { $s = $script:BrSegs[$g]; $segs[$g] = [ordered]@{ Label = $s.Label; Tip = $s.Tip; Opts = @($s.Opts | ForEach-Object { $t, $l = $_ -split '=', 2; [ordered]@{ Value = $t; Text = $l } }) } }
    return [ordered]@{
        Kits = $kits; Templates = $tpls; Pairs = $pairs; Swatches = $script:BrSwatches; Roles = $script:BrRoles; Segs = $segs
        PairNote = $(if ($missing.Count) { [ordered]@{ Short = "Not on this PC: $((@($missing | ForEach-Object { $_.Label })) -join ', ')."; Full = "Not on this PC: $((@($missing | ForEach-Object { "$($_.Label) ($($_.Need))" })) -join ', '). Install the typeface and the pair appears here." } } else { $null })
        FirstTab = $(if (Test-Path -LiteralPath $script:BrandFile) { 'cover' } else { 'kits' })
    }
}
function Get-BrSampleList($Samples) { return @(@($Samples) | ForEach-Object { [ordered]@{ Title = [string]$_.Title; HasTitle = [bool]$_.HasTitle; Song = [string]$_.Song; Name = [string]$_.Name } }) }

Register-ClipRoute -Method GET -Page brand -Path '/api/brand' -Handler {
    param($R)
    $b = Get-Brand; $samples = @(Get-BrSamples)
    $o = Get-BrStatic; $o.Samples = @(Get-BrSampleList $samples); $o.Look = Get-BrLook $b '' $samples
    Out-ClipJson $o
}
Register-ClipRoute -Method GET -Page brand -Path '/api/brand/look' -Handler {
    param($R)
    $in = $null; $raw = [string](Get-ClipQuery $R 'brand')
    if ($raw.Length -gt 8192) { return (Out-ClipError 413 'Too long.') }
    if ($raw) { try { $in = $raw | ConvertFrom-Json } catch { return (Out-ClipError 400 'The brand is not JSON.') } }
    $got = $(if ($raw) { ConvertFrom-BrBody $in } else { @{ Brand = (Get-Brand); Bad = '' } })      # not $r: PowerShell names are not case-sensitive, and $R is the request
    if ($got.Bad) { return (Out-ClipError 400 $got.Bad) }
    $op = Invoke-BrOp $got.Brand ([string](Get-ClipQuery $R 'op')) ([string](Get-ClipQuery $R 'key')) ([string](Get-ClipQuery $R 'value'))
    if ($op.Bad) { return (Out-ClipError 400 $op.Bad) }
    $sample = [string](Get-ClipQuery $R 'sample'); if ($sample.Length -gt 110) { return (Out-ClipError 400 'A headline is at most 110 letters.') }
    Out-ClipJson (Get-BrLook $op.Brand $sample @(Get-BrSamples))
}
Register-ClipRoute -Method GET -Page brand -Path '/api/brand/frame' -Handler {
    param($R)
    $i = -1; if (-not [int]::TryParse([string](Get-ClipQuery $R 'i'), [ref]$i)) { return (Out-ClipError 404 'Not a sample.') }
    $list = @(Get-BrSamples); if ($i -lt 0 -or $i -ge $list.Count) { return (Out-ClipError 404 'Not a sample.') }
    $jpg = Get-BrFrame $list[$i]; if (-not $jpg) { return (Out-ClipError 404 'No frame could be made of this clip.') }
    Out-ClipFile $jpg
}
Register-ClipRoute -Method GET -Page brand -Path '/api/brand/logo' -Handler {
    param($R)
    $f = [string](Get-ClipQuery $R 'f'); $logo = ''
    if ($f) { if ($f -ne [IO.Path]::GetFileName($f)) { return (Out-ClipError 404 'No logo picture.') }; $logo = Join-Path (Get-BrLogoDir) $f; if (-not (Test-BrUploadedLogo $logo)) { return (Out-ClipError 404 'No logo picture.') } }
    else { $logo = [string](Get-Brand).logo }
    if (-not $logo -or -not (Test-Path -LiteralPath $logo -PathType Leaf) -or ($script:BrLogoExt -notcontains [IO.Path]::GetExtension($logo).ToLower())) { return (Out-ClipError 404 'No logo picture.') }
    Out-ClipFile $logo
}
# Choosing a logo: the picture is kept in the logo folder and its full path goes back to the page, which puts it in the brand being edited. brand.json is not touched until Save.
Register-ClipUpload -Page brand -Name logo -Types png, jpg, webp, bmp -Folder 'uploads/logo' -MaxBytes 8MB -Handler {
    param($R, $Stored)
    Out-ClipDone "logo chosen: $($Stored.Name) ($($Stored.Kind), $($Stored.Bytes) bytes), not saved until Save brand" @{ Full = $Stored.Full; Name = $Stored.Name }
}
Register-ClipRoute -Method POST -Page brand -Path '/api/brand/save' -MaxBody 8192 -Handler {
    param($R)
    if (-not $R.Body -or -not $R.Body.PSObject.Properties['brand']) { return (Out-ClipError 400 'No brand was sent.') }
    $got = ConvertFrom-BrBody $R.Body.brand
    if ($got.Bad) { return (Out-ClipError 400 $got.Bad) }
    Use-ClipLock { Save-Brand $got.Brand }
    $b = Get-Brand
    # the line Clip-Brand.ps1:389 writes, and the file it went to
    Out-ClipDone "brand saved ($($b.template) cover, $(if ($b.pair) { $b.pair } else { $b.font }) type, accent $($b.accent)$(if ($b.seriesOn) { ', in a series' })$(if ($b.firstFrame) { ', on frame one' })) ($([IO.Path]::GetFileName($script:BrandFile)))" @{ Brand = (Get-BrEditable $b) }
}
