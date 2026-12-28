import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: feat/extras - the Phone tool: scan a code, then send files either way in the phone's browser. No app, no cloud.
// The server itself, and its safety rules, are in PhoneServer.swift.

@Observable @MainActor
final class PhoneDrop {
    static let shared = PhoneDrop()

    enum State: Equatable { case off, starting, on }
    struct Received: Identifiable, Equatable {
        let id = UUID()
        var url: URL?
        var size: Int64 = 0
        var text: String?
    }

    private(set) var state = State.off
    private(set) var link: URL?
    private(set) var code: NSImage?
    private(set) var pin: String?
    private(set) var joined = false
    private(set) var problem: String?
    private(set) var sharing: [PhoneFile] = []
    private(set) var received: [Received] = []
    private(set) var incoming: (name: String, done: Double)?

    /// Switches itself off after this long without anything happening.
    static let idleLimit: TimeInterval = 15 * 60

    @ObservationIgnored private var server: PhoneServer?
    @ObservationIgnored private var address = ""
    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var watch: Timer?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?

    static var folder: URL {
        Env.isolated ? Env.supportDir.appendingPathComponent("Phone", isDirectory: true)
                     : FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    func start() {
        guard state == .off else { return }
        problem = nil
        // A test instance only ever listens on this Mac itself.
        guard let address = Env.isolated ? "127.0.0.1" : PhoneSafety.localAddress() else {
            problem = "Connect this Mac to Wi-Fi first. The phone has to be on the same network."
            return
        }
        self.address = address
        state = .starting
        joined = false
        incoming = nil
        lastActivity = Date()
        let s = PhoneServer(address: address, pin: AppSettings.shared.prefs.extras.dropRequirePIN ? PhoneSafety.pin() : nil, folder: Self.folder) { [weak self] e in
            Task { @MainActor in self?.handle(e) }
        }
        server = s
        pin = s.pin
        s.share(sharing)
        s.start()
        let t = Timer(timeInterval: 20, repeats: true) { _ in Task { @MainActor in PhoneDrop.shared.check() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        watch = t
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PhoneDrop.shared.stop(because: "Switched off when the Mac went to sleep.") }
        }
    }

    func stop(because reason: String? = nil) {
        guard state != .off else { return }
        server?.stop()
        server = nil
        watch?.invalidate(); watch = nil
        if let o = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); sleepObserver = nil }
        state = .off
        link = nil; code = nil; pin = nil; incoming = nil; joined = false
        problem = reason
    }

    func quit() { server?.stopNow() }

    private func check() {
        if Date().timeIntervalSince(lastActivity) > Self.idleLimit { stop(because: "Switched off after 15 minutes without use."); return }
        if !Env.isolated, PhoneSafety.localAddress() != address { stop(because: "The network changed. Start again for a new code.") }
    }

    private func handle(_ e: PhoneServer.Event) {
        guard state != .off else { return }   // answers from a server that was just stopped
        lastActivity = Date()
        switch e {
        case .ready(let port):
            guard let s = server, let u = URL(string: "http://\(address):\(port)/\(s.token)/") else { return }
            link = u
            code = Self.qr(u.absoluteString)
            state = .on
        case .failed(let m):
            if state == .starting { stop(because: "Could not start: \(m)") } else { problem = m }
        case .joined:
            joined = true
            problem = nil
        case .wrongPIN(let left): problem = "A wrong PIN was typed. \(left) tries left."
        case .locked: stop(because: "Five wrong PINs, so it was switched off. Start again for a new code.")
        case .progress(let name, let done):
            joined = true
            incoming = done < 1 ? (name, done) : nil
        case .received(let url, let size):
            incoming = nil
            received.insert(Received(url: url, size: size), at: 0)
            BoroModel.shared.enqueue(Peek(symbol: "iphone.gen3", title: url.lastPathComponent, subtitle: "Saved to Downloads", tint: .green, duration: 3,
                                            actionTitle: "Show", action: { NSWorkspace.shared.activateFileViewerSelecting([url]) }))
        case .text(let t):
            received.insert(Received(text: t), at: 0)
            BoroModel.shared.enqueue(Peek(symbol: "iphone.gen3", title: "Text from your phone", tint: .green, duration: 4,
                                            actionTitle: "Copy", action: { PhoneDrop.shared.copy(t) }))
        case .activity: break
        }
        if received.count > 30 { received.removeLast(received.count - 30) }
    }

    /// Only plain files; the phone sees their names and sizes, nothing else about this Mac.
    func share(_ urls: [URL]) {
        var skipped = 0
        for u in urls {
            let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard u.isFileURL, v?.isRegularFile == true else { skipped += 1; continue }
            guard !sharing.contains(where: { $0.url == u }) else { continue }
            sharing.append(PhoneFile(id: UUID(), url: u, name: u.lastPathComponent, size: Int64(v?.fileSize ?? 0)))
        }
        problem = skipped > 0 ? "Folders and apps cannot be sent. Zip them first." : nil
        server?.share(sharing)
    }

    func unshare(_ id: UUID) {
        sharing.removeAll { $0.id == id }
        server?.share(sharing)
    }

    func forget(_ id: UUID) { received.removeAll { $0.id == id } }

    func shareFromShelf() {
        share(ShelfStore.shared.items(on: Shelves.shared.current).compactMap { ShelfStore.shared.url(for: $0) })
    }

    func choose() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.prompt = "Share"
        p.message = "Choose files the phone may download"
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK { share(p.urls) }
        ToolsModel.shared.open(.phone)
    }

    func copy(_ s: String) {
        Env.pasteboard.clearContents()
        Env.pasteboard.setString(s, forType: .string)
    }

    static func qr(_ text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)), let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: cg, size: out.extent.size)
    }
}

