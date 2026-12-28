import AppKit
import SwiftUI
import Observation
import IOKit.pwr_mgt

// MARK: feat/extras - Screen Time: how long each app was in front, per day. Off until switched on.
// Only the app's name, its bundle id and minutes are kept, in one owner-only file on this Mac, for 8 days.
// No window titles, no web addresses, no permission needed. Time away from the Mac is not counted.

struct ScreenDay: Codable, Equatable, Identifiable {
    var day: String                       // yyyy-MM-dd, in the Mac's time zone
    var apps: [String: Double] = [:]      // bundle id -> seconds
    var hours: [Double] = Array(repeating: 0, count: 24)
    var id: String { day }
    var total: Double { apps.values.reduce(0, +) }
}

struct ScreenLog: Codable, Equatable {
    static let keepDays = 8
    var names: [String: String] = [:]
    var days: [ScreenDay] = []            // oldest first

    static func key(_ d: Date, _ cal: Calendar = .current) -> String {
        let p = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// Adds from..<to for an app, split at every hour so days and hours are right.
    mutating func add(_ bundle: String, name: String, from: Date, to: Date, _ cal: Calendar = .current) {
        guard to > from else { return }
        names[bundle] = name
        var a = from
        while a < to {
            let hourEnd = cal.dateInterval(of: .hour, for: a)?.end ?? to
            let b = min(to, max(hourEnd, a.addingTimeInterval(1)))
            let k = Self.key(a, cal)
            if days.last?.day != k, !days.contains(where: { $0.day == k }) { days.append(ScreenDay(day: k)) }
            if let i = days.firstIndex(where: { $0.day == k }) {
                days[i].apps[bundle, default: 0] += b.timeIntervalSince(a)
                let h = cal.component(.hour, from: a)
                if days[i].hours.indices.contains(h) { days[i].hours[h] += b.timeIntervalSince(a) }
            }
            a = b
        }
        prune(now: to, cal)
    }

    mutating func prune(now: Date, _ cal: Calendar = .current) {
        let first = Self.key(cal.date(byAdding: .day, value: -(Self.keepDays - 1), to: now) ?? now, cal)
        days.removeAll { $0.day < first }
        days.sort { $0.day < $1.day }
        let used = Set(days.flatMap(\.apps.keys))
        names = names.filter { used.contains($0.key) }
    }

    func seconds(on day: String) -> Double { days.first { $0.day == day }?.total ?? 0 }
}

@Observable @MainActor
final class ScreenTime {
    static let shared = ScreenTime()
    private(set) var log = ScreenLog()
    private(set) var running = false

    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var current: (bundle: String, name: String)?
    @ObservationIgnored private var since: Date?
    @ObservationIgnored private var away = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var unsaved = 0
    @ObservationIgnored private var nudgedDay = ""

    /// No key or pointer for this long means nobody is there (unless a film is keeping the screen on).
    nonisolated static let idleAfter: TimeInterval = 300
    private static let ignored: Set<String> = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"]

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        log = ToolsStore.read(ScreenLog.self, "screentime.json") ?? ScreenLog()
        log.prune(now: Date())
    }

    func apply(on: Bool) { on ? start() : stop() }

