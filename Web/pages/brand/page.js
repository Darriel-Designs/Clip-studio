// The Brand page (Clip-Brand.ps1), as a page module. Every word, colour and number comes from /api/brand (Routes/brand.ps1); every change is made by the engine
// (GET /api/brand/look sends the brand being edited and ONE change, and gets back the brand the engine made of it and its look); only Save writes (POST /api/brand/save).
// The page preview is drawn here, in the page, from the covers the engine lays out (Cover-Design.ps1 Get-CoverTile, the clip maker's own code), sent as data and
// built with createElement: no HTML is parsed, no picture is drawn by another program. ASCII-only source.
(function () {
  'use strict';
  var NOT_SAVED = 'Not saved yet.';
  var SAVED_SHORT = 'Saved. New clips get this brand; make older ones again.';
  var SAVED_FULL = 'Saved. Every clip made from now on gets this brand. To put it on a clip you already made, make that clip again.';

  ClipStudio.registerPage('brand', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el, self = this;
      var S = { stat: null, look: null, brand: null, dirty: false, gen: 0, busy: false, pending: [], hoverKit: '', tab: '' };
      var R = {};      // the elements drawn from the data
      var timers = {};

      // ---------- the head: the title, the page's line, Undo changes and SAVE BRAND (the one gold action) ----------
      var head = el('div', { id: 'br-head' });
      var words = el('div', 'br-words');
      words.appendChild(el('h1', { id: 'br-title', text: 'Brand' }));
      words.appendChild(ui.shortLabel('Your page, as a stranger sees it', 'Your page, as a stranger sees it. Every cover takes its colour, lettering and layout from here.', 'br-sub'));
      head.appendChild(words);
      var status = ui.statusLine(); status.root.id = 'br-status'; head.appendChild(status.root);
      var undo = ui.button('Undo changes', { size: 'big', tip: 'Back to the brand as it was last saved.', onClick: function () { reload('Back to the saved brand.'); } }); undo.id = 'br-undo'; head.appendChild(undo);
      var save = ui.mainButton('Save brand', { tip: 'Every clip made from now on gets this brand.', onClick: function () { saveBrand(false); } }); save.id = 'br-save'; head.appendChild(save);
      root.appendChild(head);

      // ---------- the left column: the page preview, Try a headline ----------
      var left = el('div', { id: 'br-left' });
      var stage = el('div', { id: 'br-stage', attrs: { role: 'img', 'aria-label': 'Your page, as a stranger sees it: nine covers and your newest clip in the feed' } });
      var pv = el('div', { id: 'br-pv' }); stage.appendChild(pv);
      left.appendChild(stage);
      var sampleRow = el('div', { id: 'br-try' });
      var sample = ui.textField({ label: 'Try a headline', maxLength: 110, onInput: function () { later('sample', function () { want('', '', ''); }, 250); } });
      sample.input.id = 'br-sample';
      ui.tip(sampleRow, 'Type any headline to see it on the newest cover. CAPITALS or *stars* mark the punch words. Start with #12 to give it a number, or [Name] to put it in another series.');
      sampleRow.appendChild(sample.root); left.appendChild(sampleRow);
      left.appendChild(ui.shortLabel('CAPITALS or *stars* mark the punch words', 'Words in CAPITALS, or between *stars*, are the punch words and get the accent.', 'br-note'));
      root.appendChild(left);

      // ---------- the right column: the tabs, and the page check ----------
      var right = el('div', { id: 'br-right' });
      var TABS = [{ value: 'kits', text: 'Kits' }, { value: 'identity', text: 'Identity' }, { value: 'colour', text: 'Colour' }, { value: 'type', text: 'Type' }, { value: 'cover', text: 'Cover' }, { value: 'more', text: 'More' }, { value: 'applook', text: 'App look' }];
      var tabs = ui.tabs(TABS, { label: 'Parts of your brand', fill: true, onChange: function (v) { showTab(v); } }); tabs.root.id = 'br-tabs';
      right.appendChild(tabs.root);
      var body = el('div', { id: 'br-body', cls: 'ui-scroll' }); right.appendChild(body);
      var panels = {};
      TABS.forEach(function (t) { var p = el('div', { cls: 'br-panel', id: 'br-tab-' + t.value, attrs: { role: 'tabpanel', 'aria-label': t.text } }); p.hidden = true; panels[t.value] = p; body.appendChild(p); });
      var checkList = el('div', { id: 'br-checks' });
      var checkFold = ui.fold('Page check', function (b) { b.appendChild(checkList); }, { tip: 'The page judged as a set: one look, reading, length, the part a profile shows, frame one, the series, the lettering.' });
      checkFold.root.id = 'br-check';
      var checkCount = el('span', { id: 'br-count' }); checkFold.root.appendChild(checkCount);
      right.appendChild(checkFold.root);
      root.appendChild(right);

      // ---------- fluid: fit the page to the width the shell gives it, clear of the open menu ----------
      root.setAttribute('data-fluid', '');
      var shellWin = document.getElementById('win'), shellContent = document.getElementById('content');
      function fitFluid() {
        if (!shellWin || !shellContent || root.hidden) { return; }
        var over = parseFloat(shellWin.style.getPropertyValue('--menu-over')) || 0; over = over > 0 ? over + 6 : 0;
        var avail = shellContent.clientWidth - over;
        var s = avail >= 1340 ? 1 : Math.max(0.6, Math.min(1, (avail - 24 - 560) / 700));
        root.style.setProperty('--br-over', over + 'px'); root.style.setProperty('--br-s', String(s)); root.style.setProperty('--br-lw', Math.round(700 * s) + 'px');
      }
      self._fit = fitFluid;
      if (window.ResizeObserver && shellContent) { new ResizeObserver(fitFluid).observe(shellContent); }
      if (window.MutationObserver && shellWin) { new MutationObserver(fitFluid).observe(shellWin, { attributes: true, attributeFilter: ['style'] }); }
      if (window.MutationObserver) { new MutationObserver(fitFluid).observe(root, { attributes: true, attributeFilter: ['hidden'] }); if (shellContent) { new MutationObserver(fitFluid).observe(shellContent, { attributes: true, attributeFilter: ['class'] }); } }
      window.addEventListener('resize', fitFluid); document.addEventListener('cs-ready', fitFluid);

      function showTab(v) { S.tab = v; tabs.set(v); TABS.forEach(function (t) { panels[t.value].hidden = t.value !== v; }); body.scrollTop = 0; }

      // ---------- App look: the look, the font set and the accent the whole app wears (W-0578, W-0592, W-0565) ----------
      // Three dials (AMBER's ruling, 11-29 10:24 am: the dial is on Brand only). A pick is worn at once (ClipLook, Web/ui/look.js) and saved at once (POST /api/shell/look): no Save press, no reload.
      // The lists, their colours and the saved names come from /api/shell/looks; a colour is only drawn when it is the server's own #rrggbb or rgba().
      var AL = { data: null, cur: { look: 'controlroom', fonts: 'a', accent: 'own' }, dials: null, seq: 0, own: [] };
      function cssColour(c) { return /^(#[0-9A-Fa-f]{6}|rgba\(\d{1,3}, \d{1,3}, \d{1,3}, [0-9.]+\))$/.test(String(c || '')) ? String(c) : ''; }
      function chip(c, cls) { var s = el('span', cls); var v = cssColour(c); if (v) { s.style.backgroundColor = v; } return s; }
      function alWear() {
        if (window.ClipLook) { window.ClipLook.set(AL.cur); return; }
        var h = document.documentElement; h.setAttribute('data-skin', AL.cur.look); h.setAttribute('data-fonts', AL.cur.fonts); h.setAttribute('data-accent', AL.cur.accent);
      }
      function alOwn() {      // "The look's own" shows the accent and the main button of the look worn now
        var k = ((AL.data && AL.data.Looks) || []).filter(function (x) { return x.Name === AL.cur.look; })[0];
        if (k && AL.own.length) { [[AL.own[0], k.Colours.Accent], [AL.own[1], k.Colours.Main]].forEach(function (p) { var v = cssColour(p[1]); if (v) { p[0].style.backgroundColor = v; } }); }
      }
      function alChoose(key, value) {
        var prev = AL.cur[key]; if (prev === value) { return; }
        AL.cur[key] = value; alWear(); alOwn();
        var body = {}; body[key] = value; var n = ++AL.seq;
        api.postJson('/api/shell/look', body).then(function (a) {
          status.set(a.data.Said || '');
          if (n === AL.seq && a.data.Looks) { AL.data = a.data.Looks; if (window.ClipLook) { window.ClipLook.apply(a.data.Looks); } }
        }, function (e) { AL.cur[key] = prev; AL.dials[key].set(prev); alWear(); alOwn(); status.set(String(e.message || e), 'bad'); });
      }
      function alColumn(label, dial) { var c = el('div', 'br-alcol'); c.appendChild(ui.sectionLabel(label)); c.appendChild(dial.root); return c; }
      function alDraw(d) {
        AL.data = d; AL.cur = { look: d.Worn || d.Saved, fonts: d.FontSet, accent: d.Accent };
        if (AL.dials) { AL.dials.look.set(AL.cur.look); AL.dials.fonts.set(AL.cur.fonts); AL.dials.accent.set(AL.cur.accent); alOwn(); alWear(); return; }
        AL.dials = {};
        AL.dials.look = ui.dial({ label: 'Look', rows: 6, rowH: 56, value: AL.cur.look, onChange: function (v) { alChoose('look', v); },
          items: (d.Looks || []).map(function (k) { return { value: k.Name, text: k.Label, k: k }; }),
          make: function (n, it) { n.appendChild(el('span', 'br-alrow', [el('span', 'br-swpair', [chip(it.k.Colours.Page, 'br-sw'), chip(it.k.Colours.Accent, 'br-sw'), chip(it.k.Colours.Main, 'br-sw')]), el('span', 'text', it.text)])); } });
        AL.dials.fonts = ui.dial({ label: 'Font set', rows: 3, rowH: 76, value: AL.cur.fonts, onChange: function (v) { alChoose('fonts', v); },
          items: (d.FontSets || []).map(function (f) { return { value: f.Name, text: f.Label, f: f, tip: f.Words }; }),
          make: function (n, it) { var a = el('span', 'text', it.text), w = el('span', 'ui-sub', it.f.Words); a.style.fontFamily = '"' + it.f.Face + '", sans-serif'; w.style.fontFamily = '"' + it.f.Mono + '", monospace'; n.appendChild(a); n.appendChild(w); } });
        AL.dials.accent = ui.dial({ label: 'Accent', rows: 7, rowH: 52, value: AL.cur.accent, onChange: function (v) { alChoose('accent', v); },
          items: (d.Accents || []).map(function (x) { return { value: x.Name, text: x.Label, x: x }; }),
          make: function (n, it) { var c1 = chip(it.x.Accent, 'br-sw'), c2 = chip(it.x.Main, 'br-sw'); if (!it.x.Accent) { AL.own = [c1, c2]; } n.appendChild(el('span', 'br-alrow', [el('span', 'br-swpair', [c1, c2]), el('span', 'text', it.text)])); } });
        AL.dials.look.root.id = 'br-dial-look'; AL.dials.fonts.root.id = 'br-dial-fonts'; AL.dials.accent.root.id = 'br-dial-accent';
        var cols = el('div', { id: 'br-applook' }, [alColumn('Look', AL.dials.look), alColumn('Font set', AL.dials.fonts), alColumn('Accent', AL.dials.accent)]);
        panels.applook.appendChild(sub('Changes the whole app at once, and is kept.', 'The look, the font set and the accent are worn by every page as soon as you pick one, and saved. They are not part of your brand: they do not change a cover.'));
        panels.applook.appendChild(cols);
        alOwn(); alWear();
      }
      function alLoad() { return api.fetchJson('/api/shell/looks').then(alDraw, function (e) { status.set(String(e.message || e), 'bad'); }); }
      alLoad();

      // ---------- small makers ----------
      function later(key, fn, ms) { clearTimeout(timers[key]); timers[key] = setTimeout(fn, ms); }
      function sub(text, full) { return full ? ui.shortLabel(text, full, 'br-subline') : el('div', 'br-subline', text); }
      // A labelled row: the label on the left (92 px), the control on the right.
      function row(label, control, tipText, cls) {
        var r = el('div', 'br-row' + (cls ? ' ' + cls : '')); var l = el('span', 'br-rowlabel', label); r.appendChild(l); r.appendChild(control);
        if (tipText) { ui.tip(r, tipText); }
        return r;
      }
      // A template diagram (Clip-Brand.ps1 Get-ThumbXaml, sent by the route as shapes in a 60 x 80 box).
      var SVGNS = 'http://www.w3.org/2000/svg', gradN = 0;
      function paint(node, prop, v) { if (!v) { return; } node.style[prop] = v.indexOf('theme:') === 0 ? 'var(--' + v.slice(6) + ')' : v; }
      function thumb(shapes) {
        var s = document.createElementNS(SVGNS, 'svg'); s.setAttribute('viewBox', '0 0 60 80'); s.setAttribute('aria-hidden', 'true'); s.setAttribute('class', 'br-thumb');
        (shapes || []).forEach(function (sh) {
          var n;
          if (sh.e === 'ellipse') { n = document.createElementNS(SVGNS, 'ellipse'); n.setAttribute('cx', sh.x + sh.w / 2); n.setAttribute('cy', sh.y + sh.h / 2); n.setAttribute('rx', sh.w / 2); n.setAttribute('ry', sh.h / 2); paint(n, 'fill', sh.fill); }
          else if (sh.e === 'low') {      // the ink, see-through at 0.3 of the height, 0.94 at 0.8 (Get-ThumbXaml's $low)
            var id = 'br-low-' + (++gradN), defs = document.createElementNS(SVGNS, 'defs'), g = document.createElementNS(SVGNS, 'linearGradient');
            g.setAttribute('id', id); g.setAttribute('x1', '0'); g.setAttribute('y1', '0.3'); g.setAttribute('x2', '0'); g.setAttribute('y2', '1');
            [['0', '0'], ['0.8', '0.94']].forEach(function (st) { var x = document.createElementNS(SVGNS, 'stop'); x.setAttribute('offset', st[0]); x.style.stopColor = sh.ink; x.style.stopOpacity = st[1]; g.appendChild(x); });
            defs.appendChild(g); s.appendChild(defs);
            n = document.createElementNS(SVGNS, 'rect'); n.setAttribute('width', '60'); n.setAttribute('height', '80'); n.style.fill = 'url(#' + id + ')';
          } else {
            n = document.createElementNS(SVGNS, 'rect'); n.setAttribute('x', sh.x); n.setAttribute('y', sh.y); n.setAttribute('width', sh.w); n.setAttribute('height', sh.h);
            if (sh.rx) { n.setAttribute('rx', sh.rx); n.setAttribute('ry', sh.rx); }
            if (sh.e === 'frame') { n.style.fill = 'none'; paint(n, 'stroke', sh.stroke); n.style.strokeWidth = String(sh.sw || 1); } else { paint(n, 'fill', sh.fill); }
          }
          if (sh.op !== undefined && sh.op !== 1) { n.style.opacity = String(sh.op); }
          s.appendChild(n);
        });
        return s;
      }
      function textInput(id, maxLength, ariaLabel, tipText, onInput, cls) {
        var i = el('input', { cls: 'ui-input' + (cls ? ' ' + cls : ''), id: id, attrs: { 'aria-label': ariaLabel, spellcheck: 'false', autocomplete: 'off' } }); i.type = 'text'; i.maxLength = maxLength;
        if (tipText) { ui.tip(i, tipText); }
        i.addEventListener('input', function () { onInput(i.value); });
        return i;
      }
      function setField(i, v) { if (document.activeElement !== i) { i.value = v === undefined || v === null ? '' : String(v); } }
      function dot(ok) { return el('span', 'br-dot' + (ok ? '' : ' bad')); }
      function checkRow(it) { var r = el('div', 'br-checkrow' + (it.Ok ? '' : ' bad')); r.appendChild(dot(it.Ok)); r.appendChild(el('span', 'words', it.Short)); if (it.Full) { ui.tip(r, it.Full); } return r; }

      // ---------- the tabs' contents, built once from /api/brand ----------
      var built = false, C = { segs: {}, hex: {}, swatch: {} };
      function segRow(g) {
        var d = S.stat.Segs[g];
        var seg = ui.segmented(d.Opts.map(function (o) { return { value: o.Value, text: o.Text }; }), { label: d.Label, fill: true, onChange: function (v) { want('seg', g, v); } });
        seg.root.id = 'br-seg-' + g; C.segs[g] = seg;
        return row(d.Label, seg.root, d.Tip);
      }
      function build() {
        if (built) { return; } built = true;
        var st = S.stat;
        // Kits
        var pk = panels.kits;
        pk.appendChild(sub('Start from a brand that works, then make it yours.'));
        C.kits = ui.pickGrid(st.Kits.map(function (k) { return { value: k.Key, tip: k.Tip, kit: k }; }), { label: 'Kits', cls: 'br-kits', onChange: function (v) { want('kit', v, ''); }, make: function (b, it) {
          b.classList.add('br-kit'); b.setAttribute('aria-label', it.kit.Label + ' kit');
          var t = el('span', 'br-kitthumb'); t.appendChild(thumb(it.kit.Thumb)); b.appendChild(t);
          b.appendChild(el('span', 'br-kitname', it.kit.Label));
          var dots = el('span', 'br-kitdots'); [it.kit.Accent, it.kit.Ink, it.kit.Paper].forEach(function (c) { var d = el('span', 'br-kitdot'); d.style.backgroundColor = c; dots.appendChild(d); }); b.appendChild(dots);
          b.addEventListener('mouseenter', function () { S.hoverKit = it.value; drawKitSays(); });
          b.addEventListener('mouseleave', function () { S.hoverKit = ''; drawKitSays(); });
          b.addEventListener('focus', function () { S.hoverKit = it.value; drawKitSays(); });
          b.addEventListener('blur', function () { S.hoverKit = ''; drawKitSays(); });
        } });
        C.kits.root.id = 'br-kits'; pk.appendChild(C.kits.root);
        C.kitSays = el('div', { id: 'br-kitsays', cls: 'br-subline' }); pk.appendChild(C.kitSays);

        // Identity
        var pi = panels.identity;
        pi.appendChild(sub('Who the page belongs to.', 'Who the page belongs to. The name and handle are shown on the page preview; the mark can sign every cover.'));
        C.name = textInput('br-name', 40, 'Name', 'The name of the page or the show, as you want it read.', function (v) { later('name', function () { want('text', 'name', v); }, 300); });
        pi.appendChild(row('Name', C.name));
        C.handle = textInput('br-handle', 30, 'Handle', 'Your handle without the @.', function (v) { later('handle', function () { want('text', 'handle', v); }, 300); });
        pi.appendChild(row('Handle', C.handle));
        pi.appendChild(ui.rule());
        var markBox = el('div', 'br-mark');
        C.disc = el('span', { id: 'br-disc', attrs: { 'aria-hidden': 'true' } }); markBox.appendChild(C.disc);
        var markWords = el('div', 'br-markwords');
        C.markNote = el('div', { id: 'br-marknote', cls: 'br-subline' }); markWords.appendChild(C.markNote);
        var markBtns = el('div', 'br-markbtns');
        C.logoFile = el('input', { id: 'br-logofile', attrs: { accept: 'image/png,image/jpeg,image/webp,image/bmp', 'aria-hidden': 'true', tabindex: '-1' } }); C.logoFile.type = 'file'; C.logoFile.hidden = true;
        C.logoFile.addEventListener('change', function () { var f = C.logoFile.files && C.logoFile.files[0]; C.logoFile.value = ''; if (f) { chooseLogo(f); } });
        C.logoBtn = ui.button('Choose a logo', { tip: 'Pick a picture from this computer: png, jpg, webp or bmp. A square one works best. It is kept when you save.', onClick: function () { C.logoFile.click(); } }); C.logoBtn.id = 'br-logo';
        C.letters = ui.button('Use letters', { tip: 'Take the logo off and sign with the monogram.', onClick: function () { want('logo-clear', '', ''); } }); C.letters.id = 'br-letters';
        markBtns.appendChild(C.logoBtn); markBtns.appendChild(C.letters); markBtns.appendChild(C.logoFile); markWords.appendChild(markBtns);
        markBox.appendChild(markWords);
        pi.appendChild(row('Mark', markBox, '', 'br-markrow'));
        C.markOn = ui.toggle({ text: 'Put the mark on every cover', tip: 'Puts your logo or monogram in the same corner of every cover.', onChange: function (on) { want('switch', 'markOn', on ? 'yes' : 'no'); } });
        C.markOn.button.id = 'br-markon'; pi.appendChild(C.markOn.root);
        C.sign = ui.toggle({ text: 'No series? Label covers with your handle', tip: 'When a cover has no series name, its small label shows your handle instead.', onChange: function (on) { want('switch', 'sign', on ? 'yes' : 'no'); } });
        C.sign.button.id = 'br-sign'; pi.appendChild(C.sign.root);

        // Colour
        var pc = panels.colour;
        pc.appendChild(sub('Three colours, and no more.', 'Three colours, and no more. A page looks like one brand when the same three turn up on every cover.'));
        st.Roles.forEach(function (role) {
          var k = role.Key;
          var sw = ui.swatchRow(st.Swatches[k], { label: role.Label, cls: 'br-swatches', onChange: function (v) { want('colour', k, v); } });
          sw.root.id = 'br-sw-' + k; C.swatch[k] = sw;
          var hex = textInput('br-hex-' + k, 7, role.Label + ' colour code', 'Any colour as a code, for example #FFD400.', function (v) {
            var t = v.trim(); if (/^[0-9A-Fa-f]{6}$/.test(t)) { t = '#' + t; }
            if (/^#[0-9A-Fa-f]{6}$/.test(t) && t.toUpperCase() !== String(S.brand[k]).toUpperCase()) { later('hex' + k, function () { want('colour', k, t); }, 250); }
          }, 'br-hex');
          C.hex[k] = hex;
          var line = el('div', 'br-colourline'); line.appendChild(sw.root); line.appendChild(hex);
          pc.appendChild(row(role.Label, line, role.Tip, 'br-colourrow'));
        });
        pc.appendChild(ui.rule());
        C.palette = el('div', { id: 'br-palette' }); pc.appendChild(C.palette);

        // Type
        var pt = panels.type;
        var onPc = st.Pairs.filter(function (p) { return p.OnPc; });
        C.pairs = ui.pickGrid(onPc.map(function (p) { return { value: p.Key, tip: p.Tip, ariaLabel: p.Label + ' type', pair: p }; }), { label: 'Type pairs', cls: 'br-pairs', onChange: function (v) { want('pair', v, ''); }, make: function (b, it) {
          var p = it.pair; b.classList.add('br-pair'); b.setAttribute('aria-label', p.Label + ' type');
          var l = el('span', 'br-pairsample');
          var h = el('span', 'br-pairhead', 'The headline'); h.style.fontFamily = p.Stack; h.style.fontWeight = String(p.Weight); if (p.Stretch) { h.style.fontStretch = p.Stretch; } if (p.Caps) { h.style.textTransform = 'uppercase'; }
          var s = el('span', 'br-pairsub', 'Series label'); s.style.cssText = p.SubCss; s.style.fontFamily = "'" + p.Sub + "','Segoe UI',sans-serif";
          l.appendChild(h); l.appendChild(s); b.appendChild(l);
          var r = el('span', 'br-pairname'); r.appendChild(el('span', 'name', p.Label)); r.appendChild(el('span', 'br-subline', p.Head + ' + ' + p.Sub)); b.appendChild(r);
        } });
        C.pairs.root.id = 'br-pairs'; pt.appendChild(C.pairs.root);
        if (st.PairNote) { var pn = sub(st.PairNote.Short, st.PairNote.Full); pn.id = 'br-pairnote'; pt.appendChild(pn); }
        pt.appendChild(segRow('size')); pt.appendChild(segRow('caps'));

        // Cover
        var pv2 = panels.cover;
        C.tpls = ui.pickGrid(st.Templates.map(function (t) { return { value: t.Key, tip: t.Says, tpl: t }; }), { label: 'Cover templates', cls: 'br-tpls', onChange: function (v) { want('template', v, ''); }, make: function (b, it) {
          b.classList.add('br-tpl'); b.setAttribute('aria-label', it.tpl.Label + ' cover');
          var t = el('span', 'br-tplthumb'); b.appendChild(t); b.appendChild(el('span', 'br-tplname', it.tpl.Label));
        } });
        C.tpls.root.id = 'br-tpls'; pv2.appendChild(C.tpls.root);
        C.tplOpts = el('div', { id: 'br-tplopts' });
        var seriesLine = el('div', 'br-seriesline');
        C.seriesOn = ui.toggle({ ariaLabel: 'Series on every cover', onChange: function (on) { want('switch', 'seriesOn', on ? 'yes' : 'no'); if (on) { setTimeout(function () { C.series.focus(); }, 0); } } });
        C.seriesOn.button.id = 'br-serieson';
        C.series = textInput('br-series', 24, 'Series name', '', function (v) { later('series', function () { want('text', 'series', v); }, 300); });
        seriesLine.appendChild(C.seriesOn.root); seriesLine.appendChild(C.series);
        C.tplOpts.appendChild(row('Series', seriesLine, 'A series name on every cover makes a run of clips read as a set. One headline can go in another series by starting it with [Name].'));
        var numLine = el('div', 'br-numline');
        var nd = S.stat.Segs.numbering;
        C.segs.numbering = ui.segmented(nd.Opts.map(function (o) { return { value: o.Value, text: o.Text }; }), { label: 'Number', fill: true, onChange: function (v) { want('seg', 'numbering', v); } });
        C.segs.numbering.root.id = 'br-seg-numbering';
        numLine.appendChild(C.segs.numbering.root); numLine.appendChild(el('span', 'br-nextlabel', 'next'));
        C.next = textInput('br-next', 4, 'Next number', '', function (v) { var t = v.trim(); if (/^[0-9]{1,4}$/.test(t) && Number(t) >= 1) { later('next', function () { want('next', '', t); }, 300); } }, 'br-nextbox');
        C.next.inputMode = 'numeric'; numLine.appendChild(C.next);
        C.tplOpts.appendChild(row('Number', numLine, nd.Tip));
        C.tplOpts.appendChild(segRow('treat'));
        pv2.appendChild(C.tplOpts);
        C.classicOpts = el('div', { id: 'br-classicopts' });
        ['shape', 'position', 'tilt'].forEach(function (g) { C.classicOpts.appendChild(segRow(g)); });
        pv2.appendChild(C.classicOpts);
        pv2.appendChild(segRow('round'));

        // More
        var pm = panels.more;
        pm.appendChild(sub('The rest of how a clip looks.'));
        ['captionSize', 'firstFrame', 'emoji', 'camPlace', 'camSize'].forEach(function (g) { pm.appendChild(segRow(g)); });
      }

      // ---------- the page preview (Hook-Cover.ps1 New-BrandPreview's layout, in the page; the covers are the engine's) ----------
      // A cover as the engine laid it out: its nodes (Routes/brand.ps1 ConvertTo-BrNodes) built with createElement, its rules applied inside its own scope.
      var TAGS = { div: 1, span: 1, b: 1 };
      function cover(c) {
        var made = [], top = null;
        c.Nodes.forEach(function (n) {
          var node;
          if (n.x !== undefined) { node = document.createTextNode(n.x); }
          else {
            if (!TAGS[n.t]) { return; }
            node = document.createElement(n.t);
            if (n.c) { node.className = n.c; }
            if (n.s) { node.style.cssText = n.s; }
            if (n.mh) { node.dataset.maxh = n.mh; } if (n.mn) { node.dataset.min = n.mn; }
          }
          made.push(node);
          if (n.p < 0) { if (!top) { top = node; } } else if (made[n.p]) { made[n.p].appendChild(node); }
        });
        if (!top) { return el('div'); }
        var scope = top.classList.contains(c.Scope) ? top : top.querySelector('.' + c.Scope);
        (c.Rules || []).forEach(function (r) { if (scope) { Array.prototype.forEach.call(scope.querySelectorAll(r.Sel), function (e) { e.style.cssText += ';' + r.Css; }); } });
        top.classList.add('br-cover');
        return top;
      }
      // COPIED FROM Cover-Design.ps1:331 ($script:CoverFitScript): makes the letters smaller until the headline is inside its box and no word is wider than a line.
      function fit(scope) {
        Array.prototype.forEach.call(scope.querySelectorAll('.hd'), function (e) {
          var m = +e.dataset.maxh, n = +e.dataset.min, f = parseFloat(e.style.fontSize);
          while ((e.offsetHeight > m || e.scrollWidth > e.clientWidth + 1) && f > n) { f = Math.max(n, f * 0.95); e.style.fontSize = f + 'px'; }
          if (e.scrollWidth > e.clientWidth + 1) { e.style.overflowWrap = 'anywhere'; }
        });
      }
      function bare(frame, w, h) { var d = el('div', 'br-bare'); d.style.width = w + 'px'; d.style.height = h + 'px'; if (frame) { d.style.backgroundImage = 'url("' + frame + '")'; } return d; }
      function drawPreview(p) {
        ui.clear(pv);
        // who the page belongs to
        var who = el('div', { id: 'br-who' });
        var av = el('span', { id: 'br-avatar' });
        if (p.Who.Logo) { var im = el('img', { attrs: { alt: '' } }); im.src = p.Who.Logo; av.appendChild(im); }
        else if (p.Who.Mono) { av.textContent = p.Who.Mono; av.style.backgroundColor = p.Who.Bg; av.style.color = p.Who.Fg; av.style.fontFamily = p.Who.Stack; av.style.fontWeight = String(p.Who.Weight); av.style.fontSize = p.Who.MonoPx + 'px'; }
        else { av.classList.add('none'); }
        who.appendChild(av);
        var ww = el('div', 'br-whowords'); ww.appendChild(el('div', { id: 'br-name-shown', text: p.Who.Name })); ww.appendChild(el('div', { id: 'br-handle-shown', cls: p.Who.HasHandle ? '' : 'none', text: p.Who.Handle })); who.appendChild(ww);
        pv.appendChild(who);
        // the grid: his covers, cropped as a profile crops them; no view counts (none is on record)
        var grid = el('div', { id: 'br-grid' });
        ui.tip(grid, p.Mine ? 'Your own clips, newest first, each with the cover it gets. The words are the headline, or the song when there is no headline yet.' : 'You have no clips yet: sample headlines on plain tiles.');
        for (var i = 0; i < 9; i++) {
          var slot = el('div', 'br-tile');
          var t = p.Tiles[i];
          if (t) { slot.appendChild(t.Cover ? cover(t.Cover) : bare(t.Frame, 132, 176)); slot.dataset.title = t.Title; if (!t.HasTitle && t.Song) { ui.tip(slot, 'No headline yet: the song, ' + t.Song + ', stands in.'); } }
          else { slot.classList.add('empty'); }
          grid.appendChild(slot);
        }
        pv.appendChild(grid);
        if (!p.Count) { pv.appendChild(el('div', { id: 'br-none', text: 'No clips yet.' })); }
        var lab = el('div', { id: 'br-lab' }); lab.appendChild(el('div', 'b', 'In the feed')); lab.appendChild(el('div', 's', 'The first second of your newest clip')); pv.appendChild(lab);
        var phone = el('div', { id: 'br-phone' });
        if (p.Phone) { phone.appendChild(p.Phone.Cover ? cover(p.Phone.Cover) : bare(p.Phone.Frame, 222, 395)); }
        // the feed's own buttons and caption, ghosted (COPIED FROM Hook-Cover.ps1:282)
        var ghost = el('div', 'br-ghost');
        [214, 246, 278, 310].forEach(function (y) { var g = el('i'); g.style.top = y + 'px'; ghost.appendChild(g); });
        [[112, 44], [142, 30], [84, 16]].forEach(function (u) { var g = el('u'); g.style.width = u[0] + 'px'; g.style.bottom = u[1] + 'px'; ghost.appendChild(g); });
        phone.appendChild(ghost); pv.appendChild(phone);
        // the brand on one small sheet: the three colours, the type pair, the names
        var sh = p.Sheet, sheet = el('div', { id: 'br-sheet' });
        var sw = el('div', 'sw'); [sh.Accent, sh.Ink, sh.Paper].forEach(function (c) { var q = el('p'); q.style.backgroundColor = c; sw.appendChild(q); }); sheet.appendChild(sw);
        var ty = el('div', 'ty'); var hs = el('span', '', 'Headline'); hs.style.fontFamily = sh.Stack; hs.style.fontWeight = String(sh.Weight); if (sh.Stretch) { hs.style.fontStretch = sh.Stretch; } if (sh.Caps) { hs.style.textTransform = 'uppercase'; } hs.style.letterSpacing = sh.Track;
        var ls = el('small', '', 'Label'); ls.style.cssText = sh.SubCss; ls.style.fontFamily = "'" + sh.Sub + "','Segoe UI',sans-serif"; ls.style.textTransform = 'none';      // sentence case in this sample: no forced capitals (W-0617)
        ty.appendChild(hs); ty.appendChild(ls); sheet.appendChild(ty);
        sheet.appendChild(el('div', { cls: 'nm', id: 'br-says', text: sh.Says }));
        pv.appendChild(sheet);
        var run = function () { fit(pv); };
        run(); if (document.fonts && document.fonts.ready) { document.fonts.ready.then(run); }
      }

      // ---------- the rest of the look ----------
      function drawKitSays() {
        if (!C.kitSays || !S.look) { return; }
        var k = S.hoverKit && S.stat.Kits.filter(function (x) { return x.Key === S.hoverKit; })[0];
        var short = k ? k.Says : S.look.KitSays.Short, full = k ? k.SaysFull : S.look.KitSays.Full;
        C.kitSays.textContent = short; C.kitSays.title = full || ''; if (full) { C.kitSays.setAttribute('aria-description', full); }
      }
      function draw(look) {
        S.look = look; S.brand = look.Brand; build();
        var b = look.Brand;
        drawPreview(look.Preview);
        C.kits.set(b.kit); drawKitSays();
        setField(C.name, b.name); setField(C.handle, b.handle);
        var m = look.Mark; ui.clear(C.disc); C.disc.className = ''; C.disc.style.cssText = '';
        if (m.Logo) { var im = el('img', { attrs: { alt: '' } }); im.src = m.Logo; C.disc.appendChild(im); }
        else if (m.Mono) { C.disc.textContent = m.Mono; C.disc.style.backgroundColor = m.Bg; C.disc.style.color = m.Fg; C.disc.style.fontFamily = m.Stack; C.disc.style.fontWeight = String(m.Weight); }
        else { C.disc.className = 'none'; }
        C.markNote.textContent = m.Note; ui.tip(C.markNote, m.NoteFull);
        C.letters.hidden = !m.HasLogoFile;
        C.markOn.set(!!b.markOn); C.sign.set(!!b.sign);
        S.stat.Roles.forEach(function (r) { C.swatch[r.Key].set(String(b[r.Key]).toUpperCase()); setField(C.hex[r.Key], b[r.Key]); });
        ui.clear(C.palette); look.Palette.forEach(function (it) { C.palette.appendChild(checkRow(it)); });
        C.pairs.set(b.pair);
        C.tpls.set(b.template);
        C.tpls.buttons.forEach(function (btn) { var t = btn.querySelector('.br-tplthumb'); ui.clear(t); t.appendChild(thumb(look.Thumbs[btn.dataset.value])); });
        Object.keys(C.segs).forEach(function (g) { C.segs[g].set(look.Form[g]); });
        C.seriesOn.set(!!b.seriesOn); setField(C.series, b.series); C.series.disabled = !b.seriesOn;
        setField(C.next, b.nextNumber); C.next.disabled = b.numbering !== 'auto';
        C.tplOpts.hidden = look.Classic; C.classicOpts.hidden = !look.Classic;
        ui.clear(checkList); look.Checks.Items.forEach(function (it) { checkList.appendChild(checkRow(it)); });
        checkCount.textContent = look.Checks.Count;
        if (look.Checks.Fix) { checkFold.open(true); }      // shut while everything passes, open by itself when something needs fixing (as today)
      }
      function setDirty(d) { S.dirty = d; if (d) { status.set(NOT_SAVED); ui.tip(status.root, ''); status.root.removeAttribute('title'); } }

      // ---------- talking to the engine: one change at a time, each made on the brand the last answer gave ----------
      function want(op, key, value) {
        if (op === '' || op === 'text' || op === 'colour' || op === 'next') { S.pending = S.pending.filter(function (p) { return !(p.op === op && p.key === key); }); }
        S.pending.push({ op: op, key: key, value: value, gen: S.gen });
        pump();
      }
      function pump() {
        if (S.busy || !S.pending.length || !S.brand) { return; }
        var it = S.pending.shift(); if (it.gen !== S.gen) { pump(); return; }
        S.busy = true;
        var url = '/api/brand/look?brand=' + encodeURIComponent(JSON.stringify(S.brand)) + '&op=' + encodeURIComponent(it.op) + '&key=' + encodeURIComponent(it.key) +
          '&value=' + encodeURIComponent(it.value) + '&sample=' + encodeURIComponent(sample.get());
        api.fetchJson(url).then(function (look) {
          S.busy = false;
          if (it.gen === S.gen) { draw(look); if (it.op) { setDirty(true); } }
          pump();
        }, function (e) { S.busy = false; status.set(String(e.message || e), 'bad'); if (it.gen === S.gen) { draw(S.look); } pump(); });
      }
      function reload(said) {
        S.gen++; S.pending = []; Object.keys(timers).forEach(function (k) { clearTimeout(timers[k]); });
        return api.fetchJson('/api/brand?sample=' + encodeURIComponent(sample.get())).then(function (d) {
          if (!S.stat) { S.stat = d; }
          S.dirty = false; status.set(said || '');
          draw(d.Look);
          if (sample.get()) { want('', '', ''); }
          if (!S.tab) { showTab(d.FirstTab); }
        }, function (e) { status.set(String(e.message || e), 'bad'); });
      }
      // A picture chosen for the mark: stored by the server (nothing is written to brand.json), then put into the brand being edited like any other change; Save writes it.
      function chooseLogo(file) {
        status.set('Sending the logo...');
        api.upload('/api/brand/logo', file).then(function (r) {
          if (!r || !r.data || !r.data.Full) { status.set('The logo did not arrive.', 'bad'); return; }
          status.set(''); want('logo-set', '', r.data.Full);
        }, function (e) { status.set(String(e.message || e), 'bad'); });
      }
      function saveBrand(quiet) {
        if (!S.brand) { return Promise.resolve(null); }
        var sent = S.brand, gen = S.gen;
        save.disabled = true;
        return api.postJson('/api/brand/save', { brand: sent }).then(function (r) {
          save.disabled = false;
          if (gen === S.gen && S.brand === sent) { S.brand = r.data.Brand; S.dirty = false; }
          if (!quiet) { status.set(SAVED_SHORT, ''); ui.tip(status.root, SAVED_FULL); }
          return r;
        }, function (e) { save.disabled = false; status.set(String(e.message || e), 'bad'); return null; });
      }

      this._enter = function () { alLoad(); setTimeout(fitFluid, 0); if (S.dirty) { return null; } return reload(''); };
      this._leave = function () { Object.keys(timers).forEach(function (k) { clearTimeout(timers[k]); }); if (S.dirty) { saveBrand(true); } };      // leaving keeps the brand you designed (Clip-Brand.ps1:437)
      this._state = S;
      self._ready = true;
    },
    enter: function () { return this._enter(); },
    leave: function () { if (this._leave) { this._leave(); } },
    menuStop: function () { return null; }
  });
})();
