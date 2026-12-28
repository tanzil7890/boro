import AppKit
import SwiftUI
import Observation

// MARK: feat/extras - sales from Stripe or Gumroad: what came in, what is left after fees and refunds, and the
// Stripe balance. Boro only ever reads. Keys are in the Keychain, amounts stay in memory and are never written to disk.

enum RevenueProvider: String, CaseIterable, Identifiable, Codable {
    case stripe, gumroad
    var id: String { rawValue }
    var title: String { self == .stripe ? "Stripe" : "Gumroad" }
    var host: String { self == .stripe ? "https://api.stripe.com" : "https://api.gumroad.com" }
    var keyName: String { "revenue.\(rawValue)" }

    /// nil = fine. A full Stripe key could move money, so only read-only ("restricted") ones are taken.
    func objection(to key: String) -> String? {
        guard self == .stripe else { return nil }
        if key.hasPrefix("rk_") { return nil }
        if key.hasPrefix("sk_") { return "That key can move money. Make a restricted key with read access to Balance instead (it starts with rk_)." }
        return "A Stripe key for this starts with rk_"
    }
}

/// Amounts are in the smallest unit of their currency (cents), as both services send them.
struct RevenueEntry: Equatable {
    enum Kind: Equatable { case sale, refund, fee }
    var kind: Kind
    var amount: Int               // signed: refunds and fees are negative
    var fee = 0
    var currency: String
    var date: Date
    var net: Int { amount - fee }
}

struct RevenueSummary: Equatable, Identifiable {
    var currency: String
    var sales = 0, refunds = 0, fees = 0, count = 0
    var byDay: [Int]              // net per day, oldest first
    var net: Int { sales + refunds - fees }
    var id: String { currency }

    /// One summary per currency, the busiest first. Amounts of different currencies are never added together.
    static func make(_ all: [RevenueEntry], range: StatRange, now: Date = Date(), _ cal: Calendar = .current) -> [RevenueSummary] {
        let start = range.start(now: now, cal)
        var out: [String: RevenueSummary] = [:]
        for e in all where e.date >= start && e.date <= now.addingTimeInterval(300) {
            var s = out[e.currency] ?? RevenueSummary(currency: e.currency, byDay: Array(repeating: 0, count: range.days))
            switch e.kind {
            case .sale: s.sales += e.amount; s.count += 1
            case .refund: s.refunds += e.amount
            case .fee: s.fees -= e.amount
            }
            s.fees += e.fee
            let day = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: e.date)).day ?? 0
            if s.byDay.indices.contains(day) { s.byDay[day] += e.net }
            out[e.currency] = s
        }
        return out.values.sorted { ($0.count, $0.sales, $1.currency) > ($1.count, $1.sales, $0.currency) }
    }
}

struct RevenueBalance: Equatable, Identifiable { var currency: String; var available = 0; var pending = 0; var id: String { currency } }

enum RevenueAPI {
    static let maxPages = 20

    // MARK: Money

    private static let noCents: Set<String> = ["bif", "clp", "djf", "gnf", "jpy", "kmf", "krw", "mga", "pyg", "rwf", "vnd", "vuv", "xaf", "xof", "xpf"]
    private static let threeDecimals: Set<String> = ["bhd", "jod", "kwd", "omr", "tnd"]

    static func money(_ amount: Int, _ currency: String, locale: Locale = .current) -> String {
        let c = currency.lowercased()
        let digits = noCents.contains(c) ? 0 : (threeDecimals.contains(c) ? 3 : 2)
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = locale
        f.currencyCode = c.uppercased()
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        let value = Decimal(amount) / pow(Decimal(10), digits)
        return f.string(from: value as NSDecimalNumber) ?? "\(value) \(c.uppercased())"
    }

    // MARK: Requests

