// The Library page, both of today's views behind one switch (Clip-Home.ps1 LibAll / LibFinished): All clips (Library-Page.ps1) and Finished (Clip-Library.ps1).
// Every word and number of data comes from Routes\library.ps1; the page only formats times and dates (one format: "Sat 28 Nov, 9:36 am") and shortens shown text to
// 12 words with the full sentence in the tooltip (the audit, ruling 17). Text is only ever set with textContent; elements only with createElement.
// The page key 'library' is today's Finished. enter(params): { view: 'all' | 'finished' | 'last' } ('last' = the view remembered, All clips the first time, as today; the
// menu's Library row sends it, and the old 'records' key arrives as 'all'); { clip } chooses that finished clip and shows Finished. Records he reads (the check's words, why a
// clip was picked, its story, what a job did, a clip's name) are shown whole and wrapped; only labels and help are short, with the full sentence as the tooltip.
(function () {
  'use strict';
  var DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  var MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  // A local time from the route ('yyyy-MM-ddTHH:mm:ss') as "Sat 28 Nov, 9:36 am": the whole time, never cut (today's All clips column showed "9:36 A").
  function parseLocal(s) { var m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})$/.exec(s || ''); return m ? new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]) : null; }
  function fmtWhen(s) {
    var d = parseLocal(s); if (!d) { return ''; }
    var h = d.getHours(), mm = d.getMinutes();
    return DAYS[d.getDay()] + ' ' + d.getDate() + ' ' + MONTHS[d.getMonth()] + ', ' + (h % 12 || 12) + ':' + (mm < 10 ? '0' : '') + mm + ' ' + (h < 12 ? 'am' : 'pm');
  }
  // A time in the recording ("0:09:32") as m:ss ("9:32"), h:mm:ss past the hour (the audit, ruling 20)
  function fmtAt(at) { var p = String(at || '').split(':'); if (p.length === 3) { return +p[0] === 0 ? (+p[1]) + ':' + p[2] : (+p[0]) + ':' + p[1] + ':' + p[2]; } return at || ''; }
  // A clip's name: its headline; with none, the song's name and where it is in the recording (the audit, ruling 7: never "Clip 5 (no headline yet)")
  function clipName(c) {
    if (c.Title) { return c.Title; }
    if (c.Shown) { return c.Shown; }      // the engine's one rule (Get-ClipShownName): the song and its time, else its place in the recording
    var at = fmtAt(c.At);
    if (c.SongTitle) { return c.SongTitle + (at ? ', at ' + at : ''); }
    return at ? 'At ' + at + ' in the recording' : 'A clip with no headline';
  }
  function recName(rec, when) { var w = fmtWhen(when); return w ? w + ' stream' : (rec ? rec + ' stream' : ''); }
  // The engine still writes the audit's slogans into some lines (Common.ps1 Get-ClipCheckMark, Stages.ps1 Get-ClipPostGate): said once, not repeated (ruling 14)
  function unslogan(t) { return String(t || '').replace(/\s*Nobody has listened\.?/g, '').replace(/\s*You post, not the app\.?/g, '').trim(); }
  function shortText(t, n) { t = String(t || '').trim(); var w = t.split(/\s+/); n = n || 12; if (w.length <= n) { return { text: t, full: '' }; } return { text: w.slice(0, n).join(' ') + '...', full: t }; }

  ClipStudio.registerPage('library', {
    mount: function (root, api) {
      root.setAttribute('data-fluid', 'beside');      // a fluid page: it takes the width #content.fill gives it, and starts right of the open menu (app.css)
      var ui = api.ui, el = api.el;
      var S = { view: 'finished', lastView: 'all', entered: false,
        fin: { filter: 'all', data: null, rel: null, sig: '', clipSig: '', mode: 'info', anyway: null, change: null, chat: null, resolve: null, hint: null, chatLines: [], extra: [] },
        all: { stage: 'all', rec: 'all', data: null, key: null, sig: '', typed: {} }, poll: 0 };
      function $(id) { return document.getElementById(id); }
      function label(text, tip) { return ui.sectionLabel(text, tip ? { tip: tip } : null); }
      function sub(text, cls) { return el('div', 'ui-sub' + (cls ? ' ' + cls : ''), String(text || '').trim()); }      // a record line: whole, wrapped
      // A watch column's picture is as big as its column allows: at most maxW x maxH (today's 400 x 630 and 340 x 444), the tall clip's picture 9:16 inside it, the transport under it.
      function fitWatch(col, block, tr, maxW, maxH) {
        function fit() {
          if (!col.clientHeight || !col.clientWidth) { return; }
          var top = block.root.getBoundingClientRect().top - col.getBoundingClientRect().top;
          var h = Math.max(200, Math.min(maxH, col.clientHeight - top - tr.root.offsetHeight - 12)), w = Math.min(maxW, col.clientWidth), pw = Math.min(w, Math.round(h * 9 / 16));
          block.root.style.width = w + 'px'; block.root.style.height = h + 'px'; block.picture.style.width = pw + 'px'; block.picture.style.left = ((w - pw) / 2) + 'px';
        }
        if (window.ResizeObserver) { new ResizeObserver(function () { requestAnimationFrame(fit); }).observe(col); }      // a frame later: no resize inside the observer's own callback
      }
      function errText(e) { return api.say(e); }      // the shell's one rule: the server's words or a plain sentence, never a raw error

      // ---------- the switch between the two views (drawn once, above either, as today) ----------
      var viewTabs = ui.tabs([
        { value: 'all', text: 'All clips', tip: 'Every clip at every stage, with how it did once posted.' },
        { value: 'finished', text: 'Finished', tip: 'Watch the finished clips, then save, send to CapCut or delete.' }
      ], { value: 'finished', label: 'Library view', onChange: function (v) { setView(v); } });
      viewTabs.root.id = 'lb-views'; root.appendChild(viewTabs.root);
      var allBox = el('div', { id: 'lb-all', cls: 'lb-view' }); var finBox = el('div', { id: 'lb-fin', cls: 'lb-view' });
      root.appendChild(allBox); root.appendChild(finBox);

      // =====================================================================================================================
      // Finished (Clip-Library.ps1)
      // =====================================================================================================================
      var F = S.fin;
      var binWord = 'the bin';      // the machine's word for where a delete goes: the server sends it as Bin; until it does, today's word
      var delTip = function () { return 'Sends this file to ' + binWord + '. The found clip it was made from is kept.'; };
      var fList = el('div', { id: 'lb-fin-list', cls: 'lb-col' });
      var fHead = el('div', 'lb-head'); var fFig = el('span', { id: 'lb-fin-count', cls: 'lb-fig' }); var fFigSub = el('span', { id: 'lb-fin-sub', cls: 'lb-figsub' });
      fHead.appendChild(fFig); fHead.appendChild(fFigSub); fList.appendChild(fHead);
      var fFilter = ui.segmented([
        { value: 'all', text: 'All' },
        { value: 'new', text: 'To review', tip: 'The finished clips not yet saved as ready to post.' },
        { value: 'saved', text: 'In Post', tip: 'The finished clips saved as ready to post.' }
      ], { value: 'all', label: 'Which finished clips', onChange: function (v) { F.filter = v; loadFinished(null, true); } });
      fFilter.root.id = 'lb-fin-filter'; fList.appendChild(fFilter.root);
      var fScroll = el('div', { id: 'lb-cards-scroll', cls: 'ui-scroll' });
      var cards = ui.cardList({ label: 'Finished clips', onPick: function (it) { pickFinished(it.data.Rel); } }); cards.root.id = 'lb-cards';
      var fEmpty = el('p', { id: 'lb-fin-empty', cls: 'lb-empty' }); fEmpty.hidden = true;
      fScroll.appendChild(fEmpty); fScroll.appendChild(cards.root); fList.appendChild(fScroll);
      finBox.appendChild(fList); finBox.appendChild(el('div', { cls: 'lb-vrule lb-vrule-1', attrs: { 'aria-hidden': 'true' } }));

      var fWatch = el('div', { id: 'lb-fin-watch', cls: 'lb-col' });
      var fWatchHead = label('Watch'); fWatchHead.id = 'lb-watch-head'; fWatch.appendChild(fWatchHead);
      var fBlock = ui.videoBlock({ width: 400, height: 630, pictureWidth: 354, onPlay: markSeen, onError: function () { fNote('This video cannot play here. Use Show file under More.', 'This video cannot be played here. Use Show file, under More, instead.'); } });
      fBlock.root.id = 'lb-fin-video'; fBlock.video.id = 'lb-fin-media'; fWatch.appendChild(fBlock.root);
      var fTr = ui.transport(fBlock); fTr.root.id = 'lb-fin-transport'; fTr.button.id = 'lb-fin-play'; fWatch.appendChild(fTr.root);
      fitWatch(fWatch, fBlock, fTr, 400, 630);
      finBox.appendChild(fWatch); finBox.appendChild(el('div', { cls: 'lb-vrule lb-vrule-2', attrs: { 'aria-hidden': 'true' } }));
      function fNote(text, full) { var n = fBlock.note; n.textContent = text; if (full) { ui.tip(n, full); } else { n.removeAttribute('title'); } n.hidden = !text; }

      var fInsp = el('div', { id: 'lb-fin-insp', cls: 'lb-col' });
      var iHead = el('div', 'lb-insp-head'); iHead.appendChild(label('This clip'));
      var modeTabs = ui.tabs([
        { value: 'info', text: 'Info' },
        { value: 'checks', text: 'Checks', tip: 'What the check said about this finished clip.' },
        { value: 'changes', text: 'Changes', tip: 'Ask for a change to this clip, or talk it through with Claude.' }
      ], { value: 'info', label: 'About this clip', onChange: function (v) { setMode(v); } });
      modeTabs.root.id = 'lb-modes'; iHead.appendChild(modeTabs.root); fInsp.appendChild(iHead);

      // Info
      var pInfo = el('div', { id: 'lb-info', cls: 'lb-panel' });
      var iTitle = el('div', { id: 'lb-title', cls: 'lb-title' }); var iNoHead = el('div', { id: 'lb-nohead', cls: 'ui-sub', text: 'No headline yet' });
      var iKind = el('div', { id: 'lb-kind', cls: 'lb-lines' }); var iCheckLine = el('div', { id: 'lb-checkline', cls: 'lb-bad', text: 'Needs a look before posting. See Checks.' });
      pInfo.appendChild(iTitle); pInfo.appendChild(iNoHead); pInfo.appendChild(iKind); pInfo.appendChild(iCheckLine);
      var whyBody = null;
      var whyFold = ui.fold('Why?', function (b) { whyBody = b; drawWhy(); }, { tip: 'Why this clip was picked, its structure and its story.' }); whyFold.root.id = 'lb-why'; pInfo.appendChild(whyFold.root);
      var howB = ui.button('How it was made', { tip: 'Opens this clip\'s history on the Stages page: every stage, and who decided what.', onClick: howMade }); howB.id = 'lb-how'; pInfo.appendChild(howB);
      fInsp.appendChild(pInfo);
      // Checks
      var pChecks = el('div', { id: 'lb-checks', cls: 'lb-panel' }); pChecks.hidden = true;
      var cHead = el('div', { id: 'lb-check-head', cls: 'lb-title-s' }); var cText = el('div', { id: 'lb-check-text', cls: 'lb-lines' });
      pChecks.appendChild(cHead); pChecks.appendChild(cText); fInsp.appendChild(pChecks);
      // Changes
      var pChanges = el('div', { id: 'lb-changes', cls: 'lb-panel' }); pChanges.hidden = true;
      pChanges.appendChild(label('Ask for changes'));
      var askBox = ui.textField({ multiline: true, rows: 2, maxLength: 8000, ariaLabel: 'What you want changed' }); askBox.root.id = 'lb-ask'; askBox.input.id = 'lb-ask-input';
      ui.tip(askBox.input, 'Say what you want changed, then press Make the change.'); pChanges.appendChild(askBox.root);
      var hintBody = null; var hintFold = ui.fold('What can I say?', function (b) { hintBody = b; drawHint(); }); hintFold.root.id = 'lb-hint'; pChanges.appendChild(hintFold.root);
      var askRow = el('div', 'lb-row');
      var askB = ui.button('Make the change', { tip: 'Makes this clip again with your change. The version it replaces is kept so you can undo.', onClick: function () { startChange(askBox.get(), false, false); } }); askB.id = 'lb-ask-go';
      var undoB = ui.button('Undo', { tip: 'Go back to the version from before the last change.', onClick: function () { startChange('', true, false); } }); undoB.id = 'lb-undo';
      askRow.appendChild(askB); askRow.appendChild(undoB); pChanges.appendChild(askRow);
      pChanges.appendChild(label('Or talk it through'));
      var chatLog = el('div', { id: 'lb-chat-log', cls: 'ui-scroll', attrs: { 'aria-live': 'polite' } }); pChanges.appendChild(chatLog);
      var chatRow = el('div', 'lb-row');
      var chatBox = ui.textField({ maxLength: 600, ariaLabel: 'Ask about this clip' }); chatBox.root.id = 'lb-chat'; chatBox.input.id = 'lb-chat-input';
      ui.tip(chatBox.input, 'Ask about this clip, then press Enter. Claude can make edits itself, and you can undo them. It explains zooms, sounds and music for CapCut. It sees the settings, what is said and six frames, not the video. Answers take up to a minute.');
      chatBox.input.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); startChat(); } });
      var sendB = ui.button('Send', { onClick: startChat }); sendB.id = 'lb-chat-send';
      var clearB = ui.button('Clear', { tip: 'Forget this chat and start over for this clip.', onClick: clearChat }); clearB.id = 'lb-chat-clear';
      chatRow.appendChild(chatBox.root); chatRow.appendChild(sendB); chatRow.appendChild(clearB); pChanges.appendChild(chatRow);
      fInsp.appendChild(pChanges);

      // the one gold action, then everything used less, one click deeper (as today)
      var readyB = ui.mainButton('Ready to post', { tip: 'Sends this clip to the Post tab, named after its headline.', onClick: readyToPost }); readyB.id = 'lb-ready'; fInsp.appendChild(readyB);
      var moreFold = ui.fold('More', buildMore, { tip: 'Send to CapCut, show the file, edit, delete, open in Resolve, bring notes in.' }); moreFold.root.id = 'lb-more'; fInsp.appendChild(moreFold.root);
      var fStatus = ui.statusLine(); fStatus.root.id = 'lb-fin-status'; fInsp.appendChild(fStatus.root);
      finBox.appendChild(fInsp);
      var moreB = {}; var tlBox = null;
      function buildMore(body) {
        var r1 = el('div', 'lb-row');
        moreB.capcut = ui.button('Send to CapCut', { tip: 'Open this exact clip in CapCut, with its captions, socials, zooms and ending already on it.', onClick: sendCapCut });
        moreB.file = ui.button('Show file', { tip: 'Where this clip\'s file is kept.', onClick: showFile });
        r1.appendChild(moreB.capcut); r1.appendChild(moreB.file); body.appendChild(r1);
        var r2 = el('div', 'lb-row');
        moreB.edit = ui.button('Edit clip', { tip: 'Open this clip in the editor: fix caption lines, add sounds, make it start earlier or end later.', onClick: editClip });
        moreB.del = ui.confirmButton('Delete clip', { ask: 'Press again to delete.', tip: delTip(), onConfirm: deleteClip });
        r2.appendChild(moreB.edit); r2.appendChild(moreB.del); body.appendChild(r2);
        moreB.resolve = ui.button('Open in Resolve', { tip: 'Builds this clip as a new timeline in DaVinci Resolve from its record: each piece on the recording, the captions as subtitles, the headline and song card on their own tracks. The slow push-in, the soft seam between two faces and a moving pan are not carried over. If Resolve is not open, it is not started: a timeline file is written to import.', onClick: function () { startResolve('open'); } });
        moreB.notes = ui.button('Bring my notes in', { tip: 'Reads the markers you put on this clip\'s newest timeline in DaVinci Resolve and keeps them as notes on the clip. Resolve must already be open.', onClick: function () { startResolve('notes'); } });
        body.appendChild(moreB.resolve); body.appendChild(moreB.notes);
        tlBox = el('div', { id: 'lb-timelines' }); body.appendChild(tlBox);
        ['capcut', 'file', 'edit', 'resolve', 'notes'].forEach(function (k) { moreB[k].id = 'lb-' + k; }); moreB.del.button.id = 'lb-delete';
        paintButtons(); drawTimelines();
      }

      function cur() { return F.data && F.data.Clip ? F.data.Clip : null; }
      function busyChange() { return !!F.change; }
      function paintButtons() {
        var c = cur(), has = !!c;
        readyB.disabled = !has; fTr.button.disabled = !has; howB.disabled = !has;
        askB.disabled = !has || busyChange(); undoB.disabled = !has || busyChange() || !(c && c.CanUndo);
        sendB.disabled = !has || !!F.chat; clearB.disabled = !has || !!F.chat; chatBox.input.disabled = !has;
        if (moreB.capcut) { moreB.capcut.disabled = !has || busyChange(); moreB.file.disabled = !has; moreB.edit.disabled = !has; moreB.del.button.disabled = !has; moreB.resolve.disabled = !has || busyChange() || !!F.resolve; moreB.notes.disabled = !has || busyChange() || !!F.resolve; }
        readyB.setText(c && F.anyway === c.Rel ? 'Ready to post anyway' : (c ? c.SaveWord : 'Ready to post'));
      }
      function setMode(v) {
        F.mode = v; pInfo.hidden = v !== 'info'; pChecks.hidden = v !== 'checks'; pChanges.hidden = v !== 'changes';
        if (v === 'changes') { loadChat(); loadHint(); }
      }
      function drawCards(d) {
        var items = (d.Clips || []).map(function (c) {
          var chips = [{ text: c.Kind }];
          if (c.CheckMark) { chips.push({ text: c.CheckMark, kind: 'bad' }); }
          if (c.Saved) { chips.push({ text: 'In Post' }); }
          chips.push(c.Seen ? { text: 'Watched', kind: 'lb-faint' } : { text: 'New', kind: 'dot' });
          var tipT = c.Kind + ', from the ' + recName(c.Rec, c.RecWhen) + ', made ' + fmtWhen(c.Made) + '.' + (c.CheckTip ? ' ' + unslogan(c.CheckTip) : '');
          return { title: clipName(c), chips: chips, still: '/media/still?path=' + encodeURIComponent(c.Rel) + '&at=1', wide: c.Wide, tip: tipT, data: c };
        });
        cards.setItems(items);
        var at = -1; items.forEach(function (it, i) { if (d.Clip && it.data.Rel === d.Clip.Rel) { at = i; } });
        if (at >= 0) { cards.choose(at); }
        fFig.textContent = String(d.Shown);
        fFigSub.textContent = 'clip' + (d.Shown !== 1 ? 's' : '') + (d.Unseen ? ', ' + d.Unseen + ' not watched' : '') + ', ' + d.ReadyToPost + ' ready to post';
        ui.tip(fFigSub, 'Ready to post counts the clips saved with Ready to post (the Posted folder), the same count as Recordings and the header.');
        fEmpty.hidden = !!d.Shown;
        fEmpty.textContent = d.Total ? 'Nothing in this view.' : 'No clips made yet. Make one on Found clips.';
        if (!d.Total) { ui.tip(fEmpty, 'No clips made yet. On Found clips, pick a clip and press Make clip. It will appear here.'); } else { fEmpty.removeAttribute('title'); }
      }
      function drawClip(c, newFile) {
        var t = clipName(c || {});
        iTitle.textContent = c ? t : ''; iTitle.title = c ? (c.Title ? c.Title : 'No headline is written for this clip: this is the song\'s name and where it is in the recording.') : '';
        iNoHead.hidden = true;      // never shown: "No headline yet" is filler (W-0591)
        ui.clear(iKind);
        if (c) {
          iKind.appendChild(sub(c.Kind + ', ' + c.Tag + ', ' + c.SizeMb + ' MB'));
          iKind.appendChild(sub(c.Rank !== null && c.Rank !== undefined ? 'Found clip ' + c.Rank + ', at ' + fmtAt(c.At) : 'Found clip at ' + fmtAt(c.At)));
          iKind.appendChild(sub('From the ' + recName(c.Rec, c.RecWhen)));
          iKind.appendChild(sub('Made ' + fmtWhen(c.Made)));
        }
        iCheckLine.hidden = !(c && c.Check && c.Check.Mark); if (c && c.Check && c.Check.Tip) { ui.tip(iCheckLine, unslogan(c.Check.Tip)); }
        cHead.textContent = c ? c.Check.Head : ''; cHead.className = 'lb-title-s' + (c && c.Check.Kind === 'bad' ? ' lb-bad' : '');
        ui.clear(cText); if (c) { unslogan(c.Check.Text).split(/\r?\n/).forEach(function (l) { if (l.trim()) { cText.appendChild(sub(l)); } }); }
        fWatchHead.textContent = c ? 'Watch: ' + c.Kind : 'Watch';
        drawWhy(); drawTimelines(); paintButtons();
        if (!c) { fBlock.load(null); fBlock.picture.hidden = true; fNote('Nothing to watch yet. A made clip plays here.'); return; }
        if (newFile) { fBlock.picture.hidden = false; fNote(''); fBlock.load(c.Rel, '/media/still?path=' + encodeURIComponent(c.Rel) + '&at=1'); }
      }
      // The Info line's stored word stays "payoff" (two files read it back), so it is renamed only here, where it is shown: "payoff at 0:12" reads "key moment at 0:12".
      function keyMoment(t) { return String(t === null || t === undefined ? '' : t).replace(/pay-?off/g, 'key moment').replace(/Pay-?off/g, 'Key moment'); }
      function drawWhy() {
        if (!whyBody) { return; } ui.clear(whyBody); var c = cur(); if (!c) { return; }
        [['Structure', c.Structure], ['Why it was picked', c.Why], ['Story', c.Story]].forEach(function (p) {
          whyBody.appendChild(el('div', 'lb-minor', p[0]));
          keyMoment(p[1]).split(/\r?\n/).forEach(function (l) { if (l.trim()) { whyBody.appendChild(sub(l)); } });
        });
      }
      function drawTimelines() {
        if (!tlBox) { return; } ui.clear(tlBox); var c = cur(); if (!c) { return; }
        var tl = c.Timelines || [];
        if (!tl.length) { tlBox.appendChild(el('div', 'ui-sub', 'No Resolve timeline for this clip yet.')); return; }
        tlBox.appendChild(el('div', 'lb-minor', 'Its Resolve timelines'));
        tl.forEach(function (t) {
          var row = el('div', 'lb-tl'); row.appendChild(el('span', 'lb-tl-name', t.Name));
          row.appendChild(el('span', 'ui-sub', fmtWhen(t.Made) + ', ' + t.Notes + ' note' + (t.Notes !== 1 ? 's' : '') + (t.Imported ? ', in Resolve' : '')));
          ui.tip(row, t.Name + ': made ' + fmtWhen(t.Made) + (t.Via === 'script' ? ' in the open Resolve' : ' as a timeline file') + '.'); tlBox.appendChild(row); if (t.Finish) { var fl = el('div', { cls: 'ui-sub lb-tl-finish' + (t.Finish.Failed ? ' bad' : ''), text: t.Name + ': house finish ' + t.Finish.Word }); ui.tip(fl, t.Finish.Tip); tlBox.appendChild(fl); }
        });
      }
      function drawHint() {
        if (!hintBody) { return; } ui.clear(hintBody);
        if (F.hint === null) { hintBody.appendChild(el('div', 'ui-sub', 'Reading whether Claude is connected...')); return; }
        var full = F.hint ? 'Say it your own way: "make the headline about the cop", "start a bit earlier", "yellow captions". Claude works out the change and the clip is made again.'
          : 'Claude is not connected, so keep it simple: "headline: ...", "re-hook: ...", "yellow captions", "no captions", "shorter", "start 5 seconds earlier", "key moment 2 seconds later", "end sooner". Connect Claude in Settings, under Your AI, to ask in your own words.';
        var d = el('div', 'ui-sub', F.hint ? 'Your own words: "start a bit earlier", "yellow captions".' : 'Keep it simple: "shorter", "yellow captions", "headline: ...".'); ui.tip(d, full); hintBody.appendChild(d);
      }
      function loadHint() { if (F.hint !== null) { return; } api.fetchJson('/api/library/askhint').then(function (h) { F.hint = !!h.Connected; drawHint(); }, function () { F.hint = false; drawHint(); }); }

      // The page asks the route for the list and the chosen clip; a poll every 3 s redraws only what changed (today: every 3 s, Clip-Library.ps1:594)
      function loadFinished(want, force) {
        var rel = want || F.rel || '';
        return api.fetchJson('/api/library/finished?filter=' + encodeURIComponent(F.filter) + '&clip=' + encodeURIComponent(rel)).then(function (d) {
          var sig = JSON.stringify(d.Clips) + '|' + d.ReadyToPost, cs = JSON.stringify(d.Clip);
          var was = F.data && F.data.Clip ? F.data.Clip : null;
          F.data = d;
          if (d.Bin && String(d.Bin) !== binWord) { binWord = String(d.Bin); if (moreB.del) { ui.tip(moreB.del.button, delTip()); } }
          if (force || sig !== F.sig) { F.sig = sig; drawCards(d); }
          if (force || cs !== F.clipSig) {
            F.clipSig = cs;
            var c = d.Clip, newFile = !!c && (!was || was.Rel !== c.Rel || was.Made !== c.Made || fBlock.video.getAttribute('src') === null);
            if (c && (!was || was.Rel !== c.Rel)) { F.anyway = null; fStatus.set(''); if (F.mode === 'changes') { F.chatLines = []; F.extra = []; loadChat(); } }
            F.rel = c ? c.Rel : null;
            if (busyChange()) { newFile = false; }
            drawClip(c, newFile);
          }
          fFilter.set(d.Filter);
          return d;
        }, function (e) { fStatus.set('The finished clips could not be read: ' + errText(e), 'bad'); });
      }
      function pickFinished(rel) { if (rel === F.rel) { return; } fBlock.pause(); F.rel = rel; loadFinished(rel, false); }

      // Playing a clip marks it watched, once (Clip-Library.ps1:318)
      function markSeen() {
        var c = cur(); if (!c || c.Seen) { return; }
        c.Seen = true;
        api.postJson('/api/library/seen', { path: c.Rel }).then(function () { api.refreshShell(); }, function (e) { c.Seen = false; api.toast('Not marked watched: ' + errText(e), { kind: 'bad' }); });
      }
      function readyToPost() {
        var c = cur(); if (!c) { return; }
        var anyway = F.anyway === c.Rel; F.anyway = null;
        fStatus.set('Sending to the Post tab...'); readyB.disabled = true;
        api.postJson('/api/library/ready', { path: c.Rel, anyway: anyway }).then(function (r) {
          fStatus.set(r.data && r.data.Anyway ? 'Sent to the Post tab, on your say.' : 'Sent 1 to the Post tab.', 'good');
          if (r.data && r.data.Anyway) { ui.tip(fStatus.root, 'Sent 1 to the Post tab. It went on your say: it had not passed its check.'); }
          loadFinished(null, true); api.refreshShell();
        }, function (e) {
          var j = null; try { j = JSON.parse(e.message); } catch (x) { j = null; }
          if (e.status === 409 && j && j.Refused) {
            F.anyway = c.Rel; paintButtons();
            fStatus.set('Not sent to Post: ' + (j.Line || 'it did not pass') + '. Press again to post anyway.', 'bad');
            ui.tip(fStatus.root, 'Not sent to the Post tab. ' + unslogan(j.Why) + ' To overrule that, press Ready to post anyway. It is written in the clip\'s history as your call.');
          } else { fStatus.set(errText(e), 'bad'); paintButtons(); }
        });
      }
      function sendCapCut() {
        var c = cur(); if (!c || busyChange()) { return; }
        fStatus.set('Sending this clip to CapCut...');
        api.postJson('/api/library/capcut', { path: c.Rel }).then(function (r) { fStatus.set(String(r.data && r.data.Said || '')); }, function (e) { fStatus.set(errText(e), 'bad'); });
      }
      // Show file: the engine shows the file in its folder (POST /api/library/show: Platform.ps1 Show-ClipFile, Explorer on Windows, the Finder on a Mac) and says what it did.
      function showFile() { var c = cur(); if (!c) { return; } api.postJson('/api/library/show', { path: c.Rel }).then(function (r) { fStatus.set(String(r && r.data && r.data.Said || 'Shown.')); }, function (e) { fStatus.set(errText(e), 'bad'); ui.tip(fStatus.root, 'The file is ' + c.Path); }); }
      function editClip() { var c = cur(); if (!c) { return; } fBlock.pause(); api.navigate('editor', { clip: c.Rel }); }
      function howMade() {
        var c = cur(); if (!c) { return; }
        if (c.Ai) { fStatus.set('The AI editor\'s own cuts keep no stage history yet.'); return; }
        fBlock.pause(); api.navigate('stages', { rec: c.RecDir || c.Rec, clip: c.Rel });
      }
      function deleteClip() {
        var c = cur(); if (!c) { return; }
        fBlock.pause();
        api.postJson('/api/library/delete', { path: c.Rel }).then(function () { fStatus.set('Sent to ' + binWord + '.'); F.rel = null; fBlock.load(null); loadFinished(null, true); api.refreshShell(); },
          function (e) { fStatus.set(errText(e), 'bad'); });
      }
      function startResolve(kind) {
        var c = cur(); if (!c || F.resolve || busyChange()) { return; }
        fStatus.set(kind === 'open' ? 'Building the timeline...' : 'Reading your notes from Resolve...');
        F.resolve = { kind: kind }; paintButtons();
        api.startJob('/api/library/resolve', { path: c.Rel, kind: kind }, function (j) {
          if (j.State === 'running') { return; }
          F.resolve = null; paintButtons();
          var r = j.Result; if (!r) { fStatus.set('It did not finish. The reason is in the activity log.', 'bad'); return; }
          fStatus.set(String(r.said || ''), r.ok ? '' : 'bad');
          loadFinished(null, true);
        }, 1000).then(function (h) { if (F.resolve) { F.resolve.handle = h; } }, function (e) { F.resolve = null; paintButtons(); fStatus.set(errText(e), 'bad'); });
      }

      // ---------- Ask for changes: a job (Change-Clip.ps1), watched until it ends; the video is let go first so the new version can replace it ----------
      function startChange(text, undo, fromChat) {
        var c = cur(); if (!c || busyChange()) { if (fromChat) { addLine('Another change is still being made, so this one was not started. Ask again when it is done.', 'note'); } return false; }
        var ask = String(text || '').trim(); if (!undo && !ask) { fStatus.set('Type what you want changed first.'); return false; }
        var rel = c.Rel; F.change = { rel: rel, undo: undo, fromChat: fromChat };
        fBlock.pause(); fBlock.load(null); fBlock.picture.hidden = true;
        fNote(undo ? 'Going back to the earlier version...' : 'Making the clip again with your change...');
        var direct = !undo && ask.charAt(0) === '{';
        var st = undo ? 'Going back to the earlier version...' : (direct ? 'Making the clip again with the editor\'s settings.' : 'Working out the change, then making the clip again.');
        fStatus.set(st); ui.tip(fStatus.root, st + (undo ? '' : ' This takes a minute or two.')); paintButtons();
        var body = undo ? { path: rel, undo: true } : { path: rel, ask: ask }; if (fromChat) { body.fromChat = true; }
        api.startJob('/api/library/change', body, function (j) {
          if (j.State === 'running') { return; }
          var ch = F.change; F.change = null; var r = j.Result;
          if (ch && ch.fromChat) { /* the server's end step has written the note into the chat; read it (once more a moment later, in case another request ran that step) */ setTimeout(function () { if (F.rel === ch.rel) { F.chatLines = []; loadChat(); } }, 300); setTimeout(function () { if (F.rel === ch.rel && F.mode === 'changes') { loadChat(); } }, 2500); }
          fNote(''); F.clipSig = '';
          loadFinished(ch ? ch.rel : null, true).then(function () {
            if (!r) { fStatus.set('The change did not finish. The reason is in the activity log.', 'bad'); return; }
            var t = String(r.summary || ''); if (r.cannot) { t += ' Part of that is not possible yet. It has been sent to the builder.'; }
            if (r.ok && !(ch && ch.undo)) { askBox.set(''); t += ' Press Undo to go back.'; }
            fStatus.set(t.trim(), r.ok ? '' : 'bad');
          });
        }, 1000).then(function (h) { if (F.change) { F.change.id = h; } }, function (e) { F.change = null; fNote(''); F.clipSig = ''; loadFinished(rel, true); fStatus.set(errText(e), 'bad'); });
        return true;
      }

      // ---------- the chat (Chat-Clip.ps1): the lines the route reads from its file, and the lines of this moment ----------
      function addLine(text, who, apply, applyTip) {
        var acts = [];
        if (apply) {
          var go = ui.button('Make this change', { size: 'small', tip: applyTip || 'Makes the change described above.', onClick: function () { if (startChange(apply, false, true)) { go.disabled = true; addLine('Making that change now. The clip is being made again; this takes a minute or two.', 'note'); } else { fStatus.set('Another change is still being made. Try again when it is done.'); } } });
          acts.push(go);
        }
        var b = ui.chatRow({ who: who === 'user' ? 'you' : who === 'note' ? 'note' : 'ai', text: text, actions: acts });
        chatLog.appendChild(b); chatLog.scrollTop = chatLog.scrollHeight; return b;
      }
      function drawChat() {
        ui.clear(chatLog);
        if (!F.chatLines.length && !F.extra.length) { var n = addLine('Ask about this clip. Try "start 5 seconds earlier".', 'note'); ui.tip(n, 'Ask about this clip, or tell Claude to change it. Try "start 5 seconds earlier".'); }
        F.chatLines.forEach(function (l) { addLine(l.Text, l.Who, l.Apply, l.ApplyTip); });
        F.extra.forEach(function (l) { addLine(l.text, l.who); });
        if (F.chat && F.chat.rel === F.rel) { addLine(F.chat.text, 'user'); addLine('Claude is thinking...', 'note'); }
      }
      function loadChat() {
        var c = cur(); if (!c) { ui.clear(chatLog); return; }
        api.fetchJson('/api/library/chat?path=' + encodeURIComponent(c.Rel)).then(function (d) { if (F.rel !== c.Rel) { return; } F.chatLines = d.Lines || []; drawChat(); paintButtons(); }, function (e) { fStatus.set(errText(e), 'bad'); });
      }
      function startChat() {
        var c = cur(); if (!c || F.chat) { return; }
        var text = chatBox.get().trim(); if (!text) { return; }
        F.chat = { rel: c.Rel, text: text }; F.extra = []; chatBox.set(''); paintButtons(); drawChat();
        api.startJob('/api/library/chat', { path: c.Rel, text: text }, function (j) {
          if (j.State === 'running') { return; }
          var ch = F.chat; F.chat = null; var r = j.Result; paintButtons();
          if (!ch || F.rel !== ch.rel) { return; }
          api.fetchJson('/api/library/chat?path=' + encodeURIComponent(ch.rel)).then(function (d) {
            F.chatLines = d.Lines || []; F.extra = [];
            if (r && r.ok) {
              if (r.do) { if (startChange(String(r.do), false, true)) { F.extra.push({ text: 'Making that change now. The clip is being made again; this takes a minute or two.', who: 'note' }); } }
              (r.saved || []).forEach(function (n) { if (n) { F.extra.push({ text: String(n), who: 'note' }); } });
            } else {
              F.extra.push({ text: r && r.error ? String(r.error) : 'No answer came back. Try again.', who: 'note' });
              if (!chatBox.get()) { chatBox.set(ch.text); }
            }
            drawChat();
          });
        }, 1500).then(null, function (e) { F.chat = null; paintButtons(); drawChat(); fStatus.set(errText(e), 'bad'); if (!chatBox.get()) { chatBox.set(text); } });
      }
      function clearChat() {
        var c = cur(); if (!c || F.chat) { return; }
        api.postJson('/api/library/chat-clear', { path: c.Rel }).then(function () { F.chatLines = []; F.extra = []; drawChat(); }, function (e) { fStatus.set(errText(e), 'bad'); });
      }

      // =====================================================================================================================
      // All clips (Library-Page.ps1)
      // =====================================================================================================================
      var A = S.all;
      var aHead = el('div', 'lb-head'); var aFig = el('span', { id: 'lb-all-count', cls: 'lb-fig' }); var aFigSub = el('span', { id: 'lb-all-sub', cls: 'lb-figsub' });
      aHead.appendChild(aFig); aHead.appendChild(aFigSub); allBox.appendChild(aHead);
      var stageRow = el('div', 'lb-filter'); stageRow.appendChild(el('span', 'lb-filter-name', 'Stage'));
      var stageSeg = ui.segmented([{ value: 'all', text: 'All' }, { value: 'found', text: 'Found' }, { value: 'designed', text: 'Designed' }, { value: 'built', text: 'Built' }, { value: 'his notes', text: 'Your notes' }, { value: 'approved', text: 'Approved' }, { value: 'rendered', text: 'Rendered' }, { value: 'posted', text: 'In Post' }],
        { value: 'all', label: 'Stage', onChange: function (v) { A.stage = v; loadRows(true); } });
      stageSeg.root.id = 'lb-stage'; stageRow.appendChild(stageSeg.root); allBox.appendChild(stageRow);
      var recRow = el('div', 'lb-filter'); recRow.appendChild(el('span', 'lb-filter-name', 'Recording')); var recSlot = el('div', { id: 'lb-rec' }); recRow.appendChild(recSlot); allBox.appendChild(recRow);
      var recSeg = null, recSig = '';
      var aList = el('div', { id: 'lb-all-list', cls: 'lb-col' });
      var cols = el('div', { cls: 'lb-cols', attrs: { 'aria-hidden': 'true' } });
      ['Clip', 'Stage', 'Last change', 'Likes', 'Saves', 'Shares', 'Views'].forEach(function (t, i) { cols.appendChild(el('span', 'c' + i, t)); });
      aList.appendChild(cols);
      var aScroll = el('div', { id: 'lb-rows-scroll', cls: 'ui-scroll' });
      var aEmpty = el('p', { id: 'lb-all-empty', cls: 'lb-empty' }); aEmpty.hidden = true;
      var rows = ui.list({ label: 'Every clip', make: makeRow, onPick: function (it) { pickRow(it.data); } }); rows.root.id = 'lb-rows';
      aScroll.appendChild(aEmpty); aScroll.appendChild(rows.root); aList.appendChild(aScroll); allBox.appendChild(aList);
      allBox.appendChild(el('div', { cls: 'lb-vrule lb-vrule-a1', attrs: { 'aria-hidden': 'true' } }));
      var aWatch = el('div', { id: 'lb-all-watch', cls: 'lb-col' }); aWatch.appendChild(label('Watch'));
      var aBlock = ui.videoBlock({ width: 340, height: 444, pictureWidth: 250, onError: function () { aNote('This video cannot play here.', 'This video cannot be played here.'); } });
      aBlock.root.id = 'lb-all-video'; aBlock.video.id = 'lb-all-media'; aWatch.appendChild(aBlock.root);
      var aTr = ui.transport(aBlock); aTr.root.id = 'lb-all-transport'; aTr.button.id = 'lb-all-play'; aWatch.appendChild(aTr.root);
      fitWatch(aWatch, aBlock, aTr, 340, 444);
      allBox.appendChild(aWatch); allBox.appendChild(el('div', { cls: 'lb-vrule lb-vrule-a2', attrs: { 'aria-hidden': 'true' } }));
      function aNote(text, full) { var n = aBlock.note; n.textContent = text; if (full) { ui.tip(n, full); } else { n.removeAttribute('title'); } n.hidden = !text; }
      var aInsp = el('div', { id: 'lb-all-insp', cls: 'lb-col' }); aInsp.appendChild(label('This clip'));
      var aTitle = el('div', { id: 'lb-all-title', cls: 'lb-title-s' }); var aNoHead = el('div', { cls: 'ui-sub', text: 'No headline yet' }); var aKind = el('div', { id: 'lb-all-kind', cls: 'lb-lines' });
      aInsp.appendChild(aTitle); aInsp.appendChild(aNoHead); aInsp.appendChild(aKind);
      aInsp.appendChild(label('Numbers'));
      var nums = {}; var numGrid = el('div', 'lb-nums');
      [['likes', 'Likes', 'How many likes it has.'], ['saves', 'Saves', 'How many saves it has.'], ['shares', 'Shares', 'How many shares it has.'], ['views', 'Views', 'How many views it has.']].forEach(function (n) {
        var box = el('div', 'lb-num'); box.appendChild(el('div', 'ui-sub', n[1]));
        var f = ui.textField({ maxLength: 12, ariaLabel: n[1] }); f.input.id = 'lb-num-' + n[0]; ui.tip(f.input, n[2]); f.input.disabled = true;
        f.input.addEventListener('input', keepTyped); f.input.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); saveNumbers(); } });
        box.appendChild(f.root); numGrid.appendChild(box); nums[n[0]] = f;
      });
      aInsp.appendChild(numGrid);
      var saveNumB = ui.button('Save numbers', { tip: 'Keeps the numbers you typed for this clip.', onClick: saveNumbers }); saveNumB.id = 'lb-save-numbers'; saveNumB.disabled = true; aInsp.appendChild(saveNumB);
      // R4 (W-0626): the house finish in Resolve for this clip, as Library-Page.ps1 has it under Save numbers (skin 7e16d06): its switch, the three nodes,
      // Use the default, and the reason when it is greyed (the pack is not complete, or Settings says Off). Each change is saved at once (POST /api/library/finish).
      aInsp.appendChild(label('House finish in Resolve'));
      var FIN_TIP = { on: 'This clip gets the house finish (curve, edge fade, grain) on its Resolve timeline.', def: 'Takes this clip\'s own setting away, so the choice in Settings decides.' };
      var finOn = ui.toggle({ text: 'House finish', tip: FIN_TIP.on, onChange: function () { saveFinish(false); } }); finOn.root.id = 'lb-hf'; finOn.button.id = 'lb-hf-on';
      var finNodes = {}; var finRow = el('div', { id: 'lb-hf-nodes', cls: 'lb-hf-nodes' });
      [['curve', 'Curve', 'The house film curve (house-film-curve.cube).'], ['edge', 'Edge fade', 'The soft darkening at the edges.'], ['grain', 'Grain', 'Resolve\'s Film Grain, last.']].forEach(function (n) {
        var c = ui.checkbox({ text: n[1], tip: n[2], onChange: function () { saveFinish(false); } }); c.root.id = 'lb-hf-' + n[0]; finNodes[n[0]] = { box: c, tip: n[2] }; finRow.appendChild(c.root);
      });
      var finDefault = ui.button('Use the default', { tip: FIN_TIP.def, onClick: function () { saveFinish(true); } }); finDefault.id = 'lb-hf-default';
      var finWhy = el('div', { id: 'lb-hf-why', cls: 'ui-sub' });
      aInsp.appendChild(finOn.root); aInsp.appendChild(finRow); aInsp.appendChild(finDefault); aInsp.appendChild(finWhy);
      function finTip(node, t) { if (t) { ui.tip(node, t); } else { node.removeAttribute('title'); node.removeAttribute('aria-description'); } }
      function drawFinish(r) {
        var f = r && r.Finish;
        finOn.set(!!(f && f.On)); finOn.setDisabled(!(f && f.Enabled)); finTip(finOn.root, f && f.Tip ? f.Tip : FIN_TIP.on);
        Object.keys(finNodes).forEach(function (k) { var n = finNodes[k]; n.box.set(!f || !f.Nodes || f.Nodes[k] !== false); n.box.setDisabled(!(f && f.NodesEnabled)); finTip(n.box.root, f && f.Tip ? f.Tip : n.tip); });
        finDefault.disabled = !(f && f.DefaultEnabled); finTip(finDefault, f && f.Tip ? f.Tip : FIN_TIP.def);
        finWhy.textContent = f ? String(f.Why || '') : '';
      }
      function saveFinish(useDefault) {
        var r = curRow(); if (!r || !r.Finish || !r.Finish.Enabled) { return; }
        var body = { recording: r.Recording, clip: r.Clip };
        if (useDefault) { body['default'] = true; } else { body.on = finOn.get(); body.nodes = {}; Object.keys(finNodes).forEach(function (k) { body.nodes[k] = finNodes[k].box.get(); }); }
        api.postJson('/api/library/finish', body).then(function (a) { var d = (a && a.data) || {}; if (d.Finish) { r.Finish = d.Finish; } drawFinish(r); aStatus.set(String(d.Said || ''), 'good'); },
          function (e) { drawFinish(r); aStatus.set(errText(e), 'bad'); });
      }
      var aStatus = ui.statusLine(); aStatus.root.id = 'lb-all-status'; aInsp.appendChild(aStatus.root);
      allBox.appendChild(aInsp);

      function rowKey(r) { return r ? r.Recording + '|' + r.Clip : ''; }
      function numText(v) { return v === null || v === undefined ? '' : String(v); }
      function makeRow(it) {
        var r = it.data;
        var b = el('button', { cls: 'ui-row lb-arow' }); b.type = 'button';
        var c0 = el('span', 'c0'); var t = el('span', 'title', clipName(r)); if (!r.Title) { ui.tip(t, 'No headline yet: this is the song\'s name and where it is in the recording.'); } else { ui.tip(t, r.Title); }
        c0.appendChild(t); c0.appendChild(el('span', 'ui-sub', recName(r.Recording, r.RecWhen))); b.appendChild(c0);
        var c1 = el('span', 'c1'); c1.appendChild(ui.chip(r.StageWord)); b.appendChild(c1);
        b.appendChild(el('span', 'c2', fmtWhen(r.LastChange) || 'not yet'));
        ['Likes', 'Saves', 'Shares', 'Views'].forEach(function (k, i) { b.appendChild(el('span', 'c' + (i + 3), numText(r[k]))); });
        return b;
      }
      function editing() { var a = document.activeElement; return !!a && a.id && a.id.indexOf('lb-num-') === 0; }
      function keepTyped() {
        var r = curRow(); if (!r) { return; }
        var t = {}, same = true; Object.keys(nums).forEach(function (k) { t[k] = nums[k].get(); if (t[k] !== numText(r[k.charAt(0).toUpperCase() + k.substring(1)])) { same = false; } });
        if (same) { delete A.typed[rowKey(r)]; } else { A.typed[rowKey(r)] = t; }
      }
      function curRow() { var d = A.data; if (!d) { return null; } var k = A.key; var hit = null; (d.Rows || []).forEach(function (r) { if (rowKey(r) === k) { hit = r; } }); return hit; }
      function fillNumbers(r) {
        var typed = r ? A.typed[rowKey(r)] : null;
        Object.keys(nums).forEach(function (k) { nums[k].input.disabled = !r; nums[k].set(!r ? '' : typed ? typed[k] : numText(r[k.charAt(0).toUpperCase() + k.substring(1)])); });
        saveNumB.disabled = !r;
      }
      function drawRow(r, newFile) {
        aTitle.textContent = r ? clipName(r) : ''; aNoHead.hidden = true;
        ui.clear(aKind); if (r) { aKind.appendChild(sub(r.StageWord)); aKind.appendChild(sub('Recording: ' + recName(r.Recording, r.RecWhen))); ui.tip(aKind.lastChild, 'Recording: ' + r.Recording); }
        fillNumbers(r); drawFinish(r);
        if (!newFile) { return; }
        aTr.button.disabled = true; aBlock.load(null);
        if (!r) { aBlock.picture.hidden = true; aNote('Nothing to watch yet. Pick a clip in the list.'); return; }
        if (r.Finished) { aBlock.picture.hidden = false; aNote(''); aTr.button.disabled = false; aBlock.load(r.Finished, '/media/still?path=' + encodeURIComponent(r.Finished) + '&at=1'); }
        else { aBlock.picture.hidden = true; aNote('Not made into a video yet. When it is, it plays here.', 'This clip has not been made into a video yet. When it has, it plays here.'); }
      }
      function pickRow(r) { var was = curRow(); A.key = rowKey(r); aStatus.set(''); drawRow(r, !was || was.Finished !== r.Finished || rowKey(was) !== rowKey(r)); }
      function drawRecFilter(d) {
        var sig = JSON.stringify(d.Recordings); if (sig === recSig && recSeg) { recSeg.set(d.Rec); return; }
        recSig = sig; ui.clear(recSlot);
        recSeg = ui.segmented([{ value: 'all', text: 'All' }].concat((d.Recordings || []).map(function (x) { return { value: x.Value, text: fmtWhen(x.When) || x.Value, tip: 'The recording ' + x.Value }; })),
          { value: d.Rec, label: 'Recording', onChange: function (v) { A.rec = v; loadRows(true); } });
        recSlot.appendChild(recSeg.root);
      }
      function loadRows(force) {
        return api.fetchJson('/api/library/rows?stage=' + encodeURIComponent(A.stage) + '&rec=' + encodeURIComponent(A.rec)).then(function (d) {
          var sig = JSON.stringify(d); if (!force && sig === A.sig) { return d; }
          A.sig = sig; var was = curRow(); A.data = d; A.rec = d.Rec; A.stage = d.Stage; stageSeg.set(d.Stage); drawRecFilter(d);
          rows.setItems((d.Rows || []).map(function (r) { return { data: r }; }));
          aFig.textContent = d.Shown === d.Total ? String(d.Total) : String(d.Shown);
          aFigSub.textContent = d.Shown === d.Total ? 'clip' + (d.Total !== 1 ? 's' : '') : 'of ' + d.Total + ' clips';
          aEmpty.hidden = !!d.Shown;
          aEmpty.textContent = d.Total ? 'Nothing in this view.' : 'Nothing in the library yet.'; if (!d.Total) { ui.tip(aEmpty, 'Every clip found in a recording appears here, and stays as it goes on.'); }
          if (d.Error) { aStatus.set(d.Error, 'bad'); }
          var at = -1; (d.Rows || []).forEach(function (r, i) { if (rowKey(r) === A.key) { at = i; } });
          if (at < 0 && d.Rows && d.Rows.length) { at = 0; }
          var now = at >= 0 ? d.Rows[at] : null; A.key = rowKey(now);
          if (at >= 0) { rows.choose(at); }
          drawRow(now, !was || !now || rowKey(was) !== rowKey(now) || was.Finished !== now.Finished || aBlock.video.getAttribute('src') === null);
          return d;
        }, function (e) { aStatus.set('The library could not be read: ' + errText(e), 'bad'); });
      }
      function saveNumbers() {
        var r = curRow(); if (!r) { return; }
        var body = { recording: r.Recording, clip: r.Clip }; Object.keys(nums).forEach(function (k) { body[k] = nums[k].get(); });
        aStatus.set('Saving...'); saveNumB.disabled = true;
        api.postJson('/api/library/numbers', body).then(function () {
          delete A.typed[rowKey(r)]; saveNumB.disabled = false;
          return loadRows(true).then(function () { aStatus.set('Saved the numbers for ' + (r.Title || 'this clip') + '.', 'good'); });
        }, function (e) { saveNumB.disabled = false; aStatus.set(errText(e), 'bad'); });
      }

      // =====================================================================================================================
      // the switch, entering and leaving
      // =====================================================================================================================
      function setView(v) {
        S.view = v; S.lastView = v; viewTabs.set(v);
        allBox.hidden = v !== 'all'; finBox.hidden = v !== 'finished';
        if (v === 'all') { fBlock.pause(); api.postJson('/api/library/sync', {}).then(null, function (e) { aStatus.set(errText(e), 'bad'); }).then(function () { return loadRows(true); }); }
        else { aBlock.pause(); loadFinished(null, true); }
        startPoll();
      }
      function startPoll() {
        clearInterval(S.poll);
        S.poll = setInterval(function () {
          if (document.hidden || !api.isCurrent()) { return; }
          if (S.view === 'all') { if (!editing()) { loadRows(false); } } else { loadFinished(null, false); }
        }, S.view === 'all' ? 4000 : 3000);
      }
      this._enter = function (params) {
        params = params || {};
        var v = params.view === 'last' ? S.lastView : (params.view === 'all' || params.view === 'finished' ? params.view : 'finished');
        if (params.clip) { v = 'finished'; F.filter = 'all'; F.rel = String(params.clip); }
        setView(v);
      };
      this._leave = function () { clearInterval(S.poll); fBlock.pause(); aBlock.pause(); };
      window.ClipStudioLibrary = { state: S, fmtWhen: fmtWhen, fmtAt: fmtAt, clipName: clipName };      // what the test's probe reads
    },
    enter: function (params) { this._enter(params); return null; },
    leave: function () { if (this._leave) { this._leave(); } },
    menuStop: function () { return null; }
  });
})();
