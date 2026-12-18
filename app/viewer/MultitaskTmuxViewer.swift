// MultitaskTmux Viewer: the native shell of the file viewer (view.py). One process, one floating panel per file,
// each a WKWebView on the local viewer page. It only obeys the viewer server: it keeps one request open on
// /api/shell and shows, moves, hides or closes panels to match the list it gets back. No Dock icon, never active:
// a panel floats over the Terminal window (full-screen Space included) and takes the keyboard only when clicked.
//   MultitaskTmuxViewer --state <state/view folder>     (started by view.py; reads server.json there)
// MT_VIEWER_SNAPSHOT=<file.png>: writes a picture of the first page 4 s after it loaded (checks, never in normal use).
import AppKit
import WebKit

struct PanelSpec: Decodable { let id: String; let url: String; let frame: [Double]?; let visible: Bool; let title: String? }
struct Shell: Decodable { let seq: Int; let quit: Bool; let panels: [PanelSpec] }
struct ServerInfo: Decodable { let port: Int; let token: String }

final class FloatPanel: NSPanel {
    override var canBecomeKey: Bool { true }      // a click in the feedback box lets the owner type there
    override var canBecomeMain: Bool { false }
}

final class Viewer: NSObject, NSWindowDelegate, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler, WKDownloadDelegate {
    let id: String
    let panel: FloatPanel
    let web: WKWebView
    let origin: String
    weak var owner: AppDelegate?
    var visible = false
    var asked: [Double]? = nil          // the frame last asked for: the owner's own moves are kept until it changes
    var saving: [ObjectIdentifier: URL] = [:]

