// MARK: feat/bots
// What ties the notch and the Bots window together, so Boro is one app:
//
//  * a Bots button in the top row that opens the window, with a dot when a bot needs you;
//  * your bots, with their faces, on the Tasks page: pick who does the work, or open a chat;
//  * a listener for what the bots did or need, wherever the work was started (in the window, by
//    a routine, from a phone), shown as a peek in the notch.

import AppKit
import SwiftUI
import Observation

// MARK: - Faces

/// The bots' pictures, fetched once each and kept while Boro runs.
@Observable @MainActor
final class BotAvatars {
    static let shared = BotAvatars()
    private(set) var images: [String: NSImage] = [:]
    @ObservationIgnored private var asked: Set<String> = []

    func load(_ bots: [BotInfo]) {
        for b in bots {
            guard let path = b.avatar, images[b.id] == nil, !asked.contains(b.id) else { continue }
            asked.insert(b.id)
            Task { @MainActor in
                guard let key = await BotsLink.shared.key(), let data = await BotsAPI.avatar(path, key: key), let img = NSImage(data: data) else {
                    self.asked.remove(b.id)   // tried again with the next list
                    return
                }
                self.images[b.id] = img
            }
        }
    }

    func forget() {
        images = [:]
        asked = []
    }
}

/// A bot's picture in a circle, or its initial when it has none.
struct BotFace: View {
    let bot: BotInfo
    let theme: Theme
    var size: CGFloat = 16

