// boro-hook --task <id>: the gate of a hand-off task.
//
// Boro runs a task's engine (Claude Code, headless) with a PreToolUse hook that points here, in
// the settings of that one run. Each tool call is sent to Boro over its user-only Unix socket,
// and this helper waits for Boro's answer:
//   allow   the call runs
//   deny    the call is refused, and the engine is told why
//   none    no decision from Boro: Claude Code's own sandbox rule decides (commands)
//
// Safety rules:
//  * It fails closed. Boro not running, a bad socket, a malformed reply or no answer in time
//    all refuse the call. Nothing is ever allowed by default.
//  * It never changes the call: there is no updatedInput.
//  * Long texts in the tool input are cut before they are sent, for the card only.

import Foundation
import Darwin

enum TaskGateHook {
    /// The hook's own timeout in the task's settings is 1800 s; this gives up a little earlier.
    static let deadline: Double = 1740

    static func run(task: String, input: Data) -> Never {
        guard let obj = try? JSONSerialization.jsonObject(with: input) as? [String: Any] else {
            deny("Boro could not read this step, so it was not allowed.")
        }
        guard obj["hook_event_name"] as? String == "PreToolUse" else { exit(0) }

        var msg: [String: Any] = ["boro_task": task, "hook_event_name": "PreToolUse"]
        for k in ["tool_name", "tool_use_id", "session_id", "cwd", "agent_id", "agent_type"] { if let v = obj[k] { msg[k] = v } }
        if var ti = obj["tool_input"] as? [String: Any] {
            for (k, v) in ti {
                if let s = v as? String, s.count > 6000 { ti[k] = String(s.prefix(6000)) + "\n… (cut here: \(s.count) characters in all)" }
            }
            msg["tool_input"] = ti
        }
        guard var line = try? JSONSerialization.data(withJSONObject: msg) else { deny("Boro could not read this step, so it was not allowed.") }
        line.append(0x0A)

        let socketPath = ProcessInfo.processInfo.environment["BORO_SOCKET_PATH"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (NSHomeDirectory() + "/Library/Application Support/Boro/boro.sock")
        // The socket must be a real socket owned by us (not a link planted by someone else).
        var st = stat()
        guard lstat(socketPath, &st) == 0, (st.st_mode & S_IFMT) == S_IFSOCK, st.st_uid == getuid() else { deny("Boro is not running, so this step was not allowed.") }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { deny("Boro could not be reached, so this step was not allowed.") }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var sendTimeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &sendTimeout, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); deny("Boro could not be reached, so this step was not allowed.") }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: pathBytes)
            buf[pathBytes.count] = 0
        }
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { close(fd); deny("Boro is not running, so this step was not allowed.") }

        let sent: Bool = line.withUnsafeBytes { raw in
            var off = 0
            while off < raw.count {
                let w = write(fd, raw.baseAddress! + off, raw.count - off)
                if w <= 0 { return false }
                off += w
            }
            return true
        }
        guard sent else { close(fd); deny("Boro could not be reached, so this step was not allowed.") }

        // One reply line, with an overall deadline.
        let start = Date()
        var reply = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while !reply.contains(0x0A) {
            let remaining = deadline - Date().timeIntervalSince(start)
            if remaining <= 0 { close(fd); deny("Nobody answered in Boro in time, so this step was not allowed.") }
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let r = poll(&pfd, 1, Int32(min(remaining, 3600) * 1000))
            if r < 0 && errno == EINTR { continue }
            if r <= 0 { close(fd); deny("Nobody answered in Boro in time, so this step was not allowed.") }
            let n = read(fd, &buf, buf.count)
            if n <= 0 { close(fd); deny("Boro closed the request without an answer, so this step was not allowed.") }
            reply.append(contentsOf: buf[0..<n])
            if reply.count > 65536 { close(fd); deny("Boro's answer could not be read, so this step was not allowed.") }
        }
        close(fd)

        let replyLine = reply.prefix(while: { $0 != 0x0A })
        guard let answer = try? JSONSerialization.jsonObject(with: replyLine) as? [String: Any], let decision = answer["decision"] as? String else {
            deny("Boro's answer could not be read, so this step was not allowed.")
        }
        switch decision {
        case "allow": print(["permissionDecision": "allow", "permissionDecisionReason": "Allowed in Boro."])
        case "none": exit(0)
        default: deny(answer["reason"] as? String ?? "The person said no to this step in Boro.")
        }
    }

    private static func deny(_ why: String) -> Never {
        print(["permissionDecision": "deny", "permissionDecisionReason": why])
    }

    private static func print(_ decision: [String: Any]) -> Never {
        var out = decision
        out["hookEventName"] = "PreToolUse"
        if let data = try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": out]) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        exit(0)
    }
}
