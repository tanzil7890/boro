import Foundation

// MARK: feat/extras - checks for Analytics and Revenue, and commands that connect them to a mock server.

extension ExtrasDebug {
    static func stats(_ cmd: String, _ arg: String) {
        let a = arg.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        switch cmd {
        case "analytics-connect":
            guard a.count == 3, let p = AnalyticsSite.Provider(rawValue: a[0]) else { return }
            Task { lastAnswer = await AnalyticsStore.shared.connect(provider: p, site: a[1], base: "", key: a[2]) ?? "ok" }
        case "analytics-range": AnalyticsStore.shared.range = StatRange(rawValue: arg) ?? .today; Task { await AnalyticsStore.shared.refresh() }
        case "analytics-live": AnalyticsStore.shared.setLiveInNotch(arg == "on")
        case "revenue-connect":
            guard a.count == 2, let p = RevenueProvider(rawValue: a[0]) else { return }
            Task { lastAnswer = await RevenueStore.shared.connect(p, key: a[1]) ?? "ok" }
        case "revenue-range": RevenueStore.shared.range = StatRange(rawValue: arg) ?? .today; Task { await RevenueStore.shared.refresh() }
        case "stats-info":
            let s = AnalyticsStore.shared, r = RevenueStore.shared
            var lines = ["answer: \(lastAnswer)", "visitors: \(s.shown?.visitors ?? -1)", "pageviews: \(s.shown?.pageviews ?? -1)", "live: \(s.site.flatMap { s.live[$0.id] } ?? -1)", "analytics problem: \(s.problem ?? "-")"]
            for l in AnalyticsList.allCases { lines.append("\(l.rawValue): " + (s.shown?.lists[l] ?? []).map { "\($0.name)=\($0.visitors)" }.joined(separator: "|")) }
            lines.append("connected: \(r.connected.map(\.rawValue).joined(separator: ","))")
            for t in r.current?.totals ?? [] { lines.append("total \(t.currency): sales \(t.sales) refunds \(t.refunds) fees \(t.fees) net \(t.net) count \(t.count) days \(t.byDay)") }
            for b in r.current?.balances ?? [] { lines.append("balance \(b.currency): \(b.available) \(b.pending)") }
            lines.append("cut: \(r.current?.cut ?? false)"); lines.append("revenue problem: \(r.problem ?? "-")")
            lines.append("capsule: \(ActivityCenter.shared.activities.first { $0.id == "analytics-live" }?.text ?? "-")")
            ToolsDebug.report("stats", lines.joined(separator: "\n") + "\n")
        default: break
        }
    }

    private static var lastAnswer = "-"

