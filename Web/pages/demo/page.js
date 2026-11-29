// TEST ONLY: every shared component (Web/ui/ui.js) on one page, for the builders to look at and for its headless picture. Not in the menu; served only when the server
// runs with -TestHooks, and opened with ?page=demo. Its one action is /api/test/echo (Routes\test.ps1), which changes nothing; its job is /api/test/sleep.
(function () {
  'use strict';
  ClipStudio.registerPage('demo', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el;
      root.setAttribute('data-fluid', '');      // fills the column the shell gives it; keeps clear of the open menu with --menu-over (page.css)
      if (!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches)) { root.style.transition = 'padding-left var(--menu-fold) var(--ease)'; }      // it moves with the menu's fold, but never under reduced motion
      var col = [el('div', 'demo-col'), el('div', 'demo-col'), el('div', 'demo-col'), el('div', 'demo-col')];
      col.forEach(function (c) { root.appendChild(c); });
      var status = ui.statusLine();

      // column 1: labels, buttons, toggles, the confirm step
      col[0].appendChild(ui.sectionLabel('Buttons'));
      col[0].appendChild(ui.mainButton('Save', { tip: 'The one gold main button: the next thing to do on this page.', onClick: function () { api.postJson('/api/test/echo', { text: 'saved' }).then(function (a) { status.set('Saved: ' + a.data.Text, 'good'); }, function (e) { status.set(String(e.message), 'bad'); }); } }));
      var row = el('div', 'demo-row');
      row.appendChild(ui.button('Refresh', { icon: 'refresh' })); row.appendChild(ui.button('Another frame')); row.appendChild(ui.stopButton('Stop'));
      col[0].appendChild(row);
      col[0].appendChild(ui.confirmButton('Delete clip', { ask: 'Press again to delete it.', onConfirm: function () { status.set('Deleted (not really: this is the demo).'); } }));
      col[0].appendChild(ui.rule());
      col[0].appendChild(ui.sectionLabel('Toggles'));
      col[0].appendChild(ui.toggle({ text: 'Burn spoken words into the clips', sub: 'Adds about the clip\'s own length to making it.', on: true }).root);
      col[0].appendChild(ui.toggle({ text: 'Full screen', sub: 'The picture zoomed to fill the frame.', on: false }).root);
      col[0].appendChild(ui.rule());
      col[0].appendChild(ui.sectionLabel('Shortened label'));
      var sl = el('div', 'demo-line'); sl.appendChild(ui.shortLabel('As set in Settings', 'Cut, captioned and formatted as set in Settings')); col[0].appendChild(sl);
      col[0].appendChild(ui.rule());
      col[0].appendChild(ui.sectionLabel('A long job'));
      var jobLine = ui.statusLine(); var w = null;
      var jr = el('div', 'demo-row');
      jr.appendChild(ui.button('Start a 3 s job', { onClick: function () { api.startJob('/api/test/sleep', { seconds: 3 }, function (j) { jobLine.set(j.State + ': ' + (j.Progress || '') + (j.Result ? ' (' + j.Result.summary + ')' : ''), j.State === 'failed' ? 'bad' : ''); }, 500).then(function (h) { w = h; }, function (e) { jobLine.set(String(e.message), 'bad'); }); } }));
      jr.appendChild(ui.stopButton('Cancel', { onClick: function () { if (w) { w.cancel(); } } }));
      col[0].appendChild(jr); col[0].appendChild(jobLine.root);
      col[0].appendChild(status.root);

      // column 2: tabs, segmented, fields, stepper, fold
      col[1].appendChild(ui.sectionLabel('Tab strip'));
      col[1].appendChild(ui.tabs([{ value: 'info', text: 'Info' }, { value: 'checks', text: 'Checks' }, { value: 'changes', text: 'Changes' }], { value: 'info', label: 'This clip' }).root);
      col[1].appendChild(ui.sectionLabel('Segmented choice'));
      col[1].appendChild(ui.segmented([{ value: '9:16', text: '9:16' }, { value: '16:9', text: '16:9' }, { value: '1:1', text: '1:1' }, { value: '4:5', text: '4:5' }], { value: '9:16', fill: true, label: 'Shape' }).root);
      col[1].appendChild(ui.sectionLabel('Text fields'));
      col[1].appendChild(ui.textField({ label: 'Headline', placeholder: 'Type a headline' }).root);
      col[1].appendChild(ui.textField({ label: 'Re-hook', value: 'wait for it' }).root);
      col[1].appendChild(ui.sectionLabel('Number stepper'));
      col[1].appendChild(ui.stepper({ text: 'Clips per recording', value: 8, min: 1, max: 30 }).root);
      col[1].appendChild(ui.stepper({ text: 'Length of each clip', sub: 'Seconds', value: 45, min: 15, max: 180, step: 5 }).root);
      col[1].appendChild(ui.fold('More', function (b) { b.appendChild(el('p', 'demo-line', 'What was folded away: one click deeper, never two.')); }, { open: true }).root);
      col[1].appendChild(ui.fold('Why?', function (b) { b.appendChild(el('p', 'demo-line', 'The reason, from the record.')); }).root);

      // column 3: list rows, clip cards, the video block
      col[2].appendChild(ui.sectionLabel('List rows'));
      var l = ui.list({ label: 'Recordings' });
      l.setItems([{ title: 'Sat 17 Oct, 10:19 PM', sub: '7.3 GB, 5 clips', chips: [{ text: '5 clips' }] }, { title: 'Thu 5 Nov, 9:26 PM', sub: '2.1 GB', chips: [{ text: 'Not split' }] }, { title: 'Wed 4 Nov, 8:02 PM', sub: '1.0 GB' }]);
      l.choose(0); col[2].appendChild(l.root);
      col[2].appendChild(ui.sectionLabel('Clip cards'));
      var cards = ui.cardList({ label: 'Finished clips' }); col[2].appendChild(cards.root);
      col[2].appendChild(ui.sectionLabel('Video player'));
      var vb = ui.videoBlock({ width: 300, height: 200 }); col[2].appendChild(vb.root); var tp = ui.transport(vb); col[2].appendChild(tp.root);
      api.fetchJson('/api/preview?clip=0').then(function (d) {
        var items = [];
        if (d.Clip) { items.push({ still: '/media/still?path=' + encodeURIComponent(d.Clip.Rel) + '&at=0.5', title: d.Clip.Title || d.Clip.SongTitle || 'Clip 1', chips: [{ text: 'Mixed' }, { text: 'New', kind: 'dot' }] }); vb.load(d.Clip.Rel); }
        items.push({ title: 'A clip with no still yet', chips: [{ text: 'Other version' }] });
        cards.setItems(items); cards.choose(0);
      }, function (e) { status.set(String(e.message), 'bad'); });
      // column 4 (11-28 integration): the components the page builders asked for
      col[3].appendChild(ui.sectionLabel('Two presses, not red'));
      col[3].appendChild(ui.confirmButton('Post it anyway', { plain: true, ask: 'Press again: your call.', onConfirm: function () { status.set('Passed (not really: this is the demo).'); } }));
      var gold = ui.mainButton('Post to TikTok', { confirm: { ask: 'Press again to post it.' }, onClick: function () { status.set('Posted (not really).'); } }); col[3].appendChild(gold); col[3].appendChild(gold.askLine);
      col[3].appendChild(ui.sectionLabel('Checkbox and format tiles'));
      col[3].appendChild(ui.checkbox({ text: 'Full screen', sub: 'The picture zoomed to fill.', on: true }).root);
      var tiles = el('div', 'demo-row'); tiles.appendChild(ui.formatTile({ text: 'Full screen', on: true }).root); tiles.appendChild(ui.formatTile({ text: 'Whole picture' }).root); col[3].appendChild(tiles);
      col[3].appendChild(ui.sectionLabel('Pick grid and swatches'));
      col[3].appendChild(ui.pickGrid([{ value: 'a', text: 'Masthead' }, { value: 'b', text: 'Poster' }, { value: 'c', text: 'Classic' }], { value: 'a', label: 'Template' }).root);
      col[3].appendChild(ui.swatchRow(['#FF5A1F', '#FFB000', '#3DD68C', '#5AA9FF', '#F2F1EC'], { value: '#FF5A1F', label: 'Accent' }).root);
      col[3].appendChild(ui.sectionLabel('Vertical choice, bare switch'));
      col[3].appendChild(ui.segmented([{ value: 'editor', text: 'The Editor' }, { value: 'designer', text: 'The Designer' }], { value: 'editor', vertical: true, label: 'Send back to' }).root);
      col[3].appendChild(ui.toggle({ ariaLabel: 'Series', on: true }).root);
      col[3].appendChild(ui.sectionLabel('Chat'));
      col[3].appendChild(ui.chatRow({ who: 'you', text: 'Make the start tighter.' }));
      col[3].appendChild(ui.chatRow({ who: 'ai', text: 'Cut the first two seconds: the line starts at 0:02.', actions: [ui.button('Make it this way')] }));
      col[3].appendChild(ui.sectionLabel('Empty'));
      col[3].appendChild(ui.emptyLine('No clips yet.'));
      var rail = ui.stageRail({ label: 'Stages' }); root.appendChild(rail.root); rail.root.hidden = true;      // drawn on Stages; listed here so the demo loads it
      this._ready = true;
    },
    enter: function () { return null; },
    leave: function () { }
  });
})();
