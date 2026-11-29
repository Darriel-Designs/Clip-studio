// Clip Studio's own window on a Mac (road B of piece M18): one small app that shows Clip Studio's page in a WebKit view of its own, so the Dock shows
// Clip Studio's name and icon, there are no browser bars and no Terminal window. Make-ClipStudioApp.command compiles it ON the Mac, only when the
// Command Line Tools are already there (it never installs them):
//     swiftc -sdk <xcrun --show-sdk-path> -O -swift-version 5 -target <arm64|x86_64>-apple-macos11.0 -framework Cocoa -framework WebKit -o "Clip Studio.app/Contents/MacOS/Clip Studio" ClipStudioHost.swift
// and then signs the bundle ad hoc (codesign -s -): no developer account.
// The engine (the PowerShell web server) is started and stopped through Start-ClipStudioWeb.command in the Clip Studio folder (--serve-only, --jobs,
// --stop, --stop-when-idle), so the start and the quit rule live in that one file for every road. The folder is read from Resources/clone-path.
// Oldest macOS: 11.0 (callAsyncJavaScript and WKContentWorld are the newest calls used; both are macOS 11.0. The clipboard-permission setting of
// macOS 15.4 and later is asked by name at run time, never compiled against).
// The M18 part compiled and opened on the owner's Mac 11-29 (Swift 6.3, Swift 5 mode). The self-test (M21, SelfTest below) and the quit-while-starting
// fix were written on the PC 11-29 from Apple's documented API (M21's part compiled and ran on the Mac at 721cc0a). M22 (the dark window and cover, the
// engine watch and its cover with two buttons, the OLD line, the background jobs at quit, the engine-stop self-test step) was written on the PC 11-29
// and is NOT compiled yet. ASCII-only source.
//
// THE SELF-TEST (piece M21): runs ONLY when CLIPSTUDIO_SELFTEST names a report file; a normal start never enters it. It refuses (one line in the report,
// exit code 3) unless CLIPSTUDIO_RECORDINGS names a scratch recordings folder. Make-ClipStudioApp.command --self-test starts it with both set.

import Cocoa
import WebKit

// ---------- the engine, through Start-ClipStudioWeb.command ----------
struct Engine {
    let folder: String

    // Runs the start file with these arguments, hidden (no Terminal), and returns its exit code and the lines it printed. NEVER called on the main thread
    // (it waits). It waits at most timeout seconds: then the code is Engine.timedOut, and the start file is ended (endOnTimeout) or left to finish its
    // work by itself after the app has gone (a stop: it TERMs, waits, KILLs and clears the one-copy file on its own). launched (if given) is told the
    // start file's own process number as soon as it runs (the self-test's timing mark), on the thread that called run.
    func run(_ args: [String], timeout: Double = 70, endOnTimeout: Bool = true, launched: ((Int32) -> Void)? = nil) -> (Int32, [String]) {
        let (code, text) = Engine.tool("/bin/zsh", [folder + "/Start-ClipStudioWeb.command"] + args, folder: folder, timeout: timeout, endOnTimeout: endOnTimeout, launched: launched)
        return (code, text.split(separator: "\n").map(String.init))
    }

    static let timedOut: Int32 = -1

