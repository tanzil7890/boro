// MARK: feat/bots
// The bots' computers on this Mac. Each bot gets a small Linux machine of its own, run by Apple's
// open-source `container` runtime (Virtualization.framework): no Docker, nothing installed
// system-wide. The runtime lives unpacked in Boro's own data folder
// (~/Library/Application Support/Boro/Runtime/container-<version>), and Boro starts it before the
// bots' server and stops it when Boro quits, so no bot's computer keeps running without Boro.
//
// Only one such runtime can run per login session. One that is already running and is not Boro's
// (your own install) is used as it is and never stopped.

import Foundation

enum BotsRuntime {
    static var root: URL { Env.supportDir.appendingPathComponent("Runtime", isDirectory: true) }

    /// The `container` tool of the newest copy in Boro's folder, or nil when there is none.
    static func cli() -> URL? {
        let fm = FileManager.default
        let copies = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).filter { $0.hasPrefix("container-") }
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return copies.map { root.appendingPathComponent($0).appendingPathComponent("bin/container") }.first { fm.isExecutableFile(atPath: $0.path) }
    }

    /// Runs the tool and gives back its exit code and what it printed. Never on the main thread.
    private static func run(_ tool: URL, _ arguments: [String], seconds: Double) -> (code: Int32, out: String) {
        let p = Process()
        p.executableURL = tool
        p.arguments = arguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return (-1, "") }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { if p.isRunning { p.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// The folder the running runtime was started from, as macOS has it on record. Nil when none runs.
    static func runningFrom() -> String? {
        let r = run(URL(fileURLWithPath: "/bin/launchctl"), ["print", "gui/\(getuid())/com.apple.container.apiserver"], seconds: 5)
        guard r.code == 0 else { return nil }
        for line in r.out.split(whereSeparator: \.isNewline) {
            if let range = line.range(of: "CONTAINER_INSTALL_ROOT => ") { return line[range.upperBound...].trimmingCharacters(in: .whitespaces) }
        }
        return ""   // running, started with its own defaults: somebody's own install
    }

    /// The running runtime is the copy in Boro's folder.
    static func runningIsOurs() -> Bool {
        guard let from = runningFrom(), !from.isEmpty else { return false }
        return URL(fileURLWithPath: from).standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/")
    }

    /// Makes sure a runtime is up before the server needs it. True when one is running afterwards.
    /// Does nothing (and says false) when Boro has no copy and none is running.
    static func ensureRunning() async -> Bool {
        guard !Env.isolated else { return false }
        return await Task.detached(priority: .userInitiated) { () -> Bool in
            pointCurrent()
            if runningFrom() != nil { return true }
            guard let tool = cli() else { return false }
            let install = tool.deletingLastPathComponent().deletingLastPathComponent()
            let started = run(tool, ["system", "start", "--enable-kernel-install", "--timeout", "120", "--install-root", install.path,
                                     "--app-root", root.appendingPathComponent("data").path, "--log-root", root.appendingPathComponent("logs").path], seconds: 240)
            return started.code == 0
        }.value
    }

    /// `Runtime/current` names the newest copy, so the server's setting (LOCAL_VM_CLI) can name one
    /// path that stays right when a newer runtime is unpacked beside the old one.
    private static func pointCurrent() {
        guard let tool = cli() else { return }
        let version = tool.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        let link = root.appendingPathComponent("current").path
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == version { return }
        try? FileManager.default.removeItem(atPath: link)
        try? FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: version)
    }

    /// Boro is quitting: its own runtime stops, and every bot's computer with it. The stop is left to
    /// finish by itself, so quitting does not wait for it.
    static func stopIfOurs() {
        guard !Env.isolated, let tool = cli(), runningIsOurs() else { return }
        let p = Process()
        p.executableURL = tool
        p.arguments = ["system", "stop"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try? p.run()
    }
}
