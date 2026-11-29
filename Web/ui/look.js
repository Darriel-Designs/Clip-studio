// Which look Clip Studio wears: the look (W-0578), the accent (W-0565) and the font set (W-0592). Plain JavaScript, no framework. Load it in <head> after ui.css, before app.js:
//   <script src="/static/ui/look.js"></script>
// It puts three attributes on <html>, and ui/ui.css has a block of tokens for each name: data-skin (the look), data-accent (a colour swap), data-fonts (the font set).
// The truth is settings.json, through /api/shell/looks (Worn, Accent, FontSet); the last answer is also kept in this browser (localStorage) so the next start is painted in the
// right look before the answer comes, never a flash of Control room. If the browser keeps nothing, or the server cannot be reached, the page stays as it is: Control room.
//   ClipLook.set({ look, fonts, accent })    wear these at once (any of the three; a name that is not a plain lower-case word is ignored)
//   ClipLook.apply(looksAnswer)              wear what an /api/shell/looks answer says, and write its Foot line into the menu's footer
//   ClipLook.load()                          ask the server and wear its answer; resolves with the answer
//   ClipLook.current()                       { look, fonts, accent } as worn now
// Nothing here moves: colours and faces change at once, with no transition, so there is nothing for prefers-reduced-motion to ask about.
(function () {
  'use strict';
  var root = document.documentElement, KEY = 'clipstudio.look';
  var ATTR = { look: 'data-skin', fonts: 'data-fonts', accent: 'data-accent' };
  function plain(v) { return typeof v === 'string' && /^[a-z]{1,20}$/.test(v); }
  function current() { return { look: root.getAttribute(ATTR.look) || 'controlroom', fonts: root.getAttribute(ATTR.fonts) || 'a', accent: root.getAttribute(ATTR.accent) || 'own' }; }
  function set(c) {
    c = c || {};
    Object.keys(ATTR).forEach(function (k) { if (plain(c[k])) { root.setAttribute(ATTR[k], c[k]); } });
    return current();
  }
  function remember() { try { localStorage.setItem(KEY, JSON.stringify(current())); } catch (e) { /* no storage: the next start asks the server */ } }
  function footer(text) { var f = document.getElementById('menu-foot'); if (f && text) { f.textContent = String(text); } }
  function apply(d) {
    if (!d) { return current(); }
    set({ look: d.Worn || d.Saved, fonts: d.FontSet, accent: d.Accent }); remember(); footer(d.Foot);
    return current();
  }
  function load() {
    return fetch('/api/shell/looks', { credentials: 'same-origin', cache: 'no-store' }).then(function (r) { if (!r.ok) { throw new Error('the server answered ' + r.status); } return r.json(); }).then(function (d) { apply(d); return d; });
  }
  try { var kept = JSON.parse(localStorage.getItem(KEY) || 'null'); if (kept) { set(kept); } } catch (e) { /* nothing kept */ }
  window.ClipLook = { set: set, apply: apply, load: load, current: current };
  load().catch(function () { /* the page stays as it is */ });
})();
