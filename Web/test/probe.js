// TEST ONLY. Served only when Serve-ClipStudio.ps1 runs with -TestHooks and the page is asked for with ?probe=1. It measures the page in a headless browser
// (the video's metadata and seeking, the running timecode, Space, the timeline seek, the menu's fold and the mark's slide) and posts what it found to /api/probe-report.
(function () {
  'use strict';
  var out = { started: new Date().toISOString(), ua: navigator.userAgent, steps: [] };
  function note(k, v) { out[k] = v; }
  function step(s) { out.steps.push(s); }
  function wait(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  function once(target, ev, ms) {
    return new Promise(function (res) {
      var done = false; var t = setTimeout(function () { if (!done) { done = true; res(null); } }, ms);
      target.addEventListener(ev, function h(e) { if (done || (ev === 'transitionend' && e.target !== target)) { return; } done = true; clearTimeout(t); target.removeEventListener(ev, h); res(e); });      // a transition of a child bubbles up: only the target's own counts
    });
  }
  function key(code, k) { document.dispatchEvent(new KeyboardEvent('keydown', { key: k, code: code, bubbles: true, cancelable: true })); }
  function send() { out.finished = new Date().toISOString(); return fetch('/api/probe-report', { method: 'POST', credentials: 'same-origin', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(out) }); }
  function ready() { return document.documentElement.getAttribute('data-ready') === '1' ? Promise.resolve() : once(document, 'cs-ready', 20000); }

  async function run() {
    await ready(); step('ready');
    var P = window.ClipStudioPage, v = document.getElementById('media');
    // 1. the video: metadata, duration, a seek
    if (v.readyState < 1) { await once(v, 'loadedmetadata', 15000); }
    note('readyStateAfterMetadata', v.readyState); note('duration', v.duration); note('videoSize', v.videoWidth + 'x' + v.videoHeight);
    note('apiLength', P.state.clip ? P.state.clip.Length : null);
    var seekP = once(v, 'seeked', 10000); P.setPosition(5.0); var se = await seekP;
    note('seekedEvent', !!se); note('currentTimeAfterSeek', v.currentTime); note('timecodeAfterSeek', document.getElementById('pv-timecode').textContent);
    note('playheadLeftAfterSeek', document.getElementById('playhead').style.left);
    // 2. Space plays; the timecode runs; Space pauses
    var tcBefore = document.getElementById('pv-timecode').textContent; var ctBefore = v.currentTime;
    var playingP = once(v, 'playing', 8000); key('Space', ' '); var pe = await playingP;
    note('playingEventAfterSpace', !!pe); note('pausedAfterSpace', v.paused); note('buttonTextWhilePlaying', document.getElementById('pv-play-text').textContent);
    var t0 = performance.now(); await wait(1500); var t1 = performance.now();
    note('timecodeBeforePlay', tcBefore); note('timecodeAfter1500ms', document.getElementById('pv-timecode').textContent);
    note('currentTimeAdvance', v.currentTime - ctBefore); note('wallMs', Math.round(t1 - t0));
    key('Space', ' '); await wait(200); note('pausedAfterSecondSpace', v.paused); note('buttonTextAfterPause', document.getElementById('pv-play-text').textContent);
    // 3. a press on the timeline seeks: at 50 percent of the lane
    var cv = document.getElementById('pv-timeline'), r = cv.getBoundingClientRect();
    var seek2 = once(v, 'seeked', 8000);
    var x = r.left + 24 + 1292 * 0.5, y = r.top + 100;
    cv.dispatchEvent(new PointerEvent('pointerdown', { clientX: x, clientY: y, button: 0, pointerId: 1, bubbles: true }));
    cv.dispatchEvent(new PointerEvent('pointerup', { clientX: x, clientY: y, button: 0, pointerId: 1, bubbles: true }));
    await seek2; note('currentTimeAfterTimelineHalf', v.currentTime); note('halfOfLength', P.state.clip.Length / 2);
    // 4. the timecode format against known values (Format-PreviewTimecode gives these)
    note('timecodeSamples', [P.timecode(0, 30), P.timecode(13.566667, 30), P.timecode(3725.5, 29.97), P.timecode(5, 0), P.timecode(-1, 30)]);
    // 5. the mark's slide: from Preview to Found clips, timed by its own transitionend
    var mark = document.getElementById('menu-mark');
    note('markDurationCss', getComputedStyle(mark).transitionDuration + ' (before the move, no transition set)');
    var tStart = performance.now(); var endP = once(mark, 'transitionend', 3000);
    document.querySelector('.menu-row[data-page="review"]').click();
    note('markDurationCssWhileMoving', getComputedStyle(mark).transitionDuration); note('markTimingCss', getComputedStyle(mark).transitionTimingFunction);
    var te = await endP; note('markSlideMs', te ? Math.round(te.timeStamp - tStart) : null); note('markSlideElapsedTimeS', te ? te.elapsedTime : null);
    note('markTransformAfter', mark.style.transform); note('pageNoteText', document.getElementById('page-note').textContent);
    note('pausedOnOtherPage', v.paused);
    // 6. the fold: open, timed by its own transitionend on width
    var menuEl = document.getElementById('side-menu'); var f0 = performance.now(); var foldP = once(menuEl, 'transitionend', 3000);
    document.getElementById('menu-toggle').click(); var fe = await foldP;
    note('menuOpenMs', fe ? Math.round(fe.timeStamp - f0) : null); note('menuOpenElapsedTimeS', fe ? fe.elapsedTime : null); note('menuOpenProperty', fe ? fe.propertyName : null);
    note('menuFoldCss', getComputedStyle(menuEl).transitionDuration); note('menuWidthOpen', menuEl.getBoundingClientRect().width);
    // back to Preview (slides again), and the menu stops above the timeline there
    var endP2 = once(mark, 'transitionend', 3000); var t2 = performance.now();
    document.querySelector('.menu-row[data-page="preview"]').click(); var te2 = await endP2; note('markSlideBackMs', te2 ? Math.round(te2.timeStamp - t2) : null);
    note('menuFoldedAfterPick', !menuEl.classList.contains('open'));      // a pick folds the open menu (it never sits over the page's controls)
    var foldP2 = once(menuEl, 'transitionend', 3000); document.getElementById('menu-toggle').click(); await foldP2;
    var tlTop = document.getElementById('timeline-wrap').getBoundingClientRect().top; note('menuBottomVsTimelineTop', [menuEl.getBoundingClientRect().bottom, tlTop]);
    // 7. Right goes to the next clip
    key('ArrowRight', 'ArrowRight'); await wait(2500); note('whichAfterRight', document.getElementById('pv-which').textContent);
    // 8. no element on the page was given HTML from data (a scan of the built nodes: no script or on* attributes)
    var bad = []; document.querySelectorAll('*').forEach(function (n) { if (n.tagName === 'SCRIPT' && n.src.indexOf('/static/') < 0) { bad.push('script'); } for (var i = 0; i < n.attributes.length; i++) { if (/^on/i.test(n.attributes[i].name)) { bad.push(n.tagName + ' ' + n.attributes[i].name); } } });
    note('inlineHandlersOrScripts', bad);
  }
  run().then(send, function (e) { out.error = String(e && e.stack ? e.stack : e); return send(); });
})();
