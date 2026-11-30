// The Post page (Post-Queue.ps1), as a page module: the clips saved as ready to post, one at a time onto TikTok. Every word and number of data comes from /api/post
// (Routes\post.ps1: the engine's Post-Rule.ps1 and faithful copies of Post-Queue.ps1's own functions). The words are today's, shortened where the audit asks (12 words
// shown, the full sentence in the tooltip). Posting shows the confirm step first (press again), as does Post it anyway.
// Text is only ever set with textContent; elements only with createElement (through api.el and the components).
(function () {
  'use strict';
  var POLL_MS = 3000;      // today's 3 s timer (Post-Queue.ps1 $watch)

  ClipStudio.registerPage('post', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el;
      root.setAttribute('data-fluid', 'beside');      // this page fills whatever column it is given: the shell widens #content while it is shown, and sets --menu-beside for the open panel
      var st = { data: null, items: [], cur: null, dirty: false, setting: false, postWhenReady: null, askedFor: null, posting: null, drafts: {}, armed: 0, sig: '', gsig: '', poll: 0, entered: false, lastCopy: '' };
      function $(id) { return document.getElementById(id); }
      function enc(s) { return encodeURIComponent(String(s)); }

      // ---------- the head: the page's name and the summary under it ----------
      var head = el('div', { id: 'po-head' });
      head.appendChild(el('h1', { id: 'po-title', text: 'Clips to post' }));
      var summary = el('div', { id: 'po-summary' }); head.appendChild(summary);
      root.appendChild(head);

      // ---------- in: the queue ----------
      var listCol = el('div', { id: 'po-listcol', cls: 'ui-scroll' });
      var list = ui.list({ label: 'Clips to post', onPick: function (it) { pick(it.data, true); }, make: makeRow });
      list.root.id = 'po-list';
      listCol.appendChild(list.root);
      root.appendChild(listCol);
      root.appendChild(el('div', { cls: 'po-vrule one', attrs: { 'aria-hidden': 'true' } }));
      function makeRow(it) {
        var q = it.data;
        var b = el('button', { cls: 'ui-row po-row' }); b.type = 'button';
        b.appendChild(el('span', 'title', q.Title || q.Name));
        b.appendChild(el('span', 'ui-sub', (q.Layout ? q.Layout + ', saved ' : 'Saved ') + q.SavedText));
        // 'Passed 14 of 14 checks' is said once, under the monitor (AMBER 8:31 pm). A row repeats its line only when the rule holds the clip back: that is the one thing
        // the list must show without opening the clip.
        if (!q.Gate.Ok) { b.appendChild(el('span', 'po-gate bad', q.Gate.Line)); }
        ui.tip(b, q.Gate.Why);
        return b;
      }

      // ---------- out: the clip, and the one main action ----------
      var media = el('div', { id: 'po-media' });
      var block = ui.videoBlock({ onError: function () { block.note.textContent = 'Can\'t play this here. Use Show file.'; block.note.hidden = false; } });
      block.root.id = 'po-frame'; block.video.id = 'po-video'; block.poster.id = 'po-poster'; block.note.id = 'po-note';
      block.video.loop = true;      // today's MediaEnded starts it again
      block.picture.addEventListener('click', function () { if (st.cur) { block.toggle(); } });
      media.appendChild(block.root);
      var gateNote = el('div', { id: 'po-gatenote' }); media.appendChild(gateNote);
      // The gold button takes two presses (ui.mainButton confirm). before() runs on the first press: the rule, then Claude's question; false = no arming yet.
      var postConfirm = { armedText: 'Post to TikTok: press again', ask: '', before: beforePost };
      var postB = ui.mainButton('Post to TikTok', { onClick: pressPost, confirm: postConfirm, tip: 'Uses the drafted caption (waits for it if Claude is still writing), copies it, opens TikTok\'s upload page.' });
      postB.id = 'po-post'; media.appendChild(postB); media.appendChild(postB.askLine);
      var status = ui.statusLine(); status.root.id = 'po-status'; media.appendChild(status.root);
      var showB = ui.button('Show file', { onClick: showFile }); showB.id = 'po-show';
      var doneB = ui.button('Mark posted', { onClick: markPosted, tip: 'Takes it off this list and files it with the clips you have already posted. Press it after you post by hand.' }); doneB.id = 'po-done';
      var anyway = ui.confirmButton('Post it anyway', { plain: true, ask: 'Press again: your call, written in its history.', tip: 'Your call: overrules the rule for this one clip. It is written in the clip\'s history as yours. Nothing is posted until you press Post.', onConfirm: postAnyway });
      anyway.id = 'po-anyway-wrap'; anyway.button.id = 'po-anyway';
      var more = ui.fold('More', function (body) {
        var row = el('div', 'po-pair'); row.appendChild(showB); row.appendChild(doneB); body.appendChild(row); body.appendChild(anyway);
      }, { open: false });
      more.root.id = 'po-more'; more.root.querySelector('button').id = 'po-more-btn';
      media.appendChild(more.root);
      root.appendChild(media);
      root.appendChild(el('div', { cls: 'po-vrule two', attrs: { 'aria-hidden': 'true' } }));

      // ---------- details: the inspector with two tabs ----------
      var insp = el('div', { id: 'po-insp' });
      var tabs = ui.tabs([{ value: 'caption', text: 'Caption' }, { value: 'settings', text: 'Settings' }], { value: 'caption', label: 'Caption or settings', onChange: showTab });
      tabs.root.id = 'po-tabs'; insp.appendChild(tabs.root);
      var capTab = el('div', { id: 'po-tab-caption', attrs: { role: 'tabpanel' } });
      capTab.appendChild(ui.sectionLabel('Caption', { tip: 'Written by Claude: hook, search-friendly description and hashtags. Edit freely.' }));
      var cap = ui.textField({ multiline: true, rows: 7, ariaLabel: 'Caption', maxLength: 4000, onInput: function () { if (!st.setting) { st.dirty = true; } } });
      cap.root.id = 'po-caption-field'; cap.input.id = 'po-caption'; capTab.appendChild(cap.root);
      var draftNote = el('div', { id: 'po-draftnote', cls: 'ui-sub' }); capTab.appendChild(draftNote);
      var whyText = el('div', { id: 'po-whytext', cls: 'ui-sub' });
      var why = ui.fold('Why?', function (body) { body.appendChild(whyText); }, { open: false }); why.root.id = 'po-why'; why.root.querySelector('button').id = 'po-why-btn'; capTab.appendChild(why.root);
      // Claude's questions: one level of box, so a hairline above it, not a box round it (the audit, ruling 2)
      var askBlock = el('div', { id: 'po-askblock' });
      askBlock.appendChild(el('div', { id: 'po-askhead', text: 'Claude has a question:' }));
      var askText = el('div', { id: 'po-asktext' }); askBlock.appendChild(askText);
      var askRow = el('div', 'po-askrow');
      var answer = ui.textField({ ariaLabel: 'Your answer', maxLength: 1000 }); answer.root.id = 'po-answer-field'; answer.input.id = 'po-answer'; ui.tip(answer.input, 'Answer in a few words. Leave out anything you don\'t know.');
      var answerB = ui.button('Answer and redraft', { onClick: answerRedraft }); answerB.id = 'po-answerbtn';
      askRow.appendChild(answer.root); askRow.appendChild(answerB); askBlock.appendChild(askRow);
      capTab.appendChild(askBlock);
      var tags = ui.textField({ label: 'Always add these hashtags:', maxLength: 500, onChange: function () { savePrefs({ always: tags.get() }); } });
      tags.root.id = 'po-tags-field'; tags.input.id = 'po-tags'; capTab.appendChild(tags.root);
      var pair = el('div', 'po-pair');
      var redraftB = ui.button('Redraft', { onClick: redraft, tip: 'Ask Claude for a fresh caption and hashtags.' }); redraftB.id = 'po-redraft';
      var copyB = ui.button('Copy caption', { onClick: copyCaption }); copyB.id = 'po-copy';
      pair.appendChild(redraftB); pair.appendChild(copyB); capTab.appendChild(pair);
      insp.appendChild(capTab);

      var setTab = el('div', { id: 'po-tab-settings', attrs: { role: 'tabpanel' } }); setTab.hidden = true;
      var autoPost = ui.toggle({ text: 'Post for me', tip: 'Off: Post copies the caption, opens TikTok and shows you the file to drag in. On: Clip Studio drives its own signed-in TikTok window and posts for you. TikTok does not allow posting this way, so it could put your account at risk. Your choice.',
        onChange: function (on) { savePrefs({ autoPost: on }); showAutoParts(); setStatus(on ? 'Post for me is on. At your own risk.' : 'Post for me is off. You finish on TikTok.', 'On: Clip Studio posts through its own TikTok window. TikTok does not allow this, so it could put your account at risk. Off: Post copies the caption and opens TikTok for you to finish.'); } });
      autoPost.root.id = 'po-autopost-row'; autoPost.button.id = 'po-autopost';
      var autoOpen = ui.toggle({ text: 'Open when a clip is ready to post', tip: 'When a new clip is marked ready to post, this window opens on its own (after your stream if you\'re live).',
        onChange: function (on) { savePrefs({ autoOpen: on }); setStatus(on ? 'Opens by itself when a clip is ready.' : 'Open it from the Post tab.'); } });
      autoOpen.root.id = 'po-autoopen-row'; autoOpen.button.id = 'po-autoopen';
      // "Quiet trending sound" is renamed by the audit (tell 8, ruling 16)
      var sound = ui.toggle({ text: 'Trending sound, turned down', tip: 'Used when Post for me is on. Posting adds a sound from TikTok\'s For You suggestions (a GTA one when there is one), turned down to 1% (-40 dB) so it isn\'t heard.',
        onChange: function (on) { savePrefs({ sound: on }); } });
      sound.root.id = 'po-sound-row'; sound.button.id = 'po-sound';
      var windowB = ui.button('TikTok window', { onClick: openWindow, tip: 'Used when Post for me is on. Opens Clip Studio\'s own TikTok window, where posting happens. Sign in there once.' }); windowB.id = 'po-window';
      [autoPost.root, autoOpen.root, sound.root].forEach(function (r) { setTab.appendChild(r); });
      setTab.appendChild(windowB);
      var canNote = el('p', { cls: 'ui-sub', id: 'po-can-note' }); canNote.hidden = true; setTab.appendChild(canNote);      // why Post for me is not offered on this machine (GET /api/post Can)
      insp.appendChild(setTab);
      root.appendChild(insp);

      // ---------- drawing ----------
      function showTab(v) { capTab.hidden = v !== 'caption'; setTab.hidden = v !== 'settings'; }
      function setStatus(t, tipText, kind) { status.set(t, kind); if (tipText) { ui.tip(status.root, tipText); } else { status.root.removeAttribute('title'); status.root.removeAttribute('aria-description'); } }
      function setCaption(t) { st.setting = true; cap.set(t); st.setting = false; st.dirty = false; }
      function showAutoParts() { var on = autoPost.get(); sound.setDisabled(!on); windowB.disabled = !on; }
      function find(name) { for (var i = 0; i < st.items.length; i++) { if (st.items[i].Name === name) { return st.items[i]; } } return null; }
      function drawSummary(d) { summary.textContent = d.Summary.Text; if (d.Summary.Tip) { ui.tip(summary, d.Summary.Tip); } else { summary.removeAttribute('title'); } }
      // COPIED in spirit from Post-Queue.ps1:208-216 (Show-Gate) and 280 (what is off with nothing waiting)
      function drawGate() {
        var q = st.cur, any = st.items.length > 0;
        [copyB, showB, doneB, redraftB].forEach(function (b) { b.disabled = !any; });
        postB.disabled = !any || !!st.posting;
        if (!q) { anyway.hidden = true; redraftB.hidden = false; redraftB.disabled = true; gateNote.textContent = ''; gateNote.removeAttribute('title'); return; }
        var ok = !!q.Gate.Ok;
        anyway.hidden = ok; redraftB.hidden = !ok;      // no caption is drafted for a clip the rule refuses, and the button makes room
        gateNote.textContent = q.Gate.Line || ''; gateNote.className = ok ? '' : 'bad'; ui.tip(gateNote, q.Gate.Why);      // "Nobody has listened." goes (the audit, ruling 14)
        if (!ok) { more.open(true); }
      }
      function drawDraft() {
        var q = st.cur; if (!q) { draftNote.textContent = ''; why.root.hidden = true; askBlock.hidden = true; return; }
        var d = q.Draft;
        if (d.Ready && !st.dirty) { setCaption(d.Caption); }
        draftNote.textContent = st.drafts[q.Name] ? (st.drafts[q.Name].note || 'Claude is writing the caption (about a minute)...') : d.Note;
        whyText.textContent = d.Why || ''; why.root.hidden = !(d.Ready && d.Why);
        askBlock.hidden = !(d.Ask && !st.drafts[q.Name]);
        askText.textContent = (d.Questions || []).map(function (s) { return '- ' + s; }).join('\n');
      }
      function loadMedia(q, play) {
        block.pause(); block.note.hidden = true; block.poster.hidden = true;
        // POST TO TIKTOK is off until a clip is there; its reason is this line, as today (read out with the button)
        if (!q) { block.video.removeAttribute('src'); block.video.load(); block.picture.hidden = true; block.note.textContent = 'Press Ready to post in the Library.'; block.note.hidden = false; postB.setAttribute('aria-describedby', 'po-note'); return; }
        postB.removeAttribute('aria-describedby'); block.picture.hidden = false;
        block.loadUrl('/api/post/clip?name=' + enc(q.Name), '/api/post/still?name=' + enc(q.Name));
        if (play) { block.play(); }
      }
      // A clip is chosen (today's List SelectionChanged): its draft, or its title as the caption and a draft started; the clip plays.
      function pick(q, fromUser) {
        var same = st.cur && q && st.cur.Name === q.Name;
        st.cur = q; if (!same) { st.dirty = false; st.armedOff && st.armedOff(); }
        if (!q) { setCaption(''); loadMedia(null); drawGate(); drawDraft(); return; }
        if (!same) {
          if (!q.Draft.Ready) { setCaption(q.Title); if (!q.Draft.Writing) { startDraft(q, false, ''); } }
          loadMedia(q, fromUser);
          setStatus('');
        }
        drawGate(); drawDraft();
      }
      function draw(d, keep) {
        st.data = d; st.items = d.Queue || [];
        drawSummary(d);
        tags.set(d.Prefs.always); autoPost.set(!!d.Prefs.autoPost); autoOpen.set(!!d.Prefs.autoOpen); sound.set(!!d.Prefs.sound); showAutoParts();
        var can = !(d.Can && d.Can.PostForMe === false); autoPost.root.hidden = !can; sound.root.hidden = !can; windowB.hidden = !can; canNote.hidden = can; canNote.textContent = can ? '' : String(d.Can.PostForMeSaid || '');
        list.setItems(st.items.map(function (q) { return { data: q }; }));
        st.sig = st.items.map(function (q) { return q.Name; }).join('|'); st.gsig = st.items.map(function (q) { return q.Gate.Line; }).join('|');
        var k = -1; if (keep) { for (var i = 0; i < st.items.length; i++) { if (st.items[i].Name === keep) { k = i; } } }
        if (k < 0 && st.items.length) { k = 0; }
        if (k >= 0) { list.choose(k); var q = st.items[k]; if (st.cur && st.cur.Name === q.Name) { st.cur = q; drawGate(); drawDraft(); } else { pick(q, false); } }
        else { st.cur = null; pick(null, false); }
        if (d.Posting && !st.posting) { watchPost(d.Posting.JobId, find(d.Posting.Name)); }
      }
      function load(keep) {
        return api.fetchJson('/api/post').then(function (d) { draw(d, keep); predraft(d.Queue || []); return d; }, function (e) { setStatus('The page could not read the post queue: ' + api.say(e), null, 'bad'); });
      }
      // Today's 3 s timer: a draft shows as soon as it lands, new clips and changed checks redraw the list.
      function poll() {
        if (!api.isCurrent()) { return; }
        api.fetchJson('/api/post').then(function (d) {
          var items = d.Queue || [];
          var sig = items.map(function (q) { return q.Name; }).join('|'), gsig = items.map(function (q) { return q.Gate.Line; }).join('|');
          if (sig !== st.sig || gsig !== st.gsig) {
            var before = st.sig ? st.sig.split('|') : [], added = sig.split('|').filter(function (n) { return n && before.indexOf(n) < 0; }).length;
            draw(d, st.cur ? st.cur.Name : null);
            if (added) { setStatus(added + ' new clip' + (added > 1 ? 's' : '') + ' added to the list.'); }
          } else {
            st.data = d; st.items = items; drawSummary(d);
            if (st.cur) { var q = find(st.cur.Name); if (q) { st.cur = q; drawDraft(); } }
          }
          predraft(items);
        }, function () { /* the next poll tries again */ });
      }

      // ---------- the drafts (Draft-Post.ps1, a job) ----------
      function startDraft(q, force, answers) {
        if (st.drafts[q.Name]) { return Promise.resolve(null); }
        if (!q.Gate.Ok && !force) { return Promise.resolve(null); }
        st.drafts[q.Name] = { note: force ? (answers ? 'Thanks. Redrafting (about a minute)...' : 'Writing a fresh caption (about a minute)...') : 'Claude is writing the caption (about a minute)...' };
        drawDraft();
        return api.startJob('/api/post/draft', { name: q.Name, force: !!force, answers: answers || '' }, function (j) {
          if (j.State === 'running') { return; }
          var w = st.drafts[q.Name]; if (w && w.job) { w.job.stop(); } delete st.drafts[q.Name];
          api.fetchJson('/api/post').then(function (d) {
            st.data = d; st.items = d.Queue || []; drawSummary(d);
            var now = find(q.Name); if (!now) { return; }
            if (st.cur && st.cur.Name === q.Name) {
              st.cur = now; drawDraft();
              if (!now.Draft.Ready) { draftNote.textContent = 'No draft came back. Redraft, or write it yourself.'; }
              else if (st.postWhenReady === q.Name) { st.postWhenReady = null; doPost(); }
            }
          });
        }, 1500).then(function (watch) { if (st.drafts[q.Name]) { st.drafts[q.Name].job = watch; } return watch; }, function (e) {
          delete st.drafts[q.Name];
          if (st.cur && st.cur.Name === q.Name) { draftNote.textContent = e.status === 409 ? String(e.message || '') : 'No draft came back. Redraft, or write it yourself.'; }
          if (st.postWhenReady === q.Name) { st.postWhenReady = null; setStatus('No caption to post yet. Write one, then press Post.'); }
          return null;
        });
      }
      // Pre-drafting (Post-Queue.ps1:396-399, today's 3 s timer, J2 11-29): while this page is open, a clip that may go on and has no caption yet starts ONE background
      // job (POST /api/post/predraft: Draft-Post.ps1 -Predraft drafts them one at a time, oldest first). Never two at once; a refusal other than "already working"
      // (the engine's own reason, e.g. a test without the dry Claude) stops asking for this visit; "nothing to draft" starts nothing.
      function wantsPredraft(items) { return items.some(function (q) { return q.Gate && q.Gate.Ok && q.Draft && !q.Draft.Ready && !q.Draft.Writing && !st.drafts[q.Name]; }); }
      function predraft(items) {
        if (st.predraft || st.predraftOff || !wantsPredraft(items || [])) { return; }
        st.predraft = { job: null };
        api.postJson('/api/post/predraft', {}).then(function (a) {
          var id = a && a.data && a.data.JobId; if (!id) { st.predraft = null; return; }
          st.predraft.job = api.watchJob(id, function (j) { if (j.State !== 'running') { if (st.predraft && st.predraft.job) { st.predraft.job.stop(); } st.predraft = null; poll(); } }, 3000);
        }, function (e) { st.predraft = null; if (!(e.status === 409 && /already/i.test(String(e.message || '')))) { st.predraftOff = true; } });
      }
      function redraft() { var q = st.cur; if (!q) { return; } st.dirty = false; startDraft(q, true, ''); setStatus(''); }
      function answerRedraft() {
        var q = st.cur; if (!q) { return; }
        var a = answer.get().trim(); if (!a) { setStatus('Type an answer first.'); return; }
        st.dirty = false; startDraft(q, true, a); answer.set(''); askBlock.hidden = true; setStatus('');
      }

      // ---------- the preferences (postqueue.json) ----------
      function savePrefs(o) { return api.postJson('/api/post/prefs', o).then(function (r) { return r; }, function (e) { setStatus('Not saved: ' + api.say(e), null, 'bad'); }); }
      function capBody() { return { name: st.cur.Name, caption: cap.get(), always: tags.get() }; }

      // ---------- copy caption: the browser's clipboard, with a plain fallback ----------
      // Safari lets a page write the clipboard only inside the user's own click, and a fetch finishing later has ended that click. The documented way (WebKit's
      // "Async Clipboard API" post; MDN ClipboardItem(): a value may be "a Promise that resolves to either a Blob or string") is to START the write in the click
      // with the text still to come as a promise. canDefer says whether this browser has that; where it has not, today's order (fetch, then write) is kept.
      function canDefer() { return !!(window.ClipboardItem && navigator.clipboard && typeof navigator.clipboard.write === 'function'); }
      function plainCopy(t) {
        var ta = el('textarea', { cls: 'po-copybuf', attrs: { 'aria-hidden': 'true', readonly: 'readonly' } }); ta.value = t; document.body.appendChild(ta); ta.select();
        var ok = false; try { ok = document.execCommand('copy'); } catch (x) { ok = false; }
        document.body.removeChild(ta); return ok ? 'fallback' : 'none';
      }
      function copyText(t) {
        if (navigator.clipboard && navigator.clipboard.writeText) { return navigator.clipboard.writeText(t).then(function () { return 'clipboard'; }, function () { return plainCopy(t); }); }
        return Promise.resolve(plainCopy(t));
      }
      // Called straight from the click, before anything is awaited. textP resolves to the text. Answers a promise of { how, text }; it rejects only if textP does.
      function copyTextLater(textP) {
        if (canDefer()) {
          var started;
          try {
            started = navigator.clipboard.write([new window.ClipboardItem({ 'text/plain': textP.then(function (t) { return new Blob([t], { type: 'text/plain' }); }) })]);
          } catch (x) { started = null; }
          if (started) {
            started.then(null, function () { });      // its failure is read below; this keeps a failed fetch from also logging an unhandled rejection
            return textP.then(function (t) {
              return started.then(function () { return { how: 'clipboard', text: t }; }, function () { return { how: plainCopy(t), text: t }; });
            });
          }
        }
        return textP.then(function (t) { return copyText(t).then(function (how) { return { how: how, text: t }; }); });
      }
      // the key that copies on this machine: the server's word (Can.CopyKey, from the platform), else both
      function copyKeyWords() {
        var k = st.data && st.data.Can && st.data.Can.CopyKey ? String(st.data.Can.CopyKey) : '';
        return k ? { short: k, long: k } : { short: 'Ctrl+C', long: 'Ctrl+C (Cmd+C on a Mac)' };
      }
      function copyCaption() {
        if (!st.cur) { return; }
        var textP = api.postJson('/api/post/copy', capBody()).then(function (r) { return r.data.Caption; });
        copyTextLater(textP).then(function (o) {
          st.lastCopy = o.text; st.lastCopyHow = o.how;
          if (o.how === 'none') { var kw = copyKeyWords(); cap.input.focus(); cap.input.select(); setStatus('Not copied: press ' + kw.short + ' to copy it.', 'The browser would not copy the caption. The caption box is selected: press ' + kw.long + '.'); }
          else { setStatus('Caption copied.'); }
        }, function (e) { setStatus(api.say(e), null, 'bad'); });
      }

      // ---------- Post to TikTok: the rule, Claude's question, the confirm step, then the post ----------
      st.armedOff = function () { postB.disarm(); };
      function beforePost() {
        var q = st.cur; if (!q || st.posting) { return false; }
        if (!q.Gate.Ok) { setStatus('Not posted. Post it anyway is under More.', q.Gate.Why + ' Post it anyway overrules that for this one clip; it is written in the clip\'s history as your call.'); more.open(true); return false; }
        if (q.Draft.Ask && q.Draft.Questions.length && st.askedFor !== q.Name) { st.askedFor = q.Name; setStatus('Claude has a question. Answer it, or press Post again.'); return false; }
        postConfirm.ask = autoPost.get() ? 'Press again to post. Clip Studio posts it to TikTok.' : 'Press again: the caption is copied and TikTok opens.';
        return true;
      }
      function pressPost() {
        var q = st.cur; if (!q || st.posting) { return; }
        if (!st.dirty && !q.Draft.Ready) {
          // Not drafted yet: start it if needed, and post the moment it is ready (Post-Queue.ps1:319-325).
          st.postWhenReady = q.Name;
          if (!st.drafts[q.Name] && !q.Draft.Writing) { startDraft(q, false, ''); }
          setStatus('Writing the caption. Posting starts when it is ready.'); return;
        }
        doPost();
      }
      function doPost() {
        var q = st.cur; if (!q) { return; }
        setStatus('Working on it...');
        if (autoPost.get()) {
          api.postJson('/api/post/autopilot', capBody()).then(function (a) { api.refreshShell(); watchPost(a.data.JobId, q); }, refused);
          return;
        }
        // the hand-post step copies too, in the same click: the clipboard write starts now and the server's answer fills it in
        var manualP = api.postJson('/api/post/manual', capBody()).then(function (r) { return r.data; });
        var tab = openEarly() ? openBlankTab() : null;      // only where the server says so (Can.OpenEarly, a Mac): the posting window is opened NOW, inside the click (Safari's pop-up blocker refuses one opened after the fetch) and its address set when the answer comes. Otherwise it is opened after the answer, as always
        copyTextLater(manualP.then(function (d) { return d.Caption; })).then(function (o) {
          return manualP.then(function (d) {
            var how = o.how;
            st.lastCopy = d.Caption; st.lastCopyHow = how; st.lastManual = d;
            if (d.UploadUrl) { goTab(tab, d.UploadUrl); } else { closeTab(tab); }
            setStatus((how === 'none' ? 'Copy the caption, then drag the file in, paste, post.' : 'Caption copied. Drag the file in, paste, post.'),
              'Drag the file into TikTok, paste the caption (Ctrl+V), post it, then click Mark posted (under More). Showing the file is not available here yet: it is ' + d.Path);
          });
        }).then(null, function (e) { closeTab(tab); refused(e); });
      }
      // A blank window opened inside the click, so that a pop-up blocker that wants a user gesture (Safari) sees one. Opened WITHOUT 'noopener' (that makes window.open answer null, and then there is nothing to set the address on);
      // opener is cut right after, which is what noopener does. null when the browser refused it: goTab then opens the address the old way, after the answer, as before.
      function openEarly() { return !!(st.data && st.data.Can && st.data.Can.OpenEarly === true); }
      function openBlankTab() {
        var w = null; try { w = window.open('', '_blank'); } catch (x) { w = null; }
        if (w) { try { w.opener = null; } catch (x) { } }
        return w;
      }
      function goTab(w, url) {
        if (w && !w.closed) { try { w.location.replace(url); return; } catch (x) { try { w.close(); } catch (y) { } } }
        window.open(url, '_blank', 'noopener,noreferrer');
      }
      function closeTab(w) { if (w) { try { w.close(); } catch (x) { } } }
      function refused(e) { setStatus(api.say(e), null, e.status === 409 ? '' : 'bad'); if (e.status === 409) { more.open(true); } }
      // the autopilot job: Post is off while it runs; its result says what happened (Post-Queue.ps1:239-253 Check-Posting)
      function watchPost(id, q) {
        st.posting = { id: id, q: q }; postB.disabled = true;
        setStatus('Posting to TikTok. About a minute.', 'Uploading the clip and writing the caption in Clip Studio\'s TikTok window.');
        st.posting.watch = api.watchJob(id, function (j) {
          if (j.State === 'running') { return; }
          var p = st.posting; st.posting = null; if (p && p.watch) { p.watch.stop(); }
          var r = j.Result;
          if (r && r.ok) { load(null).then(function () { setStatus('Posted: ' + (p && p.q ? (p.q.Title || p.q.Name) : 'the clip') + '. Next one is up.'); }); return; }
          drawGate();
          var msg = r && r.message ? String(r.message) : '';
          if (/not signed in/.test(msg)) { setStatus('Signed out of TikTok. Sign in in its window, then Post again.', 'TikTok is signed out in Clip Studio\'s TikTok window, so nothing was posted. It is open on the login page.'); }
          else { setStatus('Could not post it automatically. Try Post again.', (msg ? msg + ' ' : '') + 'The clip may still be waiting in Clip Studio\'s TikTok window: you can finish it there.'); }
        }, 1500);
      }

      // ---------- More: Show file, Mark posted, Post it anyway ----------
      function showFile() {
        if (!st.cur) { return; }
        // The engine shows the file in its folder (POST /api/post/show: Platform.ps1 Show-ClipFile) and says what it did.
        var q = st.cur;
        api.postJson('/api/post/show', { name: q.Name }).then(function (r) { setStatus(String(r && r.data && r.data.Said || 'Shown.')); }, function (e) { setStatus(api.say(e), 'The file is ' + (st.data.Folder || '') + ' / ' + q.Name, 'bad'); });
      }
      function markPosted() {
        var q = st.cur; if (!q) { return; }
        block.pause(); block.video.removeAttribute('src'); block.video.load();
        api.postJson('/api/post/markposted', capBody()).then(function () {
          st.cur = null; return load(null).then(function () { setStatus('Marked posted. Next one is up.'); });
        }, function (e) { setStatus(api.say(e), null, 'bad'); loadMedia(st.cur, false); });
      }
      function postAnyway() {
        var q = st.cur; if (!q) { return; }
        api.postJson('/api/post/anyway', { name: q.Name }).then(function (r) {
          return load(q.Name).then(function () { setStatus(r.data.Said); });
        }, function (e) { setStatus(api.say(e), null, 'bad'); });
      }
      function openWindow() {
        api.startJob('/api/post/window', {}, function () { }, 2000).then(function () {
          setStatus('Clip Studio\'s TikTok window is opening. Sign in there once.', 'Clip Studio\'s TikTok window is opening. If TikTok asks, sign in there once; it stays signed in.');
        }, function (e) { setStatus(api.say(e), null, 'bad'); });
      }

      this._load = function () { return load(st.cur ? st.cur.Name : null); };
      this._start = function () { st.predraftOff = false; if (!st.poll) { st.poll = setInterval(poll, POLL_MS); } };
      this._stop = function () {
        if (st.poll) { clearInterval(st.poll); st.poll = 0; } block.pause();
        if (st.cur) { savePrefs({ always: tags.get() }); }      // today's Leave-Page saves the preferences
      };
      // what the test reads
      window.ClipPostPage = { state: st, list: list, block: block, tabs: tabs, more: more, why: why, copyText: copyText, reload: this._load };
    },
    enter: function () { this._start(); return this._load(); },
    leave: function () { this._stop(); },
    menuStop: function () { return null; }
  });
})();
