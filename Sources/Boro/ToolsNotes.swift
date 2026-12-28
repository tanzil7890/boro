import AppKit
import SwiftUI
import Observation

// MARK: feat/productivity - Quick notes (local only, autosaved, owner-only file)

struct QuickNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var text = ""
    var updated = Date()
    // MARK: feat/extras
    var pinned = false
    var checklist = false

    init() {}
    init(from decoder: Decoder) throws {   // a note from an older version has no pin or checklist
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        text = try c.decode(String.self, forKey: .text)
        updated = (try? c.decodeIfPresent(Date.self, forKey: .updated)) ?? Date()
        pinned = (try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? false
        checklist = (try? c.decodeIfPresent(Bool.self, forKey: .checklist)) ?? false
    }

    var title: String {
        let first = checklist ? ChecklistLine.parse(text).first?.text ?? "" : text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return first.isEmpty ? "New note" : String(first.prefix(40))
    }
}

@Observable @MainActor
final class NotesStore {
    static let shared = NotesStore()
    var notes: [QuickNote] = []
    var selected: UUID?
    private(set) var lastSaved: Date?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var loaded = false

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        notes = ToolsStore.read([QuickNote].self, "notes.json") ?? []
        sort()
        selected = notes.first?.id
    }

    // MARK: feat/extras - pinned notes stay on top
    private func sort() { notes.sort { $0.pinned == $1.pinned ? $0.updated > $1.updated : $0.pinned } }

    func togglePin(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].pinned.toggle()
        withAnimation(.easeOut(duration: 0.2)) { sort() }
        scheduleSave()
    }

    func toggleChecklist(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].checklist.toggle()
        if notes[i].checklist { notes[i].text = ChecklistLine.text(ChecklistLine.parse(notes[i].text)) }
        notes[i].updated = Date()
        scheduleSave()
    }

    func add() {
        let n = QuickNote()
        notes.insert(n, at: notes.firstIndex { !$0.pinned } ?? notes.count)
        selected = n.id
        scheduleSave()
    }

    func delete(_ id: UUID) {
        notes.removeAll { $0.id == id }
        if selected == id { selected = notes.first?.id }
        scheduleSave()
    }

    func edit(_ id: UUID, _ text: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }), notes[i].text != text else { return }
        notes[i].text = text
        notes[i].updated = Date()
        scheduleSave()
    }

    /// Debounced autosave: writes 0.6 s after the last keystroke, off the main thread.
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        guard let d = try? JSONEncoder().encode(notes) else { return }
        ToolsStore.write(d, to: ToolsStore.url("notes.json"))
        lastSaved = Date()
    }
}

struct NotesView: View {
    let theme: Theme
    private let store = NotesStore.shared
    @FocusState private var editorFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 6) {
                Button { store.add(); editorFocused = true } label: {
                    Label("New note", systemImage: "plus").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.onAccent).frame(maxWidth: .infinity).frame(height: 26)
                        .background(Capsule().fill(theme.accent))
                }.buttonStyle(PressScaleStyle())
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(store.notes) { n in
                            Button { store.selected = n.id; editorFocused = true } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 4) {
                                        if n.pinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(theme.accent).accessibilityLabel("Pinned") }
                                        Text(n.title).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.primary).lineLimit(1)
                                    }
                                    Text([ChecklistLine.progress(n.text), n.updated.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 9)).foregroundStyle(theme.tertiary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8).frame(height: 36)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(store.selected == n.id ? theme.accent.opacity(0.22) : theme.card))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(n.pinned ? "Unpin" : "Pin to top") { store.togglePin(n.id) }
                                Button("Delete", role: .destructive) { store.delete(n.id) }
                            }
                        }
                    }
                }
            }
            .frame(width: 170)

            VStack(alignment: .leading, spacing: 6) {
                if let id = store.selected, let i = store.notes.firstIndex(where: { $0.id == id }) {
                    if store.notes[i].checklist { ChecklistEditor(theme: theme, id: id).id(id) } else {
                    TextEditor(text: Binding(get: { store.notes.indices.contains(i) ? store.notes[i].text : "" }, set: { store.edit(id, $0) }))
                        .font(.system(size: 12)).foregroundStyle(theme.primary)
                        .scrollContentBackground(.hidden)
                        .focused($editorFocused)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(editorFocused ? theme.accent.opacity(0.7) : .clear, lineWidth: 1.2))
                    }
                    HStack {
                        Text(store.lastSaved.map { "Saved \($0.formatted(date: .omitted, time: .shortened)) · stored only on this Mac" } ?? "Autosaves as you type · stored only on this Mac")
                            .font(.system(size: 9)).foregroundStyle(theme.tertiary)
                        Spacer()
                        noteButton(store.notes[i].checklist ? "checklist.checked" : "checklist", "Checklist", store.notes[i].checklist) { store.toggleChecklist(id) }
                        noteButton(store.notes[i].pinned ? "pin.fill" : "pin", store.notes[i].pinned ? "Unpin" : "Pin to top", store.notes[i].pinned) { store.togglePin(id) }
                        Button { store.delete(id) } label: { Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(theme.secondary) }
                            .buttonStyle(.plain).help("Delete note")
                    }
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "note.text").font(.system(size: 22)).foregroundStyle(theme.tertiary)
                        Text("No notes yet. Press New note.").font(.system(size: 11)).foregroundStyle(theme.tertiary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { store.loadIfNeeded() }
        .onDisappear { store.saveNow() }
    }

    private func noteButton(_ symbol: String, _ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(on ? theme.accent : theme.secondary).frame(width: 20) }
            .buttonStyle(.plain).help(L(title)).accessibilityLabel(L(title))
    }
}
