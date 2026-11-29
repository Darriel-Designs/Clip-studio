// The My socials page (Clip-Socials.ps1), as a page module. Every word and value of data comes from /api/socials (Routes\socials.ps1: Common.ps1's Get-Socials, Get-SocialTag,
// Get-SocialParts); "How it will read" is asked of the engine again as he types (/api/socials/tag), as today's page redraws it on every key. Save is the one gold button.
// As today: leaving the page with something unsaved saves it (Leave-Page); so does closing the window (Close-Page).
// The look follows the audit: no panels round the two groups (ruling 2), sentence case, no icon on Save (13), 44 px choices (10), the empty tag line in the page's own face at
// the top left (18). Text is only ever set with textContent; elements only with createElement.
(function () {
  'use strict';
  var SVGNS = 'http://www.w3.org/2000/svg';
  // Today's words for each choice (Clip-Socials.ps1:62-85); the values are the engine's.
  var SHOW_WORDS = { end: 'At the end', whole: 'Whole clip', off: 'Off' };
  var POS_WORDS = { bottom: 'Bottom', top: 'Top' };

  ClipStudio.registerPage('socials', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el, self = this;
      root.setAttribute('data-fluid', '');      // fills the column the shell gives it; keeps clear of the open menu with --menu-over (page.css)
      if (!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches)) { root.style.transition = 'padding-left var(--menu-fold) var(--ease)'; }      // it moves with the menu's fold, but never under reduced motion
      var st = { loaded: false, dirty: false, loading: false, platforms: [], seq: 0, timer: 0, saving: null };
      var fields = {};

      // ---------- left: your handles ----------
      var left = el('div', { cls: 'so-col so-left' });
      left.appendChild(ui.sectionLabel('Your handles'));
      var handleBox = el('div', { cls: 'so-handles' }); left.appendChild(handleBox);
      left.appendChild(ui.rule());
      var otherLabel = el('label', { cls: 'so-label', text: 'Anything else (a Discord link, a schedule, a tagline)', attrs: { 'for': 'so-other' } });
      left.appendChild(otherLabel);
      var other = ui.textField({ ariaLabel: 'Anything else (a Discord link, a schedule, a tagline)', onInput: changed }); other.input.id = 'so-other'; left.appendChild(other.root);
      var typeSub = el('div', { cls: 'ui-sub so-typesub' });
      typeSub.appendChild(ui.shortLabel('Type them as you want them shown', 'Type them the way you want them shown. Only the ones you fill in appear on clips.'));
      left.appendChild(typeSub);
      root.appendChild(left);
      root.appendChild(el('div', { cls: 'so-vrule', attrs: { 'aria-hidden': 'true' } }));

      // ---------- right: the tag on your clips ----------
      var right = el('div', { cls: 'so-col so-right' });
      right.appendChild(ui.sectionLabel('Tag on your clips'));
      right.appendChild(el('div', { cls: 'so-text', id: 'so-show-label', text: 'When to show it' }));
      var show = ui.segmented([{ value: 'end', text: SHOW_WORDS.end }, { value: 'whole', text: SHOW_WORDS.whole }, { value: 'off', text: SHOW_WORDS.off }], { fill: true, label: 'When to show it', value: 'end', onChange: changed });
      show.root.id = 'so-show'; right.appendChild(show.root);
      var secRow = el('div', { cls: 'so-secrow', id: 'so-secrow' });
      secRow.appendChild(el('div', { cls: 'so-text', text: 'Seconds at the end' }));
      var secs = ui.segmented([3, 4, 6, 8].map(function (n) { return { value: String(n), text: String(n) }; }), { label: 'Seconds at the end', value: '4', onChange: changed });
      secs.root.id = 'so-secs'; secRow.appendChild(secs.root); right.appendChild(secRow);
      right.appendChild(ui.rule());
      right.appendChild(el('div', { cls: 'so-text', text: 'Where on the screen' }));
      var pos = ui.segmented([{ value: 'bottom', text: POS_WORDS.bottom }, { value: 'top', text: POS_WORDS.top }], { fill: true, label: 'Where on the screen', value: 'bottom', onChange: changed });
      pos.root.id = 'so-pos'; right.appendChild(pos.root);
      right.appendChild(ui.rule());
      right.appendChild(el('label', { cls: 'so-text', text: 'Words in front (for example Follow, or More on)', attrs: { 'for': 'so-lead' } }));
      var lead = ui.textField({ ariaLabel: 'Words in front (for example Follow, or More on)', onInput: changed }); lead.input.id = 'so-lead'; right.appendChild(lead.root);

      right.appendChild(ui.sectionLabel('How it will read', { tag: 'h3' }));
      var stage = el('div', { cls: 'so-stage', id: 'so-stage', attrs: { 'aria-live': 'polite' } }); right.appendChild(stage);
      var save = ui.mainButton('Save', { tip: 'Save your handles and the tag (socials.json).', onClick: function () { doSave(); } }); save.id = 'so-save'; right.appendChild(save);
      var status = ui.statusLine(); status.root.id = 'so-status'; right.appendChild(status.root);
      root.appendChild(right);

      // ---------- drawing ----------
      function buildHandles(d) {
        ui.clear(handleBox); fields = {};
        d.Platforms.forEach(function (p) {
          var f = ui.textField({ label: p, onInput: changed });
          f.input.maxLength = d.Limits.handle; f.input.id = 'so-h-' + p.toLowerCase();
          ui.tip(f.input, 'For example ' + (d.Hints[p] || '') + '. Leave empty to leave it out.');
          f.root.classList.add('so-handle'); handleBox.appendChild(f.root); fields[p] = f;
        });
        other.input.maxLength = d.Limits.other; lead.input.maxLength = d.Limits.lead;
      }
      function fill(form) {
        st.platforms.forEach(function (p) { fields[p].set(form.handles[p] || ''); });
        other.set(form.other); lead.set(form.lead);
        show.set(form.show); secs.set(String(form.seconds)); pos.set(form.position);
      }
      function collect() {
        var h = {}; st.platforms.forEach(function (p) { h[p] = fields[p].get(); });
        return { show: String(show.get()), seconds: Number(secs.get()), position: String(pos.get()), lead: lead.get(), other: other.get(), handles: h };
      }
      function word(text, cls) { return el('span', { cls: 'so-word' + (cls ? ' ' + cls : ''), text: text }); }
      // the logo as today's page draws it: the engine's drawing commands (m move, l line, b curve) as a path, the same shape that goes on the video
      function logo(cmds, platform) {
        var s = document.createElementNS(SVGNS, 'svg'); s.setAttribute('viewBox', '0 0 100 100'); s.setAttribute('class', 'so-logo'); s.setAttribute('aria-hidden', 'true'); s.setAttribute('focusable', 'false');
        var p = document.createElementNS(SVGNS, 'path'); p.setAttribute('d', String(cmds || '').replace(/m/g, 'M').replace(/l/g, 'L').replace(/b/g, 'C')); p.setAttribute('fill', 'currentColor'); p.setAttribute('fill-rule', 'nonzero');
        s.appendChild(p); s.setAttribute('data-platform', platform); return s;
      }
      function drawPreview(pv, form) {
        ui.clear(stage);
        if (!pv.Tag) { var emp = ui.emptyLine('Fill in at least one handle to see the tag.'); emp.classList.add('so-empty'); stage.appendChild(emp); }
        else {
          var line = el('div', { cls: 'so-tagline' });
          if (pv.Lead) { line.appendChild(word(pv.Lead)); }
          pv.Parts.forEach(function (x) { var g = el('span', { cls: 'so-part' }); g.appendChild(logo(x.Logo, x.Platform)); g.appendChild(word(x.Handle)); ui.tip(g, x.Platform + ' ' + x.Handle); line.appendChild(g); });
          if (pv.Other) { line.appendChild(word(pv.Other, 'so-other')); }
          stage.appendChild(line);
        }
        stage.classList.toggle('dim', !!pv.Dim);
        secRow.classList.toggle('off', !pv.SecondsOn);
        secs.buttons.forEach(function (b) { b.disabled = !pv.SecondsOn; });
        stage.title = pv.Shown ? ('On the clip: ' + pv.Shown) : (pv.Tag ? 'The tag is off: clips are made without it.' : '');
      }
      // ---------- behaviour ----------
      function tagQuery(v) {
        var q = ['show=' + encodeURIComponent(v.show), 'position=' + encodeURIComponent(v.position), 'lead=' + encodeURIComponent(v.lead), 'other=' + encodeURIComponent(v.other)];
        st.platforms.forEach(function (p) { q.push(encodeURIComponent(p) + '=' + encodeURIComponent(v.handles[p])); });
        return '/api/socials/tag?' + q.join('&');
      }
      function askPreview() {
        var seq = ++st.seq, v = collect();
        // the seconds row follows the choice at once; the words wait for the engine
        secRow.classList.toggle('off', v.show !== 'end'); secs.buttons.forEach(function (b) { b.disabled = v.show !== 'end'; });
        return api.fetchJson(tagQuery(v)).then(function (pv) { if (seq === st.seq) { drawPreview(pv); } }, function (e) { if (seq === st.seq) { status.set(String(e.message || e), 'bad'); } });
      }
      function changed() {
        if (st.loading) { return; }
        st.dirty = true; status.set('Not saved yet.'); status.root.removeAttribute('title');
        clearTimeout(st.timer); st.timer = setTimeout(askPreview, 120);
      }
      function doSave() {
        if (!st.loaded) { return Promise.resolve(null); }
        var body = collect(); save.disabled = true;
        st.saving = api.postJson('/api/socials/save', body).then(function (a) {
          save.disabled = false; st.saving = null;
          var d = a.data || {}; st.dirty = false; status.set(d.Said || 'Saved.', 'good'); ui.tip(status.root, d.SaidFull);
          if (d.Preview) { st.seq++; drawPreview(d.Preview); }
          return a;
        }, function (e) { save.disabled = false; st.saving = null; status.set('Not saved: ' + String(e.message || e), 'bad'); status.root.removeAttribute('title'); return null; });
        return st.saving;
      }
      function load() {
        return Promise.resolve(st.saving).then(function () { return api.fetchJson('/api/socials'); }).then(function (d) {
          if (!st.loaded) { st.platforms = d.Platforms.slice(); buildHandles(d); }
          st.loading = true; fill(d.Form); st.loading = false;
          st.loaded = true; st.dirty = false; st.seq++; drawPreview(d.Preview);
          status.set(''); status.root.removeAttribute('title');
          return d;
        }, function (e) { status.set('Your socials could not be read: ' + String(e.message || e), 'bad'); });
      }
      // Closing the window with something unsaved saves it, as today's Close-Page does: the shell calls close() on pagehide and api.sendOnClose posts with keepalive (the guards, the cookie and
      // this load's anti-forgery token, are the shell's).
      self._load = load; self._save = doSave; self._state = st; self._collect = collect; self._send = api.sendOnClose;
      window.ClipSocialsPage = { state: st, collect: collect, save: doSave, load: load };      // what the headless probe reads
    },
    // Every visit shows what is saved, with an empty status line (today's Enter-Page: Show-Form).
    enter: function () { return this._load(); },
    // The window is closing (the shell's pagehide): what is unsaved is sent now.
    close: function () { var s = this._state; if (s && s.dirty && s.loaded && this._send) { this._send('/api/socials/save', this._collect()); } },
    // Leaving with something unsaved saves it (today's Leave-Page: "leaving the tab keeps what you typed").
    leave: function () { if (this._state && this._state.dirty) { this._save(); } },
    menuStop: function () { return null; }
  });
})();
