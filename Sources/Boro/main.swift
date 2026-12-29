import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    private var boro: BoroWindowController?
    private let settingsWindow = SettingsWindowController()
    private let dials = DialsWindowController()
    private let statusMenu = StatusMenu()
    private var hadSettings = true // MARK: feat/extras - false on a brand new install

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.arguments.contains("--character-selftest") { CharacterSelfTest.run() } // MARK: wip/character
        if ProcessInfo.processInfo.arguments.contains("--tasks-selftest") { TaskSelfTest.run() } // MARK: feat/tasks
        if ProcessInfo.processInfo.arguments.contains("--bots-selftest") { BotsSelfTest.run() } // MARK: feat/bots
        if ProcessInfo.processInfo.arguments.contains("--settings-selftest") { SettingsSelfTest.run() } // MARK: feat/first-install
        if ProcessInfo.processInfo.arguments.contains("--apps-selftest") { AppsSelfTest.run() } // MARK: feat/apps
        Env.checkIsolation()   // isolated test mode: private data folder, defaults and pasteboard (logged)
        hadSettings = Env.defaults.data(forKey: AppSettings.key) != nil // MARK: feat/extras
        // Cinema intro/outro: sample the keyframes and draw the text once, so the first play is smooth.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            IntroH.prewarm(pill: BoroModel.shared.closedSize, touchBar: TouchBarAPI.available ? CGSize(width: 1000, height: 28) : nil)
        }
        AppDelegate.shared = self
        boro = BoroWindowController()
        SystemMedia.shared.start() // MARK: feat/system-media (also in isolated test instances)
        if Env.isolated {
            // Test instance: only the Claude/Chrome socket + Cinema logic; nothing persisted.
            // Hidden unless BORO_TEST_VISIBLE=1 (used for performance experiments).
            if ProcessInfo.processInfo.environment["BORO_TEST_VISIBLE"] != "1" { boro?.setHidden(true) }
            ClaudeServer.shared.start()
            GitWatch.shared.start()   // MARK: wip/cinema-h (only BORO_GIT_ROOTS scratch folders)
            DebugChannel.install()
            DevFeatures.start() // MARK: feat/claude-dev
            ExtraFeatures.start() // MARK: feat/extras
            TaskFeature.start() // MARK: feat/tasks
            BotsFeature.start() // MARK: feat/bots
            AppSettings.shared.onChange = { old, new in DevFeatures.prefsChanged(old.dev, new.dev); ExtraFeatures.prefsChanged(old.extras, new.extras) }
            ControlsFeature.start() // MARK: feat/controls (chains onto onChange, so it goes last)
            // Test instances: clipboard + Shelf on their private pasteboard and data folder,
            // and the updater only when BORO_UPDATE_FEED points it at a test feed.
            if ProcessInfo.processInfo.environment["BORO_TEST_CLIPBOARD"] == "1" { ClipboardStore.shared.updateRunning() }
            if ProcessInfo.processInfo.environment["BORO_TEST_VISIBLE"] == "1" { CharacterEngine.shared.start() }
            Updater.shared.start()
            return
        }

        VolumeControl.shared.start()
        BatteryMonitor.shared.start()
        AppLaunchMonitor.shared.start()
        FocusMonitor.shared.start()
        NowPlaying.shared.start()
        Weather.shared.start()
        CalendarService.shared.start()
        ClipboardStore.shared.updateRunning()
        ClipboardHotKey.update()
        _ = ShelfStore.shared
        FocusTimer.shared.reset()
        if AppSettings.shared.prefs.claudeIntegration { ClaudeServer.shared.start() }
        dials.update()
        Power.shared.start()
        BoroContext.shared.start()
        Look.shared.start()
        BoroBarHelper.update()
        OpenAtLogin.applyDefault()
        FootballService.shared.start()
        GitHubActivity.shared.start()
        GitWatch.shared.start()   // MARK: wip/cinema-h
        TodoStore.shared.scheduleTimers()
        BreakReminder.shared.apply(minutes: ToolsPrefs.shared.data.breakReminderMinutes)   // MARK: feat/productivity
        Updater.shared.start()   // Sparkle: daily check (can be switched off in Settings); before the menu is built
        statusMenu.update()
        DevFeatures.start() // MARK: feat/claude-dev
        CharacterEngine.shared.start() // MARK: wip/character
        ExtraFeatures.start() // MARK: feat/extras
        TaskFeature.start() // MARK: feat/tasks
        BotsFeature.start() // MARK: feat/bots (after tasks: it picks up the ones a bot is still on)
        if AppSettings.shared.prefs.boroHidden { boro?.setHidden(true) }
        DebugChannel.install()
        installSignalHandlers()

        AppSettings.shared.onChange = { [weak self] old, new in
            guard let self else { return }
            if old.desktopDials != new.desktopDials { self.dials.update() }
            if old.tempUnit != new.tempUnit || old.useCurrentLocation != new.useCurrentLocation { Weather.shared.refreshLocation() }
            if old.nowPlaying != new.nowPlaying { new.nowPlaying ? NowPlaying.shared.start() : NowPlaying.shared.stop() }
            if old.lyrics != new.lyrics { Lyrics.shared.trackChanged() }
            if old.timerMinutes != new.timerMinutes, !FocusTimer.shared.running { FocusTimer.shared.reset() }
            if old.claudeIntegration != new.claudeIntegration {
                new.claudeIntegration ? ClaudeServer.shared.start() : ClaudeServer.shared.stop()
            }
            if old.theme != new.theme { self.dials.refreshTheme() }
            if old.footballMode != new.footballMode || old.footballTeam != new.footballTeam {
                new.footballMode ? FootballService.shared.teamChanged() : FootballService.shared.stop()
            }
            if old.githubActivity != new.githubActivity {
                new.githubActivity ? GitHubActivity.shared.start() : GitHubActivity.shared.stop()
            }
            if old.gitWatchFolders != new.gitWatchFolders {
                new.gitWatchFolders ? GitWatch.shared.start() : GitWatch.shared.stop()   // MARK: wip/cinema-h
            }
            if old.endOfDayHour != new.endOfDayHour { TodoStore.shared.scheduleTimers() }
            if old.batterySaverAuto != new.batterySaverAuto { Power.shared.refresh() }
            if old.touchBarButton != new.touchBarButton { BoroBarHelper.update() }
            if old.cinemaExtension != new.cinemaExtension { ChromeAmbilight.shared.toggled(on: new.cinemaExtension) }
            if old.touchBarGlow != new.touchBarGlow, !new.touchBarGlow { TouchBarGlow.shared.end() }
            if old.boroHidden != new.boroHidden { self.boro?.setHidden(new.boroHidden) }
            if old.showMenuBarIcon != new.showMenuBarIcon { self.statusMenu.update() }
            if old.accent != new.accent { Look.shared.refreshWallpaperIfNeeded() }
            if old.clipboardPaused != new.clipboardPaused || old.clipboardIgnoredApps.isEmpty != new.clipboardIgnoredApps.isEmpty { ClipboardStore.shared.updateRunning() }
            if old.clipboardHotkey != new.clipboardHotkey { ClipboardHotKey.update() }
            if old.dev != new.dev { DevFeatures.prefsChanged(old.dev, new.dev) } // MARK: feat/claude-dev
            ExtraFeatures.prefsChanged(old.extras, new.extras) // MARK: feat/extras
        }
        ControlsFeature.start() // MARK: feat/controls (chains onto onChange above)

        // Debug/testing hook: `open Boro.app --args --expanded` or `--peek`.
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--expanded") { BoroModel.shared.setExpanded(true); BoroModel.shared.editing = args.contains("--edit") }
        showSettingsOnLaunchIfWanted() // MARK: wip/character
        if args.contains("--peek") {
            BoroModel.shared.enqueue(Peek(symbol: "bolt.fill", title: "Charging", subtitle: "82%", tint: .green, duration: 30))
        }
    }

    private var sigSources: [DispatchSourceSignal] = []

    /// Clean shutdown (removes the socket) on SIGTERM/SIGINT too.
    func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            sigSources.append(src)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        TaskFeature.terminate() // MARK: feat/tasks (before the socket closes: nothing of a task outlives Boro)
        BotsFeature.terminate() // MARK: feat/bots (a server Boro started stops with it)
        ClaudeServer.shared.stop()
        NowPlaying.shared.stop()
        ClipboardStore.shared.persistNow()
        DevFeatures.terminate() // MARK: feat/claude-dev
        ExtraFeatures.terminate() // MARK: feat/extras
    }

    func showSettings(page: SettingsPage? = nil) { settingsWindow.show(page: page) }
    func closeSettings() { settingsWindow.close() }

    // MARK: wip/character: opening Boro shows Settings, like a normal app.

    /// Launched by the login item (or at boot): stay quiet in the menu bar.
    private var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == kAEOpenApplication,
           e.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            launchedAsLoginItem = true
        }
    }

    /// Settings on a launch by hand, and always on the first launch of a new install or version.
    /// `--no-settings` (./dev.sh, tests) opens nothing and leaves the remembered build alone, so
    /// going back and forth between the development copy and the installed one stays quiet.
    private func showSettingsOnLaunchIfWanted() {
        guard !ProcessInfo.processInfo.arguments.contains("--no-settings") else { return }
        let key = "SettingsShownForBuild"
        let stamp = "\(Bundle.main.bundlePath)|\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")"
        let firstOfThisBuild = Env.defaults.string(forKey: key) != stamp
        let byHand = !launchedAsLoginItem && ProcessInfo.processInfo.systemUptime > 180
        guard firstOfThisBuild || byHand else { return }
        Env.defaults.set(stamp, forKey: key)
        // feat/bots: opened by hand with your bots connected, Boro shows them, not Settings.
        if !firstOfThisBuild, BotsLink.shared.linked {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { BotsWindowController.shared.show() }
            return
        }
        if WelcomeTour.showIfNew(savedSettings: hadSettings) { return } // MARK: feat/extras
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.showSettings() }
    }

    /// Quit chosen by the user (menu bar, Settings, command palette). Unlike a system restart
    /// or an update, it also forgets Keep awake so it does not switch itself on again next time.
    static func quitByUser() {
        KeepAwake.shared.forgetResume()
        NSApp.terminate(nil)
    }

    /// `open boro://play-goal` plays the goal celebration (last real goal, or the demo).
    /// That is the only thing the URL scheme can do.
    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls where u.scheme == "boro" {
            if u.host == "play-goal" { FootballService.shared.playLastGoal() }
            if u.host == "cinema-status" { ChromeAmbilight.shared.writeStatus() } // diagnostics file only
            if u.host == "toggle" { AppSettings.shared.prefs.boroHidden.toggle() }  // Control Strip button
            if u.host == "bots" { BotsFeature.open(u) } // MARK: feat/bots: the Bots window, or one bot's chat
        }
    }

    /// Opening Boro.app again (Finder, Spotlight, Launchpad) brings back the menu bar
    /// icon and the boro if either was hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        var p = AppSettings.shared.prefs
        p.showMenuBarIcon = true
        p.boroHidden = false
        AppSettings.shared.prefs = p
        GameMode.shared.release() // MARK: feat/extras
        // feat/bots: Boro's main window is the Bots window once you use your bots; before that it is Settings.
        if BotsWindowController.shared.isOpen || BotsLink.shared.linked { BotsWindowController.shared.show(); return false }
        showSettings() // MARK: wip/character: and opens Settings, like any app
        return false
    }
}

extension DialsWindowController {
    func refreshTheme() {
        // Views read Theme.current, which is observable; nothing else needed.
    }
}

MainActor.assumeIsolated {
    AppLanguage.applyAtLaunch() // MARK: feat/extras - English unless another language was chosen
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
