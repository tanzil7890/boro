import AppKit
import SwiftUI

// MARK: feat/extras - test hooks for the newer features. Reached through ToolsDebug.run, so they only
// exist in isolated test instances (never in the real app).

@MainActor
enum ExtrasDebug {
    /// Returns true when the command was one of ours.
    static func run(_ cmd: String, _ arg: String) -> Bool {
        switch cmd {
        case "extras-units": units()
        case "extras-core": core()
        case "extras-cal": calendarChecks()
        case "extras-more": moreChecks()
        case "extras-stats": statsChecks()
        case "extras-coding": codingChecks()
        case "coding-time": codingTime()
        case "extras-boro": boroChecks()
        case "extras-lang": languageChecks()
        case "new-event-snap": newEventPicture(arg)
        case "skin", "opacity", "game-bar", "game-snap", "tour", "greet", "line": boro(cmd, arg)
        case "analytics-connect", "analytics-range", "analytics-live", "revenue-connect", "revenue-range", "stats-info": stats(cmd, arg)
        case "time-demo", "message-demo", "convert-demo", "shelf-demo", "notes-demo", "pomodoro-demo", "phone-start", "phone-stop", "phone-share", "phone-info": demo(cmd, arg)
        case "cal-demo":   // a subscribed calendar, holidays and one new event, without any network
            AppSettings.shared.prefs.extras.holidayRegion = "us"
            let day = ISO8601DateFormatter().string(from: Date()).prefix(10).replacingOccurrences(of: "-", with: "")
            CalendarFeeds.shared.loadForTesting(name: "Team", ics: "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:a\nSUMMARY:Sprint planning\nDTSTART:\(day)T170000Z\nDURATION:PT1H\nRRULE:FREQ=WEEKLY\nEND:VEVENT\nEND:VCALENDAR")
            _ = MonthCalendarService.shared.create(title: "Coffee with Ana", start: Date().addingTimeInterval(1500), minutes: 30, calendarID: nil)
        case "reminder-due": RemindersService.shared.add(arg, due: ReminderDue.tomorrow.date(picked: Date()), dateOnly: true)
        case "tools-hide": if let t = ToolsTab(rawValue: arg) { ToolsTab.setHidden(t, true) }
        case "tools-show": if let t = ToolsTab(rawValue: arg) { ToolsTab.setHidden(t, false) }
        case "link-add": LinksStore.shared.add(arg)
        case "clock-add":
            WorldClockStore.shared.loadIfNeeded()
            if let c = WorldCities.search(arg).first { WorldClockStore.shared.add(c) }
        default: return false
        }
        return true
    }

