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

. (Join-Path $script:CoreRoot 'Hook-Cover.ps1')       # Get-Brand, Save-Brand, Find-BrandSamples, Get-BrandSampleFrame; it loads Cover-Design.ps1 (the kits, templates, pairs, Get-CoverTile)
. (Join-Path $script:CoreRoot 'Caption-Styles.ps1')   # ConvertTo-StarredSwears: the clip maker (Convert-Clip.ps1) stars a swear in a headline, so the preview does too
. (Join-Path $script:CoreRoot 'Brand-Model.ps1')      # the screen's swatches, roles and rows, one change made the screen's way, the template diagrams (also Clip-Brand.ps1's)
# The brand's fields the page edits and sends back, and what each may hold (Get-Brand's own rules, Hook-Cover.ps1:46-67). numbers, recent and version are the
# file's own record (Save-Brand keeps them from the file) and are never taken from the browser; nor is ledgerMine, which would let a save overwrite that record.
$script:BrHex = @('accent', 'ink', 'paper', 'block', 'text', 'highlight', 'highlightText')
$script:BrSets = @{ shape = @('blocks', 'card', 'outline'); size = @('M', 'L', 'XL'); position = @('top', 'upper', 'middle'); camPlace = @('band', 'left', 'centre', 'right'); camSize = @('S', 'M', 'L')
    captionSize = @('S', 'M', 'L'); treat = @('auto', 'none', 'scrim', 'tint'); numbering = @('off', 'auto'); emoji = @('sticker', 'plain') }
$script:BrBools = @('caps', 'firstFrame', 'markOn', 'sign', 'seriesOn', 'shadow', 'nextNumberSet')
$script:BrTexts = $script:BrandTexts      # name 40, handle 30, series 24 (Brand-Model.ps1)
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

# ---------- one change, the engine's way (Invoke-BrandChange, Brand-Model.ps1); a logo may be set only to a picture chosen here ----------
# Returns @{ Brand; Bad }.
function Invoke-BrOp($b, [string]$Op, [string]$Key, [string]$Value) { return (Invoke-BrandChange $b $Op $Key $Value { param($p) Test-BrUploadedLogo $p }) }

# ---------- the samples: his own clips (Find-BrandSamples, Hook-Cover.ps1: the audit's ruling 8) ----------
# Kept 10 s in $ClipShared so a keystroke does not search the Highlights folder again. The frame is cut when it is asked for
# (GET /api/brand/frame), into the preview cache in the temp folder, not into tools\.
function Get-BrSamples {
    $hit = $ClipShared['BrandSamples']
    if ($hit -and $hit.Root -eq (Get-HighlightsRoot) -and ([DateTime]::UtcNow - $hit.At).TotalSeconds -lt 10) { return @($hit.List) }
    $list = @(Find-BrandSamples 9)
    $ClipShared['BrandSamples'] = @{ At = [DateTime]::UtcNow; Root = (Get-HighlightsRoot); List = $list }
    return $list
}
# No clips at all: the engine's stock headlines for what he makes (Get-BrandStockTitles), on plain tiles, with no counts.
function Get-BrStock { return @(Get-BrandStockTitles | ForEach-Object { [ordered]@{ Title = $_; HasTitle = $true; Song = ''; Clip = $null; Name = ''; Payoff = $null } }) }
function Get-BrFrame($s) { return (Get-BrandSampleFrame $s (Get-PreviewCacheDir)) }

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

# ---------- the template diagrams: Get-BrandThumbShapes (Brand-Model.ps1), SVG shapes in a 60 x 80 box ----------
function Get-BrThumb([string]$tpl, [string]$acc, [string]$inkc, [string]$pap) { return @(Get-BrandThumbShapes $tpl $acc $inkc $pap) }
# Shown text is 12 words or fewer with the whole sentence as the tooltip: the engine's checks carry both (Short, Full: Cover-Design.ps1 Add-BrandCheckLine).

