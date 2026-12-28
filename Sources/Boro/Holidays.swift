import Foundation

// MARK: feat/extras - public holidays, worked out on this Mac (no downloads).
// Only nationwide holidays with a fixed rule are listed. Regional days, one-off changes and holidays that follow
// a lunar calendar or a yearly announcement are left out rather than guessed.

struct Holiday: Equatable, Sendable {
    let date: Date
    let name: String
}

enum HolidayRegion: String, CaseIterable, Identifiable, Sendable {
    case au, br, ca, de, es, fr, gb, ie, `in`, it, nl, us, za
    var id: String { rawValue }

    var title: String {
        switch self {
        case .au: "Australia (national)"
        case .br: "Brazil (national)"
        case .ca: "Canada (federal)"
        case .de: "Germany (nationwide)"
        case .es: "Spain (national)"
        case .fr: "France"
        case .gb: "England and Wales"
        case .ie: "Ireland"
        case .in: "India (national days)"
        case .it: "Italy"
        case .nl: "Netherlands"
        case .us: "United States (federal)"
        case .za: "South Africa"
        }
    }

    func holidays(in year: Int) -> [Holiday] {
        let y = HolidayYear(year)
        var out: [Holiday] = []
        func add(_ d: Date?, _ name: String) { if let d { out.append(Holiday(date: d, name: name)) } }
        /// The day itself plus, when it falls on a weekend, the Monday (or Tuesday) that replaces it.
        func withSubstitute(_ d: Date, _ name: String, taken: [Date] = []) {
            add(d, name)
            guard y.isWeekend(d) else { return }
            var next = d
            repeat { next = y.adding(1, to: next) } while y.isWeekend(next) || taken.contains(next)
            add(next, name + " (substitute day)")
        }

        switch self {
        case .us:
            add(y.day(1, 1), "New Year's Day")
            add(y.nth(3, .monday, 1), "Martin Luther King Jr. Day")
            add(y.nth(3, .monday, 2), "Presidents' Day")
            add(y.last(.monday, 5), "Memorial Day")
            if year >= 2021 { add(y.day(6, 19), "Juneteenth") }
            add(y.day(7, 4), "Independence Day")
            add(y.nth(1, .monday, 9), "Labor Day")
            add(y.nth(2, .monday, 10), "Columbus / Indigenous Peoples' Day")
            add(y.day(11, 11), "Veterans Day")
            add(y.nth(4, .thursday, 11), "Thanksgiving")
            add(y.day(12, 25), "Christmas Day")
        case .gb:
            withSubstitute(y.day(1, 1), "New Year's Day")
            add(y.easter(-2), "Good Friday")
            add(y.easter(1), "Easter Monday")
            add(y.nth(1, .monday, 5), "Early May bank holiday")
            add(y.last(.monday, 5), "Spring bank holiday")
            add(y.last(.monday, 8), "Summer bank holiday")
            // The weekday right after Christmas may already be Boxing Day, so the substitute moves on.
            withSubstitute(y.day(12, 25), "Christmas Day", taken: [y.day(12, 26)])
            withSubstitute(y.day(12, 26), "Boxing Day", taken: y.isWeekend(y.day(12, 25)) ? [y.day(12, 27)] : [])
        case .ie:
            add(y.day(1, 1), "New Year's Day")
            if year >= 2023 {
                let first = y.day(2, 1)
                add(y.weekday(first) == .friday ? first : y.nth(1, .monday, 2), "St Brigid's Day")
            }
            add(y.day(3, 17), "St Patrick's Day")
            add(y.easter(1), "Easter Monday")
            add(y.nth(1, .monday, 5), "May bank holiday")
            add(y.nth(1, .monday, 6), "June bank holiday")
            add(y.nth(1, .monday, 8), "August bank holiday")
            add(y.last(.monday, 10), "October bank holiday")
            add(y.day(12, 25), "Christmas Day")
            add(y.day(12, 26), "St Stephen's Day")
        case .ca:
            add(y.day(1, 1), "New Year's Day")
            add(y.easter(-2), "Good Friday")
            add(y.lastBefore(.monday, 5, 25), "Victoria Day")
            add(y.day(7, 1), "Canada Day")
            add(y.nth(1, .monday, 9), "Labour Day")
            if year >= 2021 { add(y.day(9, 30), "National Day for Truth and Reconciliation") }
            add(y.nth(2, .monday, 10), "Thanksgiving")
            add(y.day(11, 11), "Remembrance Day")
            add(y.day(12, 25), "Christmas Day")
            add(y.day(12, 26), "Boxing Day")
        case .au:
            add(y.day(1, 1), "New Year's Day")
            add(y.day(1, 26), "Australia Day")
            add(y.easter(-2), "Good Friday")
            add(y.easter(1), "Easter Monday")
            add(y.day(4, 25), "Anzac Day")
            add(y.day(12, 25), "Christmas Day")
            add(y.day(12, 26), "Boxing Day")
        case .de:
            add(y.day(1, 1), "New Year's Day")
            add(y.easter(-2), "Good Friday")
            add(y.easter(1), "Easter Monday")
            add(y.day(5, 1), "Labour Day")
            add(y.easter(39), "Ascension Day")
            add(y.easter(50), "Whit Monday")
            add(y.day(10, 3), "German Unity Day")
            add(y.day(12, 25), "Christmas Day")
            add(y.day(12, 26), "Second day of Christmas")
        case .fr:
            add(y.day(1, 1), "New Year's Day")
            add(y.easter(1), "Easter Monday")
            add(y.day(5, 1), "Labour Day")
            add(y.day(5, 8), "Victory in Europe Day")
            add(y.easter(39), "Ascension Day")
            add(y.easter(50), "Whit Monday")
            add(y.day(7, 14), "Bastille Day")
            add(y.day(8, 15), "Assumption Day")
            add(y.day(11, 1), "All Saints' Day")
            add(y.day(11, 11), "Armistice Day")
            add(y.day(12, 25), "Christmas Day")
        case .es:
            add(y.day(1, 1), "New Year's Day")
            add(y.day(1, 6), "Epiphany")
            add(y.easter(-2), "Good Friday")
            add(y.day(5, 1), "Labour Day")
            add(y.day(8, 15), "Assumption Day")
            add(y.day(10, 12), "National Day")
            add(y.day(11, 1), "All Saints' Day")
            add(y.day(12, 6), "Constitution Day")
            add(y.day(12, 8), "Immaculate Conception")
            add(y.day(12, 25), "Christmas Day")
        case .it:
            add(y.day(1, 1), "New Year's Day")
            add(y.day(1, 6), "Epiphany")
            add(y.easter(0), "Easter Sunday")
            add(y.easter(1), "Easter Monday")
            add(y.day(4, 25), "Liberation Day")
            add(y.day(5, 1), "Labour Day")
            add(y.day(6, 2), "Republic Day")
            add(y.day(8, 15), "Ferragosto")
            add(y.day(11, 1), "All Saints' Day")
            add(y.day(12, 8), "Immaculate Conception")
            add(y.day(12, 25), "Christmas Day")
            add(y.day(12, 26), "St Stephen's Day")
        case .nl:
            add(y.day(1, 1), "New Year's Day")
            add(y.easter(0), "Easter Sunday")
            add(y.easter(1), "Easter Monday")
            let king = y.day(4, 27)
            add(y.weekday(king) == .sunday ? y.day(4, 26) : king, "King's Day")
            add(y.day(5, 5), "Liberation Day")
            add(y.easter(39), "Ascension Day")
            add(y.easter(49), "Whit Sunday")
            add(y.easter(50), "Whit Monday")
            add(y.day(12, 25), "Christmas Day")
            add(y.day(12, 26), "Second day of Christmas")
        case .in:
            add(y.day(1, 26), "Republic Day")
            add(y.day(8, 15), "Independence Day")
            add(y.day(10, 2), "Gandhi Jayanti")
        case .br:
            add(y.day(1, 1), "New Year's Day")
            add(y.easter(-2), "Good Friday")
            add(y.day(4, 21), "Tiradentes Day")
            add(y.day(5, 1), "Labour Day")
            add(y.day(9, 7), "Independence Day")
            add(y.day(10, 12), "Our Lady of Aparecida")
            add(y.day(11, 2), "All Souls' Day")
            add(y.day(11, 15), "Republic Proclamation Day")
            if year >= 2024 { add(y.day(11, 20), "Black Awareness Day") }
            add(y.day(12, 25), "Christmas Day")
        case .za:
            func za(_ d: Date, _ name: String) {   // a Sunday holiday moves on to the Monday
                add(d, name)
                if y.weekday(d) == .sunday { add(y.adding(1, to: d), name + " (observed)") }
            }
            za(y.day(1, 1), "New Year's Day")
            za(y.day(3, 21), "Human Rights Day")
            add(y.easter(-2), "Good Friday")
            add(y.easter(1), "Family Day")
            za(y.day(4, 27), "Freedom Day")
            za(y.day(5, 1), "Workers' Day")
            za(y.day(6, 16), "Youth Day")
            za(y.day(8, 9), "National Women's Day")
            za(y.day(9, 24), "Heritage Day")
            za(y.day(12, 16), "Day of Reconciliation")
            add(y.day(12, 25), "Christmas Day")
            za(y.day(12, 26), "Day of Goodwill")
        }
        return out.sorted { $0.date < $1.date }
    }

