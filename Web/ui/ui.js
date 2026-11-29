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
    folder: ['M3.5 6.5h6l2 2h9v10h-17z'],
    // the editor's tools (asked of FORGE by the editor's builder): back to the start, undo and redo an edit, delete left and right of the playhead
    tostart: ['M6.5 5.5v13', 'M17.5 6l-7 6 7 6'],
    undo: ['M9 6.5L4.5 11 9 15.5', 'M4.5 11h9a5.5 5.5 0 0 1 0 11h-2'],
    redo: ['M15 6.5l4.5 4.5-4.5 4.5', 'M19.5 11h-9a5.5 5.5 0 0 0 0 11h2'],
    cutleft: ['M4.5 6.5h15v11h-15z', 'M10 6.5v11'],
    cutright: ['M4.5 6.5h15v11h-15z', 'M14 6.5v11']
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
  // emptyLine('No clips yet.', 'the whole sentence'): an empty state is one grey line at the top left of where the content would be (the audit, ruling 18). Nothing centred, no icon.
  function emptyLine(text, full) { var p = el('p', 'ui-empty', text); if (full) { tip(p, full); } return p; }

  // ---------- buttons ----------
  // mainButton('Play clip', { hint: 'SPACE', onClick, tip }): ONE per page, gold, the next thing to do. With a hint the words sit left and the hint right (PLAY CLIP ... SPACE).
  // No icon and no arrow on it (the audit, ruling 13): the words say it. Its words show in capitals (button words keep them).
  // With confirm: { armedText, ask, ms } it takes two presses (anything that posts, sends or cannot be undone): the first press arms it (its words say "... : press
  // again", outlined, not red: red is only for deleting and stopping), the second runs onClick; it disarms by itself after ms (4 s). b.disarm(), b.armed().
  // A page that must check something before arming (Post asks Claude's question first) gives confirm.before: function () { return true to arm, false to stop }.
  function mainButton(text, opt) {
    opt = opt || {};
    var b = el('button', 'ui-main' + (opt.hint ? '' : ' centred')); b.type = 'button';
    var words = el('span', { cls: 'words' }); words.appendChild(document.createTextNode(text)); b.appendChild(words);
    if (opt.hint) { b.appendChild(el('span', 'hint', opt.hint)); }
    if (opt.tip) { tip(b, opt.tip); }
    var label = text, timer = 0, c = opt.confirm, askEl = null;
    if (c) { askEl = el('span', { cls: 'ui-ask', attrs: { 'aria-live': 'polite' } }); askEl.hidden = true; b.askLine = askEl; }
    function disarm() { if (!timer) { return; } clearTimeout(timer); timer = 0; b.classList.remove('ui-armed'); words.lastChild.textContent = label; if (askEl) { askEl.hidden = true; askEl.textContent = ''; } }
    b.addEventListener('click', function (e) {
      if (c && !timer) {
        if (c.before && c.before() === false) { return; }
        timer = setTimeout(disarm, c.ms || 4000); b.classList.add('ui-armed'); words.lastChild.textContent = c.armedText || (label + ': press again');
        if (askEl && c.ask) { askEl.textContent = c.ask; askEl.hidden = false; }
        return;
      }
      disarm(); if (opt.onClick) { opt.onClick(e); }
    });
    b.setText = function (t) { label = t; if (!timer) { words.lastChild.textContent = t; } };
    b.disarm = disarm; b.armed = function () { return !!timer; };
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
  // plain: true is the same two presses WITHOUT red (a send, a replace, an override, Quit: "Post it anyway", "Previous version", "Drop my edits"): red stays for
  // deleting and stopping only. icon: '' for none (a plain one has none unless asked). The wrap also has .root (itself), .setLabel(text) and .setAsk(text).
  function confirmButton(text, opt) {
    opt = opt || {};
    var plain = !!opt.plain, ic = opt.icon === undefined ? (plain ? '' : 'trash') : opt.icon;
    var wrap = el('span', 'ui-confirm' + (plain ? ' plain' : '')); var b = button(text, { icon: ic || null, size: opt.size, cls: plain ? 'ui-plain' : 'ui-stop', tip: opt.tip }); var ask = el('span', 'ask'); ask.hidden = true;
    var timer = 0, label = text;
    function disarm() { clearTimeout(timer); timer = 0; b.classList.remove('ui-armed'); b.setText(label); ask.hidden = true; ask.textContent = ''; }
    b.addEventListener('click', function () {
      if (!timer) { b.classList.add('ui-armed'); b.setText(opt.armedText || (label + ': press again')); ask.textContent = opt.ask === undefined ? 'Press again to do it. It cannot be undone.' : opt.ask; ask.hidden = !ask.textContent; timer = setTimeout(disarm, opt.ms || 4000); return; }
      disarm(); if (opt.onConfirm) { opt.onConfirm(); }
    });
    wrap.appendChild(b); wrap.appendChild(ask); wrap.button = b; wrap.disarm = disarm; wrap.root = wrap;
    wrap.setLabel = function (t) { label = t; if (!timer) { b.setText(t); } }; wrap.setAsk = function (t) { opt.ask = t; };
    return wrap;
  }

  // ---------- toggle ----------
  // toggle({ text: 'Burn spoken words into the clips', sub: 'Adds roughly ...', on: true, onChange(on) }) -> .root, .get(), .set(on)
  function toggle(opt) {
    opt = opt || {};
    // With no text (the switch sits on a row that has its own label) it is the bare 44 px switch: give it ariaLabel.
    var bare = !opt.text && !opt.sub;
    var root = el('div', 'ui-toggle' + (bare ? ' bare' : '')); var words = el('div', 'words');
    var lab = el('div', 'text', opt.text || ''); words.appendChild(lab); if (opt.sub) { words.appendChild(el('div', 'ui-sub', opt.sub)); }
    var sw = el('button', { cls: 'ui-switch', attrs: { role: 'switch', 'aria-checked': opt.on ? 'true' : 'false', 'aria-label': opt.ariaLabel || opt.text || '' } }); sw.type = 'button';
    if (opt.tip) { tip(root, opt.tip); }
    if (!bare) { root.appendChild(words); } root.appendChild(sw);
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
    var base = kind === 'tabs' ? 'ui-tabs' : kind === 'pick' ? 'ui-picks' : 'ui-seg';
    var root = el('div', { cls: base + (opt.fill ? ' fill' : '') + (opt.vertical ? ' vertical' : '') + (opt.cls ? ' ' + opt.cls : ''), attrs: { role: kind === 'tabs' ? 'tablist' : 'radiogroup' } });
    if (opt.label) { root.setAttribute('aria-label', opt.label); }
    var btns = []; var value = opt.value;
    var mark = kind === 'tabs' ? 'aria-selected' : 'aria-checked';
    items.forEach(function (it) {
      var b = el('button', { cls: kind === 'pick' ? 'ui-pick' : '', attrs: { role: kind === 'tabs' ? 'tab' : 'radio' } }, opt.make ? null : it.text); b.type = 'button'; b.dataset.value = it.value;
      if (opt.make) { opt.make(b, it); } else if (kind === 'tabs' && it.changed) { b.classList.add('changed'); }
      if (it.ariaLabel) { b.setAttribute('aria-label', it.ariaLabel); }
      if (it.tip) { tip(b, it.tip); }
      if (it.disabled) { b.disabled = true; }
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
    // markChanged(value, on): a tab whose part was changed and not saved yet carries a small square after its words (and "changed, not saved" for a screen reader)
    function markChanged(v, on) { btns.forEach(function (b) { if (b.dataset.value === String(v)) { b.classList.toggle('changed', !!on); if (on) { b.setAttribute('aria-description', 'changed, not saved'); } else { b.removeAttribute('aria-description'); } } }); }
    return { root: root, get: function () { return value; }, set: function (v) { choose(v, false); }, buttons: btns, markChanged: markChanged };
  }
  // tabs(items, { value, fill, onChange }): fill spreads the tabs over the row. segmented(items, { value, fill, vertical, onChange }): vertical lists the choices one under
  // another (the send-back seats on Stages).
  function tabs(items, opt) { return choiceRow('tabs', items, opt); }
  function segmented(items, opt) { return choiceRow('seg', items, opt); }
  // pickGrid(items, { value, label, make(button, item), onChange, cls }): a radiogroup of tiles (Brand's kits, templates, type pairs); arrow keys move the choice.
  // make draws the tile's inside with createElement; without it the tile shows item.text.
  function pickGrid(items, opt) { return choiceRow('pick', items, opt); }
  // swatchRow(['#FF5A1F', ...], { value, label, onChange }): colour swatches (a pick grid of colour squares); only #rrggbb is drawn, anything else is left out.
  function swatchRow(colours, opt) {
    opt = opt || {};
    var items = (colours || []).filter(function (c) { return /^#[0-9a-fA-F]{6}$/.test(String(c)); }).map(function (c) { return { value: c, tip: c, ariaLabel: (opt.label ? opt.label + ' ' : '') + c }; });
    return choiceRow('pick', items, { value: opt.value, label: opt.label, onChange: opt.onChange, cls: 'ui-swatches' + (opt.cls ? ' ' + opt.cls : ''), make: function (b, it) { b.classList.add('ui-swatch'); var d = el('span', 'chip'); d.style.backgroundColor = it.value; b.appendChild(d); } });
  }

  // ---------- checkbox and the format tile ----------
  // checkbox({ text, sub, on, onChange(on), tip }) -> .root, .button, .get(), .set(on), .setDisabled(d): a tick in a box with its words; the whole row is the 44 px target.
  function checkbox(opt) {
    opt = opt || {};
    var b = el('button', { cls: 'ui-check', attrs: { role: 'checkbox', 'aria-checked': opt.on ? 'true' : 'false' } }); b.type = 'button';
    var box = el('span', 'box'); box.appendChild(icon('check', 2)); b.appendChild(box);
    var w = el('span', 'words'); w.appendChild(el('span', 'text', opt.text || '')); if (opt.sub) { w.appendChild(el('span', 'ui-sub', opt.sub)); } b.appendChild(w);
    if (opt.tip) { tip(b, opt.tip); }
    function get() { return b.getAttribute('aria-checked') === 'true'; }
    function set(on) { b.setAttribute('aria-checked', on ? 'true' : 'false'); }
    b.addEventListener('click', function () { set(!get()); if (opt.onChange) { opt.onChange(get()); } });
    return { root: b, button: b, get: get, set: set, setDisabled: function (d) { b.disabled = !!d; } };
  }
  // formatTile({ text, sub, still, on, onChange(on), tip, wide }) -> the checkbox's API plus .setStill(url): a format to make (Found clips): its picture, then its tick and name.
  function formatTile(opt) {
    opt = opt || {};
    var c = checkbox({ text: opt.text, sub: opt.sub, on: opt.on, onChange: opt.onChange, tip: opt.tip }); c.root.classList.add('ui-tile'); if (opt.wide) { c.root.classList.add('wide'); }
    var line = el('span', 'line'); while (c.root.firstChild) { line.appendChild(c.root.firstChild); }
    var pic = el('span', 'pic'); var im = el('img', { attrs: { alt: '' } }); im.hidden = true; pic.appendChild(im); c.root.appendChild(pic); c.root.appendChild(line);
    c.setStill = function (url) { if (url) { im.onload = function () { im.hidden = false; }; im.src = url; } else { im.hidden = true; im.removeAttribute('src'); } };
    if (opt.still) { c.setStill(opt.still); }
    return c;
  }

  // ---------- chat rows ----------
  // chatRow({ who: 'you' | 'ai' | 'note', name: 'You' | 'Claude', text, when, actions: [button, ...] }): one line of a chat with the AI about a clip. Who said it, grey, above;
  // the words whole (a record he reads is never cut); its buttons under it.
  function chatRow(opt) {
    opt = opt || {};
    var r = el('div', 'ui-chat ' + (opt.who || 'ai'));
    var head = el('div', 'who', opt.name || (opt.who === 'you' ? 'You' : opt.who === 'note' ? 'Note' : 'Claude')); if (opt.when) { head.appendChild(el('span', 'when', opt.when)); } r.appendChild(head);
    r.appendChild(el('div', 'said', opt.text || ''));
    if (opt.actions && opt.actions.length) { var a = el('div', 'acts'); opt.actions.forEach(function (x) { if (x) { a.appendChild(x); } }); r.appendChild(a); }
    return r;
  }

  // ---------- the stage rail (Stages) ----------
  // stageRail({ label, onPick(value) }) -> .root, .setItems(items, value), .focusChosen(). Each stage is a tab: its number AND a plain word for its state, so its state reads
  // at a glance without the colour (as today's tick / "!" / arrow did): item { value, num, state: 'done' | 'needs you' | 'ready' | 'held' | 'to do again' | 'not used' | ...,
  // word (the state's word, from the route), title, name, chips: [text], head, sub, tip, ariaLabel }. Red only on a stage that needs him. Left and Right move along it.
  function stageRail(opt) {
    opt = opt || {};
    var root = el('div', { cls: 'ui-rail', attrs: { role: 'tablist', 'aria-label': opt.label || 'Stages' } }); var btns = [];
    function setItems(items, value) {
      clear(root); btns = [];
      (items || []).forEach(function (it, i) {
        var st = String(it.state || 'not').replace(/\s+/g, '-');
        var b = el('button', { cls: 'ui-step is-' + st, attrs: { role: 'tab', 'aria-selected': String(it.value) === String(value) ? 'true' : 'false', 'data-stage': it.value } }); b.type = 'button';
        b.tabIndex = String(it.value) === String(value) ? 0 : -1;
        var top = el('span', 'top'); var node = el('span', 'node'); node.appendChild(el('span', 'num', String(it.num))); top.appendChild(node);
        var mark = el('span', 'mark'); if (st === 'done') { mark.appendChild(icon('check', 2)); } mark.appendChild(document.createTextNode(it.word || '')); top.appendChild(mark); b.appendChild(top);
        if (it.title) { b.appendChild(el('span', 'stitle', it.title)); }
        if (it.name) { b.appendChild(el('span', 'seat', it.name)); }
        if (it.chips && it.chips.length) { var cs = el('span', 'chips'); it.chips.forEach(function (c) { if (c) { cs.appendChild(chip(c)); } }); b.appendChild(cs); }
        if (it.head) { b.appendChild(el('span', 'rhead', it.head)); }
        if (it.sub) { b.appendChild(el('span', 'ui-sub rsub', it.sub)); }
        if (it.tip) { tip(b, it.tip); }
        if (it.ariaLabel) { b.setAttribute('aria-label', it.ariaLabel); }
        b.addEventListener('click', function () { if (opt.onPick) { opt.onPick(it.value); } });
        b.addEventListener('keydown', function (e) {
          var j = -1; if (e.key === 'ArrowRight') { j = Math.min(btns.length - 1, i + 1); } else if (e.key === 'ArrowLeft') { j = Math.max(0, i - 1); }
          if (j >= 0 && j !== i) { e.preventDefault(); btns[j].focus(); }
        });
        btns.push(b); root.appendChild(b);
      });
      if (btns.length && !btns.some(function (b) { return b.tabIndex === 0; })) { btns[0].tabIndex = 0; }
    }
    return { root: root, setItems: setItems, buttons: function () { return btns; }, focusChosen: function () { var b = btns.filter(function (x) { return x.tabIndex === 0; })[0]; if (b) { b.focus(); } } };
  }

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
  // clipCard({ still: '/media/still?path=...', title, sub, chips: [{ text: 'Mixed' }, { text: 'New', kind: 'dot' }], wide }): for list({ make: ClipUI.clipCard }).
  // sub is the grey second line ("Clip 1: Sat 17 Oct stream, at 9:47"). cardList lays the cards in a row that wraps; cardList({ column: true }) one under another.
  function clipCard(item) {
    var b = el('button', { cls: 'ui-card' + (item.wide ? ' wide' : '') }); b.type = 'button';
    var st = el('span', 'still'); if (item.still) { var im = el('img', { attrs: { alt: '' } }); im.src = item.still; im.loading = 'lazy'; st.appendChild(im); } b.appendChild(st);
    b.appendChild(el('span', 'title', item.title || ''));
    if (item.sub) { b.appendChild(el('span', 'ui-sub sub', item.sub)); }
    var cs = el('span', 'chips'); (item.chips || []).forEach(function (c) { cs.appendChild(chip(c.text, c.kind)); }); b.appendChild(cs);
    if (item.tip) { tip(b, item.tip); }
    return b;
  }
  function cardList(opt) { opt = opt || {}; var l = list({ label: opt.label, onPick: opt.onPick, make: clipCard }); l.root.classList.add('ui-cards'); if (opt.column) { l.root.classList.add('column'); } return l; }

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
  // videoBlock({ width: 880, height: 560, pictureWidth: 315, onTime(t), onEnded() }) -> { root, picture, video, poster, blur, note, load(rel, still), loadUrl(src, still), play(), pause(), toggle(), seek(t), playing() }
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
    // load(rel, still): a finished clip by its path under the recordings folder (/media/clip and /media/still). loadUrl(src, still): any clip a page's own route
    // serves (a found clip, a Posted copy): the video's address and its still's address, both on this server. load('') / loadUrl('') empties it.
    function loadUrl(src, s) {
      pause(); poster.hidden = true; if (blur) { blur.hidden = true; } note.hidden = true;
      if (!src) { video.removeAttribute('src'); video.load(); poster.removeAttribute('src'); return; }
      if (s) { poster.onload = function () { poster.hidden = false; }; poster.src = s; if (blur) { blur.onload = function () { blur.hidden = false; }; blur.src = s; } }
      video.volume = 0.6; video.src = src; video.load();
    }
    function load(rel, still) {
      if (!rel) { loadUrl(''); return; }
      loadUrl('/media/clip?path=' + encodeURIComponent(rel), still || ('/media/still?path=' + encodeURIComponent(rel) + '&at=0.5'));
    }
    function seek(t) { if (video.currentSrc) { try { video.currentTime = t; } catch (e) { /* not seekable yet */ } } }
    video.addEventListener('ended', function () { pause(); if (opt.onEnded) { opt.onEnded(); } });
    video.addEventListener('seeked', function () { if (!state.playing && opt.onTime) { opt.onTime(video.currentTime); } });
    video.addEventListener('error', function () { if (video.getAttribute('src')) { tip(note, 'This video cannot be played here. Use Show file in the Library instead.'); note.textContent = 'This video cannot play here. Use Show file in the Library.'; if (opt.onError) { opt.onError(); } else { note.hidden = false; } } });
    return { root: root, picture: picture, video: video, poster: poster, blur: blur, note: note, load: load, loadUrl: loadUrl, play: play, pause: pause, toggle: function () { if (state.playing) { pause(); } else { play(); } }, seek: seek, playing: function () { return state.playing; } };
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

  // ---------- motion: one clock, the reduced-motion setting, a spring that can be turned round, and a flick that carries on (W-0641) ----------
  // Everything that moves goes through here, so it is interruptible (a new target starts from where the thing IS and keeps its speed), and so the
  // reduced-motion setting makes every move an instant change of state. motion.now is the one clock (a test may replace it to step frames by hand).
  var motion = {
    now: function () { return (window.performance && performance.now) ? performance.now() : Date.now(); },
    reduced: function () { try { return !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches); } catch (e) { return false; } },
    // fit(distance, near, response, ms): the spring response that brings a move of `distance` to within `near` of its target inside `ms` (never slower than `response`).
    // A critically damped spring is within near once its angular speed times the time passes about ln(distance / near) + 2.2, so a far move is made a little quicker,
    // and the move that was promised "under 300 ms" is under 300 ms for a jump of twenty rows as for one.
    fit: function (distance, near, response, ms) { var x = Math.log(Math.max(2, Math.abs(distance) / near)) + 2.2; return Math.min(response, (ms / 1000) * 2 * Math.PI / x); }
  };
  // spring({ value, response: 0.2, damping: 1, onFrame(x), onRest(x) }) -> .to(target, { velocity, damping }), .set(x), .stop(), .response(r), .value(), .velocity(), .target(), .moving()
  // response is about how long it takes, in seconds (Apple's 'response'); damping 1 settles with no overshoot, below 1 overshoots a little (only after a flick).
  // .to() while it moves keeps the current place AND speed: that is what lets a closing menu turn round at once from where it is.
  function spring(opt) {
    opt = opt || {};
    var x = Number(opt.value || 0), v = 0, target = x, raf = 0, last = 0, zeta = opt.damping || 1;
    function k() { var w = 2 * Math.PI / (opt.response || 0.2); return w * w; }
    function c() { return 4 * Math.PI * zeta / (opt.response || 0.2); }
    function rest() { x = target; v = 0; raf = 0; if (opt.onFrame) { opt.onFrame(x); } if (opt.onRest) { opt.onRest(x); } }
    function step() {
      raf = 0;
      var now = motion.now(), dt = Math.min(0.064, Math.max(0, (now - last) / 1000)); last = now;
      var n = Math.max(1, Math.ceil(dt / 0.002)), h = dt / n;
      for (var i = 0; i < n; i++) { var a = -k() * (x - target) - c() * v; v += a * h; x += v * h; }
      if (Math.abs(x - target) < (opt.near || 0.3) && Math.abs(v) < (opt.slow || 8)) { rest(); return; }
      if (opt.onFrame) { opt.onFrame(x); }
      raf = requestAnimationFrame(step);
    }
    function to(t, o) {
      o = o || {}; target = Number(t); if (o.damping) { zeta = o.damping; } else { zeta = opt.damping || 1; }
      if (o.velocity !== undefined) { v = Number(o.velocity) || 0; }
      if (motion.reduced()) { if (raf) { cancelAnimationFrame(raf); } rest(); return; }
      if (!raf) { last = motion.now(); raf = requestAnimationFrame(step); }
    }
    function set(t) { if (raf) { cancelAnimationFrame(raf); raf = 0; } x = target = Number(t); v = 0; if (opt.onFrame) { opt.onFrame(x); } }
    function stop() { if (raf) { cancelAnimationFrame(raf); raf = 0; } target = x; v = 0; }
    function response(r) { opt.response = r; }      // change how fast it settles, from where it is now, speed kept
    return { to: to, set: set, stop: stop, response: response, value: function () { return x; }, velocity: function () { return v; }, target: function () { return target; }, moving: function () { return !!raf; } };
  }
  // flick(): a pointer's last moves, to know how fast it was going when it let go. .add(pos, e.timeStamp) on every move, .velocity(release e.timeStamp) in px per
  // second (0 if it had stopped 60 ms before it let go). The events' own times are used when given, so a busy page (a job at low priority) does not lose the flick.
  function flick() {
    var h = [];
    return {
      add: function (p, at) { var t = at || motion.now(); h.push({ p: p, t: t }); while (h.length > 2 && t - h[0].t > 100) { h.shift(); } },
      velocity: function (at) { if (h.length < 2) { return 0; } var a = h[0], b = h[h.length - 1], now = at || motion.now(); if (now - b.t > 60 || b.t <= a.t) { return 0; } return (b.p - a.p) / (Math.max(8, b.t - a.t) / 1000); },      // moves merged into one frame count as 8 ms
      reset: function () { h = []; }
    };
  }
  // project(v): how far a flick of v px/s carries before it stops (Apple's decay: the further the faster). rate 0.998 is a page scroll; 0.995 is shorter.
  function project(v, rate) { rate = rate || 0.998; return (v / 1000) * rate / (1 - rate); }
  // coast(v, onMove(dx) -> false to stop, { rate, slow }): carries on after a flick, slowing as a scroll does, until it is slower than slow px/s. A slow drag
  // (under slow) does not coast at all, so a careful drag stops exactly where it was let go. Returns { stop() }; nothing moves under reduced motion.
  function coast(v, onMove, o) {
    o = o || {}; var rate = o.rate || 0.998, slow = o.slow || 300, raf = 0, last = motion.now(), stopped = false;
    if (Math.abs(v) < slow || motion.reduced()) { return { stop: function () { } }; }
    function step() {
      raf = 0; if (stopped) { return; }
      var now = motion.now(), ms = Math.min(64, Math.max(0, now - last)); last = now;
      var v2 = v * Math.pow(rate, ms), dx = (v + v2) / 2 * ms / 1000; v = v2;
      if (onMove(dx) === false || Math.abs(v) < 20) { return; }
      raf = requestAnimationFrame(step);
    }
    raf = requestAnimationFrame(step);
    return { stop: function () { stopped = true; if (raf) { cancelAnimationFrame(raf); raf = 0; } } };
  }

  // ---------- the dial (W-0642), in place of a row or grid of buttons to pick one from ----------
  // dial({ label, items: [{ value, text | title, sub, tip, ariaLabel }], value, rows: 7, rowH: 44, width, make(node, item), onChange(value, item, index), onPick(item, index), onEnter })
  //   -> .root, .get(), .set(value), .setItems(items[, value]), .choose(index), .chosen(), .options()
  // A list that fits (rows or fewer) is shown WHOLE: the window is as tall as the list, nothing scrolls, and the band travels to the pick. A longer list scrolls
  // under the band like a wheel, but never past its ends: at the first or last choices the band moves to the top or bottom row instead, so no row is ever empty.
  // One position p (the pick, in rows, on a spring) decides both: the list's offset is p less half the window, held between 0 and (length - rows).
  // The pick is sharp, full strength, in the text colour. The other choices stay readable: grey (--sub), a light blur (0.5 px at most) and a light dim (to 0.85),
  // so their words read at arm's length (4.5:1 or better on the page colour; the test measures it) and Brand's type pairs still show each typeface.
  // Turn it with the mouse wheel, drag it (a fast flick goes further than a slow drag), click a choice, or Up / Down / Page Up / Page Down / Home / End and the first
  // letters of a choice; Enter settles it at once. A click or Enter picks at once; the wheel, keys and drags report once, when it comes to rest. A small pop when
  // the band arrives on a new pick. It is a listbox of options (each 44 px or more). Reduced motion: no travel and no pop; the new state at once.
  // It is for short lists (a dozen or two at most). For a list of hundreds use list() / cardList(): a wheel is the wrong tool there.
  var dialSeq = 0;
  function dial(opt) {
    opt = opt || {};
    var maxRows = opt.rows || 7, H = Math.max(44, opt.rowH || 44), id = 'ui-dial-' + (++dialSeq);
    var root = el('div', { cls: 'ui-dial', attrs: { role: 'listbox', tabindex: '0', 'aria-label': opt.label || 'Choices' } });
    if (opt.width) { root.style.width = opt.width + 'px'; root.style.maxWidth = '100%'; }
    var band = el('div', { cls: 'band', attrs: { 'aria-hidden': 'true' } }); band.style.height = H + 'px';
    var track = el('div', 'track'); root.appendChild(band); root.appendChild(track);
    if (opt.tip) { tip(root, opt.tip); }
    var items = [], nodes = [], rows = 1, at = -1, fired = -1, popDue = false, typed = '', typedAt = 0, wheelAcc = 0, wheelTimer = 0;
    var base = opt.response || 0.2, sp = spring({ value: 0, response: base, near: 0.01, slow: 0.08, onFrame: paint, onRest: settle });
    function aim(i, o) { sp.response(motion.fit(i - sp.value(), 0.01, base, 240)); sp.to(i, o); }      // every travel is at rest inside 300 ms (this aims at 240: the last half pixel and a frame come after), a long jump too
    function text(it) { return String(it.text !== undefined ? it.text : (it.title !== undefined ? it.title : it.value)); }
    function clamp(i) { return Math.max(0, Math.min(items.length - 1, i)); }
    function scrolls() { return items.length > rows; }
    function offset(p) { return Math.max(0, Math.min(items.length - rows, p - (rows - 1) / 2)); }
    function paint(p) {
      var o = offset(p), near = Math.round(p);
      track.style.transform = o ? 'translateY(' + (-o * H).toFixed(2) + 'px)' : '';
      band.style.transform = 'translateY(' + ((p - o) * H).toFixed(2) + 'px)';
      for (var i = 0; i < nodes.length; i++) {
        var d = Math.abs(i - p), n = nodes[i];
        n.style.filter = d < 0.05 ? '' : 'blur(' + Math.min(0.5, d * 0.35).toFixed(2) + 'px)';
        n.style.opacity = d < 0.05 ? '' : String(Math.max(0.85, 1 - d * 0.05).toFixed(3));
        n.classList.toggle('on', i === near);
      }
    }
    function mark(i) {
      nodes.forEach(function (n, k) { n.setAttribute('aria-selected', k === i ? 'true' : 'false'); });
      if (i >= 0 && nodes[i]) { root.setAttribute('aria-activedescendant', nodes[i].id); } else { root.removeAttribute('aria-activedescendant'); }
    }
    function pop(n) { if (!n || motion.reduced()) { return; } n.classList.remove('pop'); void n.offsetWidth; n.classList.add('pop'); root.dataset.popped = n.dataset.value; }
    // pick(i): the choice is made (read out, reported once); its pop waits for the band to arrive
    function pick(i) { at = i; mark(i); if (i !== fired) { fired = i; popDue = true; if (opt.onChange) { opt.onChange(items[i].value, items[i], i); } if (opt.onPick) { opt.onPick(items[i], i); } } }
    function settle(p) {
      var i = clamp(Math.round(p)); if (!items.length) { return; }
      if (Math.abs(p - i) > 0.001) { aim(i); return; }
      pick(i);
      if (popDue && i === fired) { popDue = false; pop(nodes[i]); }
    }
    // go(i): move to a choice (read out at once; reported when it rests). go(i, { now: true }): a click is a decision: reported at once while the band travels.
    function go(i, o) { if (!items.length) { return; } i = clamp(i); at = i; mark(i); if (o && o.now) { pick(i); } aim(i, o); }
    function setItems(list_, value) {
      clear(track); items = (list_ || []).slice(); nodes = []; at = -1; fired = -1; popDue = false;
      rows = Math.max(1, Math.min(maxRows, items.length));
      root.style.height = items.length ? (rows * H) + 'px' : '0px';
      root.classList.toggle('scrolls', scrolls());
      items.forEach(function (it, i) {
        var n = el('div', { cls: 'ui-dial-opt', id: id + '-' + i, attrs: { role: 'option', 'aria-selected': 'false' } });
        n.style.height = H + 'px'; n.dataset.value = String(it.value !== undefined ? it.value : i);
        if (opt.make) { opt.make(n, it); } else { n.appendChild(el('span', 'text', text(it))); if (it.sub) { n.appendChild(el('span', 'ui-sub', it.sub)); } }
        if (it.ariaLabel) { n.setAttribute('aria-label', it.ariaLabel); }
        if (it.tip) { tip(n, it.tip); }
        n.addEventListener('click', function (e) { if (root._dragged) { return; } e.stopPropagation(); go(i, { now: true }); root.focus({ preventScroll: true }); });
        n.addEventListener('animationend', function () { n.classList.remove('pop'); });
        nodes.push(n); track.appendChild(n);
      });
      band.hidden = !items.length;      // an empty dial has no rows at all (the page says what is missing)
      var start = 0;
      if (value !== undefined && value !== null) { items.forEach(function (it, i) { if (String(it.value) === String(value)) { start = i; } }); }
      sp.set(start); if (items.length && (value === undefined || value === null || String(items[start].value) === String(value))) { at = start; fired = start; mark(start); } else { mark(-1); }
    }
    function set(value) {
      if (drag || sp.moving()) { return; }      // he is turning it: his turn wins; it reports where it rests
      var i = -1; items.forEach(function (it, k) { if (String(it.value) === String(value)) { i = k; } });
      if (i < 0) { at = -1; fired = -1; mark(-1); return; }
      if (i === at && i === fired) { return; }
      sp.set(i); at = i; fired = i; mark(i);
    }
    // the gestures. A list shown whole: the band follows the hand. A list that scrolls: the list follows the hand (and the band, at its ends). A soft edge past the
    // ends; a flick carries on to the choice nearest where it would stop.
    var drag = null, fl = flick();
    root.addEventListener('pointerdown', function (e) {
      if (e.button !== 0 || !items.length) { return; }
      drag = { y: e.clientY, p: sp.value(), id: e.pointerId, moved: false, dir: scrolls() ? -1 : 1 }; root._dragged = false; fl.reset(); fl.add(e.clientY, e.timeStamp); sp.stop();
      try { root.setPointerCapture(e.pointerId); } catch (x) { }
    });
    root.addEventListener('pointermove', function (e) {
      if (!drag || e.pointerId !== drag.id) { return; }
      var dy = e.clientY - drag.y; fl.add(e.clientY, e.timeStamp);
      if (!drag.moved && Math.abs(dy) < 5) { return; }
      drag.moved = true; root._dragged = true;
      var p = drag.p + drag.dir * dy / H, hi = items.length - 1;
      if (p < 0) { p = -rubber(-p); } else if (p > hi) { p = hi + rubber(p - hi); }
      sp.set(p);
    });
    function rubber(over) { return (over * 0.55) / (1 + 0.55 * over); }
    function release(e) {
      if (!drag || (e && e.pointerId !== drag.id)) { return; }
      var d = drag; drag = null; try { root.releasePointerCapture(d.id); } catch (x) { }
      if (!d.moved) { return; }
      var v = d.dir * fl.velocity(e ? e.timeStamp : 0) / H, p = sp.value(), fast = Math.abs(v * H) > 300;
      go(Math.round(p + project(v, 0.995)), { velocity: v, damping: fast ? 0.85 : 1 });
      setTimeout(function () { root._dragged = false; }, 0);
    }
    root.addEventListener('pointerup', release); root.addEventListener('pointercancel', release);
    root.addEventListener('wheel', function (e) {
      if (!items.length) { return; }
      e.preventDefault();
      wheelAcc += e.deltaMode === 1 ? e.deltaY / 3 : e.deltaMode === 2 ? e.deltaY * rows : e.deltaY / 100;
      var n = wheelAcc > 0 ? Math.floor(wheelAcc) : Math.ceil(wheelAcc);
      if (n !== 0) { wheelAcc -= n; go((sp.moving() ? sp.target() : (at < 0 ? Math.round(sp.value()) : at)) + n); }
      clearTimeout(wheelTimer); wheelTimer = setTimeout(function () { wheelAcc = 0; }, 160);
    }, { passive: false });
    root.addEventListener('keydown', function (e) {
      if (!items.length) { return; }
      var cur = sp.moving() ? sp.target() : (at < 0 ? Math.round(sp.value()) : at), j = null;
      if (e.key === 'ArrowDown' || e.key === 'ArrowRight') { j = cur + 1; } else if (e.key === 'ArrowUp' || e.key === 'ArrowLeft') { j = cur - 1; }
      else if (e.key === 'PageDown') { j = cur + rows; } else if (e.key === 'PageUp') { j = cur - rows; }
      else if (e.key === 'Home') { j = 0; } else if (e.key === 'End') { j = items.length - 1; }
      else if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); var t = clamp(Math.round(sp.moving() ? sp.target() : sp.value())); sp.set(t); pick(t); if (popDue) { popDue = false; pop(nodes[t]); } if (opt.onEnter) { opt.onEnter(items[t].value, items[t], t); } return; }
      else if (e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey) {
        var now = Date.now(); typed = (now - typedAt < 700 ? typed : '') + e.key.toLowerCase(); typedAt = now;
        for (var s = 0; s < items.length; s++) { var k = (cur + (typed.length === 1 ? 1 : 0) + s) % items.length; if (text(items[k]).toLowerCase().indexOf(typed) === 0) { j = k; break; } }
        if (j === null) { return; }
      }
      if (j === null) { return; }
      e.preventDefault(); e.stopPropagation(); go(j);
    });
    setItems(opt.items || [], opt.value);
    return {
      root: root, setItems: setItems, set: set, options: function () { return nodes; },
      get: function () { return at >= 0 && items[at] ? items[at].value : null; },
      choose: function (i) { if (i >= 0 && i < items.length) { sp.set(i); at = i; fired = i; mark(i); } },
      chosen: function () { return at; }
    };
  }

  window.ClipUI = {
    el: el, clear: clear, icon: icon, tip: tip, shortLabel: shortLabel,
    sectionLabel: sectionLabel, panel: panel, rule: rule, emptyLine: emptyLine,
    mainButton: mainButton, button: button, stopButton: stopButton, confirmButton: confirmButton,
    toggle: toggle, tabs: tabs, segmented: segmented, pickGrid: pickGrid, swatchRow: swatchRow, checkbox: checkbox, formatTile: formatTile, textField: textField, stepper: stepper,
    chip: chip, listRow: listRow, list: list, clipCard: clipCard, cardList: cardList, fold: fold, chatRow: chatRow, stageRail: stageRail,
    videoBlock: videoBlock, transport: transport, statusLine: statusLine, toast: toast, formatTime: fmt,
    motion: motion, spring: spring, flick: flick, project: project, coast: coast, dial: dial
  };
})();
