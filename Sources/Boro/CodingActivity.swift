import SwiftUI
import Observation

// MARK: feat/extras - how you code with AI over the last 90 days: streak, active hours, tokens per day and model,
// for Claude Code and Codex. Read from the logs both tools already keep on this Mac; nothing is sent anywhere.
//
// Same privacy rules as ClaudeUsageCore.swift: only session logs are opened (~/.claude/projects, ~/.codex/sessions),
// and only numbers, dates and model names are kept. The files are read when this tab is opened, only what is new.

struct TokenSum: Codable, Equatable, Sendable {
    var input = 0, output = 0, cacheWrite5 = 0, cacheWrite60 = 0, cacheRead = 0, calls = 0
    /// Cache reads are left out, the same way the Claude tab counts.
    var counted: Int { input + output + cacheWrite5 + cacheWrite60 }
    static func += (a: inout TokenSum, b: TokenSum) {
        a.input += b.input; a.output += b.output; a.cacheWrite5 += b.cacheWrite5; a.cacheWrite60 += b.cacheWrite60; a.cacheRead += b.cacheRead; a.calls += b.calls
    }
}

enum CodingSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case claude, codex
    var id: String { rawValue }
    var title: String { self == .claude ? "Claude Code" : "Codex" }
}

struct CodingDay: Codable, Equatable, Sendable {
    var models: [String: TokenSum] = [:]      // "claude|model" or "codex|model"; "#fast" at the end for fast mode
    var hours: [String: UInt32] = [:]         // source -> one bit per hour of the day with something in it
    var prompts: [String: Int] = [:]          // source -> prompts typed
}

struct CodingLog: Codable, Sendable {
    static let keepDays = 90
    var version = 1
    var days: [String: CodingDay] = [:]
    var claudeFiles: [String: FileCursor] = [:]
    var codexFiles: [String: FileCursor] = [:]
    var codexModels: [String: String] = [:]   // file -> the model it was using where reading stopped
    var seen: [String: [Int64]] = [:]         // day -> hashes, so a copied or resumed session is not counted twice

    mutating func add(_ source: CodingSource, _ t: Double, model: String?, _ sum: TokenSum, hash: Int64, _ cal: Calendar) {
        let date = Date(timeIntervalSince1970: t), k = ScreenLog.key(date, cal)
        var d = days[k] ?? CodingDay()
        if let model { d.models["\(source.rawValue)|\(model)", default: TokenSum()] += sum } else { d.prompts[source.rawValue, default: 0] += 1 }
        d.hours[source.rawValue, default: 0] |= 1 << UInt32(cal.component(.hour, from: date))
        days[k] = d
        seen[k, default: []].append(hash)
    }

    mutating func prune(now: Date, _ cal: Calendar) {
        let first = ScreenLog.key(cal.date(byAdding: .day, value: -(Self.keepDays - 1), to: now) ?? now, cal)
        days = days.filter { $0.key >= first }
        seen = seen.filter { $0.key >= first }
    }
}

/// OpenAI list prices in USD per million tokens. A model that is not listed has no price here, and none is made up.
enum CodexPrice {
    static func rate(_ model: String) -> (input: Double, output: Double, cached: Double)? {
        let m = model.lowercased()
        let table: [(String, Double, Double, Double)] = [
            ("gpt-5.6-luna", 0.2, 1.2, 0.02), ("gpt-5.6-terra", 2, 12, 0.2), ("gpt-5.6-sol", 5, 30, 0.5), ("gpt-5.5", 5, 30, 0.5),
            ("gpt-5.4-mini", 0.75, 4.5, 0.075), ("gpt-5.4", 2.5, 15, 0.25), ("gpt-5.3-codex", 1.75, 14, 0.175), ("gpt-5.2", 1.75, 14, 0.175), ("gpt-5.1", 1.25, 10, 0.125)]
        // The name itself, or the name with a date; "gpt-5.5-something-new" may cost something else.
        guard let r = table.first(where: { m == $0.0 || (m.hasPrefix($0.0 + "-20")) }) else { return nil }
        return (r.1, r.2, r.3)
    }
}