struct PhoneDropView: View {
    let theme: Theme
    private let m = PhoneDrop.shared
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                connect.frame(width: 172)
                VStack(alignment: .leading, spacing: 6) {
                    lists
                    HStack(spacing: 6) {
                        ToolPill(theme: theme, title: "Add files…", symbol: "plus") { m.choose() }
                        if !ShelfStore.shared.items(on: Shelves.shared.current).isEmpty { ToolPill(theme: theme, title: "From Shelf", symbol: "tray") { m.shareFromShelf() } }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxHeight: .infinity)
            Text(m.problem ?? "Both must be on the same Wi-Fi. The connection is not encrypted, so use a network you trust.")
                .font(.system(size: 10)).foregroundStyle(m.problem == nil ? theme.secondary : .orange).lineLimit(2)
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            for p in providers { _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { Task { @MainActor in PhoneDrop.shared.share([u]) } } } }
            BoroModel.shared.shelfDragActive = false
            return true
        }
    }

    // MARK: Left: the code

    @ViewBuilder private var connect: some View {
        if m.state == .on, let code = m.code, let link = m.link {
            VStack(spacing: 6) {
                Image(nsImage: code).interpolation(.none).resizable().scaledToFit()
                    .padding(6).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white))
                    .accessibilityLabel("Code to scan with the phone's camera")
                if let pin = m.pin {
                    HStack(spacing: 6) {
                        Text("PIN").font(.system(size: 10, weight: .medium)).foregroundStyle(theme.secondary)
                        Text(pin.prefix(3) + " " + pin.suffix(3)).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(theme.primary)
                    }
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: 6) {
                    ToolPill(theme: theme, title: "Copy link", symbol: "link") { m.copy(link.absoluteString) }
                    ToolPill(theme: theme, title: "Stop", symbol: "stop.fill") { m.stop() }
                }
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "qrcode").font(.system(size: 40, weight: .light)).foregroundStyle(theme.tertiary)
                Text("Scan a code with your phone and send files either way.").font(.system(size: 11)).foregroundStyle(theme.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                ToolPill(theme: theme, title: m.state == .starting ? "Starting…" : "Start", symbol: "play.fill", prominent: true) { m.start() }.disabled(m.state == .starting)
                ToolPill(theme: theme, title: "Ask for a PIN", symbol: requirePIN ? "checkmark" : nil, selected: requirePIN) { AppSettings.shared.prefs.extras.dropRequirePIN.toggle() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var requirePIN: Bool { AppSettings.shared.prefs.extras.dropRequirePIN }

    // MARK: Right: what goes and what came

    private var lists: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
                if let i = m.incoming {
                    HStack(spacing: 8) {
                        ProgressView(value: i.done).tint(theme.accent).frame(width: 60)
                        Text(i.name).font(.system(size: 11)).foregroundStyle(theme.primary).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text("\(Int(i.done * 100))%").font(.system(size: 10)).monospacedDigit().foregroundStyle(theme.secondary)
                    }
                    .padding(.horizontal, 8).frame(height: 32)
                }
                if !m.received.isEmpty {
                    title("From the phone")
                    ForEach(m.received) { receivedRow($0) }
                }
                title("For the phone")
                if m.sharing.isEmpty {
                    Text("Drop files here. The phone can only see what you add.").font(.system(size: 11)).foregroundStyle(theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(targeted ? theme.accent : theme.tertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }
                ForEach(m.sharing) { f in
                    row(icon: NSWorkspace.shared.icon(forFile: f.url.path), name: f.name, detail: ByteCountFormatter.string(fromByteCount: f.size, countStyle: .file), remove: { m.unshare(f.id) }) { EmptyView() }
                }
            }
        }
    }

    private func title(_ s: String) -> some View {
        Text(s).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.secondary).padding(.top, 2)
    }

    @ViewBuilder private func receivedRow(_ r: PhoneDrop.Received) -> some View {
        if let u = r.url {
            row(icon: NSWorkspace.shared.icon(forFile: u.path), name: u.lastPathComponent, detail: ByteCountFormatter.string(fromByteCount: r.size, countStyle: .file), remove: { m.forget(r.id) }) {
                ToolPill(theme: theme, title: "Shelf", symbol: "tray.and.arrow.down") { ShelfStore.shared.addFile(u) }
                ToolPill(theme: theme, title: "Show", symbol: "magnifyingglass") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
            }
            .onDrag { NSItemProvider(contentsOf: u) ?? NSItemProvider() }
        } else if let t = r.text {
            row(icon: nil, name: t, detail: "Text", remove: { m.forget(r.id) }) { ToolPill(theme: theme, title: "Copy", symbol: "doc.on.doc") { m.copy(t) } }
        }
    }

    private func row<B: View>(icon: NSImage?, name: String, detail: String, remove: @escaping () -> Void, @ViewBuilder buttons: () -> B) -> some View {
        HStack(spacing: 8) {
            if let icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) } else { Image(systemName: "text.alignleft").font(.system(size: 12)).foregroundStyle(theme.secondary).frame(width: 18) }
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.primary).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.system(size: 10)).foregroundStyle(theme.secondary)
            }
            Spacer(minLength: 4)
            buttons()
            Button(action: remove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.tertiary) }
                .buttonStyle(.plain).help("Remove from this list").accessibilityLabel("Remove from this list")
        }
        .padding(.horizontal, 8).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.card))
    }
}
