// Clip Studio's shell and its Preview page, in the browser (the Mac proof, 11-28). Plain JavaScript, no framework, no build step.
// Every word and number comes from /api/preview (the engine's Preview-Model.ps1); what a record lacks is said in the words today's page uses.
// Text is only ever set with textContent and elements made with createElement: nothing from a record or a file name is parsed as HTML.
(function () {
  'use strict';
  var DOT = '·';
  var TL_X0 = 24, TL_W = 1292, LANE_TOP = 36, WAVE_MID = 160;
  var SVGNS = 'http://www.w3.org/2000/svg';

  // ---------- small helpers ----------
  function $(id) { return document.getElementById(id); }
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) { e.className = cls; } if (text !== undefined && text !== null) { e.textContent = String(text); } return e; }
  function clear(node) { while (node.firstChild) { node.removeChild(node.firstChild); } }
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

  // ---------- icons (drawn here: today's are a Windows-only icon font) ----------
  var ICONS = {
    menu: ['M4 7h16', 'M4 12h16', 'M4 17h16'],
    preview: ['M3.5 6.5h12v11h-12z', 'M15.5 10.5l5-3v9l-5-3'],
    home: ['M4 11l8-7 8 7', 'M6 9.5V20h4.5v-6h3v6H18V9.5'],
    search: ['M10.5 4.5a6 6 0 1 0 0 12a6 6 0 1 0 0-12z', 'M15 15l5 5'],
    stages: ['M9 6.5h11', 'M9 12h11', 'M9 17.5h11', 'M4.5 6.5h1', 'M4.5 12h1', 'M4.5 17.5h1'],
    library: ['M4.5 4v16', 'M8.5 4v16', 'M12 5.5l4.5 14.5'],
    post: ['M3.5 5l17 7-17 7 3-7z', 'M6.5 12h6'],
    brand: ['M12 3.5a8.5 8.5 0 1 0 0 17c1.5 0 2-1 1.4-2.2-.7-1.4.2-2.8 1.8-2.8H18a2.5 2.5 0 0 0 2.5-2.5A8.5 8.5 0 0 0 12 3.5z', 'M7.5 11.5h.01', 'M10 7.5h.01', 'M14.5 7.5h.01'],
    socials: ['M9 4.5a3.5 3.5 0 1 0 0 7a3.5 3.5 0 1 0 0-7z', 'M3 19.5c.6-3.4 3-5 6-5s5.4 1.6 6 5z', 'M16 5a3 3 0 0 1 0 6', 'M17.5 14.5c2 .5 3.2 2 3.5 4.5'],
    resolve: ['M13.5 4.5h6v6', 'M19.5 4.5l-8 8', 'M17.5 13.5v6h-13v-13h6'],
    settings: ['M12 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6z', 'M12 2.8l1.6 2.4 2.8-.6.6 2.8 2.4 1.6-1.3 2.5 1.3 2.5-2.4 1.6-.6 2.8-2.8-.6-1.6 2.4-1.6-2.4-2.8.6-.6-2.8L4.6 15.5 5.9 13 4.6 10.5 7 8.9l.6-2.8 2.8.6z'],
    check: ['M4.5 12.5l5 5 10-11'],
    left: ['M14.5 6l-6 6 6 6'],
    right: ['M9.5 6l6 6-6 6']
  };
  function icon(name, strokeW) {
    var s = document.createElementNS(SVGNS, 'svg'); s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); s.setAttribute('focusable', 'false');
    s.setAttribute('fill', 'none'); s.setAttribute('stroke', 'currentColor'); s.setAttribute('stroke-width', String(strokeW || 1.5)); s.setAttribute('stroke-linecap', 'round'); s.setAttribute('stroke-linejoin', 'round');
    (ICONS[name] || []).forEach(function (d) { var p = document.createElementNS(SVGNS, 'path'); p.setAttribute('d', d); s.appendChild(p); });
    return s;
  }

  // ---------- the side menu ----------
  // The ten pages in today's order, with today's names and hover text (Clip-Home.ps1). Only Preview is rebuilt in this proof.
  var PAGES = [
    { key: 'preview', name: 'Preview', icon: 'preview', count: 'Unseen', tip: 'The finished clips you have not heard yet, one at a time: the picture, its checks and its timeline.' },
    { key: 'home', name: 'Recordings', icon: 'home' },
    { key: 'review', name: 'Found clips', icon: 'search', count: 'Found' },
    { key: 'stages', name: 'Stages', icon: 'stages', tip: 'One recording, stage by stage: what each stage did to its clips, and what is waiting for you.' },
    { key: 'records', name: 'Library', icon: 'library', count: 'Unseen', dot: 'Unseen', tip: 'Every clip at every stage, and the finished ones to watch.' },
    { key: 'post', name: 'Post', icon: 'post', count: 'Posted', dot: 'Posted', tip: 'Clips saved as ready to post, one at a time onto TikTok.' },
    { key: 'brand', name: 'Brand', icon: 'brand', tip: 'Your look: the cover and headline style every clip gets.' },
    { key: 'socials', name: 'My socials', icon: 'socials', tip: 'Your handles, and the tag shown on your clips.' },
    { key: 'resolve', name: 'Resolve', icon: 'resolve', tip: 'DaVinci Resolve, fitted in here in the page.' },
    { key: 'settings', name: 'Settings', icon: 'settings' }
  ];
  var menu = { open: false, rows: {}, markPlaced: false, markY: null, page: 'preview' };

  function buildMenu() {
    $('menu-toggle').querySelector('.ico').appendChild(icon('menu'));
    var box = $('menu-rows');
    PAGES.forEach(function (p) {
      var b = el('button', 'menu-row'); b.type = 'button'; b.dataset.page = p.key;
      b.title = p.tip ? (p.name + ': ' + p.tip) : p.name;
      b.setAttribute('aria-label', p.name);
      var ic = el('span', 'ico'); ic.appendChild(icon(p.icon)); b.appendChild(ic);
      b.appendChild(el('span', 'name', p.name));
      var cnt = el('span', 'cnt'); b.appendChild(cnt);
      var dot = el('span', 'dot'); dot.hidden = true; b.appendChild(dot);
      b.addEventListener('click', function () { showPage(p.key); });
      box.appendChild(b);
      menu.rows[p.key] = { button: b, cnt: cnt, dot: dot, page: p };
    });
    $('menu-toggle').addEventListener('click', function () { setMenuOpen(!menu.open, true); });
  }
  function updateMenuCounts(d) {
    PAGES.forEach(function (p) {
      var r = menu.rows[p.key];
      var n = p.count ? Number(d[p.count] || 0) : 0;
      r.cnt.textContent = n > 0 ? '[' + n + ']' : '';
      if (p.dot) { r.dot.hidden = !(Number(d[p.dot] || 0) > 0); }
    });
  }
  // The mark: ONE element (the warm fill and its 2 px gold edge) that slides from the old page's row to the new one, 220 ms, ease in and out. The first time it is simply in place.
  function placeMark(animate) {
    var mark = $('menu-mark'), r = menu.rows[menu.page];
    if (!r) { mark.style.visibility = 'hidden'; menu.markPlaced = false; return; }
    var y = r.button.offsetTop, h = r.button.offsetHeight;
    mark.style.height = h + 'px';
    if (menu.markPlaced && menu.markY !== null && Math.abs(menu.markY - y) < 0.5) { return; }
    var first = !menu.markPlaced;
    menu.markY = y;
    if (first || !animate) {
      mark.classList.remove('moving'); mark.style.transform = 'translateY(' + y + 'px)';
      void mark.offsetWidth;       // the place is taken now, with no motion
    } else {
      mark.classList.add('moving'); mark.style.transform = 'translateY(' + y + 'px)';
    }
    mark.style.visibility = 'visible'; menu.markPlaced = true;
  }
  $('menu-mark') && $('menu-mark').addEventListener('transitionend', function (e) { if (e.propertyName === 'transform') { e.currentTarget.classList.remove('moving'); } });
  function setMenuOpen(open, animate) {
    menu.open = open;
    var m = $('side-menu');
    if (!animate) { m.style.transition = 'none'; }
    m.classList.toggle('open', open);
    if (!animate) { void m.offsetWidth; m.style.transition = ''; }
    $('menu-toggle').title = open ? 'Fold the menu' : 'Open the menu';
    $('menu-toggle').setAttribute('aria-expanded', open ? 'true' : 'false');
    setMenuReach();
  }
  // With the menu open on the Preview page it stops above the timeline, so no part of the timeline lies under it (Clip-Home.ps1 Set-MenuReach). Everywhere else it is as tall as the window.
  function setMenuReach() {
    var m = $('side-menu');
    if (menu.open && menu.page === 'preview') {
      var win = $('win').getBoundingClientRect(), tl = $('timeline-wrap').getBoundingClientRect();
      var y = tl.top - win.top - 1;
      m.style.bottom = 'auto'; m.style.height = Math.max(120, y - 14 - 1) + 'px';
    } else { m.style.height = ''; m.style.bottom = ''; }
  }
  function showPage(key) {
    var before = menu.page; menu.page = key;
    PAGES.forEach(function (p) { var b = menu.rows[p.key].button; if (p.key === key) { b.setAttribute('aria-current', 'page'); } else { b.removeAttribute('aria-current'); } });
    var onPreview = (key === 'preview');
    $('page-preview').hidden = !onPreview;
    var note = $('page-note');
    if (onPreview) { note.hidden = true; note.textContent = ''; }
    else { pause(); note.textContent = menu.rows[key].page.name + ': not rebuilt yet.'; note.hidden = false; }
    placeMark(before !== key);
    setMenuReach();
  }

  // ---------- the Preview page ----------
  var pv = { data: null, clip: null, idx: 0, count: 0, playing: false, drag: false, at: 0, raf: 0, loadSeq: 0 };
  var media = $('media');

  function setPlayLook() { $('pv-play-text').textContent = pv.playing ? 'PAUSE CLIP' : 'PLAY CLIP'; }
  function setWhich() {
    var w = $('pv-which');
    if (!pv.clip) { w.textContent = ''; return; }
    w.textContent = 'CLIP ' + (pv.idx + 1) + ' OF ' + pv.count + ' ' + DOT + ' ' + (pv.clip.Seen ? 'HEARD' : 'NOT YET HEARD');
  }
  function clipUrl(base, rel, extra) { return base + '?path=' + encodeURIComponent(rel) + (extra || ''); }

  function setPlayhead(t) {
    var c = pv.clip; var len = (c && c.Length > 0) ? c.Length : 0;
    var ph = $('playhead'), hd = $('playhead-top');
    if (ph && hd) { var x = TL_X0 + toX(t, len); ph.style.left = (x - 1) + 'px'; hd.style.left = (x - 6) + 'px'; }
    $('pv-timecode').textContent = timecode(t, c && c.Fps ? c.Fps : 0);
    var tl = $('pv-timeline'); tl.setAttribute('aria-valuenow', String(Math.round(t * 10) / 10));
  }
  function addAt(parent, node, left, top) { node.style.left = left + 'px'; if (top !== null && top !== undefined) { node.style.top = top + 'px'; } parent.appendChild(node); return node; }
  function buildTimeline(c) {
    var cv = $('pv-timeline'); clear(cv);
    if (!c || !(c.Length > 0) || !c.Timeline) {
      if (c) { var t0 = el('div', 'tl-note', 'Length unknown: the clip could not be measured.'); t0.style.fontFamily = 'var(--font)'; t0.style.fontSize = '13px'; t0.style.textTransform = 'none'; addAt(cv, t0, TL_X0, 20); }
      cv.setAttribute('aria-valuemax', '0'); return;
    }
    var tl = c.Timeline, len = c.Length;
    cv.setAttribute('aria-valuemax', String(Math.round(len * 10) / 10));
    (tl.Ticks || []).forEach(function (tk) {
      var e = el('div', 'tick', tk.Label);
      if (tk.T >= len - 0.0001) { e.classList.add('end'); addAt(cv, e, TL_X0 + tk.X - 60); } else { addAt(cv, e, TL_X0 + tk.X); }
    });
    (tl.Rects || []).forEach(function (r) {
      var b = el('div', 'block ' + (r.Kind === 'song' ? 'song' : 'you')); b.style.width = r.Width + 'px';
      b.appendChild(el('span', null, r.Label)); addAt(cv, b, TL_X0 + r.X);
    });
    if (!(c.Blocks && c.Blocks.length)) { addAt(cv, el('div', 'tl-note', 'No song and talk blocks on record for this clip.'), TL_X0, LANE_TOP + 16); }
    (tl.Bars || []).forEach(function (bar) {
      var r = el('div', 'bar ' + (bar.Kind === 'song' ? 'song' : 'you')); r.style.height = bar.H + 'px';
      addAt(cv, r, TL_X0 + bar.X, WAVE_MID - bar.H / 2);
    });
    if (c.Peaks === null) { addAt(cv, el('div', 'tl-note', 'The clip\'s sound could not be read.'), TL_X0, 150); }
    else if (!c.Peaks.length) { addAt(cv, el('div', 'tl-note', 'This clip has no sound.'), TL_X0, 150); }
    (tl.Markers || []).forEach(function (mk) { var d = el('div', 'marker'); d.title = mk.Text; addAt(cv, d, TL_X0 + mk.X - 5); });
    var ph = el('div'); ph.id = 'playhead'; cv.appendChild(ph);
    var hd = el('div'); hd.id = 'playhead-top'; cv.appendChild(hd);
  }
  function buildChecks(c) {
    var box = $('pv-checks'); clear(box);
    if (!c || !(c.Checks && c.Checks.length)) { box.appendChild(el('p', 'nochecks', 'No checks on record for this clip.')); return; }
    c.Checks.forEach(function (ck) {
      var row = el('div', 'check');
      row.appendChild(el('span', 'name', ck.Name ? ck.Name : 'A check with no name'));
      if (ck.Result === 'pass') { var p = el('span', 'pass'); p.appendChild(icon('check', 2)); p.setAttribute('aria-label', 'passed'); row.appendChild(p); }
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
    var e = $('pv-empty'); e.textContent = 'No finished clips to preview yet. A clip you make on Found clips shows up here.'; e.hidden = false;
    $('pv-picture').hidden = true; $('pv-lower').hidden = true; $('pv-blur').hidden = true;
    setWhich(); $('pv-checks-fig').textContent = ''; $('pv-checks-fig-box').hidden = true; $('pv-len-fig').textContent = '';
    buildChecks(null); buildTimeline(null); $('pv-timecode').textContent = timecode(0, 0);
    ['pv-play', 'pv-prev', 'pv-next'].forEach(function (id) { $(id).disabled = true; });
    media.removeAttribute('src'); media.load();
  }
  function showClip(d) {
    pause();
    pv.data = d; pv.count = d.Count;
    updateMenuCounts(d);
    $('status-line').textContent = d.Status || '';
    var c = d.Clip;
    if (!c) { showNone(); return; }
    pv.clip = c; pv.idx = c.Index; pv.at = 0;
    $('pv-empty').hidden = true; $('pv-picture').hidden = false; $('pv-lower').hidden = false;
    setWhich();
    var where = $('pv-where'); where.textContent = c.RecClock ? (c.RecClock + ' IN THE RECORDING') : ''; where.hidden = !c.RecClock;
    var title = $('pv-title'); title.textContent = c.Title ? c.Title.toUpperCase() : 'NO HEADLINE YET'; if (c.Title) { title.title = c.Title; } else { title.removeAttribute('title'); }
    var parts = []; if (c.Opening) { parts.push(c.Opening); } if (c.SongPct !== null && c.SongPct !== undefined) { parts.push(c.SongPct + '% song'); }
    if (c.Length !== null && c.Length !== undefined) { var secs = roundEven(c.Length); parts.push(secs + ' second' + (secs !== 1 ? 's' : '')); }
    var nums = $('pv-numbers'); nums.textContent = parts.join(' ' + DOT + ' '); nums.hidden = !parts.length;
    $('pv-checks-fig').textContent = c.ChecksTotal > 0 ? (c.ChecksPassed + '/' + c.ChecksTotal) : ''; $('pv-checks-fig-box').hidden = !(c.ChecksTotal > 0);
    $('pv-len-fig').textContent = c.LengthText || '';
    buildChecks(c);
    $('pv-play').disabled = false; $('pv-prev').disabled = !(pv.idx > 0); $('pv-next').disabled = !(pv.idx < pv.count - 1);
    // the picture: one real decoded frame under the video and, blurred, at the sides; then the video itself, paused on its first frame
    var still = clipUrl('/media/still', c.Rel, '&at=0.5');
    var poster = $('pv-poster'), blur = $('pv-blur');
    poster.hidden = true; blur.hidden = true;
    poster.onload = function () { poster.hidden = false; }; blur.onload = function () { blur.hidden = false; };
    poster.src = still; blur.src = still;
    buildTimeline(c); setPlayhead(0);
    media.volume = 0.6;
    media.src = clipUrl('/media/clip', c.Rel);
    media.load();
  }
  function load(i) {
    var seq = ++pv.loadSeq;
    return fetch('/api/preview?clip=' + encodeURIComponent(String(i)), { credentials: 'same-origin', cache: 'no-store' })
      .then(function (r) { if (!r.ok) { throw new Error('the page could not read the clips (' + r.status + ')'); } return r.json(); })
      .then(function (d) { if (seq === pv.loadSeq) { showClip(d); } return d; })
      .catch(function (err) { var e = $('pv-empty'); e.textContent = String(err && err.message ? err.message : err); e.hidden = false; });
  }

  // ---------- behaviour ----------
  function tick() { if (!pv.playing) { pv.raf = 0; return; } if (!pv.drag) { pv.at = media.currentTime; setPlayhead(pv.at); } pv.raf = requestAnimationFrame(tick); }
  function play() {
    if (!pv.clip) { return; }
    if (media.duration && media.currentTime >= media.duration - 0.3) { media.currentTime = 0; }
    var p = media.play();
    pv.playing = true; setPlayLook(); if (!pv.raf) { pv.raf = requestAnimationFrame(tick); }
    if (p && p.catch) { p.catch(function () { pv.playing = false; setPlayLook(); }); }
  }
  function pause() { if (!media.paused) { media.pause(); } pv.playing = false; setPlayLook(); }
  function togglePlay() { if (pv.playing) { pause(); } else { play(); } }
  function setPosition(t) {
    var c = pv.clip; if (!c) { return; }
    if (c.Length > 0) { t = Math.max(0, Math.min(t, c.Length)); }
    pv.at = t;
    if (media.currentSrc) { try { media.currentTime = t; } catch (e) { /* not seekable yet: the playhead still moves */ } }
    setPlayhead(t);
  }
  function prev() { if (pv.idx > 0) { load(pv.idx - 1); } }
  function next() { if (pv.idx >= 0 && pv.idx < pv.count - 1) { load(pv.idx + 1); } }

  $('pv-play').addEventListener('click', togglePlay);
  $('pv-prev').addEventListener('click', prev);
  $('pv-next').addEventListener('click', next);
  media.addEventListener('ended', function () { pause(); setPlayhead(media.currentTime); });
  media.addEventListener('seeked', function () { if (!pv.playing) { setPlayhead(media.currentTime); } });
  media.addEventListener('error', function () { if (pv.clip) { $('pv-numbers').textContent = 'This video cannot be played here. Use Show file in the Library instead.'; $('pv-numbers').hidden = false; } });
  document.addEventListener('keydown', function (e) {
    if (menu.page !== 'preview' || e.altKey || e.ctrlKey || e.metaKey) { return; }
    if (e.key === ' ' || e.code === 'Space') { e.preventDefault(); togglePlay(); }
    else if (e.key === 'ArrowLeft') { e.preventDefault(); prev(); }
    else if (e.key === 'ArrowRight') { e.preventDefault(); next(); }
  });
  // the timeline: a press or a drag anywhere on it seeks
  var cvs = $('pv-timeline');
  function seekFromEvent(e) { if (!pv.clip || !(pv.clip.Length > 0)) { return; } var r = cvs.getBoundingClientRect(); setPosition(toSeek(e.clientX - r.left - TL_X0, pv.clip.Length)); }
  cvs.addEventListener('pointerdown', function (e) { if (!pv.clip || e.button !== 0) { return; } pv.drag = true; try { cvs.setPointerCapture(e.pointerId); } catch (x) { /* a synthetic event has no capture */ } seekFromEvent(e); });
  cvs.addEventListener('pointermove', function (e) { if (pv.drag) { seekFromEvent(e); } });
  function endDrag(e) { if (pv.drag) { seekFromEvent(e); pv.drag = false; try { cvs.releasePointerCapture(e.pointerId); } catch (x) { /* nothing held */ } } }
  cvs.addEventListener('pointerup', endDrag);
  cvs.addEventListener('pointercancel', function () { pv.drag = false; });

  // ---------- start ----------
  buildMenu();
  $('pv-prev').appendChild(icon('left')); $('pv-prev').appendChild(document.createTextNode('Previous'));
  $('pv-next').appendChild(icon('right')); $('pv-next').appendChild(document.createTextNode('Next'));
  var q = new URLSearchParams(location.search);
  setMenuOpen(q.get('menu') === 'open', false);
  showPage('preview');
  var startAt = 0; var qc = parseInt(q.get('clip') || '1', 10); if (qc >= 1) { startAt = qc - 1; }
  if (location.search.indexOf('t=') >= 0 && window.history && history.replaceState) {      // the token has done its job (it is in a cookie now): take it out of the address bar
    var keep = new URLSearchParams(location.search); keep.delete('t'); var s = keep.toString(); history.replaceState(null, '', location.pathname + (s ? '?' + s : ''));
  }
  load(startAt).then(function () { setMenuReach(); document.documentElement.setAttribute('data-ready', '1'); document.dispatchEvent(new CustomEvent('cs-ready')); });
  window.addEventListener('resize', function () { setMenuReach(); placeMark(false); });
  window.ClipStudioPage = { timecode: timecode, state: pv, menu: menu, showPage: showPage, setMenuOpen: setMenuOpen, setPosition: setPosition };
})();