/// What the tab shows. Worked out from the log, without reading files.
struct CodingSummary: Equatable, Sendable {
    struct Model: Equatable, Identifiable, Sendable { var id: String; var name: String; var source: CodingSource; var tokens: TokenSum; var cost: Double? }
    var streak = 0, best = 0, activeDays = 0
    var today = 0, week = 0, month = 0           // counted tokens
    var prompts = 0, calls = 0                   // last 30 days
    var activeHours = 0                          // hours with something in them, last 7 days
    var byDay: [(key: String, tokens: Int)] = [] // last 30 days, oldest first
    var byHour = Array(repeating: 0, count: 24)  // on how many of the last 30 days each hour was active
    var models: [Model] = []                     // last 30 days
    var cost = 0.0
    var unpriced = false

    static func == (a: Self, b: Self) -> Bool { a.streak == b.streak && a.best == b.best && a.month == b.month && a.today == b.today && a.models == b.models && a.byHour == b.byHour && a.byDay.map(\.tokens) == b.byDay.map(\.tokens) }

    static func cost(_ source: CodingSource, _ model: String, _ t: TokenSum) -> Double? {
        let fast = model.hasSuffix("#fast"), name = fast ? String(model.dropLast(5)) : model
        if source == .claude {
            return ModelPrice.cost(UsageRecord(t: 0, h: 0, m: name, i: t.input, o: t.output, w5: t.cacheWrite5, w1: t.cacheWrite60, r: t.cacheRead, f: fast))
        }
        guard let r = CodexPrice.rate(name) else { return nil }
        return (Double(t.input) * r.input + Double(t.output) * r.output + Double(t.cacheRead) * r.cached) / 1_000_000
    }

    static func make(_ log: CodingLog, only: CodingSource?, now: Date = Date(), _ cal: Calendar = .current) -> CodingSummary {
        var s = CodingSummary()
        func day(_ back: Int) -> String { ScreenLog.key(cal.date(byAdding: .day, value: -back, to: now) ?? now, cal) }
        func hours(_ d: CodingDay?) -> UInt32 { d?.hours.filter { only == nil || $0.key == only?.rawValue }.values.reduce(0, |) ?? 0 }
        func tokens(_ d: CodingDay?) -> Int { d?.models.filter { only == nil || $0.key.hasPrefix(only!.rawValue + "|") }.values.reduce(0) { $0 + $1.counted } ?? 0 }
        var run = 0, sums: [String: TokenSum] = [:]
        for back in (0..<CodingLog.keepDays).reversed() {
            let key = day(back), d = log.days[key], h = hours(d), n = tokens(d)
            if h != 0 { run += 1; s.best = max(s.best, run); s.activeDays += 1 } else if back > 0 { run = 0 }   // today may still come
            if back < 30 {
                s.byDay.append((key, n)); s.month += n
                for i in 0..<24 where h & (1 << UInt32(i)) != 0 { s.byHour[i] += 1 }
                for (k, t) in d?.models ?? [:] where only == nil || k.hasPrefix(only!.rawValue + "|") { sums[k, default: TokenSum()] += t }
                for (k, p) in d?.prompts ?? [:] where only == nil || k == only?.rawValue { s.prompts += p }
            }
            if back < 7 { s.week += n; s.activeHours += h.nonzeroBitCount }
            if back == 0 { s.today = n }
        }
        s.streak = run
        for (k, t) in sums {
            let p = k.split(separator: "|", maxSplits: 1).map(String.init)
            guard p.count == 2, let src = CodingSource(rawValue: p[0]) else { continue }
            let c = cost(src, p[1], t)
            s.calls += t.calls
            s.cost += c ?? 0
            if c == nil { s.unpriced = true }
            s.models.append(Model(id: k, name: p[1].replacingOccurrences(of: "#fast", with: " (fast)"), source: src, tokens: t, cost: c))
        }
        s.models.sort { ($0.tokens.counted, $1.id) > ($1.tokens.counted, $0.id) }
        return s
    }
}

