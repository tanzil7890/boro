// MARK: feat/apps
// The Apps page: one grid for everything that is not Home, Clipboard, Shelf, Tasks or Bots.
//
// Until now the open boro had three ways in: icons in the top row, tabs beside them, and more tabs
// inside the Tools, System and Developer pages. Now the top row keeps Settings, Apps, Volume, Tasks
// and Bots, the tab switch keeps Home, Clipboard and Shelf, and everything else is a tile here.
//
// Nothing was rewritten to make it: a tile opens the page that was there before, on the tool or
// tab it names. One list (`BoroApps.all`) is read by the grid and by the command palette, and
// whether a tile is switched on is the answer of its switch in Settings › Extras (`Extra.all`), so
// the three can never disagree.

import AppKit
import SwiftUI
import Observation

/// One tile on the Apps page.
struct BoroApp: Identifiable {
    enum Group: String, CaseIterable, Identifiable {
        case boro, tools, system, developer
        var id: String { rawValue }
        var title: String {
            switch self {
            case .boro: "Boro"
            case .tools: "Tools"
            case .system: "System"
            case .developer: "Developer"
            }
        }
    }

    let id: String
    var title: String
    var symbol: String
    var group: Group
    /// Extra words the search box and the command palette match (not shown).
    var keywords: [String] = []
    /// The switch in Settings › Extras this tile belongs to (`Extra.id`). nil: it is always there.
    var extra: String? = nil
    /// The tool behind the tile. Settings › Tools can put a single tool away.
    var tool: ToolsTab? = nil
    /// The page it opens in the boro. nil: it does something instead (Dark / Light, Keep Awake).
    var page: ExpandedPage? = nil
    /// It opens something outside the boro, so the boro closes behind it.
    var closes = false
    /// Shown instead of `symbol` while `lit` is true (Keep Awake while the Mac is kept awake).
    var litSymbol: String? = nil
    var lit: @MainActor () -> Bool = { false }
    /// False where this Mac cannot do it (no brightness control, no Homebrew): the tile is left out.
    var exists: @MainActor () -> Bool = { true }
    /// Runs after the page is showing: picks the tool or the tab, or is the whole action.
    var run: @MainActor () -> Void = {}
    /// The command palette's entry. The defaults are "app.<id>", "Open <title>" and "Apps".
    var commandID: String? = nil
    var commandTitle: String? = nil
    var commandGroup: String? = nil
    var commandPriority: Int? = nil
    /// False where the palette already has its own entry for this (Keep awake).
    var inPalette = true
}

@MainActor
enum BoroApps {
    /// The pages that are reached through Apps. While one of them is open the Apps button is lit,
    /// and pressing it goes back to the grid.
    static let pages: [ExpandedPage] = [.tools, .system, .dev, .today, .mirror, .prompter]

    static let all: [BoroApp] = general + ToolsTab.allCases.map(tool) + SystemTab.allCases.map(system) + DevTab.allCases.map(developer)

    // MARK: The list

