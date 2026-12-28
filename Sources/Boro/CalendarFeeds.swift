import AppKit
import SwiftUI
import Observation

// MARK: feat/extras - calendars by link (.ics / webcal), read-only.
// Links can hold a private token, so they are kept in an owner-only file and only the host is shown again.
// A feed is fetched when the Calendar tool opens, at most once an hour. Nothing runs otherwise.

struct ICSRule: Equatable, Sendable {
    enum Frequency: String, Sendable { case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY" }
    struct ByDay: Equatable, Sendable { var ordinal: Int; var weekday: Int }   // weekday: 1 = Sunday
    var frequency: Frequency
    var interval = 1
    var count: Int?
    var until: Date?
    var byDay: [ByDay] = []
    var byMonthDay: [Int] = []
    var byMonth: [Int] = []
    var bySetPos: [Int] = []
}

struct ICSEvent: Equatable, Sendable {
    var uid = ""
    var title = "Event"
    var start = Date.distantPast
    var end = Date.distantPast
    var allDay = false
    var timeZone = TimeZone.current
    var linkText = ""            // URL, location and notes: only searched for a meeting link
    var rule: ICSRule?
    var excluded: Set<Date> = []
    var recurrenceID: Date?
}

enum ICSParser {
    static let maxEvents = 20_000

    /// Parses the VEVENTs of an iCalendar file. Anything it does not understand is skipped.
    static func parse(_ text: String) -> [ICSEvent] {
        // Long lines are folded: a line starting with a space or tab continues the one before.
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            if let f = raw.first, f == " " || f == "\t", !lines.isEmpty { lines[lines.count - 1] += raw.dropFirst() } else { lines.append(String(raw)) }
        }
        var out: [ICSEvent] = []
        var current: ICSEvent?
        var depth = 0                 // inside an alarm or another nested block
        var cancelled = false, hasEnd = false
        var duration: TimeInterval?
        for line in lines {
            guard let colon = valueStart(line) else { continue }
            let head = line[line.startIndex..<colon].uppercased()
            let value = String(line[line.index(after: colon)...])
            let parts = head.split(separator: ";").map(String.init)
            let name = parts.first ?? ""
            if name == "BEGIN" {
                if value.uppercased() == "VEVENT" { current = ICSEvent(); depth = 0; cancelled = false; hasEnd = false; duration = nil } else if current != nil { depth += 1 }
                continue
            }
            if name == "END" {
                if value.uppercased() == "VEVENT" {
                    if var e = current, !cancelled, e.start > .distantPast {
                        if !hasEnd {
                            if let duration { e.end = e.start.addingTimeInterval(duration) }
                            else { e.end = e.allDay ? calendar(e.timeZone).date(byAdding: .day, value: 1, to: e.start) ?? e.start : e.start }
                        }
                        if e.end < e.start { e.end = e.start }
                        out.append(e)
                        if out.count >= maxEvents { return out }
                    }
                    current = nil
                } else if depth > 0 { depth -= 1 }
                continue
            }
            guard current != nil, depth == 0 else { continue }
            // Parameters keep their own spelling (time zone names are case sensitive).
            let params = parameters(String(line[line.startIndex..<colon]))
            switch name {
            case "UID": current?.uid = value
            case "SUMMARY": let t = unescape(value).trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { current?.title = String(t.prefix(300)) }
            case "STATUS": cancelled = value.uppercased() == "CANCELLED"
            case "DTSTART":
                if let d = date(value, params) { current?.start = d.date; current?.allDay = d.allDay; current?.timeZone = d.zone }
            case "DTEND":
                if let d = date(value, params) { current?.end = d.date; hasEnd = true }
            case "DURATION": duration = seconds(value)
            case "RECURRENCE-ID": current?.recurrenceID = date(value, params)?.date
            case "EXDATE":
                let dates = value.split(separator: ",").compactMap { date(String($0), params)?.date }
                current?.excluded.formUnion(dates)
            case "RRULE":
                let zone = current?.timeZone ?? .current
                current?.rule = rule(value, zone: zone)
            case "URL", "LOCATION", "DESCRIPTION", "X-GOOGLE-CONFERENCE":
                let text = (current?.linkText ?? "") + " " + unescape(String(value.prefix(8000)))
                if text.count < 40_000 { current?.linkText = text }
            default: break
            }
        }
        // A changed instance of a repeating event replaces the one it stands for.
        var replaced: [String: Set<Date>] = [:]
        for e in out { if let r = e.recurrenceID { replaced[e.uid, default: []].insert(r) } }
        for i in out.indices where out[i].rule != nil && out[i].recurrenceID == nil {
            if let dates = replaced[out[i].uid] { out[i].excluded.formUnion(dates) }
        }
        return out
    }

