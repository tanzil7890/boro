import AppKit
import SwiftUI
import Observation

// MARK: feat/extras - website visitors from Plausible or DataFast. Boro asks the service directly with your key,
// only while the tool is open (or when the live count is switched on). The key is in the Keychain.

struct AnalyticsSite: Codable, Identifiable, Equatable {
    enum Provider: String, Codable, CaseIterable, Identifiable {
        case plausible, datafast
        var id: String { rawValue }
        var title: String { self == .plausible ? "Plausible" : "DataFast" }
        var host: String { self == .plausible ? "https://plausible.io" : "https://datafa.st" }
    }
    var id = UUID()
    var provider = Provider.plausible
    var name = ""                 // what is shown
    var site = ""                 // Plausible: the domain. DataFast: the website id, only for account keys
    var base = ""                 // Plausible on your own server, or empty
    var keyName: String { "analytics.\(id.uuidString)" }
}

struct AnalyticsRow: Equatable, Identifiable { var name: String; var visitors: Int; var id: String { name } }

struct AnalyticsStats: Equatable {
    var visitors: Int?
    var pageviews: Int?
    var lists: [AnalyticsList: [AnalyticsRow]] = [:]
}

enum AnalyticsList: String, CaseIterable, Identifiable {
    case pages, sources, countries
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Builds the requests and reads the answers. No state, so it can be tested on its own.
enum AnalyticsAPI {
    enum Ask: Equatable { case totals, list(AnalyticsList), live }
    static let rows = 8

    /// "https://stats.example.com/" -> "https://stats.example.com", or nil when it is not a plain https address.
    static func cleanBase(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let c = URLComponents(string: t.contains("://") ? t : "https://" + t), c.scheme == "https", let h = c.host, h.contains("."),
              c.user == nil, c.password == nil, c.query == nil, c.path.isEmpty || c.path == "/" else { return nil }
        return "https://" + h + (c.port.map { ":\($0)" } ?? "")
    }

    /// "https://www.example.com/" -> "example.com": what Plausible calls the site.
    static func cleanSite(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for p in ["https://", "http://", "www."] where t.hasPrefix(p) { t.removeFirst(p.count) }
        while t.hasSuffix("/") { t.removeLast() }
        return t.count >= 3 && t.count <= 200 && !t.contains(where: \.isWhitespace) ? t : nil
    }

