// MARK: feat/first-install
// What a brand-new install starts with, and Settings › Extras.
//
// Boro can do a great deal, and a first look at all of it is a lot to take in. So a Mac where
// Boro has never saved any settings starts with the essentials (music, calendar, a timer, the
// clipboard, the Shelf, Tasks, the character) and everything else waits in Settings › Extras, one
// switch each.
//
// Nothing is removed, and nobody who already uses Boro sees a change:
//  * the defaults in `Prefs` and `ExtraPrefs` are what they always were, so saved settings that
//    lack a newer field still get it switched on, as before;
//  * `Prefs.firstInstall` is used in exactly one place, when no settings have ever been saved.

import AppKit
import SwiftUI

/// One thing that can be switched on in Settings › Extras.
struct Extra: Identifiable {
    enum Group: String, CaseIterable, Identifiable {
        case pages, around
        var id: String { rawValue }
        var title: String { self == .pages ? "In the open boro" : "On and around the boro" }
    }

    let id: String
    let title: String
    let detail: String
    let symbol: String
    let group: Group
    /// Where its own settings are, if it has a page of them.
    var page: SettingsPage? = nil
    let get: (Prefs) -> Bool
    let set: (inout Prefs, Bool) -> Void

    static let all: [Extra] = [
        Extra(id: "tools", title: "Tools", detail: "Notes, reminders, timers, a calculator, a converter and more. Each one is a tile in Apps.",
              symbol: "wrench.and.screwdriver", group: .pages, page: .tools, get: { $0.toolsTab }, set: { $0.toolsTab = $1 }),
        Extra(id: "today", title: "Today", detail: "A to-do list for the day, with the score when the day ends.",
              symbol: "checklist", group: .pages, get: { $0.todoEnabled }, set: { $0.todoEnabled = $1 }),
        // System has the Screenshots tile, so switching it on switches the screenshot shelf on too.
        Extra(id: "system", title: "System", detail: "Your latest screenshots, a live look at CPU, memory and battery, and a few Mac tools.",
              symbol: "gauge.with.dots.needle.50percent", group: .pages, get: { $0.extras.systemTab },
              set: { p, on in p.extras.systemTab = on; if on { p.screenshotShelf = true } }),
        Extra(id: "developer", title: "Developer", detail: "Claude Code usage, a one-line terminal and Homebrew updates.",
              symbol: "terminal", group: .pages, page: .claude, get: { $0.dev.devPage }, set: { $0.dev.devPage = $1 }),
        Extra(id: "mirror", title: "Mirror", detail: "A quick look at yourself through the camera. Nothing is recorded.",
              symbol: "person.crop.square", group: .pages, get: { $0.extras.mirror }, set: { $0.extras.mirror = $1 }),
        Extra(id: "prompter", title: "Teleprompter", detail: "Your script scrolls just under the camera, and can follow your voice.",
              symbol: "text.viewfinder", group: .pages, page: .prompter, get: { $0.extras.prompter }, set: { $0.extras.prompter = $1 }),

        Extra(id: "football", title: "Football", detail: "Live scores for a team you pick, in the pill and on a Home card.",
              symbol: "soccerball", group: .around, page: .football, get: { $0.footballMode }, set: { $0.footballMode = $1 }),
        Extra(id: "celebrations", title: "Celebrations", detail: "Football-style animations when the timer ends, Claude Code finishes or you push code.",
              symbol: "party.popper", group: .around, page: .football, get: { $0.celebrations }, set: { $0.celebrations = $1 }),
        Extra(id: "cinema", title: "Cinema", detail: "While a video plays in Chrome, the glow takes the colours of the picture. Needs the Boro extension for Chrome.",
              symbol: "film", group: .around, page: .cinema, get: { $0.cinemaExtension }, set: { $0.cinemaExtension = $1 }),
        Extra(id: "dials", title: "Desktop dials", detail: "Two dials on the desktop for volume and brightness.",
              symbol: "dial.medium", group: .around, get: { $0.desktopDials }, set: { $0.desktopDials = $1 }),
        Extra(id: "gamemode", title: "Game Mode", detail: "Hides the boro while a game is full screen.",
              symbol: "gamecontroller", group: .around, page: .general, get: { $0.extras.gameMode }, set: { $0.extras.gameMode = $1 }),
        Extra(id: "screentime", title: "Screen Time", detail: "Counts how long each app is in front. Kept on this Mac.",
              symbol: "hourglass", group: .around, page: .tools, get: { $0.extras.screenTime }, set: { $0.extras.screenTime = $1 }),
        Extra(id: "greeting", title: "Greeting", detail: "Good morning, afternoon or evening with your next event, when you come back to your Mac.",
              symbol: "hand.wave", group: .around, page: .general, get: { $0.extras.greetings }, set: { $0.extras.greetings = $1 }),
        Extra(id: "stocks", title: "Stocks", detail: "A few share prices, under System in Apps, from Yahoo Finance.",
              symbol: "chart.line.uptrend.xyaxis", group: .around, get: { $0.stocksEnabled }, set: { $0.stocksEnabled = $1 }),
    ]