    /// Holidays from `start` up to (not including) `end`.
    func holidays(from start: Date, to end: Date) -> [Holiday] {
        let first = HolidayYear.calendar.component(.year, from: start)
        let last = HolidayYear.calendar.component(.year, from: end)
        guard first <= last else { return [] }
        return (first...last).flatMap(holidays(in:)).filter { $0.date >= start && $0.date < end }
    }
}

/// Date rules within one year, in the Mac's time zone.
struct HolidayYear {
    enum Weekday: Int { case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday }
    let year: Int
    init(_ year: Int) { self.year = year }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    func day(_ month: Int, _ day: Int) -> Date {
        let c = Self.calendar
        return c.startOfDay(for: c.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast)
    }
    func adding(_ days: Int, to d: Date) -> Date { Self.calendar.startOfDay(for: Self.calendar.date(byAdding: .day, value: days, to: d) ?? d) }
    func weekday(_ d: Date) -> Weekday? { Weekday(rawValue: Self.calendar.component(.weekday, from: d)) }
    func isWeekend(_ d: Date) -> Bool { let w = weekday(d); return w == .saturday || w == .sunday }

    func nth(_ n: Int, _ w: Weekday, _ month: Int) -> Date {
        let first = day(month, 1)
        let lead = (w.rawValue - (weekday(first)?.rawValue ?? 1) + 7) % 7
        return adding(lead + (n - 1) * 7, to: first)
    }
    func last(_ w: Weekday, _ month: Int) -> Date {
        let next = month == 12 ? HolidayYear(year + 1).day(1, 1) : day(month + 1, 1)
        return before(next, w)
    }
    /// The last given weekday strictly before a date in this year.
    func lastBefore(_ w: Weekday, _ month: Int, _ d: Int) -> Date { before(day(month, d), w) }
    private func before(_ d: Date, _ w: Weekday) -> Date {
        let back = ((weekday(d)?.rawValue ?? 1) - w.rawValue + 7) % 7
        return adding(back == 0 ? -7 : -back, to: d)
    }

    /// Easter Sunday (Gregorian computus) plus some days.
    func easter(_ offset: Int) -> Date {
        let a = year % 19, b = year / 100, c = year % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let dayOfMonth = (h + l - 7 * m + 114) % 31 + 1
        return adding(offset, to: day(month, dayOfMonth))
    }
}