/// Reads what is new in the logs. Not thread-safe: used from one queue.
enum CodingScanner {
    static func scan(_ old: CodingLog, claude: URL, codex: URL, now: Date = Date(), _ cal: Calendar = .current) -> CodingLog {
        var log = old
        log.prune(now: now, cal)
        let keep = Double(CodingLog.keepDays) * 86_400
        // Claude Code: the same reader the Claude tab uses, with a longer memory.
        let known = Set(log.seen.values.joined())
        let s = TranscriptScanner(root: claude, cache: UsageCache(files: log.claudeFiles), keep: keep, seen: known)
        s.scan(now: now.timeIntervalSince1970)
        log.claudeFiles = s.cache.files
        for r in s.cache.records {
            let sum = TokenSum(input: r.i, output: r.o, cacheWrite5: r.w5, cacheWrite60: r.w1, cacheRead: r.r, calls: 1)
            log.add(.claude, r.t, model: r.p ? nil : (r.m.isEmpty ? "unknown" : r.m) + (r.f ? "#fast" : ""), sum, hash: r.h, cal)
        }
        codexLogs(&log, codex, known, now, keep, cal)
        log.prune(now: now, cal)
        return log
    }

    private static func codexLogs(_ log: inout CodingLog, _ root: URL, _ known: Set<Int64>, _ now: Date, _ keep: Double, _ cal: Calendar) {
        guard let all = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
        var seen = known, live: Set<String> = []
        let cutoff = now.timeIntervalSince1970 - keep
        // Oldest first (the names start with the date), so a copied session never counts before its original.
        let files = all.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" && $0.lastPathComponent.hasPrefix("rollout-") }.map(\.path).sorted()
        for path in files {
            var st = stat()
            guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { continue }
            live.insert(path)
            let size = UInt64(st.st_size), inode = UInt64(st.st_ino)
            var cur = log.codexFiles[path] ?? FileCursor(offset: 0, size: 0, inode: inode)
            if cur.inode != inode || size < cur.offset { cur = FileCursor(offset: 0, size: 0, inode: inode); log.codexModels[path] = nil }
            guard size > cur.offset else { log.codexFiles[path] = cur; continue }
            if Double(st.st_mtimespec.tv_sec) < cutoff { cur.offset = size; cur.size = size; log.codexFiles[path] = cur; continue }
            var model = log.codexModels[path] ?? "unknown"
            cur.offset += lines(path, from: cur.offset, to: size) { line in
                switch CodexLine.read(line) {
                case .model(let m)?: model = m
                case .turn(let t, let h)? where t >= cutoff && seen.insert(h).inserted: log.add(.codex, t, model: nil, TokenSum(), hash: h, cal)
                case .tokens(let t, let sum, let h)? where t >= cutoff && seen.insert(h).inserted: log.add(.codex, t, model: model, sum, hash: h, cal)
                default: break
                }
            }
            cur.size = size
            log.codexFiles[path] = cur
            log.codexModels[path] = model
        }
        log.codexFiles = log.codexFiles.filter { live.contains($0.key) }
        log.codexModels = log.codexModels.filter { live.contains($0.key) }
    }

    /// Calls `use` for every whole line and returns the bytes that were whole lines.
    static func lines(_ path: String, from: UInt64, to: UInt64, _ use: (UnsafeRawBufferPointer) -> Void) -> UInt64 {
        guard let fh = FileHandle(forReadingAtPath: path), (try? fh.seek(toOffset: from)) != nil else { return 0 }
        defer { try? fh.close() }
        var carry = Data(), left = to - from, done: UInt64 = 0
        while left > 0 {
            let more: Bool = autoreleasepool {
                guard let chunk = try? fh.read(upToCount: Int(min(left, 4 << 20))), !chunk.isEmpty else { return false }
                left -= UInt64(chunk.count)
                carry.append(chunk)
                var start = 0
                carry.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return }
                    while start < raw.count, let nl = memchr(base + start, 0x0A, raw.count - start) {
                        let end = base.distance(to: UnsafeRawPointer(nl))
                        if end > start { use(UnsafeRawBufferPointer(start: base + start, count: end - start)) }
                        start = end + 1
                    }
                }
                done += UInt64(start)
                carry = start < carry.count ? Data(carry[(carry.startIndex + start)...]) : Data()
                // One absurdly long line: skip it instead of keeping it in memory.
                if carry.count > 256 << 20 { done += UInt64(carry.count); carry = Data() }
                return true
            }
            if !more { break }
        }
        return done
    }
}

/// One line of a Codex session log, when it holds something to count.
enum CodexLine: Equatable {
    case model(String), turn(Double, Int64), tokens(Double, TokenSum, Int64)

    private static let marks = ["\"token_count\"", "\"turn_context\"", "\"task_started\""].map { Array($0.utf8) }