    /// Every extra off: the essentials and nothing else.
    static func essentialsOnly(_ p: inout Prefs) {
        for e in all { e.set(&p, false) }
    }

    /// Debug channel (only with --debug): `extra:<id>:on|off` and `extras-essentials`. True if the command was one of these.
    @MainActor static func debug(_ cmd: String) -> Bool {
        let parts = cmd.split(separator: ":").map(String.init)
        var p = AppSettings.shared.prefs
        switch parts.first ?? "" {
        case "extra":
            guard parts.count == 3, let e = all.first(where: { $0.id == parts[1] }) else { return true }
            e.set(&p, parts[2] == "on")
        case "extras-essentials":
            essentialsOnly(&p)
        default:
            return false
        }
        AppSettings.shared.prefs = p
        return true
    }
}

extension Prefs {
    /// The settings of a Mac where Boro has never saved any: the essentials on, every extra off.
    static func firstInstall(notch: Bool) -> Prefs {
        var p = Prefs()
        // Notch on Macs with a camera notch, Pill elsewhere.
        p.boroStyle = notch ? .notch : .pill
        Extra.essentialsOnly(&p)
        p.focusMatch = false        // a plain focus timer; "as a match" is in Settings › Football
        p.screenshotShelf = false   // shown under System, and switched on with it
        return p
    }
}

extension SettingsPage {
    /// The pages in the Settings sidebar. A page about something that is switched off, or that
    /// this Mac does not have, is left out; Settings › Extras switches things on.
    @MainActor static func listed(_ p: Prefs) -> [SettingsPage] {
        allCases.filter { page in
            switch page {
            case .cinema: return p.cinemaExtension || p.cinemaMode
            case .prompter: return p.extras.prompter
            // This page also holds the commit, push and to-do switches, so it stays while any of them is on.
            case .football: return p.footballMode || p.celebrations || p.todoEnabled || p.focusMatch || p.githubActivity || p.gitWatchFolders
            case .touchbar: return TouchBarAPI.available
            default: return true
            }
        }
    }
}

// MARK: - Settings › Extras

struct ExtrasSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @State private var confirm = false

    var body: some View {
        Section {
            Text("Boro starts with the essentials: your music, calendar, a timer, the clipboard, the Shelf and Tasks. Everything else is here. Switch on what you want; switching it off again puts it away, with its settings kept.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Extra.Group.allCases) { g in
            Section(L(g.title)) {
                ForEach(Extra.all.filter { $0.group == g }) { row($0) }
            }
        }
        Section {
            HStack {
                Text("Switch every extra off at once.").foregroundStyle(.secondary)
                Spacer()
                Button(confirm ? L("Switch them all off?") : L("Essentials Only")) {
                    if confirm {
                        var p = settings.prefs
                        Extra.essentialsOnly(&p)
                        settings.prefs = p
                        confirm = false
                    } else {
                        confirm = true
                        Task { try? await Task.sleep(for: .seconds(3)); confirm = false }
                    }
                }
                .disabled(!Extra.all.contains { $0.get(settings.prefs) })
            }
        }
    }

    private func row(_ e: Extra) -> some View {
        let on = e.get(settings.prefs)
        return Toggle(isOn: Binding(get: { e.get(settings.prefs) }, set: { v in
            var p = settings.prefs
            e.set(&p, v)
            settings.prefs = p
        })) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: e.symbol).font(.system(size: 15)).foregroundStyle(on ? Color.accentColor : Color.secondary).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(e.title))
                    Text(L(e.detail)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if on, let page = e.page {
                        Button(L("Its settings")) { NotificationCenter.default.post(name: SettingsPage.showNotification, object: page) }
                            .buttonStyle(.link).font(.caption)
                    }
                }
            }
        }
        .accessibilityLabel(L(e.title))
    }
}

// MARK: - Self-test

