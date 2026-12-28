// MARK: feat/tasks
// Hand-off tasks: drop files or text on the boro (or type in the Tasks page), say what you want,
// and Boro runs it in the background. A card shows the plan and the step it is on, asks before
// anything outside the task's own folder, and hands the result back: files on the Shelf, the
// answer on the card.
//
// Each task has a private folder in ~/Library/Application Support/Boro/Tasks/<id>/ :
//   task.json   what the card shows
//   prompt.txt  what was last handed to the engine
//   work/in     copies of what you handed over (your originals are never touched)
//   work/out    what the task hands back
// The work itself is done by an engine (TaskEngine.swift). Nothing runs unless you start a task,
// and nothing of a task keeps running after Boro quits.

import AppKit
import SwiftUI
import Observation
import UniformTypeIdentifiers
import Carbon.HIToolbox

struct TaskStep: Codable, Identifiable, Equatable {
    enum Status: String, Codable { case pending, active, done }
    var id: String
    var text: String
    /// "Reading the report": how the step reads while it is running. May be empty.
    var doing = ""
    var status: Status = .pending
}

/// What a task touched, for the line under its result.
struct TaskReceipt: Codable, Equatable {
    var read: [String] = []
    var written: [String] = []
    var commands = 0
    var searches = 0
    var pages = 0
    var asked = 0
}

struct BoroTask: Codable, Identifiable, Equatable {
    enum State: String, Codable { case preparing, running, done, failed, stopped }
    var id = UUID()
    /// What you asked for, in your words.
    var prompt: String
    var title: String
    /// Names of the copies in work/in.
    var inputs: [String] = []
    var state: State = .preparing
    var steps: [TaskStep] = []
    /// One plain line about what is happening right now.
    var activity = ""
    var created = Date()
    /// Start of the run that is going on now, or of the last one.
    var started: Date?
    var ended: Date?
    /// Working time of the finished runs, in seconds.
    var spent: TimeInterval = 0
    /// The engine's conversation, so a reply or a retry carries on from where it was.
    var session = UUID().uuidString.lowercased()
    var sessionMade = false
    var result = ""
    var outputs: [String] = []
    var error: String?
    var cost: Double = 0
    var receipt = TaskReceipt()
    var unread = false
    var runs = 0
    /// False when the engine reported that its command sandbox is off; Boro then asks before every command.
    var sandboxed = true
    // MARK: feat/bots - a task handed to a bot on Boro's server instead of to this Mac (BotTasks.swift)
    /// The bot's id, and its name as it was when the task was handed over.
    var bot: String?
    var botName: String?
    /// The task's id on the server.
    var remote: String?
    /// What the bot asked, while it waits for your answer.
    var question: String?

    init(prompt: String, title: String) {
        self.prompt = prompt
        self.title = title
    }

    var live: Bool { state == .preparing || state == .running }

    /// Tolerant decoding: a field that is missing (an older or newer Boro wrote the file) never loses the task.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? fallback }
        id = try c.decode(UUID.self, forKey: .id)
        prompt = get(.prompt, "")
        title = get(.title, "Task")
        inputs = get(.inputs, [])
        state = get(.state, .stopped)
        steps = get(.steps, [])
        activity = get(.activity, "")
        created = get(.created, Date())
        started = try? c.decodeIfPresent(Date.self, forKey: .started)
        ended = try? c.decodeIfPresent(Date.self, forKey: .ended)
        spent = get(.spent, 0)
        session = get(.session, UUID().uuidString.lowercased())
        sessionMade = get(.sessionMade, false)
        result = get(.result, "")
        outputs = get(.outputs, [])
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        cost = get(.cost, 0)
        receipt = get(.receipt, TaskReceipt())
        unread = get(.unread, false)
        runs = get(.runs, 0)
        sandboxed = get(.sandboxed, true)
        bot = try? c.decodeIfPresent(String.self, forKey: .bot)
        botName = try? c.decodeIfPresent(String.self, forKey: .botName)
        remote = try? c.decodeIfPresent(String.self, forKey: .remote)
        question = try? c.decodeIfPresent(String.self, forKey: .question)
    }
}

/// Something waiting in the composer to be handed over with the next task.
struct TaskAttachment: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case file(URL), text(String), link(String) }
    let id = UUID()
    var kind: Kind
    var name: String

    var symbol: String {
        switch kind {
        case .file(let u): return u.hasDirectoryPath ? "folder" : "doc"
        case .text: return "text.alignleft"
        case .link: return "link"
        }
    }
    var ext: String { if case .file(let u) = kind { return u.pathExtension.lowercased() }; return "" }
}

@Observable @MainActor
final class TaskCenter {
    static let shared = TaskCenter()

    /// Newest first.
    private(set) var tasks: [BoroTask] = []
    /// The composer: what you are typing and what you have attached.
    var draft = ""
    var attachments: [TaskAttachment] = []
    /// Bumped to give the composer keyboard focus (hotkey, drop, palette).
    var focusTick = 0
    // MARK: feat/bots
    /// The bot the composer hands to (its id), or nil for this Mac.
    var botID: String?
    /// One line under the composer when what is in it cannot be handed over as it is.
    var note: String?

