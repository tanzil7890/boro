import SwiftUI
import Observation

// MARK: feat/extras - World clock: your time plus the cities you pick. Works offline (the time zones
// ship with macOS). The clocks tick only while the tool is on screen.

struct WorldCity: Codable, Identifiable, Equatable, Hashable {
    var name: String
    var zone: String        // IANA name, e.g. "Asia/Kolkata"
    var id: String { name + "|" + zone }
}

enum WorldCities {
    /// Well-known cities whose time zone has another name.
    private static let extra: [(String, String)] = [
        ("Mumbai", "Asia/Kolkata"), ("Delhi", "Asia/Kolkata"), ("Bengaluru", "Asia/Kolkata"), ("Chennai", "Asia/Kolkata"), ("Hyderabad", "Asia/Kolkata"),
        ("San Francisco", "America/Los_Angeles"), ("Seattle", "America/Los_Angeles"), ("Las Vegas", "America/Los_Angeles"), ("San Diego", "America/Los_Angeles"),
        ("Boston", "America/New_York"), ("Miami", "America/New_York"), ("Washington DC", "America/New_York"), ("Atlanta", "America/New_York"),
        ("Philadelphia", "America/New_York"), ("Austin", "America/Chicago"), ("Dallas", "America/Chicago"), ("Houston", "America/Chicago"),
        ("Montreal", "America/Toronto"), ("Ottawa", "America/Toronto"), ("Calgary", "America/Edmonton"), ("Rio de Janeiro", "America/Sao_Paulo"),
        ("Barcelona", "Europe/Madrid"), ("Milan", "Europe/Rome"), ("Munich", "Europe/Berlin"), ("Frankfurt", "Europe/Berlin"), ("Hamburg", "Europe/Berlin"),
        ("Geneva", "Europe/Zurich"), ("Edinburgh", "Europe/London"), ("Manchester", "Europe/London"), ("Lyon", "Europe/Paris"), ("Rotterdam", "Europe/Amsterdam"),
        ("Kyiv", "Europe/Kiev"), ("St Petersburg", "Europe/Moscow"), ("Ankara", "Europe/Istanbul"), ("Abu Dhabi", "Asia/Dubai"), ("Doha", "Asia/Qatar"),
        ("Tel Aviv", "Asia/Jerusalem"), ("Islamabad", "Asia/Karachi"), ("Lahore", "Asia/Karachi"), ("Beijing", "Asia/Shanghai"), ("Shenzhen", "Asia/Shanghai"),
        ("Osaka", "Asia/Tokyo"), ("Hanoi", "Asia/Bangkok"), ("Canberra", "Australia/Sydney"), ("Wellington", "Pacific/Auckland"),
        ("Cape Town", "Africa/Johannesburg"), ("Abuja", "Africa/Lagos"), ("Honolulu", "Pacific/Honolulu"),
    ]

    static let all: [WorldCity] = {
        let regions: Set<String> = ["Africa", "America", "Antarctica", "Asia", "Atlantic", "Australia", "Europe", "Indian", "Pacific"]
        var out: [WorldCity] = []
        for z in TimeZone.knownTimeZoneIdentifiers {
            let parts = z.split(separator: "/")
            guard parts.count > 1, regions.contains(String(parts[0])), let last = parts.last else { continue }
            out.append(WorldCity(name: last.replacingOccurrences(of: "_", with: " "), zone: z))
        }
        out += extra.filter { TimeZone(identifier: $0.1) != nil }.map { WorldCity(name: $0.0, zone: $0.1) }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }()

    static func search(_ q: String) -> [WorldCity] {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let starts = all.filter { $0.name.range(of: t, options: opts.union(.anchored)) != nil }
        let has = all.filter { $0.name.range(of: t, options: opts) != nil && !starts.contains($0) }
        return Array((starts + has).prefix(8))
    }

    /// "+5:30", "-8", "same time": the difference from here, at that moment.
    static func offset(_ zone: TimeZone, from home: TimeZone = .current, at now: Date) -> String {
        let diff = zone.secondsFromGMT(for: now) - home.secondsFromGMT(for: now)
        if diff == 0 { return "Same time" }
        let m = abs(diff) / 60
        let hours = m % 60 == 0 ? "\(m / 60)" : String(format: "%d:%02d", m / 60, m % 60)
        return (diff > 0 ? "+" : "-") + hours + " h"
    }

