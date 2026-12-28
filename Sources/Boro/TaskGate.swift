// MARK: feat/tasks
// The gate: every tool call of a task Boro started passes through here before it runs
// (`boro-hook --task <id>` sends it over Boro's socket and waits for the answer).
//
// What a task may do without asking:
//  * read and write inside its own folder (the copies you handed over, and its `out` folder)
//  * run commands, because they run in Claude Code's sandbox: they can write only inside that
//    folder and have no network. If the sandbox is off, every command is asked about instead.
//  * keep its plan, search the web, use a helper agent (the helper's calls come through here too)
// What it must ask you about, on the approval card:
//  * reading or changing a file outside its folder
//  * opening a web page
// Anything else is refused. Not answering is never a yes.

import Foundation

@MainActor
enum TaskGate {
    enum Decision {
        case allow
        /// No decision here: Claude Code's own sandbox rule decides (commands).
        case none
        case deny(String)
        case ask(Ask)
    }

    /// What the approval card shows for a task's request.
    struct Ask {
        var task: UUID
        var title: String
        /// "Run a command", "Read a file"...: shown next to the task's name.
        var tool: String
        var summary: String
        var detail: String?
        /// What "Always for this task" covers.
        var category: String
    }

    /// Kinds of step you allowed for the rest of a task. Kept in memory only, and only while the task is on the list.
    private static var always: [UUID: Set<String>] = [:]

    static func decide(_ msg: [String: Any], task: String) -> Decision {
        let center = TaskCenter.shared
        guard let id = UUID(uuidString: task), let t = center.task(id), t.state == .running else {
            return .deny("This task is no longer running in Boro.")
        }
        let tool = msg["tool_name"] as? String ?? ""
        let input = msg["tool_input"] as? [String: Any] ?? [:]
        let work = center.work(id)

        func ask(_ category: String, _ label: String, _ summary: String, _ detail: String?) -> Decision {
            if always[id]?.contains(category) == true { return .allow }
            return .ask(Ask(task: id, title: t.title, tool: label, summary: summary, detail: detail, category: category))
        }

        switch tool {
        case "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "TodoWrite", "ToolSearch", "Task", "Agent", "WebSearch":
            return .allow
        case "Bash":
            if t.sandboxed { return .none }
            return ask("command", "Run a command", input["command"] as? String ?? "(no command given)",
                       [input["description"] as? String, "Claude Code's sandbox is off on this Mac, so Boro asks before each command."].compactMap { $0 }.joined(separator: "\n"))
        case "Read", "Glob", "Grep", "LS":
            guard let p = (input["file_path"] as? String) ?? (input["path"] as? String) else { return .allow }   // no path: the task's own folder
            if staysInside(p, work: work) { return .allow }
            return ask("read", "Read a file", "Read something outside the task's folder:\n\n\(p)",
                       "A task normally sees only the copies you handed over.")
        case "Write", "Edit", "MultiEdit", "NotebookEdit":
            guard let p = (input["file_path"] as? String) ?? (input["notebook_path"] as? String) else { return .deny("No file was named.") }
            if staysInside(p, work: work) { return .allow }
            let preview = (input["content"] as? String) ?? (input["new_string"] as? String) ?? ""
            return ask("write", "Change a file", "Change a file outside the task's folder:\n\n\(p)" + (preview.isEmpty ? "" : "\n\n\(preview)"),
                       "Nothing outside the task's folder changes unless you allow it.")
        case "WebFetch":
            return ask("web", "Open a web page", "Open a web page:\n\n\(input["url"] as? String ?? "")", input["prompt"] as? String)
        default:
            return .deny("That tool is not available to a Boro task.")
        }
    }

    /// "Always for this task" on the card.
    static func remember(_ r: PermissionRequest) {
        guard let id = r.taskID, !r.category.isEmpty else { return }
        always[id, default: []].insert(r.category)
    }

    static func forget(_ id: UUID) { always[id] = nil }

    // MARK: Paths

    /// True when `path` (absolute, or relative to the task's folder) ends up inside that folder, links followed.
    static func staysInside(_ path: String, work: URL) -> Bool {
        let fm = FileManager.default
        let expanded = (path as NSString).expandingTildeInPath
        let url = (expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : work.appendingPathComponent(expanded)).standardizedFileURL
        // A link whose target is missing could still lead out of the folder once something is written through it.
        var cur = url
        while cur.path.count > 1 {
            if let type = (try? fm.attributesOfItem(atPath: cur.path))?[.type] as? FileAttributeType, type == .typeSymbolicLink, !fm.fileExists(atPath: cur.path) { return false }
            cur.deleteLastPathComponent()
        }
        // Links are resolved in the part that exists; what does not exist yet is kept as written.
        var rest: [String] = []
        cur = url
        while !fm.fileExists(atPath: cur.path), cur.path.count > 1 {
            rest.insert(cur.lastPathComponent, at: 0)
            cur.deleteLastPathComponent()
        }
        var real = cur.resolvingSymlinksInPath()
        for r in rest { real.appendPathComponent(r) }
        let root = work.resolvingSymlinksInPath().path
        return real.path == root || real.path.hasPrefix(root + "/")
    }
}
