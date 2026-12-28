import AppKit
import IOKit
import Observation
import SwiftUI

// MARK: feat/extras - Game Mode and the Game Stats bar.
// Game Mode hides the boro while a game fills the screen and brings it back afterwards.
// Both are off by default. Nothing here looks at the game itself: only which app is in front,
// its category in Info.plist, and the size of its window (no permission needed).

extension AppSettings {
    /// The boro is not on screen: hidden by the user, or by Game Mode while a game is full screen.
    var boroAway: Bool { prefs.boroHidden || GameMode.shared.hiding }
}

@Observable @MainActor
final class GameMode {
    static let shared = GameMode()

    /// The game in front (bundle id or path), windowed or full screen.
    private(set) var game: String?
    /// True while Game Mode keeps the boro hidden.
    private(set) var hiding = false

    @ObservationIgnored var changed: (@MainActor (Bool) -> Void)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var timer: Timer?
    /// The user brought the boro back during this game: leave it alone until another app comes to the front.
    @ObservationIgnored private var released = false
    @ObservationIgnored private var known: [String: Bool] = [:]

    func apply() {
        let p = AppSettings.shared.prefs.extras
        if p.gameMode || (p.gameStats && p.gameStatsOnlyInGames) { start() } else { stop() }
        known.removeAll()   // the list of extra games may have changed
        if !observers.isEmpty { check() }
        GameStatsBar.shared.update()
    }

    private func start() {
        guard observers.isEmpty else { return }
        let c = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            let front = name == NSWorkspace.didActivateApplicationNotification
            observers.append(c.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    if front { GameMode.shared.released = false }
                    GameMode.shared.check()
                }
            })
        }
    }

    private func stop() {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        timer?.invalidate(); timer = nil
        set(game: nil, hide: false)
    }

    func check() {
        guard let app = NSWorkspace.shared.frontmostApplication, isGame(app) else {
            timer?.invalidate(); timer = nil
            set(game: nil, hide: false)
            return
        }
        // A game can switch between a window and full screen without telling anyone, so look every
        // few seconds, but only while a game is the app in front.
        if timer == nil {
            let t = Timer(timeInterval: 3, repeats: true) { _ in MainActor.assumeIsolated { GameMode.shared.check() } }
            t.tolerance = 1
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        let wants = AppSettings.shared.prefs.extras.gameMode && !released && Self.fillsAScreen(app.processIdentifier)
        // Never hide a question that is waiting for an answer.
        set(game: app.bundleIdentifier ?? app.bundleURL?.path, hide: wants && BoroModel.shared.currentPermission == nil)
    }

    private func set(game g: String?, hide: Bool) {
        if game != g { game = g; GameStatsBar.shared.update() }
        guard hiding != hide else { return }
        hiding = hide
        changed?(hide)
    }

    /// The user asked for the boro (opened Boro again, or switched "Hide the boro" off).
    func release() {
        guard hiding else { return }
        released = true
        set(game: game, hide: false)
    }

    private func isGame(_ app: NSRunningApplication) -> Bool {
        guard let url = app.bundleURL ?? app.executableURL else { return false }
        if let k = known[url.path] { return k }
        let info = app.bundleURL.flatMap { Bundle(url: $0)?.infoDictionary } ?? [:]
        let mine = AppSettings.shared.prefs.extras.gameApps
        let yes = Self.isGame(info: info, path: url.path) || (app.bundleIdentifier.map(mine.contains) ?? false)
        known[url.path] = yes
        return yes
    }

    nonisolated static func isGame(info: [String: Any], path: String) -> Bool {
        if info["GCSupportsGameMode"] as? Bool == true { return true }
        if let c = (info["LSApplicationCategoryType"] as? String)?.lowercased(),
           c == "public.app-category.games" || (c.hasPrefix("public.app-category.") && c.hasSuffix("-games")) { return true }
        return path.contains("/steamapps/common/")
    }

    private static func fillsAScreen(_ pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let screens = NSScreen.screens.map { (size: $0.frame.size, notch: $0.safeAreaInsets.top) }
        return list.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], let width = b["Width"], let height = b["Height"] else { return false }
            return screens.contains { fills(CGSize(width: width, height: height), screen: $0.size, notch: $0.notch) }
        }
    }

    /// Full screen on a Mac with a camera notch usually starts below the notch.
    nonisolated static func fills(_ w: CGSize, screen: CGSize, notch: CGFloat) -> Bool {
        abs(w.width - screen.width) < 2 && (abs(w.height - screen.height) < 2 || (notch > 0 && abs(w.height - (screen.height - notch)) < 2))
    }
}

// MARK: - Game Stats bar

@Observable @MainActor
final class GameStatsBar {
    static let shared = GameStatsBar()
    private(set) var gpu: Double?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var screenObs: NSObjectProtocol?

    var showing: Bool { panel != nil }

    func update() {
        let p = AppSettings.shared.prefs.extras
        let on = p.gameStats && (!p.gameStatsOnlyInGames || GameMode.shared.game != nil)
        if on { show() } else { hide() }
    }

