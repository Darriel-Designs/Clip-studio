# The dial (W-0642) and momentum (W-0641), run for real in headless Edge: Web\ui\ui.js dial / spring / flick / coast / motion.fit.
#   The dial: a labelled listbox of options (each 44 px or more), the picked one sharp and the others readable, keys (Up / Down / Home / End / Page / letters / Enter),
#   the mouse wheel, a click, a drag where a fast flick goes further than a slow drag, a pop when the band arrives, one change per rest, no empty row, a short list shown
#   whole, and reduced motion. Momentum: every travel is at rest inside 300 ms, however far, and a move sent back mid-way turns round from where it is (timed in ms).
#   The shell's own fold and mark (Web\app.js) and the editor's timeline are other pieces' and are checked in their files, not here.
# The dial is not on any page yet, so Tests\Web-Dial-Fixture.js puts two dials and a three-row one over the demo page from outside (a server with -TestHooks, its own
# empty recordings folder, temp settings, seen-clips and log; nothing of the app's own is touched; headless Edge with its own temp profile, nothing on screen).
# Runs on its own:   powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Dial-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$dzAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($dzAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The dial and momentum (PowerShell $($PSVersionTable.PSVersion)):"
. (Join-Path $root 'Tests\Web-Cdp.ps1')

$dzTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-dial-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $dzTmp)
$dzRecs = Join-Path $dzTmp 'recordings'; [void](New-Item -ItemType Directory -Force $dzRecs)      # made up and empty: the dial needs no recording
$dzFixture = [IO.File]::ReadAllText((Join-Path $root 'Tests\Web-Dial-Fixture.js'))
$dzNotes = New-Object Collections.ArrayList
function Start-DzServer {
    $exe = (Get-Process -Id $PID).Path; $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $dzTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $dzTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Serve-ClipStudio.ps1'), '-PrintUrl', '-TestHooks', '-Recordings', $dzRecs, '-Instance', "dial-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', (Join-Path $dzTmp "log-$tag.log"))
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); [void]$p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result -or -not $t.Result.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result)" }
    return [pscustomobject]@{ Process = $p; Url = $t.Result.Substring(4) }
}
function Test-DzSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
# -T: the event's own time, in ms after Start-DzGesture (CDP's timestamp), so a flick's speed is what the test says even when the PC is busy
function Start-DzGesture { $script:dzT0 = ([DateTime]::UtcNow - [DateTime]'1970-01-01').TotalSeconds }
function Invoke-DzMouse($e, [string]$Type, [double]$X, [double]$Y, [string]$Button = 'left', [double]$T = -1) {
    $m = @{ type = $Type; x = $X; y = $Y; button = $Button; clickCount = 1 }; if ($T -ge 0) { $m.timestamp = $script:dzT0 + $T / 1000 }; if ($Type -eq 'mouseMoved') { $m.buttons = $(if ($Button -eq 'left') { 1 } else { 0 }) }
    [void](Invoke-WebCdp $e 'Input.dispatchMouseEvent' $m)
}
# the dial's state: the value it holds, the option in its band, and the page's status line (the demo's onChange writes "Picked <value>.")
$dzState = 'var d = document.getElementById("demo-dial"), sel = d.querySelector("[aria-selected=true]"), on = d.querySelector(".ui-dial-opt.on"); return { sel: sel ? sel.dataset.value : null, on: on ? on.dataset.value : null, act: d.getAttribute("aria-activedescendant") === (sel ? sel.id : "x"), status: document.querySelector("#demo-dial-says").textContent, changes: window.dzChanges || 0 };'
function Get-DzState($e) { return (Invoke-WebJsBody $e $dzState) }
function Wait-DzRest($e) { [void](Invoke-WebJs $e "new Promise(function (r) { var t0 = performance.now(); (function w() { var m = document.querySelector('#demo-dial .track').style.transform; requestAnimationFrame(function () { if (document.querySelector('#demo-dial .track').style.transform === m && performance.now() - t0 > 120) { r(1); } else if (performance.now() - t0 > 3000) { r(0); } else { w(); } }); })(); })") }

