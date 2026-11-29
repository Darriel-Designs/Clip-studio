# The Post page's Copy caption inside the user's own click (Safari lets a page write the clipboard only there): Web\pages\post\page.js, driven in headless Edge.
# Safari itself is not here. Edge's clipboard is replaced in the page by a stand-in that records WHEN the write was started (before or after the server's answer arrived), so the check
# is "the write was started inside the click handler, with the text still to come as a promise", which is what Safari needs. Nothing posts, uploads or opens a posting site
# (the server runs with -TestHooks and a stand-in autopilot; CLIP_BROWSER_EXE names a plain text file). The app's own postqueue.json and postdrafts.json are scratch copies (-Seam).
# Runs on its own:  powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Post-Copy-Tests.ps1   (or the same with pwsh)       ASCII-only source.
$wcAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wcAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Post page's Copy caption inside the click (PowerShell $($PSVersionTable.PSVersion)):"
. (Join-Path $root 'Tests\Web-Cdp.ps1')
$wcRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wcRec = '2026-10-17 22-19-16'
$wcTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-postcopy-tests-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $wcTmp)
$wcPage = Join-Path $root 'Web\pages\post\page.js'

function Test-WcSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Start-WcServer([string]$Recs, [string[]]$More) {
    $exe = (Get-Process -Id $PID).Path; $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $wcTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}'); $seen = Join-Path $wcTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $wcTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Serve-ClipStudio.ps1'), '-PrintUrl', '-Recordings', $Recs, '-Instance', ('test-postcopy-' + $tag.Substring(0, 8)), '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); [void]$p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result -or -not $t.Result.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result)" }
    return [pscustomobject]@{ Process = $p; Url = $t.Result.Substring(4) }
}
function Stop-WcServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Invoke-WcJs([string]$Js) { return (Invoke-WebJs $script:wcE $Js) }

# ---------- static: the page source itself ----------
Check 'the page starts the clipboard write from the click with the text as a promise (ClipboardItem built from a promise), keeps writeText and the plain copy for a browser without it, and no longer awaits the server before it copies' {
    $js = [IO.File]::ReadAllText($wcPage)
    foreach ($w in 'new window.ClipboardItem(', 'navigator.clipboard.write(', 'textP.then(function (t) { return new Blob(', 'navigator.clipboard.writeText', "document.execCommand('copy')", 'function canDefer') { if (-not $js.Contains($w)) { throw "page.js lacks: $w" } }
    if ($js -match "postJson\('/api/post/copy', capBody\(\)\)\.then\(function \(r\) \{\s*st\.lastCopy") { throw 'copyCaption still copies after the fetch' }
    foreach ($w in 'function openBlankTab', "window.open('', '_blank')", 'w.opener = null', 'function goTab', 'function closeTab') { if (-not $js.Contains($w)) { throw "page.js lacks: $w" } }
    if (-not $js.Contains('Can.OpenEarly')) { throw 'page.js does not read Can.OpenEarly' }
    if ($js.Contains("window.open(d.UploadUrl")) { throw 'the posting window is still opened straight after the fetch' }
    if ($js -match 'navigator\.platform|userAgent|appVersion') { throw 'page code does its own platform test; the word must come from the server (Can.CopyKey)' }
}