    static func read(_ line: UnsafeRawBufferPointer) -> CodexLine? {
        // The kind of line is at its start, so long message lines are skipped without being read.
        let head = min(line.count, 400)
        guard let base = line.baseAddress, marks.contains(where: { m in m.withUnsafeBytes { memmem(base, head, $0.baseAddress!, $0.count) != nil } }),
              let o = (try? JSONSerialization.jsonObject(with: Data(bytes: base, count: line.count))) as? [String: Any], let p = o["payload"] as? [String: Any] else { return nil }
        if o["type"] as? String == "turn_context" { return (p["model"] as? String).flatMap { $0.isEmpty ? nil : .model(String($0.prefix(60))) } }
        guard o["type"] as? String == "event_msg", let ts = o["timestamp"] as? String, let t = TranscriptScanner.parseTime(ts) else { return nil }
        if p["type"] as? String == "task_started" { return .turn(t, TranscriptScanner.fnv("codex-turn:" + ((p["turn_id"] as? String) ?? ts))) }
        guard p["type"] as? String == "token_count", let info = p["info"] as? [String: Any], let last = info["last_token_usage"] as? [String: Any] else { return nil }
        func n(_ d: [String: Any]?, _ k: String) -> Int { max(0, (d?[k] as? NSNumber)?.intValue ?? 0) }
        let total = info["total_token_usage"] as? [String: Any]
        // "input" includes what came from the cache; output includes the reasoning.
        let cached = min(n(last, "cached_input_tokens"), n(last, "input_tokens"))
        let sum = TokenSum(input: n(last, "input_tokens") - cached, output: n(last, "output_tokens"), cacheRead: cached, calls: 1)
        guard sum.counted + sum.cacheRead > 0 else { return nil }
        // The running totals name a call: the same event written twice, or copied into a continued session, counts once.
        let names = ["input_tokens", "cached_input_tokens", "output_tokens", "reasoning_output_tokens", "total_tokens"]
        let id = "codex:" + names.map { "\(n(total, $0)),\(n(last, $0))" }.joined(separator: ";")
        return .tokens(t, sum, TranscriptScanner.fnv(id))
    }
}

@Observable @MainActor
final class CodingActivity {
    static let shared = CodingActivity()
    private(set) var log: CodingLog?
    private(set) var reading = false
    var only: CodingSource?
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private let queue = DispatchQueue(label: "app.boroformac.coding", qos: .utility)

    private static var cacheURL: URL { ClaudeUsage.cacheDirectory.appendingPathComponent("coding-activity.plist") }

    /// Test instances read made-up logs, never the real ones, unless told where to look.
    static func roots() -> (claude: URL, codex: URL) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if Env.isolated {
            let base = ProcessInfo.processInfo.environment["BORO_TEST_LOGS"].map { URL(fileURLWithPath: $0) } ?? Env.supportDir.appendingPathComponent("no-logs")
            return (base.appendingPathComponent("claude").resolvingSymlinksInPath(), base.appendingPathComponent("codex").resolvingSymlinksInPath())
        }
        let codex = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
        return (ClaudeUsage.transcriptRoot, codex.appendingPathComponent("sessions", isDirectory: true).resolvingSymlinksInPath())
    }

    func refresh(force: Bool = false) {
        guard !reading, force || lastRead.map({ Date().timeIntervalSince($0) > 60 }) ?? true else { return }
        reading = true
        let known = log, file = Self.cacheURL, r = Self.roots()
        queue.async {
            var start = known ?? (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(CodingLog.self, from: $0) } ?? CodingLog()
            if start.version != CodingLog().version { start = CodingLog() }
            let new = CodingScanner.scan(start, claude: r.claude, codex: r.codex)
            let e = PropertyListEncoder(); e.outputFormat = .binary
            if let d = try? e.encode(new) {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try? d.write(to: file, options: .atomic)
                chmod(file.path, 0o600)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let me = CodingActivity.shared
                me.log = new; me.reading = false; me.lastRead = Date()
            } }
        }
    }
}

// MARK: - Tab

struct CodingActivityPane: View {
    let theme: Theme
    @Bindable private var m = CodingActivity.shared