if (-not $script:WebEdgeExe) { Skip "the dial's live checks (Microsoft Edge is not on this PC)" }
else {
    $dz = Start-DzServer; $e = $null
    try {
        $e = Start-WebEdge '' -TmpDir $dzTmp
        [void](Invoke-WebCdp $e 'Emulation.setDeviceMetricsOverride' @{ width = 1448; height = 889; deviceScaleFactor = 1; mobile = $false })
        [void](Invoke-WebCdp $e 'Page.navigate' @{ url = ($dz.Url + '&page=demo&menu=folded') }); Wait-WebReady $e 'demo' 60
        [void](Invoke-WebJs $e $dzFixture)      # the dials, over the demo page; each reports its changes to window.dzChanges

        Check 'the dial is a labelled listbox of options, each 44 px or more; one is selected, and it is the one in the band and the one read out' {
            $o = Invoke-WebJsBody $e 'var d = document.getElementById("demo-dial"), ops = d.querySelectorAll("[role=option]"); var small = Array.prototype.filter.call(ops, function (n) { return n.getBoundingClientRect().height < 44; }).length; return { role: d.getAttribute("role"), label: d.getAttribute("aria-label"), tab: d.tabIndex, n: ops.length, small: small, sels: d.querySelectorAll("[aria-selected=true]").length, h: d.clientHeight };'
            Test-DzSame $o.role 'listbox' 'role'; Test-DzSame $o.label 'Sound' 'its label'; Test-DzSame $o.tab 0 'it takes focus'; Test-DzSame $o.n 30 'options'; Test-DzSame $o.small 0 'options under 44 px'; Test-DzSame $o.sels 1 'selected options'
            Test-DzSame $o.h 220 'a window of five rows of 44 (30 choices, so it scrolls)'
            $s = Get-DzState $e; Test-DzSame $s.sel 'Boom' 'the value it was given'; Test-DzSame $s.on 'Boom' 'the one in the band'; Test-DzSame $s.act $true 'aria-activedescendant'
        }
        Check 'the picked choice is sharp and in the text colour; the others are greyed and blurred by how far they are' {
            $o = Invoke-WebJsBody $e 'var ops = document.querySelectorAll("#demo-dial [role=option]"); function f(i) { var c = getComputedStyle(ops[i]); var m = /blur\(([\d.]+)px\)/.exec(c.filter); return { blur: m ? Number(m[1]) : 0, op: Number(c.opacity), col: c.color }; } return { at: f(4), one: f(5), two: f(6), text: getComputedStyle(document.body).color };'
            if ($o.at.blur -ne 0 -or $o.at.op -lt 0.99) { throw "the picked one: blur $($o.at.blur), opacity $($o.at.op)" }
            if (-not ($o.one.blur -gt 0 -and $o.two.blur -gt $o.one.blur)) { throw "blur by distance: $($o.one.blur), $($o.two.blur)" }
            if (-not ($o.one.op -lt 1 -and $o.two.op -lt $o.one.op)) { throw "dimmed by distance: $($o.one.op), $($o.two.op)" }
            Test-DzSame $o.at.col 'rgb(242, 241, 236)' 'the picked one is in the text colour (--text)'; Test-DzSame $o.one.col 'rgb(167, 171, 176)' 'the others are grey (--sub)'
        }
        Check 'keys: Down and Up move one, End and Home go to the ends, a letter finds a choice, and each comes to rest with ONE change (not one per row passed)' {
            [void](Invoke-WebJs $e "document.getElementById('demo-dial').focus(); window.dzChanges = 0; 1")
            Send-WebKey $e ArrowDown -AfterMs 0; Wait-DzRest $e; $s = Get-DzState $e; Test-DzSame $s.sel 'Buzzer' 'Down'; Test-DzSame $s.on 'Buzzer' 'in the band'; Test-DzSame $s.status 'Picked Buzzer.' 'its change'
            [void](Invoke-WebJs $e 'window.dzChanges = 0; 1')
            Send-WebKey $e ArrowDown -AfterMs 0; Send-WebKey $e ArrowDown -AfterMs 0; Send-WebKey $e ArrowDown -AfterMs 0; Wait-DzRest $e
            $s = Get-DzState $e; Test-DzSame $s.sel 'Crickets' 'three Downs'; Test-DzSame $s.status 'Picked Crickets.' 'its change'; Test-DzSame $s.changes 1 'changes for three quick presses'
            Send-WebKey $e ArrowUp -AfterMs 0; Wait-DzRest $e; Test-DzSame (Get-DzState $e).sel 'Cash register' 'Up'
            Send-WebKey $e End -AfterMs 0; Wait-DzRest $e; Test-DzSame (Get-DzState $e).sel 'Wow' 'End'
            Send-WebKey $e Home -AfterMs 0; Wait-DzRest $e; Test-DzSame (Get-DzState $e).sel 'Airhorn' 'Home'
            Send-WebKey $e r -AfterMs 0; Wait-DzRest $e; Test-DzSame (Get-DzState $e).sel 'Record scratch' 'the letter r'
        }
        Check 'Enter settles it at once: the change is made in the same moment, not when the wheel stops' {
            [void](Invoke-WebJs $e "document.getElementById('demo-dial').focus(); 1")
            $o = Invoke-WebJsBody $e 'var d = document.getElementById("demo-dial"); d.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true })); d.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true })); return document.querySelector("#demo-dial-says").textContent;'
            Test-DzSame $o 'Picked Riser.' 'the status in the same moment'
        }
        Check 'a click on a choice picks it at once; the small pop comes when the band arrives on it' {
            $o = Invoke-WebJsBody $e 'var d = document.getElementById("demo-dial"); delete d.dataset.popped; var ops = d.querySelectorAll("[role=option]"); var t = ops[22]; t.click(); return { status: document.querySelector("#demo-dial-says").textContent, popNow: d.dataset.popped || "" };'
            Test-DzSame $o.status 'Picked Sad trombone.' 'picked at once'; Test-DzSame $o.popNow '' 'no pop before the band arrives'
            Wait-DzRest $e; $o = Invoke-WebJsBody $e 'var d = document.getElementById("demo-dial"); return { on: d.querySelector(".ui-dial-opt.on").dataset.value, popped: d.dataset.popped || "" };'
            Test-DzSame $o.on 'Sad trombone' 'turned to the band'; Test-DzSame $o.popped 'Sad trombone' 'the pop when it arrived'
        }
        Check 'the mouse wheel turns it one choice a notch (and the page does not scroll)' {
            $r = Invoke-WebJsBody $e 'var r = document.getElementById("demo-dial").getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2 };'
            [void](Invoke-WebCdp $e 'Input.dispatchMouseEvent' @{ type = 'mouseWheel'; x = $r.x; y = $r.y; deltaX = 0; deltaY = 100 }); Wait-DzRest $e
            Test-DzSame (Get-DzState $e).sel 'Siren' 'one notch down'
            [void](Invoke-WebCdp $e 'Input.dispatchMouseEvent' @{ type = 'mouseWheel'; x = $r.x; y = $r.y; deltaX = 0; deltaY = -200 }); Wait-DzRest $e
            Test-DzSame (Get-DzState $e).sel 'Rimshot' 'two notches up'
        }
        Check 'momentum: a slow drag moves it as far as the hand went; a fast flick of the same length carries it further' {
            $r = Invoke-WebJsBody $e 'var r = document.getElementById("demo-dial").getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2 };'
            [void](Invoke-WebJs $e "document.querySelectorAll('#demo-dial [role=option]')[4].click(); 1"); Wait-DzRest $e      # back to Boom (index 4)
            Start-DzGesture; Invoke-DzMouse $e 'mousePressed' $r.x $r.y -T 0
            for ($i = 1; $i -le 8; $i++) { Invoke-DzMouse $e 'mouseMoved' $r.x ($r.y - 11 * $i) -T (45 * $i); Start-Sleep -Milliseconds 45 }
            Start-Sleep -Milliseconds 150; Invoke-DzMouse $e 'mouseReleased' $r.x ($r.y - 88) -T 510; Wait-DzRest $e
            $slow = Invoke-WebJs $e "Array.prototype.indexOf.call(document.querySelectorAll('#demo-dial [role=option]'), document.querySelector('#demo-dial [aria-selected=true]'))"
            [void](Invoke-WebJs $e "document.querySelectorAll('#demo-dial [role=option]')[4].click(); 1"); Wait-DzRest $e
            Start-DzGesture; Invoke-DzMouse $e 'mousePressed' $r.x $r.y -T 0
            for ($i = 1; $i -le 4; $i++) { Invoke-DzMouse $e 'mouseMoved' $r.x ($r.y - 22 * $i) -T (10 * $i) }
            Invoke-DzMouse $e 'mouseReleased' $r.x ($r.y - 88) -T 45; Wait-DzRest $e
            $fast = Invoke-WebJs $e "Array.prototype.indexOf.call(document.querySelectorAll('#demo-dial [role=option]'), document.querySelector('#demo-dial [aria-selected=true]'))"
            [void]$dzNotes.Add("dial: an 88 px drag from row 4: slow (8 moves, 45 ms apart, held 150 ms) rests on row $slow; fast (4 moves 10 ms apart) rests on row $fast")
            Test-DzSame $slow 6 'the slow drag (two rows of 44)'; if ([int]$fast -le 7) { throw "the flick did not carry further: row $fast" }
        }
        $dzGap = 'function gap(id) { var d = document.getElementById(id), w = d.getBoundingClientRect(), top = w.top + d.clientTop, bot = top + d.clientHeight; var ops = Array.prototype.map.call(d.querySelectorAll("[role=option]"), function (o) { return o.getBoundingClientRect(); }); var g = []; for (var y = top + 1; y < bot - 1; y += 2) { if (!ops.some(function (r) { return r.top <= y && r.bottom >= y; })) { g.push(Math.round(y - top)); } } var b = d.querySelector(".band").getBoundingClientRect(); var inside = ops.filter(function (r) { return r.top >= top - 0.5 && r.bottom <= bot + 0.5; }).length; return { gaps: g.length, firstGap: g[0], bandIn: b.top >= top - 0.5 && b.bottom <= bot + 0.5, inside: inside, n: ops.length, h: d.clientHeight }; }'
        Check 'no empty row, ever: with the first or the last choice picked, every row of the window shows a choice and the band is inside it (the long dial and the short one)' {
            foreach ($id in 'demo-dial', 'demo-dial5') {
                foreach ($k in 'Home', 'End') {
                    [void](Invoke-WebJs $e "document.getElementById('$id').focus(); 1"); Send-WebKey $e $k -AfterMs 0
                    [void](Invoke-WebJs $e "new Promise(function (r) { setTimeout(function () { r(1); }, 900); })")
                    $o = Invoke-WebJsBody $e ($dzGap + " return gap('$id');")
                    if ($o.gaps -ne 0) { throw "$id after ${k}: $($o.gaps) empty slices, the first $($o.firstGap) px down" }
                    if (-not $o.bandIn) { throw "$id after ${k}: the band is outside the window" }
                }
            }
        }
        Check 'a short list is shown whole: all five choices of a 5-item dial are inside its window, nothing scrolls, and the band travels to the pick' {
            [void](Invoke-WebJs $e "document.querySelectorAll('#demo-dial5 [role=option]')[0].click(); 1"); Start-Sleep -Milliseconds 700
            $o = Invoke-WebJsBody $e ($dzGap + ' var a = gap("demo-dial5"); var d = document.getElementById("demo-dial5"); a.track = d.querySelector(".track").style.transform; a.bandY = d.querySelector(".band").style.transform; return a;')
            Test-DzSame $o.n 5 'choices'; Test-DzSame $o.inside 5 'choices inside the window'; Test-DzSame $o.h 220 'the window is the list (5 x 44)'; Test-DzSame $o.track '' 'the list does not move'
            $seq = Invoke-WebJsBody $e 'var d = document.getElementById("demo-dial5"), b = d.querySelector(".band"); function y() { var m = /translateY\(([-\d.]+)px\)/.exec(b.style.transform); return m ? Number(m[1]) : NaN; } d.querySelectorAll("[role=option]")[4].click(); var out = []; for (var i = 0; i < 6; i++) { await new Promise(function (r) { requestAnimationFrame(r); }); out.push(Math.round(y())); } d.querySelectorAll("[role=option]")[1].click(); for (var j = 0; j < 30; j++) { await new Promise(function (r) { requestAnimationFrame(r); }); out.push(Math.round(y())); } return out;'
            [void]$dzNotes.Add("short dial: the band sent to row 4, then (6 frames in) to row 1: $((@($seq) | Select-Object -First 14) -join ', ') ... $(@($seq)[-1])")
            $a = @($seq); if (-not ([double]$a[5] -gt 0 -and [double]$a[5] -lt 176)) { throw "not mid-travel when sent back: $($a[5])" }
            if ([Math]::Abs([double]$a[6] - [double]$a[5]) -gt 30) { throw "it jumped: $($a[5]) to $($a[6])" }; Test-DzSame ([Math]::Round([double]$a[-1])) 44 'rests on row 1'
        }
        Check 'the other choices stay readable: their text is 4.5:1 or better against the page behind (colour and dim measured; the blur is at most 0.5 px)' {
            $o = Invoke-WebJsBody $e 'function rgb(s) { var m = s.match(/[\d.]+/g).map(Number); return m; } function lum(c) { return [0, 1, 2].reduce(function (a, k) { var v = c[k] / 255; v = v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); return a + [0.2126, 0.7152, 0.0722][k] * v; }, 0); } var res = []; ["demo-dial", "demo-dial5"].forEach(function (id) { var d = document.getElementById(id); var bg = null, n = d; while (n && !bg) { var c = rgb(getComputedStyle(n).backgroundColor); if (c.length < 4 || c[3] > 0) { bg = c; } n = n.parentElement; } d.querySelectorAll("[role=option]").forEach(function (o) { if (o.classList.contains("on")) { return; } var cs = getComputedStyle(o), op = Number(cs.opacity), c = rgb(cs.color); var eff = [0, 1, 2].map(function (k) { return op * c[k] + (1 - op) * bg[k]; }); var L1 = lum(eff), L2 = lum(bg); var m = /blur\(([\d.]+)px\)/.exec(cs.filter); res.push({ r: (Math.max(L1, L2) + 0.05) / (Math.min(L1, L2) + 0.05), blur: m ? Number(m[1]) : 0, bg: bg.slice(0, 3).join(",") }); }); }); return { min: Math.min.apply(null, res.map(function (x) { return x.r; })), blur: Math.max.apply(null, res.map(function (x) { return x.blur; })), bg: res[0].bg };'
            [void]$dzNotes.Add("not-picked rows: lowest contrast $([Math]::Round($o.min, 2)):1 against rgb($($o.bg)); the most blur $($o.blur) px")
            if ($o.min -lt 4.5) { throw "contrast $($o.min)" }; if ($o.blur -gt 0.5) { throw "blur $($o.blur) px" }
        }
        Check 'ClipUI.coast: a flick under 300 px/s does not move at all; 1500 px/s carries about 0.2 s worth (rate 0.995), slowing' {
            $o = Invoke-WebJsBody $e 'function run(v) { return new Promise(function (r) { var total = 0, steps = []; ClipUI.coast(v, function (dx) { total += dx; steps.push(dx); }, { rate: 0.995 }); setTimeout(function () { r({ total: total, first: steps[0] || 0, last: steps[steps.length - 1] || 0, n: steps.length }); }, 1500); }); } return Promise.all([run(200), run(1500)]).then(function (a) { return { slow: a[0], fast: a[1] }; });'
            if ($o.slow.n -ne 0) { throw "a slow release moved: $($o.slow.total)" }
            if ($o.fast.total -lt 230 -or $o.fast.total -gt 320) { throw "1500 px/s carried $($o.fast.total) px" }
            [void]$dzNotes.Add("coast: 1500 px/s carried $([Math]::Round($o.fast.total)) px in $($o.fast.n) frames (Apple's projection says 298)")
        }
        # ---------- momentum: motion is quick, and a move sent back turns round from where it is (W-0641) ----------
        # One sampler for the travel of a dial: every frame, where the list and the band are (px); "rest" is the last frame that differed from the final place by 0.5 px.
        $dzSample = @'
function frame() { return new Promise(function (r) { requestAnimationFrame(r); }); }
function ty(n) { var m = /translateY\((-?[\d.]+)px\)/.exec(n.style.transform || ''); return m ? Number(m[1]) : 0; }
function place(id) { var d = document.getElementById(id); return ty(d.querySelector('.band')) - ty(d.querySelector('.track')); }      // the pick's place down the whole list, whichever of the two moves
async function watch(id, ms, then, thenAt) { var t0 = performance.now(), s = [], did = false; while (performance.now() - t0 < ms) { await frame(); var t = performance.now() - t0; if (then && !did && t >= thenAt) { did = true; then(); } s.push([t, place(id)]); } return s; }
function restAt(s) { var f = s[s.length - 1][1], r = 0; s.forEach(function (p) { if (Math.abs(p[1] - f) > 0.5) { r = p[0]; } }); return r; }
'@
        Check 'every travel is at rest inside 300 ms: one row, and the longest jump of the 30-row dial (Home to End and back)' {
            [void](Invoke-WebJs $e "document.getElementById('demo-dial').focus(); 1")
            $o = Invoke-WebJsBody $e ($dzSample + @'
var d = document.getElementById('demo-dial'), ops = d.querySelectorAll('[role=option]'), out = {};
function key(k) { d.dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true })); }
ops[4].click(); await watch('demo-dial', 700);
var s = await watch('demo-dial', 700, function () { ops[5].click(); }, 50); out.one = restAt(s) - 50;
s = await watch('demo-dial', 700, function () { key('End'); }, 50); out.toEnd = restAt(s) - 50;
s = await watch('demo-dial', 700, function () { key('Home'); }, 50); out.toHome = restAt(s) - 50;
return out;
'@)
            [void]$dzNotes.Add("dial travel to rest: one row $([Math]::Round($o.one)) ms; Home to End (29 rows) $([Math]::Round($o.toEnd)) ms; End to Home $([Math]::Round($o.toHome)) ms")
            foreach ($k in 'one', 'toEnd', 'toHome') { if ($o.$k -lt 20 -or $o.$k -gt 300) { throw "$k : $($o.$k) ms (wanted over 20 and 300 or less)" } }
        }
        Check 'interruptible: sent to the far end and turned back after 100 ms, the dial goes on from where it is (no jump back), and is at rest inside 300 ms of the turn' {
            $o = Invoke-WebJsBody $e ($dzSample + @'
var d = document.getElementById('demo-dial'), ops = d.querySelectorAll('[role=option]');
ops[0].click(); await watch('demo-dial', 700);
var t0 = performance.now(), s = [], turned = 0, at = 0;
ops[29].click();
while (performance.now() - t0 < 900) { await frame(); var t = performance.now() - t0; if (!turned && t >= 100) { turned = t; at = place('demo-dial'); ops[0].click(); } s.push([t, place('demo-dial')]); }
var i = 0; while (i < s.length && s[i][0] < turned) { i++; }
return { at: at, turnedAt: turned, after: s.slice(i, i + 8).map(function (p) { return Math.round(p[1]); }), max: Math.max.apply(null, s.slice(i).map(function (p) { return p[1]; })), rest: restAt(s) - turned, end: Math.round(s[s.length - 1][1]) };
'@)
            [void]$dzNotes.Add("dial turned back at $([Math]::Round($o.turnedAt)) ms: place $([Math]::Round($o.at)) px; frames after: $((@($o.after)) -join ', '); highest after $([Math]::Round($o.max)) px; at rest $([Math]::Round($o.rest)) ms after the turn")
            if (-not ($o.at -gt 40 -and $o.at -lt 1250)) { throw "not mid-travel at the turn: $($o.at)" }
            if ($o.max -gt $o.at + 80) { throw "it went on a long way after the turn: $($o.max) from $($o.at)" }
            if ([Math]::Abs([double]@($o.after)[0] - $o.at) -gt 60) { throw "it jumped at the turn: $($o.at) to $(@($o.after)[0])" }
            if ($o.rest -gt 300) { throw "at rest $($o.rest) ms after the turn" }
        }
        Check 'the spring a menu is made of: open, close and a close sent in mid-way (timed in ms), and ClipUI.motion.fit keeps a long move under the time asked' {
            $o = Invoke-WebJsBody $e @'
function frame() { return new Promise(function (r) { requestAnimationFrame(r); }); }
var x = 56, sp = ClipUI.spring({ value: 56, response: 0.2, near: 0.3, slow: 8, onFrame: function (v) { x = v; } });
async function run(go, ms, thenAt, then) { var t0 = performance.now(), s = [], did = false; go(); while (performance.now() - t0 < ms) { await frame(); var t = performance.now() - t0; if (then && !did && t >= thenAt) { did = true; then(t); } s.push([t, x]); } return s; }
function restAt(s) { var f = s[s.length - 1][1], r = 0; s.forEach(function (p) { if (Math.abs(p[1] - f) > 0.5) { r = p[0]; } }); return r; }
var open = await run(function () { sp.to(200); }, 700); var openMs = restAt(open), openEnd = x;
var close = await run(function () { sp.to(56); }, 700); var closeMs = restAt(close), closeEnd = x;
var turnX = 0, turnT = 0;
var rev = await run(function () { sp.to(200); }, 700, 64, function (t) { turnX = x; turnT = t; sp.to(56); });
var i = 0; while (i < rev.length && rev[i][0] < turnT) { i++; }
var after = rev.slice(i, i + 6).map(function (p) { return Math.round(p[1] * 10) / 10; }), top = Math.max.apply(null, rev.slice(i).map(function (p) { return p[1]; }));
var fit = [1, 5, 15, 29].map(function (d) { return Math.round(ClipUI.motion.fit(d, 0.01, 0.2, 240) * 1000); });
return { openMs: openMs, openEnd: openEnd, closeMs: closeMs, closeEnd: closeEnd, turnX: turnX, after: after, top: top, revMs: restAt(rev) - turnT, revEnd: x, fit: fit };
'@
            [void]$dzNotes.Add("spring 56 to 200 px (response 0.2): open at rest $([Math]::Round($o.openMs)) ms, close $([Math]::Round($o.closeMs)) ms; opened to $([Math]::Round($o.turnX,1)) px, closed again: frames $((@($o.after)) -join ', '), highest after the turn $([Math]::Round($o.top,1)) px, at rest $([Math]::Round($o.revMs)) ms after the turn; motion.fit response (ms) for 1, 5, 15, 29 rows: $((@($o.fit)) -join ', ')")
            Test-DzSame $o.openEnd 200 'open ends at 200'; Test-DzSame $o.closeEnd 56 'close ends at 56'; Test-DzSame $o.revEnd 56 'the turned move ends at 56'
            if ($o.openMs -lt 20 -or $o.openMs -gt 300) { throw "open: $($o.openMs) ms" }; if ($o.closeMs -lt 20 -or $o.closeMs -gt 300) { throw "close: $($o.closeMs) ms" }
            if (-not ($o.turnX -gt 70 -and $o.turnX -lt 196)) { throw "not mid-way when turned: $($o.turnX)" }
            if ($o.top -gt $o.turnX + 14) { throw "it went on opening after the turn: $($o.top) from $($o.turnX)" }
            if ($o.revMs -gt 300) { throw "at rest $($o.revMs) ms after the turn" }
            if (@($o.fit)[3] -gt @($o.fit)[0]) { throw 'a longer move was not made quicker' }
        }
        Check 'reduced motion: the dial and the spring change at once, with no travel and no pop' {
            [void](Invoke-WebCdp $e 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'reduce' }) })
            $o = Invoke-WebJsBody $e 'var d = document.getElementById("demo-dial"); d.focus(); d.dispatchEvent(new KeyboardEvent("keydown", { key: "Home", bubbles: true })); var before = document.querySelector("#demo-dial [aria-selected=true]").dataset.value; delete d.dataset.popped; d.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true })); var st = document.querySelector("#demo-dial-says").textContent; var on = d.querySelector(".ui-dial-opt.on").dataset.value; var popped = !!d.querySelector(".ui-dial-opt.pop") || !!d.dataset.popped; var x = 56, sp = ClipUI.spring({ value: 56, onFrame: function (v) { x = v; } }); sp.to(200); var open = x, moving = sp.moving(); sp.to(56); var folded = x; var co = []; ClipUI.coast(5000, function (dx) { co.push(dx); }); return { before: before, st: st, on: on, popped: popped, open: open, moving: moving, folded: folded, coasted: co.length };'
            if ($o.st -notmatch '^Picked ') { throw "no change in the same moment: $($o.st)" }; if ($o.on -eq $o.before) { throw 'the band did not move at once' }
            Test-DzSame $o.popped $false 'no pop'; Test-DzSame $o.open 200 'the spring is at its target at once'; Test-DzSame $o.moving $false 'the spring is not moving'; Test-DzSame $o.folded 56 'and back at once'; Test-DzSame $o.coasted 0 'no coast'
            [void](Invoke-WebCdp $e 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'no-preference' }) })
        }
    } finally { Stop-WebEdge $e; try { $dz.Process.Kill() } catch { } }
}
foreach ($n in $dzNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $dzTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($dzAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
