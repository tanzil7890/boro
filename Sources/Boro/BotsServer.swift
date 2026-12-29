// MARK: feat/bots
// Where Boro's bots live: a Boro server (the bots themselves, their memory and their screens),
// on this Mac or on a machine of yours. This file knows its address, whether it answers, and how
// to start the copy on this Mac while that copy is still run from its source folder.

import AppKit
import Observation
import Darwin

enum BotsConfig {
    static let addressKey = "bots.server"
    static let folderKey = "bots.serverFolder"
    /// Off when you chose that the server on this Mac waits for the Bots window.
    static let waitForWindowKey = "bots.serverWaits"
    /// A server on this Mac, where one started from its source folder listens.
    static let fallback = "http://127.0.0.1:5173"

    /// The server's address: BORO_BOTS_URL (test launches), the one saved in Settings, or this Mac.
    static var base: URL {
        if let e = ProcessInfo.processInfo.environment["BORO_BOTS_URL"], let u = clean(e) { return u }
        if let s = Env.defaults.string(forKey: addressKey), let u = clean(s) { return u }
        return URL(string: fallback)!
    }

    /// An address Boro will talk to, or nil. https anywhere; plain http only for this Mac itself,
    /// so a password or a key never crosses a network unencrypted.
    static func clean(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        guard let c = URLComponents(string: t), let scheme = c.scheme?.lowercased(), let host = c.host?.lowercased(), !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil, c.path.isEmpty else { return nil }
        guard scheme == "https" || (scheme == "http" && isThisMac(host)) else { return nil }
        return c.url
    }

    static func isThisMac(_ host: String) -> Bool { ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host.lowercased()) }
    static var isLocal: Bool { isThisMac(base.host ?? "") }

    /// "http://127.0.0.1:5173": what a key or a page is tied to.
    static var origin: String { origin(of: base) }

    static func origin(of u: URL) -> String {
        let scheme = (u.scheme ?? "").lowercased()
        var s = scheme + "://" + (u.host ?? "").lowercased()
        if let p = u.port, !((scheme == "https" && p == 443) || (scheme == "http" && p == 80)) { s += ":\(p)" }
        return s
    }

    /// A page or an endpoint on the server. `path` starts with a slash.
    static func url(_ path: String) -> URL { URL(string: origin + path) ?? base }

    static func setAddress(_ u: URL?) {
        if let u { Env.defaults.set(origin(of: u), forKey: addressKey) } else { Env.defaults.removeObject(forKey: addressKey) }
    }
}

@Observable @MainActor
final class BotsServer {
    static let shared = BotsServer()

    enum State: Equatable { case unknown, up, down, starting }
    private(set) var state: State = .unknown
    /// Why the copy on this Mac did not come up, in plain words.
    private(set) var startProblem: String?

    @ObservationIgnored private var child: pid_t = 0
    /// Boro started the server at some point in this run, so what the bots left running is Boro's to stop.
    @ObservationIgnored private var servedHere = false
    @ObservationIgnored private var exitSource: DispatchSourceProcess?
    @ObservationIgnored private var waiters: [CheckedContinuation<Bool, Never>] = []

    nonisolated static var logURL: URL { Env.cachesBase.appendingPathComponent("Boro/server.log") }
    /// The process id of the server Boro started, so a Boro that crashed can find its server again.
    nonisolated static var pidURL: URL { Env.cachesBase.appendingPathComponent("Boro/server.pid") }