    /// The colon that ends the property name and its parameters (quoted parameter values may contain colons).
    private static func valueStart(_ line: String) -> String.Index? {
        var quoted = false
        for i in line.indices {
            if line[i] == "\"" { quoted.toggle() } else if line[i] == ":", !quoted { return i }
        }
        return nil
    }

    private static func parameters(_ head: String) -> [String: String] {
        var out: [String: String] = [:]
        for p in head.split(separator: ";").dropFirst() {
            let kv = p.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { out[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return out
    }

    private static func unescape(_ s: String) -> String {
        var out = "", escaped = false
        for c in s {
            if escaped { out.append(c == "n" || c == "N" ? "\n" : c); escaped = false } else if c == "\\" { escaped = true } else { out.append(c) }
        }
        return out
    }

    static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// 20260105, 20260105T090000, 20260105T090000Z, with an optional TZID.
    static func date(_ value: String, _ params: [String: String]) -> (date: Date, allDay: Bool, zone: TimeZone)? {
        let v = value.trimmingCharacters(in: .whitespaces)
        let digits = v.filter(\.isNumber)
        guard digits.count == 8 || digits.count == 14, let year = Int(digits.prefix(4)), let month = Int(digits.dropFirst(4).prefix(2)),
              let day = Int(digits.dropFirst(6).prefix(2)), (1...12).contains(month), (1...31).contains(day) else { return nil }
        var parts = DateComponents(year: year, month: month, day: day)
        if digits.count == 8 {
            guard let d = calendar(.current).date(from: parts) else { return nil }
            return (d, true, .current)
        }
        parts.hour = Int(digits.dropFirst(8).prefix(2)); parts.minute = Int(digits.dropFirst(10).prefix(2)); parts.second = Int(digits.suffix(2))
        let zone = v.hasSuffix("Z") ? TimeZone(identifier: "UTC")! : (params["TZID"].flatMap(TimeZone.init(identifier:)) ?? .current)
        guard let d = calendar(zone).date(from: parts) else { return nil }
        return (d, false, zone)
    }

    /// P1D, PT1H30M, P2W...
    static func seconds(_ s: String) -> TimeInterval? {
        var total = 0.0, number = "", time = false
        for c in s.uppercased() {
            switch c {
            case "0"..."9": number.append(c)
            case "T": time = true
            case "W": total += (Double(number) ?? 0) * 604_800; number = ""
            case "D": total += (Double(number) ?? 0) * 86_400; number = ""
            case "H": total += (Double(number) ?? 0) * 3600; number = ""
            case "M": total += (Double(number) ?? 0) * (time ? 60 : 0); number = ""
            case "S": total += Double(number) ?? 0; number = ""
            case "P", "+": break
            default: return nil
            }
        }
        return total
    }

    private static let weekdays = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]

    static func rule(_ value: String, zone: TimeZone) -> ICSRule? {
        var fields: [String: String] = [:]
        for p in value.uppercased().split(separator: ";") {
            let kv = p.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { fields[String(kv[0])] = String(kv[1]) }
        }
        guard let f = fields["FREQ"].flatMap(ICSRule.Frequency.init(rawValue:)) else { return nil }
        var r = ICSRule(frequency: f)
        r.interval = max(1, fields["INTERVAL"].flatMap(Int.init) ?? 1)
        r.count = fields["COUNT"].flatMap(Int.init)
        if let u = fields["UNTIL"], let d = date(u, ["TZID": zone.identifier]) {
            r.until = d.allDay ? d.date.addingTimeInterval(86_399) : d.date   // a bare date includes that whole day
        }
        func numbers(_ k: String) -> [Int] { (fields[k] ?? "").split(separator: ",").compactMap { Int($0) } }
        r.byMonthDay = numbers("BYMONTHDAY"); r.byMonth = numbers("BYMONTH"); r.bySetPos = numbers("BYSETPOS")
        r.byDay = (fields["BYDAY"] ?? "").split(separator: ",").compactMap { d in
            guard let w = weekdays[String(d.suffix(2))] else { return nil }
            return ICSRule.ByDay(ordinal: Int(d.dropLast(2)) ?? 0, weekday: w)
        }
        return r
    }

    /// Start times of an event that touch the window from..<to.
    static func occurrences(of e: ICSEvent, from: Date, to: Date) -> [Date] {
        let length = e.end.timeIntervalSince(e.start)
        func touches(_ s: Date) -> Bool { s < to && (s.addingTimeInterval(length) > from || (length == 0 && s >= from)) }
        guard let r = e.rule else { return touches(e.start) ? [e.start] : [] }
        let cal = calendar(e.timeZone)
        let time = cal.dateComponents([.hour, .minute, .second], from: e.start)
        func at(_ day: Date) -> Date? { cal.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: day) }

        // Without a COUNT the periods long before the window can be skipped instead of walked through.
        var period = 0
        if r.count == nil {
            let lead = from.addingTimeInterval(-length).timeIntervalSince(e.start)
            let size: Double = switch r.frequency { case .daily: 86_400; case .weekly: 604_800; case .monthly: 31 * 86_400; case .yearly: 366 * 86_400 }
            period = max(0, Int(lead / (size * Double(r.interval))) - 2)
        }
        var out: [Date] = [], seen = 0, steps = 0
        while steps < 6000 {
            steps += 1
            let days = candidates(r, start: e.start, period: period, cal: cal)
            period += 1
            guard let days else { break }
            for s in days.compactMap(at) where s >= e.start {
                if let u = r.until, s > u { return out }
                seen += 1
                if let c = r.count, seen > c { return out }
                if s >= to { return out }
                if touches(s), !e.excluded.contains(s) { out.append(s) }
            }
        }
        return out
    }

    /// The days a rule names within its nth period, in order. nil = past any sensible date.
    private static func candidates(_ r: ICSRule, start: Date, period: Int, cal: Calendar) -> [Date]? {
        let step = period * r.interval
        var days: [Date] = []
        switch r.frequency {
        case .daily:
            guard let d = cal.date(byAdding: .day, value: step, to: start) else { return nil }
            let okDay = r.byDay.isEmpty || r.byDay.contains { $0.weekday == cal.component(.weekday, from: d) }
            let okMonth = r.byMonth.isEmpty || r.byMonth.contains(cal.component(.month, from: d))
            days = okDay && okMonth ? [d] : []
        case .weekly:
            let back = (cal.component(.weekday, from: start) + 5) % 7   // weeks start on Monday
            guard let monday = cal.date(byAdding: .day, value: step * 7 - back, to: start) else { return nil }
            let wanted = r.byDay.isEmpty ? [cal.component(.weekday, from: start)] : r.byDay.map(\.weekday)
            days = Set(wanted).compactMap { cal.date(byAdding: .day, value: ($0 + 5) % 7, to: monday) }
        case .monthly:
            guard let first = firstOfMonth(start, addingMonths: step, cal) else { return nil }
            days = inMonth(r, first, start, cal)
        case .yearly:
            guard let base = firstOfMonth(start, addingMonths: step * 12, cal) else { return nil }
            let here = cal.component(.month, from: start)
            for m in r.byMonth.isEmpty ? [here] : r.byMonth {
                if let first = firstOfMonth(base, addingMonths: m - here, cal) { days += inMonth(r, first, start, cal) }
            }
        }
        days.sort()
        guard !r.bySetPos.isEmpty else { return days }
        return r.bySetPos.compactMap { p in
            let i = p > 0 ? p - 1 : days.count + p
            return days.indices.contains(i) ? days[i] : nil
        }.sorted()
    }

    private static func firstOfMonth(_ d: Date, addingMonths n: Int, _ cal: Calendar) -> Date? {
        guard let first = cal.date(from: cal.dateComponents([.year, .month], from: d)), let out = cal.date(byAdding: .month, value: n, to: first),
              cal.component(.year, from: out) < 2200 else { return nil }
        return out
    }

    private static func inMonth(_ r: ICSRule, _ first: Date, _ start: Date, _ cal: Calendar) -> [Date] {
        let count = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        func day(_ n: Int) -> Date? { (1...count).contains(n) ? cal.date(byAdding: .day, value: n - 1, to: first) : nil }
        if !r.byDay.isEmpty {
            let lead = cal.component(.weekday, from: first)
            var out: [Date] = []
            for d in r.byDay {
                let hits = stride(from: 1 + (d.weekday - lead + 7) % 7, through: count, by: 7).map { $0 }
                if d.ordinal == 0 { out += hits.compactMap(day) }
                else {
                    let i = d.ordinal > 0 ? d.ordinal - 1 : hits.count + d.ordinal
                    if hits.indices.contains(i), let x = day(hits[i]) { out.append(x) }
                }
            }
            return out
        }
        if !r.byMonthDay.isEmpty { return r.byMonthDay.compactMap { day($0 > 0 ? $0 : count + $0 + 1) } }
        return day(cal.component(.day, from: start)).map { [$0] } ?? []
    }
}

// MARK: - The saved links

struct CalendarFeed: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: String
    var name: String
    var colour = 0
    /// The host only: the rest of the link may be a secret.
    var host: String { URL(string: url)?.host ?? "calendar" }
}

