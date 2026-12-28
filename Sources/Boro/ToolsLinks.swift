import AppKit
import SwiftUI
import Observation

// MARK: feat/extras - Saved links, shown above the search engines in the Search tool.
// Stored in Application Support/Boro/Tools/links.json (0600). The pasteboard is read only when
// you press "Save copied link".

struct SavedLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var url: String
}

@Observable @MainActor
final class LinksStore {
    static let shared = LinksStore()
    private(set) var links: [SavedLink] = []
    @ObservationIgnored private var loaded = false

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        links = ToolsStore.read(LenientList<SavedLink>.self, "links.json")?.items ?? []
    }

    /// A web address in `text`, or nil. Only http and https, so a saved link can never run anything.
    static func webURL(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count < 4096, !t.contains(where: \.isWhitespace) else { return nil }
        let full = t.contains("://") ? t : "https://" + t
        guard let u = URL(string: full), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = u.host(), host.contains(".") || host == "localhost" else { return nil }
        return u
    }

    static func title(for u: URL) -> String {
        var host = u.host() ?? u.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let parts = u.pathComponents.filter { $0 != "/" }
        guard let last = parts.last else { return host }
        return parts.count > 1 ? "\(host)/…/\(last)" : "\(host)/\(last)"
    }

    enum AddResult { case added, duplicate, notALink }

    @discardableResult
    func add(_ text: String) -> AddResult {
        loadIfNeeded()
        guard let u = Self.webURL(text) else { return .notALink }
        if links.contains(where: { $0.url == u.absoluteString }) { return .duplicate }
        links.insert(SavedLink(title: Self.title(for: u), url: u.absoluteString), at: 0)
        save()
        return .added
    }

    func addFromPasteboard() -> AddResult { add(Env.pasteboard.string(forType: .string) ?? "") }

    func remove(_ l: SavedLink) { links.removeAll { $0.id == l.id }; save() }

    func rename(_ l: SavedLink, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = links.firstIndex(where: { $0.id == l.id }) else { return }
        links[i].title = t
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(links) { ToolsStore.write(d, to: ToolsStore.url("links.json")) }
    }
}

struct LinksRow: View {
    let theme: Theme
    private let store = LinksStore.shared
    @State private var note = ""
    @State private var renaming: SavedLink?
    @State private var newTitle = ""

    var body: some View {
        HStack(spacing: 6) {
            if let r = renaming {
                ToolField(theme: theme, placeholder: "Link name", text: $newTitle, symbol: "pencil") { finishRename(r) }
                ToolPill(theme: theme, title: "Save", prominent: true) { finishRename(r) }
                ToolPill(theme: theme, title: "Cancel") { renaming = nil }
            } else {
                ToolPill(theme: theme, title: note.isEmpty ? "Save copied link" : note, symbol: "link.badge.plus") { saveCopied() }
                    .help("Saves the web address you copied last")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if store.links.isEmpty {
                            Text("Copy a web address, then save it here.").font(.system(size: 11)).foregroundStyle(theme.tertiary)
                        }
                        ForEach(store.links) { l in
                            ToolPill(theme: theme, title: l.title, symbol: "globe", verbatim: true) { open(l) }
                                .help(l.url)
                                .contextMenu {
                                    Button("Open") { open(l) }
                                    Button("Copy") { Env.pasteboard.clearContents(); Env.pasteboard.setString(l.url, forType: .string) }
                                    Button("Rename…") { newTitle = l.title; renaming = l }
                                    Divider()
                                    Button("Remove", role: .destructive) { withAnimation { store.remove(l) } }
                                }
                        }
                    }
                }
            }
        }
        .frame(height: 28)
        .onAppear { store.loadIfNeeded() }
    }

    private func open(_ l: SavedLink) {
        guard let u = LinksStore.webURL(l.url) else { return }
        NSWorkspace.shared.open(u)
        BoroModel.shared.setExpanded(false)
    }

    private func finishRename(_ l: SavedLink) { store.rename(l, to: newTitle); renaming = nil }

    private func saveCopied() {
        switch withAnimation(.easeOut(duration: 0.15), { store.addFromPasteboard() }) {
        case .added: note = "Saved"
        case .duplicate: note = "Already saved"
        case .notALink: note = "No web address copied"
        }
        Task { try? await Task.sleep(for: .seconds(1.6)); note = "" }
    }
}
