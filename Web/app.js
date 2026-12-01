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
    { key: 'library', name: 'Library', icon: 'library', count: 'Unseen', dot: 'Unseen', dotTip: "New clips you haven't watched", params: { view: 'last' }, tip: 'Every clip at every stage, and the finished ones to watch.' },
    { key: 'post', name: 'Post', icon: 'post', count: 'Posted', dot: 'Posted', dotTip: 'Clips waiting to be posted', tip: 'Clips saved as ready to post, one at a time onto TikTok.' },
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
  // What a person may read when a request did not work is decided HERE, once. An error from this file is marked e.plain and its message is a sentence: the server's own
  // words when it answered with a refusal (e.status), or one of two plain sentences when no answer came (e.noAnswer) or the answer could not be read. The browser's raw
  // words ('TypeError: Failed to fetch', 'Load failed') never leave this file, so a page that prints e.message prints a sentence.
  function plainFault(text, more) { var e = new Error(text); e.plain = true; Object.keys(more || {}).forEach(function (k) { e[k] = more[k]; }); return e; }
  function refused(r) {
    function give(t) { throw plainFault(t || ('the server answered ' + r.status), { status: r.status }); }
    return r.text().then(give, function () { give(''); });
  }
  function answered(r) { if (!r.ok) { return refused(r); } return r.json().then(null, function () { throw plainFault('Clip Studio sent an answer that could not be read. Try again.'); }); }
  function unanswered() { throw plainFault('Clip Studio did not answer. Try again.', { noAnswer: true }); }
  // What a person reads when something did not work: an error this file marked plain is said as it is. Anything else is a fault in a page's own script: one plain
  // sentence on the page, and its raw words to the console for whoever looks there.
  function plainError(e) {
    if (e && e.plain) { return String(e.message); }
    if (window.console && console.error) { console.error(e); }
    return 'Something went wrong. Try again.';
  }
  // A read (GET). One that gets no answer is asked ONCE more, a moment later, before anyone is told: one missed request changes nothing a person sees. A poll asks
  // with tries = 1 (it has its own rule, below). A change (POST) is never sent twice.
  function readJson(url, tries) {
    return fetch(url, { credentials: 'same-origin', cache: 'no-store' }).then(answered, function () {
      if (tries > 1) { return new Promise(function (res) { setTimeout(res, 300); }).then(function () { return readJson(url, tries - 1); }); }
      return unanswered();
    });
  }
  function fetchJson(url) { return readJson(url, 2); }
  // Every change is a POST of JSON with this page load's anti-forgery token; the cookie goes by itself. Answers { ok, changed, data } or rejects with the server's words.
  function postJson(url, body) {
    return fetch(url, { method: 'POST', credentials: 'same-origin', cache: 'no-store', headers: { 'Content-Type': 'application/json', 'X-Clip-Form': formToken }, body: JSON.stringify(body || {}) })
      .then(answered, unanswered);
  }
  // A long job: start it (a POST that answers { data: { JobId } }) and watch it until it ends. onUpdate gets the job's view each poll (State, Progress, Result ...).
  // onEnd(view), optional: called once when the job has ended (done, failed, cancelled); the shell also says so to every page with a 'cs-job-end' event on document.
  // A poll that gets NO answer changes nothing a person sees: the job's last state and words stay, and it is asked again at its usual pace. Two missed in a row are the
  // engine rule (engineStopped, below: the one plain line), and from then it asks every third beat; the next answer takes the line away. A poll the server REFUSES (it no
  // longer knows the job) is told to the page as State 'unknown' with the server's own words, as before.
  function watchJob(id, onUpdate, everyMs, onEnd) {
    var stopped = false, t = 0, missed = 0, every = everyMs || 1000;
    function poll() {
      if (stopped) { return; }
      readJson('/api/jobs/status?id=' + encodeURIComponent(id), 1).then(function (j) {
        if (stopped) { return; } missed = 0; engineAnswered(); if (onUpdate) { onUpdate(j); }
        if (j.State === 'running') { t = setTimeout(poll, every); }
        else { refreshShell(); if (onEnd) { try { onEnd(j); } catch (e) { UI.toast(plainError(e), { kind: 'bad' }); } } document.dispatchEvent(new CustomEvent('cs-job-end', { detail: j })); }
      }, function (e) {
        if (stopped) { return; }
        if (e && e.noAnswer) { missed++; if (missed >= 2) { engineStopped(); } t = setTimeout(poll, missed >= 2 ? every * 3 : every); return; }
        if (onUpdate) { onUpdate({ Id: id, State: 'unknown', Progress: plainError(e) }); } t = setTimeout(poll, every * 3);
      });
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
      .then(answered, unanswered);
  }
  // The window is closing: one POST that outlives the page (keepalive). For a page's close hook only; its answer cannot be read.
  function sendOnClose(url, body) {
    try { fetch(url, { method: 'POST', keepalive: true, credentials: 'same-origin', headers: { 'Content-Type': 'application/json', 'X-Clip-Form': formToken }, body: JSON.stringify(body || {}) }); } catch (e) { /* the window is going: nothing more can be done */ }
  }

  // ---------- the side menu ----------
  function buildMenu() {
    $('menu-toggle').querySelector('.ico').appendChild(icon('menu'));
    var box = $('menu-rows'), sbox = $('strip-rows'), approved = shell.look === 'approved', lastGroup = 1;
    $('menu-fold').appendChild(foldArrow());
    var order = approved ? TODAY_ORDER.map(function (k) { return PAGES.filter(function (p) { return p.key === k; })[0]; }) : PAGES;
    order.forEach(function (p) {
      if (!approved && (p.group || 1) !== lastGroup) { box.appendChild(el('div', { cls: 'menu-hair', attrs: { 'aria-hidden': 'true' } })); sbox.appendChild(el('div', { cls: 'menu-hair', attrs: { 'aria-hidden': 'true' } })); lastGroup = p.group || 1; }
      var b = el('button', 'menu-row'); b.type = 'button'; b.dataset.page = p.key;
      b.title = p.tip ? (p.name + ': ' + p.tip) : p.name;
      b.setAttribute('aria-label', p.name);
      b.appendChild(el('span', 'name', p.name));
      var dot = el('span', 'dot'); dot.hidden = true; if (p.dotTip) { dot.title = p.dotTip; } b.appendChild(dot);
      var cnt = el('span', 'cnt'); b.appendChild(cnt);
      b.addEventListener('click', function () { showPage(p.key, p.params); });
      box.appendChild(b);
      // the strip: the same page as one icon, always there; the names open beside it
      var sb = el('button', 'strip-btn'); sb.type = 'button'; sb.dataset.strip = p.key; sb.title = b.title; sb.setAttribute('aria-label', p.name); sb.tabIndex = -1;
      var sic = el('span', 'ico'); sic.appendChild(icon(p.icon)); sb.appendChild(sic);
      var sdot = el('span', 'dot'); sdot.hidden = true; if (p.dotTip) { sdot.title = p.dotTip; } sb.appendChild(sdot);
      sb.addEventListener('click', function () { showPage(p.key, p.params); });
      sbox.appendChild(sb);
      menu.rows[p.key] = { button: b, strip: sb, cnt: cnt, dot: dot, sdot: sdot, page: p };
    });
    $('menu-toggle').addEventListener('click', function () { chooseFold(!menu.open); });
    $('menu-fold').addEventListener('click', function () { chooseFold(false); $('menu-toggle').focus(); });
    // Escape folds the menu only while the focus is in the strip or the menu itself (never from the page)
    function escFold(e) { if (e.key === 'Escape' && menu.open) { chooseFold(false); $('menu-toggle').focus(); } }
    $('side-menu').addEventListener('keydown', escFold); $('menu-strip').addEventListener('keydown', escFold);
  }
  // The fold arrow of the menu's head: two chevrons pointing left (drawn here; no character outside ASCII in a web file)
  function foldArrow() {
    var NS = 'http://www.w3.org/2000/svg', s = document.createElementNS(NS, 'svg');
    s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); s.setAttribute('focusable', 'false'); s.setAttribute('fill', 'none'); s.setAttribute('stroke', 'currentColor');
    s.setAttribute('stroke-width', '1.6'); s.setAttribute('stroke-linecap', 'round'); s.setAttribute('stroke-linejoin', 'round');
    ['M12.5 6l-6 6 6 6', 'M19 6l-6 6 6 6'].forEach(function (d) { var p = document.createElementNS(NS, 'path'); p.setAttribute('d', d); s.appendChild(p); });
    return s;
  }
  // His own open or fold (the arrow, or Escape in the menu): it moves the menu and is remembered, as settings.json 'menu' (the server's /api/shell/fold). A page pick or a press on the page never does this.
  function chooseFold(open) {
    setMenuOpen(open, true);
    if (shell.saveWanted) { postJson('/api/shell/fold', { state: open ? 'open' : 'folded' }).catch(function () { /* not remembered: nothing else is wrong */ }); }
  }
  // How the menu rests at a start: the way he left it. The server says whether he ever chose (FoldSaved); a menu nobody set rests OPEN, the first start ever.
  function restingFold(f) { return f.Fold === 'open' || f.FoldSaved === false; }
  // The look's name for the menu's footer, from where the app already knows it (/api/shell/looks: the look the web pages wear). The font set is not known anywhere yet, so only the look is shown.
  function setFooter() {
    return fetchJson('/api/shell/looks').then(function (j) {
      var name = '', worn = j && j.Worn;
      ((j && j.Looks) || []).forEach(function (k) { if (k.Name === worn) { name = k.Label; } });
      if (j && j.Foot) { $('menu-foot').textContent = j.Foot; } else if (name) { $('menu-foot').textContent = 'Look: ' + name; }
    }, function () { /* no footer: nothing else is wrong */ });
  }
  function setCounts(d) {
    PAGES.forEach(function (p) {
      var r = menu.rows[p.key];
      var n = p.count ? Number(d[p.count] || 0) : 0;
      r.cnt.textContent = n > 0 ? '[' + n + ']' : '';
      if (p.dot) { r.dot.hidden = r.sdot.hidden = !(Number(d[p.dot] || 0) > 0); }
    });
    if (d.Status !== undefined) { setStatusText(d.Status); }
  }
  // The status line ("5 clips to watch") is in the header folded and in the menu's head open; with no words there is no square either.
  function setStatusText(t) {
    t = t || '';
    $('status-line').textContent = t; $('menu-status').textContent = t; $('menu-status').hidden = !t; document.querySelector('#header .status').hidden = !t;
  }
  // The mark: ONE element (the warm fill, and its glow) that slides from the old page's row to the new one, 220 ms, ease in and out. The first time it is simply in place.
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
    $('menu-strip').classList.toggle('menu-is-open', open);
    $('win').classList.toggle('menu-open', open);
    $('menu-toggle').setAttribute('aria-expanded', open ? 'true' : 'false');
    setMenuReach();
  }
  // The menu rests the way he left it and only he moves it: its own arrow, or Escape while the focus is in it. Picking a page or pressing on the page leaves it as it is.
  // An address that names a page or a fold (a picture, a test) starts as the address says, folded unless ?menu=open, and saves nothing.
  // The strip is always there, the full height. The open menu is a panel beside it: it starts at the top of the window like the strip and stops above whatever the page says (the Preview's timeline:
  // Clip-Home.ps1 Set-MenuReach); on a page that says nothing it runs to the bottom.
  function setMenuReach() {
    var m = $('side-menu'), def = shell.defs[menu.page], stop = (menu.open && def && def.menuStop && shell.mounted[menu.page]) ? def.menuStop() : null;
    var win = $('win').getBoundingClientRect();
    placeContent();
    if (shell.toolRoom) { shell.toolRoom(); }      // the tool line's room, measured again where the window or the fold may have re-wrapped it
    if (stop) { m.style.bottom = 'auto'; m.style.height = Math.max(120, stop.getBoundingClientRect().top - win.top - 1) + 'px'; }
    else { m.style.height = ''; m.style.bottom = ''; }
  }

  // The page column. A page that says it is fluid (data-fluid on its root: the Preview monitor) gets class 'fill' on #content: it spans the window, and the page keeps its own words clear of the
  // panel with --menu-over. Every other page is a fixed 1340 column: while the menu rests open and would cover its left edge, the column starts to the right of the panel (class 'shift', moving
  // with the fold) and scrolls sideways inside the window where 1340 no longer fits.
  // --menu-over (on #win): how many px the OPEN panel covers over the page column's left edge (its right edge, 56 + 265, less the column's own default left); 0px folded.
  function placeContent() {
    var c = $('content'), w = $('win'), root = shell.roots[menu.page];
    var fluid = !!(root && !root.hidden && root.hasAttribute('data-fluid')) || !$('first-screen').hidden;
    var left0 = fluid ? 82 : 82 + (w.clientWidth - 1448) / 2;
    var over = menu.open ? Math.max(0, Math.round(56 + 265 - left0)) : 0;
    var gap = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--menu-gap')) || 20;
    w.style.setProperty('--menu-over', over + 'px');
    w.style.setProperty('--menu-beside', (over > 0 ? over + gap : 0) + 'px');      // the cover and the one gap: where a page beside the open menu starts
    c.classList.toggle('fill', fluid);
    c.classList.toggle('shift', !fluid && over > 0);
  }

  // ---------- the pages ----------
  function makeApi(key) {
    return {
      key: key, ui: UI, el: el, icon: icon,
      look: shell.look,      // 'audit' (the default every page builds) or 'approved' (test-only, ?look=approved: the look as he approved it, for a before/after picture)
      fetchJson: fetchJson, postJson: postJson, upload: upload, startJob: startJob, watchJob: watchJob, sendOnClose: sendOnClose,
      navigate: function (k, params) { showPage(k, params); },
      setStatus: function (t) { setStatusText(t); },
      setCounts: setCounts,
      refreshShell: refreshShell,
      toast: UI.toast,
      say: plainError,      // say(e): what a person reads when a request or a press did not work (never the browser's raw error words)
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
      s.onload = function () { if (shell.defs[key]) { resolve(shell.defs[key]); } else { reject(plainFault('This page could not be opened. Quit Clip Studio and open it again.')); } };
      s.onerror = function () { reject(plainFault('This page could not be opened. Quit Clip Studio and open it again.')); };
      document.body.appendChild(s);
    });
    return shell.loading[key];
  }
  function leaveCurrent() {
    var k = menu.page; if (!k || !shell.mounted[k]) { return; }
    var d = shell.defs[k]; if (d && d.leave) { try { d.leave(); } catch (e) { UI.toast(plainError(e), { kind: 'bad' }); } }
    shell.roots[k].hidden = true;
  }
  var showSeq = 0;
  function showPage(key, params) {
    if (ALIAS[key]) { var al = ALIAS[key]; key = al.page; params = Object.assign({}, al.params, params || {}); }
    var before = menu.page, seq = ++showSeq;
    if (before !== key) { leaveCurrent(); }
    menu.page = key;
    var row = ROW_OF[key] || key;
    $('first-screen').hidden = true;
    PAGES.forEach(function (p) { var rr = menu.rows[p.key]; if (p.key === row) { rr.button.setAttribute('aria-current', 'page'); rr.strip.setAttribute('aria-current', 'page'); } else { rr.button.removeAttribute('aria-current'); rr.strip.removeAttribute('aria-current'); } });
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
      note.textContent = pageName(key) + ': ' + plainError(err); note.hidden = false; setMenuReach();
      return null;
    });
  }
  // The first screen of a start with nothing made: no page is current, so no row is marked. Any page shown after it takes its place.
  // Its words are the server's (/api/home): EmptyHint when there is no recording at all (a Mac cannot record a stream). Where the machine can open its recordings folder
  // (CanOpenFolder, M22) one short line names the folder and the first button is 'Open the folder' (POST /api/home/open-folder, as the Recordings door), with
  // 'Open Recordings' kept as the second, plain button. The page asks the server what the machine can do; it never guesses the machine.
  var fscr = { door: false };
  function firstSay(t, bad) { fscr.said.textContent = t; fscr.said.classList.toggle('bad', !!bad); fscr.said.hidden = !t; }
  function firstMainPress() {
    if (!fscr.door) { showPage('home'); return; }
    postJson('/api/home/open-folder', {}).then(function (r) { firstSay(String((r && r.data && r.data.Said) || 'Opened the folder.'), false); }, function (e) { firstSay(plainError(e), true); });
  }
  function showFirstScreen() {
    var box = $('first-screen');
    showSeq++; leaveCurrent(); menu.page = null;
    PAGES.forEach(function (p) { menu.rows[p.key].button.removeAttribute('aria-current'); menu.rows[p.key].strip.removeAttribute('aria-current'); });
    placeMark(false);
    $('page-note').hidden = true;
    if (!box.firstChild) {
      fscr.line = el('p', 'first-line', 'Nothing is made yet. Open Recordings to start.'); box.appendChild(fscr.line);
      fscr.where = el('p', { cls: 'first-where', id: 'first-where' }); fscr.where.hidden = true; box.appendChild(fscr.where);
      var btns = el('div', 'first-btns');
      fscr.main = UI.mainButton('Open Recordings', { onClick: firstMainPress }); fscr.main.id = 'first-main'; btns.appendChild(fscr.main);      // the first screen's ONE gold button: the next thing to do
      fscr.second = UI.button('Open Recordings', { onClick: function () { showPage('home'); } }); fscr.second.id = 'first-second'; fscr.second.hidden = true; btns.appendChild(fscr.second);
      box.appendChild(btns);
      fscr.said = el('p', { cls: 'first-said', id: 'first-said', attrs: { role: 'status' } }); fscr.said.hidden = true; box.appendChild(fscr.said);
    }
    // the words are true both ways: no recordings at all (the server's EmptyHint, true on the machine it runs on), or recordings but no finished clip
    fetchJson('/api/home').then(function (h) {
      var recs = !!h && Number(h.Count) > 0;
      fscr.line.textContent = recs ? 'No clips are made yet. Open Recordings and pick one to find its clips.' : String((h && h.EmptyHint) || 'No recordings yet.');
      fscr.door = !recs && !!(h && h.CanOpenFolder && h.Folder);
      fscr.where.textContent = fscr.door ? 'Your recordings folder is ' + h.Folder + '.' : ''; fscr.where.hidden = !fscr.door;
      fscr.main.setText(fscr.door ? 'Open the folder' : 'Open Recordings'); fscr.second.hidden = !fscr.door;
      setMenuReach();
    }, function () { /* the general line stays */ });
    box.hidden = false; setMenuReach();
    return Promise.resolve(null);
  }
  // The last page shown is remembered in settings.json (webPage). Not when the address chose the page or the fold (a picture, a test).
  function remember(key) { if (shell.saveWanted && key !== shell.lastSaved && key !== 'demo') { shell.lastSaved = key; postJson('/api/shell/page', { page: key }).catch(function () { /* not remembered */ }); } }
  // The engine stops (it is quit from Settings, or its process dies): the window stays up. Two polls in a row that fail say so, in one line; the next one that answers takes it away.
  // A job's poll counts the same way (watchJob, above): one missed poll shows nothing, two in a row show the line.
  var pollFails = 0;
  function engineAnswered() { pollFails = 0; $('engine-note').hidden = true; }
  function engineStopped() { $('engine-note').textContent = "Clip Studio's engine has stopped. Quit and open it again."; $('engine-note').hidden = false; }
  function refreshShell() {
    return readJson('/api/shell', 1).then(function (f) {
      engineAnswered(); shell.facts = f; setCounts(f); return f;
    }, function () {
      pollFails++; if (pollFails >= 2) { engineStopped(); }
      return null;
    });
  }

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
    // M22: a missing tool (ffmpeg, ffprobe), said once at the top: /api/shell's Missing ('' when nothing is missing).
    // ONE short line, the rest of the words behind it as its tooltip (W-0560: no long sentence across the window). The words are the server's: the FIRST sentence of
    // Missing is shown, and the rest of Missing is the tooltip.
    if (f.Missing && !$('tool-note')) {
      var tn = document.createElement('p'); tn.id = 'tool-note'; tn.setAttribute('role', 'status');
      var whole = String(f.Missing), cut = /^(.*?[.!?])\s+\S/.exec(whole);
      tn.textContent = cut ? cut[1] : whole;
      var rest = cut ? whole.slice(cut[1].length).trim() : '';      // the tip holds only what the line does not already say (AMBER 11-30: the short sentence was read twice)
      if (rest) { UI.tip(tn, rest); }
      $('page-note').parentNode.insertBefore(tn, $('page-note'));
      // The page area gives the line its height: the host is padded at its top by the line's own box, measured (no fixed number: the line may wrap), and by nothing when the
      // line is not on show. So a page that fills the host still ends where the host ends, and each page's own fit rules work as with no line at all.
      shell.toolRoom = function () { $('host').style.setProperty('--tool-h', tn.offsetHeight + 'px'); };
      shell.toolRoom();
      if (window.ResizeObserver) { new ResizeObserver(function () { requestAnimationFrame(shell.toolRoom); }).observe(tn); }      // a frame later, never inside the observer's own callback
    }
    setMenuOpen(q.get('menu') ? q.get('menu') === 'open' : (shell.saveWanted ? restingFold(f) : false), false);
    shell.lastSaved = f.LastPage;
    // The first page: the address (?page=) wins. Otherwise the server's Opening (Routes\shell.ps1): 'stages' when a finished clip exists and Stages has a recording to show,
    // 'preview' when finished clips exist but Stages has none, else 'home' (nothing made yet), which shows the first screen, one line that says what to do first.
    // The last page used is not read.
    var first = q.get('page') || (f.Opening === 'preview' || f.Opening === 'stages' ? f.Opening : null);
    return setFooter().then(function () {
      if (!first) { return showFirstScreen(); }
      return showPage(first, { clip: q.get('clip') });
    });
  }).then(function () {
    setMenuReach(); document.documentElement.setAttribute('data-ready', '1'); document.dispatchEvent(new CustomEvent('cs-ready'));
  }, function (err) { var n = $('page-note'); n.textContent = plainError(err); n.hidden = false; });
  window.addEventListener('resize', function () { setMenuReach(); placeMark(false); });
  // The window is closing: each page shown so far gets its close hook (My socials saves what is unsaved, as today's Close-Page does).
  window.addEventListener('pagehide', function () { Object.keys(shell.mounted).forEach(function (k) { var d = shell.defs[k]; if (d && d.close) { try { d.close(); } catch (e) { /* closing */ } } }); });
  setInterval(function () { if (!document.hidden) { refreshShell(); } }, 15000);
})();
