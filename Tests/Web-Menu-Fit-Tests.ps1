# Every page of the menu fits its window: with the menu RESTING OPEN at 1500 x 980 and 1448 x 860 (the Dock app's window and the smallest the app allows), and folded at 1448 x 860, in
# headless Microsoft Edge (its own temporary profile, no window shown), against a -TestHooks server on a COPY of the fresh test recordings (one finished clip, its record and
# moments; the recordings folder itself is never touched). For every page, and for the first screen (a server with nothing made), at each size it asserts:
#   (a) no sideways scroll, on the document or on #content;
#   (b) no visible text or control has a box that meets the open menu's panel or the strip's;
#   (c) no visible control is cut off on its right (its box wider than the box that clips it) or reaches past the window's right edge.
# Each failure names the page, the size, the menu state and the element. This is the test that would have caught the pages cut off at the Dock window's size (the fresh review's finding 16).
# Needs ffmpeg-free fixtures only (no clip is made), Microsoft Edge, and D:\Projects\clip-studio-skin-fresh-recs (or CLIPSTUDIO_WEB_TEST_RECS); otherwise it skips and says so.
# Runs on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Menu-Fit-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Menu-Fit-Tests.ps1
# ASCII-only source.
$mfAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($mfAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "Every page fits its window, menu open and folded (PowerShell $($PSVersionTable.PSVersion)):"
if (-not $script:WebEdgeExe) { . (Join-Path $PSScriptRoot 'Web-Cdp.ps1') }

$mfFresh = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$mfSrc = $null; if (Test-Path -LiteralPath (Join-Path $mfFresh 'Highlights')) { $mfSrc = @(Get-ChildItem -LiteralPath (Join-Path $mfFresh 'Highlights') -Directory | Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName 'clips.json')) -and @(Get-ChildItem -LiteralPath (Join-Path $_.FullName 'Formatted') -Filter '*.mp4' -ErrorAction SilentlyContinue).Count } | Select-Object -First 1)[0] }
if (-not $script:WebEdgeExe) { Skip 'the menu-fit checks (Microsoft Edge is not on this PC)' }
elseif (-not $mfSrc) { Skip "the menu-fit checks (no fresh test recording with a finished clip under $mfFresh)" }
else {
    $mfTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-menufit-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $mfTmp)
    $mfRecs = Join-Path $mfTmp 'recs'; $mfEmpty = Join-Path $mfTmp 'empty'; [void](New-Item -ItemType Directory -Force $mfEmpty)
    $mfDst = Join-Path $mfRecs ('Highlights\' + $mfSrc.Name); [void](New-Item -ItemType Directory -Force (Join-Path $mfDst 'Formatted'))
    foreach ($f in 'clips.json', 'moments.json') { if (Test-Path -LiteralPath (Join-Path $mfSrc.FullName $f)) { Copy-Item -LiteralPath (Join-Path $mfSrc.FullName $f) -Destination $mfDst } }
    $mfClip = @(Get-ChildItem -LiteralPath (Join-Path $mfSrc.FullName 'Formatted') -Filter '*.mp4' | Sort-Object Length)[0]; Copy-Item -LiteralPath $mfClip.FullName -Destination (Join-Path $mfDst 'Formatted')      # the smallest finished clip
    $mfServers = @(); $mfRows = New-Object Collections.ArrayList
    # -NoTools: a server that sends a Missing line, so the shell draws its tool line. A PC finds ffmpeg in more places than its PATH (Streamlabs' own copy), so this is the pretend
    # Mac of Tests\Web-M22-Tests.ps1: the per-test seam (-Seam Platform=mac, this child's alone), a PATH that holds no ffmpeg, and its own temp, cache, work and trash folders with the
    # file-actions stand-in, so nothing of the app's own is touched and no window can open.
    function Start-MfServer([string]$Recs, [switch]$NoTools) {
        $exe = (Get-Process -Id $PID).Path; $tag = [Guid]::NewGuid().ToString('N').Substring(0, 10)
        $set = Join-Path $mfTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{"menu":"open"}'); $seen = Join-Path $mfTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $mfTmp "log-$tag.log"
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Serve-ClipStudio.ps1'), '-PrintUrl', '-Recordings', $Recs, '-Instance', "menufit-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log, '-TestHooks')
        if ($NoTools) {
            $argv += @('-Seam', 'Platform=mac')
            $d = Join-Path $mfTmp "notools-$tag"; foreach ($sub in 'temp', 'home', 'cache', 'jobs', 'work', 'feedback', 'trash') { [void](New-Item -ItemType Directory -Force (Join-Path $d $sub)) }
            $sys = [string]$env:SystemRoot; if (-not $sys) { $sys = 'C:\Windows' }
            $e = $psi.EnvironmentVariables
            foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_PLATFORM', 'CLIP_PLATFORM_TEST', 'ANTHROPIC_API_KEY') { if ($e.ContainsKey($k)) { $e.Remove($k) } }
            $e['PATH'] = "$sys\System32;$sys;$sys\System32\WindowsPowerShell\v1.0"
            $e['TEMP'] = Join-Path $d 'temp'; $e['TMP'] = Join-Path $d 'temp'; $e['TMPDIR'] = Join-Path $d 'temp'; $e['HOME'] = Join-Path $d 'home'
            $e['CLIP_CACHE_DIR'] = Join-Path $d 'cache'; $e['CLIP_JOBS_DIR'] = Join-Path $d 'jobs'; $e['CLIP_WORK_DIR'] = Join-Path $d 'work'; $e['CLIP_FEEDBACK_DIR'] = Join-Path $d 'feedback'
            $e['CLIP_TRASH_DIR'] = Join-Path $d 'trash'; $e['CLIP_FILEOPS_STUB'] = Join-Path $d 'fileops.log'; $e['CLIP_CLAUDE_EXE'] = Join-Path $d 'no-claude-here.exe'
        }
        $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
        $p = [Diagnostics.Process]::Start($psi); [void]$p.StandardError.ReadToEndAsync()
        $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result -or -not $t.Result.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result)" }
        return [pscustomobject]@{ Process = $p; Url = $t.Result.Substring(4) }
    }
    # What the page is asked, as one function body: the facts that break a fit. Returns { fails: [text...] }.
    $mfJs = @'