/// `Boro --settings-selftest`: checks that a brand-new install gets the essentials only, and
/// that settings saved by an earlier Boro still come back with everything switched on.
enum SettingsSelfTest {
    @MainActor static func run() -> Never {
        var lines: [String] = [], failures = 0
        func check(_ name: String, _ ok: Bool) { lines.append((ok ? "PASS " : "FAIL ") + name); if !ok { failures += 1 } }
        func decode(_ json: String) -> Prefs? { try? JSONDecoder().decode(Prefs.self, from: Data(json.utf8)) }

        // What saved settings fall back to: unchanged, so an update switches nothing off.
        let d = Prefs()
        check("defaults: the tabs are all there", d.toolsTab && d.todoEnabled && d.extras.systemTab && d.dev.devPage)
        check("defaults: Mirror and Teleprompter buttons are there", d.extras.mirror && d.extras.prompter)
        check("defaults: Football, Celebrations, Cinema and the dials are on", d.footballMode && d.celebrations && d.cinemaExtension && d.desktopDials)
        check("defaults: the timer is a match and the screenshot shelf is on", d.focusMatch && d.screenshotShelf)
        if let old = decode("{}") { check("settings saved with no fields at all load as the defaults", old == d) } else { check("empty settings load", false) }
        if let old = decode(#"{"theme":"whiteMatte","extras":{"greetings":true},"dev":{"usageCard":true}}"#) {
            check("older settings keep their own choices", old.theme == .whiteMatte && old.extras.greetings && old.dev.usageCard)
            check("older settings get the newer switches on, as before", old.extras.systemTab && old.extras.mirror && old.extras.prompter && old.dev.devPage && old.toolsTab)
            check("older settings list every page they did before", SettingsPage.listed(old).contains(.football) && SettingsPage.listed(old).contains(.cinema) && SettingsPage.listed(old).contains(.prompter))
        } else { check("older settings load", false) }

        // A brand-new install.
        let f = Prefs.firstInstall(notch: true)
        check("new install: every extra is off", !Extra.all.contains { $0.get(f) })
        check("new install: a plain timer and no screenshot shelf", !f.focusMatch && !f.screenshotShelf)
        check("new install: the essentials are on", f.nowPlaying && f.lyrics && f.clipboardHistory && f.clipboardHotkey && f.claudeIntegration && f.character.enabled && f.liveActivities)
        check("new install: Home has its cards", !f.hiddenCards.contains(.weather) && !f.hiddenCards.contains(.calendar) && !f.hiddenCards.contains(.timer) && !f.hiddenCards.contains(.nowPlaying))
        check("new install: Notch on a Mac with a notch, Pill without", f.boroStyle == .notch && Prefs.firstInstall(notch: false).boroStyle == .pill)
        check("new install: nothing but the listed things differs from the defaults", {
            var g = f
            for e in Extra.all { e.set(&g, e.get(d)) }
            g.focusMatch = d.focusMatch; g.screenshotShelf = d.screenshotShelf; g.boroStyle = d.boroStyle
            return g == d
        }())
        if let data = try? JSONEncoder().encode(f), let back = try? JSONDecoder().decode(Prefs.self, from: data) {
            check("new install: the settings are the same after saving and loading", back == f)
        } else { check("new install settings round trip", false) }
        let pages = SettingsPage.listed(f)
        check("new install: Settings lists Extras, second", pages.first == .general && pages.dropFirst().first == .extras)
        check("new install: pages of things that are off are not listed", !pages.contains(.football) && !pages.contains(.cinema) && !pages.contains(.prompter))
        check("new install: the everyday pages are listed", [.boro, .character, .music, .shelf, .clipboard, .calendar, .tools, .weather, .claude, .updates, .about].allSatisfy(pages.contains))

        // Each switch on the Extras page.
        check("every extra has its own id", Set(Extra.all.map(\.id)).count == Extra.all.count)
        for e in Extra.all {
            var p = f
            e.set(&p, true)
            let on = e.get(p)
            e.set(&p, false)
            check("extra \(e.id): switches on and off", on && !e.get(p))
        }
        var p = f
        Extra.all.first { $0.id == "system" }?.set(&p, true)
        check("System on: the screenshot shelf comes with it", p.screenshotShelf)
        Extra.all.first { $0.id == "football" }?.set(&p, true)
        check("Football on: its Settings page is listed again", SettingsPage.listed(p).contains(.football))
        var all = d
        Extra.essentialsOnly(&all)
        check("Essentials Only switches every extra off", !Extra.all.contains { $0.get(all) })

        print(lines.joined(separator: "\n"))
        print(failures == 0 ? "All \(lines.count) settings checks passed." : "\(failures) of \(lines.count) settings checks FAILED.")
        exit(failures == 0 ? 0 : 1)
    }
}
