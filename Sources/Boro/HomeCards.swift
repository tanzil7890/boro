import AppKit
import SwiftUI

// MARK: feat/extras - more cards for Home: this Mac, recent copies, a note, screen time.
// They start hidden (also for people updating), so Home only changes when somebody adds one.

extension CardKind {
    /// Cards added after the first release. A saved layout that has never heard of them keeps them hidden.
    static let addedLater: [CardKind] = [.system, .clips, .note, .screenTime]

    /// The hidden cards for a saved layout: what was hidden before, plus every newer card it does not list.
    static func hidden(saved: [CardKind], savedOrder: [CardKind]) -> [CardKind] {
        saved + addedLater.filter { !savedOrder.contains($0) && !saved.contains($0) }
    }
}

/// Lets the row of cards scroll sideways once the newer cards would squeeze everything too narrow.
/// With only the original cards the row is laid out exactly as before.
struct CardScroll<Content: View>: View {
    let on: Bool
    /// Cut the cards off at the row's edges while they scroll (they may run under the boro's own
    /// edge, but not over a neighbour such as the character).
    var clip = false
    @ViewBuilder let content: () -> Content

    static func unit(_ fitting: CGFloat, cards: [CardKind]) -> CGFloat {
        cards.contains { CardKind.addedLater.contains($0) } ? max(fitting, 124) : fitting
    }

    var body: some View {
        if on {
            ScrollView(.horizontal, showsIndicators: false) { content() }.scrollClipDisabled(!clip)
        } else {
            content()
        }
    }
}

/// Title row shared by the newer cards.
private struct CardHeader: View {
    let theme: Theme
    let symbol: String
    let title: String
    var trailing = ""

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.accent)
            Text(L(title)).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary).lineLimit(1)
            Spacer(minLength: 0)
            if !trailing.isEmpty { Text(L(trailing)).font(.system(size: 9.5, weight: .medium)).foregroundStyle(theme.tertiary).lineLimit(1) }
        }
    }
}

private struct CardMessage: View {
    let theme: Theme
    let text: String