    static func sales(_ p: RevenueProvider, key: String, since: Date, page: String?) -> URLRequest? {
        var c = URLComponents(string: StatHost.base(p.host) + (p == .stripe ? "/v1/balance_transactions" : "/v2/sales"))
        switch p {
        case .stripe:
            c?.queryItems = [URLQueryItem(name: "created[gte]", value: String(Int(since.timeIntervalSince1970))), URLQueryItem(name: "limit", value: "100")]
                + (page.map { [URLQueryItem(name: "starting_after", value: $0)] } ?? [])
        case .gumroad:
            // Whole days in Gumroad's own time zone: ask for one day more, the summary leaves out what is too old.
            var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
            c?.queryItems = [URLQueryItem(name: "access_token", value: key), URLQueryItem(name: "after", value: StatRange.day(since.addingTimeInterval(-86_400), utc))]
                + (page.map { [URLQueryItem(name: "page_key", value: $0)] } ?? [])
        }
        // A plus sign in a key would be read as a space.
        let query = c?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        c?.percentEncodedQuery = query
        return c?.url.map { authorised($0, p, key) }
    }

    static func balance(key: String) -> URLRequest? { URL(string: StatHost.base(RevenueProvider.stripe.host) + "/v1/balance").map { authorised($0, .stripe, key) } }

    private static func authorised(_ u: URL, _ p: RevenueProvider, _ key: String) -> URLRequest {
        var r = URLRequest(url: u)
        if p == .stripe { r.setValue("Basic " + Data((key + ":").utf8).base64EncodedString(), forHTTPHeaderField: "Authorization") }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    // MARK: Answers

    private static func object(_ d: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: d) as? [String: Any] }

    static func balances(_ d: Data) -> [RevenueBalance]? {
        guard let j = object(d), let a = j["available"] as? [[String: Any]] else { return nil }
        var out: [RevenueBalance] = []
        func add(_ rows: [[String: Any]], _ path: WritableKeyPath<RevenueBalance, Int>) {
            for r in rows {
                guard let c = r["currency"] as? String, let n = (r["amount"] as? NSNumber)?.intValue else { continue }
                if let i = out.firstIndex(where: { $0.currency == c }) { out[i][keyPath: path] += n } else {
                    var b = RevenueBalance(currency: c); b[keyPath: path] = n; out.append(b)
                }
            }
        }
        add(a, \.available)
        add(j["pending"] as? [[String: Any]] ?? [], \.pending)
        return out
    }

    /// Entries of one page and the key of the next, or nil when the answer is not what was expected.
    static func entries(_ d: Data, _ p: RevenueProvider) -> (list: [RevenueEntry], next: String?)? {
        guard let j = object(d) else { return nil }
        return p == .stripe ? stripe(j) : gumroad(j)
    }

    private static func stripe(_ j: [String: Any]) -> (list: [RevenueEntry], next: String?)? {
        guard let data = j["data"] as? [[String: Any]] else { return nil }
        let list = data.compactMap { t -> RevenueEntry? in
            guard let amount = (t["amount"] as? NSNumber)?.intValue, let cur = t["currency"] as? String, let created = (t["created"] as? NSNumber)?.doubleValue else { return nil }
            let kind: RevenueEntry.Kind
            switch (t["reporting_category"] as? String) ?? (t["type"] as? String) ?? "" {
            case "charge", "payment": kind = .sale
            case "refund", "payment_refund", "refund_failure", "payment_failure_refund", "charge_failure", "partial_capture_reversal", "dispute", "dispute_reversal": kind = .refund
            case "fee", "stripe_fee", "network_cost", "tax", "tax_fee": kind = .fee
            default: return nil    // payouts, top-ups, transfers: money moving, not money earned
            }
            return RevenueEntry(kind: kind, amount: amount, fee: (t["fee"] as? NSNumber)?.intValue ?? 0, currency: cur, date: Date(timeIntervalSince1970: created))
        }
        let more = (j["has_more"] as? NSNumber)?.boolValue ?? false
        return (list, more ? data.last?["id"] as? String : nil)
    }

