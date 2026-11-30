// The Found clips page (Clip-Review.ps1), as a page module. Every word and number about a clip comes from /api/review (Routes\review.ps1, which reads the engine);
// the page formats times and nothing else. Long work (Make clip, the format stills, a chat message) is a job: started by a guarded POST, watched, cancellable.
// The look follows the audit (sentence case, no middle dots, one gold button, one level of box, 44 px targets, shown text of 12 words or fewer with the whole
// sentence in the tooltip). Text is only ever set with textContent; elements only with createElement (through api.el and the components).
(function () {
  'use strict';
  var VW = 620, VH = 349;      // the watch pane: a found clip is 16:9, a made version 9:16 (its picture is put in the middle of the same pane)

  ClipStudio.registerPage('review', {
    mount: function (root, api) {
      root.setAttribute('data-fluid', 'beside');      // a fluid page: it takes the width #content.fill gives it, and starts right of the open menu (app.css)
      var ui = api.ui, el = api.el, self = this;
      var st = { listKey: '', data: null, clip: null, rec: null, version: 'raw', hear: 'both', startAt: 0, loadSeq: 0, dirty: false, makeJob: null, aiJob: null, fmtJob: null, chatJob: null, chatFor: '', tab: 'info', fmtStamp: 0 };
      // The last two words of a line stay together (a number with its unit: 'about 19 s'), so no word stands alone on a second line (W3 of the next version's look review,
      // 11-30). The server's words are not changed and no no-break space is used: the last two words are one inline-block piece (page.css .keep), the shape of the
      // Stages page's keepEnd.
      function keepEnd(node, t) {
        ui.clear(node); t = String(t === null || t === undefined ? '' : t); var m = /^(?:(.*\S) )?(\S+ \S+)$/.exec(t);
        if (!m || m[2].length > 32) { node.textContent = t; return node; }
        if (m[1]) { node.appendChild(document.createTextNode(m[1] + ' ')); }
        node.appendChild(el('span', 'keep', m[2])); return node;
      }
      function short(node, text, tip) { node.textContent = text || ''; if (tip) { ui.tip(node, tip); } else { node.removeAttribute('title'); node.removeAttribute('aria-description'); } return node; }
      // the format's name is the server's (Layouts: the 'hook' entry's Name; 'Opening cut' since M24e), never a second copy written here; before the first answer, the same name
      function hookName() { var l = ((st.data && st.data.Layouts) || []).filter(function (x) { return x.Key === 'hook'; })[0]; return (l && l.Name) || 'Opening cut'; }
      function msg(e) { return api.say(e); }      // the shell's one rule: the server's words or a plain sentence, never a raw error

      // ---------- left: the stream stepper and the list ----------
      var left = el('div', { id: 'rv-left' });
      var head = ui.sectionLabel(''); head.id = 'rv-head'; left.appendChild(head);
      var stepRow = el('div', { id: 'rv-steps' });
      var newer = ui.button('', { icon: 'left', tip: 'The stream after this one', onClick: function () { stepStream(-1); } }); newer.id = 'rv-newer'; newer.setAttribute('aria-label', 'Newer stream');
      var recLabel = el('div', { id: 'rv-reclabel' });
      var older = ui.button('', { icon: 'right', tip: 'The stream before this one', onClick: function () { stepStream(1); } }); older.id = 'rv-older'; older.setAttribute('aria-label', 'Older stream');
      var allB = ui.button('All', { tip: 'Show the clips from every stream in one list', onClick: function () { saveNow(); load('all', null); } }); allB.id = 'rv-all';
      stepRow.appendChild(newer); stepRow.appendChild(recLabel); stepRow.appendChild(older); stepRow.appendChild(allB); left.appendChild(stepRow);
      var list = ui.cardList({ label: 'Found clips', column: true, onPick: function (it) { pickClip(it.rel); } });
      list.root.id = 'rv-list';
      var listBox = el('div', { id: 'rv-listbox', cls: 'ui-scroll' }); listBox.appendChild(list.root);
      var empty = el('p', { id: 'rv-empty', cls: 'rv-empty' }); empty.hidden = true; listBox.appendChild(empty);
      left.appendChild(listBox); root.appendChild(left);
      root.appendChild(el('div', { cls: 'rv-vrule a', attrs: { 'aria-hidden': 'true' } }));

      // ---------- middle: watch it, mark the payoff, pick the version ----------
      var mid = el('div', { id: 'rv-mid' });
      var watchHead = ui.sectionLabel('Watch'); watchHead.id = 'rv-watch'; mid.appendChild(watchHead);
      var block = ui.videoBlock({ width: VW, height: VH, pictureWidth: VW, onError: function () { status('This video cannot play here. Use the file in your recordings folder.', 'bad', "This video can't be played here. Use the file in your Videos folder instead."); } });
      block.root.id = 'rv-video'; block.video.id = 'rv-media'; mid.appendChild(block.root);
      var tr = ui.transport(block); tr.root.id = 'rv-transport'; tr.button.id = 'rv-play'; mid.appendChild(tr.root);
      var payRow = el('div', { id: 'rv-payrow' });
      var payB = ui.button('Key moment is here', { icon: 'flag', tip: 'Pause on the big moment, then press this. The cuts are built around it.', onClick: markPayoff }); payB.id = 'rv-payoff';
      var payText = el('span', { id: 'rv-paytext', cls: 'ui-sub' }); payRow.appendChild(payB); payRow.appendChild(payText); mid.appendChild(payRow);
      var verBox = el('div', { id: 'rv-versions' }); ui.tip(verBox, 'Switch between the clip before it is made and the versions already made'); mid.appendChild(verBox);
      var verSeg = null;
      block.video.addEventListener('loadedmetadata', function () { if (st.startAt > 0) { block.seek(st.startAt); } });
      root.appendChild(mid);
      // the watch pane is as wide as its column, at most 620 (16:9 at 620 x 349); a made version (9:16) sits in the middle of it
      function fitVideo() {
        var w = Math.max(300, Math.min(620, Math.floor(mid.clientWidth) || 620));
        if (w === VW) { return; }
        VW = w; VH = Math.round(w * 349 / 620); block.root.style.width = VW + 'px'; block.root.style.height = VH + 'px';
        if (st.version && st.version !== 'raw') { var pw = Math.round(VH * 9 / 16); block.picture.style.width = pw + 'px'; block.picture.style.left = ((VW - pw) / 2) + 'px'; } else { block.picture.style.width = VW + 'px'; block.picture.style.left = '0px'; }
      }
      if (window.ResizeObserver) { new ResizeObserver(function () { requestAnimationFrame(fitVideo); }).observe(mid); }      // a frame later: a resize inside the observer's own callback is the "loop" error
      root.appendChild(el('div', { cls: 'rv-vrule b', attrs: { 'aria-hidden': 'true' } }));

      // ---------- right: the tabs, then the one thing to do ----------
      var right = el('div', { id: 'rv-right' });
      var rtop = el('div', { id: 'rv-rtop' }); rtop.appendChild(ui.sectionLabel('This clip'));
      var tabs = ui.tabs([
        { value: 'info', text: 'Info', tip: 'Why this clip was picked, and where it was found.' },
        { value: 'edit', text: 'Edit', tip: 'The headline, the story, the re-hook line, who edits it, and the start and end.' },
        { value: 'formats', text: 'Formats', tip: 'Which formats to make, whose sound to hear and whose words to caption.' },
        { value: 'chat', text: 'Chat', tip: 'Talk through how this clip should be made, before you make it, with Claude.' }
      ], { value: 'info', label: 'This clip', onChange: function (v) { showTab(v); } });
      tabs.root.id = 'rv-tabs'; rtop.appendChild(tabs.root); right.appendChild(rtop);
      var body = el('div', { id: 'rv-body', cls: 'ui-scroll' }); right.appendChild(body);

      // Info
      var pInfo = el('div', { id: 'rv-p-info', cls: 'rv-pane' });
      var infoLine = el('p', { id: 'rv-info', cls: 'rv-line' }); pInfo.appendChild(infoLine);
      var whyText = el('p', { id: 'rv-why', cls: 'rv-note' });
      var fWhy = ui.fold('Why?', function (b) { b.appendChild(whyText); }, { tip: 'Why the tool picked this clip.' }); pInfo.appendChild(fWhy.root);
      var needsText = el('p', { id: 'rv-needs', cls: 'rv-note' }); var hookText = el('p', { id: 'rv-hooknote', cls: 'rv-note' }); var payNote = el('p', { id: 'rv-paynote', cls: 'rv-note' });
      var fMore = ui.fold('How it opens, and where the key moment is', function (b) {
        b.appendChild(el('div', 'rv-minor', 'Hook')); b.appendChild(needsText); b.appendChild(hookText); b.appendChild(el('div', 'rv-minor', 'Key moment')); b.appendChild(payNote);
      }); fMore.root.id = 'rv-fold-hook'; pInfo.appendChild(fMore.root);
      var TERMS = [
        ['Hook', 'the first 1 to 3 seconds: the reason to keep watching.', 'Hook: the first 1 to 3 seconds, the reason to keep watching. It never shows the outcome.'],
        ['Bridge', 'the build-up, only what is needed to follow.', 'Bridge: the build-up, only what is needed to follow what is coming.'],
        ['Re-hook', 'a line just before the key moment.', 'Re-hook: a line just before the key moment, for anyone about to leave.'],
        ['Key moment', 'the event that answers the hook. It comes late.', 'Key moment: the event that answers the hook. It comes late, never in the first seconds.'],
        ['Resolution', 'a few seconds of reaction, then the clip ends.', 'Resolution: a few seconds of reaction, then the clip ends.']];
      var fGloss = ui.fold('What the terms mean', function (b) {
        TERMS.forEach(function (t) { var p = el('p', 'rv-note'); p.appendChild(el('span', 'rv-term', t[0] + ': ')); p.appendChild(document.createTextNode(t[1])); ui.tip(p, t[2]); b.appendChild(p); });
      }, { tip: 'What Hook, Bridge, Re-hook, Key moment and Resolution mean.' }); pInfo.appendChild(fGloss.root);
      body.appendChild(pInfo);

      // Edit
      var pEdit = el('div', { id: 'rv-p-edit', cls: 'rv-pane' }); pEdit.hidden = true;
      function fieldBlock(label, field, tip) { var w = el('div', 'rv-field'); var l = ui.sectionLabel(label, { tag: 'div' }); if (tip) { ui.tip(l, tip); } w.appendChild(l); w.appendChild(field.root); if (tip) { ui.tip(field.input, tip); } return w; }
      var fTitle = ui.textField({ ariaLabel: 'Headline (the hook)', maxLength: 60, onChange: fieldChanged }); fTitle.input.id = 'rv-title';
      var fStory = ui.textField({ ariaLabel: 'Story', multiline: true, rows: 4, maxLength: 400, onChange: fieldChanged }); fStory.input.id = 'rv-story';
      var fRehook = ui.textField({ ariaLabel: 'Re-hook line', maxLength: 40, onChange: fieldChanged }); fRehook.input.id = 'rv-rehook';
      pEdit.appendChild(fieldBlock('Headline (the hook)', fTitle, 'The headline shown at the start. Example: This police chase went wrong'));
      pEdit.appendChild(fieldBlock('Story', fStory, 'The set-up and what happens. Kept with the clip and carried into the CapCut project name and notes.'));
      pEdit.appendChild(fieldBlock('Re-hook line', fRehook, 'A line just before the key moment, for anyone about to leave.'));
      pEdit.appendChild(ui.sectionLabel('Who edits it', { tag: 'div' }));
      var who = ui.segmented([
        { value: 'me', text: 'My choices', tip: 'Makes the clip from the formats you ticked and what you typed here. A few minutes.' },
        { value: 'ai', text: 'AI decides', tip: 'The AI editor makes the best clip it can by its own judgement: start and end, cuts, layouts, zooms, headline, ending. Your ticked formats guide it. A few minutes.' },
        { value: 'free', text: 'AI free hand', tip: 'The AI editor writes its own edit from scratch with no template, so it can do things the app has no button for. About ten minutes, and it uses more of your Claude usage.' }
      ], { value: 'me', fill: true, label: 'Who edits it' }); who.root.id = 'rv-who'; pEdit.appendChild(who.root);
      pEdit.appendChild(ui.sectionLabel('Start and end', { tag: 'div', tip: '' }));
      var se = el('div', 'rv-two');
      var earlier = ui.button('+15 s start', { tip: 'Pulls 15 more seconds from the full recording onto the START of this clip. Press again for more.', onClick: function () { more('earlier'); } }); earlier.id = 'rv-earlier';
      var later = ui.button('+15 s end', { tip: 'Pulls 15 more seconds from the full recording onto the END of this clip. Press again for more.', onClick: function () { more('later'); } }); later.id = 'rv-later';
      se.appendChild(earlier); se.appendChild(later); pEdit.appendChild(se);
      body.appendChild(pEdit);

      // Formats
      var pFmt = el('div', { id: 'rv-p-formats', cls: 'rv-pane' }); pFmt.hidden = true;
      pFmt.appendChild(ui.sectionLabel('Formats to use', { tag: 'div', tip: 'Tick more than one and they are combined in ONE clip.' }));
      var tiles = el('div', { id: 'rv-tiles' }); var fmtBox = {};
      pFmt.appendChild(tiles);
      pFmt.appendChild(el('p', 'ui-sub rv-line', 'Tick two or more to combine them in one clip.'));
      var trackRow = el('div', { id: 'rv-tracks' });
      var hearL = el('div', 'rv-rowlabel', 'Hear');
      var hear = ui.segmented([{ value: 'both', text: 'Both' }, { value: 'me', text: 'Me' }, { value: 'game', text: 'Game' }], { value: 'both', label: 'Hear', onChange: function (v) { setHear(v); } }); hear.root.id = 'rv-hear';
      ui.tip(hear.root, 'Listen to everything, only your mic, or only the game. Needs a recording made with separate audio tracks.');
      var capL = el('div', 'rv-rowlabel', 'Subtitle');
      var cap = ui.segmented([{ value: 'both', text: 'Both' }, { value: 'me', text: 'Me' }, { value: 'game', text: 'Game' }], { value: 'both', label: 'Subtitle', onChange: function (v) { setCaption(v); } }); cap.root.id = 'rv-cap';
      ui.tip(cap.root, 'Whose words become the captions when this clip is made.');
      trackRow.appendChild(hearL); trackRow.appendChild(hear.root); trackRow.appendChild(capL); trackRow.appendChild(cap.root); pFmt.appendChild(trackRow);
      body.appendChild(pFmt);

      // Chat
      var pChat = el('div', { id: 'rv-p-chat', cls: 'rv-pane' }); pChat.hidden = true;
      var chatLog = el('div', { id: 'rv-chatlog', cls: 'ui-scroll', attrs: { 'aria-live': 'polite' } }); pChat.appendChild(chatLog);
      var chatRow = el('div', { id: 'rv-chatrow' });
      var chatBox = ui.textField({ ariaLabel: 'Message to Claude about this clip', maxLength: 600 }); chatBox.input.id = 'rv-chatbox';
      ui.tip(chatBox.input, 'Ask about this clip, then press Enter. Claude can say if it is worth making, what the headline should say, where the key moment is and which formats. When you are happy, say make it. It has what is said and six frames, not the video. Answers take up to a minute.');
      chatBox.input.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); sendChat(); } });
      var chatSend = ui.button('Send', { onClick: sendChat }); chatSend.id = 'rv-chatsend';
      var chatClear = ui.button('Clear', { tip: 'Forget this chat and start over for this clip.', onClick: clearChat }); chatClear.id = 'rv-chatclear';
      chatRow.appendChild(chatBox.root); chatRow.appendChild(chatSend); chatRow.appendChild(chatClear); pChat.appendChild(chatRow);
      body.appendChild(pChat);
      var panes = { info: pInfo, edit: pEdit, formats: pFmt, chat: pChat };

      var make = ui.mainButton('Make clip', { onClick: makeClip }); make.id = 'rv-make'; right.appendChild(make);
      var readyB = ui.button('Ready to post', { tip: 'Every made version of this clip goes to the Post tab.', onClick: ready }); readyB.id = 'rv-ready';
      var capcutB = ui.button('Send to CapCut', { tip: 'Open the made version you are watching in CapCut, with everything already on it.', onClick: capcut }); capcutB.id = 'rv-capcut';
      var skipB = ui.button('Not a clip', { tip: 'Mark it as not worth making. Nothing is deleted.', onClick: skip }); skipB.id = 'rv-skip';
      var binWord = 'the Recycle Bin';      // the machine's word for where a delete goes: the server sends it as Bin; until it does, today's word
      var delTip = function () { return 'Sends this found clip to ' + binWord + '. Versions already made from it stay in the Library, under Finished.'; };
      var delB = ui.confirmButton('Delete clip', { ask: 'Press again to delete it.', tip: delTip(), onConfirm: del }); delB.button.id = 'rv-delete';
      var moreFold = ui.fold('More', function (b) {
        var r1 = el('div', 'rv-two'); r1.appendChild(readyB); r1.appendChild(capcutB); b.appendChild(r1);
        var r2 = el('div', 'rv-two'); r2.appendChild(skipB); r2.appendChild(delB); b.appendChild(r2);
      }, { tip: 'Ready to post, send to CapCut, not a clip, delete.' }); moreFold.root.id = 'rv-more'; right.appendChild(moreFold.root);
      var stl = ui.statusLine(); stl.root.id = 'rv-status'; right.appendChild(stl.root);
      root.appendChild(right);
      function status(t, kind, tip) { stl.set(t || '', kind || ''); if (tip) { ui.tip(stl.root, tip); } else { stl.root.removeAttribute('title'); stl.root.removeAttribute('aria-description'); } }

      // ---------- drawing ----------
      function showTab(v) { st.tab = v; Object.keys(panes).forEach(function (k) { panes[k].hidden = k !== v; }); if (tabs.get() !== v) { tabs.set(v); } if (v === 'chat') { loadChat(); } }
      function drawList(d) {
        head.textContent = d.Head; recLabel.textContent = d.RecLabel;
        newer.disabled = !d.CanNewer; older.disabled = !d.CanOlder; allB.disabled = !d.CanAll;
        // the rows are made again only when what they show changed, so a choice made with Up or Down keeps its focus
        var key = (d.Rows || []).map(function (r) { return [r.Rel, r.Title, r.Sub, r.StatusLabel].join('|'); }).join('/');
        var hadFocus = list.root.contains(document.activeElement);
        if (key !== st.listKey) {
          st.listKey = key;
          list.setItems((d.Rows || []).map(function (r) {
            return { rel: r.Rel, still: '/api/review/thumb?path=' + encodeURIComponent(r.Rel), title: r.Title, sub: r.Sub, chips: r.StatusLabel ? [{ text: r.StatusLabel }] : [], wide: true,
              tip: r.HasTitle ? r.Title : (r.Song ? 'No headline yet: this is the song\'s name.' : 'No headline yet.') };
          }));
        }
        var i = -1; (d.Rows || []).forEach(function (r, k) { if (d.Clip && r.Rel === d.Clip.Rel) { i = k; } });
        if (i >= 0) { list.choose(i); if (hadFocus) { list.root.children[i].focus(); } }
        empty.hidden = !d.Empty; short(empty, d.Empty, d.EmptyTip);
      }
      function setFormats(fs) { Object.keys(fmtBox).forEach(function (k) { fmtBox[k].set(fs.indexOf(k) >= 0); }); }
      function getFormats() { return (st.data ? st.data.Layouts : []).map(function (l) { return l.Key; }).filter(function (k) { return fmtBox[k] && fmtBox[k].get(); }); }
      function buildTiles(layouts) {
        if (tiles.childNodes.length) { return; }
        layouts.forEach(function (l) {
          var t = ui.formatTile({ text: l.Name, on: false, onChange: fieldChanged }); t.button.id = 'rv-fmt-' + l.Key;
          // the still comes from a job that takes a while: until it is there the tile says so in plain words, never an empty frame
          var pic = t.root.querySelector('.pic'), img = pic ? pic.querySelector('img') : null;
          t.note = el('span', { cls: 'rv-still-note' }); if (pic) { pic.appendChild(t.note); }
          if (img) {
            img.addEventListener('load', function () { if (img.getAttribute('src')) { stillState(l.Key, 'shown'); } });
            img.addEventListener('error', function () { if (img.getAttribute('src')) { stillState(l.Key, 'none', 'No still', 'No still of this format could be made at the key moment.'); } });
          }
          tiles.appendChild(t.root); fmtBox[l.Key] = t; stillState(l.Key, 'none', '', '');
        });
      }
      // a tile's still: 'making' (the job is on it), 'shown' (the picture is there) or 'none' (no clip, or it could not be made: said in the tile, the whole reason its tooltip)
      function stillState(k, state, text, tip) {
        var t = fmtBox[k]; if (!t) { return; }
        t.root.setAttribute('data-still', state);
        t.note.hidden = state === 'shown' || !text; t.note.textContent = state === 'shown' ? '' : (text || '');
        if (tip) { ui.tip(t.note, tip); } else { t.note.removeAttribute('title'); t.note.removeAttribute('aria-description'); }
      }
      function allStills(state, text, tip) { Object.keys(fmtBox).forEach(function (k) { stillState(k, state, text, tip); }); }
      // The stills pass, said on the tiles' own box for whoever looks later (a test, a picture): data-pass counts the passes (a chosen clip or a new payoff starts one, and
      // in that same step every tile says 'Making the still...') and data-pass-state is where the newest one stands: 'making', 'made' (the job brought its stills: each
      // tile then shows its own, or says No still) or 'none' (the job could not be started, or did not finish). A still that is shown never hides that making was passed.
      function stillsPass(n, state) { tiles.setAttribute('data-pass', String(n)); tiles.setAttribute('data-pass-state', state); }
      function drawVersions(c) {
        ui.clear(verBox);
        verSeg = ui.segmented(c.Versions.map(function (v) { return { value: v.Key, text: v.Name }; }), { value: 'raw', label: 'Version', onChange: function (k) { playVersion(k); } });
        verSeg.root.id = 'rv-verseg'; verBox.appendChild(verSeg.root);
      }
      function setWatch(name) { watchHead.textContent = 'Watch: ' + name; }
      function playRaw(at, src) {
        var c = st.clip; st.version = 'raw'; st.startAt = at || 0;
        block.loadUrl(src || ('/api/review/clip?path=' + encodeURIComponent(c.Rel)), '/api/review/thumb?path=' + encodeURIComponent(c.Rel));
        block.picture.style.width = VW + 'px'; block.picture.style.left = '0px';
        setWatch(c.Versions[0].Name); if (verSeg) { verSeg.set('raw'); }
      }
      function playVersion(k) {
        var c = st.clip; if (!c) { return; }
        if (k === 'raw') { hear.set('both'); st.hear = 'both'; playRaw(Math.max(0, c.Payoff - 6)); return; }
        var v = c.Versions.filter(function (x) { return x.Key === k; })[0]; if (!v) { return; }
        st.version = k; st.startAt = 0; hear.set('both'); st.hear = 'both';
        var pw = Math.round(VH * 9 / 16); block.load(v.Rel); block.picture.style.width = pw + 'px'; block.picture.style.left = ((VW - pw) / 2) + 'px';
        setWatch(v.Name);
      }
      function drawClip(c) {
        st.clip = c; st.dirty = false;
        var has = !!c;
        [make, payB, tr.button, earlier, later, skipB, capcutB, delB.button, chatSend, chatClear].forEach(function (b) { b.disabled = !has; });
        readyB.disabled = !(has && c.MadeCount > 0); chatBox.input.disabled = !has;
        if (!c) {
          block.loadUrl(''); block.note.textContent = 'Nothing to watch yet. A found clip plays here.'; block.note.hidden = false; setWatch(st.data ? "Before it's made" : '');
          payText.textContent = ''; ui.clear(verBox); verSeg = null; infoLine.textContent = ''; allStills('none', '', ''); return;
        }
        block.note.hidden = true;
        fTitle.set(c.Title); fStory.set(c.Story); fRehook.set(c.Rehook);
        keepEnd(payText, c.PayoffText); ui.tip(payText, 'The ' + hookName() + ' is built backwards from the key moment: up to 14 seconds before it, about 6 after. An estimate.');
        setFormats(c.Formats || []);
        short(infoLine, c.Info, c.InfoTip);
        short(whyText, c.Why, c.WhyTip);
        needsText.hidden = !c.NeedsHeadline; short(needsText, c.NeedsText, c.NeedsTip);
        short(hookText, /^Not written:/.test(c.HookNote || '') ? '' : c.HookNote, c.HookTip); short(payNote, c.PayoffNote, c.PayoffTip);      // the one line above (Needs a headline...) already says what the long Not written line did
        fMore.open(!!c.NeedsHeadline);
        hear.set('both'); st.hear = 'both'; cap.set(c.CaptionFrom || 'both');
        trackRow.classList.toggle('rv-dim', !c.HasTracks); if (c.TrackTip) { ui.tip(trackRow, c.TrackTip); } else { trackRow.removeAttribute('title'); }
        drawVersions(c);
        playRaw(Math.max(0, c.Payoff - 6));
        startFormatStills();
        if (st.tab === 'chat') { loadChat(); }
      }
      function draw(d) {
        if (d.Bin && String(d.Bin) !== binWord) { binWord = String(d.Bin); ui.tip(delB.button, delTip()); }
        st.data = d; st.rec = d.Rec;
        buildTiles(d.Layouts || []);
        drawList(d);
        var keep = st.clip && d.Clip && st.clip.Rel === d.Clip.Rel;
        if (!keep || !st.clip) { drawClip(d.Clip); } else { refreshClip(d.Clip); }
      }
      // the same clip drawn again after an action: the record's words and the versions, without restarting the video
      function refreshClip(c) {
        st.clip = c; readyB.disabled = !(c.MadeCount > 0);
        var v = st.version; drawVersions(c); if (verSeg) { verSeg.set(c.Versions.some(function (x) { return x.Key === v; }) ? v : 'raw'); }
        keepEnd(payText, c.PayoffText);
      }
      function load(rec, clip, want) {
        var seq = ++st.loadSeq, q = [];
        if (rec) { q.push('rec=' + encodeURIComponent(rec)); } if (clip) { q.push('clip=' + encodeURIComponent(clip)); } if (want) { q.push('want=' + encodeURIComponent(want)); }
        return api.fetchJson('/api/review' + (q.length ? '?' + q.join('&') : '')).then(function (d) {
          if (seq !== st.loadSeq) { return d; }
          st.rec = rec === 'all' ? 'all' : d.Rec;
          draw(d);
          if (d.Note) { status(d.Note, '', d.NoteTip); }
          return d;
        }, function (e) { status('The page could not read the found clips: ' + msg(e), 'bad'); });
      }
      function reload() { return load(st.rec || null, st.clip ? st.clip.Rel : null); }
      function stepStream(dir) {
        var d = st.data; if (!d) { return; } saveNow();
        if (!d.Rec) { if (d.Recs.length) { load(d.Recs[0].Name, null); } return; }
        var i = d.RecIndex + dir; if (i >= 0 && i < d.Recs.length) { load(d.Recs[i].Name, null); }
      }
      function pickClip(rel) { if (st.clip && st.clip.Rel === rel) { return; } saveNow(); status(''); load(st.rec || null, rel); }

      // ---------- the form ----------
      function fields() { var c = st.clip; return { path: c.Rel, title: fTitle.get().trim(), story: fStory.get().trim(), rehook: fRehook.get().trim(), payoff: c.Payoff, formats: getFormats() }; }
      function fieldChanged() { st.dirty = true; saveNow(); }
      function saveNow() {
        if (!st.clip || !st.dirty) { return Promise.resolve(); } st.dirty = false;
        return api.postJson('/api/review/save', fields()).then(function (a) { if (a.data && a.data.PayoffText) { keepEnd(payText, a.data.PayoffText); } }, function (e) { status('Not saved: ' + msg(e), 'bad'); });
      }
      function markPayoff() {
        var c = st.clip; if (!c) { return; }
        if (st.version !== 'raw') { status("Switch back to Before it's made to mark the key moment."); return; }
        var f = fields(); f.at = Math.round(block.video.currentTime * 10) / 10;
        api.postJson('/api/review/payoff', f).then(function (a) { c.Payoff = a.data.Payoff; keepEnd(payText, a.data.PayoffText); status(a.data.Said); st.dirty = false; startFormatStills(); }, function (e) { status(msg(e), 'bad'); });
      }
      // the format tiles' stills, made at the payoff (today's Start-FormatPreview: the one before is stopped)
      function startFormatStills() {
        var c = st.clip; if (!c) { return; }
        Object.keys(fmtBox).forEach(function (k) { fmtBox[k].setStill(''); });
        allStills('making', 'Making the still...', 'The still of each format is being made at the key moment. It takes a few seconds.');
        var prev = st.fmtJob; st.fmtJob = null; var stamp = ++st.fmtStamp;
        stillsPass(stamp, 'making');
        var noStill = function () { if (stamp === st.fmtStamp) { stillsPass(stamp, 'none'); allStills('none', 'No still', 'The stills could not be made. The formats can still be ticked and made.'); } };
        (prev ? prev.cancel().catch(function () { return null; }).then(function () { prev.stop(); }) : Promise.resolve()).then(function () {
          if (stamp !== st.fmtStamp) { return; }
          return api.startJob('/api/review/formats', { path: c.Rel, at: c.Payoff }, function (j) {
            if (j.State === 'running' || stamp !== st.fmtStamp || !st.clip || st.clip.Rel !== c.Rel) { return; }
            if (j.State === 'done') { stillsPass(stamp, 'made'); Object.keys(fmtBox).forEach(function (k) { fmtBox[k].setStill('/api/review/format?path=' + encodeURIComponent(c.Rel) + '&layout=' + k + '&n=' + stamp); }); }
            else { noStill(); }
          }, 1000).then(function (h) { if (stamp === st.fmtStamp) { st.fmtJob = h; } else { h.cancel().catch(function () { return null; }); h.stop(); } });
        }).catch(noStill);      // the stills are a help, not the page: the tiles say there is none
      }
      function setHear(v) {
        var c = st.clip; if (!c) { return; }
        var pos = block.video.currentTime || 0;
        api.postJson('/api/review/hear', { path: c.Rel, who: v }).then(function (a) { st.hear = v; playRaw(pos, a.data.Src); status(a.data.Said || ''); }, function (e) { hear.set('both'); st.hear = 'both'; status(msg(e), 'bad', e.status === 409 ? 'This clip has one mixed sound track, so your mic and the game cannot be played apart. It was recorded before separate tracks were turned on. Clips from recordings made from now on can be.' : ''); });
      }
      function setCaption(v) {
        var c = st.clip; if (!c) { return; }
        api.postJson('/api/review/caption-from', { path: c.Rel, who: v }).then(function (a) { c.CaptionFrom = v; status(a.data.Said); }, function (e) { cap.set(c.CaptionFrom || 'both'); status(msg(e), 'bad', e.status === 409 ? 'This clip has one mixed sound track, so captions cannot be limited to you or the game. It was recorded before separate tracks were turned on. Clips from recordings made from now on can be.' : ''); });
      }
      // +15 s start / end: a job (Extend-FoundClip.ps1); its answer is the job's Result { ok, cancelled, said, tip, at }
      function more(which) {
        var c = st.clip; if (!c) { return; }
        var again = function () { earlier.disabled = later.disabled = !st.clip; };
        status(which === 'earlier' ? 'Adding earlier footage...' : 'Adding later footage...'); earlier.disabled = later.disabled = true; block.pause();
        api.startJob('/api/review/' + which, fields(), function (j) {
          if (j.State === 'running') { return; }
          var r = j.Result || {}, here = st.clip && st.clip.Rel === c.Rel;
          var said = r.said || (j.State === 'cancelled' ? 'Stopped. The clip is unchanged.' : 'It did not finish. The clip is unchanged.');
          if (!here) { again(); return; }
          if (j.State === 'done') {
            load(st.rec || null, c.Rel).then(function () { if (st.clip) { playRaw(r.at || 0); } status(said, '', r.tip); again(); });
          } else { status(said, r.cancelled ? '' : 'bad', r.tip); again(); }
        }, 700).then(function () { st.dirty = false; }, function (e) { status(msg(e), 'bad'); again(); });
      }

      // ---------- Make clip (a long job) ----------
      function parseSaid(p) { if (p && p.charAt(0) === '{') { try { return JSON.parse(p); } catch (x) { /* plain words */ } } return { Said: p || '' }; }
      function makeClip(opt) {
        var c = st.clip; if (!c) { return Promise.resolve(false); }
        var w = (opt && opt.who) || who.get(); var f = fields(); f.who = w;
        if (w === 'me') {
          if (st.makeJob) { status('A clip is already being made. Make this one when it is done.'); return Promise.resolve(false); }
          if (!f.formats.length) { showTab('formats'); status('Tick at least one format first.'); return Promise.resolve(false); }
          if (f.formats.indexOf('hook') >= 0 && f.payoff < 8) { status('The key moment is too early for the ' + hookName() + ': mark a later one.', '', 'The key moment is marked ' + ui.formatTime(f.payoff) + ' into this clip. The ' + hookName() + ' needs the viewer to be hooked first and then wait for the key moment, so it has to be at least 8 seconds in. Mark a later one, or untick ' + hookName() + '.'); return Promise.resolve(false); }
          if (f.formats.indexOf('hook') >= 0 && !f.title) { showTab('edit'); status('The ' + hookName() + ' needs a headline: type one.', '', 'The ' + hookName() + ' needs a headline. Say what this clip is in the first box, or untick ' + hookName() + '.'); fTitle.input.focus(); return Promise.resolve(false); }
        } else if (st.aiJob) { status('The AI editor is still on a clip. One at a time.', '', 'The AI editor is still working on a clip. It can take one at a time; this one can be made when that is done.'); return Promise.resolve(false); }
        status('Starting...'); st.dirty = false; if (w === 'me') { make.disabled = true; }
        var names = f.formats.map(function (k) { return st.data.Layouts.filter(function (l) { return l.Key === k; })[0].Name; });
        var startSaid = w === 'me' ? (f.formats.length >= 2 ? ['Making one clip of your formats: a few minutes.', 'Making ONE clip that uses ' + names.join(', ') + ' together. Claude plans which is on screen when, then it is made: a few minutes. You can keep watching.']
          : ['Making the ' + names[0] + ': about a minute.', 'Making the ' + names[0] + '... about a minute. You can keep watching.'])
          : (w === 'free' ? ['The AI is editing free-hand: about ten minutes.', 'The AI editor is building its own edit of this clip from scratch. This one takes around ten minutes. You can keep reviewing other clips meanwhile; it will show in the Library, under Finished, as AI free hand.']
          : ['The AI is cutting it: a few minutes.', 'The AI editor is making its own cut of this clip. It takes a few minutes. You can keep reviewing other clips meanwhile; it will show in the Library, under Finished, as AI\'s cut.']);
        var forRel = c.Rel;
        return api.startJob('/api/review/make', f, function (j) {
          var here = st.clip && st.clip.Rel === forRel;
          if (j.State === 'running') { if (here) { status(j.Progress || startSaid[0], '', startSaid[1]); } return; }
          if (w === 'me') { st.makeJob = null; make.disabled = !st.clip; } else { st.aiJob = null; }
          var r = parseSaid(j.Progress);
          if (here) { status(r.Said || (j.State === 'failed' ? 'It did not finish. See the activity list.' : ''), j.State === 'failed' ? 'bad' : '', r.Tip); reload(); }
          if (here && w === 'me' && r.Made) { api.navigate('library', { clip: r.Made, view: 'finished' }); }      // today: straight to the finished clip, in the Library under Finished
        }, 1500).then(function (h) {
          if (w === 'me') { st.makeJob = h; } else { st.aiJob = h; }
          status(startSaid[0], '', startSaid[1]); return true;
        }, function (e) { if (w === 'me') { make.disabled = !st.clip; } status(msg(e), 'bad'); return false; });
      }

      // ---------- More ----------
      function ready() {
        var c = st.clip; if (!c) { return; } status('Sending to the Post tab...'); readyB.disabled = true;
        api.postJson('/api/review/ready', fields()).then(function (a) { st.dirty = false; status(a.data.Said, '', a.data.Tip); return reload(); }, function (e) { status(msg(e), 'bad'); }).then(function () { readyB.disabled = !(st.clip && st.clip.MadeCount > 0); });
      }
      function capcut() {
        var c = st.clip; if (!c) { return; }
        var v = c.Versions.filter(function (x) { return x.Key === st.version && x.Made; })[0];
        var f = fields(); f.version = v ? v.Rel : '';
        status('Sending this version to CapCut...');
        api.postJson('/api/review/capcut', f).then(function (a) { st.dirty = false; status(a.data.Said, '', a.data.Tip); return reload(); }, function (e) { status(msg(e), 'bad'); });
      }
      function skip() {
        var c = st.clip; if (!c) { return; }
        api.postJson('/api/review/skip', fields()).then(function (a) { st.dirty = false; status(a.data.Said); return reload(); }, function (e) { status(msg(e), 'bad'); });
      }
      function del() {
        var c = st.clip; if (!c) { return; }
        block.pause();
        api.postJson('/api/review/delete', { path: c.Rel }).then(function (a) { st.clip = null; return load(st.rec || null, null).then(function () { status(a.data && a.data.Said ? a.data.Said : ''); }); },
          function (e) { status(msg(e), 'bad', e.status === 501 ? 'This machine cannot send a found clip to ' + binWord + ' yet, so nothing was deleted. The clip is still there.' : ''); });
      }

      // ---------- Chat (a long job per message) ----------
      function bubble(text, whoIs, fill) {
        var mb = null; if (fill) { mb = ui.button('Make it this way', { onClick: function () { mb.disabled = true; applyPlan(fill); } }); }
        var b = ui.chatRow({ who: whoIs === 'user' ? 'you' : (whoIs === 'bot' ? 'ai' : 'note'), text: text, actions: mb ? [mb] : [] });
        chatLog.appendChild(b); chatLog.scrollTop = chatLog.scrollHeight; return b;
      }
      function loadChat(extra) {
        var c = st.clip; ui.clear(chatLog); if (!c) { return Promise.resolve(); }
        var forRel = c.Rel;
        return api.fetchJson('/api/review/chat?path=' + encodeURIComponent(c.Rel)).then(function (d) {
          if (!st.clip || st.clip.Rel !== forRel) { return; } ui.clear(chatLog);
          if (d.Empty) { bubble(d.Opening, 'note'); }
          (d.Items || []).forEach(function (it) { bubble(it.Text, it.Who, it.Fill); });
          var busy = st.chatJob && st.chatFor === forRel;
          if (busy) { bubble(st.chatText, 'user'); bubble('Claude is thinking...', 'note'); }
          chatSend.disabled = chatClear.disabled = !!busy;
          (extra || []).forEach(function (x) { bubble(x[0], x[1], x[2]); });
        }, function (e) { bubble('The chat could not be read: ' + msg(e), 'note'); });
      }
      function sendChat() {
        var c = st.clip; if (!c || st.chatJob) { return; }
        var text = chatBox.get().trim(); if (!text) { return; }
        var f = fields(); f.text = text; st.dirty = false;
        chatBox.set(''); chatSend.disabled = chatClear.disabled = true;
        bubble(text, 'user'); var wait = bubble('Claude is thinking...', 'note');
        st.chatFor = c.Rel; st.chatText = text;
        api.startJob('/api/review/chat', f, function (j) {
          if (j.State === 'running') { return; }
          var forRel = st.chatFor; st.chatJob = null; st.chatFor = '';
          var here = st.clip && st.clip.Rel === forRel; var r = j.Result;
          if (!here) { return; }
          chatSend.disabled = chatClear.disabled = false;
          if (r && r.ok) {
            var extra = [[String(r.reply || ''), 'bot', r.fillNow ? '' : String(r.fill || '')]];
            (r.saved || []).forEach(function (n) { if (n && String(n).indexOf('Noted for the app') !== 0) { extra.push([String(n), 'note', '']); } });
            // the reply is kept in the history by Chat-Clip.ps1; the page draws it from there, then this answer's buttons
            api.fetchJson('/api/review/chat?path=' + encodeURIComponent(forRel)).then(function (d) {
              ui.clear(chatLog); (d.Items || []).forEach(function (it, k) { var last = k === d.Items.length - 1; bubble(it.Text, it.Who, last && !r.fillNow ? it.Fill : ''); });
              extra.slice(1).forEach(function (x) { bubble(x[0], x[1], x[2]); });
              if (!d.Items || !d.Items.length) { bubble(extra[0][0], 'bot', extra[0][2]); }
              if (r.fillNow && r.fill) { applyPlan(String(r.fill)); }
            });
          } else {
            if (wait.parentNode) { wait.parentNode.removeChild(wait); }
            bubble(r && r.error ? String(r.error) : 'No answer came back. Try again.', 'note');
            if (!chatBox.get()) { chatBox.set(st.chatText); }
          }
        }, 1500).then(function (h) { st.chatJob = h; }, function (e) { if (wait.parentNode) { wait.parentNode.removeChild(wait); } bubble(msg(e), 'note'); chatSend.disabled = chatClear.disabled = false; st.chatFor = ''; });
      }
      function clearChat() {
        var c = st.clip; if (!c || st.chatJob) { return; }
        api.postJson('/api/review/chat-clear', { path: c.Rel }).then(function () { loadChat(); }, function (e) { status(msg(e), 'bad'); });
      }
      // Make it this way: the plan goes into the form, then Make clip is pressed for him, as today (Invoke-ChatPlan)
      function applyPlan(plan) {
        var c = st.clip; if (!c) { return; }
        var f = fields(); f.plan = plan;
        api.postJson('/api/review/chat-plan', f).then(function (a) {
          var d = a.data; if (!d.Did) { bubble(d.Said, 'note'); return; }
          fTitle.set(d.Title); fStory.set(d.Story); fRehook.set(d.Rehook); c.Payoff = d.Payoff; keepEnd(payText, d.PayoffText); setFormats(d.Formats || []); if (d.CaptionFrom) { cap.set(d.CaptionFrom); c.CaptionFrom = d.CaptionFrom; }
          st.dirty = false;
          return makeClip({ who: 'me' }).then(function (started) {
            var note = started ? ('The clip is being made with: ' + d.Did + '.') : ('The form was filled in (' + d.Did + ') but the clip was not made: ' + stl.root.textContent);
            bubble(started ? ('Making the clip now with: ' + d.Did + '. It will be in the Library, under Finished, in a few minutes.') : ('Filled in: ' + d.Did + '. Not made yet: ' + stl.root.textContent), 'note');
            return api.postJson('/api/review/chat-note', { path: c.Rel, text: note.substring(0, 600) });
          });
        }, function (e) { bubble(msg(e), 'note'); });
      }

      self._load = load; self._save = saveNow; self._pause = function () { block.pause(); }; self._st = st;
      // what a test probe reads
      window.ClipStudioReview = { state: st, load: load, showTab: showTab, block: block, openMore: function () { moreFold.open(true); }, fields: function () { return st.clip ? fields() : null; } };
      // TEST ONLY, for the pictures: ?rvtab=<tab> and ?rvmore=1 open a tab and the More fold on the first load (with -TestHooks only)
      var tq = new URLSearchParams(location.search); self._testOpen = (ClipStudio.shell && ClipStudio.shell.facts && ClipStudio.shell.facts.TestHooks) ? { tab: tq.get('rvtab'), more: tq.get('rvmore') === '1' } : null;
    },
    // Every visit: a recording asked for from another page (api.navigate('review', { rec })) is shown, else the list is read again (clips found since), as Enter-Page did.
    enter: function (params) {
      var want = params && params.rec ? String(params.rec) : '', clip = params && params.clip ? String(params.clip) : '';
      var st = this._st;
      var t = this._testOpen; this._testOpen = null;
      var p = want ? this._load(null, null, want) : (clip ? this._load(null, clip) : this._load(st.rec || null, st.clip ? st.clip.Rel : null));
      if (t && (t.tab || t.more)) { p = p.then(function (d) { if (t.tab) { window.ClipStudioReview.showTab(t.tab); } if (t.more) { window.ClipStudioReview.openMore(); } return d; }); }
      return p;
    },
    leave: function () { if (this._pause) { this._pause(); } if (this._save) { this._save(); } },
    menuStop: function () { return null; }
  });
})();