    // One program, its output into a file of its own (not a pipe: a pipe read to its end waits for every process that inherited it), its end awaited
    // with a limit. NEVER called on the main thread.
    static func tool(_ path: String, _ args: [String], folder: String?, timeout: Double, endOnTimeout: Bool, launched: ((Int32) -> Void)? = nil) -> (Int32, String) {
        let outPath = (NSTemporaryDirectory() as NSString).appendingPathComponent("clipstudio-host-\(UUID().uuidString).out")
        guard FileManager.default.createFile(atPath: outPath, contents: nil), let out = FileHandle(forWritingAtPath: outPath) else {
            return (127, "ERROR Clip Studio could not make a file for its start file's answer.")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let f = folder { p.currentDirectoryURL = URL(fileURLWithPath: f) }
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        let ended = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in ended.signal() }
        do { try p.run() } catch {
            out.closeFile(); try? FileManager.default.removeItem(atPath: outPath)
            return (127, "ERROR Clip Studio could not run its start file: \(error.localizedDescription)")
        }
        launched?(p.processIdentifier)
        let inTime = ended.wait(timeout: .now() + timeout) == .success
        if !inTime && endOnTimeout { p.terminate() }
        out.closeFile()
        let text = (try? String(contentsOfFile: outPath, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(atPath: outPath)
        return (inTime ? p.terminationStatus : timedOut, text)
    }

    static func value(_ lines: [String], _ key: String) -> String? {
        for l in lines where l.hasPrefix(key + " ") { return String(l.dropFirst(key.count + 1)) }
        return nil
    }

    // M22 (the engine watch): kept here, outside the app's main-thread class, because both run off the main thread.
    // True only when pid names a process that is not there any more (ESRCH): never for nil, a bad number, or a process of another user.
    static func pidGone(_ pid: String?) -> Bool {
        guard let p = pid, let n = Int32(p), n > 0 else { return false }
        return kill(n, 0) != 0 && errno == ESRCH
    }

    // Whether anything answers HTTP at url within seconds. Off the main thread only (it waits, with a limit).
    final class Answer { var got = false }
    static func answers(_ url: URL, within seconds: Double) -> Bool {
        let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: seconds)
        let done = DispatchSemaphore(value: 0)
        let box = Answer()
        let task = URLSession.shared.dataTask(with: req) { _, response, error in
            if response is HTTPURLResponse { box.got = true }
            // a refusal by App Transport Security is this app's own rule, not the engine gone: it counts as an answer (the process check still works)
            if let ns = error as NSError?, ns.domain == NSURLErrorDomain, ns.code == NSURLErrorAppTransportSecurityRequiresSecureConnection { box.got = true }
            done.signal()
        }
        task.resume()
        if done.wait(timeout: .now() + seconds + 0.5) != .success { task.cancel(); return false }
        return box.got
    }
}

// ---------- the app ----------
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var webView: WKWebView?
    var label: NSTextField!
    var engine: Engine?
    var baseURL: URL?          // http://127.0.0.1:<port>/  (the only place the window may show)
    var oursPid: String?       // the engine this app started (Start-ClipStudioWeb.command said OURS); never set for one it found running
    var quitting = false
    var starting = false       // the start file's --serve-only has not answered yet
    var quitWhenStarted = false // Quit came while starting: the engine is stopped as soon as the start answers (M18's "quit during Starting" fault)
    var engineError: String?   // what went wrong at the start, in the words the window shows (read by the self-test)
    var selfTest: SelfTest?    // nil on every normal start: set only when the self-test's variable is set (see the bottom of this file)
    var oldEngineSaid: String? // M22: the start file's OLD line (an engine from older code was kept), shown under the window's title
    var cover: NSView!         // M22 (G): the dark cover over the window until the page is in (the icon, the wordmark, the label)
    var coverBox: NSView!      // its centred middle part

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)

        let resources = Bundle.main.resourcePath ?? ""
        let folder = ((try? String(contentsOfFile: resources + "/clone-path", encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fm = FileManager.default
        if folder.isEmpty || !fm.fileExists(atPath: folder + "/Start-ClipStudioWeb.command") || !fm.fileExists(atPath: folder + "/Serve-ClipStudio.ps1") {
            engineError = "Clip Studio's folder has moved. Run Make-ClipStudioApp.command again from the new place."
            say("Clip Studio's folder has moved. Run Make-ClipStudioApp.command again from the new place.")
            selfTest?.begin()
            return
        }
        let e = Engine(folder: folder)
        engine = e
        starting = true
        say("Starting...")
        selfTest?.begin()
        let st = selfTest
        DispatchQueue.global(qos: .userInitiated).async {
            // The self-test first writes down every Clip Studio server already running (it must leave each one as it was), then starts its own.
            if let t = st { let before = SelfTest.servers(); AppDelegate.onMain { t.serversBefore(before) } }
            let (code, lines) = e.run(["--serve-only"], launched: { zshPid in
                AppDelegate.onMain { self.selfTest?.markOnce("engine-launched", "the start file (serve-only) is running, zsh pid \(zshPid)") }
            })
            AppDelegate.onMain { self.engineAnswered(code, lines) }
        }
    }

    // Runs block on the main thread through the main run loop itself, in its common modes (default, modal panel, event tracking), never through GCD's
    // main queue. Real-Mac run 1 (11-29): a quit that returns .terminateLater spins the run loop INSIDE whatever called terminate; when that was a
    // block on GCD's main queue (the self-test's quit step was), GCD's main queue never runs again until that block returns, so a reply sent with
    // DispatchQueue.main.async never arrived and the app hung. A run-loop block runs in that inner loop too.
    static func onMain(_ block: @escaping () -> Void) {
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    func engineAnswered(_ code: Int32, _ lines: [String]) {
        starting = false
        oursPid = Engine.value(lines, "OURS")      // nil for a server it found running (FOUND), also after "Start it again" (M22)
        if quitWhenStarted { finishQuitAfterStart(); return }
        // A self-test never runs against, or stops, a server it did not start: if the start found one running (FOUND), or names one that was running
        // before the self-test began, it refuses here, touching nothing.
        if let st = selfTest, code == 0, Engine.value(lines, "URL") != nil {
            if let why = st.foreignServer(oursPid, Engine.value(lines, "FOUND")) { st.refuseNow(why) }
        }
        guard code == 0, let u = Engine.value(lines, "URL"), let url = URL(string: u), url.host == "127.0.0.1", let port = url.port else {
            let why = Engine.value(lines, "ERROR") ?? "Clip Studio's web server did not start."
            engineError = why
            selfTest?.markOnce("engine-address", "the start file answered with no address (exit \(code)): \(why)", [:], ok: false)
            say(why)
            if webView != nil { showStopButtons() }      // M22: "Start it again" did not start it: the two buttons stay
            return
        }
        if let st = selfTest {
            let whose = oursPid.map { "a server this app started (pid \($0))" } ?? "a server that was ALREADY running (FOUND \(Engine.value(lines, "FOUND") ?? "?")), not the self-test's own"
            st.markOnce("engine-address", "the start file answered: port \(port), \(whose)", ["engine_pid": oursPid ?? ""], ok: oursPid != nil)
        }
        baseURL = URL(string: "http://127.0.0.1:\(port)/")
        // M22: the start kept an engine from older code (a job of his runs on it, or it could not be asked): the window says so under its title.
        if let old = Engine.value(lines, "OLD") {
            oldEngineSaid = old
            window.subtitle = "An older engine is running. Quit and open Clip Studio again when its work is done."
            selfTest?.note("the start kept an older engine: " + old)
        }
        if quitting { return }
        // M22 (F): "Start it again" answered: the same view loads the new address; the cover makes way on its didFinish, and the watch starts again
        if let wv = webView { wv.load(URLRequest(url: url)); return }
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []          // a clip plays when the page says play, as in a browser
        config.preferences.javaScriptCanOpenWindowsAutomatically = true // window.open reaches createWebViewWith below (sent to the default browser)
        if selfTest != nil { config.websiteDataStore = WKWebsiteDataStore.nonPersistent() }   // the self-test keeps no cookie or page storage of his app's
        let wv = WKWebView(frame: window.contentView!.bounds, configuration: config)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = false
        // M22 (G): the view stays hidden under the dark cover until its first page has loaded (didFinish), so no white frame shows first
        wv.isHidden = true
        window.contentView!.addSubview(wv, positioned: .below, relativeTo: cover)
        webView = wv
        var first = url
        // The self-test's page saves no choice into settings.json: an address that names the menu (menu=folded) turns the page's saving off (app.js).
        if selfTest != nil, let folded = URL(string: u + (u.contains("?") ? "&" : "?") + "menu=folded") { first = folded }
        wv.load(URLRequest(url: first))
    }

    // One plain line on the dark cover, under the mark and the wordmark: "Starting..." or what went wrong and what to do.
    func say(_ text: String) {
        label.stringValue = text
        cover.isHidden = false
        webView?.isHidden = true
    }

    // The page's own dark (Web/ui/ui.css --bottom #0C0C0C, what Web/app.css paints the body with) and its two text colours (--text #F2F1EC, --sub #A7ABB0).
    static let pageDark = NSColor(srgbRed: 12.0 / 255.0, green: 12.0 / 255.0, blue: 12.0 / 255.0, alpha: 1.0)
    static let pageText = NSColor(srgbRed: 242.0 / 255.0, green: 241.0 / 255.0, blue: 236.0 / 255.0, alpha: 1.0)
    static let pageSub = NSColor(srgbRed: 167.0 / 255.0, green: 171.0 / 255.0, blue: 176.0 / 255.0, alpha: 1.0)

    // ----- the engine watch (M22, the fresh review's finding 7a) -----
    // Every 5 seconds after the page is in: is the engine still there? Off the main thread: the process this app started (kill 0), and GET /api/shell with
    // a 2 second limit, where ANY HTTP answer counts (no token is sent: a 403 is the engine answering). The answer comes back through AppDelegate.onMain.
    // Only when the engine is really gone does the dark cover come over the page, with "Clip Studio's engine has stopped." and two buttons: its process
    // is gone, or three looks in a row had no answer (15 seconds), so a slow answer never flashes it. The page shows its own line too (the look team's);
    // here the cover sits over it and offers the start again. Not while starting, quitting or already shown.
    var watchTimer: Timer?
    var watchBusy = false
    var watchMisses = 0
    var engineStoppedShown = false
    var againButton: NSButton?
    var quitButton: NSButton?

    func startEngineWatch() {
        if watchTimer != nil || quitting { return }
        watchMisses = 0
        let t = Timer(timeInterval: 5, target: self, selector: #selector(engineTimerFired(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        watchTimer = t
    }

    func stopEngineWatch() {
        watchTimer?.invalidate()
        watchTimer = nil
    }

    @objc func engineTimerFired(_ t: Timer) { engineTick() }

    func engineTick() {
        if watchBusy || quitting || starting || engineStoppedShown { return }
        guard let base = baseURL, let probe = URL(string: "api/shell", relativeTo: base) else { return }
        watchBusy = true
        let pid = oursPid
        DispatchQueue.global(qos: .utility).async {
            let gone = Engine.pidGone(pid)
            let answered = gone ? false : Engine.answers(probe, within: 2)
            AppDelegate.onMain { self.engineChecked(gone: gone, answered: answered) }
        }
    }

    func engineChecked(gone: Bool, answered: Bool) {
        watchBusy = false
        if quitting || starting || engineStoppedShown { return }
        if answered { watchMisses = 0; return }
        watchMisses += 1
        selfTest?.note("the engine watch: " + (gone ? "the engine's process is gone" : "no answer from the engine (\(watchMisses) in a row)"))
        if gone || watchMisses >= 3 { showEngineStopped(gone ? "its process is gone" : "it did not answer three times in a row") }
    }

    func showEngineStopped(_ why: String) {
        engineStoppedShown = true
        stopEngineWatch()
        label.stringValue = "Clip Studio's engine has stopped."
        showStopButtons()
        cover.isHidden = false
        webView?.isHidden = true
        selfTest?.write("mark:engine-stopped-cover", true, "the cover shows '\(label.stringValue)' with the buttons '\(againButton?.title ?? "")' and '\(quitButton?.title ?? "")' (\(why))", mark: true)
    }

    // The two buttons of the cover, made the first time they are needed.
    func showStopButtons() {
        if againButton == nil {
            let a = NSButton(title: "Start it again", target: self, action: #selector(startEngineAgain(_:)))
            a.frame = NSRect(x: 150, y: 14, width: 150, height: 32)
            a.keyEquivalent = "\r"
            coverBox.addSubview(a)
            againButton = a
            let q = NSButton(title: "Quit", target: self, action: #selector(quitFromCover(_:)))
            q.frame = NSRect(x: 310, y: 14, width: 140, height: 32)
            coverBox.addSubview(q)
            quitButton = q
        }
        engineStoppedShown = true
        againButton?.isHidden = false
        quitButton?.isHidden = false
        cover.isHidden = false
    }

    // "Start it again": the same start as at launch (the start file's --serve-only, off the main thread), then the page loads again (engineAnswered).
    @objc func startEngineAgain(_ sender: Any?) {
        guard let e = engine, !starting, !quitting else { return }
        againButton?.isHidden = true
        quitButton?.isHidden = true
        label.stringValue = "Starting..."
        engineStoppedShown = false
        starting = true
        DispatchQueue.global(qos: .userInitiated).async {
            let (code, lines) = e.run(["--serve-only"], timeout: 70)
            AppDelegate.onMain { self.engineAnswered(code, lines) }
        }
    }

    @objc func quitFromCover(_ sender: Any?) { NSApp.terminate(nil) }

    // ----- the window -----
    func buildWindow() {
        // The page needs at least 1448 x 860 to show whole (smaller, it scrolls): 1500 x 950 when the screen has room, else the room there is.
        let room = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1500, height: 950)
        let size = NSSize(width: min(1500, room.width - 20), height: min(950, room.height - 40))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Clip Studio"
        window.minSize = NSSize(width: 800, height: 560)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        if selfTest == nil { window.setFrameAutosaveName("ClipStudioMainWindow") }     // after center(): a frame he chose before wins (the self-test never saves one)
        // M22 (G, the fresh review's finding 8): dark from the first frame. The window in the page's own dark, the dark appearance, a see-through title bar.
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = AppDelegate.pageDark
        window.titlebarAppearsTransparent = true
        // The cover: the page's dark over the whole window, and in its middle the app's icon (96 pt, when the bundle has one), the wordmark and one line
        // ("Starting...", or what went wrong). It also holds the two buttons of "the engine has stopped" (hidden until then).
        let content = window.contentView!
        let c = NSView(frame: content.bounds)
        c.autoresizingMask = [.width, .height]
        c.wantsLayer = true
        c.layer?.backgroundColor = AppDelegate.pageDark.cgColor
        let box = NSView(frame: NSRect(x: (content.bounds.width - 600) / 2, y: (content.bounds.height - 300) / 2, width: 600, height: 300))
        box.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        if let iconName = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String, !iconName.isEmpty,
           let icon = Bundle.main.image(forResource: (iconName as NSString).deletingPathExtension) {
            let iv = NSImageView(frame: NSRect(x: 252, y: 196, width: 96, height: 96))
            iv.image = icon
            iv.imageScaling = .scaleProportionallyUpOrDown
            box.addSubview(iv)
        }
        let mark = NSTextField(labelWithString: "Clip Studio")
        mark.font = NSFont.boldSystemFont(ofSize: 28)
        mark.textColor = AppDelegate.pageText
        mark.alignment = .center
        mark.frame = NSRect(x: 0, y: 148, width: 600, height: 38)
        box.addSubview(mark)
        label = NSTextField(labelWithString: "")
        label.alignment = .center
        label.font = NSFont.systemFont(ofSize: 15)
        label.textColor = AppDelegate.pageSub
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.frame = NSRect(x: 20, y: 62, width: 560, height: 78)
        box.addSubview(label)
        c.addSubview(box)
        content.addSubview(c)
        cover = c
        coverBox = box
        window.makeKeyAndOrderFront(nil)
    }

    // ----- the menu: Clip Studio (About, Hide, Quit), Edit (so Cmd+C / Cmd+V / Cmd+A work in text boxes), Window -----
    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let app = NSMenu()
        app.addItem(withTitle: "About Clip Studio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Clip Studio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Clip Studio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app

        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z"); redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        winItem.submenu = win
        NSApp.windowsMenu = win
        NSApp.mainMenu = main
    }

    // A click on the Dock icon while it runs: bring the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        return true
    }

    // Closing the window is quitting (one window, one app): the quit rule below decides; Cancel keeps the window open.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.terminate(nil)
        return false
    }

    // ----- the quit rule (the same on every road): never stop a job silently, and quitting always quits -----
    // Not our engine (it was running before this app opened): quit, leaving it as it was. Ours with no job running: stop it, quit.
    // Ours with a job running: ask. "Keep working and quit when done": the window goes, and Start-ClipStudioWeb.command --stop-when-idle leaves a
    // small watcher that asks the engine every 5 seconds and stops it once no job runs. "Stop it and quit": the page itself sends its own Cancel for
    // each running job (POST /api/jobs/cancel with the page's form token: the same request its Cancel button sends), then the engine is stopped.
    // The jobs question has 3 seconds: with no answer a job may be running, so the watcher (--stop-when-idle) is left instead of a stop, and the app
    // quits. A stop has 10 seconds: then the app quits anyway, and the start file's stop goes on by itself (TERM, then KILL, then the one-copy file).
    // Quit while "Starting Clip Studio..." still shows: the window goes at once and the app waits for the start to answer (the server is started by the
    // start file with nohup, so stopping the start file's own process would leave the server running), then stops the server it started.
    // Every wait runs off the main thread; every answer comes back through AppDelegate.onMain; and a watch replies anyway if a stage never answers
    // (75 s for a start, 20 s for the jobs question and the stop, 45 s after "Stop it and quit"). The only wait with no watch is the quit question
    // itself, which waits for his answer.
    var quitSeq = 0
    var quitReplied = false

    func replyQuit(_ why: String) {
        if quitReplied { return }
        quitReplied = true
        quitSeq += 1
        selfTest?.write("quit-replied", true, "reply(toApplicationShouldTerminate: true): " + why)
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    // If the quit has not replied within seconds (and nothing newer has armed or disarmed the watch), it replies anyway; 10 seconds after that, if the
    // main thread itself never ran the reply, the process ends (0, or the self-test's 4).
    func armQuitWatch(_ seconds: Double, _ stage: String) {
        quitSeq += 1
        let seq = quitSeq
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) {
            AppDelegate.onMain {
                if self.quitSeq != seq || self.quitReplied { return }
                self.selfTest?.write("quit-watch", false, "\(stage) did not answer in \(Int(seconds)) s: the app quits anyway")
                self.replyQuit("the quit's own watch (\(stage))")
            }
        }
        let hard = selfTest != nil ? Int32(4) : Int32(0)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds + 10) {
            if self.quitSeq == seq && !self.quitReplied { exit(hard) }
        }
    }

    func disarmQuitWatch() { quitSeq += 1 }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitReplied { return .terminateNow }
        selfTest?.write("quit-entered", true, "applicationShouldTerminate ran (the Quit item's own path); this app's engine: " + (oursPid ?? (starting ? "still starting" : "none")))
        if starting && engine != nil {
            quitting = true
            if quitWhenStarted { return .terminateLater }
            quitWhenStarted = true
            window.orderOut(nil)
            armQuitWatch(75, "the start")
            return .terminateLater
        }
        // M22: the engine this app started is already gone (it stopped, or was stopped): nothing to ask and nothing to stop
        if engine != nil, Engine.pidGone(oursPid) {
            selfTest?.write("quit-engine-gone", true, "the engine this app started (pid \(oursPid ?? "")) is already gone: nothing asked, nothing stopped")
            return .terminateNow
        }
        guard let e = engine, let pid = oursPid else {
            selfTest?.write("quit-jobs-answer", false, "there is no engine of this app's own to ask or stop (none started, or one that was already running): nothing stopped")
            return .terminateNow
        }
        quitting = true
        armQuitWatch(20, "the jobs question and the stop")
        selfTest?.write("quit-jobs-asked", true, "the start file's jobs verb was sent for engine pid \(pid) (3 s limit)")
        DispatchQueue.global(qos: .userInitiated).async {
            let answer = e.run(["--jobs", pid], timeout: 3)
            AppDelegate.onMain { self.jobsAnswered(e, pid, answer.0, answer.1) }
        }
        return .terminateLater
    }

    func jobsAnswered(_ e: Engine, _ pid: String, _ code: Int32, _ lines: [String]) {
        if quitReplied { return }
        let running = lines.filter { $0.hasPrefix("JOB ") }
        let timed = code == Engine.timedOut
        if let st = selfTest {
            // No dialog in a self-test: what the question would say is written down, and the self-test's own engine is stopped.
            let asked = running.isEmpty ? "" : "; with a dialog it would ask: " + (Engine.value(lines, "WORDS") ?? "Clip Studio is still working.")
            st.write("quit-jobs-answer", code == 0 && running.isEmpty, (timed ? "no answer in 3 s" : "exit \(code), \(running.count) job(s) running") + asked + "; no dialog in a self-test")
            st.stopOwnEngine(e, pid) { why in self.replyQuit(why) }
            return
        }
        if timed { stopThen(e, pid, "--stop-when-idle"); return }     // not asked in time: a job may run, so the watcher stops it once none does
        if code != 0 { stopThen(e, pid, "--stop"); return }
        if running.isEmpty {
            // M22: only jobs the pages started by themselves on a visit (BACKGROUND: a still, a preview, a draft) are running, or none: nothing is asked.
            // The background ones are cancelled from inside the page, the way its Cancel does it, then the engine is stopped.
            let bg = lines.filter { $0.hasPrefix("BACKGROUND ") }.map { l -> String in let parts = l.split(separator: " ", maxSplits: 2); return parts.count == 3 ? String(parts[2]) : "" }.filter { !$0.isEmpty }
            if bg.isEmpty { stopThen(e, pid, "--stop"); return }
            cancelInPage(bg) { self.stopThen(e, pid, "--stop") }
            return
        }
        disarmQuitWatch()                                              // the question waits for him, as long as he takes
        let a = NSAlert()
        a.messageText = Engine.value(lines, "WORDS") ?? "Clip Studio is still working."
        a.addButton(withTitle: "Keep working and quit when done")
        a.addButton(withTitle: "Stop it and quit")
        a.addButton(withTitle: "Cancel")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            armQuitWatch(20, "the watcher's start")
            stopThen(e, pid, "--stop-when-idle")
        case .alertSecondButtonReturn:
            armQuitWatch(45, "the jobs' Cancel and the stop")
            let ids = running.map { l -> String in let parts = l.split(separator: " ", maxSplits: 2); return parts.count == 3 ? String(parts[2]) : "" }.filter { !$0.isEmpty }
            cancelInPage(ids) {
                DispatchQueue.global(qos: .userInitiated).async {
                    for _ in 0..<30 {                                   // up to 15 seconds for the jobs to end after their Cancel
                        let (c, l) = e.run(["--jobs", pid], timeout: 3)
                        if c != 0 || !l.contains(where: { $0.hasPrefix("JOB ") }) { break }
                        Thread.sleep(forTimeInterval: 0.5)
                    }
                    _ = e.run(["--stop", pid], timeout: 10, endOnTimeout: false)
                    AppDelegate.onMain { self.replyQuit("the jobs were cancelled and the engine stopped") }
                }
            }
        default:
            disarmQuitWatch()
            quitting = false
            NSApp.reply(toApplicationShouldTerminate: false)
        }
    }

    // One verb of the start file for this app's engine (--stop, or --stop-when-idle), at most 10 seconds, then the reply.
    func stopThen(_ e: Engine, _ pid: String, _ verb: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let (c, _) = e.run([verb, pid], timeout: 10, endOnTimeout: false)
            AppDelegate.onMain { self.replyQuit(c == Engine.timedOut ? verb + " is still finishing after 10 s" : verb + " done") }
        }
    }

    // The start answered after a Quit: a server this start began has no job yet, so it is stopped; one that was already running is left as it was.
    func finishQuitAfterStart() {
        if !quitWhenStarted { return }
        quitWhenStarted = false
        guard let e = engine, let pid = oursPid else { replyQuit("the start answered with no server of this app's own"); return }
        if let st = selfTest { st.stopOwnEngine(e, pid) { why in self.replyQuit(why) }; return }
        armQuitWatch(20, "the stop after the start")
        stopThen(e, pid, "--stop")
    }

    func applicationWillTerminate(_ note: Notification) {
        selfTest?.end()
    }

    // The page's own Cancel, sent from inside the page (its cookie, its Origin, its form token), for each job id.
    func cancelInPage(_ ids: [String], then: @escaping () -> Void) {
        guard let wv = webView, !ids.isEmpty else { then(); return }
        let js = """
        var meta = document.querySelector('meta[name="cs-form"]'); var t = meta ? meta.content : ''; var n = 0;
        for (var i = 0; i < ids.length; i++) {
          try { var r = await fetch('/api/jobs/cancel', { method: 'POST', credentials: 'same-origin', cache: 'no-store',
                  headers: { 'Content-Type': 'application/json', 'X-Clip-Form': t }, body: JSON.stringify({ id: ids[i] }) }); if (r.ok) { n++; } } catch (e) { }
        }
        return n;
        """
        wv.callAsyncJavaScript(js, arguments: ["ids": ids], in: nil, in: .page) { _ in then() }
    }

    // ----- what the window may show: only Clip Studio's own address; everything else opens in the default browser -----
    func isInside(_ url: URL?) -> Bool {
        guard let u = url, let base = baseURL else { return false }
        if u.scheme == "about" || u.scheme == "blob" || u.scheme == "data" { return true }
        return u.scheme == "http" && u.host == base.host && u.port == base.port
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if isInside(navigationAction.request.url) { decisionHandler(.allow); return }
        if let u = navigationAction.request.url, u.scheme == "http" || u.scheme == "https" || u.scheme == "mailto" {
            if let st = selfTest { st.note("the page asked for an outside address (\(u.scheme ?? "")); a self-test opens nothing") } else { NSWorkspace.shared.open(u) }
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // Nothing in the pages downloads a file (Web\pages read 11-29): a reply the view cannot show is not shown, rather than replacing the page.
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        selfTest?.markOnce("navigation-started", "the first navigation started")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        selfTest?.markOnce("page-loaded", "the first page finished loading (didFinish): its HTML and scripts are in; its own data may still be on the way")
        // M22 (G): the page is in, so the dark cover makes way for it (not while the cover says the engine has stopped)
        if !engineStoppedShown {
            webView.isHidden = false
            cover.isHidden = true
        }
        // M22 (F): and the engine watch starts (never in a self-test: its engine-stop step turns it on itself)
        if selfTest == nil { startEngineWatch() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        selfTest?.markOnce("navigation-failed", "the first navigation failed: \(error.localizedDescription)", [:], ok: false)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        selfTest?.note("a navigation failed after it started: \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        selfTest?.note("the page's web process ended; the page is loaded again")
        webView.reload()
    }

    // window.open and target=_blank: an outside address (the TikTok upload page) opens in the default browser; one of Clip Studio's own loads here.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url {
            if isInside(u) { webView.load(URLRequest(url: u)) } else if u.scheme == "http" || u.scheme == "https" {
                if let st = selfTest { st.note("the page asked to open an outside address in a new window; a self-test opens nothing") } else { NSWorkspace.shared.open(u) }
            }
        }
        return nil
    }

    // JavaScript alert / confirm / prompt: without these a page's confirm() would silently answer no. In a self-test no dialog is shown (it would
    // wait for a click forever): the question is written into the report and answered OK / no / nothing.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        if let st = selfTest { st.note("the page showed an alert: '\(message)' (answered OK, no dialog)"); completionHandler(); return }
        let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK")
        a.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        if let st = selfTest { st.note("the page asked to confirm: '\(message)' (answered no, no dialog)"); completionHandler(false); return }
        let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        a.beginSheetModal(for: window) { r in completionHandler(r == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if let st = selfTest { st.note("the page asked for text: '\(prompt)' (answered nothing, no dialog)"); completionHandler(nil); return }
        let a = NSAlert(); a.messageText = prompt; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24)); field.stringValue = defaultText ?? ""
        a.accessoryView = field
        a.beginSheetModal(for: window) { r in completionHandler(r == .alertFirstButtonReturn ? field.stringValue : nil) }
    }

    // <input type="file"> (the Brand page's "Choose a logo"): the Mac's own Open panel.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        if let st = selfTest { st.note("the page asked for a file (answered nothing, no Open panel)"); completionHandler(nil); return }
        let p = NSOpenPanel()
        p.allowsMultipleSelection = parameters.allowsMultipleSelection
        p.canChooseDirectories = parameters.allowsDirectories
        p.canChooseFiles = true
        p.beginSheetModal(for: window) { r in completionHandler(r == .OK ? p.urls : nil) }
    }
}