    static func request(_ ask: Ask, _ s: AnalyticsSite, key: String, range: StatRange, now: Date = Date(), _ cal: Calendar = .current) -> URLRequest? {
        let base = StatHost.base(s.base.isEmpty ? s.provider.host : s.base)
        var r: URLRequest
        switch s.provider {
        case .plausible:
            if ask == .live {
                guard var c = URLComponents(string: base + "/api/v1/stats/realtime/visitors") else { return nil }
                c.queryItems = [URLQueryItem(name: "site_id", value: s.site)]
                guard let u = c.url else { return nil }
                r = URLRequest(url: u)
            } else {
                guard let u = URL(string: base + "/api/v2/query") else { return nil }
                var body: [String: Any] = ["site_id": s.site, "metrics": ["visitors"]]
                body["date_range"] = range == .today ? "day" : [StatRange.day(range.start(now: now, cal), cal), StatRange.day(now, cal)] as Any
                switch ask {
                case .list(let l):
                    body["dimensions"] = [l == .pages ? "event:page" : (l == .sources ? "visit:source" : "visit:country_name")]
                    body["order_by"] = [["visitors", "desc"]]
                    body["pagination"] = ["limit": rows, "offset": 0]
                default: body["metrics"] = ["visitors", "pageviews"]
                }
                r = URLRequest(url: u)
                r.httpMethod = "POST"
                r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
                r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        case .datafast:
            let path: String
            switch ask { case .totals: path = "overview"; case .live: path = "realtime"; case .list(let l): path = l == .sources ? "referrers" : l.rawValue }
            guard var c = URLComponents(string: base + "/api/v1/analytics/" + path) else { return nil }
            var q: [URLQueryItem] = s.site.isEmpty ? [] : [URLQueryItem(name: "websiteId", value: s.site)]
            if ask != .live {
                let f = ISO8601DateFormatter()
                q += [URLQueryItem(name: "startAt", value: f.string(from: range.start(now: now, cal))), URLQueryItem(name: "endAt", value: f.string(from: now)),
                      URLQueryItem(name: "timezone", value: cal.timeZone.identifier)]
                q.append(ask == .totals ? URLQueryItem(name: "fields", value: "visitors,pageviews") : URLQueryItem(name: "limit", value: String(rows)))
            }
            c.queryItems = q.isEmpty ? nil : q
            guard let u = c.url else { return nil }
            r = URLRequest(url: u)
        }
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    private static func int(_ v: Any?) -> Int? { (v as? NSNumber).map { $0.doubleValue.isFinite ? Int($0.doubleValue) : 0 } }

    static func live(_ d: Data, _ p: AnalyticsSite.Provider) -> Int? {
        guard let j = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) else { return nil }
        if p == .plausible { return int(j) }
        return int(((j as? [String: Any])?["data"] as? [[String: Any]])?.first?["visitors"])
    }

    static func totals(_ d: Data, _ p: AnalyticsSite.Provider) -> (visitors: Int, pageviews: Int)? {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        if p == .plausible {
            guard let m = (j["results"] as? [[String: Any]])?.first?["metrics"] as? [Any], m.count == 2, let v = int(m[0]) else { return nil }
            return (v, int(m[1]) ?? 0)
        }
        guard let data = j["data"] as? [[String: Any]] else { return nil }
        return (int(data.first?["visitors"]) ?? 0, int(data.first?["pageviews"]) ?? 0)
    }

    static func list(_ d: Data, _ p: AnalyticsSite.Provider, _ l: AnalyticsList) -> [AnalyticsRow]? {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        var out: [AnalyticsRow] = []
        func add(_ name: String?, _ n: Int?) {
            guard let n else { return }
            var t = String((name ?? "").prefix(200))
            if t.isEmpty { t = l == .sources ? "Direct" : "Unknown" }
            if let i = out.firstIndex(where: { $0.name == t }) { out[i].visitors += n } else { out.append(AnalyticsRow(name: t, visitors: n)) }
        }
        if p == .plausible {
            guard let rows = j["results"] as? [[String: Any]] else { return nil }
            for r in rows { add((r["dimensions"] as? [Any])?.first as? String, int((r["metrics"] as? [Any])?.first)) }
        } else {
            guard let rows = j["data"] as? [[String: Any]] else { return nil }
            let key = l == .pages ? "path" : (l == .sources ? "referrer" : "country")
            for r in rows { add(r[key] as? String, int(r["visitors"])) }
        }
        return Array(out.sorted { $0.visitors > $1.visitors }.prefix(rows))
    }
}

@Observable @MainActor
final class AnalyticsStore {
    static let shared = AnalyticsStore()
    struct Saved: Codable, Equatable {
        var sites: [AnalyticsSite] = []
        var selected: UUID?
        var liveInNotch = false
        init() {}
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            sites = (try? c.decodeIfPresent([AnalyticsSite].self, forKey: .sites)) ?? []
            selected = try? c.decodeIfPresent(UUID.self, forKey: .selected)
            liveInNotch = (try? c.decodeIfPresent(Bool.self, forKey: .liveInNotch)) ?? false
        }
    }
    private static let capsule = "analytics-live"
    static let maxSites = 12

    private(set) var saved = Saved() { didSet { if saved != oldValue { store() } } }
    var range = StatRange.today
    var list = AnalyticsList.pages
    private(set) var stats: [String: AnalyticsStats] = [:]     // "site|range"
    private(set) var live: [UUID: Int] = [:]
    private(set) var loading = false
    private(set) var problem: String?
    var adding = false

    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var fetched: [String: Date] = [:]
    @ObservationIgnored private var timer: Timer?

    var site: AnalyticsSite? { saved.sites.first { $0.id == saved.selected } ?? saved.sites.first }
    private func slot(_ s: AnalyticsSite, _ r: StatRange) -> String { s.id.uuidString + "|" + r.rawValue }
    var shown: AnalyticsStats? { site.flatMap { stats[slot($0, range)] } }

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        saved = ToolsStore.read(Saved.self, "analytics.json") ?? Saved()
    }

