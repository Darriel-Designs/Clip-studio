// TEST ONLY. Loaded by the Found clips page itself only when the server runs with -TestHooks and the page is asked for with ?probe=review (the shell's own loader
// takes ?probe=1 only; a loader that takes ?probe=<page> is asked of FORGE). It measures the page in a headless browser and posts what it found to /api/probe-report:
// the video plays and seeks, the tabs switch (also by the arrow keys), the list moves by Down, Payoff is here, Hear, every control listed with its words, the focus order
// and the focus ring. It never presses Make clip, Send to CapCut, Ready to post or Delete. ASCII-only source.
(function () {
  'use strict';
  var out = { probe: 'review', started: new Date().toISOString(), steps: [] };
  function note(k, v) { out[k] = v; }
  function step(s) { out.steps.push(s); }
  function wait(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  function once(target, ev, ms) {
    return new Promise(function (res) { var done = false; var t = setTimeout(function () { if (!done) { done = true; res(null); } }, ms); target.addEventListener(ev, function h(e) { if (done) { return; } done = true; clearTimeout(t); target.removeEventListener(ev, h); res(e); }); });
  }
  function until(fn, ms) { var t0 = performance.now(); return new Promise(function (res) { (function loop() { var v = null; try { v = fn(); } catch (e) { v = null; } if (v) { res(v); } else if (performance.now() - t0 > ms) { res(null); } else { setTimeout(loop, 100); } })(); }); }
  function $(id) { return document.getElementById(id); }
  function send() { out.finished = new Date().toISOString(); return fetch('/api/probe-report', { method: 'POST', credentials: 'same-origin', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(out) }); }
  function visible(n) { return !!(n.offsetWidth || n.offsetHeight || n.getClientRects().length); }
  function label(n) { return (n.getAttribute('aria-label') || n.textContent || n.value || '').replace(/\s+/g, ' ').trim(); }
  function controls(scope) {
    var sel = 'button, input, textarea, select, [role=switch], [role=tab], [role=radio], [role=checkbox], [role=option]', seen = [];
    scope.querySelectorAll(sel).forEach(function (n) { var r = n.getAttribute('role') || n.tagName.toLowerCase(); var h = n.getBoundingClientRect().height; seen.push({ kind: r, text: label(n).substring(0, 60), id: n.id || '', h: Math.round(h), shown: visible(n) }); });
    return seen;
  }

  async function run() {
    var P = await until(function () { return window.ClipStudioReview && window.ClipStudioReview.state.clip ? window.ClipStudioReview : null; }, 20000);
    if (!P) { throw new Error('the page did not draw a clip'); }
    step('ready');
    var root = $('page-review'), v = $('rv-media'), st = P.state;
    note('head', $('rv-head').textContent); note('recLabel', $('rv-reclabel').textContent); note('rows', document.querySelectorAll('#rv-list .ui-card').length);
    note('clip', st.clip.Rel); note('payoffText', $('rv-paytext').textContent); note('watch', $('rv-watch').textContent);
    // 1. the video: metadata, a seek, Play (the transport's button), pause
    if (v.readyState < 1) { await once(v, 'loadedmetadata', 15000); }
    note('duration', v.duration); note('apiDuration', st.clip.Duration); note('startAt', v.currentTime);
    var sk = once(v, 'seeked', 8000); P.block.seek(12.0); await sk; note('currentTimeAfterSeek', v.currentTime);
    var pl = once(v, 'playing', 8000); $('rv-play').click(); var pe = await pl; note('playingAfterPlay', !!pe); note('playWordWhilePlaying', $('rv-play').textContent);
    await wait(1200); note('advanced', v.currentTime - 12.0);
    $('rv-play').click(); await wait(200); note('pausedAfterSecondPress', v.paused);
    // 2. Payoff is here, at the paused second
    var sk2 = once(v, 'seeked', 8000); P.block.seek(11.0); await sk2;
    var before = $('rv-status').textContent; $('rv-payoff').click();
    await until(function () { return $('rv-status').textContent !== before ? 1 : null; }, 8000);
    note('statusAfterPayoff', $('rv-status').textContent); note('payoffTextAfter', $('rv-paytext').textContent); note('payoffInState', st.clip.Payoff);
    // 2b. the key-moment line: no word alone on its last line, as it is drawn and again made so narrow that it must wrap (its last two words are one piece)
    try { (function () {
      var p = $('rv-paytext'), k = p.querySelector('.keep');
      function lines() {
        var tops = [], tw = document.createTreeWalker(p, NodeFilter.SHOW_TEXT), n, r = document.createRange();
        while ((n = tw.nextNode())) { var re = /\S+/g, m; while ((m = re.exec(n.nodeValue))) { r.setStart(n, m.index); r.setEnd(n, m.index + m[0].length); tops.push(Math.round(r.getBoundingClientRect().top)); } }
        var last = tops[tops.length - 1];
        return { words: tops.length, lines: tops.filter(function (t, i) { return i === 0 || Math.abs(t - tops[i - 1]) >= 3; }).length, onLast: tops.filter(function (t) { return Math.abs(t - last) < 3; }).length };
      }
      var asDrawn = lines(), was = p.style.cssText;
      p.style.display = 'inline-block'; p.style.flex = 'none'; p.style.width = '120px';
      var narrow = lines(); p.style.cssText = was;
      note('payLine', { text: p.textContent, keep: k ? k.textContent : '', keepDisplay: k ? getComputedStyle(k).display : '', asDrawn: asDrawn, narrow: narrow });
    })(); } catch (x) { note('payLine', { failed: String(x) }); }      // this measure never stops the rest of the probe
    // 3. the tabs: a click shows its pane only; the arrow keys move along them
    var panes = ['info', 'edit', 'formats', 'chat'], tabRes = {};
    for (var i = 0; i < panes.length; i++) {
      var b = document.querySelector('#rv-tabs [data-value="' + panes[i] + '"]'); b.click(); await wait(150);
      tabRes[panes[i]] = panes.map(function (p) { return $('rv-p-' + p).hidden ? 0 : 1; }).join('');
    }
    note('tabsShown', tabRes);
    var tInfo = document.querySelector('#rv-tabs [data-value="info"]'); tInfo.click(); tInfo.focus();
    tInfo.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true, cancelable: true })); await wait(150);
    note('afterArrowRight', { selected: document.querySelector('#rv-tabs [aria-selected="true"]').dataset.value, focused: document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.value : '', editShown: !$('rv-p-edit').hidden });
    // 4. the format ticks (Formats tab), and Hear: Me on a clip with separate tracks plays the copy with only the mic
    document.querySelector('#rv-tabs [data-value="formats"]').click(); await wait(150);
    var hk = $('rv-fmt-hook'); var was = hk.getAttribute('aria-checked'); hk.click(); await wait(400); note('hookTick', [was, hk.getAttribute('aria-checked')]); hk.click(); await wait(400);
    var hearMe = document.querySelector('#rv-hear [data-value="me"]'); var srcBefore = v.currentSrc;
    hearMe.click(); await until(function () { return v.currentSrc !== srcBefore || /mixed|cannot/i.test($('rv-status').textContent) ? 1 : null; }, 15000);
    note('hearMe', { src: v.currentSrc.replace(location.origin, ''), status: $('rv-status').textContent, chosen: document.querySelector('#rv-hear [aria-checked="true"]').dataset.value });
    document.querySelector('#rv-hear [data-value="both"]').click(); await wait(800);
    // 5. the versions: a made one plays from /media/clip in a tall picture; back to Before it's made
    var vb = document.querySelectorAll('#rv-verseg button'); note('versions', Array.prototype.map.call(vb, function (b) { return b.textContent; }));
    if (vb.length > 1) { vb[1].click(); await wait(600); note('madeVersion', { src: v.currentSrc.replace(location.origin, '').substring(0, 60), watch: $('rv-watch').textContent, pictureWidth: P.block.picture.style.width });
      vb[0].click(); await wait(400); note('backToRaw', $('rv-watch').textContent); }
    // 6. Down in the list moves to the next clip and draws it
    var rows = document.querySelectorAll('#rv-list .ui-card'), firstRel = st.clip.Rel;
    if (rows.length > 1) {
      rows[0].focus(); rows[0].dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true }));
      await until(function () { return st.clip && st.clip.Rel !== firstRel ? 1 : null; }, 10000);
      await wait(300); var rows2 = document.querySelectorAll('#rv-list .ui-card');
      note('afterDown', { clip: st.clip.Rel, chosenRow: Array.prototype.indexOf.call(rows2, document.querySelector('#rv-list [aria-selected="true"]')), focusedIsRow2: document.activeElement === rows2[1], sameRows: rows2[1] === rows[1] });
    }
    // 7. the stream stepper
    note('stepper', { newerDisabled: $('rv-newer').disabled, olderDisabled: $('rv-older').disabled, allDisabled: $('rv-all').disabled });
    $('rv-all').click(); await until(function () { return /streams$/.test($('rv-head').textContent) ? 1 : null; }, 10000);
    note('afterAll', { head: $('rv-head').textContent, label: $('rv-reclabel').textContent, rows: document.querySelectorAll('#rv-list .ui-card').length, allDisabled: $('rv-all').disabled });
    $('rv-older').click(); await until(function () { return /stream \d+ of/.test($('rv-head').textContent) ? 1 : null; }, 10000);
    note('afterOlderFromAll', $('rv-head').textContent);
    // 8. every control, with every tab visited and More open (the inventory), and the 44 px rule for what is shown
    document.querySelector('#rv-more > button').click(); await wait(150);
    var inv = {}; for (var k = 0; k < panes.length; k++) { document.querySelector('#rv-tabs [data-value="' + panes[k] + '"]').click(); await wait(200); inv[panes[k]] = controls(root).filter(function (c) { return c.shown; }); }
    note('inventory', inv);
    var small = []; Object.keys(inv).forEach(function (t) { inv[t].forEach(function (c) { if (c.h > 0 && c.h < 44 && c.kind !== 'input' && c.kind !== 'textarea' && c.kind !== 'video') { small.push(t + ':' + c.kind + ':' + c.text); } }); });
    note('under44', small);
    // 9. keyboard: every control is a native button or field (Enter and Space press it), no positive tabindex, the focus order follows the columns, the ring shows
    document.querySelector('#rv-tabs [data-value="edit"]').click(); await wait(150);
    var foc = Array.prototype.filter.call(root.querySelectorAll('button, input, textarea, [tabindex]'), function (n) { return visible(n) && !n.disabled && n.tabIndex >= 0; });
    note('positiveTabindex', Array.prototype.filter.call(root.querySelectorAll('[tabindex]'), function (n) { return n.tabIndex > 0; }).length);
    note('nonButtonClickables', Array.prototype.filter.call(root.querySelectorAll('[role=tab],[role=radio],[role=checkbox],[role=option]'), function (n) { return n.tagName !== 'BUTTON'; }).length);
    note('focusOrder', foc.map(function (n) { return n.id || label(n).substring(0, 24); }).slice(0, 40));
    var colOrder = foc.map(function (n) { var x = n.getBoundingClientRect().left; return x < 400 ? 'L' : (x < 1050 ? 'M' : 'R'); }).join('').replace(/(.)\1+/g, '$1');
    note('focusColumns', colOrder);
    var mk = $('rv-make'); document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true })); mk.focus();
    var cs = getComputedStyle(mk); note('focusRingOnMake', { focusVisible: mk.matches(':focus-visible'), outline: cs.outlineStyle + ' ' + cs.outlineWidth + ' ' + cs.outlineColor });
    var pb = $('rv-payoff'); pb.focus(); var cs2 = getComputedStyle(pb); note('focusRingOnPayoff', { focusVisible: pb.matches(':focus-visible'), outline: cs2.outlineStyle + ' ' + cs2.outlineWidth });
    // 10. the gold: only the menu's page and Make clip
    var gold = []; document.querySelectorAll('#win *').forEach(function (n) { if (!visible(n)) { return; } var s = getComputedStyle(n); if (s.backgroundColor === 'rgb(255, 176, 0)' || (s.color === 'rgb(255, 176, 0)' && n.childNodes.length && n.textContent.trim())) { gold.push((n.id || n.className || n.tagName).toString().substring(0, 30)); } });
    note('goldThings', gold);
    // 11. nothing given HTML from data
    var bad = []; document.querySelectorAll('*').forEach(function (n) { if (n.tagName === 'SCRIPT' && n.src.indexOf('/static/') < 0) { bad.push('script'); } for (var i2 = 0; i2 < n.attributes.length; i2++) { if (/^on/i.test(n.attributes[i2].name)) { bad.push(n.tagName + ' ' + n.attributes[i2].name); } } });
    note('inlineHandlersOrScripts', bad);
    var dots = []; root.querySelectorAll('*').forEach(function (n) { if (n.childNodes.length === 1 && n.firstChild.nodeType === 3 && n.textContent.indexOf(String.fromCharCode(183)) >= 0) { dots.push(n.textContent.substring(0, 40)); } });
    note('middleDots', dots);
  }
  run().then(send, function (e) { out.error = String(e && e.stack ? e.stack : e); return send(); });
})();