    var body: some View {
        if let img = BotAvatars.shared.images[bot.id] {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                .frame(width: size, height: size).clipShape(Circle())
        } else {
            Text(verbatim: String(bot.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                .font(.system(size: size * 0.56, weight: .bold, design: .rounded)).foregroundStyle(theme.onAccent)
                .frame(width: size, height: size)
                .background(Circle().fill(theme.accent.opacity(0.85)))
        }
    }
}

// MARK: - What the bots did or need

@Observable @MainActor
final class BotsFeed {
    static let shared = BotsFeed()

    /// A bot is waiting on you, or did not finish.
    private(set) var needsYou = false
    /// A bot finished something you have not looked at yet.
    private(set) var news = false

    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var lastPeek: [String: Date] = [:]

    /// Listens while the notch is connected, and stops when it is not.
    func sync() {
        if BotsLink.shared.linked { start() } else { stop() }
    }

    private func start() {
        guard work == nil else { return }
        work = Task { @MainActor [weak self] in
            var wait = 3
            while !Task.isCancelled {
                guard let key = await BotsLink.shared.key() else { break }
                do {
                    for try await alert in BotsAPI.alerts(key: key) {
                        wait = 3
                        self?.heard(alert)
                    }
                } catch is CancellationError {
                    break
                } catch BotsError.unauthorized {
                    // The key was deleted on the server: the link is checked, which forgets it here too.
                    await BotsLink.shared.refresh(force: true)
                    break
                } catch {
                    // The server is not up (Boro starts it when the window opens) or the Mac slept. Try again, less and less often.
                    wait = min(60, wait * 2)
                }
                guard !Task.isCancelled else { break }
                try? await Task.sleep(for: .seconds(wait))
            }
            self?.work = nil
        }
    }

    private func stop() {
        work?.cancel()
        work = nil
        needsYou = false
        news = false
    }

    /// You are looking at the bots now (the window came to the front).
    func seen() {
        needsYou = false
        news = false
    }

    private func heard(_ a: BotAlert) {
        // In the window you see it happen. A task handed over from the notch has its own card, which says it.
        if BotsWindowController.shared.isFront { return }
        let now = Date()
        if TaskCenter.shared.tasks.contains(where: { $0.bot == a.bot && ($0.live || now.timeIntervalSince($0.ended ?? .distantPast) < 12) }) { return }
        if a.needsYou { needsYou = true } else { news = true }
        if let last = lastPeek[a.bot], now.timeIntervalSince(last) < 3 { return }
        lastPeek[a.bot] = now
        let name = BotsLink.shared.bot(a.bot)?.name
        let title = a.title.isEmpty ? (name ?? "Your bot") : a.title
        let bot = a.bot
        BoroModel.shared.enqueue(Peek(symbol: a.needsYou ? "hand.raised.fill" : (a.kind == .failure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"),
                                      title: title, subtitle: a.body.isEmpty ? nil : a.body, tint: a.needsYou || a.kind == .failure ? .orange : .green,
                                      duration: a.needsYou ? 6 : 4, actionTitle: "Show",
                                      action: { MainActor.assumeIsolated { BotsFeature.openChat(bot) } }))
    }

    // Test builds only (debug channel).
    func debugHear(_ a: BotAlert) { if Env.isolated { heard(a) } }
}

// MARK: - Top row button

/// Opens the Bots window. Its dot says what waits there: orange (a bot needs you), green (a bot finished something).
struct BotsButton: View {
    let theme: Theme
    private let feed = BotsFeed.shared
    @State private var hover = false

    var body: some View {
        let dot: Color? = feed.needsYou ? .orange : (feed.news ? .green : nil)
        Button {
            BotsWindowController.shared.show()
        } label: {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(hover ? theme.primary : theme.secondary)
                .frame(width: 28, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.card.opacity(hover ? 1 : 0)))
                .overlay(alignment: .topTrailing) {
                    if let dot { Circle().fill(dot).frame(width: 6, height: 6).offset(x: -3, y: 3) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Bots: chat with your bots and set them up (⌃⌥B)")
        .accessibilityLabel("Bots")
    }
}

// MARK: - Your bots on the Tasks page

/// Who does the work: this Mac, or one of your bots. One click picks; the button at the end opens the Bots window.
struct BotsStrip: View {
    let theme: Theme
    private let center = TaskCenter.shared
    private let link = BotsLink.shared

    var body: some View {
        let chosen = BotTasks.target
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip(selected: chosen == nil, help: "This Mac does it, with Claude Code") { BotTasks.choose(nil) } label: {
                        Image(systemName: "laptopcomputer").font(.system(size: 10, weight: .medium))
                        Text("This Mac")
                    }
                    ForEach(link.bots) { b in
                        chip(selected: chosen?.id == b.id, help: "\(title(b)) does it") { BotTasks.choose(b) } label: {
                            BotFace(bot: b, theme: theme)
                            Text(verbatim: title(b))
                        }
                        .contextMenu { Button("Open Chat in Bots") { BotsFeature.openChat(b.id) } }
                    }
                    if !link.linked {
                        chip(selected: false, accent: true, help: "Your bots keep a memory, run routines and use the apps you connect") { BotsFeature.connect() } label: {
                            Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                            Text("Set up your bots")
                        }
                    } else if link.bots.isEmpty {
                        chip(selected: false, accent: true, help: link.problem ?? "Make your first bot in the Bots window") { BotsWindowController.shared.show() } label: {
                            Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                            Text(link.problem == nil ? "New bot" : "Open Bots")
                        }
                    }
                }
                .padding(.vertical, 1)
            }
            Button { BotsWindowController.shared.show() } label: {
                HStack(spacing: 3) {
                    Text("Bots")
                    Image(systemName: "arrow.up.forward").font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.secondary)
                .padding(.horizontal, 8).frame(height: 24)
                .background(Capsule().fill(theme.card))
                .contentShape(Capsule())
            }
            .buttonStyle(PressScaleStyle())
            .help("Open the Bots window (⌃⌥B)")
            .accessibilityLabel("Open the Bots window")
        }
        .frame(height: 26)
        .onAppear { Task { await link.refresh() } }
    }

    /// Two bots of one name are told apart by their Space.
    private func title(_ b: BotInfo) -> String {
        link.bots.filter { $0.name == b.name }.count > 1 && !b.space.isEmpty ? "\(b.name) (\(b.space))" : b.name
    }

    private func chip<L: View>(selected: Bool, accent: Bool = false, help: String, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) {
            HStack(spacing: 4) { label() }
                .font(.system(size: 11, weight: .medium)).lineLimit(1)
                .foregroundStyle(selected || accent ? theme.primary : theme.secondary)
                .padding(.leading, 6).padding(.trailing, 9).frame(height: 24)
                .background(Capsule().fill(selected ? theme.accent.opacity(theme.dark ? 0.26 : 0.16) : theme.card))
                .overlay(Capsule().strokeBorder(selected || accent ? theme.accent.opacity(selected ? 0.7 : 0.45) : Color.clear, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .help(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
