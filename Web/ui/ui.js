// Clip Studio's shared components (the Control room look), for every page. Plain JavaScript, no framework. Loaded once by the shell before any page: window.ClipUI.
// Every maker returns a real element (or an object with .root) built with createElement; text is only ever set with textContent. No component builds HTML from a string.
// The look is in ui.css. Which one to use when: see the builder's guide (D:\Projects\jarvis\data\ops\forge\web-page-builders-guide.md).
(function () {
  'use strict';
  var SVGNS = 'http://www.w3.org/2000/svg';

  // ---------- the basics ----------
  // el('div', 'cls', 'text') or el('div', { cls: 'a b', text: 't', title: 'tip', attrs: { role: 'x' }, on: { click: fn } }, [children])
  function el(tag, opt, text) {
    var e = document.createElement(tag);
    if (typeof opt === 'string') { e.className = opt; }
    else if (opt) {
      if (opt.cls) { e.className = opt.cls; }
      if (opt.id) { e.id = opt.id; }
      if (opt.text !== undefined && opt.text !== null) { e.textContent = String(opt.text); }
      if (opt.title) { e.title = opt.title; }
      if (opt.attrs) { Object.keys(opt.attrs).forEach(function (k) { e.setAttribute(k, String(opt.attrs[k])); }); }
      if (opt.on) { Object.keys(opt.on).forEach(function (k) { e.addEventListener(k, opt.on[k]); }); }
    }
    if (Array.isArray(text)) { text.forEach(function (c) { if (c) { e.appendChild(c); } }); }
    else if (text !== undefined && text !== null) { e.textContent = String(text); }
    return e;
  }
  function clear(node) { while (node.firstChild) { node.removeChild(node.firstChild); } }

  // Icons are drawn (1.5 px lines): today's are the Windows-only Segoe Fluent Icons font. Add a shape here, never an icon font or a picture from outside.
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
    right: ['M9.5 6l6 6-6 6'],
    chevron: ['M9 5l7 7-7 7'],
    play: ['M7 4.5v15l12-7.5z'],
    pause: ['M7.5 5v14', 'M16.5 5v14'],
    stop: ['M6 6h12v12H6z'],
    trash: ['M4.5 7h15', 'M9.5 7V4.5h5V7', 'M6.5 7l1 13h9l1-13'],
    save: ['M5 4.5h11l3 3v12H5z', 'M8 4.5v5h7v-5', 'M8 19.5v-6h8v6'],
    refresh: ['M19 12a7 7 0 1 1-2.1-5', 'M19 4.5v4h-4'],
    flag: ['M6 20.5v-16', 'M6 5h11l-2 4 2 4H6'],
    scissors: ['M7 6.5a2.5 2.5 0 1 0 0 .01z', 'M7 17.5a2.5 2.5 0 1 0 0 .01z', 'M9 8l11 9', 'M9 16l11-9'],
    plus: ['M12 5v14', 'M5 12h14'],
    minus: ['M5 12h14'],
    folder: ['M3.5 6.5h6l2 2h9v10h-17z']
  };
  function icon(name, strokeW) {
    var s = document.createElementNS(SVGNS, 'svg'); s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); s.setAttribute('focusable', 'false');
    s.setAttribute('fill', 'none'); s.setAttribute('stroke', 'currentColor'); s.setAttribute('stroke-width', String(strokeW || 1.5)); s.setAttribute('stroke-linecap', 'round'); s.setAttribute('stroke-linejoin', 'round');
    (ICONS[name] || []).forEach(function (d) { var p = document.createElementNS(SVGNS, 'path'); p.setAttribute('d', d); s.appendChild(p); });
    return s;
  }
  // The full sentence of a shortened label: shown on hover (title) and read by a screen reader. Use it whenever a label is shorter than what it means.
  function tip(node, fullText) { if (fullText) { node.title = fullText; node.setAttribute('aria-description', fullText); } return node; }
  function shortLabel(shortText, fullText, cls) { return tip(el('span', 'ui-short' + (cls ? ' ' + cls : ''), shortText), fullText); }

  // ---------- labels and panels ----------
  function sectionLabel(text, opt) { var h = el((opt && opt.tag) || 'h2', 'ui-label', text); if (opt && opt.tip) { tip(h, opt.tip); } return h; }
  function panel(children, opt) { var p = el('div', 'ui-panel' + (opt && opt.cls ? ' ' + opt.cls : ''), children || []); return p; }
  function rule() { return el('div', 'ui-rule'); }

  // ---------- buttons ----------
  // mainButton('Play clip', { hint: 'SPACE', onClick, tip }): ONE per page, gold, the next thing to do. With a hint the words sit left and the hint right (PLAY CLIP ... SPACE).
  // No icon and no arrow on it (the audit, ruling 13): the words say it. Its words show in capitals (button words keep them).
  function mainButton(text, opt) {
    opt = opt || {};
    var b = el('button', 'ui-main' + (opt.hint ? '' : ' centred')); b.type = 'button';
    var words = el('span', { cls: 'words' }); words.appendChild(document.createTextNode(text)); b.appendChild(words);
    if (opt.hint) { b.appendChild(el('span', 'hint', opt.hint)); }
    if (opt.tip) { tip(b, opt.tip); }
    if (opt.onClick) { b.addEventListener('click', opt.onClick); }
    b.setText = function (t) { words.lastChild.textContent = t; };
    return b;
  }
  // button('Refresh', { icon: 'refresh', size: 'big' | 'small', onClick, tip }): the secondary hairline button
  function button(text, opt) {
    opt = opt || {};
    var b = el('button', 'ui-pill' + (opt.size ? ' ' + opt.size : '') + (opt.cls ? ' ' + opt.cls : '')); b.type = 'button';
    if (opt.icon) { b.appendChild(icon(opt.icon)); }
    var t = document.createTextNode(text); b.appendChild(t);
    if (opt.tip) { tip(b, opt.tip); }
    if (opt.onClick) { b.addEventListener('click', opt.onClick); }
    b.setText = function (s) { t.textContent = s; };
    return b;
  }
  // stopButton('Stop', ...): red words, for stopping a job or anything that destroys. A delete goes through confirmButton.
  function stopButton(text, opt) { opt = opt || {}; var b = button(text, { icon: opt.icon || 'stop', size: opt.size, onClick: opt.onClick, tip: opt.tip, cls: 'ui-stop' }); return b; }
  // The confirm step, the app's own two-press way (Clip-Home's "Delete recording"): the first press arms it (red, asks again) for a few seconds; the second does it.
  // Never a browser dialog. confirmButton('Delete clip', { ask: 'Press again to delete', ms: 4000, onConfirm })
  function confirmButton(text, opt) {
    opt = opt || {};
    var wrap = el('span', 'ui-confirm'); var b = button(text, { icon: opt.icon || 'trash', size: opt.size, cls: 'ui-stop', tip: opt.tip }); var ask = el('span', 'ask'); ask.hidden = true;
    var timer = 0;
    function disarm() { clearTimeout(timer); timer = 0; b.classList.remove('ui-armed'); b.setText(text); ask.hidden = true; ask.textContent = ''; b.removeAttribute('aria-describedby'); }
    b.addEventListener('click', function () {
      if (!timer) { b.classList.add('ui-armed'); b.setText(opt.armedText || (text + ': press again')); ask.textContent = opt.ask || 'Press again to do it. It cannot be undone.'; ask.hidden = false; timer = setTimeout(disarm, opt.ms || 4000); return; }
      disarm(); if (opt.onConfirm) { opt.onConfirm(); }
    });
    wrap.appendChild(b); wrap.appendChild(ask); wrap.button = b; wrap.disarm = disarm;
    return wrap;
  }

  // ---------- toggle ----------
  // toggle({ text: 'Burn spoken words into the clips', sub: 'Adds roughly ...', on: true, onChange(on) }) -> .root, .get(), .set(on)
  function toggle(opt) {
    opt = opt || {};
    var root = el('div', 'ui-toggle'); var words = el('div', 'words');
    var lab = el('div', 'text', opt.text || ''); words.appendChild(lab); if (opt.sub) { words.appendChild(el('div', 'ui-sub', opt.sub)); }
    var sw = el('button', { cls: 'ui-switch', attrs: { role: 'switch', 'aria-checked': opt.on ? 'true' : 'false', 'aria-label': opt.text || '' } }); sw.type = 'button';
    if (opt.tip) { tip(root, opt.tip); }
    root.appendChild(words); root.appendChild(sw);
    function get() { return sw.getAttribute('aria-checked') === 'true'; }
    function set(on) { sw.setAttribute('aria-checked', on ? 'true' : 'false'); }
    function flip() { if (sw.disabled) { return; } set(!get()); if (opt.onChange) { opt.onChange(get()); } }
    sw.addEventListener('click', function (e) { e.stopPropagation(); flip(); });
    words.addEventListener('click', flip);
    return { root: root, button: sw, get: get, set: set, setDisabled: function (d) { sw.disabled = !!d; } };
  }

  // ---------- tab strip and segmented choice ----------
  // items: [{ value: 'info', text: 'Info', tip }]. tabs() switches what is shown (role tab); segmented() picks a value (role radio). Arrow keys move the choice.
  function choiceRow(kind, items, opt) {
    opt = opt || {};
    var root = el('div', { cls: (kind === 'tabs' ? 'ui-tabs' : 'ui-seg') + (opt.fill ? ' fill' : ''), attrs: { role: kind === 'tabs' ? 'tablist' : 'radiogroup' } });
    if (opt.label) { root.setAttribute('aria-label', opt.label); }
    var btns = []; var value = opt.value;
    var mark = kind === 'tabs' ? 'aria-selected' : 'aria-checked';
    items.forEach(function (it) {
      var b = el('button', { attrs: { role: kind === 'tabs' ? 'tab' : 'radio' } }, it.text); b.type = 'button'; b.dataset.value = it.value;
      if (it.tip) { tip(b, it.tip); }
      b.addEventListener('click', function () { choose(it.value, true); });
      b.addEventListener('keydown', function (e) {
        var i = btns.indexOf(b), j = -1;
        if (e.key === 'ArrowRight' || e.key === 'ArrowDown') { j = (i + 1) % btns.length; } else if (e.key === 'ArrowLeft' || e.key === 'ArrowUp') { j = (i - 1 + btns.length) % btns.length; }
        if (j >= 0) { e.preventDefault(); btns[j].focus(); choose(btns[j].dataset.value, true); }
      });
      btns.push(b); root.appendChild(b);
    });
    function paint() { btns.forEach(function (b) { var on = b.dataset.value === String(value); b.setAttribute(mark, on ? 'true' : 'false'); b.tabIndex = on ? 0 : -1; }); if (!btns.some(function (b) { return b.tabIndex === 0; }) && btns.length) { btns[0].tabIndex = 0; } }
    function choose(v, fromUser) { var changed = String(v) !== String(value); value = v; paint(); if (fromUser && changed && opt.onChange) { opt.onChange(v); } }
    paint();
    return { root: root, get: function () { return value; }, set: function (v) { choose(v, false); }, buttons: btns };
  }
  function tabs(items, opt) { return choiceRow('tabs', items, opt); }
  function segmented(items, opt) { return choiceRow('seg', items, opt); }

  // ---------- text field ----------
  // textField({ label: 'Headline', value, placeholder, multiline, maxLength, onInput(v), onChange(v) }) -> .root, .input, .get(), .set(v)
  function textField(opt) {
    opt = opt || {};
    var root = el('label', 'ui-field');
    if (opt.label) { root.appendChild(el('span', 'ui-field-label', opt.label)); }
    var inp = el(opt.multiline ? 'textarea' : 'input', 'ui-input'); if (!opt.multiline) { inp.type = opt.type || 'text'; } else { inp.rows = opt.rows || 2; }
    if (opt.placeholder) { inp.placeholder = opt.placeholder; }
    if (opt.maxLength) { inp.maxLength = opt.maxLength; }
    if (opt.label && !opt.ariaLabel) { inp.setAttribute('aria-label', opt.label); } else if (opt.ariaLabel) { inp.setAttribute('aria-label', opt.ariaLabel); }
    inp.value = opt.value || '';
    if (opt.onInput) { inp.addEventListener('input', function () { opt.onInput(inp.value); }); }
    if (opt.onChange) { inp.addEventListener('change', function () { opt.onChange(inp.value); }); }
    root.appendChild(inp);
    return { root: root, input: inp, get: function () { return inp.value; }, set: function (v) { inp.value = v === undefined || v === null ? '' : String(v); } };
  }

  // ---------- number stepper ----------
  // stepper({ text: 'Clips per recording', sub, value: 8, min: 1, max: 30, step: 1, onChange(n) }) -> .root, .get(), .set(n)
  function stepper(opt) {
    opt = opt || {};
    var min = opt.min !== undefined ? opt.min : -Infinity, max = opt.max !== undefined ? opt.max : Infinity, step = opt.step || 1, value = Number(opt.value || 0);
    var root = el('div', 'ui-stepper'); var words = el('div', 'words'); words.appendChild(el('div', 'text', opt.text || '')); if (opt.sub) { words.appendChild(el('div', 'ui-sub', opt.sub)); }
    var box = el('div', 'box');
    var dn = el('button', { attrs: { 'aria-label': 'Less' } }, '-'); dn.type = 'button';
    var inp = el('input', { attrs: { inputmode: 'numeric', 'aria-label': opt.text || 'Number' } });
    var up = el('button', { attrs: { 'aria-label': 'More' } }, '+'); up.type = 'button';
    box.appendChild(dn); box.appendChild(inp); box.appendChild(up); root.appendChild(words); root.appendChild(box);
    function paint() { inp.value = String(value); dn.disabled = value <= min; up.disabled = value >= max; }
    function set(n, fromUser) { n = Number(n); if (!isFinite(n)) { paint(); return; } n = Math.max(min, Math.min(max, Math.round(n / step) * step)); var ch = n !== value; value = n; paint(); if (fromUser && ch && opt.onChange) { opt.onChange(value); } }
    dn.addEventListener('click', function () { set(value - step, true); });
    up.addEventListener('click', function () { set(value + step, true); });
    inp.addEventListener('change', function () { set(inp.value, true); });
    inp.addEventListener('keydown', function (e) { if (e.key === 'ArrowUp') { e.preventDefault(); set(value + step, true); } else if (e.key === 'ArrowDown') { e.preventDefault(); set(value - step, true); } });
    paint();
    return { root: root, get: function () { return value; }, set: function (n) { set(n, false); } };
  }

  // ---------- list rows ----------
  // list({ label, onPick(item, index) }) -> .root, .setItems([{ title, sub, chips: [{ text, kind }], tip, data }]), .choose(i), .chosen()
  // A row is a button; the chosen row carries aria-selected. Up and Down move the choice.
  function chip(text, kind) { return el('span', 'ui-chip' + (kind ? ' ' + kind : ''), text); }
  function listRow(item) {
    var b = el('button', { cls: 'ui-row', attrs: { role: 'option', 'aria-selected': 'false' } }); b.type = 'button';
    b.appendChild(el('span', 'title', item.title || ''));
    if (item.sub) { b.appendChild(el('span', 'ui-sub', item.sub)); }
    if (item.chips && item.chips.length) { var cs = el('span', 'chips'); item.chips.forEach(function (c) { cs.appendChild(chip(c.text, c.kind)); }); b.appendChild(cs); }
    if (item.tip) { tip(b, item.tip); }
    return b;
  }
  function list(opt) {
    opt = opt || {};
    var root = el('div', { cls: 'ui-list', attrs: { role: 'listbox' } }); if (opt.label) { root.setAttribute('aria-label', opt.label); }
    var rows = [], items = [], at = -1;
    function choose(i, fromUser) {
      if (i < 0 || i >= rows.length) { return; } at = i;
      rows.forEach(function (r, k) { r.setAttribute('aria-selected', k === i ? 'true' : 'false'); r.tabIndex = k === i ? 0 : -1; });
      if (fromUser && opt.onPick) { opt.onPick(items[i], i); }
    }
    function setItems(list_, make) {
      clear(root); rows = []; items = list_ || []; at = -1;
      items.forEach(function (it, i) {
        var r = (make || opt.make || listRow)(it); r.setAttribute('role', 'option'); r.setAttribute('aria-selected', 'false'); r.tabIndex = i === 0 ? 0 : -1;
        r.addEventListener('click', function () { choose(i, true); });
        r.addEventListener('keydown', function (e) { var j = -1; if (e.key === 'ArrowDown' || e.key === 'ArrowRight') { j = Math.min(rows.length - 1, i + 1); } else if (e.key === 'ArrowUp' || e.key === 'ArrowLeft') { j = Math.max(0, i - 1); } if (j >= 0 && j !== i) { e.preventDefault(); rows[j].focus(); choose(j, true); } });
        rows.push(r); root.appendChild(r);
      });
    }
    return { root: root, setItems: setItems, choose: function (i) { choose(i, false); }, chosen: function () { return at; } };
  }
  // clipCard({ still: '/media/still?path=...', title, chips: [{ text: 'Mixed' }, { text: 'New', kind: 'dot' }], wide }): for list({ make: ClipUI.clipCard })
  function clipCard(item) {
    var b = el('button', { cls: 'ui-card' + (item.wide ? ' wide' : '') }); b.type = 'button';
    var st = el('span', 'still'); if (item.still) { var im = el('img', { attrs: { alt: '' } }); im.src = item.still; im.loading = 'lazy'; st.appendChild(im); } b.appendChild(st);
    b.appendChild(el('span', 'title', item.title || ''));
    var cs = el('span', 'chips'); (item.chips || []).forEach(function (c) { cs.appendChild(chip(c.text, c.kind)); }); b.appendChild(cs);
    if (item.tip) { tip(b, item.tip); }
    return b;
  }
  function cardList(opt) { opt = opt || {}; var l = list({ label: opt.label, onPick: opt.onPick, make: clipCard }); l.root.classList.add('ui-cards'); return l; }

  // ---------- fold ("More") ----------
  // fold('More', function (body) { body.appendChild(...) }, { open: false }) -> .root, .open(bool). The body is built when it first opens.
  function fold(text, build, opt) {
    opt = opt || {};
    var root = el('div', 'ui-fold'); var b = el('button', { attrs: { 'aria-expanded': 'false' } }); b.type = 'button';
    b.appendChild(icon('chevron', 2)); b.appendChild(document.createTextNode(text));
    var body = el('div', 'body'); body.hidden = true; var built = false;
    function open(o) { if (o && !built && build) { build(body); built = true; } body.hidden = !o; b.setAttribute('aria-expanded', o ? 'true' : 'false'); }
    b.addEventListener('click', function () { open(body.hidden); });
    root.appendChild(b); root.appendChild(body); if (opt.tip) { tip(b, opt.tip); }
    open(!!opt.open);
    return { root: root, body: body, open: open };
  }

  // ---------- the video player block (the Preview's monitor, reusable) ----------
  // videoBlock({ width: 880, height: 560, pictureWidth: 315, onTime(t), onEnded() }) -> { root, picture, video, poster, blur, note, load(rel), play(), pause(), toggle(), seek(t), playing() }
  // The finished clip comes from /media/clip (HTTP Range, so it seeks) and the still under it, blurred at the sides, from /media/still.
  function videoBlock(opt) {
    opt = opt || {};
    // The sides of a tall clip are the plain stage colour (the audit, ruling 5: no blurred copy of the clip behind it). blur: true draws the approved look's blurred sides
    // (kept only for the side-by-side comparison; a page never asks for it).
    var root = el('div', 'ui-video'); var blur = null; if (opt.blur) { blur = el('img', { cls: 'blur', attrs: { alt: '' } }); blur.hidden = true; }
    var picture = el('div', 'picture'); var poster = el('img', { attrs: { alt: '' } }); poster.hidden = true;
    var video = el('video'); video.preload = 'metadata'; video.setAttribute('playsinline', '');
    var note = el('p', 'note'); note.hidden = true;
    picture.appendChild(poster); picture.appendChild(video); if (blur) { root.appendChild(blur); } root.appendChild(picture); root.appendChild(note);
    if (opt.width) { root.style.width = opt.width + 'px'; root.style.height = opt.height + 'px'; var pw = opt.pictureWidth || Math.round(opt.height * 9 / 16); picture.style.width = pw + 'px'; picture.style.height = opt.height + 'px'; picture.style.left = ((opt.width - pw) / 2) + 'px'; }
    var state = { playing: false, raf: 0 };
    function tick() { if (!state.playing) { state.raf = 0; return; } if (opt.onTime) { opt.onTime(video.currentTime); } state.raf = requestAnimationFrame(tick); }
    function play() { if (video.duration && video.currentTime >= video.duration - 0.3) { video.currentTime = 0; } var p = video.play(); state.playing = true; if (!state.raf) { state.raf = requestAnimationFrame(tick); } if (opt.onPlay) { opt.onPlay(); } if (p && p.catch) { p.catch(function () { state.playing = false; if (opt.onPause) { opt.onPause(); } }); } }
    function pause() { if (!video.paused) { video.pause(); } state.playing = false; if (opt.onPause) { opt.onPause(); } }
    function load(rel, still) {
      pause(); poster.hidden = true; if (blur) { blur.hidden = true; } note.hidden = true;
      if (!rel) { video.removeAttribute('src'); video.load(); return; }
      var s = still || ('/media/still?path=' + encodeURIComponent(rel) + '&at=0.5');
      poster.onload = function () { poster.hidden = false; }; poster.src = s;
      if (blur) { blur.onload = function () { blur.hidden = false; }; blur.src = s; }
      video.volume = 0.6; video.src = '/media/clip?path=' + encodeURIComponent(rel); video.load();
    }
    function seek(t) { if (video.currentSrc) { try { video.currentTime = t; } catch (e) { /* not seekable yet */ } } }
    video.addEventListener('ended', function () { pause(); if (opt.onEnded) { opt.onEnded(); } });
    video.addEventListener('seeked', function () { if (!state.playing && opt.onTime) { opt.onTime(video.currentTime); } });
    video.addEventListener('error', function () { if (video.getAttribute('src')) { tip(note, 'This video cannot be played here. Use Show file in the Library instead.'); note.textContent = 'This video cannot play here. Use Show file in the Library.'; if (opt.onError) { opt.onError(); } else { note.hidden = false; } } });
    return { root: root, picture: picture, video: video, poster: poster, blur: blur, note: note, load: load, play: play, pause: pause, toggle: function () { if (state.playing) { pause(); } else { play(); } }, seek: seek, playing: function () { return state.playing; } };
  }
  // transport(block): today's Library player row: [PLAY] the seek bar  0:00 / 0:13
  function fmt(t) { if (!(t >= 0)) { t = 0; } var m = Math.floor(t / 60), s = Math.floor(t % 60); return m + ':' + (s < 10 ? '0' : '') + s; }
  function transport(block) {
    var row = el('div', 'ui-transport'); var b = button('Play', { icon: 'play' }); var bar = el('input', { attrs: { type: 'range', min: '0', max: '1000', value: '0', 'aria-label': 'Where in the clip' } }); var time = el('span', 'time', '0:00 / 0:00');
    row.appendChild(b); row.appendChild(bar); row.appendChild(time);
    var v = block.video;
    function paint() { var d = v.duration || 0; time.textContent = fmt(v.currentTime) + ' / ' + fmt(d); if (d > 0 && document.activeElement !== bar) { bar.value = String(Math.round(v.currentTime / d * 1000)); } }
    v.addEventListener('timeupdate', paint); v.addEventListener('loadedmetadata', paint); v.addEventListener('play', function () { b.setText('Pause'); }); v.addEventListener('pause', function () { b.setText('Play'); });
    b.addEventListener('click', function () { block.toggle(); });
    bar.addEventListener('input', function () { var d = v.duration || 0; if (d > 0) { block.seek(Number(bar.value) / 1000 * d); } });
    return { root: row, button: b, bar: bar, time: time };
  }

  // ---------- status line and toast ----------
  // statusLine() -> .root, .set(text, kind) where kind is '' | 'bad' | 'good'. A page's own line under its main button (what happened, what is running).
  function statusLine() { var p = el('div', { cls: 'ui-status', attrs: { role: 'status', 'aria-live': 'polite' } }); return { root: p, set: function (t, kind) { p.textContent = t || ''; p.className = 'ui-status' + (kind ? ' ' + kind : ''); } }; }
  // toast('Saved.', { kind: 'bad', ms: 3500 }): a short note at the foot of the window that goes by itself.
  function toast(text, opt) {
    opt = opt || {};
    var box = document.getElementById('ui-toasts'); if (!box) { box = el('div', { id: 'ui-toasts', attrs: { role: 'status', 'aria-live': 'polite' } }); (document.getElementById('win') || document.body).appendChild(box); }
    var t = el('div', 'ui-toast' + (opt.kind ? ' ' + opt.kind : ''), text); box.appendChild(t);
    requestAnimationFrame(function () { t.classList.add('shown'); });
    setTimeout(function () { t.classList.remove('shown'); setTimeout(function () { if (t.parentNode) { t.parentNode.removeChild(t); } }, 200); }, opt.ms || 3500);
    return t;
  }

  window.ClipUI = {
    el: el, clear: clear, icon: icon, tip: tip, shortLabel: shortLabel,
    sectionLabel: sectionLabel, panel: panel, rule: rule,
    mainButton: mainButton, button: button, stopButton: stopButton, confirmButton: confirmButton,
    toggle: toggle, tabs: tabs, segmented: segmented, textField: textField, stepper: stepper,
    chip: chip, listRow: listRow, list: list, clipCard: clipCard, cardList: cardList, fold: fold,
    videoBlock: videoBlock, transport: transport, statusLine: statusLine, toast: toast, formatTime: fmt
  };
})();