    private static func gumroad(_ j: [String: Any]) -> (list: [RevenueEntry], next: String?)? {
        guard (j["success"] as? NSNumber)?.boolValue == true, let data = j["sales"] as? [[String: Any]] else { return nil }
        let plain = ISO8601DateFormatter(), fine = ISO8601DateFormatter()
        fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var out: [RevenueEntry] = []
        for s in data {
            func n(_ k: String) -> Int { (s[k] as? NSNumber)?.intValue ?? 0 }
            func on(_ k: String) -> Bool { (s[k] as? NSNumber)?.boolValue ?? false }
            guard let t = s["created_at"] as? String, let date = plain.date(from: t) ?? fine.date(from: t) else { continue }
            let price = n("price")                                  // US cents, whatever currency the buyer paid in
            guard price > 0 else { continue }                       // free downloads are not sales
            out.append(RevenueEntry(kind: .sale, amount: price, fee: n("gumroad_fee") + n("processor_fee_cents"), currency: "usd", date: date))
            if on("refunded") || on("chargedback") {
                out.append(RevenueEntry(kind: .refund, amount: -price, currency: "usd", date: date))
            } else if on("partially_refunded"), (s["currency"] as? String)?.lowercased() ?? "usd" == "usd", let left = s["amount_refundable_in_currency"] as? String,
                      let dollars = Double(left.filter { $0.isNumber || $0 == "." }) {
                let back = price - Int((dollars * 100).rounded())
                if back > 0, back <= price { out.append(RevenueEntry(kind: .refund, amount: -back, currency: "usd", date: date)) }
            }
        }
        return (out, j["next_page_key"] as? String)
    }
}

@Observable @MainActor
final class RevenueStore {
    static let shared = RevenueStore()
    private(set) var connected: [RevenueProvider] = []
    var provider = RevenueProvider.stripe
    var range = StatRange.today
    var adding = false
    struct Shown: Equatable { var totals: [RevenueSummary]; var balances: [RevenueBalance]; var recent: [RevenueEntry]; var cut = false }
    private(set) var shown: [String: Shown] = [:]
    private(set) var loading = false
    private(set) var problem: String?
    @ObservationIgnored private var fetched: [String: Date] = [:]
    @ObservationIgnored private var loaded = false

    private func slot(_ p: RevenueProvider, _ r: StatRange) -> String { p.rawValue + "|" + r.rawValue }
    var current: Shown? { shown[slot(provider, range)] }

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        connected = (ToolsStore.read([String].self, "revenue.json") ?? []).compactMap(RevenueProvider.init(rawValue:))
        if let f = connected.first { provider = f }
    }

    /// Only the names of the connected services are written down.
    private func store() { if let d = try? JSONEncoder().encode(connected.map(\.rawValue)) { ToolsStore.write(d, to: ToolsStore.url("revenue.json")) } }

    func connect(_ p: RevenueProvider, key raw: String) async -> String? {
        guard let key = KeyVault.clean(raw) else { return "Paste the whole key" }
        if let no = p.objection(to: key) { return no }
        do {
            guard let r = RevenueAPI.sales(p, key: key, since: StatRange.today.start(), page: nil) else { return FetchError.badAnswer.localizedDescription }
            let (d, _) = try await LimitedFetch.run(r, limit: 8_000_000)
            guard RevenueAPI.entries(d, p) != nil else { return "\(p.title) did not accept the key" }
        } catch { return error.localizedDescription }
        guard await KeyVault.set(key, for: p.keyName) else { return "The Keychain did not accept the key" }
        if !connected.contains(p) { connected.append(p) }
        store()
        provider = p
        adding = false
        problem = nil
        await refresh(force: true)
        return nil
    }

    func disconnect(_ p: RevenueProvider) {
        KeyVault.remove(p.keyName)
        connected.removeAll { $0 == p }
        shown = shown.filter { !$0.key.hasPrefix(p.rawValue) }
        fetched = fetched.filter { !$0.key.hasPrefix(p.rawValue) }
        if provider == p, let f = connected.first { provider = f }
        problem = nil
        store()
    }

    func refresh(force: Bool = false) async {
        let p = provider, r = range, k = slot(p, r)
        guard connected.contains(p) else { return }
        if !force, let t = fetched[k], Date().timeIntervalSince(t) < 300 { return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        guard let key = await KeyVault.get(p.keyName) else { problem = "The key is not in the Keychain. Disconnect and connect again."; return }
        do {
            var all: [RevenueEntry] = [], page: String?, pages = 0
            repeat {
                guard let q = RevenueAPI.sales(p, key: key, since: r.start(), page: page) else { throw FetchError.badAnswer }
                guard let answer = RevenueAPI.entries(try await LimitedFetch.run(q, limit: 8_000_000).0, p) else { throw FetchError.badAnswer }
                all += answer.list
                pages += 1
                if answer.next == page { page = nil } else { page = answer.next }   // never the same page twice
            } while page != nil && pages < RevenueAPI.maxPages
            var balances: [RevenueBalance] = []
            if p == .stripe, let q = RevenueAPI.balance(key: key) { balances = RevenueAPI.balances(try await LimitedFetch.run(q).0) ?? [] }
            guard connected.contains(p) else { return }
            shown[k] = Shown(totals: RevenueSummary.make(all, range: r), balances: balances,
                             recent: Array(all.filter { $0.kind == .sale }.sorted { $0.date > $1.date }.prefix(12)), cut: page != nil)
            fetched[k] = Date()
            problem = nil
        } catch { problem = error.localizedDescription }
        if provider != p || range != r { Task { await refresh() } }
    }
}