    /// At launch: only the live count, and only if it was switched on.
    func start() { loadIfNeeded(); syncLive() }

    private func store() {
        guard loaded, let d = try? JSONEncoder().encode(saved) else { return }
        ToolsStore.write(d, to: ToolsStore.url("analytics.json"))
    }

    func select(_ id: UUID) { saved.selected = id; problem = nil; Task { await refresh() } }

    /// Checks the key with a real request first; nothing is saved when it does not work.
    func connect(provider: AnalyticsSite.Provider, site rawSite: String, base rawBase: String, key rawKey: String) async -> String? {
        guard saved.sites.count < Self.maxSites else { return "That is the most sites Boro keeps" }
        guard let key = KeyVault.clean(rawKey) else { return "Paste the whole key" }
        var s = AnalyticsSite(provider: provider)
        if provider == .plausible {
            guard let d = AnalyticsAPI.cleanSite(rawSite) else { return "Type the site's domain, like example.com" }
            s.site = d; s.name = d
            if !rawBase.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let b = AnalyticsAPI.cleanBase(rawBase) else { return "The server must be an https address" }
                s.base = b
            }
        } else {
            let id = rawSite.trimmingCharacters(in: .whitespacesAndNewlines)
            if key.hasPrefix("dft_"), id.isEmpty { return "This account key also needs the website id" }
            s.site = key.hasPrefix("dft_") ? id : ""
            s.name = id.isEmpty ? "DataFast" : String(id.prefix(60))
        }
        do {
            guard let r = AnalyticsAPI.request(.totals, s, key: key, range: .today) else { return "That address does not work" }
            let (d, _) = try await LimitedFetch.run(r)
            guard AnalyticsAPI.totals(d, provider) != nil else { return FetchError.badAnswer.localizedDescription }
        } catch { return error.localizedDescription }
        guard await KeyVault.set(key, for: s.keyName) else { return "The Keychain did not accept the key" }
        saved.sites.append(s)
        saved.selected = s.id
        adding = false
        problem = nil
        await refresh()
        return nil
    }

    func remove(_ id: UUID) {
        guard let s = saved.sites.first(where: { $0.id == id }) else { return }
        KeyVault.remove(s.keyName)
        saved.sites.removeAll { $0.id == id }
        if saved.selected == id { saved.selected = saved.sites.first?.id }
        stats = stats.filter { !$0.key.hasPrefix(id.uuidString) }
        live[id] = nil
        syncLive()
    }

    /// Everything on screen. Answers are kept for five minutes.
    func refresh(force: Bool = false) async {
        guard let s = site else { return }
        let r = range, k = slot(s, r)
        if !force, let t = fetched[k], Date().timeIntervalSince(t) < 300 { return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        guard let key = await KeyVault.get(s.keyName) else { problem = "The key is not in the Keychain. Remove this site and connect it again."; return }
        var out = AnalyticsStats(), failed: String?
        @Sendable func ask(_ a: AnalyticsAPI.Ask) async -> Result<Data, Error> {
            guard let q = AnalyticsAPI.request(a, s, key: key, range: r) else { return .failure(FetchError.badAnswer) }
            do { return .success(try await LimitedFetch.run(q).0) } catch { return .failure(error) }
        }
        async let a = ask(.totals), b = ask(.list(.pages)), c = ask(.list(.sources)), d = ask(.list(.countries)), e = ask(.live)
        let answers = await (a, b, c, d, e)
        func take(_ x: Result<Data, Error>, _ use: (Data) -> Bool) {
            switch x {
            case .success(let d): if !use(d) { failed = failed ?? FetchError.badAnswer.localizedDescription }
            case .failure(let e): failed = failed ?? e.localizedDescription
            }
        }
        take(answers.0) { d in
            guard let t = AnalyticsAPI.totals(d, s.provider) else { return false }
            out.visitors = t.visitors; out.pageviews = t.pageviews; return true
        }
        for (l, x) in [(AnalyticsList.pages, answers.1), (.sources, answers.2), (.countries, answers.3)] {
            take(x) { d in out.lists[l] = AnalyticsAPI.list(d, s.provider, l); return out.lists[l] != nil }
        }
        take(answers.4) { d in
            guard let n = AnalyticsAPI.live(d, s.provider) else { return false }
            live[s.id] = n; return true
        }
        problem = failed
        guard saved.sites.contains(where: { $0.id == s.id }) else { return }   // removed while loading
        // Keep the last good numbers when everything failed.
        if out.visitors != nil || !out.lists.isEmpty { stats[k] = out }
        if failed == nil { fetched[k] = Date() }
        showLive()
        if site?.id != s.id || range != r { Task { await refresh() } }          // changed while loading
    }

    // MARK: Live count beside the boro

    func setLiveInNotch(_ on: Bool) { saved.liveInNotch = on; syncLive() }

    private func syncLive() {
        timer?.invalidate(); timer = nil
        guard saved.liveInNotch, !saved.sites.isEmpty else { ActivityCenter.end(id: Self.capsule); return }
        Task { await pollLive() }
        let t = Timer(timeInterval: 60, repeats: true) { _ in Task { @MainActor in await AnalyticsStore.shared.pollLive() } }
        t.tolerance = 15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pollLive() async {
        guard let s = site, let key = await KeyVault.get(s.keyName), let q = AnalyticsAPI.request(.live, s, key: key, range: .today) else { return }
        if let (d, _) = try? await LimitedFetch.run(q, limit: 100_000), let n = AnalyticsAPI.live(d, s.provider) { live[s.id] = n } else { live[s.id] = nil }
        showLive()
    }

    private func showLive() {
        guard saved.liveInNotch, let s = site, let n = live[s.id] else { ActivityCenter.end(id: Self.capsule); return }
        ActivityCenter.start(id: Self.capsule, symbol: "person.2.fill", text: "\(n.formatted()) online", tint: .green, ttl: 180)
    }
}

// MARK: - Tool

struct AnalyticsView: View {
    let theme: Theme
    @Bindable private var m = AnalyticsStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = m.site, !m.adding {
                header(s)
                HStack(alignment: .top, spacing: 14) {
                    numbers(s).frame(width: 170, alignment: .leading)
                    lists
                }
                .frame(maxHeight: .infinity, alignment: .top)
                if let p = m.problem { Text(p).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2) }
            } else {
                ConnectAnalytics(theme: theme)
            }
        }
        .task {
            m.loadIfNeeded()
            // Only while this tool is on screen.
            while !Task.isCancelled {
                await m.refresh()
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { await m.pollLive() }
            }
        }
    }

    private func header(_ s: AnalyticsSite) -> some View {
        HStack(spacing: 5) {
            Menu {
                ForEach(m.saved.sites) { x in Button { m.select(x.id) } label: { Text(x.name + (x.id == s.id ? "  ✓" : "")) } }
                Divider()
                Button("Add a site…") { m.adding = true }
                Button("Remove \(s.name)", role: .destructive) { m.remove(s.id) }
            } label: {
                HStack(spacing: 4) {
                    Text(s.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
                }
                .foregroundStyle(theme.primary).padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(theme.card))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            Spacer()
            ForEach(StatRange.allCases) { r in ToolPill(theme: theme, title: r.title, selected: m.range == r) { m.range = r; Task { await m.refresh() } } }
            ToolPill(theme: theme, title: m.loading ? "Loading…" : "Refresh", symbol: "arrow.clockwise") { Task { await m.refresh(force: true) } }.disabled(m.loading)
        }
    }

    private func numbers(_ s: AnalyticsSite) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(m.shown?.visitors.map { $0.formatted() } ?? "–").font(.system(size: 34, weight: .light)).monospacedDigit().foregroundStyle(theme.primary).lineLimit(1).minimumScaleFactor(0.5)
                Text("Visitors").font(.system(size: 11)).foregroundStyle(theme.secondary)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(m.shown?.pageviews.map { $0.formatted() } ?? "–").font(.system(size: 18, weight: .medium)).monospacedDigit().foregroundStyle(theme.primary).lineLimit(1).minimumScaleFactor(0.5)
                Text("Page views").font(.system(size: 11)).foregroundStyle(theme.secondary)
            }
            HStack(spacing: 6) {
                Circle().fill(m.live[s.id] == nil ? theme.tertiary : .green).frame(width: 7, height: 7)
                Text(m.live[s.id].map { "\($0.formatted()) online now" } ?? "Live count not available").font(.system(size: 11, weight: .medium)).foregroundStyle(theme.primary)
            }
            ToolPill(theme: theme, title: "Show live by the boro", symbol: m.saved.liveInNotch ? "checkmark" : nil, selected: m.saved.liveInNotch) { m.setLiveInNotch(!m.saved.liveInNotch) }
        }
    }

    private var lists: some View {
        let rows = m.shown?.lists[m.list] ?? []
        let most = max(rows.first?.visitors ?? 1, 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) { ForEach(AnalyticsList.allCases) { l in ToolPill(theme: theme, title: l.title, selected: m.list == l) { m.list = l } } }
            ScrollView {
                LazyVStack(spacing: 3) {
                    if rows.isEmpty { Text(m.shown == nil ? (m.loading ? "Loading…" : "Nothing loaded yet") : "Nobody yet").font(.system(size: 11)).foregroundStyle(theme.secondary).padding(8) }
                    ForEach(rows) { r in
                        HStack {
                            Text(r.name).font(.system(size: 12)).foregroundStyle(theme.primary).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(r.visitors.formatted()).font(.system(size: 11)).monospacedDigit().foregroundStyle(theme.secondary)
                        }
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(alignment: .leading) {
                            GeometryReader { g in RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.accent.opacity(0.22)).frame(width: max(6, g.size.width * Double(r.visitors) / Double(most))) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// A key field that never shows the key, with a Paste button (the boro has no menu bar of its own).
struct KeyField: View {
    let theme: Theme
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "key").font(.system(size: 11)).foregroundStyle(theme.secondary)
            SecureField(placeholder, text: $text).textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.primary).onSubmit(onSubmit)
            Button("Paste") { if let s = Env.pasteboard.string(forType: .string) { text = String(s.prefix(600)).trimmingCharacters(in: .whitespacesAndNewlines) } }
                .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.accent)
        }
        .padding(.horizontal, 10).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.card))
    }
}