if (-not $script:WebEdgeExe) { Skip 'Microsoft Edge is not on this PC: the page checks need it' }
elseif (-not (Test-Path -LiteralPath $wcRecs)) { Skip "the fresh test recordings are not at $wcRecs (set CLIPSTUDIO_WEB_TEST_RECS)" }
else {
    # a scratch recordings folder with ONE clip in Highlights\Posted (copied; nothing of the real folder is touched)
    $out = Join-Path $wcTmp 'recs'; $hd = Join-Path $out "Highlights\$wcRec"; [void](New-Item -ItemType Directory -Force (Join-Path $hd 'Formatted'))
    foreach ($f in 'clips.json', 'moments.json', 'understanding.json', 'highlights.txt', 'seats.json') { Copy-Item -LiteralPath (Join-Path $wcRecs "Highlights\$wcRec\$f") -Destination $hd }
    $name = "$wcRec highlight 02 at 0-08-02 mix 9x16.mp4"; $posted = Join-Path $out 'Highlights\Posted'; [void](New-Item -ItemType Directory -Force $posted)
    Copy-Item -LiteralPath (Join-Path $wcRecs "Highlights\$wcRec\Formatted\$wcRec highlight 02 at 0-08-13 mix 9x16.mp4") -Destination (Join-Path $posted $name)
    $seamDir = Join-Path $wcTmp 'seam'; [void](New-Item -ItemType Directory -Force $seamDir)
    $q = Join-Path $seamDir 'postqueue.json'; $dr = Join-Path $seamDir 'postdrafts.json'; $lg = Join-Path $seamDir 'posted-log.csv'
    [IO.File]::WriteAllText($dr, '{}'); [IO.File]::WriteAllText($q, '{"always":"#reaction","autoOpen":true,"sound":true,"soundDb":-40,"autoPost":false}')
    $browserStub = Join-Path $wcTmp 'not-a-browser.txt'; [IO.File]::WriteAllText($browserStub, 'a plain text file: no browser can be started from it')
    $envNames = 'CLIPSTUDIO_RECORDINGS', 'CLIP_BROWSER_EXE', 'CLIP_CLAUDE_EXE', 'CLIPSTUDIO_WEB_POST_RECORD'
    $envWas = @{}; foreach ($k in $envNames) { $envWas[$k] = [Environment]::GetEnvironmentVariable($k) }
    $srv = $null; $script:wcE = $null
    try {
        $env:CLIPSTUDIO_RECORDINGS = $out; $env:CLIP_BROWSER_EXE = $browserStub; $env:CLIP_CLAUDE_EXE = (Join-Path $wcTmp 'no-claude.exe'); $env:CLIPSTUDIO_WEB_POST_RECORD = Join-Path $wcTmp 'standin.log'
        $seam = "PostQueueFile=$q;PostDraftsFile=$dr;PostedLogFile=$lg;StandIn=TikTok-Autopilot.ps1>Tests/Web-Post-Standin.ps1"
        $srv = Start-WcServer $out @('-TestHooks', '-Seam', $seam)
        $script:wcE = Start-WebEdge ($srv.Url + '&page=post&menu=folded') -TmpDir $wcTmp
        Invoke-WcJs 'new Promise(function (r) { var n = 0; (function w() { if ((document.documentElement.getAttribute(''data-ready'') === ''1'' && document.querySelectorAll(''#po-list .po-row'').length) || n++ > 150) { r(1); } else { setTimeout(w, 100); } })(); })' | Out-Null
        # the stand-ins: window.open records, fetch notes when the server's answer to /api/post/copy or /manual is in, and the clipboard is the recorder below.
        # __arm(mode): 'defer' = ClipboardItem + write present (Safari's way); 'plain' = no ClipboardItem, writeText only; 'refuse' = write rejects, no writeText, execCommand says no
        $standins = @'
(function () {
  // window.open: records every call as { args, beforeAnswer }; __openMode 'fake' answers a stand-in window (location.replace and close recorded), 'blocked' answers null (a pop-up blocker)
  window.__opened = []; window.__openMode = 'fake'; window.__tab = null;
  window.open = function () {
    var a = Array.prototype.slice.call(arguments).map(String); window.__opened.push({ args: a, beforeAnswer: !window.__answered });
    if (window.__openMode === 'blocked') { return null; }
    var w = { closed: false, opener: 'parent', navigatedTo: null, location: { replace: function (u) { w.navigatedTo = String(u); } }, close: function () { w.closed = true; } };
    window.__tab = w; return w;
  };
  var realFetch = window.fetch.bind(window); window.__answered = false;
  // window.__forceUrl: the hand-post answer gets this UploadUrl (the test server has no posting site to name; it says none)
  window.__forceUrl = '';
  window.fetch = function (u, o) {
    var p = realFetch(u, o);
    if (/\/api\/post\/manual/.test(String(u)) && window.__forceUrl) {
      p = p.then(function (r) { return r.text().then(function (s) { var j; try { j = JSON.parse(s); } catch (x) { return new Response(s, { status: r.status, headers: r.headers }); } if (r.ok && j.data) { j.data.UploadUrl = window.__forceUrl; } return new Response(JSON.stringify(j), { status: r.status, headers: r.headers }); }); });
    }
    if (/\/api\/post\/(copy|manual)/.test(String(u))) { p = p.then(function (r) { window.__answered = true; return r; }); }
    return p;
  };
  window.__rec = null;
  window.__arm = function (mode) {
    var can = window.ClipPostPage.state.data.Can; if (window.__early === false) { delete can.OpenEarly; } else { can.OpenEarly = true; }
    window.__answered = false; window.__opened = []; window.__tab = null; window.__rec = { writes: 0, writeTexts: 0, beforeAnswer: null, text: null, afterAnswerWriteText: null, exec: 0 };
    var cb = navigator.clipboard;
    if (mode === 'plain') { window.ClipboardItem = undefined; } else { window.ClipboardItem = function (o) { this.o = o; }; }
    cb.write = function (items) {
      window.__rec.writes++; window.__rec.beforeAnswer = !window.__answered;
      if (mode === 'refuse') { return Promise.reject(new Error('NotAllowedError')); }
      return Promise.resolve(items[0].o['text/plain']).then(function (b) { return b.text(); }).then(function (t) { window.__rec.text = t; });
    };
    cb.writeText = (mode === 'refuse') ? undefined : function (t) { window.__rec.writeTexts++; window.__rec.afterAnswerWriteText = !!window.__answered; window.__rec.text = t; return Promise.resolve(); };
    document.execCommand = function () { window.__rec.exec++; return mode !== 'refuse'; };
    return 1;
  };
  return 1;
})()
'@
        Invoke-WcJs $standins | Out-Null
        $click = 'document.getElementById(''po-copy'').click(); 1'
        $status = 'document.getElementById(''po-status'').textContent'
        $read = '({ rec: window.__rec, st: ' + $status + ', how: window.ClipPostPage.state.lastCopyHow, copied: window.ClipPostPage.state.lastCopy })'
        $tipJs = '(document.getElementById(''po-status'').getAttribute(''title'') || document.getElementById(''po-status'').getAttribute(''aria-description'') || '''')'

        Check 'Edge as today: with the clipboard present, Copy caption is written through the clipboard and says Caption copied.' {
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs $click | Out-Null; Start-Sleep -Milliseconds 1500
            $o = Invoke-WcJs $read; Test-WcSame $o.st 'Caption copied.' 'status'; Test-WcSame $o.how 'clipboard' 'how'
            if (-not $o.copied) { throw 'the server made no caption' }; Test-WcSame $o.rec.text $o.copied 'the text the clipboard got'
        }
        Check 'the write is STARTED inside the click, before the server has answered, and gets its text from a promise the answer fulfils (what Safari needs); exactly one write' {
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs $click | Out-Null; Start-Sleep -Milliseconds 1500
            $o = Invoke-WcJs $read; Test-WcSame $o.rec.writes 1 'writes'; Test-WcSame $o.rec.beforeAnswer $true 'started before the server answered'
            Test-WcSame $o.rec.writeTexts 0 'writeText (the old after-the-fetch way) was not also used'; Test-WcSame $o.rec.text $o.copied 'the promised text arrived'
        }
        Check 'a browser without ClipboardItem keeps today''s way: the server answers first, then writeText, then the status says Caption copied.' {
            Invoke-WcJs "__arm('plain')" | Out-Null; Invoke-WcJs $click | Out-Null; Start-Sleep -Milliseconds 1500
            $o = Invoke-WcJs $read; Test-WcSame $o.rec.writes 0 'write not used'; Test-WcSame $o.rec.writeTexts 1 'writeText'; Test-WcSame $o.rec.afterAnswerWriteText $true 'after the answer'
            Test-WcSame $o.st 'Caption copied.' 'status'; Test-WcSame $o.how 'clipboard' 'how'; Test-WcSame $o.rec.text $o.copied 'text'
        }
        Check 'when the clipboard refuses, the plain copy is tried, and when that refuses too the caption box is selected and the words name the key: today''s both-keys words while the server sends no Can.CopyKey (the server sends Ctrl+C on this PC since JOIN 3: that is checked, then taken away to see the words without it)' {
            Test-WcSame (Invoke-WcJs 'String(window.ClipPostPage.state.data.Can.CopyKey)') $(if ($IsMacOS) { 'Cmd+C' } else { 'Ctrl+C' }) 'the key the server sends (Post-Queue-Model.ps1 Get-PostCapability)'
            Invoke-WcJs 'delete window.ClipPostPage.state.data.Can.CopyKey; 1' | Out-Null
            Invoke-WcJs "__arm('refuse')" | Out-Null; Invoke-WcJs $click | Out-Null; Start-Sleep -Milliseconds 1500
            $o = Invoke-WcJs $read; Test-WcSame $o.rec.exec 1 'plain copy tried'; Test-WcSame $o.how 'none' 'how'
            Test-WcSame $o.st 'Not copied: press Ctrl+C to copy it.' 'status'
            Test-WcSame (Invoke-WcJs $tipJs) 'The browser would not copy the caption. The caption box is selected: press Ctrl+C (Cmd+C on a Mac).' 'tip'
        }
        Check 'the key word comes from the server: with Can.CopyKey = Cmd+C (what a Mac server will send) the words say Cmd+C and not Ctrl+C; with Ctrl+C they say Ctrl+C' {
            Invoke-WcJs 'window.ClipPostPage.state.data.Can.CopyKey = ''Cmd+C''; 1' | Out-Null
            Invoke-WcJs "__arm('refuse')" | Out-Null; Invoke-WcJs $click | Out-Null; Start-Sleep -Milliseconds 1500
            $o = Invoke-WcJs $read; Test-WcSame $o.st 'Not copied: press Cmd+C to copy it.' 'status on a Mac'
            Test-WcSame (Invoke-WcJs $tipJs) 'The browser would not copy the caption. The caption box is selected: press Cmd+C.' 'tip on a Mac'
            Invoke-WcJs 'window.ClipPostPage.state.data.Can.CopyKey = ''Ctrl+C''; 1' | Out-Null
            Invoke-WcJs "__arm('refuse')" | Out-Null; Invoke-WcJs $click | Out-Null; Start-Sleep -Milliseconds 1500
            Test-WcSame (Invoke-WcJs $read).st 'Not copied: press Ctrl+C to copy it.' 'status on Windows'
            Invoke-WcJs 'delete window.ClipPostPage.state.data.Can.CopyKey; 1' | Out-Null
        }
        Check 'Post to TikTok with Post for me off (press, then press again to confirm) starts its clipboard write in the click too and copies the made caption; the window it would open is recorded, not opened' {
            # the scratch clip is "Not checked": Post it anyway (press twice; written in the scratch folder's history), then the caption counts as edited so the press posts at once
            Invoke-WcJs 'window.ClipPostPage.state.cur.Gate.Ok || (document.getElementById(''po-anyway'').click(), document.getElementById(''po-anyway'').click()); 1' | Out-Null; Start-Sleep -Milliseconds 2500
            Invoke-WcJs 'window.ClipPostPage.state.dirty = true; 1' | Out-Null
            Invoke-WcJs "__arm('defer')" | Out-Null
            Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
            $s1 = Invoke-WcJs $status
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 2500
            $o = Invoke-WcJs $read
            if ($o.rec.writes -ne 1) { throw "after the second press: $($o.rec.writes) clipboard writes (first status '$s1', now '$($o.st)')" }
            Test-WcSame $o.rec.beforeAnswer $true 'started before the server answered'; if (-not $o.rec.text) { throw 'no text reached the clipboard' }
            if ($o.st -notmatch '^Caption copied\. Drag the file in') { throw "status: $($o.st)" }
        }
        Check 'Post by hand with Can.OpenEarly missing (Edge on Windows, today): NOTHING opens in the click; after the answer ONE window.open(upload page, _blank, noopener,noreferrer), exactly as before' {
            Invoke-WcJs "window.__forceUrl = 'https://upload.example.test/tiktok'; window.__early = false; window.ClipPostPage.state.dirty = true; 1" | Out-Null
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null
            Test-WcSame (Invoke-WcJs 'window.__opened.length') 0 'windows opened in the click'
            Start-Sleep -Milliseconds 2500
            $o = Invoke-WcJs '({ n: window.__opened.length, a: window.__opened.length ? window.__opened[0].args.join(''|'') : '''', after: window.__opened.length ? !window.__opened[0].beforeAnswer : null })'
            Test-WcSame $o.n 1 'windows opened'; Test-WcSame $o.a 'https://upload.example.test/tiktok|_blank|noopener,noreferrer' 'open arguments'; Test-WcSame $o.after $true 'opened after the answer'
            Invoke-WcJs "window.__forceUrl = ''; window.__early = false; window.ClipPostPage.state.data.Can.OpenEarly = false; 1" | Out-Null
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'window.ClipPostPage.state.dirty = true; document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 2500
            Test-WcSame (Invoke-WcJs 'window.__opened.length') 0 'OpenEarly false and no upload page: nothing opens at all'
            Invoke-WcJs 'window.__early = true; 1' | Out-Null
        }
        Check 'Post by hand when the server names no upload page: the blank window opened in the click is closed again (today nothing opens), and the caption is still copied' {
            Invoke-WcJs 'window.ClipPostPage.state.dirty = true; 1' | Out-Null
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 2500
            $o = Invoke-WcJs '({ n: window.__opened.length, closed: window.__tab.closed, nav: window.__tab.navigatedTo, st: document.getElementById(''po-status'').textContent })'
            Test-WcSame $o.n 1 'windows opened'; Test-WcSame $o.closed $true 'closed'; Test-WcSame $o.nav $null 'navigated'
            if ($o.st -notmatch '^Caption copied\. Drag the file in') { throw "status: $($o.st)" }
            Invoke-WcJs "window.__forceUrl = 'https://upload.example.test/tiktok'; 1" | Out-Null
        }
        Check 'Post by hand opens a BLANK window inside the click (before the server answers, once, no noopener so there is a handle), cuts its opener, and sets its address to the upload page when the answer comes; no second window' {
            Invoke-WcJs 'window.ClipPostPage.state.data.Can.OpenEarly = true; 1' | Out-Null
            Invoke-WcJs 'window.ClipPostPage.state.dirty = true; 1' | Out-Null
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null
            $inClick = Invoke-WcJs '({ n: window.__opened.length, args: window.__opened.length ? window.__opened[0].args.join(''|'') : '''', before: window.__opened.length ? window.__opened[0].beforeAnswer : null, nav: window.__tab ? window.__tab.navigatedTo : ''none'' })'
            Test-WcSame $inClick.n 1 'windows opened synchronously in the click'; Test-WcSame $inClick.args '|_blank' 'open arguments (blank address, no noopener)'; Test-WcSame $inClick.before $true 'opened before the server answered'
            Start-Sleep -Milliseconds 2500
            $o = Invoke-WcJs '({ n: window.__opened.length, opener: window.__tab.opener, nav: window.__tab.navigatedTo, closed: window.__tab.closed, up: window.ClipPostPage.state.lastManual.UploadUrl })'
            Test-WcSame $o.n 1 'windows opened in all'; Test-WcSame $o.opener $null 'opener cut'; Test-WcSame $o.closed $false 'window kept'
            if (-not $o.up) { throw 'the server sent no UploadUrl' }; Test-WcSame $o.nav $o.up 'the address set on the window'
        }
        Check 'when the browser refuses the blank window (null), the upload page is opened after the answer the old way: noopener,noreferrer, once' {
            Invoke-WcJs 'window.ClipPostPage.state.data.Can.OpenEarly = true; 1' | Out-Null
            Invoke-WcJs "window.__openMode = 'blocked'; 1" | Out-Null; Invoke-WcJs 'window.ClipPostPage.state.dirty = true; 1' | Out-Null
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 2500
            $o = Invoke-WcJs '({ n: window.__opened.length, a0: window.__opened[0].args.join(''|''), a1: window.__opened.length > 1 ? window.__opened[1].args.join(''|'') : '''', up: window.ClipPostPage.state.lastManual.UploadUrl, st: document.getElementById(''po-status'').textContent })'
            Test-WcSame $o.n 2 'open calls (the blank try, then the old way)'; Test-WcSame $o.a0 '|_blank' 'first call'; Test-WcSame $o.a1 ($o.up + '|_blank|noopener,noreferrer') 'second call'
            if ($o.st -notmatch '^Caption copied\. Drag the file in') { throw "status: $($o.st)" }
            Invoke-WcJs "window.__openMode = 'fake'; 1" | Out-Null
        }
        Check 'when the server refuses the hand-post (an error answer), the blank window is closed and never given an address, and the words show' {
            Invoke-WcJs 'window.ClipPostPage.state.data.Can.OpenEarly = true; 1' | Out-Null
            Invoke-WcJs 'window.ClipPostPage.state.dirty = true; window.ClipPostPage.state.cur = Object.assign({}, window.ClipPostPage.state.cur, { Name: ''no-such-clip.mp4'' }); 1' | Out-Null
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 800
            Invoke-WcJs "__arm('defer')" | Out-Null; Invoke-WcJs 'document.getElementById(''po-post'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 2500
            $o = Invoke-WcJs '({ n: window.__opened.length, closed: window.__tab ? window.__tab.closed : null, nav: window.__tab ? window.__tab.navigatedTo : ''none'', st: document.getElementById(''po-status'').textContent })'
            Test-WcSame $o.n 1 'windows opened'; Test-WcSame $o.closed $true 'blank window closed'; Test-WcSame $o.nav $null 'never navigated'
            if ($o.st -notmatch 'Not a clip in the post queue') { throw "status: $($o.st)" }
        }
        Check 'a server that answers the copy request with an error shows its words, and nothing is claimed copied' {
            Invoke-WcJs "__arm('defer')" | Out-Null
            Invoke-WcJs 'window.ClipPostPage.state.cur = Object.assign({}, window.ClipPostPage.state.cur, { Name: ''no-such-clip.mp4'' }); document.getElementById(''po-copy'').click(); 1' | Out-Null; Start-Sleep -Milliseconds 1500
            $o = Invoke-WcJs $read; if ($o.st -eq 'Caption copied.') { throw 'it said copied after an error' }; if ($o.st -notmatch 'Not a clip in the post queue') { throw "status: $($o.st)" }
        }
    } catch { Check 'the Copy-caption page run could start' { throw $_.Exception.Message } }
    finally {
        if ($script:wcE) { try { Stop-WebEdge $script:wcE } catch { } }
        Stop-WcServer $srv
        foreach ($k in $envNames) { [Environment]::SetEnvironmentVariable($k, $envWas[$k]) }
    }
}
try { Remove-Item -LiteralPath $wcTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
if ($wcAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
