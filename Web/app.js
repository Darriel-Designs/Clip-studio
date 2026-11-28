// Clip Studio's shell in the browser: the folding glass menu, the status line, and the page loader. Plain JavaScript, no framework, no build step.
// A page is a folder Web/pages/<name>/ with page.js (and page.css). On the page's first visit the shell loads both, the page calls ClipStudio.registerPage(name, {...}),
// and the shell mounts it in its own <section id="page-<name>">. A page never touches another page's files, nor this one.
//   ClipStudio.registerPage('brand', {
//     mount: function (root, api) { ... build into root with api.ui ... },      // once, the first visit
//     enter: function (params) { ... },                                       // every visit (params from api.navigate)
//     leave: function () { ... },                                             // when another page is shown (pause a video, stop a poll)
//     menuStop: function () { return <the element the OPEN menu must stop above, or null> }
//   });
//     close: function () { ... }                                              // the window is closing: save what is unsaved with api.sendOnClose (optional)
// The api a page gets: see makeApi below (fetchJson, postJson, upload, startJob, watchJob, navigate, sendOnClose, setStatus, toast, ui, el, icon, isCurrent).
// The navigate parameters every page agrees on (the guide's table): library { clip, view: 'all' | 'finished' | 'last' }, review { rec }, stages { rec, clip },
// seats { seat }, editor { clip }, ai {}, settings { view }. A page reads only the ones in that table, and ignores what it does not know.
// Text is only ever set with textContent and elements made with createElement: nothing from a record or a file name is parsed as HTML.
(function () {
  'use strict';
  var UI = window.ClipUI, el = UI.el, icon = UI.icon;
  function $(id) { return document.getElementById(id); }

  // The ten pages with today's names and hover text (Clip-Home.ps1). The keys are today's page keys and the folder names under Web/pages.
  // The order is the audit's (ruling 12): seven work pages, a hairline, then the three setup pages (group: 2). The approved look (a test-only comparison) has today's order, no hairline.
  var PAGES = [
    { key: 'preview', name: 'Preview', icon: 'preview', count: 'Unseen', tip: 'The finished clips you have not heard yet, one at a time: the picture, its checks and its timeline.' },
    { key: 'home', name: 'Recordings', icon: 'home' },
    { key: 'review', name: 'Found clips', icon: 'search', count: 'Found' },
    { key: 'stages', name: 'Stages', icon: 'stages', tip: 'One recording, stage by stage: what each stage did to its clips, and what is waiting for you.' },
    { key: 'library', name: 'Library', icon: 'library', count: 'Unseen', dot: 'Unseen', params: { view: 'last' }, tip: 'Every clip at every stage, and the finished ones to watch.' },
    { key: 'post', name: 'Post', icon: 'post', count: 'Posted', dot: 'Posted', tip: 'Clips saved as ready to post, one at a time onto TikTok.' },
    { key: 'resolve', name: 'Resolve', icon: 'resolve', tip: 'Whether DaVinci Resolve is open, and the timelines built for it.' },
    { key: 'brand', name: 'Brand', icon: 'brand', group: 2, tip: 'Your look: the cover and headline style every clip gets.' },
    { key: 'socials', name: 'My socials', icon: 'socials', group: 2, tip: 'Your handles, and the tag shown on your clips.' },
    { key: 'settings', name: 'Settings', icon: 'settings', group: 2 }
  ];
  var TODAY_ORDER = ['preview', 'home', 'review', 'stages', 'library', 'post', 'brand', 'socials', 'resolve', 'settings'];
  // Pages with no menu row of their own, and the row that lights for them (the editor is part of the Library, as today).
  var ROW_OF = { editor: 'library' };
  // Today's page keys that are now a view of another page: 'records' (All clips) is the Library on its All clips view (a remembered webPage, an old link).
  // 'seats' (Who does what) and 'ai' (Your AI) are views of Settings (the audit, ruling 11): navigate('seats', { seat }) opens Settings on that view.
  var ALIAS = { records: { page: 'library', params: { view: 'all' } }, seats: { page: 'settings', params: { view: 'seats' } }, ai: { page: 'settings', params: { view: 'ai' } } };
  var NAMES = { editor: 'Clip editor', library: 'Library', seats: 'Who does what', ai: 'Your AI', demo: 'Components' };

  var shell = { facts: null, exists: {}, defs: {}, mounted: {}, loading: {}, roots: {}, apis: {}, saveWanted: true, look: 'audit' };
  var menu = { open: false, rows: {}, markPlaced: false, markY: null, page: null };
  var formToken = (document.querySelector('meta[name="cs-form"]') || { content: '' }).content;

  // ---------- talking to the server ----------
  function fetchJson(url) {
    return fetch(url, { credentials: 'same-origin', cache: 'no-store' }).then(function (r) {
      if (!r.ok) { return r.text().then(function (t) { var e = new Error(t || ('the server answered ' + r.status)); e.status = r.status; throw e; }); }
      return r.json();
    });
  }
  // Every change is a POST of JSON with this page load's anti-forgery token; the cookie goes by itself. Answers { ok, changed, data } or rejects with the server's words.
  function postJson(url, body) {
    return fetch(url, { method: 'POST', credentials: 'same-origin', cache: 'no-store', headers: { 'Content-Type': 'application/json', 'X-Clip-Form': formToken }, body: JSON.stringify(body || {}) })
      .then(function (r) {
        if (!r.ok) { return r.text().then(function (t) { var e = new Error(t || ('the server answered ' + r.status)); e.status = r.status; throw e; }); }
        return r.json();
      });
  }
  // A long job: start it (a POST that answers { data: { JobId } }) and watch it until it ends. onUpdate gets the job's view each poll (State, Progress, Result ...).
  // onEnd(view), optional: called once when the job has ended (done, failed, cancelled); the shell also says so to every page with a 'cs-job-end' event on document.
  function watchJob(id, onUpdate, everyMs, onEnd) {
    var stopped = false, t = 0;
    function poll() {
      if (stopped) { return; }
      fetchJson('/api/jobs/status?id=' + encodeURIComponent(id)).then(function (j) {
        if (stopped) { return; } if (onUpdate) { onUpdate(j); }
        if (j.State === 'running') { t = setTimeout(poll, everyMs || 1000); }
        else { refreshShell(); if (onEnd) { try { onEnd(j); } catch (e) { UI.toast(String(e.message || e), { kind: 'bad' }); } } document.dispatchEvent(new CustomEvent('cs-job-end', { detail: j })); }
      }, function (e) { if (!stopped) { onUpdate({ Id: id, State: 'unknown', Progress: String(e.message || e) }); t = setTimeout(poll, (everyMs || 1000) * 3); } });
    }
    poll();
    return { stop: function () { stopped = true; clearTimeout(t); }, cancel: function () { return postJson('/api/jobs/cancel', { id: id }); } };
  }
  function startJob(url, body, onUpdate, everyMs, onEnd) {
    return postJson(url, body).then(function (a) { refreshShell(); return watchJob(a.data.JobId, onUpdate, everyMs, onEnd); });
  }
  // A file the person chose (an <input type=file>'s File): its bytes go in one guarded POST to an upload action (Register-ClipUpload). Answers { ok, changed, data }.
  function upload(url, file) {
    return fetch(url, { method: 'POST', credentials: 'same-origin', cache: 'no-store', headers: { 'Content-Type': 'application/octet-stream', 'X-Clip-Form': formToken, 'X-Clip-Name': encodeURIComponent(file && file.name ? file.name : 'upload') }, body: file })
      .then(function (r) {
        if (!r.ok) { return r.text().then(function (t) { var e = new Error(t || ('the server answered ' + r.status)); e.status = r.status; throw e; }); }
        return r.json();
      });
  }
  // The window is closing: one POST that outlives the page (keepalive). For a page's close hook only; its answer cannot be read.
  function sendOnClose(url, body) {
    try { fetch(url, { method: 'POST', keepalive: true, credentials: 'same-origin', headers: { 'Content-Type': 'application/json', 'X-Clip-Form': formToken }, body: JSON.stringify(body || {}) }); } catch (e) { /* the window is going: nothing more can be done */ }
  }

  // ---------- the side menu ----------
  function buildMenu() {
    $('menu-toggle').querySelector('.ico').appendChild(icon('menu'));
    var box = $('menu-rows'), approved = shell.look === 'approved', lastGroup = 1;
    var order = approved ? TODAY_ORDER.map(function (k) { return PAGES.filter(function (p) { return p.key === k; })[0]; }) : PAGES;
    order.forEach(function (p) {
      if (!approved && (p.group || 1) !== lastGroup) { box.appendChild(el('div', { cls: 'menu-hair', attrs: { 'aria-hidden': 'true' } })); lastGroup = p.group || 1; }
      var b = el('button', 'menu-row'); b.type = 'button'; b.dataset.page = p.key;
      b.title = p.tip ? (p.name + ': ' + p.tip) : p.name;
      b.setAttribute('aria-label', p.name);
      var ic = el('span', 'ico'); ic.appendChild(icon(p.icon)); b.appendChild(ic);
      b.appendChild(el('span', 'name', p.name));
      var cnt = el('span', 'cnt'); b.appendChild(cnt);
      var dot = el('span', 'dot'); dot.hidden = true; b.appendChild(dot);
      b.addEventListener('click', function () { showPage(p.key, p.params); });
      box.appendChild(b);
      menu.rows[p.key] = { button: b, cnt: cnt, dot: dot, page: p };
    });
    $('menu-toggle').addEventListener('click', function () { setMenuOpen(!menu.open, true); if (shell.saveWanted) { postJson('/api/shell/fold', { state: menu.open ? 'open' : 'folded' }).catch(function () { /* not remembered: nothing else is wrong */ }); } });
  }
  function setCounts(d) {
    PAGES.forEach(function (p) {
      var r = menu.rows[p.key];
      var n = p.count ? Number(d[p.count] || 0) : 0;
      r.cnt.textContent = n > 0 ? '[' + n + ']' : '';
      if (p.dot) { r.dot.hidden = !(Number(d[p.dot] || 0) > 0); }
    });
    if (d.Status !== undefined) { $('status-line').textContent = d.Status || ''; }
  }
  // The mark: ONE element (the warm fill and its 2 px gold edge) that slides from the old page's row to the new one, 220 ms, ease in and out. The first time it is simply in place.
  function placeMark(animate) {
    var mark = $('menu-mark'), r = menu.rows[ROW_OF[menu.page] || menu.page];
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
  $('menu-mark').addEventListener('transitionend', function (e) { if (e.propertyName === 'transform') { e.currentTarget.classList.remove('moving'); } });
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
  // The open menu never sits over a control he is using: it is a navigator. It folds itself when a page is picked, when he presses on the page or tabs into it,
  // and on Escape; the web window always opens with it folded (?menu=open opens it, for a picture). Folding this way is not remembered: only the toggle is.
  function foldIfOpen() { if (menu.open) { setMenuOpen(false, true); } }
  // The open menu stops above whatever the page says (the Preview's timeline: Clip-Home.ps1 Set-MenuReach). Everywhere else it is as tall as the window.
  function setMenuReach() {
    var m = $('side-menu'), def = shell.defs[menu.page], stop = (menu.open && def && def.menuStop && shell.mounted[menu.page]) ? def.menuStop() : null;
    if (stop) {
      var win = $('win').getBoundingClientRect(), tl = stop.getBoundingClientRect();
      var y = tl.top - win.top - 1;
      m.style.bottom = 'auto'; m.style.height = Math.max(120, y - 14 - 1) + 'px';
    } else { m.style.height = ''; m.style.bottom = ''; }
  }

  // ---------- the pages ----------
  function makeApi(key) {
    return {
      key: key, ui: UI, el: el, icon: icon,
      look: shell.look,      // 'audit' (the default every page builds) or 'approved' (test-only, ?look=approved: the look as he approved it, for a before/after picture)
      fetchJson: fetchJson, postJson: postJson, upload: upload, startJob: startJob, watchJob: watchJob, sendOnClose: sendOnClose,
      navigate: function (k, params) { showPage(k, params); },
      setStatus: function (t) { $('status-line').textContent = t || ''; },
      setCounts: setCounts,
      refreshShell: refreshShell,
      toast: UI.toast,
      isCurrent: function () { return menu.page === key; },
      reachChanged: setMenuReach
    };
  }
  function pageName(key) { return (menu.rows[key] && menu.rows[key].page.name) || NAMES[key] || key; }
  // Loads pages/<key>/page.css and page.js once; resolves when the page has registered itself.
  function loadPage(key) {
    if (shell.defs[key]) { return Promise.resolve(shell.defs[key]); }
    if (shell.loading[key]) { return shell.loading[key]; }
    shell.loading[key] = new Promise(function (resolve, reject) {
      var css = el('link'); css.rel = 'stylesheet'; css.href = '/static/pages/' + key + '/page.css'; document.head.appendChild(css);
      var s = el('script'); s.src = '/static/pages/' + key + '/page.js';
      s.onload = function () { if (shell.defs[key]) { resolve(shell.defs[key]); } else { reject(new Error('the ' + key + ' page did not register itself')); } };
      s.onerror = function () { reject(new Error('the ' + key + ' page could not be loaded')); };
      document.body.appendChild(s);
    });
    return shell.loading[key];
  }
  function leaveCurrent() {
    var k = menu.page; if (!k || !shell.mounted[k]) { return; }
    var d = shell.defs[k]; if (d && d.leave) { try { d.leave(); } catch (e) { UI.toast(String(e.message || e), { kind: 'bad' }); } }
    shell.roots[k].hidden = true;
  }
  var showSeq = 0;
  function showPage(key, params) {
    if (ALIAS[key]) { var al = ALIAS[key]; key = al.page; params = Object.assign({}, al.params, params || {}); }
    var before = menu.page, seq = ++showSeq;
    if (before !== null) { foldIfOpen(); }      // a pick folds the open menu; the first page of a start does not (?menu=open shows it open)
    if (before !== key) { leaveCurrent(); }
    menu.page = key;
    var row = ROW_OF[key] || key;
    PAGES.forEach(function (p) { var b = menu.rows[p.key].button; if (p.key === row) { b.setAttribute('aria-current', 'page'); } else { b.removeAttribute('aria-current'); } });
    placeMark(before !== null && before !== key);
    var note = $('page-note');
    if (!shell.exists[key]) {
      note.textContent = pageName(key) + ': not rebuilt yet.'; note.hidden = false; setMenuReach(); remember(key);
      return Promise.resolve(null);
    }
    note.hidden = true; note.textContent = '';
    return loadPage(key).then(function (def) {
      if (seq !== showSeq) { return null; }
      if (!shell.mounted[key]) {
        var root = el('section', { cls: 'page', id: 'page-' + key, attrs: { 'aria-label': pageName(key) } }); $('host').appendChild(root);
        shell.roots[key] = root; shell.apis[key] = makeApi(key);
        def.mount(root, shell.apis[key]); shell.mounted[key] = true;
      }
      shell.roots[key].hidden = false;
      setMenuReach(); remember(key);
      return Promise.resolve(def.enter ? def.enter(params || {}) : null).then(function () { setMenuReach(); return def; });      // a page's enter may return a promise (its first data)
    }, function (err) {
      if (seq !== showSeq) { return null; }
      note.textContent = pageName(key) + ': ' + String(err.message || err); note.hidden = false; setMenuReach();
      return null;
    });
  }
  // The last page shown is remembered in settings.json (webPage). Not when the address chose the page or the fold (a picture, a test).
  function remember(key) { if (shell.saveWanted && key !== shell.lastSaved && key !== 'demo') { shell.lastSaved = key; postJson('/api/shell/page', { page: key }).catch(function () { /* not remembered */ }); } }
  function refreshShell() { return fetchJson('/api/shell').then(function (f) { shell.facts = f; setCounts(f); return f; }, function () { return null; }); }

  window.ClipStudio = {
    registerPage: function (key, def) { if (!/^[a-z][a-z0-9-]{0,30}$/.test(key) || !def || typeof def.mount !== 'function') { throw new Error('registerPage: a page name and a mount function'); } if (shell.defs[key]) { throw new Error('registerPage: ' + key + ' is registered twice'); } shell.defs[key] = def; },
    showPage: showPage, setMenuOpen: setMenuOpen, menu: menu, shell: shell
  };

  // ---------- start ----------
  var q = new URLSearchParams(location.search);
  if (q.get('menu') || q.get('page') || q.get('look')) { shell.saveWanted = false; }
  if (location.search.indexOf('t=') >= 0 && window.history && history.replaceState) {      // the token has done its job (it is in a cookie now): take it out of the address bar
    var keep = new URLSearchParams(location.search); keep.delete('t'); var s = keep.toString(); history.replaceState(null, '', location.pathname + (s ? '?' + s : ''));
  }
  fetchJson('/api/shell').then(function (f) {
    if (q.get('look') === 'approved' && f.TestHooks) { shell.look = 'approved'; }
    document.documentElement.setAttribute('data-look', shell.look);
    buildMenu();
    shell.facts = f; (f.Pages || []).forEach(function (k) { shell.exists[k] = true; }); setCounts(f);
    setMenuOpen(q.get('menu') === 'open', false);
    var first = q.get('page') || f.LastPage || f.Opening || 'preview';
    shell.lastSaved = f.LastPage;
    return showPage(first, { clip: q.get('clip') });
  }).then(function () {
    setMenuReach(); document.documentElement.setAttribute('data-ready', '1'); document.dispatchEvent(new CustomEvent('cs-ready'));
  }, function (err) { var n = $('page-note'); n.textContent = String(err && err.message ? err.message : err); n.hidden = false; });
  window.addEventListener('resize', function () { setMenuReach(); placeMark(false); });
  $('host').addEventListener('pointerdown', foldIfOpen);
  var tabAt = 0;      // focus that Tab moved into the page folds the menu; focus a page's own script moves does not
  document.addEventListener('keydown', function (e) { if (e.key === 'Tab') { tabAt = Date.now(); } }, true);
  $('host').addEventListener('focusin', function () { if (Date.now() - tabAt < 600) { foldIfOpen(); } });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && menu.open) { foldIfOpen(); $('menu-toggle').focus(); } });
  // The window is closing: each page shown so far gets its close hook (My socials saves what is unsaved, as today's Close-Page does).
  window.addEventListener('pagehide', function () { Object.keys(shell.mounted).forEach(function (k) { var d = shell.defs[k]; if (d && d.close) { try { d.close(); } catch (e) { /* closing */ } } }); });
  setInterval(function () { if (!document.hidden) { refreshShell(); } }, 15000);
})();