// MARK: - Tool

struct RevenueView: View {
    let theme: Theme
    @Bindable private var m = RevenueStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if m.connected.isEmpty || m.adding { ConnectRevenue(theme: theme) } else {
                header
                HStack(alignment: .top, spacing: 14) {
                    numbers.frame(width: 220, alignment: .leading)
                    right.frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                if let t = m.problem ?? note { Text(t).font(.system(size: 10)).foregroundStyle(m.problem == nil ? theme.secondary : .orange).lineLimit(2) }
            }
        }
        .task {
            m.loadIfNeeded()
            while !Task.isCancelled {
                await m.refresh()
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    private var note: String? {
        if m.current?.cut == true { return "Too many sales to count them all: these are the newest ones." }
        return m.provider == .gumroad ? "In US dollars. Gumroad's own payout can differ by a few cents, or by affiliate shares." : nil
    }

    private var header: some View {
        HStack(spacing: 5) {
            ForEach(m.connected) { p in ToolPill(theme: theme, title: p.title, selected: m.provider == p) { m.provider = p; Task { await m.refresh() } } }
            Menu {
                if m.connected.count < RevenueProvider.allCases.count { Button("Connect another…") { m.adding = true } }
                Button("Disconnect \(m.provider.title)", role: .destructive) { m.disconnect(m.provider) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.secondary).frame(width: 28, height: 24).background(Capsule().fill(theme.card)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            Spacer()
            ForEach(StatRange.allCases) { r in ToolPill(theme: theme, title: r.title, selected: m.range == r) { m.range = r; Task { await m.refresh() } } }
            ToolPill(theme: theme, title: m.loading ? "Loading…" : "Refresh", symbol: "arrow.clockwise") { Task { await m.refresh(force: true) } }.disabled(m.loading)
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack { Text(L(title)).foregroundStyle(theme.secondary); Spacer(); Text(value).monospacedDigit().foregroundStyle(theme.primary) }.font(.system(size: 11))
    }

    @ViewBuilder private var numbers: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let c = m.current {
                if let t = c.totals.first {
                    Text(RevenueAPI.money(t.net, t.currency)).font(.system(size: 32, weight: .light)).monospacedDigit().foregroundStyle(theme.primary).lineLimit(1).minimumScaleFactor(0.5)
                    Text("Net, after fees and refunds").font(.system(size: 11)).foregroundStyle(theme.secondary).padding(.bottom, 2)
                    line(t.count == 1 ? "1 sale" : "\(t.count.formatted()) sales", RevenueAPI.money(t.sales, t.currency))
                    line("Refunds", RevenueAPI.money(t.refunds, t.currency))
                    line("Fees", RevenueAPI.money(-t.fees, t.currency))
                    ForEach(c.totals.dropFirst().prefix(2)) { x in line("Also in \(x.currency.uppercased())", RevenueAPI.money(x.net, x.currency)) }
                } else {
                    Text("No sales yet").font(.system(size: 20, weight: .light)).foregroundStyle(theme.primary)
                    Text(m.range == .today ? "Nothing came in today." : "Nothing came in during these days.").font(.system(size: 11)).foregroundStyle(theme.secondary)
                }
                if !c.balances.isEmpty {
                    Divider().overlay(theme.cardStroke).padding(.vertical, 1)
                    ForEach(c.balances.prefix(2)) { b in
                        line("Balance", RevenueAPI.money(b.available, b.currency))
                        if b.pending != 0 { line("On its way", RevenueAPI.money(b.pending, b.currency)) }
                    }
                }
            } else { Text(m.loading ? "Loading…" : "Nothing loaded yet").font(.system(size: 12)).foregroundStyle(theme.secondary) }
        }
    }

    @ViewBuilder private var right: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let t = m.current?.totals.first, t.byDay.count > 1 { bars(t) }
            if let list = m.current?.recent, !list.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(list.enumerated()), id: \.offset) { _, e in
                            HStack {
                                Text(e.date.formatted(Calendar.current.isDateInToday(e.date) ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).day().hour().minute())).foregroundStyle(theme.secondary)
                                Spacer()
                                Text(RevenueAPI.money(e.amount, e.currency)).monospacedDigit().foregroundStyle(theme.primary)
                            }
                            .font(.system(size: 11)).padding(.horizontal, 8).frame(height: 24).background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.card))
                        }
                    }
                }
            }
        }
    }

    private func bars(_ t: RevenueSummary) -> some View {
        let top = Double(max(t.byDay.max() ?? 0, 1)), start = m.range.start()
        return HStack(alignment: .bottom, spacing: t.byDay.count > 10 ? 2 : 6) {
            ForEach(Array(t.byDay.enumerated()), id: \.offset) { i, n in
                let day = Calendar.current.date(byAdding: .day, value: i, to: start) ?? start
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(n < 0 ? Color.orange : theme.accent.opacity(i == t.byDay.count - 1 ? 1 : 0.5))
                    .frame(height: n < 0 ? 3 : max(3, 60 * Double(n) / top)).frame(maxWidth: .infinity, alignment: .bottom)
                    .help("\(day.formatted(.dateTime.weekday(.abbreviated).day().month())): \(RevenueAPI.money(n, t.currency))")
                    .accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)), \(RevenueAPI.money(n, t.currency))")
            }
        }
        .frame(height: 62, alignment: .bottom).padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
    }
}

