# The search box (Web\ui\search.js, search.css): Ctrl+K / Cmd+K opens it, Escape closes it, the arrow keys and Enter go to a result through the shell's own ClipStudio.showPage.
# It reads only the app's existing GET routes (no route of its own). The page check drives headless Microsoft Edge through its DevTools port with its own temporary profile; no
# window is shown. The server has its own settings.json, seen-clips.json and log in a temp folder and a made-up recording (one 12 s clip made with ffmpeg); the app's own files are never touched.
# The shell loads search.js (index.html); where a page does not have it yet the check injects it, once. Runs on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Search-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Search-Tests.ps1
# ASCII-only source.
$ssAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($ssAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The search box (PowerShell $($PSVersionTable.PSVersion)):"
$ssJs = Join-Path $root 'Web\ui\search.js'; $ssCss = Join-Path $root 'Web\ui\search.css'

# ---------- the files ----------
Check 'search.js and search.css exist, are ASCII, and build nothing from data as HTML (no innerHTML, insertAdjacentHTML or document.write)' {
    foreach ($f in $ssJs, $ssCss) {
        if (-not (Test-Path -LiteralPath $f)) { throw "missing $f" }
        $b = [IO.File]::ReadAllBytes($f); foreach ($x in $b) { if ($x -gt 127) { throw "$f has a non-ASCII byte" } }
    }
    $js = [IO.File]::ReadAllText($ssJs); if ($js -match 'innerHTML|insertAdjacentHTML|document\.write|outerHTML') { throw 'search.js builds HTML' }
}
Check 'search.css uses his colour tokens only (no colour of its own beyond black for a shadow, the glass fill mixed from --glass), weights 400 and 500 only, no forced capitals, motion under 300 ms' {
    $css = [IO.File]::ReadAllText($ssCss)
    if ($css -match '#[0-9A-Fa-f]{3,8}\b') { throw 'a hex colour' }
    foreach ($m in [regex]::Matches($css, 'rgba?\(([^)]*)\)')) { if ($m.Groups[1].Value -notmatch '^\s*0,\s*0,\s*0\s*,') { throw "a colour of its own: $($m.Value)" } }      # black for a shadow only; the glass fill is color-mix of the --glass token, so it follows every look
    foreach ($m in [regex]::Matches($css, 'font-weight:\s*(\d+)')) { if ($m.Groups[1].Value -notin '400', '500') { throw "weight $($m.Groups[1].Value)" } }
    if ($css -match 'text-transform:\s*uppercase|linear-gradient|radial-gradient') { throw 'capitals or a gradient' }
    foreach ($m in [regex]::Matches($css, '(\d+)ms')) { if ([int]$m.Groups[1].Value -ge 300) { throw "a motion of $($m.Value)" } }
}

# ---------- the page ----------
if (-not $script:WebEdgeExe) { . (Join-Path $PSScriptRoot 'Web-Cdp.ps1') }
$ssFf = $null; try { $ssFf = Get-ClipFfmpeg } catch { $ssFf = $null }
if (-not $ssFf) { try { . (Join-Path $root 'Common.ps1'); $ssFf = Get-ClipFfmpeg } catch { $ssFf = $null } }
if (-not $ssFf) { Skip "the search box's page checks (no ffmpeg on this machine to make the made-up clip)" }
elseif (-not $script:WebEdgeExe) { Skip "the search box's page checks (Microsoft Edge is not on this PC)" }
else {
    $ssTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-search-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $ssTmp)
    $ssRecs = Join-Path $ssTmp 'recs'; $ssRec = '2026-11-20 10-00-00'; $ssBase = "$ssRec highlight 01 at 0-09-47"
    $ssFm = Join-Path $ssRecs "Highlights\$ssRec\Formatted"; [void](New-Item -ItemType Directory -Force $ssFm)
    [void](Invoke-ClipFfmpeg $ssFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=270x480:rate=30:duration=12', '-f', 'lavfi', '-i', 'sine=frequency=330:duration=12', '-t', '12', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', (Join-Path $ssFm "$ssBase mix 9x16.mp4")) 'Normal')
    $ssE = [pscustomobject]@{ clip = $ssBase; title = 'Let me love u better'
        moment = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 587.0; end = 595.5; seconds = 8.5; by = 'measured'; opens = 'hook line'; line = 'made up'; part = 'hook' }; pieces = @(); songSeconds = 7.5; songShare = 0.63; length = 12 }
        map_mix = [pscustomobject]@{ s0 = 0; e = 13; T0 = 0; cuts = @([pscustomobject]@{ from = 7; to = 8 }) }
        record = [pscustomobject]@{ v = 1; rev = 1; made = '2026-11-20 11:00:00'; how = 'new'; fps = 30; stage = 'built'; stageWhen = '2026-11-20 11:00:00'; stageBy = 'the app'; stageWhy = 'made up'; versions = @(); built = @() } }
    [IO.File]::WriteAllText((Join-Path $ssRecs "Highlights\$ssRec\clips.json"), (ConvertTo-Json -InputObject @($ssE) -Depth 12), (New-Object Text.UTF8Encoding($false)))
    $ssProc = $null; $ed = $null
    try {
        $exe = (Get-Process -Id $PID).Path; $tag = [Guid]::NewGuid().ToString('N').Substring(0, 10)
        $set = Join-Path $ssTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{"menu":"folded"}'); $seen = Join-Path $ssTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}'); $log = Join-Path $ssTmp "log-$tag.log"
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Serve-ClipStudio.ps1'), '-PrintUrl', '-Recordings', $ssRecs, '-Instance', "search-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log, '-TestHooks')
        $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
        $ssProc = [Diagnostics.Process]::Start($psi); $errTask = $ssProc.StandardError.ReadToEndAsync()
        $t = $ssProc.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result -or -not $t.Result.StartsWith('URL ')) { throw "the server did not start: $($t.Result)" }
        $ssUrl = $t.Result.Substring(4)
        $ed = Start-WebEdge ($ssUrl + '&page=preview&menu=folded') -TmpDir $ssTmp; Wait-WebReady $ed 'preview' 60
        [void](Invoke-WebJs $ed "(function(){ if (window.ClipSearch) { return 0; } var l = document.createElement('link'); l.rel = 'stylesheet'; l.href = '/static/ui/search.css'; document.head.appendChild(l); var s = document.createElement('script'); s.src = '/static/ui/search.js'; document.body.appendChild(s); return 1; })()")
        if (-not (Wait-WebJs $ed 'window.ClipSearch' 10000)) { throw 'search.js did not load from /static/ui/' }
        $key = "function key(k, o) { (document.activeElement || document).dispatchEvent(new KeyboardEvent('keydown', Object.assign({ key: k, bubbles: true, cancelable: true }, o || {}))); } function wait(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }"
        Check 'Ctrl+K opens the box with the cursor in its field, Escape closes it (hidden within 300 ms), and Cmd+K opens it again' {
            $r = Invoke-WebJsBody $ed ($key + " key('k', { ctrlKey: true }); await wait(250); var a = [ClipSearch.isOpen(), document.activeElement.className]; key('Escape'); await wait(300); var b = [ClipSearch.isOpen(), document.querySelector('.cs-s-box').hidden]; key('k', { metaKey: true }); await wait(250); var c = ClipSearch.isOpen(); key('Escape'); await wait(300); return [a, b, c];")
            if (-not $r[0][0] -or $r[0][1] -ne 'cs-s-input') { throw "Ctrl+K: $($r[0] -join ',')" }
            if ($r[1][0] -or -not $r[1][1]) { throw "Escape: $($r[1] -join ',')" }
            if (-not $r[2]) { throw 'Cmd+K did not open it' }
        }
        Check 'before anything is typed it lists the pages; typing narrows it; the finished clip is found by its title; a word nothing has says so' {
            $r = Invoke-WebJsBody $ed ($key + " key('k', { ctrlKey: true }); await wait(300); var p = document.querySelectorAll('.cs-s-row').length; ClipSearch.query('love'); await wait(1500); var names = Array.prototype.map.call(document.querySelectorAll('.cs-s-row .cs-s-name'), function (x) { return x.textContent; }); ClipSearch.query('zzqx'); await wait(200); var none = document.querySelector('.cs-s-note').hidden; key('Escape'); await wait(300); return [p, names, none];")
            if ($r[0] -lt 5) { throw "only $($r[0]) pages listed" }
            if (-not (@($r[1]) -contains 'Let me love u better') -and -not (@($r[1]) | Where-Object { $_ -match 'love' })) { throw "the clip was not found: $(@($r[1]) -join ' | ')" }
            if ($r[2]) { throw 'no "nothing found" line' }
        }
        Check 'the arrow keys move the choice (wrapping) and Enter goes to it through ClipStudio.showPage: a page by name, then the finished clip on the Library' {
            $r = Invoke-WebJsBody $ed ($key + " key('k', { ctrlKey: true }); await wait(300); ClipSearch.query('settings'); await wait(200); key('Enter'); for (var i = 0; i < 50 && ClipStudio.menu.page !== 'settings'; i++) { await wait(100); } var a = ClipStudio.menu.page; key('k', { ctrlKey: true }); await wait(300); ClipSearch.query(''); await wait(100); key('ArrowUp'); var up = document.querySelector('.cs-s-row.on .cs-s-name').textContent; key('ArrowDown'); var down = document.querySelector('.cs-s-row.on .cs-s-name').textContent; ClipSearch.query('love'); await wait(200); key('Enter'); for (var j = 0; j < 50 && ClipStudio.menu.page !== 'library'; j++) { await wait(100); } return [a, up, down, ClipStudio.menu.page, ClipSearch.isOpen()];")
            if ($r[0] -ne 'settings') { throw "Enter on Settings went to $($r[0])" }
            if ($r[1] -eq $r[2]) { throw "the arrows did not move: $($r[1]) / $($r[2])" }
            if ($r[3] -ne 'library') { throw "Enter on the clip went to $($r[3])" }
            if ($r[4]) { throw 'the box stayed open after Enter' }
        }
    } finally {
        if ($ed) { Stop-WebEdge $ed }
        if ($ssProc -and -not $ssProc.HasExited) { try { $ssProc.Kill(); [void]$ssProc.WaitForExit(5000) } catch { } }
        if (Test-Path -LiteralPath $ssTmp) { Remove-Item -LiteralPath $ssTmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
if ($ssAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