@Observable @MainActor
final class CalendarFeeds {
    static let shared = CalendarFeeds()
    static let colours: [Color] = [.teal, .pink, .indigo, .brown, .mint, .orange]
    private(set) var feeds: [CalendarFeed] = []
    private(set) var status: [UUID: String] = [:]
    @ObservationIgnored private var parsed: [UUID: [ICSEvent]] = [:]
    @ObservationIgnored private var fetched: [UUID: Date] = [:]
    @ObservationIgnored private var loading: Set<UUID> = []
    @ObservationIgnored private var loaded = false

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        feeds = ToolsStore.read([CalendarFeed].self, "feeds.json") ?? []
    }

    /// webcal links are https links with another name. Anything else than https is refused.
    static func cleaned(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["webcal://", "webcals://", "WEBCAL://"] where t.hasPrefix(p) { t = "https://" + t.dropFirst(p.count) }
        guard t.count < 4000, let u = URL(string: t), LimitedFetch.allowed(u) else { return nil }
        return u.absoluteString
    }

    /// Returns what went wrong, or nil.
    @discardableResult
    func add(_ text: String, name: String = "") -> String? {
        loadIfNeeded()
        guard let url = Self.cleaned(text) else { return "Paste an https or webcal link that ends in a calendar file" }
        guard !feeds.contains(where: { $0.url == url }) else { return "That calendar is already here" }
        guard feeds.count < 12 else { return "Twelve calendars is the limit" }
        let feed = CalendarFeed(url: url, name: name.isEmpty ? (URL(string: url)?.host ?? "Calendar") : name, colour: feeds.count % Self.colours.count)
        feeds.append(feed)
        save()
        refresh(feed)
        return nil
    }

    func remove(_ id: UUID) {
        feeds.removeAll { $0.id == id }
        parsed[id] = nil; fetched[id] = nil; status[id] = nil
        save()
        MonthCalendarService.shared.reload()
    }

    private func save() { if let d = try? JSONEncoder().encode(feeds) { ToolsStore.write(d, to: ToolsStore.url("feeds.json")) } }

    func refreshIfStale(force: Bool = false) {
        loadIfNeeded()
        for f in feeds where force || Date().timeIntervalSince(fetched[f.id] ?? .distantPast) > 3600 { refresh(f) }
    }

    private func refresh(_ feed: CalendarFeed) {
        guard !loading.contains(feed.id), let url = URL(string: feed.url) else { return }
        loading.insert(feed.id)
        status[feed.id] = "Loading…"
        Task {
            defer { loading.remove(feed.id) }
            do {
                // Calendar hosts often redirect to a download address; that is fine here (https only, no key is sent).
                let (data, _) = try await LimitedFetch.run(URLRequest(url: url), limit: 8_000_000, sameHostOnly: false)
                let events = await Task.detached(priority: .utility) { ICSParser.parse(String(decoding: data, as: UTF8.self)) }.value
                guard feeds.contains(where: { $0.id == feed.id }) else { return }
                guard !events.isEmpty || data.range(of: Data("BEGIN:VCALENDAR".utf8)) != nil else { status[feed.id] = "That link is not a calendar file"; return }
                parsed[feed.id] = events
                fetched[feed.id] = Date()
                status[feed.id] = "\(events.count) event\(events.count == 1 ? "" : "s")"
                MonthCalendarService.shared.reload()
            } catch {
                status[feed.id] = error.localizedDescription
            }
        }
    }

    /// Test hook: use this text as a feed's contents.
    func loadForTesting(name: String, ics: String) {
        loaded = true
        let f = CalendarFeed(url: "https://example.com/test.ics", name: name)
        feeds = [f]; parsed[f.id] = ICSParser.parse(ics); fetched[f.id] = Date(); status[f.id] = "\(parsed[f.id]?.count ?? 0) events"
        MonthCalendarService.shared.reload()
    }

    /// Everything in the subscribed calendars plus the public holidays, for the days start..<end.
    func events(from start: Date, to end: Date) -> [MonthEvent] {
        loadIfNeeded()
        var out: [MonthEvent] = []
        for f in feeds {
            let colour = Self.colours[f.colour % Self.colours.count]
            for e in parsed[f.id] ?? [] {
                let length = e.end.timeIntervalSince(e.start)
                for s in ICSParser.occurrences(of: e, from: start, to: end) {
                    out.append(MonthEvent(id: "\(f.id)-\(e.uid)-\(s.timeIntervalSince1970)", title: e.title, start: s, end: s.addingTimeInterval(length),
                                          allDay: e.allDay, color: colour, joinURL: MeetingLinks.joinURL(in: [e.linkText]), calendar: f.name))
                    if out.count > 5000 { return out }
                }
            }
        }
        if let region = HolidayRegion(rawValue: AppSettings.shared.prefs.extras.holidayRegion) {
            for h in region.holidays(from: start, to: end) {
                let next = Calendar.current.date(byAdding: .day, value: 1, to: h.date) ?? h.date
                out.append(MonthEvent(id: "holiday-\(h.name)-\(h.date.timeIntervalSince1970)", title: h.name, start: h.date, end: next, allDay: true,
                                      color: .red, joinURL: nil, calendar: "Public holidays"))
            }
        }
        return out
    }
}

