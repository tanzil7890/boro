// MARK: feat/bots
// A hand-off task given to one of your bots instead of to this Mac. The bot does the work on
// Boro's server, in its own chat with you, so it has its memory, its connected apps and its
// routines. The card in the notch follows along: what it is saying, a question when it has one,
// and the answer at the end.
//
// The work is the server's, not this card's. With a server elsewhere it goes on while Boro is quit
// or the Mac sleeps, and the card picks it up on the next start. A server Boro started on this Mac
// stops with Boro; the next start brings it back up for a task that was still going.

import AppKit
import SwiftUI
import Carbon.HIToolbox

@MainActor
enum BotTasks {
    private static var followers: [UUID: Task<Void, Never>] = [:]
    private static let targetKey = "tasks.bot"
    /// The server takes 100,000 characters in one message.
    private static let maxInput = 90_000

    /// The bot the composer hands to, or nil for this Mac. A bot that is gone counts as this Mac.
    static var target: BotInfo? { BotsLink.shared.bot(TaskCenter.shared.botID) }

    static func savedTarget() -> String? { Env.defaults.string(forKey: targetKey) }

    static func choose(_ bot: BotInfo?) {
        TaskCenter.shared.botID = bot?.id
        TaskCenter.shared.note = nil
        if let bot { Env.defaults.set(bot.id, forKey: targetKey) } else { Env.defaults.removeObject(forKey: targetKey) }
    }

    /// Why the composer's content cannot go to a bot, or nil when it can.
    static func refusal(_ items: [TaskAttachment], text: String) -> String? {
        if items.contains(where: { if case .file = $0.kind { return true }; return false }) {
            return "Bots cannot take files from the notch yet. Give files in the Bots window, or hand this to This Mac."
        }
        if compose(text, items).count > maxInput { return "That is too long for one message to a bot." }
        return nil
    }

    private static func compose(_ prompt: String, _ items: [TaskAttachment]) -> String {
        var text = prompt
        for a in items {
            switch a.kind {
            case .text(let t): text += "\n\n" + t
            case .link(let l): text += "\n\n" + l
            case .file: break
            }
        }
        return text
    }

    // MARK: Starting

    @discardableResult
    static func start(prompt: String, attachments items: [TaskAttachment], bot: BotInfo) -> UUID {
        let center = TaskCenter.shared
        var t = BoroTask(prompt: prompt, title: TaskCenter.title(prompt))
        t.bot = bot.id
        t.botName = bot.name
        t.state = .running
        t.started = Date()
        t.runs = 1
        t.activity = "Handing it to \(bot.name)"
        let id = t.id
        center.add(t)
        CharacterEngine.shared.claude(event: "UserPromptSubmit", session: TaskCenter.sessionKey(id), msg: [:])
        let input = compose(prompt, items)
        followers[id] = Task { @MainActor in
            guard let key = await BotsLink.shared.key() else { center.finish(id, .failed, BotsError.notLinked.text); return }
            do {
                let rt = try await reaching(id) { try await BotsAPI.start(bot: bot.id, input: input, key: key) }
                guard center.task(id)?.live == true else { return }
                if apply(rt, to: id) { return }
                follow(id)
            } catch {
                center.finish(id, .failed, text(error))
            }
        }
        return id
    }

    private static func text(_ error: Error) -> String { (error as? BotsError)?.text ?? BotsError.unreachable.text }

    /// Does the request; when nothing answers and the server is Boro's to start on this Mac, starts it and asks once more.
    private static func reaching<T>(_ id: UUID, _ request: () async throws -> T) async throws -> T {
        do {
            return try await request()
        } catch BotsError.unreachable where BotsServer.shared.canStartHere {
            TaskCenter.shared.change(id) { $0.activity = "Starting Boro's server" }
            guard await BotsServer.shared.start() else { throw BotsError.unreachable }
            return try await request()
        }
    }

    // MARK: Following

    /// Takes in what the server says about the task. True once the task is over.
    @discardableResult
    private static func apply(_ rt: RemoteTask, to id: UUID) -> Bool {
        let center = TaskCenter.shared
        guard let before = center.task(id), before.live else { return true }
        let name = before.botName ?? "The bot"
        center.change(id) { t in
            t.remote = rt.id
            t.result = String(rt.output.suffix(20_000))
            switch rt.status {
            case .working:
                t.question = nil
                t.activity = lastLine(rt.output) ?? "\(name) is working"
            case .needsInput:
                t.question = rt.question ?? "\(name) is waiting for your OK. Open the Bots window to answer."
                t.activity = ""
            case .completed, .failed, .cancelled:
                t.question = nil
            }
        }
        center.keepAlive(id)
        switch rt.status {
        case .working:
            return false
        case .needsInput:
            if before.question == nil { asked(id) }
            return false
        case .completed:
            center.finish(id, .done, nil)
        case .failed:
            center.finish(id, .failed, rt.error ?? "\(name) could not finish this.")
        case .cancelled:
            center.finish(id, .stopped, nil)
        }
        followers[id] = nil
        return true
    }

