// Clip Studio's search (W-0650: "search with Ctrl+K"): Ctrl+K or Cmd+K opens a box over the page; type, the arrow keys choose, Enter goes there, Escape closes.
// It reads only what the app's own GET routes already give (no route of its own): the pages (the menu's rows), the finished clips (/api/library/finished), the found clips and the
// recordings (/api/review). Going there is the shell's own page function, ClipStudio.showPage(key, params). Nothing here is built from data as HTML: text goes in with textContent.
// Loaded after app.js:  <link rel="stylesheet" href="/static/ui/search.css">  and  <script src="/static/ui/search.js"></script>.   window.ClipSearch = { open, close, isOpen, query }.
(function () {
  'use strict';
  var FADE = 160;      // ms: the box fades and rises in, and out; a press in between turns it round at once (a CSS transition retargets from where it is)
  var PER_GROUP = 5, FRESH_MS = 20000;
  var box = null, input = null, list = null, note = null, scrim = null, items = [], at = -1, sources = { pages: [], clips: [], found: [], recs: [] }, loadedAt = 0, seq = 0, hideTimer = 0, backTo = null, open = false;

  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) { e.className = cls; } if (text !== undefined && text !== null) { e.textContent = text; } return e; }
  function get(url) { return fetch(url, { credentials: 'same-origin', cache: 'no-store' }).then(function (r) { if (!r.ok) { throw new Error(String(r.status)); } return r.json(); }); }
  // A time from the route ('yyyy-MM-ddTHH:mm:ss') the way the Library page shows it: "Fri 20 Nov, 10:00 am stream" (its fmtWhen and recName; that page keeps them private, so the same four lines are here)
  var DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  function when(s) {
    var m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})$/.exec(s || ''); if (!m) { return ''; }
    var d = new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]), h = d.getHours(), mm = d.getMinutes();
    return DAYS[d.getDay()] + ' ' + d.getDate() + ' ' + MONTHS[d.getMonth()] + ', ' + (h % 12 || 12) + ':' + (mm < 10 ? '0' : '') + mm + ' ' + (h < 12 ? 'am' : 'pm') + ' stream';
  }
  function go(key, params) { var cs = window.ClipStudio; if (cs && cs.showPage) { cs.showPage(key, params || {}); } }

  // ---------- what can be found ----------
  function pageItems() {
    var rows = (window.ClipStudio && window.ClipStudio.menu && window.ClipStudio.menu.rows) || {}, out = [];
    Object.keys(rows).forEach(function (k) { var p = rows[k].page; out.push({ group: 'Pages', title: p.name, sub: '', find: p.name, go: function () { go(k, p.params); } }); });
    return out;
  }
  function load() {
    var mine = ++seq; loadedAt = Date.now(); sources.pages = pageItems();
    get('/api/library/finished?filter=all').then(function (d) {
      if (mine !== seq) { return; }
      sources.clips = ((d && d.Clips) || []).map(function (c) {
        var name = c.Shown || c.Title || c.SongTitle || c.Rel;
        return { group: 'Finished clips', title: name, sub: when(c.RecWhen), find: [name, c.Title, c.SongTitle, c.RecWhen].join(' '), go: function () { go('library', { clip: c.Rel }); } };
      }); refresh();
    }, function () { /* no finished clips to find: the rest still works */ });
    get('/api/review').then(function (d) {
      if (mine !== seq) { return; }
      sources.found = ((d && d.Rows) || []).map(function (r) {
        return { group: 'Found clips', title: r.Title || r.Base, sub: r.Sub || '', find: [r.Title, r.Song, r.Sub].join(' '), go: function () { go('review', { clip: r.Rel }); } };
      });
      sources.recs = ((d && d.Recs) || []).map(function (r) { return { group: 'Recordings', title: r.Label || r.Name, sub: '', find: [r.Label, r.Name].join(' '), go: function () { go('stages', { rec: r.Name }); } }; });
      refresh();
    }, function () { /* the same */ });
    refresh();
  }

  // ---------- matching: every word typed must be found; a word that starts a word of the title counts most ----------
  function score(it, words) {
    var t = it.title.toLowerCase(), f = it.find.toLowerCase(), s = 0;
    for (var i = 0; i < words.length; i++) {
      var w = words[i], j = f.indexOf(w); if (j < 0) { return -1; }
      var k = t.indexOf(w); s += k === 0 ? 40 : (k > 0 && /\W/.test(t.charAt(k - 1)) ? 25 : (k > 0 ? 12 : 4));
    }
    return s;
  }
  function results(q) {
    var words = q.toLowerCase().split(/\s+/).filter(Boolean), groups = ['Pages', 'Finished clips', 'Found clips', 'Recordings'], all = [].concat(sources.pages, sources.clips, sources.found, sources.recs), out = [];
    groups.forEach(function (g) {
      var hit = all.filter(function (it) { return it.group === g; }).map(function (it) { return { it: it, s: words.length ? score(it, words) : 0 }; }).filter(function (x) { return x.s >= 0; });
      if (words.length) { hit.sort(function (a, b) { return b.s - a.s; }); }
      hit.slice(0, words.length ? PER_GROUP : (g === 'Pages' ? 12 : 0)).forEach(function (x) { out.push(x.it); });      // before anything is typed: the pages only
    });
    return out;
  }

  // ---------- drawing ----------
  function refresh() {
    if (!box) { return; }
    var q = input.value.trim(); items = results(q); at = items.length ? 0 : -1;
    while (list.firstChild) { list.removeChild(list.firstChild); }
    var last = '';
    items.forEach(function (it, i) {
      if (it.group !== last) { last = it.group; var h = el('div', 'cs-s-group', it.group); h.setAttribute('role', 'presentation'); list.appendChild(h); }
      var row = el('div', 'cs-s-row'); row.id = 'cs-s-r' + i; row.setAttribute('role', 'option'); row.setAttribute('aria-selected', 'false');
      row.appendChild(el('span', 'cs-s-name', it.title)); if (it.sub) { row.appendChild(el('span', 'cs-s-sub', it.sub)); }
      row.addEventListener('mousemove', function () { if (at !== i) { choose(i, false); } });
      row.addEventListener('click', function () { pick(i); });
      list.appendChild(row);
    });
    note.hidden = items.length > 0; note.textContent = q ? 'Nothing found for that.' : 'Type to find a page, a clip or a recording.';
    choose(at, true);
  }
  function choose(i, scroll) {
    var rows = list.querySelectorAll('.cs-s-row'); if (!rows.length) { input.removeAttribute('aria-activedescendant'); return; }
    at = (i + rows.length) % rows.length;
    for (var k = 0; k < rows.length; k++) { var on = k === at; rows[k].classList.toggle('on', on); rows[k].setAttribute('aria-selected', on ? 'true' : 'false'); }
    input.setAttribute('aria-activedescendant', rows[at].id);
    if (scroll !== false && rows[at].scrollIntoView) { rows[at].scrollIntoView({ block: 'nearest' }); }
  }
  function pick(i) { var it = items[i]; if (!it) { return; } close(true); it.go(); }

  function build() {
    scrim = el('div', 'cs-s-scrim'); box = el('div', 'cs-s-box'); box.setAttribute('role', 'dialog'); box.setAttribute('aria-label', 'Search');
    input = el('input', 'cs-s-input'); input.type = 'text'; input.placeholder = 'Search pages, clips and recordings'; input.setAttribute('role', 'combobox'); input.setAttribute('aria-expanded', 'true'); input.setAttribute('aria-controls', 'cs-s-list'); input.setAttribute('aria-label', 'Search'); input.autocomplete = 'off'; input.spellcheck = false;
    list = el('div', 'cs-s-list'); list.id = 'cs-s-list'; list.setAttribute('role', 'listbox'); note = el('p', 'cs-s-note');
    var foot = el('p', 'cs-s-foot', 'Enter opens it. Escape closes.');
    box.appendChild(input); box.appendChild(list); box.appendChild(note); box.appendChild(foot);
    scrim.hidden = true; box.hidden = true;
    var host = document.getElementById('win') || document.body; host.appendChild(scrim); host.appendChild(box);
    input.addEventListener('input', refresh);
    scrim.addEventListener('mousedown', function (e) { e.preventDefault(); close(true); });
    box.addEventListener('keydown', function (e) {
      if (e.key === 'ArrowDown') { e.preventDefault(); choose(at + 1); }
      else if (e.key === 'ArrowUp') { e.preventDefault(); choose(at - 1); }
      else if (e.key === 'Enter') { e.preventDefault(); pick(at); }
      else if (e.key === 'Tab') { e.preventDefault(); input.focus(); }
    });
  }
  function openIt() {
    if (open) { input.focus(); input.select(); return; }
    if (!box) { build(); }
    clearTimeout(hideTimer); open = true; backTo = document.activeElement;
    scrim.hidden = false; box.hidden = false; void box.offsetWidth;      // shown first, so the fade has somewhere to start from
    scrim.classList.add('on'); box.classList.add('on');
    input.value = ''; if (!sources.pages.length || Date.now() - loadedAt > FRESH_MS) { load(); } else { refresh(); }
    input.focus();
  }
  function close(giveBack) {
    if (!open) { return; }
    open = false; scrim.classList.remove('on'); box.classList.remove('on');
    hideTimer = setTimeout(function () { if (!open) { scrim.hidden = true; box.hidden = true; } }, FADE + 20);
    if (giveBack && backTo && backTo.focus && document.contains(backTo)) { try { backTo.focus(); } catch (e) { /* gone */ } }
  }
  document.addEventListener('keydown', function (e) {
    if ((e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey && (e.key === 'k' || e.key === 'K')) { e.preventDefault(); if (open) { close(true); } else { openIt(); } }
    else if (e.key === 'Escape' && open) { e.preventDefault(); e.stopPropagation(); close(true); }
  }, true);
  window.ClipSearch = { open: openIt, close: function () { close(true); }, isOpen: function () { return open; }, query: function (q) { if (box) { input.value = q; refresh(); } } };
})();
