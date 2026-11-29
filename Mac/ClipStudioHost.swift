// Clip Studio's own window on a Mac (road B of piece M18): one small app that shows Clip Studio's page in a WebKit view of its own, so the Dock shows
// Clip Studio's name and icon, there are no browser bars and no Terminal window. Make-ClipStudioApp.command compiles it ON the Mac, only when the
// Command Line Tools are already there (it never installs them):
//     swiftc -O -target <arm64|x86_64>-apple-macos11.0 -framework Cocoa -framework WebKit -o "Clip Studio.app/Contents/MacOS/Clip Studio" ClipStudioHost.swift
// and then signs the bundle ad hoc (codesign -s -): no developer account.
// The engine (the PowerShell web server) is started and stopped through Start-ClipStudioWeb.command in the Clip Studio folder (--serve-only, --jobs,
// --stop, --stop-when-idle), so the start and the quit rule live in that one file for every road. The folder is read from Resources/clone-path.
// Oldest macOS: 11.0 (callAsyncJavaScript and WKContentWorld are the newest calls used; both are macOS 11.0).
// UNTESTED: written on the PC (11-29) from Apple's documented API; never compiled. ASCII-only source.

import Cocoa
import WebKit

// ---------- the engine, through Start-ClipStudioWeb.command ----------
struct Engine {
    let folder: String

