import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: feat/extras - checks and demo states for Screen Time, Converter, Message, Shelves, Notes, Timer and Phone.

extension ExtrasDebug {
    // MARK: Demo states (for pictures and for the outside client that tests the phone server)

    static func demo(_ cmd: String, _ arg: String) {
        switch cmd {
        case "time-demo":
            var log = ScreenLog()
            let cal = Calendar.current, today = cal.startOfDay(for: Date())
            let apps: [(String, String, Double)] = [("com.apple.Safari", "Safari", 95), ("com.apple.dt.Xcode", "Xcode", 140), ("com.apple.mail", "Mail", 22), ("com.apple.finder", "Finder", 9), ("com.apple.Notes", "Notes", 31)]
            for d in 0..<7 {
                var t = cal.date(byAdding: .day, value: -d, to: today)!.addingTimeInterval(9 * 3600)
                for a in apps {
                    let end = t.addingTimeInterval(a.2 * 60 * (1 - Double(d) * 0.09))
                    // `prune` works from the newest day, so add as if it were still today.
                    var one = ScreenLog(); one.add(a.0, name: a.1, from: t, to: end)
                    log.names.merge(one.names) { $1 }
                    for x in one.days {
                        if let i = log.days.firstIndex(where: { $0.day == x.day }) {
                            log.days[i].apps.merge(x.apps, uniquingKeysWith: +)
                            for h in 0..<24 { log.days[i].hours[h] += x.hours[h] }
                        } else { log.days.append(x) }
                    }
                    t = end
                }
            }
            log.days.sort { $0.day < $1.day }
            AppSettings.shared.prefs.extras.screenTime = true
            ScreenTime.shared.setForTesting(log)
        case "message-demo":
            var m = BoroMessage()
            m.text = arg.isEmpty ? "In a meeting, back at 3" : arg.replacingOccurrences(of: "_", with: " ")
            m.colour = "green"; m.on = true
            MessageStore.shared.message = m
        case "convert-demo":
            let dir = testFolder("convert-demo")
            let photo = dir.appendingPathComponent("Holiday photo.png")
            try? picture(900, 600, noise: true).write(to: photo)
            ConverterModel.shared.add([photo])
            if arg == "run" { ConverterModel.shared.format = .jpg; ConverterModel.shared.maxBytes = 200_000; ConverterModel.shared.run() }
        case "shelf-demo":
            let s = Shelves.shared
            ShelfStore.shared.addText("On the first shelf")
            s.add(); if let id = s.current { s.rename(id, "Invoices") }
            ShelfStore.shared.addText("Invoice number 2041")
            ShelfStore.shared.addLink(URL(string: "https://example.com/invoice")!)
        case "notes-demo":
            let n = NotesStore.shared
            n.loadIfNeeded()
            n.add(); n.edit(n.selected!, "Meeting ideas\nTalk to Ana about the launch")
            n.add(); n.edit(n.selected!, "Oat milk\nBread\nCoffee beans")
            n.toggleChecklist(n.selected!)
            n.edit(n.selected!, "- [x] Oat milk\n- [ ] Bread\n- [ ] Coffee beans")
            n.togglePin(n.selected!)
        case "pomodoro-demo":
            AppSettings.shared.prefs.extras.pomodoro = true
            FocusTimer.shared.startTimer()
            if arg == "break" { FocusTimer.shared.finishPhaseForTesting() }
        case "phone-start":
            AppSettings.shared.prefs.extras.dropRequirePIN = arg != "nopin"
            PhoneDrop.shared.start()
        case "phone-stop": PhoneDrop.shared.stop()
        case "phone-share": PhoneDrop.shared.share([URL(fileURLWithPath: arg)])
        case "phone-info":
            let p = PhoneDrop.shared
            ToolsDebug.report("phone", "\(p.link?.absoluteString ?? "-")\n\(p.pin ?? "-")\n\(PhoneDrop.folder.path)\n\(p.state)\n\(p.received.count)\n\(p.received.compactMap(\.text).joined(separator: "|"))\n\(p.problem ?? "-")\n")
        default: break
        }
    }

