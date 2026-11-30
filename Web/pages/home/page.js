// The Recordings page (the Home page of Clip-Home.ps1), as a page module. Every word and number comes from /api/home (Routes\home.ps1: the engine, and what Clip-Home.ps1
// computes, copied there). Three columns divided by hairlines, as today: the recordings; what came out of the chosen one with its one gold action; the Details tabs.
// The look follows the audit (sentence case, one level of box, no filler where a name belongs, no icon on the gold button, 44 px targets, the "Details" heading gone).
// Long work (Process stream, Find clips, Split into parts, the camera set-up, Claude's review, the setup check, feedback, updates, the gallery) is a job: started by a
// guarded POST, watched through /api/jobs/status, stopped through /api/jobs/cancel. Text is only ever set with textContent; elements only with createElement.
(function () {
  'use strict';
  ClipStudio.registerPage('home', {
    mount: function (root, api) {
      root.setAttribute('data-fluid', 'beside');      // a fluid page: it takes the width #content.fill gives it, and starts right of the open menu (app.css)
      var ui = api.ui, el = api.el, self = this;
      var st = { data: null, sig: '', chosen: null, detail: null, watchers: {}, ai: null, poll: 0, learnHoldUntil: 0, afterGen: 0, docWhich: null, updateApply: false, aiAsked: false, tab: 'stream' };

      function sayErr(e) { return api.say(e); }      // the shell's one rule for what a person reads when something did not work: the server's words or a plain sentence, never a raw error
      // the engine's "Pilot: Claude. Co-pilot: nobody." in words anyone gets
      function plainSeats(t) {
        var m = /^Pilot: (.+?)\. Co-pilot: (.*?)\.?$/.exec(String(t || '')); if (!m) { return t; }
        if (/^nobody$/i.test(m[2])) { return m[1] + ' is the main AI. No second AI.'; }
        var b = /^(.+?), (as backup|checking the pilot)$/.exec(m[2]);
        return b ? (m[1] + ' is the main AI. ' + b[1] + (b[2] === 'as backup' ? ' is the second AI, as backup.' : ' is the second AI, checking its work.')) : (m[1] + ' is the main AI. Second AI: ' + m[2] + '.');
      }
      function row(cls, kids) { return el('div', cls, kids || []); }

      // ---------- column 1: the recordings ----------
      var c1 = el('div', { cls: 'rc-col rc-c1', id: 'rc-recs-col' });
      var recHead = ui.sectionLabel('Your recordings'); recHead.id = 'rc-rec-head'; c1.appendChild(recHead);
      var recEmpty = ui.emptyLine('No recordings yet.', 'No recordings yet. They show up here when one lands in your recordings folder.'); recEmpty.id = 'rc-rec-empty'; recEmpty.hidden = true; c1.appendChild(recEmpty);
      var recDoor = el('div', { cls: 'rc-door', id: 'rc-rec-door' }); recDoor.hidden = true;
      var recWhere = el('p', 'ui-empty'); recDoor.appendChild(recWhere);
      var recOpen = ui.button('Open the folder', { onClick: function () { api.postJson('/api/home/open-folder', {}).then(function (r) { recNote.set(String(r && r.data && r.data.Said || 'Opened the folder.')); }, function (e) { recNote.set(sayErr(e), 'bad'); }); } });
      recOpen.id = 'rc-open-folder'; recDoor.appendChild(recOpen);
      var recSkipped = el('p', 'ui-empty'); recSkipped.id = 'rc-rec-skipped'; recDoor.appendChild(recSkipped);
      c1.appendChild(recDoor);
      var recScroll = el('div', { cls: 'rc-recs ui-scroll' });
      var recList = ui.list({ label: 'Your recordings', make: makeRecRow, onPick: function (it) { pick(it.Name); } });
      recList.root.id = 'rc-recs'; recScroll.appendChild(recList.root); c1.appendChild(recScroll);
      root.appendChild(c1);
      root.appendChild(el('div', { cls: 'rc-vrule', attrs: { 'aria-hidden': 'true' } }));

      function makeRecRow(it) {
        var b = el('button', { cls: 'ui-row rc-rec' }); b.type = 'button'; b.dataset.name = it.Name;
        var th = el('span', 'rc-thumb');
        if (it.HasThumb) { var im = el('img', { attrs: { alt: '' } }); im.src = '/api/home/thumb?name=' + encodeURIComponent(it.Name); th.appendChild(im); } else { ui.tip(th, 'No picture of this recording yet.'); }
        b.appendChild(th);
        var w = el('span', 'rc-words'); w.appendChild(el('span', 'title', it.When));
        var line = el('span', 'rc-line'); line.appendChild(el('span', 'rc-size', it.Size));
        (it.Chips || []).forEach(function (c) { line.appendChild(ui.chip(c.Text, c.Kind === 'on' ? 'rc-on' : '')); });
        w.appendChild(line); b.appendChild(w);
        b.setAttribute('aria-label', it.When + ', ' + it.Size + ', ' + (it.Chips || []).map(function (c) { return c.Text; }).join(', '));
        return b;
      }

      // ---------- column 2: what came out of the chosen recording ----------
      var c2 = el('div', { cls: 'rc-col rc-c2' });
      var outHead = ui.sectionLabel('What came out'); outHead.id = 'rc-out-head'; c2.appendChild(outHead);
      var countRow = el('div', { cls: 'rc-count', id: 'rc-count' }); var fig = el('span', { cls: 'rc-fig', id: 'rc-fig' }); var figWords = el('span', { cls: 'rc-fig-words', id: 'rc-fig-words' });
      countRow.appendChild(fig); countRow.appendChild(figWords); ui.tip(countRow, 'Finding clips again keeps the ones already found: they are set aside, not deleted.'); c2.appendChild(countRow);
      var splitLine = el('div', { cls: 'ui-sub rc-split', id: 'rc-split' }); c2.appendChild(splitLine);
      c2.appendChild(el('div', 'rc-hair'));
      var found = el('div', { cls: 'rc-found', id: 'rc-found', attrs: { role: 'list', 'aria-label': 'The clips found' } }); c2.appendChild(found);
            var mainSlot = el('div', 'rc-main-slot');
      var mainBtn = ui.mainButton('See found clips', { onClick: function () { if (mainBtn.dataset.act === 'review') { seeFound(); } else { startRec('process'); } } }); mainBtn.id = 'rc-main';
      mainSlot.appendChild(mainBtn); c2.appendChild(mainSlot);
      var recLineRow = el('div', 'rc-recline');
      var recNote = ui.statusLine(); recNote.root.id = 'rc-rec-note'; recLineRow.appendChild(recNote.root);
      var stopRec = ui.stopButton('Stop', { tip: 'Stop the work on this recording. Clips it has already made are kept.', onClick: function () { var w = st.watchers['rec:' + (st.chosen || '')]; if (w) { w.cancel().then(function () { recNote.set('Stopped.'); }, function (e) { recNote.set(sayErr(e), 'bad'); }); } } });
      stopRec.id = 'rc-stop'; stopRec.hidden = true; recLineRow.appendChild(stopRec); c2.appendChild(recLineRow);
      var b = {};
      var more = ui.fold('More', function (body) {
        var r0 = row('rc-btnrow'); r0.appendChild(b.other); body.appendChild(r0);
        var r1 = row('rc-btnrow'); r1.appendChild(b.find); r1.appendChild(b.split); body.appendChild(r1);
        var r2 = row('rc-btnrow'); r2.appendChild(b.made); r2.appendChild(b.settings); r2.appendChild(b.gallery); body.appendChild(r2);
        var r3 = row('rc-btnrow'); r3.appendChild(b.del); body.appendChild(r3);
      });
      more.root.id = 'rc-more';
      b.other = ui.button('Process stream', { onClick: function () { if (b.other.dataset.act === 'review') { seeFound(); } else { startRec('process'); } } }); b.other.id = 'rc-other';
      b.find = ui.button('Find clips', { tip: 'Search the chosen recording for clips, and nothing else. Clips already found or made for it are kept: they are set aside, not deleted.', onClick: function () { startRec('find'); } }); b.find.id = 'rc-find';
      b.split = ui.button('Split into parts', { tip: 'Cut the chosen recording into parts under 1 GB, with no quality change.', onClick: function () { startRec('split'); } }); b.split.id = 'rc-splitbtn';
      b.made = ui.button('Finished', { tip: 'Open the Library on the finished clips: watch them, then save, send to CapCut or delete.', onClick: function () { api.navigate('library', { view: 'finished' }); } }); b.made.id = 'rc-made';
      b.settings = ui.button('Settings', { onClick: function () { api.navigate('settings'); } }); b.settings.id = 'rc-settings';
      b.gallery = ui.button('Gallery', { tip: 'Builds one page where every clip can be played, and opens it in your browser.', onClick: function () { runJob('gallery', {}, galleryLine, function (j) { galleryLine.set(j.State === 'done' ? 'The gallery is open in your browser.' : 'The gallery could not be built.', j.State === 'done' ? '' : 'bad'); }); } }); b.gallery.id = 'rc-gallery';
      var binWord = 'the Recycle Bin';      // the machine's word for where a delete goes: the server sends it as Machine.Bin; until it does, today's word
      var delTip = function () { return 'Move the chosen recording to ' + binWord + '. Clips and parts already made from it are kept.'; };
      var delWrap = ui.confirmButton('Delete recording', { tip: delTip(), ask: 'Press again to delete it.', armedText: 'Press again to delete', onConfirm: deleteRec });
      b.del = delWrap; delWrap.button.id = 'rc-delete';
      var galleryLine = recNote;
      c2.appendChild(more.root);
      var summary = el('div', { cls: 'ui-sub rc-summary', id: 'rc-summary' }); c2.appendChild(summary);
      root.appendChild(c2);
      root.appendChild(el('div', { cls: 'rc-vrule', attrs: { 'aria-hidden': 'true' } }));

      // ---------- column 3: Details, one tab open at a time (no "Details" heading: it repeated the tabs, ruling 1) ----------
      var c3 = el('div', { cls: 'rc-col rc-c3' });
      var tabs = ui.tabs([
        { value: 'stream', text: 'After stream', tip: 'After each stream: what happens by itself once a stream ends.' },
        { value: 'ai', text: 'Your AI' },
        { value: 'better', text: 'Getting better', tip: 'Getting better: your rules, ideas for the app, updates.' },
        { value: 'activity', text: 'Activity' }
      ], { value: 'stream', fill: true, label: 'Details', onChange: showTab });
      tabs.root.id = 'rc-tabs'; c3.appendChild(tabs.root);
      var panes = {};
      ['stream', 'ai', 'better', 'activity'].forEach(function (k) { panes[k] = el('div', { cls: 'rc-pane', id: 'rc-pane-' + k, attrs: { role: 'tabpanel' } }); panes[k].hidden = k !== 'stream'; c3.appendChild(panes[k]); });
      root.appendChild(c3);
      function showTab(v) { st.tab = v; Object.keys(panes).forEach(function (k) { panes[k].hidden = k !== v; }); tabs.set(v); if (v === 'ai' && !st.aiAsked) { loadAi(); } }

      // After stream
      var P = panes.stream;
      var autoHl = ui.toggle({ text: 'Find clips automatically', sub: 'As set in Settings', on: true, onChange: function (on) { saveAfter('autoHighlights', on, function () { autoHl.set(!on); }); } });
      autoHl.root.id = 'rc-auto'; ui.tip(autoHl.root.querySelector('.ui-sub'), 'Cut, captioned and formatted as set in Settings'); P.appendChild(autoHl.root);
      P.appendChild(el('div', 'rc-hair'));
      P.appendChild(ui.sectionLabel('What you make', { tag: 'div', tip: 'Tells Claude what a good clip looks like for your kind of video, and how to write the headline and caption.' }));
      var kind = ui.segmented([{ value: 'gameplay', text: 'Gameplay' }, { value: 'reaction', text: 'Reactions' }, { value: 'talk', text: 'Talking' }, { value: 'other', text: 'Other' }],
        { value: 'gameplay', fill: true, label: 'What you make', onChange: function (v) { var was = st.data ? st.data.After.ContentKind : 'gameplay'; saveAfter('contentKind', v, function () { kind.set(was); }); } });
      kind.root.id = 'rc-kind'; P.appendChild(kind.root);
      var topicLab = el('label', { cls: 'ui-label rc-flabel', text: 'Game or topic', attrs: { for: 'rc-topic' } }); P.appendChild(topicLab);
      var topic = el('input', { cls: 'ui-input rc-topic', id: 'rc-topic', attrs: { maxlength: '40', type: 'text' } });
      ui.tip(topic, 'The game, show or subject your videos are about, for example GTA 6. Used in headlines, captions and the default hashtag. Leave empty if it varies.');
      topic.addEventListener('change', function () { var v = topic.value.trim(); if (st.data && v === st.data.After.Topic) { return; } saveAfter('topic', v, null); });
      P.appendChild(topic);
      var camBox = el('div', 'rc-cam'); camBox.appendChild(el('div', 'rc-hair'));
      var camRec = ui.toggle({ text: 'Record my camera on its own', sub: 'So clips can move you around freely', on: false, onChange: function (on) {
        saveAfter('camRecord', on, function (e) { camRec.set(false); if (e && e.status === 409) { camNote().textContent = sayErr(e); } });
      } });
      camRec.root.id = 'rc-camrec'; ui.tip(camRec.root, 'Records your camera as its own file while Streamlabs records, so clips can cut you out of your green screen and place you anywhere at any size (set where on the Brand tab). Needs a green screen and Streamlabs Desktop.');
      function camNote() { return camRec.root.querySelector('.ui-sub'); }
      camBox.appendChild(camRec.root);
      var camSetup = ui.button('Set up camera recording', { tip: 'Adds a camera-only scene to Streamlabs and points its Virtual Webcam at it. Your other scenes are not touched. Safe to press again.', onClick: function () {
        camNote().textContent = 'Talking to Streamlabs...';
        runJob('cam-setup', {}, camLine, function (j) { refresh(true); camLine.set(j.Result && j.Result.message ? j.Result.message : 'The camera set-up did not finish. Try again.', j.State === 'done' ? '' : 'bad'); });
      } });
      camSetup.id = 'rc-camsetup'; camSetup.classList.add('rc-wide'); camBox.appendChild(camSetup);
      var camLine = ui.statusLine(); camLine.root.id = 'rc-cam-line'; camBox.appendChild(camLine.root);
      P.appendChild(camBox);
      P.appendChild(el('div', 'rc-hair'));
      var splitLabel = ui.sectionLabel('Split the full recording into parts under 1 GB', { tag: 'div' }); splitLabel.classList.add('rc-sentence'); P.appendChild(splitLabel);
      var split = ui.segmented([{ value: 'ask', text: 'Ask me' }, { value: 'always', text: 'Always' }, { value: 'never', text: 'Never' }],
        { value: 'ask', fill: true, label: 'Split the full recording into parts under 1 GB', onChange: function (v) { var was = st.data ? st.data.After.SplitMode : 'ask'; saveAfter('splitAfterStream', v, function () { split.set(was); }); } });
      split.root.id = 'rc-splitmode'; P.appendChild(split.root);
      var afterLine = ui.statusLine(); afterLine.root.id = 'rc-after-line'; P.appendChild(afterLine.root);

      // Your AI
      var A = panes.ai;
      var seatText = el('div', { cls: 'rc-text', id: 'rc-seats' }); A.appendChild(seatText);
      var seatsBtn = ui.button('Choose the main AI and a second AI', { tip: 'Pick which AI does the work, and an optional second AI that backs it up or checks it. Claude, OpenAI, Gemini, or a free model on this computer.', onClick: function () { api.navigate('ai'); } });
      seatsBtn.id = 'rc-seatsbtn'; seatsBtn.classList.add('rc-wide'); A.appendChild(seatsBtn);
      var keyStatus = ui.statusLine(); keyStatus.root.id = 'rc-keystatus'; keyStatus.root.classList.add('rc-keystatus'); A.appendChild(keyStatus.root);
      var connect = ui.button('Connect with my Claude login', { tip: 'Signs the Claude tool on this computer in to your Claude account, in your browser. No API key needed.', onClick: function () {
        api.postJson('/api/home/connect', {}).then(function (r) { keyStatus.set(String(r && r.data && r.data.Status || '')); st.connectUntil = Date.now() + 600000; loadAi(); }, function (e) { keyStatus.set(sayErr(e), 'bad'); });
      } });
      connect.id = 'rc-connect'; connect.classList.add('rc-wide'); A.appendChild(connect);
      var keyToggle = el('button', { cls: 'rc-link', id: 'rc-keytoggle', text: 'Use a key instead' }); keyToggle.type = 'button'; keyToggle.hidden = true;
      keyToggle.addEventListener('click', function () { st.keyOpen = true; paintAi(); keyBox.focus(); }); A.appendChild(keyToggle);
      var keyMore = el('div', { id: 'rc-keymore' });
      keyMore.appendChild(el('label', { cls: 'ui-label rc-flabel', text: 'Or paste a key', attrs: { for: 'rc-keybox' } }));
      var keyBox = el('input', { cls: 'ui-input rc-keybox', id: 'rc-keybox', attrs: { type: 'password', autocomplete: 'off', spellcheck: 'false', maxlength: '220' } });
      ui.tip(keyBox, 'Paste your key here. It starts with sk-ant-'); keyMore.appendChild(keyBox);
      var keyRow = row('rc-btnrow rc-keyrow');
      var keySave = ui.button('Save key', { onClick: function () {
        api.postJson('/api/home/key-save', { key: keyBox.value }).then(function (a) { keyBox.value = ''; keyStatus.set(a.data.Status); loadAi(true); }, function (e) { keyStatus.set(sayErr(e), 'bad'); });
      } });
      keySave.id = 'rc-keysave';
      var keyTest = ui.button('Test', { onClick: function () {
        keyStatus.set('Testing...');
        api.postJson('/api/home/key-test', { key: keyBox.value }).then(function (a) { keyStatus.set(a.data.Status); }, function (e) { keyStatus.set(sayErr(e), 'bad'); });
      } });
      keyTest.id = 'rc-keytest';
      var keyRemove = ui.button('Remove', { onClick: function () {
        api.postJson('/api/home/key-remove', {}).then(function (a) { keyStatus.set((a.data && a.data.Status) || 'Key removed.'); loadAi(true); }, function (e) { keyStatus.set(sayErr(e), 'bad'); });
      } });
      keyRemove.id = 'rc-keyremove';
      keyRow.appendChild(keySave); keyRow.appendChild(keyTest); keyRow.appendChild(keyRemove); keyMore.appendChild(keyRow);
      var noStore = el('div', { cls: 'ui-sub', id: 'rc-nostore', text: 'Saving a key is not available on this computer yet.' }); noStore.hidden = true; keyMore.appendChild(noStore);
      var why = ui.fold('Why?', function (body) {
        var t = el('p', { cls: 'ui-sub rc-why', text: 'Connected, Claude judges each clip, titles it and trims it.' });
        ui.tip(t, 'Connected, Claude judges each clip, writes the headline and trims the clip. Your Claude login counts toward your plan\'s usage. A key is a long code from console.anthropic.com (an API key); it is billed separately.');
        body.appendChild(t);
        body.appendChild(el('p', { cls: 'ui-sub rc-why', text: 'Your login counts toward your plan. A key is billed separately.' }));
      });
      why.root.id = 'rc-why'; keyMore.appendChild(why.root);
      A.appendChild(keyMore);

      // Getting better
      var G = panes.better;
      var learn = ui.statusLine(); learn.root.id = 'rc-learn'; G.appendChild(learn.root);
      var g1 = row('rc-grid2');
      var rulesBtn = ui.button('My rules', { tip: 'Your standing rules for clips, one per line. Claude follows them when it picks clips, chats and makes changes. Edit freely.', onClick: function () { openDoc('rules'); } }); rulesBtn.id = 'rc-rules';
      var ideasBtn = ui.button('App ideas', { tip: 'Claude\'s latest review of the app, or the notes collected so far if there is no review yet.', onClick: function () { openDoc('ideas'); } }); ideasBtn.id = 'rc-ideas';
      var reviewBtn = ui.button('Claude\'s review', { tip: 'Claude looks at what you kept, deleted, changed and asked for, and writes how the app could be better. Takes a few minutes.', onClick: function () {
        reviewBtn.disabled = true; setLearn('Claude is reviewing the app. A few minutes.');
        runJob('review', {}, null, function (j) {
          reviewBtn.disabled = false;
          if (j.State === 'done' && j.Result && j.Result.ok) { setLearn(''); refresh(true); openDoc('ideas'); }
          else { setLearn(j.Result && j.Result.message ? j.Result.message : 'The review did not finish. The reason is under Activity.', 'bad'); }
        }, function () { reviewBtn.disabled = false; });
      } });
      reviewBtn.id = 'rc-review';
      var setupBtn = ui.button('Check setup', { tip: 'Checks that everything Clip Studio needs is on this computer and switched on, and says what to fix.', onClick: function () {
        setupBtn.disabled = true; setLearn('Checking this computer...');
        runJob('setup', {}, null, function (j) {
          setupBtn.disabled = false;
          if (!j.Result) { setLearn('The setup check did not finish. Try again.', 'bad'); return; }
          setLearn(String(j.Result.summary || ''));
          if (Number(j.Result.problems) > 0) { openDoc('setup'); }
        }, function () { setupBtn.disabled = false; });
      } });
      setupBtn.id = 'rc-setup';
      g1.appendChild(rulesBtn); g1.appendChild(ideasBtn); g1.appendChild(reviewBtn); g1.appendChild(setupBtn); G.appendChild(g1);
      // the in-page editor for what opens in Notepad today
      var doc = el('div', { cls: 'rc-doc', id: 'rc-doc' }); doc.hidden = true;
      var docHead = ui.sectionLabel('', { tag: 'div' }); docHead.id = 'rc-doc-head'; doc.appendChild(docHead);
      var docText = el('textarea', { cls: 'ui-input rc-doc-text', id: 'rc-doc-text', attrs: { rows: '7', spellcheck: 'true', 'aria-labelledby': 'rc-doc-head' } }); doc.appendChild(docText);
      var docRow = row('rc-btnrow');
      var docSave = ui.button('Save', { onClick: function () {
        api.postJson('/api/home/doc-save', { which: st.docWhich, text: docText.value }).then(function (a) { docLine.set(a.changed ? 'Saved.' : 'Nothing changed.'); if (a.data && a.data.Learning) { setLearn(''); learn.set(a.data.Learning.Text); } }, function (e) { docLine.set(sayErr(e), 'bad'); });
      } });
      docSave.id = 'rc-doc-save';
      var docClose = ui.button('Close', { onClick: function () { doc.hidden = true; st.docWhich = null; } }); docClose.id = 'rc-doc-close';
      docRow.appendChild(docSave); docRow.appendChild(docClose); doc.appendChild(docRow);
      var docLine = ui.statusLine(); doc.appendChild(docLine.root);
      G.appendChild(doc);
      G.appendChild(el('div', 'rc-hair'));
      var fbRow = row('rc-fbrow');
      var fbBox = el('input', { cls: 'ui-input', id: 'rc-fb', attrs: { type: 'text', maxlength: '600', 'aria-label': 'Feedback' } });
      ui.tip(fbBox, 'What is broken, confusing or missing? It goes to the shared list everyone who uses Clip Studio reports to.');
      fbRow.appendChild(fbBox);
      // Send feedback sends nothing by itself: Send-Feedback.ps1 opens the report in the browser, filled in, and he presses Submit there (that is its confirm step), so one press, as today.
      var fbSend = ui.button('Send feedback', { tip: 'Opens the report in your browser, filled in. You press Submit there.', onClick: function () {
        var t = fbBox.value.trim(); if (!t) { setLearn('Type what is wrong or missing in the box first.'); return; }
        runJob('feedback', { text: t }, null, function (j) { if (j.Result && j.Result.ok) { fbBox.value = ''; } setLearn(j.Result && j.Result.message ? j.Result.message : 'The feedback could not be saved. Try again.', j.Result && j.Result.ok ? '' : 'bad'); });
      } });
      fbSend.id = 'rc-fbsend'; fbRow.appendChild(fbSend); G.appendChild(fbRow);
      var upd = ui.button('Check for updates', { tip: 'Looks for a newer Clip Studio in the shared project and installs it. Your clips, settings and look are kept.', onClick: function () { doUpdate(); } });
      upd.id = 'rc-update'; upd.classList.add('rc-upd'); G.appendChild(upd);
      function doUpdate() {
        var apply = st.updateApply; upd.disabled = true;
        setLearn(apply ? 'Installing the update...' : 'Checking for a newer version...');
        runJob('update', { apply: apply }, null, function (j) {
          var u = j.Result; upd.disabled = false;
          st.updateApply = !!(u && u.available && !u.applied);
          upd.setText(st.updateApply ? 'Install update' : 'Check for updates');
          setLearn(u ? String(u.message || '') : 'The update check did not finish. Try again.', u ? '' : 'bad');
        }, function () { upd.disabled = false; });
      }

      // Activity
      var actList = el('div', { cls: 'rc-activity', id: 'rc-activity', attrs: { role: 'list', 'aria-label': 'Activity' } }); panes.activity.appendChild(actList);

      // ---------- drawing ----------
      function setLearn(t, kind2) { if (t) { st.learnHoldUntil = Date.now() + 20000; learn.set(t, kind2); } else { st.learnHoldUntil = 0; if (st.data) { learn.set(st.data.Learning.Text); } } }
      function draw(d, stale) {
        if (d.Machine && d.Machine.Bin && String(d.Machine.Bin) !== binWord) { binWord = String(d.Machine.Bin); ui.tip(delWrap.button, delTip()); }
        if (stale && st.data) { d.After = st.data.After; }
        st.data = d;
        recHead.textContent = 'Your recordings [' + d.Count + ']'; ui.tip(recHead, 'Recordings are read from ' + d.Folder);
        var sig = JSON.stringify(d.Recordings);
        if (sig !== st.sig) {
          st.sig = sig;
          var keep = document.activeElement && recList.root.contains(document.activeElement);
          recList.setItems(d.Recordings);
          recEmpty.hidden = d.Recordings.length > 0; recScroll.hidden = d.Recordings.length === 0;
          ui.tip(recEmpty, 'No recordings yet. They show up here when one lands in ' + (d.Folder || 'your recordings folder') + '.');
          if (d.EmptyHint) { ui.tip(recEmpty, d.EmptyHint); }
          recDoor.hidden = !d.CanOpenFolder || (d.Recordings.length > 0 && !d.Skipped);
          recWhere.textContent = 'Your recordings folder is ' + d.Folder + '.';
          recSkipped.hidden = !d.Skipped; ui.tip(recSkipped, (d.SkippedNames || []).join(', '));
          // the skipped line is the server's own sentence (SkippedLine, AMBER's words, 8:31 pm 11-29) when it sends one; until it does, the line the page built before. The file names stay in the tip.
          recSkipped.textContent = !d.Skipped ? '' : (d.SkippedLine ? String(d.SkippedLine) : ((d.Skipped === 1 ? '1 video here is not listed. ' : d.Skipped + ' videos here are not listed. ') + d.ExpectedName + '.'));
          var i = 0; d.Recordings.forEach(function (r, k) { if (r.Name === st.chosen) { i = k; } });
          if (d.Recordings.length) { recList.choose(i); if (keep) { recList.root.children[i].focus(); } pick(d.Recordings[i].Name, true); } else { st.chosen = null; drawDetail(null); }
        } else if (st.chosen) { pick(st.chosen, true); }
        summary.textContent = d.Summary;
        // the After stream controls take the server's values only from an answer asked for after the last change he made (an older answer would undo his change on the page)
        var a = d.After;
        if (!stale) { autoHl.set(a.AutoHighlights); kind.set(a.ContentKind); split.set(a.SplitMode); if (document.activeElement !== topic) { topic.value = a.Topic; } }
        camBox.hidden = !d.Machine.CamRecording; if (!stale) { camRec.set(a.CamOn); }
        if (camNote().textContent !== 'Talking to Streamlabs...' || !st.watchers['cam-setup']) { camNote().textContent = a.CamNote; }
        seatText.textContent = plainSeats(d.Seats);
        if (Date.now() > st.learnHoldUntil) { learn.set(d.Learning.Text); }
        ui.clear(actList);
        if (!d.Activity.length) { actList.appendChild(ui.emptyLine('Nothing in the log yet.')); }
        d.Activity.forEach(function (l) { var m = /^(\d{1,2}:\d{2} [ap]m)\s+(.*)$/.exec(l); var r = el('div', { cls: 'rc-act', attrs: { role: 'listitem' } }); if (m) { r.appendChild(el('span', 'rc-act-t', m[1])); r.appendChild(el('span', 'rc-act-s', m[2])); } else { r.textContent = l; } ui.tip(r, l); actList.appendChild(r); });
        (d.Jobs || []).forEach(attachJob);
      }
      function pick(name, quiet) {
        if (name !== st.chosen) { delWrap.disarm(); if (!quiet) { recNote.set(''); } }
        st.chosen = name;
        var it = st.data ? st.data.Recordings.filter(function (r) { return r.Name === name; })[0] : null;
        if (!it) { drawDetail(null); return; }
        outHead.textContent = 'From ' + it.When;
        api.fetchJson('/api/home/rec?name=' + encodeURIComponent(name)).then(function (det) { if (st.chosen === name) { drawDetail(det); } }, function (e) { if (st.chosen === name) { recNote.set(sayErr(e), 'bad'); } });
      }
      function drawDetail(det) {
        st.detail = det; ui.clear(found);
        var has = !!det;
        [b.other, b.find, b.split, delWrap.button].forEach(function (x) { x.disabled = !has; });
        mainBtn.disabled = !has;
        if (!has) { outHead.textContent = 'What came out'; fig.textContent = ''; figWords.textContent = 'No recording'; splitLine.textContent = ''; mainBtn.setText('Process stream'); mainBtn.dataset.act = 'process'; stopRec.hidden = true; return; }
        var m = /^(\d+) (.*)$/.exec(det.CountText);
        if (m) { fig.textContent = m[1]; figWords.textContent = m[2]; } else { fig.textContent = ''; figWords.textContent = det.CountText; }
        splitLine.textContent = det.SplitText;
        det.Clips.forEach(function (c) {
          var r = el('div', { cls: 'rc-clip', attrs: { role: 'listitem' } });
          r.appendChild(el('span', 'rc-at', c.At));
          var name = c.Title || c.Song;
          var t = el('span', 'rc-ct' + (name ? '' : ' none'), name || 'No headline or song on record');
          if (!c.Title && c.Song) { ui.tip(t, 'No headline yet. The song: ' + c.Song); }
          r.appendChild(t); found.appendChild(r);
        });
        if (det.More) { found.appendChild(el('div', { cls: 'rc-clip rc-more-n', text: 'and ' + det.More + ' more', attrs: { role: 'listitem' } })); }
        if (det.Unreadable) { found.appendChild(ui.emptyLine('Its clips could not be read.', 'The list of its clips could not be read.')); }
        // One main action: See found clips once it has clips, Process stream before that; the other one waits under More (Clip-Home.ps1 Set-MainAction).
        var hasClips = det.Highlights > 0;
        mainBtn.setText(hasClips ? 'See found clips' : 'Process stream'); mainBtn.dataset.act = hasClips ? 'review' : 'process';
        ui.tip(mainBtn, hasClips ? 'Opens Found clips for this recording.' : 'Finds the clips in this recording and, if it is over 1 GB and not split yet, cuts it into parts under 1 GB. This is what happens by itself after a stream.');
        b.other.setText(hasClips ? 'Process stream' : 'See found clips'); b.other.dataset.act = hasClips ? 'process' : 'review';
        ui.tip(b.other, hasClips ? 'Finds the clips in this recording and, if it is over 1 GB and not split yet, cuts it into parts under 1 GB. This is what happens by itself after a stream.' : 'Opens Found clips for this recording.');
        b.split.disabled = !det.Splittable;
        var w = st.watchers['rec:' + det.Name]; stopRec.hidden = !w;
        if (det.JobId && !w) { attachJob({ Id: det.JobId, Kind: 'home.process', Key: det.Name }); }
      }

      // ---------- actions ----------
      function seeFound() { if (st.chosen) { var it = st.data.Recordings.filter(function (r) { return r.Name === st.chosen; })[0]; api.navigate('review', { rec: it ? it.Base : '' }); } }
      function saveAfter(key, value, undo) {
        afterLine.set(''); st.afterGen++;
        return api.postJson('/api/home/after', { key: key, value: value }).then(function (a) {
          if (a.data && a.data.After && st.data) { st.data.After = a.data.After; camNote().textContent = a.data.After.CamNote; }
          if (a.changed) { api.toast('Saved.'); }
        }, function (e) { if (undo) { undo(e); } if (!(key === 'camRecord' && e.status === 409)) { afterLine.set(sayErr(e), 'bad'); } });
      }
      function recWords(what) { return what === 'split' ? 'Splitting' : (what === 'find' ? 'Finding clips' : 'Processing'); }
      function startRec(what) {
        var name = st.chosen; if (!name) { return; }
        recNote.set('Starting...');
        api.startJob('/api/home/process', { name: name, what: what }, function (j) { recUpdate(name, j); }, 1500).then(function (w) {
          st.watchers['rec:' + name] = w; if (st.chosen === name) { stopRec.hidden = false; recNote.set(recWords(what) + ' started.'); }
        }, function (e) { recNote.set(e.status === 409 ? 'Already working on this recording.' : sayErr(e), e.status === 409 ? '' : 'bad'); });
      }
      function recUpdate(name, j) {
        var mine = st.chosen === name;
        if (j.State === 'running') { if (mine) { recNote.set(j.Progress || 'Working...'); stopRec.hidden = false; } return; }
        delete st.watchers['rec:' + name];
        if (mine) {
          stopRec.hidden = true;
          if (j.State === 'done') { recNote.set('Done.'); } else if (j.State === 'cancelled') { recNote.set('Stopped.'); } else { recNote.set('It stopped with an error (exit ' + j.ExitCode + '). See Activity.', 'bad'); }
        }
        refresh(true);
      }
      function attachJob(j) {
        if (j.Kind === 'home.process') {
          var k = 'rec:' + j.Key; if (st.watchers[k]) { return; }
          st.watchers[k] = api.watchJob(j.Id, function (v) { recUpdate(j.Key, v); }, 1500);
        }
      }
      // A job of the Details tabs: one at a time per kind; its line shows the progress, then done() gets the ended job.
      function runJob(name, body, line, done, failed) {
        if (st.watchers[name]) { return; }
        api.startJob('/api/home/' + name, body, function (j) {
          if (j.State === 'running') { if (line) { line.set(j.Progress || 'Working...'); } else { setLearn(j.Progress || 'Working...'); } return; }
          delete st.watchers[name]; done(j);
        }, 1500).then(function (w) { st.watchers[name] = w; }, function (e) {
          if (failed) { failed(e); }
          var t = e.status === 409 ? 'Already working on this.' : sayErr(e);
          if (line) { line.set(t, 'bad'); } else { setLearn(t, 'bad'); }
        });
      }
      function deleteRec() {
        var name = st.chosen; if (!name) { return; }
        api.postJson('/api/home/delete', { name: name }).then(function (r) { recNote.set(String(r && r.data && r.data.Said || 'Deleted.')); refresh(true); }, function (e) { recNote.set(sayErr(e), e.status === 501 ? '' : 'bad'); });
      }
      function openDoc(which) {
        api.fetchJson('/api/home/doc?which=' + which).then(function (d) {
          st.docWhich = d.Editable ? which : null; doc.hidden = false; docLine.set('');
          docHead.textContent = (which === 'rules' ? 'My rules' : which === 'ideas' ? (d.File === 'app-review.md' ? 'Claude\'s review' : 'App ideas') : 'Setup check') + ' (' + d.File + ')';
          docText.value = d.Text; docText.readOnly = !d.Editable; docSave.hidden = !d.Editable;
          docText.focus();
        }, function (e) { setLearn(sayErr(e), 'bad'); });
      }
      function loadAi(force) {
        if (st.aiLoading && !force) { return st.aiLoading; }
        st.aiAsked = true; if (!st.ai) { keyStatus.set('Asking the Claude tool...'); }
        st.aiLoading = api.fetchJson('/api/home/ai').then(function (a) { st.aiLoading = null; st.ai = a; paintAi(); return a; }, function (e) { st.aiLoading = null; keyStatus.set(sayErr(e), 'bad'); });
        return st.aiLoading;
      }
      function paintAi() {
        var a = st.ai; if (!a) { return; }
        keyStatus.set(a.Status); seatText.textContent = plainSeats(a.Seats);
        connect.setText(a.ConnectText); connect.disabled = !a.Installed;
        var tidy = a.KeyTidy && !st.keyOpen;
        keyMore.hidden = tidy; keyToggle.hidden = !tidy;
        keyRemove.disabled = !a.KeySaved;
        keySave.hidden = !a.KeyStore; keyRemove.hidden = !a.KeyStore; noStore.hidden = a.KeyStore;
      }
      function refresh(force) {
        var gen = st.afterGen;
        return api.fetchJson('/api/home').then(function (d) { if (force) { st.sig = ''; } draw(d, gen !== st.afterGen); return d; }, function (e) { recNote.set(sayErr(e), 'bad'); });
      }
      function tick() {
        if (!api.isCurrent() || document.hidden) { return; }
        refresh(false);
        if (st.connectUntil && Date.now() < st.connectUntil && st.tab === 'ai') { loadAi(true).then(function (a) { if (a && a.LoggedIn) { st.connectUntil = 0; } }); }
      }

      self._enter = function () {
        clearInterval(st.poll); st.poll = setInterval(tick, 4000);
        // Your AI is asked once at the start, as today; a tab with nothing connected opens itself (Clip-Home.ps1 Show-KeyStatus)
        var first = !st.data;
        return refresh(true).then(function () { if (first) { loadAi().then(function (a) { if (a && a.OpenAiTab && st.tab === 'stream') { showTab('ai'); } }); } });
      };
      self._leave = function () { clearInterval(st.poll); st.poll = 0; };
      window.ClipStudioHome = { state: st, refresh: refresh, showTab: showTab };      // for the tests' headless probe (it reads, it never writes)
    },
    enter: function () { return this._enter(); },
    leave: function () { this._leave(); },
    menuStop: function () { return null; }
  });
})();
