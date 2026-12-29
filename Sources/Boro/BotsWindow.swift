// MARK: feat/bots
// The Bots window: the big place to work with your bots (chats, routines, files, settings),
// inside Boro. It shows the server's own screens in a web view, so there is one app to install
// and nothing to open in a browser.
//
//  * While it is open Boro has a Dock icon and a menu bar, like Settings.
//  * Pages of the server stay in the window. Links to anywhere else open in your browser, where
//    you are already signed in to things.
//  * The server's API keys page can hand Boro one key for the notch (BotsAPI.swift). Only that
//    page, on the server's own address, is listened to.

import AppKit
import SwiftUI
import WebKit
import Observation

@Observable @MainActor
final class BotsWindowStatus {
    enum Phase: Equatable { case loading, starting, offline, ready }
    var phase: Phase = .loading
    /// Why the server is not there, when Boro knows.
    var problem: String?
}

@MainActor
final class BotsWindowController: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
    static let shared = BotsWindowController()
    static let handlerName = "boroShell"

    let status = BotsWindowStatus()
    private var window: NSWindow?
    private var web: WKWebView?
    private var cover: NSView?
    private var popups: [NSWindow] = []
    private var titleWatch: NSKeyValueObservation?
    private var openWork: Task<Void, Never>?
    private var unloadWork: Task<Void, Never>?
    /// The address the pages on show came from; a change of server starts again from its first page.
    private var shownOrigin: String?
    private var saved: [ObjectIdentifier: URL] = [:]

    var isOpen: Bool { window?.isVisible == true }
    /// You are looking at it: it is the window in front, in the app in front.
    var isFront: Bool { window?.isKeyWindow == true && NSApp.isActive }

    /// Isolated performance tests open windows far off-screen, without a Dock icon (like Settings does).
    private static var offscreenTest: Bool { Env.isolated && ProcessInfo.processInfo.environment["BORO_TEST_OFFSCREEN"] == "1" }

    // MARK: Opening

    /// Shows the window. `path` is a page of the server ("/app/<bot>"); nil keeps the page on show.
    func show(path: String? = nil) {
        unloadWork?.cancel()
        unloadWork = nil
        let w = makeWindow()
        if web == nil { attachWeb() }
        BoroModel.shared.setExpanded(false)
        if Self.offscreenTest {
            w.orderFront(nil)
        } else {
            AppMenu.becomeRegular()
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        }
        let fresh = web?.url == nil || shownOrigin != BotsConfig.origin
        guard fresh || path != nil || status.phase != .ready else {
            // The page is there, but the server behind it may have gone since: it is brought back, and the page with it.
            Task { @MainActor in if !(await BotsServer.shared.check()) { self.retry() } }
            return
        }
        open(path ?? "/")
    }

    func close() { window?.close() }

    /// Checks the server (starting the copy on this Mac when Boro can), then loads the page.
    func open(_ path: String) {
        openWork?.cancel()
        openWork = Task { @MainActor [weak self] in
            guard let self else { return }
            let server = BotsServer.shared
            if self.status.phase != .ready { self.setPhase(.loading) }
            self.status.problem = nil
            var up = await server.check()
            if !up, server.canStartHere {
                self.setPhase(.starting)
                up = await server.start()
            }
            guard !Task.isCancelled else { return }
            guard up else {
                self.status.problem = server.startProblem
                self.setPhase(.offline)
                return
            }
            self.refreshMarker()
            self.shownOrigin = BotsConfig.origin
            self.web?.load(URLRequest(url: BotsConfig.url(path)))
        }
    }

    func retry() { open(web?.url.flatMap { BotsConfig.origin(of: $0) == BotsConfig.origin ? $0.path : nil } ?? "/") }

    private func makeWindow() -> NSWindow {
        if let w = window { return w }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = AppIdentity.name
        w.isReleasedWhenClosed = false
        w.contentMinSize = NSSize(width: 760, height: 520)
        w.identifier = AppMenu.botsWindowID
        w.delegate = self
        w.tabbingMode = .disallowed
        if Self.offscreenTest {
            w.setFrameOrigin(NSPoint(x: -30000, y: 0))
        } else {
            w.setFrameAutosaveName("BoroBotsWindow")
            if !w.setFrameUsingName("BoroBotsWindow") { w.center() }
        }
        let root = NSView(frame: w.contentLayoutRect)
        root.autoresizingMask = [.width, .height]
        w.contentView = root
        window = w
        applyLook()
        watchTheme()
        attachWeb()
        return w
    }

    // MARK: Look: one surface with the rest of Boro

    /// The window is dark or light with Boro's own theme, which the pages follow, and its title
    /// bar takes the page's colour, so there is no frame around the bots that looks like another app.
    private func applyLook() {
        guard let w = window else { return }
        let dark = AppSettings.shared.prefs.theme == .darkMatte
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.titlebarAppearsTransparent = true
        w.backgroundColor = dark ? .black : .white   // the pages' own colours (Server, packages/ui-tokens)
        // The pages redraw for the new appearance a moment later; then the title bar takes their colour.
        for delay in [0.4, 1.2] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.matchPage() } }
    }

    private func watchTheme() {
        withObservationTracking { _ = AppSettings.shared.prefs.theme } onChange: { [weak self] in
            Task { @MainActor in
                self?.applyLook()
                self?.watchTheme()
            }
        }
    }

    /// The page says its own background colour; the title bar and the window behind it take it.
    private func matchPage() {
        guard let web, status.phase == .ready, onServer(web.url) else { return }
        let js = "(document.querySelector('meta[name=\"theme-color\"]') || {}).content || getComputedStyle(document.body).backgroundColor"
        web.evaluateJavaScript(js) { [weak self] value, _ in
            MainActor.assumeIsolated {
                guard let self, let w = self.window, let c = Self.colour(value as? String ?? "") else { return }
                w.backgroundColor = c
                let lum = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
                w.appearance = NSAppearance(named: lum < 0.5 ? .darkAqua : .aqua)
            }
        }
    }

    /// "#0a0a0a", "#fff" or "rgb(10, 10, 10)" as a colour.
    static func colour(_ text: String) -> NSColor? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if t.hasPrefix("#") {
            var hex = String(t.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
        }
        guard t.hasPrefix("rgb") else { return nil }
        let n = t.split(whereSeparator: { !$0.isNumber && $0 != "." }).prefix(3).compactMap { Double($0) }
        guard n.count == 3, n.allSatisfy({ (0...255).contains($0) }) else { return nil }
        return NSColor(srgbRed: n[0] / 255, green: n[1] / 255, blue: n[2] / 255, alpha: 1)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === window { BotsFeed.shared.seen() }
    }

    private func attachWeb() {
        guard let root = window?.contentView, web == nil else { return }
        let config = WKWebViewConfiguration()
        // A test instance keeps nothing: no cookies or site data of the real Boro are read or written.
        config.websiteDataStore = Env.isolated ? .nonPersistent() : .default()
        // Sites that check the browser treat this as the Safari it is built on.
        config.applicationNameForUserAgent = "Version/17.4 Safari/605.1.15 Boro/\(Updater.currentVersion)"
        config.preferences.isElementFullscreenEnabled = true
        config.userContentController.add(self, name: Self.handlerName)
        let v = WKWebView(frame: root.bounds, configuration: config)
        v.autoresizingMask = [.width, .height]
        v.navigationDelegate = self
        v.uiDelegate = self
        v.allowsBackForwardNavigationGestures = true
        if #available(macOS 13.3, *) { v.isInspectable = AppIdentity.isTestBuild }
        root.addSubview(v, positioned: .below, relativeTo: nil)
        web = v
        titleWatch = v.observe(\.title, options: [.new]) { [weak self] view, _ in
            MainActor.assumeIsolated {
                guard let self, view === self.web else { return }
                let t = view.title ?? ""
                self.window?.title = t.isEmpty ? AppIdentity.name : t
                self.matchPage()   // a new page, or the same one in another theme
            }
        }
        if cover == nil {
            let c = NSHostingView(rootView: BotsCover(status: status))
            c.frame = root.bounds
            c.autoresizingMask = [.width, .height]
            root.addSubview(c, positioned: .above, relativeTo: v)
            cover = c
        }
        setPhase(.loading)
    }

    private func syncCover() { cover?.isHidden = status.phase == .ready }

    private func setPhase(_ p: BotsWindowStatus.Phase) {
        status.phase = p
        syncCover()
    }

    /// Tells the server's pages they are inside Boro, on this Mac, and whether the notch is linked.
    /// Pages from anywhere else are told nothing.
    private func refreshMarker() {
        guard let c = web?.configuration.userContentController else { return }
        c.removeAllUserScripts()
        let info: [String: Any] = ["device": Host.current().localizedName ?? "Mac", "linked": BotsLink.shared.linked,
                                   "autoLink": !Env.defaults.bool(forKey: BotsLink.noAutoLinkKey)]
        guard let d = try? JSONSerialization.data(withJSONObject: info), let json = String(data: d, encoding: .utf8),
              let o = try? JSONSerialization.data(withJSONObject: [BotsConfig.origin]), let origin = String(data: o, encoding: .utf8) else { return }
        let js = "if (location.origin === \(origin)[0]) { window.boroShell = Object.freeze(\(json)); }"
        c.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    private func onServer(_ url: URL?) -> Bool { url.map { BotsConfig.origin(of: $0) == BotsConfig.origin } ?? false }

    // MARK: Window

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === window {
            AppMenu.becomeAccessory(closing: w)
            popups.forEach { $0.close() }
            // The pages stay loaded for a while, so coming back is instant; then their memory is given back.
            unloadWork = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(600))
                guard !Task.isCancelled, let self, self.window?.isVisible != true else { return }
                self.unload()
            }
        } else {
            popups.removeAll { $0 === w }
        }
    }

    private func unload() {
        titleWatch = nil
        web?.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
        web?.removeFromSuperview()
        web = nil
        shownOrigin = nil
        setPhase(.loading)   // the next open builds a fresh view under the cover
        window?.title = AppIdentity.name
    }

    /// The server's address was changed in Settings: nothing of the old one stays on show.
    func addressChanged() {
        guard web != nil else { return }
        if isOpen { open("/") } else { unload() }
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else { decisionHandler(.cancel); return }
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        if ["http", "https", "about", "blob", "data"].contains(scheme) { decisionHandler(.allow); return }
        // mailto:, tel:, another app's own links: only when you clicked one, and never a file on this Mac.
        if navigationAction.navigationType == .linkActivated, scheme != "file" { NSWorkspace.shared.open(url) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if let http = navigationResponse.response as? HTTPURLResponse,
           (http.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased().hasPrefix("attachment") {
            decisionHandler(.download)
            return
        }
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === web else { return }
        setPhase(.ready)
        matchPage()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === web else { return }
        let e = error as NSError
        if e.domain == NSURLErrorDomain, e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain", e.code == 102 { return }   // the load became a download
        // Only a page of the server that did not load means the server is gone.
        let failed = (e.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url
        guard failed == nil || onServer(failed) else { return }
        status.problem = nil
        setPhase(.offline)
        Task { await BotsServer.shared.check() }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === web { webView.reload() }
    }

    // MARK: New windows, panels, permissions

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = navigationAction.request.url
        let blank = url == nil || url?.absoluteString.isEmpty == true || url?.scheme == "about"
        if !blank, !onServer(url) {
            // Somewhere else: your browser, where you are signed in and your passwords are.
            if let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
            return nil
        }
        if !blank, navigationAction.navigationType == .linkActivated {
            webView.load(navigationAction.request)   // a link of the server that asked for a new tab
            return nil
        }
        // A page of the server opened a small window of its own (a sign-in step, a preview).
        let v = WKWebView(frame: NSRect(x: 0, y: 0, width: windowFeatures.width?.doubleValue ?? 560, height: windowFeatures.height?.doubleValue ?? 700),
                          configuration: configuration)
        v.navigationDelegate = self
        v.uiDelegate = self
        let w = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = AppIdentity.name
        w.isReleasedWhenClosed = false
        w.contentView = v
        w.delegate = self
        w.center()
        popups.append(w)
        w.makeKeyAndOrderFront(nil)
        return v
    }

    func webViewDidClose(_ webView: WKWebView) {
        popups.first { $0.contentView === webView }?.close()
    }

    private func alert(_ message: String, for webView: WKWebView, buttons: [String], field: String? = nil, done: @escaping (NSApplication.ModalResponse, String?) -> Void) {
        let a = NSAlert()
        a.messageText = message
        buttons.forEach { a.addButton(withTitle: L($0)) }
        var input: NSTextField?
        if let field {
            let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
            f.stringValue = field
            a.accessoryView = f
            input = f
        }
        guard let w = webView.window else { done(a.runModal(), input?.stringValue); return }
        a.beginSheetModal(for: w) { done($0, input?.stringValue) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        alert(message, for: webView, buttons: ["OK"]) { _, _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        alert(message, for: webView, buttons: ["OK", "Cancel"]) { r, _ in completionHandler(r == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        alert(prompt, for: webView, buttons: ["OK", "Cancel"], field: defaultText ?? "") { r, text in completionHandler(r == .alertFirstButtonReturn ? text : nil) }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = parameters.allowsMultipleSelection
        p.canChooseDirectories = parameters.allowsDirectories
        p.canChooseFiles = true
        guard let w = webView.window else { completionHandler(p.runModal() == .OK ? p.urls : nil); return }
        p.beginSheetModal(for: w) { completionHandler($0 == .OK ? p.urls : nil) }
    }

    /// The server's own pages may use the microphone and camera once macOS has let Boro use them
    /// (a voice message, a call with a bot). Any other page has to ask each time.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        var o = origin.protocol.lowercased() + "://" + origin.host.lowercased()
        if origin.port != 0, !((origin.protocol == "https" && origin.port == 443) || (origin.protocol == "http" && origin.port == 80)) { o += ":\(origin.port)" }
        decisionHandler(o == BotsConfig.origin && frame.isMainFrame ? .grant : .prompt)
    }

    // MARK: The key for the notch

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only the top page of the server's own address, in the main window, is listened to.
        guard message.name == Self.handlerName, message.webView === web, message.frameInfo.isMainFrame,
              onServer(message.frameInfo.request.url), onServer(web?.url),
              let body = message.body as? [String: Any], body["type"] as? String == "api-key", let key = body["key"] as? String else { return }
        Task { @MainActor in
            guard await BotsLink.shared.adopt(key) else { return }
            self.refreshMarker()
            BoroModel.shared.enqueue(Peek(symbol: "checkmark.circle.fill", title: "Bots connected", subtitle: "Hand them tasks from the notch", tint: .green, duration: 3))
            // The API keys page was only the way in: once it has said Connected, on to your bots.
            if self.web?.url?.path == "/account/api-keys" {
                try? await Task.sleep(for: .milliseconds(1100))
                if self.web?.url?.path == "/account/api-keys" { self.web?.load(URLRequest(url: BotsConfig.url("/"))) }
            }
        }
    }

    // MARK: Downloads

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        // The name comes from a web page: it names a file in Downloads and nothing else.
        var name = (suggestedFilename as NSString).lastPathComponent.replacingOccurrences(of: ":", with: "-")
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "Download" }
        var dest = dir.appendingPathComponent(name)
        let ext = dest.pathExtension, stem = dest.deletingPathExtension().lastPathComponent
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path), n < 1000 {
            dest = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            n += 1
        }
        saved[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = saved.removeValue(forKey: ObjectIdentifier(download)) else { return }
        BoroModel.shared.enqueue(Peek(symbol: "arrow.down.circle.fill", title: "Saved to Downloads", subtitle: url.lastPathComponent, tint: .green, duration: 4,
                                      actionTitle: "Show", action: { NSWorkspace.shared.activateFileViewerSelecting([url]) }))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let url = saved.removeValue(forKey: ObjectIdentifier(download)) else { return }
        BoroModel.shared.enqueue(Peek(symbol: "exclamationmark.triangle.fill", title: "Download failed", subtitle: url.lastPathComponent, tint: .orange, duration: 4))
    }

    // MARK: Test builds only (debug channel)

    /// The window drawn into a PNG, web page included (works off-screen).
    func debugSnapshot(to url: URL) {
        guard let w = window, let root = w.contentView else { return }
        let finish: (NSImage?) -> Void = { page in
            let size = root.bounds.size
            let img = NSImage(size: size)
            img.lockFocus()
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
            if self.status.phase == .ready { page?.draw(in: NSRect(origin: .zero, size: size)) }
            else if let c = self.cover, let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds) {
                c.cacheDisplay(in: c.bounds, to: rep)
                rep.draw(in: NSRect(origin: .zero, size: size))
            }
            img.unlockFocus()
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) { try? rep.representation(using: .png, properties: [:])?.write(to: url) }
        }
        if let web, status.phase == .ready { web.takeSnapshot(with: nil) { image, _ in finish(image) } } else { finish(nil) }
    }

    /// What the window shows, as text, for a test to read.
    func debugState(to url: URL) {
        let write: ([String: Any]) -> Void = { o in
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: url) }
        }
        var o: [String: Any] = ["open": isOpen, "phase": "\(status.phase)", "url": web?.url?.absoluteString ?? "", "title": web?.title ?? "",
                                "linked": BotsLink.shared.linked, "bots": BotsLink.shared.bots.map(\.name), "problem": status.problem ?? "",
                                "faces": BotAvatars.shared.images.count, "needsYou": BotsFeed.shared.needsYou, "news": BotsFeed.shared.news,
                                "appearance": window?.appearance?.name.rawValue ?? "", "titleBarBlends": window?.titlebarAppearsTransparent ?? false,
                                "background": (window?.backgroundColor.usingColorSpace(.sRGB)).map { String(format: "#%02x%02x%02x", Int(round($0.redComponent * 255)), Int(round($0.greenComponent * 255)), Int(round($0.blueComponent * 255))) } ?? ""]
        guard let web, status.phase == .ready else { write(o); return }
        web.evaluateJavaScript("document.body ? document.body.innerText.slice(0, 1500) : ''") { text, _ in
            o["text"] = text as? String ?? ""
            write(o)
        }
    }

    /// Runs a script in the page, as a person typing in the page would. Isolated test instances only.
    func debugRun(_ js: String) {
        guard Env.isolated, let web else { return }
        web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { _ in }
    }
}

