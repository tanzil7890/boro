import AppKit
import SwiftUI
import Observation

// MARK: feat/extras - more than one Shelf. Items carry the id of their shelf; without one they are on the
// first Shelf, so an existing Shelf looks and works exactly as before. An older Boro simply shows them all.

struct NamedShelf: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
}

@Observable @MainActor
final class Shelves {
    static let shared = Shelves()
    static let mainName = "Shelf"
    static let limit = 12
    private(set) var list: [NamedShelf] = []
    /// The shelf on screen, where new things land. nil = the first one.
    var current: UUID?
    /// The shelf being named right now.
    var naming: UUID?

    private init() { list = ToolsStore.read([NamedShelf].self, "shelves.json") ?? [] }

    var currentName: String { list.first { $0.id == current }?.name ?? Self.mainName }
    /// Items of a shelf that no longer exists show on the first one, never nowhere.
    func holds(_ shelf: UUID?, _ item: ShelfItem) -> Bool {
        let home = list.contains { $0.id == item.shelf } ? item.shelf : nil
        return home == shelf
    }

    func add() {
        guard list.count < Self.limit else { return }
        let taken = Set(list.map(\.name))
        let name = (2...99).map { "Shelf \($0)" }.first { !taken.contains($0) } ?? "Shelf"
        let s = NamedShelf(name: name)
        list.append(s)
        current = s.id
        save()
        startNaming(s.id)
    }

    func startNaming(_ id: UUID) {
        naming = id
        // The panel never takes the keyboard by itself on this page.
        NSApp.windows.first { $0 is BoroPanel }?.makeKey()
    }

    func rename(_ id: UUID, _ name: String) {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        if let i = list.firstIndex(where: { $0.id == id }), !n.isEmpty { list[i].name = n; save() }
        naming = nil
    }

    /// The items move to the first Shelf; nothing is lost.
    func delete(_ id: UUID) {
        ShelfStore.shared.moveAll(from: id, to: nil)
        list.removeAll { $0.id == id }
        if current == id { current = nil }
        save()
    }

    private func save() { if let d = try? JSONEncoder().encode(list) { ToolsStore.write(d, to: ToolsStore.url("shelves.json")) } }
}

/// The shelf's name in the header: a menu to switch, add, rename and delete shelves.
struct ShelfSwitcher: View {
    let theme: Theme
    private let shelves = Shelves.shared
    private let store = ShelfStore.shared
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        if let id = shelves.naming {
            TextField("Name", text: $name).textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
                .focused($focused).frame(width: 110).padding(.horizontal, 8).frame(height: 24)
                .background(Capsule().fill(theme.card)).overlay(Capsule().strokeBorder(theme.accent.opacity(0.8), lineWidth: 1.2))
                .onAppear { name = shelves.currentName; focused = true }
                .onSubmit { shelves.rename(id, name) }
                .onDisappear { if shelves.naming == id { shelves.rename(id, name) } }
        } else {
            Menu {
                item(Shelves.mainName, nil)
                ForEach(shelves.list) { s in item(s.name, s.id) }
                Divider()
                Button("New Shelf") { shelves.add() }.disabled(shelves.list.count >= Shelves.limit)
                if let c = shelves.current {
                    Button("Rename “\(shelves.currentName)”") { shelves.startNaming(c) }
                    Button("Delete “\(shelves.currentName)” (items move to Shelf)") { shelves.delete(c) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(shelves.currentName).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(theme.tertiary)
                }
                .foregroundStyle(theme.primary).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Switch, add or rename shelves")
        }
    }

    private func item(_ name: String, _ id: UUID?) -> some View {
        let n = store.items(on: id).count
        return Button { withAnimation(BoroModel.openSpring) { shelves.current = id } } label: {
            if shelves.current == id { Label("\(name) (\(n))", systemImage: "checkmark") } else { Text("\(name) (\(n))") }
        }
    }
}