    private static func testFolder(_ name: String) -> URL {
        let u = Env.supportDir.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// A PNG with a transparent left half, or noise that is hard to compress.
    private static func picture(_ w: Int, _ h: Int, noise: Bool) -> Data {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        var seed: UInt32 = 7
        for i in 0..<(w * h) {
            if noise {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                px[i * 4] = UInt8(truncatingIfNeeded: seed >> 24); px[i * 4 + 1] = UInt8(truncatingIfNeeded: seed >> 16); px[i * 4 + 2] = UInt8((i % w) * 255 / w); px[i * 4 + 3] = 255
            } else if i % w >= w / 2 { px[i * 4] = 200; px[i * 4 + 3] = 255 }
        }
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let out = NSMutableData()
        let d = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(d, image, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        CGImageDestinationFinalize(d)
        return out as Data
    }

    // MARK: Checks

    static func moreChecks() {
        var c = Checks()
        time(&c); convert(&c); notes(&c); shelves(&c); pomodoro(&c); phone(&c)
        c.report("extras-more")
    }

    private static func time(_ c: inout Checks) {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/London")!
        func at(_ s: String) -> Date { let f = ISO8601DateFormatter(); return f.date(from: s)! }
        var l = ScreenLog()
        l.add("a", name: "A", from: at("2026-01-10T23:50:00Z"), to: at("2026-01-11T00:20:00Z"), cal)
        c.equal("midnight: first day", l.seconds(on: "2026-01-10"), 600)
        c.equal("midnight: second day", l.seconds(on: "2026-01-11"), 1200)
        c.equal("hour 23", l.days.first?.hours[23], 600)
        c.equal("hour 0", l.days.last?.hours[0], 1200)
        l.add("a", name: "A", from: at("2026-01-11T09:59:00Z"), to: at("2026-01-11T11:01:00Z"), cal)
        c.equal("split over three hours", l.days.last.map { [$0.hours[9], $0.hours[10], $0.hours[11]] }, [60, 3600, 60])
        var dst = ScreenLog()   // clocks go forward at 01:00 on 29 March 2026
        dst.add("a", name: "A", from: at("2026-03-29T00:30:00Z"), to: at("2026-03-29T01:30:00Z"), cal)
        c.equal("summer time change loses nothing", dst.days.last?.total, 3600)
        c.equal("clock jumps from 0 to 2", dst.days.last.map { [$0.hours[0], $0.hours[1], $0.hours[2]] }, [1800, 0, 1800])
        l.add("b", name: "B", from: at("2026-01-19T09:00:00Z"), to: at("2026-01-19T09:01:00Z"), cal)
        c.equal("old days are dropped", l.days.map(\.day), ["2026-01-19"])
        c.equal("names of dropped apps too", l.names, ["b": "B"])
        let t = at("2026-01-10T12:00:00Z")
        c.equal("busy: counts to now", ScreenTime.countedUntil(from: t.addingTimeInterval(-60), now: t, idle: 10, filmPlaying: false), t)
        c.equal("away: nothing more", ScreenTime.countedUntil(from: t.addingTimeInterval(-60), now: t, idle: 900, filmPlaying: false), t.addingTimeInterval(-60))
        c.equal("film: still counts", ScreenTime.countedUntil(from: t.addingTimeInterval(-60), now: t, idle: 900, filmPlaying: true), t)
        c.equal("short text", [ScreenTime.short(20), ScreenTime.short(3600), ScreenTime.short(5400)], ["0 min", "1 h", "1 h 30 min"])
    }

    private static func info(_ u: URL) -> (w: Int, h: Int, type: String, gps: Bool)? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return nil }
        return (p[kCGImagePropertyPixelWidth] as? Int ?? 0, p[kCGImagePropertyPixelHeight] as? Int ?? 0, (CGImageSourceGetType(s) as String?) ?? "", p[kCGImagePropertyGPSDictionary] != nil)
    }

