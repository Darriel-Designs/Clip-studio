// The Resolve page (Resolve-Tab.ps1, Resolve-Window.ps1), as a STATUS page. Today's tab fits DaVinci Resolve's own window over the page; a browser cannot place another
// program's window, so the page says what the app knows instead (Routes\resolve.ps1): whether Resolve is open (looked at again every 2 s while the page is shown, as today's
// tab looked every 400 ms), the one line of guidance, and the Resolve timelines Clip Studio built from each clip's record with the notes that came back from them.
// Nothing here starts, asks or changes Resolve; the page has no action. Text is only ever set with textContent; elements only with createElement.
(function () {
  'use strict';
  var MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'], DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  // "2026-11-27 21:04:05" (the record's clock) as "Fri 27 Nov, 9:04 PM", the one date form the pages use (the audit, ruling 20). Anything else is shown as it is.
  function when(s) {
    var m = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})/.exec(String(s || '')); if (!m) { return String(s || ''); }
    var d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]));
    var h = d.getHours(), ap = h < 12 ? 'AM' : 'PM', h12 = h % 12 === 0 ? 12 : h % 12;
    return DAYS[d.getDay()] + ' ' + d.getDate() + ' ' + MONTHS[d.getMonth()] + ', ' + h12 + ':' + m[5] + ' ' + ap;
  }

  ClipStudio.registerPage('resolve', {
    mount: function (root, api) {
      root.setAttribute('data-fluid', 'beside');      // a fluid page: it takes the width #content.fill gives it, and starts right of the open menu (app.css)
      var ui = api.ui, el = api.el, self = this;
      var st = { poll: 0, shown: false };
      var state = el('p', { cls: 'rv-state', id: 'rv-state' }); root.appendChild(state);
      var guide = el('p', { cls: 'rv-guide', id: 'rv-guide' }); root.appendChild(guide);
      root.appendChild(ui.rule());
      var head = ui.sectionLabel('Timelines built from your clips'); head.id = 'rv-head'; root.appendChild(head);
      var list = el('div', { cls: 'rv-list ui-scroll', id: 'rv-list' }); root.appendChild(list);

      function drawState(s) {
        state.textContent = s.Said; ui.tip(state, s.SaidFull);
        state.classList.toggle('open', !!s.Running);
      }
      function noteRow(n) {
        var r = el('div', 'rv-note');
        var w = el('span', { cls: 'rv-note-when', text: when(n.When) + (n.By ? ', ' + n.By : '') }); r.appendChild(w);
        r.appendChild(el('span', { cls: 'rv-note-text', text: n.Text }));
        return r;
      }
      function row(t) {
        var r = el('div', 'rv-row');
        r.appendChild(el('div', { cls: 'rv-name', text: t.Name || t.Clip }));
        // what the clip is: the headline when written; with none, the song from the record and where it starts (the audit, ruling 7: never a filler)
        var what = [];
        if (t.Headline) { what.push(t.Headline); } else if (t.Song) { what.push(t.Song); }
        if (t.Clock) { what.push(t.Clock + ' in the recording'); }
        what.push(t.Recording);
        var sub = el('div', { cls: 'ui-sub rv-what', text: what.join(', ') }); ui.tip(sub, t.Clip); r.appendChild(sub);
        var facts = [];
        facts.push('Built ' + when(t.Made));
        facts.push(t.Imported ? 'in Resolve' + (t.ResolveName && t.ResolveName !== t.Name ? ' as ' + t.ResolveName : '') : (t.File ? (t.FileThere ? 'file written: ' + t.File : 'file gone: ' + t.File) : 'not in Resolve'));
        if (t.Layout) { facts.push(t.Layout); }
        var f = el('div', { cls: 'rv-facts', text: facts.join(', ') });
        ui.tip(f, (t.Project ? 'Project: ' + t.Project + '. ' : '') + (t.Via === 'script' ? 'Built in an open Resolve.' : 'Written as a timeline file to import.'));
        r.appendChild(f);
        var notes = el('div', 'rv-notes');
        if (t.Notes && t.Notes.length) { t.Notes.forEach(function (n) { notes.appendChild(noteRow(n)); }); }
        else { notes.appendChild(el('div', { cls: 'rv-nonotes', text: 'No notes back from Resolve yet.' })); }
        r.appendChild(notes);
        return r;
      }
      function draw(d) {
        drawState(d.State);
        guide.textContent = d.Guide; ui.tip(guide, d.GuideFull + ' ' + d.NotAcross);
        ui.clear(list);
        head.textContent = 'Timelines built from your clips' + (d.Count ? ' [' + d.Count + ']' : '');
        if (!d.Timelines.length) {
          var e = ui.emptyLine('No Resolve timelines yet. Open in Resolve is under Library, Finished.', 'No clip has a Resolve timeline on record yet. In the Library, under Finished, More: Open in Resolve builds one from the clip\'s record.'); e.id = 'rv-empty';
          list.appendChild(e); return;
        }
        d.Timelines.forEach(function (t) { list.appendChild(row(t)); });
      }
      function load() {
        return api.fetchJson('/api/resolve').then(draw, function (e) { state.textContent = 'What Clip Studio knows of Resolve could not be read: ' + String(e.message || e); });
      }
      function poll() {
        clearTimeout(st.poll); if (!st.shown) { return; }
        st.poll = setTimeout(function () {
          if (!st.shown) { return; }
          api.fetchJson('/api/resolve/running').then(function (s) { if (st.shown) { drawState(s); } }, function () { /* asked again next time */ }).then(poll);
        }, 2000);
      }
      self._enter = function () { st.shown = true; return load().then(function () { poll(); }); };
      self._leave = function () { st.shown = false; clearTimeout(st.poll); };
      window.ClipResolvePage = { state: st, load: load };      // what the headless probe reads
    },
    enter: function () { return this._enter(); },
    leave: function () { this._leave(); },
    menuStop: function () { return null; }
  });
})();
