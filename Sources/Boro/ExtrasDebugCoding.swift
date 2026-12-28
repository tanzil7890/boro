import Foundation

// MARK: feat/extras - checks for the Activity tab, on made-up logs.

extension ExtrasDebug {
    static func codingChecks() {
        var c = Checks()
        let fm = FileManager.default
        let root = Env.supportDir.appendingPathComponent("coding-\(UUID().uuidString.prefix(6))", isDirectory: true)
        let claude = root.appendingPathComponent("claude"), codex = root.appendingPathComponent("codex")
        let project = claude.appendingPathComponent("-tmp-app"), day = codex.appendingPathComponent("2026/06/10")
        for d in [project, day] { try? fm.createDirectory(at: d, withIntermediateDirectories: true) }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/London")!
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-06-10T15:00:00Z")!
        func ago(_ days: Double, _ hours: Double = 0) -> String { iso.string(from: now.addingTimeInterval(-days * 86_400 - hours * 3600)) }

        func call(_ id: String, _ at: String, _ model: String, _ i: Int, _ o: Int) -> String {
            #"{"type":"assistant","timestamp":"\#(at)","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"\#(model)","usage":{"input_tokens":\#(i),"output_tokens":\#(o),"cache_read_input_tokens":1000}}}"#
        }
        let a = project.appendingPathComponent("a.jsonl"), b = project.appendingPathComponent("b.jsonl")
        let one = call("1", ago(0, 1), "claude-opus-5-5", 100, 50)
        try? ([#"{"type":"user","timestamp":"\#(ago(0, 1))","uuid":"u1","message":{"content":"hello"}}"#, one, call("2", ago(1), "claude-opus-5-5", 10, 5), call("3", ago(3), "claude-haiku-5-5", 7, 3), call("4", ago(200), "claude-opus-5-5", 9_999, 9_999)]
            .joined(separator: "\n") + "\n").write(to: a, atomically: true, encoding: .utf8)
        try? (one + "\n").write(to: b, atomically: true, encoding: .utf8)     // a resumed session repeats old lines

        func tokens(_ at: String, total: Int, input: Int, cached: Int, output: Int) -> String {
            #"{"ordinal":3,"timestamp":"\#(at)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"cached_input_tokens":0,"output_tokens":\#(output),"total_tokens":\#(total + output)},"last_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"output_tokens":\#(output),"total_tokens":\#(input + output)}}}}"#
        }
        let first = tokens(ago(0, 2), total: 5_000, input: 5_000, cached: 4_000, output: 200)
        let x = day.appendingPathComponent("rollout-x.jsonl"), y = day.appendingPathComponent("rollout-y.jsonl")
        let head = [#"{"timestamp":"\#(ago(0, 2))","type":"turn_context","payload":{"model":"gpt-5.5"}}"#, #"{"timestamp":"\#(ago(0, 2))","type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}"#, first, first,
                    #"{"timestamp":"\#(ago(0, 2))","type":"event_msg","payload":{"type":"token_count","info":null}}"#, #"{"timestamp":"\#(ago(0, 2))","type":"response_item","payload":{"text":"token_count is only mentioned here"}}"#]
        try? (head.joined(separator: "\n") + "\n").write(to: x, atomically: true, encoding: .utf8)
        try? ([first, tokens(ago(2), total: 900, input: 900, cached: 0, output: 100)].joined(separator: "\n") + "\n").write(to: y, atomically: true, encoding: .utf8)   // a copied session, model not named

        var log = CodingScanner.scan(CodingLog(), claude: claude, codex: codex, now: now, cal)
        var s = CodingSummary.make(log, only: nil, now: now, cal)
        c.equal("Claude: a repeated call counts once", CodingSummary.make(log, only: .claude, now: now, cal).month, 150 + 15 + 10)
        c.equal("Codex: cached input is left out, copies count once", CodingSummary.make(log, only: .codex, now: now, cal).month, 1_200 + 1_000)
        c.equal("today", s.today, 150 + 1_200)
        c.equal("streak over both tools", [s.streak, s.best, s.activeDays], [4, 4, 4])
        c.equal("streak of one tool", CodingSummary.make(log, only: .claude, now: now, cal).streak, 2)
        c.equal("prompts", [s.prompts, s.calls], [2, 5])
        c.equal("hours, local time", [s.byHour[15], s.byHour[14], s.byHour[13]], [1, 1, 0].map { $0 })
        c.equal("model names", Set(s.models.map(\.name)), ["claude-opus-5-5", "claude-haiku-5-5", "gpt-5.5", "unknown"])
        let gpt = s.models.first { $0.name == "gpt-5.5" }
        c.check("gpt-5.5 cost", gpt?.cost.map { abs($0 - (1_000 * 5 + 200 * 30 + 4_000 * 0.5) / 1_000_000) < 1e-9 } == true)
        c.check("no price is made up", s.models.first { $0.name == "unknown" }?.cost == nil && s.unpriced && CodexPrice.rate("gpt-6-astra") == nil && CodexPrice.rate("gpt-5.5-turbo") == nil && CodexPrice.rate("gpt-5.5-2026-05-01") != nil)
        c.check("nothing older than 90 days", log.days.keys.min().map { $0 > "2026-03-01" } == true)

        // Only what is new is read, and a half-written line waits.
        let before = log.codexFiles[y.path]?.offset
        c.check("nothing new changes nothing", CodingScanner.scan(log, claude: claude, codex: codex, now: now, cal).days == log.days)
        let next = tokens(ago(0), total: 9_000, input: 4_000, cached: 0, output: 300)
        if let h = try? FileHandle(forWritingTo: x) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(next.prefix(60).utf8)); try? h.close() }
        log = CodingScanner.scan(log, claude: claude, codex: codex, now: now, cal)
        c.equal("half a line is not counted", CodingSummary.make(log, only: .codex, now: now, cal).month, 2_200)
        if let h = try? FileHandle(forWritingTo: x) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data((next.dropFirst(60) + "\n").utf8)); try? h.close() }
        log = CodingScanner.scan(log, claude: claude, codex: codex, now: now, cal)
        s = CodingSummary.make(log, only: .codex, now: now, cal)
        c.equal("the whole line is", s.month, 2_200 + 4_300)
        c.equal("model remembered between reads", s.models.first { $0.name == "gpt-5.5" }?.tokens.calls, 2)
        c.equal("other file not read again", log.codexFiles[y.path]?.offset, before)
        let packed = (try? PropertyListEncoder().encode(log)).flatMap { try? PropertyListDecoder().decode(CodingLog.self, from: $0) }
        c.check("saved and loaded", packed?.days == log.days && packed?.seen == log.seen)
        // A streak that has not started today yet is still alive; one with a missing yesterday is not.
        var g = CodingLog()
        for d in [1, 2, 3, 6] { g.add(.codex, now.timeIntervalSince1970 - Double(d) * 86_400, model: nil, TokenSum(), hash: Int64(d), cal) }
        c.equal("streak before today's first use", CodingSummary.make(g, only: nil, now: now, cal).streak, 3)
        c.equal("streak ends after a missed day", CodingSummary.make(g, only: nil, now: now.addingTimeInterval(86_400), cal).streak, 0)
        c.report("extras-coding")
    }

    /// Reads the logs once and writes numbers only.
    static func codingTime() {
        let r = CodingActivity.roots()
        DispatchQueue.global(qos: .utility).async {
            let t = Date()
            let log = CodingScanner.scan(CodingLog(), claude: r.claude, codex: r.codex)
            let t1 = Date().timeIntervalSince(t)
            let again = Date()
            _ = CodingScanner.scan(log, claude: r.claude, codex: r.codex)
            let t2 = Date().timeIntervalSince(again)
            let size = (try? PropertyListEncoder().encode(log).count) ?? 0
            let s = CodingSummary.make(log, only: nil)
            let line = String(format: "first %.2f s, again %.2f s, files %d + %d, days %d, active %d, cache %d KB, models %d\n", t1, t2, log.claudeFiles.count, log.codexFiles.count, log.days.count, s.activeDays, size / 1000, s.models.count)
            DispatchQueue.main.async { MainActor.assumeIsolated { ToolsDebug.report("coding-time", line) } }
        }
    }
}