    /// Whole calendar days between here and there (-1, 0 or 1).
    static func dayShift(_ zone: TimeZone, from home: TimeZone = .current, at now: Date) -> Int {
        var a = Calendar(identifier: .gregorian), b = a
        a.timeZone = home; b.timeZone = zone
        let x = a.dateComponents([.year, .month, .day], from: now), y = b.dateComponents([.year, .month, .day], from: now)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
        guard let dx = utc.date(from: x), let dy = utc.date(from: y) else { return 0 }
        return Int((dy.timeIntervalSince(dx) / 86400).rounded())
    }
}

@Observable @MainActor
final class WorldClockStore {
    static let shared = WorldClockStore()
    private(set) var cities: [WorldCity] = []
    @ObservationIgnored private var loaded = false

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        cities = ToolsStore.read(LenientList<WorldCity>.self, "clocks.json")?.items.filter { TimeZone(identifier: $0.zone) != nil } ?? []
    }

    func add(_ c: WorldCity) {
        loadIfNeeded()
        guard !cities.contains(c), cities.count < 24 else { return }
        cities.append(c)
        save()
    }

    func remove(_ c: WorldCity) { cities.removeAll { $0 == c }; save() }

    func move(_ c: WorldCity, by d: Int) {
        guard let i = cities.firstIndex(of: c), cities.indices.contains(i + d) else { return }
        cities.swapAt(i, i + d)
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(cities) { ToolsStore.write(d, to: ToolsStore.url("clocks.json")) }
    }
}

struct WorldClockView: View {
    let theme: Theme
    private let store = WorldClockStore.shared
    @State private var query = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolField(theme: theme, placeholder: "Add a city", text: $query, symbol: "plus.circle.fill", focus: $focused) {
                if let first = WorldCities.search(query).first { pick(first) }
            }
            let matches = WorldCities.search(query)
            if !query.isEmpty {
                if matches.isEmpty {
                    Text("No city called “\(query)”. Try the nearest large city.").font(.system(size: 11)).foregroundStyle(theme.tertiary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(matches) { c in ToolPill(theme: theme, title: c.name, symbol: "mappin") { pick(c) }.help(c.zone) }
                        }
                    }
                }
            }
            TimelineView(.everyMinute) { ctx in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        tile(name: "Here", zone: .current, now: ctx.date, city: nil)
                        ForEach(store.cities) { c in
                            tile(name: c.name, zone: TimeZone(identifier: c.zone) ?? .current, now: ctx.date, city: c)
                        }
                    }
                }
            }
        }
        .onAppear { store.loadIfNeeded() }
    }

    private func pick(_ c: WorldCity) {
        withAnimation(.easeOut(duration: 0.15)) { store.add(c) }
        query = ""
    }

    private func tile(name: String, zone: TimeZone, now: Date, city: WorldCity?) -> some View {
        var time = Date.FormatStyle(date: .omitted, time: .shortened)
        time.timeZone = zone
        var hourCal = Calendar.current
        hourCal.timeZone = zone
        let night = !(6..<18).contains(hourCal.component(.hour, from: now))
        let shift = WorldCities.dayShift(zone, at: now)
        let day = shift == 0 ? "Today" : (shift > 0 ? "Tomorrow" : "Yesterday")
        let sub = city == nil ? now.formatted(.dateTime.weekday(.wide).day().month()) : "\(day) · \(WorldCities.offset(zone, at: now))"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: night ? "moon.fill" : "sun.max.fill").font(.system(size: 9)).foregroundStyle(night ? Color.indigo : .orange)
                    Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.primary).lineLimit(1)
                }
                Text(now.formatted(time)).font(.system(size: 20, weight: .light).monospacedDigit()).foregroundStyle(theme.primary).lineLimit(1).minimumScaleFactor(0.7)
                Text(sub).font(.system(size: 10)).foregroundStyle(theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(city == nil ? theme.accent.opacity(0.16) : theme.card))
        .contextMenu {
            if let city {
                Button("Move left") { withAnimation { store.move(city, by: -1) } }
                Button("Move right") { withAnimation { store.move(city, by: 1) } }
                Divider()
                Button("Remove", role: .destructive) { withAnimation { store.remove(city) } }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