    init(spec: PanelSpec, owner: AppDelegate) {
        id = spec.id
        self.owner = owner
        let u = URL(string: spec.url)
        origin = "\(u?.scheme ?? "http")://\(u?.host ?? "127.0.0.1"):\(u?.port ?? 80)"
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .nonPersistent()               // nothing is kept between runs
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: conf)
        panel = FloatPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                           styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .utilityWindow],
                           backing: .buffered, defer: true)
        super.init()
        conf.userContentController.add(self, name: "mt")
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false                         // this app is never the active one
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]   // on every desktop, a full-screen Terminal included: this app never becomes active, so "move to the active space" never happened and the panel stayed on the desktop it was made on
        panel.isRestorable = false
        panel.minSize = NSSize(width: 360, height: 300)
        panel.title = spec.title ?? "Viewer"
        panel.delegate = self
        panel.contentView = web
        web.uiDelegate = self
        web.navigationDelegate = self
        if let u = u { web.load(URLRequest(url: u)) }
    }

    var wanted = false                  // what the board asks for; shown only while the terminal is what the owner looks at
    var wantedFrame: [Double]? = nil

    func apply(_ spec: PanelSpec) {
        if let t = spec.title, t != panel.title { panel.title = t }
        wanted = spec.visible
        wantedFrame = spec.frame
        refresh()
    }

    func refresh() {                    // the panel is on every desktop: it must leave with the terminal, and come back with it
        let show = wanted && (owner?.terminalInView ?? true)
        if show {
            if !visible || wantedFrame != asked { place(wantedFrame) }
            if !visible { panel.orderFrontRegardless() }      // in front, without making this app active
        } else if visible {
            panel.orderOut(nil)                                 // hidden with its page alive: scroll and draft stay
        }
        if visible != show {
            visible = show
            web.evaluateJavaScript("window.mtVisible&&window.mtVisible(\(visible))", completionHandler: nil)
        }
    }

    func place(_ f: [Double]?) {           // f = x, y, w, h from the top-left corner of the main screen
        asked = f
        let top = NSScreen.screens.first?.frame.height ?? 900
        if let f = f, f.count == 4 {
            panel.setFrame(NSRect(x: f[0], y: Double(top) - f[1] - f[3], width: f[2], height: f[3]), display: true)
        } else {
            let s = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let w = min(1100, s.width), h = min(900, s.height)
            panel.setFrame(NSRect(x: s.midX - w / 2, y: s.midY - h / 2, width: w, height: h), display: true)
        }
    }

    func dispose() {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "mt")
        web.navigationDelegate = nil
        web.uiDelegate = nil
        panel.delegate = nil
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    // the owner closed it (title bar, or the page's ✕ Close): the server is told, the tab keeps no viewer
    func windowWillClose(_ notification: Notification) { owner?.closedByOwner(self) }
    func webViewDidClose(_ webView: WKWebView) { panel.close() }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let what = message.body as? String else { return }   // never the previewed page
        if what == "close" { panel.close() }
    }

    func sameOrigin(_ u: URL?) -> Bool {
        guard let u = u else { return false }
        return "\(u.scheme ?? "")://\(u.host ?? ""):\(u.port ?? 80)" == origin
    }
    func outside(_ u: URL?) {              // a link of a document: the default browser, not this panel
        if let u = u, u.scheme == "http" || u.scheme == "https" || u.scheme == "mailto" { NSWorkspace.shared.open(u) }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.sourceFrame.isMainFrame { outside(navigationAction.request.url) }
        return nil
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        if navigationAction.targetFrame?.isMainFrame == true && !sameOrigin(navigationAction.request.url) {
            if navigationAction.sourceFrame.isMainFrame { outside(navigationAction.request.url) }
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disp = (navigationResponse.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        decisionHandler(disp.hasPrefix("attachment") || !navigationResponse.canShowMIMEType ? .download : .allow)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let name = (suggestedFilename as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var to = dir.appendingPathComponent(name), n = 2
        while FileManager.default.fileExists(atPath: to.path) {      // "Save a copy" never replaces a file
            to = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"); n += 1
        }
        saving[ObjectIdentifier(download)] = to
        completionHandler(to)
    }
    func downloadDidFinish(_ download: WKDownload) {
        if let to = saving.removeValue(forKey: ObjectIdentifier(download)) { NSWorkspace.shared.activateFileViewerSelecting([to]) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let out = ProcessInfo.processInfo.environment["MT_VIEWER_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            webView.takeSnapshot(with: nil) { image, _ in
                if let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: out))
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var state = ""
    var viewers: [String: Viewer] = [:]
    var seq = -1
    var failures = 0
    let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]          // the local server, never through a proxy
        c.timeoutIntervalForRequest = 45
        return URLSession(configuration: c)
    }()

    var terminalInView = true

    // The terminal is "in view" when it is the app in use and one of its windows is on the desktop shown now.
    // Typing in a panel keeps the terminal the app in use (the panels never activate this app), so they stay.
    func lookForTerminal() {
        let terms: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "dev.warp.Warp-Stable"]
        var seen = false
        if let front = NSWorkspace.shared.frontmostApplication, let b = front.bundleIdentifier, terms.contains(b) {
            let pid = front.processIdentifier
            if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
                seen = list.contains { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
            } else { seen = true }
        }
        if seen != terminalInView {
            terminalInView = seen
            for v in viewers.values { v.refresh() }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                self.lookForTerminal()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.lookForTerminal() }   // after the desktop slide
            }
        }
        lookForTerminal()
        poll()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }   // the server decides

    func info() -> ServerInfo? {
        guard let d = FileManager.default.contents(atPath: state + "/server.json") else { return nil }
        return try? JSONDecoder().decode(ServerInfo.self, from: d)
    }

    func poll() {
        guard let i = info(), let url = URL(string: "http://127.0.0.1:\(i.port)/api/shell?t=\(i.token)&seq=\(seq)&app=\(getpid())") else { failed(); return }
        session.dataTask(with: URLRequest(url: url)) { data, response, _ in
            DispatchQueue.main.async {
                if (response as? HTTPURLResponse)?.statusCode == 200, let data = data, let shell = try? JSONDecoder().decode(Shell.self, from: data) {
                    self.failures = 0
                    self.apply(shell)
                    if shell.quit { NSApp.terminate(nil) } else { self.poll() }
                } else { self.failed() }
            }
        }.resume()
    }

    func failed() {                      // the server is gone (it ends by itself): so does this
        failures += 1
        if failures >= 4 { NSApp.terminate(nil); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.poll() }
    }

    func apply(_ shell: Shell) {
        seq = shell.seq
        let wanted = Set(shell.panels.map { $0.id })
        for (id, v) in viewers where !wanted.contains(id) {
            viewers[id] = nil
            v.dispose()
        }
        for spec in shell.panels {
            if viewers[spec.id] == nil { viewers[spec.id] = Viewer(spec: spec, owner: self) }
            viewers[spec.id]?.apply(spec)
        }
    }

    func closedByOwner(_ v: Viewer) {
        guard viewers[v.id] === v else { return }
        viewers[v.id] = nil
        DispatchQueue.main.async { v.dispose() }
        guard let i = info(), let url = URL(string: "http://127.0.0.1:\(i.port)/api/shell/\(v.id)") else { return }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue(i.token, forHTTPHeaderField: "X-MT-Token")
        r.setValue("http://127.0.0.1:\(i.port)", forHTTPHeaderField: "Origin")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = "{\"closed\": true}".data(using: .utf8)
        session.dataTask(with: r).resume()
    }
}

@main
enum Main {
    static func main() {
        let a = CommandLine.arguments
        guard let k = a.firstIndex(of: "--state"), k + 1 < a.count else {
            print("usage: MultitaskTmuxViewer --state <state/view folder>   (started by view.py)")
            exit(2)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        delegate.state = a[k + 1]
        app.delegate = delegate
        app.setActivationPolicy(.accessory)        // no Dock icon, never in the app switcher
        withExtendedLifetime(delegate) { app.run() }
    }
}
