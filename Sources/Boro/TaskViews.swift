// MARK: feat/tasks
// The Tasks page in the open boro: a composer on top (type, attach, send), then one card per
// task with its plan, the step it is on, and what it handed back. Also the small pieces other
// views use: the top-row button and the "hand to Boro" half of the Shelf's drop zone.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Top row button

/// Opens the Tasks page. Its dot says what needs you: orange (a task is asking), accent (working), green (a result you have not seen).
struct TasksButton: View {
    let theme: Theme
    private let model = BoroModel.shared
    private let center = TaskCenter.shared
    @State private var hover = false

    private var dot: Color? {
        if center.anyNeedsAnswer { return .orange }
        if center.liveCount > 0 { return theme.ink }
        if center.unreadCount > 0 { return .green }
        return nil
    }

    var body: some View {
        let active = model.page == .tasks
        Button {
            withAnimation(BoroModel.openSpring) {
                model.editing = false
                model.page = active ? .widgets : .tasks
            }
            if !active { center.markSeen(); center.focusTick += 1 }
        } label: {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(active || hover ? theme.ink : theme.ink2)
                .frame(width: 28, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(active ? theme.select : (hover ? theme.fill : Color.clear)))
                .overlay(alignment: .topTrailing) {
                    if let dot { Circle().fill(dot).frame(width: 6, height: 6).offset(x: -3, y: 3) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Tasks: hand work to Boro (⌃⌥T)")
        .accessibilityLabel("Tasks")
    }
}

// MARK: - Page

struct TasksPage: View {
    let theme: Theme
    private let center = TaskCenter.shared
    /// The task you clicked in the list. Until then the card shows the one that most needs a look.
    @State private var picked: UUID?
    @State private var targeted = false
    @State private var confirmClear = false

    /// The task in the card: the one you picked; else one that waits for you, one that is working, the first in the list.
    private var current: BoroTask? {
        let all = center.tasks
        if let id = picked, let t = all.first(where: { $0.id == id }) { return t }
        return all.first { center.needsAnswer($0.id) } ?? all.first(where: \.live) ?? all.first
    }

    // feat/ink: two sides. The tasks are a short list on the left, the picked one is in the card with
    // its plan, what it asks and what it handed back; the field to hand over the next task is always
    // open under them, with who does it beside it.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if center.tasks.isEmpty {
                InkCard(theme: theme) { empty }
            } else {
                let now = current
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        header.padding(.horizontal, 9)
                        ScrollView(.vertical) {
                            LazyVStack(spacing: 2) {
                                ForEach(center.tasks) { t in TaskLine(task: t, theme: theme, selected: t.id == now?.id) { picked = t.id } }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                    .frame(width: 208)
                    InkCard(theme: theme, pad: 12) {
                        if let t = now {
                            ScrollView(.vertical) {
                                TaskCardView(task: t, theme: theme, open: true, plain: true) {}
                                    .id(t.id)
                            }
                            .scrollIndicators(.never)
                        }
                    }
                }
            }
            BotsStrip(theme: theme) // MARK: feat/bots - who does it, and the way into the Bots window
            TaskComposer(theme: theme)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.bottom, 14)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.ink.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: ShelfView.dropTypes, isTargeted: $targeted) { providers in
            let ok = center.attach(providers: providers)
            BoroModel.shared.shelfDragActive = false
            if ok { Feedback.haptic(.levelChange); center.focusTick += 1 }
            return ok
        }
        .onAppear { center.markSeen() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            let live = center.liveCount
            Text(live > 0 ? "\(live) working" : "\(center.tasks.count) task\(center.tasks.count == 1 ? "" : "s")")
                .font(.system(size: 11)).foregroundStyle(theme.ink3).lineLimit(1)
            Spacer(minLength: 4)
            if center.tasks.contains(where: { !$0.live }) {
                Button {
                    if confirmClear { center.clearFinished(); confirmClear = false }
                    else { confirmClear = true; Task { try? await Task.sleep(for: .seconds(3)); confirmClear = false } }
                } label: {
                    Text(confirmClear ? "To the Trash?" : "Clear finished")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(confirmClear ? Color.red : theme.ink2).lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("Takes finished tasks off the list. Their folders go to the Trash.")
            }
        }
        .frame(height: 14)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 26, weight: .light)).foregroundStyle(theme.tertiary)
            if let bot = BotTasks.target { // MARK: feat/bots - what handing to a bot means
                Text(verbatim: "Type what \(bot.name) should do")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.primary)
                Text(verbatim: "\(bot.name) works on Boro's server, with its memory and the apps you connected.\nIts answer comes back here, and the whole chat is in the Bots window.")
                    .font(.system(size: 11)).foregroundStyle(theme.secondary).multilineTextAlignment(.center)
            } else {
            Text("Drop files here, or type what you want done")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.primary)
            Text("Boro works on copies in a folder of its own, asks before it touches anything else,\nand hands the result back on the Shelf.")
                .font(.system(size: 11)).foregroundStyle(theme.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One task in the list on the left: a sign for how it stands, its name, and a dot if it waits for you.
struct TaskLine: View {
    let task: BoroTask
    let theme: Theme
    let selected: Bool
    let pick: () -> Void
    private let center = TaskCenter.shared

    var body: some View {
        let waiting = center.needsAnswer(task.id)
        let sign: String = {
            if waiting { return "hand.raised.fill" }
            switch task.state {
            case .preparing, .running: return "circle.dotted"
            case .done: return "checkmark"
            case .failed: return "exclamationmark.triangle"
            case .stopped: return "stop.circle"
            }
        }()
        InkSideRow(theme: theme, title: task.title, symbol: sign, selected: selected, height: 32, verbatim: true,
                   dim: !task.live, pulse: task.live && !waiting, action: pick) {
            if waiting {
                Circle().fill(Color.orange).frame(width: 6, height: 6).accessibilityLabel("Waiting for your answer")
            } else if task.live, !task.steps.isEmpty {
                InkCount(theme: theme, text: "\(task.steps.filter { $0.status == .done }.count)/\(task.steps.count)")
            } else if task.unread {
                Circle().fill(theme.ink).frame(width: 5, height: 5)
            }
        }
        .help(task.prompt)
    }
}

// MARK: - Composer

struct TaskComposer: View {
    let theme: Theme
    @Bindable private var center = TaskCenter.shared
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 13)).foregroundStyle(theme.ink2)
                TextField(BotTasks.target.map { "What should \($0.name) do?" } ?? L("What should Boro do?"), text: $center.draft, axis: .vertical)
                    .lineLimit(1...3)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.primary)
                    .focused($focused)
                    .onSubmit { center.submit() }
                attachMenu
                Button { center.submit() } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                        .foregroundStyle(center.canSend ? theme.ink : theme.ink3)
                }
                .buttonStyle(PressScaleStyle())
                .disabled(!center.canSend)
                .help("Hand it over (Return)")
                .accessibilityLabel("Hand it over")
            }
            .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.fill))

            if !center.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(center.attachments) { a in
                            HStack(spacing: 4) {
                                Image(systemName: a.symbol).font(.system(size: 9, weight: .medium))
                                Text(verbatim: a.name).font(.system(size: 11, weight: .medium)).lineLimit(1).frame(maxWidth: 150)
                                Button { center.removeAttachment(a.id) } label: {
                                    Image(systemName: "xmark").font(.system(size: 7, weight: .bold)).foregroundStyle(theme.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(a.name)")
                            }
                            .foregroundStyle(theme.primary)
                            .padding(.leading, 8).padding(.trailing, 6).frame(height: 22)
                            .background(Capsule().fill(theme.select))
                        }
                    }
                }
                // Nothing typed yet: the usual things people want done with what they attached.
                if !center.canSend {
                    HStack(spacing: 6) {
                        ForEach(TaskCenter.suggestions(for: center.attachments), id: \.self) { s in
                            ToolPill(theme: theme, title: s) { center.draft = s; center.submit() }
                        }
                    }
                }
            }
            if let note = center.note { // MARK: feat/bots
                Text(verbatim: note).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).padding(.leading, 12)
            }
        }
        .onChange(of: center.attachments) { center.note = nil }
        .onChange(of: center.focusTick) { focused = true }
        .onAppear { focused = true }
    }

    private var attachMenu: some View {
        Menu {
            Button("What is on the clipboard") { center.attachClipboard() }
            let items = ShelfStore.shared.items(on: Shelves.shared.current).prefix(12)
            if !items.isEmpty {
                Divider()
                ForEach(Array(items)) { item in
                    Button { center.attach(shelfItem: item) } label: { Text(verbatim: "From the Shelf: \(item.name)") }
                }
            }
        } label: {
            Image(systemName: "paperclip").font(.system(size: 13)).foregroundStyle(theme.secondary)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Attach the clipboard or something from the Shelf. You can also drop files here.")
        .accessibilityLabel("Attach")
    }
}

