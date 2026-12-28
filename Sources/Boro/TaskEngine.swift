// MARK: feat/tasks
// The engine behind a hand-off task: Claude Code, run headless as a child process, signed in the
// way you already are (Boro has no account and stores no key).
//
//  * One process per task run, in its own process group, with a small, clean environment.
//    Your Claude Code settings, plugins, hooks and connectors are not loaded (--setting-sources ""
//    and --strict-mcp-config), so a task behaves the same on every Mac.
//  * It works in the task's own folder. Commands run in Claude Code's sandbox: they can write
//    only inside that folder and have no network. Every other tool call passes through
//    `boro-hook --task <id>` first (TaskGate.swift decides, and asks you when it has to).
//  * Its progress arrives as JSON lines on stdout; they are parsed here, off the main thread,
//    into the few small events the card needs. Tool output and file contents are not kept.

import Foundation
import Darwin

/// One tool call, reduced to what the card and the receipt show.
struct ToolCall: Sendable {
    struct Todo: Sendable { var text: String; var doing: String; var status: String }
    var id = ""
    var name = ""
    var path: String?
    var command: String?
    var detail: String?
    var query: String?
    var url: String?
    /// Plan tools: a new step's text, its "doing" form, the step it changes and the new status.
    var subject: String?
    var doing: String?
    var stepID: String?
    var status: String?
    var todos: [Todo] = []
    /// Made by a helper agent of the task, not by the task itself.
    var sub = false
}

enum EngineEvent: Sendable {
    case session(sandboxed: Bool)
    case text(String, sub: Bool)
    case tool(ToolCall)
    case toolResult(id: String, text: String)
    case result(ok: Bool, text: String, cost: Double, reason: String)
}