    @ObservationIgnored private var runs: [UUID: TaskRun] = [:]
    @ObservationIgnored private var outcome: [UUID: (ok: Bool, why: String)] = [:]
    @ObservationIgnored private var userStopped: Set<UUID> = []
    @ObservationIgnored private var waiting: [(id: UUID, text: String, resume: Bool)] = []
    @ObservationIgnored private var saveWork: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastTouch: [UUID: Date] = [:]
    @ObservationIgnored private var loaded = false

    /// Tasks that work at the same time; more wait their turn.
    static let maxRunning = 3
    /// The most that is copied into one task.
    nonisolated static let maxInputBytes: Int64 = 2 * 1024 * 1024 * 1024

    static var root: URL { Env.supportDir.appendingPathComponent("Tasks", isDirectory: true) }
    private static var inbox: URL { root.appendingPathComponent("_inbox", isDirectory: true) }
    func folder(_ id: UUID) -> URL { Self.root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func work(_ id: UUID) -> URL { folder(id).appendingPathComponent("work", isDirectory: true) }
    private func outDir(_ id: UUID) -> URL { work(id).appendingPathComponent("out", isDirectory: true) }

    func task(_ id: UUID) -> BoroTask? { tasks.first { $0.id == id } }
    var liveCount: Int { tasks.filter(\.live).count }
    var unreadCount: Int { tasks.filter(\.unread).count }
    /// The task is waiting for your answer on the approval card.
    func needsAnswer(_ id: UUID) -> Bool { BoroModel.shared.permissions.contains { $0.taskID == id } || (task(id)?.live == true && task(id)?.question != nil) }
    var anyNeedsAnswer: Bool { BoroModel.shared.permissions.contains { $0.taskID != nil } || tasks.contains { $0.live && $0.question != nil } }

    // MARK: Loading and saving

    func load() {
        guard !loaded else { return }
        loaded = true
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(Self.root.path, 0o700)
        // Pictures dropped without a file behind them wait in the inbox until they are handed over.
        // Boro made those files itself; ones from an earlier day were never used.
        for u in (try? fm.contentsOfDirectory(at: Self.inbox, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let made = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            if Date().timeIntervalSince(made) > 86_400 { try? fm.removeItem(at: u) }
        }
        var list: [BoroTask] = []
        for dir in (try? fm.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? [] {
            guard let d = try? Data(contentsOf: dir.appendingPathComponent("task.json")),
                  var t = try? JSONDecoder().decode(BoroTask.self, from: d) else { continue }
            // feat/bots: a bot works on the server, so its task went on while Boro was closed. It is followed again.
            if t.live, t.bot == nil || t.remote == nil {
                t.state = .stopped
                t.error = t.bot == nil ? "Boro quit while this was running." : "Boro quit before this reached the bot."
                t.ended = t.ended ?? Date()
                t.activity = ""
            }
            list.append(t)
        }
        tasks = list.sorted { $0.created > $1.created }
    }

    private func save(_ id: UUID, now: Bool = false) {
        saveWork[id]?.cancel()
        saveWork[id] = nil
        if now { write(id); return }
        saveWork[id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.write(id)
        }
    }

    private func write(_ id: UUID) {
        guard let t = task(id), let d = try? JSONEncoder().encode(t) else { return }
        let url = folder(id).appendingPathComponent("task.json")
        try? d.write(to: url, options: .atomic)
        chmod(url.path, 0o600)
    }

    func change(_ id: UUID, now: Bool = false, _ f: (inout BoroTask) -> Void) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        var t = tasks[i]
        f(&t)
        guard t != tasks[i] else { return }
        tasks[i] = t
        save(id, now: now)
    }

    // MARK: The composer

    var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func attach(url: URL) {
        guard url.isFileURL else { attach(link: url.absoluteString); return }
        guard !attachments.contains(where: { $0.kind == .file(url) }) else { return }
        withAnimation(BoroModel.openSpring) { attachments.append(TaskAttachment(kind: .file(url), name: url.lastPathComponent)) }
    }

    func attach(link: String) {
        guard !attachments.contains(where: { $0.kind == .link(link) }) else { return }
        let name = URL(string: link)?.host ?? link
        withAnimation(BoroModel.openSpring) { attachments.append(TaskAttachment(kind: .link(link), name: name)) }
    }

    func attach(text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if !t.contains(where: \.isWhitespace), let u = URL(string: t), let sc = u.scheme, ["http", "https"].contains(sc) { attach(link: t); return }
        let short = t.prefix(22).replacingOccurrences(of: "\n", with: " ")
        withAnimation(BoroModel.openSpring) {
            attachments.append(TaskAttachment(kind: .text(String(t.prefix(400_000))), name: "“\(short)\(t.count > 22 ? "…" : "")”"))
        }
    }

    /// A picture with no file behind it (dragged from a web page, copied from an app).
    func attach(imageData: Data) {
        guard let rep = NSBitmapImageRep(data: imageData), let png = rep.representation(using: .png, properties: [:]) else { return }
        try? FileManager.default.createDirectory(at: Self.inbox, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = Self.inbox.appendingPathComponent("Image \(UUID().uuidString.prefix(6)).png")
        guard FileManager.default.createFile(atPath: url.path, contents: png, attributes: [.posixPermissions: 0o600]) else { return }
        attach(url: url)
    }

    func attach(shelfItem item: ShelfItem) {
        switch item.kind {
        case .file, .image: if let u = ShelfStore.shared.url(for: item) { attach(url: u) }
        case .link: if let t = item.text { attach(link: t) }
        case .text: if let t = item.text { attach(text: t) }
        }
    }

    /// Whatever is on the clipboard now: files, a picture or text.
    func attachClipboard() {
        let pb = Env.pasteboard
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            urls.forEach { attach(url: $0) }
        } else if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            attach(text: s)
        } else if let d = pb.data(forType: .png) ?? pb.data(forType: .tiff) {
            attach(imageData: d)
        }
    }

    /// The same things the Shelf takes: files, links, pictures and text.
    func attach(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in TaskCenter.shared.attach(url: url) }
                }
            } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                accepted = true
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in TaskCenter.shared.attach(url: url) }
                }
            } else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in TaskCenter.shared.attach(imageData: data) }
                }
            } else if p.canLoadObject(ofClass: NSString.self) {
                accepted = true
                _ = p.loadObject(ofClass: NSString.self) { s, _ in
                    guard let s = s as? String else { return }
                    Task { @MainActor in TaskCenter.shared.attach(text: s) }
                }
            }
        }
        return accepted
    }

    func removeAttachment(_ id: UUID) {
        withAnimation(BoroModel.openSpring) { attachments.removeAll { $0.id == id } }
    }

    /// Shelf tile menu, "Give to Boro": the item goes into the composer and the Tasks page opens.
    func handOff(_ item: ShelfItem) {
        attach(shelfItem: item)
        openPage()
    }

    func openPage() {
        load()
        Task { await BotsLink.shared.refresh() } // feat/bots: the picker shows the bots there are now
        BoroModel.shared.openFromCommand(page: .tasks)
        focusTick += 1
        markSeen()
    }

    /// ⌃⌥T
    func toggleFromHotkey() {
        let m = BoroModel.shared
        if m.expanded && m.page == .tasks {
            m.openedByHotkey = false
            m.setExpanded(false)
        } else {
            openPage()
        }
    }

    func markSeen() {
        for t in tasks where t.unread { change(t.id) { $0.unread = false } }
    }

    /// Things people often want done with what they attached, so nobody has to think of the words.
    static func suggestions(for items: [TaskAttachment]) -> [String] {
        guard !items.isEmpty else { return [] }
        let exts = Set(items.map(\.ext))
        let images: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp"]
        let sheets: Set<String> = ["csv", "tsv", "xlsx", "xls", "numbers"]
        let code: Set<String> = ["swift", "py", "js", "ts", "tsx", "jsx", "go", "rs", "java", "c", "cpp", "h", "rb", "php", "sh", "html", "css", "json"]
        if items.allSatisfy({ if case .link = $0.kind { return true }; return false }) { return ["Summarise this page", "What are the key points?", "Is this worth reading?"] }
        if items.allSatisfy({ if case .text = $0.kind { return true }; return false }) { return ["Summarise this", "Rewrite it more clearly", "Draft a reply"] }
        if !exts.isDisjoint(with: sheets) { return ["Summarise the numbers", "What stands out?", "Make a chart"] }
        if exts.isSubset(of: images) { return ["Describe these", "Read the text in them", "Give them clear file names"] }
        if !exts.isDisjoint(with: code) || items.contains(where: { if case .file(let u) = $0.kind { return u.hasDirectoryPath }; return false }) {
            return ["Explain what this does", "Look for problems", "Write a short README"]
        }
        return ["Summarise this", "Pull out the key points", "Make a one-page brief"]
    }

    // MARK: Starting

    func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let items = attachments
        // feat/bots: handed to a bot when one is chosen. What a bot cannot take stays in the composer, with the reason.
        let bot = BotTasks.target
        if bot != nil, let why = BotTasks.refusal(items, text: text) { note = why; return }
        note = nil
        draft = ""
        attachments = []
        if let bot { BotTasks.start(prompt: text, attachments: items, bot: bot) } else { start(prompt: text, attachments: items) }
    }

    /// feat/bots: a task that starts its life elsewhere takes its place on the list.
    func add(_ t: BoroTask) {
        load()
        try? FileManager.default.createDirectory(at: folder(t.id), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        withAnimation(BoroModel.openSpring) { tasks.insert(t, at: 0) }
        save(t.id, now: true)
        sync()
    }

    @discardableResult
    func start(prompt: String, attachments items: [TaskAttachment]) -> UUID {
        load()
        var t = BoroTask(prompt: prompt, title: Self.title(prompt))
        t.activity = items.isEmpty ? "Starting" : "Copying what you handed over"
        let id = t.id
        let inDir = work(id).appendingPathComponent("in", isDirectory: true)
        for d in [inDir, outDir(id)] {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        withAnimation(BoroModel.openSpring) { tasks.insert(t, at: 0) }
        save(id, now: true)
        sync()
        Task { @MainActor in
            let staged = await Task.detached(priority: .userInitiated) { TaskCenter.stage(items, into: inDir) }.value
            guard self.task(id)?.state == .preparing else { return }   // stopped or removed meanwhile
            if let why = staged.error { self.finish(id, .failed, why); return }
            self.change(id) { $0.inputs = staged.names }
            self.launch(id, text: Self.compose(prompt, files: staged.names, links: staged.links), resume: false)
        }
        return id
    }

    private struct Staged: Sendable { var names: [String] = []; var links: [String] = []; var error: String? }

    /// Copies what was handed over into the task's `in` folder. The originals are only read.
    private nonisolated static func stage(_ items: [TaskAttachment], into dir: URL) -> Staged {
        let fm = FileManager.default
        var out = Staged()
        var total: Int64 = 0
        for a in items {
            guard case .file(let u) = a.kind else { continue }
            total += size(u, stopAt: maxInputBytes - total + 1)
            if total > maxInputBytes { out.error = "That is more than 2 GB. Hand over less at a time."; return out }
        }
        for a in items {
            switch a.kind {
            case .file(let u):
                let dest = unique(dir.appendingPathComponent(u.lastPathComponent))
                do { try fm.copyItem(at: u, to: dest); out.names.append(dest.lastPathComponent) }
                catch { out.error = "Could not copy \(u.lastPathComponent): \(error.localizedDescription)"; return out }
            case .text(let t):
                let dest = unique(dir.appendingPathComponent("Pasted text.txt"))
                do { try t.write(to: dest, atomically: true, encoding: .utf8); out.names.append(dest.lastPathComponent) }
                catch { out.error = "Could not save the text you handed over."; return out }
            case .link(let l):
                out.links.append(l)
            }
        }
        return out
    }

    private nonisolated static func size(_ url: URL, stopAt limit: Int64) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return ((try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0 }
        var sum: Int64 = 0
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        for case let u as URL in e {
            sum += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if sum > limit { break }
        }
        return sum
    }

    private nonisolated static func unique(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let ext = url.pathExtension, base = url.deletingPathExtension().lastPathComponent, dir = url.deletingLastPathComponent()
        for n in 2...999 {
            let c = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            if !fm.fileExists(atPath: c.path) { return c }
        }
        return dir.appendingPathComponent(UUID().uuidString + (ext.isEmpty ? "" : "." + ext))
    }

    private static func compose(_ prompt: String, files: [String], links: [String]) -> String {
        var text = prompt
        if !files.isEmpty { text += "\n\nHanded over with this request (copies are in ./in):\n" + files.map { "- in/\($0)" }.joined(separator: "\n") }
        if !links.isEmpty { text += "\n\nLinks handed over with this request:\n" + links.map { "- \($0)" }.joined(separator: "\n") }
        return text
    }

    static func title(_ prompt: String) -> String {
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
        let t = line.trimmingCharacters(in: .whitespaces)
        let cut = t.count > 60 ? String(t.prefix(58)).trimmingCharacters(in: .whitespaces) + "…" : t
        return cut.prefix(1).uppercased() + cut.dropFirst()
    }

    // MARK: Running

    static func sessionKey(_ id: UUID) -> String { "boro-task-" + id.uuidString }

    /// What every task is told, after Claude Code's own instructions.
    private static let rules = """
    You are running as a background task started from Boro, a small app in the Mac's notch. The person is not watching a terminal. \
    They see a short plan, the step you are on, and your final message on a small card.

    - Your working folder is this task's own folder. What the person handed over is in ./in: these are copies, and the originals are not yours to change.
    - Put every finished file they should get back into ./out, with clear, human file names. Keep scratch files out of ./out.
    - Start by making a short plan with the task tools (2 to 5 steps, in plain words a non-technical person understands) and keep each step's status current as you work.
    - When the job needs something outside this folder that the person named (a file elsewhere on the Mac, a web page), use the Read, Write or Edit tool for it, \
    not a command. Boro then asks the person for their OK. So do not refuse in advance, and never ask them to move or copy files for you.
    - Commands run in a sandbox: they can write only inside this folder, cannot read the person's own folders, and have no network. Do not try to get around that.
    - If the person refuses a step, do not retry it and do not look for another way to do the same thing. Say in plain words what you left undone because they said no.
    - Do not stop to ask questions unless you truly cannot continue. Make a sensible choice and say which one you made.
    - End with a short summary in plain language, a few sentences at most: what you did and what you are handing back. Call files by their names. \
    The person handed things to Boro and gets files back on their Shelf, and that is all they know: never mention ./in, ./out, this task's folders, paths, \
    hooks, tools or sandboxes. No headings and no code blocks, unless the answer itself is code.
    """

    private static let tools = "Bash,Read,Write,Edit,WebSearch,WebFetch,Task,TaskCreate,TaskUpdate,TaskList,TaskGet"
    /// A Claude model name or alias for tasks ("sonnet", "haiku"...). Not set: Claude Code's own default.
    static let modelKey = "tasks.model"

    /// Folders a task's commands may not read: where your own things live, and Boro's data
    /// (clipboard history, notes, other tasks). The task's own folder is allowed again in its settings.
    private static func privatePlaces() -> [String] {
        let home = NSHomeDirectory()
        let places = ["Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music", "Library/Mail", "Library/Messages", "Library/Safari",
                      "Library/Calendars", "Library/Containers", "Library/Group Containers", "Library/Mobile Documents", "Library/CloudStorage",
                      "Library/Cookies", "Library/Application Support/AddressBook"].map { home + "/" + $0 } + [Env.supportDir.path]
        return places.filter { FileManager.default.fileExists(atPath: $0) }
    }

    private func launch(_ id: UUID, text: String, resume: Bool) {
        guard task(id) != nil else { return }
        if tasks.filter({ $0.state == .running && $0.bot == nil }).count >= Self.maxRunning {   // feat/bots: a bot's work is not on this Mac
            waiting.append((id, text, resume))
            change(id) { $0.state = .preparing; $0.activity = "Waiting for another task to finish" }
            sync()
            return
        }
        change(id, now: true) {
            $0.state = .running
            $0.started = Date()
            $0.ended = nil
            $0.error = nil
            $0.unread = false
            $0.activity = "Starting"
            $0.runs += 1
        }
        outcome[id] = nil
        userStopped.remove(id)
        lastTouch[id] = Date()
        CharacterEngine.shared.claude(event: "UserPromptSubmit", session: Self.sessionKey(id), msg: [:])
        sync()
        Task { @MainActor in
            let exe = await ClaudeLocator.find()
            guard self.task(id)?.state == .running, self.runs[id] == nil else { return }   // stopped meanwhile
            guard let exe else {
                self.finish(id, .failed, "Claude Code was not found on this Mac. Install it, sign in once in Terminal (run: claude), then try again.")
                return
            }
            self.spawn(id, executable: exe, text: text, resume: resume)
        }
    }

    private func spawn(_ id: UUID, executable: String, text: String, resume: Bool) {
        guard let t = task(id) else { return }
        let promptFile = folder(id).appendingPathComponent("prompt.txt")
        do { try text.write(to: promptFile, atomically: true, encoding: .utf8) } catch {
            finish(id, .failed, "Could not write down the task for the engine.")
            return
        }
        chmod(promptFile.path, 0o600)
        // The gate hook reaches Boro through its socket. This does nothing if it is already listening.
        ClaudeServer.shared.start()
        let hook = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).deletingLastPathComponent().appendingPathComponent("boro-hook").path
        guard FileManager.default.isExecutableFile(atPath: hook) else {
            finish(id, .failed, "Boro's helper (boro-hook) is missing from the app, so the task could not be supervised.")
            return
        }
        let quoted = "'" + hook.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let settings: [String: Any] = [
            // Every tool call of this run goes through Boro first. Only this run: your own Claude Code settings are not changed.
            "hooks": ["PreToolUse": [["matcher": "*", "hooks": [["type": "command", "command": "\(quoted) --task \(id.uuidString)", "timeout": 1800]]]]],
            // Commands write only inside the task's folder, have no network, and cannot read your personal folders or Boro's own data.
            "sandbox": ["enabled": true, "autoAllowBashIfSandboxed": true, "allowUnsandboxedCommands": false,
                        "filesystem": ["denyRead": Self.privatePlaces(), "allowRead": [work(id).path]]],
        ]
        guard let sd = try? JSONSerialization.data(withJSONObject: settings), let settingsJSON = String(data: sd, encoding: .utf8) else {
            finish(id, .failed, "Could not prepare the task's settings.")
            return
        }
        var args = ["-p", "--output-format", "stream-json", "--verbose", "--settings", settingsJSON, "--setting-sources", "", "--strict-mcp-config",
                    "--append-system-prompt", Self.rules, "--tools", Self.tools]
        args += resume ? ["--resume", t.session] : ["--session-id", t.session]
        if let m = Env.defaults.string(forKey: Self.modelKey), !m.isEmpty { args += ["--model", m] }   // unset: Claude Code's own default
        let bin = (executable as NSString).deletingLastPathComponent
        // A small, clean environment: the engine signs in the way Claude Code does on this Mac, never with a key from Boro's own surroundings.
        var env = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": "/bin/zsh", "LANG": "en_US.UTF-8",
                   "TERM": "dumb", "NO_COLOR": "1", "TMPDIR": NSTemporaryDirectory(),
                   "PATH": "\(bin):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                   "CLAUDE_CODE_ENABLE_TODO_TOOLS": "1"]
        if let s = Env.testSocket { env["BORO_SOCKET_PATH"] = s }   // isolated test instances only
        let run = TaskRun(onEvent: { e in DispatchQueue.main.async { MainActor.assumeIsolated { TaskCenter.shared.engine(id, e) } } },
                          onExit: { status, err in DispatchQueue.main.async { MainActor.assumeIsolated { TaskCenter.shared.exited(id, status: status, stderr: err) } } })
        guard run.start(.init(executable: executable, arguments: args, environment: env, directory: work(id).path, stdinFile: promptFile.path)) else {
            finish(id, .failed, "Claude Code could not be started.")
            return
        }
        runs[id] = run
    }

    private func engine(_ id: UUID, _ e: EngineEvent) {
        guard task(id)?.state == .running else { return }
        switch e {
        case .session(let sandboxed):
            change(id) { $0.sandboxed = sandboxed; $0.sessionMade = true }
        case .text(let s, let sub):
            guard !sub else { break }
            let line = Self.firstLine(s)
            if !line.isEmpty { change(id) { $0.activity = line } }
        case .tool(let c):
            apply(c, to: id)
        case .toolResult(let call, let text):
            // "Task #3 created successfully": the plan step that call made gets its real number.
            guard let n = Self.stepNumber(text) else { break }
            change(id) { t in if let i = t.steps.firstIndex(where: { $0.id == "call:" + call }) { t.steps[i].id = n } }
        case .result(let ok, let text, let cost, let reason):
            outcome[id] = (ok, ok ? "" : (text.isEmpty ? Self.reasonText(reason) : text))
            change(id) { t in
                t.cost += cost
                if ok { t.result = text }
            }
        }
        keepAlive(id)
    }

    private func apply(_ c: ToolCall, to id: UUID) {
        change(id) { t in
            switch c.name {
            case "TaskCreate":
                guard !c.sub, let s = c.subject, t.steps.count < 12 else { break }
                t.steps.append(TaskStep(id: "call:" + c.id, text: s, doing: c.doing ?? ""))
            case "TaskUpdate":
                guard !c.sub, let sid = c.stepID, let i = t.steps.firstIndex(where: { $0.id == sid }) else { break }
                if let s = c.subject { t.steps[i].text = s }
                if let d = c.doing { t.steps[i].doing = d }
                switch c.status {
                case "in_progress": t.steps[i].status = .active
                case "completed": t.steps[i].status = .done
                case "pending": t.steps[i].status = .pending
                case "deleted": t.steps.remove(at: i)
                default: break
                }
            case "TodoWrite":
                guard !c.sub, !c.todos.isEmpty else { break }
                t.steps = c.todos.enumerated().map { i, d in
                    TaskStep(id: "todo:\(i)", text: d.text, doing: d.doing, status: d.status == "completed" ? .done : (d.status == "in_progress" ? .active : .pending))
                }
            case "Read": if let p = c.path { Self.note(&t.receipt.read, p) }
            case "Write", "Edit", "MultiEdit", "NotebookEdit": if let p = c.path { Self.note(&t.receipt.written, p) }
            case "Bash": t.receipt.commands += 1
            case "WebSearch": t.receipt.searches += 1
            case "WebFetch": t.receipt.pages += 1
            default: break
            }
            if !c.sub, let line = Self.describe(c) { t.activity = line }
        }
    }

    private static func note(_ list: inout [String], _ path: String) {
        let name = (path as NSString).lastPathComponent
        if !list.contains(name), list.count < 40 { list.append(name) }
    }

    /// One plain line for a tool call, or nil when it is not worth a line (plan bookkeeping).
    private static func describe(_ c: ToolCall) -> String? {
        func name(_ p: String?) -> String { p.map { ($0 as NSString).lastPathComponent } ?? "a file" }
        switch c.name {
        case "Bash": return c.detail ?? "Running a command"
        case "Read": return "Reading \(name(c.path))"
        case "Write": return "Writing \(name(c.path))"
        case "Edit", "MultiEdit", "NotebookEdit": return "Editing \(name(c.path))"
        case "WebSearch": return c.query.map { "Searching the web: \($0)" } ?? "Searching the web"
        case "WebFetch": return "Opening \(c.url.flatMap { URL(string: $0)?.host } ?? "a web page")"
        case "Task", "Agent": return c.detail.map { "A helper is on it: \($0)" } ?? "A helper is on it"
        default: return nil
        }
    }

    private static func firstLine(_ s: String) -> String {
        let line = s.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let plain = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "#-* ").union(.whitespaces))
        return plain.count > 110 ? String(plain.prefix(108)) + "…" : plain
    }

    private static func stepNumber(_ text: String) -> String? {
        guard text.contains("created"), let r = text.range(of: #"#(\d+)"#, options: .regularExpression) else { return nil }
        return String(text[r].dropFirst())
    }

    private static func reasonText(_ reason: String) -> String {
        switch reason {
        case "error_max_turns", "max_turns": return "It ran out of steps before finishing."
        case "error_max_budget_usd": return "It reached its spending limit before finishing."
        case "api_error": return "Claude could not be reached. Check that Claude Code is signed in (run: claude) and try again."
        default: return "It stopped before finishing."
        }
    }

    /// The notch character keeps "working" for a session that has been quiet for under ten minutes; a long step still counts.
    func keepAlive(_ id: UUID) {
        let now = Date()
        if let last = lastTouch[id], now.timeIntervalSince(last) < 30 { return }
        lastTouch[id] = now
        CharacterEngine.shared.claude(event: "PostToolUse", session: Self.sessionKey(id), msg: [:])
    }

    private func exited(_ id: UUID, status: Int32, stderr: String) {
        runs[id] = nil
        let stopped = userStopped.remove(id) != nil
        let out = outcome.removeValue(forKey: id)
        guard task(id)?.state == .running else { startWaiting(); return }
        if let out, out.ok {
            finish(id, .done, nil)
        } else if stopped {
            finish(id, .stopped, nil)
        } else if let out {
            finish(id, .failed, out.why)
        } else {
            // No answer at all: the last thing the engine wrote to its error output usually says why.
            let line = stderr.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty && !$0.hasPrefix("⚠") && !$0.hasPrefix("To allow") } ?? ""
            finish(id, .failed, line.isEmpty ? "Claude Code stopped before it answered." : String(line.prefix(300)))
        }
    }

    func finish(_ id: UUID, _ state: BoroTask.State, _ why: String?) {
        guard let before = task(id) else { return }
        let files = state == .done ? collectOutputs(id) : []
        let watching = BoroModel.shared.expanded && BoroModel.shared.page == .tasks
        change(id, now: true) { t in
            t.state = state
            t.error = why
            t.ended = Date()
            t.activity = ""
            t.question = nil
            if before.state == .running, let s = t.started { t.spent += Date().timeIntervalSince(s) }
            if state == .done {
                for i in t.steps.indices where t.steps[i].status == .active { t.steps[i].status = .done }
                t.outputs = files.map(\.path)
            }
            t.unread = !watching
        }
        TaskGate.forget(id)
        waiting.removeAll { $0.id == id }
        lastTouch[id] = nil
        if before.state == .running {
            CharacterEngine.shared.claude(event: state == .done ? "Stop" : "StopFailure", session: Self.sessionKey(id), msg: [:])
        }
        if state == .done { handBack(files, from: id) }
        announce(id, state, files: files.count, quiet: watching)
        sync()
        startWaiting()
    }

    private func startWaiting() {
        guard !waiting.isEmpty, tasks.filter({ $0.state == .running && $0.bot == nil }).count < Self.maxRunning else { return }
        let next = waiting.removeFirst()
        launch(next.id, text: next.text, resume: next.resume)
    }

    /// The files in the task's `out` folder, by name.
    private func collectOutputs(_ id: UUID) -> [URL] {
        var found: [URL] = []
        if let e = FileManager.default.enumerator(at: outDir(id), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let u as URL in e {
                if (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { found.append(u) }
                if found.count >= 60 { break }
            }
        }
        return found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// The result goes back to where the work came from: the Shelf. Many files go as one folder.
    private func handBack(_ files: [URL], from id: UUID) {
        guard !files.isEmpty else { return }
        if files.count <= 6 { files.forEach { ShelfStore.shared.addFile($0) } } else { ShelfStore.shared.addFile(outDir(id)) }
    }

    private func announce(_ id: UUID, _ state: BoroTask.State, files: Int, quiet: Bool) {
        guard !quiet, let t = task(id) else { return }
        let show: () -> Void = { MainActor.assumeIsolated { TaskCenter.shared.openPage() } }
        switch state {
        case .done:
            let sub = files > 0 ? "\(t.title)  ·  \(files) file\(files == 1 ? "" : "s") on the Shelf" : t.title
            BoroModel.shared.enqueue(Peek(symbol: "checkmark.circle.fill", title: "Done", subtitle: sub, tint: .green, duration: 4, prominent: true,
                                          actionTitle: "Show", action: show))
            BoroModel.shared.flash(.done, seconds: 1.4)
            if BoroContext.shared.soundsAllowed { NSSound(named: "Glass")?.play() }
        case .failed:
            BoroModel.shared.enqueue(Peek(symbol: "exclamationmark.triangle.fill", title: "Task stopped early", subtitle: t.title, tint: .orange, duration: 4,
                                          actionTitle: "Show", action: show))
        default:
            break
        }
    }

    /// A small capsule beside the closed pill while tasks work.
    func sync() {
        let live = tasks.filter(\.live)
        guard !live.isEmpty else { ActivityCenter.end(id: "tasks"); return }
        let name = live[0].title
        let text = live.count == 1 ? (name.count > 22 ? String(name.prefix(21)).trimmingCharacters(in: .whitespaces) + "…" : name) : "\(live.count) tasks"
        ActivityCenter.start(id: "tasks", symbol: "sparkles", text: text, tint: Theme.current.accent, pulsing: true)
    }

    /// The approval card came up for this task (for the line under its result).
    func noteAsked(_ id: UUID) { change(id) { $0.receipt.asked += 1 } }

    // MARK: Steering

    func stop(_ id: UUID) {
        guard let t = task(id), t.live else { return }
        if t.bot != nil { BotTasks.stop(id); return }   // feat/bots
        if let run = runs[id] {
            userStopped.insert(id)
            change(id) { $0.activity = "Stopping" }
            run.interrupt()
        } else {
            finish(id, .stopped, nil)
        }
    }

    /// Try again: carries on in the same conversation when there is one.
    func retry(_ id: UUID) {
        guard let t = task(id), !t.live else { return }
        if t.bot != nil { BotTasks.retry(id); return }   // feat/bots
        if t.sessionMade {
            launch(id, text: "Carry on where you stopped and finish the task.", resume: true)
        } else {
            launch(id, text: Self.compose(t.prompt, files: t.inputs, links: []), resume: false)
        }
    }

    /// A follow-up on a finished task: same conversation, same folder.
    func reply(_ id: UUID, _ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // feat/bots: a bot also takes an answer while it waits for one.
        if let t = task(id), t.bot != nil, !text.isEmpty, !t.live || t.question != nil { BotTasks.reply(id, text); return }
        guard let t = task(id), !t.live, !text.isEmpty else { return }
        if t.sessionMade {
            launch(id, text: text, resume: true)
        } else {
            launch(id, text: Self.compose(t.prompt, files: t.inputs, links: []) + "\n\n" + text, resume: false)
        }
    }

    /// Takes a finished task off the list. Its folder goes to the Trash, so its files can be got back.
    func remove(_ id: UUID) {
        guard let t = task(id), !t.live else { return }
        BotTasks.forget(id)   // feat/bots
        saveWork[id]?.cancel()
        saveWork[id] = nil
        withAnimation(BoroModel.openSpring) { tasks.removeAll { $0.id == id } }
        let dir = folder(id)
        DispatchQueue.global(qos: .utility).async { try? FileManager.default.trashItem(at: dir, resultingItemURL: nil) }
    }

    func clearFinished() {
        for t in tasks where !t.live { remove(t.id) }
    }

    /// Boro is quitting: the engines are told to stop and the cards say what happened.
    func terminate() {
        for (_, run) in runs { run.terminateNow() }
        for t in tasks where t.live && (t.bot == nil || t.remote == nil) {   // feat/bots: a bot carries on without Boro
            change(t.id, now: true) { $0.state = .stopped; $0.error = "Boro quit while this was running."; $0.ended = Date(); $0.activity = "" }
        }
        for t in tasks where t.live { write(t.id) }
        ActivityCenter.end(id: "tasks")
    }

    // MARK: Test builds only (debug channel)

    func debugDemo() {
        guard Env.isolated else { return }
        var a = BoroTask(prompt: "Summarise the three reports into a one-page brief", title: "Summarise the three reports into a one-page brief")
        a.state = .running; a.started = Date().addingTimeInterval(-74); a.inputs = ["Q1.pdf", "Q2.pdf", "Q3.pdf"]
        a.steps = [TaskStep(id: "1", text: "Read the three reports", status: .done), TaskStep(id: "2", text: "Pick out what changed between them", doing: "Comparing the numbers", status: .active),
                   TaskStep(id: "3", text: "Write the one-page brief")]
        a.activity = "Reading Q3.pdf"
        var b = BoroTask(prompt: "Give these screenshots clear file names", title: "Give these screenshots clear file names")
        b.state = .done; b.spent = 48; b.created = Date().addingTimeInterval(-600); b.unread = true
        b.result = "I looked at each of the six screenshots and gave every one a name that says what it shows, such as “Invoice from Acme, March.png”. The renamed copies are in the out folder; your originals are unchanged."
        b.outputs = ["/tmp/out/Invoice from Acme, March.png", "/tmp/out/Flight confirmation.png", "/tmp/out/Team calendar, week 12.png"]
        b.receipt = TaskReceipt(read: ["a.png", "b.png", "c.png"], written: [], commands: 4, searches: 0, pages: 0, asked: 1)
        var c = BoroTask(prompt: "Make a chart from sales.csv", title: "Make a chart from sales.csv")
        c.state = .failed; c.spent = 12; c.created = Date().addingTimeInterval(-1800)
        c.error = "Claude could not be reached. Check that Claude Code is signed in (run: claude) and try again."
        tasks = [a, b, c]
    }

    func debugDump(to url: URL) {
        let rows = tasks.map { t -> [String: Any] in
            ["id": t.id.uuidString, "title": t.title, "state": t.state.rawValue, "activity": t.activity, "steps": t.steps.map { "\($0.status.rawValue): \($0.text)" },
             "result": t.result, "error": t.error ?? "", "outputs": t.outputs, "inputs": t.inputs, "runs": t.runs, "sandboxed": t.sandboxed, "cost": t.cost,
             "read": t.receipt.read, "written": t.receipt.written, "commands": t.receipt.commands, "asked": t.receipt.asked, "spent": t.spent,
             "needsAnswer": needsAnswer(t.id), "bot": t.botName ?? "", "remote": t.remote ?? "", "question": t.question ?? ""]
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: url) }
    }
}