// MARK: - What the window shows while the pages are not there

struct BotsCover: View {
    let status: BotsWindowStatus
    private let server = BotsServer.shared

    var body: some View {
        // feat/ink: the cover wears the flat look of the open boro, and of the pages it stands in for:
        // one pane, ink in three strengths, one white button and words for the rest.
        let theme = Theme(dark: AppSettings.shared.prefs.theme == .darkMatte)
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            switch status.phase {
            case .loading, .ready:
                ProgressView().controlSize(.small)
                Text("Opening your bots").font(.system(size: 13)).foregroundStyle(theme.ink2)
            case .starting:
                ProgressView().controlSize(.small)
                Text("Starting Boro's server").font(.system(size: 16, weight: .medium)).foregroundStyle(theme.ink)
                Text("A few seconds. The first time it takes longer.").font(.system(size: 13)).foregroundStyle(theme.ink2)
            case .offline:
                Text("Boro's server is not running").font(.system(size: 16, weight: .medium)).foregroundStyle(theme.ink)
                Text(verbatim: status.problem ?? (server.canStartHere ? L("Your bots live on a server on this Mac. Boro can start it.")
                                                                         : L("Nothing answered at") + " " + BotsConfig.origin + "."))
                    .font(.system(size: 13)).foregroundStyle(theme.ink2)
                    .multilineTextAlignment(.center).frame(maxWidth: 460).textSelection(.enabled)
                HStack(spacing: 16) {
                    InkButton(theme: theme, title: server.canStartHere ? "Start" : "Try Again", height: 28) { BotsWindowController.shared.retry() }
                        .keyboardShortcut(.defaultAction)
                    InkGhost(theme: theme, title: "Server Settings…") { AppDelegate.shared?.showSettings(page: .bots) }
                    if FileManager.default.fileExists(atPath: BotsServer.logURL.path) {
                        InkGhost(theme: theme, title: "Show Log") { NSWorkspace.shared.open(BotsServer.logURL) }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.dark ? Color.black : Color.white)
        .environment(\.colorScheme, theme.dark ? .dark : .light)
    }
}
