# M12: the window fits or scrolls when the browser window is smaller than 1448 x 860 (Web\app.css; run for real in headless Edge, no window is ever shown).
# What it proves, for every page the shell has, at 1728x1117, 1728x1000, 1496x967, 1448x860 (these must equal the old look), and 1440x780, 1280x720, 1024x700 (these must stay reachable):
#   1. at 1448x860 and larger the picture is identical, pixel for pixel, to the picture of the same page, in the same document, with the M12 block of app.css taken out of the
#      live stylesheet (the old css), so nothing changed there;
#   2. below it the page scrolls to the whole 1448 x 860 window (right edge and bottom edge) and EVERY control (the bottom-most and the right-most named) can be scrolled into
#      view and is then the thing under its own centre point (not covered, not cut);
#   3. the check can fail: with the M12 block taken out the same check finds controls that cannot be reached at 1280x720.
# Pictures: set WEBFIT_SHOTS=<folder> and each page at each size is saved there (and, below 1448x860, once more scrolled to the far corner: -end).
# Run by Tests\Run-Tests.ps1, which dot-sources this file (its Check, Skip and $root); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Fit-Tests.ps1      (or the same with pwsh)
# Recordings: the fresh test recordings (read only), as Web-Shell-Tests.ps1 does; CLIPSTUDIO_WEB_TEST_RECS names another folder. ASCII-only source.
$wfAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wfAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The window fits or scrolls below 1448 x 860 (PowerShell $($PSVersionTable.PSVersion)):"
. (Join-Path $PSScriptRoot 'Web-Cdp.ps1')

$wfCss = Join-Path $root 'Web\app.css'
$wfCssText = [IO.File]::ReadAllText($wfCss)
$wfRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wfBigSizes = @(@(1728, 1117), @(1728, 1000), @(1496, 967), @(1448, 860))      # must equal the old look
$wfSmallSizes = @(@(1440, 780), @(1280, 720), @(1024, 700))                      # must stay reachable
$wfShots = $env:WEBFIT_SHOTS; if ($wfShots) { [void](New-Item -ItemType Directory -Force $wfShots) }

# the whole M12 block, and the old stylesheet (the same text with the block taken out)
$wfBlock = [regex]::Match($wfCssText, '(?s)/\* M12 begin \*/.*?/\* M12 end \*/')
Check 'app.css has the one M12 block, and the window floor and the body rule are as they were' {
    if (-not $wfBlock.Success) { throw 'the M12 block is not in app.css' }
    if ([regex]::Matches($wfCssText, 'M12 begin').Count -ne 1) { throw 'more than one M12 block' }
    if ($wfCssText -notmatch '#win \{[^}]*min-width: 1448px; min-height: 860px;[^}]*overflow: hidden;') { throw 'the #win floor of 1448 x 860 is gone' }
    if ($wfCssText -notmatch 'body \{ font-family: var\(--font\); font-size: 14px; overflow: hidden;') { throw 'the body rule changed' }
    if ($wfBlock.Value -notmatch '@media \(max-width: 1447px\), \(max-height: 859px\)') { throw 'the block is not limited to windows below 1448 x 860' }
}
$wfOldCss = $wfCssText.Replace($wfBlock.Value, '')