/// Start, quit and the debug channel for hand-off tasks.
@MainActor
enum TaskFeature {
    static func start() {
        TaskCenter.shared.load()
        // A test instance never takes a global hotkey from the real Boro.
        if !Env.isolated {
            HotKeyCenter.register(id: 21, keyCode: kVK_ANSI_T, modifiers: controlKey | optionKey) { TaskCenter.shared.toggleFromHotkey() }
        }
        let r = CommandRegistry.shared
        r.register(PaletteCommand(id: "tasks.new", title: "Hand a task to Boro", subtitle: "⌃⌥T", symbol: "sparkles",
                                  keywords: ["task", "agent", "ask", "do", "claude", "hand", "off"], group: "Tasks", priority: 4) { TaskCenter.shared.openPage() })
        r.register(PaletteCommand(id: "tasks.clipboard", title: "Hand the clipboard to Boro", symbol: "doc.on.clipboard",
                                  keywords: ["task", "agent", "paste", "clipboard"], group: "Tasks", priority: 5) {
            TaskCenter.shared.attachClipboard()
            TaskCenter.shared.openPage()
        })
    }

    static func terminate() { TaskCenter.shared.terminate() }

    /// Debug channel (only with --debug); true if the command was one of these.
    static func debug(_ cmd: String) -> Bool {
        let parts = cmd.split(separator: ":", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        let c = TaskCenter.shared
        switch parts.first ?? "" {
        case "tasks": c.openPage()
        case "task-demo": c.debugDemo()
        case "task-dump": c.debugDump(to: DebugChannel.snapshotDir.appendingPathComponent("tasks-dump.json"))
        // The rest start or steer real work, so they exist in isolated test instances only.
        case "task-model": if Env.isolated { Env.defaults.set(arg, forKey: TaskCenter.modelKey) }
        case "task-draft": if Env.isolated { c.draft = arg }
        case "task-file": if Env.isolated { c.attach(url: URL(fileURLWithPath: arg)) }
        case "task-text": if Env.isolated { c.attach(text: arg) }
        case "task-send": if Env.isolated { c.submit() }
        case "task-stop": if Env.isolated, let t = c.tasks.first(where: \.live) { c.stop(t.id) }
        case "task-retry": if Env.isolated, let t = c.tasks.first { c.retry(t.id) }
        case "task-reply": if Env.isolated, let t = c.tasks.first { c.reply(t.id, arg) }
        case "task-remove": if Env.isolated, let t = c.tasks.first { c.remove(t.id) }
        case "task-answer":   // allow | always | deny: answers a task's own approval card, never one of Claude Code's
            guard Env.isolated, let r = BoroModel.shared.currentPermission, r.taskID != nil else { break }
            if arg == "always" { TaskGate.remember(r) }
            BoroModel.shared.answer(id: r.id, allow: arg != "deny")
        default: return false
        }
        return true
    }
}
