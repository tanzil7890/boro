import SwiftUI

// MARK: feat/extras - Weather tool: now, the next hours, the coming days, humidity, wind and UV.
// Uses the same Weather service (and the same 30 minute refresh) as the Home card.

struct WeatherHour: Identifiable, Equatable, Sendable {
    var id: Date { time }
    let time: Date
    let temperature: Double
    let code: Int
    let isDay: Bool
    let rainChance: Int?
}

struct WeatherDay: Identifiable, Equatable, Sendable {
    var id: Date { date }
    let date: Date
    let high: Double
    let low: Double
    let code: Int
    let rainChance: Int?
}

/// Reads the Open-Meteo forecast. Missing or null values are skipped, never guessed.
enum WeatherParser {
    struct Result: Equatable, Sendable {
        var hours: [WeatherHour] = []
        var days: [WeatherDay] = []
        var humidity: Int?
        var wind: Double?
        var feelsLike: Double?
        var uvMax: Double?
        var utcOffset = 0
    }

    static func numbers(_ any: Any?) -> [Double?] {
        (any as? [Any])?.map { ($0 as? NSNumber)?.doubleValue } ?? []
    }

    static func parse(_ obj: [String: Any]) -> Result {
        var out = Result()
        out.utcOffset = (obj["utc_offset_seconds"] as? NSNumber)?.intValue ?? 0
        let cur = obj["current"] as? [String: Any] ?? [:]
        out.humidity = (cur["relative_humidity_2m"] as? NSNumber).map { Int($0.doubleValue.rounded()) }
        out.wind = (cur["wind_speed_10m"] as? NSNumber)?.doubleValue
        out.feelsLike = (cur["apparent_temperature"] as? NSNumber)?.doubleValue

        // Times come as local wall-clock strings; the offset turns them into real instants.
        let zone = TimeZone(secondsFromGMT: out.utcOffset) ?? .gmt
        let hourly = obj["hourly"] as? [String: Any] ?? [:]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let ht = hourly["time"] as? [String] ?? []
        let temps = numbers(hourly["temperature_2m"]), codes = numbers(hourly["weather_code"])
        let isDay = numbers(hourly["is_day"]), rain = numbers(hourly["precipitation_probability"])
        for i in ht.indices {
            guard let t = f.date(from: ht[i]), i < temps.count, let temp = temps[i] else { continue }
            out.hours.append(WeatherHour(time: t, temperature: temp,
                                         code: Int((i < codes.count ? codes[i] : nil) ?? 0),
                                         isDay: ((i < isDay.count ? isDay[i] : nil) ?? 1) == 1,
                                         rainChance: (i < rain.count ? rain[i] : nil).map { Int($0) }))
        }
        let daily = obj["daily"] as? [String: Any] ?? [:]
        let df = DateFormatter()
        df.locale = f.locale; df.timeZone = zone; df.dateFormat = "yyyy-MM-dd"
        let dt = daily["time"] as? [String] ?? []
        let hi = numbers(daily["temperature_2m_max"]), lo = numbers(daily["temperature_2m_min"])
        let dc = numbers(daily["weather_code"]), dr = numbers(daily["precipitation_probability_max"])
        for i in dt.indices {
            guard let d = df.date(from: dt[i]), i < hi.count, i < lo.count, let h = hi[i], let l = lo[i] else { continue }
            out.days.append(WeatherDay(date: d, high: h, low: l, code: Int((i < dc.count ? dc[i] : nil) ?? 0),
                                       rainChance: (i < dr.count ? dr[i] : nil).map { Int($0) }))
        }
        out.uvMax = numbers(daily["uv_index_max"]).first ?? nil
        return out
    }

    static func uvLabel(_ uv: Double) -> String {
        switch uv {
        case ..<3: "Low"
        case ..<6: "Moderate"
        case ..<8: "High"
        case ..<11: "Very high"
        default: "Extreme"
        }
    }

    /// Made-up data for test launches (no network, no location).
    static func demo(now: Date = Date()) -> Result {
        var r = Result()
        r.utcOffset = TimeZone.current.secondsFromGMT(for: now)
        r.humidity = 64; r.wind = 13; r.feelsLike = 15; r.uvMax = 4.2
        let start = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        let codes = [2, 2, 3, 61, 61, 3, 1, 0]
        for i in 0..<24 {
            let t = start.addingTimeInterval(Double(i) * 3600)
            let h = Calendar.current.component(.hour, from: t)
            r.hours.append(WeatherHour(time: t, temperature: 16 + 4 * sin(Double(h - 8) / 24 * 2 * .pi), code: codes[i % codes.count],
                                       isDay: (7..<19).contains(h), rainChance: (i * 13) % 90))
        }
        let day = Calendar.current.startOfDay(for: now)
        for i in 0..<7 {
            r.days.append(WeatherDay(date: Calendar.current.date(byAdding: .day, value: i, to: day)!, high: 21 - Double(i % 4), low: 14 - Double(i % 3),
                                     code: codes[(i * 3) % codes.count], rainChance: (i * 17) % 80))
        }
        return r
    }
}