// MARK: - Countdown to the next event

enum EventCountdown {
    /// "in 5 min", "in 1 h 20 min", or nil when it is not close (or has started).
    static func text(to start: Date, now: Date, within: TimeInterval = 12 * 3600) -> String? {
        let left = start.timeIntervalSince(now)
        guard left > 0, left <= within else { return nil }
        let minutes = Int((left / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes) min" }
        return minutes % 60 == 0 ? "in \(minutes / 60) h" : "in \(minutes / 60) h \(minutes % 60) min"
    }
}

/// Optional capsule beside the closed boro for the last minutes before an event. One one-shot timer.
@MainActor
final class EventCountdownCapsule {
    static let shared = EventCountdownCapsule()
    private static let id = "event.countdown"
    static let lead: TimeInterval = 600
    private var timer: Timer?
    private var showing: Date?

    /// Called whenever the next event changes.
    func schedule(title: String?, start: Date?) {
        timer?.invalidate(); timer = nil
        guard AppSettings.shared.prefs.extras.calendarCountdown, let start, start > Date() else { end(); return }
        if let s = showing, s != start { end() }
        let fire = start.addingTimeInterval(-Self.lead)
        if fire <= Date() { show(title ?? "Event", start); return }
        let t = Timer(fire: fire, interval: 0, repeats: false) { _ in MainActor.assumeIsolated { EventCountdownCapsule.shared.show(title ?? "Event", start) } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func show(_ title: String, _ start: Date) {
        let left = start.timeIntervalSinceNow
        guard left > 0 else { end(); return }
        showing = start
        ActivityCenter.start(id: Self.id, symbol: "calendar", text: title, tint: CalendarService.shared.nextColor, endDate: start, ttl: left)
    }

    private func end() {
        guard showing != nil else { return }
        showing = nil
        ActivityCenter.end(id: Self.id)
    }
}

// MARK: - New event form (Calendar tool)

struct NewEventForm: View {
    let theme: Theme
    let day: Date
    let close: () -> Void
    private let svc = MonthCalendarService.shared
    @State private var title = ""
    @State private var start = Date()
    @State private var minutes = 60          // 0 = all day
    @State private var calendarID: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ToolField(theme: theme, placeholder: "New event", text: $title, symbol: "calendar.badge.plus", focus: $focused) { save() }
            HStack(spacing: 5) {
                if minutes > 0 {
                    DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.stepperField).controlSize(.small)
                }
                ForEach([30, 60, 120, 0], id: \.self) { m in
                    ToolPill(theme: theme, title: m == 0 ? "All day" : (m < 60 ? "\(m) min" : "\(m / 60) h"), selected: minutes == m) { minutes = m }
                }
            }
            HStack(spacing: 6) {
                if svc.writable.count > 1 {
                    Menu {
                        ForEach(svc.writable, id: \.id) { c in Button(c.title) { calendarID = c.id } }
                    } label: {
                        Text(svc.writable.first { $0.id == (calendarID ?? svc.defaultCalendarID) }?.title ?? "Calendar")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.primary).lineLimit(1)
                            .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(theme.card))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                }
                Spacer()
                ToolPill(theme: theme, title: "Cancel", action: close)
                ToolPill(theme: theme, title: "Add", symbol: "plus", prominent: true) { save() }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !svc.problem.isEmpty { Text(svc.problem).font(.system(size: 10)).foregroundStyle(.orange) }
        }
        .onAppear {
            focused = true
            let cal = Calendar.current
            let hour = cal.isDateInToday(day) ? min(23, cal.component(.hour, from: Date()) + 1) : 9
            start = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        }
    }