    /// The bot has a question: say so once, where it will be seen.
    private static func asked(_ id: UUID) {
        let center = TaskCenter.shared
        center.noteAsked(id)
        guard let t = center.task(id), !(BoroModel.shared.expanded && BoroModel.shared.page == .tasks) else { return }
        center.change(id) { $0.unread = true }
        BoroModel.shared.enqueue(Peek(symbol: "hand.raised.fill", title: "\(t.botName ?? "A bot") is asking", subtitle: t.title, tint: .orange, duration: 5,
                                      actionTitle: "Show", action: { MainActor.assumeIsolated { TaskCenter.shared.openPage() } }))
    }

    private static func lastLine(_ output: String) -> String? {
        guard let line = output.split(whereSeparator: \.isNewline).last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        let plain = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "#-* ").union(.whitespaces))
        return plain.count > 110 ? String(plain.prefix(108)) + "…" : plain
    }

    /// Watches the task until it is over: live while the bot works, a look every few seconds while it waits for an answer.
    static func follow(_ id: UUID) {
        followers[id]?.cancel()
        followers[id] = Task { @MainActor in
            let center = TaskCenter.shared
            var misses = 0
            var startedServer = false
            while !Task.isCancelled {
                guard let t = center.task(id), t.live, let remote = t.remote else { return }
                guard let key = await BotsLink.shared.key() else { center.finish(id, .failed, BotsError.notLinked.text); return }
                do {
                    let now = try await BotsAPI.read(remote, key: key)
                    misses = 0
                    if apply(now, to: id) { return }
                    if now.status == .working {
                        for try await rt in BotsAPI.events(remote, key: key) {
                            if apply(rt, to: id) { return }
                            if rt.status != .working { break }
                        }
                        // The stream closed with the bot still on it: look again, but not in a tight circle.
                        try await Task.sleep(for: .seconds(1))
                    } else {
                        // Waiting for an answer, which may be given here or in the Bots window.
                        try await Task.sleep(for: .seconds(4))
                    }
                } catch is CancellationError {
                    return
                } catch let e as BotsError {
                    guard !Task.isCancelled else { return }
                    switch e {
                    case .unreachable:
                        // The server restarted or the Mac was asleep: the bot's work is not lost. Keep looking for a while.
                        misses += 1
                        // A server Boro runs on this Mac stopped with Boro: it is started again, once, for this task.
                        if !startedServer, BotsServer.shared.canStartHere {
                            startedServer = true
                            center.change(id) { $0.activity = "Starting Boro's server" }
                            if await BotsServer.shared.start() { continue }
                        }
                        if misses > 60 { center.finish(id, .failed, "Boro's server stopped answering. The bot may have carried on: look in the Bots window."); return }
                        center.change(id) { $0.activity = "Waiting for Boro's server" }
                        try? await Task.sleep(for: .seconds(min(30, 2 + misses * 2)))
                    case .busy(let wait):
                        try? await Task.sleep(for: .seconds(min(120, max(2, wait))))
                    default:
                        center.finish(id, .failed, e.text)
                        return
                    }
                } catch {
                    return
                }
            }
        }
    }

    /// After a start of Boro: tasks the bots were still on are followed again.
    static func resume() {
        for t in TaskCenter.shared.tasks where t.live && t.bot != nil && t.remote != nil { follow(t.id) }
    }

    // MARK: Steering

    /// An answer to the bot's question, or the next thing once it has finished. Same chat either way.
    static func reply(_ id: UUID, _ text: String) {
        let center = TaskCenter.shared
        guard let t = center.task(id), let remote = t.remote else { return }
        followers[id]?.cancel()
        let wasLive = t.live
        center.change(id, now: true) { t in
            if !wasLive {
                t.state = .running
                t.started = Date()
                t.ended = nil
                t.error = nil
                t.runs += 1
                t.result = ""
            }
            t.unread = false
            t.question = nil
            t.activity = "Sending your answer"
        }
        if !wasLive { CharacterEngine.shared.claude(event: "UserPromptSubmit", session: TaskCenter.sessionKey(id), msg: [:]) }
        center.sync()
        followers[id] = Task { @MainActor in
            guard let key = await BotsLink.shared.key() else { center.finish(id, .failed, BotsError.notLinked.text); return }
            do {
                let rt = try await reaching(id) { try await BotsAPI.send(remote, input: text, key: key) }
                guard center.task(id)?.live == true else { return }
                if apply(rt, to: id) { return }
                follow(id)
            } catch {
                center.finish(id, .failed, self.text(error))
            }
        }
    }

    /// Stop, as the Stop button in the bot's chat does it.
    static func stop(_ id: UUID) {
        let center = TaskCenter.shared
        guard let t = center.task(id), t.live else { return }
        guard let remote = t.remote else {
            followers[id]?.cancel()
            followers[id] = nil
            center.finish(id, .stopped, nil)
            return
        }
        center.change(id) { $0.activity = "Stopping" }
        Task { @MainActor in
            guard let key = await BotsLink.shared.key() else { center.finish(id, .failed, BotsError.notLinked.text); return }
            do {
                let rt = try await BotsAPI.stop(remote, key: key)
                if !apply(rt, to: id) { follow(id) }
            } catch {
                // The server could not be told. The card stops watching and says what that means.
                followers[id]?.cancel()
                followers[id] = nil
                center.finish(id, .stopped, "Boro could not tell the bot to stop, so it may have carried on. Look in the Bots window.")
            }
        }
    }

    /// Try again: the same request, sent to the bot once more.
    static func retry(_ id: UUID) {
        guard let t = TaskCenter.shared.task(id), !t.live else { return }
        if t.remote != nil { reply(id, t.prompt); return }
        guard let bot = BotsLink.shared.bot(t.bot) else {
            TaskCenter.shared.change(id) { $0.error = "That bot is not there any more." }
            return
        }
        TaskCenter.shared.remove(id)
        start(prompt: t.prompt, attachments: [], bot: bot)
    }

    static func forget(_ id: UUID) {
        followers[id]?.cancel()
        followers[id] = nil
    }

    /// Boro is quitting. The bots carry on; only the watching stops.
    static func terminate() {
        followers.values.forEach { $0.cancel() }
        followers = [:]
    }

    /// The bot's chat in the Bots window.
    static func openChat(_ t: BoroTask) { BotsFeature.openChat(t.bot ?? "") }
}

