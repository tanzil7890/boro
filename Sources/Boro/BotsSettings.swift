// MARK: feat/bots
// Settings › Bots: where the server is, whether it answers, and the notch's link to your bots.

import AppKit
import SwiftUI

struct BotsSettingsSection: View {
    private let server = BotsServer.shared
    private let link = BotsLink.shared
    @State private var address = BotsConfig.origin
    @State private var addressNote = ""
    @State private var folderPath = BotsServer.shared.folder?.path ?? ""
    @State private var confirmUnlink = false
    @State private var startsWithBoro = !Env.defaults.bool(forKey: BotsConfig.waitForWindowKey)

    var body: some View {
        Section("Bots") {
            Text("Your bots work on Boro's server: they keep their memory there, run their routines and use the apps you connect. The Bots window is where you chat with them and set them up. The notch hands them tasks.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            LabeledContent("Server") {
                HStack(spacing: 6) {
                    Circle().fill(server.state == .up ? Color.green : (server.state == .starting ? Color.yellow : Color.secondary)).frame(width: 8, height: 8)
                    Text(statusText)
                }
            }
            HStack {
                Button("Open Bots") { BotsWindowController.shared.show() }
                Button("Models…") { BotsWindowController.shared.show(path: "/app?settings=models") }
                Button("Bot Settings…") { BotsWindowController.shared.show(path: "/app?settings=general") }
            }
            Text("Models, connected apps and each bot's own settings are in the Bots window. ⌃⌥B opens it from anywhere.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Server address") {
            HStack {
                TextField("Address", text: $address, prompt: Text(verbatim: BotsConfig.fallback))
                    .onSubmit(saveAddress)
                Button("Set", action: saveAddress)
            }
            if !addressNote.isEmpty { Text(verbatim: addressNote).font(.caption).foregroundStyle(.secondary) }
            Text("Use https for a server on another machine. Plain http is accepted only for this Mac, so a password or a key never crosses a network unencrypted.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if BotsConfig.isLocal {
            Section("Server on this Mac") {
                LabeledContent("Folder", value: folderPath.isEmpty ? L("Not chosen") : folderPath).textSelection(.enabled)
                HStack {
                    Button("Choose Folder…", action: chooseFolder)
                    if server.startedHere {
                        Button("Stop") { server.stop() }
                    } else if server.canStartHere, server.state != .up {
                        Button("Start") { Task { _ = await server.start() } }.disabled(server.state == .starting)
                    }
                    if FileManager.default.fileExists(atPath: BotsServer.logURL.path) {
                        Button("Show Log") { NSWorkspace.shared.open(BotsServer.logURL) }
                    }
                }
                if let p = server.startProblem { Text(verbatim: p).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
                Toggle("Start with Boro", isOn: Binding(get: { startsWithBoro }, set: { on in
                    startsWithBoro = on
                    Env.defaults.set(!on, forKey: BotsConfig.waitForWindowKey)
                    if on { server.startWithBoro() }
                }))
                Text("On: once your bots are connected, their server starts with Boro, so routines run on time and the notch hears from your bots. Off: it starts when you open the Bots window or hand a bot a task. Either way it stops when Boro quits, and a server you started yourself is left alone. It uses memory while it runs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section("Notch") {
            if link.linked {
                LabeledContent("Tasks from the notch", value: link.bots.isEmpty ? L("Connected") : L("Connected") + " · " + link.bots.map(\.name).prefix(6).joined(separator: ", "))
                if let p = link.problem { Text(verbatim: p).font(.caption).foregroundStyle(.orange) }
                HStack {
                    Button("Refresh") { Task { await link.refresh(force: true) } }.disabled(link.loading)
                    Button(confirmUnlink ? "Forget the key on this Mac?" : "Disconnect", role: .destructive) {
                        if confirmUnlink { link.unlink(byYou: true); confirmUnlink = false }
                        else { confirmUnlink = true; Task { try? await Task.sleep(for: .seconds(3)); confirmUnlink = false } }
                    }
                }
                Text("The key is in this Mac's Keychain and is only sent to the server above. To end it everywhere, delete it under API keys in the Bots window.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                LabeledContent("Tasks from the notch", value: L("Not connected"))
                Button("Connect…") { BotsFeature.connect() }
                if let p = link.problem { Text(verbatim: p).font(.caption).foregroundStyle(.orange) }
                Text("Signing in in the Bots window connects the notch by itself. Connect does it later: it opens the API keys page, which asks for your password. Boro gets a key of its own and keeps it in this Mac's Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { await server.check(); await link.refresh() }
    }

    private var statusText: String {
        switch server.state {
        case .up: return L("Running") + " · " + BotsConfig.origin
        case .starting: return L("Starting")
        case .down: return L("Not answering") + " · " + BotsConfig.origin
        case .unknown: return BotsConfig.origin
        }
    }

    private func saveAddress() {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            BotsConfig.setAddress(nil)
        } else if let u = BotsConfig.clean(text) {
            BotsConfig.setAddress(u)
        } else {
            addressNote = L("That is not an address Boro can use. It needs https, or http for this Mac itself (127.0.0.1 or localhost).")
            return
        }
        address = BotsConfig.origin
        addressNote = ""
        // A key belongs to the server it was made on, and so do the pages on show.
        link.addressChanged()
        BotsWindowController.shared.addressChanged()
        Task { await server.check() }
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.message = L("Choose the folder that holds Boro's server")
        guard p.runModal() == .OK, let u = p.url else { return }
        guard BotsServer.holdsServer(u) else {
            NSSound.beep()
            folderPath = L("That folder does not hold Boro's server.")
            return
        }
        Env.defaults.set(u.path, forKey: BotsConfig.folderKey)
        folderPath = u.path
    }
}
