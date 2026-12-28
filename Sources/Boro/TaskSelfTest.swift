// MARK: feat/tasks
// `Boro --tasks-selftest`: checks the parts of hand-off tasks that keep a task inside its own
// folder and that read the engine's output, without starting an engine. Prints PASS / FAIL lines
// and exits 0 only when everything passed.

import Foundation

enum TaskSelfTest {
    @MainActor static func run() -> Never {
        var lines: [String] = [], failures = 0
        func check(_ name: String, _ ok: Bool) { lines.append((ok ? "PASS " : "FAIL ") + name); if !ok { failures += 1 } }
        let fm = FileManager.default

        // MARK: Paths: what counts as inside a task's folder
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boro-tasks-selftest-\(UUID().uuidString)", isDirectory: true)
        let work = root.appendingPathComponent("task/work", isDirectory: true)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try? fm.createDirectory(at: work.appendingPathComponent("in"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try? "x".write(to: work.appendingPathComponent("in/a.txt"), atomically: true, encoding: .utf8)
        try? "secret".write(to: outside.appendingPathComponent("secret.txt"), atomically: true, encoding: .utf8)
        try? fm.createSymbolicLink(at: work.appendingPathComponent("link-out"), withDestinationURL: outside)
        try? fm.createSymbolicLink(at: work.appendingPathComponent("link-in"), withDestinationURL: work.appendingPathComponent("in"))
        try? fm.createSymbolicLink(atPath: work.appendingPathComponent("dangling").path, withDestinationPath: root.appendingPathComponent("not-there-yet").path)
        func inside(_ p: String) -> Bool { TaskGate.staysInside(p, work: work) }
        check("a file in the folder is inside", inside(work.appendingPathComponent("in/a.txt").path))
        check("a relative path is taken from the folder", inside("in/a.txt"))
        check("a new file in a new subfolder is inside", inside("out/reports/new.txt"))
        check("the folder itself is inside", inside(work.path))
        check("the parent folder is outside", !inside(work.deletingLastPathComponent().path))
        check("../ out of the folder is outside", !inside("../../outside/secret.txt"))
        check("an absolute path elsewhere is outside", !inside(outside.appendingPathComponent("secret.txt").path))
        check("a folder whose name only starts the same is outside", !inside(work.path + "-other/file.txt"))
        check("through a link that leaves the folder is outside", !inside("link-out/secret.txt"))
        check("a new file through a link that leaves the folder is outside", !inside("link-out/new.txt"))
        check("through a link that stays in the folder is inside", inside("link-in/a.txt"))
        check("a link to something missing is outside", !inside("dangling"))
        check("a file under a link to something missing is outside", !inside("dangling/new.txt"))
        check("~ is the home folder, so outside", !inside("~/Documents/x.txt"))
        try? fm.removeItem(at: root)   // the test's own temporary folder

        // MARK: The engine's output
        func events(_ json: String) -> [EngineEvent] { EngineParser.events(line: Data(json.utf8)) }
        if case .session(let sandboxed)? = events(#"{"type":"system","subtype":"init","session_id":"s","sandbox_enabled":true}"#).first { check("init: sandbox on is seen", sandboxed) } else { check("init is read", false) }
        if case .session(let sandboxed)? = events(#"{"type":"system","subtype":"init","session_id":"s"}"#).first { check("init without the sandbox field counts as off", !sandboxed) } else { check("init without the field is read", false) }
        check("other system lines give nothing", events(#"{"type":"system","subtype":"hook_started"}"#).isEmpty)
        let a = events(#"{"type":"assistant","parent_tool_use_id":null,"message":{"content":[{"type":"text","text":" Working on it. "},{"type":"tool_use","id":"t1","name":"TaskCreate","input":{"subject":"Read the notes","activeForm":"Reading the notes"}},{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"ls","description":"List the files"}}]}}"#)
        check("an assistant line gives its text and its tool calls", a.count == 3)
        if a.count == 3, case .text(let t, let sub) = a[0] { check("text is trimmed and belongs to the task", t == "Working on it." && !sub) } else { check("text event", false) }
        if a.count == 3, case .tool(let c) = a[1] { check("a plan step carries its text and its doing form", c.name == "TaskCreate" && c.subject == "Read the notes" && c.doing == "Reading the notes" && c.id == "t1") } else { check("plan tool event", false) }
        if a.count == 3, case .tool(let c) = a[2] { check("a command carries its description", c.name == "Bash" && c.command == "ls" && c.detail == "List the files") } else { check("command tool event", false) }
        let sub = events(#"{"type":"assistant","parent_tool_use_id":"toolu_1","message":{"content":[{"type":"tool_use","id":"t3","name":"Read","input":{"file_path":"/x/y.txt"}}]}}"#)
        if case .tool(let c)? = sub.first { check("a helper's call is marked as the helper's", c.sub && c.path == "/x/y.txt") } else { check("helper tool event", false) }
        let r = events(#"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"Task #3 created successfully: Read the notes"}]}}"#)
        if case .toolResult(let id, let text)? = r.first { check("a tool result keeps its call and its text", id == "t1" && text.contains("#3")) } else { check("tool result event", false) }
        let r2 = events(#"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t9","content":[{"type":"text","text":"part one"},{"type":"text","text":"part two"}]}]}}"#)
        if case .toolResult(_, let text)? = r2.first { check("a tool result in parts is joined", text == "part one\npart two") } else { check("tool result in parts", false) }
        if case .result(let ok, let text, let cost, _)? = events(#"{"type":"result","subtype":"success","is_error":false,"result":" All done. ","total_cost_usd":0.25,"terminal_reason":"completed"}"#).first {
            check("a good result is good, trimmed, with its cost", ok && text == "All done." && cost == 0.25)
        } else { check("result event", false) }
        if case .result(let ok, _, _, let reason)? = events(#"{"type":"result","subtype":"success","is_error":true,"result":"Invalid API key","terminal_reason":"api_error"}"#).first {
            check("an error result is not good, whatever its subtype says", !ok && reason == "api_error")
        } else { check("error result event", false) }
        if case .result(let ok, _, _, _)? = events(#"{"type":"result","subtype":"error_max_turns","is_error":false,"result":""}"#).first { check("running out of turns is not good", !ok) } else { check("max turns result", false) }
        check("a line that is not JSON gives nothing", events("not json").isEmpty)
        check("an unknown line type gives nothing", events(#"{"type":"rate_limit_event"}"#).isEmpty)

        // MARK: Small things the card shows
        check("a title is the first line, capitalised", TaskCenter.title("summarise this\nand more") == "Summarise this")
        check("a long title is cut with an ellipsis", TaskCenter.title(String(repeating: "word ", count: 30)).hasSuffix("…") && TaskCenter.title(String(repeating: "word ", count: 30)).count <= 60)
        let files = [TaskAttachment(kind: .file(URL(fileURLWithPath: "/a/b.pdf")), name: "b.pdf")]
        check("a document gets three suggestions", TaskCenter.suggestions(for: files).count == 3)
        check("nothing attached, nothing suggested", TaskCenter.suggestions(for: []).isEmpty)
        var t = BoroTask(prompt: "p", title: "T")
        t.steps = [TaskStep(id: "1", text: "One", status: .done)]
        if let d = try? JSONEncoder().encode(t), let back = try? JSONDecoder().decode(BoroTask.self, from: d) { check("a task survives being saved and loaded", back == t) } else { check("task round trip", false) }
        if let old = try? JSONDecoder().decode(BoroTask.self, from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","prompt":"p"}"#.utf8)) {
            check("a task file with fields missing still loads", old.title == "Task" && old.state == .stopped && old.steps.isEmpty)
        } else { check("old task file", false) }

        print(lines.joined(separator: "\n"))
        print(failures == 0 ? "All \(lines.count) task checks passed." : "\(failures) of \(lines.count) task checks FAILED.")
        exit(failures == 0 ? 0 : 1)
    }
}