    static func statsChecks() {
        var c = Checks()
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/London")!
        let now = ISO8601DateFormatter().date(from: "2026-06-10T22:30:00Z")!     // 23:30 in London
        c.equal("today starts at local midnight", StatRange.today.start(now: now, cal), ISO8601DateFormatter().date(from: "2026-06-09T23:00:00Z")!)
        c.equal("7 days include today", StatRange.day(StatRange.week.start(now: now, cal), cal), "2026-06-04")

        // Analytics requests
        c.equal("domain cleaned", AnalyticsAPI.cleanSite(" https://www.Example.com/ "), "example.com")
        c.equal("server cleaned", AnalyticsAPI.cleanBase("stats.example.com/"), "https://stats.example.com")
        c.equal("unsafe servers refused", ["http://stats.example.com", "https://a:b@example.com", "https://example.com/x?y=1", "file:///etc", "localhost"].compactMap(AnalyticsAPI.cleanBase), [])
        var site = AnalyticsSite(); site.site = "example.com"
        let q = AnalyticsAPI.request(.list(.sources), site, key: "k1234567", range: .week, now: now, cal)
        let body = (q?.httpBody).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        c.equal("Plausible dates", body?["date_range"] as? [String], ["2026-06-04", "2026-06-10"])
        c.equal("Plausible sources", body?["dimensions"] as? [String], ["visit:source"])
        c.equal("key is in the header", q?.value(forHTTPHeaderField: "Authorization"), "Bearer k1234567")
        c.check("key is not in the address", q?.url?.absoluteString.contains("k1234567") == false)
        func data(_ s: String) -> Data { Data(s.utf8) }
        c.check("Plausible totals", AnalyticsAPI.totals(data(#"{"results":[{"metrics":[120,340],"dimensions":[]}]}"#), .plausible).map { $0 == (120, 340) } == true)
        c.equal("Plausible list, empty source is direct", AnalyticsAPI.list(data(#"{"results":[{"metrics":[5],"dimensions":["Google"]},{"metrics":[9],"dimensions":[""]}]}"#), .plausible, .sources), [.init(name: "Direct", visitors: 9), .init(name: "Google", visitors: 5)])
        c.equal("Plausible live", AnalyticsAPI.live(data("17"), .plausible), 17)
        c.equal("DataFast live", AnalyticsAPI.live(data(#"{"status":"success","data":[{"visitors":42}]}"#), .datafast), 42)
        c.check("DataFast totals", AnalyticsAPI.totals(data(#"{"status":"success","data":[{"visitors":10,"pageviews":20}]}"#), .datafast).map { $0 == (10, 20) } == true)
        c.check("nonsense is an error, not zero", AnalyticsAPI.totals(data("<html>"), .plausible) == nil && AnalyticsAPI.list(data("{}"), .datafast, .pages) == nil && AnalyticsAPI.live(data("{}"), .plausible) == nil)

        // Money
        let us = Locale(identifier: "en_US")
        c.equal("dollars", RevenueAPI.money(123_456, "usd", locale: us), "$1,234.56")
        c.equal("yen has no cents", RevenueAPI.money(5_000, "jpy", locale: us), "¥5,000")
        c.equal("dinar has three decimals", RevenueAPI.money(12_345, "kwd", locale: us).filter { $0.isNumber || $0 == "." }, "12.345")
        c.equal("negative", RevenueAPI.money(-250, "usd", locale: us), "-$2.50")

        // Stripe
        let t = Int(now.timeIntervalSince1970)
        func tx(_ id: String, _ kind: String, _ amount: Int, _ fee: Int, _ cur: String = "usd", ago: Int = 60) -> String {
            #"{"id":"\#(id)","amount":\#(amount),"fee":\#(fee),"net":\#(amount - fee),"currency":"\#(cur)","type":"\#(kind)","reporting_category":"\#(kind)","created":\#(t - ago)}"#
        }
        let page = "{\"has_more\":true,\"data\":[" + [tx("a", "charge", 10_000, 320), tx("b", "charge", 2_000, 88), tx("c", "refund", -2_000, 0), tx("d", "fee", -500, 0), tx("e", "payout", -90_000, 0), tx("f", "topup", 7_000, 0),
                                                     tx("g", "dispute", -1_000, 1_500), tx("h", "charge", 700, 30, "eur"), tx("z", "charge", 999, 0, ago: 3 * 86_400)].joined(separator: ",") + "]}"
        let read = RevenueAPI.entries(data(page), .stripe)
        c.equal("next page starts after the last one", read?.next, "z")
        let sum = RevenueSummary.make(read?.list ?? [], range: .today, now: now, cal)
        c.equal("busiest currency first", sum.map(\.currency), ["usd", "eur"])
        c.equal("sales, refunds, fees", sum.first.map { [$0.sales, $0.refunds, $0.fees, $0.count] }, [12_000, -3_000, 320 + 88 + 500 + 1_500, 2])
        c.equal("net", sum.first?.net, 12_000 - 3_000 - 2_408)
        c.equal("the day's bar is the net", sum.first?.byDay, [6_592])
        let week = RevenueSummary.make(read?.list ?? [], range: .week, now: now, cal).first
        c.equal("week: right day", week?.byDay, [0, 0, 0, 999, 0, 0, 6_592])
        c.equal("balance", RevenueAPI.balances(data(#"{"available":[{"amount":5000,"currency":"usd"},{"amount":10,"currency":"eur"}],"pending":[{"amount":700,"currency":"usd"}]}"#)),
                [.init(currency: "usd", available: 5000, pending: 700), .init(currency: "eur", available: 10, pending: 0)])
        c.check("full Stripe keys refused", RevenueProvider.stripe.objection(to: "sk_live_1234") != nil && RevenueProvider.stripe.objection(to: "rk_live_1234") == nil && RevenueProvider.stripe.objection(to: "pk_live_1") != nil)
        let sq = RevenueAPI.sales(.stripe, key: "rk_test", since: now, page: "txn_1")
        c.check("Stripe key only in the header", sq?.url?.absoluteString.contains("rk_test") == false && sq?.value(forHTTPHeaderField: "Authorization") == "Basic " + data("rk_test:").base64EncodedString())
        c.check("Stripe page", sq?.url?.query?.contains("starting_after=txn_1") == true)

        // Gumroad
        let g = #"{"success":true,"next_page_key":"k2","sales":[{"price":1000,"gumroad_fee":150,"created_at":"2026-06-10T10:00:00Z","currency":"usd"},{"price":2000,"gumroad_fee":250,"processor_fee_cents":88,"created_at":"2026-06-10T11:00:00Z","refunded":true},{"price":1000,"gumroad_fee":150,"created_at":"2026-06-10T12:00:00.123Z","currency":"usd","partially_refunded":true,"amount_refundable_in_currency":"7.50"},{"price":0,"created_at":"2026-06-10T12:00:00Z"}]}"#
        let gr = RevenueAPI.entries(data(g), .gumroad)
        c.equal("Gumroad next page", gr?.next, "k2")
        let gs = RevenueSummary.make(gr?.list ?? [], range: .today, now: now, cal).first
        c.equal("Gumroad sales, refunds, fees", gs.map { [$0.sales, $0.refunds, $0.fees, $0.count] }, [4_000, -2_250, 638, 3])
        c.check("Gumroad refusal is an error", RevenueAPI.entries(data(#"{"success":false}"#), .gumroad) == nil)
        c.check("plus sign in a key survives", RevenueAPI.sales(.gumroad, key: "ab+cd=", since: now, page: nil)?.url?.absoluteString.contains("ab%2Bcd") == true)
        c.equal("keys cleaned", [KeyVault.clean("  rk_live_12345\n"), KeyVault.clean("short"), KeyVault.clean("two words here"), KeyVault.clean("abc\u{200B}defgh")], ["rk_live_12345", nil, nil, nil])
        c.report("extras-stats")
    }
}