private struct ConnectRevenue: View {
    let theme: Theme
    private let m = RevenueStore.shared
    @State private var provider = RevenueStore.shared.connected == [.stripe] ? RevenueProvider.gumroad : .stripe
    @State private var key = ""
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("Connect your sales").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.primary)
                Spacer()
                ForEach(RevenueProvider.allCases) { p in ToolPill(theme: theme, title: p.title, selected: provider == p) { provider = p; problem = nil } }
            }
            KeyField(theme: theme, placeholder: provider == .stripe ? "Restricted key (rk_live_…)" : "Access token", text: $key, onSubmit: connect)
            Text(provider == .stripe
                 ? "In Stripe, open Developers, API keys, Create restricted key, and give it Read access to Balance. Nothing else is needed, and it cannot move money."
                 : "In Gumroad, open Settings, Advanced, create an application and press Generate access token.")
                .font(.system(size: 11)).foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
            Text(problem ?? "The key is kept in the Keychain on this Mac and only sent to \(provider.title). Boro only reads.")
                .font(.system(size: 11)).foregroundStyle(problem == nil ? theme.secondary : .orange).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ToolPill(theme: theme, title: "Open \(provider.title)", symbol: "arrow.up.right.square") {
                    if let u = URL(string: provider == .stripe ? "https://dashboard.stripe.com/apikeys" : "https://gumroad.com/settings/advanced") { NSWorkspace.shared.open(u) }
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
            problem = await m.connect(provider, key: key)
            busy = false
            if problem == nil { key = "" }
        }
    }
}
