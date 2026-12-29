import Foundation

// MARK: feat/extras
// Preferences for the newer features (tool order, screen time, game mode, greetings, displays...).
// Kept in one nested struct so Settings.swift only gains a single field. Every default keeps the
// app exactly as it was: anything that changes the boro, runs in the background or uses the
// network starts switched off.

/// Extra colours for the boro on top of Dark / White Matte. `classic` is the original look.
enum BoroSkin: String, Codable, CaseIterable, Identifiable {
    case classic, graphite, midnight, forest, plum, espresso, sand, mist
    var id: String { rawValue }
}

/// Which display the boro lives on.
enum BoroDisplay: String, Codable, CaseIterable, Identifiable {
    /// The display with the menu bar (the original behaviour).
    case main
    /// Follows the pointer: the boro moves to a display when the pointer reaches it.
    case pointer
    var id: String { rawValue }
    var title: String { self == .main ? "Main display" : "Display with the pointer" }
}

enum GameStatsCorner: String, Codable, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }
}

struct ExtraPrefs: Codable, Equatable {
    // Tools bar
    var toolOrder: [String] = []          // raw ToolsTab names; empty = built-in order
    var hiddenTools: [String] = []
    // Boro
    var skin: BoroSkin = .classic       // with Dark Matte
    var lightSkin: BoroSkin = .classic  // with White Matte
    var closedOpacity = 100.0             // % of the closed boro's fill (40...100)
    var display: BoroDisplay = .main
    var greetings = false
    var gameMode = false                  // hide the boro while a game is full screen
    var gameStats = false                 // small CPU / GPU / RAM / network / time bar
    var gameStatsCorner: GameStatsCorner = .topLeft
    var gameStatsOnlyInGames = false
    var gameApps: [String] = []           // bundle ids added by hand
    // Time
    var screenTime = false
    var screenTimeLimit = 0               // minutes a day; 0 = no nudge
    var waterMinutes = 0                  // 0 = off
    var pomodoro = false                  // sessions with a long break after the last one
    var pomodoroSessions = 4
    var pomodoroLongBreak = 15
    // Calendar
    var holidayRegion = ""                // "" = off
    var calendarCountdown = false         // countdown beside the boro in the last minutes
    // Phone transfer
    var dropRequirePIN = true
    // Welcome tour
    var welcomeSeen = false
    // MARK: feat/first-install - what shows in the open boro. On here, as it always was, so saved
    // settings keep everything; a brand-new install starts with these off (FirstInstall.swift).
    // feat/apps: these are tiles on the Apps page now; off, the tile waits under More apps.
    var systemTab = true                  // the System page (Screenshots, Monitor, Mac Tools, Rings, Stocks)
    var mirror = true                     // the Mirror
    var prompter = true                   // the Teleprompter

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ExtraPrefs()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? def }
        toolOrder = v(.toolOrder, d.toolOrder)
        hiddenTools = v(.hiddenTools, d.hiddenTools)
        skin = v(.skin, d.skin)
        lightSkin = v(.lightSkin, d.lightSkin)
        closedOpacity = v(.closedOpacity, d.closedOpacity)
        display = v(.display, d.display)
        greetings = v(.greetings, d.greetings)
        gameMode = v(.gameMode, d.gameMode)
        gameStats = v(.gameStats, d.gameStats)
        gameStatsCorner = v(.gameStatsCorner, d.gameStatsCorner)
        gameStatsOnlyInGames = v(.gameStatsOnlyInGames, d.gameStatsOnlyInGames)
        gameApps = v(.gameApps, d.gameApps)
        screenTime = v(.screenTime, d.screenTime)
        screenTimeLimit = v(.screenTimeLimit, d.screenTimeLimit)
        waterMinutes = v(.waterMinutes, d.waterMinutes)
        pomodoro = v(.pomodoro, d.pomodoro)
        pomodoroSessions = v(.pomodoroSessions, d.pomodoroSessions)
        pomodoroLongBreak = v(.pomodoroLongBreak, d.pomodoroLongBreak)
        holidayRegion = v(.holidayRegion, d.holidayRegion)
        calendarCountdown = v(.calendarCountdown, d.calendarCountdown)
        dropRequirePIN = v(.dropRequirePIN, d.dropRequirePIN)
        welcomeSeen = v(.welcomeSeen, d.welcomeSeen)
        systemTab = v(.systemTab, d.systemTab)
        mirror = v(.mirror, d.mirror)
        prompter = v(.prompter, d.prompter)
    }
}

// MARK: - Which tools are shown, and in what order

extension ToolsTab {
    /// Built-in order with the user's order applied. Tools added by an update go to the end.
    static func ordered(_ saved: [String]) -> [ToolsTab] {
        var out: [ToolsTab] = []
        for t in saved.compactMap(ToolsTab.init(rawValue:)) where !out.contains(t) { out.append(t) }
        return out + allCases.filter { !out.contains($0) }
    }

    @MainActor static var ordered: [ToolsTab] { ordered(AppSettings.shared.prefs.extras.toolOrder) }

    /// The tools in the bar. Never empty, so the page always has something to show.
    @MainActor static var visible: [ToolsTab] {
        let hidden = Set(AppSettings.shared.prefs.extras.hiddenTools)
        let list = ordered.filter { !hidden.contains($0.rawValue) }
        return list.isEmpty ? [.calc] : list
    }

    @MainActor static func setHidden(_ t: ToolsTab, _ hide: Bool) {
        var p = AppSettings.shared.prefs
        p.extras.hiddenTools.removeAll { $0 == t.rawValue }
        if hide { p.extras.hiddenTools.append(t.rawValue) }
        AppSettings.shared.prefs = p
        if hide, ToolsModel.shared.tab == t { ToolsModel.shared.tab = visible.first ?? .calc }
    }

    @MainActor static func move(_ t: ToolsTab, by delta: Int) {
        var order = ordered
        guard let i = order.firstIndex(of: t) else { return }
        let j = i + delta
        guard j >= 0, j < order.count else { return }
        order.swapAt(i, j)
        AppSettings.shared.prefs.extras.toolOrder = order.map(\.rawValue)
    }
}