    private static var general: [BoroApp] {
        [
            BoroApp(id: "today", title: "Today", symbol: "checklist", group: .boro, keywords: ["todo", "to-do", "list", "score", "day"],
                    extra: "today", page: .today, commandID: "tab.Today", commandTitle: "Go to Today", commandGroup: "Go to", commandPriority: 13),
            BoroApp(id: "mirror", title: "Mirror", symbol: "person.crop.square", group: .boro, keywords: ["camera", "webcam", "face", "look"],
                    extra: "mirror", page: .mirror),
            BoroApp(id: "prompter", title: "Teleprompter", symbol: "text.viewfinder", group: .boro, keywords: ["prompter", "script", "read", "speech"],
                    extra: "prompter", page: .prompter, commandID: "tab.Prompter", commandTitle: "Go to Prompter", commandGroup: "Go to", commandPriority: 14),
            BoroApp(id: "brightness", title: "Brightness", symbol: "sun.max", group: .boro, keywords: ["display", "screen", "dim", "light"],
                    page: .brightness, exists: { BrightnessControl.shared.available }),
            BoroApp(id: "keepawake", title: "Keep Awake", symbol: "cup.and.saucer", group: .boro, keywords: ["caffeine", "sleep", "awake", "coffee"],
                    litSymbol: "cup.and.saucer.fill", lit: { KeepAwake.shared.active }, run: { KeepAwake.shared.toggle() }, inPalette: false),
            BoroApp(id: "theme", title: "Dark / Light", symbol: "circle.lefthalf.filled", group: .boro,
                    keywords: ["theme", "appearance", "mode", "white matte", "dark matte"],
                    run: { ThemeSwitcher.toggle() }, commandTitle: "Switch Dark / Light"),
            BoroApp(id: "edithome", title: "Edit Home", symbol: "slider.horizontal.3", group: .boro, keywords: ["layout", "cards", "arrange", "widgets", "chips"],
                    page: .widgets, run: { withAnimation(BoroModel.openSpring) { BoroModel.shared.editing = true } }, commandTitle: "Edit the Home layout"),
            BoroApp(id: "macapps", title: macAppsTitle, symbol: "square.grid.3x3", group: .boro, keywords: ["launchpad", "applications", "all apps", "mac apps"],
                    closes: true, exists: { macAppsURL != nil },
                    run: { if let u = macAppsURL { NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration()) } }),
        ]
    }

    private static func tool(_ t: ToolsTab) -> BoroApp {
        let words: [String]
        switch t {
        case .calc: words = ["calculator", "math", "sum", "units", "currency", "convert"]
        case .emoji: words = ["symbols", "smiley", "faces"]
        case .notes: words = ["note", "write", "text", "checklist"]
        case .reminders: words = ["todo", "to-do", "due"]
        case .calendar: words = ["month", "events", "holidays", "date"]
        case .apps: words = ["launch", "open", "applications", "apps"]
        case .search: words = ["web", "google", "links", "internet"]
        case .translate: words = ["language", "translation"]
        case .shortcuts: words = ["automation", "run", "siri"]
        case .focus: words = ["do not disturb", "dnd", "quiet"]
        case .timer: words = ["countdown", "stopwatch", "pomodoro", "water", "alarm"]
        case .weather: words = ["forecast", "rain", "temperature", "wind"]
        case .clock: words = ["time zones", "cities", "world"]
        case .screentime: words = ["usage", "hours", "apps", "screen time"]
        case .converter: words = ["image", "picture", "jpg", "png", "heic", "pdf", "ico", "resize", "compress"]
        case .phone: words = ["transfer", "send", "files", "qr", "iphone", "android"]
        case .message: words = ["status", "line", "note on the boro"]
        case .analytics: words = ["plausible", "datafast", "visitors", "website", "traffic"]
        case .revenue: words = ["stripe", "gumroad", "sales", "income", "money"]
        }
        return BoroApp(id: "tool.\(t.rawValue)", title: t.title, symbol: t.symbol, group: .tools, keywords: words + [t.rawValue],
                       extra: "tools", tool: t, page: .tools, run: { ToolsModel.shared.tab = t },
                       commandID: "tools.\(t.rawValue)", commandGroup: "Tools")
    }

    private static func system(_ t: SystemTab) -> BoroApp {
        let title: String, words: [String]
        switch t {
        case .shots: title = "Screenshots"; words = ["screenshot", "capture", "pictures", "ocr", "text in pictures"]
        case .monitor: title = "Monitor"; words = ["cpu", "memory", "ram", "disk", "network", "battery", "stats"]
        case .tools: title = "Mac Tools"; words = ["display off", "lock screen", "clean keyboard", "sleep"]
        case .rings: title = "Rings"; words = ["activity", "keystrokes", "cursor", "minutes"]
        case .stocks: title = "Stocks"; words = ["shares", "prices", "market", "ticker"]
        }
        return BoroApp(id: "system.\(t.rawValue)", title: title, symbol: t.symbol, group: .system, keywords: words,
                       extra: "system", page: .system, run: { SystemPageState.shared.tab = t })
    }

    private static func developer(_ t: DevTab) -> BoroApp {
        let title: String, words: [String]
        switch t {
        case .claude: title = "Claude Usage"; words = ["tokens", "limit", "plan", "cost", "session"]
        case .activity: title = "Activity"; words = ["coding", "streak", "codex", "hours", "models"]
        case .terminal: title = "Terminal"; words = ["shell", "command", "zsh", "run"]
        case .brew: title = "Homebrew"; words = ["brew", "packages", "outdated", "upgrade"]
        }
        let needsBrew = t == .brew
        return BoroApp(id: "dev.\(t.rawValue)", title: title, symbol: t.symbol, group: .developer, keywords: words,
                       extra: "developer", page: .dev, exists: { !needsBrew || Homebrew.available },
                       run: { AppSettings.shared.prefs.dev.lastTab = t })
    }

    /// Launchpad, or the Apps app that took its place in macOS 26.
    private static var macAppsURL: URL? {
        for id in ["com.apple.launchpad.launcher", "com.apple.apps.launcher"] {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return u }
        }
        return nil
    }

    private static var macAppsTitle: String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.launchpad.launcher") != nil ? "Launchpad" : "Mac Apps"
    }

    // MARK: What is showing

    /// Every tile this Mac can use, group by group, the tools in the order chosen in Settings › Tools.
    static func listed(_ p: Prefs, onThisMac: Bool = true) -> [BoroApp] {
        let order = ToolsTab.ordered(p.extras.toolOrder)
        func rank(_ a: BoroApp) -> Int { a.tool.flatMap { order.firstIndex(of: $0) } ?? 0 }
        return BoroApp.Group.allCases.flatMap { g -> [BoroApp] in
            let apps = all.filter { $0.group == g && (!onThisMac || $0.exists()) }
            return g == .tools ? apps.sorted { rank($0) < rank($1) } : apps
        }
    }

    /// Its switch in Settings › Extras is on (or it has none).
    static func extraOn(_ a: BoroApp, _ p: Prefs) -> Bool {
        guard let id = a.extra, let e = Extra.all.first(where: { $0.id == id }) else { return true }
        return e.get(p)
    }

    /// Switched on: its Extras switch is on, and it is not a tool put away in Settings › Tools.
    static func isOn(_ a: BoroApp, _ p: Prefs) -> Bool {
        if let t = a.tool, p.extras.hiddenTools.contains(t.rawValue) { return false }
        return extraOn(a, p)
    }

    /// The settings with this tile switched on, through the same switch Settings › Extras uses.
    static func switchedOn(_ a: BoroApp, in prefs: Prefs) -> Prefs {
        var p = prefs
        if let id = a.extra, let e = Extra.all.first(where: { $0.id == id }) { e.set(&p, true) }
        if let t = a.tool { p.extras.hiddenTools.removeAll { $0 == t.rawValue } }
        return p
    }

    /// The settings with this tile put away. A tool leaves by itself; anything else takes its Extras switch with it.
    static func switchedOff(_ a: BoroApp, in prefs: Prefs) -> Prefs {
        var p = prefs
        if let t = a.tool {
            if !p.extras.hiddenTools.contains(t.rawValue) { p.extras.hiddenTools.append(t.rawValue) }
        } else if let id = a.extra, let e = Extra.all.first(where: { $0.id == id }) {
            e.set(&p, false)
        }
        return p
    }

    /// What the right-click menu calls putting it away, or nil if it cannot be put away.
    static func removeTitle(_ a: BoroApp) -> String? {
        if a.tool != nil { return "Remove from Apps" }
        guard a.extra != nil else { return nil }
        // One switch covers the whole group here, so say so.
        return a.group == .system || a.group == .developer ? "Remove \(a.group.title) from Apps" : "Remove from Apps"
    }

    // MARK: Opening

    /// A click on a tile: a tile that was off is switched on first.
    static func tap(_ a: BoroApp) {
        let s = AppSettings.shared
        if !isOn(a, s.prefs) { s.prefs = switchedOn(a, in: s.prefs) }
        open(a)
    }

    /// Opens it as it is. From the palette the boro stays open until the pointer has visited it.
    static func open(_ a: BoroApp, fromCommand: Bool = false) {
        let m = BoroModel.shared
        if let page = a.page {
            if fromCommand {
                m.openFromCommand(page: page)
            } else {
                withAnimation(BoroModel.openSpring) { m.editing = false; m.page = page }
                if !m.expanded { m.setExpanded(true) }
            }
        }
        a.run()
        AppsState.shared.noteOpened(a.id)
        if a.closes { m.setExpanded(false) }
    }

    /// The Apps button in the top row: the grid, or Home again if the grid is already showing.
    static func toggleGrid() {
        let m = BoroModel.shared
        withAnimation(BoroModel.openSpring) {
            m.editing = false
            m.page = m.page == .apps ? .widgets : .apps
        }
    }

    // MARK: Search

    /// Tiles that match what was typed, best first. Words that start with it come before words that
    /// only contain it; if nothing contains it, a loose match on the names is tried (typing slips).
    static func search(_ query: String, in apps: [BoroApp]) -> [BoroApp] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return apps }
        func words(_ s: String) -> [String] { s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) }
        func score(_ a: BoroApp) -> Int? {
            var best: Int?
            func take(_ v: Int) { best = max(best ?? 0, v) }
            for name in Set([a.title.lowercased(), L(a.title).lowercased()]) {
                if name.hasPrefix(q) { take(100) }
                else if words(name).contains(where: { $0.hasPrefix(q) }) { take(80) }
                else if name.contains(q) { take(60) }
            }
            for k in a.keywords.map({ $0.lowercased() }) {
                if k.hasPrefix(q) || words(k).contains(where: { $0.hasPrefix(q) }) { take(50) }
                else if k.contains(q) { take(40) }
            }
            for g in Set([a.group.title.lowercased(), L(a.group.title).lowercased()]) where g.hasPrefix(q) { take(30) }
            return best
        }
        var hits = apps.enumerated().compactMap { i, a in score(a).map { (a, $0, i) } }
        if hits.isEmpty {
            hits = apps.enumerated().compactMap { i, a in FuzzyMatch.score(q, L(a.title)).map { (a, $0, i) } }
        }
        return hits.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }.map(\.0)
    }

    // MARK: Command palette

    /// One palette entry for each tile whose Extras switch is on. A tool put away in Settings › Tools
    /// stays here, as it always did.
    static func commands() -> [PaletteCommand] {
        let p = AppSettings.shared.prefs
        return listed(p).filter { $0.inPalette && extraOn($0, p) }.enumerated().map { i, a in
            PaletteCommand(id: a.commandID ?? "app.\(a.id)", title: a.commandTitle ?? "Open \(a.title)", symbol: a.symbol,
                           keywords: a.keywords + [a.title, a.group.title], group: a.commandGroup ?? "Apps",
                           priority: a.commandPriority ?? 40 + i) { open(a, fromCommand: true) }
        }
    }

    // MARK: Debug channel (only with --debug); returns true if handled.

    static func debug(_ cmd: String) -> Bool {
        let parts = cmd.split(separator: ":", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        let m = BoroModel.shared
        switch parts.first ?? "" {
        case "apps":   // the grid, kept open
            m.pinned = true
            withAnimation(BoroModel.openSpring) { m.editing = false; m.page = .apps }
            m.setExpanded(true)
        case "apps-button": toggleGrid()   // what the top-row button does
        case "apps-query": AppsState.shared.query = arg
        case "apps-tap":   // apps-tap:<id>  a click on that tile
            if let a = all.first(where: { $0.id == arg }) { tap(a) }
        case "apps-off":   // apps-off:<id>  the right-click "Remove from Apps"
            if let a = all.first(where: { $0.id == arg }) { AppSettings.shared.prefs = switchedOff(a, in: AppSettings.shared.prefs) }
        case "apps-dump":
            let p = AppSettings.shared.prefs
            let rows: [[String: Any]] = listed(p, onThisMac: false).map { ["id": $0.id, "title": $0.title, "group": $0.group.rawValue, "on": isOn($0, p), "here": $0.exists()] }
            let out: [String: Any] = ["apps": rows, "recents": AppsState.shared.recents, "query": AppsState.shared.query,
                                      "found": search(AppsState.shared.query, in: listed(p)).map(\.id),
                                      "page": "\(m.page)", "expanded": m.expanded, "editing": m.editing,
                                      "tool": ToolsModel.shared.tab.rawValue, "systemTab": SystemPageState.shared.tab.rawValue, "devTab": p.dev.lastTab.rawValue,
                                      "commands": commands().map(\.id)]
            try? FileManager.default.createDirectory(at: DebugChannel.snapshotDir, withIntermediateDirectories: true)
            try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]).write(to: DebugChannel.snapshotDir.appendingPathComponent("apps-dump.json"))
        default: return false
        }
        return true
    }
}

