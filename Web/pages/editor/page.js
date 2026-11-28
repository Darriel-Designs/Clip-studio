// The clip editor (Clip-Editor.ps1), as a page module. It edits a FINISHED clip, laid out like a video editor: the clip in the middle, your sounds and its caption lines on
// the left, whatever is selected on the right, the tools and a timeline with three tracks (captions, the video, sounds) below. Every edit (trims, cuts, splits, caption
// words, sounds, markers, 80 steps of undo) is page state until "Make the clip again", exactly as today; the player previews trims and cuts at once (it skips what was
// removed) and plays added sounds as it passes them. Every number comes from /api/editor (Routes\editor.ps1, the engine's own reading of clips.json); the page only
// does the editor's own arithmetic, ported line by line from Clip-Editor.ps1 (the two clocks: seconds of the found clip and of the finished clip).
// Text is only ever set with textContent; elements only with createElement (through api.el and the components).
(function () {
  'use strict';
  // the timeline's rows (Clip-Editor.ps1:272 $TL, made taller so the blocks you click are 44 px; the ruler holds the marker flags)
  var TL = { RulerH: 24, CapY: 26, CapH: 44, VidY: 74, VidH: 62, SndY: 140, SndH: 44, H: 186 };
  var VOLS = [{ value: '0.4', text: 'Low' }, { value: '0.8', text: 'Normal' }, { value: '1.3', text: 'Loud' }];      // the audit, tell 8: 'Quiet' is 'Low'
  var CHUNK = 45000;
  // the few tool shapes ui.js does not have yet (asked of FORGE): drawn the same way, 1.5 px lines
  var MORE = { tostart: ['M6.5 5.5v13', 'M17.5 6l-7 6 7 6'], undo: ['M9 6.5L4.5 11 9 15.5', 'M4.5 11h9a5.5 5.5 0 0 1 0 11h-2'], redo: ['M15 6.5l4.5 4.5-4.5 4.5', 'M19.5 11h-9a5.5 5.5 0 0 0 0 11h2'],
    cutleft: ['M4.5 6.5h15v11h-15z', 'M10 6.5v11'], cutright: ['M4.5 6.5h15v11h-15z', 'M14 6.5v11'] };

  function roundEven(x) { var f = Math.floor(x), d = x - f; if (d > 0.5) { return f + 1; } if (d < 0.5) { return f; } return (f % 2 === 0) ? f : f + 1; }
  function r2(x) { return Math.round(x * 100) / 100; }
  function r1(x) { return Math.round(x * 10) / 10; }
  // Fmt (Clip-Editor.ps1:147): m:ss.s
  function fmt(sec) { if (!(sec >= 0)) { sec = 0; } var m = Math.floor(sec / 60), s = (sec % 60).toFixed(1); return m + ':' + (Number(s) < 10 ? '0' : '') + s; }
  function fmtWhole(t) { var m = Math.floor(t / 60), s = roundEven(t % 60); return m + ':' + (s < 10 ? '0' : '') + s; }
  function words(t) { return String(t).split(/\s+/).filter(Boolean).length; }

  ClipStudio.registerPage('editor', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el;
      var S = null;            // the open clip and every edit on it (Clip-Editor.ps1:177-184, 276-278)
      var soundFiles = [];     // your sounds: [{ Name, Base }]
      var jobs = { cue: null, make: null };
      var tick = { raf: 0, last: -1 };
      var drag = null, redrawSoon = 0, statusTip = '';
      function $(id) { return document.getElementById(id); }

      // ---------- the page's frame ----------
      var head = el('div', { id: 'ed-head' });
      var back = ui.button('Finished clips', { icon: 'left', tip: 'Back to the Library, under Finished, with this clip chosen.', onClick: goBack }); back.id = 'ed-back';
      var titles = el('div', { id: 'ed-titles' }); titles.appendChild(el('div', { id: 'ed-title', text: 'Clip editor' })); titles.appendChild(el('div', { id: 'ed-kind', cls: 'ui-sub' }));
      var acts = el('div', { id: 'ed-acts' });
      var resetB = ui.confirmButton('Drop my edits', { icon: 'refresh', tip: 'Forget everything changed on this page since the clip was opened.', ask: 'Press again to drop every edit on this page.', onConfirm: dropEdits }); resetB.id = 'ed-reset';
      var aiB = armButton('Send markers to the AI', { icon: 'flag', tip: 'The AI editor reads the note on each marker and changes the clip at those spots.', ask: 'Press again to send them. It takes a few minutes.', onConfirm: startAsk }); aiB.root.id = 'ed-ai';
      var prevB = armButton('Previous version', { icon: 'refresh', tip: 'Go back to the version from before the last time this clip was made again.', ask: 'Press again: the earlier version replaces this one.', onConfirm: function () { startMake(true); } }); prevB.root.id = 'ed-prev';
      var makeB = ui.mainButton('Make the clip again', { tip: 'Make the clip again with your edits. The version it replaces is kept for Previous version.', onClick: function () { startMake(false); } }); makeB.id = 'ed-make';
      acts.appendChild(resetB); acts.appendChild(aiB.root); acts.appendChild(prevB.root); acts.appendChild(makeB);
      head.appendChild(back); head.appendChild(titles); head.appendChild(acts);
      root.appendChild(head);

      var cols = el('div', { id: 'ed-cols' });
      // left: your sounds, the caption lines
      var left = el('div', { id: 'ed-left' });
      left.appendChild(ui.sectionLabel('Your sounds'));
      var sndList = ui.list({ label: 'Your sounds', onPick: function () { paintTools(); } }); sndList.root.id = 'ed-sounds'; sndList.root.classList.add('ui-scroll');
      left.appendChild(sndList.root);
      var sndNote = el('p', { id: 'ed-sounds-note', cls: 'ed-note' }); left.appendChild(sndNote);
      var fileIn = el('input', { id: 'ed-file', attrs: { type: 'file', accept: '.mp3,.wav,.m4a,.ogg,audio/*', multiple: 'multiple', tabindex: '-1', 'aria-hidden': 'true' } }); fileIn.hidden = true;
      var sndBtns = el('div', { id: 'ed-sound-btns', cls: 'ed-row3' });
      var addFileB = ui.button('Add a file...', { tip: 'Bring in a sound file (mp3, wav, m4a, ogg) from your computer. It is kept for every clip.', onClick: function () { fileIn.value = ''; fileIn.click(); } }); addFileB.id = 'ed-addfile';
      var hearB = ui.button('Hear it', { tip: 'Play the chosen sound.', onClick: function () { var s = chosenSound(); if (s) { playSound(s.Name, 0.8); } } }); hearB.id = 'ed-hear';
      var placeB = ui.button('Add here', { tip: 'Adds the chosen sound where the playhead is.', onClick: placeSound }); placeB.id = 'ed-place';
      sndBtns.appendChild(addFileB); sndBtns.appendChild(hearB); sndBtns.appendChild(placeB);
      left.appendChild(sndBtns); left.appendChild(fileIn);
      var addArm = armButton('Add', { icon: 'plus', ask: '', onConfirm: uploadChosen }); addArm.root.id = 'ed-addconfirm'; addArm.root.hidden = true; left.appendChild(addArm.root);
      var capHead = ui.sectionLabel('Caption lines'); capHead.id = 'ed-caphead'; left.appendChild(capHead);
      var capList = ui.list({ label: 'Caption lines', onPick: function (it) { selectThing({ Kind: 'cap', Index: it.index }); } }); capList.root.id = 'ed-caps'; capList.root.classList.add('ui-scroll');
      left.appendChild(capList.root);
      var capNote = el('p', { id: 'ed-caps-note', cls: 'ed-note' }); left.appendChild(capNote);
      cols.appendChild(left);

      // middle: the finished clip and its transport
      var mid = el('div', { id: 'ed-mid' });
      var block = ui.videoBlock({ width: 210, height: 372, pictureWidth: 210, onTime: function (t) { onVideoTime(t); }, onPlay: setPlayLook, onPause: setPlayLook, onEnded: function () { S && (S.playing = false); setPlayLook(); }, onError: function () { mediaNote('This video cannot be played here.'); } });
      block.root.id = 'ed-video'; block.video.id = 'ed-media'; block.note.id = 'ed-media-note';
      mid.appendChild(block.root);
      var trans = el('div', { id: 'ed-transport' });
      var toStartB = iconButton('ToStart', 'Back to the start (Home)', 'Back to the start', 'tostart', function () { stepPlayhead(-99999); });
      var stepBackB = iconButton('StepBack', 'Back a little (Left arrow). Hold Shift for a whole second.', 'Back a little', 'left', function () { stepPlayhead(-0.2); });
      var playB = ui.button('Play', { icon: 'play', tip: 'Play or pause (Space)', onClick: togglePlay }); playB.id = 'ed-play';
      var stepFwdB = iconButton('StepFwd', 'Forward a little (Right arrow). Hold Shift for a whole second.', 'Forward a little', 'right', function () { stepPlayhead(0.2); });
      var timeT = el('span', { id: 'ed-time', text: '0:00.0 / 0:00.0' });
      var nowT = el('span', { id: 'ed-now', cls: 'ui-sub' });
      [toStartB, stepBackB, playB, stepFwdB, timeT, nowT].forEach(function (n) { trans.appendChild(n); });
      mid.appendChild(trans);
      cols.appendChild(mid);

      // right: whatever is selected ("This clip" when nothing is)
      var right = el('div', { id: 'ed-right' });
      var propHead = ui.sectionLabel('This clip'); propHead.id = 'ed-prophead'; right.appendChild(propHead);
      var props = el('div', { id: 'ed-props', cls: 'ui-scroll' }); right.appendChild(props);
      var status = ui.statusLine(); status.root.id = 'ed-status'; right.appendChild(status.root);
      cols.appendChild(right);
      root.appendChild(cols);

      // the tools
      var tools = el('div', { id: 'ed-tools' });
      var T = {};
      function tool(key, text, ic, tipText, fn, cls) { var b = ui.button(text, { icon: ic, tip: tipText, onClick: fn }); b.id = 'ed-' + key.toLowerCase(); if (cls) { b.classList.add(cls); } T[key] = b; return b; }
      var g1 = el('span', 'ed-group'); g1.appendChild(tool('UndoEdit', 'Undo', null, 'Undo the last edit (Ctrl+Z)', function () { stepUndo(false); })); g1.appendChild(tool('RedoEdit', 'Redo', null, 'Redo (Ctrl+Y)', function () { stepUndo(true); }));
      var g2 = el('span', 'ed-group'); g2.appendChild(tool('Split', 'Split', 'scissors', 'Split the clip at the playhead (Ctrl+B). Then click a piece and delete it.', splitAtPlayhead));
      var delC = ui.confirmButton('Delete', { tip: 'Delete the selected piece, caption line or sound (Delete key). The clip closes up over the gap.', ask: 'Press again to delete it. Ctrl+Z brings it back.', onConfirm: removeSelected }); delC.id = 'ed-delete-wrap'; delC.button.id = 'ed-delete'; T.Delete = delC.button; g2.appendChild(delC);
      var g3 = el('span', 'ed-group'); g3.appendChild(tool('StartHere', 'Delete left', null, 'Delete everything before the playhead: the clip starts here.', function () { setStartAt(S ? S.lastPos : 0); })); g3.appendChild(tool('EndHere', 'Delete right', null, 'Delete everything after the playhead: the clip ends here.', function () { setEndAt(S ? S.lastPos : 0); }));
      var g4 = el('span', 'ed-group'); g4.appendChild(tool('Mark', 'Marker', 'flag', 'Put a marker at the playhead and type what the AI should change at that spot (M).', addMarker));
      // "+2 s at start" and "+2 s at end": no arrows (the audit, tell 1)
      var g5 = el('span', 'ed-group'); g5.appendChild(tool('StartEarlier', '+2 s at start', null, 'Start 2 seconds earlier. Pulls footage from the full recording if the found clip has no more.', startEarlier)); g5.appendChild(tool('EndLater', '+2 s at end', null, 'End 2 seconds later. Pulls footage from the full recording if the found clip has no more.', endLater));
      [g1, g2, g3, g4, g5].forEach(function (g) { tools.appendChild(g); });
      root.appendChild(tools);

      // the timeline
      var tlWrap = el('div', { id: 'ed-tlwrap' });
      var lanesNames = el('div', { id: 'ed-lanenames', attrs: { 'aria-hidden': 'true' } });
      [['Captions', TL.CapY + 13], ['Video', TL.VidY + 22], ['Sounds', TL.SndY + 13]].forEach(function (p) { var s = el('span', null, p[0]); s.style.top = p[1] + 'px'; lanesNames.appendChild(s); });
      var cv = el('div', { id: 'ed-timeline', attrs: { role: 'slider', tabindex: '0', 'aria-label': 'Timeline: click or drag to move the playhead; Left and Right step', 'aria-valuemin': '0', 'aria-valuemax': '0', 'aria-valuenow': '0' } });
      tlWrap.appendChild(lanesNames); tlWrap.appendChild(cv);
      root.appendChild(tlWrap);
      var hint = el('div', { id: 'ed-hint', cls: 'ui-sub' }); root.appendChild(hint);

      // ---------- small makers the page needs and the framework lacks (asked of FORGE in the report) ----------
      // A two-press step that is not red (a send, a replace): the first press arms it ("... : press again"), the second does it; it disarms after 4 s.
      function armButton(text, opt) {
        var wrap = el('span', 'ed-arm'); var b = ui.button(text, { icon: opt.icon, tip: opt.tip }); var ask = el('span', 'ask'); ask.hidden = true; var timer = 0, label = text;
        function disarm() { clearTimeout(timer); timer = 0; b.classList.remove('ed-armed'); b.setText(label); ask.hidden = true; }
        b.addEventListener('click', function () {
          if (!timer) { b.classList.add('ed-armed'); b.setText(label + ': press again'); ask.textContent = opt.ask || ''; ask.hidden = !opt.ask; timer = setTimeout(disarm, 4000); return; }
          disarm(); if (opt.onConfirm) { opt.onConfirm(); }
        });
        wrap.appendChild(b); wrap.appendChild(ask);
        return { root: wrap, button: b, disarm: disarm, setLabel: function (t) { label = t; if (!timer) { b.setText(t); } }, setAsk: function (t) { opt.ask = t; } };
      }
      // the transport's arrow buttons: the arrow is the button (the audit keeps the editor's transport arrows)
      function iconButton(key, tipText, name, ic, fn) {
        var b = el('button', { cls: 'ui-pill ed-ico', attrs: { 'aria-label': name } }); b.type = 'button'; b.id = 'ed-' + key.toLowerCase(); b.appendChild(drawIcon(ic)); ui.tip(b, tipText); b.addEventListener('click', fn); return b;
      }
      function drawIcon(name) {
        if (!MORE[name]) { return api.icon(name); }
        var NS = 'http://www.w3.org/2000/svg', s = document.createElementNS(NS, 'svg');
        [['viewBox', '0 0 24 24'], ['aria-hidden', 'true'], ['focusable', 'false'], ['fill', 'none'], ['stroke', 'currentColor'], ['stroke-width', '1.5'], ['stroke-linecap', 'round'], ['stroke-linejoin', 'round']].forEach(function (a) { s.setAttribute(a[0], a[1]); });
        MORE[name].forEach(function (d) { var p = document.createElementNS(NS, 'path'); p.setAttribute('d', d); s.appendChild(p); });
        return s;
      }
      // the tool buttons whose icon ui.js lacks get it here
      [['UndoEdit', 'undo'], ['RedoEdit', 'redo'], ['StartHere', 'cutleft'], ['EndHere', 'cutright']].forEach(function (p) { var b = T[p[0]]; b.insertBefore(drawIcon(p[1]), b.firstChild); });

      // The status line: one short line; the full sentence, when it is longer, is its tooltip (the audit: shown text 12 words or fewer).
      function say(shortText, fullText, kind) { status.set(shortText || '', kind); statusTip = fullText && fullText !== shortText ? fullText : ''; if (statusTip) { ui.tip(status.root, statusTip); } else { status.root.removeAttribute('title'); status.root.removeAttribute('aria-description'); } }
      function mediaNote(t) { block.note.textContent = t || ''; block.note.hidden = !t; }
      function para(parent, text, cls, full) { var p = el('p', 'ed-p' + (cls ? ' ' + cls : ''), text); if (full) { ui.tip(p, full); } parent.appendChild(p); return p; }

      // ---------- the two clocks (Clip-Editor.ps1:197-232, 299-314) ----------
      // found-clip second -> finished-clip second (as the clip is now), or null when that moment is not in the clip
      function srcToFin(t) {
        if (t < S.s0 - 0.001 || t > S.e0 + 0.001) { return null; }
        var gone = 0; for (var i = 0; i < S.baseCuts.length; i++) { var cu = S.baseCuts[i]; if (t >= cu.to) { gone += cu.to - cu.from; } else if (t > cu.from) { return null; } }
        return S.T0 + t - S.s0 - gone;
      }
      // finished-clip second -> found-clip second, or null inside the opening tease
      function finToSrc(f) {
        if (f < S.T0 - 0.001) { return null; }
        var x = S.s0 + (f - S.T0); S.baseCuts.forEach(function (cu) { if (x >= cu.from) { x += cu.to - cu.from; } });
        return Math.min(S.e0, x);
      }
      function soundFin(sd) { if (sd.atClip !== null && sd.atClip !== undefined) { return Number(sd.atClip); } return srcToFin(Number(sd.at)); }
      function newSoundAt(f, file, volume) { f = Math.max(0, Math.min(S.dur - 0.1, f)); var sv = finToSrc(f); if (sv === null) { return { at: null, atClip: r2(f), file: file, volume: volume }; } return { at: r2(sv), atClip: null, file: file, volume: volume }; }
      function newMarkAt(f, note) { f = Math.max(0, Math.min(S.dur - 0.05, f)); var sv = finToSrc(f); if (sv === null) { return { at: null, atClip: r2(f), note: note }; } return { at: r2(sv), atClip: null, note: note }; }
      function isNewCut(cu) { return !S.baseCuts.some(function (b) { return Math.abs(b.from - cu.from) < 0.01 && Math.abs(b.to - cu.to) < 0.01; }); }
      function cutKey(list) { return list.slice().sort(function (a, b) { return a.from - b.from; }).map(function (c) { return r2(c.from) + '-' + r2(c.to); }).join('|'); }
      function isDirty() { return S.capDirty || S.soundDirty || cutKey(S.cuts) !== cutKey(S.baseCuts) || Math.abs(S.startS - S.s0) > 0.01 || Math.abs(S.endS - S.e0) > 0.01; }
      function newLength() { var len = S.endS - S.startS; S.cuts.forEach(function (cu) { var a = Math.max(S.startS, cu.from), b = Math.min(S.endS, cu.to); if (b > a) { len -= (b - a); } }); return S.T0 + Math.max(0, len); }
      function bodyEnd() { var f = srcToFin(S.e0); return f === null ? S.dur : Math.min(S.dur, f); }
      function keptStart() { if (S.startS > S.s0 + 0.01) { var f = srcToFin(S.startS); if (f !== null) { return f; } } return S.T0; }
      function keptEnd() { if (S.endS < S.e0 - 0.01) { var f = srcToFin(S.endS); if (f !== null) { return f; } } return bodyEnd(); }
      function goneRanges() { return S.cuts.filter(isNewCut).map(function (cu) { var a = srcToFin(cu.from), b = srcToFin(cu.to); if (a === null) { a = S.T0; } if (b === null) { b = bodyEnd(); } return [a, b]; }); }
      function pieces() {
        if (!S || S.dur <= 0) { return []; }
        var from = keptStart(), to = keptEnd(), gone = goneRanges();
        var marks = [from, to].concat(S.splits.filter(function (x) { return x > from + 0.05 && x < to - 0.05; }));
        gone.forEach(function (g) { [g[0], g[1]].forEach(function (x) { if (x > from + 0.01 && x < to - 0.01) { marks.push(x); } }); });
        marks = marks.sort(function (a, b) { return a - b; }).filter(function (x, i, a) { return i === 0 || x !== a[i - 1]; });
        var out = [];
        for (var i = 0; i < marks.length - 1; i++) {
          var a = marks[i], b = marks[i + 1]; if (b - a < 0.05) { continue; } var m = (a + b) / 2;
          if (gone.some(function (g) { return m > g[0] && m < g[1]; })) { continue; }
          out.push({ A: a, B: b });
        }
        return out;
      }
      function pieceAt(f) { var ps = pieces(); for (var i = 0; i < ps.length; i++) { if (f >= ps[i].A - 0.001 && f < ps[i].B + 0.001) { return ps[i]; } } return null; }
      function updateGone() {
        var r = [];
        if (S && S.dur > 0) {
          var ks = keptStart(); if (ks > S.T0 + 0.02) { r.push({ A: S.T0, B: ks }); }
          goneRanges().forEach(function (g) { if (g[1] - g[0] > 0.02) { r.push({ A: g[0], B: g[1] }); } });
          var ke = keptEnd(), be = bodyEnd(); if (be - ke > 0.02) { r.push({ A: ke, B: be }); }
        }
        r.sort(function (a, b) { return a.A - b.A; });
        var m = []; r.forEach(function (g) { if (m.length && g.A <= m[m.length - 1].B + 0.001) { if (g.B > m[m.length - 1].B) { m[m.length - 1].B = g.B; } } else { m.push({ A: g.A, B: g.B }); } });
        S.gone = m; var tot = S.dur; m.forEach(function (g) { tot -= (g.B - g.A); }); S.shown = Math.max(0.1, tot);
      }
      function toShown(f) { var d = f; S.gone.forEach(function (g) { if (f >= g.B) { d -= (g.B - g.A); } else if (f > g.A) { d -= (f - g.A); } }); return d; }
      function fromShown(d) { var f = d; S.gone.forEach(function (g) { if (f >= g.A - 0.0005) { f += (g.B - g.A); } }); return f; }
      function tlWidth() { var w = cv.clientWidth; return w > 10 ? w : 1180; }
      function xToFin(x) { return fromShown(S.shown * Math.max(0, x) / tlWidth()); }
      function tx(t) { var w = tlWidth(); if (S.dur <= 0) { return 0; } return Math.max(0, Math.min(w, w * toShown(t) / S.shown)); }

      // ---------- undo / redo: every edit on this page can be stepped back (Clip-Editor.ps1:316-344) ----------
      function editState() { return JSON.stringify({ cuts: S.cuts, startS: S.startS, endS: S.endS, splits: S.splits, sounds: S.sounds, cues: S.cues, marks: S.marks, capDirty: S.capDirty, soundDirty: S.soundDirty }); }
      function setEditState(json) {
        var o = JSON.parse(json);
        S.cuts = o.cuts.map(function (c) { return { from: Number(c.from), to: Number(c.to) }; }); S.startS = Number(o.startS); S.endS = Number(o.endS);
        S.splits = o.splits.map(Number); S.sounds = o.sounds.map(function (s) { return { at: s.at, atClip: s.atClip, file: s.file, volume: Number(s.volume) }; });
        if (o.cues.length === S.cues.length) { S.cues = o.cues.map(function (c) { return { start: c.start, end: c.end, text: c.text, deleted: !!c.deleted }; }); S.capDirty = !!o.capDirty; }
        S.marks = o.marks.map(function (m) { return { at: m.at, atClip: m.atClip, note: m.note }; }); S.soundDirty = !!o.soundDirty; S.sel = null;
      }
      function trackEdits() {
        if (!S) { paintTools(); return; }
        var k = editState();
        if (S.editKey === null) { S.editKey = k; } else if (k !== S.editKey) { S.undo.push(S.editKey); if (S.undo.length > 80) { S.undo.shift(); } S.redo = []; S.editKey = k; }
        paintTools();
      }
      function stepUndo(redo) {
        if (!S) { return; }
        trackEdits();
        var to;
        if (redo) { if (!S.redo.length) { say('Nothing to redo.'); return; } to = S.redo.pop(); S.undo.push(S.editKey); }
        else { if (!S.undo.length) { say('Nothing to undo.'); return; } to = S.undo.pop(); S.redo.push(S.editKey); }
        setEditState(to); S.editKey = editState();
        refreshAll(); say(redo ? 'Redone.' : 'Undone.');
      }

      // ---------- pieces, split, delete (Clip-Editor.ps1:244-269) ----------
      function splitAtPlayhead() {
        if (!S) { return; }
        var f = S.lastPos, pc = pieceAt(f);
        if (f < S.T0) { say('The opening tease cannot be split. Move past it.', 'The playhead is in the opening tease, which is a preview of the payoff and cannot be split. Move it past the tease.'); return; }
        if (!pc) { say('Nothing to split here: this part is already deleted.', 'There is nothing to split here: this part is already deleted.'); return; }
        if (f - pc.A < 0.2 || pc.B - f < 0.2) { say('Too close to the edge of this piece to split.', 'Too close to the edge of this piece to split. Move the playhead a little.'); return; }
        S.splits.push(r2(f));
        var rp = pieceAt(f + 0.05); S.sel = { Kind: 'piece', A: rp.A, B: rp.B };
        refreshAll(); say('Split. Click the piece to remove, then press Delete.', 'Split. Click the piece you want gone and press Delete. Splitting changes nothing by itself.');
      }
      function removeSelected() {
        if (!S || !S.sel) { say('Click a piece of the clip, a caption block or a sound first.'); return; }
        var s = S.sel;
        if (s.Kind === 'cap') { S.cues[s.Index].deleted = true; S.capDirty = true; S.sel = null; refreshAll(); say('Caption line deleted.'); return; }
        if (s.Kind === 'sound') { S.sounds.splice(s.Index, 1); S.soundDirty = true; S.sel = null; refreshAll(); say('Sound removed.'); return; }
        if (s.Kind === 'mark') { S.marks.splice(s.Index, 1); S.sel = null; refreshAll(); say('Marker removed.'); return; }
        if (s.Kind !== 'piece') { return; }
        var sa = finToSrc(s.A), sb = finToSrc(s.B - 0.001); if (sa === null || sb === null) { return; }
        sa = r2(sa); sb = r2(sb + 0.001); var len = s.B - s.A;
        if (newLength() - len < 3 + S.T0) { say('Deleting that would leave under 3 seconds of clip.'); return; }
        if (S.hookShaped && sa < S.payoff + 1 && sb > S.payoff - 1) { say('That piece holds the payoff. Split it smaller.', 'That piece holds the payoff, which the clip is built around. Split it smaller and delete around the payoff instead.'); return; }
        var first = s.A <= keptStart() + 0.02, last = s.B >= keptEnd() - 0.02;
        if (first) { S.startS = sb; } else if (last) { S.endS = sa; } else { S.cuts.push({ from: sa, to: sb }); }
        S.sel = null; refreshAll();
        say('Deleted ' + r1(len) + ' seconds and closed the gap. Ctrl+Z brings it back.');
      }

      // ---------- start and end (Clip-Editor.ps1:649-675, 708-711) ----------
      function srcAt(f) { var sv = finToSrc(f); if (sv === null) { say('That is in the opening tease. Go past it.', 'That is in the opening tease, which is a preview of the payoff and cannot be cut or used as a start or end. Go past the tease.'); return null; } return sv; }
      function setStartAt(f) {
        if (!S) { return false; } var sv = srcAt(f); if (sv === null) { return false; }
        if (S.hookShaped && sv > S.payoff - 2) { say('Too close to the payoff: keep 2 seconds before it.', 'That is too close to the payoff. A clip with the hook structure needs at least 2 seconds of build-up before it.'); return false; }
        if (sv > S.endS - 3) { say('That would leave under 3 seconds of clip.'); return false; }
        S.startS = r2(sv); S.sel = null; refreshAll(); say('The clip starts here now. Ctrl+Z undoes it.'); return true;
      }
      function setEndAt(f) {
        if (!S) { return false; } var sv = srcAt(f); if (sv === null) { return false; }
        if (S.hookShaped && sv < S.payoff + 1) { say('That is before the payoff has landed. End a little later.'); return false; }
        if (sv < S.startS + 3) { say('That would leave under 3 seconds of clip.'); return false; }
        S.endS = r2(sv); S.sel = null; refreshAll(); say('The clip ends here now. Ctrl+Z undoes it.'); return true;
      }
      function moveEdge(side, by) {
        if (Math.abs(by) < 0.05) { drawTimeline(); return; }
        if (side === 'L') {
          if (by > 0) { if (!setStartAt(fromShown(toShown(keptStart()) + by))) { drawTimeline(); } }
          else { S.startS = r2(Math.max(-60, S.startS + by)); S.sel = null; refreshAll(); if (S.startS < S.s0 - 0.01) { var d = r1(S.s0 - S.startS); say('The clip will start ' + d + ' s earlier, once made again.', 'The clip will start ' + d + ' s earlier than it does now. That footage is not in this file yet, so you see it once the clip is made again.'); } else { say('Start moved earlier.'); } }
        } else {
          if (by < 0) { if (!setEndAt(fromShown(toShown(keptEnd()) + by))) { drawTimeline(); } }
          else { S.endS = r2(Math.min(S.srcDur + 60, S.endS + by)); S.sel = null; refreshAll(); if (S.endS > S.e0 + 0.01) { var e = r1(S.endS - S.e0); say('The clip will end ' + e + ' s later, once made again.', 'The clip will end ' + e + ' s later than it does now. That footage is not in this file yet, so you see it once the clip is made again.'); } else { say('End moved later.'); } }
        }
      }
      function startEarlier() {
        if (!S || S.startS <= -60) { return; } S.startS = r2(S.startS - 2); S.sel = null; refreshAll();
        var d = r1(S.s0 - S.startS);
        if (S.startS < 0) { say('The clip will start ' + d + ' s earlier, partly from the recording.', 'The clip will start ' + d + ' s earlier. ' + Math.ceil(-S.startS) + ' s of that has to come from the full recording; if the recording is gone, it starts as early as the found clip allows.'); }
        else if (S.startS < S.s0) { say('The clip will start ' + d + ' s earlier, once made again.', 'The clip will start ' + d + ' s earlier than it does now. That footage is not in the clip yet, so you will see it once the clip is made again.'); }
        else { say('Start moved 2 s earlier.'); }
      }
      function endLater() {
        if (!S || S.endS >= S.srcDur + 60) { return; } S.endS = r2(S.endS + 2); S.sel = null; refreshAll();
        var d = r1(S.endS - S.e0);
        if (S.endS > S.srcDur) { say('The clip will end ' + d + ' s later, partly from the recording.', 'The clip will end ' + d + ' s later. ' + Math.ceil(S.endS - S.srcDur) + ' s of that has to come from the full recording; if the recording is gone, it ends where the found clip ends.'); }
        else if (S.endS > S.e0) { say('The clip will end ' + d + ' s later, once made again.', 'The clip will end ' + d + ' s later than it does now. That footage is not in the clip yet, so you will see it once the clip is made again.'); }
        else { say('End moved 2 s later.'); }
      }

      // ---------- markers (Clip-Editor.ps1:279-298, 679-705) ----------
      function markNotes() { return S ? S.marks.filter(function (m) { return String(m.note || '').trim(); }) : []; }
      function addMarker() {
        if (!S) { return; }
        if (S.playing) { pauseClip(); }
        S.marks.push(newMarkAt(S.lastPos, ''));
        selectThing({ Kind: 'mark', Index: S.marks.length - 1 }, true); refreshAll(); focusNote();
        say('Marker added. Type what should change at this spot.', 'Marker added. Type what should change at this spot, then press "Send markers to the AI".');
      }
      function focusNote() { setTimeout(function () { var n = $('ed-note'); if (n) { n.focus(); n.selectionStart = n.selectionEnd = n.value.length; } }, 0); }
      function startAsk() {
        if (!S || jobs.make) { return; }
        trackEdits();
        if (!markNotes().length) { say('Put a marker on the timeline and type a note first.', 'Put a marker on the timeline and type what should change there first.'); return; }
        if (isDirty()) { S.pendingAsk = true; startMake(false, true); return; }
        startAskJob();
      }
      function startAskJob() {
        if (!S || jobs.make || !markNotes().length) { return; }
        unloadMedia();
        var body = { clip: S.clip.Rel, marks: S.marks.map(function (m) { return { at: m.at, atClip: m.atClip, note: String(m.note || '') }; }) };
        mediaNote('The AI editor is reading your markers and changing the clip.');
        say('The AI editor is changing the clip. A few minutes.', 'The AI editor is reading your markers and changing the clip. This takes a few minutes; longer while you are streaming.');
        runChange('/api/editor/ask', body, { ask: true });
      }

      // ---------- make again / previous version (Clip-Editor.ps1:781-803, 851-863) ----------
      function startMake(undoIt, forAsk) {
        if (!S || jobs.make) { return; }
        if (!undoIt && !isDirty()) { say('There are no edits to make yet.'); return; }
        unloadMedia();
        var body = { clip: S.clip.Rel };
        if (undoIt) { body.undo = true; }
        else {
          var e = {};
          if (S.capDirty) { e.captionCues = S.cues.filter(function (c) { return !c.deleted && String(c.text).trim(); }).map(function (c) { return { start: c.start, end: c.end, text: String(c.text).trim() }; }); }
          if (S.soundDirty) { e.sounds = S.sounds.map(function (s) { return (s.atClip !== null && s.atClip !== undefined) ? { atClip: s.atClip, file: s.file, volume: s.volume } : { at: s.at, file: s.file, volume: s.volume }; }); }
          e.cuts = S.cuts.slice().sort(function (a, b) { return a.from - b.from; }).map(function (c) { return { from: c.from, to: c.to }; });
          body.edits = e;
          if (Math.abs(S.startS - S.s0) > 0.01) { body.start = r2(S.startS); }
          if (Math.abs(S.endS - S.e0) > 0.01) { body.end = r2(S.endS); }
        }
        mediaNote(undoIt ? 'Going back to the earlier version.' : 'Making the clip again with your edits.');
        if (forAsk) { say('Making your edits first, then the markers. A few minutes.', 'Making your own edits first, then the AI editor does the markers. A few minutes in all.'); }
        else if (undoIt) { say('Going back to the earlier version.'); }
        else { say('Making the clip again. A minute or two.', 'Making the clip again. This takes a minute or two; longer while you are streaming.'); }
        runChange('/api/editor/make', body, { undo: !!undoIt });
      }
      function runChange(url, body, how) {
        jobs.make = { how: how, rel: S.clip.Rel, watch: null }; paintTools();
        api.startJob(url, body, function (j) { onChangeUpdate(j, how); }, 800).then(function (w) { if (jobs.make) { jobs.make.watch = w; } }, function (e) {
          jobs.make = null; S && (S.pendingAsk = false); reloadMedia(); paintTools(); say(String(e.message || e), null, 'bad');
        });
      }
      function onChangeUpdate(j, how) {
        if (j.State === 'running' || j.State === 'unknown') { return; }
        var r = j.Result, had = jobs.make; jobs.make = null; mediaNote('');
        var keepMarks = S ? S.marks.slice() : [], chain = S && S.pendingAsk; if (S) { S.pendingAsk = false; }
        var rel = had ? had.rel : (S ? S.clip.Rel : '');
        openClip(rel).then(function () {
          if (!S) { return; }
          if (!(how.ask && r && r.ok)) { S.marks = keepMarks; S.editKey = null; refreshAll(); }
          var sum = r ? String(r.summary || '') : '';
          if (j.State === 'cancelled') { say('Stopped. Nothing more was changed.'); }
          else if (!r) { say('It did not finish. The reason is in the activity log.', 'It did not finish. The reason is in the activity log on the Home tab.', 'bad'); }
          else if (r.ok && how.undo) { say('Back to the earlier version.'); }
          else if (r.ok) { var full = 'Done: the player shows the new version. ' + sum; say(words(full) > 12 ? 'Done: the player shows the new version.' : full, full); }
          else { say(words(sum) > 12 ? sum.split(/\s+/).slice(0, 12).join(' ') + '...' : sum, sum, 'bad'); }
          if (chain && !how.ask && r && r.ok) { startAskJob(); }
        });
      }

      // ---------- the player (Clip-Editor.ps1:813-864) ----------
      function setPlayLook() { var on = block.playing(); playB.setText(on ? 'Pause' : 'Play'); var svg = playB.querySelector('svg'); if (svg) { playB.replaceChild(api.icon(on ? 'pause' : 'play'), svg); } if (S) { S.playing = on; } }
      function seekTo(f) { if (!S) { return; } f = Math.max(0, Math.min(S.dur, f)); block.seek(f); S.lastPos = f; S.seekAt = Date.now(); paintPlayhead(); }
      function pauseClip() { block.pause(); stopSounds(); if (S) { S.playing = false; } setPlayLook(); }
      function togglePlay() {
        if (!S || !block.video.getAttribute('src')) { return; }
        if (block.playing()) { pauseClip(); return; }
        if (S.lastPos >= S.dur - 0.3 || (S.endS < S.e0 - 0.01 && S.lastPos >= keptEnd() - 0.15)) { seekTo(0); }
        block.play(); S.playing = true; setPlayLook(); startTick();
      }
      function stepPlayhead(by) { if (!S) { return; } if (block.playing()) { pauseClip(); } seekTo(S.lastPos + by); }
      function onVideoTime() { /* the page's own tick reads the clock (startTick) */ }
      // The 80 ms timer's work, on the browser's frame clock while the page is shown: the preview skips what the edits remove and plays added sounds as it passes them.
      function startTick() { if (!tick.raf) { tick.raf = requestAnimationFrame(onTick); } }
      function onTick() {
        tick.raf = 0;
        if (!S || !api.isCurrent()) { return; }
        var v = block.video, pos = S.lastPos;
        if (drag && drag.kind === 'scrub') { /* the hand is on the timeline */ }
        else if (v.getAttribute('src') && S.dur > 0) {
          pos = v.currentTime;
          if (!block.playing() && Date.now() - (S.seekAt || 0) < 700 && Math.abs(pos - S.lastPos) > 0.15) { pos = S.lastPos; }      // the player has not caught up with a click yet
          if (block.playing()) {
            var sv = finToSrc(pos), jump = null;
            if (sv !== null) {
              if (S.startS > S.s0 + 0.01 && sv < S.startS - 0.02) { jump = srcToFin(S.startS); }
              S.cuts.forEach(function (cu) { if (isNewCut(cu) && sv >= cu.from && sv < cu.to - 0.02) { var jf = srcToFin(cu.to); jump = jf !== null ? jf : S.dur; } });
              if (S.endS < S.e0 - 0.01 && sv >= S.endS) { pauseClip(); }
            }
            if (jump !== null && jump > pos + 0.03) { seekTo(jump); pos = jump; }
            else if (pos > S.lastPos && pos - S.lastPos < 0.6) { S.sounds.forEach(function (sd) { var f = soundFin(sd); if (f !== null && f > S.lastPos && f <= pos) { playSound(sd.file, sd.volume); } }); }
          }
          S.lastPos = pos;
          var now = '', sv2 = finToSrc(pos);
          if (sv2 !== null) { for (var i = 0; i < S.cues.length; i++) { var cu = S.cues[i]; if (!cu.deleted && sv2 >= cu.start && sv2 <= cu.end) { now = cu.text; break; } } }
          nowT.textContent = now ? 'Caption: ' + now : ''; ui.tip(nowT, now ? 'Caption: ' + now : '');
        }
        paintPlayhead();
        if (block.playing() || (Date.now() - (S.seekAt || 0) < 1500)) { tick.raf = requestAnimationFrame(onTick); }
      }
      function paintPlayhead() {
        if (!S) { timeT.textContent = '0:00.0 / 0:00.0'; return; }
        if (S.dur > 0) { timeT.textContent = fmt(toShown(S.lastPos)) + ' / ' + fmt(S.shown); }
        var ph = $('ed-playhead'); if (ph && S.dur > 0) { ph.style.left = Math.max(0, Math.min(tlWidth() - 2, tx(S.lastPos))) + 'px'; }
        cv.setAttribute('aria-valuenow', String(r1(toShown(S.lastPos)))); cv.setAttribute('aria-valuetext', fmt(toShown(S.lastPos)));
      }
      block.video.addEventListener('seeked', function () { if (S && !block.playing()) { startTick(); } });

      // sounds: a second player (today's SoundPlayer), one at a time
      var soundPlayer = null;
      function playSound(name, vol) {
        stopSounds();
        try { soundPlayer = new Audio('/api/editor/sound?name=' + encodeURIComponent(name)); soundPlayer.volume = Math.min(1, Math.max(0.1, 0.6 * (vol || 0.8) / 0.8)); var p = soundPlayer.play(); if (p && p.catch) { p.catch(function () { }); } } catch (e) { /* the sound cannot play here */ }
      }
      function stopSounds() { if (soundPlayer) { try { soundPlayer.pause(); } catch (e) { } soundPlayer = null; } }
      function unloadMedia() { pauseClip(); block.load(null); }
      function reloadMedia() { if (S && !block.video.getAttribute('src')) { block.load(S.clip.Rel); S.lastPos = 0; } }

      // ---------- selection and the panel on the right (Clip-Editor.ps1:505-588) ----------
      function selectThing(what, noSeek) {
        S.sel = what;
        if (!noSeek && what && what.Kind === 'mark' && what.Index < S.marks.length) { var f = soundFin(S.marks[what.Index]); if (f !== null) { seekTo(f); } }
        if (!noSeek && what && what.Kind === 'cap') { var g = srcToFin(S.cues[what.Index].start); if (g !== null) { seekTo(g + 0.05); } }
        showCaptions(); showProps(); drawTimeline();
      }
      function propButton(text, fn, opt) { var b = ui.button(text, { icon: opt && opt.icon, tip: opt && opt.tip, onClick: fn }); b.classList.add('ed-wide'); props.appendChild(b); return b; }
      function propDelete(text, ask, fn) { var c = ui.confirmButton(text, { ask: ask || 'Press again to delete it. Ctrl+Z brings it back.', onConfirm: fn }); c.classList.add('ed-wide'); props.appendChild(c); return c; }
      // A redraw while he is typing in the panel (the caption lines arriving, a poll) keeps the cursor where it was.
      function showProps() {
        var a = document.activeElement, keepId = a && props.contains(a) && (a.id === 'ed-note' || a.id === 'ed-capwords') ? a.id : '', s0 = keepId ? a.selectionStart : 0, s1 = keepId ? a.selectionEnd : 0;
        buildProps();
        if (keepId) { var n = $(keepId); if (n) { n.focus(); try { n.setSelectionRange(s0, s1); } catch (e) { } } }
      }
      function buildProps() {
        ui.clear(props);
        if (!S) { propHead.textContent = 'This clip'; para(props, 'Open a clip from the Library, under Finished, with Edit clip.'); return; }
        var s = S.sel, f;
        if (s && s.Kind === 'cap' && s.Index < S.cues.length && !S.cues[s.Index].deleted) {
          var cu = S.cues[s.Index]; propHead.textContent = 'Caption line';
          f = srcToFin(cu.start); para(props, f !== null ? 'Shown at ' + fmt(f) + ' in the clip.' : 'This line is outside the part the clip shows.');
          var tf = ui.textField({ multiline: true, rows: 2, maxLength: 120, value: cu.text, ariaLabel: 'The words of this caption line' }); tf.input.id = 'ed-capwords'; tf.root.classList.add('ed-field');
          tf.input.addEventListener('input', function () { var k = s.Index; if (S.cues[k].text !== tf.input.value) { S.cues[k].text = tf.input.value; S.capDirty = true; soon(); } });
          props.appendChild(tf.root);
          para(props, 'The player shows the old words until you make it again.', 'ed-faint', 'Type the words the way they should read. The player still shows the old words until you make the clip again.');
          propDelete('Delete this line', null, function () { S.cues[S.sel.Index].deleted = true; S.capDirty = true; S.sel = null; refreshAll(); say('Caption line deleted.'); }).button.id = 'ed-delline';
        } else if (s && s.Kind === 'sound' && s.Index < S.sounds.length) {
          var sd = S.sounds[s.Index]; propHead.textContent = 'Sound';
          f = soundFin(sd);
          para(props, String(sd.file).replace(/\.[^.]+$/, ''), 'ed-big');
          para(props, f !== null ? 'Plays at ' + fmt(f) + '. Drag it on the Sounds track to move it.' : 'Outside the part the clip shows, so it will not be heard.',
            null, f !== null ? 'Plays at ' + fmt(f) + ' in the clip. Drag it along the Sounds track to move it, or nudge it.' : 'This sound sits outside the part the clip shows, so it will not be heard.');
          var pick = '0.8'; VOLS.some(function (o) { if (Math.abs(sd.volume - Number(o.value)) < 0.21) { pick = o.value; return true; } return false; });
          var seg = ui.segmented(VOLS, { value: pick, fill: true, label: 'How loud', onChange: function (v) { var o = S.sounds[S.sel.Index]; S.sounds[S.sel.Index] = { at: o.at, atClip: o.atClip, file: o.file, volume: Number(v) }; S.soundDirty = true; trackEdits(); } });
          seg.root.id = 'ed-vol'; props.appendChild(seg.root);
          var nud = el('div', 'ed-row2');
          [['0.25 s earlier', -0.25], ['0.25 s later', 0.25]].forEach(function (nd) { var b = ui.button(nd[0], { onClick: function () { var o = S.sounds[S.sel.Index], cf = soundFin(o); if (cf !== null) { S.sounds[S.sel.Index] = newSoundAt(cf + nd[1], o.file, o.volume); S.soundDirty = true; trackEdits(); showProps(); drawTimeline(); } } }); nud.appendChild(b); });
          props.appendChild(nud);
          propButton('Hear it in the clip', function () { var cf = soundFin(S.sounds[S.sel.Index]); if (cf !== null) { seekTo(Math.max(0, cf - 1.5)); if (!block.playing()) { togglePlay(); } } });
          propDelete('Remove this sound', 'Press again to remove it. Ctrl+Z brings it back.', function () { S.sounds.splice(S.sel.Index, 1); S.soundDirty = true; S.sel = null; refreshAll(); say('Sound removed.'); });
        } else if (s && s.Kind === 'cut' && s.Index < S.cuts.length) {
          var c = S.cuts[s.Index]; propHead.textContent = 'Cut section'; var len = r1(c.to - c.from);
          if (isNewCut(c)) { para(props, len + ' seconds will be cut out here.', null, len + ' seconds will be cut out here. The player already skips it, so press Play from just before it to check the join.'); }
          else { para(props, len + ' seconds were cut out here when the clip was made.', null, len + ' seconds were cut out here when the clip was last made. Putting it back shows that part again once the clip is made again.'); }
          propButton('Put this part back', function () { S.cuts.splice(S.sel.Index, 1); S.sel = null; refreshAll(); }).id = 'ed-putback';
        } else if (s && s.Kind === 'mark' && s.Index < S.marks.length) {
          var mk = S.marks[s.Index]; propHead.textContent = 'Marker ' + (s.Index + 1);
          f = soundFin(mk); para(props, f !== null ? 'At ' + fmt(toShown(f)) + ' in the clip. What should the AI change here?' : 'This spot is not in the clip right now.', 'ed-big2');
          var nf = ui.textField({ multiline: true, rows: 3, maxLength: 300, value: mk.note, ariaLabel: 'What the AI should change at this marker' }); nf.input.id = 'ed-note'; nf.root.classList.add('ed-field');
          nf.input.addEventListener('input', function () { var k = s.Index; if (k < S.marks.length && S.marks[k].note !== nf.input.value) { var o = S.marks[k]; S.marks[k] = { at: o.at, atClip: o.atClip, note: nf.input.value }; paintTools(); } });
          nf.input.addEventListener('blur', function () { if (S) { trackEdits(); drawTimeline(); } });
          props.appendChild(nf.root);
          para(props, 'For example: "zoom in on my face here".', 'ed-faint', 'For example: "zoom in on my face here", "cut the pause after this", "this caption is wrong, it should say...", "end the clip here".');
          propButton('Send markers to the AI', function () { aiB.button.click(); }, { tip: 'The same as the button at the top: it asks you to press again.' });
          propDelete('Remove this marker', 'Press again to remove it. Ctrl+Z brings it back.', function () { removeSelected(); });
        } else if (s && s.Kind === 'piece') {
          propHead.textContent = 'Selected piece';
          para(props, fmt(toShown(s.A)) + ' to ' + fmt(toShown(s.B)) + ' (' + r1(s.B - s.A) + ' seconds)', 'ed-big ed-mono');
          para(props, 'Press Delete to remove it; the clip closes up.', null, 'Press Delete to remove this piece. The rest of the clip closes up over the gap.');
          propDelete('Delete this piece', null, function () { removeSelected(); }).button.id = 'ed-delpiece';
          para(props, 'To make a piece: Split where it begins and where it ends.', 'ed-faint', 'To make a piece: put the playhead where it should begin and press Split, then where it should end and press Split again.');
        } else {
          propHead.textContent = 'This clip';
          para(props, S.clip.LayoutName + ', ' + fmt(S.dur) + ' long now.', 'ed-big2');
          if (isDirty()) { para(props, 'With your edits it will be about ' + fmt(newLength()) + ' long.'); para(props, 'Press Make the clip again to keep them.'); } else { para(props, 'No edits yet.'); }
          var bits = [];
          if (S.startS < S.s0 - 0.01) { bits.push('Starts ' + r1(S.s0 - S.startS) + ' s earlier'); } else if (S.startS > S.s0 + 0.01) { bits.push('Starts ' + r1(S.startS - S.s0) + ' s later'); }
          if (S.endS > S.e0 + 0.01) { bits.push('Ends ' + r1(S.endS - S.e0) + ' s later'); } else if (S.endS < S.e0 - 0.01) { bits.push('Ends ' + r1(S.e0 - S.endS) + ' s sooner'); }
          var nc = S.cuts.filter(isNewCut).length; if (nc) { bits.push(nc + ' section' + (nc !== 1 ? 's' : '') + ' cut out'); }
          var bk = S.baseCuts.filter(function (o) { return !S.cuts.some(function (c) { return Math.abs(c.from - o.from) < 0.01; }); }).length; if (bk) { bits.push(bk + ' cut section' + (bk !== 1 ? 's' : '') + ' put back'); }
          if (S.capDirty) { bits.push('Captions edited'); } if (S.soundDirty) { bits.push('Sounds changed'); }
          if (bits.length) { var ul = el('ul', { id: 'ed-edits', attrs: { 'aria-label': 'Edits' } }); bits.forEach(function (b) { ul.appendChild(el('li', null, b)); }); props.appendChild(ul); }
          para(props, 'To cut: Split at both ends, click the piece, press Delete.', 'ed-faint', 'To cut a section out: move the playhead to where it begins and press Split, move to where it ends and press Split again, click the piece between them, press Delete.');
          if (!S.mapExact) { para(props, 'Positions may be off by a second until it is made again.', 'ed-faint', 'This clip was made before the editor could record how it lines up with its footage, so positions here can be off by a second or two. Make it again once and they are exact.'); }
        }
      }
      function soon() { if (!redrawSoon) { redrawSoon = setTimeout(function () { redrawSoon = 0; if (!S) { return; } trackEdits(); showCaptions(); drawTimeline(); }, 120); } }

      // ---------- caption lines (left; Clip-Editor.ps1:591-618) ----------
      function capRow(it) {
        var b = el('button', { cls: 'ui-row ed-caprow' }); b.type = 'button';
        b.appendChild(el('span', 'ed-captime', it.time)); b.appendChild(el('span', 'title', it.text)); ui.tip(b, it.text);
        return b;
      }
      function showCaptions() {
        var items = [], selAt = -1;
        if (S) {
          S.cues.forEach(function (cu, idx) {
            if (cu.deleted) { return; } var f = srcToFin(cu.start); if (f === null) { return; }
            if (S.sel && S.sel.Kind === 'cap' && S.sel.Index === idx) { selAt = items.length; }
            items.push({ index: idx, time: fmtWhole(f), text: cu.text });
          });
        }
        var focusIn = capList.root.contains(document.activeElement);
        capList.setItems(items, capRow); if (selAt >= 0) { capList.choose(selAt); var r = capList.root.children[selAt]; if (r && r.scrollIntoView) { r.scrollIntoView({ block: 'nearest' }); } if (focusIn && r) { r.focus(); } }
        capHead.textContent = 'Caption lines [' + items.length + ']' + (S && S.capDirty ? ', edited' : '');
        var note = '';
        if (jobs.cue) { note = 'Listening to the clip for what is said.'; } else if (!items.length) { note = 'No caption lines in this clip.'; }
        capNote.textContent = note; capNote.hidden = !note;
      }
      function startListening() {
        if (!S) { return; }
        S.cues = []; var rel = S.clip.Rel, want = S.clip.Rel;
        jobs.cue = { rel: rel }; showCaptions();
        api.startJob('/api/editor/cues', { clip: rel }, function (j) { onCues(j, want); }, 600).then(function (w) { if (jobs.cue) { jobs.cue.watch = w; } }, function (e) {
          if (e && e.status === 409) { attachRunning('editor.cues', S && S.clip.Name, function (j) { onCues(j, want); }); return; }
          jobs.cue = null; showCaptions(); say(String(e.message || e), null, 'bad');
        });
      }
      function onCues(j, want) {
        if (j.State === 'running' || j.State === 'unknown') { return; }
        jobs.cue = null;
        if (!S || S.clip.Rel !== want) { return; }
        var r = j.Result;
        S.cues = (r && r.cues ? [].concat(r.cues) : []).filter(Boolean).map(function (c) { return { start: Number(c.start), end: Number(c.end), text: String(c.text), deleted: false }; });
        S.editKey = null; refreshAll();
      }
      // a job of this kind already running for this clip (the page was left and came back): watch it instead of starting another
      function attachRunning(kind, name, onUpdate) {
        api.fetchJson('/api/jobs').then(function (list) {
          var j = (list || []).filter(function (x) { return x.Kind === kind && x.State === 'running' && name && String(x.Note || '').indexOf(name) >= 0; })[0];
          if (j && S) {
            if (kind === 'editor.make') { jobs.make = { how: { undo: /previous/.test(String(j.Note)) }, rel: S.clip.Rel, watch: null }; paintTools(); unloadMedia(); mediaNote('Still working on this clip.'); }
            var w = api.watchJob(j.Id, onUpdate, 800); if (kind === 'editor.cues') { jobs.cue = { rel: S.clip.Rel, watch: w }; } else { jobs.make.watch = w; }
          } else if (kind === 'editor.cues') { jobs.cue = null; showCaptions(); }
        }, function () { });
      }

      // ---------- your sounds (left; Clip-Editor.ps1:621-641) ----------
      function chosenSound() { var i = sndList.chosen(); return i >= 0 ? soundFiles[i] : null; }
      function showLibrary(list) {
        var keep = chosenSound(); soundFiles = list || [];
        sndList.setItems(soundFiles.map(function (s) { return { title: s.Base, tip: s.Name }; }));
        var at = 0; if (keep) { soundFiles.forEach(function (s, i) { if (s.Name === keep.Name) { at = i; } }); }
        if (soundFiles.length) { sndList.choose(at); }
        sndNote.textContent = soundFiles.length ? '' : 'No sounds yet. Add a file to bring in your own.'; sndNote.hidden = !!soundFiles.length;
        ui.tip(sndNote, soundFiles.length ? '' : 'No sounds yet. Press "Add a file..." to bring in your own.');
        paintTools();
      }
      function placeSound() {
        var it = chosenSound(); if (!it || !S) { return; }
        var f = r2(S.lastPos);
        S.sounds.push(newSoundAt(f, it.Name, 0.8)); S.soundDirty = true;
        selectThing({ Kind: 'sound', Index: S.sounds.length - 1 }); refreshAll();
        say('Sound added at ' + fmt(f) + '. Play from just before it.', 'Sound added at ' + fmt(f) + '. Press Play from a little before it to hear it against the clip.');
      }
      // "Add a file...": the files he chose, after the confirm step, go up in parts (Routes\editor.ps1 addsound)
      fileIn.addEventListener('change', function () {
        var fs = [].slice.call(fileIn.files || []).filter(function (f) { return /\.(mp3|wav|m4a|ogg)$/i.test(f.name); });
        if (!fs.length) { if ((fileIn.files || []).length) { say('A sound is an mp3, wav, m4a or ogg file.', null, 'bad'); } addArm.root.hidden = true; return; }
        pendingFiles = fs;
        var label = fs.length === 1 ? 'Add ' + fs[0].name : 'Add ' + fs.length + ' sound files';
        addArm.setLabel(label.length > 40 ? label.slice(0, 38) + '...' : label); ui.tip(addArm.button, fs.map(function (f) { return f.name; }).join(', '));
        addArm.setAsk('Press again: kept in your sounds for every clip.'); addArm.root.hidden = false; addArm.button.focus();
        say('Press ' + (fs.length === 1 ? 'Add' : 'Add ' + fs.length) + ' to bring ' + (fs.length === 1 ? 'it' : 'them') + ' in.');
      });
      var pendingFiles = [];
      function uploadChosen() {
        var fs = pendingFiles.slice(); pendingFiles = []; addArm.root.hidden = true; if (!fs.length) { return; }
        var n = 0, last = null;
        function one(i) {
          if (i >= fs.length) { if (last) { showLibrary(last); } say(n + ' sound' + (n !== 1 ? 's' : '') + ' added to your sounds, for every clip.', n + ' sound' + (n !== 1 ? 's' : '') + ' added to your sounds. They are kept for every clip.'); return; }
          var f = fs[i]; if (f.size > 15 * 1024 * 1024) { say(f.name + ' is over 15 MB. It was not added.', null, 'bad'); one(i + 1); return; }
          var parts = Math.max(1, Math.ceil(f.size / CHUNK)), up = '';
          var a = new Uint8Array(16); crypto.getRandomValues(a); a.forEach(function (x) { up += (x < 16 ? '0' : '') + x.toString(16); });
          function part(k) {
            if (k >= parts) { n++; one(i + 1); return; }
            say('Adding ' + f.name + ', part ' + (k + 1) + ' of ' + parts + '.');
            var rd = new FileReader();
            rd.onload = function () { var data = String(rd.result).replace(/^data:[^,]*,/, '');
              api.postJson('/api/editor/addsound', { name: f.name, upload: up, part: k, parts: parts, data: data }).then(function (res) { if (res && res.data && res.data.Sounds) { last = res.data.Sounds; } part(k + 1); },
                function (e) { say(f.name + ': ' + String(e.message || e), null, 'bad'); one(i + 1); }); };
            rd.onerror = function () { say(f.name + ' could not be read.', null, 'bad'); one(i + 1); };
            rd.readAsDataURL(f.slice(k * CHUNK, Math.min(f.size, (k + 1) * CHUNK)));
          }
          part(0);
        }
        one(0);
      }

      // ---------- the timeline (Clip-Editor.ps1:345-468) ----------
      function box(cls, left, top, w, h, text) { var d = el('div', cls, text); d.style.left = left + 'px'; d.style.top = top + 'px'; if (w !== null) { d.style.width = w + 'px'; } d.style.height = h + 'px'; cv.appendChild(d); return d; }
      function drawTimeline() {
        ui.clear(cv);
        var open = !!(S && S.dur > 0), w = tlWidth();
        box('ed-lane', 0, 0, w, TL.RulerH); box('ed-lane', 0, TL.CapY, w, TL.CapH); box('ed-lane' + (open ? ' ed-stage' : ''), 0, TL.VidY, w, TL.VidH); box('ed-lane', 0, TL.SndY, w, TL.SndH);
        cv.setAttribute('aria-valuemax', open ? String(r1(S.shown)) : '0');
        if (!open) { return; }
        updateGone(); var pps = w / S.shown;
        var step = S.shown > 120 ? 20 : S.shown > 60 ? 10 : S.shown > 25 ? 5 : 2;
        for (var t = 0; t <= S.shown; t += step) { var rx = w * t / S.shown; box('ed-tick', rx, 0, 1, TL.RulerH); box('ed-tlab', rx + 4, 3, null, 16, fmtWhole(t)); }
        // the pictures, one stretch for each part still in the clip
        var edges = [0]; S.gone.forEach(function (g) { edges.push(g.A, g.B); }); edges.push(S.dur);
        for (var q = 0; q < edges.length - 1; q += 2) {
          var ka = edges[q], kb = edges[q + 1]; if (kb - ka < 0.03) { continue; }
          var clipBox = box('ed-strip', tx(ka), TL.VidY, pps * (kb - ka), TL.VidH);
          var im = el('img', { attrs: { alt: '' } }); im.src = '/api/editor/strip?clip=' + encodeURIComponent(S.clip.Rel) + '&v=' + encodeURIComponent(S.clip.Name); im.style.width = (pps * S.dur) + 'px'; im.style.left = (-pps * ka) + 'px';
          im.onerror = function () { this.hidden = true; }; clipBox.appendChild(im);
        }
        if (S.T0 > 0.3) { box('ed-tease', 0, TL.VidY, tx(S.T0), TL.VidH); box('ed-tag', 4, TL.VidY + 4, null, 16, 'tease'); }
        var pf = srcToFin(S.payoff);
        if (pf !== null) { var px = tx(pf); box('ed-payoff', px, TL.VidY - 2, 1, TL.VidH + 4); box('ed-tag', px > w - 56 ? px - 50 : px + 4, TL.VidY + TL.VidH - 20, null, 16, 'payoff'); }
        // the pieces: a gap at every split, a frame round the selected one
        var ps = pieces();
        ps.forEach(function (pc) {
          var isSel = S.sel && S.sel.Kind === 'piece' && Math.abs(S.sel.A - pc.A) < 0.02 && Math.abs(S.sel.B - pc.B) < 0.02;
          box('ed-piece' + (isSel ? ' sel' : ''), tx(pc.A) + 1, TL.VidY, Math.max(3, tx(pc.B) - tx(pc.A) - 2), TL.VidH);
        });
        ps.slice(1).forEach(function (pc) { box('ed-gap', tx(pc.A) - 1, TL.VidY, 2, TL.VidH); });
        // caption blocks
        S.cues.forEach(function (cu, idx) {
          if (cu.deleted) { return; }
          var a = srcToFin(cu.start), b = srcToFin(cu.end); if (a === null && b === null) { return; }
          if (a === null) { a = Math.max(S.T0, b - (cu.end - cu.start)); } if (b === null) { b = Math.min(S.dur, a + (cu.end - cu.start)); }
          var isSel = S.sel && S.sel.Kind === 'cap' && S.sel.Index === idx;
          var bt = el('button', { cls: 'ed-cap' + (isSel ? ' sel' : ''), attrs: { 'aria-label': 'Caption line: ' + cu.text } }, cu.text); bt.type = 'button'; ui.tip(bt, cu.text);
          bt.style.left = tx(a) + 'px'; bt.style.top = TL.CapY + 'px'; bt.style.width = Math.max(6, tx(b) - tx(a) - 1) + 'px'; bt.style.height = TL.CapH + 'px';
          bt.addEventListener('pointerdown', function (e) { e.stopPropagation(); });
          bt.addEventListener('click', function () { selectThing({ Kind: 'cap', Index: idx }); });
          cv.appendChild(bt);
        });
        // the two ends of the clip: drag one to trim it shorter, or back out to bring footage back
        [['L', keptStart()], ['R', keptEnd()]].forEach(function (hd) {
          var hx = hd[0] === 'L' ? tx(hd[1]) : tx(hd[1]) - 9;
          var h = box('ed-handle', hx, TL.VidY, 9, TL.VidH); h.dataset.side = hd[0];
          ui.tip(h, hd[0] === 'L' ? 'Drag right to trim the start. Drag left to start earlier.' : 'Drag left to trim the end. Drag right to end later.');
          h.addEventListener('pointerdown', function (e) { e.stopPropagation(); e.preventDefault(); beginDrag(e, { kind: 'trim', side: hd[0], el: h, left: hx }); });
        });
        [[S.s0 - S.startS, 'start'], [S.endS - S.e0, 'end']].forEach(function (p) { if (p[0] > 0.01) { box('ed-plus', p[1] === 'start' ? tx(S.T0) + 4 : w - 58, TL.VidY + 18, null, 18, '+' + r1(p[0]) + ' s'); } });
        // sections cut out when the clip was made: a small mark where the clip joins (a new cut is simply gone; Undo brings it back)
        S.cuts.forEach(function (cu, kidx) {
          if (isNewCut(cu)) { return; }
          var isSel = S.sel && S.sel.Kind === 'cut' && S.sel.Index === kidx;
          var j = S.T0 + cu.from - S.s0; S.baseCuts.forEach(function (o) { if (o.to <= cu.from) { j -= (o.to - o.from); } });
          var b = el('button', { cls: 'ed-cutmark' + (isSel ? ' sel' : ''), attrs: { 'aria-label': 'A section cut out here' } }); b.type = 'button';
          ui.tip(b, 'A section was cut out here (' + r1(cu.to - cu.from) + ' s). Click to select it and put it back.');
          b.style.left = (tx(j) - 10) + 'px'; b.style.top = (TL.VidY - 4) + 'px'; b.style.height = (TL.VidH + 8) + 'px';
          b.addEventListener('pointerdown', function (e) { e.stopPropagation(); });
          b.addEventListener('click', function () { selectThing({ Kind: 'cut', Index: kidx }); });
          cv.appendChild(b);
        });
        // sounds: drag to move
        S.sounds.forEach(function (sd, sidx) {
          var f = soundFin(sd); if (f === null) { return; }
          var isSel = S.sel && S.sel.Kind === 'sound' && S.sel.Index === sidx;
          var b = el('button', { cls: 'ed-snd' + (isSel ? ' sel' : ''), attrs: { 'aria-label': 'Sound ' + sd.file } }, String(sd.file).replace(/\.[^.]+$/, '')); b.type = 'button';
          ui.tip(b, 'Drag to move. Click to select.');
          b.style.left = tx(f) + 'px'; b.style.top = TL.SndY + 'px'; b.style.height = TL.SndH + 'px';
          b.addEventListener('pointerdown', function (e) { e.stopPropagation(); beginDrag(e, { kind: 'sound', index: sidx, el: b, left: tx(f) }); });
          b.addEventListener('click', function (e) { if (e.detail === 0) { selectThing({ Kind: 'sound', Index: sidx }); } });      // the keyboard's Enter (a pointer press selects on release)
          cv.appendChild(b);
        });
        // markers: a numbered flag on the ruler with a line down the tracks. Click to write the note, drag to move.
        S.marks.forEach(function (mk, midx) {
          var f = soundFin(mk); if (f === null) { return; }
          var isSel = S.sel && S.sel.Kind === 'mark' && S.sel.Index === midx;
          box('ed-markline', tx(f), TL.RulerH, 2, TL.H - TL.RulerH);
          var b = el('button', { cls: 'ed-mark' + (isSel ? ' sel' : ''), attrs: { 'aria-label': 'Marker ' + (midx + 1) } }, String(midx + 1)); b.type = 'button';
          ui.tip(b, String(mk.note || '').trim() ? mk.note : 'Marker with no note yet. Click it and type what should change here.');
          var mx = Math.max(0, tx(f) - 12); b.style.left = mx + 'px'; b.style.top = '0px';
          b.addEventListener('pointerdown', function (e) { e.stopPropagation(); beginDrag(e, { kind: 'mark', index: midx, el: b, left: mx }); });
          b.addEventListener('click', function (e) { if (e.detail === 0) { selectThing({ Kind: 'mark', Index: midx }); focusNote(); } });
          cv.appendChild(b);
        });
        var ph = el('div', { id: 'ed-playhead', attrs: { 'aria-hidden': 'true' } }); ph.appendChild(el('span', 'knob')); cv.appendChild(ph);
        paintPlayhead();
      }
      function beginDrag(e, d) { if (!S) { return; } d.startX = e.clientX - cv.getBoundingClientRect().left; d.moved = false; d.pid = e.pointerId; drag = d; try { cv.setPointerCapture(e.pointerId); } catch (x) { } }
      cv.addEventListener('pointerdown', function (e) {
        if (!S || S.dur <= 0 || e.button !== 0) { return; }
        e.preventDefault(); cv.focus();
        var r = cv.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top, f = xToFin(x);
        drag = { kind: 'scrub', pid: e.pointerId }; try { cv.setPointerCapture(e.pointerId); } catch (x2) { }
        if (block.playing()) { /* scrubbing while it plays, as today */ }
        seekTo(f);
        if (y >= TL.VidY - 2 && y <= TL.VidY + TL.VidH + 2) { var pc = pieceAt(f); selectThing(pc ? { Kind: 'piece', A: pc.A, B: pc.B } : null, true); }
      });
      cv.addEventListener('pointermove', function (e) {
        if (!drag || !S) { return; }
        var x = e.clientX - cv.getBoundingClientRect().left, w = tlWidth();
        if (drag.kind === 'scrub') { seekTo(xToFin(x)); return; }
        if (Math.abs(x - drag.startX) > 3) { drag.moved = true; }
        if (!drag.moved) { return; }
        var lim = drag.kind === 'mark' ? w - 24 : drag.kind === 'trim' ? w - 9 : w - 10;
        drag.el.style.left = Math.max(0, Math.min(lim, drag.left + x - drag.startX)) + 'px';
      });
      function endDrag() {
        var d = drag; drag = null; if (!d || !S) { return; }
        if (d.kind === 'sound') {
          if (d.moved) { var f = xToFin(parseFloat(d.el.style.left)), sd = S.sounds[d.index]; S.sounds[d.index] = newSoundAt(f, sd.file, sd.volume); S.soundDirty = true; }
          selectThing({ Kind: 'sound', Index: d.index }); trackEdits();
        } else if (d.kind === 'mark') {
          if (d.moved) { S.marks[d.index] = newMarkAt(xToFin(parseFloat(d.el.style.left) + 12), S.marks[d.index].note); }
          selectThing({ Kind: 'mark', Index: d.index }); trackEdits(); focusNote();
        } else if (d.kind === 'trim') {
          if (d.moved) { moveEdge(d.side, (parseFloat(d.el.style.left) - d.left) * S.shown / tlWidth()); } else { drawTimeline(); }
        }
      }
      cv.addEventListener('pointerup', function (e) { try { cv.releasePointerCapture(e.pointerId); } catch (x) { } endDrag(); });
      cv.addEventListener('pointercancel', function () { drag = null; });
      cv.addEventListener('lostpointercapture', function () { if (drag && drag.kind === 'scrub') { drag = null; } });
      window.addEventListener('resize', function () { if (api.isCurrent()) { drawTimeline(); } });

      // ---------- keys, the way a video editor has them (Clip-Editor.ps1:716-728) ----------
      document.addEventListener('keydown', function (e) {
        if (!api.isCurrent() || !S) { return; }
        var t = e.target, tag = t && t.tagName ? t.tagName.toLowerCase() : '';
        if (tag === 'input' || tag === 'textarea' || tag === 'select' || (t && t.isContentEditable)) { return; }
        var ctrl = e.ctrlKey || e.metaKey, k = e.key;
        // a focused button, tab, choice or list row keeps its own Enter, Space and arrows (today Space always played: see the report)
        var onControl = t && t !== cv && t.closest && t.closest('button, [role=radio], [role=tab], [role=option], [role=switch]');
        if (ctrl && (k === 'b' || k === 'B')) { e.preventDefault(); splitAtPlayhead(); }
        else if (ctrl && (k === 'y' || k === 'Y' || ((k === 'z' || k === 'Z') && e.shiftKey))) { e.preventDefault(); stepUndo(true); }
        else if (ctrl && (k === 'z' || k === 'Z')) { e.preventDefault(); stepUndo(false); }
        else if (!ctrl && !e.altKey && (k === 'm' || k === 'M')) { e.preventDefault(); addMarker(); }
        else if (k === 'Delete' || k === 'Backspace') { e.preventDefault(); removeSelected(); }
        else if ((k === 'ArrowLeft' || k === 'ArrowRight') && !onControl) { e.preventDefault(); var by = e.shiftKey ? 1.0 : 0.2; stepPlayhead(k === 'ArrowLeft' ? -by : by); }
        else if (k === 'Home' && !onControl) { e.preventDefault(); stepPlayhead(-99999); }
        else if ((k === ' ' || k === 'Spacebar') && !onControl) { e.preventDefault(); togglePlay(); }
      });

      // ---------- everything redrawn (Clip-Editor.ps1:644-648) ----------
      function paintTools() {
        var open = !!S, busy = !!jobs.make, srcOk = !!(S && S.clip.SrcOk), n = markNotes().length;
        ['UndoEdit', 'RedoEdit', 'Split', 'Delete', 'StartHere', 'EndHere', 'Mark', 'StartEarlier', 'EndLater'].forEach(function (k) { T[k].disabled = !open; });
        if (open) { T.UndoEdit.disabled = !S.undo.length; T.RedoEdit.disabled = !S.redo.length; }
        [toStartB, stepBackB, playB, stepFwdB].forEach(function (b) { b.disabled = !open; });
        makeB.disabled = !open || busy || !srcOk;
        resetB.button.disabled = !open || !isDirty();
        aiB.setLabel(n ? 'Send ' + n + ' marker' + (n !== 1 ? 's' : '') + ' to the AI' : 'Send markers to the AI');
        aiB.button.disabled = !open || busy || !n || !srcOk;
        prevB.button.disabled = !open || busy || !S.clip.UndoOk;
        hearB.disabled = !soundFiles.length || !open; placeB.disabled = !soundFiles.length || !open;
        cv.setAttribute('aria-disabled', open ? 'false' : 'true');
      }
      function refreshAll() {
        if (S) {
          updateGone();
          if (!block.playing()) { S.gone.forEach(function (g) { if (S.lastPos > g.A + 0.01 && S.lastPos < g.B) { seekTo(g.B >= bodyEnd() - 0.02 ? Math.max(0, g.A - 0.05) : g.B); } }); }      // the playhead never sits in a deleted part
        }
        trackEdits(); showCaptions(); showProps(); drawTimeline(); paintTools();
      }

      // ---------- open a clip (Clip-Editor.ps1:732-778) ----------
      function setTitles(c) {
        var t = $('ed-title'), k = $('ed-kind');
        if (!c) { t.textContent = 'Clip editor'; k.textContent = 'Open a clip from the Library, under Finished, with Edit clip.'; ui.tip(k, ''); return; }
        t.textContent = c.Title || (c.Song ? c.Song + (c.At ? ', at ' + c.At : '') : c.Base); ui.tip(t, c.Name);
        var full = c.LayoutName + '. You are editing the finished clip. Trims and cuts preview straight away; the clip itself changes when you press "Make the clip again".';
        k.textContent = (c.Title ? '' : 'No headline yet. ') + c.LayoutName + ': edits preview now, kept on Make the clip again.'; ui.tip(k, full);
      }
      function openClip(rel) {
        stopSounds(); block.pause();
        return api.fetchJson('/api/editor' + (rel ? '?clip=' + encodeURIComponent(rel) : '')).then(function (d) {
          var c = d.Clip; S = null; jobs.cue = null;
          setTitles(c);
          if (!c) {
            block.load(null); mediaNote('No clip is open.');
            hint.textContent = ''; ui.tip(hint, '');
            showLibrary(d.Sounds); showCaptions(); showProps(); drawTimeline(); paintTools();
            if (rel) { say('That clip is not one of the finished clips.', null, 'bad'); } else { say(''); }
            return;
          }
          S = { clip: c, dur: c.Dur, srcDur: c.SrcDur, s0: c.S0, e0: c.E0, T0: c.T0, mapExact: c.MapExact, payoff: c.Payoff, hookShaped: c.HookShaped,
            baseCuts: c.BaseCuts.map(function (x) { return { from: x.from, to: x.to }; }).sort(function (a, b) { return a.from - b.from; }),
            cues: [], sounds: [].concat(c.Sounds || []).map(function (s) { return { at: s.at, atClip: s.atClip, file: s.file, volume: Number(s.volume) }; }),
            capDirty: false, soundDirty: false, sel: null, splits: [], marks: [], lastPos: 0, playing: false, undo: [], redo: [], editKey: null, gone: [], shown: 0.1, pendingAsk: false, seekAt: 0 };
          S.startS = S.s0; S.endS = S.e0; S.cuts = S.baseCuts.map(function (x) { return { from: x.from, to: x.to }; });
          mediaNote(''); block.load(c.Rel);
          say(c.SrcOk ? '' : 'The found clip is gone: watch only, it cannot be made again.', c.SrcOk ? '' : 'The found clip this was made from is gone, so it can be watched here but not made again.');
          hint.textContent = 'Ctrl+B split, Del delete, Ctrl+Z undo, M marker, Space play.';
          ui.tip(hint, 'Click the timeline to move. Drag an end of the clip to trim. Ctrl+B split, Del delete, Ctrl+Z undo, M marker, Space play.');
          showLibrary(d.Sounds);
          if (c.SrcOk) { startListening(); }
          refreshAll();
        }, function (e) { say(String(e.message || e), null, 'bad'); });
      }
      function dropEdits() { if (!S) { return; } var rel = S.clip.Rel; openClip(rel).then(function () { say('Your edits were dropped. The clip itself was not changed.', 'Your edits on this page were dropped. The clip itself was not changed.'); }); }
      function goBack() { pauseClip(); api.navigate('library', S ? { clip: S.clip.Rel } : {}); }

      this._enter = function (params) {
        params = params || {};
        var want = params.clip ? String(params.clip) : '';
        if (want && (!S || S.clip.Rel !== want)) { return openClip(want); }
        if (!S && !want) { return openClip(''); }
        // back on the page: load the clip again, edits kept (Clip-Editor.ps1:874)
        reloadMedia(); drawTimeline(); startTick();
        if (S && !jobs.make) { attachRunning('editor.make', S.clip.Name, function (j) { onChangeUpdate(j, { undo: /previous/.test(String(j.Note)) }); }); }
        return null;
      };
      // Leaving the page lets go of the clip file, so the Library can change or undo it. Edits not yet made stay on this page.
      this._leave = function () { pauseClip(); if (S) { block.load(null); } if (tick.raf) { cancelAnimationFrame(tick.raf); tick.raf = 0; } };
      showLibrary([]); showCaptions(); showProps(); drawTimeline(); paintTools();
    },
    enter: function (params) { return this._enter(params); },
    leave: function () { this._leave(); },
    menuStop: function () { return null; }
  });
})();