enum EngineParser {
    /// The events in one line of `--output-format stream-json`. Unknown lines give nothing.
    static func events(line: Data) -> [EngineEvent] {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = o["type"] as? String else { return [] }
        let sub = o["parent_tool_use_id"] is String
        switch type {
        case "system":
            guard o["subtype"] as? String == "init" else { return [] }
            return [.session(sandboxed: o["sandbox_enabled"] as? Bool ?? false)]
        case "assistant":
            guard let m = o["message"] as? [String: Any], let content = m["content"] as? [[String: Any]] else { return [] }
            var out: [EngineEvent] = []
            for b in content {
                switch b["type"] as? String {
                case "text":
                    let t = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { out.append(.text(String(t.prefix(4000)), sub: sub)) }
                case "tool_use":
                    out.append(.tool(call(b, sub: sub)))
                default: break
                }
            }
            return out
        case "user":
            guard let m = o["message"] as? [String: Any], let content = m["content"] as? [[String: Any]] else { return [] }
            return content.compactMap { b in
                guard b["type"] as? String == "tool_result", let id = b["tool_use_id"] as? String else { return nil }
                var text = ""
                if let s = b["content"] as? String { text = s }
                else if let parts = b["content"] as? [[String: Any]] { text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n") }
                return .toolResult(id: id, text: String(text.prefix(300)))
            }
        case "result":
            let failed = (o["is_error"] as? Bool ?? false) || (o["subtype"] as? String ?? "success") != "success"
            let reason = (o["terminal_reason"] as? String) ?? (o["subtype"] as? String) ?? ""
            return [.result(ok: !failed, text: (o["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                            cost: o["total_cost_usd"] as? Double ?? 0, reason: reason)]
        default:
            return []
        }
    }

    private static func call(_ b: [String: Any], sub: Bool) -> ToolCall {
        let input = b["input"] as? [String: Any] ?? [:]
        func s(_ k: String) -> String? { (input[k] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(600)) } }
        var c = ToolCall(id: b["id"] as? String ?? "", name: b["name"] as? String ?? "")
        c.sub = sub
        c.path = s("file_path") ?? s("notebook_path") ?? s("path")
        c.command = s("command")
        c.detail = s("description")
        c.query = s("query")
        c.url = s("url")
        c.subject = s("subject")
        c.doing = s("activeForm")
        c.stepID = s("taskId")
        c.status = s("status")
        if let todos = input["todos"] as? [[String: Any]] {
            c.todos = todos.prefix(12).map {
                ToolCall.Todo(text: String(($0["content"] as? String ?? "").prefix(200)), doing: String(($0["activeForm"] as? String ?? "").prefix(200)),
                              status: $0["status"] as? String ?? "pending")
            }
        }
        return c
    }
}

/// One run of the engine: the child process, its output and its end.
final class TaskRun: @unchecked Sendable {
    struct Spec: Sendable {
        var executable: String
        var arguments: [String]
        var environment: [String: String]
        var directory: String
        /// What the engine reads as its prompt (a file, so its length never matters).
        var stdinFile: String
    }

    private let queue = DispatchQueue(label: "boro.task.run")
    private var pid: pid_t = 0
    private var outSource: DispatchSourceRead?
    private var errSource: DispatchSourceRead?
    private var procSource: DispatchSourceProcess?
    private var buffer = Data()
    private var skipping = false
    private var errTail = Data()
    private var outDone = false
    private var exitStatus: Int32?
    private var reported = false
    private let onEvent: @Sendable (EngineEvent) -> Void
    private let onExit: @Sendable (Int32, String) -> Void
    /// A line longer than this (a huge tool result) is skipped, not kept in memory.
    private static let maxLine = 16 * 1024 * 1024

    init(onEvent: @escaping @Sendable (EngineEvent) -> Void, onExit: @escaping @Sendable (Int32, String) -> Void) {
        self.onEvent = onEvent
        self.onExit = onExit
    }

    /// Starts the engine. False when it could not be started (nothing is left running then).
    func start(_ spec: Spec) -> Bool {
        var outFDs: [Int32] = [0, 0], errFDs: [Int32] = [0, 0]
        guard pipe(&outFDs) == 0 else { return false }
        guard pipe(&errFDs) == 0 else { close(outFDs[0]); close(outFDs[1]); return false }

        var fa: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fa)
        posix_spawn_file_actions_addopen(&fa, 0, spec.stdinFile, O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&fa, outFDs[1], 1)
        posix_spawn_file_actions_adddup2(&fa, errFDs[1], 2)
        for fd in outFDs + errFDs { posix_spawn_file_actions_addclose(&fa, fd) }
        posix_spawn_file_actions_addchdir_np(&fa, spec.directory)
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        // Its own process group, so Stop reaches the engine and everything it started.
        posix_spawnattr_setpgroup(&attr, 0)
        var defaults = sigset_t(); sigfillset(&defaults)
        posix_spawnattr_setsigdefault(&attr, &defaults)
        var none = sigset_t(); sigemptyset(&none)
        posix_spawnattr_setsigmask(&attr, &none)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))

        let envp = spec.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        let argv = ([spec.executable] + spec.arguments).map { strdup($0) } + [nil]
        var child: pid_t = 0
        let rc = posix_spawn(&child, spec.executable, &fa, &attr, argv, envp)
        argv.forEach { free($0) }
        envp.forEach { free($0) }
        posix_spawn_file_actions_destroy(&fa)
        posix_spawnattr_destroy(&attr)
        close(outFDs[1]); close(errFDs[1])
        guard rc == 0 else { close(outFDs[0]); close(errFDs[0]); return false }

        let outFD = outFDs[0], errFD = errFDs[0]
        _ = fcntl(outFD, F_SETFL, fcntl(outFD, F_GETFL) | O_NONBLOCK)
        _ = fcntl(errFD, F_SETFL, fcntl(errFD, F_GETFL) | O_NONBLOCK)
        queue.sync {
            pid = child
            let os = DispatchSource.makeReadSource(fileDescriptor: outFD, queue: queue)
            os.setEventHandler { [weak self] in self?.readOut(outFD) }
            os.setCancelHandler { close(outFD) }
            outSource = os
            os.resume()
            let es = DispatchSource.makeReadSource(fileDescriptor: errFD, queue: queue)
            es.setEventHandler { [weak self] in self?.readErr(errFD) }
            es.setCancelHandler { close(errFD) }
            errSource = es
            es.resume()
            let ps = DispatchSource.makeProcessSource(identifier: child, eventMask: .exit, queue: queue)
            ps.setEventHandler { [weak self] in self?.reap() }
            procSource = ps
            ps.resume()
        }
        return true
    }

    private func readOut(_ fd: Int32) {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let n = read(fd, &chunk, chunk.count)
        if n > 0 {
            buffer.append(contentsOf: chunk[0..<n])
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<nl]
                if !skipping, !line.isEmpty { for e in EngineParser.events(line: Data(line)) { onEvent(e) } }
                skipping = false
                buffer.removeSubrange(buffer.startIndex...nl)
            }
            if buffer.count > Self.maxLine { buffer.removeAll(keepingCapacity: false); skipping = true }
        } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
            outDone = true
            outSource?.cancel(); outSource = nil
            report(force: false)
        }
    }

    private func readErr(_ fd: Int32) {
        var chunk = [UInt8](repeating: 0, count: 8192)
        let n = read(fd, &chunk, chunk.count)
        if n > 0 {
            errTail.append(contentsOf: chunk[0..<n])
            if errTail.count > 4096 { errTail.removeFirst(errTail.count - 4096) }
        } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
            errSource?.cancel(); errSource = nil
        }
    }

    private func reap() {
        var status: Int32 = 0
        guard waitpid(pid, &status, WNOHANG) == pid else { return }
        exitStatus = status
        procSource?.cancel(); procSource = nil
        report(force: false)
        // Something the engine started may still hold the pipe open: do not wait for it for ever.
        queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.report(force: true) }
    }

    /// Reports the end once: after the process has gone and its last output has been read.
    private func report(force: Bool) {
        guard !reported, let status = exitStatus, outDone || force else { return }
        reported = true
        outSource?.cancel(); outSource = nil
        errSource?.cancel(); errSource = nil
        let text = String(decoding: errTail, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        onExit(status, text)
    }

    /// Stop: asks the engine to end its turn, then insists.
    func interrupt() {
        queue.async { [self] in
            guard pid > 0, exitStatus == nil else { return }
            killpg(pid, SIGINT)
            queue.asyncAfter(deadline: .now() + 4) { [self] in if exitStatus == nil { killpg(pid, SIGTERM) } }
            queue.asyncAfter(deadline: .now() + 8) { [self] in if exitStatus == nil { killpg(pid, SIGKILL) } }
        }
    }

    /// Boro is quitting: nothing of a task keeps running after it.
    func terminateNow() {
        queue.sync { if pid > 0, exitStatus == nil { killpg(pid, SIGTERM) } }
    }
}

/// Where Claude Code is installed. A Mac app does not get your shell's PATH, so the usual places
/// are tried first and your login shell is asked last.
enum ClaudeLocator {
    @MainActor private static var cached: String?

    @MainActor static func find() async -> String? {
        if let c = cached, FileManager.default.isExecutableFile(atPath: c) { return c }
        let found = await Task.detached(priority: .userInitiated) { search() }.value
        cached = found
        return found
    }

    nonisolated static func search() -> String? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var candidates = ["\(home)/.claude/local/claude", "\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                          "\(home)/.bun/bin/claude", "\(home)/.volta/bin/claude", "\(home)/.npm-global/bin/claude", "\(home)/Library/pnpm/claude"]
        // nvm: the newest Node version that has it.
        let nvm = "\(home)/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvm) {
            let sorted = versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            candidates += sorted.map { "\(nvm)/\($0)/bin/claude" }
        }
        if let hit = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) { return hit }
        return askShell()
    }

    /// `command -v claude` in your login shell (it reads your own PATH set-up). Gives up after 6 s.
    private nonisolated static func askShell() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lic", "command -v claude"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let deadline = DispatchTime.now() + 6
        DispatchQueue.global().asyncAfter(deadline: deadline) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.last { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
    }
}