/// What the page remembers: the search text, and the tiles opened last.
@Observable @MainActor
final class AppsState {
    static let shared = AppsState()
    static let recentsKey = "BoroApps.recents"
    static let recentsLimit = 8

    var query = ""
    private(set) var recents: [String]

    private init() { recents = Env.defaults.stringArray(forKey: Self.recentsKey) ?? [] }

    func noteOpened(_ id: String) {
        var r = recents
        r.removeAll { $0 == id }
        r.insert(id, at: 0)
        recents = Array(r.prefix(Self.recentsLimit))
        Env.defaults.set(recents, forKey: Self.recentsKey)
    }
}

// MARK: - The page

struct AppsPage: View {
    let theme: Theme
    @Bindable private var state = AppsState.shared
    private let settings = AppSettings.shared
    @FocusState private var focused: Bool
    /// What the card shows. Everything, until a line on the left is picked.
    @State private var filter: Filter = .all

    enum Filter: Hashable { case recent, all, group(BoroApp.Group), more }

    static let columns = 7
    private let grid = Array(repeating: GridItem(.flexible(minimum: 40), spacing: 2), count: AppsPage.columns)

    var body: some View {
        let p = settings.prefs
        let apps = BoroApps.listed(p)
        let on = apps.filter { BoroApps.isOn($0, p) }
        let off = apps.filter { !BoroApps.isOn($0, p) }
        let recent = state.recents.compactMap { id in on.first { $0.id == id } }
        let q = state.query.trimmingCharacters(in: .whitespaces)
        let found = q.isEmpty ? [] : BoroApps.search(q, in: apps)
        // A line that is no longer there (the last recent one, the last tile under More apps) falls back to everything.
        let shown: Filter = {
            switch filter {
            case .recent: return recent.isEmpty ? .all : .recent
            case .more: return off.isEmpty ? .all : .more
            case .group(let g): return on.contains { $0.group == g } ? .group(g) : .all
            case .all: return .all
            }
        }()
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if !recent.isEmpty { line("Recent", recent.count, .recent, shown, q) }
                line("All", on.count, .all, shown, q)
                ForEach(BoroApp.Group.allCases) { g in
                    let n = on.filter { $0.group == g }.count
                    if n > 0 { line(g.title, n, .group(g), shown, q) }
                }
                if !off.isEmpty { line("More apps", off.count, .more, shown, q) }
                Spacer(minLength: 0)
                Button { AppDelegate.shared?.showSettings(page: .extras) } label: {
                    Text(L("Switch apps on and off in Settings › Extras")).font(.system(size: 10)).foregroundStyle(theme.ink3)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 9)
            }
            .frame(width: 118)
            VStack(alignment: .leading, spacing: 8) {
                InkField(theme: theme, placeholder: "Search apps, press Return to open the first", text: $state.query, focus: $focused) {
                    if let first = found.first { BoroApps.tap(first) }
                }
                InkCard(theme: theme, pad: 6) {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !q.isEmpty {
                                if found.isEmpty {
                                    Text(String(format: L("No app matches “%@”"), q)).font(.system(size: 11.5)).foregroundStyle(theme.ink3).padding(8)
                                } else {
                                    // Return opens the first one, so it is the one that is lit.
                                    tiles(found, p, picked: found.first?.id)
                                }
                            } else {
                                switch shown {
                                case .recent: tiles(recent, p)
                                case .group(let g): tiles(on.filter { $0.group == g }, p)
                                case .more: more(off, p)
                                case .all:
                                    tiles(on, p)
                                    if !off.isEmpty { more(off, p) }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(.bottom, 14)
        .onAppear { state.query = ""; filter = .all; focused = true }
    }

    private func line(_ title: String, _ count: Int, _ f: Filter, _ shown: Filter, _ q: String) -> some View {
        InkSideRow(theme: theme, title: title, detail: "\(count)", selected: q.isEmpty && shown == f) {
            state.query = ""
            filter = f
        }
    }

    /// The tiles that are switched off: a click adds one and opens it.
    private func more(_ list: [BoroApp], _ p: Prefs) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L("More apps")).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.ink2)
                Text(L("Click one to add it")).font(.system(size: 11)).foregroundStyle(theme.ink3)
            }
            .padding(.horizontal, 8).padding(.top, 4)
            tiles(list, p)
        }
    }

    private func tiles(_ list: [BoroApp], _ p: Prefs, picked: String? = nil) -> some View {
        LazyVGrid(columns: grid, spacing: 2) {
            ForEach(list) { AppTile(app: $0, theme: theme, on: BoroApps.isOn($0, p), picked: $0.id == picked) }
        }
    }
}