private struct ConnectAnalytics: View {
    let theme: Theme
    private let m = AnalyticsStore.shared
    @State private var provider = AnalyticsSite.Provider.plausible
    @State private var site = ""
    @State private var base = ""
    @State private var key = ""
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("Connect your site").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.primary)
                Spacer()
                ForEach(AnalyticsSite.Provider.allCases) { p in ToolPill(theme: theme, title: p.title, selected: provider == p) { provider = p; problem = nil } }
            }
            ToolField(theme: theme, placeholder: provider == .plausible ? "Domain, like example.com" : "Website id (only for account keys that start with dft_)", text: $site, symbol: "globe")
            KeyField(theme: theme, placeholder: provider == .plausible ? "Stats API key" : "API key", text: $key, onSubmit: connect)
            if provider == .plausible { ToolField(theme: theme, placeholder: "Your own Plausible server (optional)", text: $base, symbol: "server.rack") }
            Text(problem ?? "The key is kept in the Keychain on this Mac and only sent to \(provider == .plausible && !base.isEmpty ? "your server" : provider.title).")
                .font(.system(size: 11)).foregroundStyle(problem == nil ? theme.secondary : .orange).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ToolPill(theme: theme, title: "Get a key", symbol: "arrow.up.right.square") {
                    if let u = URL(string: provider == .plausible ? "https://plausible.io/settings/api-keys" : "https://datafa.st/docs") { NSWorkspace.shared.open(u) }
                }
                Spacer()
                if m.adding { ToolPill(theme: theme, title: "Cancel") { m.adding = false } }
                ToolPill(theme: theme, title: busy ? "Checking…" : "Connect", symbol: "link", prominent: true, action: connect).disabled(busy)
            }
        }
    }

    private func connect() {
        guard !busy else { return }
        busy = true; problem = nil
        Task {
            problem = await m.connect(provider: provider, site: site, base: provider == .plausible ? base : "", key: key)
            busy = false
            if problem == nil { key = "" }
        }
    }
}
