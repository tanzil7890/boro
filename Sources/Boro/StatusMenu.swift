import AppKit
import ServiceManagement

/// Menu bar icon: Show/Hide the Boro, Settings…, Launch at login, Quit.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let showHide = NSMenuItem(title: L("Hide the Boro"), action: #selector(toggleBoro), keyEquivalent: "")
    private let login = NSMenuItem(title: L("Launch at Login"), action: #selector(toggleLogin), keyEquivalent: "")

    func update() {
        let want = AppSettings.shared.prefs.showMenuBarIcon
        if want, item == nil { create() }
        if !want, let i = item { NSStatusBar.system.removeStatusItem(i); item = nil }
    }

    private func create() {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let img = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Boro") {
            img.isTemplate = true
            i.button?.image = img
        }
        i.button?.toolTip = "Boro"
        let menu = NSMenu()
        menu.delegate = self
        for m in [showHide, login] { m.target = self }
        menu.addItem(showHide)
        let bots = NSMenuItem(title: L("Bots"), action: #selector(openBots), keyEquivalent: "b") // MARK: feat/bots
        bots.target = self
        menu.addItem(bots)
        let settings = NSMenuItem(title: L("Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(login)
        if Updater.shared.available {
            let upd = NSMenuItem(title: L("Check for Updates…"), action: #selector(checkForUpdates), keyEquivalent: "")
            upd.target = self
            menu.addItem(upd)
        }
        menu.addItem(.separator())
        let goal = NSMenuItem(title: L("Play Goal Celebration"), action: #selector(playGoal), keyEquivalent: "")
        goal.target = self
        menu.addItem(goal)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("Quit Boro"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        i.menu = menu
        item = i
    }

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            showHide.title = AppSettings.shared.prefs.boroHidden ? L("Show the Boro") : L("Hide the Boro")
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }

    @objc private func toggleBoro() { AppSettings.shared.prefs.boroHidden.toggle() }
    @objc private func openSettings() { AppDelegate.shared?.showSettings() }
    @objc private func openBots() { BotsWindowController.shared.show() } // MARK: feat/bots
    @objc private func quit() { AppDelegate.quitByUser() }
    @objc private func checkForUpdates() { Updater.shared.checkForUpdates() }
    @objc private func playGoal() { FootballService.shared.playLastGoal() }
    @objc private func toggleLogin() {
        do {
            try OpenAtLogin.set(SMAppService.mainApp.status != .enabled)
        } catch {
            NSLog("Boro: login item change failed: \(error)")
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