    private static func convert(_ c: inout Checks) {
        let dir = testFolder("convert-\(UUID().uuidString.prefix(6))")
        let fm = FileManager.default
        func size(_ u: URL) -> Int { (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? -1 }
        let clear = dir.appendingPathComponent("clear.png"), noisy = dir.appendingPathComponent("noisy.png")
        let original = picture(600, 400, noise: true)
        try? picture(300, 200, noise: false).write(to: clear)
        try? original.write(to: noisy)
        do {
            c.check("test picture has a location", info(noisy)?.gps == true)
            for f in ConvertFormat.allCases {
                let out = try ImageConverter.convert(clear, ConvertJob(format: f))
                c.check("\(f.title) written", out.count == 1 && size(out[0]) > 0, out[0].lastPathComponent)
            }
            let jpg = dir.appendingPathComponent("clear.jpg")
            c.equal("JPG is a JPG", info(jpg)?.type, "public.jpeg")
            c.equal("same size", info(jpg).map { [$0.w, $0.h] }, [300, 200])
            if let i = try? ImageConverter.load(jpg, maxSide: nil), let r = NSBitmapImageRep(cgImage: i).colorAt(x: 20, y: 100) {
                c.check("see-through becomes white, not black", r.redComponent > 0.97 && r.greenComponent > 0.97 && r.blueComponent > 0.97)
            } else { c.check("see-through becomes white, not black", false) }
            c.equal("existing PNG not replaced", fm.fileExists(atPath: dir.appendingPathComponent("clear 2.png").path), true)
            let photo = try ImageConverter.convert(noisy, ConvertJob(format: .jpg))[0]
            c.equal("location left out", info(photo)?.gps, false)
            for limit in [200_000, 40_000, 8_000] {
                let o = try ImageConverter.convert(noisy, ConvertJob(format: .jpg, maxBytes: limit))[0]
                c.check("JPG under \(limit)", size(o) <= limit && size(o) > limit / 4, "\(size(o)) bytes, \(info(o)?.w ?? 0) px")
            }
            let p = try ImageConverter.convert(noisy, ConvertJob(format: .png, maxBytes: 100_000))[0]
            c.check("PNG under 100 KB", size(p) <= 100_000, "\(size(p)) bytes, \(info(p)?.w ?? 0) px")
            c.equal("longest side", try info(ImageConverter.convert(noisy, ConvertJob(format: .png, maxSide: 150))[0]).map { [$0.w, $0.h] }, [150, 100])
            c.equal("never made bigger", try info(ImageConverter.convert(clear, ConvertJob(format: .png, maxSide: 4096))[0]).map { [$0.w, $0.h] }, [300, 200])
            let ico = try Data(contentsOf: dir.appendingPathComponent("clear.ico"))
            c.equal("ICO header", Array(ico.prefix(6)), [0, 0, 1, 0, 6, 0])
            c.equal("ICO opens, largest 256", CGImageSourceCreateWithData(ico as CFData, nil).map { s in (0..<CGImageSourceGetCount(s)).compactMap { CGImageSourceCreateImageAtIndex(s, $0, nil)?.width }.max() }, 256)
            let one = try ImageConverter.onePDF([clear, noisy], ConvertJob(format: .pdf))
            c.equal("one PDF, two pages", CGPDFDocument(one as CFURL)?.numberOfPages, 2)
            let pages = try ImageConverter.convert(one, ConvertJob(format: .png))
            c.equal("PDF to one picture per page", pages.count, 2)
            c.equal("page size at 144 dpi", info(pages[0]).map { [$0.w, $0.h] }, [600, 400])
            c.check("original untouched", (try? Data(contentsOf: noisy)) == original)
        } catch { c.check("conversions ran", false, error.localizedDescription) }
        let bad = dir.appendingPathComponent("bad.png")
        try? Data("not a picture".utf8).write(to: bad)
        c.check("broken file refused", (try? ImageConverter.convert(bad, ConvertJob())) == nil)
        c.check("impossible limit reported", (try? ImageConverter.convert(noisy, ConvertJob(format: .jpg, maxBytes: 100))) == nil)
    }

    private static func notes(_ c: inout Checks) {
        let n = "Milk\n- [x] Bread\n\n- [ ] Eggs and "
        c.equal("lines read", ChecklistLine.parse(n), [.init(text: "Milk"), .init(text: "Bread", done: true), .init(text: "Eggs and ")])
        c.equal("space at the end kept while typing", ChecklistLine.parse(ChecklistLine.text([.init(text: "oat ")])), [.init(text: "oat ")])
        c.equal("empty item kept", ChecklistLine.parse("- [ ] "), [.init(text: "")])
        c.equal("back to text", ChecklistLine.text(ChecklistLine.parse(n)), "- [ ] Milk\n- [x] Bread\n- [ ] Eggs and ")
        c.equal("progress", ChecklistLine.progress(ChecklistLine.text(ChecklistLine.parse(n))), "1 of 3")
        c.equal("plain note has no progress", ChecklistLine.progress("a - [note"), nil)
        let old = #"[{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","text":"old note","updated":700000000}]"#
        let q = try? JSONDecoder().decode([QuickNote].self, from: Data(old.utf8))
        c.check("notes from an older version open", q?.first?.text == "old note" && q?.first?.pinned == false && q?.first?.checklist == false)
        let s = NotesStore.shared
        s.loadIfNeeded()
        s.add(); let a = s.selected!; s.edit(a, "first")
        s.add(); let b = s.selected!; s.edit(b, "second")
        s.togglePin(a)
        c.equal("pinned note on top", s.notes.first?.id, a)
        s.add(); let d = s.selected!
        c.check("new note goes under pinned ones", s.notes.first?.id == a && s.notes.dropFirst().first?.id == d)
        for id in [a, b, d] { s.delete(id) }
    }

    private static func shelves(_ c: inout Checks) {
        let old = #"{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","kind":"text","name":"old","added":700000000,"text":"old"}"#
        let item = try? JSONDecoder().decode(ShelfItem.self, from: Data(old.utf8))
        c.check("shelf items from an older version open", item?.name == "old" && item?.shelf == nil)
        let s = Shelves.shared, store = ShelfStore.shared
        let before = store.items(on: nil).count
        store.addText("one")
        s.add(); let id = s.current!; s.rename(id, "  Work  ")
        store.addText("two"); store.addText("three")
        c.equal("name trimmed", s.currentName, "Work")
        c.equal("new things land on the open shelf", store.items(on: id).count, 2)
        c.equal("first shelf keeps its own", store.items(on: nil).count, before + 1)
        if let x = store.items(on: id).first { store.move(x, to: nil) }
        c.equal("moved", [store.items(on: id).count, store.items(on: nil).count], [1, before + 2])
        store.copyAll(on: nil)
        c.check("copy all", (Env.pasteboard.pasteboardItems?.count ?? 0) == before + 2)
        s.delete(id)
        c.equal("deleting a shelf keeps its items", store.items(on: nil).count, before + 3)
        c.equal("back on the first shelf", s.current, nil)
    }

    private static func pomodoro(_ c: inout Checks) {
        var phase = FocusTimer.Phase.work, session = 1, seen: [String] = ["work1"]
        while let n = Pomodoro.next(after: phase, session: session, of: 3) { phase = n.phase; session = n.session; seen.append("\(phase.rawValue)\(session)") }
        c.equal("one round", seen, ["work1", "rest1", "work2", "rest2", "work3", "longRest3"])
        let t = FocusTimer.shared
        var p = AppSettings.shared.prefs
        let was = p
        p.focusMatch = false; p.extras.pomodoro = true; p.extras.pomodoroSessions = 2; p.extras.pomodoroLongBreak = 20
        AppSettings.shared.prefs = p
        t.reset()
        t.startTimer(); c.equal("starts at session 1", [t.phase.rawValue, t.phaseLabel], ["work", "1 of 2"])
        t.finishPhaseForTesting(); c.check("break starts itself", t.phase == .rest && t.running && t.remaining == t.breakLength)
        t.finishPhaseForTesting(); c.check("next session waits", t.phase == .work && !t.running && t.session == 2 && t.remaining == t.halfLength)
        t.startTimer(); t.finishPhaseForTesting(); c.check("long break after the last", t.phase == .longRest && t.remaining == 20 * 60)
        t.finishPhaseForTesting(); c.check("round over", t.phase == .idle && !t.running && t.session == 1 && t.remaining == t.halfLength)
        AppSettings.shared.prefs = was
        t.reset()
        t.startTimer(); c.check("plain timer has no phase", (t.phase == .idle) == !was.focusMatch); t.reset()
        c.equal("greetings", [4, 5, 12, 18, 23].map { Greeter.part(hour: $0).name }, ["Good night", "Good morning", "Good afternoon", "Good evening", "Good night"])
        var m = BoroMessage(); m.text = String(repeating: "x", count: 200)
        MessageStore.shared.message = m
        c.equal("message length limited", MessageStore.shared.message.text.count, BoroMessage.maxLength)
        MessageStore.shared.message = BoroMessage()
    }

    private static func phone(_ c: inout Checks) {
        let names: [(String, String)] = [("a.txt", "a.txt"), ("../../etc/passwd", "passwd"), ("..\\..\\win.ini", "win.ini"), (".ssh", "ssh"), ("...", "File"), ("", "File"), ("/", "File"),
                                         ("a:b\u{0}c.txt", "abc.txt"), ("photo\u{202E}gnp.exe", "photognp.exe"), ("Résumé 1.pdf", "Résumé 1.pdf")]
        for (raw, want) in names { c.equal("name \(raw.debugDescription)", PhoneSafety.fileName(raw), want) }
        c.check("long name cut, ending kept", PhoneSafety.fileName(String(repeating: "é", count: 400) + ".jpeg").utf8.count <= 201 && PhoneSafety.fileName(String(repeating: "é", count: 400) + ".jpeg").hasSuffix(".jpeg"))
        let local = ["192.168.1.4": true, "10.0.0.9": true, "172.16.0.1": true, "172.32.0.1": false, "8.8.8.8": false, "100.64.0.1": true, "100.128.0.1": false, "169.254.3.3": true, "127.0.0.1": true,
                     "fe80::1%en0": true, "fd00::1": true, "::1": true, "::ffff:192.168.1.4": true, "::ffff:8.8.8.8": false, "2001:4860:4860::8888": false, "example.com": false]
        c.equal("local addresses", local.filter { PhoneSafety.isLocal($0.key) != $0.value }.map(\.key), [])
        c.check("compare", PhoneSafety.same("abc", "abc") && !PhoneSafety.same("abc", "abd") && !PhoneSafety.same("abc", "abcd") && !PhoneSafety.same("", "a"))
        c.equal("random link", PhoneSafety.random().count, 32)
        func r(_ h: String?, _ s: Int64 = 100) -> Range<Int64>? { HTTPRequest.range(h, size: s) }
        c.equal("ranges", [r("bytes=0-9"), r("bytes=90-"), r("bytes=-10"), r("bytes=0-999"), r("bytes=100-"), r("bytes=5-2"), r("items=1-2"), r("bytes=0-1,4-5"), r(nil)], [0..<10, 90..<100, 90..<100, 0..<100, 0..<0, 0..<0, nil, nil, nil])
        func head(_ s: String) -> HTTPRequest? { HTTPRequest.parse(Data(s.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }
        c.equal("request read", head("GET /k/get/a%20b?x=1 HTTP/1.1\nHost: h")?.segments, ["k", "get", "a b"])
        c.check("two lengths refused", head("POST / HTTP/1.1\nContent-Length: 1\nContent-Length: 2") == nil)
        c.check("odd requests refused", head("TRACE / HTTP/1.1") == nil && head("GET http://evil/ HTTP/1.1") == nil && head("GET / HTTP/1.1\n folded: x") == nil && head("GET /") == nil)
    }
}
