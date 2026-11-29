// Clip Studio's own window on a Mac, road A of piece M18: a stay-open JavaScript (JXA) applet that shows Clip Studio's page in a WebKit view inside the
// applet's own process, so the Dock shows Clip Studio's name and icon and there are no browser bars and no Terminal window. Built ON the Mac with a tool
// every Mac has, by Make-ClipStudioApp.command:
//     osacompile -l JavaScript -s -o "Clip Studio.app" ClipStudioHost.js
// It is the road used when road B (Mac/ClipStudioHost.swift, compiled) cannot be built: it does less. What it does NOT do, plainly: a file box (the Brand
// page's "Choose a logo") and a page's alert / confirm get no panel here (they need delegate calls that hand back an Objective-C block; whether JXA can
// call one is not known), so on road A those do nothing; outside links are sent to the default browser only if the delegate below works (not known).
// The engine is started and stopped through Start-ClipStudioWeb.command in the Clip Studio folder (--serve-only, --jobs, --stop, --stop-when-idle), the
// same as road B, so the quit rule is the same. The folder is read from Resources/clone-path.
// UNTESTED: written on the PC (11-29) from Apple's Cocoa / WebKit documentation; never compiled or run. ASCII-only source.
ObjC.import('Cocoa');
ObjC.import('WebKit');

var app = Application.currentApplication();
app.includeStandardAdditions = true;

var folder = '';
var oursPid = '';
var win = null;
var web = null;
var asked = false;      // the quit question was answered: the next quit goes through