struct AppTile: View {
    let app: BoroApp
    let theme: Theme
    /// False for a tile that is still to be added: a click switches it on and opens it.
    let on: Bool
    /// The tile Return opens.
    var picked = false
    @State private var hover = false

    var body: some View {
        let lit = app.lit()
        Button { BoroApps.tap(app) } label: {
            VStack(spacing: 3) {
                Image(systemName: lit ? (app.litSymbol ?? app.symbol) : app.symbol)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(theme.ink.opacity(on ? 1 : 0.45))
                    .frame(height: 20)
                    .overlay(alignment: .topTrailing) {
                        if !on { Image(systemName: "plus.circle.fill").font(.system(size: 10)).foregroundStyle(theme.ink2).offset(x: 10, y: -3) }
                    }
                Text(L(app.title)).font(.system(size: 10.5, weight: lit || picked ? .medium : .regular))
                    .foregroundStyle(hover || lit || picked ? theme.ink : (on ? theme.ink2 : theme.ink3))
                    .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity).frame(height: 42)
            // Lit while it is on (Keep Awake), picked, or under the pointer.
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(lit || picked ? theme.select : (hover ? theme.fill : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hover = $0 }
        .contextMenu {
            if app.id == "keepawake" { KeepAwakeContextMenu() }
            if on, let title = BoroApps.removeTitle(app) {
                Button(L(title)) { AppSettings.shared.prefs = BoroApps.switchedOff(app, in: AppSettings.shared.prefs) }
            }
        }
        .help(on ? L(app.title) : String(format: L("Add %@ to Apps"), L(app.title)))
        .accessibilityLabel(L(app.title))
        .accessibilityHint(on ? "" : L("Adds it to Apps and opens it"))
    }
}

// MARK: - Self-test

/// `Boro --apps-selftest`: checks the list behind the Apps page without opening anything.
enum AppsSelfTest {
    @MainActor static func run() -> Never {
        var lines: [String] = [], failures = 0
        func check(_ name: String, _ ok: Bool) { lines.append((ok ? "PASS " : "FAIL ") + name); if !ok { failures += 1 } }
        let all = BoroApps.all
        let d = Prefs()
        let f = Prefs.firstInstall(notch: true)

        check("every tile has its own id", Set(all.map(\.id)).count == all.count)
        check("every tool has one tile", ToolsTab.allCases.allSatisfy { t in all.filter { $0.tool == t }.count == 1 })
        check("every System tab has one tile", SystemTab.allCases.allSatisfy { t in all.filter { $0.id == "system.\(t.rawValue)" }.count == 1 })
        check("every Developer tab has one tile", DevTab.allCases.allSatisfy { t in all.filter { $0.id == "dev.\(t.rawValue)" }.count == 1 })
        check("every tile names a switch that Settings › Extras has", all.allSatisfy { a in a.extra == nil || Extra.all.contains { $0.id == a.extra } })
        check("the pages group of Extras is all here", Extra.all.filter { $0.group == .pages }.allSatisfy { e in all.contains { $0.extra == e.id } })
        check("no tile opens the grid itself", !all.contains { $0.page == .apps })
        check("the pages reached through Apps are tiles", BoroApps.pages.allSatisfy { pg in all.contains { $0.page == pg } })
        check("no two tiles share a name", Set(all.map(\.title)).count == all.count)

        // Saved settings fall back to the defaults: everything is on, so an update hides nothing.
        let listedAll = BoroApps.listed(d, onThisMac: false)
        check("the list is every tile, once", listedAll.count == all.count && Set(listedAll.map(\.id)).count == all.count)
        check("defaults: every tile is on", listedAll.allSatisfy { BoroApps.isOn($0, d) })
        // A brand-new install: the essentials only, the rest waits under More apps.
        check("new install: tiles with a switch are off", all.filter { $0.extra != nil }.allSatisfy { !BoroApps.isOn($0, f) })
        check("new install: tiles without a switch are on", all.filter { $0.extra == nil }.allSatisfy { BoroApps.isOn($0, f) })

        for a in all where a.extra != nil {
            let on = BoroApps.switchedOn(a, in: f)
            check("\(a.id): a click switches it on", BoroApps.isOn(a, on))
            check("\(a.id): it can be put away again", !BoroApps.isOn(a, BoroApps.switchedOff(a, in: on)))
        }
        if let calc = all.first(where: { $0.id == "tool.calc" }), let notes = all.first(where: { $0.id == "tool.notes" }),
           let shots = all.first(where: { $0.id == "system.shots" }), let mirror = all.first(where: { $0.id == "mirror" }) {
            let p = BoroApps.switchedOn(calc, in: f)
            check("a tool switched on brings the other tools with it", BoroApps.isOn(notes, p))
            check("a tool switched on leaves the other switches alone", !BoroApps.isOn(shots, p) && !BoroApps.isOn(mirror, p))
            let hidden = BoroApps.switchedOff(calc, in: d)
            check("a tool put away leaves by itself", !BoroApps.isOn(calc, hidden) && BoroApps.isOn(notes, hidden) && hidden.toolsTab)
            check("a tool put away is the one Settings › Tools hides", hidden.extras.hiddenTools == ["calc"])
            check("a tool put away comes back with a click", BoroApps.isOn(calc, BoroApps.switchedOn(calc, in: hidden)))
            check("System on: the screenshot shelf comes with it, as in Extras", BoroApps.switchedOn(shots, in: f).screenshotShelf)
            check("Mirror put away is the Extras switch", !BoroApps.switchedOff(mirror, in: d).extras.mirror)
        } else { check("the tiles the checks need are there", false) }
        check("tiles without a switch cannot be put away", all.filter { $0.extra == nil }.allSatisfy { BoroApps.removeTitle($0) == nil && BoroApps.switchedOff($0, in: d) == d })

        // The order of the tools follows Settings › Tools.
        var o = d; o.extras.toolOrder = ["timer", "calc"]
        let tools = BoroApps.listed(o, onThisMac: false).filter { $0.group == .tools }.map(\.id)
        check("the tools follow the order in Settings › Tools", Array(tools.prefix(2)) == ["tool.timer", "tool.calc"] && tools.count == ToolsTab.allCases.count)

        // Search.
        func first(_ q: String) -> String? { BoroApps.search(q, in: listedAll).first?.id }
        check("search: calc finds the Calculator", first("calc") == "tool.calc")
        check("search: a word inside a name counts", first("clock") == "tool.clock")
        check("search: Terminal", first("term") == "dev.terminal")
        check("search: a keyword finds its tile", first("stripe") == "tool.revenue" && first("cpu") == "system.monitor" && first("launchpad") == "macapps")
        check("search: a group name finds its tiles", Set(BoroApps.search("developer", in: listedAll).map(\.group)) == [.developer])
        check("search: a name comes before a keyword", first("screen") == "tool.screentime" || first("screen") == "system.shots")
        check("search: a typing slip still finds it", first("calcultor") == "tool.calc")
        check("search: nonsense finds nothing", BoroApps.search("qzxjv", in: listedAll).isEmpty)
        check("search: nothing typed keeps every tile", BoroApps.search("  ", in: listedAll).count == listedAll.count)

        // The palette's entries: the ids the palette had before are kept.
        let ids = all.filter(\.inPalette).map { $0.commandID ?? "app.\($0.id)" }
        check("palette: every entry has its own id", Set(ids).count == ids.count)
        check("palette: the tools keep their ids", ToolsTab.allCases.allSatisfy { ids.contains("tools.\($0.rawValue)") })
        check("palette: Today and Prompter keep their ids", ids.contains("tab.Today") && ids.contains("tab.Prompter"))

        print(lines.joined(separator: "\n"))
        print(failures == 0 ? "All \(lines.count) apps checks passed." : "\(failures) of \(lines.count) apps checks FAILED.")
        exit(failures == 0 ? 0 : 1)
    }
}
