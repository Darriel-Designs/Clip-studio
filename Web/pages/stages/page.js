// The Stages page (Clip-Stages.ps1 with Seat-Desk.ps1), as a page module. Every word and number comes from /api/stages and /api/stages/clip (Routes\stages.ps1:
// the engine's Stages.ps1, Seats.ps1 and Run-Wait.ps1). The page only lays it out, shortens a long line to its first sentence or 12 words (the whole sentence is the
// tooltip: the audit, ruling 17), and sends your calls back as guarded POSTs. Long work (Hand on, keep a held-back moment, send a clip back) is a registered job.
// The audit's structural rulings are kept here: one level of box (hairlines, no cards), each thing said once ("Needs you" in its own column only, one "Open clip"
// button per item), red only on the rail's stopped stage and the Needs you count, no chevrons except the caret of an open row, no middle dots, sentence case.
// A button with words has no icon: the word is enough (AMBER 1:23 pm 11-29, W-0617).
// Text is only ever set with textContent; elements only with createElement (through api.el and the components).
(function () {
  'use strict';

  ClipStudio.registerPage('stages', {
    mount: function (root, api) {
      var ui = api.ui, el = api.el;
      root.setAttribute('data-fluid', 'beside');      // fills the column and starts beside the open menu: the shell pads it by --menu-beside and moves it with the fold (app.css)
      var st = { rec: '', stage: '', desk: '', data: null, clip: null, view: 'rec', open: {}, how: false, sig: '', poll: 0, seq: 0, cseq: 0, jobs: {}, jobEnd: null, said: null, folder: false, back: '' };

      // ---------- words ----------
      // A help sentence or label is shown as its first sentence, or its first 12 words, with the whole line as the tooltip (ruling 17). A RECORD (a history line, a note,
      // a job's scope, a clip's name) is shown whole and wrapped, never cut: whole().
      function shortWords(t) {
        t = String(t || '').trim(); if (!t) { return ''; }
        if (t.split(/\s+/).length <= 12) { return t; }
        var m = /^(.+?[.!?])(\s|$)/.exec(t), first = m ? m[1] : t;
        var w = first.split(/\s+/); if (w.length > 12) { first = w.slice(0, 12).join(' ').replace(/[,;:]$/, '') + '...'; }
        return first;
      }
      function say(node, t, tipAlso) {
        t = plain(t); var s = shortWords(t); node.textContent = s;
        var full = (tipAlso ? plain(tipAlso) : '') || (s !== t.trim() ? t : ''); if (full) { ui.tip(node, full); } else { node.removeAttribute('title'); }
        return node;
      }
      // plain words for the engine's: who did a job ('Measured' is a count, 'The rules' is the fixed checks), and the layout name for a cut that opens on the song's line
      var PLAIN = { 'Measured': 'Counted', 'The rules': 'Automatic' };
      // 'Hook cut' is 'Opening cut' wherever Stages shows it: in a line, a label, a chip or a tooltip (F5 of the final look review, 11-29: the clip's own page still said Hook cut)
      function plain(t) { return String(t === null || t === undefined ? '' : t).replace(/Hook cut/g, 'Opening cut'); }
      function plainWho(t) { t = plain(t); return Object.prototype.hasOwnProperty.call(PLAIN, t) ? PLAIN[t] : t; }
      function pchip(t, k) { return ui.chip(plainWho(t), k); }
      // The last two words stay together, so no word stands alone on a line: they sit in one span the stylesheet keeps whole (.keep in page.css), with a PLAIN space between them.
      // (A no-break space comes back from a headless probe as a broken character, and tests read these lines.) A pair over 32 letters is left to wrap as it will.
      function keepEnd(node, t) {
        ui.clear(node); t = String(t === null || t === undefined ? '' : t); var m = /^(?:(.*\S) )?(\S+ \S+)$/.exec(t);
        if (!m || m[2].length > 32) { node.textContent = t; return node; }
        if (m[1]) { node.appendChild(document.createTextNode(m[1] + ' ')); }
        node.appendChild(el('span', 'keep', m[2])); return node;
      }
      // '14 of 14 checks passed' reads '14 of 14 passed' in the narrow Checks column, on one line (AMBER 1:23 pm): the column's head already says Checks
      function shortChecks(t) { return plain(t).replace(/ checks passed$/, ' passed'); }
      function whole(node, t) { node.textContent = plain(t).trim(); node.removeAttribute('title'); return node; }
      function line(cls, t, tip) { return whole(el('p', 'st-line' + (cls ? ' ' + cls : '')), t); }
      function help(cls, t, tip) { return say(el('p', 'st-line' + (cls ? ' ' + cls : '')), t, tip); }
      function label(t) { return el('h3', 'st-label', t); }

      // ---------- the studio floor (slice 1, 11-30): the first screen, one window high ----------
      // The rendered studio fills the page beside the strip; the sections that hold clips are left bright, an empty one dimmed, and where clips need him a red edge, a red
      // pool and one red number. Everything drawn comes from the answer's Stations (Stages-Model.ps1 Get-StStations: Key, Name, Count, Needs, State, Look, Number, Gold).
      // Nothing is below it (slice 3b, 12-01): the floor is the whole page.
      // ONE picture: its address, its version and its size are named here and nowhere else. Change the picture -> change FLOOR.v (the window keeps a picture by its address).
      var FLOOR = { file: 'studio-floor-gold.jpg', v: '1', w: 2688, h: 1520 };
      FLOOR.src = '/static/img/' + FLOOR.file + '?v=' + FLOOR.v;
      var FIT = [40, 150, 2650, 1390];      // the floor and its props, in picture pixels: scaled evenly to the largest that fits the room, centred (the mock's 'the floor is the page')
      // Each section's two outlines, in picture pixels (outlines-gold-1.json, final for slice 1), keyed by the engine's stage keys (the json's Understand ... Post):
      // press = the tile (what a press hits); light = the tile and the props standing on it (what is not dimmed when the section is lit). plainDim = the black over a
      // plain-lit section's light region (1 - 55 / its undimmed mean, measured at 1448). The dim per look is ONE table: red 0, lit its plainDim, dark the empty level.
      var OUT = {
        understand: { press: [[262, 446], [822, 446], [796, 772], [196, 772]], plainDim: 0.12,
          light: [[[262, 446], [822, 446], [796, 772], [196, 772]], [[300, 446], [298, 322], [372, 238], [448, 228], [494, 296], [446, 352], [402, 352], [402, 446]], [[452, 446], [458, 346], [612, 336], [622, 382], [740, 378], [748, 446]]] },
        story: { press: [[842, 446], [1322, 446], [1326, 772], [812, 772]], plainDim: 0.18,
          light: [[[842, 446], [1322, 446], [1326, 772], [812, 772]], [[872, 446], [876, 244], [1250, 198], [1272, 212], [1272, 446]]] },
        cut: { press: [[1346, 446], [1880, 446], [1932, 772], [1344, 772]], plainDim: 0.22,
          light: [[[1346, 446], [1880, 446], [1932, 772], [1344, 772]], [[1392, 446], [1395, 282], [1408, 264], [1600, 258], [1612, 272], [1802, 264], [1818, 282], [1818, 446]]] },
        look: { press: [[1910, 442], [2430, 442], [2490, 772], [1946, 772]], plainDim: 0.32,
          light: [[[1910, 442], [2430, 442], [2490, 772], [1946, 772]], [[2006, 446], [2014, 286], [2094, 258], [2098, 244], [2126, 240], [2130, 182], [2180, 182], [2184, 242], [2205, 246], [2208, 264], [2262, 292], [2262, 446]],
            [[2410, 308], [2408, 325], [2401, 341], [2391, 355], [2377, 365], [2361, 372], [2344, 374], [2327, 372], [2311, 365], [2297, 355], [2287, 341], [2280, 325], [2278, 308], [2280, 291], [2287, 275], [2297, 261], [2311, 251], [2327, 244], [2344, 242], [2361, 244], [2377, 251], [2391, 261], [2401, 275], [2408, 291]],
            [[2328, 372], [2358, 372], [2358, 446], [2328, 446]]] },
        sound: { press: [[190, 792], [1008, 792], [992, 1282], [70, 1282]], plainDim: 0.02, light: [[[190, 792], [1008, 792], [992, 1282], [70, 1282]]] },
        check: { press: [[1030, 792], [1720, 792], [1750, 1282], [1002, 1282]], plainDim: 0.08,
          light: [[[1030, 792], [1720, 792], [1750, 1282], [1002, 1282]], [[1160, 794], [1176, 762], [1566, 762], [1584, 794]]] },
        post: { press: [[1740, 792], [2500, 792], [2612, 1282], [1772, 1282]], plainDim: 0.52, light: [[[1740, 792], [2500, 792], [2612, 1282], [1772, 1282]]] }
      };
      var POOL = [[0, 0.55], [0.55, 0.22], [1, 0]];      // the red pool's stops (offset, opacity): a soft light on the floor at the tile's front, no hard edge
      // The soft edge of a lit or red section's PROPS on the wall behind them (part 0b, 11-30): the dim ramps off over 'reach' picture px outside each traced prop line
      // in 'steps' even steps, drawn in the one mask as plain strokes of the line, widest first. The tile's own outline (its edges touch the seams) is never softened.
      var EDGE = { reach: 30, steps: 15 };
      var NS = 'http://www.w3.org/2000/svg';
      function sv(tag, attrs, parent) { var e = document.createElementNS(NS, tag); Object.keys(attrs || {}).forEach(function (k) { e.setAttribute(k, String(attrs[k])); }); if (parent) { parent.appendChild(e); } return e; }
      function clearKids(n) { while (n.firstChild) { n.removeChild(n.firstChild); } }
      function pts(p) { return p.map(function (q) { return q[0] + ',' + q[1]; }).join(' '); }
      function pathOf(polys) { return polys.map(function (p) { return 'M' + p.map(function (q) { return q[0] + ' ' + q[1]; }).join('L') + 'Z'; }).join(''); }
      var floor = el('div', { id: 'st-floor', cls: 'st-floor' });
      var scene = sv('svg', { id: 'st-scene', viewBox: '0 0 ' + FLOOR.w + ' ' + FLOOR.h, preserveAspectRatio: 'none', role: 'group', 'aria-label': 'Stages of this recording, seven sections' });
      var defs = sv('defs', {}, scene);
      var pool = sv('radialGradient', { id: 'st-pool' }, defs); POOL.forEach(function (s) { sv('stop', { 'class': 'st-poolstop', offset: s[0], 'stop-opacity': s[1] }, pool); });
      // The dim's mask is a LUMINANCE mask (the SVG default mask-type): white lets the dim through whole, black not at all, a grey g lets g of it through.
      var dimMask = sv('mask', { id: 'st-dimmask', maskUnits: 'userSpaceOnUse', x: 0, y: 0, width: FLOOR.w, height: FLOOR.h }, defs);
      var pic = sv('image', { x: 0, y: 0, width: FLOOR.w, height: FLOOR.h, preserveAspectRatio: 'none' }, scene);
      pic.setAttribute('href', FLOOR.src);      // plain href (SVG 2: Safari 12 and later, every Edge): no xlink namespace
      var dimLayer = sv('g', { 'class': 'st-dimlayer' }, scene);      // what drawDim draws: today the one masked rect; a fall-back would put its polygons here
      // THE GROUND AT THE PICTURE'S EDGE (AMBER 12-01 6:17 am, ruling 9): where the picture is drawn smaller than the room (an edge of it inside the floor), its outer
      // GROUND.fade picture px (per edge) fade into the page ground (--studio-ground: the picture's own edge tone as drawn, measured) by one plain gradient per edge, and the ground
      // runs on past that edge (the svg draws outside its box), so the row an edge falls inside is ground, never a line. The picture itself is never retouched.
      // Over the dim, under the red marks and the presses; placeFloor shows only the edges that lie inside the floor.
      // fade, per edge, measured: the bottom's 60 ends below the platform's front rim (picture y about 1440), so it never runs into a prop; the top's 100 takes in the wall's
      // faint line about 60 px down (a fade that ended on it left a step of 1.03 at 1500 x 950); past: how far the ground runs on beyond the edge
      var GROUND = { fade: { top: 100, bottom: 60, left: 60, right: 60 }, past: 400 }, groundOf = {}, GF = GROUND.fade;
      var grounds = sv('g', { 'class': 'st-grounds' }, scene);
      [['top', 0, 0, 0, GF.top, -GROUND.past, -GROUND.past, FLOOR.w + 2 * GROUND.past, GROUND.past + GF.top],
        ['bottom', 0, FLOOR.h, 0, FLOOR.h - GF.bottom, -GROUND.past, FLOOR.h - GF.bottom, FLOOR.w + 2 * GROUND.past, GF.bottom + GROUND.past],
        ['left', 0, 0, GF.left, 0, -GROUND.past, -GROUND.past, GROUND.past + GF.left, FLOOR.h + 2 * GROUND.past],
        ['right', FLOOR.w, 0, FLOOR.w - GF.right, 0, FLOOR.w - GF.right, -GROUND.past, GF.right + GROUND.past, FLOOR.h + 2 * GROUND.past]].forEach(function (g) {
        // the gradient runs from the edge (the ground whole) to fade px in (none of it); before the edge it pads with the ground whole
        var lg = sv('linearGradient', { id: 'st-ground-' + g[0], gradientUnits: 'userSpaceOnUse', x1: g[1], y1: g[2], x2: g[3], y2: g[4] }, defs);
        sv('stop', { 'class': 'st-groundstop', offset: 0, 'stop-opacity': 1 }, lg); sv('stop', { 'class': 'st-groundstop', offset: 1, 'stop-opacity': 0 }, lg);
        groundOf[g[0]] = sv('rect', { x: g[5], y: g[6], width: g[7], height: g[8], fill: 'url(#st-ground-' + g[0] + ')', 'data-edge': g[0] }, grounds);
      });
      var reds = sv('g', { 'class': 'st-reds' }, scene);
      var presses = sv('g', { 'class': 'st-presses' }, scene), pressOf = {};
      Object.keys(OUT).forEach(function (k) { sv('clipPath', { id: 'st-clip-' + k }, defs).appendChild(sv('polygon', { points: pts(OUT[k].press) })); });
      // one press per section, back row first, so the front row (Sound, Check, Post) is drawn over it; fill 'transparent' (a fill of 'none' is not hit)
      Object.keys(OUT).forEach(function (k) {
        var p = sv('polygon', { 'class': 'st-press', points: pts(OUT[k].press), fill: 'transparent', tabindex: 0, role: 'button', 'data-key': k }, presses); pressOf[k] = p;
        p.addEventListener('click', function () { pressStation(k); });
        p.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ' || e.key === 'Spacebar') { e.preventDefault(); pressStation(k); } });
      });
      floor.appendChild(scene);
      // the title (slice 2): a button, the recording's title and ONE chevron after it (drawn as s5 draws it: two lines, in the theme's grey), that opens the title's menu
      var floorTitle = el('button', { id: 'st-floortitle', cls: 'st-floortitle', attrs: { 'aria-haspopup': 'true', 'aria-expanded': 'false', 'aria-controls': 'st-titlemenu' } }); floorTitle.type = 'button';
      var titleWords = el('span', { cls: 'st-titlewords' }); floorTitle.appendChild(titleWords);
      var chev = sv('svg', { 'class': 'st-chev', viewBox: '0 0 24 24', 'aria-hidden': 'true', focusable: 'false' }, floorTitle); sv('polyline', { points: '6,9 12,15 18,9' }, chev);
      floor.appendChild(floorTitle);
      var chips = el('div', { cls: 'st-chips', attrs: { 'aria-hidden': 'true' } }); floor.appendChild(chips);      // the numbers: the presses already say them
      var place = { k: 0, ox: 0, oy: 0 }, stations = [];
      if (window.CSS && CSS.supports && (CSS.supports('backdrop-filter', 'blur(1px)') || CSS.supports('-webkit-backdrop-filter', 'blur(1px)'))) { root.classList.add('st-frost'); }      // else the glass is a plain dark panel
      function emptyLevel() { var v = parseFloat(getComputedStyle(root).getPropertyValue('--studio-dim-level')); return v > 0 ? v : 0.6; }
      // THE DIM, in ONE function (so a no-mask fall-back, the same levels drawn as plain see-through polygons, can replace it): one black rect at the empty level through
      // the one mask. In the mask: white everywhere; a 'red' section's light region black (not dimmed); a 'lit' one black, then white at plainDim / the empty level over it
      // (a grey: that section's own dim); a 'dark' one untouched (dimmed whole). Back row first. Every plainDim is under the empty level (highest Post 0.52 of 0.60).
      function drawDim(list) {
        clearKids(dimMask); clearKids(dimLayer);
        sv('rect', { x: 0, y: 0, width: FLOOR.w, height: FLOOR.h, fill: 'white' }, dimMask);
        var level = emptyLevel();
        list.forEach(function (s) {
          var o = OUT[s.Key]; if (!o || (s.Look !== 'red' && s.Look !== 'lit')) { return; }
          var d = pathOf(o.light), props = pathOf(o.light.slice(1));
          // the props' soft edge: stroke m (of n, widest first, width 2 x reach x (n + 1 - m) / n) is black at 1 / (n + 2 - m), so where m strokes overlap the mask
          // is 1 - m / (n + 1): an even ramp from the full dim down to none at the traced line; the fill over them keeps the inside whole
          if (props) { for (var m = 1; m <= EDGE.steps; m++) { sv('path', { d: props, fill: 'none', stroke: 'black', 'stroke-width': (2 * EDGE.reach * (EDGE.steps + 1 - m) / EDGE.steps).toFixed(2), 'stroke-opacity': (1 / (EDGE.steps + 2 - m)).toFixed(4), 'stroke-linejoin': 'round', 'data-edge': s.Key }, dimMask); } }
          sv('path', { d: d, fill: 'black', 'data-key': s.Key, 'data-look': s.Look }, dimMask);
          if (s.Look === 'lit') {
            // a plain-lit section's own level, over the tile, the props and their ramp at once (one group, so where they overlap it is laid once): the ramp ends at it
            var g = sv('g', { opacity: Math.min(1, o.plainDim / level).toFixed(4), 'data-key': s.Key, 'data-look': 'lit' }, dimMask);
            sv('path', { d: d, fill: 'white' }, g);
            if (props) { sv('path', { d: props, fill: 'none', stroke: 'white', 'stroke-width': 2 * EDGE.reach, 'stroke-linejoin': 'round', 'data-edge': s.Key }, g); }
          }
        });
        sv('rect', { 'class': 'st-dim', x: 0, y: 0, width: FLOOR.w, height: FLOOR.h, mask: 'url(#st-dimmask)' }, dimLayer);
      }
      // needs him: a 2 px red line on the tile's two sides and its front edge (not its back edge, so it never crosses the props), and a soft red pool on the floor at the
      // tile's front, clipped to the tile (the clip is on the pool alone)
      function drawReds(list) {
        clearKids(reds);
        list.forEach(function (s) {
          var o = OUT[s.Key]; if (!o || s.Look !== 'red') { return; }
          var t = o.press, h = t[3][1] - t[0][1];
          // the section whose panel is open: as s2 marks it, the same line a little wider (3 px) and the pool whole (opacity 1): plain shapes, no filter, no motion
          var on = !panel.hidden && pan.key === s.Key;
          sv('ellipse', { 'class': 'st-pool', cx: (t[2][0] + t[3][0]) / 2, cy: (t[2][1] + t[3][1]) / 2 - h * 0.16, rx: (t[2][0] - t[3][0]) * 0.5, ry: h * 0.3, fill: 'url(#st-pool)', opacity: on ? 1 : 0.8, 'clip-path': 'url(#st-clip-' + s.Key + ')', 'data-key': s.Key }, reds);
          sv('polyline', { 'class': 'st-redline' + (on ? ' on' : ''), points: pts([t[0], t[3], t[2], t[1]]), 'data-key': s.Key }, reds);
        });
      }
      function drawChips(list) {
        ui.clear(chips);
        list.forEach(function (s) {
          if (!OUT[s.Key] || s.Key === 'understand' || s.Number === null || s.Number === undefined || (s.Look !== 'red' && s.Look !== 'lit')) { return; }
          var c = el('div', { cls: 'st-num st-glass' + (s.Look === 'red' ? ' red' : ''), attrs: { 'data-key': s.Key } }); c.appendChild(el('span', null, String(s.Number))); chips.appendChild(c);
        });
      }
      // the press's name: the stage's name and its state, in the rail's own words
      function nameStations(list) {
        var rail = (st.data && st.data.Rail) || [];
        list.forEach(function (s) { var p = pressOf[s.Key]; if (!p) { return; } var r = rail.filter(function (x) { return x.Id === s.Key; })[0]; p.setAttribute('aria-label', s.Name + (r && r.Word ? ': ' + r.Word : '')); });
      }
      // Place the picture: scaled evenly to the largest size at which the floor (FIT) fits the room, centred; the svg keeps the picture's proportions exactly.
      function placeFloor() {
        var bw = floor.clientWidth, bh = floor.clientHeight; if (!bw || !bh) { return; }
        var fw = FIT[2] - FIT[0], fh = FIT[3] - FIT[1], k = Math.min(bw / fw, bh / fh);
        place = { k: k, ox: (bw - fw * k) / 2 - FIT[0] * k, oy: (bh - fh * k) / 2 - FIT[1] * k };
        scene.style.left = place.ox + 'px'; scene.style.top = place.oy + 'px'; scene.style.width = (FLOOR.w * k) + 'px'; scene.style.height = (FLOOR.h * k) + 'px';
        // ruling 9: an edge's fade only where that edge of the drawn picture lies inside the floor (where the floor crops the picture there is no edge to meet)
        var inside = { top: place.oy > 0.5, bottom: place.oy + FLOOR.h * k < bh - 0.5, left: place.ox > 0.5, right: place.ox + FLOOR.w * k < bw - 0.5 };
        Object.keys(groundOf).forEach(function (e) { groundOf[e].style.display = inside[e] ? '' : 'none'; });
        Array.prototype.forEach.call(chips.children, function (c) { var f = OUT[c.getAttribute('data-key')].press[3]; c.style.left = Math.round(place.ox + f[0] * k + 6) + 'px'; c.style.top = Math.round(place.oy + f[1] * k - 50) + 'px'; });      // inside the tile, at its front-left corner
      }
      // The scene from a Stations list: the svg is built once and only its contents change, so a change seen by the 3 s watch never flashes.
      function drawScene(list) {
        stations = (list || []).filter(function (s) { return s && OUT[s.Key]; });
        drawDim(stations); drawReds(stations); drawChips(stations); nameStations(stations); placeFloor(); markFloor();
      }
      // slice 2: a press on a section opens its panel (a press on the open one closes it, on another switches)
      function pressStation(k) { floorPressed(); if (!panel.hidden && pan.key === k) { closePanel(true); } else { openPanel(k); } }
      // The floor's size watcher places the picture in the frame it is told about and marks the floor a frame later (AMBER 12-02 2:21 am: place in the same frame,
      // mark a frame later). Placed a frame late, the picture was painted at the old size for a frame during a resize (up to 8 px off at 12 px a frame, 30 at 40).
      // placeFloor only writes boxes inside the floor (the picture, its grounds, the number chips: all absolute, the floor clips them), so it resizes no box at the
      // floor's depth or above. markFloor toggles st-atfloor, which resizes the shell's tool line (app.js observes it): run in the callback, that is the browser's
      // 'ResizeObserver loop' error (MacWalk 12-01, measured on every arrival), so it waits for ONE next frame (one pending at a time). The first paint is placed at
      // once, not by the watcher: drawScene places it, and so does entering the page (the floor's size is known there, before the frame is drawn).
      var marking = 0;
      function markNextFrame() { if (marking) { return; } marking = requestAnimationFrame(function () { marking = 0; markFloor(); }); }
      if (window.ResizeObserver) { new ResizeObserver(function () { placeFloor(); markNextFrame(); }).observe(floor); } else { window.addEventListener('resize', function () { placeFloor(); markFloor(); }); }

      // ---------- the structure ----------
      // Slice 3b (AMBER 12-01 5:56 am, rulings 5, 6 and 8): the floor is the whole page. Nothing is below it any more: the crumb and 'Nothing is waiting...' are dropped;
      // the title and its short line and count are the title's menu's (ruling 1); the job's words are beside the gold chip (ruling 2); the rail's chips and fact lines are
      // each stage's desk's (rulings 3, 7); a clip's whole reason is its card's (ruling 4); each Needs-you button is reached through a section's panel (ruling 8).
      // What stays under the floor's place is a screen of its own, shown with the floor hidden: the empty line (no recording yet, ruling 6) or today's clip view.
      var clipView = el('div', { id: 'st-clip' }); clipView.hidden = true;
      var empty = ui.emptyLine(''); empty.id = 'st-empty'; empty.hidden = true;
      // that screen: a band the header's height stays at its top while it scrolls (the header's mark and words lie over it, as they lay over the window before)
      var below = el('div', { id: 'st-below', cls: 'st-below' }), band = el('div', { cls: 'st-band', attrs: { 'aria-hidden': 'true' } }); below.appendChild(band);
      below.appendChild(empty); below.appendChild(clipView); below.hidden = true;
      root.appendChild(floor); root.appendChild(below);
      // While the floor is the screen the header shows the mark alone (AMBER 11-30): the page's ONE class, st-atfloor, says so, and app.css hides the wordmark and the
      // status line by it (hidden, not removed, as for the open menu). On the clip view or the empty line (the floor hidden) they show as on every other page.
      // The screen under the floor's place is drawn only while it has something to show, so the floor alone never scrolls.
      function markFloor() { below.hidden = clipView.hidden && empty.hidden; root.classList.toggle('st-atfloor', !floor.hidden && root.scrollTop < floor.offsetHeight - band.offsetHeight); }
      root.addEventListener('scroll', markFloor);

      var mainB = ui.mainButton('', { onClick: function () { doMain(); } }); mainB.id = 'st-main'; mainB.classList.add('st-main');
      // the one gold button stands at the floor's foot right on a glass chip (page.css), in the floor itself: after the title, the panel and the title's menu in the reading order
      // beside it, on its left, the job's progress words (#st-status, the kit's status line: its live region kept) while a Hand on runs, one line on glass (AMBER 12-01
      // 5:56 am, ruling 2), and once it ended its last line (item 2, below)
      var goldRow = el('div', { id: 'st-goldrow', cls: 'st-goldrow' });
      var status = ui.statusLine(); status.root.id = 'st-status'; status.root.classList.add('st-jobline', 'st-glass'); status.root.hidden = true; goldRow.appendChild(status.root);
      var goldChip = el('div', { id: 'st-goldchip', cls: 'st-goldchip st-glass' }); goldChip.appendChild(mainB); goldRow.appendChild(goldChip); floor.appendChild(goldRow);
      // HOW A JOB ENDED (AMBER 12-01 8:46 am, item 2): the job's last line stays here once it ends. A plain line (Done., the engine's result line) goes at his next press
      // on the floor made while he sees it (a section, or the bare floor, while no panel hides it); an error line or 'could not start' is his red and is itself a button
      // (its own words its name), and goes only when it is pressed or the job is started again. The words are set here, so the line keeps its glass and its classes
      // (the kit's set renames them); the line is still the kit's live region. st.jobEnd: { bad } while an ended job's line is shown, else null.
      status.set = function (t, kind) {
        ui.clear(status.root); status.root.className = 'ui-status st-jobline st-glass' + (kind ? ' ' + kind : '');
        if (kind === 'bad' && t) { var b = el('button', { cls: 'st-jobpress', text: t }); b.type = 'button'; b.addEventListener('click', function () { jobGone(true); }); status.root.appendChild(b); }
        else { status.root.textContent = t || ''; }
      };
      function jobEnded(t, kind) { status.set(t, kind); status.root.hidden = false; st.jobEnd = { bad: kind === 'bad' }; }
      function jobGone(focusGold) { st.jobEnd = null; status.set(''); status.root.hidden = true; if (focusGold) { mainB.focus(); } }
      function floorPressed() { if (panel.hidden && st.jobEnd && !st.jobEnd.bad && !jobRunning('main')) { jobGone(false); } }

      // the chosen job's desk: shown only in a section's panel (About this stage); out of it, it is in no place on the page
      var desk = el('section', { id: 'st-desk', cls: 'st-desk', attrs: { 'aria-label': 'The chosen job' } });
      function deskOut() { if (desk.parentNode) { desk.parentNode.removeChild(desk); } }

      // ---------- slice 2 (12-01): a section pressed opens its panel; the title opens its menu ----------
      // THE PANEL: glass at the floor's left under the title (s2: 26 px in and 140 px down in the floor, 340 wide, the same at 1448 and 1500). Its head is the stage as
      // the rail says it (its number and title, the seat's name, the state's word: red only when it needs him); its rows are exactly the rows the engine counts at that
      // station (row.Stage is the key and row.Counted, the one filter Get-StStations counts by), each with its name and where it is now, in the row's own words. Under
      // them 'About this stage' puts today's desk (#st-desk, whole, moved here and back, never rebuilt) in the panel's place, with the stage's number and title on the
      // kit's crumb button (the clip view's way back) as the way back to the rows. The list and the desk scroll inside the panel; the panel never leaves the window.
      var pan = { key: '', mode: 'list', clip: '' };
      // its place (AMBER 12-01 3:16 am): two fixed places, never beside the section. At the floor's left for cut, look, check, post; mirrored at the right (the same top,
      // width and 26 px from the window's right edge) for the sections the left place would cover: understand, story, sound. It never covers the section it speaks for.
      var RIGHT = { understand: true, story: true, sound: true };
      var panel = el('section', { id: 'st-panel', cls: 'st-panel st-glass' }); panel.hidden = true;
      var panHead = el('div', 'st-panhead'), panLabel = el('p', { id: 'st-panlabel', cls: 'st-panlabel' }), panTitle = el('h2', { id: 'st-pantitle', cls: 'st-pantitle' }), panState = el('p', { id: 'st-panstate', cls: 'st-panstate' });
      panHead.appendChild(panLabel); panHead.appendChild(panTitle); panHead.appendChild(panState);
      var panList = el('div', { id: 'st-panlist', cls: 'st-panlist' });
      var aboutB = el('button', { id: 'st-about', cls: 'st-about', text: 'About this stage' }); aboutB.type = 'button';
      aboutB.addEventListener('click', function () { panToDesk(); });
      var panBack = ui.button('', { size: 'small', onClick: function () { panToList(true); } }); panBack.id = 'st-panback'; panBack.classList.add('st-crumbbtn');
      // its back chevron, drawn as the title's chevron is (two lines in the theme's grey), pointing back (AMBER 12-01 3:15 am): the button is the kit's, 44 px tall
      var backChev = sv('svg', { 'class': 'st-chev st-backchev', viewBox: '0 0 24 24', 'aria-hidden': 'true', focusable: 'false' }); sv('polyline', { points: '15,6 9,12 15,18' }, backChev); panBack.insertBefore(backChev, panBack.firstChild);
      var panDesk = el('div', { id: 'st-pandesk', cls: 'st-pandesk' });
      // THE CLIP'S CARD (slice 3, s3): a clip row pressed puts its card in the panel's place: its name, its still, 'Where it is now' with the row's Where (red when it needs
      // him), 'Checks' with the row's checks line, and ONE gold 'Open clip'. Every word is today's: the list's column heads (Where it is now, Checks), the clips list's own
      // short checks line, the clip button's words (Open clip). The way back is the desk's: the crumb button with the stage's name.
      var panCard = el('div', { id: 'st-pancard', cls: 'st-pancard' });
      var cardTitle = el('h2', { id: 'st-cardtitle', cls: 'st-cardtitle' }), cardRow = el('div', 'st-cardrow'), cardStill = el('div', { id: 'st-cardstill', cls: 'st-cardstill' }), cardFacts = el('div', 'st-cardfacts');
      function cardFact(k, id) { var f = el('div', 'st-cardfact'); f.appendChild(el('p', { cls: 'st-cardk', text: k })); var v = el('p', { id: id, cls: 'st-cardv' }); f.appendChild(v); cardFacts.appendChild(f); return v; }
      var cardWhere = cardFact('Where it is now', 'st-cardwhere');
      // under it, the whole reason (AMBER 12-01 5:56 am, ruling 4): the row's Reason, the Needs-you list's own for the same entry (Stages-Model.ps1 Get-StRowReason),
      // a line per line it has, wrapped, never cut
      var cardReason = el('div', { id: 'st-cardreason', cls: 'st-cardreason' }); cardWhere.parentNode.appendChild(cardReason);
      var cardChecks = cardFact('Checks', 'st-cardchecks');
      cardRow.appendChild(cardStill); cardRow.appendChild(cardFacts);
      var cardOpen = ui.mainButton('Open clip', { tip: 'See how it was made, and send it back with a note or pass it anyway.', onClick: function () { if (pan.clip) { loadClip(pan.clip); } } }); cardOpen.id = 'st-cardopen';
      panCard.appendChild(cardTitle); panCard.appendChild(cardRow); panCard.appendChild(cardOpen);
      panel.appendChild(panHead); panel.appendChild(panList); panel.appendChild(aboutB); panel.appendChild(panBack); panel.appendChild(panDesk); panel.appendChild(panCard);
      floor.appendChild(panel);
      function railOf(k) { return ((st.data && st.data.Rail) || []).filter(function (x) { return x.Id === k; })[0] || null; }
      function stationRows(k) { return ((st.data && st.data.Rows) || []).filter(function (r) { return r.Stage === k && r.Counted; }); }
      function drawPanel() {
        if (panel.hidden || !pan.key || !st.data || st.data.Empty) { return; }
        var r = railOf(pan.key), s = stations.filter(function (x) { return x.Key === pan.key; })[0];
        var name = r ? r.Title : (s ? s.Name : '');      // the stage's name alone (AMBER 12-01 3:16 am): the only number near a section is its count
        panel.setAttribute('aria-label', s ? s.Name : name);
        panel.classList.toggle('right', !!RIGHT[pan.key]);
        // the reason a row is here (row.Short, the engine's: the Needs-you list's short line), said only where it differs (AMBER 12-01 3:16 am): when every row has the
        // same one it is said ONCE, as the head's red state line in place of the rail's word, and the rows are names alone; else each row with one carries it under its
        // name. A row with none has no second line. Never the row's where-line.
        var list = stationRows(pan.key), why = list.map(function (x) { return plain(x.Short || '').trim(); });
        var same = list.length > 0 && why.every(function (w) { return w && w === why[0]; });
        panLabel.textContent = name; panTitle.textContent = r ? r.SeatName : ''; panState.textContent = same ? why[0] : (r ? r.Word : ''); panState.classList.toggle('red', same || (!!r && r.State === 'needs you'));
        var had = panList.contains(document.activeElement) ? Array.prototype.indexOf.call(panList.querySelectorAll('button'), document.activeElement) : -1;
        ui.clear(panList);
        list.forEach(function (row, i) {
          var b = el('button', { cls: 'st-panrow ' + row.Kind, attrs: { 'data-key': row.Key } }); b.type = 'button';
          b.appendChild(keepEnd(el('span', 'a'), plain(row.Name))); if (!same && why[i]) { b.appendChild(keepEnd(el('span', 'b'), why[i])); }
          // a clip opens its card (slice 3); a waiting moment does what today's Needs-you button for it does (Do 'desk', stage story): that desk, in this panel's place
          b.addEventListener('click', function () { if (row.Kind === 'clip') { panToCard(row.Key); } else { panToDesk(); } });
          panList.appendChild(b);
        });
        if (had >= 0) { var again = panList.querySelectorAll('button')[had]; if (again) { again.focus(); } }
        panBack.setText(name);
        var cr = pan.mode === 'card' ? list.filter(function (x) { return x.Key === pan.clip; })[0] : null;
        if (pan.mode === 'card' && !cr) { pan.mode = 'list'; pan.clip = ''; }      // the clip is no longer at this station (a change seen by the watch): back to the rows
        if (cr) { drawClipCard(cr); }
        var desking = pan.mode === 'desk', carding = pan.mode === 'card', away = desking || carding;
        panHead.hidden = away; panList.hidden = away; aboutB.hidden = away; panBack.hidden = !away; panDesk.hidden = !desking; panCard.hidden = !carding;
        panel.classList.toggle('desk', desking); panel.classList.toggle('card', carding);
      }
      // the card from the row (what the page already has for it: Name, Still, Where, NeedsYou, Checks); the still is today's /media/still address, drawn at its own
      // proportions; a clip with no still has no picture box
      function drawClipCard(row) {
        cardTitle.textContent = plain(row.Name);
        cardWhere.textContent = plain(row.Where).trim(); cardWhere.classList.toggle('red', !!row.NeedsYou);
        // the engine opens a stopped clip's reason with the clip's name: 'In "<name>": ' (Stages.ps1:669, the name Get-ClipShownName -WithTime gives, the row's Name).
        // The card is that clip's own, so a line that opens with exactly that is shown from the words after it (AMBER 12-01 8:46 am, item 3); any other line whole.
        var own = 'In "' + plain(row.Name) + '": ';
        ui.clear(cardReason); plain(row.Reason).split('\n').forEach(function (t) { if (t.indexOf(own) === 0 && t.length > own.length) { t = t.slice(own.length); } if (t.trim()) { cardReason.appendChild(whole(el('p'), t)); } }); cardReason.hidden = !cardReason.firstChild;
        cardChecks.textContent = shortChecks(row.Checks);
        var src = row.Still ? '/media/still?path=' + encodeURIComponent(row.Still) + '&at=1' : '', im = cardStill.querySelector('img');
        if (!src) { ui.clear(cardStill); } else if (!im || im.getAttribute('src') !== src) { ui.clear(cardStill); im = el('img', { attrs: { alt: '' } }); im.src = src; cardStill.appendChild(im); }
        cardStill.hidden = !src;
      }
      function openPanel(k) {
        dropClip(); closeMenu(false);
        if (!panel.hidden && pan.mode === 'desk') { deskOut(); }
        pan.key = k; pan.mode = 'list'; pan.clip = ''; panel.hidden = false; root.classList.add('st-panelopen');
        drawPanel(); drawReds(stations);
        var first = panel.querySelector('#st-panlist button, #st-about'); if (first) { first.focus(); }
      }
      function closePanel(focusBack) {
        if (panel.hidden) { return; }
        var k = pan.key;
        if (pan.mode === 'desk') { deskOut(); }      // the desk leaves the page with the panel (slice 3: it has no place below the floor)
        panel.hidden = true; pan.mode = 'list'; pan.key = ''; pan.clip = ''; root.classList.remove('st-panelopen'); drawReds(stations);
        if (focusBack && pressOf[k]) { pressOf[k].focus(); }
      }
      // 'About this stage': today's desk for this stage, in the panel's place; it is the page's own desk, loaded as a press on the rail loads it, without scrolling
      function panToDesk() {
        pan.mode = 'desk'; panDesk.appendChild(desk); st.stage = pan.key; st.desk = ''; st.said = null; drawPanel(); panDesk.scrollTop = 0; panBack.focus();
        return load(true).then(function () { drawPanel(); });
      }
      function panToList(focus) {
        var was = pan.mode, clip = pan.clip;
        if (was === 'desk') { deskOut(); }
        pan.mode = 'list'; pan.clip = ''; drawPanel();
        if (focus) { var r = was === 'card' ? panList.querySelector('.st-panrow[data-key="' + cssKey(clip) + '"]') : null; (r || aboutB).focus(); }      // back to the row the card came from
      }
      function panToCard(key) {
        if (pan.mode === 'desk') { deskOut(); }
        pan.mode = 'card'; pan.clip = key; drawPanel(); panCard.scrollTop = 0; panBack.focus();
      }
      // the floor's way to one clip's card: the section its row stands at, its panel, the card (the gold 'See what needs you', Do 'clip'); a clip in no section's panel
      // (saved to post and nothing needing him) has no card: today's clip view opens
      function openCard(key) {
        var row = ((st.data && st.data.Rows) || []).filter(function (r) { return r.Kind === 'clip' && r.Key === key && r.Counted && OUT[r.Stage]; })[0];
        if (!row) { return loadClip(key); }
        openPanel(row.Stage); panToCard(key);
      }

      // THE TITLE'S MENU (s5): a small glass menu under the title: Newer, Older, Open its folder. Newer and Older are today's (pickRec, disabled exactly when the old
      // buttons were: the newest and the oldest recording); Open its folder does what today's does (the path, in today's words: the folder itself) and shows the path in the menu under it.
      var titleMenu = el('div', { id: 'st-titlemenu', cls: 'st-titlemenu st-glass', attrs: { role: 'group', 'aria-label': 'The recording' } }); titleMenu.hidden = true;
      // above Newer (AMBER 12-01 5:56 am, ruling 1): the recording's count and its short line, plain words, not rows (nothing to focus or press): the page's own words,
      // as the header under the floor said them ('Recording N of M' only when there is more than one; the short line with its whole sentence as the tooltip)
      var menuCount = el('p', { id: 'st-mcount', cls: 'st-mline' }), menuSub = el('p', { id: 'st-msub', cls: 'st-mline' }); titleMenu.appendChild(menuCount); titleMenu.appendChild(menuSub);
      function menuItem(t, tip, fn) { var b = el('button', { cls: 'st-mi', text: t }); b.type = 'button'; ui.tip(b, tip); b.addEventListener('click', fn); titleMenu.appendChild(b); return b; }
      var newerM = menuItem('Newer', 'A newer recording', function () { closeMenu(true); pickRec(-1); }); newerM.id = 'st-mnewer';
      var olderM = menuItem('Older', 'An older recording', function () { closeMenu(true); pickRec(1); }); olderM.id = 'st-molder';
      var folderM = menuItem('Open its folder', 'Shows where this recording\'s clips are kept. A page cannot open a folder window: the path is shown under it.', function () { st.folder = !st.folder; drawFolder(); }); folderM.id = 'st-mfolder';
      var folderPath = el('p', { id: 'st-mpath', cls: 'st-mpath' }); folderPath.hidden = true; titleMenu.appendChild(folderPath);
      floor.appendChild(titleMenu);
      function openMenu() { dropClip(); closePanel(false); titleMenu.hidden = false; floorTitle.setAttribute('aria-expanded', 'true'); var f = titleMenu.querySelector('button:not([disabled])'); if (f) { f.focus(); } }
      function closeMenu(focusBack) { if (titleMenu.hidden) { return; } titleMenu.hidden = true; floorTitle.setAttribute('aria-expanded', 'false'); if (focusBack) { floorTitle.focus(); } }
      floorTitle.addEventListener('click', function () { if (titleMenu.hidden) { openMenu(); } else { closeMenu(true); } });
      // a press on the bare floor (outside any section, the panel, the title and its menu, the gold button's chip) closes what is open
      floor.addEventListener('click', function (e) {
        var t = e.target;
        if (!t.isConnected) { return; }      // a press whose own control was redrawn under it (a row opening its card) is inside the panel, never on the bare floor
        if (panel.contains(t) || titleMenu.contains(t) || floorTitle.contains(t) || goldChip.contains(t) || (t.classList && t.classList.contains('st-press'))) { return; }
        floorPressed(); closeMenu(false); closePanel(false);
      });

      // ---------- loading ----------
      function q(o) { return Object.keys(o).filter(function (k) { return o[k] !== '' && o[k] !== null && o[k] !== undefined; }).map(function (k) { return k + '=' + encodeURIComponent(String(o[k])); }).join('&'); }
      function load(keepScroll) {
        var seq = ++st.seq, top = root.scrollTop;
        return api.fetchJson('/api/stages?' + q({ rec: st.rec, stage: st.stage, desk: st.desk })).then(function (d) {
          if (seq !== st.seq) { return d; }
          st.data = d; drawRec(d); if (keepScroll) { root.scrollTop = top; }
          if (st.view === 'clip' && st.clip) { return loadClip(st.clip.Clip, true); }
          return d;
        }, function (e) { empty.textContent = 'The page could not read the stages: ' + String(e.message || e); empty.hidden = false; floor.hidden = true; markFloor(); });
      }
      // TODAY'S CLIP VIEW, as its own screen of this page (slice 3): the floor is not drawn behind it (the view has its own ground, as today) and the header shows its words
      // as on every other page; its way back (its crumb button, All clips, Escape) returns to the floor with the panel of the section the clip stands at open on its row.
      // Each read of a clip has its turn (st.cseq). Whatever he chooses after it (the way back, a desk, a section, the title's menu, another recording) takes the turn
      // (dropClip), and an answer that lands after that is dropped: it never opens the clip view over what he chose (12-01: a reload still on its way when back was
      // pressed opened the view again).
      function dropClip() { st.cseq++; }
      function loadClip(base, keepScroll) {
        if (!keepScroll) { st.back = pan.key || stationOf(base); closePanel(false); closeMenu(false); }
        var top = root.scrollTop, cs = ++st.cseq;
        return api.fetchJson('/api/stages/clip?' + q({ rec: st.rec, clip: base })).then(function (c) { if (cs !== st.cseq) { return c; } st.clip = c; st.view = 'clip'; drawClip(c); floor.hidden = true; markFloor(); if (keepScroll) { root.scrollTop = top; } else { root.scrollTop = 0; } return c; },
          function (e) { if (cs !== st.cseq) { return; } api.toast('Not opened: ' + String(e.message || e), { kind: 'bad' }); });
      }
      function stationOf(key) { var r = ((st.data && st.data.Rows) || []).filter(function (x) { return x.Kind === 'clip' && x.Key === key && x.Counted && OUT[x.Stage]; })[0]; return r ? r.Stage : ''; }
      function pickRec(step) { var d = st.data; if (!d || !d.Recs) { return; } var i = d.Index + step; if (i < 0 || i >= d.Recs.length) { return; } dropClip(); st.rec = d.Recs[i]; st.stage = ''; st.desk = ''; st.open = {}; st.said = null; load(false); }
      function showRec() { dropClip(); st.view = 'rec'; st.clip = null; clipView.hidden = true; floor.hidden = !(st.data && !st.data.Empty); root.scrollTop = 0; markFloor(); }
      // back from the clip view to the floor, with the panel of the clip's section open and the clip's row in focus
      function backToFloor() {
        var k = st.back, key = st.clip ? st.clip.Clip : ''; st.back = '';
        showRec(); root.scrollTop = 0;
        return load(true).then(function () { if (k && OUT[k] && st.view === 'rec') { openPanel(k); var r = panList.querySelector('.st-panrow[data-key="' + cssKey(key) + '"]'); if (r) { r.focus(); } } });
      }
      function openDesk(stage, clip) {
        // while today's desk is in the panel, a desk's own act (a Desk on an action) changes the desk there, without scrolling; from anywhere else (the rail, a Needs-you
        // button) the floor comes back to the top with that stage's panel open on its desk (slice 3: the desk has no other place)
        var there = !panel.hidden && pan.mode === 'desk';
        st.stage = stage; if (clip !== undefined) { st.desk = clip || ''; } st.said = null;
        if (there) { if (OUT[stage]) { pan.key = stage; } }
        else { if (st.view === 'clip') { showRec(); } root.scrollTop = 0; if (OUT[stage]) { openPanel(stage); pan.mode = 'desk'; panDesk.appendChild(desk); drawPanel(); panDesk.scrollTop = 0; panBack.focus(); } }
        return load(true).then(function () { drawPanel(); drawReds(stations); });
      }

      // ---------- the recording ----------
      function drawFolder() { var d = st.data; folderPath.textContent = d && d.Rec ? d.Rec.Folder : ''; folderPath.hidden = !st.folder; folderM.setAttribute('aria-expanded', st.folder ? 'true' : 'false'); }
      function drawRec(d) {
        if (d.Empty) { empty.textContent = d.EmptyLine; ui.tip(empty, d.EmptyTip); empty.hidden = false; clipView.hidden = true; floor.hidden = true; closePanel(false); closeMenu(false); markFloor(); return; }
        empty.hidden = true; if (st.view === 'rec') { clipView.hidden = true; }
        st.rec = d.Rec.Name; st.stage = d.Stage;
        floor.hidden = st.view === 'clip'; titleWords.textContent = d.Rec.Title; drawScene(d.Stations);      // the clip view is a screen of its own: no floor behind it
        menuCount.textContent = 'Recording ' + (d.Index + 1) + ' of ' + d.Count; menuCount.hidden = !(d.Count > 1); say(menuSub, d.Rec.Sub, d.Rec.SubTip);
        newerM.disabled = d.Index <= 0; olderM.disabled = d.Index >= d.Count - 1;      // the title's menu: disabled exactly when the old Newer and Older were
        drawFolder();
        var busy = jobRunning('main');
        mainB.setText(busy ? 'Handing on...' : d.Main.Text); mainB.disabled = busy; ui.tip(mainB, d.Main.Tip);
        drawDesk(d.Desk); drawPanel(); markFloor();
      }
      function stateCls(s) { return 'is-' + String(s || 'not').replace(/\s+/g, '-'); }
      function caret(open) { var c = el('span', { cls: 'st-caret' + (open ? ' open' : ''), attrs: { 'aria-hidden': 'true' } }); c.appendChild(api.icon('chevron', 2)); return c; }
      function toggleKey(k) { st.open[k] = !st.open[k]; }
      function cssKey(k) { return String(k).replace(/["\\]/g, '\\$&'); }
      function doButton(bt) {
        if (bt.Do === 'clip') { loadClip(bt.Clip); }
        else if (bt.Do === 'desk') { closePanel(false); openDesk(bt.Stage, bt.Clip || ''); }
        else if (bt.Do === 'made') { api.navigate('library', { clip: bt.Rel || '', view: 'finished' }); }
        else if (bt.Do === 'review') { api.navigate('review', { rec: st.rec }); }
        else if (bt.Do === 'home') { api.navigate('home', {}); }
      }
      function doMain() {
        var d = st.data; if (!d || d.Empty) { return; } var m = d.Main;
        if (m.Do === 'rest') { startJob('main', '/api/stages/rest', { rec: d.Rec.Name }, status); }
        else if (m.Do === 'handon') { startJob('main', '/api/stages/hand-on', { rec: d.Rec.Name }, status); }
        else if (m.Do === 'clip') { openCard(m.Clip); }      // slice 3: that clip's card in its section's panel
        else { doButton(m); }
      }

      // ---------- jobs ----------
      function jobRunning(slot) { var j = st.jobs[slot]; return !!(j && j.running); }
      function startJob(slot, url, body, line_) {
        if (jobRunning(slot)) { return; }
        st.jobs[slot] = { running: true }; if (slot === 'main') { st.jobEnd = null; } line_.set('Started. This takes a few minutes; you can leave this page.');      // started again: the last line goes
        if (slot === 'main') { mainB.setText('Handing on...'); mainB.disabled = true; status.root.hidden = false; }
        // how it ended: on the gold row the line stays (item 2); elsewhere (the desk's line) as before
        function ended(t, kind) { if (slot === 'main') { jobEnded(t, kind); } else { line_.set(t, kind); } }
        api.startJob(url, body, function (j) {
          if (j.State === 'running') { line_.set('Working: ' + Math.round(j.Seconds || 0) + ' s' + (j.Progress ? ', ' + j.Progress : '') + '.'); return; }
          st.jobs[slot] = { running: false };
          var said = j.Result && (j.Result.Said || j.Result.summary) ? String(j.Result.Said || j.Result.summary) : '';
          if (j.State === 'done') { ended(said || 'Done.', 'good'); } else if (j.State === 'cancelled') { ended('Stopped.', ''); }
          else { ended(said || 'It stopped with an error. Nothing that was there has been lost.', 'bad'); }
          load(true);
        }, 2000).then(function (w) { st.jobs[slot].watch = w; }, function (e) { st.jobs[slot] = { running: false }; ended(String(e.message || e), 'bad'); if (slot === 'main') { load(true); } });      // could not start
      }

      // ---------- the desk ----------
      function post(url, body, after) {
        return api.postJson(url, body).then(function (r) { var dd = r.data || {}; st.said = { text: dd.Said || r.changed || 'Saved.', ok: dd.Ok !== false }; if (after) { after(r); } return load(true); },
          function (e) { st.said = { text: String(e.message || e), ok: false }; drawSaid(); });
      }
      var deskSaid = ui.statusLine(); deskSaid.root.id = 'st-desksaid';
      function drawSaid() { if (st.said) { deskSaid.set(st.said.text, st.said.ok ? '' : 'bad'); } else { deskSaid.set(''); } }
      function runAct(a, extra) {
        if (a.Desk) { openDesk(a.Desk.Stage, a.Desk.Clip); return; }
        if (a.Open) { loadClip(a.Open); return; }
        var body = {}; Object.keys(a.Body || {}).forEach(function (k) { body[k] = a.Body[k]; }); Object.keys(extra || {}).forEach(function (k) { body[k] = extra[k]; });
        if (a.Job) { startJob('desk', a.Job, body, deskSaid); return; }
        if (a.Post) { post(a.Post, body); }
      }
      function actButton(a, extra) { var b = ui.button(a.Text, { size: 'small', tip: a.Tip, onClick: function () { runAct(a, typeof extra === 'function' ? extra() : extra); } }); if (a.Job && jobRunning('desk')) { b.disabled = true; } return b; }
      function rowsBox(list, cls) {
        var box = el('div', 'st-pairs' + (cls ? ' ' + cls : ''));
        (list || []).forEach(function (r) { var g = el('div', 'st-pair' + (r.Dim ? ' dim' : '')); g.appendChild(el('span', 'k', plain(r.Label))); g.appendChild(whole(el('span', 'v'), r.Text)); if (r.Who) { g.appendChild(pchip(r.Who)); } box.appendChild(g); });
        return box;
      }
      function drawBlock(b) {
        var key = 'block|' + b.Key, open = !!st.open[key], wrap = el('div', 'st-item' + (open ? ' open' : ''));
        var h = el('button', { cls: 'st-itembtn st-blkbtn', attrs: { 'aria-expanded': open ? 'true' : 'false' } }); h.type = 'button';      // st-blkbtn: the reason under the name (F, page.css)
        h.appendChild(el('span', 'dot ' + stateCls(b.State))); h.appendChild(el('span', 'name', plain(b.Title))); h.appendChild(whole(el('span', 'v'), b.Line)); h.appendChild(caret(open));
        h.addEventListener('click', function () { toggleKey(key); drawDesk(st.data.Desk); });
        wrap.appendChild(h);
        if (open) {
          var body = el('div', 'st-itembody');
          if (!b.Lines.length) { body.appendChild(line('', b.Line)); }
          b.Lines.forEach(function (x) { var g = el('div', 'st-hline'); var c = el('div', 'chips'); x.Chips.forEach(function (t) { c.appendChild(pchip(t)); }); g.appendChild(c); g.appendChild(whole(el('p', 'what'), x.What)); if (x.Why) { g.appendChild(line('', x.Why)); } body.appendChild(g); });
          wrap.appendChild(body);
        }
        return wrap;
      }
      function drawCheck(b) {
        var key = 'check|' + b.Key, open = !!st.open[key], wrap = el('div', 'st-item' + (open ? ' open' : ''));
        var h = el('button', { cls: 'st-itembtn st-ckbtn', attrs: { 'aria-expanded': open ? 'true' : 'false' } }); h.type = 'button';      // st-ckbtn: the chip on the name's line (item 4, page.css)
        h.appendChild(el('span', 'name', plain(b.Title))); var c = el('span', 'chips'); b.Chips.forEach(function (t) { c.appendChild(pchip(t)); }); h.appendChild(c); h.appendChild(caret(open));
        h.addEventListener('click', function () { toggleKey(key); drawDesk(st.data.Desk); });
        wrap.appendChild(h);
        if (open) {
          var body = el('div', 'st-itembody');
          b.Versions.forEach(function (v) {
            body.appendChild(el('p', 'st-vhead', plain(v.Head))); if (v.Said) { body.appendChild(line('', v.Said)); }
            v.Bad.forEach(function (f) { var g = el('div', 'st-bad'); g.appendChild(el('p', 'name', (f.Failed ? 'Failed: ' : 'Not checked: ') + plain(f.Name))); g.appendChild(whole(el('p', 'said'), f.Said)); if (f.Value) { g.appendChild(line('', 'Measured: ' + f.Value)); } body.appendChild(g); });
            v.All.forEach(function (k) { var g = el('div', 'st-ck'); ui.tip(g, plain(k.Tip)); g.appendChild(el('span', 'mark ' + (k.Result === 'pass' ? 'pass' : k.Result === 'fail' ? 'fail' : 'not'))); g.appendChild(el('span', 'name', plain(k.Name))); g.appendChild(el('span', 'val', plain(k.Value))); body.appendChild(g); });
          });
          if (b.Action) { body.appendChild(el('div', 'st-acts', [actButton(b.Action)])); }
          wrap.appendChild(body);
        }
        return wrap;
      }
      function drawCard(b) {
        var card = el('div', 'st-card' + (b.Dim ? ' dim' : '') + (b.Open ? ' open' : ''));
        var top = el('div', 'top');
        if (b.Num) { top.appendChild(el('span', 'num', String(b.Num))); }
        var edit = null;
        if (b.Edit) {
          edit = ui.textField({ value: b.Edit.Value, maxLength: b.Edit.Max, placeholder: b.Edit.Placeholder || '', ariaLabel: b.Edit.Label });
          ui.tip(edit.input, b.Edit.Tip); edit.root.classList.add('st-headline');
          edit.input.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); saveEdit(); } });
          top.appendChild(edit.root);
        } else if (b.Title) { top.appendChild(el('span', 'ctitle', plain(b.Title))); }
        if (b.Right) { top.appendChild(el('span', 'right', b.Right)); }
        var chips = el('span', 'chips'); (b.Chips || []).forEach(function (t) { if (t) { chips.appendChild(pchip(t)); } }); if (b.Chip) { chips.appendChild(pchip(b.Chip)); } top.appendChild(chips);
        card.appendChild(top);
        function saveEdit() { post(b.Edit.Post, Object.assign({}, b.Edit.Body, { text: edit.get() })); }
        if (b.Sub) { card.appendChild(line('', b.Sub)); }
        if (b.Strike) { var s = el('p', 'st-line'); s.appendChild(document.createTextNode(b.Strike.Lead)); s.appendChild(el('s', null, b.Strike.Text)); card.appendChild(s); }
        (b.Lines || []).forEach(function (t) { card.appendChild(line('', t)); });
        if (b.Rows && b.Rows.length) { card.appendChild(rowsBox(b.Rows)); }
        if (b.Actions && b.Actions.length) {
          var acts = el('div', 'st-acts');
          b.Actions.forEach(function (a) { if (a.Save) { acts.appendChild(ui.button(a.Text, { size: 'small', tip: a.Tip, onClick: saveEdit })); } else { acts.appendChild(actButton(a)); } });
          card.appendChild(acts);
        }
        return card;
      }
      function drawBody(list, box) {
        list.forEach(function (b) {
          if (b.T === 'label') { box.appendChild(label(b.Text)); }
          else if (b.T === 'line') { box.appendChild(line('', b.Text, b.Tip)); }
          else if (b.T === 'rule') { box.appendChild(ui.rule()); }
          else if (b.T === 'card') { box.appendChild(drawCard(b)); }
          else if (b.T === 'block') { box.appendChild(drawBlock(b)); }
          else if (b.T === 'check') { box.appendChild(drawCheck(b)); }
          else if (b.T === 'pairs') {
            box.appendChild(rowsBox(b.Rows));
            (b.Bars || []).forEach(function (r) { var g = el('div', 'st-bar'); g.appendChild(el('span', 'k', r.Label)); var tr = el('span', 'track'); var f = el('span', 'fill'); f.style.width = Math.round(r.Share * 100) + '%'; tr.appendChild(f); g.appendChild(tr); g.appendChild(el('span', 'v', r.Text)); box.appendChild(g); });
          }
          else if (b.T === 'cutrow') {
            var g = el('div', 'st-cut ' + b.Kind); g.appendChild(el('span', 'span', b.Span)); g.appendChild(whole(el('span', 'v'), b.Text)); if (b.Right) { g.appendChild(el('span', 'right', b.Right)); } if (b.Who) { g.appendChild(pchip(b.Who)); }
            if (b.Action) { g.appendChild(actButton(b.Action)); } box.appendChild(g);
          }
          else if (b.T === 'buttons') { var a = el('div', 'st-acts'); b.Actions.forEach(function (x) { a.appendChild(actButton(x)); }); box.appendChild(a); }
          else if (b.T === 'takeout') {
            var row = el('div', 'st-takeout');
            var f1 = ui.textField({ label: 'From', maxLength: 9, ariaLabel: 'Take out from' }), f2 = ui.textField({ label: 'to', maxLength: 9, ariaLabel: 'Take out to' });
            ui.tip(f1.input, b.Tip); ui.tip(f2.input, b.Tip); f1.input.id = 'st-from'; f2.input.id = 'st-to';
            row.appendChild(f1.root); row.appendChild(f2.root); row.appendChild(actButton(b.Action, function () { return { from: f1.get(), to: f2.get() }; })); box.appendChild(row);
          }
          else if (b.T === 'seg') {
            var sg = ui.segmented(b.Items.map(function (it) { return { value: it.Value, text: it.Text }; }), { value: b.Value, label: b.Label, onChange: function (v) { post(b.Post, Object.assign({}, b.Body, { top: v })); } });
            ui.tip(sg.root, b.Tip); box.appendChild(sg.root);
          }
        });
      }
      function drawDesk(k) {
        ui.clear(desk); if (!k) { return; }
        var hd = el('div', 'st-deskhead');
        var hl = el('div', 'l'); hl.appendChild(el('h2', { id: 'st-desktitle', cls: 'st-desktitle', text: k.Title })); hl.appendChild(whole(el('p', 'st-sub'), k.Scope));
        // the rail's own chip for this stage ('Yours next run', 'Waits for you': Stages-Model.ps1 Get-StRail Extra) is said here, in its desk (AMBER 12-01 5:56 am, ruling 3)
        var rx = railOf(k.Stage); if (rx && rx.Extra) { var xc = pchip(rx.Extra); xc.id = 'st-deskextra'; hl.appendChild(el('div', 'st-deskextra', [xc])); }
        hd.appendChild(hl);
        var hr = el('div', 'r');
        if (k.Who.May.length) {
          hr.appendChild(el('span', 'st-whol', 'Who works on it'));
          var words = { ai: 'The AI', rules: 'Automatic', you: 'You' }, tips = { ai: 'The AI does this job, where the app has a call for it. Where it has none yet, the desk says so.', rules: 'The plain rules do this job. Nothing is sent anywhere.', you: 'This job is yours: a run stops here and waits for you at this desk.' };
          var seg = ui.segmented(k.Who.May.map(function (m) { return { value: m, text: words[m] || m, tip: tips[m] }; }), { value: k.Who.Value, label: 'Who works on it', onChange: function (v) { post('/api/stages/seat-who', { seat: k.Seat, who: v }); } });
          seg.root.id = 'st-who'; hr.appendChild(seg.root);
        } else { hr.appendChild(pchip(k.Who.Lock)); }
        hd.appendChild(hr); desk.appendChild(hd);
        desk.appendChild(say(el('p', 'st-says' + (k.SaysDim ? ' dim' : '')), k.Says));
        var wrote = el('div', 'st-wrote'); wrote.appendChild(el('h3', 'st-label', 'What it wrote')); wrote.appendChild(el('span', 'note', k.Wrote)); desk.appendChild(wrote);
        desk.appendChild(line('', k.Did));
        // the rail's two fact lines for this stage (its Head and Sub, e.g. '5 clips kept', '7 held back') are the desk's Did line; a fact the Did line does not say
        // (Post's ', N ready to post', which Get-StRail adds) is said under it, in the rail's own words (AMBER 12-01 5:56 am, ruling 7: reached nowhere -> the desk)
        var rf = railOf(k.Stage), did = plain(k.Did).toLowerCase();
        if (rf) { [rf.Head, rf.Sub].forEach(function (t) { t = plain(t).trim(); if (t && did.indexOf(t.toLowerCase()) < 0) { desk.appendChild(line('st-deskfact', t)); } }); }
        drawSaid(); desk.appendChild(deskSaid.root);
        if (k.Pick.length) {
          var pk = ui.segmented(k.Pick.map(function (p) { return { value: p.Clip, text: p.Full || p.Text }; }), { value: k.Clip, label: 'Which clip', onChange: function (v) { st.desk = v; st.said = null; load(true); } });
          pk.root.classList.add('st-pick'); desk.appendChild(pk.root);
        }
        var body = el('div', { id: 'st-deskbody', cls: 'st-deskbody' }); drawBody(k.Body, body); desk.appendChild(body);
        var how = ui.fold(st.how ? 'Hide how it works' : 'Show how it works', function (b) { drawHow(k, b); }, { open: st.how, tip: 'Opens the plan this job works from, its own rules, what it was given, its note to the next job, and what this run sent.' });
        how.root.id = 'st-how'; how.root.querySelector('button').addEventListener('click', function () { st.how = !st.how; var t = how.root.querySelector('button'); t.lastChild.textContent = st.how ? 'Hide how it works' : 'Show how it works'; });
        desk.appendChild(how.root);
      }
      function drawHow(k, box) {
        var h = k.How, cols = el('div', 'st-howcols');
        var c1 = el('div', 'col');
        var ph = el('div', 'st-wrote'); ph.appendChild(el('h3', 'st-label', 'The plan')); ph.appendChild(pchip(h.BriefIs)); c1.appendChild(ph);
        c1.appendChild(help('', h.BriefUse));
        var brief = ui.textField({ multiline: true, rows: 10, value: h.Brief, ariaLabel: 'The plan this job works from' }); brief.input.readOnly = true; brief.root.classList.add('st-brief'); c1.appendChild(brief.root);
        c1.appendChild(el('div', 'st-acts', [ui.button('Change the plan', { size: 'small', tip: 'Opens Who does what in Settings, where the plan is changed and the app\'s own can be put back.', onClick: function () { api.navigate('seats', { seat: k.Seat }); } })]));
        c1.appendChild(el('h3', 'st-label', 'This job\'s own rules'));
        c1.appendChild(line('', 'Yours. For this job and no other.'));
        if (!h.Rules.length) { c1.appendChild(ui.emptyLine(h.RulesNone)); }
        h.Rules.forEach(function (r) {
          var g = el('div', 'st-rule'); g.appendChild(whole(el('span', 'v'), r));
          var del = ui.confirmButton('Delete', { size: 'small', ask: 'Press again to delete this rule.', tip: 'Delete this rule', onConfirm: function () { post('/api/stages/rule-remove', { seat: k.Seat, rule: r }); } });
          del.button.setAttribute('aria-label', 'Delete the rule: ' + r); g.appendChild(del); c1.appendChild(g);
        });
        if (h.CanRule) {
          var nr = ui.textField({ maxLength: 300, ariaLabel: 'A new rule for this job', placeholder: 'A new rule, in plain words' }); ui.tip(nr.input, 'One rule, in plain words. It is kept for this job alone.'); nr.input.id = 'st-rulenew';
          c1.appendChild(nr.root);
          c1.appendChild(el('div', 'st-acts', [ui.button('Add it as a rule for this job', { size: 'small', onClick: function () { var t = nr.get().trim(); if (!t) { return; } post('/api/stages/rule-add', { seat: k.Seat, text: t }); } })]));
        }
        c1.appendChild(el('h3', 'st-label', 'Holds whatever the plan says'));
        h.Holds.forEach(function (t) { c1.appendChild(line('', t)); });
        var c2 = el('div', 'col');
        var gh = el('div', 'st-wrote'); gh.appendChild(el('h3', 'st-label', 'What it was given')); gh.appendChild(pchip(h.Sent)); c2.appendChild(gh);
        c2.appendChild(rowsBox(h.Given)); c2.appendChild(line('', h.Knows));
        c2.appendChild(el('h3', 'st-label', 'Notes passed along'));
        if (!h.Passed.length) { c2.appendChild(ui.emptyLine(h.PassedNone, h.PassedNoneTip)); }
        h.Passed.forEach(function (n) { var g = el('div', 'st-passed'); g.appendChild(el('p', 'h', n.Head)); g.appendChild(line('', n.Text)); c2.appendChild(g); });
        c2.appendChild(el('h3', 'st-label', 'This run'));
        c2.appendChild(rowsBox(h.Run.Rows)); h.Run.Lines.forEach(function (t) { c2.appendChild(line('', t)); });
        var c3 = el('div', 'col'), nt = h.Note;
        c3.appendChild(el('h3', 'st-label', nt.Title)); c3.appendChild(line('', nt.For));
        if (!nt.Rows.length) { c3.appendChild(ui.emptyLine(nt.None)); } else { c3.appendChild(rowsBox(nt.Rows)); }
        if (nt.Keep.Show) {
          c3.appendChild(el('h3', 'st-label', nt.Keep.Head));
          var kb = ui.textField({ multiline: true, rows: 3, maxLength: 300, value: nt.Keep.Value, ariaLabel: 'What the next job must keep' }); ui.tip(kb.input, 'The one thing the next job must not undo. Written down as yours.'); kb.input.id = 'st-keep'; c3.appendChild(kb.root);
          var kr = ui.toggle({ text: nt.Keep.Rule, on: false }); kr.root.id = 'st-keeprule'; c3.appendChild(kr.root);
          c3.appendChild(el('div', 'st-acts', [ui.button('Save your note', { size: 'small', onClick: function () { post('/api/stages/keep-note', { rec: st.rec, clip: nt.Keep.Clip, seat: k.Seat, text: kb.get(), rule: kr.get() }); } })]));
        }
        c3.appendChild(el('h3', 'st-label', 'This job')); c3.appendChild(line('', h.Does));
        c3.appendChild(el('h3', 'st-label', 'It refuses to pass on')); c3.appendChild(line('', h.Refuses));
        c3.appendChild(el('h3', 'st-label', 'Not here yet')); c3.appendChild(line('', h.NotYet));
        cols.appendChild(c1); cols.appendChild(c2); cols.appendChild(c3); box.appendChild(cols);
      }

      // ---------- one clip: how it was made ----------
      var clipStatus = ui.statusLine(); clipStatus.root.id = 'st-sendstatus';
      var send = { seat: 'editor', note: null, rule: null, forClip: '' };
      function drawClip(c) {
        clipView.hidden = false; ui.clear(clipView); markFloor();
        var hd = el('div', 'st-head'), l = el('div', 'st-head-l');
        var back = ui.button('Stages: ' + c.RecTitle, { size: 'small', tip: 'Back to the recording\'s stages', onClick: function () { backToFloor(); } }); back.id = 'st-back'; back.classList.add('st-crumbbtn');
        l.appendChild(back); l.appendChild(el('h1', { cls: 'st-title', id: 'st-cliptitle', text: c.Name })); var csub = whole(el('p', 'st-sub'), c.Sub); l.appendChild(csub); hd.appendChild(l);
        var r = el('div', 'st-head-r');
        r.appendChild(ui.button('All clips', { tip: 'Back to the recording\'s clips', onClick: function () { backToFloor(); } }));
        var fb = ui.button('Open its folder', { tip: 'Shows where this clip is kept. A page cannot open a folder window: the path is shown under the title.', onClick: function () { fl.hidden = !fl.hidden; } }); r.appendChild(fb);
        var nx = ui.mainButton(c.Next.Text, { onClick: function () { doButton(c.Next); } }); nx.id = 'st-clipmain'; nx.classList.add('st-main'); r.appendChild(nx);
        hd.appendChild(r); clipView.appendChild(hd);
        var fl = el('p', 'st-line st-mono', c.Folder); fl.hidden = true; clipView.appendChild(fl);
        var mr = el('div', 'st-mini');
        c.Mini.forEach(function (m) { var s = el('span', 'step ' + stateCls(m.State) + (m.Now ? ' now' : '')); ui.tip(s, plain(m.Line)); s.appendChild(el('span', 'num', String(m.Number))); s.appendChild(el('span', 'seat', m.Seat)); mr.appendChild(s); });
        var wh = whole(el('span', 'where'), c.Where); mr.appendChild(wh); clipView.appendChild(mr);
        var cols = el('div', 'st-clipcols');
        var c1 = el('div', 'col c1');
        var th = el('div', 'st-bigthumb'); if (c.Still) { var im = el('img', { attrs: { alt: '' } }); im.src = '/media/still?path=' + encodeURIComponent(c.Still) + '&at=1'; th.appendChild(im); } c1.appendChild(th);
        var vc = el('div', 'chips'); c.Versions.forEach(function (v) { vc.appendChild(pchip(v)); }); c1.appendChild(vc); c1.appendChild(line('', c.VersionNote));
        c1.appendChild(el('h3', 'st-label', 'Rounds'));
        var bars = el('div', 'st-rounds'); for (var i = 1; i <= Math.max(1, c.Rounds.Limit); i++) { bars.appendChild(el('span', i <= c.Rounds.ByApp ? 'on' : '')); } c1.appendChild(bars); c1.appendChild(line('', c.Rounds.Text));
        c1.appendChild(el('h3', 'st-label', 'Who decided what'));
        c.Legend.forEach(function (g) { var x = el('div', 'st-pair' + (g.N ? '' : ' dim')); x.appendChild(pchip(g.Who)); x.appendChild(el('span', 'v', plain(g.Text))); c1.appendChild(x); });
        var c2 = el('div', 'col c2');
        var tlh = el('div', 'st-wrote'); tlh.appendChild(el('h3', 'st-label', 'How this clip was made')); tlh.appendChild(el('span', 'note', 'oldest first')); c2.appendChild(tlh);
        if (!c.Timeline.length) { c2.appendChild(ui.emptyLine(c.TimelineNone)); }
        c.Timeline.forEach(function (h) {
          var g = el('div', 'st-hist');
          var t = el('div', 'top'); t.appendChild(el('span', 'ttl', plain(h.Title))); var ch = el('span', 'chips'); h.Chips.forEach(function (x) { ch.appendChild(pchip(x)); }); t.appendChild(ch);
          var tm = el('span', 'time', h.Time); if (h.TimeTip) { ui.tip(tm, plain(h.TimeTip)); } t.appendChild(tm); g.appendChild(t);
          g.appendChild(whole(el('p', 'what'), h.What));
          if (h.Back) { var bk = el('div', 'st-back'); var bh = el('p', 'h'); bh.appendChild(document.createTextNode(h.Back.Head + ', ' + h.Back.Round)); bk.appendChild(bh); bk.appendChild(rowsBox(h.Back.Rows)); g.appendChild(bk); }
          else if (h.Why) { g.appendChild(line('', h.Why)); }
          c2.appendChild(g);
        });
        if (c.TimelineNote) { c2.appendChild(line('', c.TimelineNote)); }
        var c3 = el('div', 'col c3');
        c3.appendChild(el('h3', 'st-label', 'Where it is now'));
        c.Now.forEach(function (n) { var x = el('div', 'st-pair ' + stateCls(n.State)); x.appendChild(el('span', 'k', n.Seat)); var v = el('span', 'v'); v.appendChild(el('span', 'word', plain(n.Word) + ': ')); v.appendChild(document.createTextNode(plain(n.Line))); x.appendChild(v); c3.appendChild(x); });
        c3.appendChild(ui.rule());
        drawSend(c, c3);
        cols.appendChild(c1); cols.appendChild(c2); cols.appendChild(c3); clipView.appendChild(cols);
      }
      function drawSend(c, box) {
        var sd = c.Send;
        if (send.forClip !== c.Clip) { send.forClip = c.Clip; send.seat = sd.Want; send.note = ''; send.rule = false; }
        box.appendChild(el('h3', 'st-label', 'Send it back yourself'));
        box.appendChild(line('', sd.Hint));
        box.appendChild(el('h3', 'st-label', 'Who does its part again'));
        var seg = ui.segmented(sd.Seats.map(function (s) { return { value: s.Id, text: s.Name, tip: s.Hint }; }), { value: send.seat, label: 'Who does its part again', vertical: true, onChange: function (v) { send.seat = v; paint(); } });
        seg.root.id = 'st-sendseat'; box.appendChild(seg.root);
        var helpP = el('p', 'st-line'); box.appendChild(helpP);
        var nh = el('h3', 'st-label'); box.appendChild(nh);
        var note = ui.textField({ multiline: true, rows: 3, maxLength: 600, value: send.note, ariaLabel: 'Your note' }); ui.tip(note.input, 'Say what you want, in your own words. It is kept with the clip whatever happens.'); note.input.id = 'st-sendnote';
        note.input.addEventListener('input', function () { send.note = note.get(); }); box.appendChild(note.root);
        var rule = ui.toggle({ text: 'Make this a rule', on: !!send.rule, onChange: function (on) { send.rule = on; } }); rule.root.id = 'st-sendrule'; box.appendChild(rule.root);
        var ruleNote = el('p', 'st-line'); box.appendChild(ruleNote);
        var busy = jobRunning('send');
        var sb = ui.button('Send it back', { tip: 'Sets the version there is now aside (it is never deleted), then that job is done again and the jobs after it run again. The AI is not called.', onClick: function () {
          startJob('send', '/api/stages/send-back', { rec: c.Rec, clip: c.Clip, seat: send.seat, note: send.note || '', rule: !!send.rule }, clipStatus);
          sb.disabled = true;
        } }); sb.id = 'st-sendbtn'; sb.disabled = busy; box.appendChild(sb);
        if (sd.Pass) {
          var pa = ui.confirmButton('Pass it anyway', { plain: true, ask: 'Press again: your call, written in its history as yours.', tip: 'Your call, and yours alone: lets this clip go on to Post though the check stopped it. It is written in the clip\'s history as yours.',
            onConfirm: function () { api.postJson('/api/stages/pass-anyway', { rec: c.Rec, clip: c.Clip }).then(function (r) { var dd = r.data || {}; clipStatus.set(dd.Said || 'Passed anyway.', dd.Ok === false ? 'bad' : ''); load(true); }, function (e) { clipStatus.set(String(e.message || e), 'bad'); }); } });
          pa.id = 'st-pass'; box.appendChild(pa);
        }
        box.appendChild(clipStatus.root);
        if (!busy && !clipStatus.root.textContent && sd.Last) { clipStatus.set(sd.Last, sd.LastBad ? 'bad' : ''); }
        function paint() {
          var s = sd.Seats.filter(function (x) { return x.Id === send.seat; })[0] || sd.Seats[0];
          say(helpP, s.Help); nh.textContent = s.NoteHead; rule.root.querySelector('.text').textContent = s.Rule; rule.button.setAttribute('aria-label', s.Rule); say(ruleNote, s.RuleNote); sb.setText(s.Button);
        }
        paint();
      }

      // ---------- keys and the change watch ----------
      document.addEventListener('keydown', function (e) {
        if (!api.isCurrent() || e.altKey || e.ctrlKey || e.metaKey) { return; }
        if (e.key === 'Escape' && !titleMenu.hidden) { e.preventDefault(); closeMenu(true); return; }
        if (e.key === 'Escape' && !panel.hidden) { e.preventDefault(); closePanel(true); return; }
        if (e.key === 'Escape' && st.view === 'clip') { e.preventDefault(); backToFloor(); }
      });
      // Today's 3 s timer (Clip-Stages.ps1:1139-1147): when a clip is made, checked or saved, or a job's settings change, the page is read again.
      function watch() {
        clearTimeout(st.poll); if (!api.isCurrent()) { return; }
        st.poll = setTimeout(function () {
          api.fetchJson('/api/stages/sig?' + q({ rec: st.rec })).then(function (s) {
            var sig = s.Count + '|' + s.Sig; if (st.sig && sig !== st.sig && !document.activeElement.matches('input, textarea')) { load(true); } st.sig = sig; watch();
          }, function () { watch(); });
        }, 3000);
      }
      // The navigate table: stages { rec, clip }. rec is the recording's folder name; clip is the clip base, or the rel path of one of its finished files (the Library
      // sends that): the recording is the part of the path that names one of the recordings, and the clip is the one whose name the file's name begins with.
      var PATH = /[\\/]/;
      function recOfFile(rel, recs) { var hit = ''; String(rel).split(PATH).forEach(function (x) { if (!hit && x && (recs || []).indexOf(x) >= 0) { hit = x; } }); return hit; }
      function clipOfFile(rel, d) {
        var file = String(rel).split(PATH).pop().replace(/\.[A-Za-z0-9]+$/, '').toLowerCase(), best = '';
        (d && d.Rows || []).forEach(function (r) { var k = String(r.Key || ''); if (r.Kind === 'clip' && k && file.indexOf(k.toLowerCase()) === 0 && k.length > best.length) { best = k; } });
        return best;
      }
      this._enter = function (params) {
        params = params || {};
        var want = params.clip ? String(params.clip) : '', isPath = PATH.test(want);
        if (params.rec) { st.rec = String(params.rec); st.stage = ''; st.desk = ''; }
        if (params.rec || want) { st.view = 'rec'; st.clip = null; clipView.hidden = true; }
        placeFloor();      // the page is shown: the floor placed for its size now, before the first frame is drawn (the size watcher places it a frame after it is told)
        var p = load(false);
        if (isPath && !params.rec) {
          p = p.then(function (d) { var r = d && d.Recs ? recOfFile(want, d.Recs) : ''; if (r && d.Rec && r !== d.Rec.Name) { st.rec = r; st.stage = ''; st.desk = ''; return load(false); } return d; });
        }
        if (want) { p = p.then(function (d) { var base = isPath ? clipOfFile(want, st.data) : want; return base ? loadClip(base) : d; }); }
        st.sig = ''; watch(); return p;
      };
      this._leave = function () { clearTimeout(st.poll); };
      window.ClipStudioStages = { state: st, load: load, openDesk: openDesk, loadClip: loadClip, shortWords: shortWords, drawScene: drawScene, floor: { file: FLOOR, fit: FIT, outlines: OUT, edge: EDGE, ground: GROUND, place: function () { return place; }, emptyLevel: emptyLevel },
        panel: { open: function (k) { openPanel(k); }, close: function () { closePanel(false); }, card: function (key) { panToCard(key); }, state: function () { return { open: !panel.hidden, key: pan.key, mode: pan.mode, clip: pan.clip }; }, rows: stationRows },
        job: { say: function (t, kind) { jobEnded(t, kind); }, gone: function () { jobGone(false); } } };
    },
    enter: function (params) { return this._enter(params); },
    leave: function () { if (this._leave) { this._leave(); } },
    menuStop: function () { return null; }
  });
})();