// MARK: - Card

struct TaskCardView: View {
    let task: BoroTask
    let theme: Theme
    let open: Bool
    /// feat/ink: shown in the card on the right of the Tasks page: no card of its own, a larger name, every button showing.
    var plain = false
    let toggle: () -> Void
    private let center = TaskCenter.shared
    @State private var hover = false
    @State private var replying = false
    @State private var replyText = ""
    @FocusState private var replyFocus: Bool

    private var waiting: Bool { center.needsAnswer(task.id) }

    private var glyph: (symbol: String, color: Color, pulse: Bool) {
        if waiting { return ("hand.raised.fill", .orange, false) }
        switch task.state {
        case .preparing, .running: return ("sparkle", theme.ink, true)
        case .done: return ("checkmark.circle.fill", theme.ink2, false)
        case .failed: return ("exclamationmark.triangle.fill", theme.ink2, false)
        case .stopped: return ("stop.circle", theme.ink2, false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            head
            if open {
                Group {
                    if task.live { working } else { finished }
                }
                .padding(.leading, plain ? 0 : 24)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, plain ? 2 : 10).padding(.vertical, plain ? 2 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(plain ? Color.clear : theme.fill.opacity(hover ? 1.35 : 1)))
        .onHover { hover = $0 }
    }

    private var head: some View {
        HStack(spacing: 8) {
            let g = glyph
            Image(systemName: g.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(g.color)
                .symbolEffect(.pulse, options: .repeating, isActive: g.pulse)
                .frame(width: 16)
            Button(action: toggle) {
                Text(verbatim: task.title).font(.system(size: plain ? 15 : 13, weight: plain ? .medium : .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(task.prompt)
            if let bot = task.botName { // MARK: feat/bots
                Text(verbatim: bot).font(.system(size: 10, weight: .medium)).foregroundStyle(theme.secondary).lineLimit(1)
                    .padding(.horizontal, 6).frame(height: 16).frame(maxWidth: 110)
                    .background(Capsule().fill(theme.card.opacity(1.6)))
                    .fixedSize()
            }
            if task.state == .running, let s = task.started {
                Text(s, style: .timer).font(.system(size: 11).monospacedDigit()).foregroundStyle(theme.secondary)
            } else if task.spent >= 1 {
                Text(verbatim: ClaudeServer.format(duration: task.spent)).font(.system(size: 11).monospacedDigit()).foregroundStyle(theme.tertiary)
            }
            if task.live {
                mini("stop.fill", "Stop this task") { center.stop(task.id) }
            } else {
                if task.state == .done {
                    mini("arrowshape.turn.up.left", "Reply: ask for a change or the next thing") {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { replying.toggle() }
                        if replying { if !open { toggle() }; replyFocus = true }
                    }
                } else {
                    mini("arrow.clockwise", "Try again from where it stopped") { center.retry(task.id) }
                }
                if hover || plain { mini("xmark", "Remove (its folder goes to the Trash)") { center.remove(task.id) } }
            }
            if task.bot != nil, hover || plain { mini("arrow.up.forward.app", "Open this bot's chat in the Bots window") { BotTasks.openChat(task) } } // MARK: feat/bots
        }
        .frame(height: 20)
    }

    private func mini(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(theme.primary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(theme.select))
        }
        .buttonStyle(PressScaleStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: While it works

    private var working: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(task.steps) { s in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: s.status == .done ? "checkmark" : (s.status == .active ? "circle.fill" : "circle"))
                        .font(.system(size: s.status == .done ? 8 : 6, weight: .bold))
                        .foregroundStyle(s.status == .done ? theme.ink2 : (s.status == .active ? theme.ink : theme.ink3))
                        .frame(width: 10)
                    Text(verbatim: s.status == .active && !s.doing.isEmpty ? s.doing : s.text)
                        .font(.system(size: 11.5, weight: s.status == .active ? .medium : .regular))
                        .foregroundStyle(s.status == .pending ? theme.secondary : theme.primary)
                        .lineLimit(1)
                }
            }
            if let q = task.question { // MARK: feat/bots - the bot asked: its words, and a place to answer
                Text(Self.rich(q)).font(.system(size: 12)).foregroundStyle(theme.primary)
                    .lineLimit(8).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                replyField("Your answer")
            } else if waiting {
                Text("Waiting for your answer").font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
            } else if !task.activity.isEmpty {
                Text(verbatim: task.activity).font(.system(size: 11)).foregroundStyle(theme.secondary).lineLimit(1)
            }
        }
    }

    // MARK: When it is over

    private var finished: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let why = task.error, !why.isEmpty {
                Text(verbatim: why).font(.system(size: 11.5)).foregroundStyle(task.state == .failed ? Color.orange : theme.secondary)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            } else if task.state == .stopped {
                Text("You stopped it.").font(.system(size: 11.5)).foregroundStyle(theme.secondary)
            }
            if !task.result.isEmpty {
                Text(Self.rich(task.result)).font(.system(size: 12)).foregroundStyle(theme.primary)
                    .lineLimit(12).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if !task.outputs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { ForEach(task.outputs, id: \.self) { TaskFileChip(path: $0, theme: theme) } }
                }
            }
            if replying { replyField("Ask for a change, or the next thing") }
            HStack(spacing: 8) {
                Text(verbatim: receipt).font(.system(size: 10)).foregroundStyle(theme.tertiary).lineLimit(1)
                Spacer()
                if !task.result.isEmpty {
                    Button {
                        let pb = Env.pasteboard
                        pb.clearContents()
                        pb.setString(task.result, forType: .string)
                        BoroModel.shared.enqueue(Peek(symbol: "doc.on.doc.fill", title: "Copied", duration: 1.2))
                    } label: { Text("Copy").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.secondary) }
                    .buttonStyle(.plain)
                }
                if !task.outputs.isEmpty {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting(task.outputs.map { URL(fileURLWithPath: $0) })
                    } label: { Text("Show in Finder").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.secondary) }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func replyField(_ placeholder: String) -> some View {
        HStack(spacing: 6) {
            TextField(L(placeholder), text: $replyText)
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.primary)
                .focused($replyFocus)
                .onSubmit(sendReply)
            Button(action: sendReply) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 16))
                    .foregroundStyle(replyText.trimmingCharacters(in: .whitespaces).isEmpty ? theme.ink3 : theme.ink)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Send reply")
        }
        .padding(.leading, 10).padding(.trailing, 6).frame(height: 28)
        .background(Capsule().fill(theme.select))
    }

    private func sendReply() {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        replyText = ""
        replying = false
        center.reply(task.id, text)
    }

    /// What the task touched, in one line.
    private var receipt: String {
        let r = task.receipt
        if let bot = task.botName { // MARK: feat/bots - the work was the bot's, on the server
            let who = task.state == .done ? "Done by \(bot)" : "Handed to \(bot)"
            return r.asked > 0 ? "\(who) · asked you \(r.asked == 1 ? "once" : "\(r.asked) times")" : who
        }
        var parts: [String] = []
        if !r.read.isEmpty { parts.append("read \(r.read.count) file\(r.read.count == 1 ? "" : "s")") }
        if !r.written.isEmpty { parts.append("wrote \(r.written.count)") }
        if r.commands > 0 { parts.append("ran \(r.commands) command\(r.commands == 1 ? "" : "s")") }
        if r.searches > 0 { parts.append("searched the web \(r.searches == 1 ? "once" : "\(r.searches) times")") }
        if r.asked > 0 { parts.append("asked you \(r.asked == 1 ? "once" : "\(r.asked) times")") }
        let line = parts.joined(separator: " · ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    /// The answer with its bold and code marks shown as such; line breaks are kept.
    private static func rich(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// One file a task handed back: click opens it, drag takes it wherever you want it.
struct TaskFileChip: View {
    let path: String
    let theme: Theme
    @State private var hover = false

    var body: some View {
        let url = URL(fileURLWithPath: path)
        HStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 16, height: 16)
            Text(verbatim: url.lastPathComponent).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.primary).lineLimit(1).frame(maxWidth: 170)
        }
        .padding(.leading, 6).padding(.trailing, 9).frame(height: 24)
        .background(Capsule().fill(theme.card.opacity(hover ? 2.2 : 1.5)))
        .overlay(Capsule().strokeBorder(theme.cardStroke, lineWidth: 0.5))
        .onHover { hover = $0 }
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        .help(url.lastPathComponent)
    }
}

// MARK: - Shelf drop zone, right part

/// Shown beside "Drop to add to Shelf" while something is dragged to the boro: dropping here
/// puts it into the Tasks composer instead, ready to be handed over.
struct TaskDropZone: View {
    let theme: Theme
    @State private var targeted = false

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(theme.accent.opacity(targeted ? 1 : 0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(targeted ? theme.accent.opacity(theme.dark ? 0.3 : 0.2) : (theme.dark ? Color(white: 0.13).opacity(0.96) : Color(white: 0.95).opacity(0.96))))
            .overlay(
                VStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(targeted ? theme.accent : theme.primary)
                        .symbolEffect(.bounce, value: targeted)
                    Text("Drop to hand to Boro").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.primary)
                    Text("Say what to do with it next").font(.system(size: 10)).foregroundStyle(theme.secondary)
                }
            )
            .contentShape(Rectangle())
            .onDrop(of: ShelfView.dropTypes, isTargeted: $targeted) { providers in
                let ok = TaskCenter.shared.attach(providers: providers)
                BoroModel.shared.shelfDragActive = false
                if ok {
                    Feedback.haptic(.levelChange)
                    Feedback.sound("Pop")
                    TaskCenter.shared.openPage()
                }
                return ok
            }
    }
}