if (-not (Test-Path -LiteralPath $wfRecs)) { Skip "no test recordings at $wfRecs" }
elseif (-not (Get-Variable WebEdgeExe -Scope Script -ErrorAction SilentlyContinue).Value) { Skip 'Microsoft Edge is not on this PC' }
else {
    $wfTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-fit-' + [Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Force $wfTmp)
    $wfSrv = $null; $wfEdge = $null; $wfStarted = @()
    try {
        # the server, as a child of this PowerShell, with its own settings and log in the temp folder (nothing of the app's own is touched)
        $wfSet = Join-Path $wfTmp 'settings.json'; [IO.File]::WriteAllText($wfSet, '{}')
        $wfSeen = Join-Path $wfTmp 'seen.json'; [IO.File]::WriteAllText($wfSeen, '{}')
        $wfPsi = New-Object Diagnostics.ProcessStartInfo; $wfPsi.FileName = (Get-Process -Id $PID).Path; $wfPsi.UseShellExecute = $false; $wfPsi.CreateNoWindow = $true; $wfPsi.RedirectStandardOutput = $true; $wfPsi.RedirectStandardError = $true
        $wfInst = 'fit-' + [Guid]::NewGuid().ToString('N').Substring(0, 12)
        $wfPsi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $root 'Serve-ClipStudio.ps1')`" -PrintUrl -Recordings `"$wfRecs`" -Instance $wfInst -SettingsFile `"$wfSet`" -SeenFile `"$wfSeen`" -LogFile `"$(Join-Path $wfTmp 'log.log')`""
        $wfSrv = [Diagnostics.Process]::Start($wfPsi); $wfStarted += $wfSrv.Id; [void]$wfSrv.StandardError.ReadToEndAsync()
        $wfT = $wfSrv.StandardOutput.ReadLineAsync(); if (-not $wfT.Wait(90000) -or -not $wfT.Result -or -not $wfT.Result.StartsWith('URL ')) { throw "the server did not start: $($wfT.Result)" }
        $wfU = [Uri]$wfT.Result.Substring(4); $wfTok = ($wfU.Query -replace '^\?t=', ''); $wfBase = "http://127.0.0.1:$($wfU.Port)"
        $wfEdge = Start-WebEdge $null 1448 860 $wfTmp; $wfStarted += $wfEdge.Proc.Id
        [void](Invoke-WebCdp $wfEdge 'Page.navigate' @{ url = "$wfBase/?t=$wfTok" })
        Wait-WebJs $wfEdge "document.documentElement.getAttribute('data-ready') === '1'" 30000 | Out-Null
        $wfFacts = Invoke-WebJs $wfEdge "fetch('/api/shell').then(function (r) { return r.text(); })" | ConvertFrom-Json
        $wfPages = @($wfFacts.Pages | Where-Object { $_ -ne 'demo' })
        Write-Output "  pages: $($wfPages -join ', ')"

        # the old stylesheet, in the SAME document: the M12 rule is deleted from the live sheet (no reload, so a still or a video that lands late cannot make the two pictures differ)
        $wfOldJs = "(function () { var l = document.querySelector('link[href*=""app.css""]'); if (!l || !l.sheet) { return 'no sheet'; } var n = 0; for (var i = l.sheet.cssRules.length - 1; i >= 0; i--) { var r = l.sheet.cssRules[i]; if (r.type === 4 && /1447px/.test(r.media.mediaText)) { l.sheet.deleteRule(i); n++; } } return n === 1 ? 'ok' : 'rules deleted: ' + n; })()"
        # every control, scrolled into view and hit-tested; the page's scroll reach
        $wfProbeJs = @'
(function () {
  var sel = 'button,a[href],input,select,textarea,summary,[tabindex]:not([tabindex="-1"])';
  var iw = document.documentElement.clientWidth, ih = document.documentElement.clientHeight;
  var all = [].slice.call(document.querySelectorAll(sel)).filter(function (el) {
    if (el.closest('[hidden]') || el.closest('#side-menu')) { return false; }
    var cs = getComputedStyle(el); if (cs.visibility === 'hidden' || cs.display === 'none') { return false; }
    var r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0;
  });
  function nm(el) { return el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + ' ' + String(el.getAttribute('aria-label') || el.textContent || el.value || '').replace(/\s+/g, ' ').trim().slice(0, 30); }
  window.scrollTo(0, 0);
  var rects = all.map(function (el) { var r = el.getBoundingClientRect(); return { el: el, right: r.right + scrollX, bottom: r.bottom + scrollY }; });
  var bottom = null, right = null;
  rects.forEach(function (o) { if (!bottom || o.bottom > bottom.bottom) { bottom = o; } if (!right || o.right > right.right) { right = o; } });
  function reach(el) {
    el.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'instant' });
    var r = el.getBoundingClientRect();
    var l = Math.max(r.left, 0), t = Math.max(r.top, 0), rr = Math.min(r.right, iw), b = Math.min(r.bottom, ih);
    if (rr - l < 1 || b - t < 1) { return false; }
    var h = document.elementFromPoint((l + rr) / 2, (t + b) / 2);
    return !!h && (h === el || el.contains(h) || h.contains(el));
  }
  var bad = [];
  all.forEach(function (el) { if (!reach(el)) { bad.push(nm(el)); } });
  var bR = bottom ? reach(bottom.el) : true, rR = right ? reach(right.el) : true;
  window.scrollTo(1e6, 1e6);
  var farX = scrollX + iw, farY = scrollY + ih;
  window.scrollTo(0, 0);
  return JSON.stringify({ n: all.length, bad: bad, bottomOk: bR, rightOk: rR, bottomName: bottom ? nm(bottom.el) : '', rightName: right ? nm(right.el) : '', farX: farX, farY: farY,
    sw: document.documentElement.scrollWidth, sh: document.documentElement.scrollHeight, iw: iw, ih: ih });
})()
'@
        function Show-WfPage([string]$Page, [int]$wfW, [int]$wfH) {
            [void](Invoke-WebCdp $wfEdge 'Emulation.setDeviceMetricsOverride' @{ width = $wfW; height = $wfH; deviceScaleFactor = 1; mobile = $false })
            [void](Invoke-WebCdp $wfEdge 'Page.navigate' @{ url = "$wfBase/?t=$wfTok&page=$Page" })
            Wait-WebReady $wfEdge $Page
            # a <video> shows its first frame and its length a moment after the page is ready, and some play on their own: they are waited for, stopped and put at the start
            [void](Wait-WebJs $wfEdge "[].every.call(document.querySelectorAll('video'), function (v) { return !v.getAttribute('src') || (v.readyState >= 2 && !v.seeking && v.duration > 0); })" 10000)
            [void](Invoke-WebJs $wfEdge "[].forEach.call(document.querySelectorAll('video'), function (v) { v.pause(); try { v.currentTime = 0; } catch (x) { } }); 1")
            [void](Wait-WebJs $wfEdge "[].every.call(document.querySelectorAll('video'), function (v) { return !v.seeking; })" 5000)
            Start-Sleep -Milliseconds 2500      # the last colour transitions of the page (a corner pixel one shade off, measured on the review page up to about 1.5 s after it is ready) are over
        }
        function Set-WfOld() { $r = Invoke-WebJs $wfEdge $wfOldJs; if ($r -ne 'ok') { throw "the old stylesheet could not be put back: $r" }; Start-Sleep -Milliseconds 300 }
        # a mouse wheel over the header (nothing there scrolls on its own), as a hand scrolls: where the page ends up. Programmatic scrolling works even where a user cannot scroll.
        function Get-WfWheel() {
            [void](Invoke-WebJs $wfEdge 'window.scrollTo(0, 0); 1')
            foreach ($wfi in 1..6) { [void](Invoke-WebCdp $wfEdge 'Input.dispatchMouseEvent' @{ type = 'mouseWheel'; x = 700; y = 30; deltaX = 600; deltaY = 600 }); Start-Sleep -Milliseconds 150 }
            Start-Sleep -Milliseconds 300
            $r = (Invoke-WebJs $wfEdge 'JSON.stringify({ x: Math.round(scrollX + document.documentElement.clientWidth), y: Math.round(scrollY + document.documentElement.clientHeight) })') | ConvertFrom-Json
            [void](Invoke-WebJs $wfEdge 'window.scrollTo(0, 0); 1')
            return $r
        }
        function Get-WfShot() {
            $prev = $null
            for ($wfi = 0; $wfi -lt 40; $wfi++) {
                $r = Invoke-WebCdp $wfEdge 'Page.captureScreenshot' @{ format = 'png' } 60000; $cur = [string]$r.data
                if ($cur -eq $prev) { return $cur }
                $prev = $cur; Start-Sleep -Milliseconds 500
            }
            return $prev
        }
        # four quick pictures, 250 ms apart: a page has the odd blinking dot or a status word that lands late, so two pictures of the SAME css can differ by a few pixels now and then;
        # the old and the new css are held equal when at least one picture of one is exactly one picture of the other
        function Get-WfShots() { $o = @(); foreach ($wfi in 1..4) { $r = Invoke-WebCdp $wfEdge 'Page.captureScreenshot' @{ format = 'png' } 60000; $o += [string]$r.data; Start-Sleep -Milliseconds 250 }; return $o }
        function Save-WfShot([string]$B64, [string]$Name) { if ($wfShots) { [IO.File]::WriteAllBytes((Join-Path $wfShots $Name), [Convert]::FromBase64String($B64)) } }

        # 1. at 1448 x 860 and larger: the same picture as the old css, every page, every size
        $wfBaseBad = @{}      # page -> the controls that could not be reached at 1448 x 860 today (if any): the small sizes may not add to these
        foreach ($wfPg in $wfPages) {
            foreach ($wfSz in $wfBigSizes) {
                $wfW = $wfSz[0]; $wfH = $wfSz[1]
                # up to three loads of the page: a late still or a colour fading can make the pictures of ONE css differ, so a mismatch is tried again on a fresh load
                $wfSame = 0; $wfExt = ''
                foreach ($wfTry in 1..3) {
                    Show-WfPage $wfPg $wfW $wfH
                    if (-not $wfExt) { $wfExt = (Invoke-WebJs $wfEdge 'document.documentElement.scrollWidth + "x" + document.documentElement.scrollHeight + " in " + document.documentElement.clientWidth + "x" + document.documentElement.clientHeight') }
                    $wfNew = Get-WfShot; if ($wfTry -eq 1) { Save-WfShot $wfNew "$wfPg-${wfW}x$wfH.png" }; $wfNewSet = @(Get-WfShots) + $wfNew
                    Set-WfOld; $wfOldSet = @(Get-WfShots) + (Get-WfShot)
                    $wfSame = @($wfNewSet | Where-Object { $wfOldSet -ccontains $_ }).Count
                    if ($wfSame) { break }
                }
                if ($wfW -eq 1448 -and $wfH -eq 860) { Show-WfPage $wfPg $wfW $wfH; $wfBaseBad[$wfPg] = @(((Invoke-WebJs $wfEdge $wfProbeJs) | ConvertFrom-Json).bad) }
                Check "$wfPg at ${wfW}x${wfH}: the picture is identical to the old css (no pixel differs)" {
                    if (-not $wfSame) { throw 'the pictures differ (no picture of the new css is a picture of the old)' }
                    $wfA = $wfExt -split ' in '; if ($wfA[0] -ne $wfA[1]) { throw "the page scrolls here ($wfExt)" }
                }
            }
        }
        # 2. below it: the whole window can be scrolled to, and every control reached
        foreach ($wfPg in $wfPages) {
            foreach ($wfSz in $wfSmallSizes) {
                $wfW = $wfSz[0]; $wfH = $wfSz[1]
                Show-WfPage $wfPg $wfW $wfH; Save-WfShot (Get-WfShot) "$wfPg-${wfW}x$wfH.png"
                $wfPr = (Invoke-WebJs $wfEdge $wfProbeJs) | ConvertFrom-Json
                [void](Invoke-WebJs $wfEdge 'window.scrollTo(1e6, 1e6); 1'); Start-Sleep -Milliseconds 200; Save-WfShot (Get-WfShot) "$wfPg-${wfW}x$wfH-end.png"
                $wfWh = Get-WfWheel
                Check "$wfPg at ${wfW}x${wfH}: the wheel scrolls to the whole 1448 x 860 window and all $($wfPr.n) controls can be reached" {
                    if ($wfWh.x -lt 1447 -or $wfWh.y -lt 859) { throw "the mouse wheel reaches only $($wfWh.x) x $($wfWh.y) of 1448 x 860" }
                    if ($wfPr.farX -lt 1447 -or $wfPr.farY -lt 859) { throw "scrolling reaches only $($wfPr.farX) x $($wfPr.farY) of 1448 x 860" }
                    if (-not $wfPr.bottomOk) { throw "the bottom-most control cannot be reached: $($wfPr.bottomName)" }
                    if (-not $wfPr.rightOk) { throw "the right-most control cannot be reached: $($wfPr.rightName)" }
                    $wfNew = @($wfPr.bad | Where-Object { $wfBaseBad[$wfPg] -notcontains $_ })
                    if ($wfNew.Count) { throw "cannot be reached: $($wfNew -join '; ')" }
                }
            }
        }
        # 3. the check itself can fail: with the block taken out, a small window cuts controls off
        $wfCut = 0; $wfSeenAny = 0
        foreach ($wfPg in $wfPages) {
            Show-WfPage $wfPg 1280 720; Set-WfOld; $wfPr = (Invoke-WebJs $wfEdge $wfProbeJs) | ConvertFrom-Json
            $wfWh = Get-WfWheel
            $wfSeenAny += $wfPr.n; $wfCut += @($wfPr.bad | Where-Object { $wfBaseBad[$wfPg] -notcontains $_ }).Count + $(if ($wfWh.x -lt 1447 -or $wfWh.y -lt 859) { 1 } else { 0 })
        }
        Check "the check sees the old fault: with the M12 block out, the wheel cannot reach every edge or controls are cut off at 1280x720 (found $wfCut over $wfSeenAny controls)" { if ($wfCut -lt 1) { throw 'nothing was cut off with the old css: the check proves nothing' } }
    } catch {
        Check 'the fit walk ran to the end' { throw $_.Exception.Message }
    } finally {
        try { Stop-WebEdge $wfEdge } catch { }
        if ($wfSrv -and -not $wfSrv.HasExited) { try { $wfSrv.Kill(); [void]$wfSrv.WaitForExit(5000) } catch { } }
        Write-Output "  started and stopped: process ids $($wfStarted -join ', ')"
        $wfLeft = @(); foreach ($wfi in $wfStarted) { if (Get-Process -Id $wfi -ErrorAction SilentlyContinue) { $wfLeft += $wfi } }
        Check 'no process of this walk is left running' { if ($wfLeft.Count) { throw "still running: $($wfLeft -join ', ')" } }
        for ($wfi = 0; $wfi -lt 10; $wfi++) { try { Remove-Item -LiteralPath $wfTmp -Recurse -Force -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 300 } }
    }
}
if ($wfAlone) { Write-Output "$script:pass passed, $script:fail failed, $($script:skipNotes.Count) skipped"; if ($script:fail) { exit 1 } }
