// The Preview page (Preview-Monitor.ps1), as a page module. Every word and number comes from /api/preview (Routes\preview.ps1: the engine's Preview-Model.ps1); what a record
// lacks is said in the words today's page uses. Playing a clip marks it heard (POST /api/preview/heard), as today.
// The look follows the audit (sentence case, no middle dots, no blurred sides, no filler headline, 44 px targets, three golds); api.look === 'approved' redraws the look he
// approved, only for the test-only before/after picture.
// Text is only ever set with textContent; elements only with createElement (through api.el and the components).
(function () {
  'use strict';
  var TL_X0 = 24, TL_W = 1292, LANE_TOP = 36, WAVE_MID = 160;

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
  function toSeek(x, len) { if (!(len > 0)) { return 0; } var f = Math.max(0, Math.min(1, x / TL_W)); return f * len; }

  ClipStudio.registerPage('preview', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el, approved = api.look === 'approved';
      var DOT = String.fromCharCode(183);      // the middle dot the engine puts in a song block's label (and the approved look put between words)
      var pv = { clip: null, idx: 0, count: 0, drag: false, at: 0, loadSeq: 0 };
      function $(id) { return document.getElementById(id); }

      // ---------- the structure (ids as the proof's, so its measurements still hold) ----------
      var block = ui.videoBlock({ blur: approved, onTime: function (t) { if (!pv.drag) { pv.at = t; setPlayhead(t); } }, onPlay: setPlayLook, onPause: setPlayLook, onEnded: function () { setPlayhead(block.video.currentTime); }, onError: videoError });
      var mon = block.root; mon.id = 'monitor'; block.picture.id = 'pv-picture'; block.poster.id = 'pv-poster'; block.video.id = 'media'; if (block.blur) { block.blur.id = 'pv-blur'; }
      block.note.id = 'pv-empty';
      var top = el('div', { id: 'pv-top' }); var tr = el('div', 'tally-row'); tr.appendChild(el('span', { id: 'pv-tally', text: 'PREVIEW' })); tr.appendChild(el('span', { id: 'pv-which' })); top.appendChild(tr);
      top.appendChild(el('div', { id: 'pv-timecode', text: '00:00:00:00' })); mon.appendChild(top);
      var lower = el('div', { id: 'pv-lower' }); lower.appendChild(el('div', { id: 'pv-where' })); lower.appendChild(el('div', { id: 'pv-title' }));
      if (!approved) { lower.appendChild(el('div', { id: 'pv-nohead', text: 'No headline yet' })); }
      lower.appendChild(el('div', { id: 'pv-numbers' })); mon.appendChild(lower);
      root.appendChild(mon);
      root.appendChild(el('div', { cls: 'vrule', attrs: { 'aria-hidden': 'true' } }));

      var insp = el('aside', { id: 'inspector' });
      insp.appendChild(ui.sectionLabel(approved ? 'THIS CLIP' : 'This clip'));
      var figs = el('div', 'figures');
      var f1 = el('div', { id: 'pv-checks-fig-box' }); f1.appendChild(el('div', { id: 'pv-checks-fig', cls: 'fig' })); f1.appendChild(el('div', 'fig-sub', approved ? 'CHECKS PASS' : 'Checks pass')); figs.appendChild(f1);
      var f2 = el('div'); f2.appendChild(el('div', { id: 'pv-len-fig', cls: 'fig' })); f2.appendChild(el('div', 'fig-sub', approved ? 'LENGTH' : 'Length')); figs.appendChild(f2);
      insp.appendChild(figs);
      if (approved) { var hc = ui.sectionLabel('CHECKS'); hc.classList.add('head-checks'); insp.appendChild(hc); }
      var scroll = el('div', { id: 'pv-checks-scroll', cls: 'ui-scroll' }); scroll.appendChild(el('div', { id: 'pv-checks' })); insp.appendChild(scroll);
      var play = ui.mainButton('PLAY CLIP', { hint: 'SPACE', tip: 'Play or pause this clip (Space).', onClick: togglePlay }); play.id = 'pv-play'; play.querySelector('.words').id = 'pv-play-text'; insp.appendChild(play);
      var pn = el('div', 'prevnext');
      // Previous and Next: the words and the Left and Right keys say it; no chevrons (ruling 13). The approved look had them.
      var prevB = ui.button('Previous', { icon: approved ? 'left' : null, tip: 'The clip before this one (Left key).', onClick: prev }); prevB.id = 'pv-prev';
      var nextB = ui.button('Next', { icon: approved ? 'right' : null, tip: 'The next clip (Right key).', onClick: next }); nextB.id = 'pv-next';
      pn.appendChild(prevB); pn.appendChild(nextB); insp.appendChild(pn);
      root.appendChild(insp);

      var tlw = el('div', { id: 'timeline-wrap' });
      var cvs = el('div', { id: 'pv-timeline', attrs: { role: 'slider', tabindex: '0', 'aria-label': 'Timeline: click or drag to move the playhead', 'aria-valuemin': '0', 'aria-valuemax': '0', 'aria-valuenow': '0' } });
      tlw.appendChild(cvs); root.appendChild(tlw);
      var media = block.video;

      // ---------- drawing one clip ----------
      function setPlayLook() { $('pv-play-text').textContent = block.playing() ? 'PAUSE CLIP' : 'PLAY CLIP'; }
      function setWhich() {
        var w = $('pv-which');
        if (!pv.clip) { w.textContent = ''; return; }
        w.textContent = approved ? ('CLIP ' + (pv.idx + 1) + ' OF ' + pv.count + ' ' + DOT + ' ' + (pv.clip.Seen ? 'HEARD' : 'NOT YET HEARD'))
          : ('Clip ' + (pv.idx + 1) + ' of ' + pv.count + ', ' + (pv.clip.Seen ? 'heard' : 'not heard yet'));
      }
      function setPlayhead(t) {
        var c = pv.clip; var len = (c && c.Length > 0) ? c.Length : 0;
        var ph = $('playhead'), hd = $('playhead-top');
        if (ph && hd) { var x = TL_X0 + toX(t, len); ph.style.left = (x - 1) + 'px'; hd.style.left = (x - 6) + 'px'; }
        $('pv-timecode').textContent = timecode(t, c && c.Fps ? c.Fps : 0);
        cvs.setAttribute('aria-valuenow', String(Math.round(t * 10) / 10));
      }
      function addAt(parent, node, left, topPx) { node.style.left = left + 'px'; if (topPx !== null && topPx !== undefined) { node.style.top = topPx + 'px'; } parent.appendChild(node); return node; }
      // The engine labels a song block "SONG <dot> VERSE 2"; the audit writes it "Song: verse 2", and a talk block "You".
      function blockLabel(r) {
        if (approved) { return r.Label; }
        if (r.Kind !== 'song') { return 'You'; }
        var i = String(r.Label || '').indexOf(DOT); var part = i >= 0 ? String(r.Label).substring(i + 1).trim().toLowerCase() : '';
        return part ? 'Song: ' + part : 'Song';
      }
      function buildTimeline(c) {
        ui.clear(cvs);
        if (!c || !(c.Length > 0) || !c.Timeline) {
          if (c) { var t0 = el('div', 'tl-note', 'Length unknown: the clip could not be measured.'); if (approved) { t0.style.fontFamily = 'var(--font)'; t0.style.fontSize = '13px'; t0.style.textTransform = 'none'; } addAt(cvs, t0, TL_X0, 20); }
          cvs.setAttribute('aria-valuemax', '0'); return;
        }
        var tl = c.Timeline, len = c.Length;
        cvs.setAttribute('aria-valuemax', String(Math.round(len * 10) / 10));
        (tl.Ticks || []).forEach(function (tk) {
          var e = el('div', 'tick', tk.Label);
          if (tk.T >= len - 0.0001) { e.classList.add('end'); addAt(cvs, e, TL_X0 + tk.X - 60); } else { addAt(cvs, e, TL_X0 + tk.X); }
        });
        (tl.Rects || []).forEach(function (r) {
          var b = el('div', 'block ' + (r.Kind === 'song' ? 'song' : 'you')); b.style.width = r.Width + 'px';
          b.appendChild(el('span', null, blockLabel(r))); addAt(cvs, b, TL_X0 + r.X);
        });
        if (!(c.Blocks && c.Blocks.length)) { addAt(cvs, el('div', 'tl-note', 'No song and talk blocks on record for this clip.'), TL_X0, LANE_TOP + 16); }
        (tl.Bars || []).forEach(function (bar) {
          var r = el('div', 'bar ' + (bar.Kind === 'song' ? 'song' : 'you')); r.style.height = bar.H + 'px';
          addAt(cvs, r, TL_X0 + bar.X, WAVE_MID - bar.H / 2);
        });
        if (c.Peaks === null) { addAt(cvs, el('div', 'tl-note', 'The clip\'s sound could not be read.'), TL_X0, 150); }
        else if (!c.Peaks.length) { addAt(cvs, el('div', 'tl-note', 'This clip has no sound.'), TL_X0, 150); }
        (tl.Markers || []).forEach(function (mk) { var d = el('div', 'marker'); d.title = mk.Text; addAt(cvs, d, TL_X0 + mk.X - 5); });
        var ph = el('div'); ph.id = 'playhead'; cvs.appendChild(ph);
        var hd = el('div'); hd.id = 'playhead-top'; cvs.appendChild(hd);
      }
      function buildChecks(c) {
        var box = $('pv-checks'); ui.clear(box);
        if (!c || !(c.Checks && c.Checks.length)) { box.appendChild(el('p', 'nochecks', 'No checks on record for this clip.')); return; }
        c.Checks.forEach(function (ck) {
          var row = el('div', 'check');
          row.appendChild(el('span', 'name', ck.Name ? ck.Name : 'A check with no name'));
          if (ck.Result === 'pass') { var p = el('span', 'pass'); p.appendChild(api.icon('check', 2)); p.setAttribute('aria-label', 'passed'); row.appendChild(p); }
          else {
            var word = ck.Result === 'fail' ? 'failed' : (ck.Result ? ck.Result : 'not on record');
            row.appendChild(el('span', 'state', word));
            var tip = [ck.Value, ck.Said].filter(function (s) { return !!s; }).join('\n'); if (tip) { row.title = tip; }
          }
          box.appendChild(row);
        });
      }
      function showNone() {
        pv.clip = null; pv.idx = -1;
        var e = $('pv-empty');
        if (approved) { e.textContent = 'No finished clips to preview yet. A clip you make on Found clips shows up here.'; }
        else { e.textContent = 'No finished clips yet. Make one on Found clips.'; ui.tip(e, 'No finished clips to preview yet. A clip you make on Found clips shows up here.'); }
        e.hidden = false;
        $('pv-picture').hidden = true; $('pv-lower').hidden = true; if (block.blur) { block.blur.hidden = true; }
        setWhich(); $('pv-checks-fig').textContent = ''; $('pv-checks-fig-box').hidden = true; $('pv-len-fig').textContent = '';
        buildChecks(null); buildTimeline(null); $('pv-timecode').textContent = timecode(0, 0);
        [play, prevB, nextB].forEach(function (b) { b.disabled = true; });
        block.load(null);
      }
      function showClip(d) {
        block.pause();
        pv.count = d.Count;
        api.setCounts(d);
        var c = d.Clip;
        if (!c) { showNone(); return; }
        pv.clip = c; pv.idx = c.Index; pv.at = 0;
        $('pv-empty').hidden = true; $('pv-picture').hidden = false; $('pv-lower').hidden = false;
        setWhich();
        var where = $('pv-where'); where.textContent = c.RecClock ? (c.RecClock + (approved ? ' IN THE RECORDING' : ' in the recording')) : ''; where.hidden = !c.RecClock;
        // The big title: the written headline; with none, the song's name from the record (the approved picture's big title is a song name). Never a filler.
        var title = $('pv-title'), big = c.Title || (approved ? '' : (c.Shown || c.SongTitle));      // Shown: Get-PreviewModel's name (Get-ClipShownName), as the Windows Preview shows it
        title.textContent = big ? big.toUpperCase() : (approved ? 'NO HEADLINE YET' : '');
        title.hidden = !big && !approved;
        if (c.Title) { title.title = c.Title; } else if (big) { title.title = 'No headline is written for this clip: this is the song\'s name.'; } else { title.removeAttribute('title'); }
        var nh = $('pv-nohead'); if (nh) { nh.hidden = !!c.Title; }
        var sep = approved ? (' ' + DOT + ' ') : ', ';
        var parts = []; if (c.Opening) { parts.push(c.Opening); } if (c.SongPct !== null && c.SongPct !== undefined) { parts.push(c.SongPct + '% song'); }
        if (c.Length !== null && c.Length !== undefined) { var secs = roundEven(c.Length); parts.push(secs + ' second' + (secs !== 1 ? 's' : '')); }
        var nums = $('pv-numbers'); nums.textContent = parts.join(sep); nums.hidden = !parts.length;
        $('pv-checks-fig').textContent = c.ChecksTotal > 0 ? (c.ChecksPassed + '/' + c.ChecksTotal) : ''; $('pv-checks-fig-box').hidden = !(c.ChecksTotal > 0);
        $('pv-len-fig').textContent = c.LengthText || '';
        buildChecks(c);
        play.disabled = false; prevB.disabled = !(pv.idx > 0); nextB.disabled = !(pv.idx < pv.count - 1);
        buildTimeline(c); setPlayhead(0);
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
      function seekFromEvent(e) { if (!pv.clip || !(pv.clip.Length > 0)) { return; } var r = cvs.getBoundingClientRect(); setPosition(toSeek(e.clientX - r.left - TL_X0, pv.clip.Length)); }
      cvs.addEventListener('pointerdown', function (e) { if (!pv.clip || e.button !== 0) { return; } pv.drag = true; try { cvs.setPointerCapture(e.pointerId); } catch (x) { /* a synthetic event has no capture */ } seekFromEvent(e); });
      cvs.addEventListener('pointermove', function (e) { if (pv.drag) { seekFromEvent(e); } });
      function endDrag(e) { if (pv.drag) { seekFromEvent(e); pv.drag = false; try { cvs.releasePointerCapture(e.pointerId); } catch (x) { /* nothing held */ } } }
      cvs.addEventListener('pointerup', endDrag);
      cvs.addEventListener('pointercancel', function () { pv.drag = false; });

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
    menuStop: function () { return document.getElementById('timeline-wrap'); }
  });
})();