struct WeatherToolView: View {
    let theme: Theme
    private let w = Weather.shared
    @Bindable private var settings = AppSettings.shared

    private var zone: TimeZone { TimeZone(secondsFromGMT: w.details.utcOffset) ?? .current }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if w.temperature == nil {
                VStack(spacing: 8) {
                    Text(w.status).font(.system(size: 12)).foregroundStyle(theme.secondary)
                    ToolPill(theme: theme, title: "Weather settings", symbol: "gearshape") { AppDelegate.shared?.showSettings(page: .weather) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                hours
                days
            }
        }
        .onAppear { w.refreshIfStale() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: w.symbol + ".fill").symbolRenderingMode(theme.dark ? .multicolor : .hierarchical)
                .font(.system(size: 28)).foregroundStyle(theme.secondary)
            if let t = w.temperature {
                Text(degrees(t)).font(.system(size: 34, weight: .light)).foregroundStyle(theme.primary)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(w.city.isEmpty ? L("Weather") : w.city).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.primary).lineLimit(1)
                Text(L(w.condition, in: "weather")).font(.system(size: 11)).foregroundStyle(theme.secondary)
            }
            Spacer(minLength: 6)
            stat("Feels like", w.details.feelsLike.map(degrees))
            stat("Humidity", w.details.humidity.map { "\($0)%" })
            stat("Wind", w.details.wind.map { "\(Int($0.rounded())) \(settings.prefs.tempUnit == .fahrenheit ? "mph" : "km/h")" })
            stat("UV today", w.details.uvMax.map { "\(Int($0.rounded())) \(WeatherParser.uvLabel($0))" })
            HStack(spacing: 2) {
                unit("°C", .celsius)
                unit("°F", .fahrenheit)
            }
            .padding(2).background(Capsule().fill(theme.card))
        }
        .frame(height: 44)
    }

    private func unit(_ title: String, _ u: TempUnit) -> some View {
        let on = settings.prefs.tempUnit == u
        return Button { if !on { settings.prefs.tempUnit = u } } label: {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? theme.onAccent : theme.secondary)
                .padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(on ? theme.accent : .clear)).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(u == .celsius ? "Celsius" : "Fahrenheit")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func stat(_ title: String, _ value: String?) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: 1) {
                Text(L(title)).font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.tertiary)
                Text(value).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(theme.primary).lineLimit(1)
            }
            .fixedSize()
        }
    }

    private var hours: some View {
        let now = Date()
        let next = w.details.hours.filter { $0.time > now.addingTimeInterval(-3600) }.prefix(12)
        return HStack(spacing: 0) {
            ForEach(Array(next.enumerated()), id: \.element.id) { i, h in
                VStack(spacing: 4) {
                    Text(i == 0 ? "Now" : hourLabel(h.time)).font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.secondary).lineLimit(1)
                    Image(systemName: Weather.symbol(code: h.code, isDay: h.isDay) + ".fill")
                        .symbolRenderingMode(theme.dark ? .multicolor : .hierarchical).font(.system(size: 13)).foregroundStyle(theme.secondary).frame(height: 16)
                    Text(degrees(h.temperature)).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(theme.primary)
                    Text(h.rainChance.map { $0 >= 10 ? "\($0)%" : " " } ?? " ").font(.system(size: 9).monospacedDigit()).foregroundStyle(.blue)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
    }

    private var days: some View {
        HStack(spacing: 6) {
            ForEach(Array(w.details.days.prefix(7).enumerated()), id: \.element.id) { i, d in
                VStack(spacing: 5) {
                    Text(i == 0 ? "Today" : dayLabel(d.date)).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.secondary)
                    Image(systemName: Weather.symbol(code: d.code, isDay: true) + ".fill")
                        .symbolRenderingMode(theme.dark ? .multicolor : .hierarchical).font(.system(size: 17)).foregroundStyle(theme.secondary).frame(height: 20)
                    Text(degrees(d.high)).font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(theme.primary)
                    Text(degrees(d.low)).font(.system(size: 11).monospacedDigit()).foregroundStyle(theme.secondary)
                    Text(d.rainChance.map { "\($0)%" } ?? " ").font(.system(size: 9).monospacedDigit()).foregroundStyle(.blue)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
                .help(L(Weather.condition(code: d.code), in: "weather"))
            }
        }
    }

    private func degrees(_ v: Double) -> String { "\(Int(v.rounded()))°" }

    private func hourLabel(_ d: Date) -> String {
        var s = Date.FormatStyle.dateTime.hour()
        s.timeZone = zone
        return d.formatted(s)
    }

    private func dayLabel(_ d: Date) -> String {
        var s = Date.FormatStyle.dateTime.weekday(.abbreviated)
        s.timeZone = zone
        return d.formatted(s)
    }
}