// ---------- the no-hands self-test (piece M21) ----------
// What it does, in order, with no click, key or eye (each a JSON line in the report, flushed with fsync before the next; a plain-words copy beside it,
// <report name>.txt): timing marks (process start, start file launched, engine address, first navigation, didFinish, menu built, page ready); the
// page's facts; the menu's Edit and Quit items and their keys; the edit keys' own actions (selectAll:, copy:, paste:) sent through the responder
// chain into a test text box, with the clipboard saved first and put back after; the page's own copy paths; the icon as files (PNG) and facts;
// the app's name, id, Dock policy and menus; a picture of the page; and last, the Quit item performed through its own menu, so the quit rule runs.
// Every step has 20 seconds; the whole test 90 ("timed out at <step>", exit code 4). Exit codes: 0 every step passed, 1 a step failed, 3 refused,
// 4 timed out. Everything runs on the main thread except the one read of the clipboard's old contents (so a question from macOS cannot freeze it).
final class SelfTest {
    typealias Done = (Bool, String, [String: Any]) -> Void

    let reportPath: String
    let folder: String          // the report's folder: the pictures go there
    let zero: Date              // the process's own start, read from the kernel (else the first line of the program)
    let recordings: String
    let recordingsRaw: String   // CLIPSTUDIO_RECORDINGS exactly as given: what the engine's environment shows (ps -E), with no /private taken off
    let tmpDir: String          // this self-test's own TMPDIR: the start file's one-copy file and the engine's lock are kept there
    var beforePids: [String]? = nil
    let json: FileHandle
    var text: FileHandle?
    weak var app: AppDelegate?
    var failed = false
    var finished = false
    var current = "start"
    var currentDone = false
    var steps: [(String, (@escaping Done) -> Void)] = []
    var index = 0
    var marks = Set<String>()
    var savedClip: [[(NSPasteboard.PasteboardType, Data)]]? = nil
    let engineStep: Bool        // M22: the engine-stop step runs (CLIPSTUDIO_SELFTEST_ENGINE=1)
    var clipNote = ""

