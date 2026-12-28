import AppKit
import SwiftUI

// MARK: feat/extras - a short tour for new installs. Replay it from Settings, About.

@MainActor
final class WelcomeTour: NSObject, NSWindowDelegate {
    static let shared = WelcomeTour()
    private var window: NSWindow?

    /// Shown once, and only on a Mac where Boro has never saved any settings. People who update see nothing new.
    static func showIfNew(savedSettings: Bool) -> Bool {
        guard !savedSettings, !AppSettings.shared.prefs.extras.welcomeSeen else { return false }
        shared.show()
        return true
    }

    func show(page: Int = 0) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 470), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Welcome to \(AppIdentity.name)"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.delegate = self
            window = w
        }
        window?.contentView = NSHostingView(rootView: WelcomeTourView(page: page) { [weak self] openSettings in
            self?.window?.close()
            if openSettings { AppDelegate.shared?.showSettings(page: .extras) } // feat/first-install: where everything else is switched on
        })
        if Env.isolated && ProcessInfo.processInfo.environment["BORO_TEST_OFFSCREEN"] == "1" {
            window?.setFrameOrigin(NSPoint(x: -30000, y: 0))
            window?.orderFront(nil)
            return
        }
        window?.center()
        AppMenu.becomeRegular()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        AppSettings.shared.prefs.extras.welcomeSeen = true
        // Settings may be opening at the same moment; it keeps the Dock icon until it closes itself.
        DispatchQueue.main.async { [weak self] in
            self?.window?.contentView = nil
            if !SettingsWindowState.shared.visible, !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) { AppMenu.becomeAccessory() }
        }
    }
}

struct WelcomeTourView: View {
    @State var page: Int
    let done: (Bool) -> Void
    @State private var login = OpenAtLogin.isOn
    @Bindable private var settings = AppSettings.shared
    private static let last = 3

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: hello
                case 1: look
                case 2: switches
                default: tips
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 36).padding(.top, 40)
            Divider()
            HStack {
                HStack(spacing: 6) {
                    ForEach(0...Self.last, id: \.self) { i in
                        Circle().fill(i == page ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                    }
                }
                .accessibilityLabel("Page \(page + 1) of \(Self.last + 1)")
                Spacer()
                if page > 0 { Button("Back") { withAnimation { page -= 1 } } }
                if page < Self.last {
                    if page == 0 { Button("Skip") { done(false) } }
                    Button("Next") { withAnimation { page += 1 } }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Open Extras") { done(true) }
                    Button("Done") { done(false) }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 20).frame(height: 52)
        }
        .frame(width: 560, height: 470)
        .background(Color(nsColor: .windowBackgroundColor))   // solid, so the text reads in light and dark
    }

    private func heading(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.title.weight(.semibold)).multilineTextAlignment(.center)
            Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hello: some View {
        VStack(spacing: 20) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            heading("Welcome to Boro", "Boro lives at the top of your screen. Move the pointer there and it opens; move away and it closes.")
            VStack(alignment: .leading, spacing: 12) {
                row("hand.point.up.left", "Rest the pointer on the boro, or click it, to open it.")
                row("house", "Home shows your cards. Edit layout lets you add, move and hide them.")
                row("sparkles", "Drop a file on the boro and say what you want done. Boro does it and hands the result back.")
            }
        }
    }

    private var look: some View {
        VStack(spacing: 18) {
            heading("Make it yours", "Changes show on the boro straight away.")
            Form {
                Picker("Theme", selection: $settings.prefs.theme) {
                    Text("Dark Matte").tag(BoroTheme.darkMatte)
                    Text("White Matte").tag(BoroTheme.whiteMatte)
                }
                .pickerStyle(.segmented)
                Picker("Shape", selection: $settings.prefs.boroStyle) {
                    ForEach(BoroStyle.allCases, id: \.self) { Text(L($0.title)).tag($0) }
                }
                .pickerStyle(.segmented)
                SkinPicker()
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
        }
    }

    private var switches: some View {
        VStack(spacing: 10) {
            heading("Switch on what you like", "Boro starts with the essentials. These, and a good deal more, are in Settings, Extras.")
            Form {
                Toggle("Greet me when I come back to my Mac", isOn: $settings.prefs.extras.greetings)
                Toggle("Count screen time per app (kept on this Mac)", isOn: $settings.prefs.extras.screenTime)
                Toggle("Remind me to drink water every hour", isOn: Binding(get: { settings.prefs.extras.waterMinutes > 0 }, set: { settings.prefs.extras.waterMinutes = $0 ? 60 : 0 }))
                Toggle("Hide the boro while a game is full screen", isOn: $settings.prefs.extras.gameMode)
                Toggle("Launch at login", isOn: $login).onChange(of: login) { _, on in _ = try? OpenAtLogin.set(on) }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
        }
    }

    private var tips: some View {
        VStack(spacing: 20) {
            heading("Good to know", "A few quick ways in.")
            VStack(alignment: .leading, spacing: 14) {
                row("command", "Control Option K opens the command palette from anywhere.")
                row("doc.on.clipboard", "Control Option V opens your clipboard history.")
                row("sparkles", "Control Option T opens Tasks, where you hand work to Boro.")
                row("tray.and.arrow.down", "Drag files to the boro to keep them on the Shelf, or to hand them to a task.")
                row("lock", "What you copy, write and keep stays on this Mac. A task sends what it reads to Claude, through your own Claude account.")
                row("arrow.counterclockwise", "See this tour again in Settings, About.")
            }
        }
    }

    private func row(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Color.accentColor).frame(width: 22)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
