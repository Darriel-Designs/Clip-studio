// TEST ONLY: the dial (ClipUI.dial) on a page of its own, for Tests\Web-Dial-Tests.ps1 and for pictures. It is put over the demo page (?page=demo, -TestHooks) from
// outside, so no page file carries a dial yet and none is edited. Two dials: a long one (30 sounds, 5 rows, it scrolls) and a short one (5 speeds, shown whole).
(function () {
  var ui = window.ClipUI, old = document.getElementById('dz-host'); if (old) { old.remove(); }
  var host = document.createElement('div'); host.id = 'dz-host';
  host.style.cssText = 'position:fixed;left:56px;top:0;right:0;bottom:0;z-index:50;background:var(--top);padding:36px 48px;display:flex;gap:56px;align-items:flex-start;';
  function column(title, width) { var c = ui.el('div'); c.style.width = width + 'px'; c.appendChild(ui.sectionLabel(title)); host.appendChild(c); return c; }
  var says = ui.statusLine(); says.root.id = 'demo-dial-says'; window.dzChanges = 0;
  var sounds = ['Airhorn', 'Applause', 'Bass drop', 'Bell', 'Boom', 'Buzzer', 'Camera shutter', 'Cash register', 'Crickets', 'Crowd cheer', 'Ding', 'Door knock', 'Drum roll', 'Gasp',
    'Glass break', 'Gong', 'Heartbeat', 'Laugh track', 'Pop', 'Record scratch', 'Riser', 'Rimshot', 'Sad trombone', 'Siren', 'Slide whistle', 'Swipe', 'Thud', 'Tick tock', 'Whoosh', 'Wow'];
  var a = column('Your sounds (a long list: it scrolls under the band)', 320);
  var dl = ui.dial({ label: 'Sound', rows: 5, value: 'Boom', onChange: function (v) { says.set('Picked ' + v + '.'); window.dzChanges++; }, items: sounds.map(function (n) { return { value: n, text: n }; }) });
  dl.root.id = 'demo-dial'; a.appendChild(dl.root); a.appendChild(says.root);
  var b = column('Speed (a short list: shown whole)', 220);
  var dl5 = ui.dial({ label: 'Speed', value: 'Normal', onChange: function (v) { says.set('Picked ' + v + '.'); window.dzChanges++; }, items: ['Slowest', 'Slow', 'Normal', 'Fast', 'Fastest'].map(function (n) { return { value: n, text: n }; }) });
  dl5.root.id = 'demo-dial5'; b.appendChild(dl5.root);
  var c = column('Type pair (rows of 52, a name and a line under it, and a long name that wraps)', 300);
  var dl3 = ui.dial({ label: 'Type pair', rows: 3, rowH: 52, value: 'b', items: [{ value: 'a', text: 'Barlow Condensed', sub: 'with JetBrains Mono' }, { value: 'b', text: 'A pair with a long name that has to wrap onto a second line' }, { value: 'c', text: 'Bahnschrift', sub: 'with Consolas' }, { value: 'd', text: 'Arial Narrow', sub: 'with Menlo' }] });
  dl3.root.id = 'demo-dial3'; c.appendChild(dl3.root);
  document.body.appendChild(host); window.dzDials = { sounds: dl, speeds: dl5, pairs: dl3 };
  return 1;
})();