    // nil when CLIPSTUDIO_SELFTEST is not set: a normal start. Refuses (exit 3) without CLIPSTUDIO_RECORDINGS, or with his own folder named there;
    // and without a TMPDIR of its own (unset, his usual one, or one that already holds a Clip Studio one-copy or watcher file), because the start file
    // would then find, reuse and later stop a server another Clip Studio app started.
    static func fromEnvironment(mainAt: Date) -> SelfTest? {
        let env = ProcessInfo.processInfo.environment
        guard let report = env["CLIPSTUDIO_SELFTEST"], !report.isEmpty else { return nil }
        let fm = FileManager.default
        if report.hasPrefix("/") && !fm.fileExists(atPath: report) { _ = fm.createFile(atPath: report, contents: nil) }
        guard report.hasPrefix("/"), let fh = FileHandle(forWritingAtPath: report) else {
            FileHandle.standardError.write(Data("Clip Studio self-test refused: the report file cannot be written (it must be a full path): \(report)\n".utf8))
            exit(3)
        }
        _ = fh.seekToEndOfFile()
        let rec = (env["CLIPSTUDIO_RECORDINGS"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let recStd = (rec as NSString).standardizingPath
        let home = (NSHomeDirectory() as NSString).standardizingPath
        var refusal = ""
        if rec.isEmpty {
            refusal = "refused: CLIPSTUDIO_RECORDINGS is not set, and a self-test never runs on the real recordings folder"
        } else if [home, home + "/Movies", home + "/Movies/Clip Studio"].contains(recStd) {
            refusal = "refused: CLIPSTUDIO_RECORDINGS names the owner's own folder (\(recStd)); a self-test uses a scratch folder only"
        }
        var tmp = (env["TMPDIR"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        while tmp.count > 1 && tmp.hasSuffix("/") { tmp.removeLast() }
        if refusal.isEmpty {
            if tmp.isEmpty || !tmp.hasPrefix("/") {
                refusal = "refused: TMPDIR is not set to a folder of the self-test's own (the start file keeps its one-copy file there)"
            } else if (tmp.hasPrefix("/var/folders/") && tmp.hasSuffix("/T")) || tmp == "/tmp" {
                refusal = "refused: TMPDIR is the Mac's usual temp folder (\(tmp)), where an open Clip Studio app keeps its one-copy file"
            } else if fm.fileExists(atPath: tmp + "/clipstudio-web-main.json") || fm.fileExists(atPath: tmp + "/clipstudio-web-main.watch") {
                refusal = "refused: \(tmp) already holds a Clip Studio one-copy or watcher file: the start would reuse that server"
            }
        }
        if !refusal.isEmpty {
            let d: [String: Any] = ["step": "refused", "ok": false, "detail": refusal, "ms": 0]
            if var line = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]) { line.append(0x0A); fh.write(line) }
            fsync(fh.fileDescriptor)
            FileHandle.standardError.write(Data("Clip Studio self-test \(refusal)\n".utf8))
            exit(3)
        }
        // M22: CLIPSTUDIO_SELFTEST_ENGINE=1 as well adds the engine-stop step (its own engine stopped on purpose, the cover seen, then the quit)
        let engineStep = (env["CLIPSTUDIO_SELFTEST_ENGINE"] ?? "") == "1"
        return SelfTest(report: report, handle: fh, recordings: recStd, raw: rec, tmp: tmp, mainAt: mainAt, engineStep: engineStep)
    }

    init(report: String, handle: FileHandle, recordings: String, raw: String, tmp: String, mainAt: Date, engineStep: Bool) {
        self.engineStep = engineStep
        reportPath = report
        folder = (report as NSString).deletingLastPathComponent
        json = handle
        self.recordings = recordings
        recordingsRaw = raw
        tmpDir = tmp
        zero = SelfTest.processStart() ?? mainAt
        let tp = (report as NSString).deletingPathExtension + ".txt"
        _ = FileManager.default.createFile(atPath: tp, contents: nil)
        text = FileHandle(forWritingAtPath: tp)
        write("mark:process-start", true, "the process started (0 ms, read from the kernel); the program's first line ran at \(SelfTest.ms(mainAt, from: zero)) ms; recordings folder \(recordingsRaw); its own TMPDIR \(tmpDir)", mark: true)
    }

    // When the kernel says this process started.
    static func processStart() -> Date? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        if sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) != 0 { return nil }
        let tv = info.kp_proc.p_un.__p_starttime
        if tv.tv_sec == 0 { return nil }
        return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000)
    }

    static func ms(_ d: Date, from z: Date) -> Int { return Int((d.timeIntervalSince(z) * 1000).rounded()) }
    func now() -> Int { return SelfTest.ms(Date(), from: zero) }

    // One line in the report, written and flushed to the disk at once (fsync), so a crash or a kill still leaves every line before it.
    func write(_ step: String, _ ok: Bool, _ detail: String, _ extra: [String: Any] = [:], mark: Bool = false) {
        if !ok { failed = true }
        let t = now()
        var d = extra
        d["step"] = step; d["ok"] = ok; d["detail"] = detail; d["ms"] = t
        var line = (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys])) ?? Data()
        if line.isEmpty { line = Data(("{\"step\":\"" + step + "\",\"ok\":false,\"detail\":\"this line could not be written as JSON\"}").utf8) }
        line.append(0x0A)
        json.write(line)
        fsync(json.fileDescriptor)
        let words = (mark ? (ok ? "MARK " : "FAIL ") : (ok ? "PASS " : "FAIL ")) + String(format: "%6ld ms  ", t) + step + ": " + detail + "\n"
        if let tx = text { tx.write(Data(words.utf8)); fsync(tx.fileDescriptor) }
        // the same step name on stderr (the maker keeps it in app-output.log), so a message from macOS there shows which step it came during
        FileHandle.standardError.write(Data("[self-test] \(t) ms \(step)\n".utf8))
    }

    func markOnce(_ name: String, _ detail: String, _ extra: [String: Any] = [:], ok: Bool = true) {
        if marks.contains(name) { return }
        marks.insert(name)
        write("mark:" + name, ok, detail, extra, mark: true)
    }

    func note(_ detail: String) { write("note", true, detail, mark: true) }

    // ----- the self-test's own engine, and every other Clip Studio server, which it must leave as it was -----
    // Refuse at once: one line, exit code 3, nothing stopped (used when the start would reuse a server the self-test did not start).
    func refuseNow(_ why: String) {
        if finished { return }
        finished = true
        write("refused", false, why + "; nothing was stopped")
        exit(3)
    }

    // Why the server the start answered with is NOT this self-test's own, or nil when it is: it must be one the start file began now (OURS, never
    // FOUND), and not one of the servers that were running before the self-test began.
    func foreignServer(_ ours: String?, _ found: String?) -> String? {
        guard let pid = ours else { return "refused: the start found a Clip Studio server already running (FOUND \(found ?? "?")) and would reuse it; a self-test never runs against a server it did not start" }
        if let before = beforePids, before.contains(pid) { return "refused: the start named server pid \(pid), which was running before the self-test began" }
        return nil
    }

    // Every Clip Studio server running now: the lines of pgrep -fl Serve-ClipStudio.ps1 (pid, then its command). Off the main thread only.
    static func servers() -> [String] {
        let (_, text) = Engine.tool("/usr/bin/pgrep", ["-fl", "Serve-ClipStudio.ps1"], folder: nil, timeout: 3, endOnTimeout: true)
        return text.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func pids(_ lines: [String]) -> [String] { return lines.compactMap { $0.split(separator: " ").first.map(String.init) } }

    func serversBefore(_ lines: [String]) {
        beforePids = SelfTest.pids(lines)
        write("servers-before", true, "Clip Studio servers running before the self-test started anything: " + (lines.isEmpty ? "none" : lines.joined(separator: " | ")), ["pids": SelfTest.pids(lines).joined(separator: " ")], mark: true)
    }

    // Written after the stop: every server that ran before must still run.
    func serversAfter(_ lines: [String]) {
        let now = SelfTest.pids(lines)
        let gone = (beforePids ?? []).filter { !now.contains($0) }
        write("servers-after", gone.isEmpty, "Clip Studio servers running now: " + (lines.isEmpty ? "none" : lines.joined(separator: " | ")) + (gone.isEmpty ? "; every server that ran before still runs" : "; GONE since the start: " + gone.joined(separator: " ")), ["pids": now.joined(separator: " ")])
    }

    // Is pid this self-test's own engine? All three: its command is Clip Studio's server (Serve-ClipStudio.ps1 -Instance main); its environment as
    // it started (ps -wwE) carries THIS self-test's CLIPSTUDIO_RECORDINGS; and the one-copy file in this self-test's own TMPDIR names it, or is
    // already gone. Only reads; off the main thread only.
    func isOwnEngine(_ pid: String) -> (Bool, String) {
        guard let n = Int32(pid), n > 0 else { return (false, "'\(pid)' is not a process number") }
        let (c, text) = Engine.tool("/bin/ps", ["-wwE", "-p", pid, "-o", "command="], folder: nil, timeout: 3, endOnTimeout: true)
        if c != 0 { return (false, "ps finds no process \(pid) (exit \(c))") }
        let cmd = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let server = cmd.contains("Serve-ClipStudio.ps1") && cmd.contains("-Instance main")
        let rec = cmd.contains("CLIPSTUDIO_RECORDINGS=" + recordingsRaw)
        let info = (try? String(contentsOfFile: tmpDir + "/clipstudio-web-main.json", encoding: .utf8)) ?? ""
        let infoOk = info.isEmpty || info.contains("\"Pid\":\(pid)")
        let said = "pid \(pid): " + (server ? "Clip Studio's server" : "NOT Clip Studio's server") + "; " + (rec ? "its environment carries this self-test's recordings folder" : "its environment does NOT show this self-test's recordings folder")
            + "; " + (info.isEmpty ? "no one-copy file in this self-test's TMPDIR" : (infoOk ? "the one-copy file in this self-test's TMPDIR names it" : "the one-copy file in this self-test's TMPDIR names ANOTHER pid"))
        return (server && rec && infoOk, said)
    }

    // The quit of a self-test: check that pid is its own engine, stop it by that pid (the start file's --stop pid, at most 10 s), then check it is gone,
    // its one-copy file cleaned, and every server that ran before still running. A line at every stage; then(why) always comes, on the main thread.
    func stopOwnEngine(_ e: Engine, _ pid: String, _ then: @escaping (String) -> Void) {
        write("quit-stop-check", true, "checking that engine pid \(pid) is this self-test's own before stopping it", ["engine_pid": pid])
        DispatchQueue.global(qos: .userInitiated).async {
            let own = self.isOwnEngine(pid)
            AppDelegate.onMain {
                self.write("quit-stop-checked", own.0, own.1, ["engine_pid": pid])
                if !own.0 {
                    DispatchQueue.global(qos: .userInitiated).async { let after = SelfTest.servers(); AppDelegate.onMain { self.serversAfter(after); then("not stopped: pid \(pid) is not shown to be this self-test's own") } }
                    return
                }
                self.write("quit-stop-sent", true, "the start file's stop verb was sent for engine pid \(pid) (10 s limit)", ["engine_pid": pid])
                DispatchQueue.global(qos: .userInitiated).async {
                    let (c, _) = e.run(["--stop", pid], timeout: 10, endOnTimeout: false)
                    var alive = false
                    if let n = Int32(pid), n > 0 { alive = kill(n, 0) == 0 }
                    let left = FileManager.default.fileExists(atPath: self.tmpDir + "/clipstudio-web-main.json")
                    let after = SelfTest.servers()
                    AppDelegate.onMain {
                        self.write("quit-stop-result", !alive && !left, (c == Engine.timedOut ? "the stop verb had not ended after 10 s; " : "the stop verb ended (exit \(c)); ")
                            + (alive ? "engine pid \(pid) is STILL running" : "engine pid \(pid) is gone") + "; its one-copy file " + (left ? "is LEFT" : "is cleaned"), ["engine_pid": pid])
                        self.serversAfter(after)
                        then(alive ? "the stop was sent; the engine had not ended yet" : "the engine is stopped")
                    }
                }
            }
        }
    }

    // ----- the run -----
    func begin() {
        if !steps.isEmpty { return }
        // The 90-second watch is kept off GCD's main queue (run 1: a quit spinning the run loop inside a main-queue block starved it), and if even
        // the main run loop never runs it, the process ends with 4 at 105 seconds.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 90) { AppDelegate.onMain { self.abort("timed out at \(self.current) (the whole self-test has 90 seconds)") } }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 105) { if !self.finished { exit(4) } }
        steps = [
            ("wait-engine", self.stepWaitEngine),
            ("page-content", self.stepContent),
            ("page-facts", self.stepFacts),
            ("menu-keys", self.stepMenuKeys),
            ("edit-keys", self.stepEditKeys),
            ("page-copy-api", self.stepPageCopyApi),
            ("page-copy-fallback", self.stepPageCopyFallback),
            ("clipboard-restored", self.stepClipboardRestore),
            ("icon", self.stepIcon),
            ("app-identity", self.stepIdentity),
            ("window-picture", self.stepWindowPicture)
        ]
        if engineStep { steps.append(("engine-stop", self.stepEngineStop)) }
        steps.append(("quit", self.stepQuit))
        next()
    }

    func next() {
        if finished || index >= steps.count { return }
        let (name, body) = steps[index]
        index += 1
        current = name
        currentDone = false
        var done = false
        let finish: Done = { ok, detail, extra in
            if done || self.finished { return }
            done = true
            self.currentDone = true
            self.write(name, ok, detail, extra)
            DispatchQueue.main.async { self.next() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { finish(false, "timed out after 20 seconds (this step's own limit)", [:]) }
        body(finish)
    }

    // True while the step of this name is still the one running (a late answer from a step that already timed out does nothing).
    func live(_ name: String) -> Bool { return !finished && current == name && !currentDone }

    func after(_ seconds: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: f) }

    // Asks probe every 0.1 s until it answers true or the time is up; then done(true / false).
    func poll(_ limit: Double, _ probe: @escaping (@escaping (Bool) -> Void) -> Void, _ done: @escaping (Bool) -> Void) {
        let until = Date().addingTimeInterval(limit)
        func once() {
            probe { ok in
                if ok { done(true); return }
                if Date() >= until { done(false); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { once() }
            }
        }
        once()
    }

    // JavaScript in the page (a function body: it may await and must return a string). done(result, error).
    func js(_ body: String, _ args: [String: Any], _ done: @escaping (String?, String?) -> Void) {
        guard let wv = app?.webView else { done(nil, "there is no web view"); return }
        wv.callAsyncJavaScript(body, arguments: args, in: nil, in: .page) { r in
            switch r {
            case .success(let v): done((v as? String) ?? "\(v)", nil)
            case .failure(let e): done(nil, e.localizedDescription)
            }
        }
    }

    // ----- the end: the clipboard back as he left it, the last line, the exit code -----
    func end() {
        if finished { return }
        finished = true
        if savedClip != nil { let r = restoreClipboard(); write("clipboard-restored-at-end", r.0, r.1) }
        write("end", !failed, failed ? "exit code 1: at least one step failed" : "exit code 0: every step passed")
        exit(failed ? 1 : 0)
    }

    func abort(_ why: String) {
        if finished { return }
        finished = true
        write("timed-out", false, why)
        if savedClip != nil { let r = restoreClipboard(); write("clipboard-restored-at-end", r.0, r.1) }
        // Its own engine is stopped off the main thread (checked to be its own first, 10 s at most); the exit comes in 15 s whatever happens.
        let e = app?.engine
        let pid = app?.oursPid
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 15) { exit(4) }
        DispatchQueue.global(qos: .userInitiated).async {
            var said = "no engine of this self-test's own to stop"
            if let en = e, let p = pid {
                let own = self.isOwnEngine(p)
                if own.0 { let (c, _) = en.run(["--stop", p], timeout: 10, endOnTimeout: false); said = "the stop verb was sent for its own engine pid \(p) (" + (c == Engine.timedOut ? "not ended in 10 s" : "exit \(c)") + ")" }
                else { said = "not stopped: " + own.1 }
            }
            let after = SelfTest.servers()
            AppDelegate.onMain {
                self.write("engine-stop-before-exit", true, said, ["engine_pid": pid ?? ""])
                self.serversAfter(after)
                self.write("end", false, "exit code 4: timed out")
                exit(4)
            }
        }
    }

    // ----- a. the timing: the engine answered, then the page's own content is there -----
    func stepWaitEngine(_ done: @escaping Done) {
        poll(19.5, { answer in answer(self.app == nil || self.app?.webView != nil || self.app?.engineError != nil) }) { _ in
            guard let a = self.app else { done(false, "the app is gone", [:]); return }
            if let err = a.engineError { done(false, "the engine did not start: " + err, [:]); return }
            if a.webView == nil { done(false, "the start file (serve-only) has not answered", [:]); return }
            done(true, "the engine answered and the page is loading", [:])
        }
    }

    static let stateJS = "var rows = document.querySelectorAll('#menu-rows .menu-row').length; var n = document.getElementById('page-note'); var note = (n && !n.hidden) ? n.textContent : ''; var ready = document.documentElement.getAttribute('data-ready') === '1'; return rows + '|' + (ready ? 1 : 0) + '|' + document.querySelectorAll('#host section.page').length + '|' + note;"

    func stepContent(_ done: @escaping Done) {
        guard app?.webView != nil else { done(false, "there is no web view (the engine did not answer)", [:]); return }
        var last = ""
        poll(19.5, { answer in
            self.js(SelfTest.stateJS, [:]) { v, _ in
                let s = v ?? ""
                last = s
                let parts = s.components(separatedBy: "|")
                if parts.count >= 4 {
                    let rows = Int(parts[0]) ?? 0
                    if rows > 0 { self.markOnce("menu-built", "the side menu has its rows: the page's script ran and the engine answered /api/shell") }
                    if parts[1] == "1" { self.markOnce("page-ready", "the page set data-ready (its first page is shown): the page's own content is there"); answer(true); return }
                    if rows == 0 && !parts[3].isEmpty { answer(true); return }      // the shell itself failed: its note says why
                }
                answer(false)
            }
        }) { _ in
            let parts = last.components(separatedBy: "|")
            if parts.count >= 4 && parts[1] == "1" { done(true, "content there: \(parts[0]) menu rows, \(parts[2]) page section(s)", [:]); return }
            done(false, "the page's own content did not come; last state seen (rows|ready|sections|note): '\(last)'", [:])
        }
    }

    // ----- b. the page's facts -----
    static let factsJS = "var n = document.getElementById('page-note'); return JSON.stringify({ title: document.title, href: location.href.replace(/([?&])t=[^&]*/, '$1t=REMOVED'), host: location.hostname, rows: document.querySelectorAll('#menu-rows .menu-row').length, note: (n && !n.hidden) ? n.textContent : '', w: window.innerWidth, h: window.innerHeight });"

    func stepFacts(_ done: @escaping Done) {
        js(SelfTest.factsJS, [:]) { v, err in
            guard self.live("page-facts") else { return }
            guard let s = v, let obj = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] else { done(false, "the page's facts could not be read: " + (err ?? "no answer"), [:]); return }
            let title = obj["title"] as? String ?? ""
            let href = obj["href"] as? String ?? ""
            let host = obj["host"] as? String ?? ""
            let rows = (obj["rows"] as? NSNumber)?.intValue ?? 0
            let note = obj["note"] as? String ?? ""
            let w = (obj["w"] as? NSNumber)?.intValue ?? 0
            let h = (obj["h"] as? NSNumber)?.intValue ?? 0
            let ok = host == "127.0.0.1" && !title.isEmpty && rows > 0 && note.isEmpty
            done(ok, "title '\(title)'; address \(href) (host \(host)\(host == "127.0.0.1" ? "" : ", NOT 127.0.0.1")); \(rows) menu rows; error note: \(note.isEmpty ? "none" : "'" + note + "'"); page inside \(w) x \(h)",
                 ["title": title, "href": href, "menu_rows": rows, "error_note": note, "inner_width": w, "inner_height": h])
        }
    }

    // ----- c. the menu's own items and keys -----
    func stepMenuKeys(_ done: @escaping Done) {
        guard let main = NSApp.mainMenu else { done(false, "there is no main menu", [:]); return }
        func find(_ sel: Selector) -> NSMenuItem? {
            for top in main.items { if let sub = top.submenu { for it in sub.items where it.action == sel { return it } } }
            return nil
        }
        let want: [(String, Selector, String, String)] = [
            ("Select All", #selector(NSText.selectAll(_:)), "a", "Edit"), ("Copy", #selector(NSText.copy(_:)), "c", "Edit"),
            ("Paste", #selector(NSText.paste(_:)), "v", "Edit"), ("Quit", #selector(NSApplication.terminate(_:)), "q", "")]
        var said: [String] = []
        var ok = true
        for (name, sel, key, menuTitle) in want {
            guard let it = find(sel) else { ok = false; said.append("\(name): NOT in the menu"); continue }
            let cmd = it.keyEquivalentModifierMask.contains(.command)
            let inMenu = it.menu?.title ?? ""
            if it.keyEquivalent != key || !cmd || inMenu != menuTitle { ok = false }
            said.append("\(name): '\(it.title)' in the \(inMenu.isEmpty ? "app" : inMenu) menu, key '\(it.keyEquivalent)'" + (cmd ? " with Command" : " WITHOUT Command"))
        }
        done(ok, said.joined(separator: "; ") + ". With the edit-keys step and the quit step this shows what Cmd+A / Cmd+C / Cmd+V / Cmd+Q do once pressed; the physical key press itself is the one thing NOT exercised", [:])
    }

    // ----- c. the edit keys' own actions, through the responder chain, into a test text box -----
    func stepEditKeys(_ done: @escaping Done) {
        guard let a = app, let wv = a.webView else { done(false, "there is no web view", [:]); return }
        let known = "ClipStudioSelfTest-keys-\(Int(Date().timeIntervalSince1970))"
        saveClipboard { saved in
            guard self.live("edit-keys") else { return }
            guard let savedSaid = saved else { done(false, "the clipboard could not be saved first, so nothing was copied: " + self.clipNote, [:]); return }
            let where0 = "app active \(NSApp.isActive), window key \(a.window.isKeyWindow)"
            self.editPass(nil, known, wv, "edit-keys") { ok1, said1 in
                guard self.live("edit-keys") else { return }
                if ok1 {
                    self.removeTestBox()
                    done(true, "clipboard first: \(savedSaid). Sent with target nil (the way the menu's key equivalents send them, through the responder chain): \(said1); \(where0). NOT exercised: the physical key press", [:])
                    return
                }
                self.editPass(wv, known, wv, "edit-keys") { ok2, said2 in
                    guard self.live("edit-keys") else { return }
                    self.removeTestBox()
                    done(false, "clipboard first: \(savedSaid). With target nil (the keys' own way) it FAILED: \(said1); \(where0). Sent straight to the web view instead it " + (ok2 ? "worked" : "failed too") + ": \(said2)", [:])
                }
            }
        }
    }

    func removeTestBox() { js("var i = document.getElementById('cs-selftest-input'); if (i) { i.remove(); } return 'removed';", [:]) { _, _ in } }

    // One run of Select All, Copy, (the box emptied), Paste. target nil is the way a key equivalent sends them; the web view is the fallback target.
    func editPass(_ target: AnyObject?, _ known: String, _ wv: WKWebView, _ name: String, _ finish: @escaping (Bool, String) -> Void) {
        let pb = NSPasteboard.general
        let first = app?.window.makeFirstResponder(wv) ?? false
        js("var old = document.getElementById('cs-selftest-input'); if (old) { old.remove(); } var i = document.createElement('input'); i.id = 'cs-selftest-input'; i.type = 'text'; i.value = v; i.style.position = 'fixed'; i.style.left = '8px'; i.style.top = '8px'; i.style.zIndex = '99999'; i.style.width = '320px'; document.body.appendChild(i); i.focus(); return document.activeElement === i ? 'focused' : 'not focused';", ["v": known]) { focus, ferr in
            guard self.live(name) else { return }
            _ = pb.clearContents()
            let a1 = NSApp.sendAction(#selector(NSText.selectAll(_:)), to: target, from: nil)
            self.after(0.3) {
                guard self.live(name) else { return }
                self.js("var i = document.getElementById('cs-selftest-input'); return i ? (i.selectionStart + '-' + i.selectionEnd + ' of ' + i.value.length) : 'no box';", [:]) { sel, _ in
                    guard self.live(name) else { return }
                    let a2 = NSApp.sendAction(#selector(NSText.copy(_:)), to: target, from: nil)
                    self.poll(3, { answer in answer(pb.string(forType: .string) == known) }) { copied in
                        guard self.live(name) else { return }
                        let got = pb.string(forType: .string) ?? "(nothing)"
                        self.js("var i = document.getElementById('cs-selftest-input'); if (!i) { return 'no box'; } i.value = ''; i.focus(); return 'emptied';", [:]) { _, _ in
                            guard self.live(name) else { return }
                            let a3 = NSApp.sendAction(#selector(NSText.paste(_:)), to: target, from: nil)
                            var field = ""
                            self.poll(3, { answer in
                                self.js("var i = document.getElementById('cs-selftest-input'); return i ? i.value : 'no box';", [:]) { v, _ in field = v ?? ""; answer(field == known) }
                            }) { pasted in
                                guard self.live(name) else { return }
                                let said = "web view first responder \(first), box \(focus ?? ("not made: " + (ferr ?? "?"))); selectAll: sent \(a1), selection \(sel ?? "?"); copy: sent \(a2), the Mac clipboard then held '\(got)'"
                                    + (copied ? " (the known text)" : " (NOT the known text)") + "; box emptied; paste: sent \(a3), the box then held '\(field)'" + (pasted ? " (the known text)" : " (NOT the known text)")
                                finish(copied && pasted, said)
                            }
                        }
                    }
                }
            }
        }
    }

    // ----- the clipboard: saved before the first copy, put back after the last -----
    // macOS 15.4 and later have a per-app clipboard setting (NSPasteboard accessBehavior; asked by name, so this compiles on any SDK): 1 = ask, 3 = never.
    // With either, his clipboard is not read (a question would wait for a click) and so is not touched either.
    static func clipboardSetting() -> Int? {
        let pb = NSPasteboard.general
        if pb.responds(to: NSSelectorFromString("accessBehavior")), let n = pb.value(forKey: "accessBehavior") as? NSNumber { return n.intValue }
        return nil
    }

    func saveClipboard(_ then: @escaping (String?) -> Void) {
        if savedClip != nil { then("already saved"); return }
        let setting = SelfTest.clipboardSetting()
        let settingSaid = setting.map { "macOS's clipboard setting for this app: \($0) (0 default, 1 ask, 2 always allow, 3 never)" } ?? "no clipboard setting on this macOS"
        if let s = setting, s == 1 || s == 3 { clipNote = settingSaid + ": not read, not touched"; then(nil); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let pb = NSPasteboard.general
            var all: [[(NSPasteboard.PasteboardType, Data)]] = []
            var noData = 0
            for item in pb.pasteboardItems ?? [] {
                var pairs: [(NSPasteboard.PasteboardType, Data)] = []
                for t in item.types { if let d = item.data(forType: t) { pairs.append((t, d)) } else { noData += 1 } }
                all.append(pairs)
            }
            DispatchQueue.main.async {
                if self.finished { return }
                self.savedClip = all
                let types = all.reduce(0) { $0 + $1.count }
                then("saved \(all.count) item(s) with \(types) type(s) as bytes" + (noData > 0 ? ", \(noData) type(s) gave no bytes and cannot be put back" : "") + "; " + settingSaid)
            }
        }
    }

    func restoreClipboard() -> (Bool, String) {
        guard let saved = savedClip else { return (true, "nothing to put back: the clipboard was never saved, so it was never touched") }
        savedClip = nil
        let pb = NSPasteboard.general
        _ = pb.clearContents()
        var items: [NSPasteboardItem] = []
        for pairs in saved where !pairs.isEmpty {
            let it = NSPasteboardItem()
            for (t, d) in pairs { _ = it.setData(d, forType: t) }
            items.append(it)
        }
        let wrote = items.isEmpty ? true : pb.writeObjects(items)
        let back = pb.pasteboardItems ?? []
        var same = wrote && back.count == items.count
        var added = 0
        if same {
            for (i, it) in items.enumerated() {
                let have = back[i].types
                for t in it.types where !have.contains(t) || back[i].data(forType: t) != it.data(forType: t) { same = false }
                added += max(0, have.count - it.types.count)
            }
        }
        let savedTypes = saved.reduce(0) { $0 + $1.count }
        return (same, "put back \(items.count) of \(saved.count) saved item(s) (\(savedTypes) type(s)); read back \(back.count) item(s): " + (same ? "every saved type is there with the same bytes" : "NOT the same as saved") + (added > 0 ? " (macOS added \(added) type(s) of its own)" : ""))
    }

    // ----- d. the page's own copy paths: the browser's clipboard, then the Post page's fallback -----
    var apiWorked = false

    func stepPageCopyApi(_ done: @escaping Done) {
        guard app?.webView != nil else { done(false, "there is no web view", [:]); return }
        guard savedClip != nil else { done(false, "not tried: the clipboard was not saved first, so it is not touched", [:]); return }
        let known = "ClipStudioSelfTest-api-\(Int(Date().timeIntervalSince1970))"
        let pb = NSPasteboard.general
        _ = pb.clearContents()
        js("if (!navigator.clipboard || !navigator.clipboard.writeText) { return 'missing: navigator.clipboard.writeText is not there'; } try { await Promise.race([navigator.clipboard.writeText(v), new Promise(function (res, rej) { setTimeout(function () { rej(new Error('no answer in 5 s')); }, 5000); })]); return 'resolved'; } catch (e) { return 'rejected: ' + (e && e.name ? e.name : 'Error') + ': ' + (e && e.message ? e.message : String(e)); }", ["v": known]) { said, err in
            guard self.live("page-copy-api") else { return }
            self.poll(2, { answer in answer(pb.string(forType: .string) == known) }) { onClip in
                guard self.live("page-copy-api") else { return }
                let s = said ?? ("the call itself failed: " + (err ?? "?"))
                self.apiWorked = s == "resolved" && onClip
                // A refusal is a fact about WebKit with no click, not a fault here: the page then uses its fallback (next step). A "resolved" that put
                // nothing on the clipboard is a fault.
                let ok = self.apiWorked || s.hasPrefix("rejected") || s.hasPrefix("missing")
                done(ok, "navigator.clipboard.writeText answered: \(s); the Mac clipboard " + (onClip ? "holds the text" : "does NOT hold the text") + " (no click was made: WebKit may refuse a write without one)", ["answer": s])
            }
        }
    }

    // The Post page's copyText fallback, done the same way (copyText itself is inside the page's closure and cannot be called from outside).
    func stepPageCopyFallback(_ done: @escaping Done) {
        guard app?.webView != nil else { done(false, "there is no web view", [:]); return }
        guard savedClip != nil else { done(false, "not tried: the clipboard was not saved first, so it is not touched", [:]); return }
        let known = "ClipStudioSelfTest-fallback-\(Int(Date().timeIntervalSince1970))"
        let pb = NSPasteboard.general
        _ = pb.clearContents()
        js("var ta = document.createElement('textarea'); ta.setAttribute('aria-hidden', 'true'); ta.setAttribute('readonly', 'readonly'); ta.value = v; document.body.appendChild(ta); ta.select(); var ok = false; try { ok = document.execCommand('copy'); } catch (x) { ok = false; } document.body.removeChild(ta); return ok ? 'fallback' : 'none';", ["v": known]) { said, err in
            guard self.live("page-copy-fallback") else { return }
            self.poll(2, { answer in answer(pb.string(forType: .string) == known) }) { onClip in
                guard self.live("page-copy-fallback") else { return }
                let s = said ?? ("the call itself failed: " + (err ?? "?"))
                done(onClip || self.apiWorked, "execCommand('copy') from a selected textarea answered '\(s)'; the Mac clipboard " + (onClip ? "holds the text" : "does NOT hold the text")
                     + "; the page's copy caption works with no click: " + ((onClip || self.apiWorked) ? "yes" : "NO (neither path put the text on the clipboard)"), ["answer": s])
            }
        }
    }

    func stepClipboardRestore(_ done: @escaping Done) {
        let r = restoreClipboard()
        done(r.0, r.1, [:])
    }

    // ----- e. the icon as files, and the facts behind it -----
    static func render(_ image: NSImage, _ px: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: px, height: px)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .copy, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    func savePNG(_ data: Data?, _ name: String) -> (Bool, String) {
        let path = folder + "/" + name
        guard let d = data else { return (false, "\(name) could not be drawn") }
        do { try d.write(to: URL(fileURLWithPath: path)); return (true, "wrote \(path) (\(d.count) bytes)") } catch { return (false, "could not write \(path): \(error.localizedDescription)") }
    }

    func stepIcon(_ done: @escaping Done) {
        var said: [String] = []
        var ok = true
        let b = Bundle.main
        let iconName = (b.object(forInfoDictionaryKey: "CFBundleIconFile") as? String) ?? ""
        said.append("CFBundleIconFile '\(iconName)'")
        let icns = iconName.isEmpty ? "" : (b.resourcePath ?? "") + "/" + (iconName.hasSuffix(".icns") ? iconName : iconName + ".icns")
        if !icns.isEmpty && FileManager.default.fileExists(atPath: icns) {
            let bytes = ((try? FileManager.default.attributesOfItem(atPath: icns))?[.size] as? NSNumber)?.intValue ?? -1
            let reps = (NSImage(contentsOfFile: icns)?.representations ?? []).map { "\($0.pixelsWide)x\($0.pixelsHigh)" }
            said.append("Resources/\((icns as NSString).lastPathComponent) is there, \(bytes) bytes, pictures inside: \(reps.joined(separator: " "))")
        } else { ok = false; said.append("no .icns for it in Resources") }
        if let img = NSApp.applicationIconImage {
            for px in [128, 512] { let r = savePNG(SelfTest.render(img, px), "selftest-appicon-\(px).png"); if !r.0 { ok = false }; said.append("the app's icon (NSApp.applicationIconImage) at \(px): " + r.1) }
        } else { ok = false; said.append("NSApp.applicationIconImage is empty") }
        let r = savePNG(SelfTest.render(NSWorkspace.shared.icon(forFile: b.bundlePath), 512), "selftest-bundleicon-512.png")
        if !r.0 { ok = false }
        said.append("the bundle's icon as Finder and the Dock read it (NSWorkspace icon(forFile:)) at 512: " + r.1)
        done(ok, said.joined(separator: "; ") + ". Whether the picture is the right one needs eyes: open the PNGs", [:])
    }

    func stepIdentity(_ done: @escaping Done) {
        let ra = NSRunningApplication.current
        let regular = ra.activationPolicy == .regular
        let menus = (NSApp.mainMenu?.items ?? []).map { it -> String in let t = it.submenu?.title ?? it.title; return t.isEmpty ? "(the app menu, shown as the app's name)" : t }
        let name = ra.localizedName ?? ""
        done(regular && name == "Clip Studio", "name '\(name)', id '\(ra.bundleIdentifier ?? "")', activation policy " + (regular ? "regular (it has a Dock tile)" : "NOT regular (\(ra.activationPolicy.rawValue))") + "; top menus: " + menus.joined(separator: ", "), [:])
    }

    // ----- f. a picture of the page, with no screen-recording permission -----
    func stepWindowPicture(_ done: @escaping Done) {
        guard let a = app else { done(false, "the app is gone", [:]); return }
        let f = a.window.frame
        let vf = a.window.screen?.visibleFrame ?? NSRect.zero
        let frames = "window frame at \(Int(f.origin.x)),\(Int(f.origin.y)) size \(Int(f.width)) x \(Int(f.height)) points; the screen's visible frame at \(Int(vf.origin.x)),\(Int(vf.origin.y)) size \(Int(vf.width)) x \(Int(vf.height)); scale \(a.window.backingScaleFactor)"
        guard let wv = a.webView else { done(false, frames + "; no web view to picture", [:]); return }
        wv.takeSnapshot(with: nil) { image, error in
            guard self.live("window-picture") else { return }
            guard let img = image, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else {
                done(false, frames + "; takeSnapshot gave no picture: " + (error?.localizedDescription ?? "no reason given"), [:]); return
            }
            let r = self.savePNG(rep.representation(using: .png, properties: [:]), "selftest-window.png")
            done(r.0, frames + "; " + r.1 + " (\(rep.pixelsWide) x \(rep.pixelsHigh) pixels: the page only, no title bar)", [:])
        }
    }

    // ----- f2. (M22, only with CLIPSTUDIO_SELFTEST_ENGINE=1) the engine stops under the page: its own engine, checked to be its own first, is stopped on
    // purpose by its pid with the engine watch on; the cover "Clip Studio's engine has stopped." with its two buttons must come. The quit after it finds
    // the engine already gone and still ends with 0.
    func stepEngineStop(_ done: @escaping Done) {
        guard let a = app, let e = a.engine, let pid = a.oursPid else { done(false, "there is no engine of this self-test's own to stop", [:]); return }
        write("engine-stop-check", true, "checking that engine pid \(pid) is this self-test's own before stopping it on purpose", ["engine_pid": pid])
        DispatchQueue.global(qos: .userInitiated).async {
            let own = self.isOwnEngine(pid)
            if !own.0 {
                AppDelegate.onMain { if self.live("engine-stop") { done(false, "not stopped: " + own.1, ["engine_pid": pid]) } }
                return
            }
            AppDelegate.onMain {
                self.write("engine-stop-sent", true, "the start file's stop verb is sent for engine pid \(pid) (10 s limit), with the engine watch on", ["engine_pid": pid])
                a.startEngineWatch()
            }
            let (c, _) = e.run(["--stop", pid], timeout: 10, endOnTimeout: false)
            AppDelegate.onMain {
                guard self.live("engine-stop") else { return }
                a.engineTick()      // the first look at once, not 5 seconds later
                self.poll(15, { answer in answer(a.engineStoppedShown && !a.cover.isHidden) }) { shown in
                    guard self.live("engine-stop") else { return }
                    let buttons = "'\(a.againButton?.title ?? "")' (shown \(!(a.againButton?.isHidden ?? true))) and '\(a.quitButton?.title ?? "")' (shown \(!(a.quitButton?.isHidden ?? true)))"
                    let said = "the stop verb " + (c == Engine.timedOut ? "had not ended after 10 s" : "ended (exit \(c))") + "; the cover " + (shown ? "shows '\(a.label.stringValue)' with the buttons " + buttons : "did NOT come within 15 s")
                    done(shown && a.label.stringValue == "Clip Studio's engine has stopped.", said, ["engine_pid": pid])
                }
            }
        }
    }

    // ----- g. quit the way Cmd+Q does: the Quit item performed through its own menu -----
    func stepQuit(_ done: @escaping Done) {
        var found: (NSMenu, Int)? = nil
        for top in NSApp.mainMenu?.items ?? [] {
            guard let sub = top.submenu else { continue }
            for (i, it) in sub.items.enumerated() where it.action == #selector(NSApplication.terminate(_:)) { found = (sub, i); break }
            if found != nil { break }
        }
        guard let f = found, let item = f.0.item(at: f.1) else { done(false, "there is no Quit item in the menu", [:]); end(); return }
        done(true, "the Quit item '\(item.title)' (key '\(item.keyEquivalent)') is performed through its own menu (NSMenu performActionForItem), the path Cmd+Q takes once the key is matched; the lines below are written by the quit rule itself", [:])
        // From the run loop, as a key press arrives, not from inside a GCD main-queue block (run 1: inside one, the quit's nested run loop starved
        // GCD's main queue and the app hung).
        AppDelegate.onMain { f.0.performActionForItem(at: f.1) }
    }
}

let startedAt = Date()
let startTest = SelfTest.fromEnvironment(mainAt: startedAt)     // nil on every normal start (CLIPSTUDIO_SELFTEST unset)
let app = NSApplication.shared
let delegate = AppDelegate()
if let st = startTest { st.app = delegate; delegate.selfTest = st }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