    // Runs the start file with these arguments, hidden (no Terminal), and returns its exit code and the lines it printed.
    func run(_ args: [String]) -> (Int32, [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = [folder + "/Start-ClipStudioWeb.command"] + args
        p.currentDirectoryURL = URL(fileURLWithPath: folder)
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (127, ["ERROR Clip Studio could not run its start file: \(error.localizedDescription)"]) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        return (p.terminationStatus, text.split(separator: "\n").map(String.init))
    }

    static func value(_ lines: [String], _ key: String) -> String? {
        for l in lines where l.hasPrefix(key + " ") { return String(l.dropFirst(key.count + 1)) }
        return nil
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

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)

        let resources = Bundle.main.resourcePath ?? ""
        let folder = ((try? String(contentsOfFile: resources + "/clone-path", encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fm = FileManager.default
        if folder.isEmpty || !fm.fileExists(atPath: folder + "/Start-ClipStudioWeb.command") || !fm.fileExists(atPath: folder + "/Serve-ClipStudio.ps1") {
            say("Clip Studio's folder has moved. Run Make-ClipStudioApp.command again from the new place.")
            return
        }
        let e = Engine(folder: folder)
        engine = e
        say("Starting Clip Studio...")
        DispatchQueue.global(qos: .userInitiated).async {
            let (code, lines) = e.run(["--serve-only"])
            DispatchQueue.main.async { self.engineAnswered(code, lines) }
        }
    }

    func engineAnswered(_ code: Int32, _ lines: [String]) {
        if let ours = Engine.value(lines, "OURS") { oursPid = ours }
        guard code == 0, let u = Engine.value(lines, "URL"), let url = URL(string: u), url.host == "127.0.0.1", let port = url.port else {
            say(Engine.value(lines, "ERROR") ?? "Clip Studio's web server did not start.")
            return
        }
        baseURL = URL(string: "http://127.0.0.1:\(port)/")
        if quitting { return }
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []          // a clip plays when the page says play, as in a browser
        config.preferences.javaScriptCanOpenWindowsAutomatically = true // window.open reaches createWebViewWith below (sent to the default browser)
        let wv = WKWebView(frame: window.contentView!.bounds, configuration: config)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = false
        window.contentView!.addSubview(wv)
        label.isHidden = true
        webView = wv
        wv.load(URLRequest(url: url))
    }

    // One plain line in the middle of the window: "Starting Clip Studio..." or what went wrong and what to do.
    func say(_ text: String) {
        label.stringValue = text
        label.isHidden = false
        webView?.isHidden = true
    }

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
        window.setFrameAutosaveName("ClipStudioMainWindow")     // after center(): a frame he chose before wins
        label = NSTextField(labelWithString: "")
        label.alignment = .center
        label.font = NSFont.systemFont(ofSize: 15)
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.frame = NSRect(x: 40, y: size.height / 2 - 40, width: size.width - 80, height: 80)
        label.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        window.contentView!.addSubview(label)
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

    // ----- the quit rule (the same on every road): never stop a job silently -----
    // Not our engine (it was running before this app opened): quit, leaving it as it was. Ours with no job running: stop it, quit.
    // Ours with a job running: ask. "Keep working and quit when done": the window goes, and Start-ClipStudioWeb.command --stop-when-idle leaves a
    // small watcher that asks the engine every 5 seconds and stops it once no job runs. "Stop it and quit": the page itself sends its own Cancel for
    // each running job (POST /api/jobs/cancel with the page's form token: the same request its Cancel button sends), then the engine is stopped.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let e = engine, let pid = oursPid else { return .terminateNow }
        quitting = true
        DispatchQueue.global(qos: .userInitiated).async {
            let (code, lines) = e.run(["--jobs", pid])
            let running = lines.filter { $0.hasPrefix("JOB ") }
            DispatchQueue.main.async {
                if code != 0 || running.isEmpty {
                    self.inBackground({ _ = e.run(["--stop", pid]) }) { NSApp.reply(toApplicationShouldTerminate: true) }
                    return
                }
                let a = NSAlert()
                a.messageText = Engine.value(lines, "WORDS") ?? "Clip Studio is still working."
                a.addButton(withTitle: "Keep working and quit when done")
                a.addButton(withTitle: "Stop it and quit")
                a.addButton(withTitle: "Cancel")
                switch a.runModal() {
                case .alertFirstButtonReturn:
                    self.inBackground({ _ = e.run(["--stop-when-idle", pid]) }) { NSApp.reply(toApplicationShouldTerminate: true) }
                case .alertSecondButtonReturn:
                    let ids = running.map { l -> String in let parts = l.split(separator: " ", maxSplits: 2); return parts.count == 3 ? String(parts[2]) : "" }.filter { !$0.isEmpty }
                    self.cancelInPage(ids) {
                        self.inBackground({
                            for _ in 0..<30 {                                   // up to 15 seconds for the jobs to end after their Cancel
                                let (c, l) = e.run(["--jobs", pid])
                                if c != 0 || !l.contains(where: { $0.hasPrefix("JOB ") }) { break }
                                Thread.sleep(forTimeInterval: 0.5)
                            }
                            _ = e.run(["--stop", pid])
                        }) { NSApp.reply(toApplicationShouldTerminate: true) }
                    }
                default:
                    self.quitting = false
                    NSApp.reply(toApplicationShouldTerminate: false)
                }
            }
        }
        return .terminateLater
    }

    func inBackground(_ work: @escaping () -> Void, then: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { work(); DispatchQueue.main.async { then() } }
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
        if let u = navigationAction.request.url, u.scheme == "http" || u.scheme == "https" || u.scheme == "mailto" { NSWorkspace.shared.open(u) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // Nothing in the pages downloads a file (Web\pages read 11-29): a reply the view cannot show is not shown, rather than replacing the page.
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // window.open and target=_blank: an outside address (the TikTok upload page) opens in the default browser; one of Clip Studio's own loads here.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url {
            if isInside(u) { webView.load(URLRequest(url: u)) } else if u.scheme == "http" || u.scheme == "https" { NSWorkspace.shared.open(u) }
        }
        return nil
    }

    // JavaScript alert / confirm / prompt: without these a page's confirm() would silently answer no.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK")
        a.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        a.beginSheetModal(for: window) { r in completionHandler(r == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = NSAlert(); a.messageText = prompt; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24)); field.stringValue = defaultText ?? ""
        a.accessoryView = field
        a.beginSheetModal(for: window) { r in completionHandler(r == .alertFirstButtonReturn ? field.stringValue : nil) }
    }

    // <input type="file"> (the Brand page's "Choose a logo"): the Mac's own Open panel.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = parameters.allowsMultipleSelection
        p.canChooseDirectories = parameters.allowsDirectories
        p.canChooseFiles = true
        p.beginSheetModal(for: window) { r in completionHandler(r == .OK ? p.urls : nil) }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
