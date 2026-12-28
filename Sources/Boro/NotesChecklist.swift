import SwiftUI

// MARK: feat/extras - a note shown as a checklist. The note stays plain text ("- [ ] milk", "- [x] bread"),
// so it can be copied anywhere and an older Boro still shows it.

struct ChecklistLine: Equatable {
    var text: String
    var done = false

    static func parse(_ note: String) -> [ChecklistLine] {
        note.split(separator: "\n", omittingEmptySubsequences: true).compactMap { raw in
            // Spaces at the end stay: they are there while somebody is typing the next word.
            let line = String(raw.drop { $0 == " " || $0 == "\t" })
            guard !line.isEmpty else { return nil }
            for (mark, done) in [("- [ ]", false), ("- [x]", true), ("- [X]", true)] where line.hasPrefix(mark) {
                let rest = line.dropFirst(mark.count)
                return ChecklistLine(text: String(rest.hasPrefix(" ") ? rest.dropFirst() : rest), done: done)
            }
            return ChecklistLine(text: line)
        }
    }

    static func text(_ lines: [ChecklistLine]) -> String {
        lines.map { "- [\($0.done ? "x" : " ")] \($0.text)" }.joined(separator: "\n")
    }

    /// "2 of 5", or nil when a note has no checkboxes.
    static func progress(_ note: String) -> String? {
        guard note.contains("- [") else { return nil }
        let marked = note.split(separator: "\n").filter { l in ["- [ ]", "- [x]", "- [X]"].contains { l.trimmingCharacters(in: .whitespaces).hasPrefix($0) } }
        return marked.isEmpty ? nil : "\(parse(note).filter(\.done).count) of \(parse(note).count)"
    }
}

struct ChecklistEditor: View {
    let theme: Theme
    let id: UUID
    private let store = NotesStore.shared
    @State private var newItem = ""
    @FocusState private var adding: Bool

    private var note: String { store.notes.first { $0.id == id }?.text ?? "" }

    var body: some View {
        let lines = ChecklistLine.parse(note)
        VStack(spacing: 4) {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                        HStack(spacing: 8) {
                            Button { change(i) { $0.done.toggle() } } label: {
                                Image(systemName: l.done ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).foregroundStyle(l.done ? theme.accent : theme.secondary)
                            }
                            .buttonStyle(PressScaleStyle()).accessibilityLabel(l.done ? "Untick \(l.text)" : "Tick \(l.text)")
                            TextField("Item", text: Binding(get: { l.text }, set: { t in change(i) { $0.text = t.replacingOccurrences(of: "\n", with: " ") } }))
                                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(l.done ? theme.tertiary : theme.primary)
                                .strikethrough(l.done, color: theme.tertiary)
                            Button { remove(i) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(theme.tertiary) }
                                .buttonStyle(.plain).help("Remove").accessibilityLabel("Remove \(l.text)")
                        }
                        .padding(.horizontal, 8).frame(height: 26)
                    }
                }
            }
            ToolField(theme: theme, placeholder: "Add an item and press Return", text: $newItem, symbol: "plus.circle", focus: $adding) {
                let t = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { return }
                store.edit(id, ChecklistLine.text(ChecklistLine.parse(note) + [ChecklistLine(text: t)]))
                newItem = ""
                adding = true
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.card))
        .onAppear { adding = true }
    }

    private func change(_ i: Int, _ edit: (inout ChecklistLine) -> Void) {
        var lines = ChecklistLine.parse(note)
        guard lines.indices.contains(i) else { return }
        edit(&lines[i])
        // An item emptied while typing keeps its place until it is removed.
        if lines[i].text.isEmpty { lines[i].text = " " }
        store.edit(id, ChecklistLine.text(lines))
    }

    private func remove(_ i: Int) {
        var lines = ChecklistLine.parse(note)
        guard lines.indices.contains(i) else { return }
        lines.remove(at: i)
        store.edit(id, ChecklistLine.text(lines))
    }
}