    var body: some View {
        let s = m.log.map { CodingSummary.make($0, only: m.only) }
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ToolPill(theme: theme, title: "All", selected: m.only == nil) { m.only = nil }
                ForEach(CodingSource.allCases) { x in ToolPill(theme: theme, title: x.title, selected: m.only == x) { m.only = x } }
                Spacer()
                if m.reading { ProgressView().controlSize(.mini) }
                ToolPill(theme: theme, title: m.reading ? "Reading…" : "Refresh", symbol: "arrow.clockwise") { m.refresh(force: true) }.disabled(m.reading)
            }
            if let s, s.activeDays > 0 { content(s) } else {
                Text(s == nil ? "Reading the logs of Claude Code and Codex on this Mac. The first time can take a little while." : "Nothing in the last 90 days. Use Claude Code or Codex and it shows up here.")
                    .font(.system(size: 12)).foregroundStyle(theme.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { m.refresh() }
    }

    private func content(_ s: CodingSummary) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                tile("\(s.streak)", s.streak == 1 ? "day streak" : "days streak", "Best \(s.best) in 90 days")
                tile(ClaudeUsage.tokens(s.today), "tokens today", "\(ClaudeUsage.tokens(s.week)) in 7 days")
                tile("\(s.activeHours)", "active hours", "Last 7 days")
                tile(s.cost > 0 || !s.unpriced ? ClaudeUsage.dollars(s.cost) : "–", "API value", s.unpriced ? "30 days, known prices only" : "30 days, at list prices")
            }
            .frame(height: 58)
            HStack(alignment: .top, spacing: 8) {
                VStack(spacing: 8) {
                    chart("Tokens, 30 days", s.byDay.map { Double($0.tokens) }, labels: s.byDay.map { "\($0.key): \(ClaudeUsage.tokens($0.tokens))" }, ends: ("30 days ago", "Today"))
                    chart("Hours of the day", s.byHour.map(Double.init), labels: s.byHour.enumerated().map { "\($0.offset):00, active on \($0.element) of 30 days" }, ends: ("0:00", "23:00"))
                }
                models(s)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func tile(_ big: String, _ name: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(big).font(.system(size: 20, weight: .medium)).monospacedDigit().foregroundStyle(theme.primary)
                Text(L(name)).font(.system(size: 10)).foregroundStyle(theme.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Text(L(note)).font(.system(size: 9.5)).foregroundStyle(theme.secondary).lineLimit(2).minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
    }

    private func chart(_ title: String, _ values: [Double], labels: [String], ends: (String, String)) -> some View {
        let top = max(values.max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text(L(title)).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.secondary)
            GeometryReader { g in
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(v > 0 ? theme.accent : theme.tertiary.opacity(0.4))
                            .frame(height: v > 0 ? max(3, g.size.height * v / top) : 2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .contentShape(Rectangle()).help(labels[i]).accessibilityLabel(labels[i])
                    }
                }
            }
            HStack { Text(ends.0); Spacer(); Text(ends.1) }.font(.system(size: 9)).foregroundStyle(theme.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
    }

    private func models(_ s: CodingSummary) -> some View {
        let most = Double(max(s.models.first?.tokens.counted ?? 1, 1))
        return VStack(alignment: .leading, spacing: 4) {
            Text("By model, 30 days").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.secondary)
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(s.models) { x in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(x.name).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.primary).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(ClaudeUsage.tokens(x.tokens.counted)).monospacedDigit().foregroundStyle(theme.primary)
                                Text(x.cost.map(ClaudeUsage.dollars) ?? "no price").monospacedDigit().foregroundStyle(theme.secondary).frame(width: 56, alignment: .trailing)
                            }
                            .font(.system(size: 11))
                            GeometryReader { g in Capsule().fill(theme.accent.opacity(x.source == .claude ? 0.85 : 0.45)).frame(width: max(3, g.size.width * Double(x.tokens.counted) / most)) }.frame(height: 3)
                        }
                        .help("\(x.source.title): \(ClaudeUsage.tokens(x.tokens.input)) in, \(ClaudeUsage.tokens(x.tokens.output)) out, \(ClaudeUsage.tokens(x.tokens.cacheRead)) from cache, \(x.tokens.calls) calls")
                    }
                }
            }
            Text("\(s.prompts.formatted()) prompts · \(s.calls.formatted()) calls. Cache reads are not in the token counts.").font(.system(size: 9.5)).foregroundStyle(theme.secondary).lineLimit(2)
        }
        .padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
    }
}