# ---------- the look of one brand: what the page shows for it ----------
function Get-BrLook($b, [string]$SampleText, $Samples) {
    $script:StarSwears = $true; try { $sv = (Get-ClipSettings).starSwears; if ($sv -eq $false) { $script:StarSwears = $false } } catch { Add-SilentError $_ }      # as Convert-Clip.ps1:63
    $mine = [bool]@($Samples).Count; $list = $(if ($mine) { @($Samples) } else { @(Get-BrStock) })
    $SampleText = ([string]$SampleText).Trim(); if ($SampleText.Length -gt 110) { $SampleText = $SampleText.Substring(0, 110) }
    $acc = [string]$b.accent; $inkc = [string]$b.ink; $pap = [string]$b.paper; $onAcc = Get-ReadableOn $acc $inkc $pap; $pair = Get-BrandPair $b
    $n = [Math]::Min(9, $list.Count)
    $titles = @(for ($i = 0; $i -lt $n; $i++) { if ($i -eq 0 -and $SampleText) { $SampleText } else { [string]$list[$i].Title } })
    # Count up: the numbers the engine puts on the grid's covers (Get-BrandPreviewNumbers, Hook-Cover.ps1), the oldest tile first.
    $nums = Get-BrandPreviewNumbers $b $titles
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
    $checks = @(@($fix) + @($all | Where-Object { $_.Ok }) | ForEach-Object { [ordered]@{ Ok = [bool]$_.Ok; Key = [string]$_.Key; Short = [string]$_.Short; Full = [string]$_.Full } })
    $palette = @(Test-BrandPalette $b | ForEach-Object { [ordered]@{ Ok = [bool]$_.Ok; Short = [string]$_.Short; Full = [string]$_.Full } })
    # the mark (Get-BrandMarkNote, Brand-Model.ps1)
    $mn = Get-BrandMarkNote $hasLogo $mono
    $mark = [ordered]@{ Mono = $mono; Logo = $logoUrl; HasLogoFile = [bool]$logo; Bg = $(if ($mono) { $acc } else { '' }); Fg = $onAcc; Stack = [string]$pair.stack; Weight = [int]$pair.weight
        Note = $mn.Short; NoteFull = $mn.Full }
    $thumbs = [ordered]@{}; foreach ($k in $script:CoverTemplates.Keys) { $thumbs[$k] = @(Get-BrThumb $k $acc $inkc $pap) }
    $kit = [string]$b.kit
    $kitSays = if ($kit -and $script:BrandKits.Contains($kit)) { Get-BrandKitSays $kit } else { [ordered]@{ Short = 'Your own mix.'; Full = 'Your own mix. A kit replaces the colours, the lettering and the cover; your name, handle and series stay.' } }
    $form = [ordered]@{}; foreach ($g in $script:BrandSegs.Keys) { $form[$g] = Get-BrandSegValue $b $g }
    return [ordered]@{
        Brand = (Get-BrEditable $b); Form = $form; Classic = ([string]$b.template -eq 'classic'); KitSays = $kitSays
        Preview = [ordered]@{ Mine = $mine; Who = $who; Tiles = $tiles; Phone = $phone; Sheet = $sheet; FirstFrame = [bool]$b.firstFrame; Count = $n }
        Checks = [ordered]@{ Items = $checks; Fix = $fix.Count; Total = $all.Count; Count = $(if ($fix.Count) { "$($fix.Count) to fix" } else { "All $($all.Count) pass" }) }
        Palette = $palette; Mark = $mark; Thumbs = $thumbs
    }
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
        $k = $script:BrandKits[$_]; $s = Get-BrandKitSays $_
        [ordered]@{ Key = $_; Label = [string]$k.label; Accent = [string]$k.accent; Ink = [string]$k.ink; Paper = [string]$k.paper; Says = $s.Short; SaysFull = $s.Full
            Tip = "$($k.label): $($script:BrandTypePairs[$k.pair].label) type on the $($script:CoverTemplates[$k.template].label) cover. Your name, handle and series stay as they are."
            Thumb = @(Get-BrThumb ([string]$k.template) ([string]$k.accent) ([string]$k.ink) ([string]$k.paper)) }
    })
    $tpls = @($script:CoverTemplates.Keys | ForEach-Object { [ordered]@{ Key = $_; Label = [string]$script:CoverTemplates[$_].label; Says = [string]$script:CoverTemplates[$_].says } })
    $segs = [ordered]@{}; foreach ($g in $script:BrandSegs.Keys) { $s = $script:BrandSegs[$g]; $segs[$g] = [ordered]@{ Label = $s.Label; Tip = $s.Tip; Opts = @($s.Opts | ForEach-Object { $t, $l = $_ -split '=', 2; [ordered]@{ Value = $t; Text = $l } }) } }
    return [ordered]@{
        Kits = $kits; Templates = $tpls; Pairs = $pairs; Swatches = $script:BrandSwatches; Roles = $script:BrandRoles; Segs = $segs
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
    $jpg = Get-BrFrame $list[$i]; if (-not $jpg) { return (Out-ClipStillMissing 'No frame could be made of this clip.') }      # M22: no ffmpeg, a dark tile (Serve-Core.ps1)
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