    private func start() {
        guard !running else { return }
        loadIfNeeded()
        running = true
        away = false
        let ws = NSWorkspace.shared.notificationCenter
        observe(ws, NSWorkspace.didActivateApplicationNotification) { ScreenTime.shared.frontChanged() }
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observe(ws, n) { ScreenTime.shared.setAway(true) }
        }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observe(ws, n) { ScreenTime.shared.setAway(false) }
        }
        let d = DistributedNotificationCenter.default()
        observe(d, Notification.Name("com.apple.screenIsLocked")) { ScreenTime.shared.setAway(true) }
        observe(d, Notification.Name("com.apple.screenIsUnlocked")) { ScreenTime.shared.setAway(false) }
        frontChanged()
        let t = Timer(timeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { ScreenTime.shared.tick() } }
        t.tolerance = 15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stop() {
        guard running else { return }
        count()
        save()
        running = false
        timer?.invalidate(); timer = nil
        for (c, o) in observers { c.removeObserver(o) }
        observers = []
        current = nil; since = nil
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ run: @escaping @MainActor () -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { run() } }))
    }

    private func setAway(_ on: Bool) {
        guard on != away else { return }
        if on { count(); since = nil; away = true; save() } else { away = false; frontChanged() }
    }

    private func frontChanged() {
        count()
        guard !away else { return }
        let app = NSWorkspace.shared.frontmostApplication
        if let id = app?.bundleIdentifier, !Self.ignored.contains(id), id != Bundle.main.bundleIdentifier {
            current = (id, app?.localizedName ?? id)
            since = Date()
        } else {
            current = nil; since = nil
        }
    }

    private func tick() {
        count()
        unsaved += 1
        if unsaved >= 5 { save() }
        nudgeIfNeeded()
    }

    /// Moves the time since the last look into the log.
    func count(now: Date = Date()) {
        guard running, !away, let app = current, let from = since else { return }
        since = now
        let to = Self.countedUntil(from: from, now: now, idle: CharacterEngine.secondsSinceInput(), filmPlaying: Self.screenKeptOn())
        // The timer fires every minute. A much longer gap means the Mac slept without telling us.
        guard now.timeIntervalSince(from) < 600 else { return }
        log.add(app.bundle, name: app.name, from: from, to: to)
    }

    /// Where counting stops: at the last key press or pointer move once nobody has touched the Mac for a while.
    nonisolated static func countedUntil(from: Date, now: Date, idle: TimeInterval, filmPlaying: Bool) -> Date {
        guard idle >= idleAfter, !filmPlaying else { return now }
        return max(from, now.addingTimeInterval(-idle))
    }

    /// Another app (a video player, a call) asks macOS to keep the display on. Boro's own Keep awake does not count.
    private static func screenKeptOn() -> Bool {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess, let all = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        return all.contains { pid, list in
            pid.int32Value != me && list.contains { ($0[kIOPMAssertionTypeKey] as? String) == (kIOPMAssertionTypePreventUserIdleDisplaySleep as String) }
        }
    }

    private func nudgeIfNeeded() {
        let limit = AppSettings.shared.prefs.extras.screenTimeLimit
        let today = ScreenLog.key(Date())
        guard limit > 0, nudgedDay != today, log.seconds(on: today) >= Double(limit * 60) else { return }
        nudgedDay = today
        BoroModel.shared.enqueue(Peek(symbol: "hourglass", title: "Screen time", subtitle: "\(Self.short(Double(limit * 60))) today", tint: .orange, duration: 5, prominent: true))
    }

    func save() {
        unsaved = 0
        guard loaded, let d = try? JSONEncoder().encode(log) else { return }
        ToolsStore.write(d, to: ToolsStore.url("screentime.json"))
    }

    func clear() { log = ScreenLog(); save() }

    /// At quit: counted and written straight away.
    func flush() {
        guard running else { return }
        count()
        let file = ToolsStore.url("screentime.json")
        guard let d = try? JSONEncoder().encode(log), (try? d.write(to: file, options: .atomic)) != nil else { return }
        chmod(file.path, 0o600)
    }

    func setForTesting(_ l: ScreenLog) { loaded = true; log = l }

    nonisolated static func short(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
}

/// App icons by bundle id, looked up once.
@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    static func icon(_ bundle: String) -> NSImage {
        if let i = cache[bundle] { return i }
        let img = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        cache[bundle] = img
        return img
    }
}

// MARK: - Tool

struct ScreenTimeView: View {
    let theme: Theme
    private let st = ScreenTime.shared
    @Bindable private var settings = AppSettings.shared
    @State private var picked: String?
    @State private var confirmClear = false

    var body: some View {
        Group {
            if settings.prefs.extras.screenTime || !st.log.days.isEmpty { content } else { off }
        }
        .onAppear { st.loadIfNeeded(); st.count() }
    }

