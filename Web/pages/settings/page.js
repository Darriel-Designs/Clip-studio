// The Settings page (Clip-Settings.glass.ps1), with Who does what (Clip-Seats.ps1) and Your AI (Clip-Ai.ps1), which open as windows of their own today, as views of it.
// The audit's ruling 11: today's one screen of 15 groups is split into views behind one tab strip, nothing more than one click deeper than today:
//   Clips          Shape, Layouts to make, Whole picture (with 'How much to show' under it); behind the More fold: the three Reactions choices, Facecam area, and Editing
//                  (the CapCut kit and House finish in Resolve, one small label over both)
//   Words          Captions, Hook headline (2)
//   Finding        Finding clips by itself, Where a run waits for you (2; "Who does what", today a button here, is the tab beside it)
//   Look           Look, Type and Accent (three lists: each pick is worn at once and saved at once, Web/ui/look.js) and Don't ask me when opening. Nothing else (AMBER 12:53 pm):
//                  Editing (the CapCut kit, House finish in Resolve) is on Clips, in the More fold; Quit Clip Studio is at the left end of the bottom bar on every tab.
//                  The Preview is not shown on this view: it has nothing to say about a look.
//   Who does what  today's Clip-Seats.ps1 window
//   Your AI        today's Clip-Ai.ps1 window
// The Preview stays on the right of the first four views. SAVE is the one gold action: it saves every part changed on the page (settings, the seats, your AI).
// Every word and number of data comes from /api/settings, /api/settings/seats and /api/settings/ai. Text is set with textContent only.
(function () {
  'use strict';
  var VIEWS = [
    { value: 'clips', text: 'Clips', tip: 'Shape, layouts, whole picture, reactions, the facecam area and editing.' },
    { value: 'words', text: 'Words', tip: 'Captions and the hook headline.' },
    { value: 'finding', text: 'Finding', tip: 'Finding clips by itself, and where a run waits for you.' },
    { value: 'look', text: 'Look', tip: 'The look, the type and the accent.' },
    { value: 'seats', text: 'Who does what', tip: 'Who works on each step of a clip (the AI, the plain rules, or you), what stays on this PC, what waits for you, each one\'s plan and its own rules, and the limits of a run.' },
    { value: 'ai', text: 'Your AI', tip: 'Which AI does the work, an optional second AI, and the Claude logins.' }
  ];
  var FORM_VIEWS = { clips: 1, words: 1, finding: 1, look: 1 };
  // The format's ONE shown name (AMBER 8:31 pm, 11-29: 'Opening cut' everywhere). Written once, here, because the server sends Settings no layout names (Found clips gets its own
  // from Review-Model.ps1's Layouts); every place below that shows the name reads this. What the code keeps and posts is still the key: layoutHook, and 'hook' for the preview.
  var HOOK_NAME = 'Opening cut';

  // A shown line is 12 words or fewer; the whole sentence goes in its tooltip (the audit, ruling 17).
  function shortText(t, n) {
    t = String(t === undefined || t === null ? '' : t); n = n || 12;
    var w = t.split(/\s+/).filter(function (x) { return x; });
    if (w.length <= n + 2) { return { text: t, tip: '' }; }
    return { text: w.slice(0, n).join(' ') + '...', tip: t };
  }
  // atMost(t, 12): the text itself when it is n words or fewer, else its first n words and three dots (for a sentence the server wrote, where shortText's two spare words are too many)
  function atMost(t, n) { t = String(t === undefined || t === null ? '' : t); var w = t.split(/\s+/).filter(function (x) { return x; }); return w.length <= n ? t : w.slice(0, n).join(' ') + '...'; }
  function wordCount(t) { return String(t || '').split(/\s+/).filter(function (x) { return x; }).length; }      // Seats.ps1 Get-CrewWordCount, on the text being typed

  ClipStudio.registerPage('settings', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el, self = this;
      root.setAttribute('data-fluid', 'beside');      // this page fills whatever column it is given and starts right of the open menu (the shell's rule for a page beside the menu, app.css)
      var S = { data: null, st: null, seats: null, sp: null, ai: null, ap: null, view: 'clips', dirty: { settings: false, seats: false, ai: false }, marked: {}, wantSeat: null, help: false, said: {}, loginSaid: {} };
      self.S = S;
      window.ClipSettingsPage = { state: S };      // read by the tests' headless probe only

      function sline(tag, cls, t, full) { var s = shortText(t); var e = el(tag, cls, s.text); var tipText = full || s.tip; if (tipText && tipText !== s.text) { ui.tip(e, tipText); } return e; }
      function group(label, children, opt) { var g = el('div', 'sx-group' + (opt && opt.cls ? ' ' + opt.cls : '')); if (opt && opt.id) { g.id = opt.id; } if (label) { g.appendChild(ui.sectionLabel(label, { tip: opt && opt.tip })); } children.forEach(function (c) { if (c) { g.appendChild(c.root || c); } }); return g; }
      function help(shortWords, full) { var h = el('p', 'sx-help'); h.textContent = shortWords; if (full && full !== shortWords) { ui.tip(h, full); } return h; }
      function mySwitch(label, on, onChange, tipText) {
        var b = el('button', { cls: 'ui-switch', attrs: { role: 'switch', 'aria-checked': on ? 'true' : 'false', 'aria-label': label } }); b.type = 'button';
        if (tipText) { ui.tip(b, tipText); }
        b.addEventListener('click', function () { if (b.disabled) { return; } var v = b.getAttribute('aria-checked') !== 'true'; b.setAttribute('aria-checked', v ? 'true' : 'false'); if (onChange) { onChange(v); } });
        b.get = function () { return b.getAttribute('aria-checked') === 'true'; }; b.set = function (v) { b.setAttribute('aria-checked', v ? 'true' : 'false'); };
        return b;
      }
      var status = ui.statusLine(); status.root.id = 'sx-status';
      function say(t, kind) { S.said[S.view] = { t: t, kind: kind || '' }; status.set(t, kind); }

      // ---------- the frame: the tab strip, the views, the Preview on the right, the foot with SAVE ----------
      var tabs = ui.tabs(VIEWS, { value: 'clips', label: 'Settings views', onChange: function (v) { showView(v); } }); tabs.root.id = 'sx-tabs';
      var top = el('div', 'sx-top', [tabs.root]); root.appendChild(top);
      var main = el('div', 'sx-main'); root.appendChild(main);
      var viewsBox = el('div', 'sx-views ui-scroll'); main.appendChild(viewsBox);
      var views = {}; VIEWS.forEach(function (v) { var d = el('div', { cls: 'sx-view', id: 'sx-view-' + v.value, attrs: { role: 'tabpanel', 'aria-label': v.text } }); d.hidden = true; views[v.value] = d; viewsBox.appendChild(d); });
      var pvCol = el('aside', { cls: 'sx-preview', id: 'sx-preview', attrs: { 'aria-label': 'Preview' } }); main.appendChild(pvCol);
      var foot = el('div', 'sx-foot'); root.appendChild(foot);
      var helpT = ui.toggle({ text: 'Show what each choice means', on: false, tip: 'Shows or hides the longer sentence under some of the choices.', onChange: function (on) { S.help = on; root.classList.toggle('sx-showhelp', on); } });
      helpT.root.id = 'sx-help'; foot.appendChild(helpT.root);
      var saveBox = el('div', 'sx-savebox');
      var save = ui.mainButton('Save', { onClick: function () { saveAll(); } }); save.id = 'sx-save';
      saveBox.appendChild(save); saveBox.appendChild(status.root); foot.appendChild(saveBox);
      // Quit Clip Studio (AMBER 12:53 pm): not a setting of the look, so it is in the bottom bar, at its LEFT end, on every tab. A plain two-press button (never gold, never red). The first press
      // always asks; while anything on the page is changed and not saved, the line it asks with says so (refreshQuitAsk, kept true by markDirty and setClean). One press stops nothing.
      var QUIT_ASK = 'Press again to stop Clip Studio.', QUIT_ASK_UNSAVED = 'You have unsaved changes. Press again to quit without saving.';
      var quit = ui.confirmButton('Quit Clip Studio', { plain: true, icon: '', ask: QUIT_ASK, armedText: 'Quit: press again', tip: 'Stops Clip Studio\'s server. Closing the window does not.', onConfirm: function () {
        api.postJson('/api/shell/quit', {}).then(function () { say('Clip Studio is stopping. You can close this window.'); }, function (e) { say(String(e.message), 'bad'); });
      } }); quit.button.id = 'sx-quit'; foot.insertBefore(quit.root, foot.firstChild);
      function refreshQuitAsk() { quit.setAsk((S.dirty.settings || S.dirty.seats || S.dirty.ai) ? QUIT_ASK_UNSAVED : QUIT_ASK); }
      refreshQuitAsk();

      function showView(v) {
        if (!views[v]) { v = 'clips'; }
        S.view = v; tabs.set(v);
        Object.keys(views).forEach(function (k) { views[k].hidden = k !== v; });
        pvCol.hidden = !FORM_VIEWS[v] || v === 'look'; root.classList.toggle('sx-wide', !FORM_VIEWS[v] || v === 'look'); root.classList.toggle('sx-clipsbig', v === 'clips');      // the Preview has nothing to say on the Look view
        var s = S.said[v]; status.set(s ? s.t : '', s ? s.kind : '');
        if (v === 'seats' && !S.seats) { loadSeats(); }
        if (v === 'ai' && !S.ai) { loadAi(); }
      }
      function markDirty(part) { S.dirty[part] = true; refreshQuitAsk(); save.setText('Save'); if (part === 'settings') { if (FORM_VIEWS[S.view]) { S.marked[S.view] = true; tabs.markChanged(S.view, true); } } else { S.marked[part] = true; tabs.markChanged(part, true); } }
      function setClean(part) {
        S.dirty[part] = false; refreshQuitAsk();
        Object.keys(S.marked).forEach(function (k) { var mine = part === 'settings' ? !!FORM_VIEWS[k] : k === part; if (mine) { delete S.marked[k]; tabs.markChanged(k, false); } });
      }

      // ---------- the four form views ----------
      var C = {};      // the controls, by setting
      function seg(key, items, onPick, opt) {
        var s = ui.segmented(items, { value: null, fill: !(opt && opt.nofill), label: opt && opt.label, onChange: function (v) { S.st[key] = v; markDirty('settings'); if (onPick) { onPick(v); } } });
        if (opt && opt.id) { s.root.id = opt.id; }
        C[key] = { set: function (v) { s.set(v); }, root: s.root }; return s;
      }
      function tog(key, text, sub, opt) {
        var t = ui.toggle({ text: text, sub: sub, tip: opt && opt.tip, onChange: function (on) { S.st[key] = on; markDirty('settings'); if (opt && opt.redraw) { startPreview(); } } });
        if (opt && opt.id) { t.root.id = opt.id; }
        C[key] = { set: function (v) { t.set(!!v); }, root: t.root, toggle: t }; return t;
      }
      var redraw = function () { startPreview(); };
      // Clips
      var clipsA = el('div', 'sx-col'), clipsB = el('div', 'sx-col');
      // Shape and Layouts first (finding 13, W-0560; AMBER 12:06 pm); the Reactions choices and the Facecam area sit behind one More fold at the foot of this column, which remembers whether he left it open
      // (AMBER 12:06 pm). It is remembered by the SERVER, as the menu's fold is: settings.json 'clipsMore', read with the settings (ClipsMore) and saved on each press
      // (POST /api/settings/clips-more). Never in the browser's own store: that is kept per address, and the engine takes a free port at each start, so it was forgotten at every start.
      // The Whole picture choice is not in the fold: it shows under the Whole picture row while that switch is on. The freed middle goes to the Preview.
      var moreFold = ui.fold('More', function () { }, { open: false, tip: 'The Reactions choices, the Facecam area and Editing.' }); moreFold.root.id = 'sx-clips-more'; var clipsMore = moreFold.body;
      // the fold's own press handler has already run, so body.hidden is the new state. A press before the first answer counts as his choice: the saved state is then not laid over it.
      moreFold.root.querySelector('button').addEventListener('click', function () {
        S.moreRead = true;
        api.postJson('/api/settings/clips-more', { state: moreFold.body.hidden ? 'folded' : 'open' }).catch(function () { /* not remembered: nothing else is wrong */ });
      });
      views.clips.appendChild(el('div', 'sx-cols', [clipsA]));
      clipsA.appendChild(group('Shape', [seg('ratio', [{ value: '9:16', text: '9:16' }, { value: '16:9', text: '16:9' }, { value: '1:1', text: '1:1' }, { value: '4:5', text: '4:5' }], redraw, { id: 'sx-ratio', label: 'Shape' }),
        help('9:16 suits TikTok and Shorts. 16:9 only adds captions.')]));
      clipsA.appendChild(group('Layouts to make', [
        tog('layoutHook', HOOK_NAME, 'The best moment first, then the build-up', { id: 'sx-l-hook' }),
        tog('layoutFill', 'Full screen', 'The picture zoomed to fill the frame, sides cut off', { id: 'sx-l-fill' }),
        tog('layoutFit', 'Whole picture', 'Everything in the middle, blurred background', { id: 'sx-l-fit' }),
        tog('layoutGameplay', 'Camera on top', 'Your camera on top, the picture underneath', { id: 'sx-l-gameplay' }),
        tog('layoutStory', 'Story cut', 'Camera on top, full screen at the big moment', { id: 'sx-l-story' }),
        help(HOOK_NAME + ' and Story cut need clips found automatically.')], { cls: 'sx-layouts' }));
      var fitWrap = el('div', 'sx-fitcrop', [el('p', 'sx-fieldlabel', 'How much to show'), seg('fitCrop', [{ value: 'original', text: 'Original' }, { value: '4:3', text: '4:3' }, { value: '1:1', text: '1:1' }], redraw, { id: 'sx-fit', label: 'Whole picture: how much of the picture to show' }).root,
        help('4:3 and 1:1 trim the sides so the picture is bigger.')]);
      C.layoutFit.root.insertAdjacentElement('afterend', fitWrap);
      function syncFit() { fitWrap.hidden = !(S.st && S.st.layoutFit); }
      C.layoutFit.root.addEventListener('click', function () { setTimeout(syncFit, 0); });
      clipsMore.appendChild(group('Reactions: the picture', [seg('reactionPicture', [{ value: 'faces', text: 'Faces fill the frame' }, { value: 'camera', text: 'Camera on top' }], null, { id: 'sx-rxpic', label: 'Reactions: the picture' }),
        help('Faces: close-ups and a player bar. Camera: over the music app.', 'Faces: close-ups of the people, with the song named in a player bar. Camera on top: your camera over the music app.')]));
      clipsMore.appendChild(group('Reactions: who is on top', [help('Two faces stacked: who is on top. Same as the Designer\'s desk.', 'When two close-ups are stacked, who has the top one. The panels are equal and both faces are made the same size. The same choice is on the Designer\'s desk, on the Stages tab.'),
        seg('reactionTop', [{ value: 'left', text: 'Left person' }, { value: 'right', text: 'Right person' }], null, { id: 'sx-rxtop', label: 'Reactions: who is on top' }),
        help('Left and right as the camera sees you.', 'When two close-ups are stacked. Left and right as the camera sees you.')]));
      clipsMore.appendChild(group('Reactions: words when you lean in', [seg('lowChinWords', [{ value: 'above', text: 'Over your hair' }, { value: 'below', text: 'Under your chin' }], null, { id: 'sx-low', label: 'Reactions: where the words go when you lean in' }),
        help('One person, sitting close: where the words go for the whole clip.', 'One person on camera: when you sit close and there is no room under your chin, the words go in one place for the whole clip. Over your hair: every word at the top of the frame. Under your chin: always under it, as before.')],
        { tip: 'Reactions: where the words go when you lean in' }));
      var camFields = {}; var camRow = el('div', 'sx-cam');
      [['x', 'Left', 3840], ['y', 'Top', 2160], ['w', 'Width', 3840], ['h', 'Height', 2160]].forEach(function (f) {
        var box = el('label', 'sx-camf'); box.appendChild(el('span', 'ui-sub', f[1]));
        var inp = el('input', { cls: 'ui-input', id: 'sx-cam' + f[0], attrs: { inputmode: 'numeric', 'aria-label': 'Facecam ' + f[1].toLowerCase(), maxlength: '4' } });
        inp.addEventListener('input', function () { var c = inp.value.replace(/[^0-9]/g, ''); if (c !== inp.value) { inp.value = c; } markDirty('settings'); });
        inp.addEventListener('focus', function () { inp.select(); });
        inp.addEventListener('change', function () { var n = parseInt(inp.value, 10); if (!(n >= 0)) { n = 0; } n = Math.min(f[2], n); inp.value = String(n); S.st.cam[f[0]] = n; startPreview(); });
        box.appendChild(inp); camRow.appendChild(box); camFields[f[0]] = inp;
      });
      var detectNote = el('p', { cls: 'sx-note', id: 'sx-detect-note' });
      var detect = ui.button('Detect from Streamlabs', { icon: 'search', onClick: function () { detectCam(); } }); detect.id = 'sx-detect';
      var detectWrap = el('div', 'sx-detect', [detect, detectNote]);
      clipsMore.appendChild(group('Facecam area (for the Gameplay layout)', [camRow, detectWrap], { id: 'sx-facecam' }));
      // Editing (AMBER 12:53 pm): what a clip is made into. In the More fold, under ONE small label; the two controls behave exactly as they did on Look. House finish keeps its name as the row's own
      // name (the body face, like the kit's), not as a second label. The kit is withdrawn where CapCut cannot be done (Can.CapCut); House finish then stands alone under the label.
      var kitT = tog('editKit', 'Also save a CapCut kit', 'Separate camera, game and captions', { id: 'sx-kit' });
      // R4 (W-0626): House finish in Resolve, the three choices one under another and the finish pack's line under them (Clip-Settings.glass.ps1, skin 7e16d06)
      var finSeg = ui.segmented([
        { value: 'all', text: 'Every clip', tip: 'The house finish (curve, edge fade, grain) goes on every clip\'s Resolve timeline, unless a clip is turned off in the Library.' },
        { value: 'clips', text: 'Only clips I turn on', tip: 'Only a clip you turn on in the Library, under All clips, gets the house finish.' },
        { value: 'off', text: 'Off', tip: 'No clip gets the house finish in Resolve.' }], { value: null, vertical: true, label: 'House finish in Resolve', onChange: function (v) { S.st.resolveFinish = v; markDirty('settings'); } });
      finSeg.root.id = 'sx-finish'; C.resolveFinish = { set: function (v) { finSeg.set(v); }, root: finSeg.root };
      var finLine = el('p', { cls: 'sx-help', id: 'sx-finish-line' });
      var finHead = el('div', 'sx-rowname', 'House finish in Resolve');
      clipsMore.appendChild(group('Editing', [kitT, finHead, finSeg.root, finLine], { id: 'sx-editing' }));
      clipsA.appendChild(moreFold.root);
      // Words
      var wordsA = el('div', 'sx-col'), wordsB = el('div', 'sx-col'); views.words.appendChild(el('div', 'sx-cols', [wordsA, wordsB]));
      var capT = tog('captions', 'Burn spoken words into the clips', ' ', { id: 'sx-captions', redraw: true });
      wordsA.appendChild(group('Captions', [capT, seg('captionStyle', [{ value: 'classic', text: 'Classic' }, { value: 'yellow', text: 'Yellow' }, { value: 'boxed', text: 'Boxed' }, { value: 'pop', text: 'Pop' }, { value: 'word', text: 'Word' }, { value: 'glow', text: 'Glow' }], redraw, { id: 'sx-style', label: 'Caption style' })], { cls: 'sx-captions' }));
      var hookT = tog('hook', 'Show a headline for the first 3 seconds', 'The clip\'s title, or your text below, or what you said', { id: 'sx-hook', redraw: true });
      var hookText = ui.textField({ label: 'Headline', maxLength: 60, onInput: function (v) { S.st.hookText = v; markDirty('settings'); }, onChange: function () { startPreview(); } }); hookText.input.id = 'sx-hooktext';
      ui.tip(hookText.input, 'Headline for clips that have no title. Leave empty to use what you said at the big moment.');
      var rehook = ui.textField({ label: 'Re-hook', maxLength: 40, onInput: function (v) { S.st.rehookText = v; markDirty('settings'); } }); rehook.input.id = 'sx-rehook';
      ui.tip(rehook.input, 'The line shown just before the payoff in the ' + HOOK_NAME + '.');
      wordsB.appendChild(group('Hook headline', [hookT, hookText.root, rehook.root], { cls: 'sx-hookgroup' }));
      // Finding
      var findA = el('div', 'sx-col'), findB = el('div', 'sx-col'); views.finding.appendChild(el('div', 'sx-cols', [findA, findB]));
      var focus = ui.textField({ multiline: true, rows: 2, maxLength: 300, ariaLabel: 'Clips to include', onInput: function (v) { S.st.focus = v; markDirty('settings'); } }); focus.input.id = 'sx-focus';
      var focusLabel = el('p', 'sx-fieldlabel', 'Clips to include, like: police chases, crashes, when I yell');
      var count = ui.stepper({ text: 'Clips per recording', value: 8, min: 1, max: 30, step: 1, onChange: function (n) { S.st.highlightCount = n; markDirty('settings'); } }); count.root.id = 'sx-count';
      var secs = ui.stepper({ text: 'Length of each clip', sub: 'Seconds', value: 45, min: 15, max: 180, step: 5, onChange: function (n) { S.st.highlightSeconds = n; markDirty('settings'); } }); secs.root.id = 'sx-seconds';
      var aiT = tog('aiPicks', 'Let Claude pick and trim clips', 'Needs Claude connected', { id: 'sx-ai', tip: 'Needs Claude connected on Recordings' });
      var smartT = tog('smartPicks', 'Without Claude: use what was said', 'Slower', { id: 'sx-smart' });
      findA.appendChild(group('Finding clips by itself in full recordings', [focusLabel, focus.root, count.root, secs.root, aiT, smartT], { cls: 'sx-finding' }));
      findB.appendChild(group('Where a run waits for you', [seg('runWaits', [
        { value: 'story', text: 'After Story', tip: 'The clips are picked and nothing is cut. You look at them on the Stages tab, then press Hand on to the Editor.' },
        { value: 'post', text: 'Before Post', tip: 'Clips are made and checked. You watch them and save the ones to post.' },
        { value: 'never', text: 'Never', tip: 'Clips that pass their check are put in the post queue by themselves. Posting is still yours to press.' }], null, { id: 'sx-waits', label: 'Where a run waits for you' }),
        help('After Story: you approve first. Never: checked clips queue themselves.', 'After Story: you approve the clips before anything is cut. Before Post: the usual. Never: checked clips go straight to the post queue. A clip that fails a check always stops, and nothing is posted without your yes.')]));
      // Look
      var lookA = el('div', 'sx-col'); views.look.appendChild(el('div', 'sx-cols', [lookA]));
      var askT = ui.toggle({ text: 'Don\'t ask me when opening', tip: 'The Windows app then opens in the look you picked, without asking. The picker stays here.', onChange: function (on) {
        api.postJson('/api/settings/ask-look', { ask: !on }).then(function (a) { say(a.data.Said); }, function (e) { askT.set(!on); say(String(e.message), 'bad'); });
      } }); askT.root.id = 'sx-asklook';
      // The look, the type and the accent the whole app wears (W-0578, W-0592, W-0565; AMBER 10:35 am: settings of the app, so here; 11:57 am: as lists). A pick is worn at once (ClipLook) and saved at once
      // (POST /api/shell/look): no Save press, no reload. The lists, their colours and the saved names come from /api/shell/looks; a colour is only drawn when it is the server's own #rrggbb or rgba().
      var LK = { data: null, cur: { look: 'controlroom', fonts: 'a', accent: 'own' }, dials: null, seq: 0, own: [] };
      var lookRow = el('div', { id: 'sx-looks' });
      function cssColour(c) { return /^(#[0-9A-Fa-f]{6}|rgba\(\d{1,3}, \d{1,3}, \d{1,3}, [0-9.]+\))$/.test(String(c || '')) ? String(c) : ''; }
      function chip(c, cls) { var s = el('span', cls); var v = cssColour(c); if (v) { s.style.backgroundColor = v; } return s; }
      function wear() {
        if (window.ClipLook) { window.ClipLook.set(LK.cur); return; }
        var h = document.documentElement; h.setAttribute('data-skin', LK.cur.look); h.setAttribute('data-fonts', LK.cur.fonts); h.setAttribute('data-accent', LK.cur.accent);
      }
      function paintOwn() {      // "The look's own" shows the accent and the main button of the look worn now
        var k = ((LK.data && LK.data.Looks) || []).filter(function (x) { return x.Name === LK.cur.look; })[0];
        if (k && LK.own.length) { [[LK.own[0], k.Colours.Accent], [LK.own[1], k.Colours.Main]].forEach(function (p) { var v = cssColour(p[1]); if (v) { p[0].style.backgroundColor = v; } }); }
      }
      function choose(key, value) {
        var prev = LK.cur[key]; if (prev === value) { return; }
        LK.cur[key] = value; wear(); paintOwn();
        var body = {}; body[key] = value; var n = ++LK.seq;
        api.postJson('/api/shell/look', body).then(function (a) {
          say(a.data.Said || '');
          if (n === LK.seq && a.data.Looks) { LK.data = a.data.Looks; if (window.ClipLook) { window.ClipLook.apply(a.data.Looks); } }
        }, function (e) { LK.cur[key] = prev; LK.dials[key].set(prev); wear(); paintOwn(); say(String(e.message || e), 'bad'); });
      }
      function lookColumn(label, dial) { var c = el('div', 'sx-lkcol'); c.appendChild(ui.sectionLabel(label)); c.appendChild(dial.root); return c; }
      function drawLooks(d) {
        LK.data = d; LK.cur = { look: d.Worn || d.Saved, fonts: d.FontSet, accent: d.Accent };
        askT.root.hidden = d.Applies !== 'windows';      // only the Windows app asks which look when it opens: withdrawn where there is none, never faked
        if (LK.dials) { LK.dials.look.set(LK.cur.look); LK.dials.fonts.set(LK.cur.fonts); LK.dials.accent.set(LK.cur.accent); paintOwn(); wear(); return; }
        // Three LISTS, each choice seen at once (AMBER 11:57 am: the dial stays only where a dropdown would be). A font row is drawn in its own face: the name of the set, then ONE line with its two fonts.
        LK.dials = {};
        LK.dials.look = ui.pickGrid((d.Looks || []).map(function (k) { return { value: k.Name, text: k.Label, k: k }; }), { label: 'Look', cls: 'sx-lklist', value: LK.cur.look, onChange: function (v) { choose('look', v); },
          make: function (b, it) { b.appendChild(el('span', 'sx-lkrow', [el('span', 'sx-swpair', [chip(it.k.Colours.Page, 'sx-sw'), chip(it.k.Colours.Accent, 'sx-sw'), chip(it.k.Colours.Main, 'sx-sw')]), el('span', 'text', it.text)])); } });
        LK.dials.fonts = ui.pickGrid((d.FontSets || []).map(function (f) { return { value: f.Name, text: f.Label, f: f }; }), { label: 'Type', cls: 'sx-lklist sx-lkfonts', value: LK.cur.fonts, onChange: function (v) { choose('fonts', v); },
          make: function (b, it) { var a = el('span', 'text', it.text), w = el('span', 'ui-sub', it.f.Words); a.style.fontFamily = '"' + it.f.Face + '", sans-serif'; if (it.f.Name === 'archivo') { a.style.fontStretch = '125%'; } w.style.fontFamily = '"' + it.f.Mono + '", monospace'; b.appendChild(a); b.appendChild(w); } });
        LK.dials.accent = ui.pickGrid((d.Accents || []).map(function (x) { return { value: x.Name, text: x.Label, x: x }; }), { label: 'Accent', cls: 'sx-lklist', value: LK.cur.accent, onChange: function (v) { choose('accent', v); },
          make: function (b, it) { var c1 = chip(it.x.Accent, 'sx-sw'), c2 = chip(it.x.Main, 'sx-sw'); if (!it.x.Accent) { LK.own = [c1, c2]; } b.appendChild(el('span', 'sx-lkrow', [el('span', 'sx-swpair', [c1, c2]), el('span', 'text', it.text)])); } });
        LK.dials.look.root.id = 'sx-list-look'; LK.dials.fonts.root.id = 'sx-list-fonts'; LK.dials.accent.root.id = 'sx-list-accent';
        lookRow.appendChild(lookColumn('Look', LK.dials.look)); lookRow.appendChild(lookColumn('Type', LK.dials.fonts)); lookRow.appendChild(lookColumn('Accent', LK.dials.accent));
        paintOwn(); wear();
      }
      function loadLooks() { return api.fetchJson('/api/shell/looks').then(drawLooks, function (e) { say(String(e.message || e), 'bad'); }); }
      lookA.appendChild(group('', [lookRow, askT.root]));      // each list carries its own label

      // ---------- the Preview ----------
      var PV = [{ value: 'hook', text: HOOK_NAME }, { value: 'gameplay', text: 'Camera on top' }, { value: 'story', text: 'Story cut' }, { value: 'fill', text: 'Full screen' }, { value: 'fit', text: 'Whole picture' }, { value: 'source', text: 'Before it\'s made' }];
      var pv = { running: false, pending: false, pendingAt: -1, at: -1, info: null, stamp: 0, which: 'gameplay', watch: null, tried: false, picked: false };
      S.pv = pv;
      pvCol.appendChild(ui.sectionLabel('Preview'));
      var pvBox = el('div', { cls: 'sx-pvbox', id: 'sx-pv-box' }); var pvImg = el('img', { id: 'sx-pv-img', attrs: { alt: '' } }); pvImg.hidden = true; var pvStatus = el('p', { cls: 'sx-pvstatus ui-empty', id: 'sx-pv-status' });
      pvBox.appendChild(pvImg); pvBox.appendChild(pvStatus); pvCol.appendChild(pvBox);
      var pvWhich = ui.segmented(PV, { value: 'gameplay', label: 'Which layout the preview shows', onChange: function (v) { pv.which = v; pv.picked = true; showPreview(); } }); pvWhich.root.id = 'sx-pv-which'; pvWhich.root.classList.add('sx-pvwhich'); pvCol.appendChild(pvWhich.root);
      var pvStrip = el('div', 'sx-pvstrip'); pvBox.appendChild(pvStrip);
      var pvNote = el('p', { cls: 'sx-note', id: 'sx-pv-note' }); pvStrip.appendChild(pvNote);
      var pvFrom = el('p', { cls: 'sx-note sx-from', id: 'sx-pv-from' }); pvStrip.appendChild(pvFrom);
      var pvRefresh = ui.button('Refresh', { icon: 'refresh', onClick: function () { startPreview(pv.at); } }); pvRefresh.id = 'sx-pv-refresh';
      var pvNext = ui.button('Another frame', { onClick: function () { startPreview(Math.max(0, pv.at) + 6); } }); pvNext.id = 'sx-pv-next';
      pvCol.appendChild(el('div', 'sx-pvbtns', [pvRefresh, pvNext]));
      function setNote(t, full) { var s = shortText(t); pvNote.textContent = s.text; if (full || s.tip) { ui.tip(pvNote, full || s.tip); } else { pvNote.removeAttribute('title'); pvNote.removeAttribute('aria-description'); } }
      setNote('A still of your newest clip with these settings.', 'A still from your newest clip, drawn with the settings on the left, saved or not.');
      function clockOf(t) { return ui.formatTime(Number(t) || 0); }
      // COPIED FROM Clip-Settings.glass.ps1:415-441 (Show-PreviewImage): which still, and what is said under it
      function madeName(which, info) {
        var imgs = info && info.images ? [].concat(info.images) : [];
        return imgs.indexOf(which) >= 0 ? which : (which !== 'source' && imgs.indexOf('captioned') >= 0 ? 'captioned' : '');
      }
      function showPreview() {
        var which = pv.which, info = pv.info;
        if (!info && pv.running) { return; }
        var name = madeName(which, info);
        if (!name && info && !pv.picked) {      // nothing was chosen by hand: open on the first layout that IS made with these settings
          var first = PV.filter(function (o) { return madeName(o.value, info); })[0];
          if (first) { which = pv.which = first.value; name = madeName(which, info); pvWhich.set(which); }
        }
        if (name) {
          pvImg.onload = function () { pvImg.hidden = false; pvStatus.textContent = ''; };
          pvImg.src = '/api/settings/preview-image?name=' + encodeURIComponent(name) + '&v=' + pv.stamp;
        } else {
          pvImg.hidden = true; pvImg.removeAttribute('src');
          pvStatus.textContent = info ? 'Not made with this shape or facecam area.' : (pv.tried ? 'The preview could not be made. See Activity on Recordings.' : '');
          if (!info && pv.tried) { ui.tip(pvStatus, 'The preview could not be made. The details are in the Activity list on Recordings.'); }
        }
        if (info) {
          var what = { hook: ['Opens on a flash of the payoff, with your headline.', 'How the ' + HOOK_NAME + ' starts: a flash of the payoff with your headline. Then the build-up, the re-hook line, the payoff and your reaction.'],
            story: ['Starts as Camera on top, full screen at the big moment.', 'Story cut starts like Camera on top and switches to this full-screen view at the big moment.'],
            source: ['The untouched frame. The green box is your facecam area.', ''] }[which] || ['Sample caption and headline. Yours come from what is said.', ''];
          setNote(what[0], what[1]); pvFrom.textContent = 'From ' + info.clip + ' at ' + clockOf(info.at) + '.'; ui.tip(pvFrom, pvFrom.textContent);
          pv.at = Number(info.at);
        }
      }
      function startPreview(at) {
        if (!S.data) { return; }
        if (at === undefined) { at = pv.at; }
        if (!S.data.PreviewClip) { pvStatus.textContent = 'No clip to preview yet.'; ui.tip(pvStatus, 'Record or clip something first.'); return; }
        if (pv.running) { pv.pending = true; pv.pendingAt = at; return; }
        pv.running = true; pv.pending = false; pv.tried = true;
        pvStatus.textContent = pvImg.hidden ? 'Making preview...' : 'Updating preview...';      // the one status line, in one place
        var body = { settings: collect() }; if (at >= 0) { body.at = at; }
        api.startJob('/api/settings/preview', body, function (j) {
          if (j.State === 'running' || j.State === 'unknown') { return; }
          pv.running = false; pv.info = (j.State === 'done' && j.Result) ? j.Result : null; pv.stamp = Date.now();
          if (!pv.info) { pvImg.hidden = true; }
          showPreview(); if (!pv.info) { setNote(''); pvFrom.textContent = ''; }
          if (pv.pending) { startPreview(pv.pendingAt); }
        }, 400).then(function (w) { pv.watch = w; }, function (e) {
          pv.running = false;
          if (e.status === 409) { pv.pending = true; pv.pendingAt = at; setTimeout(function () { if (pv.pending && !pv.running) { startPreview(pv.pendingAt); } }, 1500); return; }
          pvStatus.textContent = String(e.message); setNote('');
        });
      }

      // ---------- the settings: load, collect, save ----------
      function drawSettings() {
        var d = S.data, st = S.st;
        ['ratio', 'fitCrop', 'reactionPicture', 'reactionTop', 'lowChinWords', 'runWaits', 'captionStyle', 'layoutHook', 'layoutFill', 'layoutFit', 'layoutGameplay', 'layoutStory', 'captions', 'hook', 'aiPicks', 'smartPicks', 'editKit'].forEach(function (k) { C[k].set(st[k]); });
        ['x', 'y', 'w', 'h'].forEach(function (k) { camFields[k].value = String(st.cam[k]); });
        hookText.set(st.hookText); rehook.set(st.rehookText); focus.set(st.focus); count.set(st.highlightCount); secs.set(st.highlightSeconds);
        var cap = d.CaptionSupport ? 'Adds roughly as long as the clip itself to the conversion time.' : 'Caption tools are not installed, so this has no effect yet.';
        var capSub = capT.root.querySelector('.ui-sub'); if (capSub) { capSub.textContent = cap; }
        ui.tip(focus.input, d.HasKey ? 'Claude reads Clips to include as you wrote it.' : 'No Claude API key is set, so Clips to include works by listening for those words in what is said. Simple words work best.');
        aiT.root.hidden = !d.HasAi;
        var smartWords = smartT.root.querySelector('.text'); if (smartWords) { smartWords.textContent = d.HasAi ? 'Without Claude: use what was said' : 'Use what was said to choose clips'; }
        // Windows-only things are hidden on a computer that cannot do them, never faked
        detectWrap.hidden = !d.Can.Detect;
        detectNote.textContent = 'Read from your Streamlabs scene.'; ui.tip(detectNote, 'Read from your Streamlabs scene. The Before it\'s made preview shows it in green.');
        kitT.root.hidden = !d.Can.CapCut;
        C.resolveFinish.set(st.resolveFinish || 'all');
        // the finish pack's line is the server's own sentence: shown whole when it is 12 words or fewer, else its first 12 (ruling 17) with the whole reason in the tooltip
        var fp = d.FinishPack || {}, fpLine = String(fp.Line || ''), fpShown = atMost(fpLine, 12), fpTip = fp.Tip || (fpShown !== fpLine ? fpLine : '');
        finLine.textContent = fpShown; if (fpTip) { ui.tip(finLine, fpTip); } else { finLine.removeAttribute('title'); finLine.removeAttribute('aria-description'); }
        askT.set(!d.AskLook);
        syncFit();
        pvWhich.set(pv.which);
      }
      function collect() {
        var st = S.st, o = {};
        ['ratio', 'fitCrop', 'reactionPicture', 'reactionTop', 'lowChinWords', 'runWaits', 'captionStyle', 'layoutHook', 'layoutFill', 'layoutFit', 'layoutGameplay', 'layoutStory', 'captions', 'hook', 'smartPicks', 'highlightCount', 'highlightSeconds'].forEach(function (k) { o[k] = st[k]; });
        if (S.data.HasAi) { o.aiPicks = st.aiPicks; }
        if (S.data.Can.CapCut) { o.editKit = st.editKit; } o.resolveFinish = st.resolveFinish || 'all';
        o.cam = {}; ['x', 'y', 'w', 'h'].forEach(function (k) { var n = parseInt(camFields[k].value, 10); o.cam[k] = Math.max(0, Math.min(k === 'x' || k === 'w' ? 3840 : 2160, n >= 0 ? n : 0)); });
        o.hookText = String(st.hookText || ''); o.rehookText = String(st.rehookText || ''); o.focus = String(st.focus || '');
        return o;
      }
      function loadSettings() {
        return api.fetchJson('/api/settings').then(function (d) {
          S.data = d; S.st = JSON.parse(JSON.stringify(d.Choices)); setClean('settings');
          if (!S.moreRead) { S.moreRead = true; moreFold.open(d.ClipsMore === 'open'); }      // once, at the page's first load: after that the page itself is the newest word
          if (!pv.tried) { pv.which = S.st.layoutHook ? 'hook' : 'gameplay'; }
          drawSettings();
        });
      }
      function detectCam() {
        detectNote.textContent = 'Asking Streamlabs...';
        api.postJson('/api/settings/detect', {}).then(function (a) {
          var r = a.data; detectNote.textContent = r.Said;
          if (r.Found) { ['x', 'y', 'w', 'h'].forEach(function (k) { camFields[k].value = String(r[k]); S.st.cam[k] = r[k]; }); markDirty('settings'); startPreview(); }
        }, function (e) { detectNote.textContent = String(e.message); });
      }
      function saveSettings() {
        return api.postJson('/api/settings/save', { settings: collect() }).then(function (a) {
          setClean('settings'); return 'Settings saved at ' + a.data.Saved + '. They apply to the next clips made.';
        });
      }

      // ---------- Who does what ----------
      var seatsTop = el('div', 'sx-seatstop');
      var seatsSub = sline('p', 'sx-lead', 'Who works each stage: the AI, the rules, or you.', 'Who works each stage of a clip. The AI here is your own, set under Your AI. A job the AI does not do is done by the plain rules, or by you. Today the AI has a call for the Story writer only; the other jobs say "not built yet" when set to the AI.');
      var toStages = ui.button('See them on Stages', { icon: 'stages', tip: 'Stages shows each job\'s desk and the notes passed along.', onClick: function () { api.navigate('stages'); } }); toStages.id = 'sx-to-stages';
      seatsTop.appendChild(seatsSub); seatsTop.appendChild(toStages); views.seats.appendChild(seatsTop);
      var seatsCols = el('div', 'sx-seatcols'); views.seats.appendChild(seatsCols);
      var seatsLeft = el('div', 'sx-seatleft'), seatsRight = el('div', { cls: 'sx-seatright', id: 'sx-brief' }); seatsCols.appendChild(seatsLeft); seatsCols.appendChild(seatsRight);
      var table = el('div', { cls: 'sx-table', id: 'sx-seats', attrs: { role: 'table', 'aria-label': 'Who does what' } }); seatsLeft.appendChild(table);
      var lower = el('div', 'sx-lower'); seatsLeft.appendChild(lower);
      var limitsBox = el('div', 'sx-limits'), costBox = el('div', { cls: 'sx-cost', id: 'sx-cost' }); lower.appendChild(limitsBox); lower.appendChild(costBox);
      var lim = {};
      limitsBox.appendChild(ui.sectionLabel('Limits'));
      [['clips', 'Clips worked on in one run', 1, 30, 1], ['sendBacks', 'Times the app may send a clip back by itself', 0, 5, 1], ['calls', 'Calls to the AI in one run, at most', 1, 400, 5]].forEach(function (f) {
        var s = ui.stepper({ text: f[1], value: f[2], min: f[2], max: f[3], step: f[4], onChange: function (n) { S.sp.limits[f[0]] = n; markDirty('seats'); drawCost(); } }); s.root.id = 'sx-lim-' + f[0];
        lim[f[0]] = s; limitsBox.appendChild(s.root);
      });
      limitsBox.appendChild(sline('p', 'sx-note', 'At a limit the rules finish the job, and the page says so.', 'At a limit the rules finish the job, and the page says so. The same reason is never sent to the same job twice.'));
      function seatById(id) { return S.seats.Seats.filter(function (x) { return x.Id === id; })[0]; }
      function wayOf(s) { var who = s.May.length ? S.sp.who[s.Id] : ''; var st = s.May.length ? (S.sp.stays[s.Id] ? 1 : 0) : 0; return s.Ways[who + '|' + st] || s.Ways[who + '|0']; }
      var rowEls = {};
      function drawSeats() {
        ui.clear(table);
        var head = el('div', { cls: 'sx-tr sx-th', attrs: { role: 'row' } });
        ['Job', 'Who works on it', 'Stays on this PC', 'Wait for me here', 'What leaves this PC, as it is set'].forEach(function (t, i) { head.appendChild(el('span', { cls: 'sx-c' + i, text: t, attrs: { role: 'columnheader' } })); });
        table.appendChild(head);
        S.seats.Seats.forEach(function (s) {
          var r = el('div', { cls: 'sx-tr', attrs: { role: 'row' } }); r.dataset.seat = s.Id;
          var pick = el('button', { cls: 'sx-pick sx-c0', attrs: { 'aria-label': 'Show the plan of ' + s.Name } }); pick.type = 'button'; ui.tip(pick, s.Job + ' Press to see and change its plan.');
          pick.appendChild(el('span', 'sx-seatname', s.Name)); pick.appendChild(el('span', 'ui-sub', s.Stage));
          pick.addEventListener('click', function () { keepBrief(); S.sp.open = s.Id; drawSeatMarks(); drawBrief(); });
          r.appendChild(pick);
          var whoCell = el('span', 'sx-c1');
          if (s.May.length) {
            var sg = ui.segmented(s.May.map(function (m) { return { value: m.Value, text: m.Text }; }), { value: S.sp.who[s.Id], label: s.Name + ': who works on it', onChange: function (v) {
              S.sp.who[s.Id] = v; if (v === 'you' && s.CanWait) { S.sp.wait[s.Id] = true; } markDirty('seats'); drawRow(s.Id); drawCost(); } });
            sg.root.id = 'sx-who-' + s.Id; whoCell.appendChild(sg.root);
          } else { whoCell.appendChild(el('span', 'sx-lock', s.Lock)); }
          r.appendChild(whoCell);
          var stay = mySwitch(s.Name + ' stays on this PC', S.sp.stays[s.Id], function (v) { S.sp.stays[s.Id] = v; markDirty('seats'); drawRow(s.Id); drawCost(); }, s.StayTip); stay.id = 'sx-stay-' + s.Id;
          stay.disabled = !s.May.length; r.appendChild(el('span', 'sx-c2', [stay]));
          var wait = mySwitch('Wait for me at ' + s.Name, S.sp.wait[s.Id], function (v) { S.sp.wait[s.Id] = v; markDirty('seats'); }, s.WaitTip); wait.id = 'sx-wait-' + s.Id;
          var waitCell = el('span', 'sx-c3', [wait]); if (s.Id === 'ops') { wait.hidden = true; } r.appendChild(waitCell);
          var leaves = el('span', 'sx-c4 sx-leaves'); r.appendChild(leaves);
          table.appendChild(r);
          rowEls[s.Id] = { row: r, wait: wait, leaves: leaves };
          drawRow(s.Id);
        });
        drawSeatMarks();
        lim.clips.set(S.sp.limits.clips); lim.sendBacks.set(S.sp.limits.sendBacks); lim.calls.set(S.sp.limits.calls);
        drawCost(); drawBrief();
      }
      function drawSeatMarks() { Object.keys(rowEls).forEach(function (id) { rowEls[id].row.classList.toggle('sx-open', id === S.sp.open); }); }
      // A seat that is yours always waits for you: the switch follows the choice and says so (Clip-Seats.ps1 Sync-Wait)
      function drawRow(id) {
        var s = seatById(id), e = rowEls[id]; var you = S.sp.who[id] === 'you';
        e.wait.set(!!(S.sp.wait[id] || you)); e.wait.disabled = !s.CanWait || you;
        var w = wayOf(s), L = w.Leaves; ui.clear(e.leaves);
        var b = shortText(L.Bold), rr = shortText(L.Rest);
        e.leaves.appendChild(el('b', null, b.text)); if (L.Rest) { e.leaves.appendChild(document.createTextNode(' ')); e.leaves.appendChild(el('span', 'sx-rest', rr.text)); }
        var full = L.Bold + (L.Rest ? ' ' + L.Rest : ''); if (b.tip || rr.tip) { ui.tip(e.leaves, full); } else { e.leaves.removeAttribute('title'); }
      }
      function drawCost() {
        ui.clear(costBox); costBox.appendChild(ui.sectionLabel('What a run costs, as set'));
        var story = wayOf(seatById('story')); var calls = story.By === 'the AI'; var c = S.seats.Cost; var n = S.sp.limits.clips;
        (calls ? c.With : c.Without).forEach(function (f) { var row = el('div', 'sx-fact2'); row.appendChild(el('span', 'ui-sub', String(f.Label).replace('{n}', String(n)))); row.appendChild(el('span', 'sx-val', f.Value)); costBox.appendChild(row); });
        var nb = ['editor', 'designer', 'gate', 'poster'].filter(function (id) { return wayOf(seatById(id)).NotBuilt; }).map(function (id) { return seatById(id).Name; });
        var full = c.Note + (nb.length ? ' ' + c.NotBuiltNote.replace('{list}', nb.join(', ')) : '');
        var p = el('p', 'sx-note', 'Worked out from these choices, not measured.' + (nb.length ? ' Not built yet: ' + nb.length + '.' : '')); ui.tip(p, full); costBox.appendChild(p);
      }
      // the chosen seat's plan, its own rules, and what holds whatever the plan says
      var briefTitle = el('h2', { cls: 'sx-brieftitle', id: 'sx-brief-title' }), briefChip = el('span', { cls: 'ui-chip', id: 'sx-brief-chip' });
      var briefHow = ui.fold('How this plan is used', function () { }, { open: false }); var briefSub = el('p', 'sx-note'); briefHow.body.appendChild(briefSub);
      var briefBox = ui.textField({ multiline: true, rows: 9, maxLength: 12000, ariaLabel: 'The plan of this job', onInput: function () { S.sp.briefs[S.sp.open] = briefBox.get(); markDirty('seats'); drawBriefState(); } }); briefBox.input.id = 'sx-brief-text';
      var briefBack = ui.button('Put the app\'s plan back', { icon: 'refresh', tip: 'The text goes back to the one the app ships with. Yours is dropped when you press Save.', onClick: function () { briefBox.set(seatById(S.sp.open).BriefApp); S.sp.briefs[S.sp.open] = briefBox.get(); markDirty('seats'); drawBriefState(); } }); briefBack.id = 'sx-brief-back';
      var briefCount = el('span', { cls: 'ui-sub', id: 'sx-brief-count' });
      var rulesTitle = el('p', 'sx-rulestitle'), rulesSub = el('p', 'sx-note'), rulesList = el('div', { cls: 'sx-rules', id: 'sx-rules' });
      var ruleNew = ui.textField({ maxLength: 300, ariaLabel: 'A new rule for this job' }); ruleNew.input.id = 'sx-rule-new'; ui.tip(ruleNew.input, 'One rule, in plain words. It is kept for this job alone.');
      var ruleAdd = ui.button('Add it as a rule for this job', { icon: 'plus', onClick: function () { addRule(); } }); ruleAdd.id = 'sx-rule-add';
      var rulePanel = el('div', 'sx-rulepanel', [ruleNew.root, ruleAdd]);
      var holds = ui.fold('Holds whatever the plan says', function () { }, { open: false }); holds.root.id = 'sx-holds';
      var bt = el('div', 'sx-briefhead', [briefTitle, briefChip]);
      [bt, briefHow.root, briefBox.root, el('div', 'sx-briefrow', [briefBack, briefCount]), el('div', 'ui-rule'), rulesTitle, rulesSub, rulesList, rulePanel, el('div', 'ui-rule'), holds.root].forEach(function (x) { seatsRight.appendChild(x); });
      function keepBrief() { /* the text is kept as it is typed (S.sp.briefs) */ }
      function briefText() { var id = S.sp.open; return S.sp.briefs.hasOwnProperty(id) ? S.sp.briefs[id] : seatById(id).Brief; }
      function drawBriefState() {
        var s = seatById(S.sp.open), t = String(briefText()).trim(); var isApp = t === String(s.BriefApp).trim(), saved = t === String(s.Brief).trim();
        briefChip.textContent = isApp ? 'The app\'s plan' : (saved ? 'Your version' : 'Your version, not saved');
        var sub = s.BriefUse + (s.BriefIs === 'yours' && saved && s.BriefChanged ? ' You changed it on ' + s.BriefChanged + '.' : '') + ' A changed plan is used for every recording until you put the app\'s back.';
        var sh = shortText(sub); briefSub.textContent = sh.text; ui.tip(briefSub, sub);
        briefCount.textContent = wordCount(t) + ' words here, ' + s.BriefAppWords + ' in the app\'s'; briefBack.disabled = isApp;
      }
      function drawBrief() {
        var s = seatById(S.sp.open); if (!s) { return; }
        briefTitle.textContent = s.Name + '\'s plan'; briefBox.set(briefText()); drawBriefState();
        rulesTitle.textContent = s.Name + '\'s own rules';
        rulesSub.textContent = s.Id === 'ops' ? 'The app takes no rules of yours: its limits are on this page.' : 'From your notes. For ' + s.The + ' and no other job.';
        ui.clear(rulesList);
        if (!s.Rules.length && s.Id !== 'ops') { rulesList.appendChild(ui.emptyLine('None yet. A send-back note can become a rule for this job.', 'None yet. A note you write when you send a clip back can be made a rule for this job.')); }
        s.Rules.forEach(function (rule) {
          var row = el('div', 'sx-rule'); row.appendChild(el('span', 'sx-ruletext', rule));
          var del = ui.confirmButton('Delete', { ask: 'Press again to delete this rule.', tip: 'Delete this rule', onConfirm: function () {
            api.postJson('/api/settings/seats-rule-remove', { seat: s.Id, rule: rule }).then(function (a) { say(a.data.Said); reloadSeats(); }, function (e) { say('The rule could not be deleted: ' + e.message, 'bad'); });
          } }); del.button.setAttribute('aria-label', 'Delete the rule: ' + rule); row.appendChild(del); rulesList.appendChild(row);
        });
        rulePanel.hidden = s.Id === 'ops';
        ui.clear(holds.body); s.Holds.forEach(function (h) { holds.body.appendChild(sline('p', 'sx-hold', h)); });
      }
      function addRule() {
        var t = String(ruleNew.get()).trim(); if (!t) { return; } var id = S.sp.open;
        api.postJson('/api/settings/seats-rule-add', { seat: id, rule: t }).then(function (a) { ruleNew.set(''); say(a.data.Said); reloadSeats(); }, function (e) { say(String(e.message), 'bad'); });
      }
      function pageSeats(d) {
        var sp = { who: {}, stays: {}, wait: {}, briefs: {}, open: (S.sp && S.sp.open) || 'story', limits: { clips: d.Limits.clips, sendBacks: d.Limits.sendBacks, calls: d.Limits.calls } };
        d.Seats.forEach(function (s) { sp.who[s.Id] = s.Who; sp.stays[s.Id] = s.Stays; sp.wait[s.Id] = s.Wait; });
        return sp;
      }
      function seatsLine() { var n = S.seats.HouseRules; return { t: n + ' house rule' + (n === 1 ? '' : 's') + ' go to every AI call. They are on Recordings.', tip: 'Your house rules still go to every AI call. There ' + (n === 1 ? 'is 1' : 'are ' + n) + ', on Recordings. A job\'s own rules are for that job alone.' }; }
      function applySeat() { var id = S.wantSeat; S.wantSeat = null; if (id && S.sp && seatById(id)) { S.sp.open = id; } }
      function loadSeats() {
        return api.fetchJson('/api/settings/seats').then(function (d) {
          S.seats = d; S.sp = pageSeats(d); setClean('seats'); applySeat(); drawSeats();
          if (S.view === 'seats' && !S.said.seats) { var l = seatsLine(); say(l.t); ui.tip(status.root, l.tip); }
        }, function (e) { say(String(e.message), 'bad'); });
      }
      // after a rule is added or deleted: the file is read again; what is changed on the page and not saved stays as it is
      function reloadSeats() {
        return api.fetchJson('/api/settings/seats').then(function (d) {
          var keep = S.sp, dirty = S.dirty.seats; S.seats = d; if (dirty) { S.sp = keep; } else { S.sp = pageSeats(d); S.sp.open = keep.open; }
          drawSeats();
        });
      }
      function saveSeats() {
        var body = { seats: {}, briefs: {}, limits: S.sp.limits };
        S.seats.Seats.forEach(function (s) { body.seats[s.Id] = { who: s.May.length ? S.sp.who[s.Id] : '', stays: !!S.sp.stays[s.Id], wait: !!S.sp.wait[s.Id] }; });
        Object.keys(S.sp.briefs).forEach(function (id) { body.briefs[id] = S.sp.briefs[id]; });
        return api.postJson('/api/settings/seats-save', body).then(function (a) {
          setClean('seats'); var ch = a.data.Changed || [];
          return api.fetchJson('/api/settings/seats').then(function (d) { var open = S.sp.open; S.seats = d; S.sp = pageSeats(d); S.sp.open = open; drawSeats();
            return 'Saved at ' + a.data.Saved + '. ' + (ch.length ? 'Changed: ' + ch.join('; ') + '. ' : '') + 'It applies from the next run on.'; });
        });
      }

      // ---------- Your AI ----------
      var aiCols = el('div', 'sx-aicols'); views.ai.appendChild(aiCols);
      var seatUi = {};
      function seatCard(x, title, sub, subFull, allowNone) {
        var col = el('div', 'sx-aicol'); col.id = 'sx-ai-' + x;
        col.appendChild(el('h2', 'sx-aititle', title)); col.appendChild(sline('p', 'sx-note', sub, subFull));
        var kinds = (allowNone ? [{ value: 'none', text: 'Nobody' }] : []).concat([
          { value: 'claude-login', text: 'Claude login', tip: 'Claude, through the Claude tool signed in on this PC. No key. Counts toward your Claude plan.' },
          { value: 'anthropic', text: 'Claude key', tip: 'Claude with an Anthropic API key, billed by use.' },
          { value: 'other', text: 'Another AI', tip: 'OpenAI, Google Gemini, a free model on this PC, or any service that speaks the same format.' }]);
        var u = {};
        u.kind = ui.segmented(kinds, { value: null, fill: true, label: title + ': which AI', onChange: function (v) { S.ap[x].Kind = v; markDirty('ai'); drawSeatCard(x); } }); u.kind.root.id = 'sx-kind-' + x;
        col.appendChild(u.kind.root);
        u.other = el('div', 'sx-other');
        u.svc = ui.segmented(S.ai.Presets.map(function (p) { return { value: p.Value, text: p.Text }; }), { value: null, fill: true, label: title + ': which service', onChange: function (v) {
          var p = S.ai.Presets.filter(function (q) { return q.Value === v; })[0]; S.ap[x].Service = v; if (p && p.Base) { S.ap[x].Base = p.Base; u.base.set(p.Base); } markDirty('ai'); } });
        u.svc.root.id = 'sx-svc-' + x;
        u.base = ui.textField({ label: 'Address', maxLength: 200, onInput: function (v) { S.ap[x].Base = v; markDirty('ai'); } }); u.base.input.id = 'sx-base-' + x; ui.tip(u.base.input, 'Where the service answers. Filled in for you when you pick one above.');
        u.model = ui.textField({ label: 'Model name', maxLength: 80, onInput: function (v) { S.ap[x].Model = v; markDirty('ai'); } }); u.model.input.id = 'sx-model-' + x; ui.tip(u.model.input, 'The model, written exactly as the service lists it. It must be one that can look at pictures, because Clip Studio sends frames from your video.');
        [u.svc.root, u.base.root, u.model.root].forEach(function (c) { u.other.appendChild(c); }); col.appendChild(u.other);
        u.keyPanel = el('div', 'sx-keypanel');
        // the key (engine list item 20, J2 11-29): sent once to /api/settings/key-save and kept where this machine keeps keys (Settings-Model.ps1's one store); the page
        // never holds it after the answer (the field is emptied) and the server never sends it back. Remove is the two-press delete.
        u.keyLabel = el('p', 'ui-sub'); u.key = ui.textField({ type: 'password', ariaLabel: title + ': key', maxLength: 400 }); u.key.input.id = 'sx-key-' + x; u.key.input.autocomplete = 'off'; u.key.input.spellcheck = false;
        u.keySave = ui.button('Save key', { tip: 'Paste the key here and press Save key. It is kept where this computer keeps keys, never in a file of the app.', onClick: function () { saveKey(x); } }); u.keySave.id = 'sx-keysave-' + x;
        u.keyRemove = ui.confirmButton('Remove', { ask: 'Press again to remove the saved key.', tip: 'Removes the saved key from this computer.', onConfirm: function () { removeKey(x); } }); u.keyRemove.button.id = 'sx-keyremove-' + x;
        u.keyNot = el('p', { cls: 'sx-note', id: 'sx-keysaid-' + x });
        [u.keyLabel, el('div', 'sx-keyrow', [u.key.root, u.keySave, u.keyRemove.root]), u.keyNot].forEach(function (c) { u.keyPanel.appendChild(c); }); col.appendChild(u.keyPanel);
        u.status = el('p', { cls: 'sx-note sx-aistatus', id: 'sx-aistatus-' + x });
        u.test = ui.button('Test this AI', { tip: 'Sends one short question and shows whether an answer came back.', onClick: function () { testSeat(x); } }); u.test.id = 'sx-test-' + x;
        col.appendChild(el('div', 'sx-testrow', [u.status, u.test]));
        seatUi[x] = u; return col;
      }
      function keyName(x) { return S.ap[x].Kind === 'anthropic' ? 'ANTHROPIC_API_KEY' : (x === 'P' ? 'CLIPSTUDIO_PILOT_KEY' : 'CLIPSTUDIO_COPILOT_KEY'); }
      function keySay(x, t, kind) { var e = seatUi[x].keyNot; e.textContent = t || ''; e.classList.toggle('bad', kind === 'bad'); }
      function keyDone(x, a) { S.ai.KeySaved[keyName(x)] = !!a.data.Saved; drawSeatCard(x); keySay(x, a.data.Said); }
      function saveKey(x) {
        var u = seatUi[x], k = String(u.key.input.value).trim();
        if (!k) { keySay(x, 'Paste the key first.', 'bad'); return; }
        u.keySave.disabled = true;
        api.postJson('/api/settings/key-save', { name: keyName(x), key: k }).then(function (a) { u.key.input.value = ''; u.keySave.disabled = false; keyDone(x, a); },
          function (e) { u.key.input.value = ''; u.keySave.disabled = false; keySay(x, String(e.message), 'bad'); });
        k = '';
      }
      function removeKey(x) { api.postJson('/api/settings/key-remove', { name: keyName(x) }).then(function (a) { keyDone(x, a); }, function (e) { keySay(x, String(e.message), 'bad'); }); }
      // COPIED FROM Clip-Ai.ps1:150-159 (Show-Seat): which parts show for the kind chosen
      function drawSeatCard(x) {
        var u = seatUi[x], a = S.ap[x], k = a.Kind;
        u.kind.set(k); u.svc.set(a.Service); u.base.set(a.Base); u.model.set(a.Model);
        u.other.hidden = k !== 'other'; u.keyPanel.hidden = !(k === 'anthropic' || k === 'other');
        var have = !!S.ai.KeySaved[keyName(x)];
        u.keyLabel.textContent = k === 'anthropic' ? 'Anthropic API key ' + (have ? '(one is saved)' : '(none saved yet)') : 'Key ' + (have ? '(one is saved)' : '(none saved; a model on this PC needs none)');
        var can = !S.ai.KeyStore || S.ai.KeyStore.Can !== false;
        u.key.input.disabled = !can; u.keySave.disabled = !can; u.keyRemove.button.disabled = !can || !have;
        if (!can) { keySay(x, S.ai.KeyStore.Said || 'Keys cannot be kept on this computer.'); }
        u.test.disabled = k === 'none';
        if (x === 'C') { roleRow.classList.toggle('sx-off', k === 'none'); role.buttons.forEach(function (b) { b.disabled = k === 'none'; }); }
        var rn = S.ap.role === 'check' ? 'The second AI reads every answer again and corrects it if it is clearly wrong. Slower: both AIs work every time.' : 'The second AI only helps when the main one cannot answer: signed out, out of usage, or offline.';
        var s = shortText(rn); roleNote.textContent = s.text; ui.tip(roleNote, rn);
      }
      var roleRow, role, roleNote, loginRows, loginFound, loginSaidEl, loginFolder;
      function buildAi() {
        ui.clear(aiCols); ui.clear(views.ai); views.ai.appendChild(aiCols);
        aiCols.appendChild(seatCard('P', 'Main AI', 'Does the work: finds moments, plans edits, writes headlines.', 'Does the work: finds the best moments, plans the edit, writes headlines and chats with you.', false));
        aiCols.appendChild(seatCard('C', 'Second AI', 'A different AI as a backup. Leave it empty to use one.', 'A different AI that backs up or checks the main one. Leave it empty to use only one AI.', true));
        var under = el('div', 'sx-aiunder'); views.ai.appendChild(under);
        var free = ui.fold('What still needs the Claude login on this PC', function () { }, { open: false });
        free.body.appendChild(sline('p', 'sx-note', 'AI free hand still needs the Claude login on this PC.', 'One thing still needs Claude through the login on this PC, whichever AI you choose here: AI free hand. Everything else follows your AI and your second AI. Which stage of a clip the AI works is chosen under Who does what.'));
        under.appendChild(el('div', 'sx-aicol', [free.root]));
        roleRow = el('div', 'sx-aicol sx-role');
        roleRow.appendChild(ui.sectionLabel('What the second AI does'));
        role = ui.segmented([{ value: 'backup', text: 'Takes over if the main AI fails' }, { value: 'check', text: 'Checks the main AI\'s work' }], { value: S.ap.role, fill: true, label: 'What the second AI does', onChange: function (v) { S.ap.role = v; markDirty('ai'); drawSeatCard('C'); } });
        role.root.id = 'sx-role'; roleRow.appendChild(role.root); roleNote = el('p', 'sx-note'); roleRow.appendChild(roleNote); under.appendChild(roleRow);
        views.ai.appendChild(el('div', 'ui-rule'));
        var lg = el('div', { cls: 'sx-logins', id: 'sx-logins' }); views.ai.appendChild(lg);
        lg.appendChild(el('h2', 'sx-aititle', 'Claude logins'));
        var how = ui.fold('How the logins are tried', function () { }, { open: false });
        how.body.appendChild(sline('p', 'sx-note', 'Each call goes to the first login that is on.', 'Every call to Claude goes to the first login here that is on. When its answer says it is out of usage, it rests until its reset time and the same call goes to the next one. Any other failure is never sent twice.'));
        lg.appendChild(how.root);
        loginRows = el('div', { cls: 'sx-loginrows', id: 'sx-login-rows' }); lg.appendChild(loginRows);
        var foundRow = el('div', 'sx-foundrow'); foundRow.appendChild(el('span', 'ui-sub', 'Sign-ins on this PC')); loginFound = el('div', { cls: 'sx-found', id: 'sx-login-found' }); foundRow.appendChild(loginFound); lg.appendChild(foundRow);
        loginFolder = ui.textField({ label: 'Another folder', maxLength: 400 }); loginFolder.input.id = 'sx-login-folder'; ui.tip(loginFolder.input, 'The folder that holds a Claude sign-in, for one the app did not find.');
        var addF = ui.button('Add this folder', { icon: 'plus', onClick: function () { var f = String(loginFolder.get()).trim(); if (!f) { loginSay('Type the folder that holds the sign-in first.'); return; } addLogin(f, true); } }); addF.id = 'sx-login-addfolder';
        lg.appendChild(el('div', 'sx-folderrow', [loginFolder.root, addF]));
        loginSaidEl = el('p', { cls: 'sx-note', id: 'sx-login-said' }); lg.appendChild(loginSaidEl);
        var add = ui.fold('How to add another sign-in', function () { }, { open: false });
        add.body.appendChild(sline('p', 'sx-note', 'Adding another Claude sign-in is a one-time setup on this PC.', 'Adding another Claude sign-in is a one-time setup on this PC; ask for help with it.'));
        add.body.appendChild(sline('p', 'sx-note', 'Signing in is yours to do, in a terminal.', 'Signing in is yours to do, in a terminal: run  set CLAUDE_CONFIG_DIR=<the login\'s folder>  then  claude, then type /login. The usual sign-in needs no set line. Check sign-in asks the Claude tool about that one login, only when you press it.'));
        lg.appendChild(add.root);
        drawSeatCard('P'); drawSeatCard('C'); drawLogins();
      }
      function loginSay(t) { var s = shortText(t); loginSaidEl.textContent = s.text; if (s.tip) { ui.tip(loginSaidEl, s.tip); } }
      var NTH = ['first', 'second', 'third', 'fourth', 'fifth', 'sixth'];
      // COPIED FROM Clip-Ai.ps1:248-296 (Show-Logins): one row per login, in the order they are asked
      function drawLogins() {
        ui.clear(loginRows); var L = S.ai.Logins, n = L.length;
        if (!n) { loginRows.appendChild(ui.emptyLine('No Claude logins on the list yet.')); }
        L.forEach(function (s, i) {
          var row = el('div', 'sx-login'); row.dataset.key = s.Key;
          var sw = mySwitch(s.Name + ' is asked', s.On, function (v) { loginChange({ key: s.Key, op: 'on', on: v }); }, 'On: this login is asked, in its turn. Off: it is left alone.'); row.appendChild(sw);
          var name = ui.textField({ maxLength: 40, ariaLabel: 'The name of this login', value: s.Name }); ui.tip(name.input, 'The name you give this login. It is how the history and the run name it.');
          name.input.addEventListener('blur', function () { var v = String(name.get()).trim(); if (!v || v === s.Name) { name.set(s.Name); return; } loginChange({ key: s.Key, op: 'name', name: v }); });
          row.appendChild(name.root);
          var mid = el('div', 'sx-loginmid'); var topLine = el('div', 'sx-logintop');
          topLine.appendChild(ui.chip(s.Said, s.State === 'missing' ? 'bad' : ''));
          topLine.appendChild(el('span', 'ui-sub', (i === 0 ? 'Asked first. ' : 'Asked ' + NTH[Math.min(i, 5)] + '. ') + s.UsedSaid + '.'));
          mid.appendChild(topLine); var wh = el('span', 'sx-where', s.Where); ui.tip(wh, s.Where); mid.appendChild(wh);
          var line = S.loginSaid[s.Key] || (s.State === 'out' && s.OutSaid ? 'The Claude tool said: ' + s.OutSaid : '');
          if (line) { mid.appendChild(sline('p', 'sx-note', line)); }
          row.appendChild(mid);
          var btns = el('div', 'sx-loginbtns');
          var up = ui.button('Sooner', { size: 'small', tip: 'Ask this one sooner', onClick: function () { loginChange({ key: s.Key, op: 'move', by: -1 }); } }); up.disabled = i === 0;
          var dn = ui.button('Later', { size: 'small', tip: 'Ask this one later', onClick: function () { loginChange({ key: s.Key, op: 'move', by: 1 }); } }); dn.disabled = i === n - 1;
          var chk = ui.button('Check sign-in', { size: 'small', icon: 'check', tip: 'Asks the Claude tool whether this one login is signed in. Only when you press it.', onClick: function () { checkSignIn(s); } });
          var rm = ui.confirmButton('Remove', { size: 'small', ask: 'Press again to take it off the list.', tip: 'Takes this login off the list. Its sign-in on this PC is left as it is.', onConfirm: function () { loginChange({ key: s.Key, op: 'remove' }); } });
          [up, dn, chk, rm].forEach(function (b) { btns.appendChild(b); }); row.appendChild(btns);
          loginRows.appendChild(row);
        });
        ui.clear(loginFound);
        if (!S.ai.Found.length) { loginFound.appendChild(ui.emptyLine('Every sign-in found here is in the list.')); }
        S.ai.Found.forEach(function (f) { var b = ui.button('Add ' + f.Name, { icon: 'plus', size: 'small', tip: (f.Usual ? 'The usual sign-in' : f.Folder) + '. Only whether a sign-in is there was looked at.', onClick: function () { addLogin(f.Folder, false); } }); loginFound.appendChild(b); });
      }
      function reloadLogins() { return api.fetchJson('/api/settings/ai').then(function (d) { S.ai.Logins = d.Logins; S.ai.Found = d.Found; S.ai.KeySaved = d.KeySaved; drawLogins(); }); }
      function loginChange(body) { api.postJson('/api/settings/logins-change', body).then(function (a) { if (a.data && a.data.Said) { loginSay(a.data.Said); } reloadLogins(); }, function (e) { loginSay(String(e.message)); reloadLogins(); }); }
      function addLogin(folder, fromField) { api.postJson('/api/settings/logins-add', { folder: folder }).then(function (a) { loginSay(a.data.Said); if (fromField) { loginFolder.set(''); } reloadLogins(); }, function (e) { loginSay(String(e.message)); }); }
      function checkSignIn(s) {
        loginSay('Asking the Claude tool about ' + s.Name + '...');
        api.startJob('/api/settings/logins-check', { key: s.Key }, function (j) {
          if (j.State === 'running' || j.State === 'unknown') { return; }
          S.loginSaid[s.Key] = j.Result && j.Result.Said ? j.Result.Said : 'The check did not finish.'; loginSay(''); reloadLogins();
        }, 700).catch(function (e) { loginSay(String(e.message)); });
      }
      function testSeat(x) {
        var a = S.ap[x], u = seatUi[x];
        if (a.Kind === 'other' && (!String(a.Base).trim() || !String(a.Model).trim())) { u.status.textContent = 'Fill in the address and the model name first.'; return; }
        u.status.textContent = 'Asking it one short question...'; u.test.disabled = true;
        api.startJob('/api/settings/ai-test', { which: x, seat: { kind: a.Kind, base: String(a.Base || ''), model: String(a.Model || '') } }, function (j) {
          if (j.State === 'running' || j.State === 'unknown') { return; }
          u.test.disabled = false; var t = j.Result && j.Result.Said ? j.Result.Said : 'No answer: the test did not finish.'; var s = shortText(t); u.status.textContent = s.text; ui.tip(u.status, t);
        }, 700).catch(function (e) { u.test.disabled = false; u.status.textContent = String(e.message); });
      }
      function loadAi() {
        return api.fetchJson('/api/settings/ai').then(function (d) {
          S.ai = d; S.ap = { P: { Kind: d.Pilot.Kind, Base: d.Pilot.Base, Model: d.Pilot.Model, Service: d.Pilot.Service }, C: { Kind: d.Copilot.Kind, Base: d.Copilot.Base, Model: d.Copilot.Model, Service: d.Copilot.Service }, role: d.Role };
          setClean('ai'); buildAi();
        }, function (e) { say(String(e.message), 'bad'); });
      }
      function saveAi() {
        var seat = function (a) { return { kind: a.Kind, base: String(a.Base || ''), model: String(a.Model || '') }; };
        return api.postJson('/api/settings/ai-save', { pilot: seat(S.ap.P), copilot: seat(S.ap.C), role: S.ap.role }).then(function (a) { setClean('ai'); return a.data.Said; });
      }

      // ---------- SAVE: every part changed on the page, and the part on view ----------
      function saveAll() {
        var parts = [];
        if (S.st && (S.dirty.settings || FORM_VIEWS[S.view])) { parts.push(saveSettings); }
        if (S.sp && (S.dirty.seats || S.view === 'seats')) { parts.push(saveSeats); }
        if (S.ap && (S.dirty.ai || S.view === 'ai')) { parts.push(saveAi); }
        var said = [];
        var chain = parts.reduce(function (p, f) { return p.then(function () { return f().then(function (t) { said.push(t); }); }); }, Promise.resolve());
        return chain.then(function () { save.setText('Saved'); var t = said.join(' '); var s = shortText(t, 24); status.set(s.text); ui.tip(status.root, t); S.said[S.view] = { t: s.text, kind: '' }; },
          function (e) { say(String(e.message), 'bad'); });
      }
      self._saveIfChanged = function () { if (S.dirty.settings || S.dirty.seats || S.dirty.ai) { saveAll(); } };      // leaving the page keeps what was changed (today's Leave-Page)
      self._load = function (params) {
        var p = (S.dirty.settings || !S.data) ? Promise.resolve() : null;
        var first = !S.data;
        var go = (S.dirty.settings && S.data) ? Promise.resolve() : loadSettings();
        loadLooks();      // the three dials, as saved now (another window may have changed them)
        return go.then(function () {
          if (!S.dirty.seats && S.seats) { loadSeats(); }
          if (!S.dirty.ai && S.ai) { loadAi(); }
          showView(params && params.view ? params.view : (first ? 'clips' : S.view));
          if (params && params.view === 'seats' && params.seat) {
            S.wantSeat = String(params.seat);
            if (S.sp && S.dirty.seats) { applySeat(); drawSeatMarks(); drawBrief(); }      // no reload is coming: choose now
          }
          if (first || !pv.info) { startPreview(); }
          return p;
        }, function (e) { say(String(e.message), 'bad'); });
      };
      self._leave = function () { if (pv.watch) { /* the preview keeps running; its answer is read on the next visit */ } self._saveIfChanged(); };
    },
    enter: function (params) { return this._load(params || {}); },
    leave: function () { this._leave(); },
    menuStop: function () { return null; }
  });
})();