    var body: some View {
        Text(L(text)).font(.system(size: 11)).foregroundStyle(theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - CPU, memory and disk

struct SystemCard: View {
    let theme: Theme
    private let mon = SystemMonitor.shared
    private let settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardHeader(theme: theme, symbol: "gauge.with.dots.needle.50percent", title: "This Mac")
            if settings.prefs.systemMonitor {
                Spacer(minLength: 0)
                ring("CPU", mon.cpu, theme.accent)
                ring("Memory", mon.memory, .purple)
                ring("Disk", mon.diskTotalGB > 0 ? 1 - mon.diskFreeGB / mon.diskTotalGB : 0, .orange)
                Spacer(minLength: 0)
            } else {
                CardMessage(theme: theme, text: "System monitor is off in Settings.")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            SystemPageState.shared.tab = .monitor
            withAnimation(BoroModel.openSpring) { BoroModel.shared.page = .system }
        }
        .help("CPU, memory and disk in use. Click for details.")
        .onAppear { mon.setVisible(true) }
        .onDisappear { mon.setVisible(false) }
    }

    private func ring(_ name: String, _ value: Double, _ tint: Color) -> some View {
        let v = min(max(value, 0), 1)
        return HStack(spacing: 7) {
            ZStack {
                Circle().stroke(theme.card.opacity(1.6), lineWidth: 3.5)
                Circle().trim(from: 0, to: v).stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            .frame(width: 20, height: 20)
            Text(L(name)).font(.system(size: 11)).foregroundStyle(theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text("\(Int((v * 100).rounded()))%").font(.system(size: 11.5, weight: .semibold).monospacedDigit()).foregroundStyle(theme.primary)
        }
        .animation(.easeOut(duration: 0.4), value: v)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Recent copies

struct ClipsCard: View {
    let theme: Theme
    private let clips = ClipboardStore.shared
    private let settings = AppSettings.shared
    @State private var copied: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            CardHeader(theme: theme, symbol: "doc.on.clipboard", title: "Copied", trailing: settings.prefs.clipboardPaused ? "Paused" : "")
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(BoroModel.openSpring) { BoroModel.shared.page = .clipboard } }
                .help("Open the clipboard")
            if clips.history.isEmpty {
                CardMessage(theme: theme, text: settings.prefs.clipboardPaused ? "Clipboard history is paused." : "Copy something and it shows up here.")
            } else {
                ForEach(clips.history.prefix(4)) { item in row(item) }
                Spacer(minLength: 0)
            }
        }
    }

    private func row(_ item: ClipItem) -> some View {
        Button {
            clips.copy(item)
            Feedback.sound("Tink")
            copied = item.id
            Task { try? await Task.sleep(for: .seconds(1.2)); if copied == item.id { copied = nil } }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: copied == item.id ? "checkmark" : item.symbol).font(.system(size: 9, weight: .medium))
                    .foregroundStyle(copied == item.id ? Color.green : theme.tertiary).frame(width: 12)
                Text(item.displayTitle).font(.system(size: 11)).foregroundStyle(theme.primary.opacity(0.85)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .frame(height: 17).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copy again")
    }
}

// MARK: - The top note

struct NoteCard: View {
    let theme: Theme
    private let store = NotesStore.shared

    var body: some View {
        let note = store.notes.first { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        VStack(alignment: .leading, spacing: 5) {
            CardHeader(theme: theme, symbol: note?.pinned == true ? "pin.fill" : "note.text", title: "Note", trailing: note.map(Self.progress) ?? "")
                .contentShape(Rectangle())
                .onTapGesture { open(note) }
            if let note {
                if note.checklist { checklist(note) } else {
                    Text(String(note.text.prefix(400))).font(.system(size: 11)).foregroundStyle(theme.primary.opacity(0.85))
                        .lineLimit(6).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .contentShape(Rectangle())
                        .onTapGesture { open(note) }
                }
            } else {
                CardMessage(theme: theme, text: "Your newest note shows up here. Click to write one.")
                    .contentShape(Rectangle())
                    .onTapGesture { open(nil) }
            }
        }
        .onAppear { store.loadIfNeeded() }
    }

    static func progress(_ note: QuickNote) -> String {
        guard note.checklist else { return "" }
        let lines = ChecklistLine.parse(note.text).filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        return lines.isEmpty ? "" : "\(lines.filter(\.done).count) of \(lines.count)"
    }

    private func checklist(_ note: QuickNote) -> some View {
        // Ticking works on the position in the whole list, so the lines here keep it.
        let lines = Array(ChecklistLine.parse(note.text).enumerated())
        let open = lines.filter { !$0.element.done && !$0.element.text.trimmingCharacters(in: .whitespaces).isEmpty }
        return VStack(alignment: .leading, spacing: 3) {
            if open.isEmpty { CardMessage(theme: theme, text: "All done.") }
            ForEach(open.prefix(5), id: \.offset) { i, line in
                Button { withAnimation(.easeOut(duration: 0.2)) { Self.tick(note.id, line: i) } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "circle").font(.system(size: 10)).foregroundStyle(theme.tertiary)
                        Text(line.text).font(.system(size: 11)).foregroundStyle(theme.primary.opacity(0.85)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 17).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Tick off")
            }
            Spacer(minLength: 0)
        }
    }

    static func tick(_ id: UUID, line: Int) {
        guard let n = NotesStore.shared.notes.first(where: { $0.id == id }) else { return }
        var lines = ChecklistLine.parse(n.text)
        guard lines.indices.contains(line) else { return }
        lines[line].done = true
        NotesStore.shared.edit(id, ChecklistLine.text(lines))
    }

    private func open(_ note: QuickNote?) {
        if let note { store.selected = note.id }
        ToolsModel.shared.open(.notes)
    }
}

// MARK: - Screen time today

struct ScreenTimeCard: View {
    let theme: Theme
    private let st = ScreenTime.shared
    private let settings = AppSettings.shared

    /// "2:20", so the app names keep some room.
    static func compact(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        return m < 60 ? "\(m) min" : String(format: "%d:%02d", m / 60, m % 60)
    }

    var body: some View {
        let day = st.log.days.first { $0.day == ScreenLog.key(Date()) }
        let apps = (day?.apps ?? [:]).sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        VStack(alignment: .leading, spacing: 4) {
            CardHeader(theme: theme, symbol: "hourglass", title: "Screen time", trailing: settings.prefs.extras.screenTime ? "" : "Off")
            if settings.prefs.extras.screenTime {
                Text(ScreenTime.short(day?.total ?? 0)).font(.system(size: 22, weight: .light)).foregroundStyle(theme.primary)
                    .lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
                ForEach(apps.prefix(3), id: \.key) { id, secs in
                    HStack(spacing: 5) {
                        Image(nsImage: AppIcons.icon(id)).resizable().frame(width: 14, height: 14)
                        Text(st.log.names[id] ?? id).font(.system(size: 11)).foregroundStyle(theme.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(Self.compact(secs)).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(theme.primary.opacity(0.85)).lineLimit(1).fixedSize()
                    }
                }
                Spacer(minLength: 0)
            } else {
                CardMessage(theme: theme, text: "Counts how long each app is in front. Click to turn it on.")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { ToolsModel.shared.open(.screentime) }
        .help("Screen time today. Click for the week.")
        .onAppear { st.loadIfNeeded(); if settings.prefs.extras.screenTime { st.count() } }
    }
}
