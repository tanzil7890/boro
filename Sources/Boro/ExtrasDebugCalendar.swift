import AppKit
import SwiftUI

// MARK: feat/extras - checks for holidays, calendar links and countdowns (isolated test instances only).

extension ExtrasDebug {
    /// new-event-snap:<name>  the New event form as a picture, at the width of the Calendar tool's right column.
    static func newEventPicture(_ name: String) {
        let theme = Theme.current
        let v = NSHostingView(rootView: NewEventForm(theme: theme, day: Date()) {}.frame(width: 300).padding(12)
            .background(theme.dark ? Color.black : .white).environment(\.colorScheme, theme.dark ? .dark : .light))
        v.frame = NSRect(origin: .zero, size: v.fittingSize)
        let w = NSWindow(contentRect: v.frame.offsetBy(dx: -30000, dy: 0), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = v
        w.orderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? FileManager.default.createDirectory(at: DebugChannel.snapshotDir, withIntermediateDirectories: true)
                try? rep.representation(using: .png, properties: [:])?.write(to: DebugChannel.snapshotDir.appendingPathComponent("\(name).png"))
            }
            w.close()
        }
    }

    static func calendarChecks() {
        var c = Checks()
        let utc = TimeZone(identifier: "UTC")!
        func ymd(_ d: Date) -> String {
            let p = Calendar.current.dateComponents([.year, .month, .day], from: d)
            return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
        }
        func stamp(_ d: Date, _ zone: TimeZone = TimeZone(identifier: "UTC")!) -> String {
            let p = ICSParser.calendar(zone).dateComponents([.year, .month, .day, .hour, .minute], from: d)
            return String(format: "%04d-%02d-%02d %02d:%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0, p.hour ?? 0, p.minute ?? 0)
        }
        func on(_ r: HolidayRegion, _ year: Int, _ name: String) -> String { r.holidays(in: year).first { $0.name == name }.map { ymd($0.date) } ?? "missing" }

        // Known dates.
        for (y, d) in [(2024, "2024-03-31"), (2025, "2025-04-20"), (2026, "2026-04-05"), (2027, "2027-03-28"), (2038, "2038-04-25")] {
            c.equal("Easter \(y)", ymd(HolidayYear(y).easter(0)), d)
        }
        c.equal("US Thanksgiving 2026", on(.us, 2026, "Thanksgiving"), "2026-11-26")
        c.equal("US Memorial Day 2027", on(.us, 2027, "Memorial Day"), "2027-05-31")
        c.equal("US Labor Day 2025", on(.us, 2025, "Labor Day"), "2025-09-01")
        c.equal("Victoria Day 2026", on(.ca, 2026, "Victoria Day"), "2026-05-18")
        c.equal("Victoria Day 2025", on(.ca, 2025, "Victoria Day"), "2025-05-19")
        c.equal("UK Christmas on Saturday 2021", on(.gb, 2021, "Christmas Day (substitute day)"), "2021-12-27")
        c.equal("UK Boxing Day on Sunday 2021", on(.gb, 2021, "Boxing Day (substitute day)"), "2021-12-28")
        c.equal("UK Christmas on Sunday 2022", on(.gb, 2022, "Christmas Day (substitute day)"), "2022-12-27")
        c.equal("UK Boxing Day on Saturday 2026", on(.gb, 2026, "Boxing Day (substitute day)"), "2026-12-28")
        c.equal("UK New Year on Saturday 2022", on(.gb, 2022, "New Year's Day (substitute day)"), "2022-01-03")
        c.equal("St Brigid's Day 2026", on(.ie, 2026, "St Brigid's Day"), "2026-02-02")
        c.equal("German Ascension Day 2026", on(.de, 2026, "Ascension Day"), "2026-05-14")
        c.equal("King's Day on a Sunday 2025", on(.nl, 2025, "King's Day"), "2025-04-26")
        c.equal("South Africa Sunday holiday 2027", on(.za, 2027, "Human Rights Day (observed)"), "2027-03-22")
        let window = HolidayRegion.us.holidays(from: HolidayYear(2026).day(12, 1), to: HolidayYear(2027).day(1, 11)).map { ymd($0.date) }
        c.equal("a window across New Year", window, ["2026-12-25", "2027-01-01"])

        // iCalendar.
        let ics = """
        BEGIN:VCALENDAR\r
        BEGIN:VEVENT\r
        UID:one\r
        SUMMARY:Lunch\\, with Sam and a very long title that is fol\r
         ded onto a second line\r
        DTSTART:20260105T120000Z\r
        DTEND:20260105T130000Z\r
        LOCATION:https://meet.google.com/abc-defg-hij\r
        BEGIN:VALARM\r
        TRIGGER:-PT10M\r
        DESCRIPTION:not the event's text\r
        END:VALARM\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:weekly\r
        SUMMARY:Stand-up\r
        DTSTART;TZID=America/New_York:20260302T090000\r
        DURATION:PT15M\r
        RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=5\r
        EXDATE;TZID=America/New_York:20260304T090000\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:weekly\r
        SUMMARY:Stand-up moved\r
        RECURRENCE-ID;TZID=America/New_York:20260309T090000\r
        DTSTART;TZID=America/New_York:20260309T110000\r
        DTEND;TZID=America/New_York:20260309T111500\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:allday\r
        SUMMARY:Holiday\r
        DTSTART;VALUE=DATE:20260110\r
        DTEND;VALUE=DATE:20260112\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:gone\r
        SUMMARY:Cancelled\r
        STATUS:CANCELLED\r
        DTSTART:20260105T120000Z\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        SUMMARY:No start\r
        END:VEVENT\r
        END:VCALENDAR
        """
        let ev = ICSParser.parse(ics)
        c.equal("events read", ev.map(\.uid), ["one", "weekly", "weekly", "allday"])
        c.equal("folded and escaped title", ev.first?.title, "Lunch, with Sam and a very long title that is folded onto a second line")
        c.equal("meeting link", MeetingLinks.joinURL(in: [ev.first?.linkText ?? ""])?.host, "meet.google.com")
        c.equal("alarm text ignored", ev.first?.linkText.contains("not the event") ?? true, false)
        c.equal("all day", ev.last.map { [$0.allDay ? "yes" : "no", ymd($0.start), ymd($0.end)] } ?? [], ["yes", "2026-01-10", "2026-01-12"])
        let from = ICSParser.date("20260301T000000Z", [:])!.date, to = ICSParser.date("20260401T000000Z", [:])!.date
        // 2 March is 14:00 UTC; after the clocks change on 8 March, 9:00 in New York is 13:00 UTC.
        c.equal("weekly rule: count, exception, moved day, clock change", ICSParser.occurrences(of: ev[1], from: from, to: to).map { stamp($0) },
                ["2026-03-02 14:00", "2026-03-11 13:00", "2026-03-16 13:00"])
        func rule(_ start: String, _ r: String, _ a: String, _ b: String) -> [String] {
            let e = ICSParser.parse("BEGIN:VEVENT\nUID:x\nDTSTART:\(start)\nDTEND:\(start)\nRRULE:\(r)\nEND:VEVENT").first!
            return ICSParser.occurrences(of: e, from: ICSParser.date(a, [:])!.date, to: ICSParser.date(b, [:])!.date).map { stamp($0, utc) }
        }
        c.equal("last Friday of the month", rule("20260130T100000Z", "FREQ=MONTHLY;BYDAY=-1FR", "20260301T000000Z", "20260501T000000Z"), ["2026-03-27 10:00", "2026-04-24 10:00"])
        c.equal("the 31st skips short months", rule("20260131T100000Z", "FREQ=MONTHLY", "20260201T000000Z", "20260601T000000Z"), ["2026-03-31 10:00", "2026-05-31 10:00"])
        c.equal("last working day", rule("20260130T100000Z", "FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1", "20260501T000000Z", "20260601T000000Z"), ["2026-05-29 10:00"])
        c.equal("old daily event, far window", rule("20060101T080000Z", "FREQ=DAILY", "20260601T000000Z", "20260603T000000Z"), ["2026-06-01 08:00", "2026-06-02 08:00"])
        c.equal("every other week", rule("20260105T080000Z", "FREQ=WEEKLY;INTERVAL=2", "20260601T000000Z", "20260701T000000Z"), ["2026-06-08 08:00", "2026-06-22 08:00"])
        c.equal("until", rule("20260105T080000Z", "FREQ=DAILY;UNTIL=20260107T080000Z", "20260101T000000Z", "20260201T000000Z"), ["2026-01-05 08:00", "2026-01-06 08:00", "2026-01-07 08:00"])
        c.equal("yearly leap day", rule("20240229T080000Z", "FREQ=YEARLY", "20250101T000000Z", "20290101T000000Z"), ["2028-02-29 08:00"])
        c.equal("yearly rule by month", rule("20260309T080000Z", "FREQ=YEARLY;BYMONTH=3;BYDAY=2MO", "20270101T000000Z", "20280101T000000Z"), ["2027-03-08 08:00"])
        c.check("nonsense is not an event", ICSParser.parse("<html>hello</html>").isEmpty)
        let begin = Date()
        let many = (0..<3000).map { "BEGIN:VEVENT\nUID:\($0)\nSUMMARY:E\($0)\nDTSTART:20100101T080000Z\nDTEND:20100101T090000Z\nRRULE:FREQ=DAILY\nEND:VEVENT" }.joined(separator: "\n")
        let big = ICSParser.parse(many)
        c.equal("large file", big.count, 3000)
        c.check("large file is quick", Date().timeIntervalSince(begin) < 3, String(format: "%.2f s", Date().timeIntervalSince(begin)))

        // Links.
        c.equal("webcal becomes https", CalendarFeeds.cleaned("webcal://example.com/a.ics"), "https://example.com/a.ics")
        c.equal("http refused", CalendarFeeds.cleaned("http://example.com/a.ics"), nil)
        c.equal("file refused", CalendarFeeds.cleaned("file:///etc/passwd"), nil)
        c.equal("only the host is shown", CalendarFeed(url: "https://example.com/private-abc/basic.ics", name: "").host, "example.com")

        // Countdown and due dates.
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        c.equal("in 5 min", EventCountdown.text(to: now.addingTimeInterval(290), now: now), "in 5 min")
        c.equal("in 1 h 20 min", EventCountdown.text(to: now.addingTimeInterval(4800), now: now), "in 1 h 20 min")
        c.equal("in 2 h", EventCountdown.text(to: now.addingTimeInterval(7200), now: now), "in 2 h")
        c.equal("started", EventCountdown.text(to: now.addingTimeInterval(-1), now: now), nil)
        c.equal("tomorrow is too far", EventCountdown.text(to: now.addingTimeInterval(86_400), now: now), nil)
        c.equal("due today has no time", ReminderDue.today.date(picked: now, now: now), Calendar.current.startOfDay(for: now))
        c.equal("no due date", ReminderDue.none.date(picked: now, now: now), nil)
        c.check("picking starts at the next hour", ReminderDue.nextHour(now) > now && ReminderDue.nextHour(now).timeIntervalSince(now) <= 3600)
        c.report("extras-cal")
    }
}