    private func save() {
        let cal = Calendar.current
        let t = cal.dateComponents([.hour, .minute], from: start)
        let s = minutes == 0 ? cal.startOfDay(for: day) : cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: day) ?? day
        if svc.create(title: title, start: s, minutes: minutes, calendarID: calendarID) { close() }
    }
}

// MARK: - Settings

struct CalendarExtrasSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    private let feeds = CalendarFeeds.shared
    @State private var link = ""
    @State private var problem = ""

    var body: some View {
        Section("Holidays and countdown") {
            Picker("Public holidays", selection: $settings.prefs.extras.holidayRegion) {
                Text("Off").tag("")
                ForEach(HolidayRegion.allCases) { Text(L($0.title)).tag($0.rawValue) }
            }
            Toggle("Count down beside the boro before events", isOn: $settings.prefs.extras.calendarCountdown)
            Text("Holidays are worked out on this Mac: nationwide days with a fixed rule only. The countdown shows for the last 10 minutes before an event.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Calendars by link") {
            ForEach(feeds.feeds) { f in
                HStack {
                    Circle().fill(CalendarFeeds.colours[f.colour % CalendarFeeds.colours.count]).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name)
                        Text(feeds.status[f.id] ?? "Loads when you open the Calendar tool").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove") { feeds.remove(f.id) }
                }
            }
            HStack {
                TextField("Link", text: $link, prompt: Text("https://… or webcal://…")).onSubmit(add)
                Button("Add", action: add).disabled(link.isEmpty)
            }
            if !problem.isEmpty { Text(problem).font(.caption).foregroundStyle(.orange) }
            Text("Read-only, shown in the Calendar tool. Links are stored on this Mac in a file only you can read, and fetched at most once an hour while the tool is in use.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { feeds.loadIfNeeded() }
    }

    private func add() {
        problem = feeds.add(link) ?? ""
        if problem.isEmpty { link = "" }
    }
}