    /// Collects pass / fail lines and writes them as a report.
    struct Checks {
        private(set) var lines: [String] = []
        private(set) var failed = 0
        mutating func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
            if !ok { failed += 1 }
            let d = detail()
            lines.append((ok ? "PASS  " : "FAIL  ") + name + (d.isEmpty ? "" : "  (\(d))"))
        }
        mutating func equal<T: Equatable>(_ name: String, _ got: T, _ want: T) { check(name, got == want, got == want ? "" : "got \(got), want \(want)") }
        @MainActor func report(_ name: String) {
            ToolsDebug.report(name, lines.joined(separator: "\n") + "\n\(lines.count - failed) of \(lines.count) passed\n")
        }
    }

    private static func convert(_ s: String) -> String {
        switch CalcEngine.evaluate(s, ans: 42, degrees: false, rates: ["USD": 1, "GBP": 0.75, "CUP": 24]) {
        case .value(_, let d): return d
        case .conversion(let d, _, _): return d
        case .error(let m): return "ERROR(\(m))"
        case .empty: return "(empty)"
        }
    }

    private static func units() {
        var c = Checks()
        c.equal("litres to millilitres", convert("2 l to ml"), "2 L = 2,000 mL")
        c.equal("gallon to litres", convert("1 gal to l"), "1 gal = 3.785411784 L")
        c.equal("fluid ounces", convert("8 fl oz to cups"), "8 fl oz = 1 cup")
        c.equal("cubic metre", convert("1 m3 in litres"), "1 m³ = 1,000 L")
        c.equal("UK pint", convert("1 uk pint to ml"), "1 UK pt = 568.26125 mL")
        c.equal("km/h to mph", convert("100 km/h to mph"), "100 km/h = 62.1371192237 mph")
        c.equal("mph to km/h", convert("60 mph to km/h"), "60 mph = 96.56064 km/h")
        c.equal("m/s to km/h", convert("10 m/s to km/h"), "10 m/s = 36 km/h")
        c.equal("knots", convert("10 knots to km/h"), "10 kn = 18.52 km/h")
        c.equal("mixed kinds", convert("5 km/h to l"), "ERROR(Cannot convert speed to volume)")
        c.equal("Cuban peso is still a currency", convert("24 cup to usd"), "24 CUP = 1.00 USD")
        c.equal("plain division still works", convert("10/4"), "2.5")
        c.report("extras-units")
    }

    private static func core() {
        var c = Checks()
        // Settings from an older version keep their values, and the new struct starts at its defaults.
        let old = #"{"timerMinutes":45,"theme":"whiteMatte","cardOrder":["weather","timer"],"hiddenCards":["timer"]}"#
        let p = try? JSONDecoder().decode(Prefs.self, from: Data(old.utf8))
        c.equal("old settings: timer length kept", p?.timerMinutes, 45)
        c.equal("old settings: theme kept", p?.theme, .whiteMatte)
        c.equal("old settings: extras at defaults", p?.extras, ExtraPrefs())
        // Home cards: newer cards stay off until somebody adds one
        let shown = { (p: Prefs?) in p.map { q in q.cardOrder.filter { !q.hiddenCards.contains($0) } } }
        c.equal("old settings: Home has the same cards", shown(p), [.weather, .nowPlaying, .calendar, .football, .claude])
        c.equal("new install: Home has the same cards", shown(Prefs()), [.nowPlaying, .weather, .calendar, .timer, .football, .claude])
        c.equal("empty settings: same as a new install", shown(try? JSONDecoder().decode(Prefs.self, from: Data("{}".utf8))), shown(Prefs()))
        var added = Prefs(); added.hiddenCards = [.clips, .note, .screenTime]
        let again = (try? JSONEncoder().encode(added)).flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) }
        c.equal("an added card is still there next time", again?.hiddenCards, [.clips, .note, .screenTime])
        let partial = #"{"extras":{"waterMinutes":60,"skin":"not-a-skin","unknown":1}}"#
        let q = try? JSONDecoder().decode(Prefs.self, from: Data(partial.utf8))
        c.equal("partial extras: value read", q?.extras.waterMinutes, 60)
        c.equal("partial extras: unknown skin falls back", q?.extras.skin, .classic)
        var rt = Prefs(); rt.extras.toolOrder = ["timer", "calc"]; rt.extras.closedOpacity = 60
        let back = (try? JSONEncoder().encode(rt)).flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) }
        c.equal("settings survive a save and load", back, rt)
        // Tool order
        c.equal("saved order first, new tools last", Array(ToolsTab.ordered(["timer", "gone", "calc", "timer"]).prefix(3)), [.timer, .calc, .emoji])
        c.equal("every tool present once", Set(ToolsTab.ordered(["timer"])).count, ToolsTab.allCases.count)
        // Search keys
        c.equal("ninth engine is Command 9", SearchEngines.digit(8), "9")
        c.equal("tenth engine is Command 0", SearchEngines.digit(9), "0")
        c.equal("no key after the tenth", SearchEngines.digit(10), nil)
        // Links
        c.equal("bare address gets https", LinksStore.webURL("example.com/a")?.absoluteString, "https://example.com/a")
        c.check("file links refused", LinksStore.webURL("file:///etc/passwd") == nil)
        c.check("javascript links refused", LinksStore.webURL("javascript:alert(1)") == nil)
        c.check("sentences refused", LinksStore.webURL("not a link. really") == nil)
        c.equal("link title", LinksStore.title(for: URL(string: "https://www.example.com/docs/guide")!), "example.com/…/guide")
        // World clock
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!, la = TimeZone(identifier: "America/Los_Angeles")!, tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let when = Date(timeIntervalSince1970: 1_767_225_600)   // 2026-01-01 00:00 UTC
        c.equal("Kolkata from UTC", WorldCities.offset(kolkata, from: .gmt, at: when), "+5:30 h")
        c.equal("Los Angeles is a day behind", WorldCities.dayShift(la, from: .gmt, at: when), -1)
        c.equal("Tokyo from Los Angeles is a day ahead", WorldCities.dayShift(tokyo, from: la, at: when), 1)
        c.equal("search finds Mumbai", WorldCities.search("mumb").first?.zone, "Asia/Kolkata")
        // Weather: nulls are skipped, times use the forecast's own offset
        let json: [String: Any] = ["utc_offset_seconds": 19800,
                                   "current": ["relative_humidity_2m": 55, "wind_speed_10m": 12.4],
                                   "hourly": ["time": ["2026-01-01T05:30", "2026-01-01T06:30"], "temperature_2m": [10.5, NSNull()], "weather_code": [3, 3], "is_day": [0, 1]],
                                   "daily": ["time": ["2026-01-01"], "temperature_2m_max": [20.0], "temperature_2m_min": [9.0], "weather_code": [61], "uv_index_max": [6.2]]]
        let w = WeatherParser.parse(json)
        c.equal("hour with no temperature skipped", w.hours.count, 1)
        c.equal("hour is the right instant", w.hours.first?.time, when)
        c.equal("humidity", w.humidity, 55)
        c.equal("UV label", w.uvMax.map(WeatherParser.uvLabel), "High")
        c.equal("one day", w.days.count, 1)
        c.report("extras-core")
    }
}