// MARK: - Start, quit, links and the debug channel

@MainActor
enum BotsFeature {
    static func start() {
        BotsLink.shared.start()
        BotsServer.shared.adoptLeftOver()
        TaskCenter.shared.botID = BotTasks.savedTarget()
        BotTasks.resume()
        BotAvatars.shared.load(BotsLink.shared.bots)
        BotsFeed.shared.sync()
        BotsServer.shared.startWithBoro()
        Task { await BotsLink.shared.refresh() }
        // A test instance never takes a global hotkey from the real Boro.
        if !Env.isolated {
            HotKeyCenter.register(id: 22, keyCode: kVK_ANSI_B, modifiers: controlKey | optionKey) { BotsFeature.toggleFromHotkey() }
        }
        let r = CommandRegistry.shared
        r.register(PaletteCommand(id: "bots.open", title: "Open Bots", subtitle: "⌃⌥B", symbol: "bubble.left.and.bubble.right",
                                  keywords: ["bot", "bots", "agent", "chat", "window", "assistant"], group: "Bots", priority: 4) { BotsWindowController.shared.show() })
    }

    static func terminate() {
        BotTasks.terminate()
        BotsServer.shared.terminate()
    }

    /// boro://bots opens the window; boro://bots/<bot id> opens that bot's chat.
    static func open(_ url: URL) { openChat(url.pathComponents.dropFirst().first ?? "") }

    /// Connect the notch: the server's API keys page, opened asking for the key straight away. Signed in a
    /// moment ago, it is made at once; otherwise the page asks for your password. Not signed in yet, the
    /// server sends you to sign in first, and that sign-in connects the notch by itself.
    static func connect() { BotsWindowController.shared.show(path: "/account/api-keys?connect=notch") }

    /// A bot's chat in the Bots window. An id that is not one opens the window as it is.
    static func openChat(_ bot: String) {
        let ok = !bot.isEmpty && bot.count <= 64 && bot.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        BotsWindowController.shared.show(path: ok ? "/app/\(bot)" : nil)
    }

    /// ⌃⌥B: the Bots window to the front, or away when it is already there.
    static func toggleFromHotkey() {
        let w = BotsWindowController.shared
        if w.isFront { w.close() } else { w.show() }
    }

    /// Debug channel (only with --debug); true if the command was one of these.
    static func debug(_ cmd: String) -> Bool {
        let parts = cmd.split(separator: ":", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        let w = BotsWindowController.shared
        switch parts.first ?? "" {
        case "bots": w.show(path: arg.isEmpty ? nil : arg)
        case "bots-close": w.close()
        case "bots-snap": w.debugSnapshot(to: DebugChannel.snapshotDir.appendingPathComponent((arg.isEmpty ? "bots" : arg) + ".png"))
        case "bots-state": w.debugState(to: DebugChannel.snapshotDir.appendingPathComponent("bots-state.json"))
        // The rest act for a person, so they exist in isolated test instances only.
        case "bots-js": w.debugRun(arg)
        case "bots-key": if Env.isolated { Task { await BotsLink.shared.adopt(arg) } }
        case "bots-unlink": if Env.isolated { BotsLink.shared.unlink() }
        case "bots-alert":   // bots-alert:<kind>|<bot id>|<title>|<body>  as if the server had sent it
            let f = arg.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if f.count == 4, let a = BotAlert(["kind": f[0], "bot_id": f[1], "title": f[2], "body": f[3], "needs_you": f[0] == "help" || f[0] == "takeover"]) {
                BotsFeed.shared.debugHear(a)
            }
        case "bots-seen": BotsFeed.shared.seen()
        case "bots-pick":   // bots-pick:<name>, or nothing for This Mac
            if Env.isolated { BotTasks.choose(BotsLink.shared.bots.first { $0.name == arg }) }
        default: return false
        }
        return true
    }
}
