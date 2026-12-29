import AppKit
import SwiftUI

struct ClipboardView: View {
    let theme: Theme
    private let store = ClipboardStore.shared
    @State private var query = ""
    @State private var composing = false
    @State private var newTitle = ""
    @State private var newText = ""
    @State private var renaming: UUID?
    @State private var renameText = ""
    @State private var confirmClear = false
    @FocusState private var searchFocused: Bool

    private func matches(_ i: ClipItem) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        return i.displayTitle.lowercased().contains(q) || (i.text?.lowercased().contains(q) ?? false)
            || (i.paths ?? []).contains { $0.lowercased().contains(q) } || (i.sourceApp?.lowercased().contains(q) ?? false)
    }

    /// The item in the card: the one the pointer was on last, else the newest.
    @State private var pickedID: UUID?

    // feat/ink: two sides. What you copied is a list on the left; the card on the right shows the one
    // under the pointer in full, with what you can do with it. A click on a line still pastes it at
    // once, and the number keys still paste the first nine, so nothing takes more clicks than before.
    var body: some View {
        let saved = store.saved.filter(matches)
        let history = store.history.filter(matches)
        let all = saved + history
        let now = all.first { $0.id == pickedID } ?? all.first
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                InkField(theme: theme, placeholder: "Search clipboard", text: $query, height: 30, focus: $searchFocused)
                if AppSettings.shared.prefs.clipboardPaused {
                    Label("Paused", systemImage: "pause.circle").font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                }
                InkGhost(theme: theme, title: composing ? "Cancel" : "New Snippet", symbol: composing ? "xmark" : "square.and.pencil") {
                    withAnimation(BoroModel.openSpring) { composing.toggle(); newTitle = ""; newText = "" }
                }
                InkGhost(theme: theme, title: confirmClear ? "Clear all history?" : "Clear History", symbol: "trash", tint: confirmClear ? .red : nil) {
                    if confirmClear {
                        withAnimation(BoroModel.openSpring) { store.clearHistory() }
                        confirmClear = false
                    } else {
                        confirmClear = true
                        Task { try? await Task.sleep(for: .seconds(3)); confirmClear = false }
                    }
                }
                .disabled(store.history.isEmpty)
                .opacity(store.history.isEmpty ? 0.4 : 1)
            }

            HStack(alignment: .top, spacing: 10) {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if !saved.isEmpty {
                            header("Saved", count: saved.count)
                            ForEach(saved) { line($0, saved: true, now: now) }
                        }
                        header("History", count: history.count)
                        if history.isEmpty {
                            Text(query.isEmpty ? "Things you copy appear here. Passwords and concealed items are never stored." : "No matches")
                                .font(.system(size: 11)).foregroundStyle(theme.ink3)
                                .padding(.vertical, 8).padding(.horizontal, 9)
                        }
                        ForEach(history) { line($0, saved: false, now: now) }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.never)
                .frame(width: 232)

                InkCard(theme: theme, pad: 12) {
                    if composing {
                        composer
                    } else if let item = now {
                        ClipDetail(item: item, saved: saved.contains { $0.id == item.id }, theme: theme,
                                   renaming: renaming == item.id, renameText: $renameText,
                                   onRenameStart: { renaming = item.id; renameText = item.title ?? item.preview },
                                   onRenameCommit: { store.rename(item, to: renameText); renaming = nil })
                    }
                }
            }
        }
        .onAppear {
            if BoroModel.shared.openedByHotkey { searchFocused = true }
            ClipQuickPaste.shared.attach() // MARK: feat/system-media
        }
        .onDisappear { ClipQuickPaste.shared.detach() } // MARK: feat/system-media
        .onChange(of: query, initial: true) { _, q in ClipQuickPaste.shared.query = q } // MARK: feat/system-media
    }

    private func line(_ item: ClipItem, saved: Bool, now: ClipItem?) -> some View {
        ClipRow(item: item, saved: saved, theme: theme, selected: item.id == now?.id) { pickedID = item.id }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Name (optional)", text: $newTitle)
                .textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
            TextField("Snippet text", text: $newText, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.primary)
                .lineLimit(2...5)
            HStack {
                Spacer()
                InkButton(theme: theme, title: "Save Snippet") {
                    store.addSnippet(title: newTitle, text: newText)
                    withAnimation(BoroModel.openSpring) { composing = false }
                }
                .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func header(_ t: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(L(t)).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.ink2)
            Text("\(count)").font(.system(size: 11).monospacedDigit()).foregroundStyle(theme.ink3)
        }
        .padding(.top, 4).padding(.bottom, 2).padding(.horizontal, 9)
    }
}

/// One line in the list: what it is, its first words, and the number key that pastes it.
struct ClipRow: View {
    let item: ClipItem
    let saved: Bool
    let theme: Theme
    let selected: Bool
    /// The pointer came to this line: the card shows it.
    let pick: () -> Void
    private let store = ClipboardStore.shared

