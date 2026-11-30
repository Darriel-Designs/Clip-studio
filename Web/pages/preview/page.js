// The Preview page (Preview-Monitor.ps1), as a page module. Every word and number comes from /api/preview (Routes\preview.ps1: the engine's Preview-Model.ps1); what a record
// lacks is said in the words today's page uses. Playing a clip marks it heard (POST /api/preview/heard), as today.
// The look follows the audit (sentence case, no middle dots, no filler headline, 44 px targets, three golds); api.look === 'approved' redraws the look he approved, only for the
// test-only before/after picture. The page is fluid (page.css): every x on the timeline is placed in percent of the engine's 1292 px lane, so it fills any column the shell gives it.
// The sides of the clip are a warm blurred copy of the clip's own frame (a small canvas, drawn on the video's frames while it plays and on each seek; a still when the person asks the
// system for reduced motion).
// Text is only ever set with textContent; elements only with createElement (through api.el and the components).
(function () {
  'use strict';
  var TL_W = 1292, LANE_TOP = 36;      // the lane the engine measures against (Get-PreviewBlockRects ... 1292); page.css gives the lane its real width

  function pad2(n) { return (n < 10 ? '0' : '') + n; }
  // PowerShell's [Math]::Round: halves go to the even neighbour (so 22.5 is 22, as on today's page)
  function roundEven(x) { var f = Math.floor(x), d = x - f; if (d > 0.5) { return f + 1; } if (d < 0.5) { return f; } return (f % 2 === 0) ? f : f + 1; }
  // Format-PreviewTimecode: HH:MM:SS:FF at the clip's nominal rate; no rate known, the frames read "--"
  function timecode(sec, fps) {
    if (!(sec >= 0)) { sec = 0; }
    var whole, ff;
    if (fps > 0) { var nom = Math.max(1, roundEven(fps)); var total = Math.floor(sec * fps + 0.000001); whole = Math.floor(total / nom); ff = pad2(total - whole * nom); }
    else { whole = Math.floor(sec); ff = '--'; }
    var h = Math.floor(whole / 3600), m = Math.floor((whole % 3600) / 60), s = whole % 60;
    return pad2(h) + ':' + pad2(m) + ':' + pad2(s) + ':' + ff;
  }
  function toX(t, len) { if (!(len > 0)) { return 0; } var f = Math.max(0, Math.min(1, t / len)); return f * TL_W; }
  function toSeek(x, w, len) { if (!(len > 0) || !(w > 0)) { return 0; } var f = Math.max(0, Math.min(1, x / w)); return f * len; }
  function pct(x) { return (x / TL_W * 100) + '%'; }

  ClipStudio.registerPage('preview', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el, approved = api.look === 'approved';
      root.setAttribute('data-fluid', '');      // this page fills whatever column it is given: the shell widens #content while it is shown
      var DOT = String.fromCharCode(183);      // the middle dot the approved look put between words (the engine's labels use a comma now)
      var pv = { clip: null, idx: 0, count: 0, drag: false, at: 0, loadSeq: 0, checksOpen: false, fitN: 8 };
      function $(id) { return document.getElementById(id); }
      // Words that must stay together sit in one span the stylesheet keeps whole (.keep in page.css), with PLAIN spaces: a no-break space comes back from a headless probe as a broken
      // character, and a test reads these lines. keepParts(node, ['Clip 1 of 2', 'not heard yet'], ', '): the line breaks only after a separator, so no word and no number is left alone.
      // keepEnd(node, 'a check name'): its last two words stay together (a pair over 32 letters is left to wrap as it will).
      function keepParts(node, parts, sep) {
        ui.clear(node); var tail = String(sep).replace(/\s+$/, '');
        parts.forEach(function (p, i) { if (i) { node.appendChild(document.createTextNode(' ')); } node.appendChild(el('span', 'keep', String(p) + (i < parts.length - 1 ? tail : ''))); });
        return node;
      }
      function keepEnd(node, text) {
        ui.clear(node); var t = String(text), m = /^(?:(.*\S) )?(\S+ \S+)$/.exec(t);
        if (!m || m[2].length > 32) { node.textContent = t; return node; }
        if (m[1]) { node.appendChild(document.createTextNode(m[1] + ' ')); }
        node.appendChild(el('span', 'keep', m[2])); return node;
      }

      // ---------- the structure (ids as the proof's, so its measurements still hold) ----------
      var block = ui.videoBlock({ blur: approved, onTime: function (t) { if (!pv.drag) { pv.at = t; setPlayhead(t); } }, onPlay: setPlayLook, onPause: setPlayLook, onEnded: function () { setPlayhead(block.video.currentTime); }, onError: videoError });
      var mon = block.root; mon.id = 'monitor'; block.picture.id = 'pv-picture'; block.poster.id = 'pv-poster'; block.video.id = 'media'; if (block.blur) { block.blur.id = 'pv-blur'; }
      block.note.id = 'pv-empty';
      var blurCv = approved ? null : el('canvas', { id: 'pv-blur', attrs: { 'aria-hidden': 'true' } }); if (blurCv) { blurCv.hidden = true; mon.insertBefore(blurCv, mon.firstChild); }
      var top = el('div', { id: 'pv-top' }); var tr = el('div', 'tally-row'); tr.appendChild(el('span', { id: 'pv-tally', text: 'PREVIEW' })); tr.appendChild(el('span', { id: 'pv-which' })); top.appendChild(tr);
      top.appendChild(el('div', { id: 'pv-timecode', text: '00:00:00:00' })); mon.appendChild(top);
      var lower = el('div', { id: 'pv-lower' }); lower.appendChild(el('div', { id: 'pv-where' })); lower.appendChild(el('div', { id: 'pv-title' }));
      // with no headline written the page leaves the line out (a dim 'No headline yet' over the picture was barely readable); the title shows the song's name from the record
      lower.appendChild(el('div', { id: 'pv-numbers' })); mon.appendChild(lower);
      root.appendChild(mon);
      if (!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches)) { mon.style.transition = 'margin-left var(--menu-fold) var(--ease)'; }      // the monitor moves with the menu's fold, never under reduced motion
      var vrule = el('div', { cls: 'vrule', attrs: { 'aria-hidden': 'true' } }); root.appendChild(vrule);

      var insp = el('aside', { id: 'inspector' });
      insp.appendChild(ui.sectionLabel(approved ? 'THIS CLIP' : 'This clip'));
      var figs = el('div', 'figures');
      var f1 = el('div', { id: 'pv-checks-fig-box' }); f1.appendChild(el('div', { id: 'pv-checks-fig', cls: 'fig' })); f1.appendChild(el('div', 'fig-sub', approved ? 'CHECKS PASS' : 'Checks pass')); figs.appendChild(f1);
      var f2 = el('div'); f2.appendChild(el('div', { id: 'pv-len-fig', cls: 'fig' })); f2.appendChild(el('div', 'fig-sub', approved ? 'LENGTH' : 'Length')); figs.appendChild(f2);
      insp.appendChild(figs);
      if (approved) { var hc = ui.sectionLabel('CHECKS'); hc.classList.add('head-checks'); insp.appendChild(hc); }
      var scroll = el('div', { id: 'pv-checks-scroll' }); scroll.appendChild(el('div', { id: 'pv-checks' })); insp.appendChild(scroll);
      function refitChecks() { if (pv.clip && !pv.checksOpen) { buildChecks(pv.clip); } }      // the closed list is fitted to the band again; an opened list is left as he opened it
      if (window.ResizeObserver) { var lastBand = ''; new ResizeObserver(function () { var k = scroll.clientWidth + 'x' + scroll.clientHeight; if (k === lastBand) { return; } lastBand = k; refitChecks(); }).observe(scroll); }      // the window changed the band (or the page was just shown)
      var play = ui.mainButton('PLAY CLIP', { hint: 'SPACE', tip: 'Play or pause this clip (Space).', onClick: togglePlay }); play.id = 'pv-play'; play.querySelector('.words').id = 'pv-play-text'; insp.appendChild(play);
      var pn = el('div', 'prevnext');
      // Previous and Next: the words and the Left and Right keys say it; no chevrons (ruling 13). The approved look had them.
      var prevB = ui.button('Previous', { icon: approved ? 'left' : null, tip: 'The clip before this one (Left key).', onClick: prev }); prevB.id = 'pv-prev';
      var nextB = ui.button('Next', { icon: approved ? 'right' : null, tip: 'The next clip (Right key).', onClick: next }); nextB.id = 'pv-next';
      pn.appendChild(prevB); pn.appendChild(nextB); insp.appendChild(pn);
      root.appendChild(insp);

      var tlw = el('div', { id: 'timeline-wrap' });
      var lane = null;
      var cvs = el('div', { id: 'pv-timeline', attrs: { role: 'slider', tabindex: '0', 'aria-label': 'Timeline: click or drag to move the playhead', 'aria-valuemin': '0', 'aria-valuemax': '0', 'aria-valuenow': '0' } });
      tlw.appendChild(cvs); root.appendChild(tlw);
      // With no finished clip there is nothing to monitor: one line and one button, in the first screen's style (no dead monitor, no red tag, no empty checks)
      var first = el('div', { id: 'pv-first' }); first.hidden = true;
      first.appendChild(el('p', 'first-line', 'Nothing is finished yet.'));
      var goBtn = ui.mainButton('Go to Found clips', { tip: 'A clip you make on Found clips shows up here to watch.', onClick: function () { api.navigate('review'); } }); goBtn.id = 'pv-first-go'; first.appendChild(goBtn);
      root.appendChild(first);
      function emptyRoom(on) {
        if (approved) { return; }
        [mon, insp, vrule, tlw].forEach(function (n) { n.hidden = on; }); first.hidden = !on;
        if (api.reachChanged) { api.reachChanged(); }
      }
      var media = block.video;

      // ---------- the blurred sides: a copy of the clip's current frame, 96 px wide, cover-fitted to the monitor's shape, blown up and blurred by page.css ----------
      var calm = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches), blurCtx = blurCv ? blurCv.getContext('2d') : null, blurLast = 0, blurLoop = 0, blurAvg = null, blurGood = false;
      function blurFit() {
        var w = mon.clientWidth, h = mon.clientHeight; if (!blurCv || !(w > 0) || !(h > 0)) { return false; }
        var cw = 96, ch = Math.max(1, Math.round(96 * h / w)); if (blurCv.width !== cw || blurCv.height !== ch) { blurCv.width = cw; blurCv.height = ch; return true; }
        return false;
      }
      function blurDraw(src, sw, sh) {
        if (!blurCtx || !(sw > 0) || !(sh > 0)) { return; }
        blurFit(); var cw = blurCv.width, ch = blurCv.height, k = Math.max(cw / sw, ch / sh), dw = sw * k, dh = sh * k;
        try {
          // a lit frame is drawn as it is, so the side is a soft blur of the clip in every state; only a black frame (a clip fading up from black) is not drawn over a lit one
          if (!blurAvg) { blurAvg = document.createElement('canvas'); blurAvg.width = blurAvg.height = 8; }
          var ax = blurAvg.getContext('2d', { willReadFrequently: true }); ax.drawImage(src, 0, 0, 8, 8);
          var px = ax.getImageData(0, 0, 8, 8).data, mean = 0;
          for (var j = 0; j < px.length; j += 4) { mean += px[j] + px[j + 1] + px[j + 2]; } mean = mean / (px.length / 4) / 3;
          if (mean < 12 && blurGood) { return; }      // a black frame never replaces a lit one: the sides keep the last lit frame, or the still
          blurGood = mean >= 12;
          blurCtx.globalAlpha = 1; blurCtx.drawImage(src, (cw - dw) / 2, (ch - dh) / 2, dw, dh); blurCv.hidden = false;
        } catch (x) { /* a frame not ready yet */ }
      }
      function blurFrame() { var v = block.video; if (v.readyState >= 2) { blurDraw(v, v.videoWidth, v.videoHeight); } }
      function blurClear() { blurGood = false; if (blurCtx) { blurCtx.clearRect(0, 0, blurCv.width, blurCv.height); blurCv.hidden = true; } }
      function blurRun() {      // while it plays: on the video's own frames, at most about 15 a second; under reduced motion it stays a still (drawn on load, seek and pause)
        if (!blurCv || calm || blurLoop) { return; }
        var v = block.video, rvfc = typeof v.requestVideoFrameCallback === 'function';
        function step(now) {
          blurLoop = 0; if (v.paused || v.ended) { return; }
          if (now - blurLast >= 66) { blurLast = now; blurFrame(); }
          blurLoop = rvfc ? v.requestVideoFrameCallback(step) : requestAnimationFrame(step);
        }
        blurLoop = rvfc ? v.requestVideoFrameCallback(step) : requestAnimationFrame(step);
      }
      if (blurCv) {
        var bv = block.video;
        ['loadeddata', 'seeked', 'pause', 'ended'].forEach(function (n) { bv.addEventListener(n, blurFrame); });
        bv.addEventListener('play', blurRun);
        block.poster.addEventListener('load', function () { if (block.video.readyState < 2 || !blurGood) { blurDraw(block.poster, block.poster.naturalWidth, block.poster.naturalHeight); } });
        if (window.ResizeObserver) { new ResizeObserver(function () { fitTitle(); if (blurFit()) { if (block.video.readyState >= 2) { blurFrame(); } else if (block.poster.naturalWidth) { blurDraw(block.poster, block.poster.naturalWidth, block.poster.naturalHeight); } } }).observe(mon); }
      }

      // ---------- drawing one clip ----------
      function setPlayLook() { $('pv-play-text').textContent = block.playing() ? 'PAUSE CLIP' : 'PLAY CLIP'; }
      // The title stays on ONE line in its own face: from 52 px it steps down (1 px a step, never under 18 px) until it fits the side's width; it never wraps and never ends in dots.
      function fitTitle() {
        var t = $('pv-title'); if (!t || t.hidden) { return; }
        var size = 52; t.style.fontSize = size + 'px';
        while (t.scrollWidth > t.clientWidth + 0.5 && size > 18) { size -= 1; t.style.fontSize = size + 'px'; }
      }
      function setWhich() {
        var w = $('pv-which');
        if (!pv.clip) { w.textContent = ''; return; }
        if (approved) { w.textContent = 'CLIP ' + (pv.idx + 1) + ' OF ' + pv.count + ' ' + DOT + ' ' + (pv.clip.Seen ? 'HEARD' : 'NOT YET HEARD'); return; }
        keepParts(w, ['Clip ' + (pv.idx + 1) + ' of ' + pv.count, pv.clip.Seen ? 'heard' : 'not heard yet'], ', ');      // breaks only at the comma
      }
      function setPlayhead(t) {
        var c = pv.clip; var len = (c && c.Length > 0) ? c.Length : 0;
        var ph = $('playhead'), hd = $('playhead-top');
        if (ph && hd) { var x = pct(toX(t, len)); ph.style.left = x; hd.style.left = x; }
        $('pv-timecode').textContent = timecode(t, c && c.Fps ? c.Fps : 0);
        cvs.setAttribute('aria-valuenow', String(Math.round(t * 10) / 10));
      }
      // left is the engine's x in its 1292 px lane (placed in percent of the real lane); top is in px, or left to the stylesheet
      function addAt(parent, node, left, topPx) { node.style.left = pct(left); if (topPx !== null && topPx !== undefined) { node.style.top = topPx + 'px'; } parent.appendChild(node); return node; }
      // The engine labels a song block "SONG, VERSE 2" and gives the part alone as Part ("verse 2"); the audit writes it "Song: verse 2", and a talk block "You".
      function blockLabel(r) {
        if (approved) { return r.Label; }
        if (r.Kind !== 'song') { return 'You'; }
        var part = String(r.Part || '').trim().toLowerCase();
        return part ? 'Song: ' + part : 'Song';
      }
      function buildTimeline(c) {
        ui.clear(cvs); lane = el('div', 'lane'); cvs.appendChild(lane);
        if (!c || !(c.Length > 0) || !c.Timeline) {
          if (c) { var t0 = el('div', 'tl-note', 'Length unknown: the clip could not be measured.'); if (approved) { t0.style.fontFamily = 'var(--font)'; t0.style.fontSize = '13px'; t0.style.textTransform = 'none'; } addAt(lane, t0, 0, 20); }
          cvs.setAttribute('aria-valuemax', '0'); return;
        }
        var tl = c.Timeline, len = c.Length;
        cvs.setAttribute('aria-valuemax', String(Math.round(len * 10) / 10));
        (tl.Ticks || []).forEach(function (tk) {
          var e = el('div', 'tick', tk.Label);
          if (tk.T >= len - 0.0001) { e.classList.add('end'); }      // the last tick's label ends at its x
          addAt(lane, e, tk.X);
        });
        (tl.Rects || []).forEach(function (r) {
          var b = el('div', 'block ' + (r.Kind === 'song' ? 'song' : 'you')); b.style.width = pct(r.Width);
          b.appendChild(el('span', null, blockLabel(r))); addAt(lane, b, r.X);
        });
        if (!(c.Blocks && c.Blocks.length)) { addAt(lane, el('div', 'tl-note', 'No song and talk blocks on record for this clip.'), 0, LANE_TOP + 16); }
        (tl.Bars || []).forEach(function (bar) {
          var r = el('div', 'bar ' + (bar.Kind === 'song' ? 'song' : 'you')); r.style.height = 'max(2px, calc((100% - 108px) * ' + (bar.H / 100) + '))'; r.style.width = pct(3);
          addAt(lane, r, bar.X);
        });
        if (c.Peaks === null) { addAt(lane, el('div', 'tl-note', 'The clip\'s sound could not be read.'), 0, 130); }
        else if (!c.Peaks.length) { addAt(lane, el('div', 'tl-note', 'This clip has no sound.'), 0, 130); }
        (tl.Markers || []).forEach(function (mk) { var d = el('div', 'marker'); d.title = mk.Text; addAt(lane, d, mk.X); });
        var ph = el('div'); ph.id = 'playhead'; lane.appendChild(ph);
        var hd = el('div'); hd.id = 'playhead-top'; lane.appendChild(hd);
      }
      // The ruler's labels are the engine's (every 10 s, and the end); at some lengths the last tick lands next to the end label ('00:50 00:53'). Measured, not guessed: left to right,
      // a label stays only if it clears the one before by TICK_GAP px, and the end label is always kept (so the one before it must clear it). Run after a draw and on every resize.
      var TICK_GAP = 14;
      function thinTicks() {
        var all = cvs.querySelectorAll('.tick'); if (!all.length || !(cvs.clientWidth > 0)) { return; }
        var list = Array.prototype.slice.call(all), endEl = null, i; list.forEach(function (t) { t.style.visibility = ''; if (t.classList.contains('end')) { endEl = t; } });
        var rects = list.map(function (t) { return t.getBoundingClientRect(); });
        var endLeft = endEl ? endEl.getBoundingClientRect().left : Infinity, lastRight = -Infinity;
        for (i = 0; i < list.length; i++) {
          if (list[i] === endEl) { continue; }
          if (rects[i].left >= lastRight + TICK_GAP && rects[i].right + TICK_GAP <= endLeft) { lastRight = rects[i].right; } else { list[i].style.visibility = 'hidden'; }
        }
      }
      if (window.ResizeObserver) { new ResizeObserver(thinTicks).observe(cvs); }
      // The checks list (AMBER 12:18, 12:50, 1:03 pm). The list has the band between the labels and the main button, and nothing here can move Play clip, Previous or Next (page.css).
      // Every check that FAILED or was NOT CHECKED shows, always, first. CLOSED: the passed ones follow, as many as fit the band (measured, about 11 at 1500 x 980; not a fixed 8), then
      // ONE line, 'N more passed'; nothing scrolls. OPENED (he pressed that line): every check shows, the rows tighten (26 px, 12 px mono), and only where they still cannot fit does the
      // list area alone scroll; the line reads 'Show fewer' and folds it back.
      function buildChecks(c) {
        var box = $('pv-checks'); ui.clear(box); scroll.classList.remove('spill'); scroll.scrollTop = 0;      // a list he scrolled while it was open starts at its top again
        if (!c || !(c.Checks && c.Checks.length)) { scroll.classList.remove('opened'); box.appendChild(el('p', 'nochecks', 'No checks on record for this clip.')); return; }
        var bad = c.Checks.filter(function (k) { return k.Result !== 'pass'; }), good = c.Checks.filter(function (k) { return k.Result === 'pass'; }), open = !!pv.checksOpen;
        function makeRow(ck) {
          var row = el('div', 'check');
          row.appendChild(keepEnd(el('span', 'name'), ck.Name || 'A check with no name'));      // the last two words stay together
          if (ck.Result === 'pass') { var p = el('span', 'pass'); p.appendChild(api.icon('check', 2)); p.setAttribute('aria-label', 'passed'); row.appendChild(p); }
          else {
            var word = ck.Result === 'fail' ? 'failed' : (ck.Result ? ck.Result : 'not on record');
            row.appendChild(el('span', ck.Result === 'fail' ? 'state bad' : 'state', word));
            var tip = [ck.Value, ck.Said].filter(function (s) { return !!s; }).join('\n'); if (tip) { row.title = tip; }
          }
          return row;
        }
        scroll.classList.toggle('opened', open);
        bad.forEach(function (ck) { box.appendChild(makeRow(ck)); });
        var goodRows = good.map(function (ck) { return box.appendChild(makeRow(ck)); });
        var more = el('button', 'pv-more', 'Show fewer'); more.type = 'button'; more.id = 'pv-more';
        more.addEventListener('click', function () { pv.checksOpen = !pv.checksOpen; buildChecks(pv.clip); var again = $('pv-more'); if (again) { again.focus(); } });
        if (open) { box.appendChild(more); return; }
        // closed: passed rows come off the end, one at a time, until the list (with its 'N more passed' line) fits the band
        var n = good.length;
        function dropOne() { n -= 1; box.removeChild(goodRows[n]); if (!more.parentNode) { box.appendChild(more); } more.textContent = (good.length - n) + ' more passed'; }
        function over() { return scroll.scrollHeight > scroll.clientHeight + 1; }
        if (scroll.clientHeight > 0) { while (n > 0 && over()) { dropOne(); } }
        else { while (n > Math.max(0, 8 - bad.length)) { dropOne(); } }      // the page is not laid out yet (it is hidden): 8 rows in all until the band can be measured (the observer above fits it then)
        pv.fitN = n;
        scroll.classList.toggle('spill', scroll.clientHeight > 0 && over());      // the failed and not-checked rows alone are taller than the band: they must all be reachable, so only then may the closed list scroll
      }
      function showNone() {
        pv.clip = null; pv.idx = -1; emptyRoom(true);
        var e = $('pv-empty');
        if (approved) { e.textContent = 'No finished clips to preview yet. A clip you make on Found clips shows up here.'; }
        else { e.textContent = 'No finished clips yet. Make one on Found clips.'; ui.tip(e, 'No finished clips to preview yet. A clip you make on Found clips shows up here.'); }
        e.hidden = false;
        $('pv-picture').hidden = true; $('pv-lower').hidden = true; if (block.blur) { block.blur.hidden = true; } blurClear();
        setWhich(); $('pv-checks-fig').textContent = ''; $('pv-checks-fig-box').hidden = true; $('pv-len-fig').textContent = '';
        buildChecks(null); buildTimeline(null); $('pv-timecode').textContent = timecode(0, 0);
        [play, prevB, nextB].forEach(function (b) { b.disabled = true; });
        block.load(null);
      }
      function showClip(d) {
        block.pause(); blurClear();
        if (d.Clip) { emptyRoom(false); }
        pv.count = d.Count;
        api.setCounts(d);
        var c = d.Clip;
        if (!c) { showNone(); return; }
        pv.clip = c; pv.idx = c.Index; pv.at = 0; pv.checksOpen = false;
        $('pv-empty').hidden = true; $('pv-picture').hidden = false; $('pv-lower').hidden = false;
        setWhich();
        var where = $('pv-where'); where.textContent = c.RecClock ? (c.RecClock + (approved ? ' IN THE RECORDING' : ' in the recording')) : ''; where.hidden = !c.RecClock;
        // The big title: the written headline; with none, the song's name from the record (the approved picture's big title is a song name). Never a filler.
        var title = $('pv-title'), big = c.Title || (approved ? '' : (c.Shown || c.SongTitle));      // Shown: Get-PreviewModel's name (Get-ClipShownName), as the Windows Preview shows it
        title.textContent = big ? big.toUpperCase() : (approved ? 'NO HEADLINE YET' : '');
        fitTitle();
        title.hidden = !big && !approved;
        if (c.Title) { title.title = c.Title; } else if (big) { title.title = 'No headline is written for this clip: this is the song\'s name.'; } else { title.removeAttribute('title'); }
        var sep = approved ? (' ' + DOT + ' ') : ', ';
        var parts = []; if (c.Opening) { parts.push(c.Opening); } if (c.SongPct !== null && c.SongPct !== undefined) { parts.push(c.SongPct + '% song'); }
        if (c.Length !== null && c.Length !== undefined) { var secs = roundEven(c.Length); parts.push(secs + ' second' + (secs !== 1 ? 's' : '')); }
        var nums = $('pv-numbers'); keepParts(nums, parts, sep); nums.hidden = !parts.length;      // a line breaks only at a comma: no word, and no number from its unit, is left alone
        $('pv-checks-fig').textContent = c.ChecksTotal > 0 ? (c.ChecksPassed + '/' + c.ChecksTotal) : ''; $('pv-checks-fig-box').hidden = !(c.ChecksTotal > 0);
        $('pv-len-fig').textContent = c.LengthText || '';
        buildChecks(c);
        play.disabled = false; prevB.disabled = !(pv.idx > 0); nextB.disabled = !(pv.idx < pv.count - 1);
        buildTimeline(c); thinTicks(); setPlayhead(0);
        block.load(c.Rel);
      }
      function videoError() {
        if (!pv.clip) { return; }
        var n = $('pv-numbers'); n.hidden = false;
        if (approved) { n.textContent = 'This video cannot be played here. Use Show file in the Library instead.'; }
        else { n.textContent = 'This video cannot play here. Use Show file in the Library.'; ui.tip(n, 'This video cannot be played here. Use Show file in the Library instead.'); }
      }
      function load(i) {
        var seq = ++pv.loadSeq;
        return api.fetchJson('/api/preview?clip=' + encodeURIComponent(String(i)))
          .then(function (d) { if (seq === pv.loadSeq) { showClip(d); } return d; })
          .catch(function (err) { var e = $('pv-empty'); e.textContent = 'The page could not read the clips: ' + String(err && err.message ? err.message : err); e.hidden = false; });
      }

      // ---------- behaviour ----------
      // Playing a clip marks it heard, once (as today: Preview-Monitor.ps1 calls Set-ClipSeen on play).
      function markHeard() {
        var c = pv.clip; if (!c || c.Seen) { return; }
        c.Seen = true; setWhich();
        api.postJson('/api/preview/heard', { path: c.Rel }).then(function () { api.refreshShell(); }, function (e) { c.Seen = false; setWhich(); api.toast('Not marked heard: ' + String(e.message || e), { kind: 'bad' }); });
      }
      function togglePlay() { if (!pv.clip) { return; } if (block.playing()) { block.pause(); } else { block.play(); markHeard(); } }
      function setPosition(t) {
        var c = pv.clip; if (!c) { return; }
        if (c.Length > 0) { t = Math.max(0, Math.min(t, c.Length)); }
        pv.at = t; block.seek(t); setPlayhead(t);
      }
      function prev() { if (pv.idx > 0) { load(pv.idx - 1); } }
      function next() { if (pv.idx >= 0 && pv.idx < pv.count - 1) { load(pv.idx + 1); } }
      document.addEventListener('keydown', function (e) {
        if (!api.isCurrent() || e.altKey || e.ctrlKey || e.metaKey) { return; }
        var tag = e.target && e.target.tagName; if (tag === 'INPUT' || tag === 'TEXTAREA') { return; }
        if (e.key === ' ' || e.code === 'Space') { e.preventDefault(); togglePlay(); }
        else if (e.key === 'ArrowLeft') { e.preventDefault(); prev(); }
        else if (e.key === 'ArrowRight') { e.preventDefault(); next(); }
      });
      // the timeline: a press or a drag anywhere on it seeks
      function seekFromEvent(e) { if (!pv.clip || !(pv.clip.Length > 0)) { return; } var r = (lane || cvs).getBoundingClientRect(); setPosition(toSeek(e.clientX - r.left, r.width, pv.clip.Length)); }
      cvs.addEventListener('pointerdown', function (e) { if (!pv.clip || e.button !== 0) { return; } pv.drag = true; try { cvs.setPointerCapture(e.pointerId); } catch (x) { /* a synthetic event has no capture */ } seekFromEvent(e); });
      cvs.addEventListener('pointermove', function (e) { if (pv.drag) { seekFromEvent(e); } });
      function endDrag(e) { if (pv.drag) { seekFromEvent(e); pv.drag = false; try { cvs.releasePointerCapture(e.pointerId); } catch (x) { /* nothing held */ } } }
      cvs.addEventListener('pointerup', endDrag);
      cvs.addEventListener('pointercancel', function () { pv.drag = false; });

      if (document.fonts && document.fonts.addEventListener) { document.fonts.addEventListener('loadingdone', function () { fitTitle(); refitChecks(); }); }      // a font set that loads late refits the title, and the closed checks (their names wrap differently)
      this._load = load; this._pause = function () { block.pause(); };
      // what the test probe reads (the proof's names)
      window.ClipStudioPage = { timecode: timecode, state: pv, menu: ClipStudio.menu, showPage: ClipStudio.showPage, setMenuOpen: ClipStudio.setMenuOpen, setPosition: setPosition };
    },
    enter: function (params) {
      if (this._entered) { return null; }
      this._entered = true;
      var at = 0, qc = parseInt((params && params.clip) || '1', 10); if (qc >= 1) { at = qc - 1; }
      return this._load(at);
    },
    leave: function () { if (this._pause) { this._pause(); } },
    menuStop: function () { var t = document.getElementById('timeline-wrap'); return t && !t.hidden ? t : null; }
  });
})();