var win = document.getElementById('win'), wr = win.getBoundingClientRect(), fails = [], menu = document.getElementById('side-menu'), strip = document.getElementById('menu-strip'), content = document.getElementById('content');
function name(e) { var t = (e.getAttribute('aria-label') || e.textContent || e.value || e.placeholder || '').replace(/\s+/g, ' ').trim().slice(0, 28); return e.tagName.toLowerCase() + (e.id ? '#' + e.id : (e.className && typeof e.className === 'string' ? '.' + e.className.trim().split(/\s+/)[0] : '')) + (t ? ' "' + t + '"' : ''); }
function shown(e) { for (var n = e; n && n !== document.body; n = n.parentElement) { var cs = getComputedStyle(n); if (n.hidden || cs.display === 'none' || cs.visibility === 'hidden' || cs.opacity === '0') { return false; } } return true; }
function clipBox(e) { var r = e.getBoundingClientRect(), box = { l: r.left, r: r.right, t: r.top, b: r.bottom }; for (var n = e.parentElement; n && n !== document.body; n = n.parentElement) { var cs = getComputedStyle(n); if (cs.overflowX !== 'visible' || cs.overflowY !== 'visible') { var q = n.getBoundingClientRect(); if (cs.overflowX !== 'visible') { box.l = Math.max(box.l, q.left); box.r = Math.min(box.r, q.right); } if (cs.overflowY !== 'visible') { box.t = Math.max(box.t, q.top); box.b = Math.min(box.b, q.bottom); } } } return box; }
var scrollsX = function (n) { var cs = getComputedStyle(n); return n.scrollWidth > n.clientWidth + 1 && cs.overflowX !== 'hidden' && cs.overflowX !== 'clip'; };
var de = document.documentElement;
if (de.scrollWidth > window.innerWidth + 1 || scrollsX(de) && de.scrollWidth > de.clientWidth + 1) { fails.push('the document scrolls sideways (' + de.scrollWidth + ' wide in ' + window.innerWidth + ')'); }
if (content.scrollWidth > content.clientWidth + 1) { fails.push('#content scrolls sideways (' + content.scrollWidth + ' wide in ' + content.clientWidth + ')'); }
var panels = []; [menu, strip].forEach(function (p) { if (p && shown(p)) { var q = p.getBoundingClientRect(); if (q.width > 2 && q.height > 2) { panels.push({ n: p.id, l: q.left, r: q.right, t: q.top, b: q.bottom }); } } });
var CTL = 'button, input, select, textarea, a[href], [role=button], [role=tab], [role=radio], [role=switch], [role=slider], [role=checkbox]';
var all = content.querySelectorAll('*'), seen = 0;
for (var i = 0; i < all.length && fails.length < 6; i++) {
  var e = all[i]; if (e.closest('#ui-toasts')) { continue; }
  var isCtl = e.matches(CTL), hasText = false; for (var k = 0; k < e.childNodes.length; k++) { if (e.childNodes[k].nodeType === 3 && e.childNodes[k].nodeValue.trim()) { hasText = true; break; } }
  if (!isCtl && !hasText) { continue; }
  if (!shown(e)) { continue; }
  var r = e.getBoundingClientRect(); if (r.width < 1 || r.height < 1) { continue; }
  var c = clipBox(e); if (c.r - c.l < 1 || c.b - c.t < 1) { continue; }      // clipped away completely (scrolled out of its box): not on the screen
  seen++;
  panels.forEach(function (p) { if (fails.length < 6 && c.l < p.r - 1 && c.r > p.l + 1 && c.t < p.b - 1 && c.b > p.t + 1) { fails.push(name(e) + ' lies under ' + p.n + ' (its box ' + Math.round(c.l) + '-' + Math.round(c.r) + ', the panel to ' + Math.round(p.r) + ')'); } });
  if (isCtl) {
    if (r.right > wr.right + 1) { fails.push(name(e) + ' reaches past the window (right edge ' + Math.round(r.right) + ' of ' + Math.round(wr.right) + ')'); }
    else if (r.width - (c.r - c.l) > 2 && e.type !== 'range') { fails.push(name(e) + ' is cut off (' + Math.round(c.r - c.l) + ' of its ' + Math.round(r.width) + ' px show)'); }
  }
}
return { fails: fails, seen: seen };
'@
    function Get-MfFacts($e, [string]$Url, [string]$Page, [int]$W, [int]$H) {
        [void](Invoke-WebCdp $e 'Emulation.setDeviceMetricsOverride' @{ width = $W; height = $H; deviceScaleFactor = 1; mobile = $false })
        [void](Invoke-WebCdp $e 'Page.navigate' @{ url = $Url })
        $cond = $(if ($Page) { "document.documentElement.getAttribute('data-ready') === '1' && window.ClipStudio && ClipStudio.menu.page === '$Page' && !!document.getElementById('page-$Page')" } else { "document.documentElement.getAttribute('data-ready') === '1'" })
        $ok = Wait-WebJs $e $cond 40000; if (-not $ok) { return [pscustomobject]@{ fails = @('the page did not come up'); seen = 0 } }
        Start-Sleep -Milliseconds 800      # its data and its first draw
        return (Invoke-WebJsBody $e $mfJs)
    }
    $ed = $null; $edB = $null; $edT = $null
    try {
        $mfMain = Start-MfServer $mfRecs; $mfServers += $mfMain
        $mfBlank = Start-MfServer $mfEmpty; $mfServers += $mfBlank
        $combos = @(@(1500, 980, 'open'), @(1448, 860, 'open'), @(1448, 860, 'folded'))
        $ed = Start-WebEdge ($mfMain.Url + '&page=preview&menu=open') -TmpDir $mfTmp
        $edB = Start-WebEdge ($mfBlank.Url + '&menu=open') -TmpDir $mfTmp      # a second browser for the server with nothing made: its own address, its own cookie
        Wait-WebReady $ed 'preview' 60
        $pages = @(Invoke-WebJsBody $ed "return Object.keys(ClipStudio.menu.rows);") | ForEach-Object { $_ }
        if (-not $pages.Count) { throw 'the menu lists no pages' }
        # NEGATIVE CONTROL: check (b) must be able to fail. On the Preview with the menu open, a test-only box is put under the open panel; the check must name it; with the box taken away the page must be clean again.
        Check 'check (b) can fail: a box put under the open panel is reported by name, and the page is clean again once it is removed' {
            $base = Get-MfFacts $ed ($mfMain.Url + '&page=preview&menu=open') 'preview' 1500 980
            if (@($base.fails).Count) { throw "the Preview was not clean to start with: $(@($base.fails) -join ' | ')" }
            [void](Invoke-WebJs $ed "(function () { var d = document.createElement('div'); d.id = 'mf-probe'; d.textContent = 'fit probe'; d.style.position = 'fixed'; d.style.left = '120px'; d.style.top = '300px'; d.style.zIndex = '1'; document.getElementById('host').appendChild(d); return 1; })()")
            $hit = Invoke-WebJsBody $ed $mfJs
            $named = @($hit.fails | Where-Object { $_ -match 'mf-probe' -and $_ -match 'lies under side-menu' })
            [void](Invoke-WebJs $ed "(function () { var d = document.getElementById('mf-probe'); if (d) { d.parentNode.removeChild(d); } return 1; })()")
            $after = Invoke-WebJsBody $ed $mfJs
            if (-not $named.Count) { throw "check (b) did not report the box under the panel: $(@($hit.fails) -join ' | ')" }
            if (@($after.fails).Count) { throw "after the box was removed the page still fails: $(@($after.fails) -join ' | ')" }
        }
        # THE CHECKS LIST (AMBER 12:18, 12:50 and 1:03 pm). CLOSED: every failed or not-checked row, then as many passed rows as fit the band above the button, then 'N more passed'; the list does not
        # scroll inside the page and the band is filled (less than 70 px, two rows, left free). OPENED: pressing that line must not move Play clip, Previous or Next, they stay whole inside the
        # window and uncovered, every check shows, and 'Show fewer' folds it back to the closed list. No no-break space is written on the page (a test would read it back broken).
        $mfBtnJs = @'
function rects() { return ['pv-play', 'pv-prev', 'pv-next'].map(function (id) { var e = document.getElementById(id), r = e.getBoundingClientRect(), hit = document.elementFromPoint((r.left + r.right) / 2, (r.top + r.bottom) / 2); return { id: id, t: Math.round(r.top), b: Math.round(r.bottom), l: Math.round(r.left), r: Math.round(r.right), inside: r.left >= 0 && r.top >= 0 && r.right <= innerWidth && r.bottom <= innerHeight, covered: !(hit === e || e.contains(hit)) }; }); }
function wait(ms) { return new Promise(function (res) { setTimeout(res, ms); }); }
function rows() { return document.querySelectorAll('#pv-checks .check').length; }
function label() { return (document.getElementById('pv-more') || {}).textContent || null; }
var sc = document.getElementById('pv-checks-scroll'), list = document.getElementById('pv-checks'), all = ((window.ClipStudioPage.state || {}).clip || {}).Checks || [];
var out = { total: all.length, bad: all.filter(function (k) { return k.Result !== 'pass'; }).length, closed: rects(), rows0: rows(), label0: label(),
  over0: sc.scrollHeight - sc.clientHeight, free0: Math.round(sc.clientHeight - list.getBoundingClientRect().height),
  nbsp: document.getElementById('page-preview').textContent.indexOf(String.fromCharCode(160)) >= 0, which: document.getElementById('pv-which').textContent };
if (!document.getElementById('pv-more')) { return out; }
document.getElementById('pv-more').click(); await wait(300);
out.opened = rects(); out.rows1 = rows(); out.label1 = label();
document.getElementById('pv-more').click(); await wait(300);
out.fewer = rects(); out.rows2 = rows(); out.label2 = label();
return out;
'@
        foreach ($sz in @(@(1500, 980), @(1448, 860))) {
            Check "the checks list at $($sz[0])x$($sz[1]), menu open: closed it fills the band with as many passed rows as fit and does not scroll; opened, Play clip, Previous and Next do not move and stay whole and uncovered; 'Show fewer' folds back to the closed list" {
                [void](Get-MfFacts $ed ($mfMain.Url + '&page=preview&menu=open') 'preview' $sz[0] $sz[1])
                $o = Invoke-WebJsBody $ed $mfBtnJs
                if ($o.nbsp) { throw 'a no-break space is written on the Preview page' }
                if ($o.which -notmatch '^Clip \d+ of \d+, (heard|not heard yet)$') { throw "the tag line reads '$($o.which)'" }
                if (-not $o.label0) { throw "the fixture clip has no 'N more passed' line (all $($o.rows0) of its $($o.total) checks fit the band): nothing to open" }
                if ($o.rows0 -ge $o.total -or $o.rows0 -lt $o.bad) { throw "closed shows $($o.rows0) rows of $($o.total) checks ($($o.bad) of them failed or not checked): every failed or not-checked row and as many passed rows as fit, not all of them" }
                if ($o.label0 -ne "$($o.total - $o.rows0) more passed") { throw "the closed line reads '$($o.label0)' with $($o.rows0) of $($o.total) rows shown" }
                if ($o.over0 -gt 1) { throw "the closed list scrolls inside the page: it is $($o.over0) px taller than its band" }
                if ($o.free0 -gt 70) { throw "the closed list leaves $($o.free0) px of its band empty: another passed row would fit" }
                if ($o.label1 -ne 'Show fewer') { throw "the opened line reads '$($o.label1)'" }
                if ($o.rows1 -ne $o.total) { throw "opened shows $($o.rows1) of the $($o.total) checks" }
                if ($o.rows2 -ne $o.rows0) { throw "'Show fewer' leaves $($o.rows2) rows, not the $($o.rows0) it showed closed" }
                if ($o.label2 -ne $o.label0) { throw "after 'Show fewer' the line reads '$($o.label2)', not '$($o.label0)'" }
                foreach ($st in 'closed', 'opened', 'fewer') {
                    foreach ($b in @($o.$st)) {
                        if (-not $b.inside) { throw "$($b.id) is not whole inside the window ($st): top $($b.t) bottom $($b.b) left $($b.l) right $($b.r)" }
                        if ($b.covered) { throw "$($b.id) is covered ($st)" }
                    }
                }
                for ($i = 0; $i -lt 3; $i++) { $c = @($o.closed)[$i]; foreach ($st in 'opened', 'fewer') { $d = @($o.$st)[$i]; if ([Math]::Abs($c.t - $d.t) -gt 1 -or [Math]::Abs($c.b - $d.b) -gt 1) { throw "$($c.id) moved when the list was $st (top $($c.t) to $($d.t))" } } }
            }
        }
        foreach ($cb in $combos) {
            $w = $cb[0]; $h = $cb[1]; $mn = $cb[2]
            foreach ($pg in $pages) {
                $res = Get-MfFacts $ed ($mfMain.Url + "&page=$pg&menu=$mn") $pg $w $h
                $f = @($res.fails | ForEach-Object { $_ }); [void]$mfRows.Add([pscustomobject]@{ Page = $pg; Size = "${w}x${h}"; Menu = $mn; Fails = $f.Count })
                Check "$pg at ${w}x${h}, menu $mn : nothing is cut off, under the menu or scrolled sideways" { if ($f.Count) { throw (($f | Select-Object -First 3) -join ' | ') } }
            }
            $res = Get-MfFacts $edB ($mfBlank.Url + "&menu=$mn") '' $w $h
            $f = @($res.fails | ForEach-Object { $_ }); [void]$mfRows.Add([pscustomobject]@{ Page = 'first screen'; Size = "${w}x${h}"; Menu = $mn; Fails = $f.Count })
            Check "the first screen at ${w}x${h}, menu $mn : nothing is cut off, under the menu or scrolled sideways" { if ($f.Count) { throw (($f | Select-Object -First 3) -join ' | ') } }
        }
        # THE TOOL LINE (F1 of the final look review, 11-29): with a tool missing the shell draws one line above the page. It lay under the open panel (239 of its 527 px), and no
        # check here could see it, because these servers find ffmpeg and draw no such line. One more server, which sends Missing (Start-MfServer -NoTools), its first screen in a
        # browser of its own, at the same three sizes and menu states: the line's own box must start clear of the panel and the strip, on the same left edge as the first screen's
        # line (the shell's one gap), and end inside the window.
        $mfToolJs = @'
var want = __OPEN__, w = __W__, t0 = Date.now(), n = null;
while (Date.now() - t0 < 15000) {
  n = document.getElementById('tool-note');
  if (n && document.getElementById('first-main') && window.ClipStudio && ClipStudio.menu.open === want && window.innerWidth === w && document.documentElement.getAttribute('data-ready') === '1') { break; }
  await new Promise(function (r) { setTimeout(r, 80); });
}
await new Promise(function (r) { setTimeout(r, 500); });
var facts = (window.ClipStudio && ClipStudio.shell && ClipStudio.shell.facts) || {};
var out = { missing: String(facts.Missing || ''), there: !!n, open: !!(window.ClipStudio && ClipStudio.menu.open), winW: window.innerWidth };
if (!n) { return out; }
var r = n.getBoundingClientRect(), m = document.getElementById('side-menu').getBoundingClientRect(), s = document.getElementById('menu-strip').getBoundingClientRect(), fl = document.querySelector('#first-screen .first-line');
out.text = n.textContent; out.l = Math.round(r.left); out.r = Math.round(r.right); out.menuR = Math.round(m.right); out.menuW = Math.round(m.width); out.stripR = Math.round(s.right);
out.cut = n.scrollWidth > n.clientWidth + 1; out.first = fl ? Math.round(fl.getBoundingClientRect().left) : -1;
return out;
'@
        if (-not ($PSVersionTable.PSEdition -ne 'Core' -or $IsWindows)) { Skip 'the tool line beside the menu: the server with no tools is a PC pretending (a Windows PATH); on a real Mac run the app itself' }
        else {
            $mfNoTool = Start-MfServer $mfEmpty -NoTools; $mfServers += $mfNoTool
            $edT = Start-WebEdge ($mfNoTool.Url + '&menu=open') -TmpDir $mfTmp      # its own browser: its own address, its own cookie
            $mfToolSeen = @()
            foreach ($cb in $combos) {
                [void](Get-MfFacts $edT ($mfNoTool.Url + "&menu=$($cb[2])") '' $cb[0] $cb[1])
                $js = $mfToolJs.Replace('__OPEN__', $(if ($cb[2] -eq 'open') { 'true' } else { 'false' })).Replace('__W__', [string]$cb[0])
                $mfToolSeen += [pscustomobject]@{ W = $cb[0]; H = $cb[1]; Menu = $cb[2]; Saw = (Invoke-WebJsBody $edT $js) }
            }
            if (-not [string]$mfToolSeen[0].Saw.missing) { Skip 'the tool line beside the menu: this server found its tools and sent no Missing line, so no tool line is drawn to judge' }
            else {
                Check "the tool line's left edge is clear of the open panel, on a server that sends Missing, menu open and folded: its box starts beside the panel and the strip, on the first screen's own left edge, and ends inside the window" {
                    foreach ($x in $mfToolSeen) {
                        $o = $x.Saw; $at = "at $($x.W)x$($x.H), menu $($x.Menu)"
                        if (-not $o.there) { throw "$at : no tool line is drawn, though the server sent '$($o.missing)'" }
                        if ([string]$o.text -notmatch '^Missing tool: ') { throw "$at : the tool line reads '$($o.text)'" }
                        if ($x.Menu -eq 'open') {
                            if (-not $o.open -or [int]$o.menuW -lt 200) { throw "$at : the menu is not open (its panel is $($o.menuW) wide)" }
                            if ([int]$o.l -lt [int]$o.menuR) { throw "$at : the tool line starts at $($o.l), under the open panel (the panel's right edge is $($o.menuR))" }
                        }
                        if ([int]$o.l -lt [int]$o.stripR) { throw "$at : the tool line starts at $($o.l), under the strip (its right edge is $($o.stripR))" }
                        if ([Math]::Abs([int]$o.l - [int]$o.first) -gt 1) { throw "$at : the tool line starts at $($o.l) and the first screen's line at $($o.first): not the same left edge" }
                        if ([int]$o.r -gt [int]$o.winW + 1 -or $o.cut) { throw "$at : the tool line is cut off or runs past the window (right edge $($o.r) of $($o.winW))" }
                    }
                }
                # W1 (the next version's look review, 11-30): the tool line pushed every page down by its own height, and at the smallest window a page's foot fell below the
                # window (Settings: SAVE 13 px below). On the same server, EVERY page the test visits, at both sizes, menu open and folded: each control's bottom edge (the part
                # of it its own scrollers let through; the window is not a scroller, it cuts) is read with the line on show and again with the line hidden. The line may cost
                # the page nothing: no control ends below the window that ends inside it without the line, the page does not reach further past the foot of its column, and the
                # document does not start to scroll down. A page that is cut even WITHOUT the line is not this check's business, and is not blamed on the line.
                $mfBotJs = @'
function w(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
var CTL = 'button, input, select, textarea, a[href], [role=button], [role=tab], [role=radio], [role=switch], [role=slider], [role=checkbox]';
var content = document.getElementById('content'), win = document.getElementById('win'), host = document.getElementById('host'), note = document.getElementById('tool-note');
function shown(e) { for (var n = e; n && n !== document.body; n = n.parentElement) { var cs = getComputedStyle(n); if (n.hidden || cs.display === 'none' || cs.visibility === 'hidden' || cs.opacity === '0') { return false; } } return true; }
function name(e) { var t = (e.getAttribute('aria-label') || e.textContent || e.value || e.placeholder || '').replace(/\s+/g, ' ').trim().slice(0, 28); return e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + (t ? ' "' + t + '"' : ''); }
function look() {
  var wb = win.getBoundingClientRect().bottom, out = { below: [], over: Math.max(0, content.scrollHeight - content.clientHeight), doc: Math.max(0, document.documentElement.scrollHeight - window.innerHeight) };
  var all = content.querySelectorAll(CTL);
  for (var i = 0; i < all.length; i++) {
    var e = all[i]; if (!shown(e)) { continue; }
    var r = e.getBoundingClientRect(); if (r.width < 1 || r.height < 1) { continue; }
    var top = r.top, bot = r.bottom;
    for (var n = e.parentElement; n && n !== content && n !== document.body; n = n.parentElement) { var cs = getComputedStyle(n); if (cs.overflowY !== 'visible') { var q = n.getBoundingClientRect(); top = Math.max(top, q.top); bot = Math.min(bot, q.bottom); } }
    if (bot - top < 1) { continue; }
    if (bot > wb + 1) { out.below.push({ n: name(e), d: Math.round(bot - wb) }); }
  }
  return out;
}
if (!note) { return { there: false }; }
await w(300);
var page = document.querySelector('#host > section.page:not([hidden])');
var on = look(), noteH = note.offsetHeight, pageH = page ? Math.round(page.getBoundingClientRect().height) : 0, room = Math.round(host.clientHeight - noteH);
note.hidden = true; await w(450);
var off = look();
note.hidden = false; await w(450);
return { there: true, on: on, off: off, noteH: noteH, pageH: pageH, room: room };
'@
                foreach ($cb in @(@(1500, 980, 'open'), @(1500, 980, 'folded'), @(1448, 860, 'open'), @(1448, 860, 'folded'))) {
                    $w = $cb[0]; $h = $cb[1]; $mn = $cb[2]; $bad = New-Object Collections.ArrayList; $badOwn = New-Object Collections.ArrayList; $judged = 0; $notUp = @()
                    foreach ($pg in $pages) {
                      try {
                        $res = Get-MfFacts $edT ($mfNoTool.Url + "&page=$pg&menu=$mn") $pg $w $h
                        if (@($res.fails) -contains 'the page did not come up') { $notUp += $pg; continue }
                        $o = Invoke-WebJsBody $edT $mfBotJs 60000
                        if (-not $o.there) { [void]$bad.Add("${pg}: no tool line is drawn on this page"); continue }
                        $judged++
                        # a page whose own root is taller than the room the shell leaves under the line (a fixed height of its own) cannot be helped by the shell: it is listed apart
                        $tall = ([int]$o.pageH -gt [int]$o.room + 1); if ($tall) { $to = $badOwn } else { $to = $bad }
                        $own = $(if ($tall) { " (its root is $($o.pageH) px high, the room under the line is $($o.room) px)" } else { '' })
                        $was = @($o.off.below | ForEach-Object { [string]$_.n })
                        foreach ($b in @($o.on.below)) { if ($was -notcontains [string]$b.n) { [void]$to.Add("${pg}: $($b.n) ends $($b.d) px below the window with the tool line on show, and inside it without$own") } }
                        if ([int]$o.on.over -gt [int]$o.off.over + 1) { [void]$to.Add("${pg}: with the tool line on show the page reaches $([int]$o.on.over - [int]$o.off.over) px further past the foot of its column$own") }
                        if ([int]$o.on.doc -gt [int]$o.off.doc + 1) { [void]$to.Add("${pg}: the document scrolls down with the tool line on show") }
                      } catch { [void]$bad.Add("${pg}: the probe threw: $($_.Exception.Message)") }
                    }
                    if ($notUp.Count) { Write-Output "    not judged at ${w}x${h}, menu $mn (the page did not come up on the server with no tools): $($notUp -join ', ')" }
                    Check "with a tool missing, at ${w}x${h}, menu $mn : the tool line costs no page that fills its room its foot (no control ends below the window because of it, no page reaches further past its column, nothing scrolls down)" {
                        if (-not $judged) { throw 'no page came up on the server with no tools' }
                        if ($bad.Count) { throw (($bad | Select-Object -First 5) -join ' | ') }
                    }
                    Check "with a tool missing, at ${w}x${h}, menu $mn : a page with a height of its own (taller than the room under the tool line) keeps its foot too" {
                        if ($badOwn.Count) { throw (($badOwn | Select-Object -First 5) -join ' | ') }
                    }
                }
            }
        }
    } finally {
        if ($ed) { Stop-WebEdge $ed }
        if ($edB) { Stop-WebEdge $edB }
        if ($edT) { Stop-WebEdge $edT }
        foreach ($s in $mfServers) { if ($s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
        if (Test-Path -LiteralPath $mfTmp) { Remove-Item -LiteralPath $mfTmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ($mfRows.Count) {      # the table: one row per page, one column per size and menu state; "ok" or the number of faults
        Write-Output ''; Write-Output '  page            1500x980 open   1448x860 open   1448x860 folded'
        foreach ($pg in @($mfRows | ForEach-Object { $_.Page } | Select-Object -Unique)) {
            $cells = foreach ($cb in $combos) { $r = @($mfRows | Where-Object { $_.Page -eq $pg -and $_.Size -eq "$($cb[0])x$($cb[1])" -and $_.Menu -eq $cb[2] })[0]; $(if ($r -and $r.Fails -eq 0) { 'ok' } elseif ($r) { "FAIL ($($r.Fails))" } else { '-' }).PadRight(16) }
            Write-Output ('  ' + $pg.PadRight(16) + ($cells -join ''))
        }
    }
}
if ($mfAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