    var body: some View {
        HStack(spacing: 8) {
            ClipGlyph(item: item, theme: theme, size: 20, lit: selected)
            Text(item.displayTitle).font(.system(size: 12.5, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? theme.ink : theme.ink2).lineLimit(1)
            Spacer(minLength: 4)
            ClipNumberBadge(item: item, theme: theme) // MARK: feat/system-media
        }
        .padding(.horizontal, 9).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? theme.select : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { store.use(item) }
        .contextMenu { ClipExtrasMenu(item: item) } // MARK: feat/system-media
        .onHover { if $0 { pick() } }
        .help(item.kind == .files ? (item.paths ?? []).joined(separator: "\n") : "Click to copy")
    }
}

/// The small picture of a copy: its thumbnail, its colour, or the sign for its kind.
struct ClipGlyph: View {
    let item: ClipItem
    let theme: Theme
    var size: CGFloat = 20
    var lit = false

    var body: some View {
        Group {
            if let t = ClipboardStore.shared.thumbnail(for: item) {
                Image(nsImage: t).resizable().aspectRatio(contentMode: .fill)
            } else if AppSettings.shared.prefs.clipExtras, item.kind == .text, let c = ClipTools.color(from: item.text ?? "") { // MARK: feat/system-media
                ClipSwatch(color: c)
            } else {
                Image(systemName: item.symbol).font(.system(size: size * 0.58)).foregroundStyle(lit ? theme.ink : theme.ink2)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
    }
}

/// The card on the right: the copy in full, then what you can do with it. The white button is the
/// same thing a click on its line does.
struct ClipDetail: View {
    let item: ClipItem
    let saved: Bool
    let theme: Theme
    let renaming: Bool
    @Binding var renameText: String
    let onRenameStart: () -> Void
    let onRenameCommit: () -> Void
    private let store = ClipboardStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: item.symbol).font(.system(size: 11)).foregroundStyle(theme.ink3)
                Text(meta).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.ink3).lineLimit(1)
            }
            if renaming {
                TextField("Name", text: $renameText, onCommit: onRenameCommit)
                    .textFieldStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.ink)
                    .padding(.top, 8)
            } else if saved, let t = item.title, !t.isEmpty {
                Text(verbatim: t).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1).padding(.top, 8)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 10)
            InkHair(theme: theme).padding(.vertical, 8)
            HStack(spacing: 6) {
                // Paste where the setting and macOS allow it; otherwise it is copied, and says so.
                InkButton(theme: theme, title: AppSettings.shared.prefs.pasteAfterCopy && !Env.noPermissions && AXIsProcessTrusted() ? "Paste" : "Copy") { store.use(item) }
                    .padding(.trailing, 6)
                if saved {
                    action(renaming ? "checkmark" : "pencil", renaming ? "Done" : "Rename") { renaming ? onRenameCommit() : onRenameStart() }
                    action("chevron.up", "Move up") { withAnimation(BoroModel.openSpring) { store.moveSaved(item, by: -1) } }
                    action("chevron.down", "Move down") { withAnimation(BoroModel.openSpring) { store.moveSaved(item, by: 1) } }
                } else {
                    action("pin", "Save permanently") { withAnimation(BoroModel.openSpring) { store.save(item) } }
                }
                ClipExtrasActions(item: item, theme: theme) // MARK: feat/system-media
                action("sparkles", "Hand it to Boro as a task") {
                    store.copy(item)
                    TaskCenter.shared.attachClipboard()
                    TaskCenter.shared.openPage()
                }
                Spacer(minLength: 0)
                action("trash", "Delete") { withAnimation(BoroModel.openSpring) { store.delete(item) } }
            }
        }
        .contextMenu { ClipExtrasMenu(item: item) } // MARK: feat/system-media
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            if let img = store.image(for: item) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        case .files:
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(item.paths ?? [], id: \.self) { path in
                        HStack(spacing: 8) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: (path as NSString).lastPathComponent).font(.system(size: 12.5)).foregroundStyle(theme.ink).lineLimit(1)
                                Text(verbatim: ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                                    .font(.system(size: 10.5)).foregroundStyle(theme.ink3).lineLimit(1).truncationMode(.head)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        case .text, .link:
            ScrollView(.vertical) {
                Text(verbatim: item.text ?? "").font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.ink)
                    .lineSpacing(3).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
    }

    private var meta: String {
        let age = -item.date.timeIntervalSinceNow
        let rel: String
        if age < 60 { rel = "now" }
        else if age < 3600 { rel = "\(Int(age / 60))m" }
        else if age < 86400 { rel = "\(Int(age / 3600))h" }
        else { rel = item.date.formatted(.dateTime.day().month(.abbreviated)) }
        if saved { return L("Saved") }
        if let s = item.sourceApp { return "\(s) · \(rel)" }
        return rel
    }

    private func action(_ symbol: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.ink2)
                .frame(width: 26, height: 26).background(Circle().fill(theme.select))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .help(L(help))
        .accessibilityLabel(L(help))
    }
}