    /// After a start of Boro: a server an earlier Boro started, and left running because that Boro
    /// crashed, is Boro's again. It keeps serving, and stops with Boro like any other.
    func adoptLeftOver() {
        guard !Env.isolated, child == 0, let text = try? String(contentsOf: Self.pidURL, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1 else { return }
        // Still alive, still the leader of its own group, and still Node: a number reused by another program is not it.
        var path = [CChar](repeating: 0, count: 4096)
        guard kill(pid, 0) == 0, getpgid(pid) == pid, proc_pidpath(pid, &path, UInt32(path.count)) > 0,
              (String(cString: path) as NSString).lastPathComponent == "node" else {
            try? FileManager.default.removeItem(at: Self.pidURL)
            return
        }
        child = pid
        servedHere = true
        watch(pid)
        Task { await check() }
    }

    private func watch(_ pid: pid_t) {
        let src = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.exited(pid) } }
        exitSource = src
        src.resume()
    }

    private static let probe: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 3
        c.timeoutIntervalForResource = 4
        c.httpCookieStorage = nil
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    /// Whether a Boro server answers at the address. One short request for a page every one of them has.
    nonisolated static func answers(_ base: URL) async -> Bool {
        var r = URLRequest(url: URL(string: BotsConfig.origin(of: base) + "/api/v1/openapi.json") ?? base)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await probe.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return false }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["openapi"] != nil
    }

    @discardableResult
    func check() async -> Bool {
        let up = await Self.answers(BotsConfig.base)
        if state != .starting { state = up ? .up : .down }
        return up
    }

    // MARK: The copy on this Mac

    /// A folder that holds Boro's server as source: the one chosen in Settings, or `Server` inside
    /// the folder a development copy of Boro runs from.
    var folder: URL? {
        if let e = ProcessInfo.processInfo.environment["BORO_SERVER_DIR"], Self.holdsServer(URL(fileURLWithPath: e)) { return URL(fileURLWithPath: e) }
        if let s = Env.defaults.string(forKey: BotsConfig.folderKey), Self.holdsServer(URL(fileURLWithPath: s)) { return URL(fileURLWithPath: s) }
        guard AppIdentity.isTestBuild else { return nil }
        // <source>/build/dev/Boro.app
        let source = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let inside = source.appendingPathComponent("Server")
        return Self.holdsServer(inside) ? inside : nil
    }

    nonisolated static func holdsServer(_ dir: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: dir.appendingPathComponent("package.json").path) && fm.fileExists(atPath: dir.appendingPathComponent("scripts/dev.mjs").path)
    }

    /// Boro can start the server itself: it is meant to run on this Mac and its folder is known.
    var canStartHere: Bool { BotsConfig.isLocal && folder != nil && !Env.isolated }

    /// With your bots connected, their server comes up with Boro, so routines run on time and the
    /// notch hears from the bots without the Bots window having been opened first.
    func startWithBoro() {
        guard BotsLink.shared.linked, canStartHere, !Env.defaults.bool(forKey: BotsConfig.waitForWindowKey) else { return }
        // At once: the server needs a few seconds of its own, and the Bots window should not have to wait for them.
        Task { @MainActor in
            guard self.state != .starting else { return }
            _ = await self.start()
        }
    }
    var startedHere: Bool { child > 0 }

    /// Starts the copy on this Mac and waits until it answers. True when it does.
    func start() async -> Bool {
        // The bots' computers run on Apple's container runtime, when Boro has a copy: it comes up first,
        // also for a server that is already running.
        _ = await BotsRuntime.ensureRunning()
        if await check() { return true }
        if state == .starting { return await withCheckedContinuation { waiters.append($0) } }
        guard canStartHere, let folder else { return false }
        state = .starting
        startProblem = nil
        let tools = await Task.detached(priority: .userInitiated) { Self.findNode() }.value
        guard let tools else {
            return settle(false, "Node.js 24.24 or newer with pnpm was not found on this Mac. The server needs both.")
        }
        guard spawn(nodeBin: tools.bin, pnpmBin: (tools.pnpm as NSString).deletingLastPathComponent, in: folder) else {
            return settle(false, "The server could not be started from \(folder.path).")
        }
        // The first start builds a few things: give it a while, and stop waiting if it gives up itself.
        // Asked often at first, so the window opens the moment the server answers.
        let began = Date()
        while Date().timeIntervalSince(began) < 240 {
            try? await Task.sleep(for: .milliseconds(Date().timeIntervalSince(began) < 45 ? 250 : 1500))
            if await Self.answers(BotsConfig.base) { return settle(true, nil) }
            if child == 0 { return settle(false, startProblem ?? "The server stopped while starting. Its log says why.") }
        }
        stop()
        return settle(false, "The server did not answer after four minutes. Its log says why.")
    }

    private func settle(_ up: Bool, _ problem: String?) -> Bool {
        state = up ? .up : .down
        startProblem = problem
        let w = waiters
        waiters = []
        w.forEach { $0.resume(returning: up) }
        return up
    }

    /// Node.js new enough for the server, with pnpm beside it. Looks where version managers keep it.
    private nonisolated static func findNode() -> (bin: String, pnpm: String)? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var bins: [String] = []
        let nvm = "\(home)/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvm) {
            bins += versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(nvm)/\($0)/bin" }
        }
        bins += ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.volta/bin", "\(home)/.local/bin"]
        for bin in bins {
            let node = bin + "/node"
            guard fm.isExecutableFile(atPath: node), let v = version(of: node), newEnough(v) else { continue }
            let pnpm = [bin + "/pnpm", "\(home)/Library/pnpm/pnpm", "/opt/homebrew/bin/pnpm", "/usr/local/bin/pnpm"].first { fm.isExecutableFile(atPath: $0) }
            if let pnpm { return (bin, pnpm) }
        }
        return nil
    }

    /// What the server's package.json asks for: 24.24 or later in the 24 line, or 26.15.1 and later.
    nonisolated static func newEnough(_ v: [Int]) -> Bool {
        guard v.count == 3 else { return false }
        if v[0] == 24 { return v[1] >= 24 }
        if v[0] == 26 { return v[1] > 15 || (v[1] == 15 && v[2] >= 1) }
        return v[0] > 26
    }

    private nonisolated static func version(of node: String) -> [Int]? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: node)
        p.arguments = ["--version"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.dropFirst(text.hasPrefix("v") ? 1 : 0).split(separator: ".").prefix(3).compactMap { Int($0.prefix(while: \.isNumber)) }
        return parts.count == 3 ? Array(parts) : nil
    }

    /// The server's own start script, in its folder, in a process group of its own, writing to the log.
    /// Node runs the script itself (what `pnpm dev` does), so everything it starts stays in that
    /// group and stopping reaches all of it; pnpm would put the script in a group of its own.
    private func spawn(nodeBin: String, pnpmBin: String, in folder: URL) -> Bool {
        let log = Self.logURL
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        // A fresh log for each start: it only ever explains the latest one.
        guard FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return false }

        var fa: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fa)
        posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&fa, 1, log.path, O_WRONLY | O_APPEND, 0o600)
        posix_spawn_file_actions_adddup2(&fa, 1, 2)
        posix_spawn_file_actions_addchdir_np(&fa, folder.path)
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        // Its own group, so stopping reaches everything the server started.
        posix_spawnattr_setpgroup(&attr, 0)
        var defaults = sigset_t(); sigfillset(&defaults)
        posix_spawnattr_setsigdefault(&attr, &defaults)
        var none = sigset_t(); sigemptyset(&none)
        posix_spawnattr_setsigmask(&attr, &none)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))

        // A small, clean environment. The server reads its own settings from the .env in its folder.
        let env = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": "/bin/zsh", "LANG": "en_US.UTF-8",
                   "TMPDIR": NSTemporaryDirectory(), "NO_COLOR": "1", "COREPACK_ENABLE_DOWNLOAD_PROMPT": "0",
                   "PATH": "\(nodeBin):\(pnpmBin):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        let envp = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        let node = nodeBin + "/node"
        let words: [String] = [node, "scripts/dev.mjs"]
        let argv = words.map { strdup($0) } + [nil]
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, node, &fa, &attr, argv, envp)
        argv.forEach { free($0) }
        envp.forEach { free($0) }
        posix_spawn_file_actions_destroy(&fa)
        posix_spawnattr_destroy(&attr)
        guard rc == 0 else { return false }

        child = pid
        servedHere = true
        try? "\(pid)".write(to: Self.pidURL, atomically: true, encoding: .utf8)
        watch(pid)
        return true
    }

    private func exited(_ pid: pid_t) {
        var status: Int32 = 0
        waitpid(pid, &status, WNOHANG)
        guard child == pid else { return }
        child = 0
        exitSource?.cancel()
        exitSource = nil
        try? FileManager.default.removeItem(at: Self.pidURL)
        if state == .starting {
            startProblem = Self.lastLogLine().map { "The server stopped while starting: \($0)" }
        } else {
            state = .down
        }
    }

    /// The last thing the server wrote, which usually says why it stopped.
    nonisolated static func lastLogLine() -> String? {
        guard let h = try? FileHandle(forReadingFrom: logURL) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 4096 ? size - 4096 : 0)
        let text = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        let line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
        return line.map { String($0.prefix(240)) }
    }

    /// Stops the copy Boro started. A server somebody else started is never touched.
    func stop() {
        guard child > 0 else { return }
        let pid = child
        killpg(pid, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            MainActor.assumeIsolated { if self?.child == pid { killpg(pid, SIGKILL) } }
        }
    }

    /// `./dev.sh` writes this just before it replaces the running development copy with a new build.
    nonisolated static var keepURL: URL { Env.cachesBase.appendingPathComponent("Boro/server.keep") }

    /// A development copy that is being replaced by a new build leaves its server and the bots'
    /// computers running: the new copy takes them over (`adoptLeftOver`), so a rebuild of Boro
    /// does not cost a restart of the server. Only a test build, and only for a mark made just now.
    private func handsOver() -> Bool {
        guard AppIdentity.isTestBuild, !Env.isolated, child > 0 else { return false }
        let fm = FileManager.default
        guard let made = (try? fm.attributesOfItem(atPath: Self.keepURL.path))?[.modificationDate] as? Date else { return false }
        try? fm.removeItem(at: Self.keepURL)
        return abs(made.timeIntervalSinceNow) < 60
    }

    /// Boro is quitting: what it started stops with it, the bots' computers included.
    func terminate() {
        if handsOver() { return }
        if child > 0 {
            killpg(child, SIGTERM)
            try? FileManager.default.removeItem(at: Self.pidURL)
        }
        if servedHere { BotsRuntime.stopIfOurs() }
    }
}