    private var off: some View {
        VStack(spacing: 8) {
            Image(systemName: "hourglass").font(.system(size: 24)).foregroundStyle(theme.tertiary)
            Text("Screen Time is off").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.primary)
            Text("Counts how long each app is in front. Only app names and minutes are kept,\non this Mac, for 8 days.")
                .font(.system(size: 11)).foregroundStyle(theme.secondary).multilineTextAlignment(.center)
            ToolPill(theme: theme, title: "Turn on", prominent: true) { settings.prefs.extras.screenTime = true }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The last seven days, today last.
    private var week: [(key: String, label: String, seconds: Double)] {
        let cal = Calendar.current
        return (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            let k = ScreenLog.key(d)
            return (k, back == 0 ? "Today" : d.formatted(.dateTime.weekday(.abbreviated)), st.log.seconds(on: k))
        }
    }

    private var content: some View {
        let today = ScreenLog.key(Date())
        let key = picked ?? today
        let day = st.log.days.first { $0.day == key }
        let apps = (day?.apps ?? [:]).sorted { $0.value > $1.value }
        let most = apps.first?.value ?? 1
        let week = self.week
        let average = week.map(\.seconds).filter { $0 > 0 }
        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(ScreenTime.short(day?.total ?? 0)).font(.system(size: 28, weight: .light)).foregroundStyle(theme.primary).contentTransition(.numericText())
                Text(average.count > 1 ? "Average \(ScreenTime.short(average.reduce(0, +) / Double(average.count))) a day" : "Counting started")
                    .font(.system(size: 11)).foregroundStyle(theme.secondary)
                bars(week, selected: key)
                HStack(spacing: 6) {
                    ToolPill(theme: theme, title: settings.prefs.extras.screenTime ? "Pause" : "Resume",
                             symbol: settings.prefs.extras.screenTime ? "pause.fill" : "play.fill") { settings.prefs.extras.screenTime.toggle() }
                    ToolPill(theme: theme, title: confirmClear ? "Delete all days?" : "Clear", symbol: "trash") {
                        if confirmClear { st.clear(); confirmClear = false } else {
                            confirmClear = true
                            Task { try? await Task.sleep(for: .seconds(3)); confirmClear = false }
                        }
                    }
                }
            }
            .frame(width: 236)
            ScrollView {
                LazyVStack(spacing: 3) {
                    if apps.isEmpty { Text("Nothing counted on this day").font(.system(size: 11)).foregroundStyle(theme.tertiary).padding(8) }
                    ForEach(apps.prefix(20), id: \.key) { id, secs in row(id, secs, most) }
                }
            }
        }
    }

    private func bars(_ week: [(key: String, label: String, seconds: Double)], selected: String) -> some View {
        let top = max(week.map(\.seconds).max() ?? 0, 3600)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(week, id: \.key) { d in
                Button { picked = d.key } label: {
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(d.key == selected ? theme.accent : theme.accent.opacity(0.35))
                            .frame(height: max(3, 96 * d.seconds / top))
                        Text(d.label).font(.system(size: 9, weight: d.key == selected ? .bold : .regular)).foregroundStyle(d.key == selected ? theme.primary : theme.tertiary).fixedSize()
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(ScreenTime.short(d.seconds))
                .accessibilityLabel("\(d.label), \(ScreenTime.short(d.seconds))")
            }
        }
        .frame(height: 124)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
    }

    private func row(_ id: String, _ secs: Double, _ most: Double) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: AppIcons.icon(id)).resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(st.log.names[id] ?? id).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.primary).lineLimit(1)
                    Spacer()
                    Text(ScreenTime.short(secs)).font(.system(size: 11).monospacedDigit()).foregroundStyle(theme.secondary)
                }
                GeometryReader { g in
                    Capsule().fill(theme.accent.opacity(0.75)).frame(width: max(3, g.size.width * secs / max(most, 1)))
                }
                .frame(height: 3)
            }
        }
        .padding(.horizontal, 8).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.card))
    }
}

struct ScreenTimeSettingsSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section("Screen Time") {
            Toggle("Count how long each app is in front", isOn: $settings.prefs.extras.screenTime)
            Picker("Tell me after", selection: $settings.prefs.extras.screenTimeLimit) {
                Text("Never").tag(0)
                ForEach([120, 180, 240, 300, 360, 480, 600], id: \.self) { Text("\($0 / 60) hours a day").tag($0) }
            }
            .disabled(!settings.prefs.extras.screenTime)
            Text("Only app names and minutes are kept, on this Mac, for 8 days. Time away from the keyboard is not counted.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