    private func show() {
        if panel == nil {
            let w = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
            w.ignoresMouseEvents = true          // clicks go through to the game
            w.hidesOnDeactivate = false
            w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.animationBehavior = .none
            w.contentView = NSHostingView(rootView: GameStatsView())
            panel = w
            SystemMonitor.shared.statsBar = true
            screenObs = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { GameStatsBar.shared.place() }
            }
        }
        place()
        panel?.orderFrontRegardless()
    }

    private func hide() {
        guard let w = panel else { return }
        w.orderOut(nil)
        w.contentView = nil
        panel = nil
        gpu = nil
        SystemMonitor.shared.statsBar = false
        if let o = screenObs { NotificationCenter.default.removeObserver(o); screenObs = nil }
    }

    func place() {
        guard let w = panel, let size = w.contentView?.fittingSize else { return }
        let s = BoroScreen.shared.safe
        guard s.isReal else { return }
        var o = Self.origin(AppSettings.shared.prefs.extras.gameStatsCorner, size: size, in: s.visibleFrame)
        if Env.isolated && ProcessInfo.processInfo.environment["BORO_TEST_OFFSCREEN"] == "1" { o.x -= 30000 }
        w.setFrame(NSRect(origin: o, size: size), display: true)
    }

    nonisolated static func origin(_ c: GameStatsCorner, size: CGSize, in f: NSRect, margin: CGFloat = 10) -> NSPoint {
        let left = c == .topLeft || c == .bottomLeft, top = c == .topLeft || c == .topRight
        return NSPoint(x: left ? f.minX + margin : f.maxX - margin - size.width, y: top ? f.maxY - margin - size.height : f.minY + margin)
    }

    func refreshGPU() { gpu = Self.readGPU() }

    /// Busiest graphics processor, 0...1, from the driver's own statistics (public I/O Registry, read only).
    nonisolated static func readGPU() -> Double? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var best: Double?
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            guard let d = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                  let n = (d["Device Utilization %"] ?? d["GPU Activity(%)"]) as? NSNumber else { continue }
            best = max(best ?? 0, min(max(n.doubleValue / 100, 0), 1))
        }
        return best
    }

    /// The bar drawn into a picture (tests).
    func debugPicture() -> Data? {
        guard let v = panel?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}

struct GameStatsView: View {
    private let mon = SystemMonitor.shared
    private let bar = GameStatsBar.shared

    var body: some View {
        HStack(spacing: 12) {
            item("CPU", percent(mon.cpu), 34)
            item("GPU", bar.gpu.map(percent) ?? "n/a", 34)
            item("RAM", String(format: "%.1f GB", mon.memoryUsedGB), 50)
            item("↓", Self.rate(mon.netDown), 58)
            item("↑", Self.rate(mon.netUp), 58)
            TimelineView(.everyMinute) { t in
                Text(t.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(.white)
            }
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .lineLimit(1).fixedSize()
        .padding(.horizontal, 12).frame(height: 26)
        .background(Capsule().fill(Color.black.opacity(0.62)))
        .environment(\.colorScheme, .dark)
        .onAppear { bar.refreshGPU() }
        .onChange(of: mon.samples) { bar.refreshGPU() }
    }

    private func item(_ name: String, _ value: String, _ width: CGFloat) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(.white.opacity(0.55))
            Text(value).foregroundStyle(.white).frame(width: width, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    static func rate(_ bps: Double) -> String {
        if bps >= 1_000_000 { return String(format: "%.1f MB/s", bps / 1_000_000) }
        return String(format: "%.0f KB/s", max(bps, 0) / 1_000)
    }
}

// MARK: - Settings

struct GameSettingsSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section("Games") {
            Toggle("Game Mode: hide the boro while a game is full screen", isOn: $settings.prefs.extras.gameMode)
            Text("The boro comes back when you leave the game. While it is hidden, Claude Code asks in the terminal instead.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Game Stats bar: CPU, GPU, memory, network and time", isOn: $settings.prefs.extras.gameStats)
            if settings.prefs.extras.gameStats {
                Picker("Corner", selection: $settings.prefs.extras.gameStatsCorner) {
                    ForEach(GameStatsCorner.allCases) { Text(L($0.title)).tag($0) }
                }
                Toggle("Only while a game is in front", isOn: $settings.prefs.extras.gameStatsOnlyInGames)
                Text("Updates every 2 seconds. Clicks go through it. Frame rate is not shown, because macOS does not share it with other apps.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if settings.prefs.extras.gameMode || settings.prefs.extras.gameStats {
                ForEach(settings.prefs.extras.gameApps, id: \.self) { id in
                    HStack {
                        Image(nsImage: AppIcons.icon(id)).resizable().frame(width: 18, height: 18)
                        Text(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path) } ?? id)
                        Spacer()
                        Button(role: .destructive) { settings.prefs.extras.gameApps.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help("Remove").accessibilityLabel("Remove")
                    }
                }
                HStack {
                    Text("Games are recognised by their category or by Steam. Add any that are missed.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Add Game…", action: add)
                }
            }
        }
    }

    private func add() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowsMultipleSelection = true
        guard p.runModal() == .OK else { return }
        for id in p.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !settings.prefs.extras.gameApps.contains(id) {
            settings.prefs.extras.gameApps.append(id)
        }
    }
}
