# The covers' browser, the emoji face, the Brand page's samples and preview, and the Brand model (piece P9 of the Mac build,
# 11-28): Hook-Cover.ps1, Cover-Design.ps1, Brand-Model.ps1. The Mac answers are checked on this PC with Test-ClipIsWindows /
# Test-ClipIsMac answered by stand-ins in a child scope, and Mac browsers as empty files in a scratch Applications folder.
# SAFETY: every file is written in a temp folder (the frames' cache is given, never tools\brandframes; brand.json is a scratch
# file); the browser runs headless with its own temporary profile, so no window opens. Nothing is posted, no AI is asked.
# Runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Brand-Cover-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$bcAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($bcAlone -and $PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) { $env:CLIP_TESTS_NO_REAL_TOOLS = '1' }      # JOIN 3: run alone on a real Mac, the real-tools guard is on (Platform.ps1 Test-ClipNoRealTools), as Tests\Run-Tests.ps1 turns it on there
if ($bcAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "Brand and covers, the engine (PowerShell $($PSVersionTable.PSVersion)):"
function Test-BcSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }

$bcTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-brand-cover-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $bcTmp)
$bcEnv = @{}; foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_BROWSER_EXE', 'CLIP_BRAND_FILE') { $bcEnv[$k] = [Environment]::GetEnvironmentVariable($k) }
try {
    $env:CLIP_BROWSER_EXE = $null; $env:CLIP_BRAND_FILE = Join-Path $bcTmp 'brand.json'
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Caption-Styles.ps1'); . (Join-Path $root 'Hook-Cover.ps1'); . (Join-Path $root 'Brand-Model.ps1')
    $bcBfWas = $script:BrandFile; $script:BrandFile = Join-Path $bcTmp 'brand.json'
    $bcSfWas = $script:SettingsFile; $script:SettingsFile = Join-Path $bcTmp 'settings.json'; [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction"}')
    $bcEmojiWas = $script:EmojiDir; $script:EmojiDir = Join-Path $bcTmp 'emoji'

    # ---------- the files ----------
    Check 'the engine files of this piece are ASCII; none starts a program by Start-Process, names msedge.exe, reads APPDATA / LOCALAPPDATA / WINDIR, or types the Windows emoji face outside Get-CoverEmojiFace; Brand-Model.ps1 has no window code' {
        foreach ($f in 'Hook-Cover.ps1', 'Cover-Design.ps1', 'Brand-Model.ps1', 'Tests\Brand-Cover-Tests.ps1') { $b = [IO.File]::ReadAllBytes((Join-Path $root $f)); foreach ($x in $b) { if ($x -gt 127) { throw "$f has a byte over 127" } } }
        foreach ($f in 'Hook-Cover.ps1', 'Cover-Design.ps1', 'Brand-Model.ps1') {
            $t = [IO.File]::ReadAllText((Join-Path $root $f))
            foreach ($bad in 'Start-Process', 'msedge.exe', '$env:APPDATA', '$env:LOCALAPPDATA', '$env:WINDIR') { if ($t.Contains($bad)) { throw "$f has $bad" } }
            $faces = [regex]::Matches($t, "'Segoe UI Emoji'").Count; $want = $(if ($f -eq 'Hook-Cover.ps1') { 1 } else { 0 }); if ($faces -ne $want) { throw "$f types 'Segoe UI Emoji' $faces times" }
        }
        $m = [IO.File]::ReadAllText((Join-Path $root 'Brand-Model.ps1')); foreach ($bad in 'PresentationFramework', 'System.Windows', 'XamlReader', 'Add-Type', 'Invoke-Expression') { if ($m.Contains($bad)) { throw "Brand-Model.ps1 has $bad" } }
        if (Get-Command Get-CoverStockBackground -ErrorAction SilentlyContinue) { throw 'the stock gradient tiles are still there (ruling 8)' }
    }

    # ---------- the browser that draws the covers ----------
    Check 'on Windows the browser is Edge where it always was: the same answer as the old lookup (Program Files (x86), Program Files, the user''s own), unless the engine''s Get-ClipBrowserExe answers' {
        if (Get-Command Get-ClipBrowserExe -ErrorAction SilentlyContinue) { Test-BcSame (Get-EdgePath) (Get-ClipBrowserExe) 'Get-ClipBrowserExe'; return }
        if (-not (Test-ClipIsWindows)) { Skip 'the Windows browser lookup: this is not Windows'; return }
        $old = $null; foreach ($p in "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe") { if ($p -and (Test-Path $p)) { $old = $p; break } }
        Test-BcSame (Get-EdgePath) $old 'the browser'
    }
    Check 'CLIP_BROWSER_EXE names the browser when it is a file there; a name that is not there is ignored' {
        if (Get-Command Get-ClipBrowserExe -ErrorAction SilentlyContinue) { Skip 'CLIP_BROWSER_EXE: answered by Get-ClipBrowserExe (Platform-Tests)'; return }
        $fake = Join-Path $bcTmp 'my-browser'; [IO.File]::WriteAllText($fake, '')
        try { $env:CLIP_BROWSER_EXE = $fake; Test-BcSame (Get-EdgePath) $fake 'set'; $env:CLIP_BROWSER_EXE = Join-Path $bcTmp 'nothing-here'; if ((Get-EdgePath) -eq (Join-Path $bcTmp 'nothing-here')) { throw 'a missing file was taken' } } finally { $env:CLIP_BROWSER_EXE = $null }
    }
    # A Mac, as far as these files ask: Test-ClipIsWindows is false, Test-ClipIsMac true; Applications folders in the scratch folder.
    $bcMacApps = Join-Path $bcTmp 'Applications'; $bcMacHome = Join-Path $bcTmp 'HomeApplications'
    function New-BcApp([string]$Root, [string]$Rel) { $p = Join-Path $Root $Rel; [void](New-Item -ItemType Directory -Force (Split-Path $p -Parent)); [IO.File]::WriteAllText($p, ''); return $p }
    $bcAsMac = { param([scriptblock]$Do) & { function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }; $script:CoverMacAppRoots = @($bcMacApps, $bcMacHome); try { & $Do } finally { $script:CoverMacAppRoots = $null } } }
    Check 'on a Mac the browser is Microsoft Edge, then Google Chrome, in /Applications then ~/Applications; with neither (Safari only) there is none, and a clip is made with the plain box' {
        if (Get-Command Get-ClipBrowserExe -ErrorAction SilentlyContinue) { Skip 'the Mac browser lookup: answered by Get-ClipBrowserExe (Platform-Tests)'; return }
        & $bcAsMac {
            [void](New-BcApp $bcMacApps 'Safari.app/Contents/MacOS/Safari')
            if ($null -ne (Get-EdgePath)) { throw "Safari only gave $(Get-EdgePath)" }
            $chromeHome = New-BcApp $bcMacHome 'Google Chrome.app/Contents/MacOS/Google Chrome'; Test-BcSame (Get-EdgePath) $chromeHome 'Chrome in ~/Applications'
            $chrome = New-BcApp $bcMacApps 'Google Chrome.app/Contents/MacOS/Google Chrome'; Test-BcSame (Get-EdgePath) $chrome 'Chrome in /Applications first'
            $edgeHome = New-BcApp $bcMacHome 'Microsoft Edge.app/Contents/MacOS/Microsoft Edge'; Test-BcSame (Get-EdgePath) $edgeHome 'Edge before Chrome'
            $edge = New-BcApp $bcMacApps 'Microsoft Edge.app/Contents/MacOS/Microsoft Edge'; Test-BcSame (Get-EdgePath) $edge 'Edge in /Applications'
            [void](New-Item -ItemType Directory -Force (Join-Path $bcTmp 'empty-apps')); $script:CoverMacAppRoots = @(Join-Path $bcTmp 'empty-apps')
            if ($null -ne (Get-EdgePath)) { throw 'a browser out of nothing' }
            if ($null -ne (New-HookCover 'the FINAL chorus' 1080 (Join-Path $bcTmp 'nocover') (Get-BrandDefaults) 1920 -NoRecord)) { throw 'a cover was drawn with no browser' }
            if (Invoke-EdgeShot (Join-Path $bcTmp 'x.html') (Join-Path $bcTmp 'x.png') 10 10) { throw 'Invoke-EdgeShot said it drew' }
        }
    }
    Check 'a file becomes an address the same way on Windows as before (file:///C:/...), and file:///Users/... on a Mac' {
        if (Test-ClipIsWindows) { Test-BcSame (ConvertTo-CoverFileUrl 'C:\Users\a b\x.html') 'file:///C:/Users/a b/x.html' 'Windows' }
        & $bcAsMac { Test-BcSame (ConvertTo-CoverFileUrl '/Users/a b/x.html') 'file:///Users/a b/x.html' 'Mac' }
    }

    # ---------- the emoji face ----------
    Check 'emoji are drawn in Segoe UI Emoji on Windows (the cover CSS exactly as before) and in Apple Color Emoji on a Mac, sticker and plain' {
        $fire = [char]::ConvertFromUtf32(0x1F525)
        foreach ($emo in 'sticker', 'plain') {
            $b = Get-BrandDefaults; $b.emoji = $emo
            if (Test-ClipIsWindows) { $w = Get-HookCoverCss $b 82 '.c0'; if ($w -notmatch [regex]::Escape(".c0 .e{display:inline-block;font-family:'Segoe UI Emoji';font-weight:400;")) { throw "Windows $emo : $w" } }
            & $bcAsMac {
                $m = Get-HookCoverCss $b 82 '.c0'; if ($m -notmatch [regex]::Escape(".c0 .e{display:inline-block;font-family:'Apple Color Emoji';font-weight:400;") -or $m -match 'Segoe UI Emoji') { throw "Mac $emo : $m" }
                $l = Get-CoverLayer "this beat is CRAZY $fire" $b 1080 1920; if ($l.Css -notmatch "Apple Color Emoji" -or $l.Css -match 'Segoe UI Emoji') { throw "Mac template $emo" }
            }
        }
        & { function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $false }; Test-BcSame (Get-CoverEmojiFace) "'Noto Color Emoji'" 'elsewhere' }
    }

    # ---------- drawing a cover through the browser, for real (headless, its own profile, no window) ----------
    $bcEdge = Get-EdgePath
    if (-not $bcEdge) { Skip 'drawing a cover: no browser on this machine' }
    else {
        Check "a template cover and a Classic cover are drawn through the browser started without Start-Process ($([IO.Path]::GetFileName($bcEdge))): the right size, see-through where nothing is drawn, the record left alone" {
            $out = Join-Path $bcTmp 'covers'; $fire = [char]::ConvertFromUtf32(0x1F525)
            $r = New-HookCover "this beat switch is CRAZY $fire" 1080 $out (Set-BrandKit (Get-BrandDefaults) 'courtside') 1920 -NoRecord
            if (-not $r) { throw 'no template cover' }; Test-BcSame "$($r.Width)x$($r.Height)" '1080x1920' 'the template cover'
            $px = Read-ClipPixels $r.Path; if (-not $px.AlphaBounds(2, 6)) { throw 'nothing was drawn' }
            $b = Get-BrandDefaults; $b.template = 'classic'; $b = Sync-BrandLegacy $b
            $c = New-HookCover "the FINAL *chorus* got him $fire" 1080 $out $b 1920 -NoRecord; if (-not $c -or $c.Width -lt 200 -or $c.Height -lt 80 -or $c.Width -ge 1080) { throw "the Classic cover: $($c.Width)x$($c.Height)" }
            if (Test-Path -LiteralPath $script:BrandFile) { throw 'a -NoRecord cover wrote the brand file' }
        }
        Check 'the emoji pictures for the window are drawn through the same browser into the emoji folder (a scratch folder here)' {
            Initialize-EmojiImages ("a " + [char]::ConvertFromUtf32(0x1F525) + ' ' + [char]::ConvertFromUtf32(0x1F62D))
            Test-BcSame @(Get-ChildItem -LiteralPath $script:EmojiDir -Filter *.png).Count 2 'emoji pictures'
        }
        $bcChrome = $null
        if (Test-ClipIsWindows) { $bcChrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1 }
        if (Get-Command Get-ClipBrowserExe -ErrorAction SilentlyContinue) { $bcChrome = $null }
        if (-not $bcChrome) { Skip 'a cover drawn by Google Chrome (CLIP_BROWSER_EXE): Chrome is not on this PC, or the engine''s own lookup answers' }
        else {
            Check 'with CLIP_BROWSER_EXE pointed at Google Chrome the same cover is drawn by Chrome (its headless flags are Edge''s), the same size' {
                try {
                    $env:CLIP_BROWSER_EXE = $bcChrome; Test-BcSame (Get-EdgePath) $bcChrome 'the browser'
                    $r = New-HookCover 'this beat switch is CRAZY' 1080 (Join-Path $bcTmp 'chrome') (Set-BrandKit (Get-BrandDefaults) 'courtside') 1920 -NoRecord
                    if (-not $r) { throw 'Chrome drew nothing' }; Test-BcSame "$($r.Width)x$($r.Height)" '1080x1920' 'size'
                    if (-not (Read-ClipPixels $r.Path).AlphaBounds(2, 6)) { throw 'nothing was drawn' }
                } finally { $env:CLIP_BROWSER_EXE = $null }
            }
        }
    }

    # ---------- the Brand page's samples: his own clips (ruling 8) ----------
    $bcRecs = Join-Path $bcTmp 'recs'; $bcHl = Join-Path (Join-Path $bcRecs 'Highlights') '2026-11-01 20-00-00'; [void](New-Item -ItemType Directory -Force $bcHl)
    $ff = Get-ClipFfmpeg
    $bcClips = @('2026-11-01 20-00-00 highlight 01 at 0-00-10', '2026-11-01 20-00-00 highlight 02 at 0-01-10', '2026-11-01 20-00-00 highlight 03 at 0-02-10')
    foreach ($c in $bcClips[0..1]) { $mp4 = Join-Path $bcHl "$c.mp4"; if ($ff) { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=size=640x360:rate=10:duration=3', '-pix_fmt', 'yuv420p', $mp4) 'BelowNormal') } else { [IO.File]::WriteAllText($mp4, 'x') } }
    $bcMeta = @([ordered]@{ clip = $bcClips[0]; title = 'he was NOT ready'; payoff = 2 }, [ordered]@{ clip = $bcClips[1]; title = ''; song = @{ title = 'Asleep Talking' } }, [ordered]@{ clip = $bcClips[2]; title = 'the file is gone' })
    [IO.File]::WriteAllText((Join-Path $bcHl 'clips.json'), (ConvertTo-Json -InputObject $bcMeta -Depth 5), (New-Object Text.UTF8Encoding($false)))
    $env:CLIPSTUDIO_RECORDINGS = $bcRecs
    Check 'the samples are his clips with a file, with or without a headline (the song stands in), none skipped for having no headline, none padded with stock' {
        $s = @(Find-BrandSamples 9); Test-BcSame $s.Count 2 'how many'
        Test-BcSame $s[0].Title 'he was NOT ready' 'titled'; Test-BcSame $s[0].HasTitle $true 'has a headline'; Test-BcSame $s[0].Payoff 2 'payoff'
        Test-BcSame $s[1].Title 'Asleep Talking' 'the song'; Test-BcSame $s[1].HasTitle $false 'no headline'; Test-BcSame $s[1].Song 'Asleep Talking' 'song'
        Test-BcSame @(Find-BrandSamples 1).Count 1 'the count'
        $g = & { function Get-BrandFrameDir { Join-Path $bcTmp 'frames' }; @(Get-BrandSamples 9) }; Test-BcSame $g.Count 2 'Get-BrandSamples is not padded'; Test-BcSame $g[1].Title 'Asleep Talking' 'Get-BrandSamples title'
    }
    if (-not $ff) { Skip 'a sample''s frame: no ffmpeg on this PC' }
    else {
        Check 'a sample''s frame is a 540 x 960 JPEG cut once into the cache it is given (never tools\brandframes in a test), and the same file is given the second time' {
            $s = @(Find-BrandSamples 9)[0]; $cache = Join-Path $bcTmp 'frames'
            $j = Get-BrandSampleFrame $s $cache; if (-not $j -or -not $j.StartsWith($cache)) { throw "the frame: $j" }
            $b = [IO.File]::ReadAllBytes($j); if ($b[0] -ne 0xFF -or $b[1] -ne 0xD8) { throw 'not a JPEG' }
            Test-BcSame ((Get-ClipImageSize $j) -join 'x') '540x960' 'size'
            $t0 = (Get-Item -LiteralPath $j).LastWriteTimeUtc; Start-Sleep -Milliseconds 50; Test-BcSame (Get-BrandSampleFrame $s $cache) $j 'cached'; Test-BcSame (Get-Item -LiteralPath $j).LastWriteTimeUtc $t0 'not cut again'
            if ($null -ne (Get-BrandSampleFrame @{ Clip = (Join-Path $bcTmp 'none.mp4') } $cache)) { throw 'a frame of no file' }
        }
    }
    Check 'with no clips at all there are no samples, and the Brand picture shows the stock headlines for what he makes on plain tiles' {
        $none = Join-Path $bcTmp 'no-recs'; [void](New-Item -ItemType Directory -Force (Join-Path $none 'Highlights')); $env:CLIPSTUDIO_RECORDINGS = $none
        try {
            Test-BcSame @(Find-BrandSamples 9).Count 0 'samples'
            $r = & { function Get-EdgePath { $null }; New-BrandPreview (Get-BrandDefaults) (Join-Path $bcTmp 'pv-none.png') @() '' -NoWait }; $h = [IO.File]::ReadAllText($r.Html)
            Test-BcSame ([regex]::Matches($h, 'class="cv g\d').Count) 9 'covers'; if (-not $h.Contains('the FINAL CHORUS got him') -and -not $h.Contains('FINAL CHORUS')) { throw 'not the reaction stock' }
            if ($h -match 'hsl\(|gradient\(circle') { throw 'a stock gradient tile' }
        } finally { $env:CLIPSTUDIO_RECORDINGS = $bcRecs }
    }

    # ---------- the Brand picture (New-BrandPreview, the window's Brand page): ruling 8 ----------
    Check 'the Brand picture: one cover per clip, the other places empty, no view count, no middle dot, the page''s own words not in Inter, his frames from their files' {
        $fr = Join-Path $bcTmp 'f0.jpg'; [IO.File]::WriteAllBytes($fr, [byte[]](0xFF, 0xD8, 0xFF, 0xD9))
        $s = @(@{ Title = 'he was NOT ready'; Frame = $fr }, @{ Title = 'Asleep Talking'; Frame = $null }, @{ Title = 'the outro broke him'; Frame = $null })
        $r = & { function Get-EdgePath { $null }; New-BrandPreview (Get-BrandDefaults) (Join-Path $bcTmp 'pv.png') $s '' -NoWait }; $h = [IO.File]::ReadAllText($r.Html)
        Test-BcSame ([regex]::Matches($h, 'class="cv g\d').Count) 3 'covers'; Test-BcSame ([regex]::Matches($h, '<div class="tile"></div>').Count) 6 'empty places'
        if ($h -match '&#9655;|\d+\.\dK<|<em>') { throw 'a view count' }; if ($h -match '&#183;') { throw 'a middle dot' }
        if ($h -notmatch 'type, Marquee cover</div>') { throw 'the sheet line' }
        if ($h -notmatch "html,body\{[^}]*font-family:'Barlow Condensed'" -or $h -match "html,body\{[^}]*font-family:'Inter'") { throw 'the page words are in Inter' }
        if ($h -notmatch [regex]::Escape("url('$(ConvertTo-CoverFileUrl $fr)')")) { throw 'his frame is not drawn' }
    }
    Check 'the Brand picture: a clip with no headline (empty, or only a series label and a number) is its bare frame in the grid and on the phone: no cover, so no lone accent rule; a clip with a headline keeps exactly Get-CoverTile''s cover' {
        $fr = Join-Path $bcTmp 'f1.jpg'; [IO.File]::WriteAllBytes($fr, [byte[]](0xFF, 0xD8, 0xFF, 0xD9))
        foreach ($tpl in 'marquee', 'masthead', 'card', 'keyline', 'wash', 'spine') {
            $b = Get-BrandDefaults; $b.template = $tpl; $b.firstFrame = $true
            $s = @(@{ Title = ''; Frame = $fr }, @{ Title = 'he was NOT ready'; Frame = $null }, @{ Title = '[Reacts] #12'; Frame = $null }, @{ Title = '   '; Frame = $null })
            $r = & { function Get-EdgePath { $null }; New-BrandPreview $b (Join-Path $bcTmp "pv-nohead-$tpl.png") $s '' -NoWait }; $h = [IO.File]::ReadAllText($r.Html)
            $covers = @([regex]::Matches($h, 'class="cv (g\d|ph)') | ForEach-Object { $_.Groups[1].Value }) -join ','
            Test-BcSame $covers 'g1' "$tpl : the covers drawn"
            $want = Get-CoverTile 'he was NOT ready' $b 'g1' 132 $true 'background:#24242a' $null
            if (-not $h.Contains($want.Html)) { throw "$tpl : the headline's tile is not Get-CoverTile's" }
            if (-not $h.Contains("<div class=`"tile`"><div style=`"width:132px;height:176px;background:url('$(ConvertTo-CoverFileUrl $fr)') center/cover`"></div></div>")) { throw "$tpl : the first tile is not its bare frame" }
            if (-not $h.Contains("<div class=`"phone`"><div style=`"position:relative;width:222px;height:395px;overflow:hidden;background:url('$(ConvertTo-CoverFileUrl $fr)') center/cover`"></div><div class=`"ui`">")) { throw "$tpl : the phone is not its bare frame" }
        }
    }
    Check 'Count up on the Brand picture gives the numbers the engine would: a headline on record keeps its number, the others the next ones, oldest tile first, one per headline' {
        $b = Get-BrandDefaults; $b.numbering = 'auto'; $b.nextNumber = 5; $b.numbers = @{ 'asleep talking' = 2 }
        $n = Get-BrandPreviewNumbers $b @('the outro broke him', 'Asleep Talking', 'he was NOT ready', 'the outro broke him')
        Test-BcSame $n[3] 5 'oldest'; Test-BcSame $n[2] 6 'next'; Test-BcSame $n[1] 2 'on record'; Test-BcSame $n[0] 5 'the same headline, the same number'
        $b.numbering = 'off'; Test-BcSame @((Get-BrandPreviewNumbers $b @('a b', 'c d')).Keys).Count 0 'off'
    }

    # ---------- the checks' lines, at the source ----------
    Check 'every check of the palette and the page carries its shown line (12 words or fewer, the start of the sentence) and the whole sentence when it was cut' {
        $b = Get-BrandDefaults; $b.ink = '#555555'; $b.paper = '#999999'; $b.accent = '#777777'; $b.firstFrame = $false; $b.seriesOn = $true; $b.series = ''
        $all = @(Test-BrandPalette $b) + @(Test-BrandCohesion $b @(('far too long a headline ' * 8), 'x') @(@{ title = 'a'; look = 'other' })) + @(Test-BrandPalette (Get-BrandDefaults)) + @(Test-BrandCohesion (Get-BrandDefaults) @('short') @())
        foreach ($c in $all) {
            $s = $(if ($c.Ok) { $c.Good } else { $c.Bad }); if (-not $c.Contains('Short')) { throw "no shown line for: $s" }
            if (@(([string]$c.Short) -split '\s+').Count -gt 12) { throw "$(@(([string]$c.Short) -split '\s+').Count) words: $($c.Short)" }
            if (-not $s.StartsWith([string]$c.Short)) { throw "'$($c.Short)' is not the start of '$s'" }
            if ($c.Full -and $c.Full -cne $s.Trim()) { throw "the tooltip '$($c.Full)'" }; if (-not $c.Full -and $c.Short -cne $s.Trim().TrimEnd('.')) { throw "cut with no tooltip: $s" }
        }
        if (@($all | Where-Object { $_.Full }).Count -lt 3) { throw 'no long sentence was cut' }
    }

    # ---------- the Brand model (Brand-Model.ps1) ----------
    Check 'the Brand model: the swatches, the three colours and the thirteen rows; one change made the screen''s way (a kit, a typed colour, a row, the outline letters, a handle with @); a logo is set only through the caller''s own test' {
        Test-BcSame (@($script:BrandSwatches.Keys) -join ',') 'accent,ink,paper' 'swatches'; Test-BcSame $script:BrandSwatches.accent.Count 8 'accents'
        Test-BcSame (@($script:BrandRoles | ForEach-Object { $_.Key }) -join ',') 'accent,ink,paper' 'roles'; Test-BcSame $script:BrandSegs.Count 13 'rows'
        $r = Invoke-BrandChange (Get-BrandDefaults) 'kit' 'courtside'; Test-BcSame $r.Bad '' 'kit'; Test-BcSame $r.Brand.template (Set-BrandKit (Get-BrandDefaults) 'courtside').template 'kit template'
        $r = Invoke-BrandChange (Get-BrandDefaults) 'colour' 'accent' 'e8336d'; Test-BcSame $r.Brand.accent '#E8336D' 'colour'
        $r = Invoke-BrandChange (Set-BrandKit (Get-BrandDefaults) 'nightshift') 'seg' 'round' '26'; Test-BcSame $r.Brand.round 26 'round'; Test-BcSame $r.Brand.kit '' 'the kit let go'
        $r = Invoke-BrandChange (Get-BrandDefaults) 'seg' 'shape' 'outline'; Test-BcSame $r.Brand.highlightText $r.Brand.highlight 'outline letters'
        $r = Invoke-BrandChange (Get-BrandDefaults) 'text' 'handle' '@darriel'; Test-BcSame $r.Brand.handle 'darriel' 'handle'
        foreach ($bad in @(@('nope', '', ''), @('seg', 'shape', 'triangle'), @('colour', 'accent', 'red'), @('next', '', '0'), @('switch', 'shadow', 'yes'), @('logo-set', '', (Join-Path $bcTmp 'x.png')))) { if (-not (Invoke-BrandChange (Get-BrandDefaults) $bad[0] $bad[1] $bad[2]).Bad) { throw "$($bad -join ' ') was made" } }
        $r = Invoke-BrandChange (Get-BrandDefaults) 'logo-set' '' 'C:\x.png' { param($p) $p -eq 'C:\x.png' }; Test-BcSame $r.Brand.logo 'C:\x.png' 'logo through the test'
        Test-BcSame (Get-BrandSegValue @{ round = 30 } 'round') '26' 'nearest corner'; Test-BcSame (Get-BrandSegValue @{ caps = $true } 'caps') 'yes' 'a switch'
        foreach ($t in @($script:CoverTemplates.Keys)) { if (@(Get-BrandThumbShapes $t '#FFD400' '#0B0B0F' '#FFFFFF').Count -lt 5) { throw "no diagram for $t" } }
        Test-BcSame (Get-BrandMarkNote $false 'DL').Short 'A monogram from your name, in your accent.' 'mark note'
    }
    Check 'a type pair this machine cannot draw is refused in the machine''s own word: "this PC" on Windows as before, "this Mac" through the per-test Mac seam (Brand-Model.ps1, JOIN 2)' {
        $own = $(if (Test-ClipIsMac) { 'Mac' } else { 'PC' })
        Test-BcSame (Invoke-BrandChange (Get-BrandDefaults) 'pair' 'no-such-pair').Bad "Not a type pair this $own can draw." 'this machine'
        $had = @($env:CLIP_PLATFORM, $env:CLIP_PLATFORM_TEST)
        try { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; if (-not (Test-ClipIsMac)) { throw 'the Mac seam is not active' }; $m = (Invoke-BrandChange (Get-BrandDefaults) 'pair' 'no-such-pair').Bad }
        finally { $env:CLIP_PLATFORM = $had[0]; $env:CLIP_PLATFORM_TEST = $had[1] }
        Test-BcSame $m 'Not a type pair this Mac can draw.' 'a Mac'
    }
    Check 'the window''s Brand page takes its swatches and colour names from the Brand model, in the same shape it used' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1'))
        foreach ($need in 'Brand-Model.ps1', '$swatches = $script:BrandSwatches', '$roles = @($script:BrandRoles') { if (-not $t.Contains($need)) { throw "Clip-Brand.ps1 lacks $need" } }
        $roles = @($script:BrandRoles | ForEach-Object { , @($_.Key, $_.Label, $_.Tip) }); Test-BcSame $roles.Count 3 'roles'; Test-BcSame $roles[1][0] 'ink' 'a role is (key, label, tip)'; Test-BcSame $roles[2][1] 'Paper' 'label'
    }
} finally {
    if ($bcBfWas) { $script:BrandFile = $bcBfWas }; if ($bcSfWas) { $script:SettingsFile = $bcSfWas }; if ($bcEmojiWas) { $script:EmojiDir = $bcEmojiWas }
    foreach ($k in $bcEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $bcEnv[$k]) }
    try { Remove-Item -LiteralPath $bcTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}

if ($bcAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