// Runs the start file hidden (no Terminal) and returns its lines; an exit code other than 0 comes back as one ERROR line.
function engine(args) {
  var cmd = ['/bin/zsh', folder + '/Start-ClipStudioWeb.command'].concat(args).map(function (a) { return "'" + String(a).replace(/'/g, "'\\''") + "'"; }).join(' ');
  try { return String(app.doShellScript(cmd + ' 2>/dev/null')).split(/\r|\n/); }
  catch (e) { return ['ERROR ' + String(e.message || e)]; }
}
function value(lines, key) {
  for (var i = 0; i < lines.length; i++) { if (lines[i].indexOf(key + ' ') === 0) { return lines[i].substring(key.length + 1); } }
  return null;
}
function say(text) {
  app.displayDialog(text, { buttons: ['OK'], defaultButton: 'OK', withTitle: 'Clip Studio' });
}

// Outside links (window.open of the TikTok upload page, target=_blank) go to the default browser; Clip Studio's own address stays in the window.
var base = '';
ObjC.registerSubclass({
  name: 'ClipStudioWebDelegate',
  protocols: ['WKNavigationDelegate', 'WKUIDelegate', 'NSWindowDelegate'],
  methods: {
    'webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:': {
      types: ['id', ['id', 'id', 'id', 'id']],
      implementation: function (wv, config, action, features) {
        var u = action.request.URL;
        var s = u.absoluteString.js;
        if (s.indexOf(base) === 0) { wv.loadRequest($.NSURLRequest.requestWithURL(u)); } else { $.NSWorkspace.sharedWorkspace.openURL(u); }
        return $();
      }
    },
    'windowShouldClose:': {
      types: ['bool', ['id']],
      implementation: function (sender) { $.NSApp.terminate($()); return false; }
    }
  }
});
var delegate = $.ClipStudioWebDelegate.alloc.init;

function run() {
  var res = $.NSBundle.mainBundle.resourcePath.js;
  var text = $.NSString.stringWithContentsOfFileEncodingError(res + '/clone-path', $.NSUTF8StringEncoding, null);
  folder = (text && text.js) ? text.js.replace(/\s+$/, '') : '';
  var fm = $.NSFileManager.defaultManager;
  if (!folder || !fm.fileExistsAtPath(folder + '/Start-ClipStudioWeb.command') || !fm.fileExistsAtPath(folder + '/Serve-ClipStudio.ps1')) {
    say("Clip Studio's folder has moved. Run Make-ClipStudioApp.command again from the new place.");
    asked = true; $.NSApp.terminate($()); return;
  }
  var lines = engine(['--serve-only']);
  oursPid = value(lines, 'OURS') || '';
  var url = value(lines, 'URL');
  if (!url || url.indexOf('http://127.0.0.1:') !== 0) {
    say(value(lines, 'ERROR') || "Clip Studio's web server did not start.");
    asked = true; $.NSApp.terminate($()); return;
  }
  base = url.replace(/\/\?.*$/, '/');

  // The page needs at least 1448 x 860 to show whole: 1500 x 950 when the screen has room.
  var room = $.NSScreen.mainScreen.visibleFrame.size;
  var w = Math.min(1500, room.width - 20), h = Math.min(950, room.height - 40);
  var mask = $.NSWindowStyleMaskTitled | $.NSWindowStyleMaskClosable | $.NSWindowStyleMaskMiniaturizable | $.NSWindowStyleMaskResizable;
  win = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer($.NSMakeRect(0, 0, w, h), mask, $.NSBackingStoreBuffered, false);
  win.title = 'Clip Studio';
  win.releasedWhenClosed = false;
  win.center;
  win.setFrameAutosaveName('ClipStudioMainWindow');
  win.delegate = delegate;

  var config = $.WKWebViewConfiguration.alloc.init;
  config.mediaTypesRequiringUserActionForPlayback = 0;
  config.preferences.javaScriptCanOpenWindowsAutomatically = true;
  web = $.WKWebView.alloc.initWithFrameConfiguration(win.contentView.bounds, config);
  web.autoresizingMask = $.NSViewWidthSizable | $.NSViewHeightSizable;
  web.UIDelegate = delegate;
  win.contentView.addSubview(web);
  web.loadRequest($.NSURLRequest.requestWithURL($.NSURL.URLWithString(url)));
  win.makeKeyAndOrderFront(null);
  $.NSApp.activateIgnoringOtherApps(true);
}

// The quit rule, the same as road B: not our engine, quit; ours and idle, stop it; ours with a job running, ask.
// Whether JXA lets this handler refuse a quit (the Cancel button) is not known: if it cannot, Cancel quits too, leaving the engine to the watcher.
function quit() {
  if (asked || !oursPid) { return true; }
  var lines = engine(['--jobs', oursPid]);
  var running = lines.filter(function (l) { return l.indexOf('JOB ') === 0; });
  if (!running.length) { engine(['--stop', oursPid]); asked = true; return true; }
  var answer = '';
  try {
    answer = app.displayDialog(value(lines, 'WORDS') || 'Clip Studio is still working.', {
      buttons: ['Cancel', 'Stop it and quit', 'Keep working and quit when done'], defaultButton: 'Keep working and quit when done', cancelButton: 'Cancel', withTitle: 'Clip Studio' }).buttonReturned;
  } catch (e) { answer = 'Cancel'; }
  if (answer === 'Cancel') { return false; }
  if (answer === 'Stop it and quit' && web) {
    // The page's own Cancel, sent from inside the page (its cookie, its Origin, its form token), for each running job.
    var ids = running.map(function (l) { return l.split(' ').slice(2).join(' '); });
    var js = "(function(ids){var m=document.querySelector('meta[name=\"cs-form\"]');var t=m?m.content:'';ids.forEach(function(id){fetch('/api/jobs/cancel',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json','X-Clip-Form':t},body:JSON.stringify({id:id})});});})(" + JSON.stringify(ids) + ");";
    web.evaluateJavaScriptCompletionHandler(js, null);
    for (var i = 0; i < 30; i++) {
      delay(0.5);
      var again = engine(['--jobs', oursPid]);
      if (!again.some(function (l) { return l.indexOf('JOB ') === 0; })) { break; }
    }
    engine(['--stop', oursPid]);
  } else {
    engine(['--stop-when-idle', oursPid]);
  }
  asked = true;
  return true;
}
